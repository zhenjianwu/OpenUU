import AppKit
import SwiftUI

// ============================================================================
// TAB 4: 安全与权限 (System Permissions + Trusted Devices)
// ============================================================================

struct SecurityAndPermissionsView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var lang = AppLanguageManager.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // 1. System Permissions
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        permissionRow(
                            ok: state.hasEffectiveScreenRecordingPermission,
                            title: L10n.t("settings.perm_screen"),
                            onGrant: {
                                state.openScreenRecordingSettings()
                            }
                        )
                        Divider()
                        permissionRow(
                            ok: state.hasDirectCapturePermission,
                            title: L10n.t("settings.perm_direct"),
                            onGrant: {
                                Task { await state.checkDirectCapturePermission() }
                            }
                        )
                        Divider()
                        permissionRow(
                            ok: state.hasAccessibilityPermission,
                            title: L10n.t("settings.perm_ax"),
                            onGrant: {
                                state.openAccessibilitySettings()
                            }
                        )
                    }
                    .padding(10)
                } label: {
                    HStack {
                        Text(L10n.t("settings.perms_group"))
                        Spacer()
                        Button(L10n.t("settings.recheck_btn")) {
                            state.refreshPermission()
                        }
                        .controlSize(.mini)
                    }
                }

                // 2. Trusted Devices Whitelist
                GroupBox(L10n.f("settings.trusted_group", state.trustedPeers.count)) {
                    if state.trustedPeers.isEmpty {
                        Text(L10n.t("settings.trusted_empty"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(state.trustedPeers) { peer in
                                HStack {
                                    Image(systemName: "checkmark.seal.fill")
                                        .foregroundStyle(.green)
                                    Text(peer.device_name)
                                        .font(.system(size: 12.5, weight: .semibold))
                                    if !peer.device_code.isEmpty {
                                        Text("(\(peer.formattedCode))")
                                            .font(.system(size: 11.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button(L10n.t("settings.revoke_trust")) {
                                        state.revokeTrustedPeer(peer)
                                    }
                                    .controlSize(.mini)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                        .padding(10)
                    }
                }
            }
            .padding(22)
        }
    }

    private func permissionRow(ok: Bool, title: String, onGrant: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? .green : .orange)
            Text(L10n.f("settings.perm_status_row", title, ok ? L10n.t("settings.perm_authorized") : L10n.t("settings.perm_unauthorized")))
                .font(.system(size: 12.5))
            Spacer()
            if !ok {
                Button(L10n.t("settings.grant_btn"), action: onGrant)
                    .controlSize(.small)
            }
        }
    }
}

// ============================================================================
// TAB 6: 设置 (Language / Startup / Video Quality / Synergy / Software Update)
// ============================================================================

struct GeneralSettingsView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var lang = AppLanguageManager.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // 1. Display Language
                GroupBox(L10n.t("lang.section_title")) {
                    HStack {
                        Text(L10n.t("lang.label"))
                            .frame(width: 128, alignment: .leading)
                        Picker("", selection: $lang.selection) {
                            ForEach(AppLanguage.allCases) { option in
                                Text(option.displayName).tag(option)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 240, alignment: .leading)
                        Spacer()
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                TailscaleSettings(state: state, provider: state.tailscale)

                // 2. Startup & Auto-Host
                GroupBox(L10n.t("settings.startup_group")) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Toggle(
                                L10n.t("settings.launch_at_login"),
                                isOn: Binding(
                                    get: { state.launchAtLogin },
                                    set: { state.setLaunchAtLogin($0) }
                                )
                            )
                            .toggleStyle(.checkbox)
                            Spacer()
                            if state.launchAtLoginRequiresApproval {
                                Button(L10n.t("settings.open_login_items_btn")) {
                                    state.openLoginItemsSettings()
                                }
                                .controlSize(.small)
                            }
                        }

                        if state.launchAtLoginRequiresApproval {
                            Text(L10n.t("settings.launch_at_login_approval_hint"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.orange)
                        }

                        Toggle(L10n.t("settings.auto_start_host"), isOn: $state.autoStartHostOnLaunch)
                            .toggleStyle(.checkbox)

                        Divider()
                            .padding(.vertical, 2)

                        Toggle(
                            L10n.t("settings.show_menubar_icon"),
                            isOn: Binding(
                                get: { state.showMenuBarIcon },
                                set: { state.setShowMenuBarIcon($0) }
                            )
                        )
                        .toggleStyle(.checkbox)

                        Toggle(
                            L10n.t("settings.hide_dock_in_bg"),
                            isOn: Binding(
                                get: { state.hideDockInBackground },
                                set: { state.setHideDockInBackground($0) }
                            )
                        )
                        .toggleStyle(.checkbox)

                        Text(L10n.t("settings.menubar_dock_hint"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onAppear {
                    state.refreshLaunchAtLoginStatus()
                }

                // 3. Frame Rate & Capture Mode
                GroupBox(L10n.t("settings.video_group")) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(L10n.t("settings.default_quality"))
                                .frame(width: 128, alignment: .leading)
                            VStack(alignment: .leading, spacing: 4) {
                                Picker("", selection: $state.defaultQualityMode) {
                                    ForEach(StreamQualityMode.allCases) { mode in
                                        Text(mode.shortLabel).tag(mode)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .frame(maxWidth: 420)
                                Text(state.defaultQualityMode.detailLabel)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }

                        HStack {
                            Text(L10n.t("settings.max_fps"))
                                .frame(width: 128, alignment: .leading)
                            Picker("", selection: $state.targetFPS) {
                                Text(L10n.t("settings.fps_30")).tag(30)
                                Text(L10n.t("settings.fps_45")).tag(45)
                                Text(L10n.t("settings.fps_60")).tag(60)
                            }
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 420)
                            Spacer()
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(L10n.t("settings.capture_scheme"))
                                    .frame(width: 128, alignment: .leading)
                                Picker("", selection: $state.captureScheme) {
                                    ForEach(AppState.CaptureScheme.allCases) { scheme in
                                        Text(scheme.label).tag(scheme)
                                    }
                                }
                                .labelsHidden()
                                if state.effectiveUseVirtualDisplay {
                                    Button(L10n.t("settings.return_main_display")) {
                                        state.returnWindowsToMainDisplay()
                                    }
                                    .controlSize(.small)
                                }
                            }
                            if state.captureScheme == .virtualDisplay {
                                Text(
                                    state.isVirtualDisplayFallbackForWan
                                        ? L10n.t("settings.scheme_virtual_wan_fallback_hint")
                                        : L10n.t("settings.scheme_virtual_lan_only_hint")
                                )
                                .font(.system(size: 11))
                                .foregroundStyle(state.isVirtualDisplayFallbackForWan ? Color.orange : Color.secondary)
                                .padding(.leading, 132)
                            }
                        }

                        Toggle(L10n.t("settings.dyn_res"), isOn: $state.dynamicResolutionBoost)
                            .toggleStyle(.checkbox)
                        Toggle(L10n.t("settings.debug_hud"), isOn: $state.showDebugHUD)
                            .toggleStyle(.checkbox)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // 4. Interaction, Audio & Multi-Host Sync
                GroupBox(L10n.t("settings.synergy_group")) {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(L10n.t("settings.remote_audio"), isOn: $state.remoteAudioEnabled)
                            .toggleStyle(.checkbox)
                        Toggle(L10n.t("settings.mute_host"), isOn: $state.muteHostAudioDuringRemote)
                            .toggleStyle(.checkbox)
                            .disabled(!state.remoteAudioEnabled)
                        Toggle(L10n.t("settings.clipboard_sync"), isOn: $state.clipboardSyncEnabled)
                            .toggleStyle(.checkbox)
                        Toggle(L10n.t("settings.notif_sync"), isOn: $state.notificationSyncEnabled)
                            .toggleStyle(.checkbox)
                        HStack(spacing: 24) {
                            Toggle(L10n.t("settings.silent_click"), isOn: $state.silentClickMode)
                                .toggleStyle(.checkbox)
                            Toggle(L10n.t("settings.hover_cursor"), isOn: $state.hoverCursorSync)
                                .toggleStyle(.checkbox)
                            Toggle(L10n.t("settings.prevent_sleep"), isOn: $state.preventDisplaySleep)
                                .toggleStyle(.checkbox)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // 5. Software Version & Auto-Update
                GroupBox(L10n.t("settings.update_group")) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Text(L10n.f("settings.current_version", AppVersion.display))
                                .font(.system(size: 12.5, weight: .semibold))
                            if AppVersion.isBeta {
                                BetaVersionTag()
                            }
                            Text("·  \(state.updater.statusSummary)")
                                .font(.system(size: 12))
                                .foregroundStyle(state.updater.hasAvailableUpdate ? .orange : .secondary)
                            Spacer()
                            if state.updater.releaseInfo != nil {
                                Button(state.updater.hasAvailableUpdate ? L10n.t("settings.view_update_btn") : L10n.t("settings.view_notes_btn")) {
                                    state.updater.showingUpdateSheet = true
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            Button(state.updater.isChecking ? L10n.t("settings.checking_btn") : L10n.t("settings.check_now_btn")) {
                                Task { await state.updater.checkForUpdates(manual: true) }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(state.updater.isChecking)
                        }

                        HStack {
                            Text(L10n.t("settings.auto_check_policy"))
                                .frame(width: 128, alignment: .leading)
                            Picker("", selection: $state.updater.policy) {
                                ForEach(UpdateCheckPolicy.allCases) { p in
                                    Text(p.label).tag(p)
                                }
                            }
                            .labelsHidden()
                            .frame(maxWidth: 320)
                            Spacer()
                        }

                        HStack {
                            Text(L10n.t("settings.update_channel"))
                                .frame(width: 128, alignment: .leading)
                            Picker("", selection: $state.updater.channel) {
                                ForEach(UpdateChannel.allCases) { ch in
                                    Text(ch.label).tag(ch)
                                }
                            }
                            .labelsHidden()
                            .frame(maxWidth: 320)
                            Spacer()
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(22)
        }
    }
}

// ============================================================================
// TAB 4: 网络与日志 (5-Layer WAN Config + Diagnostic Console)
// ============================================================================

struct NetworkAndLogsView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var lang = AppLanguageManager.shared
    @State private var copiedDeployPrompt = false
    // Connect and diagnostic actions also save their WAN configuration. Keep the
    // opt-in out of those requests until the user explicitly saves this page.
    @State private var directInterfaceDraft: Bool?

    static let githubRepoURL = "https://github.com/onekb/OpenUU"
    static var selfHostAIPrompt: String {
        L10n.t("net.selfhost_prompt")
    }

    private func copyPrompt(andOpenGitHub: Bool) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Self.selfHostAIPrompt, forType: .string)
        copiedDeployPrompt = true
        if andOpenGitHub, let url = URL(string: Self.githubRepoURL) {
            NSWorkspace.shared.open(url)
            state.statusLog = L10n.t("log.selfhost_copied_open")
        } else {
            state.statusLog = L10n.t("log.selfhost_copied_only")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            copiedDeployPrompt = false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupBox(L10n.t("net.config_group")) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(L10n.t("net.coord_label"))
                            .frame(width: 144, alignment: .leading)
                        TextField("https://openuu.1kb.ren", text: $state.wanCoordURL)
                            .font(.system(size: 12.5, design: .monospaced))
                            .textFieldStyle(.roundedBorder)
                    }
                    HStack {
                        Text(L10n.t("net.relay_label"))
                            .frame(width: 144, alignment: .leading)
                        TextField("https://openuu-relay.1kb.ren", text: $state.wanRelayURL)
                            .font(.system(size: 12.5, design: .monospaced))
                            .textFieldStyle(.roundedBorder)
                    }
                    HStack {
                        Text(L10n.t("net.token_label"))
                            .frame(width: 144, alignment: .leading)
                        TextField(L10n.t("net.token_placeholder"), text: $state.wanRelayAuthToken)
                            .font(.system(size: 12.5, design: .monospaced))
                            .textFieldStyle(.roundedBorder)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Toggle(L10n.t("net.direct_interface"), isOn: Binding(
                            get: { directInterfaceDraft ?? state.wanAllowDirectInterface },
                            set: { directInterfaceDraft = $0 }
                        ))
                        .toggleStyle(.checkbox)
                        Text(L10n.t("net.direct_interface_hint"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 20)
                    }
                    HStack(spacing: 16) {
                        Toggle(L10n.t("net.insecure_tls"), isOn: $state.wanAllowInsecureTLS)
                            .toggleStyle(.checkbox)
                        Spacer()
                        Button(L10n.t("net.use_public_btn")) {
                            state.wanCoordURL = "https://openuu.1kb.ren"
                            state.wanRelayURL = "https://openuu-relay.1kb.ren"
                            state.wanRelayAuthToken = AppState.defaultRelayToken
                            state.wanAllowInsecureTLS = false
                            if state.saveWanSettings() {
                                directInterfaceDraft = nil
                            }
                        }
                        .controlSize(.small)
                        Button(L10n.t("net.save_btn")) {
                            if state.saveWanSettings(allowDirectInterface: directInterfaceDraft) {
                                directInterfaceDraft = nil
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
                .padding(8)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.t("net.selfhost_desc"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    Button {
                        copyPrompt(andOpenGitHub: true)
                    } label: {
                        ScrollView {
                            Text(Self.selfHostAIPrompt)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                        }
                        .frame(height: 72)
                        .background(Color.accentColor.opacity(0.07))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .strokeBorder(Color.accentColor.opacity(0.28), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .help(L10n.f("net.selfhost_help", Self.githubRepoURL))
                }
                .padding(6)
            } label: {
                HStack(spacing: 8) {
                    Label(L10n.t("net.selfhost_title"), systemImage: "server.rack")
                        .font(.system(size: 12.5, weight: .semibold))
                    if copiedDeployPrompt {
                        Text(L10n.t("net.selfhost_copied"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.green)
                    }
                    Spacer()
                    Button(L10n.t("net.copy_prompt_only")) {
                        copyPrompt(andOpenGitHub: false)
                    }
                    .controlSize(.mini)
                    Button(L10n.t("net.copy_prompt_github")) {
                        copyPrompt(andOpenGitHub: true)
                    }
                    .controlSize(.mini)
                    .buttonStyle(.borderedProminent)
                }
            }

            HStack {
                Text(L10n.t("net.logs_title"))
                    .font(.system(size: 13.5, weight: .bold))
                Picker(L10n.t("net.log_level_label"), selection: $state.selectedLogLevel) {
                    ForEach(OpenUULogLevel.allCases, id: \.self) { level in
                        Text(level.label).tag(level)
                    }
                }
                .labelsHidden()
                .frame(width: 140)
                Spacer()
                Button(L10n.t("net.copy_report")) {
                    state.copyDiagnosticLogs()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                Button(L10n.t("net.open_log_dir")) {
                    state.revealLogFileInFinder()
                }
                .controlSize(.small)
                Button(L10n.t("btn.clear")) {
                    state.clearDiagnosticLogs()
                }
                .controlSize(.small)
            }

            let filteredEntries = state.logEntries.filter { $0.level >= state.selectedLogLevel }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(filteredEntries) { entry in
                            Text(entry.formatted)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(
                                    entry.level == .error
                                        ? .red
                                        : (entry.level == .warn ? .orange : (entry.level == .debug ? .secondary : .primary))
                                )
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(entry.id)
                        }
                    }
                    .padding(8)
                }
                .background(Color.black.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .onChange(of: filteredEntries.last?.id) { _, lastID in
                    if let lastID {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(22)
    }
}
