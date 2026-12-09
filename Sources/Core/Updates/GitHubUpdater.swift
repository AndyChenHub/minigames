import Foundation
import UIKit

/// Semantic Version + optional build number comparison used for reliable GitHub release checks.
public struct SemVer: Comparable, Equatable, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let build: Int

    public init(major: Int, minor: Int, patch: Int, build: Int = 0) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.build = build
    }

    public init?(parsing raw: String, build: Int = 0) {
        let trimmed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "^v", with: "", options: .regularExpression)

        let plusParts = trimmed.split(separator: "+", maxSplits: 1)
        let corePart = String(plusParts.first ?? "")
        let parsedBuild: Int
        if plusParts.count == 2, let b = Int(plusParts[1].prefix(while: \.isNumber)) {
            parsedBuild = b
        } else {
            parsedBuild = build
        }

        let dashClean = String(corePart.split(separator: "-").first ?? "")
        let nums = dashClean.split(separator: ".").compactMap { Int($0) }
        guard !nums.isEmpty else { return nil }

        self.major = nums[0]
        self.minor = nums.count > 1 ? nums[1] : 0
        self.patch = nums.count > 2 ? nums[2] : 0
        self.build = parsedBuild
    }

    public static func < (lhs: SemVer, rhs: SemVer) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }
        return lhs.build < rhs.build
    }
}

public struct GitHubUpdateInfo: Equatable, Sendable {
    public let version: String
    public let buildNumber: Int
    public let releaseNotes: String
    public let publishedDate: String?
    public let ipaDownloadURL: URL?
    public let otaManifestURL: URL?
    public let releasePageURL: URL
    public let sourceJSONURL: URL

    public init(
        version: String,
        buildNumber: Int,
        releaseNotes: String,
        publishedDate: String?,
        ipaDownloadURL: URL?,
        otaManifestURL: URL? = nil,
        releasePageURL: URL,
        sourceJSONURL: URL
    ) {
        self.version = version
        self.buildNumber = buildNumber
        self.releaseNotes = releaseNotes
        self.publishedDate = publishedDate
        self.ipaDownloadURL = ipaDownloadURL
        self.otaManifestURL = otaManifestURL
        self.releasePageURL = releasePageURL
        self.sourceJSONURL = sourceJSONURL
    }
}

/// Summary of the latest commit on `main` displayed in the sideload updater modal.
public struct GitHubCommitInfo: Equatable, Sendable {
    public let sha: String
    public let message: String
    public let dateString: String?

    public var shortSHA: String {
        String(sha.prefix(7))
    }

    public init(sha: String, message: String, dateString: String?) {
        self.sha = sha
        self.message = message
        self.dateString = dateString
    }
}

public enum UpdateInstallRoute: Equatable, Sendable {
    /// Signed OTA manifest self-install when release artifacts include an enterprise/ad-hoc certificate.
    case nativeOTA(URL)
    /// Direct remote-package handoff to an installed sideloader supporting a documented install URL scheme.
    case sideloaderScheme(name: String, url: URL)
    /// Download the release package inside the app with live progress, then present "Open In".
    case inAppDownloadAndOpenIn(ipaURL: URL, detectedSignerName: String?)
    /// Fallback web page when no direct archive URL is available.
    case webFallback(URL)
}

#if APP_STORE_BUILD
/// Inert version readout stub compiled when targeting App Store distribution so no external update checks,
/// sideloader scheme queries, manifest installers, or package download hooks are present in the binary.
@MainActor
public final class GitHubUpdater: ObservableObject {
    @Published public private(set) var latestRelease: GitHubUpdateInfo? = nil
    @Published public private(set) var isUpdateAvailable: Bool = false
    @Published public private(set) var isChecking: Bool = false
    @Published public private(set) var isDownloading: Bool = false
    @Published public private(set) var downloadProgress: Double = 0.0
    @Published public private(set) var downloadedBytes: Int64 = 0
    @Published public private(set) var expectedBytes: Int64 = 0
    @Published public private(set) var downloadedIPAURL: URL? = nil
    @Published public private(set) var downloadedVersion: String? = nil
    @Published public private(set) var lastCheckedAt: Date? = nil
    @Published public private(set) var statusMessage: String? = nil
    @Published public private(set) var latestCommit: GitHubCommitInfo? = nil
    @Published public private(set) var remoteOTAManifest: OTAManifestDTO? = nil
    @Published public private(set) var activeOTAMetadata: OTABundleMetadata? = nil
    @Published public private(set) var isOTAUpdateAvailable: Bool = false
    @Published public private(set) var isApplyingOTA: Bool = false
    @Published public private(set) var otaProgress: Double = 0.0
    @Published public private(set) var otaStatusMessage: String? = nil
    @Published public private(set) var otaRevision: Int = 0
    @Published public var autoSyncAssetsOnLaunch: Bool = false

    public var onOTAAssetsChanged: (() -> Void)?
    public let installedVersion: String
    public let installedBuild: Int

    public var hasAnyUpdateAvailable: Bool { false }
    public var usesInAppDownloadFlow: Bool { false }
    public var activeBannerMessage: String? { nil }

    public var installedSemVer: SemVer {
        SemVer(parsing: installedVersion, build: installedBuild) ?? SemVer(major: 1, minor: 0, patch: 0, build: installedBuild)
    }

    public init(otaStore: OTAAssetStore = .shared) {
        _ = otaStore
        let info = Bundle.main.infoDictionary ?? [:]
        self.installedVersion = (info["CFBundleShortVersionString"] as? String) ?? "1.0.0"
        self.installedBuild = Int((info["CFBundleVersion"] as? String) ?? "1") ?? 1
    }

