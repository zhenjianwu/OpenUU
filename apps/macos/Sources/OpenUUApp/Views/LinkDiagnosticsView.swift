import AppKit
import SwiftUI

// ============================================================================
// TAB 3: 链路检测 (Plain-Language Link Health, Jitter, Clarity & Tuning)
// ============================================================================

enum DiagHealthLevel: Equatable {
    case good
    case warning
    case critical

    var color: Color {
        switch self {
        case .good: return .green
        case .warning: return .orange
        case .critical: return .red
        }
    }

    var icon: String {
        switch self {
        case .good: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .critical: return "xmark.octagon.fill"
        }
    }

    var badgeText: String {
        switch self {
        case .good: return L10n.t("diag.level_good")
        case .warning: return L10n.t("diag.level_warn")
        case .critical: return L10n.t("diag.level_crit")
        }
    }
}

struct DiagCheckItem: Identifiable {
    let id: String
    let icon: String
    let categoryTitle: String
    let level: DiagHealthLevel
    let headline: String
    let plainExplanation: String
}

struct EvaluatedLinkDiagnosis {
    let overallLevel: DiagHealthLevel
    let heroTitle: String
    let heroSummary: String
    let punchFailureSummary: String
    let localEnvBadge: String
    let remoteEnvBadge: String
    let activeProxyBadge: String
    let showGuidesExpandedByDefault: Bool
    let recommendSmoothPreset: Bool
    let recommendHighClarityPreset: Bool
    let items: [DiagCheckItem]
}

private extension LinkDiagReportModel {
    var sampledLink: SessionLink? {
        guard let tier = StreamNetworkTier(rawValue: link_mode) else { return nil }
        return SessionLink(tier: tier, transport: link_transport)
    }
}

enum LinkDiagnosisEvaluator {
    static func natLabel(_ natCode: String) -> String {
        switch natCode.lowercased() {
        case "cone": return L10n.t("diag.nat_cone")
        case "symmetric": return L10n.t("diag.nat_symmetric")
        case "udp_blocked": return L10n.t("diag.nat_udp_blocked")
        default: return L10n.t("diag.nat_unknown")
        }
    }

    static func ipv6StatusNote(localV6: Bool, remoteV6: Bool) -> String {
        if !localV6 && !remoteV6 {
            return L10n.t("diag.v6_note_both_missing")
        } else if !localV6 && remoteV6 {
            return L10n.t("diag.v6_note_local_missing")
        } else if localV6 && !remoteV6 {
            return L10n.t("diag.v6_note_remote_missing")
        } else {
            return L10n.t("diag.v6_yes")
        }
    }

    static func diagnoseHolePunchFailure(report: LinkDiagReportModel) -> (headline: String, detail: String, level: DiagHealthLevel) {
        if report.same_lan_subnet_missed {
            return (
                L10n.t("diag.path_missed_lan_title"),
                L10n.t("diag.path_missed_lan_desc"),
                .critical
            )
        }

        let v6Note = ipv6StatusNote(localV6: report.local_has_ipv6, remoteV6: report.remote_has_ipv6)
        var headline: String
        var detail: String

        if report.local_tun_detected {
            headline = L10n.t("diag.path_relay_tun_title")
            detail = L10n.f("diag.path_relay_tun_desc", report.local_tun_interface)
            if !report.local_has_ipv6 || !report.remote_has_ipv6 {
                detail += " " + v6Note
            }
        } else if report.local_has_ipv6 && report.remote_has_ipv6 {
            headline = L10n.t("diag.punch_v6_blocked_title")
            detail = L10n.t("diag.punch_v6_blocked_desc")
        } else if report.local_nat_type == "udp_blocked" || report.remote_nat_type == "udp_blocked" {
            headline = L10n.t("diag.punch_udp_blocked_title")
            detail = L10n.f("diag.punch_udp_blocked_desc", v6Note)
        } else if report.local_nat_type == "symmetric" && report.remote_nat_type == "symmetric" {
            headline = L10n.t("diag.punch_both_sym_title")
            detail = L10n.f("diag.punch_both_sym_desc", v6Note)
        } else if report.remote_nat_type == "symmetric" {
            headline = L10n.t("diag.punch_remote_sym_title")
            detail = L10n.f("diag.punch_remote_sym_desc", v6Note)
        } else if report.local_nat_type == "symmetric" {
            headline = L10n.t("diag.punch_local_sym_title")
            detail = L10n.f("diag.punch_local_sym_desc", v6Note)
        } else {
            headline = L10n.t("diag.punch_cgnat_title")
            detail = L10n.f("diag.punch_cgnat_desc", v6Note)
        }

        if !report.local_tun_detected && report.local_proxy_detected {
            detail += " " + L10n.f("diag.proxy_relay_detour_note", report.local_proxy_detail)
        }
        return (headline, detail, .warning)
    }

