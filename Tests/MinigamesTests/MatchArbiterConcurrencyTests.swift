import XCTest
@testable import Minigames

private actor ResolutionRecorder {
    private(set) var resolutions: [RoundResolutionPayload] = []

    func record(_ payload: RoundResolutionPayload) {
        resolutions.append(payload)
    }

    func count() -> Int {
        resolutions.count
    }

    func first() -> RoundResolutionPayload? {
        resolutions.first
    }
}

final class MatchArbiterConcurrencyTests: XCTestCase {
    func testHighConcurrencyClaimStormProducesExactlyOneWinner() async throws {
        let arbiter = MatchArbiter(fairnessWindowMs: 40)
        let recorder = ResolutionRecorder()
        await arbiter.setResolutionHandler { resolution in
            await recorder.record(resolution)
        }

        let players = (0..<8).map { i in
            PlayerProfile(id: "player-\(i)", displayName: "Player \(i)", isHost: i == 0)
        }

        _ = await arbiter.startMatch(epoch: 42, totalRounds: 5, players: players)

        let round = RoundDescriptor(
            epoch: 42,
            roundIndex: 0,
            totalRounds: 5,
            level: 2,
            boardSeed: 12345,
            deckFaceIds: ["a", "b", "c"],
            targetFaceId: "b",
            hostStartUptimeMs: MonotonicClock.nowMs(),
            timeLimitSeconds: 20.0
        )
        await arbiter.beginRound(round, enableAutoTimeout: false)

        // Fire 64 concurrent tap claims across all 8 players (8 duplicate/racing tasks per player!)
        // Player 5 has the fastest true synced reaction time (310ms).
        await withTaskGroup(of: Void.self) { group in
            for burst in 0..<64 {
                let playerIndex = burst % 8
                let reactionMs = (playerIndex == 5) ? 310 : (450 + playerIndex * 35)
                group.addTask {
                    let claim = TapClaimPayload(
                        epoch: 42,
                        roundIndex: 0,
                        playerId: "player-\(playerIndex)",
                        normalizedX: 0.5,
                        normalizedY: 0.5,
                        syncedElapsedMs: reactionMs
                    )
                    _ = await arbiter.submitTapClaim(claim, hostElapsedMs: 600) { _, _, _, _ in
                        true
                    }
                }
            }
        }

        // Wait cleanly past the 40ms fairness tie-break window (tolerant of busy CI runners)
        for _ in 0..<25 {
            if await recorder.count() > 0 { break }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        try await Task.sleep(nanoseconds: 60_000_000)

        let count = await recorder.count()
        XCTAssertEqual(count, 1, "Arbiter must commit strictly ONE winner per round under concurrency!")

        let maybeResolution = await recorder.first()
        let resolution = try XCTUnwrap(maybeResolution)
        XCTAssertEqual(resolution.winnerPlayerId, "player-5")
        XCTAssertEqual(resolution.winningReactionMs, 310)
        XCTAssertGreaterThan(resolution.pointsAwarded, 0)
    }

    func testFairnessWindowAwardsFasterClientWhoArrivedSlightlyLater() async throws {
        let arbiter = MatchArbiter(fairnessWindowMs: 50)
        let recorder = ResolutionRecorder()
        await arbiter.setResolutionHandler { resolution in
            await recorder.record(resolution)
        }

        let players = [
            PlayerProfile(id: "host", displayName: "Host", isHost: true),
            PlayerProfile(id: "guest", displayName: "Guest", isHost: false)
        ]
        _ = await arbiter.startMatch(epoch: 7, totalRounds: 3, players: players)

        let round = RoundDescriptor(
            epoch: 7,
            roundIndex: 0,
            totalRounds: 3,
            level: 1,
            boardSeed: 99,
            deckFaceIds: ["a", "b"],
            targetFaceId: "a",
            hostStartUptimeMs: MonotonicClock.nowMs(),
            timeLimitSeconds: 20.0
        )
        await arbiter.beginRound(round, enableAutoTimeout: false)

        // Host taps at 820ms and submits immediately
        let hostOutcome = await arbiter.submitTapClaim(
            TapClaimPayload(epoch: 7, roundIndex: 0, playerId: "host", normalizedX: 0.5, normalizedY: 0.5, syncedElapsedMs: 820),
            hostElapsedMs: 825
        ) { _, _, _, _ in true }
        XCTAssertEqual(hostOutcome, .acceptedPendingTieBreak)

        // Guest actually tapped faster (795ms) and packet arrives 15ms later over Wi-Fi!
        try await Task.sleep(nanoseconds: 15_000_000)
        let guestOutcome = await arbiter.submitTapClaim(
            TapClaimPayload(epoch: 7, roundIndex: 0, playerId: "guest", normalizedX: 0.5, normalizedY: 0.5, syncedElapsedMs: 795),
            hostElapsedMs: 840
        ) { _, _, _, _ in true }

        // Since both players (2/2) have claimed, arbiter resolves immediately!
        if case .resolvedImmediately(let resolution) = guestOutcome {
            XCTAssertEqual(resolution.winnerPlayerId, "guest")
            XCTAssertEqual(resolution.winningReactionMs, 795)
        } else {
            XCTFail("Expected immediate resolution once all players submitted valid claims")
        }
        let recordedCount = await recorder.count()
        XCTAssertEqual(recordedCount, 1)
    }

    func testStaleEpochAndWrongTapHandling() async {
        let arbiter = MatchArbiter(fairnessWindowMs: 0)
        let players = [PlayerProfile(id: "p1", displayName: "P1", isHost: true)]
        _ = await arbiter.startMatch(epoch: 10, totalRounds: 3, players: players)

        let round = RoundDescriptor(
            epoch: 10,
            roundIndex: 0,
            totalRounds: 3,
            level: 1,
            boardSeed: 55,
            deckFaceIds: ["a", "b"],
            targetFaceId: "a",
            hostStartUptimeMs: MonotonicClock.nowMs(),
            timeLimitSeconds: 20.0
        )
        await arbiter.beginRound(round, enableAutoTimeout: false)

        // Stale epoch must be ignored
        let stale = await arbiter.submitTapClaim(
            TapClaimPayload(epoch: 9, roundIndex: 0, playerId: "p1", normalizedX: 0.5, normalizedY: 0.5, syncedElapsedMs: 100),
            hostElapsedMs: 100
        ) { _, _, _, _ in true }
        XCTAssertEqual(stale, .ignoredStaleOrResolved)

        // Wrong tap increments wrongTaps without ending the round
        let wrong = await arbiter.submitTapClaim(
            TapClaimPayload(epoch: 10, roundIndex: 0, playerId: "p1", normalizedX: 0.1, normalizedY: 0.1, syncedElapsedMs: 200),
            hostElapsedMs: 200
        ) { _, _, _, _ in false }
        if case .wrongTap(let standings) = wrong {
            XCTAssertEqual(standings.first?.wrongTaps, 1)
            XCTAssertEqual(standings.first?.score, 0)
        } else {
            XCTFail("Expected wrongTap outcome")
        }

        // Subsequent correct tap still succeeds on the same round
        let right = await arbiter.submitTapClaim(
            TapClaimPayload(epoch: 10, roundIndex: 0, playerId: "p1", normalizedX: 0.5, normalizedY: 0.5, syncedElapsedMs: 500),
            hostElapsedMs: 500
        ) { _, _, _, _ in true }
        if case .resolvedImmediately(let res) = right {
            XCTAssertEqual(res.winnerPlayerId, "p1")
        } else {
            XCTFail("Expected round to still be winnable after a wrong tap")
        }
    }

    func testRemovingSoleTieBreakCandidateKeepsRoundActiveForSurvivors() async throws {
        let arbiter = MatchArbiter(fairnessWindowMs: 100)
        let recorder = ResolutionRecorder()
        await arbiter.setResolutionHandler { resolution in
            await recorder.record(resolution)
        }

        let players = [
            PlayerProfile(id: "p1", displayName: "LeavingHost", isHost: true),
            PlayerProfile(id: "p2", displayName: "Survivor", isHost: false)
        ]
        _ = await arbiter.startMatch(epoch: 88, totalRounds: 3, players: players)

        let round = RoundDescriptor(
            epoch: 88,
            roundIndex: 0,
            totalRounds: 3,
            level: 1,
            boardSeed: 12,
            deckFaceIds: ["a", "b"],
            targetFaceId: "a",
            hostStartUptimeMs: MonotonicClock.nowMs(),
            timeLimitSeconds: 20.0
        )
        await arbiter.beginRound(round, enableAutoTimeout: false)

        let first = await arbiter.submitTapClaim(
            TapClaimPayload(epoch: 88, roundIndex: 0, playerId: "p1", normalizedX: 0.5, normalizedY: 0.5, syncedElapsedMs: 400),
            hostElapsedMs: 405
        ) { _, _, _, _ in true }
        XCTAssertEqual(first, .acceptedPendingTieBreak)

        let updatedStandings = await arbiter.removePlayer(playerId: "p1")
        XCTAssertEqual(updatedStandings.map(\.playerId), ["p2"])

        // Wait past the cancelled tie-break window: no nameless winner should be emitted.
        try await Task.sleep(nanoseconds: 140_000_000)
        let prematureCount = await recorder.count()
        XCTAssertEqual(prematureCount, 0)

        // Remaining player can still complete and win the round cleanly.
        let survivorOutcome = await arbiter.submitTapClaim(
            TapClaimPayload(epoch: 88, roundIndex: 0, playerId: "p2", normalizedX: 0.5, normalizedY: 0.5, syncedElapsedMs: 700),
            hostElapsedMs: 710
        ) { _, _, _, _ in true }
        if case .resolvedImmediately(let resolution) = survivorOutcome {
            XCTAssertEqual(resolution.winnerPlayerId, "p2")
            XCTAssertEqual(resolution.winnerDisplayName, "Survivor")
            XCTAssertGreaterThan(resolution.pointsAwarded, 0)
        } else {
            XCTFail("Expected survivor's valid claim to resolve immediately")
        }
    }

    func testDuplicatePlayerIdsAndLowerBoundReactionClamp() async {
        let arbiter = MatchArbiter(fairnessWindowMs: 0)
        let players = [
            PlayerProfile(id: "dup", displayName: "Old", isHost: true),
            PlayerProfile(id: "dup", displayName: "Latest", isHost: true)
        ]
        let initial = await arbiter.startMatch(epoch: 91, totalRounds: 2, players: players)
        XCTAssertEqual(initial.count, 1)
        XCTAssertEqual(initial.first?.displayName, "Latest")

        let round = RoundDescriptor(
            epoch: 91,
            roundIndex: 0,
            totalRounds: 2,
            level: 1,
            boardSeed: 3,
            deckFaceIds: ["a"],
            targetFaceId: "a",
            hostStartUptimeMs: MonotonicClock.nowMs(),
            timeLimitSeconds: 20.0
        )
        await arbiter.beginRound(round, enableAutoTimeout: false)

        let outcome = await arbiter.submitTapClaim(
            TapClaimPayload(epoch: 91, roundIndex: 0, playerId: "dup", normalizedX: 0.5, normalizedY: 0.5, syncedElapsedMs: 10),
            hostElapsedMs: 1_000,
            maxClaimTransitMs: 120
        ) { _, _, _, _ in true }

        if case .resolvedImmediately(let resolution) = outcome {
            XCTAssertEqual(resolution.winningReactionMs, 880)
        } else {
            XCTFail("Expected immediate clamped resolution")
        }
    }
}
