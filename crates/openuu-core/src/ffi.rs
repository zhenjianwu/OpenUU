use std::collections::HashMap;
use std::ffi::{CStr, CString};
use std::net::SocketAddr;
use std::os::raw::{c_char, c_void};
use std::path::PathBuf;
use std::slice;
use std::str::FromStr;
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};

use base64::engine::general_purpose::STANDARD as BASE64_STD;
use base64::Engine;
use bytes::Bytes;
use iroh::{EndpointAddr, PublicKey, TransportAddr, Watcher};
use serde::{Deserialize, Serialize};
use tokio::runtime::Runtime;
use tokio::sync::watch;

use crate::discovery::DiscoveryService;
use crate::identity::{
    generate_pairing_pin, generate_strong_access_code, normalize_device_code, now_epoch_ms,
    DeviceIdentity, TrustedPeer, WanConfig,
};
use crate::protocol::{pb, AudioCodec, AudioFrame, VideoCodec, VideoFrame, MAX_AUDIO_FRAME_LEN};
use crate::transport::{
    accept_iroh_incoming_handshake, accept_quinn_incoming_handshake, bind_host_endpoint,
    connect_to_host_pinned, connect_to_host_pinned_with_options, connect_via_iroh_with_progress,
    dial_host_pinned, dial_iroh_with_progress, format_iroh_tunnel_ready_step,
    resolve_host_socket_addr, HostDiagSnapshot, IncomingChannels, LinkDiagReport, PeerSession,
    PendingClientTransport,
};

const HOST_HANDSHAKE_TIMEOUT: Duration = Duration::from_secs(12);
const MAX_CONCURRENT_HOST_HANDSHAKES: usize = 32;
const CLIENT_HANDSHAKE_TIMEOUT: Duration = Duration::from_secs(12);
use crate::wan::{
    bind_iroh_endpoint_with_port, compute_pin_proof_hex, coord_register_heartbeat,
    coord_resolve_batch, coord_resolve_code, coord_resolve_endpoint, is_lan_or_private_ip,
    local_private_ipv4s, parse_custom_relay_urls, probe_host_refresh,
    shares_ipv4_lan_subnet, BatchProbeQueryItem, OpenUUTicket, PinRateLimiter, StunProbeOutcome,
    DEFAULT_IROH_HOST_PORT, RATE_LIMIT_ERR, TICKET_PREFIX, UNIFIED_AUTH_OR_CODE_ERR,
};

pub type OpenUUControlCallback = extern "C" fn(*mut c_void, *const c_char);
pub type OpenUUVideoCallback = extern "C" fn(
    *mut c_void,
    u8,
    u8,
    u32,
    u64,
    u16,
    u16,
    *const u8,
    usize,
);
pub type OpenUUStatusCallback = extern "C" fn(*mut c_void, *const c_char);
pub type OpenUUAudioCallback = extern "C" fn(
    *mut c_void,
    u8,
    u8,
    u8,
    u32,
    u64,
    *const u8,
    usize,
);

type AudioCbSlot = Arc<Mutex<Option<(OpenUUAudioCallback, SendPtr)>>>;

#[derive(Clone, Copy)]
struct SendPtr(usize);

impl SendPtr {
    fn new(ptr: *mut c_void) -> Self {
        Self(ptr as usize)
    }
    fn as_ptr(self) -> *mut c_void {
        self.0 as *mut c_void
    }
}

static SHARED_TOKIO_RT: OnceLock<Runtime> = OnceLock::new();
static SHARED_IDENTITIES: OnceLock<Mutex<HashMap<PathBuf, Arc<Mutex<DeviceIdentity>>>>> =
    OnceLock::new();
static SHARED_DISCOVERIES: OnceLock<Mutex<HashMap<PathBuf, Arc<Mutex<Option<DiscoveryService>>>>>> =
    OnceLock::new();
static SHARED_IROH_STATES: OnceLock<Mutex<HashMap<PathBuf, Arc<SharedIrohState>>>> =
    OnceLock::new();

#[derive(Debug, Clone, PartialEq, Eq)]
struct RelayBindKey {
    relay_url: String,
    relay_auth_token: String,
    allow_insecure_tls: bool,
    allow_direct_interface: bool,
}

impl RelayBindKey {
    fn from_wan(cfg: &WanConfig) -> Self {
        Self {
            relay_url: cfg.relay_url.trim().to_string(),
            relay_auth_token: cfg.relay_auth_token.trim().to_string(),
            allow_insecure_tls: cfg.allow_insecure_tls,
            allow_direct_interface: cfg.allow_direct_interface,
        }
    }
}

const STUN_REFRESH_INTERVAL: Duration = Duration::from_secs(180);
const IDLE_CLIENT_STUN_MAX_AGE: Duration = Duration::from_secs(60);
const RELAY_REPROBE_MIN_INTERVAL: Duration = Duration::from_secs(15);

fn host_refresh_allowed(cfg: &WanConfig, pinned: bool) -> bool {
    (!pinned || cfg.allow_direct_interface)
        && !crate::wan::loopback_only_relays(&parse_custom_relay_urls(&cfg.relay_url))
}

struct SharedIrohEntry {
    endpoint: iroh::Endpoint,
    stun: StunProbeOutcome,
    probe_started: Instant,
    // A fixed-port forwarding candidate is not an observed NAT mapping.
    forwarding_hint: Option<SocketAddr>,
    relay_key: RelayBindKey,
    preferred_port: u16,
    // Each binding has its own signal. A late disconnect from a retired
    // endpoint cannot invalidate or wake its replacement.
    relay_reprobe: watch::Sender<bool>,
}

impl SharedIrohEntry {
    fn can_reuse_idle(&self, shared: &SharedIrohState) -> bool {
        if shared.network_changed_since(self.probe_started) || self.forwarding_hint.is_some() {
            return false;
        }
        if crate::wan::bound_route_stale(&self.endpoint)
            || (!shared.is_in_use() && *self.relay_reprobe.borrow())
        {
            return false;
        }
        // A warm relay can outlive its idle UDP mapping even on the same network.
        // Only refresh on demand, and never rotate a fixed host or a leased endpoint.
        let max_age = if self.stun.external_addrs.is_empty() {
            STUN_REFRESH_INTERVAL
        } else if self.preferred_port != 0 || shared.is_in_use() {
            return true;
        } else {
            IDLE_CLIENT_STUN_MAX_AGE
        };
        // QAD or port mapping can provide an independent candidate. Our own
        // injected addresses also appear in endpoint.addr() and cannot prove freshness.
        if self.probe_started.elapsed() < max_age {
            return true;
        }
        let virtual_ips = crate::wan::local_virtual_interface_ips();
        self.endpoint.addr().ip_addrs().any(|a| {
            a.is_ipv4()
                && !is_lan_or_private_ip(a.ip())
                && !crate::wan::is_unusable_direct_ip(a.ip())
                && !virtual_ips.contains(&a.ip().to_canonical())
                && !self.stun.external_addrs.contains(a)
        })
    }

    fn measured_stun(&self, shared: &SharedIrohState) -> StunProbeOutcome {
        if shared.network_changed_since(self.probe_started) {
            StunProbeOutcome::default()
        } else {
            self.stun.clone()
        }
    }

    // STUN from an ephemeral port can use a different gateway. It cannot
    // disprove a mapping measured on our socket. A real network change,
    // however, invalidates that mapping even when the public IP is unchanged.
    fn update_public_ip(
        &mut self,
        ip: Option<std::net::Ipv4Addr>,
        network_switched: bool,
    ) -> (Vec<SocketAddr>, Option<SocketAddr>) {
        if ip.is_none() && !network_switched {
            return (Vec::new(), None);
        }
        let mut stale = if network_switched {
            std::mem::take(&mut self.stun).external_addrs
        } else {
            Vec::new()
        };
        let new_hint = ip.and_then(|ip| {
            let ip = std::net::IpAddr::V4(ip);
            let fixed = self.preferred_port != 0
                && self
                    .endpoint
                    .bound_sockets()
                    .iter()
                    .any(|sa| sa.is_ipv4() && sa.port() == self.preferred_port);
            // Retain at most one static forwarding hint for e.g. PPPoE
            // changes without a local interface change. Never guess a
            // dynamic port or count the hint as an observed STUN response.
            (fixed && !self.stun.external_addrs.iter().any(|a| a.ip() == ip))
                .then(|| SocketAddr::new(ip, self.preferred_port))
        });
        if self.forwarding_hint == new_hint {
            return (stale, None);
        }
        stale.extend(self.forwarding_hint.take());
        self.forwarding_hint = new_hint;
        // A new static hint may coincide with the previous measured address.
        stale.retain(|addr| Some(*addr) != new_hint);
        (stale, new_hint)
    }
}

/// Process-wide shared `iroh::Endpoint` coordinator keyed by `identity.config_path`.
///
/// `iroh-relay` only keeps ONE active connection per `EndpointId`: whenever a second `iroh::Endpoint`
/// connects using the same `identity.iroh_secret`, the relay deactivates the older connection
/// (`SameEndpointIdConnected`) and routes all incoming relay traffic exclusively to the newest one.
/// Sharing a single bidirectional `iroh::Endpoint` across Host accept, multi-host client sessions,
/// and prewarm guarantees the Host can never be evicted from the relay by its own process.
struct SharedIrohState {
    entry: Mutex<Option<SharedIrohEntry>>,
    init_lock: tokio::sync::Mutex<()>,
    host_leases: AtomicUsize,
    client_leases: AtomicUsize,
    runtime_refs: AtomicUsize,
    #[cfg(feature = "embedded-tsnet")]
    tsnet_warm: Mutex<Option<tokio::task::JoinHandle<std::io::Result<quinn::Endpoint>>>>,
    network_change: watch::Sender<Option<Instant>>,
}

impl SharedIrohState {
    fn new() -> Self {
        Self {
            entry: Mutex::new(None),
            init_lock: tokio::sync::Mutex::new(()),
            host_leases: AtomicUsize::new(0),
            client_leases: AtomicUsize::new(0),
            runtime_refs: AtomicUsize::new(0),
            #[cfg(feature = "embedded-tsnet")]
            tsnet_warm: Mutex::new(None),
            network_change: watch::channel(None).0,
        }
    }

    fn network_changed_since(&self, start: Instant) -> bool {
        self.network_change.borrow().is_some_and(|t| t >= start)
    }

    fn is_in_use(&self) -> bool {
        self.host_leases.load(Ordering::SeqCst) > 0 || self.client_leases.load(Ordering::SeqCst) > 0
    }

    fn has_live_endpoint(&self) -> bool {
        self.entry
            .lock()
            .ok()
            .and_then(|g| g.as_ref().map(|e| !e.endpoint.is_closed()))
            .unwrap_or(false)
    }

    fn current_live_endpoint(&self) -> Option<iroh::Endpoint> {
        self.entry
            .lock()
            .ok()
            .and_then(|g| g.as_ref().filter(|e| !e.endpoint.is_closed()).map(|e| e.endpoint.clone()))
    }

    fn cached_stun_outcome(&self) -> Option<StunProbeOutcome> {
        self.entry
            .lock()
            .ok()
            .and_then(|g| {
                g.as_ref()
                    .filter(|e| !e.endpoint.is_closed())
                    .map(|e| e.measured_stun(self))
            })
    }

    async fn refresh_external_ip(
        &self,
        ep: &iroh::Endpoint,
        ip: Option<std::net::Ipv4Addr>,
        network_switched: bool,
    ) {
        let _guard = self.init_lock.lock().await;
        if ep.is_closed() {
            return;
        }
        let update = self
            .entry
            .lock()
            .ok()
            .and_then(|mut entry| entry.as_mut().map(|e| e.update_public_ip(ip, network_switched)));
        if let Some((stale, hint)) = update {
            // Only edit our injected candidates. Iroh manages QAD and UPnP.
            if let Some(hint) = hint {
                ep.add_external_addr(hint).await;
            }
            for old in stale {
                ep.remove_external_addr(&old).await;
            }
        }
    }
}

struct SharedIrohHostLease(Arc<SharedIrohState>);

impl SharedIrohHostLease {
    fn new(shared: Arc<SharedIrohState>) -> Self {
        shared.host_leases.fetch_add(1, Ordering::SeqCst);
        Self(shared)
    }
}

impl Drop for SharedIrohHostLease {
    fn drop(&mut self) {
        self.0.host_leases.fetch_sub(1, Ordering::SeqCst);
    }
}

struct SharedIrohClientLease {
    shared: Arc<SharedIrohState>,
    relay_reprobe: watch::Sender<bool>,
}

impl SharedIrohClientLease {
    fn new(shared: &Arc<SharedIrohState>, relay_reprobe: &watch::Sender<bool>) -> Self {
        shared.client_leases.fetch_add(1, Ordering::SeqCst);
        Self {
            shared: Arc::clone(shared),
            relay_reprobe: relay_reprobe.clone(),
        }
    }
}

impl Drop for SharedIrohClientLease {
    fn drop(&mut self) {
        self.shared.client_leases.fetch_sub(1, Ordering::SeqCst);
    }
}

enum IrohSession {
    Host(watch::Sender<bool>),
    Client(SharedIrohClientLease),
}

impl IrohSession {
    fn relay_reprobe_signal(&self) -> &watch::Sender<bool> {
        match self {
            Self::Host(signal) => signal,
            Self::Client(lease) => &lease.relay_reprobe,
        }
    }
}

// A closed Iroh connection has no paths and is reported as Relay with
// zero RTT. Only live samples may arm or disarm a relay-only retry.
struct RelayOnlySession {
    signal: watch::Sender<bool>,
    saw_direct: AtomicBool,
}

// Keep the endpoint lease with the installed session. An explicit disconnect
// must release it before a synchronous reconnect, even if the old control
// task has not noticed EOF yet.
struct ActiveIroh {
    _lease: IrohSession,
    relay_only: Option<Arc<RelayOnlySession>>,
}

impl RelayOnlySession {
    fn track(signal: watch::Sender<bool>, initial: crate::wan::LinkMode) -> Option<Self> {
        (initial == crate::wan::LinkMode::WanRelay).then_some(Self {
            signal,
            saw_direct: AtomicBool::new(false),
        })
    }

    fn observe(&self, mode: crate::wan::LinkMode) {
        if mode != crate::wan::LinkMode::WanRelay {
            self.saw_direct.store(true, Ordering::Release);
        }
    }

    fn disconnected(&self) {
        if !self.saw_direct.load(Ordering::Acquire) {
            self.signal.send_replace(true);
        }
    }
}

fn shared_tokio_runtime() -> Option<&'static Runtime> {
    if let Some(rt) = SHARED_TOKIO_RT.get() {
        return Some(rt);
    }
    let created = Runtime::new().ok()?;
    let _ = SHARED_TOKIO_RT.set(created);
    SHARED_TOKIO_RT.get()
}

fn shared_identity_and_discovery(
    config_dir: Option<&std::path::Path>,
    device_name: Option<String>,
) -> Option<(
    Arc<Mutex<DeviceIdentity>>,
    Arc<Mutex<Option<DiscoveryService>>>,
    Arc<SharedIrohState>,
)> {
    let loaded = DeviceIdentity::load_or_create(config_dir, device_name).ok()?;
    let key_path = loaded.config_path.clone();

    let id_map = SHARED_IDENTITIES.get_or_init(|| Mutex::new(HashMap::new()));
    let id_arc = {
        let mut guard = id_map.lock().ok()?;
        guard
            .entry(key_path.clone())
            .or_insert_with(|| Arc::new(Mutex::new(loaded)))
            .clone()
    };

    let disc_map = SHARED_DISCOVERIES.get_or_init(|| Mutex::new(HashMap::new()));
    let disc_arc = {
        let mut guard = disc_map.lock().ok()?;
        guard
            .entry(key_path.clone())
            .or_insert_with(|| Arc::new(Mutex::new(None)))
            .clone()
    };

    let iroh_map = SHARED_IROH_STATES.get_or_init(|| Mutex::new(HashMap::new()));
    let iroh_arc = {
        let mut guard = iroh_map.lock().ok()?;
        guard
            .entry(key_path)
            .or_insert_with(|| Arc::new(SharedIrohState::new()))
            .clone()
    };
    iroh_arc.runtime_refs.fetch_add(1, Ordering::SeqCst);

    // Client-only devices must be able to finish enrollment even if Iroh
    // wins the very first dial. Keep one non-listening endpoint per identity.
    #[cfg(feature = "embedded-tsnet")]
    if crate::tsnet::managed_url().is_some() {
        if let (Some(rt), Some(dir), Ok(mut warm)) =
            (shared_tokio_runtime(), crate::tsnet::state_dir(), iroh_arc.tsnet_warm.lock())
        {
            if warm.is_none() {
                let id = id_arc.lock().unwrap().clone();
                *warm = Some(rt.spawn(async move {
                    crate::tsnet::bind(Some(&id), &dir, 0, None).await
                }));
            }
        }
    }

    Some((id_arc, disc_arc, iroh_arc))
}

// A force-stopped controller can reopen before its previous relay route
// times out. Reserve part of the normal dial budget for one fresh binding.
fn recent_relay_peer(peer: &TrustedPeer, endpoint_id: &str, now_ms: u64) -> bool {
    !endpoint_id.is_empty()
        && peer.endpoint_id == endpoint_id
        && !peer.last_relay_url.is_empty()
        && now_ms.checked_sub(peer.last_connected_ms).is_some_and(|age| age < 300_000)
}

/// Serialize replacement and passive disconnect notifications per runtime.
/// Callback code can send via the slot without acquiring the lifecycle lock.
#[derive(Default)]
struct SessionSlot {
    current: Mutex<Option<Arc<PeerSession>>>,
    // Always access while holding current, including during replacement.
    iroh: Mutex<Option<ActiveIroh>>,
    lifecycle: Mutex<()>,
}

impl SessionSlot {
    // None means a local disconnect. A passive EOF may only retire its own
    // session and must never act on a replacement or a second manual close.
    fn disconnect(&self, expected: Option<&Arc<PeerSession>>) -> bool {
        let Ok(mut current) = self.current.lock() else {
            return false;
        };
        let Some(session) = current.as_ref() else {
            return false;
        };
        if expected.is_some_and(|old| !Arc::ptr_eq(old, session)) {
            return false;
        }
        let binding = self.iroh.lock().ok().and_then(|mut g| g.take());
        if let Some(route) = binding.as_ref().and_then(|b| b.relay_only.as_ref()) {
            // Catch a late migration between the last poll and EOF. Empty
            // paths after close are not evidence either way.
            let direct = session.iroh_connection().is_some_and(|conn| {
                conn.paths()
                    .iter()
                    .any(|p| p.is_selected() && !p.is_relay())
            });
            if !direct && !session.is_webrtc_p2p_active() {
                route.disconnected();
            }
        }
        if expected.is_none() {
            session.close();
        }
        current.take();
        true
    }
}

pub struct OpenUURuntime {
    tokio_rt: &'static Runtime,
    identity: Arc<Mutex<DeviceIdentity>>,
    discovery: Arc<Mutex<Option<DiscoveryService>>>,
    host_endpoint: Mutex<Option<quinn::Endpoint>>,
    shared_iroh: Arc<SharedIrohState>,
    host_iroh_lease: Mutex<Option<SharedIrohHostLease>>,
    host_stop_tx: Mutex<Option<watch::Sender<bool>>>,
    active_session: Arc<SessionSlot>,
    connect_attempt_seq: Arc<AtomicU64>,
    pending_connect_abort: Mutex<Option<tokio::task::AbortHandle>>,
    diag_attempt_seq: Arc<AtomicU64>,
    pending_diag_abort: Mutex<Option<tokio::task::AbortHandle>>,
    host_diag_state: Arc<std::sync::RwLock<HostDiagSnapshot>>,
    audio_cb: AudioCbSlot,
    host_ticket: Arc<Mutex<String>>,
    coord_status: Arc<Mutex<String>>,
    host_running: Arc<AtomicBool>,
    pin_limiter: PinRateLimiter,
    seq: AtomicU64,
}

async fn acquire_shared_iroh_for_host(
    shared: &Arc<SharedIrohState>,
    identity_arc: &Arc<Mutex<DeviceIdentity>>,
    preferred_port: u16,
) -> crate::error::Result<(iroh::Endpoint, StunProbeOutcome, watch::Sender<bool>)> {
    let _guard = shared.init_lock.lock().await;
    let cur_id = identity_arc.lock().unwrap().clone();
    let want_key = RelayBindKey::from_wan(&cur_id.wan_config);

    let mut old_to_close: Option<iroh::Endpoint> = None;
    if let Ok(mut entry_guard) = shared.entry.lock() {
        if let Some(existing) = entry_guard.as_ref() {
            if !existing.endpoint.is_closed() {
                let key_matches = existing.relay_key == want_key;
                let port_matches = preferred_port == 0 || existing.preferred_port == preferred_port;
                let client_in_use = shared.client_leases.load(Ordering::SeqCst) > 0;
                let other_host_in_use = shared.host_leases.load(Ordering::SeqCst) > 1;
                if client_in_use
                    || other_host_in_use
                    || (key_matches && port_matches && existing.can_reuse_idle(shared))
                {
                    return Ok((
                        existing.endpoint.clone(),
                        existing.measured_stun(shared),
                        existing.relay_reprobe.clone(),
                    ));
                }
                if let Some(taken) = entry_guard.take() {
                    old_to_close = Some(taken.endpoint);
                }
            } else {
                entry_guard.take();
            }
        }
    }
    if let Some(old_ep) = old_to_close {
        old_ep.close().await;
    }

    let probe_started = Instant::now();
    let (ep, stun) = bind_iroh_endpoint_with_port(&cur_id, false, true, preferred_port).await?;
    let relay_reprobe = watch::channel(false).0;
    if let Ok(mut entry_guard) = shared.entry.lock() {
        *entry_guard = Some(SharedIrohEntry {
            endpoint: ep.clone(),
            stun: stun.clone(),
            probe_started,
            forwarding_hint: None,
            relay_key: want_key,
            preferred_port,
            relay_reprobe: relay_reprobe.clone(),
        });
    }
    Ok((ep, stun, relay_reprobe))
}

async fn acquire_shared_iroh_for_client(
    shared: &Arc<SharedIrohState>,
    identity_arc: &Arc<Mutex<DeviceIdentity>>,
) -> crate::error::Result<(iroh::Endpoint, SharedIrohClientLease)> {
    let cur_id = identity_arc.lock().unwrap().clone();
    let want_key = RelayBindKey::from_wan(&cur_id.wan_config);

    // Fast path: acquire lease atomically while holding `entry` lock so no concurrent
    // idle-closer can close the endpoint after we borrow it.
    if let Ok(entry_guard) = shared.entry.lock() {
        if let Some(existing) = entry_guard.as_ref() {
            if !existing.endpoint.is_closed()
                && (shared.is_in_use()
                    || (existing.relay_key == want_key && existing.can_reuse_idle(shared)))
            {
                let lease = SharedIrohClientLease::new(shared, &existing.relay_reprobe);
                return Ok((existing.endpoint.clone(), lease));
            }
        }
    }

    let _guard = shared.init_lock.lock().await;
    let cur_id = identity_arc.lock().unwrap().clone();
    let want_key = RelayBindKey::from_wan(&cur_id.wan_config);

    let mut old_to_close: Option<iroh::Endpoint> = None;
    if let Ok(mut entry_guard) = shared.entry.lock() {
        if let Some(existing) = entry_guard.as_ref() {
            if !existing.endpoint.is_closed() {
                if shared.is_in_use()
                    || (existing.relay_key == want_key && existing.can_reuse_idle(shared))
                {
                    let lease = SharedIrohClientLease::new(shared, &existing.relay_reprobe);
                    return Ok((existing.endpoint.clone(), lease));
                }
                if let Some(taken) = entry_guard.take() {
                    old_to_close = Some(taken.endpoint);
                }
            } else {
                entry_guard.take();
            }
        }
    }
    if let Some(old_ep) = old_to_close {
        old_ep.close().await;
    }

    let probe_started = Instant::now();
    let (ep, stun) = bind_iroh_endpoint_with_port(&cur_id, false, false, 0).await?;
    let relay_reprobe = watch::channel(false).0;
    let lease = SharedIrohClientLease::new(shared, &relay_reprobe);
    if let Ok(mut entry_guard) = shared.entry.lock() {
        *entry_guard = Some(SharedIrohEntry {
            endpoint: ep.clone(),
            stun,
            probe_started,
            forwarding_hint: None,
            relay_key: want_key,
            preferred_port: 0,
            relay_reprobe,
        });
    }
    Ok((ep, lease))
}

async fn prewarm_shared_iroh_endpoint(
    shared: &Arc<SharedIrohState>,
    identity_arc: &Arc<Mutex<DeviceIdentity>>,
) -> crate::error::Result<iroh::Endpoint> {
    if let Some(ep) = shared.current_live_endpoint() {
        return Ok(ep);
    }
    let _guard = shared.init_lock.lock().await;
    if let Some(ep) = shared.current_live_endpoint() {
        return Ok(ep);
    }
    // If host is starting/running, let host bind its deterministic port instead of racing it.
    if shared.host_leases.load(Ordering::SeqCst) > 0 {
        return Err(crate::error::OpenUUError::Wan(
            "host iroh endpoint bind in progress".into(),
        ));
    }
    let cur_id = identity_arc.lock().unwrap().clone();
    let want_key = RelayBindKey::from_wan(&cur_id.wan_config);
    let probe_started = Instant::now();
    let (ep, stun) = bind_iroh_endpoint_with_port(&cur_id, false, false, 0).await?;
    if let Ok(mut entry_guard) = shared.entry.lock() {
        *entry_guard = Some(SharedIrohEntry {
            endpoint: ep.clone(),
            stun,
            probe_started,
            forwarding_hint: None,
            relay_key: want_key,
            preferred_port: 0,
            relay_reprobe: watch::channel(false).0,
        });
    }
    Ok(ep)
}

async fn close_shared_iroh_if_idle(shared: &Arc<SharedIrohState>) {
    let _guard = shared.init_lock.lock().await;
    let old = shared.entry.lock().ok().and_then(|mut entry_guard| {
        if shared.is_in_use() {
            return None;
        }
        entry_guard.take().map(|e| e.endpoint)
    });
    if let Some(ep) = old {
        ep.close().await;
    }
}

async fn refresh_or_reset_shared_iroh_after_error(shared: &Arc<SharedIrohState>) {
    refresh_or_reset_shared_iroh(shared, None).await;
}

async fn refresh_or_reset_shared_iroh(shared: &Arc<SharedIrohState>, changed: Option<Instant>) {
    let _guard = shared.init_lock.lock().await;
    let action = shared.entry.lock().ok().and_then(|mut entry_guard| {
        // A concurrent dial may already have rebound on the new network.
        if changed.is_some_and(|t| entry_guard.as_ref().is_some_and(|e| e.probe_started > t)) {
            return None;
        }
        if shared.is_in_use() {
            entry_guard
                .as_ref()
                .filter(|e| !e.endpoint.is_closed())
                .map(|e| (true, e.endpoint.clone()))
        } else {
            entry_guard.take().map(|e| (false, e.endpoint))
        }
    });
    if let Some((keep_open, ep)) = action {
        if keep_open {
            ep.network_change().await;
        } else {
            ep.close().await;
        }
    }
}

fn spawn_shared_iroh_prewarm(rt: &OpenUURuntime) {
    if rt.shared_iroh.has_live_endpoint() || rt.shared_iroh.host_leases.load(Ordering::SeqCst) > 0 {
        return;
    }
    let id_arc = Arc::clone(&rt.identity);
    let shared = Arc::clone(&rt.shared_iroh);
    rt.tokio_rt.spawn(async move {
        if let Ok(ep) = prewarm_shared_iroh_endpoint(&shared, &id_arc).await {
            // Warm up Home Relay WebSocket + QAD/UPnP in background so first Connect has zero cold-start lag
            let _ = tokio::time::timeout(Duration::from_millis(2500), ep.online()).await;
        }
    });
}

impl OpenUURuntime {
    fn next_seq(&self) -> u64 {
        self.seq.fetch_add(1, Ordering::Relaxed)
    }

    fn snapshot_identity(&self) -> DeviceIdentity {
        self.identity.lock().unwrap().clone()
    }

    fn stop_host_wan_signal_and_release_lease(&self) {
        if let Ok(mut tx_guard) = self.host_stop_tx.lock() {
            if let Some(tx) = tx_guard.take() {
                let _ = tx.send(true);
            }
        }
        if let Ok(mut lease_guard) = self.host_iroh_lease.lock() {
            lease_guard.take();
        }
    }

    fn begin_connect_attempt(&self) -> (u64, Arc<AtomicU64>) {
        let attempt_id = self.connect_attempt_seq.fetch_add(1, Ordering::SeqCst) + 1;
        if let Ok(mut guard) = self.pending_connect_abort.lock() {
            if let Some(prev) = guard.take() {
                prev.abort();
            }
        }
        (attempt_id, Arc::clone(&self.connect_attempt_seq))
    }

    fn register_connect_abort(&self, handle: tokio::task::AbortHandle) {
        if let Ok(mut guard) = self.pending_connect_abort.lock() {
            *guard = Some(handle);
        }
    }

    fn cancel_in_flight_connect(&self) {
        self.connect_attempt_seq.fetch_add(1, Ordering::SeqCst);
        if let Ok(mut guard) = self.pending_connect_abort.lock() {
            if let Some(prev) = guard.take() {
                prev.abort();
            }
        }
    }

    fn begin_diag_attempt(&self) -> (u64, Arc<AtomicU64>) {
        let attempt_id = self.diag_attempt_seq.fetch_add(1, Ordering::SeqCst) + 1;
        if let Ok(mut guard) = self.pending_diag_abort.lock() {
            if let Some(prev) = guard.take() {
                prev.abort();
            }
        }
        (attempt_id, Arc::clone(&self.diag_attempt_seq))
    }

    fn register_diag_abort(&self, handle: tokio::task::AbortHandle) {
        if let Ok(mut guard) = self.pending_diag_abort.lock() {
            *guard = Some(handle);
        }
    }

    fn cancel_in_flight_diag(&self) {
        self.diag_attempt_seq.fetch_add(1, Ordering::SeqCst);
        if let Ok(mut guard) = self.pending_diag_abort.lock() {
            if let Some(prev) = guard.take() {
                prev.abort();
            }
        }
    }
}

fn format_nine_digit_code(norm: &str) -> String {
    if norm.len() == 9 {
        format!("{} {} {}", &norm[0..3], &norm[3..6], &norm[6..9])
    } else {
        norm.to_string()
    }
}

#[derive(Serialize)]
struct IdentitySnapshotJson {
    active_peer_id: Option<String>,
    #[cfg(any(target_os = "macos", windows))]
    active_tail_ip: Option<String>,
    device_id: String,
    device_name: String,
    device_code: String,
    formatted_code: String,
    endpoint_id: String,
    host_ticket: String,
    coord_status: String,
    wan_config: WanConfig,
    trusted_peers: Vec<TrustedPeer>,
}

fn deserialize_null_default<'de, D, T>(deserializer: D) -> std::result::Result<T, D::Error>
where
    T: Default + Deserialize<'de>,
    D: serde::Deserializer<'de>,
{
    Ok(Option::<T>::deserialize(deserializer)?.unwrap_or_default())
}

#[derive(Serialize, Deserialize)]
struct WindowSummaryJson {
    window_id: u32,
    #[serde(default)]
    parent_window_id: u32,
    #[serde(default)]
    kind: i32,
    #[serde(default)]
    rel_x: f32,
    #[serde(default)]
    rel_y: f32,
    #[serde(default)]
    width: f32,
    #[serde(default)]
    height: f32,
    #[serde(default, deserialize_with = "deserialize_null_default")]
    title: String,
    #[serde(default, deserialize_with = "deserialize_null_default")]
    icon_png_b64: String,
}

#[derive(Serialize, Deserialize, Clone)]
struct AppWindowBriefJson {
    #[serde(default)]
    window_id: u32,
    #[serde(default, deserialize_with = "deserialize_null_default")]
    title: String,
    #[serde(default)]
    is_minimized: bool,
    #[serde(default)]
    is_fullscreen: bool,
    #[serde(default, deserialize_with = "deserialize_null_default")]
    location_hint: String,
}

#[derive(Serialize, Deserialize)]
struct AppSummaryJson {
    #[serde(default, deserialize_with = "deserialize_null_default")]
    bundle_id: String,
    #[serde(default, deserialize_with = "deserialize_null_default")]
    name: String,
    #[serde(default)]
    pid: u32,
    #[serde(default)]
    window_count: u32,
    #[serde(default, deserialize_with = "deserialize_null_default")]
    icon_png_b64: String,
    #[serde(default)]
    is_installed_only: bool,
    #[serde(default)]
    mru_rank: u32,
    #[serde(default)]
    windows: Vec<AppWindowBriefJson>,
    #[serde(default, deserialize_with = "deserialize_null_default")]
    english_name: String,
    #[serde(default)]
    cannot_quit: bool,
    #[serde(default)]
    zoom_steps: i32,
    #[serde(default)]
    is_zoomable: bool,
}

#[derive(Serialize)]
#[serde(tag = "type", rename_all = "snake_case")]
enum ControlEventJson {
    ListAppsReq {
        include_installed: bool,
    },
    ListAppsResp {
        apps: Vec<AppSummaryJson>,
    },
    StartSession {
        bundle_id: String,
        window_id: u32,
    },
    StopSession {
        window_id: u32,
    },
    Mouse {
        window_id: u32,
        x: f32,
        y: f32,
        event_type: i32,
        button: u32,
        click_count: u32,
        modifiers: u32,
    },
    Scroll {
        window_id: u32,
        x: f32,
        y: f32,
        delta_x: f32,
        delta_y: f32,
        is_continuous: bool,
        modifiers: u32,
        scroll_phase: u32,
        momentum_phase: u32,
    },
    Key {
        window_id: u32,
        key_code: u32,
        is_down: bool,
        is_repeat: bool,
        modifiers: u32,
    },
    TextCommit {
        window_id: u32,
        text: String,
    },
    RequestKeyframe {
        window_id: u32,
    },
    AudioControl {
        audio_enabled: bool,
        mute_host: bool,
    },
    StreamQuality {
        quality_mode: u32,
        max_long_edge: u32,
        max_fps: u32,
        max_bitrate_kbps: u32,
        prefer_hevc: bool,
        hevc_unsupported: bool,
    },
    CongestionHint {
        window_id: u32,
    },
    ResizeWindow {
        window_id: u32,
        width: f32,
        height: f32,
    },
    Notification {
        app_bundle_id: String,
        title: String,
        subtitle: String,
        body: String,
        timestamp_ms: u64,
    },
    BadgeUpdate {
        app_bundle_id: String,
        badge_text: String,
    },
    Cursor {
        kind: String,
        hotspot_x: f32,
        hotspot_y: f32,
    },
    WindowTopology {
        windows: Vec<WindowSummaryJson>,
    },
    ClipboardSync {
        content_hash: String,
        clip_kind: i32,
        text: String,
        mime_type: String,
        image_b64: String,
    },
    FileDrop {
        window_id: u32,
        x: f32,
        y: f32,
        blob_id: String,
        local_path: String,
        total_bytes: u64,
    },
    FileTransferProgress {
        window_id: u32,
        x: f32,
        y: f32,
        blob_id: String,
        filename: String,
        received_bytes: u64,
        total_bytes: u64,
        transfer_state: u32,
    },
    RelayBudget(crate::transport::RelayBudget),
    LinkQuality {
        link_mode: String,
        link_transport: crate::wan::LinkTransport,
        rtt_ms: u32,
        remote_addr: String,
        peer_os: String,
        physical_lan: bool,
    },
    MobileViewport {
        enabled: bool,
        canvas_width_pt: f32,
        canvas_height_pt: f32,
        device_pixel_ratio: f32,
        preferred_base_width: u32,
        device_kind: String,
        target_window_id: u32,
        font_zoom_delta: i32,
        has_default_zoom_override: bool,
        default_zoom_steps: i32,
        height_overflow_policy: u32,
        defer_restore_until_disconnect: bool,
        has_disconnect_grace_override: bool,
        disconnect_grace_secs: u32,
        force_restore_all: bool,
    },
    AppAction {
        action: i32,
        bundle_id: String,
        pid: u32,
        window_id: u32,
    },
    HostScreenPowerReq {
        screen_off: bool,
    },
    HostScreenPowerState {
        supported: bool,
        allowed_by_host: bool,
        physical_lan: bool,
        screen_off_active: bool,
        status_hint: String,
    },
    Other {
        debug: String,
    },
}

