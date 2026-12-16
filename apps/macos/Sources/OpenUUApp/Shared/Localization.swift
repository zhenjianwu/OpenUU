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

    /// Native/localized label shown in the language selector.
    /// Specific languages always keep their autonym so users can always find their own language.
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
    static let openuuLanguageDidChange = Notification.Name("ren.onekb.openuu.languageDidChange")
}

// MARK: - Thread-safe Runtime State

private final class L10nLockStore: @unchecked Sendable {
    static let shared = L10nLockStore()
    static let prefKey = "openuu.shared.appLanguage"

    private let lock = NSLock()
    private var _selection: AppLanguage
    private var _resolved: ResolvedLanguage

    private init() {
        let raw = UserDefaults.standard.string(forKey: Self.prefKey)
            ?? UserDefaults(suiteName: "ren.onekb.openuu")?.string(forKey: Self.prefKey)
            ?? AppLanguage.system.rawValue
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

    func setSelection(_ sel: AppLanguage, persist: Bool) {
        lock.lock()
        _selection = sel
        _resolved = ResolvedLanguage.resolve(sel)
        lock.unlock()
        if persist {
            UserDefaults.standard.set(sel.rawValue, forKey: Self.prefKey)
        }
    }
}

@MainActor
final class AppLanguageManager: ObservableObject {
    static let shared = AppLanguageManager()

    @Published var selection: AppLanguage {
        didSet {
            guard selection != oldValue else { return }
            L10nLockStore.shared.setSelection(selection, persist: persistChanges)
            NotificationCenter.default.post(name: .openuuLanguageDidChange, object: selection)
        }
    }

    private var persistChanges: Bool = true

    private init() {
        self.selection = L10nLockStore.shared.selection
    }

    /// Used by out-of-process `--dock-proxy` helper processes to mirror the parent app's language.
    func applyExternalLanguage(_ rawValue: String) {
        let sel = AppLanguage(rawValue: rawValue) ?? .system
        persistChanges = false
        L10nLockStore.shared.setSelection(sel, persist: false)
        if selection != sel {
            selection = sel
        } else {
            NotificationCenter.default.post(name: .openuuLanguageDidChange, object: sel)
        }
    }
}

// MARK: - L10n Lookup & Core Message Translator

enum L10n {
    static var current: ResolvedLanguage {
        L10nLockStore.shared.resolved
    }

