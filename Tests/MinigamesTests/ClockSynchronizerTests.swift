import XCTest
@testable import Minigames

final class ClockSynchronizerTests: XCTestCase {
    func testNTPMinRTTFiltersJitterSpikes() async {
        let sync = ClockSynchronizer(maxSamples: 8)

        // True clock offset: host = local + 5000ms
        // Sample 1: crisp symmetric 4ms RTT -> exact offset +5000ms
        _ = await sync.recordSample(clientSendMs: 1000, hostRecvMs: 6002, hostSendMs: 6003, clientRecvMs: 1005)

        // Sample 2: noisy asymmetric Wi-Fi spike (200ms RTT, skewed offset)
        let afterSpike = await sync.recordSample(clientSendMs: 2000, hostRecvMs: 7180, hostSendMs: 7181, clientRecvMs: 2201)

        XCTAssertTrue(afterSpike.isSynced)
        XCTAssertEqual(afterSpike.bestRttMs, 4)
        XCTAssertEqual(afterSpike.offsetMs, 5000.0, accuracy: 1.0)

        let hostTime = await sync.toHostTimeMs(10_000)
        XCTAssertEqual(hostTime, 15_000)

        let roundTripLocal = await sync.toLocalTimeMs(hostTime)
        XCTAssertEqual(roundTripLocal, 10_000)
    }
}
