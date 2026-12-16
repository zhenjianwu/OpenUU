using System.Diagnostics;
using System.Text;

namespace OpenUU.Shared;

using OpenUU.Client;

public enum DiagHealthLevel
{
    Good,
    Warning,
    Critical
}

public sealed record DiagCheckItem(
    string Id,
    string CategoryTitle,
    DiagHealthLevel Level,
    string Headline,
    string PlainExplanation
);

public sealed record EvaluatedLinkDiagnosis(
    DiagHealthLevel OverallLevel,
    string HeroTitle,
    string HeroSummary,
    string PunchFailureSummary,
    string LocalEnvBadge,
    string RemoteEnvBadge,
    string ActiveProxyBadge,
    bool ShowGuidesExpandedByDefault,
    bool RecommendSmoothPreset,
    bool RecommendHighClarityPreset,
    IReadOnlyList<DiagCheckItem> Items
);

public static class LinkDiagnosisEvaluator
{
    public static string GetBadgeText(DiagHealthLevel level) => level switch
    {
        DiagHealthLevel.Good => L10n.T("diag.level_good"),
        DiagHealthLevel.Warning => L10n.T("diag.level_warn"),
        _ => L10n.T("diag.level_crit")
    };

    public static string NatLabel(string? natCode) => (natCode ?? "").Trim().ToLowerInvariant() switch
    {
        "cone" => L10n.T("diag.nat_cone"),
        "symmetric" => L10n.T("diag.nat_symmetric"),
        "udp_blocked" => L10n.T("diag.nat_udp_blocked"),
        _ => L10n.T("diag.nat_unknown")
    };

    public static string Ipv6StatusNote(bool localV6, bool remoteV6)
    {
        if (!localV6 && !remoteV6) return L10n.T("diag.v6_note_both_missing");
        if (!localV6 && remoteV6) return L10n.T("diag.v6_note_local_missing");
        if (localV6 && !remoteV6) return L10n.T("diag.v6_note_remote_missing");
        return L10n.T("diag.v6_yes");
    }

    public static (string Headline, string Detail, DiagHealthLevel Level) DiagnoseHolePunchFailure(LinkDiagReportModel report)
    {
        if (report.SameLanSubnetMissed)
        {
            return (
                L10n.T("diag.path_missed_lan_title"),
                L10n.T("diag.path_missed_lan_desc"),
                DiagHealthLevel.Critical
            );
        }

        string v6Note = Ipv6StatusNote(report.LocalHasIpv6, report.RemoteHasIpv6);
        string headline;
        string detail;

        if (report.LocalTunDetected)
        {
            headline = L10n.T("diag.path_relay_tun_title");
            detail = L10n.F("diag.path_relay_tun_desc", report.LocalTunInterface);
            if (!report.LocalHasIpv6 || !report.RemoteHasIpv6)
                detail += " " + v6Note;
        }
        else if (report.LocalHasIpv6 && report.RemoteHasIpv6)
        {
            headline = L10n.T("diag.punch_v6_blocked_title");
            detail = L10n.T("diag.punch_v6_blocked_desc");
        }
        else if (report.LocalNatType == "udp_blocked" || report.RemoteNatType == "udp_blocked")
        {
            headline = L10n.T("diag.punch_udp_blocked_title");
            detail = L10n.F("diag.punch_udp_blocked_desc", v6Note);
        }
        else if (report.LocalNatType == "symmetric" && report.RemoteNatType == "symmetric")
        {
            headline = L10n.T("diag.punch_both_sym_title");
            detail = L10n.F("diag.punch_both_sym_desc", v6Note);
        }
        else if (report.RemoteNatType == "symmetric")
        {
            headline = L10n.T("diag.punch_remote_sym_title");
            detail = L10n.F("diag.punch_remote_sym_desc", v6Note);
        }
        else if (report.LocalNatType == "symmetric")
        {
            headline = L10n.T("diag.punch_local_sym_title");
            detail = L10n.F("diag.punch_local_sym_desc", v6Note);
        }
        else
        {
            headline = L10n.T("diag.punch_cgnat_title");
            detail = L10n.F("diag.punch_cgnat_desc", v6Note);
        }

        if (!report.LocalTunDetected && report.LocalProxyDetected)
        {
            detail += " " + L10n.F("diag.proxy_relay_detour_note", report.LocalProxyDetail);
        }
        return (headline, detail, DiagHealthLevel.Warning);
    }

