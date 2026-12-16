using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Windows.Threading;

namespace OpenUU.Shared;

public static class AppVersion
{
    public const string Fallback = "1.12.1";
    /// Non-empty prerelease suffix (e.g. "exp.1") marks a Beta build and shows the BETA tag.
    /// Leave empty ("") on stable releases.
    public const string PrereleaseTag = "";

    public static string Current
    {
        get
        {
            var v = typeof(AppVersion).Assembly.GetName().Version;
            if (v != null && (v.Major > 0 || v.Minor > 0 || v.Build > 0))
                return $"{v.Major}.{v.Minor}.{Math.Max(0, v.Build)}";
            return Fallback;
        }
    }

    public static bool IsBeta => !string.IsNullOrEmpty(PrereleaseTag) || Current.Contains('-');

    public static string FullSemVer =>
        (Current.Contains('-') || string.IsNullOrEmpty(PrereleaseTag)) ? Current : $"{Current}-{PrereleaseTag}";

    public static string Display => $"v{FullSemVer}";

    public static (int Major, int Minor, int Patch)? ParseSemVer(string? raw)
    {
        var full = ParseSemVerFull(raw);
        return full?.Core;
    }

    private static ((int Major, int Minor, int Patch) Core, string[] Pre)? ParseSemVerFull(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw)) return null;
        string clean = raw.Trim().TrimStart('v', 'V');
        int plusIdx = clean.IndexOf('+');
        if (plusIdx >= 0) clean = clean[..plusIdx];
        int dashIdx = clean.IndexOf('-');
        string coreStr = dashIdx >= 0 ? clean[..dashIdx] : clean;
        string[] pre = dashIdx >= 0
            ? clean[(dashIdx + 1)..].Split('.', StringSplitOptions.RemoveEmptyEntries)
            : Array.Empty<string>();
        var parts = coreStr.Split('.');
        if (parts.Length == 0 || !int.TryParse(parts[0], out int maj)) return null;
        int min = parts.Length > 1 && int.TryParse(parts[1], out int m) ? m : 0;
        int pat = parts.Length > 2 && int.TryParse(parts[2], out int p) ? p : 0;
        return ((maj, min, pat), pre);
    }

    public static int? CompareSemVer(string? aRaw, string? bRaw)
    {
        var a = ParseSemVerFull(aRaw);
        var b = ParseSemVerFull(bRaw);
        if (a == null || b == null) return null;
        if (a.Value.Core.Major != b.Value.Core.Major) return a.Value.Core.Major.CompareTo(b.Value.Core.Major);
        if (a.Value.Core.Minor != b.Value.Core.Minor) return a.Value.Core.Minor.CompareTo(b.Value.Core.Minor);
        if (a.Value.Core.Patch != b.Value.Core.Patch) return a.Value.Core.Patch.CompareTo(b.Value.Core.Patch);
        var ap = a.Value.Pre;
        var bp = b.Value.Pre;
        if (ap.Length == 0 && bp.Length == 0) return 0;
        if (ap.Length == 0) return 1;
        if (bp.Length == 0) return -1;
        int n = Math.Max(ap.Length, bp.Length);
        for (int i = 0; i < n; i++)
        {
            if (i >= ap.Length) return -1;
            if (i >= bp.Length) return 1;
            string ai = ap[i], bi = bp[i];
            if (ai == bi) continue;
            bool aNum = long.TryParse(ai, out long an);
            bool bNum = long.TryParse(bi, out long bn);
            if (aNum && bNum) return an.CompareTo(bn);
            if (aNum) return -1;
            if (bNum) return 1;
            return string.CompareOrdinal(ai, bi);
        }
        return 0;
    }

    public static bool IsNewer(string current, string latest)
    {
        return (CompareSemVer(latest, current) ?? 0) > 0;
    }
}

public enum UpdateChannel
{
    Stable = 0,
    Beta = 1
}

public static class UpdateChannelExtensions
{
    public static string GetLabel(this UpdateChannel c) => c switch
    {
        UpdateChannel.Beta => L10n.T("upd.channel.beta"),
        _ => L10n.T("upd.channel.stable")
    };

    public static string ToCode(this UpdateChannel c) => c switch
    {
        UpdateChannel.Beta => "beta",
        _ => "stable"
    };

    public static UpdateChannel FromCode(string? raw) => (raw ?? "").Trim().ToLowerInvariant() switch
    {
        "beta" or "prerelease" or "pre" or "exp" or "experimental" => UpdateChannel.Beta,
        _ => UpdateChannel.Stable
    };
}

public enum UpdateCheckPolicy
{
    LaunchAndDaily = 0,
    DailyOnly = 1,
    ManualOnly = 2
}

