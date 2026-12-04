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
}
