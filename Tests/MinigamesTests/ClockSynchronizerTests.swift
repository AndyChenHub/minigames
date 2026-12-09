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

    func testRejectsNegativeTransitAndBackwardClocks() async {
        let sync = ClockSynchronizer(maxSamples: 8)
        let baseline = await sync.recordSample(clientSendMs: 1_000, hostRecvMs: 6_002, hostSendMs: 6_003, clientRecvMs: 1_005)
        XCTAssertEqual(baseline.bestRttMs, 4)
        XCTAssertEqual(baseline.sampleCount, 1)

        // Host sojourn longer than client span (rawTransit = -8ms) must not poison anchor as 0ms RTT.
        let afterNegativeTransit = await sync.recordSample(clientSendMs: 2_000, hostRecvMs: 9_000, hostSendMs: 9_010, clientRecvMs: 2_002)
        XCTAssertEqual(afterNegativeTransit.bestRttMs, 4)
        XCTAssertEqual(afterNegativeTransit.sampleCount, 1)
        XCTAssertEqual(afterNegativeTransit.offsetMs, 5_000.0, accuracy: 0.5)

        // Backward client clock (t3 < t0) must also be rejected.
        let afterBackward = await sync.recordSample(clientSendMs: 3_000, hostRecvMs: 12_000, hostSendMs: 12_001, clientRecvMs: 2_980)
        XCTAssertEqual(afterBackward.bestRttMs, 4)
        XCTAssertEqual(afterBackward.sampleCount, 1)
        XCTAssertEqual(afterBackward.offsetMs, 5_000.0, accuracy: 0.5)
    }

    func testSpikeWindowPreservesLockedAnchorUntilSustainedRouteShift() async {
        let sync = ClockSynchronizer(maxSamples: 4)
        for i in 0..<3 {
            let t0 = Int64(1_000 + i * 100)
            _ = await sync.recordSample(clientSendMs: t0, hostRecvMs: t0 + 5_002, hostSendMs: t0 + 5_003, clientRecvMs: t0 + 5)
        }
        let locked = await sync.state()
        XCTAssertTrue(locked.isLocked)
        XCTAssertEqual(locked.bestRttMs, 4)

        // 3 transient 250ms skewed spikes must not evict the locked 4ms samples.
        for i in 0..<3 {
            let t0 = Int64(2_000 + i * 300)
            let updated = await sync.recordSample(clientSendMs: t0, hostRecvMs: t0 + 5_230, hostSendMs: t0 + 5_231, clientRecvMs: t0 + 251)
            XCTAssertEqual(updated.bestRttMs, 4)
            XCTAssertEqual(updated.latestRttMs, 250)
            XCTAssertEqual(updated.offsetMs, 5_000.0, accuracy: 0.5)
        }

        // 4th consecutive elevated sample indicates a genuine transport shift and adopts the new baseline.
        let shifted = await sync.recordSample(clientSendMs: 4_000, hostRecvMs: 9_100, hostSendMs: 9_101, clientRecvMs: 4_201)
        XCTAssertEqual(shifted.bestRttMs, 200)
        XCTAssertEqual(shifted.sampleCount, 1)
    }

    func testSequenceDeduplicationRejectsUnknownDuplicateAndMismatchedPongs() async {
        let sync = ClockSynchronizer()
        await sync.registerOutgoingPing(seq: 7, sentMs: 4_000)

        let unknown = await sync.recordSample(seq: 99, clientSendMs: 4_000, hostRecvMs: 9_002, hostSendMs: 9_002, clientRecvMs: 4_004)
        XCTAssertNil(unknown)

        let mismatched = await sync.recordSample(seq: 7, clientSendMs: 3_999, hostRecvMs: 9_002, hostSendMs: 9_002, clientRecvMs: 4_004)
        XCTAssertNil(mismatched)

        await sync.registerOutgoingPing(seq: 8, sentMs: 5_000)
        let accepted = await sync.recordSample(seq: 8, clientSendMs: 5_000, hostRecvMs: 10_002, hostSendMs: 10_002, clientRecvMs: 5_004)
        XCTAssertEqual(accepted?.bestRttMs, 4)

        // Replay of the already-consumed seq=8 pong must be dropped.
        let duplicate = await sync.recordSample(seq: 8, clientSendMs: 5_000, hostRecvMs: 20_002, hostSendMs: 20_002, clientRecvMs: 5_004)
        XCTAssertNil(duplicate)
    }
}
