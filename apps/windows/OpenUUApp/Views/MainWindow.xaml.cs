using System.Collections.Specialized;
using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;

namespace OpenUU.Views;

using OpenUU.App;
using OpenUU.Client;
using OpenUU.Shared;

public partial class MainWindow : Window
{
    public const string GithubRepoUrl = "https://github.com/onekb/OpenUU";
    public static string SelfHostAiPrompt => L10n.T("net.selfhost_prompt");

    private const string FilterAll = "__all__";
    private const string FilterStarred = "__starred__";
    private const string FilterConnected = "__connected__";

    private readonly AppState _state;
    private readonly System.Windows.Threading.DispatcherTimer _connectingTickTimer;
    private SoftwareUpdateDialog? _activeUpdateDialog;
    private bool _syncingUi;
    private bool _wanFormDirty;
    private string _selectedGroupFilter = FilterAll;
    private bool _isDrawerCollapsed;
    private bool _isDraggingDrawerSplitter;
    private bool _isShowingAntiFraudDialog;
    private string? _lastLanPeersSignature;
    private string? _lastRecentStripSignature;
    private string? _lastGroupFilterSignature;
    private string? _lastDevicesStructuralSignature;
    private string? _lastDrawerTabsSignature;
    private string? _lastDrawerAppsSignature;
    private string? _lastDrawerActiveSessionId;
    private readonly Dictionary<string, ActiveSessionQuickCardRefs> _activeSessionCards = new(StringComparer.Ordinal);
    private readonly Dictionary<string, ManagedDeviceCardRefs> _managedDeviceCards = new(StringComparer.Ordinal);
    public bool AllowTrueClose { get; set; }

    private sealed class ActiveSessionQuickCardRefs
    {
        public required RemotePeerSession Session { get; set; }
        public required Border Card { get; init; }
        public required System.Windows.Shapes.Ellipse StatusDot { get; init; }
        public required TextBlock AliasText { get; init; }
        public required Border LinkBadgeBorder { get; init; }
        public required TextBlock LinkBadgeText { get; init; }
        public required TextBlock OpenWinText { get; init; }
        public required System.Windows.Controls.Button BtnAudio { get; init; }
        public required System.Windows.Controls.CheckBox ChkMuteHost { get; init; }
        public required System.Windows.Controls.Button BtnRefresh { get; init; }
        public required System.Windows.Controls.Button BtnDesk { get; init; }
        public required System.Windows.Controls.Button BtnDisc { get; init; }
        public required TextBlock StatusLine { get; init; }
        public required ScrollViewer AppsScroller { get; init; }
        public required StackPanel AppsRow { get; init; }
        public bool UpdatingUi { get; set; }
        public string? LastAppsSignature { get; set; }
    }

    private sealed class ManagedDeviceCardRefs
    {
        public required Border Card { get; init; }
        public required TextBlock AliasText { get; init; }
        public required TextBlock GroupTagText { get; init; }
        public required TextBlock TargetText { get; init; }
        public required System.Windows.Controls.Button StarBtn { get; init; }
        public required TextBlock StatusText { get; init; }
        public System.Windows.Controls.Button? SelectSessionBtn { get; init; }
    }

    public MainWindow(AppState state)
    {
        _state = state;
        _connectingTickTimer = new System.Windows.Threading.DispatcherTimer
        {
            Interval = TimeSpan.FromSeconds(1.0)
        };
        _connectingTickTimer.Tick += (_, _) =>
        {
            if (_state.QuickStatusSession?.IsConnecting == true || _state.ConnectedSessions.Any(s => s.IsConnecting))
                SyncAllFromState();
            else
                _connectingTickTimer.Stop();
        };
        _syncingUi = true;
        InitializeComponent();
        _state.Tailscale.Changed += RefreshTailscale;
        Closed += (_, _) => _state.Tailscale.Changed -= RefreshTailscale;
        RefreshTailscale();
        _syncingUi = false;

        if (IconCompositor.BrandSquircleIcon != null)
        {
            BrandLogoImage.Source = IconCompositor.BrandSquircleIcon;
            Icon = IconCompositor.BrandSquircleIcon;
        }

        DeployPromptText.Text = SelfHostAiPrompt;

        RebuildLocalizedCombos();
        SidebarVersionText.Text = AppVersion.Display;
        SettingsCurrentVerText.Text = L10n.F("upd.current_ver_full", AppVersion.Display);
        var betaVis = AppVersion.IsBeta ? Visibility.Visible : Visibility.Collapsed;
        SidebarBetaTag.Visibility = betaVis;
        SettingsBetaTag.Visibility = betaVis;

        _state.Updater.OnShowUpdateDialogRequested = _ =>
        {
            Dispatcher.BeginInvoke(() => ShowSoftwareUpdateDialog());
        };
        _state.Updater.OnRequestShutdownForUpdate = () =>
        {
            Dispatcher.BeginInvoke(() =>
            {
                AllowTrueClose = true;
                System.Windows.Application.Current.Shutdown();
            });
        };

        QuickTargetBox.SubmitRequested += () => _state.ConnectFromQuickInput(autoOpenDesktop: false);
        QuickTargetBox.TextChanged += (_, _) =>
        {
            if (!_syncingUi)
            {
                _state.QuickConnectTarget = QuickTargetBox.Text;
                _syncingUi = true;
                try
                {
                    if (QuickPasswordBox.Text != _state.QuickConnectPassword)
                        QuickPasswordBox.Text = _state.QuickConnectPassword;
                    if (QuickPasswordSecureBox.Password != _state.QuickConnectPassword)
                        QuickPasswordSecureBox.Password = _state.QuickConnectPassword;
                }
                finally
                {
                    _syncingUi = false;
                }
            }
        };

        SourceInitialized += (_, _) =>
        {
            IntPtr hwnd = new WindowInteropHelper(this).Handle;
            int roundPref = Win32Interop.DWMWCP_ROUND;
            Win32Interop.DwmSetWindowAttribute(hwnd, Win32Interop.DWMWA_WINDOW_CORNER_PREFERENCE, ref roundPref, sizeof(int));
        };

        StateChanged += (_, _) => UpdateMaxRestoreIcon();

        Loaded += (_, _) =>
        {
            _state.StartDiscovery();
            _state.Updater.StartScheduledChecks();
            _state.CommunityFeed.StartScheduledRefresh();
            SyncAllFromState();
            RefreshLogsBox();
        };

        Closing += OnMainWindowClosing;
        Closed += (_, _) => L10n.LanguageChanged -= OnLanguageChanged;

        L10n.LanguageChanged += OnLanguageChanged;
        _state.PropertyChanged += (_, _) => Dispatcher.BeginInvoke(SyncAllFromState);
        _state.StateMutated += () => Dispatcher.BeginInvoke(SyncAllFromState);
        _state.DeviceBook.DevicesChanged += () => Dispatcher.BeginInvoke(SyncAllFromState);
        _state.LogEntries.CollectionChanged += OnLogEntriesChanged;
    }

    private void RebuildLocalizedCombos()
    {
        bool prevSync = _syncingUi;
        _syncingUi = true;
        try
        {
            LanguageCombo.Items.Clear();
            foreach (var langOpt in Enum.GetValues<AppLanguage>())
                LanguageCombo.Items.Add(langOpt.GetDisplayName());
            LanguageCombo.SelectedIndex = (int)_state.SelectedLanguage;

            LogLevelCombo.Items.Clear();
            foreach (var level in Enum.GetValues<OpenUULogLevel>())
                LogLevelCombo.Items.Add(level.GetLabel());
            LogLevelCombo.SelectedIndex = (int)_state.SelectedLogLevel;

            UpdatePolicyCombo.Items.Clear();
            foreach (var pol in Enum.GetValues<UpdateCheckPolicy>())
                UpdatePolicyCombo.Items.Add(pol.GetLabel());
            UpdatePolicyCombo.SelectedIndex = (int)_state.Updater.Policy;

            UpdateChannelCombo.Items.Clear();
            foreach (var ch in Enum.GetValues<UpdateChannel>())
                UpdateChannelCombo.Items.Add(ch.GetLabel());
            UpdateChannelCombo.SelectedIndex = (int)_state.Updater.Channel;
        }
        finally
        {
            _syncingUi = prevSync;
        }
    }

    private void InvalidateDynamicSectionCaches()
    {
        _lastLanPeersSignature = null;
        _lastRecentStripSignature = null;
        _lastGroupFilterSignature = null;
        _lastDevicesStructuralSignature = null;
        _lastDrawerTabsSignature = null;
        _lastDrawerAppsSignature = null;
        _activeSessionCards.Clear();
        ActiveSessionsCardsPanel.Children.Clear();
        _managedDeviceCards.Clear();
        DevicesWrapPanel.Children.Clear();
    }

    private void OnLanguageChanged()
    {
        Dispatcher.BeginInvoke(() =>
        {
            DeployPromptText.Text = SelfHostAiPrompt;
            SettingsCurrentVerText.Text = L10n.F("upd.current_ver_full", AppVersion.Display);
            InvalidateDynamicSectionCaches();
            RefreshTailscale();
            RebuildLocalizedCombos();
            SyncAllFromState();
        });
    }

    private void OnMainWindowClosing(object? sender, System.ComponentModel.CancelEventArgs e)
    {
        // When Host mode or remote proxy windows are active and user clicks X on MainWindow,
        // hide to System Tray so ongoing remote control streams never drop accidentally!
        if (!AllowTrueClose && _state.IsAnyActive)
        {
            e.Cancel = true;
            Hide();
            _state.StatusLog = L10n.T("tray.minimized_log");
        }
    }

    private void SyncAllFromState()
    {
        if (_syncingUi) return;
        _syncingUi = true;
        try
        {
            // Navigation Tabs
            ApplyNavButtonStyle(NavRemoteBtn, _state.SelectedTab == SidebarTab.RemoteHome);
            ApplyNavButtonStyle(NavDevicesBtn, _state.SelectedTab == SidebarTab.DeviceList);
            ApplyNavButtonStyle(NavDiagnosticsBtn, _state.SelectedTab == SidebarTab.LinkDiagnostics);
            ApplyNavButtonStyle(NavSecurityBtn, _state.SelectedTab == SidebarTab.SecurityPermissions);
            ApplyNavButtonStyle(NavNetworkBtn, _state.SelectedTab == SidebarTab.NetworkLogs);
            ApplyNavButtonStyle(NavSettingsBtn, _state.SelectedTab == SidebarTab.GeneralSettings);

            PageRemoteHome.Visibility = _state.SelectedTab == SidebarTab.RemoteHome ? Visibility.Visible : Visibility.Collapsed;
            PageDeviceList.Visibility = _state.SelectedTab == SidebarTab.DeviceList ? Visibility.Visible : Visibility.Collapsed;
            PageLinkDiagnostics.Visibility = _state.SelectedTab == SidebarTab.LinkDiagnostics ? Visibility.Visible : Visibility.Collapsed;
            PageSecurityPermissions.Visibility = _state.SelectedTab == SidebarTab.SecurityPermissions ? Visibility.Visible : Visibility.Collapsed;
            PageNetworkLogs.Visibility = _state.SelectedTab == SidebarTab.NetworkLogs ? Visibility.Visible : Visibility.Collapsed;
            PageGeneralSettings.Visibility = _state.SelectedTab == SidebarTab.GeneralSettings ? Visibility.Visible : Visibility.Collapsed;

            PageHeaderTitle.Text = _state.HeaderTitle;
            PageHeaderSubtitle.Text = _state.HeaderSubtitle;
            TopAddDeviceBtn.Visibility = _state.ShowAddDeviceButton ? Visibility.Visible : Visibility.Collapsed;

            // Update Devices Count Badge in Sidebar
            if (NavDevicesBtn.Template.FindName("DevicesCountPill", NavDevicesBtn) is Border countPill &&
                NavDevicesBtn.Template.FindName("DevicesCountText", NavDevicesBtn) is TextBlock countTxt)
            {
                int total = _state.DeviceBook.Devices.Count;
                if (total > 0)
                {
                    countPill.Visibility = Visibility.Visible;
                    int online = _state.OnlineDeviceCount;
                    countTxt.Text = online > 0 ? $"{online}/{total}" : $"{total}";
                    countPill.Background = online > 0
                        ? (SolidColorBrush)FindResource("OnlineGreenSoft")
                        : new SolidColorBrush(System.Windows.Media.Color.FromRgb(226, 232, 240));
                    countTxt.Foreground = online > 0
                        ? (SolidColorBrush)FindResource("OnlineGreen")
                        : new SolidColorBrush(System.Windows.Media.Color.FromRgb(71, 85, 105));
                    countPill.ToolTip = L10n.F("sidebar.devices_badge_tip", online, total, _state.ConnectedHostCount);
                }
                else
                {
                    countPill.Visibility = Visibility.Collapsed;
                    countPill.ToolTip = null;
                }
            }

            TailService.Visibility = _state.Tailscale.Mode == TailMode.Plugin && _state.IsServiceModeActive
                ? Visibility.Visible : Visibility.Collapsed;

            // Sidebar Status Card
            SidebarHostDot.Fill = _state.IsHostRunning
                ? (SolidColorBrush)FindResource("OnlineGreen")
                : new SolidColorBrush(System.Windows.Media.Color.FromRgb(245, 158, 11));
            SidebarHostLabel.Text = _state.IsHostRunning ? L10n.T("sidebar.host_on") : L10n.T("sidebar.host_off");
            SidebarHostToggleBtn.Content = _state.IsHostRunning ? L10n.T("sidebar.stop") : L10n.T("sidebar.start");
            SidebarHostToggleBtn.Style = (Style)FindResource(_state.IsHostRunning ? "SecondaryButtonStyle" : "PrimaryButtonStyle");

            SidebarClientDot.Fill = _state.ConnectedHostCount > 0
                ? (SolidColorBrush)FindResource("AccentBrush")
                : new SolidColorBrush(System.Windows.Media.Color.FromRgb(148, 163, 184));
            SidebarClientSummary.Text = _state.SidebarSummaryText;
            SidebarDisconnectAllBtn.Visibility = _state.ConnectedHostCount > 0 ? Visibility.Visible : Visibility.Collapsed;

            // Bottom Status Bar
            BottomStatusDot.Fill = _state.IsAnyActive
                ? (SolidColorBrush)FindResource("OnlineGreen")
                : new SolidColorBrush(System.Windows.Media.Color.FromRgb(148, 163, 184));
            BottomStatusText.Text = _state.StatusLog;

            // Hero Card: Host
            MyDeviceCodeText.Text = _state.MyFormattedDeviceCode;
            if (HostPinBox.Text != _state.HostPin)
                HostPinBox.Text = _state.HostPin;
            HostPinBox.IsEnabled = !_state.IsHostRunning;
            HostPinBox.Visibility = _state.IsHostPasswordRevealed ? Visibility.Visible : Visibility.Collapsed;
            HostPinMaskedText.Text = _state.MaskedHostPin;
            HostPinMaskedText.Visibility = _state.IsHostPasswordRevealed ? Visibility.Collapsed : Visibility.Visible;
            TogglePinEyeBtn.Content = _state.IsHostPasswordRevealed ? "🙈" : "👁";
            RegenPinBtn.Visibility = _state.IsHostRunning ? Visibility.Collapsed : Visibility.Visible;

            HeroHostPillBtn.Content = _state.IsHostRunning ? L10n.T("home.host_running_btn") : L10n.T("home.host_start_btn");
            HeroHostPillBtn.Style = (Style)FindResource(_state.IsHostRunning ? "GreenButtonStyle" : "PrimaryButtonStyle");
            HostHeroCard.BorderBrush = _state.IsHostRunning
                ? (SolidColorBrush)FindResource("OnlineGreen")
                : (SolidColorBrush)FindResource("CardBorder");
            HostStoppedActionRow.Visibility = _state.IsHostRunning ? Visibility.Collapsed : Visibility.Visible;
            HostRunningActionRow.Visibility = _state.IsHostRunning ? Visibility.Visible : Visibility.Collapsed;

            string coordText = _state.IsHostRunning
                ? _state.CoordStatusText
                : L10n.T("home.host_idle_hint");
            if (!string.IsNullOrEmpty(_state.HostLinkBadge))
                coordText += $" · {_state.HostLinkBadge}";
            HostCoordStatusLabel.Text = coordText;

            // Hero Card: Quick Connect
            if (!QuickTargetBox.IsKeyboardFocused && QuickTargetBox.Text != _state.QuickConnectTarget)
                QuickTargetBox.Text = _state.QuickConnectTarget;
            if (!QuickPasswordBox.IsKeyboardFocused && QuickPasswordBox.Text != _state.QuickConnectPassword)
                QuickPasswordBox.Text = _state.QuickConnectPassword;
            if (!QuickPasswordSecureBox.IsKeyboardFocused && QuickPasswordSecureBox.Password != _state.QuickConnectPassword)
                QuickPasswordSecureBox.Password = _state.QuickConnectPassword;
            QuickPasswordBox.Visibility = _state.IsQuickPasswordRevealed ? Visibility.Visible : Visibility.Collapsed;
            QuickPasswordSecureBox.Visibility = _state.IsQuickPasswordRevealed ? Visibility.Collapsed : Visibility.Visible;
            ToggleQuickPwEyeBtn.Content = _state.IsQuickPasswordRevealed ? "🙈" : "👁";
            QuickBookPickerBtn.Visibility = _state.DeviceBook.Devices.Count > 0 ? Visibility.Visible : Visibility.Collapsed;

            bool anyConnecting = _state.QuickStatusSession?.IsConnecting == true || _state.ConnectedSessions.Any(s => s.IsConnecting);
            if (anyConnecting && !_connectingTickTimer.IsEnabled)
                _connectingTickTimer.Start();
            else if (!anyConnecting && _connectingTickTimer.IsEnabled)
                _connectingTickTimer.Stop();

            RebuildQuickConnectStatusBanner();
            RebuildLanDiscoveryStrip();
            RebuildActiveSessionsDockAndRecent();

            if (_state.SelectedTab == SidebarTab.DeviceList)
            {
                RebuildDeviceBookPage();
            }
            else if (_state.SelectedTab == SidebarTab.LinkDiagnostics)
            {
                RebuildLinkDiagnosticsPage();
            }

            // Security & Quality Page
            if (LanguageCombo.SelectedIndex != (int)_state.SelectedLanguage)
                LanguageCombo.SelectedIndex = (int)_state.SelectedLanguage;

            QualityAutoBtn.Style = (Style)FindResource(_state.DefaultQualityMode == 0 ? "PrimaryButtonStyle" : "SecondaryButtonStyle");
            QualityHighBtn.Style = (Style)FindResource(_state.DefaultQualityMode == 1 ? "PrimaryButtonStyle" : "SecondaryButtonStyle");
            QualityLockedBtn.Style = (Style)FindResource(_state.DefaultQualityMode == StreamQualityModes.Locked ? "PrimaryButtonStyle" : "SecondaryButtonStyle");
            QualityBalancedBtn.Style = (Style)FindResource(_state.DefaultQualityMode == 2 ? "PrimaryButtonStyle" : "SecondaryButtonStyle");
            QualitySmoothBtn.Style = (Style)FindResource(_state.DefaultQualityMode == 3 ? "PrimaryButtonStyle" : "SecondaryButtonStyle");
            QualityLowBtn.Style = (Style)FindResource(_state.DefaultQualityMode == 4 ? "PrimaryButtonStyle" : "SecondaryButtonStyle");
            DefaultQualityDetailText.Text = _state.DefaultQualityMode switch
            {
                1 => L10n.T("quality.high.detail"),
                StreamQualityModes.Locked => L10n.T("quality.locked.detail"),
                2 => L10n.T("quality.balanced.detail"),
                3 => L10n.T("quality.smooth.detail"),
                4 => L10n.T("quality.low.detail"),
                _ => L10n.T("quality.auto.detail")
            };

            Fps30Btn.Style = (Style)FindResource(_state.TargetFps == 30 ? "PrimaryButtonStyle" : "SecondaryButtonStyle");
            Fps45Btn.Style = (Style)FindResource(_state.TargetFps == 45 ? "PrimaryButtonStyle" : "SecondaryButtonStyle");
            Fps60Btn.Style = (Style)FindResource(_state.TargetFps == 60 ? "PrimaryButtonStyle" : "SecondaryButtonStyle");

            DynResCheck.IsChecked = _state.DynamicResolutionBoost;
            DebugHudCheck.IsChecked = _state.ShowDebugHud;
            RemoteAudioCheck.IsChecked = _state.RemoteAudioEnabled;
            MuteHostAudioCheck.IsChecked = _state.MuteHostAudioDuringRemote;
            MuteHostAudioCheck.IsEnabled = _state.RemoteAudioEnabled;
            ClipboardSyncCheck.IsChecked = _state.ClipboardSyncEnabled;
            NotifSyncCheck.IsChecked = _state.NotificationSyncEnabled;
            MapCtrlToCmdCheck.IsChecked = _state.MapCtrlToMacCommand;
            SilentClickCheck.IsChecked = _state.SilentClickMode;
            HoverCursorCheck.IsChecked = _state.HoverCursorSync;
            PreventSleepCheck.IsChecked = _state.PreventDisplaySleep;

            if (_state.IsServiceModeActive)
            {
                HomeServiceBadge.Visibility = Visibility.Visible;
                HomeAdminBadge.Visibility = Visibility.Collapsed;
                HomeElevateBtn.Visibility = Visibility.Collapsed;
            }
            else if (_state.IsRunningAsAdministrator)
            {
                HomeServiceBadge.Visibility = Visibility.Collapsed;
                HomeAdminBadge.Visibility = Visibility.Visible;
                HomeElevateBtn.Visibility = Visibility.Collapsed;
            }
            else
            {
                HomeServiceBadge.Visibility = Visibility.Collapsed;
                HomeAdminBadge.Visibility = Visibility.Collapsed;
                HomeElevateBtn.Visibility = Visibility.Visible;
            }

            if (_state.IsRunningAsAdministrator)
            {
                AdminStatusText.Text = L10n.T("sec.env_uipi_admin");
                AdminStatusText.Foreground = (SolidColorBrush)FindResource("OnlineGreen");
                RelaunchAdminBtn.Visibility = Visibility.Collapsed;
            }
            else
            {
                AdminStatusText.Text = L10n.T("sec.env_uipi_std");
                AdminStatusText.Foreground = (SolidColorBrush)FindResource("TextSecondary");
                RelaunchAdminBtn.Visibility = Visibility.Visible;
            }

            // Windows Background Service (SYSTEM / Lock Screen / UAC / Auto-Start)
            bool svcBusy = _state.IsServiceBusy;
            if (_state.IsServiceModeActive)
            {
                ServiceStatusText.Text = L10n.T("sec.env_svc_running");
                ServiceStatusText.Foreground = (SolidColorBrush)FindResource("OnlineGreen");
                InstallServiceBtn.Visibility = Visibility.Collapsed;
                StartServiceBtn.Visibility = Visibility.Collapsed;
                RestartServiceBtn.Visibility = Visibility.Visible;
                UninstallServiceBtn.Visibility = Visibility.Visible;
            }
            else if (_state.IsServiceInstalled)
            {
                ServiceStatusText.Text = _state.IsServiceRunning
                    ? L10n.T("sec.env_svc_connecting")
                    : L10n.T("sec.env_svc_stopped");
                ServiceStatusText.Foreground = new SolidColorBrush(System.Windows.Media.Color.FromRgb(217, 119, 6));
                InstallServiceBtn.Visibility = Visibility.Collapsed;
                StartServiceBtn.Visibility = _state.IsServiceRunning ? Visibility.Collapsed : Visibility.Visible;
                RestartServiceBtn.Visibility = _state.IsServiceRunning ? Visibility.Visible : Visibility.Collapsed;
                UninstallServiceBtn.Visibility = Visibility.Visible;
            }
            else
            {
                ServiceStatusText.Text = L10n.T("sec.env_svc_not_installed");
                ServiceStatusText.Foreground = (SolidColorBrush)FindResource("TextSecondary");
                InstallServiceBtn.Visibility = Visibility.Visible;
                StartServiceBtn.Visibility = Visibility.Collapsed;
                RestartServiceBtn.Visibility = Visibility.Collapsed;
                UninstallServiceBtn.Visibility = Visibility.Collapsed;
            }
            InstallServiceBtn.IsEnabled = !svcBusy;
            StartServiceBtn.IsEnabled = !svcBusy;
            RestartServiceBtn.IsEnabled = !svcBusy;
            UninstallServiceBtn.IsEnabled = !svcBusy;
            LaunchAtStartupCheck.IsChecked = _state.LaunchAtStartup;
            LaunchAtStartupCheck.IsEnabled = !svcBusy;
            AutoStartHostCheck.IsChecked = _state.AutoStartHostOnLaunch;
            AutoStartHostCheck.IsEnabled = !svcBusy;

            RebuildTrustedPeersCard();

            // Software Update Status & Sidebar Pill
            bool hasUpd = _state.Updater.HasAvailableUpdate;
            SidebarBrandSubText.Visibility = hasUpd ? Visibility.Collapsed : Visibility.Visible;
            SidebarUpdatePillBtn.Visibility = hasUpd ? Visibility.Visible : Visibility.Collapsed;
            if (hasUpd && _state.Updater.ReleaseInfo != null)
                SidebarUpdatePillBtn.Content = L10n.F("sidebar.update_pill", _state.Updater.ReleaseInfo.TagName);

            // Community Group Chat & Announcements Sidebar Strip
            var commFeed = _state.CommunityFeed.Feed;
            bool showGroupBtn = commFeed == null || (commFeed.GroupChat.Enabled && commFeed.GroupChat.Tabs.Count > 0);
            bool showAnnBtn = commFeed == null || commFeed.Announcements.Enabled;

            string groupEntryTitle = !string.IsNullOrWhiteSpace(commFeed?.GroupChat?.EntryTitle)
                ? commFeed!.GroupChat.EntryTitle
                : L10n.T("community.join_group");
            SidebarGroupChatBtn.Visibility = showGroupBtn ? Visibility.Visible : Visibility.Collapsed;
            SidebarGroupChatBtn.Tag = groupEntryTitle;
            SidebarGroupChatBtn.ToolTip = !string.IsNullOrWhiteSpace(commFeed?.GroupChat?.EntrySubtitle)
                ? commFeed!.GroupChat.EntrySubtitle
                : groupEntryTitle;

            string annEntryTitle = !string.IsNullOrWhiteSpace(commFeed?.Announcements?.EntryTitle)
                ? commFeed!.Announcements.EntryTitle
                : L10n.T("community.announcements");
            SidebarAnnouncementsBtn.Visibility = showAnnBtn ? Visibility.Visible : Visibility.Collapsed;
            SidebarAnnouncementsBtn.Tag = annEntryTitle;
            SidebarAnnouncementsBtn.Content = _state.CommunityFeed.HasUnreadAnnouncement
                ? Visibility.Visible
                : Visibility.Collapsed;
            SidebarAnnouncementsBtn.ToolTip = _state.CommunityFeed.LatestAnnouncement?.Title ?? annEntryTitle;

            SettingsUpdateSummaryText.Text = $"  ·  {_state.Updater.StatusSummary}";
            SettingsUpdateSummaryText.Foreground = hasUpd
                ? new SolidColorBrush(System.Windows.Media.Color.FromRgb(217, 119, 6))
                : (SolidColorBrush)FindResource("TextSecondary");
            ViewReleaseNotesBtn.Visibility = _state.Updater.ReleaseInfo != null ? Visibility.Visible : Visibility.Collapsed;
            ViewReleaseNotesBtn.Content = hasUpd ? L10n.T("upd.btn.view_upgrade") : L10n.T("upd.btn.view_notes");
            CheckUpdatesNowBtn.Content = _state.Updater.IsChecking ? L10n.T("upd.btn.checking") : L10n.T("upd.btn.check_now");
            CheckUpdatesNowBtn.IsEnabled = !_state.Updater.IsChecking;
            UpdatePolicyCombo.SelectedIndex = (int)_state.Updater.Policy;
            UpdateChannelCombo.SelectedIndex = (int)_state.Updater.Channel;

            // Network Page (preserve unsaved user edits across background state refreshes, #11)
            if (!_wanFormDirty)
            {
                if (WanCoordBox.Text != _state.WanCoordUrl) WanCoordBox.Text = _state.WanCoordUrl;
                if (WanRelayBox.Text != _state.WanRelayUrl) WanRelayBox.Text = _state.WanRelayUrl;
                if (WanTokenBox.Text != _state.WanRelayAuthToken) WanTokenBox.Text = _state.WanRelayAuthToken;
                WanInsecureCheck.IsChecked = _state.WanAllowInsecureTls;
                WanDirectInterfaceCheck.IsChecked = _state.WanAllowDirectInterface;
            }
        }
        finally
        {
            _syncingUi = false;
        }
    }

