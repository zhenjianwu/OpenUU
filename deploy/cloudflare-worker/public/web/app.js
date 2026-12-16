// OpenUU Experimental Web Client — Main Application Orchestrator
// Features:
// - Scheme B Hybrid Transport (iroh WASM signaling/fallback + WebRTC P2P direct upgrade)
// - WebCodecs hardware H.264 / HEVC video decoding + AAC-LC / PCM audio playback
// - Multi-window workbench + Pop-Out Independent OS Windows (`window.open` + PWA standalone)
// - Always-on-top Document Picture-in-Picture (Chrome/Edge 116+)
// - Native CJK IME input, cross-OS shortcut translation, clipboard sync, drag-drop file transfer

import { detectLang, setLang, t } from "./i18n.js?v=0.12.1-20261216";
import {
  CODE_TO_MAC_KEYCODE,
  buildModifierMask,
  moveImeProxyToPoint,
  isSelectNavigationKey,
  createImeInputController,
  createRemoteKeyboardController,
} from "./keymap.js?v=0.12.1-20261216";
import {
  probeHevcWebCodecsSupport,
  WindowVideoDecoder,
  RemoteAudioPlayer,
} from "./media.js?v=0.12.1-20261216";
import {
  OpenUUHybridClient,
  DEFAULT_COORD_URL,
  DEFAULT_RELAY_URL,
  DEFAULT_RELAY_AUTH_TOKEN,
} from "./transport.js?v=0.12.1-20261216";

// Tag the master workbench window so child pop-outs spawned by other pop-outs can resolve it directly.
window.__openuuMaster = true;

const FULL_DESKTOP_BUNDLE_ID = "__openuu_full_desktop__";
const FULL_DESKTOP_WINDOW_ID = 0x7fffff00;
const RECENT_STORAGE_KEY = "openuu_web_recent_v1";
const NET_CFG_STORAGE_KEY = "openuu_web_netcfg_v1";

const HAS_FINE_MOUSE = Boolean(
  window.matchMedia?.("(any-pointer: fine) and (hover: hover)")?.matches
);
const IS_TOUCH_CAPABLE =
  Boolean(window.matchMedia?.("(pointer: coarse)")?.matches) || (navigator.maxTouchPoints || 0) > 0;
// Pure mobile / touch-only devices (exclude desktop PCs & Windows touchscreen laptops that also have a fine mouse pointer,
// so connecting from a Windows laptop with touch/pen drivers never sends `mobile_viewport` to resize remote Windows apps!).
const IS_MOBILE_TOUCH_DEVICE = IS_TOUCH_CAPABLE && !HAS_FINE_MOUSE;

const state = {
  lang: detectLang(),
  connectMode: "code", // "code" | "ticket"
  deferredPwaPrompt: null,
  client: null,
  remoteOs: "macos",
  remoteName: "",
  hevcSupported: false,
  touchFitMode: IS_MOBILE_TOUCH_DEVICE,
  windowLayoutAdaptive: (() => {
    if (!IS_MOBILE_TOUCH_DEVICE) return false;
    const saved = localStorage.getItem("openuu_web_snug_layout");
    if (saved === "1") return true;
    if (saved === "0") return false;
    return true;
  })(),
  snugDensityPct: Number(localStorage.getItem("openuu_web_snug_density")) || 100,
  stableTouchCanvas: { portrait: null, landscape: null },
  lastViewportKey: "",
  audioEnabled: false,
  muteHost: false,
  apps: [],
  appBadges: new Map(), // bundle_id -> badge_text
  // Remote windows discovered via WindowTopologyUpdate or StartSessionResponse
  windows: new Map(), // window_id -> { window_id, parent_window_id, kind, rel_x, rel_y, width, height, title, icon_png_b64, bundle_id }
  seenInTopology: new Set(), // window_ids previously announced in WindowTopologyUpdate
  bundleToWindowIds: new Map(), // bundle_id -> Set<window_id>
  openMainWindows: new Set(), // normal window_ids (kind=0 primary & kind=1 secondary) opened in workbench or detached
  activeWindowId: 0,
  decoders: new Map(), // window_id -> WindowVideoDecoder
  audioPlayer: new RemoteAudioPlayer(),
  // Independent OS pop-out windows (window_id -> { win, winName, ready, frameInFlight, frameInFlightSince, closingSilently, initialSnapshot })
  popups: new Map(),
  popupWatchTimer: null,
  // Active Document Picture-in-Picture window (only 1 allowed per browser origin)
  pipState: null, // { windowId, pipWin, canvas, ctx, cleanup, closingSilently }
  // Pending sidebar click target awaiting StartSessionResp / WindowTopologyUpdate
  pendingSelect: null, // { bundleId, knownIds: Set<number>, popOut: boolean, createdAt: number }
  stageSubCanvases: new Map(),
  telemetry: { mode: "racing", p2pActive: false, rttMs: 0 },
  lastHud: { fps: 0, width: 0, height: 0, codecName: "H.264", bitrateMbps: 0 },
  isDragging: false,
  dragButton: 0,
  isComposing: false,
  lastPaintByWindow: new Map(), // window_id -> performance.now()
  stageWatchTimer: null,
  lastStageRecoverAt: 0,
};

// DOM references
const el = {
  connectScreen: document.getElementById("connect-screen"),
  workbench: document.getElementById("workbench"),
  sessionTelemetryBar: document.getElementById("session-telemetry-bar"),
  sessionTopActions: document.getElementById("session-top-actions"),
  hostNameBadge: document.getElementById("host-name-badge"),
  linkModePill: document.getElementById("link-mode-pill"),
  linkModeText: document.getElementById("link-mode-text"),
  videoHudPill: document.getElementById("video-hud-pill"),
  btnInstallPwa: document.getElementById("btn-install-pwa"),
  btnInstallPwaBanner: document.getElementById("btn-install-pwa-banner"),
  pwaTipBar: document.getElementById("pwa-tip-bar"),
  btnLangSwitch: document.getElementById("btn-lang-switch"),
  tabCode: document.getElementById("tab-code"),
  tabTicket: document.getElementById("tab-ticket"),
  panelCode: document.getElementById("panel-code"),
  panelTicket: document.getElementById("panel-ticket"),
  connectForm: document.getElementById("connect-form"),
  inputCode: document.getElementById("input-code"),
  inputPin: document.getElementById("input-pin"),
  inputTicket: document.getElementById("input-ticket"),
  inputTicketPin: document.getElementById("input-ticket-pin"),
  inputCoordUrl: document.getElementById("input-coord-url"),
  inputRelayUrl: document.getElementById("input-relay-url"),
  inputRelayToken: document.getElementById("input-relay-token"),
  inputTurnUrl: document.getElementById("input-turn-url"),
  inputTurnUser: document.getElementById("input-turn-user"),
  inputTurnCred: document.getElementById("input-turn-cred"),
  btnConnect: document.getElementById("btn-connect"),
  connectStatus: document.getElementById("connect-status"),
  recentList: document.getElementById("recent-list"),
  capPill: document.getElementById("browser-capability-pill"),
  appList: document.getElementById("app-list"),
  btnRefreshApps: document.getElementById("btn-refresh-apps"),
  winTabsList: document.getElementById("win-tabs-list"),
  winStageActions: document.getElementById("win-stage-actions"),
  btnPopoutActive: document.getElementById("btn-popout-active"),
  btnPipActive: document.getElementById("btn-pip-active"),
  viewportWrap: document.getElementById("viewport-wrap"),
  emptyStage: document.getElementById("empty-stage"),
  canvasHost: document.getElementById("canvas-host"),
  stageCanvas: document.getElementById("stage-canvas"),
  stageSublayer: document.getElementById("stage-sublayer"),
  stageDropOverlay: document.getElementById("stage-drop-overlay"),
  stageIme: document.getElementById("stage-ime"),
  selQuality: document.getElementById("sel-quality"),
  btnTouchFit: document.getElementById("btn-touch-fit"),
  touchFitLabel: document.getElementById("touch-fit-label"),
  btnLayoutFit: document.getElementById("btn-layout-fit"),
  layoutFitLabel: document.getElementById("layout-fit-label"),
  selSnugDensity: document.getElementById("sel-snug-density"),
  btnAudioToggle: document.getElementById("btn-audio-toggle"),
  audioToggleLabel: document.getElementById("audio-toggle-label"),
  btnMuteHost: document.getElementById("btn-mute-host"),
  muteHostLabel: document.getElementById("mute-host-label"),
  btnClipboardSync: document.getElementById("btn-clipboard-sync"),
  btnFullscreen: document.getElementById("btn-fullscreen"),
  btnDisconnect: document.getElementById("btn-disconnect"),
  btnFocusIme: document.getElementById("btn-focus-ime"),
  mobileInputBar: document.getElementById("mobile-input-bar"),
  mobileInputForm: document.getElementById("mobile-input-form"),
  mobileTextInput: document.getElementById("mobile-text-input"),
  btnMobileSend: document.getElementById("btn-mobile-send"),
  btnMobileSendEnter: document.getElementById("btn-mobile-send-enter"),
  btnMobileInputClose: document.getElementById("btn-mobile-input-close"),
  toastContainer: document.getElementById("toast-container"),
};

const stageCtx = el.stageCanvas.getContext("2d", { alpha: false });

// ============================================================================
// Localization & UI Helpers
// ============================================================================

// Inline stroke icons (24px grid; sized and stroked via `.ico` in styles.css)
const ICON_PATHS = {
  monitor: '<rect x="3" y="4" width="18" height="12.5" rx="2"/><path d="M8.5 20h7M12 16.5V20"/>',
  window: '<rect x="3.5" y="4.5" width="17" height="15" rx="2.5"/><path d="M3.5 9h17"/><path d="M6.75 6.75h.01M9.25 6.75h.01"/>',
  popout: '<path d="M14 4.5h5.5V10"/><path d="M19.5 4.5L12 12"/><path d="M17.5 14v4a2 2 0 0 1-2 2H6.5a2 2 0 0 1-2-2V8.5a2 2 0 0 1 2-2H10"/>',
  pip: '<rect x="3" y="5" width="18" height="14" rx="2"/><rect x="12" y="11.5" width="6" height="4.5" rx="1"/>',
  link: '<path d="M10 14a4 4 0 0 0 5.66 0l3-3a4 4 0 0 0-5.66-5.66l-1 1"/><path d="M14 10a4 4 0 0 0-5.66 0l-3 3a4 4 0 0 0 5.66 5.66l1-1"/>',
  close: '<path d="M7 7l10 10M17 7L7 17"/>',
};

function icon(name, extraClass = "") {
  return `<svg class="ico ${extraClass}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${ICON_PATHS[name] || ""}</svg>`;
}

function applyI18n() {
  document.title = t("title", state.lang);
  document.documentElement.lang = state.lang;
  document.querySelectorAll("[data-i18n]").forEach((node) => {
    node.textContent = t(node.dataset.i18n, state.lang);
  });
  document.querySelectorAll("[data-i18n-placeholder]").forEach((node) => {
    node.placeholder = t(node.dataset.i18nPlaceholder, state.lang);
  });
  document.querySelectorAll("[data-i18n-title]").forEach((node) => {
    const label = t(node.dataset.i18nTitle, state.lang);
    node.title = label;
    node.setAttribute("aria-label", label);
  });
  renderBrowserCapabilities();
  renderRecentDevices();
  renderTelemetryBadge();
  renderTouchFitButton();
  renderAudioButtons();
  syncEmptyStageText();
}

function showToast(message) {
  const div = document.createElement("div");
  div.className = "toast";
  div.textContent = message;
  el.toastContainer.appendChild(div);
  setTimeout(() => {
    div.remove();
  }, 3400);
}

function setConnectStatus(message, isError = false) {
  if (!message) {
    el.connectStatus.hidden = true;
    return;
  }
  el.connectStatus.hidden = false;
  el.connectStatus.className = isError ? "status-banner error" : "status-banner";
  el.connectStatus.textContent = message;
}

function formatCodeInput(raw) {
  const digits = String(raw || "").replace(/[^0-9]/g, "").slice(0, 9);
  return digits.replace(/(\d{3})(?=\d)/g, "$1 ").trim();
}

function renderBrowserCapabilities() {
  const hasWebCodecs = typeof VideoDecoder !== "undefined";
  const hasWebRtc = typeof RTCPeerConnection !== "undefined";
  if (hasWebCodecs && hasWebRtc) {
    el.capPill.className = "cap-pill";
    const hevcNote = state.hevcSupported ? " · HEVC + H.264" : " · H.264";
    el.capPill.textContent = `${t("capabilityOk", state.lang)}${hevcNote}`;
  } else {
    el.capPill.className = "cap-pill warn";
    el.capPill.textContent = t("capabilityNoWebCodecs", state.lang);
  }
}

// ============================================================================
// PWA Install & Service Worker
// ============================================================================

function isRunningStandalonePwa() {
  return (
    window.matchMedia("(display-mode: standalone)").matches ||
    window.matchMedia("(display-mode: window-controls-overlay)").matches ||
    window.navigator.standalone === true
  );
}

function initPwa() {
  if ("serviceWorker" in navigator) {
    navigator.serviceWorker.register("./sw.js", { scope: "/web/" }).catch(() => {});
  }

  window.addEventListener("beforeinstallprompt", (ev) => {
    ev.preventDefault();
    state.deferredPwaPrompt = ev;
    if (!isRunningStandalonePwa()) {
      el.btnInstallPwa.hidden = false;
      el.pwaTipBar.hidden = false;
    }
  });

  window.addEventListener("appinstalled", () => {
    state.deferredPwaPrompt = null;
    el.btnInstallPwa.hidden = true;
    el.pwaTipBar.hidden = true;
    showToast(t("installedPwa", state.lang));
  });

  const triggerInstall = async () => {
    if (!state.deferredPwaPrompt) return;
    state.deferredPwaPrompt.prompt();
    try {
      await state.deferredPwaPrompt.userChoice;
    } catch {}
    state.deferredPwaPrompt = null;
    el.btnInstallPwa.hidden = true;
    el.pwaTipBar.hidden = true;
  };
  el.btnInstallPwa.addEventListener("click", triggerInstall);
  el.btnInstallPwaBanner.addEventListener("click", triggerInstall);
}

// ============================================================================
// Recent Devices & Advanced Network Config Persistence
// ============================================================================

function loadNetConfig() {
  try {
    const raw = localStorage.getItem(NET_CFG_STORAGE_KEY);
    if (!raw) return;
    const cfg = JSON.parse(raw);
    if (cfg.coordUrl) el.inputCoordUrl.value = cfg.coordUrl;
    if (cfg.relayUrl) el.inputRelayUrl.value = cfg.relayUrl;
    if (typeof cfg.relayAuthToken === "string") el.inputRelayToken.value = cfg.relayAuthToken;
    if (cfg.turnUrl) el.inputTurnUrl.value = cfg.turnUrl;
    if (cfg.turnUser) el.inputTurnUser.value = cfg.turnUser;
    if (cfg.turnCred) el.inputTurnCred.value = cfg.turnCred;
  } catch {}
}

