import AppKit
import CryptoKit
import Foundation
import SwiftUI

enum AppVersion {
    static let fallback = "1.12.1"
    /// Non-empty prerelease identifier (e.g. `"exp.1"`, `"beta.1"`) marks a Beta build and shows the BETA tag.
    /// Leave empty (`""`) on stable releases.
    static let prereleaseTag = ""

    static var current: String {
        if let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
           !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return v.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return fallback
    }

    static var isBeta: Bool {
        !prereleaseTag.isEmpty || current.contains("-")
    }

    static var fullSemVer: String {
        if current.contains("-") || prereleaseTag.isEmpty {
            return current
        }
        return "\(current)-\(prereleaseTag)"
    }

    static var display: String {
        fullSemVer.hasPrefix("v") ? fullSemVer : "v\(fullSemVer)"
    }

    static func parseSemVer(_ raw: String) -> (Int, Int, Int)? {
        parseSemVerFull(raw)?.0
    }

    private static func parseSemVerFull(_ raw: String) -> ((Int, Int, Int), [String])? {
        var clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while clean.hasPrefix("v") || clean.hasPrefix("V") {
            clean.removeFirst()
        }
        if let plusIdx = clean.firstIndex(of: "+") {
            clean = String(clean[..<plusIdx])
        }
        let coreStr: String
        let preParts: [String]
        if let dashIdx = clean.firstIndex(of: "-") {
            coreStr = String(clean[..<dashIdx])
            let preRaw = String(clean[clean.index(after: dashIdx)...])
            preParts = preRaw.split(separator: ".").map(String.init).filter { !$0.isEmpty }
        } else {
            coreStr = clean
            preParts = []
        }
        let parts = coreStr.split(separator: ".")
        guard let major = parts.first.flatMap({ Int($0) }) else { return nil }
        let minor = parts.count > 1 ? (Int(parts[1]) ?? 0) : 0
        let patch = parts.count > 2 ? (Int(parts[2]) ?? 0) : 0
        return ((major, minor, patch), preParts)
    }

    /// SemVer 2.0.0 comparison returning negative if `a < b`, 0 if equal, positive if `a > b`.
    static func compareSemVer(_ a: String, _ b: String) -> Int? {
        guard let (ac, ap) = parseSemVerFull(a), let (bc, bp) = parseSemVerFull(b) else { return nil }
        if ac.0 != bc.0 { return ac.0 - bc.0 }
        if ac.1 != bc.1 { return ac.1 - bc.1 }
        if ac.2 != bc.2 { return ac.2 - bc.2 }
        if ap.isEmpty && bp.isEmpty { return 0 }
        if ap.isEmpty { return 1 }
        if bp.isEmpty { return -1 }
        let n = max(ap.count, bp.count)
        for i in 0..<n {
            if i >= ap.count { return -1 }
            if i >= bp.count { return 1 }
            let ai = ap[i], bi = bp[i]
            if ai == bi { continue }
            if let an = Int(ai), let bn = Int(bi) { return an - bn }
            if Int(ai) != nil { return -1 }
            if Int(bi) != nil { return 1 }
            return ai < bi ? -1 : 1
        }
        return 0
    }

    static func isNewer(current: String, latest: String) -> Bool {
        (compareSemVer(latest, current) ?? 0) > 0
    }
}

enum UpdateChannel: String, CaseIterable, Identifiable {
    case stable = "stable"
    case beta = "beta"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .stable: return L10n.t("upd.channel.stable")
        case .beta: return L10n.t("upd.channel.beta")
        }
    }
}

enum UpdateCheckPolicy: String, CaseIterable, Identifiable {
    case launchAndDaily = "launch_and_daily"
    case dailyOnly = "daily"
    case manualOnly = "manual"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .launchAndDaily: return L10n.t("upd.policy.launch_daily")
        case .dailyOnly: return L10n.t("upd.policy.daily")
        case .manualOnly: return L10n.t("upd.policy.manual")
        }
    }
}

struct DownloadMirror: Equatable, Decodable, Sendable {
    let id: String
    let label: String
    let url: String
}

enum MirrorProbeStatus: Equatable {
    case testing
    case measured(ms: Int, mbps: Double)
    /// Still running when a faster mirror answered, so the race was stopped.
    case outpaced
    case unreachable
}

struct MirrorProbeState: Equatable, Identifiable {
    let id: String
    let label: String
    var status: MirrorProbeStatus
}

/// Live state of the pre-download mirror race, rendered by `MirrorSpeedTestStrip`.
struct MirrorSpeedTestState: Equatable {
    enum Phase: Equatable {
        case idle
        case testing
        case selected
        /// Every probe failed; downloads go through mirrors in default order.
        case untested
        /// The selected mirror failed mid-download and a backup took over.
        case fallback
    }

    var phase: Phase = .idle
    var probes: [MirrorProbeState] = []
    var activeID: String?

    var active: MirrorProbeState? { probes.first { $0.id == activeID } }

    mutating func update(_ id: String, _ status: MirrorProbeStatus) {
        guard let idx = probes.firstIndex(where: { $0.id == id }) else { return }
        probes[idx].status = status
    }
}

struct ReleaseUpdateInfo: Equatable {
    let hasUpdate: Bool
    let isPrerelease: Bool
    let currentVersion: String
    let latestVersion: String
    let tagName: String
    let title: String
    let releaseNotes: String
    let publishedAt: String
    let htmlURL: String
    let assetName: String
    let downloadURL: String
    let downloadMirrors: [DownloadMirror]
    let assetSizeBytes: Int64
    let assetSha256: String

    var formattedSize: String {
        guard assetSizeBytes > 0 else { return "" }
        let mb = Double(assetSizeBytes) / (1024.0 * 1024.0)
        return String(format: "%.1f MB", mb)
    }

    var formattedDate: String {
        guard !publishedAt.isEmpty else { return "" }
        return String(publishedAt.prefix(10))
    }
}

enum UpdateInstallPhase: Equatable {
    case idle
    case downloading(downloadedBytes: Int64, totalBytes: Int64)
    case installing(String)
    case failed(String)

    var isBusy: Bool {
        switch self {
        case .downloading, .installing: return true
        case .idle, .failed: return false
        }
    }
}

private struct GithubReleaseDTO: Decodable {
    let tag_name: String?
    let name: String?
    let body: String?
    let html_url: String?
    let published_at: String?
    let draft: Bool?
    let prerelease: Bool?
    let assets: [GithubAssetDTO]?
}

