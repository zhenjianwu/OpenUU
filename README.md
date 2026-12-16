<p align="center">
  <img src="./apps/macos/Resources/BrandMark.png" width="92" alt="OpenUU Logo" />
</p>

<h1 align="center">OpenUU</h1>

<p align="center">
  <b>English</b> · <a href="./README.zh-CN.md">简体中文</a> · <a href="https://openuu.1kb.ren">Website</a>
</p>

<p align="center">
  <b>Free, open-source remote desktop that can put a single app from another computer on your screen as a real window.</b>
</p>

<p align="center">
  <a href="https://github.com/onekb/OpenUU/releases/latest"><img src="https://img.shields.io/github/v/release/onekb/OpenUU?style=flat-square&color=18181b&label=Release" alt="Latest Release" /></a>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT-3f3f46?style=flat-square" alt="MIT License" /></a>
  <a href="https://github.com/onekb/OpenUU/stargazers"><img src="https://img.shields.io/github/stars/onekb/OpenUU?style=flat-square&color=18181b" alt="GitHub Stars" /></a>
</p>

<p align="center">
  <b><a href="https://github.com/onekb/OpenUU/releases/latest">Download</a></b> ·
  <b><a href="https://openuu.1kb.ren/web/">Open in Browser →</a></b> ·
  <a href="#single-app-window-mode">Single-App Windows</a> ·
  <a href="#mobile-snug-style-touch-workspace">Mobile</a> ·
  <a href="#desktop-app">Desktop App</a> ·
  <a href="#quick-start">Quick Start</a> ·
  <a href="#platforms-and-download">Platforms</a> ·
  <a href="#browser-web-client">Web Client</a> ·
  <a href="#key-features">Features</a> ·
  <a href="#self-hosting">Self-Hosting</a> ·
  <a href="#build-from-source">Build</a>
</p>

