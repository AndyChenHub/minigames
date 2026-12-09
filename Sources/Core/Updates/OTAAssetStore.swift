import CryptoKit
import Foundation
import UIKit

/// Remote OTA asset manifest hosted at `docs/ota-manifest.json` on `main` for verified,
/// non-executable native assets (PNG sprites and JSON tuning).
public struct OTAManifestDTO: Codable, Equatable, Sendable {
    public struct FileEntry: Codable, Equatable, Sendable {
        public let key: String
        public let kind: String
        public let path: String
        public let sha256: String?

        public init(key: String, kind: String, path: String, sha256: String? = nil) {
            self.key = key
            self.kind = kind
            self.path = path
            self.sha256 = sha256
        }
    }

    public let schemaVersion: Int
    public let assetVersion: Int
    public let minAppVersion: String
    public let files: [FileEntry]

    public init(schemaVersion: Int, assetVersion: Int, minAppVersion: String, files: [FileEntry]) {
        self.schemaVersion = schemaVersion
        self.assetVersion = assetVersion
        self.minAppVersion = minAppVersion
        self.files = files
    }
}

/// Persisted metadata describing the currently active cached OTA asset bundle on disk.
public struct OTABundleMetadata: Codable, Equatable, Sendable {
    public let assetVersion: Int
    public let bundledAssetVersion: Int
    public let installedAppBuild: Int
    public let commitSHA: String?
    public let commitMessage: String?
    public let updatedAt: Date
    public let files: [String: String] // key -> relative filename inside active/

    public var shortSHA: String? {
        guard let commitSHA, !commitSHA.isEmpty else { return nil }
        return String(commitSHA.prefix(7))
    }

    public init(
        assetVersion: Int,
        bundledAssetVersion: Int,
        installedAppBuild: Int,
        commitSHA: String?,
        commitMessage: String?,
        updatedAt: Date,
        files: [String: String]
    ) {
        self.assetVersion = assetVersion
        self.bundledAssetVersion = bundledAssetVersion
        self.installedAppBuild = installedAppBuild
        self.commitSHA = commitSHA
        self.commitMessage = commitMessage
        self.updatedAt = updatedAt
        self.files = files
    }
}

/// Live-tunable, safely bounded game configuration loaded from `docs/game-config.json`.
public struct OTAGameConfig: Codable, Equatable, Sendable {
    public struct WantedLevelOverride: Codable, Equatable, Sendable {
        public let title: String?
        public let totalFaces: Int?
        public let motionSpeed: Double?

        public init(title: String? = nil, totalFaces: Int? = nil, motionSpeed: Double? = nil) {
            self.title = title
            self.totalFaces = totalFaces
            self.motionSpeed = motionSpeed
        }
    }

    public struct WantedTuning: Codable, Equatable, Sendable {
        public let faceDiameterNormalized: Double?
        public let soloTimeBonusSeconds: Double?
        public let levelOverrides: [String: WantedLevelOverride]?

        public init(
            faceDiameterNormalized: Double? = nil,
            soloTimeBonusSeconds: Double? = nil,
            levelOverrides: [String: WantedLevelOverride]? = nil
        ) {
            self.faceDiameterNormalized = faceDiameterNormalized
            self.soloTimeBonusSeconds = soloTimeBonusSeconds
            self.levelOverrides = levelOverrides
        }
    }

    public let schemaVersion: Int
    public let bannerMessage: String?
    public let wanted: WantedTuning?
    public let catalogTaglines: [String: String]?

    public init(
        schemaVersion: Int = 1,
        bannerMessage: String? = nil,
        wanted: WantedTuning? = nil,
        catalogTaglines: [String: String]? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.bannerMessage = bannerMessage
        self.wanted = wanted
        self.catalogTaglines = catalogTaglines
    }
}

public enum OTAAssetError: LocalizedError, Equatable, Sendable {
    case invalidKey(String)
    case invalidRemotePath(String)
    case unsupportedSchema(Int)
    case incompatibleAppVersion(required: String, installed: String)
    case fileTooLarge(key: String, bytes: Int)
    case emptyFile(key: String)
    case checksumMismatch(key: String)
    case invalidPNG(key: String)
    case invalidConfigJSON(key: String)
    case missingManifestFiles

