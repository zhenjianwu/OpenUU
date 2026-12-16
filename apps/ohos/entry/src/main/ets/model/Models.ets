export const FULL_DESKTOP_BUNDLE_ID: string = '__openuu_full_desktop__';
export const FULL_DESKTOP_WINDOW_ID: number = 0x7FFFFF00;

export const VIDEO_CODEC_H264: number = 1;
export const VIDEO_CODEC_HEVC: number = 2;

export class WanConfigModel {
  coord_url: string = 'https://openuu.1kb.ren';
  relay_url: string = 'https://openuu-relay.1kb.ren';
  relay_auth_token: string = 'openuu-public-relay-fair-use';
  allow_insecure_tls: boolean = false;
}

export class TrustedPeerModel {
  device_id: string = '';
  device_name: string = '';
  cert_fingerprint: string = '';
  endpoint_id: string = '';
  device_code: string = '';
  last_relay_url: string = '';
  last_ticket: string = '';
  last_connected_ms: number = 0;
}

export class IdentitySnapshot {
  device_id: string = '';
  device_name: string = '';
  device_code: string = '';
  formatted_code: string = '';
  endpoint_id: string = '';
  host_ticket: string = '';
  coord_status: string = '';
  wan_config: WanConfigModel = new WanConfigModel();
  trusted_peers: Array<TrustedPeerModel> = [];
}

export class DiscoveredPeer {
  device_id: string = '';
  device_name: string = '';
  os: string = '';
  addresses: Array<string> = [];
  port: number = 39481;
  protocol_version: number = 1;
  device_code: string = '';
  endpoint_id: string = '';

  preferredTarget(): string {
    const trimmed = this.device_code.trim();
    if (trimmed.length > 0) {
      return trimmed;
    }
    let ip: string = '127.0.0.1';
    for (let i = 0; i < this.addresses.length; i++) {
      const candidate = this.addresses[i];
      if (candidate.indexOf(':') < 0) {
        ip = candidate;
        break;
      }
    }
    if (ip === '127.0.0.1' && this.addresses.length > 0) {
      ip = this.addresses[0];
    }
    const p = this.port > 0 ? this.port : 39481;
    return `${ip}:${p}`;
  }
}

export class RemoteAppWindowBrief {
  window_id: number = 0;
  title: string = '';
  is_minimized: boolean = false;
  is_fullscreen: boolean = false;
  location_hint: string = '';
}

export class RemoteAppSummary {
  bundle_id: string = '';
  name: string = '';
  pid: number = 0;
  window_count: number = 0;
  icon_png_b64: string = '';
  is_installed_only: boolean = false;
  mru_rank: number = 0;
  windows: Array<RemoteAppWindowBrief> = [];
  english_name: string = '';
  cannot_quit: boolean = false;
  zoom_steps: number = 0;
  is_zoomable: boolean = true;
}

export class WindowTopologyItem {
  window_id: number = 0;
  parent_window_id: number = 0;
  kind: number = 0;
  rel_x: number = 0;
  rel_y: number = 0;
  width: number = 1280;
  height: number = 800;
  scale_factor: number = 1.0;
  title: string = '';
  z_order: number = 0;
  icon_png_b64: string = '';
}

export class ActiveRemoteWindow {
  windowId: number = 0;
  bundleId: string = '';
  title: string = '';
  iconPngB64: string = '';
  logicalW: number = 1280;
  logicalH: number = 800;
  codec: number = VIDEO_CODEC_H264;
  decodedFrames: number = 0;
  isIndependentOsWindow: boolean = false;
  fontZoomDelta: number = 0;
}

export class SavedDevice {
  id: string = '';
  alias: string = '';
  target: string = '';
  pin: string = '';
  endpoint_id: string = '';
  os: string = '';
  last_connected_ms: number = 0;
  online: boolean = false;
  via: string = '';
}

export class DeviceProbeQuery {
  id: string = '';
  target: string = '';
  pin: string = '';
  endpoint_id: string = '';
}

export class FileTransferStatus {
  blobId: string = '';
  windowId: number = 0;
  filename: string = '';
  receivedBytes: number = 0;
  totalBytes: number = 0;
  state: number = 0;
  localPath: string = '';
}

export class DownloadMirrorItem {
  id: string = '';
  label: string = '';
  url: string = '';
}