function saveNetConfig() {
  try {
    localStorage.setItem(
      NET_CFG_STORAGE_KEY,
      JSON.stringify({
        coordUrl: el.inputCoordUrl.value.trim() || DEFAULT_COORD_URL,
        relayUrl: el.inputRelayUrl.value.trim() || DEFAULT_RELAY_URL,
        relayAuthToken: el.inputRelayToken.value.trim(),
        turnUrl: el.inputTurnUrl.value.trim(),
        turnUser: el.inputTurnUser.value.trim(),
        turnCred: el.inputTurnCred.value.trim(),
      })
    );
  } catch {}
}

function loadRecentDevices() {
  try {
    const arr = JSON.parse(localStorage.getItem(RECENT_STORAGE_KEY) || "[]");
    return Array.isArray(arr) ? arr : [];
  } catch {
    return [];
  }
}

function saveRecentDevice(entry) {
  const list = loadRecentDevices().filter(
    (x) => x.key !== entry.key
  );
  list.unshift({ ...entry, lastConnectedMs: Date.now() });
  try {
    localStorage.setItem(RECENT_STORAGE_KEY, JSON.stringify(list.slice(0, 8)));
  } catch {}
  renderRecentDevices();
}

function removeRecentDevice(key) {
  const list = loadRecentDevices().filter((x) => x.key !== key);
  try {
    localStorage.setItem(RECENT_STORAGE_KEY, JSON.stringify(list));
  } catch {}
  renderRecentDevices();
}

function renderRecentDevices() {
  const list = loadRecentDevices();
  el.recentList.innerHTML = "";
  if (list.length === 0) {
    const p = document.createElement("div");
    p.className = "hint-box";
    p.textContent = t("recentEmpty", state.lang);
    el.recentList.appendChild(p);
    return;
  }
  for (const item of list) {
    const row = document.createElement("div");
    row.className = "recent-item";
    const glyph = document.createElement("span");
    glyph.className = "recent-glyph";
    glyph.innerHTML = icon(item.mode === "ticket" ? "link" : "monitor");
    const meta = document.createElement("div");
    meta.className = "recent-meta";
    const name = document.createElement("div");
    name.className = "recent-name";
    name.textContent = item.name || item.code || "OpenUU Host";
    const sub = document.createElement("div");
    sub.className = "recent-sub";
    sub.textContent = item.mode === "ticket" ? "openuu:// ticket" : formatCodeInput(item.code);
    meta.append(name, sub);

    const rm = document.createElement("button");
    rm.type = "button";
    rm.className = "icon-btn recent-remove";
    rm.title = t("removeRecent", state.lang);
    rm.setAttribute("aria-label", rm.title);
    rm.innerHTML = icon("close");
    rm.addEventListener("click", (e) => {
      e.stopPropagation();
      removeRecentDevice(item.key);
    });

    row.addEventListener("click", () => {
      if (item.mode === "ticket" && item.ticket) {
        switchConnectTab("ticket");
        el.inputTicket.value = item.ticket;
        el.inputTicketPin.value = item.pin || "";
      } else {
        switchConnectTab("code");
        el.inputCode.value = formatCodeInput(item.code || "");
        el.inputPin.value = item.pin || "";
      }
    });

    row.append(glyph, meta, rm);
    el.recentList.appendChild(row);
  }
}

function switchConnectTab(mode) {
  state.connectMode = mode;
  const isCode = mode === "code";
  el.tabCode.classList.toggle("active", isCode);
  el.tabCode.setAttribute("aria-selected", String(isCode));
  el.tabTicket.classList.toggle("active", !isCode);
  el.tabTicket.setAttribute("aria-selected", String(!isCode));
  el.panelCode.hidden = !isCode;
  el.panelTicket.hidden = isCode;
}

// ============================================================================
// Telemetry & Session Controls
// ============================================================================

function formatLinkLabel(tel) {
  let base = t("modeRacing", state.lang);
  if (tel.mode === "p2p_lan") base = t("modeP2pLan", state.lang);
  else if (tel.mode === "p2p_wan") base = t("modeP2pWan", state.lang);
  else if (tel.mode === "relay") {
    base =
      tel.diagReason === "host_no_answer"
        ? t("modeRelayOldHost", state.lang)
        : t("modeRelay", state.lang);
  }
  return tel.rttMs > 0 ? `${base} · ${tel.rttMs}ms` : base;
}

function renderTelemetryBadge() {
  const tel = state.telemetry;
  const label = formatLinkLabel(tel);
  el.linkModePill.className = `link-pill ${tel.p2pActive ? "p2p" : tel.mode === "relay" ? "relay" : ""}`;
  el.linkModeText.textContent = label;
  if (tel.mode === "relay" && tel.diagReason === "host_no_answer") {
    el.linkModePill.title = t("modeRelayHintOldHost", state.lang);
  } else if (tel.mode === "relay" && (tel.diagReason === "ice_timeout" || tel.diagReason === "ice_failed")) {
    el.linkModePill.title = t("modeRelayHintIce", state.lang);
  } else {
    el.linkModePill.title = "";
  }

  // Broadcast live link status to all open independent pop-out windows
  for (const [, p] of state.popups.entries()) {
    if (p.win && !p.win.closed && p.ready) {
      p.win.postMessage({ type: "telemetry", p2pActive: tel.p2pActive, label }, window.location.origin);
    }
  }
}

function renderHud() {
  const h = state.lastHud;
  const mbps = h.bitrateMbps > 0 ? ` · ${h.bitrateMbps.toFixed(1)} Mbps` : "";
  const dims = h.width > 0 ? `${h.width}×${h.height}` : "--";
  el.videoHudPill.textContent = `${h.fps} FPS · ${dims} · ${h.codecName}${mbps}`;
}

function renderTouchFitButton() {
  const isAndroidHost = String(state.remoteOs || "").toLowerCase() === "android";
  const isFullDesktop = state.activeWindowId === FULL_DESKTOP_WINDOW_ID;
  if (el.btnTouchFit) {
    el.btnTouchFit.hidden = !IS_MOBILE_TOUCH_DEVICE || isAndroidHost;
    const active = state.touchFitMode && !isAndroidHost;
    el.touchFitLabel.textContent = t(active ? "touchFitOn" : "touchFitOff", state.lang);
    el.btnTouchFit.title = el.touchFitLabel.textContent;
    el.btnTouchFit.classList.toggle("is-on", active);
  }
  if (el.btnLayoutFit) {
    el.btnLayoutFit.hidden = !IS_MOBILE_TOUCH_DEVICE || isAndroidHost;
    el.btnLayoutFit.disabled = isFullDesktop;
    const layoutOn = Boolean(state.windowLayoutAdaptive && !isAndroidHost && !isFullDesktop);
    el.layoutFitLabel.textContent = t(layoutOn ? "layoutFitOn" : "layoutFitOff", state.lang);
    el.btnLayoutFit.title = el.layoutFitLabel.textContent;
    el.btnLayoutFit.classList.toggle("is-on", layoutOn);
    if (el.selSnugDensity) {
      el.selSnugDensity.hidden = !layoutOn;
      el.selSnugDensity.value = String(state.snugDensityPct || 100);
    }
  }
}

function syncMobileViewportToHost(force = false) {
  if (!state.client || !IS_MOBILE_TOUCH_DEVICE) return;
  const isAndroidHost = String(state.remoteOs || "").toLowerCase() === "android";
  if (isAndroidHost) return;

  const targetWin = state.activeWindowId || 0;
  const isFullDesktop = targetWin === FULL_DESKTOP_WINDOW_ID;
  const enabled = Boolean(state.windowLayoutAdaptive && !isFullDesktop);
  const dpr = Math.min(4, Math.max(1, window.devicePixelRatio || 2));

  if (!enabled) {
    if (force || state.lastViewportKey !== "disabled") {
      state.lastViewportKey = "disabled";
      state.client.sendControl({
        type: "mobile_viewport",
        enabled: false,
        canvas_width_pt: 0,
        canvas_height_pt: 0,
        device_pixel_ratio: dpr,
        preferred_base_width: 0,
        device_kind: "phone",
        target_window_id: 0,
      });
    }
    return;
  }

  const rawW = Math.max(280, el.viewportWrap.clientWidth - 8);
  const rawH = Math.max(220, el.viewportWrap.clientHeight - 8);
  const isLand = rawW > rawH;
  const imeFocused =
    document.activeElement === el.stageIme ||
    document.activeElement === el.mobileTextInput ||
    Boolean(el.mobileInputBar && !el.mobileInputBar.hidden);
  if (!imeFocused) {
    if (isLand) state.stableTouchCanvas.landscape = { w: rawW, h: rawH };
    else state.stableTouchCanvas.portrait = { w: rawW, h: rawH };
  }
  const chosen = (isLand ? state.stableTouchCanvas.landscape : state.stableTouchCanvas.portrait) || {
    w: rawW,
    h: rawH,
  };
  const deviceKind = Math.min(chosen.w, chosen.h) >= 580 ? "tablet" : "phone";
  const pct = Math.min(150, Math.max(75, Number(state.snugDensityPct) || 100));
  const baseW = deviceKind === "tablet"
    ? Math.max(640, chosen.w / 1.24)
    : (isLand ? Math.max(760, 430 / Math.max(0.36, chosen.h / Math.max(chosen.w, 1))) : 430);
  const preferredBaseWidth = Math.max(300, Math.round((baseW * 100) / pct));
  const key = `en:${Math.round(chosen.w)}x${Math.round(chosen.h)}:p=${preferredBaseWidth}:w=${targetWin}`;
  if (!force && key === state.lastViewportKey) return;
  state.lastViewportKey = key;

  state.client.sendControl({
    type: "mobile_viewport",
    enabled: true,
    canvas_width_pt: chosen.w,
    canvas_height_pt: chosen.h,
    device_pixel_ratio: dpr,
    preferred_base_width: preferredBaseWidth,
    device_kind: deviceKind,
    target_window_id: targetWin,
    height_overflow_policy: 0,
    defer_restore_until_disconnect: false,
    has_disconnect_grace_override: true,
    disconnect_grace_secs: 15,
  });
}

function renderAudioButtons() {
  el.audioToggleLabel.textContent = t(state.audioEnabled ? "audioOn" : "audioOff", state.lang);
  el.btnAudioToggle.title = el.audioToggleLabel.textContent;
  el.btnAudioToggle.classList.toggle("is-on", state.audioEnabled);
  el.btnMuteHost.hidden = !state.audioEnabled;
  el.muteHostLabel.textContent = t(state.muteHost ? "muteHostOn" : "muteHostOff", state.lang);
  el.btnMuteHost.title = el.muteHostLabel.textContent;
  el.btnMuteHost.classList.toggle("is-on", state.muteHost);
}

function sendStreamQuality(mode) {
  if (!state.client) return;
  const presets = {
    0: { max_long_edge: 0, max_fps: 0, max_bitrate_kbps: 0 },
    1: { max_long_edge: 2560, max_fps: 60, max_bitrate_kbps: 14000 },
    2: { max_long_edge: 1920, max_fps: 45, max_bitrate_kbps: 6000 },
    3: { max_long_edge: 1280, max_fps: 30, max_bitrate_kbps: 2800 },
    4: { max_long_edge: 960, max_fps: 24, max_bitrate_kbps: 1400 },
  };
  const p = presets[mode] || presets[0];
  state.client.sendControl({
    type: "stream_quality",
    quality_mode: Number(mode) || 0,
    max_long_edge: p.max_long_edge,
    max_fps: p.max_fps,
    max_bitrate_kbps: p.max_bitrate_kbps,
    prefer_hevc: state.hevcSupported,
    hevc_unsupported: !state.hevcSupported,
  });
}

// ============================================================================
// Video / Audio Pipelines & Multi-Window Routing
// ============================================================================

function getOrCreateDecoder(windowId) {
  let dec = state.decoders.get(windowId);
  if (!dec) {
    dec = new WindowVideoDecoder(
      windowId,
      (wid, frame, meta) => handleDecodedVideoFrame(wid, frame, meta),
      (wid) => {
        state.client?.sendControl({ type: "request_keyframe", window_id: wid });
      },
      () => {
        // Runtime HEVC decode failure (e.g. high-level Retina desktop unsupported by GPU) -> lock Host to H.264
        if (state.hevcSupported) {
          state.hevcSupported = false;
          renderBrowserCapabilities();
          sendStreamQuality(Number(el.selQuality.value) || 0);
        }
      }
    );
    state.decoders.set(windowId, dec);
  }
  return dec;
}

function triggerWindowKeyframeRecovery(windowId, minIntervalMs = 1300) {
  if (!windowId || !state.client) return;
  const now = performance.now();
  if (now - state.lastStageRecoverAt < minIntervalMs) return;
  state.lastStageRecoverAt = now;
  const dec = state.decoders.get(windowId);
  if (dec && dec.stalledChunksSinceOutput >= 4) {
    dec.resetAndRequestKeyframe();
  } else {
    state.client.sendControl({ type: "request_keyframe", window_id: windowId });
  }
}

function armInteractionFrameWatchdog(windowId) {
  if (!windowId || !state.client) return;
  const paintBefore = state.lastPaintByWindow.get(windowId) || 0;
  if (state.stageWatchTimer) clearTimeout(state.stageWatchTimer);
  state.stageWatchTimer = setTimeout(() => {
    state.stageWatchTimer = null;
    if (!state.client || document.visibilityState !== "visible") return;
    const latest = state.lastPaintByWindow.get(windowId) || 0;
    if (latest === paintBefore) {
      triggerWindowKeyframeRecovery(windowId, 1300);
    }
  }, 550);
}

// In OpenUU WindowTopologyUpdate:
// - kind === 0: primary app window (or Full Desktop) -> own tab / window
// - kind === 1: secondary normal window (e.g. QQ Mail, WeChat image viewer) -> own independent tab / window
// - kind === 2: transient floating popover / menu -> overlay canvas on parent_window_id
function isFloatingOverlay(winInfo) {
  return Boolean(winInfo && winInfo.kind === 2);
}

function isWindowPoppedOut(windowId) {
  if (!windowId) return false;
  const p = state.popups.get(windowId);
  return Boolean(p && p.win && !p.win.closed);
}

function isWindowInPip(windowId) {
  if (!windowId) return false;
  return Boolean(state.pipState && state.pipState.windowId === windowId && !state.pipState.pipWin.closed);
}

function isWindowDetached(windowId) {
  return isWindowPoppedOut(windowId) || isWindowInPip(windowId);
}

function getDockedMainWindows() {
  return Array.from(state.openMainWindows).filter((wid) => !isWindowDetached(wid));
}

function syncEmptyStageText() {
  const h2 = el.emptyStage.querySelector("h2");
  const p = el.emptyStage.querySelector("p");
  if (!h2 || !p) return;
  const hasDetached = state.popups.size > 0 || Boolean(state.pipState && !state.pipState.pipWin.closed);
  h2.textContent = t(hasDetached ? "emptyStageDetachedTitle" : "emptyStageTitle", state.lang);
  p.textContent = t(hasDetached ? "emptyStageDetachedSub" : "emptyStageSub", state.lang);
}

function captureStageSnapshot(windowId) {
  if (windowId !== state.activeWindowId || el.stageCanvas.width <= 0 || el.stageCanvas.height <= 0) {
    return null;
  }
  try {
    const snap = document.createElement("canvas");
    snap.width = el.stageCanvas.width;
    snap.height = el.stageCanvas.height;
    snap.getContext("2d", { alpha: false }).drawImage(el.stageCanvas, 0, 0);
    return snap;
  } catch {
    return null;
  }
}