    private void ApplyNavButtonStyle(System.Windows.Controls.Button btn, bool active)
    {
        btn.Background = active
            ? (SolidColorBrush)FindResource("AccentSoftBg")
            : System.Windows.Media.Brushes.Transparent;
        btn.Foreground = active
            ? (SolidColorBrush)FindResource("AccentBrush")
            : (SolidColorBrush)FindResource("TextPrimary");
        btn.FontWeight = active ? FontWeights.SemiBold : FontWeights.Normal;
    }

    private void RebuildQuickConnectStatusBanner()
    {
        var statusSess = _state.QuickStatusSession;
        bool isQuickConnecting = statusSess?.IsConnecting == true;
        QuickConnectAppsBtn.Content = isQuickConnecting ? L10n.T("home.connecting_dots") : L10n.T("home.connect_pick_apps");
        QuickConnectAppsBtn.IsEnabled = !isQuickConnecting;
        QuickConnectDesktopBtn.IsEnabled = !isQuickConnecting;

        if (statusSess == null)
        {
            QuickConnectStatusHost.Content = null;
            QuickConnectStatusHost.Visibility = Visibility.Collapsed;
            return;
        }

        if (statusSess.IsConnecting)
        {
            int secs = statusSess.ElapsedConnectingSeconds;
            var banner = new Border
            {
                Background = new SolidColorBrush(System.Windows.Media.Color.FromRgb(255, 251, 235)),
                BorderBrush = new SolidColorBrush(System.Windows.Media.Color.FromRgb(252, 211, 77)),
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(9),
                Padding = new Thickness(11, 9, 11, 9)
            };

            var grid = new Grid();
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var leftCol = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 8, 0) };
            string header = secs > 0
                ? L10n.F("home.connecting_header_sec", statusSess.Alias, secs)
                : L10n.F("home.connecting_header", statusSess.Alias);
            leftCol.Children.Add(new TextBlock
            {
                Text = header,
                FontSize = 11.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = new SolidColorBrush(System.Windows.Media.Color.FromRgb(180, 83, 9))
            });
            leftCol.Children.Add(new TextBlock
            {
                Text = statusSess.StatusMessage,
                FontSize = 12,
                Foreground = (SolidColorBrush)FindResource("TextPrimary"),
                TextWrapping = TextWrapping.Wrap,
                Margin = new Thickness(0, 2, 0, 0)
            });
            Grid.SetColumn(leftCol, 0);
            grid.Children.Add(leftCol);

            var cancelBtn = new System.Windows.Controls.Button
            {
                Content = L10n.T("btn.cancel"),
                Padding = new Thickness(10, 4, 10, 4),
                FontSize = 11.5,
                VerticalAlignment = VerticalAlignment.Center,
                Style = (Style)FindResource("SecondaryButtonStyle")
            };
            string sid = statusSess.Id;
            cancelBtn.Click += (_, _) => _state.DisconnectSession(sid);
            Grid.SetColumn(cancelBtn, 1);
            grid.Children.Add(cancelBtn);

