//! OpenUU Experimental WebAssembly Client Core (`openuu-web`).
//!
//! Runs inside modern web browsers (`wasm32-unknown-unknown`) to provide:
//! 1. Zero-extra-server `iroh` WebSocket-relay signaling & automatic NAT4 fallback directly
//!    compatible with existing OpenUU Hosts (`ALPN = "openuu/1"`, Ed25519 TLS 1.3 + PIN auth).
//! 2. Exact Protobuf v3 (`proto/openuu.proto`) control encoding/decoding shared by BOTH the
//!    `iroh` control stream and browser WebRTC P2P DataChannels (`openuu-ctrl` / `openuu-media`).
//! 3. Binary `VideoFrame` / `AudioFrame` header parsing & `StreamType::Blob` drag-drop uploads.

use std::cell::RefCell;
use std::rc::Rc;
use std::str::FromStr;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;

use base64::engine::general_purpose::{STANDARD as BASE64_STD, URL_SAFE_NO_PAD};
use base64::Engine;
use bytes::{Buf, BufMut, BytesMut};
use iroh::endpoint::{presets, QuicTransportConfig, VarInt};
use iroh::{
    Endpoint, EndpointAddr, PublicKey, RelayConfig, RelayMap, RelayMode, RelayUrl, SecretKey,
    TransportAddr,
};
use js_sys::{Function, Object, Reflect, Uint8Array};
use prost::Message;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use tokio::sync::mpsc;
use wasm_bindgen::prelude::*;
use wasm_bindgen_futures::spawn_local;

pub mod pb {
    include!(concat!(env!("OUT_DIR"), "/openuu.v1.rs"));
}

#[path = "../../openuu-core/src/transport/delivery.rs"]
mod delivery;
mod quic_crypto;

const ALPN_OPENUU: &[u8] = b"openuu/1";
const PROTOCOL_VERSION: u32 = 1;
const TICKET_PREFIX: &str = "openuu://";
const MAX_CONTROL_FRAME_LEN: usize = 16 * 1024 * 1024;
const MAX_VIDEO_FRAME_LEN: usize = 16 * 1024 * 1024;
const MAX_AUDIO_FRAME_LEN: usize = 65_535;
const VIDEO_HEADER_LEN: usize = 23;
const AUDIO_HEADER_LEN: usize = 18;

const STREAM_VIDEO: u8 = 0x01;
const STREAM_AUDIO: u8 = 0x02;
const STREAM_BLOB: u8 = 0x03;

#[wasm_bindgen(start)]
pub fn wasm_init() {
    console_error_panic_hook::set_once();
}

fn js_err(msg: impl Into<String>) -> JsValue {
    JsValue::from_str(&msg.into())
}

fn normalize_device_code(raw: &str) -> String {
    raw.chars().filter(|c| c.is_ascii_digit()).collect()
}