    public func checkForUpdates(silent: Bool = false) async {
        _ = silent
    }

    public func runInstantOTAUpdate(silent: Bool = false) async {
        _ = silent
    }

    public func revertOTAUpdate() {}
    public func performOneTapUpdate() {}
    public func cancelDownload() {}
    public func openDownloadedIPAInInstaller() {}
}
#else
/// Checks GitHub Releases and the AltStore/SideStore/FlareStore `source.json` feed directly
/// so sideload builds can update smoothly:
/// 1. Signed OTA (`itms-services://`) -> native iOS automatic download & install in place.
/// 2. Supported direct-install sideloader schemes (`sidestore`, `altstore`, `altstore-classic`, `livecontainer`, `feather`).
/// 3. In-app `.ipa` download with live progress + `UIDocumentInteractionController` / Share Sheet handoff
///    into FlareStore (or ESign / KSign / any installed `.ipa` signer).
@MainActor
public final class GitHubUpdater: ObservableObject {
    @Published public private(set) var latestRelease: GitHubUpdateInfo?
    @Published public private(set) var isUpdateAvailable: Bool = false
    @Published public private(set) var isChecking: Bool = false
    @Published public private(set) var isDownloading: Bool = false
    @Published public private(set) var downloadProgress: Double = 0.0
    @Published public private(set) var downloadedBytes: Int64 = 0
    @Published public private(set) var expectedBytes: Int64 = 0
    @Published public private(set) var downloadedIPAURL: URL?
    @Published public private(set) var downloadedVersion: String?
    @Published public private(set) var lastCheckedAt: Date?
    @Published public private(set) var statusMessage: String?

    // Instant raw-GitHub OTA asset/config sync state
    @Published public private(set) var latestCommit: GitHubCommitInfo?
    @Published public private(set) var remoteOTAManifest: OTAManifestDTO?
    @Published public private(set) var activeOTAMetadata: OTABundleMetadata?
    @Published public private(set) var isOTAUpdateAvailable: Bool = false
    @Published public private(set) var isApplyingOTA: Bool = false
    @Published public private(set) var otaProgress: Double = 0.0
    @Published public private(set) var otaStatusMessage: String?
    @Published public private(set) var otaRevision: Int = 0
    @Published public var autoSyncAssetsOnLaunch: Bool {
        didSet {
            UserDefaults.standard.set(autoSyncAssetsOnLaunch, forKey: Self.autoSyncDefaultsKey)
        }
    }

    /// Invoked whenever hot-updated assets are activated or reverted so portrait caches reload live.
    public var onOTAAssetsChanged: (() -> Void)?

    public let repoSlug: String
    public let pagesBaseURLString: String
    public let installedVersion: String
    public let installedBuild: Int

    private static let autoSyncDefaultsKey = "minigames.autoSyncAssetsOnLaunch"
    private static let defaultRepoSlug = "AndyChenHub/minigames"

