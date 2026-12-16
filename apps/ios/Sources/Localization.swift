import Combine
import Foundation

// MARK: - Language Models

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system = "system"
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en = "en"
    case ja = "ja"
    case ko = "ko"
    case de = "de"
    case es = "es"
    case fr = "fr"
    case ptBR = "pt-BR"
    case ru = "ru"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return L10n.t("lang.follow_system")
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .en: return "English"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .de: return "Deutsch"
        case .es: return "Español"
        case .fr: return "Français"
        case .ptBR: return "Português (Brasil)"
        case .ru: return "Русский"
        }
    }
}

enum ResolvedLanguage: String, Sendable {
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en = "en"
    case ja = "ja"
    case ko = "ko"
    case de = "de"
    case es = "es"
    case fr = "fr"
    case ptBR = "pt-BR"
    case ru = "ru"

    static func fromSystem() -> ResolvedLanguage {
        for raw in Locale.preferredLanguages {
            let norm = raw.lowercased().replacingOccurrences(of: "_", with: "-")
            if norm.hasPrefix("zh") {
                if norm.contains("hant") || norm.contains("-tw") || norm.contains("-hk") || norm.contains("-mo") {
                    return .zhHant
                }
                return .zhHans
            }
            if norm.hasPrefix("ja") { return .ja }
            if norm.hasPrefix("ko") { return .ko }
            if norm.hasPrefix("de") { return .de }
            if norm.hasPrefix("es") { return .es }
            if norm.hasPrefix("fr") { return .fr }
            if norm.hasPrefix("pt") { return .ptBR }
            if norm.hasPrefix("ru") { return .ru }
            if norm.hasPrefix("en") { return .en }
        }
        return .en
    }

    static func resolve(_ selection: AppLanguage) -> ResolvedLanguage {
        switch selection {
        case .system: return fromSystem()
        case .zhHans: return .zhHans
        case .zhHant: return .zhHant
        case .en: return .en
        case .ja: return .ja
        case .ko: return .ko
        case .de: return .de
        case .es: return .es
        case .fr: return .fr
        case .ptBR: return .ptBR
        case .ru: return .ru
        }
    }
}

extension Notification.Name {
    static let openuuLanguageDidChange = Notification.Name("ren.onekb.openuu.ios.languageDidChange")
}

// MARK: - Thread-safe Runtime State

private final class L10nLockStore: @unchecked Sendable {
    static let shared = L10nLockStore()
    static let prefKey = "openuu.shared.appLanguage"

    private let lock = NSLock()
    private var _selection: AppLanguage
    private var _resolved: ResolvedLanguage

    private init() {
        let raw = UserDefaults.standard.string(forKey: Self.prefKey) ?? AppLanguage.system.rawValue
        let sel = AppLanguage(rawValue: raw) ?? .system
        self._selection = sel
        self._resolved = ResolvedLanguage.resolve(sel)
    }

    var selection: AppLanguage {
        lock.lock()
        defer { lock.unlock() }
        return _selection
    }

    var resolved: ResolvedLanguage {
        lock.lock()
        defer { lock.unlock() }
        return _resolved
    }

    func setSelection(_ sel: AppLanguage) {
        lock.lock()
        _selection = sel
        _resolved = ResolvedLanguage.resolve(sel)
        lock.unlock()
        UserDefaults.standard.set(sel.rawValue, forKey: Self.prefKey)
    }
}

@MainActor
final class AppLanguageManager: ObservableObject {
    static let shared = AppLanguageManager()

    @Published var selection: AppLanguage {
        didSet {
            guard selection != oldValue else { return }
            L10nLockStore.shared.setSelection(selection)
            NotificationCenter.default.post(name: .openuuLanguageDidChange, object: selection)
        }
    }

    private init() {
        self.selection = L10nLockStore.shared.selection
    }
}

// MARK: - L10n Lookup & Core Message Translator

enum L10n {
    static var current: ResolvedLanguage {
        L10nLockStore.shared.resolved
    }

    private static func extraTable(for lang: ResolvedLanguage) -> [String: String]? {
        switch lang {
        case .ja: return l10nStrings_ja
        case .ko: return l10nStrings_ko
        case .de: return l10nStrings_de
        case .es: return l10nStrings_es
        case .fr: return l10nStrings_fr
        case .ptBR: return l10nStrings_ptBR
        case .ru: return l10nStrings_ru
        case .zhHans, .zhHant, .en: return nil
        }
    }

    static func t(_ key: String) -> String {
        let lang = current
        if let extra = extraTable(for: lang), let val = extra[key] {
            return val
        }
        if let entry = strings[key] {
            switch lang {
            case .zhHans: return entry.zhHans
            case .zhHant: return entry.zhHant
            default: return entry.en
            }
        }
        return key
    }

    static func f(_ key: String, _ args: CVarArg...) -> String {
        String(format: t(key), locale: Locale(identifier: current.rawValue), arguments: args)
    }

    private static let coreExactKeyMap: [String: String] = [
        "未启动": "core.exact.not_started",
        "已停止": "core.exact.stopped",
        "正在连接跨网打洞/中继网络...": "core.exact.connecting_wan",
        "跨网就绪（寻址服务 + 中继在线）": "core.exact.wan_ready",
        "寻址服务已注册（直连 IPv6/UDP 就绪）": "core.exact.coord_ready",
        "跨网中继已就绪（未配寻址服，可复制连接串跨网直连）": "core.exact.relay_only",
        "局域网 / IPv6 直连就绪": "core.exact.lan_ready",
        "局域网直连未响应，正在自动切换跨网穿透通道...": "core.exact.lan_timeout",
        "正在解析跨网连接串并提取候选路由...": "core.exact.parse_ticket",
        "寻址服务未命中，正在使用本地缓存地址尝试重连...": "core.exact.coord_miss",
        "未配置 9 位设备码寻址服务地址：请在「网络与日志」点击「使用公共服务域名」，或直接粘贴被控端复制的 openuu:// 跨网连接串": "core.exact.no_coord_mobile",
        "正在准备对端公钥直连与加密中继路由...": "core.exact.prep_routes",
        "正在初始化本机打洞组件并探测本地 NAT 公网映射...": "core.exact.init_nat",
        "连接超时：双方中继或直连 UDP 不可达": "core.exact.timeout_udp",
        "原连接串可能已变更，正在向寻址服务查询最新地址...": "core.exact.ticket_stale",
        "已获取最新在线地址，正在初始化第 2 次穿透重连...": "core.exact.retry_2nd",
        "检测到本机网络通道可能已失效，正在重建打洞组件并自动重试...": "core.exact.rebuild_net",
        "重试连接超时（22s）：请检查双方网络/代理或自建中继连通性": "core.exact.retry_timeout",
        "正在通过加密中继节点寻呼远端主机...": "core.exact.paging_relay",
        "正在穿透双端路由器 NAT 防火墙，协商最优低延迟路径...": "core.exact.traversing_nat",
        "直连打洞响应较慢，正在并行等待加密中继通道兜底握手（已用时 6s）...": "core.exact.slow_direct_6s",
        "跨网链路延迟较高，仍在持续重试握手中（已用时 11s）...": "core.exact.high_latency_11s",
        "仍在等待远端主机响应（16s / 22s 超时保护，请确认被控端在线）...": "core.exact.waiting_host_16s",
        "直连握手超时，正在切换跨网穿透重试...": "core.exact.direct_timeout_retry",
        "跨网握手超时：远端主机未响应身份认证": "core.exact.wan_handshake_timeout",
        "连接超时：对方设备离线或中继/UDP 不可达": "core.exact.timeout_offline",
        "握手超时：远端主机未响应身份认证": "core.exact.handshake_timeout",
        "未配置设备码寻址服务器地址 (coord_url)": "core.exact.no_coord_url",
        "未获取到有效的发布版本信息": "core.exact.no_valid_release",
        "未获取到有效的测试版发布信息": "core.exact.no_valid_beta",
        "已最小化": "core.exact.win_minimized",
        "全屏": "core.exact.win_fullscreen",
        "其他桌面": "core.exact.win_other_space",
        "虚拟屏": "core.exact.win_virtual_display",
        "外接屏": "core.exact.win_external_display",
    ]

