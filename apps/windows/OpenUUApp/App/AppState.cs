using System.Collections.ObjectModel;
using System.Diagnostics;
using System.IO;
using System.Security.Principal;
using System.Text.Json;
using System.Windows.Threading;

namespace OpenUU.App;

using OpenUU.Client;
using OpenUU.Host;
using OpenUU.Service;
using OpenUU.Shared;

public sealed class UserPrefsModel
{
    public TailMode TailscaleMode { get; set; }
    public bool TailscaleOnly { get; set; }
    public Dictionary<string, string> TailscaleBindings { get; set; } = new();
    public string ManualHostIp { get; set; } = "";
    public string ManualHostPort { get; set; } = "39481";
    public string ClientPin { get; set; } = "";
    public string HostPin { get; set; } = "";
    public bool SilentClick { get; set; } = true;
    public bool HoverCursor { get; set; } = true;
    public bool PreventSleep { get; set; } = true;
    public bool ClipboardSync { get; set; } = true;
    public bool NotificationSync { get; set; } = true;
    public bool RemoteAudioSync { get; set; } = true;
    public bool MuteHostAudio { get; set; } = true;
    public bool DynamicRes { get; set; } = true;
    public int TargetFps { get; set; } = 45;
    public uint DefaultQualityMode { get; set; } = 0;
    public bool DebugHud { get; set; } = false;
    public bool MapCtrlToMacCommand { get; set; } = true;
    public string CaptureScheme { get; set; } = "main";
    public double DrawerHeight { get; set; } = 215.0;
    public bool SuppressAntiFraudWarning { get; set; } = false;
    public string UpdatePolicy { get; set; } = "launch_and_daily";
    public string UpdateChannel { get; set; } = "stable";
    public long LastUpdateCheckEpoch { get; set; } = 0;
    public string SkippedUpdateVersion { get; set; } = "";
    public string AppLanguage { get; set; } = "system";
    public bool? AutoStartHostOnLaunch { get; set; } = null;
    public List<string> ReadAnnouncementIds { get; set; } = new();
}

/// <summary>
/// Central state orchestrator for the Windows OpenUU application (1:1 counterpart to macOS <c>AppState</c>),
/// coordinating Host mode, LAN mDNS discovery, WAN Smart Connect, multi-host concurrent Client sessions,
/// bidirectional Clipboard &amp; File sync, notifications, and diagnostic logging.
/// </summary>
public sealed class AppState : ObservableBase, IDisposable
{
    public const string DefaultRelayToken = "openuu-public-relay-fair-use";

    public OpenUUBridge HostBridge { get; }
    public OpenUUBridge ProbeBridge { get; }
    public OpenUUBridge DiagBridge { get; }
    public AppUpdater Updater { get; } = new();
    public CommunityFeedManager CommunityFeed { get; } = new();
    public MultiWindowCaptureManager CaptureManager { get; } = new();
    public MobileViewportCoordinator MobileViewport { get; } = new();
    public InputInjector InputInjector { get; } = new();
    public SleepPreventer SleepPreventer { get; } = new();
    public ClipboardSyncManager ClipboardSync { get; } = new();
    public NotificationBadgeMonitor NotificationMonitor { get; } = new();
    public ClientNotificationManager ClientNotificationManager { get; } = new();
    public DeviceBookStore DeviceBook { get; }

    private readonly string? _customConfigDir;
    private readonly string _prefsPath;
    private UserPrefsModel _prefs = new();

    private readonly Dictionary<string, RemotePeerSession> _sessions = new();
    private readonly List<string> _activeSessionOrder = new();
    private int _nextSessionIndex;

    public ObservableCollection<RemotePeerSession> ConnectedSessions { get; } = new();
    public ObservableCollection<DiscoveredPeer> DiscoveredPeers { get; } = new();
    public ObservableCollection<TrustedPeerModel> TrustedPeers { get; } = new();
    public ObservableCollection<OpenUULogEntry> LogEntries { get; } = new();

    // Host incoming file-drop batching
    private readonly Dictionary<uint, List<string>> _pendingDroppedFiles = new();
    private readonly Dictionary<uint, CancellationTokenSource> _pendingDropCts = new();

    private SidebarTab _selectedTab = SidebarTab.RemoteHome;
    public SidebarTab SelectedTab
    {
        get => _selectedTab;
        set
        {
            if (SetField(ref _selectedTab, value))
            {
                OnPropertyChanged(nameof(HeaderTitle));
                OnPropertyChanged(nameof(HeaderSubtitle));
                OnPropertyChanged(nameof(ShowAddDeviceButton));
            }
        }
    }

    public string HeaderTitle => _selectedTab.GetTitle();
    public string HeaderSubtitle => _selectedTab.GetSubtitle();
    public bool ShowAddDeviceButton => _selectedTab is SidebarTab.RemoteHome or SidebarTab.DeviceList;

    private string _statusLog = L10n.T("status.ready");
    public string StatusLog
    {
        get => _statusLog;
        set
        {
            if (SetField(ref _statusLog, value))
                OpenUULogger.Shared.Debug("UI", value);
        }
    }

    private OpenUULogLevel _selectedLogLevel = OpenUULogLevel.Debug;
    public OpenUULogLevel SelectedLogLevel
    {
        get => _selectedLogLevel;
        set => SetField(ref _selectedLogLevel, value);
    }

    // Host State
    private bool _isHostRunning;
    public bool IsHostRunning
    {
        get => _isHostRunning;
        private set
        {
            if (SetField(ref _isHostRunning, value))
                OnPropertyChanged(nameof(IsAnyActive));
        }
    }

    private int _activeStreamCount;
    public int ActiveStreamCount
    {
        get => _activeStreamCount;
        private set
        {
            if (SetField(ref _activeStreamCount, value))
                SyncHostDiagState();
        }
    }

    private ushort _hostPort = 39481;
    public ushort HostPort
    {
        get => _hostPort;
        set => SetField(ref _hostPort, value);
    }

    private string _hostPin = "";
    public string HostPin
    {
        get => _hostPin;
        set
        {
            if (SetField(ref _hostPin, value))
            {
                _prefs.HostPin = value;
                SavePrefs();
                if (!_suppressServicePush)
                {
                    _lastLocalPinEditTickMs = Environment.TickCount64;
                    SchedulePinPushToService(value);
                }
            }
        }
    }

    private bool _isHostPasswordRevealed = false;
    public bool IsHostPasswordRevealed
    {
        get => _isHostPasswordRevealed;
        set
        {
            if (SetField(ref _isHostPasswordRevealed, value))
                OnPropertyChanged(nameof(MaskedHostPin));
        }
    }

    private bool _isQuickPasswordRevealed = false;
    public bool IsQuickPasswordRevealed
    {
        get => _isQuickPasswordRevealed;
        set => SetField(ref _isQuickPasswordRevealed, value);
    }

    public string MaskedHostPin => new('•', Math.Max(6, _hostPin.Length));

    // Quality & Security Toggles
    private int _targetFps = 45;
    public int TargetFps
    {
        get => _targetFps;
        set
        {
            if (SetField(ref _targetFps, value))
            {
                CaptureManager.TargetFps = value;
                _prefs.TargetFps = value;
                SavePrefs();
                SyncHostDiagState();
                PushServicePatchIfActive(new ServiceHostConfigPatch { TargetFps = value });
            }
        }
    }

    private uint _defaultQualityMode = 0;
    public uint DefaultQualityMode
    {
        get => _defaultQualityMode;
        set
        {
            uint clamped = StreamQualityModes.Normalize(value);
            if (SetField(ref _defaultQualityMode, clamped))
            {
                _prefs.DefaultQualityMode = clamped;
                SavePrefs();
                foreach (var sess in _sessions.Values)
                    sess.ApplyStreamQuality(clamped);
            }
        }
    }

    private string _captureScheme = "main";
    public string CaptureScheme
    {
        get => _captureScheme;
        set
        {
            if (SetField(ref _captureScheme, value))
            {
                _prefs.CaptureScheme = value;
                SavePrefs();
            }
        }
    }

    private bool _dynamicResolutionBoost = true;
    public bool DynamicResolutionBoost
    {
        get => _dynamicResolutionBoost;
        set
        {
            if (SetField(ref _dynamicResolutionBoost, value))
            {
                CaptureManager.DynamicResolutionEnabled = value;
                _prefs.DynamicRes = value;
                SavePrefs();
                SyncHostDiagState();
                PushServicePatchIfActive(new ServiceHostConfigPatch { DynamicResolutionBoost = value });
            }
        }
    }

    private bool _showDebugHud;
    public bool ShowDebugHud
    {
        get => _showDebugHud;
        set
        {
            if (SetField(ref _showDebugHud, value))
            {
                foreach (var s in _sessions.Values)
                    s.ShowDebugHud = value;
                _prefs.DebugHud = value;
                SavePrefs();
            }
        }
    }

    private bool _clipboardSyncEnabled = true;
    public bool ClipboardSyncEnabled
    {
        get => _clipboardSyncEnabled;
        set
        {
            if (SetField(ref _clipboardSyncEnabled, value))
            {
                ClipboardSync.IsEnabled = value;
                _prefs.ClipboardSync = value;
                SavePrefs();
                PushServicePatchIfActive(new ServiceHostConfigPatch { ClipboardSyncEnabled = value });
            }
        }
    }

    private bool _notificationSyncEnabled = true;
    public bool NotificationSyncEnabled
    {
        get => _notificationSyncEnabled;
        set
        {
            if (SetField(ref _notificationSyncEnabled, value))
            {
                NotificationMonitor.SetEnabled(value);
                ClientNotificationManager.IsEnabled = value;
                _prefs.NotificationSync = value;
                SavePrefs();
                PushServicePatchIfActive(new ServiceHostConfigPatch { NotificationSyncEnabled = value });
            }
        }
    }

    private bool _remoteAudioEnabled = true;
    public bool RemoteAudioEnabled
    {
        get => _remoteAudioEnabled;
        set
        {
            if (SetField(ref _remoteAudioEnabled, value))
            {
                _prefs.RemoteAudioSync = value;
                SavePrefs();
                SyncHostAudioPreferences();
                PushServicePatchIfActive(new ServiceHostConfigPatch { RemoteAudioEnabled = value });
            }
        }
    }

    private bool _muteHostAudioDuringRemote = true;
    public bool MuteHostAudioDuringRemote
    {
        get => _muteHostAudioDuringRemote;
        set
        {
            if (SetField(ref _muteHostAudioDuringRemote, value))
            {
                _prefs.MuteHostAudio = value;
                SavePrefs();
                _clientRequestedMuteHost = null;
                SyncHostAudioPreferences();
                PushServicePatchIfActive(new ServiceHostConfigPatch { MuteHostAudioDuringRemote = value });
            }
        }
    }

    private bool _clientRequestedAudioEnabled = true;
    private bool? _clientRequestedMuteHost;

    private bool _silentClickMode = true;
    public bool SilentClickMode
    {
        get => _silentClickMode;
        set
        {
            if (SetField(ref _silentClickMode, value))
            {
                InputInjector.SilentMode = value;
                _prefs.SilentClick = value;
                SavePrefs();
                PushServicePatchIfActive(new ServiceHostConfigPatch { SilentClickMode = value });
            }
        }
    }

    private bool _hoverCursorSync = true;
    public bool HoverCursorSync
    {
        get => _hoverCursorSync;
        set
        {
            if (SetField(ref _hoverCursorSync, value))
            {
                InputInjector.HoverCursorSync = value;
                _prefs.HoverCursor = value;
                SavePrefs();
                PushServicePatchIfActive(new ServiceHostConfigPatch { HoverCursorSync = value });
            }
        }
    }

    private bool _preventDisplaySleep = true;
    public bool PreventDisplaySleep
    {
        get => _preventDisplaySleep;
        set
        {
            if (SetField(ref _preventDisplaySleep, value))
            {
                if (IsHostRunning && !IsServiceModeActive)
                    SleepPreventer.SetEnabled(value);
                _prefs.PreventSleep = value;
                SavePrefs();
                PushServicePatchIfActive(new ServiceHostConfigPatch { PreventDisplaySleep = value });
            }
        }
    }