function ensurePopupWatcher() {
  if (state.popupWatchTimer || state.popups.size === 0) return;
  state.popupWatchTimer = setInterval(() => {
    for (const [wid, p] of Array.from(state.popups.entries())) {
      if (!p.win || p.win.closed) {
        handlePopupClosed(wid);
      }
    }
    if (state.popups.size === 0 && state.popupWatchTimer) {
      clearInterval(state.popupWatchTimer);
      state.popupWatchTimer = null;
    }
  }, 400);
}

function closePopupSilently(windowId) {
  const p = state.popups.get(windowId);
  if (!p) return;
  p.closingSilently = true;
  state.popups.delete(windowId);
  if (p.win && !p.win.closed) {
    try {
      p.win.postMessage({ type: "close_window" }, window.location.origin);
      p.win.close();
    } catch {}
  }
  if (state.popups.size === 0 && state.popupWatchTimer) {
    clearInterval(state.popupWatchTimer);
    state.popupWatchTimer = null;
  }
}

function closePipSilently() {
  const pip = state.pipState;
  if (!pip) return;
  pip.closingSilently = true;
  pip.cleanup?.();
  state.pipState = null;
  if (pip.pipWin && !pip.pipWin.closed) {
    try {
      pip.pipWin.close();
    } catch {}
  }
}

function detachFromMainStage(windowId) {
  if (state.activeWindowId === windowId) {
    const next = getDockedMainWindows()[0] || 0;
    if (next) {
      selectActiveWindow(next);
    } else {
      state.activeWindowId = 0;
      el.canvasHost.hidden = true;
      el.emptyStage.hidden = false;
      syncEmptyStageText();
      layoutStageSubwindows();
    }
  }
  renderWindowTabs();
  renderAppsSidebar();
}

function dockWindowBack(windowId) {
  if (windowId && state.openMainWindows.has(windowId) && !isWindowDetached(windowId)) {
    selectActiveWindow(windowId);
  } else {
    syncEmptyStageText();
    renderWindowTabs();
    renderAppsSidebar();
  }
}

function handlePopupClosed(windowId) {
  const popup = state.popups.get(windowId);
  if (!popup) return;
  const silent = Boolean(popup.closingSilently);
  state.popups.delete(windowId);
  if (state.popups.size === 0 && state.popupWatchTimer) {
    clearInterval(state.popupWatchTimer);
    state.popupWatchTimer = null;
  }
  if (!silent && state.openMainWindows.has(windowId)) {
    dockWindowBack(windowId);
  } else {
    syncEmptyStageText();
    renderWindowTabs();
    renderAppsSidebar();
  }
}

function focusDetachedWindow(windowId) {
  if (!windowId) return false;
  if (isWindowPoppedOut(windowId)) {
    const p = state.popups.get(windowId);
    // Re-targeting the existing named window with empty URL raises it reliably in Chrome/Edge/Safari
    // inside a user click gesture without reloading its contents.
    if (p.winName) {
      try {
        window.open("", p.winName);
      } catch {}
    }
    try {
      p.win.focus();
      p.win.postMessage({ type: "bring_to_front" }, window.location.origin);
    } catch {}
    state.client?.sendControl({ type: "focus_window", window_id: windowId });
    return true;
  }
  if (isWindowInPip(windowId)) {
    try {
      state.pipState.pipWin.focus();
    } catch {}
    state.client?.sendControl({ type: "focus_window", window_id: windowId });
    return true;
  }
  return false;
}

function resolveWindowLogicalSize(windowId, fallbackW = 1280, fallbackH = 800) {
  const info = state.windows.get(windowId);
  const dec = state.decoders.get(windowId);
  const w = info?.frameLogicalWidth || dec?.logicalWidth || info?.width || fallbackW;
  const h = info?.frameLogicalHeight || dec?.logicalHeight || info?.height || fallbackH;
  return { w, h };
}

function handleDecodedVideoFrame(windowId, frame, meta) {
  const frameLogW = meta.logicalWidth > 0 ? meta.logicalWidth : 0;
  const frameLogH = meta.logicalHeight > 0 ? meta.logicalHeight : 0;
  let winInfo = state.windows.get(windowId);

  // Auto-register any incoming primary video window EVEN IF `start_session_resp` already added `windowId`
  // to `state.openMainWindows` before `WindowTopologyUpdate` arrived! Use the exact per-frame logical size
  // (`reportedWidth / 2`) from the 23-byte VideoFrame header — NEVER divide Host pixels by local `devicePixelRatio`!
  if (!winInfo) {
    const isDesktop = windowId === FULL_DESKTOP_WINDOW_ID;
    const wasListed = state.openMainWindows.has(windowId);
    winInfo = {
      window_id: windowId,
      parent_window_id: 0,
      kind: 0,
      rel_x: 0,
      rel_y: 0,
      width: frameLogW || meta.width / 2 || 1280,
      height: frameLogH || meta.height / 2 || 800,
      frameLogicalWidth: frameLogW,
      frameLogicalHeight: frameLogH,
      title: isDesktop ? t("entireDesktop", state.lang) : `Window #${windowId}`,
      icon_png_b64: "",
      bundle_id: isDesktop ? FULL_DESKTOP_BUNDLE_ID : "",
    };
    state.windows.set(windowId, winInfo);
    state.openMainWindows.add(windowId);
    if (isDesktop) {
      registerWindowBundle(windowId, FULL_DESKTOP_BUNDLE_ID);
    }
    if (!wasListed && !resolvePendingSelect(windowId) && !state.activeWindowId) {
      selectActiveWindow(windowId);
    } else {
      renderWindowTabs();
      renderAppsSidebar();
    }
  } else if (frameLogW > 0 && frameLogH > 0) {
    const changed =
      !winInfo.frameLogicalWidth ||
      Math.abs((winInfo.width || 0) - frameLogW) > 0.5 ||
      Math.abs((winInfo.height || 0) - frameLogH) > 0.5;
    winInfo.frameLogicalWidth = frameLogW;
    winInfo.frameLogicalHeight = frameLogH;
    winInfo.width = frameLogW;
    winInfo.height = frameLogH;
    if (changed) {
      const overlay = isFloatingOverlay(winInfo);
      const pid = overlay && winInfo.parent_window_id ? winInfo.parent_window_id : windowId;
      if (pid === state.activeWindowId && !isWindowDetached(pid)) {
        layoutStageSubwindows();
      }
      if (state.popups.has(pid)) {
        sendPopupMeta(pid);
      }
    }
  }

  // Only `kind === 2` floating popovers/menus route onto their parent window;
  // `kind === 0` (primary) and `kind === 1` (secondary normal windows like QQ Mail) are independent windows!
  const isOverlay = isFloatingOverlay(winInfo);
  const parentId = isOverlay && winInfo.parent_window_id ? winInfo.parent_window_id : windowId;
  let keepFrameOpen = false;

  try {
    // Route 1: Document Picture-in-Picture window
    if (state.pipState && state.pipState.windowId === windowId && !state.pipState.pipWin.closed) {
      const { canvas, ctx } = state.pipState;
      if (canvas.width !== frame.displayWidth || canvas.height !== frame.displayHeight) {
        canvas.width = frame.displayWidth;
        canvas.height = frame.displayHeight;
      }
      ctx.drawImage(frame, 0, 0);
      state.lastPaintByWindow.set(windowId, performance.now());
      if (windowId === parentId) {
        state.lastHud = meta;
        renderHud();
      }
    }

    // Route 2: Independent OS Pop-Out Window (`popup.html`)
    const popup = state.popups.get(parentId);
    if (popup && (!popup.win || popup.win.closed)) {
      handlePopupClosed(parentId);
    } else if (popup && popup.win && !popup.win.closed) {
      // Auto-promote readiness as soon as the same-origin popup exposes its renderer
      // so we never stall even if an early `popup_ready` message raced with window.open().
      let submitFrameFn = null;
      let directDrawFn = null;
      try {
        if (typeof popup.win.__openuuSubmitFrame === "function") {
          submitFrameFn = popup.win.__openuuSubmitFrame;
        }
        if (typeof popup.win.__openuuDrawFrame === "function") {
          directDrawFn = popup.win.__openuuDrawFrame;
        }
        if ((submitFrameFn || directDrawFn) && !popup.ready) {
          popup.ready = true;
          sendPopupMeta(parentId);
          renderTelemetryBadge();
        }
      } catch {
        submitFrameFn = null;
        directDrawFn = null;
      }

      if (popup.ready) {
        let drawnDirectly = false;
        // Primary path: hand a zero-copy cloned VideoFrame to the popup so it draws & closes inside
        // the popup's OWN visible requestAnimationFrame (prevents Chromium compositor stalls when
        // the master tab is backgrounded/occluded behind the popup!).
        if (submitFrameFn && typeof frame.clone === "function") {
          let cloned = null;
          try {
            cloned = frame.clone();
            drawnDirectly = Boolean(submitFrameFn(windowId, cloned, frameLogW, frameLogH));
            cloned = null; // Ownership transferred to popup (it closes on draw or drop)
          } catch (e) {
            if (cloned) {
              try {
                cloned.close();
              } catch {}
            }
            console.warn("[OpenUU Popup] rAF submit failed, trying direct/ImageBitmap fallback:", e);
            drawnDirectly = false;
          }
        }
        if (!drawnDirectly && directDrawFn) {
          try {
            drawnDirectly = Boolean(directDrawFn(windowId, frame, frameLogW, frameLogH));
          } catch (e) {
            console.warn("[OpenUU Popup] direct draw failed, falling back to ImageBitmap:", e);
            drawnDirectly = false;
          }
        }

        if (!drawnDirectly) {
          const now = performance.now();
          // Watchdog: recover automatically if a postMessage frame ack was ever dropped
          if (popup.frameInFlight && now - (popup.frameInFlightSince || 0) > 250) {
            popup.frameInFlight = false;
          }
          if (!(windowId === parentId && popup.frameInFlight)) {
            if (windowId === parentId) {
              popup.frameInFlight = true;
              popup.frameInFlightSince = now;
            }
            keepFrameOpen = true;
            createImageBitmap(frame)
              .then((bitmap) => {
                if (popup.win && !popup.win.closed) {
                  popup.win.postMessage(
                    {
                      type: "frame",
                      targetWindowId: windowId,
                      bitmap,
                      logicalWidth: frameLogW,
                      logicalHeight: frameLogH,
                    },
                    window.location.origin,
                    [bitmap]
                  );
                } else {
                  bitmap.close();
                  if (windowId === parentId) popup.frameInFlight = false;
                }
              })
              .catch(() => {
                if (windowId === parentId) popup.frameInFlight = false;
              })
              .finally(() => {
                frame.close();
              });
          }
        }

        if (windowId === parentId) {
          state.lastHud = meta;
          renderHud();
        }
      }
    }

    // Route 3: In-Page Workbench Floating Popover / Menu Overlay (strictly `kind === 2`)
    if (isOverlay && parentId === state.activeWindowId && !isWindowDetached(parentId)) {
      const subEntry = state.stageSubCanvases.get(windowId);
      if (subEntry) {
        if (subEntry.canvas.width !== frame.displayWidth || subEntry.canvas.height !== frame.displayHeight) {
          subEntry.canvas.width = frame.displayWidth;
          subEntry.canvas.height = frame.displayHeight;
        }
        subEntry.ctx.drawImage(frame, 0, 0);
      }
    }

    // Route 4: In-Page Main Workbench Canvas (for docked normal windows `kind === 0 || kind === 1`)
    if (!isOverlay && windowId === state.activeWindowId && !isWindowDetached(windowId)) {
      el.emptyStage.hidden = true;
      el.canvasHost.hidden = false;
      if (el.stageCanvas.width !== frame.displayWidth || el.stageCanvas.height !== frame.displayHeight) {
        el.stageCanvas.width = frame.displayWidth;
        el.stageCanvas.height = frame.displayHeight;
        fitStageCanvas();
      }
      stageCtx.drawImage(frame, 0, 0);
      state.lastPaintByWindow.set(windowId, performance.now());
      state.lastHud = meta;
      renderHud();
    }
  } finally {
    if (!keepFrameOpen) {
      frame.close();
    }
  }
}

function fitStageCanvas() {
  const cw = el.stageCanvas.width;
  const ch = el.stageCanvas.height;
  if (!cw || !ch) return;
  const pad = state.windowLayoutAdaptive && IS_MOBILE_TOUCH_DEVICE ? 0 : 20;
  const vw = Math.max(200, el.viewportWrap.clientWidth - pad);
  const vh = Math.max(150, el.viewportWrap.clientHeight - pad);
  const maxScale = state.windowLayoutAdaptive && IS_MOBILE_TOUCH_DEVICE ? 4 : 1;
  const scale = Math.min(vw / cw, vh / ch, maxScale);
  el.stageCanvas.style.width = `${Math.round(cw * scale)}px`;
  el.stageCanvas.style.height = `${Math.round(ch * scale)}px`;
  layoutStageSubwindows();
  syncMobileViewportToHost(false);
}

function layoutStageSubwindows() {
  const activeId = state.activeWindowId;
  const rect = el.stageCanvas.getBoundingClientRect();
  const { w: logicalW, h: logicalH } = resolveWindowLogicalSize(activeId);
  const scaleX = logicalW > 0 ? rect.width / logicalW : 1;
  const scaleY = logicalH > 0 ? rect.height / logicalH : 1;

  const activeSubIds = new Set();
  for (const w of state.windows.values()) {
    if (isFloatingOverlay(w) && w.parent_window_id === activeId) {
      activeSubIds.add(w.window_id);
      let entry = state.stageSubCanvases.get(w.window_id);
      if (!entry) {
        const sc = document.createElement("canvas");
        sc.className = "subwindow-canvas";
        el.stageSublayer.appendChild(sc);
        entry = { canvas: sc, ctx: sc.getContext("2d"), w: w.width || 200, h: w.height || 200 };
        state.stageSubCanvases.set(w.window_id, entry);
        bindStagePointerInput(
          sc,
          () => w.window_id,
          () => resolveWindowLogicalSize(w.window_id, entry.w, entry.h),
          el.stageIme,
          false
        );
      }
      entry.w = w.frameLogicalWidth || w.width || entry.w;
      entry.h = w.frameLogicalHeight || w.height || entry.h;
      const swW = Math.round(entry.w * scaleX);
      const swH = Math.round(entry.h * scaleY);
      const left = Math.max(0, Math.min(rect.width - swW, Math.round(w.rel_x * scaleX)));
      const top = Math.max(0, Math.min(rect.height - swH, Math.round(w.rel_y * scaleY)));
      entry.canvas.style.left = `${left}px`;
      entry.canvas.style.top = `${top}px`;
      entry.canvas.style.width = `${swW}px`;
      entry.canvas.style.height = `${swH}px`;
      entry.canvas.style.zIndex = String(10 + (w.z_order || 1));
    }
  }
  for (const [id, entry] of state.stageSubCanvases.entries()) {
    if (!activeSubIds.has(id)) {
      entry.canvas.remove();
      state.stageSubCanvases.delete(id);
    }
  }
}

// ============================================================================
// Independent Pop-Out Windows (`window.open` + PWA Standalone) & Document PiP
// ============================================================================