private struct GithubAssetDTO: Decodable {
    let name: String?
    let size: Int64?
    let browser_download_url: String?
    let download_urls: [DownloadMirror]?
    let digest: String?
}

@MainActor
final class AppUpdater: NSObject, ObservableObject {
    static let githubLatestAPI = "https://api.github.com/repos/onekb/OpenUU/releases/latest"
    static let githubReleasesListAPI = "https://api.github.com/repos/onekb/OpenUU/releases?per_page=15"
    static let githubReleasesPage = "https://github.com/onekb/OpenUU/releases/latest"

    private enum PrefKey {
        static let checkPolicy = "openuu.updater.policy"
        static let updateChannel = "openuu.updater.channel"
        static let lastCheckEpoch = "openuu.updater.lastCheckEpoch"
        static let skippedVersion = "openuu.updater.skippedVersion"
    }

    @Published var policy: UpdateCheckPolicy = UpdateCheckPolicy(
        rawValue: UserDefaults.standard.string(forKey: PrefKey.checkPolicy) ?? ""
    ) ?? .launchAndDaily {
        didSet {
            UserDefaults.standard.set(policy.rawValue, forKey: PrefKey.checkPolicy)
        }
    }

    @Published var channel: UpdateChannel = UpdateChannel(
        rawValue: UserDefaults.standard.string(forKey: PrefKey.updateChannel) ?? ""
    ) ?? .stable {
        didSet {
            guard oldValue != channel else { return }
            UserDefaults.standard.set(channel.rawValue, forKey: PrefKey.updateChannel)
            releaseInfo = nil
            lastCheckErrorMessage = nil
            refreshLastCheckLabel()
            Task { await checkForUpdates(manual: false, suppressPopup: true) }
        }
    }

    @Published var isChecking: Bool = false
    @Published var releaseInfo: ReleaseUpdateInfo?
    @Published var statusSummary: String = L10n.t("upd.status.not_checked")
    @Published var showingUpdateSheet: Bool = false
    @Published var installPhase: UpdateInstallPhase = .idle
    @Published var mirrorTest = MirrorSpeedTestState()

    private var lastCheckErrorMessage: String?

    var coordURLProvider: (() -> String)?
    var onLog: ((String) -> Void)?
    var onPrepareForRelaunch: (() -> Void)?
    var shouldSuppressAutomaticPopup: (() -> Bool)?

    private var dailyTimer: Timer?
    private var activeDownloadTask: URLSessionDownloadTask?
    private var downloadContinuation: CheckedContinuation<URL, Error>?
    private var langObserver: Any?

    var hasAvailableUpdate: Bool {
        releaseInfo?.hasUpdate == true
    }

