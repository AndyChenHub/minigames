import UIKit
import XCTest
@testable import Minigames

final class OTAAssetStoreTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MinigamesOTATests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private func makeTestPNG(color: UIColor, size: CGFloat = 64) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format)
        let img = renderer.image { ctx in
            color.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        }
        return img.pngData()!
    }

    func testKeyAndPathValidationRejectsTraversalAndSchemes() {
        XCTAssertTrue(OTAAssetStore.isValidAssetKey("character_mario"))
        XCTAssertTrue(OTAAssetStore.isValidAssetKey("game-config"))
        XCTAssertFalse(OTAAssetStore.isValidAssetKey(""))
        XCTAssertFalse(OTAAssetStore.isValidAssetKey("../escape"))
        XCTAssertFalse(OTAAssetStore.isValidAssetKey("bad/key"))
        XCTAssertFalse(OTAAssetStore.isValidAssetKey(String(repeating: "a", count: 65)))

        XCTAssertTrue(OTAAssetStore.isValidRemotePath("docs/game-config.json"))
        XCTAssertTrue(OTAAssetStore.isValidRemotePath("Sources/App/Assets.xcassets/character_mario.imageset/character_mario.png"))
        XCTAssertFalse(OTAAssetStore.isValidRemotePath(""))
        XCTAssertFalse(OTAAssetStore.isValidRemotePath("/etc/passwd"))
        XCTAssertFalse(OTAAssetStore.isValidRemotePath("docs/../secret.json"))
        XCTAssertFalse(OTAAssetStore.isValidRemotePath("https://evil.example/a.png"))
        XCTAssertFalse(OTAAssetStore.isValidRemotePath("docs/file.json?x=1"))
        XCTAssertFalse(OTAAssetStore.isValidRemotePath("docs\\file.json"))
    }

    func testManifestValidationEnforcesSchemaMinAppVersionAndMandatorySHA256() {
        let sampleHash = String(repeating: "a", count: 64)
        let validEntry = OTAManifestDTO.FileEntry(key: "game-config", kind: "config", path: "docs/game-config.json", sha256: sampleHash)
        let installed = SemVer(major: 1, minor: 0, patch: 41, build: 41)

        XCTAssertNoThrow(try OTAAssetStore.validateManifest(
            OTAManifestDTO(schemaVersion: 1, assetVersion: 2, minAppVersion: "1.0.0", files: [validEntry]),
            installedVersion: installed
        ))

        let badSchema = OTAManifestDTO(schemaVersion: 99, assetVersion: 2, minAppVersion: "1.0.0", files: [validEntry])
        XCTAssertThrowsError(try OTAAssetStore.validateManifest(badSchema, installedVersion: installed)) { err in
            XCTAssertEqual(err as? OTAAssetError, .unsupportedSchema(99))
        }

        let emptyManifest = OTAManifestDTO(schemaVersion: 1, assetVersion: 2, minAppVersion: "1.0.0", files: [])
        XCTAssertThrowsError(try OTAAssetStore.validateManifest(emptyManifest, installedVersion: installed)) { err in
            XCTAssertEqual(err as? OTAAssetError, .missingManifestFiles)
        }

        let tooNew = OTAManifestDTO(schemaVersion: 1, assetVersion: 2, minAppVersion: "2.0.0", files: [validEntry])
        XCTAssertThrowsError(try OTAAssetStore.validateManifest(tooNew, installedVersion: installed)) { err in
            XCTAssertEqual(err as? OTAAssetError, .incompatibleAppVersion(required: "2.0.0", installed: "1.0.41"))
        }

        let sampleBytes = Data("{\"schemaVersion\":1}".utf8)
        for badHash in [nil, "", "   ", "abc123", String(repeating: "z", count: 64)] as [String?] {
            let entry = OTAManifestDTO.FileEntry(key: "game-config", kind: "config", path: "docs/game-config.json", sha256: badHash)
            let manifest = OTAManifestDTO(schemaVersion: 1, assetVersion: 2, minAppVersion: "1.0.0", files: [entry])
            XCTAssertThrowsError(try OTAAssetStore.validateManifest(manifest, installedVersion: installed)) { err in
                XCTAssertEqual(err as? OTAAssetError, .checksumMismatch(key: "game-config"))
            }
            XCTAssertThrowsError(try OTAAssetStore.validatePayload(sampleBytes, for: entry)) { err in
                XCTAssertEqual(err as? OTAAssetError, .checksumMismatch(key: "game-config"))
            }
        }
    }

    func testStageActivatePersistAutoPurgeAndCorruptFallback() throws {
        let pngData = makeTestPNG(color: .systemRed, size: 64)
        let config = OTAGameConfig(
            schemaVersion: 1,
            bannerMessage: "Weekend Party Event!",
            wanted: .init(faceDiameterNormalized: 0.24, soloTimeBonusSeconds: 6.5, levelOverrides: [
                "1": .init(title: "CUSTOM WARMUP", totalFaces: 20, motionSpeed: 0.05)
            ])
        )
        let cfgData = try JSONEncoder().encode(config)

        let manifest = OTAManifestDTO(
            schemaVersion: 1,
            assetVersion: 3,
            minAppVersion: "1.0.0",
            files: [
                .init(key: "game-config", kind: "config", path: "docs/game-config.json", sha256: OTAAssetStore.sha256Hex(of: cfgData)),
                .init(key: "character_mario", kind: "portrait", path: "Sources/App/Assets.xcassets/character_mario.imageset/character_mario.png", sha256: OTAAssetStore.sha256Hex(of: pngData))
            ]
        )

        // Checksum mismatch is rejected without activating anything
        let store = OTAAssetStore(baseDirectory: tempDir, currentAppBuild: 41, bundledAssetVersion: 1)
        let resourceValues = try tempDir.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(resourceValues.isExcludedFromBackup, true)

        let badManifest = OTAManifestDTO(
            schemaVersion: 1,
            assetVersion: 3,
            minAppVersion: "1.0.0",
            files: [
                .init(key: "game-config", kind: "config", path: "docs/game-config.json", sha256: String(repeating: "0", count: 64))
            ]
        )
        XCTAssertThrowsError(try store.stageAndActivate(
            manifest: badManifest,
            payloads: ["game-config": cfgData],
            commitSHA: "abcdef1234567890",
            commitMessage: "bad hash",
            installedVersion: SemVer(major: 1, minor: 0, patch: 41, build: 41)
        )) { err in
            XCTAssertEqual(err as? OTAAssetError, .checksumMismatch(key: "game-config"))
        }
        XCTAssertNil(store.activeMetadata())

        // Non-PNG bytes with a valid 64-hex SHA-256 are still rejected for portrait entries
        let fakeBytes = Data(repeating: 0x41, count: 128)
        let fakePNGEntry = OTAManifestDTO.FileEntry(
            key: "character_mario",
            kind: "portrait",
            path: "a/b.png",
            sha256: OTAAssetStore.sha256Hex(of: fakeBytes)
        )
        XCTAssertThrowsError(try OTAAssetStore.validatePayload(fakeBytes, for: fakePNGEntry)) { err in
            XCTAssertEqual(err as? OTAAssetError, .invalidPNG(key: "character_mario"))
        }

        // Valid activation succeeds and persists across a fresh store restart
        let activated = try store.stageAndActivate(
            manifest: manifest,
            payloads: ["game-config": cfgData, "character_mario": pngData],
            commitSHA: "1234567890abcdef",
            commitMessage: "Update sprites",
            installedVersion: SemVer(major: 1, minor: 0, patch: 41, build: 41)
        )
        XCTAssertEqual(activated.shortSHA, "1234567")
        XCTAssertEqual(store.effectiveAssetVersion(), 3)
        XCTAssertNotNil(store.portraitImage(for: .mario))
        XCTAssertEqual(store.currentConfig()?.bannerMessage, "Weekend Party Event!")

        let restarted = OTAAssetStore(baseDirectory: tempDir, currentAppBuild: 41, bundledAssetVersion: 1)
        XCTAssertEqual(restarted.activeMetadata()?.shortSHA, "1234567")
        XCTAssertNotNil(restarted.portraitImage(for: .mario))
        XCTAssertEqual(restarted.currentConfig()?.wanted?.soloTimeBonusSeconds, 6.5)

        // Newer bundled build with bundledAssetVersion >= cached assetVersion automatically clears stale OTA
        let newerIPA = OTAAssetStore(baseDirectory: tempDir, currentAppBuild: 42, bundledAssetVersion: 3)
        XCTAssertNil(newerIPA.activeMetadata())
        XCTAssertNil(newerIPA.portraitImage(for: .mario))

        // Re-activate, then delete one cached file -> startup auto-reverts cleanly
        _ = try store.stageAndActivate(
            manifest: manifest,
            payloads: ["game-config": cfgData, "character_mario": pngData],
            commitSHA: "fedcba9876543210",
            commitMessage: "Re-sync",
            installedVersion: SemVer(major: 1, minor: 0, patch: 41, build: 41)
        )
        let marioFile = tempDir.appendingPathComponent("active/character_mario.png")
        try FileManager.default.removeItem(at: marioFile)

        let recovered = OTAAssetStore(baseDirectory: tempDir, currentAppBuild: 41, bundledAssetVersion: 1)
        XCTAssertNil(recovered.activeMetadata())
        XCTAssertNil(recovered.currentConfig())
    }

    func testWantedLevelSpecTuningClampsBoundsAndPreservesDefaults() {
        let base = WantedLevelSpec.spec(for: 1)
        XCTAssertEqual(base.applying(tuning: nil), base)

        let extreme = OTAGameConfig.WantedTuning(
            faceDiameterNormalized: 9.0,
            soloTimeBonusSeconds: -5.0,
            levelOverrides: [
                "1": .init(title: "   TURBO ROUND   ", totalFaces: 9999, motionSpeed: 5.0)
            ]
        )
        let clamped = base.applying(tuning: extreme)
        XCTAssertEqual(clamped.faceDiameterNormalized, 0.30, accuracy: 1e-6)
        XCTAssertEqual(clamped.soloTimeBonusSeconds, 1.0, accuracy: 1e-6)
        XCTAssertEqual(clamped.title, "TURBO ROUND")
        XCTAssertEqual(clamped.totalFaces, 260)
        XCTAssertEqual(clamped.motionSpeed, 0.35, accuracy: 1e-6)
    }

    @MainActor
    func testGitHubUpdaterDisplaysOTASHAAndFiresRevertCallback() throws {
        let store = OTAAssetStore(baseDirectory: tempDir, currentAppBuild: 1, bundledAssetVersion: 1)
        let cfgData = try JSONEncoder().encode(OTAGameConfig(schemaVersion: 1))
        let manifest = OTAManifestDTO(
            schemaVersion: 1,
            assetVersion: 2,
            minAppVersion: "1.0.0",
            files: [
                .init(
                    key: "game-config",
                    kind: "config",
                    path: "docs/game-config.json",
                    sha256: OTAAssetStore.sha256Hex(of: cfgData)
                )
            ]
        )
        _ = try store.stageAndActivate(
            manifest: manifest,
            payloads: ["game-config": cfgData],
            commitSHA: "a1b2c3d4e5f6",
            commitMessage: "Tune config",
            installedVersion: SemVer(major: 1, minor: 0, patch: 0, build: 1)
        )

        let updater = GitHubUpdater(otaStore: store)
        XCTAssertTrue(updater.installedBuildDisplayLabel.contains("GitHub #a1b2c3d"))
        XCTAssertNotNil(updater.makeRawGitHubURL(relativePath: "docs/game-config.json", cacheBust: 123))
        XCTAssertNil(updater.makeRawGitHubURL(relativePath: "../secret.json", cacheBust: 123))

        var callbackCount = 0
        updater.onOTAAssetsChanged = { callbackCount += 1 }
        updater.revertOTAUpdate()

        XCTAssertEqual(callbackCount, 1)
        XCTAssertNil(updater.activeOTAMetadata)
        XCTAssertTrue(updater.installedBuildDisplayLabel.contains("Bundled IPA"))
    }
}
