use std::collections::HashMap;
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr, SocketAddrV4, SocketAddrV6};
use std::str::FromStr;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use base64::Engine;
use iroh::endpoint::{presets, BindOpts, QuicTransportConfig, VarInt};
use iroh::tls::CaTlsConfig;
use iroh::{
    Endpoint, EndpointAddr, PublicKey, RelayConfig, RelayMap, RelayMode, RelayUrl, TransportAddr,
};
use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::pki_types::{CertificateDer, ServerName, UnixTime};
use rustls::{DigitallySignedStruct, SignatureScheme};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use tracing::debug;

use crate::error::{OpenUUError, Result};
use crate::identity::{normalize_device_code, now_epoch_ms, DeviceIdentity};
use crate::transport::init_crypto;

pub const ALPN_OPENUU: &[u8] = b"openuu/1";
pub const TICKET_PREFIX: &str = "openuu://";
pub const DEFAULT_IROH_HOST_PORT: u16 = 39482;
pub const UNIFIED_AUTH_OR_CODE_ERR: &str = "设备代码不存在或访问密码错误";
pub const RATE_LIMIT_ERR: &str = "尝试次数过多，请稍后再试";

const OPENUU_STUN: &str = "openuu-relay.1kb.ren:3478";

/// Shared by the native endpoint and the browser-facing WebRTC host.
/// Opt in at build time for isolated tests on both peers. No third-party
/// lookup or fallback is allowed in this mode, even on a DNS/UDP timeout.
pub(crate) const STUN_SERVERS: &[&str] = match option_env!("OPENUU_STUN_MODE") {
    Some(mode) if matches!(mode.as_bytes(), b"self-hosted") => &[OPENUU_STUN],
    Some(mode) if !matches!(mode.as_bytes(), b"auto" | b"") => {
        panic!("OPENUU_STUN_MODE must be auto or self-hosted")
    }
    _ => &[
        "stun.chat.bilibili.com:3478",
        "stun.cloudflare.com:3478",
        "stun.relay.metered.ca:80",
        "stun.douyucdn.cn:18000",
        "stun.sipgate.net:10000",
        OPENUU_STUN,
    ],
};
mod interface;
pub(crate) use interface::{bound_route_stale, local_virtual_interface_ips};
pub(crate) mod retry;
pub(crate) mod stun;
const STUN_MAGIC_COOKIE: u32 = 0x2112_A442;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LinkMode {
    Lan,
    WanDirect,
    WanRelay,
}

impl LinkMode {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Lan => "lan",
            Self::WanDirect => "wan_direct",
            Self::WanRelay => "wan_relay",
        }
    }
}

/// Origin of the sampled path. LinkMode alone only identifies the quality tier.
#[derive(Debug, Default, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LinkTransport {
    #[default]
    Unknown,
    Quic,
    Iroh,
    Webrtc,
    Tailscale,
    TailscalePending,
    TailscaleSystem,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LinkTelemetry {
    #[serde(default)]
    pub link_transport: LinkTransport,
    pub mode: LinkMode,
    pub rtt_ms: u32,
    pub remote_addr: String,
    #[serde(default)]
    pub physical_lan: bool,
}

/// Shareable / Coordinator-stored connection ticket bundling EndpointId, Relay URLs (HK + fallback),
/// and prioritized direct IP addresses (Global Unicast IPv6 -> Public IPv4 -> LAN IP).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OpenUUTicket {
    pub v: u32,
    pub endpoint_id: String,
    #[serde(default)]
    pub device_id: String,
    #[serde(default)]
    pub device_name: String,
    #[serde(default)]
    pub device_code: String,
    #[serde(default)]
    pub relay_urls: Vec<String>,
    #[serde(default)]
    pub direct_addrs: Vec<SocketAddr>,
    #[serde(default)]
    pub lan_quic_port: u16,
    /// Optional SHA-256 fingerprint of Host's TLS certificate so direct QUIC fast-paths
    /// (same-subnet LAN when mDNS is AP-isolated, or direct IPv6/port-forwarded rescue) are MITM-pinned.
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub cert_fingerprint: String,
}

impl OpenUUTicket {
    pub fn from_endpoint(
        endpoint: &Endpoint,
        identity: &DeviceIdentity,
        lan_quic_port: u16,
    ) -> Self {
        let ep_addr = endpoint.addr();
        // Record ONLY the endpoint's actual active home relay(s) so clients never dial an
        // unregistered relay URL ahead of the Host's real home relay in `EndpointAddr`'s BTreeSet.
        let mut relay_urls: Vec<String> = ep_addr.relay_urls().map(|r| r.to_string()).collect();
        if relay_urls.is_empty() {
            relay_urls = parse_custom_relay_urls(&identity.wan_config.relay_url)
                .into_iter()
                .map(|u| u.to_string())
                .collect();
        }

        let lost_ipv4 = bound_route_stale(endpoint);
        let mut direct_addrs: Vec<SocketAddr> = ep_addr
            .ip_addrs()
            .copied()
            .filter(|sa| !lost_ipv4 || !sa.ip().to_canonical().is_ipv4())
            .filter(|sa| !is_unusable_direct_ip(sa.ip()))
            .collect();
        let pinned = interface::bound_ipv4(endpoint).is_some_and(|ip| !ip.is_unspecified());
        interface::rank_ticket(&mut direct_addrs, &local_virtual_interface_ips(), pinned);

        Self {
            v: 1,
            endpoint_id: endpoint.id().to_string(),
            device_id: identity.device_id.clone(),
            device_name: identity.device_name.clone(),
            device_code: identity.device_code.clone(),
            relay_urls,
            direct_addrs,
            lan_quic_port,
            cert_fingerprint: identity.cert_fingerprint.clone(),
        }
    }

    pub fn encode(&self) -> Result<String> {
        let json = serde_json::to_vec(self)
            .map_err(|e| OpenUUError::Wan(format!("ticket serialize failed: {e}")))?;
        Ok(format!("{TICKET_PREFIX}{}", URL_SAFE_NO_PAD.encode(json)))
    }

    pub fn decode(raw: &str) -> Result<Self> {
        let trimmed = raw.trim();
        let body = trimmed
            .strip_prefix(TICKET_PREFIX)
            .unwrap_or(trimmed)
            .trim();
        let bytes = URL_SAFE_NO_PAD
            .decode(body)
            .map_err(|e| OpenUUError::Wan(format!("invalid ticket base64: {e}")))?;
        serde_json::from_slice(&bytes)
            .map_err(|e| OpenUUError::Wan(format!("invalid ticket payload: {e}")))
    }

    /// Two pinned, plain QUIC dials at most. A second temporary IPv6 address
    /// shouldn't crowd out IPv4 on a client without working IPv6. Iroh still
    /// gets the full set of mapped IP:port pairs via `to_endpoint_addr`.
    pub(crate) fn public_quic_candidates(&self) -> Vec<SocketAddr> {
        if self.lan_quic_port == 0 {
            return Vec::new();
        }
        let ips = self
            .direct_addrs
            .iter()
            .map(|a| a.ip().to_canonical())
            .filter(|&ip| !is_lan_or_private_ip(ip) && !is_unusable_direct_ip(ip));
        let Some(first) = ips.clone().min_by_key(|&ip| addr_priority(ip)) else {
            return Vec::new();
        };
        let second = ips
            .filter(|&ip| ip != first)
            .min_by_key(|&ip| (ip.is_ipv4() == first.is_ipv4(), addr_priority(ip)));
        std::iter::once(first)
            .chain(second)
            .map(|ip| SocketAddr::new(ip, self.lan_quic_port))
            .collect()
    }

    pub fn to_endpoint_addr(&self, extra_relays: &[RelayUrl]) -> Result<EndpointAddr> {
        let pk = PublicKey::from_str(&self.endpoint_id)
            .map_err(|e| OpenUUError::Wan(format!("invalid endpoint_id in ticket: {e}")))?;
        let mut addrs: Vec<TransportAddr> = Vec::new();
        for r_str in &self.relay_urls {
            if let Ok(url) = RelayUrl::from_str(r_str) {
                let t = TransportAddr::Relay(url);
                if !addrs.contains(&t) {
                    addrs.push(t);
                }
            }
        }
        // Only fall back to client-side `extra_relays` if the ticket carried no active home relay.
        if addrs.is_empty() {
            for extra in extra_relays {
                let t = TransportAddr::Relay(extra.clone());
                if !addrs.contains(&t) {
                    addrs.push(t);
                }
            }
        }
        for sa in &self.direct_addrs {
            if !is_unusable_direct_ip(sa.ip()) {
                addrs.push(TransportAddr::Ip(*sa));
            }
        }
        Ok(EndpointAddr::from_parts(pk, addrs))
    }
}

/// Returns true for non-routable / virtual TUN Fake-IP / documentation addresses that should never
/// be advertised or probed as direct P2P candidates (e.g. Clash/Mihomo/Surge/Sing-box `198.18.0.0/15`,
/// `fdfe:dcba:9876::/48`, link-local, unspecified, reserved).
pub fn is_unusable_direct_ip(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(v4) => {
            let o = v4.octets();
            v4.is_unspecified()
                || v4.is_link_local()
                || v4.is_broadcast()
                || v4.is_multicast()
                || o[0] == 0
                // Shared/overlay addresses are meaningful only within a specific
                // private network. Never publish them as global ticket routes.
                || (o[0] == 100 && (64..=127).contains(&o[1]))
                || o[0] >= 240
                || (o[0] == 198 && (o[1] == 18 || o[1] == 19)) // RFC 2544 / TUN Fake-IP (198.18.0.0/15)
                || (o[0] == 192 && o[1] == 0 && o[2] == 2) // TEST-NET-1
                || (o[0] == 198 && o[1] == 51 && o[2] == 100) // TEST-NET-2
                || (o[0] == 203 && o[1] == 0 && o[2] == 113) // TEST-NET-3
        }
        IpAddr::V6(v6) => {
            if let Some(v4) = v6.to_ipv4_mapped() {
                return is_unusable_direct_ip(IpAddr::V4(v4));
            }
            let seg = v6.segments();
            v6.is_unspecified()
                || v6.is_unicast_link_local()
                || v6.is_multicast()
                || (seg[0] == 0x2001 && seg[1] == 0x0db8) // RFC 3849 Documentation
                || (seg[0] == 0x0100 && seg[1] == 0 && seg[2] == 0 && seg[3] == 0) // RFC 6666 Discard
                || (seg[0] == 0xfdfe && seg[1] == 0xdcba && seg[2] == 0x9876) // Clash/Mihomo/Sing-box TUN IPv6
                || (seg[0] & 0xfe00) == 0xfc00 // Unique Local IPv6 (VPN/TUN/Docker ULA, never WAN-routable)
        }
    }
}

