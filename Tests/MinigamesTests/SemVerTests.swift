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

        // 1. Without a fetched release IPA yet -> falls back cleanly to SideStore/AltStore source or GitHub releases
        let sideSource = updater.preferredUpdateURL(hasSideStore: true, hasAltStore: true, hasAltStoreClassic: true)
        XCTAssertTrue(sideSource.absoluteString.hasPrefix("sidestore://source?url="))
        XCTAssertFalse(sideSource.absoluteString.contains("apple-magnifier"))

        let altSource = updater.preferredUpdateURL(hasSideStore: false, hasAltStore: true, hasAltStoreClassic: true)
        XCTAssertTrue(altSource.absoluteString.hasPrefix("altstore://source?url="))

        let altClassicSource = updater.preferredUpdateURL(hasSideStore: false, hasAltStore: false, hasAltStoreClassic: true)
        XCTAssertTrue(altClassicSource.absoluteString.hasPrefix("altstore-classic://source?url="))

        let releasesFallback = updater.preferredUpdateURL(hasSideStore: false, hasAltStore: false, hasAltStoreClassic: false)
        XCTAssertTrue(releasesFallback.absoluteString.hasPrefix("https://github.com/"))

        // 2. With a real GitHub Release .ipa URL -> SideStore & AltStore get direct one-tap IPA install URLs!
        let fakeIPA = URL(string: "https://github.com/AndyChenHub/minigames/releases/download/v1.0.27/Minigames-1.0.27.ipa")!
        let fakeRelease = GitHubUpdateInfo(
            version: "1.0.27",
            buildNumber: 27,
            releaseNotes: "Test release",
            publishedDate: nil,
            ipaDownloadURL: fakeIPA,
            releasePageURL: updater.repoReleasesURL,
            sourceJSONURL: updater.sourceJSONURL
        )
        updater.setLatestReleaseForTesting(fakeRelease)

        let sideDirect = updater.preferredUpdateURL(hasSideStore: true, hasAltStore: true, hasAltStoreClassic: false)
        XCTAssertTrue(sideDirect.absoluteString.hasPrefix("sidestore://install?url=https%3A%2F%2F"))
        XCTAssertFalse(sideDirect.absoluteString.contains("apple-magnifier"))

        let altDirect = updater.preferredUpdateURL(hasSideStore: false, hasAltStore: true, hasAltStoreClassic: false)
        XCTAssertTrue(altDirect.absoluteString.hasPrefix("altstore://install?url=https%3A%2F%2F"))

        let directIPA = updater.preferredUpdateURL(hasSideStore: false, hasAltStore: false, hasAltStoreClassic: false)
        XCTAssertEqual(directIPA, fakeIPA)
    }
}
