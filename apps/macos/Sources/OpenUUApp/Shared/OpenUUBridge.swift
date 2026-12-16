import COpenUUCore
import Foundation

struct DiscoveredPeer: Codable, Identifiable, Hashable, Sendable {
    let device_id: String
    let device_name: String
    let os: String
    let addresses: [String]
    let port: UInt16
    let protocol_version: UInt32
    let device_code: String?
    let endpoint_id: String?

    var id: String { device_id }
    var preferredIP: String {
        addresses.first(where: { !$0.contains(":") }) ?? addresses.first ?? "127.0.0.1"
    }
}

struct WanConfigModel: Codable, Equatable, Sendable {
    var coord_url: String
    var relay_url: String
    var relay_auth_token: String?
    var allow_insecure_tls: Bool
    // Older core snapshots omit this opt-in.
    var allow_direct_interface: Bool?
}

struct TrustedPeerModel: Codable, Identifiable, Hashable, Sendable {
    let device_id: String
    let device_name: String
    let cert_fingerprint: String
    let endpoint_id: String
    let device_code: String
    let last_relay_url: String
    let last_ticket: String
    let last_connected_ms: UInt64

    var id: String { device_id }
    var formattedCode: String {
        guard device_code.count == 9 else { return device_code }
        let s = device_code
        let i3 = s.index(s.startIndex, offsetBy: 3)
        let i6 = s.index(s.startIndex, offsetBy: 6)
        return "\(s[..<i3]) \(s[i3..<i6]) \(s[i6...])"
    }
}

struct DeviceProbeQueryModel: Codable, Sendable {
    let id: String
    let target: String
    let pin: String
    let endpoint_id: String
}

struct DeviceProbeResultModel: Codable, Sendable {
    let id: String
    let online: Bool
    let via: String // "lan", "wan", or "offline"
    let remote_name: String
}

