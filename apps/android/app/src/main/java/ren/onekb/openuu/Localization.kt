package ren.onekb.openuu

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import java.util.Locale
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import ren.onekb.openuu.l10n.l10nStrings_de
import ren.onekb.openuu.l10n.l10nStrings_es
import ren.onekb.openuu.l10n.l10nStrings_fr
import ren.onekb.openuu.l10n.l10nStrings_ja
import ren.onekb.openuu.l10n.l10nStrings_ko
import ren.onekb.openuu.l10n.l10nStrings_ptBR
import ren.onekb.openuu.l10n.l10nStrings_ru

enum class AppLanguage(val code: String) {
    SYSTEM("system"),
    ZH_HANS("zh-Hans"),
    ZH_HANT("zh-Hant"),
    EN("en"),
    JA("ja"),
    KO("ko"),
    DE("de"),
    ES("es"),
    FR("fr"),
    PT_BR("pt-BR"),
    RU("ru");

    val displayName: String
        get() = when (this) {
            SYSTEM -> L10n.t("lang.follow_system")
            ZH_HANS -> "简体中文"
            ZH_HANT -> "繁體中文"
            EN -> "English"
            JA -> "日本語"
            KO -> "한국어"
            DE -> "Deutsch"
            ES -> "Español"
            FR -> "Français"
            PT_BR -> "Português (Brasil)"
            RU -> "Русский"
        }

    companion object {
        fun fromCode(raw: String?): AppLanguage =
            entries.firstOrNull { it.code.equals(raw?.trim(), ignoreCase = true) } ?: SYSTEM
    }
}

enum class ResolvedLanguage(val code: String) {
    ZH_HANS("zh-Hans"),
    ZH_HANT("zh-Hant"),
    EN("en"),
    JA("ja"),
    KO("ko"),
    DE("de"),
    ES("es"),
    FR("fr"),
    PT_BR("pt-BR"),
    RU("ru");

    companion object {
        fun fromSystem(): ResolvedLanguage {
            val loc = Locale.getDefault()
            val lang = loc.language.lowercase(Locale.US)
            if (lang == "zh") {
                val script = loc.script.lowercase(Locale.US)
                val country = loc.country.uppercase(Locale.US)
                val tag = loc.toLanguageTag().lowercase(Locale.US)
                if (script == "hant" || country == "TW" || country == "HK" || country == "MO" || tag.contains("hant")) {
                    return ZH_HANT
                }
                return ZH_HANS
            }
            return when (lang) {
                "ja" -> JA
                "ko" -> KO
                "de" -> DE
                "es" -> ES
                "fr" -> FR
                "pt" -> PT_BR
                "ru" -> RU
                else -> EN
            }
        }

        fun resolve(selection: AppLanguage): ResolvedLanguage = when (selection) {
            AppLanguage.SYSTEM -> fromSystem()
            AppLanguage.ZH_HANS -> ZH_HANS
            AppLanguage.ZH_HANT -> ZH_HANT
            AppLanguage.EN -> EN
            AppLanguage.JA -> JA
            AppLanguage.KO -> KO
            AppLanguage.DE -> DE
            AppLanguage.ES -> ES
            AppLanguage.FR -> FR
            AppLanguage.PT_BR -> PT_BR
            AppLanguage.RU -> RU
        }
    }
}

val LocalAppLanguage = compositionLocalOf { ResolvedLanguage.fromSystem() }

@Composable
fun tr(key: String, vararg args: Any): String {
    val lang = LocalAppLanguage.current
    return L10n.tFor(lang, key, *args)
}

object L10n {
    private const val PREFS_NAME = "openuu_i18n_prefs"
    private const val KEY_LANG = "app_language"

    @Volatile
    private var initialized = false

    private val _selectionFlow = MutableStateFlow(AppLanguage.SYSTEM)
    val selectionFlow: StateFlow<AppLanguage> = _selectionFlow.asStateFlow()

    private val _resolvedFlow = MutableStateFlow(ResolvedLanguage.fromSystem())
    val resolvedFlow: StateFlow<ResolvedLanguage> = _resolvedFlow.asStateFlow()

    val current: ResolvedLanguage
        get() = _resolvedFlow.value

    fun init(context: Context) {
        if (initialized) return
        synchronized(this) {
            if (initialized) return
            val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val sel = AppLanguage.fromCode(prefs.getString(KEY_LANG, AppLanguage.SYSTEM.code))
            _selectionFlow.value = sel
            _resolvedFlow.value = ResolvedLanguage.resolve(sel)
            initialized = true
        }
    }

    fun setSelection(context: Context, lang: AppLanguage) {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putString(KEY_LANG, lang.code).apply()
        _selectionFlow.value = lang
        _resolvedFlow.value = ResolvedLanguage.resolve(lang)
    }

    fun refreshSystemLocale() {
        if (_selectionFlow.value == AppLanguage.SYSTEM) {
            _resolvedFlow.value = ResolvedLanguage.fromSystem()
        }
    }

    fun t(key: String, vararg args: Any): String = tFor(current, key, *args)

    private fun extraTable(lang: ResolvedLanguage): Map<String, String>? = when (lang) {
        ResolvedLanguage.JA -> l10nStrings_ja
        ResolvedLanguage.KO -> l10nStrings_ko
        ResolvedLanguage.DE -> l10nStrings_de
        ResolvedLanguage.ES -> l10nStrings_es
        ResolvedLanguage.FR -> l10nStrings_fr
        ResolvedLanguage.PT_BR -> l10nStrings_ptBR
        ResolvedLanguage.RU -> l10nStrings_ru
        else -> null
    }

    fun tFor(lang: ResolvedLanguage, key: String, vararg args: Any): String {
        val extraVal = extraTable(lang)?.get(key)
        val tpl = extraVal ?: run {
            val entry = strings[key] ?: return key
            when (lang) {
                ResolvedLanguage.ZH_HANS -> entry.zhHans
                ResolvedLanguage.ZH_HANT -> entry.zhHant
                else -> entry.en
            }
        }
        return if (args.isEmpty()) tpl else String.format(Locale.US, tpl, *args)
    }

    private val coreExactKeyMap: Map<String, String> = mapOf(
        "未启动" to "core.exact.not_started",
        "已停止" to "core.exact.stopped",
        "正在连接跨网打洞/中继网络..." to "core.exact.connecting_wan",
        "跨网就绪（寻址服务 + 中继在线）" to "core.exact.wan_ready",
        "寻址服务已注册（直连 IPv6/UDP 就绪）" to "core.exact.coord_ready",
        "跨网中继已就绪（未配寻址服，可复制连接串跨网直连）" to "core.exact.relay_only",
        "局域网 / IPv6 直连就绪" to "core.exact.lan_ready",
        "局域网直连未响应，正在自动切换跨网穿透通道..." to "core.exact.lan_timeout",
        "正在解析跨网连接串并提取候选路由..." to "core.exact.parse_ticket",
        "寻址服务未命中，正在使用本地缓存地址尝试重连..." to "core.exact.coord_miss",
        "未配置 9 位设备码寻址服务地址：请在「网络与日志」点击「使用公共服务域名」，或直接粘贴被控端复制的 openuu:// 跨网连接串" to "core.exact.no_coord_mobile",
        "正在准备对端公钥直连与加密中继路由..." to "core.exact.prep_routes",
        "正在初始化本机打洞组件并探测本地 NAT 公网映射..." to "core.exact.init_nat",
        "连接超时：双方中继或直连 UDP 不可达" to "core.exact.timeout_udp",
        "原连接串可能已变更，正在向寻址服务查询最新地址..." to "core.exact.ticket_stale",
        "已获取最新在线地址，正在初始化第 2 次穿透重连..." to "core.exact.retry_2nd",
        "检测到本机网络通道可能已失效，正在重建打洞组件并自动重试..." to "core.exact.rebuild_net",
        "重试连接超时（22s）：请检查双方网络/代理或自建中继连通性" to "core.exact.retry_timeout",
        "配对端口或 6 位配对码为空" to "core.exact.adb_pair_empty",
        "6 位配对码不匹配，请确认数字后重试" to "core.exact.adb_pair_mismatch",
        "无线调试配对握手超时" to "core.exact.adb_pair_timeout",
        "无线调试连接端口或命令为空" to "core.exact.adb_port_empty",
        "无线调试 TLS 握手超时" to "core.exact.adb_tls_timeout",
        "执行 ADB Shell 命令超时" to "core.exact.adb_cmd_timeout",
        "正在通过加密中继节点寻呼远端主机..." to "core.exact.paging_relay",
        "正在穿透双端路由器 NAT 防火墙，协商最优低延迟路径..." to "core.exact.traversing_nat",
        "直连打洞响应较慢，正在并行等待加密中继通道兜底握手（已用时 6s）..." to "core.exact.slow_direct_6s",
        "跨网链路延迟较高，仍在持续重试握手中（已用时 11s）..." to "core.exact.high_latency_11s",
        "仍在等待远端主机响应（16s / 22s 超时保护，请确认被控端在线）..." to "core.exact.waiting_host_16s",
        "直连握手超时，正在切换跨网穿透重试..." to "core.exact.direct_timeout_retry",
        "跨网握手超时：远端主机未响应身份认证" to "core.exact.wan_handshake_timeout",
        "连接超时：对方设备离线或中继/UDP 不可达" to "core.exact.timeout_offline",
        "握手超时：远端主机未响应身份认证" to "core.exact.handshake_timeout",
        "未配置设备码寻址服务器地址 (coord_url)" to "core.exact.no_coord_url",
        "未获取到有效的发布版本信息" to "core.exact.no_valid_release",
        "未获取到有效的测试版发布信息" to "core.exact.no_valid_beta",
        "已最小化" to "core.exact.win_minimized",
        "全屏" to "core.exact.win_fullscreen",
        "其他桌面" to "core.exact.win_other_space",
        "虚拟屏" to "core.exact.win_virtual_display",
        "外接屏" to "core.exact.win_external_display"
    )