/// Computes the salted zero-knowledge PIN proof `SHA-256("openuu-pin-proof-v1:{code}:{pin}")`
/// expected by `openuu.1kb.ren/v1/resolve/{code}` (`X-OpenUU-Pin-Proof` header).
#[wasm_bindgen]
pub fn compute_pin_proof(device_code: &str, pin: &str) -> String {
    let norm = normalize_device_code(device_code);
    let clean_pin = pin.trim();
    if norm.len() != 9 || clean_pin.is_empty() {
        return String::new();
    }
    let mut hasher = Sha256::new();
    hasher.update(format!("openuu-pin-proof-v1:{norm}:{clean_pin}").as_bytes());
    hex::encode(hasher.finalize())
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct OpenUUTicket {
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
    pub direct_addrs: Vec<String>,
    #[serde(default)]
    pub lan_quic_port: u16,
    #[serde(default)]
    pub cert_fingerprint: String,
}

/// Decodes an `openuu://...` shareable ticket string into JSON.
#[wasm_bindgen]
pub fn decode_ticket_json(raw_ticket: &str) -> Result<String, JsValue> {
    let trimmed = raw_ticket.trim();
    let body = trimmed
        .strip_prefix(TICKET_PREFIX)
        .unwrap_or(trimmed)
        .trim();
    let bytes = URL_SAFE_NO_PAD
        .decode(body)
        .map_err(|e| js_err(format!("invalid ticket base64: {e}")))?;
    let ticket: OpenUUTicket = serde_json::from_slice(&bytes)
        .map_err(|e| js_err(format!("invalid ticket payload: {e}")))?;
    serde_json::to_string(&ticket).map_err(|e| js_err(e.to_string()))
}

/// Generates a fresh 32-byte Ed25519 secret key (hex-encoded) for persistent browser identity.
#[wasm_bindgen]
pub fn generate_secret_key_hex() -> String {
    let mut seed = [0u8; 32];
    let _ = getrandom::fill(&mut seed);
    let sk = SecretKey::from_bytes(&seed);
    hex::encode(sk.to_bytes())
}

/// Derives the 64-hex-char `EndpointId` (Ed25519 public key) from a hex-encoded 32-byte secret key.
#[wasm_bindgen]
pub fn public_endpoint_id_from_secret(secret_hex: &str) -> Result<String, JsValue> {
    let raw = hex::decode(secret_hex.trim())
        .map_err(|e| js_err(format!("invalid secret key hex: {e}")))?;
    let arr: [u8; 32] = raw
        .try_into()
        .map_err(|_| js_err("secret key must be 32 bytes"))?;
    let sk = SecretKey::from_bytes(&arr);
    Ok(sk.public().to_string())
}

// ============================================================================
// JSON <-> Protobuf ControlEnvelope Codec (Shared by Iroh & WebRTC DataChannels)
// ============================================================================

#[derive(Debug, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
enum OutgoingControlCmd {
    ListAppsReq {
        #[serde(default)]
        include_installed: bool,
    },
    StartSession {
        bundle_id: String,
        #[serde(default)]
        window_id: u32,
        #[serde(default = "default_fps")]
        max_fps: u32,
        #[serde(default = "default_codec")]
        codec: u32,
    },
    StopSession {
        window_id: u32,
    },
    ResizeWindow {
        window_id: u32,
        width: f32,
        height: f32,
    },
    FocusWindow {
        window_id: u32,
    },
    RequestKeyframe {
        window_id: u32,
    },
    AudioControl {
        enabled: bool,
        mute_host: bool,
    },
    StreamQuality {
        quality_mode: u32,
        #[serde(default)]
        max_long_edge: u32,
        #[serde(default)]
        max_fps: u32,
        #[serde(default)]
        max_bitrate_kbps: u32,
        #[serde(default)]
        prefer_hevc: bool,
        #[serde(default)]
        hevc_unsupported: bool,
    },
    Mouse {
        window_id: u32,
        x: f32,
        y: f32,
        event_type: i32,
        #[serde(default)]
        button: u32,
        #[serde(default)]
        click_count: u32,
        #[serde(default)]
        modifiers: u32,
    },
    Scroll {
        window_id: u32,
        x: f32,
        y: f32,
        delta_x: f32,
        delta_y: f32,
        #[serde(default)]
        is_continuous: bool,
        #[serde(default)]
        modifiers: u32,
        #[serde(default)]
        scroll_phase: u32,
        #[serde(default)]
        momentum_phase: u32,
    },
    MobileViewport {
        enabled: bool,
        #[serde(default)]
        canvas_width_pt: f32,
        #[serde(default)]
        canvas_height_pt: f32,
        #[serde(default)]
        device_pixel_ratio: f32,
        #[serde(default)]
        preferred_base_width: u32,
        #[serde(default)]
        device_kind: String,
        #[serde(default)]
        target_window_id: u32,
        #[serde(default)]
        font_zoom_delta: i32,
        #[serde(default)]
        has_default_zoom_override: bool,
        #[serde(default)]
        default_zoom_steps: i32,
        #[serde(default)]
        height_overflow_policy: u32,
        #[serde(default)]
        defer_restore_until_disconnect: bool,
        #[serde(default)]
        has_disconnect_grace_override: bool,
        #[serde(default)]
        disconnect_grace_secs: u32,
        #[serde(default)]
        force_restore_all: bool,
    },
    AppAction {
        action: i32,
        #[serde(default)]
        bundle_id: String,
        #[serde(default)]
        pid: u32,
        #[serde(default)]
        window_id: u32,
    },
    Key {
        window_id: u32,
        key_code: u32,
        is_down: bool,
        #[serde(default)]
        is_repeat: bool,
        #[serde(default)]
        modifiers: u32,
    },
    TextCommit {
        window_id: u32,
        text: String,
    },
    ClipboardSync {
        #[serde(default)]
        content_hash: String,
        #[serde(default)]
        clip_kind: i32,
        #[serde(default)]
        text: String,
        #[serde(default)]
        mime_type: String,
        #[serde(default)]
        image_b64: String,
    },
    Ping {
        timestamp_us: u64,
    },
    Pong {
        timestamp_us: u64,
    },
    WebrtcSignal {
        kind: i32,
        #[serde(default)]
        sdp_or_candidate: String,
        #[serde(default)]
        mid: String,
        #[serde(default)]
        mline_index: u32,
    },
}

fn default_fps() -> u32 {
    60
}

fn default_codec() -> u32 {
    1
}

static OUTGOING_SEQ: AtomicU64 = AtomicU64::new(10);

fn cmd_json_to_envelope(cmd_json: &str) -> Result<pb::ControlEnvelope, String> {
    let cmd: OutgoingControlCmd =
        serde_json::from_str(cmd_json).map_err(|e| format!("invalid control JSON: {e}"))?;
    let seq = OUTGOING_SEQ.fetch_add(1, Ordering::Relaxed);
    let payload = match cmd {
        OutgoingControlCmd::ListAppsReq { include_installed } => {
            pb::control_envelope::Payload::ListAppsReq(pb::ListAppsRequest { include_installed })
        }
        OutgoingControlCmd::StartSession {
            bundle_id,
            window_id,
            max_fps,
            codec,
        } => pb::control_envelope::Payload::StartSession(pb::StartSessionRequest {
            bundle_id,
            window_id,
            max_fps,
            codec,
        }),
        OutgoingControlCmd::StopSession { window_id } => {
            pb::control_envelope::Payload::StopSession(pb::StopSessionRequest { window_id })
        }
        OutgoingControlCmd::ResizeWindow {
            window_id,
            width,
            height,
        } => pb::control_envelope::Payload::ResizeWindow(pb::ResizeWindowRequest {
            window_id,
            width,
            height,
        }),
        OutgoingControlCmd::FocusWindow { window_id } => {
            pb::control_envelope::Payload::FocusWindow(pb::FocusWindowRequest { window_id })
        }
        OutgoingControlCmd::RequestKeyframe { window_id } => {
            pb::control_envelope::Payload::RequestKeyframe(pb::RequestKeyframe { window_id })
        }
        OutgoingControlCmd::AudioControl { enabled, mute_host } => {
            pb::control_envelope::Payload::AudioControl(pb::AudioControlRequest {
                enabled,
                mute_host,
            })
        }
        OutgoingControlCmd::StreamQuality {
            quality_mode,
            max_long_edge,
            max_fps,
            max_bitrate_kbps,
            prefer_hevc,
            hevc_unsupported,
        } => pb::control_envelope::Payload::StreamQuality(pb::StreamQualityRequest {
            quality_mode,
            max_long_edge,
            max_fps,
            max_bitrate_kbps,
            prefer_hevc,
            hevc_unsupported,
        }),
        OutgoingControlCmd::Mouse {
            window_id,
            x,
            y,
            event_type,
            button,
            click_count,
            modifiers,
        } => pb::control_envelope::Payload::MouseEvent(pb::MouseEvent {
            window_id,
            x,
            y,
            r#type: event_type,
            button,
            click_count,
            modifiers,
        }),
        OutgoingControlCmd::Scroll {
            window_id,
            x,
            y,
            delta_x,
            delta_y,
            is_continuous,
            modifiers,
            scroll_phase,
            momentum_phase,
        } => pb::control_envelope::Payload::ScrollEvent(pb::ScrollEvent {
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
        OutgoingControlCmd::MobileViewport {
            enabled,
            canvas_width_pt,
            canvas_height_pt,
            device_pixel_ratio,
            preferred_base_width,
            device_kind,
            target_window_id,
            font_zoom_delta,
            has_default_zoom_override,
            default_zoom_steps,
            height_overflow_policy,
            defer_restore_until_disconnect,
            has_disconnect_grace_override,
            disconnect_grace_secs,
            force_restore_all,
        } => pb::control_envelope::Payload::MobileViewport(pb::MobileViewportRequest {
            enabled,
            canvas_width_pt,
            canvas_height_pt,
            device_pixel_ratio,
            preferred_base_width,
            device_kind,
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
        OutgoingControlCmd::AppAction {
            action,
            bundle_id,
            pid,
            window_id,
        } => pb::control_envelope::Payload::AppAction(pb::AppActionRequest {
            action,
            bundle_id,
            pid,
            window_id,
        }),
        OutgoingControlCmd::Key {
            window_id,
            key_code,
            is_down,
            is_repeat,
            modifiers,
        } => pb::control_envelope::Payload::KeyEvent(pb::KeyEvent {
            window_id,
            key_code,
            is_down,
            is_repeat,
            modifiers,
        }),
        OutgoingControlCmd::TextCommit { window_id, text } => {
            pb::control_envelope::Payload::TextCommit(pb::TextCommitEvent { window_id, text })
        }
        OutgoingControlCmd::ClipboardSync {
            content_hash,
            clip_kind,
            text,
            mime_type,
            image_b64,
        } => {
            let image_data = if image_b64.is_empty() {
                Vec::new()
            } else {
                BASE64_STD.decode(&image_b64).unwrap_or_default()
            };
            pb::control_envelope::Payload::ClipboardSync(pb::ClipboardSync {
                content_hash,
                kind: clip_kind,
                text,
                blob_id: String::new(),
                mime_type,
                image_data,
            })
        }
        OutgoingControlCmd::Ping { timestamp_us } => {
            pb::control_envelope::Payload::Ping(pb::Ping { timestamp_us })
        }
        OutgoingControlCmd::Pong { timestamp_us } => {
            pb::control_envelope::Payload::Pong(pb::Pong { timestamp_us })
        }
        OutgoingControlCmd::WebrtcSignal {
            kind,
            sdp_or_candidate,
            mid,
            mline_index,
        } => pb::control_envelope::Payload::WebrtcSignal(pb::WebRtcSignal {
            kind,
            sdp_or_candidate,
            mid,
            mline_index,
        }),
    };
    Ok(pb::ControlEnvelope {
        seq,
        payload: Some(payload),
    })
}

#[derive(Serialize)]
struct AppWindowBriefJson {
    window_id: u32,
    title: String,
    is_minimized: bool,
    is_fullscreen: bool,
    location_hint: String,
}

#[derive(Serialize)]
struct AppSummaryJson {
    bundle_id: String,
    name: String,
    pid: u32,
    window_count: u32,
    icon_png_b64: String,
    is_installed_only: bool,
    mru_rank: u32,
    windows: Vec<AppWindowBriefJson>,
    english_name: String,
    cannot_quit: bool,
    zoom_steps: i32,
    is_zoomable: bool,
}

#[derive(Serialize)]
struct WindowSummaryJson {
    window_id: u32,
    parent_window_id: u32,
    kind: i32,
    rel_x: f32,
    rel_y: f32,
    width: f32,
    height: f32,
    scale_factor: f32,
    title: String,
    z_order: u32,
    icon_png_b64: String,
}

#[derive(Serialize)]
#[serde(tag = "type", rename_all = "snake_case")]
enum IncomingControlEventJson {
    ListAppsResp {
        apps: Vec<AppSummaryJson>,
    },
    StartSessionResp {
        ok: bool,
        error: String,
        primary_window_id: u32,
    },
    WindowTopology {
        windows: Vec<WindowSummaryJson>,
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
        png_b64: String,
        hotspot_x: f32,
        hotspot_y: f32,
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
        filename: String,
        total_bytes: u64,
        received_bytes: u64,
        state: u32,
    },
    Ping {
        timestamp_us: u64,
    },
    Pong {
        timestamp_us: u64,
    },
    WebrtcSignal {
        kind: i32,
        sdp_or_candidate: String,
        mid: String,
        mline_index: u32,
    },
    Other {
        debug: String,
    },
}

fn envelope_to_json(env: &pb::ControlEnvelope) -> String {
    let evt = match &env.payload {
        Some(pb::control_envelope::Payload::ListAppsResp(resp)) => {
            IncomingControlEventJson::ListAppsResp {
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
        Some(pb::control_envelope::Payload::StartSessionResp(r)) => {
            IncomingControlEventJson::StartSessionResp {
                ok: r.ok,
                error: r.error.clone(),
                primary_window_id: r.primary_window_id,
            }
        }
        Some(pb::control_envelope::Payload::WindowTopology(wt)) => {
            IncomingControlEventJson::WindowTopology {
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
                        scale_factor: w.scale_factor,
                        title: w.title.clone(),
                        z_order: w.z_order,
                        icon_png_b64: w.icon_png_b64.clone(),
                    })
                    .collect(),
            }
        }
        Some(pb::control_envelope::Payload::Notification(n)) => {
            IncomingControlEventJson::Notification {
                app_bundle_id: n.app_bundle_id.clone(),
                title: n.title.clone(),
                subtitle: n.subtitle.clone(),
                body: n.body.clone(),
                timestamp_ms: n.timestamp_ms,
            }
        }
        Some(pb::control_envelope::Payload::BadgeUpdate(b)) => {
            IncomingControlEventJson::BadgeUpdate {
                app_bundle_id: b.app_bundle_id.clone(),
                badge_text: b.badge_text.clone(),
            }
        }
        Some(pb::control_envelope::Payload::CursorUpdate(c)) => IncomingControlEventJson::Cursor {
            kind: c.kind.clone(),
            png_b64: if c.png_data.is_empty() {
                String::new()
            } else {
                BASE64_STD.encode(&c.png_data)
            },
            hotspot_x: c.hotspot_x,
            hotspot_y: c.hotspot_y,
        },
        Some(pb::control_envelope::Payload::ClipboardSync(cb)) => {
            IncomingControlEventJson::ClipboardSync {
                content_hash: cb.content_hash.clone(),
                clip_kind: cb.kind,
                text: cb.text.clone(),
                mime_type: cb.mime_type.clone(),
                image_b64: if cb.image_data.is_empty() {
                    String::new()
                } else {
                    BASE64_STD.encode(&cb.image_data)
                },
            }
        }
        Some(pb::control_envelope::Payload::FileDrop(fd)) => IncomingControlEventJson::FileDrop {
            window_id: fd.window_id,
            x: fd.x,
            y: fd.y,
            blob_id: fd.blob_id.clone(),
            filename: fd.filename.clone(),
            total_bytes: fd.total_bytes,
            received_bytes: fd.received_bytes,
            state: fd.state,
        },
        Some(pb::control_envelope::Payload::Ping(p)) => IncomingControlEventJson::Ping {
            timestamp_us: p.timestamp_us,
        },
        Some(pb::control_envelope::Payload::Pong(p)) => IncomingControlEventJson::Pong {
            timestamp_us: p.timestamp_us,
        },
        Some(pb::control_envelope::Payload::WebrtcSignal(ws)) => {
            IncomingControlEventJson::WebrtcSignal {
                kind: ws.kind,
                sdp_or_candidate: ws.sdp_or_candidate.clone(),
                mid: ws.mid.clone(),
                mline_index: ws.mline_index,
            }
        }
        other => IncomingControlEventJson::Other {
            debug: format!("{other:?}"),
        },
    };
    serde_json::to_string(&evt).unwrap_or_else(|_| "{\"type\":\"other\"}".to_string())
}

/// Encodes a JSON control command into raw Protobuf `ControlEnvelope` bytes (for WebRTC `"openuu-ctrl"`).
#[wasm_bindgen]
pub fn encode_control_json(cmd_json: &str) -> Result<Uint8Array, JsValue> {
    let env = cmd_json_to_envelope(cmd_json).map_err(js_err)?;
    let mut buf = Vec::with_capacity(env.encoded_len());
    env.encode(&mut buf).map_err(|e| js_err(e.to_string()))?;
    Ok(Uint8Array::from(buf.as_slice()))
}

/// Decodes raw Protobuf `ControlEnvelope` bytes (from WebRTC `"openuu-ctrl"`) into JSON.
#[wasm_bindgen]
pub fn decode_control_bytes(bytes: &[u8]) -> Result<String, JsValue> {
    let env = pb::ControlEnvelope::decode(bytes)
        .map_err(|e| js_err(format!("control protobuf decode failed: {e}")))?;
    Ok(envelope_to_json(&env))
}

/// Parses a binary `VideoFrame` header (23 bytes) and returns a JS object with metadata.
#[wasm_bindgen]
pub fn parse_video_frame_header(bytes: &[u8]) -> Result<JsValue, JsValue> {
    if bytes.len() < VIDEO_HEADER_LEN {
        return Err(js_err("video frame header truncated"));
    }
    let mut s = bytes;
    let codec = s.get_u8();
    let flags = s.get_u8();
    let _reserved = s.get_u8();
    let window_id = s.get_u32();
    let timestamp_us = s.get_u64();
    let width = s.get_u16();
    let height = s.get_u16();
    let payload_len = s.get_u32() as usize;

    let obj = Object::new();
    let _ = Reflect::set(&obj, &"codec".into(), &JsValue::from(codec));
    let _ = Reflect::set(&obj, &"flags".into(), &JsValue::from(flags));
    let _ = Reflect::set(&obj, &"window_id".into(), &JsValue::from(window_id));
    let _ = Reflect::set(
        &obj,
        &"timestamp_us".into(),
        &JsValue::from(timestamp_us as f64),
    );
    let _ = Reflect::set(&obj, &"width".into(), &JsValue::from(width));
    let _ = Reflect::set(&obj, &"height".into(), &JsValue::from(height));
    let _ = Reflect::set(
        &obj,
        &"payload_len".into(),
        &JsValue::from(payload_len as u32),
    );
    let _ = Reflect::set(
        &obj,
        &"header_len".into(),
        &JsValue::from(VIDEO_HEADER_LEN as u32),
    );
    Ok(obj.into())
}

/// Parses a binary `AudioFrame` header (18 bytes) and returns a JS object with metadata.
#[wasm_bindgen]
pub fn parse_audio_frame_header(bytes: &[u8]) -> Result<JsValue, JsValue> {
    if bytes.len() < AUDIO_HEADER_LEN {
        return Err(js_err("audio frame header truncated"));
    }
    let mut s = bytes;
    let codec = s.get_u8();
    let flags = s.get_u8();
    let channels = s.get_u8();
    let _reserved = s.get_u8();
    let sample_rate = s.get_u32();
    let timestamp_us = s.get_u64();
    let payload_len = s.get_u16() as usize;

    let obj = Object::new();
    let _ = Reflect::set(&obj, &"codec".into(), &JsValue::from(codec));
    let _ = Reflect::set(&obj, &"flags".into(), &JsValue::from(flags));
    let _ = Reflect::set(&obj, &"channels".into(), &JsValue::from(channels));
    let _ = Reflect::set(&obj, &"sample_rate".into(), &JsValue::from(sample_rate));
    let _ = Reflect::set(
        &obj,
        &"timestamp_us".into(),
        &JsValue::from(timestamp_us as f64),
    );
    let _ = Reflect::set(
        &obj,
        &"payload_len".into(),
        &JsValue::from(payload_len as u32),
    );
    let _ = Reflect::set(
        &obj,
        &"header_len".into(),
        &JsValue::from(AUDIO_HEADER_LEN as u32),
    );
    Ok(obj.into())
}

// ============================================================================
// Iroh Browser Session (Signaling + Fallback Media + Blob Uploads)
// ============================================================================

#[derive(Debug, Deserialize)]
struct ConnectConfig {
    endpoint_id: String,
    #[serde(default)]
    relay_urls: Vec<String>,
    #[serde(default)]
    relay_auth_token: String,
    #[serde(default)]
    pairing_pin: String,
    #[serde(default = "default_device_id")]
    device_id: String,
    #[serde(default = "default_device_name")]
    device_name: String,
    #[serde(default)]
    secret_key_hex: String,
}

fn default_device_id() -> String {
    "openuu-web-browser".to_string()
}

fn default_device_name() -> String {
    "OpenUU Web".to_string()
}

#[derive(Serialize)]
struct HelloAckJson {
    accepted: bool,
    reason: String,
    device_id: String,
    device_name: String,
    os: String,
    public_key: String,
    remote_endpoint_id: String,
}

fn encode_framed_control(env: &pb::ControlEnvelope) -> Result<Vec<u8>, String> {
    let len = env.encoded_len();
    if len > MAX_CONTROL_FRAME_LEN {
        return Err(format!("control frame too large: {len}"));
    }
    let mut buf = BytesMut::with_capacity(4 + len);
    buf.put_u32(len as u32);
    env.encode(&mut buf).map_err(|e| e.to_string())?;
    Ok(buf.to_vec())
}

#[wasm_bindgen]
extern "C" {
    #[wasm_bindgen(js_namespace = performance, js_name = now)]
    fn performance_now_ms() -> f64;
}

fn report_relay_delivery(tx: &mpsc::WeakUnboundedSender<Vec<u8>>, estimated_kbps: u32) {
    let Some(tx) = tx.upgrade() else { return };
    let env = pb::ControlEnvelope {
        seq: 0,
        payload: Some(pb::control_envelope::Payload::RelayDelivery(
            pb::RelayDelivery { estimated_kbps, ..Default::default() },
        )),
    };
    if let Ok(framed) = encode_framed_control(&env) {
        let _ = tx.send(framed);
    }
}

async fn read_framed_control(
    stream: &mut iroh::endpoint::RecvStream,
) -> Result<pb::ControlEnvelope, String> {
    let mut len_buf = [0u8; 4];
    stream
        .read_exact(&mut len_buf)
        .await
        .map_err(|e| format!("read control len failed: {e}"))?;
    let len = u32::from_be_bytes(len_buf) as usize;
    if len > MAX_CONTROL_FRAME_LEN {
        return Err(format!("incoming control frame exceeds limit: {len}"));
    }
    let mut payload = vec![0u8; len];
    stream
        .read_exact(&mut payload)
        .await
        .map_err(|e| format!("read control payload failed: {e}"))?;
    pb::ControlEnvelope::decode(payload.as_slice())
        .map_err(|e| format!("decode control protobuf failed: {e}"))
}

fn emit_status(cb: &Function, state: &str, detail: &str) {
    let _ = cb.call2(&JsValue::NULL, &JsValue::from_str(state), &JsValue::from_str(detail));
}

#[wasm_bindgen]
pub struct OpenUUIrohSession {
    endpoint: Option<Endpoint>,
    conn: Option<iroh::endpoint::Connection>,
    ctrl_tx: mpsc::UnboundedSender<Vec<u8>>,
    hello_ack_json: String,
    local_endpoint_id: String,
}

#[wasm_bindgen]
impl OpenUUIrohSession {
    /// Connects to a remote OpenUU Host over `iroh` WebSocket relay and performs `Hello`/`HelloAck`
    /// authentication (`os = "web"`).
    pub async fn connect(
        config_json: String,
        on_control: Function,
        on_video: Function,
        on_audio: Function,
        on_status: Function,
    ) -> Result<OpenUUIrohSession, JsValue> {
        let cfg: ConnectConfig = serde_json::from_str(&config_json)
            .map_err(|e| js_err(format!("invalid connect config JSON: {e}")))?;

        let secret = if !cfg.secret_key_hex.trim().is_empty() {
            let bytes = hex::decode(cfg.secret_key_hex.trim())
                .map_err(|e| js_err(format!("invalid secret_key_hex: {e}")))?;
            let arr: [u8; 32] = bytes
                .try_into()
                .map_err(|_| js_err("secret_key_hex must be 32 bytes"))?;
            SecretKey::from_bytes(&arr)
        } else {
            let mut seed = [0u8; 32];
            let _ = getrandom::fill(&mut seed);
            SecretKey::from_bytes(&seed)
        };
        let local_endpoint_id = secret.public().to_string();

        let target_pk = PublicKey::from_str(cfg.endpoint_id.trim())
            .map_err(|e| js_err(format!("invalid Host endpoint_id: {e}")))?;

        let mut parsed_relays: Vec<RelayUrl> = Vec::new();
        for raw in &cfg.relay_urls {
            if let Ok(u) = RelayUrl::from_str(raw.trim()) {
                if !parsed_relays.contains(&u) {
                    parsed_relays.push(u);
                }
            }
        }

        if parsed_relays.is_empty() {
            return Err(js_err("no valid relay URLs provided"));
        }

        let relay_token = cfg.relay_auth_token.trim();
        let quic_cfg = QuicTransportConfig::builder()
            .initial_mtu(1200)
            .min_mtu(1200)
            .stream_receive_window(VarInt::from_u32(2 * 1024 * 1024))
            .receive_window(VarInt::from_u32(4 * 1024 * 1024))
            .send_window(2 * 1024 * 1024)
            .build();

        let relay_map = RelayMap::from_iter(parsed_relays.iter().cloned().map(|url| {
            let mut relay = RelayConfig::new(url, None);
            if !relay_token.is_empty() {
                relay = relay.with_auth_token(relay_token);
            }
            relay
        }));

        emit_status(&on_status, "connecting_relay", "正在通过加密中继敲门连接远端主机...");

        let endpoint = Endpoint::builder(presets::Empty)
            .clear_address_lookup()
            .relay_mode(RelayMode::Custom(relay_map))
            .crypto_provider(Arc::new(quic_crypto::provider()))
            .secret_key(secret.clone())
            .alpns(vec![ALPN_OPENUU.to_vec()])
            .transport_config(quic_cfg)
            .bind()
            .await
            .map_err(|e| js_err(format!("iroh WASM endpoint bind failed: {e:#}")))?;

        let addrs: Vec<TransportAddr> = parsed_relays
            .into_iter()
            .map(TransportAddr::Relay)
            .collect();
        let target_addr = EndpointAddr::from_parts(target_pk, addrs);

        let conn = endpoint
            .connect(target_addr, ALPN_OPENUU)
            .await
            .map_err(|e| js_err(format!("iroh connect to host failed: {e:#}")))?;

        emit_status(&on_status, "authenticating", "隧道已就绪，正在校验访问密码与 Ed25519 身份...");

        let (mut ctrl_send, mut ctrl_recv) = conn
            .open_bi()
            .await
            .map_err(|e| js_err(format!("iroh open_bi failed: {e}")))?;

        // Build TLS 1.3 channel-bound Ed25519 proof (identical to `crates/openuu-core/src/transport.rs`)
        let mut ekm = [0u8; 32];
        let public_key_proof = if conn
            .export_keying_material(&mut ekm, b"openuu-auth-v1", b"")
            .is_ok()
        {
            let mut msg = Vec::with_capacity(32 + cfg.device_id.len() + 16);
            msg.extend_from_slice(b"openuu-bind:");
            msg.extend_from_slice(&ekm);
            msg.extend_from_slice(cfg.device_id.as_bytes());
            let sig = secret.sign(&msg);
            format!("{}:{}", local_endpoint_id, hex::encode(sig.to_bytes()))
        } else {
            local_endpoint_id.clone()
        };

        let hello = pb::ControlEnvelope {
            seq: 1,
            payload: Some(pb::control_envelope::Payload::Hello(pb::Hello {
                protocol_version: PROTOCOL_VERSION,
                device_id: cfg.device_id,
                device_name: cfg.device_name,
                os: "web".to_string(),
                pairing_pin: cfg.pairing_pin,
                public_key: public_key_proof,
                diagnostic_only: false,
            })),
        };
        let hello_bytes = encode_framed_control(&hello).map_err(js_err)?;
        ctrl_send
            .write_all(&hello_bytes)
            .await
            .map_err(|e| js_err(format!("send Hello failed: {e}")))?;

        let ack_env = read_framed_control(&mut ctrl_recv).await.map_err(js_err)?;
        let ack = match ack_env.payload {
            Some(pb::control_envelope::Payload::HelloAck(a)) => a,
            _ => return Err(js_err("expected HelloAck from host")),
        };
        if !ack.accepted {
            conn.close(1u32.into(), b"rejected");
            endpoint.close().await;
            return Err(js_err(if ack.reason.is_empty() {
                "访问密码错误或主机拒绝连接".to_string()
            } else {
                ack.reason
            }));
        }

        let ack_json = serde_json::to_string(&HelloAckJson {
            accepted: ack.accepted,
            reason: ack.reason,
            device_id: ack.device_id,
            device_name: ack.device_name,
            os: ack.os,
            public_key: ack.public_key,
            remote_endpoint_id: conn.remote_id().to_string(),
        })
        .unwrap_or_else(|_| "{}".to_string());

        let (ctrl_tx, mut ctrl_rx) = mpsc::unbounded_channel::<Vec<u8>>();

        // Background control writer
        spawn_local(async move {
            while let Some(framed) = ctrl_rx.recv().await {
                if ctrl_send.write_all(&framed).await.is_err() {
                    break;
                }
            }
        });

        // Background control reader
        let on_ctrl_cb = on_control.clone();
        let on_status_close = on_status.clone();
        spawn_local(async move {
            loop {
                match read_framed_control(&mut ctrl_recv).await {
                    Ok(env) => {
                        let json = envelope_to_json(&env);
                        let _ = on_ctrl_cb.call1(&JsValue::NULL, &JsValue::from_str(&json));
                    }
                    Err(e) => {
                        emit_status(&on_status_close, "disconnected", &e);
                        break;
                    }
                }
            }
        });

        // Background unidirectional media acceptor (iroh-relay fallback video & audio streams)
        let conn_uni = conn.clone();
        let on_vid_cb = Arc::new(on_video);
        let on_aud_cb = Arc::new(on_audio);
        // All windows share this relay. WebRTC data channels bypass this reader.
        let meter = Rc::new(RefCell::new(delivery::DeliveryMeter::default()));
        let feedback_tx = ctrl_tx.downgrade();
        spawn_local(async move {
            loop {
                match conn_uni.accept_uni().await {
                    Ok(mut stream) => {
                        let vid_cb = Arc::clone(&on_vid_cb);
                        let aud_cb = Arc::clone(&on_aud_cb);
                        let meter = Rc::clone(&meter);
                        let feedback_tx = feedback_tx.clone();
                        spawn_local(async move {
                            let mut tag = [0u8; 1];
                            if stream.read_exact(&mut tag).await.is_err() {
                                return;
                            }
                            match tag[0] {
                                STREAM_VIDEO => {
                                    let mut hdr = [0u8; VIDEO_HEADER_LEN];
                                    loop {
                                        if stream.read_exact(&mut hdr).await.is_err() {
                                            break;
                                        }
                                        let mut s = &hdr[..];
                                        let codec = s.get_u8();
                                        let flags = s.get_u8();
                                        let _res = s.get_u8();
                                        let win_id = s.get_u32();
                                        let ts_us = s.get_u64();
                                        let width = s.get_u16();
                                        let height = s.get_u16();
                                        let plen = s.get_u32() as usize;
                                        if plen > MAX_VIDEO_FRAME_LEN {
                                            break;
                                        }
                                        let mut payload = vec![0u8; plen];
                                        let clock = || (performance_now_ms() * 1000.0) as u64;
                                        let Ok((start, end, bytes)) = delivery::read_payload(&mut stream, &mut payload, clock).await else { break };
                                        let rate = meter.borrow_mut().record(start, end, bytes);
                                        if let Some(kbps) = rate {
                                            report_relay_delivery(&feedback_tx, kbps);
                                        }
                                        let arr = Uint8Array::from(payload.as_slice());
                                        let args = js_sys::Array::new();
                                        args.push(&JsValue::from(codec));
                                        args.push(&JsValue::from(flags));
                                        args.push(&JsValue::from(win_id));
                                        args.push(&JsValue::from(ts_us as f64));
                                        args.push(&JsValue::from(width));
                                        args.push(&JsValue::from(height));
                                        args.push(&arr.into());
                                        let _ = vid_cb.apply(&JsValue::NULL, &args);
                                    }
                                }
                                STREAM_AUDIO => {
                                    let mut hdr = [0u8; AUDIO_HEADER_LEN];
                                    loop {
                                        if stream.read_exact(&mut hdr).await.is_err() {
                                            break;
                                        }
                                        let mut s = &hdr[..];
                                        let codec = s.get_u8();
                                        let flags = s.get_u8();
                                        let channels = s.get_u8();
                                        let _res = s.get_u8();
                                        let sr = s.get_u32();
                                        let ts_us = s.get_u64();
                                        let plen = s.get_u16() as usize;
                                        if plen > MAX_AUDIO_FRAME_LEN {
                                            break;
                                        }
                                        let mut payload = vec![0u8; plen];
                                        if stream.read_exact(&mut payload).await.is_err() {
                                            break;
                                        }
                                        let arr = Uint8Array::from(payload.as_slice());
                                        let args = js_sys::Array::new();
                                        args.push(&JsValue::from(codec));
                                        args.push(&JsValue::from(flags));
                                        args.push(&JsValue::from(channels));
                                        args.push(&JsValue::from(sr));
                                        args.push(&JsValue::from(ts_us as f64));
                                        args.push(&arr.into());
                                        let _ = aud_cb.apply(&JsValue::NULL, &args);
                                    }
                                }
                                _ => {}
                            }
                        });
                    }
                    Err(_) => break,
                }
            }
        });

        emit_status(&on_status, "iroh_connected", "已建立加密控制通道，正在竞速 WebRTC P2P 直连...");

        Ok(OpenUUIrohSession {
            endpoint: Some(endpoint),
            conn: Some(conn),
            ctrl_tx,
            hello_ack_json: ack_json,
            local_endpoint_id,
        })
    }

    pub fn hello_ack_json(&self) -> String {
        self.hello_ack_json.clone()
    }

    pub fn local_endpoint_id(&self) -> String {
        self.local_endpoint_id.clone()
    }

    /// Sends a JSON control command over the `iroh` control stream.
    pub fn send_control_json(&self, cmd_json: &str) -> Result<(), JsValue> {
        let env = cmd_json_to_envelope(cmd_json).map_err(js_err)?;
        let framed = encode_framed_control(&env).map_err(js_err)?;
        self.ctrl_tx
            .send(framed)
            .map_err(|_| js_err("iroh control channel closed"))
    }

    /// Streams a dropped browser file over a dedicated QUIC Blob Stream (`0x03`) directly to the Host.
    pub async fn send_file_blob(
        &self,
        window_id: u32,
        x: f32,
        y: f32,
        blob_id: String,
        filename: String,
        data: Uint8Array,
    ) -> Result<(), JsValue> {
        let Some(conn) = &self.conn else {
            return Err(js_err("session closed"));
        };
        let bytes = data.to_vec();
        let file_size = bytes.len() as u64;
        let blob_bytes = blob_id.as_bytes();
        let name_bytes = filename.as_bytes();
        if blob_bytes.len() > u16::MAX as usize || name_bytes.len() > u16::MAX as usize {
            return Err(js_err("blob metadata too long"));
        }

        let mut stream = conn
            .open_uni()
            .await
            .map_err(|e| js_err(format!("open blob stream failed: {e}")))?;

        let mut header =
            Vec::with_capacity(1 + 4 + 4 + 4 + 2 + blob_bytes.len() + 2 + name_bytes.len() + 8);
        header.push(STREAM_BLOB);
        header.extend_from_slice(&window_id.to_be_bytes());
        header.extend_from_slice(&x.to_be_bytes());
        header.extend_from_slice(&y.to_be_bytes());
        header.extend_from_slice(&(blob_bytes.len() as u16).to_be_bytes());
        header.extend_from_slice(blob_bytes);
        header.extend_from_slice(&(name_bytes.len() as u16).to_be_bytes());
        header.extend_from_slice(name_bytes);
        header.extend_from_slice(&file_size.to_be_bytes());

        stream
            .write_all(&header)
            .await
            .map_err(|e| js_err(format!("blob header write failed: {e}")))?;
        for chunk in bytes.chunks(64 * 1024) {
            stream
                .write_all(chunk)
                .await
                .map_err(|e| js_err(format!("blob body write failed: {e}")))?;
        }
        let _ = stream.finish();
        Ok(())
    }

    pub fn close(&mut self) {
        if let Some(conn) = self.conn.take() {
            conn.close(0u32.into(), b"web client closed");
        }
        if let Some(ep) = self.endpoint.take() {
            spawn_local(async move {
                ep.close().await;
            });
        }
    }
}

#[cfg(all(test, not(target_arch = "wasm32")))]
mod interop_tests {
    use super::*;
    use std::time::Duration;

    #[test]
    fn relay_delivery_uses_framed_control_without_keeping_the_writer_alive() {
        let (tx, mut rx) = mpsc::unbounded_channel();
        let weak = tx.downgrade();
        report_relay_delivery(&weak, 3200);
        let packet = rx.try_recv().unwrap();
        let (prefix, payload) = packet.split_at(4);
        assert_eq!(
            u32::from_be_bytes(prefix.try_into().unwrap()) as usize,
            payload.len()
        );
        let env = pb::ControlEnvelope::decode(payload).unwrap();
        assert_eq!(env.seq, 0);
        assert!(matches!(
            env.payload,
            Some(pb::control_envelope::Payload::RelayDelivery(
                pb::RelayDelivery {
                    estimated_kbps: 3200, ..
                }
            ))
        ));
        drop(tx);
        report_relay_delivery(&weak, 800);
        assert!(rx.is_closed());
    }

    /// Verifies that an `iroh` client configured with our pure-Rust `quic_crypto::provider()`
    /// completes a full TLS 1.3 + Raw Public Key QUIC handshake with a production `ring`-backed
    /// `iroh` server, derives identical channel-bound `export_keying_material`, and exchanges
    /// framed `ControlEnvelope` and unidirectional video streams.
    #[tokio::test]
    async fn iroh_pure_rust_quic_client_interop_with_ring_server() {
        #[allow(deprecated)]
        let ring_provider = rustls::crypto::ring::default_provider();
        let server = Endpoint::builder(presets::Empty)
            .clear_address_lookup()
            .relay_mode(RelayMode::Disabled)
            .crypto_provider(Arc::new(ring_provider))
            .alpns(vec![ALPN_OPENUU.to_vec()])
            .bind()
            .await
            .expect("bind ring server endpoint");

        let client = Endpoint::builder(presets::Empty)
            .clear_address_lookup()
            .relay_mode(RelayMode::Disabled)
            .crypto_provider(Arc::new(quic_crypto::provider()))
            .alpns(vec![ALPN_OPENUU.to_vec()])
            .bind()
            .await
            .expect("bind pure-rust client endpoint");

        let server_addr = server.addr();
        let server_task = tokio::spawn(async move {
            let incoming = server.accept().await.expect("incoming conn");
            let conn = incoming.await.expect("accept QUIC handshake");
            let mut server_ekm = [0u8; 32];
            conn.export_keying_material(&mut server_ekm, b"openuu-auth-v1", b"")
                .expect("server ekm");

            let (mut send, mut recv) = conn.accept_bi().await.expect("accept bi");
            let env = read_framed_control(&mut recv).await.expect("read Hello");
            assert!(matches!(
                env.payload,
                Some(pb::control_envelope::Payload::Hello(_))
            ));

            let ack = pb::ControlEnvelope {
                seq: 1,
                payload: Some(pb::control_envelope::Payload::HelloAck(pb::HelloAck {
                    accepted: true,
                    reason: String::new(),
                    device_id: "host-1".into(),
                    device_name: "Test Mac".into(),
                    os: "macos".into(),
                    public_key: String::new(),
                })),
            };
            let ack_bytes = encode_framed_control(&ack).unwrap();
            send.write_all(&ack_bytes).await.expect("write HelloAck");

            let mut uni = conn.open_uni().await.expect("open uni");
            uni.write_all(&[STREAM_VIDEO, 1, 2, 3, 4])
                .await
                .expect("write uni");
            uni.finish().expect("finish uni");
            let _ = send.finish();
            // Keep connection alive until client finishes reading
            tokio::time::sleep(Duration::from_millis(150)).await;
            server.close().await;
            server_ekm
        });

        let conn = tokio::time::timeout(
            Duration::from_secs(10),
            client.connect(server_addr, ALPN_OPENUU),
        )
        .await
        .expect("connect timed out")
        .expect("pure-rust client connect to ring server");

        let mut client_ekm = [0u8; 32];
        conn.export_keying_material(&mut client_ekm, b"openuu-auth-v1", b"")
            .expect("client ekm");

        let (mut ctrl_send, mut ctrl_recv) = conn.open_bi().await.expect("open bi");
        let hello = pb::ControlEnvelope {
            seq: 1,
            payload: Some(pb::control_envelope::Payload::Hello(pb::Hello {
                protocol_version: PROTOCOL_VERSION,
                device_id: "web-test".into(),
                device_name: "OpenUU Web".into(),
                os: "web".into(),
                pairing_pin: "123456".into(),
                public_key: String::new(),
                diagnostic_only: false,
            })),
        };
        ctrl_send
            .write_all(&encode_framed_control(&hello).unwrap())
            .await
            .expect("send Hello");

        let ack = read_framed_control(&mut ctrl_recv)
            .await
            .expect("read HelloAck");
        assert!(matches!(
            ack.payload,
            Some(pb::control_envelope::Payload::HelloAck(pb::HelloAck {
                accepted: true,
                ..
            }))
        ));

        let mut uni_recv = conn.accept_uni().await.expect("accept uni");
        let mut buf = [0u8; 5];
        uni_recv.read_exact(&mut buf).await.expect("read uni bytes");
        assert_eq!(buf, [STREAM_VIDEO, 1, 2, 3, 4]);

        let server_ekm = server_task.await.expect("server task");
        assert_eq!(client_ekm, server_ekm);
        client.close().await;
    }
}