struct LinkDiagReportModel: Codable, Equatable, Sendable {
    var ok: Bool = false
    var error: String = ""
    var is_live_session: Bool = false
    var host_name: String = ""
    var host_os: String = ""
    var link_mode: String = ""
    var link_transport: String?
    var transport_protocol: String = ""
    var remote_addr: String = ""
    var is_ipv6: Bool = false
    var local_has_ipv6: Bool = false
    var local_tun_detected: Bool = false
    var local_tun_interface: String = ""
    var local_proxy_detected: Bool = false
    var local_proxy_detail: String = ""
    var local_nat_type: String = "unknown"
    var remote_nat_type: String = "unknown"
    var remote_has_ipv6: Bool = false
    var remote_has_public_ipv4: Bool = false
    var same_lan_subnet_missed: Bool = false
    var candidate_paths_count: UInt32 = 0
    var rtt_min_ms: UInt32 = 0
    var rtt_avg_ms: UInt32 = 0
    var rtt_max_ms: UInt32 = 0
    var jitter_ms: UInt32 = 0
    var loss_percent: Float = 0
    var handshake_ms: UInt32 = 0
    var downlink_mbps: Float = 0
    var probe_supported: Bool = false
    var host_target_fps: UInt32 = 45
    var host_dynamic_res: Bool = true
    var host_screen_perm_ok: Bool = true
    var host_input_perm_ok: Bool = true
    var host_active_streams: UInt32 = 0

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok) ?? false
        error = try c.decodeIfPresent(String.self, forKey: .error) ?? ""
        is_live_session = try c.decodeIfPresent(Bool.self, forKey: .is_live_session) ?? false
        host_name = try c.decodeIfPresent(String.self, forKey: .host_name) ?? ""
        host_os = try c.decodeIfPresent(String.self, forKey: .host_os) ?? ""
        link_mode = try c.decodeIfPresent(String.self, forKey: .link_mode) ?? ""
        link_transport = try c.decodeIfPresent(String.self, forKey: .link_transport)
        transport_protocol = try c.decodeIfPresent(String.self, forKey: .transport_protocol) ?? ""
        remote_addr = try c.decodeIfPresent(String.self, forKey: .remote_addr) ?? ""
        is_ipv6 = try c.decodeIfPresent(Bool.self, forKey: .is_ipv6) ?? false
        local_has_ipv6 = try c.decodeIfPresent(Bool.self, forKey: .local_has_ipv6) ?? false
        local_tun_detected = try c.decodeIfPresent(Bool.self, forKey: .local_tun_detected) ?? false
        local_tun_interface = try c.decodeIfPresent(String.self, forKey: .local_tun_interface) ?? ""
        local_proxy_detected = try c.decodeIfPresent(Bool.self, forKey: .local_proxy_detected) ?? false
        local_proxy_detail = try c.decodeIfPresent(String.self, forKey: .local_proxy_detail) ?? ""
        local_nat_type = try c.decodeIfPresent(String.self, forKey: .local_nat_type) ?? "unknown"
        remote_nat_type = try c.decodeIfPresent(String.self, forKey: .remote_nat_type) ?? "unknown"
        remote_has_ipv6 = try c.decodeIfPresent(Bool.self, forKey: .remote_has_ipv6) ?? false
        remote_has_public_ipv4 = try c.decodeIfPresent(Bool.self, forKey: .remote_has_public_ipv4) ?? false
        same_lan_subnet_missed = try c.decodeIfPresent(Bool.self, forKey: .same_lan_subnet_missed) ?? false
        candidate_paths_count = try c.decodeIfPresent(UInt32.self, forKey: .candidate_paths_count) ?? 0
        rtt_min_ms = try c.decodeIfPresent(UInt32.self, forKey: .rtt_min_ms) ?? 0
        rtt_avg_ms = try c.decodeIfPresent(UInt32.self, forKey: .rtt_avg_ms) ?? 0
        rtt_max_ms = try c.decodeIfPresent(UInt32.self, forKey: .rtt_max_ms) ?? 0
        jitter_ms = try c.decodeIfPresent(UInt32.self, forKey: .jitter_ms) ?? 0
        loss_percent = try c.decodeIfPresent(Float.self, forKey: .loss_percent) ?? 0
        handshake_ms = try c.decodeIfPresent(UInt32.self, forKey: .handshake_ms) ?? 0
        downlink_mbps = try c.decodeIfPresent(Float.self, forKey: .downlink_mbps) ?? 0
        probe_supported = try c.decodeIfPresent(Bool.self, forKey: .probe_supported) ?? false
        host_target_fps = try c.decodeIfPresent(UInt32.self, forKey: .host_target_fps) ?? 45
        host_dynamic_res = try c.decodeIfPresent(Bool.self, forKey: .host_dynamic_res) ?? true
        host_screen_perm_ok = try c.decodeIfPresent(Bool.self, forKey: .host_screen_perm_ok) ?? true
        host_input_perm_ok = try c.decodeIfPresent(Bool.self, forKey: .host_input_perm_ok) ?? true
        host_active_streams = try c.decodeIfPresent(UInt32.self, forKey: .host_active_streams) ?? 0
    }
}

struct IdentitySnapshotModel: Codable, Sendable {
    let active_peer_id: String?
    let active_tail_ip: String?
    let device_id: String
    let device_name: String
    let device_code: String
    let formatted_code: String
    let endpoint_id: String
    let host_ticket: String
    let coord_status: String
    let wan_config: WanConfigModel
    let trusted_peers: [TrustedPeerModel]
}

struct RemoteAppWindowBrief: Codable, Identifiable, Hashable, Sendable {
    let window_id: UInt32
    let title: String
    let is_minimized: Bool
    let is_fullscreen: Bool
    let location_hint: String

    var id: UInt32 { window_id }