/// Rank IP addresses for China / global connectivity:
/// 0 = Genuine Global Unicast IPv6 (2000::/3, fastest direct path across CGNAT ISPs in Mainland China)
/// 1 = Public Unicast IPv4
/// 2 = Private RFC1918 LAN IPv4 (192.168/16, 10/8, 172.16/12)
/// 3 = Deprecated 6to4 / Teredo
/// 4 = Loopback / Unusable
fn addr_priority(ip: IpAddr) -> u8 {
    if is_unusable_direct_ip(ip) {
        return 4;
    }
    match ip {
        IpAddr::V6(v6) => {
            let seg = v6.segments();
            if v6.is_loopback() || v6.is_unicast_link_local() || v6.is_unspecified() {
                4
            } else if (seg[0] & 0xe000) == 0x2000
                && seg[0] != 0x2002
                && !(seg[0] == 0x2001 && seg[1] == 0x0000)
            {
                // Native Global Unicast IPv6 (e.g. 240e::/20, 2408::/20, 2409::/20)
                0
            } else {
                3
            }
        }
        IpAddr::V4(v4) => {
            if v4.is_loopback() || v4.is_link_local() || v4.is_unspecified() {
                4
            } else if v4.is_private() {
                // RFC1918 physical LAN
                2
            } else {
                1
            }
        }
    }
}

pub fn tail_ip(ip: IpAddr) -> bool {
    matches!(ip, IpAddr::V4(v) if matches!(v.octets(), [100, 64..=127, _, _]))
}

pub fn is_lan_or_private_ip(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(v4) => {
            let o = v4.octets();
            v4.is_private()
                || v4.is_loopback()
                || v4.is_link_local()
                || (o[0] == 169 && o[1] == 254)
                || (o[0] == 198 && (o[1] == 18 || o[1] == 19))
        }
        IpAddr::V6(v6) => {
            if let Some(v4) = v6.to_ipv4_mapped() {
                return is_lan_or_private_ip(IpAddr::V4(v4));
            }
            v6.is_loopback()
                || v6.is_unicast_link_local()
                || (v6.segments()[0] & 0xfe00) == 0xfc00
        }
    }
}

/// Returns local non-loopback private IPv4 addresses on this machine (used to check whether a
/// remote ticket's RFC1918 LAN IP sits on the exact same `/24` subnet when mDNS is AP-isolated,
/// and to bind Host LAN UDP sockets for direct WebRTC P2P).
///
/// Combines a fast routing-table probe (to put the default-route LAN IP first) with direct OS
/// interface enumeration via `if-addrs` so TUN VPNs / Clash / Surge fake-IP routes never hide
/// the real physical LAN interface.
pub fn local_private_ipv4s() -> Vec<Ipv4Addr> {
    let mut out = Vec::new();
    // 1. Fast UDP routing-table probe so the active default LAN IP stays prioritized first
    for target in ["192.168.1.1:80", "10.0.0.1:80", "172.16.0.1:80", "223.5.5.5:53"] {
        if let Ok(sock) = std::net::UdpSocket::bind("0.0.0.0:0") {
            if sock.connect(target).is_ok() {
                if let Ok(SocketAddr::V4(local)) = sock.local_addr() {
                    let ip = *local.ip();
                    if ip.is_private() && !is_unusable_direct_ip(IpAddr::V4(ip)) && !out.contains(&ip) {
                        out.push(ip);
                    }
                }
            }
        }
    }
    // 2. Direct OS interface enumeration (resilient to TUN proxy default routes like 198.18.x.x)
    if let Ok(ifaces) = if_addrs::get_if_addrs() {
        let mut secondary = Vec::new();
        for iface in ifaces {
            if iface.is_loopback() {
                continue;
            }
            if let IpAddr::V4(ip) = iface.ip() {
                if !ip.is_private() || is_unusable_direct_ip(IpAddr::V4(ip)) || out.contains(&ip) {
                    continue;
                }
                let name = iface.name.to_ascii_lowercase();
                let is_virtual = name.starts_with("utun")
                    || name.starts_with("tun")
                    || name.starts_with("tap")
                    || name.starts_with("docker")
                    || name.starts_with("veth")
                    || name.starts_with("bridge")
                    || name.starts_with("awdl")
                    || name.starts_with("llw")
                    || name.starts_with("vmnet");
                if is_virtual {
                    if !secondary.contains(&ip) {
                        secondary.push(ip);
                    }
                } else {
                    out.push(ip);
                }
            }
        }
        for ip in secondary {
            if !out.contains(&ip) {
                out.push(ip);
            }
        }
    }
    out
}

pub fn shares_ipv4_lan_subnet(a: Ipv4Addr, b: Ipv4Addr) -> bool {
    if !a.is_private() || !b.is_private() {
        return false;
    }
    let oa = a.octets();
    let ob = b.octets();
    oa[0] == ob[0] && oa[1] == ob[1] && oa[2] == ob[2]
}

/// Returns `true` if the OS network adapter name corresponds to a VPN, TUN/TAP tunnel,
/// virtual overlay network (Tailscale / ZeroTier / WireGuard / Hamachi / Radmin / Nebula / NetBird),
/// or container/VM bridge rather than a local physical Ethernet / Wi-Fi / USB-tether / Hotspot NIC.
pub fn is_virtual_or_vpn_iface_name(raw_name: &str) -> bool {
    let name = raw_name.trim().to_ascii_lowercase();
    if name.is_empty() {
        return false;
    }
    name.starts_with("utun")
        || name.starts_with("tun")
        || name.starts_with("tap")
        || name.starts_with("wintun")
        || name.starts_with("wg")
        || name.contains("wireguard")
        || name.contains("tailscale")
        || name == "ts0"
        || name.starts_with("zt")
        || name.contains("zerotier")
        || name.contains("hamachi")
        || name.contains("radmin")
        || name.contains("nebula")
        || name.contains("netbird")
        || name.starts_with("wt")
        || name.starts_with("ppp")
        || name.starts_with("pptp")
        || name.starts_with("l2tp")
        || name.starts_with("ipsec")
        || name.starts_with("gif")
        || name.starts_with("stf")
        || name.contains("clash")
        || name.contains("mihomo")
        || name.contains("sing-box")
        || name.contains("singtun")
        || name.contains("surge")
        || name.starts_with("veth")
        || name.starts_with("docker")
        || name.starts_with("podman")
        || name.starts_with("virbr")
        || name.starts_with("vmnet")
        || name.starts_with("vboxnet")
}

