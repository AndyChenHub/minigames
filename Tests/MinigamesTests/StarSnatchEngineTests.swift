import XCTest
@testable import Minigames

private actor SnatchOutcomeRecorder {
    private(set) var outcomes: [SnatchRoundOutcome] = []
    private(set) var finishes: [(UInt64, [SnatchPlayerScore])] = []

    func recordOutcome(_ outcome: SnatchRoundOutcome) {
        outcomes.append(outcome)
    }

    func recordFinish(epoch: UInt64, standings: [SnatchPlayerScore]) {
        finishes.append((epoch, standings))
    }

    func outcomeCount() -> Int { outcomes.count }
    func lastOutcome() -> SnatchRoundOutcome? { outcomes.last }
    func finishCount() -> Int { finishes.count }
    func firstFinish() -> (UInt64, [SnatchPlayerScore])? { finishes.first }
}

final class StarSnatchEngineTests: XCTestCase {
    func testRoundGenerationDeterminismCueBoundsAndFinalMultiplier() {
        for difficulty in 1...2 {
            for round in 0..<7 {
                let a = StarSnatchEngine.generateRound(
                    epoch: 42,
                    roundIndex: round,
                    totalRounds: 7,
                    seed: 0x5354_4152_CAFE_BEEF,
                    difficulty: difficulty,
                    hostStartUptimeMs: 10_000,
                    leadInMs: round == 0 ? 3_000 : 650,
                    isSolo: false
                )
                let b = StarSnatchEngine.generateRound(
                    epoch: 42,
                    roundIndex: round,
                    totalRounds: 7,
                    seed: 0x5354_4152_CAFE_BEEF,
                    difficulty: difficulty,
                    hostStartUptimeMs: 10_000,
                    leadInMs: round == 0 ? 3_000 : 650,
                    isSolo: false
                )
                XCTAssertEqual(a, b)
                XCTAssertGreaterThanOrEqual(a.cueDelayMs, StarSnatchEngine.minCueDelayMs)
                XCTAssertLessThanOrEqual(a.cueDelayMs, StarSnatchEngine.maxCueDelayMs)
                XCTAssertEqual(a.isFinalMultiplier, round == 6)

                let solo = StarSnatchEngine.generateRound(
                    epoch: 42,
                    roundIndex: round,
                    totalRounds: 7,
                    seed: 0x5354_4152_CAFE_BEEF,
                    difficulty: difficulty,
                    hostStartUptimeMs: 10_000,
                    leadInMs: 650,
                    isSolo: true
                )
                XCTAssertFalse(solo.isFinalMultiplier, "Solo rounds should never apply multiplayer final multiplier")
            }
        }
    }

    func testFeintCountsAndMinimumClearGapsForNormalAndHard() {
        for seedOffset in UInt64(1)...60 {
            let seed = seedOffset &* 0x9E37_79B9_7F4A_7C15
            for round in 0..<8 {
                let normal = StarSnatchEngine.generateRound(
                    epoch: 1,
                    roundIndex: round,
                    totalRounds: 8,
                    seed: seed,
                    difficulty: 1,
                    hostStartUptimeMs: 5_000,
                    leadInMs: 650
                )
                if round == 0 {
                    XCTAssertTrue(normal.feints.isEmpty, "Normal round 1 must have zero feints")
                } else {
                    XCTAssertLessThanOrEqual(normal.feints.count, 1)
                }
                assertFeintSpacing(normal, minGapMs: StarSnatchEngine.normalMinClearGapMs)

                let hard = StarSnatchEngine.generateRound(
                    epoch: 1,
                    roundIndex: round,
                    totalRounds: 8,
                    seed: seed,
                    difficulty: 2,
                    hostStartUptimeMs: 5_000,
                    leadInMs: 650
                )
                XCTAssertGreaterThanOrEqual(hard.feints.count, 1, "Hard rounds must include at least 1 feint")
                XCTAssertLessThanOrEqual(hard.feints.count, 2, "Hard rounds must include at most 2 feints")
                assertFeintSpacing(hard, minGapMs: StarSnatchEngine.hardMinClearGapMs)
            }
        }
    }

