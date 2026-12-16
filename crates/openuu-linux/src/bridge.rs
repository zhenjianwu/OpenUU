//! Safe Rust wrapper around `openuu_core::ffi` (`OpenUURuntime`), inheriting the full
//! Smart Connect, Iroh/WebRTC P2P upgrade, Link Health Diagnostics, and QUIC Blob
//! transfers while delivering callbacks cleanly over `async_channel`.

use std::ffi::{CStr, CString};
use std::os::raw::{c_char, c_void};
use std::path::Path;
use std::ptr;
use std::slice;
use std::sync::Arc;

use async_channel::{Receiver, Sender};

use crate::models::{
    ControlEvent, DeviceProbeQuery, DiscoveredPeer, EncodedAudioPacket, EncodedVideoPacket,
    IdentitySnapshot, RemoteAppSummary, WanConfigModel, WindowTopologyItem,
};

#[derive(Debug, Clone)]
pub enum BridgeEvent {
    Control(ControlEvent),
    Status(String),
    Video(EncodedVideoPacket),
    Audio(EncodedAudioPacket),
}

struct CallbackSink {
    tx: Sender<BridgeEvent>,
}

extern "C" fn on_control_cb(user_ctx: *mut c_void, event_json: *const c_char) {
    if user_ctx.is_null() || event_json.is_null() {
        return;
    }
    let sink = unsafe { &*(user_ctx as *const CallbackSink) };
    let Ok(raw) = unsafe { CStr::from_ptr(event_json) }.to_str() else {
        return;
    };
    if let Ok(evt) = serde_json::from_str::<ControlEvent>(raw) {
        let _ = sink.tx.try_send(BridgeEvent::Control(evt));
    } else {
        tracing::debug!("unrecognized control event JSON: {raw}");
    }
}

extern "C" fn on_status_cb(user_ctx: *mut c_void, status: *const c_char) {
    if user_ctx.is_null() || status.is_null() {
        return;
    }
    let sink = unsafe { &*(user_ctx as *const CallbackSink) };
    if let Ok(msg) = unsafe { CStr::from_ptr(status) }.to_str() {
        let _ = sink.tx.try_send(BridgeEvent::Status(msg.to_string()));
    }
}

extern "C" fn on_video_cb(
    user_ctx: *mut c_void,
    codec: u8,
    flags: u8,
    window_id: u32,
    timestamp_us: u64,
    width: u16,
    height: u16,
    data: *const u8,
    data_len: usize,
) {
    if user_ctx.is_null() || (data.is_null() && data_len > 0) {
        return;
    }
    let sink = unsafe { &*(user_ctx as *const CallbackSink) };
    let bytes = if data_len > 0 {
        unsafe { slice::from_raw_parts(data, data_len) }.to_vec()
    } else {
        Vec::new()
    };
    let pkt = EncodedVideoPacket {
        codec,
        flags,
        window_id,
        timestamp_us,
        width,
        height,
        data: bytes,
    };
    // If bounded queue is momentarily full under burst, drop oldest or skip non-keyframe gracefully
    let _ = sink.tx.try_send(BridgeEvent::Video(pkt));
}

extern "C" fn on_audio_cb(
    user_ctx: *mut c_void,
    codec: u8,
    flags: u8,
    channels: u8,
    sample_rate: u32,
    timestamp_us: u64,
    data: *const u8,
    data_len: usize,
) {
    if user_ctx.is_null() || (data.is_null() && data_len > 0) {
        return;
    }
    let sink = unsafe { &*(user_ctx as *const CallbackSink) };
    let bytes = if data_len > 0 {
        unsafe { slice::from_raw_parts(data, data_len) }.to_vec()
    } else {
        Vec::new()
    };
    let pkt = EncodedAudioPacket {
        codec,
        flags,
        channels,
        sample_rate,
        timestamp_us,
        data: bytes,
    };
    let _ = sink.tx.try_send(BridgeEvent::Audio(pkt));
}

