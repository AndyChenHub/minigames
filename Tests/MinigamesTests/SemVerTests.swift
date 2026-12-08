import XCTest
@testable import Minigames

final class SemVerTests: XCTestCase {
    func testSemVerParsingAndOrdering() {
        let v100 = SemVer(parsing: "v1.0.0", build: 1)!
        let v100b2 = SemVer(parsing: "1.0.0+2")!
        let v101 = SemVer(parsing: "v1.0.1", build: 1)!
        let v120 = SemVer(parsing: "1.2", build: 1)!
        let v200 = SemVer(parsing: "2.0.0", build: 1)!

        XCTAssertLessThan(v100, v100b2)
        XCTAssertLessThan(v100b2, v101)
        XCTAssertLessThan(v101, v120)
        XCTAssertLessThan(v120, v200)
        XCTAssertNil(SemVer(parsing: "not-a-version"))
    }

    @MainActor
    func testOneTapPreferredUpdateURLPriorityAndNeverOpensMagnifier() {
        let updater = GitHubUpdater()

        // Info.plist must never query apple-magnifier (which opens Apple's stock Magnifier app on iOS)
        let schemes = Bundle.main.object(forInfoDictionaryKey: "LSApplicationQueriesSchemes") as? [String] ?? []
        XCTAssertFalse(schemes.contains("apple-magnifier"), "Must never probe apple-magnifier:// on iOS")
        XCTAssertTrue(schemes.contains("flarestore"), "FlareStore scheme should be registered for signer detection")
        XCTAssertTrue(schemes.contains("livecontainer"), "LiveContainer scheme should be registered")
        XCTAssertTrue(schemes.contains("feather"), "Feather scheme should be registered")

        // 1. Without a fetched release IPA yet -> falls back cleanly to SideStore/AltStore source or GitHub releases
        let sideSource = updater.preferredUpdateURL(
            hasSideStore: true, hasAltStore: true, hasAltStoreClassic: true, hasLiveContainer: false, hasFeather: false
        )
        XCTAssertTrue(sideSource.absoluteString.hasPrefix("sidestore://source?url="))
        XCTAssertFalse(sideSource.absoluteString.contains("apple-magnifier"))

        let altSource = updater.preferredUpdateURL(
            hasSideStore: false, hasAltStore: true, hasAltStoreClassic: true, hasLiveContainer: false, hasFeather: false
        )
        XCTAssertTrue(altSource.absoluteString.hasPrefix("altstore://source?url="))

        let altClassicSource = updater.preferredUpdateURL(
            hasSideStore: false, hasAltStore: false, hasAltStoreClassic: true, hasLiveContainer: false, hasFeather: false
        )
        XCTAssertTrue(altClassicSource.absoluteString.hasPrefix("altstore-classic://source?url="))

        let releasesFallback = updater.preferredUpdateURL(
            hasSideStore: false, hasAltStore: false, hasAltStoreClassic: false, hasLiveContainer: false, hasFeather: false
        )
        XCTAssertTrue(releasesFallback.absoluteString.hasPrefix("https://github.com/"))

        // 2. With an unsigned GitHub Release .ipa URL -> direct install schemes OR in-app download + Open-In FlareStore!
        let fakeIPA = URL(string: "https://github.com/AndyChenHub/minigames/releases/download/v1.0.34/Minigames-1.0.34.ipa")!
        let unsignedRelease = GitHubUpdateInfo(
            version: "1.0.34",
            buildNumber: 34,
            releaseNotes: "Test unsigned release",
            publishedDate: nil,
            ipaDownloadURL: fakeIPA,
            otaManifestURL: nil,
            releasePageURL: updater.repoReleasesURL,
            sourceJSONURL: updater.sourceJSONURL
        )
        updater.setLatestReleaseForTesting(unsignedRelease)

        let sideDirect = updater.preferredUpdateURL(hasSideStore: true, hasAltStore: true, hasAltStoreClassic: false, hasLiveContainer: false, hasFeather: false)
        XCTAssertTrue(sideDirect.absoluteString.hasPrefix("sidestore://install?url=https%3A%2F%2F"))

        let altDirect = updater.preferredUpdateURL(hasSideStore: false, hasAltStore: true, hasAltStoreClassic: false, hasLiveContainer: false, hasFeather: false)
        XCTAssertTrue(altDirect.absoluteString.hasPrefix("altstore://install?url=https%3A%2F%2F"))

        let altClassicDirect = updater.preferredUpdateURL(hasSideStore: false, hasAltStore: false, hasAltStoreClassic: true, hasLiveContainer: false, hasFeather: false)
        XCTAssertTrue(altClassicDirect.absoluteString.hasPrefix("altstore-classic://install?url=https%3A%2F%2F"))

        let liveDirect = updater.preferredUpdateURL(hasSideStore: false, hasAltStore: false, hasAltStoreClassic: false, hasLiveContainer: true, hasFeather: false)
        XCTAssertTrue(liveDirect.absoluteString.hasPrefix("livecontainer://install?url=https%3A%2F%2F"))

        let featherDirect = updater.preferredUpdateURL(hasSideStore: false, hasAltStore: false, hasAltStoreClassic: false, hasLiveContainer: false, hasFeather: true)
        XCTAssertTrue(featherDirect.absoluteString.hasPrefix("feather://install/https%3A%2F%2F"))

        // FlareStore (unsigned build) resolves to verified in-app download + Open-In handoff instead of Safari dump
        let flareRoute = updater.preferredInstallRoute(
            hasSideStore: false, hasAltStore: false, hasAltStoreClassic: false, hasLiveContainer: false, hasFeather: false, hasFlareStore: true
        )
        XCTAssertEqual(flareRoute, .inAppDownloadAndOpenIn(ipaURL: fakeIPA, detectedSignerName: "FlareStore"))

        // 3. With a signed OTA manifest.plist URL -> native iOS itms-services:// takes top priority!
        let fakeManifest = URL(string: "https://andychenhub.github.io/minigames/manifest.plist")!
        let signedRelease = GitHubUpdateInfo(
            version: "1.0.34",
            buildNumber: 34,
            releaseNotes: "Test signed OTA release",
            publishedDate: nil,
            ipaDownloadURL: fakeIPA,
            otaManifestURL: fakeManifest,
            releasePageURL: updater.repoReleasesURL,
            sourceJSONURL: updater.sourceJSONURL
        )
        updater.setLatestReleaseForTesting(signedRelease)

        let otaRoute = updater.preferredInstallRoute(
            hasSideStore: true, hasAltStore: true, hasAltStoreClassic: true, hasLiveContainer: true, hasFeather: true, hasFlareStore: true
        )
        if case .nativeOTA(let url) = otaRoute {
            XCTAssertTrue(url.absoluteString.hasPrefix("itms-services://?action=download-manifest&url=https%3A%2F%2F"))
        } else {
            XCTFail("Signed release with otaManifestURL must prioritize native iOS OTA install")
        }
    }
}