    override init() {
        super.init()
        refreshLastCheckLabel()
        langObserver = NotificationCenter.default.addObserver(
            forName: .openuuLanguageDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshLocalizedStatus()
            }
        }
    }

    func refreshLocalizedStatus() {
        if isChecking {
            statusSummary = L10n.t("upd.status.checking")
            return
        }
        if let info = releaseInfo {
            if info.hasUpdate {
                statusSummary = L10n.f("upd.status.available", info.tagName, AppVersion.display)
            } else {
                statusSummary = L10n.f("upd.status.up_to_date", AppVersion.display)
            }
            return
        }
        if let err = lastCheckErrorMessage {
            statusSummary = L10n.f("upd.status.failed", L10n.translateCoreMessage(err))
            return
        }
        refreshLastCheckLabel()
    }

    func startScheduledChecks() {
        dailyTimer?.invalidate()
        // Check every 6 hours whether >= 24h has elapsed since last check
        dailyTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.runScheduledCheckIfDue(isLaunch: false)
            }
        }

        // Slight 2.2s delay after launch so UI renders instantaneously first
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(2200))
            self?.runScheduledCheckIfDue(isLaunch: true)
        }
    }

    private func runScheduledCheckIfDue(isLaunch: Bool) {
        let suppressPopup = shouldSuppressAutomaticPopup?() ?? false
        switch policy {
        case .manualOnly:
            return
        case .launchAndDaily:
            if isLaunch || isDailyCheckDue() {
                Task { await checkForUpdates(manual: false, suppressPopup: suppressPopup) }
            }
        case .dailyOnly:
            if isDailyCheckDue() {
                Task { await checkForUpdates(manual: false, suppressPopup: suppressPopup) }
            }
        }
    }

    private func isDailyCheckDue() -> Bool {
        let last = UserDefaults.standard.double(forKey: PrefKey.lastCheckEpoch)
        if last <= 0 { return true }
        return (Date().timeIntervalSince1970 - last) >= 24 * 3600
    }

    private func refreshLastCheckLabel() {
        let last = UserDefaults.standard.double(forKey: PrefKey.lastCheckEpoch)
        guard last > 0 else {
            statusSummary = L10n.f("upd.status.current_ver", AppVersion.display)
            return
        }
        let fmt = DateFormatter()
        fmt.dateFormat = "MM-dd HH:mm"
        statusSummary = L10n.f("upd.status.last_checked", fmt.string(from: Date(timeIntervalSince1970: last)))
    }

    func skipCurrentAvailableVersion() {
        guard let latest = releaseInfo?.latestVersion, !latest.isEmpty else { return }
        UserDefaults.standard.set(latest, forKey: PrefKey.skippedVersion)
        showingUpdateSheet = false
        onLog?(L10n.f("log.upd_skipped", latest))
    }

    func checkForUpdates(manual: Bool, suppressPopup: Bool = false) async {
        guard !isChecking else { return }
        isChecking = true
        lastCheckErrorMessage = nil
        if manual {
            installPhase = .idle
            statusSummary = L10n.t("upd.status.checking")
        }
        defer { isChecking = false }

        let activeChannel = channel
        let coordBase = (coordURLProvider?() ?? "https://openuu.1kb.ren")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        var candidateEndpoints: [(url: String, isList: Bool)] = []
        if !coordBase.isEmpty {
            let suffix = activeChannel == .beta ? "?channel=beta" : ""
            candidateEndpoints.append(("\(coordBase)/v1/latest-release\(suffix)", false))
        }
        if activeChannel == .beta {
            candidateEndpoints.append((Self.githubReleasesListAPI, true))
        } else {
            candidateEndpoints.append((Self.githubLatestAPI, false))
        }

        var lastError = L10n.t("upd.err.unreachable")
        for endpoint in candidateEndpoints {
            guard let url = URL(string: endpoint.url) else { continue }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6.5)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("OpenUU-macOS/\(AppVersion.current)", forHTTPHeaderField: "User-Agent")

            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    lastError = L10n.t("upd.err.bad_status")
                    continue
                }
                let dto: GithubReleaseDTO?
                if endpoint.isList {
                    let list = try JSONDecoder().decode([GithubReleaseDTO].self, from: data)
                    dto = Self.selectBestRelease(from: list, channel: activeChannel)
                } else {
                    let single = try JSONDecoder().decode(GithubReleaseDTO.self, from: data)
                    dto = (single.draft == true) ? nil : single
                }
                guard let dto,
                      let rawTag = dto.tag_name?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !rawTag.isEmpty else {
                    continue
                }

                let curVer = AppVersion.fullSemVer
                let latestClean = rawTag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                let newer = AppVersion.isNewer(current: curVer, latest: rawTag)
                let isPre = (dto.prerelease == true) || rawTag.contains("-")
                let asset = Self.pickMacOSAsset(dto.assets ?? [])
                let sha = (asset?.digest ?? "")
                    .replacingOccurrences(of: "sha256:", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()

                let primaryDL = asset?.browser_download_url ?? ""
                var mirrors = (asset?.download_urls ?? []).filter { !$0.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                if mirrors.isEmpty && !primaryDL.isEmpty {
                    mirrors = [DownloadMirror(id: "default", label: "Default", url: primaryDL)]
                }

                let info = ReleaseUpdateInfo(
                    hasUpdate: newer && !primaryDL.isEmpty,
                    isPrerelease: isPre,
                    currentVersion: curVer,
                    latestVersion: latestClean,
                    tagName: rawTag.hasPrefix("v") ? rawTag : "v\(rawTag)",
                    title: (dto.name?.isEmpty == false ? dto.name! : "OpenUU \(rawTag)"),
                    releaseNotes: (dto.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                    publishedAt: dto.published_at ?? "",
                    htmlURL: (dto.html_url?.isEmpty == false ? dto.html_url! : Self.githubReleasesPage),
                    assetName: asset?.name ?? "",
                    downloadURL: primaryDL,
                    downloadMirrors: mirrors,
                    assetSizeBytes: asset?.size ?? 0,
                    assetSha256: sha
                )

                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: PrefKey.lastCheckEpoch)
                self.releaseInfo = info

                if info.hasUpdate {
                    statusSummary = L10n.f("upd.status.available", info.tagName, AppVersion.display)
                    onLog?(L10n.f("log.upd_found", info.tagName))
                    let skipped = UserDefaults.standard.string(forKey: PrefKey.skippedVersion) ?? ""
                    if !suppressPopup && (manual || skipped != info.latestVersion) {
                        showingUpdateSheet = true
                    }
                } else {
                    statusSummary = L10n.f("upd.status.up_to_date", AppVersion.display)
                    if manual && !suppressPopup {
                        showingUpdateSheet = true
                    }
                }
                return
            } catch {
                lastError = error.localizedDescription
            }
        }

        if manual {
            lastCheckErrorMessage = lastError
            statusSummary = L10n.f("upd.status.failed", L10n.translateCoreMessage(lastError))
            onLog?(L10n.f("log.upd_failed", lastError))
        }
    }

    private static func selectBestRelease(from list: [GithubReleaseDTO], channel: UpdateChannel) -> GithubReleaseDTO? {
        var best: GithubReleaseDTO?
        for item in list {
            if item.draft == true { continue }
            guard let tag = item.tag_name?.trimmingCharacters(in: .whitespacesAndNewlines), !tag.isEmpty else { continue }
            if channel == .stable && item.prerelease == true { continue }
            if let cur = best, let curTag = cur.tag_name {
                if (AppVersion.compareSemVer(tag, curTag) ?? 0) > 0 {
                    best = item
                }
            } else {
                best = item
            }
        }
        return best
    }

    private static func pickMacOSAsset(_ assets: [GithubAssetDTO]) -> GithubAssetDTO? {
        #if arch(arm64)
        let preferredArch = "arm64"
        #else
        let preferredArch = "x86_64"
        #endif

        let valid = assets.filter { ($0.name?.isEmpty == false) && ($0.browser_download_url?.isEmpty == false) }
        if let exact = valid.first(where: {
            let n = ($0.name ?? "").lowercased()
            return n.hasSuffix(".dmg") && n.contains(preferredArch)
        }) {
            return exact
        }
        return valid.first(where: { ($0.name ?? "").lowercased().hasSuffix(".dmg") })
    }

    func openReleaseInBrowser() {
        let target = releaseInfo?.downloadURL.isEmpty == false
            ? releaseInfo!.downloadURL
            : (releaseInfo?.htmlURL ?? Self.githubReleasesPage)
        if let url = URL(string: target) {
            NSWorkspace.shared.open(url)
        }
    }

    func cancelDownload() {
        activeDownloadTask?.cancel()
        activeDownloadTask = nil
        installPhase = .idle
        mirrorTest = MirrorSpeedTestState()
    }

    private static func probeMirror(_ mirror: DownloadMirror, userAgent: String) async -> (DownloadMirror, Double, Int)? {
        guard let url = URL(string: mirror.url) else { return nil }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 5
        cfg.timeoutIntervalForResource = 5
        let session = URLSession(configuration: cfg)
        defer { session.invalidateAndCancel() }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("bytes=0-262143", forHTTPHeaderField: "Range")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let start = Date()
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  !data.isEmpty else {
                return nil
            }
            let elapsed = max(0.001, Date().timeIntervalSince(start))
            let mbps = (Double(data.count) / 1_048_576.0) / elapsed
            let ms = Int(elapsed * 1000.0)
            return (mirror, mbps, ms)
        } catch {
            return nil
        }
    }

    private func rankDownloadMirrors(_ mirrors: [DownloadMirror]) async -> [DownloadMirror] {
        guard mirrors.count > 1 else {
            mirrorTest = MirrorSpeedTestState()
            return mirrors
        }
        mirrorTest = MirrorSpeedTestState(
            phase: .testing,
            probes: mirrors.map { MirrorProbeState(id: $0.id, label: $0.label, status: .testing) }
        )
        let ua = "OpenUU-macOS/\(AppVersion.current)"
        let winner: (DownloadMirror, Double, Int)? = await withTaskGroup(
            of: (DownloadMirror, (DownloadMirror, Double, Int)?).self
        ) { group in
            for m in mirrors {
                group.addTask {
                    (m, await Self.probeMirror(m, userAgent: ua))
                }
            }
            for await (mirror, result) in group {
                if let hit = result {
                    group.cancelAll()
                    return hit
                }
                mirrorTest.update(mirror.id, .unreachable)
            }
            return nil
        }
        guard let (best, mbps, ms) = winner else {
            mirrorTest.phase = .untested
            mirrorTest.activeID = mirrors.first?.id
            return mirrors
        }
        for probe in mirrorTest.probes where probe.status == .testing {
            mirrorTest.update(probe.id, .outpaced)
        }
        mirrorTest.update(best.id, .measured(ms: ms, mbps: mbps))
        mirrorTest.activeID = best.id
        mirrorTest.phase = .selected
        onLog?("[Updater] Mirror speed test: selected \(best.label) (\(String(format: "%.1f", mbps)) MB/s, \(ms)ms)")
        return [best] + mirrors.filter { $0.url != best.url }
    }

    func performOneClickUpdate() {
        guard let info = releaseInfo, !installPhase.isBusy else { return }
        let baseMirrors: [DownloadMirror] = info.downloadMirrors.isEmpty
            ? (info.downloadURL.isEmpty ? [] : [DownloadMirror(id: "default", label: "Default", url: info.downloadURL)])
            : info.downloadMirrors
        guard !baseMirrors.isEmpty else {
            openReleaseInBrowser()
            return
        }

        installPhase = .downloading(downloadedBytes: 0, totalBytes: info.assetSizeBytes)
        onLog?(L10n.f("log.upd_downloading", info.assetName))

        Task { @MainActor in
            do {
                let orderedMirrors = await rankDownloadMirrors(baseMirrors)
                var dmgURL: URL?
                var lastErr: Error?
                for (idx, mirror) in orderedMirrors.enumerated() {
                    guard let dlURL = URL(string: mirror.url) else { continue }
                    do {
                        if idx > 0 {
                            installPhase = .downloading(downloadedBytes: 0, totalBytes: info.assetSizeBytes)
                            onLog?("[Updater] Falling back to mirror: \(mirror.label)")
                            if let failedID = mirrorTest.activeID {
                                mirrorTest.update(failedID, .unreachable)
                            }
                            mirrorTest.activeID = mirror.id
                            mirrorTest.phase = .fallback
                        }
                        dmgURL = try await downloadDMGWithProgress(from: dlURL, expectedSha256: info.assetSha256)
                        break
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch let err as NSError where err.domain == NSURLErrorDomain && err.code == NSURLErrorCancelled {
                        throw CancellationError()
                    } catch {
                        lastErr = error
                        onLog?("[Updater] Mirror \(mirror.label) failed: \(error.localizedDescription)")
                    }
                }
                guard let finalDmgURL = dmgURL else {
                    throw lastErr ?? NSError(domain: "OpenUUUpdater", code: -1, userInfo: [NSLocalizedDescriptionKey: "All mirrors failed"])
                }
                installPhase = .installing(L10n.t("upd.phase.verifying_dmg"))
                try await applyDMGAndRelaunch(dmgURL: finalDmgURL, tagName: info.tagName)
            } catch is CancellationError {
                installPhase = .idle
            } catch {
                let msg = error.localizedDescription
                installPhase = .failed(L10n.f("upd.phase.failed_auto", msg))
                onLog?(L10n.f("log.upd_auto_err", msg))
            }
        }
    }

    private func downloadDMGWithProgress(from url: URL, expectedSha256: String) async throws -> URL {
        let tempDest = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenUU-Update-\(UUID().uuidString).dmg")

        let downloadedTemp: URL = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<URL, Error>) in
            self.downloadContinuation = cont
            let cfg = URLSessionConfiguration.default
            cfg.timeoutIntervalForRequest = 30
            cfg.timeoutIntervalForResource = 600
            let session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
            var req = URLRequest(url: url)
            req.setValue("OpenUU-macOS/\(AppVersion.current)", forHTTPHeaderField: "User-Agent")
            let task = session.downloadTask(with: req)
            self.activeDownloadTask = task
            task.resume()
        }

        try? FileManager.default.removeItem(at: tempDest)
        try FileManager.default.moveItem(at: downloadedTemp, to: tempDest)

        if !expectedSha256.isEmpty {
            let fileData = try Data(contentsOf: tempDest, options: .mappedIfSafe)
            let digest = SHA256.hash(data: fileData).map { String(format: "%02x", $0) }.joined()
            if digest.lowercased() != expectedSha256.lowercased() {
                try? FileManager.default.removeItem(at: tempDest)
                throw NSError(
                    domain: "OpenUUUpdater",
                    code: -2,
                    userInfo: [NSLocalizedDescriptionKey: L10n.t("upd.err.sha_mismatch")]
                )
            }
        }

        return tempDest
    }

    private func applyDMGAndRelaunch(dmgURL: URL, tagName: String) async throws {
        let mountPoint = FileManager.default.temporaryDirectory
            .appendingPathComponent("openuu-mnt-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)

        let attachRes = try await Task.detached(priority: .userInitiated) { () -> (Int32, String) in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
            p.arguments = ["attach", "-nobrowse", "-readonly", "-mountpoint", mountPoint.path, dmgURL.path]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            try p.run()
            p.waitUntilExit()
            let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            return (p.terminationStatus, out)
        }.value

        guard attachRes.0 == 0 else {
            throw NSError(
                domain: "OpenUUUpdater",
                code: Int(attachRes.0),
                userInfo: [NSLocalizedDescriptionKey: L10n.f("upd.err.dmg_mount", attachRes.1)]
            )
        }

        let items = (try? FileManager.default.contentsOfDirectory(at: mountPoint, includingPropertiesForKeys: nil)) ?? []
        guard let mountedApp = items.first(where: { $0.pathExtension == "app" }) else {
            _ = try? Process.run(URL(fileURLWithPath: "/usr/bin/hdiutil"), arguments: ["detach", mountPoint.path, "-quiet"])
            throw NSError(
                domain: "OpenUUUpdater",
                code: -3,
                userInfo: [NSLocalizedDescriptionKey: L10n.t("upd.err.app_missing")]
            )
        }

        let currentBundle = Bundle.main.bundleURL
        let targetAppURL: URL
        if currentBundle.pathExtension == "app" {
            targetAppURL = currentBundle
        } else {
            targetAppURL = URL(fileURLWithPath: "/Applications/OpenUU.app")
        }

        let parentDir = targetAppURL.deletingLastPathComponent().path
        if !FileManager.default.isWritableFile(atPath: parentDir) {
            // Reveal mounted DMG in Finder if target directory requires elevated permissions
            installPhase = .installing(L10n.t("upd.phase.mounted_open"))
            NSWorkspace.shared.open(mountPoint)
            installPhase = .idle
            return
        }

        installPhase = .installing(L10n.f("upd.phase.replacing", tagName))
        onLog?(L10n.f("log.upd_verified_installing", tagName))
        let pid = ProcessInfo.processInfo.processIdentifier
        let scriptURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("openuu-apply-update-\(pid).sh")
        let stageAppURL = targetAppURL.deletingLastPathComponent()
            .appendingPathComponent(".OpenUU-Update-\(pid).app")

        let escapedSrc = mountedApp.path.replacingOccurrences(of: "'", with: "'\\''")
        let escapedStage = stageAppURL.path.replacingOccurrences(of: "'", with: "'\\''")
        let escapedDst = targetAppURL.path.replacingOccurrences(of: "'", with: "'\\''")
        let escapedMnt = mountPoint.path.replacingOccurrences(of: "'", with: "'\\''")
        let escapedDmg = dmgURL.path.replacingOccurrences(of: "'", with: "'\\''")

        // Note: AppKit silently vetoes `NSApp.terminate(nil)` while a modal `.sheet` is attached (`attachedSheet != nil`),
        // AND `/usr/bin/open` merely re-activates the old in-memory process if `pid` is still alive.
        // We therefore: (1) ignore HUP/INT/TERM in the detached helper, (2) ensure `pid` has completely exited
        // (escalating TERM -> KILL if needed), (3) stage atomically before replacing `targetAppURL`, and (4) launch fresh.
        let script = """
        #!/bin/sh
        trap '' HUP INT TERM
        for _ in $(seq 1 15); do
          if ! kill -0 \(pid) 2>/dev/null; then
            break
          fi
          sleep 0.2
        done
        if kill -0 \(pid) 2>/dev/null; then
          kill -TERM \(pid) 2>/dev/null || true
          for _ in $(seq 1 8); do
            if ! kill -0 \(pid) 2>/dev/null; then
              break
            fi
            sleep 0.2
          done
        fi
        if kill -0 \(pid) 2>/dev/null; then
          kill -9 \(pid) 2>/dev/null || true
          sleep 0.2
        fi
        rm -rf '\(escapedStage)'
        if /usr/bin/ditto '\(escapedSrc)' '\(escapedStage)' && [ -d '\(escapedStage)/Contents/MacOS' ]; then
          /usr/bin/xattr -cr '\(escapedStage)' >/dev/null 2>&1 || true
          rm -rf '\(escapedDst)'
          mv '\(escapedStage)' '\(escapedDst)'
        else
          rm -rf '\(escapedStage)'
          rm -rf '\(escapedDst)'
          /usr/bin/ditto '\(escapedSrc)' '\(escapedDst)'
          /usr/bin/xattr -cr '\(escapedDst)' >/dev/null 2>&1 || true
        fi
        /usr/bin/hdiutil detach '\(escapedMnt)' -force -quiet >/dev/null 2>&1 || true
        rm -rf '\(escapedMnt)' '\(escapedDmg)' "$0"
        /usr/bin/open -n '\(escapedDst)' || /usr/bin/open '\(escapedDst)'
        """

        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
        launcher.arguments = ["/bin/sh", scriptURL.path]
        launcher.standardOutput = FileHandle.nullDevice
        launcher.standardError = FileHandle.nullDevice
        try launcher.run()

        // Dismiss the update modal sheet & all attached AppKit sheets FIRST so AppKit never blocks termination,
        // run synchronous resource cleanup, then guarantee process exit.
        showingUpdateSheet = false
        for win in NSApp.windows {
            if let sheet = win.attachedSheet {
                win.endSheet(sheet)
                sheet.orderOut(nil)
            }
        }
        onPrepareForRelaunch?()

        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + .milliseconds(450)) {
            Darwin._exit(0)
        }
        try? await Task.sleep(for: .milliseconds(120))
        NSApp.terminate(nil)
        try? await Task.sleep(for: .milliseconds(150))
        Darwin.exit(0)
    }
}