/// Strictly verifies on the Host side whether `peer_ip` belongs to an active direct **physical LAN**
/// subnet on a non-virtual local NIC (excluding WAN relays, public P2P, Tailscale CGNAT `100.64/10`,
/// Clash/Sing-box Fake-IP `198.18/15`, and virtual overlay VPN adapters such as `utun`/`tun`/`wg`/`zt`).
pub fn is_verified_physical_lan_peer(peer_ip: IpAddr) -> bool {
    let normalized = match peer_ip {
        IpAddr::V6(v6) => {
            if let Some(v4) = v6.to_ipv4_mapped() {
                IpAddr::V4(v4)
            } else {
                IpAddr::V6(v6)
            }
        }
        other => other,
    };

    if normalized.is_loopback() {
        return true;
    }

    match normalized {
        IpAddr::V4(peer_v4) => {
            // Only RFC 1918 private or IPv4 link-local (169.254/16) may qualify; rejects public IPs,
            // Tailscale CGNAT (100.64.0.0/10), and Clash/Mihomo Fake-IP (198.18.0.0/15).
            if (!peer_v4.is_private() && !peer_v4.is_link_local())
                || is_unusable_direct_ip(IpAddr::V4(peer_v4))
            {
                if !peer_v4.is_link_local() {
                    return false;
                }
            }

            let routed_local_v4 = std::net::UdpSocket::bind("0.0.0.0:0")
                .ok()
                .and_then(|sock| {
                    sock.connect(SocketAddr::V4(SocketAddrV4::new(peer_v4, 9)))
                        .ok()?;
                    match sock.local_addr().ok()? {
                        SocketAddr::V4(sa) => Some(*sa.ip()),
                        SocketAddr::V6(_) => None,
                    }
                });

            if let Ok(ifaces) = if_addrs::get_if_addrs() {
                let v4_ifaces: Vec<_> = ifaces
                    .into_iter()
                    .filter(|i| !i.is_loopback())
                    .filter_map(|i| match i.addr {
                        if_addrs::IfAddr::V4(v4_addr) => Some((i.name, v4_addr)),
                        _ => None,
                    })
                    .collect();

                if !v4_ifaces.is_empty() {
                    let peer_bits = u32::from(peer_v4);
                    let mut matched_physical = false;
                    let mut routed_via_virtual = false;

                    for (name, v4_addr) in &v4_ifaces {
                        let mask_bits = u32::from(v4_addr.netmask);
                        if mask_bits.leading_ones() < 8 {
                            continue;
                        }
                        let local_bits = u32::from(v4_addr.ip);
                        let same_subnet = (peer_bits & mask_bits) == (local_bits & mask_bits);
                        let matches_route = routed_local_v4.map_or(true, |r| r == v4_addr.ip);

                        if is_virtual_or_vpn_iface_name(name) {
                            if routed_local_v4 == Some(v4_addr.ip) && same_subnet {
                                routed_via_virtual = true;
                            }
                        } else if same_subnet && matches_route {
                            matched_physical = true;
                        }
                    }

                    return matched_physical && !routed_via_virtual;
                }
            }

            // Fallback when OS interface enumeration is restricted (e.g. Android 11+ SELinux netlink):
            // require kernel UDP route source IP to be private RFC 1918 on the exact same /24 subnet.
            match routed_local_v4 {
                Some(local_v4) => {
                    !is_unusable_direct_ip(IpAddr::V4(local_v4))
                        && shares_ipv4_lan_subnet(local_v4, peer_v4)
                }
                None => false,
            }
        }
        IpAddr::V6(peer_v6) => {
            let seg = peer_v6.segments();
            // Reject Tailscale ULA (fd7a:115c:a1e0::/48) and Clash Fake-IPv6 (fdfe:dcba:9876::/48)
            let is_tailscale_ula = seg[0] == 0xfd7a && seg[1] == 0x115c && seg[2] == 0xa1e0;
            let is_clash_ula = seg[0] == 0xfdfe && seg[1] == 0xdcba && seg[2] == 0x9876;
            if is_tailscale_ula || is_clash_ula {
                return false;
            }
            let is_link_local = peer_v6.is_unicast_link_local();
            let is_ula = (seg[0] & 0xfe00) == 0xfc00;
            if !is_link_local && !is_ula {
                // Global unicast IPv6 (`2000::/3`) can traverse the public internet (WAN Direct), so reject.
                return false;
            }

            let routed_local_v6 = std::net::UdpSocket::bind("[::]:0")
                .ok()
                .and_then(|sock| {
                    sock.connect(SocketAddr::V6(SocketAddrV6::new(peer_v6, 9, 0, 0)))
                        .ok()?;
                    match sock.local_addr().ok()? {
                        SocketAddr::V6(sa) => Some(*sa.ip()),
                        SocketAddr::V4(_) => None,
                    }
                });

            if let Ok(ifaces) = if_addrs::get_if_addrs() {
                let v6_ifaces: Vec<_> = ifaces
                    .into_iter()
                    .filter(|i| !i.is_loopback())
                    .filter_map(|i| match i.addr {
                        if_addrs::IfAddr::V6(v6_addr) => Some((i.name, v6_addr)),
                        _ => None,
                    })
                    .collect();

                if !v6_ifaces.is_empty() {
                    let peer_bits = u128::from(peer_v6);
                    let mut matched_physical = false;
                    let mut routed_via_virtual = false;

                    for (name, v6_addr) in &v6_ifaces {
                        let mask_bits = u128::from(v6_addr.netmask);
                        if mask_bits.leading_ones() < 10 {
                            continue;
                        }
                        let local_bits = u128::from(v6_addr.ip);
                        let same_prefix = if is_link_local {
                            v6_addr.ip.is_unicast_link_local()
                        } else {
                            mask_bits.leading_ones() >= 48
                                && (peer_bits & mask_bits) == (local_bits & mask_bits)
                        };
                        let matches_route = routed_local_v6.map_or(true, |r| r == v6_addr.ip);

                        if is_virtual_or_vpn_iface_name(name) {
                            if routed_local_v6 == Some(v6_addr.ip) && same_prefix {
                                routed_via_virtual = true;
                            }
                        } else if same_prefix && matches_route {
                            matched_physical = true;
                        }
                    }

                    return matched_physical && !routed_via_virtual;
                }
            }

            // Android netlink-restricted fallback: allow strictly non-routable L2 `fe80::/10` link-local
            is_link_local
                && routed_local_v6
                    .map(|l| l.is_unicast_link_local())
                    .unwrap_or(false)
        }
    }
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct LocalNetEnvSnapshot {
    pub has_global_ipv6: bool,
    pub tun_detected: bool,
    pub tun_interface: String,
    pub proxy_detected: bool,
    pub proxy_detail: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct TicketCandidateAnalysis {
    pub has_global_ipv6: bool,
    pub has_public_ipv4: bool,
    pub nat_type_hint: String,
}

impl OpenUUTicket {
    /// Inspects advertised `direct_addrs` in a remote Host's `OpenUUTicket` to infer its IPv6
    /// availability, public IPv4 STUN mapping presence, and router NAT symmetry (works even when
    /// diagnosing older Hosts that predate `DiagProbeResponse.host_nat_type`).
    pub fn analyze_candidates(&self) -> TicketCandidateAnalysis {
        let mut has_global_ipv6 = false;
        let mut pub_v4s: Vec<SocketAddr> = Vec::new();
        for &sa in &self.direct_addrs {
            match addr_priority(sa.ip()) {
                0 => has_global_ipv6 = true,
                1 => {
                    if !pub_v4s.contains(&sa) {
                        pub_v4s.push(sa);
                    }
                }
                _ => {}
            }
        }
        let has_public_ipv4 = !pub_v4s.is_empty();
        let expected_iroh_port = if self.lan_quic_port > 0 && self.lan_quic_port < u16::MAX {
            self.lan_quic_port + 1
        } else {
            DEFAULT_IROH_HOST_PORT
        };
        let nat_type_hint = if pub_v4s.is_empty() {
            "udp_blocked".to_string()
        } else if pub_v4s.len() >= 3
            || (pub_v4s.len() == 2
                && pub_v4s
                    .iter()
                    .all(|sa| sa.port() != expected_iroh_port && sa.port() != DEFAULT_IROH_HOST_PORT))
        {
            "symmetric".to_string()
        } else {
            "cone".to_string()
        };
        TicketCandidateAnalysis {
            has_global_ipv6,
            has_public_ipv4,
            nat_type_hint,
        }
    }
}

fn detect_local_proxy_listener() -> Option<String> {
    for key in [
        "HTTPS_PROXY",
        "https_proxy",
        "ALL_PROXY",
        "all_proxy",
        "HTTP_PROXY",
        "http_proxy",
    ] {
        if let Ok(val) = std::env::var(key) {
            let trimmed = val.trim();
            if !trimmed.is_empty() {
                return Some(format!("{key}={trimmed}"));
            }
        }
    }

    const COMMON_LOCAL_PROXIES: &[(u16, &str)] = &[
        (7897, "Clash Verge / Mihomo"),
        (7890, "Clash / Mihomo"),
        (6152, "Surge"),
        (10808, "v2rayN / Xray"),
        (10809, "v2rayN HTTP"),
        (2080, "Sing-box / NekoBox"),
        (1087, "V2Ray / Shadowsocks"),
    ];
    for &(port, label) in COMMON_LOCAL_PROXIES {
        let addr = SocketAddr::from(([127, 0, 0, 1], port));
        if std::net::TcpStream::connect_timeout(&addr, Duration::from_millis(8)).is_ok() {
            return Some(format!("{label} (127.0.0.1:{port})"));
        }
    }
    None
}

/// Inspects local OS network interfaces and local proxy listeners to determine whether native
/// Global Unicast IPv6 is available and whether an active VPN / TUN virtual proxy adapter or
/// local system proxy client (Clash / Surge / Sing-box / v2rayN) is active.
pub fn detect_local_network_env() -> LocalNetEnvSnapshot {
    let mut snap = LocalNetEnvSnapshot::default();
    if let Some(proxy) = detect_local_proxy_listener() {
        snap.proxy_detected = true;
        snap.proxy_detail = proxy;
    }
    let Ok(ifaces) = if_addrs::get_if_addrs() else {
        return snap;
    };
    for iface in ifaces {
        if iface.is_loopback() {
            continue;
        }
        let name_raw = iface.name.trim();
        let name = name_raw.to_ascii_lowercase();
        let is_tun_name = name.starts_with("utun")
            || name.starts_with("tun")
            || name.starts_with("tap")
            || name.starts_with("wintun")
            || name.contains("clash")
            || name.contains("mihomo")
            || name.contains("sing-box")
            || name.contains("singtun")
            || name.contains("surge")
            || name.contains("wireguard")
            || name.starts_with("wg");

        match iface.ip() {
            IpAddr::V4(v4) => {
                if v4.is_loopback() || v4.is_unspecified() || v4.is_link_local() {
                    continue;
                }
                let o = v4.octets();
                let is_fake_ip_range = o[0] == 198 && (o[1] == 18 || o[1] == 19);
                // Note: macOS system `utun0..3` (iCloud/IDS) only carry `fe80::` link-local IPv6;
                // an IPv4 address on a `utun`/`tun`/`wintun` adapter indicates an active VPN/TUN tunnel.
                if is_fake_ip_range || is_tun_name {
                    snap.tun_detected = true;
                    if snap.tun_interface.is_empty() || is_fake_ip_range {
                        snap.tun_interface = format!("{name_raw} ({v4})");
                    }
                }
            }
            IpAddr::V6(v6) => {
                let seg = v6.segments();
                let is_clash_v6 = seg[0] == 0xfdfe && seg[1] == 0xdcba && seg[2] == 0x9876;
                if is_clash_v6 {
                    snap.tun_detected = true;
                    if snap.tun_interface.is_empty() {
                        snap.tun_interface = format!("{name_raw} ({v6})");
                    }
                } else if !is_tun_name && addr_priority(IpAddr::V6(v6)) == 0 {
                    snap.has_global_ipv6 = true;
                }
            }
        }
    }
    snap
}

pub fn parse_custom_relay_urls(raw: &str) -> Vec<RelayUrl> {
    raw.split(|c: char| c == ',' || c == ';' || c.is_whitespace())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .filter_map(|s| RelayUrl::from_str(s).ok())
        .collect()
}

pub(crate) fn loopback_only_relays(relays: &[RelayUrl]) -> bool {
    !relays.is_empty()
        && relays.iter().all(|url| {
            url.host_str().is_some_and(|host| {
                host.eq_ignore_ascii_case("localhost")
                    || host
                        .trim_matches(['[', ']'])
                        .parse::<IpAddr>()
                        .is_ok_and(|ip| ip.is_loopback())
            })
        })
}

// ============================================================================
// RFC 5389 Multi-Server STUN Pre-Prober (Restores IPv4 Hole-Punching on CF Tunnel Relays)
// ============================================================================

#[derive(Debug, Clone, Default)]
pub struct StunProbeOutcome {
    pub bound_v4_port: u16,
    pub external_addrs: Vec<SocketAddr>,
    pub symmetric_nat: bool,
    /// Distinct destination IPs. An alias or a predicted port is not a measurement.
    pub servers_queried: usize,
    pub servers_responded: usize,
}

impl StunProbeOutcome {
    pub fn nat_type_code(&self) -> &'static str {
        // A DNS failure tells us nothing about UDP. One valid mapping is
        // useful for dialing but cannot establish whether the port varies.
        match self.servers_responded {
            0 if self.servers_queried >= 2 => "udp_blocked",
            0 | 1 => "unknown",
            _ if self.symmetric_nat => "symmetric",
            _ => "cone",
        }
    }
}

pub(crate) fn build_stun_binding_request(tx_id: &[u8; 12]) -> [u8; 20] {
    let mut buf = [0u8; 20];
    // Binding Request = 0x0001, Length = 0x0000
    buf[0] = 0x00;
    buf[1] = 0x01;
    buf[4..8].copy_from_slice(&STUN_MAGIC_COOKIE.to_be_bytes());
    buf[8..20].copy_from_slice(tx_id);
    buf
}

pub(crate) fn parse_stun_binding_response(
    pkt: &[u8],
    expected_tx_id: &[u8; 12],
) -> Option<SocketAddr> {
    if pkt.len() < 20 {
        return None;
    }
    let msg_type = u16::from_be_bytes([pkt[0], pkt[1]]);
    let msg_len = u16::from_be_bytes([pkt[2], pkt[3]]) as usize;
    let cookie = u32::from_be_bytes([pkt[4], pkt[5], pkt[6], pkt[7]]);
    if msg_type != 0x0101 || cookie != STUN_MAGIC_COOKIE || pkt.len() < 20 + msg_len {
        return None;
    }
    if &pkt[8..20] != expected_tx_id {
        return None;
    }

    let cookie_bytes = STUN_MAGIC_COOKIE.to_be_bytes();
    let mut xor_mapped: Option<SocketAddr> = None;
    let mut plain_mapped: Option<SocketAddr> = None;

    let mut off = 20usize;
    let end = 20 + msg_len;
    while off + 4 <= end {
        let attr_type = u16::from_be_bytes([pkt[off], pkt[off + 1]]);
        let attr_len = u16::from_be_bytes([pkt[off + 2], pkt[off + 3]]) as usize;
        off += 4;
        if off + attr_len > end {
            break;
        }
        let val = &pkt[off..off + attr_len];
        // 0x0020 = RFC 5389 XOR-MAPPED-ADDRESS, 0x8020 = legacy draft XOR-MAPPED-ADDRESS (used by some CN STUN servers)
        if (attr_type == 0x0020 || attr_type == 0x8020) && attr_len >= 8 {
            let family = val[1];
            let port = u16::from_be_bytes([val[2], val[3]]) ^ 0x2112;
            if family == 0x01 {
                let ip = Ipv4Addr::new(
                    val[4] ^ cookie_bytes[0],
                    val[5] ^ cookie_bytes[1],
                    val[6] ^ cookie_bytes[2],
                    val[7] ^ cookie_bytes[3],
                );
                xor_mapped = Some(SocketAddr::V4(SocketAddrV4::new(ip, port)));
            } else if family == 0x02 && attr_len >= 20 {
                let mut raw = [0u8; 16];
                for i in 0..4 {
                    raw[i] = val[4 + i] ^ cookie_bytes[i];
                }
                for i in 0..12 {
                    raw[4 + i] = val[8 + i] ^ expected_tx_id[i];
                }
                xor_mapped = Some(SocketAddr::V6(SocketAddrV6::new(
                    Ipv6Addr::from(raw),
                    port,
                    0,
                    0,
                )));
            }
        } else if attr_type == 0x0001 && attr_len >= 8 {
            let family = val[1];
            let port = u16::from_be_bytes([val[2], val[3]]);
            if family == 0x01 {
                let ip = Ipv4Addr::new(val[4], val[5], val[6], val[7]);
                plain_mapped = Some(SocketAddr::V4(SocketAddrV4::new(ip, port)));
            } else if family == 0x02 && attr_len >= 20 {
                let mut raw = [0u8; 16];
                raw.copy_from_slice(&val[4..20]);
                plain_mapped = Some(SocketAddr::V6(SocketAddrV6::new(
                    Ipv6Addr::from(raw),
                    port,
                    0,
                    0,
                )));
            }
        }
        off += (attr_len + 3) & !3;
    }

    xor_mapped.or(plain_mapped)
}

/// Binds an IPv4 UDP socket on `preferred_v4_port` (falling back to an OS-assigned port if busy),
/// concurrently queries multiple domestic + global STUN servers to discover the router's external
/// `IPv4:Port` mapping and NAT symmetry, and immediately closes the socket so `iroh`
/// can bind the exact same local UDP port and reuse the live NAT mapping.
pub async fn probe_stun_nat_mapping(preferred_v4_port: u16) -> StunProbeOutcome {
    probe_on(
        Ipv4Addr::UNSPECIFIED,
        preferred_v4_port,
        stun::DIAL_GRACE,
        None,
    )
    .await
}

// Link Check runs alongside bandwidth probes. Allow a slower second provider
// to confirm the mapping here without delaying interactive connection setup.
pub(crate) async fn diagnose_nat_type(
    cfg: &crate::identity::WanConfig,
    endpoint: Option<Endpoint>,
) -> &'static str {
    if loopback_only_relays(&parse_custom_relay_urls(&cfg.relay_url)) {
        return "unknown";
    }
    let grace = Duration::from_millis(220);
    if let Some(ep) = endpoint {
        let Some(ip) = interface::bound_ipv4(&ep) else {
            return "unknown";
        };
        if ip.is_loopback()
            || bound_route_stale(&ep)
            || (!ip.is_unspecified() && !cfg.allow_direct_interface)
        {
            return "unknown";
        }
        let dns = (!ip.is_unspecified()).then(stun::PhysicalDns::default);
        return probe_on(ip, 0, grace, dns).await.nat_type_code();
    }
    probe_native_route(cfg.allow_direct_interface, 0, grace)
        .await
        .1
        .nat_type_code()
}