public static class UpdateCheckPolicyExtensions
{
    public static string GetLabel(this UpdateCheckPolicy p) => p switch
    {
        UpdateCheckPolicy.LaunchAndDaily => L10n.T("upd.policy.launch_daily"),
        UpdateCheckPolicy.DailyOnly => L10n.T("upd.policy.daily"),
        UpdateCheckPolicy.ManualOnly => L10n.T("upd.policy.manual"),
        _ => L10n.T("upd.policy.launch_daily")
    };

    public static string ToCode(this UpdateCheckPolicy p) => p switch
    {
        UpdateCheckPolicy.DailyOnly => "daily",
        UpdateCheckPolicy.ManualOnly => "manual",
        _ => "launch_and_daily"
    };

    public static UpdateCheckPolicy FromCode(string? raw) => (raw ?? "").Trim().ToLowerInvariant() switch
    {
        "daily" => UpdateCheckPolicy.DailyOnly,
        "manual" => UpdateCheckPolicy.ManualOnly,
        _ => UpdateCheckPolicy.LaunchAndDaily
    };
}

public sealed class DownloadMirror
{
    [JsonPropertyName("id")]
    public string Id { get; set; } = "";

    [JsonPropertyName("label")]
    public string Label { get; set; } = "";

    [JsonPropertyName("url")]
    public string Url { get; set; } = "";
}

public enum MirrorProbeStatus
{
    Testing,
    Measured,
    /// <summary>Still running when a faster mirror answered, so the race was stopped.</summary>
    Outpaced,
    Unreachable
}

public enum MirrorTestPhase
{
    Idle,
    Testing,
    Selected,
    /// <summary>Every probe failed; downloads go through mirrors in default order.</summary>
    Untested,
    /// <summary>The selected mirror failed mid-download and a backup took over.</summary>
    Fallback
}

public sealed record MirrorProbeState(string Id, string Label, MirrorProbeStatus Status, long Ms = 0, double Mbps = 0);

/// <summary>Immutable snapshot of the pre-download mirror race; replaced wholesale so PropertyChanged fires.</summary>
public sealed record MirrorSpeedTestState(MirrorTestPhase Phase, IReadOnlyList<MirrorProbeState> Probes, string? ActiveId)
{
    public static readonly MirrorSpeedTestState Empty = new(MirrorTestPhase.Idle, Array.Empty<MirrorProbeState>(), null);

    public MirrorProbeState? Active => Probes.FirstOrDefault(p => p.Id == ActiveId);

    public MirrorSpeedTestState With(string id, MirrorProbeStatus status, long ms = 0, double mbps = 0) =>
        this with { Probes = Probes.Select(p => p.Id == id ? p with { Status = status, Ms = ms, Mbps = mbps } : p).ToList() };
}

public sealed class ReleaseUpdateInfo
{
    public bool HasUpdate { get; init; }
    public bool IsPrerelease { get; init; }
    public string CurrentVersion { get; init; } = AppVersion.Current;
    public string LatestVersion { get; init; } = "";
    public string TagName { get; init; } = "";
    public string Title { get; init; } = "";
    public string ReleaseNotes { get; init; } = "";
    public string PublishedAt { get; init; } = "";
    public string HtmlUrl { get; init; } = AppUpdater.GithubReleasesPage;
    public string AssetName { get; init; } = "";
    public string DownloadUrl { get; init; } = "";
    public List<DownloadMirror> DownloadMirrors { get; init; } = new();
    public long AssetSizeBytes { get; init; }
    public string AssetSha256 { get; init; } = "";

    public string FormattedSize => AssetSizeBytes > 0
        ? $"{AssetSizeBytes / 1048576.0:F1} MB"
        : "";

    public string FormattedDate => PublishedAt.Length >= 10
        ? PublishedAt[..10]
        : PublishedAt;
}

internal sealed class GithubReleaseDto
{
    [JsonPropertyName("tag_name")]
    public string? TagName { get; set; }

    [JsonPropertyName("name")]
    public string? Name { get; set; }

    [JsonPropertyName("body")]
    public string? Body { get; set; }

    [JsonPropertyName("html_url")]
    public string? HtmlUrl { get; set; }

    [JsonPropertyName("published_at")]
    public string? PublishedAt { get; set; }

    [JsonPropertyName("draft")]
    public bool Draft { get; set; }

    [JsonPropertyName("prerelease")]
    public bool Prerelease { get; set; }

    [JsonPropertyName("assets")]
    public List<GithubAssetDto>? Assets { get; set; }
}

internal sealed class GithubAssetDto
{
    [JsonPropertyName("name")]
    public string? Name { get; set; }

    [JsonPropertyName("size")]
    public long Size { get; set; }

    [JsonPropertyName("browser_download_url")]
    public string? BrowserDownloadUrl { get; set; }

    [JsonPropertyName("download_urls")]
    public List<DownloadMirror>? DownloadUrls { get; set; }

