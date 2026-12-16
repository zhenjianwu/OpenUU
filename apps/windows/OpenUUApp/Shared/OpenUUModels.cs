using System.ComponentModel;
using System.Runtime.CompilerServices;
using System.Text.Json.Serialization;

namespace OpenUU.Shared;

public abstract class ObservableBase : INotifyPropertyChanged
{
    public event PropertyChangedEventHandler? PropertyChanged;

    protected void OnPropertyChanged([CallerMemberName] string? propertyName = null)
        => PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(propertyName));

    protected bool SetField<T>(ref T field, T value, [CallerMemberName] string? propertyName = null)
    {
        if (EqualityComparer<T>.Default.Equals(field, value))
            return false;
        field = value;
        OnPropertyChanged(propertyName);
        return true;
    }
}

public enum SidebarTab
{
    RemoteHome,
    DeviceList,
    LinkDiagnostics,
    SecurityPermissions,
    NetworkLogs,
    GeneralSettings
}

public static class SidebarTabExtensions
{
    public static string GetTitle(this SidebarTab tab) => tab switch
    {
        SidebarTab.RemoteHome => L10n.T("nav.remote"),
        SidebarTab.DeviceList => L10n.T("nav.devices"),
        SidebarTab.LinkDiagnostics => L10n.T("nav.diagnostics"),
        SidebarTab.SecurityPermissions => L10n.T("nav.security"),
        SidebarTab.NetworkLogs => L10n.T("nav.network"),
        SidebarTab.GeneralSettings => L10n.T("nav.settings"),
        _ => L10n.T("nav.remote")
    };

    public static string GetSubtitle(this SidebarTab tab) => tab switch
    {
        SidebarTab.RemoteHome => L10n.T("nav.remote_sub"),
        SidebarTab.DeviceList => L10n.T("nav.devices_sub"),
        SidebarTab.LinkDiagnostics => L10n.T("nav.diagnostics_sub"),
        SidebarTab.SecurityPermissions => L10n.T("nav.security_sub"),
        SidebarTab.NetworkLogs => L10n.T("nav.network_sub"),
        SidebarTab.GeneralSettings => L10n.T("nav.settings_sub"),
        _ => ""
    };
}

internal static class StreamQualityModes
{
    public const uint Locked = 5;
    public const int LockedLongEdge = 2560;
    public static uint Normalize(uint mode) => mode <= Locked ? mode : 0u;
}

public enum StreamNetworkTier
{
    Lan,
    WanDirect,
    WanRelay
}

public static class StreamNetworkTierExtensions
{
    public static StreamNetworkTier Parse(string? raw) => raw switch
    {
        "wan_direct" => StreamNetworkTier.WanDirect,
        "wan_relay" => StreamNetworkTier.WanRelay,
        _ => StreamNetworkTier.Lan
    };

    public static string ToWireString(this StreamNetworkTier tier) => tier switch
    {
        StreamNetworkTier.WanDirect => "wan_direct",
        StreamNetworkTier.WanRelay => "wan_relay",
        _ => "lan"
    };

    public static string RouteLabel(this StreamNetworkTier tier, string? transport, uint rtt = 0)
    {
        var label = transport switch {
            "tailscale_pending" => L10n.T("tail.pending"),
            "tailscale" => L10n.T(tier == StreamNetworkTier.WanDirect ? "tail.direct" : "tail.relay"),
            "iroh" when tier == StreamNetworkTier.WanDirect => L10n.T("tail.iroh"),
            "iroh" when tier == StreamNetworkTier.WanRelay => L10n.T("tail.openuu"),
            _ => tier.GetLabel()
        };
        return rtt > 0 ? $"{label} · {rtt}ms" : label;
    }

    public static string GetLabel(this StreamNetworkTier tier) => tier switch
    {
        StreamNetworkTier.WanDirect => L10n.T("tier.p2p"),
        StreamNetworkTier.WanRelay => L10n.T("tier.relay"),
        _ => L10n.T("tier.lan")
    };

    // Default to universal H.264 on Windows Host so all Windows/Mac/iOS/Android clients decode natively
    // without requiring the paid Microsoft Store HEVC Video Extension.
    public static bool PrefersHevc(this StreamNetworkTier _) => false;
}