async fn bind_probe(
    source: Ipv4Addr,
    preferred_v4_port: u16,
) -> std::io::Result<tokio::net::UdpSocket> {
    let bind = |port| tokio::net::UdpSocket::bind(SocketAddrV4::new(source, port));
    match bind(preferred_v4_port).await {
        Err(_) if preferred_v4_port != 0 => bind(0).await,
        result => result,
    }
}

async fn probe_on(
    source: Ipv4Addr,
    preferred_v4_port: u16,
    grace: Duration,
    dns: Option<stun::PhysicalDns>,
) -> StunProbeOutcome {
    let Ok(sock) = bind_probe(source, preferred_v4_port).await else {
        return StunProbeOutcome::default();
    };

    let bound_v4_port = sock.local_addr().map(|a| a.port()).unwrap_or(0);
    if bound_v4_port == 0 {
        return StunProbeOutcome::default();
    }

    let result = stun::probe(&sock, grace, dns).await;

    // Rebind the same local address and port in Iroh, never mix probe results from two NICs.
    drop(sock);

    stun_outcome(preferred_v4_port, bound_v4_port, result)
}

async fn probe_native_route(
    allowed: bool,
    port: u16,
    grace: Duration,
) -> (Ipv4Addr, StunProbeOutcome) {
    let sources = interface::candidates(allowed);
    let dns = (!sources.is_empty()).then(stun::PhysicalDns::default);
    probe_route(sources, |ip| {
        let dns = if ip.is_unspecified() {
            None
        } else {
            dns.clone()
        };
        probe_on(ip, port, grace, dns)
    })
    .await
}

// Race a bounded set of adapters. Start the next one only if the first
// hasn't answered quickly. No extra probes on the default (system) path.
async fn probe_route<F, Fut>(candidates: Vec<Ipv4Addr>, probe: F) -> (Ipv4Addr, StunProbeOutcome)
where
    F: Fn(Ipv4Addr) -> Fut,
    Fut: std::future::Future<Output = StunProbeOutcome> + Send + 'static,
{
    if !candidates.is_empty() {
        let mut race = tokio::task::JoinSet::new();
        for (i, ip) in candidates.into_iter().enumerate() {
            let attempt = probe(ip);
            race.spawn(async move {
                if i > 0 {
                    tokio::time::sleep(Duration::from_millis(100 * i as u64)).await;
                }
                (ip, attempt.await)
            });
        }
        let winner = tokio::time::timeout(stun::RACE_LIMIT, async {
            while let Some(result) = race.join_next().await {
                if let Ok((ip, stun)) = result {
                    if stun.bound_v4_port != 0
                        && stun.servers_responded > 0
                        && !stun.external_addrs.is_empty()
                    {
                        return Some((ip, stun));
                    }
                }
            }
            None
        })
        .await;
        // Release losing sockets before falling back to the wildcard bind.
        race.shutdown().await;
        if let Ok(Some(route)) = winner {
            debug!("native P2P selected a STUN-validated physical IPv4 source");
            return route;
        }
        debug!("no usable physical STUN mapping, retrying via system routing");
    }
    (Ipv4Addr::UNSPECIFIED, probe(Ipv4Addr::UNSPECIFIED).await)
}

fn stun_outcome(
    preferred_v4_port: u16,
    bound_v4_port: u16,
    result: stun::ProbeResult,
) -> StunProbeOutcome {
    let servers_queried = result.queried;
    let observations = &result.samples;
    let mut external_addrs = Vec::new();
    let mut symmetric_nat = false;
    if let Some(first) = observations.first() {
        // Normally the first validated binding wins. On conflicting exit
        // IPs the race prefers an exact pair observed on this same socket.
        external_addrs.push(first.addr);
        // A confirmed pair on one exit doesn't rule out another egress
        // for actual peer traffic. Advertise one observed alternate before
        // considering any guesses. Never combine an IP from one exit with
        // the NAT port reported on another.
        if let Some(other) = observations.get(1).filter(|s| s.addr == first.addr) {
            if let Some(alt) = observations.iter().find(|s| s.addr.ip() != other.addr.ip()) {
                external_addrs.push(alt.addr);
            }
        } else if let Some(other) = observations.get(1) {
            symmetric_nat = true;
            external_addrs.push(other.addr);
            if preferred_v4_port == bound_v4_port {
                let static_fwd = SocketAddr::new(first.addr.ip(), bound_v4_port);
                if !external_addrs.contains(&static_fwd) {
                    external_addrs.push(static_fwd);
                }
            }
            if let Some(predicted) = stun::predict_adjacent_port(first, other) {
                if !external_addrs.contains(&predicted) {
                    external_addrs.push(predicted);
                }
            }
        }
    }

    debug!(
        bound_v4_port,
        servers_queried,
        servers_responded = observations.len(),
        symmetric_nat,
        "STUN pre-probe completed"
    );

    StunProbeOutcome {
        bound_v4_port,
        external_addrs,
        symmetric_nat,
        servers_queried,
        servers_responded: observations.len(),
    }
}

/// Lightweight ephemeral STUN check used by long-running Hosts to detect ISP PPPoE public IPv4 changes
/// without disturbing the active `iroh` UDP socket.
pub async fn probe_public_ipv4_ephemeral() -> Option<Ipv4Addr> {
    probe_public_ipv4_on(Ipv4Addr::UNSPECIFIED).await
}

pub(crate) async fn probe_host_refresh(ep: &Endpoint) -> Option<Ipv4Addr> {
    let ip = interface::bound_ipv4(ep)?;
    if ip.is_loopback() || ep.is_closed() || bound_route_stale(ep) {
        return None;
    }
    probe_public_ipv4_on(ip).await
}

async fn probe_public_ipv4_on(ip: Ipv4Addr) -> Option<Ipv4Addr> {
    let dns = (!ip.is_unspecified()).then(stun::PhysicalDns::default);
    let res = probe_on(ip, 0, Duration::ZERO, dns).await;
    res.external_addrs.into_iter().find_map(|sa| match sa.ip() {
        IpAddr::V4(v4) => Some(v4),
        IpAddr::V6(_) => None,
    })
}

fn pick_available_v6_port(preferred: u16) -> u16 {
    if preferred == 0 {
        return 0;
    }
    let Ok(sock) = socket2::Socket::new(
        socket2::Domain::IPV6,
        socket2::Type::DGRAM,
        Some(socket2::Protocol::UDP),
    ) else {
        return 0;
    };
    let _ = sock.set_only_v6(true);
    let addr = SocketAddr::V6(SocketAddrV6::new(Ipv6Addr::UNSPECIFIED, preferred, 0, 0));
    if sock.bind(&addr.into()).is_ok() {
        preferred
    } else {
        0
    }
}

pub(crate) fn is_cloudflare_no_qad_relay(
    url: &RelayUrl,
    headers: Option<&reqwest::header::HeaderMap>,
) -> bool {
    if let Some(hdrs) = headers {
        if hdrs.contains_key("cf-ray") {
            return true;
        }
        if let Some(srv) = hdrs.get("server").and_then(|v| v.to_str().ok()) {
            if srv.to_ascii_lowercase().contains("cloudflare") {
                return true;
            }
        }
    }
    if let Some(host) = url.host_str() {
        let h = host.trim_end_matches('.').to_ascii_lowercase();
        if h == "openuu-relay.1kb.ren"
            || h.ends_with(".workers.dev")
            || h.ends_with(".trycloudflare.com")
        {
            return true;
        }
    }
    false
}

fn build_relay_config(
    url: RelayUrl,
    headers: Option<&reqwest::header::HeaderMap>,
    auth_token: &str,
) -> RelayConfig {
    let mut cfg = if is_cloudflare_no_qad_relay(&url, headers) {
        // Cloudflare Tunnel / Edge proxies HTTPS/WebSocket only and never forwards raw UDP 7842 QAD.
        // Disabling QAD eliminates wasted multi-second QUIC probe timeouts against CF Anycast IPs.
        RelayConfig::new(url, None)
    } else {
        RelayConfig::from(url)
    };
    if !auth_token.is_empty() {
        cfg = cfg.with_auth_token(auth_token);
    }
    cfg
}

/// Optional TLS verifier for self-hosted pure-IP relays using self-signed certs (`allow_insecure_tls = true`).
/// Note: End-to-end QUIC traffic inside the relay tunnel is STILL mutually authenticated by Ed25519 `EndpointId`!
#[derive(Debug)]
struct InsecureRelayTlsVerifier;

impl ServerCertVerifier for InsecureRelayTlsVerifier {
    fn verify_server_cert(
        &self,
        _end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp_response: &[u8],
        _now: UnixTime,
    ) -> std::result::Result<ServerCertVerified, rustls::Error> {
        Ok(ServerCertVerified::assertion())
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls12_signature(
            message,
            cert,
            dss,
            &rustls::crypto::ring::default_provider().signature_verification_algorithms,
        )
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls13_signature(
            message,
            cert,
            dss,
            &rustls::crypto::ring::default_provider().signature_verification_algorithms,
        )
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        rustls::crypto::ring::default_provider()
            .signature_verification_algorithms
            .supported_schemes()
    }
}

