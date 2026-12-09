import XCTest
@testable import Minigames

private actor TimberFinishRecorder {
    private(set) var calls: [(UInt64, [TimberPlayerProgress])] = []

    func record(epoch: UInt64, standings: [TimberPlayerProgress]) {
        calls.append((epoch, standings))
    }

    func count() -> Int { calls.count }
    func first() -> (UInt64, [TimberPlayerProgress])? { calls.first }
}

final class TimberEngineTests: XCTestCase {
    func testEndlessTreeIsDeterministicAcrossDevices() {
        var treeA = TimberTreeEngine(seed: 0xC0FF_EE12_3456_7890)
        var treeB = TimberTreeEngine(seed: 0xC0FF_EE12_3456_7890)

        for _ in 0..<250 {
            XCTAssertEqual(treeA.segments, treeB.segments)
            let safe = treeA.safeSides.first!
            XCTAssertEqual(treeA.attemptChop(on: safe), treeB.attemptChop(on: safe))
        }
    }

    func testBranchAtEveryChopInvariantOver1000Segments() {
        for seed in UInt64(1)...UInt64(5) {
            var engine = TimberTreeEngine(seed: seed * 10_007)

            // Character always begins cleanly on the safe side opposite the very first branch
            XCTAssertNotEqual(engine.segments[0].branch, .none, "First segment must have a branch")
            XCTAssertFalse(engine.segments[0].branch.conflicts(with: engine.lumberjackSide))

            var seenLeft = false
            var seenRight = false
            var prevBranch: BranchSide = .none
            var sameRun = 0

            for step in 0..<1000 {
                let current = engine.segments[0]
                XCTAssertNotEqual(
                    current.branch,
                    .none,
                    "Every choppable segment must have a branch (.left or .right) at step \(step) on seed \(seed)"
                )
                if current.branch == .left { seenLeft = true }
                if current.branch == .right { seenRight = true }

                if current.branch == prevBranch {
                    sameRun += 1
                    XCTAssertLessThanOrEqual(sameRun, 4, "Same-side branch run should be capped for great rhythm")
                } else {
                    prevBranch = current.branch
                    sameRun = 1
                }

                let safe = engine.safeSides
                XCTAssertEqual(safe.count, 1, "Branch on every chop means strictly one safe side per segment")
                let expectedSafe: TreeSide = (current.branch == .left) ? .right : .left
                XCTAssertEqual(safe[0], expectedSafe)

                let outcome = engine.attemptChop(on: safe[0])
                if case .penalized = outcome {
                    XCTFail("Chopping on the safe side opposite the branch should never penalize")
                }
            }

            XCTAssertTrue(seenLeft, "Tree should generate left branches")
            XCTAssertTrue(seenRight, "Tree should generate right branches")
            XCTAssertEqual(engine.chops, 1000)
            XCTAssertEqual(engine.penalties, 0)
        }
    }

    func testWrongSideChopTriggersExactHalfSecondPenaltyAndPreservesTree() {
        var engine = TimberTreeEngine(seed: 42)
        let threatBranch = engine.segments[0].branch
        XCTAssertNotEqual(threatBranch, .none, "Bottom segment must have a branch right away")

        let wrongSide: TreeSide = (threatBranch == .left) ? .left : .right
        let safeSide: TreeSide = wrongSide.opposite
        let chopsBefore = engine.chops
        let bottomIdBefore = engine.segments[0].id

        // Tapping the branch side triggers exact 0.5s penalty, resets streak, and does NOT chop the segment
        let penaltyOutcome = engine.attemptChop(on: wrongSide)
        XCTAssertEqual(
            penaltyOutcome,
            .penalized(attemptedSide: wrongSide, penaltySeconds: 0.5, totalPenalties: 1)
        )
        XCTAssertEqual(engine.chops, chopsBefore)
        XCTAssertEqual(engine.currentStreak, 0)
        XCTAssertEqual(engine.segments[0].id, bottomIdBefore)

        // Tapping the opposite safe side succeeds cleanly!
        let chopOutcome = engine.attemptChop(on: safeSide)
        if case .chopped(_, let side, let pts, let totalChops, let streak) = chopOutcome {
            XCTAssertEqual(side, safeSide)
            XCTAssertGreaterThan(pts, 0)
            XCTAssertEqual(totalChops, chopsBefore + 1)
            XCTAssertEqual(streak, 1)
        } else {
            XCTFail("Expected clean chop on safe side opposite branch")
        }
    }

