import { i18n } from '@kit.LocalizationKit';

export class LanguageOption {
  code: string = '';
  label: string = '';

  constructor(code: string, label: string) {
    this.code = code;
    this.label = label;
  }
}

export const SUPPORTED_LANGUAGES: Array<LanguageOption> = [
  new LanguageOption('auto', 'System / 跟随系统'),
  new LanguageOption('zh-CN', '简体中文'),
  new LanguageOption('zh-TW', '繁體中文'),
  new LanguageOption('en', 'English'),
  new LanguageOption('ja', '日本語'),
  new LanguageOption('ko', '한국어'),
  new LanguageOption('de', 'Deutsch'),
  new LanguageOption('es', 'Español'),
  new LanguageOption('fr', 'Français'),
  new LanguageOption('pt-BR', 'Português (BR)'),
  new LanguageOption('ru', 'Русский')
];

const ZH_CN: Record<string, string> = {
  'quality.auto': '自动',
  'quality.auto.detail': '视口动态清晰度',
  'quality.high': '高清',
  'quality.high.detail': '极致文字锐度',
  'quality.balanced': '均衡',
  'quality.balanced.detail': '清晰与流畅兼顾',
  'quality.smooth': '流畅',
  'quality.smooth.detail': '弱网低延迟优先',
  'quality.locked': '锁原画',
  'quality.locked.detail': '固定原画分辨率（长边最高 2560 像素），弱网时优先降帧。',
  'app.subtitle': '窗口独立远程 & 自适应触控工作台',
  'nav.remote': '远程控制',
  'nav.devices': '设备列表',
  'nav.diag': '链路检测',
  'nav.network': '网络与日志',
  'nav.settings': '设置',
  'conn.title': '连接远程电脑或安卓设备',
  'conn.target_ph': '输入 9 位设备码、IP:端口 或 openuu:// 连接串',
  'conn.pin_ph': '访问密码（已信任设备可留空）',
  'conn.btn_connect': '立即连接',
  'conn.btn_connecting': '正在连接...',
  'conn.btn_disconnect': '断开连接',
  'conn.lan_title': '同一局域网自动发现',
  'lan.title': '同一局域网自动发现',
  'conn.lan_empty': '正在通过 mDNS 扫描局域网内的 OpenUU 被控端...',
  'conn.save_device': '保存到设备簿',
  'session.apps_title': '远端软件与窗口（点击单独拉取窗口）',
  'apps.title': '远端应用与窗口',
  'apps.running': '运行中',
  'apps.installed': '全部应用',
  'apps.full_desktop': '打开远程桌面',
  'apps.search_ph': '搜索远端应用名称或包名...',
  'devices.probe_all': '刷新在线状态',
  'devices.empty': '暂无已保存的设备，连接成功后会自动加入设备列表。',
  'settings.language': '界面语言与布局',
  'settings.layout': '界面形态模式',
  'settings.prefer_hevc': '优先使用 HEVC (H.265) 硬件解码',
  'settings.audio': '接收远端软件立体声音频',
  'settings.mute_host': '远控期间被控端自动静音',
  'settings.ctrl_to_cmd': '控制 Mac 时自动将 Ctrl 映射为 ⌘ Command',
  'settings.clipboard_sync': '双向剪贴板文本自动同步',
  'settings.about': '关于 OpenUU',
  'settings.website': '官方网站',
  'settings.copy_url': '复制网址',
  'settings.copied_url': '已复制官方网站地址',
  'session.full_desktop': '整屏桌面',
  'session.full_desktop_sub': '传输远端整块显示器画面',
  'session.running_tab': '运行中',
  'session.installed_tab': '全部应用',
  'session.search_ph': '搜索应用名称或包名...',
  'session.popout_pc': '独立系统窗口打开',
  'session.open_inline': '工作台内打开',
  'session.new_win': '新建窗口',
  'session.close_win': '关闭窗口',
  'session.quit_app': '退出应用',
  'session.force_quit': '强制退出',
  'session.refresh_apps': '刷新列表',
  'session.keyframe': '刷新画面',
  'session.send_file': '发送文件',
  'session.clipboard_push': '同步剪贴板',
  'session.privacy_screen': '被控端隐私黑屏',
  'snug.layout_snug': '自适应窗口',
  'snug.layout_keep': '保持原窗口布局',
  'snug.touch_scroll': '单指滚动',
  'snug.touch_trackpad': '虚拟触控板',
  'snug.touch_direct': '直接触控',
  'snug.dock_gesture': '触控手势',
  'snug.dock_layout': '窗口布局',
  'snug.dock_kbd': '键盘',
  'snug.dock_rclick': '右键',
  'snug.dock_more': '更多',
  'snug.density': '视野密度',
  'snug.overflow_scale': '高度不足：等比缩放',
  'snug.overflow_width': '高度不足：保持宽度',
  'snug.restore_all': '立即还原被控端所有窗口',
  'snug.font_zoom': '远端字号缩放',
  'dev.saved_title': '已保存设备簿',
  'dev.probe_btn': '刷新在线状态',
  'dev.trusted_title': '已信任设备白名单',
  'dev.empty': '暂无保存的设备，连接成功后可一键加入设备簿',
  'dev.online': '在线',
  'dev.offline': '离线 / 未响应',
  'dev.remove': '移除',
  'diag.title': '白话版五层链路检测',
  'diag.desc': '在不踢掉现有远控会话的前提下，探测局域网、IPv6、STUN P2P 与中继路径质量。',
  'diag.run_target': '开始检测目标设备',
  'diag.run_active': '检测当前会话链路',
  'diag.cancel': '取消检测',
  'diag.copy_ai': '复制路由器 IPv6 / 代理直连 AI 修复提示词',
  'net.wan_title': '寻址与中继服务器配置',
  'net.coord_url': '信令寻址节点 URL',
  'net.relay_url': '中继节点 URL',
  'net.relay_token': '中继鉴权令牌',
  'net.save': '保存并生效',
  'net.logs_title': '运行日志',
  'tail.subtitle': '复用系统已连接的 Tailscale 组网直连同网设备',
  'tail.enable': '启用系统 Tailscale',
  'tail.only': '仅通过 Tailscale 连接',
  'tail.hint': '请先在系统 Tailscale 应用中登录并连接。开启 MagicDNS 后，可用 9 位设备码和访问密码匹配同一网络的设备，也可直接输入 Tailscale IP。',
  'tail.auto': '自动模式：同时尝试常规线路，连接后显示实际使用的线路。',
  'tail.strict': '仅 Tailscale 模式：必要时通过 OpenUU 寻址服务核对身份，远控和音视频仅走 Tailscale，失败时不切换线路。',
  'tail.vpn': '未检测到 Tailscale 网络。请先在 Tailscale 应用中连接，并允许 OpenUU 使用该网络。',
  'tail.dns': '无法解析 Tailscale 设备。请检查 MagicDNS 和网络连接。',
  'tail.peer': '未匹配到唯一设备。请确认两端在同一 Tailscale 网络，或直接输入对方的 Tailscale IP。',
  'tail.mismatch': 'Tailscale 设备身份不符，已停止连接。',
  'tail.lookup': '设备码查询失败，请检查寻址服务或直接输入 Tailscale IP。',
  'tail.checking': '正在匹配 Tailscale 设备…',
  'set.lang': '界面语言',
  'set.ui_mode': '界面形态模式',
  'set.ui_auto': '自动（手机自适应 / 电脑多窗口）',
  'set.ui_desktop': '桌面多窗口工作台（PC / 平板）',
  'set.ui_mobile': '移动自适应触控工作台',
  'set.quality': '视频画质与帧率档位',
  'set.q_auto': '自动自适应（60 FPS）',
  'set.q_high': '原画高清（60 FPS）',
  'set.q_bal': '均衡流畅（45 FPS）',
  'set.q_smooth': '省流顺滑（30 FPS）',
  'set.q_low': '弱网极速（20 FPS）',
  'set.hevc': '优先使用 HEVC (H.265) 硬件解码',
  'set.audio': '接收远端软件立体声音频',
  'set.mute_host': '远控期间被控端自动静音',
  'set.ctrl_cmd': '控制 Mac 时自动将 Ctrl 映射为 ⌘ Command',
  'set.clipboard': '双向剪贴板文本自动同步',
  'set.spawn_win': '鸿蒙电脑默认以独立任务栏窗口打开远端软件'
};