function computeMatchedWindowSize(remoteW, remoteH, extraHeight = 0) {
  const availW = Math.max(320, (window.screen?.availWidth || 1920) - 24);
  const availH = Math.max(240, (window.screen?.availHeight || 1080) - 64);
  let targetW = Math.max(200, Math.round(remoteW || 1024));
  let targetH = Math.max(160, Math.round(remoteH || 700));
  const maxContentH = Math.max(160, availH - extraHeight);
  // Keep exact 1:1 logical match with the remote Host window; only scale proportionally if larger than local screen
  if (targetW > availW || targetH > maxContentH) {
    const scale = Math.min(availW / targetW, maxContentH / targetH);
    targetW = Math.max(200, Math.round(targetW * scale));
    targetH = Math.max(160, Math.round(targetH * scale));
  }
  return { width: targetW, height: targetH + extraHeight };
}

function resolveWindowIconB64(windowId, depth = 0) {
  if (!windowId || windowId === FULL_DESKTOP_WINDOW_ID || depth > 4) return "";
  const info = state.windows.get(windowId);
  if (info?.icon_png_b64) return info.icon_png_b64;

  const findAppIcon = (bundleId) => {
    if (!bundleId) return "";
    return state.apps.find((a) => a.bundle_id === bundleId)?.icon_png_b64 || "";
  };

  if (info?.bundle_id) {
    const icon = findAppIcon(info.bundle_id);
    if (icon) return icon;
  }

  for (const [bid, set] of state.bundleToWindowIds.entries()) {
    if (set.has(windowId)) {
      const icon = findAppIcon(bid);
      if (icon) return icon;
    }
  }

  if (info?.parent_window_id && info.parent_window_id !== windowId) {
    const parentIcon = resolveWindowIconB64(info.parent_window_id, depth + 1);
    if (parentIcon) return parentIcon;
  }

  const title = (info?.title || "").trim().toLowerCase();
  if (title) {
    for (const app of state.apps) {
      const nm = (app.name || "").trim().toLowerCase();
      if (
        nm &&
        app.icon_png_b64 &&
        (title === nm ||
          title.startsWith(`${nm} `) ||
          title.startsWith(`${nm}—`) ||
          title.startsWith(`${nm}-`) ||
          title.endsWith(`— ${nm}`) ||
          title.endsWith(`- ${nm}`))
      ) {
        return app.icon_png_b64;
      }
    }
  }
  return "";
}

function popOutWindow(windowId, opts = {}) {
  if (!windowId) return false;
  if (isWindowPoppedOut(windowId)) {
    focusDetachedWindow(windowId);
    return true;
  }

  // If currently pinned in Document PiP, silently move it to Pop-Out without docking back
  if (isWindowInPip(windowId)) {
    closePipSilently();
  }

  const initialSnapshot = captureStageSnapshot(windowId);
  const info = state.windows.get(windowId);
  const { width: w, height: h } = computeMatchedWindowSize(info?.width || 1024, info?.height || 700, 32);

  let posPart = "";
  const anchor = opts.anchorWin;
  if (anchor && !anchor.closed) {
    try {
      const availW = window.screen?.availWidth || 1920;
      const availH = window.screen?.availHeight || 1080;
      const dx = typeof info?.rel_x === "number" && Math.abs(info.rel_x) >= 12 ? Math.round(info.rel_x) : 36;
      const dy = typeof info?.rel_y === "number" && Math.abs(info.rel_y) >= 12 ? Math.round(info.rel_y) : 36;
      const left = Math.max(0, Math.min(availW - w, Math.round((anchor.screenX || 0) + dx)));
      const top = Math.max(0, Math.min(availH - h, Math.round((anchor.screenY || 0) + dy)));
      posPart = `,left=${left},top=${top}`;
    } catch {}
  }

  const winName = `openuu_win_${windowId}`;
  const url = `./popup.html?win=${encodeURIComponent(windowId)}&os=${encodeURIComponent(state.remoteOs)}`;
  const features = `popup=yes,width=${w},height=${h}${posPart}`;

  // When a child window spawns from an existing popped-out/PiP window, prefer calling `open()` from THAT
  // window so we inherit its fresh 5-second transient user activation from the user's click inside it!
  let popupWin = null;
  if (opts.openerWin && !opts.openerWin.closed) {
    try {
      if (typeof opts.openerWin.__openuuOpenChildPopup === "function") {
        popupWin = opts.openerWin.__openuuOpenChildPopup(url, winName, features);
      } else {
        popupWin = opts.openerWin.open(url, winName, features);
      }
    } catch {
      popupWin = null;
    }
  }
  if (!popupWin) {
    try {
      popupWin = window.open(url, winName, features);
    } catch {
      popupWin = null;
    }
  }

  if (!popupWin) {
    showToast(t(opts.isAutoChild ? "childPopupBlocked" : "popupBlocked", state.lang));
    return false;
  }

  state.popups.set(windowId, {
    win: popupWin,
    winName,
    ready: false,
    frameInFlight: false,
    frameInFlightSince: 0,
    closingSilently: false,
    initialSnapshot,
  });
  ensurePopupWatcher();
  // Detach from the main browser tab bar immediately so it lives exclusively in the independent window
  detachFromMainStage(windowId);
  return true;
}

function sendPopupMeta(windowId) {
  const popup = state.popups.get(windowId);
  const info = state.windows.get(windowId);
  if (!popup || !popup.win || popup.win.closed || !popup.ready) return;

  const badge = info?.bundle_id ? state.appBadges.get(info.bundle_id) || "" : "";
  const { w: logW, h: logH } = resolveWindowLogicalSize(windowId, 0, 0);
  const hasExactSize = Boolean(logW > 0 && logH > 0);
  popup.win.postMessage(
    {
      type: "meta",
      title: info?.title || `Window #${windowId}`,
      logicalWidth: logW || 1280,
      logicalHeight: logH || 800,
      hasExactSize,
      iconB64: resolveWindowIconB64(windowId),
      badgeText: badge,
    },
    window.location.origin
  );

  // Sync strictly floating MENU/POPOVER overlays (`kind === 2`) to the pop-out window
  const subs = [];
  for (const w of state.windows.values()) {
    if (isFloatingOverlay(w) && w.parent_window_id === windowId) subs.push(w);
  }
  popup.win.postMessage({ type: "subwindows", windows: subs }, window.location.origin);
}

async function openDocumentPip(windowId) {
  if (!windowId) return;
  if (!("documentPictureInPicture" in window)) {
    showToast(t("pipUnsupported", state.lang));
    return;
  }
  if (isWindowInPip(windowId)) {
    focusDetachedWindow(windowId);
    return;
  }
  try {
    // Capture current frame before detaching / switching from another PiP or popup
    const initialSnapshot = captureStageSnapshot(windowId);

    // W3C Document PiP spec restricts browsers to 1 active PiP window at a time.
    // Dock any previously pinned window cleanly back to the main tab and inform the user.
    if (state.pipState) {
      const prevWid = state.pipState.windowId;
      closePipSilently();
      if (prevWid && prevWid !== windowId && state.openMainWindows.has(prevWid)) {
        dockWindowBack(prevWid);
        showToast(t("pipSingleLimit", state.lang));
      }
    }
    // If this window was popped out in a standalone popup, close the popup silently
    if (isWindowPoppedOut(windowId)) {
      closePopupSilently(windowId);
    }

    const info = state.windows.get(windowId);
    const isFullDesktop = windowId === FULL_DESKTOP_WINDOW_ID;
    const { width: w, height: h } = computeMatchedWindowSize(info?.width || 640, info?.height || 480, 0);
    const pipWin = await window.documentPictureInPicture.requestWindow({ width: w, height: h });
    pipWin.document.title = info?.title || "OpenUU PiP";
    const style = pipWin.document.createElement("style");
    style.textContent =
      "html,body{margin:0;width:100%;height:100%;background:#000;overflow:hidden;}canvas{width:100%;height:100%;object-fit:contain;display:block;outline:none;}.ime-proxy{position:fixed;left:50%;top:50%;width:1px;height:1px;padding:0;margin:0;border:0;opacity:0;color:transparent;background:transparent;caret-color:transparent;pointer-events:none;resize:none;overflow:hidden;z-index:-1;}";
    pipWin.document.head.appendChild(style);
    const canvas = pipWin.document.createElement("canvas");
    canvas.tabIndex = -1;
    pipWin.document.body.appendChild(canvas);
    const pipIme = pipWin.document.createElement("textarea");
    pipIme.className = "ime-proxy";
    pipIme.autocomplete = "off";
    pipIme.autocapitalize = "off";
    pipIme.spellcheck = false;
    pipIme.setAttribute("autocorrect", "off");
    pipIme.setAttribute("aria-hidden", "true");
    pipWin.document.body.appendChild(pipIme);
    const ctx = canvas.getContext("2d", { alpha: false });

    const focusPipIme = (force = false) => {
      if (pipWin.closed) return;
      if (!force && !hasFineMousePointer()) return;
      if (pipWin.document.activeElement !== pipIme) {
        try {
          pipIme.focus({ preventScroll: true });
        } catch {}
      }
    };
    canvas.addEventListener("focus", () => focusPipIme(true));

    // Paint the captured stage snapshot immediately so PiP opens with 0ms blank flash
    if (initialSnapshot) {
      canvas.width = initialSnapshot.width;
      canvas.height = initialSnapshot.height;
      ctx.drawImage(initialSnapshot, 0, 0);
    }

    bindStagePointerInput(
      canvas,
      () => windowId,
      () => resolveWindowLogicalSize(windowId, 640, 480),
      pipIme
    );

    // Forward keyboard + CJK IME input & window focus while the always-on-top PiP window is focused
    const pipImeController = createImeInputController(pipIme, {
      isActive: () => Boolean(state.client && !pipWin.closed),
      onTextCommit: (text) => {
        state.client?.sendControl({ type: "text_commit", window_id: windowId, text });
        armInteractionFrameWatchdog(windowId);
      },
      onKeyTap: (keyCode) => sendRemoteKeyTap(windowId, keyCode),
    });

    const pipKeyboard = createRemoteKeyboardController({
      getWindowId: () => windowId,
      getRemoteOs: () => state.remoteOs,
      isActive: () => Boolean(state.client && !pipWin.closed),
      imeController: pipImeController,
      ensureImeFocus: () => focusPipIme(true),
      sendKey: (keyCmd) => state.client?.sendControl({ type: "key", ...keyCmd }),
      onAfterKeySent: (wid) => armInteractionFrameWatchdog(wid),
    });

    const onPipKeyDown = (e) => pipKeyboard.handleKeyDown(e);
    const onPipKeyUp = (e) => pipKeyboard.handleKeyUp(e);
    const onPipFocus = () => {
      focusPipIme(false);
      state.client?.sendControl({ type: "focus_window", window_id: windowId });
    };
    const onPipBlur = () => pipKeyboard.releaseAll();
    pipWin.addEventListener("keydown", onPipKeyDown);
    pipWin.addEventListener("keyup", onPipKeyUp);
    pipWin.addEventListener("focus", onPipFocus);
    pipWin.addEventListener("blur", onPipBlur);
    focusPipIme(false);

    // Sync Document PiP window resizes -> remote Host ResizeWindowRequest (for app windows)
    let lastPipW = Math.round(pipWin.innerWidth || w);
    let lastPipH = Math.round(pipWin.innerHeight || h);
    let lastResizeSentAt = 0;
    let resizeTimer = null;

    const sendPipResizeToHost = (rw, rh) => {
      if (isFullDesktop || !state.client || rw < 120 || rh < 80) return;
      lastResizeSentAt = performance.now();
      state.client.sendControl({
        type: "resize_window",
        window_id: windowId,
        width: rw,
        height: rh,
      });
    };

    const handlePipResize = () => {
      if (pipWin.closed || isFullDesktop) return;
      const rw = Math.round(pipWin.innerWidth || pipWin.document.documentElement.clientWidth || 0);
      const rh = Math.round(pipWin.innerHeight || pipWin.document.documentElement.clientHeight || 0);
      if (rw < 120 || rh < 80) return;
      if (Math.abs(rw - lastPipW) < 4 && Math.abs(rh - lastPipH) < 4) return;
      lastPipW = rw;
      lastPipH = rh;

      const now = performance.now();
      if (now - lastResizeSentAt >= 120) {
        sendPipResizeToHost(rw, rh);
      }
      if (resizeTimer) clearTimeout(resizeTimer);
      resizeTimer = setTimeout(() => {
        resizeTimer = null;
        sendPipResizeToHost(lastPipW, lastPipH);
      }, 180);
    };

    let pipRo = null;
    if (typeof pipWin.ResizeObserver === "function") {
      pipRo = new pipWin.ResizeObserver(() => handlePipResize());
      pipRo.observe(pipWin.document.documentElement);
    }
    pipWin.addEventListener("resize", handlePipResize);

    const cleanup = () => {
      if (resizeTimer) {
        clearTimeout(resizeTimer);
        resizeTimer = null;
      }
      pipKeyboard.releaseAll();
      pipImeController.destroy();
      try {
        pipRo?.disconnect();
      } catch {}
      try {
        pipWin.removeEventListener("resize", handlePipResize);
        pipWin.removeEventListener("keydown", onPipKeyDown);
        pipWin.removeEventListener("keyup", onPipKeyUp);
        pipWin.removeEventListener("focus", onPipFocus);
        pipWin.removeEventListener("blur", onPipBlur);
      } catch {}
    };

    const pipEntry = { windowId, pipWin, canvas, ctx, cleanup, closingSilently: false };
    state.pipState = pipEntry;
    // Remove tab from main browser workbench while pinned in PiP
    detachFromMainStage(windowId);

    pipWin.addEventListener("pagehide", () => {
      cleanup();
      const silent = Boolean(pipEntry.closingSilently);
      if (state.pipState === pipEntry) {
        state.pipState = null;
      }
      if (!silent && state.openMainWindows.has(windowId)) {
        dockWindowBack(windowId);
      } else {
        syncEmptyStageText();
        renderWindowTabs();
        renderAppsSidebar();
      }
    });
    state.client?.sendControl({ type: "request_keyframe", window_id: windowId });
  } catch (e) {
    showToast(String(e?.message || e));
  }
}

function sendRemoteShortcut(windowId, shortcut) {
  if (!state.client || !windowId) return;
  const isMac = String(state.remoteOs || "macos").toLowerCase().includes("mac");
  const primaryMod = isMac ? 8 : 2; // Cmd on macOS, Ctrl on Windows/Linux
  const map = {
    cmd_w: { keyCode: 13, mods: primaryMod },
    cmd_c: { keyCode: 8, mods: primaryMod },
    cmd_v: { keyCode: 9, mods: primaryMod },
    cmd_tab: { keyCode: 48, mods: isMac ? 8 : 4 },
    cmd_space: { keyCode: 49, mods: primaryMod },
    esc: { keyCode: 53, mods: 0 },
  };
  const spec = map[shortcut];
  if (!spec) return;
  state.client.sendControl({
    type: "key",
    window_id: windowId,
    key_code: spec.keyCode,
    is_down: true,
    is_repeat: false,
    modifiers: spec.mods,
  });
  setTimeout(() => {
    state.client?.sendControl({
      type: "key",
      window_id: windowId,
      key_code: spec.keyCode,
      is_down: false,
      is_repeat: false,
      modifiers: spec.mods,
    });
  }, 40);
}