    init(
        window_id: UInt32,
        title: String,
        is_minimized: Bool = false,
        is_fullscreen: Bool = false,
        location_hint: String = ""
    ) {
        self.window_id = window_id
        self.title = title
        self.is_minimized = is_minimized
        self.is_fullscreen = is_fullscreen
        self.location_hint = location_hint
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        window_id = try c.decodeIfPresent(UInt32.self, forKey: .window_id) ?? 0
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        is_minimized = try c.decodeIfPresent(Bool.self, forKey: .is_minimized) ?? false
        is_fullscreen = try c.decodeIfPresent(Bool.self, forKey: .is_fullscreen) ?? false
        location_hint = try c.decodeIfPresent(String.self, forKey: .location_hint) ?? ""
    }
}

struct RemoteAppSummary: Codable, Identifiable, Hashable, Sendable {
    let bundle_id: String
    let name: String
    let pid: UInt32
    let window_count: UInt32
    let icon_png_b64: String?
    var is_installed_only: Bool = false
    var mru_rank: UInt32 = 0
    var windows: [RemoteAppWindowBrief] = []
    var english_name: String = ""
    var cannot_quit: Bool = false
    var zoom_steps: Int32 = 0
    var is_zoomable: Bool = false

    var id: String { "\(bundle_id)-\(pid)" }

    init(
        bundle_id: String,
        name: String,
        pid: UInt32,
        window_count: UInt32,
        icon_png_b64: String?,
        is_installed_only: Bool = false,
        mru_rank: UInt32 = 0,
        windows: [RemoteAppWindowBrief] = [],
        english_name: String = "",
        cannot_quit: Bool = false,
        zoom_steps: Int32 = 0,
        is_zoomable: Bool = false
    ) {
        self.bundle_id = bundle_id
        self.name = name
        self.pid = pid
        self.window_count = window_count
        self.icon_png_b64 = icon_png_b64
        self.is_installed_only = is_installed_only
        self.mru_rank = mru_rank
        self.windows = windows
        self.english_name = english_name
        self.cannot_quit = cannot_quit
        self.zoom_steps = zoom_steps
        self.is_zoomable = is_zoomable
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bundle_id = try c.decodeIfPresent(String.self, forKey: .bundle_id) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        pid = try c.decodeIfPresent(UInt32.self, forKey: .pid) ?? 0
        window_count = try c.decodeIfPresent(UInt32.self, forKey: .window_count) ?? 0
        icon_png_b64 = try c.decodeIfPresent(String.self, forKey: .icon_png_b64)
        is_installed_only = try c.decodeIfPresent(Bool.self, forKey: .is_installed_only) ?? false
        mru_rank = try c.decodeIfPresent(UInt32.self, forKey: .mru_rank) ?? 0
        windows = try c.decodeIfPresent([RemoteAppWindowBrief].self, forKey: .windows) ?? []
        english_name = try c.decodeIfPresent(String.self, forKey: .english_name) ?? ""
        cannot_quit = try c.decodeIfPresent(Bool.self, forKey: .cannot_quit) ?? false
        zoom_steps = try c.decodeIfPresent(Int32.self, forKey: .zoom_steps) ?? 0
        is_zoomable = try c.decodeIfPresent(Bool.self, forKey: .is_zoomable) ?? false
    }
}