fn envelope_to_json(env: &pb::ControlEnvelope) -> String {
    let evt = match &env.payload {
        Some(pb::control_envelope::Payload::ListAppsReq(req)) => ControlEventJson::ListAppsReq {
            include_installed: req.include_installed,
        },
        Some(pb::control_envelope::Payload::ListAppsResp(resp)) => {
            ControlEventJson::ListAppsResp {
                apps: resp
                    .apps
                    .iter()
                    .map(|a| AppSummaryJson {
                        bundle_id: a.bundle_id.clone(),
                        name: a.name.clone(),
                        pid: a.pid,
                        window_count: a.window_count,
                        icon_png_b64: a.icon_png_b64.clone(),
                        is_installed_only: a.is_installed_only,
                        mru_rank: a.mru_rank,
                        windows: a
                            .windows
                            .iter()
                            .map(|w| AppWindowBriefJson {
                                window_id: w.window_id,
                                title: w.title.clone(),
                                is_minimized: w.is_minimized,
                                is_fullscreen: w.is_fullscreen,
                                location_hint: w.location_hint.clone(),
                            })
                            .collect(),
                        english_name: a.english_name.clone(),
                        cannot_quit: a.cannot_quit,
                        zoom_steps: a.zoom_steps,
                        is_zoomable: a.is_zoomable,
                    })
                    .collect(),
            }
        }
        Some(pb::control_envelope::Payload::StartSession(req)) => ControlEventJson::StartSession {
            bundle_id: req.bundle_id.clone(),
            window_id: req.window_id,
        },
        Some(pb::control_envelope::Payload::StopSession(req)) => ControlEventJson::StopSession {
            window_id: req.window_id,
        },
        Some(pb::control_envelope::Payload::MouseEvent(m)) => ControlEventJson::Mouse {
            window_id: m.window_id,
            x: m.x,
            y: m.y,
            event_type: m.r#type,
            button: m.button,
            click_count: m.click_count,
            modifiers: m.modifiers,
        },
        Some(pb::control_envelope::Payload::ScrollEvent(s)) => ControlEventJson::Scroll {
            window_id: s.window_id,
            x: s.x,
            y: s.y,
            delta_x: s.delta_x,
            delta_y: s.delta_y,
            is_continuous: s.is_continuous,
            modifiers: s.modifiers,
            scroll_phase: s.scroll_phase,
            momentum_phase: s.momentum_phase,
        },
        Some(pb::control_envelope::Payload::KeyEvent(k)) => ControlEventJson::Key {
            window_id: k.window_id,
            key_code: k.key_code,
            is_down: k.is_down,
            is_repeat: k.is_repeat,
            modifiers: k.modifiers,
        },
        Some(pb::control_envelope::Payload::TextCommit(t)) => ControlEventJson::TextCommit {
            window_id: t.window_id,
            text: t.text.clone(),
        },
        Some(pb::control_envelope::Payload::RequestKeyframe(r)) => {
            ControlEventJson::RequestKeyframe {
                window_id: r.window_id,
            }
        }
        Some(pb::control_envelope::Payload::AudioControl(ac)) => ControlEventJson::AudioControl {
            audio_enabled: ac.enabled,
            mute_host: ac.mute_host,
        },
        Some(pb::control_envelope::Payload::StreamQuality(sq)) => ControlEventJson::StreamQuality {
            quality_mode: sq.quality_mode,
            max_long_edge: sq.max_long_edge,
            max_fps: sq.max_fps,
            max_bitrate_kbps: sq.max_bitrate_kbps,
            prefer_hevc: sq.prefer_hevc,
            hevc_unsupported: sq.hevc_unsupported,
        },
        Some(pb::control_envelope::Payload::Notification(n)) => ControlEventJson::Notification {
            app_bundle_id: n.app_bundle_id.clone(),
            title: n.title.clone(),
            subtitle: n.subtitle.clone(),
            body: n.body.clone(),
            timestamp_ms: n.timestamp_ms,
        },
        Some(pb::control_envelope::Payload::BadgeUpdate(b)) => ControlEventJson::BadgeUpdate {
            app_bundle_id: b.app_bundle_id.clone(),
            badge_text: b.badge_text.clone(),
        },
        Some(pb::control_envelope::Payload::CursorUpdate(c)) => ControlEventJson::Cursor {
            kind: c.kind.clone(),
            hotspot_x: c.hotspot_x,
            hotspot_y: c.hotspot_y,
        },
        Some(pb::control_envelope::Payload::WindowTopology(wt)) => {
            ControlEventJson::WindowTopology {
                windows: wt
                    .windows
                    .iter()
                    .map(|w| WindowSummaryJson {
                        window_id: w.window_id,
                        parent_window_id: w.parent_window_id,
                        kind: w.kind,
                        rel_x: w.rel_x,
                        rel_y: w.rel_y,
                        width: w.width,
                        height: w.height,
                        title: w.title.clone(),
                        icon_png_b64: w.icon_png_b64.clone(),
                    })
                    .collect(),
            }
        }
        Some(pb::control_envelope::Payload::ResizeWindow(rw)) => ControlEventJson::ResizeWindow {
            window_id: rw.window_id,
            width: rw.width,
            height: rw.height,
        },
        Some(pb::control_envelope::Payload::ClipboardSync(cb)) => ControlEventJson::ClipboardSync {
            content_hash: cb.content_hash.clone(),
            clip_kind: cb.kind,
            text: cb.text.clone(),
            mime_type: cb.mime_type.clone(),
            image_b64: if cb.image_data.is_empty() {
                String::new()
            } else {
                BASE64_STD.encode(&cb.image_data)
            },
        },
        Some(pb::control_envelope::Payload::FileDrop(fd)) => {
            if fd.state == 0 {
                ControlEventJson::FileDrop {
                    window_id: fd.window_id,
                    x: fd.x,
                    y: fd.y,
                    blob_id: fd.blob_id.clone(),
                    local_path: fd.filename.clone(),
                    total_bytes: fd.total_bytes,
                }
            } else {
                ControlEventJson::FileTransferProgress {
                    window_id: fd.window_id,
                    x: fd.x,
                    y: fd.y,
                    blob_id: fd.blob_id.clone(),
                    filename: fd.filename.clone(),
                    received_bytes: fd.received_bytes,
                    total_bytes: fd.total_bytes,
                    transfer_state: fd.state,
                }
            }
        }
        Some(pb::control_envelope::Payload::MobileViewport(mv)) => {
            ControlEventJson::MobileViewport {
                enabled: mv.enabled,
                canvas_width_pt: mv.canvas_width_pt,
                canvas_height_pt: mv.canvas_height_pt,
                device_pixel_ratio: mv.device_pixel_ratio,
                preferred_base_width: mv.preferred_base_width,
                device_kind: mv.device_kind.clone(),
                target_window_id: mv.target_window_id,
                font_zoom_delta: mv.font_zoom_delta,
                has_default_zoom_override: mv.has_default_zoom_override,
                default_zoom_steps: mv.default_zoom_steps,
                height_overflow_policy: mv.height_overflow_policy,
                defer_restore_until_disconnect: mv.defer_restore_until_disconnect,
                has_disconnect_grace_override: mv.has_disconnect_grace_override,
                disconnect_grace_secs: mv.disconnect_grace_secs,
                force_restore_all: mv.force_restore_all,
            }
        }
        Some(pb::control_envelope::Payload::AppAction(aa)) => ControlEventJson::AppAction {
            action: aa.action,
            bundle_id: aa.bundle_id.clone(),
            pid: aa.pid,
            window_id: aa.window_id,
        },
        Some(pb::control_envelope::Payload::HostScreenPowerReq(req)) => {
            ControlEventJson::HostScreenPowerReq {
                screen_off: req.screen_off,
            }
        }
        Some(pb::control_envelope::Payload::HostScreenPowerState(st)) => {
            ControlEventJson::HostScreenPowerState {
                supported: st.supported,
                allowed_by_host: st.allowed_by_host,
                physical_lan: st.physical_lan,
                screen_off_active: st.screen_off_active,
                status_hint: st.status_hint.clone(),
            }
        }
        other => ControlEventJson::Other {
            debug: format!("{other:?}"),
        },
    };
    serde_json::to_string(&evt).unwrap_or_else(|_| "{}".to_string())
}

fn emit_status(cb: Option<OpenUUStatusCallback>, ctx: SendPtr, msg: &str) {
    if let Some(cb) = cb {
        if let Ok(cstr) = CString::new(msg) {
            cb(ctx.as_ptr(), cstr.as_ptr());
        }
    }
}

fn emit_control_json(cb: Option<OpenUUControlCallback>, ctx: SendPtr, evt: &ControlEventJson) {
    if let Some(cb) = cb {
        if let Ok(json) = serde_json::to_string(evt) {
            if let Ok(cstr) = CString::new(json) {
                cb(ctx.as_ptr(), cstr.as_ptr());
            }
        }
    }
}

// Closing a QUIC connection does not clear its already buffered callbacks.
// A weak identity check lets old readers exit without extending session life.
fn is_current_session<T>(slot: &Mutex<Option<Arc<T>>>, expected: &std::sync::Weak<T>) -> bool {
    slot.lock().ok().is_some_and(|g| {
        g.as_ref().is_some_and(|s| std::ptr::eq(Arc::as_ptr(s), expected.as_ptr()))
    })
}

/// Installs `session` into `active_session` BEFORE emitting `connected_msg`, ensuring any immediate
/// `openuu_send_app_list_json` / `openuu_request_app_list` triggered from `on_status` finds the live session,
/// then spawns control/video/audio forwarders and periodic link-quality observers.
fn attach_session_callbacks(
    session: Arc<PeerSession>,
    mut channels: IncomingChannels,
    active_session: Arc<SessionSlot>,
    audio_cb_slot: AudioCbSlot,
    on_control: Option<OpenUUControlCallback>,
    on_video: Option<OpenUUVideoCallback>,
    on_status: Option<OpenUUStatusCallback>,
    ctx: SendPtr,
    connected_msg: &str,
    disconnect_msg: &'static str,
    iroh: Option<IrohSession>,
) {
    // The host advances its capture generation synchronously in on_status.
    // Do not let a retiring encoder write into the newly published session.
    let lifecycle = active_session.lifecycle.lock().unwrap();
    session.switching_capture.store(true, Ordering::Release);
    let initial_link = session.link_telemetry();
    let monitor_video = matches!(iroh, Some(IrohSession::Host(_)));
    let relay_only = session
        .iroh_connection()
        .filter(|conn| conn.paths().iter().any(|p| p.is_selected() && p.is_relay()))
        .and(iroh.as_ref())
        .and_then(|lease| {
            RelayOnlySession::track(lease.relay_reprobe_signal().clone(), initial_link.mode)
        })
        .map(Arc::new);
    if let Ok(mut guard) = active_session.current.lock() {
        if let Some(prev) = guard.replace(Arc::clone(&session)) {
            prev.close();
        }
        *active_session.iroh.lock().unwrap() = iroh.map(|lease| ActiveIroh {
            _lease: lease,
            relay_only: relay_only.clone(),
        });
    }

    if !connected_msg.is_empty() {
        emit_status(on_status, ctx, connected_msg);
    }

    session.switching_capture.store(false, Ordering::Release);
    let identity = Arc::downgrade(&session);
    let current = move |slot: &SessionSlot| is_current_session(&slot.current, &identity);
    if !current(&active_session) {
        return;
    }

    // Emit initial link quality immediately
    let peer_os_str = session.peer_os().to_string();
    emit_control_json(
        on_control,
        ctx,
        &ControlEventJson::LinkQuality {
            link_mode: initial_link.mode.as_str().to_string(),
            link_transport: initial_link.link_transport,
            rtt_ms: initial_link.rtt_ms,
            remote_addr: initial_link.remote_addr.clone(),
            peer_os: peer_os_str.clone(),
            physical_lan: initial_link.physical_lan,
        },
    );

    let mut last_budget = crate::transport::RelayBudget::default();
    let mut last_path = if monitor_video { session.video_path() } else { Default::default() };
    if last_path.mode() == Some(initial_link.mode) {
        last_budget = session.relay_budget_for(last_path);
    }
    if last_budget != Default::default() {
        emit_control_json(on_control, ctx, &ControlEventJson::RelayBudget(last_budget));
    }
    drop(lifecycle);
    let session_alive = Arc::new(AtomicBool::new(true));
    let alive_ctrl = Arc::clone(&session_alive);
    let session_for_ctrl = Arc::clone(&session);
    let active_for_ctrl = Arc::clone(&active_session);
    let current_ctrl = current.clone();
    tokio::spawn(async move {
        loop {
            tokio::select! {
                env = channels.control_rx.recv() => {
                    let Some(env) = env else { break };
                    if let Some(cb) = on_control {
                        let json = envelope_to_json(&env);
                        if let Ok(cstr) = CString::new(json) {
                            if !current_ctrl(&active_for_ctrl) { break; }
                            cb(ctx.as_ptr(), cstr.as_ptr());
                        }
                    }
                }
                window_id = session_for_ctrl.congestion_hint() => {
                    if current_ctrl(&active_for_ctrl) {
                        emit_control_json(on_control, ctx, &ControlEventJson::CongestionHint { window_id });
                    }
                }
            }
        }
        alive_ctrl.store(false, Ordering::Relaxed);
        // Only clear `active_session` and emit `disconnect_msg` if THIS session is still the
        // active one. A replaced session (or one already closed via `openuu_disconnect` /
        // `openuu_stop_host`) must not emit a spurious disconnect that tears down a live successor.
        let _lifecycle = active_for_ctrl.lifecycle.lock().unwrap();
        if active_for_ctrl.disconnect(Some(&session_for_ctrl)) {
            emit_status(on_status, ctx, disconnect_msg);
        }
    });

    let active_for_video = Arc::clone(&active_session);
    let current_video = current.clone();
    tokio::spawn(async move {
        while let Some(frame) = channels.video_rx.recv().await {
            if !current_video(&active_for_video) {
                break;
            }
            if let Some(cb) = on_video {
                cb(
                    ctx.as_ptr(),
                    frame.codec as u8,
                    frame.flags,
                    frame.window_id,
                    frame.timestamp_us,
                    frame.width,
                    frame.height,
                    frame.payload.as_ptr(),
                    frame.payload.len(),
                );
            }
        }
    });

    let active_for_audio = Arc::clone(&active_session);
    tokio::spawn(async move {
        while let Some(frame) = channels.audio_rx.recv().await {
            if !current(&active_for_audio) {
                break;
            }
            let entry = audio_cb_slot.lock().ok().and_then(|g| *g);
            if let Some((cb, audio_ctx)) = entry {
                cb(
                    audio_ctx.as_ptr(),
                    frame.codec as u8,
                    frame.flags,
                    frame.channels,
                    frame.sample_rate,
                    frame.timestamp_us,
                    frame.payload.as_ptr(),
                    frame.payload.len(),
                );
            }
        }
    });

    // Link path & RTT monitor (detects seamless Relay -> Direct P2P upgrade!)
    let active_for_link = Arc::clone(&active_session);
    tokio::spawn(async move {
        let mut last_mode = initial_link.mode;
        let mut last_transport = initial_link.link_transport;
        let mut last_rtt = initial_link.rtt_ms;
        let mut last_physical_lan = initial_link.physical_lan;
        let mut last_full_check = Instant::now();
        let poll_interval = if monitor_video {
            Duration::from_millis(crate::transport::RELAY_POLL_MS)
        } else {
            Duration::from_secs(2)
        };
        loop {
            // Wake on a selected relay/IP change without increasing the
            // background RTT polling rate. Ignore standby paths.
            if let Some(conn) = session
                .iroh_connection()
                .filter(|_| !monitor_video && !session.is_webrtc_p2p_active())
            {
                let was_relay = last_mode == crate::wan::LinkMode::WanRelay;
                let mut paths = conn.paths_stream();
                let change = paths.wait_any(|p| p.is_selected() && p.is_relay() != was_relay);
                if let Ok(None) = tokio::time::timeout(poll_interval, change).await {
                    break;
                }
            } else {
                tokio::time::sleep(poll_interval).await;
            }
            if !session_alive.load(Ordering::Relaxed) {
                break;
            }
            let path = if monitor_video { session.video_path() } else { Default::default() };
            let budget = if monitor_video { session.relay_budget_for(path) } else { last_budget };
            // A host can pack seconds of video into QUIC before the usual
            // two-second update. Fast-track a path switch or a sharp RTT rise.
            // Keep small changes and quality increases on the slower cadence.
            if monitor_video && last_full_check.elapsed() < Duration::from_secs(2) {
                let changed = path.mode() != last_path.mode();
                let worsening = path.rtt().is_some_and(|ms| last_rtt < 260 && ms >= last_rtt + 60);
                if !changed && !worsening && budget == last_budget {
                    continue;
                }
            }
            last_full_check = Instant::now();
            let still_active = active_for_link.current
                .lock()
                .ok()
                .and_then(|g| g.as_ref().map(|cur| Arc::ptr_eq(cur, &session)))
                .unwrap_or(false);
            if !still_active {
                break;
            }
            let cur = session.link_telemetry();
            if let Some(route) = &relay_only {
                route.observe(cur.mode);
            }
            let migrated = cur.mode != last_mode;
            let rtt_diff = cur.rtt_ms.abs_diff(last_rtt);
            if migrated || cur.link_transport != last_transport
                || cur.physical_lan != last_physical_lan || rtt_diff >= 8
            {
                last_mode = cur.mode;
                last_transport = cur.link_transport;
                last_rtt = cur.rtt_ms;
                last_physical_lan = cur.physical_lan;
                emit_control_json(
                    on_control,
                    ctx,
                    &ControlEventJson::LinkQuality {
                        link_mode: cur.mode.as_str().to_string(),
                        link_transport: cur.link_transport,
                        rtt_ms: cur.rtt_ms,
                        remote_addr: cur.remote_addr,
                        peer_os: peer_os_str.clone(),
                        physical_lan: cur.physical_lan,
                    },
                );
            }
            // Link mode must arrive before the caps, including after migration.
            if monitor_video && (path.mode().is_some_and(|mode| mode != cur.mode)
                || path.mode() != session.video_path().mode())
            {
                // Migration raced with this poll. Re-sample before applying a cap.
                last_full_check = Instant::now() - Duration::from_secs(2);
                continue;
            }
            let controller_changed = path.mode() != last_path.mode();
            last_path = path;
            if budget != last_budget || (monitor_video && (migrated || controller_changed) && budget != Default::default()) {
                emit_control_json(on_control, ctx, &ControlEventJson::RelayBudget(budget));
                last_budget = budget;
            }
        }
    });
}

#[no_mangle]
pub unsafe extern "C" fn openuu_init_android_tls(
    jni_env: *mut c_void,
    app_context: *mut c_void,
) -> i32 {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        #[cfg(target_os = "android")]
        {
            if jni_env.is_null() || app_context.is_null() {
                return -1;
            }
            let mut unowned_env = jni::EnvUnowned::from_raw(jni_env as *mut jni::sys::JNIEnv);
            let ok = unowned_env
                .with_env(|env| -> Result<bool, jni::errors::Error> {
                    let context =
                        jni::objects::JObject::from_raw(env, app_context as jni::sys::jobject);
                    rustls_platform_verifier::android::init_with_env(env, context)?;
                    Ok(true)
                })
                .resolve::<jni::errors::LogErrorAndDefault>();
            if ok {
                0
            } else {
                -2
            }
        }
        #[cfg(not(target_os = "android"))]
        {
            let _ = (jni_env, app_context);
            0
        }
    }))
    .unwrap_or(-99)
}

#[no_mangle]
pub unsafe extern "C" fn openuu_set_app_dirs(
    config_dir: *const c_char,
    cache_dir: *const c_char,
) -> i32 {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let cfg = if config_dir.is_null() {
            None
        } else {
            match CStr::from_ptr(config_dir).to_str() {
                Ok(s) if !s.trim().is_empty() => Some(PathBuf::from(s.trim())),
                Ok(_) => None,
                Err(_) => return -1,
            }
        };
        let cache = if cache_dir.is_null() {
            None
        } else {
            match CStr::from_ptr(cache_dir).to_str() {
                Ok(s) if !s.trim().is_empty() => Some(PathBuf::from(s.trim())),
                Ok(_) => None,
                Err(_) => return -2,
            }
        };
        crate::identity::set_global_app_dirs(cfg, cache);
        0
    }))
    .unwrap_or(-99)
}

#[no_mangle]
pub unsafe extern "C" fn openuu_runtime_create(device_name: *const c_char) -> *mut OpenUURuntime {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let name = if device_name.is_null() {
            None
        } else {
            CStr::from_ptr(device_name)
                .to_str()
                .ok()
                .filter(|s| !s.is_empty())
                .map(String::from)
        };
        let Some(tokio_rt) = shared_tokio_runtime() else {
            return std::ptr::null_mut();
        };
        let Some((identity, discovery, shared_iroh)) = shared_identity_and_discovery(None, name)
        else {
            return std::ptr::null_mut();
        };
        let rt = Box::new(OpenUURuntime {
            tokio_rt,
            identity,
            discovery,
            host_endpoint: Mutex::new(None),
            shared_iroh,
            host_iroh_lease: Mutex::new(None),
            host_stop_tx: Mutex::new(None),
            active_session: Arc::new(SessionSlot::default()),
            connect_attempt_seq: Arc::new(AtomicU64::new(0)),
            pending_connect_abort: Mutex::new(None),
            diag_attempt_seq: Arc::new(AtomicU64::new(0)),
            pending_diag_abort: Mutex::new(None),
            host_diag_state: Arc::new(std::sync::RwLock::new(HostDiagSnapshot::default())),
            audio_cb: Arc::new(Mutex::new(None)),
            host_ticket: Arc::new(Mutex::new(String::new())),
            coord_status: Arc::new(Mutex::new("未启动".to_string())),
            host_running: Arc::new(AtomicBool::new(false)),
            pin_limiter: PinRateLimiter::default(),
            seq: AtomicU64::new(10),
        });
        Box::into_raw(rt)
    }))
    .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub unsafe extern "C" fn openuu_runtime_create_with_dir(
    device_name: *const c_char,
    config_dir: *const c_char,
) -> *mut OpenUURuntime {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let name = if device_name.is_null() {
            None
        } else {
            CStr::from_ptr(device_name)
                .to_str()
                .ok()
                .filter(|s| !s.is_empty())
                .map(String::from)
        };
        let dir_path = if config_dir.is_null() {
            None
        } else {
            CStr::from_ptr(config_dir)
                .to_str()
                .ok()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(PathBuf::from)
        };
        let Some(tokio_rt) = shared_tokio_runtime() else {
            return std::ptr::null_mut();
        };
        let Some((identity, discovery, shared_iroh)) =
            shared_identity_and_discovery(dir_path.as_deref(), name)
        else {
            return std::ptr::null_mut();
        };
        let rt = Box::new(OpenUURuntime {
            tokio_rt,
            identity,
            discovery,
            host_endpoint: Mutex::new(None),
            shared_iroh,
            host_iroh_lease: Mutex::new(None),
            host_stop_tx: Mutex::new(None),
            active_session: Arc::new(SessionSlot::default()),
            connect_attempt_seq: Arc::new(AtomicU64::new(0)),
            pending_connect_abort: Mutex::new(None),
            diag_attempt_seq: Arc::new(AtomicU64::new(0)),
            pending_diag_abort: Mutex::new(None),
            host_diag_state: Arc::new(std::sync::RwLock::new(HostDiagSnapshot::default())),
            audio_cb: Arc::new(Mutex::new(None)),
            host_ticket: Arc::new(Mutex::new(String::new())),
            coord_status: Arc::new(Mutex::new("未启动".to_string())),
            host_running: Arc::new(AtomicBool::new(false)),
            pin_limiter: PinRateLimiter::default(),
            seq: AtomicU64::new(10),
        });
        Box::into_raw(rt)
    }))
    .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub unsafe extern "C" fn openuu_runtime_destroy(rt: *mut OpenUURuntime) {
    if !rt.is_null() {
        let boxed = Box::from_raw(rt);
        boxed.cancel_in_flight_connect();
        boxed.cancel_in_flight_diag();
        boxed.host_running.store(false, Ordering::SeqCst);
        boxed.active_session.disconnect(None);
        boxed.stop_host_wan_signal_and_release_lease();
        let prev_refs = boxed.shared_iroh.runtime_refs.fetch_sub(1, Ordering::SeqCst);
        if prev_refs <= 1 {
            #[cfg(feature = "embedded-tsnet")]
            if let Ok(mut warm) = boxed.shared_iroh.tsnet_warm.lock() {
                if boxed.shared_iroh.runtime_refs.load(Ordering::SeqCst) == 0 {
                    if let Some(handle) = warm.take() { handle.abort(); }
                }
            }
            let shared = Arc::clone(&boxed.shared_iroh);
            boxed.tokio_rt.spawn(async move {
                close_shared_iroh_if_idle(&shared).await;
            });
        }
        drop(boxed);
    }
}

#[no_mangle]
pub unsafe extern "C" fn openuu_get_identity_json(rt: *mut OpenUURuntime) -> *mut c_char {
    if rt.is_null() {
        return std::ptr::null_mut();
    }
    let rt = &*rt;
    let id = rt.snapshot_identity();
    let host_ticket = rt
        .host_ticket
        .lock()
        .ok()
        .map(|g| g.clone())
        .unwrap_or_default();
    let coord_status = rt
        .coord_status
        .lock()
        .ok()
        .map(|g| g.clone())
        .unwrap_or_default();
    let mut trusted: Vec<TrustedPeer> = id.trusted_peers.values().cloned().collect();
    trusted.sort_by(|a, b| b.last_connected_ms.cmp(&a.last_connected_ms));

    // Trust history is shared between concurrent sessions. Match the active
    // transport instead of guessing from the most recently updated record.
    let active = rt.active_session.current.lock().ok().and_then(|g| g.clone());
    let snap = IdentitySnapshotJson {
        active_peer_id: active.as_ref().map(|s| s.peer_device_id.clone()),
        #[cfg(any(target_os = "macos", windows))]
        active_tail_ip: active.and_then(|s| {
            let ip = s.link_telemetry().remote_addr.parse::<SocketAddr>().ok()?.ip();
            crate::tailscale::path(ip).map(|_| ip.to_string())
        }),
        device_id: id.device_id.clone(),
        device_name: id.device_name.clone(),
        device_code: id.device_code.clone(),
        formatted_code: id.formatted_device_code(),
        endpoint_id: id.endpoint_id_str(),
        host_ticket,
        coord_status,
        wan_config: id.wan_config,
        trusted_peers: trusted,
    };
    let json = serde_json::to_string(&snap).unwrap_or_else(|_| "{}".to_string());
    CString::new(json)
        .map(|s| s.into_raw())
        .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub unsafe extern "C" fn openuu_set_wan_config_json(
    rt: *mut OpenUURuntime,
    wan_json: *const c_char,
) -> i32 {
    if rt.is_null() || wan_json.is_null() {
        return -1;
    }
    let rt = &*rt;
    let Ok(json_str) = CStr::from_ptr(wan_json).to_str() else {
        return -2;
    };
    let Ok(mut cfg) = serde_json::from_str::<WanConfig>(json_str) else {
        return -3;
    };
    if cfg.relay_url.trim() == crate::identity::DEFAULT_RELAY_URL
        && cfg.relay_auth_token.trim().is_empty()
    {
        cfg.relay_auth_token = crate::identity::default_relay_auth_token();
    }
    let relay_changed = if let Ok(mut guard) = rt.identity.lock() {
        if guard.wan_config == cfg {
            return 0;
        }
        let changed = RelayBindKey::from_wan(&guard.wan_config) != RelayBindKey::from_wan(&cfg);
        if guard.set_wan_config(cfg).is_err() {
            return -4;
        }
        changed
    } else {
        return -4;
    };
    // Only reset the shared iroh endpoint when bind settings actually changed AND no host or
    // active client session is currently using it (avoids evicting our own host from the relay).
    if relay_changed {
        let shared = Arc::clone(&rt.shared_iroh);
        rt.tokio_rt.spawn(async move {
            close_shared_iroh_if_idle(&shared).await;
        });
    }
    0
}

#[no_mangle]
pub unsafe extern "C" fn openuu_remove_trusted_peer(
    rt: *mut OpenUURuntime,
    device_id: *const c_char,
) -> i32 {
    if rt.is_null() || device_id.is_null() {
        return -1;
    }
    let rt = &*rt;
    let Ok(id_str) = CStr::from_ptr(device_id).to_str() else {
        return -2;
    };
    let Ok(mut guard) = rt.identity.lock() else {
        return -3;
    };
    match guard.remove_trusted_peer(id_str) {
        Ok(true) => 0,
        Ok(false) => 1,
        Err(_) => -4,
    }
}

#[derive(Deserialize)]
struct DeviceProbeQuery {
    #[serde(default, deserialize_with = "deserialize_null_default")]
    id: String,
    #[serde(default, deserialize_with = "deserialize_null_default")]
    target: String,
    #[serde(default, deserialize_with = "deserialize_null_default")]
    pin: String,
    #[serde(default, deserialize_with = "deserialize_null_default")]
    endpoint_id: String,
}

#[derive(Serialize)]
struct DeviceProbeResult {
    id: String,
    online: bool,
    via: String, // "lan", "wan", or "offline"
    remote_name: String,
}

#[no_mangle]
pub unsafe extern "C" fn openuu_probe_devices_online(
    rt: *mut OpenUURuntime,
    queries_json: *const c_char,
    on_result: Option<OpenUUStatusCallback>,
    user_ctx: *mut c_void,
) -> i32 {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        openuu_probe_devices_online_inner(rt, queries_json, on_result, user_ctx)
    }))
    .unwrap_or(-99)
}

unsafe fn openuu_probe_devices_online_inner(
    rt: *mut OpenUURuntime,
    queries_json: *const c_char,
    on_result: Option<OpenUUStatusCallback>,
    user_ctx: *mut c_void,
) -> i32 {
    if rt.is_null() || queries_json.is_null() {
        return -1;
    }
    let rt_ref = &*rt;
    let Ok(json_str) = CStr::from_ptr(queries_json).to_str() else {
        return -2;
    };
    let Ok(queries) = serde_json::from_str::<Vec<DeviceProbeQuery>>(json_str) else {
        return -3;
    };
    let cur_id = rt_ref.snapshot_identity();
    let lan_peers = rt_ref
        .discovery
        .lock()
        .ok()
        .and_then(|g| g.as_ref().map(|d| d.list_peers()))
        .unwrap_or_default();
    let ctx = SendPtr::new(user_ctx);

    rt_ref.tokio_rt.spawn(async move {
        let coord_url = cur_id.wan_config.coord_url.trim().to_string();
        let allow_insecure = cur_id.wan_config.allow_insecure_tls;

        let mut results = Vec::with_capacity(queries.len());
        let mut wan_pending: Vec<BatchProbeQueryItem> = Vec::new();

        for q in queries {
            let raw = q.target.trim().to_string();
            let norm_code = if raw.starts_with(TICKET_PREFIX) {
                OpenUUTicket::decode(&raw)
                    .map(|t| normalize_device_code(&t.device_code))
                    .unwrap_or_default()
            } else {
                normalize_device_code(&raw)
            };

            // 1. Check LAN mDNS cache first (zero cloud request cost)
            if let Some(lp) = lan_peers.iter().find(|p| {
                p.device_id == raw
                    || (!norm_code.is_empty() && p.device_code == norm_code)
                    || p.addresses.iter().any(|ip| raw.starts_with(&ip.to_string()))
            }) {
                results.push(DeviceProbeResult {
                    id: q.id,
                    online: true,
                    via: "lan".to_string(),
                    remote_name: lp.device_name.clone(),
                });
                continue;
            }

            // Look up trusted 256-bit `endpoint_id` if already paired, or compute salted PIN proof
            let ep_id = if !q.endpoint_id.trim().is_empty() {
                q.endpoint_id.trim().to_string()
            } else {
                cur_id
                    .find_trusted_by_code_or_id(if norm_code.len() == 9 {
                        &norm_code
                    } else {
                        &raw
                    })
                    .map(|tp| tp.endpoint_id.clone())
                    .unwrap_or_default()
            };
            let pin_proof = if ep_id.is_empty() && norm_code.len() == 9 && !q.pin.trim().is_empty() {
                compute_pin_proof_hex(&norm_code, &q.pin)
            } else {
                String::new()
            };

            if !coord_url.is_empty() && (!ep_id.is_empty() || !pin_proof.is_empty()) {
                wan_pending.push(BatchProbeQueryItem {
                    id: q.id,
                    endpoint_id: ep_id,
                    device_code: norm_code,
                    pin_proof_hex: pin_proof,
                });
            } else {
                results.push(DeviceProbeResult {
                    id: q.id,
                    online: false,
                    via: "offline".to_string(),
                    remote_name: String::new(),
                });
            }
        }

        // 2. Batch-resolve all authorized WAN entries in ONE single anti-enumeration HTTP call (`/v1/resolve-batch`)
        if !wan_pending.is_empty() {
            let batch_map = tokio::time::timeout(
                Duration::from_millis(3500),
                coord_resolve_batch(&coord_url, allow_insecure, &wan_pending),
            )
            .await
            .ok()
            .and_then(|r| r.ok())
            .unwrap_or_default();

            for item in wan_pending {
                if let Some(resp) = batch_map.get(&item.id) {
                    if resp.found && resp.online {
                        results.push(DeviceProbeResult {
                            id: item.id,
                            online: true,
                            via: "wan".to_string(),
                            remote_name: resp.device_name.clone(),
                        });
                        continue;
                    }
                }
                results.push(DeviceProbeResult {
                    id: item.id,
                    online: false,
                    via: "offline".to_string(),
                    remote_name: String::new(),
                });
            }
        }

        if let Ok(out_json) = serde_json::to_string(&results) {
            emit_status(on_result, ctx, &out_json);
        }
    });

    0
}