/// Concurrently probes custom `iroh-relay` URLs (`GET <relay>/ping`) with a short timeout,
/// returning `RelayConfig`s for healthy relays (automatically disabling UDP 7842 QAD on Cloudflare
/// Tunnel relays while preserving QAD on direct HK/VPS relays).
async fn probe_reachable_relay_configs(
    relays: &[RelayUrl],
    allow_insecure_tls: bool,
    auth_token: &str,
) -> Vec<RelayConfig> {
    if relays.is_empty() {
        return Vec::new();
    }
    let Ok(client) = reqwest::Client::builder()
        .timeout(Duration::from_millis(3500))
        .connect_timeout(Duration::from_millis(2500))
        .danger_accept_invalid_certs(allow_insecure_tls)
        .build()
    else {
        return relays
            .iter()
            .cloned()
            .map(|u| build_relay_config(u, None, auth_token))
            .collect();
    };

    let token_owned = auth_token.to_string();
    let mut handles = Vec::with_capacity(relays.len());
    for url in relays {
        let client = client.clone();
        let relay_url = url.clone();
        let tok = token_owned.clone();
        handles.push(tokio::spawn(async move {
            let base = relay_url.to_string();
            let ping_url = format!("{}/ping", base.trim_end_matches('/'));
            match client.get(&ping_url).send().await {
                Ok(resp) if resp.status().is_success() => {
                    Some(build_relay_config(relay_url, Some(resp.headers()), &tok))
                }
                _ => None,
            }
        }));
    }

    let mut healthy = Vec::new();
    for h in handles {
        if let Ok(Some(cfg)) = h.await {
            healthy.push(cfg);
        }
    }
    healthy
}

/// Concurrently probes custom `iroh-relay` URLs (`GET <relay>/ping`) with a short timeout,
/// returning those that respond with HTTP 2xx.
pub async fn probe_reachable_relays(
    relays: &[RelayUrl],
    allow_insecure_tls: bool,
) -> Vec<RelayUrl> {
    probe_reachable_relay_configs(relays, allow_insecure_tls, "")
        .await
        .into_iter()
        .map(|c| c.url)
        .collect()
}

/// Build a WAN-tuned `iroh::Endpoint` for direct IPv6 / IPv4 UDP hole punching
/// and the configured OpenUU or self-hosted relays.
pub async fn bind_iroh_endpoint(
    identity: &DeviceIdentity,
    local_only_no_relay: bool,
) -> Result<Endpoint> {
    let (ep, _) = bind_iroh_endpoint_with_port(identity, local_only_no_relay, false, 0).await?;
    Ok(ep)
}

/// Build a WAN-tuned `iroh::Endpoint` with role-aware relay selection.
pub async fn bind_iroh_endpoint_with_role(
    identity: &DeviceIdentity,
    local_only_no_relay: bool,
    prefer_custom_relay_first: bool,
) -> Result<Endpoint> {
    let preferred_port = if prefer_custom_relay_first && !local_only_no_relay {
        DEFAULT_IROH_HOST_PORT
    } else {
        0
    };
    let (ep, _) = bind_iroh_endpoint_with_port(
        identity,
        local_only_no_relay,
        prefer_custom_relay_first,
        preferred_port,
    )
    .await?;
    Ok(ep)
}

/// Shared by production endpoints and the local relay benchmark.
pub fn wan_quic_config() -> Result<QuicTransportConfig> {
    let idle_timeout = Duration::from_secs(12)
        .try_into()
        .map_err(|e| OpenUUError::Wan(format!("idle timeout invalid: {e}")))?;

    Ok(QuicTransportConfig::builder()
        .initial_mtu(1200)
        .min_mtu(1200)
        // Noq also derives the UDP punch retransmission timer from this
        // estimate. With 40 ms all nine probes are exhausted in ~512 ms,
        // sometimes before the peer receives the request over a busy relay.
        // Cover ~1.54 s without adding probes or delaying the first one.
        .initial_rtt(Duration::from_millis(120))
        .keep_alive_interval(Duration::from_secs(3))
        .max_idle_timeout(Some(idle_timeout))
        // Iroh uses this window for both relay and direct paths. At high
        // RTT it must cover the bandwidth-delay product of a healthy path.
        .stream_receive_window(VarInt::from_u32(512 * 1024))
        .receive_window(VarInt::from_u32(1536 * 1024))
        .send_window(384 * 1024)
        .build())
}

/// Build a WAN-tuned `iroh::Endpoint` with concurrent domestic STUN NAT-mapping discovery,
/// deterministic UDP port binding (enabling `Qad4LocalPort`, clean UPnP renewals, and firewall rules),
/// and role-aware Cloudflare/VPS relay selection.
pub async fn bind_iroh_endpoint_with_port(
    identity: &DeviceIdentity,
    local_only_no_relay: bool,
    prefer_custom_relay_first: bool,
    preferred_port: u16,
) -> Result<(Endpoint, StunProbeOutcome)> {
    init_crypto();

    let quic_cfg = wan_quic_config()?;
    let custom_relays = parse_custom_relay_urls(&identity.wan_config.relay_url);
    let relay_token = identity.wan_config.relay_auth_token.trim();

    let loopback_only = loopback_only_relays(&custom_relays);
    let probe = || {
        probe_native_route(
            identity.wan_config.allow_direct_interface,
            preferred_port,
            stun::DIAL_GRACE,
        )
    };
    let ((mut source, mut stun_outcome), healthy_custom_cfgs) =
        if local_only_no_relay || loopback_only {
            (
                (Ipv4Addr::UNSPECIFIED, StunProbeOutcome::default()),
                Vec::new(),
            )
        } else if !custom_relays.is_empty() && prefer_custom_relay_first {
            tokio::join!(
                probe(),
                probe_reachable_relay_configs(
                    &custom_relays,
                    identity.wan_config.allow_insecure_tls,
                    relay_token,
                )
            )
        } else {
            (probe().await, Vec::new())
        };

    let relay_mode = if local_only_no_relay || custom_relays.is_empty() {
        RelayMode::Disabled
    } else if !healthy_custom_cfgs.is_empty() {
        RelayMode::Custom(RelayMap::from_iter(healthy_custom_cfgs))
    } else {
        // Keep the configured relays available when /ping fails so Iroh can
        // connect as soon as one recovers.
        RelayMode::Custom(RelayMap::from_iter(
            custom_relays
                .into_iter()
                .map(|url| build_relay_config(url, None, relay_token)),
        ))
    };

    let make_base_builder = |quic_cfg: QuicTransportConfig| -> iroh::endpoint::Builder {
        let mut builder = Endpoint::builder(presets::Minimal)
            .clear_address_lookup()
            .relay_mode(relay_mode.clone());

        if identity.wan_config.allow_insecure_tls {
            builder = builder.ca_tls_config(CaTlsConfig::custom_server_cert_verifier(Arc::new(
                |_provider| Ok(Arc::new(InsecureRelayTlsVerifier)),
            )));
        }

        builder
            .secret_key(identity.iroh_secret.clone())
            .alpns(vec![ALPN_OPENUU.to_vec()])
            .transport_config(quic_cfg)
    };

    // Only publish mappings on the source tuple that was actually probed.
    // A physical address may disappear while DNS or relay checks are pending.
    while !local_only_no_relay && stun_outcome.bound_v4_port != 0 {
        if let Some(ep) =
            try_probed_binding(make_base_builder(quic_cfg.clone()), source, &stun_outcome).await
        {
            return Ok((ep, stun_outcome));
        }
        if source.is_unspecified() {
            break;
        }
        source = Ipv4Addr::UNSPECIFIED;
        stun_outcome = probe_stun_nat_mapping(preferred_port).await;
    }

    // Fallback: OS-assigned random port if `bound_v4_port` lost a sub-millisecond bind race
    let endpoint = make_base_builder(quic_cfg)
        .bind()
        .await
        .map_err(|e| OpenUUError::Wan(format!("iroh endpoint bind failed: {e}")))?;

    Ok((endpoint, StunProbeOutcome::default()))
}

async fn try_probed_binding(
    builder: iroh::endpoint::Builder,
    source: Ipv4Addr,
    stun: &StunProbeOutcome,
) -> Option<Endpoint> {
    let v4 = SocketAddrV4::new(source, stun.bound_v4_port);
    let v6 = SocketAddrV6::new(
        Ipv6Addr::UNSPECIFIED,
        pick_available_v6_port(v4.port()),
        0,
        0,
    );
    let mut builder = builder
        .bind_addr_with_opts(SocketAddr::V4(v4), BindOpts::default())
        .ok()?
        .bind_addr_with_opts(
            SocketAddr::V6(v6),
            BindOpts::default().set_is_required(false),
        )
        .ok()?;
    for &ext in &stun.external_addrs {
        builder = builder.external_addr(ext);
    }
    let endpoint = builder.bind().await.ok()?;
    if !endpoint.bound_sockets().contains(&SocketAddr::V4(v4)) {
        endpoint.close().await;
        return None;
    }
    Some(endpoint)
}

/// Inspects the currently selected network path on an active `iroh` connection.
pub fn inspect_iroh_connection(conn: &iroh::endpoint::Connection) -> LinkTelemetry {
    let paths = conn.paths();
    let selected = paths
        .iter()
        .find(|p| p.is_selected())
        .or_else(|| paths.iter().next());

    if let Some(p) = selected {
        let rtt_ms = p.rtt().as_millis().min(9999) as u32;
        let addr_str = format!("{:?}", p.remote_addr());
        if p.is_relay() {
            return LinkTelemetry {
                link_transport: LinkTransport::Iroh,
                mode: LinkMode::WanRelay,
                rtt_ms,
                remote_addr: addr_str,
                physical_lan: false,
            };
        }
        if let TransportAddr::Ip(sa) = p.remote_addr() {
            let mode = if is_lan_or_private_ip(sa.ip()) {
                LinkMode::Lan
            } else {
                LinkMode::WanDirect
            };
            let physical_lan = mode == LinkMode::Lan && is_verified_physical_lan_peer(sa.ip());
            return LinkTelemetry {
                link_transport: LinkTransport::Iroh,
                mode,
                rtt_ms,
                remote_addr: sa.to_string(),
                physical_lan,
            };
        }
        return LinkTelemetry {
            link_transport: LinkTransport::Iroh,
            mode: LinkMode::WanDirect,
            rtt_ms,
            remote_addr: addr_str,
            physical_lan: false,
        };
    }

    LinkTelemetry {
        link_transport: LinkTransport::Unknown,
        mode: LinkMode::WanRelay,
        rtt_ms: 0,
        remote_addr: conn.remote_id().to_string(),
        physical_lan: false,
    }
}

// ============================================================================
// Brute-force PIN / Password Rate Limiter
// ============================================================================

struct FailureWindow {
    failures: u32,
    first_failure_at: Instant,
    locked_until: Option<Instant>,
}

/// Protects WAN/LAN Host against brute-force PIN guessing:
/// - Max 5 failed attempts within 10 minutes per peer key/IP -> 10-minute lockout.
/// - Max 15 failed attempts within 10 minutes host-wide across all identities -> 10-minute global
///   lockout for untrusted PIN attempts (blocks attackers rotating random iroh EndpointIds, #22).
#[derive(Default, Clone)]
pub struct PinRateLimiter {
    entries: Arc<Mutex<HashMap<String, FailureWindow>>>,
    global: Arc<Mutex<Option<FailureWindow>>>,
}

