import { common, Want } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { display, promptAction, window } from '@kit.ArkUI';
import { deviceInfo, pasteboard } from '@kit.BasicServicesKit';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { http } from '@kit.NetworkKit';
import { normalizeTargetForConnect } from '../common/DeviceCodeFormatter';
import { formatLinkModeLabel, resolveEffectiveLang, translateCoreStatus } from '../common/I18n';
import * as OpenUUNative from './NativeBridge';

import {
  ActiveRemoteWindow,
  AnnouncementItemModel,
  AnnouncementsConfigModel,
  AppPreferences,
  CommunityFeedModel,
  DeviceProbeQuery,
  DiscoveredPeer,
  DownloadMirrorItem,
  FileTransferStatus,
  FULL_DESKTOP_BUNDLE_ID,
  FULL_DESKTOP_WINDOW_ID,
  GroupChatConfigModel,
  GroupChatTabModel,
  HostScreenPowerInfo,
  IdentitySnapshot,
  LinkDiagSummary,
  QUALITY_LOCKED,
  RemoteAppSummary,
  RemoteAppWindowBrief,
  SavedDevice,
  TrustedPeerModel,
  UpdateCheckModel,
  WanConfigModel,
  WindowTopologyItem
} from '../model/Models';

interface ConnectResultWire {
  rc?: number;
}

interface VideoMetaWire {
  window_id?: number;
  codec?: number;
  logical_w?: number;
  logical_h?: number;
  decoded_frames?: number;
}

interface ControlWirePayload {
  type?: string;
  apps?: Array<RemoteAppSummary>;
  windows?: Array<WindowTopologyItem>;
  link_mode?: string;
  link_transport?: string;
  rtt_ms?: number;
  remote_addr?: string;
  peer_os?: string;
  physical_lan?: boolean;
  content_hash?: string;
  clip_kind?: number;
  text?: string;
  window_id?: number;
  blob_id?: string;
  filename?: string;
  local_path?: string;
  received_bytes?: number;
  total_bytes?: number;
  transfer_state?: number;
  title?: string;
  subtitle?: string;
  body?: string;
  supported?: boolean;
  allowed_by_host?: boolean;
  screen_off_active?: boolean;
  status_hint?: string;
}

interface ProbeWireItem {
  id?: string;
  online?: boolean;
  via?: string;
  remote_name?: string;
}

interface DiagResultWire {
  ok?: boolean;
  error?: string;
  host_name?: string;
  host_os?: string;
  link_mode?: string;
  transport_protocol?: string;
  remote_addr?: string;
  rtt_min_ms?: number;
  rtt_avg_ms?: number;
  rtt_max_ms?: number;
  jitter_ms?: number;
  loss_percent?: number;
  handshake_ms?: number;
  downlink_mbps?: number;
  local_nat_type?: string;
  remote_nat_type?: string;
  local_has_ipv6?: boolean;
  remote_has_ipv6?: boolean;
  local_tun_detected?: boolean;
  local_tun_interface?: string;
}