extension AppUpdater: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let total = totalBytesExpectedToWrite > 0
                ? totalBytesExpectedToWrite
                : (self.releaseInfo?.assetSizeBytes ?? 0)
            self.installPhase = .downloading(downloadedBytes: totalBytesWritten, totalBytes: total)
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // Must copy/move synchronously before URLSession deletes temporary `location`
        let safeCopy = FileManager.default.temporaryDirectory
            .appendingPathComponent("openuu-dl-\(UUID().uuidString).tmp")
        do {
            if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw NSError(
                    domain: "OpenUUUpdater",
                    code: http.statusCode,
                    userInfo: [NSLocalizedDescriptionKey: L10n.f("upd.err.http_download", http.statusCode)]
                )
            }
            try FileManager.default.moveItem(at: location, to: safeCopy)
            Task { @MainActor [weak self] in
                self?.activeDownloadTask = nil
                self?.downloadContinuation?.resume(returning: safeCopy)
                self?.downloadContinuation = nil
            }
        } catch {
            Task { @MainActor [weak self] in
                self?.activeDownloadTask = nil
                self?.downloadContinuation?.resume(throwing: error)
                self?.downloadContinuation = nil
            }
        }
        session.finishTasksAndInvalidate()
    }

    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        if let error {
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.activeDownloadTask = nil
                if (error as NSError).code == NSURLErrorCancelled {
                    self.downloadContinuation?.resume(throwing: CancellationError())
                } else {
                    self.downloadContinuation?.resume(throwing: error)
                }
                self.downloadContinuation = nil
            }
            session.finishTasksAndInvalidate()
        }
    }
}