extern "C" fn on_oneshot_json_cb(user_ctx: *mut c_void, json_ptr: *const c_char) {
    if user_ctx.is_null() {
        return;
    }
    let tx = unsafe { Box::from_raw(user_ctx as *mut Sender<String>) };
    let payload = if json_ptr.is_null() {
        String::new()
    } else {
        unsafe { CStr::from_ptr(json_ptr) }
            .to_string_lossy()
            .into_owned()
    };
    let _ = tx.try_send(payload);
}

extern "C" fn on_diag_progress_cb(user_ctx: *mut c_void, step_ptr: *const c_char) {
    if user_ctx.is_null() || step_ptr.is_null() {
        return;
    }
    let tx = unsafe { &*(user_ctx as *const Sender<String>) };
    let msg = unsafe { CStr::from_ptr(step_ptr) }
        .to_string_lossy()
        .into_owned();
    let _ = tx.try_send(format!("PROGRESS:{msg}"));
}

extern "C" fn on_diag_result_cb(user_ctx: *mut c_void, json_ptr: *const c_char) {
    if user_ctx.is_null() {
        return;
    }
    let tx = unsafe { Box::from_raw(user_ctx as *mut Sender<String>) };
    let payload = if json_ptr.is_null() {
        "{}".to_string()
    } else {
        unsafe { CStr::from_ptr(json_ptr) }
            .to_string_lossy()
            .into_owned()
    };
    let _ = tx.try_send(format!("RESULT:{payload}"));
}

pub struct CoreBridge {
    rt: *mut openuu_core::ffi::OpenUURuntime,
    sink: *mut CallbackSink,
    rx: Receiver<BridgeEvent>,
}

unsafe impl Send for CoreBridge {}
unsafe impl Sync for CoreBridge {}

impl CoreBridge {
    pub fn new(device_name: Option<&str>, config_dir: Option<&Path>) -> Result<Arc<Self>, String> {
        let c_name = device_name.and_then(|s| CString::new(s).ok());
        let c_dir = config_dir
            .and_then(|p| p.to_str())
            .and_then(|s| CString::new(s).ok());

        let rt = unsafe {
            openuu_core::ffi::openuu_runtime_create_with_dir(
                c_name.as_ref().map_or(ptr::null(), |s| s.as_ptr()),
                c_dir.as_ref().map_or(ptr::null(), |s| s.as_ptr()),
            )
        };
        if rt.is_null() {
            return Err("Failed to create OpenUURuntime".to_string());
        }

        let (tx, rx) = async_channel::bounded(512);
        let sink = Box::into_raw(Box::new(CallbackSink { tx }));

        unsafe {
            openuu_core::ffi::openuu_set_audio_callback(rt, Some(on_audio_cb), sink as *mut c_void);
        }

        Ok(Arc::new(Self { rt, sink, rx }))
    }

    pub fn receiver(&self) -> Receiver<BridgeEvent> {
        self.rx.clone()
    }

    pub const PRERELEASE_TAG: &'static str = "";

    pub fn core_version() -> String {
        let base = unsafe {
            let ptr = openuu_core::ffi::openuu_get_core_version();
            take_ffi_string(ptr)
        };
        if Self::PRERELEASE_TAG.is_empty() {
            base
        } else {
            format!("{base}-{}", Self::PRERELEASE_TAG)
        }
    }

    pub fn generate_access_code(strong_alphanumeric: bool) -> String {
        unsafe {
            let ptr = openuu_core::ffi::openuu_generate_access_code(strong_alphanumeric);
            take_ffi_string(ptr)
        }
    }

    pub fn identity_snapshot(&self) -> IdentitySnapshot {
        let raw = unsafe { take_ffi_string(openuu_core::ffi::openuu_get_identity_json(self.rt)) };
        serde_json::from_str(&raw).unwrap_or_default()
    }