    private static func translateCoreExtra(_ raw: String, extra: [String: String]) -> String? {
        func trFrag(_ s: String) -> String {
            s.replacingOccurrences(of: "设备代码不存在或访问密码错误", with: extra["core.frag.invalid_code_pin"] ?? "Invalid device code or access password")
             .replacingOccurrences(of: "尝试次数过多，请稍后再试", with: extra["core.frag.rate_limited"] ?? "Too many attempts, please try again later")
             .replacingOccurrences(of: "（无中继地址，候选直连IP=", with: extra["core.frag.no_relay_ips"] ?? " (no relay, direct IP candidates=")
             .replacingOccurrences(of: "（目标中继=", with: extra["core.frag.target_relay"] ?? " (relay=")
             .replacingOccurrences(of: "，候选直连IP=", with: extra["core.frag.direct_ips"] ?? ", direct IP candidates=")
             .replacingOccurrences(of: "）", with: ")")
             .replacingOccurrences(of: "局域网直连", with: extra["core.frag.lan_direct"] ?? "LAN Direct")
             .replacingOccurrences(of: "P2P 直连", with: extra["core.frag.p2p_direct"] ?? "P2P Direct")
             .replacingOccurrences(of: "中继保底", with: extra["core.frag.relay"] ?? "Relay")
             .replacingOccurrences(of: "加密中继", with: extra["core.frag.encrypted_relay"] ?? "Encrypted Relay")
        }
        func fmt(_ key: String, _ arg: String) -> String? {
            guard let tpl = extra[key] else { return nil }
            return tpl.replacingOccurrences(of: "%@", with: arg)
        }
        if let k = coreExactKeyMap[raw], let v = extra[k] { return v }
        if raw.hasPrefix("error: ") {
            return fmt("core.tpl.error", translateCoreMessage(String(raw.dropFirst("error: ".count))))
        }
        if raw.hasPrefix("正在解析目标地址 "), raw.hasSuffix("...") {
            return fmt("core.tpl.resolving_addr", String(raw.dropFirst("正在解析目标地址 ".count).dropLast(3)))
        }
        if raw.hasPrefix("正在解析历史直连地址 "), raw.hasSuffix("...") {
            return fmt("core.tpl.resolving_cached", String(raw.dropFirst("正在解析历史直连地址 ".count).dropLast(3)))
        }
        if raw.hasPrefix("正在向 "), raw.hasSuffix(" 发起 QUIC 加密握手与身份验证...") {
            return fmt("core.tpl.quic_handshake", String(raw.dropFirst("正在向 ".count).dropLast(" 发起 QUIC 加密握手与身份验证...".count)))
        }
        if raw.hasPrefix("正在查询设备代码 "), raw.hasSuffix(" 的在线地址与中继路由...") {
            return fmt("core.tpl.lookup_code", String(raw.dropFirst("正在查询设备代码 ".count).dropLast(" 的在线地址与中继路由...".count)))
        }
        if raw.hasPrefix("已获取目标节点路由") {
            return fmt("core.tpl.resolved_route", trFrag(String(raw.dropFirst("已获取目标节点路由".count))))
        }
        if raw.hasPrefix("正在通过 "), raw.hasSuffix(" 尝试穿透连接目标设备...") {
            return fmt("core.tpl.traversal_via", trFrag(String(raw.dropFirst("正在通过 ".count).dropLast(" 尝试穿透连接目标设备...".count))))
        }
        if raw.hasPrefix("正在通过 "), raw.hasSuffix(" 重试连接目标设备...") {
            return fmt("core.tpl.retry_via", trFrag(String(raw.dropFirst("正在通过 ".count).dropLast(" 重试连接目标设备...".count))))
        }
        if raw.hasPrefix("正在尝试局域网直连 "), raw.hasSuffix("...") {
            return fmt("core.tpl.try_lan", String(raw.dropFirst("正在尝试局域网直连 ".count).dropLast(3)))
        }
        if raw.hasPrefix("已建立跨网安全通道（"), raw.hasSuffix("），正在验证设备访问权限...") {
            return fmt("core.tpl.wan_tunnel", trFrag(String(raw.dropFirst("已建立跨网安全通道（".count).dropLast("），正在验证设备访问权限...".count))))
        }
        if raw.hasPrefix("寻址服务返回异常 (") {
            return fmt("core.tpl.coord_err", trFrag(String(raw.dropFirst("寻址服务返回异常 ".count))))
        }
        if raw.hasPrefix("寻址服务请求失败: ") {
            return fmt("core.tpl.coord_req_fail", String(raw.dropFirst("寻址服务请求失败: ".count)))
        }
        if raw.hasPrefix("寻址服务暂不可达（") {
            return fmt("core.tpl.coord_unreachable", String(raw.dropFirst("寻址服务暂不可达（".count)).trimmingCharacters(in: CharacterSet(charactersIn: "）")))
        }
        if raw.hasPrefix("访问密码或身份认证失败: ") {
            return fmt("core.tpl.auth_fail", String(raw.dropFirst("访问密码或身份认证失败: ".count)))
        }
        if raw.hasPrefix("建立穿透通道失败: ") {
            return fmt("core.tpl.tunnel_fail", String(raw.dropFirst("建立穿透通道失败: ".count)))
        }
        if raw.hasPrefix("直连失败 (") {
            return fmt("core.tpl.direct_fail", String(raw.dropFirst("直连失败 ".count)))
        }
        if raw.hasPrefix("无法连接目标地址 ") {
            return fmt("core.tpl.cannot_connect", String(raw.dropFirst("无法连接目标地址 ".count)))
        }
        if raw.hasPrefix("无法解析地址 ") {
            return fmt("core.tpl.cannot_resolve", String(raw.dropFirst("无法解析地址 ".count)))
        }
        if raw.hasPrefix("跨网连接串无效: ") {
            return fmt("core.tpl.invalid_ticket", String(raw.dropFirst("跨网连接串无效: ".count)))
        }
        if raw.hasPrefix("寻址服务注册失败: ") {
            return fmt("core.tpl.coord_reg_fail", String(raw.dropFirst("寻址服务注册失败: ".count)))
        }
        if raw.hasPrefix("跨网组件启动失败: ") {
            return fmt("core.tpl.wan_start_fail", String(raw.dropFirst("跨网组件启动失败: ".count)))
        }
        if raw.hasPrefix("寻址注册拒绝: ") {
            return fmt("core.tpl.coord_reg_rejected", translateCoreMessage(String(raw.dropFirst("寻址注册拒绝: ".count))))
        }
        if raw.hasPrefix("中继在线（寻址服务暂不可达，可用连接串直连: "), raw.hasSuffix("）") {
            return fmt("core.tpl.relay_online_coord_down", String(raw.dropFirst("中继在线（寻址服务暂不可达，可用连接串直连: ".count).dropLast()))
        }
        if raw.hasPrefix("寻址服务连接失败: ") {
            return fmt("core.tpl.coord_conn_fail", String(raw.dropFirst("寻址服务连接失败: ".count)))
        }
        if raw.hasPrefix("发现同局域网设备 "), raw.hasSuffix("，正在建立局域网高速直连...") {
            return fmt("core.tpl.found_lan_device", String(raw.dropFirst("发现同局域网设备 ".count).dropLast("，正在建立局域网高速直连...".count)))
        }
        if raw.hasPrefix("正在连接寻址服务验证设备码 "), raw.hasSuffix("...") {
            return fmt("core.tpl.verifying_code", String(raw.dropFirst("正在连接寻址服务验证设备码 ".count).dropLast(3)))
        }
        if raw.hasPrefix("正在通过已信任设备密钥获取 "), raw.hasSuffix(" 最新在线地址...") {
            return fmt("core.tpl.trusted_key_lookup", String(raw.dropFirst("正在通过已信任设备密钥获取 ".count).dropLast(" 最新在线地址...".count)))
        }
        if raw.hasPrefix("正在查询已信任设备 "), raw.hasSuffix(" 的最新在线地址...") {
            return fmt("core.tpl.trusted_device_lookup", String(raw.dropFirst("正在查询已信任设备 ".count).dropLast(" 的最新在线地址...".count)))
        }
        if raw.hasPrefix("检测到同网段内网地址 "), raw.hasSuffix("，正在并发竞速内网直连与跨网穿透...") {
            return fmt("core.tpl.same_subnet_race", String(raw.dropFirst("检测到同网段内网地址 ".count).dropLast("，正在并发竞速内网直连与跨网穿透...".count)))
        }
        if raw.hasPrefix("正在并发发起 IPv6 / UDP 打洞（"), raw.hasSuffix(" 个候选地址）与中继保底握手...") {
            return fmt("core.tpl.race_ipv6_udp", String(raw.dropFirst("正在并发发起 IPv6 / UDP 打洞（".count).dropLast(" 个候选地址）与中继保底握手...".count)))
        }
        if raw.hasPrefix("正在并发发起 P2P 打洞（"), raw.hasSuffix(" 个候选地址）与加密中继握手...") {
            return fmt("core.tpl.race_p2p", String(raw.dropFirst("正在并发发起 P2P 打洞（".count).dropLast(" 个候选地址）与加密中继握手...".count)))
        }
        if raw.hasPrefix("正在向 "), raw.hasSuffix(" 个候选直连地址发起 UDP / IPv6 穿透...") {
            return fmt("core.tpl.direct_udp_ipv6", String(raw.dropFirst("正在向 ".count).dropLast(" 个候选直连地址发起 UDP / IPv6 穿透...".count)))
        }
        if raw.hasPrefix("网络隧道已打通（"), raw.hasSuffix("），正在校验访问密码与设备身份...") {
            return fmt("core.tpl.tunnel_established", trFrag(String(raw.dropFirst("网络隧道已打通（".count).dropLast("），正在校验访问密码与设备身份...".count))))
        }
        if raw.hasPrefix("connected to host: ") {
            return fmt("core.tpl.connected_to_host", trFrag(String(raw.dropFirst("connected to host: ".count))))
        }
        if raw.hasPrefix("查询寻址服务失败: ") {
            return fmt("core.tpl.coord_query_fail", String(raw.dropFirst("查询寻址服务失败: ".count)))
        }
        if raw.hasPrefix("寻址服务返回 HTTP ") {
            return fmt("core.tpl.coord_http_err", String(raw.dropFirst("寻址服务返回 HTTP ".count)))
        }
        if raw.hasPrefix("解析寻址响应失败: ") {
            return fmt("core.tpl.coord_parse_fail", String(raw.dropFirst("解析寻址响应失败: ".count)))
        }
        if raw.hasPrefix("批量查询寻址服务失败: ") {
            return fmt("core.tpl.coord_batch_query_fail", String(raw.dropFirst("批量查询寻址服务失败: ".count)))
        }
        if raw.hasPrefix("解析批量寻址响应失败: ") {
            return fmt("core.tpl.coord_batch_parse_fail", String(raw.dropFirst("解析批量寻址响应失败: ".count)))
        }
        if raw.hasPrefix("请求更新接口失败: ") {
            return fmt("core.tpl.update_req_fail", String(raw.dropFirst("请求更新接口失败: ".count)))
        }
        if raw.hasPrefix("更新接口返回 HTTP ") {
            return fmt("core.tpl.update_http_err", String(raw.dropFirst("更新接口返回 HTTP ".count)))
        }
        if raw.hasPrefix("解析版本信息失败: ") {
            return fmt("core.tpl.update_parse_fail", String(raw.dropFirst("解析版本信息失败: ".count)))
        }
        if raw.hasPrefix("请求更新列表失败: ") {
            return fmt("core.tpl.update_list_req_fail", String(raw.dropFirst("请求更新列表失败: ".count)))
        }
        if raw.hasPrefix("解析版本列表失败: ") {
            return fmt("core.tpl.update_list_parse_fail", String(raw.dropFirst("解析版本列表失败: ".count)))
        }
        if raw.hasPrefix("HTTP 客户端初始化失败: ") {
            return fmt("core.tpl.http_client_init_fail", String(raw.dropFirst("HTTP 客户端初始化失败: ".count)))
        }
        let replaced = trFrag(raw)
        if replaced != raw { return replaced }
        return nil
    }

