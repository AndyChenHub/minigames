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

public enum UpdateInstallRoute: Equatable, Sendable {
    /// Native iOS `itms-services://` OTA self-install (available whenever CI signs the `.ipa` with a cert).
    case nativeOTA(URL)
    /// Direct remote-IPA handoff to an installed sideloader supporting a documented install URL scheme.
    case sideloaderScheme(name: String, url: URL)
    /// Download the `.ipa` inside the app with live progress, then auto-present "Open In" (e.g. FlareStore).
    case inAppDownloadAndOpenIn(ipaURL: URL, detectedSignerName: String?)
    /// Fallback web page when no `.ipa` URL is available.
    case webFallback(URL)
}

/// Checks GitHub Releases and the AltStore/SideStore/FlareStore `source.json` feed directly
/// so the user can update the iOS app in one tap:
/// 1. Signed OTA (`itms-services://`) -> native iOS automatic download & install in place.
/// 2. Supported direct-install sideloader schemes (`sidestore`, `altstore`, `altstore-classic`, `livecontainer`, `feather`).
/// 3. In-app `.ipa` download with live progress + automatic `UIDocumentInteractionController` / Share Sheet handoff
///    straight into **FlareStore** (or ESign / KSign / any installed `.ipa` signer) without Safari Downloads clutter.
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

    public let repoSlug: String
    public let pagesBaseURLString: String
    public let installedVersion: String
    public let installedBuild: Int

    private var activeDownloadSession: URLSession?
    private var activeDownloadTask: URLSessionDownloadTask?
    private var activeDownloadDelegate: IPADownloadDelegate?
    private var documentInteractionController: UIDocumentInteractionController?

    public var sourceJSONURL: URL {
        URL(string: "https://raw.githubusercontent.com/\(repoSlug)/main/docs/source.json")!
    }

    public var installPortalURL: URL {
        repoReleasesURL
    }

    public var repoReleasesURL: URL {
        URL(string: "https://github.com/\(repoSlug)/releases")!
    }

    public init() {
        let info = Bundle.main.infoDictionary ?? [:]
        self.repoSlug = (info["MinigamesGitHubRepo"] as? String) ?? "AndyChenHub/minigames"
        self.pagesBaseURLString = ((info["MinigamesPagesURL"] as? String) ?? "https://andychenhub.github.io/minigames")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.installedVersion = (info["CFBundleShortVersionString"] as? String) ?? "1.0.0"
        self.installedBuild = Int((info["CFBundleVersion"] as? String) ?? "1") ?? 1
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

        // 1. Try AltStore/SideStore/FlareStore source.json first (never API rate-limited, carries otaManifestURL).
        // 2. Also query GitHub Releases API and pick whichever has the newest build, merging otaManifestURL if same version.
        async let sourceResult = fetchFromAltStoreSource()
        async let apiResult = fetchFromGitHubReleasesAPI()

        let srcInfo = await sourceResult
        let apiInfo = await apiResult
        let candidates = [srcInfo, apiInfo].compactMap { $0 }
        guard var best = candidates.max(by: { lhs, rhs in
            let lVer = SemVer(parsing: lhs.version, build: lhs.buildNumber) ?? SemVer(major: 0, minor: 0, patch: 0)
            let rVer = SemVer(parsing: rhs.version, build: rhs.buildNumber) ?? SemVer(major: 0, minor: 0, patch: 0)
            return lVer < rVer
        }) else {
            if !silent {
                statusMessage = "Could not reach GitHub Releases yet. Push to main to publish your first release!"
            }
            return
        }

        // Preserve otaManifestURL when GitHub API and source.json point to the same version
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
            statusMessage = "Update v\(best.version) (Build \(best.buildNumber)) is ready from GitHub!"
        } else if !silent {
            statusMessage = "You're up to date on v\(installedVersion) (Build \(installedBuild))."
        }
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

    /// Executes the single-tap update flow automatically:
    /// - Signed OTA builds open `itms-services://` (native iOS install alert straight onto Home Screen).
    /// - Documented sideloader schemes hand the remote `.ipa` straight to SideStore/AltStore/LiveContainer/Feather.
    /// - Unsigned builds on FlareStore / other devices download the `.ipa` inside the app with live progress
    ///   and immediately open iOS's **Open In / Share** sheet straight to FlareStore!
    public func performOneTapUpdate() {
        guard !isDownloading else { return }

        // If we already downloaded this exact version's `.ipa`, re-present the installer handoff immediately!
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
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useKB]
        formatter.countStyle = .file
        let got = formatter.string(fromByteCount: downloadedBytes)
        if expectedBytes > 0 {
            let total = formatter.string(fromByteCount: expectedBytes)
            return "\(got) / \(total)"
        }
        return got
    }

    // MARK: - In-App .IPA Download & Native Open-In Handoff

    private func startInAppIPADownload(from url: URL, version: String, signerHint: String?) {
        cancelDownload()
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
                        self.statusMessage = "Downloaded v\(version)! Choose \(targetName) to sign & install."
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
            statusMessage = "Downloaded! Tap Install again to open in \(signerHint ?? "FlareStore")."
            return
        }

        let sourceRect = CGRect(
            x: presenter.view.bounds.midX - 1,
            y: presenter.view.bounds.maxY - 96,
            width: 2,
            height: 2
        )

        // Prefer UIDocumentInteractionController's native "Open In..." menu (surfaces FlareStore / ESign / KSign directly)
        let docController = UIDocumentInteractionController(url: localIPAURL)
        docController.uti = "com.apple.itunes.ipa"
        docController.name = localIPAURL.lastPathComponent
        self.documentInteractionController = docController

        if docController.presentOpenInMenu(from: sourceRect, in: presenter.view, animated: true) {
            return
        }

        // Fallback to standard iOS Share Sheet with the downloaded .ipa file URL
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

            return GitHubUpdateInfo(
                version: cleanVersion,
                buildNumber: buildNum,
                releaseNotes: (dto.body?.isEmpty == false ? dto.body! : "Automated build from GitHub."),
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

            let attrs = try FileManager.default.attributesOfItem(atPath: location.path)
            let fileSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0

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