            banner.Child = grid;
            QuickConnectStatusHost.Content = banner;
            QuickConnectStatusHost.Visibility = Visibility.Visible;
        }
        else if (statusSess.IsError)
        {
            var banner = new Border
            {
                Background = new SolidColorBrush(System.Windows.Media.Color.FromRgb(254, 242, 242)),
                BorderBrush = new SolidColorBrush(System.Windows.Media.Color.FromRgb(252, 165, 165)),
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(9),
                Padding = new Thickness(11, 9, 11, 9)
            };

            var grid = new Grid();
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var errTxt = new TextBlock
            {
                Text = $"⚠ {statusSess.ErrorMessage}",
                FontSize = 11.5,
                Foreground = new SolidColorBrush(System.Windows.Media.Color.FromRgb(185, 28, 28)),
                TextWrapping = TextWrapping.Wrap,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 8, 0)
            };
            Grid.SetColumn(errTxt, 0);
            grid.Children.Add(errTxt);

            var closeBtn = new System.Windows.Controls.Button
            {
                Content = "✕",
                Padding = new Thickness(7, 2, 7, 2),
                FontSize = 11,
                VerticalAlignment = VerticalAlignment.Top,
                Style = (Style)FindResource("SecondaryButtonStyle")
            };
            var captured = statusSess;
            closeBtn.Click += (_, _) => captured.ClearError();
            Grid.SetColumn(closeBtn, 1);
            grid.Children.Add(closeBtn);

            banner.Child = grid;
            QuickConnectStatusHost.Content = banner;
            QuickConnectStatusHost.Visibility = Visibility.Visible;
        }
    }

    private void RebuildLanDiscoveryStrip()
    {
        if (_state.DiscoveredPeers.Count == 0)
        {
            if (_lastLanPeersSignature != "")
            {
                LanPeersHostPanel.Children.Clear();
                _lastLanPeersSignature = "";
            }
            LanDiscoverySection.Visibility = Visibility.Collapsed;
            return;
        }
        LanDiscoverySection.Visibility = Visibility.Visible;

        string sig = string.Join("\n", _state.DiscoveredPeers.Select(p => $"{p.DeviceName}\t{p.PreferredIp}:{p.Port}"));
        if (sig == _lastLanPeersSignature)
            return;
        _lastLanPeersSignature = sig;
        LanPeersHostPanel.Children.Clear();

        foreach (var peer in _state.DiscoveredPeers)
        {
            var card = new Border
            {
                Background = (SolidColorBrush)FindResource("CardBg"),
                BorderBrush = new SolidColorBrush(System.Windows.Media.Color.FromRgb(134, 239, 172)),
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(10),
                Padding = new Thickness(12, 8, 12, 8),
                Margin = new Thickness(0, 0, 10, 0)
            };

            var row = new StackPanel { Orientation = System.Windows.Controls.Orientation.Horizontal };
            row.Children.Add(new System.Windows.Shapes.Ellipse
            {
                Width = 8,
                Height = 8,
                Fill = (SolidColorBrush)FindResource("OnlineGreen"),
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 8, 0)
            });
            var info = new StackPanel { Margin = new Thickness(0, 0, 12, 0), VerticalAlignment = VerticalAlignment.Center };
            info.Children.Add(new TextBlock
            {
                Text = peer.DeviceName,
                FontSize = 12.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = (SolidColorBrush)FindResource("TextPrimary")
            });
            info.Children.Add(new TextBlock
            {
                Text = $"{peer.PreferredIp}:{peer.Port}",
                FontSize = 10.5,
                FontFamily = new System.Windows.Media.FontFamily("Consolas"),
                Foreground = (SolidColorBrush)FindResource("TextSecondary")
            });
            row.Children.Add(info);

            var connBtn = new System.Windows.Controls.Button
            {
                Content = L10n.T("btn.connect"),
                Padding = new Thickness(10, 4, 10, 4),
                FontSize = 11.5,
                Style = (Style)FindResource("PrimaryButtonStyle")
            };
            var captured = peer;
            connBtn.Click += (_, _) => _state.ConnectDiscoveredPeer(captured, autoOpenDesktop: false);
            row.Children.Add(connBtn);

            card.Child = row;
            LanPeersHostPanel.Children.Add(card);
        }
    }

    private void RebuildActiveSessionsDockAndRecent()
    {
        if (_state.ConnectedSessions.Count > 0)
        {
            if (_lastRecentStripSignature != "")
            {
                RecentDevicesStripPanel.Children.Clear();
                _lastRecentStripSignature = "";
            }

            ActiveSessionsHomeSection.Visibility = Visibility.Visible;
            RecentDevicesHomeSection.Visibility = Visibility.Collapsed;
            ActiveSessionsHomeHeading.Text = L10n.F("home.active_sessions_heading", _state.ConnectedSessions.Count);

            var activeIds = new HashSet<string>(_state.ConnectedSessions.Select(s => s.Id), StringComparer.Ordinal);
            foreach (var staleId in _activeSessionCards.Keys.Where(id => !activeIds.Contains(id)).ToList())
            {
                _activeSessionCards.Remove(staleId);
            }

            bool orderMatches = ActiveSessionsCardsPanel.Children.Count == _state.ConnectedSessions.Count;
            for (int i = 0; i < _state.ConnectedSessions.Count; i++)
            {
                var sess = _state.ConnectedSessions[i];
                if (!_activeSessionCards.TryGetValue(sess.Id, out var refs))
                {
                    refs = CreateActiveSessionQuickCard(sess);
                    _activeSessionCards[sess.Id] = refs;
                    orderMatches = false;
                }
                UpdateActiveSessionQuickCard(refs, sess);
                if (orderMatches && !ReferenceEquals(ActiveSessionsCardsPanel.Children[i], refs.Card))
                {
                    orderMatches = false;
                }
            }

            if (!orderMatches)
            {
                ActiveSessionsCardsPanel.Children.Clear();
                foreach (var sess in _state.ConnectedSessions)
                {
                    ActiveSessionsCardsPanel.Children.Add(_activeSessionCards[sess.Id].Card);
                }
            }
        }
        else
        {
            if (_activeSessionCards.Count > 0 || ActiveSessionsCardsPanel.Children.Count > 0)
            {
                _activeSessionCards.Clear();
                ActiveSessionsCardsPanel.Children.Clear();
            }

            ActiveSessionsHomeSection.Visibility = Visibility.Collapsed;
            if (_state.DeviceBook.Devices.Count > 0)
            {
                RecentDevicesHomeSection.Visibility = Visibility.Visible;
                ManageAllDevicesLinkBtn.Content = L10n.F("home.manage_all_count", _state.DeviceBook.Devices.Count);

                var topDevices = _state.DeviceBook.Devices.Take(6).ToList();
                string recentSig = string.Join(
                    "\n",
                    topDevices.Select(d => $"{d.Id}\t{d.Alias}\t{d.FormattedTarget}\t{_state.DeviceBook.GetPresence(d.Id).IsOnline()}")
                );
                if (recentSig == _lastRecentStripSignature)
                    return;
                _lastRecentStripSignature = recentSig;
                RecentDevicesStripPanel.Children.Clear();

                foreach (var dev in topDevices)
                {
                    var presence = _state.DeviceBook.GetPresence(dev.Id);
                    var card = new Border
                    {
                        Background = (SolidColorBrush)FindResource("CardBg"),
                        BorderBrush = (SolidColorBrush)FindResource("CardBorder"),
                        BorderThickness = new Thickness(1),
                        CornerRadius = new CornerRadius(10),
                        Padding = new Thickness(12, 8, 12, 8),
                        Margin = new Thickness(0, 0, 10, 0)
                    };
                    var row = new StackPanel { Orientation = System.Windows.Controls.Orientation.Horizontal };
                    row.Children.Add(new System.Windows.Shapes.Ellipse
                    {
                        Width = 8,
                        Height = 8,
                        Fill = presence.IsOnline()
                            ? (SolidColorBrush)FindResource("OnlineGreen")
                            : new SolidColorBrush(System.Windows.Media.Color.FromRgb(148, 163, 184)),
                        VerticalAlignment = VerticalAlignment.Center,
                        Margin = new Thickness(0, 0, 8, 0)
                    });

                    var txtCol = new StackPanel { Margin = new Thickness(0, 0, 10, 0), VerticalAlignment = VerticalAlignment.Center };
                    txtCol.Children.Add(new TextBlock { Text = dev.Alias, FontSize = 12.5, FontWeight = FontWeights.SemiBold });
                    txtCol.Children.Add(new TextBlock
                    {
                        Text = dev.FormattedTarget,
                        FontSize = 10.5,
                        FontFamily = new System.Windows.Media.FontFamily("Consolas"),
                        Foreground = (SolidColorBrush)FindResource("TextSecondary")
                    });
                    row.Children.Add(txtCol);

                    var capturedDev = dev;
                    var btnApps = new System.Windows.Controls.Button
                    {
                        Content = L10n.T("home.quick_connect_btn"),
                        Padding = new Thickness(10, 4, 10, 4),
                        FontSize = 11.5,
                        Margin = new Thickness(0, 0, 6, 0),
                        Style = (Style)FindResource("PrimaryButtonStyle")
                    };
                    btnApps.Click += (_, _) => _state.ConnectDevice(capturedDev, autoOpenDesktop: false);

                    var btnDesk = new System.Windows.Controls.Button
                    {
                        Content = L10n.T("home.desktop_short"),
                        Padding = new Thickness(8, 4, 8, 4),
                        FontSize = 11.5,
                        Style = (Style)FindResource("SecondaryButtonStyle")
                    };
                    btnDesk.Click += (_, _) => _state.ConnectDevice(capturedDev, autoOpenDesktop: true);

                    row.Children.Add(btnApps);
                    row.Children.Add(btnDesk);
                    card.Child = row;
                    RecentDevicesStripPanel.Children.Add(card);
                }
            }
            else
            {
                if (_lastRecentStripSignature != "")
                {
                    RecentDevicesStripPanel.Children.Clear();
                    _lastRecentStripSignature = "";
                }
                RecentDevicesHomeSection.Visibility = Visibility.Collapsed;
            }
        }
    }

    private ActiveSessionQuickCardRefs CreateActiveSessionQuickCard(RemotePeerSession sess)
    {
        var card = new Border
        {
            Background = (SolidColorBrush)FindResource("CardBg"),
            BorderBrush = new SolidColorBrush(System.Windows.Media.Color.FromRgb(134, 239, 172)),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(12),
            Padding = new Thickness(14),
            Margin = new Thickness(0, 0, 0, 10)
        };

        var col = new StackPanel();
        var topRow = new Grid();
        topRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        topRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var leftStack = new StackPanel { Orientation = System.Windows.Controls.Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };

        var statusDot = new System.Windows.Shapes.Ellipse
        {
            Width = 9,
            Height = 9,
            Margin = new Thickness(0, 0, 8, 0)
        };
        leftStack.Children.Add(statusDot);

        var aliasText = new TextBlock
        {
            FontSize = 14,
            FontWeight = FontWeights.Bold,
            Margin = new Thickness(0, 0, 10, 0)
        };
        leftStack.Children.Add(aliasText);

        var linkBadgeText = new TextBlock
        {
            FontSize = 11,
            FontWeight = FontWeights.SemiBold,
            Foreground = (SolidColorBrush)FindResource("OnlineGreen")
        };
        var linkBadgeBorder = new Border
        {
            Background = (SolidColorBrush)FindResource("OnlineGreenSoft"),
            CornerRadius = new CornerRadius(10),
            Padding = new Thickness(8, 2, 8, 2),
            Margin = new Thickness(0, 0, 10, 0),
            Child = linkBadgeText
        };
        leftStack.Children.Add(linkBadgeBorder);

        var openWinText = new TextBlock
        {
            FontSize = 11.5,
            Foreground = (SolidColorBrush)FindResource("TextSecondary"),
            VerticalAlignment = VerticalAlignment.Center
        };
        leftStack.Children.Add(openWinText);
        Grid.SetColumn(leftStack, 0);
        topRow.Children.Add(leftStack);

        var rightStack = new StackPanel { Orientation = System.Windows.Controls.Orientation.Horizontal, HorizontalAlignment = System.Windows.HorizontalAlignment.Right };
        var btnAudio = new System.Windows.Controls.Button
        {
            Padding = new Thickness(9, 4, 9, 4),
            FontSize = 11.5,
            Margin = new Thickness(0, 0, 8, 0),
            Style = (Style)FindResource("SecondaryButtonStyle")
        };
        var chkMuteHost = new System.Windows.Controls.CheckBox
        {
            VerticalAlignment = VerticalAlignment.Center,
            FontSize = 11.5,
            Margin = new Thickness(0, 0, 10, 0)
        };
        var btnRefresh = new System.Windows.Controls.Button
        {
            Padding = new Thickness(10, 4, 10, 4),
            FontSize = 11.5,
            Margin = new Thickness(0, 0, 6, 0),
            Style = (Style)FindResource("SecondaryButtonStyle")
        };
        var btnDesk = new System.Windows.Controls.Button
        {
            Padding = new Thickness(10, 4, 10, 4),
            FontSize = 11.5,
            Margin = new Thickness(0, 0, 6, 0),
            Style = (Style)FindResource("SecondaryButtonStyle")
        };
        var btnDisc = new System.Windows.Controls.Button
        {
            Padding = new Thickness(10, 4, 10, 4),
            FontSize = 11.5,
            Style = (Style)FindResource("DangerButtonStyle")
        };

        rightStack.Children.Add(btnAudio);
        rightStack.Children.Add(chkMuteHost);
        rightStack.Children.Add(btnRefresh);
        rightStack.Children.Add(btnDesk);
        rightStack.Children.Add(btnDisc);
        Grid.SetColumn(rightStack, 1);
        topRow.Children.Add(rightStack);
        col.Children.Add(topRow);

        var statusLine = new TextBlock
        {
            FontSize = 12,
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(0, 10, 0, 0),
            Visibility = Visibility.Collapsed
        };
        col.Children.Add(statusLine);

        var appsRow = new StackPanel { Orientation = System.Windows.Controls.Orientation.Horizontal };
        var scroller = new ScrollViewer
        {
            HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
            VerticalScrollBarVisibility = ScrollBarVisibility.Disabled,
            Margin = new Thickness(0, 10, 0, 0),
            Content = appsRow,
            Visibility = Visibility.Collapsed
        };
        UiAssist.SetHorizontalWheelScroll(scroller, true);
        col.Children.Add(scroller);
        card.Child = col;

        var refs = new ActiveSessionQuickCardRefs
        {
            Session = sess,
            Card = card,
            StatusDot = statusDot,
            AliasText = aliasText,
            LinkBadgeBorder = linkBadgeBorder,
            LinkBadgeText = linkBadgeText,
            OpenWinText = openWinText,
            BtnAudio = btnAudio,
            ChkMuteHost = chkMuteHost,
            BtnRefresh = btnRefresh,
            BtnDesk = btnDesk,
            BtnDisc = btnDisc,
            StatusLine = statusLine,
            AppsScroller = scroller,
            AppsRow = appsRow
        };

        btnAudio.Click += (_, _) => refs.Session.IsAudioMuted = !refs.Session.IsAudioMuted;
        chkMuteHost.Checked += (_, _) => { if (!refs.UpdatingUi) refs.Session.MuteHostSpeakers = true; };
        chkMuteHost.Unchecked += (_, _) => { if (!refs.UpdatingUi) refs.Session.MuteHostSpeakers = false; };
        btnRefresh.Click += (_, _) => refs.Session.RefreshApps();
        btnDesk.Click += (_, _) => refs.Session.OpenFullDesktop();
        btnDisc.Click += (_, _) => _state.DisconnectSession(refs.Session.Id);

        return refs;
    }

    private void UpdateActiveSessionQuickCard(ActiveSessionQuickCardRefs refs, RemotePeerSession sess)
    {
        refs.UpdatingUi = true;
        try
        {
            refs.Session = sess;
            refs.StatusDot.Fill = sess.IsConnected ? (SolidColorBrush)FindResource("OnlineGreen") : (SolidColorBrush)FindResource("WarnAmber");
            refs.AliasText.Text = sess.Alias;

            if (!string.IsNullOrEmpty(sess.LinkBadge))
            {
                refs.LinkBadgeText.Text = sess.LinkBadge;
                refs.LinkBadgeText.Foreground = sess.IsDirect switch {
                    true => System.Windows.Media.Brushes.SeaGreen, false => System.Windows.Media.Brushes.DarkOrange, null => System.Windows.Media.Brushes.Gray
                };
                refs.LinkBadgeBorder.Visibility = Visibility.Visible;
            }
            else
            {
                refs.LinkBadgeBorder.Visibility = Visibility.Collapsed;
            }

            refs.OpenWinText.Text = L10n.F("home.open_win_count", sess.OpenWindowCount);

            refs.BtnAudio.Content = sess.IsAudioMuted ? L10n.T("home.audio_muted") : L10n.T("home.audio_on");
            refs.BtnAudio.ToolTip = L10n.T("home.audio_tip");
            refs.BtnAudio.IsEnabled = sess.IsConnected;

            refs.ChkMuteHost.Content = L10n.T("home.mute_host_chk");
            refs.ChkMuteHost.ToolTip = L10n.T("home.mute_host_tip");
            refs.ChkMuteHost.IsChecked = sess.MuteHostSpeakers;
            refs.ChkMuteHost.IsEnabled = sess.IsConnected && !sess.IsAudioMuted;

            refs.BtnRefresh.Content = L10n.T("home.refresh_apps");
            refs.BtnRefresh.IsEnabled = sess.IsConnected;

            refs.BtnDesk.Content = L10n.T("home.full_desktop");
            refs.BtnDesk.IsEnabled = sess.IsConnected;

            refs.BtnDisc.Content = sess.IsConnecting ? L10n.T("btn.cancel_connect") : L10n.T("btn.disconnect");

            if (sess.IsConnecting)
            {
                int secs = sess.ElapsedConnectingSeconds;
                refs.StatusLine.Text = secs > 0
                    ? L10n.F("home.connecting_step_sec", sess.StatusMessage, secs)
                    : $"⏳ {sess.StatusMessage}";
                refs.StatusLine.Foreground = new SolidColorBrush(System.Windows.Media.Color.FromRgb(180, 83, 9));
                refs.StatusLine.Visibility = Visibility.Visible;
                refs.AppsScroller.Visibility = Visibility.Collapsed;
            }
            else if (sess.RemoteApps.Count == 0)
            {
                refs.StatusLine.Text = L10n.T("home.syncing_apps");
                refs.StatusLine.Foreground = (SolidColorBrush)FindResource("TextSecondary");
                refs.StatusLine.Visibility = Visibility.Visible;
                refs.AppsScroller.Visibility = Visibility.Collapsed;
                refs.LastAppsSignature = "";
                refs.AppsRow.Children.Clear();
            }
            else
            {
                refs.StatusLine.Visibility = Visibility.Collapsed;
                refs.AppsScroller.Visibility = Visibility.Visible;

                string appsSig = string.Join("\n", sess.RemoteApps.Select(a => $"{a.BundleId}\t{a.Name}\t{a.DisplayIcon != null}"));
                if (appsSig != refs.LastAppsSignature)
                {
                    refs.LastAppsSignature = appsSig;
                    refs.AppsRow.Children.Clear();
                    foreach (var app in sess.RemoteApps)
                    {
                        var chip = new System.Windows.Controls.Button
                        {
                            Margin = new Thickness(0, 0, 8, 2),
                            Padding = new Thickness(11, 5, 11, 5),
                            Style = (Style)FindResource("SecondaryButtonStyle"),
                            Background = new SolidColorBrush(System.Windows.Media.Color.FromRgb(240, 249, 255)),
                            BorderBrush = new SolidColorBrush(System.Windows.Media.Color.FromRgb(186, 230, 253)),
                            BorderThickness = new Thickness(1)
                        };
                        var chipContent = new StackPanel { Orientation = System.Windows.Controls.Orientation.Horizontal };
                        if (app.DisplayIcon != null)
                        {
                            var img = new System.Windows.Controls.Image
                            {
                                Source = app.DisplayIcon,
                                Width = 20,
                                Height = 20,
                                Margin = new Thickness(0, 0, 6, 0)
                            };
                            RenderOptions.SetBitmapScalingMode(img, BitmapScalingMode.HighQuality);
                            chipContent.Children.Add(img);
                        }
                        chipContent.Children.Add(new TextBlock
                        {
                            Text = app.Name,
                            FontSize = 12,
                            FontWeight = FontWeights.Medium,
                            VerticalAlignment = VerticalAlignment.Center
                        });
                        chip.Content = chipContent;
                        var capturedApp = app;
                        chip.Click += (_, _) => refs.Session.OpenApp(capturedApp);
                        refs.AppsRow.Children.Add(chip);
                    }
                }
            }
        }
        finally
        {
            refs.UpdatingUi = false;
        }
    }

    private double ClampDrawerHeight(double requested)
    {
        double h = Math.Max(100.0, requested);
        if (PageDeviceList.ActualHeight > 220.0)
        {
            double maxAllowed = Math.Max(140.0, PageDeviceList.ActualHeight - 135.0);
            h = Math.Min(h, maxAllowed);
        }
        return h;
    }

    private void RebuildDeviceBookPage()
    {
        // 1. Group Filter Pills
        var groups = new List<string> { FilterAll, FilterStarred, FilterConnected };
        var customGroups = _state.DeviceBook.Devices.Select(d => d.GroupTag)
            .Concat(DeviceBookStore.DefaultGroups)
            .Where(g => !string.IsNullOrWhiteSpace(g))
            .Distinct(StringComparer.Ordinal);
        foreach (var g in customGroups)
        {
            if (!groups.Contains(g)) groups.Add(g);
        }

        string groupFilterSig = $"{_selectedGroupFilter}\n" + string.Join("\t", groups);
        if (groupFilterSig != _lastGroupFilterSignature)
        {
            _lastGroupFilterSignature = groupFilterSig;
            GroupFilterPillsPanel.Children.Clear();
            foreach (var grp in groups)
            {
                bool active = _selectedGroupFilter == grp;
                string displayLabel = grp switch
                {
                    FilterAll => L10n.T("filter.all"),
                    FilterStarred => L10n.T("filter.starred"),
                    FilterConnected => L10n.T("filter.connected"),
                    _ => L10n.DisplayGroupTag(grp)
                };
                var pill = new System.Windows.Controls.Button
                {
                    Content = displayLabel,
                    Margin = new Thickness(0, 0, 6, 0),
                    Padding = new Thickness(12, 5, 12, 5),
                    FontSize = 12,
                    Style = (Style)FindResource(active ? "PrimaryButtonStyle" : "SecondaryButtonStyle")
                };
                string capturedGrp = grp;
                pill.Click += (_, _) =>
                {
                    _selectedGroupFilter = capturedGrp;
                    RebuildDeviceBookPage();
                };
                GroupFilterPillsPanel.Children.Add(pill);
            }
        }

        // 2. Filtered Device Cards
        string q = (DeviceSearchBox.Text ?? "").Trim().ToLowerInvariant();
        string qNoSpace = new string(q.Where(c => !char.IsWhiteSpace(c)).ToArray());

        var filtered = _state.DeviceBook.Devices.Where(dev =>
        {
            bool matchesGroup = _selectedGroupFilter switch
            {
                FilterAll => true,
                FilterStarred => dev.IsFavorite,
                FilterConnected => _state.GetSession(dev.Id)?.IsConnected == true,
                _ => dev.GroupTag == _selectedGroupFilter
            };
            if (!matchesGroup) return false;
            if (string.IsNullOrEmpty(q)) return true;
            return dev.Alias.ToLowerInvariant().Contains(q) ||
                   dev.Target.ToLowerInvariant().Contains(q) ||
                   dev.Target.ToLowerInvariant().Contains(qNoSpace) ||
                   dev.FormattedTarget.ToLowerInvariant().Contains(q) ||
                   dev.Notes.ToLowerInvariant().Contains(q) ||
                   dev.GroupTag.ToLowerInvariant().Contains(q) ||
                   L10n.DisplayGroupTag(dev.GroupTag).ToLowerInvariant().Contains(q);
        }).ToList();

        if (filtered.Count == 0)
        {
            if (_lastDevicesStructuralSignature != "")
            {
                _managedDeviceCards.Clear();
                DevicesWrapPanel.Children.Clear();
                _lastDevicesStructuralSignature = "";
            }
            EmptyDevicesPlaceholder.Visibility = Visibility.Visible;
            DevicesGridScroller.Visibility = Visibility.Collapsed;
            EmptyDevicesTitle.Text = _state.DeviceBook.Devices.Count == 0 ? L10n.T("dev.empty_title") : L10n.T("dev.empty_nomatch");
        }
        else
        {
            EmptyDevicesPlaceholder.Visibility = Visibility.Collapsed;
            DevicesGridScroller.Visibility = Visibility.Visible;

            string structSig = string.Join(
                "\n",
                filtered.Select(d =>
                {
                    var s = _state.GetSession(d.Id);
                    return $"{d.Id}\t{s?.IsConnected == true}\t{s?.IsConnecting == true}";
                })
            );

            if (structSig != _lastDevicesStructuralSignature)
            {
                _lastDevicesStructuralSignature = structSig;
                _managedDeviceCards.Clear();
                DevicesWrapPanel.Children.Clear();
                foreach (var dev in filtered)
                {
                    var refs = CreateManagedDeviceCard(dev);
                    _managedDeviceCards[dev.Id] = refs;
                    UpdateManagedDeviceCard(refs, dev);
                    DevicesWrapPanel.Children.Add(refs.Card);
                }
            }
            else
            {
                foreach (var dev in filtered)
                {
                    if (_managedDeviceCards.TryGetValue(dev.Id, out var refs))
                    {
                        UpdateManagedDeviceCard(refs, dev);
                    }
                }
            }
        }

        // 3. Bottom Multi-Host App Launcher Drawer
        if (_state.ConnectedSessions.Count == 0)
        {
            _isDraggingDrawerSplitter = false;
            DrawerContentRow.MinHeight = 0;
            DrawerSplitterRow.Height = new GridLength(0);
            DrawerContentRow.Height = new GridLength(0);
            if (_lastDrawerTabsSignature != "" || _lastDrawerAppsSignature != "")
            {
                DrawerSessionTabsPanel.Children.Clear();
                DrawerAppsWrapPanel.Children.Clear();
                _lastDrawerTabsSignature = "";
                _lastDrawerAppsSignature = "";
                _lastDrawerActiveSessionId = null;
            }
        }
        else
        {
            DrawerContentRow.MinHeight = 42;
            DrawerSplitterRow.Height = new GridLength(8);
            if (!_isDraggingDrawerSplitter)
            {
                DevicesGridRow.Height = new GridLength(1, GridUnitType.Star);
                DrawerContentRow.Height = _isDrawerCollapsed
                    ? new GridLength(42)
                    : new GridLength(ClampDrawerHeight(_state.DrawerHeight));
            }
            DrawerCollapseBtn.Content = _isDrawerCollapsed ? "▴" : "▾";
            RebuildDrawerContents();
        }
    }

    private ManagedDeviceCardRefs CreateManagedDeviceCard(ManagedRemoteDevice initialDev)
    {
        string devId = initialDev.Id;
        ManagedRemoteDevice CurrentDev() =>
            _state.DeviceBook.Devices.FirstOrDefault(d => d.Id == devId) ?? initialDev;

        var sess = _state.GetSession(devId);
        bool isConn = sess?.IsConnected == true;
        bool isConnecting = sess?.IsConnecting == true;

        var card = new Border
        {
            Width = 315,
            Margin = new Thickness(0, 0, 14, 14),
            Padding = new Thickness(14),
            CornerRadius = new CornerRadius(12),
            Background = (SolidColorBrush)FindResource("CardBg")
        };

        var col = new StackPanel();
        var top = new Grid();
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

        var titleCol = new StackPanel();
        var aliasRow = new StackPanel { Orientation = System.Windows.Controls.Orientation.Horizontal };
        var aliasText = new TextBlock
        {
            FontSize = 14.5,
            FontWeight = FontWeights.Bold,
            MaxWidth = 175,
            TextTrimming = TextTrimming.CharacterEllipsis
        };
        aliasRow.Children.Add(aliasText);

        var groupTagText = new TextBlock
        {
            FontSize = 10.5,
            Foreground = (SolidColorBrush)FindResource("TextSecondary")
        };
        aliasRow.Children.Add(new Border
        {
            Margin = new Thickness(6, 0, 0, 0),
            Padding = new Thickness(6, 1, 6, 1),
            CornerRadius = new CornerRadius(8),
            Background = new SolidColorBrush(System.Windows.Media.Color.FromRgb(226, 232, 240)),
            VerticalAlignment = VerticalAlignment.Center,
            Child = groupTagText
        });
        titleCol.Children.Add(aliasRow);

        var targetText = new TextBlock
        {
            FontSize = 11.5,
            FontFamily = new System.Windows.Media.FontFamily("Consolas"),
            Foreground = (SolidColorBrush)FindResource("TextSecondary"),
            Margin = new Thickness(0, 2, 0, 0),
            TextTrimming = TextTrimming.CharacterEllipsis
        };
        titleCol.Children.Add(targetText);
        Grid.SetColumn(titleCol, 0);
        top.Children.Add(titleCol);

        var iconsRow = new StackPanel { Orientation = System.Windows.Controls.Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Top };
        var starBtn = new System.Windows.Controls.Button
        {
            Style = (Style)FindResource("IconActionButtonStyle"),
            FontSize = 14.5,
            Margin = new Thickness(0, -2, 2, 0)
        };
        starBtn.Click += (_, _) => _state.DeviceBook.ToggleFavorite(devId);

        var delBtn = new System.Windows.Controls.Button
        {
            Content = "✕",
            ToolTip = L10n.T("dev.remove_tip"),
            Style = (Style)FindResource("IconActionButtonStyle"),
            FontSize = 11.5,
            Foreground = (SolidColorBrush)FindResource("TextSecondary"),
            Margin = new Thickness(0, -1, 0, 0)
        };
        delBtn.Click += (_, _) => _state.DeleteManagedDevice(CurrentDev());

        var diagBtn = new System.Windows.Controls.Button
        {
            Content = "🩺",
            ToolTip = L10n.T("devices.menu_diagnose"),
            Style = (Style)FindResource("IconActionButtonStyle"),
            FontSize = 12.5,
            Foreground = (SolidColorBrush)FindResource("TextSecondary"),
            Margin = new Thickness(0, -1, 2, 0)
        };
        diagBtn.Click += (_, _) => _state.OpenLinkDiagnostics(CurrentDev());

        iconsRow.Children.Add(diagBtn);
        iconsRow.Children.Add(starBtn);
        iconsRow.Children.Add(delBtn);
        Grid.SetColumn(iconsRow, 1);
        top.Children.Add(iconsRow);
        col.Children.Add(top);

        var statusText = new TextBlock
        {
            FontSize = 11.5,
            Margin = new Thickness(0, 10, 0, 10),
            MaxHeight = 34,
            TextWrapping = TextWrapping.Wrap,
            TextTrimming = TextTrimming.CharacterEllipsis
        };
        col.Children.Add(statusText);

        // Action Buttons
        var actions = new Grid();
        actions.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        actions.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(6) });
        actions.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        actions.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(6) });
        actions.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

        System.Windows.Controls.Button? btnPickRef = null;
        if (isConn)
        {
            var btnPick = new System.Windows.Controls.Button
            {
                Padding = new Thickness(8, 6, 8, 6),
                FontSize = 12,
                Style = (Style)FindResource("PrimaryButtonStyle")
            };
            btnPick.Click += (_, _) =>
            {
                _state.SelectedSessionId = devId;
                _isDrawerCollapsed = false;
                RebuildDeviceBookPage();
            };
            btnPickRef = btnPick;

            var btnDesk = new System.Windows.Controls.Button
            {
                Content = L10n.T("dev.remote_desktop"),
                Padding = new Thickness(10, 6, 10, 6),
                FontSize = 12,
                Style = (Style)FindResource("SecondaryButtonStyle")
            };
            btnDesk.Click += (_, _) => _state.GetSession(devId)?.OpenFullDesktop();

            var btnDisc = new System.Windows.Controls.Button
            {
                Content = L10n.T("btn.disconnect"),
                Padding = new Thickness(10, 6, 10, 6),
                FontSize = 12,
                Style = (Style)FindResource("DangerButtonStyle")
            };
            btnDisc.Click += (_, _) => _state.DisconnectSession(devId);

            Grid.SetColumn(btnPick, 0);
            Grid.SetColumn(btnDesk, 2);
            Grid.SetColumn(btnDisc, 4);
            actions.Children.Add(btnPick);
            actions.Children.Add(btnDesk);
            actions.Children.Add(btnDisc);
        }
        else if (isConnecting)
        {
            var btnCancel = new System.Windows.Controls.Button
            {
                Content = L10n.T("btn.cancel_connect"),
                Padding = new Thickness(8, 6, 8, 6),
                FontSize = 12,
                Style = (Style)FindResource("DangerButtonStyle")
            };
            btnCancel.Click += (_, _) => _state.DisconnectSession(devId);

            var btnEdit = new System.Windows.Controls.Button
            {
                Content = L10n.T("btn.edit"),
                Padding = new Thickness(10, 6, 10, 6),
                FontSize = 12,
                Style = (Style)FindResource("SecondaryButtonStyle")
            };
            btnEdit.Click += (_, _) => OpenEditDeviceDialog(CurrentDev());

            Grid.SetColumn(btnCancel, 0);
            Grid.SetColumnSpan(btnCancel, 3);
            Grid.SetColumn(btnEdit, 4);
            actions.Children.Add(btnCancel);
            actions.Children.Add(btnEdit);
        }
        else
        {
            var btnConn = new System.Windows.Controls.Button
            {
                Content = L10n.T("dev.one_click_conn"),
                Padding = new Thickness(8, 6, 8, 6),
                FontSize = 12,
                Style = (Style)FindResource("PrimaryButtonStyle")
            };
            btnConn.Click += (_, _) => _state.ConnectDevice(CurrentDev(), autoOpenDesktop: false);

            var btnDesk = new System.Windows.Controls.Button
            {
                Content = L10n.T("dev.remote_desktop"),
                Padding = new Thickness(10, 6, 10, 6),
                FontSize = 12,
                Style = (Style)FindResource("SecondaryButtonStyle")
            };
            btnDesk.Click += (_, _) => _state.ConnectDevice(CurrentDev(), autoOpenDesktop: true);

            var btnEdit = new System.Windows.Controls.Button
            {
                Content = L10n.T("btn.edit"),
                Padding = new Thickness(10, 6, 10, 6),
                FontSize = 12,
                Style = (Style)FindResource("SecondaryButtonStyle")
            };
            btnEdit.Click += (_, _) => OpenEditDeviceDialog(CurrentDev());

            Grid.SetColumn(btnConn, 0);
            Grid.SetColumn(btnDesk, 2);
            Grid.SetColumn(btnEdit, 4);
            actions.Children.Add(btnConn);
            actions.Children.Add(btnDesk);
            actions.Children.Add(btnEdit);
        }

        col.Children.Add(actions);
        card.Child = col;
        return new ManagedDeviceCardRefs
        {
            Card = card,
            AliasText = aliasText,
            GroupTagText = groupTagText,
            TargetText = targetText,
            StarBtn = starBtn,
            StatusText = statusText,
            SelectSessionBtn = btnPickRef
        };
    }

    private void UpdateManagedDeviceCard(ManagedDeviceCardRefs refs, ManagedRemoteDevice dev)
    {
        var sess = _state.GetSession(dev.Id);
        bool isConn = sess?.IsConnected == true;
        bool isConnecting = sess?.IsConnecting == true;
        bool isSelected = _state.SelectedSessionId == dev.Id && isConn;
        var onlineState = _state.DeviceBook.GetPresence(dev.Id);

        refs.Card.BorderThickness = new Thickness(isSelected ? 1.8 : 1.0);
        refs.Card.BorderBrush = isConn
            ? (SolidColorBrush)FindResource(isSelected ? "AccentBrush" : "OnlineGreen")
            : (SolidColorBrush)FindResource("CardBorder");

        refs.AliasText.Text = dev.Alias;
        refs.GroupTagText.Text = L10n.DisplayGroupTag(dev.GroupTag);
        refs.TargetText.Text = dev.FormattedTarget;

        refs.StarBtn.Content = dev.IsFavorite ? "★" : "☆";
        refs.StarBtn.ToolTip = dev.IsFavorite ? L10n.T("dev.unstar_tip") : L10n.T("dev.star_tip");
        refs.StarBtn.Foreground = dev.IsFavorite
            ? new SolidColorBrush(System.Windows.Media.Color.FromRgb(234, 179, 8))
            : (SolidColorBrush)FindResource("TextSecondary");

        bool isErr = sess?.IsError == true;
        string statusStr;
        if (isConn)
        {
            statusStr = L10n.F("dev.status_controlling", string.IsNullOrEmpty(sess?.LinkBadge) ? L10n.T("dev.status_connected") : sess!.LinkBadge);
        }
        else if (isConnecting)
        {
            int secs = sess?.ElapsedConnectingSeconds ?? 0;
            string msg = string.IsNullOrEmpty(sess?.StatusMessage) ? L10n.T("dev.status_connecting") : sess!.StatusMessage;
            statusStr = secs > 0 ? $"⏳ {msg} ({secs}s)" : $"⏳ {msg}";
        }
        else if (isErr)
        {
            statusStr = $"⚠ {sess!.ErrorMessage}";
        }
        else
        {
            statusStr = $"● {onlineState.GetLabel()}";
            if (!string.IsNullOrEmpty(dev.SavedPassword))
                statusStr += L10n.T("dev.saved_pw_tag");
        }

        SolidColorBrush statusBrush = isConn || (!isConnecting && !isErr && onlineState.IsOnline())
            ? (SolidColorBrush)FindResource("OnlineGreen")
            : isConnecting
                ? new SolidColorBrush(System.Windows.Media.Color.FromRgb(180, 83, 9))
                : isErr
                    ? new SolidColorBrush(System.Windows.Media.Color.FromRgb(185, 28, 28))
                    : (SolidColorBrush)FindResource("TextSecondary");

        refs.StatusText.Text = statusStr;
        refs.StatusText.ToolTip = statusStr;
        refs.StatusText.Foreground = statusBrush;

        if (refs.SelectSessionBtn != null)
        {
            refs.SelectSessionBtn.Content = L10n.F("dev.pick_apps_count", sess?.RemoteApps.Count ?? 0);
        }
    }

    private void RebuildDrawerContents()
    {
        var activeSess = _state.ConnectedSessions.FirstOrDefault(s => s.Id == _state.SelectedSessionId)
                         ?? _state.ConnectedSessions.FirstOrDefault();

        string tabIdsSig = string.Join("\n", _state.ConnectedSessions.Select(s => s.Id));
        if (tabIdsSig != _lastDrawerTabsSignature || DrawerSessionTabsPanel.Children.Count != _state.ConnectedSessions.Count)
        {
            _lastDrawerTabsSignature = tabIdsSig;
            DrawerSessionTabsPanel.Children.Clear();
            foreach (var sess in _state.ConnectedSessions)
            {
                bool selected = activeSess?.Id == sess.Id;
                var tab = new System.Windows.Controls.Button
                {
                    Content = string.IsNullOrEmpty(sess.LinkBadge) ? sess.Alias : $"{sess.Alias} · {sess.LinkBadge}",
                    Margin = new Thickness(0, 0, 6, 0),
                    Padding = new Thickness(11, 4, 11, 4),
                    FontSize = 11.5,
                    Style = (Style)FindResource(selected ? "PrimaryButtonStyle" : "SecondaryButtonStyle")
                };
                string sid = sess.Id;
                tab.Click += (_, _) => _state.SelectedSessionId = sid;
                DrawerSessionTabsPanel.Children.Add(tab);
            }
        }
        else
        {
            for (int i = 0; i < _state.ConnectedSessions.Count; i++)
            {
                var sess = _state.ConnectedSessions[i];
                if (DrawerSessionTabsPanel.Children[i] is System.Windows.Controls.Button tab)
                {
                    bool selected = activeSess?.Id == sess.Id;
                    string label = string.IsNullOrEmpty(sess.LinkBadge) ? sess.Alias : $"{sess.Alias} · {sess.LinkBadge}";
                    if (!Equals(tab.Content, label))
                        tab.Content = label;
                    tab.Style = (Style)FindResource(selected ? "PrimaryButtonStyle" : "SecondaryButtonStyle");
                }
            }
        }

        if (_isDrawerCollapsed || activeSess == null)
        {
            if (_lastDrawerAppsSignature != "__collapsed__")
            {
                DrawerAppsWrapPanel.Children.Clear();
                _lastDrawerAppsSignature = "__collapsed__";
            }
            return;
        }

        bool switchedSession = _lastDrawerActiveSessionId != activeSess.Id;
        _lastDrawerActiveSessionId = activeSess.Id;

        if (activeSess.IsConnecting)
        {
            int secs = activeSess.ElapsedConnectingSeconds;
            string msg = secs > 0
                ? L10n.F("dev.drawer_conn_sec", activeSess.Alias, activeSess.StatusMessage, secs)
                : L10n.F("dev.drawer_conn", activeSess.Alias, activeSess.StatusMessage);
            string connSig = $"__conn__\t{activeSess.Id}\t{msg}";
            if (connSig == _lastDrawerAppsSignature)
                return;
            _lastDrawerAppsSignature = connSig;
            DrawerAppsWrapPanel.Children.Clear();
            DrawerAppsWrapPanel.Children.Add(new TextBlock
            {
                Text = msg,
                FontSize = 12.5,
                Foreground = new SolidColorBrush(System.Windows.Media.Color.FromRgb(180, 83, 9)),
                Margin = new Thickness(8)
            });
            return;
        }

        if (activeSess.RemoteApps.Count == 0)
        {
            string syncMsg = L10n.F("dev.drawer_syncing", activeSess.Alias);
            string syncSig = $"__sync__\t{activeSess.Id}\t{syncMsg}";
            if (syncSig == _lastDrawerAppsSignature)
                return;
            _lastDrawerAppsSignature = syncSig;
            DrawerAppsWrapPanel.Children.Clear();
            DrawerAppsWrapPanel.Children.Add(new TextBlock
            {
                Text = syncMsg,
                FontSize = 12.5,
                Foreground = (SolidColorBrush)FindResource("TextSecondary"),
                Margin = new Thickness(8)
            });
            return;
        }

        string appsSig = $"{activeSess.Id}\n" + string.Join(
            "\n",
            activeSess.RemoteApps.Select(a => $"{a.BundleId}\t{a.Name}\t{a.WindowCount}\t{a.DisplayIcon != null}")
        );
        if (appsSig == _lastDrawerAppsSignature)
            return;
        _lastDrawerAppsSignature = appsSig;

        DrawerAppsWrapPanel.Children.Clear();
        foreach (var app in activeSess.RemoteApps)
        {
            var appCard = new Border
            {
                Width = 240,
                Margin = new Thickness(0, 0, 10, 10),
                Padding = new Thickness(10, 7, 10, 7),
                CornerRadius = new CornerRadius(8),
                Background = (SolidColorBrush)FindResource("SubtleSurfaceBg"),
                BorderBrush = (SolidColorBrush)FindResource("CardBorder"),
                BorderThickness = new Thickness(1)
            };
            var row = new Grid();
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            if (app.DisplayIcon != null)
            {
                var img = new System.Windows.Controls.Image
                {
                    Source = app.DisplayIcon,
                    Width = 28,
                    Height = 28,
                    Margin = new Thickness(0, 0, 8, 0)
                };
                RenderOptions.SetBitmapScalingMode(img, BitmapScalingMode.HighQuality);
                Grid.SetColumn(img, 0);
                row.Children.Add(img);
            }

            var txt = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
            txt.Children.Add(new TextBlock { Text = app.Name, FontSize = 12.5, FontWeight = FontWeights.SemiBold, TextTrimming = TextTrimming.CharacterEllipsis });
            txt.Children.Add(new TextBlock { Text = L10n.F("dev.app_win_count", app.WindowCount), FontSize = 10.5, Foreground = (SolidColorBrush)FindResource("TextSecondary") });
            Grid.SetColumn(txt, 1);
            row.Children.Add(txt);

            var openBtn = new System.Windows.Controls.Button
            {
                Content = L10n.T("btn.open"),
                Padding = new Thickness(10, 4, 10, 4),
                FontSize = 11.5,
                VerticalAlignment = VerticalAlignment.Center,
                Style = (Style)FindResource("PrimaryButtonStyle")
            };
            var capturedApp = app;
            var capturedSess = activeSess;
            openBtn.Click += (_, _) => capturedSess.OpenApp(capturedApp);
            Grid.SetColumn(openBtn, 2);
            row.Children.Add(openBtn);

            appCard.Child = row;
            DrawerAppsWrapPanel.Children.Add(appCard);
        }

        if (switchedSession)
        {
            DrawerAppsScroller.ScrollToTop();
        }
    }

    private void RebuildTrustedPeersCard()
    {
        TrustedPeersListPanel.Children.Clear();
        if (_state.TrustedPeers.Count == 0)
        {
            TrustedPeersCard.Visibility = Visibility.Collapsed;
            return;
        }
        TrustedPeersCard.Visibility = Visibility.Visible;
        TrustedPeersHeading.Text = L10n.F("sec.trusted_heading", _state.TrustedPeers.Count);

        foreach (var tp in _state.TrustedPeers)
        {
            var row = new Grid { Margin = new Thickness(0, 4, 0, 4) };
            var left = new StackPanel { Orientation = System.Windows.Controls.Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            left.Children.Add(new TextBlock { Text = $"✅  {tp.DeviceName}", FontSize = 12.5, FontWeight = FontWeights.SemiBold });
            if (!string.IsNullOrEmpty(tp.DeviceCode))
            {
                left.Children.Add(new TextBlock
                {
                    Text = $"  ({tp.FormattedCode})",
                    FontSize = 11.5,
                    FontFamily = new System.Windows.Media.FontFamily("Consolas"),
                    Foreground = (SolidColorBrush)FindResource("TextSecondary")
                });
            }
            row.Children.Add(left);

            var revokeBtn = new System.Windows.Controls.Button
            {
                Content = L10n.T("sec.revoke_trust"),
                HorizontalAlignment = System.Windows.HorizontalAlignment.Right,
                Padding = new Thickness(10, 3, 10, 3),
                FontSize = 11,
                Style = (Style)FindResource("SecondaryButtonStyle")
            };
            var capturedTp = tp;
            revokeBtn.Click += (_, _) => _state.RevokeTrustedPeer(capturedTp);
            row.Children.Add(revokeBtn);

            TrustedPeersListPanel.Children.Add(row);
        }
    }

    // ========================================================================
    // Logs Live Updating
    // ========================================================================

    private void OnLogEntriesChanged(object? sender, NotifyCollectionChangedEventArgs e)
    {
        if (e.Action == NotifyCollectionChangedAction.Reset)
        {
            LogsListBox.Items.Clear();
            return;
        }
        if (e.NewItems != null)
        {
            foreach (OpenUULogEntry entry in e.NewItems)
            {
                if (entry.Level >= _state.SelectedLogLevel)
                {
                    LogsListBox.Items.Add(CreateLogItem(entry));
                    while (LogsListBox.Items.Count > 350)
                        LogsListBox.Items.RemoveAt(0);
                }
            }
            if (LogsListBox.Items.Count > 0)
                LogsListBox.ScrollIntoView(LogsListBox.Items[^1]);
        }
    }

    private void RefreshLogsBox()
    {
        LogsListBox.Items.Clear();
        foreach (var entry in _state.LogEntries.Where(e => e.Level >= _state.SelectedLogLevel))
        {
            LogsListBox.Items.Add(CreateLogItem(entry));
        }
        if (LogsListBox.Items.Count > 0)
            LogsListBox.ScrollIntoView(LogsListBox.Items[^1]);
    }

    private static ListBoxItem CreateLogItem(OpenUULogEntry entry)
    {
        var color = entry.Level switch
        {
            OpenUULogLevel.Error => System.Windows.Media.Color.FromRgb(248, 113, 113),
            OpenUULogLevel.Warn  => System.Windows.Media.Color.FromRgb(251, 191, 36),
            OpenUULogLevel.Debug => System.Windows.Media.Color.FromRgb(148, 163, 184),
            _                    => System.Windows.Media.Color.FromRgb(226, 232, 240)
        };
        return new ListBoxItem
        {
            Content = entry.Formatted,
            Foreground = new SolidColorBrush(color),
            Padding = new Thickness(2, 1, 2, 1)
        };
    }

    // ========================================================================
    // UI Event Handlers
    // ========================================================================

    private void DraggableTopRegion_MouseLeftButtonDown(object sender, MouseButtonEventArgs e)
    {
        if (e.ClickCount == 2)
        {
            MaxRestoreWindow_Click(sender, e);
            return;
        }
        if (e.ButtonState == MouseButtonState.Pressed)
        {
            try { DragMove(); } catch { }
        }
    }

    private void MinimizeWindow_Click(object sender, RoutedEventArgs e) => WindowState = WindowState.Minimized;

    private void MaxRestoreWindow_Click(object sender, RoutedEventArgs e)
    {
        WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized;
        UpdateMaxRestoreIcon();
    }

    private void UpdateMaxRestoreIcon()
    {
        MaxRestoreIconPath.Data = Geometry.Parse(
            WindowState == WindowState.Maximized
                ? "M 2.5,0.5 H 9.5 V 7.5 M 0.5,2.5 H 7.5 V 9.5 H 0.5 Z"
                : "M 0.5,0.5 H 9.5 V 9.5 H 0.5 Z"
        );
    }

    private void CloseWindow_Click(object sender, RoutedEventArgs e) => Close();

    private void NavRemoteBtn_Click(object sender, RoutedEventArgs e) => _state.SelectedTab = SidebarTab.RemoteHome;
    private void NavDevicesBtn_Click(object sender, RoutedEventArgs e) => _state.SelectedTab = SidebarTab.DeviceList;
    private void NavDiagnosticsBtn_Click(object sender, RoutedEventArgs e)
    {
        if (string.IsNullOrEmpty(_state.DiagSelectedDeviceId) || _state.SelectedDiagnosticDevice == null)
        {
            var first = _state.GetSortedDiagnosticDevices().FirstOrDefault();
            if (first != null)
                _state.SelectDeviceForDiagnostics(first, autoStart: false);
        }
        _state.SelectedTab = SidebarTab.LinkDiagnostics;
    }
    private void NavSecurityBtn_Click(object sender, RoutedEventArgs e) => _state.SelectedTab = SidebarTab.SecurityPermissions;
    private void NavNetworkBtn_Click(object sender, RoutedEventArgs e) => _state.SelectedTab = SidebarTab.NetworkLogs;
    private void NavSettingsBtn_Click(object sender, RoutedEventArgs e) => _state.SelectedTab = SidebarTab.GeneralSettings;

    private void ToggleHostBtn_Click(object sender, RoutedEventArgs e) => ToggleHostWithAntiFraudCheck();
    private void StartHostBtn_Click(object sender, RoutedEventArgs e) => StartHostWithAntiFraudCheck();
    private void DisconnectAllBtn_Click(object sender, RoutedEventArgs e) => _state.DisconnectAllClientSessions();

    public void ToggleHostWithAntiFraudCheck()
    {
        if (_state.IsHostRunning)
            _state.StopHostService();
        else
            StartHostWithAntiFraudCheck();
    }

    public void StartHostWithAntiFraudCheck()
    {
        if (_state.IsHostRunning || _isShowingAntiFraudDialog)
            return;

        if (!_state.SuppressAntiFraudWarning)
        {
            _isShowingAntiFraudDialog = true;
            try
            {
                var dlg = new AntiFraudWarningDialog();
                if (IsVisible && WindowState != WindowState.Minimized)
                {
                    dlg.Owner = this;
                    dlg.WindowStartupLocation = WindowStartupLocation.CenterOwner;
                }
                else
                {
                    dlg.WindowStartupLocation = WindowStartupLocation.CenterScreen;
                    dlg.Topmost = true;
                }

                if (dlg.ShowDialog() != true)
                {
                    _state.StatusLog = L10n.T("state.host_start_cancelled");
                    return;
                }

                if (dlg.DontShowAgain)
                {
                    _state.SuppressAntiFraudWarning = true;
                }
            }
            finally
            {
                _isShowingAntiFraudDialog = false;
            }
        }

        _state.StartHost();
    }

    private void CopyMyCodeBtn_Click(object sender, RoutedEventArgs e) => _state.CopyMyDeviceCode();
    private void CopyInviteBtn_Click(object sender, RoutedEventArgs e) => _state.CopyInvitationBundle();
    private void CopyTicketBtn_Click(object sender, RoutedEventArgs e) => _state.CopyMyHostTicket();

    private void HostPinBox_TextChanged(object sender, TextChangedEventArgs e)
    {
        if (!_syncingUi) _state.HostPin = HostPinBox.Text;
    }

    private void TogglePinEyeBtn_Click(object sender, RoutedEventArgs e)
        => _state.IsHostPasswordRevealed = !_state.IsHostPasswordRevealed;

    private void RegenPinBtn_Click(object sender, RoutedEventArgs e)
    {
        var menu = new ContextMenu();
        var itemCustom = new MenuItem { Header = L10n.T("home.custom_pin") };
        itemCustom.Click += (_, _) =>
        {
            _state.IsHostPasswordRevealed = true;
            Dispatcher.BeginInvoke(new Action(() =>
            {
                HostPinBox.Focus();
                HostPinBox.SelectAll();
            }));
        };
        var item6 = new MenuItem { Header = L10n.T("home.regen_6") };
        item6.Click += (_, _) => _state.RegenerateHostPin(strong: false);
        var item8 = new MenuItem { Header = L10n.T("home.regen_8") };
        item8.Click += (_, _) => _state.RegenerateHostPin(strong: true);
        menu.Items.Add(itemCustom);
        menu.Items.Add(new Separator());
        menu.Items.Add(item6);
        menu.Items.Add(item8);
        menu.PlacementTarget = RegenPinBtn;
        menu.IsOpen = true;
    }

    private void QuickBookPickerBtn_Click(object sender, RoutedEventArgs e)
    {
        var menu = new ContextMenu();
        foreach (var dev in _state.DeviceBook.Devices)
        {
            var mi = new MenuItem { Header = $"{dev.Alias} ({dev.FormattedTarget})" };
            var captured = dev;
            mi.Click += (_, _) =>
            {
                bool isDirectCustomPort = captured.Port != 39481
                    && !captured.Target.Contains(':')
                    && !DeviceCodeFormatter.IsDeviceCodeLike(captured.Target)
                    && !captured.Target.StartsWith("openuu://", StringComparison.OrdinalIgnoreCase);
                _state.QuickConnectTarget = isDirectCustomPort
                    ? $"{captured.Target}:{captured.Port}"
                    : DeviceCodeFormatter.FormatInput(captured.Target);
                _state.QuickConnectPassword = captured.SavedPassword;
                SyncAllFromState();
            };
            menu.Items.Add(mi);
        }
        menu.PlacementTarget = QuickBookPickerBtn;
        menu.IsOpen = true;
    }

    private void QuickPasswordBox_TextChanged(object sender, TextChangedEventArgs e)
    {
        if (_syncingUi) return;
        _state.QuickConnectPassword = QuickPasswordBox.Text;
        _syncingUi = true;
        try
        {
            if (QuickPasswordSecureBox.Password != _state.QuickConnectPassword)
                QuickPasswordSecureBox.Password = _state.QuickConnectPassword;
        }
        finally
        {
            _syncingUi = false;
        }
    }

    private void QuickPasswordSecureBox_PasswordChanged(object sender, RoutedEventArgs e)
    {
        if (_syncingUi) return;
        _state.QuickConnectPassword = QuickPasswordSecureBox.Password;
        _syncingUi = true;
        try
        {
            if (QuickPasswordBox.Text != _state.QuickConnectPassword)
                QuickPasswordBox.Text = _state.QuickConnectPassword;
        }
        finally
        {
            _syncingUi = false;
        }
    }

    private void ToggleQuickPwEyeBtn_Click(object sender, RoutedEventArgs e)
        => _state.IsQuickPasswordRevealed = !_state.IsQuickPasswordRevealed;

    private void QuickInput_KeyDown(object sender, System.Windows.Input.KeyEventArgs e)
    {
        if (e.Key == Key.Return || e.Key == Key.Enter)
        {
            QuickConnectAppsBtn_Click(sender, e);
            e.Handled = true;
        }
    }

    private void QuickConnectAppsBtn_Click(object sender, RoutedEventArgs e)
    {
        _state.QuickConnectTarget = QuickTargetBox.Text;
        _state.QuickConnectPassword = _state.IsQuickPasswordRevealed ? QuickPasswordBox.Text : QuickPasswordSecureBox.Password;
        _state.ConnectFromQuickInput(autoOpenDesktop: false);
    }

    private void QuickConnectDesktopBtn_Click(object sender, RoutedEventArgs e)
    {
        _state.QuickConnectTarget = QuickTargetBox.Text;
        _state.QuickConnectPassword = _state.IsQuickPasswordRevealed ? QuickPasswordBox.Text : QuickPasswordSecureBox.Password;
        _state.ConnectFromQuickInput(autoOpenDesktop: true);
    }

    private void AddDeviceBtn_Click(object sender, RoutedEventArgs e)
    {
        var dlg = new DeviceEditorDialog(null) { Owner = this };
        if (dlg.ShowDialog() == true)
        {
            _state.DeviceBook.AddOrUpdateDevice(
                alias: dlg.ResultAlias,
                target: dlg.ResultTarget,
                port: dlg.ResultPort,
                savedPassword: dlg.ResultPassword,
                groupTag: dlg.ResultGroup,
                isFavorite: dlg.ResultFavorite,
                notes: dlg.ResultNotes
            );
            _state.ProbeAllSavedDevicesNow();
        }
    }

    private void OpenEditDeviceDialog(ManagedRemoteDevice dev)
    {
        var dlg = new DeviceEditorDialog(dev) { Owner = this };
        if (dlg.ShowDialog() == true)
        {
            var saved = _state.DeviceBook.AddOrUpdateDevice(
                id: dev.Id,
                alias: dlg.ResultAlias,
                target: dlg.ResultTarget,
                port: dlg.ResultPort,
                savedPassword: dlg.ResultPassword,
                groupTag: dlg.ResultGroup,
                isFavorite: dlg.ResultFavorite,
                notes: dlg.ResultNotes
            );
            if (_state.GetSession(dev.Id) is { } s)
            {
                s.Alias = saved.Alias;
                s.Target = saved.Target;
                s.Port = saved.Port;
            }
            _state.ProbeAllSavedDevicesNow();
        }
    }

    private void DeviceSearchBox_TextChanged(object sender, TextChangedEventArgs e)
    {
        if (_syncingUi || !IsInitialized) return;
        RebuildDeviceBookPage();
    }
    private void RefreshOnlineBtn_Click(object sender, RoutedEventArgs e) => _state.ProbeAllSavedDevicesNow();

    private void DrawerRefreshAppsBtn_Click(object sender, RoutedEventArgs e)
    {
        var active = _state.ConnectedSessions.FirstOrDefault(s => s.Id == _state.SelectedSessionId)
                     ?? _state.ConnectedSessions.FirstOrDefault();
        active?.RefreshApps();
    }

    private void DrawerCollapseBtn_Click(object sender, RoutedEventArgs e)
    {
        if (!_isDrawerCollapsed && DrawerContentRow.ActualHeight > 56.0)
        {
            _state.DrawerHeight = ClampDrawerHeight(DrawerContentRow.ActualHeight);
        }
        _isDrawerCollapsed = !_isDrawerCollapsed;
        RebuildDeviceBookPage();
    }

    private void DrawerGridSplitter_DragStarted(object sender, System.Windows.Controls.Primitives.DragStartedEventArgs e)
    {
        _isDraggingDrawerSplitter = true;
        if (_isDrawerCollapsed)
        {
            _isDrawerCollapsed = false;
            DrawerCollapseBtn.Content = "▾";
            RebuildDrawerContents();
        }
    }

    private void DrawerGridSplitter_DragDelta(object sender, System.Windows.Controls.Primitives.DragDeltaEventArgs e)
    {
        if (_isDrawerCollapsed && DrawerContentRow.ActualHeight > 56.0)
        {
            _isDrawerCollapsed = false;
            DrawerCollapseBtn.Content = "▾";
            RebuildDrawerContents();
        }
    }

    private void DrawerGridSplitter_DragCompleted(object sender, System.Windows.Controls.Primitives.DragCompletedEventArgs e)
    {
        _isDraggingDrawerSplitter = false;
        if (_state.ConnectedSessions.Count == 0)
            return;

        double finalH = DrawerContentRow.ActualHeight;
        DevicesGridRow.Height = new GridLength(1, GridUnitType.Star);
        if (finalH <= 56.0)
        {
            _isDrawerCollapsed = true;
            DrawerContentRow.Height = new GridLength(42);
            DrawerCollapseBtn.Content = "▴";
        }
        else
        {
            _isDrawerCollapsed = false;
            double clamped = ClampDrawerHeight(finalH);
            _state.DrawerHeight = clamped;
            DrawerContentRow.Height = new GridLength(clamped);
            DrawerCollapseBtn.Content = "▾";
        }
        RebuildDrawerContents();
    }

    private void DrawerGridSplitter_MouseDoubleClick(object sender, MouseButtonEventArgs e)
    {
        if (_state.ConnectedSessions.Count == 0)
            return;

        _isDraggingDrawerSplitter = false;
        _isDrawerCollapsed = false;
        _state.DrawerHeight = 215.0;
        DevicesGridRow.Height = new GridLength(1, GridUnitType.Star);
        DrawerContentRow.Height = new GridLength(ClampDrawerHeight(215.0));
        DrawerCollapseBtn.Content = "▾";
        RebuildDrawerContents();
        e.Handled = true;
    }

    private void LanguageCombo_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_syncingUi || !IsInitialized) return;
        if (LanguageCombo.SelectedIndex >= 0)
            _state.SelectedLanguage = (AppLanguage)LanguageCombo.SelectedIndex;
    }

    private void QualityAutoBtn_Click(object sender, RoutedEventArgs e) => _state.DefaultQualityMode = 0;
    private void QualityHighBtn_Click(object sender, RoutedEventArgs e) => _state.DefaultQualityMode = 1;
    private void QualityLockedBtn_Click(object sender, RoutedEventArgs e) => _state.DefaultQualityMode = StreamQualityModes.Locked;
    private void QualityBalancedBtn_Click(object sender, RoutedEventArgs e) => _state.DefaultQualityMode = 2;
    private void QualitySmoothBtn_Click(object sender, RoutedEventArgs e) => _state.DefaultQualityMode = 3;
    private void QualityLowBtn_Click(object sender, RoutedEventArgs e) => _state.DefaultQualityMode = 4;

    private void Fps30Btn_Click(object sender, RoutedEventArgs e) => _state.TargetFps = 30;
    private void Fps45Btn_Click(object sender, RoutedEventArgs e) => _state.TargetFps = 45;
    private void Fps60Btn_Click(object sender, RoutedEventArgs e) => _state.TargetFps = 60;

    private void QualityCheck_Changed(object sender, RoutedEventArgs e)
    {
        if (_syncingUi || !IsInitialized) return;
        _state.DynamicResolutionBoost = DynResCheck.IsChecked == true;
        _state.ShowDebugHud = DebugHudCheck.IsChecked == true;
        _state.RemoteAudioEnabled = RemoteAudioCheck.IsChecked == true;
        _state.MuteHostAudioDuringRemote = MuteHostAudioCheck.IsChecked == true;
        MuteHostAudioCheck.IsEnabled = _state.RemoteAudioEnabled;
        _state.ClipboardSyncEnabled = ClipboardSyncCheck.IsChecked == true;
        _state.NotificationSyncEnabled = NotifSyncCheck.IsChecked == true;
        _state.MapCtrlToMacCommand = MapCtrlToCmdCheck.IsChecked == true;
        _state.SilentClickMode = SilentClickCheck.IsChecked == true;
        _state.HoverCursorSync = HoverCursorCheck.IsChecked == true;
        _state.PreventDisplaySleep = PreventSleepCheck.IsChecked == true;
    }

    private void RelaunchAdminBtn_Click(object sender, RoutedEventArgs e) => _state.RelaunchAsAdministrator();

    private async void InstallServiceBtn_Click(object sender, RoutedEventArgs e)
        => await _state.InstallAndEnableWindowsServiceAsync();

    private async void StartServiceBtn_Click(object sender, RoutedEventArgs e)
        => await _state.StartWindowsServiceAsync();

    private async void RestartServiceBtn_Click(object sender, RoutedEventArgs e)
        => await _state.RestartWindowsServiceAsync();

    private async void UninstallServiceBtn_Click(object sender, RoutedEventArgs e)
        => await _state.UninstallWindowsServiceAsync();

    private async void LaunchAtStartupCheck_Changed(object sender, RoutedEventArgs e)
    {
        if (_syncingUi || !IsInitialized) return;
        await _state.SetLaunchAtStartupAsync(LaunchAtStartupCheck.IsChecked == true);
    }

    private void AutoStartHostCheck_Changed(object sender, RoutedEventArgs e)
    {
        if (_syncingUi || !IsInitialized) return;
        _state.AutoStartHostOnLaunch = AutoStartHostCheck.IsChecked == true;
    }

    private void WanFormField_Changed(object sender, TextChangedEventArgs e)
    {
        if (!_syncingUi && IsInitialized)
            _wanFormDirty = true;
    }

    private void WanFormCheck_Changed(object sender, RoutedEventArgs e)
    {
        if (!_syncingUi && IsInitialized)
            _wanFormDirty = true;
    }

    private void ResetPublicWanBtn_Click(object sender, RoutedEventArgs e)
    {
        // Switching servers must not change the user's saved routing consent.
        _wanFormDirty = !_state.SaveWanSettings(new WanConfigModel
        {
            AllowDirectInterface = _state.WanAllowDirectInterface
        });
        SyncAllFromState();
    }

    private void SaveWanBtn_Click(object sender, RoutedEventArgs e)
    {
        _wanFormDirty = !_state.SaveWanSettings(new WanConfigModel
        {
            CoordUrl = WanCoordBox.Text.Trim(),
            RelayUrl = WanRelayBox.Text.Trim(),
            RelayAuthToken = WanTokenBox.Text.Trim(),
            AllowInsecureTls = WanInsecureCheck.IsChecked == true,
            AllowDirectInterface = WanDirectInterfaceCheck.IsChecked == true
        });
        SyncAllFromState();
    }

    private void CopyDeployPromptOnlyBtn_Click(object sender, RoutedEventArgs e) => CopyDeployPrompt(openGithub: false);
    private void CopyDeployPromptOpenGithubBtn_Click(object sender, RoutedEventArgs e) => CopyDeployPrompt(openGithub: true);

    private void CopyDeployPrompt(bool openGithub)
    {
        _state.CopyTextWithoutSyncEcho(
            SelfHostAiPrompt,
            openGithub ? L10n.T("net.log_copied_gh") : L10n.T("net.log_copied_only")
        );
        CopiedPromptBadge.Visibility = Visibility.Visible;
        if (openGithub)
        {
            try { Process.Start(new ProcessStartInfo(GithubRepoUrl) { UseShellExecute = true }); } catch { }
        }
        var timer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(2.5) };
        timer.Tick += (_, _) =>
        {
            timer.Stop();
            CopiedPromptBadge.Visibility = Visibility.Collapsed;
        };
        timer.Start();
    }

    private void LogLevelCombo_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_syncingUi || !IsInitialized) return;
        if (LogLevelCombo.SelectedIndex >= 0)
        {
            _state.SelectedLogLevel = (OpenUULogLevel)LogLevelCombo.SelectedIndex;
            RefreshLogsBox();
        }
    }

    private void ShowSoftwareUpdateDialog()
    {
        if (_activeUpdateDialog != null && _activeUpdateDialog.IsLoaded)
        {
            _activeUpdateDialog.Activate();
            return;
        }
        var dlg = new SoftwareUpdateDialog(_state.Updater);
        if (IsVisible)
            dlg.Owner = this;
        _activeUpdateDialog = dlg;
        dlg.Closed += (_, _) => _activeUpdateDialog = null;
        dlg.Show();
    }

    private void OpenUpdateDialogBtn_Click(object sender, RoutedEventArgs e) => ShowSoftwareUpdateDialog();

    private GroupChatDialog? _activeGroupChatDialog;
    private AnnouncementsDialog? _activeAnnouncementsDialog;

    private void OpenGroupChatBtn_Click(object sender, RoutedEventArgs e)
    {
        if (_activeGroupChatDialog != null)
        {
            _activeGroupChatDialog.Activate();
            return;
        }
        var dlg = new GroupChatDialog(_state.CommunityFeed) { Owner = this };
        _activeGroupChatDialog = dlg;
        dlg.Closed += (_, _) => _activeGroupChatDialog = null;
        dlg.Show();
    }

    private void OpenAnnouncementsBtn_Click(object sender, RoutedEventArgs e)
    {
        if (_activeAnnouncementsDialog != null)
        {
            _activeAnnouncementsDialog.Activate();
            return;
        }
        var dlg = new AnnouncementsDialog(_state.CommunityFeed) { Owner = this };
        _activeAnnouncementsDialog = dlg;
        dlg.Closed += (_, _) => _activeAnnouncementsDialog = null;
        dlg.Show();
    }

    private async void CheckUpdatesNowBtn_Click(object sender, RoutedEventArgs e)
    {
        await _state.Updater.CheckForUpdatesAsync(manual: true);
    }

    private void UpdatePolicyCombo_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_syncingUi || !IsInitialized) return;
        if (UpdatePolicyCombo.SelectedIndex >= 0)
            _state.Updater.Policy = (UpdateCheckPolicy)UpdatePolicyCombo.SelectedIndex;
    }

    private async void UpdateChannelCombo_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_syncingUi || !IsInitialized) return;
        if (UpdateChannelCombo.SelectedIndex >= 0)
        {
            var next = (UpdateChannel)UpdateChannelCombo.SelectedIndex;
            if (_state.Updater.Channel != next)
            {
                _state.Updater.Channel = next;
                await _state.Updater.CheckForUpdatesAsync(manual: false, suppressDialog: true);
            }
        }
    }

    private void CopyDiagLogsBtn_Click(object sender, RoutedEventArgs e) => _state.CopyDiagnosticLogs();
    private void OpenLogDirBtn_Click(object sender, RoutedEventArgs e) => _state.RevealLogDirectoryInExplorer();
    private void ClearLogsBtn_Click(object sender, RoutedEventArgs e) => _state.ClearDiagnosticLogs();

    // ========================================================================
    // PAGE 2.5: 链路检测 (Link Health Diagnostics)
    // ========================================================================

    private bool _diagTechExpanded;

    private void DiagHeaderActionBtn_Click(object sender, RoutedEventArgs e)
    {
        // Cancel only the probe running for the device on screen; otherwise an explicit Start (supersedes any background probe).
        if (_state.DiagIsRunningForSelected)
            _state.CancelLinkDiagnostics();
        else
            _state.StartLinkDiagnostics();
    }

    private void DiagPasswordSecureBox_PasswordChanged(object sender, RoutedEventArgs e)
    {
        if (_syncingUi) return;
        _state.DiagPasswordInput = DiagPasswordSecureBox.Password;
        DiagPwStartBtn.IsEnabled = !string.IsNullOrWhiteSpace(_state.DiagPasswordInput);
    }

    private void DiagPasswordSecureBox_KeyDown(object sender, System.Windows.Input.KeyEventArgs e)
    {
        if (e.Key == System.Windows.Input.Key.Enter && !string.IsNullOrWhiteSpace(DiagPasswordSecureBox.Password))
        {
            _state.StartLinkDiagnostics(DiagPasswordSecureBox.Password);
        }
    }

    private void DiagRememberPwCheck_Changed(object sender, RoutedEventArgs e)
    {
        if (_syncingUi) return;
        _state.DiagRememberPassword = DiagRememberPwCheck.IsChecked == true;
    }

    private void DiagPwStartBtn_Click(object sender, RoutedEventArgs e)
    {
        _state.StartLinkDiagnostics(DiagPasswordSecureBox.Password);
    }

    private void DiagStartNowBtn_Click(object sender, RoutedEventArgs e)
    {
        _state.StartLinkDiagnostics();
    }

    // ========================================================================
    // 链路检测 (Link Check) page — layout mirrors macOS LinkDiagnosticsView.swift
    // ========================================================================

    private sealed record DiagEvalContext(LinkDiagReportModel Report, VideoStreamTelemetry? LiveSnap, EvaluatedLinkDiagnosis Evaluated);

    private const double DiagWideLayoutMinWidth = 640;
    private const string DiagCopyReport = "report";
    private const string DiagCopyRouterAi = "router_ai";
    private const string DiagCopyProxyRules = "proxy_rules";
    private const string DiagCopyProxyAi = "proxy_ai";

    private static readonly System.Windows.Media.FontFamily DiagIconFont = new("Segoe Fluent Icons, Segoe MDL2 Assets");
    private static readonly System.Windows.Media.FontFamily DiagMonoFont = new("Consolas");

    private bool _diagWideLayout = true;
    private bool _diagGuidesExpanded;
    private string? _diagCopiedKey;
    private System.Windows.Threading.DispatcherTimer? _diagCopiedTimer;
    private Func<string>? _diagHeaderCopyPayload;

    private void DiagHeaderCopyBtn_Click(object sender, RoutedEventArgs e)
    {
        if (_diagHeaderCopyPayload == null) return;
        CopyDiagText(_diagHeaderCopyPayload(), DiagCopyReport);
    }

    private void DiagReportScroll_SizeChanged(object sender, SizeChangedEventArgs e)
    {
        if (!e.WidthChanged) return;
        bool wide = e.NewSize.Width >= DiagWideLayoutMinWidth;
        if (wide == _diagWideLayout) return;
        _diagWideLayout = wide;
        RefreshDiagPageNow();
    }

    /// Rebuilds the Link Check page outside of SyncAllFromState (copy toasts, responsive relayout).
    private void RefreshDiagPageNow()
    {
        if (_state.SelectedTab != SidebarTab.LinkDiagnostics) return;
        bool prev = _syncingUi;
        _syncingUi = true;
        try
        {
            RebuildLinkDiagnosticsPage();
        }
        finally
        {
            _syncingUi = prev;
        }
    }

    private void CopyDiagText(string text, string copyKey)
    {
        try
        {
            System.Windows.Clipboard.SetText(text);
        }
        catch
        {
            return;
        }
        _diagCopiedKey = copyKey;
        _diagCopiedTimer?.Stop();
        var timer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(2.0) };
        timer.Tick += (_, _) =>
        {
            timer.Stop();
            if (_diagCopiedKey == copyKey)
            {
                _diagCopiedKey = null;
                RefreshDiagPageNow();
            }
        };
        _diagCopiedTimer = timer;
        timer.Start();
        RefreshDiagPageNow();
    }

    private void RebuildLinkDiagnosticsPage()
    {
        var devices = _state.GetSortedDiagnosticDevices();
        DiagDeviceCountBadge.Text = $"{devices.Count}";

        if (devices.Count == 0)
        {
            DiagEmptyPanel.Visibility = Visibility.Visible;
            DiagMainGrid.Visibility = Visibility.Collapsed;
            return;
        }

        DiagEmptyPanel.Visibility = Visibility.Collapsed;
        DiagMainGrid.Visibility = Visibility.Visible;

        // Focus the first device when nothing (or a deleted device) is selected. Never starts a probe.
        if (_state.SelectedDiagnosticDevice == null)
            _state.SelectDeviceForDiagnostics(devices[0], autoStart: false);

        var selectedDev = _state.SelectedDiagnosticDevice ?? devices[0];
        bool hevcOk = OpenUU.Client.VideoDisplayRenderer.ProbeHevcDecoderSupported();
        if (DiagReportScroll.ActualWidth > 0)
            _diagWideLayout = DiagReportScroll.ActualWidth >= DiagWideLayoutMinWidth;

        // 1. Left device rail
        DiagDeviceListPanel.Children.Clear();
        foreach (var dev in devices)
            DiagDeviceListPanel.Children.Add(BuildDiagRailRow(dev, dev.Id == selectedDev.Id, hevcOk));

        // 2. Device action header
        bool runningHere = _state.DiagIsRunningForSelected;
        var selSess = _state.GetSession(selectedDev.Id);
        bool selConn = selSess?.IsConnected == true;
        var ctx = runningHere ? null : BuildDiagContext(selectedDev.Id, selConn ? selSess?.PrimaryVideoTelemetry : null, hevcOk);
        SyncDiagHeader(selectedDev, selConn, runningHere, ctx);

        // 3. Password card (preserve focus while typing!)
        bool showPw = _state.DiagNeedsPasswordPrompt && !runningHere;
        DiagPasswordCard.Visibility = showPw ? Visibility.Visible : Visibility.Collapsed;
        if (showPw)
        {
            if (!DiagPasswordSecureBox.IsKeyboardFocused && DiagPasswordSecureBox.Password != _state.DiagPasswordInput)
                DiagPasswordSecureBox.Password = _state.DiagPasswordInput;
            DiagRememberPwCheck.IsChecked = _state.DiagRememberPassword;
            DiagPwStartBtn.IsEnabled = !string.IsNullOrWhiteSpace(_state.DiagPasswordInput);
        }

        // 4. Running / Ready / Report sections
        DiagRunningCard.Visibility = runningHere ? Visibility.Visible : Visibility.Collapsed;
        DiagResultStackPanel.Children.Clear();
        if (runningHere)
        {
            DiagStageText.Text = DescribeDiagStage(_state.DiagStageKey);
            DiagPctText.Text = $"{(int)(_state.DiagProgressValue * 100)}%";
            DiagProgressBar.Value = _state.DiagProgressValue;
            DiagReadyCard.Visibility = Visibility.Collapsed;
            return;
        }

        if (ctx == null)
        {
            DiagReadyCard.Visibility = showPw ? Visibility.Collapsed : Visibility.Visible;
            return;
        }

        DiagReadyCard.Visibility = Visibility.Collapsed;
        AppendDiagVerdictBanner(ctx);
        if (ctx.Report.Ok)
        {
            AppendDiagTuningBar(ctx.Evaluated);
            AppendDiagDimensionGrid(ctx.Evaluated.Items);
        }
        AppendDiagOptimizationGuides(ctx.Report, ctx.Evaluated);
        if (ctx.Report.Ok)
            AppendDiagTechnicalMetrics(ctx.Report, ctx.LiveSnap);
    }

    private DiagEvalContext? BuildDiagContext(string deviceId, VideoStreamTelemetry? liveTelemetry, bool hevcOk)
    {
        if (!_state.DiagReportsByDeviceId.TryGetValue(deviceId, out var report))
            return null;
        _state.DiagTelemetryByDeviceId.TryGetValue(deviceId, out var cachedSnap);
        var liveSnap = liveTelemetry ?? cachedSnap;
        return new DiagEvalContext(report, liveSnap, LinkDiagnosisEvaluator.Evaluate(report, liveSnap, hevcOk));
    }

    private static string DescribeDiagStage(string stageKey) => stageKey switch
    {
        "stage:path" => L10n.T("diag.stage_path"),
        "stage:latency" => L10n.T("diag.stage_latency"),
        "stage:bandwidth" => L10n.T("diag.stage_bandwidth"),
        "stage:summary" => L10n.T("diag.stage_summary"),
        _ => L10n.T("diag.stage_handshake")
    };

    private static string FormatDiagCheckedAt(DateTime at) =>
        at.Date == DateTime.Today ? at.ToString("t") : at.ToString("g");

    // ---- Left device rail ---------------------------------------------------

    private Border BuildDiagRailRow(ManagedRemoteDevice dev, bool isSelected, bool hevcOk)
    {
        bool isConn = _state.GetSession(dev.Id)?.IsConnected == true;
        var presence = _state.DeviceBook.GetPresence(dev.Id);
        bool reachable = isConn || presence.IsOnline();
        bool needsPw = !_state.CanDiagnoseWithoutPasswordPrompt(dev);
        bool testing = _state.DiagIsRunning && _state.DiagTestingDeviceId == dev.Id;
        DiagHealthLevel? level = null;
        if (_state.DiagReportsByDeviceId.TryGetValue(dev.Id, out var cachedReport))
        {
            _state.DiagTelemetryByDeviceId.TryGetValue(dev.Id, out var cachedTele);
            level = LinkDiagnosisEvaluator.Evaluate(cachedReport, cachedTele, hevcOk).OverallLevel;
        }

        var accent = DiagBrush("AccentBrush");
        var green = DiagBrush("OnlineGreen");
        var secondary = DiagBrush("TextSecondary");

        var rowBd = new Border
        {
            CornerRadius = new CornerRadius(9),
            Padding = new Thickness(10, 8, 10, 8),
            Margin = new Thickness(0, 0, 0, 4),
            Cursor = System.Windows.Input.Cursors.Hand,
            Background = isSelected ? DiagAlpha(30, accent.Color) : System.Windows.Media.Brushes.Transparent,
            BorderBrush = isSelected ? DiagAlpha(90, accent.Color) : System.Windows.Media.Brushes.Transparent,
            BorderThickness = new Thickness(1)
        };

        var grid = new Grid();
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(16) });

        var tileAccent = isSelected ? accent : (isConn ? green : secondary);
        var tile = CreateDiagIconTile("\uE977", tileAccent, 32, 15, 8);
        tile.Background = isSelected ? DiagAlpha(36, accent.Color) : DiagAlpha(14, System.Windows.Media.Color.FromRgb(15, 23, 42));
        tile.VerticalAlignment = VerticalAlignment.Center;
        tile.Margin = new Thickness(0, 0, 10, 0);
        Grid.SetColumn(tile, 0);
        grid.Children.Add(tile);

        var textCol = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        var titleRow = new StackPanel { Orientation = System.Windows.Controls.Orientation.Horizontal };
        titleRow.Children.Add(new TextBlock
        {
            Text = dev.Alias,
            FontSize = 13,
            FontWeight = isSelected ? FontWeights.SemiBold : FontWeights.Medium,
            Foreground = DiagBrush("TextPrimary"),
            MaxWidth = needsPw ? 104 : 120,
            TextTrimming = TextTrimming.CharacterEllipsis,
            VerticalAlignment = VerticalAlignment.Center
        });
        if (needsPw)
        {
            titleRow.Children.Add(new TextBlock
            {
                Text = "\uE72E",
                FontFamily = DiagIconFont,
                FontSize = 10,
                Margin = new Thickness(5, 1, 0, 0),
                Foreground = DiagBrush("WarnAmber"),
                ToolTip = L10n.T("diag.need_pw_badge"),
                VerticalAlignment = VerticalAlignment.Center
            });
        }
        textCol.Children.Add(titleRow);

        var statusRow = new StackPanel { Orientation = System.Windows.Controls.Orientation.Horizontal, Margin = new Thickness(0, 3, 0, 0) };
        statusRow.Children.Add(new System.Windows.Shapes.Ellipse
        {
            Width = 6,
            Height = 6,
            Fill = reachable ? green : DiagAlpha(115, System.Windows.Media.Color.FromRgb(148, 163, 184)),
            Margin = new Thickness(0, 0, 5, 0),
            VerticalAlignment = VerticalAlignment.Center
        });
        statusRow.Children.Add(new TextBlock
        {
            Text = isConn ? L10n.T("dev.status_connected") : presence.GetLabel(),
            FontSize = 11,
            Foreground = reachable ? green : secondary,
            TextTrimming = TextTrimming.CharacterEllipsis,
            VerticalAlignment = VerticalAlignment.Center
        });
        textCol.Children.Add(statusRow);
        Grid.SetColumn(textCol, 1);
        grid.Children.Add(textCol);

        FrameworkElement? slot = null;
        if (testing)
        {
            slot = new TextBlock
            {
                Text = "\uE895",
                FontFamily = DiagIconFont,
                FontSize = 11,
                Foreground = accent,
                ToolTip = DescribeDiagStage(_state.DiagStageKey)
            };
        }
        else if (level is DiagHealthLevel lvl)
        {
            var (_, _, lvlAccent) = GetLevelColors(lvl);
            slot = new System.Windows.Shapes.Ellipse
            {
                Width = 12,
                Height = 12,
                Fill = lvlAccent,
                Stroke = DiagAlpha(80, lvlAccent.Color),
                StrokeThickness = 2.5,
                ToolTip = LinkDiagnosisEvaluator.GetBadgeText(lvl)
            };
        }
        if (slot != null)
        {
            slot.HorizontalAlignment = System.Windows.HorizontalAlignment.Center;
            slot.VerticalAlignment = VerticalAlignment.Center;
            Grid.SetColumn(slot, 2);
            grid.Children.Add(slot);
        }

        rowBd.Child = grid;
        var captured = dev;
        rowBd.MouseLeftButtonUp += (_, _) => _state.SelectDeviceForDiagnostics(captured, autoStart: false);
        return rowBd;
    }

    // ---- Device action header ------------------------------------------------

    private void SyncDiagHeader(ManagedRemoteDevice dev, bool isConn, bool runningHere, DiagEvalContext? ctx)
    {
        // Wide: actions share the identity row. Narrow (< DiagWideLayoutMinWidth): actions drop to a right-aligned second row
        // so the alias/code pill keep their full width (mirrors macOS ViewThatFits fallback).
        if (_diagWideLayout)
        {
            Grid.SetRow(DiagHeaderActionsPanel, 0);
            Grid.SetColumn(DiagHeaderActionsPanel, 2);
            Grid.SetColumnSpan(DiagHeaderActionsPanel, 1);
            DiagHeaderActionsPanel.HorizontalAlignment = System.Windows.HorizontalAlignment.Stretch;
            DiagHeaderActionsPanel.Margin = new Thickness(0);
            DiagHeaderIdentityPanel.Margin = new Thickness(0, 0, 12, 0);
        }
        else
        {
            Grid.SetRow(DiagHeaderActionsPanel, 1);
            Grid.SetColumn(DiagHeaderActionsPanel, 0);
            Grid.SetColumnSpan(DiagHeaderActionsPanel, 3);
            DiagHeaderActionsPanel.HorizontalAlignment = System.Windows.HorizontalAlignment.Right;
            DiagHeaderActionsPanel.Margin = new Thickness(0, 12, 0, 0);
            DiagHeaderIdentityPanel.Margin = new Thickness(0);
        }

        var tileAccent = isConn ? DiagBrush("OnlineGreen") : DiagBrush("AccentBrush");
        DiagHeaderIconBorder.Background = DiagAlpha(36, tileAccent.Color);
        DiagHeaderIconText.Text = isConn ? "\uE945" : "\uE9D9";
        DiagHeaderIconText.Foreground = tileAccent;

        DiagSelectedAliasText.Text = dev.Alias;
        DiagSelectedTargetText.Text = dev.FormattedTarget;
        DiagLiveTagBorder.Visibility = isConn ? Visibility.Visible : Visibility.Collapsed;

        if (ctx != null)
        {
            var (_, _, lvlAccent) = GetLevelColors(ctx.Evaluated.OverallLevel);
            DiagHeaderStatusDot.Fill = lvlAccent;
            DiagHeaderStatusDot.Visibility = Visibility.Visible;
        }
        else
        {
            DiagHeaderStatusDot.Visibility = Visibility.Collapsed;
        }

        if (runningHere)
            DiagModeSubText.Text = DescribeDiagStage(_state.DiagStageKey);
        else if (_state.DiagCheckedAtByDeviceId.TryGetValue(dev.Id, out var checkedAt))
            DiagModeSubText.Text = L10n.F("diag.last_checked", FormatDiagCheckedAt(checkedAt));
        else
            DiagModeSubText.Text = isConn ? L10n.T("diag.mode_live_desc") : L10n.T("diag.mode_probe_desc");

        // Secondary: 复制体检报告 (only when a report exists for this device)
        if (ctx != null)
        {
            var report = ctx.Report;
            var liveSnap = ctx.LiveSnap;
            var evaluated = ctx.Evaluated;
            _diagHeaderCopyPayload = () => LinkDiagnosisEvaluator.BuildCopyableReport(dev, report, liveSnap, evaluated);
            DiagHeaderCopyBtn.Visibility = Visibility.Visible;
            DiagHeaderCopyBtn.Content = CreateDiagButtonContent(
                _diagCopiedKey == DiagCopyReport ? "\uE73E" : "\uE8C8",
                _diagCopiedKey == DiagCopyReport ? L10n.T("diag.copied_btn") : L10n.T("diag.copy_report_btn"));
        }
        else
        {
            _diagHeaderCopyPayload = null;
            DiagHeaderCopyBtn.Visibility = Visibility.Collapsed;
        }

        // Primary: 开始检测 / 重新检测 / 取消 — same font size and height as the secondary button so both sit on one baseline.
        bool hasTyped = !string.IsNullOrWhiteSpace(_state.DiagPasswordInput);
        if (runningHere)
        {
            DiagHeaderActionBtn.Visibility = Visibility.Visible;
            DiagHeaderActionBtn.Style = (Style)FindResource("SecondaryButtonStyle");
            DiagHeaderActionBtn.Padding = new Thickness(12, 7, 12, 7);
            DiagHeaderActionBtn.Content = CreateDiagButtonContent("\uE71A", L10n.T("btn.cancel"));
        }
        else if (!_state.DiagNeedsPasswordPrompt || hasTyped)
        {
            DiagHeaderActionBtn.Visibility = Visibility.Visible;
            DiagHeaderActionBtn.Style = (Style)FindResource("PrimaryButtonStyle");
            DiagHeaderActionBtn.Padding = new Thickness(14, 8, 14, 8);
            DiagHeaderActionBtn.Content = ctx == null
                ? CreateDiagButtonContent("\uE768", L10n.T("diag.start_btn"))
                : CreateDiagButtonContent("\uE72C", L10n.T("diag.retest_btn"));
        }
        else
        {
            DiagHeaderActionBtn.Visibility = Visibility.Collapsed;
        }
        DiagHeaderActionBtn.FontSize = 12.5;
    }

    // ---- Verdict banner + KPI strip -------------------------------------------

    private void AppendDiagVerdictBanner(DiagEvalContext ctx)
    {
        var level = ctx.Evaluated.OverallLevel;
        var (bg, border, accent) = GetLevelColors(level);
        var card = new Border
        {
            CornerRadius = new CornerRadius(12),
            Padding = new Thickness(16),
            Margin = new Thickness(0, 0, 0, 14),
            Background = bg,
            BorderBrush = border,
            BorderThickness = new Thickness(1)
        };

        var col = new StackPanel();
        var top = new Grid();
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

        var tile = CreateDiagIconTile(DiagLevelGlyph(level), accent, 36, 17, 10);
        tile.Margin = new Thickness(0, 0, 12, 0);
        Grid.SetColumn(tile, 0);
        top.Children.Add(tile);

        var textCol = new StackPanel();
        var titleDock = new DockPanel { LastChildFill = true };
        var pill = CreateDiagStatusPill(level, accent);
        pill.Margin = new Thickness(0, 1, 8, 0);
        pill.VerticalAlignment = VerticalAlignment.Top;
        DockPanel.SetDock(pill, Dock.Left);
        titleDock.Children.Add(pill);
        titleDock.Children.Add(new TextBlock
        {
            Text = ctx.Evaluated.HeroTitle,
            FontSize = 15,
            FontWeight = FontWeights.Bold,
            Foreground = DiagBrush("TextPrimary"),
            TextWrapping = TextWrapping.Wrap,
            VerticalAlignment = VerticalAlignment.Center
        });
        textCol.Children.Add(titleDock);
        textCol.Children.Add(new TextBlock
        {
            Text = ctx.Evaluated.HeroSummary,
            FontSize = 12.5,
            Foreground = DiagRgb(51, 65, 85),
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(0, 5, 0, 0)
        });
        Grid.SetColumn(textCol, 1);
        top.Children.Add(textCol);
        col.Children.Add(top);

        if (ctx.Report.Ok)
        {
            var strip = BuildDiagKpiStrip(ctx.Report);
            strip.Margin = new Thickness(0, 14, 0, 0);
            col.Children.Add(strip);
        }

        card.Child = col;
        DiagResultStackPanel.Children.Add(card);
    }

    private Border BuildDiagKpiStrip(LinkDiagReportModel report)
    {
        string chanText = report.LinkMode switch
        {
            "lan" => L10n.T("tier.lan"),
            "wan_direct" => report.IsIpv6 ? "IPv6 P2P" : L10n.T("tier.p2p"),
            _ => L10n.T("tier.relay")
        };
        if (report.IsTailscale || report.LinkTransport == "iroh")
            chanText = StreamNetworkTierExtensions.Parse(report.LinkMode).RouteLabel(report.LinkTransport);
        var metrics = new List<(string Label, string Value)>
        {
            (L10n.T("diag.pill_channel"), chanText),
            (L10n.T("diag.pill_rtt"), $"{report.RttAvgMs} ms"),
            (L10n.T("diag.pill_jitter"), $"{report.JitterMs} ms")
        };
        if (report.DownlinkMbps > 0)
            metrics.Add((L10n.T("diag.pill_bw"), $"{report.DownlinkMbps:F1} Mbps"));
        metrics.Add((L10n.T("diag.pill_loss"), $"{report.LossPercent:F1}%"));

        // Equal-width columns: 5 KPIs (or 4 when bandwidth was not measured).
        var grid = new System.Windows.Controls.Primitives.UniformGrid { Rows = 1, Columns = metrics.Count };
        var divider = DiagAlpha(22, System.Windows.Media.Color.FromRgb(15, 23, 42));
        for (int i = 0; i < metrics.Count; i++)
        {
            var cell = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
            cell.Children.Add(new TextBlock
            {
                Text = metrics[i].Label,
                FontSize = 10.5,
                Foreground = DiagBrush("TextSecondary"),
                TextTrimming = TextTrimming.CharacterEllipsis
            });
            var valueTxt = new TextBlock
            {
                Text = metrics[i].Value,
                FontSize = 14,
                FontWeight = FontWeights.SemiBold,
                Foreground = DiagBrush("TextPrimary")
            };
            System.Windows.Documents.Typography.SetNumeralAlignment(valueTxt, FontNumeralAlignment.Tabular);
            // Scale long values ("LAN Direct", "100.0 Mbps") down to fit the equal-width cell instead of ellipsizing.
            cell.Children.Add(new System.Windows.Controls.Viewbox
            {
                Stretch = Stretch.Uniform,
                StretchDirection = StretchDirection.DownOnly,
                HorizontalAlignment = System.Windows.HorizontalAlignment.Left,
                Margin = new Thickness(0, 3, 0, 0),
                Child = valueTxt
            });
            grid.Children.Add(new Border
            {
                BorderBrush = divider,
                BorderThickness = new Thickness(i == 0 ? 0 : 1, 0, 0, 0),
                Padding = _diagWideLayout ? new Thickness(12, 0, 12, 0) : new Thickness(8, 0, 8, 0),
                Child = cell
            });
        }

        return new Border
        {
            CornerRadius = new CornerRadius(9),
            Padding = new Thickness(0, 10, 0, 10),
            Background = new SolidColorBrush(System.Windows.Media.Color.FromArgb(205, 255, 255, 255)),
            BorderBrush = divider,
            BorderThickness = new Thickness(1),
            Child = grid
        };
    }

    // ---- Quality tuning bar -----------------------------------------------------

    private void AppendDiagTuningBar(EvaluatedLinkDiagnosis evaluated)
    {
        var card = CreateDiagCard(null, 12);

        var labelCol = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        var labelRow = new StackPanel { Orientation = System.Windows.Controls.Orientation.Horizontal };
        labelRow.Children.Add(new TextBlock
        {
            Text = "\uE90F",
            FontFamily = DiagIconFont,
            FontSize = 12.5,
            Foreground = DiagBrush("AccentBrush"),
            Margin = new Thickness(0, 1, 7, 0),
            VerticalAlignment = VerticalAlignment.Center
        });
        labelRow.Children.Add(new TextBlock
        {
            Text = L10n.T("diag.tune_title"),
            FontSize = 12.5,
            FontWeight = FontWeights.SemiBold,
            Foreground = DiagBrush("TextPrimary"),
            VerticalAlignment = VerticalAlignment.Center
        });
        labelCol.Children.Add(labelRow);
        if (!string.IsNullOrEmpty(_state.DiagOptimizationFeedback))
        {
            labelCol.Children.Add(new TextBlock
            {
                Text = _state.DiagOptimizationFeedback,
                FontSize = 11,
                FontWeight = FontWeights.Medium,
                Foreground = DiagBrush("OnlineGreen"),
                TextWrapping = TextWrapping.Wrap,
                Margin = new Thickness(0, 3, 0, 0)
            });
        }

        // Evenly spaced presets: equal-width cells regardless of label length.
        var presets = new System.Windows.Controls.Primitives.UniformGrid { Rows = 1, Columns = 3, Margin = new Thickness(-4, 0, -4, 0) };
        presets.Children.Add(CreateDiagPresetButton("\uE7F4", L10n.T("diag.btn_lock_high"), evaluated.RecommendHighClarityPreset, StreamQualityModes.Locked));
        presets.Children.Add(CreateDiagPresetButton("\uE945", L10n.T("diag.btn_smooth_anti_lag"), evaluated.RecommendSmoothPreset, 3));
        presets.Children.Add(CreateDiagPresetButton("\uE713", L10n.T("diag.btn_auto_balanced"), false, 0));

        if (_diagWideLayout)
        {
            var g = new Grid();
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            Grid.SetColumn(labelCol, 0);
            g.Children.Add(labelCol);
            presets.MinWidth = 390;
            presets.Margin = new Thickness(12, 0, -4, 0);
            presets.VerticalAlignment = VerticalAlignment.Center;
            Grid.SetColumn(presets, 1);
            g.Children.Add(presets);
            card.Child = g;
        }
        else
        {
            var sp = new StackPanel();
            sp.Children.Add(labelCol);
            presets.Margin = new Thickness(-4, 10, -4, 0);
            sp.Children.Add(presets);
            card.Child = sp;
        }
        DiagResultStackPanel.Children.Add(card);
    }

    private System.Windows.Controls.Button CreateDiagPresetButton(string glyph, string text, bool recommended, uint mode)
    {
        var btn = new System.Windows.Controls.Button
        {
            Style = (Style)FindResource(recommended ? "PrimaryButtonStyle" : "SecondaryButtonStyle"),
            Content = CreateDiagButtonContent(glyph, text),
            FontSize = 12,
            Margin = new Thickness(4, 0, 4, 0),
            HorizontalAlignment = System.Windows.HorizontalAlignment.Stretch,
            HorizontalContentAlignment = System.Windows.HorizontalAlignment.Center
        };
        btn.Padding = recommended ? new Thickness(10, 7, 10, 7) : new Thickness(9, 6, 9, 6);
        btn.Click += (_, _) => _state.ApplyDiagQualityOptimization(mode, preferHevc: true);
        return btn;
    }

    // ---- 2×2 diagnostic dimension grid ----------------------------------------------

    private void AppendDiagDimensionGrid(IReadOnlyList<DiagCheckItem> items)
    {
        var grid = new Grid { Margin = new Thickness(0, 0, 0, 14) };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(12) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

        int rowCount = (items.Count + 1) / 2;
        for (int r = 0; r < rowCount; r++)
        {
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            if (r < rowCount - 1)
                grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(12) });
        }

        for (int i = 0; i < items.Count; i++)
        {
            // Cards stretch to the tallest card of their row, so each pair lines up symmetrically.
            var card = BuildDiagDimensionCard(items[i]);
            card.VerticalAlignment = VerticalAlignment.Stretch;
            Grid.SetRow(card, (i / 2) * 2);
            Grid.SetColumn(card, (i % 2) * 2);
            grid.Children.Add(card);
        }
        DiagResultStackPanel.Children.Add(grid);
    }

    private Border BuildDiagDimensionCard(DiagCheckItem item)
    {
        var (_, _, accent) = GetLevelColors(item.Level);
        var card = CreateDiagCard(item.Level == DiagHealthLevel.Good ? null : accent, 14);
        card.Margin = new Thickness(0);

        var col = new StackPanel();
        var head = new Grid();
        head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

        string glyph = item.Id switch
        {
            "path" => "\uE71B",
            "latency" => "\uE916",
            "clarity" => "\uE7F4",
            "device" => "\uE977",
            _ => "\uE9D9"
        };
        var tile = CreateDiagIconTile(glyph, accent, 28, 13, 8);
        tile.VerticalAlignment = VerticalAlignment.Center;
        Grid.SetColumn(tile, 0);
        head.Children.Add(tile);

        var catPill = new Border
        {
            CornerRadius = new CornerRadius(9),
            Padding = new Thickness(7, 1.5, 7, 2),
            Margin = new Thickness(8, 0, 6, 0),
            Background = DiagBrush("SubtleSurfaceBg"),
            HorizontalAlignment = System.Windows.HorizontalAlignment.Left,
            VerticalAlignment = VerticalAlignment.Center,
            Child = new TextBlock
            {
                Text = item.CategoryTitle,
                FontSize = 10.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = DiagBrush("TextSecondary"),
                TextTrimming = TextTrimming.CharacterEllipsis
            }
        };
        Grid.SetColumn(catPill, 1);
        head.Children.Add(catPill);

        var status = new StackPanel { Orientation = System.Windows.Controls.Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        status.Children.Add(new System.Windows.Shapes.Ellipse
        {
            Width = 6,
            Height = 6,
            Fill = accent,
            Margin = new Thickness(0, 0, 4, 0),
            VerticalAlignment = VerticalAlignment.Center
        });
        status.Children.Add(new TextBlock
        {
            Text = LinkDiagnosisEvaluator.GetBadgeText(item.Level),
            FontSize = 10.5,
            FontWeight = FontWeights.SemiBold,
            Foreground = accent,
            VerticalAlignment = VerticalAlignment.Center
        });
        Grid.SetColumn(status, 2);
        head.Children.Add(status);
        col.Children.Add(head);

        col.Children.Add(new TextBlock
        {
            Text = item.Headline,
            FontSize = 13,
            FontWeight = FontWeights.Bold,
            Foreground = DiagBrush("TextPrimary"),
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(0, 10, 0, 0)
        });
        col.Children.Add(new TextBlock
        {
            Text = item.PlainExplanation,
            FontSize = 11.5,
            Foreground = DiagBrush("TextSecondary"),
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(0, 4, 0, 0)
        });

        card.Child = col;
        return card;
    }

    // ---- Router P2P guide & proxy direct-routing ------------------------------------

    private void AppendDiagOptimizationGuides(LinkDiagReportModel report, EvaluatedLinkDiagnosis evaluated)
    {
        var guidesStack = new StackPanel();
        guidesStack.Children.Add(BuildRouterDirectGuideCard(report, evaluated));
        guidesStack.Children.Add(BuildProxyDirectGuideCard(report, evaluated));

        if (evaluated.ShowGuidesExpandedByDefault)
        {
            var header = new StackPanel { Orientation = System.Windows.Controls.Orientation.Horizontal, Margin = new Thickness(0, 4, 0, 10) };
            header.Children.Add(new TextBlock
            {
                Text = "\uE83D",
                FontFamily = DiagIconFont,
                FontSize = 13.5,
                Foreground = DiagBrush("AccentBrush"),
                Margin = new Thickness(0, 1, 8, 0),
                VerticalAlignment = VerticalAlignment.Center
            });
            header.Children.Add(new TextBlock
            {
                Text = L10n.T("diag.guide_section_title"),
                FontSize = 13.5,
                FontWeight = FontWeights.Bold,
                Foreground = DiagBrush("TextPrimary"),
                VerticalAlignment = VerticalAlignment.Center
            });
            DiagResultStackPanel.Children.Add(header);
            DiagResultStackPanel.Children.Add(guidesStack);
        }
        else
        {
            var guideExpander = new Expander
            {
                Header = L10n.T("diag.guide_toggle_hint"),
                IsExpanded = _diagGuidesExpanded,
                FontSize = 12,
                Foreground = DiagBrush("TextSecondary")
            };
            guideExpander.Expanded += (_, _) => _diagGuidesExpanded = true;
            guideExpander.Collapsed += (_, _) => _diagGuidesExpanded = false;
            guidesStack.Margin = new Thickness(0, 10, 0, 0);
            guideExpander.Content = guidesStack;
            DiagResultStackPanel.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(12),
                Padding = new Thickness(12, 10, 12, 10),
                Margin = new Thickness(0, 0, 0, 14),
                Background = DiagBrush("SubtleSurfaceBg"),
                Child = guideExpander
            });
        }
    }

    private Border BuildRouterDirectGuideCard(LinkDiagReportModel report, EvaluatedLinkDiagnosis evaluated)
    {
        var accent = DiagBrush("AccentBrush");
        var card = CreateDiagCard(accent, 16);
        card.BorderBrush = DiagAlpha(60, accent.Color);
        card.Margin = new Thickness(0, 0, 0, 10);
        var col = new StackPanel();

        var copyRouterAiBtn = CreateDiagGuideButton(
            _diagCopiedKey == DiagCopyRouterAi ? "\uE73E" : "\uE8C8",
            _diagCopiedKey == DiagCopyRouterAi ? L10n.T("diag.copied_btn") : L10n.T("diag.btn_copy_router_ai"),
            primary: true);
        copyRouterAiBtn.Click += (_, _) =>
            CopyDiagText(LinkDiagnosisEvaluator.BuildRouterAiPrompt(report, evaluated), DiagCopyRouterAi);
        col.Children.Add(BuildDiagGuideHeader("\uE701", accent, L10n.T("diag.router_card_title"), copyRouterAiBtn));

        var badgesWrap = new WrapPanel { Margin = new Thickness(0, 12, 0, 0) };
        badgesWrap.Children.Add(CreateDiagEnvTag(evaluated.LocalEnvBadge, !report.LocalHasIpv6 || report.LocalNatType == "symmetric"));
        badgesWrap.Children.Add(CreateDiagEnvTag(evaluated.RemoteEnvBadge, !report.RemoteHasIpv6 || report.RemoteNatType == "symmetric"));
        col.Children.Add(badgesWrap);

        col.Children.Add(new TextBlock
        {
            Text = L10n.T("diag.router_card_sub"),
            FontSize = 12,
            Foreground = DiagBrush("TextSecondary"),
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(0, 8, 0, 10)
        });

        foreach (var tipKey in new[] { "diag.router_tip_1", "diag.router_tip_2", "diag.router_tip_3", "diag.router_tip_4" })
            col.Children.Add(BuildDiagNumberedTip(L10n.T(tipKey), accent));

        col.Children.Add(BuildDiagGuideFooter(L10n.T("diag.router_ai_hint"), accent));
        card.Child = col;
        return card;
    }

    private Border BuildProxyDirectGuideCard(LinkDiagReportModel report, EvaluatedLinkDiagnosis evaluated)
    {
        bool proxyActive = !string.IsNullOrEmpty(evaluated.ActiveProxyBadge);
        var tint = proxyActive ? DiagBrush("WarnAmber") : DiagBrush("AccentBrush");
        string rulesSnippet = LinkDiagnosisEvaluator.BuildProxyDirectRulesSnippet(
            _state.WanCoordUrl,
            _state.WanRelayUrl
        );

        var card = CreateDiagCard(proxyActive ? tint : null, 16);
        card.Margin = new Thickness(0, 0, 0, 14);
        var col = new StackPanel();

        var copyRulesBtn = CreateDiagGuideButton(
            _diagCopiedKey == DiagCopyProxyRules ? "\uE73E" : "\uE8C8",
            _diagCopiedKey == DiagCopyProxyRules ? L10n.T("diag.copied_btn") : L10n.T("diag.btn_copy_proxy_rules"),
            primary: false);
        copyRulesBtn.Click += (_, _) => CopyDiagText(rulesSnippet, DiagCopyProxyRules);

        var copyProxyAiBtn = CreateDiagGuideButton(
            _diagCopiedKey == DiagCopyProxyAi ? "\uE73E" : "\uE8C8",
            _diagCopiedKey == DiagCopyProxyAi ? L10n.T("diag.copied_btn") : L10n.T("diag.btn_copy_proxy_ai"),
            primary: true);
        copyProxyAiBtn.Click += (_, _) =>
        {
            string prompt = LinkDiagnosisEvaluator.BuildProxyAiPrompt(
                report,
                evaluated,
                _state.WanCoordUrl,
                _state.WanRelayUrl
            );
            CopyDiagText(prompt, DiagCopyProxyAi);
        };
        col.Children.Add(BuildDiagGuideHeader("\uE8AB", tint, L10n.T("diag.proxy_card_title"), copyRulesBtn, copyProxyAiBtn));

        if (proxyActive)
        {
            var badgeRow = new WrapPanel { Margin = new Thickness(0, 12, 0, 0) };
            badgeRow.Children.Add(CreateDiagEnvTag(L10n.F("diag.proxy_detected_badge", evaluated.ActiveProxyBadge), true));
            col.Children.Add(badgeRow);
        }

        if (!report.IsTailscale && report.LocalTunDetected && (!report.Ok || report.LinkMode == "wan_relay") && !_state.WanAllowDirectInterface)
        {
            var settings = CreateDiagGuideButton("\uE713", L10n.T("diag.open_direct_interface"), primary: true);
            settings.HorizontalAlignment = System.Windows.HorizontalAlignment.Left;
            settings.Margin = new Thickness(0, 10, 0, 0);
            settings.Click += (_, _) =>
            {
                _state.SelectedTab = SidebarTab.NetworkLogs;
                Dispatcher.BeginInvoke(() => WanDirectInterfaceCheck.Focus());
            };
            col.Children.Add(settings);
        }

        col.Children.Add(new TextBlock
        {
            Text = L10n.T("diag.proxy_card_desc"),
            FontSize = 12,
            Foreground = DiagBrush("TextSecondary"),
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(0, proxyActive ? 8 : 12, 0, 10)
        });

        col.Children.Add(new System.Windows.Controls.TextBox
        {
            Text = rulesSnippet,
            IsReadOnly = true,
            FontFamily = DiagMonoFont,
            FontSize = 11,
            Padding = new Thickness(10),
            Background = DiagRgb(248, 250, 252),
            BorderBrush = DiagBrush("CardBorder"),
            BorderThickness = new Thickness(1),
            TextWrapping = TextWrapping.Wrap
        });

        col.Children.Add(BuildDiagGuideFooter(L10n.T("diag.proxy_ai_hint"), tint));
        card.Child = col;
        return card;
    }

    private FrameworkElement BuildDiagGuideHeader(string glyph, SolidColorBrush tint, string title, params System.Windows.Controls.Button[] actions)
    {
        var titleRow = new Grid();
        titleRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        titleRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        var tile = CreateDiagIconTile(glyph, tint, 28, 13, 8);
        tile.VerticalAlignment = VerticalAlignment.Center;
        Grid.SetColumn(tile, 0);
        titleRow.Children.Add(tile);
        var titleTxt = new TextBlock
        {
            Text = title,
            FontSize = 13.5,
            FontWeight = FontWeights.Bold,
            Foreground = DiagBrush("TextPrimary"),
            TextWrapping = TextWrapping.Wrap,
            VerticalAlignment = VerticalAlignment.Center,
            Margin = new Thickness(10, 0, 0, 0)
        };
        Grid.SetColumn(titleTxt, 1);
        titleRow.Children.Add(titleTxt);

        var actRow = new StackPanel { Orientation = System.Windows.Controls.Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        for (int i = 0; i < actions.Length; i++)
        {
            actions[i].Margin = new Thickness(i == 0 ? 0 : 8, 0, 0, 0);
            actRow.Children.Add(actions[i]);
        }

        if (_diagWideLayout)
        {
            var g = new Grid();
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            Grid.SetColumn(titleRow, 0);
            g.Children.Add(titleRow);
            actRow.Margin = new Thickness(12, 0, 0, 0);
            Grid.SetColumn(actRow, 1);
            g.Children.Add(actRow);
            return g;
        }

        var sp = new StackPanel();
        sp.Children.Add(titleRow);
        actRow.Margin = new Thickness(38, 10, 0, 0);
        actRow.HorizontalAlignment = System.Windows.HorizontalAlignment.Left;
        sp.Children.Add(actRow);
        return sp;
    }

    private System.Windows.Controls.Button CreateDiagGuideButton(string glyph, string text, bool primary)
    {
        var btn = new System.Windows.Controls.Button
        {
            Style = (Style)FindResource(primary ? "PrimaryButtonStyle" : "SecondaryButtonStyle"),
            Content = CreateDiagButtonContent(glyph, text),
            FontSize = 11.5
        };
        btn.Padding = primary ? new Thickness(11, 6, 11, 6) : new Thickness(10, 5, 10, 5);
        return btn;
    }

    private FrameworkElement BuildDiagNumberedTip(string text, SolidColorBrush accent)
    {
        var (number, body) = SplitDiagNumberPrefix(text);
        var g = new Grid { Margin = new Thickness(0, 0, 0, 8) };
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(18) });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(9) });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

        var badge = new Border
        {
            Width = 18,
            Height = 18,
            CornerRadius = new CornerRadius(9),
            Background = DiagAlpha(34, accent.Color),
            VerticalAlignment = VerticalAlignment.Top,
            Child = new TextBlock
            {
                Text = number ?? "•",
                FontSize = 10,
                FontWeight = FontWeights.Bold,
                Foreground = accent,
                HorizontalAlignment = System.Windows.HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            }
        };
        Grid.SetColumn(badge, 0);
        g.Children.Add(badge);

        var bodyTxt = new TextBlock
        {
            Text = body,
            FontSize = 12,
            Foreground = DiagRgb(30, 41, 59),
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(0, 1, 0, 0)
        };
        Grid.SetColumn(bodyTxt, 2);
        g.Children.Add(bodyTxt);
        return g;
    }

    /// Splits a localized "1. ..." tip into its number and body so wrapped lines get a clean hanging indent.
    private static (string? Number, string Body) SplitDiagNumberPrefix(string text)
    {
        string t = text.TrimStart();
        int i = 0;
        while (i < t.Length && t[i] >= '0' && t[i] <= '9')
            i++;
        if (i == 0 || i >= t.Length || ".、)．".IndexOf(t[i]) < 0)
            return (null, text);
        return (t[..i], t[(i + 1)..].TrimStart());
    }

    private FrameworkElement BuildDiagGuideFooter(string text, SolidColorBrush tint)
    {
        var sp = new StackPanel { Margin = new Thickness(0, 6, 0, 0) };
        sp.Children.Add(new Border { Height = 1, Background = DiagBrush("DividerBrush"), Margin = new Thickness(0, 0, 0, 9) });
        var g = new Grid();
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        var icon = new TextBlock
        {
            Text = "\uEA80",
            FontFamily = DiagIconFont,
            FontSize = 11,
            Foreground = tint,
            Margin = new Thickness(0, 2, 7, 0),
            VerticalAlignment = VerticalAlignment.Top
        };
        Grid.SetColumn(icon, 0);
        g.Children.Add(icon);
        var txt = new TextBlock
        {
            Text = text,
            FontSize = 11.5,
            Foreground = DiagBrush("TextSecondary"),
            TextWrapping = TextWrapping.Wrap
        };
        Grid.SetColumn(txt, 1);
        g.Children.Add(txt);
        sp.Children.Add(g);
        return sp;
    }

    // ---- Collapsible technical metrics ---------------------------------------------------

    private void AppendDiagTechnicalMetrics(LinkDiagReportModel report, VideoStreamTelemetry? liveSnap)
    {
        var rows = new List<(string Key, string Value)>
        {
            (L10n.T("diag.tech_protocol"), $"{report.TransportProtocol} ({report.RemoteAddr})"),
            (L10n.T("diag.tech_rtt_detail"), $"min {report.RttMinMs} ms / avg {report.RttAvgMs} ms / max {report.RttMaxMs} ms (jitter {report.JitterMs} ms)"),
            (L10n.T("diag.tech_bw_loss"), $"{report.DownlinkMbps:F1} Mbps · Loss {report.LossPercent:F1}%"),
            (L10n.T("diag.tech_local_env"),
                $"IPv6: {(report.LocalHasIpv6 ? "Yes" : "No")} · NAT: {report.LocalNatType} · Remote IPv6: {(report.RemoteHasIpv6 ? "Yes" : "No")} ({report.RemoteNatType}) · TUN: {(report.LocalTunDetected ? report.LocalTunInterface : "None")} · Proxy: {(report.LocalProxyDetected ? report.LocalProxyDetail : "None")}")
        };
        if (liveSnap != null)
        {
            rows.Add((L10n.T("diag.tech_live_video"),
                $"{liveSnap.CodecName} {liveSnap.EncodedWidth}x{liveSnap.EncodedHeight} ({liveSnap.ScaleRatio:F2}x) · {liveSnap.Fps} FPS · {liveSnap.BitrateMbps:F2} Mbps · Decode {liveSnap.AvgDecodeMs:F2} ms · MaxGap {liveSnap.MaxGapMs} ms"));
        }

        var table = new StackPanel { Margin = new Thickness(0, 10, 0, 0) };
        for (int i = 0; i < rows.Count; i++)
            table.Children.Add(CreateDiagTechRow(rows[i].Key, rows[i].Value, i % 2 == 0));

        var expander = new Expander
        {
            Header = L10n.T("diag.tech_toggle"),
            IsExpanded = _diagTechExpanded,
            FontSize = 12,
            Foreground = DiagBrush("TextSecondary"),
            Content = table
        };
        expander.Expanded += (_, _) => _diagTechExpanded = true;
        expander.Collapsed += (_, _) => _diagTechExpanded = false;

        var card = CreateDiagCard(null, 12);
        card.Margin = new Thickness(0, 0, 0, 4);
        card.Child = expander;
        DiagResultStackPanel.Children.Add(card);
    }

    private Border CreateDiagTechRow(string key, string val, bool shaded)
    {
        var g = new Grid();
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(132) });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(12) });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        var kTxt = new TextBlock
        {
            Text = key,
            FontSize = 11.5,
            Foreground = DiagBrush("TextSecondary"),
            TextWrapping = TextWrapping.Wrap
        };
        var vTxt = new TextBlock
        {
            Text = val,
            FontSize = 11,
            FontFamily = DiagMonoFont,
            Foreground = DiagBrush("TextPrimary"),
            TextWrapping = TextWrapping.Wrap
        };
        Grid.SetColumn(kTxt, 0);
        Grid.SetColumn(vTxt, 2);
        g.Children.Add(kTxt);
        g.Children.Add(vTxt);
        return new Border
        {
            CornerRadius = new CornerRadius(6),
            Padding = new Thickness(10, 7, 10, 7),
            Background = shaded ? DiagRgb(248, 250, 252) : System.Windows.Media.Brushes.Transparent,
            Child = g
        };
    }

    // ---- Shared building blocks -------------------------------------------------------------

    private SolidColorBrush DiagBrush(string resourceKey) => (SolidColorBrush)FindResource(resourceKey);

    private static SolidColorBrush DiagRgb(byte r, byte g, byte b) =>
        new(System.Windows.Media.Color.FromRgb(r, g, b));

    private static SolidColorBrush DiagAlpha(byte alpha, System.Windows.Media.Color c) =>
        new(System.Windows.Media.Color.FromArgb(alpha, c.R, c.G, c.B));

    /// Blends a level/accent color into white for a subtle tinted card surface.
    private static SolidColorBrush DiagTintedSurface(System.Windows.Media.Color c, double amount = 0.055)
    {
        static byte Mix(byte channel, double amt) => (byte)Math.Round(255 + (channel - 255) * amt);
        return new SolidColorBrush(System.Windows.Media.Color.FromRgb(Mix(c.R, amount), Mix(c.G, amount), Mix(c.B, amount)));
    }

    private Border CreateDiagCard(SolidColorBrush? tint, double padding)
    {
        return new Border
        {
            CornerRadius = new CornerRadius(12),
            Padding = new Thickness(padding),
            Margin = new Thickness(0, 0, 0, 14),
            Background = tint == null ? DiagBrush("CardBg") : DiagTintedSurface(tint.Color),
            BorderBrush = tint == null ? DiagBrush("CardBorder") : DiagAlpha(95, tint.Color),
            BorderThickness = new Thickness(1)
        };
    }

    private static Border CreateDiagIconTile(string glyph, SolidColorBrush accent, double size, double glyphSize, double radius)
    {
        return new Border
        {
            Width = size,
            Height = size,
            CornerRadius = new CornerRadius(radius),
            Background = DiagAlpha(34, accent.Color),
            VerticalAlignment = VerticalAlignment.Top,
            Child = new TextBlock
            {
                Text = glyph,
                FontFamily = DiagIconFont,
                FontSize = glyphSize,
                Foreground = accent,
                HorizontalAlignment = System.Windows.HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            }
        };
    }

    private static StackPanel CreateDiagButtonContent(string glyph, string text)
    {
        var sp = new StackPanel { Orientation = System.Windows.Controls.Orientation.Horizontal };
        sp.Children.Add(new TextBlock
        {
            Text = glyph,
            FontFamily = DiagIconFont,
            FontSize = 11,
            Margin = new Thickness(0, 1, 6, 0),
            VerticalAlignment = VerticalAlignment.Center
        });
        sp.Children.Add(new TextBlock { Text = text, VerticalAlignment = VerticalAlignment.Center });
        return sp;
    }

    private static Border CreateDiagStatusPill(DiagHealthLevel level, SolidColorBrush accent)
    {
        return new Border
        {
            CornerRadius = new CornerRadius(10),
            Padding = new Thickness(8, 2, 8, 2.5),
            Background = DiagAlpha(38, accent.Color),
            Child = new TextBlock
            {
                Text = LinkDiagnosisEvaluator.GetBadgeText(level),
                FontSize = 10.5,
                FontWeight = FontWeights.Bold,
                Foreground = accent
            }
        };
    }

    private static string DiagLevelGlyph(DiagHealthLevel level) => level switch
    {
        DiagHealthLevel.Good => "\uE73E",
        DiagHealthLevel.Warning => "\uE7BA",
        _ => "\uE783"
    };

    private static Border CreateDiagEnvTag(string text, bool highlight)
    {
        var fg = highlight ? DiagRgb(180, 83, 9) : DiagRgb(21, 128, 61);
        var sp = new StackPanel { Orientation = System.Windows.Controls.Orientation.Horizontal };
        sp.Children.Add(new TextBlock
        {
            Text = highlight ? "\uE7BA" : "\uE73E",
            FontFamily = DiagIconFont,
            FontSize = 9.5,
            Foreground = fg,
            Margin = new Thickness(0, 1, 5, 0),
            VerticalAlignment = VerticalAlignment.Center
        });
        sp.Children.Add(new TextBlock
        {
            Text = text,
            FontSize = 11,
            FontWeight = FontWeights.SemiBold,
            Foreground = fg,
            VerticalAlignment = VerticalAlignment.Center
        });
        return new Border
        {
            CornerRadius = new CornerRadius(11),
            Padding = new Thickness(9, 3, 10, 3),
            Margin = new Thickness(0, 0, 8, 6),
            Background = highlight ? DiagRgb(255, 251, 235) : DiagRgb(240, 253, 244),
            BorderBrush = highlight ? DiagRgb(253, 230, 138) : DiagRgb(187, 247, 208),
            BorderThickness = new Thickness(1),
            Child = sp
        };
    }

    private static (SolidColorBrush Bg, SolidColorBrush Border, SolidColorBrush Accent) GetLevelColors(DiagHealthLevel level)
    {
        // Toned surfaces (Tailwind 50 / 200 / 600 steps): subtle tint + crisp border, never neon blocks.
        return level switch
        {
            DiagHealthLevel.Good => (DiagRgb(240, 253, 244), DiagRgb(187, 247, 208), DiagRgb(22, 163, 74)),
            DiagHealthLevel.Warning => (DiagRgb(255, 251, 235), DiagRgb(253, 230, 138), DiagRgb(217, 119, 6)),
            _ => (DiagRgb(254, 242, 242), DiagRgb(254, 202, 202), DiagRgb(220, 38, 38))
        };
    }
}
