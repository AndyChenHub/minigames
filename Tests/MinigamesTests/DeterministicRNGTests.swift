import XCTest
@testable import Minigames

final class DeterministicRNGTests: XCTestCase {
    func testSplitMix64IsDeterministicAcrossInstances() {
        var rngA = SplitMix64(seed: 0xDEAD_BEEF_CAFE_BABE)
        var rngB = SplitMix64(seed: 0xDEAD_BEEF_CAFE_BABE)

        for _ in 0..<200 {
            XCTAssertEqual(rngA.nextUInt64(), rngB.nextUInt64())
        }

        let source = Array(0..<25)
        XCTAssertEqual(rngA.shuffled(source), rngB.shuffled(source))
    }

    func testTriangleWaveBoundsAndSymmetry() {
        let minB = 0.1
        let maxB = 0.9
        for step in -200...500 {
            let v = Double(step) * 0.037
            let reflected = DeterministicMath.triangleWave(value: v, minBound: minB, maxBound: maxB)
            XCTAssertGreaterThanOrEqual(reflected, minB - 1e-9)
            XCTAssertLessThanOrEqual(reflected, maxB + 1e-9)
        }

        // Exact reflection checks
        XCTAssertEqual(DeterministicMath.triangleWave(value: 0.1, minBound: 0.1, maxBound: 0.9), 0.1, accuracy: 1e-9)
        XCTAssertEqual(DeterministicMath.triangleWave(value: 0.9, minBound: 0.1, maxBound: 0.9), 0.9, accuracy: 1e-9)
        XCTAssertEqual(DeterministicMath.triangleWave(value: 1.1, minBound: 0.1, maxBound: 0.9), 0.7, accuracy: 1e-9)
        XCTAssertEqual(DeterministicMath.triangleWave(value: 1.7, minBound: 0.1, maxBound: 0.9), 0.1, accuracy: 1e-9)
    }

    func testWrapBounds() {
        for step in -100...300 {
            let v = Double(step) * 0.13
            let wrapped = DeterministicMath.wrap(value: v, minBound: -0.2, maxBound: 1.2)
            XCTAssertGreaterThanOrEqual(wrapped, -0.2 - 1e-9)
            XCTAssertLessThan(wrapped, 1.2 + 1e-9)
        }
    }
}