// ============================================================================
// Software Update & Release Notes Sheet (macOS)
// ============================================================================

struct BetaVersionTag: View {
    var compact: Bool = false

    var body: some View {
        let badge: Text = Text("BETA")
            .font(.system(size: compact ? 8.5 : 9.5, weight: .heavy, design: .monospaced))
            .tracking(0.5)
            .foregroundStyle(.orange)
        badge
            .padding(.horizontal, compact ? 5 : 6)
            .padding(.vertical, compact ? 1.5 : 2)
            .background(Color.orange.opacity(0.16), in: Capsule())
            .overlay(
                Capsule()
                    .stroke(Color.orange.opacity(0.45), lineWidth: 0.75)
            )
            .fixedSize()
    }
}

struct SoftwareUpdateSheet: View {
    @ObservedObject var updater: AppUpdater
    @ObservedObject private var lang = AppLanguageManager.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let info = updater.releaseInfo
        let hasUpdate = info?.hasUpdate == true

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: IconCompositor.brandMarkIcon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(hasUpdate ? L10n.f("upd.sheet.found_title", info?.tagName ?? "") : L10n.t("upd.sheet.latest_title"))
                            .font(.system(size: 16.5, weight: .bold))
                        if info?.isPrerelease == true {
                            Text(L10n.t("upd.sheet.beta_badge"))
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.16))
                                .clipShape(Capsule())
                        }
                        HStack(spacing: 4) {
                            Text(L10n.f("upd.sheet.current_badge", AppVersion.display))
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.14))
                                .clipShape(Capsule())
                            if AppVersion.isBeta {
                                BetaVersionTag(compact: true)
                            }
                        }
                    }

                    if let info {
                        let meta = [
                            !info.formattedDate.isEmpty ? L10n.f("upd.sheet.release_date", info.formattedDate) : nil,
                            !info.formattedSize.isEmpty ? L10n.f("upd.sheet.package_size", info.formattedSize) : nil,
                        ].compactMap { $0 }.joined(separator: "  ·  ")
                        if !meta.isEmpty {
                            Text(meta)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.f("upd.sheet.notes_header", info?.tagName ?? AppVersion.display))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                ScrollView {
                    MarkdownReleaseNotesView(
                        markdown: (info?.releaseNotes.isEmpty == false)
                            ? info!.releaseNotes
                            : L10n.t("upd.sheet.no_notes")
                    )
                    .padding(14)
                }
                .frame(height: 300)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
                )
            }

            if updater.mirrorTest.phase != .idle, case .downloading = updater.installPhase {
                MirrorSpeedTestStrip(state: updater.mirrorTest)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            switch updater.installPhase {
            case .idle:
                EmptyView()
            case .downloading(let done, let total):
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        ProgressView().controlSize(.small)
                        let doneMB = Double(done) / 1_048_576.0
                        if total > 0 {
                            let totalMB = Double(total) / 1_048_576.0
                            let pct = min(100, Int(Double(done) * 100.0 / Double(total)))
                            Text(L10n.f("upd.sheet.downloading_pct", doneMB, totalMB, pct))
                                .font(.system(size: 12, design: .monospaced))
                        } else {
                            Text(L10n.f("upd.sheet.downloading_mb", doneMB))
                                .font(.system(size: 12, design: .monospaced))
                        }
                        Spacer()
                        Button(L10n.t("upd.sheet.cancel_dl")) {
                            updater.cancelDownload()
                        }
                        .controlSize(.mini)
                    }
                    if total > 0 {
                        ProgressView(value: Double(done), total: Double(total))
                    }
                }
                .padding(10)
                .background(Color.accentColor.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            case .installing(let step):
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(step)
                        .font(.system(size: 12, weight: .medium))
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.green.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            case .failed(let err):
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(err)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            Divider()

            HStack(spacing: 10) {
                if hasUpdate {
                    Button(L10n.t("upd.sheet.skip_ver")) {
                        updater.skipCurrentAvailableVersion()
                    }
                    .disabled(updater.installPhase.isBusy)
                }

                Button(L10n.t("upd.sheet.open_github")) {
                    if let url = URL(string: info?.htmlURL ?? AppUpdater.githubReleasesPage) {
                        NSWorkspace.shared.open(url)
                    }
                }

                Spacer()

                Button(hasUpdate ? L10n.t("upd.sheet.later") : L10n.t("btn.close")) {
                    dismiss()
                }
                .disabled(updater.installPhase.isBusy)

                if hasUpdate {
                    Button(L10n.t("upd.sheet.browser_dl")) {
                        updater.openReleaseInBrowser()
                    }
                    .disabled(updater.installPhase.isBusy)

                    Button {
                        updater.performOneClickUpdate()
                    } label: {
                        Label(L10n.t("upd.sheet.one_click_install"), systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(updater.installPhase.isBusy)
                } else {
                    Button {
                        Task { await updater.checkForUpdates(manual: true) }
                    } label: {
                        Label(updater.isChecking ? L10n.t("settings.checking_btn") : L10n.t("upd.sheet.recheck"), systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(updater.isChecking)
                }
            }
        }
        .padding(22)
        .frame(width: 580)
        .animation(.easeOut(duration: 0.25), value: updater.mirrorTest.phase)
    }
}

/// Compact pre-download mirror race: status headline + one chip per mirror.
struct MirrorSpeedTestStrip: View {
    let state: MirrorSpeedTestState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                MirrorPulseDot(phase: state.phase)
                Text(headline)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentTransition(.opacity)
                Spacer(minLength: 6)
                if let active = state.active, case let .measured(ms, mbps) = active.status {
                    HStack(spacing: 6) {
                        Text(String(format: "%.1f MB/s", mbps))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Text(L10n.f("upd.mirror.ms", ms))
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.14), in: Capsule())
                            .contentTransition(.numericText(value: Double(ms)))
                    }
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
                }
            }

            HStack(spacing: 6) {
                ForEach(state.probes) { probe in
                    MirrorChip(probe: probe, isActive: probe.id == state.activeID, phase: state.phase)
                }
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.035))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
        .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.86), value: state)
    }

    private var headline: String {
        let name = state.active?.label ?? ""
        switch state.phase {
        case .idle, .testing: return L10n.t("upd.mirror.testing")
        case .selected: return L10n.f("upd.mirror.selected", name)
        case .untested: return L10n.f("upd.mirror.untested", name)
        case .fallback: return L10n.f("upd.mirror.fallback", name)
        }
    }
}