// Listen for messages from child `popup.html` independent OS windows
window.addEventListener("message", async (ev) => {
  if (ev.origin !== window.location.origin) return;
  const msg = ev.data;
  if (!msg || typeof msg !== "object") return;
  const wid = msg.windowId;

  if (msg.type === "popup_ready") {
    const popup = state.popups.get(wid);
    if (popup) {
      popup.ready = true;
      popup.frameInFlight = false;
      popup.frameInFlightSince = 0;
      sendPopupMeta(wid);
      renderTelemetryBadge();
      // Paint captured snapshot immediately so static desktops appear at 0ms even after main tab switched away
      const snap = popup.initialSnapshot || (wid === state.activeWindowId && el.stageCanvas.width > 0 ? el.stageCanvas : null);
      if (
        snap &&
        popup.win &&
        !popup.win.closed &&
        typeof popup.win.__openuuDrawFrame === "function"
      ) {
        try {
          const { w: snapLogW, h: snapLogH } = resolveWindowLogicalSize(wid, 0, 0);
          popup.win.__openuuDrawFrame(wid, snap, snapLogW, snapLogH);
          popup.initialSnapshot = null;
        } catch {}
      }
      state.client?.sendControl({ type: "request_keyframe", window_id: wid });
    }
  } else if (msg.type === "popup_frame_ack") {
    const popup = state.popups.get(msg.targetWindowId);
    if (popup) {
      popup.frameInFlight = false;
      popup.frameInFlightSince = 0;
    }
  } else if (msg.type === "popup_need_keyframe") {
    const dec = state.decoders.get(wid);
    if (dec && dec.stalledChunksSinceOutput >= 4) {
      dec.resetAndRequestKeyframe();
    } else {
      state.client?.sendControl({ type: "request_keyframe", window_id: wid });
    }
  } else if (msg.type === "popup_control" && msg.cmd) {
    state.client?.sendControl(msg.cmd);
  } else if (msg.type === "popup_shortcut") {
    sendRemoteShortcut(wid, msg.shortcut);
  } else if (msg.type === "popup_dock_back") {
    handlePopupClosed(wid);
  } else if (msg.type === "popup_closed") {
    handlePopupClosed(wid);
  } else if (msg.type === "popup_file_drop" && msg.buffer) {
    try {
      const f = new File([msg.buffer], msg.filename || "file.bin");
      showToast(`${t("fileSending", state.lang)}${f.name}`);
      await state.client?.sendFile(wid, msg.x || 0, msg.y || 0, f);
      showToast(`${t("fileSent", state.lang)}${f.name}`);
    } catch (e) {
      showToast(String(e?.message || e));
    }
  }
});

// ============================================================================
// Sidebar Apps & Window Tabs
// ============================================================================

function registerWindowBundle(windowId, bundleId) {
  if (!windowId || !bundleId) return;
  const info = state.windows.get(windowId);
  if (info && !info.bundle_id) {
    info.bundle_id = bundleId;
  }
  let set = state.bundleToWindowIds.get(bundleId);
  if (!set) {
    set = new Set();
    state.bundleToWindowIds.set(bundleId, set);
  }
  set.add(windowId);
}

function findOpenWindowForBundle(bundleId) {
  if (!bundleId) return 0;
  if (bundleId === FULL_DESKTOP_BUNDLE_ID) {
    return state.openMainWindows.has(FULL_DESKTOP_WINDOW_ID) ? FULL_DESKTOP_WINDOW_ID : 0;
  }
  const pickPrimaryFrom = (candidates) => {
    let fallback = 0;
    for (const wid of candidates) {
      if (!state.openMainWindows.has(wid)) continue;
      const info = state.windows.get(wid);
      if (info && info.kind === 0) return wid;
      if (!fallback) fallback = wid;
    }
    return fallback;
  };
  const mapped = state.bundleToWindowIds.get(bundleId);
  if (mapped && mapped.size > 0) {
    const best = pickPrimaryFrom(mapped);
    if (best) return best;
  }
  const byBundle = [];
  for (const wid of state.openMainWindows) {
    const info = state.windows.get(wid);
    if (info && info.bundle_id === bundleId) byBundle.push(wid);
  }
  if (byBundle.length > 0) return pickPrimaryFrom(byBundle);
  // Fallback: match by app display name if Host WindowTopology omitted bundle_id
  const app = state.apps.find((a) => a.bundle_id === bundleId);
  const appName = (app?.name || "").trim().toLowerCase();
  if (appName) {
    for (const wid of state.openMainWindows) {
      if (wid === FULL_DESKTOP_WINDOW_ID) continue;
      const info = state.windows.get(wid);
      if (info && info.kind !== 0) continue;
      const title = (info?.title || "").trim().toLowerCase();
      if (title && (title === appName || title.startsWith(`${appName} `) || title.startsWith(`${appName}—`) || title.startsWith(`${appName}-`) || title.endsWith(`— ${appName}`) || title.endsWith(`- ${appName}`))) {
        registerWindowBundle(wid, bundleId);
        return wid;
      }
    }
  }
  return 0;
}

function resolvePendingSelect(candidateWindowId = 0, topologyList = null) {
  const pending = state.pendingSelect;
  if (!pending) return false;
  if (Date.now() - pending.createdAt > 12_000) {
    state.pendingSelect = null;
    return false;
  }

  let targetWid = 0;
  if (pending.bundleId === FULL_DESKTOP_BUNDLE_ID) {
    if (candidateWindowId === FULL_DESKTOP_WINDOW_ID || state.openMainWindows.has(FULL_DESKTOP_WINDOW_ID)) {
      targetWid = FULL_DESKTOP_WINDOW_ID;
    }
  } else if (candidateWindowId && state.openMainWindows.has(candidateWindowId) && !pending.knownIds.has(candidateWindowId)) {
    targetWid = candidateWindowId;
  } else if (Array.isArray(topologyList)) {
    // Pick newly opened normal windows (`kind !== 2`), preferring `kind === 0` primary window first
    const newlyOpened = topologyList.filter(
      (w) => w.kind !== 2 && !pending.knownIds.has(w.window_id)
    );
    if (newlyOpened.length > 0) {
      const primary = newlyOpened.find((w) => w.kind === 0) || newlyOpened[0];
      registerWindowBundle(primary.window_id, pending.bundleId);
      targetWid = primary.window_id;
    }
  } else if (candidateWindowId && state.openMainWindows.has(candidateWindowId)) {
    targetWid = candidateWindowId;
  }

  if (!targetWid) return false;

  registerWindowBundle(targetWid, pending.bundleId);
  state.pendingSelect = null;
  if (pending.popOut) {
    popOutWindow(targetWid);
  } else {
    selectActiveWindow(targetWid);
  }
  return true;
}

function renderAppsSidebar() {
  el.appList.innerHTML = "";

  // Full Desktop Entry (always pinned at top)
  const deskRow = document.createElement("div");
  const deskOpen = state.openMainWindows.has(FULL_DESKTOP_WINDOW_ID);
  const deskPopped = isWindowPoppedOut(FULL_DESKTOP_WINDOW_ID);
  const deskPip = isWindowInPip(FULL_DESKTOP_WINDOW_ID);
  const deskDetached = deskPopped || deskPip;
  deskRow.className = `app-row ${state.activeWindowId === FULL_DESKTOP_WINDOW_ID && !deskDetached ? "active" : ""} ${deskOpen ? "opened" : ""} ${deskDetached ? "detached" : ""}`;
  const deskIconWrap = document.createElement("div");
  deskIconWrap.className = "app-icon-wrap app-icon-glyph";
  deskIconWrap.innerHTML = icon("monitor");
  const deskInfo = document.createElement("div");
  deskInfo.className = "app-info";
  const deskName = document.createElement("div");
  deskName.className = "app-name";
  deskName.textContent = t("entireDesktop", state.lang);
  const deskSubEl = document.createElement("div");
  deskSubEl.className = "app-sub";
  if (deskDetached) {
    deskSubEl.innerHTML = icon(deskPopped ? "popout" : "pip", "ico-xs");
    deskSubEl.append(t(deskPopped ? "poppedOutTag" : "pipActiveTag", state.lang));
  } else {
    deskSubEl.textContent = state.remoteName || "Host";
  }
  deskInfo.append(deskName, deskSubEl);
  deskRow.append(deskIconWrap, deskInfo);
  const deskPop = document.createElement("button");
  deskPop.type = "button";
  deskPop.className = "icon-btn app-popout-btn";
  deskPop.title = t("popOutWindow", state.lang);
  deskPop.setAttribute("aria-label", deskPop.title);
  deskPop.innerHTML = icon("popout");
  deskPop.addEventListener("click", (e) => {
    e.stopPropagation();
    openRemoteApp(FULL_DESKTOP_BUNDLE_ID, 0, true);
  });
  deskRow.appendChild(deskPop);
  deskRow.addEventListener("click", () => openRemoteApp(FULL_DESKTOP_BUNDLE_ID, 0, false));
  el.appList.appendChild(deskRow);

  for (const app of state.apps) {
    const existingWid = findOpenWindowForBundle(app.bundle_id);
    const popped = isWindowPoppedOut(existingWid);
    const inPip = isWindowInPip(existingWid);
    const detached = popped || inPip;
    const isActiveApp = existingWid !== 0 && existingWid === state.activeWindowId && !detached;
    const row = document.createElement("div");
    row.className = `app-row ${isActiveApp ? "active" : ""} ${existingWid ? "opened" : ""} ${detached ? "detached" : ""}`;
    const iconWrap = document.createElement("div");
    iconWrap.className = "app-icon-wrap";
    if (app.icon_png_b64) {
      const img = document.createElement("img");
      img.src = `data:image/png;base64,${app.icon_png_b64}`;
      img.alt = "";
      iconWrap.appendChild(img);
    } else {
      iconWrap.classList.add("app-icon-glyph");
      iconWrap.innerHTML = icon("window");
    }
    const badge = state.appBadges.get(app.bundle_id);
    if (badge) {
      const b = document.createElement("span");
      b.className = "app-badge";
      b.textContent = badge;
      iconWrap.appendChild(b);
    }

    const info = document.createElement("div");
    info.className = "app-info";
    const nm = document.createElement("div");
    nm.className = "app-name";
    nm.textContent = app.name || app.bundle_id;
    const sub = document.createElement("div");
    sub.className = "app-sub";
    if (detached) {
      sub.innerHTML = icon(popped ? "popout" : "pip", "ico-xs");
      sub.append(t(popped ? "poppedOutTag" : "pipActiveTag", state.lang));
    } else if (app.is_installed_only) {
      sub.textContent = t("installedTag", state.lang);
    } else {
      sub.textContent = `${app.window_count || 1} win`;
    }
    info.append(nm, sub);

    const popBtn = document.createElement("button");
    popBtn.type = "button";
    popBtn.className = "icon-btn app-popout-btn";
    popBtn.title = t("popOutWindow", state.lang);
    popBtn.setAttribute("aria-label", popBtn.title);
    popBtn.innerHTML = icon("popout");
    popBtn.addEventListener("click", (e) => {
      e.stopPropagation();
      openRemoteApp(app.bundle_id, 0, true);
    });

    row.append(iconWrap, info, popBtn);
    row.addEventListener("click", () => openRemoteApp(app.bundle_id, 0, false));
    el.appList.appendChild(row);
  }
}

function openRemoteApp(bundleId, windowId = 0, popOut = false) {
  if (!state.client) return;
  const existingWid = findOpenWindowForBundle(bundleId);
  if (existingWid) {
    // If already detached in an independent popup window, bring that popup directly to the front!
    if (isWindowPoppedOut(existingWid)) {
      focusDetachedWindow(existingWid);
      return;
    }
    // If already pinned in Document PiP: either pop out into standalone window (↗) or focus PiP directly
    if (isWindowInPip(existingWid)) {
      if (popOut) {
        popOutWindow(existingWid);
      } else {
        focusDetachedWindow(existingWid);
      }
      return;
    }
    if (popOut) {
      // Preserves user gesture when opening independent popup window
      popOutWindow(existingWid);
      return;
    }
    // Docked app tab is already open: switch straight to it
    selectActiveWindow(existingWid);
    return;
  }

  state.pendingSelect = {
    bundleId,
    knownIds: new Set(state.openMainWindows),
    popOut,
    createdAt: Date.now(),
  };
  state.client.sendControl({
    type: "start_session",
    bundle_id: bundleId,
    window_id: windowId,
    max_fps: 60,
    codec: state.hevcSupported ? 2 : 1,
  });
}

function selectActiveWindow(windowId) {
  if (windowId && isWindowDetached(windowId)) {
    focusDetachedWindow(windowId);
    return;
  }
  const switched = state.activeWindowId !== windowId;
  if (switched) {
    stageKeyboard?.releaseAll();
  }
  state.activeWindowId = windowId;
  renderWindowTabs();
  renderAppsSidebar();
  if (windowId) {
    el.emptyStage.hidden = true;
    el.canvasHost.hidden = false;
    if (switched && el.stageCanvas.width > 0 && el.stageCanvas.height > 0) {
      stageCtx.fillStyle = "#000";
      stageCtx.fillRect(0, 0, el.stageCanvas.width, el.stageCanvas.height);
    }
    state.client?.sendControl({ type: "focus_window", window_id: windowId });
    syncMobileViewportToHost(true);
    state.client?.sendControl({ type: "request_keyframe", window_id: windowId });
    layoutStageSubwindows();
    focusStageIme();
  } else {
    el.canvasHost.hidden = true;
    el.emptyStage.hidden = false;
    syncEmptyStageText();
  }
}

function removeWindowLocally(windowId, notifyHost = false) {
  const closedInfo = state.windows.get(windowId);
  state.openMainWindows.delete(windowId);
  state.seenInTopology.delete(windowId);
  state.windows.delete(windowId);
  for (const set of state.bundleToWindowIds.values()) {
    set.delete(windowId);
  }
  closePopupSilently(windowId);
  if (state.pipState && state.pipState.windowId === windowId) {
    closePipSilently();
  }
  const dec = state.decoders.get(windowId);
  if (dec) {
    dec.close();
    state.decoders.delete(windowId);
  }
  if (notifyHost) {
    state.client?.sendControl({ type: "stop_session", window_id: windowId });
  }

  if (state.activeWindowId === windowId) {
    const parentId = closedInfo?.parent_window_id || 0;
    const next =
      (parentId && state.openMainWindows.has(parentId) && !isWindowDetached(parentId) ? parentId : 0) ||
      getDockedMainWindows()[0] ||
      0;
    selectActiveWindow(next);
  } else {
    syncEmptyStageText();
    renderWindowTabs();
    renderAppsSidebar();
  }
}

function closeRemoteWindow(windowId) {
  removeWindowLocally(windowId, true);
}