    func testSoloTargetWindowCurveAndFloors() {
        XCTAssertEqual(StarSnatchEngine.soloTargetWindowMs(forRoundIndex: 0, difficulty: 1), 520)
        XCTAssertEqual(StarSnatchEngine.soloTargetWindowMs(forRoundIndex: 1, difficulty: 1), 475)
        XCTAssertEqual(StarSnatchEngine.soloTargetWindowMs(forRoundIndex: 6, difficulty: 1), 250)
        XCTAssertEqual(StarSnatchEngine.soloTargetWindowMs(forRoundIndex: 7, difficulty: 1), 210)
        XCTAssertEqual(StarSnatchEngine.soloTargetWindowMs(forRoundIndex: 25, difficulty: 1), 210)

        XCTAssertEqual(StarSnatchEngine.soloTargetWindowMs(forRoundIndex: 0, difficulty: 2), 390)
        XCTAssertEqual(StarSnatchEngine.soloTargetWindowMs(forRoundIndex: 1, difficulty: 2), 350)
        XCTAssertEqual(StarSnatchEngine.soloTargetWindowMs(forRoundIndex: 5, difficulty: 2), 190)
        XCTAssertEqual(StarSnatchEngine.soloTargetWindowMs(forRoundIndex: 6, difficulty: 2), 170)
        XCTAssertEqual(StarSnatchEngine.soloTargetWindowMs(forRoundIndex: 25, difficulty: 2), 170)
    }

    func testGraceWindowRanksFasterHigherRttGuestAboveSlowerHost() async throws {
        let arbiter = StarSnatchArbiter(graceWindowMs: 160, roundTimeoutMs: 5_000)
        let recorder = SnatchOutcomeRecorder()
        await arbiter.setRoundResolvedHandler { outcome in
            await recorder.recordOutcome(outcome)
        }

        let players = [
            PlayerProfile(id: "host", displayName: "Mario", character: .mario, isHost: true),
            PlayerProfile(id: "guest", displayName: "Luigi", character: .luigi, isHost: false)
        ]
        _ = await arbiter.startMatch(epoch: 10, config: StarSnatchConfig(difficulty: 1, totalRounds: 5), seed: 77, players: players)

        let descriptor = SnatchRoundDescriptor(
            epoch: 10,
            roundIndex: 0,
            totalRounds: 5,
            seed: 77,
            hostStartUptimeMs: 1_000,
            cueDelayMs: 2_000,
            feints: [],
            leadInMs: 0,
            isFinalMultiplier: false
        )
        _ = await arbiter.openRound(descriptor, enableAutoTimeout: false)
        let cueHostMs: Int64 = 3_000

        // Host arrives first at +220 ms (0 ms network RTT)
        let hostResult = await arbiter.submitClaim(
            SnatchClaimPayload(epoch: 10, roundIndex: 0, playerId: "host", syncedReactionMs: 220),
            senderPlayerId: "host",
            receivedAtHostMs: cueHostMs + 220
        )
        XCTAssertEqual(hostResult, .accepted)

        // Guest tapped faster at 175 ms and arrived 45 ms after host (+265 ms host uptime, inside 160 ms grace)
        let guestResult = await arbiter.submitClaim(
            SnatchClaimPayload(epoch: 10, roundIndex: 0, playerId: "guest", syncedReactionMs: 175),
            senderPlayerId: "guest",
            receivedAtHostMs: cueHostMs + 265
        )
        guard case .resolvedImmediately(let outcome) = guestResult else {
            return XCTFail("Expected immediate resolution once all connected peers submitted claims")
        }

        XCTAssertEqual(outcome.winnerPlayerId, "guest")
        XCTAssertEqual(outcome.winnerReactionMs, 175)
        XCTAssertEqual(outcome.winnerPoints, StarSnatchEngine.firstPlacePoints(reactionMs: 175, newStreak: 1, isFinalMultiplier: false))
        XCTAssertEqual(outcome.runnerUpPlayerId, "host")
        XCTAssertEqual(outcome.runnerUpGapMs, 45)
        XCTAssertEqual(outcome.runnerUpPoints, 100)
        XCTAssertFalse(outcome.allFouled)

        let emittedCount = await recorder.outcomeCount()
        XCTAssertEqual(emittedCount, 1)
    }