private struct MirrorPulseDot: View {
    let phase: MirrorSpeedTestState.Phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ripple = false

    private var color: Color {
        switch phase {
        case .idle, .testing: return .secondary
        case .selected: return .green
        case .untested, .fallback: return .orange
        }
    }

    var body: some View {
        ZStack {
            if phase == .testing && !reduceMotion {
                Circle()
                    .stroke(color.opacity(0.7), lineWidth: 1.2)
                    .scaleEffect(ripple ? 2.6 : 1)
                    .opacity(ripple ? 0 : 0.9)
                    .onAppear {
                        ripple = false
                        withAnimation(.easeOut(duration: 1.3).repeatForever(autoreverses: false)) {
                            ripple = true
                        }
                    }
            }
            Circle().fill(color)
        }
        .frame(width: 7, height: 7)
        .padding(.horizontal, 2)
    }
}

private struct MirrorChip: View {
    let probe: MirrorProbeState
    let isActive: Bool
    let phase: MirrorSpeedTestState.Phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shimmer = false

    private var isFastest: Bool {
        phase == .selected && isActive
    }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: 12, height: 14)
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 2) {
                Text(probe.label)
                    .font(.system(size: 11.5, weight: isActive ? .semibold : .regular))
                    .lineLimit(1)
                valueView
                    .frame(height: 13, alignment: .leading)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isActive ? Color(nsColor: .controlBackgroundColor) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(isActive ? activeStroke : Color.primary.opacity(0.08), lineWidth: isActive ? 1.2 : 1)
        )
        .overlay(alignment: .topTrailing) {
            if isFastest {
                Text(L10n.t("upd.mirror.fastest"))
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.green, in: Capsule())
                    .offset(x: -6, y: -7)
                    .transition(.scale(scale: 0.5, anchor: .bottom).combined(with: .opacity))
            }
        }
        .opacity(probe.status == .unreachable ? 0.55 : 1)
    }

    @ViewBuilder
    private var valueView: some View {
        switch probe.status {
        case .testing:
            Capsule()
                .fill(Color.primary.opacity(0.10))
                .frame(width: 30, height: 7)
                .overlay(
                    Capsule()
                        .fill(Color.primary.opacity(0.14))
                        .opacity(shimmer ? 1 : 0)
                )
                .onAppear {
                    guard !reduceMotion else { return }
                    withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) {
                        shimmer = true
                    }
                }
        case .measured(let ms, _):
            Text(L10n.f("upd.mirror.ms", ms))
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(isFastest ? Color.green : Color.secondary)
                .contentTransition(.numericText(value: Double(ms)))
        case .outpaced:
            Text(L10n.t("upd.mirror.outpaced"))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        case .unreachable:
            Text(L10n.t("upd.mirror.unreachable"))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
    }

    private var icon: String {
        if isActive && (phase == .fallback || phase == .untested) && probe.status != .unreachable {
            return "arrow.down.circle.fill"
        }
        switch probe.status {
        case .testing: return "circle.dotted"
        case .measured: return isActive ? "checkmark.circle.fill" : "circle.fill"
        case .outpaced: return "circle"
        case .unreachable: return "xmark.circle"
        }
    }

    private var iconColor: Color {
        if isActive && (phase == .fallback || phase == .untested) && probe.status != .unreachable {
            return .orange
        }
        switch probe.status {
        case .measured: return isActive ? .green : .secondary
        case .unreachable: return .red.opacity(0.8)
        default: return .secondary
        }
    }

    private var activeStroke: Color {
        phase == .selected ? Color.green.opacity(0.55) : Color.orange.opacity(0.55)
    }
}