    [JsonPropertyName("digest")]
    public string? Digest { get; set; }
}

public sealed class AppUpdater : ObservableBase
{
    public const string GithubLatestApi = "https://api.github.com/repos/onekb/OpenUU/releases/latest";
    public const string GithubReleasesListApi = "https://api.github.com/repos/onekb/OpenUU/releases?per_page=15";
    public const string GithubReleasesPage = "https://github.com/onekb/OpenUU/releases/latest";

    private static readonly HttpClient SharedHttp = new()
    {
        Timeout = TimeSpan.FromMinutes(10)
    };

    private UpdateCheckPolicy _policy = UpdateCheckPolicy.LaunchAndDaily;
    public UpdateCheckPolicy Policy
    {
        get => _policy;
        set
        {
            if (SetField(ref _policy, value))
                OnPrefsChanged?.Invoke();
        }
    }

    private UpdateChannel _channel = UpdateChannel.Stable;
    public UpdateChannel Channel
    {
        get => _channel;
        set
        {
            if (SetField(ref _channel, value))
            {
                ReleaseInfo = null;
                _lastCheckError = null;
                RefreshStatusFromPrefs();
                OnPrefsChanged?.Invoke();
            }
        }
    }

    public long LastCheckEpochSeconds { get; set; }
    public string SkippedVersion { get; set; } = "";

    private bool _isChecking;
    public bool IsChecking
    {
        get => _isChecking;
        private set => SetField(ref _isChecking, value);
    }

    private ReleaseUpdateInfo? _releaseInfo;
    public ReleaseUpdateInfo? ReleaseInfo
    {
        get => _releaseInfo;
        private set
        {
            if (SetField(ref _releaseInfo, value))
                OnPropertyChanged(nameof(HasAvailableUpdate));
        }
    }

    public bool HasAvailableUpdate => ReleaseInfo?.HasUpdate == true;

    private string _statusSummary = L10n.F("upd.status.current", AppVersion.Display);
    private string? _lastCheckError;
    public string StatusSummary
    {
        get => _statusSummary;
        private set => SetField(ref _statusSummary, value);
    }

    private bool _isInstalling;
    public bool IsInstalling
    {
        get => _isInstalling;
        private set => SetField(ref _isInstalling, value);
    }

    private double _downloadProgressPct;
    public double DownloadProgressPct
    {
        get => _downloadProgressPct;
        private set => SetField(ref _downloadProgressPct, value);
    }

    private string _installStatusText = "";
    public string InstallStatusText
    {
        get => _installStatusText;
        private set => SetField(ref _installStatusText, value);
    }

    private string _installErrorText = "";
    public string InstallErrorText
    {
        get => _installErrorText;
        private set => SetField(ref _installErrorText, value);
    }

    private MirrorSpeedTestState _mirrorTest = MirrorSpeedTestState.Empty;
    public MirrorSpeedTestState MirrorTest
    {
        get => _mirrorTest;
        private set => SetField(ref _mirrorTest, value);
    }

    public Func<string>? CoordUrlProvider { get; set; }
    public Action? OnPrefsChanged { get; set; }
    public Action<string>? OnLog { get; set; }
    public Action<bool>? OnShowUpdateDialogRequested { get; set; }
    public Action? OnRequestShutdownForUpdate { get; set; }

    private DispatcherTimer? _dailyTimer;
    private CancellationTokenSource? _downloadCts;

    public void RefreshStatusFromPrefs()
    {
        if (IsChecking)
        {
            StatusSummary = L10n.T("upd.status.checking");
            return;
        }
        if (ReleaseInfo != null)
        {
            StatusSummary = ReleaseInfo.HasUpdate
                ? L10n.F("upd.status.found", ReleaseInfo.TagName, AppVersion.Display)
                : L10n.F("upd.status.latest", AppVersion.Display);
            return;
        }
        if (!string.IsNullOrEmpty(_lastCheckError))
        {
            StatusSummary = L10n.F("upd.status.failed", _lastCheckError);
            return;
        }
        if (LastCheckEpochSeconds > 0)
        {
            var dt = DateTimeOffset.FromUnixTimeSeconds(LastCheckEpochSeconds).ToLocalTime();
            StatusSummary = L10n.F("upd.status.last_checked", $"{dt:MM-dd HH:mm}");
        }
        else
        {
            StatusSummary = L10n.F("upd.status.current", AppVersion.Display);
        }
    }

    public void StartScheduledChecks()
    {
        _dailyTimer?.Stop();
        _dailyTimer = new DispatcherTimer
        {
            Interval = TimeSpan.FromHours(6)
        };
        _dailyTimer.Tick += async (_, _) => await RunScheduledCheckIfDueAsync(isLaunch: false);
        _dailyTimer.Start();

        _ = Task.Run(async () =>
        {
            await Task.Delay(2200);
            System.Windows.Application.Current?.Dispatcher.InvokeAsync(async () =>
            {
                await RunScheduledCheckIfDueAsync(isLaunch: true);
            });
        });
    }