    static func evaluate(
        report: LinkDiagReportModel,
        liveTelemetry: VideoStreamTelemetry?
    ) -> EvaluatedLinkDiagnosis {
        let localV6Str = report.local_has_ipv6 ? L10n.t("diag.v6_yes") : L10n.t("diag.v6_no")
        let remoteV6Str = report.remote_has_ipv6 ? L10n.t("diag.v6_yes") : L10n.t("diag.v6_no")
        let localBadge = L10n.f("diag.env_local_badge", localV6Str, natLabel(report.local_nat_type))
        let remoteBadge = L10n.f("diag.env_remote_badge", remoteV6Str, natLabel(report.remote_nat_type))

        let proxyBadge: String = {
            if report.local_tun_detected && report.local_proxy_detected {
                return "\(report.local_tun_interface) · \(report.local_proxy_detail)"
            } else if report.local_tun_detected {
                return report.local_tun_interface
            } else if report.local_proxy_detected {
                return report.local_proxy_detail
            } else {
                return ""
            }
        }()

        if !report.ok {
            let errText = L10n.translateCoreMessage(report.error)
            var extraHint = L10n.t("diag.fail_hint_general")
            if report.local_tun_detected {
                extraHint = L10n.f("diag.fail_hint_tun", report.local_tun_interface)
            } else if report.local_proxy_detected {
                extraHint = L10n.f("diag.proxy_relay_detour_note", report.local_proxy_detail)
            }
            let punch = diagnoseHolePunchFailure(report: report)
            return EvaluatedLinkDiagnosis(
                overallLevel: .critical,
                heroTitle: L10n.t("diag.fail_hero_title"),
                heroSummary: "\(errText) — \(extraHint)",
                punchFailureSummary: punch.headline,
                localEnvBadge: localBadge,
                remoteEnvBadge: remoteBadge,
                activeProxyBadge: proxyBadge,
                showGuidesExpandedByDefault: true,
                recommendSmoothPreset: false,
                recommendHighClarityPreset: false,
                items: []
            )
        }

        // 1. Path & Routing Check (近道还是绕远路 + 打洞失败具体原因)
        let pathItem: DiagCheckItem
        let link = report.sampledLink
        let isRelay = report.link_mode == "wan_relay" && link?.isPending != true
        let isLan = report.link_mode == "lan"
        var punchSummary = ""
        if let link, link.isTailscale {
            let detail = link.isPending ? "diag.ts_pending" : (isRelay ? "diag.ts_relay" : "diag.ts_direct")
            pathItem = DiagCheckItem(
                id: "path",
                icon: "point.3.connected.trianglepath.dotted",
                categoryTitle: L10n.t("diag.cat_path"),
                level: isRelay || link.isPending ? .warning : .good,
                headline: link.label,
                plainExplanation: L10n.t(detail)
            )
        } else if isLan {
            pathItem = DiagCheckItem(
                id: "path",
                icon: "point.3.connected.trianglepath.dotted",
                categoryTitle: L10n.t("diag.cat_path"),
                level: .good,
                headline: L10n.t("diag.path_lan_title"),
                plainExplanation: L10n.t("diag.path_lan_desc")
            )
        } else if !isRelay {
            let modeTitle = report.is_ipv6
                ? L10n.t("diag.path_p2p_v6_title")
                : L10n.t("diag.path_p2p_v4_title")
            var desc = L10n.t("diag.path_p2p_desc")
            if report.local_tun_detected {
                desc += " " + L10n.f("diag.path_tun_note", report.local_tun_interface)
            }
            pathItem = DiagCheckItem(
                id: "path",
                icon: "point.3.connected.trianglepath.dotted",
                categoryTitle: L10n.t("diag.cat_path"),
                level: .good,
                headline: modeTitle,
                plainExplanation: desc
            )
        } else {
            let punch = diagnoseHolePunchFailure(report: report)
            punchSummary = "\(punch.headline) — \(punch.detail)"
            pathItem = DiagCheckItem(
                id: "path",
                icon: "point.3.connected.trianglepath.dotted",
                categoryTitle: L10n.t("diag.cat_path"),
                level: punch.level,
                headline: punch.headline,
                plainExplanation: punch.detail
            )
        }

        // 2. Lag, Jitter & Bandwidth Check (为什么卡顿/不跟手)
        let rttSpread = report.rtt_max_ms > report.rtt_min_ms ? (report.rtt_max_ms - report.rtt_min_ms) : 0
        let liveIdle: Bool = {
            guard let t = liveTelemetry else { return true }
            return (CFAbsoluteTimeGetCurrent() - t.updatedAt) >= 1.2
        }()
        let liveSpike = (!liveIdle ? (liveTelemetry?.maxGapMs ?? 0) : 0)
        let hasSevereJitterOrLoss = report.loss_percent >= 2.0
            || report.jitter_ms >= 42
            || rttSpread >= 95
            || liveSpike >= 190
        let hasHighLatency = report.rtt_avg_ms >= 125
        let hasLowBandwidth = report.probe_supported && report.downlink_mbps > 0 && report.downlink_mbps < 2.4

        let latencyItem: DiagCheckItem
        if hasSevereJitterOrLoss {
            latencyItem = DiagCheckItem(
                id: "latency",
                icon: "waveform.path.ecg",
                categoryTitle: L10n.t("diag.cat_lag"),
                level: .critical,
                headline: L10n.f("diag.lag_jitter_title", Int(report.rtt_avg_ms), Int(report.rtt_max_ms)),
                plainExplanation: L10n.f(
                    "diag.lag_jitter_desc",
                    Int(report.jitter_ms),
                    String(format: "%.1f", report.loss_percent)
                )
            )
        } else if hasHighLatency {
            latencyItem = DiagCheckItem(
                id: "latency",
                icon: "waveform.path.ecg",
                categoryTitle: L10n.t("diag.cat_lag"),
                level: .warning,
                headline: L10n.f("diag.lag_high_rtt_title", Int(report.rtt_avg_ms)),
                plainExplanation: L10n.t("diag.lag_high_rtt_desc")
            )
        } else if hasLowBandwidth {
            latencyItem = DiagCheckItem(
                id: "latency",
                icon: "waveform.path.ecg",
                categoryTitle: L10n.t("diag.cat_lag"),
                level: .warning,
                headline: L10n.f("diag.lag_low_bw_title", String(format: "%.1f", report.downlink_mbps)),
                plainExplanation: L10n.t("diag.lag_low_bw_desc")
            )
        } else {
            let bwText = report.downlink_mbps > 0
                ? String(format: "%.1f Mbps", report.downlink_mbps)
                : L10n.t("diag.bw_sufficient")
            latencyItem = DiagCheckItem(
                id: "latency",
                icon: "waveform.path.ecg",
                categoryTitle: L10n.t("diag.cat_lag"),
                level: .good,
                headline: L10n.f("diag.lag_good_title", Int(report.rtt_avg_ms), bwText),
                plainExplanation: L10n.f("diag.lag_good_desc", Int(report.jitter_ms))
            )
        }

        // 3. Clarity & Codec Check (为什么画面不清晰/字发虚)
        let clarityItem: DiagCheckItem
        var isScaledDownBlur = false
        var canOfferHighClarityPreset = false
        if let tele = liveTelemetry, tele.logicalWidth > 0 {
            let isMacHost = report.host_os.lowercased().contains("mac")
            // On Retina Mac Hosts full sharpness is ~1.8-2.0x; on 1x PC/Mac monitors full sharpness is ~1.0x.
            let expectedScale = isMacHost ? 1.55 : 0.92
            if tele.scaleRatio < expectedScale {
                isScaledDownBlur = true
                canOfferHighClarityPreset = true
                let pct = min(99, max(25, Int((tele.scaleRatio / (isMacHost ? 2.0 : 1.0)) * 100.0)))
                clarityItem = DiagCheckItem(
                    id: "clarity",
                    icon: "sparkles.tv",
                    categoryTitle: L10n.t("diag.cat_clarity"),
                    level: .warning,
                    headline: L10n.f("diag.clarity_scaled_title", pct),
                    plainExplanation: L10n.f(
                        "diag.clarity_scaled_desc",
                        "\(tele.encodedWidth)×\(tele.encodedHeight)",
                        tele.codecName
                    )
                )
            } else if isRelay && tele.codecName == "H.264" {
                clarityItem = DiagCheckItem(
                    id: "clarity",
                    icon: "sparkles.tv",
                    categoryTitle: L10n.t("diag.cat_clarity"),
                    level: .warning,
                    headline: L10n.t("diag.clarity_h264_relay_title"),
                    plainExplanation: L10n.t("diag.clarity_h264_relay_desc")
                )
            } else {
                clarityItem = DiagCheckItem(
                    id: "clarity",
                    icon: "sparkles.tv",
                    categoryTitle: L10n.t("diag.cat_clarity"),
                    level: .good,
                    headline: L10n.f("diag.clarity_live_good_title", "\(tele.encodedWidth)×\(tele.encodedHeight)", tele.codecName),
                    plainExplanation: L10n.t("diag.clarity_live_good_desc")
                )
            }
        } else {
            // Pre-stream / standalone prediction based on measured bandwidth & path
            let mbps = report.downlink_mbps
            if (report.probe_supported && mbps >= 8.0 && !isRelay) || isLan {
                clarityItem = DiagCheckItem(
                    id: "clarity",
                    icon: "sparkles.tv",
                    categoryTitle: L10n.t("diag.cat_clarity"),
                    level: .good,
                    headline: L10n.t("diag.clarity_pred_uhd_title"),
                    plainExplanation: L10n.t("diag.clarity_pred_uhd_desc")
                )
            } else if !report.probe_supported || mbps >= 3.0 {
                let level: DiagHealthLevel = isRelay && report.host_dynamic_res ? .warning : .good
                let title = isRelay
                    ? L10n.t("diag.clarity_pred_relay_ok_title")
                    : L10n.t("diag.clarity_pred_hd_title")
                let desc = isRelay
                    ? L10n.t("diag.clarity_pred_relay_ok_desc")
                    : L10n.t("diag.clarity_pred_hd_desc")
                if isRelay && report.host_dynamic_res {
                    canOfferHighClarityPreset = true
                }
                clarityItem = DiagCheckItem(
                    id: "clarity",
                    icon: "sparkles.tv",
                    categoryTitle: L10n.t("diag.cat_clarity"),
                    level: level,
                    headline: title,
                    plainExplanation: desc
                )
            } else {
                canOfferHighClarityPreset = true
                clarityItem = DiagCheckItem(
                    id: "clarity",
                    icon: "sparkles.tv",
                    categoryTitle: L10n.t("diag.cat_clarity"),
                    level: .warning,
                    headline: L10n.f("diag.clarity_pred_low_title", String(format: "%.1f", mbps)),
                    plainExplanation: L10n.t("diag.clarity_pred_low_desc")
                )
            }
        }

        // 4. Dual-End Hardware & Permissions Check (哪边电脑带不动/缺权限)
        let deviceItem: DiagCheckItem
        let missingPerm = report.probe_supported && (!report.host_screen_perm_ok || !report.host_input_perm_ok)
        let slowDecode = (liveTelemetry?.avgDecodeMs ?? 0) >= 16.5
        if missingPerm {
            deviceItem = DiagCheckItem(
                id: "device",
                icon: "cpu",
                categoryTitle: L10n.t("diag.cat_device"),
                level: .critical,
                headline: L10n.t("diag.dev_perm_missing_title"),
                plainExplanation: L10n.t("diag.dev_perm_missing_desc")
            )
        } else if slowDecode, let decMs = liveTelemetry?.avgDecodeMs {
            deviceItem = DiagCheckItem(
                id: "device",
                icon: "cpu",
                categoryTitle: L10n.t("diag.cat_device"),
                level: .warning,
                headline: L10n.f("diag.dev_slow_decode_title", String(format: "%.1f", decMs)),
                plainExplanation: L10n.t("diag.dev_slow_decode_desc")
            )
        } else if !report.probe_supported {
            deviceItem = DiagCheckItem(
                id: "device",
                icon: "cpu",
                categoryTitle: L10n.t("diag.cat_device"),
                level: .good,
                headline: L10n.t("diag.dev_legacy_host_title"),
                plainExplanation: L10n.t("diag.dev_legacy_host_desc")
            )
        } else {
            let fpsCap = report.host_target_fps > 0 ? Int(report.host_target_fps) : 45
            deviceItem = DiagCheckItem(
                id: "device",
                icon: "cpu",
                categoryTitle: L10n.t("diag.cat_device"),
                level: .good,
                headline: L10n.f("diag.dev_good_title", fpsCap),
                plainExplanation: L10n.t("diag.dev_good_desc")
            )
        }

        let items = [pathItem, latencyItem, clarityItem, deviceItem]
        let overall: DiagHealthLevel
        if items.contains(where: { $0.level == .critical }) {
            overall = .critical
        } else if items.contains(where: { $0.level == .warning }) {
            overall = .warning
        } else {
            overall = .good
        }

        // Compose the top plain-language Hero Verdict summarizing the #1 actionable finding
        let heroTitle: String
        let heroSummary: String
        if missingPerm {
            heroTitle = L10n.t("diag.hero_perm_title")
            heroSummary = L10n.t("diag.dev_perm_missing_desc")
        } else if let link, link.isPending {
            heroTitle = link.label
            heroSummary = pathItem.plainExplanation
        } else if report.same_lan_subnet_missed && link?.isTailscale != true {
            heroTitle = L10n.t("diag.hero_missed_lan_title")
            heroSummary = L10n.t("diag.path_missed_lan_desc")
        } else if hasSevereJitterOrLoss {
            heroTitle = L10n.t("diag.hero_jitter_title")
            heroSummary = latencyItem.plainExplanation
        } else if isScaledDownBlur {
            heroTitle = L10n.t("diag.hero_blur_title")
            heroSummary = clarityItem.plainExplanation
        } else if hasLowBandwidth || isRelay {
            heroTitle = link?.isTailscale == true ? pathItem.headline : L10n.t("diag.hero_relay_title")
            heroSummary = pathItem.plainExplanation
        } else if hasHighLatency {
            heroTitle = L10n.t("diag.hero_high_rtt_title")
            heroSummary = latencyItem.plainExplanation
        } else {
            heroTitle = L10n.t("diag.hero_excellent_title")
            heroSummary = L10n.t("diag.hero_excellent_desc")
        }

        let recommendSmooth = hasSevereJitterOrLoss || hasLowBandwidth || hasHighLatency || slowDecode
        let recommendHighClarity = canOfferHighClarityPreset && !hasSevereJitterOrLoss && (report.downlink_mbps >= 2.0 || !report.probe_supported)
        let showGuides = link?.isTailscale != true && (isRelay || report.local_tun_detected || report.local_proxy_detected)

        return EvaluatedLinkDiagnosis(
            overallLevel: overall,
            heroTitle: heroTitle,
            heroSummary: heroSummary,
            punchFailureSummary: punchSummary,
            localEnvBadge: localBadge,
            remoteEnvBadge: remoteBadge,
            activeProxyBadge: proxyBadge,
            showGuidesExpandedByDefault: showGuides,
            recommendSmoothPreset: recommendSmooth,
            recommendHighClarityPreset: recommendHighClarity,
            items: items
        )
    }