// ============================================================================
// Structured GitHub-Flavored Markdown Renderer for Release Notes (macOS)
// ============================================================================

private enum MarkdownBlockNode: Identifiable {
    case heading(id: Int, level: Int, text: String)
    case divider(id: Int)
    case codeBlock(id: Int, language: String, code: String)
    case blockquote(id: Int, text: String)
    case table(id: Int, headers: [String], rows: [[String]])
    case listItem(id: Int, level: Int, marker: String, text: String)
    case paragraph(id: Int, text: String)

    var id: Int {
        switch self {
        case .heading(let id, _, _),
             .divider(let id),
             .codeBlock(let id, _, _),
             .blockquote(let id, _),
             .table(let id, _, _),
             .listItem(let id, _, _, _),
             .paragraph(let id, _):
            return id
        }
    }
}

struct MarkdownReleaseNotesView: View {
    let markdown: String

    var body: some View {
        let blocks = Self.parseBlocks(markdown)
        VStack(alignment: .leading, spacing: 9) {
            ForEach(blocks) { block in
                switch block {
                case .heading(_, let level, let text):
                    VStack(alignment: .leading, spacing: 4) {
                        Self.inlineText(
                            text,
                            baseFont: .system(
                                size: level == 1 ? 16 : (level == 2 ? 14.5 : (level == 3 ? 13.5 : 12.8)),
                                weight: .bold
                            )
                        )
                        .foregroundStyle(.primary)
                        if level <= 2 {
                            Divider().opacity(0.55)
                        }
                    }
                    .padding(.top, level <= 2 ? 4 : 2)

                case .divider:
                    Divider()
                        .padding(.vertical, 3)

                case .codeBlock(_, let lang, let code):
                    MarkdownCodeBlockCard(language: lang, code: code)

                case .blockquote(_, let text):
                    HStack(alignment: .top, spacing: 9) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(Color.accentColor.opacity(0.8))
                            .frame(width: 3)
                        Self.inlineText(text, baseFont: .system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.04))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                case .table(_, let headers, let rows):
                    MarkdownTableView(headers: headers, rows: rows)

                case .listItem(_, let level, let marker, let text):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(marker)
                            .font(.system(size: 12, weight: .semibold, design: marker.hasSuffix(".") ? .monospaced : .default))
                            .foregroundStyle(.secondary)
                            .frame(minWidth: marker.hasSuffix(".") ? 18 : 10, alignment: .trailing)
                        Self.inlineText(text, baseFont: .system(size: 12.5))
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.leading, CGFloat(level) * 15)

                case .paragraph(_, let text):
                    Self.inlineText(text, baseFont: .system(size: 12.5))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    fileprivate static func inlineText(_ raw: String, baseFont: Font) -> Text {
        if var attr = try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            for run in attr.runs {
                if run.inlinePresentationIntent?.contains(.code) == true {
                    attr[run.range].font = .system(size: 11.5, weight: .medium, design: .monospaced)
                    attr[run.range].backgroundColor = Color.primary.opacity(0.08)
                }
            }
            return Text(attr).font(baseFont)
        }
        return Text(raw).font(baseFont)
    }

    private static func parseBlocks(_ source: String) -> [MarkdownBlockNode] {
        let lines = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        var out: [MarkdownBlockNode] = []
        var nextID = 1
        var i = 0

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                i += 1
                continue
            }

            // 1. Fenced code block ```
            if trimmed.hasPrefix("```") {
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                i += 1
                while i < lines.count {
                    let cl = lines[i]
                    if cl.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                        i += 1
                        break
                    }
                    codeLines.append(cl)
                    i += 1
                }
                out.append(.codeBlock(id: nextID, language: lang, code: codeLines.joined(separator: "\n")))
                nextID += 1
                continue
            }