public sealed class DiscoveredPeer
{
    [JsonPropertyName("device_id")]
    public string DeviceId { get; set; } = "";

    [JsonPropertyName("device_name")]
    public string DeviceName { get; set; } = "";

    [JsonPropertyName("os")]
    public string Os { get; set; } = "";

    [JsonPropertyName("addresses")]
    public List<string> Addresses { get; set; } = new();

    [JsonPropertyName("port")]
    public ushort Port { get; set; } = 39481;

    [JsonPropertyName("protocol_version")]
    public uint ProtocolVersion { get; set; } = 1;

    [JsonPropertyName("device_code")]
    public string? DeviceCode { get; set; }

    [JsonPropertyName("endpoint_id")]
    public string? EndpointId { get; set; }

    [JsonIgnore]
    public string PreferredIp =>
        Addresses.FirstOrDefault(a => !a.Contains(':'))
        ?? Addresses.FirstOrDefault()
        ?? "127.0.0.1";
}

public sealed class WanConfigModel : IEquatable<WanConfigModel>
{
    [JsonPropertyName("coord_url")]
    public string CoordUrl { get; set; } = "https://openuu.1kb.ren";

    [JsonPropertyName("relay_url")]
    public string RelayUrl { get; set; } = "https://openuu-relay.1kb.ren";

    [JsonPropertyName("relay_auth_token")]
    public string? RelayAuthToken { get; set; } = "openuu-public-relay-fair-use";

    [JsonPropertyName("allow_insecure_tls")]
    public bool AllowInsecureTls { get; set; } = false;

    [JsonPropertyName("allow_direct_interface")]
    public bool AllowDirectInterface { get; set; }

    internal bool HasSameServerSettings(WanConfigModel? other)
    {
        if (other is null) return false;
        return CoordUrl == other.CoordUrl &&
               RelayUrl == other.RelayUrl &&
               (RelayAuthToken ?? "") == (other.RelayAuthToken ?? "") &&
               AllowInsecureTls == other.AllowInsecureTls;
    }

    public bool Equals(WanConfigModel? other) =>
        other != null && HasSameServerSettings(other) && AllowDirectInterface == other.AllowDirectInterface;

    public override bool Equals(object? obj) => Equals(obj as WanConfigModel);
    public override int GetHashCode() =>
        HashCode.Combine(CoordUrl, RelayUrl, RelayAuthToken ?? "", AllowInsecureTls, AllowDirectInterface);
}

public sealed class TrustedPeerModel
{
    [JsonPropertyName("device_id")]
    public string DeviceId { get; set; } = "";

    [JsonPropertyName("device_name")]
    public string DeviceName { get; set; } = "";

    [JsonPropertyName("cert_fingerprint")]
    public string CertFingerprint { get; set; } = "";

    [JsonPropertyName("endpoint_id")]
    public string EndpointId { get; set; } = "";

    [JsonPropertyName("device_code")]
    public string DeviceCode { get; set; } = "";

    [JsonPropertyName("last_relay_url")]
    public string LastRelayUrl { get; set; } = "";

    [JsonPropertyName("last_ticket")]
    public string LastTicket { get; set; } = "";

    [JsonPropertyName("last_connected_ms")]
    public ulong LastConnectedMs { get; set; }

    [JsonIgnore]
    public string FormattedCode =>
        DeviceCode.Length == 9
            ? $"{DeviceCode[..3]} {DeviceCode[3..6]} {DeviceCode[6..]}"
            : DeviceCode;
}

public sealed class DeviceProbeQueryModel
{
    [JsonPropertyName("id")]
    public string Id { get; set; } = "";

    [JsonPropertyName("target")]
    public string Target { get; set; } = "";

    [JsonPropertyName("pin")]
    public string Pin { get; set; } = "";

    [JsonPropertyName("endpoint_id")]
    public string EndpointId { get; set; } = "";
}

public sealed class DeviceProbeResultModel
{
    [JsonPropertyName("id")]
    public string Id { get; set; } = "";

    [JsonPropertyName("online")]
    public bool Online { get; set; }

    [JsonPropertyName("via")]
    public string Via { get; set; } = "offline";

