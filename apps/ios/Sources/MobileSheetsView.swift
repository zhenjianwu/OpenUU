import SwiftUI
import UIKit

// MARK: - Compact PIN Prompt Sheet (240pt)

struct PinPromptSheet: View {
    let hostName: String
    var isReauth: Bool = false
    let onConfirm: (String) -> Void

    @ObservedObject private var lang = AppLanguageManager.shared
    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""
    @State private var isPinRevealed = false
    @FocusState private var isPinFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.f("pin.connect_to", hostName))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(OpenUUTheme.textPrimary)

            Text(L10n.t(isReauth ? "pin.reauth_desc" : "pin.prompt_desc"))
                .font(.system(size: 12.5))
                .foregroundStyle(OpenUUTheme.textSecondary)

            HStack(spacing: 6) {
                Group {
                    if isPinRevealed {
                        TextField(L10n.t("pin.field_placeholder"), text: $pin)
                    } else {
                        SecureField(L10n.t("pin.field_placeholder"), text: $pin)
                    }
                }
                .font(.system(size: 15, design: .monospaced))
                .foregroundStyle(OpenUUTheme.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($isPinFocused)
                .submitLabel(.go)
                .onSubmit { onConfirm(pin.trimmingCharacters(in: .whitespacesAndNewlines)) }

                Button {
                    isPinRevealed.toggle()
                } label: {
                    Image(systemName: isPinRevealed ? "eye.slash" : "eye")
                        .font(.system(size: 14))
                        .foregroundStyle(OpenUUTheme.textSecondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, 12)
            .padding(.trailing, 8)
            .padding(.vertical, 8)
            .background(OpenUUTheme.elevated, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(OpenUUTheme.hairline, lineWidth: 0.5)
            )

            HStack(spacing: 10) {
                Button(L10n.t("btn.cancel")) {
                    dismiss()
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(OpenUUTheme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(OpenUUTheme.elevated, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(OpenUUTheme.hairline, lineWidth: 0.5)
                )
                .buttonStyle(.plain)

                Button(L10n.t("btn.connect")) {
                    onConfirm(pin.trimmingCharacters(in: .whitespacesAndNewlines))
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(OpenUUTheme.background)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(OpenUUTheme.primaryCTA, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 20)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(OpenUUTheme.surface.ignoresSafeArea())
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                isPinFocused = true
            }
        }
    }
}

// MARK: - Device Editor Sheet

struct DeviceEditorSheet: View {
    @ObservedObject private var lang = AppLanguageManager.shared
    @Environment(\.dismiss) private var dismiss
    let existing: ManagedRemoteDevice?
    let onSave: (String, String, UInt16, String, Bool, String) -> Void

    @State private var alias: String
    @State private var target: String
    @State private var port: String
    @State private var password: String
    @State private var isPasswordRevealed: Bool = false
    @State private var isFavorite: Bool
    @State private var notes: String

    init(
        existing: ManagedRemoteDevice?,
        onSave: @escaping (String, String, UInt16, String, Bool, String) -> Void
    ) {
        self.existing = existing
        self.onSave = onSave
        _alias = State(initialValue: existing?.alias ?? "")
        _target = State(initialValue: DeviceCodeFormatter.formatInput(existing?.target ?? ""))
        _port = State(initialValue: "\(existing?.port ?? OpenUUConstants.defaultPort)")
        _password = State(initialValue: existing?.savedPassword ?? "")
        _isFavorite = State(initialValue: existing?.isFavorite ?? false)
        _notes = State(initialValue: existing?.notes ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(L10n.t("editor.section_host")) {
                    TextField(L10n.t("editor.alias_placeholder"), text: $alias)
                    TextField(L10n.t("editor.target_placeholder"), text: $target)
                        .font(.system(.body, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: target) { _, newVal in
                            let formatted = DeviceCodeFormatter.formatInput(newVal)
                            if formatted != newVal { target = formatted }
                        }
                    TextField(L10n.t("editor.port_placeholder"), text: $port)
                        .keyboardType(.numberPad)
                    HStack {
                        Group {
                            if isPasswordRevealed {
                                TextField(L10n.t("editor.pw_placeholder"), text: $password)
                            } else {
                                SecureField(L10n.t("editor.pw_placeholder"), text: $password)
                            }
                        }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                        Button {
                            isPasswordRevealed.toggle()
                        } label: {
                            Image(systemName: isPasswordRevealed ? "eye.slash" : "eye")
                                .foregroundStyle(OpenUUTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listRowBackground(OpenUUTheme.surface)

                Section(L10n.t("editor.section_pref")) {
                    Toggle(L10n.t("editor.pin_toggle"), isOn: $isFavorite)
                        .tint(OpenUUTheme.liveDot)
                    TextField(L10n.t("editor.notes_placeholder"), text: $notes)
                }
                .listRowBackground(OpenUUTheme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(OpenUUTheme.background.ignoresSafeArea())
            .navigationTitle(existing == nil ? L10n.t("editor.add_title") : L10n.t("editor.edit_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("btn.cancel")) { dismiss() }
                        .foregroundStyle(OpenUUTheme.textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("btn.save")) {
                        let p = UInt16(port) ?? OpenUUConstants.defaultPort
                        onSave(alias, DeviceCodeFormatter.sanitizeForUse(target), p, password, isFavorite, notes)
                        dismiss()
                    }
                    .foregroundStyle(OpenUUTheme.textPrimary)
                    .disabled(DeviceCodeFormatter.sanitizeForUse(target).isEmpty)
                }
            }
        }
    }
}

// MARK: - Settings & Logs Sheet

struct SettingsLogsSheet: View {
    @ObservedObject var viewModel: MobileSessionViewModel
    @ObservedObject private var lang = AppLanguageManager.shared
    @Environment(\.dismiss) private var dismiss

    @State private var coordURL = OpenUUConstants.defaultCoordURL
    @State private var relayURL = OpenUUConstants.defaultRelayURL
    @State private var relayToken = ""
    @State private var allowInsecureTLS = false
    @State private var wanSaveMessage: String?
    @State private var copiedDeployPrompt = false

    private static let githubRepoURL = "https://github.com/onekb/OpenUU"
    private static var selfHostAIPrompt: String {
        L10n.t("settings.selfhost_prompt")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(L10n.t("lang.section_title")) {
                    Picker(L10n.t("lang.picker_label"), selection: $lang.selection) {
                        ForEach(AppLanguage.allCases) { option in
                            Text(option.displayName).tag(option)
                        }
                    }
                }
                .listRowBackground(OpenUUTheme.surface)

                Section(L10n.t("settings.section_identity")) {
                    if let id = viewModel.identity {
                        LabeledContent(L10n.t("settings.device_name"), value: id.device_name)
                        LabeledContent(L10n.t("settings.device_code")) {
                            HStack(spacing: 8) {
                                Text(id.formatted_code)
                                    .font(.callout.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(OpenUUTheme.textPrimary)
                                Button {
                                    UIPasteboard.general.string = id.device_code
                                } label: {
                                    Image(systemName: "doc.on.doc")
                                        .font(.caption)
                                        .foregroundStyle(OpenUUTheme.textSecondary)
                                }
                            }
                        }
                        LabeledContent(
                            L10n.t("settings.coord_status"),
                            value: id.coord_status.isEmpty ? L10n.t("settings.ready") : L10n.translateCoreMessage(id.coord_status)
                        )
                    } else {
                        Text(L10n.t("settings.reading_identity"))
                            .foregroundStyle(OpenUUTheme.textSecondary)
                    }
                }
                .listRowBackground(OpenUUTheme.surface)

                Section {
                    Toggle(L10n.t("tail.enable"), isOn: Binding(
                        get: { viewModel.tailscaleMode != 0 },
                        set: { viewModel.setTailscaleMode($0 ? 1 : 0) }
                    ))
                    if viewModel.tailscaleMode != 0 {
                        Toggle(L10n.t("tail.only"), isOn: Binding(
                            get: { viewModel.tailscaleMode == 2 },
                            set: { viewModel.setTailscaleMode($0 ? 2 : 1) }
                        ))
                    }
                } header: {
                    Text("Tailscale")
                } footer: {
                    Text(L10n.t("tail.hint") + (viewModel.tailscaleMode == 0 ? "" :
                        " " + L10n.t(viewModel.tailscaleMode == 2 ? "tail.strict" : "tail.auto")))
                }
                .tint(OpenUUTheme.liveDot)
                .listRowBackground(OpenUUTheme.surface)

                Section(L10n.t("settings.section_wan")) {
                    TextField(L10n.t("settings.coord_url"), text: $coordURL)
                        .font(.system(.callout, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField(L10n.t("settings.relay_url"), text: $relayURL)
                        .font(.system(.callout, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField(L10n.t("settings.relay_token"), text: $relayToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .tint(OpenUUTheme.liveDot)
                    Toggle(L10n.t("settings.insecure_tls"), isOn: $allowInsecureTLS)
                        .tint(OpenUUTheme.liveDot)

                    HStack {
                        Button(L10n.t("settings.save_wan")) {
                            let cfg = WanConfigModel(
                                coord_url: coordURL.trimmingCharacters(in: .whitespacesAndNewlines),
                                relay_url: relayURL.trimmingCharacters(in: .whitespacesAndNewlines),
                                relay_auth_token: relayToken.trimmingCharacters(in: .whitespacesAndNewlines),
                                allow_insecure_tls: allowInsecureTLS
                            )
                            viewModel.saveWanConfig(cfg)
                            wanSaveMessage = L10n.t("settings.saved")
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { wanSaveMessage = nil }
                        }
                        .fontWeight(.semibold)
                        .foregroundStyle(OpenUUTheme.textPrimary)

                        Spacer()
                        if let msg = wanSaveMessage {
                            Text(msg)
                                .font(.caption)
                                .foregroundStyle(OpenUUTheme.liveDot)
                        }
                    }
                }
                .listRowBackground(OpenUUTheme.surface)

                Section(L10n.t("settings.section_prefs")) {
                    Picker(L10n.t("settings.default_quality"), selection: $viewModel.streamQualityPreset) {
                        ForEach(StreamQualityPreset.allCases) { preset in
                            Text(preset.shortLabel).tag(preset)
                        }
                    }
                    Picker(L10n.t("snug.default_layout"), selection: $viewModel.windowLayoutMode) {
                        ForEach(RemoteWindowLayoutMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    Picker(
                        L10n.t("settings.default_touch"),
                        selection: Binding(
                            get: { viewModel.touchMode },
                            set: { viewModel.setUserTouchMode($0, persistDefault: true) }
                        )
                    ) {
                        ForEach(TouchControlMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    Picker(L10n.t("settings.fit_mode"), selection: $viewModel.videoFitMode) {
                        ForEach(VideoFitMode.allCases) { mode in
                            Text(mode.fullLabel).tag(mode)
                        }
                    }
                    .onChange(of: viewModel.videoFitMode) { _, newMode in
                        viewModel.videoRenderer.setVideoFitMode(newMode)
                    }
                    Toggle(L10n.t("settings.pin_tabbar"), isOn: $viewModel.pinLandscapeTabBar)
                        .tint(OpenUUTheme.liveDot)
                    Toggle(L10n.t("settings.debug_hud"), isOn: $viewModel.showDebugHUD)
                        .tint(OpenUUTheme.liveDot)
                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            viewModel.showGestureGuide = true
                        }
                    } label: {
                        Label(L10n.t("settings.gesture_guide"), systemImage: "hand.draw")
                            .foregroundStyle(OpenUUTheme.textPrimary)
                    }
                }
                .listRowBackground(OpenUUTheme.surface)

                Section(L10n.t("snug.section_title")) {
                    Stepper(
                        value: Binding(
                            get: { viewModel.windowDensityPercent },
                            set: { viewModel.setWindowDensityPercent($0) }
                        ),
                        in: 75...150,
                        step: 5
                    ) {
                        HStack {
                            Text(L10n.t("snug.density_label"))
                            Spacer()
                            Text(L10n.f("snug.density_width_hint", viewModel.windowDensityPercent, viewModel.estimatedRemoteLogicalWidthPt))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(OpenUUTheme.textSecondary)
                        }
                    }
                    Picker(L10n.t("snug.height_policy"), selection: $viewModel.heightOverflowPolicy) {
                        ForEach(MobileHeightOverflowPolicy.allCases) { policy in
                            Text(policy.label).tag(policy)
                        }
                    }
                    Toggle(
                        L10n.t("snug.switch_restore"),
                        isOn: Binding(
                            get: { !viewModel.deferRestoreUntilDisconnect },
                            set: { viewModel.deferRestoreUntilDisconnect = !$0 }
                        )
                    )
                    .tint(OpenUUTheme.liveDot)
                    Toggle(L10n.t("snug.follow_rotate"), isOn: $viewModel.followOrientationResize)
                        .tint(OpenUUTheme.liveDot)
                    Picker(L10n.t("snug.disconnect_grace"), selection: $viewModel.disconnectGracePreset) {
                        ForEach(MobileDisconnectGracePreset.allCases) { preset in
                            Text(preset.label).tag(preset)
                        }
                    }
                    if !viewModel.layoutExcludedBundleIDs.isEmpty {
                        ForEach(viewModel.layoutExcludedBundleIDs, id: \.self) { bid in
                            HStack {
                                Text(bid)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(OpenUUTheme.textSecondary)
                                    .lineLimit(1)
                                Spacer()
                                Button(L10n.t("btn.revoke"), role: .destructive) {
                                    viewModel.removeExcludedApp(bid)
                                }
                                .font(.caption)
                                .foregroundStyle(OpenUUTheme.destructive)
                            }
                        }
                    }
                }
                .listRowBackground(OpenUUTheme.surface)

                if let trusted = viewModel.identity?.trusted_peers, !trusted.isEmpty {
                    Section(L10n.f("settings.trusted_hosts", trusted.count)) {
                        ForEach(trusted) { peer in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(peer.device_name.isEmpty ? "Mac" : peer.device_name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(OpenUUTheme.textPrimary)
                                    Text(peer.formattedCode.isEmpty ? peer.device_id : peer.formattedCode)
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(OpenUUTheme.textSecondary)
                                }
                                Spacer()
                                Button(L10n.t("btn.revoke"), role: .destructive) {
                                    viewModel.removeTrustedPeer(deviceID: peer.device_id)
                                }
                                .font(.caption)
                                .foregroundStyle(OpenUUTheme.destructive)
                            }
                        }
                    }
                    .listRowBackground(OpenUUTheme.surface)
                }

                Section(L10n.t("settings.section_update")) {
                    LabeledContent(L10n.t("settings.current_ver")) {
                        HStack(spacing: 6) {
                            Text(MobileAppVersion.display)
                                .font(.system(.subheadline, design: .monospaced))
                                .foregroundStyle(OpenUUTheme.textSecondary)
                            if MobileAppVersion.isBeta {
                                MobileBetaVersionTag()
                            }
                        }
                    }
                    LabeledContent(L10n.t("settings.update_status"), value: viewModel.updater.statusSummary)
                    Picker(L10n.t("settings.update_policy"), selection: $viewModel.updater.policy) {
                        ForEach(MobileUpdatePolicy.allCases) { p in
                            Text(p.label).tag(p)
                        }
                    }
                    Picker(L10n.t("settings.update_channel"), selection: $viewModel.updater.channel) {
                        ForEach(MobileUpdateChannel.allCases) { ch in
                            Text(ch.label).tag(ch)
                        }
                    }
                    HStack {
                        Button(viewModel.updater.isChecking ? L10n.t("settings.checking") : L10n.t("settings.check_now")) {
                            Task { await viewModel.updater.checkForUpdates(manual: true) }
                        }
                        .fontWeight(.semibold)
                        .foregroundStyle(OpenUUTheme.textPrimary)
                        .disabled(viewModel.updater.isChecking)

                        Spacer()

                        if viewModel.updater.releaseInfo != nil {
                            Button(viewModel.updater.hasAvailableUpdate ? L10n.t("settings.view_upgrade") : L10n.t("settings.view_notes")) {
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                    viewModel.updater.showingUpdateSheet = true
                                }
                            }
                            .font(.subheadline)
                            .foregroundStyle(viewModel.updater.hasAvailableUpdate ? OpenUUTheme.warning : OpenUUTheme.textSecondary)
                        }
                    }
                }
                .listRowBackground(OpenUUTheme.surface)

                Section(L10n.t("settings.section_selfhost")) {
                    Button {
                        UIPasteboard.general.string = Self.selfHostAIPrompt
                        copiedDeployPrompt = true
                        if let url = URL(string: Self.githubRepoURL) {
                            UIApplication.shared.open(url)
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                            copiedDeployPrompt = false
                        }
                    } label: {
                        HStack {
                            Label(
                                copiedDeployPrompt ? L10n.t("settings.selfhost_copied") : L10n.t("settings.selfhost_btn"),
                                systemImage: copiedDeployPrompt ? "checkmark.circle" : "arrow.up.right.square"
                            )
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(copiedDeployPrompt ? OpenUUTheme.liveDot : OpenUUTheme.textPrimary)
                            Spacer()
                        }
                    }
                }
                .listRowBackground(OpenUUTheme.surface)

                Section {
                    if viewModel.logs.isEmpty {
                        Text(L10n.t("settings.no_logs"))
                            .font(.caption)
                            .foregroundStyle(OpenUUTheme.textSecondary)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 4) {
                                ForEach(Array(viewModel.logs.reversed().enumerated()), id: \.offset) { _, line in
                                    Text(line)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(OpenUUTheme.textSecondary)
                                        .textSelection(.enabled)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 220)
                    }
                } header: {
                    HStack {
                        Text(L10n.f("settings.live_logs", viewModel.logs.count))
                        Spacer()
                        Button(L10n.t("btn.copy")) {
                            UIPasteboard.general.string = viewModel.logs.joined(separator: "\n")
                        }
                        .font(.caption)
                        .foregroundStyle(OpenUUTheme.textPrimary)
                        Button(L10n.t("btn.clear")) {
                            viewModel.clearLogs()
                        }
                        .font(.caption)
                        .foregroundStyle(OpenUUTheme.destructive)
                    }
                }
                .listRowBackground(OpenUUTheme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(OpenUUTheme.background.ignoresSafeArea())
            .navigationTitle(L10n.t("settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("btn.done")) { dismiss() }
                        .foregroundStyle(OpenUUTheme.textPrimary)
                }
            }
            .onAppear {
                let cfg = viewModel.wanConfig
                coordURL = cfg.coord_url
                relayURL = cfg.relay_url
                relayToken = cfg.relay_auth_token ?? ""
                allowInsecureTLS = cfg.allow_insecure_tls
            }
        }
    }
}

// MARK: - Gesture Guide Sheet

struct GestureGuideSheet: View {
    @ObservedObject private var lang = AppLanguageManager.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section(L10n.t("gesture.sec1")) {
                    gestureRow(icon: "hand.tap", title: L10n.t("gesture.g1_t"), detail: L10n.t("gesture.g1_d"))
                    gestureRow(icon: "hand.tap", title: L10n.t("gesture.g2_t"), detail: L10n.t("gesture.g2_d"))
                    gestureRow(icon: "hand.point.up.left", title: L10n.t("gesture.g3_t"), detail: L10n.t("gesture.g3_d"))
                    gestureRow(icon: "contextualmenu.and.cursorarrow", title: L10n.t("gesture.g4_t"), detail: L10n.t("gesture.g4_d"))
                    gestureRow(icon: "cursorarrow.click.2", title: L10n.t("gesture.g5_t"), detail: L10n.t("gesture.g5_d"))
                    gestureRow(icon: "hand.draw", title: L10n.t("gesture.g6_t"), detail: L10n.t("gesture.g6_d"))
                }
                .listRowBackground(OpenUUTheme.surface)

                Section(L10n.t("gesture.sec2")) {
                    gestureRow(icon: "hand.raised", title: L10n.t("gesture.g7_t"), detail: L10n.t("gesture.g7_d"))
                    gestureRow(icon: "hand.point.up.braille", title: L10n.t("gesture.g8_t"), detail: L10n.t("gesture.g8_d"))
                    gestureRow(icon: "arrow.up.left.and.arrow.down.right", title: L10n.t("gesture.g9_t"), detail: L10n.t("gesture.g9_d"))
                    gestureRow(icon: "arrow.up.and.down.and.arrow.left.and.right", title: L10n.t("gesture.g10_t"), detail: L10n.t("gesture.g10_d"))
                }
                .listRowBackground(OpenUUTheme.surface)

                Section(L10n.t("gesture.sec3")) {
                    gestureRow(icon: "keyboard", title: L10n.t("gesture.g11_t"), detail: L10n.t("gesture.g11_d"))
                    gestureRow(icon: "menubar.rectangle", title: L10n.t("gesture.g12_t"), detail: L10n.t("gesture.g12_d"))
                    gestureRow(icon: "macwindow.on.rectangle", title: L10n.t("gesture.g13_t"), detail: L10n.t("gesture.g13_d"))
                }
                .listRowBackground(OpenUUTheme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(OpenUUTheme.background.ignoresSafeArea())
            .navigationTitle(L10n.t("gesture.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("btn.got_it")) { dismiss() }
                        .foregroundStyle(OpenUUTheme.textPrimary)
                }
            }
        }
    }

    private func gestureRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(OpenUUTheme.textPrimary)
                .frame(width: 28, height: 28)
                .background(OpenUUTheme.keycap, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(OpenUUTheme.hairline, lineWidth: 0.5)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(OpenUUTheme.textPrimary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(OpenUUTheme.textSecondary)
            }
        }
        .padding(.vertical, 2)
    }
}