    private bool _mapCtrlToMacCommand = true;
    public bool MapCtrlToMacCommand
    {
        get => _mapCtrlToMacCommand;
        set
        {
            if (SetField(ref _mapCtrlToMacCommand, value))
            {
                foreach (var s in _sessions.Values)
                    s.MapCtrlToMacCommandPref = value;
                _prefs.MapCtrlToMacCommand = value;
                SavePrefs();
            }
        }
    }

    public double DrawerHeight
    {
        get => _prefs.DrawerHeight;
        set
        {
            _prefs.DrawerHeight = value;
            SavePrefs();
        }
    }

    private bool _suppressAntiFraudWarning;
    public bool SuppressAntiFraudWarning
    {
        get => _suppressAntiFraudWarning;
        set
        {
            if (SetField(ref _suppressAntiFraudWarning, value))
            {
                _prefs.SuppressAntiFraudWarning = value;
                SavePrefs();
            }
        }
    }

    public bool IsRunningAsAdministrator { get; } = CheckIsAdmin();

    // Windows Background Service Mode (NT AUTHORITY\SYSTEM for Lock Screen / UAC / Auto-Start)
    private bool _isServiceInstalled;
    public bool IsServiceInstalled
    {
        get => _isServiceInstalled;
        private set => SetField(ref _isServiceInstalled, value);
    }

    private bool _isServiceRunning;
    public bool IsServiceRunning
    {
        get => _isServiceRunning;
        private set => SetField(ref _isServiceRunning, value);
    }

    private bool _isServiceModeActive;
    public bool IsServiceModeActive
    {
        get => _isServiceModeActive;
        private set => SetField(ref _isServiceModeActive, value);
    }

    private bool _isServiceBusy;
    public bool IsServiceBusy
    {
        get => _isServiceBusy;
        private set => SetField(ref _isServiceBusy, value);
    }

    private bool _launchAtStartup;
    public bool LaunchAtStartup
    {
        get => _launchAtStartup;
        private set => SetField(ref _launchAtStartup, value);
    }

    private bool _autoStartHostOnLaunch;
    public bool AutoStartHostOnLaunch
    {
        get => _autoStartHostOnLaunch;
        set
        {
            if (SetField(ref _autoStartHostOnLaunch, value))
            {
                if (!_suppressServicePush)
                {
                    _prefs.AutoStartHostOnLaunch = value;
                    SavePrefs();
                    PushServicePatchIfActive(new ServiceHostConfigPatch { AutoStartHost = value });
                }
            }
        }
    }

    private bool _suppressServicePush;
    private bool _servicePollInFlight;
    private bool _serviceInitialSyncDone;
    private bool _userStartupChecked;
    private bool _cachedUserStartupEnabled;
    private ulong _lastServiceLogId;
    private long _lastLocalPinEditTickMs;
    private CancellationTokenSource? _pinSyncDebounceCts;

    // Quick Connect Fields
    private string _quickConnectTarget = "";
    public string QuickConnectTarget
    {
        get => _quickConnectTarget;
        set
        {
            if (SetField(ref _quickConnectTarget, value))
            {
                _prefs.ManualHostIp = DeviceCodeFormatter.SanitizeForUse(value);
                SavePrefs();

                if (string.IsNullOrWhiteSpace(_quickConnectPassword))
                {
                    var matched = DeviceBook.FindMatchingDevice(value);
                    if (matched != null && !string.IsNullOrEmpty(matched.SavedPassword))
                        QuickConnectPassword = matched.SavedPassword;
                }
            }
        }
    }

    private string _quickConnectPort = "39481";
    public string QuickConnectPort
    {
        get => _quickConnectPort;
        set
        {
            if (SetField(ref _quickConnectPort, value))
            {
                _prefs.ManualHostPort = value;
                SavePrefs();
            }
        }
    }

    private string _quickConnectPassword = "";
    public string QuickConnectPassword
    {
        get => _quickConnectPassword;
        set
        {
            if (SetField(ref _quickConnectPassword, value))
            {
                _prefs.ClientPin = value;
                SavePrefs();
            }
        }
    }

    // Identity & WAN Config State
    private string _myFormattedDeviceCode = "--- --- ---";
    public string MyFormattedDeviceCode
    {
        get => _myFormattedDeviceCode;
        private set => SetField(ref _myFormattedDeviceCode, value);
    }

    private string _myRawDeviceCode = "";
    public string MyRawDeviceCode
    {
        get => _myRawDeviceCode;
        private set => SetField(ref _myRawDeviceCode, value);
    }

    private string _myHostTicket = "";
    public string MyHostTicket
    {
        get => _myHostTicket;
        private set => SetField(ref _myHostTicket, value);
    }

    private string _coordStatusText = L10n.T("host.coord_off");
    private string _rawCoordStatus = "";
    public string CoordStatusText
    {
        get => _coordStatusText;
        private set => SetField(ref _coordStatusText, value);
    }

    private string _hostLinkBadge = "";
    public string HostLinkBadge
    {
        get => _hostLinkBadge;
        private set => SetField(ref _hostLinkBadge, value);
    }

    private string _wanCoordUrl = "https://openuu.1kb.ren";
    public string WanCoordUrl
    {
        get => _wanCoordUrl;
        set => SetField(ref _wanCoordUrl, value);
    }

    private string _wanRelayUrl = "https://openuu-relay.1kb.ren";
    public string WanRelayUrl
    {
        get => _wanRelayUrl;
        set => SetField(ref _wanRelayUrl, value);
    }

    private string _wanRelayAuthToken = DefaultRelayToken;
    public string WanRelayAuthToken
    {
        get => _wanRelayAuthToken;
        set => SetField(ref _wanRelayAuthToken, value);
    }

    private bool _wanAllowInsecureTls;
    public bool WanAllowInsecureTls
    {
        get => _wanAllowInsecureTls;
        set => SetField(ref _wanAllowInsecureTls, value);
    }

    private bool _wanAllowDirectInterface;
    public bool WanAllowDirectInterface
    {
        get => _wanAllowDirectInterface;
        private set => SetField(ref _wanAllowDirectInterface, value);
    }

    private string? _selectedSessionId;
    public string? SelectedSessionId
    {
        get => _selectedSessionId;
        set
        {
            if (SetField(ref _selectedSessionId, value))
                OnSessionStatsChanged();
        }
    }

    public int ConnectedHostCount => _sessions.Values.Count(s => s.IsConnected);
    public int OnlineDeviceCount => DeviceBook.Devices.Count(d =>
        DeviceBook.GetPresence(d.Id).IsOnline() ||
        (_sessions.TryGetValue(d.Id, out var s) && s.IsConnected));
    public int TotalOpenRemoteWindows => _sessions.Values.Sum(s => s.OpenWindowCount);
    public bool IsAnyActive => IsHostRunning || ConnectedHostCount > 0;
    public string SidebarSummaryText => L10n.F("sidebar.summary", ConnectedHostCount, TotalOpenRemoteWindows);

    public AppLanguage SelectedLanguage
    {
        get => L10n.Selection;
        set
        {
            L10n.SetSelection(value);
            _prefs.AppLanguage = value.ToCode();
            SavePrefs();
            PushServicePatchIfActive(new ServiceHostConfigPatch { AppLanguage = value.ToCode() });
        }
    }

    private DispatcherTimer? _discoveryTimer;
    private int _presenceTickCounter;

    public event Action? StateMutated;

    internal TailscaleProvider Tailscale { get; }
    private string? _hostTransport;

    private void SaveTailSettings()
    {
        _prefs.TailscaleMode = Tailscale.Mode;
        _prefs.TailscaleOnly = Tailscale.Only;
        SavePrefs();
    }

    public AppState(string? customConfigDir = null)
    {
        _customConfigDir = customConfigDir;
        string appDataDir = !string.IsNullOrWhiteSpace(customConfigDir)
            ? customConfigDir.Trim()
            : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "OpenUU");
        Directory.CreateDirectory(appDataDir);
        _prefsPath = Path.Combine(appDataDir, "windows_prefs.json");

        LoadPrefs();
        _statusLog = L10n.T("status.ready");
        _coordStatusText = L10n.T("host.coord_off");
        L10n.LanguageChanged += OnLanguageChanged;

        HostBridge = new OpenUUBridge(configDir: customConfigDir);
        ProbeBridge = new OpenUUBridge(configDir: customConfigDir);
        DiagBridge = new OpenUUBridge(configDir: customConfigDir);
        DeviceBook = new DeviceBookStore(appDataDir);
        SyncHostDiagState();

        OpenUULogger.Shared.OnEntryAppended = entry =>
        {
            LogEntries.Add(entry);
            while (LogEntries.Count > 400)
                LogEntries.RemoveAt(0);
        };
        foreach (var existing in OpenUULogger.Shared.RecentEntries(OpenUULogLevel.Debug, 200))
            LogEntries.Add(existing);

        OpenUULogger.Shared.Info("APP", $"launched platform=windows version={AppVersion.Display} admin={IsRunningAsAdministrator} fps={_targetFps}");

        Updater.CoordUrlProvider = () => WanCoordUrl;
        Updater.OnLog = msg => System.Windows.Application.Current?.Dispatcher.BeginInvoke(() => StatusLog = msg);
        Updater.OnPrefsChanged = () =>
        {
            _prefs.UpdatePolicy = Updater.Policy.ToCode();
            _prefs.UpdateChannel = Updater.Channel.ToCode();
            _prefs.LastUpdateCheckEpoch = Updater.LastCheckEpochSeconds;
            _prefs.SkippedUpdateVersion = Updater.SkippedVersion;
            SavePrefs();
        };
        Updater.PropertyChanged += (_, _) => System.Windows.Application.Current?.Dispatcher.BeginInvoke(() => StateMutated?.Invoke());
        Updater.RefreshStatusFromPrefs();

        CommunityFeed.CoordUrlProvider = () => WanCoordUrl;
        CommunityFeed.OnReadIdsChanged = ids =>
        {
            _prefs.ReadAnnouncementIds = ids;
            SavePrefs();
        };
        CommunityFeed.FeedUpdated += () => System.Windows.Application.Current?.Dispatcher.BeginInvoke(() => StateMutated?.Invoke());