    func testTimberRaceArbiterConcurrencyEmitsExactlyOneFinish() async throws {
        let arbiter = TimberRaceArbiter()
        let recorder = TimberFinishRecorder()
        await arbiter.setFinishedHandler { epoch, standings in
            await recorder.record(epoch: epoch, standings: standings)
        }

        let players = (0..<6).map { i in
            PlayerProfile(id: "p-\(i)", displayName: "Jack \(i)", isHost: i == 0)
        }
        let config = TimberMatchConfig(targetChops: 50, durationSeconds: 30)
        _ = await arbiter.startRace(
            epoch: 99,
            config: config,
            hostStartUptimeMs: MonotonicClock.nowMs(),
            players: players,
            enableAutoTimeout: false
        )

        await withTaskGroup(of: Void.self) { group in
            for burst in 0..<48 {
                let idx = burst % 6
                let chops = (burst >= 36 && idx == 2) ? 50 : min(45, (burst / 6) * 6 + idx)
                let finishedMs: Int? = (chops >= 50) ? 9_450 : nil
                group.addTask {
                    let update = TimberProgressPayload(
                        epoch: 99,
                        playerId: "p-\(idx)",
                        chops: chops,
                        score: chops * 150,
                        currentStreak: chops,
                        bestStreak: chops,
                        penalties: 0,
                        finishedElapsedMs: finishedMs
                    )
                    _ = await arbiter.submitProgress(update)
                }
            }
        }

        let finishCount = await recorder.count()
        XCTAssertEqual(finishCount, 1, "TimberRaceArbiter must finish strictly once under concurrency")
        let maybeFirst = await recorder.first()
        let (_, standings) = try XCTUnwrap(maybeFirst)
        XCTAssertEqual(standings.first?.playerId, "p-2")
        XCTAssertEqual(standings.first?.chops, 50)
    }

    func testTimberRaceArbiterSeqRejectionAndDidChangeFlag() async {
        let arbiter = TimberRaceArbiter()
        let players = [PlayerProfile(id: "p1", displayName: "Mario", isHost: true)]
        _ = await arbiter.startRace(
            epoch: 7,
            config: TimberMatchConfig(targetChops: 50, durationSeconds: 30),
            hostStartUptimeMs: MonotonicClock.nowMs() - 2_000,
            players: players,
            enableAutoTimeout: false
        )

        let first = await arbiter.submitProgressTracked(
            TimberProgressPayload(epoch: 7, playerId: "p1", chops: 4, score: 400, currentStreak: 4, bestStreak: 4, penalties: 0, finishedElapsedMs: nil, seq: 2)
        )
        XCTAssertTrue(first.didChange)
        XCTAssertEqual(first.standings.first?.chops, 4)

        // Lower and duplicate seq packets must be rejected without flipping didChange.
        let stale = await arbiter.submitProgressTracked(
            TimberProgressPayload(epoch: 7, playerId: "p1", chops: 9, score: 900, currentStreak: 9, bestStreak: 9, penalties: 0, finishedElapsedMs: nil, seq: 1)
        )
        XCTAssertFalse(stale.didChange)
        XCTAssertEqual(stale.standings.first?.chops, 4)

        let duplicate = await arbiter.submitProgressTracked(
            TimberProgressPayload(epoch: 7, playerId: "p1", chops: 4, score: 400, currentStreak: 4, bestStreak: 4, penalties: 0, finishedElapsedMs: nil, seq: 2)
        )
        XCTAssertFalse(duplicate.didChange)

        // Newer seq with lower chop count must never regress chops.
        let regressed = await arbiter.submitProgressTracked(
            TimberProgressPayload(epoch: 7, playerId: "p1", chops: 2, score: 200, currentStreak: 2, bestStreak: 4, penalties: 0, finishedElapsedMs: nil, seq: 3)
        )
        XCTAssertFalse(regressed.didChange)
        XCTAssertEqual(regressed.standings.first?.chops, 4)
    }