    public static EvaluatedLinkDiagnosis Evaluate(
        LinkDiagReportModel report,
        VideoStreamTelemetry? liveTelemetry,
        bool localHevcDecoderSupported = true
    )
    {
        string localV6Str = report.LocalHasIpv6 ? L10n.T("diag.v6_yes") : L10n.T("diag.v6_no");
        string remoteV6Str = report.RemoteHasIpv6 ? L10n.T("diag.v6_yes") : L10n.T("diag.v6_no");
        string localBadge = L10n.F("diag.env_local_badge", localV6Str, NatLabel(report.LocalNatType));
        string remoteBadge = L10n.F("diag.env_remote_badge", remoteV6Str, NatLabel(report.RemoteNatType));

        string proxyBadge = (report.LocalTunDetected, report.LocalProxyDetected) switch
        {
            (true, true) => $"{report.LocalTunInterface} · {report.LocalProxyDetail}",
            (true, false) => report.LocalTunInterface,
            (false, true) => report.LocalProxyDetail,
            _ => ""
        };

        if (!report.Ok)
        {
            string errText = L10n.TranslateCoreMessage(report.Error);
            string extraHint = report.LocalTunDetected
                ? L10n.F("diag.fail_hint_tun", report.LocalTunInterface)
                : (report.LocalProxyDetected
                    ? L10n.F("diag.proxy_relay_detour_note", report.LocalProxyDetail)
                    : L10n.T("diag.fail_hint_general"));
            var punch = DiagnoseHolePunchFailure(report);
            return new EvaluatedLinkDiagnosis(
                DiagHealthLevel.Critical,
                L10n.T("diag.fail_hero_title"),
                $"{errText} — {extraHint}",
                punch.Headline,
                localBadge,
                remoteBadge,
                proxyBadge,
                true,
                false,
                false,
                Array.Empty<DiagCheckItem>()
            );
        }

        // 1. Path & Routing Check
        bool isRelay = report.LinkMode == "wan_relay";
        bool isLan = report.LinkMode == "lan";
        string punchSummary = "";
        DiagCheckItem pathItem;
        if (report.IsTailscale)
        {
            pathItem = new DiagCheckItem("path", L10n.T("diag.cat_path"),
                isRelay ? DiagHealthLevel.Warning : DiagHealthLevel.Good,
                StreamNetworkTierExtensions.Parse(report.LinkMode).RouteLabel(report.LinkTransport),
                L10n.T("tail.sample"));
        }
        else if (isLan)
        {
            pathItem = new DiagCheckItem(
                "path",
                L10n.T("diag.cat_path"),
                DiagHealthLevel.Good,
                L10n.T("diag.path_lan_title"),
                L10n.T("diag.path_lan_desc")
            );
        }
        else if (!isRelay)
        {
            string modeTitle = report.IsIpv6
                ? L10n.T("diag.path_p2p_v6_title")
                : L10n.T("diag.path_p2p_v4_title");
            string desc = L10n.T("diag.path_p2p_desc");
            if (report.LocalTunDetected)
                desc += " " + L10n.F("diag.path_tun_note", report.LocalTunInterface);
            pathItem = new DiagCheckItem("path", L10n.T("diag.cat_path"), DiagHealthLevel.Good, modeTitle, desc);
        }
        else
        {
            var punch = DiagnoseHolePunchFailure(report);
            punchSummary = $"{punch.Headline} — {punch.Detail}";
            pathItem = new DiagCheckItem(
                "path",
                L10n.T("diag.cat_path"),
                punch.Level,
                punch.Headline,
                punch.Detail
            );
        }

        // 2. Latency, Jitter & Bandwidth Check
        uint rttSpread = report.RttMaxMs > report.RttMinMs ? (report.RttMaxMs - report.RttMinMs) : 0;
        bool liveIdle = liveTelemetry == null || Stopwatch.GetElapsedTime(liveTelemetry.UpdatedAtTicks).TotalSeconds >= 1.2;
        int liveSpike = (!liveIdle && liveTelemetry != null) ? liveTelemetry.MaxGapMs : 0;

        bool hasSevereJitterOrLoss = report.LossPercent >= 2.0f
            || report.JitterMs >= 42
            || rttSpread >= 95
            || liveSpike >= 190;
        bool hasHighLatency = report.RttAvgMs >= 125;
        bool hasLowBandwidth = report.ProbeSupported && report.DownlinkMbps > 0 && report.DownlinkMbps < 2.4f;

        DiagCheckItem latencyItem;
        if (hasSevereJitterOrLoss)
        {
            latencyItem = new DiagCheckItem(
                "latency",
                L10n.T("diag.cat_lag"),
                DiagHealthLevel.Critical,
                L10n.F("diag.lag_jitter_title", (int)report.RttAvgMs, (int)report.RttMaxMs),
                L10n.F("diag.lag_jitter_desc", (int)report.JitterMs, $"{report.LossPercent:F1}")
            );
        }
        else if (hasHighLatency)
        {
            latencyItem = new DiagCheckItem(
                "latency",
                L10n.T("diag.cat_lag"),
                DiagHealthLevel.Warning,
                L10n.F("diag.lag_high_rtt_title", (int)report.RttAvgMs),
                L10n.T("diag.lag_high_rtt_desc")
            );
        }
        else if (hasLowBandwidth)
        {
            latencyItem = new DiagCheckItem(
                "latency",
                L10n.T("diag.cat_lag"),
                DiagHealthLevel.Warning,
                L10n.F("diag.lag_low_bw_title", $"{report.DownlinkMbps:F1}"),
                L10n.T("diag.lag_low_bw_desc")
            );
        }
        else
        {
            string bwText = report.DownlinkMbps > 0 ? $"{report.DownlinkMbps:F1} Mbps" : L10n.T("diag.bw_sufficient");
            latencyItem = new DiagCheckItem(
                "latency",
                L10n.T("diag.cat_lag"),
                DiagHealthLevel.Good,
                L10n.F("diag.lag_good_title", (int)report.RttAvgMs, bwText),
                L10n.F("diag.lag_good_desc", (int)report.JitterMs)
            );
        }

        // 3. Clarity & Codec Check
        DiagCheckItem clarityItem;
        bool isScaledDownBlur = false;
        bool canOfferHighClarityPreset = false;
        if (liveTelemetry != null && liveTelemetry.LogicalWidth > 0)
        {
            bool isMacHost = report.HostOs.Contains("mac", StringComparison.OrdinalIgnoreCase);
            double expectedScale = isMacHost ? 1.55 : 0.92;
            if (liveTelemetry.ScaleRatio < expectedScale)
            {
                isScaledDownBlur = true;
                canOfferHighClarityPreset = true;
                int pct = Math.Clamp((int)Math.Round((liveTelemetry.ScaleRatio / (isMacHost ? 2.0 : 1.0)) * 100.0), 25, 99);
                clarityItem = new DiagCheckItem(
                    "clarity",
                    L10n.T("diag.cat_clarity"),
                    DiagHealthLevel.Warning,
                    L10n.F("diag.clarity_scaled_title", pct),
                    L10n.F("diag.clarity_scaled_desc", $"{liveTelemetry.EncodedWidth}×{liveTelemetry.EncodedHeight}", liveTelemetry.CodecName)
                );
            }
            else if (isRelay && liveTelemetry.CodecName == "H.264")
            {
                string desc = !localHevcDecoderSupported
                    ? L10n.T("diag.clarity_win_no_hevc_desc")
                    : L10n.T("diag.clarity_h264_relay_desc");
                clarityItem = new DiagCheckItem(
                    "clarity",
                    L10n.T("diag.cat_clarity"),
                    DiagHealthLevel.Warning,
                    L10n.T("diag.clarity_h264_relay_title"),
                    desc
                );
            }
            else
            {
                clarityItem = new DiagCheckItem(
                    "clarity",
                    L10n.T("diag.cat_clarity"),
                    DiagHealthLevel.Good,
                    L10n.F("diag.clarity_live_good_title", $"{liveTelemetry.EncodedWidth}×{liveTelemetry.EncodedHeight}", liveTelemetry.CodecName),
                    L10n.T("diag.clarity_live_good_desc")
                );
            }
        }
        else
        {
            float mbps = report.DownlinkMbps;
            if ((report.ProbeSupported && mbps >= 8.0f && !isRelay) || isLan)
            {
                clarityItem = new DiagCheckItem(
                    "clarity",
                    L10n.T("diag.cat_clarity"),
                    DiagHealthLevel.Good,
                    L10n.T("diag.clarity_pred_uhd_title"),
                    L10n.T("diag.clarity_pred_uhd_desc")
                );
            }
            else if (!report.ProbeSupported || mbps >= 3.0f)
            {
                var level = isRelay && report.HostDynamicRes ? DiagHealthLevel.Warning : DiagHealthLevel.Good;
                string title = isRelay ? L10n.T("diag.clarity_pred_relay_ok_title") : L10n.T("diag.clarity_pred_hd_title");
                string desc = isRelay ? L10n.T("diag.clarity_pred_relay_ok_desc") : L10n.T("diag.clarity_pred_hd_desc");
                if (isRelay && !localHevcDecoderSupported)
                    desc += " " + L10n.T("diag.clarity_win_no_hevc_desc");
                if (isRelay && report.HostDynamicRes)
                    canOfferHighClarityPreset = true;
                clarityItem = new DiagCheckItem("clarity", L10n.T("diag.cat_clarity"), level, title, desc);
            }
            else
            {
                canOfferHighClarityPreset = true;
                clarityItem = new DiagCheckItem(
                    "clarity",
                    L10n.T("diag.cat_clarity"),
                    DiagHealthLevel.Warning,
                    L10n.F("diag.clarity_pred_low_title", $"{mbps:F1}"),
                    L10n.T("diag.clarity_pred_low_desc")
                );
            }
        }

        // 4. Dual-End Hardware & Permissions Check
        bool missingPerm = report.ProbeSupported && (!report.HostScreenPermOk || !report.HostInputPermOk);
        bool slowDecode = (liveTelemetry?.AvgDecodeMs ?? 0) >= 16.5;
        DiagCheckItem deviceItem;
        if (missingPerm)
        {
            deviceItem = new DiagCheckItem(
                "device",
                L10n.T("diag.cat_device"),
                DiagHealthLevel.Critical,
                L10n.T("diag.dev_perm_missing_title"),
                L10n.T("diag.dev_perm_missing_desc")
            );
        }
        else if (slowDecode && liveTelemetry != null)
        {
            deviceItem = new DiagCheckItem(
                "device",
                L10n.T("diag.cat_device"),
                DiagHealthLevel.Warning,
                L10n.F("diag.dev_slow_decode_title", $"{liveTelemetry.AvgDecodeMs:F1}"),
                L10n.T("diag.dev_slow_decode_desc")
            );
        }
        else if (!report.ProbeSupported)
        {
            deviceItem = new DiagCheckItem(
                "device",
                L10n.T("diag.cat_device"),
                DiagHealthLevel.Good,
                L10n.T("diag.dev_legacy_host_title"),
                L10n.T("diag.dev_legacy_host_desc")
            );
        }
        else
        {
            int fpsCap = report.HostTargetFps > 0 ? (int)report.HostTargetFps : 45;
            deviceItem = new DiagCheckItem(
                "device",
                L10n.T("diag.cat_device"),
                DiagHealthLevel.Good,
                L10n.F("diag.dev_good_title", fpsCap),
                L10n.T("diag.dev_good_desc")
            );
        }

        var items = new[] { pathItem, latencyItem, clarityItem, deviceItem };
        var overall = items.Any(i => i.Level == DiagHealthLevel.Critical)
            ? DiagHealthLevel.Critical
            : (items.Any(i => i.Level == DiagHealthLevel.Warning) ? DiagHealthLevel.Warning : DiagHealthLevel.Good);

        string heroTitle;
        string heroSummary;
        if (missingPerm)
        {
            heroTitle = L10n.T("diag.hero_perm_title");
            heroSummary = L10n.T("diag.dev_perm_missing_desc");
        }
        else if (!report.IsTailscale && report.SameLanSubnetMissed)
        {
            heroTitle = L10n.T("diag.hero_missed_lan_title");
            heroSummary = L10n.T("diag.path_missed_lan_desc");
        }
        else if (hasSevereJitterOrLoss)
        {
            heroTitle = L10n.T("diag.hero_jitter_title");
            heroSummary = latencyItem.PlainExplanation;
        }
        else if (isScaledDownBlur)
        {
            heroTitle = L10n.T("diag.hero_blur_title");
            heroSummary = clarityItem.PlainExplanation;
        }
        else if (hasLowBandwidth || isRelay)
        {
            heroTitle = report.IsTailscale ? pathItem.Headline : L10n.T("diag.hero_relay_title");
            heroSummary = pathItem.PlainExplanation;
        }
        else if (hasHighLatency)
        {
            heroTitle = L10n.T("diag.hero_high_rtt_title");
            heroSummary = latencyItem.PlainExplanation;
        }
        else
        {
            heroTitle = L10n.T("diag.hero_excellent_title");
            heroSummary = L10n.T("diag.hero_excellent_desc");
        }

        bool recSmooth = hasSevereJitterOrLoss || hasLowBandwidth || hasHighLatency || slowDecode;
        bool recHigh = canOfferHighClarityPreset && !hasSevereJitterOrLoss && (report.DownlinkMbps >= 2.0f || !report.ProbeSupported);
        bool showGuides = !report.IsTailscale && (isRelay || report.LocalTunDetected || report.LocalProxyDetected);

        return new EvaluatedLinkDiagnosis(
            overall,
            heroTitle,
            heroSummary,
            punchSummary,
            localBadge,
            remoteBadge,
            proxyBadge,
            showGuides,
            recSmooth,
            recHigh,
            items
        );
    }