    private static func extractHostFromURL(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let url = URL(string: trimmed), let host = url.host, !host.isEmpty {
            return host.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        }
        return nil
    }

    private static func isIPv4Literal(_ host: String) -> Bool {
        let parts = host.split(separator: ".")
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { UInt8($0) != nil }
    }

    private static let stunDomains = [
        "stun.chat.bilibili.com", "stun.cloudflare.com", "stun.relay.metered.ca",
        "stun.douyucdn.cn", "stun.sipgate.net", "openuu-relay.1kb.ren"
    ]

    static func collectDirectDomains(
        coordURL: String,
        relayURL: String
    ) -> (domainSuffixes: [String], exactDomains: [String], ipCidrs: [String]) {
        let suffixes = ["1kb.ren"]
        var exact: [String] = []
        var ips: [String] = []

        let rawList = [coordURL] + relayURL.components(separatedBy: CharacterSet(charactersIn: ",; \t\n"))
        for item in rawList {
            guard let host = extractHostFromURL(item) else { continue }
            if host == "1kb.ren" || host.hasSuffix(".1kb.ren") {
                continue
            }
            if isIPv4Literal(host) {
                let cidr = "\(host)/32"
                if !ips.contains(cidr) { ips.append(cidr) }
            } else if !host.contains(":") {
                if !exact.contains(host) { exact.append(host) }
            }
        }
        for stun in stunDomains {
            if !exact.contains(stun) { exact.append(stun) }
        }
        return (suffixes, exact, ips)
    }

