using System.Globalization;
using System.Windows;

namespace OpenUU.Shared;

public enum AppLanguage
{
    System = 0,
    ZhHans = 1,
    ZhHant = 2,
    En = 3,
    Ja = 4,
    Ko = 5,
    De = 6,
    Es = 7,
    Fr = 8,
    PtBr = 9,
    Ru = 10
}

public enum ResolvedLanguage
{
    ZhHans = 0,
    ZhHant = 1,
    En = 2,
    Ja = 3,
    Ko = 4,
    De = 5,
    Es = 6,
    Fr = 7,
    PtBr = 8,
    Ru = 9
}

public static class AppLanguageExtensions
{
    public static string ToCode(this AppLanguage lang) => lang switch
    {
        AppLanguage.ZhHans => "zh-Hans",
        AppLanguage.ZhHant => "zh-Hant",
        AppLanguage.En => "en",
        AppLanguage.Ja => "ja",
        AppLanguage.Ko => "ko",
        AppLanguage.De => "de",
        AppLanguage.Es => "es",
        AppLanguage.Fr => "fr",
        AppLanguage.PtBr => "pt-BR",
        AppLanguage.Ru => "ru",
        _ => "system"
    };

    public static string GetDisplayName(this AppLanguage lang) => lang switch
    {
        AppLanguage.ZhHans => "简体中文",
        AppLanguage.ZhHant => "繁體中文",
        AppLanguage.En => "English",
        AppLanguage.Ja => "日本語",
        AppLanguage.Ko => "한국어",
        AppLanguage.De => "Deutsch",
        AppLanguage.Es => "Español",
        AppLanguage.Fr => "Français",
        AppLanguage.PtBr => "Português (Brasil)",
        AppLanguage.Ru => "Русский",
        _ => L10n.T("lang.follow_system")
    };

    public static AppLanguage FromCode(string? raw) => (raw ?? "").Trim().ToLowerInvariant().Replace('_', '-') switch
    {
        "zh-hans" or "zh-cn" or "zh-sg" => AppLanguage.ZhHans,
        "zh-hant" or "zh-tw" or "zh-hk" or "zh-mo" => AppLanguage.ZhHant,
        "en" or "en-us" or "en-gb" => AppLanguage.En,
        "ja" or "ja-jp" => AppLanguage.Ja,
        "ko" or "ko-kr" => AppLanguage.Ko,
        "de" or "de-de" or "de-at" or "de-ch" => AppLanguage.De,
        "es" or "es-es" or "es-mx" or "es-419" => AppLanguage.Es,
        "fr" or "fr-fr" or "fr-ca" => AppLanguage.Fr,
        "pt" or "pt-br" or "pt-pt" => AppLanguage.PtBr,
        "ru" or "ru-ru" => AppLanguage.Ru,
        _ => AppLanguage.System
    };
}

public static class L10n
{
    private static readonly object SyncLock = new();
    private static AppLanguage _selection = AppLanguage.System;
    private static ResolvedLanguage _current = ResolveSystemLanguage();
    private static ResourceDictionary? _activeResourceDict;

    public static AppLanguage Selection
    {
        get { lock (SyncLock) return _selection; }
    }

    public static ResolvedLanguage Current
    {
        get { lock (SyncLock) return _current; }
    }

    public static event Action? LanguageChanged;

    public static ResolvedLanguage ResolveSystemLanguage()
    {
        var ui = CultureInfo.CurrentUICulture;
        string name = (ui.Name ?? "").ToLowerInvariant().Replace('_', '-');
        if (name.StartsWith("zh", StringComparison.Ordinal))
        {
            if (name.Contains("hant", StringComparison.Ordinal) ||
                name.Contains("-tw", StringComparison.Ordinal) ||
                name.Contains("-hk", StringComparison.Ordinal) ||
                name.Contains("-mo", StringComparison.Ordinal))
            {
                return ResolvedLanguage.ZhHant;
            }
            return ResolvedLanguage.ZhHans;
        }
        if (name.StartsWith("ja", StringComparison.Ordinal)) return ResolvedLanguage.Ja;
        if (name.StartsWith("ko", StringComparison.Ordinal)) return ResolvedLanguage.Ko;
        if (name.StartsWith("de", StringComparison.Ordinal)) return ResolvedLanguage.De;
        if (name.StartsWith("es", StringComparison.Ordinal)) return ResolvedLanguage.Es;
        if (name.StartsWith("fr", StringComparison.Ordinal)) return ResolvedLanguage.Fr;
        if (name.StartsWith("pt", StringComparison.Ordinal)) return ResolvedLanguage.PtBr;
        if (name.StartsWith("ru", StringComparison.Ordinal)) return ResolvedLanguage.Ru;
        return ResolvedLanguage.En;
    }

    public static ResolvedLanguage Resolve(AppLanguage selection) => selection switch
    {
        AppLanguage.ZhHans => ResolvedLanguage.ZhHans,
        AppLanguage.ZhHant => ResolvedLanguage.ZhHant,
        AppLanguage.En => ResolvedLanguage.En,
        AppLanguage.Ja => ResolvedLanguage.Ja,
        AppLanguage.Ko => ResolvedLanguage.Ko,
        AppLanguage.De => ResolvedLanguage.De,
        AppLanguage.Es => ResolvedLanguage.Es,
        AppLanguage.Fr => ResolvedLanguage.Fr,
        AppLanguage.PtBr => ResolvedLanguage.PtBr,
        AppLanguage.Ru => ResolvedLanguage.Ru,
        _ => ResolveSystemLanguage()
    };

    private static Dictionary<string, string>? GetExtraTable(ResolvedLanguage lang) => lang switch
    {
        ResolvedLanguage.Ja => L10nStrings_ja.Map,
        ResolvedLanguage.Ko => L10nStrings_ko.Map,
        ResolvedLanguage.De => L10nStrings_de.Map,
        ResolvedLanguage.Es => L10nStrings_es.Map,
        ResolvedLanguage.Fr => L10nStrings_fr.Map,
        ResolvedLanguage.PtBr => L10nStrings_ptBR.Map,
        ResolvedLanguage.Ru => L10nStrings_ru.Map,
        _ => null
    };

    public static void Initialize(string? savedCode)
    {
        var sel = AppLanguageExtensions.FromCode(savedCode);
        lock (SyncLock)
        {
            _selection = sel;
            _current = Resolve(sel);
        }
        ApplyToApplicationResources();
    }

    public static void SetSelection(AppLanguage lang)
    {
        bool changed;
        lock (SyncLock)
        {
            var nextResolved = Resolve(lang);
            changed = _selection != lang || _current != nextResolved;
            _selection = lang;
            _current = nextResolved;
        }
        ApplyToApplicationResources();
        if (changed)
            LanguageChanged?.Invoke();
    }

    public static void ApplyToApplicationResources()
    {
        var app = System.Windows.Application.Current;
        if (app == null) return;

        void DoApply()
        {
            var dict = new ResourceDictionary();
            var lang = Current;
            var extra = GetExtraTable(lang);
            foreach (var kv in Strings)
            {
                string val = extra != null && extra.TryGetValue(kv.Key, out var extraVal)
                    ? extraVal
                    : lang switch
                    {
                        ResolvedLanguage.ZhHans => kv.Value.ZhHans,
                        ResolvedLanguage.ZhHant => kv.Value.ZhHant,
                        _ => kv.Value.En
                    };
                dict["L_" + kv.Key.Replace('.', '_')] = val;
            }

            var merged = app.Resources.MergedDictionaries;
            if (_activeResourceDict != null)
                merged.Remove(_activeResourceDict);
            merged.Add(dict);
            _activeResourceDict = dict;
        }

        if (app.Dispatcher.CheckAccess())
            DoApply();
        else
            app.Dispatcher.Invoke(DoApply);
    }

    public static string T(string key)
    {
        var lang = Current;
        var extra = GetExtraTable(lang);
        if (extra != null && extra.TryGetValue(key, out var extraVal))
            return extraVal;
        if (!Strings.TryGetValue(key, out var entry))
            return key;
        return lang switch
        {
            ResolvedLanguage.ZhHans => entry.ZhHans,
            ResolvedLanguage.ZhHant => entry.ZhHant,
            _ => entry.En
        };
    }

    public static string F(string key, params object[] args)
    {
        string tpl = T(key);
        if (args.Length == 0) return tpl;
        try
        {
            return string.Format(CultureInfo.InvariantCulture, tpl, args);
        }
        catch
        {
            return tpl;
        }
    }

    public static string DisplayGroupTag(string canonical) => canonical switch
    {
        "常用" => T("group.frequent"),
        "办公" => T("group.work"),
        "家里" => T("group.home"),
        "服务器" => T("group.server"),
        _ => canonical
    };

    public static string CanonicalGroupTag(string display)
    {
        string trimmed = (display ?? "").Trim();
        if (string.IsNullOrEmpty(trimmed)) return "常用";
        if (trimmed is "常用" or "Frequent" or "よく使う" or "자주 사용" or "Häufig" or "Frecuentes" or "Fréquents" or "Frequentes" or "Частые") return "常用";
        if (trimmed is "办公" or "辦公" or "Work" or "仕事" or "업무" or "Büro" or "Trabajo" or "Bureau" or "Trabalho" or "Работа") return "办公";
        if (trimmed is "家里" or "家裡" or "Home" or "自宅" or "집" or "Zuhause" or "Casa" or "Maison" or "Дом") return "家里";
        if (trimmed is "服务器" or "伺服器" or "Server" or "サーバー" or "서버" or "Servidor" or "Serveur" or "Сервер") return "服务器";
        return trimmed;
    }

    public static bool IsIdleReadyText(string? text)
        => text is "就绪" or "就緒" or "Ready" or "準備完了" or "준비됨" or "Bereit" or "Listo" or "Prêt" or "Pronto" or "Готово";

    private static readonly Dictionary<string, string> CoreExactKeyMap = new(StringComparer.Ordinal)
    {
        ["未启动"] = "core.exact.not_started",
        ["已停止"] = "core.exact.stopped",
        ["正在连接跨网打洞/中继网络..."] = "core.exact.connecting_wan",
        ["跨网就绪（寻址服务 + 中继在线）"] = "core.exact.wan_ready",
        ["寻址服务已注册（直连 IPv6/UDP 就绪）"] = "core.exact.coord_ready",
        ["跨网中继已就绪（未配寻址服，可复制连接串跨网直连）"] = "core.exact.relay_only",
        ["局域网 / IPv6 直连就绪"] = "core.exact.lan_ready",
        ["局域网直连未响应，正在自动切换跨网穿透通道..."] = "core.exact.lan_timeout",
        ["正在解析跨网连接串并提取候选路由..."] = "core.exact.parse_ticket",
        ["寻址服务未命中，正在使用本地缓存地址尝试重连..."] = "core.exact.coord_miss",
        ["未配置 9 位设备码寻址服务地址：请在「网络与日志」点击「使用公共服务域名」，或直接粘贴被控端复制的 openuu:// 跨网连接串"] = "core.exact.no_coord_desktop",
        ["正在准备对端公钥直连与加密中继路由..."] = "core.exact.prep_routes",
        ["正在初始化本机打洞组件并探测本地 NAT 公网映射..."] = "core.exact.init_nat",
        ["连接超时：双方中继或直连 UDP 不可达"] = "core.exact.timeout_udp",
        ["原连接串可能已变更，正在向寻址服务查询最新地址..."] = "core.exact.ticket_stale",
        ["已获取最新在线地址，正在初始化第 2 次穿透重连..."] = "core.exact.retry_2nd",
        ["检测到本机网络通道可能已失效，正在重建打洞组件并自动重试..."] = "core.exact.rebuild_net",
        ["重试连接超时（22s）：请检查双方网络/代理或自建中继连通性"] = "core.exact.retry_timeout",
        ["正在通过加密中继节点寻呼远端主机..."] = "core.exact.paging_relay",
        ["正在穿透双端路由器 NAT 防火墙，协商最优低延迟路径..."] = "core.exact.traversing_nat",
        ["直连打洞响应较慢，正在并行等待加密中继通道兜底握手（已用时 6s）..."] = "core.exact.slow_direct_6s",
        ["跨网链路延迟较高，仍在持续重试握手中（已用时 11s）..."] = "core.exact.high_latency_11s",
        ["仍在等待远端主机响应（16s / 22s 超时保护，请确认被控端在线）..."] = "core.exact.waiting_host_16s",
        ["直连握手超时，正在切换跨网穿透重试..."] = "core.exact.direct_timeout_retry",
        ["跨网握手超时：远端主机未响应身份认证"] = "core.exact.wan_handshake_timeout",
        ["连接超时：对方设备离线或中继/UDP 不可达"] = "core.exact.timeout_offline",
        ["握手超时：远端主机未响应身份认证"] = "core.exact.handshake_timeout",
        ["未配置设备码寻址服务器地址 (coord_url)"] = "core.exact.no_coord_url",
        ["未获取到有效的发布版本信息"] = "core.exact.no_valid_release",
        ["未获取到有效的测试版发布信息"] = "core.exact.no_valid_beta",
        ["已最小化"] = "core.exact.win_minimized",
        ["全屏"] = "core.exact.win_fullscreen",
        ["其他桌面"] = "core.exact.win_other_space",
        ["虚拟屏"] = "core.exact.win_virtual_display",
        ["外接屏"] = "core.exact.win_external_display"
    };

    private static string? TranslateCoreExtra(string raw, Dictionary<string, string> extra)
    {
        string TrFrag(string s) => s
            .Replace("设备代码不存在或访问密码错误", extra.GetValueOrDefault("core.frag.invalid_code_pin", "Invalid device code or access password"))
            .Replace("尝试次数过多，请稍后再试", extra.GetValueOrDefault("core.frag.rate_limited", "Too many attempts, please try again later"))
            .Replace("（无中继地址，候选直连IP=", extra.GetValueOrDefault("core.frag.no_relay_ips", " (no relay, direct IP candidates="))
            .Replace("（目标中继=", extra.GetValueOrDefault("core.frag.target_relay", " (relay="))
            .Replace("，候选直连IP=", extra.GetValueOrDefault("core.frag.direct_ips", ", direct IP candidates="))
            .Replace("）", ")")
            .Replace("局域网直连", extra.GetValueOrDefault("core.frag.lan_direct", "LAN Direct"))
            .Replace("P2P 直连", extra.GetValueOrDefault("core.frag.p2p_direct", "P2P Direct"))
            .Replace("中继保底", extra.GetValueOrDefault("core.frag.relay", "Relay"))
            .Replace("加密中继", extra.GetValueOrDefault("core.frag.encrypted_relay", "Encrypted Relay"));

        string? Fmt(string key, string arg)
            => extra.TryGetValue(key, out var tpl) ? tpl.Replace("{0}", arg) : null;

        if (CoreExactKeyMap.TryGetValue(raw, out var exactKey) && extra.TryGetValue(exactKey, out var exactVal))
            return exactVal;

        if (raw.StartsWith("error: ", StringComparison.Ordinal))
            return Fmt("core.tpl.error", TranslateCoreMessage(raw["error: ".Length..]));
        if (raw.StartsWith("跨网组件启动失败: ", StringComparison.Ordinal))
            return Fmt("core.tpl.wan_start_fail", raw["跨网组件启动失败: ".Length..]);
        if (raw.StartsWith("寻址注册拒绝: ", StringComparison.Ordinal))
            return Fmt("core.tpl.coord_reg_rejected", TranslateCoreMessage(raw["寻址注册拒绝: ".Length..]));
        if (raw.StartsWith("中继在线（寻址服务暂不可达，可用连接串直连: ", StringComparison.Ordinal) && raw.EndsWith("）", StringComparison.Ordinal))
            return Fmt("core.tpl.relay_online_coord_down", raw["中继在线（寻址服务暂不可达，可用连接串直连: ".Length..^1]);
        if (raw.StartsWith("寻址服务连接失败: ", StringComparison.Ordinal))
            return Fmt("core.tpl.coord_conn_fail", raw["寻址服务连接失败: ".Length..]);
        if (raw.StartsWith("正在解析目标地址 ", StringComparison.Ordinal) && raw.EndsWith("...", StringComparison.Ordinal))
            return Fmt("core.tpl.resolving_addr", raw["正在解析目标地址 ".Length..^3]);
        if (raw.StartsWith("正在解析历史直连地址 ", StringComparison.Ordinal) && raw.EndsWith("...", StringComparison.Ordinal))
            return Fmt("core.tpl.resolving_cached", raw["正在解析历史直连地址 ".Length..^3]);
        if (raw.StartsWith("正在向 ", StringComparison.Ordinal) && raw.EndsWith(" 发起 QUIC 加密握手与身份验证...", StringComparison.Ordinal))
            return Fmt("core.tpl.quic_handshake", raw["正在向 ".Length..^" 发起 QUIC 加密握手与身份验证...".Length]);
        if (raw.StartsWith("发现同局域网设备 ", StringComparison.Ordinal) && raw.EndsWith("，正在建立局域网高速直连...", StringComparison.Ordinal))
            return Fmt("core.tpl.found_lan_device", raw["发现同局域网设备 ".Length..^"，正在建立局域网高速直连...".Length]);
        if (raw.StartsWith("正在连接寻址服务验证设备码 ", StringComparison.Ordinal) && raw.EndsWith("...", StringComparison.Ordinal))
            return Fmt("core.tpl.verifying_code", raw["正在连接寻址服务验证设备码 ".Length..^3]);
        if (raw.StartsWith("正在通过已信任设备密钥获取 ", StringComparison.Ordinal) && raw.EndsWith(" 最新在线地址...", StringComparison.Ordinal))
            return Fmt("core.tpl.trusted_key_lookup", raw["正在通过已信任设备密钥获取 ".Length..^" 最新在线地址...".Length]);
        if (raw.StartsWith("正在查询已信任设备 ", StringComparison.Ordinal) && raw.EndsWith(" 的最新在线地址...", StringComparison.Ordinal))
            return Fmt("core.tpl.trusted_device_lookup", raw["正在查询已信任设备 ".Length..^" 的最新在线地址...".Length]);
        if (raw.StartsWith("检测到同网段内网地址 ", StringComparison.Ordinal) && raw.EndsWith("，正在并发竞速内网直连与跨网穿透...", StringComparison.Ordinal))
            return Fmt("core.tpl.same_subnet_race", raw["检测到同网段内网地址 ".Length..^"，正在并发竞速内网直连与跨网穿透...".Length]);
        if (raw.StartsWith("正在并发发起 IPv6 / UDP 打洞（", StringComparison.Ordinal) && raw.EndsWith(" 个候选地址）与中继保底握手...", StringComparison.Ordinal))
            return Fmt("core.tpl.race_ipv6_udp", raw["正在并发发起 IPv6 / UDP 打洞（".Length..^" 个候选地址）与中继保底握手...".Length]);
        if (raw.StartsWith("正在并发发起 P2P 打洞（", StringComparison.Ordinal) && raw.EndsWith(" 个候选地址）与加密中继握手...", StringComparison.Ordinal))
            return Fmt("core.tpl.race_p2p", raw["正在并发发起 P2P 打洞（".Length..^" 个候选地址）与加密中继握手...".Length]);
        if (raw.StartsWith("正在向 ", StringComparison.Ordinal) && raw.EndsWith(" 个候选直连地址发起 UDP / IPv6 穿透...", StringComparison.Ordinal))
            return Fmt("core.tpl.direct_udp_ipv6", raw["正在向 ".Length..^" 个候选直连地址发起 UDP / IPv6 穿透...".Length]);
        if (raw.StartsWith("网络隧道已打通（", StringComparison.Ordinal) && raw.EndsWith("），正在校验访问密码与设备身份...", StringComparison.Ordinal))
            return Fmt("core.tpl.tunnel_established", TrFrag(raw["网络隧道已打通（".Length..^"），正在校验访问密码与设备身份...".Length]));
        if (raw.StartsWith("connected to host: ", StringComparison.Ordinal))
            return Fmt("core.tpl.connected_to_host", TrFrag(raw["connected to host: ".Length..]));
        if (raw.StartsWith("正在查询设备代码 ", StringComparison.Ordinal) && raw.EndsWith(" 的在线地址与中继路由...", StringComparison.Ordinal))
            return Fmt("core.tpl.lookup_code", raw["正在查询设备代码 ".Length..^" 的在线地址与中继路由...".Length]);
        if (raw.StartsWith("已获取目标节点路由", StringComparison.Ordinal))
            return Fmt("core.tpl.resolved_route", TrFrag(raw["已获取目标节点路由".Length..]));
        if (raw.StartsWith("正在通过 ", StringComparison.Ordinal) && raw.EndsWith(" 尝试穿透连接目标设备...", StringComparison.Ordinal))
            return Fmt("core.tpl.traversal_via", TrFrag(raw["正在通过 ".Length..^" 尝试穿透连接目标设备...".Length]));
        if (raw.StartsWith("正在通过 ", StringComparison.Ordinal) && raw.EndsWith(" 重试连接目标设备...", StringComparison.Ordinal))
            return Fmt("core.tpl.retry_via", TrFrag(raw["正在通过 ".Length..^" 重试连接目标设备...".Length]));
        if (raw.StartsWith("正在尝试局域网直连 ", StringComparison.Ordinal) && raw.EndsWith("...", StringComparison.Ordinal))
            return Fmt("core.tpl.try_lan", raw["正在尝试局域网直连 ".Length..^3]);
        if (raw.StartsWith("已建立跨网安全通道（", StringComparison.Ordinal) && raw.EndsWith("），正在验证设备访问权限...", StringComparison.Ordinal))
            return Fmt("core.tpl.wan_tunnel", TrFrag(raw["已建立跨网安全通道（".Length..^"），正在验证设备访问权限...".Length]));
        if (raw.StartsWith("寻址服务返回异常 (", StringComparison.Ordinal))
            return Fmt("core.tpl.coord_err", TrFrag(raw["寻址服务返回异常 ".Length..]));
        if (raw.StartsWith("寻址服务请求失败: ", StringComparison.Ordinal))
            return Fmt("core.tpl.coord_req_fail", raw["寻址服务请求失败: ".Length..]);
        if (raw.StartsWith("寻址服务暂不可达（", StringComparison.Ordinal))
            return Fmt("core.tpl.coord_unreachable", raw["寻址服务暂不可达（".Length..].TrimEnd('）'));
        if (raw.StartsWith("查询寻址服务失败: ", StringComparison.Ordinal))
            return Fmt("core.tpl.coord_query_fail", raw["查询寻址服务失败: ".Length..]);
        if (raw.StartsWith("寻址服务返回 HTTP ", StringComparison.Ordinal))
            return Fmt("core.tpl.coord_http_err", raw["寻址服务返回 HTTP ".Length..]);
        if (raw.StartsWith("解析寻址响应失败: ", StringComparison.Ordinal))
            return Fmt("core.tpl.coord_parse_fail", raw["解析寻址响应失败: ".Length..]);
        if (raw.StartsWith("批量查询寻址服务失败: ", StringComparison.Ordinal))
            return Fmt("core.tpl.coord_batch_query_fail", raw["批量查询寻址服务失败: ".Length..]);
        if (raw.StartsWith("解析批量寻址响应失败: ", StringComparison.Ordinal))
            return Fmt("core.tpl.coord_batch_parse_fail", raw["解析批量寻址响应失败: ".Length..]);
        if (raw.StartsWith("访问密码或身份认证失败: ", StringComparison.Ordinal))
            return Fmt("core.tpl.auth_fail", raw["访问密码或身份认证失败: ".Length..]);
        if (raw.StartsWith("建立穿透通道失败: ", StringComparison.Ordinal))
            return Fmt("core.tpl.tunnel_fail", raw["建立穿透通道失败: ".Length..]);
        if (raw.StartsWith("直连失败 (", StringComparison.Ordinal))
            return Fmt("core.tpl.direct_fail", raw["直连失败 ".Length..]);
        if (raw.StartsWith("无法连接目标地址 ", StringComparison.Ordinal))
            return Fmt("core.tpl.cannot_connect", raw["无法连接目标地址 ".Length..]);
        if (raw.StartsWith("无法解析地址 ", StringComparison.Ordinal))
            return Fmt("core.tpl.cannot_resolve", raw["无法解析地址 ".Length..]);
        if (raw.StartsWith("跨网连接串无效: ", StringComparison.Ordinal))
            return Fmt("core.tpl.invalid_ticket", raw["跨网连接串无效: ".Length..]);
        if (raw.StartsWith("寻址服务注册失败: ", StringComparison.Ordinal))
            return Fmt("core.tpl.coord_reg_fail", raw["寻址服务注册失败: ".Length..]);
        if (raw.StartsWith("请求更新接口失败: ", StringComparison.Ordinal))
            return Fmt("core.tpl.update_req_fail", raw["请求更新接口失败: ".Length..]);
        if (raw.StartsWith("更新接口返回 HTTP ", StringComparison.Ordinal))
            return Fmt("core.tpl.update_http_err", raw["更新接口返回 HTTP ".Length..]);
        if (raw.StartsWith("解析版本信息失败: ", StringComparison.Ordinal))
            return Fmt("core.tpl.update_parse_fail", raw["解析版本信息失败: ".Length..]);
        if (raw.StartsWith("请求更新列表失败: ", StringComparison.Ordinal))
            return Fmt("core.tpl.update_list_req_fail", raw["请求更新列表失败: ".Length..]);
        if (raw.StartsWith("解析版本列表失败: ", StringComparison.Ordinal))
            return Fmt("core.tpl.update_list_parse_fail", raw["解析版本列表失败: ".Length..]);
        if (raw.StartsWith("HTTP 客户端初始化失败: ", StringComparison.Ordinal))
            return Fmt("core.tpl.http_client_init_fail", raw["HTTP 客户端初始化失败: ".Length..]);

        string replaced = TrFrag(raw);
        return replaced != raw ? replaced : null;
    }