#[no_mangle]
pub unsafe extern "C" fn openuu_generate_access_code(strong_alphanumeric: bool) -> *mut c_char {
    let code = if strong_alphanumeric {
        generate_strong_access_code()
    } else {
        generate_pairing_pin()
    };
    CString::new(code)
        .map(|s| s.into_raw())
        .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub unsafe extern "C" fn openuu_start_host(
    rt: *mut OpenUURuntime,
    bind_port: u16,
    out_pin_buf: *mut c_char,
    out_pin_buf_len: usize,
    on_control: Option<OpenUUControlCallback>,
    on_video: Option<OpenUUVideoCallback>,
    on_status: Option<OpenUUStatusCallback>,
    user_ctx: *mut c_void,
) -> u16 {
    if rt.is_null() {
        return 0;
    }
    let rt = &*rt;
    let existing_pin = if !out_pin_buf.is_null() && out_pin_buf_len > 1 && *out_pin_buf != 0 {
        CStr::from_ptr(out_pin_buf)
            .to_str()
            .ok()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(String::from)
    } else {
        None
    };
    let pin = existing_pin.unwrap_or_else(generate_pairing_pin);
    if !out_pin_buf.is_null() && out_pin_buf_len > pin.len() {
        let bytes = pin.as_bytes();
        std::ptr::copy_nonoverlapping(bytes.as_ptr(), out_pin_buf as *mut u8, bytes.len());
        *out_pin_buf.add(bytes.len()) = 0;
    }

    let id_snap = rt.snapshot_identity();
    let bind_addr: SocketAddr = format!("0.0.0.0:{bind_port}").parse().unwrap();
    let endpoint = match rt
        .tokio_rt
        .block_on(async { bind_host_endpoint(&id_snap, bind_addr) })
    {
        Ok(ep) => ep,
        Err(e) => {
            emit_status(
                on_status,
                SendPtr::new(user_ctx),
                &format!("host bind error: {e}"),
            );
            return 0;
        }
    };
    let local_port = endpoint.local_addr().map(|a| a.port()).unwrap_or(0);
    if let Ok(mut ep_guard) = rt.host_endpoint.lock() {
        *ep_guard = Some(endpoint.clone());
    }
    rt.host_running.store(true, Ordering::SeqCst);

    // Advertise over LAN mDNS including 9-digit device code + EndpointId for same-LAN auto-acceleration
    if let Ok(mut disc_guard) = rt.discovery.lock() {
        if disc_guard.is_none() {
            if let Ok(d) = DiscoveryService::new() {
                *disc_guard = Some(d);
            }
        }
        if let Some(d) = disc_guard.as_ref() {
            let _ = d.advertise_ext(
                &id_snap.device_id,
                &id_snap.device_name,
                std::env::consts::OS,
                local_port,
                &id_snap.device_code,
                &id_snap.endpoint_id_str(),
            );
        }
    }

    let ctx = SendPtr::new(user_ctx);
    emit_status(
        on_status,
        ctx,
        &format!(
            "host listening on port {local_port} | 设备码: {} (PIN: {pin})",
            id_snap.formatted_device_code()
        ),
    );

    // 1. Spawn LAN / Dual-Stack IPv6 Quinn accept loop (concurrent per-connection handshakes
    //    so stalled or race-abandoned peers never block accepting subsequent connections).
    let identity_arc_lan = Arc::clone(&rt.identity);
    let active_session_lan = Arc::clone(&rt.active_session);
    let audio_cb_lan = Arc::clone(&rt.audio_cb);
    let host_running_lan = Arc::clone(&rt.host_running);
    let limiter_lan = rt.pin_limiter.clone();
    let pin_lan = pin.clone();
    let host_diag_lan = Arc::clone(&rt.host_diag_state);
    let lan_handshake_sem = Arc::new(tokio::sync::Semaphore::new(MAX_CONCURRENT_HOST_HANDSHAKES));
    #[cfg(feature = "embedded-tsnet")]
    let ts_identity = id_snap.clone();
    #[cfg(any(target_os = "macos", windows))]
    let plugin_identity = id_snap.clone();
    rt.tokio_rt.spawn(async move {
        // Enrollment runs concurrently with normal LAN acceptance. Both paths
        // share the same handshake permits, pairing limiter and stop signal.
        #[cfg(feature = "embedded-tsnet")]
        let mut ts_host = crate::tsnet::Host::new(ts_identity, local_port);
        #[cfg(any(target_os = "macos", windows))]
        let mut plugin_host = crate::tailscale::Host::new(plugin_identity, local_port);
        loop {
            #[cfg(any(target_os = "macos", windows, feature = "embedded-tsnet"))]
            let incoming = tokio::select! {
                incoming = endpoint.accept() => incoming,
                incoming = async {
                    #[cfg(feature = "embedded-tsnet")]
                    return ts_host.accept(|msg| emit_status(on_status, ctx, msg)).await;
                    #[cfg(not(feature = "embedded-tsnet"))]
                    std::future::pending::<quinn::Incoming>().await
                } => Some(incoming),
                incoming = async {
                    #[cfg(any(target_os = "macos", windows))]
                    return plugin_host.accept().await;
                    #[cfg(not(any(target_os = "macos", windows)))]
                    std::future::pending::<quinn::Incoming>().await
                } => Some(incoming),
            };
            #[cfg(not(any(target_os = "macos", windows, feature = "embedded-tsnet")))]
            let incoming = endpoint.accept().await;
            let Some(incoming) = incoming else { break };
            if !host_running_lan.load(Ordering::SeqCst) {
                incoming.refuse();
                break;
            }
            let Ok(permit) = Arc::clone(&lan_handshake_sem).try_acquire_owned() else {
                incoming.refuse();
                continue;
            };
            let identity_arc = Arc::clone(&identity_arc_lan);
            let active_session = Arc::clone(&active_session_lan);
            let audio_cb = Arc::clone(&audio_cb_lan);
            let host_running = Arc::clone(&host_running_lan);
            let host_diag_slot = Arc::clone(&host_diag_lan);
            let limiter = limiter_lan.clone();
            let pin = pin_lan.clone();
            tokio::spawn(async move {
                let _permit = permit;
                let cur_id = identity_arc.lock().unwrap().clone();
                match tokio::time::timeout(
                    HOST_HANDSHAKE_TIMEOUT,
                    accept_quinn_incoming_handshake(incoming, &cur_id, Some(&pin), &limiter),
                )
                .await
                {
                    Ok(Ok((session, mut channels, hello, verified_pk))) => {
                        if !host_running.load(Ordering::SeqCst) {
                            session.close();
                            return;
                        }
                        if let Ok(g) = host_diag_slot.read() {
                            let mut snap = g.clone();
                            snap.host_name = cur_id.device_name.clone();
                            snap.host_os = std::env::consts::OS.to_string();
                            session.set_host_diag_snapshot(snap);
                        }
                        if let Some(pk) = verified_pk {
                            if let Ok(mut guard) = identity_arc.lock() {
                                let _ = guard.trust_peer(TrustedPeer {
                                    device_id: hello.device_id.clone(),
                                    device_name: hello.device_name.clone(),
                                    cert_fingerprint: String::new(),
                                    endpoint_id: pk,
                                    device_code: String::new(),
                                    last_relay_url: String::new(),
                                    last_ticket: String::new(),
                                    last_connected_ms: now_epoch_ms(),
                                    allow_inbound: true,
                                });
                            }
                        }
                        if hello.diagnostic_only {
                            let _ = tokio::time::timeout(Duration::from_secs(16), async {
                                while channels.control_rx.recv().await.is_some() {}
                            })
                            .await;
                            session.close();
                            return;
                        }
                        let conn_msg = format!("client connected: {} (LAN/IP)", hello.device_name);
                        attach_session_callbacks(
                            session,
                            channels,
                            active_session,
                            audio_cb,
                            on_control,
                            on_video,
                            on_status,
                            ctx,
                            &conn_msg,
                            "client disconnected",
                            None,
                        );
                    }
                    Ok(Err(crate::error::OpenUUError::PreHandshakeClosed(_))) => {}
                    Ok(Err(e)) => {
                        let msg = format!("{e}");
                        if !msg.contains("closed") && host_running.load(Ordering::SeqCst) {
                            emit_status(on_status, ctx, &format!("accept error: {e}"));
                        }
                    }
                    Err(_) => {}
                }
            });
        }
    });

    // 2. Spawn WAN Iroh P2P/Relay Endpoint + HK Coordinator Heartbeat loop (only when bind_port > 0, i.e. real app/CLI host)
    rt.stop_host_wan_signal_and_release_lease();
    if bind_port > 0 {
        let (stop_tx, mut stop_rx) = watch::channel(false);
        if let Ok(mut tx_guard) = rt.host_stop_tx.lock() {
            *tx_guard = Some(stop_tx);
        }
        if let Ok(mut lease_guard) = rt.host_iroh_lease.lock() {
            *lease_guard = Some(SharedIrohHostLease::new(Arc::clone(&rt.shared_iroh)));
        }

        let identity_arc_wan = Arc::clone(&rt.identity);
        let shared_iroh_wan = Arc::clone(&rt.shared_iroh);
        let ticket_slot = Arc::clone(&rt.host_ticket);
        let coord_status_slot = Arc::clone(&rt.coord_status);
        let active_session_wan = Arc::clone(&rt.active_session);
        let audio_cb_wan = Arc::clone(&rt.audio_cb);
        let host_diag_wan = Arc::clone(&rt.host_diag_state);
        let host_running = Arc::clone(&rt.host_running);
        let limiter_wan = rt.pin_limiter.clone();
        let pin_wan = pin;

        let preferred_iroh_port = if local_port > 0 && local_port < u16::MAX {
            local_port + 1
        } else {
            DEFAULT_IROH_HOST_PORT
        };

        rt.tokio_rt.spawn(async move {
            let init_id = identity_arc_wan.lock().unwrap().clone();
            if let Ok(mut st) = coord_status_slot.lock() {
                *st = "正在连接跨网打洞/中继网络...".to_string();
            }
            let mut network_hb = shared_iroh_wan.network_change.subscribe();
            let (iroh_ep, stun_init, relay_signal) = match acquire_shared_iroh_for_host(
                &shared_iroh_wan,
                &identity_arc_wan,
                preferred_iroh_port,
            )
            .await
            {
                Ok(res) => res,
                Err(e) => {
                    if let Ok(mut st) = coord_status_slot.lock() {
                        *st = format!("跨网组件启动失败: {e}");
                    }
                    return;
                }
            };
            if *stop_rx.borrow() || !host_running.load(Ordering::SeqCst) {
                close_shared_iroh_if_idle(&shared_iroh_wan).await;
                return;
            }
            if let Ok(mut g) = host_diag_wan.write() {
                g.host_name = init_id.device_name.clone();
                g.host_nat_type = stun_init.nat_type_code().to_string();
                g.host_has_ipv6 = crate::wan::detect_local_network_env().has_global_ipv6;
            }

            // Publish initial ticket immediately (already includes STUN external IPv4 + LAN/IPv6 direct addrs!),
            // then stream live updates via `ep.watch_addr()` as Home Relay & UPnP settle.
            if let Ok(t) = OpenUUTicket::from_endpoint(&iroh_ep, &init_id, local_port).encode() {
                if let Ok(mut slot) = ticket_slot.lock() {
                    *slot = t;
                }
            }

            // Background event-driven ticket refresher, ISP PPPoE IP-rotation self-healer & Coordinator heartbeat
            let mut relay_hb = relay_signal.subscribe();
            let ep_hb = iroh_ep.clone();
            let id_hb = Arc::clone(&identity_arc_wan);
            let ticket_hb = Arc::clone(&ticket_slot);
            let status_hb = Arc::clone(&coord_status_slot);
            let running_hb = Arc::clone(&host_running);
            let diag_hb = Arc::clone(&host_diag_wan);
            let active_hb = Arc::clone(&active_session_wan);
            let mut stop_rx_hb = stop_rx.clone();
            let pin_hb = pin_wan.clone();
            tokio::spawn(async move {
                let mut addr_watcher = ep_hb.watch_addr();
                // Wait up to 6s for home relay handshake so initial ticket captures the real active RelayUrl
                let _ = tokio::time::timeout(Duration::from_secs(6), ep_hb.online()).await;
                // Brief 250ms settle so asynchronous UPnP/PCP/NAT-PMP (`portmapper`) also lands in the first push
                let _ =
                    tokio::time::timeout(Duration::from_millis(250), addr_watcher.updated()).await;

                // Desktop platforms also report interface changes through Iroh.
                // Ignore relay/QAD/UPnP updates and our own external-address edits.
                let local_v4s = || {
                    ep_hb.addr().ip_addrs()
                        .filter_map(|sa| match sa.ip() {
                            std::net::IpAddr::V4(ip) if ip.is_private() => Some(ip),
                            _ => None,
                        })
                        .collect::<Vec<_>>()
                };
                let mut previous_v4s = local_v4s();
                let mut next_probe = Instant::now() + STUN_REFRESH_INTERVAL;
                let mut network_switched = false;
                let mut relay_reprobe = false;
                let mut relay_probe_after = Instant::now();
                let pinned = ep_hb
                    .bound_sockets()
                    .iter()
                    .any(|a| a.is_ipv4() && !a.ip().is_unspecified());

                let mut last_registered_ticket = String::new();
                let mut last_registered_coord = String::new();
                let mut last_registered_at: Option<Instant> = None;

                loop {
                    if *stop_rx_hb.borrow() || !running_hb.load(Ordering::SeqCst) {
                        break;
                    }

                    if Instant::now() >= next_probe {
                        let started = Instant::now();
                        // Changing the setting never tears down a running
                        // host, but don't start new pinned probes after opt-out.
                        let permitted = host_refresh_allowed(&id_hb.lock().unwrap().wan_config, pinned);
                        if std::mem::take(&mut relay_reprobe) && permitted {
                            // Let Iroh refresh its own candidates in place.
                            // Never rotate the listener underneath accept(),
                            // a pending handshake or an outbound sibling.
                            ep_hb.network_change().await;
                        }
                        relay_probe_after = started + RELAY_REPROBE_MIN_INTERVAL;
                        let ip = if permitted {
                            probe_host_refresh(&ep_hb).await
                        } else {
                            None
                        };
                        if *stop_rx_hb.borrow() || !running_hb.load(Ordering::SeqCst) {
                            break;
                        }
                        if shared_iroh_wan.network_changed_since(started) {
                            next_probe = Instant::now() + Duration::from_millis(500);
                            continue;
                        }
                        // Android may signal network loss just before a new route is usable.
                        let switched = std::mem::take(&mut network_switched);
                        let retry = permitted && switched && ip.is_none();
                        let interval = if retry {
                            Duration::from_secs(5)
                        } else {
                            STUN_REFRESH_INTERVAL
                        };
                        next_probe = Instant::now() + interval;
                        let lost_route = !permitted || crate::wan::bound_route_stale(&ep_hb);
                        shared_iroh_wan
                            .refresh_external_ip(&ep_hb, ip.filter(|_| !lost_route), switched || lost_route)
                            .await;
                        if let Some(stun) = shared_iroh_wan.cached_stun_outcome() {
                            let nat = stun.nat_type_code();
                            let changed = diag_hb.write().ok().and_then(|mut snap| {
                                if snap.host_nat_type == nat {
                                    return None;
                                }
                                snap.host_nat_type = nat.to_string();
                                Some(snap.clone())
                            });
                            if let Some(snap) = changed {
                                if let Some(sess) = active_hb.current.lock().ok().and_then(|g| g.clone()) {
                                    sess.set_host_diag_snapshot(snap);
                                }
                            }
                        }
                    }

                    let cur_id = id_hb.lock().unwrap().clone();
                    let ticket_obj = OpenUUTicket::from_endpoint(&ep_hb, &cur_id, local_port);
                    let encoded_ticket = ticket_obj.encode().unwrap_or_default();
                    if let Ok(mut slot) = ticket_hb.lock() {
                        *slot = encoded_ticket.clone();
                    }

                    let has_relay = !ticket_obj.relay_urls.is_empty();
                    let coord_url = cur_id.wan_config.coord_url.trim().to_string();

                    // Quota-saving heartbeat: push immediately on live `watch_addr()` change
                    // OR every 5 minutes (300s, server TTL = 12m), saving ~90% daily CF Worker requests!
                    let should_push = encoded_ticket != last_registered_ticket
                        || coord_url != last_registered_coord
                        || last_registered_at
                            .map(|t| t.elapsed() >= Duration::from_secs(300))
                            .unwrap_or(true);

                    if !coord_url.is_empty() && should_push {
                        match coord_register_heartbeat(
                            &coord_url,
                            cur_id.wan_config.allow_insecure_tls,
                            &cur_id,
                            &encoded_ticket,
                            Some(&pin_hb),
                        )
                        .await
                        {
                            Ok(resp) if resp.ok => {
                                last_registered_ticket = encoded_ticket.clone();
                                last_registered_coord = coord_url.clone();
                                last_registered_at = Some(Instant::now());
                                if !resp.assigned_code.is_empty()
                                    && resp.assigned_code != cur_id.device_code
                                {
                                    if let Ok(mut guard) = id_hb.lock() {
                                        let _ = guard.set_device_code(resp.assigned_code);
                                    }
                                    // Re-push immediately on next iteration so `pin_proof_hex` binds to new `assigned_code`
                                    last_registered_ticket.clear();
                                    continue;
                                }
                                if let Ok(mut st) = status_hb.lock() {
                                    *st = if has_relay {
                                        "跨网就绪（寻址服务 + 中继在线）".to_string()
                                    } else {
                                        "寻址服务已注册（直连 IPv6/UDP 就绪）".to_string()
                                    };
                                }
                            }
                            Ok(resp) => {
                                if let Ok(mut st) = status_hb.lock() {
                                    *st = format!("寻址注册拒绝: {}", resp.message);
                                }
                            }
                            Err(e) => {
                                if let Ok(mut st) = status_hb.lock() {
                                    *st = if has_relay {
                                        format!("中继在线（寻址服务暂不可达，可用连接串直连: {e}）")
                                    } else {
                                        format!("寻址服务连接失败: {e}")
                                    };
                                }
                            }
                        }
                    } else if coord_url.is_empty() {
                        if let Ok(mut st) = status_hb.lock() {
                            *st = if has_relay {
                                "跨网中继已就绪（未配寻址服，可复制连接串跨网直连）".to_string()
                            } else {
                                "局域网 / IPv6 直连就绪".to_string()
                            };
                        }
                    }

                    // Event-driven wakeup via `ep.watch_addr()` so Wi-Fi/IPv6/UPnP/Relay changes sync in <300ms!
                    tokio::select! {
                        biased;
                        _ = stop_rx_hb.changed() => {
                            if *stop_rx_hb.borrow() {
                                break;
                            }
                        }
                        _ = network_hb.changed() => {
                            network_switched = true;
                            next_probe = Instant::now() + Duration::from_millis(500);
                        }
                        changed = relay_hb.changed() => {
                            if changed.is_err() {
                                break;
                            }
                            relay_reprobe = true;
                            // Coalesce bursts, but never postpone an earlier
                            // network-change or scheduled refresh deadline.
                            next_probe = next_probe.min(relay_probe_after);
                        }
                        res = addr_watcher.updated() => {
                            if res.is_ok() {
                                // Coalesce rapid interface / QAD / UPnP burst updates into a single HTTP register
                                tokio::time::sleep(Duration::from_millis(250)).await;
                                let current = local_v4s();
                                if !current.is_empty() && !current.iter().any(|ip| previous_v4s.contains(ip)) {
                                    network_switched = true;
                                    next_probe = Instant::now() + Duration::from_millis(500);
                                }
                                previous_v4s = current;
                            } else {
                                break;
                            }
                        }
                        _ = tokio::time::sleep_until(next_probe.into()) => {}
                        _ = tokio::time::sleep(Duration::from_secs(60)) => {}
                    }
                }
            });

            // Accept incoming WAN Iroh P2P / Relay connections on the shared endpoint.
            // Uses level-triggered `stop_rx` so stopping Host exits cleanly without closing
            // the shared endpoint when outbound client sessions are still active, and spawns
            // each handshake concurrently so abandoned race probes never stall accept().
            let wan_handshake_sem =
                Arc::new(tokio::sync::Semaphore::new(MAX_CONCURRENT_HOST_HANDSHAKES));
            loop {
                if *stop_rx.borrow() || !host_running.load(Ordering::SeqCst) {
                    break;
                }
                let incoming_opt = tokio::select! {
                    biased;
                    changed = stop_rx.changed() => {
                        if changed.is_err() || *stop_rx.borrow() {
                            break;
                        }
                        continue;
                    }
                    inc = iroh_ep.accept() => inc,
                };
                let Some(incoming) = incoming_opt else {
                    break;
                };
                if *stop_rx.borrow() || !host_running.load(Ordering::SeqCst) {
                    incoming.refuse();
                    break;
                }
                let Ok(permit) = Arc::clone(&wan_handshake_sem).try_acquire_owned() else {
                    incoming.refuse();
                    continue;
                };
                let identity_arc = Arc::clone(&identity_arc_wan);
                let active_session = Arc::clone(&active_session_wan);
                let audio_cb = Arc::clone(&audio_cb_wan);
                let host_diag_slot = Arc::clone(&host_diag_wan);
                let host_running_task = Arc::clone(&host_running);
                let stop_rx_task = stop_rx.clone();
                let limiter = limiter_wan.clone();
                let pin = pin_wan.clone();
                let session_reprobe = relay_signal.clone();
                tokio::spawn(async move {
                    let _permit = permit;
                    let cur_id = identity_arc.lock().unwrap().clone();
                    match tokio::time::timeout(
                        HOST_HANDSHAKE_TIMEOUT,
                        accept_iroh_incoming_handshake(incoming, &cur_id, Some(&pin), &limiter),
                    )
                    .await
                    {
                        Ok(Ok((session, mut channels, hello, verified_pk))) => {
                            if *stop_rx_task.borrow() || !host_running_task.load(Ordering::SeqCst) {
                                session.close();
                                return;
                            }
                            if let Ok(g) = host_diag_slot.read() {
                                let mut snap = g.clone();
                                snap.host_name = cur_id.device_name.clone();
                                snap.host_os = std::env::consts::OS.to_string();
                                session.set_host_diag_snapshot(snap);
                            }
                            if let Some(pk) = verified_pk {
                                if let Ok(mut guard) = identity_arc.lock() {
                                    let _ = guard.trust_peer(TrustedPeer {
                                        device_id: hello.device_id.clone(),
                                        device_name: hello.device_name.clone(),
                                        cert_fingerprint: String::new(),
                                        endpoint_id: pk,
                                        device_code: String::new(),
                                        last_relay_url: String::new(),
                                        last_ticket: String::new(),
                                        last_connected_ms: now_epoch_ms(),
                                        allow_inbound: true,
                                    });
                                }
                            }
                            if hello.diagnostic_only {
                                let _ = tokio::time::timeout(Duration::from_secs(16), async {
                                    while channels.control_rx.recv().await.is_some() {}
                                })
                                .await;
                                session.close();
                                return;
                            }
                            let link = session.link_telemetry();
                            let conn_msg = format!(
                                "client connected: {} ({}, {}ms)",
                                hello.device_name,
                                link.mode.as_str(),
                                link.rtt_ms
                            );
                            attach_session_callbacks(
                                session,
                                channels,
                                active_session,
                                audio_cb,
                                on_control,
                                on_video,
                                on_status,
                                ctx,
                                &conn_msg,
                                "client disconnected",
                                Some(IrohSession::Host(session_reprobe)),
                            );
                        }
                        Ok(Err(crate::error::OpenUUError::PreHandshakeClosed(_))) => {}
                        Ok(Err(e)) => {
                            let msg = format!("{e}");
                            if !msg.contains("closed")
                                && !*stop_rx_task.borrow()
                                && host_running_task.load(Ordering::SeqCst)
                            {
                                emit_status(on_status, ctx, &format!("wan accept error: {e}"));
                            }
                        }
                        Err(_) => {}
                    }
                });
            }
        });
    }

    local_port
}

#[no_mangle]
pub unsafe extern "C" fn openuu_start_discovery(rt: *mut OpenUURuntime) -> i32 {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        if rt.is_null() {
            return -1;
        }
        let rt = &*rt;
        spawn_shared_iroh_prewarm(rt);
        let self_id = rt.snapshot_identity().device_id;
        let Ok(mut guard) = rt.discovery.lock() else {
            return -1;
        };
        if guard.is_none() {
            match DiscoveryService::new() {
                Ok(d) => *guard = Some(d),
                Err(_) => return -2,
            }
        }
        if let Some(d) = guard.as_ref() {
            if d.start_browsing(Some(self_id)).is_ok() {
                return 0;
            }
        }
        -3
    }))
    .unwrap_or(-99)
}

#[no_mangle]
pub unsafe extern "C" fn openuu_list_peers_json(rt: *mut OpenUURuntime) -> *mut c_char {
    if rt.is_null() {
        return std::ptr::null_mut();
    }
    let rt = &*rt;
    let peers = rt
        .discovery
        .lock()
        .ok()
        .and_then(|g| g.as_ref().map(|d| d.list_peers()))
        .unwrap_or_default();
    let json = serde_json::to_string(&peers).unwrap_or_else(|_| "[]".to_string());
    CString::new(json)
        .map(|s| s.into_raw())
        .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub unsafe extern "C" fn openuu_connect_client(
    rt: *mut OpenUURuntime,
    host_ip: *const c_char,
    port: u16,
    pin: *const c_char,
    on_control: Option<OpenUUControlCallback>,
    on_video: Option<OpenUUVideoCallback>,
    on_status: Option<OpenUUStatusCallback>,
    user_ctx: *mut c_void,
) -> i32 {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        openuu_connect_client_inner(
            rt, host_ip, port, pin, on_control, on_video, on_status, user_ctx,
        )
    }))
    .unwrap_or(-99)
}

unsafe fn openuu_connect_client_inner(
    rt: *mut OpenUURuntime,
    host_ip: *const c_char,
    port: u16,
    pin: *const c_char,
    on_control: Option<OpenUUControlCallback>,
    on_video: Option<OpenUUVideoCallback>,
    on_status: Option<OpenUUStatusCallback>,
    user_ctx: *mut c_void,
) -> i32 {
    if rt.is_null() || host_ip.is_null() || pin.is_null() {
        return -1;
    }
    let Ok(host_str) = CStr::from_ptr(host_ip).to_str() else {
        return -2;
    };
    let trimmed = host_str.trim();
    if trimmed.is_empty() {
        return -3;
    }
    // Delegate directly to smart connect if user pasted a 9-digit device code or `openuu://` ticket into Host box!
    if trimmed.starts_with(TICKET_PREFIX) || normalize_device_code(trimmed).len() == 9 {
        return openuu_connect_smart(
            rt,
            host_ip,
            port,
            pin,
            on_control,
            on_video,
            on_status,
            user_ctx,
        );
    }

    let rt_ref = &*rt;
    let Ok(pin_str) = CStr::from_ptr(pin).to_str() else {
        return -4;
    };
    let host_owned = trimmed.to_string();
    let pin_owned = pin_str.trim().to_string();
    let identity_arc = Arc::clone(&rt_ref.identity);
    let active_session = Arc::clone(&rt_ref.active_session);
    let audio_cb = Arc::clone(&rt_ref.audio_cb);
    let ctx = SendPtr::new(user_ctx);
    let (attempt_id, attempt_seq) = rt_ref.begin_connect_attempt();

    let join = rt_ref.tokio_rt.spawn(async move {
        let is_current = || attempt_seq.load(Ordering::SeqCst) == attempt_id;
        let emit_step = |msg: &str| {
            if is_current() {
                emit_status(on_status, ctx, msg);
            }
        };

        emit_step(&format!("正在解析目标地址 {host_owned}:{port}..."));
        let addr = match resolve_host_socket_addr(&host_owned, port).await {
            Ok(a) => a,
            Err(e) => {
                emit_step(&format!("connect failed: {e}"));
                return;
            }
        };
        emit_step(&format!("正在向 {addr} 发起 QUIC 加密握手与身份验证..."));
        let cur_id = identity_arc.lock().unwrap().clone();
        match connect_to_host_pinned(&cur_id, addr, &pin_owned, None).await {
            Ok((session, channels, ack, cert_fp, verified_pk)) => {
                if !is_current() {
                    session.close();
                    return;
                }
                if let Ok(mut guard) = identity_arc.lock() {
                    let _ = guard.trust_peer(TrustedPeer {
                        device_id: ack.device_id.clone(),
                        device_name: ack.device_name.clone(),
                        cert_fingerprint: cert_fp.unwrap_or_default(),
                        endpoint_id: verified_pk.unwrap_or_default(),
                        device_code: String::new(),
                        last_relay_url: String::new(),
                        last_ticket: format!("{host_owned}:{port}"),
                        last_connected_ms: now_epoch_ms(),
                        allow_inbound: false,
                    });
                }
                let conn_msg = format!("connected to host: {}", ack.device_name);
                attach_session_callbacks(
                    session,
                    channels,
                    active_session,
                    audio_cb,
                    on_control,
                    on_video,
                    on_status,
                    ctx,
                    &conn_msg,
                    "disconnected from host",
                    None,
                );
            }
            Err(e) => {
                let msg = match e {
                    crate::error::OpenUUError::PairingRejected(ref m) => m.clone(),
                    _ => format!("{e}"),
                };
                emit_step(&format!("connect failed: {msg}"));
            }
        }
    });
    rt_ref.register_connect_abort(join.abort_handle());

    0
}

#[no_mangle]
pub unsafe extern "C" fn openuu_connect_smart(
    rt: *mut OpenUURuntime,
    target: *const c_char,
    default_port: u16,
    pin: *const c_char,
    on_control: Option<OpenUUControlCallback>,
    on_video: Option<OpenUUVideoCallback>,
    on_status: Option<OpenUUStatusCallback>,
    user_ctx: *mut c_void,
) -> i32 {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        openuu_connect_smart_inner(
            rt,
            target,
            default_port,
            pin,
            on_control,
            on_video,
            on_status,
            user_ctx,
        )
    }))
    .unwrap_or(-99)
}

// UDP can work in only one direction. After a failed mixed dial, avoid
// racing the same IPs again during QUIC setup. This changes the seed for
// one dial, not the endpoint's transports or the saved ticket. Iroh learns
// peer addresses over the authenticated connection and can still migrate.
fn relay_bootstrap(addr: &EndpointAddr) -> Option<EndpointAddr> {
    if addr.relay_urls().next().is_none() || addr.ip_addrs().next().is_none() {
        return None;
    }
    Some(EndpointAddr::from_parts(
        addr.id,
        addr.relay_urls().cloned().map(TransportAddr::Relay),
    ))
}

// A host may have re-registered its UDP mapping while the first dial was in
// flight. Refresh by the original endpoint key, never by resubmitting a PIN.
const RETRY_LOOKUP_LIMIT: Duration = Duration::from_millis(1200);

fn saved_retry_peer<'a>(
    identity: &'a DeviceIdentity,
    target: &str,
    addr: &EndpointAddr,
    retry_allowed: bool,
    has_pin: bool,
) -> Option<&'a TrustedPeer> {
    if !retry_allowed || has_pin {
        return None;
    }
    identity
        .find_trusted_by_code_or_id(target)
        .filter(|peer| peer.endpoint_id == addr.id.to_string())
}

fn refreshed_retry_route(
    encoded: &str,
    original: &EndpointAddr,
    device_id: &str,
    extra_relays: &[iroh::RelayUrl],
) -> Option<(OpenUUTicket, EndpointAddr)> {
    let mut ticket = OpenUUTicket::decode(encoded).ok()?;
    if ticket.endpoint_id != original.id.to_string()
        || (!device_id.is_empty() && !ticket.device_id.is_empty() && ticket.device_id != device_id)
    {
        return None;
    }
    ticket.direct_addrs.retain(|sa| {
        let ip = sa.ip().to_canonical();
        sa.port() != 0 && !ip.is_loopback() && !crate::wan::is_unusable_direct_ip(ip)
    });
    ticket.relay_urls.retain(|s| {
        s.parse::<iroh::RelayUrl>().is_ok_and(|url| {
            matches!(url.scheme(), "http" | "https")
                && url.host().is_some()
                && url.port() != Some(0)
        })
    });
    // An empty update must not replace a usable route with a configured
    // fallback. Metadata-only changes do not justify another handshake.
    if ticket.direct_addrs.is_empty() && ticket.relay_urls.is_empty() {
        return None;
    }
    let addr = ticket.to_endpoint_addr(extra_relays).ok()?;
    (addr != *original).then_some((ticket, addr))
}

