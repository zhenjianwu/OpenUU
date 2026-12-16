import * as OpenUUNative from '../service/NativeBridge';

import {
  formatDeviceCodeDisplay,
  formatDeviceCodeInput
} from '../common/DeviceCodeFormatter';
import {
  formatLinkModeLabel,
  formatNatTypeLabel,
  LanguageOption,
  resolveEffectiveLang,
  SUPPORTED_LANGUAGES,
  tr
} from '../common/I18n';
import { RemoteSurfaceCanvas } from '../components/RemoteSurfaceCanvas';
import {
  ActiveRemoteWindow,
  AnnouncementItemModel,
  CommunityFeedModel,
  DiscoveredPeer,
  FileTransferStatus,
  FULL_DESKTOP_WINDOW_ID,
  GroupChatTabModel,
  QUALITY_LOCKED,
  QUALITY_MODES,
  qualityKey,
  RemoteAppSummary,
  RemoteAppWindowBrief,
  SavedDevice,
  TrustedPeerModel,
  WanConfigModel
} from '../model/Models';
import { SessionStore } from '../service/SessionStore';

// macOS / HarmonyOS NEXT refined neutral light palette
const C_CANVAS: string = '#F5F6F8';
const C_SIDEBAR: string = '#ECEEF2';
const C_CARD: string = '#FFFFFF';
const C_BORDER: string = '#E5E7EB';
const C_HAIRLINE: string = '#DCDFE5';
const C_SUBTLE_BG: string = '#F7F8FA';
const C_INPUT_BG: string = '#FBFBFC';
const C_INPUT_BORDER: string = '#D9DCE1';
const C_TRACK: string = '#E6E8EC';
const C_ACCENT: string = '#007AFF';
const C_ACCENT_PRESSED_BG: string = '#8EC1FF';
const C_ACCENT_SOFT: string = 'rgba(0, 122, 255, 0.10)';
const C_TEXT_PRI: string = '#111827';
const C_TEXT_SEC: string = '#6B7280';
const C_TEXT_MUTED: string = '#9CA3AF';
const C_GREEN: string = '#10B981';
const C_GREEN_TEXT: string = '#047857';
const C_ORANGE: string = '#F59E0B';
const C_RED: string = '#EF4444';
const C_RED_TEXT: string = '#DC2626';
const C_RED_BG: string = '#FEF2F2';
const C_RED_BORDER: string = '#FECACA';
const C_EMERALD_ACTION: string = '#059669';

// Snug (dark) workspace palette
const D_CANVAS: string = '#09090B';
const D_DOCK: string = 'rgba(24, 24, 27, 0.92)';
const D_DOCK_ITEM: string = 'rgba(255, 255, 255, 0.06)';
const D_TEXT: string = '#FAFAFA';
const D_TEXT_SEC: string = '#A1A1AA';

const SHADOW_CARD: ShadowOptions = { radius: 18, color: 'rgba(15, 23, 42, 0.06)', offsetY: 4 };
const SHADOW_ROW: ShadowOptions = { radius: 8, color: 'rgba(15, 23, 42, 0.04)', offsetY: 1 };
const SHADOW_SEG: ShadowOptions = { radius: 4, color: 'rgba(15, 23, 42, 0.14)', offsetY: 1 };
const SHADOW_BTN: ShadowOptions = { radius: 2, color: 'rgba(15, 23, 42, 0.06)', offsetY: 1 };
const SHADOW_NONE: ShadowOptions = { radius: 0, color: 'rgba(0, 0, 0, 0)', offsetY: 0 };
const SHADOW_SHEET: ShadowOptions = { radius: 28, color: 'rgba(0, 0, 0, 0.34)', offsetY: -2 };

// Status tones: soft tinted fill + crisp border
function toneFg(tone: string): string {
  if (tone === 'green') return C_GREEN_TEXT;
  if (tone === 'blue') return '#1D4ED8';
  if (tone === 'amber') return '#B45309';
  if (tone === 'red') return '#B91C1C';
  if (tone === 'violet') return '#6D28D9';
  return '#4B5563';
}

function toneBg(tone: string): string {
  if (tone === 'green') return '#ECFDF5';
  if (tone === 'blue') return '#EFF6FF';
  if (tone === 'amber') return '#FFFBEB';
  if (tone === 'red') return '#FEF2F2';
  if (tone === 'violet') return '#F5F3FF';
  return '#F3F4F6';
}

function toneBorder(tone: string): string {
  if (tone === 'green') return '#A7F3D0';
  if (tone === 'blue') return '#BFDBFE';
  if (tone === 'amber') return '#FDE68A';
  if (tone === 'red') return '#FECACA';
  if (tone === 'violet') return '#DDD6FE';
  return '#E5E7EB';
}

function toneDot(tone: string): string {
  if (tone === 'green') return C_GREEN;
  if (tone === 'blue') return '#3B82F6';
  if (tone === 'amber') return C_ORANGE;
  if (tone === 'red') return C_RED;
  if (tone === 'violet') return '#8B5CF6';
  return C_TEXT_MUTED;
}

@Extend(Column)
function cardSurface() {
  .padding(18)
  .width('100%')
  .backgroundColor(C_CARD)
  .borderRadius(16)
  .border({ width: 0.8, color: C_BORDER })
  .shadow(SHADOW_CARD)
}

@Extend(TextInput)
function macField(h: number) {
  .height(h)
  .fontColor(C_TEXT_PRI)
  .placeholderColor(C_TEXT_MUTED)
  .caretColor(C_ACCENT)
  .backgroundColor(C_INPUT_BG)
  .border({ width: 0.8, color: C_INPUT_BORDER })
  .borderRadius(9)
  .padding({ left: 12, right: 12 })
}

@Extend(Button)
function btnPrimary(h: number) {
  .type(ButtonType.Normal)
  .height(h)
  .fontSize(13)
  .fontWeight(FontWeight.Medium)
  .fontColor('#FFFFFF')
  .backgroundColor(C_ACCENT)
  .borderRadius(9)
  .padding({ left: 14, right: 14 })
  .shadow({ radius: 4, color: 'rgba(0, 122, 255, 0.22)', offsetY: 1 })
}

@Extend(Button)
function btnSecondary(h: number) {
  .type(ButtonType.Normal)
  .height(h)
  .fontSize(12.5)
  .fontWeight(FontWeight.Medium)
  .fontColor(C_TEXT_PRI)
  .backgroundColor(C_CARD)
  .border({ width: 0.8, color: C_INPUT_BORDER })
  .borderRadius(9)
  .padding({ left: 12, right: 12 })
  .shadow(SHADOW_BTN)
}

@Extend(Button)
function btnDanger(h: number) {
  .type(ButtonType.Normal)
  .height(h)
  .fontSize(12.5)
  .fontWeight(FontWeight.Medium)
  .fontColor(C_RED_TEXT)
  .backgroundColor(C_RED_BG)
  .border({ width: 0.8, color: C_RED_BORDER })
  .borderRadius(9)
  .padding({ left: 12, right: 12 })
}

@Extend(Button)
function btnTinted(h: number) {
  .type(ButtonType.Normal)
  .height(h)
  .fontSize(12.5)
  .fontWeight(FontWeight.Medium)
  .fontColor(C_ACCENT)
  .backgroundColor(C_ACCENT_SOFT)
  .borderRadius(9)
  .padding({ left: 12, right: 12 })
}

@Extend(Text)
function fieldLabel() {
  .fontSize(11.5)
  .fontWeight(FontWeight.Medium)
  .fontColor(C_TEXT_SEC)
}

@Extend(Text)
function sectionLabel() {
  .fontSize(12)
  .fontWeight(FontWeight.Medium)
  .fontColor(C_TEXT_SEC)
  .letterSpacing(0.3)
}

interface PillArgs {
  label: string;
  tone: string;
  mono: boolean;
}

interface TitleArgs {
  icon: Resource;
  title: string;
  subtitle: string;
  tone: string;
}

interface MetricArgs {
  icon: Resource;
  label: string;
  value: string;
  tone: string;
}

@Entry
@Component
struct Index {
  @StorageLink('openuu_rev') @Watch('syncStoreState') rev: number = 1;

  @State private currentTab: number = 0;
  @State private targetInput: string = '';
  @State private pinInput: string = '';
  @State private revealPin: boolean = false;
  @State private diagTargetInput: string = '';
  @State private diagPinInput: string = '';
  @State private autoOpenDesktopAfterConnect: boolean = false;

  // Reactive mirrors from SessionStore (guarantees fine-grained ArkUI re-render on every update)
  @State private coreVersion: string = '0.12.1';
  @State private localDeviceName: string = 'OpenUU-HarmonyPC';
  @State private localDeviceCode: string = '';
  @State private isPcMode: boolean = false;
  @State private isTabletWidth: boolean = false;
  @State private connecting: boolean = false;
  @State private connected: boolean = false;
  @State private activeTarget: string = '';
  @State private statusText: string = '就绪';
  @State private linkMode: string = '';
  @State private linkTransport: string = '';
  @State private rttMs: number = 0;
  @State private peerOs: string = '';
  @State private hostScreenSupported: boolean = false;
  @State private hostScreenOff: boolean = false;

  @State private discoveredPeers: Array<DiscoveredPeer> = [];
  @State private savedDevices: Array<SavedDevice> = [];
  @State private trustedPeers: Array<TrustedPeerModel> = [];
  @State private remoteApps: Array<RemoteAppSummary> = [];
  @State private activeWindows: Array<ActiveRemoteWindow> = [];
  @State private selectedWindowId: number = FULL_DESKTOP_WINDOW_ID;
  @State private transfers: Array<FileTransferStatus> = [];
  @State private logs: Array<string> = [];

  // Diagnostics reactive mirror
  @State private diagRunning: boolean = false;
  @State private diagProgress: string = '';
  @State private diagRawJson: string = '';
  @State private diagOk: boolean = false;
  @State private diagHeadline: string = '';
  @State private diagBestLayer: string = '';
  @State private diagRttMs: number = 0;
  @State private diagJitterMs: number = 0;
  @State private diagLossPct: number = 0;
  @State private diagLocalNat: string = '';
  @State private diagRemoteNat: string = '';
  @State private diagLocalIpv6: boolean = false;
  @State private diagRemoteIpv6: boolean = false;
  @State private diagAdvice: string = '';
  @State private diagAiPrompt: string = '';

  // Preferences reactive mirror
  @State private prefLang: string = 'auto';
  @State private prefLayoutMode: string = 'auto';
  @State private prefQualityMode: number = 0;
  @State private prefPreferHevc: boolean = false;
  @State private prefAudioEnabled: boolean = true;
  @State private prefMuteHost: boolean = false;
  @State private prefCtrlToCmd: boolean = true;
  @State private prefClipboardSync: boolean = true;
  @State private prefDefaultSpawnWin: boolean = true;
  @State private prefTailscaleMode: number = 0;
  @State private prefSnugEnabled: boolean = true;
  @State private prefSnugDensityPct: number = 100;
  @State private prefSnugHeightPolicy: number = 0;
  @State private prefTouchMode: string = 'scroll';

  // Remote app catalog UI state
  @State private showInstalledAppsTab: boolean = false;
  @State private appSearchQuery: string = '';
  @State private showDesktopImeBar: boolean = false;

  // Mobile Snug workspace overlays
  @State private mobileSessionMinimized: boolean = false;
  @State private showMobileAppSheet: boolean = false;
  @State private showMobileSnugSheet: boolean = false;
  @State private showMobileMoreSheet: boolean = false;
  @State private showMobileKeyboardBar: boolean = false;

  // WAN settings form state
  @State private coordUrlEdit: string = '';
  @State private relayUrlEdit: string = '';
  @State private relayTokenEdit: string = '';

  // Community group chat & announcements reactive mirror
  @State private communityFeed: CommunityFeedModel | null = null;
  @State private communityLoading: boolean = false;
  @State private communityError: string = '';
  @State private unreadAnnouncementCount: number = 0;
  @State private readAnnouncementIds: Array<string> = [];
  @State private showingGroupChatModal: boolean = false;
  @State private showingAnnouncementsModal: boolean = false;
  @State private selectedGroupTabId: string = '';
  @State private selectedAnnouncementId: string = '';

  aboutToAppear(): void {
    this.syncStoreState();
    const store = SessionStore.getInstance();
    this.coordUrlEdit = store.identity.wan_config.coord_url;
    this.relayUrlEdit = store.identity.wan_config.relay_url;
    this.relayTokenEdit = store.identity.wan_config.relay_auth_token;
  }

  private syncStoreState(): void {
    const s = SessionStore.getInstance();
    const wasConnected = this.connected;
    this.coreVersion = s.coreVersion;
    this.localDeviceName = s.identity.device_name.length > 0 ? s.identity.device_name : 'OpenUU-HarmonyPC';
    this.localDeviceCode = s.identity.formatted_code.length > 0
      ? s.identity.formatted_code
      : formatDeviceCodeDisplay(s.identity.device_code);
    this.isPcMode = s.isPcFormFactor();
    this.isTabletWidth = s.isTabletWidth();
    this.connecting = s.connecting;
    this.connected = s.connected;
    this.activeTarget = s.activeTarget;
    this.statusText = s.statusText;
    this.linkMode = s.linkMode;
    this.linkTransport = s.linkTransport;
    this.rttMs = s.rttMs;
    this.peerOs = s.peerOs;
    this.hostScreenSupported = s.hostScreenPower.supported;
    this.hostScreenOff = s.hostScreenPower.screenOffActive;

    this.discoveredPeers = s.discoveredPeers.slice();
    this.savedDevices = s.savedDevices.slice();
    this.trustedPeers = s.identity.trusted_peers.slice();
    this.remoteApps = s.remoteApps.slice();
    this.activeWindows = s.activeWindows.slice();
    this.selectedWindowId = s.selectedWindowId;
    this.transfers = s.transfers.slice();
    this.logs = s.logs.slice();

    this.diagRunning = s.diag.running;
    this.diagProgress = s.diag.progressStep;
    this.diagRawJson = s.diag.rawJson;
    this.diagOk = s.diag.ok;
    this.diagHeadline = s.diag.headline;
    this.diagBestLayer = s.diag.bestLayer;
    this.diagRttMs = s.diag.rttMs;
    this.diagJitterMs = s.diag.jitterMs;
    this.diagLossPct = s.diag.lossPct;
    this.diagLocalNat = s.diag.localNat;
    this.diagRemoteNat = s.diag.remoteNat;
    this.diagLocalIpv6 = s.diag.localIpv6;
    this.diagRemoteIpv6 = s.diag.remoteIpv6;
    this.diagAdvice = s.diag.advice;
    this.diagAiPrompt = s.diag.aiPrompt;

    this.prefLang = s.prefs.language;
    this.prefLayoutMode = s.prefs.layoutMode;
    this.prefQualityMode = s.prefs.qualityMode;
    this.prefPreferHevc = s.prefs.preferHevc;
    this.prefAudioEnabled = s.prefs.audioEnabled;
    this.prefMuteHost = s.prefs.muteHostSpeaker;
    this.prefCtrlToCmd = s.prefs.mapCtrlToMacCmd;
    this.prefClipboardSync = s.prefs.clipboardSync;
    this.prefDefaultSpawnWin = s.prefs.defaultSpawnIndependentWindow;
    this.prefTailscaleMode = s.prefs.tailscaleMode;
    this.prefSnugEnabled = s.prefs.snugEnabled;
    this.prefSnugDensityPct = s.prefs.snugDensityPct;
    this.prefSnugHeightPolicy = s.prefs.snugHeightPolicy;
    this.prefTouchMode = s.prefs.touchMode;

    this.communityFeed = s.communityFeed;
    this.communityLoading = s.communityLoading;
    this.communityError = s.communityError;
    this.unreadAnnouncementCount = s.getUnreadAnnouncementCount();
    this.readAnnouncementIds = s.readAnnouncementIds.slice();

    if (!wasConnected && this.connected && this.autoOpenDesktopAfterConnect) {
      this.autoOpenDesktopAfterConnect = false;
      s.openFullDesktop(this.prefDefaultSpawnWin);
    }
  }