    func testClockSkewLowerAndUpperClampAndSpoofRejection() async throws {
        // Pure clamp helper checks
        XCTAssertEqual(StarSnatchEngine.clampSyncedReactionMs(-25, arrivalElapsedMs: 200), 50)
        XCTAssertEqual(StarSnatchEngine.clampSyncedReactionMs(12, arrivalElapsedMs: 200), 50)
        XCTAssertEqual(StarSnatchEngine.clampSyncedReactionMs(900, arrivalElapsedMs: 180), 220)
        XCTAssertEqual(StarSnatchEngine.clampSyncedReactionMs(300, arrivalElapsedMs: -100), 50)

        let arbiter = StarSnatchArbiter(graceWindowMs: 160, roundTimeoutMs: 5_000)
        let players = [
            PlayerProfile(id: "p1", displayName: "Peach", character: .peach, isHost: true),
            PlayerProfile(id: "p2", displayName: "Yoshi", character: .yoshi, isHost: false)
        ]
        _ = await arbiter.startMatch(epoch: 20, config: StarSnatchConfig(difficulty: 1, totalRounds: 5), seed: 88, players: players)
        let descriptor = SnatchRoundDescriptor(
            epoch: 20,
            roundIndex: 0,
            totalRounds: 5,
            seed: 88,
            hostStartUptimeMs: 2_000,
            cueDelayMs: 2_000,
            feints: [],
            leadInMs: 0,
            isFinalMultiplier: false
        )
        _ = await arbiter.openRound(descriptor, enableAutoTimeout: false)
        let cueHostMs: Int64 = 4_000

        // Spoofed sender mismatch must be ignored
        let spoof = await arbiter.submitClaim(
            SnatchClaimPayload(epoch: 20, roundIndex: 0, playerId: "p1", syncedReactionMs: 80),
            senderPlayerId: "p2",
            receivedAtHostMs: cueHostMs + 100
        )
        XCTAssertEqual(spoof, .ignored)

        // p1 reports 5 ms (clamped up to 50 ms)
        _ = await arbiter.submitClaim(
            SnatchClaimPayload(epoch: 20, roundIndex: 0, playerId: "p1", syncedReactionMs: 5),
            senderPlayerId: "p1",
            receivedAtHostMs: cueHostMs + 150
        )
        // p2 reports 950 ms but arrived at +180 ms (clamped down to 220 ms)
        let second = await arbiter.submitClaim(
            SnatchClaimPayload(epoch: 20, roundIndex: 0, playerId: "p2", syncedReactionMs: 950),
            senderPlayerId: "p2",
            receivedAtHostMs: cueHostMs + 180
        )
        guard case .resolvedImmediately(let outcome) = second else {
            return XCTFail("Expected resolution after second claim")
        }
        XCTAssertEqual(outcome.winnerPlayerId, "p1")
        XCTAssertEqual(outcome.winnerReactionMs, 50)
        XCTAssertEqual(outcome.runnerUpPlayerId, "p2")
        XCTAssertEqual(outcome.runnerUpGapMs, 170)
    }