    private fun translateCoreExtra(raw: String, extra: Map<String, String>): String? {
        fun trFrag(s: String): String = s
            .replace("设备代码不存在或访问密码错误", extra["core.frag.invalid_code_pin"] ?: "Invalid device code or access password")
            .replace("尝试次数过多，请稍后再试", extra["core.frag.rate_limited"] ?: "Too many attempts, please try again later")
            .replace("（无中继地址，候选直连IP=", extra["core.frag.no_relay_ips"] ?: " (no relay, direct IP candidates=")
            .replace("（目标中继=", extra["core.frag.target_relay"] ?: " (relay=")
            .replace("，候选直连IP=", extra["core.frag.direct_ips"] ?: ", direct IP candidates=")
            .replace("）", ")")
            .replace("局域网直连", extra["core.frag.lan_direct"] ?: "LAN Direct")
            .replace("P2P 直连", extra["core.frag.p2p_direct"] ?: "P2P Direct")
            .replace("中继保底", extra["core.frag.relay"] ?: "Relay")
            .replace("加密中继", extra["core.frag.encrypted_relay"] ?: "Encrypted Relay")

        fun fmt(key: String, arg: String): String? =
            extra[key]?.replace("%s", arg)

        coreExactKeyMap[raw]?.let { k -> extra[k]?.let { return it } }
        if (raw.startsWith("error: ")) return fmt("core.tpl.error", translateCoreMessage(raw.removePrefix("error: ")))
        if (raw.startsWith("跨网组件启动失败: ")) return fmt("core.tpl.wan_start_fail", raw.removePrefix("跨网组件启动失败: "))
        if (raw.startsWith("寻址注册拒绝: ")) return fmt("core.tpl.coord_reg_rejected", translateCoreMessage(raw.removePrefix("寻址注册拒绝: ")))
        if (raw.startsWith("中继在线（寻址服务暂不可达，可用连接串直连: ") && raw.endsWith("）")) return fmt("core.tpl.relay_online_coord_down", raw.removePrefix("中继在线（寻址服务暂不可达，可用连接串直连: ").removeSuffix("）"))
        if (raw.startsWith("寻址服务连接失败: ")) return fmt("core.tpl.coord_conn_fail", raw.removePrefix("寻址服务连接失败: "))
        if (raw.startsWith("正在解析目标地址 ") && raw.endsWith("...")) return fmt("core.tpl.resolving_addr", raw.removePrefix("正在解析目标地址 ").removeSuffix("..."))
        if (raw.startsWith("正在解析历史直连地址 ") && raw.endsWith("...")) return fmt("core.tpl.resolving_cached", raw.removePrefix("正在解析历史直连地址 ").removeSuffix("..."))
        if (raw.startsWith("正在向 ") && raw.endsWith(" 发起 QUIC 加密握手与身份验证...")) return fmt("core.tpl.quic_handshake", raw.removePrefix("正在向 ").removeSuffix(" 发起 QUIC 加密握手与身份验证..."))
        if (raw.startsWith("正在查询设备代码 ") && raw.endsWith(" 的在线地址与中继路由...")) return fmt("core.tpl.lookup_code", raw.removePrefix("正在查询设备代码 ").removeSuffix(" 的在线地址与中继路由..."))
        if (raw.startsWith("已获取目标节点路由")) return fmt("core.tpl.resolved_route", trFrag(raw.removePrefix("已获取目标节点路由")))
        if (raw.startsWith("正在通过 ") && raw.endsWith(" 尝试穿透连接目标设备...")) return fmt("core.tpl.traversal_via", trFrag(raw.removePrefix("正在通过 ").removeSuffix(" 尝试穿透连接目标设备...")))
        if (raw.startsWith("正在通过 ") && raw.endsWith(" 重试连接目标设备...")) return fmt("core.tpl.retry_via", trFrag(raw.removePrefix("正在通过 ").removeSuffix(" 重试连接目标设备...")))
        if (raw.startsWith("正在尝试局域网直连 ") && raw.endsWith("...")) return fmt("core.tpl.try_lan", raw.removePrefix("正在尝试局域网直连 ").removeSuffix("..."))
        if (raw.startsWith("已建立跨网安全通道（") && raw.endsWith("），正在验证设备访问权限...")) return fmt("core.tpl.wan_tunnel", trFrag(raw.removePrefix("已建立跨网安全通道（").removeSuffix("），正在验证设备访问权限...")))
        if (raw.startsWith("寻址服务返回异常 (")) return fmt("core.tpl.coord_err", trFrag(raw.removePrefix("寻址服务返回异常 ")))
        if (raw.startsWith("寻址服务请求失败: ")) return fmt("core.tpl.coord_req_fail", raw.removePrefix("寻址服务请求失败: "))
        if (raw.startsWith("寻址服务暂不可达（")) return fmt("core.tpl.coord_unreachable", raw.removePrefix("寻址服务暂不可达（").removeSuffix("）"))
        if (raw.startsWith("访问密码或身份认证失败: ")) return fmt("core.tpl.auth_fail", raw.removePrefix("访问密码或身份认证失败: "))
        if (raw.startsWith("建立穿透通道失败: ")) return fmt("core.tpl.tunnel_fail", raw.removePrefix("建立穿透通道失败: "))
        if (raw.startsWith("直连失败 (")) return fmt("core.tpl.direct_fail", raw.removePrefix("直连失败 "))
        if (raw.startsWith("无法连接目标地址 ")) return fmt("core.tpl.cannot_connect", raw.removePrefix("无法连接目标地址 "))
        if (raw.startsWith("无法解析地址 ")) return fmt("core.tpl.cannot_resolve", raw.removePrefix("无法解析地址 "))
        if (raw.startsWith("跨网连接串无效: ")) return fmt("core.tpl.invalid_ticket", raw.removePrefix("跨网连接串无效: "))
        if (raw.startsWith("寻址服务注册失败: ")) return fmt("core.tpl.coord_reg_fail", raw.removePrefix("寻址服务注册失败: "))
        if (raw.startsWith("无法连接无线调试配对端口 ")) return fmt("core.tpl.adb_pair_conn_fail", raw.removePrefix("无法连接无线调试配对端口 "))
        if (raw.startsWith("连接无线调试配对端口超时 ")) return fmt("core.tpl.adb_pair_conn_timeout", raw.removePrefix("连接无线调试配对端口超时 "))
        if (raw.startsWith("无线调试配对失败: ")) return fmt("core.tpl.adb_pair_fail", raw.removePrefix("无线调试配对失败: "))
        if (raw.startsWith("无法连接无线调试端口 ")) return fmt("core.tpl.adb_conn_fail", raw.removePrefix("无法连接无线调试端口 "))
        if (raw.startsWith("连接无线调试端口超时 ")) return fmt("core.tpl.adb_conn_timeout", raw.removePrefix("连接无线调试端口超时 "))
        if (raw.startsWith("无线调试鉴权失败（若尚未配对，请先进行配对码配对）: ")) return fmt("core.tpl.adb_auth_fail", raw.removePrefix("无线调试鉴权失败（若尚未配对，请先进行配对码配对）: "))
        if (raw.startsWith("执行 ADB Shell 命令失败: ")) return fmt("core.tpl.adb_cmd_fail", raw.removePrefix("执行 ADB Shell 命令失败: "))
        if (raw.startsWith("构建 ADB TLS 证书失败: ")) return fmt("core.tpl.adb_cert_fail", raw.removePrefix("构建 ADB TLS 证书失败: "))
        if (raw.startsWith("初始化 ADB TLS 配置失败: ")) return fmt("core.tpl.adb_tls_init_fail", raw.removePrefix("初始化 ADB TLS 配置失败: "))
        if (raw.startsWith("RSA-2048 密钥生成失败: ")) return fmt("core.tpl.adb_rsa_fail", raw.removePrefix("RSA-2048 密钥生成失败: "))
        if (raw.startsWith("导出 PKCS#8 密钥失败: ")) return fmt("core.tpl.adb_pkcs8_fail", raw.removePrefix("导出 PKCS#8 密钥失败: "))
        if (raw.startsWith("发现同局域网设备 ") && raw.endsWith("，正在建立局域网高速直连...")) return fmt("core.tpl.found_lan_device", raw.removePrefix("发现同局域网设备 ").removeSuffix("，正在建立局域网高速直连..."))
        if (raw.startsWith("正在连接寻址服务验证设备码 ") && raw.endsWith("...")) return fmt("core.tpl.verifying_code", raw.removePrefix("正在连接寻址服务验证设备码 ").removeSuffix("..."))
        if (raw.startsWith("正在通过已信任设备密钥获取 ") && raw.endsWith(" 最新在线地址...")) return fmt("core.tpl.trusted_key_lookup", raw.removePrefix("正在通过已信任设备密钥获取 ").removeSuffix(" 最新在线地址..."))
        if (raw.startsWith("正在查询已信任设备 ") && raw.endsWith(" 的最新在线地址...")) return fmt("core.tpl.trusted_device_lookup", raw.removePrefix("正在查询已信任设备 ").removeSuffix(" 的最新在线地址..."))
        if (raw.startsWith("检测到同网段内网地址 ") && raw.endsWith("，正在并发竞速内网直连与跨网穿透...")) return fmt("core.tpl.same_subnet_race", raw.removePrefix("检测到同网段内网地址 ").removeSuffix("，正在并发竞速内网直连与跨网穿透..."))
        if (raw.startsWith("正在并发发起 IPv6 / UDP 打洞（") && raw.endsWith(" 个候选地址）与中继保底握手...")) return fmt("core.tpl.race_ipv6_udp", raw.removePrefix("正在并发发起 IPv6 / UDP 打洞（").removeSuffix(" 个候选地址）与中继保底握手..."))
        if (raw.startsWith("正在并发发起 P2P 打洞（") && raw.endsWith(" 个候选地址）与加密中继握手...")) return fmt("core.tpl.race_p2p", raw.removePrefix("正在并发发起 P2P 打洞（").removeSuffix(" 个候选地址）与加密中继握手..."))
        if (raw.startsWith("正在向 ") && raw.endsWith(" 个候选直连地址发起 UDP / IPv6 穿透...")) return fmt("core.tpl.direct_udp_ipv6", raw.removePrefix("正在向 ").removeSuffix(" 个候选直连地址发起 UDP / IPv6 穿透..."))
        if (raw.startsWith("网络隧道已打通（") && raw.endsWith("），正在校验访问密码与设备身份...")) return fmt("core.tpl.tunnel_established", trFrag(raw.removePrefix("网络隧道已打通（").removeSuffix("），正在校验访问密码与设备身份...")))
        if (raw.startsWith("connected to host: ")) return fmt("core.tpl.connected_to_host", trFrag(raw.removePrefix("connected to host: ")))
        if (raw.startsWith("查询寻址服务失败: ")) return fmt("core.tpl.coord_query_fail", raw.removePrefix("查询寻址服务失败: "))
        if (raw.startsWith("寻址服务返回 HTTP ")) return fmt("core.tpl.coord_http_err", raw.removePrefix("寻址服务返回 HTTP "))
        if (raw.startsWith("解析寻址响应失败: ")) return fmt("core.tpl.coord_parse_fail", raw.removePrefix("解析寻址响应失败: "))
        if (raw.startsWith("批量查询寻址服务失败: ")) return fmt("core.tpl.coord_batch_query_fail", raw.removePrefix("批量查询寻址服务失败: "))
        if (raw.startsWith("解析批量寻址响应失败: ")) return fmt("core.tpl.coord_batch_parse_fail", raw.removePrefix("解析批量寻址响应失败: "))
        if (raw.startsWith("请求更新接口失败: ")) return fmt("core.tpl.update_req_fail", raw.removePrefix("请求更新接口失败: "))
        if (raw.startsWith("更新接口返回 HTTP ")) return fmt("core.tpl.update_http_err", raw.removePrefix("更新接口返回 HTTP "))
        if (raw.startsWith("解析版本信息失败: ")) return fmt("core.tpl.update_parse_fail", raw.removePrefix("解析版本信息失败: "))
        if (raw.startsWith("请求更新列表失败: ")) return fmt("core.tpl.update_list_req_fail", raw.removePrefix("请求更新列表失败: "))
        if (raw.startsWith("解析版本列表失败: ")) return fmt("core.tpl.update_list_parse_fail", raw.removePrefix("解析版本列表失败: "))
        if (raw.startsWith("HTTP 客户端初始化失败: ")) return fmt("core.tpl.http_client_init_fail", raw.removePrefix("HTTP 客户端初始化失败: "))
        val replaced = trFrag(raw)
        return if (replaced != raw) replaced else null
    }