function renderWindowTabs() {
  el.winTabsList.innerHTML = "";
  // Detached windows (popped out or in PiP) are hidden from the main browser tab bar until closed/docked back
  const ids = getDockedMainWindows();
  el.winStageActions.hidden = !state.activeWindowId || isWindowDetached(state.activeWindowId);

  for (const wid of ids) {
    const info = state.windows.get(wid);
    const tab = document.createElement("div");
    tab.className = `win-tab ${wid === state.activeWindowId ? "active" : ""}`;

    const iconB64 = resolveWindowIconB64(wid);
    if (iconB64) {
      const iconImg = document.createElement("img");
      iconImg.className = "win-tab-icon";
      iconImg.src = `data:image/png;base64,${iconB64}`;
      iconImg.alt = "";
      tab.appendChild(iconImg);
    } else {
      const iconSpan = document.createElement("span");
      iconSpan.className = "win-tab-icon-glyph";
      iconSpan.innerHTML = icon(wid === FULL_DESKTOP_WINDOW_ID ? "monitor" : "window");
      tab.appendChild(iconSpan);
    }

    const title = document.createElement("span");
    title.className = "win-tab-title";
    title.textContent = info?.title || `Window #${wid}`;

    const closeBtn = document.createElement("button");
    closeBtn.type = "button";
    closeBtn.className = "win-tab-close";
    closeBtn.title = t("closeRemoteWin", state.lang);
    closeBtn.setAttribute("aria-label", closeBtn.title);
    closeBtn.innerHTML = icon("close");
    closeBtn.addEventListener("click", (e) => {
      e.stopPropagation();
      closeRemoteWindow(wid);
    });

    tab.addEventListener("click", () => {
      selectActiveWindow(wid);
    });

    tab.append(title, closeBtn);
    el.winTabsList.appendChild(tab);
  }
}

// ============================================================================
// Incoming Control Event Handler
// ============================================================================

function cssCursorFromUpdate(c) {
  if (c.kind === "custom" && c.png_b64) {
    const hx = Math.round(c.hotspot_x || 0);
    const hy = Math.round(c.hotspot_y || 0);
    return `url(data:image/png;base64,${c.png_b64}) ${hx} ${hy}, auto`;
  }
  const map = {
    arrow: "default",
    ibeam: "text",
    pointing_hand: "pointer",
    resize_lr: "ew-resize",
    resize_ud: "ns-resize",
    open_hand: "grab",
    closed_hand: "grabbing",
    crosshair: "crosshair",
  };
  return map[c.kind] || "default";
}

function handleControlEvent(evt) {
  switch (evt.type) {
    case "list_apps_resp": {
      state.apps = evt.apps || [];
      renderAppsSidebar();
      renderWindowTabs();
      for (const wid of state.popups.keys()) {
        sendPopupMeta(wid);
      }
      break;
    }
    case "start_session_resp": {
      if (!evt.ok) {
        showToast(evt.error || "Failed to open remote window");
        state.pendingSelect = null;
        return;
      }
      if (evt.primary_window_id) {
        state.openMainWindows.add(evt.primary_window_id);
        if (!resolvePendingSelect(evt.primary_window_id)) {
          selectActiveWindow(evt.primary_window_id);
        }
      }
      break;
    }
    case "window_topology": {
      const list = evt.windows || [];
      const seen = new Set();
      const newlyAddedNormalIds = [];
      let firstDockedId = 0;

      for (const w of list) {
        seen.add(w.window_id);
        const prev = state.windows.get(w.window_id);
        const merged = { ...(prev || {}), ...w };
        // Preserve the frame-locked logical dimensions of the currently painted VideoFrame if one has already
        // been decoded (`reportedWidth / 2`), so asynchronous topology polls never desync click coordinates mid-resize.
        if (prev?.frameLogicalWidth > 0 && prev?.frameLogicalHeight > 0) {
          merged.width = prev.frameLogicalWidth;
          merged.height = prev.frameLogicalHeight;
        }
        if (w.window_id === FULL_DESKTOP_WINDOW_ID) {
          merged.bundle_id = FULL_DESKTOP_BUNDLE_ID;
        }
        state.windows.set(w.window_id, merged);
        // Both `kind === 0` (primary window) AND `kind === 1` (secondary normal window, e.g. QQ Mail /
        // WeChat image viewer / separate chat window) are independent top-level tabs — ONLY `kind === 2`
        // is a floating menu/popover overlay drawn inside its parent window!
        if (w.kind !== 2) {
          const wasOpen = state.openMainWindows.has(w.window_id);
          state.openMainWindows.add(w.window_id);
          state.seenInTopology.add(w.window_id);
          if (!wasOpen) newlyAddedNormalIds.push(w.window_id);
          if (!firstDockedId && !isWindowDetached(w.window_id)) firstDockedId = w.window_id;
          if (merged.bundle_id && w.kind === 0) registerWindowBundle(w.window_id, merged.bundle_id);
        }
      }

      // Remove stale overlays (`kind === 2`) and normal windows closed on the remote Host
      for (const [wid, info] of Array.from(state.windows.entries())) {
        if (!seen.has(wid)) {
          if (isFloatingOverlay(info)) {
            state.windows.delete(wid);
            const dec = state.decoders.get(wid);
            if (dec) {
              dec.close();
              state.decoders.delete(wid);
            }
          } else if (state.seenInTopology.has(wid)) {
            removeWindowLocally(wid, false);
          }
        }
      }

      // Auto-switch to a window opened via sidebar click OR a newly opened secondary normal window (e.g. QQ Mail!)
      const switched = resolvePendingSelect(0, list);
      if (!switched && newlyAddedNormalIds.length > 0) {
        let fallbackToTab = 0;
        for (const newWid of newlyAddedNormalIds) {
          if (isWindowDetached(newWid)) continue;
          const newInfo = state.windows.get(newWid);
          const parentId = newInfo?.parent_window_id || 0;
          // If the parent window is already detached in an independent Pop-Out or PiP window,
          // spawn this child window as a new independent Pop-Out window too!
          if (parentId && isWindowPoppedOut(parentId)) {
            const parentPopup = state.popups.get(parentId);
            const opened = popOutWindow(newWid, {
              openerWin: parentPopup?.win,
              anchorWin: parentPopup?.win,
              isAutoChild: true,
            });
            if (!opened && !fallbackToTab) fallbackToTab = newWid;
          } else if (parentId && isWindowInPip(parentId)) {
            const opened = popOutWindow(newWid, {
              openerWin: state.pipState?.pipWin,
              anchorWin: state.pipState?.pipWin,
              isAutoChild: true,
            });
            if (!opened && !fallbackToTab) fallbackToTab = newWid;
          } else if (!fallbackToTab) {
            fallbackToTab = newWid;
          }
        }
        if (fallbackToTab) {
          selectActiveWindow(fallbackToTab);
        } else {
          syncEmptyStageText();
          renderWindowTabs();
          renderAppsSidebar();
        }
      } else if (!switched && !state.activeWindowId && firstDockedId) {
        selectActiveWindow(firstDockedId);
      } else {
        syncEmptyStageText();
        renderWindowTabs();
        renderAppsSidebar();
      }
      layoutStageSubwindows();
      for (const wid of state.popups.keys()) {
        sendPopupMeta(wid);
      }
      break;
    }
    case "cursor": {
      const css = cssCursorFromUpdate(evt);
      el.stageCanvas.style.cursor = css;
      for (const [, p] of state.popups.entries()) {
        if (p.win && !p.win.closed && p.ready) {
          p.win.postMessage({ type: "cursor", cssCursor: css }, window.location.origin);
        }
      }
      break;
    }
    case "badge_update": {
      if (evt.app_bundle_id) {
        if (evt.badge_text) state.appBadges.set(evt.app_bundle_id, evt.badge_text);
        else state.appBadges.delete(evt.app_bundle_id);
        renderAppsSidebar();
        // Update PWA OS badge count
        if (typeof navigator.setAppBadge === "function") {
          let total = 0;
          for (const v of state.appBadges.values()) total += parseInt(v, 10) || 1;
          if (total > 0) navigator.setAppBadge(total).catch(() => {});
          else navigator.clearAppBadge?.().catch(() => {});
        }
        for (const wid of state.popups.keys()) sendPopupMeta(wid);
      }
      break;
    }
    case "notification": {
      const msg = [evt.title, evt.subtitle, evt.body].filter(Boolean).join(" — ");
      if ("Notification" in window && Notification.permission === "granted") {
        const n = new Notification(evt.title || state.remoteName || "OpenUU", {
          body: [evt.subtitle, evt.body].filter(Boolean).join("\n"),
          icon: "/assets/logo-192.png",
        });
        n.onclick = () => {
          window.focus();
          for (const [wid, p] of state.popups.entries()) {
            const info = state.windows.get(wid);
            if (info && info.bundle_id === evt.app_bundle_id && p.win && !p.win.closed) {
              p.win.focus();
              break;
            }
          }
        };
      } else if (msg) {
        showToast(msg);
      }
      break;
    }
    case "clipboard_sync": {
      if (evt.clip_kind === 0 && evt.text) {
        navigator.clipboard?.writeText(evt.text).catch(() => {});
        showToast(`${t("clipboardReceived", state.lang)}: ${evt.text.slice(0, 40)}`);
      }
      break;
    }
    default:
      break;
  }
}

// ============================================================================
// In-Page Stage Input (Mouse, Scroll, Keyboard, IME, Drag-Drop)
// ============================================================================

function getCanvasPoint(ev, targetCanvas, logicalW, logicalH, useContain = true) {
  const rect = targetCanvas.getBoundingClientRect();
  if (rect.width <= 0 || rect.height <= 0) return { x: 0, y: 0 };
  let drawLeft = rect.left;
  let drawTop = rect.top;
  let drawW = rect.width;
  let drawH = rect.height;
  // Respect `object-fit: contain` letterboxing on `.remote-canvas` (main stage & Document PiP);
  // `.subwindow-canvas` popovers stretch 1:1 to `rect.width x rect.height` (`useContain === false`).
  const cw = targetCanvas.width;
  const ch = targetCanvas.height;
  if (useContain && cw > 0 && ch > 0) {
    const scale = Math.min(rect.width / cw, rect.height / ch);
    drawW = cw * scale;
    drawH = ch * scale;
    drawLeft = rect.left + (rect.width - drawW) / 2;
    drawTop = rect.top + (rect.height - drawH) / 2;
  }
  const rx = Math.max(0, Math.min(1, (ev.clientX - drawLeft) / drawW));
  const ry = Math.max(0, Math.min(1, (ev.clientY - drawTop) / drawH));
  return { x: rx * logicalW, y: ry * logicalH };
}

