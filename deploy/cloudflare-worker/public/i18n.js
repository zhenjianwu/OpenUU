(() => {
  const STORAGE_KEY = "openuu_lang";
  const SUPPORTED = ["zh-Hans", "zh-Hant", "en", "ja", "ko", "de", "es", "fr", "pt-BR", "ru"];

  function normalizeLang(raw) {
    if (!raw || typeof raw !== "string") return null;
    const s = raw.trim().toLowerCase().replace(/_/g, "-");
    if (s === "zh-hant" || s === "zh-tw" || s === "zh-hk" || s === "zh-mo" || s.startsWith("zh-hant-")) {
      return "zh-Hant";
    }
    if (s === "zh" || s === "zh-hans" || s === "zh-cn" || s === "zh-sg" || s.startsWith("zh-hans-") || s.startsWith("zh-")) {
      return "zh-Hans";
    }
    if (s === "ja" || s.startsWith("ja-")) return "ja";
    if (s === "ko" || s.startsWith("ko-")) return "ko";
    if (s === "de" || s.startsWith("de-")) return "de";
    if (s === "es" || s.startsWith("es-")) return "es";
    if (s === "fr" || s.startsWith("fr-")) return "fr";
    if (s === "pt" || s.startsWith("pt-")) return "pt-BR";
    if (s === "ru" || s.startsWith("ru-")) return "ru";
    if (s === "en" || s.startsWith("en-")) return "en";
    return null;
  }

  function detectInitialLang() {
    try {
      const q = new URLSearchParams(window.location.search).get("lang");
      const fromQuery = normalizeLang(q);
      if (fromQuery) return fromQuery;
    } catch {}

    try {
      const saved = normalizeLang(window.localStorage.getItem(STORAGE_KEY));
      if (saved) return saved;
    } catch {}

    const list = Array.isArray(navigator.languages) && navigator.languages.length
      ? navigator.languages
      : [navigator.language || "zh-Hans"];
    for (const item of list) {
      const n = normalizeLang(item);
      if (n) return n;
    }
    return "en";
  }

  const DICT = {
    "zh-Hans": {
      "html.lang": "zh-CN",
      "page.title": "OpenUU — 把另一台电脑上的软件，直接拉到眼前用",
      "page.desc": "OpenUU 是免费开源的远程控制工具。除了完整远程桌面，还能把家里或公司电脑上的单个软件窗口拉到当前屏幕并排使用，也能在电脑上远程操控安卓手机。支持 Mac、Windows、Linux、安卓、iPhone / iPad，以及免安装的浏览器网页版。",
      "og.title": "OpenUU — 把另一台电脑或手机，直接拉到眼前用",
      "og.desc": "免费开源的远程控制软件：把远端 Mac / Windows / Linux 电脑的单个软件窗口拉到当前屏幕并排使用，免 Root 操控安卓手机。支持 Mac、Windows、Linux、安卓、iPhone / iPad 与浏览器网页版。",

      "nav.aria": "页面导航",
      "nav.why": "好在哪",
      "nav.how": "怎么用",
      "nav.download": "免费下载",
      "nav.faq": "常见问题",
      "nav.gh_aria": "前往 GitHub 开源仓库",
      "nav.download_btn": "下载",
      "nav.web": "网页版",
      "nav.web_title": "在浏览器中打开 OpenUU Web 控制端",
      "lang.aria": "切换语言",
      "lang.label": "简体中文",
      "lang.short": "简",

      "hero.announce": "全新 · 鸿蒙 NEXT 原生控制端开启公测（PC / 平板 / 手机）›",
      "tail.title": "Tailscale 独立插件",
      "tail.system": "已在电脑上登录 Tailscale？打开 OpenUU「设置 → Tailscale」，选择「系统客户端」即可，无需安装插件。",
      "tail.install": "也可以在设置里直接下载安装独立插件。若下载较慢，请按系统与芯片选择与 OpenUU 版本一致的文件，在设置里点「从文件安装」，选择「独立插件」并在 Tailscale 官网登录。",
      "tail.mirrors": "切换下载线路",
      "tail.link": "Tailscale 接入与下载",
      "hero.h1": "把另一台电脑上的软件，<br />直接拉到眼前用。",
      "hero.sub": "免费开源的远程控制。只把远端电脑的<strong>某一个窗口</strong>拉到本机并排用，也能在电脑上操控<strong>安卓手机</strong>。",
      "hero.dl.macos": "免费下载 Mac 版",
      "hero.dl.windows": "免费下载 Windows 版",
      "hero.dl.linux": "免费下载 Linux 版",
      "hero.dl.android": "免费下载安卓版",
      "hero.dl.ios": "下载 iPhone / iPad 版",
      "hero.dl.web": "在浏览器中打开 OpenUU",
      "hero.web_btn": "在浏览器中打开 →",
      "hero.caption": "网页版免安装即用，被控电脑需安装 OpenUU。",
      "hero.more.desktop": "查看全部平台与手机版 ›",
      "hero.more.mobile": "查看 Mac / Windows / Linux 电脑版 ›",
      "hero.more.web": "下载原生客户端 ›",
      "hero.r1": "Mac · Windows · Linux · iOS · 安卓 · 鸿蒙 · 网页版",
      "plat.aria": "支持的平台",
      "plat.android": "安卓",
      "plat.harmony": "鸿蒙 NEXT",
      "plat.web": "网页版",
      "plat.new": "新",
      "hero.dl.harmonyos": "加入鸿蒙版公测",
      "hero.more.harmonyos": "查看鸿蒙版 3 种安装方式 ›",
      "dl.hm_title": "鸿蒙 PC / 平板 / 手机",
      "dl.hm_desc": "HarmonyOS NEXT 原生控制端，远控 Mac、Windows、Linux 电脑。华为应用市场公测中，也可扫码或下载未签名 .hap 安装。",
      "dl.hm_btn": "加入华为应用市场公测 ↗",
      "dl.hm_more": "查看全部 3 种安装方式 ›",
      "hm.eyebrow": "HarmonyOS NEXT · 原生控制端",
      "hm.h3": "鸿蒙 PC / 平板 / 手机，三种方式任选安装",
      "hm.sub": "原生鸿蒙控制端，随时远控家里或公司的 Mac、Windows、Linux 电脑。推荐通过华为应用市场公测安装。",
      "hm.dev_pc": "鸿蒙 PC",
      "hm.dev_tablet": "平板",
      "hm.dev_phone": "手机",
      "hm.o1_tag": "方案一 · 推荐",
      "hm.o1_h": "华为应用市场公开测试",
      "hm.o1_p": "鸿蒙 PC / 平板 / 手机点击即直达 AppGallery 公测页，免开发者模式一键安装（正式上架版审核中）。",
      "hm.o1_btn": "打开 AppGallery 公测页",
      "hm.o1_note": "邀请链接直达 · 无需开发者模式",
      "hm.o2_tag": "方案二 · 扫码",
      "hm.o2_h": "扫码加入公测",
      "hm.o2_p": "用鸿蒙手机或平板的相机 / 扫一扫识别下方二维码，即可打开同一公测页。",
      "hm.o2_title": "已在手机上浏览？点二维码直接打开公测页",
      "hm.o2_alt": "OpenUU 鸿蒙版华为应用市场公测二维码",
      "hm.o2_note": "已在手机上浏览？直接点二维码也能打开",
      "hm.o3_tag": "方案三 · 开发者 / 极客",
      "hm.o3_h": "未签名 .hap 自签包",
      "hm.o3_p": "无受限 ACL 权限，支持使用自己的华为开发者调试证书改包名自签安装。",
      "hm.o3_btn": "下载未签名 .hap",
      "hm.o3_ai_btn": "复制 AI 自签 Prompt",
      "hm.o3_ai_copied": "已复制 ✓",
      "hm.o3_ai_hint": "粘贴给 Claude Code / Cursor / Antigravity / Trae，让 AI 自动帮你在鸿蒙设备完成自签名安装",
      "hm.o3_ai_peek": "查看 Prompt 内容",
      "hm.modal_title": "AI 自签名安装 Prompt",
      "hm.modal_close": "关闭",
      "hm.modal_copy": "一键复制 Prompt",
      "hm.modal_works": "适用于",
      "hm.modal_foot": "粘贴到任意 AI 编程工具即可自动执行",
      "hm.modal_stats": "{lines} 行 · {chars} 字",
      "hm.modal_view": "显示方式",
      "hm.modal_view_rich": "排版",
      "hm.modal_view_raw": "纯文本",
      "hm.verify": "官方鸿蒙应用标识：包名 <code>ren.onekb.openuu</code> · 华为 AppGallery APP ID <code>6917624071734714463</code> · 官方支持邮箱 <a href=\"mailto:1@1kb.ren\">1@1kb.ren</a>",
      "hm_sign_prompt": `你是我的鸿蒙（HarmonyOS NEXT）开发助手。请一步步帮我把 OpenUU 的未签名安装包自签名，并安装到我已连接的鸿蒙设备（PC / 平板 / 手机）上。

背景信息：
- 安装包：OpenUU-v1.12.1-HarmonyOS-unsigned-arm64.hap（arm64，约 26 MB）
- 下载地址：https://openuu.1kb.ren/v1/r2/v1.12.1/OpenUU-v1.12.1-HarmonyOS-unsigned-arm64.hap（如果本地还没有，请先用 curl 下载到当前目录）
- 项目源码：https://github.com/onekb/OpenUU
- 原包名 ren.onekb.openuu 已被官方注册，我必须换成自己的唯一包名（例如 com.<我的名字>.openuu）。OpenUU 只使用普通系统权限，没有任何受限 ACL 权限，所以用免费的调试证书即可安装。

请按以下步骤执行：

第 1 步：检查本机环境
- 检查是否安装了 DevEco Studio（或 HarmonyOS Command Line Tools），找到 hap-sign-tool.jar 和 hdc 的实际路径（通常位于 sdk/default/openharmony/toolchains/ 及其 lib/ 子目录；macOS 一般在 /Applications/DevEco-Studio.app/Contents/sdk/ 下）。
- 检查 java（JDK 17+）是否可用。
- 缺少任何一项，请告诉我下载地址和安装方法，并把 hdc 加入 PATH。

第 2 步：连接设备并读取 UDID
- 指导我在设备上开启开发者模式（设置 → 关于本机 → 连续点击「软件版本」7 次），再在「开发者选项」中打开 USB 调试或无线调试（无线调试用 hdc tconn <IP>:<端口> 连接）。
- 运行 hdc list targets 确认设备已连接，然后运行 hdc shell bm get -u（部分版本为 bm get --udid）读取设备 UDID，并展示给我。

第 3 步：在 AppGallery Connect 申请免费调试证书与 Profile（需要我手动操作，请逐步引导）
- 先确定我的唯一包名（bundleName），并在本地生成密钥库与证书请求：用 DevEco Studio 的 Build → Generate Key and CSR 生成 .p12 和 .csr，记录 keyAlias、密钥库密码和密钥密码。
- 引导我登录 https://developer.huawei.com/consumer/cn/service/josp/agc/index.html ：
  a) 「证书、APP ID 和 Profile」→「设备」：用上面的 UDID 注册设备；
  b) 「证书」：上传 .csr 申请「调试证书」，下载 .cer；
  c) 「APP ID」：用我的新包名创建应用；
  d) 「Profile」：选择该 APP ID、类型「调试」，绑定上面的调试证书和设备，下载 .p7b。
- 每一步需要我在网页上点击时，请暂停并等我回复「完成」后再继续。

第 4 步：修改包名、签名并安装
- .hap 本质是 zip 包。解包后把 module.json 中的 app.bundleName 和 pack.info 中的 summary.app.bundleName 从 ren.onekb.openuu 改为我的新包名（不要修改其他二进制文件）。
- 重新打包时，请用 Python zipfile 等方式保持每个条目原有的压缩方式（尤其是 libs/ 下未压缩的 .so 必须保持 STORED），输出 openuu-patched-unsigned.hap。
- 用以下命令签名（替换尖括号内容）：
  java -jar hap-sign-tool.jar sign-app -mode localSign -signAlg SHA256withECDSA -keyAlias "<keyAlias>" -keyPwd "<密钥密码>" -keystoreFile "<xxx.p12>" -keystorePwd "<密钥库密码>" -appCertFile "<xxx.cer>" -profileFile "<xxx.p7b>" -inFile openuu-patched-unsigned.hap -outFile openuu-signed.hap
- 用 hdc install -r openuu-signed.hap 安装；如果设备上已有其他签名的 OpenUU，请先 hdc uninstall <包名>。
- 安装成功后，根据 module.json 中的入口 Ability 名称运行 hdc shell aa start -a <Ability> -b <我的包名> 启动应用。

要求：
- 每一步执行前先用简单的语言说明要做什么、为什么；执行后告诉我结果。
- 遇到报错（如签名校验失败、包名与 Profile 不一致、证书与设备不匹配）请解释原因并给出修复办法。
- 不要把我的证书密码写入任何会被提交到 Git 的文件。`,
      "hero.r2": "完全免费不限速",
      "hero.r3": "支持 10 种语言",
      "hero.ver_prefix": "当前版本 ",

      "sphere.aria": "OpenUU 独特功能 3D 球体：悬停或聚焦关键字查看简介",
      "sphere.hint": "悬停查看独特功能 · 拖拽自由旋转",
      "sphere.hint_touch": "点按查看独特功能 · 左右滑动旋转",
      "sphere.more": "了解更多 ›",
      "sphere.close": "关闭简介",
      "sphere.star": "招牌独有",
      "sphere.g.window": "窗口体验",
      "sphere.g.mobile": "跨端与移动",
      "sphere.g.net": "连接与安全",
      "sphere.f1.t": "单窗口远程",
      "sphere.f1.d": "只把远端电脑上的某一个软件拉过来，按原尺寸摆在你的桌面上并排用，告别整屏缩小的黑框。",
      "sphere.f2.t": "独立程序坞图标",
      "sphere.f2.d": "远端软件在 Mac 程序坞拥有独立图标与未读角标，Cmd+Tab 直接切换；Windows 上则是独立任务栏按钮。",
      "sphere.f3.t": "多机窗口同屏",
      "sphere.f3.d": "家里 Mac、公司 Windows、Linux 主机和安卓手机的软件窗口，可以同时摆在同一块屏幕上混排使用。",
      "sphere.f4.t": "跨机拖拽文件",
      "sphere.f4.d": "从本机访达或资源管理器拖一个文件，直接丢进远端聊天窗口发送，大文件带实时进度条不卡操作。",
      "sphere.f5.t": "单软件独立声音",
      "sphere.f5.d": "只传当前这一个远端软件的 48kHz 立体声，免装虚拟声卡，远控期间还能让被控端自动静音。",
      "sphere.f6.t": "本机输入法直打",
      "sphere.f6.d": "直接用本机输入法打中文上屏，候选框跟随光标；也可一键切「直通键盘」玩游戏或用远端输入法。",
      "sphere.f7.t": "Wayland 原生单窗",
      "sphere.f7.d": "Linux 不仅开箱支持 X11 单窗抓取，还能在 Ubuntu GNOME Wayland 下实现原生单窗口与整屏远控。",
      "sphere.f8.t": "安卓 App 变窗口",
      "sphere.f8.d": "免 Root 把安卓手机里的多个 App（含微信等应用分身）同时拉成电脑上的独立窗口。",
      "sphere.f9.t": "手机自适应窗口",
      "sphere.f9.d": "手机连电脑时，电脑窗口在原物理显示器就地按手机比例适配（Snug 工作台），断开后自动无损还原。",
      "sphere.f10.t": "单指惯性滚动",
      "sphere.f10.d": "手机滑电脑网页和文档拥有原生 60/120Hz 惯性手感，滑行中轻点即停不误触，另有虚拟触控板可切。",
      "sphere.f11.t": "平板键鼠直通",
      "sphere.f11.d": "iPad 与安卓平板接上妙控键盘、蓝牙鼠标或触控板，真实悬停光标、滚轮与快捷键原生直通。",
      "sphere.f12.t": "安卓熄屏被控",
      "sphere.f12.d": "局域网内安卓手机黑着屏待机，你照样能在电脑上流畅操控手机里的 App，既省电又防旁人偷看。",
      "sphere.f13.t": "浏览器免装远控",
      "sphere.f13.d": "临时借用电脑打开网页就能远控，每个远端软件都能 1:1 弹出成独立系统窗口或置顶画中画（PiP）。",
      "sphere.f14.t": "鸿蒙原生控制",
      "sphere.f14.d": "HarmonyOS NEXT 原生覆盖鸿蒙 PC、平板、手机，无需兼容层；鸿蒙 PC 还支持独立无边框远端窗口、动态任务栏图标与文件拖出。",
      "sphere.f15.t": "五路竞速直连",
      "sphere.f15.d": "局域网、公网 IPv6、P2P 打洞、自建中继与公共中继同时竞速择优；开着 Clash / Surge 也能走局域网直连。",
      "sphere.f16.t": "白话链路体检",
      "sphere.f16.d": "卡不卡、为什么卡用大白话讲清楚，对比双端 NAT 与 IPv6，还能一键复制 AI 提示词调路由器和代理规则。",
      "sphere.f17.t": "60 帧免费不限速",
      "sphere.f17.d": "直连最高 60 帧；免费兜底中继也提速至 10 Mbps，1080p 30 帧高清流畅。没有会员档位、没有广告、不限速。",
      "sphere.f18.t": "锁屏也能远控",
      "sphere.f18.d": "Windows 可选 SYSTEM 服务，锁屏界面解锁、UAC 弹窗都能远程点；Mac 待机自动熄屏省电，远控连入即自动亮屏唤醒。",
      "sphere.f19.t": "零知识端到端加密",
      "sphere.f19.d": "TLS 1.3 加密传输加 Ed25519 挑战鉴权，密码明文绝不上网；支持输错自动封禁与信任设备免密重连。",
      "sphere.f20.t": "免注册可自建",
      "sphere.f20.d": "免注册账号装好即用；若需 100% 私有化，用 Cloudflare 免费额度或 1 核 1G 小鸡即可自建，附一键 AI 部署提示词。",


      "stage.tablist_aria": "使用效果对比",
      "stage.mode_single": "OpenUU 单窗口同屏",
      "stage.mode_single_extra": "（自动演示中）",
      "stage.mode_legacy": "传统远程桌面",
      "stage.mode_legacy_extra": "（对比痛点）",
      "stage.s0": "1. 打开 OpenUU 输入代码连接",
      "stage.s1": "2. 点选「微信」单独拉出窗口",
      "stage.s2": "3. 从公司电脑直接拖照片进群发送",
      "stage.s3": "4. 顺手勾掉本机待办",
      "stage.l0": "1. 整块大屏缩成 52%，小字模糊费眼",
      "stage.l1": "2. 上下两排程序坞重叠，极易点错",
      "stage.l2": "3. 大黑框挡住本地软件，无法对照",
      "stage.static_alt": "OpenUU 单窗口模式：远端电脑的软件窗口与本机窗口并排显示",
      "stage.static_caption": "单窗口模式：远端软件与本机软件并排使用",

      "mac.menu_file": "文件",
      "mac.menu_edit": "编辑",
      "mac.menu_view": "显示",
      "mac.menu_window": "窗口",
      "mac.menu_help": "帮助",
      "mac.connected_1": "OpenUU 已连 1 台电脑",
      "mac.connected_2": "OpenUU 已连 2 台电脑",
      "mac.clock": "11月21日 周六 14:30",

      "drag.file": "三亚海边全家福_原图.jpg",

      "pill.local": "当前电脑",
      "pill.from_home": "来自 家里电脑",
      "pill.from_office": "来自 公司电脑",

      "notes.label": "备忘录",
      "notes.title": "备忘录",
      "notes.sub_left": "iCloud · 个人备忘",
      "notes.sub_right": "已同步",
      "notes.date": "2026年11月21日 14:22",
      "notes.todo_title": "周末收尾清单",
      "notes.t1": "整理下周例会汇报提纲",
      "notes.t2": "核对公司电脑里的 11 月报销单",
      "notes.t3": "把三亚全家福原图发到家人群",
      "notes.callout": "小贴士：照片在公司电脑备份盘里，直接从右边窗口拖进中间微信就能发。",

      "ouu.win_title": "OpenUU — 远程控制",
      "ouu.brand_title": "连接远程电脑",
      "ouu.brand_sub": "输入对方电脑上的 9 位数字与密码",
      "ouu.code_label": "设备代码（家里电脑）",
      "ouu.code_ph": "例如 996 007 886",
      "demo.code": "996 007 886",
      "ouu.pwd_label": "访问密码（首次配对后自动记住）",
      "ouu.pwd_ph": "输入访问密码",
      "ouu.connect_btn": "连接设备",
      "ouu.connecting_btn": "正在连接家里电脑…",
      "ouu.foot_tip": "支持单独拉出某个软件窗口，也可进入整屏桌面",
      "ouu.connected_banner": "● 已连上：家里电脑 (Mac mini)",
      "ouu.connected_rtt": "直连 · 9 ms",
      "ouu.picker_hint": "不用开整块桌面，点选要拉过来的窗口：",
      "ouu.app_wx_ico": "微",
      "ouu.app_wx": "微信",
      "ouu.app_running": "正在运行 · 应用窗口",
      "ouu.pull_window": "单独拉出窗口",
      "ouu.app_safari_ico": "浏",
      "ouu.app_safari": "Safari 浏览器",
      "ouu.pull_short": "单独拉出",
      "ouu.app_desk_ico": "桌",
      "ouu.app_desk": "整屏远程桌面",
      "ouu.app_desk_sub": "显示完整远端屏幕",
      "ouu.enter_desk": "进入桌面",

      "wx.label": "微信 — 家里电脑",
      "wx.title": "微信",
      "wx.search": "搜索",
      "wx.ava_fam": "家",
      "wx.conv_fam": "一家人 (5)",
      "wx.preview_init": "老妈: 原图发群里",
      "wx.preview_img": "我: [图片]",
      "wx.preview_sent": "我: 刚直接拖进群里啦",
      "wx.ava_prop": "物",
      "wx.conv_prop": "管家小李",
      "wx.sub_prop": "快递放驿站啦",
      "wx.ava_ft": "传",
      "wx.conv_ft": "文件传输助手",
      "wx.sub_ft": "[图片]",
      "wx.header_fam": "相亲相爱一家人 (5)",
      "wx.ava_mom": "妈",
      "wx.msg_mom": "上次去三亚拍的全家福原图存哪啦？发群里我洗一张摆客厅～",
      "wx.ava_me": "我",
      "wx.photo_art": "三亚海边全家福",
      "wx.photo_name": "原图.jpg",
      "wx.photo_meta": "6.8 MB · 已发送",
      "wx.msg_me": "刚直接拖进群里啦，原图超清楚！",
      "wx.drop_mask": "松开即可发送至「家里电脑 · 微信」",
      "wx.typing": "直接用当前电脑输入法打字…",
      "wx.send": "发送",

      "finder.label": "访达 — 公司电脑",
      "finder.title": "资料与相册备份",
      "finder.fav": "个人收藏",
      "finder.desktop": "桌面",
      "finder.downloads": "下载",
      "finder.backup": "备份盘",
      "finder.locations": "位置",
      "finder.office_pc": "公司电脑",
      "finder.col_name": "名称",
      "finder.col_size": "大小",
      "finder.f1": "三亚海边全家福_原图.jpg",
      "finder.f2": "11月费用报销单.xlsx",
      "finder.f3": "年度品牌方案终稿.pdf",
      "finder.f4": "周一汇报演示文稿.key",
      "finder.foot_left": "共 4 项 · 可直接跨窗口拖拽",
      "finder.foot_right": "可用 412 GB",

      "legacy.active_name": "传统远程桌面客户端",
      "legacy.notes_title": "备忘录（被大黑框遮挡）",
      "legacy.notes_desc": "想一边看手头的清单、一边操作远端电脑？传统远程软件一个大窗口直接盖住大半个屏幕，只能来回最小化切换。",
      "legacy.viewer_bar": "传统远程桌面 — 正在控制：家里电脑 (3840×2160 缩至 52%)",
      "legacy.strip_fit": "适应窗口 (52%)",
      "legacy.strip_nested": "整屏桌面套桌面",
      "legacy.menubar": " 微信 文件 编辑 窗口（第二层远端菜单栏）",
      "legacy.tiny1_bar": "家人群 (5) — 画面被缩小字发虚",
      "legacy.tiny1_msg": "老妈：上次去三亚拍的全家福原图存哪啦？发群里我洗一张…",
      "legacy.tiny1_hint": "（整块 4K 屏幕挤在小窗里，字小看不清）",
      "legacy.tiny2_bar": "远端桌面杂乱窗口",
      "legacy.tiny2_msg": "所有没用的背景窗口和桌面图标全被一起传过来，无法只拿单个软件出来，也没法同时把公司电脑的文件直接拖进来。",
      "legacy.second_dock_title": "第二层远端程序坞",
      "legacy.toast_0": "整块 4K 大屏缩成 52%，小字发虚看不清",
      "legacy.toast_1": "上下两排程序坞叠在一起，极易误点",
      "legacy.toast_2": "大黑框挡住手头软件，也没法跨两台电脑拖文件",

      "dock.aria": "底部程序坞演示",
      "dock.notes": "本机：备忘录",
      "dock.wx": "来自家里电脑：微信",
      "dock.files": "来自公司电脑：访达",

      "why.h2": "远程的是软件，不是整块屏幕",
      "why.sub": "OpenUU 可以只传另一台设备上的某一个窗口，而不是它的整个桌面。",
      "win.eyebrow": "窗口独立远程",
      "win.h3": "远端窗口落在你的桌面上，就是一个真正的窗口",
      "win.desc": "想回一条家里 Mac 上的消息，或改公司电脑里的一行代码？只打开那一个软件。它按原尺寸摆在本地窗口旁边，没有第二条菜单栏，也没有第二个程序坞。需要整块屏幕时，一键切到整屏桌面。",
      "win.fig_aria": "对比：传统远程桌面窗口与 OpenUU 窗口独立远程",
      "win.old_label": "传统远程桌面",
      "win.old_cap": "整块远端屏幕装进一个框：两条菜单栏、两个程序坞，文字被缩小。",
      "win.new_label": "OpenUU",
      "win.new_cap": "只有你打开的窗口，原尺寸显示，各自有独立的程序坞图标。",
      "win.tag_local": "本机",
      "win.tag_mac": "公司 Mac",
      "win.f1_k": "macOS",
      "win.f1_h": "独立的程序坞图标",
      "win.f1_p": "每个远端软件都能用 Cmd+Tab 切换、出现在调度中心，带未读角标，通知点一下就能打开。",
      "win.f2_k": "Windows",
      "win.f2_h": "独立的任务栏按钮",
      "win.f2_p": "每个远端软件使用独立的 AppUserModelID，不会和 OpenUU 合并成一组。",
      "win.f3_k": "浏览器",
      "win.f3_h": "弹出窗口与画中画",
      "win.f3_p": "在网页版里，任意软件都能弹出成独立的系统窗口，尺寸与远端窗口 1:1 一致；也可以用画中画置顶。",
      "win.f4_k": "输入",
      "win.f4_h": "拖边缩放，本机打字",
      "win.f4_p": "拖动窗口边缘，远端窗口实时跟着改尺寸；打字用的是你本机的输入法。",
      "win.f5_k": "文件",
      "win.f5_h": "跨机器拖文件",
      "win.f5_p": "从公司 Mac 的访达里拖一个文件，直接丢进家里 Mac 上的聊天软件。",
      "win.f6_k": "工作区",
      "win.f6_h": "多台设备，一块屏幕",
      "win.f6_p": "同时连接多台 Mac、Windows 电脑、Linux 电脑和安卓设备（含安卓多窗口应用），像本地窗口一样随意摆放。",
      "why.c1_h3": "声音、剪贴板、快捷键",
      "why.c1_p": "单个软件或整屏 48 kHz 立体声，无需虚拟声卡，可选远控时被控端静音。剪贴板文字和图片双向同步，Mac 与 Windows 之间自动映射 Ctrl 与 ⌘。",
      "why.c2_h3": "免费、60 FPS、直连",
      "why.c2_p": "H.264 / HEVC 硬件编解码最高 60 FPS，没有付费档位，没有广告。局域网、公网 IPv6 与 P2P 同时竞速，都不通时才走加密中继；开着 Clash / Surge 的 TUN 模式也能直连局域网。",
      "why.c3_h3": "端到端加密",
      "why.c3_p": "TLS 1.3 + Ed25519 信道绑定鉴权，零知识密码证明（浏览器里走 WebRTC DTLS）。连续输错密码会被临时封禁；信任设备白名单和可选虚拟副屏保护被控端隐私。",
      "why.c4_h3": "看得懂的链路检测",
      "why.c4_p": "不打断当前会话，用白话说明走的是直连还是中继、卡顿和模糊的原因。双端对比 NAT 类型与公网 IPv6，一键复制 AI 提示词，用来调路由器 IPv6 / UPnP，或给 Clash、Mihomo、Surge、Sing-box、v2rayN 加直连与 Fake-IP 绕过规则。",
      "why.c5_h3": "6 项侧栏的桌面工作台",
      "why.c5_p": "Mac 与 Windows 侧栏分为日常使用（远程控制、设备列表、链路检测）和配置管理（安全与权限、网络与日志、设置）两组，支持开机自启，以及启动后自动开启被控。Linux 版同样内置远程控制、设备列表与链路检测。",
      "why.c6_h3": "Windows 锁屏也能远控",
      "why.c6_p": "可选安装 SYSTEM 后台服务：开机即可被连接，Win+L 锁屏时远程唤醒并输入密码或 PIN，UAC 提权弹窗也能直接点。",

      "mob.h3": "用手机操作电脑，窗口自动适配手机屏幕",
      "mob.desc": "iPhone、iPad、安卓和手机浏览器默认使用 Snug 风格触控工作台：电脑上的窗口在原来的显示器上就地按手机比例调整，断开后自动还原。坐在电脑前，也能把安卓手机的 App 拉成桌面上的独立窗口。",
      "mob.p1": "<strong>就地适配，不挪窗口：</strong>Mac 与 Windows 被控端在原物理屏上调整窗口尺寸，绝不移到虚拟屏；切窗、断开或异常退出后自动还原原尺寸与字号",
      "mob.p2": "<strong>分层导航：</strong>竖屏顶部 40pt 窗口胶囊（点开切换面板、左右轻扫切窗），底部 44pt 拇指 Dock 放键盘、右键和手势切换；平板使用三段式导航栏",
      "mob.p3": "<strong>应用资源库：</strong>「运行中」按最近使用排序并管理每个窗口，「全部应用」直接启动已安装软件，支持拼音与首字母搜索（wx → 微信）",
      "mob.p4": "<strong>安卓免 Root 被控：</strong>在电脑上点击、拖拽、滚动、用本机输入法打字，多个手机 App 可同时拉成独立窗口",
      "mob.pad_aria": "手机与平板横屏操控示意",
      "mob.tab1": "公司方案.docx",
      "mob.tab2": "聊天窗口",
      "mob.online": "● 已连接",
      "mob.gest_title": "窗口布局 × 触控手势，自由组合",
      "mob.gest_desc": "窗口布局和触控方式分开设置，会话中随时切换。",
      "mob.g1": "Snug 自适应窗口",
      "mob.g2": "单指滚动 · 60/120 Hz",
      "mob.g3": "虚拟触控板",
      "mob.g4": "直接触控",

      "web.eyebrow": "OpenUU Web · WASM + WebRTC P2P",
      "web.h2": "不装软件，打开浏览器就能远控",
      "web.sub": "在任意电脑的浏览器里输入 9 位设备代码，连上家里或公司已安装 OpenUU 的电脑。",
      "web.f1_h": "控制端免安装",
      "web.f1_p": "借用的电脑、公司受管理的电脑或 ChromeOS 都能用，关闭标签页即断开。",
      "web.f2_h": "WebRTC 点对点直连",
      "web.f2_p": "局域网、IPv6 和大多数家庭宽带下直接点对点传输，不占中继流量；无法直连时自动回退加密中继。",
      "web.f3_h": "独立窗口与 PWA",
      "web.f3_p": "每个远端软件都能弹出为独立窗口，支持置顶画中画（Document PiP），Chrome / Edge 可安装为桌面应用。",
      "web.cta": "在浏览器中打开 →",
      "web.req": "推荐 Chrome / Edge 116+",
      "web.note": "控制端免安装，被控电脑需安装 OpenUU。",
      "web.mock_aria": "OpenUU Web 工作台与弹出窗口示意",
      "web.mock_host": "家里电脑",
      "web.mock_full": "完整桌面",
      "web.mock_apps": "窗口",

      "how.h2": "怎么用？三步就连上",
      "how.sub": "不用注册繁琐的账号，两台设备装好软件就能直接配对。",
      "how.s1_h3": "在被控设备上开启「允许控制」",
      "how.s1_p": "在你想远程访问的那台 Mac、Windows 电脑、Linux 电脑或安卓手机上打开 OpenUU，点一下开启被控，屏幕上会自动显示本机的 <strong>9 位数字代码</strong>和访问密码。",
      "how.s2_h3": "在另一台设备上输入代码",
      "how.s2_p": "打开你手头的另一台 Windows、Mac、Linux 电脑、手机或平板：如果连着同一个 Wi-Fi，直接点列表里出现的电脑名字；如果出门在外，输入那 9 位数字和密码即可。",
      "how.s3_h3": "挑选窗口或进入桌面",
      "how.s3_p": "连上之后，想单独拉哪个软件出来用就点哪个，也可以一键进入完整桌面。第一次连过之后会自动存好，以后点一下直接秒连。",

      "dl.h2": "免费下载 OpenUU",
      "dl.sub_prefix": "系统已自动为你标出适合当前设备的安装包（最新版本 ",
      "dl.sub_suffix": "，全部原生客户端均内置 10 种语言）。",
      "dl.rec": "适合当前设备",
      "dl.mac_title": "Mac 电脑版",
      "dl.mac_desc": "既能控制别的 Mac / Windows / Linux 电脑，也能让别的设备连回来。提供 Apple Silicon与 Intel 芯片两个版本（macOS 14 及以上）。",
      "dl.mac_btn": "下载 Mac 版 (.dmg)",
      "dl.mac_intel": "Intel 芯片版 (.dmg) ›",
      "dl.win_title": "Windows 电脑版",
      "dl.win_desc": "既能控制别的 Mac / Windows / Linux 电脑，也能让别的设备连回来。可选 SYSTEM 后台服务，锁屏和 UAC 弹窗也能远控。提供安装版与便携版，适合 Windows 10 / 11（64 位）。",
      "dl.win_btn": "下载安装版 (.exe)",
      "dl.win_zip": "免安装便携版 (.zip) ›",
      "dl.linux_title": "Linux 电脑版",
      "dl.linux_desc": "原生支持 X11 与 GNOME Wayland 控制端及被控端（单窗口与整屏桌面）。适合 Ubuntu 24.04+、Debian、Linux Mint 22.3+ 等发行版（x86_64 / ARM64）。",
      "dl.linux_btn": "下载安装包 (.deb)",
      "dl.linux_tar": "便携版 (.tar.gz) ›",
      "dl.linux_arm64": "ARM64 (.deb) ›",
      "dl.win_fallback": "当前提供 {ver}，{latest} Windows 版即将上传",
      "dl.and_title": "安卓手机 / 平板",
      "dl.and_desc": "可远控电脑与其他手机，也能作为被控端：「基础整屏」模式即开即用，「多窗口增强模式」可在电脑上同时拉出多个独立手机 App 窗口（Android 8.0+）。",
      "dl.and_btn": "下载安卓版 (.apk)",
      "dl.ios_title": "iPhone / iPad",
      "dl.ios_desc": "用 iPhone 或 iPad 远程控制你的 Mac、Windows 或 Linux 电脑。提供未签名安装包（.ipa），可用 AltStore / SideStore / Sideloadly 等工具自行安装。",
      "dl.ios_warn": "OpenUU <strong>从未上架过 App Store</strong>，商店里的任何同名应用都是仿冒，请勿下载或付费。",
      "dl.ios_btn": "下载安装包 (.ipa)",
      "dl.web_title": "浏览器 / 网页版",
      "dl.web_desc": "免安装控制端，在 Chrome、Edge、Safari 26+、Firefox 中直接连接远端电脑。Chrome / Edge 116+ 可安装为 PWA 并弹出独立窗口。",
      "dl.web_btn": "在浏览器中打开 →",
      "dl.web_zip": "自托管静态包 (.zip) ›",
      "dl.mirror.label": "下载线路",
      "dl.mirror.testing": "正在测速，为你挑选最快的下载线路…",
      "dl.mirror.auto": "已自动选择最快线路 {name} · {ms} ms",
      "dl.mirror.manual": "当前使用 {name} 线路下载",
      "dl.mirror.failed": "线路测速未完成，暂时使用 {name} 下载",
      "dl.mirror.fastest": "最快",
      "dl.mirror.unreachable": "不可用",
      "dl.mirror.untested": "未测速",
      "dl.mirror.ms": "{ms} ms",
      "dl.mirror.retest": "重新测速",
      "dl.mirror.retest_title": "重新测试所有下载线路",
      "dl.sub_q": "需要查看历史版本、SHA-256 校验值或自行编译？",
      "dl.sub_rel": "GitHub Releases 全部版本 ›",

      "faq.h2": "常见问题",
      "faq.q1": "Mac / Windows 第一次打开弹出系统安全提醒怎么办？",
      "faq.a1_intro": "这是因为 OpenUU 是个人免费开源作品（全部源码公开），暂时没有每年付费购买苹果或微软的商业签名证书，属于系统的正常首次提醒。<br /><strong>Windows 电脑：</strong>双击运行安装版 <code>OpenUU-*-Setup.exe</code>（或解压便携版双击 <code>OpenUU.exe</code>），若弹出蓝色 SmartScreen 窗口，点击<strong>「更多信息」→「仍要运行」</strong>即可（若需远控以管理员权限运行的软件窗口，可在设置内一键以管理员身份重启）。<br /><strong>Mac 电脑（方式一）：</strong>在弹窗点「完成」，然后打开<strong>「系统设置 → 隐私与安全性」</strong>，滑到最底部点<strong>「仍要打开」</strong>。<br /><strong>Mac 电脑（方式二，最快）：</strong>把 OpenUU 拖进「应用程序」文件夹后，打开「终端」粘贴下面这行命令回车：",
      "faq.copy_cmd": "复制命令",
      "faq.copied": "已复制",
      "faq.q2": "安卓手机怎么开启被控？能不能把多个手机 App 和微信分身拉成独立窗口？",
      "faq.a2": "安卓被控端有<strong>两种模式</strong>，都不需要数据线或额外辅助工具：<ul class=\"faq-list\"><li><strong>基础整屏模式（即开即用）：</strong>开启「OpenUU 远程触控服务」后点「开启被控」，在电脑上查看并操控整台手机屏幕。</li><li><strong>多窗口增强模式（推荐）：</strong>在首页切到「多窗口增强模式」，通过 Android 11+ 的「无线调试」在通知栏输入一次 6 位配对码即可激活（手机重启前有效；已 Root 设备可一键激活）。</li><li><strong>激活后：</strong>不再需要录屏弹窗和无障碍授权，可在 Mac / Windows 上同时把多个手机 App 拉成独立窗口；「微信」与「微信 (分身)」会拆成两个独立图标直接打开。</li></ul>",
      "faq.q3": "真的完全免费吗？以后会不会限速或收费？",
      "faq.a3": "完全免费，没有会员分级，也不会人为限制画面清晰度和帧率。网络条件允许时，两台设备会直接点对点传输。全部源代码公开，任何人都可以审查。",
      "faq.q4": "远程连接安全吗？别人会不会猜中我的 9 位数字连进来？",
      "faq.a4": "连接需要同时知道 9 位设备代码和访问密码；密码以零知识证明方式校验，不会明文传输，连续输错会自动临时封禁。原生客户端之间使用 TLS 1.3 + Ed25519 信道绑定鉴权加密，网页版的 WebRTC 直连使用 DTLS 加密。走中继时，中继服务器只转发密文，看不到你的屏幕内容。",
      "faq.q5": "进阶选项：我想自己搭建专属私有服务器，或者查看开源代码？",
      "faq.a5_intro": "OpenUU 默认装好就能跨网使用，普通用户不需要任何配置。如果你希望 100% 私有化部署，可以参考仓库中的 <code>deploy/</code> 目录，或复制下方提示词交给 AI 编程助手自动部署：",
      "faq.copy_prompt": "复制一键部署提示词",
      "faq.q6": "怎么切换稳定版和测试版（Beta）更新通道？",
      "faq.a6": "在 Mac、Windows、Linux、安卓或 iPhone / iPad 客户端的「设置 → 更新通道」中选择「稳定版（推荐）」或「测试版（Beta）」。测试版会更早收到新功能，版本号旁显示橙色 <strong>BETA</strong> 标记；切回稳定版后，下一个正式版发布时会照常提示升级。本页下载的都是稳定版。",
      "faq.q7": "网页版需要什么浏览器？能不能跳过系统安全提示？",
      "faq.a7": "网页版（<code>/web/</code>）是免安装的控制端，支持新版 Chrome、Edge、Safari 26+ 和 Firefox；Chrome / Edge 116+ 还支持置顶画中画和安装为 PWA。如果你只想控制别的电脑，又不想处理 macOS / Windows 的首次安全提示，直接用网页版即可。被控的那台电脑仍需安装 OpenUU。也可以下载 <code>Web-Client.zip</code> 部署到自己的服务器。",

      "oss.title": "开源不易，去 GitHub 点颗 Star 支持一下？",
      "oss.desc": "OpenUU 免费开源，没有广告，支持 Mac、Windows、Linux、iPhone / iPad、安卓与浏览器网页版。可以在 GitHub 查看源码、点 Star 关注更新，或在 Issues 反馈问题。",
      "oss.star_btn": "前往 GitHub 点 Star",
      "oss.issue_btn": "提建议 / 反馈问题",

      "notice.strip_aria": "官方渠道与防骗声明",
      "notice.strip": "OpenUU <strong>从未上架苹果 App Store</strong>，商店内同名应用均非官方，谨防上当受骗",
      "notice.strip_cta": "认准官方渠道 ›",
      "notice.title": "官方渠道与防骗声明",
      "notice.sub": "请只通过以下渠道获取 OpenUU 及相关信息，保护好你的设备与财产安全。",
      "notice.alert": "OpenUU <strong>并未在苹果 App Store 上架过</strong>，谨防上当受骗。除下列官方渠道外，其他任何网站、应用、账号或群组均与本项目无关。",
      "notice.repo_label": "开源地址",
      "notice.site_label": "唯一官网",
      "notice.contact_label": "唯一联络方式",
      "notice.contact_hint": "仅支持 GitHub Issues，其他自称官方的联系方式均不可信",
      "notice.group_label": "官方群组",
      "notice.group_desc": "仅在官网下载的电脑客户端内，通过<strong>「加入群聊」</strong>入口获取；只有在那里看到的群和群主才是真实的。",
      "notice.issue_label": "官方声明",
      "notice.issue_link": "GitHub 置顶公告 #66 ↗",

      "footer.tagline": "OpenUU · 免费开源的远程控制工具",
      "footer.gh": "开源主页 (GitHub)",
      "footer.releases": "历史版本下载",
      "footer.issues": "意见反馈",
      "footer.notice": "官方渠道与防骗声明",
      "footer.privacy": "隐私政策",
      "footer.health": "正在检测服务状态",
      "footer.health_ok": "服务正常",
      "footer.health_ok_title": "连接服务在线 · 响应 {ms} ms",
      "footer.health_down": "服务状态未知",
      "footer.health_down_title": "暂时无法访问连接服务（/health）",

      "self_host_prompt": `请帮我部署一套私有的 OpenUU 跨网寻址（Coord）与打洞中继（Relay）服务器。
开源仓库地址：https://github.com/onekb/OpenUU （请先拉取或阅读仓库下的 deploy/ 目录与 README.md）。

部署要求：
1. 云服务器方案请参考 \`deploy/docker-compose.yml\`、\`deploy/Dockerfile.coord\` 与 \`deploy/Caddyfile\`；零暴露公网 IP 方案请参考 \`deploy/cloudflare-worker\` 与 \`deploy/cloudflare-relay-worker\`（Cloudflare Workers + D1 + Tunnel）。
2. 先向我确认服务器 SSH 信息与解析好的 Coord / Relay 二级域名（或是否采用纯 IP 自签证书 / Cloudflare 方案）。
3. 自动完成容器构建启动、HTTPS 证书签发、端口放行（TCP 80/443，UDP 443/3478/7842）及中继鉴权 Bearer Token 配置，并验证 \`/health\` 接口返回正常。
4. 部署完成后，直接输出需要填入 OpenUU「网络与日志」页面的三项配置：设备码寻址 (Coord URL)、打洞与中继 (Relay URL)、中继鉴权 Token。`
    },

    "zh-Hant": {
      "html.lang": "zh-TW",
      "page.title": "OpenUU — 把另一台電腦上的軟體，直接拉到眼前用",
      "page.desc": "OpenUU 是免費開源的遠端控制工具。除了完整遠端桌面，還能把家裡或公司電腦上的單個軟體視窗拉到目前螢幕並排使用，也能在電腦上遠端操控 Android 手機。支援 Mac、Windows、Linux、Android、iPhone / iPad，以及免安裝的瀏覽器網頁版。",
      "og.title": "OpenUU — 把另一台電腦或手機，直接拉到眼前用",
      "og.desc": "免費開源的遠端控制軟體：把遠端 Mac / Windows / Linux 電腦的單個軟體視窗拉到目前螢幕並排使用，免 Root 操控 Android 手機。支援 Mac、Windows、Linux、Android、iPhone / iPad 與瀏覽器網頁版。",

      "nav.aria": "頁面導覽",
      "nav.why": "好在哪",
      "nav.how": "怎麼用",
      "nav.download": "免費下載",
      "nav.faq": "常見問題",
      "nav.gh_aria": "前往 GitHub 開源倉庫",
      "nav.download_btn": "下載",
      "nav.web": "網頁版",
      "nav.web_title": "在瀏覽器中開啟 OpenUU Web 控制端",
      "lang.aria": "切換語言",
      "lang.label": "繁體中文",
      "lang.short": "繁",

      "hero.announce": "全新 · 鴻蒙 NEXT 原生控制端開放公測（PC / 平板 / 手機）›",
      "tail.title": "Tailscale 獨立外掛程式",
      "tail.system": "已在電腦上登入 Tailscale？開啟 OpenUU「設定 → Tailscale」，選擇「系統用戶端」即可，無需安裝外掛程式。",
      "tail.install": "也可以在設定直接下載安裝獨立外掛程式。若下載較慢，請依系統與晶片選擇與 OpenUU 版本相符的檔案，在設定點選「從檔案安裝」，選擇「獨立外掛程式」並在 Tailscale 官網登入。",
      "tail.mirrors": "切換下載來源",
      "tail.link": "Tailscale 接入與下載",
      "hero.h1": "把另一台電腦上的軟體，<br />直接拉到眼前用。",
      "hero.sub": "免費開源的遠端控制。只把遠端電腦的<strong>某一個視窗</strong>拉到本機並排用，也能在電腦上操控 <strong>Android 手機</strong>。",
      "hero.dl.macos": "免費下載 Mac 版",
      "hero.dl.windows": "免費下載 Windows 版",
      "hero.dl.linux": "免費下載 Linux 版",
      "hero.dl.android": "免費下載 Android 版",
      "hero.dl.ios": "下載 iPhone / iPad 版",
      "hero.dl.web": "在瀏覽器中開啟 OpenUU",
      "hero.web_btn": "在瀏覽器中開啟 →",
      "hero.caption": "網頁版免安裝即用，被控電腦需安裝 OpenUU。",
      "hero.more.desktop": "查看全部平台與手機版 ›",
      "hero.more.mobile": "查看 Mac / Windows / Linux 電腦版 ›",
      "hero.more.web": "下載原生用戶端 ›",
      "hero.r1": "Mac · Windows · Linux · iOS · Android · 鴻蒙 · 網頁版",
      "plat.aria": "支援的平台",
      "plat.android": "Android",
      "plat.harmony": "鴻蒙 NEXT",
      "plat.web": "網頁版",
      "plat.new": "新",
      "hero.dl.harmonyos": "加入鴻蒙版公測",
      "hero.more.harmonyos": "查看鴻蒙版 3 種安裝方式 ›",
      "dl.hm_title": "鴻蒙 PC / 平板 / 手機",
      "dl.hm_desc": "HarmonyOS NEXT 原生控制端，遠端控制 Mac、Windows、Linux 電腦。華為應用市場公測中，也可掃碼或下載未簽名 .hap 安裝。",
      "dl.hm_btn": "加入華為應用市場公測 ↗",
      "dl.hm_more": "查看全部 3 種安裝方式 ›",
      "hm.eyebrow": "HarmonyOS NEXT · 原生控制端",
      "hm.h3": "鴻蒙 PC / 平板 / 手機，三種方式任選安裝",
      "hm.sub": "原生鴻蒙控制端，隨時遠端控制家裡或公司的 Mac、Windows、Linux 電腦。推薦透過華為應用市場公測安裝。",
      "hm.dev_pc": "鴻蒙 PC",
      "hm.dev_tablet": "平板",
      "hm.dev_phone": "手機",
      "hm.o1_tag": "方案一 · 推薦",
      "hm.o1_h": "華為應用市場公開測試",
      "hm.o1_p": "鴻蒙 PC / 平板 / 手機點擊即直達 AppGallery 公測頁，免開發者模式一鍵安裝（正式上架版審核中）。",
      "hm.o1_btn": "開啟 AppGallery 公測頁",
      "hm.o1_note": "邀請連結直達 · 無需開發者模式",
      "hm.o2_tag": "方案二 · 掃碼",
      "hm.o2_h": "掃碼加入公測",
      "hm.o2_p": "用鴻蒙手機或平板的相機 / 掃一掃辨識下方 QR 碼，即可開啟同一公測頁。",
      "hm.o2_title": "已在手機上瀏覽？點 QR 碼直接開啟公測頁",
      "hm.o2_alt": "OpenUU 鴻蒙版華為應用市場公測 QR 碼",
      "hm.o2_note": "已在手機上瀏覽？直接點 QR 碼也能開啟",
      "hm.o3_tag": "方案三 · 開發者 / 極客",
      "hm.o3_h": "未簽名 .hap 自簽套件",
      "hm.o3_p": "無受限 ACL 權限，支援使用自己的華為開發者除錯憑證修改套件名稱後自簽安裝。",
      "hm.o3_btn": "下載未簽名 .hap",
      "hm.o3_ai_btn": "複製 AI 自簽 Prompt",
      "hm.o3_ai_copied": "已複製 ✓",
      "hm.o3_ai_hint": "貼給 Claude Code / Cursor / Antigravity / Trae，讓 AI 自動幫你在鴻蒙裝置完成自簽名安裝",
      "hm.o3_ai_peek": "查看 Prompt 內容",
      "hm.modal_title": "AI 自簽名安裝 Prompt",
      "hm.modal_close": "關閉",
      "hm.modal_copy": "一鍵複製 Prompt",
      "hm.modal_works": "適用於",
      "hm.modal_foot": "貼到任何 AI 程式開發工具即可自動執行",
      "hm.modal_stats": "{lines} 行 · {chars} 字",
      "hm.modal_view": "顯示方式",
      "hm.modal_view_rich": "排版",
      "hm.modal_view_raw": "純文字",
      "hm.verify": "官方鴻蒙應用標識：套件名 <code>ren.onekb.openuu</code> · 華為 AppGallery APP ID <code>6917624071734714463</code> · 官方支援信箱 <a href=\"mailto:1@1kb.ren\">1@1kb.ren</a>",
      "hm_sign_prompt": `你是我的鴻蒙（HarmonyOS NEXT）開發助手。請一步步幫我把 OpenUU 的未簽名安裝包自簽名，並安裝到我已連接的鴻蒙裝置（PC / 平板 / 手機）上。

背景資訊：
- 安裝包：OpenUU-v1.12.1-HarmonyOS-unsigned-arm64.hap（arm64，約 26 MB）
- 下載網址：https://openuu.1kb.ren/v1/r2/v1.12.1/OpenUU-v1.12.1-HarmonyOS-unsigned-arm64.hap（如果本機還沒有，請先用 curl 下載到目前目錄）
- 專案原始碼：https://github.com/onekb/OpenUU
- 原套件名稱 ren.onekb.openuu 已被官方註冊，我必須換成自己的唯一套件名稱（例如 com.<我的名字>.openuu）。OpenUU 只使用一般系統權限，沒有任何受限 ACL 權限，所以用免費的除錯憑證即可安裝。

請依以下步驟執行：

第 1 步：檢查本機環境
- 檢查是否已安裝 DevEco Studio（或 HarmonyOS Command Line Tools），找出 hap-sign-tool.jar 和 hdc 的實際路徑（通常位於 sdk/default/openharmony/toolchains/ 及其 lib/ 子目錄；macOS 一般在 /Applications/DevEco-Studio.app/Contents/sdk/ 下）。
- 檢查 java（JDK 17+）是否可用。
- 缺少任何一項，請告訴我下載網址和安裝方式，並把 hdc 加入 PATH。

第 2 步：連接裝置並讀取 UDID
- 引導我在裝置上開啟開發人員模式（設定 → 關於本機 → 連續點擊「軟體版本」7 次），再到「開發人員選項」開啟 USB 偵錯或無線偵錯（無線偵錯用 hdc tconn <IP>:<連接埠> 連線）。
- 執行 hdc list targets 確認裝置已連線，然後執行 hdc shell bm get -u（部分版本為 bm get --udid）讀取裝置 UDID，並顯示給我。

第 3 步：在 AppGallery Connect 申請免費除錯憑證與 Profile（需要我手動操作，請逐步引導）
- 先確定我的唯一套件名稱（bundleName），並在本機產生金鑰庫與憑證請求：用 DevEco Studio 的 Build → Generate Key and CSR 產生 .p12 和 .csr，記下 keyAlias、金鑰庫密碼和金鑰密碼。
- 引導我登入 https://developer.huawei.com/consumer/cn/service/josp/agc/index.html ：
  a) 「憑證、APP ID 和 Profile」→「裝置」：用上面的 UDID 註冊裝置；
  b) 「憑證」：上傳 .csr 申請「除錯憑證」，下載 .cer；
  c) 「APP ID」：用我的新套件名稱建立應用程式；
  d) 「Profile」：選擇該 APP ID、類型「除錯」，綁定上面的除錯憑證和裝置，下載 .p7b。
- 每一步需要我在網頁上點擊時，請暫停並等我回覆「完成」後再繼續。

第 4 步：修改套件名稱、簽名並安裝
- .hap 本質上是 zip 檔。解開後把 module.json 中的 app.bundleName 和 pack.info 中的 summary.app.bundleName 從 ren.onekb.openuu 改為我的新套件名稱（不要修改其他二進位檔案）。
- 重新打包時，請用 Python zipfile 等方式保留每個項目原本的壓縮方式（尤其是 libs/ 下未壓縮的 .so 必須維持 STORED），輸出 openuu-patched-unsigned.hap。
- 用以下指令簽名（替換尖括號內容）：
  java -jar hap-sign-tool.jar sign-app -mode localSign -signAlg SHA256withECDSA -keyAlias "<keyAlias>" -keyPwd "<金鑰密碼>" -keystoreFile "<xxx.p12>" -keystorePwd "<金鑰庫密碼>" -appCertFile "<xxx.cer>" -profileFile "<xxx.p7b>" -inFile openuu-patched-unsigned.hap -outFile openuu-signed.hap
- 用 hdc install -r openuu-signed.hap 安裝；如果裝置上已有其他簽名的 OpenUU，請先 hdc uninstall <套件名稱>。
- 安裝成功後，依 module.json 中的入口 Ability 名稱執行 hdc shell aa start -a <Ability> -b <我的套件名稱> 啟動應用程式。

要求：
- 每一步執行前先用淺白的語言說明要做什麼、為什麼；執行後告訴我結果。
- 遇到錯誤（如簽名驗證失敗、套件名稱與 Profile 不一致、憑證與裝置不符）請解釋原因並提供修復方法。
- 不要把我的憑證密碼寫入任何會被提交到 Git 的檔案。`,
      "hero.r2": "完全免費不限速",
      "hero.r3": "支援 10 種語言",
      "hero.ver_prefix": "目前版本 ",

      "sphere.aria": "OpenUU 獨特功能 3D 球體：懸停或聚焦關鍵字查看簡介",
      "sphere.hint": "懸停查看獨特功能 · 拖曳自由旋轉",
      "sphere.hint_touch": "輕點查看獨特功能 · 左右滑動旋轉",
      "sphere.more": "了解更多 ›",
      "sphere.close": "關閉簡介",
      "sphere.star": "招牌獨有",
      "sphere.g.window": "視窗體驗",
      "sphere.g.mobile": "跨裝置與行動",
      "sphere.g.net": "連線與安全",
      "sphere.f1.t": "單視窗遠端",
      "sphere.f1.d": "只把遠端電腦上的某一個軟體拉過來，按原尺寸擺在你的桌面上並排用，告別整個畫面縮小的黑框。",
      "sphere.f2.t": "獨立 Dock 圖示",
      "sphere.f2.d": "遠端軟體在 Mac Dock 擁有獨立圖示與未讀標記，Cmd+Tab 直接切換；Windows 上則是獨立工作列按鈕。",
      "sphere.f3.t": "多機視窗同螢幕",
      "sphere.f3.d": "家裡的 Mac、公司的 Windows、Linux 主機和 Android 手機的軟體視窗，可以同時擺在同一個螢幕上混排使用。",
      "sphere.f4.t": "跨機拖曳檔案",
      "sphere.f4.d": "從本機 Finder 或檔案總管拖一個檔案，直接丟進遠端聊天視窗傳送，大檔案附即時進度條，不卡操作。",
      "sphere.f5.t": "單軟體獨立聲音",
      "sphere.f5.d": "只傳目前這一個遠端軟體的 48kHz 立體聲，免裝虛擬音效卡，遠端控制期間還能讓被控端自動靜音。",
      "sphere.f6.t": "本機輸入法直打",
      "sphere.f6.d": "直接用本機輸入法打中文上屏，候選框跟隨游標；也可一鍵切換「直通鍵盤」玩遊戲或用遠端輸入法。",
      "sphere.f7.t": "Wayland 原生單視窗",
      "sphere.f7.d": "Linux 不僅開箱支援 X11 單視窗擷取，還能在 Ubuntu GNOME Wayland 下實現原生單視窗與全螢幕遠端控制。",
      "sphere.f8.t": "Android App 變視窗",
      "sphere.f8.d": "免 Root 把 Android 手機裡的多個 App（含微信等應用程式分身）同時拉成電腦上的獨立視窗。",
      "sphere.f9.t": "手機自適應視窗",
      "sphere.f9.d": "手機連上電腦時，電腦視窗在原實體螢幕就地依手機比例調整（Snug 工作台），中斷連線後自動無損還原。",
      "sphere.f10.t": "單指慣性捲動",
      "sphere.f10.d": "用手機滑電腦網頁和文件擁有原生 60/120Hz 慣性手感，滑行中輕點即停不誤觸，另有虛擬觸控板可切換。",
      "sphere.f11.t": "平板鍵鼠直通",
      "sphere.f11.d": "iPad 與 Android 平板接上巧控鍵盤、藍牙滑鼠或觸控板，真實懸停游標、滾輪與快捷鍵原生直通。",
      "sphere.f12.t": "Android 熄屏被控",
      "sphere.f12.d": "區域網路內的 Android 手機黑著螢幕待機，你照樣能在電腦上流暢操控手機裡的 App，既省電又防旁人偷看。",
      "sphere.f13.t": "瀏覽器免裝遠端",
      "sphere.f13.d": "臨時借用電腦打開網頁就能遠端控制，每個遠端軟體都能 1:1 彈出成獨立系統視窗或置頂子母畫面（PiP）。",
      "sphere.f14.t": "鴻蒙原生控制",
      "sphere.f14.d": "HarmonyOS NEXT 原生涵蓋鴻蒙 PC、平板、手機，無需相容層；鴻蒙 PC 還支援獨立無邊框遠端視窗、動態工作列圖示與檔案拖出。",
      "sphere.f15.t": "五路競速直連",
      "sphere.f15.d": "區域網路、公網 IPv6、P2P 打洞、自建中繼與公共中繼同時競速擇優；開著 Clash / Surge 也能走區域網路直連。",
      "sphere.f16.t": "白話連線健檢",
      "sphere.f16.d": "卡不卡、為什麼卡用白話講清楚，對比雙端 NAT 與 IPv6，還能一鍵複製 AI 提示詞調整路由器和代理規則。",
      "sphere.f17.t": "60 幀免費不限速",
      "sphere.f17.d": "直連最高 60 幀；免費備援中繼也提速至 10 Mbps，1080p 30 幀高畫質流暢。沒有會員方案、沒有廣告、不限速。",
      "sphere.f18.t": "鎖定畫面也能遠端",
      "sphere.f18.d": "Windows 可選 SYSTEM 服務，鎖定畫面解鎖、UAC 彈窗都能遠端點選；Mac 待機自動關閉螢幕省電，遠端連入即自動亮屏喚醒。",
      "sphere.f19.t": "零知識端對端加密",
      "sphere.f19.d": "TLS 1.3 加密傳輸加 Ed25519 挑戰驗證，密碼明文絕不上網；支援輸錯自動封鎖與信任裝置免密碼重新連線。",
      "sphere.f20.t": "免註冊可自架",
      "sphere.f20.d": "免註冊帳號裝好即用；若需 100% 私有化，用 Cloudflare 免費額度或 1 核 1G 小主機即可自架，附一鍵 AI 部署提示詞。",


      "stage.tablist_aria": "使用效果對比",
      "stage.mode_single": "OpenUU 單視窗同螢幕",
      "stage.mode_single_extra": "（自動示範中）",
      "stage.mode_legacy": "傳統遠端桌面",
      "stage.mode_legacy_extra": "（對比痛點）",
      "stage.s0": "1. 開啟 OpenUU 輸入代碼連線",
      "stage.s1": "2. 點選「LINE」單獨拉出視窗",
      "stage.s2": "3. 從公司電腦直接拖曳照片進群傳送",
      "stage.s3": "4. 順手勾掉本機待辦",
      "stage.l0": "1. 整塊大螢幕縮成 52%，小字模糊費眼",
      "stage.l1": "2. 上下兩排 Dock 重疊，極易誤點",
      "stage.l2": "3. 大黑框擋住本機軟體，無法對照",
      "stage.static_alt": "OpenUU 單視窗模式：遠端電腦的軟體視窗與本機視窗並排顯示",
      "stage.static_caption": "單視窗模式：遠端軟體與本機軟體並排使用",

      "mac.menu_file": "檔案",
      "mac.menu_edit": "編輯",
      "mac.menu_view": "顯示方式",
      "mac.menu_window": "視窗",
      "mac.menu_help": "輔助說明",
      "mac.connected_1": "OpenUU 已連 1 台電腦",
      "mac.connected_2": "OpenUU 已連 2 台電腦",
      "mac.clock": "11月21日 週六 14:30",

      "drag.file": "海邊全家福_原圖.jpg",

      "pill.local": "目前電腦",
      "pill.from_home": "來自 家裡電腦",
      "pill.from_office": "來自 公司電腦",

      "notes.label": "備忘錄",
      "notes.title": "備忘錄",
      "notes.sub_left": "iCloud · 個人備忘",
      "notes.sub_right": "已同步",
      "notes.date": "2026年11月21日 14:22",
      "notes.todo_title": "週末收尾清單",
      "notes.t1": "整理下週例會簡報大綱",
      "notes.t2": "核對公司電腦裡的 11 月報銷單",
      "notes.t3": "把全家福原圖傳到家人群組",
      "notes.callout": "小提示：照片在公司電腦備份碟裡，直接從右邊視窗拖進中間聊天室就能傳送。",

      "ouu.win_title": "OpenUU — 遠端控制",
      "ouu.brand_title": "連線遠端電腦",
      "ouu.brand_sub": "輸入對方電腦上的 9 位數字與密碼",
      "ouu.code_label": "裝置代碼（家裡電腦）",
      "ouu.code_ph": "例如 520 888 881",
      "demo.code": "520 888 881",
      "ouu.pwd_label": "存取密碼（首次配對後自動記住）",
      "ouu.pwd_ph": "輸入存取密碼",
      "ouu.connect_btn": "連線裝置",
      "ouu.connecting_btn": "正在連線家裡電腦…",
      "ouu.foot_tip": "支援單獨拉出某個軟體視窗，也可進入全螢幕桌面",
      "ouu.connected_banner": "● 已連上：家裡電腦 (Mac mini)",
      "ouu.connected_rtt": "直連 · 9 ms",
      "ouu.picker_hint": "不用開整塊桌面，點選要拉過來的視窗：",
      "ouu.app_wx_ico": "L",
      "ouu.app_wx": "LINE",
      "ouu.app_running": "執行中 · 應用視窗",
      "ouu.pull_window": "單獨拉出視窗",
      "ouu.app_safari_ico": "瀏",
      "ouu.app_safari": "Safari 瀏覽器",
      "ouu.pull_short": "單獨拉出",
      "ouu.app_desk_ico": "桌",
      "ouu.app_desk": "全螢幕遠端桌面",
      "ouu.app_desk_sub": "顯示完整遠端螢幕",
      "ouu.enter_desk": "進入桌面",

      "wx.label": "LINE — 家裡電腦",
      "wx.title": "LINE",
      "wx.search": "搜尋",
      "wx.ava_fam": "家",
      "wx.conv_fam": "一家人 (5)",
      "wx.preview_init": "老媽: 原圖傳群組",
      "wx.preview_img": "我: [圖片]",
      "wx.preview_sent": "我: 剛直接拖進群組啦",
      "wx.ava_prop": "管",
      "wx.conv_prop": "管理員小李",
      "wx.sub_prop": "包裹放櫃檯囉",
      "wx.ava_ft": "傳",
      "wx.conv_ft": "檔案傳輸助手",
      "wx.sub_ft": "[圖片]",
      "wx.header_fam": "相親相愛一家人 (5)",
      "wx.ava_mom": "媽",
      "wx.msg_mom": "上次去海邊拍的全家福原圖存哪啦？傳群組我洗一張放客廳～",
      "wx.ava_me": "我",
      "wx.photo_art": "海邊全家福",
      "wx.photo_name": "原圖.jpg",
      "wx.photo_meta": "6.8 MB · 已傳送",
      "wx.msg_me": "剛直接拖進群組啦，原圖超清楚！",
      "wx.drop_mask": "放開即可傳送至「家裡電腦 · LINE」",
      "wx.typing": "直接用目前電腦輸入法打字…",
      "wx.send": "傳送",

      "finder.label": "Finder — 公司電腦",
      "finder.title": "資料與相簿備份",
      "finder.fav": "喜好項目",
      "finder.desktop": "桌面",
      "finder.downloads": "下載項目",
      "finder.backup": "備份碟",
      "finder.locations": "位置",
      "finder.office_pc": "公司電腦",
      "finder.col_name": "名稱",
      "finder.col_size": "大小",
      "finder.f1": "海邊全家福_原圖.jpg",
      "finder.f2": "11月費用報銷單.xlsx",
      "finder.f3": "年度品牌方案終稿.pdf",
      "finder.f4": "週一簡報投影片.key",
      "finder.foot_left": "共 4 項 · 可直接跨視窗拖曳",
      "finder.foot_right": "可用 412 GB",

      "legacy.active_name": "傳統遠端桌面用戶端",
      "legacy.notes_title": "備忘錄（被大黑框遮擋）",
      "legacy.notes_desc": "想一邊看手邊清單、一邊操作遠端電腦？傳統遠端軟體一個大視窗直接蓋住大半個螢幕，只能來回縮小切換。",
      "legacy.viewer_bar": "傳統遠端桌面 — 正在控制：家裡電腦 (3840×2160 縮至 52%)",
      "legacy.strip_fit": "符合視窗 (52%)",
      "legacy.strip_nested": "整屏桌面套桌面",
      "legacy.menubar": " LINE 檔案 編輯 視窗（第二層遠端選單列）",
      "legacy.tiny1_bar": "家人群組 (5) — 畫面縮小字發虛",
      "legacy.tiny1_msg": "老媽：上次去海邊拍的全家福原圖存哪啦？傳群組我洗一張…",
      "legacy.tiny1_hint": "（整塊 4K 螢幕擠在小窗裡，字小看不清）",
      "legacy.tiny2_bar": "遠端桌面雜亂視窗",
      "legacy.tiny2_msg": "所有沒用的背景視窗和桌面圖示全被一起傳過來，無法只拉出單個軟體，也沒法同時把公司電腦的檔案直接拖進來。",
      "legacy.second_dock_title": "第二層遠端 Dock",
      "legacy.toast_0": "整塊 4K 大螢幕縮成 52%，小字模糊看不清",
      "legacy.toast_1": "上下兩排 Dock 疊在一起，極易誤點",
      "legacy.toast_2": "大黑框擋住手邊軟體，也沒法跨兩台電腦拖曳檔案",

      "dock.aria": "底部 Dock 示範",
      "dock.notes": "本機：備忘錄",
      "dock.wx": "來自家裡電腦：LINE",
      "dock.files": "來自公司電腦：Finder",

      "why.h2": "遠端的是軟體，不是整塊螢幕",
      "why.sub": "OpenUU 可以只傳另一台裝置上的某一個視窗，而不是它的整個桌面。",
      "win.eyebrow": "視窗獨立遠控",
      "win.h3": "遠端視窗落在你的桌面上，就是一個真正的視窗",
      "win.desc": "想回一則家裡 Mac 上的訊息，或改公司電腦裡的一行程式碼？只開那一個軟體。它以原尺寸擺在本機視窗旁邊，沒有第二條選單列，也沒有第二個 Dock。需要整塊螢幕時，一鍵切到整屏桌面。",
      "win.fig_aria": "對比：傳統遠端桌面視窗與 OpenUU 視窗獨立遠控",
      "win.old_label": "傳統遠端桌面",
      "win.old_cap": "整塊遠端螢幕裝進一個框：兩條選單列、兩個 Dock，文字被縮小。",
      "win.new_label": "OpenUU",
      "win.new_cap": "只有你開啟的視窗，原尺寸顯示，各自有獨立的 Dock 圖示。",
      "win.tag_local": "本機",
      "win.tag_mac": "公司 Mac",
      "win.f1_k": "macOS",
      "win.f1_h": "獨立的 Dock 圖示",
      "win.f1_p": "每個遠端軟體都能用 Cmd+Tab 切換、出現在指揮中心，帶未讀標記，通知點一下就能打開。",
      "win.f2_k": "Windows",
      "win.f2_h": "獨立的工作列按鈕",
      "win.f2_p": "每個遠端軟體使用獨立的 AppUserModelID，不會和 OpenUU 合併成一組。",
      "win.f3_k": "瀏覽器",
      "win.f3_h": "彈出視窗與子母畫面",
      "win.f3_p": "在網頁版裡，任何軟體都能彈出成獨立的系統視窗，尺寸與遠端視窗 1:1 一致；也可以用子母畫面置頂。",
      "win.f4_k": "輸入",
      "win.f4_h": "拖邊縮放，本機打字",
      "win.f4_p": "拖動視窗邊緣，遠端視窗即時跟著改尺寸；打字用的是你本機的輸入法。",
      "win.f5_k": "檔案",
      "win.f5_h": "跨機器拖檔案",
      "win.f5_p": "從公司 Mac 的 Finder 裡拖一個檔案，直接丟進家裡 Mac 上的聊天軟體。",
      "win.f6_k": "工作區",
      "win.f6_h": "多台裝置，一塊螢幕",
      "win.f6_p": "同時連線多台 Mac、Windows 電腦、Linux 電腦和安卓裝置（含安卓多視窗應用），像本機視窗一樣隨意擺放。",
      "why.c1_h3": "聲音、剪貼簿、快速鍵",
      "why.c1_p": "單一軟體或整屏 48 kHz 立體聲，不需虛擬音效卡，可選遠控時被控端靜音。剪貼簿文字和圖片雙向同步，Mac 與 Windows 之間自動對應 Ctrl 與 ⌘。",
      "why.c2_h3": "免費、60 FPS、直連",
      "why.c2_p": "H.264 / HEVC 硬體編解碼最高 60 FPS，沒有付費方案，沒有廣告。區網、公網 IPv6 與 P2P 同時競速，都不通時才走加密中繼；開著 Clash / Surge 的 TUN 模式也能直連區網。",
      "why.c3_h3": "端對端加密",
      "why.c3_p": "TLS 1.3 + Ed25519 通道綁定鑑權，零知識密碼證明（瀏覽器中使用 WebRTC DTLS）。連續輸錯密碼會被暫時封鎖；信任裝置白名單與可選虛擬副屏保護被控端隱私。",
      "why.c4_h3": "看得懂的連線檢測",
      "why.c4_p": "不中斷目前連線，用白話說明走的是直連還是中繼、卡頓與模糊的原因。雙端比對 NAT 類型與公網 IPv6，一鍵複製 AI 提示詞，用來調整路由器 IPv6 / UPnP，或為 Clash、Mihomo、Surge、Sing-box、v2rayN 加入直連與 Fake-IP 繞過規則。",
      "why.c5_h3": "6 項側欄的桌面工作台",
      "why.c5_p": "Mac 與 Windows 側欄分為日常使用（遠端控制、裝置列表、連線檢測）與設定管理（安全與權限、網路與日誌、設定）兩組，支援開機自動啟動，以及啟動後自動開啟被控。Linux 版同樣內建遠端控制、裝置列表與連線檢測。",
      "why.c6_h3": "Windows 鎖定畫面也能遠控",
      "why.c6_p": "可選安裝 SYSTEM 背景服務：開機即可被連線，Win+L 鎖定時遠端喚醒並輸入密碼或 PIN，UAC 提權視窗也能直接點選。",

      "mob.h3": "用手機操作電腦，視窗自動適配手機螢幕",
      "mob.desc": "iPhone、iPad、Android 與手機瀏覽器預設使用 Snug 風格觸控工作台：電腦上的視窗在原本的顯示器上就地依手機比例調整，中斷連線後自動還原。坐在電腦前，也能把 Android 手機的 App 拉成桌面上的獨立視窗。",
      "mob.p1": "<strong>就地適配，不搬視窗：</strong>Mac 與 Windows 被控端在原實體螢幕上調整視窗尺寸，絕不移到虛擬螢幕；切換視窗、中斷連線或異常結束後自動還原原尺寸與字級",
      "mob.p2": "<strong>分層導覽：</strong>直向頂部 40pt 視窗膠囊（點開切換面板、左右輕滑切換視窗），底部 44pt 拇指 Dock 放鍵盤、右鍵與手勢切換；平板使用三段式導覽列",
      "mob.p3": "<strong>應用程式資料庫：</strong>「執行中」依最近使用排序並管理每個視窗，「全部應用程式」直接啟動已安裝軟體，支援拼音與首字母搜尋（wx → 微信）",
      "mob.p4": "<strong>Android 免 Root 被控：</strong>在電腦上點擊、拖曳、捲動、用本機輸入法打字，多個手機 App 可同時拉成獨立視窗",
      "mob.pad_aria": "手機與平板橫向操控示意",
      "mob.tab1": "公司方案.docx",
      "mob.tab2": "聊天視窗",
      "mob.online": "● 已連線",
      "mob.gest_title": "視窗配置 × 觸控手勢，自由組合",
      "mob.gest_desc": "視窗配置與觸控方式分開設定，連線中隨時切換。",
      "mob.g1": "Snug 自適應視窗",
      "mob.g2": "單指捲動 · 60/120 Hz",
      "mob.g3": "虛擬觸控板",
      "mob.g4": "直接觸控",

      "web.eyebrow": "OpenUU Web · WASM + WebRTC P2P",
      "web.h2": "不裝軟體，打開瀏覽器就能遠控",
      "web.sub": "在任何電腦的瀏覽器裡輸入 9 位裝置代碼，連上家裡或公司已安裝 OpenUU 的電腦。",
      "web.f1_h": "控制端免安裝",
      "web.f1_p": "借用的電腦、公司受管理的電腦或 ChromeOS 都能用，關閉分頁即中斷連線。",
      "web.f2_h": "WebRTC 點對點直連",
      "web.f2_p": "區域網路、IPv6 和大多數家用寬頻下直接點對點傳輸，不占中繼流量；無法直連時自動回退加密中繼。",
      "web.f3_h": "獨立視窗與 PWA",
      "web.f3_p": "每個遠端軟體都能彈出為獨立視窗，支援置頂子母畫面（Document PiP），Chrome / Edge 可安裝為桌面應用程式。",
      "web.cta": "在瀏覽器中開啟 →",
      "web.req": "建議使用 Chrome / Edge 116+",
      "web.note": "控制端免安裝，被控電腦需安裝 OpenUU。",
      "web.mock_aria": "OpenUU Web 工作台與彈出視窗示意",
      "web.mock_host": "家裡電腦",
      "web.mock_full": "完整桌面",
      "web.mock_apps": "視窗",

      "how.h2": "怎麼用？三步就連上",
      "how.sub": "不用註冊繁瑣帳號，兩台裝置裝好軟體就能直接配對。",
      "how.s1_h3": "在被控裝置上開啟「允許控制」",
      "how.s1_p": "在你想遠端存取的那台 Mac、Windows 電腦、Linux 電腦或 Android 手機上開啟 OpenUU，點一下開啟被控，螢幕上會自動顯示本機的 <strong>9 位數字代碼</strong>與存取密碼。",
      "how.s2_h3": "在另一台裝置上輸入代碼",
      "how.s2_p": "開啟你手邊的另一台 Windows、Mac、Linux 電腦、手機或平板：如果連著同一個 Wi-Fi，直接點清單裡出現的電腦名稱；如果出門在外，輸入那 9 位數字與密碼即可。",
      "how.s3_h3": "挑選視窗或進入桌面",
      "how.s3_p": "連上之後，想單獨拉哪個軟體出來用就點哪個，也可以一鍵進入完整桌面。第一次連過後會自動存好，以後點一下直接秒連。",

      "dl.h2": "免費下載 OpenUU",
      "dl.sub_prefix": "系統已自動為你標出適合目前裝置的安裝檔（最新版本 ",
      "dl.sub_suffix": "，全部原生用戶端均內建 10 種語言）。",
      "dl.rec": "適合目前裝置",
      "dl.mac_title": "Mac 電腦版",
      "dl.mac_desc": "既能控制別的 Mac / Windows / Linux 電腦，也能讓別的裝置連回來。提供 Apple Silicon與 Intel 晶片兩種版本（macOS 14 以上）。",
      "dl.mac_btn": "下載 Mac 版 (.dmg)",
      "dl.mac_intel": "Intel 晶片版 (.dmg) ›",
      "dl.win_title": "Windows 電腦版",
      "dl.win_desc": "既能控制別的 Mac / Windows / Linux 電腦，也能讓別的裝置連回來。可選 SYSTEM 背景服務，鎖定畫面與 UAC 視窗也能遠控。提供安裝版與可攜版，適合 Windows 10 / 11（64 位元）。",
      "dl.win_btn": "下載安裝版 (.exe)",
      "dl.win_zip": "免安裝可攜版 (.zip) ›",
      "dl.linux_title": "Linux 電腦版",
      "dl.linux_desc": "原生支援 X11 與 GNOME Wayland 控制端及被控端（單一視窗與整個桌面）。適合 Ubuntu 24.04+、Debian、Linux Mint 22.3+ 等發行版（x86_64 / ARM64）。",
      "dl.linux_btn": "下載安裝包 (.deb)",
      "dl.linux_tar": "可攜版 (.tar.gz) ›",
      "dl.linux_arm64": "ARM64 (.deb) ›",
      "dl.win_fallback": "目前提供 {ver}，{latest} Windows 版即將上傳",
      "dl.and_title": "Android 手機 / 平板",
      "dl.and_desc": "可遠控電腦與其他手機，也能作為被控端：「基礎全螢幕」模式即開即用，「多視窗增強模式」可在電腦上同時拉出多個獨立手機 App 視窗（Android 8.0+）。",
      "dl.and_btn": "下載 Android 版 (.apk)",
      "dl.ios_title": "iPhone / iPad",
      "dl.ios_desc": "用 iPhone 或 iPad 遠端控制你的 Mac、Windows 或 Linux 電腦。提供未簽署安裝檔（.ipa），可用 AltStore / SideStore / Sideloadly 等工具自行安裝。",
      "dl.ios_warn": "OpenUU <strong>從未上架過 App Store</strong>，商店中任何同名 App 皆為仿冒，請勿下載或付費。",
      "dl.ios_btn": "下載安裝檔 (.ipa)",
      "dl.web_title": "瀏覽器 / 網頁版",
      "dl.web_desc": "免安裝控制端，在 Chrome、Edge、Safari 26+、Firefox 中直接連線遠端電腦。Chrome / Edge 116+ 可安裝為 PWA 並彈出獨立視窗。",
      "dl.web_btn": "在瀏覽器中開啟 →",
      "dl.web_zip": "自架靜態套件 (.zip) ›",
      "dl.mirror.label": "下載線路",
      "dl.mirror.testing": "正在測速，為你挑選最快的下載線路…",
      "dl.mirror.auto": "已自動選擇最快線路 {name} · {ms} ms",
      "dl.mirror.manual": "目前使用 {name} 線路下載",
      "dl.mirror.failed": "線路測速未完成，暫時使用 {name} 下載",
      "dl.mirror.fastest": "最快",
      "dl.mirror.unreachable": "無法連線",
      "dl.mirror.untested": "未測速",
      "dl.mirror.ms": "{ms} ms",
      "dl.mirror.retest": "重新測速",
      "dl.mirror.retest_title": "重新測試所有下載線路",
      "dl.sub_q": "需要查看歷史版本、SHA-256 校驗值或自行編譯？",
      "dl.sub_rel": "GitHub Releases 全部版本 ›",

      "faq.h2": "常見問題",
      "faq.q1": "Mac / Windows 第一次開啟跳出系統安全提醒怎麼辦？",
      "faq.a1_intro": "這是因為 OpenUU 是個人免費開源作品（全部原始碼公開），暫時沒有每年付費購買蘋果或微軟的商業簽章憑證，屬於系統的正常首次提醒。<br /><strong>Windows 電腦：</strong>雙擊執行安裝版 <code>OpenUU-*-Setup.exe</code>（或解壓縮可攜版雙擊 <code>OpenUU.exe</code>），若跳出藍色 SmartScreen 視窗，點擊<strong>「其他資訊」→「仍要執行」</strong>即可（如需遠控以管理員權限執行的視窗，可在設定內一鍵以管理員身分重啟）。<br /><strong>Mac 電腦（方式一）：</strong>在彈窗點「完成」，然後開啟<strong>「系統設定 → 隱私權與安全性」</strong>，滑到最底部點<strong>「強制打開」</strong>。<br /><strong>Mac 電腦（方式二，最快）：</strong>把 OpenUU 拖進「應用程式」資料夾後，開啟「終端機」貼上底下這行指令按 Enter：",
      "faq.copy_cmd": "複製指令",
      "faq.copied": "已複製",
      "faq.q2": "Android 手機怎麼開啟被控？能不能把多個手機 App 和分身拉成獨立視窗？",
      "faq.a2": "Android 被控端有<strong>兩種模式</strong>，都不需要傳輸線或額外輔助工具：<ul class=\"faq-list\"><li><strong>基礎全螢幕模式（即開即用）：</strong>開啟「OpenUU 遠端觸控服務」後點「開啟被控」，在電腦上檢視並操控整台手機畫面。</li><li><strong>多視窗增強模式（推薦）：</strong>在首頁切換至「多視窗增強模式」，透過 Android 11+ 的「無線偵錯」在通知欄輸入一次 6 位配對碼即可啟用（重開機前有效；已 Root 裝置可一鍵啟用）。</li><li><strong>啟用後：</strong>不再需要錄影彈窗與無障礙授權，可在 Mac / Windows 上同時把多個手機 App 拉成獨立視窗；主程式與分身會拆成兩個獨立圖示直接開啟。</li></ul>",
      "faq.q3": "真的完全免費嗎？以後會不會限速或收費？",
      "faq.a3": "完全免費，沒有會員分級，也不會人為限制畫面清晰度與幀率。網路條件允許時，兩台裝置會直接點對點傳輸。全部原始碼公開，任何人都可以審查。",
      "faq.q4": "遠端連線安全嗎？別人會不會猜中我的 9 位數字連進來？",
      "faq.a4": "連線需要同時知道 9 位裝置代碼和存取密碼；密碼以零知識證明方式驗證，不會明文傳輸，連續輸錯會自動暫時封鎖。原生用戶端之間使用 TLS 1.3 + Ed25519 通道綁定驗證加密，網頁版的 WebRTC 直連使用 DTLS 加密。經由中繼時，中繼伺服器只轉送密文，看不到你的螢幕內容。",
      "faq.q5": "進階選項：我想自己架設專屬私有伺服器，或查看開源程式碼？",
      "faq.a5_intro": "OpenUU 預設裝好就能跨網使用，一般使用者不需要任何設定。如果你希望 100% 私有化部署，可以參考倉庫中的 <code>deploy/</code> 目錄，或複製下方提示詞交給 AI 程式助手自動部署：",
      "faq.copy_prompt": "複製一鍵部署提示詞",
      "faq.q6": "怎麼切換穩定版和測試版（Beta）更新通道？",
      "faq.a6": "在 Mac、Windows、Linux、Android 或 iPhone / iPad 用戶端的「設定 → 更新通道」中選擇「穩定版（推薦）」或「測試版（Beta）」。測試版會更早收到新功能，版本號旁顯示橘色 <strong>BETA</strong> 標記；切回穩定版後，下一個正式版發布時會照常提示升級。本頁下載的都是穩定版。",
      "faq.q7": "網頁版需要什麼瀏覽器？能不能跳過系統安全提示？",
      "faq.a7": "網頁版（<code>/web/</code>）是免安裝的控制端，支援新版 Chrome、Edge、Safari 26+ 和 Firefox；Chrome / Edge 116+ 還支援置頂子母畫面和安裝為 PWA。如果你只想控制別的電腦，又不想處理 macOS / Windows 的首次安全提示，直接用網頁版即可。被控的那台電腦仍需安裝 OpenUU。也可以下載 <code>Web-Client.zip</code> 部署到自己的伺服器。",

      "oss.title": "開源不易，去 GitHub 點顆 Star 支持一下？",
      "oss.desc": "OpenUU 免費開源，沒有廣告，支援 Mac、Windows、Linux、iPhone / iPad、Android 與瀏覽器網頁版。可以在 GitHub 查看原始碼、點 Star 關注更新，或在 Issues 回報問題。",
      "oss.star_btn": "前往 GitHub 點 Star",
      "oss.issue_btn": "提建議 / 回報問題",

      "notice.strip_aria": "官方管道與防詐聲明",
      "notice.strip": "OpenUU <strong>從未上架 Apple App Store</strong>，商店內同名 App 皆非官方，謹防受騙上當",
      "notice.strip_cta": "認明官方管道 ›",
      "notice.title": "官方管道與防詐聲明",
      "notice.sub": "請只透過以下管道取得 OpenUU 及相關資訊，保護好你的裝置與財產安全。",
      "notice.alert": "OpenUU <strong>從未在 Apple App Store 上架過</strong>，謹防受騙上當。除下列官方管道外，其他任何網站、App、帳號或群組皆與本專案無關。",
      "notice.repo_label": "開源位址",
      "notice.site_label": "唯一官網",
      "notice.contact_label": "唯一聯絡方式",
      "notice.contact_hint": "僅支援 GitHub Issues，其他自稱官方的聯絡方式皆不可信",
      "notice.group_label": "官方群組",
      "notice.group_desc": "僅能在官網下載的電腦用戶端內，透過<strong>「加入群組」</strong>入口取得；只有在那裡看到的群組與群主才是真的。",
      "notice.issue_label": "官方聲明",
      "notice.issue_link": "GitHub 置頂公告 #66 ↗",

      "footer.tagline": "OpenUU · 免費開源的遠端控制工具",
      "footer.gh": "開源主頁 (GitHub)",
      "footer.releases": "歷史版本下載",
      "footer.issues": "意見回饋",
      "footer.notice": "官方管道與防詐聲明",
      "footer.privacy": "隱私權政策",
      "footer.health": "正在檢測服務狀態",
      "footer.health_ok": "服務正常",
      "footer.health_ok_title": "連線服務在線 · 回應 {ms} ms",
      "footer.health_down": "服務狀態未知",
      "footer.health_down_title": "暫時無法存取連線服務（/health）",

      "self_host_prompt": `請幫我部署一套私有的 OpenUU 跨網尋址（Coord）與打洞中繼（Relay）伺服器。
開源倉庫網址：https://github.com/onekb/OpenUU （請先拉取或閱讀倉庫下的 deploy/ 目錄與 README.md）。

部署需求：
1. 雲端伺服器方案請參考 \`deploy/docker-compose.yml\`、\`deploy/Dockerfile.coord\` 與 \`deploy/Caddyfile\`；零暴露公網 IP 方案請參考 \`deploy/cloudflare-worker\` 與 \`deploy/cloudflare-relay-worker\`（Cloudflare Workers + D1 + Tunnel）。
2. 先向我確認伺服器 SSH 資訊與解析好的 Coord / Relay 子網域（或是否採用純 IP 自簽憑證 / Cloudflare 方案）。
3. 自動完成容器建置啟動、HTTPS 憑證簽發、連接埠放行（TCP 80/443，UDP 443/3478/7842）及中繼驗證 Bearer Token 設定，並驗證 \`/health\` 介面回傳正常。
4. 部署完成後，直接輸出需要填入 OpenUU「網路與日誌」頁面的三項設定：裝置碼尋址 (Coord URL)、打洞與中繼 (Relay URL)、中繼驗證 Token。`
    },

    "en": {
      "html.lang": "en",
      "page.title": "OpenUU — Pull any app from another computer straight to your screen",
      "page.desc": "OpenUU is a free, open-source remote control tool. Beyond full remote desktop, pull individual app windows from your home or office Mac/PC side by side on your screen, or control Android phones without root. Available for macOS, Windows, Linux, Android, iOS/iPadOS, and as a zero-install web client in your browser.",
      "og.title": "OpenUU — Pull apps from another computer or phone straight to your desk",
      "og.desc": "Free, open-source remote control: bring individual app windows from remote Macs & PCs onto your desktop, or control Android devices without root. Runs on macOS, Windows, Linux, Android, iOS/iPadOS, and in the browser.",

      "nav.aria": "Navigation",
      "nav.why": "Features",
      "nav.how": "How It Works",
      "nav.download": "Download",
      "nav.faq": "FAQ",
      "nav.gh_aria": "View OpenUU on GitHub",
      "nav.download_btn": "Download",
      "nav.web": "Web",
      "nav.web_title": "Open the OpenUU web client in your browser",
      "lang.aria": "Switch language",
      "lang.label": "English",
      "lang.short": "EN",

      "hero.announce": "New · Native HarmonyOS NEXT client in open beta (PC / Tablet / Phone) ›",
      "tail.title": "Standalone Tailscale plugin",
      "tail.system": "Already signed in to Tailscale on your Mac or Windows PC? In OpenUU, go to Settings → Tailscale and select System client. You can skip the plugin.",
      "tail.install": "You can also install the standalone plugin in Settings. If the download is slow, get the file matching your OS, chip, and OpenUU version here. Choose Install from file in Settings, select Plugin and sign in on the Tailscale website.",
      "tail.mirrors": "Change download mirror",
      "tail.link": "Tailscale setup & downloads",
      "hero.h1": "Pull any app from another computer<br />straight onto your screen.",
      "hero.sub": "Free, open-source remote control. Pull a <strong>single app window</strong> from another computer next to your local apps, or control your <strong>Android phone</strong> from your desktop.",
      "hero.dl.macos": "Download for Mac",
      "hero.dl.windows": "Download for Windows",
      "hero.dl.linux": "Download for Linux",
      "hero.dl.android": "Download for Android",
      "hero.dl.ios": "Download for iOS / iPadOS",
      "hero.dl.web": "Open OpenUU in your browser",
      "hero.web_btn": "Open in browser →",
      "hero.caption": "The web client needs no install; the computer you control needs OpenUU.",
      "hero.more.desktop": "All platforms & mobile apps ›",
      "hero.more.mobile": "View Mac, Windows & Linux desktop apps ›",
      "hero.more.web": "Download native apps ›",
      "hero.r1": "Mac · Windows · Linux · iOS · Android · HarmonyOS · Web",
      "plat.aria": "Supported platforms",
      "plat.android": "Android",
      "plat.harmony": "HarmonyOS NEXT",
      "plat.web": "Web",
      "plat.new": "New",
      "hero.dl.harmonyos": "Join the HarmonyOS beta",
      "hero.more.harmonyos": "See all 3 HarmonyOS install options ›",
      "dl.hm_title": "HarmonyOS PC / Tablet / Phone",
      "dl.hm_desc": "Native HarmonyOS NEXT client for controlling your Mac, Windows and Linux computers. Open beta on Huawei AppGallery, or install via QR code or an unsigned .hap.",
      "dl.hm_btn": "Join the AppGallery beta ↗",
      "dl.hm_more": "See all 3 install options ›",
      "hm.eyebrow": "HarmonyOS NEXT · Native client",
      "hm.h3": "HarmonyOS PC, tablet & phone — three ways to install",
      "hm.sub": "A native HarmonyOS client for remotely controlling your Mac, Windows and Linux computers at home or at work. We recommend installing through the Huawei AppGallery open beta.",
      "hm.dev_pc": "HarmonyOS PC",
      "hm.dev_tablet": "Tablet",
      "hm.dev_phone": "Phone",
      "hm.o1_tag": "Option 1 · Recommended",
      "hm.o1_h": "Huawei AppGallery open beta",
      "hm.o1_p": "On a HarmonyOS PC, tablet or phone, one tap opens the AppGallery beta page for a one-click install — no developer mode needed (the public listing is under review).",
      "hm.o1_btn": "Open the AppGallery beta page",
      "hm.o1_note": "Direct invite link · No developer mode",
      "hm.o2_tag": "Option 2 · QR code",
      "hm.o2_h": "Scan to join the beta",
      "hm.o2_p": "Scan the QR code below with your HarmonyOS phone or tablet camera or the Scan app to open the same beta page.",
      "hm.o2_title": "Already on your phone? Tap the QR code to open the beta page",
      "hm.o2_alt": "QR code for the OpenUU HarmonyOS open beta on Huawei AppGallery",
      "hm.o2_note": "Already on your phone? Just tap the QR code",
      "hm.o3_tag": "Option 3 · Developers",
      "hm.o3_h": "Unsigned .hap for self-signing",
      "hm.o3_p": "Requests no restricted ACL permissions, so you can change the bundle name and self-sign it with your own Huawei developer debug certificate.",
      "hm.o3_btn": "Download unsigned .hap",
      "hm.o3_ai_btn": "Copy AI self-sign prompt",
      "hm.o3_ai_copied": "Copied ✓",
      "hm.o3_ai_hint": "Paste it into Claude Code / Cursor / Antigravity / Trae and let the AI self-sign and install it on your HarmonyOS device",
      "hm.o3_ai_peek": "View prompt",
      "hm.modal_title": "AI self-sign install prompt",
      "hm.modal_close": "Close",
      "hm.modal_copy": "Copy prompt",
      "hm.modal_works": "Works with",
      "hm.modal_foot": "Paste it into any AI coding tool and let it run",
      "hm.modal_stats": "{lines} lines · {chars} chars",
      "hm.modal_view": "View mode",
      "hm.modal_view_rich": "Formatted",
      "hm.modal_view_raw": "Plain text",
      "hm.verify": "Official HarmonyOS App Attribution: Package <code>ren.onekb.openuu</code> · Huawei AppGallery APP ID <code>6917624071734714463</code> · Official Support <a href=\"mailto:1@1kb.ren\">1@1kb.ren</a>",
      "hm_sign_prompt": `You are my HarmonyOS NEXT development assistant. Please walk me through self-signing the unsigned OpenUU package and installing it on my connected HarmonyOS device (PC / tablet / phone), one step at a time.

Context:
- Package: OpenUU-v1.12.1-HarmonyOS-unsigned-arm64.hap (arm64, about 26 MB)
- Download URL: https://openuu.1kb.ren/v1/r2/v1.12.1/OpenUU-v1.12.1-HarmonyOS-unsigned-arm64.hap (if it isn't in the current directory yet, download it with curl first)
- Source code: https://github.com/onekb/OpenUU
- The original bundle name ren.onekb.openuu is already registered, so I must use my own unique bundle name (e.g. com.<myname>.openuu). OpenUU only requests normal system permissions and no restricted ACL permissions, so a free debug certificate is enough.

Please follow these steps:

Step 1: Check the local environment
- Check whether DevEco Studio (or HarmonyOS Command Line Tools) is installed and find the actual paths of hap-sign-tool.jar and hdc (usually under sdk/default/openharmony/toolchains/ and its lib/ subfolder; on macOS typically inside /Applications/DevEco-Studio.app/Contents/sdk/).
- Check that java (JDK 17+) is available.
- If anything is missing, tell me where to download it and how to install it, and add hdc to PATH.

Step 2: Connect the device and read its UDID
- Guide me to enable Developer Mode on the device (Settings → About → tap "Software version" 7 times), then turn on USB debugging or Wireless debugging in Developer options (for wireless, connect with hdc tconn <IP>:<port>).
- Run hdc list targets to confirm the device is connected, then run hdc shell bm get -u (bm get --udid on some versions) to read the device UDID and show it to me.

Step 3: Create a free debug certificate and Profile in AppGallery Connect (I have to do this by hand; guide me step by step)
- First settle on my unique bundleName, then generate a keystore and certificate request locally: use DevEco Studio's Build → Generate Key and CSR to create a .p12 and a .csr, and note the keyAlias, keystore password, and key password.
- Guide me to sign in at https://developer.huawei.com/consumer/en/service/josp/agc/index.html :
  a) "Certificates, app IDs, and profiles" → "Devices": register the device with the UDID above;
  b) "Certificates": upload the .csr to request a debug certificate and download the .cer;
  c) "App IDs": create an app with my new bundle name;
  d) "Profiles": choose that app ID, type "Debug", bind the debug certificate and device above, and download the .p7b.
- Whenever I need to click something on the website, pause and wait for me to reply "done" before continuing.

Step 4: Patch the bundle name, sign, and install
- A .hap is a zip archive. Extract it and change app.bundleName in module.json and summary.app.bundleName in pack.info from ren.onekb.openuu to my new bundle name (do not modify any other binary files).
- When repacking, preserve each entry's original compression method (e.g. with Python's zipfile); uncompressed .so files under libs/ in particular must stay STORED. Write the result to openuu-patched-unsigned.hap.
- Sign it with this command (replace the angle-bracket values):
  java -jar hap-sign-tool.jar sign-app -mode localSign -signAlg SHA256withECDSA -keyAlias "<keyAlias>" -keyPwd "<key password>" -keystoreFile "<xxx.p12>" -keystorePwd "<keystore password>" -appCertFile "<xxx.cer>" -profileFile "<xxx.p7b>" -inFile openuu-patched-unsigned.hap -outFile openuu-signed.hap
- Install it with hdc install -r openuu-signed.hap. If OpenUU signed with a different certificate is already on the device, run hdc uninstall <bundle name> first.
- After a successful install, read the entry Ability name from module.json and launch the app with hdc shell aa start -a <Ability> -b <my bundle name>.

Requirements:
- Before each step, explain in plain language what you are about to do and why; afterwards, tell me the result.
- If you hit an error (signature verification failure, bundle name not matching the Profile, certificate not matching the device, etc.), explain the cause and how to fix it.
- Never write my certificate passwords into any file that could be committed to Git.`,
      "hero.r2": "Free, no speed caps",
      "hero.r3": "10 Languages Built-In",
      "hero.ver_prefix": "Latest ",

      "sphere.aria": "OpenUU signature features 3D sphere: hover or focus a keyword to read more",
      "sphere.hint": "Hover to explore features · Drag to spin",
      "sphere.hint_touch": "Tap to explore features · Swipe to spin",
      "sphere.more": "Learn more ›",
      "sphere.close": "Close details",
      "sphere.star": "Signature",
      "sphere.g.window": "Window Experience",
      "sphere.g.mobile": "Cross-Device & Mobile",
      "sphere.g.net": "Connection & Security",
      "sphere.f1.t": "Single-Window Remote",
      "sphere.f1.d": "Pull just one app from a remote computer onto your desktop at its native size and use it side by side — no more shrunken full-screen black box.",
      "sphere.f2.t": "Own Dock Icons",
      "sphere.f2.d": "Each remote app gets its own Mac Dock icon with unread badges and shows up in Cmd+Tab; on Windows it gets its own taskbar button.",
      "sphere.f3.t": "Many PCs, One Screen",
      "sphere.f3.d": "Mix app windows from your home Mac, office Windows PC, Linux box and Android phone side by side on the same screen.",
      "sphere.f4.t": "Cross-PC Drag & Drop",
      "sphere.f4.d": "Drag a file from Finder or File Explorer straight into a remote chat window to send it; big files show live progress without blocking you.",
      "sphere.f5.t": "Per-App Audio",
      "sphere.f5.d": "Stream 48 kHz stereo from just that one remote app — no virtual sound card needed — and optionally auto-mute the remote PC while you control it.",
      "sphere.f6.t": "Type with Local IME",
      "sphere.f6.d": "Type CJK and more with your local input method, with the candidate box following your cursor; or switch to Raw Keys in one click for games or the remote IME.",
      "sphere.f7.t": "Native Wayland Windows",
      "sphere.f7.d": "Linux supports X11 single-window capture out of the box, plus native single-window and full-desktop remote on Ubuntu GNOME Wayland.",
      "sphere.f8.t": "Android Apps as Windows",
      "sphere.f8.d": "No root needed: pull several Android apps (including cloned dual apps like WeChat) onto your computer as separate windows at once.",
      "sphere.f9.t": "Phone-Fit Windows",
      "sphere.f9.d": "When your phone connects, the PC window reshapes in place on its own monitor to match the phone's aspect ratio (Snug workspace) and restores losslessly when you disconnect.",
      "sphere.f10.t": "Inertial Scrolling",
      "sphere.f10.d": "Swipe through web pages and docs on your PC with native 60/120 Hz one-finger inertia; tap to stop mid-glide without misclicks, or switch to a virtual trackpad.",
      "sphere.f11.t": "Tablet Keyboard & Mouse",
      "sphere.f11.d": "Attach a Magic Keyboard, Bluetooth mouse or trackpad to an iPad or Android tablet for a real hover cursor, scroll wheel and shortcuts passed straight through.",
      "sphere.f12.t": "Screen-Off Android",
      "sphere.f12.d": "Leave your Android phone on the LAN with its screen off and still control its apps smoothly from your PC — saves battery and keeps prying eyes away.",
      "sphere.f13.t": "Browser, No Install",
      "sphere.f13.d": "Remote-control from a borrowed computer with just a browser; pop each remote app out 1:1 as its own system window or an always-on-top PiP.",
      "sphere.f14.t": "Native HarmonyOS",
      "sphere.f14.d": "Native HarmonyOS NEXT client for HarmonyOS PCs, tablets and phones — no compatibility layer. On HarmonyOS PC, remote apps open as standalone borderless windows with live taskbar icons and file drag-out.",
      "sphere.f15.t": "5-Way Racing Connect",
      "sphere.f15.d": "LAN, public IPv6, P2P hole punching, self-hosted relay and public relay race in parallel and the best path wins — LAN stays direct even with Clash / Surge running.",
      "sphere.f16.t": "Plain-Talk Diagnostics",
      "sphere.f16.d": "Explains in plain words whether and why it lags, compares both sides' NAT and IPv6, and copies a ready-made AI prompt to tune your router and proxy rules.",
      "sphere.f17.t": "60 FPS, Free, Unlimited",
      "sphere.f17.d": "Up to 60 fps over direct connections, and the free fallback relay now runs at 10 Mbps for smooth 1080p at 30 fps. No paid tiers, no ads, no speed caps.",
      "sphere.f18.t": "Remote at Lock Screen",
      "sphere.f18.d": "On Windows, an optional SYSTEM service unlocks the lock screen and handles UAC prompts remotely. Macs turn the display off when idle to save power and wake it as soon as you connect.",
      "sphere.f19.t": "Zero-Knowledge E2EE",
      "sphere.f19.d": "TLS 1.3 transport plus Ed25519 challenge auth — your password never crosses the network in plain text; auto-ban after failed attempts and password-free reconnect for trusted devices.",
      "sphere.f20.t": "No Sign-Up, Self-Host",
      "sphere.f20.d": "No account needed — install and go. For 100% privacy, self-host on Cloudflare's free tier or a 1-core / 1 GB VPS, with a one-click AI deployment prompt included.",


      "stage.tablist_aria": "Interactive comparison",
      "stage.mode_single": "OpenUU Seamless Windows",
      "stage.mode_single_extra": " (Live Demo)",
      "stage.mode_legacy": "Traditional Remote Desktop",
      "stage.mode_legacy_extra": " (Compare)",
      "stage.s0": "1. Enter 9-digit code in OpenUU",
      "stage.s1": "2. Pull out WhatsApp as its own window",
      "stage.s2": "3. Drag photo directly from Office Mac",
      "stage.s3": "4. Check off local to-do",
      "stage.l0": "1. 4K screen squeezed to 52%, blurry text",
      "stage.l1": "2. Double overlapping Docks, easy misclicks",
      "stage.l2": "3. Huge black frame covers local apps",
      "stage.static_alt": "OpenUU single-window mode: a remote app window shown next to local windows",
      "stage.static_caption": "Single-window mode: remote and local apps side by side",

      "mac.menu_file": "File",
      "mac.menu_edit": "Edit",
      "mac.menu_view": "View",
      "mac.menu_window": "Window",
      "mac.menu_help": "Help",
      "mac.connected_1": "OpenUU · 1 host",
      "mac.connected_2": "OpenUU · 2 hosts",
      "mac.clock": "Sat Nov 21  14:30",

      "drag.file": "Beach_Family_Original.jpg",

      "pill.local": "This Mac",
      "pill.from_home": "From Home Mac",
      "pill.from_office": "From Office Mac",

      "notes.label": "Notes",
      "notes.title": "Notes",
      "notes.sub_left": "iCloud · Personal",
      "notes.sub_right": "Synced",
      "notes.date": "Nov 21, 2026 at 14:22",
      "notes.todo_title": "Weekend Checklist",
      "notes.t1": "Draft Monday standup outline",
      "notes.t2": "Review Nov expense sheet on Office Mac",
      "notes.t3": "Send original beach photo to Family Chat",
      "notes.callout": "Tip: The photo is on your Office Mac backup drive — just drag it straight into Home Mac's chat window.",

      "ouu.win_title": "OpenUU — Remote Control",
      "ouu.brand_title": "Connect to Remote PC",
      "ouu.brand_sub": "Enter the 9-digit device code & PIN",
      "ouu.code_label": "Device Code (Home Mac)",
      "ouu.code_ph": "e.g. 404 418 200",
      "demo.code": "404 418 200",
      "ouu.pwd_label": "Access PIN (remembered after pairing)",
      "ouu.pwd_ph": "Enter access PIN",
      "ouu.connect_btn": "Connect",
      "ouu.connecting_btn": "Connecting to Home Mac…",
      "ouu.foot_tip": "Pull out individual app windows or open the full desktop",
      "ouu.connected_banner": "● Connected: Home Mac (Mac mini)",
      "ouu.connected_rtt": "Direct · 9 ms",
      "ouu.picker_hint": "Skip the full desktop — pick just the window you need:",
      "ouu.app_wx_ico": "W",
      "ouu.app_wx": "WhatsApp",
      "ouu.app_running": "Running · App Window",
      "ouu.pull_window": "Pull Window",
      "ouu.app_safari_ico": "S",
      "ouu.app_safari": "Safari",
      "ouu.pull_short": "Pull Out",
      "ouu.app_desk_ico": "D",
      "ouu.app_desk": "Full Remote Desktop",
      "ouu.app_desk_sub": "View complete remote screen",
      "ouu.enter_desk": "Open Desktop",

      "wx.label": "WhatsApp — Home Mac",
      "wx.title": "WhatsApp",
      "wx.search": "Search",
      "wx.ava_fam": "F",
      "wx.conv_fam": "Family (5)",
      "wx.preview_init": "Mom: Send the original",
      "wx.preview_img": "Me: [Photo]",
      "wx.preview_sent": "Me: Dropped it straight in!",
      "wx.ava_prop": "P",
      "wx.conv_prop": "Front Desk",
      "wx.sub_prop": "Parcel arrived at lobby",
      "wx.ava_ft": "T",
      "wx.conv_ft": "File Transfer",
      "wx.sub_ft": "[Photo]",
      "wx.header_fam": "Family Group (5)",
      "wx.ava_mom": "M",
      "wx.msg_mom": "Where's the original beach family photo? Send it over so I can print a copy!",
      "wx.ava_me": "Me",
      "wx.photo_art": "Beach Family Photo",
      "wx.photo_name": "Original.jpg",
      "wx.photo_meta": "6.8 MB · Sent",
      "wx.msg_me": "Just dragged it straight in — full resolution!",
      "wx.drop_mask": "Drop to send to Home Mac · WhatsApp",
      "wx.typing": "Type using your local IME…",
      "wx.send": "Send",

      "finder.label": "Finder — Office Mac",
      "finder.title": "Photos & Backups",
      "finder.fav": "Favorites",
      "finder.desktop": "Desktop",
      "finder.downloads": "Downloads",
      "finder.backup": "Backup",
      "finder.locations": "Locations",
      "finder.office_pc": "Office Mac",
      "finder.col_name": "Name",
      "finder.col_size": "Size",
      "finder.f1": "Beach_Family_Original.jpg",
      "finder.f2": "Nov_Expenses.xlsx",
      "finder.f3": "Brand_Deck_Final.pdf",
      "finder.f4": "Monday_Standup.key",
      "finder.foot_left": "4 items · Cross-window drag ready",
      "finder.foot_right": "412 GB free",

      "legacy.active_name": "Legacy Remote Desktop",
      "legacy.notes_title": "Notes (Covered by Viewer)",
      "legacy.notes_desc": "Want to check your local notes while controlling a remote Mac? Traditional remote tools swallow your whole screen and force constant Alt-Tabbing.",
      "legacy.viewer_bar": "Legacy Viewer — Home Mac (3840×2160 scaled to 52%)",
      "legacy.strip_fit": "Fit Window (52%)",
      "legacy.strip_nested": "Desktop-in-Desktop",
      "legacy.menubar": " WhatsApp File Edit Window (Nested remote menu bar)",
      "legacy.tiny1_bar": "Family Group (5) — Tiny & blurry",
      "legacy.tiny1_msg": "Mom: Where's the original beach family photo? Send it over…",
      "legacy.tiny1_hint": "(Full 4K screen crammed into a small box)",
      "legacy.tiny2_bar": "Cluttered Remote Desktop",
      "legacy.tiny2_msg": "Every background window and desktop icon comes along. You can't extract one app or drag files directly from a second computer.",
      "legacy.second_dock_title": "Nested remote Dock",
      "legacy.toast_0": "Entire 4K display scaled down to 52% — tiny blurry text",
      "legacy.toast_1": "Two stacked Docks right on top of each other",
      "legacy.toast_2": "Giant black frame blocks local apps & cross-host file drag",

      "dock.aria": "Dock preview",
      "dock.notes": "Local: Notes",
      "dock.wx": "From Home Mac: WhatsApp",
      "dock.files": "From Office Mac: Finder",

      "why.h2": "Remote apps, not a remote screen",
      "why.sub": "OpenUU can stream a single window from another device instead of its whole desktop.",
      "win.eyebrow": "Single-App Window Mode",
      "win.h3": "The remote window lands on your desktop as a real window",
      "win.desc": "Need to answer a message on your home Mac or change one line of code on the office PC? Open just that app. It sits next to your local windows at its real size, with no second menu bar and no second Dock. When you need the whole screen, switch to Full Desktop in one click.",
      "win.fig_aria": "Comparison: a traditional remote desktop window vs. OpenUU single-app windows",
      "win.old_label": "Traditional remote desktop",
      "win.old_cap": "The whole remote screen in one box: a second menu bar, a second Dock, text scaled down.",
      "win.new_label": "OpenUU",
      "win.new_cap": "Only the windows you opened, at full size, each with its own Dock icon.",
      "win.tag_local": "Local",
      "win.tag_mac": "Office Mac",
      "win.f1_k": "macOS",
      "win.f1_h": "Its own Dock icon",
      "win.f1_p": "Each remote app shows up in Cmd+Tab and Mission Control, with unread badges and notifications you can click.",
      "win.f2_k": "Windows",
      "win.f2_h": "Its own taskbar button",
      "win.f2_p": "Every remote app gets a separate AppUserModelID, so it isn't grouped under OpenUU.",
      "win.f3_k": "Browser",
      "win.f3_h": "Pop-out and Picture-in-Picture",
      "win.f3_p": "In the Web Client, any app pops out into its own OS window at the remote window's exact size (1:1), or stays on top in PiP.",
      "win.f4_k": "Input",
      "win.f4_h": "Resize by the edge, type locally",
      "win.f4_p": "Dragging a window edge resizes the remote window live. You type with your local input method, CJK included.",
      "win.f5_k": "Files",
      "win.f5_h": "Drag files between machines",
      "win.f5_p": "Drag a file from Finder on your office Mac straight into a chat app running on your home Mac.",
      "win.f6_k": "Workspace",
      "win.f6_h": "Several hosts, one screen",
      "win.f6_p": "Connect to multiple Macs, Windows PCs, Linux PCs and Android devices at once, including multi-window Android apps, and arrange them like any other window.",
      "why.c1_h3": "Audio, clipboard, shortcuts",
      "why.c1_p": "48 kHz stereo from one app or the whole screen, with no virtual audio driver and optional host mute. Text and images sync through the clipboard both ways, and Ctrl and ⌘ map automatically between Mac and Windows.",
      "why.c2_h3": "Free, 60 FPS, direct",
      "why.c2_p": "Hardware H.264/HEVC up to 60 FPS, with no paid tiers and no ads. LAN, public IPv6 and P2P paths race in parallel; the encrypted relay is used only when none get through. The LAN is still found with Clash or Surge in TUN mode.",
      "why.c3_h3": "Encrypted end to end",
      "why.c3_p": "TLS 1.3 with Ed25519 channel-bound auth and a zero-knowledge PIN proof (WebRTC DTLS in the browser). Repeated wrong passwords trigger a lockout; trusted-device lists and an optional virtual display keep the host private.",
      "why.c4_h3": "Link Check in plain language",
      "why.c4_p": "Checks a connection without interrupting it and explains in plain words whether you're direct or relayed, and why video stutters or blurs. Compares NAT type and public IPv6 on both ends, then copies an AI prompt for router IPv6 / UPnP or for DIRECT and Fake-IP bypass rules in Clash, Mihomo, Surge, Sing-box and v2rayN.",
      "why.c5_h3": "A 6-tab desktop workspace",
      "why.c5_p": "The Mac and Windows sidebar separates daily use (Remote Control, Devices, Link Check) from configuration (Security & Access, Network & Logs, Settings), with launch at login and automatic Host Mode. The Linux app includes Remote Control, Devices and Link Check too.",
      "why.c6_h3": "Control a locked Windows PC",
      "why.c6_p": "An optional SYSTEM service makes the PC reachable from boot, lets you wake the Win+L lock screen and type a password or PIN, and handles UAC prompts.",

      "mob.h3": "Control your computer from a phone, with windows fitted to the screen",
      "mob.desc": "On iPhone, iPad, Android and mobile browsers, OpenUU defaults to a Snug-style touch workspace: the host resizes windows to your phone's shape on the monitor they're already on, and puts them back afterwards. At your desk, you can also pull Android apps onto your computer as standalone windows.",
      "mob.p1": "<strong>Fitted in place, never moved:</strong> Mac and Windows hosts resize the window on its own physical display, never on a virtual one, and restore its size and font zoom after a window switch, disconnect or crash.",
      "mob.p2": "<strong>Layered navigation:</strong> a 40pt window capsule on top (tap to switch, swipe to cycle) and a 44pt thumb dock below for keyboard, right-click and gesture mode. Tablets get a 3-zone bar.",
      "mob.p3": "<strong>App Library:</strong> running apps in recent-use order with every window listed, All Apps to launch anything installed, and Pinyin search (wx → 微信).",
      "mob.p4": "<strong>Root-free Android host:</strong> click, drag, scroll and type with your local IME from your computer, with several phone apps open as separate windows.",
      "mob.pad_aria": "Mobile & tablet landscape control preview",
      "mob.tab1": "Q4_Plan.docx",
      "mob.tab2": "Chat Window",
      "mob.online": "● Connected",
      "mob.gest_title": "Window Layout × Touch Gesture, in any combination",
      "mob.gest_desc": "Window layout and touch mode are set separately, and either can change mid-session.",
      "mob.g1": "Snug Adaptive Fit",
      "mob.g2": "Touch Scroll · 60/120 Hz",
      "mob.g3": "Virtual Trackpad",
      "mob.g4": "Direct Touch",

      "web.eyebrow": "OpenUU Web · WASM + WebRTC P2P",
      "web.h2": "Remote control from any browser, nothing to install",
      "web.sub": "Enter a 9-digit device code in any browser to reach a home or office computer running OpenUU.",
      "web.f1_h": "Zero-install controller",
      "web.f1_p": "Works on borrowed laptops, locked-down work machines, and ChromeOS. Close the tab to disconnect.",
      "web.f2_h": "Direct WebRTC P2P",
      "web.f2_p": "On LAN, IPv6, and most home connections, traffic goes peer-to-peer with no relay bandwidth. If a direct path fails, it falls back to the encrypted relay.",
      "web.f3_h": "Pop-out windows & PWA",
      "web.f3_p": "Pop any remote app into its own window, keep it on top with Document Picture-in-Picture, or install it as an app in Chrome / Edge.",
      "web.cta": "Open in browser →",
      "web.req": "Best in Chrome / Edge 116+",
      "web.note": "The controller needs no install; the computer you control needs OpenUU.",
      "web.mock_aria": "Preview of the OpenUU Web workbench and a popped-out window",
      "web.mock_host": "Home Mac",
      "web.mock_full": "Full Desktop",
      "web.mock_apps": "Windows",

      "how.h2": "Connect in three simple steps",
      "how.sub": "No account registration required. Install on both devices and pair directly.",
      "how.s1_h3": "Enable \"Allow Control\" on the host",
      "how.s1_p": "Open OpenUU on the Mac, Windows PC, Linux PC, or Android device you want to reach and tap Start Host. It shows your <strong>9-digit device code</strong> and access PIN.",
      "how.s2_h3": "Enter the code on your controller",
      "how.s2_p": "On your other Mac, Windows or Linux PC, phone, or tablet: tap the discovered host directly on the same Wi-Fi, or enter the 9-digit code and PIN from anywhere.",
      "how.s3_h3": "Pick an app window or full desktop",
      "how.s3_p": "Pull out just the app you need or open the full remote desktop. Devices are saved after first pairing for 1-click reconnects.",

      "dl.h2": "Download OpenUU Free",
      "dl.sub_prefix": "Recommended installer for your device is highlighted below (latest ",
      "dl.sub_suffix": " — every native app includes 10 languages).",
      "dl.rec": "Recommended",
      "dl.mac_title": "macOS",
      "dl.mac_desc": "Both controller and host: control other Macs, Windows and Linux PCs, or let them connect back. Separate builds for Apple Silicon and Intel Macs, macOS 14+.",
      "dl.mac_btn": "Download for Mac (.dmg)",
      "dl.mac_intel": "Intel Mac (.dmg) ›",
      "dl.win_title": "Windows",
      "dl.win_desc": "Both controller and host: control Macs, Windows and Linux PCs. Optional SYSTEM service for lock-screen and UAC control. Installer or portable zip for Windows 10 / 11 (64-bit).",
      "dl.win_btn": "Download Installer (.exe)",
      "dl.win_zip": "Portable version (.zip) ›",
      "dl.linux_title": "Linux",
      "dl.linux_desc": "Native client and host on X11 and GNOME Wayland (single-app windows and full desktop). For Ubuntu 24.04+, Debian, Linux Mint 22.3+ and other 64-bit distros (x86_64 & ARM64).",
      "dl.linux_btn": "Download .deb (x64)",
      "dl.linux_tar": "Portable (.tar.gz) ›",
      "dl.linux_arm64": "ARM64 (.deb) ›",
      "dl.win_fallback": "Currently serving {ver}; the {latest} Windows build is coming soon",
      "dl.and_title": "Android Phone / Tablet",
      "dl.and_desc": "Control computers and other phones, or act as a host: Basic Full-Screen works right away, and Enhanced Multi-Window puts several phone apps on your desktop as separate windows (Android 8.0+).",
      "dl.and_btn": "Download Android (.apk)",
      "dl.ios_title": "iPhone / iPad",
      "dl.ios_desc": "Control your Mac, Windows or Linux PC from iPhone or iPad. Provided as an unsigned .ipa you can install yourself with AltStore, SideStore, or Sideloadly.",
      "dl.ios_warn": "OpenUU has <strong>never been on the App Store</strong>. Any app there using this name is fake; do not download or pay for it.",
      "dl.ios_btn": "Download Package (.ipa)",
      "dl.web_title": "Browser / Web",
      "dl.web_desc": "Zero-install controller that connects to remote computers from Chrome, Edge, Safari 26+, or Firefox. In Chrome / Edge 116+ you can install it as a PWA and pop windows out.",
      "dl.web_btn": "Open in browser →",
      "dl.web_zip": "Self-host bundle (.zip) ›",
      "dl.mirror.label": "Download mirror",
      "dl.mirror.testing": "Testing mirrors to find the fastest download…",
      "dl.mirror.auto": "Fastest mirror selected: {name} · {ms} ms",
      "dl.mirror.manual": "Downloading via {name}",
      "dl.mirror.failed": "Couldn't test mirrors — downloading via {name}",
      "dl.mirror.fastest": "Fastest",
      "dl.mirror.unreachable": "Unreachable",
      "dl.mirror.untested": "Not tested",
      "dl.mirror.ms": "{ms} ms",
      "dl.mirror.retest": "Re-test",
      "dl.mirror.retest_title": "Test all download mirrors again",
      "dl.sub_q": "Looking for older releases, SHA-256 checksums, or building from source?",
      "dl.sub_rel": "All GitHub Releases ›",

      "faq.h2": "FAQ",
      "faq.q1": "Why does macOS or Windows show a security prompt on first launch?",
      "faq.a1_intro": 'OpenUU is an independent free open-source project (all source code is public) without paid Apple/Microsoft code-signing certificates yet, so this first-run warning is expected.<br /><strong>Windows:</strong> Run <code>OpenUU-*-Setup.exe</code> (or extract and run <code>OpenUU.exe</code>). If Windows SmartScreen appears, click <strong>"More info" → "Run anyway"</strong>. (To control elevated admin windows, click "Restart as Admin" inside Settings.)<br /><strong>macOS (Option 1):</strong> Click "Done" on the prompt, then open <strong>System Settings → Privacy &amp; Security</strong> and click <strong>"Open Anyway"</strong> at the bottom.<br /><strong>macOS (Option 2, fastest):</strong> Drag OpenUU into Applications, open Terminal, and run:',
      "faq.copy_cmd": "Copy Command",
      "faq.copied": "Copied",
      "faq.q2": "How does Android Host work? Can I pull multiple phone apps as separate desktop windows?",
      "faq.a2": "Android Host has <strong>two modes</strong>, and neither needs a USB cable or helper app:<ul class=\"faq-list\"><li><strong>Basic Full-Screen (no setup):</strong> Enable the OpenUU Accessibility Service and tap Start Host to view and control the whole phone screen from your Mac or PC.</li><li><strong>Enhanced Multi-Window (recommended):</strong> Switch to Enhanced Multi-Window on the Host tab and pair once via Android 11+ Wireless Debugging by entering a 6-digit code in the notification shade (lasts until reboot; one tap on rooted devices).</li><li><strong>Once active:</strong> No screen-recording prompt or accessibility grant is needed, and you can open several Android apps as separate desktop windows at once. Dual-app clones get their own icons.</li></ul>",
      "faq.q3": "Is OpenUU really 100% free? Will there be paywalls or speed limits?",
      "faq.a3": "Yes. It is free, with no VIP tiers and no artificial caps on resolution or FPS. When the network allows, devices connect peer-to-peer at full line speed. All source code is public for anyone to review.",
      "faq.q4": "Is remote access secure? Could someone guess my 9-digit code?",
      "faq.a4": "Connecting requires both the 9-digit device code and your access PIN. The PIN is checked with a zero-knowledge proof, so it is never sent in plain text, and repeated wrong attempts trigger a temporary lockout. Native apps encrypt sessions with TLS 1.3 and Ed25519 channel-bound authentication; the web client's direct WebRTC connection is encrypted with DTLS. When traffic goes through a relay, the relay only forwards ciphertext and cannot see your screen.",
      "faq.q5": "Advanced: Can I self-host my own signaling & relay servers?",
      "faq.a5_intro": "OpenUU works over the internet with no setup. If you want fully private infrastructure for your team or homelab, see the <code>deploy/</code> directory in the repository, or paste the prompt below into your AI coding assistant:",
      "faq.copy_prompt": "Copy AI Deploy Prompt",
      "faq.q6": "How do I switch between the Stable and Beta update channels?",
      "faq.a6": "In the Mac, Windows, Linux, Android, or iPhone / iPad app, go to <strong>Settings → Update Channel</strong> and pick <strong>Stable (Recommended)</strong> or <strong>Beta (Experimental)</strong>. Beta builds get new features earlier and show an orange <strong>BETA</strong> badge next to the version. If you switch back to Stable, you will be offered the next stable release as usual. Downloads on this page are always Stable.",
      "faq.q7": "Which browsers does the web client support? Can it help me skip OS security prompts?",
      "faq.a7": "The web client (<code>/web/</code>) is a zero-install controller for current Chrome, Edge, Safari 26+, and Firefox. Chrome / Edge 116+ also support always-on-top Picture-in-Picture and PWA install. If you only need to control another computer and would rather not deal with first-run macOS / Windows security prompts, use the web client. The computer you control still needs OpenUU installed. You can also download <code>Web-Client.zip</code> and host it on your own server.",

      "oss.title": "Enjoying OpenUU? Give us a Star on GitHub!",
      "oss.desc": "OpenUU is free, open source, and ad-free, with apps for Mac, Windows, Linux, iPhone / iPad, Android, and the browser. Star the repo to follow updates or report problems in Issues.",
      "oss.star_btn": "Star on GitHub",
      "oss.issue_btn": "Feedback / Issues",

      "notice.strip_aria": "Official channels and anti-fraud notice",
      "notice.strip": "OpenUU has <strong>never been on the Apple App Store</strong>. Any listing there is not ours, so beware of scams.",
      "notice.strip_cta": "Verify official channels ›",
      "notice.title": "Official Channels & Anti-Fraud Notice",
      "notice.sub": "To keep your devices and money safe, get OpenUU and news about it only from the channels below.",
      "notice.alert": "OpenUU has <strong>never been published on the Apple App Store</strong>, so beware of scams. Apart from the official channels below, no other website, app, account, or group is affiliated with this project.",
      "notice.repo_label": "Source code",
      "notice.site_label": "Official website",
      "notice.contact_label": "Only contact channel",
      "notice.contact_hint": "GitHub Issues only. Any other contact claiming to be official is not genuine.",
      "notice.group_label": "Community groups",
      "notice.group_desc": "Available only inside the desktop app downloaded from this website, via the <strong>Community</strong> entry. Only the group and group owner shown there are genuine.",
      "notice.issue_label": "Official notice",
      "notice.issue_link": "Pinned GitHub notice #66 ↗",

      "footer.tagline": "OpenUU · Free Open-Source Remote Control",
      "footer.gh": "GitHub Repository",
      "footer.releases": "All Releases",
      "footer.issues": "Feedback",
      "footer.notice": "Official Channels & Anti-Fraud",
      "footer.privacy": "Privacy Policy",
      "footer.health": "Checking service status",
      "footer.health_ok": "Service online",
      "footer.health_ok_title": "Signaling service online · {ms} ms response",
      "footer.health_down": "Status unknown",
      "footer.health_down_title": "Signaling service (/health) is unreachable right now",

      "self_host_prompt": `Please help me deploy a private OpenUU WAN Signaling (Coord) and Traversal Relay server.
Repository: https://github.com/onekb/OpenUU (please review the deploy/ directory and README.md first).

Requirements:
1. For VPS deployment, follow \`deploy/docker-compose.yml\`, \`deploy/Dockerfile.coord\`, and \`deploy/Caddyfile\`; for zero-exposed-IP deployment, follow \`deploy/cloudflare-worker\` and \`deploy/cloudflare-relay-worker\` (Cloudflare Workers + D1 + Tunnel).
2. Confirm my server SSH details and DNS records for the Coord / Relay subdomains (or IP self-signed / Cloudflare mode) before making changes.
3. Build and start the services, issue HTTPS certificates, open required ports (TCP 80/443, UDP 443/3478/7842), configure the relay Bearer Token, and verify \`/health\` responds normally.
4. When done, output the three values to paste into OpenUU's "Network & Logs" tab: Signaling (Coord URL), Traversal (Relay URL), and Relay Auth Token.`
    }
  };

  const I18N_ASSET_VER = "20261216-1";
  let currentLang = detectInitialLang();
  const pendingLoads = {};

  async function ensureLangLoaded(lang) {
    if (DICT[lang]) return true;
    if (pendingLoads[lang]) return pendingLoads[lang];
    pendingLoads[lang] = fetch(`/i18n/${encodeURIComponent(lang)}.json?v=${I18N_ASSET_VER}`, { cache: "no-cache" })
      .then((resp) => {
        if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
        return resp.json();
      })
      .then((pack) => {
        if (pack && typeof pack === "object") {
          DICT[lang] = pack;
          return true;
        }
        return false;
      })
      .catch(() => false)
      .finally(() => {
        delete pendingLoads[lang];
      });
    return pendingLoads[lang];
  }

  function t(key, vars) {
    const pack = DICT[currentLang] || DICT["en"] || DICT["zh-Hans"];
    let val = pack[key];
    if (val === undefined) val = DICT["en"][key] ?? DICT["zh-Hans"][key] ?? key;
    if (vars && typeof val === "string") {
      Object.entries(vars).forEach(([k, v]) => {
        val = val.replaceAll(`{${k}}`, String(v));
      });
    }
    return val;
  }

  function applyDom(lang) {
    const htmlLang = t("html.lang");
    document.documentElement.lang = htmlLang;
    document.documentElement.dataset.lang = lang;
    document.title = t("page.title");

    const desc = document.querySelector('meta[name="description"]');
    if (desc) desc.setAttribute("content", t("page.desc"));
    const ogTitle = document.querySelector('meta[property="og:title"]');
    if (ogTitle) ogTitle.setAttribute("content", t("og.title"));
    const ogDesc = document.querySelector('meta[property="og:description"]');
    if (ogDesc) ogDesc.setAttribute("content", t("og.desc"));

    document.querySelectorAll("[data-i18n]").forEach((el) => {
      const k = el.getAttribute("data-i18n");
      if (k) el.textContent = t(k);
    });
    document.querySelectorAll("[data-i18n-html]").forEach((el) => {
      const k = el.getAttribute("data-i18n-html");
      if (k) el.innerHTML = t(k);
    });
    document.querySelectorAll("[data-i18n-title]").forEach((el) => {
      const k = el.getAttribute("data-i18n-title");
      if (k) el.setAttribute("title", t(k));
    });
    document.querySelectorAll("[data-i18n-aria]").forEach((el) => {
      const k = el.getAttribute("data-i18n-aria");
      if (k) el.setAttribute("aria-label", t(k));
    });
    document.querySelectorAll("[data-i18n-label]").forEach((el) => {
      const k = el.getAttribute("data-i18n-label");
      if (k) el.setAttribute("data-label", t(k));
    });
    document.querySelectorAll("[data-i18n-alt]").forEach((el) => {
      const k = el.getAttribute("data-i18n-alt");
      if (k) el.setAttribute("alt", t(k));
    });

    const curFull = document.getElementById("lang-current-label");
    if (curFull) curFull.textContent = t("lang.label");
    const curShort = document.getElementById("lang-current-short");
    if (curShort) curShort.textContent = t("lang.short");

    document.querySelectorAll("[data-lang-opt]").forEach((btn) => {
      const active = btn.getAttribute("data-lang-opt") === lang;
      btn.classList.toggle("active", active);
      btn.setAttribute("aria-checked", active ? "true" : "false");
    });
  }

  async function setLang(raw, persist = true) {
    const next = normalizeLang(raw) || "zh-Hans";
    if (!DICT[next]) {
      const ok = await ensureLangLoaded(next);
      if (!ok) {
        currentLang = "en";
        applyDom("en");
        window.dispatchEvent(new CustomEvent("openuu:langchange", { detail: { lang: "en" } }));
        return;
      }
    }
    currentLang = next;
    if (persist) {
      try {
        window.localStorage.setItem(STORAGE_KEY, next);
      } catch {}
    }
    applyDom(next);
    window.dispatchEvent(new CustomEvent("openuu:langchange", { detail: { lang: next } }));
  }

  function initSwitcher() {
    const wrap = document.getElementById("lang-switch");
    const toggle = document.getElementById("lang-toggle");
    const menu = document.getElementById("lang-menu");
    if (!wrap || !toggle || !menu) return;

    const opts = Array.from(menu.querySelectorAll("[data-lang-opt]"));

    function focusOpt(idx) {
      if (!opts.length) return;
      opts[(idx + opts.length) % opts.length].focus();
    }

    function openMenu(focusActive) {
      menu.hidden = false;
      toggle.setAttribute("aria-expanded", "true");
      if (focusActive) {
        const activeIdx = opts.findIndex((o) => o.classList.contains("active"));
        focusOpt(activeIdx >= 0 ? activeIdx : 0);
      }
    }

    function closeMenu(restoreFocus) {
      menu.hidden = true;
      toggle.setAttribute("aria-expanded", "false");
      if (restoreFocus) toggle.focus();
    }

    toggle.addEventListener("click", (e) => {
      e.stopPropagation();
      if (menu.hidden) openMenu(e.detail === 0);
      else closeMenu(false);
    });

    toggle.addEventListener("keydown", (e) => {
      if (e.key === "ArrowDown" || e.key === "ArrowUp") {
        e.preventDefault();
        openMenu(true);
      }
    });

    opts.forEach((btn) => {
      btn.addEventListener("click", (e) => {
        e.stopPropagation();
        const code = btn.getAttribute("data-lang-opt");
        if (code) setLang(code, true);
        closeMenu(true);
      });
    });

    menu.addEventListener("keydown", (e) => {
      const idx = opts.indexOf(document.activeElement);
      if (e.key === "ArrowDown") {
        e.preventDefault();
        focusOpt(idx + 1);
      } else if (e.key === "ArrowUp") {
        e.preventDefault();
        focusOpt(idx - 1);
      } else if (e.key === "Home") {
        e.preventDefault();
        focusOpt(0);
      } else if (e.key === "End") {
        e.preventDefault();
        focusOpt(opts.length - 1);
      } else if (e.key === "Tab") {
        closeMenu(false);
      }
    });

    document.addEventListener("click", (e) => {
      if (!menu.hidden && !wrap.contains(e.target)) closeMenu(false);
    });
    document.addEventListener("keydown", (e) => {
      if (e.key === "Escape" && !menu.hidden) closeMenu(true);
    });
  }

  window.OpenUUI18n = {
    SUPPORTED,
    t,
    getLang: () => currentLang,
    setLang,
    init: () => {
      initSwitcher();
      if (DICT[currentLang]) {
        applyDom(currentLang);
      } else {
        const target = currentLang;
        currentLang = "en";
        applyDom("en");
        setLang(target, false);
      }
    }
  };
})();