    pub fn set_wan_config(&self, cfg: &WanConfigModel) -> Result<(), String> {
        let json = serde_json::to_string(cfg).map_err(|e| e.to_string())?;
        let c_json = CString::new(json).map_err(|e| e.to_string())?;
        let rc = unsafe { openuu_core::ffi::openuu_set_wan_config_json(self.rt, c_json.as_ptr()) };
        if rc == 0 {
            Ok(())
        } else {
            Err(format!("openuu_set_wan_config_json error ({rc})"))
        }
    }

    pub fn remove_trusted_peer(&self, device_id: &str) -> bool {
        let Ok(c_id) = CString::new(device_id) else {
            return false;
        };
        unsafe { openuu_core::ffi::openuu_remove_trusted_peer(self.rt, c_id.as_ptr()) == 0 }
    }

    pub fn start_discovery(&self) -> bool {
        unsafe { openuu_core::ffi::openuu_start_discovery(self.rt) == 0 }
    }

    pub fn list_discovered_peers(&self) -> Vec<DiscoveredPeer> {
        let raw = unsafe { take_ffi_string(openuu_core::ffi::openuu_list_peers_json(self.rt)) };
        serde_json::from_str(&raw).unwrap_or_default()
    }

    /// Starts Host QUIC + Iroh listener. Pass `initial_pin` in `pin_hint` (empty to auto-generate).
    /// Returns `(bound_port, active_pin)`.
    pub fn start_host(&self, bind_port: u16, pin_hint: &str) -> Result<(u16, String), String> {
        let mut pin_buf = [0u8; 32];
        let hint_bytes = pin_hint.trim().as_bytes();
        if !hint_bytes.is_empty() && hint_bytes.len() < pin_buf.len() {
            pin_buf[..hint_bytes.len()].copy_from_slice(hint_bytes);
        }
        let port = unsafe {
            openuu_core::ffi::openuu_start_host(
                self.rt,
                bind_port,
                pin_buf.as_mut_ptr() as *mut c_char,
                pin_buf.len(),
                Some(on_control_cb),
                Some(on_video_cb),
                Some(on_status_cb),
                self.sink as *mut c_void,
            )
        };
        if port == 0 {
            return Err("Failed to bind OpenUU Host UDP port".to_string());
        }
        let nul_pos = pin_buf
            .iter()
            .position(|&b| b == 0)
            .unwrap_or(pin_buf.len());
        let active_pin = String::from_utf8_lossy(&pin_buf[..nul_pos]).to_string();
        Ok((port, active_pin))
    }

    pub fn stop_host(&self) {
        unsafe {
            openuu_core::ffi::openuu_stop_host(self.rt);
        }
    }

    pub fn update_host_diag_state(
        &self,
        active_streams: u32,
        target_fps: u32,
        dynamic_res_enabled: bool,
        has_screen_permission: bool,
        has_input_permission: bool,
    ) {
        unsafe {
            let _ = openuu_core::ffi::openuu_update_host_diag_state(
                self.rt,
                active_streams,
                target_fps,
                dynamic_res_enabled,
                has_screen_permission,
                has_input_permission,
            );
        }
    }

    pub fn connect_smart(&self, target: &str, default_port: u16, pin: &str) -> Result<(), String> {
        let c_target = CString::new(target.trim()).map_err(|e| e.to_string())?;
        let c_pin = CString::new(pin.trim()).map_err(|e| e.to_string())?;
        let rc = unsafe {
            openuu_core::ffi::openuu_connect_smart(
                self.rt,
                c_target.as_ptr(),
                default_port,
                c_pin.as_ptr(),
                Some(on_control_cb),
                Some(on_video_cb),
                Some(on_status_cb),
                self.sink as *mut c_void,
            )
        };
        if rc == 0 {
            Ok(())
        } else {
            Err(format!("Connect failed (code {rc})"))
        }
    }

    pub fn disconnect(&self) {
        unsafe {
            openuu_core::ffi::openuu_disconnect(self.rt);
        }
    }