    static func translateCoreMessage(_ raw: String) -> String {
        let reason = raw.hasPrefix("connect failed: ") ? String(raw.dropFirst("connect failed: ".count)) : raw
        switch reason {
        case "Tailscale VPN unavailable": return t("tail.vpn")
        case "Tailscale MagicDNS unavailable": return t("tail.dns")
        case "Tailscale peer unavailable": return t("tail.peer")
        case "Tailscale device not visible": return t("tail.peer")
        case "Tailscale device match ambiguous": return t("tail.peer")
        case "Tailscale device identity mismatch": return t("tail.mismatch")
        case "Tailscale device code lookup failed": return t("tail.lookup")
        case "Matching Tailscale device code": return t("tail.checking")
        default: break
        }
        let lang = current
        if lang == .zhHans || raw.isEmpty { return raw }

        if let extra = extraTable(for: lang), let translated = translateCoreExtra(raw, extra: extra) {
            return translated
        }

        if let exact = coreExactMap[raw] {
            return lang == .zhHant ? exact.zhHant : exact.en
        }

        if raw.hasPrefix("error: ") {
            let inner = translateCoreMessage(String(raw.dropFirst("error: ".count)))
            return lang == .zhHant ? "錯誤：\(inner)" : "Error: \(inner)"
        }
        if raw.hasPrefix("正在解析目标地址 "), raw.hasSuffix("...") {
            let addr = String(raw.dropFirst("正在解析目标地址 ".count).dropLast(3))
            return lang == .zhHant ? "正在解析目標位址 \(addr)..." : "Resolving target address \(addr)..."
        }
        if raw.hasPrefix("正在解析历史直连地址 "), raw.hasSuffix("...") {
            let addr = String(raw.dropFirst("正在解析历史直连地址 ".count).dropLast(3))
            return lang == .zhHant ? "正在解析歷史直連位址 \(addr)..." : "Resolving cached direct address \(addr)..."
        }
        if raw.hasPrefix("正在向 "), raw.hasSuffix(" 发起 QUIC 加密握手与身份验证...") {
            let addr = String(raw.dropFirst("正在向 ".count).dropLast(" 发起 QUIC 加密握手与身份验证...".count))
            return lang == .zhHant
                ? "正在向 \(addr) 發起 QUIC 加密交握與身分驗證..."
                : "Initiating QUIC encrypted handshake with \(addr)..."
        }
        if raw.hasPrefix("发现同局域网设备 "), raw.hasSuffix("，正在建立局域网高速直连...") {
            let inner = String(raw.dropFirst("发现同局域网设备 ".count).dropLast("，正在建立局域网高速直连...".count))
            return lang == .zhHant
                ? "發現同區域網路裝置 \(inner)，正在建立區域網路高速直連..."
                : "Found LAN device \(inner), establishing high-speed LAN connection..."
        }
        if raw.hasPrefix("正在连接寻址服务验证设备码 "), raw.hasSuffix("...") {
            let code = String(raw.dropFirst("正在连接寻址服务验证设备码 ".count).dropLast(3))
            return lang == .zhHant
                ? "正在連線尋址服務驗證裝置碼 \(code)..."
                : "Verifying device code \(code) with signaling server..."
        }
        if raw.hasPrefix("正在通过已信任设备密钥获取 "), raw.hasSuffix(" 最新在线地址...") {
            let code = String(raw.dropFirst("正在通过已信任设备密钥获取 ".count).dropLast(" 最新在线地址...".count))
            return lang == .zhHant
                ? "正在透過已信任裝置金鑰取得 \(code) 最新線上位址..."
                : "Fetching latest online address for \(code) via trusted key..."
        }
        if raw.hasPrefix("正在查询已信任设备 "), raw.hasSuffix(" 的最新在线地址...") {
            let name = String(raw.dropFirst("正在查询已信任设备 ".count).dropLast(" 的最新在线地址...".count))
            return lang == .zhHant
                ? "正在查詢已信任裝置 \(name) 的最新線上位址..."
                : "Querying latest online address for trusted device \(name)..."
        }
        if raw.hasPrefix("检测到同网段内网地址 "), raw.hasSuffix("，正在并发竞速内网直连与跨网穿透...") {
            let addr = String(raw.dropFirst("检测到同网段内网地址 ".count).dropLast("，正在并发竞速内网直连与跨网穿透...".count))
            return lang == .zhHant
                ? "偵測到同網段內網位址 \(addr)，正在並行競速內網直連與跨網穿透..."
                : "Detected same-subnet address \(addr), racing LAN direct & WAN traversal..."
        }
        if raw.hasPrefix("正在并发发起 IPv6 / UDP 打洞（"), raw.hasSuffix(" 个候选地址）与中继保底握手...") {
            let cnt = String(raw.dropFirst("正在并发发起 IPv6 / UDP 打洞（".count).dropLast(" 个候选地址）与中继保底握手...".count))
            return lang == .zhHant
                ? "正在並行發起 IPv6 / UDP 打洞（\(cnt) 個候選位址）與中繼備援交握..."
                : "Racing IPv6 / UDP hole-punching (\(cnt) candidates) with relay fallback..."
        }
        if raw.hasPrefix("正在并发发起 P2P 打洞（"), raw.hasSuffix(" 个候选地址）与加密中继握手...") {
            let cnt = String(raw.dropFirst("正在并发发起 P2P 打洞（".count).dropLast(" 个候选地址）与加密中继握手...".count))
            return lang == .zhHant
                ? "正在並行發起 P2P 打洞（\(cnt) 個候選位址）與加密中繼交握..."
                : "Racing P2P hole-punching (\(cnt) candidates) with encrypted relay..."
        }
        if raw.hasPrefix("正在向 "), raw.hasSuffix(" 个候选直连地址发起 UDP / IPv6 穿透...") {
            let cnt = String(raw.dropFirst("正在向 ".count).dropLast(" 个候选直连地址发起 UDP / IPv6 穿透...".count))
            return lang == .zhHant
                ? "正在向 \(cnt) 個候選直連位址發起 UDP / IPv6 穿透..."
                : "Starting UDP / IPv6 traversal across \(cnt) direct candidates..."
        }
        if raw.hasPrefix("网络隧道已打通（"), raw.hasSuffix("），正在校验访问密码与设备身份...") {
            let mode = translateLinkModeFragment(
                String(raw.dropFirst("网络隧道已打通（".count).dropLast("），正在校验访问密码与设备身份...".count)),
                lang: lang
            )
            return lang == .zhHant
                ? "網路通道已打通（\(mode)），正在驗證存取密碼與裝置身分..."
                : "Tunnel established (\(mode)), verifying password & device identity..."
        }
        if raw.hasPrefix("connected to host: ") {
            let rest = translateLinkModeFragment(String(raw.dropFirst("connected to host: ".count)), lang: lang)
            return lang == .zhHant ? "已連線至主機: \(rest)" : "Connected to host: \(rest)"
        }
        if raw.hasPrefix("查询寻址服务失败: ") {
            let detail = String(raw.dropFirst("查询寻址服务失败: ".count))
            return lang == .zhHant ? "查詢尋址服務失敗: \(detail)" : "Signaling lookup failed: \(detail)"
        }
        if raw.hasPrefix("寻址服务返回 HTTP ") {
            let code = String(raw.dropFirst("寻址服务返回 HTTP ".count))
            return lang == .zhHant ? "尋址服務回傳 HTTP \(code)" : "Signaling server returned HTTP \(code)"
        }
        if raw.hasPrefix("解析寻址响应失败: ") {
            let detail = String(raw.dropFirst("解析寻址响应失败: ".count))
            return lang == .zhHant ? "解析尋址回應失敗: \(detail)" : "Failed to parse signaling response: \(detail)"
        }
        if raw.hasPrefix("批量查询寻址服务失败: ") {
            let detail = String(raw.dropFirst("批量查询寻址服务失败: ".count))
            return lang == .zhHant ? "批次查詢尋址服務失敗: \(detail)" : "Batch signaling lookup failed: \(detail)"
        }
        if raw.hasPrefix("解析批量寻址响应失败: ") {
            let detail = String(raw.dropFirst("解析批量寻址响应失败: ".count))
            return lang == .zhHant ? "解析批次尋址回應失敗: \(detail)" : "Failed to parse batch signaling response: \(detail)"
        }

        var out = raw
        if lang == .zhHant {
            out = out
                .replacingOccurrences(of: "设备代码不存在或访问密码错误", with: "裝置代碼不存在或存取密碼錯誤")
                .replacingOccurrences(of: "尝试次数过多，请稍后再试", with: "嘗試次數過多，請稍後再試")
                .replacingOccurrences(of: "无中继地址，候选直连IP=", with: "無中繼位址，候選直連 IP=")
                .replacingOccurrences(of: "目标中继=", with: "目標中繼=")
                .replacingOccurrences(of: "，候选直连IP=", with: "，候選直連 IP=")
                .replacingOccurrences(of: "局域网直连", with: "區域網路直連")
                .replacingOccurrences(of: "P2P 直连", with: "P2P 直連")
                .replacingOccurrences(of: "中继保底", with: "中繼備援")
                .replacingOccurrences(of: "加密中继", with: "加密中繼")
        } else {
            out = out
                .replacingOccurrences(of: "设备代码不存在或访问密码错误", with: "Invalid device code or access password")
                .replacingOccurrences(of: "尝试次数过多，请稍后再试", with: "Too many attempts, please try again later")
                .replacingOccurrences(of: "（无中继地址，候选直连IP=", with: " (no relay, direct IP candidates=")
                .replacingOccurrences(of: "（目标中继=", with: " (relay=")
                .replacingOccurrences(of: "，候选直连IP=", with: ", direct IP candidates=")
                .replacingOccurrences(of: "）", with: ")")
                .replacingOccurrences(of: "局域网直连", with: "LAN Direct")
                .replacingOccurrences(of: "P2P 直连", with: "P2P Direct")
                .replacingOccurrences(of: "中继保底", with: "Relay")
                .replacingOccurrences(of: "加密中继", with: "Encrypted Relay")
        }
        return out
    }

    private static func translateLinkModeFragment(_ text: String, lang: ResolvedLanguage) -> String {
        switch lang {
        case .zhHans:
            return text
        case .zhHant:
            return text
                .replacingOccurrences(of: "局域网直连", with: "區域網路直連")
                .replacingOccurrences(of: "P2P 直连", with: "P2P 直連")
                .replacingOccurrences(of: "中继保底", with: "中繼備援")
                .replacingOccurrences(of: "加密中继", with: "加密中繼")
        default:
            if let extra = extraTable(for: lang) {
                return text
                    .replacingOccurrences(of: "局域网直连", with: extra["core.frag.lan_direct"] ?? "LAN Direct")
                    .replacingOccurrences(of: "P2P 直连", with: extra["core.frag.p2p_direct"] ?? "P2P Direct")
                    .replacingOccurrences(of: "中继保底", with: extra["core.frag.relay"] ?? "Relay")
                    .replacingOccurrences(of: "加密中继", with: extra["core.frag.encrypted_relay"] ?? "Encrypted Relay")
            }
            return text
                .replacingOccurrences(of: "局域网直连", with: "LAN Direct")
                .replacingOccurrences(of: "P2P 直连", with: "P2P Direct")
                .replacingOccurrences(of: "中继保底", with: "Relay")
                .replacingOccurrences(of: "加密中继", with: "Encrypted Relay")
        }
    }

    private struct CorePair {
        let zhHant: String
        let en: String
    }

    private static let coreExactMap: [String: CorePair] = [
        "未启动": CorePair(zhHant: "未啟動", en: "Not started"),
        "已停止": CorePair(zhHant: "已停止", en: "Stopped"),
        "正在连接跨网打洞/中继网络...": CorePair(zhHant: "正在連線跨網打洞/中繼網路...", en: "Connecting to WAN traversal/relay network..."),
        "跨网就绪（寻址服务 + 中继在线）": CorePair(zhHant: "跨網就緒（尋址服務 + 中繼線上）", en: "WAN Ready (Signaling + Relay Online)"),
        "寻址服务已注册（直连 IPv6/UDP 就绪）": CorePair(zhHant: "尋址服務已註冊（直連 IPv6/UDP 就緒）", en: "Signaling Registered (Direct IPv6/UDP Ready)"),
        "跨网中继已就绪（未配寻址服，可复制连接串跨网直连）": CorePair(zhHant: "跨網中繼已就緒（未設定尋址服，可複製連線串跨網直連）", en: "WAN Relay Ready (No signaling server)"),
        "局域网 / IPv6 直连就绪": CorePair(zhHant: "區域網路 / IPv6 直連就緒", en: "LAN / IPv6 Direct Ready"),
        "局域网直连未响应，正在自动切换跨网穿透通道...": CorePair(zhHant: "區域網路直連未回應，正在自動切換跨網穿透通道...", en: "LAN direct timed out, switching to WAN traversal..."),
        "正在解析跨网连接串并提取候选路由...": CorePair(zhHant: "正在解析跨網連線串並擷取候選路由...", en: "Parsing direct link and extracting routes..."),
        "寻址服务未命中，正在使用本地缓存地址尝试重连...": CorePair(zhHant: "尋址服務未命中，正在使用本機快取位址嘗試重連...", en: "Signaling missed, retrying with cached address..."),
        "未配置 9 位设备码寻址服务地址：请在「网络与日志」点击「使用公共服务域名」，或直接粘贴被控端复制的 openuu:// 跨网连接串": CorePair(
            zhHant: "尚未設定 9 位裝置碼尋址服務位址：請在「設定與日誌」填寫 Coord URL，或貼上被控端複製的 openuu:// 連線串",
            en: "Signaling server (Coord URL) not configured. Set it in Settings & Logs or paste an openuu:// link."
        ),
        "正在准备对端公钥直连与加密中继路由...": CorePair(zhHant: "正在準備對端公鑰直連與加密中繼路由...", en: "Preparing direct & encrypted relay routes..."),
        "正在初始化本机打洞组件并探测本地 NAT 公网映射...": CorePair(zhHant: "正在初始化本機打洞元件並探測本機 NAT 公網映射...", en: "Initializing NAT traversal and probing public endpoint..."),
        "连接超时：双方中继或直连 UDP 不可达": CorePair(zhHant: "連線逾時：雙方中繼或直連 UDP 無法連線", en: "Connection timed out: relay or direct UDP unreachable"),
        "原连接串可能已变更，正在向寻址服务查询最新地址...": CorePair(zhHant: "原連線串可能已變更，正在向尋址服務查詢最新位址...", en: "Direct link may be stale, querying signaling server..."),
        "已获取最新在线地址，正在初始化第 2 次穿透重连...": CorePair(zhHant: "已取得最新線上位址，正在初始化第 2 次穿透重連...", en: "Fetched latest address, starting 2nd traversal attempt..."),
        "检测到本机网络通道可能已失效，正在重建打洞组件并自动重试...": CorePair(zhHant: "偵測到本機網路通道可能已失效，正在重建打洞元件並自動重試...", en: "Local network path may be stale, rebuilding traversal engine..."),
        "重试连接超时（22s）：请检查双方网络/代理或自建中继连通性": CorePair(zhHant: "重試連線逾時（22s）：請檢查雙方網路/代理或自建中繼連通性", en: "Retry timed out (22s): check network, proxy, or relay"),
        "正在通过加密中继节点寻呼远端主机...": CorePair(zhHant: "正在透過加密中繼節點呼叫遠端主機...", en: "Reaching remote host via encrypted relay..."),
        "正在穿透双端路由器 NAT 防火墙，协商最优低延迟路径...": CorePair(zhHant: "正在穿透雙端路由器 NAT 防火牆，協商最佳低延遲路徑...", en: "Traversing NAT firewalls for lowest-latency path..."),
        "直连打洞响应较慢，正在并行等待加密中继通道兜底握手（已用时 6s）...": CorePair(zhHant: "直連打洞回應較慢，正在並行等待加密中繼通道備援交握（已耗時 6s）...", en: "Direct traversal is slow, waiting for relay fallback (6s)..."),
        "跨网链路延迟较高，仍在持续重试握手中（已用时 11s）...": CorePair(zhHant: "跨網鏈路延遲較高，仍在持續重試交握中（已耗時 11s）...", en: "High WAN latency, retrying handshake (11s)..."),
        "仍在等待远端主机响应（16s / 22s 超时保护，请确认被控端在线）...": CorePair(zhHant: "仍在等待遠端主機回應（16s / 22s 逾時保護，請確認被控端在線）...", en: "Waiting for remote host response (16s / 22s timeout)..."),
        "设备代码不存在或访问密码错误": CorePair(zhHant: "裝置代碼不存在或存取密碼錯誤", en: "Invalid device code or access password"),
        "尝试次数过多，请稍后再试": CorePair(zhHant: "嘗試次數過多，請稍後再試", en: "Too many attempts, please try again later"),
        "未配置设备码寻址服务器地址 (coord_url)": CorePair(zhHant: "未設定裝置碼尋址伺服器位址 (coord_url)", en: "Signaling server (coord_url) is not configured"),
        "直连握手超时，正在切换跨网穿透重试...": CorePair(zhHant: "直連交握逾時，正在切換跨網穿透重試...", en: "Direct handshake timed out, switching to WAN traversal retry..."),
        "跨网握手超时：远端主机未响应身份认证": CorePair(zhHant: "跨網交握逾時：遠端主機未回應身分驗證", en: "WAN handshake timed out: remote host did not respond to auth"),
        "连接超时：对方设备离线或中继/UDP 不可达": CorePair(zhHant: "連線逾時：對方裝置離線或中繼/UDP 無法連線", en: "Connection timed out: remote device offline or relay/UDP unreachable"),
        "握手超时：远端主机未响应身份认证": CorePair(zhHant: "交握逾時：遠端主機未回應身分驗證", en: "Handshake timed out: remote host did not respond to auth"),
        "未获取到有效的发布版本信息": CorePair(zhHant: "未取得有效的發佈版本資訊", en: "No valid release info received"),
        "未获取到有效的测试版发布信息": CorePair(zhHant: "未取得有效的測試版發佈資訊", en: "No valid beta release info received"),
        "已最小化": CorePair(zhHant: "已最小化", en: "Minimized"),
        "全屏": CorePair(zhHant: "全螢幕", en: "Fullscreen"),
        "其他桌面": CorePair(zhHant: "其他桌面", en: "Other Space"),
        "虚拟屏": CorePair(zhHant: "虛擬螢幕", en: "Virtual Display"),
        "外接屏": CorePair(zhHant: "外接螢幕", en: "External Display"),
    ]