            // 2. Horizontal rule --- / *** / ___
            if (trimmed.hasPrefix("---") || trimmed.hasPrefix("***") || trimmed.hasPrefix("___")),
               trimmed.allSatisfy({ $0 == "-" || $0 == "*" || $0 == "_" || $0 == " " }),
               trimmed.filter({ $0 != " " }).count >= 3 {
                out.append(.divider(id: nextID))
                nextID += 1
                i += 1
                continue
            }

            // 3. Heading # .. ####
            if trimmed.hasPrefix("#") {
                let hashes = trimmed.prefix(while: { $0 == "#" })
                let rest = trimmed.dropFirst(hashes.count)
                if hashes.count <= 6, rest.first == " " {
                    out.append(.heading(
                        id: nextID,
                        level: min(4, hashes.count),
                        text: rest.trimmingCharacters(in: .whitespaces)
                    ))
                    nextID += 1
                    i += 1
                    continue
                }
            }

            // 4. Markdown Table | ... |
            if trimmed.hasPrefix("|"), i + 1 < lines.count {
                let sepTrim = lines[i + 1].trimmingCharacters(in: .whitespaces)
                if sepTrim.hasPrefix("|") && sepTrim.contains("-") &&
                   sepTrim.allSatisfy({ "|:- \t".contains($0) }) {
                    let headers = parseTableRow(trimmed)
                    var rows: [[String]] = []
                    i += 2
                    while i < lines.count {
                        let rl = lines[i].trimmingCharacters(in: .whitespaces)
                        guard rl.hasPrefix("|") else { break }
                        rows.append(parseTableRow(rl))
                        i += 1
                    }
                    if !headers.isEmpty {
                        out.append(.table(id: nextID, headers: headers, rows: rows))
                        nextID += 1
                        continue
                    }
                }
            }

            // 5. Blockquote > ...
            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while i < lines.count {
                    let ql = lines[i].trimmingCharacters(in: .whitespaces)
                    guard ql.hasPrefix(">") else { break }
                    let body = ql.dropFirst().trimmingCharacters(in: .whitespaces)
                    if !body.isEmpty {
                        quoteLines.append(body)
                    }
                    i += 1
                }
                if !quoteLines.isEmpty {
                    out.append(.blockquote(id: nextID, text: quoteLines.joined(separator: "\n")))
                    nextID += 1
                }
                continue
            }

            // 6. Unordered / Ordered List Item
            if let listMatch = parseListLine(line) {
                out.append(.listItem(
                    id: nextID,
                    level: listMatch.level,
                    marker: listMatch.marker,
                    text: listMatch.text
                ))
                nextID += 1
                i += 1
                continue
            }

            // 7. Paragraph (coalesce consecutive plain lines)
            var paraLines: [String] = [trimmed]
            i += 1
            while i < lines.count {
                let nl = lines[i]
                let nt = nl.trimmingCharacters(in: .whitespaces)
                if nt.isEmpty || nt.hasPrefix("#") || nt.hasPrefix("```") ||
                   nt.hasPrefix(">") || nt.hasPrefix("|") || nt.hasPrefix("---") ||
                   parseListLine(nl) != nil {
                    break
                }
                paraLines.append(nt)
                i += 1
            }
            out.append(.paragraph(id: nextID, text: paraLines.joined(separator: " ")))
            nextID += 1
        }

        return out
    }

    private static func parseTableRow(_ row: String) -> [String] {
        var s = row.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|") { s.removeLast() }
        return s.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func parseListLine(_ rawLine: String) -> (level: Int, marker: String, text: String)? {
        var leadingSpaces = 0
        for ch in rawLine {
            if ch == " " { leadingSpaces += 1 }
            else if ch == "\t" { leadingSpaces += 2 }
            else { break }
        }
        let level = min(3, leadingSpaces / 2)
        let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

        for prefix in ["- ", "* ", "+ "] {
            if trimmed.hasPrefix(prefix) {
                let bullet = level == 0 ? "•" : (level == 1 ? "◦" : "▪")
                return (level, bullet, String(trimmed.dropFirst(prefix.count)))
            }
        }

        let digits = trimmed.prefix(while: \.isNumber)
        if !digits.isEmpty {
            let afterDigits = trimmed.dropFirst(digits.count)
            if afterDigits.hasPrefix(". ") {
                return (level, "\(digits).", String(afterDigits.dropFirst(2)))
            }
        }
        return nil
    }
}

private struct MarkdownCodeBlockCard: View {
    let language: String
    let code: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(language.isEmpty ? L10n.t("upd.code_block_default") : language)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(code, forType: .string)
                    copied = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(1400))
                        copied = false
                    }
                } label: {
                    Label(copied ? L10n.t("btn.copied") : L10n.t("btn.copy"), systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .buttonStyle(.borderless)
            }

            Text(code)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(Color.primary.opacity(0.055))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
        )
    }
}

private struct MarkdownTableView: View {
    let headers: [String]
    let rows: [[String]]

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(headers.indices, id: \.self) { col in
                    MarkdownReleaseNotesView.inlineText(headers[col], baseFont: .system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.065))

            ForEach(rows.indices, id: \.self) { rIdx in
                Divider().opacity(0.5)
                let row = rows[rIdx]
                HStack(alignment: .top, spacing: 8) {
                    ForEach(headers.indices, id: \.self) { col in
                        let cell = col < row.count ? row[col] : ""
                        MarkdownReleaseNotesView.inlineText(cell, baseFont: .system(size: 11.5))
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(rIdx.isMultiple(of: 2) ? Color.clear : Color.primary.opacity(0.025))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.11), lineWidth: 0.8)
        )
    }
}