    private static string? ExtractHostFromUrl(string raw)
    {
        string trimmed = (raw ?? "").Trim();
        if (string.IsNullOrEmpty(trimmed)) return null;
        if (Uri.TryCreate(trimmed, UriKind.Absolute, out var uri) && !string.IsNullOrEmpty(uri.Host))
        {
            return uri.Host.TrimEnd('.').ToLowerInvariant();
        }
        return null;
    }

    private static bool IsIpv4Literal(string host)
    {
        var parts = host.Split('.');
        return parts.Length == 4 && parts.All(p => byte.TryParse(p, out _));
    }

    private static readonly string[] StunDomains =
    {
        "stun.chat.bilibili.com", "stun.cloudflare.com", "stun.relay.metered.ca",
        "stun.douyucdn.cn", "stun.sipgate.net", "openuu-relay.1kb.ren"
    };

    public static (List<string> Suffixes, List<string> ExactDomains, List<string> IpCidrs) CollectDirectDomains(
        string coordUrl,
        string relayUrl
    )
    {
        var suffixes = new List<string> { "1kb.ren" };
        var exact = new List<string>();
        var ips = new List<string>();

        var rawItems = new List<string> { coordUrl ?? "" };
        if (!string.IsNullOrWhiteSpace(relayUrl))
        {
            rawItems.AddRange(relayUrl.Split(new[] { ',', ';', ' ', '\t', '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries));
        }

        foreach (var item in rawItems)
        {
            string? host = ExtractHostFromUrl(item);
            if (string.IsNullOrEmpty(host)) continue;
            if (host == "1kb.ren" || host.EndsWith(".1kb.ren", StringComparison.OrdinalIgnoreCase))
                continue;
            if (IsIpv4Literal(host))
            {
                string cidr = $"{host}/32";
                if (!ips.Contains(cidr)) ips.Add(cidr);
            }
            else if (!host.Contains(':'))
            {
                if (!exact.Contains(host)) exact.Add(host);
            }
        }

        foreach (var stun in StunDomains)
        {
            if (!exact.Contains(stun)) exact.Add(stun);
        }

        return (suffixes, exact, ips);
    }

    public static string BuildProxyDirectRulesSnippet(
        string coordUrl,
        string relayUrl
    )
    {
        var (suffixes, exact, ips) = CollectDirectDomains(coordUrl, relayUrl);
        var sb = new StringBuilder();
        sb.AppendLine("# OpenUU Direct Rules (Clash / Mihomo / Surge)");
        sb.AppendLine("- PROCESS-NAME,OpenUU.exe,DIRECT");
        sb.AppendLine("- PROCESS-NAME,OpenUU,DIRECT");
        sb.AppendLine("- PROCESS-NAME,OpenUUProxy,DIRECT");
        foreach (var s in suffixes)
            sb.AppendLine($"- DOMAIN-SUFFIX,{s},DIRECT");
        foreach (var d in exact)
            sb.AppendLine($"- DOMAIN,{d},DIRECT");
        foreach (var ip in ips)
            sb.AppendLine($"- IP-CIDR,{ip},DIRECT,no-resolve");
        return sb.ToString().TrimEnd();
    }

    public static string BuildRouterAiPrompt(
        LinkDiagReportModel report,
        EvaluatedLinkDiagnosis evaluated
    )
    {
        string localV6 = report.LocalHasIpv6 ? L10n.T("diag.v6_yes") : L10n.T("diag.v6_no");
        string remoteV6 = report.RemoteHasIpv6 ? L10n.T("diag.v6_yes") : L10n.T("diag.v6_no");
        string localDesc = $"{localV6}, {NatLabel(report.LocalNatType)}";
        string remoteDesc = $"{remoteV6}, {NatLabel(report.RemoteNatType)}";
        string punchReason = string.IsNullOrEmpty(evaluated.PunchFailureSummary) ? evaluated.HeroSummary : evaluated.PunchFailureSummary;
        string hostOs = string.IsNullOrEmpty(report.HostOs) ? "Desktop" : report.HostOs;
        return L10n.F("diag.router_ai_prompt_tpl", localDesc, hostOs, remoteDesc, punchReason);
    }

    public static string BuildProxyAiPrompt(
        LinkDiagReportModel report,
        EvaluatedLinkDiagnosis evaluated,
        string coordUrl,
        string relayUrl
    )
    {
        var (suffixes, exact, ips) = CollectDirectDomains(coordUrl, relayUrl);
        var domainItems = suffixes.Select(s => $"*.{s}")
            .Concat(exact.Except(StunDomains, StringComparer.OrdinalIgnoreCase))
            .Concat(ips);
        string domainSummary = string.Join(", ", domainItems);
        string detectedText = string.IsNullOrEmpty(evaluated.ActiveProxyBadge) ? "System Proxy / TUN" : evaluated.ActiveProxyBadge;
        string procList = "OpenUU.exe (macOS: OpenUU, OpenUUApp, OpenUUProxy)";
        return L10n.F("diag.proxy_ai_prompt_tpl", "Windows", detectedText, procList, domainSummary,
            string.Join(", ", StunDomains));
    }

    public static string BuildCopyableReport(
        ManagedRemoteDevice device,
        LinkDiagReportModel report,
        VideoStreamTelemetry? liveTelemetry,
        EvaluatedLinkDiagnosis evaluated
    )
    {
        var sb = new StringBuilder();
        sb.AppendLine($"=== OpenUU {L10n.T("nav.diagnostics")} ===");
        sb.AppendLine($"{device.Alias} ({device.FormattedTarget})");
        sb.AppendLine($"[{GetBadgeText(evaluated.OverallLevel)}] {evaluated.HeroTitle}");
        sb.AppendLine(evaluated.HeroSummary);
        sb.AppendLine($"{evaluated.LocalEnvBadge} | {evaluated.RemoteEnvBadge}");
        sb.AppendLine();
        foreach (var item in evaluated.Items)
        {
            sb.AppendLine($"• [{item.CategoryTitle}] {item.Headline}");
            sb.AppendLine($"  {item.PlainExplanation}");
        }
        if (report.Ok)
        {
            sb.AppendLine();
            sb.AppendLine("--- Technical Metrics ---");
            sb.AppendLine($"Mode: {report.LinkMode} | Proto: {report.TransportProtocol} | Remote: {report.RemoteAddr}");
            sb.AppendLine($"RTT min/avg/max: {report.RttMinMs}/{report.RttAvgMs}/{report.RttMaxMs} ms | Jitter: {report.JitterMs} ms | Loss: {report.LossPercent:F1}% | Downlink: {report.DownlinkMbps:F1} Mbps");
            sb.AppendLine($"Local IPv6: {report.LocalHasIpv6} | Local NAT: {report.LocalNatType} | Remote IPv6: {report.RemoteHasIpv6} | Remote NAT: {report.RemoteNatType}");
            sb.AppendLine($"Local TUN: {(report.LocalTunDetected ? report.LocalTunInterface : "none")} | Local Proxy: {(report.LocalProxyDetected ? report.LocalProxyDetail : "none")}");
            if (liveTelemetry != null)
            {
                sb.AppendLine($"Live Stream: {liveTelemetry.CodecName} {liveTelemetry.EncodedWidth}x{liveTelemetry.EncodedHeight} (logical {liveTelemetry.LogicalWidth}x{liveTelemetry.LogicalHeight}, scale {liveTelemetry.ScaleRatio:F2}x) | FPS {liveTelemetry.Fps}/{liveTelemetry.HostFps} | {liveTelemetry.BitrateMbps:F2} Mbps | MaxGap {liveTelemetry.MaxGapMs} ms | Decode {liveTelemetry.AvgDecodeMs:F2} ms");
            }
        }
        return sb.ToString();
    }
}
