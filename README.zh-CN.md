<p align="center">
  <img src="./apps/macos/Resources/BrandMark.png" width="92" alt="OpenUU Logo" />
</p>

<h1 align="center">OpenUU</h1>

<p align="center">
  <a href="./README.md">English</a> · <b>简体中文</b> · <a href="https://openuu.1kb.ren">官网</a>
</p>

<p align="center">
  <b>免费开源的远程控制工具：可以把另一台电脑上的单个软件，作为一个真正的窗口放到你的屏幕上。</b>
</p>

<p align="center">
  <a href="https://github.com/onekb/OpenUU/releases/latest"><img src="https://img.shields.io/github/v/release/onekb/OpenUU?style=flat-square&color=18181b&label=Release" alt="Latest Release" /></a>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT-3f3f46?style=flat-square" alt="MIT License" /></a>
  <a href="https://github.com/onekb/OpenUU/stargazers"><img src="https://img.shields.io/github/stars/onekb/OpenUU?style=flat-square&color=18181b" alt="GitHub Stars" /></a>
</p>

<p align="center">
  <b><a href="https://github.com/onekb/OpenUU/releases/latest">下载客户端</a></b> ·
  <b><a href="https://openuu.1kb.ren/web/">在浏览器中打开 →</a></b> ·
  <a href="#窗口独立远程">窗口独立远程</a> ·
  <a href="#手机端snug-风格触控工作台">手机端</a> ·
  <a href="#桌面端">桌面端</a> ·
  <a href="#快速上手">快速上手</a> ·
  <a href="#支持平台与下载">支持平台</a> ·
  <a href="#浏览器网页客户端">网页版</a> ·
  <a href="#核心功能">核心功能</a> ·
  <a href="#自建私有节点">自建节点</a> ·
  <a href="#从源码构建">源码构建</a>
</p>