    public var errorDescription: String? {
        switch self {
        case .invalidKey(let key):
            return "Invalid asset key: \(key)"
        case .invalidRemotePath(let path):
            return "Unsafe remote path rejected: \(path)"
        case .unsupportedSchema(let version):
            return "Update manifest schema v\(version) requires a newer app version."
        case .incompatibleAppVersion(let required, let installed):
            return "This update requires app v\(required)+ (installed v\(installed))."
        case .fileTooLarge(let key, let bytes):
            return "Asset \(key) exceeded size limit (\(bytes) bytes)."
        case .emptyFile(let key):
            return "Empty file received for \(key)."
        case .checksumMismatch(let key):
            return "Integrity check failed for \(key)."
        case .invalidPNG(let key):
            return "Downloaded sprite \(key) is not a valid PNG image."
        case .invalidConfigJSON(let key):
            return "Downloaded config \(key) is not valid JSON."
        case .missingManifestFiles:
            return "Manifest contained no downloadable assets."
        }
    }
}

/// Persistent, atomically swapped OTA asset cache stored in `Application Support/Minigames/OTA/`
/// (excluded from iCloud backups because assets can always be re-fetched).
/// - Survives app restarts cleanly in `Application Support`.
/// - Auto-clears stale cached assets whenever a newer bundled build is installed.
/// - Auto-reverts cleanly to bundled assets if any cached file is missing or corrupt.
/// - Enforces path safety, mandatory 64-char SHA-256 digests, PNG dimensions, and JSON schemas before activation.
public final class OTAAssetStore: @unchecked Sendable {
    internal enum ValidatedPayload: @unchecked Sendable {
        case portrait(UIImage)
        case config(OTAGameConfig)
        case other
    }

    /// Increment whenever bundled portraits or `docs/game-config.json` bump inside a new release.
    public static let currentBundledAssetVersion: Int = 1
    public static let supportedSchemaVersion: Int = 1
    public static let maxPortraitBytes: Int = 4 * 1024 * 1024
    public static let maxConfigBytes: Int = 256 * 1024

    public static let shared = OTAAssetStore()

    private static let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    private let lock = NSLock()
    private let rootDirectory: URL
    private let activeDirectory: URL
    private let metaFileURL: URL
    private let bundledAssetVersion: Int
    private let currentAppBuild: Int

    private var cachedMetadata: OTABundleMetadata?
    private var cachedPortraits: [PlayableCharacter: UIImage] = [:]
    private var cachedConfig: OTAGameConfig?

    public init(
        baseDirectory: URL? = nil,
        currentAppBuild: Int? = nil,
        bundledAssetVersion: Int = OTAAssetStore.currentBundledAssetVersion
    ) {
        let fm = FileManager.default
        let resolvedBase = baseDirectory
            ?? (fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory)
                .appendingPathComponent("Minigames/OTA", isDirectory: true)
        self.rootDirectory = resolvedBase
        self.activeDirectory = resolvedBase.appendingPathComponent("active", isDirectory: true)
        self.metaFileURL = resolvedBase.appendingPathComponent("meta.json")
        self.bundledAssetVersion = bundledAssetVersion
        if let currentAppBuild {
            self.currentAppBuild = currentAppBuild
        } else {
            let info = Bundle.main.infoDictionary ?? [:]
            self.currentAppBuild = Int((info["CFBundleVersion"] as? String) ?? "1") ?? 1
        }

        try? fm.createDirectory(at: resolvedBase, withIntermediateDirectories: true)
        Self.excludeFromBackup(resolvedBase)
        loadFromDiskOrRevert()
    }

    private static func excludeFromBackup(_ url: URL) {
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(values)
    }

    // MARK: - Fast Thread-Safe Reads

    public func activeMetadata() -> OTABundleMetadata? {
        lock.lock()
        defer { lock.unlock() }
        return cachedMetadata
    }