    private static let byteCountFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useKB]
        formatter.countStyle = .file
        return formatter
    }()

    private static let isoFractionalParser: ISO8601DateFormatter = {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return parser
    }()

    private static let isoBasicParser = ISO8601DateFormatter()

    private static let commitDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private let otaStore: OTAAssetStore
    private var activeDownloadSession: URLSession?
    private var activeDownloadTask: URLSessionDownloadTask?
    private var activeDownloadDelegate: IPADownloadDelegate?
    private var documentInteractionController: UIDocumentInteractionController?

    private static func safeURL(_ string: String, fallback: String = "https://github.com/AndyChenHub/minigames/releases") -> URL {
        URL(string: string) ?? URL(string: fallback) ?? URL(fileURLWithPath: "/")
    }

    public var rawMainBaseURLString: String {
        "https://raw.githubusercontent.com/\(repoSlug)/main/"
    }

    public var otaManifestRawURL: URL {
        Self.safeURL(
            "\(rawMainBaseURLString)docs/ota-manifest.json",
            fallback: "https://raw.githubusercontent.com/\(Self.defaultRepoSlug)/main/docs/ota-manifest.json"
        )
    }

    public var sourceJSONURL: URL {
        Self.safeURL(
            "https://raw.githubusercontent.com/\(repoSlug)/main/docs/source.json",
            fallback: "https://raw.githubusercontent.com/\(Self.defaultRepoSlug)/main/docs/source.json"
        )
    }

    public var installPortalURL: URL {
        repoReleasesURL
    }

    public var repoReleasesURL: URL {
        Self.safeURL("https://github.com/\(repoSlug)/releases")
    }

    public var directIPADownloadOrReleasesURL: URL {
        latestRelease?.ipaDownloadURL ?? repoReleasesURL
    }

    public var hasAnyUpdateAvailable: Bool {
        isUpdateAvailable || isOTAUpdateAvailable
    }

    public var installedBuildDisplayLabel: String {
        if let meta = activeOTAMetadata {
            if let sha = meta.shortSHA {
                return "v\(installedVersion) (Build \(installedBuild) · GitHub #\(sha))"
            }
            return "v\(installedVersion) (Build \(installedBuild) · Asset v\(meta.assetVersion))"
        }
        return "v\(installedVersion) (Build \(installedBuild) · Bundled IPA)"
    }

    public var remoteBuildDisplayLabel: String {
        if isChecking && latestRelease == nil && latestCommit == nil && remoteOTAManifest == nil {
            return "Checking…"
        }
        let base: String
        if let latest = latestRelease {
            base = "v\(latest.version)"
        } else if let manifest = remoteOTAManifest {
            base = "Asset v\(manifest.assetVersion)"
        } else if latestCommit != nil {
            base = "main"
        } else {
            return "Offline / unavailable"
        }
        if let sha = latestCommit?.shortSHA {
            return "\(base) · #\(sha)"
        }
        return base
    }

    public var activeBannerMessage: String? {
        let msg = otaStore.currentConfig()?.bannerMessage?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (msg?.isEmpty == false) ? msg : nil
    }

    public init(otaStore: OTAAssetStore = .shared) {
        let info = Bundle.main.infoDictionary ?? [:]
        self.otaStore = otaStore
        let rawSlug = ((info["MinigamesGitHubRepo"] as? String) ?? Self.defaultRepoSlug)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.repoSlug = rawSlug.isEmpty ? Self.defaultRepoSlug : rawSlug
        self.pagesBaseURLString = ((info["MinigamesPagesURL"] as? String) ?? "https://andychenhub.github.io/minigames")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.installedVersion = (info["CFBundleShortVersionString"] as? String) ?? "1.0.0"
        self.installedBuild = Int((info["CFBundleVersion"] as? String) ?? "1") ?? 1
        self.autoSyncAssetsOnLaunch = (UserDefaults.standard.object(forKey: Self.autoSyncDefaultsKey) as? Bool) ?? true
        self.activeOTAMetadata = otaStore.activeMetadata()
    }

    public var installedSemVer: SemVer {
        SemVer(parsing: installedVersion, build: installedBuild) ?? SemVer(major: 1, minor: 0, patch: 0, build: installedBuild)
    }

    // MARK: - Installed Sideloader Detection (never probes `apple-magnifier://`!)

    private func canOpenScheme(_ scheme: String) -> Bool {
        guard let url = URL(string: "\(scheme)://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    public var canOpenSideStore: Bool { canOpenScheme("sidestore") }
    public var canOpenAltStore: Bool { canOpenScheme("altstore") }
    public var canOpenAltStoreClassic: Bool { canOpenScheme("altstore-classic") }
    public var canOpenLiveContainer: Bool { canOpenScheme("livecontainer") }
    public var canOpenFeather: Bool { canOpenScheme("feather") }
    public var canOpenFlareStore: Bool { canOpenScheme("flarestore") }
    public var canOpenESign: Bool { canOpenScheme("esign") }
    public var canOpenKSign: Bool { canOpenScheme("ksign") }

    public var detectedFileSignerName: String? {
        if canOpenFlareStore { return "FlareStore" }
        if canOpenKSign { return "KSign" }
        if canOpenESign { return "ESign" }
        return nil
    }

    private static let queryValueAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()

    private func encodeQueryValue(_ value: String) -> String? {
        value.addingPercentEncoding(withAllowedCharacters: Self.queryValueAllowed)
    }

    public var otaInstallURL: URL? {
        guard let manifestURL = latestRelease?.otaManifestURL,
              let encoded = encodeQueryValue(manifestURL.absoluteString) else {
            return nil
        }
        return URL(string: "itms-services://?action=download-manifest&url=\(encoded)")
    }

    public var sideStoreDirectInstallURL: URL? {
        guard let ipaURL = latestRelease?.ipaDownloadURL,
              let encoded = encodeQueryValue(ipaURL.absoluteString) else {
            return nil
        }
        return URL(string: "sidestore://install?url=\(encoded)")
    }

    public var sideStoreAddSourceURL: URL? {
        guard let encoded = encodeQueryValue(sourceJSONURL.absoluteString) else {
            return nil
        }
        return URL(string: "sidestore://source?url=\(encoded)")
    }

    public var altStoreDirectInstallURL: URL? {
        guard let ipaURL = latestRelease?.ipaDownloadURL,
              let encoded = encodeQueryValue(ipaURL.absoluteString) else {
            return nil
        }
        return URL(string: "altstore://install?url=\(encoded)")
    }

    public var altStoreAddSourceURL: URL? {
        guard let encoded = encodeQueryValue(sourceJSONURL.absoluteString) else {
            return nil
        }
        return URL(string: "altstore://source?url=\(encoded)")
    }

    public var altStoreClassicDirectInstallURL: URL? {
        guard let ipaURL = latestRelease?.ipaDownloadURL,
              let encoded = encodeQueryValue(ipaURL.absoluteString) else {
            return nil
        }
        return URL(string: "altstore-classic://install?url=\(encoded)")
    }

    public var altStoreClassicAddSourceURL: URL? {
        guard let encoded = encodeQueryValue(sourceJSONURL.absoluteString) else {
            return nil
        }
        return URL(string: "altstore-classic://source?url=\(encoded)")
    }

    public var liveContainerDirectInstallURL: URL? {
        guard let ipaURL = latestRelease?.ipaDownloadURL,
              let encoded = encodeQueryValue(ipaURL.absoluteString) else {
            return nil
        }
        return URL(string: "livecontainer://install?url=\(encoded)")
    }

    public var featherDirectInstallURL: URL? {
        guard let ipaURL = latestRelease?.ipaDownloadURL,
              let encoded = encodeQueryValue(ipaURL.absoluteString) else {
            return nil
        }
        return URL(string: "feather://install/\(encoded)")
    }

    /// True when tapping Update should show the update sheet with live in-app download progress.
    public var usesInAppDownloadFlow: Bool {
        if case .inAppDownloadAndOpenIn = preferredInstallRoute() {
            return true
        }
        return false
    }

    /// Human-readable description of the active update install method shown in `UpdateSheetView`.
    public var activeInstallMethodLabel: String {
        switch preferredInstallRoute() {
        case .nativeOTA:
            return "Direct iOS OTA Auto-Install"
        case .sideloaderScheme(let name, _):
            return "Auto-Install via \(name)"
        case .inAppDownloadAndOpenIn(_, let signer):
            if let signer {
                return "In-App Download → Open in \(signer)"
            }
            return "In-App Download → Open in FlareStore / Signer"
        case .webFallback:
            return "GitHub Releases"
        }
    }

    /// Exposed for unit testing one-tap URL resolution with a synthetic release payload.
    internal func setLatestReleaseForTesting(_ info: GitHubUpdateInfo?) {
        self.latestRelease = info
    }

    public func checkForUpdates(silent: Bool = false) async {
        guard !isChecking else { return }
        isChecking = true
        if !silent {
            statusMessage = "Checking GitHub for updates..."
        }
        defer {
            isChecking = false
            lastCheckedAt = Date()
        }

        async let sourceResult = fetchFromAltStoreSource()
        async let apiResult = fetchFromGitHubReleasesAPI()
        async let otaResult = fetchOTAManifest()
        async let commitResult = fetchLatestMainCommit()

        let srcInfo = await sourceResult
        let apiInfo = await apiResult
        let manifestInfo = await otaResult
        let commitInfo = await commitResult

        if let commitInfo {
            latestCommit = commitInfo
        }
        if let manifestInfo {
            remoteOTAManifest = manifestInfo
        }
        activeOTAMetadata = otaStore.activeMetadata()
        refreshOTAAvailability()

        let candidates = [srcInfo, apiInfo].compactMap { $0 }
        guard var best = candidates.max(by: { lhs, rhs in
            let lVer = SemVer(parsing: lhs.version, build: lhs.buildNumber) ?? SemVer(major: 0, minor: 0, patch: 0)
            let rVer = SemVer(parsing: rhs.version, build: rhs.buildNumber) ?? SemVer(major: 0, minor: 0, patch: 0)
            return lVer < rVer
        }) else {
            if !silent && remoteOTAManifest == nil && latestCommit == nil {
                statusMessage = "Could not reach GitHub right now — check your internet connection."
            } else if !silent && isOTAUpdateAvailable, let m = remoteOTAManifest {
                statusMessage = "Live asset update v\(m.assetVersion) is ready from GitHub."
            }
            if silent && shouldAutoSyncOTA {
                await runInstantOTAUpdate(silent: true)
            }
            return
        }

        if best.otaManifestURL == nil,
           let matchingManifest = candidates.first(where: { $0.version == best.version && $0.otaManifestURL != nil })?.otaManifestURL {
            best = GitHubUpdateInfo(
                version: best.version,
                buildNumber: best.buildNumber,
                releaseNotes: best.releaseNotes,
                publishedDate: best.publishedDate,
                ipaDownloadURL: best.ipaDownloadURL,
                otaManifestURL: matchingManifest,
                releasePageURL: best.releasePageURL,
                sourceJSONURL: best.sourceJSONURL
            )
        }

        latestRelease = best
        if downloadedVersion != best.version {
            downloadedIPAURL = nil
            downloadedVersion = nil
        }

        let remoteVer = SemVer(parsing: best.version, build: best.buildNumber) ?? SemVer(major: 0, minor: 0, patch: 0)
        isUpdateAvailable = remoteVer > installedSemVer

        if isUpdateAvailable {
            statusMessage = "App v\(best.version) (Build \(best.buildNumber)) is ready from GitHub."
        } else if isOTAUpdateAvailable, let m = remoteOTAManifest {
            statusMessage = "Instant asset update v\(m.assetVersion) is ready from GitHub."
        } else if !silent {
            statusMessage = "You're up to date on v\(installedVersion) (Build \(installedBuild))."
        }

        if silent && shouldAutoSyncOTA {
            await runInstantOTAUpdate(silent: true)
        }
    }

    private var shouldAutoSyncOTA: Bool {
        autoSyncAssetsOnLaunch
            && isOTAUpdateAvailable
            && !isApplyingOTA
            && !ArcadeTheme.isUITestQuiesce
    }

    private func refreshOTAAvailability() {
        guard let manifest = remoteOTAManifest else {
            isOTAUpdateAvailable = false
            return
        }
        do {
            try OTAAssetStore.validateManifest(manifest, installedVersion: installedSemVer)
            isOTAUpdateAvailable = manifest.assetVersion > otaStore.effectiveAssetVersion()
        } catch {
            isOTAUpdateAvailable = false
        }
    }

    /// Pulls `docs/ota-manifest.json` and every listed portrait/config asset straight from
    /// `raw.githubusercontent.com/<repo>/main/`, verifies SHA-256 and PNG/JSON payloads once off the main actor,
    /// swaps atomically into `Application Support`, and reloads portrait caches immediately.
    public func runInstantOTAUpdate(silent: Bool = false) async {
        guard !isApplyingOTA else { return }
        isApplyingOTA = true
        otaProgress = 0.05
        if !silent {
            otaStatusMessage = "Connecting to github.com/\(repoSlug)…"
        }
        defer {
            isApplyingOTA = false
        }

        let cacheBust = Int64(Date().timeIntervalSince1970 * 1000.0)
        async let manifestTask = fetchOTAManifest(cacheBust: cacheBust)
        async let commitTask = fetchLatestMainCommit()

        let fetchedManifest = await manifestTask
        let fetchedCommit = await commitTask
        if let fetchedCommit {
            latestCommit = fetchedCommit
        }

        guard let manifest = fetchedManifest else {
            otaProgress = 0.0
            if !silent {
                otaStatusMessage = "Could not load ota-manifest.json from GitHub. Check your internet connection."
            }
            return
        }

        remoteOTAManifest = manifest

        do {
            let installedVer = installedSemVer
            try OTAAssetStore.validateManifest(manifest, installedVersion: installedVer)

            var payloads: [String: Data] = [:]
            var decodedPayloads: [String: OTAAssetStore.ValidatedPayload] = [:]
            payloads.reserveCapacity(manifest.files.count)
            decodedPayloads.reserveCapacity(manifest.files.count)

            let total = manifest.files.count
            for (offset, entry) in manifest.files.enumerated() {
                let step = offset + 1
                let shortName = entry.path.split(separator: "/").last.map(String.init) ?? entry.key
                otaProgress = Double(step) / Double(max(1, total)) * 0.90
                if !silent {
                    otaStatusMessage = "Syncing (\(step)/\(total)): \(shortName)…"
                }

                guard let fileURL = makeRawGitHubURL(relativePath: entry.path, cacheBust: cacheBust) else {
                    throw OTAAssetError.invalidRemotePath(entry.path)
                }
                let data = try await fetchRawBytes(from: fileURL)
                let decoded = try await Task.detached(priority: .userInitiated) {
                    try OTAAssetStore.validateAndDecodePayload(data, for: entry)
                }.value
                payloads[entry.key] = data
                decodedPayloads[entry.key] = decoded
            }

            let store = otaStore
            let immutablePayloads = payloads
            let immutableDecoded = decodedPayloads
            let commitSHA = latestCommit?.sha
            let commitMessage = latestCommit?.message
            let activated = try await Task.detached(priority: .userInitiated) {
                try store.stageAndActivatePrevalidated(
                    manifest: manifest,
                    payloads: immutablePayloads,
                    decodedPayloads: immutableDecoded,
                    commitSHA: commitSHA,
                    commitMessage: commitMessage,
                    installedVersion: installedVer
                )
            }.value

            activeOTAMetadata = activated
            isOTAUpdateAvailable = false
            otaProgress = 1.0
            otaRevision &+= 1
            onOTAAssetsChanged?()

            let shaNote = activated.shortSHA.map { " · #\($0)" } ?? ""
            otaStatusMessage = "Live assets synced (v\(activated.assetVersion)\(shaNote)) — reloaded in-app."
            if !silent {
                ArcadeFeedback.shared.playButtonTap()
            }
        } catch {
            otaProgress = 0.0
            if !silent {
                otaStatusMessage = "Update error: \(error.localizedDescription)"
            }
        }
    }

    /// Clears cached OTA assets and immediately restores the original sprites & tuning bundled in the `.ipa`.
    public func revertOTAUpdate() {
        otaStore.clearAll()
        activeOTAMetadata = nil
        otaProgress = 0.0
        otaRevision &+= 1
        refreshOTAAvailability()
        onOTAAssetsChanged?()
        otaStatusMessage = "Reverted to original bundled IPA files."
    }

    internal func makeRawGitHubURL(relativePath: String, cacheBust: Int64? = nil) -> URL? {
        guard OTAAssetStore.isValidRemotePath(relativePath) else { return nil }
        let encodedSegments = relativePath.split(separator: "/").compactMap {
            String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
        }
        guard !encodedSegments.isEmpty else { return nil }
        var urlString = rawMainBaseURLString + encodedSegments.joined(separator: "/")
        if let cacheBust {
            urlString += "?_cb=\(cacheBust)"
        }
        return URL(string: urlString)
    }

    /// Resolves the best automatic install route for the current device & release signing state.
    /// Never probes `apple-magnifier://` because stock iOS pre-installs Apple's Magnifier app.
    public func preferredInstallRoute(
        hasSideStore: Bool? = nil,
        hasAltStore: Bool? = nil,
        hasAltStoreClassic: Bool? = nil,
        hasLiveContainer: Bool? = nil,
        hasFeather: Bool? = nil,
        hasFlareStore: Bool? = nil
    ) -> UpdateInstallRoute {
        if let otaURL = otaInstallURL {
            return .nativeOTA(otaURL)
        }

        let side = hasSideStore ?? canOpenSideStore
        let alt = hasAltStore ?? canOpenAltStore
        let altClassic = hasAltStoreClassic ?? canOpenAltStoreClassic
        let live = hasLiveContainer ?? canOpenLiveContainer
        let feather = hasFeather ?? canOpenFeather

        if side, let url = sideStoreDirectInstallURL ?? sideStoreAddSourceURL {
            return .sideloaderScheme(name: "SideStore", url: url)
        }
        if alt, let url = altStoreDirectInstallURL ?? altStoreAddSourceURL {
            return .sideloaderScheme(name: "AltStore", url: url)
        }
        if altClassic, let url = altStoreClassicDirectInstallURL ?? altStoreClassicAddSourceURL {
            return .sideloaderScheme(name: "AltStore Classic", url: url)
        }
        if live, let url = liveContainerDirectInstallURL {
            return .sideloaderScheme(name: "LiveContainer", url: url)
        }
        if feather, let url = featherDirectInstallURL {
            return .sideloaderScheme(name: "Feather", url: url)
        }

        if let ipaURL = latestRelease?.ipaDownloadURL {
            let signerName: String?
            if let hasFlareStore {
                signerName = hasFlareStore ? "FlareStore" : nil
            } else {
                signerName = detectedFileSignerName
            }
            return .inAppDownloadAndOpenIn(ipaURL: ipaURL, detectedSignerName: signerName)
        }

        return .webFallback(latestRelease?.releasePageURL ?? repoReleasesURL)
    }

    /// Resolves the single best direct update URL automatically based on signing state and installed sideloaders.
    public func preferredUpdateURL(
        hasSideStore: Bool? = nil,
        hasAltStore: Bool? = nil,
        hasAltStoreClassic: Bool? = nil,
        hasLiveContainer: Bool? = nil,
        hasFeather: Bool? = nil
    ) -> URL {
        switch preferredInstallRoute(
            hasSideStore: hasSideStore,
            hasAltStore: hasAltStore,
            hasAltStoreClassic: hasAltStoreClassic,
            hasLiveContainer: hasLiveContainer,
            hasFeather: hasFeather
        ) {
        case .nativeOTA(let url):
            return url
        case .sideloaderScheme(_, let url):
            return url
        case .inAppDownloadAndOpenIn(let ipaURL, _):
            return ipaURL
        case .webFallback(let url):
            return url
        }
    }

    /// Executes the single-tap update flow automatically based on the resolved sideload install route.
    public func performOneTapUpdate() {
        guard !isDownloading else { return }

        if let cached = downloadedIPAURL,
           downloadedVersion == latestRelease?.version,
           FileManager.default.fileExists(atPath: cached.path) {
            presentInstallerHandoff(for: cached, signerHint: detectedFileSignerName)
            return
        }

        let route = preferredInstallRoute()
        switch route {
        case .nativeOTA(let otaURL):
            statusMessage = "Starting native iOS install… Tap Install on the system prompt."
            UIApplication.shared.open(otaURL, options: [:]) { [weak self] success in
                if !success {
                    Task { @MainActor in
                        guard let self else { return }
                        if let ipaURL = self.latestRelease?.ipaDownloadURL {
                            self.startInAppIPADownload(from: ipaURL, version: self.latestRelease?.version ?? "latest", signerHint: self.detectedFileSignerName)
                        } else {
                            self.openURL(self.latestRelease?.releasePageURL ?? self.repoReleasesURL)
                        }
                    }
                }
            }

        case .sideloaderScheme(let name, let schemeURL):
            statusMessage = "Opening \(name) to download & install…"
            UIApplication.shared.open(schemeURL, options: [:]) { [weak self] success in
                if !success {
                    Task { @MainActor in
                        guard let self else { return }
                        if let ipaURL = self.latestRelease?.ipaDownloadURL {
                            self.startInAppIPADownload(from: ipaURL, version: self.latestRelease?.version ?? "latest", signerHint: self.detectedFileSignerName)
                        } else {
                            self.openURL(self.latestRelease?.releasePageURL ?? self.repoReleasesURL)
                        }
                    }
                }
            }

        case .inAppDownloadAndOpenIn(let ipaURL, let signerHint):
            let ver = latestRelease?.version ?? "latest"
            startInAppIPADownload(from: ipaURL, version: ver, signerHint: signerHint)

        case .webFallback(let url):
            openURL(url)
        }
    }

    public func cancelDownload() {
        activeDownloadTask?.cancel()
        activeDownloadTask = nil
        activeDownloadSession?.invalidateAndCancel()
        activeDownloadSession = nil
        activeDownloadDelegate = nil
        isDownloading = false
        downloadProgress = 0.0
        downloadedBytes = 0
        expectedBytes = 0
        statusMessage = "Download cancelled."
    }

    public func openDownloadedIPAInInstaller() {
        guard let cached = downloadedIPAURL,
              FileManager.default.fileExists(atPath: cached.path) else {
            performOneTapUpdate()
            return
        }
        presentInstallerHandoff(for: cached, signerHint: detectedFileSignerName)
    }

    public func openURL(_ url: URL?) {
        guard let url else { return }
        UIApplication.shared.open(url)
    }

    public var formattedDownloadBytes: String {
        let formatter = Self.byteCountFormatter
        let got = formatter.string(fromByteCount: downloadedBytes)
        if expectedBytes > 0 {
            let total = formatter.string(fromByteCount: expectedBytes)
            return "\(got) / \(total)"
        }
        return got
    }

    // MARK: - In-App .IPA Download & Native Open-In Handoff

    private func pruneStaleDownloadedIPAs() {
        let fm = FileManager.default
        let tmpDir = fm.temporaryDirectory
        guard let items = try? fm.contentsOfDirectory(at: tmpDir, includingPropertiesForKeys: nil) else {
            return
        }
        for url in items {
            let name = url.lastPathComponent
            if name.hasPrefix("Minigames-") && name.hasSuffix(".ipa") {
                try? fm.removeItem(at: url)
            }
        }
    }

    private func startInAppIPADownload(from url: URL, version: String, signerHint: String?) {
        cancelDownload()
        pruneStaleDownloadedIPAs()
        downloadedIPAURL = nil
        downloadedVersion = nil
        isDownloading = true
        downloadProgress = 0.0
        downloadedBytes = 0
        expectedBytes = 0
        statusMessage = "Downloading v\(version)…"

        let safeVer = version.replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "", options: .regularExpression)
        let destURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("Minigames-\(safeVer.isEmpty ? "latest" : safeVer).ipa")

        let delegate = IPADownloadDelegate(
            destinationURL: destURL,
            onProgress: { [weak self] written, expected in
                Task { @MainActor in
                    guard let self, self.isDownloading else { return }
                    self.downloadedBytes = written
                    self.expectedBytes = expected
                    if expected > 0 {
                        self.downloadProgress = max(0.0, min(1.0, Double(written) / Double(expected)))
                    }
                }
            },
            onCompletion: { [weak self] result in
                Task { @MainActor in
                    guard let self else { return }
                    self.isDownloading = false
                    self.activeDownloadTask = nil
                    self.activeDownloadSession?.finishTasksAndInvalidate()
                    self.activeDownloadSession = nil
                    self.activeDownloadDelegate = nil

                    switch result {
                    case .success(let localURL):
                        self.downloadProgress = 1.0
                        self.downloadedIPAURL = localURL
                        self.downloadedVersion = version
                        let targetName = signerHint ?? "FlareStore"
                        self.statusMessage = "Downloaded v\(version). Choose \(targetName) to sign & install."
                        self.presentInstallerHandoff(for: localURL, signerHint: signerHint)

                    case .failure(let error):
                        let nsErr = error as NSError
                        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
                            return
                        }
                        self.statusMessage = "Download failed (\(error.localizedDescription)). Tap Update to retry."
                    }
                }
            }
        )

        let config = URLSessionConfiguration.default
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 300
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        let task = session.downloadTask(with: url)

        self.activeDownloadDelegate = delegate
        self.activeDownloadSession = session
        self.activeDownloadTask = task
        task.resume()
    }

    private func presentInstallerHandoff(for localIPAURL: URL, signerHint: String?) {
        guard let presenter = Self.topmostViewController() else {
            statusMessage = "Downloaded. Tap Install again to open in \(signerHint ?? "FlareStore")."
            return
        }

        let sourceRect = CGRect(
            x: presenter.view.bounds.midX - 1,
            y: presenter.view.bounds.maxY - 96,
            width: 2,
            height: 2
        )

        let docController = UIDocumentInteractionController(url: localIPAURL)
        docController.uti = "com.apple.itunes.ipa"
        docController.name = localIPAURL.lastPathComponent
        self.documentInteractionController = docController

        if docController.presentOpenInMenu(from: sourceRect, in: presenter.view, animated: true) {
            return
        }

        let activity = UIActivityViewController(activityItems: [localIPAURL], applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = sourceRect
        }
        presenter.present(activity, animated: true)
    }

    private static func topmostViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }
        let root = scenes.first?.windows.first(where: \.isKeyWindow)?.rootViewController
            ?? scenes.first?.windows.first?.rootViewController
        var top = root
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }

    // MARK: - Feed Parsers

    private struct AltStoreSourceDTO: Decodable {
        struct AppDTO: Decodable {
            struct VersionDTO: Decodable {
                let version: String
                let buildVersion: String?
                let date: String?
                let localizedDescription: String?
                let downloadURL: String
                let otaManifestURL: String?
            }
            let bundleIdentifier: String
            let versions: [VersionDTO]?
            let version: String?
            let downloadURL: String?
            let otaManifestURL: String?
            let versionDescription: String?
            let versionDate: String?
        }
        let apps: [AppDTO]
    }

    private struct GitHubReleaseDTO: Decodable {
        struct AssetDTO: Decodable {
            let name: String
            let browser_download_url: String
        }
        let tag_name: String
        let body: String?
        let published_at: String?
        let html_url: String
        let assets: [AssetDTO]
    }

    private func fetchFromAltStoreSource() async -> GitHubUpdateInfo? {
        var req = URLRequest(url: sourceJSONURL)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 8
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            let dto = try JSONDecoder().decode(AltStoreSourceDTO.self, from: data)
            guard let app = dto.apps.first else { return nil }
            if let latest = app.versions?.first {
                let manifestStr = latest.otaManifestURL ?? app.otaManifestURL
                return GitHubUpdateInfo(
                    version: latest.version,
                    buildNumber: Int(latest.buildVersion ?? "") ?? 0,
                    releaseNotes: latest.localizedDescription ?? "Latest release from GitHub.",
                    publishedDate: latest.date,
                    ipaDownloadURL: URL(string: latest.downloadURL),
                    otaManifestURL: manifestStr.flatMap(URL.init(string:)),
                    releasePageURL: repoReleasesURL,
                    sourceJSONURL: sourceJSONURL
                )
            } else if let version = app.version {
                return GitHubUpdateInfo(
                    version: version,
                    buildNumber: 0,
                    releaseNotes: app.versionDescription ?? "Latest release from GitHub.",
                    publishedDate: app.versionDate,
                    ipaDownloadURL: app.downloadURL.flatMap(URL.init(string:)),
                    otaManifestURL: app.otaManifestURL.flatMap(URL.init(string:)),
                    releasePageURL: repoReleasesURL,
                    sourceJSONURL: sourceJSONURL
                )
            }
            return nil
        } catch {
            return nil
        }
    }

    private func fetchFromGitHubReleasesAPI() async -> GitHubUpdateInfo? {
        guard let url = URL(string: "https://api.github.com/repos/\(repoSlug)/releases/latest") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 8
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            let dto = try JSONDecoder().decode(GitHubReleaseDTO.self, from: data)
            let cleanVersion = dto.tag_name.replacingOccurrences(of: "^v", with: "", options: .regularExpression)
            let ipaAssets = dto.assets.filter { $0.name.lowercased().hasSuffix(".ipa") }
            let ipaAsset = ipaAssets.first(where: { !$0.name.lowercased().contains("latest") }) ?? ipaAssets.first
            let buildNum = extractBuildNumber(from: dto.tag_name) ?? extractBuildNumber(from: dto.body ?? "") ?? 0
            let notes: String
            if let body = dto.body, !body.isEmpty {
                notes = body
            } else {
                notes = "Automated build from GitHub."
            }

            return GitHubUpdateInfo(
                version: cleanVersion,
                buildNumber: buildNum,
                releaseNotes: notes,
                publishedDate: dto.published_at,
                ipaDownloadURL: ipaAsset.flatMap { URL(string: $0.browser_download_url) },
                otaManifestURL: nil,
                releasePageURL: URL(string: dto.html_url) ?? repoReleasesURL,
                sourceJSONURL: sourceJSONURL
            )
        } catch {
            return nil
        }
    }

    private struct GitHubCommitDTO: Decodable {
        struct InnerCommit: Decodable {
            struct Committer: Decodable {
                let date: String?
            }
            let message: String
            let committer: Committer?
        }
        let sha: String
        let commit: InnerCommit
    }

    private func fetchOTAManifest(cacheBust: Int64? = nil) async -> OTAManifestDTO? {
        let cb = cacheBust ?? Int64(Date().timeIntervalSince1970 * 1000.0)
        guard let url = makeRawGitHubURL(relativePath: "docs/ota-manifest.json", cacheBust: cb) else {
            return nil
        }
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 10
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            return try JSONDecoder().decode(OTAManifestDTO.self, from: data)
        } catch {
            return nil
        }
    }

    private func fetchLatestMainCommit() async -> GitHubCommitInfo? {
        guard let url = URL(string: "https://api.github.com/repos/\(repoSlug)/commits/main") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 8
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            let dto = try JSONDecoder().decode(GitHubCommitDTO.self, from: data)
            let firstLine = dto.commit.message
                .split(whereSeparator: \.isNewline)
                .first
                .map(String.init)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Latest commit"
            let formattedDate = dto.commit.committer?.date.flatMap(Self.formatCommitDate)
            return GitHubCommitInfo(sha: dto.sha, message: firstLine, dateString: formattedDate)
        } catch {
            return nil
        }
    }

    private func fetchRawBytes(from url: URL) async throws -> Data {
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw NSError(
                domain: "GitHubUpdater",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "Failed to fetch \(url.lastPathComponent) (HTTP \(http.statusCode))"]
            )
        }
        return data
    }

    private static func formatCommitDate(_ iso: String) -> String? {
        let date = isoFractionalParser.date(from: iso) ?? isoBasicParser.date(from: iso)
        guard let date else { return nil }
        return commitDateFormatter.string(from: date)
    }

    private func extractBuildNumber(from text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"(?:build[\s#:-]*|\+)(\d+)"#, options: .caseInsensitive) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let numRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return Int(text[numRange])
    }
}

