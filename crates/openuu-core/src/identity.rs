use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{OnceLock, RwLock};
use std::time::{SystemTime, UNIX_EPOCH};

use base64::engine::general_purpose::STANDARD as BASE64_STD;
use base64::Engine;
use iroh::SecretKey;
use rand::Rng;
use rcgen::{CertificateParams, KeyPair};
use rustls::pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use uuid::Uuid;

use crate::error::{OpenUUError, Result};

pub const DEFAULT_COORD_URL: &str = "https://openuu.1kb.ren";
pub const DEFAULT_RELAY_URL: &str = "https://openuu-relay.1kb.ren";
pub const DEFAULT_RELAY_AUTH_TOKEN: &str = "openuu-public-relay-fair-use";

fn default_coord_url() -> String {
    DEFAULT_COORD_URL.to_string()
}

fn default_relay_url() -> String {
    DEFAULT_RELAY_URL.to_string()
}

pub fn default_relay_auth_token() -> String {
    DEFAULT_RELAY_AUTH_TOKEN.to_string()
}

fn deserialize_null_string<'de, D>(deserializer: D) -> std::result::Result<String, D::Error>
where
    D: serde::Deserializer<'de>,
{
    Ok(Option::<String>::deserialize(deserializer)?.unwrap_or_default())
}

/// WAN coordination and relay configuration.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct WanConfig {
    /// Default cloud coordination server URL ("https://openuu.1kb.ren"), overridable in Settings.
    #[serde(default = "default_coord_url")]
    pub coord_url: String,
    /// Self-hosted / Cloudflare-Tunnel iroh-relay URL(s), comma-separated (defaults to "https://openuu-relay.1kb.ren").
    #[serde(default = "default_relay_url")]
    pub relay_url: String,
    /// Optional Bearer token sent to private `relay_url` (`Authorization: Bearer <token>`).
    #[serde(default = "default_relay_auth_token", deserialize_with = "deserialize_null_string")]
    pub relay_auth_token: String,
    /// Allow self-signed TLS certificates when deploying pure-IP HTTPS servers without a domain.
    #[serde(default)]
    pub allow_insecure_tls: bool,
    /// Opt in to IPv4 STUN and native P2P using a physical desktop adapter.
    /// Old profiles must not start sending traffic outside a VPN on upgrade.
    #[serde(default)]
    pub allow_direct_interface: bool,
}