  private t(key: string): string {
    return tr(this.prefLang, key);
  }

  private startConnect(autoOpenDesktop: boolean): void {
    const clean = this.targetInput.trim();
    if (clean.length === 0 || this.connecting) {
      return;
    }
    this.autoOpenDesktopAfterConnect = autoOpenDesktop;
    this.mobileSessionMinimized = false;
    SessionStore.getInstance().connectToTarget(clean, this.pinInput);
  }

  private onlineDeviceCount(): number {
    let count = 0;
    for (let i = 0; i < this.savedDevices.length; i++) {
      if (this.savedDevices[i].online) {
        count += 1;
      }
    }
    return count;
  }

  private tabTitle(idx: number): string {
    if (idx === 0) return this.t('nav.remote');
    if (idx === 1) return this.t('nav.devices');
    if (idx === 2) return this.t('nav.diag');
    if (idx === 3) return this.t('nav.network');
    return this.t('nav.settings');
  }

  private mobileTabTitle(idx: number): string {
    if (resolveEffectiveLang(this.prefLang) === 'en') {
      if (idx === 0) return 'Remote';
      if (idx === 1) return 'Devices';
      if (idx === 2) return 'Link Test';
      if (idx === 3) return 'Network';
      return 'Settings';
    }
    return this.tabTitle(idx);
  }

  private tabSubtitle(idx: number): string {
    if (idx === 0) return '跨端无感窗口流控 · 支持独立鸿蒙窗口、动态应用图标与文件拖拽';
    if (idx === 1) return '管理常用远端主机，实时探测局域网与广域网在线状态';
    if (idx === 2) return '5 层链路竞速诊断：P2P 直连、IPv6、NAT 类型、延迟与丢包分析';
    if (idx === 3) return '配置 Tailscale 组网、协调 / 中继服务器、可信设备白名单与运行诊断日志';
    return '界面语言、视频画质、硬件解码、音频协同与关于信息';
  }

  private navTint(idx: number): string {
    return this.currentTab === idx ? C_ACCENT : C_TEXT_SEC;
  }

  private selectTab(idx: number): void {
    this.currentTab = idx;
    if (idx === 2 && this.diagTargetInput.trim().length === 0) {
      if (this.activeTarget.length > 0) {
        this.diagTargetInput = formatDeviceCodeInput(this.activeTarget);
      } else if (this.savedDevices.length > 0) {
        this.diagTargetInput = formatDeviceCodeInput(this.savedDevices[0].target);
        this.diagPinInput = this.savedDevices[0].pin;
      }
    }
  }

  // Segmented controls ------------------------------------------------------

  private segLabels(kind: string): Array<string> {
    if (kind === 'apps') return [this.t('apps.running'), this.t('apps.installed')];
    if (kind === 'layout') return ['自动适配', '桌面多窗口', '移动自适应'];
    return QUALITY_MODES.map((mode: number) => this.t(qualityKey(mode)));
  }

  private segSelected(kind: string): number {
    if (kind === 'apps') return this.showInstalledAppsTab ? 1 : 0;
    if (kind === 'layout') {
      if (this.prefLayoutMode === 'desktop') return 1;
      if (this.prefLayoutMode === 'mobile') return 2;
      return 0;
    }
    return QUALITY_MODES.indexOf(this.prefQualityMode);
  }

  private onSegment(kind: string, idx: number): void {
    if (kind === 'apps') {
      this.showInstalledAppsTab = idx === 1;
      return;
    }
    const s = SessionStore.getInstance();
    if (kind === 'layout') {
      s.prefs.layoutMode = idx === 1 ? 'desktop' : (idx === 2 ? 'mobile' : 'auto');
      s.savePreferences();
    } else if (kind === 'quality') {
      s.prefs.qualityMode = QUALITY_MODES[idx];
      s.savePreferences();
      s.applyStreamAndAudioPreferences();
    }
  }

  // Preference toggles ------------------------------------------------------

  private prefToggleLabel(key: string): string {
    if (key === 'hevc') return this.t('settings.prefer_hevc');
    if (key === 'audio') return this.t('settings.audio');
    if (key === 'mute') return this.t('settings.mute_host');
    if (key === 'ctrl') return this.t('settings.ctrl_to_cmd');
    return this.t('settings.clipboard_sync');
  }

  private prefToggleValue(key: string): boolean {
    if (key === 'hevc') return this.prefPreferHevc;
    if (key === 'audio') return this.prefAudioEnabled;
    if (key === 'mute') return this.prefMuteHost;
    if (key === 'ctrl') return this.prefCtrlToCmd;
    return this.prefClipboardSync;
  }

  private setPrefToggle(key: string, val: boolean): void {
    const s = SessionStore.getInstance();
    if (key === 'hevc') {
      s.prefs.preferHevc = val;
      s.savePreferences();
      s.applyStreamAndAudioPreferences();
    } else if (key === 'audio') {
      s.prefs.audioEnabled = val;
      s.savePreferences();
      s.applyStreamAndAudioPreferences();
    } else if (key === 'mute') {
      s.prefs.muteHostSpeaker = val;
      s.savePreferences();
      s.applyStreamAndAudioPreferences();
    } else if (key === 'ctrl') {
      s.prefs.mapCtrlToMacCmd = val;
      s.savePreferences();
    } else {
      s.prefs.clipboardSync = val;
      s.savePreferences();
    }
  }

  private touchModeLabel(): string {
    if (this.prefTouchMode === 'scroll') return '滚动';
    if (this.prefTouchMode === 'trackpad') return '触控板';
    return '直触';
  }

  private filteredApps(): Array<RemoteAppSummary> {
    const q = this.appSearchQuery.trim().toLowerCase();
    const out: Array<RemoteAppSummary> = [];
    for (let i = 0; i < this.remoteApps.length; i++) {
      const app = this.remoteApps[i];
      if (!this.showInstalledAppsTab && app.is_installed_only) {
        continue;
      }
      if (q.length > 0) {
        const hay = `${app.name} ${app.english_name} ${app.bundle_id}`.toLowerCase();
        if (hay.indexOf(q) < 0) {
          continue;
        }
      }
      out.push(app);
    }
    return out;
  }

  private inlineWindows(): Array<ActiveRemoteWindow> {
    const out: Array<ActiveRemoteWindow> = [];
    for (let i = 0; i < this.activeWindows.length; i++) {
      if (!this.activeWindows[i].isIndependentOsWindow) {
        out.push(this.activeWindows[i]);
      }
    }
    return out;
  }

  private activeSelectedWin(): ActiveRemoteWindow | null {
    for (let i = 0; i < this.activeWindows.length; i++) {
      if (this.activeWindows[i].windowId === this.selectedWindowId) {
        return this.activeWindows[i];
      }
    }
    return this.activeWindows.length > 0 ? this.activeWindows[0] : null;
  }

  // ==========================================================================
  // Shared design-system builders
  // ==========================================================================

  @Builder
  private StatusPill(a: PillArgs) {
    Row({ space: 6 }) {
      Column()
        .width(6)
        .height(6)
        .borderRadius(3)
        .backgroundColor(toneDot(a.tone))
      Text(a.label)
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontFamily(a.mono ? 'monospace' : 'HarmonyOS Sans')
        .fontColor(toneFg(a.tone))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .height(24)
    .padding({ left: 9, right: 10 })
    .backgroundColor(toneBg(a.tone))
    .borderRadius(12)
    .border({ width: 0.8, color: toneBorder(a.tone) })
  }

  @Builder
  private CardTitle(a: TitleArgs) {
    Row({ space: 10 }) {
      Column() {
        SymbolGlyph(a.icon)
          .fontSize(15)
          .fontColor([toneFg(a.tone)])
      }
      .width(30)
      .height(30)
      .borderRadius(9)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(toneBg(a.tone))
      .border({ width: 0.8, color: toneBorder(a.tone) })

      Column({ space: 2 }) {
        Text(a.title)
          .fontSize(14.5)
          .fontWeight(600)
          .fontColor(C_TEXT_PRI)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (a.subtitle.length > 0) {
          Text(a.subtitle)
            .fontSize(11.5)
            .fontColor(C_TEXT_SEC)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  private Segmented(kind: string) {
    Row({ space: 2 }) {
      ForEach(this.segLabels(kind), (label: string, idx: number) => {
        Text(label)
          .height(26)
          .padding({ left: 12, right: 12 })
          .fontSize(12)
          .fontWeight(this.segSelected(kind) === idx ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.segSelected(kind) === idx ? C_TEXT_PRI : C_TEXT_SEC)
          .textAlign(TextAlign.Center)
          .backgroundColor(this.segSelected(kind) === idx ? C_CARD : Color.Transparent)
          .borderRadius(7)
          .shadow(this.segSelected(kind) === idx ? SHADOW_SEG : SHADOW_NONE)
          .onClick(() => {
            this.onSegment(kind, idx);
          })
      }, (label: string, idx: number) => `${kind}_${idx}_${label}`)
    }
    .padding(2)
    .backgroundColor(C_TRACK)
    .borderRadius(9)
  }

  @Builder
  private PrefToggleRow(key: string, showDivider: boolean) {
    Column() {
      Row() {
        Text(this.prefToggleLabel(key))
          .fontSize(13)
          .fontColor(C_TEXT_PRI)
          .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.prefToggleValue(key) })
          .selectedColor(C_ACCENT)
          .onChange((val: boolean) => {
            this.setPrefToggle(key, val);
          })
      }
      .width('100%')
      .height(46)

      if (showDivider) {
        Divider().strokeWidth(0.8).color(C_BORDER)
      }
    }
    .width('100%')
  }

  @Builder
  private MetricCard(a: MetricArgs) {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        SymbolGlyph(a.icon)
          .fontSize(13)
          .fontColor([toneFg(a.tone)])
        Text(a.label)
          .fontSize(11.5)
          .fontColor(C_TEXT_SEC)
          .maxLines(1)
      }
      Text(a.value)
        .fontSize(20)
        .fontWeight(600)
        .fontFamily('monospace')
        .fontColor(toneFg(a.tone))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 14, right: 14, top: 12, bottom: 14 })
    .backgroundColor(C_SUBTLE_BG)
    .borderRadius(12)
    .border({ width: 0.8, color: C_BORDER })
  }

  @Builder
  private NavGlyph(idx: number, size: number) {
    if (idx === 0) {
      SymbolGlyph($r('sys.symbol.display'))
        .fontSize(size)
        .fontColor([this.navTint(idx)])
    } else if (idx === 1) {
      SymbolGlyph($r('sys.symbol.list_bullet'))
        .fontSize(size)
        .fontColor([this.navTint(idx)])
    } else if (idx === 2) {
      SymbolGlyph($r('sys.symbol.waveform'))
        .fontSize(size)
        .fontColor([this.navTint(idx)])
    } else if (idx === 3) {
      SymbolGlyph($r('sys.symbol.wifi'))
        .fontSize(size)
        .fontColor([this.navTint(idx)])
    } else {
      SymbolGlyph($r('sys.symbol.gearshape'))
        .fontSize(size)
        .fontColor([this.navTint(idx)])
    }
  }

  @Builder
  private OsBadge(os: string) {
    Row({ space: 4 }) {
      SymbolGlyph($r('sys.symbol.display'))
        .fontSize(11)
        .fontColor([C_TEXT_SEC])
      Text(os)
        .fontSize(10.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT_SEC)
    }
    .height(20)
    .padding({ left: 7, right: 8 })
    .backgroundColor(C_SUBTLE_BG)
    .borderRadius(6)
    .border({ width: 0.8, color: C_BORDER })
  }