    [JsonPropertyName("remote_name")]
    public string RemoteName { get; set; } = "";
}

public sealed class IdentitySnapshotModel
{
    [JsonPropertyName("active_peer_id")]
    public string? ActivePeerId { get; set; }

    [JsonPropertyName("active_tail_ip")]
    public string? ActiveTailIp { get; set; }

    [JsonPropertyName("device_id")]
    public string DeviceId { get; set; } = "";

    [JsonPropertyName("device_name")]
    public string DeviceName { get; set; } = "";

    [JsonPropertyName("device_code")]
    public string DeviceCode { get; set; } = "";

    [JsonPropertyName("formatted_code")]
    public string FormattedCode { get; set; } = "--- --- ---";

    [JsonPropertyName("endpoint_id")]
    public string EndpointId { get; set; } = "";

    [JsonPropertyName("host_ticket")]
    public string HostTicket { get; set; } = "";

    [JsonPropertyName("coord_status")]
    public string CoordStatus { get; set; } = "";

    [JsonPropertyName("wan_config")]
    public WanConfigModel WanConfig { get; set; } = new();

    [JsonPropertyName("trusted_peers")]
    public List<TrustedPeerModel> TrustedPeers { get; set; } = new();
}

public sealed record HostScreenPowerSnapshot(
    bool Supported = false,
    bool AllowedByHost = false,
    bool PhysicalLan = false,
    bool ScreenOffActive = false,
    string StatusHint = ""
);

public sealed class RemoteAppWindowBrief
{
    [JsonPropertyName("window_id")]
    public uint WindowId { get; set; }

    [JsonPropertyName("title")]
    public string Title { get; set; } = "";

    [JsonPropertyName("is_minimized")]
    public bool IsMinimized { get; set; }

    [JsonPropertyName("is_fullscreen")]
    public bool IsFullscreen { get; set; }

    [JsonPropertyName("location_hint")]
    public string LocationHint { get; set; } = "";
}

public sealed class RemoteAppSummary
{
    [JsonPropertyName("bundle_id")]
    public string BundleId { get; set; } = "";

    [JsonPropertyName("name")]
    public string Name { get; set; } = "";

    [JsonPropertyName("pid")]
    public uint Pid { get; set; }

    [JsonPropertyName("window_count")]
    public uint WindowCount { get; set; }

    [JsonPropertyName("icon_png_b64")]
    public string? IconPngB64 { get; set; }

    [JsonPropertyName("is_installed_only")]
    public bool IsInstalledOnly { get; set; }

    [JsonPropertyName("mru_rank")]
    public uint MruRank { get; set; }

    [JsonPropertyName("windows")]
    public List<RemoteAppWindowBrief> Windows { get; set; } = new();

    [JsonPropertyName("english_name")]
    public string EnglishName { get; set; } = "";

    [JsonPropertyName("cannot_quit")]
    public bool CannotQuit { get; set; }

    [JsonPropertyName("zoom_steps")]
    public int ZoomSteps { get; set; }

    [JsonPropertyName("is_zoomable")]
    public bool IsZoomable { get; set; }

    [JsonIgnore]
    public string UniqueId => $"{BundleId}-{Pid}";

    [JsonIgnore]
    public System.Windows.Media.ImageSource? DisplayIcon { get; set; }
}

public sealed class WindowTopologyItem : IEquatable<WindowTopologyItem>
{
    [JsonPropertyName("window_id")]
    public uint WindowId { get; set; }

    [JsonPropertyName("parent_window_id")]
    public uint ParentWindowId { get; set; }

    [JsonPropertyName("kind")]
    public int Kind { get; set; } // 0=MAIN, 1=POPUP/SECONDARY, 2=MENU/FLOATING_POPOVER

    [JsonPropertyName("rel_x")]
    public float RelX { get; set; }

    [JsonPropertyName("rel_y")]
    public float RelY { get; set; }

    [JsonPropertyName("width")]
    public float Width { get; set; }

    [JsonPropertyName("height")]
    public float Height { get; set; }

    [JsonPropertyName("title")]
    public string Title { get; set; } = "";

    [JsonPropertyName("icon_png_b64")]
    public string? IconPngB64 { get; set; }

