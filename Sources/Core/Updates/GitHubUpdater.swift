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
    public let releasePageURL: URL
    public let sourceJSONURL: URL
}

/// Checks GitHub Releases and the GitHub Pages AltStore/SideStore feed directly
/// so the user can update the iOS app straight from GitHub in one tap.
@MainActor
public final class GitHubUpdater: ObservableObject {
    @Published public private(set) var latestRelease: GitHubUpdateInfo?
    @Published public private(set) var isUpdateAvailable: Bool = false
    @Published public private(set) var isChecking: Bool = false
    @Published public private(set) var lastCheckedAt: Date?
    @Published public private(set) var statusMessage: String?

    public let repoSlug: String
    public let pagesBaseURLString: String
    public let installedVersion: String
    public let installedBuild: Int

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

    public var canOpenSideStore: Bool {
        guard let url = URL(string: "sidestore://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    public var canOpenAltStore: Bool {
        guard let url = URL(string: "altstore://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    public var canOpenAltStoreClassic: Bool {
        guard let url = URL(string: "altstore-classic://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    private static let queryValueAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()

    private func encodeQueryValue(_ value: String) -> String? {
        value.addingPercentEncoding(withAllowedCharacters: Self.queryValueAllowed)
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

    public var altStoreClassicAddSourceURL: URL? {
        guard let encoded = encodeQueryValue(sourceJSONURL.absoluteString) else {
            return nil
        }
        return URL(string: "altstore-classic://source?url=\(encoded)")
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

        // 1. Try GitHub Pages AltStore source.json first (CDN cached, never rate-limited!)
        // 2. Also query GitHub Releases API and pick whichever has the newest build.
        async let sourceResult = fetchFromAltStoreSource()
        async let apiResult = fetchFromGitHubReleasesAPI()

        let candidates = [await sourceResult, await apiResult].compactMap { $0 }
        guard let best = candidates.max(by: { lhs, rhs in
            let lVer = SemVer(parsing: lhs.version, build: lhs.buildNumber) ?? SemVer(major: 0, minor: 0, patch: 0)
            let rVer = SemVer(parsing: rhs.version, build: rhs.buildNumber) ?? SemVer(major: 0, minor: 0, patch: 0)
            return lVer < rVer
        }) else {
            if !silent {
                statusMessage = "Could not reach GitHub Releases yet. Push to main to publish your first release!"
            }
            return
        }

        latestRelease = best
        let remoteVer = SemVer(parsing: best.version, build: best.buildNumber) ?? SemVer(major: 0, minor: 0, patch: 0)
        isUpdateAvailable = remoteVer > installedSemVer

        if isUpdateAvailable {
            statusMessage = "Update v\(best.version) (Build \(best.buildNumber)) is ready from GitHub!"
        } else if !silent {
            statusMessage = "You're up to date on v\(installedVersion) (Build \(installedBuild))."
        }
    }

    /// Resolves the single best direct update URL automatically based on what sideloader is installed
    /// on the user's device (SideStore -> AltStore -> AltStore Classic -> direct GitHub Release .IPA).
    /// Note: Never probes `apple-magnifier://` because stock iOS pre-installs Apple's Magnifier app,
    /// which always returns `true` for `canOpenURL` and would erroneously launch Magnifier.
    public func preferredUpdateURL(
        hasSideStore: Bool? = nil,
        hasAltStore: Bool? = nil,
        hasAltStoreClassic: Bool? = nil
    ) -> URL {
        let side = hasSideStore ?? canOpenSideStore
        let alt = hasAltStore ?? canOpenAltStore
        let altClassic = hasAltStoreClassic ?? canOpenAltStoreClassic

        if side, let sideURL = sideStoreDirectInstallURL ?? sideStoreAddSourceURL {
            return sideURL
        }
        if alt, let altURL = altStoreDirectInstallURL ?? altStoreAddSourceURL {
            return altURL
        }
        if altClassic, let altClassicURL = altStoreClassicAddSourceURL {
            return altClassicURL
        }
        return latestRelease?.ipaDownloadURL ?? latestRelease?.releasePageURL ?? repoReleasesURL
    }

    /// Triggers a single-tap update with zero menus or manual options.
    /// Automatically falls back to the direct GitHub `.ipa` / release URL if a store scheme fails to open.
    public func performOneTapUpdate() {
        let targetURL = preferredUpdateURL()
        let fallbackURL = latestRelease?.ipaDownloadURL ?? latestRelease?.releasePageURL ?? repoReleasesURL
        UIApplication.shared.open(targetURL, options: [:]) { success in
            if !success && targetURL != fallbackURL {
                Task { @MainActor in
                    UIApplication.shared.open(fallbackURL)
                }
            }
        }
    }

    public func openURL(_ url: URL?) {
        guard let url else { return }
        UIApplication.shared.open(url)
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
            }
            let bundleIdentifier: String
            let versions: [VersionDTO]?
            let version: String?
            let downloadURL: String?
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
                return GitHubUpdateInfo(
                    version: latest.version,
                    buildNumber: Int(latest.buildVersion ?? "") ?? 0,
                    releaseNotes: latest.localizedDescription ?? "Latest release from GitHub.",
                    publishedDate: latest.date,
                    ipaDownloadURL: URL(string: latest.downloadURL),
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
            let ipaAsset = dto.assets.first(where: { $0.name.lowercased().hasSuffix(".ipa") })
            let buildNum = extractBuildNumber(from: dto.tag_name) ?? extractBuildNumber(from: dto.body ?? "") ?? 0

            return GitHubUpdateInfo(
                version: cleanVersion,
                buildNumber: buildNum,
                releaseNotes: (dto.body?.isEmpty == false ? dto.body! : "Automated build from GitHub."),
                publishedDate: dto.published_at,
                ipaDownloadURL: ipaAsset.flatMap { URL(string: $0.browser_download_url) },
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