    // MARK: - String Table

    private struct Entry {
        let zhHans: String
        let zhHant: String
        let en: String
    }

    private static let strings: [String: Entry] = [
        // Language
        "lang.section_title": Entry(zhHans: "界面语言", zhHant: "介面語言", en: "Language"),
        "lang.picker_label": Entry(zhHans: "显示语言", zhHant: "顯示語言", en: "Display Language"),
        "lang.follow_system": Entry(zhHans: "跟随系统", zhHant: "跟隨系統", en: "Follow System"),

        // Common Buttons & Labels
        "btn.cancel": Entry(zhHans: "取消", zhHant: "取消", en: "Cancel"),
        "btn.connect": Entry(zhHans: "连接", zhHant: "連線", en: "Connect"),
        "btn.connecting": Entry(zhHans: "连接中...", zhHant: "連線中...", en: "Connecting..."),
        "btn.disconnect": Entry(zhHans: "断开", zhHant: "中斷", en: "Disconnect"),
        "btn.save": Entry(zhHans: "保存", zhHant: "儲存", en: "Save"),
        "btn.done": Entry(zhHans: "完成", zhHant: "完成", en: "Done"),
        "btn.close": Entry(zhHans: "关闭", zhHant: "關閉", en: "Close"),
        "btn.copy": Entry(zhHans: "复制", zhHant: "複製", en: "Copy"),
        "btn.clear": Entry(zhHans: "清空", zhHant: "清除", en: "Clear"),
        "btn.paste": Entry(zhHans: "粘贴", zhHant: "貼上", en: "Paste"),
        "btn.add": Entry(zhHans: "添加", zhHant: "新增", en: "Add"),
        "btn.revoke": Entry(zhHans: "撤销", zhHant: "撤銷", en: "Revoke"),
        "btn.got_it": Entry(zhHans: "知道了", zhHant: "知道了", en: "Got It"),

        // Online & Device Book
        "online.lan": Entry(zhHans: "局域网在线", zhHant: "區域網路線上", en: "LAN Online"),
        "online.wan": Entry(zhHans: "远程在线", zhHant: "遠端線上", en: "Remote Online"),
        "online.offline": Entry(zhHans: "离线/待机", zhHant: "離線/待機", en: "Offline"),
        "device.ticket_with_code": Entry(zhHans: "%@ (直连串)", zhHant: "%@ (直連線串)", en: "%@ (Direct Link)"),
        "device.ticket_only": Entry(zhHans: "跨网直连串 (openuu://…)", zhHant: "跨網直連線串 (openuu://…)", en: "Direct Link (openuu://…)"),
        "device.default_mac": Entry(zhHans: "远程 Mac", zhHant: "遠端 Mac", en: "Remote Mac"),
        "device.full_desktop": Entry(zhHans: "Mac 整屏桌面", zhHant: "Mac 全螢幕桌面", en: "Full Desktop"),
        "device.window_num": Entry(zhHans: "窗口 #%u", zhHant: "視窗 #%u", en: "Window #%u"),

        // Stream Quality & Modes
        "quality.auto": Entry(zhHans: "自动", zhHant: "自動", en: "Auto"),
        "quality.high": Entry(zhHans: "原画", zhHant: "原畫", en: "Original"),
        "quality.locked": Entry(zhHans: "锁原画", zhHant: "鎖原畫", en: "Locked Original"),
        "quality.balanced": Entry(zhHans: "均衡", zhHant: "均衡", en: "Balanced"),
        "quality.smooth": Entry(zhHans: "流畅", zhHant: "流暢", en: "Smooth"),
        "quality.low": Entry(zhHans: "极速", zhHant: "極速", en: "Fast"),
        "quality.auto.detail": Entry(zhHans: "智能降画质提速（随网络延迟自动调节）", zhHant: "智慧降畫質提速（隨網路延遲自動調節）", en: "Adaptive quality based on network latency"),
        "quality.high.detail": Entry(zhHans: "高清锐利（最高 2560P · 60帧）", zhHant: "高清銳利（最高 2560P · 60fps）", en: "Crisp HD (up to 2560P · 60 FPS)"),
        "quality.locked.detail": Entry(zhHans: "固定原画分辨率（长边最高 2560 像素），弱网时优先降帧。", zhHant: "固定原畫解析度（長邊最高 2560 像素），網路不穩時優先降低幀率。", en: "Keep the original resolution (up to 2560 px on the long edge) and lower the frame rate on slow connections."),
        "quality.balanced.detail": Entry(zhHans: "清晰均衡（1080P · 45帧）", zhHant: "清晰均衡（1080P · 45fps）", en: "Balanced clarity (1080P · 45 FPS)"),
        "quality.smooth.detail": Entry(zhHans: "降画质省流（720P · 30帧）", zhHant: "降畫質省流（720P · 30fps）", en: "Data saver (720P · 30 FPS)"),
        "quality.low.detail": Entry(zhHans: "弱网超低码率（540P · 24帧）", zhHant: "弱網超低位元率（540P · 24fps）", en: "Ultra-low bitrate (540P · 24 FPS)"),
        "mode.snug_touch": Entry(zhHans: "单指滚动", zhHant: "單指捲動", en: "Touch Scroll"),
        "mode.snug_touch_short": Entry(zhHans: "滚动", zhHant: "捲動", en: "Scroll"),
        "mode.direct_touch": Entry(zhHans: "直接触控", zhHant: "直接觸控", en: "Direct"),
        "mode.trackpad": Entry(zhHans: "触控板", zhHant: "觸控板", en: "Trackpad"),
        "fit.short": Entry(zhHans: "适应", zhHant: "符合", en: "Fit"),
        "fill.short": Entry(zhHans: "铺满", zhHant: "填滿", en: "Fill"),
        "fit.full": Entry(zhHans: "适应屏幕", zhHant: "符合螢幕", en: "Fit Screen"),
        "fill.full": Entry(zhHans: "铺满全屏", zhHant: "填滿全螢幕", en: "Fill Screen"),

        // Home View
        "a11y.close_notif": Entry(zhHans: "关闭通知", zhHant: "關閉通知", en: "Dismiss notification"),
        "home.lan_tag": Entry(zhHans: "局域网", zhHant: "區域網路", en: "LAN"),
        "home.online_short": Entry(zhHans: "在线", zhHant: "線上", en: "Online"),
        "home.trusted_tag": Entry(zhHans: "已信任 · 免密", zhHant: "已信任 · 免密", en: "Trusted · Auto-Auth"),
        "home.trusted_subtitle": Entry(zhHans: "%@ · 已信任 · 免密", zhHant: "%@ · 已信任 · 免密", en: "%@ · Trusted · Auto-Auth"),
        "home.new_version_pill": Entry(zhHans: "⬆ 新版本 %@ · 点击更新", zhHant: "⬆ 新版本 %@ · 點擊更新", en: "⬆ New %@ · Update"),
        "home.local_copied": Entry(zhHans: "已复制 %@", zhHant: "已複製 %@", en: "Copied %@"),
        "home.local_code": Entry(zhHans: "本机 %@", zhHant: "本機 %@", en: "This %@"),
        "a11y.settings_logs": Entry(zhHans: "设置与日志", zhHant: "設定與日誌", en: "Settings & Logs"),
        "home.controlling": Entry(zhHans: "正在远控 %@", zhHant: "正在遠控 %@", en: "Controlling %@"),
        "home.enter_screen": Entry(zhHans: "进入画面", zhHant: "進入畫面", en: "Resume"),
        "home.connecting_title": Entry(zhHans: "正在建立连接", zhHant: "正在建立連線", en: "Connecting"),
        "home.waited_sec": Entry(zhHans: "已等待 %ds", zhHant: "已等待 %ds", en: "%ds elapsed"),
        "a11y.dismiss_error": Entry(zhHans: "忽略错误", zhHant: "忽略錯誤", en: "Dismiss error"),
        "home.available_hosts": Entry(zhHans: "可用主机", zhHant: "可用主機", en: "Available Hosts"),
        "a11y.probe_online": Entry(zhHans: "探测在线状态", zhHant: "探測線上狀態", en: "Refresh online status"),
        "home.scanning_hint": Entry(
            zhHans: "正在扫描局域网设备，或点击右上角添加常用主机",
            zhHant: "正在掃描區域網路裝置，或點擊右上角新增常用主機",
            en: "Scanning LAN hosts, or tap Add to save a device"
        ),
        "menu.unpin_host": Entry(zhHans: "取消置顶", zhHant: "取消置頂", en: "Unpin Host"),
        "menu.pin_host": Entry(zhHans: "置顶主机", zhHant: "置頂主機", en: "Pin Host"),
        "menu.edit_host": Entry(zhHans: "编辑主机", zhHant: "編輯主機", en: "Edit Host"),
        "menu.save_to_list": Entry(zhHans: "保存到主机列表", zhHant: "儲存至主機清單", en: "Save to Hosts"),
        "menu.revoke_trust": Entry(zhHans: "撤销免密信任", zhHant: "撤銷免密信任", en: "Revoke Trust"),
        "menu.delete_host": Entry(zhHans: "删除主机", zhHant: "刪除主機", en: "Delete Host"),
        "a11y.more_actions": Entry(zhHans: "更多操作", zhHant: "更多操作", en: "More actions"),
        "home.manual_connect": Entry(zhHans: "手动连接", zhHant: "手動連線", en: "Manual Connect"),
        "home.target_placeholder": Entry(zhHans: "9 位设备码 / IP:Port / openuu://", zhHant: "9 位裝置碼 / IP:Port / openuu://", en: "9-digit Code / IP:Port / openuu://"),
        "a11y.clear": Entry(zhHans: "清除", zhHant: "清除", en: "Clear"),
        "home.pin_placeholder": Entry(zhHans: "配对码（已信任可留空）", zhHant: "配對碼（已信任可留空）", en: "PIN (optional if trusted)"),
        "a11y.hide_pw": Entry(zhHans: "隐藏密码", zhHant: "隱藏密碼", en: "Hide password"),
        "a11y.show_pw": Entry(zhHans: "显示密码", zhHant: "顯示密碼", en: "Show password"),

        // Sheets: PIN Prompt, Device Editor, Settings & Logs, Gesture Guide
        "pin.connect_to": Entry(zhHans: "连接至 %@", zhHant: "連線至 %@", en: "Connect to %@"),
        "pin.prompt_desc": Entry(
            zhHans: "首次连接请输入对端显示的 6 位配对码或访问密码，连接成功后将自动免密信任。",
            zhHant: "首次連線請輸入對端顯示的 6 位配對碼或存取密碼，連線成功後將自動免密信任。",
            en: "Enter the 6-digit PIN or access password shown on the remote host. Trusted automatically after connecting."
        ),
        "pin.reauth_desc": Entry(
            zhHans: "该主机需要重新验证访问密码（PIN）以恢复免密信任，请输入被控端显示的访问密码。",
            zhHant: "該主機需要重新驗證存取密碼（PIN）以恢復免密信任，請輸入被控端顯示的存取密碼。",
            en: "This host requires re-entering its access PIN to restore passwordless trust. Enter the PIN shown on the host."
        ),
        "pin.field_placeholder": Entry(zhHans: "输入配对码 / 访问密码", zhHant: "輸入配對碼 / 存取密碼", en: "Enter PIN / Access Password"),
        "editor.section_host": Entry(zhHans: "主机信息", zhHant: "主機資訊", en: "Host Info"),
        "editor.alias_placeholder": Entry(zhHans: "别名（如 办公室 MacBook Pro）", zhHant: "別名（如 辦公室 MacBook Pro）", en: "Alias (e.g. Office MacBook Pro)"),
        "editor.target_placeholder": Entry(zhHans: "目标地址（9 位设备码 / IP / 域名）", zhHant: "目標位址（9 位裝置碼 / IP / 網域）", en: "Target (9-digit code / IP / Host)"),
        "editor.port_placeholder": Entry(zhHans: "端口", zhHant: "連接埠", en: "Port"),
        "editor.pw_placeholder": Entry(zhHans: "保存密码 / PIN（可选）", zhHant: "儲存密碼 / PIN（選填）", en: "Saved Password / PIN (optional)"),
        "editor.section_pref": Entry(zhHans: "偏好", zhHant: "偏好", en: "Preferences"),
        "editor.pin_toggle": Entry(zhHans: "置顶主机", zhHant: "置頂主機", en: "Pin to Top"),
        "editor.notes_placeholder": Entry(zhHans: "备注", zhHant: "備註", en: "Notes"),
        "editor.add_title": Entry(zhHans: "添加主机", zhHant: "新增主機", en: "Add Host"),
        "editor.edit_title": Entry(zhHans: "编辑主机", zhHant: "編輯主機", en: "Edit Host"),
        "settings.title": Entry(zhHans: "设置与日志", zhHant: "設定與日誌", en: "Settings & Logs"),
        "settings.section_identity": Entry(zhHans: "本机身份", zhHant: "本機身分", en: "This Device"),
        "settings.device_name": Entry(zhHans: "设备名称", zhHant: "裝置名稱", en: "Device Name"),
        "settings.device_code": Entry(zhHans: "9 位设备码", zhHant: "9 位裝置碼", en: "9-Digit Code"),
        "settings.coord_status": Entry(zhHans: "信令状态", zhHant: "信令狀態", en: "Signaling"),
        "settings.ready": Entry(zhHans: "就绪", zhHant: "就緒", en: "Ready"),
        "settings.reading_identity": Entry(zhHans: "正在读取身份信息...", zhHant: "正在讀取身分資訊...", en: "Loading identity..."),
        "tail.enable": Entry(zhHans: "使用系统 Tailscale", zhHant: "使用系統 Tailscale", en: "Use system Tailscale"),
        "tail.only": Entry(zhHans: "新建远控连接仅用 Tailscale", zhHant: "新建遠端連線僅用 Tailscale", en: "Tailscale only for new connections"),
        "tail.hint": Entry(zhHans: "请先在 Tailscale 应用中登录并连接。开启 MagicDNS 后，可用 9 位设备码和访问密码匹配同一网络的设备，也可输入 Tailscale IP。", zhHant: "請先在 Tailscale App 登入並連線。開啟 MagicDNS 後，可用 9 位裝置碼與存取密碼配對同一網路的裝置，也可輸入 Tailscale IP。", en: "Connect in the Tailscale app first. With MagicDNS, use your 9-digit code and password to find a device on the same tailnet. You can also enter its Tailscale IP."),
        "tail.auto": Entry(zhHans: "同时尝试常规线路，连接后显示实际使用的线路。", zhHant: "同時嘗試一般線路，連線後顯示實際使用的線路。", en: "OpenUU also tries its usual routes and shows which one connected."),
        "tail.strict": Entry(zhHans: "必要时通过 OpenUU 寻址服务核对身份。远控和音视频仅走 Tailscale，失败时不切换线路。", zhHant: "必要時透過 OpenUU 尋址服務核對身分。遠端控制與影音僅走 Tailscale，失敗時不切換線路。", en: "OpenUU may look up device identity. Control, audio and video stay on Tailscale with no fallback."),
        "tail.vpn": Entry(zhHans: "未检测到 Tailscale 网络。请先在 Tailscale 应用中连接，并允许 OpenUU 使用该网络。", zhHant: "未偵測到 Tailscale 網路。請先在 Tailscale App 連線並允許 OpenUU 使用該網路。", en: "Connect the Tailscale app and allow OpenUU to use its VPN."),
        "tail.dns": Entry(zhHans: "无法解析 Tailscale 设备。请检查 MagicDNS 和网络连接。", zhHant: "無法解析 Tailscale 裝置。請檢查 MagicDNS 與網路連線。", en: "Check MagicDNS and the connection in the Tailscale app."),
        "tail.peer": Entry(zhHans: "未匹配到唯一设备。请确认两端在同一 Tailscale 网络，或直接输入对方的 Tailscale IP。", zhHant: "找不到唯一裝置。請確認兩端在同一 Tailscale 網路，或直接輸入對方的 Tailscale IP。", en: "No unique match. Check that both devices are on the same tailnet or enter the remote Tailscale IP."),
        "tail.mismatch": Entry(zhHans: "Tailscale 设备身份不符，已停止连接。", zhHant: "Tailscale 裝置身分不符，已停止連線。", en: "Tailscale identity mismatch. Connection stopped."),
        "tail.lookup": Entry(zhHans: "设备码查询失败，请检查寻址服务或输入 Tailscale IP。", zhHant: "裝置碼查詢失敗，請檢查尋址服務或輸入 Tailscale IP。", en: "Device lookup failed. Check the coordinator or enter the Tailscale IP."),
        "tail.checking": Entry(zhHans: "正在匹配 Tailscale 设备…", zhHant: "正在比對 Tailscale 裝置…", en: "Matching Tailscale device…"),
        "settings.section_wan": Entry(zhHans: "WAN 跨网与中继配置", zhHant: "WAN 跨網與中繼設定", en: "WAN & Relay Configuration"),
        "settings.coord_url": Entry(zhHans: "信令服务 Coord URL", zhHant: "信令服務 Coord URL", en: "Signaling Coord URL"),
        "settings.relay_url": Entry(zhHans: "中继服务 Relay URL", zhHant: "中繼服務 Relay URL", en: "Relay URL"),
        "settings.relay_token": Entry(zhHans: "中继鉴权 Token（可选）", zhHant: "中繼驗證 Token（選填）", en: "Relay Auth Token (optional)"),
        "settings.insecure_tls": Entry(zhHans: "允许自签证书 TLS (局域网/测试)", zhHant: "允許自簽憑證 TLS (區域網路/測試)", en: "Allow Self-Signed TLS"),
        "settings.save_wan": Entry(zhHans: "保存 WAN 配置", zhHant: "儲存 WAN 設定", en: "Save WAN Config"),
        "settings.saved": Entry(zhHans: "已保存", zhHant: "已儲存", en: "Saved"),
        "settings.section_prefs": Entry(zhHans: "远控偏好", zhHant: "遠控偏好", en: "Remote Preferences"),
        "settings.default_quality": Entry(zhHans: "默认画质档位", zhHant: "預設畫質檔位", en: "Default Quality"),
        "settings.default_touch": Entry(zhHans: "默认操控模式", zhHant: "預設操控模式", en: "Default Control Mode"),
        "settings.fit_mode": Entry(zhHans: "画面缩放模式", zhHant: "畫面縮放模式", en: "Display Scaling"),
        "settings.pin_tabbar": Entry(zhHans: "横屏固定顶部窗口栏", zhHant: "橫螢幕固定頂部視窗列", en: "Pin Top Tab Bar in Landscape"),
        "settings.debug_hud": Entry(zhHans: "显示性能调试 HUD (FPS / 码率)", zhHant: "顯示效能除錯 HUD (FPS / 位元率)", en: "Show Debug HUD (FPS / Bitrate)"),
        "settings.gesture_guide": Entry(zhHans: "查看远控手势指南", zhHant: "檢視遠控手勢指南", en: "Touch Gesture Guide"),
        "settings.trusted_hosts": Entry(zhHans: "已信任主机 (%d)", zhHant: "已信任主機 (%d)", en: "Trusted Hosts (%d)"),
        "settings.section_update": Entry(zhHans: "版本与自动更新", zhHant: "版本與自動更新", en: "Updates"),
        "settings.current_ver": Entry(zhHans: "当前版本", zhHant: "目前版本", en: "Current Version"),
        "settings.update_status": Entry(zhHans: "状态", zhHant: "狀態", en: "Status"),
        "settings.update_policy": Entry(zhHans: "检查策略", zhHant: "檢查策略", en: "Check Policy"),
        "settings.checking": Entry(zhHans: "正在检查...", zhHant: "正在檢查...", en: "Checking..."),
        "settings.check_now": Entry(zhHans: "立即检查更新", zhHant: "立即檢查更新", en: "Check for Updates"),
        "settings.view_upgrade": Entry(zhHans: "查看更新 / 一键升级", zhHant: "檢視更新 / 一鍵升級", en: "View Update"),
        "settings.view_notes": Entry(zhHans: "查看更新内容", zhHant: "檢視更新內容", en: "Release Notes"),
        "settings.section_selfhost": Entry(zhHans: "自建专属机房", zhHant: "自建專屬節點", en: "Self-Host Server"),
        "settings.selfhost_copied": Entry(zhHans: "已复制部署提示词并打开 GitHub", zhHant: "已複製部署提示詞並開啟 GitHub", en: "Copied Deploy Prompt & Opened GitHub"),
        "settings.selfhost_btn": Entry(zhHans: "复制 AI 部署提示词并打开 GitHub", zhHant: "複製 AI 部署提示詞並開啟 GitHub", en: "Copy AI Deploy Prompt & Open GitHub"),
        "settings.no_logs": Entry(zhHans: "暂无运行日志", zhHant: "暫無執行日誌", en: "No logs yet"),
        "settings.live_logs": Entry(zhHans: "实时日志 (%d)", zhHant: "即時日誌 (%d)", en: "Live Logs (%d)"),
        "settings.selfhost_prompt": Entry(
            zhHans: """
            请帮我部署一套私有的 OpenUU 跨网寻址（Coord）与打洞中继（Relay）服务器。
            开源仓库地址：https://github.com/onekb/OpenUU （请先拉取或阅读仓库下的 deploy/ 目录与 README.md）。

            部署要求：
            1. 云服务器方案请参考 `deploy/docker-compose.yml`、`deploy/Dockerfile.coord` 与 `deploy/Caddyfile`；零暴露公网 IP 方案请参考 `deploy/cloudflare-worker` 与 `deploy/cloudflare-relay-worker`（Cloudflare Workers + D1 + Tunnel）。
            2. 先向我确认服务器 SSH 信息与解析好的 Coord / Relay 二级域名（或是否采用纯 IP 自签证书 / Cloudflare 方案）。
            3. 自动完成容器构建启动、HTTPS 证书签发、端口放行（TCP 80/443，UDP 443/3478/7842）及中继鉴权 Bearer Token 配置，并验证 `/health` 接口返回正常。
            4. 部署完成后，直接输出需要填入 OpenUU「设置与日志」页面的三项配置：设备码寻址 (Coord URL)、打洞与中继 (Relay URL)、中继鉴权 Token。
            """,
            zhHant: """
            請幫我部署一套私有的 OpenUU 跨網尋址（Coord）與打洞中繼（Relay）伺服器。
            開源倉庫位址：https://github.com/onekb/OpenUU （請先拉取或閱讀倉庫下的 deploy/ 目錄與 README.md）。

            部署要求：
            1. 雲端伺服器方案請參考 `deploy/docker-compose.yml`、`deploy/Dockerfile.coord` 與 `deploy/Caddyfile`；零暴露公網 IP 方案請參考 `deploy/cloudflare-worker` 與 `deploy/cloudflare-relay-worker`（Cloudflare Workers + D1 + Tunnel）。
            2. 先向我確認伺服器 SSH 資訊與解析好的 Coord / Relay 二級網域（或是否採用純 IP 自簽憑證 / Cloudflare 方案）。
            3. 自動完成容器建置啟動、HTTPS 憑證簽發、連接埠放行（TCP 80/443，UDP 443/3478/7842）及中繼驗證 Bearer Token 設定，並驗證 `/health` 介面回傳正常。
            4. 部署完成後，直接輸出需要填入 OpenUU「設定與日誌」頁面的三項設定：裝置碼尋址 (Coord URL)、打洞與中繼 (Relay URL)、中繼驗證 Token。
            """,
            en: """
            Please help me deploy a private OpenUU Signaling (Coord) and Traversal/Relay server.
            Repository: https://github.com/onekb/OpenUU (please clone or inspect `deploy/` and `README.md` first).

            Requirements:
            1. For a VPS/cloud server, refer to `deploy/docker-compose.yml`, `deploy/Dockerfile.coord`, and `deploy/Caddyfile`. For a zero-exposed-IP setup, refer to `deploy/cloudflare-worker` and `deploy/cloudflare-relay-worker`.
            2. Confirm my server SSH details and Coord/Relay subdomains first (or self-signed IP / Cloudflare).
            3. Start the services, configure HTTPS and firewall ports (TCP 80/443, UDP 443/3478/7842), set the relay Bearer Token, and verify `/health`.
            4. Output the 3 fields for OpenUU Settings & Logs: Coord URL, Relay URL, and Relay Auth Token.
            """
        ),

        // Gesture Guide
        "gesture.title": Entry(zhHans: "远控手势说明", zhHant: "遠控手勢說明", en: "Touch Gesture Guide"),
        "gesture.sec1": Entry(zhHans: "单指操作（直触 & 触控板通用）", zhHant: "單指操作（直觸與觸控板通用）", en: "One-Finger Gestures"),
        "gesture.g1_t": Entry(zhHans: "单指轻点", zhHant: "單指輕點", en: "Single Tap"),
        "gesture.g1_d": Entry(zhHans: "左键单击（右键浮层菜单也可直接点击）", zhHant: "左鍵單擊（右鍵浮層選單也可直接點擊）", en: "Left-click (works on context menus too)"),
        "gesture.g2_t": Entry(zhHans: "单指双击", zhHant: "單指雙擊", en: "Double Tap"),
        "gesture.g2_d": Entry(zhHans: "左键双击", zhHant: "左鍵雙擊", en: "Double left-click"),
        "gesture.g3_t": Entry(zhHans: "长按 0.3 秒后移动", zhHant: "長按 0.3 秒後移動", en: "Hold 0.3s & Drag"),
        "gesture.g3_d": Entry(zhHans: "左键拖拽（缩放画面下也可精准拖拽）", zhHant: "左鍵拖曳（縮放畫面下也可精準拖曳）", en: "Left-button drag (works while zoomed in)"),
        "gesture.g4_t": Entry(zhHans: "长按 0.3 秒静止抬起", zhHant: "長按 0.3 秒靜止抬起", en: "Hold 0.3s & Release"),
        "gesture.g4_d": Entry(zhHans: "右键单击（带触觉反馈）", zhHant: "右鍵單擊（含觸覺回饋）", en: "Right-click (with haptic feedback)"),
        "gesture.g5_t": Entry(zhHans: "双击按住后滑动", zhHant: "雙擊按住後滑動", en: "Double-Tap Hold & Drag"),
        "gesture.g5_d": Entry(zhHans: "macOS 触控板风格左键拖拽", zhHant: "macOS 觸控板風格左鍵拖曳", en: "macOS trackpad-style drag"),
        "gesture.g6_t": Entry(zhHans: "单指滑动", zhHant: "單指滑動", en: "One-Finger Pan"),
        "gesture.g6_d": Entry(
            zhHans: "触摸铺满：单指跟手惯性滚动（滚动中轻点即停、不误点），长按拖拽选字；触控板：移动光标；经典直触：鼠标拖拽",
            zhHant: "觸控鋪滿：單指跟手慣性捲動（捲動中輕點即停、不誤觸），長按拖曳選字；觸控板：移動游標；經典直觸：滑鼠拖曳",
            en: "Touch Fit: 1-finger inertial scroll (tap while coasting brakes without clicking), hold-drag to select; Trackpad: move cursor; Direct: mouse drag"
        ),
        "gesture.sec2": Entry(zhHans: "双指操作", zhHant: "雙指操作", en: "Two-Finger Gestures"),
        "gesture.g7_t": Entry(zhHans: "双指轻点", zhHant: "雙指輕點", en: "Two-Finger Tap"),
        "gesture.g7_d": Entry(zhHans: "右键单击", zhHant: "右鍵單擊", en: "Right-click"),
        "gesture.g8_t": Entry(zhHans: "按住一指 + 轻点第二指", zhHant: "按住一指 + 輕點第二指", en: "Hold One + Tap Second"),
        "gesture.g8_d": Entry(zhHans: "单手/双手快捷右键单击", zhHant: "單手/雙手快捷右鍵單擊", en: "Quick right-click"),
        "gesture.g9_t": Entry(zhHans: "双指捏合", zhHant: "雙指捏合", en: "Two-Finger Pinch"),
        "gesture.g9_d": Entry(zhHans: "缩放画面（1.0x – 5.0x，自动防滚轮误触）", zhHant: "縮放畫面（1.0x – 5.0x，自動防滾輪誤觸）", en: "Zoom display (1.0x – 5.0x)"),
        "gesture.g10_t": Entry(zhHans: "双指平行滑动", zhHant: "雙指平行滑動", en: "Two-Finger Pan / Scroll"),
        "gesture.g10_d": Entry(zhHans: "触摸铺满放大时双指平移视野（单指继续滚动）；未放大或其他模式为平滑滚轮", zhHant: "觸控鋪滿放大時雙指平移視野（單指繼續捲動）；未放大或其他模式為平滑滾輪", en: "Touch Fit zoomed: 2-finger pan viewport (1-finger keeps scrolling); otherwise smooth scroll"),
        "gesture.sec3": Entry(zhHans: "三指与窗口管理", zhHant: "三指與視窗管理", en: "Three-Finger & Window Controls"),
        "gesture.g11_t": Entry(zhHans: "三指轻点", zhHant: "三指輕點", en: "Three-Finger Tap"),
        "gesture.g11_d": Entry(zhHans: "呼出 / 收起键盘与 Mac 快捷键栏", zhHant: "呼叫 / 收合鍵盤與 Mac 快捷鍵列", en: "Toggle keyboard & shortcut bar"),
        "gesture.g12_t": Entry(zhHans: "三指上下滑", zhHant: "三指上下滑", en: "Three-Finger Swipe"),
        "gesture.g12_d": Entry(zhHans: "横屏展开/收起顶部窗口栏，竖屏切换沉浸全屏", zhHant: "橫螢幕展開/收合頂部視窗列，直螢幕切換沉浸全螢幕", en: "Toggle top tab bar (landscape) or fullscreen (portrait)"),
        "gesture.g13_t": Entry(zhHans: "多窗口自动切换", zhHant: "多視窗自動切換", en: "Auto Window Focus"),
        "gesture.g13_d": Entry(zhHans: "远端打开新子窗口时自动聚焦并短暂浮现顶部窗口标签栏", zhHant: "遠端開啟新子視窗時自動聚焦並短暫浮現頂部視窗分頁列", en: "Auto-focus newly opened child windows with tab bar preview"),

        // Updater
        "settings.update_channel": Entry(zhHans: "更新通道", zhHant: "更新通道", en: "Update Channel"),
        "upd.channel.stable": Entry(zhHans: "稳定版（推荐）", zhHant: "穩定版（推薦）", en: "Stable (Recommended)"),
        "upd.channel.beta": Entry(zhHans: "测试版（Beta，含实验性功能）", zhHant: "測試版（Beta，含實驗性功能）", en: "Beta (Experimental)"),
        "upd.sheet.beta_badge": Entry(zhHans: "测试版 Beta", zhHant: "測試版 Beta", en: "Beta"),
        "upd.policy.launch_daily": Entry(zhHans: "打开时与每天检查", zhHant: "啟動時與每日檢查", en: "On launch & daily"),
        "upd.policy.daily": Entry(zhHans: "每天检查一次", zhHant: "每日檢查一次", en: "Daily"),
        "upd.policy.manual": Entry(zhHans: "仅手动检查", zhHant: "僅手動檢查", en: "Manual only"),
        "upd.status.not_checked": Entry(zhHans: "尚未检查", zhHant: "尚未檢查", en: "Not checked"),
        "upd.status.current": Entry(zhHans: "当前 %@", zhHant: "目前 %@", en: "Current %@"),
        "upd.status.last_checked": Entry(zhHans: "上次检查 %@", zhHant: "上次檢查 %@", en: "Checked %@"),
        "upd.status.checking": Entry(zhHans: "正在检查...", zhHant: "正在檢查...", en: "Checking..."),
        "upd.status.found": Entry(zhHans: "发现新版本 %@", zhHant: "發現新版本 %@", en: "Update %@ available"),
        "upd.status.latest": Entry(zhHans: "已是最新 (%@)", zhHant: "已是最新 (%@)", en: "Up to date (%@)"),
        "upd.status.failed": Entry(zhHans: "检查失败：%@", zhHant: "檢查失敗：%@", en: "Check failed: %@"),
        "upd.err.unreachable": Entry(zhHans: "连接更新服务失败", zhHant: "連線更新服務失敗", en: "Cannot reach update server"),
        "upd.err.http": Entry(zhHans: "HTTP 状态异常", zhHant: "HTTP 狀態異常", en: "Unexpected HTTP status"),
        "upd.sheet.title": Entry(zhHans: "版本更新", zhHant: "版本更新", en: "Software Update"),
        "upd.sheet.found": Entry(zhHans: "发现新版本 %@", zhHant: "發現新版本 %@", en: "New Version %@"),
        "upd.sheet.latest": Entry(zhHans: "当前已是最新版本", zhHant: "目前已是最新版本", en: "You're Up to Date"),
        "upd.sheet.notes_title": Entry(zhHans: "更新内容说明", zhHant: "更新內容說明", en: "Release Notes"),
        "upd.sheet.no_notes": Entry(
            zhHans: "暂无详细更新说明，可前往 GitHub Releases 查看完整变更记录。",
            zhHant: "暫無詳細更新說明，可前往 GitHub Releases 檢視完整變更記錄。",
            en: "No detailed release notes available. Visit GitHub Releases for the full changelog."
        ),
        "upd.sheet.dl_ipa": Entry(zhHans: "一键下载更新包 (.ipa)", zhHant: "一鍵下載更新檔 (.ipa)", en: "Download Update (.ipa)"),
        "upd.mirror.testing": Entry(zhHans: "正在测速下载线路…", zhHant: "正在測速下載線路…", en: "Testing download mirrors…"),
        "upd.mirror.selected": Entry(zhHans: "最快线路：%@", zhHant: "最快線路：%@", en: "Fastest mirror: %@"),
        "upd.mirror.untested": Entry(zhHans: "测速未完成，暂用 %@", zhHant: "測速未完成，暫用 %@", en: "Speed test inconclusive — using %@"),
        "upd.mirror.ms": Entry(zhHans: "%d ms", zhHant: "%d ms", en: "%d ms"),
        "upd.mirror.outpaced": Entry(zhHans: "较慢", zhHant: "較慢", en: "Slower"),
        "upd.mirror.unreachable": Entry(zhHans: "不可用", zhHant: "無法連線", en: "Unreachable"),
        "upd.mirror.fastest": Entry(zhHans: "最快", zhHant: "最快", en: "Fastest"),
        "upd.mirror.retest": Entry(zhHans: "重新测速", zhHant: "重新測速", en: "Re-test"),
        "upd.sheet.sidestore": Entry(zhHans: "SideStore 一键安装", zhHant: "SideStore 一鍵安裝", en: "Install via SideStore"),
        "upd.sheet.skip": Entry(zhHans: "忽略此版本", zhHant: "略過此版本", en: "Skip Version"),
        "upd.sheet.recheck": Entry(zhHans: "重新检查更新", zhHant: "重新檢查更新", en: "Check Again"),

        // Remote Workspace, Canvas Badges & Keyboard Dock
        "ws.close_dialog_title": Entry(zhHans: "关闭「%@」", zhHant: "關閉「%@」", en: "Close \"%@\""),
        "ws.current_window": Entry(zhHans: "当前窗口", zhHant: "目前視窗", en: "Current Window"),
        "ws.close_on_mac": Entry(zhHans: "在 Mac 上关闭该窗口 (⌘W)", zhHant: "在 Mac 上關閉該視窗 (⌘W)", en: "Close Window on Host (⌘W)"),
        "ws.switch_other_app": Entry(zhHans: "切换其他远程应用", zhHant: "切換其他遠端應用程式", en: "Switch Remote App"),
        "ws.disconnect_host": Entry(zhHans: "断开与 %@ 的远控连接", zhHant: "中斷與 %@ 的遠控連線", en: "Disconnect from %@"),
        "ws.last_window_msg": Entry(zhHans: "这是当前会话中最后一个打开的窗口，请选择操作。", zhHant: "這是目前工作階段中最後一個開啟的視窗，請選擇操作。", en: "This is the last open window in this session. Choose an action."),
        "ws.win_count": Entry(zhHans: "%d 窗", zhHant: "%d 窗", en: "%d win"),
        "ws.menu": Entry(zhHans: "菜单", zhHant: "選單", en: "Menu"),
        "a11y.step_back": Entry(zhHans: "返回上一步", zhHant: "返回上一步", en: "Back"),
        "ws.apps": Entry(zhHans: "应用", zhHant: "應用", en: "Apps"),
        "a11y.close_window": Entry(zhHans: "关闭窗口", zhHant: "關閉視窗", en: "Close window"),
        "a11y.keyboard": Entry(zhHans: "键盘", zhHant: "鍵盤", en: "Keyboard"),
        "a11y.session_menu": Entry(zhHans: "会话控制菜单", zhHant: "工作階段控制選單", en: "Session menu"),
        "a11y.collapse_bar": Entry(zhHans: "收起顶部栏", zhHant: "收合頂部列", en: "Collapse top bar"),
        "ws.switcher_title": Entry(zhHans: "切换远程应用", zhHant: "切換遠端應用程式", en: "Switch Remote App"),
        "ws.search_apps": Entry(zhHans: "搜索远程 Mac 应用...", zhHant: "搜尋遠端應用程式...", en: "Search remote apps..."),
        "ws.full_desktop_title": Entry(zhHans: "整台桌面", zhHant: "全螢幕桌面", en: "Full Desktop"),
        "ws.full_desktop_sub": Entry(zhHans: "镜像完整主显示器画面", zhHant: "鏡像完整主顯示器畫面", en: "Mirror the entire remote primary display"),
        "ws.loading_apps": Entry(zhHans: "正在获取运行中的应用...", zhHant: "正在取得執行中的應用程式...", en: "Loading running apps..."),
        "ws.no_matching_apps": Entry(zhHans: "无匹配应用", zhHant: "無符合的應用程式", en: "No matching apps"),
        "ws.quality_header": Entry(zhHans: "画质与传输效率", zhHant: "畫質與傳輸效率", en: "Quality & Streaming"),
        "ws.quality_picker": Entry(zhHans: "画质档位", zhHant: "畫質檔位", en: "Quality"),
        "ws.touch_picker": Entry(zhHans: "操控模式", zhHant: "操控模式", en: "Control Mode"),
        "ws.fit_picker": Entry(zhHans: "画面比例", zhHant: "畫面比例", en: "Display Fit"),
        "ws.zoom_label": Entry(zhHans: "画面缩放", zhHant: "畫面縮放", en: "Zoom"),
        "ws.toggle_audio": Entry(zhHans: "接收远程电脑声音", zhHant: "接收遠端電腦聲音", en: "Receive Remote Audio"),
        "ws.toggle_mute_host": Entry(zhHans: "远控时被控电脑静音", zhHant: "遠控時被控電腦靜音", en: "Mute Host Speakers"),
        "ws.toggle_pin_bar": Entry(zhHans: "固定顶部窗口栏", zhHant: "固定頂部視窗列", en: "Pin Top Tab Bar"),
        "ws.toggle_fullscreen": Entry(zhHans: "沉浸全屏模式", zhHant: "沉浸全螢幕模式", en: "Immersive Fullscreen"),
        "ws.toggle_hud": Entry(zhHans: "帧率诊断 HUD", zhHant: "幀率除錯 HUD", en: "Debug HUD"),
        "ws.action_send_file": Entry(zhHans: "发送文件", zhHant: "傳送檔案", en: "Send File"),
        "ws.action_sync_clip": Entry(zhHans: "同步剪贴板", zhHant: "同步剪貼簿", en: "Sync Clipboard"),
        "ws.action_resize_win": Entry(zhHans: "调整远程窗口适应屏幕", zhHant: "調整遠端視窗符合螢幕", en: "Fit Window to Screen"),
        "ws.action_keyframe": Entry(zhHans: "刷新视频关键帧", zhHant: "重新整理視訊關鍵幀", en: "Refresh Keyframe"),
        "ws.action_gestures": Entry(zhHans: "手势操作说明", zhHant: "手勢操作說明", en: "Touch Gesture Guide"),
        "ws.action_back_hosts": Entry(zhHans: "返回主机列表", zhHant: "返回主機清單", en: "Back to Hosts"),
        "ws.action_disconnect": Entry(zhHans: "断开远控连接", zhHant: "中斷遠控連線", en: "Disconnect Session"),

        // Canvas Gesture Badges
        "badge.right_click": Entry(zhHans: "右键", zhHant: "右鍵", en: "Right-Click"),
        "badge.drag_or_right": Entry(zhHans: "拖拽中 / 抬起右键", zhHant: "拖曳中 / 抬起右鍵", en: "Drag / Release for Right-Click"),
        "badge.left_dragging": Entry(zhHans: "左键拖拽中", zhHant: "左鍵拖曳中", en: "Dragging"),
        "badge.dbl_dragging": Entry(zhHans: "双击拖拽中", zhHant: "雙擊拖曳中", en: "Double-Tap Dragging"),

        // Keyboard Dock
        "kbd.page_main": Entry(zhHans: "常用按键", zhHant: "常用按鍵", en: "Keys"),
        "kbd.page_combos": Entry(zhHans: "组合键", zhHant: "組合鍵", en: "Combos"),
        "kbd.composing": Entry(zhHans: "拼音: %@", zhHant: "輸入: %@", en: "IME: %@"),
        "kbd.expand": Entry(zhHans: "展开", zhHant: "展開", en: "More"),
        "kbd.collapse": Entry(zhHans: "收起", zhHant: "收合", en: "Hide"),
        "kbd.hide_ime": Entry(zhHans: "收输入法", zhHant: "收鍵盤", en: "Hide KB"),
        "kbd.show_ime": Entry(zhHans: "输入法", zhHant: "輸入法", en: "Keyboard"),
        "kbd.space": Entry(zhHans: "Space 空格", zhHant: "Space 空白鍵", en: "Space"),
        "kbd.return": Entry(zhHans: "⏎ 回车", zhHant: "⏎ Enter", en: "⏎ Return"),
        "kbd.copy": Entry(zhHans: "复制", zhHant: "複製", en: "Copy"),
        "kbd.paste": Entry(zhHans: "粘贴", zhHant: "貼上", en: "Paste"),
        "kbd.cut": Entry(zhHans: "剪切", zhHant: "剪下", en: "Cut"),
        "kbd.undo": Entry(zhHans: "撤销", zhHant: "復原", en: "Undo"),
        "kbd.select_all": Entry(zhHans: "全选", zhHant: "全選", en: "All"),
        "kbd.save": Entry(zhHans: "保存", zhHant: "儲存", en: "Save"),
        "kbd.find": Entry(zhHans: "查找", zhHant: "尋找", en: "Find"),
        "kbd.refresh": Entry(zhHans: "刷新", zhHant: "重整", en: "Reload"),
        "kbd.new_tab": Entry(zhHans: "新标签", zhHant: "新分頁", en: "New Tab"),
        "kbd.close_win": Entry(zhHans: "关窗口", zhHant: "關視窗", en: "Close"),
        "kbd.new_doc": Entry(zhHans: "新建", zhHant: "新增", en: "New"),
        "kbd.search": Entry(zhHans: "搜索", zhHant: "搜尋", en: "Search"),
        "kbd.switch_app": Entry(zhHans: "切应用", zhHant: "切應用", en: "Switch"),
        "kbd.left_space": Entry(zhHans: "左桌面", zhHant: "左桌面", en: "Space ←"),
        "kbd.right_space": Entry(zhHans: "右桌面", zhHant: "右桌面", en: "Space →"),
        "kbd.mission_ctrl": Entry(zhHans: "调度中心", zhHant: "指揮中心", en: "Mission"),
        "kbd.back": Entry(zhHans: "后退", zhHant: "上一頁", en: "Back"),
        "kbd.forward": Entry(zhHans: "前进", zhHant: "下一頁", en: "Forward"),
        "kbd.redo": Entry(zhHans: "重做", zhHant: "重做", en: "Redo"),
        "kbd.quit_app": Entry(zhHans: "退出应用", zhHant: "結束應用", en: "Quit"),

        // ViewModel Status & Logs
        "vm.disconnected": Entry(zhHans: "未连接", zhHant: "未連線", en: "Disconnected"),
        "vm.core_ready": Entry(zhHans: "OpenUU Core 已就绪 (%@, %@)", zhHant: "OpenUU Core 已就緒 (%@, %@)", en: "OpenUU Core ready (%@, %@)"),
        "vm.upd_prefix": Entry(zhHans: "[更新] %@", zhHant: "[更新] %@", en: "[Update] %@"),
        "vm.connecting_to": Entry(zhHans: "正在发起连接 %@...", zhHant: "正在發起連線 %@...", en: "Connecting to %@..."),
        "vm.handshaking": Entry(zhHans: "握手中...", zhHant: "交握中...", en: "Handshaking..."),
        "vm.log_smart_connect": Entry(zhHans: "发起智能连接: %@", zhHant: "發起智慧連線: %@", en: "Smart connect: %@"),
        "vm.err_invalid_params": Entry(zhHans: "连接参数无效", zhHant: "連線參數無效", en: "Invalid connection parameters"),
        "vm.log_smart_invalid": Entry(zhHans: "connectSmart 参数校验失败", zhHant: "connectSmart 參數驗證失敗", en: "connectSmart parameter validation failed"),
        "vm.connecting_direct": Entry(zhHans: "正在直连 %@:%u...", zhHant: "正在直連 %@:%u...", en: "Connecting directly to %@:%u..."),
        "vm.direct_handshaking": Entry(zhHans: "直连握手中...", zhHant: "直連交握中...", en: "Direct handshaking..."),
        "vm.log_lan_connect": Entry(zhHans: "发起局域网直连: %@:%u", zhHant: "發起區域網路直連: %@:%u", en: "LAN direct connect: %@:%u"),
        "vm.err_invalid_direct": Entry(zhHans: "直连参数无效", zhHant: "直連參數無效", en: "Invalid direct connection parameters"),
        "vm.disconnected_done": Entry(zhHans: "已断开连接", zhHant: "已中斷連線", en: "Disconnected"),
        "vm.log_user_disconnect": Entry(zhHans: "已主动断开连接", zhHant: "已主動中斷連線", en: "Disconnected by user"),
        "vm.log_open_app": Entry(zhHans: "打开远程应用: %@ (%@)", zhHant: "開啟遠端應用程式: %@ (%@)", en: "Opening remote app: %@ (%@)"),
        "vm.log_quality_synced": Entry(zhHans: "画质档位已同步: %@ (%uP · %ufps · %ukbps)", zhHant: "畫質檔位已同步: %@ (%uP · %ufps · %ukbps)", en: "Quality synced: %@ (%uP · %ufps · %ukbps)"),
        "vm.notice_back_window": Entry(zhHans: "返回窗口 · %@", zhHant: "返回視窗 · %@", en: "Back · %@"),
        "vm.notice_new_window": Entry(zhHans: "新窗口 · %@", zhHant: "新視窗 · %@", en: "New Window · %@"),
        "vm.log_resize": Entry(zhHans: "已请求调整窗口尺寸: %d×%d", zhHant: "已請求調整視窗尺寸: %d×%d", en: "Requested window resize: %d×%d"),
        "vm.log_clip_sent_text": Entry(zhHans: "已同步本机剪贴板文本至远端 (%d 字)", zhHant: "已同步本機剪貼簿文字至遠端 (%d 字)", en: "Synced clipboard text to host (%d chars)"),
        "vm.log_clip_sent_img": Entry(zhHans: "已同步本机剪贴板图片至远端 (%d KB)", zhHant: "已同步本機剪貼簿圖片至遠端 (%d KB)", en: "Synced clipboard image to host (%d KB)"),
        "vm.log_open_win_first": Entry(zhHans: "请先打开一个远程窗口再发送文件", zhHant: "請先開啟一個遠端視窗再傳送檔案", en: "Open a remote window before sending files"),
        "vm.log_file_sent": Entry(zhHans: "已发送文件至远程窗口: %@", zhHant: "已傳送檔案至遠端視窗: %@", en: "Sent file to remote window: %@"),
        "vm.log_file_failed": Entry(zhHans: "发送文件失败: %@", zhHant: "傳送檔案失敗: %@", en: "Failed to send file: %@"),
        "vm.log_file_read_err": Entry(zhHans: "读取所选文件失败: %@", zhHant: "讀取所選檔案失敗: %@", en: "Failed to read selected file: %@"),
        "vm.log_wan_saved": Entry(zhHans: "WAN 配置已保存 (%@)", zhHant: "WAN 設定已儲存 (%@)", en: "WAN config saved (%@)"),
        "vm.log_wan_failed": Entry(zhHans: "保存 WAN 配置失败", zhHant: "儲存 WAN 設定失敗", en: "Failed to save WAN config"),
        "vm.log_revoked_trust": Entry(zhHans: "已撤销信任设备: %@", zhHant: "已撤銷信任裝置: %@", en: "Revoked trusted device: %@"),
        "vm.log_orientation_err": Entry(zhHans: "旋转屏幕请求反馈: %@", zhHant: "旋轉螢幕請求回饋: %@", en: "Orientation request error: %@"),
        "vm.link_lan": Entry(zhHans: "LAN 直连", zhHant: "LAN 直連", en: "LAN Direct"),
        "vm.link_p2p": Entry(zhHans: "P2P 直连", zhHant: "P2P 直連", en: "P2P Direct"),
        "vm.link_relay": Entry(zhHans: "中继", zhHant: "中繼", en: "Relay"),
        "vm.log_clip_recv_text": Entry(zhHans: "已接收远端剪贴板文本 (%d 字)", zhHant: "已接收遠端剪貼簿文字 (%d 字)", en: "Received host clipboard text (%d chars)"),
        "vm.log_clip_recv_img": Entry(zhHans: "已接收远端剪贴板图片 (%d KB)", zhHant: "已接收遠端剪貼簿圖片 (%d KB)", en: "Received host clipboard image (%d KB)"),
        "vm.log_badge_update": Entry(zhHans: "角标更新: %@ -> %@", zhHant: "角標更新: %@ -> %@", en: "Badge update: %@ -> %@"),
        "vm.log_file_recv": Entry(zhHans: "收到远程文件: %@", zhHant: "收到遠端檔案: %@", en: "Received remote file: %@"),
        "vm.log_upd_skipped": Entry(zhHans: "已忽略版本 v%@", zhHant: "已略過版本 v%@", en: "Skipped version v%@"),

        // Snug Touch Mode & App Library
        "ws.tab_running": Entry(zhHans: "运行中", zhHant: "執行中", en: "Running"),
        "ws.tab_all_apps": Entry(zhHans: "全部应用", zhHant: "全部應用", en: "All Apps"),
        "ws.section_pinned": Entry(zhHans: "置顶常驻", zhHant: "置頂常駐", en: "Pinned"),
        "ws.section_mru": Entry(zhHans: "最近活跃", zhHant: "最近活躍", en: "Recent Active"),
        "ws.pin_app": Entry(zhHans: "置顶应用", zhHant: "置頂應用", en: "Pin App"),
        "ws.unpin_app": Entry(zhHans: "取消置顶", zhHant: "取消置頂", en: "Unpin"),
        "ws.new_window": Entry(zhHans: "新建窗口", zhHant: "新增視窗", en: "New Window"),
        "ws.quit_app": Entry(zhHans: "退出应用", zhHant: "結束應用", en: "Quit App"),
        "ws.force_quit_app": Entry(zhHans: "强制退出", zhHant: "強制結束", en: "Force Quit"),
        "ws.win_minimized": Entry(zhHans: "最小化", zhHant: "最小化", en: "Minimized"),
        "ws.win_fullscreen": Entry(zhHans: "全屏", zhHant: "全螢幕", en: "Fullscreen"),
        "ws.search_apps_pinyin": Entry(zhHans: "搜索应用或窗口（支持拼音首字母如 bwl）...", zhHant: "搜尋應用或視窗（支援拼音首字母）...", en: "Search apps or windows (supports Pinyin)..."),
        "ws.font_zoom_label": Entry(zhHans: "远程终端/编辑器字号", zhHant: "遠端終端機/編輯器字級", en: "Remote Font Size"),
        "ws.font_zoom_reset": Entry(zhHans: "默认", zhHant: "預設", en: "Auto"),
        "ws.density_header": Entry(zhHans: "铺满窗口清晰度与视野宽度", zhHant: "鋪滿視窗清晰度與視野寬度", en: "Touch Fit Resolution & Width"),
        "ws.density_auto": Entry(zhHans: "适中默认", zhHant: "適中預設", en: "Default"),
        "ws.density_sharp": Entry(zhHans: "1:1 最清晰", zhHant: "1:1 最清晰", en: "1:1 Sharpest"),
        "ws.density_wide": Entry(zhHans: "更多内容", zhHant: "更多內容", en: "More Content"),
        "ws.touch_fit_desc": Entry(zhHans: "在被控端原屏幕就地适配手机比例（不挪入虚拟屏）· 退出自动还原", zhHant: "在被控端原螢幕就地適配手機比例（不移入虛擬螢幕）· 離開自動還原", en: "In-place window fit on original display (never moved to virtual screen) · auto-restores"),
        "badge.scroll_braked": Entry(zhHans: "已急停滚动", zhHant: "已急停捲動", en: "Scroll Stopped"),
        "layout.header": Entry(zhHans: "窗口布局模式", zhHant: "視窗佈局模式", en: "Window Layout"),
        "layout.preserve": Entry(zhHans: "保持原窗口布局", zhHant: "保持原視窗佈局", en: "Original Layout"),
        "layout.preserve_short": Entry(zhHans: "原布局", zhHant: "原佈局", en: "Original"),
        "layout.adaptive": Entry(zhHans: "自适应手机窗口", zhHant: "自適應手機視窗", en: "Snug Fit"),
        "layout.adaptive_short": Entry(zhHans: "自适应", zhHant: "自適應", en: "Snug Fit"),
        "layout.full_desktop_note": Entry(zhHans: "整屏桌面模式下保持原始桌面分辨率，不修改窗口大小", zhHant: "全螢幕桌面模式下保持原始桌面解析度，不修改視窗大小", en: "Full Desktop preserves native desktop layout without resizing windows"),
        "layout.exclude_this_app": Entry(zhHans: "此应用始终保持原窗口布局", zhHant: "此應用始終保持原視窗佈局", en: "Keep original layout for this app"),
        "layout.restore_now": Entry(zhHans: "立即还原被控端所有窗口", zhHant: "立即還原被控端所有視窗", en: "Restore All Host Windows Now"),
        "layout.restored_toast": Entry(zhHans: "已还原被控端窗口尺寸", zhHant: "已還原被控端視窗尺寸", en: "Host windows restored"),
        "dock.keyboard": Entry(zhHans: "键盘", zhHant: "鍵盤", en: "Keyboard"),
        "dock.right_click": Entry(zhHans: "右键", zhHant: "右鍵", en: "Right Click"),
        "dock.more": Entry(zhHans: "更多", zhHant: "更多", en: "More"),
        "ws.opened_windows_sec": Entry(zhHans: "当前打开的窗口", zhHant: "目前開啟的視窗", en: "Opened Windows"),
        "ws.swipe_switch_hint": Entry(zhHans: "左右轻扫顶部窗口胶囊可快速切窗", zhHant: "左右輕掃頂部視窗膠囊可快速切窗", en: "Swipe top capsule left/right to switch windows"),
        "snug.section_title": Entry(zhHans: "远程窗口自适应 (Snug 参数)", zhHant: "遠端視窗自適應 (Snug 參數)", en: "Adaptive Window Fit (Snug)"),
        "snug.default_layout": Entry(zhHans: "默认窗口布局", zhHant: "預設視窗佈局", en: "Default Window Layout"),
        "snug.density_label": Entry(zhHans: "视野密度（手机字号感）", zhHant: "視野密度（手機字級感）", en: "View Density (UI Scale)"),
        "snug.density_compact": Entry(zhHans: "紧凑 85%", zhHant: "緊湊 85%", en: "Compact 85%"),
        "snug.density_standard": Entry(zhHans: "标准 100%", zhHant: "標準 100%", en: "Standard 100%"),
        "snug.density_large": Entry(zhHans: "大字 125%", zhHant: "大字 125%", en: "Large 125%"),
        "snug.density_width_hint": Entry(zhHans: "%d%%（约 %dpt 宽）", zhHant: "%d%%（約 %dpt 寬）", en: "%d%% (~%dpt wide)"),
        "snug.height_policy": Entry(zhHans: "屏幕高度不足时", zhHant: "螢幕高度不足時", en: "When Host Screen Is Short"),
        "snug.height_proportional": Entry(zhHans: "等比缩放铺满（无黑边）", zhHant: "等比縮放填滿（無黑邊）", en: "Proportional Fit (No Bars)"),
        "snug.height_preserve_width": Entry(zhHans: "优先保持窗口宽度", zhHant: "優先保持視窗寬度", en: "Preserve Window Width"),
        "snug.switch_restore": Entry(zhHans: "切换窗口时还原上一窗口", zhHant: "切換視窗時還原上一視窗", en: "Restore Previous Window on Switch"),
        "snug.follow_rotate": Entry(zhHans: "横竖屏旋转自动跟随适配", zhHant: "橫豎屏旋轉自動跟隨適配", en: "Follow Device Rotation"),
        "snug.disconnect_grace": Entry(zhHans: "断线还原宽限期", zhHant: "斷線還原寬限期", en: "Disconnect Restore Grace"),
        "snug.grace_0": Entry(zhHans: "立即还原", zhHant: "立即還原", en: "Immediate"),
        "snug.grace_15": Entry(zhHans: "15 秒", zhHant: "15 秒", en: "15s"),
        "snug.grace_60": Entry(zhHans: "60 秒", zhHant: "60 秒", en: "60s"),
        "snug.excluded_apps": Entry(zhHans: "保持原布局的应用 (%d)", zhHant: "保持原佈局的應用 (%d)", en: "Excluded Apps (%d)"),
    ]
}