impl PinRateLimiter {
    const MAX_FAILURES: u32 = 5;
    const GLOBAL_MAX_FAILURES: u32 = 15;
    const WINDOW: Duration = Duration::from_secs(600);
    const LOCKOUT: Duration = Duration::from_secs(600);

    pub fn check_allowed(&self, source_key: &str) -> std::result::Result<(), u64> {
        let Ok(mut guard) = self.entries.lock() else {
            return Ok(());
        };
        let now = Instant::now();
        if let Some(entry) = guard.get_mut(source_key) {
            if let Some(until) = entry.locked_until {
                if now < until {
                    return Err((until - now).as_secs().max(1));
                }
                guard.remove(source_key);
            } else if now.duration_since(entry.first_failure_at) > Self::WINDOW {
                guard.remove(source_key);
            }
        }
        Ok(())
    }

    pub fn check_global_allowed(&self) -> std::result::Result<(), u64> {
        let Ok(mut g) = self.global.lock() else {
            return Ok(());
        };
        let now = Instant::now();
        if let Some(entry) = g.as_mut() {
            if let Some(until) = entry.locked_until {
                if now < until {
                    return Err((until - now).as_secs().max(1));
                }
                *g = None;
            } else if now.duration_since(entry.first_failure_at) > Self::WINDOW {
                *g = None;
            }
        }
        Ok(())
    }

    pub fn record_failure(&self, source_key: &str) -> (u32, Option<u64>) {
        let now = Instant::now();
        let mut locked: Option<u64> = None;
        let mut peer_failures = 1u32;

        if let Ok(mut guard) = self.entries.lock() {
            if guard.len() > 512 {
                guard.retain(|_, v| {
                    v.locked_until.map(|u| now < u).unwrap_or(false)
                        || now.duration_since(v.first_failure_at) <= Self::WINDOW
                });
            }
            let entry = guard
                .entry(source_key.to_string())
                .or_insert(FailureWindow {
                    failures: 0,
                    first_failure_at: now,
                    locked_until: None,
                });
            if now.duration_since(entry.first_failure_at) > Self::WINDOW {
                entry.failures = 0;
                entry.first_failure_at = now;
                entry.locked_until = None;
            }
            entry.failures += 1;
            peer_failures = entry.failures;
            if entry.failures >= Self::MAX_FAILURES {
                let until = now + Self::LOCKOUT;
                entry.locked_until = Some(until);
                locked = Some(Self::LOCKOUT.as_secs());
            }
        }

        if let Ok(mut g) = self.global.lock() {
            let entry = g.get_or_insert(FailureWindow {
                failures: 0,
                first_failure_at: now,
                locked_until: None,
            });
            if now.duration_since(entry.first_failure_at) > Self::WINDOW {
                entry.failures = 0;
                entry.first_failure_at = now;
                entry.locked_until = None;
            }
            entry.failures += 1;
            if entry.failures >= Self::GLOBAL_MAX_FAILURES {
                let until = now + Self::LOCKOUT;
                entry.locked_until = Some(until);
                locked = Some(Self::LOCKOUT.as_secs());
            }
        }

        (peer_failures, locked)
    }

    pub fn record_success(&self, source_key: &str) {
        if let Ok(mut guard) = self.entries.lock() {
            guard.remove(source_key);
        }
    }
}

