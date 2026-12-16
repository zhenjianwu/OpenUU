import * as RawNative from 'libopenuu_ohos.so';

export interface MobileViewportSpec {
  enabled: boolean;
  canvasWidthPt: number;
  canvasHeightPt: number;
  devicePixelRatio: number;
  preferredBaseWidth: number;
  deviceKind: string;
  targetWindowId: number;
  fontZoomDelta: number;
  hasDefaultZoomOverride: boolean;
  defaultZoomSteps: number;
  heightOverflowPolicy: number;
  deferRestoreUntilDisconnect: boolean;
  hasDisconnectGraceOverride: boolean;
  disconnectGraceSecs: number;
  forceRestoreAll: boolean;
}

function hasNative(): boolean {
  try {
    return RawNative !== undefined && typeof RawNative.getCoreVersion === 'function';
  } catch (_) {
    return false;
  }
}

export function initRuntime(configDir: string, cacheDir: string, deviceName: string): boolean {
  return hasNative() ? RawNative.initRuntime(configDir, cacheDir, deviceName) : false;
}

export function destroyRuntime(): void {
  if (hasNative()) RawNative.destroyRuntime();
}

export function setEventCallback(cb: (kind: string, payload: string) => void): void {
  if (hasNative()) RawNative.setEventCallback(cb);
}

export function getCoreVersion(): string {
  const raw = hasNative() ? RawNative.getCoreVersion() : '1.12.1';
  const clean = raw.split('-')[0].trim();
  return clean.length > 0 ? clean : '1.12.1';
}

export function getIdentityJson(): string {
  return hasNative() ? RawNative.getIdentityJson() : '{}';
}

export function setTailscaleMode(mode: number): number {
  return hasNative() ? RawNative.setTailscaleMode(mode) : 0;
}

export function setWanConfigJson(wanJson: string): number {
  return hasNative() ? RawNative.setWanConfigJson(wanJson) : 0;
}

export function removeTrustedPeer(deviceId: string): number {
  return hasNative() ? RawNative.removeTrustedPeer(deviceId) : 0;
}

export function startDiscovery(): number {
  return hasNative() ? RawNative.startDiscovery() : 0;
}

export function listPeersJson(): string {
  return hasNative() ? RawNative.listPeersJson() : '[]';
}

export function connectSmart(target: string, defaultPort: number, pin: string): number {
  return hasNative() ? RawNative.connectSmart(target, defaultPort, pin) : -1;
}

export function disconnect(): void {
  if (hasNative()) RawNative.disconnect();
}

export function probeDevicesOnline(queriesJson: string): number {
  return hasNative() ? RawNative.probeDevicesOnline(queriesJson) : 0;
}

export function diagnoseTarget(target: string, defaultPort: number, pin: string): number {
  return hasNative() ? RawNative.diagnoseTarget(target, defaultPort, pin) : 0;
}

export function diagnoseActiveSession(): number {
  return hasNative() ? RawNative.diagnoseActiveSession() : 0;
}

export function cancelDiagnosis(): void {
  if (hasNative()) RawNative.cancelDiagnosis();
}

export function checkUpdate(channel: string): number {
  return hasNative() ? RawNative.checkUpdate(channel) : 0;
}

export function requestAppList(includeInstalled: boolean): number {
  return hasNative() ? RawNative.requestAppList(includeInstalled) : 0;
}

export function startRemoteSession(bundleId: string, windowId: number): number {
  return hasNative() ? RawNative.startRemoteSession(bundleId, windowId) : 0;
}

export function stopRemoteSession(windowId: number): number {
  return hasNative() ? RawNative.stopRemoteSession(windowId) : 0;
}

export function sendAppAction(action: number, bundleId: string, pid: number, windowId: number): number {
  return hasNative() ? RawNative.sendAppAction(action, bundleId, pid, windowId) : 0;
}

export function attachWindowSurface(windowId: number, surfaceId: string): boolean {
  return hasNative() ? RawNative.attachWindowSurface(windowId, surfaceId) : false;
}

export function detachWindowSurface(windowId: number, surfaceId: string): void {
  if (hasNative()) RawNative.detachWindowSurface(windowId, surfaceId);
}

export function requestKeyframe(windowId: number): number {
  return hasNative() ? RawNative.requestKeyframe(windowId) : 0;
}

export function getVideoStatsJson(windowId: number): string {
  return hasNative() ? RawNative.getVideoStatsJson(windowId) : '';
}

export function sendStreamQuality(
  mode: number,
  maxLongEdge: number,
  maxFps: number,
  maxBitrateKbps: number,
  preferHevc: boolean,
  hevcUnsupported: boolean
): number {
  return hasNative()
    ? RawNative.sendStreamQuality(mode, maxLongEdge, maxFps, maxBitrateKbps, preferHevc, hevcUnsupported)
    : 0;
}

export function sendAudioControl(enabled: boolean, muteHost: boolean): number {
  return hasNative() ? RawNative.sendAudioControl(enabled, muteHost) : 0;
}

export function setLocalAudioMuted(muted: boolean): void {
  if (hasNative()) RawNative.setLocalAudioMuted(muted);
}

export function sendMouseEvent(
  windowId: number,
  x: number,
  y: number,
  eventType: number,
  button: number,
  clickCount: number,
  modifiers: number
): number {
  return hasNative() ? RawNative.sendMouseEvent(windowId, x, y, eventType, button, clickCount, modifiers) : 0;
}

export function sendScrollEventPhased(
  windowId: number,
  x: number,
  y: number,
  deltaX: number,
  deltaY: number,
  isContinuous: boolean,
  modifiers: number,
  scrollPhase: number,
  momentumPhase: number
): number {
  return hasNative()
    ? RawNative.sendScrollEventPhased(
      windowId, x, y, deltaX, deltaY, isContinuous, modifiers, scrollPhase, momentumPhase)
    : 0;
}

export function sendKeyEvent(
  windowId: number,
  keyCode: number,
  isDown: boolean,
  isRepeat: boolean,
  modifiers: number
): number {
  return hasNative() ? RawNative.sendKeyEvent(windowId, keyCode, isDown, isRepeat, modifiers) : 0;
}

export function sendTextCommit(windowId: number, text: string): number {
  return hasNative() ? RawNative.sendTextCommit(windowId, text) : 0;
}

export function sendResizeWindow(windowId: number, width: number, height: number): number {
  return hasNative() ? RawNative.sendResizeWindow(windowId, width, height) : 0;
}

export function sendMobileViewport(spec: MobileViewportSpec): number {
  return hasNative() ? RawNative.sendMobileViewport(spec) : 0;
}

export function sendHostScreenPowerReq(screenOff: boolean): number {
  return hasNative() ? RawNative.sendHostScreenPowerReq(screenOff) : 0;
}

export function sendClipboardText(contentHash: string, text: string): number {
  return hasNative() ? RawNative.sendClipboardText(contentHash, text) : 0;
}

export function sendFileBlob(
  windowId: number,
  x: number,
  y: number,
  blobId: string,
  filename: string,
  localPath: string
): number {
  return hasNative() ? RawNative.sendFileBlob(windowId, x, y, blobId, filename, localPath) : 0;
}