  @Builder
  private SheetHandle() {
    Row() {
      Column()
        .width(36)
        .height(4)
        .borderRadius(2)
        .backgroundColor('#D1D5DB')
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
  }

  // ==========================================================================
  // Hero Cards (1:1 macOS Dual-Card Remote Control Home)
  // ==========================================================================

  @Builder
  private LocalControllerHeroCard() {
    Column({ space: 16 }) {
      Row() {
        Row() {
          this.CardTitle({
            icon: $r('sys.symbol.display'),
            title: '本机控制端',
            subtitle: this.localDeviceName,
            tone: 'blue'
          })
        }
        .layoutWeight(1)

        this.StatusPill({ label: '控制端就绪', tone: 'green', mono: false })
      }
      .width('100%')

      Column({ space: 6 }) {
        Text('本机标识码')
          .fieldLabel()

        Row({ space: 10 }) {
          Text(this.localDeviceCode.length > 0 ? this.localDeviceCode : '--- --- ---')
            .fontSize(28)
            .fontWeight(600)
            .letterSpacing(1.5)
            .fontColor(C_TEXT_PRI)
            .fontFamily('monospace')
            .layoutWeight(1)

          Button({ type: ButtonType.Normal }) {
            Row({ space: 5 }) {
              SymbolGlyph($r('sys.symbol.doc_text_on_doc_text'))
                .fontSize(13)
                .fontColor([C_TEXT_PRI])
              Text('复制')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(C_TEXT_PRI)
            }
          }
          .btnSecondary(30)
          .onClick(() => {
            SessionStore.getInstance().copyTextToLocalClipboard(this.localDeviceCode, '已复制本机标识码');
          })
        }
        .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding({ left: 14, right: 12, top: 12, bottom: 12 })
      .backgroundColor(C_SUBTLE_BG)
      .borderRadius(12)
      .border({ width: 0.8, color: C_BORDER })

      Row({ space: 8 }) {
        this.StatusPill({ label: '硬件解码 H.264 / HEVC', tone: 'blue', mono: false })
        this.StatusPill({ label: '独立窗口', tone: 'violet', mono: false })
      }
      .width('100%')

      Text('鸿蒙 PC 原生控制端支持将每个远端应用拆分为独立无边框窗口、在任务栏显示独立应用图标，并支持从文件管理器直接拖拽文件发送。')
        .fontSize(12)
        .fontColor(C_TEXT_SEC)
        .lineHeight(18)
        .width('100%')
    }
    .cardSurface()
  }

  @Builder
  private RemoteConnectHeroCard(isCompact: boolean) {
    Column({ space: 14 }) {
      Row() {
        Row() {
          this.CardTitle({
            icon: $r('sys.symbol.paperplane'),
            title: this.t('conn.title'),
            subtitle: '',
            tone: this.connected ? 'green' : 'blue'
          })
        }
        .layoutWeight(1)

        if (this.connected) {
          this.StatusPill({
            label: `${this.linkTransport === 'tailscale_system' ? 'Tailscale' : formatLinkModeLabel(this.linkMode.length > 0 ? this.linkMode : 'quic', this.linkTransport)} · ${this.rttMs}ms`,
            tone: 'green',
            mono: false
          })
        }
      }
      .width('100%')

      // Target device code / IP / ticket input (auto-formatted 3-digit groups like macOS)
      Column({ space: 6 }) {
        Text('目标设备码 / IP 地址 / 连接串')
          .fieldLabel()

        TextInput({ placeholder: '例如 601 550 599 或 192.168.1.8:39481', text: this.targetInput })
          .macField(40)
          .fontSize(15)
          .fontFamily('monospace')
          .onChange((v: string) => {
            const formatted = formatDeviceCodeInput(v);
            if (formatted !== this.targetInput) {
              this.targetInput = formatted;
            }
          })
          .onSubmit(() => {
            this.startConnect(false);
          })
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      // Password / PIN input with reveal toggle
      Column({ space: 6 }) {
        Text('访问密码 / 临时 PIN（受信任设备可留空）')
          .fieldLabel()

        Row({ space: 8 }) {
          TextInput({ placeholder: this.t('conn.pin_ph'), text: this.pinInput })
            .macField(40)
            .layoutWeight(1)
            .fontSize(14)
            .fontFamily('monospace')
            .type(this.revealPin ? InputType.Normal : InputType.Password)
            .showPasswordIcon(false)
            .onChange((v: string) => {
              this.pinInput = v;
            })
            .onSubmit(() => {
              this.startConnect(false);
            })

          Button({ type: ButtonType.Normal }) {
            if (this.revealPin) {
              SymbolGlyph($r('sys.symbol.eye_slash'))
                .fontSize(16)
                .fontColor([C_TEXT_SEC])
            } else {
              SymbolGlyph($r('sys.symbol.eye'))
                .fontSize(16)
                .fontColor([C_TEXT_SEC])
            }
          }
          .btnSecondary(40)
          .width(40)
          .padding(0)
          .onClick(() => {
            this.revealPin = !this.revealPin;
          })
        }
        .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      // Action buttons (matches macOS dual button bar)
      if (!this.connected) {
        Row({ space: 10 }) {
          Button(this.connecting ? this.t('conn.btn_connecting') : '连接并选应用')
            .btnPrimary(40)
            .layoutWeight(1)
            .fontSize(13.5)
            .backgroundColor(this.connecting ? C_ACCENT_PRESSED_BG : C_ACCENT)
            .enabled(!this.connecting && this.targetInput.trim().length > 0)
            .onClick(() => {
              this.startConnect(false);
            })

          if (!isCompact) {
            Button('直开远程桌面')
              .btnSecondary(40)
              .fontSize(13)
              .padding({ left: 16, right: 16 })
              .enabled(!this.connecting && this.targetInput.trim().length > 0)
              .onClick(() => {
                this.startConnect(true);
              })
          }
        }
        .width('100%')
      } else {
        Row({ space: 10 }) {
          Button(isCompact ? '进入自适应工作台' : '打开远程桌面')
            .btnPrimary(40)
            .layoutWeight(1)
            .fontSize(13.5)
            .onClick(() => {
              if (isCompact) {
                this.mobileSessionMinimized = false;
              } else {
                SessionStore.getInstance().openFullDesktop(this.prefDefaultSpawnWin);
              }
            })

          Button(this.t('conn.btn_disconnect'))
            .btnDanger(40)
            .fontSize(13)
            .padding({ left: 16, right: 16 })
            .onClick(() => {
              SessionStore.getInstance().disconnectSession();
            })
        }
        .width('100%')
      }

      if (this.connecting) {
        Row({ space: 10 }) {
          LoadingProgress().width(16).height(16).color(C_ACCENT)
          Text(this.statusText)
            .fontSize(12)
            .fontColor(toneFg('blue'))
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Button('取消')
            .btnDanger(26)
            .fontSize(11.5)
            .borderRadius(7)
            .padding({ left: 10, right: 10 })
            .onClick(() => {
              SessionStore.getInstance().disconnectSession();
            })
        }
        .width('100%')
        .padding({ left: 12, right: 8, top: 7, bottom: 7 })
        .backgroundColor(toneBg('blue'))
        .borderRadius(10)
        .border({ width: 0.8, color: toneBorder('blue') })
      } else {
        Text('连接成功后将自动保存设备到「设备列表」，下次点击即可一键重连。')
          .fontSize(11.5)
          .fontColor(C_TEXT_MUTED)
          .lineHeight(16)
          .width('100%')
      }
    }
    .cardSurface()
    .border({ width: 0.8, color: this.connected ? toneBorder('green') : C_BORDER })
  }

  @Builder
  private LanDiscoverySection() {
    if (this.discoveredPeers.length > 0) {
      Column({ space: 10 }) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.wifi'))
            .fontSize(13)
            .fontColor([C_TEXT_SEC])
          Text(this.t('lan.title'))
            .sectionLabel()
          Blank()
        }
        .width('100%')
        .padding({ left: 2 })

        Scroll() {
          Row({ space: 10 }) {
            ForEach(this.discoveredPeers, (peer: DiscoveredPeer) => {
              Row({ space: 12 }) {
                Column()
                  .width(8)
                  .height(8)
                  .borderRadius(4)
                  .backgroundColor(C_GREEN)

                Column({ space: 2 }) {
                  Text(peer.device_name)
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(C_TEXT_PRI)
                  Text(formatDeviceCodeDisplay(peer.preferredTarget()))
                    .fontSize(11.5)
                    .fontFamily('monospace')
                    .fontColor(C_TEXT_SEC)
                }
                .alignItems(HorizontalAlign.Start)

                Button(this.t('conn.btn_connect'))
                  .btnPrimary(28)
                  .fontSize(12)
                  .borderRadius(8)
                  .padding({ left: 12, right: 12 })
                  .onClick(() => {
                    this.targetInput = formatDeviceCodeInput(peer.preferredTarget());
                    this.startConnect(false);
                  })
              }
              .padding({ left: 14, right: 10, top: 10, bottom: 10 })
              .backgroundColor(C_CARD)
              .borderRadius(12)
              .border({ width: 0.8, color: toneBorder('green') })
              .shadow(SHADOW_ROW)
            }, (p: DiscoveredPeer) => `${p.device_id}_${p.preferredTarget()}`)
          }
          .padding({ bottom: 4 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .align(Alignment.TopStart)
        .width('100%')
      }
      .width('100%')
    }
  }

  @Builder
  private QuickRecentDevicesSection() {
    if (!this.connected && this.savedDevices.length > 0) {
      Column({ space: 10 }) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.arrow_counterclockwise_clock'))
            .fontSize(13)
            .fontColor([C_TEXT_SEC])
          Text('常用与最近连接设备')
            .sectionLabel()
          Blank()
          Row({ space: 2 }) {
            Text(`全部 ${this.savedDevices.length} 台`)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_ACCENT)
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(12)
              .fontColor([C_ACCENT])
          }
          .onClick(() => {
            this.currentTab = 1;
          })
        }
        .width('100%')
        .padding({ left: 2 })

        Scroll() {
          Row({ space: 10 }) {
            ForEach(this.savedDevices.slice(0, 6), (dev: SavedDevice) => {
              Row({ space: 12 }) {
                Column()
                  .width(8)
                  .height(8)
                  .borderRadius(4)
                  .backgroundColor(dev.online ? C_GREEN : '#D1D5DB')

                Column({ space: 2 }) {
                  Text(dev.alias)
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(C_TEXT_PRI)
                  Text(formatDeviceCodeDisplay(dev.target))
                    .fontSize(11.5)
                    .fontFamily('monospace')
                    .fontColor(C_TEXT_SEC)
                }
                .alignItems(HorizontalAlign.Start)

                Row({ space: 6 }) {
                  Button('连接')
                    .btnPrimary(28)
                    .fontSize(12)
                    .borderRadius(8)
                    .padding({ left: 12, right: 12 })
                    .onClick(() => {
                      this.targetInput = formatDeviceCodeInput(dev.target);
                      this.pinInput = dev.pin;
                      this.startConnect(false);
                    })

                  Button('桌面')
                    .btnSecondary(28)
                    .fontSize(12)
                    .borderRadius(8)
                    .padding({ left: 10, right: 10 })
                    .onClick(() => {
                      this.targetInput = formatDeviceCodeInput(dev.target);
                      this.pinInput = dev.pin;
                      this.startConnect(true);
                    })
                }
              }
              .padding({ left: 14, right: 10, top: 10, bottom: 10 })
              .backgroundColor(C_CARD)
              .borderRadius(12)
              .border({ width: 0.8, color: C_BORDER })
              .shadow(SHADOW_ROW)
            }, (d: SavedDevice) => `${d.id}_${d.online}`)
          }
          .padding({ bottom: 4 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .align(Alignment.TopStart)
        .width('100%')
      }
      .width('100%')
    }
  }

  @Builder
  private DesktopRemoteAppCatalog() {
    Column({ space: 14 }) {
      Row({ space: 10 }) {
        Row() {
          this.CardTitle({
            icon: $r('sys.symbol.square_grid_2x2'),
            title: `${this.t('apps.title')} · ${this.filteredApps().length}`,
            subtitle: `已连接到 ${formatDeviceCodeDisplay(this.activeTarget)}${this.peerOs.length > 0 ? ' · ' + this.peerOs : ''}`,
            tone: 'blue'
          })
        }
        .layoutWeight(1)

        // Segmented toggle: Running vs All Installed
        this.Segmented('apps')

        Button({ type: ButtonType.Normal }) {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.display'))
              .fontSize(13)
              .fontColor(['#FFFFFF'])
            Text(this.t('apps.full_desktop'))
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
          }
        }
        .btnPrimary(30)
        .backgroundColor(C_EMERALD_ACTION)
        .shadow({ radius: 4, color: 'rgba(5, 150, 105, 0.22)', offsetY: 1 })
        .onClick(() => {
          SessionStore.getInstance().openFullDesktop(this.prefDefaultSpawnWin);
        })

        Button({ type: ButtonType.Normal }) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
            .fontSize(14)
            .fontColor([C_TEXT_PRI])
        }
        .btnSecondary(30)
        .width(30)
        .padding(0)
        .onClick(() => {
          SessionStore.getInstance().requestRemoteApps();
        })
      }
      .width('100%')

      Stack({ alignContent: Alignment.Start }) {
        TextInput({ placeholder: this.t('apps.search_ph'), text: this.appSearchQuery })
          .macField(36)
          .width('100%')
          .fontSize(13)
          .padding({ left: 34, right: 12 })
          .onChange((v: string) => { this.appSearchQuery = v; })

        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(14)
          .fontColor([C_TEXT_MUTED])
          .margin({ left: 12 })
          .hitTestBehavior(HitTestMode.None)
      }
      .width('100%')

      if (this.filteredApps().length === 0) {
        Row({ space: 10 }) {
          LoadingProgress().width(16).height(16).color(C_TEXT_MUTED)
          Text('正在获取远端应用列表，或点击「打开远程桌面」立即开始控制…')
            .fontSize(12.5)
            .fontColor(C_TEXT_MUTED)
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 18, bottom: 18 })
      } else {
        Column() {
          ForEach(this.filteredApps(), (app: RemoteAppSummary, idx: number) => {
            Column() {
              if (idx > 0) {
                Divider().strokeWidth(0.8).color(C_BORDER).margin({ left: 60 })
              }
              Row({ space: 12 }) {
                // Real decoded remote app icon (matches macOS Coherence app picker!)
                if (app.icon_png_b64 && app.icon_png_b64.length > 0) {
                  Image(`data:image/png;base64,${app.icon_png_b64}`)
                    .width(36)
                    .height(36)
                    .borderRadius(9)
                    .objectFit(ImageFit.Contain)
                } else {
                  Image($r('app.media.app_icon'))
                    .width(36)
                    .height(36)
                    .borderRadius(9)
                    .objectFit(ImageFit.Contain)
                }

                Column({ space: 2 }) {
                  Row({ space: 6 }) {
                    Text(app.name)
                      .fontSize(13.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(C_TEXT_PRI)
                    if (app.window_count > 0) {
                      Text(`${app.window_count} 窗口`)
                        .fontSize(10.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(toneFg('blue'))
                        .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                        .backgroundColor(toneBg('blue'))
                        .border({ width: 0.8, color: toneBorder('blue') })
                        .borderRadius(6)
                    }
                  }
                  Text(app.windows && app.windows.length > 0 && app.windows[0].title.length > 0
                    ? app.windows[0].title
                    : app.bundle_id)
                    .fontSize(11.5)
                    .fontColor(C_TEXT_SEC)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Button('打开窗口')
                  .btnTinted(30)
                  .fontSize(12)
                  .onClick(() => {
                    SessionStore.getInstance().openRemoteAppPrimary(app, true);
                  })
              }
              .width('100%')
              .padding({ left: 12, right: 10, top: 10, bottom: 10 })
            }
            .width('100%')
          }, (a: RemoteAppSummary) => `${a.bundle_id}_${a.pid}_${a.window_count}`)
        }
        .width('100%')
        .backgroundColor(C_SUBTLE_BG)
        .borderRadius(12)
        .border({ width: 0.8, color: C_BORDER })
        .clip(true)
      }
    }
    .cardSurface()
  }

  @Builder
  private DevicesTabView() {
    Column({ space: 14 }) {
      Row() {
        Row() {
          this.CardTitle({
            icon: $r('sys.symbol.list_bullet'),
            title: `已保存主机 (${this.savedDevices.length})`,
            subtitle: this.savedDevices.length > 0 ? `${this.onlineDeviceCount()} 台在线` : '',
            tone: 'blue'
          })
        }
        .layoutWeight(1)

        Button({ type: ButtonType.Normal }) {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(13)
              .fontColor([C_TEXT_PRI])
            Text(this.t('devices.probe_all'))
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT_PRI)
          }
        }
        .btnSecondary(32)
        .onClick(() => {
          SessionStore.getInstance().probeSavedDevices();
        })
      }
      .width('100%')

      if (this.savedDevices.length === 0) {
        Column({ space: 10 }) {
          Column() {
            SymbolGlyph($r('sys.symbol.list_bullet'))
              .fontSize(22)
              .fontColor([C_TEXT_MUTED])
          }
          .width(48)
          .height(48)
          .borderRadius(14)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(C_SUBTLE_BG)
          .border({ width: 0.8, color: C_BORDER })

          Text('暂无已保存设备')
            .fontSize(14)
            .fontWeight(600)
            .fontColor(C_TEXT_PRI)
          Text(this.t('devices.empty'))
            .fontSize(12.5)
            .fontColor(C_TEXT_SEC)
            .textAlign(TextAlign.Center)
        }
        .cardSurface()
        .padding(36)
      } else {
        Column() {
          ForEach(this.savedDevices, (dev: SavedDevice, idx: number) => {
            Column() {
              if (idx > 0) {
                Divider().strokeWidth(0.8).color(C_BORDER).margin({ left: 64 })
              }
              Row({ space: 12 }) {
                Stack({ alignContent: Alignment.BottomEnd }) {
                  Column() {
                    SymbolGlyph($r('sys.symbol.display'))
                      .fontSize(18)
                      .fontColor([dev.online ? toneFg('blue') : C_TEXT_SEC])
                  }
                  .width(38)
                  .height(38)
                  .borderRadius(10)
                  .justifyContent(FlexAlign.Center)
                  .backgroundColor(dev.online ? toneBg('blue') : C_SUBTLE_BG)
                  .border({ width: 0.8, color: dev.online ? toneBorder('blue') : C_BORDER })

                  Column()
                    .width(10)
                    .height(10)
                    .borderRadius(5)
                    .backgroundColor(dev.online ? C_GREEN : '#D1D5DB')
                    .border({ width: 2, color: C_CARD })
                    .margin({ right: -2, bottom: -2 })
                }
                .width(38)
                .height(38)

                Column({ space: 4 }) {
                  Row({ space: 6 }) {
                    Text(dev.alias)
                      .fontSize(14)
                      .fontWeight(600)
                      .fontColor(C_TEXT_PRI)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .flexShrink(1)
                    if (dev.os.length > 0) {
                      this.OsBadge(dev.os)
                    }
                    if (dev.online && dev.via.length > 0) {
                      this.StatusPill({ label: `在线 · ${formatLinkModeLabel(dev.via)}`, tone: 'green', mono: false })
                    }
                  }
                  Text(formatDeviceCodeDisplay(dev.target))
                    .fontSize(12)
                    .fontFamily('monospace')
                    .letterSpacing(0.5)
                    .fontColor(C_TEXT_SEC)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Row({ space: 6 }) {
                  Button(this.t('conn.btn_connect'))
                    .btnPrimary(30)
                    .fontSize(12)
                    .borderRadius(8)
                    .onClick(() => {
                      this.targetInput = formatDeviceCodeInput(dev.target);
                      this.pinInput = dev.pin;
                      this.currentTab = 0;
                      this.startConnect(false);
                    })

                  Button('直开桌面')
                    .btnSecondary(30)
                    .fontSize(12)
                    .borderRadius(8)
                    .onClick(() => {
                      this.targetInput = formatDeviceCodeInput(dev.target);
                      this.pinInput = dev.pin;
                      this.currentTab = 0;
                      this.startConnect(true);
                    })

                  // Link Diagnostics (bidirectional sync with Link Diagnostics tab)
                  Button({ type: ButtonType.Normal }) {
                    SymbolGlyph($r('sys.symbol.waveform'))
                      .fontSize(14)
                      .fontColor([C_TEXT_PRI])
                  }
                  .btnSecondary(30)
                  .width(30)
                  .padding(0)
                  .borderRadius(8)
                  .onClick(() => {
                    this.diagTargetInput = formatDeviceCodeInput(dev.target);
                    this.diagPinInput = dev.pin;
                    this.currentTab = 2;
                    SessionStore.getInstance().runTargetDiagnosis(dev.target, dev.pin);
                  })

                  Button({ type: ButtonType.Normal }) {
                    SymbolGlyph($r('sys.symbol.trash'))
                      .fontSize(14)
                      .fontColor([C_RED_TEXT])
                  }
                  .btnDanger(30)
                  .width(30)
                  .padding(0)
                  .borderRadius(8)
                  .onClick(() => {
                    SessionStore.getInstance().removeSavedDevice(dev.id);
                  })
                }
              }
              .width('100%')
              .padding({ left: 14, right: 12, top: 12, bottom: 12 })
            }
            .width('100%')
          }, (d: SavedDevice) => `${d.id}_${d.online}_${d.via}`)
        }
        .width('100%')
        .backgroundColor(C_CARD)
        .borderRadius(16)
        .border({ width: 0.8, color: C_BORDER })
        .shadow(SHADOW_CARD)
        .clip(true)
      }
    }
    .width('100%')
  }

  @Builder
  private LinkDiagTabView() {
    Column({ space: 14 }) {
      // Target input card
      Column({ space: 14 }) {
        this.CardTitle({
          icon: $r('sys.symbol.waveform'),
          title: '目标设备连通性与 5 层链路竞速测试',
          subtitle: 'P2P 直连 · IPv6 · NAT 穿透 · 中继回退',
          tone: 'violet'
        })

        // Saved devices quick-pick strip (bidirectional sync with Device List)
        if (this.savedDevices.length > 0) {
          Column({ space: 8 }) {
            Text('从设备列表快速选择检测目标')
              .fieldLabel()
              .width('100%')

            Scroll() {
              Row({ space: 8 }) {
                ForEach(this.savedDevices, (dev: SavedDevice) => {
                  Row({ space: 7 }) {
                    Column()
                      .width(7)
                      .height(7)
                      .borderRadius(3.5)
                      .backgroundColor(dev.online ? C_GREEN : '#D1D5DB')
                    Text(dev.alias)
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(
                        formatDeviceCodeInput(dev.target) === this.diagTargetInput ? C_ACCENT : C_TEXT_PRI
                      )
                    Text(formatDeviceCodeDisplay(dev.target))
                      .fontSize(11)
                      .fontFamily('monospace')
                      .fontColor(C_TEXT_SEC)
                  }
                  .height(32)
                  .padding({ left: 12, right: 12 })
                  .backgroundColor(
                    formatDeviceCodeInput(dev.target) === this.diagTargetInput ? C_ACCENT_SOFT : C_CARD
                  )
                  .border({
                    width: formatDeviceCodeInput(dev.target) === this.diagTargetInput ? 1 : 0.8,
                    color: formatDeviceCodeInput(dev.target) === this.diagTargetInput ? C_ACCENT : C_INPUT_BORDER
                  })
                  .borderRadius(16)
                  .onClick(() => {
                    this.diagTargetInput = formatDeviceCodeInput(dev.target);
                    this.diagPinInput = dev.pin;
                    if (!this.diagRunning) {
                      SessionStore.getInstance().runTargetDiagnosis(dev.target, dev.pin);
                    }
                  })
                }, (d: SavedDevice) => `diag_pick_${d.id}_${d.alias}_${d.online}`)
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .align(Alignment.TopStart)
            .width('100%')
          }
          .width('100%')
        }

        Row({ space: 10 }) {
          Column({ space: 6 }) {
            Text('目标设备').fieldLabel()
            TextInput({ placeholder: '输入 9 位设备码（自动三段空格）或 IP:端口', text: this.diagTargetInput })
              .macField(40)
              .fontSize(14.5)
              .fontFamily('monospace')
              .onChange((v: string) => {
                const formatted = formatDeviceCodeInput(v);
                if (formatted !== this.diagTargetInput) {
                  this.diagTargetInput = formatted;
                }
              })
              .onSubmit(() => {
                const tgt = this.diagTargetInput.trim().length > 0 ? this.diagTargetInput : this.targetInput;
                const pin = this.diagPinInput.trim().length > 0 ? this.diagPinInput : this.pinInput;
                SessionStore.getInstance().runTargetDiagnosis(tgt, pin);
              })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(2)

          Column({ space: 6 }) {
            Text('访问密码').fieldLabel()
            TextInput({ placeholder: this.t('conn.pin_ph'), text: this.diagPinInput })
              .macField(40)
              .fontSize(14)
              .fontFamily('monospace')
              .type(InputType.Password)
              .onChange((v: string) => { this.diagPinInput = v; })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')

        Row({ space: 10 }) {
          Button(this.diagRunning ? '正在检测...' : this.t('diag.run_target'))
            .btnPrimary(36)
            .padding({ left: 18, right: 18 })
            .backgroundColor(this.diagRunning ? C_ACCENT_PRESSED_BG : C_ACCENT)
            .enabled(!this.diagRunning)
            .onClick(() => {
              const tgt = this.diagTargetInput.trim().length > 0 ? this.diagTargetInput : this.targetInput;
              const pin = this.diagPinInput.trim().length > 0 ? this.diagPinInput : this.pinInput;
              if (tgt.trim().length > 0 && this.diagTargetInput.trim().length === 0) {
                this.diagTargetInput = formatDeviceCodeInput(tgt);
              }
              SessionStore.getInstance().runTargetDiagnosis(tgt, pin);
            })

          if (this.connected) {
            Button(this.t('diag.run_active'))
              .btnSecondary(36)
              .padding({ left: 14, right: 14 })
              .enabled(!this.diagRunning)
              .onClick(() => {
                SessionStore.getInstance().runActiveSessionDiagnosis();
              })
          }

          if (this.diagRunning) {
            Button(this.t('diag.cancel'))
              .btnDanger(36)
              .padding({ left: 14, right: 14 })
              .onClick(() => {
                SessionStore.getInstance().cancelDiagnosis();
              })
          }
        }
        .width('100%')
      }
      .cardSurface()

      if (this.diagRunning) {
        Row({ space: 10 }) {
          LoadingProgress().width(18).height(18).color(C_ACCENT)
          Text(this.diagProgress.length > 0 ? this.diagProgress : '正在检测链路...')
            .fontSize(13)
            .fontColor(toneFg('blue'))
            .layoutWeight(1)
        }
        .padding({ left: 16, right: 16, top: 12, bottom: 12 })
        .width('100%')
        .backgroundColor(toneBg('blue'))
        .borderRadius(12)
        .border({ width: 0.8, color: toneBorder('blue') })
      }

      if (this.diagRawJson.length > 0) {
        Column({ space: 14 }) {
          Row({ space: 12 }) {
            Column() {
              if (this.diagOk) {
                SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                  .fontSize(20)
                  .fontColor([C_GREEN])
              } else {
                SymbolGlyph($r('sys.symbol.exclamationmark_triangle_fill'))
                  .fontSize(20)
                  .fontColor([C_ORANGE])
              }
            }
            .width(38)
            .height(38)
            .borderRadius(11)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(toneBg(this.diagOk ? 'green' : 'amber'))
            .border({ width: 0.8, color: toneBorder(this.diagOk ? 'green' : 'amber') })

            Column({ space: 2 }) {
              Text(this.diagOk ? '链路状态良好' : '链路需要关注')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(toneFg(this.diagOk ? 'green' : 'amber'))
              Text(this.diagHeadline)
                .fontSize(15)
                .fontWeight(600)
                .fontColor(C_TEXT_PRI)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')

          if (this.isPcMode) {
            Row({ space: 10 }) {
              this.MetricCard({
                icon: $r('sys.symbol.paperplane'),
                label: '最佳传输路径',
                value: formatLinkModeLabel(this.diagBestLayer),
                tone: 'blue'
              })
              this.MetricCard({
                icon: $r('sys.symbol.waveform'),
                label: '平均延迟 RTT',
                value: `${Math.round(this.diagRttMs)} ms`,
                tone: this.diagRttMs < 80 ? 'green' : 'amber'
              })
              this.MetricCard({
                icon: $r('sys.symbol.waveform_1'),
                label: '网络抖动',
                value: `${Math.round(this.diagJitterMs)} ms`,
                tone: 'neutral'
              })
              this.MetricCard({
                icon: $r('sys.symbol.exclamationmark_triangle'),
                label: '丢包率',
                value: `${this.diagLossPct}%`,
                tone: this.diagLossPct > 1 ? 'red' : 'green'
              })
            }
            .width('100%')
          } else {
            Column({ space: 10 }) {
              Row({ space: 10 }) {
                this.MetricCard({
                  icon: $r('sys.symbol.paperplane'),
                  label: '最佳传输路径',
                  value: formatLinkModeLabel(this.diagBestLayer),
                  tone: 'blue'
                })
                this.MetricCard({
                  icon: $r('sys.symbol.waveform'),
                  label: '平均延迟 RTT',
                  value: `${Math.round(this.diagRttMs)} ms`,
                  tone: this.diagRttMs < 80 ? 'green' : 'amber'
                })
              }
              .width('100%')
              Row({ space: 10 }) {
                this.MetricCard({
                  icon: $r('sys.symbol.waveform_1'),
                  label: '网络抖动',
                  value: `${Math.round(this.diagJitterMs)} ms`,
                  tone: 'neutral'
                })
                this.MetricCard({
                  icon: $r('sys.symbol.exclamationmark_triangle'),
                  label: '丢包率',
                  value: `${this.diagLossPct}%`,
                  tone: this.diagLossPct > 1 ? 'red' : 'green'
                })
              }
              .width('100%')
            }
            .width('100%')
          }

          // Local / remote network environment
          Column() {
            Row() {
              Text('本机环境')
                .fontSize(12.5)
                .fontColor(C_TEXT_SEC)
                .layoutWeight(1)
              Text(`${formatNatTypeLabel(this.diagLocalNat)} · IPv6 ${this.diagLocalIpv6 ? '支持' : '无'}`)
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(C_TEXT_PRI)
            }
            .width('100%')
            .height(38)

            Divider().strokeWidth(0.8).color(C_BORDER)

            Row() {
              Text('对端环境')
                .fontSize(12.5)
                .fontColor(C_TEXT_SEC)
                .layoutWeight(1)
              Text(`${formatNatTypeLabel(this.diagRemoteNat)} · IPv6 ${this.diagRemoteIpv6 ? '支持' : '无'}`)
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(C_TEXT_PRI)
            }
            .width('100%')
            .height(38)
          }
          .width('100%')
          .padding({ left: 14, right: 14 })
          .backgroundColor(C_SUBTLE_BG)
          .borderRadius(12)
          .border({ width: 0.8, color: C_BORDER })

          // Plain-language diagnosis panel
          if (this.diagAdvice.length > 0) {
            Column({ space: 6 }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.doc_text'))
                  .fontSize(13)
                  .fontColor([toneFg(this.diagOk ? 'green' : 'amber')])
                Text('诊断结论与建议')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(toneFg(this.diagOk ? 'green' : 'amber'))
              }
              Text(this.diagAdvice)
                .fontSize(13)
                .fontColor(C_TEXT_PRI)
                .lineHeight(20)
                .width('100%')
            }
            .alignItems(HorizontalAlign.Start)
            .padding(14)
            .width('100%')
            .backgroundColor(toneBg(this.diagOk ? 'green' : 'amber'))
            .borderRadius(12)
            .border({ width: 0.8, color: toneBorder(this.diagOk ? 'green' : 'amber') })
          }

          if (this.diagAiPrompt.length > 0) {
            Row() {
              Button({ type: ButtonType.Normal }) {
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.doc_text_on_doc_text'))
                    .fontSize(13)
                    .fontColor([C_ACCENT])
                  Text(this.t('diag.copy_ai'))
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(C_ACCENT)
                }
              }
              .btnTinted(34)
              .padding({ left: 14, right: 14 })
              .onClick(() => {
                SessionStore.getInstance().copyTextToLocalClipboard(this.diagAiPrompt, '已复制 AI 网络优化提示词');
              })
            }
            .width('100%')
          }
        }
        .cardSurface()
        .border({ width: 0.8, color: toneBorder(this.diagOk ? 'green' : 'red') })
      }
    }
    .width('100%')
  }

  @Builder
  private NetworkLogsTabView() {
    Column({ space: 14 }) {
      // System Tailscale Integration
      Column({ space: 12 }) {
        this.CardTitle({
          icon: $r('sys.symbol.checkmark_shield'),
          title: 'Tailscale',
          subtitle: this.t('tail.subtitle'),
          tone: 'violet'
        })

        Row({ space: 10 }) {
          Text(this.t('tail.enable'))
            .fontSize(13)
            .fontColor(C_TEXT_PRI)
            .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.prefTailscaleMode !== 0 })
            .selectedColor(C_ACCENT)
            .onChange((val: boolean) => {
              const cur = SessionStore.getInstance().prefs.tailscaleMode;
              if (val && cur === 0) {
                SessionStore.getInstance().setTailscaleMode(1);
              } else if (!val && cur !== 0) {
                SessionStore.getInstance().setTailscaleMode(0);
              }
            })
        }
        .width('100%')

        Text(this.t('tail.hint'))
          .fontSize(12)
          .fontColor(C_TEXT_SEC)
          .lineHeight(18)
          .width('100%')

        if (this.prefTailscaleMode !== 0) {
          Divider().strokeWidth(0.8).color(C_BORDER)

          Row({ space: 10 }) {
            Text(this.t('tail.only'))
              .fontSize(13)
              .fontColor(C_TEXT_PRI)
              .layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.prefTailscaleMode === 2 })
              .selectedColor(C_ACCENT)
              .onChange((val: boolean) => {
                const target = val ? 2 : 1;
                if (SessionStore.getInstance().prefs.tailscaleMode !== target) {
                  SessionStore.getInstance().setTailscaleMode(target);
                }
              })
          }
          .width('100%')

          Text(this.t(this.prefTailscaleMode === 2 ? 'tail.strict' : 'tail.auto'))
            .fontSize(12)
            .fontColor(C_TEXT_SEC)
            .lineHeight(18)
            .width('100%')
        }
      }
      .cardSurface()

      Column({ space: 14 }) {
        this.CardTitle({
          icon: $r('sys.symbol.wifi'),
          title: '协调与中继服务器 (WAN / Self-Hosted)',
          subtitle: '自建或公共协调 / 中继服务，用于跨网穿透与回退',
          tone: 'blue'
        })

        Column({ space: 6 }) {
          Text('协调服务器地址 (Coord URL)').fieldLabel()
          TextInput({ placeholder: 'https://openuu.1kb.ren', text: this.coordUrlEdit })
            .macField(38)
            .fontSize(13)
            .fontFamily('monospace')
            .onChange((v: string) => { this.coordUrlEdit = v; })
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')

        Column({ space: 6 }) {
          Text('中继服务器地址 (Relay URL)').fieldLabel()
          TextInput({ placeholder: 'https://openuu-relay.1kb.ren', text: this.relayUrlEdit })
            .macField(38)
            .fontSize(13)
            .fontFamily('monospace')
            .onChange((v: string) => { this.relayUrlEdit = v; })
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')

        Column({ space: 6 }) {
          Text('中继令牌 (Relay Token)').fieldLabel()
          TextInput({ placeholder: 'openuu-public-relay-fair-use', text: this.relayTokenEdit })
            .macField(38)
            .fontSize(13)
            .fontFamily('monospace')
            .onChange((v: string) => { this.relayTokenEdit = v; })
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')

        Divider().strokeWidth(0.8).color(C_BORDER)

        Row() {
          Blank()
          Button('保存并应用配置')
            .btnPrimary(34)
            .padding({ left: 18, right: 18 })
            .onClick(() => {
              const cfg = new WanConfigModel();
              cfg.coord_url = this.coordUrlEdit.trim();
              cfg.relay_url = this.relayUrlEdit.trim();
              cfg.relay_auth_token = this.relayTokenEdit.trim();
              const ok = SessionStore.getInstance().updateWanConfig(cfg);
              SessionStore.getInstance().toast(ok ? 'WAN 网络配置已保存' : '配置保存失败');
            })
        }
        .width('100%')
      }
      .cardSurface()

      // Trusted peers
      Column({ space: 12 }) {
        this.CardTitle({
          icon: $r('sys.symbol.checkmark_shield'),
          title: `受信任设备白名单 (${this.trustedPeers.length})`,
          subtitle: '',
          tone: 'green'
        })

        if (this.trustedPeers.length === 0) {
          Text('首次输入密码连接成功后，远端设备会自动加入免密信任列表。')
            .fontSize(12.5)
            .fontColor(C_TEXT_SEC)
            .lineHeight(18)
            .width('100%')
        } else {
          Column() {
            ForEach(this.trustedPeers, (tp: TrustedPeerModel, idx: number) => {
              Column() {
                if (idx > 0) {
                  Divider().strokeWidth(0.8).color(C_BORDER)
                }
                Row({ space: 10 }) {
                  SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                    .fontSize(16)
                    .fontColor([C_GREEN])
                  Text(tp.device_name.length > 0 ? tp.device_name : tp.device_id)
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(C_TEXT_PRI)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  if (tp.device_code.length > 0) {
                    Text(formatDeviceCodeDisplay(tp.device_code))
                      .fontSize(11.5)
                      .fontFamily('monospace')
                      .fontColor(C_TEXT_SEC)
                  }
                  Button('撤销信任')
                    .btnDanger(26)
                    .fontSize(11.5)
                    .borderRadius(7)
                    .padding({ left: 10, right: 10 })
                    .onClick(() => {
                      SessionStore.getInstance().removeTrustedPeer(tp.device_id);
                    })
                }
                .width('100%')
                .height(46)
              }
              .width('100%')
            }, (tp: TrustedPeerModel) => tp.device_id)
          }
          .width('100%')
          .padding({ left: 12, right: 10 })
          .backgroundColor(C_SUBTLE_BG)
          .borderRadius(12)
          .border({ width: 0.8, color: C_BORDER })
        }
      }
      .cardSurface()

      // Logs
      Column({ space: 12 }) {
        Row() {
          Row() {
            this.CardTitle({
              icon: $r('sys.symbol.doc_plaintext'),
              title: '运行与连接日志',
              subtitle: '',
              tone: 'neutral'
            })
          }
          .layoutWeight(1)

          Button({ type: ButtonType.Normal }) {
            Row({ space: 5 }) {
              SymbolGlyph($r('sys.symbol.doc_text_on_doc_text'))
                .fontSize(13)
                .fontColor([C_TEXT_PRI])
              Text('复制全部日志')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(C_TEXT_PRI)
            }
          }
          .btnSecondary(30)
          .onClick(() => {
            SessionStore.getInstance().copyTextToLocalClipboard(this.logs.join('\n'), '已复制全部运行日志');
          })
        }
        .width('100%')

        Column({ space: 4 }) {
          ForEach(this.logs.slice(0, 40), (line: string, idx: number) => {
            Text(line)
              .fontSize(11)
              .fontFamily('monospace')
              .fontColor(C_TEXT_SEC)
              .lineHeight(16)
              .width('100%')
          }, (l: string, i: number) => `${i}_${l}`)
        }
        .padding(12)
        .width('100%')
        .backgroundColor(C_SUBTLE_BG)
        .borderRadius(10)
        .border({ width: 0.8, color: C_BORDER })
      }
      .cardSurface()
    }
    .width('100%')
  }

  @Builder
  private SettingsTabView() {
    Column({ space: 14 }) {
      // Language (& Layout on Tablet / PC only)
      Column({ space: 14 }) {
        this.CardTitle({
          icon: $r('sys.symbol.translate'),
          title: this.isTabletWidth ? this.t('settings.language') : this.t('set.lang'),
          subtitle: '',
          tone: 'blue'
        })

        Scroll() {
          Row({ space: 2 }) {
            ForEach(SUPPORTED_LANGUAGES, (opt: LanguageOption) => {
              Text(opt.label)
                .height(26)
                .padding({ left: 12, right: 12 })
                .fontSize(12)
                .fontWeight(this.prefLang === opt.code ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.prefLang === opt.code ? C_TEXT_PRI : C_TEXT_SEC)
                .backgroundColor(this.prefLang === opt.code ? C_CARD : Color.Transparent)
                .borderRadius(7)
                .shadow(this.prefLang === opt.code ? SHADOW_SEG : SHADOW_NONE)
                .onClick(() => {
                  const s = SessionStore.getInstance();
                  s.prefs.language = opt.code;
                  s.savePreferences();
                })
            }, (o: LanguageOption) => o.code)
          }
          .padding(2)
          .backgroundColor(C_TRACK)
          .borderRadius(9)
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .align(Alignment.TopStart)
        .width('100%')

        if (this.isTabletWidth) {
          Divider().strokeWidth(0.8).color(C_BORDER)

          Row({ space: 10 }) {
            Text(this.t('settings.layout'))
              .fontSize(13)
              .fontColor(C_TEXT_PRI)
              .layoutWeight(1)
            this.Segmented('layout')
          }
          .width('100%')
        }
      }
      .cardSurface()

      // Video, Audio & Synergy
      Column({ space: 4 }) {
        this.CardTitle({
          icon: $r('sys.symbol.video'),
          title: '画面、音频与协同交互',
          subtitle: '',
          tone: 'violet'
        })

        Column({ space: 6 }) {
          Text(this.t('set.quality'))
            .fontSize(13)
            .fontColor(C_TEXT_PRI)
          Scroll() {
            this.Segmented('quality')
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
          .align(Alignment.TopStart)
          if (this.prefQualityMode === QUALITY_LOCKED) {
            Text(this.t('quality.locked.detail'))
              .fontSize(12)
              .fontColor(C_TEXT_SEC)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .padding({ top: 8, bottom: 8 })
        .width('100%')

        Divider().strokeWidth(0.8).color(C_BORDER)

        this.PrefToggleRow('hevc', true)
        this.PrefToggleRow('audio', true)
        this.PrefToggleRow('mute', true)
        this.PrefToggleRow('ctrl', true)
        this.PrefToggleRow('clip', false)
      }
      .cardSurface()
      .padding({ left: 18, right: 18, top: 18, bottom: 12 })

      // About OpenUU
      Column({ space: 12 }) {
        this.CardTitle({
          icon: $r('sys.symbol.checkmark_shield'),
          title: this.t('settings.about'),
          subtitle: `OpenUU for HarmonyOS · v0.12.1 (Core v${this.coreVersion})`,
          tone: 'green'
        })

        Divider().strokeWidth(0.8).color(C_BORDER)

        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text(this.t('settings.website'))
              .fontSize(12)
              .fontColor(C_TEXT_SEC)
            Text('https://openuu.1kb.ren')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontFamily('monospace')
              .fontColor(C_TEXT_PRI)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Button(this.t('settings.copy_url'))
            .btnTinted(30)
            .fontSize(12)
            .onClick(() => {
              SessionStore.getInstance().copyTextToLocalClipboard(
                'https://openuu.1kb.ren',
                this.t('settings.copied_url')
              );
            })
        }
        .width('100%')
        .padding({ top: 2, bottom: 2 })
      }
      .cardSurface()
    }
    .width('100%')
  }

  // ==========================================================================
  // 1) HarmonyOS PC / 2in1 Desktop Workbench (1:1 macOS OpenUU Workspace)
  // ==========================================================================

  @Builder
  private DesktopSidebarItem(idx: number) {
    Row({ space: 10 }) {
      this.NavGlyph(idx, 16)

      Text(this.tabTitle(idx))
        .fontSize(13.5)
        .fontWeight(this.currentTab === idx ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.currentTab === idx ? C_ACCENT : C_TEXT_PRI)
        .layoutWeight(1)

      if (idx === 1 && this.savedDevices.length > 0) {
        Text(this.onlineDeviceCount() > 0
          ? `${this.onlineDeviceCount()}/${this.savedDevices.length}`
          : `${this.savedDevices.length}`)
          .fontSize(10.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.onlineDeviceCount() > 0 ? C_GREEN_TEXT : C_TEXT_SEC)
          .padding({ left: 7, right: 7, top: 1.5, bottom: 1.5 })
          .backgroundColor(this.onlineDeviceCount() > 0 ? toneBg('green') : 'rgba(0, 0, 0, 0.05)')
          .border({ width: 0.8, color: this.onlineDeviceCount() > 0 ? toneBorder('green') : 'rgba(0, 0, 0, 0.04)' })
          .borderRadius(9)
      }
    }
    .width('100%')
    .height(34)
    .padding({ left: 10, right: 8 })
    .backgroundColor(this.currentTab === idx ? 'rgba(0, 122, 255, 0.11)' : Color.Transparent)
    .borderRadius(8)
    .onClick(() => {
      this.selectTab(idx);
    })
  }

  @Builder
  private DesktopPcWorkbench() {
    Row() {
      // Left Sidebar Navigation Rail (matches macOS 198-206pt sidebar)
      Column({ space: 2 }) {
        // Brand mark + version header
        Row({ space: 10 }) {
          Image($r('app.media.brand_mark'))
            .width(34)
            .height(34)
            .borderRadius(9)
            .shadow({ radius: 6, color: 'rgba(15, 23, 42, 0.16)', offsetY: 1 })
          Column({ space: 1 }) {
            Row({ space: 6 }) {
              Text('OpenUU')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(C_TEXT_PRI)
              Text(`v${this.coreVersion}`)
                .fontSize(9.5)
                .fontFamily('monospace')
                .fontColor(C_TEXT_SEC)
                .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                .backgroundColor('rgba(0, 0, 0, 0.05)')
                .borderRadius(5)
            }
            Text('跨端无感窗口流控')
              .fontSize(10.5)
              .fontColor(C_TEXT_SEC)
              .maxLines(1)
          }
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .padding({ left: 6, right: 6, top: 8, bottom: 16 })

        Text('工作区')
          .fontSize(10.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT_MUTED)
          .width('100%')
          .padding({ left: 10, bottom: 4 })

        this.DesktopSidebarItem(0)
        this.DesktopSidebarItem(1)
        this.DesktopSidebarItem(2)

        Text('系统')
          .fontSize(10.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT_MUTED)
          .width('100%')
          .padding({ left: 10, top: 14, bottom: 4 })

        this.DesktopSidebarItem(3)
        this.DesktopSidebarItem(4)

        Blank()

        // Bottom-left Community Group Chat & Announcements strip (1:1 macOS SidebarCommunityBar)
        this.SidebarCommunityBar()

        // Bottom Live Global Status Card (matches macOS sidebar bottom card)
        Column({ space: 8 }) {
          Row({ space: 7 }) {
            Column()
              .width(7)
              .height(7)
              .borderRadius(3.5)
              .backgroundColor(this.connected ? C_GREEN : C_ACCENT)
            Text(this.connected ? '远控会话已连接' : '鸿蒙控制端就绪')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT_PRI)
              .layoutWeight(1)
          }
          .width('100%')

          Row({ space: 7 }) {
            Column()
              .width(7)
              .height(7)
              .borderRadius(3.5)
              .backgroundColor(this.activeWindows.length > 0 ? C_ACCENT : C_TEXT_MUTED)
            Text(`当前打开 ${this.activeWindows.length} 个远端窗口`)
              .fontSize(11)
              .fontColor(C_TEXT_SEC)
              .layoutWeight(1)
          }
          .width('100%')

          if (this.connected) {
            Button({ type: ButtonType.Normal }) {
              Row({ space: 5 }) {
                SymbolGlyph($r('sys.symbol.power'))
                  .fontSize(12)
                  .fontColor([C_RED_TEXT])
                Text('断开当前连接')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(C_RED_TEXT)
              }
            }
            .btnDanger(28)
            .width('100%')
            .borderRadius(7)
            .margin({ top: 2 })
            .onClick(() => {
              SessionStore.getInstance().disconnectSession();
            })
          }
        }
        .padding(12)
        .width('100%')
        .backgroundColor('rgba(255, 255, 255, 0.72)')
        .borderRadius(12)
        .border({ width: 0.8, color: C_HAIRLINE })
      }
      .width(214)
      .height('100%')
      .padding({ left: 10, right: 10, top: 10, bottom: 12 })
      .backgroundColor(C_SIDEBAR)
      .border({ width: { right: 1 }, color: C_HAIRLINE })

      // Main Right Content Pane
      Column() {
        // Top Toolbar Header (matches macOS topToolbarHeader)
        Row({ space: 12 }) {
          Column({ space: 3 }) {
            Text(this.tabTitle(this.currentTab))
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor(C_TEXT_PRI)
            Text(this.tabSubtitle(this.currentTab))
              .fontSize(12)
              .fontColor(C_TEXT_SEC)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          if (this.connected) {
            this.StatusPill({
              label: `${formatDeviceCodeDisplay(this.activeTarget)} · ${this.linkTransport === 'tailscale_system' ? 'Tailscale · ' : ''}${this.rttMs}ms`,
              tone: 'green',
              mono: true
            })
          } else if (this.connecting) {
            this.StatusPill({ label: '正在连接…', tone: 'blue', mono: false })
          }
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: 16, bottom: 14 })
        .backgroundColor(C_CANVAS)
        .border({ width: { bottom: 1 }, color: C_BORDER })

        // Active Tab Body (HarmonyOS PC always spawns independent windows — never inline inside main panel)
        Scroll() {
          Column({ space: 18 }) {
            if (this.currentTab === 0) {
              // Dual Hero Cards Row (1:1 macOS RemoteControlHomeView)
              Row({ space: 18 }) {
                Column() {
                  this.LocalControllerHeroCard()
                }
                .layoutWeight(1)

                Column() {
                  this.RemoteConnectHeroCard(false)
                }
                .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)

              this.LanDiscoverySection()

              if (this.connected) {
                this.DesktopRemoteAppCatalog()
              } else {
                this.QuickRecentDevicesSection()
              }
            } else if (this.currentTab === 1) {
              this.DevicesTabView()
            } else if (this.currentTab === 2) {
              this.LinkDiagTabView()
            } else if (this.currentTab === 3) {
              this.NetworkLogsTabView()
            } else {
              this.SettingsTabView()
            }
          }
          .width('100%')
          .padding({ left: 24, right: 24, top: 20, bottom: 44 })
          .alignItems(HorizontalAlign.Start)
        }
        .align(Alignment.TopStart)
        .layoutWeight(1)
        .width('100%')
        .backgroundColor(C_CANVAS)

        // Bottom Status Bar (matches macOS bottomStatusBar)
        Row({ space: 8 }) {
          Column()
            .width(7)
            .height(7)
            .borderRadius(3.5)
            .backgroundColor(this.connected ? C_GREEN : C_TEXT_MUTED)

          Text(this.statusText)
            .fontSize(11.5)
            .fontColor(C_TEXT_SEC)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          Button({ type: ButtonType.Normal }) {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.doc_plaintext'))
                .fontSize(11)
                .fontColor([C_TEXT_SEC])
              Text('复制诊断日志')
                .fontSize(10.5)
                .fontColor(C_TEXT_SEC)
            }
          }
          .height(22)
          .backgroundColor(C_CARD)
          .border({ width: 0.8, color: C_INPUT_BORDER })
          .borderRadius(6)
          .padding({ left: 8, right: 8 })
          .onClick(() => {
            SessionStore.getInstance().copyTextToLocalClipboard(this.logs.join('\n'), '已复制诊断日志');
          })
        }
        .width('100%')
        .height(32)
        .padding({ left: 18, right: 14 })
        .backgroundColor(C_SIDEBAR)
        .border({ width: { top: 1 }, color: C_HAIRLINE })
      }
      .layoutWeight(1)
      .height('100%')
      .backgroundColor(C_CANVAS)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_CANVAS)
  }

  @Builder
  private DesktopInlineRemoteWorkbench() {
    Column() {
      // Inline window tab strip + quick actions
      Row({ space: 8 }) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.inlineWindows(), (win: ActiveRemoteWindow) => {
              Row({ space: 6 }) {
                if (win.iconPngB64 && win.iconPngB64.length > 0) {
                  Image(`data:image/png;base64,${win.iconPngB64}`)
                    .width(16)
                    .height(16)
                    .borderRadius(4)
                }
                Text(win.title)
                  .fontSize(12)
                  .fontWeight(this.selectedWindowId === win.windowId ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.selectedWindowId === win.windowId ? C_TEXT_PRI : C_TEXT_SEC)
                  .maxLines(1)
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(11)
                  .fontColor([C_TEXT_MUTED])
                  .onClick(() => {
                    SessionStore.getInstance().closeRemoteStreamWindow(win.windowId);
                  })
              }
              .height(28)
              .padding({ left: 10, right: 8 })
              .backgroundColor(this.selectedWindowId === win.windowId ? C_CARD : Color.Transparent)
              .border({ width: 0.8, color: this.selectedWindowId === win.windowId ? C_BORDER : Color.Transparent })
              .shadow(this.selectedWindowId === win.windowId ? SHADOW_SEG : SHADOW_NONE)
              .borderRadius(8)
              .onClick(() => {
                SessionStore.getInstance().selectActiveWindow(win.windowId);
              })
            }, (w: ActiveRemoteWindow) => `${w.windowId}_${w.title}`)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .align(Alignment.TopStart)
        .layoutWeight(1)

        Button('独立窗口弹出')
          .btnPrimary(28)
          .fontSize(11.5)
          .borderRadius(8)
          .onClick(() => {
            const sel = this.activeSelectedWin();
            if (sel !== null) {
              SessionStore.getInstance().openRemoteWindow(sel.bundleId, sel.windowId, sel.title, sel.logicalW, sel.logicalH, true);
            }
          })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 8, bottom: 8 })
      .backgroundColor(C_SIDEBAR)
      .border({ width: { bottom: 1 }, color: C_HAIRLINE })

      if (this.activeSelectedWin() !== null) {
        RemoteSurfaceCanvas({
          windowId: this.activeSelectedWin()!.windowId,
          remoteLogicalW: this.activeSelectedWin()!.logicalW,
          remoteLogicalH: this.activeSelectedWin()!.logicalH,
          touchWorkbenchMode: false,
          touchGestureMode: 'direct',
          showVirtualKeyboardBar: this.showDesktopImeBar
        })
          .layoutWeight(1)
          .width('100%')
      }
    }
    .layoutWeight(1)
    .width('100%')
  }

  // ==========================================================================
  // 2) HarmonyOS Phone / Tablet Snug Touch Workbench
  // ==========================================================================

  @Builder
  private MobileHomeView() {
    Column() {
      // Top app bar
      Row({ space: 10 }) {
        Image($r('app.media.brand_mark'))
          .width(30)
          .height(30)
          .borderRadius(8)
          .shadow({ radius: 4, color: 'rgba(15, 23, 42, 0.14)', offsetY: 1 })
        Column({ space: 0 }) {
          Text('OpenUU')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT_PRI)
          Text(this.tabTitle(this.currentTab))
            .fontSize(11)
            .fontColor(C_TEXT_SEC)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.connected) {
          Button({ type: ButtonType.Capsule }) {
            Row({ space: 5 }) {
              SymbolGlyph($r('sys.symbol.display'))
                .fontSize(13)
                .fontColor(['#FFFFFF'])
              Text('返回远控画面')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
            }
          }
          .height(30)
          .padding({ left: 12, right: 12 })
          .backgroundColor(C_ACCENT)
          .onClick(() => { this.mobileSessionMinimized = false; })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 10 })
      .backgroundColor(C_CARD)
      .border({ width: { bottom: 0.8 }, color: C_BORDER })

      Scroll() {
        Column({ space: 14 }) {
          if (this.currentTab === 0) {
            this.RemoteConnectHeroCard(true)
            this.LanDiscoverySection()
            this.QuickRecentDevicesSection()
          } else if (this.currentTab === 1) {
            this.DevicesTabView()
          } else if (this.currentTab === 2) {
            this.LinkDiagTabView()
          } else if (this.currentTab === 3) {
            this.NetworkLogsTabView()
          } else {
            this.SettingsTabView()
          }
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 14, bottom: 44 })
        .alignItems(HorizontalAlign.Start)
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')
      .backgroundColor(C_CANVAS)

      this.MobileBottomBar()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_CANVAS)
  }

  @Builder
  private MobileBottomBar() {
    Row() {
      ForEach([0, 1, 2, 3, 4], (idx: number) => {
        Column({ space: 3 }) {
          Column() {
            this.NavGlyph(idx, 18)
          }
          .width(44)
          .height(26)
          .borderRadius(13)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(this.currentTab === idx ? C_ACCENT_SOFT : Color.Transparent)

          Text(this.mobileTabTitle(idx))
            .width('100%')
            .textAlign(TextAlign.Center)
            .fontSize(10.5)
            .fontWeight(this.currentTab === idx ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.currentTab === idx ? C_ACCENT : C_TEXT_SEC)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .padding({ left: 2, right: 2 })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)
        .padding({ top: 6, bottom: 8 })
        .onClick(() => { this.selectTab(idx); })
      }, (i: number) => `${i}_${this.prefLang}_${this.currentTab === i}`)
    }
    .width('100%')
    .backgroundColor('rgba(255, 255, 255, 0.94)')
    .backdropBlur(20)
    .border({ width: { top: 0.8 }, color: C_BORDER })
  }

  @Builder
  private MobileDockItem(kind: string) {
    Column({ space: 3 }) {
      if (kind === 'apps') {
        SymbolGlyph($r('sys.symbol.square_grid_2x2'))
          .fontSize(18)
          .fontColor([this.mobileDockActive(kind) ? '#FFFFFF' : D_TEXT])
      } else if (kind === 'touch') {
        SymbolGlyph($r('sys.symbol.hand_draw'))
          .fontSize(18)
          .fontColor([D_TEXT])
      } else if (kind === 'keyboard') {
        SymbolGlyph($r('sys.symbol.keyboard'))
          .fontSize(18)
          .fontColor([this.mobileDockActive(kind) ? '#FFFFFF' : D_TEXT])
      } else if (kind === 'snug') {
        SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
          .fontSize(18)
          .fontColor([this.mobileDockActive(kind) ? '#FFFFFF' : D_TEXT])
      } else {
        SymbolGlyph($r('sys.symbol.dot_grid_2x2'))
          .fontSize(18)
          .fontColor([this.mobileDockActive(kind) ? '#FFFFFF' : D_TEXT])
      }
      Text(this.mobileDockLabel(kind))
        .fontSize(10.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.mobileDockActive(kind) ? '#FFFFFF' : D_TEXT_SEC)
        .maxLines(1)
    }
    .layoutWeight(1)
    .height(50)
    .justifyContent(FlexAlign.Center)
    .backgroundColor(this.mobileDockActive(kind) ? C_ACCENT : D_DOCK_ITEM)
    .borderRadius(12)
    .onClick(() => {
      this.onMobileDock(kind);
    })
  }

  private mobileDockLabel(kind: string): string {
    if (kind === 'apps') return '应用';
    if (kind === 'touch') return this.touchModeLabel();
    if (kind === 'keyboard') return '键盘';
    if (kind === 'snug') return '自适应';
    return '更多';
  }

  private mobileDockActive(kind: string): boolean {
    if (kind === 'apps') return this.showMobileAppSheet;
    if (kind === 'keyboard') return this.showMobileKeyboardBar;
    if (kind === 'snug') return this.showMobileSnugSheet;
    if (kind === 'more') return this.showMobileMoreSheet;
    return false;
  }

  private onMobileDock(kind: string): void {
    if (kind === 'apps') {
      this.showMobileAppSheet = !this.showMobileAppSheet;
      this.showMobileSnugSheet = false;
      this.showMobileMoreSheet = false;
    } else if (kind === 'touch') {
      const s = SessionStore.getInstance();
      s.prefs.touchMode = this.prefTouchMode === 'scroll'
        ? 'trackpad'
        : (this.prefTouchMode === 'trackpad' ? 'direct' : 'scroll');
      s.savePreferences();
    } else if (kind === 'keyboard') {
      this.showMobileKeyboardBar = !this.showMobileKeyboardBar;
    } else if (kind === 'snug') {
      this.showMobileSnugSheet = !this.showMobileSnugSheet;
      this.showMobileAppSheet = false;
      this.showMobileMoreSheet = false;
    } else {
      this.showMobileMoreSheet = !this.showMobileMoreSheet;
      this.showMobileAppSheet = false;
      this.showMobileSnugSheet = false;
    }
  }

  @Builder
  private MobileSnugFullscreenWorkspace() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        if (this.activeSelectedWin() !== null) {
          RemoteSurfaceCanvas({
            windowId: this.activeSelectedWin()!.windowId,
            remoteLogicalW: this.activeSelectedWin()!.logicalW,
            remoteLogicalH: this.activeSelectedWin()!.logicalH,
            touchWorkbenchMode: true,
            touchGestureMode: this.prefTouchMode,
            showVirtualKeyboardBar: this.showMobileKeyboardBar
          })
            .layoutWeight(1)
            .width('100%')
        } else {
          Column({ space: 12 }) {
            LoadingProgress().width(32).height(32).color('#60A5FA')
            Text(this.statusText)
              .fontSize(13)
              .fontColor(D_TEXT_SEC)
          }
          .justifyContent(FlexAlign.Center)
          .layoutWeight(1)
          .width('100%')
          .backgroundColor(D_CANVAS)
        }

        // Bottom thumb-friendly Snug Dock (5 core buttons)
        Row({ space: 6 }) {
          this.MobileDockItem('apps')
          this.MobileDockItem('touch')
          this.MobileDockItem('keyboard')
          this.MobileDockItem('snug')
          this.MobileDockItem('more')
        }
        .width('100%')
        .padding({ left: 8, right: 8, top: 8, bottom: 10 })
        .backgroundColor(D_DOCK)
        .backdropBlur(20)
        .border({ width: { top: 0.5 }, color: 'rgba(255, 255, 255, 0.10)' })
      }
      .width('100%')
      .height('100%')

      // Floating compact top capsule pill on Mobile Snug workspace
      Row({ space: 8 }) {
        Column()
          .width(6)
          .height(6)
          .borderRadius(3)
          .backgroundColor('#34D399')
        Text(this.activeSelectedWin() !== null ? this.activeSelectedWin()!.title : 'OpenUU')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(D_TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: 150 })
        Text(`${this.rttMs}ms`)
          .fontSize(10.5)
          .fontFamily('monospace')
          .fontColor('#34D399')
        Column()
          .width(0.5)
          .height(12)
          .backgroundColor('rgba(255, 255, 255, 0.18)')
        SymbolGlyph($r('sys.symbol.house'))
          .fontSize(13)
          .fontColor([D_TEXT])
          .onClick(() => { this.mobileSessionMinimized = true; })
      }
      .height(28)
      .padding({ left: 11, right: 11 })
      .backgroundColor('rgba(28, 28, 32, 0.62)')
      .backdropBlur(24)
      .borderRadius(14)
      .border({ width: 0.5, color: 'rgba(255, 255, 255, 0.20)' })
      .shadow({ radius: 14, color: 'rgba(0, 0, 0, 0.35)', offsetY: 3 })
      .position({ x: 12, y: 10 })

      // Mobile App Switcher Sheet
      if (this.showMobileAppSheet) {
        Column({ space: 12 }) {
          this.SheetHandle()
          Row({ space: 8 }) {
            Text('远端应用与窗口')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(C_TEXT_PRI)
              .layoutWeight(1)
            Button('远程桌面')
              .btnPrimary(30)
              .fontSize(12)
              .backgroundColor(C_EMERALD_ACTION)
              .shadow(SHADOW_NONE)
              .onClick(() => {
                SessionStore.getInstance().openFullDesktop(false);
                this.showMobileAppSheet = false;
              })
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(13)
                .fontColor([C_TEXT_SEC])
            }
            .width(30)
            .height(30)
            .backgroundColor(C_TRACK)
            .onClick(() => { this.showMobileAppSheet = false; })
          }
          .width('100%')

          Scroll() {
            Column() {
              ForEach(this.remoteApps, (app: RemoteAppSummary, idx: number) => {
                Column() {
                  if (idx > 0) {
                    Divider().strokeWidth(0.8).color(C_BORDER).margin({ left: 50 })
                  }
                  Row({ space: 12 }) {
                    if (app.icon_png_b64 && app.icon_png_b64.length > 0) {
                      Image(`data:image/png;base64,${app.icon_png_b64}`)
                        .width(30)
                        .height(30)
                        .borderRadius(8)
                    } else {
                      Image($r('app.media.app_icon'))
                        .width(30)
                        .height(30)
                        .borderRadius(8)
                    }
                    Text(app.name)
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(C_TEXT_PRI)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                    Button('打开')
                      .btnTinted(28)
                      .fontSize(12)
                      .borderRadius(14)
                      .onClick(() => {
                        SessionStore.getInstance().openRemoteAppPrimary(app, false);
                        this.showMobileAppSheet = false;
                      })
                  }
                  .width('100%')
                  .padding({ left: 10, right: 10, top: 9, bottom: 9 })
                }
                .width('100%')
              }, (a: RemoteAppSummary) => `${a.bundle_id}_${a.pid}`)
            }
            .width('100%')
            .backgroundColor(C_SUBTLE_BG)
            .borderRadius(12)
            .border({ width: 0.8, color: C_BORDER })
          }
          .align(Alignment.TopStart)
          .scrollBar(BarState.Off)
          .constraintSize({ maxHeight: 300 })
          .width('100%')
        }
        .padding({ left: 16, right: 16, top: 8, bottom: 16 })
        .margin({ left: 8, right: 8, bottom: 74 })
        .backgroundColor(C_CARD)
        .borderRadius(20)
        .shadow(SHADOW_SHEET)
      }

      // Mobile Snug Density & Font Zoom Sheet
      if (this.showMobileSnugSheet) {
        Column({ space: 14 }) {
          this.SheetHandle()
          Row() {
            Column({ space: 2 }) {
              Text('移动端自适应视口')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(C_TEXT_PRI)
              Text('按手机屏幕重排远端窗口，文字更易读')
                .fontSize(11.5)
                .fontColor(C_TEXT_SEC)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.prefSnugEnabled })
              .selectedColor(C_ACCENT)
              .onChange((val: boolean) => {
                const s = SessionStore.getInstance();
                s.prefs.snugEnabled = val;
                s.savePreferences();
                s.syncSnugViewportForActiveWindow();
              })
          }
          .width('100%')

          Column({ space: 4 }) {
            Row() {
              Text('视口密度')
                .fontSize(12.5)
                .fontColor(C_TEXT_SEC)
                .layoutWeight(1)
              Text(`${this.prefSnugDensityPct}%`)
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontFamily('monospace')
                .fontColor(C_TEXT_PRI)
            }
            .width('100%')
            Slider({ value: this.prefSnugDensityPct, min: 75, max: 150, step: 5 })
              .width('100%')
              .selectedColor(C_ACCENT)
              .trackColor(C_TRACK)
              .onChange((v: number) => {
                const s = SessionStore.getInstance();
                s.prefs.snugDensityPct = Math.round(v);
                s.savePreferences();
                s.syncSnugViewportForActiveWindow();
              })
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 4 })
          .backgroundColor(C_SUBTLE_BG)
          .borderRadius(12)
          .border({ width: 0.8, color: C_BORDER })

          Row({ space: 2 }) {
            Text('A-  缩小字号')
              .layoutWeight(1)
              .height(32)
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT_PRI)
              .textAlign(TextAlign.Center)
              .backgroundColor(C_CARD)
              .borderRadius(8)
              .shadow(SHADOW_SEG)
              .onClick(() => { SessionStore.getInstance().adjustActiveWindowFontZoom(-1); })

            Text('重置 0')
              .height(32)
              .padding({ left: 14, right: 14 })
              .fontSize(12.5)
              .fontColor(C_TEXT_SEC)
              .textAlign(TextAlign.Center)
              .onClick(() => { SessionStore.getInstance().adjustActiveWindowFontZoom(0); })

            Text('A+  放大字号')
              .layoutWeight(1)
              .height(32)
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT_PRI)
              .textAlign(TextAlign.Center)
              .backgroundColor(C_CARD)
              .borderRadius(8)
              .shadow(SHADOW_SEG)
              .onClick(() => { SessionStore.getInstance().adjustActiveWindowFontZoom(1); })
          }
          .width('100%')
          .padding(2)
          .backgroundColor(C_TRACK)
          .borderRadius(10)

          Button('立即恢复远端原始窗口尺寸')
            .btnDanger(38)
            .width('100%')
            .onClick(() => {
              SessionStore.getInstance().forceRestoreAllRemoteWindows();
              this.showMobileSnugSheet = false;
            })
        }
        .padding({ left: 16, right: 16, top: 8, bottom: 16 })
        .margin({ left: 8, right: 8, bottom: 74 })
        .backgroundColor(C_CARD)
        .borderRadius(20)
        .shadow(SHADOW_SHEET)
      }

      // Mobile More Actions Sheet
      if (this.showMobileMoreSheet) {
        Column({ space: 10 }) {
          this.SheetHandle()
          Row({ space: 10 }) {
            Button({ type: ButtonType.Normal }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.paperplane'))
                  .fontSize(14)
                  .fontColor(['#FFFFFF'])
                Text(this.t('session.send_file'))
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
              }
            }
            .btnPrimary(40)
            .layoutWeight(1)
            .borderRadius(20)
            .onClick(() => {
              const sel = this.activeSelectedWin();
              const wid = sel !== null ? sel.windowId : FULL_DESKTOP_WINDOW_ID;
              SessionStore.getInstance().pickAndSendFile(wid, 400, 300);
              this.showMobileMoreSheet = false;
            })

            Row() {
              PasteButton({ icon: PasteIconStyle.LINES, text: PasteDescription.PASTE, buttonType: ButtonType.Capsule })
                .width('100%')
                .height(40)
                .fontSize(13)
                .onClick((_ev: ClickEvent, res: PasteButtonOnClickResult) => {
                  if (res === PasteButtonOnClickResult.SUCCESS) {
                    SessionStore.getInstance().pushLocalClipboardToRemote();
                  }
                  this.showMobileMoreSheet = false;
                })
            }
            .layoutWeight(1)
          }
          .width('100%')

          Row({ space: 10 }) {
            Button({ type: ButtonType.Normal }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                  .fontSize(14)
                  .fontColor([C_TEXT_PRI])
                Text(this.t('session.keyframe'))
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(C_TEXT_PRI)
              }
            }
            .btnSecondary(40)
            .layoutWeight(1)
            .borderRadius(20)
            .onClick(() => {
              OpenUUNative.requestKeyframe(this.selectedWindowId);
              this.showMobileMoreSheet = false;
            })

            Button({ type: ButtonType.Normal }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.power'))
                  .fontSize(14)
                  .fontColor([C_RED_TEXT])
                Text(this.t('conn.btn_disconnect'))
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(C_RED_TEXT)
              }
            }
            .btnDanger(40)
            .layoutWeight(1)
            .borderRadius(20)
            .onClick(() => {
              this.showMobileMoreSheet = false;
              SessionStore.getInstance().disconnectSession();
            })
          }
          .width('100%')
        }
        .padding({ left: 16, right: 16, top: 8, bottom: 16 })
        .margin({ left: 8, right: 8, bottom: 74 })
        .backgroundColor(C_CARD)
        .borderRadius(20)
        .shadow(SHADOW_SHEET)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(D_CANVAS)
  }

  private activeGroupTabs(): Array<GroupChatTabModel> {
    if (this.communityFeed === null || !this.communityFeed.group_chat) {
      return [];
    }
    return this.communityFeed.group_chat.tabs ?? [];
  }

  private activeGroupTab(): GroupChatTabModel | null {
    const tabs = this.activeGroupTabs();
    if (tabs.length === 0) {
      return null;
    }
    for (let i = 0; i < tabs.length; i++) {
      if (tabs[i].id === this.selectedGroupTabId) {
        return tabs[i];
      }
    }
    return tabs[0];
  }

  private activeAnnouncements(): Array<AnnouncementItemModel> {
    if (this.communityFeed === null || !this.communityFeed.announcements || !this.communityFeed.announcements.enabled) {
      return [];
    }
    return this.communityFeed.announcements.items ?? [];
  }

  private selectedAnnouncement(): AnnouncementItemModel | null {
    const items = this.activeAnnouncements();
    if (items.length === 0) {
      return null;
    }
    for (let i = 0; i < items.length; i++) {
      if (items[i].id === this.selectedAnnouncementId) {
        return items[i];
      }
    }
    return items[0];
  }

  private formatShortAnnouncementDate(raw: string): string {
    const t = raw.trim();
    if (t.length >= 10) {
      return t.substring(0, 10);
    }
    return t;
  }

  @Builder
  private SidebarCommunityBar() {
    // Only show Announcements (no group chat / community chat entry for AppGallery compliance)
    Row({ space: 6 }) {
      // Announcements with unread red dot
      Stack({ alignContent: Alignment.TopEnd }) {
        Column({ space: 4 }) {
          if (this.communityFeed !== null && this.communityFeed.announcements &&
              this.communityFeed.announcements.entry_image_url && this.communityFeed.announcements.entry_image_url.length > 0) {
            Image(this.communityFeed.announcements.entry_image_url)
              .width(20)
              .height(20)
              .borderRadius(5)
              .objectFit(ImageFit.Cover)
          } else {
            SymbolGlyph($r('sys.symbol.bell_fill'))
              .fontSize(16)
              .fontColor([C_ORANGE])
          }
          Text(
            (this.communityFeed !== null && this.communityFeed.announcements &&
              this.communityFeed.announcements.entry_title && this.communityFeed.announcements.entry_title.length > 0)
              ? this.communityFeed.announcements.entry_title
              : '公告'
          )
            .fontSize(10.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT_PRI)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .padding({ top: 8, bottom: 8, left: 4, right: 4 })
        .backgroundColor('rgba(255, 255, 255, 0.72)')
        .borderRadius(10)
        .border({ width: 0.8, color: C_HAIRLINE })

        if (this.unreadAnnouncementCount > 0) {
          Column()
            .width(8)
            .height(8)
            .borderRadius(4)
            .backgroundColor(C_RED)
            .border({ width: 1.5, color: C_CARD })
            .margin({ top: 5, right: 6 })
        }
      }
      .layoutWeight(1)
      .onClick(() => {
        this.showingAnnouncementsModal = true;
        const items = this.activeAnnouncements();
        if (items.length > 0) {
          this.selectedAnnouncementId = items[0].id;
          SessionStore.getInstance().markAnnouncementRead(items[0].id);
        }
        if (this.communityFeed === null) {
          SessionStore.getInstance().refreshCommunityFeed(false);
        }
      })
    }
    .width('100%')
    .margin({ bottom: 8 })
  }

  @Builder
  private GroupChatModalOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('rgba(15, 23, 42, 0.30)')
        .onClick(() => {
          this.showingGroupChatModal = false;
        })

      Column({ space: 14 }) {
        // Modal Header
        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text(
              (this.communityFeed !== null && this.communityFeed.group_chat &&
                this.communityFeed.group_chat.modal_title && this.communityFeed.group_chat.modal_title.length > 0)
                ? this.communityFeed.group_chat.modal_title
                : '加入 OpenUU 交流群'
            )
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(C_TEXT_PRI)
            if (this.communityFeed !== null && this.communityFeed.group_chat &&
                this.communityFeed.group_chat.modal_subtitle && this.communityFeed.group_chat.modal_subtitle.length > 0) {
              Text(this.communityFeed.group_chat.modal_subtitle)
                .fontSize(12)
                .fontColor(C_TEXT_SEC)
            }
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Button({ type: ButtonType.Normal }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(14)
              .fontColor([C_TEXT_SEC])
          }
          .width(28)
          .height(28)
          .backgroundColor(C_SUBTLE_BG)
          .borderRadius(7)
          .onClick(() => {
            SessionStore.getInstance().refreshCommunityFeed(true);
          })

          Button({ type: ButtonType.Normal }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(13)
              .fontColor([C_TEXT_SEC])
          }
          .width(28)
          .height(28)
          .backgroundColor(C_SUBTLE_BG)
          .borderRadius(7)
          .onClick(() => {
            this.showingGroupChatModal = false;
          })
        }
        .width('100%')

        Divider().color(C_BORDER)

        if (this.communityLoading && this.activeGroupTabs().length === 0) {
          Column({ space: 10 }) {
            LoadingProgress().width(28).height(28).color(C_ACCENT)
            Text('正在加载群聊信息...').fontSize(12.5).fontColor(C_TEXT_SEC)
          }
          .width('100%')
          .padding({ top: 36, bottom: 36 })
        } else if (this.activeGroupTabs().length === 0) {
          Column({ space: 8 }) {
            Text(this.communityError.length > 0 ? `加载失败：${this.communityError}` : '暂无可用的群聊入口')
              .fontSize(13)
              .fontColor(C_TEXT_SEC)
            Button('重试')
              .height(32)
              .fontSize(12.5)
              .fontColor('#FFFFFF')
              .backgroundColor(C_ACCENT)
              .borderRadius(8)
              .onClick(() => {
                SessionStore.getInstance().refreshCommunityFeed(true);
              })
          }
          .width('100%')
          .padding({ top: 30, bottom: 30 })
        } else {
          if (this.activeGroupTabs().length > 1) {
            Row({ space: 4 }) {
              ForEach(this.activeGroupTabs(), (tab: GroupChatTabModel) => {
                Button(tab.label)
                  .layoutWeight(1)
                  .height(30)
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(
                    (this.activeGroupTab() !== null && this.activeGroupTab()!.id === tab.id) ? C_TEXT_PRI : C_TEXT_SEC
                  )
                  .backgroundColor(
                    (this.activeGroupTab() !== null && this.activeGroupTab()!.id === tab.id) ? C_CARD : Color.Transparent
                  )
                  .borderRadius(7)
                  .onClick(() => {
                    this.selectedGroupTabId = tab.id;
                  })
              }, (t: GroupChatTabModel) => t.id)
            }
            .width('100%')
            .padding(3)
            .backgroundColor(C_TRACK)
            .borderRadius(9)
          }

          if (this.activeGroupTab() !== null) {
            Column({ space: 12 }) {
              if (this.activeGroupTab()!.image_url && this.activeGroupTab()!.image_url.length > 0) {
                Image(this.activeGroupTab()!.image_url)
                  .width(210)
                  .height(210)
                  .borderRadius(12)
                  .objectFit(ImageFit.Contain)
                  .backgroundColor(C_SUBTLE_BG)
                  .border({ width: 1, color: C_BORDER })
              }

              if (this.activeGroupTab()!.title.length > 0) {
                Text(this.activeGroupTab()!.title)
                  .fontSize(14.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(C_TEXT_PRI)
              }

              if (this.activeGroupTab()!.description.length > 0) {
                Text(this.activeGroupTab()!.description)
                  .fontSize(12.5)
                  .fontColor(C_TEXT_SEC)
                  .textAlign(TextAlign.Center)
                  .lineHeight(18)
              }

              Row({ space: 8 }) {
                if (this.activeGroupTab()!.copy_value && this.activeGroupTab()!.copy_value.length > 0) {
                  Button(this.activeGroupTab()!.copy_label && this.activeGroupTab()!.copy_label.length > 0
                    ? this.activeGroupTab()!.copy_label
                    : '复制群号')
                    .height(34)
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                    .backgroundColor(C_ACCENT)
                    .borderRadius(8)
                    .padding({ left: 16, right: 16 })
                    .onClick(() => {
                      const val = this.activeGroupTab()!.copy_value;
                      SessionStore.getInstance().copyTextToLocalClipboard(val, `已复制：${val}`);
                    })
                }

                if (this.activeGroupTab()!.action_url && this.activeGroupTab()!.action_url.length > 0) {
                  Button(this.activeGroupTab()!.action_label && this.activeGroupTab()!.action_label.length > 0
                    ? this.activeGroupTab()!.action_label
                    : '复制邀请链接')
                    .height(34)
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(C_TEXT_PRI)
                    .backgroundColor(C_SUBTLE_BG)
                    .border({ width: 1, color: C_INPUT_BORDER })
                    .borderRadius(8)
                    .padding({ left: 14, right: 14 })
                    .onClick(() => {
                      const url = this.activeGroupTab()!.action_url;
                      SessionStore.getInstance().copyTextToLocalClipboard(url, '已复制链接，可在浏览器打开');
                    })
                }
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .padding({ top: 4, bottom: 4 })
          }
        }
      }
      .width(430)
      .padding(20)
      .backgroundColor(C_CARD)
      .borderRadius(16)
      .border({ width: 0.8, color: C_BORDER })
      .shadow({ radius: 32, color: 'rgba(15, 23, 42, 0.22)', offsetY: 10 })
    }
    .width('100%')
    .height('100%')
    .zIndex(100)
  }

  @Builder
  private AnnouncementsModalOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('rgba(15, 23, 42, 0.30)')
        .onClick(() => {
          this.showingAnnouncementsModal = false;
        })

      // 1:1 macOS AnnouncementsSheet (680x470 master-detail split view)
      Column() {
        // Header
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.bell_fill'))
            .fontSize(18)
            .fontColor([C_ORANGE])

          Column({ space: 2 }) {
            Text('官方公告')
              .fontSize(15.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(C_TEXT_PRI)
            Text('查看最新功能动态、版本说明与重要通知')
              .fontSize(11.5)
              .fontColor(C_TEXT_SEC)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          if (this.unreadAnnouncementCount > 0) {
            Button('全部已读')
              .height(28)
              .fontSize(11.5)
              .fontColor(C_TEXT_PRI)
              .backgroundColor(C_SUBTLE_BG)
              .border({ width: 0.8, color: C_INPUT_BORDER })
              .borderRadius(7)
              .padding({ left: 10, right: 10 })
              .onClick(() => {
                SessionStore.getInstance().markAllAnnouncementsRead();
              })
          }

          Button({ type: ButtonType.Normal }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(13)
              .fontColor([C_TEXT_SEC])
          }
          .width(28)
          .height(28)
          .backgroundColor(C_SUBTLE_BG)
          .border({ width: 0.8, color: C_INPUT_BORDER })
          .borderRadius(7)
          .onClick(() => {
            SessionStore.getInstance().refreshCommunityFeed(true);
          })

          Button('关闭')
            .height(28)
            .fontSize(11.5)
            .fontColor(C_TEXT_PRI)
            .backgroundColor(C_SUBTLE_BG)
            .border({ width: 0.8, color: C_INPUT_BORDER })
            .borderRadius(7)
            .padding({ left: 12, right: 12 })
            .onClick(() => {
              this.showingAnnouncementsModal = false;
            })
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 14, bottom: 14 })

        Divider().color(C_BORDER)

        if (this.communityLoading && this.activeAnnouncements().length === 0) {
          Column({ space: 10 }) {
            LoadingProgress().width(28).height(28).color(C_ACCENT)
            Text('正在获取最新公告...').fontSize(12.5).fontColor(C_TEXT_SEC)
          }
          .justifyContent(FlexAlign.Center)
          .layoutWeight(1)
          .width('100%')
        } else if (this.activeAnnouncements().length === 0) {
          Column({ space: 8 }) {
            Text(this.communityError.length > 0 ? `获取失败：${this.communityError}` : '暂无公告')
              .fontSize(13)
              .fontColor(C_TEXT_SEC)
          }
          .justifyContent(FlexAlign.Center)
          .layoutWeight(1)
          .width('100%')
        } else {
          // Master-Detail Split View (Left: 215vp history list, Right: detail pane)
          Row() {
            // Left: History List
            Column() {
              Row() {
                Text('历史公告')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(C_TEXT_SEC)
                Blank()
                Text(`${this.activeAnnouncements().length}`)
                  .fontSize(10.5)
                  .fontFamily('monospace')
                  .fontColor(C_TEXT_MUTED)
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })

              Divider().color(C_BORDER)

              Scroll() {
                Column({ space: 4 }) {
                  ForEach(this.activeAnnouncements(), (item: AnnouncementItemModel, idx: number) => {
                    Column({ space: 4 }) {
                      Row({ space: 5 }) {
                        if (this.readAnnouncementIds.indexOf(item.id) < 0) {
                          Column()
                            .width(6)
                            .height(6)
                            .borderRadius(3)
                            .backgroundColor(C_RED)
                        }
                        if (idx === 0) {
                          Text('最新')
                            .fontSize(9.5)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(toneFg('amber'))
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .backgroundColor(toneBg('amber'))
                            .borderRadius(6)
                        } else if (item.pinned) {
                          Text('置顶')
                            .fontSize(9.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(toneFg('amber'))
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .backgroundColor(toneBg('amber'))
                            .borderRadius(6)
                        }
                        Blank()
                        Text(this.formatShortAnnouncementDate(item.published_at))
                          .fontSize(10)
                          .fontFamily('monospace')
                          .fontColor(C_TEXT_MUTED)
                      }
                      .width('100%')

                      Text(item.title)
                        .fontSize(12.5)
                        .fontWeight(
                          (this.selectedAnnouncement() !== null && this.selectedAnnouncement()!.id === item.id) ||
                          this.readAnnouncementIds.indexOf(item.id) < 0
                            ? FontWeight.Medium
                            : FontWeight.Normal
                        )
                        .fontColor(
                          (this.selectedAnnouncement() !== null && this.selectedAnnouncement()!.id === item.id)
                            ? C_ACCENT
                            : C_TEXT_PRI
                        )
                        .maxLines(2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                    }
                    .width('100%')
                    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                    .backgroundColor(
                      (this.selectedAnnouncement() !== null && this.selectedAnnouncement()!.id === item.id)
                        ? 'rgba(0, 122, 255, 0.13)'
                        : Color.Transparent
                    )
                    .borderRadius(8)
                    .onClick(() => {
                      this.selectedAnnouncementId = item.id;
                      SessionStore.getInstance().markAnnouncementRead(item.id);
                    })
                  }, (a: AnnouncementItemModel, i: number) => `hist_${i}_${a.id}_${this.readAnnouncementIds.indexOf(a.id) < 0}_${this.selectedAnnouncementId === a.id}`)
                }
                .width('100%')
                .padding(8)
              }
              .align(Alignment.TopStart)
              .layoutWeight(1)
              .width('100%')
            }
            .width(215)
            .height('100%')
            .backgroundColor(C_SUBTLE_BG)
            .border({ width: { right: 0.8 }, color: C_BORDER })

            // Right: Selected Announcement Detail
            if (this.selectedAnnouncement() !== null) {
              Scroll() {
                Column({ space: 14 }) {
                  Column({ space: 6 }) {
                    Row({ space: 6 }) {
                      if (this.activeAnnouncements().length > 0 &&
                          this.activeAnnouncements()[0].id === this.selectedAnnouncement()!.id) {
                        Text('最新')
                          .fontSize(10)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(toneFg('amber'))
                          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                          .backgroundColor(toneBg('amber'))
                          .borderRadius(8)
                      }
                      if (this.selectedAnnouncement()!.published_at.length > 0) {
                        Text(this.formatShortAnnouncementDate(this.selectedAnnouncement()!.published_at))
                          .fontSize(11.5)
                          .fontFamily('monospace')
                          .fontColor(C_TEXT_SEC)
                      }
                    }

                    Text(this.selectedAnnouncement()!.title)
                      .fontSize(17)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(C_TEXT_PRI)
                      .width('100%')

                    if (this.selectedAnnouncement()!.summary.length > 0) {
                      Text(this.selectedAnnouncement()!.summary)
                        .fontSize(12.5)
                        .fontColor(C_TEXT_SEC)
                        .width('100%')
                    }
                  }
                  .alignItems(HorizontalAlign.Start)
                  .width('100%')

                  if (this.selectedAnnouncement()!.image_url && this.selectedAnnouncement()!.image_url.length > 0) {
                    Image(this.selectedAnnouncement()!.image_url)
                      .width('100%')
                      .constraintSize({ maxWidth: 420, maxHeight: 220 })
                      .borderRadius(10)
                      .objectFit(ImageFit.Contain)
                  }

                  if (this.selectedAnnouncement()!.body.length > 0) {
                    Text(this.selectedAnnouncement()!.body)
                      .fontSize(13)
                      .fontColor(C_TEXT_PRI)
                      .lineHeight(21)
                      .width('100%')
                  }

                  if (this.selectedAnnouncement()!.link_url && this.selectedAnnouncement()!.link_url.length > 0) {
                    Row() {
                      Button(
                        this.selectedAnnouncement()!.link_label && this.selectedAnnouncement()!.link_label.length > 0
                          ? this.selectedAnnouncement()!.link_label
                          : '复制详情链接'
                      )
                        .height(34)
                        .fontSize(12.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor('#FFFFFF')
                        .backgroundColor(C_ACCENT)
                        .borderRadius(8)
                        .padding({ left: 16, right: 16 })
                        .onClick(() => {
                          const url = this.selectedAnnouncement()!.link_url;
                          SessionStore.getInstance().copyTextToLocalClipboard(url, '已复制链接，可在浏览器打开');
                        })
                    }
                    .width('100%')
                    .padding({ top: 4 })
                  }
                }
                .padding(20)
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }
              .align(Alignment.TopStart)
              .layoutWeight(1)
              .height('100%')
            }
          }
          .layoutWeight(1)
          .width('100%')
        }
      }
      .width(680)
      .height(470)
      .backgroundColor(C_CARD)
      .borderRadius(16)
      .border({ width: 0.8, color: C_BORDER })
      .clip(true)
      .shadow({ radius: 32, color: 'rgba(15, 23, 42, 0.22)', offsetY: 10 })
    }
    .width('100%')
    .height('100%')
    .zIndex(100)
  }

  build() {
    Stack() {
      if (this.isPcMode) {
        this.DesktopPcWorkbench()
      } else if (this.connected && !this.mobileSessionMinimized) {
        this.MobileSnugFullscreenWorkspace()
      } else {
        this.MobileHomeView()
      }

      if (this.showingGroupChatModal) {
        this.GroupChatModalOverlay()
      }

      if (this.showingAnnouncementsModal) {
        this.AnnouncementsModalOverlay()
      }
    }
    .width('100%')
    .height('100%')
  }
}