// ============================================================================
// OpenUU Coordination Server Client (9-Digit Device Code Directory)
// ============================================================================

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CoordRegisterReq {
    pub device_code: String,
    pub device_id: String,
    pub device_name: String,
    pub endpoint_id: String,
    pub pubkey_hex: String,
    #[serde(default)]
    pub pin_proof_hex: String,
    pub ticket: String,
    pub timestamp_ms: u64,
    pub signature_hex: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CoordRegisterResp {
    pub ok: bool,
    pub assigned_code: String,
    #[serde(default)]
    pub message: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CoordResolveResp {
    pub found: bool,
    #[serde(default)]
    pub device_code: String,
    #[serde(default)]
    pub device_id: String,
    #[serde(default)]
    pub device_name: String,
    #[serde(default)]
    pub endpoint_id: String,
    #[serde(default)]
    pub ticket: String,
    #[serde(default)]
    pub updated_at_ms: u64,
    #[serde(default)]
    pub online: bool,
    #[serde(default)]
    pub error: String,
    #[serde(default)]
    pub message: String,
}

/// Computes a salted zero-knowledge PIN proof `SHA-256("openuu-pin-proof-v1:{code}:{pin}")`
/// so the coordination server never sees the plaintext PIN and never reveals whether a 9-digit
/// code exists unless the caller also supplies the matching PIN proof.
pub fn compute_pin_proof_hex(device_code: &str, pin: &str) -> String {
    let norm = normalize_device_code(device_code);
    let clean_pin = pin.trim();
    if norm.len() != 9 || clean_pin.is_empty() {
        return String::new();
    }
    let mut hasher = Sha256::new();
    hasher.update(format!("openuu-pin-proof-v1:{norm}:{clean_pin}").as_bytes());
    hex::encode(hasher.finalize())
}

pub fn build_coord_signing_message(
    device_code: &str,
    endpoint_id: &str,
    ticket: &str,
    timestamp_ms: u64,
    pin_proof_hex: &str,
) -> Vec<u8> {
    if pin_proof_hex.is_empty() {
        format!("openuu-coord-v1:{device_code}:{endpoint_id}:{ticket}:{timestamp_ms}").into_bytes()
    } else {
        format!(
            "openuu-coord-v2:{device_code}:{endpoint_id}:{ticket}:{timestamp_ms}:{pin_proof_hex}"
        )
        .into_bytes()
    }
}

fn build_http_client(allow_insecure_tls: bool) -> Result<reqwest::Client> {
    reqwest::Client::builder()
        .timeout(Duration::from_secs(6))
        .connect_timeout(Duration::from_secs(4))
        .danger_accept_invalid_certs(allow_insecure_tls)
        .build()
        .map_err(|e| OpenUUError::Wan(format!("http client init failed: {e}")))
}

pub async fn coord_register_heartbeat(
    coord_url: &str,
    allow_insecure_tls: bool,
    identity: &DeviceIdentity,
    ticket: &str,
    host_pin: Option<&str>,
) -> Result<CoordRegisterResp> {
    let base = coord_url.trim().trim_end_matches('/');
    if base.is_empty() {
        return Err(OpenUUError::Wan("coord_url is empty".into()));
    }
    let client = build_http_client(allow_insecure_tls)?;
    let ts = now_epoch_ms();
    let endpoint_id = identity.endpoint_id_str();
    let pubkey_hex = hex::encode(identity.iroh_secret.public().as_bytes());
    let pin_proof_hex = host_pin
        .map(|p| compute_pin_proof_hex(&identity.device_code, p))
        .unwrap_or_default();
    let msg = build_coord_signing_message(
        &identity.device_code,
        &endpoint_id,
        ticket,
        ts,
        &pin_proof_hex,
    );
    let signature_hex = identity.sign_hex(&msg);

    let req = CoordRegisterReq {
        device_code: identity.device_code.clone(),
        device_id: identity.device_id.clone(),
        device_name: identity.device_name.clone(),
        endpoint_id,
        pubkey_hex,
        pin_proof_hex,
        ticket: ticket.to_string(),
        timestamp_ms: ts,
        signature_hex,
    };

    let url = format!("{base}/v1/register");
    debug!("Registering device code {} with {url}", identity.device_code);
    let resp = client
        .post(&url)
        .json(&req)
        .send()
        .await
        .map_err(|e| OpenUUError::Wan(format!("coord register failed: {e}")))?;

    if !resp.status().is_success() {
        let status = resp.status();
        let body = resp.text().await.unwrap_or_default();
        return Err(OpenUUError::Wan(format!(
            "coord register HTTP {status}: {body}"
        )));
    }

    resp.json::<CoordRegisterResp>()
        .await
        .map_err(|e| OpenUUError::Wan(format!("coord register decode failed: {e}")))
}

pub async fn coord_resolve_code(
    coord_url: &str,
    allow_insecure_tls: bool,
    raw_code: &str,
    pin: &str,
) -> Result<CoordResolveResp> {
    let base = coord_url.trim().trim_end_matches('/');
    if base.is_empty() {
        return Err(OpenUUError::Wan("未配置设备码寻址服务器地址 (coord_url)".into()));
    }
    let code = normalize_device_code(raw_code);
    let pin_proof = compute_pin_proof_hex(&code, pin);
    if code.len() != 9 || pin_proof.is_empty() {
        return Err(OpenUUError::PairingRejected(
            UNIFIED_AUTH_OR_CODE_ERR.into(),
        ));
    }
    let client = build_http_client(allow_insecure_tls)?;
    let url = format!("{base}/v1/resolve/{code}");
    let resp = client
        .get(&url)
        .header("X-OpenUU-Pin-Proof", pin_proof)
        .send()
        .await
        .map_err(|e| OpenUUError::Wan(format!("查询寻址服务失败: {e}")))?;

    match resp.status().as_u16() {
        429 => return Err(OpenUUError::PairingRejected(RATE_LIMIT_ERR.into())),
        401 | 403 | 404 => {
            return Err(OpenUUError::PairingRejected(
                UNIFIED_AUTH_OR_CODE_ERR.into(),
            ))
        }
        s if !(200..300).contains(&s) => {
            return Err(OpenUUError::Wan(format!("寻址服务返回 HTTP {s}")))
        }
        _ => {}
    }

    let parsed = resp
        .json::<CoordResolveResp>()
        .await
        .map_err(|e| OpenUUError::Wan(format!("解析寻址响应失败: {e}")))?;
    if !parsed.found {
        return Err(OpenUUError::PairingRejected(
            UNIFIED_AUTH_OR_CODE_ERR.into(),
        ));
    }
    Ok(parsed)
}

/// Resolves an already-trusted peer by its 256-bit Ed25519 `endpoint_id` (64 hex chars -> 2^256 keyspace,
/// mathematically immune to brute-force enumeration) for passwordless reconnects.
pub async fn coord_resolve_endpoint(
    coord_url: &str,
    allow_insecure_tls: bool,
    endpoint_id: &str,
) -> Result<CoordResolveResp> {
    let base = coord_url.trim().trim_end_matches('/');
    let clean_ep = endpoint_id.trim().to_lowercase();
    if base.is_empty() || clean_ep.len() != 64 {
        return Err(OpenUUError::PairingRejected(
            UNIFIED_AUTH_OR_CODE_ERR.into(),
        ));
    }
    let client = build_http_client(allow_insecure_tls)?;
    let url = format!("{base}/v1/resolve-endpoint/{clean_ep}");
    let resp = client
        .get(&url)
        .send()
        .await
        .map_err(|e| OpenUUError::Wan(format!("查询寻址服务失败: {e}")))?;

    match resp.status().as_u16() {
        429 => return Err(OpenUUError::PairingRejected(RATE_LIMIT_ERR.into())),
        401 | 403 | 404 => {
            return Err(OpenUUError::PairingRejected(
                UNIFIED_AUTH_OR_CODE_ERR.into(),
            ))
        }
        s if !(200..300).contains(&s) => {
            return Err(OpenUUError::Wan(format!("寻址服务返回 HTTP {s}")))
        }
        _ => {}
    }
    resp.json::<CoordResolveResp>()
        .await
        .map_err(|e| OpenUUError::Wan(format!("解析寻址响应失败: {e}")))
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BatchProbeQueryItem {
    pub id: String,
    #[serde(default)]
    pub endpoint_id: String,
    #[serde(default)]
    pub device_code: String,
    #[serde(default)]
    pub pin_proof_hex: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BatchProbeResultItem {
    pub id: String,
    #[serde(default)]
    pub found: bool,
    #[serde(default)]
    pub online: bool,
    #[serde(default)]
    pub device_name: String,
    #[serde(default)]
    pub device_id: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct CoordResolveBatchReq {
    queries: Vec<BatchProbeQueryItem>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct CoordResolveBatchResp {
    #[serde(default)]
    items: Vec<BatchProbeResultItem>,
}

/// Resolves up to 32 saved Device Book entries in a single anti-enumeration HTTP request (`/v1/resolve-batch`),
/// authenticating each item via either 256-bit `endpoint_id` (trusted peer) or salted `pin_proof_hex`.
pub async fn coord_resolve_batch(
    coord_url: &str,
    allow_insecure_tls: bool,
    queries: &[BatchProbeQueryItem],
) -> Result<HashMap<String, BatchProbeResultItem>> {
    let base = coord_url.trim().trim_end_matches('/');
    if base.is_empty() || queries.is_empty() {
        return Ok(HashMap::new());
    }
    let slice: Vec<BatchProbeQueryItem> = queries.iter().take(32).cloned().collect();
    let client = build_http_client(allow_insecure_tls)?;
    let url = format!("{base}/v1/resolve-batch");
    let resp = client
        .post(&url)
        .json(&CoordResolveBatchReq { queries: slice })
        .send()
        .await
        .map_err(|e| OpenUUError::Wan(format!("批量查询寻址服务失败: {e}")))?;

    if !resp.status().is_success() {
        return Ok(HashMap::new());
    }
    let parsed = resp
        .json::<CoordResolveBatchResp>()
        .await
        .map_err(|e| OpenUUError::Wan(format!("解析批量寻址响应失败: {e}")))?;

    let mut out = HashMap::with_capacity(parsed.items.len());
    for item in parsed.items {
        out.insert(item.id.clone(), item);
    }
    Ok(out)
}

impl Default for CoordResolveResp {
    fn default() -> Self {
        Self {
            found: false,
            device_code: String::new(),
            device_id: String::new(),
            device_name: String::new(),
            endpoint_id: String::new(),
            ticket: String::new(),
            updated_at_ms: 0,
            online: false,
            error: String::new(),
            message: String::new(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn isolated_relays_do_not_trigger_public_probes() {
        let local = parse_custom_relay_urls("http://127.0.0.1 http://[::1] http://localhost");
        assert_eq!(local.len(), 3);
        assert!(loopback_only_relays(&local));
        assert!(!loopback_only_relays(&[]));
        let mixed = parse_custom_relay_urls("http://localhost https://relay.example.net");
        assert!(!loopback_only_relays(&mixed));
    }

    #[tokio::test]
    async fn legacy_wan_config_does_not_enable_public_relay_or_lookup() {
        let mut identity = DeviceIdentity::ephemeral("Test-Mac").unwrap();
        identity.wan_config = serde_json::from_str(
            r#"{"coord_url":"","relay_url":"","enable_public_fallback":true}"#,
        )
        .unwrap();
        let endpoint = bind_iroh_endpoint_with_role(&identity, false, true).await.unwrap();
        let public_relay = "https://usw1-1.relay.n0.iroh.link./".parse().unwrap();
        assert!(endpoint.remove_relay(&public_relay).await.is_none());
        assert!(endpoint.address_lookup().unwrap().is_empty());
        endpoint.close().await;

        identity.wan_config.relay_url = "https://127.0.0.1:1".into();
        let endpoint = bind_iroh_endpoint_with_role(&identity, false, true).await.unwrap();
        let configured_relay = "https://127.0.0.1:1".parse().unwrap();
        assert!(endpoint.remove_relay(&configured_relay).await.is_some());
        assert!(endpoint.remove_relay(&public_relay).await.is_none());
        assert!(endpoint.address_lookup().unwrap().is_empty());
        endpoint.close().await;
    }

    #[tokio::test]
    async fn probe_route_requires_a_usable_mapping_and_keeps_only_its_port() {
        let first = Ipv4Addr::new(192, 168, 1, 2);
        let second = Ipv4Addr::new(192, 168, 2, 3);
        let (ip, stun) = probe_route(vec![first, second], move |ip| async move {
            assert!(!ip.is_unspecified());
            let mut result = StunProbeOutcome {
                bound_v4_port: 43100,
                servers_responded: 1,
                ..Default::default()
            };
            if ip == second {
                result.bound_v4_port = 43200;
                result
                    .external_addrs
                    .push("113.88.70.225:49000".parse().unwrap());
            }
            result
        })
        .await;
        assert_eq!(ip, second);
        assert_eq!(stun.bound_v4_port, 43200);
    }

    #[tokio::test]
    async fn probe_route_timeout_releases_socket_before_system_fallback() {
        let local = Ipv4Addr::LOCALHOST;
        let port = bind_probe(local, 0)
            .await
            .unwrap()
            .local_addr()
            .unwrap()
            .port();
        let (ip, stun) = probe_route(vec![local], move |ip| async move {
            let socket = tokio::net::UdpSocket::bind((ip, port)).await.unwrap();
            if !ip.is_unspecified() {
                std::future::pending::<()>().await;
            }
            StunProbeOutcome {
                bound_v4_port: socket.local_addr().unwrap().port(),
                ..Default::default()
            }
        })
        .await;
        assert!(ip.is_unspecified());
        assert_eq!(stun.bound_v4_port, port);
    }

    #[test]
    fn incomplete_stun_samples_do_not_determine_nat_type() {
        let mut outcome = StunProbeOutcome {
            bound_v4_port: 39482,
            ..Default::default()
        };
        assert_eq!(outcome.nat_type_code(), "unknown");
        outcome.servers_queried = 1;
        assert_eq!(outcome.nat_type_code(), "unknown");
        outcome.servers_queried = 2;
        assert_eq!(outcome.nat_type_code(), "udp_blocked");
        outcome
            .external_addrs
            .push("113.108.12.34:5050".parse().unwrap());
        outcome.servers_responded = 1;
        assert_eq!(outcome.nat_type_code(), "unknown");
        outcome.servers_responded = 2;
        assert_eq!(outcome.nat_type_code(), "cone");
        outcome.symmetric_nat = true;
        assert_eq!(outcome.nat_type_code(), "symmetric");
    }

    #[test]
    fn overlay_addresses_stay_out_of_public_tickets() {
        for ip in ["100.64.0.1", "100.127.255.254", "::ffff:100.65.0.1"] {
            assert!(is_unusable_direct_ip(ip.parse().unwrap()));
        }
        for ip in ["100.63.255.254", "100.128.0.1"] {
            assert!(!is_unusable_direct_ip(ip.parse().unwrap()));
        }
    }

    #[test]
    fn public_quic_keeps_both_families_and_preserves_iroh_mapping_ports() {
        let id = DeviceIdentity::ephemeral("two-families").unwrap();
        let mut ticket = OpenUUTicket {
            v: 1,
            endpoint_id: id.endpoint_id_str(),
            device_id: id.device_id,
            device_name: id.device_name,
            device_code: id.device_code,
            relay_urls: vec![],
            direct_addrs: [
                "203.0.113.1:1",
                "198.18.0.1:2",
                "10.1.1.1:3",
                "[::1]:4",
                "[240e:390::1]:5050",
                "[240e:390::2]:5051",
                "203.113.0.2:5052",
                "203.113.0.2:5053",
                "[::ffff:203.113.0.2]:5054",
            ]
            .map(|a| a.parse().unwrap())
            .to_vec(),
            lan_quic_port: 39481,
            cert_fingerprint: id.cert_fingerprint,
        };
        let direct = |s: &str| s.parse::<SocketAddr>().unwrap();
        let v4 = direct("203.113.0.2:39481");
        let v6 = direct("[240e:390::1]:39481");
        assert_eq!(ticket.public_quic_candidates(), vec![v6, v4]);
        let addr = ticket.to_endpoint_addr(&[]).unwrap();
        for sa in &ticket.direct_addrs[4..8] {
            assert!(addr.ip_addrs().any(|a| a == sa));
        }
        ticket
            .direct_addrs
            .retain(|a| a.ip().to_canonical().is_ipv4());
        assert_eq!(ticket.public_quic_candidates(), vec![v4]);
        ticket.direct_addrs.push(direct("113.108.12.34:21"));
        assert_eq!(
            ticket.public_quic_candidates(),
            vec![v4, direct("113.108.12.34:39481")]
        );
        ticket.direct_addrs.push(v6);
        assert_eq!(ticket.public_quic_candidates(), vec![v6, v4]);
        ticket.lan_quic_port = 0;
        assert!(ticket.public_quic_candidates().is_empty());
    }

    #[test]
    fn ticket_roundtrip_and_ipv6_priority() {
        let mut addrs: Vec<SocketAddr> = vec![
            "192.168.1.25:39481".parse().unwrap(),
            "127.0.0.1:39481".parse().unwrap(),
            "[240e:390:1234::88]:51234".parse().unwrap(),
            "113.108.12.34:51234".parse().unwrap(),
        ];
        addrs.sort_by_key(|a| addr_priority(a.ip()));
        // Global IPv6 must come first, then public IPv4, then private LAN, then loopback
        assert!(addrs[0].is_ipv6());
        assert_eq!(addrs[1], "113.108.12.34:51234".parse().unwrap());
        assert_eq!(addrs[2], "192.168.1.25:39481".parse().unwrap());
        assert_eq!(addrs[3], "127.0.0.1:39481".parse().unwrap());

        let id = DeviceIdentity::ephemeral("Test-Mac").unwrap();
        let ticket = OpenUUTicket {
            v: 1,
            endpoint_id: id.endpoint_id_str(),
            device_id: id.device_id.clone(),
            device_name: id.device_name.clone(),
            device_code: id.device_code.clone(),
            relay_urls: vec!["https://relay-hk.example.com.".to_string()],
            direct_addrs: addrs,
            lan_quic_port: 39481,
            cert_fingerprint: id.cert_fingerprint.clone(),
        };
        let encoded = ticket.encode().unwrap();
        assert!(encoded.starts_with(TICKET_PREFIX));
        let decoded = OpenUUTicket::decode(&encoded).unwrap();
        assert_eq!(decoded.endpoint_id, ticket.endpoint_id);
        assert_eq!(decoded.device_code, ticket.device_code);
        assert_eq!(decoded.cert_fingerprint, id.cert_fingerprint);
        assert_eq!(decoded.direct_addrs.len(), 4);
    }

    #[test]
    fn pin_rate_limiter_locks_after_five_failures() {
        let limiter = PinRateLimiter::default();
        for i in 1..=4 {
            assert!(limiter.check_allowed("peer-a").is_ok());
            let (count, lock) = limiter.record_failure("peer-a");
            assert_eq!(count, i);
            assert!(lock.is_none());
        }
        let (count, lock) = limiter.record_failure("peer-a");
        assert_eq!(count, 5);
        assert!(lock.is_some());
        assert!(limiter.check_allowed("peer-a").is_err());
        // Different peer is unaffected
        assert!(limiter.check_allowed("peer-b").is_ok());
    }

    #[test]
    fn ticket_filters_fake_ip_and_preserves_active_home_relay() {
        let id = DeviceIdentity::ephemeral("Test-Mac").unwrap();
        let extra = parse_custom_relay_urls("https://openuu-relay.1kb.ren/");
        let ticket = OpenUUTicket {
            v: 1,
            endpoint_id: id.endpoint_id_str(),
            device_id: id.device_id.clone(),
            device_name: id.device_name.clone(),
            device_code: id.device_code.clone(),
            relay_urls: vec!["https://usw1-1.relay.n0.iroh.link./".to_string()],
            direct_addrs: vec![
                "198.18.0.1:51118".parse().unwrap(),
                "198.19.12.3:51118".parse().unwrap(),
                "[fdfe:dcba:9876::1]:51118".parse().unwrap(),
                "[fd7a:115c:a1e0::5]:51118".parse().unwrap(),
                "113.88.70.225:17840".parse().unwrap(),
                "192.168.68.77:51118".parse().unwrap(),
            ],
            lan_quic_port: 39481,
            cert_fingerprint: String::new(),
        };

        let ep_addr = ticket.to_endpoint_addr(&extra).unwrap();
        let relays: Vec<String> = ep_addr.relay_urls().map(|u| u.to_string()).collect();
        // Must NOT inject client's extra relay when ticket already specifies the Host's active home relay
        assert_eq!(relays, vec!["https://usw1-1.relay.n0.iroh.link./"]);

        let ips: Vec<SocketAddr> = ep_addr.ip_addrs().copied().collect();
        assert!(!ips.iter().any(|sa| sa.ip().to_string().starts_with("198.18.")));
        assert!(!ips.iter().any(|sa| sa.ip().to_string().starts_with("198.19.")));
        assert!(!ips.iter().any(|sa| sa.ip().is_ipv6())); // Clash/Tailscale ULA IPv6 filtered out
        assert!(ips.contains(&"113.88.70.225:17840".parse().unwrap()));
        assert!(ips.contains(&"192.168.68.77:51118".parse().unwrap()));

        // When ticket has no relay_urls, client extra_relays acts as fallback
        let mut no_relay_ticket = ticket;
        no_relay_ticket.relay_urls.clear();
        let ep_fallback = no_relay_ticket.to_endpoint_addr(&extra).unwrap();
        let fallback_relays: Vec<String> = ep_fallback.relay_urls().map(|u| u.to_string()).collect();
        assert_eq!(fallback_relays, vec!["https://openuu-relay.1kb.ren/"]);
    }

    #[test]
    fn stun_rfc5389_xor_mapped_ipv4_and_ipv6_parsing() {
        let tx_id: [u8; 12] = [
            0xb7, 0xe7, 0xa7, 0x01, 0xbc, 0x34, 0xd6, 0x86, 0xfa, 0x87, 0xdf, 0xae,
        ];
        let req = build_stun_binding_request(&tx_id);
        assert_eq!(&req[0..4], &[0x00, 0x01, 0x00, 0x00]);
        assert_eq!(&req[4..8], &[0x21, 0x12, 0xa4, 0x42]);
        assert_eq!(&req[8..20], &tx_id);

        // RFC 5769 IPv4 test vector: 192.0.2.1:32853 -> X-Port = 0xa147, X-Address = 0xe112a643
        let mut resp_v4 = Vec::new();
        resp_v4.extend_from_slice(&[0x01, 0x01, 0x00, 0x0c]); // Binding Success, len=12
        resp_v4.extend_from_slice(&[0x21, 0x12, 0xa4, 0x42]);
        resp_v4.extend_from_slice(&tx_id);
        resp_v4.extend_from_slice(&[0x00, 0x20, 0x00, 0x08]); // XOR-MAPPED-ADDRESS, len=8
        resp_v4.extend_from_slice(&[0x00, 0x01, 0xa1, 0x47, 0xe1, 0x12, 0xa6, 0x43]);

        let parsed_v4 = parse_stun_binding_response(&resp_v4, &tx_id).unwrap();
        assert_eq!(parsed_v4, "192.0.2.1:32853".parse().unwrap());

        // Mismatched transaction ID must be rejected
        let mut bad_tx = tx_id;
        bad_tx[0] ^= 0xff;
        assert!(parse_stun_binding_response(&resp_v4, &bad_tx).is_none());

        // Legacy 0x8020 XOR-MAPPED-ADDRESS (common on domestic CN STUN servers)
        let mut resp_legacy = resp_v4.clone();
        resp_legacy[20] = 0x80;
        resp_legacy[21] = 0x20;
        assert_eq!(
            parse_stun_binding_response(&resp_legacy, &tx_id).unwrap(),
            "192.0.2.1:32853".parse().unwrap()
        );

        // RFC 5769 IPv6 test vector: [2001:db8:1234:5678:11:2233:4455:6677]:32853
        let mut resp_v6 = Vec::new();
        resp_v6.extend_from_slice(&[0x01, 0x01, 0x00, 0x18]); // Binding Success, len=24
        resp_v6.extend_from_slice(&[0x21, 0x12, 0xa4, 0x42]);
        resp_v6.extend_from_slice(&tx_id);
        resp_v6.extend_from_slice(&[0x00, 0x20, 0x00, 0x14]); // XOR-MAPPED-ADDRESS, len=20
        resp_v6.extend_from_slice(&[
            0x00, 0x02, 0xa1, 0x47, 0x01, 0x13, 0xa9, 0xfa, 0xa5, 0xd3, 0xf1, 0x79, 0xbc, 0x25,
            0xf4, 0xb5, 0xbe, 0xd2, 0xb9, 0xd9,
        ]);
        let parsed_v6 = parse_stun_binding_response(&resp_v6, &tx_id).unwrap();
        assert_eq!(
            parsed_v6,
            "[2001:db8:1234:5678:11:2233:4455:6677]:32853"
                .parse()
                .unwrap()
        );
    }

    #[test]
    fn cloudflare_tunnel_relay_disables_doomed_qad_while_direct_vps_keeps_qad() {
        let cf_url = RelayUrl::from_str("https://openuu-relay.1kb.ren/").unwrap();
        let cf_cfg = build_relay_config(cf_url, None, "tok123");
        assert!(cf_cfg.quic.is_none());
        assert_eq!(cf_cfg.auth_token.as_deref(), Some("tok123"));

        let hk_vps_url = RelayUrl::from_str("https://relay-hk.myserver.com/").unwrap();
        let hk_cfg = build_relay_config(hk_vps_url.clone(), None, "tok123");
        assert!(hk_cfg.quic.is_some());

        let mut cf_headers = reqwest::header::HeaderMap::new();
        cf_headers.insert("cf-ray", "8abc123456-HKG".parse().unwrap());
        let proxied_cfg = build_relay_config(hk_vps_url, Some(&cf_headers), "");
        assert!(proxied_cfg.quic.is_none());
    }

    #[tokio::test]
    async fn iroh_external_addr_injection_surfaces_public_ipv4_in_ticket_without_qad() {
        init_crypto();
        let id = DeviceIdentity::ephemeral("CF-Tunnel-Host").unwrap();
        let injected_pub_v4: SocketAddr = "113.108.55.66:39482".parse().unwrap();

        let ep = Endpoint::builder(presets::Minimal)
            .clear_address_lookup()
            .relay_mode(RelayMode::Disabled)
            .secret_key(id.iroh_secret.clone())
            .alpns(vec![ALPN_OPENUU.to_vec()])
            .external_addr(injected_pub_v4)
            .bind()
            .await
            .unwrap();

        let ticket = OpenUUTicket::from_endpoint(&ep, &id, 39481);
        assert!(
            ticket.direct_addrs.contains(&injected_pub_v4),
            "injected STUN external IPv4 must appear in OpenUUTicket even when QAD is unavailable: {:?}",
            ticket.direct_addrs
        );
        assert_eq!(ticket.cert_fingerprint, id.cert_fingerprint);
        let cand = ticket.analyze_candidates();
        assert!(cand.has_public_ipv4);
        assert_eq!(cand.nat_type_hint, "cone");
        ep.close().await;
    }

    #[test]
    fn ticket_candidate_analysis_distinguishes_cone_symmetric_and_ipv6() {
        let id = DeviceIdentity::ephemeral("Diag-Host").unwrap();
        let sym_ticket = OpenUUTicket {
            v: 1,
            endpoint_id: id.endpoint_id_str(),
            device_id: id.device_id.clone(),
            device_name: id.device_name.clone(),
            device_code: id.device_code.clone(),
            relay_urls: vec!["https://openuu-relay.1kb.ren/".to_string()],
            direct_addrs: vec![
                "113.108.55.66:51001".parse().unwrap(),
                "113.108.55.66:51002".parse().unwrap(),
                "113.108.55.66:39482".parse().unwrap(),
                "192.168.1.10:39482".parse().unwrap(),
            ],
            lan_quic_port: 39481,
            cert_fingerprint: String::new(),
        };
        let sym = sym_ticket.analyze_candidates();
        assert!(!sym.has_global_ipv6);
        assert!(sym.has_public_ipv4);
        assert_eq!(sym.nat_type_hint, "symmetric");

        let blocked_v6_ticket = OpenUUTicket {
            direct_addrs: vec![
                "[240e:390:1234::88]:39482".parse().unwrap(),
                "192.168.1.10:39482".parse().unwrap(),
            ],
            ..sym_ticket
        };
        let v6_only = blocked_v6_ticket.analyze_candidates();
        assert!(v6_only.has_global_ipv6);
        assert!(!v6_only.has_public_ipv4);
        assert_eq!(v6_only.nat_type_hint, "udp_blocked");
    }

    #[test]
    fn physical_lan_verifier_rejects_vpn_cgnat_fakeip_and_wan() {
        // Virtual / VPN adapter detection
        for virt in [
            "utun4",
            "tun0",
            "tap0",
            "wintun",
            "wg0",
            "WireGuard Tunnel",
            "Tailscale",
            "zt789abc",
            "ZeroTier One",
            "Clash",
            "Mihomo-TUN",
            "docker0",
            "veth12a",
            "vmnet8",
        ] {
            assert!(
                is_virtual_or_vpn_iface_name(virt),
                "expected virtual/VPN adapter: {virt}"
            );
        }
        for phys in ["en0", "en1", "wlan0", "eth0", "rndis0", "ap0", "Ethernet", "Wi-Fi"] {
            assert!(
                !is_virtual_or_vpn_iface_name(phys),
                "expected physical adapter: {phys}"
            );
        }

        // Loopback is always local machine
        assert!(is_verified_physical_lan_peer("127.0.0.1".parse().unwrap()));
        assert!(is_verified_physical_lan_peer("::1".parse().unwrap()));

        // Reject public IPv4, public Global Unicast IPv6, Tailscale CGNAT/ULA, Clash Fake-IP/IPv6
        for non_lan in [
            "8.8.8.8",
            "113.108.55.66",
            "100.64.1.25",
            "100.100.100.100",
            "198.18.0.2",
            "198.19.12.34",
            "240e:390:1234::88",
            "fd7a:115c:a1e0::1234",
            "fdfe:dcba:9876::1",
        ] {
            assert!(
                !is_verified_physical_lan_peer(non_lan.parse().unwrap()),
                "must reject non-physical-LAN IP: {non_lan}"
            );
        }
    }
}