    static func buildProxyDirectRulesSnippet(
        coordURL: String,
        relayURL: String
    ) -> String {
        let collected = collectDirectDomains(
            coordURL: coordURL,
            relayURL: relayURL
        )
        var lines: [String] = [
            "# OpenUU Direct Rules (Clash / Mihomo / Surge)",
            "- PROCESS-NAME,OpenUU,DIRECT",
            "- PROCESS-NAME,OpenUUApp,DIRECT",
            "- PROCESS-NAME,OpenUUProxy,DIRECT",
            "- PROCESS-NAME,OpenUU.exe,DIRECT"
        ]
        for s in collected.domainSuffixes {
            lines.append("- DOMAIN-SUFFIX,\(s),DIRECT")
        }
        for d in collected.exactDomains {
            lines.append("- DOMAIN,\(d),DIRECT")
        }
        for ip in collected.ipCidrs {
            lines.append("- IP-CIDR,\(ip),DIRECT,no-resolve")
        }
        return lines.joined(separator: "\n")
    }

    static func buildRouterAIPrompt(
        report: LinkDiagReportModel,
        evaluated: EvaluatedLinkDiagnosis
    ) -> String {
        let localV6 = report.local_has_ipv6 ? L10n.t("diag.v6_yes") : L10n.t("diag.v6_no")
        let remoteV6 = report.remote_has_ipv6 ? L10n.t("diag.v6_yes") : L10n.t("diag.v6_no")
        let localDesc = "\(localV6), \(natLabel(report.local_nat_type))"
        let remoteDesc = "\(remoteV6), \(natLabel(report.remote_nat_type))"
        let punchReason = evaluated.punchFailureSummary.isEmpty ? evaluated.heroSummary : evaluated.punchFailureSummary
        let hostOS = report.host_os.isEmpty ? "Desktop" : report.host_os
        return L10n.f("diag.router_ai_prompt_tpl", localDesc, hostOS, remoteDesc, punchReason)
    }

    static func buildProxyAIPrompt(
        report: LinkDiagReportModel,
        evaluated: EvaluatedLinkDiagnosis,
        coordURL: String,
        relayURL: String
    ) -> String {
        let collected = collectDirectDomains(
            coordURL: coordURL,
            relayURL: relayURL
        )
        let customDomains = collected.exactDomains.filter { !stunDomains.contains($0) }
        let domainSummary = (collected.domainSuffixes.map { "*.\($0)" } + customDomains + collected.ipCidrs)
            .joined(separator: ", ")
        let detectedText = evaluated.activeProxyBadge.isEmpty ? "System Proxy / TUN" : evaluated.activeProxyBadge
        let procList = "OpenUU, OpenUUApp, OpenUUProxy (Windows: OpenUU.exe)"
        return L10n.f("diag.proxy_ai_prompt_tpl", "macOS", detectedText, procList, domainSummary,
                      stunDomains.joined(separator: ", "))
    }

    static func buildCopyableReport(
        device: ManagedRemoteDevice,
        report: LinkDiagReportModel,
        liveTelemetry: VideoStreamTelemetry?,
        evaluated: EvaluatedLinkDiagnosis
    ) -> String {
        var lines: [String] = []
        lines.append("=== OpenUU \(L10n.t("tab.link_diagnostics")) ===")
        lines.append("\(device.alias) (\(device.formattedTarget))")
        lines.append("[\(evaluated.overallLevel.badgeText)] \(evaluated.heroTitle)")
        lines.append(evaluated.heroSummary)
        lines.append("\(evaluated.localEnvBadge) | \(evaluated.remoteEnvBadge)")
        lines.append("")
        for item in evaluated.items {
            lines.append("• [\(item.categoryTitle)] \(item.headline)")
            lines.append("  \(item.plainExplanation)")
        }
        if report.ok {
            lines.append("")
            lines.append("--- Technical Metrics ---")
            lines.append("Mode: \(report.link_mode) | Proto: \(report.transport_protocol) | Remote: \(report.remote_addr)")
            lines.append(String(
                format: "RTT min/avg/max: %d/%d/%d ms | Jitter: %d ms | Loss: %.1f%% | Downlink: %.1f Mbps",
                report.rtt_min_ms, report.rtt_avg_ms, report.rtt_max_ms, report.jitter_ms, report.loss_percent, report.downlink_mbps
            ))
            lines.append("Local IPv6: \(report.local_has_ipv6) | Local NAT: \(report.local_nat_type) | Remote IPv6: \(report.remote_has_ipv6) | Remote NAT: \(report.remote_nat_type)")
            lines.append("Local TUN: \(report.local_tun_detected ? report.local_tun_interface : "none") | Local Proxy: \(report.local_proxy_detected ? report.local_proxy_detail : "none")")
            if let t = liveTelemetry {
                lines.append(String(
                    format: "Live Stream: %@ %dx%d (logical %dx%d, scale %.2fx) | FPS %d/%d | %.2f Mbps | MaxGap %d ms | Decode %.2f ms",
                    t.codecName, t.encodedWidth, t.encodedHeight, t.logicalWidth, t.logicalHeight, t.scaleRatio,
                    t.fps, t.hostFPS, t.bitrateMbps, t.maxGapMs, t.avgDecodeMs
                ))
            }
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Shared Link Check layout tokens

private struct DiagEvaluationContext {
    let report: LinkDiagReportModel
    let liveSnap: VideoStreamTelemetry?
    let evaluated: EvaluatedLinkDiagnosis
}

private enum DiagLayout {
    static let railWidth: CGFloat = 214
    static let cardRadius: CGFloat = 12
    static let innerRadius: CGFloat = 9
    static let sectionSpacing: CGFloat = 14
}

private extension View {
    /// Card surface used by every Link Check section: native control background, optional subtle tint and a crisp hairline.
    func linkDiagCard(tint: Color? = nil, strokeOpacity: Double = 0.26, padding: CGFloat = 14, fillHeight: Bool = false) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .topLeading)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: DiagLayout.cardRadius, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                    if let tint {
                        RoundedRectangle(cornerRadius: DiagLayout.cardRadius, style: .continuous)
                            .fill(tint.opacity(0.055))
                    }
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: DiagLayout.cardRadius, style: .continuous)
                    .strokeBorder((tint ?? Color.primary).opacity(tint == nil ? 0.08 : strokeOpacity), lineWidth: 1)
            )
    }
}

struct LinkDiagnosticsView: View {
    @ObservedObject var state: AppState
    @ObservedObject var deviceBook: DeviceBookStore
    var onAddDevice: () -> Void

    private enum CopyKind: Equatable {
        case report
        case routerAI
        case proxyRules
        case proxyAI
    }