impl Default for WanConfig {
    fn default() -> Self {
        Self {
            coord_url: DEFAULT_COORD_URL.to_string(),
            relay_url: DEFAULT_RELAY_URL.to_string(),
            relay_auth_token: default_relay_auth_token(),
            allow_insecure_tls: false,
            allow_direct_interface: false,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DeviceConfig {
    pub device_id: String,
    pub device_name: String,
    pub cert_pem: String,
    pub key_pem: String,
    #[serde(default)]
    pub iroh_secret_hex: String,
    #[serde(default)]
    pub device_code: String,
    #[serde(default)]
    pub wan_config: WanConfig,
    #[serde(default)]
    pub trusted_peers: HashMap<String, TrustedPeer>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TrustedPeer {
    pub device_id: String,
    pub device_name: String,
    #[serde(default)]
    pub cert_fingerprint: String,
    #[serde(default)]
    pub endpoint_id: String,
    #[serde(default)]
    pub device_code: String,
    #[serde(default)]
    pub last_relay_url: String,
    #[serde(default)]
    pub last_ticket: String,
    #[serde(default)]
    pub last_connected_ms: u64,
    /// Only peers that explicitly authenticated inbound to this Host (with the Host's PIN)
    /// are authorized to reconnect without PIN. Outbound connections saved in `trusted_peers`
    /// default to `false` so remote hosts we control cannot control our machine back (#22).
    #[serde(default)]
    pub allow_inbound: bool,
}

#[derive(Debug, Clone)]
pub struct DeviceIdentity {
    pub device_id: String,
    pub device_name: String,
    pub cert_der: Vec<u8>,
    pub key_der: Vec<u8>,
    pub cert_fingerprint: String,
    pub iroh_secret: SecretKey,
    pub device_code: String,
    pub wan_config: WanConfig,
    pub config_path: PathBuf,
    pub trusted_peers: HashMap<String, TrustedPeer>,
}

static GLOBAL_CONFIG_DIR: OnceLock<RwLock<Option<PathBuf>>> = OnceLock::new();
static GLOBAL_CACHE_DIR: OnceLock<RwLock<Option<PathBuf>>> = OnceLock::new();

/// Sets process-wide default config and cache directories (primarily for mobile sandboxes such as
/// iOS/Android where `dirs::config_dir()` and `std::env::temp_dir()` are unavailable or unwritable).
pub fn set_global_app_dirs(config_dir: Option<PathBuf>, cache_dir: Option<PathBuf>) {
    let cfg_lock = GLOBAL_CONFIG_DIR.get_or_init(|| RwLock::new(None));
    if let Ok(mut guard) = cfg_lock.write() {
        *guard = config_dir.filter(|p| !p.as_os_str().is_empty());
    }
    let cache_lock = GLOBAL_CACHE_DIR.get_or_init(|| RwLock::new(None));
    if let Ok(mut guard) = cache_lock.write() {
        *guard = cache_dir.filter(|p| !p.as_os_str().is_empty());
    }
}

/// Returns the configured cache directory override, falling back to `std::env::temp_dir()`.
pub fn default_cache_dir() -> PathBuf {
    if let Some(lock) = GLOBAL_CACHE_DIR.get() {
        if let Ok(guard) = lock.read() {
            if let Some(dir) = guard.as_ref() {
                if !dir.as_os_str().is_empty() {
                    return dir.clone();
                }
            }
        }
    }
    std::env::temp_dir()
}

impl DeviceIdentity {
    pub fn default_config_dir() -> PathBuf {
        if let Some(lock) = GLOBAL_CONFIG_DIR.get() {
            if let Ok(guard) = lock.read() {
                if let Some(dir) = guard.as_ref() {
                    if !dir.as_os_str().is_empty() {
                        return dir.clone();
                    }
                }
            }
        }
        if let Ok(custom) = std::env::var("OPENUU_CONFIG_DIR") {
            if !custom.trim().is_empty() {
                return PathBuf::from(custom);
            }
        }
        dirs::config_dir()
            .unwrap_or_else(|| PathBuf::from("."))
            .join("openuu")
    }

    /// Returns the hex/base32 `EndpointId` (Ed25519 public key) used by `iroh`.
    pub fn endpoint_id_str(&self) -> String {
        self.iroh_secret.public().to_string()
    }

    /// Formats the 9-digit device code as `123 456 789` for human display.
    pub fn formatted_device_code(&self) -> String {
        format_device_code(&self.device_code)
    }

    /// Sign an arbitrary message with this device's Ed25519 `iroh::SecretKey`, returning hex signature.
    pub fn sign_hex(&self, message: &[u8]) -> String {
        let sig = self.iroh_secret.sign(message);
        hex::encode(sig.to_bytes())
    }

    /// Load existing device identity from disk (transparently upgrading legacy configs),
    /// self-healing by backing up and regenerating if `identity.json` was truncated/corrupted
    /// (e.g. 0-byte file after an abrupt Windows power loss).
    pub fn load_or_create(config_dir: Option<&Path>, device_name: Option<String>) -> Result<Self> {
        let dir = config_dir
            .map(PathBuf::from)
            .unwrap_or_else(Self::default_config_dir);
        fs::create_dir_all(&dir)?;
        let config_path = dir.join("identity.json");

        if config_path.exists() {
            match Self::try_load_existing(&config_path) {
                Ok(existing) => return Ok(existing),
                Err(_) => {
                    let backup_path = dir.join("identity.json.corrupt");
                    let _ = fs::remove_file(&backup_path);
                    let _ = fs::rename(&config_path, &backup_path);
                }
            }
        }

        let device_id = Uuid::new_v4().to_string();
        let name = device_name.unwrap_or_else(default_hostname);
        let (cert_pem, key_pem, cert_der, key_der) = generate_self_signed(&device_id)?;
        let cert_fingerprint = sha256_hex(&cert_der);
        let iroh_secret = generate_iroh_secret();
        let device_code = derive_device_code(iroh_secret.public().as_bytes());
        let wan_config = WanConfig::default();

        let cfg = DeviceConfig {
            device_id: device_id.clone(),
            device_name: name.clone(),
            cert_pem,
            key_pem,
            iroh_secret_hex: hex::encode(iroh_secret.to_bytes()),
            device_code: device_code.clone(),
            wan_config: wan_config.clone(),
            trusted_peers: HashMap::new(),
        };
        let serialized = serde_json::to_string_pretty(&cfg)
            .map_err(|e| OpenUUError::Crypto(e.to_string()))?;
        write_identity_atomic(&config_path, &serialized)?;

        Ok(Self {
            device_id,
            device_name: name,
            cert_der,
            key_der,
            cert_fingerprint,
            iroh_secret,
            device_code,
            wan_config,
            config_path,
            trusted_peers: HashMap::new(),
        })
    }

    fn try_load_existing(config_path: &Path) -> Result<Self> {
        let raw = fs::read_to_string(config_path)?;
        let mut cfg: DeviceConfig = serde_json::from_str(&raw)
            .map_err(|e| OpenUUError::Crypto(format!("invalid identity.json: {e}")))?;
        if cfg.device_id.trim().is_empty() {
            return Err(OpenUUError::Crypto("empty device_id in identity.json".into()));
        }
        let cert_der = pem_to_der(&cfg.cert_pem)?;
        let key_der = pem_to_der(&cfg.key_pem)?;
        if cert_der.is_empty() || key_der.is_empty() {
            return Err(OpenUUError::Crypto("empty cert/key DER in identity.json".into()));
        }
        let cert_fingerprint = sha256_hex(&cert_der);

        let mut needs_save = false;
        let iroh_secret = match decode_secret_hex(&cfg.iroh_secret_hex) {
            Some(sk) => sk,
            None => {
                let sk = generate_iroh_secret();
                cfg.iroh_secret_hex = hex::encode(sk.to_bytes());
                needs_save = true;
                sk
            }
        };
        let normalized_code = normalize_device_code(&cfg.device_code);
        let device_code = if normalized_code.len() == 9 {
            normalized_code
        } else {
            let derived = derive_device_code(iroh_secret.public().as_bytes());
            cfg.device_code = derived.clone();
            needs_save = true;
            derived
        };

        if cfg.wan_config.coord_url.trim().is_empty() {
            cfg.wan_config.coord_url = DEFAULT_COORD_URL.to_string();
            needs_save = true;
        }
        if cfg.wan_config.relay_url.trim().is_empty()
            && cfg.wan_config.coord_url.trim() == DEFAULT_COORD_URL
        {
            cfg.wan_config.relay_url = DEFAULT_RELAY_URL.to_string();
            needs_save = true;
        }
        if cfg.wan_config.relay_auth_token.trim().is_empty()
            || (cfg.wan_config.relay_url.trim() == DEFAULT_RELAY_URL
                && cfg.wan_config.relay_auth_token.starts_with("ouu_"))
        {
            let default_tok = default_relay_auth_token();
            if !default_tok.is_empty() {
                cfg.wan_config.relay_auth_token = default_tok;
                needs_save = true;
            }
        }

        if needs_save {
            if let Ok(serialized) = serde_json::to_string_pretty(&cfg) {
                let _ = write_identity_atomic(config_path, &serialized);
            }
        }

        Ok(Self {
            device_id: cfg.device_id,
            device_name: cfg.device_name,
            cert_der,
            key_der,
            cert_fingerprint,
            iroh_secret,
            device_code,
            wan_config: cfg.wan_config,
            config_path: config_path.to_path_buf(),
            trusted_peers: cfg.trusted_peers,
        })
    }

    /// Create an ephemeral in-memory identity (useful for tests).
    pub fn ephemeral(device_name: &str) -> Result<Self> {
        let device_id = Uuid::new_v4().to_string();
        let (_cert_pem, _key_pem, cert_der, key_der) = generate_self_signed(&device_id)?;
        let cert_fingerprint = sha256_hex(&cert_der);
        let iroh_secret = generate_iroh_secret();
        let device_code = derive_device_code(iroh_secret.public().as_bytes());
        Ok(Self {
            device_id,
            device_name: device_name.to_string(),
            cert_der,
            key_der,
            cert_fingerprint,
            iroh_secret,
            device_code,
            wan_config: WanConfig::default(),
            config_path: PathBuf::new(),
            trusted_peers: HashMap::new(),
        })
    }

    pub fn rustls_cert_and_key(&self) -> (Vec<CertificateDer<'static>>, PrivateKeyDer<'static>) {
        let cert = CertificateDer::from(self.cert_der.clone());
        let key = PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from(self.key_der.clone()));
        (vec![cert], key)
    }

    /// Cryptographically verify whether a peer is authorized for INBOUND passwordless control
    /// by matching `device_id`, its authenticated TLS certificate fingerprint or `iroh::EndpointId`,
    /// AND explicit inbound authorization (`allow_inbound == true`).
    pub fn is_trusted_authenticated(&self, device_id: &str, verified_peer_key: &str) -> bool {
        if verified_peer_key.is_empty() {
            return false;
        }
        let Some(tp) = self.trusted_peers.get(device_id) else {
            return false;
        };
        if !tp.allow_inbound {
            return false;
        }
        (!tp.endpoint_id.is_empty() && tp.endpoint_id == verified_peer_key)
            || (!tp.cert_fingerprint.is_empty() && tp.cert_fingerprint == verified_peer_key)
    }

    pub fn find_trusted_by_code_or_id(&self, query: &str) -> Option<&TrustedPeer> {
        let norm_code = normalize_device_code(query);
        self.trusted_peers.values().find(|tp| {
            tp.device_id == query
                || (!tp.endpoint_id.is_empty() && tp.endpoint_id == query)
                || (norm_code.len() == 9 && tp.device_code == norm_code)
        })
    }

    pub fn trust_peer(&mut self, mut peer: TrustedPeer) -> Result<()> {
        if peer.last_connected_ms == 0 {
            peer.last_connected_ms = now_epoch_ms();
        }
        if let Some(existing) = self.trusted_peers.get(&peer.device_id) {
            let same_key = (!peer.endpoint_id.is_empty() && peer.endpoint_id == existing.endpoint_id)
                || (!peer.cert_fingerprint.is_empty()
                    && peer.cert_fingerprint == existing.cert_fingerprint)
                || (peer.endpoint_id.is_empty() && peer.cert_fingerprint.is_empty());
            if same_key && existing.allow_inbound {
                peer.allow_inbound = true;
            }
            if peer.cert_fingerprint.is_empty() {
                peer.cert_fingerprint = existing.cert_fingerprint.clone();
            }
            if peer.endpoint_id.is_empty() {
                peer.endpoint_id = existing.endpoint_id.clone();
            }
            if peer.device_code.is_empty() {
                peer.device_code = existing.device_code.clone();
            }
            if peer.last_relay_url.is_empty() {
                peer.last_relay_url = existing.last_relay_url.clone();
            }
            if peer.last_ticket.is_empty() {
                peer.last_ticket = existing.last_ticket.clone();
            }
        }
        self.trusted_peers.insert(peer.device_id.clone(), peer);
        self.persist_to_disk()
    }

    pub fn remove_trusted_peer(&mut self, device_id: &str) -> Result<bool> {
        let removed_mem = self.trusted_peers.remove(device_id).is_some();
        let mut removed_disk = false;
        if !self.config_path.as_os_str().is_empty() && self.config_path.exists() {
            let raw = fs::read_to_string(&self.config_path)?;
            let mut cfg: DeviceConfig = serde_json::from_str(&raw)
                .map_err(|e| OpenUUError::Crypto(e.to_string()))?;
            removed_disk = cfg.trusted_peers.remove(device_id).is_some();
            for (k, v) in &self.trusted_peers {
                cfg.trusted_peers.insert(k.clone(), v.clone());
            }
            self.trusted_peers = cfg.trusted_peers.clone();
            let serialized = serde_json::to_string_pretty(&cfg)
                .map_err(|e| OpenUUError::Crypto(e.to_string()))?;
            write_identity_atomic(&self.config_path, &serialized)?;
        }
        Ok(removed_mem || removed_disk)
    }

    pub fn set_device_code(&mut self, new_code: String) -> Result<()> {
        let norm = normalize_device_code(&new_code);
        if norm.len() == 9 && norm != self.device_code {
            self.device_code = norm;
            self.persist_to_disk()?;
        }
        Ok(())
    }

    pub fn set_wan_config(&mut self, wan_config: WanConfig) -> Result<()> {
        let previous = std::mem::replace(&mut self.wan_config, wan_config);
        if let Err(err) = self.persist_to_disk() {
            self.wan_config = previous;
            return Err(err);
        }
        Ok(())
    }

    fn persist_to_disk(&mut self) -> Result<()> {
        if !self.config_path.as_os_str().is_empty() {
            let mut cfg = if self.config_path.exists() {
                fs::read_to_string(&self.config_path)
                    .ok()
                    .and_then(|raw| serde_json::from_str::<DeviceConfig>(&raw).ok())
                    .unwrap_or_else(|| self.rebuild_device_config())
            } else {
                self.rebuild_device_config()
            };
            cfg.iroh_secret_hex = hex::encode(self.iroh_secret.to_bytes());
            cfg.device_code = self.device_code.clone();
            cfg.wan_config = self.wan_config.clone();
            // Merge rather than overwrite `trusted_peers` so concurrent runtimes never wipe paired peers!
            for (k, v) in &self.trusted_peers {
                let should_replace = cfg
                    .trusted_peers
                    .get(k)
                    .map(|old| v.last_connected_ms >= old.last_connected_ms)
                    .unwrap_or(true);
                if should_replace {
                    cfg.trusted_peers.insert(k.clone(), v.clone());
                }
            }
            self.trusted_peers = cfg.trusted_peers.clone();
            let serialized = serde_json::to_string_pretty(&cfg)
                .map_err(|e| OpenUUError::Crypto(e.to_string()))?;
            write_identity_atomic(&self.config_path, &serialized)?;
        }
        Ok(())
    }

    fn rebuild_device_config(&self) -> DeviceConfig {
        DeviceConfig {
            device_id: self.device_id.clone(),
            device_name: self.device_name.clone(),
            cert_pem: der_to_pem("CERTIFICATE", &self.cert_der),
            key_pem: der_to_pem("PRIVATE KEY", &self.key_der),
            iroh_secret_hex: hex::encode(self.iroh_secret.to_bytes()),
            device_code: self.device_code.clone(),
            wan_config: self.wan_config.clone(),
            trusted_peers: self.trusted_peers.clone(),
        }
    }
}

fn write_identity_atomic(path: &Path, serialized: &str) -> std::io::Result<()> {
    use std::io::Write;

    if let Some(parent) = path.parent() {
        if !parent.as_os_str().is_empty() {
            fs::create_dir_all(parent)?;
        }
    }
    let tmp_name = format!(
        "{}.tmp.{}",
        path.file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("identity.json"),
        std::process::id()
    );
    let tmp_path = path.with_file_name(tmp_name);
    {
        let mut f = fs::File::create(&tmp_path)?;
        f.write_all(serialized.as_bytes())?;
        let _ = f.sync_all();
    }
    if fs::rename(&tmp_path, path).is_err() {
        let res = fs::write(path, serialized);
        let _ = fs::remove_file(&tmp_path);
        return res;
    }
    Ok(())
}

fn der_to_pem(label: &str, der: &[u8]) -> String {
    let b64 = BASE64_STD.encode(der);
    let mut out = format!("-----BEGIN {label}-----\n");
    for chunk in b64.as_bytes().chunks(64) {
        if let Ok(line) = std::str::from_utf8(chunk) {
            out.push_str(line);
            out.push('\n');
        }
    }
    out.push_str(&format!("-----END {label}-----\n"));
    out
}

pub fn now_epoch_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

pub fn generate_pairing_pin() -> String {
    let mut rng = rand::thread_rng();
    format!("{:06}", rng.gen_range(0..1_000_000))
}

/// Generates an 8-character unambiguous alphanumeric password suitable for WAN remote access.
pub fn generate_strong_access_code() -> String {
    const CHARSET: &[u8] = b"ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
    let mut rng = rand::thread_rng();
    (0..8)
        .map(|_| CHARSET[rng.gen_range(0..CHARSET.len())] as char)
        .collect()
}

/// Deterministically derives a 9-digit numeric device code (`100000000`..=`999999999`) from a 32-byte Ed25519 public key.
pub fn derive_device_code(pubkey_bytes: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(b"openuu-device-code-v1:");
    hasher.update(pubkey_bytes);
    let digest = hasher.finalize();
    let num = u64::from_be_bytes([
        digest[0], digest[1], digest[2], digest[3], digest[4], digest[5], digest[6], digest[7],
    ]);
    let code = 100_000_000 + (num % 900_000_000);
    format!("{code:09}")
}

/// Strips spaces and dashes from a user-entered 9-digit device code (`"839 201 475"` -> `"839201475"`).
pub fn normalize_device_code(raw: &str) -> String {
    let trimmed = raw.trim();
    if !trimmed
        .chars()
        .all(|c| c.is_ascii_digit() || c == ' ' || c == '-')
    {
        return String::new();
    }
    trimmed.chars().filter(|c| c.is_ascii_digit()).collect()
}

pub fn format_device_code(code: &str) -> String {
    let digits = normalize_device_code(code);
    if digits.len() == 9 {
        format!("{} {} {}", &digits[0..3], &digits[3..6], &digits[6..9])
    } else {
        code.to_string()
    }
}

pub fn sha256_hex(bytes: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(bytes);
    hex::encode(hasher.finalize())
}

fn generate_iroh_secret() -> SecretKey {
    let mut rng = rand::thread_rng();
    let mut seed = [0u8; 32];
    rng.fill(&mut seed);
    SecretKey::from_bytes(&seed)
}

fn decode_secret_hex(hex_str: &str) -> Option<SecretKey> {
    let bytes = hex::decode(hex_str.trim()).ok()?;
    let arr: [u8; 32] = bytes.try_into().ok()?;
    Some(SecretKey::from_bytes(&arr))
}

fn generate_self_signed(device_id: &str) -> Result<(String, String, Vec<u8>, Vec<u8>)> {
    let key_pair = KeyPair::generate_for(&rcgen::PKCS_ED25519)
        .map_err(|e| OpenUUError::Crypto(format!("keygen failed: {e}")))?;
    let mut params = CertificateParams::new(vec![
        "openuu.local".to_string(),
        format!("{device_id}.openuu.local"),
        "localhost".to_string(),
    ])
    .map_err(|e| OpenUUError::Crypto(format!("cert params failed: {e}")))?;
    params
        .distinguished_name
        .push(rcgen::DnType::CommonName, format!("OpenUU-{device_id}"));

    let cert = params
        .self_signed(&key_pair)
        .map_err(|e| OpenUUError::Crypto(format!("self-sign failed: {e}")))?;

    let cert_der = cert.der().to_vec();
    let key_der = key_pair.serialize_der();
    Ok((cert.pem(), key_pair.serialize_pem(), cert_der, key_der))
}

fn pem_to_der(pem: &str) -> Result<Vec<u8>> {
    let b64: String = pem
        .lines()
        .filter(|l| !l.starts_with("-----"))
        .map(str::trim)
        .collect::<Vec<_>>()
        .join("");
    BASE64_STD
        .decode(b64)
        .map_err(|e| OpenUUError::Crypto(format!("invalid PEM base64: {e}")))
}

fn default_hostname() -> String {
    std::env::var("HOSTNAME")
        .or_else(|_| std::env::var("COMPUTERNAME"))
        .ok()
        .filter(|s| !s.trim().is_empty())
        .or_else(|| {
            if cfg!(target_os = "linux") {
                std::fs::read_to_string("/etc/hostname")
                    .ok()
                    .map(|s| s.trim().to_string())
                    .filter(|s| !s.is_empty())
            } else {
                None
            }
        })
        .unwrap_or_else(|| {
            if cfg!(target_os = "windows") {
                "OpenUU-PC".to_string()
            } else if cfg!(target_os = "linux") {
                "OpenUU-Linux".to_string()
            } else {
                "OpenUU-Mac".to_string()
            }
        })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn physical_route_permission_is_opt_in_and_failed_saves_roll_back() {
        let mut cfg: WanConfig = serde_json::from_str("{}").unwrap();
        assert!(!cfg.allow_direct_interface);
        assert!(!WanConfig::default().allow_direct_interface);
        cfg.allow_direct_interface = true;
        let dir = std::env::temp_dir().join(format!("openuu-route-{}", Uuid::new_v4()));
        let mut id = DeviceIdentity::load_or_create(Some(&dir), None).unwrap();
        id.set_wan_config(cfg.clone()).unwrap();
        let mut loaded = DeviceIdentity::load_or_create(Some(&dir), None).unwrap();
        assert_eq!(loaded.wan_config, cfg);
        loaded.set_wan_config(WanConfig::default()).unwrap();
        loaded.config_path = dir.join("identity.json").join("invalid");
        assert!(loaded.set_wan_config(cfg).is_err());
        assert!(!loaded.wan_config.allow_direct_interface);
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn corrupt_or_zero_byte_identity_self_heals_and_persists_atomically() {
        let dir = std::env::temp_dir().join(format!(
            "openuu-identity-heal-test-{}-{}",
            std::process::id(),
            now_epoch_ms()
        ));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();

        let id_path = dir.join("identity.json");
        // Simulate 0-byte truncated file after unexpected Windows reboot / power loss.
        fs::write(&id_path, b"").unwrap();

        let healed = DeviceIdentity::load_or_create(Some(&dir), Some("Test-PC".into()))
            .expect("0-byte identity.json must self-heal instead of bricking startup");
        assert_eq!(healed.device_code.len(), 9);
        assert!(dir.join("identity.json.corrupt").exists());

        // Subsequent load preserves the healed identity and device code.
        let reloaded = DeviceIdentity::load_or_create(Some(&dir), None).unwrap();
        assert_eq!(reloaded.device_id, healed.device_id);
        assert_eq!(reloaded.device_code, healed.device_code);

        // Simulate NUL-filled / truncated JSON corruption while persisting.
        fs::write(&id_path, b"\0\0\0{broken").unwrap();
        let mut runtime_copy = reloaded;
        runtime_copy
            .set_wan_config(WanConfig::default())
            .expect("persist_to_disk must recover cleanly even if on-disk file was corrupted");
        let after_persist = DeviceIdentity::load_or_create(Some(&dir), None).unwrap();
        assert_eq!(after_persist.device_id, healed.device_id);

        let _ = fs::remove_dir_all(&dir);
    }
}