const ZH_TW: Record<string, string> = {
  'quality.auto': '自動',
  'quality.auto.detail': '動態調整清晰度',
  'quality.high': '高清',
  'quality.high.detail': '優先顯示銳利文字',
  'quality.balanced': '均衡',
  'quality.balanced.detail': '兼顧清晰與流暢',
  'quality.smooth': '流暢',
  'quality.smooth.detail': '弱網時優先降低延遲',
  'quality.locked': '鎖原畫',
  'quality.locked.detail': '固定原畫解析度（長邊最高 2560 像素），網路不穩時優先降低幀率。',
  'app.subtitle': '視窗獨立遠端 & 自適應觸控工作台',
  'nav.remote': '遠端控制',
  'nav.devices': '裝置列表',
  'nav.diag': '鏈路檢測',
  'nav.network': '網路與日誌',
  'nav.settings': '設定',
  'conn.title': '連線遠端電腦或 Android 裝置',
  'conn.target_ph': '輸入 9 位裝置碼、IP:連接埠 或 openuu:// 連線字串',
  'conn.pin_ph': '存取密碼（已信任裝置可留空）',
  'conn.btn_connect': '立即連線',
  'conn.btn_connecting': '正在連線...',
  'conn.btn_disconnect': '中斷連線',
  'conn.lan_title': '同一區域網路自動探索',
  'session.full_desktop': '整螢幕桌面',
  'snug.layout_snug': '自適應視窗',
  'snug.layout_keep': '保持原視窗佈局',
  'snug.touch_scroll': '單指捲動',
  'snug.touch_trackpad': '虛擬觸控板',
  'snug.touch_direct': '直接觸控',
  'settings.about': '關於 OpenUU',
  'settings.website': '官方網站',
  'settings.copy_url': '複製網址',
  'settings.copied_url': '已複製官方網站位址',
  'tail.subtitle': '複用系統已連線的 Tailscale 組網直連同網裝置',
  'tail.enable': '啟用系統 Tailscale',
  'tail.only': '僅透過 Tailscale 連線',
  'tail.hint': '請先在系統 Tailscale App 登入並連線。開啟 MagicDNS 後，可用 9 位裝置碼與存取密碼配對同一網路的裝置，也可輸入 Tailscale IP。',
  'tail.auto': '自動模式：同時嘗試一般線路，連線後顯示實際使用的線路。',
  'tail.strict': '僅 Tailscale 模式：必要時透過 OpenUU 尋址服務核對身分，遠端控制與影音僅走 Tailscale，失敗時不切換線路。',
  'tail.vpn': '未偵測到 Tailscale 網路。請先在 Tailscale App 連線並允許 OpenUU 使用該網路。',
  'tail.dns': '無法解析 Tailscale 裝置。請檢查 MagicDNS 與網路連線。',
  'tail.peer': '找不到唯一裝置。請確認兩端在同一 Tailscale 網路，或直接輸入對方的 Tailscale IP。',
  'tail.mismatch': 'Tailscale 裝置身分不符，已停止連線。',
  'tail.lookup': '裝置碼查詢失敗，請檢查尋址服務或輸入 Tailscale IP。',
  'tail.checking': '正在比對 Tailscale 裝置…',
  'set.lang': '介面語言'
};