    func testAllPlayersFouledResolvesAndFloorsScoreAtZero() async throws {
        let arbiter = StarSnatchArbiter(graceWindowMs: 160, roundTimeoutMs: 5_000)
        let recorder = SnatchOutcomeRecorder()
        await arbiter.setRoundResolvedHandler { outcome in
            await recorder.recordOutcome(outcome)
        }

        let players = [
            PlayerProfile(id: "p1", displayName: "Mario", character: .mario, isHost: true),
            PlayerProfile(id: "p2", displayName: "Luigi", character: .luigi, isHost: false)
        ]
        _ = await arbiter.startMatch(epoch: 30, config: StarSnatchConfig(difficulty: 1, totalRounds: 5), seed: 99, players: players)
        _ = await arbiter.beginRound(roundIndex: 0, hostStartUptimeMs: 1_000, leadInMs: 0, enableAutoTimeout: false)

        let firstFoul = await arbiter.recordFoul(epoch: 30, roundIndex: 0, playerId: "p1")
        guard case .recorded(let afterFirst, let firstAllFouled) = firstFoul else {
            return XCTFail("Expected first foul to be recorded")
        }
        XCTAssertFalse(firstAllFouled)
        XCTAssertEqual(afterFirst.first(where: { $0.playerId == "p1" })?.score, 0)
        XCTAssertEqual(afterFirst.first(where: { $0.playerId == "p1" })?.fouls, 1)

        // Duplicate foul from locked-out player is ignored
        let duplicateFoul = await arbiter.recordFoul(epoch: 30, roundIndex: 0, playerId: "p1")
        XCTAssertEqual(duplicateFoul, .ignored)

        let secondFoul = await arbiter.recordFoul(epoch: 30, roundIndex: 0, playerId: "p2")
        guard case .recorded(_, let secondAllFouled) = secondFoul else {
            return XCTFail("Expected second foul to be recorded")
        }
        XCTAssertTrue(secondAllFouled)

        let maybeOutcome = await recorder.lastOutcome()
        let outcome = try XCTUnwrap(maybeOutcome)
        XCTAssertTrue(outcome.allFouled)
        XCTAssertNil(outcome.winnerPlayerId)
        XCTAssertTrue(outcome.standings.allSatisfy { $0.score == 0 && $0.fouls == 1 })
    }

    func testFinalDuelMultiplierScalesFirstAndSecondPlacePoints() async throws {
        let arbiter = StarSnatchArbiter(graceWindowMs: 160, roundTimeoutMs: 5_000)
        let players = [
            PlayerProfile(id: "p1", displayName: "Mario", character: .mario, isHost: true),
            PlayerProfile(id: "p2", displayName: "Peach", character: .peach, isHost: false)
        ]
        _ = await arbiter.startMatch(epoch: 40, config: StarSnatchConfig(difficulty: 2, totalRounds: 5), seed: 123, players: players)

        let finalRound = SnatchRoundDescriptor(
            epoch: 40,
            roundIndex: 4,
            totalRounds: 5,
            seed: 123,
            hostStartUptimeMs: 1_000,
            cueDelayMs: 2_000,
            feints: [],
            leadInMs: 0,
            isFinalMultiplier: true
        )
        _ = await arbiter.openRound(finalRound, enableAutoTimeout: false)

        _ = await arbiter.submitClaim(
            SnatchClaimPayload(epoch: 40, roundIndex: 4, playerId: "p1", syncedReactionMs: 200),
            senderPlayerId: "p1",
            receivedAtHostMs: 3_200
        )
        let result = await arbiter.submitClaim(
            SnatchClaimPayload(epoch: 40, roundIndex: 4, playerId: "p2", syncedReactionMs: 240),
            senderPlayerId: "p2",
            receivedAtHostMs: 3_240
        )
        guard case .resolvedImmediately(let outcome) = result else {
            return XCTFail("Expected immediate resolution on final duel")
        }
        // Base 1st place at 200 ms, streak 1: 250 + (500 - 200)/2 = 400 -> 1.5x = 600
        XCTAssertEqual(outcome.winnerPoints, 600)
        XCTAssertEqual(outcome.runnerUpPoints, 150)
        XCTAssertEqual(outcome.runnerUpGapMs, 40)
    }