    fun translateCoreMessage(raw: String): String {
        when (raw.removePrefix("connect failed: ")) {
            "Tailscale VPN unavailable" -> return t("tail.vpn")
            "Tailscale MagicDNS unavailable" -> return t("tail.dns")
            "Tailscale peer unavailable" -> return t("tail.peer")
            "Tailscale device not visible" -> return t("tail.peer")
            "Tailscale device match ambiguous" -> return t("tail.peer")
            "Tailscale device identity mismatch" -> return t("tail.mismatch")
            "Tailscale device code lookup failed" -> return t("tail.lookup")
            "Matching Tailscale device code" -> return t("tail.checking")
        }
        val lang = current
        if (lang == ResolvedLanguage.ZH_HANS || raw.isEmpty()) return raw
        extraTable(lang)?.let { table ->
            translateCoreExtra(raw, table)?.let { return it }
        }

        coreExactMap[raw]?.let { pair ->
            return if (lang == ResolvedLanguage.ZH_HANT) pair.zhHant else pair.en
        }

        if (raw.startsWith("error: ")) {
            val inner = translateCoreMessage(raw.removePrefix("error: "))
            return if (lang == ResolvedLanguage.ZH_HANT) "錯誤：$inner" else "Error: $inner"
        }
        if (raw.startsWith("跨网组件启动失败: ")) {
            val detail = raw.removePrefix("跨网组件启动失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "跨網元件啟動失敗: $detail" else "WAN component failed to start: $detail"
        }
        if (raw.startsWith("寻址注册拒绝: ")) {
            val detail = translateCoreMessage(raw.removePrefix("寻址注册拒绝: "))
            return if (lang == ResolvedLanguage.ZH_HANT) "尋址註冊拒絕: $detail" else "Signaling registration rejected: $detail"
        }
        if (raw.startsWith("中继在线（寻址服务暂不可达，可用连接串直连: ") && raw.endsWith("）")) {
            val detail = raw.removePrefix("中继在线（寻址服务暂不可达，可用连接串直连: ").removeSuffix("）")
            return if (lang == ResolvedLanguage.ZH_HANT) "中繼線上（尋址服務暫不可達，可用連線串直連: $detail）" else "Relay online (signaling unreachable; direct link available: $detail)"
        }
        if (raw.startsWith("寻址服务连接失败: ")) {
            val detail = raw.removePrefix("寻址服务连接失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "尋址服務連線失敗: $detail" else "Failed to connect to signaling server: $detail"
        }
        if (raw.startsWith("正在解析目标地址 ") && raw.endsWith("...")) {
            val addr = raw.removePrefix("正在解析目标地址 ").removeSuffix("...")
            return if (lang == ResolvedLanguage.ZH_HANT) "正在解析目標位址 $addr..." else "Resolving target address $addr..."
        }
        if (raw.startsWith("正在解析历史直连地址 ") && raw.endsWith("...")) {
            val addr = raw.removePrefix("正在解析历史直连地址 ").removeSuffix("...")
            return if (lang == ResolvedLanguage.ZH_HANT) "正在解析歷史直連位址 $addr..." else "Resolving cached direct address $addr..."
        }
        if (raw.startsWith("正在向 ") && raw.endsWith(" 发起 QUIC 加密握手与身份验证...")) {
            val addr = raw.removePrefix("正在向 ").removeSuffix(" 发起 QUIC 加密握手与身份验证...")
            return if (lang == ResolvedLanguage.ZH_HANT) {
                "正在向 $addr 發起 QUIC 加密交握與身分驗證..."
            } else {
                "Starting QUIC handshake & auth with $addr..."
            }
        }
        if (raw.startsWith("正在查询设备代码 ") && raw.endsWith(" 的在线地址与中继路由...")) {
            val code = raw.removePrefix("正在查询设备代码 ").removeSuffix(" 的在线地址与中继路由...")
            return if (lang == ResolvedLanguage.ZH_HANT) {
                "正在查詢裝置代碼 $code 的線上位址與中繼路由..."
            } else {
                "Looking up online route for device code $code..."
            }
        }
        if (raw.startsWith("已获取目标节点路由")) {
            val rest = raw.removePrefix("已获取目标节点路由")
            return if (lang == ResolvedLanguage.ZH_HANT) {
                "已取得目標節點路由" + translateFragments(rest, lang)
            } else {
                "Resolved peer route" + translateFragments(rest, lang)
            }
        }
        if (raw.startsWith("正在通过 ") && raw.endsWith(" 尝试穿透连接目标设备...")) {
            val mid = raw.removePrefix("正在通过 ").removeSuffix(" 尝试穿透连接目标设备...")
            return if (lang == ResolvedLanguage.ZH_HANT) {
                "正在透過 ${translateFragments(mid, lang)} 嘗試穿透連線目標裝置..."
            } else {
                "Attempting traversal via ${translateFragments(mid, lang)}..."
            }
        }
        if (raw.startsWith("正在通过 ") && raw.endsWith(" 重试连接目标设备...")) {
            val mid = raw.removePrefix("正在通过 ").removeSuffix(" 重试连接目标设备...")
            return if (lang == ResolvedLanguage.ZH_HANT) {
                "正在透過 ${translateFragments(mid, lang)} 重試連線目標裝置..."
            } else {
                "Retrying connection via ${translateFragments(mid, lang)}..."
            }
        }
        if (raw.startsWith("正在尝试局域网直连 ") && raw.endsWith("...")) {
            val addr = raw.removePrefix("正在尝试局域网直连 ").removeSuffix("...")
            return if (lang == ResolvedLanguage.ZH_HANT) "正在嘗試區域網路直連 $addr..." else "Trying LAN direct connection to $addr..."
        }
        if (raw.startsWith("已建立跨网安全通道（") && raw.endsWith("），正在验证设备访问权限...")) {
            val mode = raw.removePrefix("已建立跨网安全通道（").removeSuffix("），正在验证设备访问权限...")
            return if (lang == ResolvedLanguage.ZH_HANT) {
                "已建立跨網安全通道（${translateFragments(mode, lang)}），正在驗證裝置存取權限..."
            } else {
                "Encrypted WAN tunnel established (${translateFragments(mode, lang)}), verifying access..."
            }
        }
        if (raw.startsWith("寻址服务返回异常 (")) {
            val rest = raw.removePrefix("寻址服务返回异常 ")
            return if (lang == ResolvedLanguage.ZH_HANT) {
                "尋址服務回傳異常 ${translateFragments(rest, lang)}"
            } else {
                "Signaling server error ${translateFragments(rest, lang)}"
            }
        }
        if (raw.startsWith("寻址服务请求失败: ")) {
            val rest = raw.removePrefix("寻址服务请求失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "尋址服務請求失敗: $rest" else "Signaling request failed: $rest"
        }
        if (raw.startsWith("寻址服务暂不可达（")) {
            val rest = raw.removePrefix("寻址服务暂不可达（").removeSuffix("）")
            return if (lang == ResolvedLanguage.ZH_HANT) "尋址服務暫時無法連線（$rest）" else "Signaling server unreachable ($rest)"
        }
        if (raw.startsWith("访问密码或身份认证失败: ")) {
            val rest = raw.removePrefix("访问密码或身份认证失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "存取密碼或身分驗證失敗: $rest" else "Access password or auth failed: $rest"
        }
        if (raw.startsWith("建立穿透通道失败: ")) {
            val rest = raw.removePrefix("建立穿透通道失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "建立穿透通道失敗: $rest" else "Failed to establish traversal tunnel: $rest"
        }
        if (raw.startsWith("直连失败 (")) {
            val rest = raw.removePrefix("直连失败 ")
            return if (lang == ResolvedLanguage.ZH_HANT) "直連失敗 $rest" else "Direct connection failed $rest"
        }
        if (raw.startsWith("无法连接目标地址 ")) {
            val rest = raw.removePrefix("无法连接目标地址 ")
            return if (lang == ResolvedLanguage.ZH_HANT) "無法連線目標位址 $rest" else "Cannot connect to $rest"
        }
        if (raw.startsWith("无法解析地址 ")) {
            val rest = raw.removePrefix("无法解析地址 ")
            return if (lang == ResolvedLanguage.ZH_HANT) "無法解析位址 $rest" else "Cannot resolve address $rest"
        }
        if (raw.startsWith("跨网连接串无效: ")) {
            val rest = raw.removePrefix("跨网连接串无效: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "跨網連線串無效: $rest" else "Invalid direct link: $rest"
        }
        if (raw.startsWith("寻址服务注册失败: ")) {
            val rest = raw.removePrefix("寻址服务注册失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "尋址服務註冊失敗: $rest" else "Signaling registration failed: $rest"
        }
        // local_adb.rs messages
        if (raw.startsWith("无法连接无线调试配对端口 ")) {
            val rest = raw.removePrefix("无法连接无线调试配对端口 ")
            return if (lang == ResolvedLanguage.ZH_HANT) "無法連線無線偵錯配對連接埠 $rest" else "Failed to connect to Wireless Debugging pairing port $rest"
        }
        if (raw.startsWith("连接无线调试配对端口超时 ")) {
            val rest = raw.removePrefix("连接无线调试配对端口超时 ")
            return if (lang == ResolvedLanguage.ZH_HANT) "連線無線偵錯配對連接埠逾時 $rest" else "Timed out connecting to Wireless Debugging pairing port $rest"
        }
        if (raw.startsWith("无线调试配对失败: ")) {
            val rest = raw.removePrefix("无线调试配对失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "無線偵錯配對失敗: $rest" else "Wireless Debugging pairing failed: $rest"
        }
        if (raw.startsWith("无法连接无线调试端口 ")) {
            val rest = raw.removePrefix("无法连接无线调试端口 ")
            return if (lang == ResolvedLanguage.ZH_HANT) "無法連線無線偵錯連接埠 $rest" else "Failed to connect to Wireless Debugging port $rest"
        }
        if (raw.startsWith("连接无线调试端口超时 ")) {
            val rest = raw.removePrefix("连接无线调试端口超时 ")
            return if (lang == ResolvedLanguage.ZH_HANT) "連線無線偵錯連接埠逾時 $rest" else "Timed out connecting to Wireless Debugging port $rest"
        }
        if (raw.startsWith("无线调试鉴权失败（若尚未配对，请先进行配对码配对）: ")) {
            val rest = raw.removePrefix("无线调试鉴权失败（若尚未配对，请先进行配对码配对）: ")
            return if (lang == ResolvedLanguage.ZH_HANT) {
                "無線偵錯驗證失敗（若尚未配對，請先使用配對碼配對）: $rest"
            } else {
                "Wireless Debugging auth failed (pair with code first if unpaired): $rest"
            }
        }
        if (raw.startsWith("执行 ADB Shell 命令失败: ")) {
            val rest = raw.removePrefix("执行 ADB Shell 命令失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "執行 ADB Shell 命令失敗: $rest" else "ADB Shell command failed: $rest"
        }
        if (raw.startsWith("构建 ADB TLS 证书失败: ")) {
            val rest = raw.removePrefix("构建 ADB TLS 证书失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "建置 ADB TLS 憑證失敗: $rest" else "Failed to build ADB TLS certificate: $rest"
        }
        if (raw.startsWith("初始化 ADB TLS 配置失败: ")) {
            val rest = raw.removePrefix("初始化 ADB TLS 配置失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "初始化 ADB TLS 設定失敗: $rest" else "Failed to initialize ADB TLS config: $rest"
        }
        if (raw.startsWith("RSA-2048 密钥生成失败: ")) {
            val rest = raw.removePrefix("RSA-2048 密钥生成失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "RSA-2048 金鑰產生失敗: $rest" else "RSA-2048 key generation failed: $rest"
        }
        if (raw.startsWith("导出 PKCS#8 密钥失败: ")) {
            val rest = raw.removePrefix("导出 PKCS#8 密钥失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "匯出 PKCS#8 金鑰失敗: $rest" else "Failed to export PKCS#8 key: $rest"
        }
        if (raw.startsWith("发现同局域网设备 ") && raw.endsWith("，正在建立局域网高速直连...")) {
            val inner = raw.removePrefix("发现同局域网设备 ").removeSuffix("，正在建立局域网高速直连...")
            return if (lang == ResolvedLanguage.ZH_HANT) "發現同區域網路裝置 $inner，正在建立區域網路高速直連..." else "Found LAN device $inner, establishing high-speed LAN connection..."
        }
        if (raw.startsWith("正在连接寻址服务验证设备码 ") && raw.endsWith("...")) {
            val code = raw.removePrefix("正在连接寻址服务验证设备码 ").removeSuffix("...")
            return if (lang == ResolvedLanguage.ZH_HANT) "正在連線尋址服務驗證裝置碼 $code..." else "Verifying device code $code with signaling server..."
        }
        if (raw.startsWith("正在通过已信任设备密钥获取 ") && raw.endsWith(" 最新在线地址...")) {
            val code = raw.removePrefix("正在通过已信任设备密钥获取 ").removeSuffix(" 最新在线地址...")
            return if (lang == ResolvedLanguage.ZH_HANT) "正在透過已信任裝置金鑰取得 $code 最新線上位址..." else "Fetching latest online address for $code via trusted key..."
        }
        if (raw.startsWith("正在查询已信任设备 ") && raw.endsWith(" 的最新在线地址...")) {
            val name = raw.removePrefix("正在查询已信任设备 ").removeSuffix(" 的最新在线地址...")
            return if (lang == ResolvedLanguage.ZH_HANT) "正在查詢已信任裝置 $name 的最新線上位址..." else "Querying latest online address for trusted device $name..."
        }
        if (raw.startsWith("检测到同网段内网地址 ") && raw.endsWith("，正在并发竞速内网直连与跨网穿透...")) {
            val addr = raw.removePrefix("检测到同网段内网地址 ").removeSuffix("，正在并发竞速内网直连与跨网穿透...")
            return if (lang == ResolvedLanguage.ZH_HANT) "偵測到同網段內網位址 $addr，正在並行競速內網直連與跨網穿透..." else "Detected same-subnet address $addr, racing LAN direct & WAN traversal..."
        }
        if (raw.startsWith("正在并发发起 IPv6 / UDP 打洞（") && raw.endsWith(" 个候选地址）与中继保底握手...")) {
            val cnt = raw.removePrefix("正在并发发起 IPv6 / UDP 打洞（").removeSuffix(" 个候选地址）与中继保底握手...")
            return if (lang == ResolvedLanguage.ZH_HANT) "正在並行發起 IPv6 / UDP 打洞（$cnt 個候選位址）與中繼備援交握..." else "Racing IPv6 / UDP hole-punching ($cnt candidates) with relay fallback..."
        }
        if (raw.startsWith("正在并发发起 P2P 打洞（") && raw.endsWith(" 个候选地址）与加密中继握手...")) {
            val cnt = raw.removePrefix("正在并发发起 P2P 打洞（").removeSuffix(" 个候选地址）与加密中继握手...")
            return if (lang == ResolvedLanguage.ZH_HANT) "正在並行發起 P2P 打洞（$cnt 個候選位址）與加密中繼交握..." else "Racing P2P hole-punching ($cnt candidates) with encrypted relay..."
        }
        if (raw.startsWith("正在向 ") && raw.endsWith(" 个候选直连地址发起 UDP / IPv6 穿透...")) {
            val cnt = raw.removePrefix("正在向 ").removeSuffix(" 个候选直连地址发起 UDP / IPv6 穿透...")
            return if (lang == ResolvedLanguage.ZH_HANT) "正在向 $cnt 個候選直連位址發起 UDP / IPv6 穿透..." else "Starting UDP / IPv6 traversal across $cnt direct candidates..."
        }
        if (raw.startsWith("网络隧道已打通（") && raw.endsWith("），正在校验访问密码与设备身份...")) {
            val mode = translateFragments(raw.removePrefix("网络隧道已打通（").removeSuffix("），正在校验访问密码与设备身份..."), lang)
            return if (lang == ResolvedLanguage.ZH_HANT) "網路通道已打通（$mode），正在驗證存取密碼與裝置身分..." else "Tunnel established ($mode), verifying password & device identity..."
        }
        if (raw.startsWith("connected to host: ")) {
            val rest = translateFragments(raw.removePrefix("connected to host: "), lang)
            return if (lang == ResolvedLanguage.ZH_HANT) "已連線至主機: $rest" else "Connected to host: $rest"
        }
        if (raw.startsWith("查询寻址服务失败: ")) {
            val detail = raw.removePrefix("查询寻址服务失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "查詢尋址服務失敗: $detail" else "Failed to query signaling server: $detail"
        }
        if (raw.startsWith("寻址服务返回 HTTP ")) {
            val code = raw.removePrefix("寻址服务返回 HTTP ")
            return if (lang == ResolvedLanguage.ZH_HANT) "尋址服務回傳 HTTP $code" else "Signaling server returned HTTP $code"
        }
        if (raw.startsWith("解析寻址响应失败: ")) {
            val detail = raw.removePrefix("解析寻址响应失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "解析尋址回應失敗: $detail" else "Failed to parse signaling response: $detail"
        }
        if (raw.startsWith("批量查询寻址服务失败: ")) {
            val detail = raw.removePrefix("批量查询寻址服务失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "批次查詢尋址服務失敗: $detail" else "Failed to batch-query signaling server: $detail"
        }
        if (raw.startsWith("解析批量寻址响应失败: ")) {
            val detail = raw.removePrefix("解析批量寻址响应失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "解析批次尋址回應失敗: $detail" else "Failed to parse batch signaling response: $detail"
        }
        if (raw.startsWith("请求更新接口失败: ")) {
            val detail = raw.removePrefix("请求更新接口失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "請求更新介面失敗: $detail" else "Update API request failed: $detail"
        }
        if (raw.startsWith("更新接口返回 HTTP ")) {
            val code = raw.removePrefix("更新接口返回 HTTP ")
            return if (lang == ResolvedLanguage.ZH_HANT) "更新介面回傳 HTTP $code" else "Update server returned HTTP $code"
        }
        if (raw.startsWith("解析版本信息失败: ")) {
            val detail = raw.removePrefix("解析版本信息失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "解析版本資訊失敗: $detail" else "Failed to parse version info: $detail"
        }
        if (raw.startsWith("请求更新列表失败: ")) {
            val detail = raw.removePrefix("请求更新列表失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "請求更新清單失敗: $detail" else "Failed to fetch release list: $detail"
        }
        if (raw.startsWith("解析版本列表失败: ")) {
            val detail = raw.removePrefix("解析版本列表失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "解析版本清單失敗: $detail" else "Failed to parse release list: $detail"
        }
        if (raw.startsWith("HTTP 客户端初始化失败: ")) {
            val detail = raw.removePrefix("HTTP 客户端初始化失败: ")
            return if (lang == ResolvedLanguage.ZH_HANT) "HTTP 用戶端初始化失敗: $detail" else "Failed to initialize HTTP client: $detail"
        }

        return translateFragments(raw, lang)
    }

    private fun translateFragments(text: String, lang: ResolvedLanguage): String {
        return when (lang) {
            ResolvedLanguage.ZH_HANS -> text
            ResolvedLanguage.ZH_HANT -> text
                .replace("设备代码不存在或访问密码错误", "裝置代碼不存在或存取密碼錯誤")
                .replace("尝试次数过多，请稍后再试", "嘗試次數過多，請稍後再試")
                .replace("无中继地址，候选直连IP=", "無中繼位址，候選直連 IP=")
                .replace("目标中继=", "目標中繼=")
                .replace("，候选直连IP=", "，候選直連 IP=")
                .replace("局域网直连", "區域網路直連")
                .replace("P2P 直连", "P2P 直連")
                .replace("中继保底", "中繼備援")
                .replace("加密中继", "加密中繼")
            else -> text
                .replace("设备代码不存在或访问密码错误", "Invalid device code or access password")
                .replace("尝试次数过多，请稍后再试", "Too many attempts, please try again later")
                .replace("（无中继地址，候选直连IP=", " (no relay, direct IP candidates=")
                .replace("（目标中继=", " (relay=")
                .replace("，候选直连IP=", ", direct IP candidates=")
                .replace("）", ")")
                .replace("局域网直连", "LAN Direct")
                .replace("P2P 直连", "P2P Direct")
                .replace("中继保底", "Relay")
                .replace("加密中继", "Encrypted Relay")
        }
    }

    private data class CorePair(val zhHant: String, val en: String)

    private val coreExactMap: Map<String, CorePair> = mapOf(
        "未启动" to CorePair("未啟動", "Not started"),
        "已停止" to CorePair("已停止", "Stopped"),
        "正在连接跨网打洞/中继网络..." to CorePair("正在連線跨網打洞/中繼網路...", "Connecting to WAN traversal/relay network..."),
        "跨网就绪（寻址服务 + 中继在线）" to CorePair("跨網就緒（尋址服務 + 中繼線上）", "WAN Ready (Signaling + Relay Online)"),
        "寻址服务已注册（直连 IPv6/UDP 就绪）" to CorePair("尋址服務已註冊（直連 IPv6/UDP 就緒）", "Signaling Registered (Direct IPv6/UDP Ready)"),
        "跨网中继已就绪（未配寻址服，可复制连接串跨网直连）" to CorePair("跨網中繼已就緒（未設定尋址服，可複製連線串跨網直連）", "WAN Relay Ready (No signaling server)"),
        "局域网 / IPv6 直连就绪" to CorePair("區域網路 / IPv6 直連就緒", "LAN / IPv6 Direct Ready"),
        "局域网直连未响应，正在自动切换跨网穿透通道..." to CorePair("區域網路直連未回應，正在自動切換跨網穿透通道...", "LAN direct timed out, switching to WAN traversal..."),
        "正在解析跨网连接串并提取候选路由..." to CorePair("正在解析跨網連線串並擷取候選路由...", "Parsing direct link and extracting routes..."),
        "寻址服务未命中，正在使用本地缓存地址尝试重连..." to CorePair("尋址服務未命中，正在使用本機快取位址嘗試重連...", "Signaling missed, retrying with cached address..."),
        "未配置 9 位设备码寻址服务地址：请在「网络与日志」点击「使用公共服务域名」，或直接粘贴被控端复制的 openuu:// 跨网连接串" to CorePair(
            "尚未設定 9 位裝置碼尋址服務位址：請在「設定與日誌」填寫 Coord URL，或貼上被控端複製的 openuu:// 連線串",
            "Signaling server (Coord URL) not configured. Set it in Settings & Logs or paste an openuu:// link."
        ),
        "正在准备对端公钥直连与加密中继路由..." to CorePair("正在準備對端公鑰直連與加密中繼路由...", "Preparing direct & encrypted relay routes..."),
        "正在初始化本机打洞组件并探测本地 NAT 公网映射..." to CorePair("正在初始化本機打洞元件並探測本機 NAT 公網映射...", "Initializing NAT traversal and probing public endpoint..."),
        "连接超时：双方中继或直连 UDP 不可达" to CorePair("連線逾時：雙方中繼或直連 UDP 無法連線", "Connection timed out: relay or direct UDP unreachable"),
        "原连接串可能已变更，正在向寻址服务查询最新地址..." to CorePair("原連線串可能已變更，正在向尋址服務查詢最新位址...", "Direct link may be stale, querying signaling server..."),
        "已获取最新在线地址，正在初始化第 2 次穿透重连..." to CorePair("已取得最新線上位址，正在初始化第 2 次穿透重連...", "Fetched latest address, starting 2nd traversal attempt..."),
        "检测到本机网络通道可能已失效，正在重建打洞组件并自动重试..." to CorePair("偵測到本機網路通道可能已失效，正在重建打洞元件並自動重試...", "Local network path may be stale, rebuilding traversal engine..."),
        "重试连接超时（22s）：请检查双方网络/代理或自建中继连通性" to CorePair("重試連線逾時（22s）：請檢查雙方網路/代理或自建中繼連通性", "Retry timed out (22s): check network, proxy, or relay"),
        "配对端口或 6 位配对码为空" to CorePair("配對連接埠或 6 位配對碼為空", "Pairing port or 6-digit pairing code is empty"),
        "6 位配对码不匹配，请确认数字后重试" to CorePair("6 位配對碼不符，請確認數字後重試", "6-digit pairing code mismatch. Please verify and try again."),
        "无线调试配对握手超时" to CorePair("無線偵錯配對交握逾時", "Wireless Debugging pairing handshake timed out"),
        "无线调试连接端口或命令为空" to CorePair("無線偵錯連線連接埠或命令為空", "Wireless Debugging port or command is empty"),
        "无线调试 TLS 握手超时" to CorePair("無線偵錯 TLS 交握逾時", "Wireless Debugging TLS handshake timed out"),
        "执行 ADB Shell 命令超时" to CorePair("執行 ADB Shell 命令逾時", "ADB Shell command timed out"),
        "正在通过加密中继节点寻呼远端主机..." to CorePair("正在透過加密中繼節點呼叫遠端主機...", "Reaching remote host via encrypted relay..."),
        "正在穿透双端路由器 NAT 防火墙，协商最优低延迟路径..." to CorePair("正在穿透雙端路由器 NAT 防火牆，協商最佳低延遲路徑...", "Traversing NAT firewalls and negotiating lowest-latency path..."),
        "直连打洞响应较慢，正在并行等待加密中继通道兜底握手（已用时 6s）..." to CorePair("直連打洞回應較慢，正在並行等待加密中繼通道備援交握（已耗時 6s）...", "Direct traversal is slow, waiting for encrypted relay fallback (6s)..."),
        "跨网链路延迟较高，仍在持续重试握手中（已用时 11s）..." to CorePair("跨網鏈路延遲較高，仍在持續重試交握中（已耗時 11s）...", "High WAN latency, continuing handshake retries (11s)..."),
        "仍在等待远端主机响应（16s / 22s 超时保护，请确认被控端在线）..." to CorePair("仍在等待遠端主機回應（16s / 22s 逾時保護，請確認被控端在線）...", "Still waiting for remote host response (16s / 22s timeout; ensure host is online)..."),
        "直连握手超时，正在切换跨网穿透重试..." to CorePair("直連交握逾時，正在切換跨網穿透重試...", "Direct handshake timed out, switching to WAN traversal retry..."),
        "跨网握手超时：远端主机未响应身份认证" to CorePair("跨網交握逾時：遠端主機未回應身分驗證", "WAN handshake timed out: remote host did not respond to auth"),
        "连接超时：对方设备离线或中继/UDP 不可达" to CorePair("連線逾時：對方裝置離線或中繼/UDP 無法連線", "Connection timed out: remote device offline or relay/UDP unreachable"),
        "握手超时：远端主机未响应身份认证" to CorePair("交握逾時：遠端主機未回應身分驗證", "Handshake timed out: remote host did not respond to auth"),
        "未配置设备码寻址服务器地址 (coord_url)" to CorePair("未設定裝置碼尋址伺服器位址 (coord_url)", "Signaling server URL (coord_url) is not configured"),
        "未获取到有效的发布版本信息" to CorePair("未取得有效的發佈版本資訊", "No valid release info received"),
        "未获取到有效的测试版发布信息" to CorePair("未取得有效的測試版發佈資訊", "No valid beta release info received"),
        "已最小化" to CorePair("已最小化", "Minimized"),
        "全屏" to CorePair("全螢幕", "Fullscreen"),
        "其他桌面" to CorePair("其他桌面", "Other Space"),
        "虚拟屏" to CorePair("虛擬螢幕", "Virtual Display"),
        "外接屏" to CorePair("外接螢幕", "External Display")
    )

    private data class Entry(val zhHans: String, val zhHant: String, val en: String)

    private val strings: Map<String, Entry> = mapOf(
        // Language selector
        "lang.section_title" to Entry("界面语言", "介面語言", "Language"),
        "lang.follow_system" to Entry("跟随系统", "跟隨系統", "Follow System"),

        // Common buttons & labels
        "btn.cancel" to Entry("取消", "取消", "Cancel"),
        "btn.close" to Entry("关闭", "關閉", "Close"),
        "btn.save" to Entry("保存", "儲存", "Save"),
        "btn.copy" to Entry("复制", "複製", "Copy"),
        "btn.clear" to Entry("清空", "清除", "Clear"),
        "btn.paste" to Entry("粘贴", "貼上", "Paste"),
        "btn.add" to Entry("添加", "新增", "Add"),
        "btn.connect" to Entry("连接", "連線", "Connect"),
        "btn.connecting" to Entry("连接中...", "連線中...", "Connecting..."),
        "btn.disconnect" to Entry("断开", "中斷", "Disconnect"),
        "btn.later" to Entry("稍后", "稍後", "Later"),
        "btn.got_it" to Entry("知道了", "知道了", "Got It"),

        // Tabs & Role tabs
        "tab.connect" to Entry("连接", "連線", "Connect"),
        "tab.devices" to Entry("设备簿", "裝置簿", "Devices"),
        "tab.remote" to Entry("远控视窗", "遠控視窗", "Remote"),
        "tab.settings" to Entry("设置与日志", "設定與日誌", "Settings & Logs"),
        "role.controller" to Entry("控制端", "控制端", "Controller"),
        "role.host" to Entry("被控端", "被控端", "Host"),

        // Models / Enums
        "mode.snug_touch" to Entry("单指滚动", "單指捲動", "Touch Scroll"),
        "mode.snug_touch_short" to Entry("滚动", "捲動", "Scroll"),
        "mode.direct_touch" to Entry("直接触控", "直接觸控", "Direct"),
        "mode.trackpad" to Entry("触控板", "觸控板", "Trackpad"),
        "fit.short" to Entry("适应", "符合", "Fit"),
        "fill.short" to Entry("铺满", "填滿", "Fill"),
        "quality.auto" to Entry("自动", "自動", "Auto"),
        "quality.auto.detail" to Entry("智能降画质提速（随网络延迟自动调节）", "智慧降畫質提速（隨網路延遲自動調節）", "Smart adaptive quality (adjusts to latency)"),
        "quality.high" to Entry("原画", "原畫", "Original"),
        "quality.high.detail" to Entry("高清锐利（最高 2560P · 60帧）", "高清銳利（最高 2560P · 60fps）", "Crisp HD (up to 2560p · 60fps)"),
        "quality.locked" to Entry("锁原画", "鎖原畫", "Locked"),
        "quality.locked.detail" to Entry("固定原画分辨率，带宽不足时降低帧率", "固定原畫解析度，頻寬不足時降低幀率", "Keep the original resolution and reduce frame rate when bandwidth drops."),
        "quality.balanced" to Entry("均衡", "均衡", "Balanced"),
        "quality.balanced.detail" to Entry("清晰均衡（1080P · 45帧）", "清晰均衡（1080P · 45fps）", "Balanced clarity (1080p · 45fps)"),
        "quality.smooth" to Entry("流畅", "流暢", "Smooth"),
        "quality.smooth.detail" to Entry("降画质省流（720P · 30帧）", "降畫質省流（720P · 30fps）", "Data saver (720p · 30fps)"),
        "quality.low" to Entry("极速", "極速", "Fast"),
        "quality.low.detail" to Entry("弱网超低码率（540P · 24帧）", "弱網超低碼率（540P · 24fps）", "Ultra-low bitrate (540p · 24fps)"),
        "device.full_desktop" to Entry("整屏桌面", "全螢幕桌面", "Full Desktop"),
        "device.mac_full_desktop" to Entry("Mac 整屏桌面", "Mac 全螢幕桌面", "Full Desktop"),
        "device.window_num" to Entry("窗口 #%s", "視窗 #%s", "Window #%s"),
        "device.ticket_with_code" to Entry("%s (连接串)", "%s (連線串)", "%s (Direct Link)"),
        "device.ticket_only" to Entry("openuu:// 跨网连接串", "openuu:// 跨網連線串", "openuu:// Direct Link"),
        "device.default_mac" to Entry("远程 Mac", "遠端 Mac", "Remote Mac"),
        "online.lan" to Entry("局域网在线", "區域網路線上", "LAN Online"),
        "online.wan" to Entry("跨网在线", "跨網線上", "Remote Online"),
        "online.offline" to Entry("离线", "離線", "Offline"),
        "online.short" to Entry("在线", "線上", "Online"),

        // MainScreen (Home, Manual Connect, Device Rows, Dialogs, Settings)
        "a11y.close_notif" to Entry("关闭通知", "關閉通知", "Close notification"),
        "a11y.settings_logs" to Entry("设置与日志", "設定與日誌", "Settings & Logs"),
        "a11y.probe_online" to Entry("探测在线状态", "探測線上狀態", "Check online status"),
        "a11y.clear" to Entry("清除", "清除", "Clear"),
        "a11y.show_pw" to Entry("显示密码", "顯示密碼", "Show password"),
        "a11y.hide_pw" to Entry("隐藏密码", "隱藏密碼", "Hide password"),
        "a11y.dismiss" to Entry("忽略", "忽略", "Dismiss"),
        "a11y.more_actions" to Entry("更多操作", "更多操作", "More actions"),
        "a11y.refresh" to Entry("刷新", "重新整理", "Refresh"),
        "home.back_exit_toast" to Entry("再按一次返回退到后台", "再按一次返回退到背景", "Press Back again to move to background"),
        "home.new_version_pill" to Entry("⬆ 新版本 %s · 点击更新", "⬆ 新版本 %s · 點擊更新", "⬆ New %s · Tap to update"),
        "home.local_code_label" to Entry("本机设备码", "本機裝置碼", "Local Device Code"),
        "home.local_code_copied" to Entry("已复制 %s", "已複製 %s", "Copied %s"),
        "home.local_code_chip" to Entry("本机 %s", "本機 %s", "ID %s"),
        "home.available_hosts" to Entry("可用主机", "可用主機", "Available Hosts"),
        "home.scanning_hint" to Entry("正在扫描局域网设备，或点击右上角添加常用主机", "正在掃描區域網路裝置，或點擊右上角新增常用主機", "Scanning LAN devices, or tap Add in the top right"),
        "home.manual_connect" to Entry("手动连接", "手動連線", "Manual Connect"),
        "home.target_placeholder" to Entry("9 位设备码 / IP:Port / openuu://", "9 位裝置碼 / IP:Port / openuu://", "9-digit code / IP:Port / openuu://"),
        "home.pin_placeholder" to Entry("配对码（已信任可留空）", "配對碼（已信任可留空）", "Access PIN (optional if trusted)"),
        "home.controlling" to Entry("正在远控 %s", "正在遠控 %s", "Controlling %s"),
        "home.enter_screen" to Entry("进入画面", "進入畫面", "Open"),
        "home.connecting_title" to Entry("正在建立连接", "正在建立連線", "Connecting"),
        "home.waited_sec" to Entry("已等待 %ds", "已等待 %ds", "Elapsed %ds"),
        "home.lan_prefix" to Entry("局域网 · ", "區域網路 · ", "LAN · "),
        "home.trusted_tag" to Entry("已信任 · 免密", "已信任 · 免密", "Trusted · Auto"),
        "home.trusted_subtitle" to Entry("%s · 已信任 · 免密", "%s · 已信任 · 免密", "%s · Trusted"),
        "menu.pin_host" to Entry("置顶主机", "置頂主機", "Pin Host"),
        "menu.unpin_host" to Entry("取消置顶", "取消置頂", "Unpin Host"),
        "menu.edit_host" to Entry("编辑主机", "編輯主機", "Edit Host"),
        "menu.save_to_list" to Entry("保存到主机列表", "儲存至主機清單", "Save to Hosts"),
        "menu.revoke_trust" to Entry("撤销免密信任", "撤銷免密信任", "Revoke Trust"),
        "menu.delete_host" to Entry("删除主机", "刪除主機", "Delete Host"),

        // PIN & Host Editor Dialogs
        "pin.connect_to" to Entry("连接至 %s", "連線至 %s", "Connect to %s"),
        "pin.prompt_desc" to Entry("首次连接需要输入远端显示的配对码，连接成功后将自动信任免密。", "首次連線需要輸入遠端顯示的配對碼，連線成功後將自動信任免密。", "Enter the access PIN shown on the host. Once connected, it will be trusted automatically."),
        "pin.reauth_desc" to Entry("该主机需要重新验证访问密码（PIN）以恢复免密信任，请输入被控端显示的访问密码。", "該主機需要重新驗證存取密碼（PIN）以恢復免密信任，請輸入被控端顯示的存取密碼。", "This host requires re-entering its access PIN to restore passwordless trust. Enter the PIN shown on the host."),
        "pin.field_placeholder" to Entry("输入配对码 / 访问密码", "輸入配對碼 / 存取密碼", "Enter access PIN / password"),
        "editor.add_title" to Entry("添加主机", "新增主機", "Add Host"),
        "editor.edit_title" to Entry("编辑主机", "編輯主機", "Edit Host"),
        "editor.alias_label" to Entry("名称 / 备注", "名稱 / 備註", "Name / Alias"),
        "editor.target_label" to Entry("9 位设备码 / IP / openuu://", "9 位裝置碼 / IP / openuu://", "9-digit code / IP / openuu://"),
        "editor.port_label" to Entry("端口", "連接埠", "Port"),
        "editor.pin_label" to Entry("配对码（可选）", "配對碼（選填）", "Access PIN (optional)"),
        "editor.pin_toggle" to Entry("置顶显示", "置頂顯示", "Pin to top"),

        // Settings & Logs Sheet
        "settings.title" to Entry("网络配置与运行日志", "網路設定與執行日誌", "Settings & Logs"),
        "settings.device_code" to Entry("本机设备码", "本機裝置碼", "Local Device Code"),
        "settings.device_code_clip" to Entry("设备码", "裝置碼", "Device Code"),
        "settings.coord_status" to Entry("协调状态: %s", "協調狀態: %s", "Signaling: %s"),
        "settings.section_update" to Entry("版本与自动更新", "版本與自動更新", "Version & Updates"),
        "settings.checking" to Entry("检查中...", "檢查中...", "Checking..."),
        "settings.check_now" to Entry("检查更新", "檢查更新", "Check Updates"),
        "settings.update_policy" to Entry("自动检查策略", "自動檢查策略", "Auto-check"),
        "settings.view_upgrade" to Entry("查看新版本更新内容并一键安装 ➔", "檢視新版本更新內容並一鍵安裝 ➔", "View release notes & install ➔"),
        "settings.view_notes" to Entry("查看当前版本说明 ➔", "檢視目前版本說明 ➔", "View current release notes ➔"),
        "settings.default_quality" to Entry("默认远控画质与流畅度", "預設遠控畫質與流暢度", "Default Quality & Smoothness"),
        "tail.enable" to Entry("使用系统 Tailscale", "使用系統 Tailscale", "Use system Tailscale"),
        "tail.only" to Entry("新建远控连接仅用 Tailscale", "新建遠端連線僅用 Tailscale", "Tailscale only for new connections"),
        "tail.hint" to Entry("请先在 Tailscale 应用中登录并连接。开启 MagicDNS 后，可用 9 位设备码和访问密码匹配同一网络的设备，也可输入 Tailscale IP。", "請先在 Tailscale App 登入並連線。開啟 MagicDNS 後，可用 9 位裝置碼與存取密碼配對同一網路的裝置，也可輸入 Tailscale IP。", "Connect in the Tailscale app first. With MagicDNS, use your 9-digit code and password to find a device on the same tailnet. You can also enter its Tailscale IP."),
        "tail.auto" to Entry("同时尝试常规线路，连接后显示实际使用的线路。", "同時嘗試一般線路，連線後顯示實際使用的線路。", "OpenUU also tries its usual routes and shows which one connected."),
        "tail.strict" to Entry("必要时通过 OpenUU 寻址服务核对身份。远控和音视频仅走 Tailscale，失败时不切换线路。", "必要時透過 OpenUU 尋址服務核對身分。遠端控制與影音僅走 Tailscale，失敗時不切換線路。", "OpenUU may look up device identity. Control, audio and video stay on Tailscale with no fallback."),
        "tail.vpn" to Entry("未检测到 Tailscale 网络。请先在 Tailscale 应用中连接，并允许 OpenUU 使用该网络。", "未偵測到 Tailscale 網路。請先在 Tailscale App 連線並允許 OpenUU 使用該網路。", "Connect the Tailscale app and allow OpenUU to use its VPN."),
        "tail.dns" to Entry("无法解析 Tailscale 设备。请检查 MagicDNS 和网络连接。", "無法解析 Tailscale 裝置。請檢查 MagicDNS 與網路連線。", "Check MagicDNS and the connection in the Tailscale app."),
        "tail.peer" to Entry("未匹配到唯一设备。请确认两端在同一 Tailscale 网络，或直接输入对方的 Tailscale IP。", "找不到唯一裝置。請確認兩端在同一 Tailscale 網路，或直接輸入對方的 Tailscale IP。", "No unique match. Check that both devices are on the same tailnet or enter the remote Tailscale IP."),
        "tail.mismatch" to Entry("Tailscale 设备身份不符，已停止连接。", "Tailscale 裝置身分不符，已停止連線。", "Tailscale identity mismatch. Connection stopped."),
        "tail.lookup" to Entry("设备码查询失败，请检查寻址服务或输入 Tailscale IP。", "裝置碼查詢失敗，請檢查尋址服務或輸入 Tailscale IP。", "Device lookup failed. Check the coordinator or enter the Tailscale IP."),
        "tail.checking" to Entry("正在匹配 Tailscale 设备…", "正在比對 Tailscale 裝置…", "Matching Tailscale device…"),
        "settings.section_wan" to Entry("跨网协调与中继 (WAN)", "跨網協調與中繼 (WAN)", "WAN Signaling & Relay"),
        "settings.relay_token" to Entry("Relay Auth Token（可选）", "Relay Auth Token（選填）", "Relay Auth Token (optional)"),
        "settings.insecure_tls" to Entry("允许自签名 HTTPS 证书", "允許自簽 HTTPS 憑證", "Allow Self-Signed HTTPS"),
        "settings.insecure_tls_sub" to Entry("仅用于内网自建节点测试", "僅用於內網自建節點測試", "For private self-hosted testing only"),
        "settings.saved_wan" to Entry("已保存 WAN 配置", "已儲存 WAN 設定", "WAN Config Saved"),
        "settings.save_wan" to Entry("保存 WAN 配置", "儲存 WAN 設定", "Save WAN Config"),
        "settings.live_logs" to Entry("实时日志 (%d)", "即時日誌 (%d)", "Live Logs (%d)"),
        "settings.logs_clip" to Entry("运行日志", "執行日誌", "Runtime Logs"),
        "settings.no_logs" to Entry("暂无日志输出", "尚無日誌輸出", "No logs yet"),

        // Updater & Update Dialog
        "settings.update_channel" to Entry("更新通道", "更新通道", "Update Channel"),
        "upd.channel.stable" to Entry("稳定版（推荐）", "穩定版（推薦）", "Stable (Recommended)"),
        "upd.channel.beta" to Entry("测试版（Beta，含实验性功能）", "測試版（Beta，含實驗性功能）", "Beta (Experimental)"),
        "upd.sheet.beta_badge" to Entry("测试版 Beta", "測試版 Beta", "Beta"),
        "upd.policy.launch_daily" to Entry("打开时与每天检查", "開啟時與每天檢查", "On Launch & Daily"),
        "upd.policy.daily" to Entry("每天检查一次", "每天檢查一次", "Once Daily"),
        "upd.policy.manual" to Entry("仅手动检查", "僅手動檢查", "Manual Only"),
        "upd.status.current" to Entry("当前 %s", "目前 %s", "Current %s"),
        "upd.status.last_checked" to Entry("上次检查 %s", "上次檢查 %s", "Checked %s"),
        "upd.status.checking" to Entry("正在检查...", "正在檢查...", "Checking..."),
        "upd.status.found" to Entry("发现新版本 %s", "發現新版本 %s", "Update %s available"),
        "upd.status.latest" to Entry("已是最新 (%s)", "已是最新 (%s)", "Up to date (%s)"),
        "upd.status.failed" to Entry("检查失败：%s", "檢查失敗：%s", "Check failed: %s"),
        "upd.err.unreachable" to Entry("无法连接更新服务", "無法連線更新服務", "Cannot reach update server"),
        "upd.err.network" to Entry("网络请求异常", "網路請求異常", "Network request error"),
        "upd.err.dl_http" to Entry("下载返回 HTTP %d", "下載回傳 HTTP %d", "Download returned HTTP %d"),
        "upd.err.sha" to Entry("安装包 SHA-256 校验不一致", "安裝套件 SHA-256 驗證不一致", "APK SHA-256 checksum mismatch"),
        "upd.err.dl_failed" to Entry("下载失败", "下載失敗", "Download failed"),
        "upd.err.dl_banner" to Entry("下载异常：%s（可点击「浏览器下载」手动安装）", "下載異常：%s（可點擊「瀏覽器下載」手動安裝）", "Download failed: %s (use \"Browser Download\" to install manually)"),
        "upd.err.installer" to Entry("调起安装器失败：%s", "啟動安裝程式失敗：%s", "Failed to launch installer: %s"),
        "upd.ready_installing" to Entry("安装包已就绪，正在调起系统安装...", "安裝套件已就緒，正在啟動系統安裝...", "APK ready, launching system installer..."),
        "upd.need_unknown_perm" to Entry("安装包已下载完成！请先开启「允许安装未知应用」权限，返回后点击「立即安装」即可。", "安裝套件已下載完成！請先開啟「允許安裝未知應用程式」權限，返回後點擊「立即安裝」即可。", "APK downloaded! Enable \"Install unknown apps\" permission, then return and tap \"Install Now\"."),
        "upd.log.skipped" to Entry("[更新] 已忽略版本 v%s", "[更新] 已忽略版本 v%s", "[Update] Skipped v%s"),
        "upd.log.found" to Entry("[更新] 发现新版本 %s", "[更新] 發現新版本 %s", "[Update] Found new version %s"),
        "upd.log.failed" to Entry("[更新] 检查更新失败: %s", "[更新] 檢查更新失敗: %s", "[Update] Check failed: %s"),
        "upd.log.apk_failed" to Entry("[更新] APK 下载失败: %s", "[更新] APK 下載失敗: %s", "[Update] APK download failed: %s"),
        "upd.dlg.found" to Entry("发现新版本 %s", "發現新版本 %s", "Update %s Available"),
        "upd.dlg.latest" to Entry("当前已是最新版本", "目前已是最新版本", "You're Up to Date"),
        "upd.dlg.notes_title" to Entry("更新内容说明", "更新內容說明", "Release Notes"),
        "upd.dlg.no_notes" to Entry("暂无详细更新说明，可前往 GitHub Releases 查看完整变更记录。", "尚無詳細更新說明，可前往 GitHub Releases 檢視完整變更記錄。", "No release notes provided. Visit GitHub Releases for full details."),
        "upd.dlg.no_notes_short" to Entry("暂无更新说明", "尚無更新說明", "No release notes"),
        "upd.dlg.dl_progress" to Entry("正在下载：%.1f / %.1f MB (%d%%)", "正在下載：%.1f / %.1f MB (%d%%)", "Downloading: %.1f / %.1f MB (%d%%)"),
        "upd.dlg.dl_progress_unknown" to Entry("正在下载：%.1f MB...", "正在下載：%.1f MB...", "Downloading: %.1f MB..."),
        "upd.dlg.skip" to Entry("忽略此版本", "忽略此版本", "Skip Version"),
        "upd.dlg.browser" to Entry("浏览器下载", "瀏覽器下載", "Browser Download"),
        "upd.dlg.downloading" to Entry("下载中...", "下載中...", "Downloading..."),
        "upd.mirror.testing" to Entry("正在测速下载线路…", "正在測速下載線路…", "Testing download mirrors…"),
        "upd.mirror.selected" to Entry("最快线路：%s", "最快線路：%s", "Fastest mirror: %s"),
        "upd.mirror.untested" to Entry("测速未完成，正在尝试 %s", "測速未完成，正在嘗試 %s", "Speed test inconclusive — trying %s"),
        "upd.mirror.fallback" to Entry("已切换到备用线路：%s", "已切換到備用線路：%s", "Switched to backup mirror: %s"),
        "upd.mirror.ms" to Entry("%d ms", "%d ms", "%d ms"),
        "upd.mirror.outpaced" to Entry("较慢", "較慢", "Slower"),
        "upd.mirror.unreachable" to Entry("不可用", "無法連線", "Unreachable"),
        "upd.mirror.fastest" to Entry("最快", "最快", "Fastest"),
        "upd.dlg.install_now" to Entry("立即安装", "立即安裝", "Install Now"),
        "upd.dlg.download_install" to Entry("一键下载并安装", "一鍵下載並安裝", "Download & Install"),
        "upd.dlg.recheck" to Entry("重新检查", "重新檢查", "Recheck"),

        // LocalHostCard & Android Host Mode
        "host.title" to Entry("允许远控本机", "允許遠控本機", "Allow Remote Control"),
        "host.controlling_by" to Entry("受控中 · %s", "受控中 · %s", "Controlled · %s"),
        "host.waiting_mode" to Entry("等待连接 · %s", "等待連線 · %s", "Waiting · %s"),
        "host.device_code" to Entry("设备码", "裝置碼", "Device Code"),
        "host.copied_code" to Entry("已复制设备码", "已複製裝置碼", "Device code copied"),
        "host.a11y_copy_code" to Entry("复制设备码", "複製裝置碼", "Copy device code"),
        "host.access_pin" to Entry("访问码", "存取碼", "Access PIN"),
        "host.a11y_toggle_pin" to Entry("显隐密码", "顯示/隱藏密碼", "Toggle password visibility"),
        "host.refreshed_pin" to Entry("已刷新访问码", "已重新整理存取碼", "Access PIN refreshed"),
        "host.a11y_refresh_pin" to Entry("刷新密码", "重新整理密碼", "Refresh PIN"),
        "host.stop" to Entry("停止被控", "停止被控", "Stop Host"),
        "host.activate_and_start" to Entry("激活并开启", "啟用並開啟", "Activate & Start"),
        "host.start" to Entry("开启被控", "開啟被控", "Start Host"),
        "host.enhanced_active_pill" to Entry("%s · 多应用多窗口", "%s · 多應用多視窗", "%s · Multi-Window"),
        "host.activate_enhanced_btn" to Entry("一键激活多窗口引擎", "一鍵啟用多視窗引擎", "Activate Multi-Window Engine"),
        "host.a11y_ready" to Entry("无障碍触控已就绪", "無障礙觸控已就緒", "Accessibility Touch Ready"),
        "host.a11y_enable" to Entry("开启无障碍触控", "開啟無障礙觸控", "Enable Accessibility Touch"),
        "host.invite_text" to Entry("【OpenUU 远程连接】\n设备代码：%s\n访问密码：%s", "【OpenUU 遠端連線】\n裝置代碼：%s\n存取密碼：%s", "[OpenUU Remote Access]\nDevice Code: %s\nAccess PIN: %s"),
        "host.invite_clip_label" to Entry("远程连接信息", "遠端連線資訊", "Remote Access Info"),
        "host.copied_invite" to Entry("已复制设备码与密码", "已複製裝置碼與密碼", "Code & PIN copied"),
        "host.copy_info" to Entry("复制信息", "複製資訊", "Copy Info"),
        "host.ticket_clip_label" to Entry("跨网连接串", "跨網連線串", "Direct Link"),
        "host.copied_ticket" to Entry("已复制 openuu:// 连接串", "已複製 openuu:// 連線串", "Copied openuu:// link"),
        "host.copy_ticket" to Entry("连接串", "連線串", "Direct Link"),
        "host.quality_title" to Entry("被控传输画质", "被控傳輸畫質", "Host Stream Quality"),
        "host.scale_title" to Entry("虚拟窗口显示比例", "虛擬視窗顯示比例", "Virtual Window Scale"),
        "host.client_controlling" to Entry("%s 正在远控本机", "%s 正在遠控本機", "%s is controlling this device"),
        "host.stream_standby" to Entry("待命", "待命", "Standby"),
        "host.stream_multi" to Entry("并发 %d 窗口推流中", "並發 %d 視窗推流中", "Streaming %d windows"),
        "host.stream_active" to Entry("推流中", "推流中", "Streaming"),
        "host.audio_syncing" to Entry("声音同步中", "聲音同步中", "Audio syncing"),
        "host.kick_client" to Entry("断开对方", "中斷對方", "Disconnect"),
        "host.status_footer" to Entry("%s · 端口 %d · %s", "%s · 連接埠 %d · %s", "%s · Port %d · %s"),
        "host.desc_enhanced" to Entry("内置多窗口引擎：支持多应用独立虚拟屏幕并发显示、微信主号与分身独立直开、免录屏弹窗", "內建多視窗引擎：支援多應用獨立虛擬螢幕並發顯示、主號與分身獨立直開、免錄屏彈窗", "Built-in multi-window engine: stream independent app windows concurrently, open dual/cloned apps directly, no screen-cast prompt."),
        "host.desc_basic" to Entry("零配置基础整屏：自动锁定整屏共享，适合快速查看与操作整台手机屏幕", "零設定基礎全螢幕：自動鎖定全螢幕共享，適合快速檢視與操作整台手機螢幕", "Zero-setup full screen: mirrors the entire phone screen for quick viewing and control."),
        "host.mode_basic_full" to Entry("基础整屏模式", "基礎全螢幕模式", "Basic Full Screen"),
        "host.mode_enhanced_full" to Entry("多窗口增强模式", "多視窗增強模式", "Enhanced Multi-Window"),
        "host.mode_basic" to Entry("基础整屏", "基礎全螢幕", "Full Screen"),
        "host.mode_enhanced" to Entry("多窗口增强", "多視窗增強", "Multi-Window"),
        "host.scale_compact" to Entry("紧凑", "緊湊", "Compact"),
        "host.scale_standard" to Entry("标准", "標準", "Standard"),
        "host.scale_comfortable" to Entry("偏大", "偏大", "Large"),

        // Enhanced Activation Dialog
        "act.title" to Entry("激活多窗口增强模式", "啟用多視窗增強模式", "Activate Multi-Window Engine"),
        "act.desc" to Entry("无需安装第三方工具、无需连接电脑。激活一次即可在重启手机前持续使用：支持同时把多个应用投射为独立窗口、直接分别打开微信主号与分身（不再弹出选择框），且无需录屏与无障碍弹窗。", "無需安裝第三方工具、無需連接電腦。啟用一次即可在重啟手機前持續使用：支援同時將多個應用投射為獨立視窗、直接分別開啟主號與分身，且無需錄屏與無障礙彈窗。", "No third-party tools or PC needed. Stays active until reboot: project multiple apps as independent windows, launch cloned apps directly, and bypass screen-cast prompts."),
        "act.pairing_port" to Entry("配对端口: %d", "配對連接埠: %d", "Pairing port: %d"),
        "act.connect_port" to Entry("调试端口: %d", "偵錯連接埠: %d", "Debug port: %d"),
        "act.method1_title" to Entry("方式一：本机无线调试激活（Android 11+ 免 Root）", "方式一：本機無線偵錯啟用（Android 11+ 免 Root）", "Method 1: Local Wireless Debugging (Android 11+, No Root)"),
        "act.method1_steps" to Entry(
            "1. 点击下方按钮进入「开发者选项 -> 无线调试」并开启\n2. 点击「使用配对码配对设备」（保持弹窗不关闭）\n3. 直接下拉顶部通知栏，在 OpenUU 通知中填入 6 位配对码即可完成激活\n提示：小米/红米请同时开启开发者选项中的「USB 调试（安全设置）」，OPPO/一加请开启底部「禁止权限监控」以允许远程点击",
            "1. 點擊下方按鈕進入「開發人員選項 -> 無線偵錯」並開啟\n2. 點擊「使用配對碼配對裝置」（保持彈窗不關閉）\n3. 直接下拉頂部通知列，在 OpenUU 通知中填入 6 位配對碼即可完成啟用\n提示：小米/紅米請同時開啟「USB 偵錯（安全設定）」，OPPO/一加請開啟底部「停用權限監控」以允許遠端點擊",
            "1. Tap below to open Developer Options -> Wireless Debugging and turn it on.\n2. Tap \"Pair device with pairing code\" (keep the dialog open).\n3. Pull down the notification shade and enter the 6-digit code in the OpenUU notification.\nTip: On Xiaomi/Redmi also enable \"USB debugging (Security settings)\"; on OPPO/OnePlus enable \"Disable permission monitoring\"."
        ),
        "act.open_wireless_btn" to Entry("前往无线调试设置", "前往無線偵錯設定", "Wireless Debugging Settings"),
        "act.reconnect_btn" to Entry("已配对重连", "已配對重連", "Reconnect"),
        "act.code_label" to Entry("6位配对码(分屏可填)", "6位配對碼(分割畫面可填)", "6-digit code"),
        "act.port_detected" to Entry("端口(%d)", "連接埠(%d)", "Port (%d)"),
        "act.port_auto" to Entry("端口(自动)", "連接埠(自動)", "Port (Auto)"),
        "act.pair_start_btn" to Entry("立即配对并启动引擎", "立即配對並啟動引擎", "Pair & Start Engine"),
        "act.method2_root_found" to Entry("检测到本机含 Root 环境", "偵測到本機含 Root 環境", "Root Environment Detected"),
        "act.method2_root_alt" to Entry("方式二：已获取 Root 权限设备", "方式二：已取得 Root 權限裝置", "Method 2: Rooted Devices"),
        "act.root_btn" to Entry("Root 一键激活", "Root 一鍵啟用", "Activate via Root"),
        "act.start_now_btn" to Entry("立即开启多窗口被控", "立即開啟多視窗被控", "Start Multi-Window Host"),

        // Host Anti-Fraud Confirm Dialog
        "host_confirm.title" to Entry("开启本机被控安全确认", "開啟本機被控安全確認", "Confirm Remote Control"),
        "host_confirm.desc_enhanced" to Entry("开启后，持有本机访问密码或已信任的设备将可通过多窗口增强模式远程打开并操作本机应用。请仅向您本人或受信任的设备提供设备码与访问密码。", "開啟後，持有本機存取密碼或已信任的裝置將可透過多視窗增強模式遠端開啟並操作本機應用。請僅向您本人或受信任的裝置提供裝置碼與存取密碼。", "Authorized devices with your access PIN or prior trust will be able to open and control apps on this phone via Multi-Window mode. Only share your code and PIN with people you trust."),
        "host_confirm.desc_basic" to Entry("开启后，持有本机访问密码或已信任的设备将可实时查看本机整屏画面（开启无障碍服务后可远程点击与输入）。请仅向您本人或受信任的设备提供设备码与访问密码。", "開啟後，持有本機存取密碼或已信任的裝置將可即時檢視本機全螢幕畫面（開啟無障礙服務後可遠端點擊與輸入）。請僅向您本人或受信任的裝置提供裝置碼與存取密碼。", "Authorized devices with your access PIN or prior trust will be able to view your full screen (and control touch/input if Accessibility is enabled). Only share your code and PIN with people you trust."),
        "host_confirm.a11y_warn_title" to Entry("提示：尚未开启「OpenUU 远程触控服务」", "提示：尚未開啟「OpenUU 遠端觸控服務」", "Note: \"OpenUU Remote Input Service\" is Off"),
        "host_confirm.a11y_warn_desc" to Entry("点此前往系统「无障碍」设置开启后即可远程点击与打字；不开启也可正常共享手机画面。", "點此前往系統「無障礙」設定開啟後即可遠端點擊與打字；不開啟也可正常共享手機畫面。", "Tap to enable it in Accessibility Settings for remote touch and typing. Screen viewing still works without it."),
        "host_confirm.dont_show" to Entry("已知晓，下次不再提示", "已知曉，下次不再提示", "Got it, don't show again"),
        "host_confirm.start_enhanced" to Entry("立即开启被控", "立即開啟被控", "Start Host Now"),
        "host_confirm.start_basic" to Entry("继续并授权整屏共享", "繼續並授權全螢幕共享", "Continue & Authorize"),

        // WirelessAdbActivator & Notifications
        "adb.inactive" to Entry("未激活", "未啟用", "Inactive"),
        "adb.root_active" to Entry("Root 已激活", "Root 已啟用", "Root Active"),
        "adb.wireless_active" to Entry("无线调试已激活", "無線偵錯已啟用", "Wireless ADB Active"),
        "adb.root_running" to Entry("Root 增强引擎运行中", "Root 增強引擎執行中", "Root enhanced engine running"),
        "adb.running_uid" to Entry("多窗口增强引擎运行中 (UID %d)", "多視窗增強引擎執行中 (UID %d)", "Multi-window engine running (UID %d)"),
        "adb.inactive_hint" to Entry("未激活（重启手机前仅需激活一次）", "未啟用（重啟手機前僅需啟用一次）", "Inactive (one-time activation per reboot)"),
        "adb.found_pair_port" to Entry("已发现无线调试配对端口 %d，请在通知栏或下方输入 6 位配对码", "已發現無線偵錯配對連接埠 %d，請在通知列或下方輸入 6 位配對碼", "Found pairing port %d. Enter the 6-digit code in the notification or below."),
        "adb.notif_found_title" to Entry("已发现配对端口 %d", "已發現配對連接埠 %d", "Pairing Port %d Found"),
        "adb.notif_found_body" to Entry("请点下方「输入 6 位配对码」直接填入屏幕上的 6 位数字（无需切出设置页面）", "請點下方「輸入 6 位配對碼」直接填入螢幕上的 6 位數字（無需切出設定頁面）", "Tap \"Enter 6-Digit Code\" below to submit the code without leaving Settings."),
        "adb.notif_wait_title" to Entry("正在等待无线调试配对码", "正在等待無線偵錯配對碼", "Waiting for Wireless Debugging Code"),
        "adb.notif_wait_body" to Entry("进入「开发者选项 -> 无线调试 -> 使用配对码配对设备」，下拉通知栏直接输入 6 位配对码", "進入「開發人員選項 -> 無線偵錯 -> 使用配對碼配對裝置」，下拉通知列直接輸入 6 位配對碼", "Open Developer Options -> Wireless Debugging -> Pair with code, then enter the 6-digit code here."),
        "adb.err_6digits" to Entry("请输入完整的 6 位数字配对码", "請輸入完整的 6 位數字配對碼", "Please enter all 6 digits of the pairing code"),
        "adb.notif_bad_code" to Entry("配对码格式有误", "配對碼格式有誤", "Invalid Pairing Code"),
        "adb.err_no_port" to Entry("尚未检测到无线调试配对端口，请保持「使用配对码配对设备」弹窗处于打开状态", "尚未偵測到無線偵錯配對連接埠，請保持「使用配對碼配對裝置」彈窗處於開啟狀態", "Pairing port not detected yet. Keep the \"Pair device with pairing code\" dialog open."),
        "adb.notif_no_port" to Entry("未检测到配对端口", "未偵測到配對連接埠", "Pairing Port Not Detected"),
        "adb.pairing_addr" to Entry("正在与 127.0.0.1:%d 进行无线调试配对...", "正在與 127.0.0.1:%d 進行無線偵錯配對...", "Pairing with 127.0.0.1:%d..."),
        "adb.notif_pairing_title" to Entry("正在配对无线调试...", "正在配對無線偵錯...", "Pairing Wireless Debugging..."),
        "adb.notif_pairing_body" to Entry("端口 %d · 正在交换本机安全密钥", "連接埠 %d · 正在交換本機安全金鑰", "Port %d · Exchanging local security keys"),
        "adb.err_pair_failed" to Entry("无线调试配对失败", "無線偵錯配對失敗", "Wireless Debugging pairing failed"),
        "adb.status_pair_failed" to Entry("配对失败", "配對失敗", "Pairing failed"),
        "adb.status_paired_starting" to Entry("配对成功！正在启动多窗口增强引擎...", "配對成功！正在啟動多視窗增強引擎...", "Paired! Starting multi-window engine..."),
        "adb.notif_wait_conn_title" to Entry("已配对成功，等待无线调试连接端口", "已配對成功，等待無線偵錯連線連接埠", "Paired — waiting for debug port"),
        "adb.notif_wait_conn_body" to Entry("请返回 OpenUU 点击「重连增强引擎」", "請返回 OpenUU 點擊「重連增強引擎」", "Return to OpenUU and tap \"Reconnect\"."),
        "adb.status_root_req" to Entry("正在请求 Root 授权启动增强引擎...", "正在請求 Root 授權啟動增強引擎...", "Requesting Root access to start engine..."),
        "adb.err_root_denied" to Entry("未获得 Root 授权或本机未安装 su，请改用「无线调试配对」", "未取得 Root 授權或本機未安裝 su，請改用「無線偵錯配對」", "Root access denied or su unavailable. Use Wireless Debugging instead."),
        "adb.status_root_failed" to Entry("Root 激活失败", "Root 啟用失敗", "Root activation failed"),
        "adb.status_root_done" to Entry("Root 多窗口增强引擎已激活", "Root 多視窗增強引擎已啟用", "Root multi-window engine activated"),
        "adb.err_root_no_resp" to Entry("Root 命令已执行，但增强引擎未在本地端口响应", "Root 命令已執行，但增強引擎未在本機連接埠回應", "Root command ran, but the engine did not respond on local port"),
        "adb.status_incomplete" to Entry("激活未完成", "啟用未完成", "Activation incomplete"),
        "adb.status_starting_port" to Entry("正在通过本机调试端口 %d 启动多窗口引擎...", "正在透過本機偵錯連接埠 %d 啟動多視窗引擎...", "Starting multi-window engine via local debug port %d..."),
        "adb.err_connect_port" to Entry("连接无线调试端口 %d 失败", "連線無線偵錯連接埠 %d 失敗", "Failed to connect to debug port %d"),
        "adb.status_wait_pair" to Entry("等待配对或连接", "等待配對或連線", "Waiting for pairing or connection"),
        "adb.err_spawn_timeout" to Entry("进程已拉起但未响应，请重试", "程序已啟動但未回應，請重試", "Engine launched but did not respond. Please retry."),
        "adb.status_timeout" to Entry("启动超时", "啟動逾時", "Startup timed out"),
        "adb.ch_name" to Entry("OpenUU 无线调试一键配对", "OpenUU 無線偵錯一鍵配對", "OpenUU Wireless ADB Pairing"),
        "adb.ch_desc" to Entry("用于在「开发者选项 -> 无线调试」页面下拉通知栏直接输入 6 位配对码", "用於在「開發人員選項 -> 無線偵錯」頁面下拉通知列直接輸入 6 位配對碼", "Enter the 6-digit Wireless Debugging pairing code directly from the notification shade"),
        "adb.reply_label" to Entry("输入屏幕上的 6 位数字配对码", "輸入螢幕上的 6 位數字配對碼", "Enter 6-digit pairing code"),
        "adb.reply_action" to Entry("输入 6 位配对码", "輸入 6 位配對碼", "Enter 6-Digit Code"),
        "adb.notif_done_title" to Entry("OpenUU 多窗口增强模式已激活", "OpenUU 多視窗增強模式已啟用", "OpenUU Multi-Window Mode Activated"),
        "adb.notif_done_body" to Entry("点击返回 OpenUU 开启被控，即可免录屏弹窗同时打开多个独立应用与微信分身", "點擊返回 OpenUU 開啟被控，即可免錄屏彈窗同時開啟多個獨立應用與分身", "Tap to return to OpenUU and start hosting multiple apps without screen-cast prompts."),

        // AndroidHostService & PrivDaemonClient & PrivServer
        "hsvc.log_prefix" to Entry("[被控端] %s", "[被控端] %s", "[Host] %s"),
        "hsvc.phone_screen" to Entry("手机屏幕", "手機螢幕", "Phone Screen"),
        "hsvc.full_phone_screen" to Entry("整台手机屏幕 (%s)", "整台手機螢幕 (%s)", "Full Phone Screen (%s)"),
        "hsvc.log_rotated" to Entry("检测到屏幕旋转，切换编码分辨率基准 %dx%d", "偵測到螢幕旋轉，切換編碼解析度基準 %dx%d", "Screen rotated; switching encode base to %dx%d"),
        "hsvc.log_proj_ended" to Entry("系统屏幕共享授权已结束，自动停止本机被控", "系統螢幕共享授權已結束，自動停止本機被控", "System screen capture ended; host stopped automatically"),
        "hsvc.log_pin_refreshed" to Entry("已刷新本机访问密码", "已重新整理本機存取密碼", "Local access PIN refreshed"),
        "hsvc.err_no_proj" to Entry("未获得整屏录制授权", "未取得全螢幕錄製授權", "Screen capture permission not granted"),
        "hsvc.notif_starting" to Entry("正在启动本机被控服务...", "正在啟動本機被控服務...", "Starting local host service..."),
        "hsvc.log_fg_failed" to Entry("启动前台服务失败: %s", "啟動前景服務失敗: %s", "Failed to start foreground service: %s"),
        "hsvc.err_fg_failed" to Entry("启动前台保活失败: %s", "啟動前景保活失敗: %s", "Failed to start foreground service: %s"),
        "hsvc.err_enhanced_inactive" to Entry("多窗口增强引擎尚未运行，请先点「一键激活增强模式」或切换至基础整屏模式", "多視窗增強引擎尚未執行，請先點「一鍵啟用增強模式」或切換至基礎全螢幕模式", "Multi-window engine is not running. Activate it first or switch to Basic Full Screen."),
        "hsvc.err_proj_denied" to Entry("系统拒绝创建 MediaProjection", "系統拒絕建立 MediaProjection", "System denied MediaProjection creation"),
        "hsvc.log_cap_err" to Entry("初始化屏幕捕获异常: %s", "初始化螢幕擷取異常: %s", "Screen capture init error: %s"),
        "hsvc.err_cap_failed" to Entry("初始化录屏失败: %s", "初始化錄屏失敗: %s", "Failed to initialize screen capture: %s"),
        "hsvc.err_runtime_failed" to Entry("创建 Host Runtime 失败", "建立 Host Runtime 失敗", "Failed to create Host Runtime"),
        "hsvc.err_bind_failed" to Entry("监听端口绑定失败", "監聽連接埠繫結失敗", "Failed to bind listening port"),
        "hsvc.log_input_fallback" to Entry("系统限制了调试通道模拟输入(%s)，已自动切换无障碍多屏触控兜底", "系統限制了偵錯通道模擬輸入(%s)，已自動切換無障礙多螢幕觸控備援", "System restricted debug input (%s); switched to Accessibility fallback"),
        "hsvc.err_input_xiaomi" to Entry("小米/红米拦截了模拟点击：请在开发者选项开启「USB 调试（安全设置）」，或开启「OpenUU 无障碍触控」", "小米/紅米攔截了模擬點擊：請在開發人員選項開啟「USB 偵錯（安全設定）」，或開啟「OpenUU 無障礙觸控」", "Xiaomi/Redmi blocked touch injection: enable \"USB debugging (Security settings)\" in Developer Options, or enable OpenUU Accessibility."),
        "hsvc.err_input_oppo" to Entry("系统拦截了模拟点击：请在开发者选项底部开启「禁止权限监控」，或开启「OpenUU 无障碍触控」", "系統攔截了模擬點擊：請在開發人員選項底部開啟「停用權限監控」，或開啟「OpenUU 無障礙觸控」", "System blocked touch injection: enable \"Disable permission monitoring\" in Developer Options, or enable OpenUU Accessibility."),
        "hsvc.err_input_generic" to Entry("当前系统限制了无线调试模拟点击，请点此开启「OpenUU 无障碍触控服务」以启用远程点击", "目前系統限制了無線偵錯模擬點擊，請點此開啟「OpenUU 無障礙觸控服務」以啟用遠端點擊", "System restricted wireless ADB input. Tap here to enable OpenUU Accessibility Touch."),
        "hsvc.log_priv_disc" to Entry("高阶多窗口引擎连接断开", "高階多視窗引擎連線中斷", "Multi-window engine disconnected"),
        "hsvc.coord_registering" to Entry("正在注册跨网寻址...", "正在註冊跨網尋址...", "Registering WAN signaling..."),
        "hsvc.coord_off" to Entry("未开启被控", "未開啟被控", "Host off"),
        "hsvc.remote_device" to Entry("远端设备", "遠端裝置", "Remote Device"),
        "hsvc.log_open_req" to Entry("收到远端打开请求 mode=%s bundle=%s", "收到遠端開啟請求 mode=%s bundle=%s", "Remote open request mode=%s bundle=%s"),
        "hsvc.link_lan" to Entry("局域网直连", "區域網路直連", "LAN Direct"),
        "hsvc.link_p2p" to Entry("P2P 直连", "P2P 直連", "P2P Direct"),
        "hsvc.link_relay" to Entry("中继加速", "中繼加速", "Relay"),
        "hsvc.log_quality_req" to Entry("远端切换画质策略 mode=%d edge=%d ", "遠端切換畫質策略 mode=%d edge=%d ", "Remote changed quality mode=%d edge=%d "),
        "hsvc.quality_badge" to Entry("%s · %s %d帧", "%s · %s %dfps", "%s · %s %dfps"),
        "hsvc.err_priv_unavail" to Entry("ERROR: 多窗口增强引擎不可用", "ERROR: 多視窗增強引擎無法使用", "ERROR: Multi-window engine unavailable"),
        "hsvc.err_encoder_fail" to Entry("ERROR: 无法创建硬件视频编码器", "ERROR: 無法建立硬體視訊編碼器", "ERROR: Failed to create hardware video encoder"),
        "hsvc.log_vd_err" to Entry("绑定 VirtualDisplay Surface 异常: %s", "繫結 VirtualDisplay Surface 異常: %s", "Failed to bind VirtualDisplay Surface: %s"),
        "hsvc.log_clip_img" to Entry("已保存远端剪贴板图片至下载目录: %s", "已儲存遠端剪貼簿圖片至下載目錄: %s", "Saved remote clipboard image to Downloads: %s"),
        "hsvc.log_file_recv" to Entry("已接收远端文件并存入下载目录/OpenUU: %s", "已接收遠端檔案並存入下載目錄/OpenUU: %s", "Received file to Downloads/OpenUU: %s"),
        "hsvc.ch_name" to Entry("OpenUU 本机被控服务", "OpenUU 本機被控服務", "OpenUU Host Service"),
        "hsvc.ch_desc" to Entry("保持本机远程被控连接与屏幕共享在后台稳定运行", "保持本機遠端被控連線與螢幕共享在背景穩定執行", "Keeps remote hosting and screen sharing active in the background"),
        "hsvc.mode_tag_enhanced" to Entry("多窗口增强", "多視窗增強", "Multi-Window"),
        "hsvc.mode_tag_basic" to Entry("整屏模式", "全螢幕模式", "Full Screen"),
        "hsvc.notif_stream_multi" to Entry("正在向 %s 并发推流 %d 个独立窗口", "正在向 %s 並發推流 %d 個獨立視窗", "Streaming to %s (%d windows)"),
        "hsvc.notif_stream_single" to Entry("正在向 %s 共享画面 (%s)", "正在向 %s 共享畫面 (%s)", "Sharing screen with %s (%s)"),
        "hsvc.notif_connected_idle" to Entry("%s 已连接 (%s) · 等待打开画面", "%s 已連線 (%s) · 等待開啟畫面", "%s connected (%s) · Idle"),
        "hsvc.notif_waiting" to Entry("%s · 等待远端连接 · 访问码 %s", "%s · 等待遠端連線 · 存取碼 %s", "%s · Waiting · PIN %s"),
        "hsvc.notif_title" to Entry("OpenUU 本机被控已开启", "OpenUU 本機被控已開啟", "OpenUU Remote Host Active"),
        "hsvc.priv_connected" to Entry("已连接高阶多窗口引擎 (UID=%d, PID=%d)", "已連線高階多視窗引擎 (UID=%d, PID=%d)", "Connected to multi-window engine (UID=%d, PID=%d)"),
        "hsvc.priv_unknown_err" to Entry("未知高阶引擎错误", "未知高階引擎錯誤", "Unknown multi-window engine error"),
        "hsvc.priv_notice" to Entry("高阶引擎提示: %s", "高階引擎提示: %s", "Engine notice: %s"),
        "priv.clone_suffix" to Entry(" (分身)", " (分身)", " (Clone)"),
        "priv.clone_suffix_id" to Entry(" (分身 %d)", " (分身 %d)", " (Clone %d)"),
        "priv.err_encoder" to Entry("无法为 %s 创建硬件视频编码器（可能超出芯片并发上限）", "無法為 %s 建立硬體視訊編碼器（可能超出晶片並發上限）", "Cannot create hardware video encoder for %s (hardware limit reached)"),
        "priv.err_vd" to Entry("创建独立虚拟屏幕失败 (%s)", "建立獨立虛擬螢幕失敗 (%s)", "Failed to create virtual display (%s)"),

        // ViewModel status & logs
        "vm.disconnected" to Entry("未连接", "未連線", "Not Connected"),
        "vm.disconnected_done" to Entry("已断开连接", "已中斷連線", "Disconnected"),
        "vm.log_pin_gen" to Entry("已生成新的本机访问密码", "已產生新的本機存取密碼", "Generated new local access PIN"),
        "vm.log_mcast_ok" to Entry("已启用局域网 mDNS 多播锁", "已啟用區域網路 mDNS 多播鎖", "Acquired LAN mDNS multicast lock"),
        "vm.log_mcast_fail" to Entry("多播锁获取失败: %s", "多播鎖取得失敗: %s", "Failed to acquire multicast lock: %s"),
        "vm.log_tls_err" to Entry("Android TLS 校验器初始化异常 (rc=%d)", "Android TLS 驗證器初始化異常 (rc=%d)", "Android TLS verifier init error (rc=%d)"),
        "vm.log_tls_ok" to Entry("Android TLS 校验器已初始化", "Android TLS 驗證器已初始化", "Android TLS verifier initialized"),
        "vm.log_rt_fail" to Entry("ERROR: openuu_runtime_create 失败", "ERROR: openuu_runtime_create 失敗", "ERROR: openuu_runtime_create failed"),
        "vm.log_core_ready" to Entry("OpenUU Core 已就绪 (%s)", "OpenUU Core 已就緒 (%s)", "OpenUU Core Ready (%s)"),
        "vm.log_core_err" to Entry("初始化内核异常: %s", "初始化核心異常: %s", "Core initialization error: %s"),
        "vm.connecting_to" to Entry("正在连接 %s...", "正在連線 %s...", "Connecting to %s..."),
        "vm.connecting_generic" to Entry("正在连接...", "正在連線...", "Connecting..."),
        "vm.handshaking" to Entry("握手中...", "交握中...", "Handshaking..."),
        "vm.direct_handshaking" to Entry("直连握手中...", "直連交握中...", "Direct handshaking..."),
        "vm.log_smart_connect" to Entry("发起智能连接: %s", "發起智慧連線: %s", "Smart connecting: %s"),
        "vm.err_invalid_params" to Entry("连接参数无效 (rc=%d)", "連線參數無效 (rc=%d)", "Invalid connection parameters (rc=%d)"),
        "vm.log_smart_err" to Entry("connectSmart 返回错误码 %d", "connectSmart 回傳錯誤碼 %d", "connectSmart failed (rc=%d)"),
        "vm.log_lan_connect" to Entry("发起局域网直连: %s:%d", "發起區域網路直連: %s:%d", "LAN direct connecting: %s:%d"),
        "vm.err_invalid_direct" to Entry("直连参数无效 (rc=%d)", "直連參數無效 (rc=%d)", "Invalid direct parameters (rc=%d)"),
        "vm.log_user_disc" to Entry("已主动断开连接", "已主動中斷連線", "Disconnected by user"),
        "vm.log_open_app" to Entry("打开远程应用: %s (%s)", "開啟遠端應用: %s (%s)", "Opening remote app: %s (%s)"),
        "vm.notice_back_win" to Entry("返回窗口 · %s", "返回視窗 · %s", "Back · %s"),
        "vm.notice_new_win" to Entry("新窗口 · %s", "新視窗 · %s", "New · %s"),
        "vm.log_quality_synced" to Entry("画质档位已同步: %s ", "畫質檔位已同步: %s ", "Quality synced: %s "),
        "vm.log_resize_ok" to Entry("已请求调整远程窗口尺寸: %d×%d", "已請求調整遠端視窗尺寸: %d×%d", "Requested remote resize: %d×%d"),
        "vm.log_resize_fail" to Entry("调整远程窗口尺寸失败 (rc=%d)", "調整遠端視窗尺寸失敗 (rc=%d)", "Remote resize failed (rc=%d)"),
        "vm.log_copied" to Entry("已复制 %s 到剪贴板", "已複製 %s 到剪貼簿", "Copied %s to clipboard"),
        "vm.log_clip_sent" to Entry("已同步剪贴板文本至远端 (%d 字)", "已同步剪貼簿文字至遠端 (%d 字)", "Synced clipboard text to host (%d chars)"),
        "vm.log_clip_pushed" to Entry("已推送本机剪贴板至远端 (%d 字)", "已推送本機剪貼簿至遠端 (%d 字)", "Pushed clipboard to host (%d chars)"),
        "vm.log_clip_recv" to Entry("已接收远端剪贴板文本 (%d 字)", "已接收遠端剪貼簿文字 (%d 字)", "Received host clipboard text (%d chars)"),
        "vm.log_open_win_first" to Entry("请先打开一个远程窗口再发送文件", "請先開啟一個遠端視窗再傳送檔案", "Open a remote window before sending files"),
        "vm.log_file_read_err" to Entry("无法读取所选文件", "無法讀取所選檔案", "Unable to read selected file"),
        "vm.log_file_sent" to Entry("已发送文件至远程窗口: %s", "已傳送檔案至遠端視窗: %s", "Sent file to remote window: %s"),
        "vm.log_file_fail" to Entry("发送文件失败 (rc=%d)", "傳送檔案失敗 (rc=%d)", "File send failed (rc=%d)"),
        "vm.log_file_exc" to Entry("文件发送异常: %s", "檔案傳送異常: %s", "File send error: %s"),
        "vm.log_wan_saved" to Entry("WAN 配置已保存 (%s)", "WAN 設定已儲存 (%s)", "WAN config saved (%s)"),
        "vm.log_wan_fail" to Entry("保存 WAN 配置失败 (rc=%d)", "儲存 WAN 設定失敗 (rc=%d)", "Failed to save WAN config (rc=%d)"),
        "vm.log_trust_revoked" to Entry("已移除信任设备: %s", "已移除信任裝置: %s", "Revoked trusted host: %s"),
        "vm.link_lan" to Entry("LAN 直连", "LAN 直連", "LAN Direct"),
        "vm.link_p2p" to Entry("P2P 直连", "P2P 直連", "P2P Direct"),
        "vm.link_relay" to Entry("中继", "中繼", "Relay"),
        "vm.log_badge" to Entry("角标更新: %s -> %s", "角標更新: %s -> %s", "Badge update: %s -> %s"),
        "vm.log_file_recv" to Entry("收到远程文件: %s", "收到遠端檔案: %s", "Received remote file: %s"),

        // RemoteWorkspaceView
        "ws.route_optimizing" to Entry("线路优化中", "線路最佳化中", "Optimizing route"),
        "ws.route_success" to Entry("优化成功", "最佳化成功", "Route optimized"),
        "ws.route_failed" to Entry("优化失败", "最佳化失敗", "Optimization failed"),
        "ws.toast_mode" to Entry("已切换至 %s", "已切換至 %s", "Switched to %s"),
        "ws.toast_close_ctx" to Entry("已关闭右键菜单", "已關閉右鍵選單", "Closed context menu"),
        "ws.toast_exit_fs" to Entry("已退出全屏", "已結束全螢幕", "Exited fullscreen"),
        "ws.toast_reset_zoom" to Entry("已恢复默认比例", "已恢復預設比例", "Reset zoom to 1.0x"),
        "ws.toast_kbd_open" to Entry("三指 · 已呼出输入法与按键栏", "三指 · 已開啟輸入法與按鍵列", "3-finger · Keyboard dock shown"),
        "ws.toast_kbd_close" to Entry("三指 · 已收起键盘栏", "三指 · 已收起鍵盤列", "3-finger · Keyboard dock hidden"),
        "ws.toast_tab_open" to Entry("三指 · 已展开标签栏", "三指 · 已展開分頁列", "3-finger · Tab bar shown"),
        "ws.toast_tab_close" to Entry("三指 · 已收起标签栏", "三指 · 已收起分頁列", "3-finger · Tab bar hidden"),
        "ws.toast_toggle_fs" to Entry("三指 · 切换全屏", "三指 · 切換全螢幕", "3-finger · Toggled fullscreen"),
        "ws.win_count" to Entry("%d 窗", "%d 窗", "%d win"),
        "ws.menu" to Entry("菜单", "選單", "Menu"),
        "ws.toast_quality" to Entry("画质已切换为「%s」", "畫質已切換為「%s」", "Quality set to \"%s\""),
        "ws.toast_clip_pushed" to Entry("已推送剪贴板至远端", "已推送剪貼簿至遠端", "Clipboard pushed to host"),
        "ws.toast_keyframe" to Entry("已请求刷新关键帧", "已請求重新整理關鍵影格", "Requested keyframe refresh"),
        "ws.current_window" to Entry("当前窗口", "目前視窗", "Current Window"),
        "ws.a11y_step_back" to Entry("返回上一步", "返回上一步", "Previous window"),
        "ws.apps" to Entry("应用", "應用", "Apps"),
        "ws.a11y_close_win" to Entry("关闭窗口", "關閉視窗", "Close window"),
        "ws.a11y_keyboard" to Entry("键盘", "鍵盤", "Keyboard"),
        "ws.a11y_session_menu" to Entry("会话菜单", "工作階段選單", "Session menu"),
        "ws.a11y_collapse_bar" to Entry("收起标签栏", "收起分頁列", "Hide tab bar"),
        "ws.quality_header" to Entry("画质与传输效率", "畫質與傳輸效率", "Stream Quality"),
        "ws.zoom_label" to Entry("画面比例", "畫面比例", "Zoom"),
        "ws.a11y_zoom_out" to Entry("缩小", "縮小", "Zoom out"),
        "ws.a11y_zoom_in" to Entry("放大", "放大", "Zoom in"),
        "ws.toggle_audio" to Entry("接收远程电脑声音", "接收遠端電腦聲音", "Receive Remote Audio"),
        "ws.toggle_mute_host" to Entry("远控时被控端静音", "遠控時被控端靜音", "Mute Host While Connected"),
        "ws.toggle_pin_bar" to Entry("横屏固定顶部标签栏", "橫向固定頂部分頁列", "Pin Top Bar in Landscape"),
        "ws.toggle_fullscreen" to Entry("沉浸全屏模式", "沉浸全螢幕模式", "Immersive Fullscreen"),
        "ws.toggle_hud" to Entry("显示性能调试浮窗 (HUD)", "顯示效能除錯浮窗 (HUD)", "Show Performance HUD"),
        "ws.action_send_file" to Entry("上传文件到当前窗口", "上傳檔案至目前視窗", "Send File to Window"),
        "ws.action_push_clip" to Entry("推送本机剪贴板到远端", "推送本機剪貼簿至遠端", "Push Clipboard to Host"),
        "ws.action_resize_win" to Entry("调整远程窗口适应屏幕", "調整遠端視窗符合螢幕", "Resize Window to Fit"),
        "ws.action_keyframe" to Entry("刷新视频关键帧", "重新整理視訊關鍵影格", "Refresh Keyframe"),
        "ws.action_gestures" to Entry("触控手势指南", "觸控手勢指南", "Touch Gesture Guide"),
        "ws.action_back_hosts" to Entry("返回主机列表（保持连接）", "返回主機清單（保持連線）", "Back to Hosts (Keep Session)"),
        "ws.action_disconnect" to Entry("断开远控连接", "中斷遠控連線", "Disconnect Session"),
        "ws.close_dialog_title" to Entry("关闭「%s」", "關閉「%s」", "Close \"%s\""),
        "ws.last_window_msg" to Entry("这是当前会话中最后一个打开的窗口，请选择操作：", "這是目前工作階段中最後一個開啟的視窗，請選擇操作：", "This is the last open window in the session:"),
        "ws.close_on_host" to Entry("在远端关闭该窗口 (⌘W)", "在遠端關閉該視窗 (⌘W)", "Close Window on Host (⌘W)"),
        "ws.switch_other_app" to Entry("切换其他远程应用", "切換其他遠端應用", "Switch to Another App"),
        "ws.disconnect_host" to Entry("断开与 %s 的远控连接", "中斷與 %s 的遠控連線", "Disconnect from %s"),
        "ws.search_apps" to Entry("搜索远程应用...", "搜尋遠端應用...", "Search remote apps..."),
        "ws.a11y_refresh_apps" to Entry("刷新应用列表", "重新整理應用清單", "Refresh app list"),
        "ws.full_desktop_title" to Entry("整台桌面", "整台桌面", "Full Desktop"),
        "ws.full_desktop_sub" to Entry("镜像完整远端主显示器画面", "鏡像完整遠端主顯示器畫面", "Mirror the full remote display"),
        "ws.loading_apps" to Entry("正在获取远端运行中的应用...", "正在取得遠端執行中的應用...", "Loading running apps..."),
        "ws.no_matching_apps" to Entry("无匹配应用", "無符合的應用", "No matching apps"),
        "ws.toast_right_click" to Entry("右键点击", "右鍵點擊", "Right Click"),
        "ws.waiting_keyframe" to Entry("正在等待远端视频关键帧...", "正在等待遠端視訊關鍵影格...", "Waiting for video keyframe..."),
        "ws.a11y_reset_zoom" to Entry("重置缩放", "重設縮放", "Reset zoom"),
        "ws.zoom_reset_btn" to Entry("%.1fx 重置", "%.1fx 重設", "%.1fx Reset"),
        "ws.badge_drag_ready" to Entry("拖拽就绪 · 移动拖拽", "拖曳就緒 · 移動拖曳", "Drag Ready · Move to Drag"),
        "ws.badge_drag_or_right" to Entry("按住拖动 / 抬起右键", "按住拖動 / 放開右鍵", "Hold to Drag / Release Right-Click"),
        "ws.badge_zoom" to Entry("缩放 %.1fx", "縮放 %.1fx", "Zoom %.1fx"),
        "ws.badge_dragging" to Entry("拖拽中...", "拖曳中...", "Dragging..."),
        "ws.hud_stats" to Entry("%.2f Mbps · %d帧 · %s/%s", "%.2f Mbps · %dfps · %s/%s", "%.2f Mbps · %dfps · %s/%s"),

        // Keyboard Dock
        "kbd.page_main" to Entry("常用按键", "常用按鍵", "Main Keys"),
        "kbd.page_combos" to Entry("组合键", "組合鍵", "Shortcuts"),
        "kbd.select_all" to Entry("全选", "全選", "Select All"),
        "kbd.save" to Entry("保存", "儲存", "Save"),
        "kbd.find" to Entry("查找", "尋找", "Find"),
        "kbd.refresh" to Entry("刷新", "重新整理", "Refresh"),
        "kbd.new_tab" to Entry("新标签", "新分頁", "New Tab"),
        "kbd.close_win" to Entry("关窗口", "關視窗", "Close"),
        "kbd.new_doc" to Entry("新建", "新增", "New"),
        "kbd.search" to Entry("搜索", "搜尋", "Spotlight"),
        "kbd.switch_app" to Entry("切应用", "切應用", "Switch"),
        "kbd.left_space" to Entry("左桌面", "左桌面", "Left Space"),
        "kbd.right_space" to Entry("右桌面", "右桌面", "Right Space"),
        "kbd.mission_ctrl" to Entry("调度中心", "指揮中心", "Mission"),
        "kbd.composing" to Entry("输入中: %s", "輸入中: %s", "Typing: %s"),
        "kbd.a11y_hide_ime" to Entry("收起输入法", "收起輸入法", "Hide Keyboard"),
        "kbd.a11y_show_ime" to Entry("唤起输入法", "開啟輸入法", "Show Keyboard"),
        "kbd.expand" to Entry("展开", "展開", "Expand"),
        "kbd.a11y_expand" to Entry("展开多行按键", "展開多行按鍵", "Expand keyboard dock"),
        "kbd.hide_ime_short" to Entry("收输入法", "收輸入法", "Hide IME"),
        "kbd.show_ime_short" to Entry("输入法", "輸入法", "IME"),
        "kbd.collapse" to Entry("收起", "收起", "Collapse"),
        "kbd.a11y_collapse" to Entry("收起为单行", "收起為單行", "Collapse to compact bar"),
        "kbd.a11y_close_dock" to Entry("关闭按键栏", "關閉按鍵列", "Close keyboard dock"),
        "kbd.space" to Entry("Space 空格", "Space 空白鍵", "Space"),
        "kbd.return" to Entry("⏎ 回车", "⏎ Enter", "⏎ Return"),
        "kbd.copy" to Entry("复制", "複製", "Copy"),
        "kbd.paste" to Entry("粘贴", "貼上", "Paste"),
        "kbd.cut" to Entry("剪切", "剪下", "Cut"),
        "kbd.undo" to Entry("撤销", "復原", "Undo"),
        "kbd.back" to Entry("后退", "上一頁", "Back"),
        "kbd.forward" to Entry("前进", "下一頁", "Forward"),
        "kbd.redo" to Entry("重做", "重做", "Redo"),
        "kbd.quit_app" to Entry("退出应用", "結束應用", "Quit App"),

        // Gesture Guide Dialog
        "gesture.title" to Entry("触控手势指南", "觸控手勢指南", "Touch Gesture Guide"),
        "gesture.g1_t" to Entry("单指轻点 / 双击", "單指輕點 / 雙擊", "1-Finger Tap / Double-Tap"),
        "gesture.g1_d" to Entry("左键单击 / 双击", "左鍵單擊 / 雙擊", "Left click / double-click"),
        "gesture.g2_t" to Entry("长按或双击按住拖动", "長按或雙擊按住拖動", "Long-Press or Double-Tap Drag"),
        "gesture.g2_d" to Entry("触摸铺满：单指跟手惯性滚动（滚动中轻点即停），长按拖动框选文字", "觸控鋪滿：單指跟手慣性捲動（捲動中輕點即停），長按拖動框選文字", "Touch Fit: 1-finger inertial scroll (tap to brake), hold-drag to select text"),
        "gesture.g3_t" to Entry("双指轻点 / 一指按住+另一指轻点", "雙指輕點 / 一指按住+另一指輕點", "2-Finger Tap / Hold + Tap"),
        "gesture.g3_d" to Entry("鼠标右键菜单（长按静止抬起亦可触发）", "滑鼠右鍵選單（長按靜止放開亦可觸發）", "Right-click context menu (or hold & release)"),
        "gesture.g4_t" to Entry("双指捏合 / 双指滑动", "雙指捏合 / 雙指滑動", "2-Finger Pinch / Pan & Scroll"),
        "gesture.g4_d" to Entry("1x–5x 画面缩放；触摸铺满放大后双指平移视野（单指继续滚动）", "1x–5x 畫面縮放；觸控鋪滿放大後雙指平移視野（單指繼續捲動）", "1x–5x zoom; in Touch Fit zoomed, 2-finger pans viewport while 1-finger scrolls"),
        "gesture.g5_t" to Entry("三指轻点 / 顶部键盘键", "三指輕點 / 頂部鍵盤鍵", "3-Finger Tap / Keyboard Button"),
        "gesture.g5_d" to Entry("直接唤起手机输入法直输文字（支持退格删除）与多行模拟按键", "直接開啟手機輸入法直輸文字（支援退格刪除）與多行模擬按鍵", "Toggle mobile keyboard input and shortcut dock"),
        "gesture.g6_t" to Entry("三指上下滑", "三指上下滑", "3-Finger Swipe Up/Down"),
        "gesture.g6_d" to Entry("展开或收起顶部窗口标签栏 / 切换全屏", "展開或收起頂部視窗分頁列 / 切換全螢幕", "Toggle top window tab bar / fullscreen"),

        // Snug Touch Mode & App Library
        "ws.touch_picker" to Entry("操控模式", "操控模式", "Control Mode"),
        "ws.tab_running" to Entry("运行中", "執行中", "Running"),
        "ws.tab_all_apps" to Entry("全部应用", "全部應用", "All Apps"),
        "ws.section_pinned" to Entry("置顶常驻", "置頂常駐", "Pinned"),
        "ws.section_mru" to Entry("最近活跃", "最近活躍", "Recent Active"),
        "ws.pin_app" to Entry("置顶应用", "置頂應用", "Pin App"),
        "ws.unpin_app" to Entry("取消置顶", "取消置頂", "Unpin"),
        "ws.new_window" to Entry("新建窗口", "新增視窗", "New Window"),
        "ws.quit_app" to Entry("退出应用", "結束應用", "Quit App"),
        "ws.force_quit_app" to Entry("强制退出", "強制結束", "Force Quit"),
        "ws.win_minimized" to Entry("最小化", "最小化", "Minimized"),
        "ws.win_fullscreen" to Entry("全屏", "全螢幕", "Fullscreen"),
        "ws.search_apps_pinyin" to Entry("搜索应用或窗口（支持拼音首字母如 bwl）...", "搜尋應用或視窗（支援拼音首字母）...", "Search apps or windows (supports Pinyin)..."),
        "ws.font_zoom_label" to Entry("远程终端/编辑器字号", "遠端終端機/編輯器字級", "Remote Font Size"),
        "ws.font_zoom_reset" to Entry("默认", "預設", "Auto"),
        "ws.density_header" to Entry("铺满窗口清晰度与视野宽度", "鋪滿視窗清晰度與視野寬度", "Touch Fit Resolution & Width"),
        "ws.density_auto" to Entry("适中默认", "適中預設", "Default"),
        "ws.density_sharp" to Entry("1:1 最清晰", "1:1 最清晰", "1:1 Sharpest"),
        "ws.density_wide" to Entry("更多内容", "更多內容", "More Content"),
        "ws.touch_fit_desc" to Entry("在被控端原屏幕就地适配手机比例（不挪入虚拟屏）· 退出自动还原", "在被控端原螢幕就地適配手機比例（不移入虛擬螢幕）· 離開自動還原", "In-place window fit on original display (never moved to virtual screen) · auto-restores"),
        "badge.scroll_braked" to Entry("已急停滚动", "已急停捲動", "Scroll Stopped"),
        "layout.header" to Entry("窗口布局模式", "視窗佈局模式", "Window Layout"),
        "layout.preserve" to Entry("保持原窗口布局", "保持原視窗佈局", "Original Layout"),
        "layout.preserve_short" to Entry("原布局", "原佈局", "Original"),
        "layout.adaptive" to Entry("自适应手机窗口", "自適應手機視窗", "Snug Fit"),
        "layout.adaptive_short" to Entry("自适应", "自適應", "Snug Fit"),
        "layout.full_desktop_note" to Entry("整屏桌面模式下保持原始桌面分辨率，不修改窗口大小", "全螢幕桌面模式下保持原始桌面解析度，不修改視窗大小", "Full Desktop preserves native desktop layout without resizing windows"),
        "layout.exclude_this_app" to Entry("此应用始终保持原窗口布局", "此應用始終保持原視窗佈局", "Keep original layout for this app"),
        "layout.restore_now" to Entry("立即还原被控端所有窗口", "立即還原被控端所有視窗", "Restore All Host Windows Now"),
        "layout.restored_toast" to Entry("已还原被控端窗口尺寸", "已還原被控端視窗尺寸", "Host windows restored"),
        "dock.keyboard" to Entry("键盘", "鍵盤", "Keyboard"),
        "dock.right_click" to Entry("右键", "右鍵", "Right Click"),
        "dock.more" to Entry("更多", "更多", "More"),
        "ws.opened_windows_sec" to Entry("当前打开的窗口", "目前開啟的視窗", "Opened Windows"),
        "ws.swipe_switch_hint" to Entry("左右轻扫顶部窗口胶囊可快速切窗", "左右輕掃頂部視窗膠囊可快速切窗", "Swipe top capsule left/right to switch windows"),
        "snug.section_title" to Entry("远程窗口自适应 (Snug 参数)", "遠端視窗自適應 (Snug 參數)", "Adaptive Window Fit (Snug)"),
        "snug.default_layout" to Entry("默认窗口布局", "預設視窗佈局", "Default Window Layout"),
        "snug.density_label" to Entry("视野密度（手机字号感）", "視野密度（手機字級感）", "View Density (UI Scale)"),
        "snug.density_compact" to Entry("紧凑 85%", "緊湊 85%", "Compact 85%"),
        "snug.density_standard" to Entry("标准 100%", "標準 100%", "Standard 100%"),
        "snug.density_large" to Entry("大字 125%", "大字 125%", "Large 125%"),
        "snug.density_width_hint" to Entry("%d%%（约 %ddp 宽）", "%d%%（約 %ddp 寬）", "%d%% (~%ddp wide)"),
        "snug.height_policy" to Entry("屏幕高度不足时", "螢幕高度不足時", "When Host Screen Is Short"),
        "snug.height_proportional" to Entry("等比缩放铺满（无黑边）", "等比縮放填滿（無黑邊）", "Proportional Fit (No Bars)"),
        "snug.height_preserve_width" to Entry("优先保持窗口宽度", "優先保持視窗寬度", "Preserve Window Width"),
        "snug.switch_restore" to Entry("切换窗口时还原上一窗口", "切換視窗時還原上一視窗", "Restore Previous Window on Switch"),
        "snug.follow_rotate" to Entry("横竖屏旋转自动跟随适配", "橫豎屏旋轉自動跟隨適配", "Follow Device Rotation"),
        "snug.disconnect_grace" to Entry("断线还原宽限期", "斷線還原寬限期", "Disconnect Restore Grace"),
        "snug.grace_0" to Entry("立即还原", "立即還原", "Immediate"),
        "snug.grace_15" to Entry("15 秒", "15 秒", "15s"),
        "snug.grace_60" to Entry("60 秒", "60 秒", "60s"),
        "snug.excluded_apps" to Entry("保持原布局的应用 (%d)", "保持原佈局的應用 (%d)", "Excluded Apps (%d)"),
        "common.on" to Entry("开启", "開啟", "On"),
        "common.off" to Entry("关闭", "關閉", "Off"),
        "host.lan_screen_off_title" to Entry("局域网被控允许熄屏", "區域網路被控允許熄屏", "Allow Screen-Off on LAN"),
        "host.lan_screen_off_desc" to Entry("仅物理局域网直连生效 · 断连或按电源键恢复", "僅實體區域網路直連生效 · 斷連或按電源鍵恢復", "Physical LAN only · restores on disconnect or Power key"),
        "host.turn_screen_off_now" to Entry("立即熄屏", "立即熄屏", "Screen Off"),
        "host.wake_screen" to Entry("恢复亮屏", "恢復亮屏", "Wake Screen"),
        "hsvc.log_screen_off_on" to Entry("已关闭手机物理屏幕面板（局域网省电：%s）", "已關閉手機實體螢幕面板（區域網路省電：%s）", "Turned off physical display panel (LAN power-save: %s)"),
        "hsvc.log_screen_restored" to Entry("已恢复手机屏幕点亮（%s）", "已恢復手機螢幕點亮（%s）", "Restored physical display power (%s)"),
        "hsvc.log_screen_off_denied_pref" to Entry("已拒绝熄屏请求：本机未开启「局域网被控允许熄屏」", "已拒絕熄屏請求：本機未開啟「區域網路被控允許熄屏」", "Rejected screen-off: disabled on host"),
        "hsvc.log_screen_off_denied_lan" to Entry("已拒绝熄屏请求：当前非物理局域网直连", "已拒絕熄屏請求：目前非實體區域網路直連", "Rejected screen-off: non-physical-LAN session")
    )
}