const EN: Record<string, string> = {
  'quality.auto': 'Auto',
  'quality.auto.detail': 'Adapt to network conditions',
  'quality.high': 'High',
  'quality.high.detail': 'Sharper text',
  'quality.balanced': 'Balanced',
  'quality.balanced.detail': 'Balance clarity and motion',
  'quality.smooth': 'Smooth',
  'quality.smooth.detail': 'Low latency on slow connections',
  'quality.locked': 'Locked Original',
  'quality.locked.detail': 'Keep the original resolution (up to 2560 px on the long edge) and lower the frame rate on slow connections.',
  'app.subtitle': 'Single-Window Remote & Adaptive Touch Workbench',
  'nav.remote': 'Remote Control',
  'nav.devices': 'Devices',
  'nav.diag': 'Link Health',
  'nav.network': 'Network & Logs',
  'nav.settings': 'Settings',
  'conn.title': 'Connect to Remote Computer or Android',
  'conn.target_ph': '9-digit code, IP:port, or openuu:// ticket',
  'conn.pin_ph': 'Access password (blank if trusted)',
  'conn.btn_connect': 'Connect',
  'conn.btn_connecting': 'Connecting...',
  'conn.btn_disconnect': 'Disconnect',
  'conn.lan_title': 'Local Network Auto-Discovery',
  'lan.title': 'Local Network Auto-Discovery',
  'conn.lan_empty': 'Scanning LAN via mDNS for OpenUU hosts...',
  'conn.save_device': 'Save Device',
  'session.apps_title': 'Remote Apps & Windows',
  'apps.title': 'Remote Apps & Windows',
  'apps.running': 'Running',
  'apps.installed': 'All Apps',
  'apps.full_desktop': 'Full Desktop',
  'apps.search_ph': 'Search remote app name or bundle ID...',
  'devices.probe_all': 'Refresh Online Status',
  'devices.empty': 'No saved devices yet. Connected hosts are saved automatically.',
  'settings.language': 'Language & Layout',
  'settings.layout': 'Workspace Form Factor',
  'settings.prefer_hevc': 'Prefer HEVC (H.265) Hardware Decode',
  'settings.audio': 'Stream Remote Stereo Audio',
  'settings.mute_host': 'Mute Remote Host Speakers While Connected',
  'settings.ctrl_to_cmd': 'Map Ctrl to ⌘ Command When Controlling macOS',
  'settings.clipboard_sync': 'Bidirectional Clipboard Text Sync',
  'settings.about': 'About OpenUU',
  'settings.website': 'Official Website',
  'settings.copy_url': 'Copy URL',
  'settings.copied_url': 'Copied official website URL',
  'session.full_desktop': 'Full Desktop',
  'session.full_desktop_sub': 'Stream the entire remote monitor',
  'session.running_tab': 'Running',
  'session.installed_tab': 'All Apps',
  'session.search_ph': 'Search app name or bundle ID...',
  'session.popout_pc': 'Open as OS Window',
  'session.open_inline': 'Open in Workbench',
  'session.new_win': 'New Window',
  'session.close_win': 'Close Window',
  'session.quit_app': 'Quit App',
  'session.force_quit': 'Force Quit',
  'session.refresh_apps': 'Refresh',
  'session.keyframe': 'Refresh Frame',
  'session.send_file': 'Send File',
  'session.clipboard_push': 'Push Clipboard',
  'session.privacy_screen': 'Host Privacy Blank',
  'snug.layout_snug': 'Adaptive Window',
  'snug.layout_keep': 'Keep Original Layout',
  'snug.touch_scroll': '1-Finger Scroll',
  'snug.touch_trackpad': 'Virtual Trackpad',
  'snug.touch_direct': 'Direct Touch',
  'snug.dock_gesture': 'Gesture',
  'snug.dock_layout': 'Layout',
  'snug.dock_kbd': 'Keyboard',
  'snug.dock_rclick': 'Right Click',
  'snug.dock_more': 'More',
  'snug.density': 'Viewport Density',
  'snug.overflow_scale': 'Overflow: Fit Scale',
  'snug.overflow_width': 'Overflow: Keep Width',
  'snug.restore_all': 'Restore All Host Windows Now',
  'snug.font_zoom': 'Remote Font Zoom',
  'dev.saved_title': 'Saved Device Book',
  'dev.probe_btn': 'Probe Online Status',
  'dev.trusted_title': 'Trusted Peers',
  'dev.empty': 'No saved devices yet. Connect to add one.',
  'dev.online': 'Online',
  'dev.offline': 'Offline',
  'dev.remove': 'Remove',
  'diag.title': 'Plain-Language 5-Layer Link Health',
  'diag.desc': 'Probes LAN, IPv6, STUN P2P, and Relay quality without interrupting active sessions.',
  'diag.run_target': 'Diagnose Target',
  'diag.run_active': 'Diagnose Active Session',
  'diag.cancel': 'Cancel',
  'diag.copy_ai': 'Copy Router IPv6 / Proxy Bypass AI Prompt',
  'net.wan_title': 'Signaling & Relay Servers',
  'net.coord_url': 'Coordination URL',
  'net.relay_url': 'Relay URL',
  'net.relay_token': 'Relay Auth Token',
  'net.save': 'Save & Apply',
  'net.logs_title': 'Runtime Logs',
  'tail.subtitle': 'Route remote sessions over your active system Tailscale VPN',
  'tail.enable': 'Use System Tailscale',
  'tail.only': 'Tailscale Only',
  'tail.hint': 'Connect in the Tailscale app first. With MagicDNS, use your 9-digit code and password to find a device on the same tailnet, or enter its Tailscale IP.',
  'tail.auto': 'Automatic: OpenUU also tries its usual routes and shows which one connected.',
  'tail.strict': 'Tailscale only: OpenUU may look up device identity; control, audio, and video stay on Tailscale with no fallback.',
  'tail.vpn': 'Connect the Tailscale app and allow OpenUU to use its VPN.',
  'tail.dns': 'Check MagicDNS and the connection in the Tailscale app.',
  'tail.peer': 'No unique match. Check that both devices are on the same tailnet or enter the remote Tailscale IP.',
  'tail.mismatch': 'Tailscale identity mismatch. Connection stopped.',
  'tail.lookup': 'Device lookup failed. Check the coordinator or enter the Tailscale IP.',
  'tail.checking': 'Matching Tailscale device…',
  'set.lang': 'Language',
  'set.ui_mode': 'Workspace Form Factor',
  'set.ui_auto': 'Auto (Mobile Adaptive / PC Multi-Window)',
  'set.ui_desktop': 'Desktop Multi-Window Workbench',
  'set.ui_mobile': 'Mobile Adaptive Touch Workbench',
  'set.quality': 'Video Quality & Frame Rate',
  'set.q_auto': 'Auto Adaptive (60 FPS)',
  'set.q_high': 'High Fidelity (60 FPS)',
  'set.q_bal': 'Balanced (45 FPS)',
  'set.q_smooth': 'Smooth Saver (30 FPS)',
  'set.q_low': 'Low Bandwidth (20 FPS)',
  'set.hevc': 'Prefer HEVC (H.265) Hardware Decode',
  'set.audio': 'Stream Remote Stereo Audio',
  'set.mute_host': 'Mute Remote Host Speakers While Connected',
  'set.ctrl_cmd': 'Map Ctrl to ⌘ Command When Controlling macOS',
  'set.clipboard': 'Bidirectional Clipboard Text Sync',
  'set.spawn_win': 'Open Remote Apps as Native Taskbar Windows on PC'
};