    func testMidMatchDisconnectUnlocksPendingRoundResolution() async throws {
        let arbiter = StarSnatchArbiter(graceWindowMs: 5_000, roundTimeoutMs: 10_000)
        let recorder = SnatchOutcomeRecorder()
        await arbiter.setRoundResolvedHandler { outcome in
            await recorder.recordOutcome(outcome)
        }

        let players = [
            PlayerProfile(id: "p1", displayName: "Mario", character: .mario, isHost: true),
            PlayerProfile(id: "p2", displayName: "Luigi", character: .luigi, isHost: false),
            PlayerProfile(id: "p3", displayName: "Yoshi", character: .yoshi, isHost: false)
        ]
        _ = await arbiter.startMatch(epoch: 50, config: StarSnatchConfig(difficulty: 1, totalRounds: 5), seed: 456, players: players)
        let descriptor = SnatchRoundDescriptor(
            epoch: 50,
            roundIndex: 0,
            totalRounds: 5,
            seed: 456,
            hostStartUptimeMs: 1_000,
            cueDelayMs: 2_000,
            feints: [],
            leadInMs: 0,
            isFinalMultiplier: false
        )
        _ = await arbiter.openRound(descriptor, enableAutoTimeout: false)

        let claimRes = await arbiter.submitClaim(
            SnatchClaimPayload(epoch: 50, roundIndex: 0, playerId: "p1", syncedReactionMs: 190),
            senderPlayerId: "p1",
            receivedAtHostMs: 3_190
        )
        XCTAssertEqual(claimRes, .accepted)
        _ = await arbiter.recordFoul(epoch: 50, roundIndex: 0, playerId: "p2")

        let countBefore = await recorder.outcomeCount()
        XCTAssertEqual(countBefore, 0, "Round should wait while p3 is still active inside grace window")

        _ = await arbiter.removePlayer(playerId: "p3")
        let countAfter = await recorder.outcomeCount()
        XCTAssertEqual(countAfter, 1, "Disconnecting the sole remaining pending peer must unlock resolution immediately")
        let maybeOutcome = await recorder.lastOutcome()
        let outcome = try XCTUnwrap(maybeOutcome)
        XCTAssertEqual(outcome.winnerPlayerId, "p1")
        XCTAssertEqual(outcome.standings.first(where: { $0.playerId == "p3" })?.isConnected, false)
    }

    func testConcurrentMatchFinishEmitsStrictlyOnceAndHandlesDuplicatePlayerIds() async throws {
        let arbiter = StarSnatchArbiter()
        let recorder = SnatchOutcomeRecorder()
        await arbiter.setMatchFinishedHandler { epoch, standings in
            await recorder.recordFinish(epoch: epoch, standings: standings)
        }

        let players = [
            PlayerProfile(id: "dup", displayName: "Mario", character: .mario, isHost: true),
            PlayerProfile(id: "dup", displayName: "MarioClone", character: .mario, isHost: false),
            PlayerProfile(id: "p2", displayName: "Peach", character: .peach, isHost: false)
        ]
        let payload = await arbiter.startMatch(epoch: 60, config: .standard, seed: 789, players: players)
        XCTAssertEqual(payload.standings.count, 2, "Duplicate player IDs must be safely deduplicated")

        // Stale epoch is ignored
        let stale = await arbiter.finishMatch(epoch: 59)
        XCTAssertNil(stale)

        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    _ = await arbiter.finishMatch(epoch: 60)
                }
            }
        }

        let finishCount = await recorder.finishCount()
        XCTAssertEqual(finishCount, 1)
        let maybeFirst = await recorder.firstFinish()
        let first = try XCTUnwrap(maybeFirst)
        XCTAssertEqual(first.0, 60)
        XCTAssertEqual(first.1.count, 2)
    }

    // MARK: - Helpers

    private func assertFeintSpacing(_ descriptor: SnatchRoundDescriptor, minGapMs: Int, file: StaticString = #filePath, line: UInt = #line) {
        var previousEnd: Int?
        var previousKind: SnatchDecoyKind?
        for feint in descriptor.feints {
            XCTAssertGreaterThan(feint.offsetMs, 0, file: file, line: line)
            XCTAssertGreaterThan(feint.durationMs, 0, file: file, line: line)
            if let prevEnd = previousEnd {
                XCTAssertGreaterThanOrEqual(
                    feint.offsetMs - prevEnd,
                    minGapMs,
                    "Gap between consecutive feints must be >= \(minGapMs) ms",
                    file: file,
                    line: line
                )
            }
            if let prevKind = previousKind {
                XCTAssertNotEqual(feint.decoyKind, prevKind, "Consecutive feints must vary decoy kind", file: file, line: line)
            }
            previousEnd = feint.offsetMs + feint.durationMs
            previousKind = feint.decoyKind
        }
        if let lastEnd = previousEnd {
            XCTAssertGreaterThanOrEqual(
                descriptor.cueDelayMs - lastEnd,
                minGapMs,
                "Gap between last feint and true cue must be >= \(minGapMs) ms",
                file: file,
                line: line
            )
        }
    }
}