    private async Task RunScheduledCheckIfDueAsync(bool isLaunch)
    {
        switch (Policy)
        {
            case UpdateCheckPolicy.ManualOnly:
                return;
            case UpdateCheckPolicy.LaunchAndDaily:
                if (isLaunch || IsDailyCheckDue())
                    await CheckForUpdatesAsync(manual: false);
                break;
            case UpdateCheckPolicy.DailyOnly:
                if (IsDailyCheckDue())
                    await CheckForUpdatesAsync(manual: false);
                break;
        }
    }

    private bool IsDailyCheckDue()
    {
        if (LastCheckEpochSeconds <= 0) return true;
        long now = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        return (now - LastCheckEpochSeconds) >= 24 * 3600;
    }

    public void SkipCurrentAvailableVersion()
    {
        if (ReleaseInfo == null || string.IsNullOrEmpty(ReleaseInfo.LatestVersion)) return;
        SkippedVersion = ReleaseInfo.LatestVersion;
        OnPrefsChanged?.Invoke();
        OnLog?.Invoke(L10n.F("upd.log.skipped", SkippedVersion));
    }

    public async Task CheckForUpdatesAsync(bool manual, bool suppressDialog = false)
    {
        if (IsChecking) return;
        IsChecking = true;
        _lastCheckError = null;
        if (manual)
        {
            InstallErrorText = "";
            StatusSummary = L10n.T("upd.status.checking");
        }

        try
        {
            var activeChannel = Channel;
            string coordBase = (CoordUrlProvider?.Invoke() ?? "https://openuu.1kb.ren").Trim().TrimEnd('/');
            var endpoints = new List<(string Url, bool IsList)>();
            if (!string.IsNullOrEmpty(coordBase))
            {
                string suffix = activeChannel == UpdateChannel.Beta ? "?channel=beta" : "";
                endpoints.Add(($"{coordBase}/v1/latest-release{suffix}", false));
            }
            endpoints.Add(activeChannel == UpdateChannel.Beta
                ? (GithubReleasesListApi, true)
                : (GithubLatestApi, false));

            string lastErr = L10n.T("upd.err.unreachable");
            foreach (var (url, isList) in endpoints)
            {
                try
                {
                    using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(7));
                    using var req = new HttpRequestMessage(HttpMethod.Get, url);
                    req.Headers.TryAddWithoutValidation("Accept", "application/vnd.github+json");
                    req.Headers.TryAddWithoutValidation("User-Agent", $"OpenUU-Windows/{AppVersion.Current}");

                    using var resp = await SharedHttp.SendAsync(req, HttpCompletionOption.ResponseContentRead, cts.Token);
                    if (!resp.IsSuccessStatusCode)
                    {
                        lastErr = $"HTTP {(int)resp.StatusCode}";
                        continue;
                    }

                    string json = await resp.Content.ReadAsStringAsync(cts.Token);
                    GithubReleaseDto? dto;
                    if (isList)
                    {
                        var list = JsonSerializer.Deserialize<List<GithubReleaseDto>>(json);
                        dto = SelectBestRelease(list, activeChannel);
                    }
                    else
                    {
                        var single = JsonSerializer.Deserialize<GithubReleaseDto>(json);
                        dto = (single != null && !single.Draft) ? single : null;
                    }
                    if (dto == null || string.IsNullOrWhiteSpace(dto.TagName))
                        continue;

                    string rawTag = dto.TagName.Trim();
                    string curVer = AppVersion.FullSemVer;
                    string latestClean = rawTag.TrimStart('v', 'V');
                    bool newer = AppVersion.IsNewer(curVer, rawTag);
                    bool isPre = dto.Prerelease || rawTag.Contains('-');

                    var asset = PickWindowsAsset(dto.Assets);
                    string sha = (asset?.Digest ?? "")
                        .Replace("sha256:", "", StringComparison.OrdinalIgnoreCase)
                        .Trim()
                        .ToLowerInvariant();

                    string primaryUrl = asset?.BrowserDownloadUrl ?? "";
                    var mirrors = (asset?.DownloadUrls ?? new List<DownloadMirror>())
                        .Where(m => m != null && !string.IsNullOrWhiteSpace(m.Url))
                        .ToList();
                    if (mirrors.Count == 0 && !string.IsNullOrWhiteSpace(primaryUrl))
                    {
                        mirrors.Add(new DownloadMirror { Id = "default", Label = "Default", Url = primaryUrl });
                    }

                    var info = new ReleaseUpdateInfo
                    {
                        HasUpdate = newer && asset != null,
                        IsPrerelease = isPre,
                        CurrentVersion = curVer,
                        LatestVersion = latestClean,
                        TagName = rawTag.StartsWith('v') ? rawTag : $"v{rawTag}",
                        Title = !string.IsNullOrWhiteSpace(dto.Name) ? dto.Name! : $"OpenUU {rawTag}",
                        ReleaseNotes = (dto.Body ?? "").Trim(),
                        PublishedAt = dto.PublishedAt ?? "",
                        HtmlUrl = !string.IsNullOrWhiteSpace(dto.HtmlUrl) ? dto.HtmlUrl! : GithubReleasesPage,
                        AssetName = asset?.Name ?? "",
                        DownloadUrl = primaryUrl,
                        DownloadMirrors = mirrors,
                        AssetSizeBytes = asset?.Size ?? 0,
                        AssetSha256 = sha
                    };

                    LastCheckEpochSeconds = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
                    OnPrefsChanged?.Invoke();
                    ReleaseInfo = info;

                    if (info.HasUpdate)
                    {
                        StatusSummary = L10n.F("upd.status.found", info.TagName, AppVersion.Display);
                        OnLog?.Invoke(L10n.F("upd.log.found", info.TagName));
                        if (!suppressDialog && (manual || !string.Equals(SkippedVersion, info.LatestVersion, StringComparison.OrdinalIgnoreCase)))
                            OnShowUpdateDialogRequested?.Invoke(manual);
                    }
                    else
                    {
                        StatusSummary = L10n.F("upd.status.latest", AppVersion.Display);
                        if (manual && !suppressDialog)
                            OnShowUpdateDialogRequested?.Invoke(true);
                    }
                    return;
                }
                catch (Exception ex)
                {
                    lastErr = ex.Message;
                }
            }

            if (manual)
            {
                _lastCheckError = lastErr;
                StatusSummary = L10n.F("upd.status.failed", lastErr);
                OnLog?.Invoke(L10n.F("upd.log.check_fail", lastErr));
            }
        }
        finally
        {
            IsChecking = false;
        }
    }

    private static GithubReleaseDto? SelectBestRelease(List<GithubReleaseDto>? list, UpdateChannel channel)
    {
        if (list == null || list.Count == 0) return null;
        GithubReleaseDto? best = null;
        foreach (var item in list)
        {
            if (item == null || item.Draft || string.IsNullOrWhiteSpace(item.TagName)) continue;
            if (channel == UpdateChannel.Stable && item.Prerelease) continue;
            if (best == null || (AppVersion.CompareSemVer(item.TagName, best.TagName) ?? 0) > 0)
                best = item;
        }
        return best;
    }

    private static bool IsInnoSetupInstallation()
    {
        try
        {
            string baseDir = AppContext.BaseDirectory;
            return File.Exists(Path.Combine(baseDir, "unins000.exe")) ||
                   File.Exists(Path.Combine(baseDir, "unins001.exe"));
        }
        catch
        {
            return false;
        }
    }

    private static GithubAssetDto? PickWindowsAsset(List<GithubAssetDto>? assets)
    {
        if (assets == null) return null;
        var valid = assets.Where(a => !string.IsNullOrWhiteSpace(a.Name) && !string.IsNullOrWhiteSpace(a.BrowserDownloadUrl)).ToList();
        var setupExe = valid.FirstOrDefault(a =>
        {
            string n = a.Name!.ToLowerInvariant();
            return n.Contains("windows") && (n.EndsWith(".exe") || n.EndsWith(".msi"));
        });
        var portableZip = valid.FirstOrDefault(a =>
        {
            string n = a.Name!.ToLowerInvariant();
            return n.Contains("windows") && n.EndsWith(".zip");
        });
        return IsInnoSetupInstallation()
            ? (setupExe ?? portableZip)
            : (portableZip ?? setupExe);
    }

    public void OpenReleaseInBrowser()
    {
        string target = !string.IsNullOrWhiteSpace(ReleaseInfo?.DownloadUrl)
            ? ReleaseInfo!.DownloadUrl
            : (ReleaseInfo?.HtmlUrl ?? GithubReleasesPage);
        try
        {
            Process.Start(new ProcessStartInfo(target) { UseShellExecute = true });
        }
        catch
        {
        }
    }

    public void CancelDownload()
    {
        _downloadCts?.Cancel();
        _downloadCts = null;
        IsInstalling = false;
        InstallStatusText = "";
        MirrorTest = MirrorSpeedTestState.Empty;
    }

    private async Task<List<DownloadMirror>> RankDownloadMirrorsAsync(List<DownloadMirror> mirrors, CancellationToken ct)
    {
        if (mirrors.Count <= 1)
        {
            MirrorTest = MirrorSpeedTestState.Empty;
            return mirrors;
        }

        MirrorTest = new MirrorSpeedTestState(
            MirrorTestPhase.Testing,
            mirrors.Select(m => new MirrorProbeState(m.Id, m.Label, MirrorProbeStatus.Testing)).ToList(),
            null);

        using var raceCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        raceCts.CancelAfter(TimeSpan.FromSeconds(5));

        var tasks = mirrors.Select(async mirror =>
        {
            var sw = Stopwatch.StartNew();
            try
            {
                using var req = new HttpRequestMessage(HttpMethod.Get, mirror.Url);
                req.Headers.TryAddWithoutValidation("User-Agent", $"OpenUU-Windows/{AppVersion.Current}");
                req.Headers.Range = new System.Net.Http.Headers.RangeHeaderValue(0, 262143);
                using var resp = await SharedHttp.SendAsync(req, HttpCompletionOption.ResponseContentRead, raceCts.Token);
                if (!resp.IsSuccessStatusCode) return (Mirror: mirror, Ok: false, Mbps: 0.0, Ms: 0L);
                byte[] chunk = await resp.Content.ReadAsByteArrayAsync(raceCts.Token);
                if (chunk.Length == 0) return (Mirror: mirror, Ok: false, Mbps: 0.0, Ms: 0L);
                sw.Stop();
                double secs = Math.Max(0.001, sw.Elapsed.TotalSeconds);
                double mbps = (chunk.Length / 1048576.0) / secs;
                return (Mirror: mirror, Ok: true, Mbps: mbps, Ms: sw.ElapsedMilliseconds);
            }
            catch
            {
                return (Mirror: mirror, Ok: false, Mbps: 0.0, Ms: 0L);
            }
        }).ToList();

        DownloadMirror? winner = null;
        double winnerMbps = 0;
        long winnerMs = 0;
        while (tasks.Count > 0)
        {
            var finished = await Task.WhenAny(tasks);
            tasks.Remove(finished);
            var res = await finished;
            if (res.Ok)
            {
                winner = res.Mirror;
                winnerMbps = res.Mbps;
                winnerMs = res.Ms;
                raceCts.Cancel();
                break;
            }
            MirrorTest = MirrorTest.With(res.Mirror.Id, MirrorProbeStatus.Unreachable);
        }

        if (winner == null)
        {
            MirrorTest = MirrorTest with { Phase = MirrorTestPhase.Untested, ActiveId = mirrors[0].Id };
            return mirrors;
        }

        var settled = MirrorTest with
        {
            Probes = MirrorTest.Probes
                .Select(p => p.Status == MirrorProbeStatus.Testing ? p with { Status = MirrorProbeStatus.Outpaced } : p)
                .ToList()
        };
        MirrorTest = settled.With(winner.Id, MirrorProbeStatus.Measured, winnerMs, winnerMbps) with
        {
            Phase = MirrorTestPhase.Selected,
            ActiveId = winner.Id
        };
        OnLog?.Invoke($"[Updater] Mirror speed test: selected {winner.Label} ({winnerMbps:F1} MB/s, {winnerMs}ms)");
        var ordered = new List<DownloadMirror>(mirrors.Count) { winner };
        ordered.AddRange(mirrors.Where(m => !string.Equals(m.Url, winner.Url, StringComparison.Ordinal)));
        return ordered;
    }

    public async Task PerformOneClickUpdateAsync()
    {
        var info = ReleaseInfo;
        if (info == null || IsInstalling) return;
        var baseMirrors = info.DownloadMirrors.Count > 0
            ? info.DownloadMirrors
            : (!string.IsNullOrWhiteSpace(info.DownloadUrl)
                ? new List<DownloadMirror> { new() { Id = "default", Label = "Default", Url = info.DownloadUrl } }
                : new List<DownloadMirror>());
        if (baseMirrors.Count == 0)
        {
            OpenReleaseInBrowser();
            return;
        }

        IsInstalling = true;
        InstallErrorText = "";
        DownloadProgressPct = 0;
        InstallStatusText = L10n.T("upd.dl.connecting");
        _downloadCts = new CancellationTokenSource();
        var ct = _downloadCts.Token;

        string workDir = Path.Combine(Path.GetTempPath(), $"OpenUU-Update-{Guid.NewGuid():N}");
        Directory.CreateDirectory(workDir);

        try
        {
            string ext = Path.GetExtension(info.AssetName);
            if (string.IsNullOrEmpty(ext)) ext = ".zip";
            string archivePath = Path.Combine(workDir, $"OpenUU-Update{ext}");

            var orderedMirrors = await RankDownloadMirrorsAsync(baseMirrors, ct);
            Exception? lastDownloadErr = null;
            bool downloadedOk = false;

            for (int mi = 0; mi < orderedMirrors.Count; mi++)
            {
                var mirror = orderedMirrors[mi];
                if (mi > 0)
                {
                    DownloadProgressPct = 0;
                    InstallStatusText = L10n.T("upd.dl.connecting");
                    OnLog?.Invoke($"[Updater] Falling back to mirror: {mirror.Label}");
                    var failedId = MirrorTest.ActiveId;
                    var next = failedId != null ? MirrorTest.With(failedId, MirrorProbeStatus.Unreachable) : MirrorTest;
                    MirrorTest = next with { Phase = MirrorTestPhase.Fallback, ActiveId = mirror.Id };
                }

                try
                {
                    using (var req = new HttpRequestMessage(HttpMethod.Get, mirror.Url))
                    {
                        req.Headers.TryAddWithoutValidation("User-Agent", $"OpenUU-Windows/{AppVersion.Current}");
                        using var resp = await SharedHttp.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, ct);
                        resp.EnsureSuccessStatusCode();

                        long total = resp.Content.Headers.ContentLength ?? info.AssetSizeBytes;
                        await using var netStream = await resp.Content.ReadAsStreamAsync(ct);
                        await using var fileStream = new FileStream(archivePath, FileMode.Create, FileAccess.Write, FileShare.None, 65536, useAsync: true);

                        var buf = new byte[65536];
                        long downloaded = 0;
                        var lastUiTick = Stopwatch.StartNew();

                        while (true)
                        {
                            int n = await netStream.ReadAsync(buf.AsMemory(0, buf.Length), ct);
                            if (n <= 0) break;
                            await fileStream.WriteAsync(buf.AsMemory(0, n), ct);
                            downloaded += n;

                            if (lastUiTick.ElapsedMilliseconds >= 80 || (total > 0 && downloaded >= total))
                            {
                                lastUiTick.Restart();
                                double doneMb = downloaded / 1048576.0;
                                if (total > 0)
                                {
                                    double totMb = total / 1048576.0;
                                    double pct = Math.Min(100.0, downloaded * 100.0 / total);
                                    DownloadProgressPct = pct;
                                    InstallStatusText = L10n.F("upd.dl.progress", doneMb, totMb, pct);
                                }
                                else
                                {
                                    InstallStatusText = L10n.F("upd.dl.progress_unknown", doneMb);
                                }
                            }
                        }
                    }

                    // Security hardening (#22): fail-closed SHA-256 integrity verification before executing any update.
                    if (string.IsNullOrWhiteSpace(info.AssetSha256))
                        throw new InvalidOperationException("Update integrity digest (SHA-256) is missing; refusing to install unverified binary.");

                    InstallStatusText = L10n.T("upd.dl.verifying");
                    await using (var verifyStream = File.OpenRead(archivePath))
                    {
                        byte[] hashBytes = await SHA256.HashDataAsync(verifyStream, ct);
                        string hex = Convert.ToHexString(hashBytes).ToLowerInvariant();
                        if (!string.Equals(hex, info.AssetSha256, StringComparison.OrdinalIgnoreCase))
                            throw new InvalidOperationException(L10n.T("upd.dl.sha_mismatch"));
                    }

                    downloadedOk = true;
                    break;
                }
                catch (OperationCanceledException)
                {
                    throw;
                }
                catch (Exception ex)
                {
                    lastDownloadErr = ex;
                    OnLog?.Invoke($"[Updater] Mirror {mirror.Label} failed: {ex.Message}");
                    try { if (File.Exists(archivePath)) File.Delete(archivePath); } catch { }
                }
            }

            if (!downloadedOk)
                throw lastDownloadErr ?? new InvalidOperationException("All download mirrors failed.");

            string targetDir = AppContext.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
            string targetExe = Path.Combine(targetDir, "OpenUU.exe");
            int currentPid = Environment.ProcessId;

            if (!archivePath.EndsWith(".zip", StringComparison.OrdinalIgnoreCase))
            {
                InstallStatusText = L10n.F("upd.dl.silent_upgrade", info.TagName);
                string setupCmdPath = Path.Combine(Path.GetTempPath(), $"openuu-setup-update-{currentPid}.cmd");
                var setupScript = new StringBuilder();
                setupScript.AppendLine("@echo off");
                setupScript.AppendLine("chcp 65001 >nul");
                setupScript.AppendLine("for /L %%i in (1,1,40) do (");
                setupScript.AppendLine($"  tasklist /FI \"PID eq {currentPid}\" 2>nul | find \"{currentPid}\" >nul");
                setupScript.AppendLine("  if errorlevel 1 goto run_setup");
                setupScript.AppendLine("  timeout /t 1 /nobreak >nul");
                setupScript.AppendLine(")");
                setupScript.AppendLine(":run_setup");
                setupScript.AppendLine($"start \"\" /WAIT \"{archivePath}\" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS");
                setupScript.AppendLine($"if exist \"{targetExe}\" start \"\" \"{targetExe}\"");
                setupScript.AppendLine($"rmdir /S /Q \"{workDir}\" 2>nul");
                setupScript.AppendLine("del \"%~f0\" 2>nul");
                await File.WriteAllTextAsync(setupCmdPath, setupScript.ToString(), new UTF8Encoding(encoderShouldEmitUTF8Identifier: false), ct);

                Process.Start(new ProcessStartInfo
                {
                    FileName = "cmd.exe",
                    Arguments = $"/C \"\"{setupCmdPath}\"\"",
                    CreateNoWindow = true,
                    UseShellExecute = false,
                    WindowStyle = ProcessWindowStyle.Hidden
                });
                await Task.Delay(200, ct);
                OnRequestShutdownForUpdate?.Invoke();
                return;
            }

            InstallStatusText = L10n.T("upd.dl.extracting");
            string extractDir = Path.Combine(workDir, "extracted");
            await Task.Run(() => ZipFile.ExtractToDirectory(archivePath, extractDir, overwriteFiles: true), ct);

            // Unwrap single nested folder if zip contains e.g. OpenUU-Windows/OpenUU.exe
            string payloadDir = extractDir;
            if (!File.Exists(Path.Combine(payloadDir, "OpenUU.exe")))
            {
                var subDirs = Directory.GetDirectories(extractDir);
                if (subDirs.Length == 1 && File.Exists(Path.Combine(subDirs[0], "OpenUU.exe")))
                    payloadDir = subDirs[0];
            }

            string cmdPath = Path.Combine(Path.GetTempPath(), $"openuu-apply-update-{currentPid}.cmd");
            var script = new StringBuilder();
            script.AppendLine("@echo off");
            script.AppendLine("chcp 65001 >nul");
            script.AppendLine("for /L %%i in (1,1,40) do (");
            script.AppendLine($"  tasklist /FI \"PID eq {currentPid}\" 2>nul | find \"{currentPid}\" >nul");
            script.AppendLine("  if errorlevel 1 goto do_copy");
            script.AppendLine("  timeout /t 1 /nobreak >nul");
            script.AppendLine(")");
            script.AppendLine(":do_copy");
            script.AppendLine("set \"OPENUU_SVC_WAS_RUNNING=0\"");
            script.AppendLine("sc query OpenUUService 2>nul | find /I \"RUNNING\" >nul && set \"OPENUU_SVC_WAS_RUNNING=1\"");
            script.AppendLine("if \"%OPENUU_SVC_WAS_RUNNING%\"==\"1\" (");
            script.AppendLine("  sc stop OpenUUService >nul 2>&1");
            script.AppendLine("  for /L %%s in (1,1,20) do (");
            script.AppendLine("    sc query OpenUUService 2>nul | find /I \"STOPPED\" >nul && goto svc_stopped");
            script.AppendLine("    timeout /t 1 /nobreak >nul");
            script.AppendLine("  )");
            script.AppendLine(")");
            script.AppendLine(":svc_stopped");
            script.AppendLine($"xcopy /E /Y /I /Q \"{payloadDir}\\*\" \"{targetDir}\\\" >nul");
            script.AppendLine("if \"%OPENUU_SVC_WAS_RUNNING%\"==\"1\" sc start OpenUUService >nul 2>&1");
            script.AppendLine($"if exist \"{targetExe}\" start \"\" \"{targetExe}\"");
            script.AppendLine($"rmdir /S /Q \"{workDir}\" 2>nul");
            script.AppendLine("del \"%~f0\" 2>nul");

            await File.WriteAllTextAsync(cmdPath, script.ToString(), new UTF8Encoding(encoderShouldEmitUTF8Identifier: false), ct);

            InstallStatusText = L10n.F("upd.dl.replacing", info.TagName);
            Process.Start(new ProcessStartInfo
            {
                FileName = "cmd.exe",
                Arguments = $"/C \"\"{cmdPath}\"\"",
                CreateNoWindow = true,
                UseShellExecute = false,
                WindowStyle = ProcessWindowStyle.Hidden
            });

            await Task.Delay(200, ct);
            OnRequestShutdownForUpdate?.Invoke();
        }
        catch (OperationCanceledException)
        {
            IsInstalling = false;
            InstallStatusText = "";
            try { Directory.Delete(workDir, recursive: true); } catch { }
        }
        catch (Exception ex)
        {
            IsInstalling = false;
            InstallStatusText = "";
            InstallErrorText = L10n.F("upd.dl.failed", ex.Message);
            OnLog?.Invoke(L10n.F("upd.log.auto_err", ex.Message));
            try { Directory.Delete(workDir, recursive: true); } catch { }
        }
    }
}