const JA: Record<string, string> = {
  'quality.locked': '解像度固定',
  'quality.locked.detail': '元の解像度（長辺最大 2560 ピクセル）を維持し、回線が遅いときはフレームレートを下げます。',
  'nav.remote': 'リモート制御',
  'nav.devices': 'デバイス一覧',
  'nav.diag': '回線診断',
  'nav.network': 'ネットワークとログ',
  'nav.settings': '設定',
  'conn.btn_connect': '接続',
  'conn.btn_disconnect': '切断',
  'session.full_desktop': 'デスクトップ全体',
  'snug.layout_snug': '自動フィット',
  'snug.touch_scroll': '1本指スクロール',
  'snug.touch_trackpad': '仮想トラックパッド',
  'snug.touch_direct': 'ダイレクトタッチ'
};

const KO: Record<string, string> = {
  'quality.locked': '원본 고정',
  'quality.locked.detail': '원본 해상도(긴 변 최대 2560픽셀)를 유지하고 연결이 느리면 프레임 속도를 낮춥니다.',
  'nav.remote': '원격 제어',
  'nav.devices': '기기 목록',
  'nav.diag': '연결 진단',
  'nav.network': '네트워크 및 로그',
  'nav.settings': '설정',
  'conn.btn_connect': '연결',
  'conn.btn_disconnect': '연결 해제',
  'session.full_desktop': '전체 데스크톱',
  'snug.layout_snug': '맞춤 창',
  'snug.touch_scroll': '한 손가락 스크롤',
  'snug.touch_trackpad': '가상 트랙패드',
  'snug.touch_direct': '직접 터치'
};