export class UpdateCheckModel {
  checked: boolean = false;
  ok: boolean = false;
  has_update: boolean = false;
  channel: string = 'stable';
  is_prerelease: boolean = false;
  current_version: string = '';
  latest_version: string = '';
  tag_name: string = '';
  release_title: string = '';
  release_notes: string = '';
  html_url: string = '';
  asset_name: string = '';
  download_url: string = '';
  download_urls: Array<DownloadMirrorItem> = [];
  error: string = '';
}

export class LinkDiagSummary {
  running: boolean = false;
  target: string = '';
  progressStep: string = '';
  rawJson: string = '';
  ok: boolean = false;
  bestLayer: string = '';
  rttMs: number = 0;
  jitterMs: number = 0;
  lossPct: number = 0;
  localNat: string = '';
  remoteNat: string = '';
  localIpv6: boolean = false;
  remoteIpv6: boolean = false;
  headline: string = '';
  advice: string = '';
  aiPrompt: string = '';
}

export class HostScreenPowerInfo {
  supported: boolean = false;
  allowedByHost: boolean = false;
  physicalLan: boolean = false;
  screenOffActive: boolean = false;
  statusHint: string = '';
}

// The menu order differs from the persisted wire codes.
export const QUALITY_LOCKED: number = 5;
export const QUALITY_MODES: Array<number> = [0, 1, QUALITY_LOCKED, 2, 3];

export function qualityKey(mode: number): string {
  if (mode === 1) return 'quality.high';
  if (mode === QUALITY_LOCKED) return 'quality.locked';
  if (mode === 2) return 'quality.balanced';
  if (mode === 3) return 'quality.smooth';
  return 'quality.auto';
}

export class AppPreferences {
  language: string = 'auto';
  // 'auto' | 'desktop' | 'mobile'
  layoutMode: string = 'auto';
  // 0=Auto, 1=High, 2=Balanced, 3=Smooth, 4=Low, 5=Locked original
  qualityMode: number = 0;
  preferHevc: boolean = false;
  audioEnabled: boolean = true;
  muteHostSpeaker: boolean = false;
  mapCtrlToMacCmd: boolean = true;
  clipboardSync: boolean = true;
  defaultSpawnIndependentWindow: boolean = true;
  updateChannel: string = 'stable';
  // 0 = off, 1 = automatic, 2 = Tailscale only
  tailscaleMode: number = 0;

  // Snug Mobile & Touch Workbench parameters
  snugEnabled: boolean = true;
  // 75..150 (%)
  snugDensityPct: number = 100;
  // 0 = proportional scale, 1 = keep width
  snugHeightPolicy: number = 0;
  snugDeferRestore: boolean = false;
  // 0 / 15 / 60 seconds
  snugGraceSecs: number = 15;
  // 'scroll' | 'trackpad' | 'direct'
  touchMode: string = 'scroll';
  pinnedBundles: Array<string> = [];
  snugExcludedBundles: Array<string> = [];
}

export class GroupChatTabModel {
  id: string = '';
  label: string = '';
  title: string = '';
  description: string = '';
  image_url: string = '';
  copy_label: string = '';
  copy_value: string = '';
  action_label: string = '';
  action_url: string = '';
}

export class GroupChatConfigModel {
  enabled: boolean = true;
  entry_title: string = '加入群聊';
  entry_subtitle: string = '';
  entry_image_url: string = '';
  modal_title: string = '加入 OpenUU 交流群';
  modal_subtitle: string = '';
  tabs: Array<GroupChatTabModel> = [];
}

export class AnnouncementItemModel {
  id: string = '';
  title: string = '';
  tag: string = '';
  summary: string = '';
  body: string = '';
  image_url: string = '';
  link_label: string = '';
  link_url: string = '';
  published_at: string = '';
  pinned: boolean = false;
}

export class AnnouncementsConfigModel {
  enabled: boolean = true;
  entry_title: string = '公告';
  entry_image_url: string = '';
  items: Array<AnnouncementItemModel> = [];
}

export class CommunityFeedModel {
  schema_version: number = 1;
  resolved_lang: string = 'zh-CN';
  refresh_interval_sec: number = 1800;
  updated_at: string = '';
  group_chat: GroupChatConfigModel = new GroupChatConfigModel();
  announcements: AnnouncementsConfigModel = new AnnouncementsConfigModel();
}