// MARK: - Verified Streaming .IPA Download Delegate

private final class IPADownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destinationURL: URL
    private let onProgress: @Sendable (Int64, Int64) -> Void
    private let onCompletion: @Sendable (Result<URL, Error>) -> Void
    private let lock = NSLock()
    private var didComplete = false
    private var lastReportedTime: TimeInterval = 0

    init(
        destinationURL: URL,
        onProgress: @escaping @Sendable (Int64, Int64) -> Void,
        onCompletion: @escaping @Sendable (Result<URL, Error>) -> Void
    ) {
        self.destinationURL = destinationURL
        self.onProgress = onProgress
        self.onCompletion = onCompletion
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let now = ProcessInfo.processInfo.systemUptime
        let shouldReport: Bool
        lock.lock()
        if now - lastReportedTime >= 0.06 || (totalBytesExpectedToWrite > 0 && totalBytesWritten >= totalBytesExpectedToWrite) {
            lastReportedTime = now
            shouldReport = true
        } else {
            shouldReport = false
        }
        lock.unlock()

        if shouldReport {
            onProgress(totalBytesWritten, totalBytesExpectedToWrite)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse,
           !(200..<300).contains(http.statusCode) {
            finish(.failure(NSError(
                domain: "GitHubUpdater",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"]
            )))
            return
        }

        do {
            let handle = try FileHandle(forReadingFrom: location)
            let header = try handle.read(upToCount: 2) ?? Data()
            try handle.close()

            let values = try location.resourceValues(forKeys: [.fileSizeKey])
            let fileSize = Int64(values.fileSize ?? 0)

            // Valid .ipa archives are ZIP files starting with "PK" (0x50, 0x4B)
            guard fileSize > 10_000, header.count == 2, header[0] == 0x50, header[1] == 0x4B else {
                finish(.failure(NSError(
                    domain: "GitHubUpdater",
                    code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "Downloaded file was not a valid .ipa package"]
                )))
                return
            }

            let fm = FileManager.default
            if fm.fileExists(atPath: destinationURL.path) {
                try fm.removeItem(at: destinationURL)
            }
            try fm.moveItem(at: location, to: destinationURL)
            finish(.success(destinationURL))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(.failure(error))
        }
    }

    private func finish(_ result: Result<URL, Error>) {
        lock.lock()
        guard !didComplete else {
            lock.unlock()
            return
        }
        didComplete = true
        lock.unlock()
        onCompletion(result)
    }
}
#endif