function bindStagePointerInput(
  canvasEl,
  getWinId,
  getSize,
  focusTarget = el.stageIme,
  useContain = true
) {
  const mapPoint = (e, w, h) => getCanvasPoint(e, canvasEl, w, h, useContain);
  canvasEl.style.touchAction = "none";
  canvasEl.addEventListener("contextmenu", (e) => e.preventDefault());

  // Snug-style single-finger inertial scroll + long-press drag state for mobile touch pointers
  let touchPointerId = null;
  let touchStartClient = { x: 0, y: 0 };
  let touchLastClient = { x: 0, y: 0 };
  let touchDownAt = 0;
  let touchModeActive = "none"; // "pending" | "scroll" | "drag"
  let touchLongPressTimer = null;
  let touchScrollAnchor = { x: 0, y: 0 };
  let touchScrollSamples = [];
  let touchMomentumRaf = 0;
  let touchMomentumVel = { x: 0, y: 0 };
  let touchMomentumLastTs = 0;
  let touchMomentumFirst = false;
  let touchMomentumWinId = 0;
  let touchBrakedMomentum = false;
  let lastTouchTapAt = 0;
  let lastTouchTapClient = { x: 0, y: 0 };

  const stopTouchMomentum = (emitEnd) => {
    const wasRunning = touchMomentumRaf !== 0;
    if (touchMomentumRaf) {
      cancelAnimationFrame(touchMomentumRaf);
      touchMomentumRaf = 0;
    }
    if (wasRunning && emitEnd && touchMomentumWinId && state.client) {
      state.client.sendControl({
        type: "scroll",
        window_id: touchMomentumWinId,
        x: touchScrollAnchor.x,
        y: touchScrollAnchor.y,
        delta_x: 0,
        delta_y: 0,
        is_continuous: true,
        modifiers: 0,
        scroll_phase: 0,
        momentum_phase: 3,
      });
    }
    return wasRunning;
  };

  const clearTouchLongPress = () => {
    if (touchLongPressTimer) {
      clearTimeout(touchLongPressTimer);
      touchLongPressTimer = null;
    }
  };

  const shouldUseTouchFitGestures = (e) =>
    e.pointerType === "touch" &&
    state.touchFitMode &&
    String(state.remoteOs || "").toLowerCase() !== "android";

  const mapTouchDeltaToRemote = (dxCss, dyCss, w, h) => {
    const rect = canvasEl.getBoundingClientRect();
    const scaleX = w / Math.max(rect.width, 1);
    const scaleY = h / Math.max(rect.height, 1);
    return { dx: dxCss * scaleX, dy: dyCss * scaleY };
  };

  const startTouchMomentum = (wid) => {
    const now = performance.now();
    const last = touchScrollSamples[touchScrollSamples.length - 1];
    if (!last || now - last.t > 68) {
      touchScrollSamples = [];
      return;
    }
    const recent = touchScrollSamples.filter((s) => now - s.t <= 105);
    touchScrollSamples = [];
    if (recent.length === 0) return;
    const spanSec = Math.max(now - recent[0].t, 16) / 1000;
    let vx = recent.reduce((acc, s) => acc + s.dx, 0) / spanSec;
    let vy = recent.reduce((acc, s) => acc + s.dy, 0) / spanSec;
    if (Math.abs(vy) > Math.abs(vx) * 2.6) vx = 0;
    else if (Math.abs(vx) > Math.abs(vy) * 2.6) vy = 0;
    const speed = Math.hypot(vx, vy);
    if (speed < 175) return;
    if (speed > 4200) {
      const r = 4200 / speed;
      vx *= r;
      vy *= r;
    }

    stopTouchMomentum(false);
    touchMomentumVel = { x: vx, y: vy };
    touchMomentumLastTs = 0;
    touchMomentumFirst = true;
    touchMomentumWinId = wid;

    const tick = (ts) => {
      if (!state.client || !state.touchFitMode) {
        stopTouchMomentum(false);
        return;
      }
      const dt = touchMomentumLastTs <= 0 ? 1 / 60 : Math.min(Math.max((ts - touchMomentumLastTs) / 1000, 1 / 240), 0.05);
      touchMomentumLastTs = ts;
      const decay = Math.pow(0.95, dt * 60);
      touchMomentumVel.x *= decay;
      touchMomentumVel.y *= decay;
      if (Math.hypot(touchMomentumVel.x, touchMomentumVel.y) < 26) {
        stopTouchMomentum(true);
        return;
      }
      const phase = touchMomentumFirst ? 1 : 2;
      touchMomentumFirst = false;
      state.client.sendControl({
        type: "scroll",
        window_id: wid,
        x: touchScrollAnchor.x,
        y: touchScrollAnchor.y,
        delta_x: touchMomentumVel.x * dt,
        delta_y: touchMomentumVel.y * dt,
        is_continuous: true,
        modifiers: 0,
        scroll_phase: 0,
        momentum_phase: phase,
      });
      touchMomentumRaf = requestAnimationFrame(tick);
    };
    touchMomentumRaf = requestAnimationFrame(tick);
  };

  canvasEl.addEventListener("pointerdown", (e) => {
    const wid = getWinId();
    if (!wid || !state.client) return;
    e.preventDefault();
    canvasEl.setPointerCapture?.(e.pointerId);

    if (shouldUseTouchFitGestures(e)) {
      if (touchPointerId !== null) return;
      touchBrakedMomentum = stopTouchMomentum(true);
      touchPointerId = e.pointerId;
      touchStartClient = { x: e.clientX, y: e.clientY };
      touchLastClient = { x: e.clientX, y: e.clientY };
      touchDownAt = performance.now();
      touchModeActive = "pending";
      touchScrollSamples = [];
      const { w, h } = getSize();
      touchScrollAnchor = mapPoint(e, w, h);

      clearTouchLongPress();
      touchLongPressTimer = setTimeout(() => {
        touchLongPressTimer = null;
        if (touchPointerId === e.pointerId && touchModeActive === "pending" && state.client) {
          navigator.vibrate?.(12);
          touchModeActive = "long_armed";
        }
      }, 320);
      return;
    }

    moveImeProxyToPoint(
      focusTarget,
      e.clientX,
      e.clientY,
      canvasEl.ownerDocument?.defaultView || window
    );
    const keepMobileBarFocused =
      e.pointerType === "touch" &&
      focusTarget === el.stageIme &&
      el.mobileInputBar &&
      !el.mobileInputBar.hidden;
    if (!keepMobileBarFocused) {
      focusTarget?.focus({ preventScroll: true });
    }
    const { w, h } = getSize();
    const pt = mapPoint(e, w, h);
    const btn = e.button === 2 ? 1 : e.button === 1 ? 2 : 0;
    state.isDragging = true;
    state.dragButton = btn;
    state.client.sendControl({
      type: "mouse",
      window_id: wid,
      x: pt.x,
      y: pt.y,
      event_type: 1,
      button: btn,
      click_count: e.detail || 1,
      modifiers: buildModifierMask(e, state.remoteOs),
    });
    armInteractionFrameWatchdog(wid);
  });

  canvasEl.addEventListener("pointermove", (e) => {
    const wid = getWinId();
    if (!wid || !state.client) return;

    if (touchPointerId === e.pointerId) {
      const { w, h } = getSize();
      const dxTotal = e.clientX - touchStartClient.x;
      const dyTotal = e.clientY - touchStartClient.y;
      const dist = Math.hypot(dxTotal, dyTotal);
      const stepDx = e.clientX - touchLastClient.x;
      const stepDy = e.clientY - touchLastClient.y;
      touchLastClient = { x: e.clientX, y: e.clientY };

      if (touchModeActive === "pending" && dist > 9) {
        clearTouchLongPress();
        touchModeActive = "scroll";
        const mapped = mapTouchDeltaToRemote(dxTotal, dyTotal, w, h);
        touchScrollSamples.push({ t: performance.now(), dx: mapped.dx, dy: mapped.dy });
        state.client.sendControl({
          type: "mouse",
          window_id: wid,
          x: touchScrollAnchor.x,
          y: touchScrollAnchor.y,
          event_type: 0,
          button: 0,
          click_count: 0,
          modifiers: 0,
        });
        state.client.sendControl({
          type: "scroll",
          window_id: wid,
          x: touchScrollAnchor.x,
          y: touchScrollAnchor.y,
          delta_x: mapped.dx,
          delta_y: mapped.dy,
          is_continuous: true,
          modifiers: 0,
          scroll_phase: 1,
          momentum_phase: 0,
        });
        armInteractionFrameWatchdog(wid);
        return;
      }

      if (touchModeActive === "long_armed" && dist > 6) {
        touchModeActive = "drag";
        const pt = mapPoint(e, w, h);
        state.client.sendControl({
          type: "mouse",
          window_id: wid,
          x: touchScrollAnchor.x,
          y: touchScrollAnchor.y,
          event_type: 1,
          button: 0,
          click_count: 1,
          modifiers: 0,
        });
        state.client.sendControl({
          type: "mouse",
          window_id: wid,
          x: pt.x,
          y: pt.y,
          event_type: 3,
          button: 0,
          click_count: 1,
          modifiers: 0,
        });
        return;
      }

      if (touchModeActive === "scroll") {
        const mapped = mapTouchDeltaToRemote(stepDx, stepDy, w, h);
        const now = performance.now();
        touchScrollSamples.push({ t: now, dx: mapped.dx, dy: mapped.dy });
        if (touchScrollSamples.length > 8) {
          touchScrollSamples = touchScrollSamples.filter((s) => now - s.t <= 120);
        }
        state.client.sendControl({
          type: "scroll",
          window_id: wid,
          x: touchScrollAnchor.x,
          y: touchScrollAnchor.y,
          delta_x: mapped.dx,
          delta_y: mapped.dy,
          is_continuous: true,
          modifiers: 0,
          scroll_phase: 2,
          momentum_phase: 0,
        });
        return;
      }

      if (touchModeActive === "drag") {
        const pt = mapPoint(e, w, h);
        state.client.sendControl({
          type: "mouse",
          window_id: wid,
          x: pt.x,
          y: pt.y,
          event_type: 3,
          button: 0,
          click_count: 1,
          modifiers: 0,
        });
      }
      return;
    }

    const { w, h } = getSize();
    const pt = mapPoint(e, w, h);
    state.client.sendControl({
      type: "mouse",
      window_id: wid,
      x: pt.x,
      y: pt.y,
      event_type: state.isDragging ? 3 : 0,
      button: state.isDragging ? state.dragButton : 0,
      click_count: 0,
      modifiers: buildModifierMask(e, state.remoteOs),
    });
  });

  const endDrag = (e) => {
    if (touchPointerId === e.pointerId) {
      clearTouchLongPress();
      const wid = getWinId();
      const prevMode = touchModeActive;
      const heldMs = performance.now() - touchDownAt;
      touchPointerId = null;
      touchModeActive = "none";
      if (!wid || !state.client) return;

      const { w, h } = getSize();
      const pt = mapPoint(e, w, h);
      if (prevMode === "scroll") {
        state.client.sendControl({
          type: "scroll",
          window_id: wid,
          x: touchScrollAnchor.x,
          y: touchScrollAnchor.y,
          delta_x: 0,
          delta_y: 0,
          is_continuous: true,
          modifiers: 0,
          scroll_phase: 4,
          momentum_phase: 0,
        });
        if (e.type === "pointerup") {
          startTouchMomentum(wid);
        }
      } else if (prevMode === "drag") {
        state.client.sendControl({
          type: "mouse",
          window_id: wid,
          x: pt.x,
          y: pt.y,
          event_type: 2,
          button: 0,
          click_count: 1,
          modifiers: 0,
        });
      } else if (e.type === "pointerup") {
        if (prevMode === "long_armed" || heldMs >= 380) {
          state.client.sendControl({ type: "mouse", window_id: wid, x: pt.x, y: pt.y, event_type: 0, button: 1, click_count: 0, modifiers: 0 });
          state.client.sendControl({ type: "mouse", window_id: wid, x: pt.x, y: pt.y, event_type: 1, button: 1, click_count: 1, modifiers: 0 });
          state.client.sendControl({ type: "mouse", window_id: wid, x: pt.x, y: pt.y, event_type: 2, button: 1, click_count: 1, modifiers: 0 });
          lastTouchTapAt = 0;
        } else if (!touchBrakedMomentum) {
          const now = performance.now();
          const isDbl = now - lastTouchTapAt <= 320 && Math.hypot(e.clientX - lastTouchTapClient.x, e.clientY - lastTouchTapClient.y) <= 38;
          const clicks = isDbl ? 2 : 1;
          lastTouchTapAt = isDbl ? 0 : now;
          lastTouchTapClient = { x: e.clientX, y: e.clientY };
          state.client.sendControl({ type: "mouse", window_id: wid, x: pt.x, y: pt.y, event_type: 0, button: 0, click_count: 0, modifiers: 0 });
          state.client.sendControl({ type: "mouse", window_id: wid, x: pt.x, y: pt.y, event_type: 1, button: 0, click_count: clicks, modifiers: 0 });
          state.client.sendControl({ type: "mouse", window_id: wid, x: pt.x, y: pt.y, event_type: 2, button: 0, click_count: clicks, modifiers: 0 });
        }
        // Release focus from any toolbar <select>/<button> on touch tap so attached physical keyboards (2-in-1 / iPad) can type immediately
        const activeTag = document.activeElement?.tagName;
        if (activeTag === "SELECT" || activeTag === "BUTTON") {
          document.activeElement.blur?.();
        }
        if (hasFineMousePointer()) {
          moveImeProxyToPoint(focusTarget, e.clientX, e.clientY, canvasEl.ownerDocument?.defaultView || window);
          focusTarget?.focus({ preventScroll: true });
        }
        touchBrakedMomentum = false;
        armInteractionFrameWatchdog(wid);
      }
      return;
    }

    if (!state.isDragging) return;
    state.isDragging = false;
    const wid = getWinId();
    if (!wid || !state.client) return;
    const { w, h } = getSize();
    const pt = mapPoint(e, w, h);
    const btn = e.button === 2 ? 1 : e.button === 1 ? 2 : state.dragButton;
    state.client.sendControl({
      type: "mouse",
      window_id: wid,
      x: pt.x,
      y: pt.y,
      event_type: 2,
      button: btn,
      click_count: 1,
      modifiers: buildModifierMask(e, state.remoteOs),
    });
  };
  canvasEl.addEventListener("pointerup", endDrag);
  canvasEl.addEventListener("pointercancel", endDrag);

  canvasEl.addEventListener(
    "wheel",
    (e) => {
      const wid = getWinId();
      if (!wid || !state.client) return;
      e.preventDefault();
      const { w, h } = getSize();
      const pt = getCanvasPoint(e, canvasEl, w, h);
      state.client.sendControl({
        type: "scroll",
        window_id: wid,
        x: pt.x,
        y: pt.y,
        delta_x: -e.deltaX,
        delta_y: -e.deltaY,
        is_continuous: e.deltaMode === 0,
        modifiers: buildModifierMask(e, state.remoteOs),
      });
      armInteractionFrameWatchdog(wid);
    },
    { passive: false }
  );
}

bindStagePointerInput(
  el.stageCanvas,
  () => state.activeWindowId,
  () => resolveWindowLogicalSize(state.activeWindowId)
);

// Keyboard + IME on main workbench
function sendRemoteKeyTap(windowId, keyCode, modifiers = 0) {
  if (!state.client || !windowId) return;
  state.client.sendControl({
    type: "key",
    window_id: windowId,
    key_code: keyCode,
    is_down: true,
    is_repeat: false,
    modifiers,
  });
  setTimeout(() => {
    state.client?.sendControl({
      type: "key",
      window_id: windowId,
      key_code: keyCode,
      is_down: false,
      is_repeat: false,
      modifiers,
    });
  }, 25);
  armInteractionFrameWatchdog(windowId);
}

function hasFineMousePointer() {
  return (
    !window.matchMedia?.("(pointer: coarse)")?.matches ||
    Boolean(window.matchMedia?.("(any-pointer: fine) and (hover: hover)")?.matches)
  );
}

function focusStageIme({ force = false } = {}) {
  if (
    !state.client ||
    !state.activeWindowId ||
    el.workbench.hidden ||
    isWindowDetached(state.activeWindowId)
  ) {
    return;
  }
  if (!force && !hasFineMousePointer()) return;
  if (
    !force &&
    el.mobileInputBar &&
    !el.mobileInputBar.hidden &&
    document.activeElement === el.mobileTextInput
  ) {
    return;
  }
  if (document.activeElement !== el.stageIme) {
    try {
      el.stageIme.focus({ preventScroll: true });
    } catch {}
  }
}

el.stageCanvas.addEventListener("focus", () => focusStageIme({ force: true }));
el.viewportWrap.addEventListener("pointerdown", (e) => {
  if (e.target === el.viewportWrap || e.target === el.canvasHost) {
    moveImeProxyToPoint(el.stageIme, e.clientX, e.clientY, window);
    focusStageIme();
  }
});

const stageImeController = createImeInputController(el.stageIme, {
  isActive: () =>
    Boolean(
      state.client &&
        state.activeWindowId &&
        !el.workbench.hidden &&
        !isWindowDetached(state.activeWindowId)
    ),
  onTextCommit: (text) => {
    state.client?.sendControl({
      type: "text_commit",
      window_id: state.activeWindowId,
      text,
    });
    armInteractionFrameWatchdog(state.activeWindowId);
  },
  onKeyTap: (keyCode) => sendRemoteKeyTap(state.activeWindowId, keyCode),
});

const stageKeyboard = createRemoteKeyboardController({
  getWindowId: () => state.activeWindowId,
  getRemoteOs: () => state.remoteOs,
  isActive: () =>
    Boolean(
      state.client &&
        state.activeWindowId &&
        !el.workbench.hidden &&
        !isWindowDetached(state.activeWindowId)
    ),
  imeController: stageImeController,
  ensureImeFocus: () => focusStageIme({ force: true }),
  shouldIgnoreEvent: (e) => {
    const active = document.activeElement;
    if (!active || active === el.stageIme) return false;
    if (active === el.mobileTextInput) return true;
    const tag = active.tagName;
    if (tag === "INPUT" || tag === "TEXTAREA" || active.isContentEditable) {
      return true;
    }
    if (tag === "SELECT") {
      if (isSelectNavigationKey(e)) return true;
      // Typing any character/shortcut after changing a toolbar <select> immediately returns focus to remote input
      active.blur?.();
      return false;
    }
    return false;
  },
  sendKey: (keyCmd) => {
    state.client?.sendControl({ type: "key", ...keyCmd });
  },
  onAfterKeySent: (wid) => armInteractionFrameWatchdog(wid),
});

window.addEventListener("keydown", (e) => stageKeyboard.handleKeyDown(e));
window.addEventListener("keyup", (e) => stageKeyboard.handleKeyUp(e));
window.addEventListener("blur", () => stageKeyboard.releaseAll());
window.addEventListener("focus", () => focusStageIme());

// Mobile floating keyboard input bar (visible text input + Send + quick keys).
// Exclude touchscreen laptops / 2-in-1s that also have a fine mouse/trackpad pointer.
function isMobileKeyboardMode() {
  if (Boolean(window.matchMedia?.("(any-pointer: fine) and (hover: hover)")?.matches)) {
    return false;
  }
  return (
    Boolean(window.matchMedia?.("(pointer: coarse)")?.matches) ||
    (IS_TOUCH_CAPABLE && window.innerWidth <= 760)
  );
}

function updateMobileInputBarPosition() {
  if (!el.mobileInputBar || el.mobileInputBar.hidden) return;
  const vv = window.visualViewport;
  if (!vv) {
    el.mobileInputBar.style.bottom = "0px";
    return;
  }
  const offsetBottom = Math.max(0, window.innerHeight - (vv.height + vv.offsetTop));
  el.mobileInputBar.style.bottom = `${Math.round(offsetBottom)}px`;
}

function setMobileInputBarOpen(open) {
  if (!el.mobileInputBar) return;
  const next = Boolean(open);
  el.mobileInputBar.hidden = !next;
  el.btnFocusIme?.classList.toggle("is-active", next);
  if (next) {
    updateMobileInputBarPosition();
    el.mobileTextInput?.focus({ preventScroll: true });
  } else {
    el.mobileInputBar.style.bottom = "0px";
    if (document.activeElement === el.mobileTextInput) {
      el.mobileTextInput.blur();
    }
  }
}