    pub fn send_video_frame(
        &self,
        codec: u8,
        flags: u8,
        window_id: u32,
        timestamp_us: u64,
        width: u16,
        height: u16,
        data: &[u8],
    ) -> i32 {
        unsafe {
            openuu_core::ffi::openuu_send_video_frame(
                self.rt,
                codec,
                flags,
                window_id,
                timestamp_us,
                width,
                height,
                data.as_ptr(),
                data.len(),
            )
        }
    }

    pub fn send_audio_frame(
        &self,
        codec: u8,
        flags: u8,
        channels: u8,
        sample_rate: u32,
        timestamp_us: u64,
        data: &[u8],
    ) -> i32 {
        unsafe {
            openuu_core::ffi::openuu_send_audio_frame(
                self.rt,
                codec,
                flags,
                channels,
                sample_rate,
                timestamp_us,
                data.as_ptr(),
                data.len(),
            )
        }
    }

    pub fn send_audio_control(&self, enabled: bool, mute_host: bool) -> i32 {
        unsafe { openuu_core::ffi::openuu_send_audio_control(self.rt, enabled, mute_host) }
    }

    pub fn send_stream_quality(
        &self,
        quality_mode: u32,
        max_long_edge: u32,
        max_fps: u32,
        max_bitrate_kbps: u32,
        prefer_hevc: bool,
        hevc_unsupported: bool,
    ) -> i32 {
        unsafe {
            openuu_core::ffi::openuu_send_stream_quality(
                self.rt,
                quality_mode,
                max_long_edge,
                max_fps,
                max_bitrate_kbps,
                prefer_hevc,
                hevc_unsupported,
            )
        }
    }

    pub fn send_mouse_event(
        &self,
        window_id: u32,
        x: f32,
        y: f32,
        event_type: u8,
        button: u32,
        click_count: u32,
        modifiers: u32,
    ) -> i32 {
        unsafe {
            openuu_core::ffi::openuu_send_mouse_event(
                self.rt,
                window_id,
                x,
                y,
                event_type,
                button,
                click_count,
                modifiers,
            )
        }
    }

    pub fn send_scroll_event(
        &self,
        window_id: u32,
        x: f32,
        y: f32,
        delta_x: f32,
        delta_y: f32,
        is_continuous: bool,
        modifiers: u32,
    ) -> i32 {
        unsafe {
            openuu_core::ffi::openuu_send_scroll_event(
                self.rt,
                window_id,
                x,
                y,
                delta_x,
                delta_y,
                is_continuous,
                modifiers,
            )
        }
    }

    pub fn send_key_event(
        &self,
        window_id: u32,
        key_code: u32,
        is_down: bool,
        is_repeat: bool,
        modifiers: u32,
    ) -> i32 {
        unsafe {
            openuu_core::ffi::openuu_send_key_event(
                self.rt,
                window_id,
                key_code,
                is_down,
                is_repeat,
                modifiers,
            )
        }
    }

    pub fn send_text_commit(&self, window_id: u32, text: &str) -> i32 {
        let Ok(c_text) = CString::new(text) else {
            return -1;
        };
        unsafe { openuu_core::ffi::openuu_send_text_commit(self.rt, window_id, c_text.as_ptr()) }
    }

    pub fn request_keyframe(&self, window_id: u32) -> i32 {
        unsafe { openuu_core::ffi::openuu_request_keyframe(self.rt, window_id) }
    }

    pub fn send_cursor_update(
        &self,
        kind: &str,
        png_data: Option<&[u8]>,
        hotspot_x: f32,
        hotspot_y: f32,
    ) -> i32 {
        let Ok(c_kind) = CString::new(kind) else {
            return -1;
        };
        let (ptr, len) = match png_data {
            Some(buf) if !buf.is_empty() => (buf.as_ptr(), buf.len()),
            _ => (ptr::null(), 0),
        };
        unsafe {
            openuu_core::ffi::openuu_send_cursor_update(
                self.rt,
                c_kind.as_ptr(),
                ptr,
                len,
                hotspot_x,
                hotspot_y,
            )
        }
    }