struct ControlEventMessage: Codable, Sendable {
    let type: String
    let window_id: UInt32?
    let bundle_id: String?
    let x: Float?
    let y: Float?
    let width: Float?
    let height: Float?
    let event_type: Int32?
    let button: UInt32?
    let click_count: UInt32?
    let modifiers: UInt32?
    let delta_x: Float?
    let delta_y: Float?
    let is_continuous: Bool?
    let scroll_phase: UInt32?
    let momentum_phase: UInt32?
    let key_code: UInt32?
    let is_down: Bool?
    let is_repeat: Bool?
    let text: String?
    let app_bundle_id: String?
    let title: String?
    let subtitle: String?
    let body: String?
    let badge_text: String?
    let kind: String?
    let hotspot_x: Float?
    let hotspot_y: Float?
    let content_hash: String?
    let clip_kind: Int32?
    let mime_type: String?
    let image_b64: String?
    let blob_id: String?
    let local_path: String?
    let filename: String?
    let received_bytes: UInt64?
    let total_bytes: UInt64?
    let transfer_state: UInt32?
    let link_mode: String?
    let link_transport: String?
    let rtt_ms: UInt32?
    let remote_addr: String?
    let peer_os: String?
    let physical_lan: Bool?
    let screen_off: Bool?
    let supported: Bool?
    let allowed_by_host: Bool?
    let screen_off_active: Bool?
    let status_hint: String?
    let include_installed: Bool?
    let enabled: Bool?
    let canvas_width_pt: Float?
    let canvas_height_pt: Float?
    let device_pixel_ratio: Float?
    let preferred_base_width: UInt32?
    let device_kind: String?
    let target_window_id: UInt32?
    let font_zoom_delta: Int32?
    let has_default_zoom_override: Bool?
    let default_zoom_steps: Int32?
    let height_overflow_policy: UInt32?
    let defer_restore_until_disconnect: Bool?
    let has_disconnect_grace_override: Bool?
    let disconnect_grace_secs: UInt32?
    let force_restore_all: Bool?
    let action: Int32?
    let pid: UInt32?
    let audio_enabled: Bool?
    let mute_host: Bool?
    let quality_mode: UInt32?
    let max_long_edge: UInt32?
    let max_fps: UInt32?
    let max_bitrate_kbps: UInt32?
    let prefer_hevc: Bool?
    let hevc_unsupported: Bool?
    let windows: [WindowTopologyItem]?
    let apps: [RemoteAppSummary]?
}

struct EncodedVideoPacket: Sendable {
    let codec: UInt8
    let flags: UInt8
    let windowID: UInt32
    let timestampUS: UInt64
    let width: UInt16
    let height: UInt16
    let data: Data
}

struct EncodedAudioPacket: Sendable {
    let codec: UInt8
    let flags: UInt8
    let channels: UInt8
    let sampleRate: UInt32
    let timestampUS: UInt64
    let data: Data
}

final class OpenUUBridge: @unchecked Sendable {
    private let runtime: OpaquePointer
    var onControlEvent: ((ControlEventMessage) -> Void)?
    var onVideoFrame: ((EncodedVideoPacket) -> Void)?
    var onAudioFrame: ((EncodedAudioPacket) -> Void)?
    var onStatus: ((String) -> Void)?
    var onProbeResults: (([DeviceProbeResultModel]) -> Void)?
    var onDiagProgress: ((String) -> Void)?
    var onDiagResult: ((LinkDiagReportModel) -> Void)?

    init(deviceName: String = Host.current().localizedName ?? "OpenUU-Mac") {
        guard let rt = deviceName.withCString({ openuu_runtime_create($0) }) else {
            fatalError("Failed to create OpenUURuntime")
        }
        self.runtime = rt
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        _ = openuu_set_audio_callback(rt, openuuAudioTrampoline, ctx)
    }

    deinit {
        _ = openuu_set_audio_callback(runtime, nil, nil)
        openuu_disconnect(runtime)
        openuu_runtime_destroy(runtime)
    }