function submitMobileInputText({ pressEnter = false } = {}) {
  if (!state.client || !state.activeWindowId || !el.mobileTextInput) return;
  const text = el.mobileTextInput.value;
  if (text) {
    state.client.sendControl({
      type: "text_commit",
      window_id: state.activeWindowId,
      text,
    });
    el.mobileTextInput.value = "";
    armInteractionFrameWatchdog(state.activeWindowId);
  }
  if (pressEnter) {
    sendRemoteKeyTap(state.activeWindowId, CODE_TO_MAC_KEYCODE.Enter);
  }
  el.mobileTextInput.focus({ preventScroll: true });
}

if (window.visualViewport) {
  window.visualViewport.addEventListener("resize", updateMobileInputBarPosition);
  window.visualViewport.addEventListener("scroll", updateMobileInputBarPosition);
}

el.mobileInputForm?.addEventListener("submit", (e) => {
  e.preventDefault();
  submitMobileInputText({ pressEnter: false });
});

el.btnMobileSend?.addEventListener("pointerdown", (e) => e.preventDefault());
el.btnMobileSendEnter?.addEventListener("pointerdown", (e) => e.preventDefault());
el.btnMobileSendEnter?.addEventListener("click", () => {
  submitMobileInputText({ pressEnter: true });
});

el.btnMobileInputClose?.addEventListener("click", () => {
  setMobileInputBarOpen(false);
});

el.mobileInputBar?.querySelectorAll("[data-remote-key]").forEach((btn) => {
  // Keep focus on the text input so the mobile software keyboard doesn't flicker/dismiss
  btn.addEventListener("pointerdown", (e) => e.preventDefault());
  btn.addEventListener("click", () => {
    const kc = CODE_TO_MAC_KEYCODE[btn.dataset.remoteKey];
    if (kc !== undefined && state.activeWindowId) {
      sendRemoteKeyTap(state.activeWindowId, kc);
    }
  });
});

// Drag & Drop files onto workbench canvas
el.viewportWrap.addEventListener("dragover", (e) => {
  if (!state.client || !state.activeWindowId) return;
  e.preventDefault();
  el.stageDropOverlay.hidden = false;
});
el.viewportWrap.addEventListener("dragleave", (e) => {
  if (e.target === el.viewportWrap || e.target === el.stageDropOverlay) {
    el.stageDropOverlay.hidden = true;
  }
});
el.viewportWrap.addEventListener("drop", async (e) => {
  e.preventDefault();
  el.stageDropOverlay.hidden = true;
  if (!state.client || !state.activeWindowId) return;
  const { w: dropLogW, h: dropLogH } = resolveWindowLogicalSize(state.activeWindowId);
  const pt = getCanvasPoint(e, el.stageCanvas, dropLogW, dropLogH, true);
  const files = Array.from(e.dataTransfer?.files || []);
  for (const f of files) {
    try {
      showToast(`${t("fileSending", state.lang)}${f.name}`);
      await state.client.sendFile(state.activeWindowId, pt.x, pt.y, f);
      showToast(`${t("fileSent", state.lang)}${f.name}`);
    } catch (err) {
      showToast(String(err?.message || err));
    }
  }
});

window.addEventListener("resize", () => fitStageCanvas());
if (typeof ResizeObserver === "function" && el.viewportWrap) {
  new ResizeObserver(() => fitStageCanvas()).observe(el.viewportWrap);
}
document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "visible") {
    if (state.client && state.activeWindowId && !isWindowDetached(state.activeWindowId)) {
      focusStageIme();
      const last = state.lastPaintByWindow.get(state.activeWindowId) || 0;
      if (performance.now() - last > 800) {
        triggerWindowKeyframeRecovery(state.activeWindowId, 800);
      }
    }
  } else {
    stageKeyboard.releaseAll();
  }
});

// ============================================================================
// Connect / Disconnect Lifecycle
// ============================================================================

async function startConnect(ev) {
  ev.preventDefault();
  saveNetConfig();

  const isCode = state.connectMode === "code";
  const rawCode = el.inputCode.value.replace(/[^0-9]/g, "");
  const pin = isCode ? el.inputPin.value.trim() : el.inputTicketPin.value.trim();
  const ticket = el.inputTicket.value.trim();

  if (isCode && (rawCode.length !== 9 || !pin)) {
    setConnectStatus(t("errEmptyCode", state.lang), true);
    return;
  }
  if (!isCode && !ticket) {
    setConnectStatus(t("errEmptyTicket", state.lang), true);
    return;
  }

  el.btnConnect.disabled = true;
  el.btnConnect.textContent = t("connectingBtn", state.lang);
  setConnectStatus(t("stepLoadingWasm", state.lang), false);

  const client = new OpenUUHybridClient({
    onStep: (step) => {
      const map = {
        loading_wasm: "stepLoadingWasm",
        resolving: "stepResolving",
        iroh: "stepIroh",
        webrtc: "stepWebRtc",
      };
      if (map[step]) setConnectStatus(t(map[step], state.lang), false);
    },
    onControlEvent: (evt) => handleControlEvent(evt),
    onVideoFrame: (codec, flags, windowId, timestampUs, width, height, payload) => {
      const dec = getOrCreateDecoder(windowId);
      dec.decodePacket(codec, flags, timestampUs, width, height, payload);
    },
    onAudioFrame: (codec, flags, channels, sampleRate, timestampUs, payload) => {
      state.audioPlayer.enqueuePacket(codec, flags, channels, sampleRate, timestampUs, payload);
    },
    onTelemetry: (tel) => {
      state.telemetry = tel;
      renderTelemetryBadge();
    },
    onTransportUpgraded: () => {
      // Request fresh keyframes on all open windows so WebRTC P2P paints immediately!
      for (const wid of state.openMainWindows) {
        state.client?.sendControl({ type: "request_keyframe", window_id: wid });
      }
      showToast(`⚡ ${formatLinkLabel(state.telemetry)}`);
    },
    onRelayFallback: () => {
      for (const wid of state.openMainWindows) {
        state.client?.sendControl({ type: "request_keyframe", window_id: wid });
      }
    },
    onDisconnected: (reason) => {
      teardownSessionUI();
      showToast(`${t("disconnectedMsg", state.lang)}${reason && reason !== "closed" ? `: ${reason}` : ""}`);
    },
  });

  try {
    const result = await client.connect({
      mode: state.connectMode,
      deviceCode: rawCode,
      pin,
      ticket,
      coordUrl: el.inputCoordUrl.value.trim() || DEFAULT_COORD_URL,
      relayUrl: el.inputRelayUrl.value.trim() || DEFAULT_RELAY_URL,
      relayAuthToken: el.inputRelayToken.value.trim(),
      turnConfig: {
        url: el.inputTurnUrl.value.trim(),
        username: el.inputTurnUser.value.trim(),
        credential: el.inputTurnCred.value.trim(),
      },
    });

    state.client = client;
    state.remoteOs = result.helloAck.os || "macos";
    state.remoteName = result.helloAck.device_name || "OpenUU Host";
    el.hostNameBadge.textContent = `${state.remoteName} (${state.remoteOs})`;

    // Save to recent devices
    saveRecentDevice({
      key: isCode ? `code:${rawCode}` : `ep:${result.ticket.endpoint_id}`,
      mode: state.connectMode,
      code: rawCode || result.ticket.device_code || "",
      ticket: isCode ? "" : ticket,
      pin,
      name: state.remoteName,
    });

    // Request browser notification permission gently so remote notifications work
    if ("Notification" in window && Notification.permission === "default") {
      Notification.requestPermission().catch(() => {});
    }

    // Enter connected workbench
    setConnectStatus("");
    el.connectScreen.hidden = true;
    el.workbench.hidden = false;
    el.sessionTelemetryBar.hidden = false;
    el.sessionTopActions.hidden = false;

    renderTouchFitButton();
    // Immediately inform Host about browser HEVC capability, touch viewport & fetch remote apps!
    sendStreamQuality(Number(el.selQuality.value) || 0);
    syncMobileViewportToHost(true);
    client.sendControl({ type: "list_apps_req", include_installed: true });
  } catch (err) {
    client.close(false);
    setConnectStatus(String(err?.message || err), true);
  } finally {
    el.btnConnect.disabled = false;
    el.btnConnect.textContent = t("connectBtn", state.lang);
  }
}

function teardownSessionUI() {
  stageKeyboard?.releaseAll();
  if (state.client) {
    state.client.close(false);
    state.client = null;
  }
  for (const wid of Array.from(state.popups.keys())) {
    closePopupSilently(wid);
  }
  closePipSilently();

  for (const dec of state.decoders.values()) dec.close();
  state.decoders.clear();
  state.audioPlayer.setEnabled(false);
  state.audioEnabled = false;
  state.muteHost = false;
  state.apps = [];
  state.appBadges.clear();
  state.windows.clear();
  state.seenInTopology.clear();
  state.bundleToWindowIds.clear();
  state.openMainWindows.clear();
  if (state.stageWatchTimer) {
    clearTimeout(state.stageWatchTimer);
    state.stageWatchTimer = null;
  }
  state.lastPaintByWindow.clear();
  state.pendingSelect = null;
  state.activeWindowId = 0;
  state.lastViewportKey = "";
  setMobileInputBarOpen(false);
  for (const entry of state.stageSubCanvases.values()) entry.canvas.remove();
  state.stageSubCanvases.clear();

  el.workbench.hidden = true;
  el.sessionTelemetryBar.hidden = true;
  el.sessionTopActions.hidden = true;
  el.canvasHost.hidden = true;
  el.emptyStage.hidden = false;
  syncEmptyStageText();
  el.connectScreen.hidden = false;
  renderAudioButtons();
}

// ============================================================================
// Wire Up Controls & Boot
// ============================================================================

el.tabCode.addEventListener("click", () => switchConnectTab("code"));
el.tabTicket.addEventListener("click", () => switchConnectTab("ticket"));
el.inputCode.addEventListener("input", () => {
  el.inputCode.value = formatCodeInput(el.inputCode.value);
});
el.connectForm.addEventListener("submit", startConnect);

el.btnLangSwitch.addEventListener("click", () => {
  state.lang = setLang(state.lang === "zh-CN" ? "en" : "zh-CN");
  applyI18n();
  if (state.client) renderAppsSidebar();
});

el.btnRefreshApps.addEventListener("click", () => {
  state.client?.sendControl({ type: "list_apps_req", include_installed: true });
  focusStageIme();
});

el.btnTouchFit?.addEventListener("click", () => {
  state.touchFitMode = !state.touchFitMode;
  renderTouchFitButton();
  focusStageIme();
});

el.btnLayoutFit?.addEventListener("click", () => {
  state.windowLayoutAdaptive = !state.windowLayoutAdaptive;
  localStorage.setItem("openuu_web_snug_layout", state.windowLayoutAdaptive ? "1" : "0");
  renderTouchFitButton();
  fitStageCanvas();
  syncMobileViewportToHost(true);
  focusStageIme();
});

el.selSnugDensity?.addEventListener("change", () => {
  state.snugDensityPct = Number(el.selSnugDensity.value) || 100;
  localStorage.setItem("openuu_web_snug_density", String(state.snugDensityPct));
  syncMobileViewportToHost(true);
  el.selSnugDensity.blur();
  focusStageIme();
});

el.btnPopoutActive.addEventListener("click", () => popOutWindow(state.activeWindowId));
el.btnPipActive.addEventListener("click", () => openDocumentPip(state.activeWindowId));

el.selQuality.addEventListener("change", () => {
  sendStreamQuality(Number(el.selQuality.value) || 0);
  el.selQuality.blur();
  focusStageIme();
});

el.btnAudioToggle.addEventListener("click", () => {
  state.audioEnabled = !state.audioEnabled;
  state.audioPlayer.setEnabled(state.audioEnabled);
  state.client?.sendControl({
    type: "audio_control",
    enabled: state.audioEnabled,
    mute_host: state.audioEnabled && state.muteHost,
  });
  renderAudioButtons();
  focusStageIme();
});

el.btnMuteHost.addEventListener("click", () => {
  state.muteHost = !state.muteHost;
  state.client?.sendControl({
    type: "audio_control",
    enabled: state.audioEnabled,
    mute_host: state.muteHost,
  });
  renderAudioButtons();
  focusStageIme();
});

el.btnClipboardSync.addEventListener("click", async () => {
  if (!state.client) return;
  try {
    const text = await navigator.clipboard.readText();
    if (text) {
      state.client.sendControl({
        type: "clipboard_sync",
        content_hash: `web-${Date.now()}`,
        clip_kind: 0,
        text,
      });
      showToast(t("clipboardSent", state.lang));
    }
  } catch (e) {
    showToast(String(e?.message || e));
  } finally {
    focusStageIme();
  }
});

el.btnFullscreen.addEventListener("click", async () => {
  try {
    if (!document.fullscreenElement) {
      await el.viewportWrap.requestFullscreen();
      if (navigator.keyboard && typeof navigator.keyboard.lock === "function") {
        await navigator.keyboard.lock().catch(() => {});
      }
    } else {
      await document.exitFullscreen();
    }
  } catch {}
  focusStageIme();
});

document.addEventListener("fullscreenchange", () => {
  const isFs = Boolean(document.fullscreenElement);
  const fsKey = isFs ? "exitFullscreen" : "fullscreen";
  const fsLabel = el.btnFullscreen.querySelector("[data-i18n]");
  if (fsLabel) {
    fsLabel.dataset.i18n = fsKey;
    fsLabel.textContent = t(fsKey, state.lang);
  }
  el.btnFullscreen.dataset.i18nTitle = fsKey;
  el.btnFullscreen.title = t(fsKey, state.lang);
  el.btnFullscreen.setAttribute("aria-label", el.btnFullscreen.title);
  if (!isFs && navigator.keyboard && typeof navigator.keyboard.unlock === "function") {
    navigator.keyboard.unlock();
  }
  setTimeout(() => {
    fitStageCanvas();
    focusStageIme();
  }, 60);
});

el.btnDisconnect.addEventListener("click", () => teardownSessionUI());

document.querySelectorAll("[data-shortcut]").forEach((btn) => {
  btn.addEventListener("click", () => {
    sendRemoteShortcut(state.activeWindowId, btn.dataset.shortcut);
    el.stageIme.focus({ preventScroll: true });
  });
});

el.btnFocusIme.addEventListener("click", () => {
  stageImeController.reset();
  if (isMobileKeyboardMode() && el.mobileInputBar) {
    setMobileInputBarOpen(el.mobileInputBar.hidden);
  } else {
    setMobileInputBarOpen(false);
    el.stageIme.focus({ preventScroll: true });
  }
});

window.addEventListener("beforeunload", () => {
  if (state.client) state.client.close(false);
});

// Boot sequence
(async function boot() {
  loadNetConfig();
  initPwa();
  state.hevcSupported = await probeHevcWebCodecsSupport();

  // Handle deep-link URL params (`?mode=ticket`, `?ticket=web+openuu://...`, `?code=123456789`)
  const params = new URLSearchParams(window.location.search);
  const paramCode = params.get("code");
  const paramTicket = params.get("ticket");
  const paramMode = params.get("mode");
  if (paramTicket) {
    switchConnectTab("ticket");
    el.inputTicket.value = paramTicket.replace(/^web\+openuu:\/\//i, "openuu://");
  } else if (paramMode === "ticket") {
    switchConnectTab("ticket");
  } else if (paramCode) {
    switchConnectTab("code");
    el.inputCode.value = formatCodeInput(paramCode);
  }

  applyI18n();
})();