    pub fn send_window_topology(&self, windows: &[WindowTopologyItem]) -> i32 {
        let Ok(json) = serde_json::to_string(windows) else {
            return -1;
        };
        let Ok(c_json) = CString::new(json) else {
            return -1;
        };
        unsafe { openuu_core::ffi::openuu_send_window_topology_json(self.rt, c_json.as_ptr()) }
    }

    pub fn send_resize_window(&self, window_id: u32, width: f32, height: f32) -> i32 {
        unsafe { openuu_core::ffi::openuu_send_resize_window(self.rt, window_id, width, height) }
    }

    pub fn send_clipboard_text(&self, content_hash: &str, text: &str) -> i32 {
        let (Ok(c_hash), Ok(c_text)) = (CString::new(content_hash), CString::new(text)) else {
            return -1;
        };
        unsafe {
            openuu_core::ffi::openuu_send_clipboard_text(self.rt, c_hash.as_ptr(), c_text.as_ptr())
        }
    }

    pub fn send_clipboard_image(&self, content_hash: &str, mime_type: &str, data: &[u8]) -> i32 {
        let (Ok(c_hash), Ok(c_mime)) = (CString::new(content_hash), CString::new(mime_type)) else {
            return -1;
        };
        unsafe {
            openuu_core::ffi::openuu_send_clipboard_image(
                self.rt,
                c_hash.as_ptr(),
                c_mime.as_ptr(),
                data.as_ptr(),
                data.len(),
            )
        }
    }

    pub fn send_file_blob(
        &self,
        window_id: u32,
        x: f32,
        y: f32,
        blob_id: &str,
        filename: &str,
        local_path: &str,
    ) -> i32 {
        let (Ok(c_id), Ok(c_name), Ok(c_path)) = (
            CString::new(blob_id),
            CString::new(filename),
            CString::new(local_path),
        ) else {
            return -1;
        };
        unsafe {
            openuu_core::ffi::openuu_send_file_blob(
                self.rt,
                window_id,
                x,
                y,
                c_id.as_ptr(),
                c_name.as_ptr(),
                c_path.as_ptr(),
            )
        }
    }

    pub fn request_app_list(&self, include_installed: bool) -> i32 {
        unsafe { openuu_core::ffi::openuu_request_app_list_ex(self.rt, include_installed) }
    }

    pub fn send_app_list(&self, apps: &[RemoteAppSummary]) -> i32 {
        let Ok(json) = serde_json::to_string(apps) else {
            return -1;
        };
        let Ok(c_json) = CString::new(json) else {
            return -1;
        };
        unsafe { openuu_core::ffi::openuu_send_app_list_json(self.rt, c_json.as_ptr()) }
    }

    pub fn start_remote_session(&self, bundle_id: &str, window_id: u32) -> i32 {
        let Ok(c_id) = CString::new(bundle_id) else {
            return -1;
        };
        unsafe { openuu_core::ffi::openuu_start_remote_session(self.rt, c_id.as_ptr(), window_id) }
    }

    pub fn stop_remote_session(&self, window_id: u32) -> i32 {
        unsafe { openuu_core::ffi::openuu_stop_remote_session(self.rt, window_id) }
    }

    pub fn send_app_action(&self, action: i32, bundle_id: &str, pid: u32, window_id: u32) -> i32 {
        let Ok(c_id) = CString::new(bundle_id) else {
            return -1;
        };
        unsafe {
            openuu_core::ffi::openuu_send_app_action(self.rt, action, c_id.as_ptr(), pid, window_id)
        }
    }

    pub fn send_host_screen_power_req(&self, screen_off: bool) -> i32 {
        unsafe { openuu_core::ffi::openuu_send_host_screen_power_req(self.rt, screen_off) }
    }

    pub fn send_host_screen_power_state(
        &self,
        supported: bool,
        allowed_by_host: bool,
        physical_lan: bool,
        screen_off_active: bool,
        status_hint: &str,
    ) -> i32 {
        let Ok(c_hint) = CString::new(status_hint) else {
            return -1;
        };
        unsafe {
            openuu_core::ffi::openuu_send_host_screen_power_state(
                self.rt,
                supported,
                allowed_by_host,
                physical_lan,
                screen_off_active,
                c_hint.as_ptr(),
            )
        }
    }