> [!IMPORTANT]
> **Official Channels & Anti-Fraud Notice ([#66](https://github.com/onekb/OpenUU/issues/66))**
> - **Open-Source Repository**: [https://github.com/onekb/OpenUU](https://github.com/onekb/OpenUU) · **Official Website**: [https://openuu.1kb.ren/](https://openuu.1kb.ren/)
> - **Contact & Support**: Only via [GitHub Issues](https://github.com/onekb/OpenUU/issues)
> - **Official Community Groups**: Only available via the **Community / Join Group Chat** entry inside the desktop client downloaded from the official website (the only authentic official group and group owner).
> - **App Store Scam Warning**: OpenUU has **NEVER** been published on the Apple App Store. Beware of impersonation and scams — apart from the official channels above, no third-party listings, accounts, or groups have any affiliation with this project.

<p align="center">
  <img src="./docs/images/single-window-en.png" alt="OpenUU Single-App Window Mode: remote apps from other machines sitting next to local windows" width="100%" />
</p>

---

## Single-App Window Mode

Most remote desktop tools show the other computer's entire screen inside one window. You get a second menu bar, a second Dock or taskbar, text scaled down to fit, and a box you have to click into before you can find the app you came for.

OpenUU can stream one app window instead. It opens on your desktop next to your local apps, at its real size, and behaves like any other window. When you need the whole screen, Full Desktop is one click away.

| | Traditional remote desktop | OpenUU Single-App Window |
| :--- | :--- | :--- |
| **What you see** | The whole remote screen, scaled into one box | Only the windows you opened, at real size |
| **Switching apps** | Click into the box, then find the app inside it | Each app has its own Dock or taskbar icon; `Cmd+Tab` goes straight to it |
| **Several machines** | One remote screen per viewer window | Windows from several Macs, Windows PCs, Linux PCs and Android devices on one display |
| **In a browser** | Everything stays inside one tab | Each app pops out into its own OS window, or stays on top in PiP |

What that looks like day to day:

- **Only the window you need.** Pull a single app from a Mac, Windows PC, Linux PC or Android device and put it next to your local apps.
- **macOS: its own Dock icon.** Each remote app appears in `Cmd+Tab` and Mission Control, shows unread badges, and opens when you click its notification.
- **Windows: its own taskbar button.** Each remote app gets a separate `AppUserModelID`, so Windows doesn't group it under OpenUU.
- **Linux: X11 and GNOME Wayland.** Native GTK4 + GStreamer windows, with `XComposite` per-window capture on X11 and `xdg-desktop-portal` + PipeWire + companion GNOME Shell Extension on GNOME Wayland.
- **HarmonyOS NEXT: PC, Tablet and Phone.** One native ArkTS + N-API app runs across HarmonyOS PCs (independent borderless multi-window workbench, frosted HUD capsule bar, dynamic taskbar app icons with unread badges, and file drag-out), tablets and phones (adaptive touch canvas and soft-key bar).
- **Browser: pop-out and PiP.** In the [Web Client](https://openuu.1kb.ren/web/), any app pops out into a standalone OS window sized 1:1 to the remote window, or stays on top in Picture-in-Picture.
- **Resize and type as if it were local.** Drag a window edge and the remote window resizes live. You type with your local IME.
- **Clipboard and files cross machines.** Text and images sync both ways, and you can drag a file from Finder on your office Mac straight into a chat app on your home Mac.
- **Per-app audio.** 48 kHz stereo from just that app, with optional automatic host mute.
- **Several hosts side by side.** Connect to multiple Macs, Windows PCs, Linux PCs and Android devices at once, including multi-window Android apps, and arrange all of their windows on one display.

---

## Mobile: Snug-Style Touch Workspace

On iOS, Android and touch-capable mobile browsers, OpenUU opens remote sessions in a Snug-style workspace designed for driving a desktop from a phone. It is the default on mobile.

- **Layered portrait navigation.** On phones (`< 600pt/dp`), a **40pt top capsule** shows the active window with its app icon and window count. Tap it to open the window and App Library switcher, or swipe it left or right to cycle windows. A **44pt bottom thumb dock** holds `Touch Gesture`, `Window Layout`, `Keyboard`, `Right-Click` and `More`. Tablets and wide screens (`≥ 600pt/dp`) get a single 3-zone bar: `Navigation | Window Tabs | Tools`.
- **In-place window fitting on the host.** In **Snug Adaptive Fit**, the macOS or Windows host resizes the focused window to the phone's aspect ratio **on the physical monitor it is already on**. Open windows are never moved to a virtual display. Fitting skips macOS full-screen Spaces and backs off when someone at the computer drags or resizes the window. Original frames and font-zoom steps are written to a crash-safe ledger (`mobile_viewport_restore.json`) and restored on window switch, on disconnect, or at the next host launch after a crash.
- **Window Layout and Touch Gesture are independent.** Window Layout is `Snug Adaptive Fit` or `Original Layout` (host windows are left untouched). Touch Gesture is `Touch Scroll` (one-finger 60/120 Hz inertial scrolling; a tap stops the coast without clicking), `Virtual Trackpad`, or `Direct Touch`. Any combination works, and both can be changed mid-session.
- **Configurable Snug parameters.** In the session control sheet or in global Settings: `75%–150%` view density (`85% / 100% / 125%` presets plus `5%` steps with a live logical-width preview), short-screen policy (`Proportional Fit` or `Preserve Width`), restore on window switch (1.5 s debounce) or on disconnect, follow device rotation, disconnect grace period (`Immediate / 15s / 60s`), per-app **Keep Original Layout** exclusions, `A− / 100% / A+` remote font zoom, and **Restore All Host Windows Now**.
- **Mobile App Library.** **Running** lists apps in live MRU order with pinned favorites and every window of each app, including minimized, full-screen and other-Space windows, with New Window / Close / Quit / Force Quit. **All Apps** cold-launches installed apps (macOS app bundles, Windows Start Menu shortcuts). Search accepts Chinese Pinyin, full or initials (`wx` → 微信).

<details>
<summary><b>Touch gesture reference (iOS and Android)</b></summary>

<br />

| Gesture | Action |
| :--- | :--- |
| **Tap / double-tap** | Left-click / double-click |
| **One-finger swipe (Touch Scroll)** | Native 1:1 inertial pixel scrolling (tap while coasting brakes immediately without clicking) |
| **Long-press until the haptic, then drag** | Left-button drag (select text, move windows, drag sliders/files; works while zoomed) |
| **Long-press and release / two-finger tap** | Right-click |
| **Two-finger pinch & drag** | Zoom `1.0×` – `5.0×`; while zoomed in Touch Scroll mode, two-finger drag pans the viewport while one-finger keeps scrolling |
| **Three-finger tap** | Show or hide the keyboard and shortcut bar |
| **Three-finger vertical swipe** | Show or hide the top window bar / toggle fullscreen |

</details>

---

## Desktop App

The macOS, Windows and Linux apps are both controller and host, and ship in 10 languages.

- **6-tab sidebar** (5 tabs on Linux). Daily use: `Remote Control`, `Devices`, `Link Check`. Configuration: `Security & Access` (system permissions, Windows service status, trusted devices), `Network & Logs` (coordination and relay settings, logs; merged into `Settings` on Linux), and `Settings` (language, startup, video quality, audio and input sync, updates).
- **Launch at Login, Auto-Start Host, and macOS Menu Bar Mode.** macOS registers a login item through `SMAppService` and can live in the top menu bar with the Dock icon hidden when all windows are closed (launching silently on login); Windows switches the service start type, or uses a highest-privilege logon task in portable mode. A second toggle turns Host Mode on at launch, so an unattended machine is reachable after a reboot.
- **Plain-language Link Check.** Probes a device without interrupting active sessions and explains the path (LAN / P2P / relay), latency, jitter, packet loss, frame pacing and image clarity in plain words. Reports are kept per device. Badges compare **NAT type** (`Cone NAT` / `Symmetric NAT4` / `UDP Blocked`) and **public IPv6** availability on both ends. One click copies an AI prompt for enabling IPv6 / UPnP on your router, or for adding `DIRECT` and Fake-IP bypass rules to `Clash / Mihomo / Surge / Sing-box / v2rayN`.
- **Windows `SYSTEM` service and lock-screen control.** The optional `OpenUUService` runs the host as `NT AUTHORITY\SYSTEM`, starts at boot, and follows the input desktop across `Win+L` and UAC prompts, so you can wake the lock screen and type a password or PIN remotely. Install it from Setup or from **Settings**.

---

## Quick Start

1. **Turn on Host Mode on the device you want to control** (Mac, Windows PC, Linux PC or Android device). On macOS, grant **Screen Recording** and **Accessibility** the first time; Windows needs no setup. On Linux, X11 works out of the box; GNOME Wayland uses the system Screen Cast portal, plus the optional companion GNOME Shell Extension for Single-App Window mode.
2. **Connect from a controller.** Use the native OpenUU app (Mac, Windows, Linux, HarmonyOS NEXT, iOS or Android), or open [openuu.1kb.ren/web](https://openuu.1kb.ren/web/) in a browser. The controller needs nothing installed; the host still needs OpenUU.
   - **Same LAN**: pick the discovered device and enter its access password.
   - **Over the internet**: enter the host's 9-digit device code and password, or paste its `openuu://` connection ticket.
3. **Open a single app window or the full desktop.** Trusted devices reconnect without asking for the password again.

**Automatic STUN selection.** The native core probes OpenUU (`openuu-relay.1kb.ren:3478`) and five third-party providers in parallel on the same UDP socket. The first valid public mapping normally wins. If two servers see different public IPs, native dialing uses the remaining probe time to look for two providers that agree on the same public IP and port. The browser tests WebRTC candidates while connecting and prefers the two fastest responding providers. It keeps the result in memory for up to three minutes and discards it on network changes. If the checks are still running, the browser can start ICE with the full pool. The existing relay stays available during negotiation.

**Local proxy or VPN on macOS or Windows.** If connections keep using a relay, try **Network & Logs → Allow direct P2P over physical adapters**. Save and restart OpenUU, including the Windows background service if enabled. The option defaults to off, including after upgrades. Enabling it may expose your real public IP to STUN servers and peers. Leave it off if all traffic must stay inside a VPN.

OpenUU tries up to three physical IPv4 addresses for native P2P. It checks the STUN reply and reuses the same local address and UDP port for QUIC. If probing or binding fails, it falls back to system routing. When the system returns a Fake-IP for Cloudflare’s STUN hostname, this option can look up that name through Cloudflare DNS over HTTPS. The self-hosted-only STUN build skips that lookup. OpenUU leaves system routes, proxy rules and router settings unchanged. A forced tunnel, upstream gateway or carrier NAT can still prevent direct connections. If a running host loses the selected adapter, restart host mode after active sessions finish to select a new one.

**Automatic P2P upgrades.** Native controllers keep trying to establish a direct path while a relay carries the session. On Android, a lower-left indicator shows progress for up to 60 seconds. Success and timeout messages disappear after 3 seconds. A timeout leaves the relay connected and retries continue in the background. After a relay-only session ends, an idle controller probes again on its next connection. A listening host refreshes its network information in place so other connections can continue.

**Locked Original.** Choose Locked Original in the native client’s quality menu to keep the Original resolution when bandwidth falls or a relay switches to a direct connection. The long edge is capped at 2560 pixels, subject to source, device and encoder limits. Resizing a window or rotating a display recalculates the dimensions. On slow links, the host adjusts bitrate and can reduce the frame rate to 1 fps. Compression artifacts may still occur. Both peers must support this mode. Choose Original or Auto to restore adaptive resolution.

**Adaptive relay quality.** On a single relay stream, Original keeps the source aspect ratio up to a 2560-pixel long edge. The bitrate cap starts at 1.2 Mbps, rises to 2.6 Mbps after 1.5 seconds and reaches 4.9 Mbps after 3.5 seconds. High latency or a quiet screen alone does not lower resolution. A stalled sender, dropped frames or sustained video backlog can trigger a temporary reduction. The first frame may take longer to arrive. Source size, device limits and user settings still apply. Auto starts at up to 1280 pixels. Active windows share bandwidth. Switching to a direct connection clears relay limits.

If a connection is slow or stuck on the relay, open **Link Check** in the desktop app for a diagnosis.

---

## Platforms and Download

Prebuilt packages are on [**GitHub Releases**](https://github.com/onekb/OpenUU/releases/latest), each with `SHA256SUMS.txt`. The browser client needs no download.

| Platform | Role | Package / Link | Requirements |
| :--- | :--- | :--- | :--- |
| **macOS (Apple Silicon & Intel)** | Client & Host | `OpenUU-*-macOS-arm64.dmg` (Apple Silicon)<br />`OpenUU-*-macOS-x86_64.dmg` (Intel) | macOS 14.0+; Single-App Window, Full Desktop, Launch at Login & auto-start Host |
| **Windows (x64)** | Client & Host | `OpenUU-*-Windows-x64-Setup.exe` (installer)<br />`OpenUU-*-Windows-x64.zip` (portable) | Windows 10 / 11 64-bit; optional `SYSTEM` background service for lock-screen unlock & UAC, plus launch-at-startup & auto-start Host in both service and portable modes |
| **Linux (X11 & Wayland)** | Client & Host | `OpenUU-*-Linux-amd64.deb` / `arm64.deb`<br />`OpenUU-*-Linux-*.tar.gz` | Linux Mint 22.3+ (X11) & Ubuntu 24.04 / 26.04+ (GNOME Wayland); native `XComposite` single-window & full-desktop on X11, `xdg-desktop-portal` + PipeWire + companion GNOME Shell Extension on Wayland |
| **HarmonyOS NEXT (PC / Tablet / Phone)** | Client | [AppGallery Open Beta](https://openuu.1kb.ren/#harmonyos)<br />`OpenUU-*-HarmonyOS-unsigned-arm64.hap` | HarmonyOS NEXT (`2in1` PC, Tablet & Phone, `arm64`); independent multi-window workbench on PC, adaptive touch workbench on tablet & phone |
| **Android** | Client & Host | `OpenUU-*-Android-arm64.apk` | Android 8.0+ (`arm64-v8a`); host offers Basic (full screen) and Multi-Window (per-app) modes |
| **iOS / iPadOS** | Client | `OpenUU-*-iOS-unsigned.ipa` | iOS 17.0+; unsigned IPA for sideloading |
| **Web Browser** | Client | [openuu.1kb.ren/web](https://openuu.1kb.ren/web/)<br />`OpenUU-*-Web-Client.zip` (self-host) | Chrome / Edge / Safari 26+ / Firefox; Chrome / Edge 116+ for PiP and PWA. The host must run OpenUU. |

> **First-launch security prompts.** OpenUU isn't signed with a paid Apple Developer or Microsoft EV certificate yet, so your OS may warn you the first time you open it. The source is all here: you can [build it yourself](#build-from-source), or use the [Web Client](https://openuu.1kb.ren/web/) as a controller without downloading a binary at all.

<details>
<summary><b>Windows: SmartScreen ("Windows protected your PC")</b></summary>

<br />

Run `OpenUU-*-Windows-x64-Setup.exe`, or extract the `.zip` and launch `OpenUU.exe`. If SmartScreen appears, click **More info** → **Run anyway**. No extra runtime is needed. Host Mode runs elevated to capture and control admin apps, and can install an optional **Windows Background Service (`SYSTEM`)** (during Setup or in **Settings**) for unattended boot auto-start, `Win+L` lock-screen password entry, and UAC secure desktop prompts.

</details>

<details>
<summary><b>macOS: "App is damaged" or "unidentified developer"</b></summary>

<br />

Open the `.dmg`, drag **OpenUU.app** into `Applications`, then clear the quarantine flag:

```bash
xattr -cr /Applications/OpenUU.app
```

Or open **System Settings → Privacy & Security** and click **Open Anyway**. The first time you enable Host Mode, grant **Screen Recording** and **Accessibility**. You can also enable **Launch at Login** and **Auto-Start Host Mode on Launch** in **Settings** for unattended remote access.

</details>

<details>
<summary><b>Linux: <code>.deb</code> and portable <code>.tar.gz</code> (X11 & GNOME Wayland)</b></summary>

<br />

On Ubuntu, Debian or Linux Mint, install the `.deb` (use `OpenUU-*-Linux-arm64.deb` on ARM64), then launch **OpenUU** from the app menu:

```bash
sudo apt install ./OpenUU-*-Linux-amd64.deb
```

On other distros, extract the portable archive (`OpenUU-*-Linux-arm64.tar.gz` on ARM64) and run the binary inside it:

```bash
mkdir openuu && tar -xzf OpenUU-*-Linux-x86_64.tar.gz -C openuu
./openuu/bin/openuu
```

- **X11**: Single-App Window (via `XComposite`) and Full Desktop work out of the box.
- **GNOME Wayland**: Full Desktop goes through `xdg-desktop-portal` + PipeWire, so GNOME asks you to pick a screen the first time. Single-App Window uses the bundled companion GNOME Shell Extension, which OpenUU installs and enables for you; log out and back in once if GNOME Shell hasn't loaded it yet.

</details>

<details>
<summary><b>HarmonyOS NEXT (PC / Tablet / Phone): AppGallery Open Beta & unsigned HAP</b></summary>

<br />

Recommended: visit [**openuu.1kb.ren/#harmonyos**](https://openuu.1kb.ren/#harmonyos) to join the **Huawei AppGallery Open Beta** (one-tap install, no developer mode needed). Developers can also download `OpenUU-*-HarmonyOS-unsigned-arm64.hap` (uses standard permissions only, no restricted ACLs), change `bundleName`, and self-sign with a free Huawei Developer debug certificate (a one-click AI self-sign prompt is available on the website).

</details>

<details>
<summary><b>Android: "Install unknown apps"</b></summary>

<br />

The APK comes from GitHub Releases rather than an app store, so allow installing unknown apps when Android asks.

</details>

<details>
<summary><b>iOS / iPadOS: sideloading the unsigned IPA</b></summary>

<br />

Install `OpenUU-*-iOS-unsigned.ipa` with **AltStore**, **SideStore**, **Sideloadly** or **TrollStore**, or deploy from Xcode. With a free Apple ID, trust the developer profile under **Settings → General → VPN & Device Management** and re-sign every 7 days (TrollStore installs don't expire).

</details>

---

## Browser Web Client

<p align="center">
  <img src="./docs/images/web-client-en.png" alt="OpenUU Browser Web Client with a WebRTC P2P session and a popped-out app window" width="100%" />
</p>

- **Nothing to install on the controller.** Open [openuu.1kb.ren/web](https://openuu.1kb.ren/web/) on a borrowed laptop, a locked-down work machine or ChromeOS. Close the tab to disconnect. The computer you connect to still runs the native OpenUU host.
- **Direct WebRTC P2P.** The browser authenticates through the existing signaling and relay nodes, then moves video and input to a direct WebRTC UDP connection on LAN, IPv6 and most home broadband, using no relay bandwidth. Behind double symmetric NAT it stays on the encrypted relay.
- **Pop-out windows, PiP and PWA.** Detach any app or the Full Desktop into its own OS window matched to the remote size, with live drag-to-resize. Pin one on top with Document Picture-in-Picture (Chrome / Edge 116+), or install the client as a PWA to drop the address bar.
- **Hardware decoding and full input.** WebCodecs H.264 and HEVC (falls back to H.264 automatically), stereo audio with host mute, CJK IME input, clipboard sync, drag-and-drop file transfer, and a shortcut bar (`⌘W`, `⌘C`, `⌘V`, `⌘Tab`, `⌘Space`, `Esc`).

---

## Key Features

- **60 FPS hardware video and remote audio.** H.264 / HEVC hardware encode and decode up to **60 FPS**, with no paid tiers. 48 kHz stereo audio without a virtual audio driver.
- **Direct connections and relay fallback.** Native clients race LAN QUIC, public IPv6 and IPv4, and UDP hole punching. They use the OpenUU relay by default or a relay you configure, and can switch to a direct path during the session. If the browser is still gathering WebRTC candidates, video can start over the existing connection while negotiation continues.
- **No server of your own required.** There is no account to create, and connections work out of the box through the default public coordination and relay nodes. The Web Client reuses those nodes and needs no extra TURN or signaling server. If you'd rather keep everything on your own infrastructure, both services are [self-hostable](#self-hosting).
- **Mobile workspace.** Snug-style touch workspace on iOS, Android and mobile browsers, with in-place window fitting on the host. See [Mobile](#mobile-snug-style-touch-workspace).
- **Cross-OS shortcuts.** `Ctrl` and `⌘ Command` map automatically between macOS, Windows and Linux.
- **10 languages, Stable and Beta channels.** All five native clients (macOS, Windows, Linux, Android and iOS) and the website speak Simplified Chinese, Traditional Chinese, English, Japanese, Korean, German, Spanish, French, Portuguese (Brazil) and Russian, switchable without a restart. The Web Client is in Simplified Chinese and English. Pick the **Stable** or **Beta** update channel in Settings.
- **End-to-end security.** TLS 1.3 with Ed25519 channel-bound authentication, a zero-knowledge PIN proof (WebRTC DTLS in the browser), lockout after repeated wrong passwords, trusted-device lists, and optional virtual display isolation.

---

## Self-Hosting

OpenUU works over the internet with the default public nodes, so you don't need a server to get started. To run your own signaling and relay servers, pick one of two setups:

1. **Cloudflare Workers + D1**: serverless, fits in Cloudflare's free tier. See [`deploy/cloudflare-worker/README.md`](./deploy/cloudflare-worker/README.md).
2. **Docker Compose on a VPS**: runs on a 1 vCPU / 1 GB server. See [`deploy/README.md`](./deploy/README.md).

Self-hosting a relay does not change the public STUN pool. You do not need to run STUN or open UDP 3478 on your relay. Each STUN server you contact can see the source IP address and UDP port of the probe.

The desktop app's **Network & Logs** tab has a built-in AI deployment prompt you can paste into Claude Code, Cursor or Antigravity to walk through the setup.

---

## FAQ

- **Does the remote computer need OpenUU if I use the Web Client?**
  Yes. The Web Client is only a controller. The Mac, Windows PC, Linux PC or Android device you connect to must run OpenUU with Host Mode on (v0.8.0+ for the direct WebRTC P2P upgrade).
- **Can I stream single apps from an Android host?**
  Yes, in the host's Multi-Window mode, which streams each app as its own window. Basic mode streams the full screen.
- **I'm on Linux, an Intel Mac or ChromeOS. What can I use?**
  Linux and Intel Mac both have native Client & Host releases on [GitHub Releases](https://github.com/onekb/OpenUU/releases/latest): `amd64` / `arm64` `.deb` packages and a portable `.tar.gz` for Linux (X11 and GNOME Wayland), and `OpenUU-*-macOS-x86_64.dmg` for Intel Macs. On ChromeOS, or on any machine where you'd rather install nothing, use the [Web Client](https://openuu.1kb.ren/web/) as a controller.
- **My LAN session falls back to the relay when Clash / Surge TUN mode is on.**
  Update both host and client to **v0.8.0+**, which reads physical network interfaces directly instead of relying on the TUN default route. On macOS, also allow OpenUU under **Local Network**.
- **How do I try Beta builds or go back to Stable?**
  In any native client, open **Settings → Updates → Update Channel** and pick **Stable (Recommended)** or **Beta**. Beta builds show a `BETA` badge next to the version and upgrade cleanly once the matching Stable release ships.

---

## Build from Source

The transport and protocol core is shared Rust (`openuu-core`); each platform has a native UI and hardware media pipeline on top.

<details>
<summary><b>Prerequisites, build commands and repository layout</b></summary>

### Prerequisites
- **All platforms**: Rust toolchain (`rustup` / `cargo`)
- **macOS / iOS**: Xcode 15+ (Swift toolchain and iOS SDK)
- **Windows**: .NET 8 SDK (`x64`); optional [Inno Setup 6](https://jrsoftware.org/isinfo.php) to produce `Setup.exe` (skipped if not installed)
- **Linux**: GTK 4 & Libadwaita (`libgtk-4-dev`, `libadwaita-1-dev`), GStreamer 1.0 (`libgstreamer1.0-dev`, `libgstreamer-plugins-base1.0-dev`), D-Bus (`libdbus-1-dev`), PipeWire / PulseAudio (`libpulse-dev`), Wayland (`libwayland-dev`), and X11 dev headers (`libx11-dev`, `libxcomposite-dev`, `libxdamage-dev`, `libxfixes-dev`, `libxtst-dev`, `libxrandr-dev`)
- **Android**: JDK 21, Android SDK and NDK (`ANDROID_HOME`)
- **Web Client**: `rustup target add wasm32-unknown-unknown`, `wasm-bindgen-cli`, optional `wasm-opt` (`binaryen`)

### Build Commands

**macOS Client & Host**
```bash
./scripts/build-macos.sh
open ./build/OpenUU.app
```

**Android and iOS**

Connect the official Tailscale app on your phone to the same tailnet as the host. Enable MagicDNS and turn on **Settings → Tailscale → Use system Tailscale** in OpenUU. Enter the 9-digit code and your usual OpenUU password. Automatic mode keeps LAN and Iroh available. **Tailscale only for new connections** blocks fallback. The session badge shows Tailscale and latency when that path wins. See the [mobile setup guide](docs/tailscale.md#mobile-setup).

**Optional Tailscale networking on macOS and Windows x64**

Open **Settings → Tailscale**. Leave it off for the existing LAN and Iroh paths. Choose **System client** to use a signed-in local Tailscale installation. Choose **Download and install** for the standalone helper or **Install from file** for a matching release asset. Select **Plugin**, then sign in through the official Tailscale website. The helper is a separate node. Only one provider is active at a time.

Enter the 9-digit OpenUU code on the home screen. With **Tailscale only**, OpenUU checks local trust first and may use the configured coordination service to look up the host identity. Control, audio and video stay on Tailscale. If no unique match is available, select the peer or enter its tailnet IPv4 or MagicDNS name. The host must run OpenUU and allow its UDP port (default 39481). Use the usual OpenUU password. **Tailscale only** restricts new outbound remote sessions to locally known peers. It does not change the host’s other listeners. See [setup, routing and verification](docs/tailscale.md).

The Mac and Windows device lists and workspaces show the active path and latency for each session. **Tailscale Direct** and **Tailscale Relay** identify Tailscale paths. **Iroh Direct** and **OpenUU Relay** identify direct and relayed Iroh paths. **Tailscale · Checking** means the node has not reported its path yet.

Build the optional helper separately with Go 1.27.4 or newer and Python 3. For a local Apple Silicon test build:

```bash
./scripts/build-tailscale-plugin.sh
MACOS_ARCH=arm64 OPENUU_ENABLE_TS_PLUGIN=1 ./scripts/build-macos.sh
./scripts/test-tailscale-provider.sh
./scripts/test-tailscale-plugin.sh
```

**Windows Client & Host**

The Windows build also needs Go 1.27.4 and Python 3. It builds the optional helper separately. For a development build, select **Standalone plugin → Install from file** and choose the matching `build\plugins\OpenUU-Tailscale-win-x64.exe`. The plugin supports interactive hosting while OpenUU is running. If the Windows service manages hosting, use the system Tailscale client for incoming connections. The plugin can still make outgoing connections.

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\build-windows.ps1
.\build\OpenUU-Windows\OpenUU.exe
# Installer (requires Inno Setup 6): .\build\OpenUU-Windows-x64-Setup.exe
# Portable:                          .\build\OpenUU-Windows-x64.zip
```

**Linux Client & Host (X11 & Wayland)**
```bash
./scripts/build-linux.sh
# Output: ./build/linux/OpenUU-v*-Linux-amd64.deb (or arm64.deb) and portable .tar.gz
# Headless X11 + Wayland E2E verification: ./scripts/verify-linux-e2e.sh
```

**HarmonyOS NEXT Client (PC / Tablet / Phone)**
```bash
./scripts/build-ohos.sh
# Output: ./build/OpenUU-HarmonyOS-unsigned.hap
```

**Android Client & Host**
```bash
./scripts/build-android.sh
# Output: ./build/OpenUU-Android.apk (pass --all-abis for arm64-v8a + x86_64)
```

**iOS / iPadOS Client**
```bash
./scripts/build-ios.sh
# Output: ./build/OpenUUMobile-iOS.app and ./build/OpenUUMobile-Sim.app
# Pass --sim-only to build only the Simulator app
```

**Web Client (WASM core)**
```bash
./scripts/build-web.sh
# Compiles crates/openuu-web into ./deploy/cloudflare-worker/public/web/pkg/
# Preview locally: python3 -m http.server 8080 -d deploy/cloudflare-worker/public
```

### Local relay test

```bash
cargo run --release --manifest-path tools/relay-bench/Cargo.toml -- 5000 16 72
cargo run --release --manifest-path tools/relay-bench/Cargo.toml -- 5000 24 72 2000 adaptive
cargo run --release --manifest-path tools/relay-bench/Cargo.toml -- 5000 24 72 2000 legacy
cargo run --release --manifest-path tools/relay-bench/Cargo.toml -- 5000 20 239 5000 original
cargo run --release --manifest-path tools/relay-bench/Cargo.toml -- 5000 16 269 5000 desktop 214
cargo run --release --manifest-path tools/relay-bench/Cargo.toml -- 5000 16 269 5000 retina
```

This starts a local Iroh relay with direct paths disabled. The first three arguments set each peer's upload limit in kbit/s, duration in seconds and added round-trip delay in milliseconds. The fourth changes the limit for the middle third of the run. Only the proxy knows the bandwidth schedule. The default `adaptive` mode uses Auto. The `legacy` mode models the previous hint-driven encoder. Both `original` and `desktop` send an Original request to the host. The former uses the available video budget and the latter sends small delta frames at up to 6 fps. The optional sixth argument sets the size of a 1080p keyframe in KiB (default 72). The `retina` mode runs the same quiet desktop test with a 1920 × 1080 logical desktop at 2× scale, capped at a 2560 × 1440 video frame. The keyframe size scales with pixel count.

Compare received frame latency, frame rate, longest gap, missing frames, broken reference chains and final quality together. The synthetic video source charges a keyframe scaled to each new resolution. Timing runs from submission to receipt and excludes capture, encoding, decoding and display.

### Local P2P tests

```bash
cargo test -p openuu-core --lib -- wan:: webrtc
cargo test --release --manifest-path tools/relay-bench/Cargo.toml --test direct_upgrade
node --test deploy/cloudflare-worker/test/browser-stun.test.mjs
```

The first command checks STUN response validation, dual-stack address selection and WebRTC fallback. The second connects two loopback peers through a local relay, waits for a direct path, then verifies control and video after shutting down the relay. The third checks browser selection, caching and signaling using simulated ICE events. These checks do not measure success rates across real routers.

**Isolate STUN for debugging.** Set `OPENUU_STUN_MODE=self-hosted` when building both native peers to query only `openuu-relay.1kb.ren:3478`. This also applies to the native WebRTC host. The standalone browser client has its own selector. A lost request is retried once within the original timeout. One server cannot establish whether mappings vary by destination, so NAT type may show as unknown. Relay fallback and background P2P attempts remain enabled. Omit the variable or set it to `auto` and rebuild to restore the default pool.

To check public STUN reachability on the current network, run `cargo test -p openuu-core --lib public_stun_health -- --ignored --nocapture`. This optional test contacts the configured providers over UDP. It prints per-provider status, time including DNS, and the winner of a separate parallel check, without displaying your mapped address. A timeout describes only the tested path.

### Repository Layout
- `crates/openuu-core`: cross-platform Rust core (multi-path racing transport, TLS 1.3 + Ed25519 auth, pure-Rust `str0m` WebRTC P2P host upgrade)
- `crates/openuu-linux`: native Linux (X11 & Wayland) GTK4 + GStreamer client and host (`XComposite`, `xdg-desktop-portal`, PipeWire, plus `apps/linux/gnome-extension` for GNOME Wayland single-window mode)
- `crates/openuu-web`: WebAssembly (`wasm32-unknown-unknown`) client core (`iroh`, `rustls-rustcrypto`, RFC 9001 QUIC crypto, Protobuf codec)
- `crates/openuu-coord`: 9-digit device-code signaling server
- `crates/openuu-cli`: CLI for connectivity testing and debugging
- `proto/openuu.proto`: cross-platform Protobuf v3 control protocol (H.264 / HEVC)
- `apps/macos`: macOS app (SwiftUI + AppKit + ScreenCaptureKit + VideoToolbox)
- `apps/windows`: Windows app (.NET 8 WPF + Win32/DWM + DXGI + Media Foundation)
- `apps/ohos`: HarmonyOS NEXT universal client for PC (`2in1`), Tablet and Phone (ArkTS + ArkUI + N-API C++ + OH_VideoDecoder)
- `apps/ios`: iOS / iPadOS app (SwiftUI + UIKit + VideoToolbox)
- `apps/android`: Android app (Kotlin + Jetpack Compose + MediaCodec)
- `deploy/`: Docker Compose, Cloudflare Workers, the website, and the static Web Client (`deploy/cloudflare-worker/public/web/`)

</details>

---

## Acknowledgments

Special thanks to **Snug**. OpenUU's mobile interaction design, including adaptive window fitting, one-finger inertial scrolling and the layered phone navigation, draws directly on Snug's interaction model.

---

## Code signing policy

Free code signing provided by [SignPath.io](https://signpath.io/), certificate by [SignPath Foundation](https://signpath.org/).

- **Code signing policy & team roles**: See [`CODE_SIGNING_POLICY.md`](./CODE_SIGNING_POLICY.md).
- **Privacy policy**: This program will not transfer any information to other networked systems unless specifically requested by the user or the person installing or operating it. See [`PRIVACY.md`](./PRIVACY.md).

---

## Community & Announcements

- **Official Channels Only**: Repository ([github.com/onekb/OpenUU](https://github.com/onekb/OpenUU)), Website ([openuu.1kb.ren](https://openuu.1kb.ren/)), and Contact ([GitHub Issues](https://github.com/onekb/OpenUU/issues) only). OpenUU has **never** been listed on the Apple App Store — beware of fake apps and scams. Aside from official channels, all other platforms, accounts, or groups are unrelated to this project.
- **In-App Announcements**: Starting with `v0.10.0`, the macOS and Windows desktop apps support built-in official Markdown announcements for release highlights, service notices, and tips.
- **Join the Official Group**: To verify authenticity and keep QR codes out of the repository, download the desktop client from [openuu.1kb.ren](https://openuu.1kb.ren/) and click the **Community / Join Group** button in the **bottom-left corner** of the sidebar — only the group and group owner obtained there are official.

---

## Feedback and License

If OpenUU is useful to you, a Star on GitHub helps. Bug reports, platform requests and technical proposals are welcome in [Issues](https://github.com/onekb/OpenUU/issues). For security and supply-chain audit reasons, external pull requests aren't accepted (see [#5](https://github.com/onekb/OpenUU/issues/5)).

Released under the [MIT License](./LICENSE).

---

## Star History

<a href="https://www.star-history.com/#onekb/OpenUU&type=date">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=onekb/OpenUU&type=date&theme=dark" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/chart?repos=onekb/OpenUU&type=date" />
   <img alt="Star History Chart" src="https://api.star-history.com/chart?repos=onekb/OpenUU&type=date" />
 </picture>
</a>