    func startHost(port: UInt16 = 39481, preferredPIN: String? = nil) -> (boundPort: UInt16, pin: String)? {
        var pinBuf = [CChar](repeating: 0, count: 32)
        if let preferredPIN, !preferredPIN.isEmpty {
            let utf8 = Array(preferredPIN.utf8.prefix(31))
            for (i, b) in utf8.enumerated() {
                pinBuf[i] = CChar(bitPattern: b)
            }
        }
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        let bound = openuu_start_host(
            runtime,
            port,
            &pinBuf,
            pinBuf.count,
            openuuControlTrampoline,
            openuuVideoTrampoline,
            openuuStatusTrampoline,
            ctx
        )
        guard bound > 0 else { return nil }
        let bytes = pinBuf.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }
        let pin = String(decoding: bytes, as: UTF8.self)
        return (bound, pin)
    }

    func startDiscovery() {
        _ = openuu_start_discovery(runtime)
    }

    func listPeers() -> [DiscoveredPeer] {
        guard let cstr = openuu_list_peers_json(runtime) else { return [] }
        defer { openuu_free_string(cstr) }
        let json = String(cString: cstr)
        guard let data = json.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([DiscoveredPeer].self, from: data)) ?? []
    }

    func connectClient(hostIP: String, port: UInt16, pin: String) -> Bool {
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        let rc = hostIP.withCString { ipPtr in
            pin.withCString { pinPtr in
                openuu_connect_client(
                    runtime,
                    ipPtr,
                    port,
                    pinPtr,
                    openuuControlTrampoline,
                    openuuVideoTrampoline,
                    openuuStatusTrampoline,
                    ctx
                )
            }
        }
        return rc == 0
    }

    func connectSmart(target: String, defaultPort: UInt16 = 39481, pin: String) -> Bool {
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        let rc = target.withCString { targetPtr in
            pin.withCString { pinPtr in
                openuu_connect_smart(
                    runtime,
                    targetPtr,
                    defaultPort,
                    pinPtr,
                    openuuControlTrampoline,
                    openuuVideoTrampoline,
                    openuuStatusTrampoline,
                    ctx
                )
            }
        }
        return rc == 0
    }

    func getIdentitySnapshot() -> IdentitySnapshotModel? {
        guard let cstr = openuu_get_identity_json(runtime) else { return nil }
        defer { openuu_free_string(cstr) }
        let json = String(cString: cstr)
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(IdentitySnapshotModel.self, from: data)
    }

    @discardableResult
    func setWanConfig(_ config: WanConfigModel) -> Bool {
        guard let data = try? JSONEncoder().encode(config),
              let json = String(data: data, encoding: .utf8) else { return false }
        return json.withCString { ptr in
            openuu_set_wan_config_json(runtime, ptr) == 0
        }
    }

    @discardableResult
    func removeTrustedPeer(deviceID: String) -> Bool {
        deviceID.withCString { ptr in
            openuu_remove_trusted_peer(runtime, ptr) == 0
        }
    }

    func generateAccessCode(strongAlphanumeric: Bool) -> String {
        guard let cstr = openuu_generate_access_code(strongAlphanumeric) else {
            return String(format: "%06d", Int.random(in: 0...999999))
        }
        defer { openuu_free_string(cstr) }
        return String(cString: cstr)
    }

    func probeDevicesOnline(_ queries: [DeviceProbeQueryModel]) {
        guard !queries.isEmpty,
              let data = try? JSONEncoder().encode(queries),
              let json = String(data: data, encoding: .utf8) else { return }
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        json.withCString { ptr in
            _ = openuu_probe_devices_online(runtime, ptr, openuuProbeTrampoline, ctx)
        }
    }

    func disconnect() {
        openuu_disconnect(runtime)
    }

    func updateHostDiagState(
        activeStreams: UInt32,
        targetFPS: UInt32,
        dynamicResEnabled: Bool,
        hasScreenPermission: Bool,
        hasInputPermission: Bool
    ) {
        _ = openuu_update_host_diag_state(
            runtime,
            activeStreams,
            targetFPS,
            dynamicResEnabled,
            hasScreenPermission,
            hasInputPermission
        )
    }

    func cancelDiagnosis() {
        openuu_cancel_diagnosis(runtime)
    }

    func diagnoseActiveSession(
        onProgress: @escaping (String) -> Void,
        onResult: @escaping (LinkDiagReportModel) -> Void
    ) -> Bool {
        self.onDiagProgress = onProgress
        self.onDiagResult = onResult
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        return openuu_diagnose_active_session(
            runtime,
            openuuDiagProgressTrampoline,
            openuuDiagResultTrampoline,
            ctx
        ) == 0
    }

    func diagnoseTarget(
        target: String,
        defaultPort: UInt16 = 39481,
        pin: String,
        onProgress: @escaping (String) -> Void,
        onResult: @escaping (LinkDiagReportModel) -> Void
    ) -> Bool {
        self.onDiagProgress = onProgress
        self.onDiagResult = onResult
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        let rc = target.withCString { targetPtr in
            pin.withCString { pinPtr in
                openuu_diagnose_target(
                    runtime,
                    targetPtr,
                    defaultPort,
                    pinPtr,
                    openuuDiagProgressTrampoline,
                    openuuDiagResultTrampoline,
                    ctx
                )
            }
        }
        return rc == 0
    }

    func stopHost() {
        openuu_stop_host(runtime)
    }

    func sendVideoFrame(
        codec: UInt8,
        flags: UInt8,
        windowID: UInt32,
        timestampUS: UInt64,
        width: UInt16,
        height: UInt16,
        data: Data
    ) {
        data.withUnsafeBytes { rawBuf in
            guard let ptr = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return }
            _ = openuu_send_video_frame(
                runtime,
                codec,
                flags,
                windowID,
                timestampUS,
                width,
                height,
                ptr,
                data.count
            )
        }
    }

    func sendAudioFrame(
        codec: UInt8,
        flags: UInt8,
        channels: UInt8,
        sampleRate: UInt32,
        timestampUS: UInt64,
        data: Data
    ) {
        data.withUnsafeBytes { rawBuf in
            guard let ptr = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return }
            _ = openuu_send_audio_frame(
                runtime,
                codec,
                flags,
                channels,
                sampleRate,
                timestampUS,
                ptr,
                data.count
            )
        }
    }

    func sendAudioControl(enabled: Bool, muteHost: Bool) {
        _ = openuu_send_audio_control(runtime, enabled, muteHost)
    }

    func sendStreamQuality(
        qualityMode: UInt32,
        maxLongEdge: UInt32 = 0,
        maxFPS: UInt32 = 0,
        maxBitrateKbps: UInt32 = 0,
        preferHEVC: Bool = true,
        hevcUnsupported: Bool = false
    ) {
        let locked = qualityMode == StreamQualityMode.locked.rawValue
        _ = openuu_send_stream_quality(
            runtime,
            qualityMode,
            locked && maxLongEdge == 0 ? 2560 : maxLongEdge,
            locked && maxFPS == 0 ? 60 : maxFPS,
            locked && maxBitrateKbps == 0 ? 8500 : maxBitrateKbps,
            preferHEVC && !hevcUnsupported,
            hevcUnsupported
        )
    }

    func sendMouse(
        windowID: UInt32,
        x: Float,
        y: Float,
        type: UInt8,
        button: UInt32 = 0,
        clickCount: UInt32 = 1,
        modifiers: UInt32 = 0
    ) {
        _ = openuu_send_mouse_event(runtime, windowID, x, y, type, button, clickCount, modifiers)
    }

    func sendScroll(
        windowID: UInt32,
        x: Float,
        y: Float,
        deltaX: Float,
        deltaY: Float,
        isContinuous: Bool,
        modifiers: UInt32
    ) {
        _ = openuu_send_scroll_event(runtime, windowID, x, y, deltaX, deltaY, isContinuous, modifiers)
    }

    func sendKey(
        windowID: UInt32,
        keyCode: UInt32,
        isDown: Bool,
        isRepeat: Bool,
        modifiers: UInt32
    ) {
        _ = openuu_send_key_event(runtime, windowID, keyCode, isDown, isRepeat, modifiers)
    }

    func sendTextCommit(windowID: UInt32, text: String) {
        text.withCString { ptr in
            _ = openuu_send_text_commit(runtime, windowID, ptr)
        }
    }

    func requestKeyframe(windowID: UInt32) {
        _ = openuu_request_keyframe(runtime, windowID)
    }

    func sendResizeWindow(windowID: UInt32, width: Float, height: Float) {
        _ = openuu_send_resize_window(runtime, windowID, width, height)
    }

    func sendClipboardText(hash: String, text: String) {
        hash.withCString { hashPtr in
            text.withCString { textPtr in
                _ = openuu_send_clipboard_text(runtime, hashPtr, textPtr)
            }
        }
    }

    func sendClipboardImage(hash: String, mimeType: String, data: Data) {
        hash.withCString { hashPtr in
            mimeType.withCString { mimePtr in
                data.withUnsafeBytes { rawBuf in
                    guard let ptr = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return }
                    _ = openuu_send_clipboard_image(runtime, hashPtr, mimePtr, ptr, data.count)
                }
            }
        }
    }

    func sendNotification(bundleID: String, title: String, subtitle: String, body: String, timestampMS: UInt64 = UInt64(Date().timeIntervalSince1970 * 1000)) {
        bundleID.withCString { bidPtr in
            title.withCString { titlePtr in
                subtitle.withCString { subPtr in
                    body.withCString { bodyPtr in
                        _ = openuu_send_notification(runtime, bidPtr, titlePtr, subPtr, bodyPtr, timestampMS)
                    }
                }
            }
        }
    }

    func sendBadgeUpdate(bundleID: String, badgeText: String) {
        bundleID.withCString { bidPtr in
            badgeText.withCString { badgePtr in
                _ = openuu_send_badge_update(runtime, bidPtr, badgePtr)
            }
        }
    }

    func sendFileBlob(windowID: UInt32, x: Float, y: Float, fileURL: URL) {
        let blobID = UUID().uuidString
        let filename = fileURL.lastPathComponent
        let localPath = fileURL.path
        blobID.withCString { blobPtr in
            filename.withCString { namePtr in
                localPath.withCString { pathPtr in
                    _ = openuu_send_file_blob(runtime, windowID, x, y, blobPtr, namePtr, pathPtr)
                }
            }
        }
    }

    func sendCursorUpdate(kind: String) {
        kind.withCString { ptr in
            _ = openuu_send_cursor_update(runtime, ptr, nil, 0, 0, 0)
        }
    }

    func sendWindowTopology(_ items: [WindowTopologyItem], generation: HostCaptureGeneration, session: UInt64) {
        guard let data = try? JSONEncoder().encode(items),
              let json = String(data: data, encoding: .utf8) else { return }
        json.withCString { ptr in
            generation.sendIfCurrent(session) {
                _ = openuu_send_window_topology_json(runtime, ptr)
            }
        }
    }

    func requestAppList(includeInstalled: Bool = false) {
        _ = openuu_request_app_list_ex(runtime, includeInstalled)
    }

    func sendAppList(_ apps: [RemoteAppSummary]) {
        guard let data = try? JSONEncoder().encode(apps),
              let json = String(data: data, encoding: .utf8) else { return }
        json.withCString { ptr in
            _ = openuu_send_app_list_json(runtime, ptr)
        }
    }

    func startRemoteSession(bundleID: String, windowID: UInt32 = 0) {
        bundleID.withCString { ptr in
            _ = openuu_start_remote_session(runtime, ptr, windowID)
        }
    }

    func stopRemoteSession(windowID: UInt32) {
        _ = openuu_stop_remote_session(runtime, windowID)
    }

    func sendHostScreenPowerRequest(screenOff: Bool) {
        _ = openuu_send_host_screen_power_req(runtime, screenOff)
    }

    func sendHostScreenPowerState(
        supported: Bool,
        allowedByHost: Bool,
        physicalLan: Bool,
        screenOffActive: Bool,
        statusHint: String = ""
    ) {
        statusHint.withCString { ptr in
            _ = openuu_send_host_screen_power_state(
                runtime,
                supported,
                allowedByHost,
                physicalLan,
                screenOffActive,
                ptr
            )
        }
    }

    static func cancelIncomingBlob(blobID: String) {
        blobID.withCString { ptr in
            _ = openuu_cancel_file_blob(ptr)
        }
    }
}