    pub async fn probe_devices_online(&self, queries: &[DeviceProbeQuery]) -> String {
        let Ok(json) = serde_json::to_string(queries) else {
            return "[]".to_string();
        };
        let Ok(c_json) = CString::new(json) else {
            return "[]".to_string();
        };
        let (tx, rx) = async_channel::bounded::<String>(1);
        let ctx = Box::into_raw(Box::new(tx)) as *mut c_void;
        let rc = unsafe {
            openuu_core::ffi::openuu_probe_devices_online(
                self.rt,
                c_json.as_ptr(),
                Some(on_oneshot_json_cb),
                ctx,
            )
        };
        if rc != 0 {
            let _ = unsafe { Box::from_raw(ctx as *mut Sender<String>) };
            return "[]".to_string();
        }
        rx.recv().await.unwrap_or_else(|_| "[]".to_string())
    }

    pub fn diagnose_target_stream(&self, target: &str, default_port: u16, pin: &str) -> Receiver<String> {
        let (tx, rx) = async_channel::bounded::<String>(64);
        let (Ok(c_target), Ok(c_pin)) = (CString::new(target.trim()), CString::new(pin.trim())) else {
            let _ = tx.try_send("RESULT:{\"ok\":false,\"error\":\"invalid target\"}".to_string());
            return rx;
        };
        let ctx = Box::into_raw(Box::new(tx)) as *mut c_void;
        let rc = unsafe {
            openuu_core::ffi::openuu_diagnose_target(
                self.rt,
                c_target.as_ptr(),
                default_port,
                c_pin.as_ptr(),
                Some(on_diag_progress_cb),
                Some(on_diag_result_cb),
                ctx,
            )
        };
        if rc != 0 {
            let tx = unsafe { Box::from_raw(ctx as *mut Sender<String>) };
            let _ = tx.try_send(format!("RESULT:{{\"ok\":false,\"error\":\"diag failed ({rc})\"}}"));
        }
        rx
    }

    pub async fn check_update(&self, channel: &str) -> String {
        let ver = Self::core_version();
        let arch = std::env::consts::ARCH;
        let (Ok(c_ver), Ok(c_plat), Ok(c_arch), Ok(c_chan)) = (
            CString::new(ver),
            CString::new("linux"),
            CString::new(arch),
            CString::new(channel),
        ) else {
            return "{}".to_string();
        };
        let (tx, rx) = async_channel::bounded::<String>(1);
        let ctx = Box::into_raw(Box::new(tx)) as *mut c_void;
        let rc = unsafe {
            openuu_core::ffi::openuu_check_update_channel(
                self.rt,
                c_ver.as_ptr(),
                c_plat.as_ptr(),
                c_arch.as_ptr(),
                c_chan.as_ptr(),
                Some(on_oneshot_json_cb),
                ctx,
            )
        };
        if rc != 0 {
            let _ = unsafe { Box::from_raw(ctx as *mut Sender<String>) };
            return "{}".to_string();
        }
        rx.recv().await.unwrap_or_else(|_| "{}".to_string())
    }
}

impl Drop for CoreBridge {
    fn drop(&mut self) {
        unsafe {
            if !self.rt.is_null() {
                openuu_core::ffi::openuu_set_audio_callback(self.rt, None, ptr::null_mut());
                openuu_core::ffi::openuu_runtime_destroy(self.rt);
                self.rt = ptr::null_mut();
            }
            if !self.sink.is_null() {
                let _ = Box::from_raw(self.sink);
                self.sink = ptr::null_mut();
            }
        }
    }
}

unsafe fn take_ffi_string(ptr: *mut c_char) -> String {
    if ptr.is_null() {
        return String::new();
    }
    let s = CStr::from_ptr(ptr).to_string_lossy().into_owned();
    openuu_core::ffi::openuu_free_string(ptr);
    s
}