function fnv1aHex(input: string): string {
  let h: number = 0x811c9dc5;
  for (let i = 0; i < input.length; i++) {
    h ^= input.charCodeAt(i);
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h.toString(16).padStart(8, '0');
}

function readTextFileSafe(path: string): string {
  try {
    if (!fileIo.accessSync(path)) {
      return '';
    }
    return fileIo.readTextSync(path);
  } catch (_) {
    return '';
  }
}

function writeTextFileSafe(path: string, content: string): void {
  try {
    const f = fileIo.openSync(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY);
    const enc = new util.TextEncoder();
    const bytes = enc.encodeInto(content);
    fileIo.writeSync(f.fd, bytes.buffer);
    fileIo.closeSync(f);
  } catch (_) {
    // Ignore sandbox IO failures cleanly
  }
}

export class SessionStore {
  private static instance: SessionStore | null = null;

  static getInstance(): SessionStore {
    if (SessionStore.instance === null) {
      SessionStore.instance = new SessionStore();
    }
    return SessionStore.instance;
  }

  private uiContext: common.UIAbilityContext | null = null;
  private initialized: boolean = false;
  private userInitiatedDisconnect: boolean = false;
  private reconnectAttempts: number = 0;
  private reconnectTimerId: number = -1;
  private rev: number = 1;
  private discoveryTimerId: number = -1;
  private resizeTimers: Map<number, number> = new Map<number, number>();
  private independentWindows: Map<number, window.Window> = new Map<number, window.Window>();
  private independentContexts: Map<number, common.UIAbilityContext> = new Map<number, common.UIAbilityContext>();
  private iconRefreshCallbacks: Map<number, (unread: number) => void> = new Map<number, (unread: number) => void>();
  private windowUnreadCounts: Map<number, number> = new Map<number, number>();
  private maximizedWindowIds: Set<number> = new Set<number>();
  private locallyClosedWindowIds: Set<number> = new Set<number>();
  private lastClipboardHash: string = '';

  // Remote -> Local drag-out received file state (e.g. dragging file out of remote WeChat)
  pendingDragOutPath: string = '';
  pendingDragOutName: string = '';
  pendingDragOutSeq: number = 0;

  // Device & form-factor state
  deviceType: string = 'phone';
  windowWidthVp: number = 390;
  windowHeightVp: number = 844;
  densityPixels: number = 3.0;

  // Core runtime & preferences
  coreVersion: string = '1.12.1';
  prefs: AppPreferences = new AppPreferences();
  identity: IdentitySnapshot = new IdentitySnapshot();
  discoveredPeers: Array<DiscoveredPeer> = [];
  savedDevices: Array<SavedDevice> = [];

  // Active remote session state
  connecting: boolean = false;
  connected: boolean = false;
  activeTarget: string = '';
  activePin: string = '';
  statusText: string = '就绪';
  linkMode: string = '';
  linkTransport: string = '';
  rttMs: number = 0;
  remoteAddr: string = '';
  peerOs: string = '';
  physicalLan: boolean = false;
  hevcUnsupported: boolean = false;
  hostScreenPower: HostScreenPowerInfo = new HostScreenPowerInfo();

  // Remote applications & active streaming windows
  remoteApps: Array<RemoteAppSummary> = [];
  topologyWindows: Array<WindowTopologyItem> = [];
  activeWindows: Array<ActiveRemoteWindow> = [];
  selectedWindowId: number = FULL_DESKTOP_WINDOW_ID;

  // Snug canvas measurements (for phone/tablet touch workbench)
  snugCanvasWidthVp: number = 390;
  snugCanvasHeightVp: number = 700;

  // File transfers, diagnostics, update check, community feed & logs
  transfers: Array<FileTransferStatus> = [];
  diag: LinkDiagSummary = new LinkDiagSummary();
  updateInfo: UpdateCheckModel = new UpdateCheckModel();
  communityFeed: CommunityFeedModel | null = null;
  communityLoading: boolean = false;
  communityError: string = '';
  readAnnouncementIds: Array<string> = [];
  logs: Array<string> = [];

  init(ctx: common.UIAbilityContext): void {
    if (this.uiContext === null) {
      this.uiContext = ctx;
    }
    if (this.initialized) {
      return;
    }
    this.initialized = true;

    try {
      this.deviceType = deviceInfo.deviceType.toLowerCase();
    } catch (_) {
      this.deviceType = 'phone';
    }

    try {
      const disp = display.getDefaultDisplaySync();
      if (disp.densityPixels > 0) {
        this.densityPixels = disp.densityPixels;
      }
    } catch (_) {
      this.densityPixels = 2.0;
    }

    this.ensureBundledCaCert(ctx);
    this.loadPreferences();
    this.loadSavedDevices();
    this.loadCommunityCache();

    const devLabel = this.isPcFormFactor() ? 'OpenUU-HarmonyPC' : 'OpenUU-HarmonyMobile';
    OpenUUNative.setTailscaleMode(this.prefs.tailscaleMode);
    OpenUUNative.initRuntime(ctx.filesDir, ctx.cacheDir, devLabel);
    OpenUUNative.setEventCallback((kind: string, payload: string) => {
      this.onNativeEvent(kind, payload);
    });

    const rawVersion = OpenUUNative.getCoreVersion();
    const cleanVersion = rawVersion.split('-')[0].trim();
    if (cleanVersion.length > 0) {
      this.coreVersion = cleanVersion;
    }
    this.refreshIdentity();
    OpenUUNative.startDiscovery();
    this.pollDiscoveredPeers();

    this.discoveryTimerId = setInterval(() => {
      this.pollDiscoveredPeers();
    }, 2500);

    // Auto-probe saved devices shortly after startup so hostnames & online status populate immediately
    setTimeout(() => {
      this.syncSavedDeviceNamesFromKnownSources();
      this.probeSavedDevices();
      this.refreshCommunityFeed(false);
    }, 1200);

    // Refresh community group chat & announcements every 30 minutes (matches macOS CommunityFeedManager)
    setInterval(() => {
      this.refreshCommunityFeed(false);
    }, 30 * 60 * 1000);

    this.appendLog(`Initialized OpenUU Core v${this.coreVersion} (deviceType=${this.deviceType})`);
    this.bumpRevision();
  }

  private ensureBundledCaCert(ctx: common.UIAbilityContext): void {
    const dest = `${ctx.filesDir}/cacert.pem`;
    try {
      if (fileIo.accessSync(dest)) {
        return;
      }
      const rawBytes = ctx.resourceManager.getRawFileContentSync('cacert.pem');
      const f = fileIo.openSync(dest, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY);
      fileIo.writeSync(f.fd, rawBytes.buffer);
      fileIo.closeSync(f);
    } catch (e) {
      this.appendLog(`CA bundle stage warning: ${JSON.stringify(e)}`);
    }
  }

  isPcFormFactor(): boolean {
    if (this.deviceType === 'phone' || this.windowWidthVp < 600) {
      return false;
    }
    if (this.prefs.layoutMode === 'desktop') {
      return true;
    }
    if (this.prefs.layoutMode === 'mobile') {
      return false;
    }
    if (this.deviceType === '2in1' || this.deviceType === 'pc') {
      return true;
    }
    return this.windowWidthVp >= 840;
  }

  isTabletWidth(): boolean {
    return this.deviceType !== 'phone' && this.windowWidthVp >= 600;
  }

  isTouchDevice(): boolean {
    return this.deviceType === 'phone' || this.deviceType === 'tablet';
  }

  peerIsMacOs(): boolean {
    const lower = this.peerOs.toLowerCase();
    return lower.indexOf('mac') >= 0 || lower.indexOf('darwin') >= 0;
  }

  activeRouteModeLabel(): string {
    if (this.linkTransport === 'tailscale_system') {
      return 'Tailscale';
    }
    return formatLinkModeLabel(this.linkMode.length > 0 ? this.linkMode : 'quic', this.linkTransport);
  }

  setTailscaleMode(mode: number): void {
    const clamped = (mode >= 0 && mode <= 2) ? Math.round(mode) : 0;
    const rc = OpenUUNative.setTailscaleMode(clamped);
    if (rc === 0) {
      this.prefs.tailscaleMode = clamped;
      this.savePreferences();
      this.appendLog(`Updated system Tailscale mode -> ${clamped}`);
    }
  }

  updateHostWindowMetrics(widthPx: number, heightPx: number): void {
    if (widthPx <= 0 || heightPx <= 0) {
      return;
    }
    const dpr = this.densityPixels > 0 ? this.densityPixels : 2.0;
    const wVp = Math.max(280, Math.round(widthPx / dpr));
    const hVp = Math.max(320, Math.round(heightPx / dpr));
    if (Math.abs(wVp - this.windowWidthVp) >= 2 || Math.abs(hVp - this.windowHeightVp) >= 2) {
      this.windowWidthVp = wVp;
      this.windowHeightVp = hVp;
      this.bumpRevision();
    }
  }

  private prefsPath(): string {
    return this.uiContext ? `${this.uiContext.filesDir}/ohos_prefs.json` : '';
  }

  private savedDevicesPath(): string {
    return this.uiContext ? `${this.uiContext.filesDir}/saved_devices.json` : '';
  }

  private communityCachePath(): string {
    return this.uiContext ? `${this.uiContext.filesDir}/community_feed.json` : '';
  }

  private communityReadIdsPath(): string {
    return this.uiContext ? `${this.uiContext.filesDir}/community_read_ids.json` : '';
  }

  private filterStableAnnouncements(items: Array<AnnouncementItemModel>): Array<AnnouncementItemModel> {
    const filtered: Array<AnnouncementItemModel> = [];
    for (let i = 0; i < items.length; i++) {
      const item = items[i];
      const hay = `${item.id ?? ''} ${item.title ?? ''} ${item.tag ?? ''} ${item.summary ?? ''} ${item.link_url ?? ''}`.toLowerCase();
      if (hay.indexOf('beta') >= 0 || hay.indexOf('-exp.') >= 0) {
        continue;
      }
      filtered.push(item);
    }
    return filtered;
  }

  private loadCommunityCache(): void {
    const rawRead = readTextFileSafe(this.communityReadIdsPath());
    if (rawRead.length > 0) {
      try {
        const ids = JSON.parse(rawRead) as Array<string>;
        if (Array.isArray(ids)) {
          this.readAnnouncementIds = ids;
        }
      } catch (_) {
        this.readAnnouncementIds = [];
      }
    }
    const rawFeed = readTextFileSafe(this.communityCachePath());
    if (rawFeed.length > 0) {
      try {
        const cached = JSON.parse(rawFeed) as CommunityFeedModel;
        if (cached.announcements && Array.isArray(cached.announcements.items)) {
          cached.announcements.items = this.filterStableAnnouncements(cached.announcements.items);
        }
        this.communityFeed = cached;
      } catch (_) {
        this.communityFeed = null;
      }
    }
  }

  private persistReadAnnouncementIds(): void {
    const p = this.communityReadIdsPath();
    if (p.length > 0) {
      writeTextFileSafe(p, JSON.stringify(this.readAnnouncementIds.slice(0, 200)));
    }
  }

  getUnreadAnnouncementCount(): number {
    if (this.communityFeed === null || !this.communityFeed.announcements || !this.communityFeed.announcements.enabled) {
      return 0;
    }
    const items = this.communityFeed.announcements.items ?? [];
    let count = 0;
    for (let i = 0; i < items.length; i++) {
      if (this.readAnnouncementIds.indexOf(items[i].id) < 0) {
        count += 1;
      }
    }
    return count;
  }

  markAnnouncementRead(id: string): void {
    if (id.length === 0 || this.readAnnouncementIds.indexOf(id) >= 0) {
      return;
    }
    this.readAnnouncementIds.unshift(id);
    this.persistReadAnnouncementIds();
    this.bumpRevision();
  }

  markAllAnnouncementsRead(): void {
    if (this.communityFeed === null || !this.communityFeed.announcements) {
      return;
    }
    const items = this.communityFeed.announcements.items ?? [];
    let changed = false;
    for (let i = 0; i < items.length; i++) {
      const id = items[i].id;
      if (id.length > 0 && this.readAnnouncementIds.indexOf(id) < 0) {
        this.readAnnouncementIds.unshift(id);
        changed = true;
      }
    }
    if (changed) {
      this.persistReadAnnouncementIds();
      this.bumpRevision();
    }
  }

  refreshCommunityFeed(force: boolean): void {
    if (this.communityLoading) {
      return;
    }
    const coordRaw = this.identity.wan_config.coord_url.trim();
    const base = (coordRaw.length > 0 ? coordRaw : 'https://openuu.1kb.ren').replace(/\/+$/, '');
    const lang = resolveEffectiveLang(this.prefs.language);
    const url = `${base}/v1/community?lang=${encodeURIComponent(lang)}${force ? '&refresh=1' : ''}`;

    this.communityLoading = true;
    this.communityError = '';
    this.bumpRevision();

    const req = http.createHttp();
    req.request(url, {
      method: http.RequestMethod.GET,
      header: { 'Accept': 'application/json' },
      connectTimeout: 10000,
      readTimeout: 12000,
      expectDataType: http.HttpDataType.STRING
    }).then((resp: http.HttpResponse) => {
      this.communityLoading = false;
      if (resp.responseCode >= 200 && resp.responseCode < 300 && typeof resp.result === 'string') {
        try {
          const parsed = JSON.parse(resp.result) as CommunityFeedModel;
          if (!parsed.group_chat) {
            parsed.group_chat = new GroupChatConfigModel();
          }
          if (!Array.isArray(parsed.group_chat.tabs)) {
            parsed.group_chat.tabs = [] as Array<GroupChatTabModel>;
          }
          if (!parsed.announcements) {
            parsed.announcements = new AnnouncementsConfigModel();
          }
          if (!Array.isArray(parsed.announcements.items)) {
            parsed.announcements.items = [] as Array<AnnouncementItemModel>;
          } else {
            parsed.announcements.items = this.filterStableAnnouncements(parsed.announcements.items);
          }
          this.communityFeed = parsed;
          const cp = this.communityCachePath();
          if (cp.length > 0) {
            writeTextFileSafe(cp, JSON.stringify(parsed));
          }
          this.appendLog(`Community feed refreshed (tabs=${parsed.group_chat.tabs.length}, announcements=${parsed.announcements.items.length})`);
        } catch (_) {
          this.communityError = '社区数据解析失败';
        }
      } else {
        this.communityError = `HTTP ${resp.responseCode}`;
      }
      req.destroy();
      this.bumpRevision();
    }).catch((err: Error) => {
      this.communityLoading = false;
      this.communityError = err.message ?? '网络请求失败';
      req.destroy();
      this.bumpRevision();
    });
  }

  loadPreferences(): void {
    const raw = readTextFileSafe(this.prefsPath());
    if (raw.length === 0) {
      return;
    }
    try {
      const parsed = JSON.parse(raw) as AppPreferences;
      if (parsed.language) this.prefs.language = parsed.language;
      if (parsed.layoutMode) this.prefs.layoutMode = parsed.layoutMode;
      if (parsed.qualityMode !== undefined) this.prefs.qualityMode = parsed.qualityMode;
      if (parsed.preferHevc !== undefined) this.prefs.preferHevc = parsed.preferHevc;
      if (parsed.audioEnabled !== undefined) this.prefs.audioEnabled = parsed.audioEnabled;
      if (parsed.muteHostSpeaker !== undefined) this.prefs.muteHostSpeaker = parsed.muteHostSpeaker;
      if (parsed.mapCtrlToMacCmd !== undefined) this.prefs.mapCtrlToMacCmd = parsed.mapCtrlToMacCmd;
      if (parsed.clipboardSync !== undefined) this.prefs.clipboardSync = parsed.clipboardSync;
      if (parsed.defaultSpawnIndependentWindow !== undefined) {
        this.prefs.defaultSpawnIndependentWindow = parsed.defaultSpawnIndependentWindow;
      }
      this.prefs.updateChannel = 'stable';
      if (parsed.tailscaleMode !== undefined) {
        const tm = Math.round(parsed.tailscaleMode);
        this.prefs.tailscaleMode = (tm >= 0 && tm <= 2) ? tm : 0;
      }
      if (parsed.snugEnabled !== undefined) this.prefs.snugEnabled = parsed.snugEnabled;
      if (parsed.snugDensityPct !== undefined) this.prefs.snugDensityPct = parsed.snugDensityPct;
      if (parsed.snugHeightPolicy !== undefined) this.prefs.snugHeightPolicy = parsed.snugHeightPolicy;
      if (parsed.snugDeferRestore !== undefined) this.prefs.snugDeferRestore = parsed.snugDeferRestore;
      if (parsed.snugGraceSecs !== undefined) this.prefs.snugGraceSecs = parsed.snugGraceSecs;
      if (parsed.touchMode) this.prefs.touchMode = parsed.touchMode;
      if (Array.isArray(parsed.pinnedBundles)) this.prefs.pinnedBundles = parsed.pinnedBundles;
      if (Array.isArray(parsed.snugExcludedBundles)) this.prefs.snugExcludedBundles = parsed.snugExcludedBundles;
    } catch (_) {
      // Keep defaults on malformed prefs file
    }
  }

  savePreferences(): void {
    const p = this.prefsPath();
    if (p.length > 0) {
      writeTextFileSafe(p, JSON.stringify(this.prefs));
    }
    this.bumpRevision();
  }

  loadSavedDevices(): void {
    const raw = readTextFileSafe(this.savedDevicesPath());
    if (raw.length === 0) {
      return;
    }
    try {
      const arr = JSON.parse(raw) as Array<SavedDevice>;
      if (Array.isArray(arr)) {
        this.savedDevices = arr;
      }
    } catch (_) {
      this.savedDevices = [];
    }
  }

  saveDeviceBook(): void {
    const p = this.savedDevicesPath();
    if (p.length > 0) {
      writeTextFileSafe(p, JSON.stringify(this.savedDevices));
    }
    this.bumpRevision();
  }

  upsertSavedDevice(target: string, pin: string, aliasHint: string): void {
    const cleanTarget = target.trim();
    if (cleanTarget.length === 0) {
      return;
    }
    const now = Date.now();
    for (let i = 0; i < this.savedDevices.length; i++) {
      const item = this.savedDevices[i];
      if (item.target === cleanTarget) {
        if (pin.trim().length > 0) {
          item.pin = pin.trim();
        }
        if (aliasHint.trim().length > 0) {
          item.alias = aliasHint.trim();
        }
        if (this.peerOs.length > 0) {
          item.os = this.peerOs;
        }
        item.last_connected_ms = now;
        this.saveDeviceBook();
        return;
      }
    }
    const dev = new SavedDevice();
    dev.id = `dev_${now}`;
    dev.target = cleanTarget;
    dev.alias = aliasHint.trim().length > 0 ? aliasHint.trim() : cleanTarget;
    dev.pin = pin.trim();
    dev.os = this.peerOs;
    dev.last_connected_ms = now;
    dev.online = true;
    this.savedDevices.unshift(dev);
    this.saveDeviceBook();
  }

  removeSavedDevice(id: string): void {
    const next: Array<SavedDevice> = [];
    for (let i = 0; i < this.savedDevices.length; i++) {
      if (this.savedDevices[i].id !== id) {
        next.push(this.savedDevices[i]);
      }
    }
    this.savedDevices = next;
    this.saveDeviceBook();
  }

  probeSavedDevices(): void {
    if (this.savedDevices.length === 0) {
      return;
    }
    const queries: Array<DeviceProbeQuery> = [];
    for (let i = 0; i < this.savedDevices.length; i++) {
      const d = this.savedDevices[i];
      const q = new DeviceProbeQuery();
      q.id = d.id;
      q.target = d.target;
      q.pin = d.pin;
      q.endpoint_id = d.endpoint_id;
      queries.push(q);
    }
    OpenUUNative.probeDevicesOnline(JSON.stringify(queries));
  }

  private isAliasPlaceholder(alias: string, target: string): boolean {
    const a = alias.trim();
    if (a.length === 0 || a === target.trim()) {
      return true;
    }
    const normA = normalizeTargetForConnect(a);
    const normT = normalizeTargetForConnect(target);
    return normA.length > 0 && normA === normT;
  }

  private syncSavedDeviceNamesFromKnownSources(): void {
    let changed = false;
    for (let i = 0; i < this.savedDevices.length; i++) {
      const dev = this.savedDevices[i];
      if (!this.isAliasPlaceholder(dev.alias, dev.target)) {
        continue;
      }
      const normTarget = normalizeTargetForConnect(dev.target);

      // 1. Match against trusted_peers (populated by openuu-core immediately after connect)
      for (let j = 0; j < this.identity.trusted_peers.length; j++) {
        const tp = this.identity.trusted_peers[j];
        const tpCode = normalizeTargetForConnect(tp.device_code);
        if (tp.device_name.length > 0 &&
            ((tpCode.length > 0 && tpCode === normTarget) ||
             (dev.endpoint_id.length > 0 && tp.endpoint_id === dev.endpoint_id))) {
          dev.alias = tp.device_name;
          if (tp.endpoint_id.length > 0 && dev.endpoint_id.length === 0) {
            dev.endpoint_id = tp.endpoint_id;
          }
          changed = true;
          break;
        }
      }

      // 2. Match against LAN discoveredPeers
      if (this.isAliasPlaceholder(dev.alias, dev.target)) {
        for (let k = 0; k < this.discoveredPeers.length; k++) {
          const peer = this.discoveredPeers[k];
          const peerCode = normalizeTargetForConnect(peer.device_code);
          if (peer.device_name.length > 0 && peerCode.length > 0 && peerCode === normTarget) {
            dev.alias = peer.device_name;
            if (peer.os.length > 0 && dev.os.length === 0) {
              dev.os = peer.os;
            }
            changed = true;
            break;
          }
        }
      }
    }
    if (changed) {
      this.saveDeviceBook();
    }
  }

  refreshIdentity(): void {
    const raw = OpenUUNative.getIdentityJson();
    if (raw.length === 0) {
      return;
    }
    try {
      const snap = JSON.parse(raw) as IdentitySnapshot;
      this.identity = snap;
      if (!this.identity.wan_config) {
        this.identity.wan_config = new WanConfigModel();
      }
      if (!Array.isArray(this.identity.trusted_peers)) {
        this.identity.trusted_peers = [];
      }
      this.syncSavedDeviceNamesFromKnownSources();
    } catch (_) {
      // Ignore parse error
    }
  }

  updateWanConfig(cfg: WanConfigModel): boolean {
    const rc = OpenUUNative.setWanConfigJson(JSON.stringify(cfg));
    this.refreshIdentity();
    this.appendLog(`Updated WAN config (rc=${rc}, coord=${cfg.coord_url})`);
    this.bumpRevision();
    return rc === 0;
  }

  removeTrustedPeer(deviceId: string): void {
    OpenUUNative.removeTrustedPeer(deviceId);
    this.refreshIdentity();
    this.bumpRevision();
  }

  private pollDiscoveredPeers(): void {
    const raw = OpenUUNative.listPeersJson();
    if (raw.length === 0) {
      return;
    }
    try {
      const parsed = JSON.parse(raw) as Array<DiscoveredPeer>;
      if (!Array.isArray(parsed)) {
        return;
      }
      const list: Array<DiscoveredPeer> = [];
      for (let i = 0; i < parsed.length; i++) {
        const src = parsed[i];
        const p = new DiscoveredPeer();
        p.device_id = src.device_id ?? '';
        p.device_name = src.device_name ?? 'OpenUU Host';
        p.os = src.os ?? '';
        p.addresses = Array.isArray(src.addresses) ? src.addresses : [];
        p.port = src.port ?? 39481;
        p.protocol_version = src.protocol_version ?? 1;
        p.device_code = src.device_code ?? '';
        p.endpoint_id = src.endpoint_id ?? '';
        list.push(p);
      }
      if (list.length !== this.discoveredPeers.length || list.length > 0) {
        this.discoveredPeers = list;
        this.syncSavedDeviceNamesFromKnownSources();
        this.bumpRevision();
      }
    } catch (_) {
      // Ignore transient parse issue
    }
  }

  connectToTarget(target: string, pin: string): void {
    const cleanTarget = normalizeTargetForConnect(target);
    if (cleanTarget.length === 0 || this.connecting) {
      return;
    }
    if (this.reconnectTimerId !== -1) {
      clearTimeout(this.reconnectTimerId);
      this.reconnectTimerId = -1;
    }
    this.userInitiatedDisconnect = false;
    this.connecting = true;
    this.linkMode = '';
    this.linkTransport = '';
    this.activeTarget = cleanTarget;
    this.activePin = pin.trim();
    this.statusText = `正在连接 ${cleanTarget}...`;
    this.appendLog(`Smart connect -> ${cleanTarget}`);
    this.bumpRevision();

    OpenUUNative.connectSmart(cleanTarget, 39481, this.activePin);
  }

  private scheduleAutoReconnect(): void {
    if (this.userInitiatedDisconnect || this.activeTarget.length === 0 || this.connecting || this.connected) {
      return;
    }
    if (this.reconnectAttempts >= 5) {
      this.statusText = '连接已断开，请手动重连';
      this.bumpRevision();
      return;
    }
    this.reconnectAttempts += 1;
    const delayMs = this.reconnectAttempts === 1 ? 1500 : (this.reconnectAttempts === 2 ? 3000 : 5000);
    this.statusText = `连接波动，${(delayMs / 1000).toFixed(1)} 秒后自动重连 (${this.reconnectAttempts}/5)...`;
    this.appendLog(`Scheduling auto-reconnect #${this.reconnectAttempts} in ${delayMs}ms -> ${this.activeTarget}`);
    this.bumpRevision();
    if (this.reconnectTimerId !== -1) {
      clearTimeout(this.reconnectTimerId);
    }
    this.reconnectTimerId = setTimeout(() => {
      this.reconnectTimerId = -1;
      if (!this.userInitiatedDisconnect && !this.connected && !this.connecting && this.activeTarget.length > 0) {
        this.connectToTarget(this.activeTarget, this.activePin);
      }
    }, delayMs);
  }

  disconnectSession(): void {
    this.userInitiatedDisconnect = true;
    this.reconnectAttempts = 0;
    if (this.reconnectTimerId !== -1) {
      clearTimeout(this.reconnectTimerId);
      this.reconnectTimerId = -1;
    }
    if (this.connected && !this.isPcFormFactor() && this.prefs.snugEnabled) {
      this.forceRestoreAllRemoteWindows();
    }
    OpenUUNative.disconnect();
    this.connecting = false;
    this.connected = false;
    this.remoteApps = [];
    this.topologyWindows = [];
    this.activeWindows = [];
    this.linkMode = '';
    this.linkTransport = '';
    this.rttMs = 0;
    this.statusText = '已断开连接';
    this.appendLog('Disconnected remote session');
    this.bumpRevision();
  }

  applyStreamAndAudioPreferences(): void {
    if (!this.connected) {
      return;
    }
    const locked = this.prefs.qualityMode === QUALITY_LOCKED;
    OpenUUNative.sendStreamQuality(
      this.prefs.qualityMode,
      locked ? 2560 : 0,
      locked ? 60 : 0,
      locked ? 8500 : 0,
      !locked && this.prefs.preferHevc && !this.hevcUnsupported,
      this.hevcUnsupported
    );
    OpenUUNative.sendAudioControl(this.prefs.audioEnabled, this.prefs.muteHostSpeaker);
    OpenUUNative.setLocalAudioMuted(!this.prefs.audioEnabled);
  }

  requestRemoteApps(): void {
    if (this.connected) {
      OpenUUNative.requestAppList(true);
    }
  }

  openFullDesktop(spawnOsWindowOnPc: boolean): void {
    this.openRemoteWindow(FULL_DESKTOP_BUNDLE_ID, FULL_DESKTOP_WINDOW_ID, '远程桌面', 1440, 900, spawnOsWindowOnPc);
  }

  openRemoteAppPrimary(app: RemoteAppSummary, spawnOsWindowOnPc: boolean): void {
    if (app.windows && app.windows.length > 0) {
      const w0 = app.windows[0];
      const title = w0.title.length > 0 ? `${app.name} — ${w0.title}` : app.name;
      this.openRemoteWindow(app.bundle_id, w0.window_id, title, 1200, 780, spawnOsWindowOnPc);
      return;
    }
    // Installed-only or windowless app: cold-launch / activate on Host and re-fetch app list
    OpenUUNative.sendAppAction(0, app.bundle_id, app.pid, 0);
    setTimeout(() => {
      this.requestRemoteApps();
    }, 900);
    this.openRemoteWindow(app.bundle_id, 0, app.name, 1200, 780, false);
  }

  findIconB64ForWindow(windowId: number, bundleId: string): string {
    for (let i = 0; i < this.topologyWindows.length; i++) {
      const tw = this.topologyWindows[i];
      if (tw.window_id === windowId && tw.icon_png_b64 && tw.icon_png_b64.length > 0) {
        return tw.icon_png_b64;
      }
    }
    if (bundleId.length > 0) {
      for (let i = 0; i < this.remoteApps.length; i++) {
        const app = this.remoteApps[i];
        if (app.bundle_id === bundleId && app.icon_png_b64 && app.icon_png_b64.length > 0) {
          return app.icon_png_b64;
        }
      }
    }
    for (let i = 0; i < this.remoteApps.length; i++) {
      const app = this.remoteApps[i];
      if (app.windows) {
        for (let j = 0; j < app.windows.length; j++) {
          if (app.windows[j].window_id === windowId && app.icon_png_b64 && app.icon_png_b64.length > 0) {
            return app.icon_png_b64;
          }
        }
      }
    }
    return '';
  }

  registerIndependentWindow(
    windowId: number,
    winObj: window.Window,
    ctx: common.UIAbilityContext,
    onRefreshIcon?: (unread: number) => void
  ): void {
    this.independentWindows.set(windowId, winObj);
    this.independentContexts.set(windowId, ctx);
    if (onRefreshIcon !== undefined) {
      this.iconRefreshCallbacks.set(windowId, onRefreshIcon);
    }
  }

  unregisterIndependentWindow(windowId: number): void {
    this.independentWindows.delete(windowId);
    this.independentContexts.delete(windowId);
    this.iconRefreshCallbacks.delete(windowId);
    this.windowUnreadCounts.delete(windowId);
    this.maximizedWindowIds.delete(windowId);
  }

  clearWindowUnreadBadge(windowId: number): void {
    this.windowUnreadCounts.set(windowId, 0);
    const cb = this.iconRefreshCallbacks.get(windowId);
    if (cb !== undefined) {
      cb(0);
    }
  }

  private bumpUnreadBadgeForNotification(title: string, subtitle: string): void {
    const hay = `${title} ${subtitle}`.toLowerCase();
    let matchedWid = 0;
    for (let i = 0; i < this.activeWindows.length; i++) {
      const w = this.activeWindows[i];
      if (!w.isIndependentOsWindow) {
        continue;
      }
      const wTitle = w.title.toLowerCase();
      if (wTitle.length > 0 && (hay.indexOf(wTitle) >= 0 || wTitle.indexOf(title.toLowerCase()) >= 0)) {
        matchedWid = w.windowId;
        break;
      }
    }
    if (matchedWid === 0) {
      // Fallback: if only one independent app window is open, badge it
      let singleWid = 0;
      let count = 0;
      for (let i = 0; i < this.activeWindows.length; i++) {
        if (this.activeWindows[i].isIndependentOsWindow) {
          singleWid = this.activeWindows[i].windowId;
          count += 1;
        }
      }
      if (count === 1) {
        matchedWid = singleWid;
      }
    }
    if (matchedWid !== 0) {
      const nextCount = (this.windowUnreadCounts.get(matchedWid) ?? 0) + 1;
      this.windowUnreadCounts.set(matchedWid, nextCount);
      const cb = this.iconRefreshCallbacks.get(matchedWid);
      if (cb !== undefined) {
        cb(nextCount);
      }
    }
  }

  dismissPendingDragOutFile(): void {
    this.pendingDragOutPath = '';
    this.pendingDragOutName = '';
    this.bumpRevision();
  }

  savePendingDragOutFile(contextOverride?: common.UIAbilityContext): void {
    const srcPath = this.pendingDragOutPath;
    const filename = this.pendingDragOutName.length > 0 ? this.pendingDragOutName : 'remote_file.bin';
    const ctx = contextOverride ?? this.uiContext;
    if (srcPath.length === 0 || ctx === null) {
      return;
    }
    try {
      const docPicker = new picker.DocumentViewPicker(ctx);
      const saveOpts = new picker.DocumentSaveOptions();
      saveOpts.newFileNames = [filename];
      docPicker.save(saveOpts).then((uris: Array<string>) => {
        if (!uris || uris.length === 0) {
          return;
        }
        try {
          const srcFile = fileIo.openSync(srcPath, fileIo.OpenMode.READ_ONLY);
          const dstFile = fileIo.openSync(uris[0], fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY);
          fileIo.copyFileSync(srcFile.fd, dstFile.fd);
          fileIo.closeSync(srcFile);
          fileIo.closeSync(dstFile);
          this.pendingDragOutPath = '';
          this.pendingDragOutName = '';
          this.toast(`已保存 ${filename}`);
          this.bumpRevision();
        } catch (err) {
          this.appendLog(`Save drag-out file failed: ${JSON.stringify(err)}`);
          this.toast('保存文件失败');
        }
      }).catch((err: Error) => {
        this.appendLog(`Save picker canceled/failed: ${err.message}`);
      });
    } catch (e) {
      this.appendLog(`DocumentViewPicker.save error: ${JSON.stringify(e)}`);
    }
  }

  startMovingIndependentWindow(windowId: number): void {
    const winObj = this.independentWindows.get(windowId);
    if (winObj !== undefined) {
      winObj.startMoving().catch(() => {});
    }
  }

  minimizeIndependentWindow(windowId: number): void {
    const winObj = this.independentWindows.get(windowId);
    if (winObj !== undefined) {
      winObj.minimize().catch(() => {});
    }
  }

  toggleMaximizeIndependentWindow(windowId: number): void {
    const winObj = this.independentWindows.get(windowId);
    if (winObj === undefined) {
      return;
    }
    if (this.maximizedWindowIds.has(windowId)) {
      this.maximizedWindowIds.delete(windowId);
      winObj.recover().catch(() => {});
    } else {
      this.maximizedWindowIds.add(windowId);
      winObj.maximize().catch(() => {});
    }
    this.bumpRevision();
  }

  closeIndependentWindow(windowId: number): void {
    this.locallyClosedWindowIds.add(windowId);
    const ctx = this.independentContexts.get(windowId);
    this.closeRemoteStreamWindow(windowId);
    if (ctx !== undefined) {
      ctx.terminateSelf().catch(() => {});
    }
  }

  openRemoteWindow(
    bundleId: string,
    windowId: number,
    title: string,
    initialW: number,
    initialH: number,
    spawnOsWindowOnPc: boolean
  ): void {
    if (!this.connected) {
      return;
    }
    const effectiveWid = bundleId === FULL_DESKTOP_BUNDLE_ID ? FULL_DESKTOP_WINDOW_ID : windowId;
    OpenUUNative.startRemoteSession(bundleId, effectiveWid);

    if (effectiveWid > 0) {
      this.locallyClosedWindowIds.delete(effectiveWid);
      const iconB64 = this.findIconB64ForWindow(effectiveWid, bundleId);
      let existing: ActiveRemoteWindow | null = null;
      for (let i = 0; i < this.activeWindows.length; i++) {
        if (this.activeWindows[i].windowId === effectiveWid) {
          existing = this.activeWindows[i];
          break;
        }
      }
      if (existing === null) {
        existing = new ActiveRemoteWindow();
        existing.windowId = effectiveWid;
        existing.bundleId = bundleId;
        existing.title = title;
        existing.iconPngB64 = iconB64;
        existing.logicalW = initialW;
        existing.logicalH = initialH;
        this.activeWindows.push(existing);
      } else {
        existing.bundleId = bundleId;
        if (title.length > 0) {
          existing.title = title;
        }
        if (iconB64.length > 0) {
          existing.iconPngB64 = iconB64;
        }
      }

      this.selectedWindowId = effectiveWid;

      if (this.isPcFormFactor() && this.uiContext !== null) {
        // On HarmonyOS PC, EVERY remote window & desktop always opens as an independent window
        existing.isIndependentOsWindow = true;
        this.spawnHarmonyPcIndependentWindow(existing);
      } else if (!this.isPcFormFactor()) {
        this.syncSnugViewportForActiveWindow();
      }
    }

    this.bumpRevision();
  }

  private spawnHarmonyPcIndependentWindow(winItem: ActiveRemoteWindow): void {
    if (this.uiContext === null) {
      return;
    }
    const want: Want = {
      bundleName: 'ren.onekb.openuu',
      moduleName: 'entry',
      abilityName: 'RemoteWindowAbility',
      parameters: {
        instanceKey: `win_${winItem.windowId}`,
        windowId: winItem.windowId,
        bundleId: winItem.bundleId,
        appTitle: winItem.title,
        logicalW: winItem.logicalW,
        logicalH: winItem.logicalH
      }
    };
    this.uiContext.startAbility(want).then(() => {
      this.appendLog(`Spawned HarmonyOS PC independent window #${winItem.windowId} (${winItem.title})`);
    }).catch((err: Error) => {
      // Fallback gracefully to inline workbench tab if floating multi-window isn't permitted
      winItem.isIndependentOsWindow = false;
      this.appendLog(`Independent window fallback to inline view: ${err.message}`);
      this.bumpRevision();
    });
  }

  closeRemoteStreamWindow(windowId: number): void {
    OpenUUNative.stopRemoteSession(windowId);
    const remaining: Array<ActiveRemoteWindow> = [];
    for (let i = 0; i < this.activeWindows.length; i++) {
      if (this.activeWindows[i].windowId !== windowId) {
        remaining.push(this.activeWindows[i]);
      }
    }
    this.activeWindows = remaining;
    if (this.selectedWindowId === windowId) {
      this.selectedWindowId = remaining.length > 0 ? remaining[0].windowId : FULL_DESKTOP_WINDOW_ID;
    }
    this.bumpRevision();
  }

  onIndependentWindowResized(windowId: number, widthPx: number, heightPx: number): void {
    if (!this.connected || windowId === 0 || windowId === FULL_DESKTOP_WINDOW_ID) {
      return;
    }
    const dpr = this.densityPixels > 0 ? this.densityPixels : 2.0;
    const logicalW = Math.max(320, Math.round(widthPx / dpr));
    const logicalH = Math.max(240, Math.round(heightPx / dpr));

    const prevTimer = this.resizeTimers.get(windowId);
    if (prevTimer !== undefined) {
      clearTimeout(prevTimer);
    }
    const tid = setTimeout(() => {
      this.resizeTimers.delete(windowId);
      OpenUUNative.sendResizeWindow(windowId, logicalW, logicalH);
    }, 90);
    this.resizeTimers.set(windowId, tid);
  }

  onIndependentWindowClosed(windowId: number): void {
    this.unregisterIndependentWindow(windowId);
    for (let i = 0; i < this.activeWindows.length; i++) {
      if (this.activeWindows[i].windowId === windowId) {
        this.activeWindows[i].isIndependentOsWindow = false;
      }
    }
    this.closeRemoteStreamWindow(windowId);
  }

  selectActiveWindow(windowId: number): void {
    if (this.selectedWindowId === windowId) {
      return;
    }
    this.selectedWindowId = windowId;
    if (!this.isPcFormFactor()) {
      this.syncSnugViewportForActiveWindow();
    }
    this.bumpRevision();
  }

  cycleActiveWindow(delta: number): void {
    if (this.activeWindows.length <= 1) {
      return;
    }
    let idx = 0;
    for (let i = 0; i < this.activeWindows.length; i++) {
      if (this.activeWindows[i].windowId === this.selectedWindowId) {
        idx = i;
        break;
      }
    }
    const nextIdx = (idx + delta + this.activeWindows.length) % this.activeWindows.length;
    this.selectActiveWindow(this.activeWindows[nextIdx].windowId);
  }

  getActiveWindow(windowId: number): ActiveRemoteWindow | null {
    for (let i = 0; i < this.activeWindows.length; i++) {
      if (this.activeWindows[i].windowId === windowId) {
        return this.activeWindows[i];
      }
    }
    return null;
  }

  getChildPopoversForWindow(parentWindowId: number): Array<WindowTopologyItem> {
    const out: Array<WindowTopologyItem> = [];
    for (let i = 0; i < this.topologyWindows.length; i++) {
      const tw = this.topologyWindows[i];
      if (tw.window_id === parentWindowId || tw.window_id <= 0 || tw.width < 12 || tw.height < 12) {
        continue;
      }
      const isCompactStrip = tw.kind === 1 && (tw.width < 220 || tw.height < 220);
      const isDirectChild = tw.parent_window_id === parentWindowId && (tw.kind >= 2 || isCompactStrip);
      const isFloatingGlobal = tw.parent_window_id === 0 && tw.kind >= 2;
      if (isDirectChild || isFloatingGlobal) {
        out.push(tw);
      }
    }
    out.sort((a: WindowTopologyItem, b: WindowTopologyItem) => a.z_order - b.z_order);
    return out;
  }

  private reconcileTopologyWindows(): void {
    const activeTopoIds = new Set<number>();
    for (let i = 0; i < this.topologyWindows.length; i++) {
      activeTopoIds.add(this.topologyWindows[i].window_id);
    }

    // Clear locally-closed suppression once the remote window itself actually closed on Host
    const stillClosed = new Set<number>();
    this.locallyClosedWindowIds.forEach((wid: number) => {
      if (activeTopoIds.has(wid)) {
        stillClosed.add(wid);
      }
    });
    this.locallyClosedWindowIds = stillClosed;

    // 1. Auto-close HarmonyOS independent windows whose remote window disappeared from Host topology
    if (this.topologyWindows.length > 0) {
      const toClose: Array<number> = [];
      for (let i = 0; i < this.activeWindows.length; i++) {
        const aw = this.activeWindows[i];
        if (aw.windowId !== FULL_DESKTOP_WINDOW_ID && aw.isIndependentOsWindow && !activeTopoIds.has(aw.windowId)) {
          toClose.push(aw.windowId);
        }
      }
      for (let i = 0; i < toClose.length; i++) {
        const wid = toClose[i];
        const ctx = this.independentContexts.get(wid);
        this.closeRemoteStreamWindow(wid);
        if (ctx !== undefined) {
          ctx.terminateSelf().catch(() => {});
        }
      }
    }

    // 2. Auto-spawn independent HarmonyOS PC windows for newly opened normal/secondary remote windows
    //    (e.g. clicking an image in WeChat opens Image Viewer as kind=1, 1175x852!)
    if (!this.isPcFormFactor() || this.uiContext === null) {
      return;
    }

    for (let i = 0; i < this.topologyWindows.length; i++) {
      const tw = this.topologyWindows[i];
      if (tw.window_id <= 0 || tw.window_id === FULL_DESKTOP_WINDOW_ID) {
        continue;
      }
      const isNormalWindow = tw.kind === 0 || (tw.kind === 1 && tw.width >= 220 && tw.height >= 220);
      if (!isNormalWindow) {
        continue;
      }

      const existing = this.getActiveWindow(tw.window_id);
      if (existing !== null) {
        if (tw.title && tw.title.length > 0) {
          existing.title = tw.title;
        }
        if (tw.width > 0) existing.logicalW = Math.round(tw.width);
        if (tw.height > 0) existing.logicalH = Math.round(tw.height);
        if (tw.icon_png_b64 && tw.icon_png_b64.length > 0) {
          existing.iconPngB64 = tw.icon_png_b64;
        }
        continue;
      }

      if (this.locallyClosedWindowIds.has(tw.window_id)) {
        continue;
      }

      // Inherit bundleId & icon from parent window if available
      const parentWin = tw.parent_window_id > 0 ? this.getActiveWindow(tw.parent_window_id) : null;
      const bid = parentWin !== null ? parentWin.bundleId : '';
      const iconB64 = (tw.icon_png_b64 && tw.icon_png_b64.length > 0)
        ? tw.icon_png_b64
        : (parentWin !== null ? parentWin.iconPngB64 : this.findIconB64ForWindow(tw.window_id, bid));

      const newWin = new ActiveRemoteWindow();
      newWin.windowId = tw.window_id;
      newWin.bundleId = bid;
      newWin.title = (tw.title && tw.title.length > 0)
        ? tw.title
        : (parentWin !== null ? parentWin.title : `Window #${tw.window_id}`);
      newWin.iconPngB64 = iconB64;
      newWin.logicalW = tw.width > 0 ? Math.round(tw.width) : 960;
      newWin.logicalH = tw.height > 0 ? Math.round(tw.height) : 720;
      newWin.isIndependentOsWindow = true;
      this.activeWindows.push(newWin);
      this.selectedWindowId = tw.window_id;
      this.spawnHarmonyPcIndependentWindow(newWin);
    }
  }

  updateSnugCanvasArea(widthVp: number, heightVp: number): void {
    if (widthVp < 120 || heightVp < 120) {
      return;
    }
    const changed = Math.abs(widthVp - this.snugCanvasWidthVp) > 4 || Math.abs(heightVp - this.snugCanvasHeightVp) > 4;
    this.snugCanvasWidthVp = widthVp;
    this.snugCanvasHeightVp = heightVp;
    if (changed && this.connected && !this.isPcFormFactor()) {
      this.syncSnugViewportForActiveWindow();
    }
  }

  syncSnugViewportForActiveWindow(): void {
    if (!this.connected) {
      return;
    }
    const win = this.getActiveWindow(this.selectedWindowId);
    const wid = win !== null ? win.windowId : this.selectedWindowId;
    if (wid === 0 || wid === FULL_DESKTOP_WINDOW_ID) {
      return;
    }
    const excluded = win !== null && this.prefs.snugExcludedBundles.indexOf(win.bundleId) >= 0;
    const enabled = this.prefs.snugEnabled && !excluded;
    const densityScale = Math.max(0.75, Math.min(1.5, this.prefs.snugDensityPct / 100.0));
    const baseLogicalWidth = Math.round((this.isTabletWidth() ? 960 : 520) * densityScale);
    const zoomDelta = win !== null ? win.fontZoomDelta : 0;

    OpenUUNative.sendMobileViewport({
      enabled: enabled,
      canvasWidthPt: this.snugCanvasWidthVp,
      canvasHeightPt: this.snugCanvasHeightVp,
      devicePixelRatio: this.densityPixels,
      preferredBaseWidth: baseLogicalWidth,
      deviceKind: this.isTabletWidth() ? 'tablet' : 'phone',
      targetWindowId: wid,
      fontZoomDelta: zoomDelta,
      hasDefaultZoomOverride: false,
      defaultZoomSteps: 0,
      heightOverflowPolicy: this.prefs.snugHeightPolicy,
      deferRestoreUntilDisconnect: this.prefs.snugDeferRestore,
      hasDisconnectGraceOverride: true,
      disconnectGraceSecs: this.prefs.snugGraceSecs,
      forceRestoreAll: false
    });
  }

  adjustActiveWindowFontZoom(stepDelta: number): void {
    const win = this.getActiveWindow(this.selectedWindowId);
    if (win === null) {
      return;
    }
    if (stepDelta === 0) {
      win.fontZoomDelta = 0;
    } else {
      win.fontZoomDelta = Math.max(-5, Math.min(8, win.fontZoomDelta + stepDelta));
    }
    this.syncSnugViewportForActiveWindow();
    this.bumpRevision();
  }

  forceRestoreAllRemoteWindows(): void {
    if (!this.connected) {
      return;
    }
    OpenUUNative.sendMobileViewport({
      enabled: false,
      canvasWidthPt: this.snugCanvasWidthVp,
      canvasHeightPt: this.snugCanvasHeightVp,
      devicePixelRatio: this.densityPixels,
      preferredBaseWidth: 720,
      deviceKind: this.isTabletWidth() ? 'tablet' : 'phone',
      targetWindowId: 0,
      fontZoomDelta: 0,
      hasDefaultZoomOverride: false,
      defaultZoomSteps: 0,
      heightOverflowPolicy: 0,
      deferRestoreUntilDisconnect: false,
      hasDisconnectGraceOverride: false,
      disconnectGraceSecs: 0,
      forceRestoreAll: true
    });
    this.toast('Restored all remote windows');
  }

  pushLocalClipboardToRemote(): void {
    if (!this.connected) {
      return;
    }
    try {
      const sysBoard = pasteboard.getSystemPasteboard();
      sysBoard.getData().then((data: pasteboard.PasteData) => {
        const text = data.getPrimaryText();
        if (text && text.length > 0) {
          const hash = fnv1aHex(text);
          this.lastClipboardHash = hash;
          OpenUUNative.sendClipboardText(hash, text);
          this.toast('Clipboard synced to remote');
        }
      }).catch(() => {
        // Ignore clipboard permission prompt cancellation
      });
    } catch (_) {
      // Ignore if unavailable
    }
  }

  copyTextToLocalClipboard(text: string, toastMsg: string): void {
    if (text.length === 0) {
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setData(data);
      if (toastMsg.length > 0) {
        this.toast(toastMsg);
      }
    } catch (_) {
      // Ignore
    }
  }

  pickAndSendFile(windowId: number, dropX: number, dropY: number): void {
    if (!this.connected || this.uiContext === null) {
      return;
    }
    try {
      const docPicker = new picker.DocumentViewPicker(this.uiContext);
      const opts = new picker.DocumentSelectOptions();
      opts.maxSelectNumber = 5;
      docPicker.select(opts).then((uris: Array<string>) => {
        for (let i = 0; i < uris.length; i++) {
          this.stageAndSendUri(uris[i], windowId, dropX, dropY);
        }
      }).catch((err: Error) => {
        this.appendLog(`Document picker canceled/failed: ${err.message}`);
      });
    } catch (e) {
      this.appendLog(`File picker error: ${JSON.stringify(e)}`);
    }
  }

  stageAndSendUri(uriOrPath: string, windowId: number, dropX: number, dropY: number): void {
    if (!this.connected || this.uiContext === null || uriOrPath.length === 0) {
      return;
    }
    try {
      let filename = 'upload.bin';
      const slashIdx = uriOrPath.lastIndexOf('/');
      if (slashIdx >= 0 && slashIdx + 1 < uriOrPath.length) {
        filename = decodeURIComponent(uriOrPath.substring(slashIdx + 1));
      }
      const blobId = `ohos_${Date.now()}_${Math.floor(Math.random() * 10000)}`;
      const stagedPath = `${this.uiContext.cacheDir}/${blobId}_${filename}`;

      // Open URI directly first (works for file://docs/... and file://media/... from DragDrop & Picker),
      // falling back to FileUri.path if needed.
      let srcFile: fileIo.File;
      try {
        srcFile = fileIo.openSync(uriOrPath, fileIo.OpenMode.READ_ONLY);
      } catch (_) {
        let srcPath = uriOrPath;
        if (uriOrPath.indexOf('file://') === 0) {
          const u = new fileUri.FileUri(uriOrPath);
          srcPath = u.path;
        }
        srcFile = fileIo.openSync(srcPath, fileIo.OpenMode.READ_ONLY);
      }
      const dstFile = fileIo.openSync(
        stagedPath,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY
      );
      fileIo.copyFileSync(srcFile.fd, dstFile.fd);
      fileIo.closeSync(srcFile);
      fileIo.closeSync(dstFile);

      const rc = OpenUUNative.sendFileBlob(windowId, dropX, dropY, blobId, filename, stagedPath);
      this.appendLog(`Sending file '${filename}' -> window #${windowId} (rc=${rc})`);
      this.toast(`正在发送 ${filename}...`);
    } catch (e) {
      this.appendLog(`File send failed: ${JSON.stringify(e)}`);
      this.toast('File transfer failed');
    }
  }

  runTargetDiagnosis(target: string, pin: string): void {
    const clean = normalizeTargetForConnect(target);
    if (clean.length === 0) {
      this.toast('请先输入 9 位设备码、IP:端口 或 openuu:// 连接串');
      return;
    }
    this.diag = new LinkDiagSummary();
    this.diag.running = true;
    this.diag.target = clean;
    this.diag.progressStep = '正在探测目标设备（5 层链路竞速）...';
    this.appendLog(`Link diagnosis started -> ${clean}`);
    this.bumpRevision();
    const rc = OpenUUNative.diagnoseTarget(clean, 39481, pin.trim());
    if (rc !== 0) {
      this.diag.running = false;
      this.diag.ok = false;
      this.diag.rawJson = `{"ok":false,"error":"diagnoseTarget rc=${rc}"}`;
      this.diag.headline = `启动链路检测失败 (code ${rc})`;
      this.bumpRevision();
    }
  }

  runActiveSessionDiagnosis(): void {
    if (!this.connected) {
      return;
    }
    this.diag = new LinkDiagSummary();
    this.diag.running = true;
    this.diag.target = this.activeTarget;
    this.diag.progressStep = 'Probing active session path...';
    this.bumpRevision();
    OpenUUNative.diagnoseActiveSession();
  }

  cancelDiagnosis(): void {
    OpenUUNative.cancelDiagnosis();
    this.diag.running = false;
    this.diag.progressStep = 'Canceled';
    this.bumpRevision();
  }

  triggerUpdateCheck(): void {
    this.prefs.updateChannel = 'stable';
    this.updateInfo = new UpdateCheckModel();
    this.updateInfo.channel = 'stable';
    this.bumpRevision();
    OpenUUNative.checkUpdate('stable');
  }

  toggleHostPrivacyScreen(): void {
    if (!this.connected) {
      return;
    }
    const wantOff = !this.hostScreenPower.screenOffActive;
    OpenUUNative.sendHostScreenPowerReq(wantOff);
  }

  private onNativeEvent(kind: string, payload: string): void {
    if (kind === 'status') {
      this.statusText = translateCoreStatus(this.prefs.language, payload);
      this.appendLog(`[Status] ${payload}`);
      const lower = payload.toLowerCase();
      if (lower.indexOf('disconnected from host') >= 0 || lower === 'disconnected') {
        const wasConnected = this.connected;
        this.connected = false;
        this.connecting = false;
        if (wasConnected && !this.userInitiatedDisconnect) {
          this.scheduleAutoReconnect();
        }
      }
      this.bumpRevision();
      return;
    }

    if (kind === 'connect_result') {
      this.connecting = false;
      try {
        const res = JSON.parse(payload) as ConnectResultWire;
        const rc = res.rc ?? -1;
        if (rc === 0) {
          this.connected = true;
          this.reconnectAttempts = 0;
          this.statusText = `已连接 (${this.activeTarget})`;
          this.refreshIdentity();
          this.upsertSavedDevice(this.activeTarget, this.activePin, '');
          this.syncSavedDeviceNamesFromKnownSources();
          this.applyStreamAndAudioPreferences();
          this.requestRemoteApps();
          // Re-subscribe any already-open independent windows after auto-reconnect
          for (let i = 0; i < this.activeWindows.length; i++) {
            const w = this.activeWindows[i];
            if (w.windowId > 0) {
              OpenUUNative.startRemoteSession(w.bundleId, w.windowId);
              OpenUUNative.requestKeyframe(w.windowId);
            }
          }
        } else {
          this.connected = false;
          this.statusText = `连接失败 (错误码 ${rc})`;
          if (!this.userInitiatedDisconnect && this.reconnectAttempts > 0) {
            this.scheduleAutoReconnect();
          } else {
            this.toast(this.statusText);
          }
        }
      } catch (_) {
        this.connected = false;
      }
      this.bumpRevision();
      return;
    }

    if (kind === 'video_meta') {
      try {
        const meta = JSON.parse(payload) as VideoMetaWire;
        const wid = meta.window_id ?? 0;
        let win = this.getActiveWindow(wid);
        if (win === null && wid > 0) {
          win = new ActiveRemoteWindow();
          win.windowId = wid;
          win.bundleId = wid === FULL_DESKTOP_WINDOW_ID ? FULL_DESKTOP_BUNDLE_ID : '';
          win.title = wid === FULL_DESKTOP_WINDOW_ID ? 'Full Desktop' : `Window #${wid}`;
          this.activeWindows.push(win);
        }
        if (win !== null) {
          if ((meta.logical_w ?? 0) > 0) win.logicalW = meta.logical_w ?? win.logicalW;
          if ((meta.logical_h ?? 0) > 0) win.logicalH = meta.logical_h ?? win.logicalH;
          if ((meta.codec ?? 0) > 0) win.codec = meta.codec ?? win.codec;
          win.decodedFrames = meta.decoded_frames ?? win.decodedFrames;
        }
        this.bumpRevision();
      } catch (_) {
        // Ignore
      }
      return;
    }

    if (kind === 'hevc_unsupported') {
      this.hevcUnsupported = true;
      this.appendLog('HEVC hardware decode unavailable on device; locked stream to H.264');
      this.bumpRevision();
      return;
    }

    if (kind === 'control') {
      this.handleControlEvent(payload);
      return;
    }

    if (kind === 'probe_result') {
      try {
        const list = JSON.parse(payload) as Array<ProbeWireItem>;
        if (Array.isArray(list)) {
          for (let i = 0; i < list.length; i++) {
            const p = list[i];
            for (let j = 0; j < this.savedDevices.length; j++) {
              if (this.savedDevices[j].id === (p.id ?? '')) {
                this.savedDevices[j].online = p.online ?? false;
                this.savedDevices[j].via = p.via ?? '';
                if ((p.remote_name ?? '').length > 0 &&
                    this.isAliasPlaceholder(this.savedDevices[j].alias, this.savedDevices[j].target)) {
                  this.savedDevices[j].alias = p.remote_name ?? this.savedDevices[j].alias;
                  this.saveDeviceBook();
                }
              }
            }
          }
          this.bumpRevision();
        }
      } catch (_) {
        // Ignore
      }
      return;
    }

    if (kind === 'diag_progress') {
      this.diag.progressStep = payload;
      this.bumpRevision();
      return;
    }

    if (kind === 'diag_result') {
      this.diag.running = false;
      this.diag.rawJson = payload;
      try {
        const d = JSON.parse(payload) as DiagResultWire;
        this.diag.ok = d.ok ?? false;
        this.diag.bestLayer = d.link_mode ?? d.transport_protocol ?? 'Unknown';
        this.diag.rttMs = d.rtt_avg_ms ?? 0;
        this.diag.jitterMs = d.jitter_ms ?? 0;
        this.diag.lossPct = Math.round((d.loss_percent ?? 0) * 10) / 10;
        this.diag.localNat = d.local_nat_type ?? '';
        this.diag.remoteNat = d.remote_nat_type ?? '';
        this.diag.localIpv6 = d.local_has_ipv6 ?? false;
        this.diag.remoteIpv6 = d.remote_has_ipv6 ?? false;

        // Sync diagnosis result back to savedDevices so Device List stays in sync!
        const normDiag = normalizeTargetForConnect(this.diag.target);
        if (normDiag.length > 0) {
          let devUpdated = false;
          for (let i = 0; i < this.savedDevices.length; i++) {
            const dev = this.savedDevices[i];
            if (normalizeTargetForConnect(dev.target) === normDiag) {
              dev.online = this.diag.ok;
              if (this.diag.ok && this.diag.bestLayer.length > 0) {
                dev.via = this.diag.bestLayer;
              }
              if (this.diag.ok && d.host_name && d.host_name.length > 0 &&
                  this.isAliasPlaceholder(dev.alias, dev.target)) {
                dev.alias = d.host_name;
              }
              if (this.diag.ok && d.host_os && d.host_os.length > 0) {
                dev.os = d.host_os;
              }
              devUpdated = true;
            }
          }
          if (devUpdated) {
            this.saveDeviceBook();
          }
        }

        if (!this.diag.ok) {
          this.diag.headline = (d.error && d.error.length > 0) ? `检测未连通：${d.error}` : '检测失败，目标设备未响应';
          this.diag.advice = '请确认目标设备已开启 OpenUU 被控模式，并检查设备码/密码或网络防火墙。';
        } else {
          const mbps = (d.downlink_mbps ?? 0).toFixed(1);
          const hostLabel = (d.host_name && d.host_name.length > 0) ? `${d.host_name} (${d.host_os ?? ''})` : this.diag.target;
          this.diag.headline = `已连通 ${hostLabel} · 路径：${formatLinkModeLabel(this.diag.bestLayer)} · 带宽 ${mbps} Mbps`;
          const isRelay = this.diag.bestLayer.toLowerCase().indexOf('relay') >= 0;
          if (isRelay) {
            this.diag.advice = '当前走了中继转发，建议开启路由器 IPv6 / UPnP，或在代理软件中将 OpenUU UDP 端口设为 DIRECT 直连。';
          } else {
            this.diag.advice = '当前已建立直连通道，延迟与抖动表现良好，适合 60 FPS 窗口独立远控。';
          }
        }
        this.diag.aiPrompt =
          `请帮我优化 OpenUU 的 UDP/QUIC P2P 直连（当前路径=${this.diag.bestLayer}，本机NAT=${this.diag.localNat}，对端NAT=${this.diag.remoteNat}，本机IPv6=${this.diag.localIpv6}，对端IPv6=${this.diag.remoteIpv6}，RTT=${this.diag.rttMs}ms）。请提供路由器开启 IPv6/UPnP 步骤，以及 Clash/Mihomo/Surge/Sing-box 添加 DIRECT 直连与 Fake-IP 绕过规则的配置。`;
      } catch (_) {
        this.diag.headline = payload;
      }
      this.appendLog(`Link diagnosis finished: ${this.diag.headline}`);
      this.bumpRevision();
      return;
    }

    if (kind === 'update_result') {
      try {
        const u = JSON.parse(payload) as UpdateCheckModel;
        u.checked = true;
        if (!Array.isArray(u.download_urls)) {
          u.download_urls = [] as Array<DownloadMirrorItem>;
        }
        this.updateInfo = u;
        this.bumpRevision();
      } catch (_) {
        // Ignore
      }
      return;
    }
  }

  private handleControlEvent(jsonStr: string): void {
    try {
      const evt = JSON.parse(jsonStr) as ControlWirePayload;
      const t = evt.type ?? '';

      if (t === 'list_apps_resp') {
        this.remoteApps = Array.isArray(evt.apps) ? evt.apps : [];
        // Auto-open full desktop on first mobile connect if no window is active yet
        if (!this.isPcFormFactor() && this.activeWindows.length === 0) {
          let openedFirst = false;
          for (let i = 0; i < this.remoteApps.length; i++) {
            const a = this.remoteApps[i];
            if (!a.is_installed_only && a.windows && a.windows.length > 0) {
              const w0: RemoteAppWindowBrief = a.windows[0];
              this.openRemoteWindow(a.bundle_id, w0.window_id, a.name, 1200, 780, false);
              openedFirst = true;
              break;
            }
          }
          if (!openedFirst) {
            this.openFullDesktop(false);
          }
        }
        this.bumpRevision();
        return;
      }

      if (t === 'window_topology') {
        this.topologyWindows = Array.isArray(evt.windows) ? evt.windows : [];
        this.reconcileTopologyWindows();
        this.bumpRevision();
        return;
      }

      if (t === 'link_quality') {
        this.linkMode = evt.link_mode ?? this.linkMode;
        this.linkTransport = evt.link_transport ?? '';
        this.rttMs = evt.rtt_ms ?? this.rttMs;
        this.remoteAddr = evt.remote_addr ?? this.remoteAddr;
        this.peerOs = evt.peer_os ?? this.peerOs;
        this.physicalLan = evt.physical_lan ?? this.physicalLan;
        this.bumpRevision();
        return;
      }

      if (t === 'clipboard_sync') {
        if (!this.prefs.clipboardSync) {
          return;
        }
        const hash = evt.content_hash ?? '';
        const text = evt.text ?? '';
        if (text.length > 0 && hash !== this.lastClipboardHash) {
          this.lastClipboardHash = hash;
          this.copyTextToLocalClipboard(text, '');
        }
        return;
      }

      if (t === 'file_transfer_progress') {
        const bid = evt.blob_id ?? '';
        if (bid.length === 0) return;
        let found: FileTransferStatus | null = null;
        for (let i = 0; i < this.transfers.length; i++) {
          if (this.transfers[i].blobId === bid) {
            found = this.transfers[i];
            break;
          }
        }
        if (found === null) {
          found = new FileTransferStatus();
          found.blobId = bid;
          this.transfers.unshift(found);
        }
        found.windowId = evt.window_id ?? found.windowId;
        if ((evt.filename ?? '').length > 0) found.filename = evt.filename ?? found.filename;
        found.receivedBytes = evt.received_bytes ?? found.receivedBytes;
        found.totalBytes = evt.total_bytes ?? found.totalBytes;
        found.state = evt.transfer_state ?? found.state;
        this.bumpRevision();
        return;
      }

      if (t === 'file_drop') {
        const path = evt.local_path ?? '';
        if (path.length > 0) {
          let fname = evt.filename ?? '';
          if (fname.length === 0) {
            const slash = path.lastIndexOf('/');
            fname = slash >= 0 ? path.substring(slash + 1) : path;
          }
          this.pendingDragOutPath = path;
          this.pendingDragOutName = fname;
          this.pendingDragOutSeq += 1;
          this.appendLog(`Received remote drag-out file '${fname}' -> ${path}`);
          this.bumpRevision();
        }
        return;
      }

      if (t === 'host_screen_power_state') {
        this.hostScreenPower.supported = evt.supported ?? false;
        this.hostScreenPower.allowedByHost = evt.allowed_by_host ?? false;
        this.hostScreenPower.physicalLan = evt.physical_lan ?? false;
        this.hostScreenPower.screenOffActive = evt.screen_off_active ?? false;
        this.hostScreenPower.statusHint = evt.status_hint ?? '';
        this.bumpRevision();
        return;
      }

      if (t === 'notification') {
        const title = evt.title ?? '';
        const subtitle = evt.subtitle ?? '';
        const body = evt.body ?? '';
        if (title.length > 0 || body.length > 0) {
          this.bumpUnreadBadgeForNotification(title, subtitle);
          this.toast(body.length > 0 ? `${title}: ${body}` : title);
        }
        return;
      }
    } catch (_) {
      // Ignore unrecognized control payload
    }
  }

  appendLog(line: string): void {
    const now = new Date();
    const ts = `${now.getHours().toString().padStart(2, '0')}:${now.getMinutes().toString().padStart(2, '0')}:${now.getSeconds().toString().padStart(2, '0')}`;
    this.logs.unshift(`[${ts}] ${line}`);
    if (this.logs.length > 200) {
      this.logs.pop();
    }
  }

  toast(msg: string): void {
    try {
      promptAction.showToast({ message: msg, duration: 1800 });
    } catch (_) {
      // Ignore when backgrounded
    }
  }

  bumpRevision(): void {
    this.rev += 1;
    AppStorage.setOrCreate<number>('openuu_rev', this.rev);
  }
}