    public static string TranslateCoreMessage(string raw)
    {
        switch (raw)
        {
            case "Tailscale peer unavailable":
            case "Tailscale has no visible peers":
            case "Tailscale device not visible": return T("tail.not_found");
            case "Tailscale device match ambiguous": return T("tail.ambiguous");
            case "Tailscale device identity mismatch": return T("tail.mismatch");
            case "Tailscale device code lookup failed": return T("tail.lookup");
        }
        var lang = Current;
        if (lang == ResolvedLanguage.ZhHans || string.IsNullOrEmpty(raw))
            return raw;

        var extra = GetExtraTable(lang);
        if (extra != null)
        {
            var translated = TranslateCoreExtra(raw, extra);
            if (translated != null)
                return translated;
        }

        if (CoreExactMap.TryGetValue(raw, out var exact))
            return lang == ResolvedLanguage.ZhHant ? exact.ZhHant : exact.En;

        if (raw.StartsWith("error: ", StringComparison.Ordinal))
        {
            string inner = TranslateCoreMessage(raw["error: ".Length..]);
            return lang == ResolvedLanguage.ZhHant ? $"錯誤：{inner}" : $"Error: {inner}";
        }
        if (raw.StartsWith("跨网组件启动失败: ", StringComparison.Ordinal))
        {
            string detail = raw["跨网组件启动失败: ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"跨網元件啟動失敗: {detail}" : $"WAN component failed to start: {detail}";
        }
        if (raw.StartsWith("寻址注册拒绝: ", StringComparison.Ordinal))
        {
            string detail = TranslateCoreMessage(raw["寻址注册拒绝: ".Length..]);
            return lang == ResolvedLanguage.ZhHant ? $"尋址註冊拒絕: {detail}" : $"Signaling registration rejected: {detail}";
        }
        if (raw.StartsWith("中继在线（寻址服务暂不可达，可用连接串直连: ", StringComparison.Ordinal) && raw.EndsWith("）", StringComparison.Ordinal))
        {
            string detail = raw["中继在线（寻址服务暂不可达，可用连接串直连: ".Length..^1];
            return lang == ResolvedLanguage.ZhHant
                ? $"中繼線上（尋址服務暫不可達，可用連線串直連: {detail}）"
                : $"Relay online (signaling unreachable; direct link available: {detail})";
        }
        if (raw.StartsWith("寻址服务连接失败: ", StringComparison.Ordinal))
        {
            string detail = raw["寻址服务连接失败: ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"尋址服務連線失敗: {detail}" : $"Failed to connect to signaling server: {detail}";
        }
        if (raw.StartsWith("正在解析目标地址 ", StringComparison.Ordinal) && raw.EndsWith("...", StringComparison.Ordinal))
        {
            string addr = raw["正在解析目标地址 ".Length..^3];
            return lang == ResolvedLanguage.ZhHant ? $"正在解析目標位址 {addr}..." : $"Resolving target address {addr}...";
        }
        if (raw.StartsWith("正在解析历史直连地址 ", StringComparison.Ordinal) && raw.EndsWith("...", StringComparison.Ordinal))
        {
            string addr = raw["正在解析历史直连地址 ".Length..^3];
            return lang == ResolvedLanguage.ZhHant ? $"正在解析歷史直連位址 {addr}..." : $"Resolving cached direct address {addr}...";
        }
        if (raw.StartsWith("正在向 ", StringComparison.Ordinal) && raw.EndsWith(" 发起 QUIC 加密握手与身份验证...", StringComparison.Ordinal))
        {
            string addr = raw["正在向 ".Length..^" 发起 QUIC 加密握手与身份验证...".Length];
            return lang == ResolvedLanguage.ZhHant
                ? $"正在向 {addr} 發起 QUIC 加密交握與身分驗證..."
                : $"Starting QUIC handshake & auth with {addr}...";
        }
        if (raw.StartsWith("正在查询设备代码 ", StringComparison.Ordinal) && raw.EndsWith(" 的在线地址与中继路由...", StringComparison.Ordinal))
        {
            string code = raw["正在查询设备代码 ".Length..^" 的在线地址与中继路由...".Length];
            return lang == ResolvedLanguage.ZhHant
                ? $"正在查詢裝置代碼 {code} 的線上位址與中繼路由..."
                : $"Looking up online route for device code {code}...";
        }
        if (raw.StartsWith("已获取目标节点路由", StringComparison.Ordinal))
        {
            string rest = raw["已获取目标节点路由".Length..];
            return lang == ResolvedLanguage.ZhHant
                ? "已取得目標節點路由" + TranslateFragments(rest, lang)
                : "Resolved peer route" + TranslateFragments(rest, lang);
        }
        if (raw.StartsWith("正在通过 ", StringComparison.Ordinal) && raw.EndsWith(" 尝试穿透连接目标设备...", StringComparison.Ordinal))
        {
            string mid = raw["正在通过 ".Length..^" 尝试穿透连接目标设备...".Length];
            return lang == ResolvedLanguage.ZhHant
                ? $"正在透過 {TranslateFragments(mid, lang)} 嘗試穿透連線目標裝置..."
                : $"Attempting traversal via {TranslateFragments(mid, lang)}...";
        }
        if (raw.StartsWith("正在通过 ", StringComparison.Ordinal) && raw.EndsWith(" 重试连接目标设备...", StringComparison.Ordinal))
        {
            string mid = raw["正在通过 ".Length..^" 重试连接目标设备...".Length];
            return lang == ResolvedLanguage.ZhHant
                ? $"正在透過 {TranslateFragments(mid, lang)} 重試連線目標裝置..."
                : $"Retrying connection via {TranslateFragments(mid, lang)}...";
        }
        if (raw.StartsWith("正在尝试局域网直连 ", StringComparison.Ordinal) && raw.EndsWith("...", StringComparison.Ordinal))
        {
            string addr = raw["正在尝试局域网直连 ".Length..^3];
            return lang == ResolvedLanguage.ZhHant ? $"正在嘗試區域網路直連 {addr}..." : $"Trying LAN direct connection to {addr}...";
        }
        if (raw.StartsWith("已建立跨网安全通道（", StringComparison.Ordinal) && raw.EndsWith("），正在验证设备访问权限...", StringComparison.Ordinal))
        {
            string mode = raw["已建立跨网安全通道（".Length..^"），正在验证设备访问权限...".Length];
            return lang == ResolvedLanguage.ZhHant
                ? $"已建立跨網安全通道（{TranslateFragments(mode, lang)}），正在驗證裝置存取權限..."
                : $"Encrypted WAN tunnel established ({TranslateFragments(mode, lang)}), verifying access...";
        }
        if (raw.StartsWith("寻址服务返回异常 (", StringComparison.Ordinal))
        {
            string rest = raw["寻址服务返回异常 ".Length..];
            return lang == ResolvedLanguage.ZhHant
                ? "尋址服務回傳異常 " + TranslateFragments(rest, lang)
                : "Signaling server error " + TranslateFragments(rest, lang);
        }
        if (raw.StartsWith("寻址服务请求失败: ", StringComparison.Ordinal))
        {
            string rest = raw["寻址服务请求失败: ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"尋址服務請求失敗: {rest}" : $"Signaling request failed: {rest}";
        }
        if (raw.StartsWith("寻址服务暂不可达（", StringComparison.Ordinal))
        {
            string rest = raw["寻址服务暂不可达（".Length..].TrimEnd('）');
            return lang == ResolvedLanguage.ZhHant ? $"尋址服務暫時無法連線（{rest}）" : $"Signaling server unreachable ({rest})";
        }
        if (raw.StartsWith("访问密码或身份认证失败: ", StringComparison.Ordinal))
        {
            string rest = raw["访问密码或身份认证失败: ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"存取密碼或身分驗證失敗: {rest}" : $"Access password or auth failed: {rest}";
        }
        if (raw.StartsWith("建立穿透通道失败: ", StringComparison.Ordinal))
        {
            string rest = raw["建立穿透通道失败: ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"建立穿透通道失敗: {rest}" : $"Failed to establish traversal tunnel: {rest}";
        }
        if (raw.StartsWith("直连失败 (", StringComparison.Ordinal))
        {
            string rest = raw["直连失败 ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"直連失敗 {rest}" : $"Direct connection failed {rest}";
        }
        if (raw.StartsWith("无法连接目标地址 ", StringComparison.Ordinal))
        {
            string rest = raw["无法连接目标地址 ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"無法連線目標位址 {rest}" : $"Cannot connect to {rest}";
        }
        if (raw.StartsWith("无法解析地址 ", StringComparison.Ordinal))
        {
            string rest = raw["无法解析地址 ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"無法解析位址 {rest}" : $"Cannot resolve address {rest}";
        }
        if (raw.StartsWith("跨网连接串无效: ", StringComparison.Ordinal))
        {
            string rest = raw["跨网连接串无效: ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"跨網連線串無效: {rest}" : $"Invalid direct link: {rest}";
        }
        if (raw.StartsWith("寻址服务注册失败: ", StringComparison.Ordinal))
        {
            string rest = raw["寻址服务注册失败: ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"尋址服務註冊失敗: {rest}" : $"Signaling registration failed: {rest}";
        }
        if (raw.StartsWith("发现同局域网设备 ", StringComparison.Ordinal) && raw.EndsWith("，正在建立局域网高速直连...", StringComparison.Ordinal))
        {
            string inner = raw["发现同局域网设备 ".Length..^"，正在建立局域网高速直连...".Length];
            return lang == ResolvedLanguage.ZhHant
                ? $"發現同區域網路裝置 {inner}，正在建立區域網路高速直連..."
                : $"Found LAN device {inner}, establishing high-speed LAN connection...";
        }
        if (raw.StartsWith("正在连接寻址服务验证设备码 ", StringComparison.Ordinal) && raw.EndsWith("...", StringComparison.Ordinal))
        {
            string code = raw["正在连接寻址服务验证设备码 ".Length..^3];
            return lang == ResolvedLanguage.ZhHant
                ? $"正在連線尋址服務驗證裝置碼 {code}..."
                : $"Verifying device code {code} with signaling server...";
        }
        if (raw.StartsWith("正在通过已信任设备密钥获取 ", StringComparison.Ordinal) && raw.EndsWith(" 最新在线地址...", StringComparison.Ordinal))
        {
            string code = raw["正在通过已信任设备密钥获取 ".Length..^" 最新在线地址...".Length];
            return lang == ResolvedLanguage.ZhHant
                ? $"正在透過已信任裝置金鑰取得 {code} 最新線上位址..."
                : $"Fetching latest online address for {code} via trusted key...";
        }
        if (raw.StartsWith("正在查询已信任设备 ", StringComparison.Ordinal) && raw.EndsWith(" 的最新在线地址...", StringComparison.Ordinal))
        {
            string name = raw["正在查询已信任设备 ".Length..^" 的最新在线地址...".Length];
            return lang == ResolvedLanguage.ZhHant
                ? $"正在查詢已信任裝置 {name} 的最新線上位址..."
                : $"Querying latest online address for trusted device {name}...";
        }
        if (raw.StartsWith("检测到同网段内网地址 ", StringComparison.Ordinal) && raw.EndsWith("，正在并发竞速内网直连与跨网穿透...", StringComparison.Ordinal))
        {
            string addr = raw["检测到同网段内网地址 ".Length..^"，正在并发竞速内网直连与跨网穿透...".Length];
            return lang == ResolvedLanguage.ZhHant
                ? $"偵測到同網段內網位址 {addr}，正在並行競速內網直連與跨網穿透..."
                : $"Detected same-subnet address {addr}, racing LAN direct & WAN traversal...";
        }
        if (raw.StartsWith("正在并发发起 IPv6 / UDP 打洞（", StringComparison.Ordinal) && raw.EndsWith(" 个候选地址）与中继保底握手...", StringComparison.Ordinal))
        {
            string cnt = raw["正在并发发起 IPv6 / UDP 打洞（".Length..^" 个候选地址）与中继保底握手...".Length];
            return lang == ResolvedLanguage.ZhHant
                ? $"正在並行發起 IPv6 / UDP 打洞（{cnt} 個候選位址）與中繼備援交握..."
                : $"Racing IPv6 / UDP hole-punching ({cnt} candidates) with relay fallback...";
        }
        if (raw.StartsWith("正在并发发起 P2P 打洞（", StringComparison.Ordinal) && raw.EndsWith(" 个候选地址）与加密中继握手...", StringComparison.Ordinal))
        {
            string cnt = raw["正在并发发起 P2P 打洞（".Length..^" 个候选地址）与加密中继握手...".Length];
            return lang == ResolvedLanguage.ZhHant
                ? $"正在並行發起 P2P 打洞（{cnt} 個候選位址）與加密中繼交握..."
                : $"Racing P2P hole-punching ({cnt} candidates) with encrypted relay...";
        }
        if (raw.StartsWith("正在向 ", StringComparison.Ordinal) && raw.EndsWith(" 个候选直连地址发起 UDP / IPv6 穿透...", StringComparison.Ordinal))
        {
            string cnt = raw["正在向 ".Length..^" 个候选直连地址发起 UDP / IPv6 穿透...".Length];
            return lang == ResolvedLanguage.ZhHant
                ? $"正在向 {cnt} 個候選直連位址發起 UDP / IPv6 穿透..."
                : $"Starting UDP / IPv6 traversal across {cnt} direct candidates...";
        }
        if (raw.StartsWith("网络隧道已打通（", StringComparison.Ordinal) && raw.EndsWith("），正在校验访问密码与设备身份...", StringComparison.Ordinal))
        {
            string mode = TranslateFragments(raw["网络隧道已打通（".Length..^"），正在校验访问密码与设备身份...".Length], lang);
            return lang == ResolvedLanguage.ZhHant
                ? $"網路通道已打通（{mode}），正在驗證存取密碼與裝置身分..."
                : $"Tunnel established ({mode}), verifying password & device identity...";
        }
        if (raw.StartsWith("connected to host: ", StringComparison.Ordinal))
        {
            string rest = TranslateFragments(raw["connected to host: ".Length..], lang);
            return lang == ResolvedLanguage.ZhHant ? $"已連線至主機: {rest}" : $"Connected to host: {rest}";
        }
        if (raw.StartsWith("查询寻址服务失败: ", StringComparison.Ordinal))
        {
            string detail = raw["查询寻址服务失败: ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"查詢尋址服務失敗: {detail}" : $"Failed to query signaling server: {detail}";
        }
        if (raw.StartsWith("寻址服务返回 HTTP ", StringComparison.Ordinal))
        {
            string code = raw["寻址服务返回 HTTP ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"尋址服務回傳 HTTP {code}" : $"Signaling server returned HTTP {code}";
        }
        if (raw.StartsWith("解析寻址响应失败: ", StringComparison.Ordinal))
        {
            string detail = raw["解析寻址响应失败: ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"解析尋址回應失敗: {detail}" : $"Failed to parse signaling response: {detail}";
        }
        if (raw.StartsWith("批量查询寻址服务失败: ", StringComparison.Ordinal))
        {
            string detail = raw["批量查询寻址服务失败: ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"批次查詢尋址服務失敗: {detail}" : $"Failed to batch-query signaling server: {detail}";
        }
        if (raw.StartsWith("解析批量寻址响应失败: ", StringComparison.Ordinal))
        {
            string detail = raw["解析批量寻址响应失败: ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"解析批次尋址回應失敗: {detail}" : $"Failed to parse batch signaling response: {detail}";
        }
        if (raw.StartsWith("请求更新接口失败: ", StringComparison.Ordinal))
        {
            string detail = raw["请求更新接口失败: ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"請求更新介面失敗: {detail}" : $"Update API request failed: {detail}";
        }
        if (raw.StartsWith("更新接口返回 HTTP ", StringComparison.Ordinal))
        {
            string code = raw["更新接口返回 HTTP ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"更新介面回傳 HTTP {code}" : $"Update server returned HTTP {code}";
        }
        if (raw.StartsWith("解析版本信息失败: ", StringComparison.Ordinal))
        {
            string detail = raw["解析版本信息失败: ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"解析版本資訊失敗: {detail}" : $"Failed to parse version info: {detail}";
        }
        if (raw.StartsWith("请求更新列表失败: ", StringComparison.Ordinal))
        {
            string detail = raw["请求更新列表失败: ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"請求更新清單失敗: {detail}" : $"Failed to fetch release list: {detail}";
        }
        if (raw.StartsWith("解析版本列表失败: ", StringComparison.Ordinal))
        {
            string detail = raw["解析版本列表失败: ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"解析版本清單失敗: {detail}" : $"Failed to parse release list: {detail}";
        }
        if (raw.StartsWith("HTTP 客户端初始化失败: ", StringComparison.Ordinal))
        {
            string detail = raw["HTTP 客户端初始化失败: ".Length..];
            return lang == ResolvedLanguage.ZhHant ? $"HTTP 用戶端初始化失敗: {detail}" : $"Failed to initialize HTTP client: {detail}";
        }

        return TranslateFragments(raw, lang);
    }

    private static string TranslateFragments(string text, ResolvedLanguage lang)
    {
        if (lang == ResolvedLanguage.ZhHant)
        {
            return text
                .Replace("设备代码不存在或访问密码错误", "裝置代碼不存在或存取密碼錯誤")
                .Replace("尝试次数过多，请稍后再试", "嘗試次數過多，請稍後再試")
                .Replace("无中继地址，候选直连IP=", "無中繼位址，候選直連 IP=")
                .Replace("目标中继=", "目標中繼=")
                .Replace("，候选直连IP=", "，候選直連 IP=")
                .Replace("局域网直连", "區域網路直連")
                .Replace("P2P 直连", "P2P 直連")
                .Replace("中继保底", "中繼備援")
                .Replace("加密中继", "加密中繼");
        }
        return text
            .Replace("设备代码不存在或访问密码错误", "Invalid device code or access password")
            .Replace("尝试次数过多，请稍后再试", "Too many attempts, please try again later")
            .Replace("（无中继地址，候选直连IP=", " (no relay, direct IP candidates=")
            .Replace("（目标中继=", " (relay=")
            .Replace("，候选直连IP=", ", direct IP candidates=")
            .Replace("）", ")")
            .Replace("局域网直连", "LAN Direct")
            .Replace("P2P 直连", "P2P Direct")
            .Replace("中继保底", "Relay")
            .Replace("加密中继", "Encrypted Relay");
    }

    private static readonly Dictionary<string, (string ZhHant, string En)> CoreExactMap = new(StringComparer.Ordinal)
    {
        ["未启动"] = ("未啟動", "Not started"),
        ["已停止"] = ("已停止", "Stopped"),
        ["正在连接跨网打洞/中继网络..."] = ("正在連線跨網打洞/中繼網路...", "Connecting to WAN traversal/relay network..."),
        ["跨网就绪（寻址服务 + 中继在线）"] = ("跨網就緒（尋址服務 + 中繼線上）", "WAN Ready (Signaling + Relay Online)"),
        ["寻址服务已注册（直连 IPv6/UDP 就绪）"] = ("尋址服務已註冊（直連 IPv6/UDP 就緒）", "Signaling Registered (Direct IPv6/UDP Ready)"),
        ["跨网中继已就绪（未配寻址服，可复制连接串跨网直连）"] = ("跨網中繼已就緒（未設定尋址服，可複製連線串跨網直連）", "WAN Relay Ready (No signaling server)"),
        ["局域网 / IPv6 直连就绪"] = ("區域網路 / IPv6 直連就緒", "LAN / IPv6 Direct Ready"),
        ["局域网直连未响应，正在自动切换跨网穿透通道..."] = ("區域網路直連未回應，正在自動切換跨網穿透通道...", "LAN direct timed out, switching to WAN traversal..."),
        ["正在解析跨网连接串并提取候选路由..."] = ("正在解析跨網連線串並擷取候選路由...", "Parsing direct link and extracting routes..."),
        ["寻址服务未命中，正在使用本地缓存地址尝试重连..."] = ("尋址服務未命中，正在使用本機快取位址嘗試重連...", "Signaling missed, retrying with cached address..."),
        ["未配置 9 位设备码寻址服务地址：请在「网络与日志」点击「使用公共服务域名」，或直接粘贴被控端复制的 openuu:// 跨网连接串"] = (
            "尚未設定 9 位裝置碼尋址服務位址：請在「網路與日誌」點擊「使用公共服務網域」，或貼上被控端複製的 openuu:// 跨網連線串",
            "Signaling server not configured: click \"Use Public Servers\" in Network & Logs, or paste an openuu:// link."
        ),
        ["正在准备对端公钥直连与加密中继路由..."] = ("正在準備對端公鑰直連與加密中繼路由...", "Preparing direct & encrypted relay routes..."),
        ["正在初始化本机打洞组件并探测本地 NAT 公网映射..."] = ("正在初始化本機打洞元件並探測本機 NAT 公網映射...", "Initializing NAT traversal and probing public endpoint..."),
        ["连接超时：双方中继或直连 UDP 不可达"] = ("連線逾時：雙方中繼或直連 UDP 無法連線", "Connection timed out: relay or direct UDP unreachable"),
        ["原连接串可能已变更，正在向寻址服务查询最新地址..."] = ("原連線串可能已變更，正在向尋址服務查詢最新位址...", "Direct link may be stale, querying signaling server..."),
        ["已获取最新在线地址，正在初始化第 2 次穿透重连..."] = ("已取得最新線上位址，正在初始化第 2 次穿透重連...", "Fetched latest address, starting 2nd traversal attempt..."),
        ["检测到本机网络通道可能已失效，正在重建打洞组件并自动重试..."] = ("偵測到本機網路通道可能已失效，正在重建打洞元件並自動重試...", "Local network path may be stale, rebuilding traversal engine..."),
        ["重试连接超时（22s）：请检查双方网络/代理或自建中继连通性"] = ("重試連線逾時（22s）：請檢查雙方網路/代理或自建中繼連通性", "Retry timed out (22s): check network, proxy, or relay"),
        ["正在通过加密中继节点寻呼远端主机..."] = ("正在透過加密中繼節點呼叫遠端主機...", "Reaching remote host via encrypted relay..."),
        ["正在穿透双端路由器 NAT 防火墙，协商最优低延迟路径..."] = ("正在穿透雙端路由器 NAT 防火牆，協商最佳低延遲路徑...", "Traversing NAT firewalls and negotiating lowest-latency path..."),
        ["直连打洞响应较慢，正在并行等待加密中继通道兜底握手（已用时 6s）..."] = ("直連打洞回應較慢，正在並行等待加密中繼通道備援交握（已耗時 6s）...", "Direct traversal is slow, waiting for encrypted relay fallback (6s)..."),
        ["跨网链路延迟较高，仍在持续重试握手中（已用时 11s）..."] = ("跨網鏈路延遲較高，仍在持續重試交握中（已耗時 11s）...", "High WAN latency, continuing handshake retries (11s)..."),
        ["仍在等待远端主机响应（16s / 22s 超时保护，请确认被控端在线）..."] = ("仍在等待遠端主機回應（16s / 22s 逾時保護，請確認被控端在線）...", "Still waiting for remote host response (16s / 22s timeout; ensure host is online)..."),
        ["直连握手超时，正在切换跨网穿透重试..."] = ("直連交握逾時，正在切換跨網穿透重試...", "Direct handshake timed out, switching to WAN traversal retry..."),
        ["跨网握手超时：远端主机未响应身份认证"] = ("跨網交握逾時：遠端主機未回應身分驗證", "WAN handshake timed out: remote host did not respond to auth"),
        ["连接超时：对方设备离线或中继/UDP 不可达"] = ("連線逾時：對方裝置離線或中繼/UDP 無法連線", "Connection timed out: remote device offline or relay/UDP unreachable"),
        ["握手超时：远端主机未响应身份认证"] = ("交握逾時：遠端主機未回應身分驗證", "Handshake timed out: remote host did not respond to auth"),
        ["未配置设备码寻址服务器地址 (coord_url)"] = ("未設定裝置碼尋址伺服器位址 (coord_url)", "Signaling server URL (coord_url) is not configured"),
        ["未获取到有效的发布版本信息"] = ("未取得有效的發佈版本資訊", "No valid release info received"),
        ["未获取到有效的测试版发布信息"] = ("未取得有效的測試版發佈資訊", "No valid beta release info received"),
        ["已最小化"] = ("已最小化", "Minimized"),
        ["全屏"] = ("全螢幕", "Fullscreen"),
        ["其他桌面"] = ("其他桌面", "Other Space"),
        ["虚拟屏"] = ("虛擬螢幕", "Virtual Display"),
        ["外接屏"] = ("外接螢幕", "External Display")
    };

    private static readonly Dictionary<string, (string ZhHans, string ZhHant, string En)> Strings = new(StringComparer.Ordinal)
    {
        // Language Selector
        ["lang.card_title"] = ("界面语言", "介面語言", "Language"),
        ["lang.display_label"] = ("显示语言:", "顯示語言:", "Display Language:"),
        ["lang.follow_system"] = ("跟随系统", "跟隨系統", "Follow System"),

        // Groups & Filters
        ["group.frequent"] = ("常用", "常用", "Frequent"),
        ["group.work"] = ("办公", "辦公", "Work"),
        ["group.home"] = ("家里", "家裡", "Home"),
        ["group.server"] = ("服务器", "伺服器", "Server"),
        ["filter.all"] = ("全部", "全部", "All"),
        ["filter.starred"] = ("星标", "星標", "Starred"),
        ["filter.connected"] = ("已连接", "已連線", "Connected"),

        // Sidebar & Tabs
        ["brand.tagline"] = ("工作伴侣，永久免费。", "工作夥伴，永久免費。", "Your work companion. Free forever."),
        ["nav.remote"] = ("远程控制", "遠端控制", "Remote Control"),
        ["nav.devices"] = ("设备列表", "裝置清單", "Devices"),
        ["nav.security"] = ("安全与权限", "安全與權限", "Security & Access"),
        ["nav.network"] = ("网络与日志", "網路與日誌", "Network & Logs"),
        ["nav.settings"] = ("设置", "設定", "Settings"),
        ["nav.remote_icon"] = ("🖥  远程控制", "🖥  遠端控制", "🖥  Remote Control"),
        ["nav.devices_icon"] = ("💻  设备列表", "💻  裝置清單", "💻  Devices"),
        ["nav.security_icon"] = ("🛡  安全与权限", "🛡  安全與權限", "🛡  Security & Access"),
        ["nav.network_icon"] = ("📡  网络与日志", "📡  網路與日誌", "📡  Network & Logs"),
        ["nav.settings_icon"] = ("⚙  设置", "⚙  設定", "⚙  Settings"),
        ["nav.remote_sub"] = ("局域网与异地自动直连 · 支持单应用无缝窗口与整屏远程桌面", "區域網路與異地自動直連 · 支援單應用無縫視窗與全螢幕遠端桌面", "Auto LAN & WAN traversal · Seamless single-app windows & full remote desktop"),
        ["nav.devices_sub"] = ("集中维护所有受控端设备与密码，支持同时连接并操控多台远端电脑", "集中維護所有受控端裝置與密碼，支援同時連線並操控多台遠端電腦", "Manage all saved hosts and passwords; control multiple computers concurrently"),
        ["nav.security_sub"] = ("检查系统权限、后台服务状态与管理已信任设备白名单", "檢查系統權限、背景服務狀態與管理已信任裝置白名單", "Check host capabilities, Windows service status, and trusted devices"),
        ["nav.network_sub"] = ("配置跨网寻址与中继服务域名，查看实时分级诊断日志", "設定跨網尋址與中繼服務網域，檢視即時分級診斷日誌", "Configure WAN signaling & relay servers and inspect real-time diagnostic logs"),
        ["nav.settings_sub"] = ("配置界面语言、开机自启、编码帧率、键鼠协同及软件更新通道", "設定介面語言、開機自啟、編碼幀率、鍵鼠協同與軟體更新通道", "Configure language, startup, video quality, synergy, and software updates"),
        ["sec.startup_title"] = ("启动与自动被控", "啟動與自動被控", "Startup & Auto-Host"),
        ["sidebar.host_on"] = ("本机被控：已开启", "本機被控：已開啟", "Host: Active"),
        ["sidebar.host_off"] = ("本机被控：未开启", "本機被控：未開啟", "Host: Off"),
        ["sidebar.start"] = ("开启", "開啟", "Start"),
        ["sidebar.stop"] = ("关闭", "關閉", "Stop"),
        ["sidebar.summary"] = ("并发远控：{0} 台 · {1} 窗", "並發遠控：{0} 台 · {1} 窗", "Active: {0} hosts · {1} win"),
        ["sidebar.devices_badge_tip"] = ("在线 {0} 台 / 共 {1} 台（当前已连接 {2} 台）", "線上 {0} 台 / 共 {1} 台（目前已連線 {2} 台）", "{0} online / {1} total ({2} connected)"),
        ["sidebar.disconnect_all"] = ("全部断开远控", "全部中斷遠控", "Disconnect All"),
        ["sidebar.update_pill"] = ("⬆ 新版本 {0} · 点击更新", "⬆ 新版本 {0} · 點擊更新", "⬆ New {0} · Update"),
        ["sidebar.update_pill_default"] = ("⬆ 发现新版本 · 点击更新", "⬆ 發現新版本 · 點擊更新", "⬆ Update Available"),

        // Window Chrome & Common Buttons
        ["top.add_device"] = ("＋ 添加受控设备", "＋ 新增受控裝置", "+ Add Device"),
        ["win.minimize"] = ("最小化", "最小化", "Minimize"),
        ["win.max_restore"] = ("最大化 / 还原", "最大化 / 還原", "Maximize / Restore"),
        ["win.close_tip"] = ("关闭主面板（连接活跃时驻留系统托盘）", "關閉主面板（連線活躍時駐留系統匣）", "Close window (stays in system tray while active)"),
        ["btn.copy"] = ("复制", "複製", "Copy"),
        ["btn.cancel"] = ("取消", "取消", "Cancel"),
        ["btn.close"] = ("关闭", "關閉", "Close"),
        ["btn.later"] = ("稍后", "稍後", "Later"),
        ["btn.connect"] = ("连接", "連線", "Connect"),
        ["btn.disconnect"] = ("断开", "中斷", "Disconnect"),
        ["btn.cancel_connect"] = ("取消连接", "取消連線", "Cancel"),
        ["btn.edit"] = ("编辑", "編輯", "Edit"),
        ["btn.open"] = ("打开", "開啟", "Open"),
        ["btn.clear"] = ("清空", "清除", "Clear"),
        ["status.ready"] = ("就绪", "就緒", "Ready"),
        ["status.copy_logs"] = ("复制诊断日志", "複製診斷日誌", "Copy Logs"),

        // Tray Menu
        ["tray.open_main"] = ("打开 OpenUU 主面板", "開啟 OpenUU 主面板", "Open OpenUU"),
        ["tray.toggle_host"] = ("开启 / 关闭本机被控", "開啟 / 關閉本機被控", "Start / Stop Host"),
        ["tray.relaunch_admin"] = ("以管理员权限重启 (支持操控管理员窗口)", "以系統管理員權限重啟 (支援操控管理員視窗)", "Restart as Administrator (Elevated Windows)"),
        ["tray.disconnect_all"] = ("断开所有远控连接", "中斷所有遠控連線", "Disconnect All Sessions"),
        ["tray.quit"] = ("退出 OpenUU", "結束 OpenUU", "Quit OpenUU"),
        ["tray.tooltip"] = ("OpenUU - 免费开源远程控制", "OpenUU - 免費開源遠端控制", "OpenUU - Free Open-Source Remote Control"),
        ["tray.minimized_log"] = ("OpenUU 已最小化到系统托盘继续运行", "OpenUU 已最小化到系統匣繼續執行", "OpenUU minimized to system tray"),

        // Page 1: Remote Control Home
        ["home.allow_host_title"] = ("🖥  允许控制本机", "🖥  允許控制本機", "🖥  Allow Control"),
        ["home.admin_badge"] = ("🛡 管理员", "🛡 管理員", "🛡 Admin"),
        ["home.elevate_btn"] = ("🛡 提权运行", "🛡 提權執行", "🛡 Elevate"),
        ["home.elevate_tip"] = ("当前为普通用户权限，Windows 会拦截对管理员窗口（如提权终端/Electron/任务管理器）的鼠标点击；点击一键以管理员重启并自动恢复被控", "目前為一般使用者權限，Windows 會攔截對管理員視窗的滑鼠點擊；點擊一鍵以管理員重啟並自動恢復被控", "Running as standard user; Windows blocks input to elevated windows. Click to restart as Administrator."),
        ["home.host_start_btn"] = ("⚡ 点击开启被控", "⚡ 點擊開啟被控", "⚡ Start Host"),
        ["home.host_running_btn"] = ("● 被控运行中 · 点击关闭", "● 被控執行中 · 點擊關閉", "● Active · Stop"),
        ["home.my_code_label"] = ("本机设备代码", "本機裝置代碼", "This Device Code"),
        ["home.my_pin_label"] = ("本机固定访问密码（点眼睛图标可自定义长密码）", "本機固定存取密碼（點眼睛圖示可自訂長密碼）", "Persistent Access Password (click eye icon to customize)"),
        ["home.custom_pin"] = ("自定义固定密码（支持 6–40 位）…", "自訂固定密碼（支援 6–40 位）…", "Set Custom Password (6–40 chars)…"),
        ["home.pin_eye_tip"] = ("点击显示/隐藏本机访问密码", "點擊顯示/隱藏本機存取密碼", "Show / hide access password"),
        ["home.regen_pin_btn"] = ("刷新密码 ▾", "重新整理密碼 ▾", "Refresh PIN ▾"),
        ["home.regen_6"] = ("刷新 6 位数字验证码", "重新整理 6 位數字驗證碼", "Generate 6-Digit PIN"),
        ["home.regen_8"] = ("生成 8 位高强度密码（跨网推荐）", "產生 8 位高強度密碼（跨網推薦）", "Generate 8-Char Strong Password"),
        ["home.copy_invite"] = ("复制邀请", "複製邀請", "Copy Invite"),
        ["home.copy_code_pin"] = ("复制代码与密码", "複製代碼與密碼", "Copy Code & PIN"),
        ["home.direct_ticket"] = ("🔗 直连串", "🔗 直連線串", "🔗 Direct Link"),
        ["home.direct_ticket_tip"] = ("未部署寻址服务器时，复制 openuu:// 连接串发给对方即可跨网穿透连接", "未部署尋址伺服器時，複製 openuu:// 連線串傳給對方即可跨網穿透連線", "Copy an openuu:// link to connect directly without a signaling server"),
        ["home.host_idle_hint"] = ("开启后支持异地与局域网设备连入（输错5次自动封禁防爆破）", "開啟後支援異地與區域網路裝置連入（輸錯 5 次自動封鎖防暴力破解）", "Allows LAN & WAN connections once enabled (locks after 5 wrong attempts)"),
        ["home.remote_ctrl_title"] = ("🚀  远程控制伙伴设备", "🚀  遠端控制夥伴裝置", "🚀  Remote Control"),
        ["home.pick_from_book"] = ("从设备簿选择 ▾", "從裝置簿選擇 ▾", "Saved Devices ▾"),
        ["home.partner_target_label"] = ("伙伴设备代码 / 跨网连接串 / IP或域名", "夥伴裝置代碼 / 跨網連線串 / IP或網域", "Device Code / openuu:// Link / IP"),
        ["home.partner_target_ph"] = ("输入 9 位设备码 / openuu:// / IP", "輸入 9 位裝置碼 / openuu:// / IP", "9-digit code / openuu:// / IP"),
        ["home.partner_target_tip"] = ("例如：601 550 599 或 openuu://… 或 192.168.1.10", "例如：601 550 599 或 openuu://… 或 192.168.1.10", "e.g. 601 550 599, openuu://..., or 192.168.1.10"),
        ["home.partner_pin_label"] = ("访问密码（已保存或已信任免填）", "存取密碼（已儲存或已信任免填）", "Access Password (optional if trusted)"),
        ["home.partner_pin_ph"] = ("可留空免密连接", "可留空免密連線", "Leave blank if trusted"),
        ["home.partner_pin_eye_tip"] = ("点击显示/隐藏访问密码", "點擊顯示/隱藏存取密碼", "Show / hide password"),
        ["home.direct_port_label"] = ("直连端口", "直連連接埠", "Direct Port"),
        ["home.connect_pick_apps"] = ("连接并挑应用", "連線並選應用", "Connect & Apps"),
        ["home.connecting_dots"] = ("⏳ 正在建立连接...", "⏳ 正在建立連線...", "⏳ Connecting..."),
        ["home.connect_desktop"] = ("🖥 直开远程桌面", "🖥 直開遠端桌面", "🖥 Remote Desktop"),
        ["home.connect_desktop_tip"] = ("连上后立即弹出对方整台电脑桌面窗口", "連上後立即彈出對方整台電腦桌面視窗", "Open the remote full desktop immediately after connecting"),
        ["home.quick_footer_hint"] = ("连接成功后将自动收录至「设备列表」，支持多台 Mac / Windows 受控机同时在线操控。", "連線成功後將自動收錄至「裝置清單」，支援多台 Mac / Windows 受控機同時線上操控。", "Connected devices are saved to Devices automatically. Control multiple Macs/PCs concurrently."),
        ["home.connecting_header_sec"] = ("⏳ 正在建立连接 · {0}   (已等待 {1}s)", "⏳ 正在建立連線 · {0}   (已等待 {1}s)", "⏳ Connecting · {0}   ({1}s)"),
        ["home.connecting_header"] = ("⏳ 正在建立连接 · {0}", "⏳ 正在建立連線 · {0}", "⏳ Connecting · {0}"),
        ["home.lan_strip_title"] = ("⚡ 同局域网在线设备（<2ms 极速直连）", "⚡ 同區域網路線上裝置（<2ms 極速直連）", "⚡ LAN Devices Online (<2ms Direct)"),
        ["home.active_sessions_heading"] = ("当前并行操控中的设备 ({0})", "目前並行操控中的裝置 ({0})", "Active Remote Sessions ({0})"),
        ["home.manage_all_windows"] = ("进入设备列表管理全部窗口 ➔", "進入裝置清單管理全部視窗 ➔", "Manage All in Devices ➔"),
        ["home.recent_devices_title"] = ("★ 常用受控设备（免输一键连）", "★ 常用受控裝置（免輸一鍵連）", "★ Frequent Devices (1-Click Connect)"),
        ["home.manage_all"] = ("管理全部", "管理全部", "Manage All"),
        ["home.manage_all_count"] = ("管理全部 ({0})", "管理全部 ({0})", "Manage All ({0})"),
        ["home.quick_connect_btn"] = ("一键连", "一鍵連", "Connect"),
        ["home.desktop_short"] = ("桌面", "桌面", "Desktop"),
        ["home.open_win_count"] = ("已打开 {0} 个窗口", "已開啟 {0} 個視窗", "{0} window(s) open"),
        ["home.audio_muted"] = ("🔇 已静音", "🔇 已靜音", "🔇 Muted"),
        ["home.audio_on"] = ("🔊 远端声音", "🔊 遠端聲音", "🔊 Remote Audio"),
        ["home.audio_tip"] = ("开关本机接收远端电脑的声音", "開關本機接收遠端電腦的聲音", "Toggle receiving audio from the remote computer"),
        ["home.mute_host_chk"] = ("被控端静音", "被控端靜音", "Mute Host"),
        ["home.mute_host_tip"] = ("开启后远控播放声音时被控端电脑扬声器自动静音，断开后自动恢复", "開啟後遠控播放聲音時被控端電腦揚聲器自動靜音，中斷後自動恢復", "Automatically mute the remote computer's speakers while streaming audio"),
        ["home.refresh_apps"] = ("刷新应用", "重新整理應用", "Refresh Apps"),
        ["home.full_desktop"] = ("整屏桌面", "全螢幕桌面", "Full Desktop"),
        ["home.connecting_step_sec"] = ("⏳ {0}  （已等待 {1}s）", "⏳ {0}  （已等待 {1}s）", "⏳ {0}  ({1}s)"),
        ["home.syncing_apps"] = ("🔄 已建立安全加密连接，正在同步远端可共享应用列表...", "🔄 已建立安全加密連線，正在同步遠端可共享應用清單...", "🔄 Encrypted connection established. Loading shareable apps..."),

        // Page 2: Device List
        ["dev.search_ph"] = ("🔍 搜索备注名 / 设备码 / IP...", "🔍 搜尋備註名 / 裝置碼 / IP...", "🔍 Search alias / code / IP..."),
        ["dev.search_tip"] = ("搜索备注名 / 设备码 / IP...", "搜尋備註名 / 裝置碼 / IP...", "Search by alias, device code, or IP..."),
        ["dev.refresh_online"] = ("↻ 刷新在线状态", "↻ 重新整理線上狀態", "↻ Refresh Online Status"),
        ["dev.empty_title"] = ("尚未添加受控设备", "尚未新增受控裝置", "No Saved Devices Yet"),
        ["dev.empty_nomatch"] = ("没有匹配的设备", "沒有符合的裝置", "No Matching Devices"),
        ["dev.empty_desc"] = ("将家里、公司或服务器的 Mac / Windows 电脑添加到设备列表，保存备注名与密码后即可随时一键并发操控。", "將家裡、公司或伺服器的 Mac / Windows 電腦新增到裝置清單，儲存備註名與密碼後即可隨時一鍵並發操控。", "Add your home, office, or server computers here with saved names and passwords for 1-click concurrent control."),
        ["dev.add_first"] = ("＋ 添加第一台受控设备", "＋ 新增第一台受控裝置", "+ Add First Device"),
        ["dev.drawer_title"] = ("并行操控工作台:", "並行操控工作台:", "Active Workspace:"),
        ["dev.drawer_refresh"] = ("刷新应用列表", "重新整理應用清單", "Refresh Apps"),
        ["dev.unstar_tip"] = ("取消星标置顶", "取消星標置頂", "Unpin favorite"),
        ["dev.star_tip"] = ("星标置顶", "星標置頂", "Pin as favorite"),
        ["dev.remove_tip"] = ("从设备列表移除", "從裝置清單移除", "Remove device"),
        ["dev.status_controlling"] = ("● 操控中 · {0}", "● 操控中 · {0}", "● Controlling · {0}"),
        ["dev.status_connected"] = ("已连接", "已連線", "Connected"),
        ["dev.status_connecting"] = ("正在建立连接...", "正在建立連線...", "Connecting..."),
        ["dev.saved_pw_tag"] = (" · 已记住密码", " · 已記住密碼", " · Saved PIN"),
        ["dev.pick_apps_count"] = ("挑应用 ({0})", "選應用 ({0})", "Apps ({0})"),
        ["dev.remote_desktop"] = ("远程桌面", "遠端桌面", "Desktop"),
        ["dev.one_click_conn"] = ("⚡ 一键连接", "⚡ 一鍵連線", "⚡ Connect"),
        ["dev.drawer_conn_sec"] = ("⏳ 正在连接 {0}：{1} （已等待 {2}s）", "⏳ 正在連線 {0}：{1} （已等待 {2}s）", "⏳ Connecting to {0}: {1} ({2}s)"),
        ["dev.drawer_conn"] = ("⏳ 正在连接 {0}：{1}", "⏳ 正在連線 {0}：{1}", "⏳ Connecting to {0}: {1}"),
        ["dev.drawer_syncing"] = ("正在同步 {0} 上的可共享应用列表...", "正在同步 {0} 上的可共享應用清單...", "Loading shareable apps on {0}..."),
        ["dev.app_win_count"] = ("{0} 个窗口", "{0} 個視窗", "{0} win"),

        // Device Book Store
        ["online.lan"] = ("局域网在线", "區域網路線上", "LAN Online"),
        ["online.wan"] = ("远程在线", "遠端線上", "Remote Online"),
        ["online.offline"] = ("离线/待机", "離線/待機", "Offline"),
        ["tail.sample"] = ("显示检测时 Tailscale 报告的线路。连接期间可能在直连和中继之间切换。", "顯示檢測時 Tailscale 回報的線路。連線期間可能在直連與中繼間切換。", "This is the path Tailscale reported during the test. It can switch between direct and relayed connections."),
        ["tail.not_found"] = ("未找到可用的 Tailscale 设备。请检查两端登录状态、网络权限和设备码。", "找不到可用的 Tailscale 裝置。請檢查兩端登入狀態、網路權限與裝置碼。", "No matching Tailscale peer. Check sign-in, network access and the device code."),
        ["tail.ambiguous"] = ("多台 Tailscale 设备匹配。请在设置中选择设备或输入其私网 IP。", "多台 Tailscale 裝置符合。請在設定選擇裝置或輸入其私網 IP。", "Several Tailscale peers match. Pick a device in Settings or enter its tailnet IP."),
        ["tail.mismatch"] = ("Tailscale 设备身份不符，已停止连接。请核对设备。", "Tailscale 裝置身分不符，已停止連線。請核對裝置。", "Tailscale device identity mismatch. Verify the device before reconnecting."),
        ["tail.lookup"] = ("设备码查询失败。请检查寻址服务或输入 Tailscale 私网 IP。", "裝置碼查詢失敗。請檢查尋址服務或輸入 Tailscale 私網 IP。", "Device code lookup failed. Check the coordinator or enter the tailnet IP."),
        ["tail.off"] = ("关闭", "關閉", "Off"),
        ["tail.system"] = ("系统客户端", "系統用戶端", "System client"),
        ["tail.plugin"] = ("独立插件", "獨立外掛程式", "Standalone plugin"),
        ["tail.only"] = ("新建远控连接仅用 Tailscale", "新建遠端連線僅用 Tailscale", "Use only Tailscale for new connections"),
        ["tail.hint"] = ("在同一 Tailscale 网络中，可用 9 位设备码和访问密码连接。必要时通过 OpenUU 寻址服务核对身份。仅用模式不会回退到其他远控线路。", "在同一 Tailscale 網路中，可用 9 位裝置碼與存取密碼連線。必要時透過 OpenUU 尋址服務核對身分。僅用模式不會切換至其他遠端連線。", "Use your 9-digit code and password on the same tailnet. OpenUU may look up device identity. Tailscale-only connections never fall back to other routes."),
        ["tail.service"] = ("Windows 服务接管被控时，独立插件仅用于控制其他设备。无人值守被控请使用系统 Tailscale。", "Windows 服務接管被控時，獨立外掛程式僅用於控制其他裝置。無人值守請使用系統 Tailscale。", "While the Windows service hosts, the standalone plugin is for outgoing sessions only. Use system Tailscale for unattended hosting."),
        ["tail.starting"] = ("正在连接…", "正在連線…", "Connecting…"),
        ["tail.ready"] = ("已连接", "已連線", "Connected"),
        ["tail.pending"] = ("Tailscale 确认中", "Tailscale 確認中", "Tailscale · checking"),
        ["tail.direct"] = ("Tailscale 直连", "Tailscale 直連", "Tailscale direct"),
        ["tail.relay"] = ("Tailscale 中继", "Tailscale 中繼", "Tailscale relay"),
        ["tail.iroh"] = ("Iroh 直连", "Iroh 直連", "Iroh direct"),
        ["tail.openuu"] = ("OpenUU 中继", "OpenUU 中繼", "OpenUU relay"),
        ["tail.login"] = ("等待登录", "等待登入", "Waiting for sign-in"),
        ["tail.approval"] = ("等待网络管理员批准", "等待網路管理員批准", "Waiting for admin approval"),
        ["tail.unavailable"] = ("连接不可用，请检查网络后重试", "連線不可用，請檢查網路後重試", "Unavailable. Check your network and retry."),
        ["tail.no_cli"] = ("未找到系统客户端，请安装 Tailscale 或选择独立插件", "未找到系統用戶端，請安裝 Tailscale 或選擇獨立外掛程式", "Install the Tailscale client or choose the standalone plugin."),
        ["tail.system_login"] = ("请在系统 Tailscale 中登录并连接", "請在系統 Tailscale 登入並連線", "Sign in and connect in the Tailscale app."),
        ["tail.missing"] = ("插件未安装", "尚未安裝外掛程式", "Plugin not installed"),
        ["tail.no_build"] = ("此构建未提供插件校验信息", "此版本未提供外掛程式驗證資訊", "This build has no verified plugin."),
        ["tail.verify"] = ("插件版本或校验值不符，请重新安装", "外掛程式版本或驗證碼不符，請重新安裝", "Plugin verification failed. Reinstall the matching version."),
        ["tail.browser"] = ("浏览器未打开，请重试", "瀏覽器未開啟，請重試", "Could not open browser. Retry sign-in."),
        ["tail.signin"] = ("登录 Tailscale", "登入 Tailscale", "Sign in to Tailscale"),
        ["tail.signout"] = ("退出插件账号", "登出外掛程式帳號", "Sign out of plugin"),
        ["tail.install"] = ("下载并安装", "下載並安裝", "Download and install"),
        ["tail.file"] = ("从文件安装", "從檔案安裝", "Install from file"),
        ["tail.uninstall"] = ("卸载插件", "移除外掛程式", "Uninstall plugin"),
        ["tail.retry"] = ("重试", "重試", "Retry"),
        ["tail.busy"] = ("正在处理，请稍候…", "處理中，請稍候…", "Working…"),
        ["tail.failed"] = ("操作失败。请检查网络或选择当前版本的 Windows x64 插件。", "操作失敗。請檢查網路或選擇目前版本的 Windows x64 外掛程式。", "Could not complete the operation. Check your connection or choose the matching Windows x64 plugin."),
        ["tail.peer"] = ("填入设备地址", "填入裝置位址", "Use peer address"),
        ["tier.lan"] = ("局域网直连", "區域網路直連", "LAN Direct"),
        ["tier.p2p"] = ("P2P 直连", "P2P 直連", "P2P Direct"),
        ["tier.relay"] = ("中继保底", "中繼備援", "Relay"),
        ["book.ticket_with_code"] = ("{0} (直连串)", "{0} (直連線串)", "{0} (Direct Link)"),
        ["book.ticket_only"] = ("跨网直连串 (openuu://…)", "跨網直連線串 (openuu://…)", "Direct Link (openuu://...)"),
        ["book.default_pc"] = ("远程电脑", "遠端電腦", "Remote PC"),
        ["book.default_device"] = ("远程设备 ({0})", "遠端裝置 ({0})", "Remote Device ({0})"),

        // Page 3: Security & Quality
        ["sec.capture_title"] = ("画面流畅度与被控窗口捕获", "畫面流暢度與被控視窗擷取", "Smoothness & Window Capture"),
        ["sec.default_quality_label"] = ("默认画质档位:", "預設畫質檔位:", "Default Quality:"),
        ["quality.auto"] = ("自动", "自動", "Auto"),
        ["quality.high"] = ("原画", "原畫", "Original"),
        ["quality.locked"] = ("锁原画", "鎖原畫", "Locked Original"),
        ["quality.balanced"] = ("均衡", "均衡", "Balanced"),
        ["quality.smooth"] = ("流畅", "流暢", "Smooth"),
        ["quality.low"] = ("极速", "極速", "Fast"),
        ["quality.auto.detail"] = ("智能降画质提速（随网络延迟自动调节）", "智慧降畫質提速（隨網路延遲自動調節）", "Adaptive quality based on network latency"),
        ["quality.high.detail"] = ("高清锐利（最高 2560P · 60帧）", "高清銳利（最高 2560P · 60fps）", "Crisp HD (up to 2560P · 60 FPS)"),
        ["quality.locked.detail"] = ("固定分辨率（长边最高 2560 像素），带宽不足时降帧", "固定解析度（長邊最高 2560 像素），頻寬不足時降低幀率", "Fixed resolution up to 2560 px on the long edge. FPS drops on slow links."),
        ["quality.balanced.detail"] = ("清晰均衡（1080P · 45帧）", "清晰均衡（1080P · 45fps）", "Balanced clarity (1080P · 45 FPS)"),
        ["quality.smooth.detail"] = ("降画质省流（720P · 30帧）", "降畫質省流（720P · 30fps）", "Data saver (720P · 30 FPS)"),
        ["quality.low.detail"] = ("弱网超低码率（540P · 24帧）", "弱網超低位元率（540P · 24fps）", "Ultra-low bitrate (540P · 24 FPS)"),
        ["sec.max_fps_label"] = ("最高帧率档位:", "最高幀率檔位:", "Max Frame Rate:"),
        ["sec.fps30"] = ("30 FPS (省流最稳)", "30 FPS (省流最穩)", "30 FPS (Saver)"),
        ["sec.fps45"] = ("45 FPS (均衡推荐)", "45 FPS (均衡推薦)", "45 FPS (Balanced)"),
        ["sec.fps60"] = ("60 FPS (局域网丝滑)", "60 FPS (區域網路絲滑)", "60 FPS (Ultra)"),
        ["sec.dyn_res"] = ("动态分辨率加速（高速滚动/跨网中继时智能调节采样，静止恢复超清锐利文字）", "動態解析度加速（高速捲動/跨網中繼時智慧調節取樣，靜止恢復超清銳利文字）", "Dynamic resolution boost (adapts while scrolling/relayed; restores crisp text at rest)"),
        ["sec.debug_hud"] = ("显示画面调试浮窗（远程窗口左下角展示 H.264/HEVC、实时码率与解码耗时）", "顯示畫面除錯浮窗（遠端視窗左下角展示 H.264/HEVC、即時碼率與解碼耗時）", "Show video debug HUD (codec, bitrate, FPS, and decode latency overlay)"),
        ["sec.synergy_title"] = ("多机键鼠、远端音频与剪贴板无缝协同", "多機鍵鼠、遠端音訊與剪貼簿無縫協同", "Input, Remote Audio & Clipboard Synergy"),
        ["sec.remote_audio"] = ("远端音频实时传输（将当前远控应用或整屏桌面声音实时传至控制端）", "遠端音訊即時傳輸（將目前遠控應用或全螢幕桌面聲音即時傳至控制端）", "Stream remote audio (forward app or full desktop audio to controller)"),
        ["sec.mute_host_audio"] = ("远控传声时被控端电脑自动静音（断开远控后自动恢复本机外放）", "遠控傳聲時被控端電腦自動靜音（中斷遠控後自動恢復本機外放）", "Auto-mute host speakers while streaming audio (restored on disconnect)"),
        ["sec.clipboard_sync"] = ("跨多机双向剪贴板同步（复制文字 / 图片 / 文件自动同步至所有已连设备）", "跨多機雙向剪貼簿同步（複製文字 / 圖片 / 檔案自動同步至所有已連裝置）", "Bidirectional clipboard sync (auto-sync text, images & files across hosts)"),
        ["sec.notif_sync"] = ("远端消息通知横幅与本地任务栏独立图标未读红点同步", "遠端訊息通知橫幅與本機工作列獨立圖示未讀紅點同步", "Sync remote notification banners and taskbar unread badge counts"),
        ["sec.map_ctrl_cmd"] = ("操控 Mac 时智能将 Ctrl 快捷键映射为 Mac Command (⌘) 键（复制/粘贴/撤销/全选与 Windows 习惯一致）", "操控 Mac 時智慧將 Ctrl 快速鍵對應為 Mac Command (⌘) 鍵（複製/貼上/復原/全選與 Windows 習慣一致）", "Map Ctrl shortcuts to Mac Command (⌘) when controlling macOS"),
        ["sec.silent_click"] = ("静默点击模式（点击后归位本机光标）", "靜默點擊模式（點擊後歸位本機游標）", "Silent click mode (restore host cursor after click)"),
        ["sec.hover_cursor"] = ("同步远端光标形状", "同步遠端游標形狀", "Sync remote cursor shape"),
        ["sec.prevent_sleep"] = ("被控期间阻止休眠息屏", "被控期間阻止休眠熄屏", "Prevent sleep while hosting"),
        ["sec.env_title"] = ("本机作为 Windows 被控端环境状态", "本機作為 Windows 被控端環境狀態", "Windows Host Environment Status"),
        ["sec.env_dwm"] = ("✅  DWM 独立窗口合成捕获 (PW_RENDERFULLCONTENT) + DXGI 高速桌面复制：已就绪（无需额外弹窗授权）", "✅  DWM 獨立視窗合成擷取 (PW_RENDERFULLCONTENT) + DXGI 高速桌面複製：已就緒（無需額外彈窗授權）", "✅  DWM per-window capture + DXGI Desktop Duplication: Ready"),
        ["sec.env_mf"] = ("✅  Media Foundation 低延迟 H.264 / HEVC 编解码管线：已就绪", "✅  Media Foundation 低延遲 H.264 / HEVC 編解碼管線：已就緒", "✅  Media Foundation low-latency H.264 / HEVC pipeline: Ready"),
        ["sec.env_uipi_std"] = ("ℹ  管理员窗口控制权限 (UIPI)：当前以普通用户运行（可正常操控微信/浏览器/常规软件；如需操控管理员窗口可提权重启）", "ℹ  管理員視窗控制權限 (UIPI)：目前以一般使用者執行（可正常操控一般軟體；如需操控管理員視窗可提權重啟）", "ℹ  Elevated window input (UIPI): Running as standard user (restart as Admin to control elevated apps)"),
        ["sec.env_uipi_admin"] = ("✅  管理员窗口控制权限 (UIPI)：已处于管理员权限（可操控本机所有管理员窗口与系统工具）", "✅  管理員視窗控制權限 (UIPI)：已處於系統管理員權限（可操控本機所有管理員視窗與系統工具）", "✅  Elevated window input (UIPI): Running as Administrator (full control over all windows)"),
        ["sec.relaunch_admin_btn"] = ("以管理员重启", "以管理員重啟", "Restart as Admin"),
        ["sec.trusted_heading"] = ("已信任免密证书设备白名单 ({0})", "已信任免密憑證裝置白名單 ({0})", "Trusted Certificate Whitelist ({0})"),
        ["sec.revoke_trust"] = ("撤销免密授权", "撤銷免密授權", "Revoke Trust"),
        ["sec.update_title"] = ("版本维护与自动更新", "版本維護與自動更新", "Version & Auto-Update"),
        ["sec.update_policy_label"] = ("自动检查策略：", "自動檢查策略：", "Auto-Check Policy:"),
        ["sec.update_channel_label"] = ("更新通道：", "更新通道：", "Update Channel:"),

        // Page 4: Network & Logs
        ["net.wan_title"] = ("跨网连接与服务域名配置（局域网 mDNS ➔ 原生公网 IPv6 ➔ STUN 打洞 ➔ 专属中继）", "跨網連線與服務網域設定（區域網路 mDNS ➔ 原生公網 IPv6 ➔ STUN 打洞 ➔ 專屬中繼）", "WAN Routing & Server Configuration (LAN mDNS ➔ IPv6 ➔ STUN P2P ➔ Relay)"),
        ["net.coord_label"] = ("设备码寻址 (Coord):", "裝置碼尋址 (Coord):", "Signaling (Coord):"),
        ["net.relay_label"] = ("打洞与中继 (Relay):", "打洞與中繼 (Relay):", "Traversal (Relay):"),
        ["net.token_label"] = ("中继鉴权 Token:", "中繼驗證 Token:", "Relay Auth Token:"),
        ["net.token_ph"] = ("可选鉴权令牌", "選填驗證權杖", "Optional auth token"),
        ["net.allow_insecure"] = ("允许自签 TLS 证书", "允許自簽 TLS 憑證", "Allow self-signed TLS"),
        ["net.direct_interface"] = ("允许 P2P 通过物理网卡直连", "允許 P2P 透過實體網卡直連", "Allow direct P2P over physical adapters"),
        ["net.direct_interface_hint"] = (
            "默认跟随系统路由。开启后可能绕过本机代理或 VPN，向 STUN 服务器和对端公开真实公网 IP。探测失败会自动回退。保存后请重启 OpenUU 及其后台服务（如已启用）。",
            "預設跟隨系統路由。開啟後可能繞過本機代理或 VPN，向 STUN 伺服器和對端公開真實公網 IP。探測失敗會自動回退。儲存後請重新啟動 OpenUU 及其背景服務（如已啟用）。",
            "Uses system routing by default and if probing fails. Enabling this may bypass your proxy or VPN and reveal your public IP to STUN servers and peers. After saving, restart OpenUU and its background service if enabled."),
        ["net.use_public"] = ("使用公共服务域名", "使用公共服務網域", "Use Public Servers"),
        ["net.save_btn"] = ("保存网络配置", "儲存網路設定", "Save Network Config"),
        ["net.selfhost_title"] = ("🖧  自建专属机房 · AI 自动部署提示词", "🖧  自建專屬機房 · AI 自動部署提示詞", "🖧  Self-Host Relay · AI Deployment Prompt"),
        ["net.prompt_copied_badge"] = ("  ✓ 已复制提示词", "  ✓ 已複製提示詞", "  ✓ Prompt Copied"),
        ["net.copy_prompt_btn"] = ("仅复制提示词", "僅複製提示詞", "Copy Prompt"),
        ["net.copy_open_gh_btn"] = ("复制提示词并打开 GitHub", "複製提示詞並開啟 GitHub", "Copy & Open GitHub"),
        ["net.log_copied_gh"] = ("[自建机房] 已复制 AI 部署提示词并打开 GitHub 仓库页面", "[自建機房] 已複製 AI 部署提示詞並開啟 GitHub 倉庫頁面", "[Self-Host] Copied AI deploy prompt and opened GitHub"),
        ["net.log_copied_only"] = ("[自建机房] 已复制 AI 部署提示词，可直接发送给 AI 助手自动部署", "[自建機房] 已複製 AI 部署提示詞，可直接傳送給 AI 助手自動部署", "[Self-Host] Copied AI deploy prompt to clipboard"),
        ["net.logs_title"] = ("实时分级诊断日志", "即時分級診斷日誌", "Real-Time Diagnostic Logs"),
        ["net.copy_report"] = ("复制诊断报告", "複製診斷報告", "Copy Report"),
        ["net.open_log_dir"] = ("打开日志目录", "開啟日誌目錄", "Open Log Folder"),
        ["net.selfhost_prompt"] = (
            """
            请帮我部署一套私有的 OpenUU 跨网寻址（Coord）与打洞中继（Relay）服务器。
            开源仓库地址：https://github.com/onekb/OpenUU （请先拉取或阅读仓库下的 deploy/ 目录与 README.md）。

            部署要求：
            1. 云服务器方案请参考 `deploy/docker-compose.yml`、`deploy/Dockerfile.coord` 与 `deploy/Caddyfile`；零暴露公网 IP 方案请参考 `deploy/cloudflare-worker` 与 `deploy/cloudflare-relay-worker`（Cloudflare Workers + D1 + Tunnel）。
            2. 先向我确认服务器 SSH 信息与解析好的 Coord / Relay 二级域名（或是否采用纯 IP 自签证书 / Cloudflare 方案）。
            3. 自动完成容器构建启动、HTTPS 证书签发、端口放行（TCP 80/443，UDP 443/3478/7842）及中继鉴权 Bearer Token 配置，并验证 `/health` 接口返回正常。
            4. 部署完成后，直接输出需要填入 OpenUU「网络与日志」页面的三项配置：设备码寻址 (Coord URL)、打洞与中继 (Relay URL)、中继鉴权 Token。
            """,
            """
            請幫我部署一套私有的 OpenUU 跨網尋址（Coord）與打洞中繼（Relay）伺服器。
            開源倉庫網址：https://github.com/onekb/OpenUU （請先拉取或閱讀倉庫下的 deploy/ 目錄與 README.md）。

            部署需求：
            1. 雲端伺服器方案請參考 `deploy/docker-compose.yml`、`deploy/Dockerfile.coord` 與 `deploy/Caddyfile`；零暴露公網 IP 方案請參考 `deploy/cloudflare-worker` 與 `deploy/cloudflare-relay-worker`（Cloudflare Workers + D1 + Tunnel）。
            2. 先向我確認伺服器 SSH 資訊與解析好的 Coord / Relay 子網域（或是否採用純 IP 自簽憑證 / Cloudflare 方案）。
            3. 自動完成容器建置啟動、HTTPS 憑證簽發、連接埠放行（TCP 80/443，UDP 443/3478/7842）及中繼驗證 Bearer Token 設定，並驗證 `/health` 介面回傳正常。
            4. 部署完成後，直接輸出需要填入 OpenUU「網路與日誌」頁面的三項設定：裝置碼尋址 (Coord URL)、打洞與中繼 (Relay URL)、中繼驗證 Token。
            """,
            """
            Please help me deploy a private OpenUU WAN Signaling (Coord) and Traversal Relay server.
            Repository: https://github.com/onekb/OpenUU (please review the deploy/ directory and README.md first).

            Requirements:
            1. For VPS deployment, follow `deploy/docker-compose.yml`, `deploy/Dockerfile.coord`, and `deploy/Caddyfile`; for zero-exposed-IP deployment, follow `deploy/cloudflare-worker` and `deploy/cloudflare-relay-worker` (Cloudflare Workers + D1 + Tunnel).
            2. Confirm my server SSH details and DNS records for the Coord / Relay subdomains (or IP self-signed / Cloudflare mode) before making changes.
            3. Build and start the services, issue HTTPS certificates, open required ports (TCP 80/443, UDP 443/3478/7842), configure the relay Bearer Token, and verify `/health` responds normally.
            4. When done, output the three values to paste into OpenUU's "Network & Logs" tab: Signaling (Coord URL), Traversal (Relay URL), and Relay Auth Token.
            """
        ),

        // Log Levels
        ["log.debug"] = ("全部 (DEBUG+)", "全部 (DEBUG+)", "All (DEBUG+)"),
        ["log.info"] = ("常规 (INFO+)", "一般 (INFO+)", "Info (INFO+)"),
        ["log.warn"] = ("警告 (WARN+)", "警告 (WARN+)", "Warn (WARN+)"),
        ["log.error"] = ("仅错误 (ERROR)", "僅錯誤 (ERROR)", "Errors Only"),

        // Updater & Update Dialog
        ["upd.channel.stable"] = ("稳定版（推荐）", "穩定版（推薦）", "Stable (Recommended)"),
        ["upd.channel.beta"] = ("测试版（Beta，含实验性功能）", "測試版（Beta，含實驗性功能）", "Beta (Experimental)"),
        ["upd.sheet.beta_badge"] = ("测试版 Beta", "測試版 Beta", "Beta"),
        ["upd.policy.launch_daily"] = ("打开时与每天自动检查（推荐）", "開啟時與每天自動檢查（推薦）", "On Launch & Daily (Recommended)"),
        ["upd.policy.daily"] = ("每天自动检查一次", "每天自動檢查一次", "Once Daily"),
        ["upd.policy.manual"] = ("仅手动检查", "僅手動檢查", "Manual Only"),
        ["upd.current_ver_full"] = ("当前客户端版本：{0}", "目前用戶端版本：{0}", "Current Version: {0}"),
        ["upd.status_not_checked"] = ("  ·  尚未检查更新", "  ·  尚未檢查更新", "  ·  Not checked yet"),
        ["upd.status.current"] = ("当前版本 {0}", "目前版本 {0}", "Current {0}"),
        ["upd.status.last_checked"] = ("上次检查：{0}", "上次檢查：{0}", "Last checked: {0}"),
        ["upd.status.checking"] = ("正在检查新版本...", "正在檢查新版本...", "Checking for updates..."),
        ["upd.status.found"] = ("发现新版本 {0}（当前 {1}）", "發現新版本 {0}（目前 {1}）", "Update {0} available (current {1})"),
        ["upd.status.latest"] = ("当前已是最新版本 ({0})", "目前已是最新版本 ({0})", "Up to date ({0})"),
        ["upd.status.failed"] = ("检查更新失败：{0}", "檢查更新失敗：{0}", "Update check failed: {0}"),
        ["upd.err.unreachable"] = ("无法连接更新服务器", "無法連線更新伺服器", "Cannot reach update server"),
        ["upd.dl.connecting"] = ("正在连接下载节点...", "正在連線下載節點...", "Connecting to download server..."),
        ["upd.mirror.testing"] = ("正在测速下载线路…", "正在測速下載線路…", "Testing download mirrors…"),
        ["upd.mirror.selected"] = ("最快线路：{0}", "最快線路：{0}", "Fastest mirror: {0}"),
        ["upd.mirror.untested"] = ("测速未完成，正在尝试 {0}", "測速未完成，正在嘗試 {0}", "Speed test inconclusive — trying {0}"),
        ["upd.mirror.fallback"] = ("已切换到备用线路：{0}", "已切換到備用線路：{0}", "Switched to backup mirror: {0}"),
        ["upd.mirror.ms"] = ("{0} ms", "{0} ms", "{0} ms"),
        ["upd.mirror.outpaced"] = ("较慢", "較慢", "Slower"),
        ["upd.mirror.unreachable"] = ("不可用", "無法連線", "Unreachable"),
        ["upd.mirror.fastest"] = ("最快", "最快", "Fastest"),
        ["upd.dl.progress"] = ("正在下载更新包：{0:F1} / {1:F1} MB ({2:F0}%)", "正在下載更新套件：{0:F1} / {1:F1} MB ({2:F0}%)", "Downloading update: {0:F1} / {1:F1} MB ({2:F0}%)"),
        ["upd.dl.progress_unknown"] = ("正在下载更新包：{0:F1} MB...", "正在下載更新套件：{0:F1} MB...", "Downloading update: {0:F1} MB..."),
        ["upd.dl.verifying"] = ("正在校验安装包完整性 (SHA-256)...", "正在驗證安裝套件完整性 (SHA-256)...", "Verifying package integrity (SHA-256)..."),
        ["upd.dl.sha_mismatch"] = ("安装包 SHA-256 校验不一致，已中止覆盖更新。", "安裝套件 SHA-256 驗證不一致，已中止覆蓋更新。", "Package SHA-256 mismatch. Update aborted."),
        ["upd.dl.silent_upgrade"] = ("正在静默升级新版本 ({0}) 并自动重启...", "正在靜默升級新版本 ({0}) 並自動重啟...", "Installing update ({0}) and restarting..."),
        ["upd.dl.extracting"] = ("正在解压新版本文件...", "正在解壓縮新版本檔案...", "Extracting update files..."),
        ["upd.dl.replacing"] = ("正在替换新版本 ({0}) 并自动重启...", "正在替換新版本 ({0}) 並自動重啟...", "Applying update ({0}) and restarting..."),
        ["upd.dl.failed"] = ("自动更新失败：{0}（可点击「浏览器下载」手动解压覆盖）", "自動更新失敗：{0}（可點擊「瀏覽器下載」手動安裝）", "Auto-update failed: {0} (use \"Browser Download\" to update manually)"),
        ["upd.log.skipped"] = ("[更新] 已忽略版本 v{0}", "[更新] 已忽略版本 v{0}", "[Update] Skipped v{0}"),
        ["upd.log.found"] = ("[更新] 发现新版本 {0}", "[更新] 發現新版本 {0}", "[Update] Found new version {0}"),
        ["upd.log.check_fail"] = ("[更新] 检查更新失败: {0}", "[更新] 檢查更新失敗: {0}", "[Update] Check failed: {0}"),
        ["upd.log.auto_err"] = ("[更新] 自动更新异常: {0}", "[更新] 自動更新異常: {0}", "[Update] Auto-update error: {0}"),
        ["upd.btn.view_upgrade"] = ("查看更新内容 / 一键更新", "檢視更新內容 / 一鍵更新", "Release Notes / Update"),
        ["upd.btn.view_notes"] = ("查看版本说明", "檢視版本說明", "View Release Notes"),
        ["upd.btn.checking"] = ("正在检查...", "正在檢查...", "Checking..."),
        ["upd.btn.check_now"] = ("立即检查更新", "立即檢查更新", "Check for Updates"),
        ["upd.dlg.title"] = ("OpenUU 版本更新", "OpenUU 版本更新", "OpenUU Software Update"),
        ["upd.dlg.notes_title"] = ("更新内容说明", "更新內容說明", "Release Notes"),
        ["upd.dlg.cancel_dl"] = ("取消下载", "取消下載", "Cancel"),
        ["upd.dlg.skip"] = ("忽略此版本", "忽略此版本", "Skip Version"),
        ["upd.dlg.browser"] = ("浏览器下载", "瀏覽器下載", "Browser Download"),
        ["upd.dlg.one_click"] = ("⬇ 一键下载并重启更新", "⬇ 一鍵下載並重啟更新", "⬇ Download & Restart"),
        ["upd.dlg.installing"] = ("正在更新...", "正在更新...", "Updating..."),
        ["upd.dlg.recheck"] = ("🔄 重新检查更新", "🔄 重新檢查更新", "🔄 Check Again"),
        ["upd.dlg.found_heading"] = ("发现新版本 {0}", "發現新版本 {0}", "Update {0} Available"),
        ["upd.dlg.meta_ver"] = ("当前版本：{0}", "目前版本：{0}", "Current: {0}"),
        ["upd.dlg.meta_date"] = ("发布日期：{0}", "發布日期：{0}", "Released: {0}"),
        ["upd.dlg.meta_size"] = ("安装包：{0}", "安裝套件：{0}", "Size: {0}"),
        ["upd.dlg.no_notes"] = ("暂无详细更新说明，可点击左下角前往 GitHub Releases 查看完整变更记录。", "尚無詳細更新說明，可點擊左下角前往 GitHub Releases 檢視完整變更記錄。", "No release notes provided. Visit GitHub Releases for full details."),

        // Anti-Fraud Warning Dialog
        ["fraud.title"] = ("防诈骗安全警示", "防詐騙安全警示", "Anti-Scam Security Warning"),
        ["fraud.subtitle"] = ("开启本机被控前，请务必仔细阅读以下反诈提醒", "開啟本機被控前，請務必仔細閱讀以下防詐提醒", "Please read carefully before allowing remote control of this PC"),
        ["fraud.banner"] = ("凡是陌生人要求您安装或使用本程序开启远程控制，100% 是电信网络诈骗！谨防受骗！", "凡是陌生人要求您安裝或使用本程式開啟遠端控制，100% 是電信網路詐騙！謹防受騙！", "If any stranger asks you to install or enable remote control, it is 100% a scam! Stay alert!"),
        ["fraud.p1_title"] = ("• 公检法等国家公权力机关绝不会让您使用本程序！", "• 檢警司法等公權力機關絕不會讓您使用本程式！", "• Law enforcement and government agencies will NEVER ask for remote access!"),
        ["fraud.p1_body"] = ("公安、检察院、法院、银保监、税务等任何机关绝不会“线上办案”，更不会以涉嫌违法、安全账户清查、征信修复等名义要求您开启屏幕共享或远程控制。", "警方、檢察官、法院、金管或稅務等任何機關絕不會「線上辦案」，更不會以涉案清查或安全帳戶為由要求您開啟螢幕共享或遠端控制。", "Police, courts, tax authorities, and banks will never handle cases remotely or ask for screen sharing to verify accounts or fix credit."),
        ["fraud.p2_title"] = ("• 陌生“客服 / 理赔 / 退订扣费”引导远控统统都是骗子！", "• 陌生「客服 / 理賠 / 取消扣款」引導遠控全都是詐騙！", "• Strangers claiming to be \"Support / Refunds / Cancel Subscription\" are scammers!"),
        ["fraud.p2_body"] = ("凡自称“关闭微信/抖音百万保障或保险自动扣费、电商快递理赔、机票退改签、网贷提额、刷单返利”并引导开启被控的，请立即挂断电话！", "凡自稱「取消保險自動扣款、網購退款理賠、機票改簽、解除分期」並引導開啟遠控的，請立即掛斷電話！", "Hang up immediately if anyone claims you must enable remote access to cancel auto-billing, process refunds, change flights, or resolve delivery issues."),
        ["fraud.p3_title"] = ("• 开启被控等同交出电脑画面与键鼠控制权", "• 開啟被控等同交出電腦畫面與鍵鼠控制權", "• Enabling Host grants full screen visibility and keyboard/mouse control"),
        ["fraud.p3_body"] = ("请仅对您本人设备或完全信任的亲友同事开启；远控期间切勿查看短信验证码，切勿输入银行卡、支付宝或微信支付密码！", "請僅對您本人裝置或完全信任的親友同事開啟；遠控期間切勿查看簡訊驗證碼，切勿輸入銀行卡或行動支付密碼！", "Only allow access to your own devices or people you completely trust. Never enter banking passwords or SMS verification codes while sharing."),
        ["fraud.hotline"] = ("📞 如遇他人诱导开启，请立即点击「取消开启」并拨打 96110 反诈专线核实。", "📞 如遇他人誘導開啟，請立即點擊「取消開啟」並撥打反詐騙專線核實。", "📞 If anyone pressured you into enabling this, click \"Cancel\" immediately and contact local anti-fraud support."),
        ["fraud.dont_show"] = ("下次不再出现此提示", "下次不再出現此提示", "Don't show this warning again"),
        ["fraud.cancel"] = ("取消开启", "取消開啟", "Cancel"),
        ["fraud.confirm_countdown"] = ("我知道了 ({0}s)", "我知道了 ({0}s)", "I Understand ({0}s)"),
        ["fraud.confirm"] = ("我知道了", "我知道了", "I Understand"),

        // Device Editor Dialog
        ["editor.win_title"] = ("管理受控端设备", "管理受控端裝置", "Manage Remote Device"),
        ["editor.add_heading"] = ("添加受控端设备", "新增受控端裝置", "Add Remote Device"),
        ["editor.edit_heading"] = ("编辑受控端设备", "編輯受控端裝置", "Edit Remote Device"),
        ["editor.subtitle"] = ("保存设备代码或连接串与密码后，支持随时一键免输并发操控", "儲存裝置代碼或連線串與密碼後，支援隨時一鍵免輸並發操控", "Save the code or link and password for instant 1-click concurrent control"),
        ["editor.alias_label"] = ("设备备注名称", "裝置備註名稱", "Device Alias"),
        ["editor.alias_ph"] = ("例如：家里主机 / 公司 Mac Studio / 工作室电脑", "例如：家裡主機 / 公司 Mac Studio / 工作室電腦", "e.g. Home PC / Office Mac Studio"),
        ["editor.target_label"] = ("设备代码 / openuu://直连串 / IP或域名", "裝置代碼 / openuu://直連線串 / IP或網域", "Device Code / openuu:// Link / IP"),
        ["editor.target_ph"] = ("输入 9 位设备码或 IP", "輸入 9 位裝置碼或 IP", "9-digit code or IP"),
        ["editor.port_label"] = ("端口", "連接埠", "Port"),
        ["editor.pw_label"] = ("保存访问密码（保存后一键免输连接）", "儲存存取密碼（儲存後一鍵免輸連線）", "Access Password (for 1-click connect)"),
        ["editor.pw_ph"] = ("可留空", "可留空", "Optional"),
        ["editor.group_label"] = ("所属分组", "所屬分組", "Group"),
        ["editor.notes_label"] = ("备注说明（可选）", "備註說明（選填）", "Notes (optional)"),
        ["editor.notes_ph"] = ("可选备注信息", "選填備註資訊", "Optional notes"),
        ["editor.favorite_chk"] = ("星标置顶到常用列表首位", "星標置頂到常用清單首位", "Pin to top of frequent devices"),
        ["editor.save_btn"] = ("保存设备", "儲存裝置", "Save Device"),

        // ProxyWindow & DragOut Transfer
        ["proxy.syncing"] = ("正在同步远端应用画面...", "正在同步遠端應用畫面...", "Syncing remote app display..."),
        ["proxy.hevc_missing_title"] = ("系统缺少 HEVC 解码器，正在尝试回退 H.264...", "系統缺少 HEVC 解碼器，正在嘗試回退 H.264...", "HEVC decoder unavailable — falling back to H.264..."),
        ["proxy.hevc_missing_hint"] = ("已请求远端切换为 H.264 编码。若画面仍未恢复，请将远端 OpenUU 升级至最新版本，或在 Microsoft Store 安装 HEVC 视频扩展。", "已請求遠端切換為 H.264 編碼。若畫面仍未恢復，請將遠端 OpenUU 升級至最新版本，或在 Microsoft Store 安裝 HEVC 視訊延伸模組。", "Requested H.264 from the remote host. If video still does not appear, update OpenUU on the remote host or install HEVC Video Extensions from Microsoft Store."),
        ["proxy.close_remote"] = ("✕ 关对端窗", "✕ 關對端窗", "✕ Close App"),
        ["proxy.close_remote_tip"] = ("关闭被控端上的这个软件窗口 (⌘W / Alt+F4)", "關閉被控端上的這個軟體視窗 (⌘W / Alt+F4)", "Close this window on the remote computer (⌘W / Alt+F4)"),
        ["proxy.default_title"] = ("远程窗口", "遠端視窗", "Remote Window"),
        ["proxy.audio_on_tip"] = ("远端声音已开启（点击静音）", "遠端聲音已開啟（點擊靜音）", "Remote audio on (click to mute)"),
        ["proxy.quality_btn_tip"] = ("当前画质：{0}（{1}）· 点击切换", "目前畫質：{0}（{1}）· 點擊切換", "Quality: {0} ({1}) · Click to switch"),
        ["proxy.audio_muted_tip"] = ("远端声音已静音（点击开启声音）", "遠端聲音已靜音（點擊開啟聲音）", "Remote audio muted (click to unmute)"),
        ["proxy.close_stream"] = ("✕ 关投屏", "✕ 關投屏", "✕ Hide"),
        ["proxy.exit_desktop"] = ("✕ 退出远程", "✕ 結束遠端", "✕ Exit Remote"),
        ["proxy.close_stream_tip"] = ("仅关闭本机投屏窗口（不关闭被控端软件）", "僅關閉本機投屏視窗（不關閉被控端軟體）", "Close local mirror window only (keeps remote app running)"),
        ["proxy.dock_bar_above_tip"] = ("将悬浮工具栏移到窗口上方外部（不遮挡远端菜单栏/标签栏）", "將懸浮工具列移到視窗上方外部（不遮擋遠端選單列/分頁列）", "Move floating toolbar outside above the window (unblocks remote menu/tab bar)"),
        ["proxy.dock_bar_inside_tip"] = ("将工具栏放回窗口内悬停显示", "將工具列放回視窗內懸停顯示", "Dock toolbar back inside the window (auto-hide on hover)"),
        ["proxy.win_keys_btn"] = ("组合键", "組合鍵", "Keys"),
        ["proxy.win_keys_tip"] = ("发送 Windows 常用组合键（Ctrl+Alt+Del、任务管理器、复制粘贴等）", "發送 Windows 常用組合鍵（Ctrl+Alt+Del、工作管理員、複製貼上等）", "Send Windows shortcuts (Ctrl+Alt+Del, Task Manager, Copy/Paste, etc.)"),
        ["proxy.win_key_cad"] = ("安全登录 / 选项", "安全登入 / 選項", "Security / Login"),
        ["proxy.win_key_taskmgr"] = ("任务管理器", "工作管理員", "Task Manager"),
        ["proxy.win_key_alttab"] = ("切换窗口", "切換視窗", "Switch Window"),
        ["proxy.win_key_altf4"] = ("关闭当前窗口", "關閉目前視窗", "Close Window"),
        ["proxy.win_key_wind"] = ("显示桌面", "顯示桌面", "Show Desktop"),
        ["proxy.win_key_winr"] = ("运行", "執行", "Run"),
        ["proxy.win_key_copy"] = ("复制", "複製", "Copy"),
        ["proxy.win_key_paste"] = ("粘贴", "貼上", "Paste"),
        ["proxy.waiting_stream"] = ("等待视频流...", "等待視訊串流...", "Waiting for video stream..."),
        ["proxy.drop_default"] = ("松手发送文件到远端窗口", "放開傳送檔案到遠端視窗", "Drop files to send to remote window"),
        ["proxy.drop_multi"] = ("松手发送 {0} 个文件到{1}", "放開傳送 {0} 個檔案到{1}", "Drop {0} files to send to {1}"),
        ["proxy.drop_single"] = ("松手发送文件到{0}", "放開傳送檔案到{0}", "Drop file to send to {0}"),
        ["proxy.drop_target_fallback"] = ("远端窗口", "遠端視窗", "remote window"),
        ["proxy.unread_desc"] = ("{0} ({1} 条未读)", "{0} ({1} 則未讀)", "{0} ({1} unread)"),
        ["proxy.hud_idle_fps"] = ("0 FPS (静止省流)", "0 FPS (靜止省流)", "0 FPS (Idle)"),
        ["proxy.hud_live_fps"] = ("收{0}/采{1} FPS", "收{0}/採{1} FPS", "Rx {0}/Tx {1} FPS"),
        ["proxy.hud_idle_gap"] = ("间隔 -", "間隔 -", "Gap -"),
        ["proxy.hud_live_gap"] = ("最大间隔 {0}ms", "最大間隔 {0}ms", "Max gap {0}ms"),
        ["proxy.hud_scale_dyn"] = ("动态加速", "動態加速", "Adaptive"),
        ["proxy.hud_scale_hd"] = ("Retina超清", "Retina超清", "Retina HD"),
        ["proxy.hud_line2"] = ("{0}: {1}×{2} ({3:F2}x {4}) | 解码 {5:F2}ms", "{0}: {1}×{2} ({3:F2}x {4}) | 解碼 {5:F2}ms", "{0}: {1}×{2} ({3:F2}x {4}) | Dec {5:F2}ms"),
        ["proxy.hud_line3"] = ("逻辑: {0}×{1} pt | 帧: {2}KB({3})", "邏輯: {0}×{1} pt | 影格: {2}KB({3})", "Logical: {0}×{1} pt | Frame: {2}KB({3})"),
        ["proxy.log_click"] = ("发送点击 ({0:F0}, {1:F0}) win={2}", "傳送點擊 ({0:F0}, {1:F0}) win={2}", "Click ({0:F0}, {1:F0}) win={2}"),
        ["proxy.log_skip_file"] = ("跳过超大或无效文件: {0}", "略過過大或無效檔案: {0}", "Skipped oversized or invalid file: {0}"),
        ["proxy.log_sending_files"] = ("正在发送 {0} 个文件到远端窗口...", "正在傳送 {0} 個檔案到遠端視窗...", "Sending {0} file(s) to remote window..."),
        ["proxy.log_dragout"] = ("已接管拖出 {0} 个文件，可松手放到本机桌面/资源管理器", "已接管拖出 {0} 個檔案，可放開放到本機桌面/檔案總管", "Dragging {0} remote file(s) — drop onto Desktop or Explorer"),
        ["drag.receiving_placeholder"] = ("占位接收中", "佔位接收中", "Receiving"),
        ["drag.sending_out"] = ("正在传出", "正在傳出", "Transferring"),
        ["drag.completed"] = ("✓ 传输完成，已就绪 ({0})", "✓ 傳輸完成，已就緒 ({0})", "✓ Completed ({0})"),
        ["drag.failed"] = ("✕ 文件传输中断，已清理临时占位文件", "✕ 檔案傳輸中斷，已清理暫存佔位檔", "✕ Transfer interrupted; temporary file cleaned up"),
        ["drag.cancelled"] = ("已取消传输", "已取消傳輸", "Transfer cancelled"),
        ["drag.cancel_tip"] = ("取消传输", "取消傳輸", "Cancel transfer"),

        // AppState, Sessions, Host & Shared Logs
        ["app.log_admin_restored"] = ("[被控端] 已以管理员权限自动恢复本机被控监听", "[被控端] 已以管理員權限自動恢復本機被控監聽", "[Host] Automatically restored host listener as Administrator"),
        ["host.coord_off"] = ("未开启被控监听", "未開啟被控監聽", "Host listener off"),
        ["host.log_prefix"] = ("[被控端] {0}", "[被控端] {0}", "[Host] {0}"),
        ["input.log_prefix"] = ("[输入] {0}", "[輸入] {0}", "[Input] {0}"),
        ["clip.log_prefix"] = ("[剪贴板] {0}", "[剪貼簿] {0}", "[Clipboard] {0}"),
        ["clip.log_sync_files"] = ("[剪贴板] 正在向已连接设备同步 {0} 个文件...", "[剪貼簿] 正在向已連線裝置同步 {0} 個檔案...", "[Clipboard] Syncing {0} file(s) to connected peers..."),
        ["clip.applied_files"] = ("已同步对端文件到剪贴板，可直接 Ctrl+V 粘贴: {0}", "已同步對端檔案到剪貼簿，可直接 Ctrl+V 貼上: {0}", "Synced remote files to clipboard (Ctrl+V to paste): {0}"),
        ["clip.applied_text"] = ("已同步对端文本剪贴板 ({0} 字)", "已同步對端文字剪貼簿 ({0} 字)", "Synced remote clipboard text ({0} chars)"),
        ["clip.applied_img"] = ("已同步对端图片剪贴板 ({0} KB)", "已同步對端圖片剪貼簿 ({0} KB)", "Synced remote clipboard image ({0} KB)"),
        ["state.err_empty_target"] = ("请输入伙伴 9 位设备代码、openuu:// 连接串或 IP/域名", "請輸入夥伴 9 位裝置代碼、openuu:// 連線串或 IP/網域", "Enter a 9-digit device code, openuu:// link, or IP/host"),
        ["state.disconnected_all"] = ("已断开所有远程控制连接", "已中斷所有遠端控制連線", "Disconnected all remote sessions"),
        ["state.deleted_device"] = ("已从设备列表删除: {0}", "已從裝置清單刪除: {0}", "Removed device: {0}"),
        ["state.wan_save_failed"] = ("[网络] 保存失败，请重试。", "[網路] 儲存失敗，請重試。", "[Network] Could not save settings. Please try again."),
        ["state.wan_service_unconfirmed"] = ("[网络] 已在本机保存，后台服务未确认。请检查服务版本和运行状态后重新保存。", "[網路] 已在本機儲存，背景服務未確認。請檢查服務版本和執行狀態後重新儲存。", "[Network] Saved locally. Check the background service version and status, then save again to confirm sync."),
        ["state.direct_interface_saved"] = ("[网络] 已保存直连设置，请重启 OpenUU 及其后台服务（如已启用）。", "[網路] 已儲存直連設定，請重新啟動 OpenUU 及其背景服務（如已啟用）。", "[Network] Saved P2P settings. Restart OpenUU and its background service if enabled."),
        ["state.wan_saved_restart"] = ("[网络] 已保存跨网配置（重启被控服务后将向新服务器注册本机设备码）", "[網路] 已儲存跨網設定（重啟被控服務後將向新伺服器註冊本機裝置碼）", "[Network] WAN config saved (restart Host to re-register device code)"),
        ["state.wan_saved"] = ("[网络] 已保存跨网打洞与中继配置", "[網路] 已儲存跨網打洞與中繼設定", "[Network] WAN signaling & relay config saved"),
        ["state.host_start_fail"] = ("启动本机被控服务失败（请检查端口是否占用）", "啟動本機被控服務失敗（請檢查連接埠是否佔用）", "Failed to start Host service (check if port is in use)"),
        ["state.host_stopped"] = ("[被控端] 已停止本机被控监听", "[被控端] 已停止本機被控監聽", "[Host] Host listener stopped"),
        ["state.host_streams_stopped"] = ("[被控端] 已停止所有正在共享的画面", "[被控端] 已停止所有正在共享的畫面", "[Host] Stopped all active screen streams"),
        ["state.trust_revoked"] = ("已撤销信任授权: {0}", "已撤銷信任授權: {0}", "Revoked trust for: {0}"),
        ["state.host_applist_fail"] = ("[被控端] 获取应用列表失败: {0}", "[被控端] 取得應用清單失敗: {0}", "[Host] Failed to list apps: {0}"),
        ["state.host_pasted_drops"] = ("[被控端] 已接收并粘贴 {0} 个拖入文件", "[被控端] 已接收並貼上 {0} 個拖入檔案", "[Host] Received and pasted {0} dropped file(s)"),
        ["state.copied_code"] = ("已复制本机设备代码: {0}", "已複製本機裝置代碼: {0}", "Copied device code: {0}"),
        ["state.invite_text"] = ("【OpenUU 远程协助】\n设备代码：{0}\n访问密码：{1}", "【OpenUU 遠端協助】\n裝置代碼：{0}\n存取密碼：{1}", "[OpenUU Remote Support]\nDevice Code: {0}\nAccess PIN: {1}"),
        ["state.copied_invite"] = ("已复制本机设备代码与访问密码，可直接发送给伙伴", "已複製本機裝置代碼與存取密碼，可直接傳送給夥伴", "Copied device code and access password"),
        ["state.ticket_need_host"] = ("请先开启「允许控制本机」并等待 2 秒生成跨网连接串", "請先開啟「允許控制本機」並等待 2 秒產生跨網連線串", "Enable \"Allow Remote Control\" first and wait 2 seconds for the direct link"),
        ["state.copied_ticket"] = ("已复制 openuu:// 免寻址跨网连接串", "已複製 openuu:// 免尋址跨網連線串", "Copied openuu:// direct link"),
        ["state.copied_logs"] = ("[日志] 已复制诊断日志到剪贴板", "[日誌] 已複製診斷日誌到剪貼簿", "[Logs] Copied diagnostic logs to clipboard"),
        ["state.cleared_logs"] = ("[日志] 已清空诊断日志", "[日誌] 已清空診斷日誌", "[Logs] Diagnostic logs cleared"),
        ["state.admin_cancelled"] = ("已取消管理员提权重启", "已取消系統管理員提權重啟", "Administrator elevation cancelled"),
        ["state.host_start_cancelled"] = ("已取消开启本机被控", "已取消開啟本機被控", "Host activation cancelled"),

        // RemotePeerSession & Host Capture / Input / Notifications
        ["sess.disconnected"] = ("未连接", "未連線", "Not Connected"),
        ["sess.connecting_to"] = ("正在发起连接 {0}...", "正在發起連線 {0}...", "Connecting to {0}..."),
        ["sess.handshaking"] = ("正在握手...", "正在交握...", "Handshaking..."),
        ["sess.reauth_pin_needed"] = ("该主机需要重新输入访问密码（PIN）以恢复免密信任，请在上方输入访问密码后重连", "該主機需要重新輸入存取密碼（PIN）以恢復免密信任，請在上方輸入存取密碼後重連", "This host requires re-entering its access PIN to restore passwordless trust. Enter the PIN above and reconnect."),
        ["sess.log_disconnected"] = ("[{0}] 已断开远程连接", "[{0}] 已中斷遠端連線", "[{0}] Disconnected"),
        ["sess.log_opening_app"] = ("[{0}] 正在打开远程应用: {1}...", "[{0}] 正在開啟遠端應用: {1}...", "[{0}] Opening remote app: {1}..."),
        ["sess.full_desktop_alias"] = ("整台桌面 ({0})", "整台桌面 ({0})", "Full Desktop ({0})"),
        ["host.input_pasted"] = ("已粘贴拖入文件: {0}", "已貼上拖入檔案: {0}", "Pasted dropped files: {0}"),
        ["host.input_no_win"] = ("收到远程输入，但目标窗口不存在 (win={0})", "收到遠端輸入，但目標視窗不存在 (win={0})", "Remote input dropped: target window not found (win={0})"),
        ["host.input_text"] = ("已输入文本: {0}", "已輸入文字: {0}", "Committed text: {0}"),
        ["host.uipi_admin_win"] = ("管理员窗口", "管理員視窗", "Elevated Window"),
        ["host.uipi_warn"] = ("权限受限：目标窗口「{0}」正以管理员权限运行，请在被控端点击「🛡 提权运行」", "權限受限：目標視窗「{0}」正以系統管理員權限執行，請在被控端點擊「🛡 提權執行」", "UIPI blocked: \"{0}\" is running as Administrator. Click \"🛡 Elevate\" on the host."),
        ["host.cap_start_desktop"] = ("开始传输整台电脑桌面 ({0}×{1})", "開始傳輸整台電腦桌面 ({0}×{1})", "Streaming full desktop ({0}×{1})"),
        ["host.cap_stop_desktop"] = ("已停止整台电脑桌面传输", "已停止整台電腦桌面傳輸", "Stopped full desktop stream"),
        ["host.cap_start_win"] = ("开始传输窗口: {0} - {1}", "開始傳輸視窗: {0} - {1}", "Streaming window: {0} - {1}"),
        ["host.cap_desktop_title"] = ("远程桌面 - {0}", "遠端桌面 - {0}", "Remote Desktop - {0}"),
        ["host.cat_menu"] = ("菜单", "選單", "Menu"),
        ["host.cat_full_desktop"] = ("整台电脑桌面 ({0})", "整台電腦桌面 ({0})", "Full Desktop ({0})"),
        ["host.cat_wechat"] = ("微信", "微信", "WeChat"),
        ["host.notif_unread"] = ("收到新消息（当前未读: {0}）", "收到新訊息（目前未讀: {0}）", "New message (unread: {0})"),
        ["client.notif_default"] = ("收到新消息", "收到新訊息", "New message"),
        ["video.hevc_missing"] = ("系统缺少 HEVC 解码器扩展，建议在 Microsoft Store 安装 HEVC 视频扩展或使用 H.264 链路", "系統缺少 HEVC 解碼器擴充功能，建議從 Microsoft Store 安裝 HEVC 視訊延伸模組或改用 H.264", "HEVC Video Extensions missing; install from Microsoft Store or switch to H.264"),

        // Windows Background Service Mode (SYSTEM / Lock Screen / UAC / Auto-Start)
        ["home.service_badge"] = ("🛡 系统服务", "🛡 系統服務", "🛡 Service"),
        ["home.service_badge_tip"] = ("OpenUU 正以后台系统服务 (SYSTEM) 运行：支持开机未登录直连、锁屏输入密码解锁与 UAC 安全桌面控制", "OpenUU 正以後台系統服務 (SYSTEM) 執行：支援開機未登入直連、鎖定畫面輸入密碼解鎖與 UAC 安全桌面控制", "OpenUU is running as a SYSTEM background service: supports unattended boot, lock-screen unlock, and UAC prompts."),
        ["sec.env_svc_running"] = ("✅  后台系统服务 (SYSTEM)：已运行（支持开机自启、锁屏界面输入密码解锁与 UAC 弹窗操作）", "✅  後台系統服務 (SYSTEM)：執行中（支援開機自啟、鎖定畫面輸入密碼解鎖與 UAC 彈窗操作）", "✅  Background System Service (SYSTEM): Running (supports boot auto-start, lock-screen unlock & UAC)"),
        ["sec.env_svc_connecting"] = ("⏳  后台系统服务 (SYSTEM)：正在连接会话被控进程，请稍候...", "⏳  後台系統服務 (SYSTEM)：正在連線工作階段被控處理程序，請稍候...", "⏳  Background System Service (SYSTEM): Connecting to session host worker..."),
        ["sec.env_svc_stopped"] = ("⚠  后台系统服务 (SYSTEM)：已安装但未运行（启动后可支持锁屏输入密码解锁与开机自启）", "⚠  後台系統服務 (SYSTEM)：已安裝但未執行（啟動後可支援鎖定畫面解鎖與開機自啟）", "⚠  Background System Service (SYSTEM): Installed but stopped (start to enable lock-screen unlock & boot auto-start)"),
        ["sec.env_svc_not_installed"] = ("ℹ  后台系统服务 (SYSTEM)：未安装（锁屏点击进入密码框及 UAC 安全桌面会被系统拦截；建议安装服务）", "ℹ  後台系統服務 (SYSTEM)：未安裝（鎖定畫面點擊進入密碼框及 UAC 安全桌面會被系統攔截；建議安裝服務）", "ℹ  Background System Service (SYSTEM): Not installed (lock-screen password UI & UAC are blocked by Windows; install recommended)"),
        ["sec.svc_install_btn"] = ("安装系统服务", "安裝系統服務", "Install Service"),
        ["sec.svc_start_btn"] = ("启动服务", "啟動服務", "Start Service"),
        ["sec.svc_restart_btn"] = ("重启服务", "重啟服務", "Restart Service"),
        ["sec.svc_uninstall_btn"] = ("卸载服务", "解除安裝服務", "Uninstall Service"),
        ["sec.service_autostart"] = ("开机自动启动被控服务（重启后无需登录桌面即可远程连接与解锁）", "開機自動啟動被控服務（重啟後無需登入桌面即可遠端連線與解鎖）", "Auto-start Host at boot (connect & unlock remotely before Windows login)"),
        ["sec.launch_at_startup"] = ("开机自动启动 OpenUU（系统服务模式支持未登录自动运行）", "開機自動啟動 OpenUU（系統服務模式支援未登入自動執行）", "Launch OpenUU automatically at startup (pre-login ready in Service Mode)"),
        ["sec.auto_start_host"] = ("启动后自动开启被控远程（允许其他设备直接连接本机）", "啟動後自動開啟被控遠端（允許其他裝置直接連線本機）", "Automatically start Host Mode on launch (ready for remote connections)"),
        ["app.log_host_auto_started"] = ("[被控端] 启动后已自动开启被控远程监听", "[被控端] 啟動後已自動開啟被控遠端監聽", "[Host] Automatically started Host Mode on launch"),
        ["svc.log_autostart_on"] = ("[启动] 已开启开机自动启动", "[啟動] 已開啟開機自動啟動", "[Startup] Launch at startup enabled"),
        ["svc.log_autostart_off"] = ("[启动] 已关闭开机自动启动", "[啟動] 已關閉開機自動啟動", "[Startup] Launch at startup disabled"),
        ["svc.log_autostart_fail"] = ("[启动] 设置开机自启失败: {0}", "[啟動] 設定開機自啟失敗: {0}", "[Startup] Failed to update launch at startup: {0}"),
        ["host.secure_desktop_blocked"] = ("当前处于 Windows 锁屏/UAC 安全桌面，非系统服务模式无法访问；请在「安全与画质」安装后台系统服务", "目前處於 Windows 鎖定畫面/UAC 安全桌面，非系統服務模式無法存取；請在「安全與畫質」安裝後台系統服務", "Windows Secure Desktop (Lock Screen/UAC) blocked access; install OpenUU Background Service in Settings."),
        ["host.input_locked_single_win"] = ("Windows 当前处于锁屏/安全桌面，后台单窗口无法点击，请先切到「整台电脑桌面」解锁", "Windows 目前處於鎖定畫面/安全桌面，後台單視窗無法點擊，請先切到「整台電腦桌面」解鎖", "Windows is locked on Secure Desktop; switch to Full Desktop to unlock before interacting with single windows."),
        ["svc.log_installing"] = ("[服务] 正在迁移设备配置并安装 OpenUU 后台系统服务...", "[服務] 正在移轉裝置設定並安裝 OpenUU 後台系統服務...", "[Service] Migrating config and installing OpenUU Windows Service..."),
        ["svc.log_installed"] = ("[服务] 已安装并启动后台系统服务（现已支持锁屏解锁、UAC 与开机自启）", "[服務] 已安裝並啟動後台系統服務（現已支援鎖定畫面解鎖、UAC 與開機自啟）", "[Service] OpenUU Windows Service installed and running (lock screen, UAC & boot auto-start enabled)"),
        ["svc.log_install_fail"] = ("[服务] 安装系统服务失败: {0}", "[服務] 安裝系統服務失敗: {0}", "[Service] Failed to install service: {0}"),
        ["svc.log_starting"] = ("[服务] 正在启动 OpenUU 后台系统服务...", "[服務] 正在啟動 OpenUU 後台系統服務...", "[Service] Starting OpenUU Windows Service..."),
        ["svc.log_started"] = ("[服务] 后台系统服务已启动", "[服務] 後台系統服務已啟動", "[Service] OpenUU Windows Service started"),
        ["svc.log_start_fail"] = ("[服务] 启动系统服务失败: {0}", "[服務] 啟動系統服務失敗: {0}", "[Service] Failed to start service: {0}"),
        ["svc.log_restarting"] = ("[服务] 正在重启 OpenUU 后台系统服务...", "[服務] 正在重啟 OpenUU 後台系統服務...", "[Service] Restarting OpenUU Windows Service..."),
        ["svc.log_restarted"] = ("[服务] 后台系统服务已重启", "[服務] 後台系統服務已重啟", "[Service] OpenUU Windows Service restarted"),
        ["svc.log_uninstalling"] = ("[服务] 正在停止并卸载 OpenUU 后台系统服务...", "[服務] 正在停止並解除安裝 OpenUU 後台系統服務...", "[Service] Stopping and uninstalling OpenUU Windows Service..."),
        ["svc.log_uninstalled"] = ("[服务] 已卸载后台系统服务（已切回普通模式）", "[服務] 已解除安裝後台系統服務（已切回一般模式）", "[Service] OpenUU Windows Service uninstalled (switched back to standalone mode)"),
        ["svc.log_uninstall_fail"] = ("[服务] 卸载系统服务失败: {0}", "[服務] 解除安裝系統服務失敗: {0}", "[Service] Failed to uninstall service: {0}"),

        // Link Health Diagnostics ("链路检测")
        ["nav.diagnostics"] = ("链路检测", "鏈路檢測", "Link Check"),
        ["nav.diagnostics_icon"] = ("🩺  链路检测", "🩺  鏈路檢測", "🩺  Link Check"),
        ["nav.diagnostics_sub"] = ("从设备列表选择目标机器，一键排查卡顿、延迟波动与画面不清晰的真正原因", "從裝置清單選擇目標電腦，一鍵排查卡頓、延遲波動與畫面不清晰的真正原因", "Select a saved device to diagnose lag, latency spikes, blurry text, and routing bottlenecks"),
        ["devices.menu_diagnose"] = ("链路检测", "鏈路檢測", "Link Check"),
        ["diag.level_good"] = ("极佳", "極佳", "Excellent"),
        ["diag.level_warn"] = ("可优化", "可最佳化", "Suboptimal"),
        ["diag.level_crit"] = ("发现瓶颈", "發現瓶頸", "Issue Found"),
        ["diag.empty_devices_title"] = ("设备列表里还没有设备", "裝置清單裡還沒有裝置", "No Saved Devices Yet"),
        ["diag.empty_devices_desc"] = ("请先添加一台远程设备（保存设备代码与访问密码，或先成功连接一次），之后在左侧点选设备即可进入链路体检。", "請先新增一台遠端裝置（儲存裝置代碼與存取密碼，或先成功連線一次），之後在左側點選裝置即可進入鏈路體檢。", "Add a remote device with its access password (or connect once first), then select it on the left to start link diagnostics."),
        ["diag.select_device_header"] = ("选择要体检的设备", "選擇要體檢的裝置", "Select Device to Check"),
        ["diag.need_pw_badge"] = ("未保存访问密码，需输入密码后检测", "未儲存存取密碼，需輸入密碼後檢測", "Password required before testing"),
        ["diag.live_session_tag"] = ("正在远控中 · 实时问诊", "正在遠控中 · 即時問診", "Connected · Live Check"),
        ["diag.last_checked"] = ("上次检测 {0} · 当前显示缓存结果，点击「重新检测」可刷新", "上次檢測 {0} · 目前顯示快取結果，點擊「重新檢測」可重新整理", "Last checked {0} · Showing cached result, click Run Again to refresh"),
        ["diag.mode_live_desc"] = ("该设备当前已连接，检测过程不会断开现有画面，并会结合当前实时帧率与清晰度综合分析", "該裝置目前已連線，檢測過程不會中斷現有畫面，並會結合目前即時幀率與清晰度綜合分析", "Currently connected — runs non-disruptively alongside your live stream and analyzes real-time clarity & frame pacing"),
        ["diag.mode_probe_desc"] = ("点击「开始检测」发起约 4 秒的加密测速体检，测完自动释放，不会挤掉对方正在进行的连接", "點擊「開始檢測」發起約 4 秒的加密測速體檢，測完自動釋放，不會擠掉對方正在進行的連線", "Runs a ~4-second encrypted speed & jitter check and disconnects cleanly without interrupting active sessions"),
        ["diag.start_btn"] = ("开始检测", "開始檢測", "Start Check"),
        ["diag.retest_btn"] = ("重新检测", "重新檢測", "Run Again"),
        ["diag.pw_required_title"] = ("该设备未保存访问密码，暂时无法体检", "該裝置未儲存存取密碼，暫時無法體檢", "Access Password Required"),
        ["diag.pw_required_desc"] = ("链路检测需要与对方设备完成加密身份校验后才能实测真实带宽与画面参数。请输入该设备的访问密码：", "鏈路檢測需要與對方裝置完成加密身分驗證後才能實測真實頻寬與畫面參數。請輸入該裝置的存取密碼：", "Link diagnostics must authenticate with the remote host to measure real throughput and stream health. Enter its access password:"),
        ["diag.pw_placeholder"] = ("输入该设备的访问密码", "輸入該裝置的存取密碼", "Enter device access password"),
        ["diag.pw_remember"] = ("同时记住密码到设备列表", "同時記住密碼到裝置清單", "Save password to device list"),
        ["diag.ready_title"] = ("已就绪，点击开始链路体检", "已就緒，點擊開始鏈路體檢", "Ready to Diagnose Link"),
        ["diag.ready_desc"] = ("将自动检测：走的是直连还是中转、延迟与 Wi-Fi 抖动、画面传输带宽、为什么字发虚，以及双端电脑性能状态。", "將自動檢測：走的是直連還是中轉、延遲與 Wi-Fi 抖動、畫面傳輸頻寬、為什麼字發虛，以及雙端電腦效能狀態。", "Checks direct vs. relay routing, latency spikes & Wi-Fi jitter, video bandwidth, blurry resolution scaling, and hardware health."),
        ["diag.running_hint"] = ("正在与目标设备交互测试数据包，全程约 3～5 秒，请稍候…", "正在與目標裝置互動測試封包，全程約 3～5 秒，請稍候…", "Exchanging encrypted probe packets with the remote device (~3–5 seconds)…"),
        ["diag.stage_handshake"] = ("正在验证访问密码并建立加密检测通道…", "正在驗證存取密碼並建立加密檢測通道…", "Authenticating and opening encrypted diagnostic channel…"),
        ["diag.stage_path"] = ("正在探测点对点直连路径与本地代理环境…", "正在探測點對點直連路徑與本機代理環境…", "Checking P2P direct path upgrade & local proxy environment…"),
        ["diag.stage_latency"] = ("正在连续采样往返延迟与卡顿抖动峰值…", "正在連續取樣往返延遲與卡頓抖動峰值…", "Sampling round-trip latency and jitter spikes…"),
        ["diag.stage_bandwidth"] = ("正在实测画面下行传输带宽与丢包率…", "正在實測畫面下行傳輸頻寬與封包遺失率…", "Measuring host-to-client video bandwidth and packet loss…"),
        ["diag.stage_summary"] = ("正在汇总双端编解码器与系统状态…", "正在彙整雙端編解碼器與系統狀態…", "Summarizing dual-end codec and system health…"),
        ["diag.copy_report_btn"] = ("复制体检报告", "複製體檢報告", "Copy Report"),
        ["diag.copied_btn"] = ("已复制", "已複製", "Copied"),
        ["diag.pill_channel"] = ("当前通道", "目前通道", "Route"),
        ["diag.pill_rtt"] = ("平均延迟", "平均延遲", "Avg Latency"),
        ["diag.pill_jitter"] = ("延迟抖动", "延遲抖動", "Jitter"),
        ["diag.pill_bw"] = ("实测带宽", "實測頻寬", "Bandwidth"),
        ["diag.pill_loss"] = ("丢包率", "掉包率", "Packet Loss"),
        ["diag.tune_title"] = ("一键画质与流畅度调优", "一鍵畫質與流暢度調優", "One-Click Clarity & Smoothness Tuning"),
        ["diag.btn_lock_high"] = ("一键锁定原画清晰度（字更清）", "一鍵鎖定原畫清晰度（字更清）", "Lock High Clarity (Sharp Text)"),
        ["diag.btn_smooth_anti_lag"] = ("一键切为抗卡顿流畅模式（更跟手）", "一鍵切為抗卡頓流暢模式（更跟手）", "Smooth Anti-Lag Mode (Responsive)"),
        ["diag.btn_auto_balanced"] = ("恢复智能自动均衡", "恢復智慧自動均衡", "Auto Balanced"),
        ["diag.preset_high_name"] = ("原画高清优先", "原畫高清優先", "High Clarity"),
        ["diag.preset_smooth_name"] = ("抗卡顿流畅优先", "抗卡頓流暢優先", "Smooth Anti-Lag"),
        ["diag.preset_balanced_name"] = ("高清均衡", "高清均衡", "Balanced"),
        ["diag.preset_auto_name"] = ("智能自动均衡", "智慧自動均衡", "Auto Balanced"),
        ["diag.opt_applied_live"] = ("已实时切换为「{0}」，当前远控窗口已立即生效", "已即時切換為「{0}」，目前遠控視窗已立即生效", "Switched live stream to \"{0}\" — active immediately"),
        ["diag.opt_saved_next"] = ("已为该设备预设「{0}」，连接后将自动生效", "已為該裝置預設「{0}」，連線後將自動生效", "Saved \"{0}\" preset for this device — applies on connect"),
        ["diag.fail_hero_title"] = ("无法连上该设备完成体检", "無法連上該裝置完成體檢", "Could Not Reach Device for Diagnostics"),
        ["diag.fail_hint_general"] = ("请确认对方电脑已开启「允许控制本机」、设备在线，且访问密码填写正确。", "請確認對方電腦已開啟「允許控制本機」、裝置在線，且存取密碼填寫正確。", "Make sure Host Mode is enabled on the remote computer, it is online, and the access password is correct."),
        ["diag.fail_hint_tun"] = ("检测到本机虚拟网卡 {0}，可在「网络与日志」中检查物理网卡直连设置。", "偵測到本機虛擬網卡 {0}，可在「網路與日誌」中檢查實體網卡直連設定。", "Detected local tunnel {0}. Review physical adapter settings in Network & Logs."),
        ["diag.cat_path"] = ("连接通道", "連線通道", "Connection Route"),
        ["diag.cat_lag"] = ("卡顿与网速", "卡頓與網速", "Lag & Bandwidth"),
        ["diag.cat_clarity"] = ("画面清晰度", "畫面清晰度", "Image Clarity"),
        ["diag.cat_device"] = ("双端电脑状态", "雙端電腦狀態", "Device & Hardware"),
        ["diag.path_lan_title"] = ("局域网高速直连（最优近道）", "區域網路高速直連（最佳近道）", "High-Speed LAN Direct (Optimal)"),
        ["diag.path_lan_desc"] = ("画面在你们本地路由器内网直接传输，不绕外网、不占宽带流量，延迟最低且画质无损。", "畫面在你們本地路由器內網直接傳輸，不繞外網、不佔寬頻流量，延遲最低且畫質無損。", "Traffic stays directly inside your local router with near-zero latency and no external bandwidth cap."),
        ["diag.path_p2p_v6_title"] = ("跨网 IPv6 点对点直连（高速近道）", "跨網 IPv6 點對點直連（高速近道）", "Direct IPv6 Peer-to-Peer"),
        ["diag.path_p2p_v4_title"] = ("跨网点对点打洞直连（未绕中转）", "跨網點對點打洞直連（未繞中轉）", "Direct IPv4 Hole-Punched P2P"),
        ["diag.path_p2p_desc"] = ("两台电脑已成功直接牵线，不经过任何中转服务器，最高网速仅取决于对方宽带的上传速度。", "兩台電腦已成功直接牽線，不經過任何中轉伺服器，最高網速僅取決於對方寬頻的上傳速度。", "Both computers are connected directly peer-to-peer without relay throttling; speed is only bounded by ISP upload bandwidth."),
        ["diag.path_tun_note"] = ("（提示：本机开启了虚拟网卡 {0}，如遇断流可将 OpenUU 设为直连）", "（提示：本機開啟了虛擬網卡 {0}，如遇斷流可將 OpenUU 設為直連）", "(Note: local VPN/TUN {0} is active; bypass OpenUU if drops occur.)"),
        ["diag.path_missed_lan_title"] = ("同在一个局域网，却绕了外网中转！", "同在一個區域網路，卻繞了外網中轉！", "Same LAN Subnet Detected, Yet Routed via WAN Relay!"),
        ["diag.path_missed_lan_desc"] = ("检测到你和对方拥有同网段内网地址，但内网直连未通而被迫绕行外网服务器。常见原因：本机或对方开了 VPN/代理、连了访客 Wi-Fi（AP 隔离），或对方防火墙拦截了 UDP 39481 端口。", "偵測到你和對方擁有同網段內網位址，但內網直連未通而被迫繞行外網伺服器。常見原因：本機或對方開了 VPN/代理、連了訪客 Wi-Fi（AP 隔離），或對方防火牆攔截了 UDP 39481 連接埠。", "Both devices appear to share a local subnet, but direct LAN UDP failed and fell back to WAN relay. Check VPN/TUN proxies, Guest Wi-Fi AP isolation, or firewall rules on UDP port 39481."),
        ["diag.path_relay_tun_title"] = ("走了中转服务器（检测到本机开启了代理/VPN）", "走了中轉伺服器（偵測到本機開啟了代理/VPN）", "Routed via Relay (Local VPN / TUN Proxy Active)"),
        ["diag.path_relay_tun_desc"] = ("本机虚拟网卡 {0} 可能影响 UDP 打洞。可在「网络与日志」中检查物理网卡直连设置。", "本機虛擬網卡 {0} 可能影響 UDP 打洞。可在「網路與日誌」中檢查實體網卡直連設定。", "Local tunnel {0} may affect UDP hole punching. Check the physical adapter option in Network & Logs."),
        ["diag.path_relay_title"] = ("当前走公共中转服务器（未能点对点直连）", "目前走公共中轉伺服器（未能點對點直連）", "Routed via Public Encrypted Relay"),
        ["diag.path_relay_desc"] = ("双方路由器防火墙限制较严（如多层内网/对称型 NAT），无法直接打洞牵线，画面需经中转服务器转发，带宽会比直连窄一些。", "雙方路由器防火牆限制較嚴（如多層內網/對稱型 NAT），無法直接打洞牽線，畫面需經中轉伺服器轉發，頻寬會比直連窄一些。", "Strict NAT/firewalls on both networks prevented direct UDP hole-punching, so media is forwarded via relay with lower peak bandwidth."),
        ["diag.path_relay_peer_no_v6"] = ("你本机已有 IPv6，若帮对方路由器也开启 IPv6，通常就能秒升级为高速直连！", "你本機已有 IPv6，若幫對方路由器也開啟 IPv6，通常就能秒升級為高速直連！", "Your machine has IPv6 — enabling IPv6 on the remote router as well will usually unlock fast direct P2P!"),
        ["diag.path_relay_local_no_v6"] = ("建议检查两边光猫/路由器是否开启了 IPv6，开启后国内跨网极易直接走高速点对点直连。", "建議檢查兩邊數據機/路由器是否開啟了 IPv6，開啟後跨網極易直接走高速點對點直連。", "Enabling IPv6 on both routers (or deploying a self-hosted relay) can significantly boost throughput."),
        ["diag.lag_jitter_title"] = ("网络存在明显波动或丢包（平时 {0} ms，卡顿峰值 {1} ms）", "網路存在明顯波動或掉包（平時 {0} ms，卡頓峰值 {1} ms）", "Latency Spikes or Packet Loss (Avg {0} ms, Peak {1} ms)"),
        ["diag.lag_jitter_desc"] = ("延迟抖动达 {0} ms、丢包 {1}% —— 这就是「鼠标每隔几秒突然顿一下」的元凶！通常是 Wi-Fi 隔墙干扰、手机热点不稳或后台正在下载导致。建议换 5GHz Wi-Fi / 插网线，或点上方「抗卡顿流畅模式」。", "延遲抖動達 {0} ms、掉包 {1}% —— 這就是「滑鼠每隔幾秒突然頓一下」的元兇！通常是 Wi-Fi 隔牆干擾、手機熱點不穩或背景正在下載導致。建議換 5GHz Wi-Fi / 插網路線，或點上方「抗卡頓流暢模式」。", "Jitter is {0} ms with {1}% loss — the classic cause of periodic cursor freezes. Usually caused by weak Wi-Fi signal, cellular hotspot spikes, or background downloads. Use 5GHz Wi-Fi / Ethernet or enable Smooth Anti-Lag Mode."),
        ["diag.lag_high_rtt_title"] = ("物理往返延迟偏高（{0} ms）", "物理往返延遲偏高（{0} ms）", "High Round-Trip Latency ({0} ms)"),
        ["diag.lag_high_rtt_desc"] = ("距离远、跨运营商或经过了较远的中转节点，点击与拖窗会有轻微慢半拍感，建议切为「抗卡顿流畅模式」减少画面排队。", "距離遠、跨電信商或經過了較遠的中轉節點，點擊與拖窗會有輕微慢半拍感，建議切為「抗卡頓流暢模式」減少畫面排隊。", "Long physical distance, cross-ISP routing, or distant relay hop adds noticeable input delay. Smooth Anti-Lag Mode helps minimize queueing delay."),
        ["diag.lag_low_bw_title"] = ("可用传输带宽偏小（仅 {0} Mbps）", "可用傳輸頻寬偏小（僅 {0} Mbps）", "Limited Video Bandwidth ({0} Mbps)"),
        ["diag.lag_low_bw_desc"] = ("当前水管较细，看静态文档没问题，但大幅度拖动窗口或看视频时容易因带宽吃满而掉帧卡顿，建议切为「抗卡顿流畅模式」。", "目前水管較細，看靜態文件沒問題，但大幅度拖動視窗或看影片時容易因頻寬吃滿而掉幀卡頓，建議切為「抗卡頓流暢模式」。", "Static text works fine, but fast window dragging or video playback can saturate this link and drop frames. Smooth Anti-Lag Mode is recommended."),
        ["diag.bw_sufficient"] = ("带宽充裕", "頻寬充裕", "Ample Bandwidth"),
        ["diag.lag_good_title"] = ("延迟低且非常平稳（{0} ms · {1}）", "延遲低且非常平穩（{0} ms · {1}）", "Low Latency & Stable ({0} ms · {1})"),
        ["diag.lag_good_desc"] = ("延迟抖动仅 {0} ms，无明显丢包，鼠标键盘操作会非常跟手。", "延遲抖動僅 {0} ms，無明顯掉包，滑鼠鍵盤操作會非常跟手。", "Jitter is only {0} ms with negligible packet loss — mouse and keyboard input will feel crisp and responsive."),
        ["diag.clarity_scaled_title"] = ("系统已自动降分辨率保流畅（当前清晰度约 {0}%）", "系統已自動降解析度保流暢（目前清晰度約 {0}%）", "Auto Resolution Scaling Active (~{0}% Native Clarity)"),
        ["diag.clarity_scaled_desc"] = ("破案了！画面发虚不是对方电脑糊，而是因为跨网/中转带宽或延迟受限，系统自动把编码分辨率缩到了 {0} ({1}) 来防止鼠标卡死。若你正在看字、想让文字立刻变锐利，点上方「一键锁定原画清晰度」即可！", "破案了！畫面發虛不是對方電腦糊，而是因為跨網/中轉頻寬或延遲受限，系統自動把編碼解析度縮到了 {0} ({1}) 來防止滑鼠卡死。若你正在看字、想讓文字立刻變銳利，點上方「一鍵鎖定原畫清晰度」即可！", "Mystery solved: to keep input responsive over constrained bandwidth/latency, the encoder scaled down to {0} ({1}). Click \"Lock High Clarity\" above if you prefer razor-sharp text!"),
        ["diag.clarity_h264_relay_title"] = ("中转链路下当前使用旧版 H.264 编码", "中轉鏈路下目前使用舊版 H.264 編碼", "Using Legacy H.264 Codec Over Relay"),
        ["diag.clarity_h264_relay_desc"] = ("在有限的中转网速下，H.264 比高效 HEVC (H.265) 更费流量，画面动态时容易起块发糊，点击上方调优按钮会自动优先启用 HEVC。", "在有限的中轉網速下，H.264 比高效 HEVC (H.265) 更費流量，畫面動態時容易起塊發糊，點擊上方調優按鈕會自動優先啟用 HEVC。", "H.264 needs ~40% more bandwidth than HEVC (H.265) for the same sharpness; clicking a tuning preset above enables HEVC preference."),
        ["diag.clarity_win_no_hevc_desc"] = ("检测到本机 Windows 缺少 HEVC (H.265) 硬件解码扩展，只能使用 H.264 传输；安装系统 HEVC 视频扩展后在低网速下会更清晰。", "偵測到本機 Windows 缺少 HEVC (H.265) 硬體解碼擴充功能，只能使用 H.264 傳輸；安裝系統 HEVC 視訊延伸模組後在低網速下會更清晰。", "Local Windows lacks the HEVC (H.265) hardware decoder extension, forcing H.264; installing HEVC Video Extensions improves clarity on slow links."),
        ["diag.clarity_live_good_title"] = ("当前正以原生高清传输（{0} · {1}）", "目前正以原生高清傳輸（{0} · {1}）", "Streaming at Crisp High Resolution ({0} · {1})"),
        ["diag.clarity_live_good_desc"] = ("当前画面未触发大幅缩水降清，文字与图标边缘处于清晰档位。", "目前畫面未觸發大幅縮水降清，文字與圖示邊緣處於清晰檔位。", "No aggressive downscaling is active — text and UI edges are rendering at high clarity."),
        ["diag.clarity_pred_uhd_title"] = ("带宽充沛，预计可满血跑 2K/原画 60 帧", "頻寬充沛，預計可滿血跑 2K/原畫 60 幀", "Ready for Full 2K/Retina 60 FPS Native Clarity"),
        ["diag.clarity_pred_uhd_desc"] = ("当前网速完全撑得起原画高分屏传输，连接后文字锐利、几乎无压缩痕迹。", "目前網速完全撐得起原畫高解析螢幕傳輸，連線後文字銳利、幾乎無壓縮痕跡。", "Measured bandwidth easily supports native high-DPI streaming with sharp text and smooth motion."),
        ["diag.clarity_pred_relay_ok_title"] = ("中转网速尚可，远控时可能会轻微降分辨率保流畅", "中轉網速尚可，遠控時可能會輕微降解析度保流暢", "Moderate Relay Speed — Adaptive Scaling May Engage"),
        ["diag.clarity_pred_relay_ok_desc"] = ("由于当前走中转通道，连接后系统默认会适度限制最高分辨率以防卡顿；如果你主要看代码/文字，可在上方提前点「一键锁定原画清晰度」。", "由於目前走中轉通道，連線後系統預設會適度限制最高解析度以防卡頓；如果你主要看程式碼/文字，可在上方提前點「一鍵鎖定原畫清晰度」。", "Over relay, OpenUU moderately caps resolution by default to prevent lag. Pre-select \"Lock High Clarity\" above for sharper text/code."),
        ["diag.clarity_pred_hd_title"] = ("预计可稳定运行 1080P～2K 高清画面", "預計可穩定執行 1080P～2K 高清畫面", "Supports Stable 1080p–2K HD Streaming"),
        ["diag.clarity_pred_hd_desc"] = ("当前带宽足以满足日常办公、写代码与网页浏览的清晰度需求。", "目前頻寬足以滿足日常辦公、寫程式碼與網頁瀏覽的清晰度需求。", "Bandwidth is well suited for crisp everyday office work, coding, and browsing."),
        ["diag.clarity_pred_low_title"] = ("网速偏紧（{0} Mbps），连接后会自动降画质防卡死", "網速偏緊（{0} Mbps），連線後會自動降畫質防卡死", "Tight Bandwidth ({0} Mbps) — Auto Downscaling Expected"),
        ["diag.clarity_pred_low_desc"] = ("当前通道网速较低，远控时画面会自动缩小编码分辨率，文字看起来会偏软发虚；可按需求在上方选择「保清晰」或「保流畅」。", "目前通道網速較低，遠控時畫面會自動縮小編碼解析度，文字看起來會偏軟發虛；可按需求在上方選擇「保清晰」或「保流暢」。", "Due to low throughput, resolution will scale down automatically and text may look softer; choose High Clarity or Smooth mode above based on your task."),
        ["diag.dev_perm_missing_title"] = ("对方电脑缺少屏幕录制或辅助控制权限！", "對方電腦缺少螢幕錄製或輔助控制權限！", "Remote Host Is Missing Screen or Input Permissions!"),
        ["diag.dev_perm_missing_desc"] = ("对方电脑的系统权限未开齐，会导致连接后黑屏、看不到窗口或鼠标点不动，请先在对方电脑的 OpenUU「安全与画质」页点击授权。", "對方電腦的系統權限未開齊，會導致連線後黑畫面、看不到視窗或滑鼠點不動，請先在對方電腦的 OpenUU「安全與畫質」頁點擊授權。", "Missing macOS Screen Recording or Accessibility permissions on the remote host will cause black screens or unresponsive clicks. Grant them in the host's Settings."),
        ["diag.dev_slow_decode_title"] = ("本机显卡解码耗时偏高（平均 {0} ms/帧）", "本機顯卡解碼耗時偏高（平均 {0} ms/幀）", "High Local Video Decode Time ({0} ms/frame)"),
        ["diag.dev_slow_decode_desc"] = ("你手上这台电脑解码当前高分辨率画面有些吃力，也会引起掉帧不跟手，建议点上方「抗卡顿流畅模式」降低解码负担。", "你手上這台電腦解碼目前高解析度畫面有些吃力，也會引起掉幀不跟手，建議點上方「抗卡頓流暢模式」降低解碼負擔。", "Your local machine is spending significant time decoding high-res frames; switching to Smooth Anti-Lag Mode lowers resolution and relieves GPU load."),
        ["diag.dev_good_title"] = ("双端权限与硬件编解码正常（被控端上限 {0} 帧）", "雙端權限與硬體編解碼正常（被控端上限 {0} 幀）", "Permissions & Hardware Codecs Healthy (Host Cap {0} FPS)"),
        ["diag.dev_good_desc"] = ("被控端抓屏与控制权限齐全，本机硬件解码耗时健康，电脑性能不是瓶颈。", "被控端抓屏與控制權限齊全，本機硬體解碼耗時健康，電腦效能不是瓶頸。", "Remote capture/input permissions are ready and local hardware decoding is fast — neither computer is bottlenecking the session."),
        ["diag.dev_legacy_host_title"] = ("本机硬件解码就绪（对方 OpenUU 版本较旧）", "本機硬體解碼就緒（對方 OpenUU 版本較舊）", "Local Hardware Decoder Ready (Remote Host on Older Version)"),
        ["diag.dev_legacy_host_desc"] = ("对方设备尚未升级至含深度体检探针的版本，暂无法在未连接时读取对方带宽兆数与系统权限；升级对方 OpenUU 后可查看完整实测数据。", "對方裝置尚未升級至含深度體檢探針的版本，暫無法在未連線時讀取對方頻寬兆數與系統權限；升級對方 OpenUU 後可檢視完整實測數據。", "The remote host is running an older OpenUU build without deep probe telemetry; updating OpenUU on the remote host unlocks exact Mbps & permission checks."),
        ["diag.hero_perm_title"] = ("查出问题：对方电脑还没开齐系统权限", "查出問題：對方電腦還沒開齊系統權限", "Issue Found: Remote Host Needs OS Permissions"),
        ["diag.hero_missed_lan_title"] = ("查出原因：同处一个局域网却绕了外网中转", "查出原因：同處一個區域網路卻繞了外網中轉", "Root Cause: Same LAN Yet Routed Over WAN Relay"),
        ["diag.hero_jitter_title"] = ("找到卡顿原因：网络存在间歇性抖动或丢包", "找到卡頓原因：網路存在間歇性抖動或掉包", "Lag Cause Found: Network Jitter Spikes / Packet Loss"),
        ["diag.hero_blur_title"] = ("找到变糊原因：系统为保流畅自动降低了画面分辨率", "找到變糊原因：系統為保流暢自動降低了畫面解析度", "Blur Cause Found: Adaptive Resolution Downscaling Active"),
        ["diag.hero_relay_title"] = ("当前走了中转服务器，网速受限可能影响清晰度", "目前走了中轉伺服器，網速受限可能影響清晰度", "Routed via Relay — Bandwidth May Limit Peak Clarity"),
        ["diag.hero_high_rtt_title"] = ("链路通畅，但跨网物理延迟偏高", "鏈路通暢，但跨網物理延遲偏高", "Link Stable, But Cross-Network Latency Is Elevated"),
        ["diag.hero_excellent_title"] = ("体检满分：直连通道极佳，可畅享高清丝滑远控！", "體檢滿分：直連通道極佳，可暢享高清絲滑遠控！", "All Clear: Direct High-Speed Link Ready for Crisp 60 FPS!"),
        ["diag.hero_excellent_desc"] = ("连接通道、延迟稳定性、可用带宽与双端硬件均处于理想状态，不管是写代码看小字还是高频操作都能满血运行。", "連線通道、延遲穩定性、可用頻寬與雙端硬體均處於理想狀態，不管是寫程式碼看小字還是高頻操作都能滿血執行。", "Routing, latency jitter, throughput, and hardware codecs all look great — ideal for both sharp text work and fast interactive control."),
        ["diag.tech_toggle"] = ("查看底层专业网络与编解码参数", "檢視底層專業網路與編解碼參數", "Show Technical Network & Codec Metrics"),
        ["diag.tech_protocol"] = ("传输协议与对端:", "傳輸協定與對端:", "Protocol & Peer:"),
        ["diag.tech_rtt_detail"] = ("延迟分布与抖动:", "延遲分佈與抖動:", "RTT Min/Avg/Max:"),
        ["diag.tech_bw_loss"] = ("下行带宽与丢包:", "下行頻寬與掉包:", "Downlink & Loss:"),
        ["diag.tech_local_env"] = ("本机网络环境:", "本機網路環境:", "Local Net Env:"),
        ["diag.tech_live_video"] = ("当前画面流参数:", "目前畫面流參數:", "Live Video Stream:"),
        ["diag.nat_cone"] = ("锥形 NAT（易打洞）", "錐形 NAT（易打洞）", "Cone NAT (P2P Friendly)"),
        ["diag.nat_symmetric"] = ("对称型 NAT4（难打洞）", "對稱型 NAT4（難打洞）", "Symmetric NAT4 (Strict)"),
        ["diag.nat_udp_blocked"] = ("UDP 受限/被拦截", "UDP 受限/被攔截", "UDP Restricted/Blocked"),
        ["diag.nat_unknown"] = ("未测出", "未測出", "Unknown"),
        ["diag.v6_yes"] = ("有公网 IPv6", "有公網 IPv6", "Public IPv6 Ready"),
        ["diag.v6_no"] = ("无公网 IPv6", "無公網 IPv6", "No Public IPv6"),
        ["diag.env_local_badge"] = ("本机：{0} · {1}", "本機：{0} · {1}", "Local: {0} · {1}"),
        ["diag.env_remote_badge"] = ("被控端：{0} · {1}", "被控端：{0} · {1}", "Remote: {0} · {1}"),
        ["diag.v6_note_both_missing"] = ("双方均暂无公网 IPv6", "雙方均暫無公網 IPv6", "Neither side currently has public IPv6"),
        ["diag.v6_note_local_missing"] = ("本机暂无公网 IPv6（被控端已有 IPv6，给本机路由器或热点开启 IPv6 即可秒通直连！）", "本機暫無公網 IPv6（被控端已有 IPv6，給本機路由器或熱點開啟 IPv6 即可秒通直連！）", "Local side lacks public IPv6 (the remote host already has IPv6 — enabling IPv6 on your local router/hotspot will unlock instant direct P2P!)"),
        ["diag.v6_note_remote_missing"] = ("被控端暂无公网 IPv6（本机已有 IPv6，去被控端路由器开启 IPv6 即可秒通直连！）", "被控端暫無公網 IPv6（本機已有 IPv6，去被控端路由器開啟 IPv6 即可秒通直連！）", "Remote host lacks public IPv6 (your local network already has IPv6 — enabling IPv6 on the remote router will unlock instant direct P2P!)"),
        ["diag.punch_v6_blocked_title"] = ("未打通直连：双端都有 IPv6，但路由器防火墙拦截了入站连接", "未打通直連：雙端都有 IPv6，但路由器防火牆攔截了入站連線", "Direct P2P Blocked: Both Have IPv6, But Router Firewall Dropped Inbound UDP"),
        ["diag.punch_v6_blocked_desc"] = ("检测到两边电脑都分到了公网 IPv6 地址，按理可以直接秒连，但握手包被挡在了门外。最常见原因是被控端光猫/路由器的「IPv6 SPI 防火墙」默认拦截外部发起的 UDP 连接，或代理软件劫持了 IPv6。", "偵測到兩邊電腦都分到了公網 IPv6 位址，按理可以直接秒連，但交握包被擋在了門外。最常見原因是被控端光貓/路由器的「IPv6 SPI 防火牆」預設攔截外部發起的 UDP 連線，或代理軟體劫持了 IPv6。", "Both computers have global IPv6 addresses, yet direct packets were dropped. Usually the remote router/modem's IPv6 SPI firewall blocks inbound UDP 39481–39482, or a local proxy intercepted IPv6."),
        ["diag.punch_udp_blocked_title"] = ("未打通直连：防火墙或当前网络封禁了 UDP 打洞探测", "未打通直連：防火牆或目前網路封禁了 UDP 打洞探測", "Direct P2P Blocked: Firewall or Network Blocked Outbound UDP/STUN"),
        ["diag.punch_udp_blocked_desc"] = ("{0}，且 STUN 探测发现外部 UDP 映射被拦截（常见于公司/校园网防火墙或严格代理），无法直接穿透，已自动走加密中转保底。", "{0}，且 STUN 探測發現外部 UDP 映射被攔截（常見於公司/校園網防火牆或嚴格代理），無法直接穿透，已自動走加密中轉保底。", "{0}, and STUN probing indicates UDP mapping is blocked (common on corporate/campus firewalls or strict VPNs), falling back to HTTPS relay."),
        ["diag.punch_both_sym_title"] = ("未打通直连：双端均为「对称型 NAT（NAT4）」，随机端口无法互穿", "未打通直連：雙端均為「對稱型 NAT（NAT4）」，隨機連接埠無法互穿", "Direct P2P Failed: Both Sides Behind Strict Symmetric NAT (NAT4)"),
        ["diag.punch_both_sym_desc"] = ("{0}。两边路由器（常见于「光猫拨号+路由器」双层路由、手机热点或运营商大内网）都属于严格的对称型 NAT4，每次发包都会随机换端口，打洞包互相撞不上。", "{0}。兩邊路由器（常見於「光貓撥號+路由器」雙層路由、手機熱點或電信商大內網）都屬於嚴格的對稱型 NAT4，每次發包都會隨機換連接埠，打洞包互相撞不上。", "{0}. Both routers (often optical-modem + secondary router double NAT, mobile hotspots, or strict CGNAT) randomize UDP ports per destination, preventing UDP hole-punching."),
        ["diag.punch_remote_sym_title"] = ("未打通直连：被控端处于「对称型 NAT（NAT4）/ 双层路由」环境", "未打通直連：被控端處於「對稱型 NAT（NAT4）/ 雙層路由」環境", "Direct P2P Failed: Remote Host Behind Symmetric NAT (NAT4) / Double Router"),
        ["diag.punch_remote_sym_desc"] = ("{0}。被控端网络对外端口随目标随机变化（常见于光猫未改桥接 + 二级路由器、企业路由或热点），外部打洞包无法对准它的端口。", "{0}。被控端網路對外連接埠隨目標隨機變化（常見於光貓未改橋接 + 二級路由器、企業路由或熱點），外部打洞包無法對準它的連接埠。", "{0}. The remote host's router randomizes external UDP ports (common with unbridged ISP modem + Wi-Fi router double NAT or corporate networks)."),
        ["diag.punch_local_sym_title"] = ("未打通直连：本机处于「对称型 NAT（NAT4）/ 双层路由 / 热点」环境", "未打通直連：本機處於「對稱型 NAT（NAT4）/ 雙層路由 / 熱點」環境", "Direct P2P Failed: Local Network Uses Symmetric NAT (NAT4) / Hotspot"),
        ["diag.punch_local_sym_desc"] = ("{0}。本机网络对外端口随机变化（常见于手机热点、公司网络或光猫+路由器双层 NAT），且未能通过 IPv6 直连，因此自动退回中转。", "{0}。本機網路對外連接埠隨機變化（常見於手機熱點、公司網路或光貓+路由器雙層 NAT），且未能透過 IPv6 直連，因此自動退回中轉。", "{0}. Your local network randomizes external UDP ports (common on mobile hotspots, office Wi-Fi, or double NAT) without end-to-end IPv6."),
        ["diag.punch_cgnat_title"] = ("未打通直连：缺少双端 IPv6，且运营商大内网（CGNAT）拦截了穿透", "未打通直連：缺少雙端 IPv6，且電信商大內網（CGNAT）攔截了穿透", "Direct P2P Failed: Missing End-to-End IPv6 & Blocked by ISP CGNAT"),
        ["diag.punch_cgnat_desc"] = ("{0}。双方宽带均处于运营商多层内网后面，路由器未能放行外部 UDP 穿透包，建议参照下方指南开启 IPv6 或 UPnP。", "{0}。雙方寬頻均處於電信商多層內網後面，路由器未能放行外部 UDP 穿透包，建議參照下方指南開啟 IPv6 或 UPnP。", "{0}. Both networks sit behind ISP CGNAT / strict router firewalls that dropped incoming UDP hole-punch packets. Enable IPv6 or UPnP below."),
        ["diag.proxy_relay_detour_note"] = ("另外检测到本机开着代理软件（{0}）：若未把 OpenUU 域名设为直连（DIRECT），中转流量会绕道海外代理节点导致延迟翻倍！", "另外偵測到本機開著代理軟體（{0}）：若未把 OpenUU 網域設為直連（DIRECT），中轉流量會繞道海外代理節點導致延遲翻倍！", "Also detected an active local proxy ({0}): if OpenUU domains aren't set to DIRECT, relay traffic detours through overseas proxy nodes and inflates latency!"),
        ["diag.guide_section_title"] = ("直连打洞提速与代理分流指南", "直連打洞提速與代理分流指南", "Direct P2P Router Setup & Proxy Bypass Guide"),
        ["diag.guide_toggle_hint"] = ("查看路由器开启直连（IPv6 / UPnP / NAT1）与代理直连分流教程（含 AI 智能体提示词）", "檢視路由器開啟直連（IPv6 / UPnP / NAT1）與代理直連分流教學（含 AI 智能體提示詞）", "Show Router P2P Guide (IPv6 / UPnP / NAT1) & Proxy Direct Rules (with AI Agent Prompts)"),
        ["diag.router_card_title"] = ("路由器开启直连指南（告别中转绕路）", "路由器開啟直連指南（告別中轉繞路）", "Router Setup for Direct P2P (Bypass Relay Caps)"),
        ["diag.router_card_sub"] = ("只需打通双端 IPv6，或改善任意一端路由器 NAT，就能从几百毫秒降到几毫秒至几十毫秒直连：", "只需打通雙端 IPv6，或改善任意一端路由器 NAT，就能從幾百毫秒降到幾毫秒至幾十毫秒直連：", "Enabling end-to-end IPv6 or relaxing NAT on either router unlocks full-speed direct P2P:"),
        ["diag.router_tip_1"] = ("1. 开启路由器与光猫 IPv6（最推荐、免公网 IPv4）：进入路由器后台打开 IPv6（选 Native / 原生模式）；若双端已有 IPv6 仍走中转，请关闭被控端路由器的「IPv6 防火墙 / SPI 防火墙」或放行 UDP 39481–39482 入站。", "1. 開啟路由器與光貓 IPv6（最推薦、免公網 IPv4）：進入路由器後台打開 IPv6（選 Native / 原生模式）；若雙端已有 IPv6 仍走中轉，請關閉被控端路由器的「IPv6 防火牆 / SPI 防火牆」或放行 UDP 39481–39482 入站。", "1. Enable Native IPv6 (Easiest, no public IPv4 needed): Turn on IPv6 on both routers. If both sides already have IPv6 yet still use Relay, disable the remote router's strict \"IPv6 SPI Firewall\" or allow inbound UDP 39481–39482."),
        ["diag.router_tip_2"] = ("2. 开启 UPnP 自动映射：在被控端路由器「高级设置 / 端口转发」里打开 UPnP，OpenUU 会自动向路由器申请直连端口。", "2. 開啟 UPnP 自動映射：在被控端路由器「進階設定 / 連接埠轉發」裡打開 UPnP，OpenUU 會自動向路由器申請直連連接埠。", "2. Enable UPnP: Turn on UPnP in the remote router's Advanced / Port Forwarding settings so OpenUU can automatically map its UDP port."),
        ["diag.router_tip_3"] = ("3. 光猫改桥接 + 开启全锥形 NAT（NAT1）：若家里是「光猫拨号 + 路由器」两层路由，双重 NAT 极易打洞失败；把光猫改桥接由路由器拨号，并开启「全锥形 NAT / Full Cone NAT1」成功率最高。", "3. 光貓改橋接 + 開啟全錐形 NAT（NAT1）：若家裡是「光貓撥號 + 路由器」兩層路由，雙重 NAT 極易打洞失敗；把光貓改橋接由路由器撥號，並開啟「全錐形 NAT / Full Cone NAT1」成功率最高。", "3. Bridge ISP Modem & Enable Full Cone NAT (NAT1): Double NAT (ISP modem + Wi-Fi router both routing) breaks hole-punching. Put the ISP modem in Bridge Mode and enable Full Cone NAT / NAT1 on your router."),
        ["diag.router_tip_4"] = ("4. 端口转发或 DMZ（有公网 IPv4 时）：在被控端路由器将外部 UDP 39481 与 UDP 39482 转发到被控电脑内网 IP（比整机开 DMZ 更安全；若图省事也可对该内网 IP 开启 DMZ）。", "4. 連接埠轉發或 DMZ（有公網 IPv4 時）：在被控端路由器將外部 UDP 39481 與 UDP 39482 轉發到被控電腦內網 IP（比整機開 DMZ 更安全；若圖省事也可對該內網 IP 開啟 DMZ）。", "4. Port Forwarding or DMZ (if you have public IPv4): Forward external UDP 39481 & UDP 39482 to the remote computer's LAN IP (safer than full DMZ, though DMZ also works)."),
        ["diag.btn_copy_router_ai"] = ("复制路由器 AI 提示词", "複製路由器 AI 提示詞", "Copy Router AI Agent Prompt"),
        ["diag.router_ai_hint"] = ("复制后粘贴给 AI 智能体（如 ChatGPT、Claude、豆包、WorkBuddy 等），附上光猫/路由器型号或后台截图即可让它带你配置（桌面 Agent 也可直接协助排查网关与后台设置）", "複製後貼給 AI 智能體（如 ChatGPT、Claude、豆包、WorkBuddy 等），附上光貓/路由器型號或後台截圖即可讓它帶你設定（桌面 Agent 也可直接協助排查閘道與後台設定）", "Paste into an AI Agent (ChatGPT, Claude, Doubao, WorkBuddy, etc.) with your modem/router model or admin screenshot — desktop agents can also inspect local gateway/UPnP state directly."),
        ["diag.proxy_card_title"] = ("代理软件直连分流指南（避免劫持打洞与绕道海外）", "代理軟體直連分流指南（避免劫持打洞與繞道海外）", "Proxy / VPN Direct-Routing Guide (Bypass TUN & Overseas Detours)"),
        ["diag.proxy_detected_badge"] = ("检测到本机代理/TUN：{0}", "偵測到本機代理/TUN：{0}", "Active Local Proxy/TUN: {0}"),
        ["diag.open_direct_interface"] = ("查看物理网卡直连设置", "檢視實體網卡直連設定", "Review physical adapter settings"),
        ["diag.proxy_card_desc"] = ("如需手动调整代理分流，以下规则可供参考。", "如需手動調整代理分流，以下規則可供參考。", "If you prefer to adjust proxy routing manually, you can use these example rules."),
        ["diag.btn_copy_proxy_rules"] = ("复制直连规则片段", "複製直連規則片段", "Copy Direct Rules"),
        ["diag.btn_copy_proxy_ai"] = ("复制代理分流 AI 提示词", "複製代理分流 AI 提示詞", "Copy Proxy AI Agent Prompt"),
        ["diag.proxy_ai_hint"] = ("复制后粘贴给 AI 智能体（如 WorkBuddy、Claude、ChatGPT、豆包等）：本地桌面 Agent 可自动帮你定位并修改代理配置文件，对话式 AI 也会给出傻瓜式步骤与现成规则", "複製後貼給 AI 智能體（如 WorkBuddy、Claude、ChatGPT、豆包等）：本機桌面 Agent 可自動幫你定位並修改代理設定檔，對話式 AI 也會給出步驟與現成規則", "Paste into an AI Agent (WorkBuddy, Claude, ChatGPT, Doubao, etc.): a desktop agent can automatically locate and update your proxy config file, or guide you step by step."),
        ["diag.router_ai_prompt_tpl"] = ("我正在优化远程桌面软件 OpenUU 的网络连接，希望打通 P2P 直连（不再走中转服务器）。\n当前链路检测结果：\n- 控制端网络：{0}\n- 被控端系统（{1}）网络：{2}\n- 打洞未通原因：{3}\n- OpenUU 直连与打洞所需端口：UDP 39481（直连 QUIC）与 UDP 39482（WAN P2P 打洞）\n\n请协助我完成配置：\n- 如果你是具备本机/浏览器操作能力的 AI Agent（如 WorkBuddy / Claude 等）：请先帮我检查本机网卡公网 IPv6、默认网关地址与 UPnP 状态，或在我打开路由器管理后台后直接协助定位相关设置项。\n- 如果你是对话式 AI（如 ChatGPT / 豆包等）：请结合我接下来提供的光猫/路由器品牌型号（或后台截图），用小白能看懂的步骤一步步教我：\n  1. 如何开启原生 IPv6，并关闭过严的 IPv6 SPI 入站防火墙（或放行 UDP 39481–39482 入站）；\n  2. 如何开启 UPnP，以及路由器里是否有「全锥形 NAT（Full Cone / NAT1）」开关；\n  3. 如何排查「光猫+路由器」双层 NAT（改光猫桥接），或在有公网 IPv4 时配置 UDP 39481–39482 端口映射 / DMZ。", "我正在最佳化遠端桌面軟體 OpenUU 的網路連線，希望打通 P2P 直連（不再走中轉伺服器）。\n目前鏈路檢測結果：\n- 控制端網路：{0}\n- 被控端系統（{1}）網路：{2}\n- 打洞未通原因：{3}\n- OpenUU 直連與打洞所需連接埠：UDP 39481（直連 QUIC）與 UDP 39482（WAN P2P 打洞）\n\n請協助我完成設定：\n- 如果你是具備本機/瀏覽器操作能力的 AI Agent（如 WorkBuddy / Claude 等）：請先幫我檢查本機網卡公網 IPv6、預設閘道位址與 UPnP 狀態，或在我開啟路由器管理後台後直接協助定位相關設定項。\n- 如果你是對話式 AI（如 ChatGPT / 豆包等）：請結合我接下來提供的光貓/路由器品牌型號（或後台截圖），用新手能看懂的步驟一步步教我：\n  1. 如何開啟原生 IPv6，並關閉過嚴的 IPv6 SPI 入站防火牆（或放行 UDP 39481–39482 入站）；\n  2. 如何開啟 UPnP，以及路由器裡是否有「全錐形 NAT（Full Cone / NAT1）」開關；\n  3. 如何排查「光貓+路由器」雙層 NAT（改光貓橋接），或在有公網 IPv4 時設定 UDP 39481–39482 連接埠轉發 / DMZ。", "I want to optimize my OpenUU remote desktop connection to achieve direct P2P instead of falling back to a relay server.\nLink Check Diagnostics:\n- Local client network: {0}\n- Remote host ({1}) network: {2}\n- Hole-punching failure cause: {3}\n- OpenUU ports: UDP 39481 (Direct QUIC) and UDP 39482 (WAN P2P Hole-Punching)\n\nPlease help me configure this:\n- If you are a desktop/browser AI Agent (e.g. WorkBuddy, Claude, Cursor, Antigravity): first inspect my local IPv6 address, default gateway, and UPnP state, or help locate the exact settings once I open my router admin page.\n- If you are a conversational AI assistant (e.g. ChatGPT, Doubao): based on the modem/router model or screenshot I share next, walk me step by step through:\n  1. Enabling native IPv6 and allowing inbound UDP 39481–39482 through the IPv6 SPI firewall;\n  2. Enabling UPnP and Full Cone NAT (NAT1) if available;\n  3. Resolving Double NAT (ISP modem bridge mode) or forwarding UDP 39481–39482 / DMZ on public IPv4."),
        ["diag.proxy_ai_prompt_tpl"] = ("我在 {0} 电脑上使用远程控制软件 OpenUU，同时开着代理软件（检测状态：{1}），导致 P2P UDP 打洞受阻或中转流量绕道海外代理节点。\n需要将以下 OpenUU 相关流量全部设为「直连（DIRECT）」，且不被 TUN 虚拟网卡或 Fake-IP 劫持：\n- 直连进程名：{2}\n- 直连专属域名：{3}\n- 直连 STUN 打洞域名：{4}\n- 涉及直连 UDP 端口：39481, 39482\n\n请协助我完成分流配置：\n- 如果你是具备本机文件操作能力的桌面 AI Agent（如 WorkBuddy / Claude / Cursor / Antigravity 等）：请先帮我检测本机正在运行的代理客户端（如 Clash Verge、Mihomo Party、Surge、Sing-box、v2rayN 等）及其配置文件路径，先备份原配置，再直接把上述进程与域名加入 DIRECT 直连规则及 TUN Fake-IP 绕过列表，并提示我重载生效。\n- 如果你是对话式 AI（如 ChatGPT / 豆包等）：请根据我接下来告知的代理软件名称或贴出的配置，给出具体的界面点击步骤与可直接复制粘贴的规则代码。", "我在 {0} 電腦上使用遠端控制軟體 OpenUU，同時開著代理軟體（偵測狀態：{1}），導致 P2P UDP 打洞受阻或中轉流量繞道海外代理節點。\n需要將以下 OpenUU 相關流量全部設為「直連（DIRECT）」，且不被 TUN 虛擬網卡或 Fake-IP 劫持：\n- 直連處理程序名稱：{2}\n- 直連專屬網域：{3}\n- 直連 STUN 打洞網域：{4}\n- 涉及直連 UDP 連接埠：39481, 39482\n\n請協助我完成分流設定：\n- 如果你是具備本機檔案操作能力的桌面 AI Agent（如 WorkBuddy / Claude / Cursor / Antigravity 等）：請先幫我偵測本機正在執行的代理用戶端（如 Clash Verge、Mihomo Party、Surge、Sing-box、v2rayN 等）及其設定檔路徑，先備份原設定，再直接把上述處理程序與網域加入 DIRECT 直連規則及 TUN Fake-IP 繞過清單，並提示我重載生效。\n- 如果你是對話式 AI（如 ChatGPT / 豆包等）：請根據我接下來告知的代理軟體名稱或貼出的設定，給出具體的介面點擊步驟與可直接複製貼上的規則程式碼。", "I am running the OpenUU remote desktop app on {0} alongside a proxy/VPN client (detected: {1}), which blocks UDP P2P hole-punching or detours relay traffic through overseas proxy nodes.\nAll OpenUU traffic below should be routed via DIRECT and excluded from TUN Fake-IP interception:\n- Process names for DIRECT: {2}\n- Domains for DIRECT: {3}\n- STUN domains for DIRECT: {4}\n- Direct UDP ports: 39481, 39482\n\nPlease help configure this:\n- If you are a desktop AI Agent with local file access (e.g. WorkBuddy, Claude, Cursor, Antigravity): detect which proxy client (Clash Verge, Mihomo, Surge, Sing-box, v2rayN, etc.) is installed/running, back up the active profile/mixin config, add these DIRECT and Fake-IP bypass rules directly, and help reload the config.\n- If you are a conversational AI assistant (e.g. ChatGPT, Doubao): ask which proxy app I use (or read the config I paste next) and give clear GUI steps plus ready-to-paste rules."),
        ["community.join_group"] = ("加入群聊", "加入群組", "Community"),
        ["community.announcements"] = ("公告", "公告", "Notices"),
        ["community.join_group_title"] = ("加入官方交流群", "加入官方社群", "Join OpenUU Community"),
        ["community.join_group_sub"] = ("交流使用心得、反馈问题与获取最新动态", "交流使用心得、回報問題與取得最新動態", "Get support, share feedback, and stay up to date"),
        ["community.announcements_title"] = ("官方公告", "官方公告", "Announcements"),
        ["community.announcements_sub"] = ("最新动态与历史公告记录", "最新動態與歷史公告紀錄", "Latest updates and announcement history"),
        ["community.history_list"] = ("历史公告", "歷史公告", "History"),
        ["community.latest_badge"] = ("最新", "最新", "NEW"),
        ["community.mark_all_read"] = ("全部已读", "全部已讀", "Mark All Read"),
        ["community.refresh"] = ("刷新", "重新整理", "Refresh"),
        ["community.loading"] = ("正在加载...", "正在載入...", "Loading..."),
        ["community.group_empty"] = ("暂无可用群聊信息，请稍后刷新重试", "暫無可用群組資訊，請稍後重新整理重試", "No community groups available right now. Try refreshing."),
        ["community.announcements_empty"] = ("暂无公告", "暫無公告", "No announcements yet."),
        ["community.image_unavailable"] = ("图片暂未上传或加载失败", "圖片暫未上傳或載入失敗", "Image unavailable"),
        ["community.copied"] = ("已复制", "已複製", "Copied"),
        ["community.open_link"] = ("打开链接", "開啟連結", "Open Link"),
        ["proxy.phone_screen_off_tip"] = ("熄灭被控手机屏幕（局域网省电防烧屏）", "熄滅被控手機螢幕（區域網路省電防烙印）", "Turn Off Phone Screen (LAN Power Saving)"),
        ["proxy.phone_screen_wake_tip"] = ("被控手机已熄屏 · 点击恢复亮屏", "被控手機已熄屏 · 點擊恢復亮屏", "Phone Screen Is Off · Click to Wake"),
        ["proxy.phone_screen_off_lan_only_tip"] = ("手机熄屏仅支持物理局域网直连", "手機熄屏僅支援實體區域網路直連", "Phone Screen-Off Is Available on Physical LAN Only"),
        ["proxy.phone_screen_off_disabled_host_tip"] = ("请先在被控手机端开启「局域网被控允许熄屏」", "請先在被控手機端開啟「區域網路被控允許熄屏」", "Enable \"Allow Screen-Off on LAN\" on the Phone First")
    };
}