unsafe fn openuu_connect_smart_inner(
    rt: *mut OpenUURuntime,
    target: *const c_char,
    default_port: u16,
    pin: *const c_char,
    on_control: Option<OpenUUControlCallback>,
    on_video: Option<OpenUUVideoCallback>,
    on_status: Option<OpenUUStatusCallback>,
    user_ctx: *mut c_void,
) -> i32 {
    if rt.is_null() || target.is_null() || pin.is_null() {
        return -1;
    }
    let rt_ref = &*rt;
    let Ok(target_str) = CStr::from_ptr(target).to_str() else {
        return -2;
    };
    let Ok(pin_str) = CStr::from_ptr(pin).to_str() else {
        return -3;
    };
    let raw_target = target_str.trim().to_string();
    if raw_target.is_empty() {
        return -4;
    }
    let pin_owned = pin_str.trim().to_string();
    let fallback_port = if default_port == 0 { 39481 } else { default_port };

    let identity_arc = Arc::clone(&rt_ref.identity);
    let discovery_arc = Arc::clone(&rt_ref.discovery);
    let shared_iroh = Arc::clone(&rt_ref.shared_iroh);
    let active_session = Arc::clone(&rt_ref.active_session);
    let audio_cb = Arc::clone(&rt_ref.audio_cb);
    let ctx = SendPtr::new(user_ctx);
    let (attempt_id, attempt_seq) = rt_ref.begin_connect_attempt();

    let join = rt_ref.tokio_rt.spawn(async move {
        let is_current = || attempt_seq.load(Ordering::SeqCst) == attempt_id;
        let emit_step = |msg: &str| {
            if is_current() {
                emit_status(on_status, ctx, msg);
            }
        };

        let cur_id = identity_arc.lock().unwrap().clone();
        // Strict mode may look up a numeric code, but only the local tailnet
        // supplies a dial address. Never send private names to public DNS.
        #[cfg(any(target_os = "macos", windows, target_os = "ios", target_os = "android", target_env = "ohos"))]
        let (raw_target, tail_route, tail_pin, tail_code) = {
            #[cfg(any(target_os = "macos", windows))]
            let mut net = crate::tailscale::current();
            #[cfg(any(target_os = "ios", target_os = "android", target_env = "ohos"))]
            let mut net = match crate::tailscale::mobile::for_target(&cur_id, &raw_target, fallback_port).await {
                Ok(net) => net,
                Err(reason) => {
                    emit_step(&format!("connect failed: {reason}"));
                    return;
                }
            };
            let (host, _) = split_host_and_port(&raw_target, fallback_port);
            let code = normalize_device_code(&raw_target);
            if net.only && code.len() == 9 {
                emit_step("Matching Tailscale device code");
                let target = match net.resolve_code(&cur_id, &code, &pin_owned, fallback_port).await {
                    Ok(target) => target,
                    Err(reason) => {
                        emit_step(&format!("connect failed: {reason}"));
                        return;
                    }
                };
                if !is_current() { return; }
                (target.addr.to_string(), Some(net), Some(target.fingerprint.clone()), Some(target))
            } else if net.only || net.address(&host).is_some() {
                let Some((addr, pin)) = net.private_target(&cur_id, &raw_target, fallback_port) else {
                    emit_step("connect failed: Tailscale peer unavailable");
                    return;
                };
                (addr.to_string(), Some(net), pin, None)
            } else {
                (raw_target, None, None, None)
            }
        };
        #[cfg(any(target_os = "macos", windows, target_os = "ios", target_os = "android", target_env = "ohos"))]
        let tail_only = tail_route.is_some();
        #[cfg(not(any(target_os = "macos", windows, target_os = "ios", target_os = "android", target_env = "ohos")))]
        let (tail_only, tail_pin) = (false, None);
        let norm_code = normalize_device_code(&raw_target);

        // ====================================================================
        // LAYER 1: Same-LAN mDNS Fast Path (< 2ms, zero Internet dependency)
        // ====================================================================
        let predecoded_ticket = if raw_target.starts_with(TICKET_PREFIX) {
            OpenUUTicket::decode(&raw_target).ok()
        } else {
            None
        };
        let lan_peer = discovery_arc.lock().ok().and_then(|g| {
            let d = g.as_ref()?;
            let matched = d.find_peer_by_code_or_id(&raw_target).or_else(|| {
                let t = predecoded_ticket.as_ref()?;
                if !t.endpoint_id.is_empty() {
                    if let Some(p) = d.find_peer_by_code_or_id(&t.endpoint_id) {
                        return Some(p);
                    }
                }
                if !t.device_id.is_empty() {
                    if let Some(p) = d.find_peer_by_code_or_id(&t.device_id) {
                        return Some(p);
                    }
                }
                if !t.device_code.is_empty() {
                    return d.find_peer_by_code_or_id(&t.device_code);
                }
                None
            })?;
            // If a ticket specifies an expected endpoint_id or device_id, never accept a spoofed
            // LAN advertisement whose claimed identity disagrees with the ticket (#22).
            if let Some(t) = predecoded_ticket.as_ref() {
                if !t.endpoint_id.is_empty()
                    && !matched.endpoint_id.is_empty()
                    && matched.endpoint_id != t.endpoint_id
                {
                    return None;
                }
                if !t.device_id.is_empty()
                    && !matched.device_id.is_empty()
                    && matched.device_id != t.device_id
                {
                    return None;
                }
            }
            Some(matched)
        });
        if let Some(peer) = lan_peer.filter(|_| !tail_only) {
            let expected_fp = predecoded_ticket
                .as_ref()
                .map(|t| t.cert_fingerprint.clone())
                .filter(|s| !s.is_empty())
                .or_else(|| {
                    cur_id
                        .trusted_peers
                        .get(&peer.device_id)
                        .map(|tp| tp.cert_fingerprint.clone())
                        .filter(|s| !s.is_empty())
                });
            // When connecting via an authenticated ticket that carries an Ed25519 endpoint_id
            // but no TLS cert fingerprint, skip unpinned mDNS LAN fast-path so the ticket's
            // Ed25519 identity is cryptographically enforced over iroh (#22).
            let allow_lan_fast_path = predecoded_ticket.is_none()
                || expected_fp.is_some()
                || predecoded_ticket
                    .as_ref()
                    .map(|t| t.endpoint_id.is_empty())
                    .unwrap_or(true);
            if allow_lan_fast_path {
            if let Some(&lan_ip) = peer
                .addresses
                .iter()
                .find(|ip| ip.is_ipv4())
                .or_else(|| peer.addresses.first())
            {
                let lan_addr = SocketAddr::new(lan_ip, peer.port);
                emit_step(&format!(
                    "发现同局域网设备 {} ({lan_ip})，正在建立局域网高速直连...",
                    peer.device_name
                ));
                if let Ok(Ok((session, channels, ack, cert_fp, verified_pk))) = tokio::time::timeout(
                    Duration::from_millis(1800),
                    connect_to_host_pinned(&cur_id, lan_addr, &pin_owned, expected_fp),
                )
                .await
                {
                    if !is_current() {
                        session.close();
                        return;
                    }
                    if let Ok(mut guard) = identity_arc.lock() {
                        let _ = guard.trust_peer(TrustedPeer {
                            device_id: ack.device_id.clone(),
                            device_name: ack.device_name.clone(),
                            cert_fingerprint: cert_fp.unwrap_or_default(),
                            endpoint_id: verified_pk.unwrap_or(peer.endpoint_id),
                            device_code: peer.device_code,
                            last_relay_url: String::new(),
                            last_ticket: String::new(),
                            last_connected_ms: now_epoch_ms(),
                            allow_inbound: false,
                        });
                    }
                    let conn_msg = format!("connected to host: {} (局域网直连)", ack.device_name);
                    attach_session_callbacks(
                        session,
                        channels,
                        active_session,
                        audio_cb,
                        on_control,
                        on_video,
                        on_status,
                        ctx,
                        &conn_msg,
                        "disconnected from host",
                        None,
                    );
                    return;
                }
                emit_step("局域网直连未响应，正在自动切换跨网穿透通道...");
            }
            }
        }

        // ====================================================================
        // Resolve Ticket / EndpointAddr across Layers 2..5:
        // - Explicit `openuu://` Ticket
        // - 9-Digit Code via Self-hosted HK `openuu-coord`
        // - Cached `TrustedPeer` and configured relay
        // - Direct `host:port` / IPv6 / DDNS fallback
        // Concurrently pre-warm the shared `iroh::Endpoint` while Coord HTTP is in flight
        // so cold-start STUN + socket binding overlaps with signaling (~0.5–1.5s faster).
        // ====================================================================
        let has_warm_ep = shared_iroh.has_live_endpoint();
        if !tail_only && !has_warm_ep && shared_iroh.host_leases.load(Ordering::SeqCst) == 0 {
            let id_prewarm = Arc::clone(&identity_arc);
            let shared_prewarm = Arc::clone(&shared_iroh);
            tokio::spawn(async move {
                let _ = prewarm_shared_iroh_endpoint(&shared_prewarm, &id_prewarm).await;
            });
        }
        let extra_relays = parse_custom_relay_urls(&cur_id.wan_config.relay_url);
        let mut resolved_ticket: Option<OpenUUTicket> = None;
        let mut target_ep_addr: Option<EndpointAddr> = None;
        let mut saved_code = norm_code.clone();

        if raw_target.starts_with(TICKET_PREFIX) {
            emit_step("正在解析跨网连接串并提取候选路由...");
            match OpenUUTicket::decode(&raw_target) {
                Ok(t) => {
                    saved_code = t.device_code.clone();
                    match t.to_endpoint_addr(&extra_relays) {
                        Ok(addr) => {
                            target_ep_addr = Some(addr);
                            resolved_ticket = Some(t);
                        }
                        Err(e) => {
                            emit_step(&format!("connect failed: {e}"));
                            return;
                        }
                    }
                }
                Err(e) => {
                    emit_step(&format!("connect failed: {e}"));
                    return;
                }
            }
        } else if norm_code.len() == 9 {
            let mut rate_limited = false;
            let pretty_code = format_nine_digit_code(&norm_code);
            let trusted_entry = cur_id.find_trusted_by_code_or_id(&norm_code).cloned();

            if !cur_id.wan_config.coord_url.trim().is_empty() {
                let mut resolve_res = if !pin_owned.trim().is_empty() {
                    emit_step(&format!("正在连接寻址服务验证设备码 {pretty_code}..."));
                    coord_resolve_code(
                        &cur_id.wan_config.coord_url,
                        cur_id.wan_config.allow_insecure_tls,
                        &norm_code,
                        &pin_owned,
                    )
                    .await
                } else {
                    Err(crate::error::OpenUUError::PairingRejected(
                        UNIFIED_AUTH_OR_CODE_ERR.into(),
                    ))
                };

                // If PIN was empty OR remote Host rotated its temporary PIN since last week,
                // an already-paired `TrustedPeer` seamlessly resolves via its 256-bit `endpoint_id`!
                if resolve_res.is_err() {
                    let is_rl = matches!(
                        resolve_res,
                        Err(crate::error::OpenUUError::PairingRejected(ref m)) if m == RATE_LIMIT_ERR
                    );
                    if !is_rl {
                        if let Some(ref tp) = trusted_entry {
                            if !tp.endpoint_id.is_empty() {
                                emit_step(&format!(
                                    "正在通过已信任设备密钥获取 {pretty_code} 最新在线地址..."
                                ));
                                if let Ok(ep_resp) = coord_resolve_endpoint(
                                    &cur_id.wan_config.coord_url,
                                    cur_id.wan_config.allow_insecure_tls,
                                    &tp.endpoint_id,
                                )
                                .await
                                {
                                    resolve_res = Ok(ep_resp);
                                }
                            }
                        }
                    }
                }

                match resolve_res {
                    Ok(resp) if resp.found && !resp.ticket.is_empty() => {
                        if let Ok(t) = OpenUUTicket::decode(&resp.ticket) {
                            if let Ok(addr) = t.to_endpoint_addr(&extra_relays) {
                                target_ep_addr = Some(addr);
                                resolved_ticket = Some(t);
                            }
                        }
                    }
                    Err(crate::error::OpenUUError::PairingRejected(ref m))
                        if m == RATE_LIMIT_ERR =>
                    {
                        rate_limited = true;
                    }
                    _ => {}
                }
            }

            // Fallback: check local TrustedPeer cache ONLY when already paired (`trusted_entry` exists)
            if !rate_limited && target_ep_addr.is_none() {
                if let Some(tp) = trusted_entry {
                    emit_step("寻址服务未命中，正在使用本地缓存地址尝试重连...");
                    if tp.last_ticket.starts_with(TICKET_PREFIX) {
                        if let Ok(t) = OpenUUTicket::decode(&tp.last_ticket) {
                            if let Ok(addr) = t.to_endpoint_addr(&extra_relays) {
                                target_ep_addr = Some(addr);
                                resolved_ticket = Some(t);
                            }
                        }
                    }
                    if target_ep_addr.is_none() && !tp.endpoint_id.is_empty() {
                        if let Ok(pk) = PublicKey::from_str(&tp.endpoint_id) {
                            let addrs: Vec<TransportAddr> = extra_relays
                                .iter()
                                .cloned()
                                .map(TransportAddr::Relay)
                                .collect();
                            target_ep_addr = Some(EndpointAddr::from_parts(pk, addrs));
                        }
                    }
                }
            }

            if target_ep_addr.is_none() {
                let hint = if rate_limited {
                    RATE_LIMIT_ERR
                } else if cur_id.wan_config.coord_url.trim().is_empty() {
                    "未配置 9 位设备码寻址服务地址：请在「网络与日志」点击「使用公共服务域名」，或直接粘贴被控端复制的 openuu:// 跨网连接串"
                } else {
                    UNIFIED_AUTH_OR_CODE_ERR
                };
                emit_step(&format!("connect failed: {hint}"));
                return;
            }
        } else if let Some(tp) = cur_id.find_trusted_by_code_or_id(&raw_target) {
            // Reconnecting to a saved TrustedPeer by `device_id` or `endpoint_id`
            saved_code = tp.device_code.clone();
            emit_step(&format!("正在查询已信任设备 {} 的最新在线地址...", tp.device_name));
            if !cur_id.wan_config.coord_url.trim().is_empty() {
                let resolve_res = if !pin_owned.trim().is_empty() && tp.device_code.len() == 9 {
                    coord_resolve_code(
                        &cur_id.wan_config.coord_url,
                        cur_id.wan_config.allow_insecure_tls,
                        &tp.device_code,
                        &pin_owned,
                    )
                    .await
                } else if !tp.endpoint_id.is_empty() {
                    coord_resolve_endpoint(
                        &cur_id.wan_config.coord_url,
                        cur_id.wan_config.allow_insecure_tls,
                        &tp.endpoint_id,
                    )
                    .await
                } else {
                    Err(crate::error::OpenUUError::PairingRejected(
                        UNIFIED_AUTH_OR_CODE_ERR.into(),
                    ))
                };
                if let Ok(resp) = resolve_res {
                    if resp.found {
                        if let Ok(t) = OpenUUTicket::decode(&resp.ticket) {
                            if let Ok(addr) = t.to_endpoint_addr(&extra_relays) {
                                target_ep_addr = Some(addr);
                                resolved_ticket = Some(t);
                            }
                        }
                    }
                }
            }
            if target_ep_addr.is_none() && tp.last_ticket.starts_with(TICKET_PREFIX) {
                if let Ok(t) = OpenUUTicket::decode(&tp.last_ticket) {
                    if let Ok(addr) = t.to_endpoint_addr(&extra_relays) {
                        target_ep_addr = Some(addr);
                        resolved_ticket = Some(t);
                    }
                }
            }
            if target_ep_addr.is_none() && !tp.endpoint_id.is_empty() {
                if let Ok(pk) = PublicKey::from_str(&tp.endpoint_id) {
                    let addrs: Vec<TransportAddr> = extra_relays
                        .iter()
                        .cloned()
                        .map(TransportAddr::Relay)
                        .collect();
                    target_ep_addr = Some(EndpointAddr::from_parts(pk, addrs));
                }
            }
            // If TrustedPeer was a direct IP:Port LAN/DDNS entry without Iroh EndpointId
            if target_ep_addr.is_none() && !tp.last_ticket.is_empty() {
                let (h, p) = split_host_and_port(&tp.last_ticket, fallback_port);
                emit_step(&format!("正在解析历史直连地址 {h}:{p}..."));
                if let Ok(sa) = resolve_host_socket_addr(&h, p).await {
                    emit_step(&format!("正在向 {sa} 发起 QUIC 加密握手与身份验证..."));
                    let fp = Some(tp.cert_fingerprint.clone()).filter(|s| !s.is_empty());
                    match connect_to_host_pinned(&cur_id, sa, &pin_owned, fp).await {
                        Ok((session, channels, ack, _, _)) => {
                            if !is_current() {
                                session.close();
                                return;
                            }
                            let conn_msg = format!("connected to host: {}", ack.device_name);
                            attach_session_callbacks(
                                session,
                                channels,
                                active_session,
                                audio_cb,
                                on_control,
                                on_video,
                                on_status,
                                ctx,
                                &conn_msg,
                                "disconnected from host",
                                None,
                            );
                            return;
                        }
                        Err(e) => {
                            emit_step(&format!("connect failed: {e}"));
                            return;
                        }
                    }
                }
            }
        } else if let Ok(pk) = PublicKey::from_str(&raw_target) {
            // Raw Iroh EndpointId string
            emit_step("正在准备对端公钥直连与加密中继路由...");
            let addrs: Vec<TransportAddr> = extra_relays
                .iter()
                .cloned()
                .map(TransportAddr::Relay)
                .collect();
            target_ep_addr = Some(EndpointAddr::from_parts(pk, addrs));
        } else {
            // Direct IPv4 / IPv6 / DDNS hostname[:port]
            let (host_part, port_part) = split_host_and_port(&raw_target, fallback_port);
            emit_step(&format!("正在解析目标地址 {host_part}:{port_part}..."));
            match resolve_host_socket_addr(&host_part, port_part).await {
                Ok(addr) => {
                    emit_step(&format!("正在向 {addr} 发起 QUIC 加密握手与身份验证..."));
                    let connect = async {
                        #[cfg(any(target_os = "macos", windows, target_os = "ios", target_os = "android", target_env = "ohos"))]
                        if let Some(route) = tail_route {
                            let endpoint = route.endpoint(addr.ip()).await?;
                            return crate::transport::dial_quinn(addr, tail_pin, Some(&cur_id), Some(endpoint))
                                .await?.handshake(&cur_id, &pin_owned).await;
                        }
                        connect_to_host_pinned(&cur_id, addr, &pin_owned, tail_pin).await
                    };
                    match connect.await {
                        Ok((session, channels, ack, cert_fp, verified_pk)) => {
                            if !is_current() {
                                session.close();
                                return;
                            }
                            #[cfg(any(target_os = "macos", windows, target_os = "ios", target_os = "android", target_env = "ohos"))]
                            if let Some(target) = &tail_code {
                                if ack.device_id != target.device_id
                                    || (!target.endpoint_id.is_empty()
                                        && verified_pk.as_deref() != Some(&target.endpoint_id))
                                {
                                    session.close();
                                    emit_step("connect failed: Tailscale device identity mismatch");
                                    return;
                                }
                            }
                            if let Ok(mut guard) = identity_arc.lock() {
                                let old = guard.trusted_peers.get(&ack.device_id).cloned();
                                #[cfg(any(target_os = "macos", windows, target_os = "ios", target_os = "android", target_env = "ohos"))]
                                let code_and_ticket = tail_code.map(|t| (t.code, t.ticket));
                                #[cfg(not(any(target_os = "macos", windows, target_os = "ios", target_os = "android", target_env = "ohos")))]
                                let code_and_ticket: Option<(String, Option<String>)> = None;
                                let (device_code, ticket) = code_and_ticket.unwrap_or_default();
                                let _ = guard.trust_peer(TrustedPeer {
                                    device_id: ack.device_id.clone(),
                                    device_name: ack.device_name.clone(),
                                    cert_fingerprint: cert_fp.unwrap_or_default(),
                                    endpoint_id: verified_pk.unwrap_or_default(),
                                    device_code,
                                    last_relay_url: String::new(),
                                    last_ticket: ticket.or_else(|| old.filter(|p| tail_only && p.last_ticket.starts_with(TICKET_PREFIX))
                                        .map(|p| p.last_ticket)).unwrap_or_else(|| format!("{host_part}:{port_part}")),
                                    last_connected_ms: now_epoch_ms(),
                                    allow_inbound: false,
                                });
                            }
                            let conn_msg = format!("connected to host: {}{}", ack.device_name, if tail_only { " (Tailscale)" } else { "" });
                            attach_session_callbacks(
                                session,
                                channels,
                                active_session,
                                audio_cb,
                                on_control,
                                on_video,
                                on_status,
                                ctx,
                                &conn_msg,
                                "disconnected from host",
                                None,
                            );
                            return;
                        }
                        Err(e) => {
                            emit_step(&format!("connect failed: {e}"));
                            return;
                        }
                    }
                }
                Err(e) => {
                    emit_step(&format!("connect failed: {e}"));
                    return;
                }
            }
        }

        // ====================================================================
        // Happy-Eyeballs Concurrent Multi-Path Race:
        // Races Same-Subnet Unicast LAN QUIC + Public Direct QUIC (IPv6 / Port-Forward)
        // + Iroh (concurrent UDP hole-punching + Relay) in parallel!
        // A short LAN lead avoids unnecessary WAN setup on a real LAN without
        // penalizing two different sites that happen to use the same /24.
        // - Public Direct QUIC races concurrently from t=0ms instead of waiting 22s for Iroh timeout.
        // ====================================================================
        let Some(mut ep_addr) = target_ep_addr else {
            emit_step("connect failed: unable to build target EndpointAddr");
            return;
        };

        let same_subnet_lan_sa: Option<(SocketAddr, Option<String>)> = resolved_ticket
            .as_ref()
            .filter(|t| t.lan_quic_port > 0)
            .and_then(|t| {
                let my_lan_v4s = local_private_ipv4s();
                let lan_v4 = t.direct_addrs.iter().find_map(|sa| match sa.ip() {
                    std::net::IpAddr::V4(v4)
                        if my_lan_v4s
                            .iter()
                            .any(|mine| shares_ipv4_lan_subnet(*mine, v4)) =>
                    {
                        Some(v4)
                    }
                    _ => None,
                })?;
                let expected_fp = cur_id
                    .trusted_peers
                    .get(&t.device_id)
                    .map(|tp| tp.cert_fingerprint.clone())
                    .filter(|s| !s.is_empty())
                    .or_else(|| Some(t.cert_fingerprint.clone()).filter(|s| !s.is_empty()));
                Some((
                    SocketAddr::new(std::net::IpAddr::V4(lan_v4), t.lan_quic_port),
                    expected_fp,
                ))
            });

        let public_direct_candidates: Vec<(SocketAddr, String)> = resolved_ticket
            .as_ref()
            .filter(|t| t.lan_quic_port > 0)
            .map(|t| {
                let pinned_fp = cur_id
                    .trusted_peers
                    .get(&t.device_id)
                    .map(|tp| tp.cert_fingerprint.clone())
                    .filter(|s| !s.is_empty())
                    .or_else(|| Some(t.cert_fingerprint.clone()).filter(|s| !s.is_empty()));
                let Some(fp) = pinned_fp else {
                    return Vec::new();
                };
                t.public_quic_candidates()
                    .into_iter()
                    .map(|addr| (addr, fp.clone()))
                    .collect()
            })
            .unwrap_or_default();

        // Phase 1: Race QUIC transport establishment ONLY (no `Hello` sent during the race).
        // Once the first transport connects, abort and drain all losing tasks so their
        // `PendingClientTransport` handles immediately close with `"race lost"`, then execute
        // Phase 2 (`Hello` / `HelloAck`) on the single winner.
        enum DialRaceOutcome {
            DirectReady {
                is_lan: bool,
                transport: PendingClientTransport,
            },
            IrohReady {
                transport: PendingClientTransport,
                client_lease: SharedIrohClientLease,
            },
            IrohFailed(crate::error::OpenUUError),
            DirectFailed(crate::error::OpenUUError),
        }

        enum DialWinner {
            Direct {
                is_lan: bool,
                transport: PendingClientTransport,
            },
            Iroh {
                transport: PendingClientTransport,
                client_lease: SharedIrohClientLease,
            },
        }

        let dial_timeout = Duration::from_secs(22);
        let recent_reconnect = !has_warm_ep && resolved_ticket.as_ref().is_some_and(|ticket| {
            !ticket.relay_urls.is_empty() && cur_id.trusted_peers.get(&ticket.device_id)
                .is_some_and(|peer| recent_relay_peer(peer, &ticket.endpoint_id, now_epoch_ms()))
        });
        let mixed_dial = relay_bootstrap(&ep_addr).is_some();
        let first_dial_timeout = if mixed_dial {
            // Leave time for a clean relay handshake inside the 22 s budget.
            Duration::from_secs(6)
        } else if recent_reconnect {
            Duration::from_secs(8)
        } else if has_warm_ep {
            Duration::from_secs(14)
        } else {
            dial_timeout
        };

        let mut race_set: tokio::task::JoinSet<DialRaceOutcome> = tokio::task::JoinSet::new();

        if let Some((lan_sa, expected_fp)) = same_subnet_lan_sa.clone() {
            emit_step(&format!(
                "检测到同网段内网地址 {}，正在并发竞速内网直连与跨网穿透...",
                lan_sa.ip()
            ));
            race_set.spawn(async move {
                match tokio::time::timeout(
                    Duration::from_millis(1200),
                    dial_host_pinned(lan_sa, expected_fp),
                )
                .await
                {
                    Ok(Ok(transport)) => DialRaceOutcome::DirectReady {
                        is_lan: true,
                        transport,
                    },
                    Ok(Err(e)) => DialRaceOutcome::DirectFailed(e),
                    Err(_) => DialRaceOutcome::DirectFailed(crate::error::OpenUUError::Wan(
                        "lan direct timeout".into(),
                    )),
                }
            });
        }

        for (direct_sa, fp) in public_direct_candidates {
            race_set.spawn(async move {
                match tokio::time::timeout(
                    Duration::from_millis(2500),
                    dial_host_pinned(direct_sa, Some(fp)),
                )
                .await
                {
                    Ok(Ok(transport)) => DialRaceOutcome::DirectReady {
                        is_lan: false,
                        transport,
                    },
                    Ok(Err(e)) => DialRaceOutcome::DirectFailed(e),
                    Err(_) => DialRaceOutcome::DirectFailed(crate::error::OpenUUError::Wan(
                        "public direct timeout".into(),
                    )),
                }
            });
        }

        // System and plugin routes share the ticket's pinned QUIC handshake.
        // A peer name is a routing hint only. No password goes to a losing path.
        #[cfg(any(target_os = "macos", windows))]
        if let Some(t) = resolved_ticket.as_ref() {
            let route = crate::tailscale::current();
            if let Some(addr) = route.candidate(t) {
                let fp = cur_id.trusted_peers.get(&t.device_id)
                    .map(|p| p.cert_fingerprint.clone()).filter(|s| !s.is_empty())
                    .unwrap_or_else(|| t.cert_fingerprint.clone());
                if fp.len() == 64 && fp.bytes().all(|b| b.is_ascii_hexdigit()) {
                    race_set.spawn(async move {
                        let dial = async {
                            let endpoint = route.endpoint(addr.ip()).await?;
                            crate::transport::dial_quinn(addr, Some(fp), None, Some(endpoint)).await
                        };
                        match tokio::time::timeout(Duration::from_secs(8), dial).await {
                            Ok(Ok(transport)) => DialRaceOutcome::DirectReady { is_lan: false, transport },
                            Ok(Err(e)) => DialRaceOutcome::DirectFailed(e),
                            Err(_) => DialRaceOutcome::DirectFailed(crate::error::OpenUUError::Wan(
                                "Tailscale timeout".into(),
                            )),
                        }
                    });
                }
            }
        }

        // Mobile MagicDNS lookups run inside the race and never delay the normal routes.
        #[cfg(any(target_os = "ios", target_os = "android", target_env = "ohos"))]
        if let Some(ticket) = resolved_ticket.as_ref().filter(|_| crate::tailscale::mobile::enabled()) {
            let ticket = ticket.clone();
            let fp = cur_id.trusted_peers.get(&ticket.device_id)
                .map(|p| p.cert_fingerprint.clone()).filter(|s| !s.is_empty())
                .unwrap_or_else(|| ticket.cert_fingerprint.clone());
            if fp.len() == 64 && fp.bytes().all(|b| b.is_ascii_hexdigit()) {
                race_set.spawn(async move {
                    let dial = async {
                        let (addr, endpoint) = crate::tailscale::mobile::candidate(&ticket).await?;
                        crate::transport::dial_quinn(addr, Some(fp), None, Some(endpoint)).await
                    };
                    match tokio::time::timeout(Duration::from_secs(8), dial).await {
                        Ok(Ok(transport)) => DialRaceOutcome::DirectReady { is_lan: false, transport },
                        Ok(Err(e)) => DialRaceOutcome::DirectFailed(e),
                        Err(_) => DialRaceOutcome::DirectFailed(crate::error::OpenUUError::Wan(
                            "Tailscale timeout".into(),
                        )),
                    }
                });
            }
        }

        // Resolve only from the private tsnet peer map. Never put overlay IPs
        // into public tickets. A losing dial never gets the pairing PIN.
        #[cfg(feature = "embedded-tsnet")]
        if let Some(ticket) = resolved_ticket.as_ref().filter(|t| {
            crate::tsnet::managed_url().is_some() && t.lan_quic_port != 0
                && !t.cert_fingerprint.is_empty()
        }) {
            let remote = ticket.endpoint_id.clone();
            let port = ticket.lan_quic_port;
            let fp = cur_id.trusted_peers.get(&ticket.device_id)
                .map(|p| p.cert_fingerprint.clone()).filter(|s| !s.is_empty())
                .unwrap_or_else(|| ticket.cert_fingerprint.clone());
            let identity = cur_id.clone();
            race_set.spawn(async move {
                let dial = crate::transport::dial_tsnet_peer(&identity, &remote, port, fp);
                // First enrollment and netmap propagation can take several seconds.
                // A ready Iroh or LAN connection still wins immediately.
                let budget = first_dial_timeout.min(Duration::from_secs(12));
                match tokio::time::timeout(budget, dial).await {
                    Ok(Ok(transport)) => DialRaceOutcome::DirectReady { is_lan: false, transport },
                    Ok(Err(e)) => DialRaceOutcome::DirectFailed(e),
                    Err(_) => DialRaceOutcome::DirectFailed(crate::error::OpenUUError::Wan(
                        "Headscale timeout".into(),
                    )),
                }
            });
        }

        // Launch Iroh (concurrent P2P hole-punching + Relay) in the same JoinSet
        {
            let has_lan_headstart = same_subnet_lan_sa.is_some();
            let id_arc_iroh = Arc::clone(&identity_arc);
            let shared_iroh_dial = Arc::clone(&shared_iroh);
            let ep_addr_iroh = ep_addr.clone();
            let attempt_seq_iroh = Arc::clone(&attempt_seq);
            race_set.spawn(async move {
                if has_lan_headstart {
                    tokio::time::sleep(Duration::from_millis(60)).await;
                }
                let emit_iroh = |msg: &str| {
                    if attempt_seq_iroh.load(Ordering::SeqCst) == attempt_id {
                        emit_status(on_status, ctx, msg);
                    }
                };
                if !has_warm_ep && !shared_iroh_dial.has_live_endpoint() {
                    emit_iroh("正在初始化本机打洞组件并探测本地 NAT 公网映射...");
                }
                let (client_ep, client_lease) =
                    match acquire_shared_iroh_for_client(&shared_iroh_dial, &id_arc_iroh).await {
                        Ok(pair) => pair,
                        Err(e) => return DialRaceOutcome::IrohFailed(e),
                    };
                match tokio::time::timeout(
                    first_dial_timeout,
                    dial_iroh_with_progress(&client_ep, ep_addr_iroh, |step| emit_iroh(step)),
                )
                .await
                {
                    Ok(Ok(transport)) => DialRaceOutcome::IrohReady {
                        transport,
                        client_lease,
                    },
                    Ok(Err(e)) => DialRaceOutcome::IrohFailed(e),
                    Err(_) => DialRaceOutcome::IrohFailed(crate::error::OpenUUError::Wan(
                        "连接超时：双方中继或直连 UDP 不可达".into(),
                    )),
                }
            });
        }

        let mut winner: Option<DialWinner> = None;
        let mut iroh_dial_err: Option<crate::error::OpenUUError> = None;
        let mut last_direct_err: Option<crate::error::OpenUUError> = None;

        while let Some(joined) = race_set.join_next().await {
            let Ok(outcome) = joined else { continue };
            match outcome {
                DialRaceOutcome::DirectReady { is_lan, transport } => {
                    winner = Some(DialWinner::Direct { is_lan, transport });
                    break;
                }
                DialRaceOutcome::IrohReady {
                    transport,
                    client_lease,
                } => {
                    // Prefer a verified direct connection if both dials are
                    // already ready. Never hold a working relay for a timeout.
                    if transport.link_telemetry().is_some_and(|t| t.mode == crate::wan::LinkMode::WanRelay) {
                        while let Some(result) = race_set.try_join_next() {
                            if let Ok(DialRaceOutcome::DirectReady { is_lan, transport }) = result {
                                winner = Some(DialWinner::Direct { is_lan, transport });
                                break;
                            }
                        }
                    }
                    if winner.is_none() {
                        winner = Some(DialWinner::Iroh {
                            transport,
                            client_lease,
                        });
                    }
                    break;
                }
                DialRaceOutcome::IrohFailed(e) => {
                    iroh_dial_err = Some(e);
                }
                DialRaceOutcome::DirectFailed(e) => {
                    last_direct_err = Some(e);
                }
            }
        }

        // Abort and drain every losing task BEFORE starting the single Phase 2 `Hello` handshake.
        // Any already-completed losing `PendingClientTransport` is dropped here and immediately
        // closes its QUIC connection with `"race lost"`.
        race_set.shutdown().await;

        if !is_current() {
            drop(winner);
            return;
        }

        // No application Hello or PIN has been sent on a failed dial.
        let retry_mixed_dial = mixed_dial && winner.is_none();
        let retry_before_hello = (recent_reconnect || mixed_dial) && winner.is_none();
        let mut direct_handshake_failed = false;
        let mut connect_res: crate::error::Result<(
            Arc<PeerSession>,
            IncomingChannels,
            pb::HelloAck,
            String,
            SharedIrohClientLease,
        )> = match winner {
            Some(DialWinner::Direct { is_lan, transport }) => {
                match tokio::time::timeout(
                    CLIENT_HANDSHAKE_TIMEOUT,
                    transport.handshake(&cur_id, &pin_owned),
                )
                .await
                {
                    Ok(Ok((session, channels, ack, cert_fp, verified_pk))) => {
                        if !is_current() {
                            session.close();
                            return;
                        }
                        let link = session.link_telemetry();
                        if let Some(ref t) = resolved_ticket {
                            let ticket_str = t.encode().unwrap_or_default();
                            if let Ok(mut guard) = identity_arc.lock() {
                                let _ = guard.trust_peer(TrustedPeer {
                                    device_id: ack.device_id.clone(),
                                    device_name: ack.device_name.clone(),
                                    cert_fingerprint: cert_fp
                                        .unwrap_or_else(|| t.cert_fingerprint.clone()),
                                    endpoint_id: verified_pk
                                        .unwrap_or_else(|| t.endpoint_id.clone()),
                                    device_code: saved_code,
                                    last_relay_url: t
                                        .relay_urls
                                        .first()
                                        .cloned()
                                        .unwrap_or_default(),
                                    last_ticket: ticket_str,
                                    last_connected_ms: now_epoch_ms(),
                                    allow_inbound: false,
                                });
                            }
                        }
                        #[cfg(feature = "embedded-tsnet")]
                        let overlay = link.remote_addr.parse::<SocketAddr>().is_ok_and(|a| crate::tsnet::is_overlay(a.ip()));
                        #[cfg(not(feature = "embedded-tsnet"))]
                        let overlay = false;
                        #[cfg(any(target_os = "macos", windows))]
                        let overlay = overlay || link.remote_addr.parse::<SocketAddr>()
                            .is_ok_and(|a| crate::tailscale::path(a.ip()).is_some());
                        #[cfg(any(target_os = "ios", target_os = "android", target_env = "ohos"))]
                        let overlay = overlay || link.link_transport == crate::wan::LinkTransport::TailscaleSystem;
                        let conn_msg = if overlay {
                            format!("connected to host: {} (Tailscale {}ms)", ack.device_name, link.rtt_ms)
                        } else if is_lan {
                            format!("connected to host: {} (局域网直连)", ack.device_name)
                        } else {
                            format!(
                                "connected to host: {} (P2P 直连 {}ms)",
                                ack.device_name, link.rtt_ms
                            )
                        };
                        attach_session_callbacks(
                            session,
                            channels,
                            active_session,
                            audio_cb,
                            on_control,
                            on_video,
                            on_status,
                            ctx,
                            &conn_msg,
                            "disconnected from host",
                            None,
                        );
                        return;
                    }
                    Ok(Err(e)) => {
                        if !matches!(e, crate::error::OpenUUError::PairingRejected(_)) {
                            direct_handshake_failed = true;
                        }
                        Err(e)
                    }
                    Err(_) => {
                        direct_handshake_failed = true;
                        Err(crate::error::OpenUUError::Wan(
                            "直连握手超时，正在切换跨网穿透重试...".into(),
                        ))
                    }
                }
            }
            Some(DialWinner::Iroh {
                transport,
                client_lease,
            }) => {
                if let Some(telemetry) = transport.link_telemetry() {
                    emit_step(&format_iroh_tunnel_ready_step(&telemetry));
                }
                match tokio::time::timeout(
                    CLIENT_HANDSHAKE_TIMEOUT,
                    transport.handshake(&cur_id, &pin_owned),
                )
                .await
                {
                    Ok(Ok((session, channels, ack, _cert_fp, verified_pk))) => Ok((
                        session,
                        channels,
                        ack,
                        verified_pk.unwrap_or_default(),
                        client_lease,
                    )),
                    Ok(Err(e)) => {
                        drop(client_lease);
                        Err(e)
                    }
                    Err(_) => {
                        drop(client_lease);
                        Err(crate::error::OpenUUError::Wan(
                            "跨网握手超时：远端主机未响应身份认证".into(),
                        ))
                    }
                }
            }
            None => Err(iroh_dial_err.or(last_direct_err).unwrap_or_else(|| {
                crate::error::OpenUUError::Wan(
                    "连接超时：双方中继或直连 UDP 不可达".into(),
                )
            })),
        };

        // On non-auth WAN errors: refresh (or reset when idle) the shared `iroh::Endpoint`
        // (handles Wi-Fi/5G/VPN changes and mobile Doze/background socket suspension without
        // breaking an active Host or sibling remote sessions), optionally refresh a stale
        // ticket, and retry once.
        if let Err(ref first_err) = connect_res {
            if !matches!(first_err, crate::error::OpenUUError::PairingRejected(_)) {
                refresh_or_reset_shared_iroh_after_error(&shared_iroh).await;

                if !is_current() {
                    return;
                }

                let retry_allowed = retry_before_hello || has_warm_ep || direct_handshake_failed;
                let explicit_ticket = raw_target.starts_with(TICKET_PREFIX);
                let expected_device = if explicit_ticket {
                    resolved_ticket
                        .as_ref()
                        .filter(|t| t.endpoint_id == ep_addr.id.to_string())
                        .map(|t| t.device_id.as_str())
                } else {
                    saved_retry_peer(
                        &cur_id,
                        &raw_target,
                        &ep_addr,
                        retry_allowed,
                        !pin_owned.is_empty(),
                    )
                    .map(|peer| peer.device_id.as_str())
                };
                let mut refreshed_ticket = false;
                let mut lookup_elapsed = Duration::ZERO;
                if let Some(device_id) =
                    expected_device.filter(|_| !cur_id.wan_config.coord_url.trim().is_empty())
                {
                    emit_step("原连接串可能已变更，正在向寻址服务查询最新地址...");
                    let started = Instant::now();
                    let endpoint_id = ep_addr.id.to_string();
                    let lookup = coord_resolve_endpoint(
                        &cur_id.wan_config.coord_url,
                        cur_id.wan_config.allow_insecure_tls,
                        &endpoint_id,
                    );
                    let refreshed = tokio::time::timeout(RETRY_LOOKUP_LIMIT, lookup)
                        .await
                        .ok()
                        .and_then(Result::ok)
                        .filter(|resp| resp.found && resp.ticket != raw_target)
                        .and_then(|resp| {
                            refreshed_retry_route(&resp.ticket, &ep_addr, device_id, &extra_relays)
                        });
                    lookup_elapsed = started.elapsed();
                    if let Some((fresh_ticket, fresh_addr)) = refreshed {
                        resolved_ticket = Some(fresh_ticket);
                        ep_addr = fresh_addr;
                        refreshed_ticket = true;
                    }
                }

                if retry_allowed || (explicit_ticket && refreshed_ticket) {
                    if !is_current() {
                        return;
                    }
                    if refreshed_ticket {
                        emit_step("已获取最新在线地址，正在初始化第 2 次穿透重连...");
                    } else {
                        emit_step("检测到本机网络通道可能已失效，正在重建打洞组件并自动重试...");
                    }
                    if let Ok((fresh_ep, retry_lease)) =
                        acquire_shared_iroh_for_client(&shared_iroh, &identity_arc).await
                    {
                        let retry_timeout = if retry_before_hello {
                            dial_timeout - first_dial_timeout
                        } else {
                            dial_timeout
                        }
                        .saturating_sub(lookup_elapsed);
                        let retry_target = if retry_mixed_dial && !refreshed_ticket {
                            relay_bootstrap(&ep_addr).unwrap_or_else(|| ep_addr.clone())
                        } else {
                            ep_addr.clone()
                        };
                        connect_res = match tokio::time::timeout(
                            retry_timeout,
                            connect_via_iroh_with_progress(
                                &fresh_ep,
                                &cur_id,
                                retry_target,
                                &pin_owned,
                                |step| emit_step(step),
                            ),
                        )
                        .await
                        {
                            Ok(Ok((session, channels, ack, verified_pk))) => {
                                Ok((session, channels, ack, verified_pk, retry_lease))
                            }
                            Ok(Err(e)) => Err(e),
                            Err(_) => Err(crate::error::OpenUUError::Wan(
                                format!("重试连接超时（{}s）：请检查双方网络/代理或自建中继连通性", retry_timeout.as_secs()),
                            )),
                        };
                    }
                }
            }
        }

        match connect_res {
            Ok((session, channels, ack, verified_host_pk, client_lease)) => {
                if !is_current() {
                    session.close();
                    return;
                }
                let link = session.link_telemetry();
                let ticket_str = resolved_ticket
                    .as_ref()
                    .and_then(|t| t.encode().ok())
                    .unwrap_or_default();
                let relay_str = resolved_ticket
                    .as_ref()
                    .and_then(|t| t.relay_urls.first().cloned())
                    .unwrap_or_default();
                let cert_fp_str = resolved_ticket
                    .as_ref()
                    .map(|t| t.cert_fingerprint.clone())
                    .unwrap_or_default();

                if let Ok(mut guard) = identity_arc.lock() {
                    let _ = guard.trust_peer(TrustedPeer {
                        device_id: ack.device_id.clone(),
                        device_name: ack.device_name.clone(),
                        cert_fingerprint: cert_fp_str,
                        endpoint_id: verified_host_pk,
                        device_code: saved_code,
                        last_relay_url: relay_str,
                        last_ticket: ticket_str,
                        last_connected_ms: now_epoch_ms(),
                        allow_inbound: false,
                    });
                }

                let mode_zh = match link.mode {
                    crate::wan::LinkMode::Lan => "局域网直连",
                    crate::wan::LinkMode::WanDirect => "P2P 直连",
                    crate::wan::LinkMode::WanRelay => "中继保底",
                };
                let conn_msg = format!(
                    "connected to host: {} ({} {}ms)",
                    ack.device_name, mode_zh, link.rtt_ms
                );
                attach_session_callbacks(
                    session,
                    channels,
                    active_session,
                    audio_cb,
                    on_control,
                    on_video,
                    on_status,
                    ctx,
                    &conn_msg,
                    "disconnected from host",
                    Some(IrohSession::Client(client_lease)),
                );
            }
            Err(e) => {
                let msg = match e {
                    crate::error::OpenUUError::PairingRejected(ref m) => m.clone(),
                    _ if norm_code.len() == 9 && resolved_ticket.is_none() => {
                        UNIFIED_AUTH_OR_CODE_ERR.to_string()
                    }
                    _ => {
                        let relays: Vec<String> =
                            ep_addr.relay_urls().map(|u| u.to_string()).collect();
                        let direct_cnt = ep_addr.ip_addrs().count();
                        if relays.is_empty() {
                            format!("{e}（无中继地址，候选直连IP={direct_cnt}）")
                        } else {
                            format!(
                                "{e}（目标中继={}，候选直连IP={direct_cnt}）",
                                relays.join(",")
                            )
                        }
                    }
                };
                emit_step(&format!("connect failed: {msg}"));
            }
        }
    });
    rt_ref.register_connect_abort(join.abort_handle());

    0
}

pub(crate) fn split_host_and_port(raw: &str, default_port: u16) -> (String, u16) {
    let trimmed = raw.trim();
    // Bracketed IPv6: `[240e:...]:39481` or `[240e:...]`
    if let Some(rest) = trimmed.strip_prefix('[') {
        if let Some((v6, after)) = rest.split_once(']') {
            if let Some(p_str) = after.strip_prefix(':') {
                if let Ok(p) = p_str.parse::<u16>() {
                    return (v6.to_string(), p);
                }
            }
            return (v6.to_string(), default_port);
        }
    }
    // Unbracketed IPv6 literal has multiple colons (`240e:390::1`)
    if trimmed.matches(':').count() > 1 {
        return (trimmed.to_string(), default_port);
    }
    if let Some((h, p_str)) = trimmed.rsplit_once(':') {
        if let Ok(p) = p_str.parse::<u16>() {
            return (h.to_string(), p);
        }
    }
    (trimmed.to_string(), default_port)
}

#[no_mangle]
pub unsafe extern "C" fn openuu_disconnect(rt: *mut OpenUURuntime) {
    if rt.is_null() {
        return;
    }
    let rt = &*rt;
    rt.cancel_in_flight_connect();
    rt.active_session.disconnect(None);
}

#[no_mangle]
pub unsafe extern "C" fn openuu_update_host_diag_state(
    rt: *mut OpenUURuntime,
    active_streams: u32,
    target_fps: u32,
    dynamic_res_enabled: bool,
    has_screen_permission: bool,
    has_input_permission: bool,
) -> i32 {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        if rt.is_null() {
            return -1;
        }
        let rt_ref = &*rt;
        let cur_id = rt_ref.snapshot_identity();
        let prev_nat = rt_ref
            .shared_iroh
            .cached_stun_outcome()
            .map(|s| s.nat_type_code().to_string())
            .or_else(|| {
                rt_ref
                    .host_diag_state
                    .read()
                    .ok()
                    .map(|g| g.host_nat_type.clone())
                    .filter(|s| !s.is_empty() && s != "unknown")
            })
            .unwrap_or_else(|| "unknown".to_string());
        let snap = HostDiagSnapshot {
            host_name: cur_id.device_name,
            host_os: std::env::consts::OS.to_string(),
            active_streams,
            target_fps: if target_fps > 0 { target_fps } else { 45 },
            dynamic_res_enabled,
            has_screen_permission,
            has_input_permission,
            host_nat_type: prev_nat,
            host_has_ipv6: crate::wan::detect_local_network_env().has_global_ipv6,
        };
        if let Ok(mut g) = rt_ref.host_diag_state.write() {
            *g = snap.clone();
        }
        if let Ok(g) = rt_ref.active_session.current.lock() {
            if let Some(sess) = g.as_ref() {
                sess.set_host_diag_snapshot(snap);
            }
        }
        0
    }))
    .unwrap_or(-99)
}

#[no_mangle]
pub unsafe extern "C" fn openuu_cancel_diagnosis(rt: *mut OpenUURuntime) {
    if rt.is_null() {
        return;
    }
    let rt_ref = &*rt;
    rt_ref.cancel_in_flight_diag();
}

fn enrich_diag_report(
    rep: &mut LinkDiagReport,
    local_nat_opt: Option<&str>,
    ticket_opt: Option<&OpenUUTicket>,
) {
    if let Some(nat) = local_nat_opt {
        if !nat.is_empty() {
            rep.local_nat_type = nat.to_string();
        }
    }
    if let Some(t) = ticket_opt {
        let cand = t.analyze_candidates();
        if cand.has_global_ipv6 {
            rep.remote_has_ipv6 = true;
        }
        if cand.has_public_ipv4 {
            rep.remote_has_public_ipv4 = true;
        }
        // A current host can explicitly report inconclusive STUN results.
        // Use ticket heuristics only when no measurement was reported.
        if rep.remote_nat_type.is_empty()
            || (!rep.probe_supported && rep.remote_nat_type == "unknown")
        {
            rep.remote_nat_type = cand.nat_type_hint;
        }
    }
}

fn emit_diag_failure_report(
    on_result: Option<OpenUUStatusCallback>,
    ctx: SendPtr,
    is_live_session: bool,
    local_nat_opt: Option<&str>,
    ticket_opt: Option<&OpenUUTicket>,
    err_msg: impl Into<String>,
) {
    let local_env = crate::wan::detect_local_network_env();
    let mut rep = LinkDiagReport {
        ok: false,
        error: err_msg.into(),
        is_live_session,
        local_has_ipv6: local_env.has_global_ipv6,
        local_tun_detected: local_env.tun_detected,
        local_tun_interface: local_env.tun_interface,
        local_proxy_detected: local_env.proxy_detected,
        local_proxy_detail: local_env.proxy_detail,
        local_nat_type: "unknown".to_string(),
        remote_nat_type: "unknown".to_string(),
        ..LinkDiagReport::default()
    };
    enrich_diag_report(&mut rep, local_nat_opt, ticket_opt);
    if let Ok(json) = serde_json::to_string(&rep) {
        emit_status(on_result, ctx, &json);
    }
}

