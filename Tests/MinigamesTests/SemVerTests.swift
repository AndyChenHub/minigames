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
    func testOneTapPreferredUpdateURLPriority() {
        let updater = GitHubUpdater()

        // SideStore takes precedence over AltStore and Safari fallback
        let sideURL = updater.preferredUpdateURL(hasTrollStore: false, hasSideStore: true, hasAltStore: true)
        XCTAssertTrue(sideURL.absoluteString.hasPrefix("sidestore://source?url="))

        // AltStore used when SideStore is not installed
        let altURL = updater.preferredUpdateURL(hasTrollStore: false, hasSideStore: false, hasAltStore: true)
        XCTAssertTrue(altURL.absoluteString.hasPrefix("altstore://source?url="))

        // Direct GitHub fallback when no third-party store scheme is installed
        let directURL = updater.preferredUpdateURL(hasTrollStore: false, hasSideStore: false, hasAltStore: false)
        XCTAssertTrue(directURL.absoluteString.hasPrefix("https://github.com/"))
    }
}