    @State private var showTechnicalDetails: Bool = false
    @State private var showGuidesOnHealthyLink: Bool = false
    @State private var copiedKind: CopyKind?

    private var sortedDevices: [ManagedRemoteDevice] {
        state.sortedDiagnosticDevices
    }

    var body: some View {
        Group {
            if sortedDevices.isEmpty {
                emptyDeviceBookView
            } else {
                HStack(spacing: 0) {
                    deviceRail
                    Divider()
                    diagnosticDetailPane
                }
            }
        }
        .onAppear(perform: ensureSelection)
        .onChange(of: state.diagSelectedDeviceID) { _, _ in
            ensureSelection()
        }
    }

    /// Focus the first device when nothing (or a deleted device) is selected. Never starts a probe.
    private func ensureSelection() {
        guard state.selectedDiagnosticDevice == nil, let first = sortedDevices.first else { return }
        state.selectDeviceForDiagnostics(first, autoStart: false)
    }

    private func copyToPasteboard(_ text: String, as kind: CopyKind) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedKind = kind
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            if copiedKind == kind {
                copiedKind = nil
            }
        }
    }

    private func evaluationContext(for dev: ManagedRemoteDevice) -> DiagEvaluationContext? {
        guard let report = state.diagReportsByDeviceID[dev.id] else { return nil }
        let cachedSnap = state.diagTelemetryByDeviceID[dev.id]
        let liveSnap = (state.sessions[dev.id]?.phase.isConnected == true)
            ? (state.sessions[dev.id]?.primaryVideoTelemetry ?? cachedSnap)
            : cachedSnap
        return DiagEvaluationContext(
            report: report,
            liveSnap: liveSnap,
            evaluated: LinkDiagnosisEvaluator.evaluate(report: report, liveTelemetry: liveSnap)
        )
    }

    private func cachedLevel(for dev: ManagedRemoteDevice) -> DiagHealthLevel? {
        guard let report = state.diagReportsByDeviceID[dev.id] else { return nil }
        return LinkDiagnosisEvaluator.evaluate(
            report: report,
            liveTelemetry: state.diagTelemetryByDeviceID[dev.id]
        ).overallLevel
    }

    // MARK: - Empty Device Book State

    private var emptyDeviceBookView: some View {
        VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.accentColor.opacity(0.12))
                    .frame(width: 72, height: 72)
                Image(systemName: "waveform.path.ecg.rectangle")
                    .font(.system(size: 32, weight: .regular))
                    .foregroundStyle(Color.accentColor)
            }
            Text(L10n.t("diag.empty_devices_title"))
                .font(.system(size: 16, weight: .bold))
            Text(L10n.t("diag.empty_devices_desc"))
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Button {
                onAddDevice()
            } label: {
                Label(L10n.t("btn.add_device"), systemImage: "plus.circle.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }

    // MARK: - Left Device Rail

    private var deviceRail: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(L10n.t("diag.select_device_header"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(sortedDevices.count)")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.secondary.opacity(0.14)))
            }
            .padding(.horizontal, 14)
            .frame(height: 40)

            Divider()

            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(sortedDevices) { dev in
                        deviceRailRow(dev)
                    }
                }
                .padding(8)
            }
        }
        .frame(width: DiagLayout.railWidth)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.45))
    }

    private func deviceRailRow(_ dev: ManagedRemoteDevice) -> some View {
        let isSelected = (state.diagSelectedDeviceID == dev.id)
        let isConnected = (state.sessions[dev.id]?.phase.isConnected == true)
        let presence = deviceBook.presenceByID[dev.id] ?? .offline
        let isReachable = isConnected || presence.isOnline
        let needsPassword = !state.canDiagnoseWithoutPasswordPrompt(dev)
        let isTesting = state.diagIsRunning && state.diagTestingDeviceID == dev.id
        let level = cachedLevel(for: dev)

        return Button {
            state.selectDeviceForDiagnostics(dev, autoStart: false)
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06))
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.accentColor : (isConnected ? Color.green : Color.secondary))
                }
                .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Text(dev.alias)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if needsPassword {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.orange)
                                .help(L10n.t("diag.need_pw_badge"))
                        }
                    }
                    HStack(spacing: 5) {
                        Circle()
                            .fill(isReachable ? Color.green : Color.gray.opacity(0.45))
                            .frame(width: 6, height: 6)
                        Text(isConnected ? L10n.t("devices.connected") : presence.label)
                            .font(.system(size: 11))
                            .foregroundStyle(isReachable ? Color.green : Color.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                Group {
                    if isTesting {
                        ProgressView()
                            .controlSize(.mini)
                    } else if let level {
                        Circle()
                            .fill(level.color)
                            .frame(width: 8, height: 8)
                            .overlay(Circle().strokeBorder(level.color.opacity(0.35), lineWidth: 3).frame(width: 14, height: 14))
                            .help(level.badgeText)
                    }
                }
                .frame(width: 16, height: 16)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .contentShape(RoundedRectangle(cornerRadius: DiagLayout.innerRadius, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: DiagLayout.innerRadius, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DiagLayout.innerRadius, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor.opacity(0.35) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Right Report Pane

    private var diagnosticDetailPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DiagLayout.sectionSpacing) {
                if let dev = state.selectedDiagnosticDevice {
                    let runningHere = state.diagIsRunningForSelected
                    let ctx = evaluationContext(for: dev)

                    deviceActionHeader(dev, ctx: runningHere ? nil : ctx)

                    if state.diagNeedsPasswordPrompt && !runningHere {
                        passwordRequiredCard(dev)
                    }

                    if runningHere {
                        runningProgressCard
                    } else if let ctx {
                        reportSections(dev: dev, ctx: ctx)
                    } else if !state.diagNeedsPasswordPrompt {
                        readyToStartCard
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func reportSections(dev: ManagedRemoteDevice, ctx: DiagEvaluationContext) -> some View {
        verdictBanner(ctx)

        if ctx.report.ok {
            qualityTuningBar(dev: dev, evaluated: ctx.evaluated)
            dimensionGrid(ctx.evaluated.items)
        }

        optimizationGuidesSection(report: ctx.report, evaluated: ctx.evaluated)

        if ctx.report.ok {
            technicalDetailsSection(report: ctx.report, liveSnap: ctx.liveSnap)
        }
    }

    // MARK: Device Action Header

    private func deviceActionHeader(_ dev: ManagedRemoteDevice, ctx: DiagEvaluationContext?) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 12) {
                headerIdentity(dev, level: ctx?.evaluated.overallLevel)
                Spacer(minLength: 12)
                headerActions(dev, ctx: ctx)
            }
            VStack(alignment: .leading, spacing: 12) {
                headerIdentity(dev, level: ctx?.evaluated.overallLevel)
                HStack {
                    Spacer(minLength: 0)
                    headerActions(dev, ctx: ctx)
                }
            }
        }
        .linkDiagCard(padding: 14)
    }

    private func headerIdentity(_ dev: ManagedRemoteDevice, level: DiagHealthLevel?) -> some View {
        let isConnected = (state.sessions[dev.id]?.phase.isConnected == true)
        let tileColor: Color = isConnected ? .green : .accentColor
        return HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(tileColor.opacity(0.14))
                Image(systemName: isConnected ? "bolt.horizontal.circle.fill" : "stethoscope")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tileColor)
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(dev.alias)
                        .font(.system(size: 15, weight: .bold))
                        .lineLimit(1)
                    Text(dev.formattedTarget)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                        .fixedSize()
                    if isConnected {
                        Text(L10n.t("diag.live_session_tag"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.green)
                            .lineLimit(1)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.green.opacity(0.15)))
                            .fixedSize()
                    }
                }
                HStack(spacing: 6) {
                    if let level {
                        Circle()
                            .fill(level.color)
                            .frame(width: 6, height: 6)
                    }
                    Text(headerSubtitle(dev, isConnected: isConnected))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func headerSubtitle(_ dev: ManagedRemoteDevice, isConnected: Bool) -> String {
        if state.diagIsRunningForSelected {
            return stageDescription(state.diagStageKey)
        }
        if let checkedAt = state.diagCheckedAtByDeviceID[dev.id] {
            return L10n.f("diag.last_checked", Self.checkedAtText(checkedAt))
        }
        return isConnected ? L10n.t("diag.mode_live_desc") : L10n.t("diag.mode_probe_desc")
    }

    private static func checkedAtText(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private func headerActions(_ dev: ManagedRemoteDevice, ctx: DiagEvaluationContext?) -> some View {
        let hasTypedPassword = !state.diagPasswordInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(spacing: 8) {
            if let ctx {
                Button {
                    let text = LinkDiagnosisEvaluator.buildCopyableReport(
                        device: dev,
                        report: ctx.report,
                        liveTelemetry: ctx.liveSnap,
                        evaluated: ctx.evaluated
                    )
                    copyToPasteboard(text, as: .report)
                } label: {
                    Label(
                        copiedKind == .report ? L10n.t("diag.copied_btn") : L10n.t("diag.copy_report_btn"),
                        systemImage: copiedKind == .report ? "checkmark" : "doc.on.doc"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }

            if state.diagIsRunningForSelected {
                Button {
                    state.cancelLinkDiagnostics()
                } label: {
                    Label(L10n.t("btn.cancel"), systemImage: "stop.circle")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            } else if !state.diagNeedsPasswordPrompt || hasTypedPassword {
                Button {
                    state.startLinkDiagnostics()
                } label: {
                    Label(
                        ctx == nil ? L10n.t("diag.start_btn") : L10n.t("diag.retest_btn"),
                        systemImage: ctx == nil ? "play.fill" : "arrow.clockwise"
                    )
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
        }
        .fixedSize()
    }

    // MARK: Password / Ready / Running

    private func passwordRequiredCard(_ dev: ManagedRemoteDevice) -> some View {
        let typed = state.diagPasswordInput.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.orange.opacity(0.14))
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.orange)
                }
                .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.t("diag.pw_required_title"))
                        .font(.system(size: 13.5, weight: .bold))
                    Text(L10n.t("diag.pw_required_desc"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 10) {
                SecureField(L10n.t("diag.pw_placeholder"), text: $state.diagPasswordInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 240)
                    .onSubmit {
                        if !state.diagPasswordInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            state.startLinkDiagnostics(explicitPassword: state.diagPasswordInput)
                        }
                    }
                Toggle(L10n.t("diag.pw_remember"), isOn: $state.diagRememberPassword)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button {
                    state.startLinkDiagnostics(explicitPassword: state.diagPasswordInput)
                } label: {
                    Label(L10n.t("diag.start_btn"), systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(typed.isEmpty)
            }
            .padding(.leading, 38)
        }
        .linkDiagCard(tint: .orange, strokeOpacity: 0.3, padding: 14)
    }

    private var readyToStartCard: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.12))
                    .frame(width: 56, height: 56)
                Image(systemName: "stethoscope")
                    .font(.system(size: 24, weight: .regular))
                    .foregroundStyle(Color.accentColor)
            }
            Text(L10n.t("diag.ready_title"))
                .font(.system(size: 14.5, weight: .bold))
            Text(L10n.t("diag.ready_desc"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                state.startLinkDiagnostics()
            } label: {
                Label(L10n.t("diag.start_btn"), systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .linkDiagCard(padding: 16)
    }

    private var runningProgressCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text(stageDescription(state.diagStageKey))
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("\(Int(state.diagProgressValue * 100))%")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: state.diagProgressValue, total: 1.0)
                .progressViewStyle(.linear)
            Text(L10n.t("diag.running_hint"))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .linkDiagCard(tint: .accentColor, strokeOpacity: 0.22, padding: 16)
    }

    private func stageDescription(_ key: String) -> String {
        switch key {
        case "stage:handshake": return L10n.t("diag.stage_handshake")
        case "stage:path": return L10n.t("diag.stage_path")
        case "stage:latency": return L10n.t("diag.stage_latency")
        case "stage:bandwidth": return L10n.t("diag.stage_bandwidth")
        case "stage:summary": return L10n.t("diag.stage_summary")
        default: return L10n.t("diag.stage_handshake")
        }
    }

    // MARK: Verdict Banner + KPI Strip

    private func verdictBanner(_ ctx: DiagEvaluationContext) -> some View {
        let level = ctx.evaluated.overallLevel
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(level.color.opacity(0.14))
                    Image(systemName: level.icon)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(level.color)
                }
                .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .center, spacing: 8) {
                        statusPill(level)
                        Text(ctx.evaluated.heroTitle)
                            .font(.system(size: 15, weight: .bold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(ctx.evaluated.heroSummary)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.primary.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 0)
            }

            if ctx.report.ok {
                kpiStrip(ctx.report)
            }
        }
        .linkDiagCard(tint: level.color, strokeOpacity: 0.26, padding: 16)
    }

    private func statusPill(_ level: DiagHealthLevel) -> some View {
        Text(level.badgeText)
            .font(.system(size: 10.5, weight: .bold))
            .foregroundStyle(level.color)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(level.color.opacity(0.15)))
            .fixedSize()
    }

    private func kpiStrip(_ report: LinkDiagReportModel) -> some View {
        var metrics: [(label: String, value: String)] = [
            (L10n.t("diag.pill_channel"), channelShortLabel(report)),
            (L10n.t("diag.pill_rtt"), "\(report.rtt_avg_ms) ms"),
            (L10n.t("diag.pill_jitter"), "\(report.jitter_ms) ms")
        ]
        if report.downlink_mbps > 0 {
            metrics.append((L10n.t("diag.pill_bw"), String(format: "%.1f Mbps", report.downlink_mbps)))
        }
        metrics.append((L10n.t("diag.pill_loss"), String(format: "%.1f%%", report.loss_percent)))

        return HStack(spacing: 0) {
            ForEach(Array(metrics.enumerated()), id: \.offset) { idx, metric in
                if idx > 0 {
                    Rectangle()
                        .fill(Color.primary.opacity(0.08))
                        .frame(width: 1, height: 28)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(metric.label)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(metric.value)
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: DiagLayout.innerRadius, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.75))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DiagLayout.innerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
    }

    // MARK: Quality Tuning Bar

    private func qualityTuningBar(dev: ManagedRemoteDevice, evaluated: EvaluatedLinkDiagnosis) -> some View {
        let activeMode = state.sessions[dev.id]?.qualityMode ?? .auto
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 14) {
                tuningLabel
                Spacer(minLength: 8)
                presetButtons(evaluated: evaluated, activeMode: activeMode, stretch: false)
            }
            VStack(alignment: .leading, spacing: 10) {
                tuningLabel
                presetButtons(evaluated: evaluated, activeMode: activeMode, stretch: true)
            }
        }
        .linkDiagCard(padding: 12)
    }

    private var tuningLabel: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(L10n.t("diag.tune_title"), systemImage: "slider.horizontal.3")
                .font(.system(size: 12.5, weight: .semibold))
                .lineLimit(1)
            if !state.diagOptimizationFeedback.isEmpty {
                Text(state.diagOptimizationFeedback)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.green)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func presetButtons(evaluated: EvaluatedLinkDiagnosis, activeMode: StreamQualityMode, stretch: Bool) -> some View {
        HStack(spacing: 8) {
            presetButton(
                title: L10n.t("diag.btn_lock_high"),
                icon: "sparkles",
                recommended: evaluated.recommendHighClarityPreset,
                active: activeMode == .locked,
                stretch: stretch
            ) {
                state.applyDiagQualityOptimization(mode: .locked, preferHEVC: true)
            }
            presetButton(
                title: L10n.t("diag.btn_smooth_anti_lag"),
                icon: "hare.fill",
                recommended: evaluated.recommendSmoothPreset,
                active: activeMode == .smooth,
                stretch: stretch
            ) {
                state.applyDiagQualityOptimization(mode: .smooth, preferHEVC: true)
            }
            presetButton(
                title: L10n.t("diag.btn_auto_balanced"),
                icon: "wand.and.stars",
                recommended: false,
                active: activeMode == .auto,
                stretch: stretch
            ) {
                state.applyDiagQualityOptimization(mode: .auto, preferHEVC: true)
            }
        }
    }

    @ViewBuilder
    private func presetButton(
        title: String,
        icon: String,
        recommended: Bool,
        active: Bool,
        stretch: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let label = Label(title, systemImage: icon)
            .lineLimit(1)
            .frame(minWidth: stretch ? 0 : 92, maxWidth: stretch ? .infinity : nil)
        if recommended {
            Button(action: action) { label }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
        } else {
            Button(action: action) { label }
                .buttonStyle(.bordered)
                .tint(active ? .accentColor : nil)
                .controlSize(.regular)
        }
    }

    // MARK: 2×2 Diagnostic Dimension Grid

    private func dimensionGrid(_ items: [DiagCheckItem]) -> some View {
        VStack(spacing: 12) {
            ForEach(Array(stride(from: 0, to: items.count, by: 2)), id: \.self) { start in
                HStack(alignment: .top, spacing: 12) {
                    dimensionCard(items[start])
                    if start + 1 < items.count {
                        dimensionCard(items[start + 1])
                    } else {
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func dimensionCard(_ item: DiagCheckItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(item.level.color.opacity(0.13))
                    Image(systemName: item.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(item.level.color)
                }
                .frame(width: 28, height: 28)

                Text(item.categoryTitle)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Circle()
                        .fill(item.level.color)
                        .frame(width: 6, height: 6)
                    Text(item.level.badgeText)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(item.level.color)
                        .lineLimit(1)
                }
                .fixedSize()
            }

            Text(item.headline)
                .font(.system(size: 13, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)

            Text(item.plainExplanation)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .linkDiagCard(
            tint: item.level == .good ? nil : item.level.color,
            strokeOpacity: 0.28,
            padding: 14,
            fillHeight: true
        )
    }

    // MARK: Router P2P Guide & Proxy Direct-Routing

    @ViewBuilder
    private func optimizationGuidesSection(
        report: LinkDiagReportModel,
        evaluated: EvaluatedLinkDiagnosis
    ) -> some View {
        if evaluated.showGuidesExpandedByDefault {
            VStack(alignment: .leading, spacing: 10) {
                Label(L10n.t("diag.guide_section_title"), systemImage: "bolt.shield.fill")
                    .font(.system(size: 13.5, weight: .bold))
                    .padding(.top, 4)
                routerDirectGuideCard(report: report, evaluated: evaluated)
                proxyDirectGuideCard(report: report, evaluated: evaluated)
            }
        } else {
            DisclosureGroup(isExpanded: $showGuidesOnHealthyLink) {
                VStack(alignment: .leading, spacing: 10) {
                    routerDirectGuideCard(report: report, evaluated: evaluated)
                    proxyDirectGuideCard(report: report, evaluated: evaluated)
                }
                .padding(.top, 10)
            } label: {
                Label(L10n.t("diag.guide_toggle_hint"), systemImage: "network.badge.shield.half.filled")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: DiagLayout.cardRadius, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55))
            )
        }
    }

    private func guideTitle(icon: String, tint: Color, title: String) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(tint.opacity(0.13))
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 28, height: 28)
            Text(title)
                .font(.system(size: 13.5, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func guideHeader<Actions: View>(
        icon: String,
        tint: Color,
        title: String,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        let acts = actions()
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 10) {
                guideTitle(icon: icon, tint: tint, title: title)
                Spacer(minLength: 8)
                HStack(spacing: 8) { acts }
                    .fixedSize()
            }
            VStack(alignment: .leading, spacing: 10) {
                guideTitle(icon: icon, tint: tint, title: title)
                HStack(spacing: 8) { acts }
                    .padding(.leading, 38)
            }
        }
    }

    private func guideFooter(_ text: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Divider()
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "lightbulb.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(tint)
                    .padding(.top, 1.5)
                Text(text)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func routerDirectGuideCard(
        report: LinkDiagReportModel,
        evaluated: EvaluatedLinkDiagnosis
    ) -> some View {
        let localWarn = !report.local_has_ipv6 || report.local_nat_type == "symmetric"
        let remoteWarn = !report.remote_has_ipv6 || report.remote_nat_type == "symmetric"
        return VStack(alignment: .leading, spacing: 12) {
            guideHeader(icon: "wifi.router.fill", tint: .accentColor, title: L10n.t("diag.router_card_title")) {
                Button {
                    copyToPasteboard(
                        LinkDiagnosisEvaluator.buildRouterAIPrompt(report: report, evaluated: evaluated),
                        as: .routerAI
                    )
                } label: {
                    Label(
                        copiedKind == .routerAI ? L10n.t("diag.copied_btn") : L10n.t("diag.btn_copy_router_ai"),
                        systemImage: copiedKind == .routerAI ? "checkmark" : "sparkles.rectangle.stack"
                    )
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    envTagBadge(evaluated.localEnvBadge, highlight: localWarn)
                    envTagBadge(evaluated.remoteEnvBadge, highlight: remoteWarn)
                }
                VStack(alignment: .leading, spacing: 6) {
                    envTagBadge(evaluated.localEnvBadge, highlight: localWarn)
                    envTagBadge(evaluated.remoteEnvBadge, highlight: remoteWarn)
                }
            }

            Text(L10n.t("diag.router_card_sub"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 8) {
                ForEach(["diag.router_tip_1", "diag.router_tip_2", "diag.router_tip_3", "diag.router_tip_4"], id: \.self) { key in
                    numberedTip(L10n.t(key))
                }
            }

            guideFooter(L10n.t("diag.router_ai_hint"), tint: .accentColor)
        }
        .linkDiagCard(tint: .accentColor, strokeOpacity: 0.2, padding: 16)
    }

    private func proxyDirectGuideCard(
        report: LinkDiagReportModel,
        evaluated: EvaluatedLinkDiagnosis
    ) -> some View {
        let proxyActive = !evaluated.activeProxyBadge.isEmpty
        let tint: Color = proxyActive ? .orange : .accentColor
        let rulesSnippet = LinkDiagnosisEvaluator.buildProxyDirectRulesSnippet(
            coordURL: state.wanCoordURL,
            relayURL: state.wanRelayURL
        )
        return VStack(alignment: .leading, spacing: 12) {
            guideHeader(icon: "arrow.triangle.branch", tint: tint, title: L10n.t("diag.proxy_card_title")) {
                Button {
                    copyToPasteboard(rulesSnippet, as: .proxyRules)
                } label: {
                    Label(
                        copiedKind == .proxyRules ? L10n.t("diag.copied_btn") : L10n.t("diag.btn_copy_proxy_rules"),
                        systemImage: copiedKind == .proxyRules ? "checkmark" : "doc.on.clipboard"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    let prompt = LinkDiagnosisEvaluator.buildProxyAIPrompt(
                        report: report,
                        evaluated: evaluated,
                        coordURL: state.wanCoordURL,
                        relayURL: state.wanRelayURL
                    )
                    copyToPasteboard(prompt, as: .proxyAI)
                } label: {
                    Label(
                        copiedKind == .proxyAI ? L10n.t("diag.copied_btn") : L10n.t("diag.btn_copy_proxy_ai"),
                        systemImage: copiedKind == .proxyAI ? "checkmark" : "sparkles.rectangle.stack"
                    )
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            if proxyActive {
                envTagBadge(L10n.f("diag.proxy_detected_badge", evaluated.activeProxyBadge), highlight: true)
            }

            if report.sampledLink?.isTailscale != true && report.local_tun_detected && (!report.ok || report.link_mode == "wan_relay") && !state.wanAllowDirectInterface {
                Button {
                    state.selectedTab = .networkLogs
                } label: {
                    Label(L10n.t("diag.review_direct_interface"), systemImage: "gearshape")
                }
                .controlSize(.small)
            }

            Text(L10n.t("diag.proxy_card_desc"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Text(rulesSnippet)
                .font(.system(size: 11, design: .monospaced))
                .lineSpacing(2)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor).opacity(0.85))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )

            guideFooter(L10n.t("diag.proxy_ai_hint"), tint: tint)
        }
        .linkDiagCard(tint: proxyActive ? .orange : nil, strokeOpacity: 0.34, padding: 16)
    }

    private func envTagBadge(_ text: String, highlight: Bool) -> some View {
        let color: Color = highlight ? .orange : .green
        return HStack(spacing: 5) {
            Image(systemName: highlight ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 9.5, weight: .semibold))
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(color.opacity(0.12)))
        .overlay(Capsule().strokeBorder(color.opacity(0.25), lineWidth: 1))
        .fixedSize()
    }

    /// Renders a localized "1. ..." tip as a number badge with a hanging indent so wrapped lines stay aligned.
    private func numberedTip(_ text: String) -> some View {
        let parts = Self.splitNumberPrefix(text)
        return HStack(alignment: .top, spacing: 9) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.13))
                Text(parts.number ?? "•")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.accentColor)
            }
            .frame(width: 18, height: 18)
            Text(parts.body)
                .font(.system(size: 12))
                .foregroundStyle(.primary.opacity(0.88))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 1)
        }
    }

    private static func splitNumberPrefix(_ text: String) -> (number: String?, body: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        var digits = ""
        var idx = trimmed.startIndex
        while idx < trimmed.endIndex, trimmed[idx].isASCII, trimmed[idx].isNumber {
            digits.append(trimmed[idx])
            idx = trimmed.index(after: idx)
        }
        guard !digits.isEmpty, idx < trimmed.endIndex, [".", "、", ")", "．"].contains(trimmed[idx]) else {
            return (nil, text)
        }
        let body = trimmed[trimmed.index(after: idx)...].trimmingCharacters(in: .whitespaces)
        return (digits, body)
    }

    // MARK: Collapsible Technical Metrics

    private func technicalDetailsSection(
        report: LinkDiagReportModel,
        liveSnap: VideoStreamTelemetry?
    ) -> some View {
        var rows: [(key: String, value: String)] = [
            (L10n.t("diag.tech_protocol"), "\(report.transport_protocol) (\(report.remote_addr))"),
            (
                L10n.t("diag.tech_rtt_detail"),
                "min \(report.rtt_min_ms) ms / avg \(report.rtt_avg_ms) ms / max \(report.rtt_max_ms) ms (jitter \(report.jitter_ms) ms)"
            ),
            (L10n.t("diag.tech_bw_loss"), String(format: "%.1f Mbps · Loss %.1f%%", report.downlink_mbps, report.loss_percent)),
            (
                L10n.t("diag.tech_local_env"),
                "IPv6: \(report.local_has_ipv6 ? "Yes" : "No") · NAT: \(report.local_nat_type) · Remote IPv6: \(report.remote_has_ipv6 ? "Yes" : "No") (\(report.remote_nat_type)) · TUN: \(report.local_tun_detected ? report.local_tun_interface : "None") · Proxy: \(report.local_proxy_detected ? report.local_proxy_detail : "None")"
            )
        ]
        if let snap = liveSnap {
            rows.append((
                L10n.t("diag.tech_live_video"),
                String(
                    format: "%@ %dx%d (%.2fx) · %d FPS · %.2f Mbps · Decode %.2f ms · MaxGap %d ms",
                    snap.codecName, snap.encodedWidth, snap.encodedHeight, snap.scaleRatio,
                    snap.fps, snap.bitrateMbps, snap.avgDecodeMs, snap.maxGapMs
                )
            ))
        }

        return DisclosureGroup(isExpanded: $showTechnicalDetails) {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { idx, row in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(row.key)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .frame(width: 132, alignment: .leading)
                        Text(row.value)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(idx % 2 == 0 ? Color.primary.opacity(0.035) : Color.clear)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(.top, 10)
        } label: {
            Label(L10n.t("diag.tech_toggle"), systemImage: "list.bullet.rectangle")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .linkDiagCard(padding: 12)
    }

    private func channelShortLabel(_ r: LinkDiagReportModel) -> String {
        guard let link = r.sampledLink else { return "—" }
        if link.tier == .wanDirect && r.is_ipv6 && !link.isTailscale {
            return link.transport == "iroh" ? "\(link.label) · IPv6" : "IPv6 P2P"
        }
        return link.label
    }
}