private func openuuControlTrampoline(ctx: UnsafeMutableRawPointer?, jsonPtr: UnsafePointer<CChar>?) {
    guard let ctx, let jsonPtr else { return }
    let bridge = Unmanaged<OpenUUBridge>.fromOpaque(ctx).takeUnretainedValue()
    let str = String(cString: jsonPtr)
    if let data = str.data(using: .utf8),
       let msg = try? JSONDecoder().decode(ControlEventMessage.self, from: data) {
        bridge.onControlEvent?(msg)
    }
}

private func openuuVideoTrampoline(
    ctx: UnsafeMutableRawPointer?,
    codec: UInt8,
    flags: UInt8,
    windowID: UInt32,
    timestampUS: UInt64,
    width: UInt16,
    height: UInt16,
    dataPtr: UnsafePointer<UInt8>?,
    dataLen: Int
) {
    guard let ctx, let dataPtr, dataLen > 0 else { return }
    let bridge = Unmanaged<OpenUUBridge>.fromOpaque(ctx).takeUnretainedValue()
    let payload = Data(bytes: dataPtr, count: dataLen)
    let packet = EncodedVideoPacket(
        codec: codec,
        flags: flags,
        windowID: windowID,
        timestampUS: timestampUS,
        width: width,
        height: height,
        data: payload
    )
    bridge.onVideoFrame?(packet)
}