    func testTimberRaceArbiterFairnessWindowPicksFasterFinisher() async throws {
        let arbiter = TimberRaceArbiter(fairnessWindowMs: 80)
        let recorder = TimberFinishRecorder()
        await arbiter.setFinishedHandler { epoch, standings in
            await recorder.record(epoch: epoch, standings: standings)
        }

        let players = [
            PlayerProfile(id: "p-slow", displayName: "Mario", isHost: true),
            PlayerProfile(id: "p-fast", displayName: "Luigi"),
            PlayerProfile(id: "p-mid", displayName: "Peach")
        ]
        let startMs = MonotonicClock.nowMs() - 10_000
        _ = await arbiter.startRace(
            epoch: 12,
            config: TimberMatchConfig(targetChops: 40, durationSeconds: 30),
            hostStartUptimeMs: startMs,
            players: players,
            enableAutoTimeout: false
        )

        let slowRes = await arbiter.submitProgressTracked(
            TimberProgressPayload(epoch: 12, playerId: "p-slow", chops: 40, score: 5000, currentStreak: 10, bestStreak: 10, penalties: 0, finishedElapsedMs: 9_980, seq: 40),
            hostReceivedAtMs: startMs + 10_000
        )
        XCTAssertFalse(slowRes.didTriggerFinish, "First finish should hold open briefly when fairnessWindowMs > 0")

        let fastRes = await arbiter.submitProgressTracked(
            TimberProgressPayload(epoch: 12, playerId: "p-fast", chops: 40, score: 4800, currentStreak: 8, bestStreak: 8, penalties: 0, finishedElapsedMs: 9_890, seq: 40),
            hostReceivedAtMs: startMs + 10_025
        )
        XCTAssertTrue(fastRes.didChange)

        try await Task.sleep(nanoseconds: 140_000_000)
        let count = await recorder.count()
        XCTAssertEqual(count, 1)
        let firstRecorded = await recorder.first()
        let winner = try XCTUnwrap(firstRecorded).1.first
        XCTAssertEqual(winner?.playerId, "p-fast")
        XCTAssertEqual(winner?.finishedElapsedMs, 9_890)
    }

    func testTimberRaceArbiterClampsAndSynthesizesFinishElapsedMs() async throws {
        let startMs: Int64 = 100_000
        let recvMs: Int64 = 110_000
        let players = [PlayerProfile(id: "p1", displayName: "Mario", isHost: true)]
        let config = TimberMatchConfig(targetChops: 30, durationSeconds: 30)

        // Spoofed low finish time clamps upward to hostElapsed - 600.
        let lowArbiter = TimberRaceArbiter(fairnessWindowMs: 0)
        _ = await lowArbiter.startRace(epoch: 1, config: config, hostStartUptimeMs: startMs, players: players, enableAutoTimeout: false)
        let lowRes = await lowArbiter.submitProgressTracked(
            TimberProgressPayload(epoch: 1, playerId: "p1", chops: 30, score: 3000, currentStreak: 30, bestStreak: 30, penalties: 0, finishedElapsedMs: 120, seq: 1),
            hostReceivedAtMs: recvMs
        )
        XCTAssertEqual(lowRes.standings.first?.finishedElapsedMs, 9_400)

        // Inflated finish time clamps downward to hostElapsed + 150.
        let highArbiter = TimberRaceArbiter(fairnessWindowMs: 0)
        _ = await highArbiter.startRace(epoch: 2, config: config, hostStartUptimeMs: startMs, players: players, enableAutoTimeout: false)
        let highRes = await highArbiter.submitProgressTracked(
            TimberProgressPayload(epoch: 2, playerId: "p1", chops: 30, score: 3000, currentStreak: 30, bestStreak: 30, penalties: 0, finishedElapsedMs: 28_000, seq: 1),
            hostReceivedAtMs: recvMs
        )
        XCTAssertEqual(highRes.standings.first?.finishedElapsedMs, 10_150)

        // Missing finishedElapsedMs is synthesized from host elapsed time.
        let nilArbiter = TimberRaceArbiter(fairnessWindowMs: 0)
        _ = await nilArbiter.startRace(epoch: 3, config: config, hostStartUptimeMs: startMs, players: players, enableAutoTimeout: false)
        let nilRes = await nilArbiter.submitProgressTracked(
            TimberProgressPayload(epoch: 3, playerId: "p1", chops: 30, score: 3000, currentStreak: 30, bestStreak: 30, penalties: 0, finishedElapsedMs: nil, seq: 1),
            hostReceivedAtMs: recvMs
        )
        XCTAssertTrue(nilRes.didTriggerFinish)
        XCTAssertEqual(nilRes.standings.first?.finishedElapsedMs, 10_000)

        // Duplicate player IDs overwrite safely without crashing.
        let dupArbiter = TimberRaceArbiter(fairnessWindowMs: 0)
        let dupPlayers = [
            PlayerProfile(id: "dup", displayName: "One", isHost: true),
            PlayerProfile(id: "dup", displayName: "Two", isHost: false)
        ]
        let dupStandings = await dupArbiter.startRace(epoch: 4, config: config, hostStartUptimeMs: startMs, players: dupPlayers, enableAutoTimeout: false)
        XCTAssertEqual(dupStandings.count, 1)
    }
}