        ProbeBridge.OnProbeResults = results =>
        {
            System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
            {
                DeviceBook.ApplyProbeResults(results);
                StateMutated?.Invoke();
            });
        };

        var pluginRoot = Path.Combine(string.IsNullOrWhiteSpace(customConfigDir)
            ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "OpenUU")
            : appDataDir, "Plugins", "Tailscale");
        Tailscale = new TailscaleProvider(pluginRoot, () => HostBridge.GetIdentitySnapshot()?.EndpointId,
            _prefs.TailscaleBindings ??= new(), SaveTailSettings);
        if (_prefs.TailscaleMode is TailMode.SystemClient or TailMode.Plugin)
            Tailscale.Select(_prefs.TailscaleMode, _prefs.TailscaleOnly, persist: false);

        SetupHostCallbacks();
        SetupSharedManagers();
    }

    private void LoadPrefs()
    {
        try
        {
            if (File.Exists(_prefsPath))
            {
                var loaded = JsonSerializer.Deserialize<UserPrefsModel>(File.ReadAllText(_prefsPath));
                if (loaded != null) _prefs = loaded;
            }
        }
        catch
        {
        }

        if (string.IsNullOrWhiteSpace(_prefs.HostPin))
            _prefs.HostPin = Random.Shared.Next(0, 1_000_000).ToString("D6");

        _hostPin = _prefs.HostPin;
        _quickConnectTarget = DeviceCodeFormatter.FormatInput(_prefs.ManualHostIp);
        _quickConnectPort = string.IsNullOrWhiteSpace(_prefs.ManualHostPort) ? "39481" : _prefs.ManualHostPort;
        _quickConnectPassword = _prefs.ClientPin;
        _silentClickMode = _prefs.SilentClick;
        _hoverCursorSync = _prefs.HoverCursor;
        _preventDisplaySleep = _prefs.PreventSleep;
        _clipboardSyncEnabled = _prefs.ClipboardSync;
        _notificationSyncEnabled = _prefs.NotificationSync;
        _remoteAudioEnabled = _prefs.RemoteAudioSync;
        _muteHostAudioDuringRemote = _prefs.MuteHostAudio;
        _dynamicResolutionBoost = _prefs.DynamicRes;
        _targetFps = _prefs.TargetFps is 30 or 45 or 60 ? _prefs.TargetFps : 45;
        _defaultQualityMode = StreamQualityModes.Normalize(_prefs.DefaultQualityMode);
        _showDebugHud = _prefs.DebugHud;
        _mapCtrlToMacCommand = _prefs.MapCtrlToMacCommand;
        _captureScheme = string.IsNullOrWhiteSpace(_prefs.CaptureScheme) ? "main" : _prefs.CaptureScheme;
        _suppressAntiFraudWarning = _prefs.SuppressAntiFraudWarning;
        _autoStartHostOnLaunch = _prefs.AutoStartHostOnLaunch ?? false;
        Updater.Policy = UpdateCheckPolicyExtensions.FromCode(_prefs.UpdatePolicy);
        Updater.Channel = UpdateChannelExtensions.FromCode(_prefs.UpdateChannel);
        Updater.LastCheckEpochSeconds = _prefs.LastUpdateCheckEpoch;
        Updater.SkippedVersion = _prefs.SkippedUpdateVersion ?? "";
        CommunityFeed.LoadReadIds(_prefs.ReadAnnouncementIds);
        L10n.Initialize(_prefs.AppLanguage);
        SavePrefs();
    }

    private void OnLanguageChanged()
    {
        System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
        {
            Updater.RefreshStatusFromPrefs();
            CoordStatusText = IsHostRunning && !string.IsNullOrEmpty(_rawCoordStatus)
                ? L10n.TranslateCoreMessage(_rawCoordStatus)
                : L10n.T("host.coord_off");
            if (IsHostRunning && !string.IsNullOrEmpty(HostLinkBadge))
            {
                uint rtt = CaptureManager.LinkRttMs;
                if (!IsServiceModeActive)
                    HostLinkBadge = CaptureManager.NetworkTier.RouteLabel(_hostTransport, rtt);
            }
            if (L10n.IsIdleReadyText(StatusLog))
                StatusLog = L10n.T("status.ready");

            foreach (var s in _sessions.Values)
                s.RefreshLocalizedState();

            OnPropertyChanged(nameof(HeaderTitle));
            OnPropertyChanged(nameof(HeaderSubtitle));
            OnPropertyChanged(nameof(SidebarSummaryText));
            OnPropertyChanged(nameof(SelectedLanguage));
            StateMutated?.Invoke();
        });
    }

    private void SavePrefs()
    {
        try
        {
            File.WriteAllText(_prefsPath, JsonSerializer.Serialize(_prefs, new JsonSerializerOptions { WriteIndented = true }));
        }
        catch
        {
        }
    }

    internal static bool CheckIsAdmin()
    {
        try
        {
            using var identity = WindowsIdentity.GetCurrent();
            var principal = new WindowsPrincipal(identity);
            return principal.IsInRole(WindowsBuiltInRole.Administrator);
        }
        catch
        {
            return false;
        }
    }

    private void SyncHostAudioPreferences()
    {
        bool effectiveEnabled = _remoteAudioEnabled && _clientRequestedAudioEnabled;
        bool effectiveMuteHost = _clientRequestedMuteHost ?? _muteHostAudioDuringRemote;
        CaptureManager.SetAudioPreferences(effectiveEnabled, effectiveMuteHost);
    }

    private void SetupHostCallbacks()
    {
        HostBridge.OnStatus = msg =>
        {
            System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
            {
                StatusLog = L10n.F("host.log_prefix", L10n.TranslateCoreMessage(msg));
                OpenUULogger.Shared.Info("HOST", msg);

                if (msg.StartsWith("client connected:", StringComparison.OrdinalIgnoreCase))
                {
                    MobileViewport.CancelDisconnectGrace();
                    _clientRequestedAudioEnabled = true;
                    _clientRequestedMuteHost = null;
                    CaptureManager.RelayBudget = null;
                    CaptureManager.ClientQuality = new();
                    SyncHostAudioPreferences();
                    RefreshIdentitySnapshot();
                    ClipboardSync.Start();
                    PushHostAppListToClient();
                    NotificationMonitor.Start();
                    CaptureManager.RequestAllKeyframes();
                }
                else if (msg.Contains("disconnected", StringComparison.OrdinalIgnoreCase))
                {
                    _clientRequestedAudioEnabled = true;
                    _clientRequestedMuteHost = null;
                    HostLinkBadge = "";
                    CaptureManager.NetworkTier = StreamNetworkTier.Lan;
                    CaptureManager.LinkRttMs = 0;
                    CaptureManager.ClientQuality = new();
                    NotificationMonitor.Stop();
                    if (ConnectedHostCount == 0)
                        ClipboardSync.Stop();
                    StopAllHostStreams();
                }
                StateMutated?.Invoke();
            });
        };

        HostBridge.OnControlEvent = evt =>
        {
            switch (evt.Type)
            {
                case "link_quality":
                {
                    var tier = StreamNetworkTierExtensions.Parse(evt.LinkMode);
                    uint rtt = evt.RttMs ?? 0;
                    System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
                    {
                        CaptureManager.NetworkTier = tier;
                        CaptureManager.LinkRttMs = rtt;
                        _hostTransport = evt.LinkTransport;
                        HostLinkBadge = tier.RouteLabel(_hostTransport, rtt);
                        StateMutated?.Invoke();
                    });
                    break;
                }
                case "relay_budget":
                {
                    var budget = RelayStreamBudget.FromEvent(evt);
                    System.Windows.Application.Current?.Dispatcher.BeginInvoke(() => CaptureManager.RelayBudget = budget);
                    break;
                }
                case "stream_quality":
                {
                    bool hevcUnsupported = evt.HevcUnsupported ?? false;
                    var cfg = new OpenUU.Host.ClientStreamQualityConfig(
                        Mode: evt.QualityMode ?? 0,
                        MaxLongEdge: (int)(evt.MaxLongEdge ?? 0),
                        MaxFps: (int)(evt.MaxFps ?? 0),
                        MaxBitrateKbps: (int)(evt.MaxBitrateKbps ?? 0),
                        PreferHevc: (evt.PreferHevc ?? false) && !hevcUnsupported,
                        HevcUnsupported: hevcUnsupported
                    );
                    System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
                    {
                        CaptureManager.ClientQuality = cfg;
                    });
                    break;
                }
                case "congestion_hint":
                {
                    uint wid = evt.WindowId ?? 0;
                    System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
                    {
                        CaptureManager.HandleCongestion(wid);
                    });
                    break;
                }
                case "list_apps_req":
                {
                    bool includeInstalled = evt.IncludeInstalled ?? false;
                    System.Windows.Application.Current?.Dispatcher.BeginInvoke(() => PushHostAppListToClient(includeInstalled));
                    break;
                }
                case "mobile_viewport":
                {
                    long seqBefore = CaptureManager.MobileSessionOrderSeq;
                    bool vpEnabled = evt.Enabled ?? false;
                    uint vpTargetWid = evt.TargetWindowId ?? 0;
                    _ = Task.Run(() =>
                    {
                        MobileViewport.HandleViewportRequest(evt);
                        System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
                        {
                            if (CaptureManager.MobileSessionOrderSeq == seqBefore)
                                CaptureManager.OnMobileViewportTargetReceived(vpEnabled, vpTargetWid);
                            CaptureManager.SyncNow();
                            if ((evt.FontZoomDelta ?? 0) != 0)
                                PushHostAppListToClient(includeInstalled: false);
                        });
                    });
                    break;
                }
                case "app_action":
                {
                    int action = evt.Action ?? 0;
                    string bid = evt.BundleId ?? "";
                    uint pid = evt.Pid ?? 0;
                    uint wid = evt.WindowId ?? 0;
                    _ = Task.Run(() =>
                    {
                        WindowCatalog.ExecuteAppAction(action, bid, pid, wid, CaptureManager, MobileViewport);
                        System.Windows.Application.Current?.Dispatcher.BeginInvoke(() => PushHostAppListToClient(includeInstalled: false));
                    });
                    break;
                }
                case "start_session":
                {
                    string bid = evt.BundleId ?? "";
                    uint wid = evt.WindowId ?? 0;
                    System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
                    {
                        if (wid != 0) CaptureManager.FocusAndShareSpecificWindow(bid, wid);
                        else CaptureManager.AddSharedApp(bid);
                    });
                    break;
                }
                case "stop_session":
                {
                    if (evt.WindowId is { } wid)
                    {
                        System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
                        {
                            CaptureManager.StopWindow(wid);
                        });
                    }
                    break;
                }
                case "request_keyframe":
                {
                    uint targetWid = evt.WindowId ?? 0;
                    System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
                    {
                        CaptureManager.RequestKeyframe(targetWid);
                    });
                    break;
                }
                case "audio_control":
                {
                    bool enabled = evt.AudioEnabled ?? true;
                    bool? muteHost = evt.MuteHost;
                    System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
                    {
                        _clientRequestedAudioEnabled = enabled;
                        _clientRequestedMuteHost = muteHost;
                        SyncHostAudioPreferences();
                    });
                    break;
                }
                case "clipboard_sync":
                {
                    System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
                    {
                        ClipboardSync.ApplyRemoteClipboard(
                            evt.ContentHash ?? "",
                            evt.ClipKind ?? 0,
                            evt.Text,
                            evt.MimeType,
                            evt.ImageB64
                        );
                    });
                    break;
                }
                case "file_drop":
                {
                    if (evt.WindowId is { } wid && !string.IsNullOrEmpty(evt.LocalPath) && File.Exists(evt.LocalPath))
                    {
                        string path = evt.LocalPath;
                        System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
                        {
                            if (wid == 0)
                                EnqueueClipboardFile(path);
                            else
                                EnqueueDroppedFileForPaste(wid, path);
                        });
                    }
                    break;
                }
                default:
                    InputInjector.HandleControlEvent(evt);
                    break;
            }
        };
    }

    private void SetupSharedManagers()
    {
        CaptureManager.DynamicResolutionEnabled = _dynamicResolutionBoost;
        CaptureManager.TargetFps = _targetFps;
        CaptureManager.OnEncodedFrame = (codec, flags, wid, pts, rw, rh, data) =>
        {
            HostBridge.SendVideoFrame(codec, flags, wid, pts, rw, rh, data);
        };
        CaptureManager.OnEncodedAudio = (codec, flags, channels, sampleRate, pts, data) =>
        {
            HostBridge.SendAudioFrame(codec, flags, channels, sampleRate, pts, data);
        };
        SyncHostAudioPreferences();
        CaptureManager.OnTopologyChanged = items =>
        {
            ActiveStreamCount = items.Count;
            HostBridge.SendWindowTopology(items);
            var firstNormal = items.FirstOrDefault(i => i.Kind == 0);
            if (firstNormal != null && MobileViewport.CurrentSpec is { Enabled: true, TargetWindowId: 0 })
            {
                uint adopted = firstNormal.WindowId;
                _ = Task.Run(() =>
                {
                    MobileViewport.FitNewlyAdoptedWindowIfNeeded(adopted);
                    System.Windows.Application.Current?.Dispatcher.BeginInvoke(() => CaptureManager.SyncNow());
                });
            }
        };
        MobileViewport.OnWindowFitted = wid =>
        {
            System.Windows.Application.Current?.Dispatcher.BeginInvoke(() => CaptureManager.RequestKeyframe(wid));
        };
        InputInjector.OnBeforeCloseWindow = wid => MobileViewport.RestoreBeforeClosing(wid);
        CaptureManager.OnStatus = msg =>
        {
            System.Windows.Application.Current?.Dispatcher.BeginInvoke(() => StatusLog = L10n.F("host.log_prefix", msg));
        };

        InputInjector.IsCurrentProcessAdmin = IsRunningAsAdministrator;
        InputInjector.SilentMode = _silentClickMode;
        InputInjector.HoverCursorSync = _hoverCursorSync;
        InputInjector.OnDebugLog = msg =>
        {
            System.Windows.Application.Current?.Dispatcher.BeginInvoke(() => StatusLog = L10n.F("input.log_prefix", msg));
        };
        InputInjector.OnCursorKindChanged = kind => HostBridge.SendCursorUpdate(kind);
        InputInjector.OnNormalWindowInteracted = wid => CaptureManager.NotifyWindowInteracted(wid);

        ClipboardSync.IsEnabled = _clipboardSyncEnabled;
        ClipboardSync.OnSendText = (hash, text) =>
        {
            if (IsHostRunning && !IsServiceModeActive) HostBridge.SendClipboardText(hash, text);
            foreach (var s in _sessions.Values.Where(s => s.IsConnected))
                s.Bridge.SendClipboardText(hash, text);
        };
        ClipboardSync.OnSendImage = (hash, mime, data) =>
        {
            if (IsHostRunning && !IsServiceModeActive) HostBridge.SendClipboardImage(hash, mime, data);
            foreach (var s in _sessions.Values.Where(s => s.IsConnected))
                s.Bridge.SendClipboardImage(hash, mime, data);
        };
        ClipboardSync.OnSendFiles = paths =>
        {
            foreach (var p in paths)
            {
                if (IsHostRunning && !IsServiceModeActive) HostBridge.SendFileBlob(0, 0, 0, p);
                foreach (var s in _sessions.Values.Where(s => s.IsConnected))
                    s.Bridge.SendFileBlob(0, 0, 0, p);
            }
            StatusLog = L10n.F("clip.log_sync_files", paths.Count);
        };
        ClipboardSync.OnStatusLog = msg => StatusLog = L10n.F("clip.log_prefix", msg);

        NotificationMonitor.SetEnabled(_notificationSyncEnabled);
        ClientNotificationManager.IsEnabled = _notificationSyncEnabled;
        NotificationMonitor.OnNotification = (bid, title, sub, body) =>
            HostBridge.SendNotification(bid, title, sub, body);
        NotificationMonitor.OnBadgeChanged = (bid, badge) =>
            HostBridge.SendBadgeUpdate(bid, badge);
        ClientNotificationManager.OnNotificationClicked = HandleNotificationFocus;
    }

    // ========================================================================
    // Multi-Host Session Orchestration
    // ========================================================================

    public WanConfigModel CurrentWanConfigModel() => new()
    {
        CoordUrl = WanCoordUrl.Trim(),
        RelayUrl = WanRelayUrl.Trim(),
        RelayAuthToken = WanRelayAuthToken.Trim(),
        AllowInsecureTls = WanAllowInsecureTls,
        AllowDirectInterface = WanAllowDirectInterface
    };

    public RemotePeerSession? GetSession(string deviceId)
        => _sessions.TryGetValue(deviceId, out var s) ? s : null;

    public RemotePeerSession? QuickStatusSession
    {
        get
        {
            if (!string.IsNullOrEmpty(SelectedSessionId)
                && _sessions.TryGetValue(SelectedSessionId, out var sel)
                && (sel.IsConnecting || sel.IsError))
            {
                return sel;
            }
            foreach (var id in _activeSessionOrder)
            {
                if (_sessions.TryGetValue(id, out var s) && (s.IsConnecting || s.IsError))
                    return s;
            }
            return null;
        }
    }

    public RemotePeerSession ConnectDevice(ManagedRemoteDevice device, bool autoOpenDesktop = false)
    {
        string cleanTarget = DeviceCodeFormatter.SanitizeForUse(device.Target);
        var sess = EnsureSession(device);
        sess.Alias = device.Alias;
        sess.Target = cleanTarget;
        sess.Port = device.Port;
        sess.Bridge.SetWanConfig(CurrentWanConfigModel());
        SelectedSessionId = sess.Id;

        string typedPw = QuickConnectPassword.Trim();
        bool sameTarget = DeviceBook.FindMatchingDevice(QuickConnectTarget)?.Id == device.Id;
        string password;
        if (sameTarget && !string.IsNullOrEmpty(typedPw) && typedPw != device.SavedPassword)
        {
            password = typedPw;
            DeviceBook.AddOrUpdateDevice(
                id: device.Id,
                alias: device.Alias,
                target: cleanTarget,
                port: device.Port,
                savedPassword: password,
                groupTag: device.GroupTag,
                isFavorite: device.IsFavorite,
                notes: device.Notes
            );
        }
        else
        {
            password = string.IsNullOrEmpty(device.SavedPassword) ? typedPw : device.SavedPassword;
        }

        sess.Connect(password, autoOpenDesktop);
        RefreshConnectedSessionsList();
        return sess;
    }

    public RemotePeerSession? ConnectFromQuickInput(bool autoOpenDesktop = false)
    {
        string rawTarget = DeviceCodeFormatter.SanitizeForUse(QuickConnectTarget);
        if (string.IsNullOrEmpty(rawTarget))
        {
            StatusLog = L10n.T("state.err_empty_target");
            return null;
        }
        var matched = DeviceBook.FindMatchingDevice(rawTarget);
        ushort port = matched is { Port: > 0 } ? matched.Port : (ushort)39481;
        string typedPw = QuickConnectPassword.Trim();
        string password = !string.IsNullOrEmpty(typedPw) ? typedPw : (matched?.SavedPassword ?? "");

        var device = DeviceBook.AddOrUpdateDevice(
            id: matched?.Id,
            alias: matched?.Alias ?? "",
            target: rawTarget,
            port: port,
            savedPassword: password,
            groupTag: matched?.GroupTag ?? "常用",
            isFavorite: matched?.IsFavorite ?? false,
            notes: matched?.Notes ?? ""
        );

        var sess = EnsureSession(device);
        sess.Target = rawTarget;
        sess.Port = port;
        sess.Bridge.SetWanConfig(CurrentWanConfigModel());
        SelectedSessionId = sess.Id;
        sess.Connect(password, autoOpenDesktop);
        RefreshConnectedSessionsList();
        return sess;
    }

    public void ConnectDiscoveredPeer(DiscoveredPeer peer, bool autoOpenDesktop = false)
    {
        string digitsCode = new string((peer.DeviceCode ?? "").Where(char.IsDigit).ToArray());
        string target = digitsCode.Length == 9
            ? digitsCode
            : !string.IsNullOrWhiteSpace(peer.EndpointId)
                ? peer.EndpointId.Trim()
                : peer.PreferredIp;
        QuickConnectTarget = target;
        var matched = DeviceBook.Devices.FirstOrDefault(d =>
            d.RemoteDeviceId == peer.DeviceId || d.Target == target || d.Target == peer.PreferredIp);
        string pw = matched != null && !string.IsNullOrEmpty(matched.SavedPassword)
            ? matched.SavedPassword
            : QuickConnectPassword;

        var dev = DeviceBook.AddOrUpdateDevice(
            id: matched?.Id,
            alias: matched?.Alias ?? peer.DeviceName,
            target: target,
            port: peer.Port,
            savedPassword: pw
        );
        ConnectDevice(dev, autoOpenDesktop);
    }

    public void DisconnectSession(string id)
    {
        if (!_sessions.TryGetValue(id, out var sess)) return;
        sess.Disconnect();
        RefreshConnectedSessionsList();
        if (SelectedSessionId == id)
            SelectedSessionId = ConnectedSessions.FirstOrDefault()?.Id;
        if (ConnectedHostCount == 0 && !IsHostRunning)
            ClipboardSync.Stop();
        OnSessionStatsChanged();
    }

    public void DisconnectAllClientSessions()
    {
        foreach (var s in _sessions.Values.Where(s => s.IsConnected || s.IsConnecting))
            s.Disconnect();
        SelectedSessionId = null;
        RefreshConnectedSessionsList();
        if (!IsHostRunning)
            ClipboardSync.Stop();
        StatusLog = L10n.T("state.disconnected_all");
        OnSessionStatsChanged();
    }

    public void DeleteManagedDevice(ManagedRemoteDevice device)
    {
        if (_sessions.Remove(device.Id, out var sess))
            sess.Dispose();
        _activeSessionOrder.Remove(device.Id);
        if (!string.IsNullOrEmpty(device.RemoteDeviceId))
        {
            Tailscale.Forget(device.RemoteDeviceId);
            HostBridge.RemoveTrustedPeer(device.RemoteDeviceId);
            ProbeBridge.RemoveTrustedPeer(device.RemoteDeviceId);
        }
        DeviceBook.RemoveDevice(device.Id);
        RefreshConnectedSessionsList();
        if (SelectedSessionId == device.Id)
            SelectedSessionId = ConnectedSessions.FirstOrDefault()?.Id;
        PurgeDiagnosticsCache(device.Id);
        StatusLog = L10n.F("state.deleted_device", device.Alias);
        OnSessionStatsChanged();
    }

    private RemotePeerSession EnsureSession(ManagedRemoteDevice device)
    {
        if (_sessions.TryGetValue(device.Id, out var existing))
        {
            if (!_activeSessionOrder.Contains(device.Id))
                _activeSessionOrder.Insert(0, device.Id);
            return existing;
        }

        _nextSessionIndex++;
        var sess = new RemotePeerSession(
            device.Id,
            _nextSessionIndex,
            device.Alias,
            device.Target,
            device.Port,
            CurrentWanConfigModel(),
            _customConfigDir
        )
        {
            ShowDebugHud = _showDebugHud,
            MapCtrlToMacCommandPref = _mapCtrlToMacCommand
        };
        sess.ApplyStreamQuality(_defaultQualityMode);

        sess.OnStateMutated = () =>
        {
            RefreshConnectedSessionsList();
            OnSessionStatsChanged();
        };
        sess.OnStatusLog = msg => StatusLog = msg;
        sess.OnReauthPinNeeded = failedSess =>
        {
            QuickConnectTarget = DeviceCodeFormatter.FormatInput(failedSess.Target);
            QuickConnectPassword = "";
            SelectedSessionId = failedSess.Id;
            OnPropertyChanged(nameof(QuickStatusSession));
        };
        sess.OnConnected = (connectedSess, remoteName, remoteDevId) =>
        {
            ClipboardSync.Start();
            if (Tailscale.Mode != TailMode.Off)
            {
                var active = connectedSess.Bridge.GetIdentitySnapshot();
                if (active?.ActivePeerId == remoteDevId)
                    Tailscale.Remember(active.ActiveTailIp, remoteDevId);
            }
            var saved = DeviceBook.RecordConnectedHost(
                connectedSess.Id,
                remoteName,
                remoteDevId,
                connectedSess.Target,
                connectedSess.Port,
                QuickConnectPassword
            );
            connectedSess.Alias = saved.Alias;
            SelectedSessionId = connectedSess.Id;
            RefreshIdentitySnapshot();
            RefreshConnectedSessionsList();
            OnSessionStatsChanged();
        };
        sess.OnRemoteClipboard = (hash, kind, text, mime, imgB64) =>
        {
            ClipboardSync.ApplyRemoteClipboard(hash, kind, text, mime, imgB64);
        };
        sess.OnRemoteClipboardFile = EnqueueClipboardFile;
        sess.OnBeforePasteShortcut = () => ClipboardSync.SyncNowIfChanged();
        sess.OnPresentNotification = (srcSess, bid, appTitle, title, sub, body, icon) =>
        {
            ClientNotificationManager.PresentRemoteNotification(
                srcSess.CompositeKey(bid),
                appTitle,
                title,
                sub,
                body,
                icon
            );
        };

        _sessions[device.Id] = sess;
        _activeSessionOrder.Insert(0, device.Id);
        return sess;
    }

    private void RefreshConnectedSessionsList()
    {
        var desired = _activeSessionOrder
            .Where(id => _sessions.TryGetValue(id, out var s) && (s.IsConnected || s.IsConnecting))
            .Select(id => _sessions[id])
            .ToList();

        if (!desired.SequenceEqual(ConnectedSessions))
        {
            ConnectedSessions.Clear();
            foreach (var s in desired)
                ConnectedSessions.Add(s);
        }
    }

    private void OnSessionStatsChanged()
    {
        OnPropertyChanged(nameof(ConnectedHostCount));
        OnPropertyChanged(nameof(TotalOpenRemoteWindows));
        OnPropertyChanged(nameof(IsAnyActive));
        OnPropertyChanged(nameof(SidebarSummaryText));
        StateMutated?.Invoke();
    }

    private void HandleNotificationFocus(string compositeKey)
    {
        var parts = compositeKey.Split("::", 2, StringSplitOptions.None);
        if (parts.Length == 2 && _sessions.TryGetValue(parts[0], out var sess))
        {
            string subKey = parts[1];
            var app = sess.RemoteApps.FirstOrDefault(a => string.Equals(a.BundleId, subKey, StringComparison.OrdinalIgnoreCase));
            sess.FocusWindows(subKey);
            if (sess.OpenWindowCount == 0 && app != null)
                sess.OpenApp(app);
        }
    }

    // ========================================================================
    // Host Service, Discovery & Identity Management
    // ========================================================================

    public void RefreshIdentitySnapshot(bool syncWanFields = false)
    {
        if (IsServiceModeActive)
        {
            _ = RefreshServiceStateAsync(initialSync: syncWanFields);
            return;
        }

        var snap = HostBridge.GetIdentitySnapshot();
        if (snap == null) return;

        MyFormattedDeviceCode = snap.FormattedCode;
        MyRawDeviceCode = snap.DeviceCode;
        MyHostTicket = snap.HostTicket;
        if (IsHostRunning && !string.IsNullOrEmpty(snap.CoordStatus))
        {
            _rawCoordStatus = snap.CoordStatus;
            CoordStatusText = L10n.TranslateCoreMessage(snap.CoordStatus);
        }

        var merged = new Dictionary<string, TrustedPeerModel>();
        foreach (var p in snap.TrustedPeers)
            merged[p.DeviceId] = p;
        foreach (var s in _sessions.Values)
        {
            var sSnap = s.Bridge.GetIdentitySnapshot();
            if (sSnap == null) continue;
            foreach (var p in sSnap.TrustedPeers)
            {
                if (!merged.TryGetValue(p.DeviceId, out var ex) || p.LastConnectedMs >= ex.LastConnectedMs)
                    merged[p.DeviceId] = p;
            }
        }

        var sortedTrusted = merged.Values.OrderByDescending(p => p.LastConnectedMs).ToList();
        TrustedPeers.Clear();
        foreach (var tp in sortedTrusted)
            TrustedPeers.Add(tp);
        DeviceBook.SyncFromTrustedPeers(sortedTrusted);

        if (syncWanFields)
            ApplyWanFields(snap.WanConfig);
    }

    private void ApplyWanFields(WanConfigModel cfg)
    {
        WanCoordUrl = cfg.CoordUrl;
        WanRelayUrl = cfg.RelayUrl;
        WanRelayAuthToken = cfg.RelayAuthToken ?? "";
        WanAllowInsecureTls = cfg.AllowInsecureTls;
        WanAllowDirectInterface = cfg.AllowDirectInterface;
    }

    public void ProbeAllSavedDevicesNow()
    {
        var queries = DeviceBook.Devices.Select(d =>
        {
            var matchedTrusted = TrustedPeers.FirstOrDefault(tp =>
                (!string.IsNullOrEmpty(d.RemoteDeviceId) && tp.DeviceId == d.RemoteDeviceId) ||
                (!string.IsNullOrEmpty(d.DeviceCode) && tp.DeviceCode == d.DeviceCode));
            return new DeviceProbeQueryModel
            {
                Id = d.Id,
                Target = DeviceCodeFormatter.SanitizeForUse(d.Target),
                Pin = d.SavedPassword,
                EndpointId = matchedTrusted?.EndpointId ?? ""
            };
        }).ToList();

        if (queries.Count == 0) return;
        ProbeBridge.ProbeDevicesOnline(queries);
    }

    public bool SaveWanSettings(WanConfigModel cfg)
    {
        bool directChanged = cfg.AllowDirectInterface != WanAllowDirectInterface;
        if (!HostBridge.SetWanConfig(cfg))
        {
            StatusLog = L10n.T("state.wan_save_failed");
            return false;
        }
        ApplyWanFields(cfg);
        ProbeBridge.SetWanConfig(cfg);
        DiagBridge.SetWanConfig(cfg);
        foreach (var s in _sessions.Values)
            s.Bridge.SetWanConfig(cfg);
        if (IsServiceModeActive)
        {
            PushServicePatchIfActive(new ServiceHostConfigPatch { WanConfig = cfg });
        }
        RefreshIdentitySnapshot(syncWanFields: !IsServiceModeActive);
        ProbeAllSavedDevicesNow();
        StatusLog = L10n.T(directChanged ? "state.direct_interface_saved"
            : IsHostRunning ? "state.wan_saved_restart" : "state.wan_saved");
        return true;
    }

    public void RegenerateHostPin(bool strong = false)
    {
        if (IsServiceModeActive)
        {
            var resp = ServiceIpcClient.SendSync(new ServiceIpcRequest
            {
                Cmd = "regenerate_pin",
                Strong = strong,
                SinceLogId = _lastServiceLogId
            }, 2500);
            if (resp is { Ok: true, Status: { } st })
            {
                ApplyServiceStatus(st, syncWanFields: false);
                return;
            }
        }
        HostPin = HostBridge.GenerateAccessCode(strong);
        OnPropertyChanged(nameof(MaskedHostPin));
    }

    public void ToggleHostService()
    {
        if (IsHostRunning)
            StopHostService();
        else
            StartHost();
    }

    public bool StartHost()
    {
        if (IsServiceModeActive)
        {
            var resp = ServiceIpcClient.SendSync(new ServiceIpcRequest
            {
                Cmd = "start_host",
                Port = HostPort,
                Pin = HostPin.Trim(),
                SinceLogId = _lastServiceLogId,
                Config = BuildCurrentServiceConfigPatch()
            }, 3000);
            if (resp is { Ok: true, Status: { } st })
            {
                ApplyServiceStatus(st, syncWanFields: false);
                return true;
            }
            StatusLog = resp?.Error ?? L10n.T("state.host_start_fail");
            return false;
        }

        string preferred = HostPin.Trim();
        HostBridge.SetWanConfig(CurrentWanConfigModel());
        var res = HostBridge.StartHost(HostPort, string.IsNullOrEmpty(preferred) ? null : preferred);
        if (res == null)
        {
            StatusLog = L10n.T("state.host_start_fail");
            return false;
        }
        HostPort = res.Value.BoundPort;
        HostPin = res.Value.Pin;
        OnPropertyChanged(nameof(MaskedHostPin));
        IsHostRunning = true;
        if (_preventDisplaySleep)
            SleepPreventer.SetEnabled(true);
        RefreshIdentitySnapshot();
        StateMutated?.Invoke();
        return true;
    }

    public void StopHostService()
    {
        if (IsServiceModeActive)
        {
            var resp = ServiceIpcClient.SendSync(new ServiceIpcRequest
            {
                Cmd = "stop_host",
                SinceLogId = _lastServiceLogId
            }, 2500);
            if (resp is { Status: { } st })
            {
                ApplyServiceStatus(st, syncWanFields: false);
            }
            else
            {
                IsHostRunning = false;
                ActiveStreamCount = 0;
                HostLinkBadge = "";
                _rawCoordStatus = "";
                CoordStatusText = L10n.T("host.coord_off");
                StatusLog = L10n.T("state.host_stopped");
                StateMutated?.Invoke();
            }
            return;
        }

        MobileViewport.RestoreAll();
        CaptureManager.StopAll();
        ActiveStreamCount = 0;
        HostLinkBadge = "";
        CaptureManager.NetworkTier = StreamNetworkTier.Lan;
        HostBridge.StopHost();
        SleepPreventer.SetEnabled(false);
        IsHostRunning = false;
        _rawCoordStatus = "";
        CoordStatusText = L10n.T("host.coord_off");
        StatusLog = L10n.T("state.host_stopped");
        StateMutated?.Invoke();
    }

    public void StopAllHostStreams()
    {
        CaptureManager.StopAll();
        ActiveStreamCount = 0;
        HostBridge.SendWindowTopology(Array.Empty<WindowTopologyItem>());
        if (MobileViewport.CurrentSpec?.Enabled == true)
            MobileViewport.ScheduleDisconnectGraceRestore();
        StatusLog = L10n.T("state.host_streams_stopped");
    }

    public void StartDiscovery()
    {
        RefreshIdentitySnapshot(syncWanFields: true);
        _ = RefreshServiceStateAsync(initialSync: true);
        ProbeBridge.StartDiscovery();
        ProbeAllSavedDevicesNow();

        _discoveryTimer?.Stop();
        _discoveryTimer = new DispatcherTimer
        {
            Interval = TimeSpan.FromSeconds(2.0)
        };
        _discoveryTimer.Tick += (_, _) =>
        {
            var peers = ProbeBridge.ListPeers();
            DiscoveredPeers.Clear();
            foreach (var p in peers)
                DiscoveredPeers.Add(p);

            if (string.IsNullOrWhiteSpace(_customConfigDir))
            {
                _ = RefreshServiceStateAsync(initialSync: !_serviceInitialSyncDone);
            }

            if (IsHostRunning && !IsServiceModeActive)
                RefreshIdentitySnapshot(syncWanFields: false);

            _presenceTickCounter++;
            if (_presenceTickCounter % 60 == 0)
            {
                ProbeAllSavedDevicesNow();
            }
            StateMutated?.Invoke();
        };
        _discoveryTimer.Start();
    }

    public void RevokeTrustedPeer(TrustedPeerModel peer)
    {
        Tailscale.Forget(peer.DeviceId);
        HostBridge.RemoveTrustedPeer(peer.DeviceId);
        ProbeBridge.RemoveTrustedPeer(peer.DeviceId);
        foreach (var s in _sessions.Values)
            s.Bridge.RemoveTrustedPeer(peer.DeviceId);
        if (IsServiceModeActive)
        {
            _ = ServiceIpcClient.SendAsync(new ServiceIpcRequest
            {
                Cmd = "revoke_trusted_peer",
                DeviceId = peer.DeviceId
            });
        }
        RefreshIdentitySnapshot();
        StatusLog = L10n.F("state.trust_revoked", peer.DeviceName);
        StateMutated?.Invoke();
    }

    // ========================================================================
    // Windows Background Service Mode (OpenUUService + Session-1 SYSTEM Host)
    // ========================================================================

    private ServiceHostConfigPatch BuildCurrentServiceConfigPatch() => new()
    {
        AutoStartHost = _autoStartHostOnLaunch,
        HostPort = _hostPort,
        HostPin = _hostPin.Trim(),
        TargetFps = _targetFps,
        DynamicResolutionBoost = _dynamicResolutionBoost,
        RemoteAudioEnabled = _remoteAudioEnabled,
        MuteHostAudioDuringRemote = _muteHostAudioDuringRemote,
        ClipboardSyncEnabled = _clipboardSyncEnabled,
        NotificationSyncEnabled = _notificationSyncEnabled,
        SilentClickMode = _silentClickMode,
        HoverCursorSync = _hoverCursorSync,
        PreventDisplaySleep = _preventDisplaySleep,
        AppLanguage = L10n.Selection.ToCode(),
        WanConfig = CurrentWanConfigModel()
    };

    private void PushServicePatchIfActive(ServiceHostConfigPatch patch)
    {
        if (!IsServiceModeActive || _suppressServicePush)
            return;
        _ = Task.Run(async () =>
        {
            var resp = await ServiceIpcClient.SendAsync(new ServiceIpcRequest
            {
                Cmd = "update_config",
                Config = patch,
                SinceLogId = _lastServiceLogId
            }, 2000).ConfigureAwait(false);
            if (resp is { Ok: true, Status: { } st })
            {
                System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
                    ApplyServiceStatus(st, syncWanFields: false));
            }
            // An older background service can acknowledge the patch while silently
            // ignoring a new property. Check what it actually read back.
            if (patch.WanConfig is { } wan &&
                (resp?.Ok != true || resp.Status?.WanConfig?.AllowDirectInterface != wan.AllowDirectInterface))
            {
                System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
                {
                    if (WanAllowDirectInterface == wan.AllowDirectInterface)
                        StatusLog = L10n.T("state.wan_service_unconfirmed");
                });
            }
        });
    }

    private void SchedulePinPushToService(string pin)
    {
        if (!IsServiceModeActive || _suppressServicePush)
            return;
        string trimmed = pin.Trim();
        if (trimmed.Length < 4)
            return;

        _pinSyncDebounceCts?.Cancel();
        var cts = new CancellationTokenSource();
        _pinSyncDebounceCts = cts;
        var ct = cts.Token;
        _ = Task.Run(async () =>
        {
            try
            {
                await Task.Delay(550, ct).ConfigureAwait(false);
                if (!ct.IsCancellationRequested && IsServiceModeActive)
                {
                    await ServiceIpcClient.SendAsync(new ServiceIpcRequest
                    {
                        Cmd = "update_config",
                        Config = new ServiceHostConfigPatch { HostPin = trimmed }
                    }, 2000, ct).ConfigureAwait(false);
                }
            }
            catch
            {
            }
        }, ct);
    }

    public async Task RefreshServiceStateAsync(bool initialSync = false)
    {
        if (!string.IsNullOrWhiteSpace(_customConfigDir) || _servicePollInFlight)
            return;
        _servicePollInFlight = true;
        try
        {
            var svcInfo = await Task.Run(WindowsServiceManager.QueryStatus).ConfigureAwait(false);
            bool userStartup = _cachedUserStartupEnabled;
            if (!svcInfo.IsInstalled && (initialSync || !_userStartupChecked))
            {
                userStartup = await Task.Run(WindowsServiceManager.IsUserStartupEnabled).ConfigureAwait(false);
                _cachedUserStartupEnabled = userStartup;
                _userStartupChecked = true;
            }

            ServiceIpcResponse? ipcResp = null;
            if (svcInfo.IsRunning)
            {
                ipcResp = await ServiceIpcClient.GetStatusAsync(_lastServiceLogId, 1000).ConfigureAwait(false);
            }

            System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
            {
                IsServiceInstalled = svcInfo.IsInstalled;
                IsServiceRunning = svcInfo.IsRunning;
                LaunchAtStartup = svcInfo.IsInstalled ? svcInfo.IsAutoStart : userStartup;

                if (svcInfo.IsRunning && ipcResp is { Ok: true, Status: { } st })
                {
                    bool enteredServiceMode = !IsServiceModeActive;
                    if (enteredServiceMode && IsHostRunning)
                    {
                        // Stop any redundant in-process Host so the SYSTEM service exclusively owns Host networking.
                        CaptureManager.StopAll();
                        HostBridge.StopHost();
                        SleepPreventer.SetEnabled(false);
                    }
                    IsServiceModeActive = true;
                    bool shouldSyncWan = initialSync || !_serviceInitialSyncDone || enteredServiceMode;
                    _serviceInitialSyncDone = true;
                    ApplyServiceStatus(st, syncWanFields: shouldSyncWan);
                }
                else
                {
                    bool leftServiceMode = IsServiceModeActive;
                    IsServiceModeActive = false;
                    if (leftServiceMode)
                    {
                        IsHostRunning = false;
                        ActiveStreamCount = 0;
                        HostLinkBadge = "";
                        _rawCoordStatus = "";
                        CoordStatusText = L10n.T("host.coord_off");
                        RefreshIdentitySnapshot(syncWanFields: false);
                    }
                    StateMutated?.Invoke();
                }
            });
        }
        catch
        {
        }
        finally
        {
            _servicePollInFlight = false;
        }
    }

    private void ApplyServiceStatus(ServiceHostStatusDto st, bool syncWanFields)
    {
        _suppressServicePush = true;
        try
        {
            IsHostRunning = st.IsHostRunning;
            ActiveStreamCount = st.ActiveStreamCount;
            HostPort = st.HostPort > 0 ? st.HostPort : (ushort)39481;
            AutoStartHostOnLaunch = st.AutoStartHost;

            bool recentLocalPinEdit = Environment.TickCount64 - _lastLocalPinEditTickMs < 1500;
            if (!recentLocalPinEdit && !string.IsNullOrEmpty(st.HostPin) && st.HostPin != _hostPin)
            {
                HostPin = st.HostPin;
                OnPropertyChanged(nameof(MaskedHostPin));
            }

            if (!string.IsNullOrEmpty(st.FormattedCode))
                MyFormattedDeviceCode = st.FormattedCode;
            if (!string.IsNullOrEmpty(st.DeviceCode))
                MyRawDeviceCode = st.DeviceCode;
            MyHostTicket = st.HostTicket ?? "";

            if (st.IsHostRunning && !string.IsNullOrEmpty(st.RawCoordStatus))
            {
                _rawCoordStatus = st.RawCoordStatus;
                CoordStatusText = L10n.TranslateCoreMessage(st.RawCoordStatus);
            }
            else if (!st.IsHostRunning)
            {
                _rawCoordStatus = "";
                CoordStatusText = L10n.T("host.coord_off");
            }

            HostLinkBadge = st.HostLinkBadge ?? "";

            var merged = new Dictionary<string, TrustedPeerModel>();
            foreach (var p in st.TrustedPeers)
                merged[p.DeviceId] = p;
            foreach (var s in _sessions.Values)
            {
                var sSnap = s.Bridge.GetIdentitySnapshot();
                if (sSnap == null) continue;
                foreach (var p in sSnap.TrustedPeers)
                {
                    if (!merged.TryGetValue(p.DeviceId, out var ex) || p.LastConnectedMs >= ex.LastConnectedMs)
                        merged[p.DeviceId] = p;
                }
            }

            var sortedTrusted = merged.Values.OrderByDescending(p => p.LastConnectedMs).ToList();
            TrustedPeers.Clear();
            foreach (var tp in sortedTrusted)
                TrustedPeers.Add(tp);
            DeviceBook.SyncFromTrustedPeers(sortedTrusted);

            if (syncWanFields && st.WanConfig != null)
                ApplyWanFields(st.WanConfig);

            if (st.RecentLogs is { Count: > 0 })
            {
                foreach (var log in st.RecentLogs)
                {
                    if (log.Id <= _lastServiceLogId) continue;
                    _lastServiceLogId = log.Id;
                    var level = Enum.IsDefined(typeof(OpenUULogLevel), log.Level)
                        ? (OpenUULogLevel)log.Level
                        : OpenUULogLevel.Info;
                    LogEntries.Add(new OpenUULogEntry(log.Id + 1_000_000_000UL, level, $"SVC/{log.Category}", log.Formatted));
                    while (LogEntries.Count > 400)
                        LogEntries.RemoveAt(0);
                }
            }

            StateMutated?.Invoke();
        }
        finally
        {
            _suppressServicePush = false;
        }
    }

    public async Task InstallAndEnableWindowsServiceAsync()
    {
        if (IsServiceBusy) return;
        if (!IsRunningAsAdministrator)
        {
            RelaunchAsAdministrator();
            return;
        }

        IsServiceBusy = true;
        StatusLog = L10n.T("svc.log_installing");
        StateMutated?.Invoke();
        try
        {
            // Free UDP port 39481 before starting OpenUUService so the SYSTEM worker binds cleanly.
            if (!IsServiceModeActive && IsHostRunning)
                StopHostService();

            string userDir = !string.IsNullOrWhiteSpace(_customConfigDir)
                ? _customConfigDir.Trim()
                : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "OpenUU");

            // Pre-seed ProgramData with the user's current identity & Host settings before starting SCM service.
            OpenUUServiceConstants.MigrateUserConfigToProgramDataIfNeeded(userDir);
            var seededCfg = ServiceHostConfigStore.Load(OpenUUServiceConstants.ServiceHostConfigPath);
            seededCfg.AutoStartHost = _prefs.AutoStartHostOnLaunch ?? true;
            seededCfg.HostPort = _hostPort;
            if (!string.IsNullOrWhiteSpace(_hostPin)) seededCfg.HostPin = _hostPin.Trim();
            seededCfg.TargetFps = _targetFps;
            seededCfg.DynamicResolutionBoost = _dynamicResolutionBoost;
            seededCfg.RemoteAudioEnabled = _remoteAudioEnabled;
            seededCfg.MuteHostAudioDuringRemote = _muteHostAudioDuringRemote;
            seededCfg.ClipboardSyncEnabled = _clipboardSyncEnabled;
            seededCfg.NotificationSyncEnabled = _notificationSyncEnabled;
            seededCfg.SilentClickMode = _silentClickMode;
            seededCfg.HoverCursorSync = _hoverCursorSync;
            seededCfg.PreventDisplaySleep = _preventDisplaySleep;
            seededCfg.AppLanguage = L10n.Selection.ToCode();
            seededCfg.WanConfig = CurrentWanConfigModel();
            ServiceHostConfigStore.Save(OpenUUServiceConstants.ServiceHostConfigPath, seededCfg);

            string? err = null;
            bool ok = await Task.Run(() =>
                WindowsServiceManager.InstallOrUpdateAndStart(Environment.ProcessPath, userDir, out err)
            ).ConfigureAwait(true);

            if (!ok)
            {
                StatusLog = L10n.F("svc.log_install_fail", err ?? "Unknown");
                OpenUULogger.Shared.Error("SERVICE", $"InstallAndEnableWindowsService failed: {err}");
                return;
            }

            await WaitForServicePipeReadyAsync(5500).ConfigureAwait(true);
            _cachedUserStartupEnabled = false;
            _userStartupChecked = true;
            StatusLog = L10n.T("svc.log_installed");
            OpenUULogger.Shared.Info("SERVICE", "OpenUUService installed and running.");
        }
        finally
        {
            IsServiceBusy = false;
            StateMutated?.Invoke();
        }
    }

    public async Task StartWindowsServiceAsync()
    {
        if (IsServiceBusy) return;
        if (!IsRunningAsAdministrator)
        {
            RelaunchAsAdministrator();
            return;
        }

        IsServiceBusy = true;
        StatusLog = L10n.T("svc.log_starting");
        StateMutated?.Invoke();
        try
        {
            if (!IsServiceModeActive && IsHostRunning)
                StopHostService();

            string? err = null;
            bool ok = await Task.Run(() => WindowsServiceManager.StartExistingService(out err)).ConfigureAwait(true);
            if (!ok)
            {
                StatusLog = L10n.F("svc.log_start_fail", err ?? "Unknown");
                return;
            }
            await WaitForServicePipeReadyAsync(5500).ConfigureAwait(true);
            StatusLog = L10n.T("svc.log_started");
        }
        finally
        {
            IsServiceBusy = false;
            StateMutated?.Invoke();
        }
    }

    public async Task RestartWindowsServiceAsync()
    {
        if (IsServiceBusy) return;
        if (!IsRunningAsAdministrator)
        {
            RelaunchAsAdministrator();
            return;
        }

        IsServiceBusy = true;
        StatusLog = L10n.T("svc.log_restarting");
        StateMutated?.Invoke();
        try
        {
            string? err = null;
            bool ok = await Task.Run(() => WindowsServiceManager.RestartService(out err)).ConfigureAwait(true);
            if (!ok)
            {
                StatusLog = L10n.F("svc.log_start_fail", err ?? "Unknown");
                return;
            }
            _lastServiceLogId = 0;
            await WaitForServicePipeReadyAsync(5500).ConfigureAwait(true);
            StatusLog = L10n.T("svc.log_restarted");
        }
        finally
        {
            IsServiceBusy = false;
            StateMutated?.Invoke();
        }
    }

    public async Task UninstallWindowsServiceAsync()
    {
        if (IsServiceBusy) return;
        if (!IsRunningAsAdministrator)
        {
            RelaunchAsAdministrator();
            return;
        }

        IsServiceBusy = true;
        StatusLog = L10n.T("svc.log_uninstalling");
        StateMutated?.Invoke();
        try
        {
            string? err = null;
            bool ok = await Task.Run(() => WindowsServiceManager.UninstallService(out err)).ConfigureAwait(true);
            if (!ok)
            {
                StatusLog = L10n.F("svc.log_uninstall_fail", err ?? "Unknown");
                return;
            }
            IsServiceInstalled = false;
            IsServiceRunning = false;
            IsServiceModeActive = false;
            IsHostRunning = false;
            ActiveStreamCount = 0;
            HostLinkBadge = "";
            _rawCoordStatus = "";
            CoordStatusText = L10n.T("host.coord_off");
            _serviceInitialSyncDone = false;
            _userStartupChecked = false;
            LaunchAtStartup = await Task.Run(WindowsServiceManager.IsUserStartupEnabled).ConfigureAwait(true);
            _cachedUserStartupEnabled = LaunchAtStartup;
            _userStartupChecked = true;
            RefreshIdentitySnapshot(syncWanFields: false);
            StatusLog = L10n.T("svc.log_uninstalled");
        }
        finally
        {
            IsServiceBusy = false;
            StateMutated?.Invoke();
        }
    }

    public async Task SetLaunchAtStartupAsync(bool enabled)
    {
        if (IsServiceBusy) return;
        IsServiceBusy = true;
        StateMutated?.Invoke();
        try
        {
            string? err = null;
            bool ok;
            if (IsServiceInstalled)
            {
                if (!IsRunningAsAdministrator)
                {
                    RelaunchAsAdministrator();
                    return;
                }
                ok = await Task.Run(() => WindowsServiceManager.SetServiceAutoStart(enabled, out err)).ConfigureAwait(true);
                if (ok)
                {
                    LaunchAtStartup = enabled;
                    _cachedUserStartupEnabled = false;
                    _userStartupChecked = true;
                }
            }
            else
            {
                bool isAdmin = IsRunningAsAdministrator;
                ok = await Task.Run(() =>
                    WindowsServiceManager.SetUserStartupEnabled(enabled, Environment.ProcessPath, isAdmin, out err)
                ).ConfigureAwait(true);
                if (ok)
                {
                    LaunchAtStartup = enabled;
                    _cachedUserStartupEnabled = enabled;
                    _userStartupChecked = true;
                }
            }

            if (ok)
            {
                StatusLog = enabled ? L10n.T("svc.log_autostart_on") : L10n.T("svc.log_autostart_off");
            }
            else
            {
                StatusLog = L10n.F("svc.log_autostart_fail", err ?? "Unknown");
            }
        }
        finally
        {
            IsServiceBusy = false;
            StateMutated?.Invoke();
        }
    }

    private async Task WaitForServicePipeReadyAsync(int maxWaitMs)
    {
        var sw = Stopwatch.StartNew();
        while (sw.ElapsedMilliseconds < maxWaitMs)
        {
            await RefreshServiceStateAsync(initialSync: true).ConfigureAwait(true);
            if (IsServiceModeActive)
                return;
            await Task.Delay(300).ConfigureAwait(true);
        }
        await RefreshServiceStateAsync(initialSync: true).ConfigureAwait(true);
    }

    private readonly SemaphoreSlim _appListPushGate = new(1, 1);

    private void PushHostAppListToClient() => PushHostAppListToClient(includeInstalled: false);

    private void PushHostAppListToClient(bool includeInstalled)
    {
        _ = Task.Run(async () =>
        {
            await _appListPushGate.WaitAsync().ConfigureAwait(false);
            try
            {
                var apps = WindowCatalog.BuildHostAppSummaries(includeInstalled, MobileViewport);
                HostBridge.SendAppList(apps);
                OpenUULogger.Shared.Info("HOST", $"sent app list count={apps.Count} admin={IsRunningAsAdministrator}");

                System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
                {
                    NotificationMonitor.UpdateWatchedApps(
                        apps.Where(a => a.BundleId != MultiWindowCaptureManager.FullDesktopBundleId)
                            .Select(a => (a.BundleId, a.Name))
                    );
                });
            }
            catch (Exception ex)
            {
                string detail = string.IsNullOrWhiteSpace(ex.Message)
                    ? ex.GetType().FullName ?? "UnknownError"
                    : $"{ex.GetType().Name}: {ex.Message}";
                OpenUULogger.Shared.Error("HOST", $"PushHostAppListToClient failed: {ex}");
                System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
                {
                    StatusLog = L10n.F("state.host_applist_fail", detail);
                });
            }
            finally
            {
                _appListPushGate.Release();
            }
        });
    }

    private void EnqueueClipboardFile(string filePath)
    {
        const uint key = 0;
        if (!_pendingDroppedFiles.TryGetValue(key, out var list))
        {
            list = new List<string>();
            _pendingDroppedFiles[key] = list;
        }
        list.Add(filePath);

        if (_pendingDropCts.Remove(key, out var old)) old.Cancel();
        var cts = new CancellationTokenSource();
        _pendingDropCts[key] = cts;
        var ct = cts.Token;

        _ = Task.Run(async () =>
        {
            try
            {
                await Task.Delay(140, ct);
                System.Windows.Application.Current?.Dispatcher.Invoke(() =>
                {
                    _pendingDropCts.Remove(key);
                    if (_pendingDroppedFiles.Remove(key, out var files) && files.Count > 0)
                        ClipboardSync.ApplyRemoteClipboardFiles(files);
                });
            }
            catch
            {
            }
        }, ct);
    }

    private void EnqueueDroppedFileForPaste(uint windowId, string filePath)
    {
        if (!_pendingDroppedFiles.TryGetValue(windowId, out var list))
        {
            list = new List<string>();
            _pendingDroppedFiles[windowId] = list;
        }
        list.Add(filePath);

        if (_pendingDropCts.Remove(windowId, out var old)) old.Cancel();
        var cts = new CancellationTokenSource();
        _pendingDropCts[windowId] = cts;
        var ct = cts.Token;

        _ = Task.Run(async () =>
        {
            try
            {
                await Task.Delay(140, ct);
                System.Windows.Application.Current?.Dispatcher.Invoke(() =>
                {
                    _pendingDropCts.Remove(windowId);
                    if (!_pendingDroppedFiles.Remove(windowId, out var files) || files.Count == 0)
                        return;

                    ClipboardSync.ApplyRemoteClipboardFiles(files, forceWriteForDropPaste: true);
                    InputInjector.PasteDroppedFiles(windowId, files);
                    StatusLog = L10n.F("state.host_pasted_drops", files.Count);
                });
            }
            catch
            {
            }
        }, ct);
    }

    // ========================================================================
    // Clipboard Helpers & Diagnostics
    // ========================================================================

    public void CopyTextWithoutSyncEcho(string text, string statusMessage)
    {
        try
        {
            System.Windows.Forms.Clipboard.SetText(text, System.Windows.Forms.TextDataFormat.UnicodeText);
            ClipboardSync.IgnoreCurrentClipboardChange();
            StatusLog = statusMessage;
        }
        catch
        {
        }
    }

    public void CopyMyDeviceCode()
        => CopyTextWithoutSyncEcho(MyFormattedDeviceCode, L10n.F("state.copied_code", MyFormattedDeviceCode));

    public void CopyInvitationBundle()
    {
        string invite = L10n.F("state.invite_text", MyFormattedDeviceCode, HostPin);
        CopyTextWithoutSyncEcho(invite, L10n.T("state.copied_invite"));
    }

    public void CopyMyHostTicket()
    {
        RefreshIdentitySnapshot();
        if (string.IsNullOrEmpty(MyHostTicket))
        {
            StatusLog = L10n.T("state.ticket_need_host");
            return;
        }
        CopyTextWithoutSyncEcho(MyHostTicket, L10n.T("state.copied_ticket"));
    }

    public void CopyDiagnosticLogs()
    {
        string connDesc = string.Join(",", ConnectedSessions.Select(s => $"{s.Alias}({s.OpenWindowCount}w)"));
        var roles = new List<string>();
        if (IsHostRunning) roles.Add($"Host(port={HostPort}, streams={ActiveStreamCount})");
        if (!string.IsNullOrEmpty(connDesc)) roles.Add($"MultiClient[{connDesc}]");
        string role = roles.Count > 0 ? string.Join(" + ", roles) : "Idle";
        string caps = $"Admin={IsRunningAsAdministrator}, ServiceInstalled={IsServiceInstalled}, ServiceActive={IsServiceModeActive}, Silent={SilentClickMode}, DynRes={DynamicResolutionBoost}";
        string snap = $"savedDevices={DeviceBook.Devices.Count} activeSessions={ConnectedHostCount} totalWindows={TotalOpenRemoteWindows}";

        string report = OpenUULogger.Shared.BuildDiagnosticReport(
            $"{AppVersion.Display}-windows",
            role,
            CaptureScheme,
            caps,
            snap,
            SelectedLogLevel
        );
        CopyTextWithoutSyncEcho(report, L10n.T("state.copied_logs"));
    }

    public void RevealLogDirectoryInExplorer()
    {
        try
        {
            if (File.Exists(OpenUULogger.Shared.LogFilePath))
            {
                Process.Start(new ProcessStartInfo("explorer.exe", $"/select,\"{OpenUULogger.Shared.LogFilePath}\"")
                {
                    UseShellExecute = true
                });
            }
            else
            {
                Process.Start(new ProcessStartInfo("explorer.exe", $"\"{OpenUULogger.Shared.LogDirectoryPath}\"")
                {
                    UseShellExecute = true
                });
            }
        }
        catch
        {
        }
    }

    public void ClearDiagnosticLogs()
    {
        OpenUULogger.Shared.Clear();
        LogEntries.Clear();
        StatusLog = L10n.T("state.cleared_logs");
    }

    public void RelaunchAsAdministrator()
    {
        string? exe = Environment.ProcessPath;
        if (string.IsNullOrEmpty(exe) || !File.Exists(exe)) return;
        bool wasHostRunning = IsHostRunning;
        try
        {
            var proc = Process.Start(new ProcessStartInfo(exe)
            {
                UseShellExecute = true,
                Verb = "runas",
                Arguments = wasHostRunning ? "--relaunch-admin --autostart-host" : "--relaunch-admin"
            });
            if (proc != null)
            {
                if (System.Windows.Application.Current is OpenUUApplication app)
                    app.ShutdownCleanly();
                else
                    System.Windows.Application.Current?.Shutdown();
            }
        }
        catch
        {
            StatusLog = L10n.T("state.admin_cancelled");
        }
    }

    public void Dispose()
    {
        L10n.LanguageChanged -= OnLanguageChanged;
        try { _pinSyncDebounceCts?.Cancel(); } catch { }
        try { _pinSyncDebounceCts?.Dispose(); } catch { }
        _pinSyncDebounceCts = null;
        _discoveryTimer?.Stop();
        ClipboardSync.Stop();
        NotificationMonitor.Dispose();
        ClientNotificationManager.Dispose();
        CommunityFeed.Dispose();
        CaptureManager.AudioStreamer.Dispose();
        CaptureManager.Dispose();
        InputInjector.Dispose();
        SleepPreventer.Dispose();

        foreach (var s in _sessions.Values)
            s.Dispose();
        _sessions.Clear();

        Tailscale.Dispose();
        HostBridge.Dispose();
        ProbeBridge.Dispose();
        DiagBridge.Dispose();
    }

    // ========================================================================
    // Link Health Diagnostics ("链路检测")
    // ========================================================================

    public string? DiagSelectedDeviceId { get; private set; }
    public string DiagPasswordInput { get; set; } = "";
    public bool DiagRememberPassword { get; set; } = true;
    public bool DiagNeedsPasswordPrompt { get; private set; }
    /// True while any probe is in flight (it may belong to a device other than the selected one).
    public bool DiagIsRunning { get; private set; }
    /// Device whose probe is currently in flight; stage/progress below belong to this device.
    public string? DiagTestingDeviceId { get; private set; }
    public string DiagStageKey { get; private set; } = "";
    public double DiagProgressValue { get; private set; }
    public string DiagOptimizationFeedback { get; private set; } = "";
    private string? _activeDiagSessionId;
    /// Bumped on every start/cancel so callbacks from superseded probes are ignored.
    private int _diagRunToken;

    // Per-device in-memory report cache. Survives tab switches, window close/reopen and device re-selection.
    private readonly Dictionary<string, LinkDiagReportModel> _diagReportsByDeviceId = new();
    private readonly Dictionary<string, VideoStreamTelemetry> _diagTelemetryByDeviceId = new();
    private readonly Dictionary<string, DateTime> _diagCheckedAtByDeviceId = new();

    public IReadOnlyDictionary<string, LinkDiagReportModel> DiagReportsByDeviceId => _diagReportsByDeviceId;
    public IReadOnlyDictionary<string, VideoStreamTelemetry> DiagTelemetryByDeviceId => _diagTelemetryByDeviceId;
    public IReadOnlyDictionary<string, DateTime> DiagCheckedAtByDeviceId => _diagCheckedAtByDeviceId;

    public LinkDiagReportModel? DiagReport =>
        DiagSelectedDeviceId != null && _diagReportsByDeviceId.TryGetValue(DiagSelectedDeviceId, out var r) ? r : null;

    public VideoStreamTelemetry? DiagLiveTelemetrySnapshot =>
        DiagSelectedDeviceId != null && _diagTelemetryByDeviceId.TryGetValue(DiagSelectedDeviceId, out var t) ? t : null;

    public DateTime? DiagLastCheckedAt =>
        DiagSelectedDeviceId != null && _diagCheckedAtByDeviceId.TryGetValue(DiagSelectedDeviceId, out var at) ? at : null;

    /// True only when the in-flight probe targets the device currently shown in the Link Check pane.
    public bool DiagIsRunningForSelected =>
        DiagIsRunning && DiagTestingDeviceId != null && DiagTestingDeviceId == DiagSelectedDeviceId;

    public void SyncHostDiagState()
    {
        HostBridge.UpdateHostDiagState(
            activeStreams: (uint)Math.Max(0, _activeStreamCount),
            targetFps: (uint)Math.Max(15, _targetFps),
            dynamicResEnabled: DynamicResolutionBoost,
            hasScreenPermission: true,
            hasInputPermission: true
        );
    }

    public List<ManagedRemoteDevice> GetSortedDiagnosticDevices()
    {
        return DeviceBook.Devices
            .OrderByDescending(d => GetSession(d.Id)?.IsConnected == true)
            .ThenByDescending(d => DeviceBook.GetPresence(d.Id).IsOnline())
            .ThenByDescending(d => d.IsFavorite)
            .ThenByDescending(d => d.LastConnectedMs)
            .ToList();
    }

    public ManagedRemoteDevice? SelectedDiagnosticDevice =>
        string.IsNullOrEmpty(DiagSelectedDeviceId)
            ? null
            : DeviceBook.Devices.FirstOrDefault(d => d.Id == DiagSelectedDeviceId);

    public bool IsDeviceTrusted(ManagedRemoteDevice device)
    {
        string cleanTarget = DeviceCodeFormatter.SanitizeForUse(device.Target);
        return TrustedPeers.Any(tp =>
            (!string.IsNullOrEmpty(device.RemoteDeviceId) && tp.DeviceId == device.RemoteDeviceId) ||
            (!string.IsNullOrEmpty(device.DeviceCode) && tp.DeviceCode == device.DeviceCode) ||
            (!string.IsNullOrEmpty(cleanTarget) &&
             (tp.DeviceCode == cleanTarget || tp.EndpointId == cleanTarget || tp.DeviceId == cleanTarget)));
    }

    public bool CanDiagnoseWithoutPasswordPrompt(ManagedRemoteDevice device)
    {
        if (GetSession(device.Id)?.IsConnected == true)
            return true;
        if (!string.IsNullOrWhiteSpace(device.SavedPassword))
            return true;
        return IsDeviceTrusted(device);
    }

    /// Opens the Link Check tab focused on <paramref name="device"/>. Never starts a probe; any cached report is shown as-is.
    public void OpenLinkDiagnostics(ManagedRemoteDevice device)
    {
        SelectedTab = SidebarTab.LinkDiagnostics;
        SelectDeviceForDiagnostics(device, autoStart: false);
    }

    public static bool IsDiagPasswordFailure(LinkDiagReportModel report) =>
        !report.Ok &&
        (report.Error.Contains("密码", StringComparison.OrdinalIgnoreCase) ||
         report.Error.Contains("pin", StringComparison.OrdinalIgnoreCase) ||
         report.Error.Contains("password", StringComparison.OrdinalIgnoreCase));

    /// Focuses <paramref name="device"/> in the Link Check pane. Does not cancel an in-flight probe for another
    /// device and does not wipe cached reports, so switching back to an already-tested device shows its last result.
    /// Probes only start from an explicit Start / Retest click (<paramref name="autoStart"/> stays false on all selection paths).
    public void SelectDeviceForDiagnostics(ManagedRemoteDevice device, bool autoStart = false)
    {
        bool changed = DiagSelectedDeviceId != device.Id;
        DiagSelectedDeviceId = device.Id;
        if (changed)
        {
            DiagOptimizationFeedback = "";
            DiagPasswordInput = device.SavedPassword;
        }

        if (DiagIsRunning && DiagTestingDeviceId == device.Id)
        {
            DiagNeedsPasswordPrompt = false;
            StateMutated?.Invoke();
            return;
        }

        bool isLive = GetSession(device.Id)?.IsConnected == true;
        bool cachedPwFailure = _diagReportsByDeviceId.TryGetValue(device.Id, out var cached) && IsDiagPasswordFailure(cached);
        DiagNeedsPasswordPrompt = !CanDiagnoseWithoutPasswordPrompt(device) || (cachedPwFailure && !isLive);

        if (autoStart && !DiagNeedsPasswordPrompt)
        {
            StartLinkDiagnostics();
            return;
        }
        StateMutated?.Invoke();
    }

    private void PurgeDiagnosticsCache(string deviceId)
    {
        if (DiagTestingDeviceId == deviceId)
            CancelLinkDiagnostics(notifyUi: false);
        _diagReportsByDeviceId.Remove(deviceId);
        _diagTelemetryByDeviceId.Remove(deviceId);
        _diagCheckedAtByDeviceId.Remove(deviceId);
        if (DiagSelectedDeviceId == deviceId)
        {
            DiagSelectedDeviceId = null;
            DiagNeedsPasswordPrompt = false;
            DiagPasswordInput = "";
            DiagOptimizationFeedback = "";
        }
    }

    /// Cancels the in-flight probe (explicit Cancel click, or superseded by a new Start). Cached reports are kept.
    public void CancelLinkDiagnostics(bool notifyUi = true)
    {
        unchecked { _diagRunToken++; }
        DiagBridge.CancelDiagnosis();
        if (!string.IsNullOrEmpty(_activeDiagSessionId) && _sessions.TryGetValue(_activeDiagSessionId, out var sess))
            sess.Bridge.CancelDiagnosis();

        _activeDiagSessionId = null;
        DiagIsRunning = false;
        DiagTestingDeviceId = null;
        DiagStageKey = "";
        DiagProgressValue = 0.0;
        if (notifyUi)
            StateMutated?.Invoke();
    }

    private void StoreDiagResult(LinkDiagReportModel report, VideoStreamTelemetry? telemetry, string deviceId)
    {
        _activeDiagSessionId = null;
        DiagIsRunning = false;
        DiagTestingDeviceId = null;
        DiagProgressValue = 1.0;
        _diagReportsByDeviceId[deviceId] = report;
        if (telemetry != null)
            _diagTelemetryByDeviceId[deviceId] = telemetry;
        else
            _diagTelemetryByDeviceId.Remove(deviceId);
        _diagCheckedAtByDeviceId[deviceId] = DateTime.Now;
    }

    public void StartLinkDiagnostics(string? explicitPassword = null)
    {
        var device = SelectedDiagnosticDevice;
        if (device == null) return;

        CancelLinkDiagnostics(notifyUi: false);
        DiagOptimizationFeedback = "";
        int runToken = _diagRunToken;

        var sess = GetSession(device.Id);
        if (sess is { IsConnected: true })
        {
            DiagNeedsPasswordPrompt = false;
            DiagIsRunning = true;
            DiagTestingDeviceId = device.Id;
            DiagStageKey = "stage:latency";
            DiagProgressValue = 0.35;
            var startSnap = sess.PrimaryVideoTelemetry;
            _activeDiagSessionId = sess.Id;
            string targetId = device.Id;

            bool started = sess.Bridge.DiagnoseActiveSession(
                onProgress: step =>
                {
                    System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
                    {
                        if (_diagRunToken != runToken || !DiagIsRunning) return;
                        UpdateDiagStage(step);
                        StateMutated?.Invoke();
                    });
                },
                onResult: report =>
                {
                    System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
                    {
                        // Store even if the user switched tabs/devices meanwhile; only a Cancel/new Start supersedes it.
                        if (_diagRunToken != runToken) return;
                        StoreDiagResult(report, sess.PrimaryVideoTelemetry ?? startSnap, targetId);
                        StateMutated?.Invoke();
                    });
                }
            );

            if (!started)
            {
                DiagIsRunning = false;
                DiagTestingDeviceId = null;
                _activeDiagSessionId = null;
            }
            StateMutated?.Invoke();
            return;
        }

        string typed = (explicitPassword ?? DiagPasswordInput).Trim();
        string saved = device.SavedPassword.Trim();
        string effectivePin = !string.IsNullOrEmpty(typed) ? typed : saved;

        if (string.IsNullOrEmpty(effectivePin) && !IsDeviceTrusted(device))
        {
            DiagNeedsPasswordPrompt = true;
            StateMutated?.Invoke();
            return;
        }

        if (!string.IsNullOrEmpty(typed) && DiagRememberPassword && typed != device.SavedPassword)
        {
            DeviceBook.AddOrUpdateDevice(
                id: device.Id,
                alias: device.Alias,
                target: DeviceCodeFormatter.SanitizeForUse(device.Target),
                port: device.Port,
                savedPassword: typed,
                groupTag: device.GroupTag,
                isFavorite: device.IsFavorite,
                notes: device.Notes
            );
        }

        DiagNeedsPasswordPrompt = false;
        DiagIsRunning = true;
        DiagTestingDeviceId = device.Id;
        DiagStageKey = "stage:handshake";
        DiagProgressValue = 0.15;
        DiagBridge.SetWanConfig(CurrentWanConfigModel());

        string cleanTarget = DeviceCodeFormatter.SanitizeForUse(device.Target);
        string devId = device.Id;
        bool okStart = DiagBridge.DiagnoseTarget(
            target: cleanTarget,
            defaultPort: device.Port,
            pin: effectivePin,
            onProgress: step =>
            {
                System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
                {
                    if (_diagRunToken != runToken || !DiagIsRunning) return;
                    UpdateDiagStage(step);
                    StateMutated?.Invoke();
                });
            },
            onResult: report =>
            {
                System.Windows.Application.Current?.Dispatcher.BeginInvoke(() =>
                {
                    if (_diagRunToken != runToken) return;
                    StoreDiagResult(report, null, devId);
                    if (DiagSelectedDeviceId == devId && IsDiagPasswordFailure(report))
                        DiagNeedsPasswordPrompt = true;
                    StateMutated?.Invoke();
                });
            }
        );

        if (!okStart)
        {
            DiagIsRunning = false;
            DiagTestingDeviceId = null;
        }

        StateMutated?.Invoke();
    }

    private void UpdateDiagStage(string rawStep)
    {
        DiagStageKey = rawStep;
        DiagProgressValue = rawStep switch
        {
            "stage:handshake" => 0.20,
            "stage:path" => 0.38,
            "stage:latency" => 0.58,
            "stage:bandwidth" => 0.82,
            "stage:summary" => 0.94,
            _ => DiagProgressValue
        };
    }

    public void ApplyDiagQualityOptimization(uint mode, bool preferHevc = true)
    {
        var device = SelectedDiagnosticDevice;
        if (device == null) return;
        var sess = EnsureSession(device);
        sess.ApplyStreamQuality(mode, preferHevc);
        string modeLabel = mode switch
        {
            1 => L10n.T("diag.preset_high_name"),
            StreamQualityModes.Locked => L10n.T("quality.locked"),
            3 => L10n.T("diag.preset_smooth_name"),
            2 => L10n.T("diag.preset_balanced_name"),
            _ => L10n.T("diag.preset_auto_name")
        };
        DiagOptimizationFeedback = sess.IsConnected
            ? L10n.F("diag.opt_applied_live", modeLabel)
            : L10n.F("diag.opt_saved_next", modeLabel);
        StatusLog = DiagOptimizationFeedback;
        StateMutated?.Invoke();
    }
}