private func openuuAudioTrampoline(
    ctx: UnsafeMutableRawPointer?,
    codec: UInt8,
    flags: UInt8,
    channels: UInt8,
    sampleRate: UInt32,
    timestampUS: UInt64,
    dataPtr: UnsafePointer<UInt8>?,
    dataLen: Int
) {
    guard let ctx, let dataPtr, dataLen > 0 else { return }
    let bridge = Unmanaged<OpenUUBridge>.fromOpaque(ctx).takeUnretainedValue()
    let payload = Data(bytes: dataPtr, count: dataLen)
    let packet = EncodedAudioPacket(
        codec: codec,
        flags: flags,
        channels: channels,
        sampleRate: sampleRate,
        timestampUS: timestampUS,
        data: payload
    )
    bridge.onAudioFrame?(packet)
}

private func openuuStatusTrampoline(ctx: UnsafeMutableRawPointer?, statusPtr: UnsafePointer<CChar>?) {
    guard let ctx, let statusPtr else { return }
    let bridge = Unmanaged<OpenUUBridge>.fromOpaque(ctx).takeUnretainedValue()
    bridge.onStatus?(String(cString: statusPtr))
}

private func openuuProbeTrampoline(ctx: UnsafeMutableRawPointer?, jsonPtr: UnsafePointer<CChar>?) {
    guard let ctx, let jsonPtr else { return }
    let bridge = Unmanaged<OpenUUBridge>.fromOpaque(ctx).takeUnretainedValue()
    let str = String(cString: jsonPtr)
    if let data = str.data(using: .utf8),
       let items = try? JSONDecoder().decode([DeviceProbeResultModel].self, from: data) {
        bridge.onProbeResults?(items)
    }
}

private func openuuDiagProgressTrampoline(ctx: UnsafeMutableRawPointer?, statusPtr: UnsafePointer<CChar>?) {
    guard let ctx, let statusPtr else { return }
    let bridge = Unmanaged<OpenUUBridge>.fromOpaque(ctx).takeUnretainedValue()
    bridge.onDiagProgress?(String(cString: statusPtr))
}

private func openuuDiagResultTrampoline(ctx: UnsafeMutableRawPointer?, jsonPtr: UnsafePointer<CChar>?) {
    guard let ctx, let jsonPtr else { return }
    let bridge = Unmanaged<OpenUUBridge>.fromOpaque(ctx).takeUnretainedValue()
    let str = String(cString: jsonPtr)
    if let data = str.data(using: .utf8),
       let report = try? JSONDecoder().decode(LinkDiagReportModel.self, from: data) {
        bridge.onDiagResult?(report)
    }
}

extension OpenUUBridge {
    static func setTailscaleRoutes(_ json: String) {
        _ = json.withCString { openuu_set_tailscale_json($0) }
    }
}