    public bool Equals(WindowTopologyItem? other)
    {
        if (other is null) return false;
        return WindowId == other.WindowId &&
               ParentWindowId == other.ParentWindowId &&
               Kind == other.Kind &&
               MathF.Abs(RelX - other.RelX) < 0.5f &&
               MathF.Abs(RelY - other.RelY) < 0.5f &&
               MathF.Abs(Width - other.Width) < 0.5f &&
               MathF.Abs(Height - other.Height) < 0.5f &&
               Title == other.Title &&
               (IconPngB64 ?? "") == (other.IconPngB64 ?? "");
    }

    public override bool Equals(object? obj) => Equals(obj as WindowTopologyItem);
    public override int GetHashCode() => HashCode.Combine(WindowId, ParentWindowId, Kind, Title);
}

public sealed class ControlEventMessage
{
    [JsonPropertyName("type")]
    public string Type { get; set; } = "";

    [JsonPropertyName("window_id")]
    public uint? WindowId { get; set; }

    [JsonPropertyName("bundle_id")]
    public string? BundleId { get; set; }

    [JsonPropertyName("x")]
    public float? X { get; set; }

    [JsonPropertyName("y")]
    public float? Y { get; set; }

    [JsonPropertyName("width")]
    public float? Width { get; set; }

    [JsonPropertyName("height")]
    public float? Height { get; set; }

    [JsonPropertyName("event_type")]
    public int? EventType { get; set; }

    [JsonPropertyName("button")]
    public uint? Button { get; set; }

    [JsonPropertyName("click_count")]
    public uint? ClickCount { get; set; }

    [JsonPropertyName("modifiers")]
    public uint? Modifiers { get; set; }

    [JsonPropertyName("delta_x")]
    public float? DeltaX { get; set; }

    [JsonPropertyName("delta_y")]
    public float? DeltaY { get; set; }

    [JsonPropertyName("is_continuous")]
    public bool? IsContinuous { get; set; }

    [JsonPropertyName("scroll_phase")]
    public uint? ScrollPhase { get; set; }

    [JsonPropertyName("momentum_phase")]
    public uint? MomentumPhase { get; set; }

    [JsonPropertyName("key_code")]
    public uint? KeyCode { get; set; }

    [JsonPropertyName("is_down")]
    public bool? IsDown { get; set; }

    [JsonPropertyName("is_repeat")]
    public bool? IsRepeat { get; set; }

    [JsonPropertyName("text")]
    public string? Text { get; set; }

    [JsonPropertyName("app_bundle_id")]
    public string? AppBundleId { get; set; }

    [JsonPropertyName("title")]
    public string? Title { get; set; }

    [JsonPropertyName("subtitle")]
    public string? Subtitle { get; set; }

    [JsonPropertyName("body")]
    public string? Body { get; set; }

    [JsonPropertyName("badge_text")]
    public string? BadgeText { get; set; }

    [JsonPropertyName("kind")]
    public string? Kind { get; set; }

    [JsonPropertyName("hotspot_x")]
    public float? HotspotX { get; set; }

    [JsonPropertyName("hotspot_y")]
    public float? HotspotY { get; set; }

    [JsonPropertyName("content_hash")]
    public string? ContentHash { get; set; }

    [JsonPropertyName("clip_kind")]
    public int? ClipKind { get; set; }

    [JsonPropertyName("mime_type")]
    public string? MimeType { get; set; }

    [JsonPropertyName("image_b64")]
    public string? ImageB64 { get; set; }

    [JsonPropertyName("blob_id")]
    public string? BlobId { get; set; }

    [JsonPropertyName("local_path")]
    public string? LocalPath { get; set; }

    [JsonPropertyName("filename")]
    public string? Filename { get; set; }

    [JsonPropertyName("received_bytes")]
    public ulong? ReceivedBytes { get; set; }

    [JsonPropertyName("total_bytes")]
    public ulong? TotalBytes { get; set; }

    [JsonPropertyName("transfer_state")]
    public uint? TransferState { get; set; }

    [JsonPropertyName("link_mode")]
    public string? LinkMode { get; set; }

    [JsonPropertyName("link_transport")]
    public string? LinkTransport { get; set; }