const DE: Record<string, string> = {
  'quality.locked': 'Auflösung fixieren',
  'quality.locked.detail': 'Behält die Originalauflösung bei (lange Seite bis 2560 px) und senkt bei langsamer Verbindung die Bildrate.',
  'nav.remote': 'Fernsteuerung',
  'nav.devices': 'Geräte',
  'nav.diag': 'Verbindungstest',
  'nav.network': 'Netzwerk & Logs',
  'nav.settings': 'Einstellungen',
  'conn.btn_connect': 'Verbinden',
  'conn.btn_disconnect': 'Trennen',
  'session.full_desktop': 'Ganzer Desktop'
};

const ES: Record<string, string> = {
  'quality.locked': 'Resolución fija',
  'quality.locked.detail': 'Mantiene la resolución original (hasta 2560 px en el lado largo) y reduce los FPS si la conexión es lenta.',
  'nav.remote': 'Control remoto',
  'nav.devices': 'Dispositivos',
  'nav.diag': 'Diagnóstico',
  'nav.network': 'Red y registros',
  'nav.settings': 'Ajustes',
  'conn.btn_connect': 'Conectar',
  'conn.btn_disconnect': 'Desconectar',
  'session.full_desktop': 'Escritorio completo'
};

const FR: Record<string, string> = {
  'quality.locked': 'Résolution fixe',
  'quality.locked.detail': 'Conserve la résolution d’origine (jusqu’à 2560 px sur le côté long) et réduit la fréquence d’images si la connexion ralentit.',
  'nav.remote': 'Contrôle à distance',
  'nav.devices': 'Appareils',
  'nav.diag': 'Diagnostic réseau',
  'nav.network': 'Réseau et journaux',
  'nav.settings': 'Paramètres',
  'conn.btn_connect': 'Connecter',
  'conn.btn_disconnect': 'Déconnecter',
  'session.full_desktop': 'Bureau complet'
};