#[no_mangle]
pub unsafe extern "C" fn openuu_diagnose_active_session(
    rt: *mut OpenUURuntime,
    on_progress: Option<OpenUUStatusCallback>,
    on_result: Option<OpenUUStatusCallback>,
    user_ctx: *mut c_void,
) -> i32 {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        if rt.is_null() {
            return -1;
        }
        let rt_ref = &*rt;
        let Some(session) = rt_ref.active_session.current.lock().ok().and_then(|g| g.clone()) else {
            return -3;
        };
        let shared_iroh = Arc::clone(&rt_ref.shared_iroh);
        let diag_config = rt_ref.snapshot_identity().wan_config;
        let peer_ep_id = session.iroh_connection().map(|c| c.remote_id().to_string());
        let saved_ticket = rt_ref.identity.lock().ok().and_then(|id| {
            let ep = peer_ep_id.as_deref().unwrap_or("");
            id.trusted_peers
                .values()
                .find(|tp| (!ep.is_empty() && tp.endpoint_id == ep) || tp.device_name == session.peer_name())
                .filter(|tp| tp.last_ticket.starts_with(TICKET_PREFIX))
                .and_then(|tp| OpenUUTicket::decode(&tp.last_ticket).ok())
        });
        let ctx = SendPtr::new(user_ctx);
        let (attempt_id, attempt_seq) = rt_ref.begin_diag_attempt();
        let join = rt_ref.tokio_rt.spawn(async move {
            let is_current = || attempt_seq.load(Ordering::SeqCst) == attempt_id;
            let cached_nat = shared_iroh
                .cached_stun_outcome()
                .map(|s| s.nat_type_code().to_string())
                .filter(|s| s != "unknown");
            let nat_fut = async {
                if let Some(n) = cached_nat {
                    n
                } else {
                    crate::wan::diagnose_nat_type(&diag_config, shared_iroh.current_live_endpoint())
                        .await
                        .to_string()
                }
            };
            let diag_fut = session.run_link_diagnostics(true, 0, "", "", false, |step| {
                if is_current() {
                    emit_status(on_progress, ctx, step);
                }
            });
            let (mut report, local_nat) = tokio::join!(diag_fut, nat_fut);
            enrich_diag_report(&mut report, Some(&local_nat), saved_ticket.as_ref());
            if is_current() {
                if let Ok(json) = serde_json::to_string(&report) {
                    emit_status(on_result, ctx, &json);
                }
            }
        });
        rt_ref.register_diag_abort(join.abort_handle());
        0
    }))
    .unwrap_or(-99)
}

#[no_mangle]
pub unsafe extern "C" fn openuu_diagnose_target(
    rt: *mut OpenUURuntime,
    target: *const c_char,
    default_port: u16,
    pin: *const c_char,
    on_progress: Option<OpenUUStatusCallback>,
    on_result: Option<OpenUUStatusCallback>,
    user_ctx: *mut c_void,
) -> i32 {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        if rt.is_null() || target.is_null() || pin.is_null() {
            return -1;
        }
        let rt_ref = &*rt;
        let Ok(target_str) = CStr::from_ptr(target).to_str() else {
            return -2;
        };
        let Ok(pin_str) = CStr::from_ptr(pin).to_str() else {
            return -3;
        };
        let raw_target = target_str.trim().to_string();
        if raw_target.is_empty() {
            return -4;
        }
        let pin_owned = pin_str.trim().to_string();
        let fallback_port = if default_port == 0 { 39481 } else { default_port };

        let identity_arc = Arc::clone(&rt_ref.identity);
        let discovery_arc = Arc::clone(&rt_ref.discovery);
        let shared_iroh = Arc::clone(&rt_ref.shared_iroh);
        let ctx = SendPtr::new(user_ctx);
        let (attempt_id, attempt_seq) = rt_ref.begin_diag_attempt();

        let join = rt_ref.tokio_rt.spawn(async move {
            let is_current = || attempt_seq.load(Ordering::SeqCst) == attempt_id;
            let emit_step = |msg: &str| {
                if is_current() {
                    emit_status(on_progress, ctx, msg);
                }
            };

            let t_dial_start = Instant::now();
            emit_step("stage:handshake");

            let cur_id = identity_arc.lock().unwrap().clone();
            let norm_code = normalize_device_code(&raw_target);

            // 1. Same-LAN mDNS Fast Path
            let predecoded_ticket = if raw_target.starts_with(TICKET_PREFIX) {
                OpenUUTicket::decode(&raw_target).ok()
            } else {
                None
            };
            let lan_peer = discovery_arc.lock().ok().and_then(|g| {
                let d = g.as_ref()?;
                d.find_peer_by_code_or_id(&raw_target).or_else(|| {
                    let t = predecoded_ticket.as_ref()?;
                    if !t.device_code.is_empty() {
                        if let Some(p) = d.find_peer_by_code_or_id(&t.device_code) {
                            return Some(p);
                        }
                    }
                    if !t.endpoint_id.is_empty() {
                        if let Some(p) = d.find_peer_by_code_or_id(&t.endpoint_id) {
                            return Some(p);
                        }
                    }
                    if !t.device_id.is_empty() {
                        return d.find_peer_by_code_or_id(&t.device_id);
                    }
                    None
                })
            });

            if let Some(peer) = lan_peer.clone() {
                if let Some(&lan_ip) = peer
                    .addresses
                    .iter()
                    .find(|ip| ip.is_ipv4())
                    .or_else(|| peer.addresses.first())
                {
                    let lan_addr = SocketAddr::new(lan_ip, peer.port);
                    let expected_fp = cur_id
                        .trusted_peers
                        .get(&peer.device_id)
                        .map(|tp| tp.cert_fingerprint.clone())
                        .filter(|s| !s.is_empty());
                    if let Ok(Ok((session, _ch, ack, _, _))) = tokio::time::timeout(
                        Duration::from_millis(1800),
                        connect_to_host_pinned_with_options(
                            &cur_id,
                            lan_addr,
                            &pin_owned,
                            expected_fp,
                            true,
                        ),
                    )
                    .await
                    {
                        if !is_current() {
                            session.close();
                            return;
                        }
                        let hs_ms = t_dial_start.elapsed().as_millis().min(99999) as u32;
                        let mut report = session
                            .run_link_diagnostics(
                                false,
                                hs_ms,
                                &ack.device_name,
                                &ack.os,
                                true,
                                |step| emit_step(step),
                            )
                            .await;
                        let cached_nat = shared_iroh
                            .cached_stun_outcome()
                            .map(|s| s.nat_type_code().to_string());
                        enrich_diag_report(
                            &mut report,
                            cached_nat.as_deref(),
                            predecoded_ticket.as_ref(),
                        );
                        session.close();
                        if is_current() {
                            if let Ok(json) = serde_json::to_string(&report) {
                                emit_status(on_result, ctx, &json);
                            }
                        }
                        return;
                    }
                }
            }

            // 2. Resolve Ticket / EndpointAddr or Direct IP:Port
            let extra_relays = parse_custom_relay_urls(&cur_id.wan_config.relay_url);
            let mut resolved_ticket: Option<OpenUUTicket> = None;
            let mut target_ep_addr: Option<EndpointAddr> = None;
            let emit_fail = |t_opt: Option<&OpenUUTicket>, msg: String| {
                if is_current() {
                    let cached_nat = shared_iroh
                        .cached_stun_outcome()
                        .map(|s| s.nat_type_code().to_string());
                    emit_diag_failure_report(
                        on_result,
                        ctx,
                        false,
                        cached_nat.as_deref(),
                        t_opt,
                        msg,
                    );
                }
            };

            if raw_target.starts_with(TICKET_PREFIX) {
                match OpenUUTicket::decode(&raw_target) {
                    Ok(t) => match t.to_endpoint_addr(&extra_relays) {
                        Ok(addr) => {
                            target_ep_addr = Some(addr);
                            resolved_ticket = Some(t);
                        }
                        Err(e) => {
                            emit_fail(Some(&t), format!("{e}"));
                            return;
                        }
                    },
                    Err(e) => {
                        emit_fail(None, format!("{e}"));
                        return;
                    }
                }
            } else if norm_code.len() == 9 {
                let mut rate_limited = false;
                let trusted_entry = cur_id.find_trusted_by_code_or_id(&norm_code).cloned();

                if !cur_id.wan_config.coord_url.trim().is_empty() {
                    let mut resolve_res = if !pin_owned.trim().is_empty() {
                        coord_resolve_code(
                            &cur_id.wan_config.coord_url,
                            cur_id.wan_config.allow_insecure_tls,
                            &norm_code,
                            &pin_owned,
                        )
                        .await
                    } else {
                        Err(crate::error::OpenUUError::PairingRejected(
                            UNIFIED_AUTH_OR_CODE_ERR.into(),
                        ))
                    };

                    if resolve_res.is_err() {
                        let is_rl = matches!(
                            resolve_res,
                            Err(crate::error::OpenUUError::PairingRejected(ref m)) if m == RATE_LIMIT_ERR
                        );
                        if !is_rl {
                            if let Some(ref tp) = trusted_entry {
                                if !tp.endpoint_id.is_empty() {
                                    if let Ok(ep_resp) = coord_resolve_endpoint(
                                        &cur_id.wan_config.coord_url,
                                        cur_id.wan_config.allow_insecure_tls,
                                        &tp.endpoint_id,
                                    )
                                    .await
                                    {
                                        resolve_res = Ok(ep_resp);
                                    }
                                }
                            }
                        }
                    }

                    match resolve_res {
                        Ok(resp) if resp.found && !resp.ticket.is_empty() => {
                            if let Ok(t) = OpenUUTicket::decode(&resp.ticket) {
                                if let Ok(addr) = t.to_endpoint_addr(&extra_relays) {
                                    target_ep_addr = Some(addr);
                                    resolved_ticket = Some(t);
                                }
                            }
                        }
                        Err(crate::error::OpenUUError::PairingRejected(ref m))
                            if m == RATE_LIMIT_ERR =>
                        {
                            rate_limited = true;
                        }
                        _ => {}
                    }
                }

                if !rate_limited && target_ep_addr.is_none() {
                    if let Some(tp) = trusted_entry {
                        if tp.last_ticket.starts_with(TICKET_PREFIX) {
                            if let Ok(t) = OpenUUTicket::decode(&tp.last_ticket) {
                                if let Ok(addr) = t.to_endpoint_addr(&extra_relays) {
                                    target_ep_addr = Some(addr);
                                    resolved_ticket = Some(t);
                                }
                            }
                        }
                        if target_ep_addr.is_none() && !tp.endpoint_id.is_empty() {
                            if let Ok(pk) = PublicKey::from_str(&tp.endpoint_id) {
                                let addrs: Vec<TransportAddr> = extra_relays
                                    .iter()
                                    .cloned()
                                    .map(TransportAddr::Relay)
                                    .collect();
                                target_ep_addr = Some(EndpointAddr::from_parts(pk, addrs));
                            }
                        }
                    }
                }

                if target_ep_addr.is_none() {
                    let hint = if rate_limited {
                        RATE_LIMIT_ERR
                    } else {
                        UNIFIED_AUTH_OR_CODE_ERR
                    };
                    emit_fail(resolved_ticket.as_ref(), hint.to_string());
                    return;
                }
            } else if let Some(tp) = cur_id.find_trusted_by_code_or_id(&raw_target) {
                if !cur_id.wan_config.coord_url.trim().is_empty() {
                    let resolve_res = if !pin_owned.trim().is_empty() && tp.device_code.len() == 9 {
                        coord_resolve_code(
                            &cur_id.wan_config.coord_url,
                            cur_id.wan_config.allow_insecure_tls,
                            &tp.device_code,
                            &pin_owned,
                        )
                        .await
                    } else if !tp.endpoint_id.is_empty() {
                        coord_resolve_endpoint(
                            &cur_id.wan_config.coord_url,
                            cur_id.wan_config.allow_insecure_tls,
                            &tp.endpoint_id,
                        )
                        .await
                    } else {
                        Err(crate::error::OpenUUError::PairingRejected(
                            UNIFIED_AUTH_OR_CODE_ERR.into(),
                        ))
                    };
                    if let Ok(resp) = resolve_res {
                        if resp.found {
                            if let Ok(t) = OpenUUTicket::decode(&resp.ticket) {
                                if let Ok(addr) = t.to_endpoint_addr(&extra_relays) {
                                    target_ep_addr = Some(addr);
                                    resolved_ticket = Some(t);
                                }
                            }
                        }
                    }
                }
                if target_ep_addr.is_none() && tp.last_ticket.starts_with(TICKET_PREFIX) {
                    if let Ok(t) = OpenUUTicket::decode(&tp.last_ticket) {
                        if let Ok(addr) = t.to_endpoint_addr(&extra_relays) {
                            target_ep_addr = Some(addr);
                            resolved_ticket = Some(t);
                        }
                    }
                }
                if target_ep_addr.is_none() && !tp.endpoint_id.is_empty() {
                    if let Ok(pk) = PublicKey::from_str(&tp.endpoint_id) {
                        let addrs: Vec<TransportAddr> = extra_relays
                            .iter()
                            .cloned()
                            .map(TransportAddr::Relay)
                            .collect();
                        target_ep_addr = Some(EndpointAddr::from_parts(pk, addrs));
                    }
                }
                if target_ep_addr.is_none() && !tp.last_ticket.is_empty() {
                    let (h, p) = split_host_and_port(&tp.last_ticket, fallback_port);
                    if let Ok(sa) = resolve_host_socket_addr(&h, p).await {
                        let fp = Some(tp.cert_fingerprint.clone()).filter(|s| !s.is_empty());
                        match connect_to_host_pinned_with_options(&cur_id, sa, &pin_owned, fp, true)
                            .await
                        {
                            Ok((session, _ch, ack, _, _)) => {
                                if !is_current() {
                                    session.close();
                                    return;
                                }
                                let hs_ms = t_dial_start.elapsed().as_millis().min(99999) as u32;
                                let mut report = session
                                    .run_link_diagnostics(
                                        false,
                                        hs_ms,
                                        &ack.device_name,
                                        &ack.os,
                                        false,
                                        |step| emit_step(step),
                                    )
                                    .await;
                                let cached_nat = shared_iroh
                                    .cached_stun_outcome()
                                    .map(|s| s.nat_type_code().to_string());
                                enrich_diag_report(
                                    &mut report,
                                    cached_nat.as_deref(),
                                    resolved_ticket.as_ref(),
                                );
                                session.close();
                                if is_current() {
                                    if let Ok(json) = serde_json::to_string(&report) {
                                        emit_status(on_result, ctx, &json);
                                    }
                                }
                                return;
                            }
                            Err(e) => {
                                emit_fail(resolved_ticket.as_ref(), format!("{e}"));
                                return;
                            }
                        }
                    }
                }
            } else if let Ok(pk) = PublicKey::from_str(&raw_target) {
                let addrs: Vec<TransportAddr> = extra_relays
                    .iter()
                    .cloned()
                    .map(TransportAddr::Relay)
                    .collect();
                target_ep_addr = Some(EndpointAddr::from_parts(pk, addrs));
            } else {
                // Direct IPv4 / IPv6 / DDNS hostname[:port]
                let (host_part, port_part) = split_host_and_port(&raw_target, fallback_port);
                match resolve_host_socket_addr(&host_part, port_part).await {
                    Ok(addr) => {
                        match connect_to_host_pinned_with_options(
                            &cur_id, addr, &pin_owned, None, true,
                        )
                        .await
                        {
                            Ok((session, _ch, ack, _, _)) => {
                                if !is_current() {
                                    session.close();
                                    return;
                                }
                                let hs_ms = t_dial_start.elapsed().as_millis().min(99999) as u32;
                                let mut report = session
                                    .run_link_diagnostics(
                                        false,
                                        hs_ms,
                                        &ack.device_name,
                                        &ack.os,
                                        false,
                                        |step| emit_step(step),
                                    )
                                    .await;
                                let cached_nat = shared_iroh
                                    .cached_stun_outcome()
                                    .map(|s| s.nat_type_code().to_string());
                                enrich_diag_report(&mut report, cached_nat.as_deref(), None);
                                session.close();
                                if is_current() {
                                    if let Ok(json) = serde_json::to_string(&report) {
                                        emit_status(on_result, ctx, &json);
                                    }
                                }
                                return;
                            }
                            Err(e) => {
                                emit_fail(None, format!("{e}"));
                                return;
                            }
                        }
                    }
                    Err(e) => {
                        emit_fail(None, format!("{e}"));
                        return;
                    }
                }
            }

            let Some(ep_addr) = target_ep_addr else {
                emit_fail(
                    resolved_ticket.as_ref(),
                    UNIFIED_AUTH_OR_CODE_ERR.to_string(),
                );
                return;
            };

            // 3. Same-Subnet LAN check & Happy-Eyeballs race with `diagnostic_only = true`
            let same_subnet_lan_sa: Option<(SocketAddr, Option<String>)> = resolved_ticket
                .as_ref()
                .filter(|t| t.lan_quic_port > 0)
                .and_then(|t| {
                    let my_lan_v4s = local_private_ipv4s();
                    let lan_v4 = t.direct_addrs.iter().find_map(|sa| match sa.ip() {
                        std::net::IpAddr::V4(v4)
                            if my_lan_v4s
                                .iter()
                                .any(|mine| shares_ipv4_lan_subnet(*mine, v4)) =>
                        {
                            Some(v4)
                        }
                        _ => None,
                    })?;
                    let expected_fp = cur_id
                        .trusted_peers
                        .get(&t.device_id)
                        .map(|tp| tp.cert_fingerprint.clone())
                        .filter(|s| !s.is_empty())
                        .or_else(|| Some(t.cert_fingerprint.clone()).filter(|s| !s.is_empty()));
                    Some((
                        SocketAddr::new(std::net::IpAddr::V4(lan_v4), t.lan_quic_port),
                        expected_fp,
                    ))
                });
            // Only local L2 mDNS multicast discovery (`lan_peer.is_some()`) proves two devices are physically
            // on the same LAN. Never treat matching RFC1918 subnets (e.g. two different homes both using
            // `192.168.1.x` or `192.168.31.x`) as proof of sharing a physical LAN!
            let proven_same_lan = lan_peer.is_some();

            if let Some((lan_sa, expected_fp)) = same_subnet_lan_sa {
                if let Ok(Ok((session, _ch, ack, _, _))) = tokio::time::timeout(
                    Duration::from_millis(900),
                    connect_to_host_pinned_with_options(
                        &cur_id,
                        lan_sa,
                        &pin_owned,
                        expected_fp,
                        true,
                    ),
                )
                .await
                {
                    if !is_current() {
                        session.close();
                        return;
                    }
                    let hs_ms = t_dial_start.elapsed().as_millis().min(99999) as u32;
                    let mut report = session
                        .run_link_diagnostics(
                            false,
                            hs_ms,
                            &ack.device_name,
                            &ack.os,
                            true,
                            |step| emit_step(step),
                        )
                        .await;
                    let cached_nat = shared_iroh
                        .cached_stun_outcome()
                        .map(|s| s.nat_type_code().to_string());
                    enrich_diag_report(
                        &mut report,
                        cached_nat.as_deref(),
                        resolved_ticket.as_ref(),
                    );
                    session.close();
                    if is_current() {
                        if let Ok(json) = serde_json::to_string(&report) {
                            emit_status(on_result, ctx, &json);
                        }
                    }
                    return;
                }
            }

            let (client_ep, _client_lease) =
                match acquire_shared_iroh_for_client(&shared_iroh, &identity_arc).await {
                    Ok(pair) => pair,
                    Err(e) => {
                        emit_fail(resolved_ticket.as_ref(), format!("{e}"));
                        return;
                    }
                };

            let pending = match tokio::time::timeout(
                Duration::from_secs(16),
                dial_iroh_with_progress(&client_ep, ep_addr, |_| {}),
            )
            .await
            {
                Ok(Ok(p)) => p,
                Ok(Err(e)) => {
                    emit_fail(resolved_ticket.as_ref(), format!("{e}"));
                    return;
                }
                Err(_) => {
                    emit_fail(
                        resolved_ticket.as_ref(),
                        "连接超时：对方设备离线或中继/UDP 不可达".to_string(),
                    );
                    return;
                }
            };

            match tokio::time::timeout(
                CLIENT_HANDSHAKE_TIMEOUT,
                pending.handshake_with_options(&cur_id, &pin_owned, true),
            )
            .await
            {
                Ok(Ok((session, _ch, ack, _, _))) => {
                    if !is_current() {
                        session.close();
                        return;
                    }
                    let hs_ms = t_dial_start.elapsed().as_millis().min(99999) as u32;
                    let cached_nat = shared_iroh
                        .cached_stun_outcome()
                        .map(|s| s.nat_type_code().to_string())
                        .filter(|s| s != "unknown");
                    let nat_fut = async {
                        if let Some(n) = cached_nat {
                            n
                        } else {
                            crate::wan::diagnose_nat_type(
                                &cur_id.wan_config,
                                shared_iroh.current_live_endpoint(),
                            )
                            .await
                            .to_string()
                        }
                    };
                    let diag_fut = session.run_link_diagnostics(
                        false,
                        hs_ms,
                        &ack.device_name,
                        &ack.os,
                        proven_same_lan,
                        |step| emit_step(step),
                    );
                    let (mut report, local_nat) = tokio::join!(diag_fut, nat_fut);
                    enrich_diag_report(&mut report, Some(&local_nat), resolved_ticket.as_ref());
                    session.close();
                    if is_current() {
                        if let Ok(json) = serde_json::to_string(&report) {
                            emit_status(on_result, ctx, &json);
                        }
                    }
                }
                Ok(Err(e)) => {
                    let msg = match e {
                        crate::error::OpenUUError::PairingRejected(m) => m,
                        other => format!("{other}"),
                    };
                    emit_fail(resolved_ticket.as_ref(), msg);
                }
                Err(_) => {
                    emit_fail(
                        resolved_ticket.as_ref(),
                        "握手超时：远端主机未响应身份认证".to_string(),
                    );
                }
            }
        });

        rt_ref.register_diag_abort(join.abort_handle());
        0
    }))
    .unwrap_or(-99)
}

/// Notify the runtime that the OS default network interface changed (e.g. Wi-Fi <-> 5G or VPN toggle).
/// - When the shared `iroh::Endpoint` is in use (Host running or active WAN client session), calls
///   `network_change()` (debounced across sibling bridges) to re-probe interfaces & relays without closing it.
/// - When idle, closes the cached shared `iroh::Endpoint` so the next connect binds fresh sockets.
#[no_mangle]
pub unsafe extern "C" fn openuu_notify_network_change(rt: *mut OpenUURuntime) {
    if rt.is_null() {
        return;
    }
    let rt = &*rt;
    let now = Instant::now();
    let shared = Arc::clone(&rt.shared_iroh);
    if !shared.network_change.send_if_modified(|last| {
        if last.is_some_and(|t| now.saturating_duration_since(t) < Duration::from_millis(400)) {
            return false;
        }
        *last = Some(now);
        true
    }) {
        return;
    }
    rt.tokio_rt.spawn(async move {
        refresh_or_reset_shared_iroh(&shared, Some(now)).await;
    });
}