    [JsonPropertyName("rtt_ms")]
    public uint? RttMs { get; set; }

    [JsonPropertyName("remote_addr")]
    public string? RemoteAddr { get; set; }

    [JsonPropertyName("peer_os")]
    public string? PeerOs { get; set; }

    [JsonPropertyName("physical_lan")]
    public bool? PhysicalLan { get; set; }

    [JsonPropertyName("screen_off")]
    public bool? ScreenOff { get; set; }

    [JsonPropertyName("supported")]
    public bool? Supported { get; set; }

    [JsonPropertyName("allowed_by_host")]
    public bool? AllowedByHost { get; set; }

    [JsonPropertyName("screen_off_active")]
    public bool? ScreenOffActive { get; set; }

    [JsonPropertyName("status_hint")]
    public string? StatusHint { get; set; }

    [JsonPropertyName("include_installed")]
    public bool? IncludeInstalled { get; set; }

    [JsonPropertyName("enabled")]
    public bool? Enabled { get; set; }

    [JsonPropertyName("canvas_width_pt")]
    public float? CanvasWidthPt { get; set; }

    [JsonPropertyName("canvas_height_pt")]
    public float? CanvasHeightPt { get; set; }

    [JsonPropertyName("device_pixel_ratio")]
    public float? DevicePixelRatio { get; set; }

    [JsonPropertyName("preferred_base_width")]
    public uint? PreferredBaseWidth { get; set; }

    [JsonPropertyName("device_kind")]
    public string? DeviceKind { get; set; }

    [JsonPropertyName("target_window_id")]
    public uint? TargetWindowId { get; set; }

    [JsonPropertyName("font_zoom_delta")]
    public int? FontZoomDelta { get; set; }

    [JsonPropertyName("has_default_zoom_override")]
    public bool? HasDefaultZoomOverride { get; set; }

    [JsonPropertyName("default_zoom_steps")]
    public int? DefaultZoomSteps { get; set; }

    [JsonPropertyName("height_overflow_policy")]
    public uint? HeightOverflowPolicy { get; set; }

    [JsonPropertyName("defer_restore_until_disconnect")]
    public bool? DeferRestoreUntilDisconnect { get; set; }

    [JsonPropertyName("has_disconnect_grace_override")]
    public bool? HasDisconnectGraceOverride { get; set; }

    [JsonPropertyName("disconnect_grace_secs")]
    public uint? DisconnectGraceSecs { get; set; }

    [JsonPropertyName("force_restore_all")]
    public bool? ForceRestoreAll { get; set; }

    [JsonPropertyName("action")]
    public int? Action { get; set; }

    [JsonPropertyName("pid")]
    public uint? Pid { get; set; }

    [JsonPropertyName("audio_enabled")]
    public bool? AudioEnabled { get; set; }

    [JsonPropertyName("mute_host")]
    public bool? MuteHost { get; set; }

    [JsonPropertyName("quality_mode")]
    public uint? QualityMode { get; set; }

    [JsonPropertyName("max_long_edge")]
    public uint? MaxLongEdge { get; set; }

    [JsonPropertyName("max_fps")]
    public uint? MaxFps { get; set; }

    [JsonPropertyName("max_bitrate_kbps")]
    public uint? MaxBitrateKbps { get; set; }

    [JsonPropertyName("prefer_hevc")]
    public bool? PreferHevc { get; set; }

    [JsonPropertyName("hevc_unsupported")]
    public bool? HevcUnsupported { get; set; }

    [JsonPropertyName("windows")]
    public List<WindowTopologyItem>? Windows { get; set; }

    [JsonPropertyName("apps")]
    public List<RemoteAppSummary>? Apps { get; set; }
}

public sealed class EncodedVideoPacket
{
    public byte Codec { get; init; }
    public byte Flags { get; init; }
    public uint WindowId { get; init; }
    public ulong TimestampUs { get; init; }
    public ushort Width { get; init; }
    public ushort Height { get; init; }
    public byte[] Data { get; init; } = Array.Empty<byte>();
}