const PT_BR: Record<string, string> = {
  'quality.locked': 'Resolução fixa',
  'quality.locked.detail': 'Mantém a resolução original (até 2560 px no lado maior) e reduz a taxa de quadros em conexões lentas.',
  'nav.remote': 'Controle Remoto',
  'nav.devices': 'Dispositivos',
  'nav.diag': 'Diagnóstico',
  'nav.network': 'Rede e Logs',
  'nav.settings': 'Configurações',
  'conn.btn_connect': 'Conectar',
  'conn.btn_disconnect': 'Desconectar',
  'session.full_desktop': 'Área de Trabalho Completa'
};

const RU: Record<string, string> = {
  'quality.locked': 'Фикс. разрешение',
  'quality.locked.detail': 'Сохраняет исходное разрешение (до 2560 пикс. по длинной стороне) и снижает частоту кадров при медленном соединении.',
  'nav.remote': 'Удалённый доступ',
  'nav.devices': 'Устройства',
  'nav.diag': 'Диагностика сети',
  'nav.network': 'Сеть и журнал',
  'nav.settings': 'Настройки',
  'conn.btn_connect': 'Подключить',
  'conn.btn_disconnect': 'Отключить',
  'session.full_desktop': 'Весь рабочий стол'
};

export function resolveEffectiveLang(prefLang: string): string {
  if (prefLang && prefLang !== 'auto') {
    return prefLang;
  }
  try {
    const sys = i18n.System.getSystemLanguage().toLowerCase();
    if (sys.indexOf('zh') === 0) {
      if (sys.indexOf('hant') >= 0 || sys.indexOf('tw') >= 0 || sys.indexOf('hk') >= 0) {
        return 'zh-TW';
      }
      return 'zh-CN';
    }
    if (sys.indexOf('ja') === 0) return 'ja';
    if (sys.indexOf('ko') === 0) return 'ko';
    if (sys.indexOf('de') === 0) return 'de';
    if (sys.indexOf('es') === 0) return 'es';
    if (sys.indexOf('fr') === 0) return 'fr';
    if (sys.indexOf('pt') === 0) return 'pt-BR';
    if (sys.indexOf('ru') === 0) return 'ru';
  } catch (_) {
    return 'zh-CN';
  }
  return 'en';
}