#[no_mangle]
pub unsafe extern "C" fn openuu_stop_host(rt: *mut OpenUURuntime) {
    if rt.is_null() {
        return;
    }
    let rt = &*rt;
    rt.host_running.store(false, Ordering::SeqCst);
    rt.active_session.disconnect(None);
    rt.stop_host_wan_signal_and_release_lease();
    if let Ok(mut ep_guard) = rt.host_endpoint.lock() {
        if let Some(ep) = ep_guard.take() {
            ep.close(0u32.into(), b"host stopped");
        }
    }
    let shared = Arc::clone(&rt.shared_iroh);
    rt.tokio_rt.spawn(async move {
        close_shared_iroh_if_idle(&shared).await;
    });
    if let Ok(mut t_guard) = rt.host_ticket.lock() {
        t_guard.clear();
    }
    if let Ok(mut st) = rt.coord_status.lock() {
        *st = "已停止".to_string();
    }
    if let Ok(mut disc_guard) = rt.discovery.lock() {
        *disc_guard = None;
    }
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_video_frame(
    rt: *mut OpenUURuntime,
    codec: u8,
    flags: u8,
    window_id: u32,
    timestamp_us: u64,
    width: u16,
    height: u16,
    data: *const u8,
    data_len: usize,
) -> i32 {
    if rt.is_null() || data.is_null() || data_len == 0 {
        return -1;
    }
    let rt = &*rt;
    let Ok(codec) = VideoCodec::try_from(codec) else {
        return -2;
    };
    let Some(session) = rt.active_session.current.lock().ok().and_then(|g| g.clone()) else {
        return -3;
    };
    if session.switching_capture.load(Ordering::Acquire) {
        return 1;
    }
    let payload = Bytes::copy_from_slice(slice::from_raw_parts(data, data_len));
    let frame = VideoFrame {
        codec,
        flags,
        window_id,
        timestamp_us,
        width,
        height,
        payload,
    };
    session.submit_video_frame_realtime(rt.tokio_rt, &frame)
}

#[no_mangle]
pub unsafe extern "C" fn openuu_set_audio_callback(
    rt: *mut OpenUURuntime,
    on_audio: Option<OpenUUAudioCallback>,
    user_ctx: *mut c_void,
) -> i32 {
    if rt.is_null() {
        return -1;
    }
    let rt = &*rt;
    if let Ok(mut guard) = rt.audio_cb.lock() {
        *guard = on_audio.map(|cb| (cb, SendPtr::new(user_ctx)));
        0
    } else {
        -2
    }
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_audio_frame(
    rt: *mut OpenUURuntime,
    codec: u8,
    flags: u8,
    channels: u8,
    sample_rate: u32,
    timestamp_us: u64,
    data: *const u8,
    data_len: usize,
) -> i32 {
    if rt.is_null() || data.is_null() || data_len == 0 || data_len > MAX_AUDIO_FRAME_LEN {
        return -1;
    }
    let rt = &*rt;
    let Ok(codec) = AudioCodec::try_from(codec) else {
        return -2;
    };
    let Some(session) = rt.active_session.current.lock().ok().and_then(|g| g.clone()) else {
        return -3;
    };
    if session.switching_capture.load(Ordering::Acquire) {
        return 1;
    }
    let payload = Bytes::copy_from_slice(slice::from_raw_parts(data, data_len));
    let frame = AudioFrame {
        codec,
        flags,
        channels,
        sample_rate,
        timestamp_us,
        payload,
    };
    if session.try_send_audio_frame(&frame).is_err() {
        rt.tokio_rt.spawn(async move {
            let _ = session.send_audio_frame(&frame).await;
        });
    }
    0
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_audio_control(
    rt: *mut OpenUURuntime,
    enabled: bool,
    mute_host: bool,
) -> i32 {
    if rt.is_null() {
        return -1;
    }
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::AudioControl(pb::AudioControlRequest {
            enabled,
            mute_host,
        }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_stream_quality(
    rt: *mut OpenUURuntime,
    quality_mode: u32,
    max_long_edge: u32,
    max_fps: u32,
    max_bitrate_kbps: u32,
    prefer_hevc: bool,
    hevc_unsupported: bool,
) -> i32 {
    if rt.is_null() {
        return -1;
    }
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::StreamQuality(pb::StreamQualityRequest {
            quality_mode,
            max_long_edge,
            max_fps,
            max_bitrate_kbps,
            prefer_hevc: prefer_hevc && !hevc_unsupported,
            hevc_unsupported,
        }),
    )
}

fn send_control_async(rt: &OpenUURuntime, payload: pb::control_envelope::Payload) -> i32 {
    let Some(session) = rt.active_session.current.lock().ok().and_then(|g| g.clone()) else {
        return -3;
    };
    if matches!(&payload, pb::control_envelope::Payload::WindowTopology(_))
        && session.switching_capture.load(Ordering::Acquire)
    {
        return 1;
    }
    let env = pb::ControlEnvelope {
        seq: rt.next_seq(),
        payload: Some(payload),
    };
    if session.try_send_control(&env).is_err() {
        rt.tokio_rt.spawn(async move {
            let _ = session.send_control(&env).await;
        });
    }
    0
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_mouse_event(
    rt: *mut OpenUURuntime,
    window_id: u32,
    x: f32,
    y: f32,
    event_type: u8,
    button: u32,
    click_count: u32,
    modifiers: u32,
) -> i32 {
    if rt.is_null() {
        return -1;
    }
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::MouseEvent(pb::MouseEvent {
            window_id,
            x,
            y,
            r#type: event_type as i32,
            button,
            click_count,
            modifiers,
        }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_scroll_event(
    rt: *mut OpenUURuntime,
    window_id: u32,
    x: f32,
    y: f32,
    delta_x: f32,
    delta_y: f32,
    is_continuous: bool,
    modifiers: u32,
) -> i32 {
    openuu_send_scroll_event_phased(
        rt,
        window_id,
        x,
        y,
        delta_x,
        delta_y,
        is_continuous,
        modifiers,
        0,
        0,
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_scroll_event_phased(
    rt: *mut OpenUURuntime,
    window_id: u32,
    x: f32,
    y: f32,
    delta_x: f32,
    delta_y: f32,
    is_continuous: bool,
    modifiers: u32,
    scroll_phase: u32,
    momentum_phase: u32,
) -> i32 {
    if rt.is_null() {
        return -1;
    }
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::ScrollEvent(pb::ScrollEvent {
            window_id,
            x,
            y,
            delta_x,
            delta_y,
            is_continuous,
            modifiers,
            scroll_phase,
            momentum_phase,
        }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_key_event(
    rt: *mut OpenUURuntime,
    window_id: u32,
    key_code: u32,
    is_down: bool,
    is_repeat: bool,
    modifiers: u32,
) -> i32 {
    if rt.is_null() {
        return -1;
    }
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::KeyEvent(pb::KeyEvent {
            window_id,
            key_code,
            is_down,
            is_repeat,
            modifiers,
        }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_text_commit(
    rt: *mut OpenUURuntime,
    window_id: u32,
    utf8_text: *const c_char,
) -> i32 {
    if rt.is_null() || utf8_text.is_null() {
        return -1;
    }
    let Ok(text) = CStr::from_ptr(utf8_text).to_str() else {
        return -2;
    };
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::TextCommit(pb::TextCommitEvent {
            window_id,
            text: text.to_string(),
        }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_request_keyframe(rt: *mut OpenUURuntime, window_id: u32) -> i32 {
    if rt.is_null() {
        return -1;
    }
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::RequestKeyframe(pb::RequestKeyframe { window_id }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_cursor_update(
    rt: *mut OpenUURuntime,
    kind: *const c_char,
    png_data: *const u8,
    png_len: usize,
    hotspot_x: f32,
    hotspot_y: f32,
) -> i32 {
    if rt.is_null() || kind.is_null() {
        return -1;
    }
    let Ok(kind_str) = CStr::from_ptr(kind).to_str() else {
        return -2;
    };
    let png = if !png_data.is_null() && png_len > 0 {
        slice::from_raw_parts(png_data, png_len).to_vec()
    } else {
        Vec::new()
    };
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::CursorUpdate(pb::CursorUpdate {
            kind: kind_str.to_string(),
            png_data: png,
            hotspot_x,
            hotspot_y,
        }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_window_topology_json(
    rt: *mut OpenUURuntime,
    windows_json: *const c_char,
) -> i32 {
    if rt.is_null() || windows_json.is_null() {
        return -1;
    }
    let Ok(json_str) = CStr::from_ptr(windows_json).to_str() else {
        return -2;
    };
    let Ok(items) = serde_json::from_str::<Vec<WindowSummaryJson>>(json_str) else {
        return -3;
    };
    let windows = items
        .into_iter()
        .enumerate()
        .map(|(idx, w)| pb::WindowInfo {
            window_id: w.window_id,
            parent_window_id: w.parent_window_id,
            kind: w.kind,
            rel_x: w.rel_x,
            rel_y: w.rel_y,
            width: w.width,
            height: w.height,
            scale_factor: 2.0,
            title: w.title,
            z_order: idx as u32,
            icon_png_b64: w.icon_png_b64,
        })
        .collect();
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::WindowTopology(pb::WindowTopologyUpdate { windows }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_request_app_list(rt: *mut OpenUURuntime) -> i32 {
    openuu_request_app_list_ex(rt, false)
}

#[no_mangle]
pub unsafe extern "C" fn openuu_request_app_list_ex(
    rt: *mut OpenUURuntime,
    include_installed: bool,
) -> i32 {
    if rt.is_null() {
        return -1;
    }
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::ListAppsReq(pb::ListAppsRequest { include_installed }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_mobile_viewport(
    rt: *mut OpenUURuntime,
    enabled: bool,
    canvas_width_pt: f32,
    canvas_height_pt: f32,
    device_pixel_ratio: f32,
    preferred_base_width: u32,
    device_kind: *const c_char,
    target_window_id: u32,
    font_zoom_delta: i32,
    has_default_zoom_override: bool,
    default_zoom_steps: i32,
    height_overflow_policy: u32,
    defer_restore_until_disconnect: bool,
    has_disconnect_grace_override: bool,
    disconnect_grace_secs: u32,
    force_restore_all: bool,
) -> i32 {
    if rt.is_null() {
        return -1;
    }
    let kind_str = if device_kind.is_null() {
        "phone".to_string()
    } else {
        CStr::from_ptr(device_kind)
            .to_str()
            .unwrap_or("phone")
            .to_string()
    };
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::MobileViewport(pb::MobileViewportRequest {
            enabled,
            canvas_width_pt,
            canvas_height_pt,
            device_pixel_ratio,
            preferred_base_width,
            device_kind: kind_str,
            target_window_id,
            font_zoom_delta,
            has_default_zoom_override,
            default_zoom_steps,
            height_overflow_policy,
            defer_restore_until_disconnect,
            has_disconnect_grace_override,
            disconnect_grace_secs,
            force_restore_all,
        }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_app_action(
    rt: *mut OpenUURuntime,
    action: i32,
    bundle_id: *const c_char,
    pid: u32,
    window_id: u32,
) -> i32 {
    if rt.is_null() {
        return -1;
    }
    let bid = if bundle_id.is_null() {
        String::new()
    } else {
        CStr::from_ptr(bundle_id)
            .to_str()
            .unwrap_or_default()
            .to_string()
    };
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::AppAction(pb::AppActionRequest {
            action,
            bundle_id: bid,
            pid,
            window_id,
        }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_host_screen_power_req(
    rt: *mut OpenUURuntime,
    screen_off: bool,
) -> i32 {
    if rt.is_null() {
        return -1;
    }
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::HostScreenPowerReq(pb::HostScreenPowerRequest {
            screen_off,
        }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_host_screen_power_state(
    rt: *mut OpenUURuntime,
    supported: bool,
    allowed_by_host: bool,
    physical_lan: bool,
    screen_off_active: bool,
    status_hint: *const c_char,
) -> i32 {
    if rt.is_null() {
        return -1;
    }
    let hint = if status_hint.is_null() {
        String::new()
    } else {
        CStr::from_ptr(status_hint)
            .to_str()
            .unwrap_or_default()
            .to_string()
    };
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::HostScreenPowerState(pb::HostScreenPowerState {
            supported,
            allowed_by_host,
            physical_lan,
            screen_off_active,
            status_hint: hint,
        }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_resize_window(
    rt: *mut OpenUURuntime,
    window_id: u32,
    width: f32,
    height: f32,
) -> i32 {
    if rt.is_null() {
        return -1;
    }
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::ResizeWindow(pb::ResizeWindowRequest {
            window_id,
            width,
            height,
        }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_clipboard_text(
    rt: *mut OpenUURuntime,
    content_hash: *const c_char,
    utf8_text: *const c_char,
) -> i32 {
    if rt.is_null() || content_hash.is_null() || utf8_text.is_null() {
        return -1;
    }
    let Ok(hash) = CStr::from_ptr(content_hash).to_str() else {
        return -2;
    };
    let Ok(text) = CStr::from_ptr(utf8_text).to_str() else {
        return -3;
    };
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::ClipboardSync(pb::ClipboardSync {
            content_hash: hash.to_string(),
            kind: pb::clipboard_sync::Kind::Text as i32,
            text: text.to_string(),
            blob_id: String::new(),
            mime_type: "text/plain".to_string(),
            image_data: Vec::new(),
        }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_clipboard_image(
    rt: *mut OpenUURuntime,
    content_hash: *const c_char,
    mime_type: *const c_char,
    image_data: *const u8,
    image_len: usize,
) -> i32 {
    if rt.is_null() || content_hash.is_null() || image_data.is_null() || image_len == 0 {
        return -1;
    }
    let Ok(hash) = CStr::from_ptr(content_hash).to_str() else {
        return -2;
    };
    let mime = if mime_type.is_null() {
        "image/png".to_string()
    } else {
        CStr::from_ptr(mime_type)
            .to_str()
            .unwrap_or("image/png")
            .to_string()
    };
    let bytes = std::slice::from_raw_parts(image_data, image_len).to_vec();
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::ClipboardSync(pb::ClipboardSync {
            content_hash: hash.to_string(),
            kind: pb::clipboard_sync::Kind::Image as i32,
            text: String::new(),
            blob_id: String::new(),
            mime_type: mime,
            image_data: bytes,
        }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_notification(
    rt: *mut OpenUURuntime,
    app_bundle_id: *const c_char,
    title: *const c_char,
    subtitle: *const c_char,
    body: *const c_char,
    timestamp_ms: u64,
) -> i32 {
    if rt.is_null() || app_bundle_id.is_null() {
        return -1;
    }
    let bundle = CStr::from_ptr(app_bundle_id)
        .to_str()
        .unwrap_or_default()
        .to_string();
    let title_str = if title.is_null() {
        String::new()
    } else {
        CStr::from_ptr(title).to_str().unwrap_or_default().to_string()
    };
    let subtitle_str = if subtitle.is_null() {
        String::new()
    } else {
        CStr::from_ptr(subtitle)
            .to_str()
            .unwrap_or_default()
            .to_string()
    };
    let body_str = if body.is_null() {
        String::new()
    } else {
        CStr::from_ptr(body).to_str().unwrap_or_default().to_string()
    };
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::Notification(pb::NotificationEvent {
            app_bundle_id: bundle,
            title: title_str,
            subtitle: subtitle_str,
            body: body_str,
            timestamp_ms,
        }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_badge_update(
    rt: *mut OpenUURuntime,
    app_bundle_id: *const c_char,
    badge_text: *const c_char,
) -> i32 {
    if rt.is_null() || app_bundle_id.is_null() {
        return -1;
    }
    let bundle = CStr::from_ptr(app_bundle_id)
        .to_str()
        .unwrap_or_default()
        .to_string();
    let badge = if badge_text.is_null() {
        String::new()
    } else {
        CStr::from_ptr(badge_text)
            .to_str()
            .unwrap_or_default()
            .to_string()
    };
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::BadgeUpdate(pb::BadgeUpdate {
            app_bundle_id: bundle,
            badge_text: badge,
        }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_file_blob(
    rt: *mut OpenUURuntime,
    window_id: u32,
    x: f32,
    y: f32,
    blob_id: *const c_char,
    filename: *const c_char,
    local_path: *const c_char,
) -> i32 {
    if rt.is_null() || blob_id.is_null() || filename.is_null() || local_path.is_null() {
        return -1;
    }
    let Ok(blob_str) = CStr::from_ptr(blob_id).to_str() else {
        return -2;
    };
    let Ok(name_str) = CStr::from_ptr(filename).to_str() else {
        return -3;
    };
    let Ok(path_str) = CStr::from_ptr(local_path).to_str() else {
        return -4;
    };
    let rt_ref = &*rt;
    let session = match rt_ref.active_session.current.lock().ok().and_then(|g| g.clone()) {
        Some(s) => s,
        None => return -5,
    };
    let blob = blob_str.to_string();
    let name = name_str.to_string();
    let path = std::path::PathBuf::from(path_str);
    rt_ref.tokio_rt.spawn(async move {
        if let Err(e) = session
            .send_file_blob(window_id, x, y, blob, name, path)
            .await
        {
            tracing::warn!("send_file_blob failed: {e}");
        }
    });
    0
}

#[no_mangle]
pub unsafe extern "C" fn openuu_cancel_file_blob(blob_id: *const c_char) -> i32 {
    if blob_id.is_null() {
        return -1;
    }
    let Ok(blob_str) = CStr::from_ptr(blob_id).to_str() else {
        return -2;
    };
    crate::transport::cancel_incoming_blob(blob_str);
    0
}

#[no_mangle]
pub unsafe extern "C" fn openuu_send_app_list_json(
    rt: *mut OpenUURuntime,
    apps_json: *const c_char,
) -> i32 {
    if rt.is_null() || apps_json.is_null() {
        return -1;
    }
    let Ok(json_str) = CStr::from_ptr(apps_json).to_str() else {
        return -2;
    };
    let Ok(items) = serde_json::from_str::<Vec<AppSummaryJson>>(json_str) else {
        return -3;
    };
    let apps = items
        .into_iter()
        .map(|a| pb::AppInfo {
            bundle_id: a.bundle_id,
            name: a.name,
            pid: a.pid,
            window_count: a.window_count,
            icon_png_b64: a.icon_png_b64,
            is_installed_only: a.is_installed_only,
            mru_rank: a.mru_rank,
            windows: a
                .windows
                .into_iter()
                .map(|w| pb::AppWindowBrief {
                    window_id: w.window_id,
                    title: w.title,
                    is_minimized: w.is_minimized,
                    is_fullscreen: w.is_fullscreen,
                    location_hint: w.location_hint,
                })
                .collect(),
            english_name: a.english_name,
            cannot_quit: a.cannot_quit,
            zoom_steps: a.zoom_steps,
            is_zoomable: a.is_zoomable,
        })
        .collect();
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::ListAppsResp(pb::ListAppsResponse { apps }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_start_remote_session(
    rt: *mut OpenUURuntime,
    bundle_id: *const c_char,
    window_id: u32,
) -> i32 {
    if rt.is_null() || bundle_id.is_null() {
        return -1;
    }
    let Ok(bid) = CStr::from_ptr(bundle_id).to_str() else {
        return -2;
    };
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::StartSession(pb::StartSessionRequest {
            bundle_id: bid.to_string(),
            window_id,
            max_fps: 60,
            codec: 2,
        }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_stop_remote_session(
    rt: *mut OpenUURuntime,
    window_id: u32,
) -> i32 {
    if rt.is_null() {
        return -1;
    }
    send_control_async(
        &*rt,
        pb::control_envelope::Payload::StopSession(pb::StopSessionRequest { window_id }),
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_get_core_version() -> *mut c_char {
    CString::new(crate::updater::CORE_VERSION)
        .map(|s| s.into_raw())
        .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub unsafe extern "C" fn openuu_check_update(
    rt: *mut OpenUURuntime,
    current_version: *const c_char,
    platform: *const c_char,
    arch: *const c_char,
    on_result: Option<OpenUUStatusCallback>,
    user_ctx: *mut c_void,
) -> i32 {
    openuu_check_update_channel(
        rt,
        current_version,
        platform,
        arch,
        std::ptr::null(),
        on_result,
        user_ctx,
    )
}

#[no_mangle]
pub unsafe extern "C" fn openuu_check_update_channel(
    rt: *mut OpenUURuntime,
    current_version: *const c_char,
    platform: *const c_char,
    arch: *const c_char,
    channel: *const c_char,
    on_result: Option<OpenUUStatusCallback>,
    user_ctx: *mut c_void,
) -> i32 {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        if rt.is_null() {
            return -1;
        }
        let rt_ref = &*rt;
        let cur_ver = if current_version.is_null() {
            String::new()
        } else {
            CStr::from_ptr(current_version)
                .to_string_lossy()
                .into_owned()
        };
        let plat = if platform.is_null() {
            std::env::consts::OS.to_string()
        } else {
            CStr::from_ptr(platform).to_string_lossy().into_owned()
        };
        let arch_str = if arch.is_null() {
            std::env::consts::ARCH.to_string()
        } else {
            CStr::from_ptr(arch).to_string_lossy().into_owned()
        };
        let chan = if channel.is_null() {
            crate::updater::UpdateChannel::Stable
        } else {
            crate::updater::UpdateChannel::from_str_lossy(&CStr::from_ptr(channel).to_string_lossy())
        };
        let id = rt_ref.snapshot_identity();
        let coord_url = id.wan_config.coord_url.clone();
        let allow_insecure = id.wan_config.allow_insecure_tls;
        let ctx = SendPtr::new(user_ctx);

        rt_ref.tokio_rt.spawn(async move {
            let res = crate::updater::check_latest_release_for_channel(
                &coord_url,
                allow_insecure,
                &cur_ver,
                &plat,
                &arch_str,
                chan,
            )
            .await;
            if let Ok(json) = serde_json::to_string(&res) {
                emit_status(on_result, ctx, &json);
            }
        });
        0
    }))
    .unwrap_or(-99)
}

#[no_mangle]
pub unsafe extern "C" fn openuu_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        drop(CString::from_raw(ptr));
    }
}

#[no_mangle]
pub unsafe extern "C" fn openuu_adb_pair_json(
    host: *const c_char,
    pairing_port: u16,
    pairing_code: *const c_char,
) -> *mut c_char {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let host_str = if host.is_null() {
            "127.0.0.1".to_string()
        } else {
            CStr::from_ptr(host).to_string_lossy().into_owned()
        };
        let code_str = if pairing_code.is_null() {
            String::new()
        } else {
            CStr::from_ptr(pairing_code).to_string_lossy().into_owned()
        };
        let res = match tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
        {
            Ok(rt) => rt.block_on(crate::local_adb::pair_wireless_adb(
                &host_str,
                pairing_port,
                &code_str,
            )),
            Err(e) => crate::local_adb::AdbPairResultJson {
                ok: false,
                guid: String::new(),
                error: format!("tokio runtime init failed: {e}"),
            },
        };
        let json = serde_json::to_string(&res).unwrap_or_else(|_| {
            r#"{"ok":false,"guid":"","error":"json serialize failed"}"#.to_string()
        });
        CString::new(json)
            .map(|s| s.into_raw())
            .unwrap_or(std::ptr::null_mut())
    }))
    .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub unsafe extern "C" fn openuu_adb_exec_shell_json(
    host: *const c_char,
    connect_port: u16,
    shell_cmd: *const c_char,
) -> *mut c_char {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let host_str = if host.is_null() {
            "127.0.0.1".to_string()
        } else {
            CStr::from_ptr(host).to_string_lossy().into_owned()
        };
        let cmd_str = if shell_cmd.is_null() {
            String::new()
        } else {
            CStr::from_ptr(shell_cmd).to_string_lossy().into_owned()
        };
        let res = match tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
        {
            Ok(rt) => rt.block_on(crate::local_adb::exec_wireless_adb_shell(
                &host_str,
                connect_port,
                &cmd_str,
            )),
            Err(e) => crate::local_adb::AdbShellResultJson {
                ok: false,
                output: String::new(),
                error: format!("tokio runtime init failed: {e}"),
            },
        };
        let json = serde_json::to_string(&res).unwrap_or_else(|_| {
            r#"{"ok":false,"output":"","error":"json serialize failed"}"#.to_string()
        });
        CString::new(json)
            .map(|s| s.into_raw())
            .unwrap_or(std::ptr::null_mut())
    }))
    .unwrap_or(std::ptr::null_mut())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::any::Any;
    use std::sync::{mpsc as std_mpsc, LazyLock};
    use std::time::Duration;

    #[test]
    fn cold_reconnect_only_shortens_a_recent_matching_relay_dial() {
        let peer = TrustedPeer {
            endpoint_id: "known".into(),
            last_relay_url: "https://relay.invalid".into(),
            last_connected_ms: 1000,
            device_id: String::new(),
            device_name: String::new(),
            device_code: String::new(),
            cert_fingerprint: String::new(),
            last_ticket: String::new(),
            allow_inbound: false,
        };
        assert!(recent_relay_peer(&peer, "known", 1050));
        assert!(!recent_relay_peer(&peer, "another", 1050));
        assert!(!recent_relay_peer(&peer, "known", 900));
        assert!(!recent_relay_peer(&peer, "known", 301_000));
    }

    #[test]
    fn relay_bootstrap_changes_only_the_mixed_dial_seed() {
        let key = iroh::SecretKey::from_bytes(&[13; 32]).public();
        let public = "113.88.70.225:39482".parse().unwrap();
        let direct = EndpointAddr::new(key).with_ip_addr(public);
        let relay = EndpointAddr::new(key)
            .with_relay_url("https://one.invalid/".parse().unwrap())
            .with_relay_url("https://two.invalid/".parse().unwrap());
        assert!(relay_bootstrap(&direct).is_none());
        assert!(relay_bootstrap(&relay).is_none());
        let mixed = relay.clone().with_ip_addr(public);
        assert_eq!(relay_bootstrap(&mixed), Some(relay));
        assert_eq!(mixed.ip_addrs().next(), Some(&public));
    }

    #[test]
    fn saved_route_lookup_requires_an_existing_retry_and_matching_passwordless_peer() {
        let mut identity = DeviceIdentity::ephemeral("retry-client").unwrap();
        let addr = EndpointAddr::new(iroh::SecretKey::from_bytes(&[11; 32]).public());
        let peer = TrustedPeer {
            endpoint_id: addr.id.to_string(),
            device_id: "saved-host".into(),
            device_code: "123456789".into(),
            device_name: String::new(),
            cert_fingerprint: String::new(),
            last_relay_url: String::new(),
            last_ticket: String::new(),
            last_connected_ms: 1000,
            allow_inbound: false,
        };
        identity.trusted_peers.insert(peer.device_id.clone(), peer);
        for target in ["123 456 789", "saved-host", &addr.id.to_string()] {
            assert!(saved_retry_peer(&identity, target, &addr, true, false).is_some());
            assert!(saved_retry_peer(&identity, target, &addr, true, true).is_none());
            assert!(saved_retry_peer(&identity, target, &addr, false, false).is_none());
        }
        let other = EndpointAddr::new(iroh::SecretKey::from_bytes(&[12; 32]).public());
        assert!(saved_retry_peer(&identity, "saved-host", &other, true, false).is_none());
        assert!(saved_retry_peer(&identity, "unknown", &addr, true, false).is_none());
    }

    #[test]
    fn refreshed_route_rejects_wrong_peer_and_unusable_or_unchanged_addresses() {
        let key = iroh::SecretKey::from_bytes(&[13; 32]).public();
        let old = "113.88.70.225:39482".parse().unwrap();
        let new = "113.88.70.225:49512".parse().unwrap();
        let original = EndpointAddr::new(key).with_ip_addr(old);
        let mut ticket = OpenUUTicket {
            v: 1,
            endpoint_id: key.to_string(),
            device_id: "host".into(),
            device_name: "renamed".into(),
            device_code: String::new(),
            relay_urls: vec!["invalid".into(), "file:///tmp/".into()],
            direct_addrs: vec![
                "198.18.0.9:39482".parse().unwrap(),
                "127.0.0.1:39482".parse().unwrap(),
                "113.88.70.225:0".parse().unwrap(),
            ],
            lan_quic_port: 0,
            cert_fingerprint: String::new(),
        };
        let refresh =
            |t: &OpenUUTicket| refreshed_retry_route(&t.encode().unwrap(), &original, "host", &[]);
        assert!(refresh(&ticket).is_none());
        ticket.direct_addrs.push(old);
        assert!(refresh(&ticket).is_none());
        *ticket.direct_addrs.last_mut().unwrap() = new;
        let (clean, route) = refresh(&ticket).unwrap();
        assert_eq!(clean.direct_addrs, vec![new]);
        assert!(clean.relay_urls.is_empty());
        assert_eq!(route, EndpointAddr::new(key).with_ip_addr(new));
        ticket.device_id = "other-host".into();
        assert!(refresh(&ticket).is_none());
        ticket.device_id = "host".into();
        ticket.endpoint_id = iroh::SecretKey::from_bytes(&[14; 32]).public().to_string();
        assert!(refresh(&ticket).is_none());
    }

    #[test]
    fn replaced_session_can_no_longer_dispatch_buffered_callbacks() {
        let old = Arc::new(1);
        let slot = Mutex::new(Some(old.clone()));
        let current = Arc::downgrade(&old);
        assert!(is_current_session(&slot, &current));
        let new = Arc::new(1);
        slot.lock().unwrap().replace(new.clone());
        assert!(!is_current_session(&slot, &current));
        assert!(is_current_session(&slot, &Arc::downgrade(&new)));
        slot.lock().unwrap().take();
        assert!(!is_current_session(&slot, &Arc::downgrade(&new)));
    }

    static FFI_ENV_LOCK: Mutex<()> = Mutex::new(());

    // The shared Tokio runtime outlives each test. Pass opaque IDs through FFI
    // so an in-flight callback can finish and a late one cannot touch a new test.
    type CallbackMap = HashMap<usize, Arc<dyn Any + Send + Sync>>;
    static CALLBACKS: LazyLock<Mutex<CallbackMap>> = LazyLock::new(Mutex::default);

    struct TestCallback(usize);

    impl TestCallback {
        fn new(value: impl Any + Send + Sync) -> Self {
            static NEXT: AtomicUsize = AtomicUsize::new(1);
            let id = NEXT.fetch_add(1, Ordering::Relaxed);
            CALLBACKS.lock().unwrap().insert(id, Arc::new(value));
            Self(id)
        }

        fn channel<T: Send + 'static>() -> (Self, std_mpsc::Receiver<T>) {
            let (tx, rx) = std_mpsc::channel();
            (Self::new(tx), rx)
        }

        fn as_ptr(&self) -> *mut c_void {
            self.0 as *mut c_void
        }

        fn get<T: Any + Send + Sync>(ctx: *mut c_void) -> Option<Arc<T>> {
            let value = CALLBACKS.lock().ok()?.get(&(ctx as usize))?.clone();
            value.downcast().ok()
        }
    }

    impl Drop for TestCallback {
        fn drop(&mut self) {
            CALLBACKS
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .remove(&self.0);
        }
    }

    #[test]
    fn relay_budget_is_a_flat_local_callback_and_zero_clears_it() {
        for (edge, fps, kbps) in [(1600, 28, 2700), (0, 0, 0)] {
            let event = ControlEventJson::RelayBudget(crate::transport::RelayBudget {
                max_long_edge: edge, max_fps: fps, max_bitrate_kbps: kbps,
            });
            assert_eq!(serde_json::to_value(event).unwrap(), serde_json::json!({
                "type": "relay_budget", "max_long_edge": edge,
                "max_fps": fps, "max_bitrate_kbps": kbps,
            }));
        }
    }

    extern "C" fn test_ctrl_cb(ctx: *mut c_void, json_ptr: *const c_char) {
        if let Some(tx) = TestCallback::get::<std_mpsc::Sender<String>>(ctx) {
            let s = unsafe { CStr::from_ptr(json_ptr) }
                .to_string_lossy()
                .into_owned();
            let _ = tx.send(s);
        }
    }

    extern "C" fn test_audio_cb(
        ctx: *mut c_void,
        codec: u8,
        _flags: u8,
        channels: u8,
        sample_rate: u32,
        timestamp_us: u64,
        data: *const u8,
        data_len: usize,
    ) {
        type Sample = (u8, u8, u32, u64, Vec<u8>);
        if let Some(tx) = TestCallback::get::<std_mpsc::Sender<Sample>>(ctx) {
            let bytes = unsafe { slice::from_raw_parts(data, data_len) }.to_vec();
            let _ = tx.send((codec, channels, sample_rate, timestamp_us, bytes));
        }
    }

    #[test]
    fn ffi_app_dirs_and_runtime_create_with_dir() {
        let _guard = FFI_ENV_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        struct ResetGuard;
        impl Drop for ResetGuard {
            fn drop(&mut self) {
                crate::identity::set_global_app_dirs(None, None);
            }
        }
        let _reset = ResetGuard;

        let unique = uuid::Uuid::new_v4().to_string();
        let base_tmp = std::env::temp_dir().join(format!("openuu-appdirs-test-{unique}"));
        let global_cfg_dir = base_tmp.join("global-cfg");
        let global_cache_dir = base_tmp.join("global-cache");
        let explicit_cfg_dir = base_tmp.join("explicit-cfg");

        unsafe {
            let cfg_c = CString::new(global_cfg_dir.to_string_lossy().as_ref()).unwrap();
            let cache_c = CString::new(global_cache_dir.to_string_lossy().as_ref()).unwrap();
            assert_eq!(openuu_set_app_dirs(cfg_c.as_ptr(), cache_c.as_ptr()), 0);

            // Global overrides take precedence over env/default dirs
            assert_eq!(DeviceIdentity::default_config_dir(), global_cfg_dir);
            assert_eq!(crate::identity::default_cache_dir(), global_cache_dir);

            let name_global = CString::new("Mobile-Global-Test").unwrap();
            let rt_global = openuu_runtime_create(name_global.as_ptr());
            assert!(!rt_global.is_null());
            assert!(
                global_cfg_dir.join("identity.json").exists(),
                "identity.json must be created inside global config_dir"
            );

            let json_ptr1 = openuu_get_identity_json(rt_global);
            assert!(!json_ptr1.is_null());
            let json_str1 = CStr::from_ptr(json_ptr1).to_str().unwrap().to_string();
            openuu_free_string(json_ptr1);
            let parsed1: serde_json::Value = serde_json::from_str(&json_str1).unwrap();
            assert_eq!(parsed1["device_name"], "Mobile-Global-Test");
            assert_eq!(parsed1["device_code"].as_str().unwrap().len(), 9);
            assert!(!parsed1["device_id"].as_str().unwrap().is_empty());
            assert!(!parsed1["endpoint_id"].as_str().unwrap().is_empty());

            // Explicit config_dir via openuu_runtime_create_with_dir
            let name_explicit = CString::new("Mobile-Explicit-Dir").unwrap();
            let exp_dir_c = CString::new(explicit_cfg_dir.to_string_lossy().as_ref()).unwrap();
            let rt_explicit =
                openuu_runtime_create_with_dir(name_explicit.as_ptr(), exp_dir_c.as_ptr());
            assert!(!rt_explicit.is_null());
            assert!(
                explicit_cfg_dir.join("identity.json").exists(),
                "identity.json must be created inside explicit config_dir"
            );

            let json_ptr2 = openuu_get_identity_json(rt_explicit);
            assert!(!json_ptr2.is_null());
            let json_str2 = CStr::from_ptr(json_ptr2).to_str().unwrap().to_string();
            openuu_free_string(json_ptr2);
            let parsed2: serde_json::Value = serde_json::from_str(&json_str2).unwrap();
            assert_eq!(parsed2["device_name"], "Mobile-Explicit-Dir");
            assert_eq!(parsed2["device_code"].as_str().unwrap().len(), 9);
            assert_ne!(parsed1["device_id"], parsed2["device_id"]);

            openuu_runtime_destroy(rt_explicit);
            openuu_runtime_destroy(rt_global);

            // Clearing overrides restores temp_dir fallback
            assert_eq!(openuu_set_app_dirs(std::ptr::null(), std::ptr::null()), 0);
            assert_eq!(crate::identity::default_cache_dir(), std::env::temp_dir());
        }

        let _ = std::fs::remove_dir_all(&base_tmp);
    }

    #[cfg(feature = "embedded-tsnet")]
    #[test]
    #[ignore = "requires scripts/test-tsnet.sh with local control and DERP"]
    fn embedded_tsnet_quic_ffi() {
        // Two processes exercise the exact start_host/connect_smart entry points
        // used by Swift. An ephemeral listen port skips public WAN registration.
        let root = crate::tsnet::state_dir().unwrap();
        let dir = CString::new(root.join("identity").to_str().unwrap()).unwrap();
        let (tx, rx) = TestCallback::channel::<String>();
        let wait_for = |prefix: &str| {
            let deadline = std::time::Instant::now() + Duration::from_secs(30);
            loop {
                let left = deadline.saturating_duration_since(std::time::Instant::now());
                let msg = rx.recv_timeout(left).expect("missing OpenUU callback");
                if msg.starts_with(prefix) {
                    break msg;
                }
                assert!(!msg.contains("tsnet unavailable") && !msg.contains("connect failed"), "{msg}");
            }
        };
        unsafe {
            let rt = openuu_runtime_create_with_dir(c"tsnet-test".as_ptr(), dir.as_ptr());
            assert!(!rt.is_null());
            if let Ok(address) = std::env::var("OPENUU_TEST_ADDRESS") {
                let address = CString::new(address).unwrap();
                assert_eq!(openuu_connect_smart(
                    rt, address.as_ptr(), 0, c"123456".as_ptr(), None, None,
                    Some(test_status_cb), tx.as_ptr(),
                ), 0);
                wait_for("connected to host:");
                assert_eq!(openuu_send_mouse_event(rt, 777, 123.5, 456.25, 1, 0, 1, 0), 0);
                wait_for("disconnected from host");
            } else {
                let mut pin = [0 as c_char; 16];
                pin[..6].copy_from_slice(&b"123456".map(|b| b as c_char));
                let port = openuu_start_host(
                    rt, 0, pin.as_mut_ptr(), pin.len(), Some(test_ctrl_cb),
                    None, Some(test_status_cb), tx.as_ptr(),
                );
                assert_ne!(port, 0);
                let ready = wait_for("OpenUU tsnet: ");
                let addr: SocketAddr = ready.trim_start_matches("OpenUU tsnet: ").parse().unwrap();
                assert!(crate::tsnet::tail_ip(addr.ip()));
                assert_eq!(addr.port(), port);
                let mut child = std::process::Command::new(std::env::current_exe().unwrap())
                    .args(["--ignored", "--nocapture", "embedded_tsnet_quic_ffi"])
                    .env("OPENUU_TEST_ADDRESS", addr.to_string())
                    .env("OPENUU_TSNET_DIR", root.with_file_name("ffi-peer"))
                    .spawn().unwrap();
                let msg = wait_for("{\"type\":\"mouse\"");
                assert!(msg.contains("\"window_id\":777"));
                openuu_stop_host(rt);
                assert!(child.wait().unwrap().success());
            }
            openuu_runtime_destroy(rt);
        }
    }

    #[cfg(any(target_os = "macos", windows))]
    #[test]
    #[ignore = "requires scripts/test-tailscale-plugin.sh"]
    fn plugin_tsnet_quic_ffi() {
        use crate::tailscale::openuu_set_tailscale_json;
        let root = std::env::var("OU_TEST_ROOT").unwrap();
        let client = std::env::var("OU_TEST_HOST").ok();
        let role = if client.is_some() { "client" } else { "host" };
        let dir = CString::new(format!("{root}/identity-{role}")).unwrap();
        let (tx, rx) = TestCallback::channel::<String>();
        let wait = |prefix: &str| {
            let deadline = std::time::Instant::now() + Duration::from_secs(18);
            loop {
                let msg = rx.recv_timeout(deadline.saturating_duration_since(std::time::Instant::now())).unwrap();
                if msg.starts_with(prefix) { return msg; }
                assert!(!msg.contains("connect failed"), "{msg}");
            }
        };
        unsafe {
            let rt = openuu_runtime_create_with_dir(c"Plugin".as_ptr(), dir.as_ptr());
            assert!(!rt.is_null());
            if let Some(addr) = client {
                let addr: SocketAddr = addr.parse().unwrap();
                // The coordinator supplies identity, never a usable public route.
                // Only the plugin's actual peer table contains the host IP.
                let code = std::env::var("OU_TEST_CODE").unwrap();
                let node = std::env::var("OU_TEST_NODE").unwrap();
                (*rt).identity.lock().unwrap().wan_config.coord_url = std::env::var("OU_TEST_COORD").unwrap();
                let mut cfg = serde_json::json!({
                    "only": true, "plugin":true, "socket":format!("{root}/client"),
                    "peers":[{"name":node,"ip":addr.ip().to_string()}]
                });
                let publish = |cfg: &serde_json::Value| {
                    let data = CString::new(cfg.to_string()).unwrap();
                    assert_eq!(openuu_set_tailscale_json(data.as_ptr()), 0);
                };
                publish(&cfg);
                let connect = |host: &CStr, pin: &CStr| {
                    // The actual port must come from the signed-in host ticket.
                    assert_eq!(openuu_connect_smart(rt, host.as_ptr(), 1, pin.as_ptr(),
                        Some(test_ctrl_cb), None, Some(test_status_cb), tx.as_ptr()), 0);
                };
                connect(c"127.0.0.1", c"123456");
                wait("connect failed: Tailscale peer unavailable");
                let formatted = CString::new(format_nine_digit_code(&code)).unwrap();
                connect(&formatted, c"wrong");
                wait(&format!("connect failed: {UNIFIED_AUTH_OR_CODE_ERR}"));
                connect(&formatted, c"123456");
                assert!(wait("connected to host:").ends_with("(Tailscale)"));
                // Drive provider snapshots on the same live QUIC session. Pending
                // and relay share a quality tier but must trigger distinct UI events.
                let expect_link = |transport: &str, mode: &str| {
                    loop {
                        let msg = wait(r#"{"type":"link_quality""#);
                        let event: serde_json::Value = serde_json::from_str(&msg).unwrap();
                        if event["link_transport"] == transport && event["link_mode"] == mode {
                            break;
                        }
                    }
                };
                expect_link("tailscale_pending", "wan_relay");
                cfg["peers"][0]["active"] = true.into();
                publish(&cfg);
                expect_link("tailscale", "wan_relay");
                cfg["peers"][0]["direct"] = true.into();
                publish(&cfg);
                expect_link("tailscale", "wan_direct");
                cfg["peers"][0]["direct"] = false.into();
                publish(&cfg);
                expect_link("tailscale", "wan_relay");
                let snap = CString::from_raw(openuu_get_identity_json(rt));
                let value: serde_json::Value = serde_json::from_slice(snap.as_bytes()).unwrap();
                assert_eq!(value["trusted_peers"][0]["device_code"], code);
                let mut id = (*rt).snapshot_identity();
                let mut net = crate::tailscale::current();
                // No coordinator, PIN or manual binding is needed to match a known peer.
                id.wan_config.coord_url.clear();
                let cached = (*rt).tokio_rt.block_on(net.resolve_code(&id, &code, "", 39481)).unwrap();
                assert_eq!(cached.addr, addr);
                assert!(cached.ticket.is_none());
                assert_eq!(value["active_tail_ip"], addr.ip().to_string());
                assert_eq!(value["active_peer_id"], value["trusted_peers"][0]["device_id"]);
                assert_eq!(openuu_send_mouse_event(rt, 777, 3.0, 4.0, 1, 0, 1, 0), 0);
                wait("disconnected from host");
            } else {
                (*rt).identity.lock().unwrap().wan_config.coord_url.clear();
                let mut pin = [0 as c_char; 16];
                pin[..6].copy_from_slice(&b"123456".map(|b| b as c_char));
                let port = openuu_start_host(rt, 0, pin.as_mut_ptr(), pin.len(),
                    Some(test_ctrl_cb), None, Some(test_status_cb), tx.as_ptr());
                assert_ne!(port, 0);
                let ip = (*rt).tokio_rt.block_on(async {
                    crate::tailscale::bind(&format!("{root}/host"),0,None).await.unwrap().local_addr().unwrap().ip()
                });
                // Activate the plugin AFTER hosting has already started.
                let cfg = serde_json::json!({"plugin":true,"socket":format!("{root}/host")});
                let cfg = CString::new(cfg.to_string()).unwrap();
                assert_eq!(openuu_set_tailscale_json(cfg.as_ptr()), 0);
                let id = (*rt).snapshot_identity();
                let ticket = OpenUUTicket {
                    v: 1, endpoint_id: id.endpoint_id_str(), device_id: id.device_id.clone(),
                    device_name: id.device_name.clone(), device_code: id.device_code.clone(),
                    cert_fingerprint: id.cert_fingerprint.clone(),
                    direct_addrs: vec!["192.0.2.1:1".parse().unwrap()],
                    relay_urls: vec!["https://invalid.invalid".into()], lan_quic_port: port,
                };
                let coord = std::env::var("OU_TEST_COORD").unwrap();
                assert!(coord.starts_with("http://127.0.0.1:"));
                let registered = (*rt).tokio_rt.block_on(coord_register_heartbeat(
                    &coord, false, &id, &ticket.encode().unwrap(), Some("123456"),
                )).unwrap();
                assert!(registered.ok);
                assert_eq!(registered.assigned_code, id.device_code);
                let mut child = std::process::Command::new(std::env::current_exe().unwrap())
                    .args(["--ignored", "--nocapture", "plugin_tsnet_quic_ffi"])
                    .env("OU_TEST_CODE", &id.device_code)
                    .env("OU_TEST_NODE", format!("ou-{}", &ticket.endpoint_id[..32]))
                    .env("OU_TEST_HOST", format!("{ip}:{port}"))
                    .spawn().unwrap();
                let msg = wait("{\"type\":\"mouse\"");
                assert!(msg.contains("\"window_id\":777"));
                openuu_stop_host(rt);
                assert!(child.wait().unwrap().success());
            }
            openuu_runtime_destroy(rt);
            assert_eq!(openuu_set_tailscale_json(c"{}".as_ptr()),0);
        }
    }

    #[test]
    fn ffi_mouse_event_loopback() {
        let _guard = FFI_ENV_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        unsafe {
            let tmp_cfg = std::env::temp_dir().join("openuu-ffi-test-cfg");
            std::env::set_var("OPENUU_CONFIG_DIR", &tmp_cfg);
            let host_name = CString::new("FFI-Host").unwrap();
            let client_name = CString::new("FFI-Client").unwrap();
            let host_rt = openuu_runtime_create(host_name.as_ptr());
            let client_rt = openuu_runtime_create(client_name.as_ptr());
            assert!(!host_rt.is_null() && !client_rt.is_null());

            let (tx, rx) = TestCallback::channel::<String>();

            let mut pin_buf = [0 as c_char; 16];
            let port = openuu_start_host(
                host_rt,
                0,
                pin_buf.as_mut_ptr(),
                pin_buf.len(),
                Some(test_ctrl_cb),
                None,
                None,
                tx.as_ptr(),
            );
            assert!(port > 0);
            let pin = CStr::from_ptr(pin_buf.as_ptr())
                .to_str()
                .unwrap()
                .to_string();

            let ip = CString::new("127.0.0.1").unwrap();
            let pin_c = CString::new(pin).unwrap();
            let rc = openuu_connect_client(
                client_rt,
                ip.as_ptr(),
                port,
                pin_c.as_ptr(),
                None,
                None,
                None,
                std::ptr::null_mut(),
            );
            assert_eq!(rc, 0);

            std::thread::sleep(Duration::from_millis(250));

            let send_rc = openuu_send_mouse_event(client_rt, 777, 123.5, 456.25, 1, 0, 1, 0);
            assert_eq!(send_rc, 0);

            // Drain initial `link_quality` event and find `mouse` event
            let mut found_mouse = false;
            for _ in 0..4 {
                if let Ok(received) = rx.recv_timeout(Duration::from_secs(2)) {
                    if received.contains("\"type\":\"mouse\"") {
                        assert!(received.contains("\"window_id\":777"), "got: {received}");
                        assert!(received.contains("\"event_type\":1"), "got: {received}");
                        found_mouse = true;
                        break;
                    }
                }
            }
            assert!(found_mouse, "host should receive mouse JSON");

            let (aud_tx, aud_rx) = TestCallback::channel::<(u8, u8, u32, u64, Vec<u8>)>();
            assert_eq!(
                openuu_set_audio_callback(client_rt, Some(test_audio_cb), aud_tx.as_ptr()),
                0
            );
            assert_eq!(openuu_send_audio_control(client_rt, true, true), 0);

            let mut found_audio_ctrl = false;
            for _ in 0..4 {
                if let Ok(received) = rx.recv_timeout(Duration::from_secs(2)) {
                    if received.contains("\"type\":\"audio_control\"") {
                        assert!(received.contains("\"audio_enabled\":true"), "got: {received}");
                        assert!(received.contains("\"mute_host\":true"), "got: {received}");
                        found_audio_ctrl = true;
                        break;
                    }
                }
            }
            assert!(found_audio_ctrl, "host should receive audio_control JSON");

            let sample_aac = [0x21u8, 0x10, 0x04, 0x60, 0xAA, 0x55];
            assert_eq!(
                openuu_send_audio_frame(
                    host_rt,
                    3,
                    0,
                    2,
                    48_000,
                    321_000,
                    sample_aac.as_ptr(),
                    sample_aac.len(),
                ),
                0
            );
            let (got_codec, got_ch, got_sr, got_ts, got_bytes) =
                aud_rx.recv_timeout(Duration::from_secs(2)).expect("client should receive audio frame");
            assert_eq!(got_codec, 3);
            assert_eq!(got_ch, 2);
            assert_eq!(got_sr, 48_000);
            assert_eq!(got_ts, 321_000);
            assert_eq!(got_bytes, sample_aac);

            openuu_disconnect(client_rt);
            openuu_stop_host(host_rt);
            openuu_runtime_destroy(client_rt);
            openuu_runtime_destroy(host_rt);
        }
    }

    #[test]
    fn ffi_concurrent_multi_host_control() {
        let _guard = FFI_ENV_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        unsafe {
            let tmp_a = std::env::temp_dir().join("openuu-multi-host-a");
            let tmp_b = std::env::temp_dir().join("openuu-multi-host-b");
            let tmp_c = std::env::temp_dir().join("openuu-multi-client");

            std::env::set_var("OPENUU_CONFIG_DIR", &tmp_a);
            let name_a = CString::new("Home-Mac").unwrap();
            let host_a = openuu_runtime_create(name_a.as_ptr());

            std::env::set_var("OPENUU_CONFIG_DIR", &tmp_b);
            let name_b = CString::new("Office-Mac").unwrap();
            let host_b = openuu_runtime_create(name_b.as_ptr());

            std::env::set_var("OPENUU_CONFIG_DIR", &tmp_c);
            let cname = CString::new("Controller-Mac").unwrap();
            let sess_a = openuu_runtime_create(cname.as_ptr());
            let sess_b = openuu_runtime_create(cname.as_ptr());

            let (tx_a, rx_a) = TestCallback::channel::<String>();
            let (tx_b, rx_b) = TestCallback::channel::<String>();

            let mut pin_a_buf = [0 as c_char; 16];
            let port_a = openuu_start_host(
                host_a,
                0,
                pin_a_buf.as_mut_ptr(),
                pin_a_buf.len(),
                Some(test_ctrl_cb),
                None,
                None,
                tx_a.as_ptr(),
            );
            let pin_a = CStr::from_ptr(pin_a_buf.as_ptr()).to_str().unwrap().to_string();

            let mut pin_b_buf = [0 as c_char; 16];
            let port_b = openuu_start_host(
                host_b,
                0,
                pin_b_buf.as_mut_ptr(),
                pin_b_buf.len(),
                Some(test_ctrl_cb),
                None,
                None,
                tx_b.as_ptr(),
            );
            let pin_b = CStr::from_ptr(pin_b_buf.as_ptr()).to_str().unwrap().to_string();

            // Simultaneously connect to BOTH Host A and Host B!
            let target_a = CString::new(format!("127.0.0.1:{port_a}")).unwrap();
            let target_b = CString::new(format!("127.0.0.1:{port_b}")).unwrap();
            let pin_a_c = CString::new(pin_a).unwrap();
            let pin_b_c = CString::new(pin_b).unwrap();

            assert_eq!(
                openuu_connect_smart(sess_a, target_a.as_ptr(), port_a, pin_a_c.as_ptr(), None, None, None, std::ptr::null_mut()),
                0
            );
            assert_eq!(
                openuu_connect_smart(sess_b, target_b.as_ptr(), port_b, pin_b_c.as_ptr(), None, None, None, std::ptr::null_mut()),
                0
            );

            std::thread::sleep(Duration::from_millis(300));

            // Send text input simultaneously to SAME window_id (101) on Host A vs Host B — zero crosstalk!
            let txt_a = CString::new("发给家里电脑").unwrap();
            let txt_b = CString::new("发给公司电脑").unwrap();
            assert_eq!(openuu_send_text_commit(sess_a, 101, txt_a.as_ptr()), 0);
            assert_eq!(openuu_send_text_commit(sess_b, 101, txt_b.as_ptr()), 0);

            let mut got_a = false;
            for _ in 0..4 {
                if let Ok(ev) = rx_a.recv_timeout(Duration::from_secs(2)) {
                    if ev.contains("发给家里电脑") {
                        got_a = true;
                        break;
                    }
                }
            }
            let mut got_b = false;
            for _ in 0..4 {
                if let Ok(ev) = rx_b.recv_timeout(Duration::from_secs(2)) {
                    if ev.contains("发给公司电脑") {
                        got_b = true;
                        break;
                    }
                }
            }
            assert!(got_a && got_b, "both hosts must receive their own independent events simultaneously");

            openuu_disconnect(sess_a);
            openuu_disconnect(sess_b);
            openuu_stop_host(host_a);
            openuu_stop_host(host_b);
            openuu_runtime_destroy(sess_a);
            openuu_runtime_destroy(sess_b);
            openuu_runtime_destroy(host_a);
            openuu_runtime_destroy(host_b);
        }
    }

    #[test]
    fn ffi_same_subnet_lan_fast_path_without_mdns() {
        let my_lan_v4s = crate::wan::local_private_ipv4s();
        let Some(&lan_v4) = my_lan_v4s.first() else {
            return;
        };

        let _guard = FFI_ENV_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        unsafe {
            let tmp_h = std::env::temp_dir().join("openuu-nomdns-host");
            let tmp_c = std::env::temp_dir().join("openuu-nomdns-client");
            let _ = std::fs::remove_dir_all(&tmp_h);
            let _ = std::fs::remove_dir_all(&tmp_c);

            let h_dir = CString::new(tmp_h.to_string_lossy().as_ref()).unwrap();
            let c_dir = CString::new(tmp_c.to_string_lossy().as_ref()).unwrap();
            let h_name = CString::new("Campus-Host").unwrap();
            let c_name = CString::new("Campus-Client").unwrap();

            let host_rt = openuu_runtime_create_with_dir(h_name.as_ptr(), h_dir.as_ptr());
            let client_rt = openuu_runtime_create_with_dir(c_name.as_ptr(), c_dir.as_ptr());
            assert!(!host_rt.is_null() && !client_rt.is_null());

            let (tx, rx) = TestCallback::channel::<String>();
            let mut pin_buf = [0 as c_char; 16];
            let host_port = openuu_start_host(
                host_rt,
                0,
                pin_buf.as_mut_ptr(),
                pin_buf.len(),
                Some(test_ctrl_cb),
                None,
                None,
                tx.as_ptr(),
            );
            assert!(host_port > 0);
            let pin = CStr::from_ptr(pin_buf.as_ptr()).to_str().unwrap().to_string();

            // Build a ticket with ZERO relays, unreachable dummy iroh port, and NO mDNS started on client —
            // ONLY Layer 1.5 (`ticket.lan_quic_port` + pinned `cert_fingerprint`) can succeed!
            let host_id = (&*host_rt).snapshot_identity();
            let ticket = OpenUUTicket {
                v: 1,
                endpoint_id: host_id.endpoint_id_str(),
                device_id: host_id.device_id.clone(),
                device_name: host_id.device_name.clone(),
                device_code: host_id.device_code.clone(),
                relay_urls: Vec::new(),
                direct_addrs: vec![SocketAddr::new(std::net::IpAddr::V4(lan_v4), 59999)],
                lan_quic_port: host_port,
                cert_fingerprint: host_id.cert_fingerprint.clone(),
            };
            let encoded = CString::new(ticket.encode().unwrap()).unwrap();
            let pin_c = CString::new(pin).unwrap();

            assert_eq!(
                openuu_connect_smart(
                    client_rt,
                    encoded.as_ptr(),
                    host_port,
                    pin_c.as_ptr(),
                    None,
                    None,
                    None,
                    std::ptr::null_mut(),
                ),
                0
            );

            std::thread::sleep(Duration::from_millis(250));
            let msg_c = CString::new("AP隔离无mDNS同网段秒连").unwrap();
            assert_eq!(openuu_send_text_commit(client_rt, 42, msg_c.as_ptr()), 0);

            let mut received_ok = false;
            for _ in 0..4 {
                if let Ok(ev) = rx.recv_timeout(Duration::from_secs(2)) {
                    if ev.contains("AP隔离无mDNS同网段秒连") {
                        received_ok = true;
                        break;
                    }
                }
            }
            assert!(
                received_ok,
                "Layer 1.5 same-subnet lan_quic_port fast-path must connect even without mDNS or Relays"
            );

            openuu_disconnect(client_rt);
            openuu_stop_host(host_rt);
            openuu_runtime_destroy(client_rt);
            openuu_runtime_destroy(host_rt);
            let _ = std::fs::remove_dir_all(&tmp_h);
            let _ = std::fs::remove_dir_all(&tmp_c);
        }
    }

    extern "C" fn test_status_cb(ctx: *mut c_void, status: *const c_char) {
        if let Some(tx) = TestCallback::get::<std_mpsc::Sender<String>>(ctx) {
            if let Ok(s) = unsafe { CStr::from_ptr(status) }.to_str() {
                let _ = tx.send(s.to_string());
            }
        }
    }

    #[test]
    fn ffi_connect_emits_step_progress_and_supports_cancel() {
        let _guard = FFI_ENV_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        unsafe {
            let tmp_h = std::env::temp_dir().join("openuu-step-host");
            let tmp_c = std::env::temp_dir().join("openuu-step-client");
            let _ = std::fs::remove_dir_all(&tmp_h);
            let _ = std::fs::remove_dir_all(&tmp_c);

            let h_dir = CString::new(tmp_h.to_string_lossy().as_ref()).unwrap();
            let c_dir = CString::new(tmp_c.to_string_lossy().as_ref()).unwrap();
            let h_name = CString::new("Step-Host").unwrap();
            let c_name = CString::new("Step-Client").unwrap();

            let host_rt = openuu_runtime_create_with_dir(h_name.as_ptr(), h_dir.as_ptr());
            let client_rt = openuu_runtime_create_with_dir(c_name.as_ptr(), c_dir.as_ptr());
            assert!(!host_rt.is_null() && !client_rt.is_null());

            let mut pin_buf = [0 as c_char; 16];
            let host_port = openuu_start_host(
                host_rt,
                0,
                pin_buf.as_mut_ptr(),
                pin_buf.len(),
                None,
                None,
                None,
                std::ptr::null_mut(),
            );
            assert!(host_port > 0);
            let pin = CStr::from_ptr(pin_buf.as_ptr()).to_str().unwrap().to_string();

            let (status_tx, status_rx) = TestCallback::channel::<String>();
            let ip_c = CString::new("127.0.0.1").unwrap();
            let pin_c = CString::new(pin).unwrap();
            assert_eq!(
                openuu_connect_client(
                    client_rt,
                    ip_c.as_ptr(),
                    host_port,
                    pin_c.as_ptr(),
                    None,
                    None,
                    Some(test_status_cb),
                    status_tx.as_ptr(),
                ),
                0
            );

            let mut steps = Vec::new();
            while let Ok(msg) = status_rx.recv_timeout(Duration::from_secs(2)) {
                let done = msg.starts_with("connected to host:");
                steps.push(msg);
                if done {
                    break;
                }
            }
            assert!(
                steps.iter().any(|s| s.contains("正在解析目标地址")),
                "expected DNS/address step, got {steps:?}"
            );
            assert!(
                steps.iter().any(|s| s.contains("发起 QUIC 加密握手")),
                "expected QUIC handshake step, got {steps:?}"
            );
            assert!(
                steps.last().map(|s| s.starts_with("connected to host:")).unwrap_or(false),
                "expected final connected status, got {steps:?}"
            );

            openuu_disconnect(client_rt);
            // Drain disconnect event if any
            while status_rx.recv_timeout(Duration::from_millis(80)).is_ok() {}

            // Verify in-flight cancel (`openuu_disconnect` aborts pending blackhole connect immediately)
            let blackhole = CString::new("192.0.2.1").unwrap(); // TEST-NET-1 unreachable
            assert_eq!(
                openuu_connect_client(
                    client_rt,
                    blackhole.as_ptr(),
                    39481,
                    pin_c.as_ptr(),
                    None,
                    None,
                    Some(test_status_cb),
                    status_tx.as_ptr(),
                ),
                0
            );
            std::thread::sleep(Duration::from_millis(30));
            openuu_disconnect(client_rt);
            // Drain any pre-cancel step message, then verify NO late `connect failed:` arrives after cancel
            while status_rx.recv_timeout(Duration::from_millis(30)).is_ok() {}
            assert!(
                status_rx.recv_timeout(Duration::from_millis(200)).is_err(),
                "cancelled connect attempt must not emit late callbacks"
            );

            openuu_stop_host(host_rt);
            openuu_runtime_destroy(client_rt);
            openuu_runtime_destroy(host_rt);
            let _ = std::fs::remove_dir_all(&tmp_h);
            let _ = std::fs::remove_dir_all(&tmp_c);
        }
    }

    #[test]
    fn ffi_null_icon_app_list_and_window_topology_roundtrip() {
        let _guard = FFI_ENV_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        unsafe {
            let tmp_h = std::env::temp_dir().join("openuu-null-icon-host");
            let tmp_c = std::env::temp_dir().join("openuu-null-icon-client");
            let h_dir = CString::new(tmp_h.to_string_lossy().as_ref()).unwrap();
            let c_dir = CString::new(tmp_c.to_string_lossy().as_ref()).unwrap();
            let h_name = CString::new("WinAdminHost").unwrap();
            let c_name = CString::new("MacClient").unwrap();

            let host_rt = openuu_runtime_create_with_dir(h_name.as_ptr(), h_dir.as_ptr());
            let client_rt = openuu_runtime_create_with_dir(c_name.as_ptr(), c_dir.as_ptr());
            assert!(!host_rt.is_null() && !client_rt.is_null());

            let (ctrl_tx, ctrl_rx) = TestCallback::channel::<String>();

            let mut pin_buf = [0 as c_char; 16];
            let port = openuu_start_host(
                host_rt,
                0,
                pin_buf.as_mut_ptr(),
                pin_buf.len(),
                None,
                None,
                None,
                std::ptr::null_mut(),
            );
            assert!(port > 0);
            let pin = CStr::from_ptr(pin_buf.as_ptr()).to_str().unwrap().to_string();

            let ip = CString::new("127.0.0.1").unwrap();
            let pin_c = CString::new(pin).unwrap();
            assert_eq!(
                openuu_connect_client(
                    client_rt,
                    ip.as_ptr(),
                    port,
                    pin_c.as_ptr(),
                    Some(test_ctrl_cb),
                    None,
                    None,
                    ctrl_tx.as_ptr(),
                ),
                0
            );
            std::thread::sleep(Duration::from_millis(250));

            // Simulate C# System.Text.Json output containing explicit `"icon_png_b64":null`
            let apps_json = CString::new(
                r#"[{"bundle_id":"win.app.taskmgr","name":"任务管理器","pid":4200,"window_count":1,"icon_png_b64":null}]"#,
            )
            .unwrap();
            assert_eq!(openuu_send_app_list_json(host_rt, apps_json.as_ptr()), 0);

            let topo_json = CString::new(
                r#"[{"window_id":2147483392,"parent_window_id":0,"kind":0,"rel_x":0.0,"rel_y":0.0,"width":1920.0,"height":1080.0,"title":"远程桌面 - PC","icon_png_b64":null}]"#,
            )
            .unwrap();
            assert_eq!(openuu_send_window_topology_json(host_rt, topo_json.as_ptr()), 0);

            let mut got_apps = false;
            let mut got_topo = false;
            for _ in 0..8 {
                if let Ok(ev) = ctrl_rx.recv_timeout(Duration::from_secs(2)) {
                    if ev.contains("\"type\":\"list_apps_resp\"") && ev.contains("win.app.taskmgr") {
                        got_apps = true;
                    }
                    if ev.contains("\"type\":\"window_topology\"") && ev.contains("2147483392") {
                        got_topo = true;
                    }
                    if got_apps && got_topo {
                        break;
                    }
                }
            }
            assert!(got_apps, "client must receive list_apps_resp even when icon_png_b64 is null");
            assert!(got_topo, "client must receive window_topology even when icon_png_b64 is null");

            openuu_disconnect(client_rt);
            openuu_stop_host(host_rt);
            openuu_runtime_destroy(client_rt);
            openuu_runtime_destroy(host_rt);
            let _ = std::fs::remove_dir_all(&tmp_h);
            let _ = std::fs::remove_dir_all(&tmp_c);
        }
    }

    async fn local_iroh_entry() -> SharedIrohEntry {
        crate::transport::init_crypto();
        let external = "203.0.113.1:50123".parse().unwrap();
        let endpoint = iroh::Endpoint::builder(iroh::endpoint::presets::Minimal)
            .clear_ip_transports()
            .bind_addr("127.0.0.1:0")
            .unwrap()
            .relay_mode(iroh::RelayMode::Disabled)
            .portmapper_config(iroh::endpoint::PortmapperConfig::Disabled)
            .external_addr(external)
            .bind()
            .await
            .unwrap();
        let port = endpoint.bound_sockets()[0].port();
        SharedIrohEntry {
            endpoint,
            stun: StunProbeOutcome {
                bound_v4_port: port,
                external_addrs: vec![external],
                symmetric_nat: false,
                servers_queried: 2,
                servers_responded: 2,
            },
            probe_started: Instant::now(),
            forwarding_hint: None,
            relay_key: RelayBindKey::from_wan(&WanConfig::default()),
            preferred_port: port,
            relay_reprobe: watch::channel(false).0,
        }
    }

    #[tokio::test]
    async fn ffi_shared_iroh_retries_relay_only_disconnect_on_next_idle_dial() {
        use crate::wan::LinkMode::{Lan, WanDirect, WanRelay};

        let shared = Arc::new(SharedIrohState::new());
        let mut entry = local_iroh_entry().await;
        entry.preferred_port = 0;
        let retired = entry.relay_reprobe.clone();
        let mut hb = retired.subscribe();
        assert!(RelayOnlySession::track(retired.clone(), WanDirect).is_none());
        for direct in [WanDirect, Lan] {
            let route = RelayOnlySession::track(retired.clone(), WanRelay).unwrap();
            route.observe(direct);
            route.observe(WanRelay);
            route.disconnected();
            assert!(!hb.has_changed().unwrap());
            assert!(entry.can_reuse_idle(&shared));
        }

        let client = SharedIrohClientLease::new(&shared, &entry.relay_reprobe);
        let route = RelayOnlySession::track(retired.clone(), WanRelay).unwrap();
        route.observe(WanRelay);
        route.disconnected();
        assert!(hb.has_changed().unwrap());
        assert!(*hb.borrow_and_update());
        assert!(
            entry.can_reuse_idle(&shared),
            "another client still holds the endpoint"
        );
        drop(client);
        let host = SharedIrohHostLease::new(Arc::clone(&shared));
        assert!(
            entry.can_reuse_idle(&shared),
            "a listening host keeps its socket"
        );
        drop(host);
        assert!(
            !entry.can_reuse_idle(&shared),
            "an idle client must measure a fresh mapping"
        );
        let mut identity = DeviceIdentity::ephemeral("idle-client").unwrap();
        identity.wan_config.relay_url = "https://127.0.0.1:1".into();
        entry.relay_key = RelayBindKey::from_wan(&identity.wan_config);
        let old = entry.endpoint.clone();
        *shared.entry.lock().unwrap() = Some(entry);
        let (successor, lease) =
            acquire_shared_iroh_for_client(&shared, &Arc::new(Mutex::new(identity)))
                .await
                .unwrap();
        assert!(old.is_closed());
        drop(lease);
        route.disconnected();
        assert!(
            hb.has_changed().unwrap(),
            "repeated exits must wake the heartbeat"
        );
        assert!(shared
            .entry
            .lock()
            .unwrap()
            .as_ref()
            .unwrap()
            .can_reuse_idle(&shared));
        successor.close().await;
    }

    #[test]
    fn ffi_direct_interface_permission_participates_in_endpoint_reuse() {
        let legacy: WanConfig = serde_json::from_str("{}").unwrap();
        assert!(!legacy.allow_direct_interface);
        assert!(host_refresh_allowed(&legacy, false));
        assert!(!host_refresh_allowed(&legacy, true));
        let mut enabled: WanConfig =
            serde_json::from_str(r#"{"allow_direct_interface":true}"#).unwrap();
        assert_ne!(
            RelayBindKey::from_wan(&legacy),
            RelayBindKey::from_wan(&enabled)
        );
        assert!(host_refresh_allowed(&enabled, true));
        enabled.relay_url = "https://127.0.0.1:1".into();
        assert!(!host_refresh_allowed(&enabled, true));
        assert!(!host_refresh_allowed(&enabled, false));
    }

    #[tokio::test]
    async fn ffi_shared_iroh_mapping_rotates_fixed_hint_without_inventing_measurements() {
        let shared = SharedIrohState::new();
        let entry = local_iroh_entry().await;
        let ep = entry.endpoint.clone();
        let old = entry.stun.external_addrs[0];
        let hint = SocketAddr::new("203.113.0.2".parse().unwrap(), entry.preferred_port);
        let id = DeviceIdentity::ephemeral("offline-host").unwrap();
        assert!(ep.addr().ip_addrs().any(|sa| *sa == old));
        assert!(!OpenUUTicket::from_endpoint(&ep, &id, 0)
            .direct_addrs
            .contains(&old));
        *shared.entry.lock().unwrap() = Some(entry);
        shared
            .refresh_external_ip(&ep, Some("203.0.113.1".parse().unwrap()), false)
            .await;
        assert_eq!(
            shared.cached_stun_outcome().unwrap().external_addrs,
            vec![old]
        );
        let mut watcher = ep.watch_addr();
        // A split route seen by the periodic probe must not evict the
        // original endpoint from the address set, even on repeated probes.
        let alternate = Some("203.113.0.2".parse().unwrap());
        for _ in 0..2 {
            shared.refresh_external_ip(&ep, alternate, false).await;
        }
        tokio::time::timeout(Duration::from_secs(2), async {
            while !watcher.get().ip_addrs().any(|a| *a == hint) {
                watcher.updated().await.unwrap();
            }
        })
        .await
        .unwrap();
        assert!(watcher.get().ip_addrs().any(|a| *a == old));
        let measured = shared.cached_stun_outcome().unwrap();
        assert_eq!(measured.external_addrs, vec![old]);
        assert_eq!(measured.nat_type_code(), "cone");

        shared.refresh_external_ip(&ep, alternate, true).await;
        assert_eq!(
            shared.cached_stun_outcome().unwrap().nat_type_code(),
            "unknown"
        );
        tokio::time::timeout(Duration::from_secs(2), async {
            loop {
                let current = watcher.get();
                if current.ip_addrs().any(|a| *a == hint) && !current.ip_addrs().any(|a| *a == old)
                {
                    break;
                }
                watcher.updated().await.unwrap();
            }
        })
        .await
        .unwrap();
        assert!(OpenUUTicket::from_endpoint(&ep, &id, 0)
            .direct_addrs
            .contains(&hint));
        ep.close().await;
    }

    #[tokio::test]
    async fn ffi_shared_iroh_mapping_never_advertises_a_random_port_as_forwarded() {
        let mut entry = local_iroh_entry().await;
        entry.preferred_port = 0;
        let old = entry.stun.external_addrs.clone();
        let ip = Some("203.113.0.2".parse().unwrap());
        assert_eq!(entry.update_public_ip(ip, false), (vec![], None));
        assert_eq!(entry.stun.external_addrs, old);
        assert_eq!(entry.update_public_ip(ip, true), (old, None));
        assert_eq!(entry.stun.nat_type_code(), "unknown");
        assert_eq!(entry.update_public_ip(ip, false), (vec![], None));
        entry.endpoint.close().await;
    }

    #[tokio::test]
    async fn ffi_shared_iroh_split_exit_replaces_only_the_hint_until_a_network_change() {
        let mut entry = local_iroh_entry().await;
        let measured = entry.stun.external_addrs.clone();
        let first = "203.113.0.2".parse().unwrap();
        let second = "203.113.0.3".parse().unwrap();
        let hint1 = SocketAddr::new(std::net::IpAddr::V4(first), entry.preferred_port);
        let hint2 = SocketAddr::new(std::net::IpAddr::V4(second), entry.preferred_port);
        assert_eq!(
            entry.update_public_ip(Some(first), false),
            (vec![], Some(hint1))
        );
        assert_eq!(entry.update_public_ip(None, false), (vec![], None));
        assert_eq!(
            entry.update_public_ip(Some(second), false),
            (vec![hint1], Some(hint2))
        );
        let original = Some("203.0.113.1".parse().unwrap());
        assert_eq!(entry.update_public_ip(original, false), (vec![hint2], None));
        assert_eq!(entry.stun.external_addrs, measured);
        assert_eq!(entry.update_public_ip(None, true), (measured, None));
        assert!(entry.stun.external_addrs.is_empty());
        entry.endpoint.close().await;
    }

    #[tokio::test]
    async fn ffi_shared_iroh_expires_only_idle_client_stun_candidates() {
        let shared = Arc::new(SharedIrohState::new());
        let mut entry = local_iroh_entry().await;
        entry.preferred_port = 0;
        let mapped = "203.113.0.2:50123".parse().unwrap();
        let mut watcher = entry.endpoint.watch_addr();
        entry.endpoint.add_external_addr(mapped).await;
        entry.stun.external_addrs.push(mapped);
        tokio::time::timeout(Duration::from_secs(2), async {
            while !watcher.get().ip_addrs().any(|a| *a == mapped) {
                watcher.updated().await.unwrap();
            }
        })
        .await
        .unwrap();
        assert!(entry.can_reuse_idle(&shared));
        entry.probe_started -= IDLE_CLIENT_STUN_MAX_AGE;
        assert!(!entry.can_reuse_idle(&shared));

        let client = SharedIrohClientLease::new(&shared, &entry.relay_reprobe);
        assert!(entry.can_reuse_idle(&shared));
        drop(client);
        let host = SharedIrohHostLease::new(Arc::clone(&shared));
        assert!(entry.can_reuse_idle(&shared));
        drop(host);
        assert!(!entry.can_reuse_idle(&shared));

        // The extra public address is now independently maintained by Iroh.
        entry.stun.external_addrs.retain(|a| *a != mapped);
        assert!(entry.can_reuse_idle(&shared));
        entry.endpoint.close().await;
    }

    #[tokio::test]
    async fn ffi_shared_iroh_mapping_reuses_active_endpoint_and_retries_failed_idle_probe() {
        let shared = Arc::new(SharedIrohState::new());
        let mut entry = local_iroh_entry().await;
        entry.probe_started -= STUN_REFRESH_INTERVAL;
        assert!(entry.can_reuse_idle(&shared));
        entry.stun.external_addrs.clear();
        assert!(!entry.can_reuse_idle(&shared));
        entry.probe_started = Instant::now();
        assert!(entry.can_reuse_idle(&shared));
        let ep = entry.endpoint.clone();
        let now = Instant::now();
        let before_bind = entry.probe_started - Duration::from_secs(1);
        let signal = entry.relay_reprobe.clone();
        shared.network_change.send_replace(Some(now));
        assert!(!entry.can_reuse_idle(&shared));
        *shared.entry.lock().unwrap() = Some(entry);
        refresh_or_reset_shared_iroh(&shared, Some(before_bind)).await;
        assert!(
            !ep.is_closed(),
            "a delayed old notification cannot close a fresh bind"
        );
        let lease = SharedIrohClientLease::new(&shared, &signal);
        refresh_or_reset_shared_iroh(&shared, Some(now)).await;
        assert!(!ep.is_closed());
        assert_eq!(
            shared.cached_stun_outcome().unwrap().nat_type_code(),
            "unknown"
        );
        drop(lease);
        refresh_or_reset_shared_iroh(&shared, Some(now)).await;
        assert!(ep.is_closed());
    }

    #[test]
    fn ffi_shared_iroh_endpoint_across_host_probe_and_client_runtimes() {
        let _guard = FFI_ENV_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let suffix = now_epoch_ms();
        let tmp_dir = std::env::temp_dir().join(format!("openuu-shared-iroh-{suffix}"));
        let _ = std::fs::remove_dir_all(&tmp_dir);

        unsafe {
            let dir_c = CString::new(tmp_dir.to_string_lossy().as_ref()).unwrap();
            let host_name = CString::new("Host-Bridge").unwrap();
            let probe_name = CString::new("Probe-Bridge").unwrap();
            let sess_name = CString::new("Session-Bridge").unwrap();

            let host_rt = openuu_runtime_create_with_dir(host_name.as_ptr(), dir_c.as_ptr());
            let probe_rt = openuu_runtime_create_with_dir(probe_name.as_ptr(), dir_c.as_ptr());
            let sess_rt = openuu_runtime_create_with_dir(sess_name.as_ptr(), dir_c.as_ptr());
            assert!(!host_rt.is_null() && !probe_rt.is_null() && !sess_rt.is_null());

            // All sibling runtimes for the same config_dir must share one SharedIrohState
            let host_shared = Arc::clone(&(*host_rt).shared_iroh);
            assert!(Arc::ptr_eq(&host_shared, &(*probe_rt).shared_iroh));
            assert!(Arc::ptr_eq(&host_shared, &(*sess_rt).shared_iroh));
            assert_eq!(host_shared.runtime_refs.load(Ordering::SeqCst), 3);

            // Configure offline custom relay so the test never hits external servers
            let wan_json_1 = CString::new(
                r#"{"coord_url":"","relay_url":"https://127.0.0.1:1","relay_auth_token":"tok1","enable_public_fallback":false,"allow_insecure_tls":false}"#,
            )
            .unwrap();
            assert_eq!(openuu_set_wan_config_json(host_rt, wan_json_1.as_ptr()), 0);
            assert!(!(*probe_rt).snapshot_identity().wan_config.allow_direct_interface);

            // Simulate Host holding its shared iroh endpoint
            let host_lease = SharedIrohHostLease::new(Arc::clone(&(*host_rt).shared_iroh));
            if let Ok(mut guard) = (*host_rt).host_iroh_lease.lock() {
                *guard = Some(host_lease);
            }
            let (host_ep, _, relay_signal) = (*host_rt)
                .tokio_rt
                .block_on(acquire_shared_iroh_for_host(
                    &(*host_rt).shared_iroh,
                    &(*host_rt).identity,
                    0,
                ))
                .expect("host shared iroh endpoint should bind");
            let host_sockets = host_ep.bound_sockets();
            assert!(!host_ep.is_closed());
            relay_signal.send_replace(true);

            // Sibling probeBridge operations (unchanged setWanConfig, discovery prewarm, online probe)
            // must NEVER replace or close the active host endpoint
            assert_eq!(openuu_set_wan_config_json(probe_rt, wan_json_1.as_ptr()), 0);
            assert_eq!(openuu_start_discovery(probe_rt), 0);
            let empty_queries = CString::new("[]").unwrap();
            assert_eq!(
                openuu_probe_devices_online(probe_rt, empty_queries.as_ptr(), None, std::ptr::null_mut()),
                0
            );
            std::thread::sleep(Duration::from_millis(80));
            assert!(!host_ep.is_closed(), "probe operations must not close host endpoint");

            // Even changing relay_url while host is active must not kill the live host endpoint
            let wan_json_2 = CString::new(
                r#"{"coord_url":"","relay_url":"https://127.0.0.1:2","relay_auth_token":"tok2","enable_public_fallback":false,"allow_insecure_tls":false,"allow_direct_interface":true}"#,
            )
            .unwrap();
            assert_eq!(openuu_set_wan_config_json(probe_rt, wan_json_2.as_ptr()), 0);
            let json = openuu_get_identity_json(host_rt);
            assert!(!json.is_null());
            let snapshot: serde_json::Value =
                serde_json::from_slice(CStr::from_ptr(json).to_bytes()).unwrap();
            openuu_free_string(json);
            assert_eq!(snapshot["wan_config"]["allow_direct_interface"], true);
            std::thread::sleep(Duration::from_millis(80));
            assert!(!host_ep.is_closed(), "setWanConfig while host is active must not close host endpoint");

            // Outbound client runtime must reuse the EXACT same underlying iroh::Endpoint
            let (client_ep, client_lease) = (*sess_rt)
                .tokio_rt
                .block_on(acquire_shared_iroh_for_client(
                    &(*sess_rt).shared_iroh,
                    &(*sess_rt).identity,
                ))
                .expect("client must reuse shared iroh endpoint");
            assert_eq!(
                client_ep.bound_sockets(),
                host_sockets,
                "client and host must share one underlying iroh::Endpoint to prevent relay eviction"
            );
            assert_eq!(host_shared.client_leases.load(Ordering::SeqCst), 1);
            let client_session = IrohSession::Client(client_lease);
            assert!(client_session
                .relay_reprobe_signal()
                .same_channel(&relay_signal));

            // A failed client dial refreshing after error must NOT close the shared endpoint while active
            (*sess_rt)
                .tokio_rt
                .block_on(refresh_or_reset_shared_iroh_after_error(&(*sess_rt).shared_iroh));
            assert!(!host_ep.is_closed());

            // Destroying sibling sess_rt while host_rt is alive must NOT close the shared endpoint
            openuu_runtime_destroy(sess_rt);
            std::thread::sleep(Duration::from_millis(80));
            assert!(!host_ep.is_closed());

            // Stopping host while client_lease is still held must keep the shared endpoint alive
            openuu_stop_host(host_rt);
            std::thread::sleep(Duration::from_millis(80));
            assert_eq!(host_shared.host_leases.load(Ordering::SeqCst), 0);
            assert!(
                !host_ep.is_closed(),
                "stopping host while an outbound client session holds a lease must not drop it"
            );

            // Once all leases drop and idle cleanup runs, the shared endpoint closes cleanly
            drop(client_session);
            (*host_rt)
                .tokio_rt
                .block_on(close_shared_iroh_if_idle(&(*host_rt).shared_iroh));
            assert!(host_ep.is_closed());

            openuu_runtime_destroy(probe_rt);
            openuu_runtime_destroy(host_rt);
            let _ = std::fs::remove_dir_all(&tmp_dir);
        }
    }

    #[test]
    fn ffi_shared_iroh_host_accepts_wan_after_sibling_probe_and_client_activity() {
        let _guard = FFI_ENV_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let suffix = now_epoch_ms();
        let tmp_h = std::env::temp_dir().join(format!("openuu-shared-e2e-host-{suffix}"));
        let tmp_c = std::env::temp_dir().join(format!("openuu-shared-e2e-phone-{suffix}"));
        let _ = std::fs::remove_dir_all(&tmp_h);
        let _ = std::fs::remove_dir_all(&tmp_c);

        // Pick a free non-zero UDP port so openuu_start_host initializes its WAN iroh accept loop
        let free_port = {
            let sock = std::net::UdpSocket::bind("0.0.0.0:0").unwrap();
            let p = sock.local_addr().unwrap().port();
            if p < u16::MAX - 2 { p } else { 41234 }
        };

        unsafe {
            let h_dir = CString::new(tmp_h.to_string_lossy().as_ref()).unwrap();
            let c_dir = CString::new(tmp_c.to_string_lossy().as_ref()).unwrap();
            let h_name = CString::new("Mac-Host").unwrap();
            let p_name = CString::new("Mac-Probe").unwrap();
            let c_name = CString::new("Phone-Client").unwrap();

            let host_rt = openuu_runtime_create_with_dir(h_name.as_ptr(), h_dir.as_ptr());
            let probe_rt = openuu_runtime_create_with_dir(p_name.as_ptr(), h_dir.as_ptr());
            let phone_rt = openuu_runtime_create_with_dir(c_name.as_ptr(), c_dir.as_ptr());
            assert!(!host_rt.is_null() && !probe_rt.is_null() && !phone_rt.is_null());

            let offline_wan = CString::new(
                r#"{"coord_url":"","relay_url":"https://127.0.0.1:1","relay_auth_token":"test","enable_public_fallback":false,"allow_insecure_tls":false}"#,
            )
            .unwrap();
            assert_eq!(openuu_set_wan_config_json(host_rt, offline_wan.as_ptr()), 0);
            assert_eq!(openuu_set_wan_config_json(phone_rt, offline_wan.as_ptr()), 0);

            let (ctrl_tx, ctrl_rx) = TestCallback::channel::<String>();
            let mut pin_buf = [0 as c_char; 16];
            let bound_port = openuu_start_host(
                host_rt,
                free_port,
                pin_buf.as_mut_ptr(),
                pin_buf.len(),
                Some(test_ctrl_cb),
                None,
                None,
                ctrl_tx.as_ptr(),
            );
            assert!(bound_port > 0);
            let pin = CStr::from_ptr(pin_buf.as_ptr()).to_str().unwrap().to_string();

            // Wait for Host's shared iroh endpoint to finish binding
            let mut host_ep = None;
            for _ in 0..80 {
                if let Some(ep) = (*host_rt).shared_iroh.current_live_endpoint() {
                    host_ep = Some(ep);
                    break;
                }
                std::thread::sleep(Duration::from_millis(50));
            }
            let host_ep = host_ep.expect("host shared iroh endpoint should come online");
            let host_sockets = host_ep.bound_sockets();

            // Hammer sibling probe_rt (mirroring macOS 120s timer + discovery + client borrow)
            assert_eq!(openuu_start_discovery(probe_rt), 0);
            assert_eq!(openuu_set_wan_config_json(probe_rt, offline_wan.as_ptr()), 0);
            let empty_queries = CString::new("[]").unwrap();
            assert_eq!(
                openuu_probe_devices_online(probe_rt, empty_queries.as_ptr(), None, std::ptr::null_mut()),
                0
            );
            let (borrowed_ep, borrowed_lease) = (*probe_rt)
                .tokio_rt
                .block_on(acquire_shared_iroh_for_client(
                    &(*probe_rt).shared_iroh,
                    &(*probe_rt).identity,
                ))
                .expect("sibling runtime should borrow host's shared endpoint");
            assert_eq!(borrowed_ep.bound_sockets(), host_sockets);

            // Build an iroh-only ticket (lan_quic_port = 0 so phone MUST connect via iroh!)
            let host_id = (&*host_rt).snapshot_identity();
            let direct_addrs: Vec<SocketAddr> = host_sockets
                .iter()
                .map(|sa| {
                    if sa.ip().is_unspecified() {
                        match sa {
                            SocketAddr::V4(v4) => {
                                SocketAddr::new(std::net::IpAddr::V4(std::net::Ipv4Addr::LOCALHOST), v4.port())
                            }
                            SocketAddr::V6(v6) => {
                                SocketAddr::new(std::net::IpAddr::V6(std::net::Ipv6Addr::LOCALHOST), v6.port())
                            }
                        }
                    } else {
                        *sa
                    }
                })
                .collect();
            let iroh_only_ticket = OpenUUTicket {
                v: 1,
                endpoint_id: host_id.endpoint_id_str(),
                device_id: host_id.device_id.clone(),
                device_name: host_id.device_name.clone(),
                device_code: host_id.device_code.clone(),
                relay_urls: Vec::new(),
                direct_addrs,
                lan_quic_port: 0,
                cert_fingerprint: host_id.cert_fingerprint.clone(),
            };
            let ticket_c = CString::new(iroh_only_ticket.encode().unwrap()).unwrap();
            let pin_c = CString::new(pin).unwrap();

            assert_eq!(
                openuu_connect_smart(
                    phone_rt,
                    ticket_c.as_ptr(),
                    0,
                    pin_c.as_ptr(),
                    None,
                    None,
                    None,
                    std::ptr::null_mut(),
                ),
                0
            );

            // Wait for iroh handshake & verify control roundtrip into Host's accept_iroh_session loop
            let msg_c = CString::new("shared-iroh-ok").unwrap();
            let mut sent_ok = false;
            for _ in 0..40 {
                if openuu_send_text_commit(phone_rt, 88, msg_c.as_ptr()) == 0 {
                    sent_ok = true;
                    break;
                }
                std::thread::sleep(Duration::from_millis(100));
            }
            assert!(sent_ok, "phone must connect to host over iroh while sibling probe/client are active");

            let mut received = false;
            for _ in 0..8 {
                if let Ok(ev) = ctrl_rx.recv_timeout(Duration::from_secs(2)) {
                    if ev.contains("shared-iroh-ok") {
                        received = true;
                        break;
                    }
                }
            }
            assert!(received, "host accept_iroh_session must receive message from remote phone");

            drop(borrowed_lease);
            let shared = Arc::clone(&(*phone_rt).shared_iroh);
            assert_eq!(shared.client_leases.load(Ordering::SeqCst), 1);
            openuu_disconnect(phone_rt);
            // A manual disconnect is synchronous even when control_rx has
            // not drained yet. A direct path must not trigger a retry.
            assert_eq!(shared.client_leases.load(Ordering::SeqCst), 0);
            assert!(!*shared
                .entry
                .lock()
                .unwrap()
                .as_ref()
                .unwrap()
                .relay_reprobe
                .borrow());
            openuu_stop_host(host_rt);
            openuu_runtime_destroy(phone_rt);
            openuu_runtime_destroy(probe_rt);
            openuu_runtime_destroy(host_rt);
            let _ = std::fs::remove_dir_all(&tmp_h);
            let _ = std::fs::remove_dir_all(&tmp_c);
        }
    }

    struct TestEventCtx {
        ctrl_tx: std_mpsc::Sender<String>,
        status_tx: std_mpsc::Sender<String>,
    }

    extern "C" fn test_ctx_ctrl_cb(ctx: *mut c_void, json_ptr: *const c_char) {
        if let Some(ev_ctx) = TestCallback::get::<TestEventCtx>(ctx) {
            let s = unsafe { CStr::from_ptr(json_ptr) }
                .to_string_lossy()
                .into_owned();
            let _ = ev_ctx.ctrl_tx.send(s);
        }
    }

    extern "C" fn test_ctx_status_cb(ctx: *mut c_void, msg_ptr: *const c_char) {
        if let Some(ev_ctx) = TestCallback::get::<TestEventCtx>(ctx) {
            let s = unsafe { CStr::from_ptr(msg_ptr) }
                .to_string_lossy()
                .into_owned();
            let _ = ev_ctx.status_tx.send(s);
        }
    }

    #[test]
    fn ffi_smart_connect_multipath_race_keeps_single_stable_session() {
        let _guard = FFI_ENV_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let suffix = uuid::Uuid::new_v4().to_string();
        let tmp_h = std::env::temp_dir().join(format!("openuu-race-host-{suffix}"));
        let tmp_c = std::env::temp_dir().join(format!("openuu-race-client-{suffix}"));
        let _ = std::fs::remove_dir_all(&tmp_h);
        let _ = std::fs::remove_dir_all(&tmp_c);

        let free_port = {
            let sock = std::net::UdpSocket::bind("0.0.0.0:0").unwrap();
            let p = sock.local_addr().unwrap().port();
            if p < u16::MAX - 2 { p } else { 42111 }
        };

        unsafe {
            let h_dir = CString::new(tmp_h.to_string_lossy().as_ref()).unwrap();
            let c_dir = CString::new(tmp_c.to_string_lossy().as_ref()).unwrap();
            let h_name = CString::new("Race-Host").unwrap();
            let c_name = CString::new("Race-Client").unwrap();

            let host_rt = openuu_runtime_create_with_dir(h_name.as_ptr(), h_dir.as_ptr());
            let client_rt = openuu_runtime_create_with_dir(c_name.as_ptr(), c_dir.as_ptr());
            assert!(!host_rt.is_null() && !client_rt.is_null());

            let offline_wan = CString::new(
                r#"{"coord_url":"","relay_url":"https://127.0.0.1:1","relay_auth_token":"test","enable_public_fallback":false,"allow_insecure_tls":false}"#,
            )
            .unwrap();
            assert_eq!(openuu_set_wan_config_json(host_rt, offline_wan.as_ptr()), 0);
            assert_eq!(openuu_set_wan_config_json(client_rt, offline_wan.as_ptr()), 0);

            let (h_ctrl_tx, h_ctrl_rx) = std_mpsc::channel::<String>();
            let (h_stat_tx, h_stat_rx) = std_mpsc::channel::<String>();
            let host_ctx = TestCallback::new(TestEventCtx {
                ctrl_tx: h_ctrl_tx,
                status_tx: h_stat_tx,
            });

            let (c_ctrl_tx, _c_ctrl_rx) = std_mpsc::channel::<String>();
            let (c_stat_tx, c_stat_rx) = std_mpsc::channel::<String>();
            let client_ctx = TestCallback::new(TestEventCtx {
                ctrl_tx: c_ctrl_tx,
                status_tx: c_stat_tx,
            });

            let mut pin_buf = [0 as c_char; 16];
            let bound_port = openuu_start_host(
                host_rt,
                free_port,
                pin_buf.as_mut_ptr(),
                pin_buf.len(),
                Some(test_ctx_ctrl_cb),
                None,
                Some(test_ctx_status_cb),
                host_ctx.as_ptr(),
            );
            assert!(bound_port > 0);
            let pin = CStr::from_ptr(pin_buf.as_ptr()).to_str().unwrap().to_string();

            // Wait for Host's Iroh endpoint to bind so BOTH LAN Quinn AND Iroh are reachable simultaneously
            let mut host_ep = None;
            for _ in 0..80 {
                if let Some(ep) = (&*host_rt).shared_iroh.current_live_endpoint() {
                    host_ep = Some(ep);
                    break;
                }
                std::thread::sleep(Duration::from_millis(50));
            }
            let host_ep = host_ep.expect("host iroh endpoint must bind");
            let host_id = (&*host_rt).snapshot_identity();

            // Build ticket with BOTH a same-subnet private LAN address (if present) AND Iroh direct sockets
            let mut direct_addrs: Vec<SocketAddr> = Vec::new();
            for priv_ip in local_private_ipv4s() {
                direct_addrs.push(SocketAddr::new(std::net::IpAddr::V4(priv_ip), bound_port));
            }
            for sa in host_ep.bound_sockets() {
                let mapped = if sa.ip().is_unspecified() {
                    match sa {
                        SocketAddr::V4(v4) => SocketAddr::new(
                            std::net::IpAddr::V4(std::net::Ipv4Addr::LOCALHOST),
                            v4.port(),
                        ),
                        SocketAddr::V6(v6) => SocketAddr::new(
                            std::net::IpAddr::V6(std::net::Ipv6Addr::LOCALHOST),
                            v6.port(),
                        ),
                    }
                } else {
                    sa
                };
                if !direct_addrs.contains(&mapped) {
                    direct_addrs.push(mapped);
                }
            }

            let race_ticket = OpenUUTicket {
                v: 1,
                endpoint_id: host_id.endpoint_id_str(),
                device_id: host_id.device_id.clone(),
                device_name: host_id.device_name.clone(),
                device_code: host_id.device_code.clone(),
                relay_urls: Vec::new(),
                direct_addrs,
                lan_quic_port: bound_port,
                cert_fingerprint: host_id.cert_fingerprint.clone(),
            };
            let ticket_c = CString::new(race_ticket.encode().unwrap()).unwrap();
            let pin_c = CString::new(pin).unwrap();

            assert_eq!(
                openuu_connect_smart(
                    client_rt,
                    ticket_c.as_ptr(),
                    bound_port,
                    pin_c.as_ptr(),
                    Some(test_ctx_ctrl_cb),
                    None,
                    Some(test_ctx_status_cb),
                    client_ctx.as_ptr(),
                ),
                0
            );

            // Wait for Client to report connected
            let mut client_statuses = Vec::new();
            let mut client_connected = false;
            let deadline = Instant::now() + Duration::from_secs(5);
            while Instant::now() < deadline {
                if let Ok(msg) = c_stat_rx.recv_timeout(Duration::from_millis(100)) {
                    if msg.starts_with("connected to host:") {
                        client_connected = true;
                        client_statuses.push(msg);
                        break;
                    }
                    client_statuses.push(msg);
                }
            }
            assert!(
                client_connected,
                "client must connect via smart race; statuses={client_statuses:?}"
            );

            // Wait past the 60ms-350ms window where Issue #4 used to mutually kill both sessions
            std::thread::sleep(Duration::from_millis(450));
            while let Ok(msg) = c_stat_rx.try_recv() {
                client_statuses.push(msg);
            }
            let mut host_statuses = Vec::new();
            while let Ok(msg) = h_stat_rx.try_recv() {
                host_statuses.push(msg);
            }

            let host_connect_count = host_statuses
                .iter()
                .filter(|m| m.starts_with("client connected:"))
                .count();
            assert_eq!(
                host_connect_count, 1,
                "host must accept exactly ONE session from smart race; host_statuses={host_statuses:?}"
            );
            assert!(
                !host_statuses
                    .iter()
                    .any(|m| m.contains("disconnected") || m.contains("accept error")),
                "host must not emit disconnect or spurious accept error during race; host_statuses={host_statuses:?}"
            );
            assert!(
                !client_statuses.iter().any(|m| m.contains("disconnected")),
                "client must stay connected without 23ms drop; client_statuses={client_statuses:?}"
            );

            // Confirm control traffic still works after settle window
            let payload_c = CString::new("issue4-stable-after-race").unwrap();
            assert_eq!(openuu_send_text_commit(client_rt, 42, payload_c.as_ptr()), 0);
            let mut got_payload = false;
            for _ in 0..8 {
                if let Ok(ev) = h_ctrl_rx.recv_timeout(Duration::from_millis(400)) {
                    if ev.contains("issue4-stable-after-race") {
                        got_payload = true;
                        break;
                    }
                }
            }
            assert!(got_payload, "winning session must carry control messages after race");

            openuu_disconnect(client_rt);
            openuu_stop_host(host_rt);
            openuu_runtime_destroy(client_rt);
            openuu_runtime_destroy(host_rt);
            let _ = std::fs::remove_dir_all(&tmp_h);
            let _ = std::fs::remove_dir_all(&tmp_c);
        }
    }

    #[test]
    fn ffi_replaced_host_session_does_not_emit_false_client_disconnected() {
        let _guard = FFI_ENV_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let suffix = uuid::Uuid::new_v4().to_string();
        let tmp_h = std::env::temp_dir().join(format!("openuu-replace-host-{suffix}"));
        let tmp_c1 = std::env::temp_dir().join(format!("openuu-replace-c1-{suffix}"));
        let tmp_c2 = std::env::temp_dir().join(format!("openuu-replace-c2-{suffix}"));
        let _ = std::fs::remove_dir_all(&tmp_h);
        let _ = std::fs::remove_dir_all(&tmp_c1);
        let _ = std::fs::remove_dir_all(&tmp_c2);

        unsafe {
            let h_dir = CString::new(tmp_h.to_string_lossy().as_ref()).unwrap();
            let c1_dir = CString::new(tmp_c1.to_string_lossy().as_ref()).unwrap();
            let c2_dir = CString::new(tmp_c2.to_string_lossy().as_ref()).unwrap();
            let h_name = CString::new("Replace-Host").unwrap();
            let c1_name = CString::new("Client-One").unwrap();
            let c2_name = CString::new("Client-Two").unwrap();

            let host_rt = openuu_runtime_create_with_dir(h_name.as_ptr(), h_dir.as_ptr());
            let c1_rt = openuu_runtime_create_with_dir(c1_name.as_ptr(), c1_dir.as_ptr());
            let c2_rt = openuu_runtime_create_with_dir(c2_name.as_ptr(), c2_dir.as_ptr());

            let (h_ctrl_tx, h_ctrl_rx) = std_mpsc::channel::<String>();
            let (h_stat_tx, h_stat_rx) = std_mpsc::channel::<String>();
            let host_ctx = TestCallback::new(TestEventCtx {
                ctrl_tx: h_ctrl_tx,
                status_tx: h_stat_tx,
            });

            let mut pin_buf = [0 as c_char; 16];
            let port = openuu_start_host(
                host_rt,
                0,
                pin_buf.as_mut_ptr(),
                pin_buf.len(),
                Some(test_ctx_ctrl_cb),
                None,
                Some(test_ctx_status_cb),
                host_ctx.as_ptr(),
            );
            assert!(port > 0);
            let host_ip = CString::new("127.0.0.1").unwrap();
            let pin_c = CString::new(CStr::from_ptr(pin_buf.as_ptr()).to_str().unwrap()).unwrap();

            // 1. Connect Client-One
            assert_eq!(
                openuu_connect_client(c1_rt, host_ip.as_ptr(), port, pin_c.as_ptr(), None, None, None, std::ptr::null_mut()),
                0
            );
            let mut host_statuses = Vec::new();
            let deadline = Instant::now() + Duration::from_secs(3);
            while Instant::now() < deadline {
                if let Ok(m) = h_stat_rx.recv_timeout(Duration::from_millis(100)) {
                    let done = m.contains("client connected: Client-One");
                    host_statuses.push(m);
                    if done {
                        break;
                    }
                }
            }
            assert!(
                host_statuses.iter().any(|m| m.contains("client connected: Client-One")),
                "Client-One must connect; got {host_statuses:?}"
            );

            // 2. Connect Client-Two, superseding Client-One in Host's active_session
            assert_eq!(
                openuu_connect_client(c2_rt, host_ip.as_ptr(), port, pin_c.as_ptr(), None, None, None, std::ptr::null_mut()),
                0
            );
            let deadline = Instant::now() + Duration::from_secs(3);
            while Instant::now() < deadline {
                if let Ok(m) = h_stat_rx.recv_timeout(Duration::from_millis(100)) {
                    let done = m.contains("client connected: Client-Two");
                    host_statuses.push(m);
                    if done {
                        break;
                    }
                }
            }
            assert!(
                host_statuses.iter().any(|m| m.contains("client connected: Client-Two")),
                "Client-Two must connect; got {host_statuses:?}"
            );

            // Wait for Client-One's superseded reader task to finish exiting
            std::thread::sleep(Duration::from_millis(300));
            while let Ok(m) = h_stat_rx.try_recv() {
                host_statuses.push(m);
            }
            assert!(
                !host_statuses.iter().any(|m| m.contains("client disconnected")),
                "replacing Client-One with Client-Two must NOT emit false 'client disconnected'; got {host_statuses:?}"
            );

            // Verify Client-Two is live and active on Host
            let msg_c = CString::new("from-client-two").unwrap();
            assert_eq!(openuu_send_text_commit(c2_rt, 9, msg_c.as_ptr()), 0);
            let mut got_c2 = false;
            for _ in 0..8 {
                if let Ok(ev) = h_ctrl_rx.recv_timeout(Duration::from_millis(300)) {
                    if ev.contains("from-client-two") {
                        got_c2 = true;
                        break;
                    }
                }
            }
            assert!(got_c2, "Client-Two session must remain active on Host");

            // 3. Now genuinely disconnect Client-Two -> Host MUST emit 'client disconnected'
            openuu_disconnect(c2_rt);
            let mut saw_real_disconnect = false;
            let deadline = Instant::now() + Duration::from_secs(3);
            while Instant::now() < deadline {
                if let Ok(m) = h_stat_rx.recv_timeout(Duration::from_millis(100)) {
                    if m.contains("client disconnected") {
                        saw_real_disconnect = true;
                        break;
                    }
                }
            }
            assert!(
                saw_real_disconnect,
                "genuinely disconnecting active Client-Two must still emit 'client disconnected'"
            );

            openuu_disconnect(c1_rt);
            openuu_stop_host(host_rt);
            openuu_runtime_destroy(c1_rt);
            openuu_runtime_destroy(c2_rt);
            openuu_runtime_destroy(host_rt);
            let _ = std::fs::remove_dir_all(&tmp_h);
            let _ = std::fs::remove_dir_all(&tmp_c1);
            let _ = std::fs::remove_dir_all(&tmp_c2);
        }
    }

    #[test]
    fn ffi_stalled_pre_hello_peer_does_not_block_host_accept_loop() {
        let _guard = FFI_ENV_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let suffix = uuid::Uuid::new_v4().to_string();
        let tmp_h = std::env::temp_dir().join(format!("openuu-stall-host-{suffix}"));
        let tmp_c = std::env::temp_dir().join(format!("openuu-stall-client-{suffix}"));
        let _ = std::fs::remove_dir_all(&tmp_h);
        let _ = std::fs::remove_dir_all(&tmp_c);

        let free_port = {
            let sock = std::net::UdpSocket::bind("0.0.0.0:0").unwrap();
            let p = sock.local_addr().unwrap().port();
            if p < u16::MAX - 2 { p } else { 42222 }
        };

        unsafe {
            let h_dir = CString::new(tmp_h.to_string_lossy().as_ref()).unwrap();
            let c_dir = CString::new(tmp_c.to_string_lossy().as_ref()).unwrap();
            let h_name = CString::new("Stall-Host").unwrap();
            let c_name = CString::new("Good-Client").unwrap();

            let host_rt = openuu_runtime_create_with_dir(h_name.as_ptr(), h_dir.as_ptr());
            let client_rt = openuu_runtime_create_with_dir(c_name.as_ptr(), c_dir.as_ptr());

            let offline_wan = CString::new(
                r#"{"coord_url":"","relay_url":"https://127.0.0.1:1","relay_auth_token":"test","enable_public_fallback":false,"allow_insecure_tls":false}"#,
            )
            .unwrap();
            assert_eq!(openuu_set_wan_config_json(host_rt, offline_wan.as_ptr()), 0);
            assert_eq!(openuu_set_wan_config_json(client_rt, offline_wan.as_ptr()), 0);

            let (h_ctrl_tx, h_ctrl_rx) = TestCallback::channel::<String>();
            let mut pin_buf = [0 as c_char; 16];
            let port = openuu_start_host(
                host_rt,
                free_port,
                pin_buf.as_mut_ptr(),
                pin_buf.len(),
                Some(test_ctrl_cb),
                None,
                None,
                h_ctrl_tx.as_ptr(),
            );
            assert!(port > 0);
            let pin = CStr::from_ptr(pin_buf.as_ptr()).to_str().unwrap().to_string();

            // 1. LAN Quinn: Hold open a Phase 1 QUIC transport that NEVER sends `Hello`
            let host_sa: SocketAddr = format!("127.0.0.1:{port}").parse().unwrap();
            let _stalled_lan = (&*client_rt)
                .tokio_rt
                .block_on(dial_host_pinned(host_sa, None))
                .expect("stalled LAN peer Phase 1 dial must succeed");

            std::thread::sleep(Duration::from_millis(80));

            let host_ip = CString::new("127.0.0.1").unwrap();
            let pin_c = CString::new(pin.clone()).unwrap();
            assert_eq!(
                openuu_connect_client(
                    client_rt,
                    host_ip.as_ptr(),
                    port,
                    pin_c.as_ptr(),
                    None,
                    None,
                    None,
                    std::ptr::null_mut(),
                ),
                0
            );

            let msg_c = CString::new("unblocked-lan-peer").unwrap();
            let mut sent = false;
            for _ in 0..25 {
                if openuu_send_text_commit(client_rt, 55, msg_c.as_ptr()) == 0 {
                    sent = true;
                    break;
                }
                std::thread::sleep(Duration::from_millis(50));
            }
            assert!(
                sent,
                "LAN client must connect quickly even while a half-open LAN peer stalls before Hello"
            );

            let mut received = false;
            for _ in 0..8 {
                if let Ok(ev) = h_ctrl_rx.recv_timeout(Duration::from_millis(300)) {
                    if ev.contains("unblocked-lan-peer") {
                        received = true;
                        break;
                    }
                }
            }
            assert!(received, "host must receive LAN control message from real client");
            openuu_disconnect(client_rt);

            // 2. WAN Iroh: Hold open a Phase 1 Iroh transport that NEVER sends `Hello`
            let mut host_ep = None;
            for _ in 0..80 {
                if let Some(ep) = (&*host_rt).shared_iroh.current_live_endpoint() {
                    host_ep = Some(ep);
                    break;
                }
                std::thread::sleep(Duration::from_millis(50));
            }
            let host_ep = host_ep.expect("host iroh endpoint must bind");
            let host_id = (&*host_rt).snapshot_identity();
            let iroh_direct_addrs: Vec<SocketAddr> = host_ep
                .bound_sockets()
                .into_iter()
                .map(|sa| {
                    if sa.ip().is_unspecified() {
                        match sa {
                            SocketAddr::V4(v4) => SocketAddr::new(
                                std::net::IpAddr::V4(std::net::Ipv4Addr::LOCALHOST),
                                v4.port(),
                            ),
                            SocketAddr::V6(v6) => SocketAddr::new(
                                std::net::IpAddr::V6(std::net::Ipv6Addr::LOCALHOST),
                                v6.port(),
                            ),
                        }
                    } else {
                        sa
                    }
                })
                .collect();
            let iroh_ticket = OpenUUTicket {
                v: 1,
                endpoint_id: host_id.endpoint_id_str(),
                device_id: host_id.device_id.clone(),
                device_name: host_id.device_name.clone(),
                device_code: host_id.device_code.clone(),
                relay_urls: Vec::new(),
                direct_addrs: iroh_direct_addrs,
                lan_quic_port: 0,
                cert_fingerprint: host_id.cert_fingerprint.clone(),
            };
            let iroh_ep_addr = iroh_ticket.to_endpoint_addr(&[]).unwrap();

            let (_stalled_iroh, _stalled_lease) = (&*client_rt)
                .tokio_rt
                .block_on(async {
                    let (ep, lease) = acquire_shared_iroh_for_client(
                        &(&*client_rt).shared_iroh,
                        &(&*client_rt).identity,
                    )
                    .await
                    .unwrap();
                    let pending = dial_iroh_with_progress(&ep, iroh_ep_addr, |_| {})
                        .await
                        .expect("stalled Iroh Phase 1 dial must succeed");
                    (pending, lease)
                });

            std::thread::sleep(Duration::from_millis(80));

            let ticket_c = CString::new(iroh_ticket.encode().unwrap()).unwrap();
            assert_eq!(
                openuu_connect_smart(
                    client_rt,
                    ticket_c.as_ptr(),
                    0,
                    pin_c.as_ptr(),
                    None,
                    None,
                    None,
                    std::ptr::null_mut(),
                ),
                0
            );

            let wan_msg_c = CString::new("unblocked-wan-peer").unwrap();
            let mut wan_sent = false;
            for _ in 0..40 {
                if openuu_send_text_commit(client_rt, 56, wan_msg_c.as_ptr()) == 0 {
                    wan_sent = true;
                    break;
                }
                std::thread::sleep(Duration::from_millis(50));
            }
            assert!(
                wan_sent,
                "WAN Iroh client must connect quickly even while a half-open Iroh peer stalls before Hello"
            );

            let mut wan_received = false;
            for _ in 0..8 {
                if let Ok(ev) = h_ctrl_rx.recv_timeout(Duration::from_millis(300)) {
                    if ev.contains("unblocked-wan-peer") {
                        wan_received = true;
                        break;
                    }
                }
            }
            assert!(wan_received, "host must receive WAN control message from real client");

            drop(_stalled_iroh);
            drop(_stalled_lease);
            drop(_stalled_lan);
            openuu_disconnect(client_rt);
            openuu_stop_host(host_rt);
            openuu_runtime_destroy(client_rt);
            openuu_runtime_destroy(host_rt);
            let _ = std::fs::remove_dir_all(&tmp_h);
            let _ = std::fs::remove_dir_all(&tmp_c);
        }
    }

    #[test]
    fn ffi_stream_quality_hevc_unsupported_roundtrip() {
        let _guard = FFI_ENV_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let suffix = uuid::Uuid::new_v4().to_string();
        let tmp_h = std::env::temp_dir().join(format!("openuu-hevc-host-{suffix}"));
        let tmp_c = std::env::temp_dir().join(format!("openuu-hevc-client-{suffix}"));
        let _ = std::fs::remove_dir_all(&tmp_h);
        let _ = std::fs::remove_dir_all(&tmp_c);

        unsafe {
            let h_dir = CString::new(tmp_h.to_string_lossy().as_ref()).unwrap();
            let c_dir = CString::new(tmp_c.to_string_lossy().as_ref()).unwrap();
            let h_name = CString::new("HEVC-Host").unwrap();
            let c_name = CString::new("Win10-Client").unwrap();

            let host_rt = openuu_runtime_create_with_dir(h_name.as_ptr(), h_dir.as_ptr());
            let client_rt = openuu_runtime_create_with_dir(c_name.as_ptr(), c_dir.as_ptr());
            let (h_ctrl_tx, h_ctrl_rx) = TestCallback::channel::<String>();
            let mut pin_buf = [0 as c_char; 16];
            let port = openuu_start_host(
                host_rt,
                0,
                pin_buf.as_mut_ptr(),
                pin_buf.len(),
                Some(test_ctrl_cb),
                None,
                None,
                h_ctrl_tx.as_ptr(),
            );
            assert!(port > 0);

            let host_ip = CString::new("127.0.0.1").unwrap();
            let pin_c = CString::new(CStr::from_ptr(pin_buf.as_ptr()).to_str().unwrap()).unwrap();
            assert_eq!(
                openuu_connect_client(
                    client_rt,
                    host_ip.as_ptr(),
                    port,
                    pin_c.as_ptr(),
                    None,
                    None,
                    None,
                    std::ptr::null_mut(),
                ),
                0
            );

            // Send StreamQuality with hevc_unsupported=true (even if prefer_hevc=true was passed,
            // core sanitizes prefer_hevc to false so older hosts also stop preferring HEVC).
            let mut sent = false;
            for _ in 0..30 {
                if openuu_send_stream_quality(client_rt, 3, 1280, 30, 1500, true, true) == 0 {
                    sent = true;
                    break;
                }
                std::thread::sleep(Duration::from_millis(40));
            }
            assert!(sent, "client must send stream_quality once connected");

            let mut received_val: Option<serde_json::Value> = None;
            for _ in 0..10 {
                if let Ok(raw) = h_ctrl_rx.recv_timeout(Duration::from_millis(400)) {
                    if let Ok(v) = serde_json::from_str::<serde_json::Value>(&raw) {
                        if v.get("type").and_then(|t| t.as_str()) == Some("stream_quality") {
                            received_val = Some(v);
                            break;
                        }
                    }
                }
            }
            let v = received_val.expect("host must receive stream_quality control event");
            assert_eq!(v["quality_mode"], 3);
            assert_eq!(v["prefer_hevc"], false);
            assert_eq!(v["hevc_unsupported"], true);

            openuu_disconnect(client_rt);
            openuu_stop_host(host_rt);
            openuu_runtime_destroy(client_rt);
            openuu_runtime_destroy(host_rt);
            let _ = std::fs::remove_dir_all(&tmp_h);
            let _ = std::fs::remove_dir_all(&tmp_c);
        }
    }

    #[test]
    fn ffi_ticket_does_not_override_an_inconclusive_stun_measurement() {
        let ticket: OpenUUTicket = serde_json::from_value(serde_json::json!({
            "v": 1, "endpoint_id": "test", "direct_addrs": ["113.108.12.34:39482"]
        }))
        .unwrap();
        let mut report = LinkDiagReport {
            probe_supported: true,
            remote_nat_type: "unknown".to_string(),
            ..Default::default()
        };
        enrich_diag_report(&mut report, None, Some(&ticket));
        assert_eq!(report.remote_nat_type, "unknown");
        assert!(report.remote_has_public_ipv4);
        report.probe_supported = false;
        enrich_diag_report(&mut report, None, Some(&ticket));
        assert_eq!(report.remote_nat_type, "cone");
    }

    #[test]
    fn ffi_link_diagnostics_live_and_non_evicting_standalone() {
        unsafe {
            let suffix = now_epoch_ms();
            let tmp_h = std::env::temp_dir().join(format!("openuu_diag_h_{suffix}"));
            let tmp_c1 = std::env::temp_dir().join(format!("openuu_diag_c1_{suffix}"));
            let tmp_c2 = std::env::temp_dir().join(format!("openuu_diag_c2_{suffix}"));
            let _ = std::fs::create_dir_all(&tmp_h);
            let _ = std::fs::create_dir_all(&tmp_c1);
            let _ = std::fs::create_dir_all(&tmp_c2);

            let h_dir = CString::new(tmp_h.to_string_lossy().as_bytes()).unwrap();
            let c1_dir = CString::new(tmp_c1.to_string_lossy().as_bytes()).unwrap();
            let c2_dir = CString::new(tmp_c2.to_string_lossy().as_bytes()).unwrap();
            let h_name = CString::new("DiagHost").unwrap();
            let c1_name = CString::new("ActiveController").unwrap();
            let c2_name = CString::new("StandaloneProber").unwrap();

            let host_rt = openuu_runtime_create_with_dir(h_name.as_ptr(), h_dir.as_ptr());
            let client1_rt = openuu_runtime_create_with_dir(c1_name.as_ptr(), c1_dir.as_ptr());
            let client2_rt = openuu_runtime_create_with_dir(c2_name.as_ptr(), c2_dir.as_ptr());

            let (c1_status_tx, c1_status_rx) = TestCallback::channel::<String>();

            let mut pin_buf = [0 as c_char; 16];
            let port = openuu_start_host(
                host_rt,
                0,
                pin_buf.as_mut_ptr(),
                pin_buf.len(),
                None,
                None,
                None,
                std::ptr::null_mut(),
            );
            assert!(port > 0);
            let pin = CStr::from_ptr(pin_buf.as_ptr()).to_str().unwrap().to_string();
            assert_eq!(
                openuu_update_host_diag_state(host_rt, 2, 60, true, true, false),
                0
            );

            // 1. Connect Client 1 as an active controller session
            let ip_c = CString::new("127.0.0.1").unwrap();
            let pin_c = CString::new(pin.as_str()).unwrap();
            assert_eq!(
                openuu_connect_client(
                    client1_rt,
                    ip_c.as_ptr(),
                    port,
                    pin_c.as_ptr(),
                    None,
                    None,
                    Some(test_ctrl_cb),
                    c1_status_tx.as_ptr(),
                ),
                0
            );
            let mut c1_connected = false;
            for _ in 0..30 {
                if let Ok(msg) = c1_status_rx.recv_timeout(Duration::from_millis(100)) {
                    if msg.contains("connected to host") {
                        c1_connected = true;
                        break;
                    }
                }
            }
            assert!(c1_connected, "Client 1 must connect to Host");

            // 2. Run standalone `openuu_diagnose_target` from Client 2 and ensure it succeeds AND does NOT evict Client 1!
            let target_c = CString::new(format!("127.0.0.1:{port}")).unwrap();
            let (diag2_res_tx, diag2_res_rx) = TestCallback::channel::<String>();
            assert_eq!(
                openuu_diagnose_target(
                    client2_rt,
                    target_c.as_ptr(),
                    port,
                    pin_c.as_ptr(),
                    None,
                    Some(test_ctrl_cb),
                    diag2_res_tx.as_ptr(),
                ),
                0
            );
            let raw_json2 = diag2_res_rx
                .recv_timeout(Duration::from_secs(10))
                .expect("standalone diagnosis must finish");
            let rep2: LinkDiagReport = serde_json::from_str(&raw_json2).expect("valid report json");
            assert!(rep2.ok, "standalone diagnosis must succeed: {}", rep2.error);
            assert!(!rep2.is_live_session);
            assert!(rep2.probe_supported);
            assert_eq!(rep2.host_name, "DiagHost");
            assert_eq!(rep2.host_target_fps, 60);
            assert_eq!(rep2.host_active_streams, 2);
            assert!(rep2.host_screen_perm_ok);
            assert!(!rep2.host_input_perm_ok);
            assert!(rep2.downlink_mbps > 0.0, "downlink_mbps must be > 0");
            assert!(rep2.rtt_avg_ms >= 1);

            // Ensure Client 1 was NOT disconnected by Client 2's diagnostic probe!
            if let Ok(msg) = c1_status_rx.recv_timeout(Duration::from_millis(250)) {
                assert!(
                    !msg.contains("disconnected"),
                    "Client 1 must NOT be evicted by diagnostic probe: {msg}"
                );
            }

            // 3. Run `openuu_diagnose_active_session` directly on Client 1's live session!
            let (diag1_res_tx, diag1_res_rx) = TestCallback::channel::<String>();
            assert_eq!(
                openuu_diagnose_active_session(
                    client1_rt,
                    None,
                    Some(test_ctrl_cb),
                    diag1_res_tx.as_ptr(),
                ),
                0
            );
            let raw_json1 = diag1_res_rx
                .recv_timeout(Duration::from_secs(10))
                .expect("live session diagnosis must finish");
            let rep1: LinkDiagReport = serde_json::from_str(&raw_json1).expect("valid live report");
            assert!(rep1.ok);
            assert!(rep1.is_live_session);
            assert!(rep1.downlink_mbps > 0.0);
            assert_eq!(rep1.host_target_fps, 60);

            openuu_disconnect(client1_rt);
            openuu_stop_host(host_rt);
            openuu_runtime_destroy(client2_rt);
            openuu_runtime_destroy(client1_rt);
            openuu_runtime_destroy(host_rt);
            let _ = std::fs::remove_dir_all(&tmp_h);
            let _ = std::fs::remove_dir_all(&tmp_c1);
            let _ = std::fs::remove_dir_all(&tmp_c2);
        }
    }

    #[test]
    fn ffi_mobile_viewport_phased_scroll_and_app_library_roundtrip() {
        let _guard = FFI_ENV_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let suffix = uuid::Uuid::new_v4().to_string();
        let tmp_h = std::env::temp_dir().join(format!("openuu-snug-host-{suffix}"));
        let tmp_c = std::env::temp_dir().join(format!("openuu-snug-client-{suffix}"));
        let _ = std::fs::remove_dir_all(&tmp_h);
        let _ = std::fs::remove_dir_all(&tmp_c);

        unsafe {
            let h_dir = CString::new(tmp_h.to_string_lossy().as_ref()).unwrap();
            let c_dir = CString::new(tmp_c.to_string_lossy().as_ref()).unwrap();
            let h_name = CString::new("Snug-Host").unwrap();
            let c_name = CString::new("Snug-Phone").unwrap();

            let host_rt = openuu_runtime_create_with_dir(h_name.as_ptr(), h_dir.as_ptr());
            let client_rt = openuu_runtime_create_with_dir(c_name.as_ptr(), c_dir.as_ptr());
            let (h_ctrl_tx, h_ctrl_rx) = TestCallback::channel::<String>();
            let (c_ctrl_tx, c_ctrl_rx) = TestCallback::channel::<String>();
            let mut pin_buf = [0 as c_char; 16];
            let port = openuu_start_host(
                host_rt,
                0,
                pin_buf.as_mut_ptr(),
                pin_buf.len(),
                Some(test_ctrl_cb),
                None,
                None,
                h_ctrl_tx.as_ptr(),
            );
            assert!(port > 0);

            let host_ip = CString::new("127.0.0.1").unwrap();
            let pin_c = CString::new(CStr::from_ptr(pin_buf.as_ptr()).to_str().unwrap()).unwrap();
            assert_eq!(
                openuu_connect_client(
                    client_rt,
                    host_ip.as_ptr(),
                    port,
                    pin_c.as_ptr(),
                    Some(test_ctrl_cb),
                    None,
                    None,
                    c_ctrl_tx.as_ptr(),
                ),
                0
            );

            // Wait for initial LinkQuality with peer_os populated
            let mut got_peer_os = false;
            for _ in 0..25 {
                if let Ok(raw) = c_ctrl_rx.recv_timeout(Duration::from_millis(120)) {
                    if let Ok(v) = serde_json::from_str::<serde_json::Value>(&raw) {
                        if v["type"] == "link_quality"
                            && v["peer_os"].as_str() == Some(std::env::consts::OS)
                        {
                            assert_eq!(v["physical_lan"], true);
                            got_peer_os = true;
                            break;
                        }
                    }
                }
            }
            assert!(got_peer_os, "client must receive host peer_os in link_quality");

            // Send mobile_viewport, phased scroll, list_apps_req(include_installed=true), and app_action
            let kind_c = CString::new("phone").unwrap();
            let bid_c = CString::new("com.apple.Terminal").unwrap();
            assert_eq!(
                openuu_send_mobile_viewport(
                    client_rt,
                    true,
                    393.0,
                    768.0,
                    3.0,
                    540,
                    kind_c.as_ptr(),
                    101,
                    1,
                    true,
                    2,
                    1,
                    true,
                    true,
                    60,
                    false,
                ),
                0
            );
            assert_eq!(
                openuu_send_scroll_event_phased(
                    client_rt, 101, 120.0, 240.0, 0.25, -14.75, true, 0, 2, 1
                ),
                0
            );
            assert_eq!(openuu_request_app_list_ex(client_rt, true), 0);
            assert_eq!(openuu_send_app_action(client_rt, 1, bid_c.as_ptr(), 777, 101), 0);
            assert_eq!(openuu_send_host_screen_power_req(client_rt, true), 0);

            let mut seen_vp = false;
            let mut seen_scroll = false;
            let mut seen_list = false;
            let mut seen_action = false;
            let mut seen_power_req = false;
            for _ in 0..25 {
                if let Ok(raw) = h_ctrl_rx.recv_timeout(Duration::from_millis(250)) {
                    if let Ok(v) = serde_json::from_str::<serde_json::Value>(&raw) {
                        match v["type"].as_str().unwrap_or("") {
                            "mobile_viewport" => {
                                assert_eq!(v["enabled"], true);
                                assert_eq!(v["preferred_base_width"], 540);
                                assert_eq!(v["device_kind"], "phone");
                                assert_eq!(v["target_window_id"], 101);
                                assert_eq!(v["font_zoom_delta"], 1);
                                assert_eq!(v["default_zoom_steps"], 2);
                                assert_eq!(v["height_overflow_policy"], 1);
                                assert_eq!(v["defer_restore_until_disconnect"], true);
                                assert_eq!(v["has_disconnect_grace_override"], true);
                                assert_eq!(v["disconnect_grace_secs"], 60);
                                assert_eq!(v["force_restore_all"], false);
                                seen_vp = true;
                            }
                            "scroll" => {
                                assert_eq!(v["scroll_phase"], 2);
                                assert_eq!(v["momentum_phase"], 1);
                                assert!((v["delta_y"].as_f64().unwrap() + 14.75).abs() < 0.01);
                                seen_scroll = true;
                            }
                            "list_apps_req" => {
                                assert_eq!(v["include_installed"], true);
                                seen_list = true;
                            }
                            "app_action" => {
                                assert_eq!(v["action"], 1);
                                assert_eq!(v["bundle_id"], "com.apple.Terminal");
                                assert_eq!(v["pid"], 777);
                                seen_action = true;
                            }
                            "host_screen_power_req" => {
                                assert_eq!(v["screen_off"], true);
                                seen_power_req = true;
                            }
                            _ => {}
                        }
                    }
                }
                if seen_vp && seen_scroll && seen_list && seen_action && seen_power_req {
                    break;
                }
            }
            assert!(seen_vp && seen_scroll && seen_list && seen_action && seen_power_req);

            let hint_ok = CString::new("ok").unwrap();
            assert_eq!(
                openuu_send_host_screen_power_state(host_rt, true, true, true, true, hint_ok.as_ptr()),
                0
            );

            // Host replies with rich AppInfo list
            let apps_json = CString::new(
                r#"[{"bundle_id":"com.apple.Terminal","name":"终端","pid":777,"window_count":1,"icon_png_b64":"","is_installed_only":false,"mru_rank":1,"windows":[{"window_id":101,"title":"zsh","is_minimized":false,"is_fullscreen":false,"location_hint":"主屏"}],"english_name":"Terminal","cannot_quit":false,"zoom_steps":2,"is_zoomable":true},{"bundle_id":"com.apple.Notes","name":"备忘录","pid":0,"window_count":0,"icon_png_b64":"","is_installed_only":true,"english_name":"Notes"}]"#,
            )
            .unwrap();
            assert_eq!(openuu_send_app_list_json(host_rt, apps_json.as_ptr()), 0);

            let mut got_rich_apps = false;
            let mut got_power_state = false;
            for _ in 0..20 {
                if let Ok(raw) = c_ctrl_rx.recv_timeout(Duration::from_millis(250)) {
                    if let Ok(v) = serde_json::from_str::<serde_json::Value>(&raw) {
                        if v["type"] == "list_apps_resp" {
                            let arr = v["apps"].as_array().unwrap();
                            assert_eq!(arr.len(), 2);
                            assert_eq!(arr[0]["is_zoomable"], true);
                            assert_eq!(arr[0]["zoom_steps"], 2);
                            assert_eq!(arr[0]["windows"][0]["title"], "zsh");
                            assert_eq!(arr[1]["is_installed_only"], true);
                            assert_eq!(arr[1]["english_name"], "Notes");
                            got_rich_apps = true;
                        } else if v["type"] == "host_screen_power_state" {
                            assert_eq!(v["supported"], true);
                            assert_eq!(v["allowed_by_host"], true);
                            assert_eq!(v["physical_lan"], true);
                            assert_eq!(v["screen_off_active"], true);
                            assert_eq!(v["status_hint"], "ok");
                            got_power_state = true;
                        }
                    }
                }
                if got_rich_apps && got_power_state {
                    break;
                }
            }
            assert!(got_rich_apps && got_power_state, "client must receive rich app list and screen power state");

            openuu_disconnect(client_rt);
            openuu_stop_host(host_rt);
            openuu_runtime_destroy(client_rt);
            openuu_runtime_destroy(host_rt);
            let _ = std::fs::remove_dir_all(&tmp_h);
            let _ = std::fs::remove_dir_all(&tmp_c);
        }
    }
}