    static var selection: AppLanguage {
        L10nLockStore.shared.selection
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

    /// Maps canonical stored group tags ("常用", "办公", "家里", "服务器") to localized display labels,
    /// while preserving custom user-entered group tags verbatim.
    static func displayGroupTag(_ raw: String) -> String {
        switch raw {
        case "常用": return t("group.frequent")
        case "办公": return t("group.work")
        case "家里": return t("group.home")
        case "服务器": return t("group.server")
        default: return raw
        }
    }

    /// Maps a user-entered/displayed group tag back to canonical storage tag if it matches a built-in group.
    static func canonicalGroupTag(_ input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "常用" }
        switch trimmed {
        case "常用", "Frequent", "よく使う", "자주 사용", "Häufig", "Frecuentes", "Fréquents", "Frequentes", "Частые":
            return "常用"
        case "办公", "辦公", "Work", "仕事", "업무", "Büro", "Trabajo", "Bureau", "Trabalho", "Работа":
            return "办公"
        case "家里", "家裡", "Home", "自宅", "집", "Zuhause", "Casa", "Maison", "Дом":
            return "家里"
        case "服务器", "伺服器", "Server", "サーバー", "서버", "Servidor", "Serveur", "Сервер":
            return "服务器"
        default:
            return trimmed
        }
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
        "未配置 9 位设备码寻址服务地址：请在「网络与日志」点击「使用公共服务域名」，或直接粘贴被控端复制的 openuu:// 跨网连接串": "core.exact.no_coord_desktop",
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
            let inner = translateCoreMessage(String(raw.dropFirst("error: ".count)))
            return fmt("core.tpl.error", inner)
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

    /// Translates status & error messages emitted by Rust `openuu-core` / `openuu-coord` into the active UI language.
    /// Safe to call repeatedly on already-localized or raw strings.
    static func translateCoreMessage(_ raw: String) -> String {
        switch raw {
        case "Matching Tailscale device code": return t("ts.matching")
        case "Tailscale has no visible peers": return t("ts.noPeers")
        case "Tailscale peer unavailable", "Tailscale device not visible": return t("ts.notVisible")
        case "Tailscale device match ambiguous": return t("ts.ambiguous")
        case "Tailscale device identity mismatch": return t("ts.mismatch")
        case "Tailscale device code lookup failed": return t("ts.lookupFailed")
        default: break
        }
        let lang = current
        if lang == .zhHans || raw.isEmpty { return raw }

        if let extra = extraTable(for: lang), let translated = translateCoreExtra(raw, extra: extra) {
            return translated
        }

        // Exact matches first
        if let exact = coreExactMap[raw] {
            return lang == .zhHant ? exact.zhHant : exact.en
        }

        // Handle "error: <inner>" wrapper
        if raw.hasPrefix("error: ") {
            let inner = String(raw.dropFirst("error: ".count))
            let translatedInner = translateCoreMessage(inner)
            return lang == .zhHant ? "錯誤：\(translatedInner)" : "Error: \(translatedInner)"
        }

        // Prefix & pattern matches
        if raw.hasPrefix("跨网组件启动失败: ") {
            let detail = String(raw.dropFirst("跨网组件启动失败: ".count))
            return lang == .zhHant ? "跨網元件啟動失敗: \(detail)" : "WAN component failed to start: \(detail)"
        }
        if raw.hasPrefix("寻址注册拒绝: ") {
            let detail = translateCoreMessage(String(raw.dropFirst("寻址注册拒绝: ".count)))
            return lang == .zhHant ? "尋址註冊拒絕: \(detail)" : "Signaling registration rejected: \(detail)"
        }
        if raw.hasPrefix("中继在线（寻址服务暂不可达，可用连接串直连: "), raw.hasSuffix("）") {
            let detail = String(raw.dropFirst("中继在线（寻址服务暂不可达，可用连接串直连: ".count).dropLast())
            return lang == .zhHant
                ? "中繼線上（尋址服務暫不可達，可用連線串直連: \(detail)）"
                : "Relay online (signaling unreachable; direct ticket available: \(detail))"
        }
        if raw.hasPrefix("寻址服务连接失败: ") {
            let detail = String(raw.dropFirst("寻址服务连接失败: ".count))
            return lang == .zhHant ? "尋址服務連線失敗: \(detail)" : "Failed to connect to signaling server: \(detail)"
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
            var mode = String(raw.dropFirst("网络隧道已打通（".count).dropLast("），正在校验访问密码与设备身份...".count))
            mode = translateLinkModeFragment(mode, lang: lang)
            return lang == .zhHant
                ? "網路通道已打通（\(mode)），正在驗證存取密碼與裝置身分..."
                : "Tunnel established (\(mode)), verifying password & device identity..."
        }
        if raw.hasPrefix("connected to host: ") {
            let rest = translateLinkModeFragment(String(raw.dropFirst("connected to host: ".count)), lang: lang)
            return lang == .zhHant ? "已連線至主機: \(rest)" : "Connected to host: \(rest)"
        }
        if raw.hasPrefix("请求更新接口失败: ") {
            let detail = String(raw.dropFirst("请求更新接口失败: ".count))
            return lang == .zhHant ? "請求更新介面失敗: \(detail)" : "Update API request failed: \(detail)"
        }
        if raw.hasPrefix("更新接口返回 HTTP ") {
            let code = String(raw.dropFirst("更新接口返回 HTTP ".count))
            return lang == .zhHant ? "更新介面回傳 HTTP \(code)" : "Update server returned HTTP \(code)"
        }
        if raw.hasPrefix("解析版本信息失败: ") {
            let detail = String(raw.dropFirst("解析版本信息失败: ".count))
            return lang == .zhHant ? "解析版本資訊失敗: \(detail)" : "Failed to parse version info: \(detail)"
        }
        if raw.hasPrefix("请求更新列表失败: ") {
            let detail = String(raw.dropFirst("请求更新列表失败: ".count))
            return lang == .zhHant ? "請求更新清單失敗: \(detail)" : "Failed to fetch release list: \(detail)"
        }
        if raw.hasPrefix("解析版本列表失败: ") {
            let detail = String(raw.dropFirst("解析版本列表失败: ".count))
            return lang == .zhHant ? "解析版本清單失敗: \(detail)" : "Failed to parse release list: \(detail)"
        }
        if raw.hasPrefix("HTTP 客户端初始化失败: ") {
            let detail = String(raw.dropFirst("HTTP 客户端初始化失败: ".count))
            return lang == .zhHant ? "HTTP 用戶端初始化失敗: \(detail)" : "HTTP client init failed: \(detail)"
        }
        if raw.hasPrefix("查询寻址服务失败: ") {
            let detail = String(raw.dropFirst("查询寻址服务失败: ".count))
            return lang == .zhHant ? "查詢尋址服務失敗: \(detail)" : "Signaling lookup failed: \(detail)"
        }
        if raw.hasPrefix("批量查询寻址服务失败: ") {
            let detail = String(raw.dropFirst("批量查询寻址服务失败: ".count))
            return lang == .zhHant ? "批次查詢尋址服務失敗: \(detail)" : "Batch signaling lookup failed: \(detail)"
        }
        if raw.hasPrefix("寻址服务返回 HTTP ") {
            let code = String(raw.dropFirst("寻址服务返回 HTTP ".count))
            return lang == .zhHant ? "尋址服務回傳 HTTP \(code)" : "Signaling server returned HTTP \(code)"
        }
        if raw.hasPrefix("解析寻址响应失败: ") {
            let detail = String(raw.dropFirst("解析寻址响应失败: ".count))
            return lang == .zhHant ? "解析尋址回應失敗: \(detail)" : "Failed to parse signaling response: \(detail)"
        }
        if raw.hasPrefix("解析批量寻址响应失败: ") {
            let detail = String(raw.dropFirst("解析批量寻址响应失败: ".count))
            return lang == .zhHant ? "解析批次尋址回應失敗: \(detail)" : "Failed to parse batch signaling response: \(detail)"
        }

        // Common embedded phrases (e.g., error suffixes from openuu-core)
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
        "跨网中继已就绪（未配寻址服，可复制连接串跨网直连）": CorePair(zhHant: "跨網中繼已就緒（未設定尋址服，可複製連線串跨網直連）", en: "WAN Relay Ready (No signaling server; copy direct link to connect)"),
        "局域网 / IPv6 直连就绪": CorePair(zhHant: "區域網路 / IPv6 直連就緒", en: "LAN / IPv6 Direct Ready"),
        "局域网直连未响应，正在自动切换跨网穿透通道...": CorePair(zhHant: "區域網路直連未回應，正在自動切換跨網穿透通道...", en: "LAN direct timed out, switching to WAN traversal..."),
        "正在解析跨网连接串并提取候选路由...": CorePair(zhHant: "正在解析跨網連線串並擷取候選路由...", en: "Parsing direct ticket and extracting candidate routes..."),
        "寻址服务未命中，正在使用本地缓存地址尝试重连...": CorePair(zhHant: "尋址服務未命中，正在使用本機快取位址嘗試重連...", en: "Signaling lookup missed, retrying with cached address..."),
        "未配置 9 位设备码寻址服务地址：请在「网络与日志」点击「使用公共服务域名」，或直接粘贴被控端复制的 openuu:// 跨网连接串": CorePair(
            zhHant: "尚未設定 9 位裝置碼尋址服務位址：請在「網路與日誌」點擊「使用公共服務網域」，或直接貼上被控端複製的 openuu:// 跨網連線串",
            en: "Signaling server (Coord URL) not configured: click \"Use Public Servers\" in Network & Logs, or paste an openuu:// direct link from the host."
        ),
        "正在准备对端公钥直连与加密中继路由...": CorePair(zhHant: "正在準備對端公鑰直連與加密中繼路由...", en: "Preparing peer public-key direct & encrypted relay routes..."),
        "正在初始化本机打洞组件并探测本地 NAT 公网映射...": CorePair(zhHant: "正在初始化本機打洞元件並探測本機 NAT 公網映射...", en: "Initializing NAT traversal and probing public endpoint..."),
        "连接超时：双方中继或直连 UDP 不可达": CorePair(zhHant: "連線逾時：雙方中繼或直連 UDP 無法連線", en: "Connection timed out: relay or direct UDP unreachable"),
        "原连接串可能已变更，正在向寻址服务查询最新地址...": CorePair(zhHant: "原連線串可能已變更，正在向尋址服務查詢最新位址...", en: "Direct ticket may be stale, querying signaling server for latest address..."),
        "已获取最新在线地址，正在初始化第 2 次穿透重连...": CorePair(zhHant: "已取得最新線上位址，正在初始化第 2 次穿透重連...", en: "Fetched latest online address, starting 2nd traversal attempt..."),
        "检测到本机网络通道可能已失效，正在重建打洞组件并自动重试...": CorePair(zhHant: "偵測到本機網路通道可能已失效，正在重建打洞元件並自動重試...", en: "Local network path may be stale, rebuilding traversal engine and retrying..."),
        "重试连接超时（22s）：请检查双方网络/代理或自建中继连通性": CorePair(zhHant: "重試連線逾時（22s）：請檢查雙方網路/代理或自建中繼連通性", en: "Retry timed out (22s): check network, proxy, or custom relay connectivity"),
        "正在通过加密中继节点寻呼远端主机...": CorePair(zhHant: "正在透過加密中繼節點呼叫遠端主機...", en: "Reaching remote host via encrypted relay..."),
        "正在穿透双端路由器 NAT 防火墙，协商最优低延迟路径...": CorePair(zhHant: "正在穿透雙端路由器 NAT 防火牆，協商最佳低延遲路徑...", en: "Traversing NAT firewalls and negotiating lowest-latency path..."),
        "直连打洞响应较慢，正在并行等待加密中继通道兜底握手（已用时 6s）...": CorePair(zhHant: "直連打洞回應較慢，正在並行等待加密中繼通道備援交握（已耗時 6s）...", en: "Direct traversal is slow, waiting for encrypted relay fallback (6s)..."),
        "跨网链路延迟较高，仍在持续重试握手中（已用时 11s）...": CorePair(zhHant: "跨網鏈路延遲較高，仍在持續重試交握中（已耗時 11s）...", en: "High WAN latency, continuing handshake retries (11s)..."),
        "仍在等待远端主机响应（16s / 22s 超时保护，请确认被控端在线）...": CorePair(zhHant: "仍在等待遠端主機回應（16s / 22s 逾時保護，請確認被控端在線）...", en: "Still waiting for remote host response (16s / 22s timeout; ensure host is online)..."),
        "未获取到有效的正式发布版本信息": CorePair(zhHant: "未取得有效的正式發布版本資訊", en: "No valid official release information found"),
        "设备代码不存在或访问密码错误": CorePair(zhHant: "裝置代碼不存在或存取密碼錯誤", en: "Invalid device code or access password"),
        "尝试次数过多，请稍后再试": CorePair(zhHant: "嘗試次數過多，請稍後再試", en: "Too many attempts, please try again later"),
        "未配置设备码寻址服务器地址 (coord_url)": CorePair(zhHant: "未設定裝置碼尋址伺服器位址 (coord_url)", en: "Signaling server address (coord_url) is not configured"),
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

    // MARK: - Localized String Table

    private struct Entry {
        let zhHans: String
        let zhHant: String
        let en: String
    }

    private static let strings: [String: Entry] = [
        // Language selector
        "lang.section_title": Entry(zhHans: "界面语言", zhHant: "介面語言", en: "Language"),
        "lang.label": Entry(zhHans: "显示语言:", zhHant: "顯示語言:", en: "Display Language:"),
        "lang.follow_system": Entry(zhHans: "跟随系统", zhHant: "跟隨系統", en: "Follow System"),

        // Brand & App Menu
        "brand.tagline": Entry(zhHans: "工作伴侣，永久免费。", zhHant: "工作夥伴，永久免費。", en: "Your work companion. Free forever."),
        "menu.open_main_panel": Entry(zhHans: "打开 OpenUU 主面板", zhHant: "開啟 OpenUU 主面板", en: "Open OpenUU Main Panel"),
        "menu.hide_app": Entry(zhHans: "隐藏 %@", zhHant: "隱藏 %@", en: "Hide %@"),
        "menu.hide_others": Entry(zhHans: "隐藏其他", zhHant: "隱藏其他", en: "Hide Others"),
        "menu.show_all": Entry(zhHans: "全部显示", zhHant: "全部顯示", en: "Show All"),
        "menu.quit_remote_app": Entry(zhHans: "退出远程 %@", zhHant: "結束遠端 %@", en: "Quit Remote %@"),
        "menu.window": Entry(zhHans: "窗口", zhHant: "視窗", en: "Window"),
        "menu.minimize": Entry(zhHans: "最小化", zhHant: "最小化", en: "Minimize"),
        "menu.zoom": Entry(zhHans: "缩放", zhHant: "縮放", en: "Zoom"),

        // Sidebar Tabs & Subtitles
        "tab.remote_home": Entry(zhHans: "远程控制", zhHant: "遠端控制", en: "Remote Control"),
        "tab.device_list": Entry(zhHans: "设备列表", zhHant: "裝置清單", en: "Devices"),
        "tab.security_permissions": Entry(zhHans: "安全与权限", zhHant: "安全與權限", en: "Security & Access"),
        "tab.network_logs": Entry(zhHans: "网络与日志", zhHant: "網路與日誌", en: "Network & Logs"),
        "tab.general_settings": Entry(zhHans: "设置", zhHant: "設定", en: "Settings"),
        "tab.remote_home.sub": Entry(
            zhHans: "局域网与异地自动直连 · 支持单应用无缝窗口与整屏远程桌面",
            zhHant: "區域網路與異地自動直連 · 支援單應用程式無縫視窗與全螢幕遠端桌面",
            en: "Auto LAN & WAN direct connect · Seamless single-app windows & full desktop"
        ),
        "tab.device_list.sub": Entry(
            zhHans: "集中维护所有受控端设备与密码，支持同时连接并操控多台远端电脑",
            zhHant: "集中管理所有受控端裝置與密碼，支援同時連線並操控多台遠端電腦",
            en: "Manage all remote devices and saved passwords · Control multiple hosts simultaneously"
        ),
        "tab.security_permissions.sub": Entry(
            zhHans: "检查屏幕录制与辅助功能等系统权限，管理已信任的免密设备列表",
            zhHant: "檢查螢幕錄製與輔助使用等系統權限，管理已信任的免密裝置清單",
            en: "Check Screen Recording & Accessibility permissions and manage trusted devices"
        ),
        "tab.network_logs.sub": Entry(
            zhHans: "配置跨网寻址与中继服务域名，查看实时分级诊断日志",
            zhHant: "設定跨網尋址與中繼服務網域，檢視即時分級診斷日誌",
            en: "Configure signaling & relay servers and inspect live diagnostic logs"
        ),
        "tab.general_settings.sub": Entry(
            zhHans: "配置界面语言、开机自启、编码帧率、键鼠协同及软件更新通道",
            zhHant: "設定介面語言、開機自啟、編碼幀率、鍵鼠協同與軟體更新通道",
            en: "Configure language, launch at login, video quality, synergy & software updates"
        ),
        "settings.trusted_empty": Entry(
            zhHans: "暂无已信任设备。当其他设备通过访问密码首次连接并信任本机后，会显示在这里。",
            zhHant: "尚無已信任裝置。當其他裝置透過存取密碼首次連線並信任本機後，會顯示在這裡。",
            en: "No trusted devices yet. Devices that connect and are trusted will appear here."
        ),

        // Sidebar Status & Header
        "sidebar.new_version_pill": Entry(zhHans: "新版本 %@ · 点击更新", zhHant: "新版本 %@ · 點擊更新", en: "New %@ · Update"),
        "sidebar.host_running": Entry(zhHans: "本机被控：已开启", zhHant: "本機被控：已開啟", en: "Host Mode: On"),
        "sidebar.host_stopped": Entry(zhHans: "本机被控：未开启", zhHant: "本機被控：未開啟", en: "Host Mode: Off"),
        "sidebar.concurrent_summary": Entry(zhHans: "并发远控：%d 台 · %d 窗", zhHant: "並行遠控：%d 台 · %d 窗", en: "Active: %d host(s) · %d win"),
        "sidebar.devices_badge_tip": Entry(zhHans: "在线 %d 台 / 共 %d 台（当前已连接 %d 台）", zhHant: "線上 %d 台 / 共 %d 台（目前已連線 %d 台）", en: "%d online / %d total (%d connected)"),
        "sidebar.disconnect_all": Entry(zhHans: "全部断开远控", zhHant: "全部中斷遠控", en: "Disconnect All"),
        "btn.add_device": Entry(zhHans: "添加受控设备", zhHant: "新增受控裝置", en: "Add Device"),
        "btn.copy_diag_logs": Entry(zhHans: "复制诊断日志", zhHant: "複製診斷日誌", en: "Copy Logs"),
        "btn.turn_on": Entry(zhHans: "开启", zhHant: "開啟", en: "Start"),
        "btn.turn_off": Entry(zhHans: "关闭", zhHant: "關閉", en: "Stop"),
        "btn.close": Entry(zhHans: "关闭", zhHant: "關閉", en: "Close"),
        "btn.cancel": Entry(zhHans: "取消", zhHant: "取消", en: "Cancel"),
        "btn.edit": Entry(zhHans: "编辑", zhHant: "編輯", en: "Edit"),
        "btn.open": Entry(zhHans: "打开", zhHant: "開啟", en: "Open"),
        "btn.connect": Entry(zhHans: "连接", zhHant: "連線", en: "Connect"),
        "btn.disconnect": Entry(zhHans: "断开", zhHant: "中斷連線", en: "Disconnect"),
        "btn.cancel_connect": Entry(zhHans: "取消连接", zhHant: "取消連線", en: "Cancel"),
        "btn.clear": Entry(zhHans: "清空", zhHant: "清除", en: "Clear"),
        "btn.copy": Entry(zhHans: "复制", zhHant: "複製", en: "Copy"),
        "btn.copied": Entry(zhHans: "已复制", zhHant: "已複製", en: "Copied"),

        // Remote Home - Local Host Card
        "host.card_title": Entry(zhHans: "允许控制本机", zhHant: "允許控制本機", en: "Allow Remote Control"),
        "host.pill_running": Entry(zhHans: "被控运行中 · 点击关闭", zhHant: "被控執行中 · 點擊關閉", en: "Host Active · Click to Stop"),
        "host.pill_start": Entry(zhHans: "点击开启被控", zhHant: "點擊開啟被控", en: "Start Host"),
        "host.device_code_label": Entry(zhHans: "本机设备代码", zhHant: "本機裝置代碼", en: "This Device Code"),
        "host.copy_code_help": Entry(zhHans: "复制本机 9 位设备代码", zhHant: "複製本機 9 位裝置代碼", en: "Copy 9-digit device code"),
        "host.pin_label": Entry(zhHans: "本机固定访问密码（点眼睛图标可自定义长密码）", zhHant: "本機固定存取密碼（點眼睛圖示可自訂長密碼）", en: "Persistent Access Password (click eye icon to customize)"),
        "host.pin_placeholder": Entry(zhHans: "自定义 6–30 位密码", zhHant: "自訂 6–30 位密碼", en: "Custom 6–30 char password"),
        "host.pin_custom_edit": Entry(zhHans: "自定义固定密码（支持 6–30 位）…", zhHant: "自訂固定密碼（支援 6–30 位）…", en: "Set Custom Password (6–30 chars)…"),
        "host.toggle_pin_help": Entry(zhHans: "显示/隐藏密码", zhHant: "顯示/隱藏密碼", en: "Show / hide password"),
        "host.pin_refresh_6": Entry(zhHans: "刷新 6 位数字验证码", zhHant: "重新產生 6 位數字驗證碼", en: "Generate 6-digit PIN"),
        "host.pin_refresh_8": Entry(zhHans: "生成 8 位高强度密码（跨网推荐）", zhHant: "產生 8 位高強度密碼（跨網推薦）", en: "Generate 8-char Strong Password (WAN)"),
        "host.pin_change_help": Entry(zhHans: "更换本机访问密码", zhHant: "更換本機存取密碼", en: "Change access password"),
        "host.copy_code_pin": Entry(zhHans: "复制代码与密码", zhHant: "複製代碼與密碼", en: "Copy Code & PIN"),
        "host.ticket_btn": Entry(zhHans: "直连串", zhHant: "直連線串", en: "Direct Link"),
        "host.ticket_help": Entry(
            zhHans: "未部署寻址服务器时，复制 openuu:// 连接串发给对方即可跨网穿透连接",
            zhHant: "未部署尋址伺服器時，複製 openuu:// 連線串傳給對方即可跨網穿透連線",
            en: "Copy an openuu:// direct link for serverless WAN traversal"
        ),
        "host.stop_help": Entry(zhHans: "停止本机被控服务", zhHant: "停止本機被控服務", en: "Stop host service"),
        "host.copy_invite": Entry(zhHans: "复制邀请", zhHant: "複製邀請", en: "Copy Invite"),
        "host.copy_invite_help": Entry(
            zhHans: "复制本机设备代码与访问密码发送给伙伴",
            zhHant: "複製本機裝置代碼與存取密碼傳送給夥伴",
            en: "Copy device code and password to share"
        ),
        "host.missing_perm_banner": Entry(
            zhHans: "%@ · 点击引导前往系统设置开启",
            zhHant: "%@ · 點擊引導前往系統設定開啟",
            en: "%@ · Click to open System Settings"
        ),
        "host.idle_hint": Entry(
            zhHans: "开启后支持异地与局域网设备连入（输错5次自动封禁防爆破）",
            zhHant: "開啟後支援異地與區域網路裝置連入（輸錯 5 次自動封鎖防暴力破解）",
            en: "Accepts LAN & WAN connections once started (auto-blocks after 5 wrong PINs)"
        ),
        "host.not_listening": Entry(zhHans: "未开启被控监听", zhHant: "未開啟被控監聽", en: "Host service not running"),

        // Remote Home - Quick Connect Card
        "client.card_title": Entry(zhHans: "远程控制伙伴设备", zhHant: "遠端控制夥伴裝置", en: "Control Remote Device"),
        "client.pick_from_book": Entry(zhHans: "从设备簿选择", zhHant: "從裝置簿選擇", en: "Saved Devices"),
        "client.target_label": Entry(zhHans: "伙伴设备代码 / 跨网连接串 / IP或域名", zhHant: "夥伴裝置代碼 / 跨網連線串 / IP 或網域", en: "Device Code / Direct Link / IP or Host"),
        "client.target_placeholder": Entry(zhHans: "例如：601 550 599 或 openuu://… 或 192.168.1.10", zhHant: "例如：601 550 599 或 openuu://… 或 192.168.1.10", en: "e.g. 601 550 599, openuu://…, or 192.168.1.10"),
        "client.pw_label": Entry(zhHans: "访问密码（已保存或已信任免填）", zhHant: "存取密碼（已儲存或已信任免填）", en: "Access Password (optional if saved/trusted)"),
        "client.pw_placeholder": Entry(zhHans: "首次连接请输入对方密码", zhHant: "首次連線請輸入對方密碼", en: "Enter remote password for first connection"),
        "client.pw_hide_help": Entry(zhHans: "隐藏访问密码", zhHant: "隱藏存取密碼", en: "Hide password"),
        "client.pw_show_help": Entry(zhHans: "点击显示访问密码", zhHant: "點擊顯示存取密碼", en: "Show password"),
        "client.port_label": Entry(zhHans: "直连端口", zhHant: "直連連接埠", en: "Direct Port"),
        "client.connecting": Entry(zhHans: "正在建立连接...", zhHant: "正在建立連線...", en: "Connecting..."),
        "client.connect_pick_apps": Entry(zhHans: "连接并挑应用", zhHant: "連線並選應用程式", en: "Connect & Pick App"),
        "client.open_desktop": Entry(zhHans: "直开远程桌面", zhHant: "直開遠端桌面", en: "Open Full Desktop"),
        "client.open_desktop_help": Entry(zhHans: "连上后立即弹出对方整台 Mac 桌面窗口", zhHant: "連線後立即彈出對方整台電腦桌面視窗", en: "Open the full remote desktop window immediately after connecting"),
        "client.auto_save_hint": Entry(
            zhHans: "连接成功后将自动收录至「设备列表」，支持多台受控机同时在线操控。",
            zhHant: "連線成功後將自動收錄至「裝置清單」，支援多台受控機同時線上操控。",
            en: "Connected hosts are automatically saved to Devices for concurrent multi-host control."
        ),

        // Remote Home - Sections & Active Session
        "home.lan_devices": Entry(zhHans: "同局域网在线设备（<2ms 极速直连）", zhHant: "同區域網路線上裝置（<2ms 極速直連）", en: "LAN Devices Online (<2ms Direct)"),
        "home.active_sessions": Entry(zhHans: "当前并行操控中的设备 (%d)", zhHant: "目前並行操控中的裝置 (%d)", en: "Active Remote Sessions (%d)"),
        "home.manage_all_windows": Entry(zhHans: "进入设备列表管理全部窗口 ➔", zhHant: "前往裝置清單管理全部視窗 ➔", en: "Manage All in Devices ➔"),
        "home.favorite_devices": Entry(zhHans: "常用受控设备（免输一键连）", zhHant: "常用受控裝置（免輸一鍵連）", en: "Frequent Devices (1-Click Connect)"),
        "home.manage_all_count": Entry(zhHans: "管理全部 (%d)", zhHant: "管理全部 (%d)", en: "Manage All (%d)"),
        "home.quick_connect": Entry(zhHans: "一键连", zhHant: "一鍵連", en: "Connect"),
        "home.desktop_short": Entry(zhHans: "桌面", zhHant: "桌面", en: "Desktop"),
        "home.connecting_to": Entry(zhHans: "正在建立连接 · %@", zhHant: "正在建立連線 · %@", en: "Connecting · %@"),
        "home.waited_sec": Entry(zhHans: "已等待 %ds", zhHant: "已等待 %ds", en: "Elapsed %ds"),
        "home.elapsed_sec": Entry(zhHans: "已用时 %ds", zhHant: "已耗時 %ds", en: "Elapsed %ds"),
        "session.open_windows_count": Entry(zhHans: "已打开 %d 个窗口", zhHant: "已開啟 %d 個視窗", en: "%d window(s) open"),
        "session.audio_muted": Entry(zhHans: "已静音", zhHant: "已靜音", en: "Muted"),
        "session.remote_audio": Entry(zhHans: "远端声音", zhHant: "遠端聲音", en: "Remote Audio"),
        "session.audio_toggle_help": Entry(zhHans: "开关本机接收远端电脑的声音", zhHant: "開關本機接收遠端電腦的聲音", en: "Toggle receiving remote host audio"),
        "session.mute_host_speakers": Entry(zhHans: "被控端静音", zhHant: "被控端靜音", en: "Mute Host"),
        "session.mute_host_help": Entry(
            zhHans: "开启后远控播放声音时被控端电脑扬声器自动静音，断开后自动恢复",
            zhHant: "開啟後遠控播放聲音時被控端電腦喇叭自動靜音，斷線後自動恢復",
            en: "Automatically mute the remote host speakers while streaming audio; restores on disconnect"
        ),
        "session.refresh_apps": Entry(zhHans: "刷新应用", zhHant: "重新整理應用程式", en: "Refresh"),
        "session.full_desktop": Entry(zhHans: "整屏桌面", zhHant: "全螢幕桌面", en: "Full Desktop"),
        "session.syncing_apps": Entry(
            zhHans: "已建立安全加密连接，正在同步远端可共享应用列表...",
            zhHant: "已建立安全加密連線，正在同步遠端可共享應用程式清單...",
            en: "Encrypted connection established. Syncing remote application list..."
        ),

        // Device List & Drawer
        "filter.all": Entry(zhHans: "全部", zhHant: "全部", en: "All"),
        "filter.starred": Entry(zhHans: "星标", zhHant: "星標", en: "Starred"),
        "filter.connected": Entry(zhHans: "已连接", zhHant: "已連線", en: "Connected"),
        "group.frequent": Entry(zhHans: "常用", zhHant: "常用", en: "Frequent"),
        "group.work": Entry(zhHans: "办公", zhHant: "辦公", en: "Work"),
        "group.home": Entry(zhHans: "家里", zhHant: "家裡", en: "Home"),
        "group.server": Entry(zhHans: "服务器", zhHant: "伺服器", en: "Server"),
        "devices.search_placeholder": Entry(zhHans: "搜索备注名 / 设备码 / IP...", zhHant: "搜尋備註名 / 裝置碼 / IP...", en: "Search alias / code / IP..."),
        "devices.refresh_status": Entry(zhHans: "刷新在线状态", zhHant: "重新整理線上狀態", en: "Refresh Status"),
        "devices.empty_title": Entry(zhHans: "尚未添加受控设备", zhHant: "尚未新增受控裝置", en: "No Devices Yet"),
        "devices.no_match_title": Entry(zhHans: "没有匹配的设备", zhHant: "沒有符合條件的裝置", en: "No Matching Devices"),
        "devices.empty_subtitle": Entry(
            zhHans: "将家里、公司或服务器的电脑添加到设备列表，保存备注名与密码后即可随时一键并发操控。",
            zhHant: "將家裡、公司或伺服器的電腦新增到裝置清單，儲存備註名與密碼後即可隨時一鍵並行操控。",
            en: "Add your home, office, or server machines with saved passwords for 1-click multi-host control."
        ),
        "devices.add_first": Entry(zhHans: "添加第一台受控设备", zhHant: "新增第一台受控裝置", en: "Add Your First Device"),
        "devices.menu_edit": Entry(zhHans: "编辑备注与保存密码", zhHant: "編輯備註與儲存密碼", en: "Edit Alias & Password"),
        "devices.menu_copy_addr": Entry(zhHans: "复制设备地址/代码", zhHant: "複製裝置位址/代碼", en: "Copy Address / Code"),
        "devices.menu_delete": Entry(zhHans: "从设备列表删除", zhHant: "從裝置清單刪除", en: "Remove Device"),
        "devices.controlling_badge": Entry(zhHans: "操控中 · %@", zhHant: "操控中 · %@", en: "Active · %@"),
        "devices.connected": Entry(zhHans: "已连接", zhHant: "已連線", en: "Connected"),
        "devices.saved_pw_tag": Entry(zhHans: "· 已记住密码", zhHant: "· 已記住密碼", en: "· Password saved"),
        "devices.pick_apps_count": Entry(zhHans: "挑应用 (%d)", zhHant: "選應用程式 (%d)", en: "Apps (%d)"),
        "devices.remote_desktop": Entry(zhHans: "远程桌面", zhHant: "遠端桌面", en: "Desktop"),
        "devices.one_click_connect": Entry(zhHans: "一键连接", zhHant: "一鍵連線", en: "Connect"),
        "drawer.resize_help": Entry(
            zhHans: "上下拖拽自由调节并行操控工作台高度（双击恢复默认高度）",
            zhHant: "上下拖曳自由調整並行操控工作台高度（雙擊恢復預設高度）",
            en: "Drag vertically to resize workbench (double-click to reset)"
        ),
        "drawer.title": Entry(zhHans: "并行操控工作台:", zhHant: "並行操控工作台:", en: "Multi-Host Dock:"),
        "drawer.drag_help": Entry(zhHans: "上下拖拽调节工作台高度", zhHant: "上下拖曳調整工作台高度", en: "Drag to resize dock height"),
        "drawer.refresh_apps": Entry(zhHans: "刷新应用列表", zhHant: "重新整理應用程式清單", en: "Refresh Apps"),
        "drawer.expand_help": Entry(zhHans: "展开并行操控工作台", zhHant: "展開並行操控工作台", en: "Expand Multi-Host Dock"),
        "drawer.collapse_help": Entry(zhHans: "收起并行操控工作台", zhHant: "收合並行操控工作台", en: "Collapse Multi-Host Dock"),
        "drawer.connecting": Entry(zhHans: "正在连接 %@：%@", zhHant: "正在連線 %@：%@", en: "Connecting to %@: %@"),
        "drawer.loading_apps": Entry(
            zhHans: "正在加载 %@ 上的可共享应用列表（请确保被控端已授权屏幕录制权限）...",
            zhHant: "正在載入 %@ 上的可共享應用程式清單（請確保被控端已授權螢幕錄製權限）...",
            en: "Loading shareable apps on %@ (ensure Screen Recording is granted on host)..."
        ),
        "drawer.window_count": Entry(zhHans: "%d 个窗口", zhHant: "%d 個視窗", en: "%d window(s)"),

        // Device Editor Sheet
        "editor.add_title": Entry(zhHans: "添加受控端设备", zhHant: "新增受控端裝置", en: "Add Remote Device"),
        "editor.edit_title": Entry(zhHans: "编辑受控端设备", zhHant: "編輯受控端裝置", en: "Edit Remote Device"),
        "editor.alias_label": Entry(zhHans: "设备备注名称", zhHant: "裝置備註名稱", en: "Device Alias"),
        "editor.alias_placeholder": Entry(zhHans: "例如：家里 Mac mini / 公司 MacBook Pro / 工作室主机", zhHant: "例如：家裡 Mac mini / 公司 MacBook Pro / 工作室主機", en: "e.g. Home Mac mini / Office MacBook Pro"),
        "editor.target_label": Entry(zhHans: "设备代码 / openuu://直连串 / IP或域名", zhHant: "裝置代碼 / openuu://直連線串 / IP 或網域", en: "Device Code / openuu:// Link / IP or Host"),
        "editor.target_placeholder": Entry(zhHans: "例如：601 550 599 或 192.168.1.20", zhHant: "例如：601 550 599 或 192.168.1.20", en: "e.g. 601 550 599 or 192.168.1.20"),
        "editor.port_label": Entry(zhHans: "端口", zhHant: "連接埠", en: "Port"),
        "editor.pw_label": Entry(zhHans: "保存访问密码（保存后一键免输连接）", zhHant: "儲存存取密碼（儲存後一鍵免輸連線）", en: "Saved Password (for 1-click connect)"),
        "editor.pw_placeholder": Entry(zhHans: "输入被控端访问密码 / PIN", zhHant: "輸入被控端存取密碼 / PIN", en: "Enter host password / PIN"),
        "editor.group_label": Entry(zhHans: "所属分组", zhHant: "所屬分組", en: "Group"),
        "editor.notes_label": Entry(zhHans: "备注说明（可选）", zhHant: "備註說明（選填）", en: "Notes (optional)"),
        "editor.notes_placeholder": Entry(zhHans: "例如：主力微信挂机 / 编译服务器", zhHant: "例如：主力工作機 / 編譯伺服器", en: "e.g. Main workstation / Build server"),
        "editor.favorite_toggle": Entry(zhHans: "星标置顶到常用列表首位", zhHant: "星標置頂至常用清單首位", en: "Pin to top of Frequent list"),
        "editor.save_btn": Entry(zhHans: "保存设备", zhHant: "儲存裝置", en: "Save Device"),

        // Anti-Fraud Sheet
        "antifraud.title": Entry(zhHans: "防诈骗安全警示", zhHant: "防詐騙安全警示", en: "Anti-Fraud Security Warning"),
        "antifraud.subtitle": Entry(
            zhHans: "开启被控后远端可查看屏幕并操作本机，请务必仔细阅读以下反诈提醒",
            zhHant: "開啟被控後遠端可檢視螢幕並操作本機，請務必仔細閱讀以下防詐提醒",
            en: "Enabling Host Mode lets remote devices view and control your Mac. Please read carefully."
        ),
        "antifraud.banner": Entry(
            zhHans: "凡是陌生人要求你下载或使用本程序开启被控的，100% 是电信网络诈骗！",
            zhHant: "凡是陌生人要求您下載或使用本程式開啟被控的，100% 是電信網路詐騙！",
            en: "If a stranger asks you to install this app or enable remote control, it is 100% a scam!"
        ),
        "antifraud.p1_title": Entry(zhHans: "公检法等公权力机关绝不会要求远控", zhHant: "警方、檢察院、法院等政府機關絕不會要求遠端控制", en: "Authorities will NEVER ask for remote access"),
        "antifraud.p1_detail": Entry(
            zhHans: "公安、检察院、法院、税务、金融监管等任何国家机关，绝不会以“配合调查”“安全账户清查”“征信修复”等名义要求你使用远程控制软件。",
            zhHant: "警方、檢察院、法院、稅務、金融監管等任何政府機關，絕不會以「配合調查」「安全帳戶清查」「信用修復」等名義要求您使用遠端控制軟體。",
            en: "Police, courts, tax offices, or regulators will never ask you to enable screen sharing or remote control for investigations, account verification, or credit fixes."
        ),
        "antifraud.p2_title": Entry(zhHans: "假冒客服指导操作均为骗局", zhHant: "假冒客服引導操作全都是騙局", en: "Fake customer support remote guidance is a scam"),
        "antifraud.p2_detail": Entry(
            zhHans: "凡是以“关闭百万保障 / 免密扣费”“机票退改签理赔”“平台客服协助退款”为由让你开启被控的，均是为了偷看验证码并转走资金。",
            zhHant: "凡是以「取消扣款 / 保險續費」「機票退改簽理賠」「平台客服協助退款」為由要求您開啟被控的，皆為竊取驗證碼並轉走資金的詐騙。",
            en: "Anyone claiming to help cancel subscriptions, process refunds, or handle flight/delivery claims by requesting remote control is trying to steal verification codes and funds."
        ),
        "antifraud.p3_title": Entry(zhHans: "谨防受骗，切勿向陌生人透露设备代码与密码", zhHant: "謹防受騙，切勿向陌生人透露裝置代碼與密碼", en: "Never share your Device Code or PIN with strangers"),
        "antifraud.p3_detail": Entry(
            zhHans: "请仅对本人名下设备或完全信任的亲友开启被控！如遇可疑要求，请立即挂断电话并放弃开启。",
            zhHant: "請僅對本人名下裝置或完全信任的親友開啟被控！若遇可疑要求，請立即掛斷電話並放棄開啟。",
            en: "Only enable remote control for your own devices or people you fully trust. Hang up immediately if anything feels suspicious."
        ),
        "antifraud.dont_show": Entry(zhHans: "下次不再弹出此提示", zhHant: "下次不再彈出此提示", en: "Don't show this warning again"),
        "antifraud.abort": Entry(zhHans: "放弃开启", zhHant: "放棄開啟", en: "Cancel"),
        "antifraud.ack_countdown": Entry(zhHans: "我知道了（%ds）", zhHant: "我知道了（%ds）", en: "I Understand (%ds)"),
        "antifraud.ack": Entry(zhHans: "我知道了", zhHant: "我知道了", en: "I Understand"),

        // Permission Guide Sheet
        "perm_sheet.title": Entry(zhHans: "开启被控需要授予系统权限", zhHant: "開啟被控需要授予系統權限", en: "System Permissions Required"),
        "perm_sheet.subtitle": Entry(
            zhHans: "请前往 macOS「系统设置 ➔ 隐私与安全性」开启以下权限，全部就绪后将自动启动被控服务。",
            zhHant: "請前往 macOS「系統設定 ➔ 隱私權與安全性」開啟以下權限，全部就緒後將自動啟動被控服務。",
            en: "Enable the permissions below in macOS System Settings ➔ Privacy & Security. Host mode will start automatically once granted."
        ),
        "perm_sheet.screen_title": Entry(zhHans: "屏幕录制权限", zhHant: "螢幕錄製權限", en: "Screen Recording"),
        "perm_sheet.screen_sub": Entry(zhHans: "用于捕获你共享的单个应用窗口或整屏桌面画面", zhHant: "用於擷取您共享的單個應用程式視窗或全螢幕桌面畫面", en: "Required to capture shared app windows or full desktop"),
        "perm_sheet.ax_title": Entry(zhHans: "辅助功能权限", zhHant: "輔助使用權限", en: "Accessibility"),
        "perm_sheet.ax_sub": Entry(zhHans: "用于接收控制端的鼠标点击、滚轮、快捷键与中文输入法", zhHant: "用於接收控制端的滑鼠點擊、滾輪、快捷鍵與文字輸入", en: "Required to receive remote clicks, scrolling, shortcuts & text input"),
        "perm_sheet.open_settings": Entry(zhHans: "去系统设置开启", zhHant: "前往系統設定", en: "Open Settings"),
        "perm_sheet.tip": Entry(
            zhHans: "提示：首次勾选「屏幕录制」后，若系统提示退出并重开，重启 OpenUU 即可立即生效。",
            zhHant: "提示：首次勾選「螢幕錄製」後，若系統提示結束並重新開啟，重啟 OpenUU 即可立即生效。",
            en: "Tip: After granting Screen Recording for the first time, relaunch OpenUU if macOS prompts you to."
        ),
        "perm_sheet.relaunch": Entry(zhHans: "重启应用生效", zhHant: "重啟應用程式生效", en: "Relaunch App"),
        "perm_sheet.open_pending": Entry(zhHans: "打开待开启项设置", zhHant: "開啟待授權項目設定", en: "Open Missing Setting"),
        "perm_sheet.start_now": Entry(zhHans: "我已开启，立即启动被控", zhHant: "我已開啟，立即啟動被控", en: "I've Enabled Them — Start Host"),
        "perm_sheet.recheck": Entry(zhHans: "重新检测权限", zhHant: "重新偵測權限", en: "Re-check Permissions"),
        "perm_sheet.granted": Entry(zhHans: "已开启", zhHant: "已開啟", en: "Enabled"),
        "perm_sheet.not_granted": Entry(zhHans: "未开启", zhHant: "未開啟", en: "Not Enabled"),
        "perm.missing_both": Entry(zhHans: "缺少屏幕录制与辅助功能权限", zhHant: "缺少螢幕錄製與輔助使用權限", en: "Missing Screen Recording & Accessibility"),
        "perm.missing_screen": Entry(zhHans: "缺少屏幕录制权限", zhHant: "缺少螢幕錄製權限", en: "Missing Screen Recording permission"),
        "perm.missing_ax": Entry(zhHans: "缺少辅助功能权限", zhHant: "缺少輔助使用權限", en: "Missing Accessibility permission"),
        "perm.feedback_both": Entry(
            zhHans: "尚未检测到「屏幕录制」与「辅助功能」权限，请点击上方按钮前往系统设置勾选 OpenUU。",
            zhHant: "尚未偵測到「螢幕錄製」與「輔助使用」權限，請點擊上方按鈕前往系統設定勾選 OpenUU。",
            en: "Screen Recording and Accessibility permissions are not detected yet. Open System Settings above and enable OpenUU."
        ),
        "perm.feedback_screen": Entry(
            zhHans: "尚未检测到「屏幕录制」权限。若你已在系统设置中勾选 OpenUU，点击下方「重启应用生效」即可完成开启。",
            zhHant: "尚未偵測到「螢幕錄製」權限。若您已在系統設定中勾選 OpenUU，點擊下方「重啟應用程式生效」即可完成開啟。",
            en: "Screen Recording is not detected yet. If you already enabled OpenUU in System Settings, click Relaunch App below."
        ),
        "perm.feedback_ax": Entry(
            zhHans: "尚未检测到「辅助功能」权限，请在「系统设置 ➔ 隐私与安全性 ➔ 辅助功能」中打开 OpenUU 开关。",
            zhHant: "尚未偵測到「輔助使用」權限，請在「系統設定 ➔ 隱私權與安全性 ➔ 輔助使用」中開啟 OpenUU 開關。",
            en: "Accessibility is not detected yet. Enable OpenUU in System Settings ➔ Privacy & Security ➔ Accessibility."
        ),

        // Settings & Quality Tab
        "settings.video_group": Entry(zhHans: "画面流畅度与被控窗口隔离", zhHant: "畫面流暢度與被控視窗隔離", en: "Frame Rate & Host Window Isolation"),
        "settings.default_quality": Entry(zhHans: "默认画质档位:", zhHant: "預設畫質檔位:", en: "Default Quality:"),
        "quality.auto": Entry(zhHans: "自动", zhHant: "自動", en: "Auto"),
        "quality.high": Entry(zhHans: "原画", zhHant: "原畫", en: "Original"),
        "quality.locked": Entry(zhHans: "锁原画", zhHant: "鎖原畫", en: "Locked Original"),
        "quality.balanced": Entry(zhHans: "均衡", zhHant: "均衡", en: "Balanced"),
        "quality.smooth": Entry(zhHans: "流畅", zhHant: "流暢", en: "Smooth"),
        "quality.low": Entry(zhHans: "极速", zhHant: "極速", en: "Fast"),
        "quality.auto.detail": Entry(zhHans: "智能降画质提速（随网络延迟自动调节）", zhHant: "智慧降畫質提速（隨網路延遲自動調節）", en: "Adaptive quality based on network latency"),
        "quality.high.detail": Entry(zhHans: "高清锐利（最高 2560P · 60帧）", zhHant: "高清銳利（最高 2560P · 60fps）", en: "Crisp HD (up to 2560P · 60 FPS)"),
        "quality.locked.detail": Entry(zhHans: "固定原画分辨率（长边最高 2560 像素），弱网时优先降帧", zhHant: "固定原畫解析度（長邊最高 2560 像素），網路不穩時優先降低影格率", en: "Keeps resolution fixed up to 2560 px on the long edge. Slower connections reduce the frame rate."),
        "quality.balanced.detail": Entry(zhHans: "清晰均衡（1080P · 45帧）", zhHant: "清晰均衡（1080P · 45fps）", en: "Balanced clarity (1080P · 45 FPS)"),
        "quality.smooth.detail": Entry(zhHans: "降画质省流（720P · 30帧）", zhHant: "降畫質省流（720P · 30fps）", en: "Data saver (720P · 30 FPS)"),
        "quality.low.detail": Entry(zhHans: "弱网超低码率（540P · 24帧）", zhHant: "弱網超低位元率（540P · 24fps）", en: "Ultra-low bitrate (540P · 24 FPS)"),
        "settings.max_fps": Entry(zhHans: "最高帧率档位:", zhHant: "最高幀率檔位:", en: "Max Frame Rate:"),
        "settings.fps_30": Entry(zhHans: "30 FPS (省流最稳)", zhHant: "30 FPS (省流最穩)", en: "30 FPS (Stable)"),
        "settings.fps_45": Entry(zhHans: "45 FPS (均衡推荐)", zhHant: "45 FPS (均衡推薦)", en: "45 FPS (Balanced)"),
        "settings.fps_60": Entry(zhHans: "60 FPS (局域网丝滑)", zhHant: "60 FPS (區域網路絲滑)", en: "60 FPS (Smooth)"),
        "settings.capture_scheme": Entry(zhHans: "被控窗口方案:", zhHant: "被控視窗方案:", en: "Capture Mode:"),
        "settings.scheme_main": Entry(zhHans: "方案A：主屏模式（OBS防裁剪 + 出屏自动拉入）", zhHant: "方案A：主螢幕模式（防裁切 + 出螢幕自動拉回）", en: "Mode A: Main Display (Anti-clip + Auto-reclaim)"),
        "settings.scheme_virtual": Entry(zhHans: "方案C：虚拟副屏隔离（后台无感不打扰主屏）", zhHant: "方案C：虛擬副螢幕隔離（背景無感不干擾主螢幕）", en: "Mode C: Virtual Display Isolation (Background)"),
        "settings.return_main_display": Entry(zhHans: "一键移回主屏", zhHant: "一鍵移回主螢幕", en: "Move Windows Back"),
        "settings.dyn_res": Entry(
            zhHans: "动态分辨率加速（高速滚动/播放视频时智能降采样，静止恢复 Retina 锐利文字）",
            zhHant: "動態解析度加速（高速捲動/播放影片時智慧降取樣，靜止恢復 Retina 銳利文字）",
            en: "Dynamic resolution boost (downscales during fast scrolling/video, restores sharp Retina text at rest)"
        ),
        "settings.debug_hud": Entry(
            zhHans: "显示画面调试浮窗（远程窗口左下角展示 H.264/HEVC、实时码率与解码耗时）",
            zhHant: "顯示畫面除錯浮窗（遠端視窗左下角顯示 H.264/HEVC、即時位元率與解碼耗時）",
            en: "Show performance debug HUD (codec, bitrate, FPS & decode latency in bottom-left corner)"
        ),
        "settings.synergy_group": Entry(zhHans: "多机键鼠、远端音频与剪贴板无缝协同", zhHant: "多機鍵鼠、遠端音訊與剪貼簿無縫協同", en: "Input, Remote Audio & Clipboard Synergy"),
        "settings.remote_audio": Entry(
            zhHans: "远端音频实时传输（将当前远控应用或整屏桌面声音实时传至控制端）",
            zhHant: "遠端音訊即時傳輸（將目前遠控應用程式或全螢幕桌面聲音即時傳至控制端）",
            en: "Stream remote audio in real time (per-app or full desktop audio to controller)"
        ),
        "settings.mute_host": Entry(
            zhHans: "远控传声时被控端电脑自动静音（单窗口模式仅静音对应应用，断开后自动恢复外放）",
            zhHant: "遠控傳聲時被控端電腦自動靜音（單視窗模式僅靜音對應應用程式，斷線後自動恢復外放）",
            en: "Auto-mute host while streaming audio (mutes only the shared app in single-window mode; restores on disconnect)"
        ),
        "settings.clipboard_sync": Entry(
            zhHans: "跨多机双向剪贴板同步（复制文字 / 图片 / 文件自动同步至所有已连设备）",
            zhHant: "跨多機雙向剪貼簿同步（複製文字 / 圖片 / 檔案自動同步至所有已連線裝置）",
            en: "Two-way clipboard sync across hosts (text, images & files)"
        ),
        "settings.notif_sync": Entry(
            zhHans: "远端消息通知横幅与本地 Dock 图标未读红点同步",
            zhHant: "遠端訊息通知橫幅與本機 Dock 圖示未讀紅點同步",
            en: "Sync remote notification banners and local Dock unread badges"
        ),
        "settings.silent_click": Entry(zhHans: "静默点击模式（后台注入不抢物理鼠标）", zhHant: "靜默點擊模式（背景注入不搶實體滑鼠）", en: "Silent click (non-intrusive)"),
        "settings.hover_cursor": Entry(zhHans: "同步远端光标形状", zhHant: "同步遠端游標形狀", en: "Sync remote cursor"),
        "settings.prevent_sleep": Entry(zhHans: "共享期间阻止被控端息屏", zhHant: "共享期間防止被控端休眠", en: "Prevent display sleep"),
        "ts.liveOnly": Entry(zhHans: "仅用 Tailscale 时，请先连接目标设备再运行实时诊断。", zhHant: "僅用 Tailscale 時，請先連線到目標裝置再執行即時診斷。", en: "In Tailscale-only mode, connect to the device first to run live diagnostics."),
        "ts.source": Entry(zhHans: "网络接入方式", zhHant: "網路接入方式", en: "Network provider"),
        "ts.off": Entry(zhHans: "关闭", zhHant: "關閉", en: "Off"),
        "ts.system": Entry(zhHans: "系统客户端", zhHant: "系統用戶端", en: "System client"),
        "ts.plugin": Entry(zhHans: "独立插件", zhHant: "獨立外掛", en: "Plugin"),
        "ts.intro": Entry(zhHans: "可复用已登录的 Tailscale 客户端。关闭时保留默认连接方式。", zhHant: "可使用已登入的 Tailscale 用戶端。關閉時保留預設連線方式。", en: "Use an existing Tailscale client. Leave off to keep the default connection paths."),
        "ts.found": Entry(zhHans: "检测到系统 Tailscale。选择系统客户端即可读取本机可见设备。", zhHant: "偵測到系統 Tailscale。選擇系統用戶端即可讀取本機可見裝置。", en: "Tailscale detected. Select System client to list visible devices."),
        "ts.only": Entry(zhHans: "新建远控连接仅用 Tailscale", zhHant: "新建遠端連線僅用 Tailscale", en: "Use only Tailscale for new remote sessions"),
        "ts.strictHint": Entry(zhHans: "直接输入 9 位设备码，首次连接需输入 OpenUU 访问密码。必要时通过寻址服务查号，远控和音视频只走 Tailscale。", zhHant: "直接輸入 9 位裝置碼，首次連線需輸入 OpenUU 存取密碼。必要時透過尋址服務查號，遠端控制和影音只走 Tailscale。", en: "Enter the 9-digit code and, on first use, the OpenUU password. OpenUU may look up the code online. Control, video and audio use only Tailscale."),
        "ts.matching": Entry(zhHans: "正在通过设备码匹配 Tailscale 节点…", zhHant: "正在透過裝置碼比對 Tailscale 節點…", en: "Matching the device code to a Tailscale node…"),
        "ts.noPeers": Entry(zhHans: "看不到其他 Tailscale 设备。请确认两端已登录同一网络，且彼此可见。", zhHant: "看不到其他 Tailscale 裝置。請確認兩端已登入同一網路，且彼此可見。", en: "No visible Tailscale peers. Check that both devices are signed in and can see each other on the same tailnet."),
        "ts.notVisible": Entry(zhHans: "没有匹配的 Tailscale 节点。请确认被控端已接入同一网络，或输入它的 Tailscale IP。", zhHant: "沒有相符的 Tailscale 節點。請確認被控端已連上同一網路，或輸入它的 Tailscale IP。", en: "No matching Tailscale node. Check the host’s tailnet or enter its Tailscale IP."),
        "ts.ambiguous": Entry(zhHans: "有多个可能的 Tailscale 节点。请核对被控端的 Tailscale IP 后连接。", zhHant: "有多個可能的 Tailscale 節點。請核對被控端的 Tailscale IP 後連線。", en: "Multiple Tailscale matches. Check the host’s Tailscale IP and connect with that address."),
        "ts.mismatch": Entry(zhHans: "设备身份不一致，已停止连接。请在被控端核对设备码和登录的 Tailscale 节点。", zhHant: "裝置身分不一致，已停止連線。請在被控端核對裝置碼和登入的 Tailscale 節點。", en: "Device identity mismatch. Connection stopped. Check the host’s code and Tailscale node."),
        "ts.lookupFailed": Entry(zhHans: "暂时无法通过寻址服务查号。请检查网络或直接输入 Tailscale IP。", zhHant: "暫時無法透過尋址服務查號。請檢查網路或直接輸入 Tailscale IP。", en: "Device lookup failed. Check your connection or enter the Tailscale IP directly."),
        "ts.autoHint": Entry(zhHans: "已关联设备会同时尝试 Tailscale 和常规路径。首次选择私网设备后仍需 OpenUU 访问密码。", zhHant: "已關聯裝置會同時嘗試 Tailscale 和一般路徑。首次選擇私網裝置後仍需 OpenUU 存取密碼。", en: "Linked devices can use Tailscale alongside normal routes. First connections still require the OpenUU password."),
        "ts.ready": Entry(zhHans: "已连接", zhHant: "已連線", en: "Connected"),
        "ts.starting": Entry(zhHans: "启动中", zhHant: "啟動中", en: "Starting"),
        "ts.needsLogin": Entry(zhHans: "等待登录", zhHant: "等待登入", en: "Sign-in required"),
        "ts.approval": Entry(zhHans: "等待管理员批准", zhHant: "等待管理員核准", en: "Awaiting approval"),
        "ts.unavailable": Entry(zhHans: "当前不可用", zhHant: "目前無法使用", en: "Unavailable"),
        "ts.refresh": Entry(zhHans: "刷新", zhHant: "重新整理", en: "Refresh"),
        "ts.retry": Entry(zhHans: "重试", zhHant: "重試", en: "Retry"),
        "ts.open": Entry(zhHans: "获取官方客户端", zhHant: "取得官方用戶端", en: "Get Tailscale"),
        "ts.login": Entry(zhHans: "登录 Tailscale", zhHant: "登入 Tailscale", en: "Sign in to Tailscale"),
        "ts.loginPreparing": Entry(zhHans: "正在获取授权链接。现在可以点登录，链接就绪后会打开浏览器。", zhHant: "正在取得授權連結。現在可以按登入，連結就緒後會開啟瀏覽器。", en: "Getting a sign-in link. You can sign in now and the browser will open when the link is ready."),
        "ts.loginOpening": Entry(zhHans: "正在等待授权链接，收到后将打开浏览器。", zhHant: "正在等候授權連結，收到後將開啟瀏覽器。", en: "Waiting for the sign-in link to open in your browser."),
        "ts.loginTimeout": Entry(zhHans: "尚未收到 Tailscale 授权链接。请检查网络，点「重试」重新启动插件。", zhHant: "尚未收到 Tailscale 授權連結。請檢查網路，按「重試」重新啟動外掛。", en: "No sign-in link received. Check your connection and retry to restart the plugin."),
        "ts.loginRejected": Entry(zhHans: "无法验证 Tailscale 授权链接，已阻止打开。请重试。", zhHant: "無法驗證 Tailscale 授權連結，已阻止開啟。請重試。", en: "The sign-in link failed validation and was blocked. Please retry."),
        "ts.browserFailed": Entry(zhHans: "未能打开登录页面，请检查默认浏览器后重试。", zhHant: "無法開啟登入頁面，請檢查預設瀏覽器後重試。", en: "Could not open the sign-in page. Check your default browser and try again."),
        "ts.logout": Entry(zhHans: "退出插件账号", zhHant: "登出外掛帳號", en: "Sign out of plugin"),
        "ts.devices": Entry(zhHans: "私网设备 · 目标需开启 OpenUU 被控服务", zhHant: "私網裝置 · 目標需開啟 OpenUU 被控服務", en: "Tailnet devices · Enable OpenUU hosting on the target"),
        "ts.direct": Entry(zhHans: "直连", zhHant: "直連", en: "Direct"),
        "ts.relay": Entry(zhHans: "中继或确认中", zhHant: "中繼或確認中", en: "Relay or pending"),
        "ts.online": Entry(zhHans: "在线", zhHant: "線上", en: "Online"),
        "ts.offline": Entry(zhHans: "离线", zhHant: "離線", en: "Offline"),
        "ts.use": Entry(zhHans: "选择", zhHant: "選擇", en: "Select"),
        "ts.installed": Entry(zhHans: "插件已安装，启用后作为独立设备加入官方网络。", zhHant: "外掛已安裝，啟用後作為獨立裝置加入官方網路。", en: "Plugin installed. Enabling it adds a separate device to your tailnet after sign-in."),
        "ts.optional": Entry(zhHans: "可选插件 · 无需安装系统客户端", zhHant: "可選外掛 · 無需安裝系統用戶端", en: "Optional plugin · No system client required"),
        "ts.download": Entry(zhHans: "下载并安装", zhHant: "下載並安裝", en: "Download and install"),
        "ts.import": Entry(zhHans: "从文件安装", zhHant: "從檔案安裝", en: "Install from file"),
        "ts.remove": Entry(zhHans: "卸载插件", zhHant: "移除外掛", en: "Uninstall plugin"),
        "ts.removeHint": Entry(zhHans: "卸载将断开插件连接并保留本地登录状态。如需撤销授权，请先退出插件账号。", zhHant: "移除將中斷外掛連線並保留本機登入狀態。如需撤銷授權，請先登出外掛帳號。", en: "Uninstalling stops the plugin and keeps its local sign-in state. Sign out first to revoke access."),
        "ts.verify": Entry(zhHans: "无法安装或启动插件，请选择与当前应用版本匹配的原始文件。", zhHant: "無法安裝或啟動外掛，請選擇與目前應用程式版本相符的原始檔案。", en: "Could not install or start the plugin. Choose the original file for this build."),
        "ts.logoutFailed": Entry(zhHans: "退出未确认，请检查 Tailscale 管理页面。", zhHant: "登出未確認，請檢查 Tailscale 管理頁面。", en: "Sign-out unconfirmed. Check the Tailscale admin console."),
        "ts.removeFailed": Entry(zhHans: "无法移除插件文件。", zhHant: "無法移除外掛檔案。", en: "Could not remove the plugin file."),
        "settings.startup_group": Entry(zhHans: "开机启动与自动被控", zhHant: "開機啟動與自動被控", en: "Startup & Auto-Host"),
        "settings.launch_at_login": Entry(zhHans: "开机自动启动 OpenUU（登录 macOS 后自动启动）", zhHant: "開機自動啟動 OpenUU（登入 macOS 後自動啟動）", en: "Launch OpenUU automatically at login"),
        "settings.launch_at_login_approval_hint": Entry(zhHans: "需要在「系统设置 → 通用 → 登录项」中允许 OpenUU 后开机自启才会生效", zhHant: "需要在「系統設定 → 一般 → 登入項目」中允許 OpenUU 後開機自啟才會生效", en: "Approval required in System Settings → General → Login Items for launch at login to take effect."),
        "settings.open_login_items_btn": Entry(zhHans: "打开登录项设置", zhHant: "開啟登入項目設定", en: "Open Login Items"),
        "settings.auto_start_host": Entry(zhHans: "启动后自动开启被控远程（允许其他设备直接连接本机）", zhHant: "啟動後自動開啟被控遠端（允許其他裝置直接連線本機）", en: "Automatically start Host Mode on launch (ready for remote connections)"),
        "settings.show_menubar_icon": Entry(zhHans: "在顶部菜单栏显示 OpenUU 快捷图标", zhHant: "在頂部選單列顯示 OpenUU 快捷圖示", en: "Show OpenUU icon in the top menu bar"),
        "settings.hide_dock_in_bg": Entry(zhHans: "后台运行时隐藏程序坞（Dock）图标（关闭窗口后驻留菜单栏，配合开机自启静默运行）", zhHant: "背景執行時隱藏 Dock 圖示（關閉視窗後常駐選單列，配合開機自啟靜默執行）", en: "Hide Dock icon when running in the background (live in menu bar when windows close; silent on login)"),
        "settings.menubar_dock_hint": Entry(zhHans: "菜单栏图标与程序坞图标不会同时隐藏：开启「隐藏程序坞图标」会自动开启菜单栏图标；关闭菜单栏图标会自动恢复程序坞图标。", zhHant: "選單列圖示與 Dock 圖示不會同時隱藏：開啟「隱藏 Dock 圖示」會自動開啟選單列圖示；關閉選單列圖示會自動恢復 Dock 圖示。", en: "Menu bar and Dock icons are never hidden at the same time: hiding the Dock icon automatically enables the menu bar icon, and hiding the menu bar icon restores the Dock icon."),
        "menubar.tooltip_stopped": Entry(zhHans: "OpenUU — 被控服务未开启", zhHant: "OpenUU — 被控服務未開啟", en: "OpenUU — Host Off"),
        "menubar.tooltip_waiting": Entry(zhHans: "OpenUU — 被控待机等待连接", zhHant: "OpenUU — 被控待機等待連線", en: "OpenUU — Host Waiting for Connection"),
        "menubar.tooltip_connected": Entry(zhHans: "OpenUU — 远控连接进行中", zhHant: "OpenUU — 遠端連線進行中", en: "OpenUU — Remote Session Connected"),
        "menubar.status_stopped": Entry(zhHans: "被控服务：未开启", zhHant: "被控服務：未開啟", en: "Host: Off"),
        "menubar.status_waiting": Entry(zhHans: "被控服务：待机等待连接", zhHant: "被控服務：待機等待連線", en: "Host: Waiting for connection"),
        "menubar.status_connected": Entry(zhHans: "被控服务：远控连接中", zhHant: "被控服務：遠端連線中", en: "Host: Connected"),
        "menubar.copy_device_code": Entry(zhHans: "本机设备码：%@（点击复制）", zhHant: "本機裝置碼：%@（點擊複製）", en: "Device Code: %@ (Click to Copy)"),
        "menubar.start_host": Entry(zhHans: "开启被控服务", zhHant: "開啟被控服務", en: "Start Host Service"),
        "menubar.stop_host": Entry(zhHans: "停止被控服务", zhHant: "停止被控服務", en: "Stop Host Service"),
        "menubar.open_settings": Entry(zhHans: "设置…", zhHant: "設定…", en: "Settings…"),
        "menubar.quit": Entry(zhHans: "退出 OpenUU", zhHant: "結束 OpenUU", en: "Quit OpenUU"),
        "log.launch_at_login_on": Entry(zhHans: "[启动] 已开启开机自动启动", zhHant: "[啟動] 已開啟開機自動啟動", en: "[Startup] Launch at login enabled"),
        "log.launch_at_login_off": Entry(zhHans: "[启动] 已关闭开机自动启动", zhHant: "[啟動] 已關閉開機自動啟動", en: "[Startup] Launch at login disabled"),
        "log.launch_at_login_approval": Entry(zhHans: "[启动] 已提交开机自启，请在「系统设置 → 登录项」中批准", zhHant: "[啟動] 已提交開機自啟，請在「系統設定 → 登入項目」中核准", en: "[Startup] Launch at login registered — approve in System Settings → Login Items"),
        "log.launch_at_login_failed": Entry(zhHans: "[启动] 设置开机自启失败: %@", zhHant: "[啟動] 設定開機自啟失敗: %@", en: "[Startup] Failed to update launch at login: %@"),
        "log.host_auto_started_on_launch": Entry(zhHans: "[被控端] 启动后已自动开启被控远程监听", zhHant: "[被控端] 啟動後已自動開啟被控遠端監聽", en: "[Host] Automatically started Host Mode on launch"),
        "log.host_autostart_need_perm": Entry(zhHans: "[被控端] 已开启启动自动被控，但缺少屏幕录制/辅助功能权限，请先授权", zhHant: "[被控端] 已開啟啟動自動被控，但缺少螢幕錄製/輔助使用權限，請先授權", en: "[Host] Auto-start Host skipped: Screen Recording or Accessibility permission missing"),
        "settings.perms_group": Entry(zhHans: "本机作为被控端所需系统权限", zhHant: "本機作為被控端所需系統權限", en: "Host System Permissions"),
        "settings.recheck_btn": Entry(zhHans: "重新检测", zhHant: "重新偵測", en: "Re-check"),
        "settings.perm_screen": Entry(zhHans: "屏幕录制权限（被控端捕获窗口画面必需）", zhHant: "螢幕錄製權限（被控端擷取視窗畫面必需）", en: "Screen Recording (required to capture windows)"),
        "settings.perm_direct": Entry(zhHans: "直接窗口访问（免系统弹窗自动枚举被控应用）", zhHant: "直接視窗存取（免系統彈窗自動列舉被控應用程式）", en: "Direct Window Access (enumerate apps without prompts)"),
        "settings.perm_ax": Entry(zhHans: "辅助功能权限（被控端接收远程键鼠点击与中文输入法直通必需）", zhHant: "輔助使用權限（被控端接收遠端鍵鼠點擊與輸入法直通必需）", en: "Accessibility (required for remote mouse, keyboard & IME)"),
        "settings.perm_status_row": Entry(zhHans: "%@：%@", zhHant: "%@：%@", en: "%@: %@"),
        "settings.perm_authorized": Entry(zhHans: "已授权", zhHant: "已授權", en: "Granted"),
        "settings.perm_unauthorized": Entry(zhHans: "未授权", zhHant: "未授權", en: "Not Granted"),
        "settings.grant_btn": Entry(zhHans: "去授权", zhHant: "前往授權", en: "Grant"),
        "settings.trusted_group": Entry(zhHans: "已信任免密证书设备白名单 (%d)", zhHant: "已信任免密憑證裝置白名單 (%d)", en: "Trusted Passwordless Devices (%d)"),
        "settings.revoke_trust": Entry(zhHans: "撤销免密授权", zhHant: "撤銷免密授權", en: "Revoke Trust"),
        "settings.update_group": Entry(zhHans: "版本维护与自动更新", zhHant: "版本維護與自動更新", en: "Software Updates"),
        "settings.current_version": Entry(zhHans: "当前客户端版本：%@", zhHant: "目前用戶端版本：%@", en: "Current Version: %@"),
        "settings.view_update_btn": Entry(zhHans: "查看更新内容 / 一键更新", zhHant: "檢視更新內容 / 一鍵更新", en: "View Update / Install"),
        "settings.view_notes_btn": Entry(zhHans: "查看版本说明", zhHant: "檢視版本說明", en: "Release Notes"),
        "settings.checking_btn": Entry(zhHans: "正在检查...", zhHant: "正在檢查...", en: "Checking..."),
        "settings.check_now_btn": Entry(zhHans: "立即检查更新", zhHant: "立即檢查更新", en: "Check for Updates"),
        "settings.auto_check_policy": Entry(zhHans: "自动检查策略:", zhHant: "自動檢查策略:", en: "Check Policy:"),

        // Network & Logs Tab
        "net.config_group": Entry(
            zhHans: "跨网连接与服务域名配置（局域网 mDNS ➔ 原生公网 IPv6 ➔ STUN 打洞 ➔ 专属中继）",
            zhHant: "跨網連線與服務網域設定（區域網路 mDNS ➔ 原生公網 IPv6 ➔ STUN 打洞 ➔ 專屬中繼）",
            en: "WAN & Server Configuration (LAN mDNS ➔ IPv6 ➔ STUN P2P ➔ Custom Relay)"
        ),
        "net.coord_label": Entry(zhHans: "设备码寻址 (Coord):", zhHant: "裝置碼尋址 (Coord):", en: "Signaling (Coord):"),
        "net.relay_label": Entry(zhHans: "打洞与中继 (Relay):", zhHant: "打洞與中繼 (Relay):", en: "Traversal & Relay:"),
        "net.token_label": Entry(zhHans: "中继鉴权 Token:", zhHant: "中繼驗證 Token:", en: "Relay Auth Token:"),
        "net.token_placeholder": Entry(zhHans: "中继服务 Bearer Token（无鉴权可留空）", zhHant: "中繼服務 Bearer Token（無驗證可留空）", en: "Relay Bearer Token (leave empty if open)"),
        "net.insecure_tls": Entry(zhHans: "允许自签 TLS 证书", zhHant: "允許自簽 TLS 憑證", en: "Allow self-signed TLS"),
        "net.direct_interface": Entry(
            zhHans: "允许 P2P 通过物理网卡直连",
            zhHant: "允許 P2P 透過實體網卡直連",
            en: "Allow direct P2P over physical adapters"
        ),
        "net.direct_interface_hint": Entry(
            zhHans: "默认跟随系统路由。开启后可能绕过本机代理或 VPN，向 STUN 服务器和对端公开真实公网 IP。探测失败会自动回退。保存后请重启 OpenUU。",
            zhHant: "預設跟隨系統路由。開啟後可能略過本機代理或 VPN，向 STUN 伺服器和對端公開真實公網 IP。探測失敗會自動回復。儲存後請重新啟動 OpenUU。",
            en: "Uses system routing by default. Enabling this may bypass a local proxy or VPN and reveal your public IP to STUN servers and peers. Failed probes fall back automatically. Save and restart OpenUU."
        ),
        "net.use_public_btn": Entry(zhHans: "使用公共服务域名", zhHant: "使用公共服務網域", en: "Use Public Servers"),
        "net.save_btn": Entry(zhHans: "保存网络配置", zhHant: "儲存網路設定", en: "Save Network Config"),
        "net.selfhost_desc": Entry(
            zhHans: "想独享满速带宽？点击下方提示词区域即可自动复制并打开 GitHub 仓库，把提示词直接发给你的 AI 助手（Claude Code / Cursor / Antigravity 等）即可自动部署专属服务器：",
            zhHant: "想獨享滿速頻寬？點擊下方提示詞區域即可自動複製並開啟 GitHub 倉庫，將提示詞直接傳給您的 AI 助手（Claude Code / Cursor / Antigravity 等）即可自動部署專屬伺服器：",
            en: "Want dedicated full-speed bandwidth? Click below to copy the AI deployment prompt and open our GitHub repo, then paste it into your AI coding assistant (Claude Code / Cursor / Antigravity):"
        ),
        "net.selfhost_help": Entry(zhHans: "点击复制 AI 部署提示词并打开 GitHub 仓库 (%@)", zhHant: "點擊複製 AI 部署提示詞並開啟 GitHub 倉庫 (%@)", en: "Copy AI deploy prompt and open GitHub (%@)"),
        "net.selfhost_title": Entry(zhHans: "自建专属机房 · AI 自动部署提示词", zhHant: "自建專屬節點 · AI 自動部署提示詞", en: "Self-Host Server · AI Auto-Deploy Prompt"),
        "net.selfhost_copied": Entry(zhHans: "✓ 已复制提示词", zhHant: "✓ 已複製提示詞", en: "✓ Prompt Copied"),
        "net.copy_prompt_only": Entry(zhHans: "仅复制提示词", zhHant: "僅複製提示詞", en: "Copy Prompt"),
        "net.copy_prompt_github": Entry(zhHans: "复制提示词并打开 GitHub", zhHant: "複製提示詞並開啟 GitHub", en: "Copy & Open GitHub"),
        "net.logs_title": Entry(zhHans: "实时分级诊断日志", zhHant: "即時分級診斷日誌", en: "Live Diagnostic Logs"),
        "net.log_level_label": Entry(zhHans: "级别", zhHant: "層級", en: "Level"),
        "net.copy_report": Entry(zhHans: "复制诊断报告", zhHant: "複製診斷報告", en: "Copy Report"),
        "net.open_log_dir": Entry(zhHans: "打开日志目录", zhHant: "開啟日誌目錄", en: "Reveal Log Folder"),
        "net.selfhost_prompt": Entry(
            zhHans: """
            请帮我部署一套私有的 OpenUU 跨网寻址（Coord）与打洞中继（Relay）服务器。
            开源仓库地址：https://github.com/onekb/OpenUU （请先拉取或阅读仓库下的 deploy/ 目录与 README.md）。

            部署要求：
            1. 云服务器方案请参考 `deploy/docker-compose.yml`、`deploy/Dockerfile.coord` 与 `deploy/Caddyfile`；零暴露公网 IP 方案请参考 `deploy/cloudflare-worker` 与 `deploy/cloudflare-relay-worker`（Cloudflare Workers + D1 + Tunnel）。
            2. 先向我确认服务器 SSH 信息与解析好的 Coord / Relay 二级域名（或是否采用纯 IP 自签证书 / Cloudflare 方案）。
            3. 自动完成容器构建启动、HTTPS 证书签发、端口放行（TCP 80/443，UDP 443/3478/7842）及中继鉴权 Bearer Token 配置，并验证 `/health` 接口返回正常。
            4. 部署完成后，直接输出需要填入 OpenUU「网络与日志」页面的三项配置：设备码寻址 (Coord URL)、打洞与中继 (Relay URL)、中继鉴权 Token。
            """,
            zhHant: """
            請幫我部署一套私有的 OpenUU 跨網尋址（Coord）與打洞中繼（Relay）伺服器。
            開源倉庫位址：https://github.com/onekb/OpenUU （請先拉取或閱讀倉庫下的 deploy/ 目錄與 README.md）。

            部署要求：
            1. 雲端伺服器方案請參考 `deploy/docker-compose.yml`、`deploy/Dockerfile.coord` 與 `deploy/Caddyfile`；零暴露公網 IP 方案請參考 `deploy/cloudflare-worker` 與 `deploy/cloudflare-relay-worker`（Cloudflare Workers + D1 + Tunnel）。
            2. 先向我確認伺服器 SSH 資訊與解析好的 Coord / Relay 二級網域（或是否採用純 IP 自簽憑證 / Cloudflare 方案）。
            3. 自動完成容器建置啟動、HTTPS 憑證簽發、連接埠放行（TCP 80/443，UDP 443/3478/7842）及中繼驗證 Bearer Token 設定，並驗證 `/health` 介面回傳正常。
            4. 部署完成後，直接輸出需要填入 OpenUU「網路與日誌」頁面的三項設定：裝置碼尋址 (Coord URL)、打洞與中繼 (Relay URL)、中繼驗證 Token。
            """,
            en: """
            Please help me deploy a private OpenUU Signaling (Coord) and Traversal/Relay server.
            Repository: https://github.com/onekb/OpenUU (please clone or inspect `deploy/` and `README.md` first).

            Requirements:
            1. For a VPS/cloud server, refer to `deploy/docker-compose.yml`, `deploy/Dockerfile.coord`, and `deploy/Caddyfile`. For a zero-exposed-IP setup, refer to `deploy/cloudflare-worker` and `deploy/cloudflare-relay-worker` (Cloudflare Workers + D1 + Tunnel).
            2. Confirm my server SSH details and Coord/Relay subdomains first (or whether to use an IP with self-signed TLS / Cloudflare).
            3. Build and start the containers, provision HTTPS certificates, open required firewall ports (TCP 80/443, UDP 443/3478/7842), configure the relay Bearer Token, and verify `/health` responds normally.
            4. Once deployed, print the 3 fields to paste into OpenUU's Network & Logs page: Signaling (Coord URL), Traversal & Relay (Relay URL), and Relay Auth Token.
            """
        ),

        // Log Levels & Network Tiers & Online States
        "log.level.debug": Entry(zhHans: "全部 (DEBUG+)", zhHant: "全部 (DEBUG+)", en: "All (DEBUG+)"),
        "log.level.info": Entry(zhHans: "常规 (INFO+)", zhHant: "一般 (INFO+)", en: "Info (INFO+)"),
        "log.level.warn": Entry(zhHans: "警告 (WARN+)", zhHant: "警告 (WARN+)", en: "Warn (WARN+)"),
        "log.level.error": Entry(zhHans: "仅错误 (ERROR)", zhHant: "僅錯誤 (ERROR)", en: "Errors (ERROR)"),
        "tier.lan": Entry(zhHans: "局域网直连", zhHant: "區域網路直連", en: "LAN Direct"),
        "tier.wan_direct": Entry(zhHans: "P2P 直连", zhHant: "P2P 直連", en: "P2P Direct"),
        "tier.direct_fmt": Entry(zhHans: "%@ 直连", zhHant: "%@ 直連", en: "%@ Direct"),
        "tier.relay_fmt": Entry(zhHans: "%@ 中继", zhHant: "%@ 中繼", en: "%@ Relay"),
        "tier.ts_pending": Entry(zhHans: "Tailscale 确认中", zhHant: "Tailscale 確認中", en: "Tailscale · Checking"),
        "diag.ts_direct": Entry(zhHans: "两台设备通过 Tailscale 直接通信。", zhHant: "兩台裝置透過 Tailscale 直接通訊。", en: "The devices communicate directly over Tailscale."),
        "diag.ts_relay": Entry(zhHans: "Tailscale 正在转发流量。建立直连后，设备列表会自动更新。", zhHant: "Tailscale 正在轉送流量。建立直連後，裝置列表會自動更新。", en: "Tailscale is relaying traffic. The device list updates automatically when a direct path becomes available."),
        "diag.ts_pending": Entry(zhHans: "已通过 Tailscale 连接，正在等待节点报告路径。", zhHant: "已透過 Tailscale 連線，正在等候節點回報路徑。", en: "Connected via Tailscale. Waiting for the peer’s path status."),
        "tier.wan_relay": Entry(zhHans: "中继保底", zhHant: "中繼備援", en: "Relay"),
        "online.lan": Entry(zhHans: "局域网在线", zhHant: "區域網路線上", en: "LAN Online"),
        "online.wan": Entry(zhHans: "远程在线", zhHant: "遠端線上", en: "Remote Online"),
        "online.offline": Entry(zhHans: "离线/待机", zhHant: "離線/待機", en: "Offline"),
        "device.ticket_with_code": Entry(zhHans: "%@ (直连串)", zhHant: "%@ (直連線串)", en: "%@ (Direct Link)"),
        "device.ticket_only": Entry(zhHans: "跨网直连串 (openuu://…)", zhHant: "跨網直連線串 (openuu://…)", en: "Direct Link (openuu://…)"),
        "device.default_mac_name": Entry(zhHans: "远程 Mac", zhHant: "遠端 Mac", en: "Remote Mac"),
        "device.remote_window": Entry(zhHans: "远程窗口", zhHant: "遠端視窗", en: "Remote Window"),
        "device.full_desktop_name": Entry(zhHans: "整台电脑桌面 (%@)", zhHant: "整台電腦桌面 (%@)", en: "Full Desktop (%@)"),
        "device.full_desktop_short": Entry(zhHans: "整台桌面 (%@)", zhHant: "全螢幕桌面 (%@)", en: "Full Desktop (%@)"),
        "device.full_desktop_a11y": Entry(zhHans: "整台电脑桌面", zhHant: "整台電腦桌面", en: "Full Desktop"),
        "device.remote_desktop_title": Entry(zhHans: "远程桌面 - %@", zhHant: "遠端桌面 - %@", en: "Remote Desktop - %@"),

        // App Updater
        "settings.update_channel": Entry(zhHans: "更新通道", zhHant: "更新通道", en: "Update Channel"),
        "upd.channel.stable": Entry(zhHans: "稳定版（推荐）", zhHant: "穩定版（推薦）", en: "Stable (Recommended)"),
        "upd.channel.beta": Entry(zhHans: "测试版（Beta，含实验性功能）", zhHant: "測試版（Beta，含實驗性功能）", en: "Beta (Experimental)"),
        "upd.sheet.beta_badge": Entry(zhHans: "测试版 Beta", zhHant: "測試版 Beta", en: "Beta"),
        "upd.policy.launch_daily": Entry(zhHans: "打开时与每天自动检查（推荐）", zhHant: "啟動時與每日自動檢查（推薦）", en: "On launch & daily (Recommended)"),
        "upd.policy.daily": Entry(zhHans: "每天自动检查一次", zhHant: "每日自動檢查一次", en: "Daily"),
        "upd.policy.manual": Entry(zhHans: "仅手动检查", zhHant: "僅手動檢查", en: "Manual only"),
        "upd.status.not_checked": Entry(zhHans: "尚未检查更新", zhHant: "尚未檢查更新", en: "Not checked yet"),
        "upd.status.current_ver": Entry(zhHans: "当前版本 %@", zhHant: "目前版本 %@", en: "Current %@"),
        "upd.status.last_checked": Entry(zhHans: "上次检查：%@", zhHant: "上次檢查：%@", en: "Last checked: %@"),
        "upd.status.checking": Entry(zhHans: "正在检查新版本...", zhHant: "正在檢查新版本...", en: "Checking for updates..."),
        "upd.status.available": Entry(zhHans: "发现新版本 %@（当前 %@）", zhHant: "發現新版本 %@（目前 %@）", en: "Update available: %@ (current %@)"),
        "upd.status.up_to_date": Entry(zhHans: "当前已是最新版本 (%@)", zhHant: "目前已是最新版本 (%@)", en: "Up to date (%@)"),
        "upd.status.failed": Entry(zhHans: "检查更新失败：%@", zhHant: "檢查更新失敗：%@", en: "Update check failed: %@"),
        "upd.err.unreachable": Entry(zhHans: "无法连接更新服务器", zhHant: "無法連線更新伺服器", en: "Unable to reach update server"),
        "upd.err.bad_status": Entry(zhHans: "服务器返回异常状态", zhHant: "伺服器回傳異常狀態", en: "Server returned an error status"),
        "upd.err.sha_mismatch": Entry(zhHans: "安装包 SHA-256 校验不一致，已中止替换", zhHant: "安裝檔 SHA-256 驗證不一致，已中止替換", en: "Installer SHA-256 checksum mismatch; update aborted"),
        "upd.err.dmg_mount": Entry(zhHans: "挂载 DMG 失败: %@", zhHant: "掛載 DMG 失敗: %@", en: "Failed to mount DMG: %@"),
        "upd.err.app_missing": Entry(zhHans: "镜像内未找到 OpenUU.app", zhHant: "映像檔內未找到 OpenUU.app", en: "OpenUU.app not found in disk image"),
        "upd.err.http_download": Entry(zhHans: "下载返回 HTTP %d", zhHant: "下載回傳 HTTP %d", en: "Download returned HTTP %d"),
        "upd.phase.verifying_dmg": Entry(zhHans: "正在校验并静默挂载更新镜像...", zhHant: "正在驗證並背景掛載更新映像檔...", en: "Verifying and mounting update image..."),
        "upd.phase.failed_auto": Entry(
            zhHans: "自动更新失败：%@。你可点击右侧「浏览器下载」手动覆盖安装。",
            zhHant: "自動更新失敗：%@。您可點擊右側「瀏覽器下載」手動覆蓋安裝。",
            en: "Auto-update failed: %@. You can click \"Download in Browser\" to install manually."
        ),
        "upd.phase.mounted_open": Entry(zhHans: "已挂载更新镜像，正在打开安装目录...", zhHant: "已掛載更新映像檔，正在開啟安裝目錄...", en: "Update image mounted, opening installer..."),
        "upd.phase.replacing": Entry(zhHans: "正在替换 OpenUU (%@) 并自动重启...", zhHant: "正在替換 OpenUU (%@) 並自動重啟...", en: "Installing OpenUU (%@) and relaunching..."),
        "upd.mirror.testing": Entry(zhHans: "正在测速下载线路…", zhHant: "正在測速下載線路…", en: "Testing download mirrors…"),
        "upd.mirror.selected": Entry(zhHans: "最快线路：%@", zhHant: "最快線路：%@", en: "Fastest mirror: %@"),
        "upd.mirror.untested": Entry(zhHans: "测速未完成，正在尝试 %@", zhHant: "測速未完成，正在嘗試 %@", en: "Speed test inconclusive — trying %@"),
        "upd.mirror.fallback": Entry(zhHans: "已切换到备用线路：%@", zhHant: "已切換到備用線路：%@", en: "Switched to backup mirror: %@"),
        "upd.mirror.ms": Entry(zhHans: "%d ms", zhHant: "%d ms", en: "%d ms"),
        "upd.mirror.outpaced": Entry(zhHans: "较慢", zhHant: "較慢", en: "Slower"),
        "upd.mirror.unreachable": Entry(zhHans: "不可用", zhHant: "無法連線", en: "Unreachable"),
        "upd.mirror.fastest": Entry(zhHans: "最快", zhHant: "最快", en: "Fastest"),
        "upd.sheet.found_title": Entry(zhHans: "发现新版本 %@", zhHant: "發現新版本 %@", en: "New Version Available: %@"),
        "upd.sheet.latest_title": Entry(zhHans: "当前已是最新版本", zhHant: "目前已是最新版本", en: "You're Up to Date"),
        "upd.sheet.current_badge": Entry(zhHans: "当前 %@", zhHant: "目前 %@", en: "Current %@"),
        "upd.sheet.release_date": Entry(zhHans: "发布日期：%@", zhHant: "發布日期：%@", en: "Released: %@"),
        "upd.sheet.package_size": Entry(zhHans: "安装包：%@", zhHant: "安裝檔：%@", en: "Size: %@"),
        "upd.sheet.notes_header": Entry(zhHans: "更新内容 (%@)", zhHant: "更新內容 (%@)", en: "Release Notes (%@)"),
        "upd.sheet.no_notes": Entry(
            zhHans: "暂无详细更新说明，可前往 GitHub Releases 页面查看完整提交记录。",
            zhHant: "暫無詳細更新說明，可前往 GitHub Releases 頁面檢視完整變更記錄。",
            en: "No detailed release notes available. Visit GitHub Releases for the full changelog."
        ),
        "upd.sheet.downloading_pct": Entry(zhHans: "正在下载更新包：%.1f / %.1f MB (%d%%)", zhHant: "正在下載更新檔：%.1f / %.1f MB (%d%%)", en: "Downloading: %.1f / %.1f MB (%d%%)"),
        "upd.sheet.downloading_mb": Entry(zhHans: "正在下载更新包：%.1f MB...", zhHant: "正在下載更新檔：%.1f MB...", en: "Downloading: %.1f MB..."),
        "upd.sheet.cancel_dl": Entry(zhHans: "取消下载", zhHant: "取消下載", en: "Cancel"),
        "upd.sheet.skip_ver": Entry(zhHans: "忽略此版本", zhHant: "略過此版本", en: "Skip Version"),
        "upd.sheet.open_github": Entry(zhHans: "前往 GitHub Releases", zhHant: "前往 GitHub Releases", en: "GitHub Releases"),
        "upd.sheet.later": Entry(zhHans: "稍后", zhHant: "稍後", en: "Later"),
        "upd.sheet.browser_dl": Entry(zhHans: "浏览器下载", zhHant: "瀏覽器下載", en: "Download in Browser"),
        "upd.sheet.one_click_install": Entry(zhHans: "一键下载并重启更新", zhHant: "一鍵下載並重啟更新", en: "Download & Install"),
        "upd.sheet.recheck": Entry(zhHans: "重新检查", zhHant: "重新檢查", en: "Check Again"),
        "upd.code_block_default": Entry(zhHans: "命令 / 代码", zhHant: "指令 / 程式碼", en: "Command / Code"),

        // Proxy Window Controls, HUD & File Transfer
        "proxy.close_remote": Entry(zhHans: " 关对端窗", zhHant: " 關對端窗", en: " Close App"),
        "proxy.close_remote_a11y": Entry(zhHans: "关闭对端软件窗口", zhHant: "關閉對端軟體視窗", en: "Close remote app window"),
        "proxy.close_remote_tip": Entry(zhHans: "关闭被控端上的这个软件窗口 (⌘W)", zhHant: "關閉被控端上的這個軟體視窗 (⌘W)", en: "Close this window on the remote host (⌘W)"),
        "proxy.audio_toggle_a11y": Entry(zhHans: "切换远端声音", zhHant: "切換遠端聲音", en: "Toggle remote audio"),
        "proxy.audio_unmute_a11y": Entry(zhHans: "取消静音远端声音", zhHant: "取消靜音遠端聲音", en: "Unmute remote audio"),
        "proxy.audio_mute_a11y": Entry(zhHans: "静音远端声音", zhHant: "靜音遠端聲音", en: "Mute remote audio"),
        "proxy.audio_on_tip": Entry(zhHans: "远端声音已开启（点击静音）", zhHant: "遠端聲音已開啟（點擊靜音）", en: "Remote audio on (click to mute)"),
        "proxy.quality_btn_a11y": Entry(zhHans: "切换画质档位", zhHant: "切換畫質檔位", en: "Switch stream quality"),
        "proxy.quality_btn_tip": Entry(zhHans: "当前画质：%@（%@）· 点击切换", zhHant: "目前畫質：%@（%@）· 點擊切換", en: "Quality: %@ (%@) · Click to switch"),
        "proxy.audio_off_tip": Entry(zhHans: "远端声音已静音（点击开启声音）", zhHant: "遠端聲音已靜音（點擊開啟聲音）", en: "Remote audio muted (click to unmute)"),
        "proxy.close_stream": Entry(zhHans: " 关投屏", zhHant: " 關投屏", en: " Close"),
        "proxy.exit_remote": Entry(zhHans: " 退出远程", zhHant: " 結束遠端", en: " Exit"),
        "proxy.close_stream_a11y": Entry(zhHans: "仅关闭本机投屏窗口", zhHant: "僅關閉本機投屏視窗", en: "Close local viewer window only"),
        "proxy.close_stream_tip": Entry(zhHans: "仅关闭本机投屏窗口（不关闭被控端软件）", zhHant: "僅關閉本機投屏視窗（不關閉被控端軟體）", en: "Close local viewer only (keeps remote app running)"),
        "proxy.exit_remote_tip": Entry(zhHans: "退出整台电脑远程控制（不会关闭被控端任何软件）", zhHant: "結束整台電腦遠端控制（不會關閉被控端任何軟體）", en: "Exit full desktop viewer (keeps remote apps running)"),
        "proxy.dock_bar_above_a11y": Entry(zhHans: "将工具栏移到窗口上方", zhHant: "將工具列移到視窗上方", en: "Move toolbar above window"),
        "proxy.dock_bar_above_tip": Entry(zhHans: "将悬浮工具栏移到窗口上方外部（不遮挡远端菜单栏/标签栏）", zhHant: "將懸浮工具列移到視窗上方外部（不遮擋遠端選單列/分頁列）", en: "Move floating toolbar outside above the window (unblocks remote menu/tab bar)"),
        "proxy.dock_bar_inside_a11y": Entry(zhHans: "将工具栏放回窗口内", zhHant: "將工具列放回視窗內", en: "Dock toolbar back inside window"),
        "proxy.dock_bar_inside_tip": Entry(zhHans: "将工具栏放回窗口内悬停显示", zhHant: "將工具列放回視窗內懸停顯示", en: "Dock toolbar back inside the window (auto-hide on hover)"),
        "proxy.shortcut_capture_on_a11y": Entry(zhHans: "已开启系统快捷键捕获", zhHant: "已開啟系統快捷鍵擷取", en: "System shortcut capture enabled"),
        "proxy.shortcut_capture_on_tip": Entry(zhHans: "已开启系统快捷键捕获（⌘Space / ⌘Tab / ⌘Q 等直接发往远端；点击关闭）", zhHant: "已開啟系統快捷鍵擷取（⌘Space / ⌘Tab / ⌘Q 等直接發往遠端；點擊關閉）", en: "System shortcut capture ON (forwards ⌘Space / ⌘Tab / ⌘Q to remote; click to disable)"),
        "proxy.shortcut_capture_off_a11y": Entry(zhHans: "已关闭系统快捷键捕获", zhHant: "已關閉系統快捷鍵擷取", en: "System shortcut capture disabled"),
        "proxy.shortcut_capture_off_tip": Entry(zhHans: "系统快捷键捕获已关闭（⌘Space / ⌘Tab 留给本机；点击开启）", zhHant: "系統快捷鍵擷取已關閉（⌘Space / ⌘Tab 留給本機；點擊開啟）", en: "System shortcut capture OFF (⌘Space / ⌘Tab stay local; click to enable)"),
        "proxy.shortcut_capture_perm_a11y": Entry(zhHans: "系统快捷键捕获需要辅助功能权限", zhHant: "系統快捷鍵擷取需要輔助使用權限", en: "Accessibility permission required for shortcut capture"),
        "proxy.shortcut_capture_perm_tip": Entry(zhHans: "需要本机「辅助功能」权限才能捕获 ⌘Space / ⌘Tab（点击前往授权）", zhHant: "需要本機「輔助使用」權限才能擷取 ⌘Space / ⌘Tab（點擊前往授權）", en: "Grant local Accessibility permission to capture ⌘Space / ⌘Tab (click to authorize)"),
        "proxy.win_keys_btn": Entry(zhHans: "组合键", zhHant: "組合鍵", en: "Keys"),
        "proxy.win_keys_a11y": Entry(zhHans: "发送 Windows 组合键", zhHant: "發送 Windows 組合鍵", en: "Send Windows key combinations"),
        "proxy.win_keys_tip": Entry(zhHans: "发送 Windows 常用组合键（Ctrl+Alt+Del、任务管理器、复制粘贴等）", zhHant: "發送 Windows 常用組合鍵（Ctrl+Alt+Del、工作管理員、複製貼上等）", en: "Send Windows shortcuts (Ctrl+Alt+Del, Task Manager, Copy/Paste, etc.)"),
        "proxy.win_key_cad": Entry(zhHans: "安全登录 / 选项", zhHant: "安全登入 / 選項", en: "Security / Login"),
        "proxy.win_key_taskmgr": Entry(zhHans: "任务管理器", zhHant: "工作管理員", en: "Task Manager"),
        "proxy.win_key_alttab": Entry(zhHans: "切换窗口", zhHant: "切換視窗", en: "Switch Window"),
        "proxy.win_key_altf4": Entry(zhHans: "关闭当前窗口", zhHant: "關閉目前視窗", en: "Close Window"),
        "proxy.win_key_wind": Entry(zhHans: "显示桌面", zhHant: "顯示桌面", en: "Show Desktop"),
        "proxy.win_key_winr": Entry(zhHans: "运行", zhHant: "執行", en: "Run"),
        "proxy.win_key_copy": Entry(zhHans: "复制", zhHant: "複製", en: "Copy"),
        "proxy.win_key_paste": Entry(zhHans: "粘贴", zhHant: "貼上", en: "Paste"),
        "proxy.hud_waiting": Entry(zhHans: "等待视频流...", zhHant: "等待視訊串流...", en: "Waiting for video stream..."),
        "proxy.hud_fps_idle": Entry(zhHans: "0 FPS (静止省流)", zhHant: "0 FPS (靜止省流)", en: "0 FPS (Idle)"),
        "proxy.hud_fps_active": Entry(zhHans: "收%d/采%d FPS", zhHant: "收%d/擷%d FPS", en: "Rx %d/Cap %d FPS"),
        "proxy.hud_gap_idle": Entry(zhHans: "间隔 -", zhHant: "間隔 -", en: "Gap -"),
        "proxy.hud_gap_active": Entry(zhHans: "最大间隔 %dms", zhHant: "最大間隔 %dms", en: "Max Gap %dms"),
        "proxy.hud_scale_boost": Entry(zhHans: "动态加速", zhHant: "動態加速", en: "Motion Boost"),
        "proxy.hud_scale_retina": Entry(zhHans: "Retina超清", zhHant: "Retina 超清", en: "Retina Sharp"),
        "proxy.hud_line2": Entry(zhHans: "%@: %d×%d (%.2fx %@) | 解码 %.2fms", zhHant: "%@: %d×%d (%.2fx %@) | 解碼 %.2fms", en: "%@: %d×%d (%.2fx %@) | Dec %.2fms"),
        "proxy.hud_line3": Entry(zhHans: "逻辑: %d×%d pt | 帧: %dKB(%@)", zhHant: "邏輯: %d×%d pt | 幀: %dKB(%@)", en: "Logical: %d×%d pt | Frame: %dKB(%@)"),
        "proxy.drop_default": Entry(zhHans: "松手发送文件到远端窗口", zhHant: "放開即可傳送檔案到遠端視窗", en: "Drop to send file to remote window"),
        "proxy.drop_target_fallback": Entry(zhHans: "远端窗口", zhHant: "遠端視窗", en: "remote window"),
        "proxy.drop_multi": Entry(zhHans: "松手发送 %d 个文件到%@", zhHant: "放開即可傳送 %d 個檔案到%@", en: "Drop to send %d files to %@"),
        "proxy.drop_single": Entry(zhHans: "松手发送文件到%@", zhHant: "放開即可傳送檔案到%@", en: "Drop to send file to %@"),
        "dragout.cancel_a11y": Entry(zhHans: "取消传输", zhHant: "取消傳輸", en: "Cancel transfer"),
        "dragout.receiving_placeholder": Entry(zhHans: "占位接收中", zhHant: "預留接收中", en: "Receiving"),
        "dragout.transferring": Entry(zhHans: "正在传出", zhHant: "正在傳出", en: "Transferring"),
        "dragout.completed": Entry(zhHans: "✓ 传输完成，已就绪 (%@)", zhHant: "✓ 傳輸完成，已就緒 (%@)", en: "✓ Transfer complete (%@)"),
        "dragout.failed": Entry(zhHans: "✕ 文件传输中断，已清理临时占位文件", zhHant: "✕ 檔案傳輸中斷，已清理暫存預留檔", en: "✕ Transfer interrupted; temporary file cleaned up"),
        "dragout.cancelled": Entry(zhHans: "已取消传输", zhHant: "已取消傳輸", en: "Transfer cancelled"),

        // Notifications & Status Logs
        "notif.new_message": Entry(zhHans: "收到新消息", zhHant: "收到新訊息", en: "New message received"),
        "notif.new_message_unread": Entry(zhHans: "收到新消息（当前未读: %@）", zhHant: "收到新訊息（目前未讀: %@）", en: "New message (%@ unread)"),
        "status.ready": Entry(zhHans: "就绪", zhHant: "就緒", en: "Ready"),
        "status.disconnected": Entry(zhHans: "未连接", zhHant: "未連線", en: "Disconnected"),
        "status.connecting_target": Entry(zhHans: "正在发起连接 %@...", zhHant: "正在發起連線 %@...", en: "Connecting to %@..."),
        "status.handshaking": Entry(zhHans: "正在握手...", zhHant: "正在交握...", en: "Handshaking..."),
        "status.reauth_pin_needed": Entry(zhHans: "该主机需要重新输入访问密码（PIN）以恢复免密信任，请在上方输入访问密码后重连", zhHant: "該主機需要重新輸入存取密碼（PIN）以恢復免密信任，請在上方輸入存取密碼後重連", en: "This host requires re-entering its access PIN to restore passwordless trust. Enter the PIN above and reconnect."),
        "log.host_prefix": Entry(zhHans: "[被控端] %@", zhHant: "[被控端] %@", en: "[Host] %@"),
        "log.clipboard_prefix": Entry(zhHans: "[剪贴板] %@", zhHant: "[剪貼簿] %@", en: "[Clipboard] %@"),
        "log.input_prefix": Entry(zhHans: "[输入] %@", zhHant: "[輸入] %@", en: "[Input] %@"),
        "log.clipboard_syncing_files": Entry(zhHans: "[剪贴板] 正在向已连接设备同步 %d 个文件...", zhHant: "[剪貼簿] 正在向已連線裝置同步 %d 個檔案...", en: "[Clipboard] Syncing %d file(s) to connected devices..."),
        "log.clipboard_synced_files": Entry(zhHans: "已同步对端文件到剪贴板，可直接 ⌘V 粘贴: %@", zhHant: "已同步對端檔案到剪貼簿，可直接 ⌘V 貼上: %@", en: "Synced remote file(s) to clipboard (press ⌘V to paste): %@"),
        "log.clipboard_synced_text": Entry(zhHans: "已同步对端文本剪贴板 (%d 字)", zhHant: "已同步對端文字剪貼簿 (%d 字)", en: "Synced remote clipboard text (%d chars)"),
        "log.clipboard_synced_image": Entry(zhHans: "已同步对端图片剪贴板 (%d KB)", zhHant: "已同步對端圖片剪貼簿 (%d KB)", en: "Synced remote clipboard image (%d KB)"),
        "log.host_dragout_files": Entry(zhHans: "[被控端] 检测到拖出 %d 个文件，正在传给控制端...", zhHant: "[被控端] 偵測到拖出 %d 個檔案，正在傳給控制端...", en: "[Host] Detected %d dragged file(s), sending to controller..."),
        "log.enter_target": Entry(zhHans: "请输入伙伴 9 位设备代码、openuu:// 连接串或 IP/域名", zhHant: "請輸入夥伴 9 位裝置代碼、openuu:// 連線串或 IP/網域", en: "Please enter a 9-digit device code, openuu:// link, or IP/host"),
        "log.disconnected_all": Entry(zhHans: "已断开所有远程控制连接", zhHant: "已中斷所有遠端控制連線", en: "Disconnected all remote sessions"),
        "log.deleted_device": Entry(zhHans: "已从设备列表删除: %@", zhHant: "已從裝置清單刪除: %@", en: "Removed device: %@"),
        "log.wan_saved_restart": Entry(
            zhHans: "[网络] 已保存跨网配置（重启被控服务后将向新服务器注册本机设备码）",
            zhHant: "[網路] 已儲存跨網設定（重啟被控服務後將向新伺服器註冊本機裝置碼）",
            en: "[Network] WAN settings saved (restart Host Mode to register on new server)"
        ),
        "log.wan_saved": Entry(zhHans: "[网络] 已保存跨网打洞与中继配置", zhHant: "[網路] 已儲存跨網打洞與中繼設定", en: "[Network] WAN traversal & relay settings saved"),
        "log.wan_save_failed": Entry(zhHans: "[网络] 网络配置保存失败", zhHant: "[網路] 網路設定儲存失敗", en: "[Network] Could not save network settings"),
        "log.direct_interface_saved": Entry(zhHans: "[网络] 已保存直连设置，请重启 OpenUU", zhHant: "[網路] 已儲存直連設定，請重新啟動 OpenUU", en: "[Network] Direct connection setting saved. Restart OpenUU to apply it."),
        "log.copied_code": Entry(zhHans: "已复制本机设备代码: %@", zhHant: "已複製本機裝置代碼: %@", en: "Copied device code: %@"),
        "invite.template": Entry(
            zhHans: "【OpenUU 远程协助】\n设备代码：%@\n访问密码：%@",
            zhHant: "【OpenUU 遠端協助】\n裝置代碼：%@\n存取密碼：%@",
            en: "[OpenUU Remote Access]\nDevice Code: %@\nAccess Password: %@"
        ),
        "log.copied_invite": Entry(zhHans: "已复制本机设备代码与访问密码，可直接发送给伙伴", zhHant: "已複製本機裝置代碼與存取密碼，可直接傳送給夥伴", en: "Copied device code & password to clipboard"),
        "log.ticket_need_host": Entry(zhHans: "请先开启「允许控制本机」并等待 2 秒生成跨网连接串", zhHant: "請先開啟「允許控制本機」並等待 2 秒產生跨網連線串", en: "Start Host Mode and wait 2 seconds to generate a direct link"),
        "log.copied_ticket": Entry(zhHans: "已复制 openuu:// 免寻址跨网连接串", zhHant: "已複製 openuu:// 免尋址跨網連線串", en: "Copied openuu:// direct link"),
        "log.host_cancelled": Entry(zhHans: "[被控端] 已取消开启本机被控", zhHant: "[被控端] 已取消開啟本機被控", en: "[Host] Cancelled starting Host Mode"),
        "log.host_need_perms": Entry(zhHans: "[被控端] %@，请先在系统设置中开启权限", zhHant: "[被控端] %@，請先在系統設定中開啟權限", en: "[Host] %@ — please enable in System Settings"),
        "log.host_auto_started": Entry(zhHans: "[被控端] 权限已就绪，已自动开启本机被控服务", zhHant: "[被控端] 權限已就緒，已自動開啟本機被控服務", en: "[Host] Permissions granted; Host Mode started automatically"),
        "log.host_start_failed": Entry(zhHans: "启动本机被控服务失败", zhHant: "啟動本機被控服務失敗", en: "Failed to start Host Mode"),
        "log.host_stopped": Entry(zhHans: "[被控端] 已停止本机被控监听", zhHant: "[被控端] 已停止本機被控監聽", en: "[Host] Stopped Host Mode"),
        "log.host_streams_stopped": Entry(zhHans: "[被控端] 已停止所有正在共享的画面", zhHant: "[被控端] 已停止所有正在共享的畫面", en: "[Host] Stopped all shared streams"),
        "log.revoked_trust": Entry(zhHans: "已撤销信任授权: %@", zhHant: "已撤銷信任授權: %@", en: "Revoked trust for: %@"),
        "log.virtual_display_on": Entry(zhHans: "[被控端] 已启用虚拟副屏隔离模式", zhHant: "[被控端] 已啟用虛擬副螢幕隔離模式", en: "[Host] Virtual Display Isolation enabled"),
        "log.virtual_display_fallback": Entry(zhHans: "[被控端] 当前系统不支持 CGVirtualDisplay，已自动回退主屏模式", zhHant: "[被控端] 目前系統不支援 CGVirtualDisplay，已自動退回主螢幕模式", en: "[Host] CGVirtualDisplay not supported; fell back to Main Display mode"),
        "log.main_display_restored": Entry(zhHans: "[被控端] 已切换为主屏模式，窗口已归位", zhHant: "[被控端] 已切換為主螢幕模式，視窗已歸位", en: "[Host] Switched to Main Display mode; windows restored"),
        "log.virtual_display_destroyed": Entry(zhHans: "[被控端] 已销毁虚拟副屏并将所有共享窗口移回主屏", zhHant: "[被控端] 已銷毀虛擬副螢幕並將所有共享視窗移回主螢幕", en: "[Host] Destroyed virtual display and returned all windows to main screen"),
        "log.host_pasted_dropped": Entry(zhHans: "[被控端] 已接收并粘贴 %d 个拖入文件", zhHant: "[被控端] 已接收並貼上 %d 個拖入檔案", en: "[Host] Received and pasted %d dropped file(s)"),
        "log.host_list_apps_failed": Entry(zhHans: "[被控端] 获取应用列表失败（请检查屏幕录制权限）: %@", zhHant: "[被控端] 取得應用程式清單失敗（請檢查螢幕錄製權限）: %@", en: "[Host] Failed to list apps (check Screen Recording permission): %@"),
        "log.copied_diag": Entry(zhHans: "[日志] 已复制诊断日志到剪贴板", zhHant: "[日誌] 已複製診斷日誌到剪貼簿", en: "[Logs] Copied diagnostic logs to clipboard"),
        "log.cleared_diag": Entry(zhHans: "[日志] 已清空诊断日志", zhHant: "[日誌] 已清空診斷日誌", en: "[Logs] Cleared diagnostic logs"),
        "log.selfhost_copied_open": Entry(zhHans: "[自建机房] 已复制 AI 部署提示词并打开 GitHub 仓库页面", zhHant: "[自建節點] 已複製 AI 部署提示詞並開啟 GitHub 倉庫頁面", en: "[Self-Host] Copied AI deploy prompt and opened GitHub"),
        "log.selfhost_copied_only": Entry(zhHans: "[自建机房] 已复制 AI 部署提示词，可直接发送给 AI 助手自动部署", zhHant: "[自建節點] 已複製 AI 部署提示詞，可直接傳送給 AI 助手自動部署", en: "[Self-Host] Copied AI deploy prompt to clipboard"),
        "log.session_disconnected": Entry(zhHans: "[%@] 已断开远程连接", zhHant: "[%@] 已中斷遠端連線", en: "[%@] Disconnected"),
        "log.session_opening_app": Entry(zhHans: "[%@] 正在打开远程应用: %@...", zhHant: "[%@] 正在開啟遠端應用程式: %@...", en: "[%@] Opening remote app: %@..."),
        "log.upd_skipped": Entry(zhHans: "[更新] 已忽略版本 v%@", zhHant: "[更新] 已略過版本 v%@", en: "[Update] Skipped version v%@"),
        "log.upd_found": Entry(zhHans: "[更新] 发现新版本 %@", zhHant: "[更新] 發現新版本 %@", en: "[Update] Found new version %@"),
        "log.upd_failed": Entry(zhHans: "[更新] 检查更新失败: %@", zhHant: "[更新] 檢查更新失敗: %@", en: "[Update] Check failed: %@"),
        "log.upd_downloading": Entry(zhHans: "[更新] 开始下载更新包: %@", zhHant: "[更新] 開始下載更新檔: %@", en: "[Update] Downloading package: %@"),
        "log.upd_auto_err": Entry(zhHans: "[更新] 自动更新异常: %@", zhHant: "[更新] 自動更新異常: %@", en: "[Update] Auto-update error: %@"),
        "log.upd_verified_installing": Entry(zhHans: "[更新] 校验通过，正在写入 %@ 并自动重启...", zhHant: "[更新] 驗證通過，正在寫入 %@ 並自動重啟...", en: "[Update] Verified; installing %@ and relaunching..."),
        "log.host_no_main_display": Entry(zhHans: "未找到可共享的主显示器", zhHant: "未找到可共享的主顯示器", en: "No shareable main display found"),
        "log.host_desktop_started": Entry(zhHans: "开始传输整台电脑桌面 (%d×%d)", zhHant: "開始傳輸整台電腦桌面 (%d×%d)", en: "Streaming full desktop (%d×%d)"),
        "log.host_desktop_failed": Entry(zhHans: "启动整屏桌面传输失败: %@", zhHant: "啟動全螢幕桌面傳輸失敗: %@", en: "Failed to start full desktop stream: %@"),
        "log.host_desktop_stopped": Entry(zhHans: "已停止整台电脑桌面传输", zhHant: "已停止整台電腦桌面傳輸", en: "Stopped full desktop stream"),
        "log.host_window_started": Entry(zhHans: "开始传输窗口: %@ - %@", zhHant: "開始傳輸視窗: %@ - %@", en: "Streaming window: %@ - %@"),
        "log.proxy_skip_large_file": Entry(zhHans: "跳过超大文件 (>512MB): %@", zhHant: "略過超大檔案 (>512MB): %@", en: "Skipped oversized file (>512MB): %@"),
        "log.proxy_sending_files": Entry(zhHans: "正在发送 %d 个文件到远端窗口...", zhHant: "正在傳送 %d 個檔案到遠端視窗...", en: "Sending %d file(s) to remote window..."),
        "log.proxy_dragout_ready": Entry(zhHans: "已接管拖出 %d 个文件，可松手放到本机桌面/访达", zhHant: "已接管拖出 %d 個檔案，可放開至本機桌面/Finder", en: "Captured %d dragged file(s) — drop onto Desktop or Finder"),
        "log.input_pasted_files": Entry(zhHans: "已粘贴拖入文件: %@", zhHant: "已貼上拖入檔案: %@", en: "Pasted dropped file(s): %@"),
        "log.input_no_ax": Entry(zhHans: "拦截：未授予辅助功能权限，无法执行远程点击/输入", zhHant: "攔截：未授予輔助使用權限，無法執行遠端點擊/輸入", en: "Blocked: Accessibility permission required for remote input"),
        "log.input_window_missing": Entry(zhHans: "收到远程输入，但目标窗口不存在 (win=%u)", zhHant: "收到遠端輸入，但目標視窗不存在 (win=%u)", en: "Received remote input, but target window not found (win=%u)"),
        "log.input_injected_text": Entry(zhHans: "注入文本: %@", zhHant: "注入文字: %@", en: "Injected text: %@"),
        "log.input_closed_preview_esc": Entry(zhHans: "已通过 Esc 原生关闭微信预览窗口 win=%u", zhHant: "已透過 Esc 原生關閉微信預覽視窗 win=%u", en: "Closed WeChat preview via Esc (win=%u)"),
        "log.input_closed_win": Entry(zhHans: "已精准关闭远端窗口 win=%u", zhHant: "已精準關閉遠端視窗 win=%u", en: "Closed remote window (win=%u)"),
        "log.input_closed_cmdw": Entry(zhHans: "已通过 ⌘W 关闭远端焦点窗口 win=%u", zhHant: "已透過 ⌘W 關閉遠端焦點視窗 win=%u", en: "Closed focused remote window via ⌘W (win=%u)"),
        "log.input_closed_preview_safe": Entry(zhHans: "已通过 Esc 安全关闭远端预览窗口 win=%u", zhHant: "已透過 Esc 安全關閉遠端預覽視窗 win=%u", en: "Closed remote preview via Esc (win=%u)"),
        "log.input_injected_click": Entry(zhHans: "注入点击 (%.0f, %.0f) win=%u", zhHant: "注入點擊 (%.0f, %.0f) win=%u", en: "Injected click (%.0f, %.0f) win=%u"),
        "log.proxy_sent_click": Entry(zhHans: "发送点击 (%.0f, %.0f) win=%u", zhHant: "傳送點擊 (%.0f, %.0f) win=%u", en: "Sent click (%.0f, %.0f) win=%u"),
        "power.assertion_reason": Entry(zhHans: "OpenUU Host 正在共享远程窗口", zhHant: "OpenUU Host 正在共享遠端視窗", en: "OpenUU Host is sharing remote windows"),

        // Link Health Diagnostics ("链路检测")
        "tab.link_diagnostics": Entry(zhHans: "链路检测", zhHant: "鏈路檢測", en: "Link Check"),
        "tab.link_diagnostics.sub": Entry(
            zhHans: "从设备列表选择目标机器，一键排查卡顿、延迟波动与画面不清晰的真正原因",
            zhHant: "從裝置清單選擇目標電腦，一鍵排查卡頓、延遲波動與畫面不清晰的真正原因",
            en: "Select a saved device to diagnose lag, latency spikes, blurry text, and routing bottlenecks"
        ),
        "devices.menu_diagnose": Entry(zhHans: "链路检测", zhHant: "鏈路檢測", en: "Link Check"),
        "diag.level_good": Entry(zhHans: "极佳", zhHant: "極佳", en: "Excellent"),
        "diag.level_warn": Entry(zhHans: "可优化", zhHant: "可最佳化", en: "Suboptimal"),
        "diag.level_crit": Entry(zhHans: "发现瓶颈", zhHant: "發現瓶頸", en: "Issue Found"),
        "diag.empty_devices_title": Entry(zhHans: "设备列表里还没有设备", zhHant: "裝置清單裡還沒有裝置", en: "No Saved Devices Yet"),
        "diag.empty_devices_desc": Entry(
            zhHans: "请先添加一台远程设备（保存设备代码与访问密码，或先成功连接一次），之后在左侧点选设备即可进入链路体检。",
            zhHant: "請先新增一台遠端裝置（儲存裝置代碼與存取密碼，或先成功連線一次），之後在左側點選裝置即可進入鏈路體檢。",
            en: "Add a remote device with its access password (or connect once first), then select it on the left to start link diagnostics."
        ),
        "diag.select_device_header": Entry(zhHans: "选择要体检的设备", zhHant: "選擇要體檢的裝置", en: "Select Device to Check"),
        "diag.need_pw_badge": Entry(zhHans: "未保存访问密码，需输入密码后检测", zhHant: "未儲存存取密碼，需輸入密碼後檢測", en: "Password required before testing"),
        "diag.live_session_tag": Entry(zhHans: "正在远控中 · 实时问诊", zhHant: "正在遠控中 · 即時問診", en: "Connected · Live Check"),
        "diag.last_checked": Entry(zhHans: "上次检测 %@ · 当前显示缓存结果，点击「重新检测」可刷新", zhHant: "上次檢測 %@ · 目前顯示快取結果，點擊「重新檢測」可重新整理", en: "Last checked %@ · Showing cached result, click Run Again to refresh"),
        "diag.mode_live_desc": Entry(
            zhHans: "该设备当前已连接，检测过程不会断开现有画面，并会结合当前实时帧率与清晰度综合分析",
            zhHant: "該裝置目前已連線，檢測過程不會中斷現有畫面，並會結合目前即時幀率與清晰度綜合分析",
            en: "Currently connected — runs non-disruptively alongside your live stream and analyzes real-time clarity & frame pacing"
        ),
        "diag.mode_probe_desc": Entry(
            zhHans: "点击「开始检测」发起约 4 秒的加密测速体检，测完自动释放，不会挤掉对方正在进行的连接",
            zhHant: "點擊「開始檢測」發起約 4 秒的加密測速體檢，測完自動釋放，不會擠掉對方正在進行的連線",
            en: "Runs a ~4-second encrypted speed & jitter check and disconnects cleanly without interrupting active sessions"
        ),
        "diag.start_btn": Entry(zhHans: "开始检测", zhHant: "開始檢測", en: "Start Check"),
        "diag.retest_btn": Entry(zhHans: "重新检测", zhHant: "重新檢測", en: "Run Again"),
        "diag.pw_required_title": Entry(zhHans: "该设备未保存访问密码，暂时无法体检", zhHant: "該裝置未儲存存取密碼，暫時無法體檢", en: "Access Password Required"),
        "diag.pw_required_desc": Entry(
            zhHans: "链路检测需要与对方设备完成加密身份校验后才能实测真实带宽与画面参数。请输入该设备的访问密码：",
            zhHant: "鏈路檢測需要與對方裝置完成加密身分驗證後才能實測真實頻寬與畫面參數。請輸入該裝置的存取密碼：",
            en: "Link diagnostics must authenticate with the remote host to measure real throughput and stream health. Enter its access password:"
        ),
        "diag.pw_placeholder": Entry(zhHans: "输入该设备的访问密码", zhHant: "輸入該裝置的存取密碼", en: "Enter device access password"),
        "diag.pw_remember": Entry(zhHans: "同时记住密码到设备列表", zhHant: "同時記住密碼到裝置清單", en: "Save password to device list"),
        "diag.ready_title": Entry(zhHans: "已就绪，点击开始链路体检", zhHant: "已就緒，點擊開始鏈路體檢", en: "Ready to Diagnose Link"),
        "diag.ready_desc": Entry(
            zhHans: "将自动检测：走的是直连还是中转、延迟与 Wi-Fi 抖动、画面传输带宽、为什么字发虚，以及双端电脑性能状态。",
            zhHant: "將自動檢測：走的是直連還是中轉、延遲與 Wi-Fi 抖動、畫面傳輸頻寬、為什麼字發虛，以及雙端電腦效能狀態。",
            en: "Checks direct vs. relay routing, latency spikes & Wi-Fi jitter, video bandwidth, blurry resolution scaling, and hardware health."
        ),
        "diag.running_hint": Entry(
            zhHans: "正在与目标设备交互测试数据包，全程约 3～5 秒，请稍候…",
            zhHant: "正在與目標裝置互動測試封包，全程約 3～5 秒，請稍候…",
            en: "Exchanging encrypted probe packets with the remote device (~3–5 seconds)…"
        ),
        "diag.stage_handshake": Entry(zhHans: "正在验证访问密码并建立加密检测通道…", zhHant: "正在驗證存取密碼並建立加密檢測通道…", en: "Authenticating and opening encrypted diagnostic channel…"),
        "diag.stage_path": Entry(zhHans: "正在探测点对点直连路径与本地代理环境…", zhHant: "正在探測點對點直連路徑與本機代理環境…", en: "Checking P2P direct path upgrade & local proxy environment…"),
        "diag.stage_latency": Entry(zhHans: "正在连续采样往返延迟与卡顿抖动峰值…", zhHant: "正在連續取樣往返延遲與卡頓抖動峰值…", en: "Sampling round-trip latency and jitter spikes…"),
        "diag.stage_bandwidth": Entry(zhHans: "正在实测画面下行传输带宽与丢包率…", zhHant: "正在實測畫面下行傳輸頻寬與封包遺失率…", en: "Measuring host-to-client video bandwidth and packet loss…"),
        "diag.stage_summary": Entry(zhHans: "正在汇总双端编解码器与系统状态…", zhHant: "正在彙整雙端編解碼器與系統狀態…", en: "Summarizing dual-end codec and system health…"),
        "diag.copy_report_btn": Entry(zhHans: "复制体检报告", zhHant: "複製體檢報告", en: "Copy Report"),
        "diag.copied_btn": Entry(zhHans: "已复制", zhHant: "已複製", en: "Copied"),
        "diag.pill_channel": Entry(zhHans: "当前通道", zhHant: "目前通道", en: "Route"),
        "diag.pill_rtt": Entry(zhHans: "平均延迟", zhHant: "平均延遲", en: "Avg Latency"),
        "diag.pill_jitter": Entry(zhHans: "延迟抖动", zhHant: "延遲抖動", en: "Jitter"),
        "diag.pill_bw": Entry(zhHans: "实测带宽", zhHant: "實測頻寬", en: "Bandwidth"),
        "diag.pill_loss": Entry(zhHans: "丢包率", zhHant: "掉包率", en: "Packet Loss"),
        "diag.tune_title": Entry(zhHans: "一键画质与流畅度调优", zhHant: "一鍵畫質與流暢度調優", en: "One-Click Clarity & Smoothness Tuning"),
        "diag.btn_lock_high": Entry(zhHans: "一键锁定原画清晰度（字更清）", zhHant: "一鍵鎖定原畫清晰度（字更清）", en: "Lock High Clarity (Sharp Text)"),
        "diag.btn_smooth_anti_lag": Entry(zhHans: "一键切为抗卡顿流畅模式（更跟手）", zhHant: "一鍵切為抗卡頓流暢模式（更跟手）", en: "Smooth Anti-Lag Mode (Responsive)"),
        "diag.btn_auto_balanced": Entry(zhHans: "恢复智能自动均衡", zhHant: "恢復智慧自動均衡", en: "Auto Balanced"),
        "diag.preset_high_name": Entry(zhHans: "原画高清优先", zhHant: "原畫高清優先", en: "High Clarity"),
        "diag.preset_smooth_name": Entry(zhHans: "抗卡顿流畅优先", zhHant: "抗卡頓流暢優先", en: "Smooth Anti-Lag"),
        "diag.preset_balanced_name": Entry(zhHans: "高清均衡", zhHant: "高清均衡", en: "Balanced"),
        "diag.preset_auto_name": Entry(zhHans: "智能自动均衡", zhHant: "智慧自動均衡", en: "Auto Balanced"),
        "diag.opt_applied_live": Entry(zhHans: "已实时切换为「%@」，当前远控窗口已立即生效", zhHant: "已即時切換為「%@」，目前遠控視窗已立即生效", en: "Switched live stream to \"%@\" — active immediately"),
        "diag.opt_saved_next": Entry(zhHans: "已为该设备预设「%@」，连接后将自动生效", zhHant: "已為該裝置預設「%@」，連線後將自動生效", en: "Saved \"%@\" preset for this device — applies on connect"),
        "diag.fail_hero_title": Entry(zhHans: "无法连上该设备完成体检", zhHant: "無法連上該裝置完成體檢", en: "Could Not Reach Device for Diagnostics"),
        "diag.fail_hint_general": Entry(
            zhHans: "请确认对方电脑已开启「允许控制本机」、设备在线，且访问密码填写正确。",
            zhHant: "請確認對方電腦已開啟「允許控制本機」、裝置在線，且存取密碼填寫正確。",
            en: "Make sure Host Mode is enabled on the remote computer, it is online, and the access password is correct."
        ),
        "diag.fail_hint_tun": Entry(
            zhHans: "检测到本机虚拟网卡（%@）。可在「网络与日志」中检查物理网卡直连设置。",
            zhHant: "偵測到本機虛擬網卡（%@）。可在「網路與日誌」中檢查實體網卡直連設定。",
            en: "A local VPN/TUN adapter (%@) was detected. Review direct P2P settings in Network & Logs."
        ),
        "diag.cat_path": Entry(zhHans: "连接通道", zhHant: "連線通道", en: "Connection Route"),
        "diag.cat_lag": Entry(zhHans: "卡顿与网速", zhHant: "卡頓與網速", en: "Lag & Bandwidth"),
        "diag.cat_clarity": Entry(zhHans: "画面清晰度", zhHant: "畫面清晰度", en: "Image Clarity"),
        "diag.cat_device": Entry(zhHans: "双端电脑状态", zhHant: "雙端電腦狀態", en: "Device & Hardware"),
        "diag.path_lan_title": Entry(zhHans: "局域网高速直连（最优近道）", zhHant: "區域網路高速直連（最佳近道）", en: "High-Speed LAN Direct (Optimal)"),
        "diag.path_lan_desc": Entry(
            zhHans: "画面在你们本地路由器内网直接传输，不绕外网、不占宽带流量，延迟最低且画质无损。",
            zhHant: "畫面在你們本地路由器內網直接傳輸，不繞外網、不佔寬頻流量，延遲最低且畫質無損。",
            en: "Traffic stays directly inside your local router with near-zero latency and no external bandwidth cap."
        ),
        "diag.path_p2p_v6_title": Entry(zhHans: "跨网 IPv6 点对点直连（高速近道）", zhHant: "跨網 IPv6 點對點直連（高速近道）", en: "Direct IPv6 Peer-to-Peer"),
        "diag.path_p2p_v4_title": Entry(zhHans: "跨网点对点打洞直连（未绕中转）", zhHant: "跨網點對點打洞直連（未繞中轉）", en: "Direct IPv4 Hole-Punched P2P"),
        "diag.path_p2p_desc": Entry(
            zhHans: "两台电脑已成功直接牵线，不经过任何中转服务器，最高网速仅取决于对方宽带的上传速度。",
            zhHant: "兩台電腦已成功直接牽線，不經過任何中轉伺服器，最高網速僅取決於對方寬頻的上傳速度。",
            en: "Both computers are connected directly peer-to-peer without relay throttling; speed is only bounded by ISP upload bandwidth."
        ),
        "diag.path_tun_note": Entry(
            zhHans: "（提示：本机开启了虚拟网卡 %@，如遇断流可将 OpenUU 设为直连）",
            zhHant: "（提示：本機開啟了虛擬網卡 %@，如遇斷流可將 OpenUU 設為直連）",
            en: "(Note: local VPN/TUN %@ is active; bypass OpenUU if drops occur.)"
        ),
        "diag.path_missed_lan_title": Entry(zhHans: "同在一个局域网，却绕了外网中转！", zhHant: "同在一個區域網路，卻繞了外網中轉！", en: "Same LAN Subnet Detected, Yet Routed via WAN Relay!"),
        "diag.path_missed_lan_desc": Entry(
            zhHans: "检测到你和对方拥有同网段内网地址，但内网直连未通而被迫绕行外网服务器。常见原因：本机或对方开了 VPN/代理、连了访客 Wi-Fi（AP 隔离），或对方防火墙拦截了 UDP 39481 端口。",
            zhHant: "偵測到你和對方擁有同網段內網位址，但內網直連未通而被迫繞行外網伺服器。常見原因：本機或對方開了 VPN/代理、連了訪客 Wi-Fi（AP 隔離），或對方防火牆攔截了 UDP 39481 連接埠。",
            en: "Both devices appear to share a local subnet, but direct LAN UDP failed and fell back to WAN relay. Check VPN/TUN proxies, Guest Wi-Fi AP isolation, or firewall rules on UDP port 39481."
        ),
        "diag.path_relay_tun_title": Entry(zhHans: "走了中转服务器（检测到本机开启了代理/VPN）", zhHant: "走了中轉伺服器（偵測到本機開啟了代理/VPN）", en: "Routed via Relay (Local VPN / TUN Proxy Active)"),
        "diag.path_relay_tun_desc": Entry(
            zhHans: "本机虚拟网卡（%@）可能影响 UDP 打洞。可先在「网络与日志」中检查物理网卡直连设置，无需修改代理规则。",
            zhHant: "本機虛擬網卡（%@）可能影響 UDP 打洞。可先在「網路與日誌」中檢查實體網卡直連設定，無需修改代理規則。",
            en: "A local VPN/TUN adapter (%@) may affect UDP hole punching. Review direct P2P settings in Network & Logs before changing proxy rules."
        ),
        "diag.path_relay_title": Entry(zhHans: "当前走公共中转服务器（未能点对点直连）", zhHant: "目前走公共中轉伺服器（未能點對點直連）", en: "Routed via Public Encrypted Relay"),
        "diag.path_relay_desc": Entry(
            zhHans: "双方路由器防火墙限制较严（如多层内网/对称型 NAT），无法直接打洞牵线，画面需经中转服务器转发，带宽会比直连窄一些。",
            zhHant: "雙方路由器防火牆限制較嚴（如多層內網/對稱型 NAT），無法直接打洞牽線，畫面需經中轉伺服器轉發，頻寬會比直連窄一些。",
            en: "Strict NAT/firewalls on both networks prevented direct UDP hole-punching, so media is forwarded via relay with lower peak bandwidth."
        ),
        "diag.path_relay_peer_no_v6": Entry(
            zhHans: "你本机已有 IPv6，若帮对方路由器也开启 IPv6，通常就能秒升级为高速直连！",
            zhHant: "你本機已有 IPv6，若幫對方路由器也開啟 IPv6，通常就能秒升級為高速直連！",
            en: "Your machine has IPv6 — enabling IPv6 on the remote router as well will usually unlock fast direct P2P!"
        ),
        "diag.path_relay_local_no_v6": Entry(
            zhHans: "建议检查两边光猫/路由器是否开启了 IPv6，开启后国内跨网极易直接走高速点对点直连。",
            zhHant: "建議檢查兩邊數據機/路由器是否開啟了 IPv6，開啟後跨網極易直接走高速點對點直連。",
            en: "Enabling IPv6 on both routers (or deploying a self-hosted relay) can significantly boost throughput."
        ),
        "diag.lag_jitter_title": Entry(zhHans: "网络存在明显波动或丢包（平时 %d ms，卡顿峰值 %d ms）", zhHant: "網路存在明顯波動或掉包（平時 %d ms，卡頓峰值 %d ms）", en: "Latency Spikes or Packet Loss (Avg %d ms, Peak %d ms)"),
        "diag.lag_jitter_desc": Entry(
            zhHans: "延迟抖动达 %d ms、丢包 %@%% —— 这就是「鼠标每隔几秒突然顿一下」的元凶！通常是 Wi-Fi 隔墙干扰、手机热点不稳或后台正在下载导致。建议换 5GHz Wi-Fi / 插网线，或点上方「抗卡顿流畅模式」。",
            zhHant: "延遲抖動達 %d ms、掉包 %@%% —— 這就是「滑鼠每隔幾秒突然頓一下」的元兇！通常是 Wi-Fi 隔牆干擾、手機熱點不穩或背景正在下載導致。建議換 5GHz Wi-Fi / 插網路線，或點上方「抗卡頓流暢模式」。",
            en: "Jitter is %d ms with %@%% loss — the classic cause of periodic cursor freezes. Usually caused by weak Wi-Fi signal, cellular hotspot spikes, or background downloads. Use 5GHz Wi-Fi / Ethernet or enable Smooth Anti-Lag Mode."
        ),
        "diag.lag_high_rtt_title": Entry(zhHans: "物理往返延迟偏高（%d ms）", zhHant: "物理往返延遲偏高（%d ms）", en: "High Round-Trip Latency (%d ms)"),
        "diag.lag_high_rtt_desc": Entry(
            zhHans: "距离远、跨运营商或经过了较远的中转节点，点击与拖窗会有轻微慢半拍感，建议切为「抗卡顿流畅模式」减少画面排队。",
            zhHant: "距離遠、跨電信商或經過了較遠的中轉節點，點擊與拖窗會有輕微慢半拍感，建議切為「抗卡頓流暢模式」減少畫面排隊。",
            en: "Long physical distance, cross-ISP routing, or distant relay hop adds noticeable input delay. Smooth Anti-Lag Mode helps minimize queueing delay."
        ),
        "diag.lag_low_bw_title": Entry(zhHans: "可用传输带宽偏小（仅 %@ Mbps）", zhHant: "可用傳輸頻寬偏小（僅 %@ Mbps）", en: "Limited Video Bandwidth (%@ Mbps)"),
        "diag.lag_low_bw_desc": Entry(
            zhHans: "当前水管较细，看静态文档没问题，但大幅度拖动窗口或看视频时容易因带宽吃满而掉帧卡顿，建议切为「抗卡顿流畅模式」。",
            zhHant: "目前水管較細，看靜態文件沒問題，但大幅度拖動視窗或看影片時容易因頻寬吃滿而掉幀卡頓，建議切為「抗卡頓流暢模式」。",
            en: "Static text works fine, but fast window dragging or video playback can saturate this link and drop frames. Smooth Anti-Lag Mode is recommended."
        ),
        "diag.bw_sufficient": Entry(zhHans: "带宽充裕", zhHant: "頻寬充裕", en: "Ample Bandwidth"),
        "diag.lag_good_title": Entry(zhHans: "延迟低且非常平稳（%d ms · %@）", zhHant: "延遲低且非常平穩（%d ms · %@）", en: "Low Latency & Stable (%d ms · %@)"),
        "diag.lag_good_desc": Entry(
            zhHans: "延迟抖动仅 %d ms，无明显丢包，鼠标键盘操作会非常跟手。",
            zhHant: "延遲抖動僅 %d ms，無明顯掉包，滑鼠鍵盤操作會非常跟手。",
            en: "Jitter is only %d ms with negligible packet loss — mouse and keyboard input will feel crisp and responsive."
        ),
        "diag.clarity_scaled_title": Entry(zhHans: "系统已自动降分辨率保流畅（当前清晰度约 %d%%）", zhHant: "系統已自動降解析度保流暢（目前清晰度約 %d%%）", en: "Auto Resolution Scaling Active (~%d%% Native Clarity)"),
        "diag.clarity_scaled_desc": Entry(
            zhHans: "破案了！画面发虚不是对方电脑糊，而是因为跨网/中转带宽或延迟受限，系统自动把编码分辨率缩到了 %@ (%@) 来防止鼠标卡死。若你正在看字、想让文字立刻变锐利，点上方「一键锁定原画清晰度」即可！",
            zhHant: "破案了！畫面發虛不是對方電腦糊，而是因為跨網/中轉頻寬或延遲受限，系統自動把編碼解析度縮到了 %@ (%@) 來防止滑鼠卡死。若你正在看字、想讓文字立刻變銳利，點上方「一鍵鎖定原畫清晰度」即可！",
            en: "Mystery solved: to keep input responsive over constrained bandwidth/latency, the encoder scaled down to %@ (%@). Click \"Lock High Clarity\" above if you prefer razor-sharp text!"
        ),
        "diag.clarity_h264_relay_title": Entry(zhHans: "中转链路下当前使用旧版 H.264 编码", zhHant: "中轉鏈路下目前使用舊版 H.264 編碼", en: "Using Legacy H.264 Codec Over Relay"),
        "diag.clarity_h264_relay_desc": Entry(
            zhHans: "在有限的中转网速下，H.264 比高效 HEVC (H.265) 更费流量，画面动态时容易起块发糊，点击上方调优按钮会自动优先启用 HEVC。",
            zhHant: "在有限的中轉網速下，H.264 比高效 HEVC (H.265) 更費流量，畫面動態時容易起塊發糊，點擊上方調優按鈕會自動優先啟用 HEVC。",
            en: "H.264 needs ~40% more bandwidth than HEVC (H.265) for the same sharpness; clicking a tuning preset above enables HEVC preference."
        ),
        "diag.clarity_win_no_hevc_desc": Entry(
            zhHans: "检测到本机 Windows 缺少 HEVC (H.265) 硬件解码扩展，只能使用 H.264 传输；安装系统 HEVC 视频扩展后在低网速下会更清晰。",
            zhHant: "偵測到本機 Windows 缺少 HEVC (H.265) 硬體解碼擴充功能，只能使用 H.264 傳輸；安裝系統 HEVC 視訊延伸模組後在低網速下會更清晰。",
            en: "Local Windows lacks the HEVC (H.265) hardware decoder extension, forcing H.264; installing HEVC Video Extensions improves clarity on slow links."
        ),
        "diag.clarity_live_good_title": Entry(zhHans: "当前正以原生高清传输（%@ · %@）", zhHant: "目前正以原生高清傳輸（%@ · %@）", en: "Streaming at Crisp High Resolution (%@ · %@)"),
        "diag.clarity_live_good_desc": Entry(
            zhHans: "当前画面未触发大幅缩水降清，文字与图标边缘处于清晰档位。",
            zhHant: "目前畫面未觸發大幅縮水降清，文字與圖示邊緣處於清晰檔位。",
            en: "No aggressive downscaling is active — text and UI edges are rendering at high clarity."
        ),
        "diag.clarity_pred_uhd_title": Entry(zhHans: "带宽充沛，预计可满血跑 2K/原画 60 帧", zhHant: "頻寬充沛，預計可滿血跑 2K/原畫 60 幀", en: "Ready for Full 2K/Retina 60 FPS Native Clarity"),
        "diag.clarity_pred_uhd_desc": Entry(
            zhHans: "当前网速完全撑得起原画高分屏传输，连接后文字锐利、几乎无压缩痕迹。",
            zhHant: "目前網速完全撐得起原畫高解析螢幕傳輸，連線後文字銳利、幾乎無壓縮痕跡。",
            en: "Measured bandwidth easily supports native high-DPI streaming with sharp text and smooth motion."
        ),
        "diag.clarity_pred_relay_ok_title": Entry(zhHans: "中转网速尚可，远控时可能会轻微降分辨率保流畅", zhHant: "中轉網速尚可，遠控時可能會輕微降解析度保流暢", en: "Moderate Relay Speed — Adaptive Scaling May Engage"),
        "diag.clarity_pred_relay_ok_desc": Entry(
            zhHans: "由于当前走中转通道，连接后系统默认会适度限制最高分辨率以防卡顿；如果你主要看代码/文字，可在上方提前点「一键锁定原画清晰度」。",
            zhHant: "由於目前走中轉通道，連線後系統預設會適度限制最高解析度以防卡頓；如果你主要看程式碼/文字，可在上方提前點「一鍵鎖定原畫清晰度」。",
            en: "Over relay, OpenUU moderately caps resolution by default to prevent lag. Pre-select \"Lock High Clarity\" above for sharper text/code."
        ),
        "diag.clarity_pred_hd_title": Entry(zhHans: "预计可稳定运行 1080P～2K 高清画面", zhHant: "預計可穩定執行 1080P～2K 高清畫面", en: "Supports Stable 1080p–2K HD Streaming"),
        "diag.clarity_pred_hd_desc": Entry(
            zhHans: "当前带宽足以满足日常办公、写代码与网页浏览的清晰度需求。",
            zhHant: "目前頻寬足以滿足日常辦公、寫程式碼與網頁瀏覽的清晰度需求。",
            en: "Bandwidth is well suited for crisp everyday office work, coding, and browsing."
        ),
        "diag.clarity_pred_low_title": Entry(zhHans: "网速偏紧（%@ Mbps），连接后会自动降画质防卡死", zhHant: "網速偏緊（%@ Mbps），連線後會自動降畫質防卡死", en: "Tight Bandwidth (%@ Mbps) — Auto Downscaling Expected"),
        "diag.clarity_pred_low_desc": Entry(
            zhHans: "当前通道网速较低，远控时画面会自动缩小编码分辨率，文字看起来会偏软发虚；可按需求在上方选择「保清晰」或「保流畅」。",
            zhHant: "目前通道網速較低，遠控時畫面會自動縮小編碼解析度，文字看起來會偏軟發虛；可按需求在上方選擇「保清晰」或「保流暢」。",
            en: "Due to low throughput, resolution will scale down automatically and text may look softer; choose High Clarity or Smooth mode above based on your task."
        ),
        "diag.dev_perm_missing_title": Entry(zhHans: "对方电脑缺少屏幕录制或辅助控制权限！", zhHant: "對方電腦缺少螢幕錄製或輔助控制權限！", en: "Remote Host Is Missing Screen or Input Permissions!"),
        "diag.dev_perm_missing_desc": Entry(
            zhHans: "对方电脑的系统权限未开齐，会导致连接后黑屏、看不到窗口或鼠标点不动，请先在对方电脑的 OpenUU「安全与画质」页点击授权。",
            zhHant: "對方電腦的系統權限未開齊，會導致連線後黑畫面、看不到視窗或滑鼠點不動，請先在對方電腦的 OpenUU「安全與畫質」頁點擊授權。",
            en: "Missing macOS Screen Recording or Accessibility permissions on the remote host will cause black screens or unresponsive clicks. Grant them in the host's Settings."
        ),
        "diag.dev_slow_decode_title": Entry(zhHans: "本机显卡解码耗时偏高（平均 %@ ms/帧）", zhHant: "本機顯卡解碼耗時偏高（平均 %@ ms/幀）", en: "High Local Video Decode Time (%@ ms/frame)"),
        "diag.dev_slow_decode_desc": Entry(
            zhHans: "你手上这台电脑解码当前高分辨率画面有些吃力，也会引起掉帧不跟手，建议点上方「抗卡顿流畅模式」降低解码负担。",
            zhHant: "你手上這台電腦解碼目前高解析度畫面有些吃力，也會引起掉幀不跟手，建議點上方「抗卡頓流暢模式」降低解碼負擔。",
            en: "Your local machine is spending significant time decoding high-res frames; switching to Smooth Anti-Lag Mode lowers resolution and relieves GPU load."
        ),
        "diag.dev_good_title": Entry(zhHans: "双端权限与硬件编解码正常（被控端上限 %d 帧）", zhHant: "雙端權限與硬體編解碼正常（被控端上限 %d 幀）", en: "Permissions & Hardware Codecs Healthy (Host Cap %d FPS)"),
        "diag.dev_good_desc": Entry(
            zhHans: "被控端抓屏与控制权限齐全，本机硬件解码耗时健康，电脑性能不是瓶颈。",
            zhHant: "被控端抓屏與控制權限齊全，本機硬體解碼耗時健康，電腦效能不是瓶頸。",
            en: "Remote capture/input permissions are ready and local hardware decoding is fast — neither computer is bottlenecking the session."
        ),
        "diag.dev_legacy_host_title": Entry(
            zhHans: "本机硬件解码就绪（对方 OpenUU 版本较旧）",
            zhHant: "本機硬體解碼就緒（對方 OpenUU 版本較舊）",
            en: "Local Hardware Decoder Ready (Remote Host on Older Version)"
        ),
        "diag.dev_legacy_host_desc": Entry(
            zhHans: "对方设备尚未升级至含深度体检探针的版本，暂无法在未连接时读取对方带宽兆数与系统权限；升级对方 OpenUU 后可查看完整实测数据。",
            zhHant: "對方裝置尚未升級至含深度體檢探針的版本，暫無法在未連線時讀取對方頻寬兆數與系統權限；升級對方 OpenUU 後可檢視完整實測數據。",
            en: "The remote host is running an older OpenUU build without deep probe telemetry; updating OpenUU on the remote host unlocks exact Mbps & permission checks."
        ),
        "diag.hero_perm_title": Entry(zhHans: "查出问题：对方电脑还没开齐系统权限", zhHant: "查出問題：對方電腦還沒開齊系統權限", en: "Issue Found: Remote Host Needs OS Permissions"),
        "diag.hero_missed_lan_title": Entry(zhHans: "查出原因：同处一个局域网却绕了外网中转", zhHant: "查出原因：同處一個區域網路卻繞了外網中轉", en: "Root Cause: Same LAN Yet Routed Over WAN Relay"),
        "diag.hero_jitter_title": Entry(zhHans: "找到卡顿原因：网络存在间歇性抖动或丢包", zhHant: "找到卡頓原因：網路存在間歇性抖動或掉包", en: "Lag Cause Found: Network Jitter Spikes / Packet Loss"),
        "diag.hero_blur_title": Entry(zhHans: "找到变糊原因：系统为保流畅自动降低了画面分辨率", zhHant: "找到變糊原因：系統為保流暢自動降低了畫面解析度", en: "Blur Cause Found: Adaptive Resolution Downscaling Active"),
        "diag.hero_relay_title": Entry(zhHans: "当前走了中转服务器，网速受限可能影响清晰度", zhHant: "目前走了中轉伺服器，網速受限可能影響清晰度", en: "Routed via Relay — Bandwidth May Limit Peak Clarity"),
        "diag.hero_high_rtt_title": Entry(zhHans: "链路通畅，但跨网物理延迟偏高", zhHant: "鏈路通暢，但跨網物理延遲偏高", en: "Link Stable, But Cross-Network Latency Is Elevated"),
        "diag.hero_excellent_title": Entry(zhHans: "体检满分：直连通道极佳，可畅享高清丝滑远控！", zhHant: "體檢滿分：直連通道極佳，可暢享高清絲滑遠控！", en: "All Clear: Direct High-Speed Link Ready for Crisp 60 FPS!"),
        "diag.hero_excellent_desc": Entry(
            zhHans: "连接通道、延迟稳定性、可用带宽与双端硬件均处于理想状态，不管是写代码看小字还是高频操作都能满血运行。",
            zhHant: "連線通道、延遲穩定性、可用頻寬與雙端硬體均處於理想狀態，不管是寫程式碼看小字還是高頻操作都能滿血執行。",
            en: "Routing, latency jitter, throughput, and hardware codecs all look great — ideal for both sharp text work and fast interactive control."
        ),
        "diag.tech_toggle": Entry(zhHans: "查看底层专业网络与编解码参数", zhHant: "檢視底層專業網路與編解碼參數", en: "Show Technical Network & Codec Metrics"),
        "diag.tech_protocol": Entry(zhHans: "传输协议与对端:", zhHant: "傳輸協定與對端:", en: "Protocol & Peer:"),
        "diag.tech_rtt_detail": Entry(zhHans: "延迟分布与抖动:", zhHant: "延遲分佈與抖動:", en: "RTT Min/Avg/Max:"),
        "diag.tech_bw_loss": Entry(zhHans: "下行带宽与丢包:", zhHant: "下行頻寬與掉包:", en: "Downlink & Loss:"),
        "diag.tech_local_env": Entry(zhHans: "本机网络环境:", zhHant: "本機網路環境:", en: "Local Net Env:"),
        "diag.tech_live_video": Entry(zhHans: "当前画面流参数:", zhHant: "目前畫面流參數:", en: "Live Video Stream:"),
        "diag.nat_cone": Entry(zhHans: "锥形 NAT（易打洞）", zhHant: "錐形 NAT（易打洞）", en: "Cone NAT (P2P Friendly)"),
        "diag.nat_symmetric": Entry(zhHans: "对称型 NAT4（难打洞）", zhHant: "對稱型 NAT4（難打洞）", en: "Symmetric NAT4 (Strict)"),
        "diag.nat_udp_blocked": Entry(zhHans: "UDP 受限/被拦截", zhHant: "UDP 受限/被攔截", en: "UDP Restricted/Blocked"),
        "diag.nat_unknown": Entry(zhHans: "未测出", zhHant: "未測出", en: "Unknown"),
        "diag.v6_yes": Entry(zhHans: "有公网 IPv6", zhHant: "有公網 IPv6", en: "Public IPv6 Ready"),
        "diag.v6_no": Entry(zhHans: "无公网 IPv6", zhHant: "無公網 IPv6", en: "No Public IPv6"),
        "diag.env_local_badge": Entry(zhHans: "本机：%@ · %@", zhHant: "本機：%@ · %@", en: "Local: %@ · %@"),
        "diag.env_remote_badge": Entry(zhHans: "被控端：%@ · %@", zhHant: "被控端：%@ · %@", en: "Remote: %@ · %@"),
        "diag.v6_note_both_missing": Entry(zhHans: "双方均暂无公网 IPv6", zhHant: "雙方均暫無公網 IPv6", en: "Neither side currently has public IPv6"),
        "diag.v6_note_local_missing": Entry(zhHans: "本机暂无公网 IPv6（被控端已有 IPv6，给本机路由器或热点开启 IPv6 即可秒通直连！）", zhHant: "本機暫無公網 IPv6（被控端已有 IPv6，給本機路由器或熱點開啟 IPv6 即可秒通直連！）", en: "Local side lacks public IPv6 (the remote host already has IPv6 — enabling IPv6 on your local router/hotspot will unlock instant direct P2P!)"),
        "diag.v6_note_remote_missing": Entry(zhHans: "被控端暂无公网 IPv6（本机已有 IPv6，去被控端路由器开启 IPv6 即可秒通直连！）", zhHant: "被控端暫無公網 IPv6（本機已有 IPv6，去被控端路由器開啟 IPv6 即可秒通直連！）", en: "Remote host lacks public IPv6 (your local network already has IPv6 — enabling IPv6 on the remote router will unlock instant direct P2P!)"),
        "diag.punch_v6_blocked_title": Entry(zhHans: "未打通直连：双端都有 IPv6，但路由器防火墙拦截了入站连接", zhHant: "未打通直連：雙端都有 IPv6，但路由器防火牆攔截了入站連線", en: "Direct P2P Blocked: Both Have IPv6, But Router Firewall Dropped Inbound UDP"),
        "diag.punch_v6_blocked_desc": Entry(zhHans: "检测到两边电脑都分到了公网 IPv6 地址，按理可以直接秒连，但握手包被挡在了门外。最常见原因是被控端光猫/路由器的「IPv6 SPI 防火墙」默认拦截外部发起的 UDP 连接，或代理软件劫持了 IPv6。", zhHant: "偵測到兩邊電腦都分到了公網 IPv6 位址，按理可以直接秒連，但交握包被擋在了門外。最常見原因是被控端光貓/路由器的「IPv6 SPI 防火牆」預設攔截外部發起的 UDP 連線，或代理軟體劫持了 IPv6。", en: "Both computers have global IPv6 addresses, yet direct packets were dropped. Usually the remote router/modem's IPv6 SPI firewall blocks inbound UDP 39481–39482, or a local proxy intercepted IPv6."),
        "diag.punch_udp_blocked_title": Entry(zhHans: "未打通直连：防火墙或当前网络封禁了 UDP 打洞探测", zhHant: "未打通直連：防火牆或目前網路封禁了 UDP 打洞探測", en: "Direct P2P Blocked: Firewall or Network Blocked Outbound UDP/STUN"),
        "diag.punch_udp_blocked_desc": Entry(zhHans: "%@，且 STUN 探测发现外部 UDP 映射被拦截（常见于公司/校园网防火墙或严格代理），无法直接穿透，已自动走加密中转保底。", zhHant: "%@，且 STUN 探測發現外部 UDP 映射被攔截（常見於公司/校園網防火牆或嚴格代理），無法直接穿透，已自動走加密中轉保底。", en: "%@, and STUN probing indicates UDP mapping is blocked (common on corporate/campus firewalls or strict VPNs), falling back to HTTPS relay."),
        "diag.punch_both_sym_title": Entry(zhHans: "未打通直连：双端均为「对称型 NAT（NAT4）」，随机端口无法互穿", zhHant: "未打通直連：雙端均為「對稱型 NAT（NAT4）」，隨機連接埠無法互穿", en: "Direct P2P Failed: Both Sides Behind Strict Symmetric NAT (NAT4)"),
        "diag.punch_both_sym_desc": Entry(zhHans: "%@。两边路由器（常见于「光猫拨号+路由器」双层路由、手机热点或运营商大内网）都属于严格的对称型 NAT4，每次发包都会随机换端口，打洞包互相撞不上。", zhHant: "%@。兩邊路由器（常見於「光貓撥號+路由器」雙層路由、手機熱點或電信商大內網）都屬於嚴格的對稱型 NAT4，每次發包都會隨機換連接埠，打洞包互相撞不上。", en: "%@. Both routers (often optical-modem + secondary router double NAT, mobile hotspots, or strict CGNAT) randomize UDP ports per destination, preventing UDP hole-punching."),
        "diag.punch_remote_sym_title": Entry(zhHans: "未打通直连：被控端处于「对称型 NAT（NAT4）/ 双层路由」环境", zhHant: "未打通直連：被控端處於「對稱型 NAT（NAT4）/ 雙層路由」環境", en: "Direct P2P Failed: Remote Host Behind Symmetric NAT (NAT4) / Double Router"),
        "diag.punch_remote_sym_desc": Entry(zhHans: "%@。被控端网络对外端口随目标随机变化（常见于光猫未改桥接 + 二级路由器、企业路由或热点），外部打洞包无法对准它的端口。", zhHant: "%@。被控端網路對外連接埠隨目標隨機變化（常見於光貓未改橋接 + 二級路由器、企業路由或熱點），外部打洞包無法對準它的連接埠。", en: "%@. The remote host's router randomizes external UDP ports (common with unbridged ISP modem + Wi-Fi router double NAT or corporate networks)."),
        "diag.punch_local_sym_title": Entry(zhHans: "未打通直连：本机处于「对称型 NAT（NAT4）/ 双层路由 / 热点」环境", zhHant: "未打通直連：本機處於「對稱型 NAT（NAT4）/ 雙層路由 / 熱點」環境", en: "Direct P2P Failed: Local Network Uses Symmetric NAT (NAT4) / Hotspot"),
        "diag.punch_local_sym_desc": Entry(zhHans: "%@。本机网络对外端口随机变化（常见于手机热点、公司网络或光猫+路由器双层 NAT），且未能通过 IPv6 直连，因此自动退回中转。", zhHant: "%@。本機網路對外連接埠隨機變化（常見於手機熱點、公司網路或光貓+路由器雙層 NAT），且未能透過 IPv6 直連，因此自動退回中轉。", en: "%@. Your local network randomizes external UDP ports (common on mobile hotspots, office Wi-Fi, or double NAT) without end-to-end IPv6."),
        "diag.punch_cgnat_title": Entry(zhHans: "未打通直连：缺少双端 IPv6，且运营商大内网（CGNAT）拦截了穿透", zhHant: "未打通直連：缺少雙端 IPv6，且電信商大內網（CGNAT）攔截了穿透", en: "Direct P2P Failed: Missing End-to-End IPv6 & Blocked by ISP CGNAT"),
        "diag.punch_cgnat_desc": Entry(zhHans: "%@。双方宽带均处于运营商多层内网后面，路由器未能放行外部 UDP 穿透包，建议参照下方指南开启 IPv6 或 UPnP。", zhHant: "%@。雙方寬頻均處於電信商多層內網後面，路由器未能放行外部 UDP 穿透包，建議參照下方指南開啟 IPv6 或 UPnP。", en: "%@. Both networks sit behind ISP CGNAT / strict router firewalls that dropped incoming UDP hole-punch packets. Enable IPv6 or UPnP below."),
        "diag.proxy_relay_detour_note": Entry(zhHans: "另外检测到本机开着代理软件（%@）：若未把 OpenUU 域名设为直连（DIRECT），中转流量会绕道海外代理节点导致延迟翻倍！", zhHant: "另外偵測到本機開著代理軟體（%@）：若未把 OpenUU 網域設為直連（DIRECT），中轉流量會繞道海外代理節點導致延遲翻倍！", en: "Also detected an active local proxy (%@): if OpenUU domains aren't set to DIRECT, relay traffic detours through overseas proxy nodes and inflates latency!"),
        "diag.guide_section_title": Entry(zhHans: "直连打洞提速与代理分流指南", zhHant: "直連打洞提速與代理分流指南", en: "Direct P2P Router Setup & Proxy Bypass Guide"),
        "diag.guide_toggle_hint": Entry(zhHans: "查看路由器开启直连（IPv6 / UPnP / NAT1）与代理直连分流教程（含 AI 智能体提示词）", zhHant: "檢視路由器開啟直連（IPv6 / UPnP / NAT1）與代理直連分流教學（含 AI 智能體提示詞）", en: "Show Router P2P Guide (IPv6 / UPnP / NAT1) & Proxy Direct Rules (with AI Agent Prompts)"),
        "diag.router_card_title": Entry(zhHans: "路由器开启直连指南（告别中转绕路）", zhHant: "路由器開啟直連指南（告別中轉繞路）", en: "Router Setup for Direct P2P (Bypass Relay Caps)"),
        "diag.router_card_sub": Entry(zhHans: "只需打通双端 IPv6，或改善任意一端路由器 NAT，就能从几百毫秒降到几毫秒至几十毫秒直连：", zhHant: "只需打通雙端 IPv6，或改善任意一端路由器 NAT，就能從幾百毫秒降到幾毫秒至幾十毫秒直連：", en: "Enabling end-to-end IPv6 or relaxing NAT on either router unlocks full-speed direct P2P:"),
        "diag.router_tip_1": Entry(zhHans: "1. 开启路由器与光猫 IPv6（最推荐、免公网 IPv4）：进入路由器后台打开 IPv6（选 Native / 原生模式）；若双端已有 IPv6 仍走中转，请关闭被控端路由器的「IPv6 防火墙 / SPI 防火墙」或放行 UDP 39481–39482 入站。", zhHant: "1. 開啟路由器與光貓 IPv6（最推薦、免公網 IPv4）：進入路由器後台打開 IPv6（選 Native / 原生模式）；若雙端已有 IPv6 仍走中轉，請關閉被控端路由器的「IPv6 防火牆 / SPI 防火牆」或放行 UDP 39481–39482 入站。", en: "1. Enable Native IPv6 (Easiest, no public IPv4 needed): Turn on IPv6 on both routers. If both sides already have IPv6 yet still use Relay, disable the remote router's strict \"IPv6 SPI Firewall\" or allow inbound UDP 39481–39482."),
        "diag.router_tip_2": Entry(zhHans: "2. 开启 UPnP 自动映射：在被控端路由器「高级设置 / 端口转发」里打开 UPnP，OpenUU 会自动向路由器申请直连端口。", zhHant: "2. 開啟 UPnP 自動映射：在被控端路由器「進階設定 / 連接埠轉發」裡打開 UPnP，OpenUU 會自動向路由器申請直連連接埠。", en: "2. Enable UPnP: Turn on UPnP in the remote router's Advanced / Port Forwarding settings so OpenUU can automatically map its UDP port."),
        "diag.router_tip_3": Entry(zhHans: "3. 光猫改桥接 + 开启全锥形 NAT（NAT1）：若家里是「光猫拨号 + 路由器」两层路由，双重 NAT 极易打洞失败；把光猫改桥接由路由器拨号，并开启「全锥形 NAT / Full Cone NAT1」成功率最高。", zhHant: "3. 光貓改橋接 + 開啟全錐形 NAT（NAT1）：若家裡是「光貓撥號 + 路由器」兩層路由，雙重 NAT 極易打洞失敗；把光貓改橋接由路由器撥號，並開啟「全錐形 NAT / Full Cone NAT1」成功率最高。", en: "3. Bridge ISP Modem & Enable Full Cone NAT (NAT1): Double NAT (ISP modem + Wi-Fi router both routing) breaks hole-punching. Put the ISP modem in Bridge Mode and enable Full Cone NAT / NAT1 on your router."),
        "diag.router_tip_4": Entry(zhHans: "4. 端口转发或 DMZ（有公网 IPv4 时）：在被控端路由器将外部 UDP 39481 与 UDP 39482 转发到被控电脑内网 IP（比整机开 DMZ 更安全；若图省事也可对该内网 IP 开启 DMZ）。", zhHant: "4. 連接埠轉發或 DMZ（有公網 IPv4 時）：在被控端路由器將外部 UDP 39481 與 UDP 39482 轉發到被控電腦內網 IP（比整機開 DMZ 更安全；若圖省事也可對該內網 IP 開啟 DMZ）。", en: "4. Port Forwarding or DMZ (if you have public IPv4): Forward external UDP 39481 & UDP 39482 to the remote computer's LAN IP (safer than full DMZ, though DMZ also works)."),
        "diag.btn_copy_router_ai": Entry(zhHans: "复制路由器 AI 提示词", zhHant: "複製路由器 AI 提示詞", en: "Copy Router AI Agent Prompt"),
        "diag.router_ai_hint": Entry(zhHans: "复制后粘贴给 AI 智能体（如 ChatGPT、Claude、豆包、WorkBuddy 等），附上光猫/路由器型号或后台截图即可让它带你配置（桌面 Agent 也可直接协助排查网关与后台设置）", zhHant: "複製後貼給 AI 智能體（如 ChatGPT、Claude、豆包、WorkBuddy 等），附上光貓/路由器型號或後台截圖即可讓它帶你設定（桌面 Agent 也可直接協助排查閘道與後台設定）", en: "Paste into an AI Agent (ChatGPT, Claude, Doubao, WorkBuddy, etc.) with your modem/router model or admin screenshot — desktop agents can also inspect local gateway/UPnP state directly."),
        "diag.proxy_card_title": Entry(zhHans: "代理软件直连分流指南（避免劫持打洞与绕道海外）", zhHant: "代理軟體直連分流指南（避免劫持打洞與繞道海外）", en: "Proxy / VPN Direct-Routing Guide (Bypass TUN & Overseas Detours)"),
        "diag.proxy_detected_badge": Entry(zhHans: "检测到本机代理/TUN：%@", zhHant: "偵測到本機代理/TUN：%@", en: "Active Local Proxy/TUN: %@"),
        "diag.review_direct_interface": Entry(zhHans: "查看物理网卡直连设置", zhHant: "查看實體網卡直連設定", en: "Review direct P2P settings"),
        "diag.proxy_card_desc": Entry(
            zhHans: "如果仍需手动分流，可参考下方规则，让 OpenUU 的寻址、打洞和中继流量走直连。",
            zhHant: "如果仍需手動分流，可參考下方規則，讓 OpenUU 的尋址、打洞和中繼流量走直連。",
            en: "If you still need manual proxy rules, use the example below to route OpenUU signaling, hole punching and relay traffic directly."
        ),
        "diag.btn_copy_proxy_rules": Entry(zhHans: "复制直连规则片段", zhHant: "複製直連規則片段", en: "Copy Direct Rules"),
        "diag.btn_copy_proxy_ai": Entry(zhHans: "复制代理分流 AI 提示词", zhHant: "複製代理分流 AI 提示詞", en: "Copy Proxy AI Agent Prompt"),
        "diag.proxy_ai_hint": Entry(zhHans: "复制后粘贴给 AI 智能体（如 WorkBuddy、Claude、ChatGPT、豆包等）：本地桌面 Agent 可自动帮你定位并修改代理配置文件，对话式 AI 也会给出傻瓜式步骤与现成规则", zhHant: "複製後貼給 AI 智能體（如 WorkBuddy、Claude、ChatGPT、豆包等）：本機桌面 Agent 可自動幫你定位並修改代理設定檔，對話式 AI 也會給出步驟與現成規則", en: "Paste into an AI Agent (WorkBuddy, Claude, ChatGPT, Doubao, etc.): a desktop agent can automatically locate and update your proxy config file, or guide you step by step."),
        "diag.router_ai_prompt_tpl": Entry(zhHans: "我正在优化远程桌面软件 OpenUU 的网络连接，希望打通 P2P 直连（不再走中转服务器）。\n当前链路检测结果：\n- 控制端网络：%@\n- 被控端系统（%@）网络：%@\n- 打洞未通原因：%@\n- OpenUU 直连与打洞所需端口：UDP 39481（直连 QUIC）与 UDP 39482（WAN P2P 打洞）\n\n请协助我完成配置：\n- 如果你是具备本机/浏览器操作能力的 AI Agent（如 WorkBuddy / Claude 等）：请先帮我检查本机网卡公网 IPv6、默认网关地址与 UPnP 状态，或在我打开路由器管理后台后直接协助定位相关设置项。\n- 如果你是对话式 AI（如 ChatGPT / 豆包等）：请结合我接下来提供的光猫/路由器品牌型号（或后台截图），用小白能看懂的步骤一步步教我：\n  1. 如何开启原生 IPv6，并关闭过严的 IPv6 SPI 入站防火墙（或放行 UDP 39481–39482 入站）；\n  2. 如何开启 UPnP，以及路由器里是否有「全锥形 NAT（Full Cone / NAT1）」开关；\n  3. 如何排查「光猫+路由器」双层 NAT（改光猫桥接），或在有公网 IPv4 时配置 UDP 39481–39482 端口映射 / DMZ。", zhHant: "我正在最佳化遠端桌面軟體 OpenUU 的網路連線，希望打通 P2P 直連（不再走中轉伺服器）。\n目前鏈路檢測結果：\n- 控制端網路：%@\n- 被控端系統（%@）網路：%@\n- 打洞未通原因：%@\n- OpenUU 直連與打洞所需連接埠：UDP 39481（直連 QUIC）與 UDP 39482（WAN P2P 打洞）\n\n請協助我完成設定：\n- 如果你是具備本機/瀏覽器操作能力的 AI Agent（如 WorkBuddy / Claude 等）：請先幫我檢查本機網卡公網 IPv6、預設閘道位址與 UPnP 狀態，或在我開啟路由器管理後台後直接協助定位相關設定項。\n- 如果你是對話式 AI（如 ChatGPT / 豆包等）：請結合我接下來提供的光貓/路由器品牌型號（或後台截圖），用新手能看懂的步驟一步步教我：\n  1. 如何開啟原生 IPv6，並關閉過嚴的 IPv6 SPI 入站防火牆（或放行 UDP 39481–39482 入站）；\n  2. 如何開啟 UPnP，以及路由器裡是否有「全錐形 NAT（Full Cone / NAT1）」開關；\n  3. 如何排查「光貓+路由器」雙層 NAT（改光貓橋接），或在有公網 IPv4 時設定 UDP 39481–39482 連接埠轉發 / DMZ。", en: "I want to optimize my OpenUU remote desktop connection to achieve direct P2P instead of falling back to a relay server.\nLink Check Diagnostics:\n- Local client network: %@\n- Remote host (%@) network: %@\n- Hole-punching failure cause: %@\n- OpenUU ports: UDP 39481 (Direct QUIC) and UDP 39482 (WAN P2P Hole-Punching)\n\nPlease help me configure this:\n- If you are a desktop/browser AI Agent (e.g. WorkBuddy, Claude, Cursor, Antigravity): first inspect my local IPv6 address, default gateway, and UPnP state, or help locate the exact settings once I open my router admin page.\n- If you are a conversational AI assistant (e.g. ChatGPT, Doubao): based on the modem/router model or screenshot I share next, walk me step by step through:\n  1. Enabling native IPv6 and allowing inbound UDP 39481–39482 through the IPv6 SPI firewall;\n  2. Enabling UPnP and Full Cone NAT (NAT1) if available;\n  3. Resolving Double NAT (ISP modem bridge mode) or forwarding UDP 39481–39482 / DMZ on public IPv4."),
        "diag.proxy_ai_prompt_tpl": Entry(zhHans: "我在 %@ 电脑上使用远程控制软件 OpenUU，同时开着代理软件（检测状态：%@），导致 P2P UDP 打洞受阻或中转流量绕道海外代理节点。\n需要将以下 OpenUU 相关流量全部设为「直连（DIRECT）」，且不被 TUN 虚拟网卡或 Fake-IP 劫持：\n- 直连进程名：%@\n- 直连专属域名：%@\n- 直连 STUN 打洞域名：%@\n- 涉及直连 UDP 端口：39481, 39482\n\n请协助我完成分流配置：\n- 如果你是具备本机文件操作能力的桌面 AI Agent（如 WorkBuddy / Claude / Cursor / Antigravity 等）：请先帮我检测本机正在运行的代理客户端（如 Clash Verge、Mihomo Party、Surge、Sing-box、v2rayN 等）及其配置文件路径，先备份原配置，再直接把上述进程与域名加入 DIRECT 直连规则及 TUN Fake-IP 绕过列表，并提示我重载生效。\n- 如果你是对话式 AI（如 ChatGPT / 豆包等）：请根据我接下来告知的代理软件名称或贴出的配置，给出具体的界面点击步骤与可直接复制粘贴的规则代码。", zhHant: "我在 %@ 電腦上使用遠端控制軟體 OpenUU，同時開著代理軟體（偵測狀態：%@），導致 P2P UDP 打洞受阻或中轉流量繞道海外代理節點。\n需要將以下 OpenUU 相關流量全部設為「直連（DIRECT）」，且不被 TUN 虛擬網卡或 Fake-IP 劫持：\n- 直連處理程序名稱：%@\n- 直連專屬網域：%@\n- 直連 STUN 打洞網域：%@\n- 涉及直連 UDP 連接埠：39481, 39482\n\n請協助我完成分流設定：\n- 如果你是具備本機檔案操作能力的桌面 AI Agent（如 WorkBuddy / Claude / Cursor / Antigravity 等）：請先幫我偵測本機正在執行的代理用戶端（如 Clash Verge、Mihomo Party、Surge、Sing-box、v2rayN 等）及其設定檔路徑，先備份原設定，再直接把上述處理程序與網域加入 DIRECT 直連規則及 TUN Fake-IP 繞過清單，並提示我重載生效。\n- 如果你是對話式 AI（如 ChatGPT / 豆包等）：請根據我接下來告知的代理軟體名稱或貼出的設定，給出具體的介面點擊步驟與可直接複製貼上的規則程式碼。", en: "I am running the OpenUU remote desktop app on %@ alongside a proxy/VPN client (detected: %@), which blocks UDP P2P hole-punching or detours relay traffic through overseas proxy nodes.\nAll OpenUU traffic below should be routed via DIRECT and excluded from TUN Fake-IP interception:\n- Process names for DIRECT: %@\n- Domains for DIRECT: %@\n- STUN domains for DIRECT: %@\n- Direct UDP ports: 39481, 39482\n\nPlease help configure this:\n- If you are a desktop AI Agent with local file access (e.g. WorkBuddy, Claude, Cursor, Antigravity): detect which proxy client (Clash Verge, Mihomo, Surge, Sing-box, v2rayN, etc.) is installed/running, back up the active profile/mixin config, add these DIRECT and Fake-IP bypass rules directly, and help reload the config.\n- If you are a conversational AI assistant (e.g. ChatGPT, Doubao): ask which proxy app I use (or read the config I paste next) and give clear GUI steps plus ready-to-paste rules."),
        "community.join_group": Entry(zhHans: "加入群聊", zhHant: "加入群組", en: "Community"),
        "community.announcements": Entry(zhHans: "公告", zhHant: "公告", en: "Notices"),
        "community.join_group_title": Entry(zhHans: "加入官方交流群", zhHant: "加入官方社群", en: "Join OpenUU Community"),
        "community.join_group_sub": Entry(zhHans: "交流使用心得、反馈问题与获取最新动态", zhHant: "交流使用心得、回報問題與取得最新動態", en: "Get support, share feedback, and stay up to date"),
        "community.announcements_title": Entry(zhHans: "官方公告", zhHant: "官方公告", en: "Announcements"),
        "community.announcements_sub": Entry(zhHans: "最新动态与历史公告记录", zhHant: "最新動態與歷史公告紀錄", en: "Latest updates and announcement history"),
        "community.history_list": Entry(zhHans: "历史公告", zhHant: "歷史公告", en: "History"),
        "community.latest_badge": Entry(zhHans: "最新", zhHant: "最新", en: "NEW"),
        "community.mark_all_read": Entry(zhHans: "全部已读", zhHant: "全部已讀", en: "Mark All Read"),
        "community.refresh": Entry(zhHans: "刷新", zhHant: "重新整理", en: "Refresh"),
        "community.loading": Entry(zhHans: "正在加载...", zhHant: "正在載入...", en: "Loading..."),
        "community.group_empty": Entry(zhHans: "暂无可用群聊信息，请稍后刷新重试", zhHant: "暫無可用群組資訊，請稍後重新整理重試", en: "No community groups available right now. Try refreshing."),
        "community.announcements_empty": Entry(zhHans: "暂无公告", zhHant: "暫無公告", en: "No announcements yet."),
        "community.image_unavailable": Entry(zhHans: "图片暂未上传或加载失败", zhHant: "圖片暫未上傳或載入失敗", en: "Image unavailable"),
        "community.copied": Entry(zhHans: "已复制", zhHant: "已複製", en: "Copied"),
        "community.open_link": Entry(zhHans: "打开链接", zhHant: "開啟連結", en: "Open Link"),
        "settings.scheme_virtual_lan_only_hint": Entry(zhHans: "仅在物理局域网直连被控时生效；跨网远控时将自动回退为主屏模式。", zhHant: "僅在實體區域網路直連被控時生效；跨網遠控時將自動退回主螢幕模式。", en: "Active only on direct physical LAN connections; remote WAN sessions automatically fall back to Main Display mode."),
        "settings.scheme_virtual_wan_fallback_hint": Entry(zhHans: "当前为非物理局域网连接，已自动回退为主屏模式（方案C仅支持局域网直连）。", zhHant: "目前為非實體區域網路連線，已自動退回主螢幕模式（方案C僅支援區域網路直連）。", en: "Current session is outside physical LAN — automatically fell back to Main Display mode (Mode C is LAN-only)."),
        "log.virtual_display_lan_only_fallback": Entry(zhHans: "[被控端] 当前为非物理局域网连接，已自动回退为主屏模式（方案C仅限局域网）", zhHant: "[被控端] 目前為非實體區域網路連線，已自動退回主螢幕模式（方案C僅限區域網路）", en: "[Host] Non-LAN session detected; fell back to Main Display mode (Mode C is LAN-only)"),
        "log.virtual_display_armed_lan_only": Entry(zhHans: "[被控端] 已选择方案C（将在物理局域网直连被控时自动启用）", zhHant: "[被控端] 已選擇方案C（將在實體區域網路直連被控時自動啟用）", en: "[Host] Mode C selected (will activate automatically on direct physical LAN connections)"),
        "proxy.phone_screen_off_tip": Entry(zhHans: "熄灭被控手机屏幕（局域网省电防烧屏）", zhHant: "熄滅被控手機螢幕（區域網路省電防烙印）", en: "Turn Off Phone Screen (LAN Power Saving)"),
        "proxy.phone_screen_wake_tip": Entry(zhHans: "被控手机已熄屏 · 点击恢复亮屏", zhHant: "被控手機已熄屏 · 點擊恢復亮屏", en: "Phone Screen Is Off · Click to Wake"),
        "proxy.phone_screen_off_lan_only_tip": Entry(zhHans: "手机熄屏仅支持物理局域网直连", zhHant: "手機熄屏僅支援實體區域網路直連", en: "Phone Screen-Off Is Available on Physical LAN Only"),
        "proxy.phone_screen_off_disabled_host_tip": Entry(zhHans: "请先在被控手机端开启「局域网被控允许熄屏」", zhHant: "請先在被控手機端開啟「區域網路被控允許熄屏」", en: "Enable \"Allow Screen-Off on LAN\" on the Phone First"),
    ]
}