export function tr(langPref: string, key: string): string {
  const code = resolveEffectiveLang(langPref);
  let table: Record<string, string> = EN;
  let fallback: Record<string, string> = EN;
  if (code === 'zh-CN') {
    table = ZH_CN;
    fallback = EN;
  } else if (code === 'zh-TW') {
    table = ZH_TW;
    fallback = ZH_CN;
  } else if (code === 'ja') {
    table = JA;
    fallback = EN;
  } else if (code === 'ko') {
    table = KO;
    fallback = EN;
  } else if (code === 'de') {
    table = DE;
    fallback = EN;
  } else if (code === 'es') {
    table = ES;
    fallback = EN;
  } else if (code === 'fr') {
    table = FR;
    fallback = EN;
  } else if (code === 'pt-BR') {
    table = PT_BR;
    fallback = EN;
  } else if (code === 'ru') {
    table = RU;
    fallback = EN;
  }

  const v1 = table[key];
  if (v1 !== undefined && v1.length > 0) {
    return v1;
  }
  const v2 = fallback[key];
  if (v2 !== undefined && v2.length > 0) {
    return v2;
  }
  const v3 = ZH_CN[key];
  if (v3 !== undefined && v3.length > 0) {
    return v3;
  }
  return key;
}

export function translateCoreStatus(langPref: string, raw: string): string {
  const clean = raw.indexOf('connect failed: ') === 0 ? raw.substring(16) : raw;
  if (clean === 'Tailscale VPN unavailable') return tr(langPref, 'tail.vpn');
  if (clean === 'Tailscale MagicDNS unavailable') return tr(langPref, 'tail.dns');
  if (clean === 'Tailscale peer unavailable' ||
      clean === 'Tailscale device not visible' ||
      clean === 'Tailscale device match ambiguous') {
    return tr(langPref, 'tail.peer');
  }
  if (clean === 'Tailscale device identity mismatch') return tr(langPref, 'tail.mismatch');
  if (clean === 'Tailscale device code lookup failed') return tr(langPref, 'tail.lookup');
  if (clean === 'Matching Tailscale device code') return tr(langPref, 'tail.checking');
  return raw;
}

export function formatLinkModeLabel(raw: string, linkTransport: string = ''): string {
  if (linkTransport.trim().toLowerCase() === 'tailscale_system') return 'Tailscale';
  const lower = raw.trim().toLowerCase();
  if (lower.length === 0) return '--';
  if (lower === 'tailscale' || lower === 'tailscale_system' || lower.indexOf('tailscale') >= 0) return 'Tailscale';
  if (lower === 'lan' || lower.indexOf('lan') >= 0) return '局域网直连';
  if (lower === 'wan_p2p' || lower === 'wan_direct' || lower.indexOf('p2p') >= 0) return 'P2P 直连';
  if (lower === 'wan_relay' || lower.indexOf('relay') >= 0) return '公网中继';
  if (lower.indexOf('quic') >= 0) return 'QUIC 直连';
  if (lower.indexOf('coord') >= 0) return '云端在线';
  return raw;
}

export function formatNatTypeLabel(raw: string): string {
  const lower = raw.trim().toLowerCase();
  if (lower === 'cone') return '锥形 NAT（易直连）';
  if (lower === 'symmetric') return '对称型 NAT';
  if (lower === 'udp_blocked') return 'UDP 受限';
  return '未知';
}