public sealed class EncodedAudioPacket
{
    public byte Codec { get; init; }
    public byte Flags { get; init; }
    public byte Channels { get; init; }
    public uint SampleRate { get; init; }
    public ulong TimestampUs { get; init; }
    public byte[] Data { get; init; } = Array.Empty<byte>();
}

public sealed record VideoStreamTelemetry(
    string CodecName,
    int Fps,
    int HostFps,
    int MaxGapMs,
    double BitrateMbps,
    int EncodedWidth,
    int EncodedHeight,
    int LogicalWidth,
    int LogicalHeight,
    double ScaleRatio,
    double AvgDecodeMs,
    int LastFrameBytes,
    bool IsLastKeyframe,
    int SkippedBurstFrames,
    long UpdatedAtTicks
);

public sealed class LinkDiagReportModel
{
    [JsonPropertyName("ok")]
    public bool Ok { get; set; }

    [JsonPropertyName("error")]
    public string Error { get; set; } = "";

    [JsonPropertyName("is_live_session")]
    public bool IsLiveSession { get; set; }

    [JsonPropertyName("host_name")]
    public string HostName { get; set; } = "";

    [JsonPropertyName("host_os")]
    public string HostOs { get; set; } = "";

    [JsonPropertyName("link_mode")]
    public string LinkMode { get; set; } = "lan";

    [JsonPropertyName("link_transport")]
    public string LinkTransport { get; set; } = "";

    [JsonIgnore]
    public bool IsTailscale => LinkTransport is "tailscale" or "tailscale_pending";

    [JsonPropertyName("transport_protocol")]
    public string TransportProtocol { get; set; } = "";

    [JsonPropertyName("remote_addr")]
    public string RemoteAddr { get; set; } = "";

    [JsonPropertyName("is_ipv6")]
    public bool IsIpv6 { get; set; }

    [JsonPropertyName("local_has_ipv6")]
    public bool LocalHasIpv6 { get; set; }

    [JsonPropertyName("local_tun_detected")]
    public bool LocalTunDetected { get; set; }

    [JsonPropertyName("local_tun_interface")]
    public string LocalTunInterface { get; set; } = "";

    [JsonPropertyName("local_proxy_detected")]
    public bool LocalProxyDetected { get; set; }

    [JsonPropertyName("local_proxy_detail")]
    public string LocalProxyDetail { get; set; } = "";

    [JsonPropertyName("local_nat_type")]
    public string LocalNatType { get; set; } = "unknown";

    [JsonPropertyName("remote_nat_type")]
    public string RemoteNatType { get; set; } = "unknown";

    [JsonPropertyName("remote_has_ipv6")]
    public bool RemoteHasIpv6 { get; set; }

    [JsonPropertyName("remote_has_public_ipv4")]
    public bool RemoteHasPublicIpv4 { get; set; }

    [JsonPropertyName("same_lan_subnet_missed")]
    public bool SameLanSubnetMissed { get; set; }

    [JsonPropertyName("candidate_paths_count")]
    public uint CandidatePathsCount { get; set; }

    [JsonPropertyName("rtt_min_ms")]
    public uint RttMinMs { get; set; }

    [JsonPropertyName("rtt_avg_ms")]
    public uint RttAvgMs { get; set; }

    [JsonPropertyName("rtt_max_ms")]
    public uint RttMaxMs { get; set; }

    [JsonPropertyName("jitter_ms")]
    public uint JitterMs { get; set; }

    [JsonPropertyName("loss_percent")]
    public float LossPercent { get; set; }

    [JsonPropertyName("handshake_ms")]
    public uint HandshakeMs { get; set; }

    [JsonPropertyName("downlink_mbps")]
    public float DownlinkMbps { get; set; }

    [JsonPropertyName("probe_supported")]
    public bool ProbeSupported { get; set; }

    [JsonPropertyName("host_target_fps")]
    public uint HostTargetFps { get; set; }

    [JsonPropertyName("host_dynamic_res")]
    public bool HostDynamicRes { get; set; }

    [JsonPropertyName("host_screen_perm_ok")]
    public bool HostScreenPermOk { get; set; }

    [JsonPropertyName("host_input_perm_ok")]
    public bool HostInputPermOk { get; set; }

    [JsonPropertyName("host_active_streams")]
    public uint HostActiveStreams { get; set; }
}