    public func effectiveAssetVersion() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return max(bundledAssetVersion, cachedMetadata?.assetVersion ?? 0)
    }

    public func portraitImage(for character: PlayableCharacter) -> UIImage? {
        lock.lock()
        defer { lock.unlock() }
        return cachedPortraits[character]
    }

    public func currentConfig() -> OTAGameConfig? {
        lock.lock()
        defer { lock.unlock() }
        return cachedConfig
    }

    // MARK: - Validation Helpers

    public static func isValidAssetKey(_ key: String) -> Bool {
        guard !key.isEmpty, key.count <= 64 else { return false }
        return key.unicodeScalars.allSatisfy { scalar in
            (scalar >= "a" && scalar <= "z")
                || (scalar >= "A" && scalar <= "Z")
                || (scalar >= "0" && scalar <= "9")
                || scalar == "_"
                || scalar == "-"
        }
    }

    public static func isValidRemotePath(_ path: String) -> Bool {
        guard !path.isEmpty, path.count <= 240 else { return false }
        if path.hasPrefix("/") || path.hasPrefix("\\") || path.contains("://") || path.contains("\\") || path.contains("?") || path.contains("#") {
            return false
        }
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        if components.isEmpty { return false }
        for part in components {
            if part.isEmpty || part == "." || part == ".." {
                return false
            }
        }
        return true
    }

    /// Returns a lowercased 64-character hexadecimal SHA-256 digest, or `nil` if missing or malformed.
    public static func normalizedSHA256Hex(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              trimmed.count == 64 else {
            return nil
        }
        let isHex = trimmed.unicodeScalars.allSatisfy { scalar in
            (scalar >= "0" && scalar <= "9") || (scalar >= "a" && scalar <= "f")
        }
        return isHex ? trimmed : nil
    }

    public static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func validateManifest(_ manifest: OTAManifestDTO, installedVersion: SemVer) throws {
        guard manifest.schemaVersion == supportedSchemaVersion else {
            throw OTAAssetError.unsupportedSchema(manifest.schemaVersion)
        }
        guard !manifest.files.isEmpty else {
            throw OTAAssetError.missingManifestFiles
        }
        guard let minVer = SemVer(parsing: manifest.minAppVersion) else {
            throw OTAAssetError.incompatibleAppVersion(
                required: manifest.minAppVersion,
                installed: "\(installedVersion.major).\(installedVersion.minor).\(installedVersion.patch)"
            )
        }
        let installedCore = SemVer(major: installedVersion.major, minor: installedVersion.minor, patch: installedVersion.patch)
        let requiredCore = SemVer(major: minVer.major, minor: minVer.minor, patch: minVer.patch)
        if installedCore < requiredCore {
            throw OTAAssetError.incompatibleAppVersion(
                required: manifest.minAppVersion,
                installed: "\(installedVersion.major).\(installedVersion.minor).\(installedVersion.patch)"
            )
        }
        for entry in manifest.files {
            guard isValidAssetKey(entry.key) else {
                throw OTAAssetError.invalidKey(entry.key)
            }
            guard isValidRemotePath(entry.path) else {
                throw OTAAssetError.invalidRemotePath(entry.path)
            }
            guard normalizedSHA256Hex(entry.sha256) != nil else {
                throw OTAAssetError.checksumMismatch(key: entry.key)
            }
        }
    }

    public static func validatePayload(_ data: Data, for entry: OTAManifestDTO.FileEntry) throws {
        _ = try validateAndDecodePayload(data, for: entry)
    }

    internal static func validateAndDecodePayload(_ data: Data, for entry: OTAManifestDTO.FileEntry) throws -> ValidatedPayload {
        guard !data.isEmpty else {
            throw OTAAssetError.emptyFile(key: entry.key)
        }
        guard let expectedSHA = normalizedSHA256Hex(entry.sha256) else {
            throw OTAAssetError.checksumMismatch(key: entry.key)
        }
        let actual = sha256Hex(of: data)
        guard actual == expectedSHA else {
            throw OTAAssetError.checksumMismatch(key: entry.key)
        }

        switch entry.kind {
        case "portrait":
            guard data.count >= 64 else {
                throw OTAAssetError.invalidPNG(key: entry.key)
            }
            guard data.count <= maxPortraitBytes else {
                throw OTAAssetError.fileTooLarge(key: entry.key, bytes: data.count)
            }
            let header = Array(data.prefix(8))
            guard header == pngSignature,
                  let image = UIImage(data: data),
                  image.size.width >= 32, image.size.height >= 32,
                  image.size.width <= 2048, image.size.height <= 2048 else {
                throw OTAAssetError.invalidPNG(key: entry.key)
            }
            return .portrait(image)
        case "config":
            guard data.count <= maxConfigBytes else {
                throw OTAAssetError.fileTooLarge(key: entry.key, bytes: data.count)
            }
            do {
                let cfg = try JSONDecoder().decode(OTAGameConfig.self, from: data)
                guard cfg.schemaVersion == supportedSchemaVersion else {
                    throw OTAAssetError.unsupportedSchema(cfg.schemaVersion)
                }
                return .config(cfg)
            } catch let err as OTAAssetError {
                throw err
            } catch {
                throw OTAAssetError.invalidConfigJSON(key: entry.key)
            }
        default:
            guard data.count <= maxConfigBytes else {
                throw OTAAssetError.fileTooLarge(key: entry.key, bytes: data.count)
            }
            return .other
        }
    }

    // MARK: - Atomic Staging, Activation & Revert

    public func stageAndActivate(
        manifest: OTAManifestDTO,
        payloads: [String: Data],
        commitSHA: String?,
        commitMessage: String?,
        installedVersion: SemVer
    ) throws -> OTABundleMetadata {
        try Self.validateManifest(manifest, installedVersion: installedVersion)

        var decodedPayloads: [String: ValidatedPayload] = [:]
        decodedPayloads.reserveCapacity(manifest.files.count)
        for entry in manifest.files {
            guard let data = payloads[entry.key] else {
                throw OTAAssetError.emptyFile(key: entry.key)
            }
            decodedPayloads[entry.key] = try Self.validateAndDecodePayload(data, for: entry)
        }

        return try stageAndActivatePrevalidated(
            manifest: manifest,
            payloads: payloads,
            decodedPayloads: decodedPayloads,
            commitSHA: commitSHA,
            commitMessage: commitMessage,
            installedVersion: installedVersion
        )
    }

    internal func stageAndActivatePrevalidated(
        manifest: OTAManifestDTO,
        payloads: [String: Data],
        decodedPayloads: [String: ValidatedPayload],
        commitSHA: String?,
        commitMessage: String?,
        installedVersion: SemVer
    ) throws -> OTABundleMetadata {
        try Self.validateManifest(manifest, installedVersion: installedVersion)

        var newPortraits: [PlayableCharacter: UIImage] = [:]
        var newConfig: OTAGameConfig?
        var fileMap: [String: String] = [:]

        for entry in manifest.files {
            guard let decoded = decodedPayloads[entry.key], payloads[entry.key] != nil else {
                throw OTAAssetError.emptyFile(key: entry.key)
            }
            let ext = entry.kind == "portrait" ? "png" : "json"
            let filename = "\(entry.key).\(ext)"
            fileMap[entry.key] = filename

            switch decoded {
            case .portrait(let image):
                if let character = Self.character(forKey: entry.key) {
                    newPortraits[character] = image
                }
            case .config(let config):
                if entry.key == "game-config" {
                    newConfig = config
                }
            case .other:
                break
            }
        }

        let metadata = OTABundleMetadata(
            assetVersion: manifest.assetVersion,
            bundledAssetVersion: bundledAssetVersion,
            installedAppBuild: currentAppBuild,
            commitSHA: commitSHA,
            commitMessage: commitMessage,
            updatedAt: Date(),
            files: fileMap
        )
        let metaBytes = try JSONEncoder().encode(metadata)

        let fm = FileManager.default
        let stagingDir = rootDirectory.appendingPathComponent("staging-\(UUID().uuidString)", isDirectory: true)
        let backupDir = rootDirectory.appendingPathComponent("backup-\(UUID().uuidString)", isDirectory: true)

        lock.lock()
        defer { lock.unlock() }

        try fm.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        Self.excludeFromBackup(rootDirectory)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        do {
            for (key, filename) in fileMap {
                guard let data = payloads[key] else { continue }
                try data.write(to: stagingDir.appendingPathComponent(filename), options: .atomic)
            }

            var movedOldToBackup = false
            if fm.fileExists(atPath: activeDirectory.path) {
                try fm.moveItem(at: activeDirectory, to: backupDir)
                movedOldToBackup = true
            }
            do {
                try fm.moveItem(at: stagingDir, to: activeDirectory)
                Self.excludeFromBackup(activeDirectory)
                try metaBytes.write(to: metaFileURL, options: .atomic)
                if movedOldToBackup {
                    try? fm.removeItem(at: backupDir)
                }
            } catch {
                try? fm.removeItem(at: activeDirectory)
                if movedOldToBackup {
                    try? fm.moveItem(at: backupDir, to: activeDirectory)
                }
                throw error
            }
        } catch {
            try? fm.removeItem(at: stagingDir)
            throw error
        }

        self.cachedMetadata = metadata
        self.cachedPortraits = newPortraits
        self.cachedConfig = newConfig
        return metadata
    }

    public func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        removeDiskStateLocked()
        cachedMetadata = nil
        cachedPortraits.removeAll()
        cachedConfig = nil
    }

    // MARK: - Startup Bootstrap

    private func loadFromDiskOrRevert() {
        lock.lock()
        defer { lock.unlock() }

        let fm = FileManager.default
        guard fm.fileExists(atPath: metaFileURL.path) else {
            return
        }
        guard let rawMeta = try? Data(contentsOf: metaFileURL),
              let meta = try? JSONDecoder().decode(OTABundleMetadata.self, from: rawMeta) else {
            removeDiskStateLocked()
            return
        }

        // Discard older OTA cache whenever a newer bundled build or asset revision is installed.
        if (bundledAssetVersion > meta.bundledAssetVersion && bundledAssetVersion >= meta.assetVersion)
            || (currentAppBuild > meta.installedAppBuild && bundledAssetVersion >= meta.assetVersion) {
            removeDiskStateLocked()
            return
        }

        guard !meta.files.isEmpty else {
            removeDiskStateLocked()
            return
        }

        var loadedPortraits: [PlayableCharacter: UIImage] = [:]
        var loadedConfig: OTAGameConfig?

        for (key, filename) in meta.files {
            guard Self.isValidAssetKey(key),
                  !filename.isEmpty,
                  !filename.contains("/"),
                  !filename.contains("\\"),
                  !filename.contains("..") else {
                removeDiskStateLocked()
                return
            }
            let fileURL = activeDirectory.appendingPathComponent(filename)
            guard let data = try? Data(contentsOf: fileURL), !data.isEmpty else {
                removeDiskStateLocked()
                return
            }

            if filename.hasSuffix(".png") {
                guard let img = UIImage(data: data), img.size.width >= 32, img.size.height >= 32 else {
                    removeDiskStateLocked()
                    return
                }
                if let character = Self.character(forKey: key) {
                    loadedPortraits[character] = img
                }
            } else if key == "game-config" {
                guard let cfg = try? JSONDecoder().decode(OTAGameConfig.self, from: data),
                      cfg.schemaVersion == Self.supportedSchemaVersion else {
                    removeDiskStateLocked()
                    return
                }
                loadedConfig = cfg
            }
        }

        self.cachedMetadata = meta
        self.cachedPortraits = loadedPortraits
        self.cachedConfig = loadedConfig
    }

    private func removeDiskStateLocked() {
        let fm = FileManager.default
        try? fm.removeItem(at: activeDirectory)
        try? fm.removeItem(at: metaFileURL)
    }

    private static func character(forKey key: String) -> PlayableCharacter? {
        let prefix = "character_"
        guard key.hasPrefix(prefix) else { return nil }
        return PlayableCharacter(rawValue: String(key.dropFirst(prefix.count)))
    }
}