> [!IMPORTANT]
> **官方渠道与防骗声明（[#66](https://github.com/onekb/OpenUU/issues/66)）**
> - **开源仓库**：[https://github.com/onekb/OpenUU](https://github.com/onekb/OpenUU) · **官方网站**：[https://openuu.1kb.ren/](https://openuu.1kb.ren/)
> - **唯一联络方式**：仅支持 [GitHub Issues](https://github.com/onekb/OpenUU/issues)
> - **官方交流群**：群组信息仅可在从官网下载的桌面客户端内的 **「加入群聊」** 入口获取，这才是正确的官方群与群主。
> - **防骗提醒**：本项目**从未在苹果 Apple App Store 上架过**，谨防上当受骗。除上述官方渠道外，其他任何应用、网站、账号及群组与本项目皆无关系。

<p align="center">
  <img src="./docs/images/single-window-zh.png" alt="OpenUU 窗口独立远程：其他电脑上的软件与本地窗口并排摆在同一块屏幕上" width="100%" />
</p>

---

## 窗口独立远程

大多数远程桌面工具，会把对方电脑的整块屏幕装进一个窗口里：多出一条菜单栏、多出一个程序坞或任务栏，文字被缩小，想用某个软件还得先点进这个框，再在里面翻找。

OpenUU 可以只传一个软件窗口。它按原尺寸出现在你的桌面上，摆在本地软件旁边，用起来和其他窗口没有区别。需要整块屏幕时，一键切到整屏桌面。

| | 传统远程桌面 | OpenUU 窗口独立远程 |
| :--- | :--- | :--- |
| **看到的内容** | 整块远端屏幕，缩放进一个框 | 只有你打开的窗口，原尺寸显示 |
| **切换软件** | 先点进远控框，再在里面找软件 | 每个软件有独立的程序坞或任务栏图标，`Cmd+Tab` 直接切过去 |
| **多台设备** | 一个远控窗口对应一块屏幕 | 多台 Mac、Windows 电脑、Linux 电脑和安卓设备的窗口放在同一块屏幕上 |
| **在浏览器里** | 所有画面都在一个标签页里 | 每个软件都能弹出成独立的系统窗口，或用画中画置顶 |

日常用起来是这样的：

- **只拉需要的那个窗口。** 从 Mac、Windows 电脑、Linux 电脑或安卓设备上拉出单个软件，摆在本地软件旁边。
- **macOS：独立的程序坞图标。** 每个远端软件都会出现在 `Cmd+Tab` 和调度中心里，有未读角标，点通知就能打开。
- **Windows：独立的任务栏按钮。** 每个远端软件使用独立的 `AppUserModelID`，不会被合并到 OpenUU 名下。
- **Linux：原生支持 X11 与 GNOME Wayland。** 基于 GTK4 + GStreamer 原生窗口呈现；X11 下通过 `XComposite` 直接抓取单窗口，GNOME Wayland 下通过 `xdg-desktop-portal` + PipeWire 与配套 GNOME Shell 扩展实现单窗口与整屏远控。
- **鸿蒙 HarmonyOS NEXT：PC、平板与手机三端通用。** 一套原生 ArkTS + N-API 应用同时适配鸿蒙 PC（独立无边框多窗口工作台、毛玻璃极简悬浮胶囊条、动态任务栏应用图标与未读角标、文件拖出到桌面）以及鸿蒙平板与手机（自适应触控画布与虚拟功能键盘）。
- **浏览器：弹出窗口与画中画。** 在[网页版](https://openuu.1kb.ren/web/)里，任意软件都能弹出成独立的系统窗口，尺寸与远端窗口 1:1 一致；也可以用画中画置顶。
- **缩放和打字都像本地软件。** 拖动窗口边缘，远端窗口实时跟着改尺寸；打字用的是你本机的输入法。
- **剪贴板和文件跨机器互通。** 文字和图片双向同步；从公司 Mac 的访达里拖一个文件，可以直接丢进家里 Mac 上的聊天软件。
- **单个软件的声音。** 只传这个软件的 48 kHz 立体声，可选远控期间被控端自动静音。
- **多台设备并排。** 同时连接多台 Mac、Windows 电脑、Linux 电脑和安卓设备（含安卓多窗口应用），把它们的窗口摆在同一块屏幕上。

---

## 手机端：Snug 风格触控工作台

在 iOS、Android 和支持触控的手机浏览器上，OpenUU 默认使用 Snug 风格的触控工作台，专门为「用手机操作电脑」设计。

- **竖屏分层导航。** 手机（`< 600pt/dp`）顶部是 **40pt 窗口胶囊**，显示当前窗口的应用图标和窗口数量；点一下打开「窗口 + 应用资源库」切换面板，左右轻扫直接切窗。底部是 **44pt 拇指输入 Dock**，放着 `触控手势`、`窗口布局`、`键盘`、`右键` 和 `更多`。平板与宽屏（`≥ 600pt/dp`）使用单行三段式导航栏：`导航区 | 窗口 Tab 区 | 工具区`。
- **被控端原物理屏就地适配。** 在 **「Snug 自适应窗口」** 模式下，macOS 或 Windows 被控端会把当前窗口按手机比例调整尺寸，**仍留在它原来所在的物理显示器上**，绝不把已打开的窗口挪到虚拟屏。会跳过 macOS 原生全屏空间；电脑前有人手动拖动或缩放窗口时自动让出控制。窗口原尺寸和字号缩放步数写入防崩溃账本（`mobile_viewport_restore.json`），在切窗、断开或异常退出后下次启动时自动还原。
- **窗口布局与触控手势互相独立。** 窗口布局可选 `Snug 自适应窗口` 或 `保持原窗口布局`（完全不改动被控端窗口）；触控手势可选 `单指滚动`（60/120 Hz 惯性滚动，滑行中轻点即停、不会误点）、`虚拟触控板` 或 `直接触控`。两者可以任意组合，会话中随时切换。
- **可调的 Snug 参数。** 在会话控制面板或全局设置中调整：`75%–150%` 视野密度（`85% / 100% / 125%` 预设，`5%` 步进并实时预览逻辑宽度）、屏幕高度不足策略（`等比缩放` 或 `保持宽度`）、切窗时还原（1.5 秒防抖）或断开时统一还原、跟随设备旋转、断线还原宽限期（`立即 / 15s / 60s`）、单应用「保持原布局」排除名单、`A− / 100% / A+` 远端字号缩放，以及 **「立即还原被控端所有窗口」**。
- **手机端应用资源库。** **「运行中」** 按实时最近使用顺序排列，支持常用置顶，列出每个应用的全部窗口（含最小化、全屏和其他桌面空间的窗口），可新建窗口、关闭、退出、强制退出。**「全部应用」** 可以直接冷启动已安装的软件（macOS 应用目录、Windows 开始菜单快捷方式）。搜索支持中文全拼和首字母（`wx` → 微信）。

<details>
<summary><b>触控手势一览（iOS 与 Android）</b></summary>

<br />

| 手势 | 功能 |
| :--- | :--- |
| **单击 / 双击** | 鼠标左键单击 / 双击 |
| **单指滑动（单指滚动模式）** | 原生 1:1 连续像素惯性滚动（滑行中轻点即刻急停、不误触点击） |
| **长按到震动后拖动** | 按住左键拖拽（框选文字、拖窗口、拖滑块/文件，放大时也可用） |
| **长按后松开 / 双指轻点** | 鼠标右键 |
| **双指捏合与平移** | `1.0×` – `5.0×` 缩放；单指滚动模式放大后双指平移视野，单指继续滚动内容 |
| **三指轻点** | 显示或收起键盘与快捷键栏 |
| **三指上下滑** | 展开或收起顶部窗口栏 / 切换沉浸全屏 |

</details>

---

## 桌面端

macOS、Windows 与 Linux 桌面端同时包含控制端与被控端，内置 10 种界面语言。

- **6 项侧边栏**（Linux 为 5 项）。日常使用：`远程控制`、`设备列表`、`链路检测`；配置与管理：`安全与权限`（系统权限、Windows 服务状态、信任设备）、`网络与日志`（寻址与中继配置、日志；Linux 合并于`设置`）、`设置`（语言、开机自启、画质、音频与键鼠协同、软件更新）。
- **开机自启、自动开启被控与 macOS 菜单栏常驻模式。** macOS 通过 `SMAppService` 注册登录项，支持驻留顶部菜单栏并在关闭所有窗口后隐藏 Dock 图标（开机自启时静默无窗口运行）；Windows 在服务模式下切换服务启动类型，便携模式下使用最高权限的登录计划任务。另有独立开关在应用启动时自动开启被控，无人值守的电脑重启后即可连接。
- **白话版「链路检测」。** 在不打断现有会话的前提下探测目标设备，用通俗的话说明连接路径（局域网 / P2P / 中继）、延迟、抖动、丢包、帧率节奏和画面清晰度；每台设备的检测报告单独保存。双端对比 **NAT 类型**（`锥形 NAT` / `对称型 NAT4` / `UDP 受限`）与 **公网 IPv6** 状态。一键复制 AI 提示词，用来开启路由器 IPv6 / UPnP，或为 `Clash / Mihomo / Surge / Sing-box / v2rayN` 添加 `DIRECT` 直连与 Fake-IP 绕过规则。
- **Windows `SYSTEM` 服务与锁屏控制。** 可选的 `OpenUUService` 以 `NT AUTHORITY\SYSTEM` 身份运行被控端，开机即启动，并在 `Win+L` 锁屏和 UAC 弹窗之间自动跟随输入桌面，可以远程唤醒锁屏并输入密码或 PIN。可在安装向导或 **设置** 中安装。

---

## 快速上手

1. **在被控设备上开启「允许控制」**（Mac、Windows 电脑、Linux 电脑或安卓设备）。macOS 首次使用时授予**屏幕录制**和**辅助功能**权限；Windows 无需额外设置。Linux 的 X11 开箱即用；GNOME Wayland 通过系统「屏幕共享」门户授权，单窗口模式另需可选的配套 GNOME Shell 扩展。
2. **在控制端发起连接。** 使用原生 OpenUU 客户端（Mac、Windows、Linux、鸿蒙 HarmonyOS NEXT、iOS 或 Android），或在浏览器打开 [openuu.1kb.ren/web](https://openuu.1kb.ren/web/)。控制端不用安装任何东西；被控设备仍需安装 OpenUU。
   - **同一局域网**：选择自动发现的设备，输入访问密码。
   - **跨公网**：输入被控端显示的 9 位设备码和访问密码，或粘贴 `openuu://` 连接串。
3. **打开单个软件窗口或整屏桌面。** 已信任的设备再次连接时无需输入密码。

**STUN 自动选优。** 原生核心在同一个 UDP 端口并发探测 OpenUU 官方节点（`openuu-relay.1kb.ren:3478`）和五家第三方服务，通常优先使用最先返回的有效公网映射。若两个节点看到的公网 IP 不同，原生端会在剩余探测时间内优先选择两个节点都确认的相同公网 IP 和端口。网页在连接期间并行测量 WebRTC 候选，优先选两家最快响应的服务，结果只保存在内存中，最长三分钟，换网后清除。若探测尚未完成，网页可先用完整候选列表开始协商。协商期间仍可使用中继。

**macOS 或 Windows 本机运行代理或 VPN 时。** 如果连接总是走中继，可在**网络与日志 → 允许 P2P 通过物理网卡直连**中开启该选项，保存后重启 OpenUU。Windows 如已启用后台服务，请一并重启服务。新装和旧版升级均默认关闭。开启后，STUN 服务器和对端可能看到真实公网 IP。如果所有流量都必须经过 VPN，请保持关闭。

OpenUU 最多尝试三个物理网卡 IPv4 地址，校验 STUN 回包后，用相同的本地地址和 UDP 端口建立原生 QUIC 连接。探测或绑定失败时自动回退到系统路由。若系统为 Cloudflare 的 STUN 域名返回 Fake-IP，开启此选项后可通过 Cloudflare 加密 DNS 查询该域名。仅用自建 STUN 的构建不会发起此查询。OpenUU 不修改系统路由、代理规则或路由器设置。强制隧道、上游网关或运营商 NAT 仍可能阻止直连。被控端切换网络导致原网卡失效时，可等会话结束后重启被控模式，重新选择网卡。

**中继自动切换 P2P。** 原生控制端在中继期间持续尝试直连，成功后原会话自动切换。Android 左下角显示线路优化进度，最长 60 秒。成功或超时提示在 3 秒后消失，超时后保持中继并继续在后台重试。全程使用中继的会话结束后，空闲控制端会在下次连接时重新探测。正在监听的被控端会原地刷新网络信息，保留其他连接。

**锁原画。** 在原生客户端的画质菜单选择「锁原画」，可让被控端在网络变差或中继切换到直连时保持原画档的分辨率。长边最高 2560 像素，受源画面、设备和编码器限制。窗口大小或屏幕方向变化时会重新计算尺寸。带宽不足时降低帧率并调整码率，极弱网络下可能只有每秒 1 帧，图像仍可能有压缩失真。需要两端均支持此模式。选择「原画」或「自动」可恢复自适应分辨率。

**中继画质自适应。** 单路中继下，「原画」按源画面比例编码，长边最高 2560 像素。码率上限从 1.2 Mbps 起步，1.5 秒后升至 2.6 Mbps，3.5 秒后升至 4.9 Mbps。高延迟或桌面变化少不会单独触发降分辨率。发送阻塞、丢帧或视频持续积压时，画质可暂时降低。首帧可能需要更长时间才能显示，实际尺寸和码率受源画面、设备和用户设置限制。「自动」起步长边最高 1280 像素。多窗口共享带宽，切换到直连后解除中继限制。

如果连接卡顿或一直走中继，可以在桌面端打开 **「链路检测」** 查看原因。

---

## 支持平台与下载

各平台预编译包发布在 [**GitHub Releases**](https://github.com/onekb/OpenUU/releases/latest)，每个版本附带 `SHA256SUMS.txt`。浏览器网页版无需下载。

| 平台 | 角色 | 安装包 / 入口 | 系统要求 |
| :--- | :--- | :--- | :--- |
| **macOS（Apple Silicon 与 Intel）** | 控制端 & 被控端 | `OpenUU-*-macOS-arm64.dmg`（Apple Silicon）<br />`OpenUU-*-macOS-x86_64.dmg`（Intel） | macOS 14.0+；支持窗口独立远程、整屏桌面、开机自启与启动后自动开启被控 |
| **Windows (64 位)** | 控制端 & 被控端 | `OpenUU-*-Windows-x64-Setup.exe`（安装版）<br />`OpenUU-*-Windows-x64.zip`（便携版） | Windows 10 / 11 64 位；可选安装 `SYSTEM` 后台服务（锁屏解锁、UAC 控制），服务与便携模式均支持开机自启与启动后自动开启被控 |
| **Linux (X11 & Wayland)** | 控制端 & 被控端 | `OpenUU-*-Linux-amd64.deb` / `arm64.deb`<br />`OpenUU-*-Linux-*.tar.gz` | Linux Mint 22.3+（X11）与 Ubuntu 24.04 / 26.04+（GNOME Wayland）；X11 原生支持 `XComposite` 单窗与整屏，Wayland 支持标准 `xdg-desktop-portal` 整屏及配套 GNOME 单窗增强扩展 |
| **鸿蒙 HarmonyOS NEXT（PC / 平板 / 手机）** | 控制端 | [华为应用市场公开测试](https://openuu.1kb.ren/#harmonyos)<br />`OpenUU-*-HarmonyOS-unsigned-arm64.hap` | HarmonyOS NEXT（鸿蒙 PC `2in1`、平板、手机，`arm64`）；PC 端支持独立多窗口工作台，平板与手机支持自适应触控工作台 |
| **Android** | 控制端 & 被控端 | `OpenUU-*-Android-arm64.apk` | Android 8.0+（`arm64-v8a`）；被控端提供基础（整屏）与多窗口（按应用）两种模式 |
| **iOS / iPadOS** | 控制端 | `OpenUU-*-iOS-unsigned.ipa` | iOS 17.0+；未签名 IPA，需自签安装 |
| **Web 浏览器** | 控制端 | [openuu.1kb.ren/web](https://openuu.1kb.ren/web/)<br />`OpenUU-*-Web-Client.zip`（自托管包） | Chrome / Edge / Safari 26+ / Firefox；画中画与 PWA 需 Chrome / Edge 116+。被控设备需安装 OpenUU。 |

> **首次打开时的系统安全提示。** OpenUU 目前没有付费的 Apple Developer 或 Microsoft EV 代码签名证书，首次打开时系统可能弹出警告。全部源码都在本仓库，你可以[自行构建](#从源码构建)；如果只是当控制端用，也可以直接用[网页版](https://openuu.1kb.ren/web/)，完全不用下载安装包。

<details>
<summary><b>Windows：SmartScreen 提示「Windows 已保护你的电脑」</b></summary>

<br />

运行 `OpenUU-*-Windows-x64-Setup.exe`，或解压 `.zip` 后打开 `OpenUU.exe`。如果出现 SmartScreen，点击 **「更多信息」** → **「仍要运行」**。无需额外安装运行库。被控模式以管理员权限运行以捕获并操作管理员窗口，并可在安装向导或**设置**中一键启用可选的**后台系统服务（`SYSTEM`）**，支持无人值守开机自启、`Win+L` 锁屏界面输入密码解锁以及 UAC 安全桌面弹窗操作。

</details>

<details>
<summary><b>macOS：「已损坏，无法打开」或「无法验证开发者」</b></summary>

<br />

打开 `.dmg`，把 **OpenUU.app** 拖入 `应用程序`，然后在终端清除隔离标记：

```bash
xattr -cr /Applications/OpenUU.app
```

也可以打开 **系统设置 → 隐私与安全性**，点击 **「仍要打开」**。首次开启被控模式时，请授予**屏幕录制**与**辅助功能**权限；如需无人值守，可在**设置**中启用**开机自动启动**与**启动后自动开启被控远程**。

</details>

<details>
<summary><b>Linux：<code>.deb</code> 安装包与 <code>.tar.gz</code> 便携版（X11 与 GNOME Wayland）</b></summary>

<br />

Ubuntu、Debian、Linux Mint 上安装 `.deb`（ARM64 机器请用 `OpenUU-*-Linux-arm64.deb`），然后在应用菜单中打开 **OpenUU**：

```bash
sudo apt install ./OpenUU-*-Linux-amd64.deb
```

其他发行版可解压便携版（ARM64 请用 `OpenUU-*-Linux-arm64.tar.gz`），直接运行其中的程序：

```bash
mkdir openuu && tar -xzf OpenUU-*-Linux-x86_64.tar.gz -C openuu
./openuu/bin/openuu
```

- **X11**：窗口独立远程（基于 `XComposite`）与整屏桌面开箱即用。
- **GNOME Wayland**：整屏桌面通过 `xdg-desktop-portal` + PipeWire 实现，首次使用时 GNOME 会请你选择要共享的屏幕。窗口独立远程依赖随包附带的配套 GNOME Shell 扩展，OpenUU 会自动安装并启用；如果 GNOME Shell 尚未加载，注销并重新登录一次即可。

</details>

<details>
<summary><b>鸿蒙 HarmonyOS NEXT（PC / 平板 / 手机）：华为应用市场公测与未签名 HAP 自签</b></summary>

<br />

推荐访问官网 [**openuu.1kb.ren/#harmonyos**](https://openuu.1kb.ren/#harmonyos) 直接加入**华为应用市场公开测试**（免开发者模式一键安装）。开发者也可下载 `OpenUU-*-HarmonyOS-unsigned-arm64.hap`（仅使用普通系统权限、无受限 ACL），修改 `bundleName` 后使用免费华为开发者调试证书自签安装（官网提供一键复制 AI 自动自签名提示词）。

</details>

<details>
<summary><b>Android：「安装未知应用」提示</b></summary>

<br />

APK 通过 GitHub Releases 分发而不是应用商店，系统询问时请允许安装未知来源应用。

</details>

<details>
<summary><b>iOS / iPadOS：自签安装未签名 IPA</b></summary>

<br />

用 **AltStore**、**SideStore**、**Sideloadly** 或 **TrollStore**（国内也可用**爱思助手**等工具）安装 `OpenUU-*-iOS-unsigned.ipa`，或通过 Xcode 直接装到设备。使用免费 Apple ID 自签时，需在 **设置 → 通用 → VPN 与设备管理** 中信任开发者证书，并每 7 天重新签名（TrollStore 安装的不会过期）。

</details>

---

## 浏览器网页客户端

<p align="center">
  <img src="./docs/images/web-client-zh.png" alt="OpenUU 浏览器网页客户端：WebRTC P2P 直连会话与弹出的独立软件窗口" width="100%" />
</p>

- **控制端什么都不用装。** 在借来的电脑、受公司管控的电脑或 ChromeOS 上打开 [openuu.1kb.ren/web](https://openuu.1kb.ren/web/) 就能远控，关掉标签页即断开。被连接的电脑仍需运行原生 OpenUU 被控端。
- **WebRTC P2P 直连。** 浏览器先通过现有的信令和中继节点完成鉴权，再把画面和键鼠切换到 WebRTC UDP 直连。局域网、IPv6 和大多数家庭宽带下不占中继流量；双对称 NAT 下继续走加密中继。
- **弹出窗口、画中画与 PWA。** 任意软件或整屏桌面都能拆成独立的系统窗口，尺寸与远端一致，拖边实时同步缩放。可用 Document Picture-in-Picture 置顶（Chrome / Edge 116+），也可以安装为 PWA，去掉地址栏。
- **硬件解码与完整输入。** WebCodecs H.264 与 HEVC（不支持时自动回退 H.264），立体声音频与被控端静音，中文输入法直接打字，剪贴板同步，拖拽传文件，以及快捷键栏（`⌘W`、`⌘C`、`⌘V`、`⌘Tab`、`⌘Space`、`Esc`）。

---

## 核心功能

- **60 FPS 硬件视频与远端音频。** H.264 / HEVC 硬件编解码最高 **60 FPS**，没有付费档位。48 kHz 立体声音频，无需虚拟声卡。
- **直连与中继回退。** 原生客户端并发尝试局域网 QUIC、公网 IPv6 和 IPv4 直连以及 UDP 打洞。需要中继时默认使用 OpenUU 中继，也可使用你配置的中继，连接期间仍可切换到直连。浏览器仍在收集 WebRTC 候选地址时，可以先通过已有连接接收画面，后台继续协商直连。
- **不需要自己的服务器。** 无需注册账号，默认通过公共寻址与中继节点即可跨网连接；网页版复用同一套节点，不需要额外的 TURN 或信令服务器。如果希望全部跑在自己的基础设施上，两项服务都可以[自建](#自建私有节点)。
- **手机端触控工作台。** iOS、Android 与手机浏览器上的 Snug 风格触控工作台，被控端在原物理屏就地适配窗口。详见[手机端](#手机端snug-风格触控工作台)。
- **跨系统快捷键。** macOS、Windows 与 Linux 之间自动映射 `Ctrl` 与 `⌘ Command`。
- **10 种语言，稳定版与测试版通道。** 五个原生客户端（macOS、Windows、Linux、Android 与 iOS）和官网支持简体中文、繁体中文、英语、日语、韩语、德语、西班牙语、法语、葡萄牙语（巴西）和俄语，切换无需重启。网页版支持简体中文和英语。可在设置中选择 **稳定版** 或 **测试版（Beta）** 更新通道。
- **端到端安全。** TLS 1.3 + Ed25519 信道绑定鉴权、零知识密码证明（浏览器里走 WebRTC DTLS）、连续输错密码自动封禁、信任设备白名单，以及可选的虚拟副屏隔离。

---

## 自建私有节点

OpenUU 默认使用公共节点，开箱即可跨公网连接，不需要先准备服务器。如果想运行自己的信令和中继服务器，有两种方案：

1. **Cloudflare Workers + D1**：无服务器部署，Cloudflare 免费额度即可。详见 [`deploy/cloudflare-worker/README.md`](./deploy/cloudflare-worker/README.md)。
2. **云服务器 Docker Compose**：1 核 1 GB 的服务器即可运行。详见 [`deploy/README.md`](./deploy/README.md)。

自建中转仍使用同一组公共 STUN 节点，无需额外部署 STUN 或开放 UDP 3478。收到探测请求的 STUN 节点可以看到请求来源的 IP 和 UDP 端口。

桌面端 **「网络与日志」** 中内置了 AI 部署提示词，可以复制给 Claude Code、Cursor 或 Antigravity，让它带你完成配置。

---

## 常见问题

- **用网页版时，被控电脑还需要安装 OpenUU 吗？**
  需要。网页版只是控制端。被连接的 Mac、Windows 电脑、Linux 电脑或安卓设备必须运行 OpenUU 并开启被控模式（WebRTC P2P 直连升级需要 v0.8.0 及以上）。
- **安卓被控端能单独传某个应用吗？**
  可以，在被控端的多窗口模式下，每个应用都作为独立窗口传输。基础模式传输整块屏幕。
- **我用 Linux、Intel Mac 或 ChromeOS，能用什么？**
  Linux 和 Intel Mac 都已在 [GitHub Releases](https://github.com/onekb/OpenUU/releases/latest) 提供原生控制端与被控端：Linux 提供 `amd64` / `arm64` 的 `.deb` 安装包和 `.tar.gz` 便携版（支持 X11 与 GNOME Wayland），Intel Mac 使用 `OpenUU-*-macOS-x86_64.dmg`。ChromeOS，或任何不想安装软件的电脑，可以用[网页版](https://openuu.1kb.ren/web/)作为控制端。
- **开了 Clash / Surge 的 TUN 模式后，局域网连接走了中继。**
  把控制端和被控端都升级到 **v0.8.0 及以上**，新版本直接读取物理网卡，不再依赖 TUN 的默认路由。macOS 上还要在 **本地网络** 权限中允许 OpenUU。
- **怎么试用测试版，或者切回稳定版？**
  在任意原生客户端打开 **设置 → 检查更新 → 更新通道**，选择 **稳定版（推荐）** 或 **测试版（Beta）**。测试版会在版本号旁显示 `BETA` 标记，对应的稳定版发布后可以直接升级回去。

---

## 从源码构建

传输与协议核心是跨平台共享的 Rust 代码（`openuu-core`），各平台在其上分别实现原生界面和硬件编解码管线。

<details>
<summary><b>前置依赖、构建命令与仓库结构</b></summary>

### 前置依赖
- **所有平台**：Rust 工具链（`rustup` / `cargo`）
- **macOS / iOS**：Xcode 15+（Swift 工具链与 iOS SDK）
- **Windows**：.NET 8 SDK（`x64`）；可选安装 [Inno Setup 6](https://jrsoftware.org/isinfo.php) 以生成 `Setup.exe`（未安装时自动跳过）
- **Linux**：GTK 4 与 Libadwaita（`libgtk-4-dev`、`libadwaita-1-dev`）、GStreamer 1.0（`libgstreamer1.0-dev`、`libgstreamer-plugins-base1.0-dev`）、D-Bus（`libdbus-1-dev`）、PipeWire / PulseAudio（`libpulse-dev`）、Wayland（`libwayland-dev`）及 X11 开发头文件（`libx11-dev`、`libxcomposite-dev`、`libxdamage-dev`、`libxfixes-dev`、`libxtst-dev`、`libxrandr-dev`）
- **Android**：JDK 21、Android SDK 与 NDK（`ANDROID_HOME`）
- **网页客户端**：`rustup target add wasm32-unknown-unknown`、`wasm-bindgen-cli`，可选 `wasm-opt`（`binaryen`）

### 构建命令

**macOS 控制端 & 被控端**
```bash
./scripts/build-macos.sh
open ./build/OpenUU.app
```

**Android 和 iOS**

先在手机的 Tailscale 官方应用中连接到被控端所在的网络，并启用 MagicDNS。在 OpenUU 的 **设置 → Tailscale** 打开「使用系统 Tailscale」，输入 9 位设备码和 OpenUU 访问密码即可。自动模式保留局域网和 Iroh，勾选「新建远控连接仅用 Tailscale」后不再回退。实际走 Tailscale 时，会话显示 Tailscale 和延迟。详见[手机端设置](docs/tailscale.md#手机端设置)。

**macOS 和 Windows x64 可选 Tailscale 网络扩展**

打开 **设置 → Tailscale**。默认关闭，保留现有局域网和 Iroh 路径。已有 Tailscale 的用户选择 **系统客户端** 即可使用本机登录状态。可直接 **下载并安装** 独立组件，也可选择 **从文件安装** 对应版本和架构的插件，选择 **独立插件** 后通过 Tailscale 官网登录。插件作为独立节点入网，每次只启用一种接入方式。

在首页输入 9 位 OpenUU 设备码。勾选「新建远控连接仅用 Tailscale」后，优先使用本地信任记录，必要时通过已配置的寻址服务查询设备身份。远控和音视频只走 Tailscale。无法唯一匹配时，可选择设备或输入私网 IPv4、MagicDNS 名称。被控端须开启 OpenUU 被控服务，网络策略需允许其 UDP 端口（默认 39481）。使用原有 OpenUU 访问密码。**新建远控连接仅用 Tailscale** 只允许连接本机可见的私网设备，不改变被控端其他监听方式。详见[接入方式、路由和验证](docs/tailscale.md)。

Mac 和 Windows 的设备列表和并行操控工作台会按会话显示路径与延迟。Tailscale 连接显示「Tailscale 直连」或「Tailscale 中继」，Iroh 跨网连接显示「Iroh 直连」或「OpenUU 中继」。节点尚未报告路径时显示「Tailscale 确认中」。

可选插件需 Go 1.27.4 或更新版本及 Python 3。Apple Silicon 本地测试构建命令如下。

```bash
./scripts/build-tailscale-plugin.sh
MACOS_ARCH=arm64 OPENUU_ENABLE_TS_PLUGIN=1 ./scripts/build-macos.sh
./scripts/test-tailscale-provider.sh
./scripts/test-tailscale-plugin.sh
```

**Windows 控制端 & 被控端**

Windows 构建还需 Go 1.27.4 和 Python 3。构建脚本会单独生成可选插件。开发版请在设置中选「独立插件 → 从文件安装」，使用同一次构建生成的 `build\plugins\OpenUU-Tailscale-win-x64.exe`。OpenUU 桌面程序运行时，插件可用于控制和被控。若 Windows 服务已接管被控，请用系统 Tailscale 接受连接，插件仍可用于控制其他设备。

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\build-windows.ps1
.\build\OpenUU-Windows\OpenUU.exe
# 安装程序（需 Inno Setup 6）：.\build\OpenUU-Windows-x64-Setup.exe
# 便携版压缩包：               .\build\OpenUU-Windows-x64.zip
```

**Linux 控制端 & 被控端（X11 & Wayland）**
```bash
./scripts/build-linux.sh
# 产物：./build/linux/OpenUU-v*-Linux-amd64.deb（或 arm64.deb）及便携版 .tar.gz
# 无头 X11 + Wayland 端到端自动化验证：./scripts/verify-linux-e2e.sh
```

**鸿蒙 HarmonyOS NEXT 控制端（PC / 平板 / 手机）**
```bash
./scripts/build-ohos.sh
# 产物：./build/OpenUU-HarmonyOS-unsigned.hap
```

**Android 控制端 & 被控端**
```bash
./scripts/build-android.sh
# 产物：./build/OpenUU-Android.apk（传入 --all-abis 同时编译 arm64-v8a + x86_64）
```

**iOS / iPadOS 控制端**
```bash
./scripts/build-ios.sh
# 产物：./build/OpenUUMobile-iOS.app 与 ./build/OpenUUMobile-Sim.app
# 传入 --sim-only 只构建模拟器包
```

**网页客户端（WASM 内核）**
```bash
./scripts/build-web.sh
# 将 crates/openuu-web 编译到 ./deploy/cloudflare-worker/public/web/pkg/
# 本地预览：python3 -m http.server 8080 -d deploy/cloudflare-worker/public
```

### 本地中继测试

```bash
cargo run --release --manifest-path tools/relay-bench/Cargo.toml -- 5000 16 72
cargo run --release --manifest-path tools/relay-bench/Cargo.toml -- 5000 24 72 2000 adaptive
cargo run --release --manifest-path tools/relay-bench/Cargo.toml -- 5000 24 72 2000 legacy
cargo run --release --manifest-path tools/relay-bench/Cargo.toml -- 5000 20 239 5000 original
cargo run --release --manifest-path tools/relay-bench/Cargo.toml -- 5000 16 269 5000 desktop 214
cargo run --release --manifest-path tools/relay-bench/Cargo.toml -- 5000 16 269 5000 retina
```

测试在本机启动 Iroh 中继并禁用直连。前三个参数依次为每端上行带宽（kbit/s）、时长（秒）和附加往返延迟（毫秒）。第四个参数只改变中间三分之一时段的带宽。仅限速代理知道带宽设置。默认的 `adaptive` 使用「自动」档，`legacy` 模拟此前按拥塞通知退让的编码策略。`original` 和 `desktop` 都向被控端请求「原画」，前者按可用码率持续发送，后者以最高每秒 6 帧发送小增量帧。可选的第六个参数设置 1080p 关键帧的大小，单位为 KiB，默认为 72。`retina` 使用同样的小增量帧，模拟 1920 × 1080 逻辑桌面在 2 倍缩放下最高编码为 2560 × 1440 的场景。关键帧大小按像素数等比调整。

请同时比较已收帧延迟、收帧率、最长间隔、缺帧、参考帧断链和最终画质。测试使用合成视频负载，分辨率变化时会发送对应大小的关键帧。计时从视频帧提交到接收，不含采集、编解码和显示耗时。

### 本地 P2P 测试

```bash
cargo test -p openuu-core --lib -- wan:: webrtc
cargo test --release --manifest-path tools/relay-bench/Cargo.toml --test direct_upgrade
node --test deploy/cloudflare-worker/test/browser-stun.test.mjs
```

第一条命令检查 STUN 回包校验、双栈地址选择和 WebRTC 回退。第二条命令让两个回环端点经本地中继建连，等到切换为直连后关闭中继，验证原会话还能传输控制消息和视频。第三条命令模拟 ICE 事件，检查浏览器选优、缓存和信令顺序。这些检查无法衡量真实路由器之间的打洞成功率。

**调试时固定 STUN。** 构建两个原生端时都设置 `OPENUU_STUN_MODE=self-hosted`，即可只查询 `openuu-relay.1kb.ren:3478`。此设置也适用于原生端的 WebRTC 被控服务。独立网页控制端仍使用自己的选优逻辑。请求丢包时会在原超时时间内补发一次。单节点无法判断不同目标的映射是否一致，因此 NAT 类型可能显示为未知。中继兜底和后台打洞仍然启用。取消该变量或设为 `auto` 后重新构建即可恢复默认节点池。

需要检查当前网络的公网 STUN 可用性时，可运行 `cargo test -p openuu-core --lib public_stun_health -- --ignored --nocapture`。这项可选测试向配置的服务商发送 UDP 请求，逐个输出状态和包含 DNS 的耗时，再单独并发探测并显示优胜节点，不显示本机公网映射地址。超时只说明当前路径未获得有效响应。

### 仓库结构
- `crates/openuu-core`：Rust 跨平台核心（多路竞速传输、TLS 1.3 + Ed25519 鉴权、纯 Rust `str0m` WebRTC P2P 被控端直连升级）
- `crates/openuu-linux`：Linux（X11 & Wayland）原生 GTK4 + GStreamer 控制端与被控端（`XComposite`、`xdg-desktop-portal`、PipeWire，以及 `apps/linux/gnome-extension` GNOME Wayland 单窗扩展）
- `crates/openuu-web`：WebAssembly（`wasm32-unknown-unknown`）网页端内核（`iroh`、`rustls-rustcrypto`、RFC 9001 QUIC 加密、Protobuf 编解码）
- `crates/openuu-coord`：9 位设备码信令服务
- `crates/openuu-cli`：连通性测试与调试命令行工具
- `proto/openuu.proto`：跨平台 Protobuf v3 控制协议（H.264 / HEVC）
- `apps/macos`：macOS 应用（SwiftUI + AppKit + ScreenCaptureKit + VideoToolbox）
- `apps/windows`：Windows 应用（.NET 8 WPF + Win32/DWM + DXGI + Media Foundation）
- `apps/ohos`：鸿蒙 HarmonyOS NEXT 三端通用控制端，适配 PC（`2in1`）、平板与手机（ArkTS + ArkUI + N-API C++ + OH_VideoDecoder）
- `apps/ios`：iOS / iPadOS 应用（SwiftUI + UIKit + VideoToolbox）
- `apps/android`：Android 应用（Kotlin + Jetpack Compose + MediaCodec）
- `deploy/`：Docker Compose、Cloudflare Workers、官网，以及网页端静态文件（`deploy/cloudflare-worker/public/web/`）

</details>

---

## 致谢

特别感谢 **Snug**。OpenUU 手机端的交互方式，包括自适应窗口适配、单指惯性滚动和分层的手机导航，直接参考了 Snug 的交互设计。

---

## 代码签名政策（Code signing policy）

Free code signing provided by [SignPath.io](https://signpath.io/), certificate by [SignPath Foundation](https://signpath.org/)（免费代码签名由 SignPath.io 提供，证书由 SignPath Foundation 签发）。

- **代码签名政策与团队角色**：详见 [`CODE_SIGNING_POLICY.md`](./CODE_SIGNING_POLICY.md)。
- **隐私政策**：除非用户或安装/操作者明确请求，本程序不会向任何其他网络系统传输任何信息。详见 [`PRIVACY.md`](./PRIVACY.md)。

---

## 交流群与官方公告

- **官方渠道与防骗声明**：官方开源地址为 [github.com/onekb/OpenUU](https://github.com/onekb/OpenUU)，唯一官网为 [openuu.1kb.ren](https://openuu.1kb.ren/)，联络方式仅支持 [GitHub Issues](https://github.com/onekb/OpenUU/issues)。本项目**从未在苹果 App Store 上架过**，谨防上当受骗；除官方渠道外，其他与本项目皆无关系。
- **应用内公告**：自 `v0.10.0` 起，macOS 与 Windows 桌面端支持应用内官方 Markdown 公告，及时同步版本动态、服务通知与使用技巧。
- **加入交流群**：本 README 不直接放置二维码；请前往 [官网](https://openuu.1kb.ren/) 下载桌面客户端（macOS / Windows），通过客户端界面左下角的 **「加入群聊」** 入口获取群组信息，这才是正确的官方群与群主。

---

## 反馈与开源协议

如果 OpenUU 对你有用，欢迎在 GitHub 点个 Star。问题反馈、新平台适配需求和技术建议，请提交 [Issue](https://github.com/onekb/OpenUU/issues)。出于安全与供应链审计考虑，本仓库不接受外部 Pull Request（详见 [#5](https://github.com/onekb/OpenUU/issues/5)）。

本项目基于 [MIT License](./LICENSE) 发布。

---

## Star 趋势

<a href="https://www.star-history.com/#onekb/OpenUU&type=date">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=onekb/OpenUU&type=date&theme=dark" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/chart?repos=onekb/OpenUU&type=date" />
   <img alt="Star History Chart" src="https://api.star-history.com/chart?repos=onekb/OpenUU&type=date" />
 </picture>
</a>
