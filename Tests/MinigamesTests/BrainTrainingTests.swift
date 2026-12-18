import XCTest
@testable import Minigames

private actor BrainFinishRecorder {
    private(set) var calls: [(UInt64, MinigameID, [BrainPlayerProgress])] = []

    func record(epoch: UInt64, gameId: MinigameID, standings: [BrainPlayerProgress]) {
        calls.append((epoch, gameId, standings))
    }

    func count() -> Int { calls.count }
    func first() -> (UInt64, MinigameID, [BrainPlayerProgress])? { calls.first }
}

final class BrainTrainingTests: XCTestCase {
    // MARK: - Lumosity Engines

    func testSpeedMatchDeterminismAndOneBackMatching() {
        var a = SpeedMatchEngine(seed: 0x1234_5678, difficulty: 1)
        var b = SpeedMatchEngine(seed: 0x1234_5678, difficulty: 1)
        XCTAssertEqual(a.currentSymbol, b.currentSymbol)
        XCTAssertEqual(a.level, 1)
        XCTAssertEqual(a.nBack, 1)
        XCTAssertEqual(a.cardIndex, 0)
        XCTAssertFalse(a.hasStartedMatching)
        XCTAssertFalse(a.answer(matchesPrevious: true))

        a.beginMatching()
        b.beginMatching()
        XCTAssertTrue(a.hasStartedMatching)
        XCTAssertEqual(a.cardIndex, 1)

        var matchCount = 0
        for step in 0..<40 {
            if !a.hasStartedMatching {
                a.beginMatching()
                b.beginMatching()
            }
            XCTAssertEqual(a.level, b.level)
            XCTAssertEqual(a.targetSymbol, b.targetSymbol)
            XCTAssertEqual(a.previousSymbol, b.previousSymbol)
            XCTAssertEqual(a.currentSymbol, b.currentSymbol)
            let expected = (a.targetSymbol == a.currentSymbol)
            if expected { matchCount += 1 }
            let guess = (step % 5 == 0) ? !expected : expected
            XCTAssertEqual(a.answer(matchesPrevious: guess), guess == expected)
            _ = b.answer(matchesPrevious: guess)
        }
        XCTAssertGreaterThan(matchCount, 5, "Speed Match should generate a healthy mix of matching cards")
        XCTAssertLessThan(matchCount, 35, "Speed Match should generate a healthy mix of non-matching cards")
    }

    func testSpeedMatchNBackLevelProgression() throws {
        var engine = SpeedMatchEngine(seed: 0xCAFE_BABE, difficulty: 2)
        var lastCardIndex = engine.cardIndex
        XCTAssertEqual(engine.level, 1)
        XCTAssertEqual(engine.nBack, 1)
        XCTAssertEqual(engine.levelProgress, 0)
        XCTAssertEqual(engine.primingCardNumber, 1)
        XCTAssertNil(engine.targetSymbol)

        // Level 1 needs 1 starter card before matching begins
        XCTAssertTrue(engine.advanceStarterCard())
        XCTAssertEqual(engine.cardIndex, lastCardIndex + 1)
        lastCardIndex = engine.cardIndex
        XCTAssertTrue(engine.hasStartedMatching)
        XCTAssertEqual(engine.targetSymbol, engine.history[engine.history.count - 2])

        // Wrong answer does not advance level progress, still increments cardIndex
        let wrongGuess = !engine.isCurrentMatch
        let wrongOutcome = try XCTUnwrap(engine.submitAnswer(matchesTarget: wrongGuess))
        XCTAssertFalse(wrongOutcome.isCorrect)
        XCTAssertFalse(wrongOutcome.didLevelUp)
        XCTAssertEqual(engine.level, 1)
        XCTAssertEqual(engine.levelProgress, 0)
        XCTAssertEqual(engine.cardIndex, lastCardIndex + 1)
        lastCardIndex = engine.cardIndex

        // 10 correct answers clear Level 1 (1-back) and enter Level 2 (2-back) priming
        for step in 1...SpeedMatchEngine.defaultCardsPerLevel {
            XCTAssertEqual(engine.targetSymbol, engine.history[engine.history.count - 2])
            let outcome = try XCTUnwrap(engine.submitAnswer(matchesTarget: engine.isCurrentMatch))
            XCTAssertTrue(outcome.isCorrect)
            XCTAssertEqual(engine.cardIndex, lastCardIndex + 1)
            lastCardIndex = engine.cardIndex
            if step < SpeedMatchEngine.defaultCardsPerLevel {
                XCTAssertFalse(outcome.didLevelUp)
                XCTAssertEqual(engine.level, 1)
                XCTAssertEqual(engine.levelProgress, step)
                XCTAssertTrue(engine.hasStartedMatching)
            } else {
                XCTAssertTrue(outcome.didLevelUp)
                XCTAssertEqual(outcome.previousLevel, 1)
                XCTAssertEqual(outcome.newLevel, 2)
                XCTAssertEqual(engine.level, 2)
                XCTAssertEqual(engine.nBack, 2)
                XCTAssertEqual(engine.levelProgress, 0)
                XCTAssertFalse(engine.hasStartedMatching)
                XCTAssertEqual(engine.primingCardNumber, 1)
                XCTAssertNil(engine.targetSymbol)
            }
        }

        // Level 2 requires priming card 2 before the first 2-back comparison card is dealt
        XCTAssertFalse(engine.advanceStarterCard())
        XCTAssertEqual(engine.cardIndex, lastCardIndex + 1)
        lastCardIndex = engine.cardIndex
        XCTAssertFalse(engine.hasStartedMatching)
        XCTAssertEqual(engine.primingCardNumber, 2)

        XCTAssertTrue(engine.advanceStarterCard())
        XCTAssertEqual(engine.cardIndex, lastCardIndex + 1)
        lastCardIndex = engine.cardIndex
        XCTAssertTrue(engine.hasStartedMatching)
        XCTAssertEqual(engine.targetSymbol, engine.history[engine.history.count - 3])

        // 10 correct 2-back answers advance into Level 3 (3-back) requiring 3 starter cards
        for step in 1...SpeedMatchEngine.defaultCardsPerLevel {
            XCTAssertEqual(engine.targetSymbol, engine.history[engine.history.count - 3])
            let outcome = try XCTUnwrap(engine.submitAnswer(matchesTarget: engine.isCurrentMatch))
            XCTAssertEqual(engine.cardIndex, lastCardIndex + 1)
            lastCardIndex = engine.cardIndex
            XCTAssertEqual(outcome.didLevelUp, step == SpeedMatchEngine.defaultCardsPerLevel)
        }

        XCTAssertEqual(engine.level, 3)
        XCTAssertEqual(engine.nBack, 3)
        XCTAssertFalse(engine.hasStartedMatching)
        XCTAssertEqual(engine.primingCardNumber, 1)
        XCTAssertFalse(engine.advanceStarterCard())
        XCTAssertEqual(engine.primingCardNumber, 2)
        XCTAssertFalse(engine.advanceStarterCard())
        XCTAssertEqual(engine.primingCardNumber, 3)
        XCTAssertTrue(engine.advanceStarterCard())
        XCTAssertTrue(engine.hasStartedMatching)
        XCTAssertEqual(engine.targetSymbol, engine.history[engine.history.count - 4])
    }

    func testMemoryMatrixAdaptiveDifficultyAndDeterminism() {
        var a = MemoryMatrixEngine(seed: 0xABCD_EF01, difficulty: 1)
        let b = MemoryMatrixEngine(seed: 0xABCD_EF01, difficulty: 1)
        XCTAssertEqual(a.targetTiles, b.targetTiles)
        XCTAssertEqual(a.rows, 3)
        XCTAssertEqual(a.cols, 3)
        XCTAssertEqual(a.targetTiles.count, 3)

        // Tap all 3 targets to clear board and level up to 4 tiles
        let targets = Array(a.targetTiles)
        for (i, coord) in targets.enumerated() {
            let res = a.tap(coord)
            if i < targets.count - 1 {
                XCTAssertEqual(res, .hit(remaining: targets.count - 1 - i))
            } else {
                XCTAssertEqual(res, .boardCleared(tileCount: 3, nextTileCount: 4))
            }
        }
        a.advanceToNextBoard()
        XCTAssertEqual(a.tileCount, 4)
        XCTAssertEqual(a.targetTiles.count, 4)
        XCTAssertEqual(a.peakTileCount, 4)

        // Tap a guaranteed non-target cell -> miss steps back down to 3 tiles
        let nonTarget = (0..<a.rows).flatMap { r in (0..<a.cols).map { MatrixCoord(row: r, col: $0) } }
            .first { !a.targetTiles.contains($0) }!
        if case .miss(let expected) = a.tap(nonTarget) {
            XCTAssertEqual(expected.count, 4)
        } else {
            XCTFail("Expected .miss on non-target cell")
        }
        XCTAssertEqual(a.tileCount, 3)
    }

    func testLostInMigrationFlockDeterminismAndCenterDirection() {
        var a = LostInMigrationEngine(seed: 9001, difficulty: 2)
        var b = LostInMigrationEngine(seed: 9001, difficulty: 2)
        let spread = LostInMigrationEngine.flockSpreadFactor
        let birdRadius = LostInMigrationEngine.birdRadiusFactor
        let beakReach = birdRadius * LostInMigrationEngine.birdMaxReachMultiplier
        let maxOppositeBob = 2.0 * LostInMigrationEngine.birdBobAmplitudeFactor
        let minRequiredClearance = 2.0 * beakReach + maxOppositeBob + 0.02

        for formation in FlockFormation.allCases {
            let offsets = formation.relativeOffsets
            XCTAssertEqual(offsets.count, 5)
            XCTAssertEqual(offsets[0].dx, 0)
            XCTAssertEqual(offsets[0].dy, 0)

            // Verify maxExtents matches actual relativeOffsets exactly
            let ext = formation.maxExtents
            XCTAssertEqual(ext.negX, offsets.map { max(0.0, -$0.dx) }.max() ?? 0.0, accuracy: 1e-9)
            XCTAssertEqual(ext.posX, offsets.map { max(0.0, $0.dx) }.max() ?? 0.0, accuracy: 1e-9)
            XCTAssertEqual(ext.negY, offsets.map { max(0.0, -$0.dy) }.max() ?? 0.0, accuracy: 1e-9)
            XCTAssertEqual(ext.posY, offsets.map { max(0.0, $0.dy) }.max() ?? 0.0, accuracy: 1e-9)

            // Verify no two birds can overlap or obscure the center bird even beak-to-beak with opposite-phase bobbing
            for i in 0..<offsets.count {
                for j in (i + 1)..<offsets.count {
                    let dx = (offsets[i].dx - offsets[j].dx) * spread
                    let dy = (offsets[i].dy - offsets[j].dy) * spread
                    let dist = hypot(dx, dy)
                    XCTAssertGreaterThanOrEqual(
                        dist,
                        minRequiredClearance,
                        "Formation \(formation) birds \(i) and \(j) are too close (\(dist) < \(minRequiredClearance))"
                    )
                }
            }

            // Verify outer beak tips fit strictly inside a unit 1.0 x 1.0 square canvas with margin
            XCTAssertLessThan((ext.negX + ext.posX) * spread + 2.0 * beakReach, 0.96, "Formation \(formation) horizontal span overflows canvas")
            XCTAssertLessThan((ext.negY + ext.posY) * spread + 2.0 * beakReach, 0.96, "Formation \(formation) vertical span overflows canvas")

            // Verify sortedDrawOrder covers all 5 birds in strict spatial (dy, dx) order
            let expectedOrder = (0..<offsets.count).sorted { lhs, rhs in
                if abs(offsets[lhs].dy - offsets[rhs].dy) > 1e-9 {
                    return offsets[lhs].dy < offsets[rhs].dy
                }
                return offsets[lhs].dx < offsets[rhs].dx
            }
            XCTAssertEqual(formation.sortedDrawOrder, expectedOrder, "Formation \(formation) draw order must remain purely spatial")
        }
        for i in 0..<25 {
            XCTAssertEqual(a.currentTrial, b.currentTrial)
            let dir = a.currentTrial.centerDirection
            let guess = (i % 4 == 0) ? dir.opposite : dir
            XCTAssertEqual(a.answer(guess), guess == dir)
            _ = b.answer(guess)
        }
    }

    func testColorMatchTwoCardStroopRule() {
        var engine = ColorMatchEngine(seed: 777_888, difficulty: 2)
        var trueMatches = 0
        for _ in 0..<50 {
            let trial = engine.currentTrial
            let expected = (trial.meaningWord == trial.colorCardInk)
            XCTAssertEqual(trial.isMatch, expected)
            if expected { trueMatches += 1 }
            XCTAssertTrue(engine.answer(isMatch: expected))
        }
        XCTAssertGreaterThan(trueMatches, 10)
        XCTAssertLessThan(trueMatches, 40)
    }

    func testChalkboardChallengeComparisonsAcrossAllTiers() {
        for tier in 1...4 {
            for idx in 0..<20 {
                let a = ChalkboardEngine.generateTrial(at: idx, tier: tier, seed: 4242)
                let b = ChalkboardEngine.generateTrial(at: idx, tier: tier, seed: 4242)
                XCTAssertEqual(a, b)
                XCTAssertFalse(a.leftText.isEmpty)
                XCTAssertFalse(a.rightText.isEmpty)
                if a.leftValue > a.rightValue {
                    XCTAssertEqual(a.expected, .left)
                } else if a.rightValue > a.leftValue {
                    XCTAssertEqual(a.expected, .right)
                } else {
                    XCTAssertEqual(a.expected, .equal)
                }
            }
        }
    }

    func testEbbAndFlowTaskSwitchingRules() {
        var engine = EbbAndFlowEngine(seed: 555_111, difficulty: 2)
        var sawPointing = false
        var sawMoving = false
        for _ in 0..<30 {
            let t = engine.currentTrial
            XCTAssertEqual(t.leaves.count, 9)
            for leaf in t.leaves {
                XCTAssertGreaterThanOrEqual(leaf.baseX, 0.0)
                XCTAssertLessThan(leaf.baseX, 1.0)
                XCTAssertGreaterThanOrEqual(leaf.baseY, 0.0)
                XCTAssertLessThan(leaf.baseY, 1.0)
                XCTAssertEqual(leaf.scale, 1.0, accuracy: 1e-9, "All Ebb & Flow leaves must have identical size")
            }
            if t.rule == .pointing {
                sawPointing = true
                XCTAssertEqual(t.expectedDirection, t.pointingDirection)
            } else {
                sawMoving = true
                XCTAssertEqual(t.expectedDirection, t.movingDirection)
            }
            XCTAssertTrue(engine.answer(t.expectedDirection))
        }
        XCTAssertTrue(sawPointing && sawMoving, "Ebb & Flow must alternate between pointing and moving rules")
    }

    // MARK: - DS Brain Age Engines

    func testLowToHighAscendingOrderAndAdaptation() {
        var engine = LowToHighEngine(seed: 1337, difficulty: 1)
        XCTAssertEqual(engine.numberCount, 4)
        XCTAssertEqual(engine.cellValues.count, 4)
        XCTAssertEqual(engine.sortedValues, [1, 2, 3, 4], "Board must start at 1 and increase sequentially")
        XCTAssertEqual(Set(engine.cellValues.values), Set(1...4))
        XCTAssertFalse(engine.areNumbersHidden, "Numbers must stay visible before the user taps 1")

        let orderedCoords = engine.cellValues.sorted { $0.value < $1.value }.map(\.key)
        for (i, coord) in orderedCoords.enumerated() {
            let res = engine.tap(coord)
            XCTAssertTrue(engine.areNumbersHidden, "Numbers must hide as soon as the user taps 1")
            if i == orderedCoords.count - 1 {
                XCTAssertEqual(res, .boardCleared(count: 4, nextCount: 5))
            } else if case .correct(let value, let remaining) = res {
                XCTAssertEqual(value, i + 1)
                XCTAssertEqual(remaining, 4 - (i + 1))
            } else {
                XCTFail("Expected .correct on ascending tap \(i)")
            }
        }

        engine.advanceToNextBoard()
        XCTAssertEqual(engine.numberCount, 5)
        XCTAssertEqual(engine.sortedValues, [1, 2, 3, 4, 5])
        XCTAssertFalse(engine.areNumbersHidden, "New board must show numbers until 1 is tapped")

        let highestCoord = engine.cellValues.max { $0.value < $1.value }!.key
        let wrongRes = engine.tap(highestCoord)
        XCTAssertEqual(wrongRes, .wrong(tappedValue: 5, expectedValue: 1))
        XCTAssertEqual(engine.numberCount, 4)
        XCTAssertFalse(engine.areNumbersHidden, "Wrong initial tap should not hide remaining numbers")

        // Verify Hard difficulty starts sequentially at 1...5
        let hardEngine = LowToHighEngine(seed: 1337, difficulty: 2)
        XCTAssertEqual(hardEngine.sortedValues, [1, 2, 3, 4, 5])
        XCTAssertFalse(hardEngine.areNumbersHidden)
    }

    func testHeadCountRunningTallyNeverNegativeAndMatchesFinalCount() {
        for diff in 1...2 {
            for roundIdx in 0..<20 {
                let r = HeadCountEngine.generateRound(at: roundIdx, seed: 2026, difficulty: diff)
                let r2 = HeadCountEngine.generateRound(at: roundIdx, seed: 2026, difficulty: diff)
                XCTAssertEqual(r, r2)
                var running = r.startCount
                XCTAssertGreaterThanOrEqual(running, 0)
                for w in r.waves {
                    XCTAssertGreaterThanOrEqual(w.peopleCount, 1)
                    running += w.entering ? w.peopleCount : -w.peopleCount
                    XCTAssertGreaterThanOrEqual(running, 0, "House tally must never go negative")
                }
                XCTAssertEqual(running, r.finalCount)
                if diff == 2 || roundIdx >= 1 {
                    XCTAssertTrue(r.usesChimney)
                }
            }
        }
    }

    func testHeadCountHarderWavesAndOverlapSafety() {
        for diff in 1...2 {
            var sawOverlap = false
            for roundIdx in 0..<10 {
                let round = HeadCountEngine.generateRound(at: roundIdx, seed: 2026, difficulty: diff)
                let minWaves = diff == 2 ? 8 : 6
                XCTAssertGreaterThanOrEqual(round.waves.count, minWaves)
                XCTAssertLessThanOrEqual(round.finalCount, 18)
                if diff == 2 || roundIdx >= 1 {
                    XCTAssertTrue(round.usesChimney)
                }
                let maxEnd = round.waves.map { $0.startTime + $0.duration }.max() ?? 0
                XCTAssertGreaterThanOrEqual(round.totalWatchDuration, maxEnd)

                for i in 0..<round.waves.count {
                    let w = round.waves[i]
                    if i > 0 {
                        let prev = round.waves[i - 1]
                        if w.startTime < prev.startTime + prev.duration {
                            sawOverlap = true
                            XCTAssertNotEqual(w.portal, prev.portal, "Overlapping waves must use distinct portals")
                        }
                    }
                    if !w.entering {
                        let arrivedBefore = round.startCount + round.waves[0..<i]
                            .filter { $0.entering && ($0.startTime + $0.duration) <= w.startTime }
                            .map(\.peopleCount)
                            .reduce(0, +)
                        let exitedBefore = round.waves[0..<i]
                            .filter { !$0.entering }
                            .map(\.peopleCount)
                            .reduce(0, +)
                        XCTAssertGreaterThanOrEqual(
                            arrivedBefore - exitedBefore,
                            w.peopleCount,
                            "Exiting wave must never draw on un-arrived entering walkers"
                        )
                    }
                }
            }
            XCTAssertTrue(sawOverlap, "Difficulty \(diff) should include simultaneous dual-portal waves")
        }
    }

    func testTriangleMathArithmeticAndNonNegativeInvariant() {
        for diff in 1...2 {
            var engine = TriangleMathEngine(seed: 8080, difficulty: diff)
            for _ in 0..<8 {
                let p = engine.currentPuzzle
                XCTAssertEqual(p.values.count, p.tierCount)
                for r in 0..<(p.tierCount - 1) {
                    for c in 0..<p.operators[r].count {
                        let a = p.values[r][c]
                        let b = p.values[r][c + 1]
                        let expected = p.operators[r][c] == .add ? (a + b) : (a - b)
                        XCTAssertEqual(p.values[r + 1][c], expected)
                        XCTAssertGreaterThanOrEqual(expected, 0)
                    }
                }
                // Solve entire pyramid step-by-step
                var cleared = false
                for _ in 0..<10 {
                    let res = engine.submit(engine.activeExpectedValue)
                    if case .puzzleCleared = res {
                        cleared = true
                        break
                    }
                }
                XCTAssertTrue(cleared, "Solving every active cell must clear the pyramid")
            }
        }
    }

    func testConnectMazeAlternatingSequenceAndCompletion() {
        var engine = ConnectMazeEngine(seed: 31415, difficulty: 1)
        XCTAssertEqual(engine.pairCount, 6)
        XCTAssertEqual(engine.nodes.count, 12)
        XCTAssertEqual(engine.nodes.map(\.label), ["A", "1", "B", "2", "C", "3", "D", "4", "E", "5", "F", "6"])

        for node in engine.nodes {
            XCTAssertGreaterThanOrEqual(node.normX, 0.10)
            XCTAssertLessThanOrEqual(node.normX, 0.90)
            XCTAssertGreaterThanOrEqual(node.normY, 0.11)
            XCTAssertLessThanOrEqual(node.normY, 0.89)
        }

        // Out-of-order tap fails
        XCTAssertEqual(engine.visit(nodeId: 1), .wrong(tappedLabel: "1", expectedLabel: "A"))

        // Complete sequence, including revisiting node 0 mid-drag (must be ignored)
        for i in 0..<engine.nodes.count {
            let res = engine.visit(nodeId: i)
            if i == 0 {
                XCTAssertEqual(engine.visit(nodeId: 0), .ignored)
            }
            if i == engine.nodes.count - 1 {
                XCTAssertEqual(res, .boardCleared(pairs: 6, nextPairs: 7))
            }
        }
    }

    func testNumberCruncherAnswersAlwaysSingleDigitAndExact() {
        for diff in 1...2 {
            for idx in 0..<30 {
                let t = NumberCruncherEngine.generateTrial(at: idx, seed: 9988, difficulty: diff)
                XCTAssertTrue((0...9).contains(t.expectedAnswer), "Answer must fit 1-tap 0-9 strip")
                switch t.query {
                case .countColor(let c):
                    XCTAssertEqual(t.expectedAnswer, t.items.filter { $0.color == c }.count)
                case .countValue(let v):
                    XCTAssertEqual(t.expectedAnswer, t.items.filter { $0.value == v }.count)
                case .countMotion(let m):
                    XCTAssertEqual(t.expectedAnswer, t.items.filter { $0.motion == m }.count)
                case .highestValue:
                    XCTAssertEqual(t.expectedAnswer, t.items.map(\.value).max())
                }
            }
        }
    }

    func testTimeLapseDualClocksAndUniqueOptions() {
        for diff in 1...2 {
            for idx in 0..<25 {
                let t = TimeLapseEngine.generateTrial(at: idx, seed: 6060, difficulty: diff)
                XCTAssertEqual(t.options.count, 4)
                XCTAssertEqual(Set(t.options.map(\.minutes)).count, 4)
                XCTAssertEqual(Set(t.options.map(\.label)).count, 4)
                XCTAssertTrue(t.options.contains { $0.minutes == t.elapsedMinutes })
                XCTAssertEqual(t.endTotalMinutes, (t.startTotalMinutes + t.elapsedMinutes) % 720)
                XCTAssertEqual(t.isMinimalDial, diff >= 2)
                let step = diff >= 2 ? 5 : 15
                XCTAssertEqual(t.elapsedMinutes % step, 0)
            }
        }
    }

    // MARK: - Brain Age Calculator & Arbiter Concurrency

    func testBrainAgeCalculatorBounds() {
        for id in MinigameID.allCases where id.isBrainTraining {
            let zeroAge = BrainAgeCalculator.computeAge(gameId: id, correctCount: 0, wrongCount: 0, durationSeconds: 60, difficulty: 1)
            XCTAssertEqual(zeroAge, 80)

            let peakAge = BrainAgeCalculator.computeAge(gameId: id, correctCount: 200, wrongCount: 0, durationSeconds: 60, difficulty: 2)
            XCTAssertEqual(peakAge, 20)
        }
    }

    func testBrainRaceArbiterConcurrencyAndStaleSeqRejection() async throws {
        let arbiter = BrainRaceArbiter()
        let recorder = BrainFinishRecorder()
        await arbiter.setFinishedHandler { epoch, gameId, standings in
            await recorder.record(epoch: epoch, gameId: gameId, standings: standings)
        }

        let players = [
            PlayerProfile(id: "p1", displayName: "Mario", character: .mario, isHost: true),
            PlayerProfile(id: "p2", displayName: "Luigi", character: .luigi, isHost: false),
            PlayerProfile(id: "p3", displayName: "Peach", character: .peach, isHost: false)
        ]
        _ = await arbiter.startRace(
            gameId: .speedMatch,
            epoch: 99,
            config: .standard,
            hostStartUptimeMs: MonotonicClock.nowMs(),
            players: players,
            enableAutoTimeout: false
        )

        await withTaskGroup(of: Void.self) { group in
            for i in 1...48 {
                let targetId = players[i % players.count].id
                let seq = UInt32(i)
                let score = (targetId == "p2") ? i * 30 : i * 10
                group.addTask {
                    _ = await arbiter.submitProgress(
                        BrainProgressPayload(
                            gameId: .speedMatch,
                            epoch: 99,
                            seq: seq,
                            playerId: targetId,
                            score: score,
                            correctCount: i,
                            wrongCount: 0,
                            currentStreak: i,
                            bestStreak: i,
                            roundsCompleted: 1
                        )
                    )
                }
            }
        }

        // Wrong epoch & wrong gameId must be ignored
        _ = await arbiter.submitProgress(
            BrainProgressPayload(gameId: .colorMatch, epoch: 99, seq: 999, playerId: "p1", score: 99_999, correctCount: 999, wrongCount: 0, currentStreak: 1, bestStreak: 1, roundsCompleted: 1)
        )
        _ = await arbiter.submitProgress(
            BrainProgressPayload(gameId: .speedMatch, epoch: 1, seq: 999, playerId: "p1", score: 99_999, correctCount: 999, wrongCount: 0, currentStreak: 1, bestStreak: 1, roundsCompleted: 1)
        )

        // Concurrent finish calls emit strictly once
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<8 {
                group.addTask { await arbiter.finishByTimeout(epoch: 99) }
            }
        }

        let finishCount = await recorder.count()
        XCTAssertEqual(finishCount, 1)
        let maybeFirst = await recorder.first()
        let first = try XCTUnwrap(maybeFirst)
        XCTAssertEqual(first.0, 99)
        XCTAssertEqual(first.1, .speedMatch)
        XCTAssertEqual(first.2.first?.playerId, "p2")
    }

    func testBrainSessionRulesAndUntimedBrainAgeIndependence() {
        let livesGames: Set<MinigameID> = [.memoryMatrix, .lowToHigh, .headCount, .echoPulse]
        for id in MinigameID.allCases {
            if livesGames.contains(id) {
                XCTAssertEqual(id.brainSessionRule, .lives(count: 3), "\(id) should use 3 lives with no timer")
                XCTAssertTrue(id.usesLives)
                XCTAssertEqual(id.defaultLivesCount, 3)
            } else {
                XCTAssertEqual(id.brainSessionRule, .timed, "\(id) should keep a countdown timer")
                XCTAssertFalse(id.usesLives)
                XCTAssertEqual(id.defaultLivesCount, 0)
            }
        }

        // Untimed lives games must never penalize longer thinking duration in Brain Age calculation
        for id in livesGames {
            let fastAge = BrainAgeCalculator.computeAge(gameId: id, correctCount: 6, wrongCount: 1, durationSeconds: 25, difficulty: 1)
            let slowAge = BrainAgeCalculator.computeAge(gameId: id, correctCount: 6, wrongCount: 1, durationSeconds: 300, difficulty: 1)
            XCTAssertEqual(fastAge, slowAge, "Untimed game \(id) Brain Age should not depend on elapsed duration")
        }
    }

    func testBrainRaceArbiterLivesGameEndsOnAllEliminatedOrDisconnect() async throws {
        let arbiter = BrainRaceArbiter()
        let recorder = BrainFinishRecorder()
        await arbiter.setFinishedHandler { epoch, gameId, standings in
            await recorder.record(epoch: epoch, gameId: gameId, standings: standings)
        }

        let players = [
            PlayerProfile(id: "p1", displayName: "Mario", character: .mario, isHost: true),
            PlayerProfile(id: "p2", displayName: "Luigi", character: .luigi, isHost: false)
        ]

        // Even with enableAutoTimeout: true, a lives game resolves via lives (3), not countdown timeout
        _ = await arbiter.startRace(
            gameId: .lowToHigh,
            epoch: 201,
            config: BrainMatchConfig(difficulty: 1, durationSeconds: 30),
            hostStartUptimeMs: MonotonicClock.nowMs() - 60_000,
            players: players,
            enableAutoTimeout: true
        )

        // p1 scores high then loses all 3 lives — p2 is still alive, so match continues
        _ = await arbiter.submitProgress(
            BrainProgressPayload(gameId: .lowToHigh, epoch: 201, seq: 1, playerId: "p1", score: 800, correctCount: 14, wrongCount: 3, currentStreak: 0, bestStreak: 10, roundsCompleted: 3)
        )
        let afterP1Out = await recorder.count()
        XCTAssertEqual(afterP1Out, 0)

        // p2 loses 2 lives — still alive
        _ = await arbiter.submitProgress(
            BrainProgressPayload(gameId: .lowToHigh, epoch: 201, seq: 1, playerId: "p2", score: 500, correctCount: 9, wrongCount: 2, currentStreak: 0, bestStreak: 5, roundsCompleted: 2)
        )
        let afterP2TwoMisses = await recorder.count()
        XCTAssertEqual(afterP2TwoMisses, 0)

        // p2 loses 3rd life — all players eliminated, race ends strictly once with p1 winning by score
        _ = await arbiter.submitProgress(
            BrainProgressPayload(gameId: .lowToHigh, epoch: 201, seq: 2, playerId: "p2", score: 500, correctCount: 9, wrongCount: 3, currentStreak: 0, bestStreak: 5, roundsCompleted: 3)
        )
        let afterAllOut = await recorder.count()
        XCTAssertEqual(afterAllOut, 1)
        let maybeFirst = await recorder.first()
        let first = try XCTUnwrap(maybeFirst)
        XCTAssertEqual(first.0, 201)
        XCTAssertEqual(first.1, .lowToHigh)
        XCTAssertEqual(first.2.first?.playerId, "p1")

        // Second match: p1 eliminated, surviving p2 disconnects -> finishes cleanly without stranding p1
        let disconnectRecorder = BrainFinishRecorder()
        await arbiter.setFinishedHandler { epoch, gameId, standings in
            await disconnectRecorder.record(epoch: epoch, gameId: gameId, standings: standings)
        }
        _ = await arbiter.startRace(
            gameId: .memoryMatrix,
            epoch: 202,
            config: .standard,
            hostStartUptimeMs: MonotonicClock.nowMs(),
            players: players,
            enableAutoTimeout: false
        )
        _ = await arbiter.submitProgress(
            BrainProgressPayload(gameId: .memoryMatrix, epoch: 202, seq: 1, playerId: "p1", score: 300, correctCount: 6, wrongCount: 3, currentStreak: 0, bestStreak: 4, roundsCompleted: 2)
        )
        let beforeDisconnect = await disconnectRecorder.count()
        XCTAssertEqual(beforeDisconnect, 0)

        await arbiter.removePlayer(playerId: "p2")
        let afterDisconnect = await disconnectRecorder.count()
        XCTAssertEqual(afterDisconnect, 1)
    }

    @MainActor
    func testSoloLivesGameEndsAfterThreeMissesAndIgnoresExtraInput() {
        let store = FaceStore()
        let session = P2PMultiplayerSession(faceStore: store, customPlayerId: "solo-1", customDisplayName: "SoloAce", customCharacter: .mario)
        let vm = BrainSessionViewModel(p2pSession: session)
        vm.eliminationRevealDelayNs = 0
        defer { vm.leaveMatch() }

        vm.startSolo(gameId: .lowToHigh, leadInMs: 0, seed: 42)
        XCTAssertTrue(vm.usesLives)
        XCTAssertEqual(vm.maxLives, 3)
        XCTAssertEqual(vm.remainingLives, 3)
        XCTAssertFalse(vm.isLocalEliminated)
        XCTAssertEqual(vm.phase, .playing)

        vm.recordCorrect(points: 40)
        vm.recordWrong(feedbackText: "START AT 1!")
        XCTAssertEqual(vm.remainingLives, 2)
        XCTAssertEqual(vm.phase, .playing)

        vm.recordWrong(feedbackText: "START AT 1!")
        XCTAssertEqual(vm.remainingLives, 1)
        XCTAssertEqual(vm.phase, .playing)

        vm.recordWrong(feedbackText: "START AT 1!")
        XCTAssertEqual(vm.remainingLives, 0)
        XCTAssertTrue(vm.isLocalEliminated)
        XCTAssertEqual(vm.phase, .finished)

        // Post-elimination input must be ignored
        vm.recordCorrect(points: 500)
        vm.recordWrong()
        XCTAssertEqual(vm.localScore, 40)
        XCTAssertEqual(vm.localWrong, 3)

        // Switching to a timed game resets usesLives back to false
        vm.startSolo(gameId: .speedMatch, leadInMs: 0, seed: 43)
        XCTAssertFalse(vm.usesLives)
        XCTAssertEqual(vm.maxLives, 0)
        XCTAssertEqual(vm.remainingLives, 0)
        XCTAssertFalse(vm.isLocalEliminated)
    }

    @MainActor
    func testBrainMatchConfigLivesAndTimedModeOverride() {
        XCTAssertFalse(BrainMatchConfig.standard.resolvedUsesLives(for: .speedMatch))
        XCTAssertEqual(BrainMatchConfig.standard.resolvedMaxLives(for: .speedMatch), 0)
        XCTAssertTrue(BrainMatchConfig.standard.resolvedUsesLives(for: .headCount))
        XCTAssertEqual(BrainMatchConfig.standard.resolvedMaxLives(for: .headCount), 3)

        let store = FaceStore()
        let session = P2PMultiplayerSession(faceStore: store, customPlayerId: "solo-mode", customDisplayName: "ModeTester", customCharacter: .peach)
        let vm = BrainSessionViewModel(p2pSession: session)
        vm.eliminationRevealDelayNs = 0
        defer { vm.leaveMatch() }

        // Override Speed Match from default 60s timed to 3 lives
        vm.startSolo(gameId: .speedMatch, config: BrainMatchConfig(difficulty: 1, durationSeconds: 60, useLivesMode: true), leadInMs: 0, seed: 101)
        XCTAssertTrue(vm.usesLives)
        XCTAssertEqual(vm.maxLives, 3)
        XCTAssertEqual(vm.remainingLives, 3)
        vm.recordWrong()
        vm.recordWrong()
        XCTAssertEqual(vm.phase, .playing)
        vm.recordWrong()
        XCTAssertEqual(vm.remainingLives, 0)
        XCTAssertEqual(vm.phase, .finished)

        // Override Head Count from default 3 lives to 60s timed
        vm.startSolo(gameId: .headCount, config: BrainMatchConfig(difficulty: 1, durationSeconds: 60, useLivesMode: false), leadInMs: 0, seed: 102)
        XCTAssertFalse(vm.usesLives)
        XCTAssertEqual(vm.maxLives, 0)
        XCTAssertEqual(vm.remainingLives, 0)
        vm.recordWrong()
        vm.recordWrong()
        vm.recordWrong()
        XCTAssertEqual(vm.phase, .playing)
    }

    // MARK: - Phase 2 Regression & Echo Pulse Tests

    func testTimeLapseDeterministicSortedOptions() {
        for diff in 1...2 {
            for idx in 0..<25 {
                let first = TimeLapseEngine.generateTrial(at: idx, seed: 0x71AE_5047, difficulty: diff)
                let second = TimeLapseEngine.generateTrial(at: idx, seed: 0x71AE_5047, difficulty: diff)
                XCTAssertEqual(first, second, "Time Lapse trials must match deterministically including option order")
                XCTAssertEqual(first.options.map(\.minutes), second.options.map(\.minutes))
                XCTAssertEqual(Set(first.options.map(\.minutes)).count, 4)
                XCTAssertTrue(first.options.contains { $0.minutes == first.elapsedMinutes })
            }
        }
    }

    func testConnectMazeBoundsAndNonOverlappingSeparation() {
        for diff in 1...2 {
            for seed: UInt64 in [101, 202, 303, 404] {
                var engine = ConnectMazeEngine(seed: seed, difficulty: diff)
                for _ in 0..<5 {
                    let nodes = engine.nodes
                    let rows = max(3, (nodes.count + 3) / 4)
                    let minDx = (1.0 - 0.28) * (1.0 - 0.18) / 4.0 - 1e-6
                    let minDy = (1.0 - 0.24) * (1.0 - 0.20) / Double(rows) - 1e-6
                    for node in nodes {
                        XCTAssertGreaterThanOrEqual(node.normX, 0.10)
                        XCTAssertLessThanOrEqual(node.normX, 0.90)
                        XCTAssertGreaterThanOrEqual(node.normY, 0.11)
                        XCTAssertLessThanOrEqual(node.normY, 0.89)
                    }
                    for i in 0..<nodes.count {
                        for j in (i + 1)..<nodes.count {
                            let dx = abs(nodes[i].normX - nodes[j].normX)
                            let dy = abs(nodes[i].normY - nodes[j].normY)
                            XCTAssertTrue(
                                dx >= minDx || dy >= minDy,
                                "Adjacent nodes \(nodes[i].label) and \(nodes[j].label) are too close (dx=\(dx), dy=\(dy))"
                            )
                        }
                    }
                    for order in 0..<nodes.count {
                        _ = engine.visit(nodeId: order)
                    }
                    engine.advanceToNextBoard()
                }
            }
        }
    }

    func testNumberCruncherGridBoundsAndBalancedTriangleSubtraction() {
        for diff in 1...2 {
            for idx in 0..<30 {
                let trial = NumberCruncherEngine.generateTrial(at: idx, seed: 0xC400_1234, difficulty: diff)
                XCTAssertTrue((0...9).contains(trial.expectedAnswer))
                for item in trial.items {
                    XCTAssertGreaterThanOrEqual(item.normX, 0.11)
                    XCTAssertLessThanOrEqual(item.normX, 0.89)
                    XCTAssertGreaterThanOrEqual(item.normY, 0.11)
                    XCTAssertLessThanOrEqual(item.normY, 0.89)
                }
            }
        }

        var totalOps = 0
        var subOps = 0
        for idx in 0..<60 {
            let puzzle = TriangleMathEngine.generatePuzzle(at: idx, seed: 0x741A_9999, difficulty: 1)
            for row in puzzle.operators {
                for op in row {
                    totalOps += 1
                    if op == .subtract { subOps += 1 }
                }
            }
        }
        XCTAssertGreaterThan(Double(subOps) / Double(max(1, totalOps)), 0.25, "Triangle Math should keep subtraction well represented")
    }

    func testBrainAgeCalculatorSoloLivesReachesAgeTwenty() {
        let livesGames: [MinigameID] = [.lowToHigh, .headCount, .memoryMatrix, .echoPulse]
        for id in livesGames {
            let zeroNoMiss = BrainAgeCalculator.computeAge(
                gameId: id,
                correctCount: 0,
                wrongCount: 0,
                durationSeconds: 60,
                difficulty: 1,
                usesLivesOverride: true
            )
            XCTAssertEqual(zeroNoMiss, 80)

            let zeroEliminated = BrainAgeCalculator.computeAge(
                gameId: id,
                correctCount: 0,
                wrongCount: 3,
                durationSeconds: 60,
                difficulty: 1,
                usesLivesOverride: true
            )
            XCTAssertEqual(zeroEliminated, 80)

            let peakTarget = Int(BrainAgeCalculator.peakCorrectForLivesGame(for: id))
            let peakEliminated = BrainAgeCalculator.computeAge(
                gameId: id,
                correctCount: peakTarget,
                wrongCount: 3,
                durationSeconds: 60,
                difficulty: 1,
                usesLivesOverride: true
            )
            XCTAssertEqual(peakEliminated, 20, "\(id) reaching peak target with 3 terminal misses should earn Brain Age 20")

            let superPeak = BrainAgeCalculator.computeAge(
                gameId: id,
                correctCount: 200,
                wrongCount: 0,
                durationSeconds: 60,
                difficulty: 2,
                usesLivesOverride: true
            )
            XCTAssertEqual(superPeak, 20)

            let fast = BrainAgeCalculator.computeAge(
                gameId: id,
                correctCount: max(1, peakTarget / 2),
                wrongCount: 2,
                durationSeconds: 25,
                difficulty: 1,
                usesLivesOverride: true
            )
            let slow = BrainAgeCalculator.computeAge(
                gameId: id,
                correctCount: max(1, peakTarget / 2),
                wrongCount: 2,
                durationSeconds: 300,
                difficulty: 1,
                usesLivesOverride: true
            )
            XCTAssertEqual(fast, slow, "\(id) lives Brain Age must stay independent of duration")
        }

        // Timed Head Count calibration target lowered to 4.0 rounds/min.
        XCTAssertEqual(BrainAgeCalculator.peakCorrectPerMinute(for: .headCount), 4.0)
        let timedHeadCountPeak = BrainAgeCalculator.computeAge(
            gameId: .headCount,
            correctCount: 4,
            wrongCount: 0,
            durationSeconds: 60,
            difficulty: 1,
            usesLivesOverride: false
        )
        XCTAssertEqual(timedHeadCountPeak, 20)
    }

    func testEchoPulseEngineDeterminismCadenceAndReplayModes() {
        // Determinism across equal seeds for Normal (4 pads) and Hard (6 pads)
        for diff in 1...2 {
            var a = EchoPulseEngine(seed: 0xEC40_5555, difficulty: diff)
            var b = EchoPulseEngine(seed: 0xEC40_5555, difficulty: diff)
            let expectedPads = diff == 2 ? 6 : 4
            let expectedStart = diff == 2 ? 3 : 2
            XCTAssertEqual(a.padCount, expectedPads)
            XCTAssertEqual(a.startingLength, expectedStart)
            XCTAssertEqual(a.peakLength, expectedStart)
            XCTAssertEqual(a.sequence, b.sequence)

            for wave in 0..<24 {
                XCTAssertEqual(a.sequence, b.sequence)
                // Enforce valid pad indices and at most 2 consecutive identical notes
                for i in 0..<a.sequence.count {
                    XCTAssertTrue((0..<expectedPads).contains(a.sequence[i]))
                    if i >= 2 {
                        XCTAssertFalse(
                            a.sequence[i] == a.sequence[i - 1] && a.sequence[i - 1] == a.sequence[i - 2],
                            "Echo Pulse must cap consecutive identical notes at 2 (diff=\(diff), wave=\(wave))"
                        )
                    }
                }
                for (step, pad) in a.sequence.enumerated() {
                    let res = a.tap(pad: pad)
                    _ = b.tap(pad: pad)
                    if step < a.sequence.count - 1 {
                        XCTAssertEqual(res, .correct(stepIndex: step, remaining: a.sequence.count - 1 - step))
                    } else {
                        XCTAssertEqual(
                            res,
                            .waveCleared(
                                completedWave: wave + 1,
                                completedLength: a.sequence.count,
                                nextLength: a.sequence.count + 1
                            )
                        )
                    }
                }
                // Extra tap prior to advancing is safely ignored
                XCTAssertEqual(a.tap(pad: 0), .ignored)
                a.advanceToNextWave()
                b.advanceToNextWave()
            }
            XCTAssertEqual(a.peakLength, expectedStart + 24)
        }

        // Cadence interpolation bounds: Wave 1 -> Wave 7+ floor
        let normalStart = EchoPulseEngine.cadence(forWaveIndex: 0, difficulty: 1)
        let normalFloor = EchoPulseEngine.cadence(forWaveIndex: 6, difficulty: 1)
        let normalBeyond = EchoPulseEngine.cadence(forWaveIndex: 12, difficulty: 1)
        XCTAssertEqual(normalStart.litSeconds, 0.38, accuracy: 1e-6)
        XCTAssertEqual(normalStart.gapSeconds, 0.12, accuracy: 1e-6)
        XCTAssertEqual(normalFloor.litSeconds, 0.26, accuracy: 1e-6)
        XCTAssertEqual(normalFloor.gapSeconds, 0.08, accuracy: 1e-6)
        XCTAssertEqual(normalBeyond, normalFloor)

        let hardStart = EchoPulseEngine.cadence(forWaveIndex: 0, difficulty: 2)
        let hardFloor = EchoPulseEngine.cadence(forWaveIndex: 6, difficulty: 2)
        XCTAssertEqual(hardStart.litSeconds, 0.30, accuracy: 1e-6)
        XCTAssertEqual(hardStart.gapSeconds, 0.09, accuracy: 1e-6)
        XCTAssertEqual(hardFloor.litSeconds, 0.21, accuracy: 1e-6)
        XCTAssertEqual(hardFloor.gapSeconds, 0.06, accuracy: 1e-6)

        // Mistake replay: lives keeps full sequence; timed trims by 1 down to startingLength preserving peakLength
        var replayEngine = EchoPulseEngine(seed: 0xBEEF_1234, difficulty: 1)
        for _ in 0..<2 {
            for pad in replayEngine.sequence { _ = replayEngine.tap(pad: pad) }
            replayEngine.advanceToNextWave()
        }
        XCTAssertEqual(replayEngine.sequence.count, 4)
        XCTAssertEqual(replayEngine.peakLength, 4)
        let savedSequence = replayEngine.sequence
        let wrongPad = (savedSequence[0] + 1) % replayEngine.padCount
        XCTAssertEqual(replayEngine.tap(pad: wrongPad), .wrong(expectedPad: savedSequence[0], tappedPad: wrongPad))

        replayEngine.prepareReplayAfterMistake(usesLives: true)
        XCTAssertEqual(replayEngine.sequence, savedSequence)
        XCTAssertEqual(replayEngine.inputIndex, 0)

        replayEngine.prepareReplayAfterMistake(usesLives: false)
        XCTAssertEqual(replayEngine.sequence, Array(savedSequence.prefix(3)))
        XCTAssertEqual(replayEngine.peakLength, 4)

        replayEngine.prepareReplayAfterMistake(usesLives: false)
        XCTAssertEqual(replayEngine.sequence.count, 2)
        replayEngine.prepareReplayAfterMistake(usesLives: false)
        XCTAssertEqual(replayEngine.sequence.count, 2, "Timed trim must not drop below startingLength")
        XCTAssertEqual(replayEngine.peakLength, 4)
    }

    // MARK: - Pre-Game Difficulty & Time/Lives Config Tests

    @MainActor
    func testPreGameConfigsBackwardsCompatibilityCustomLivesAndHardModes() throws {
        let decoder = JSONDecoder()

        // 1. Legacy JSON payloads (missing newly added fields) decode cleanly with safe defaults
        let wantedLegacy = #"{"totalRounds":10,"startingLevel":3,"roundTimeLimitSeconds":20,"soloStartingClockSeconds":30}"#.data(using: .utf8)!
        let decodedWanted = try decoder.decode(WantedMatchConfig.self, from: wantedLegacy)
        XCTAssertEqual(decodedWanted.startingLevel, 3)
        XCTAssertFalse(decodedWanted.useLivesMode)
        XCTAssertEqual(decodedWanted.livesCount, 3)

        let timberLegacy = #"{"targetChops":60,"durationSeconds":30}"#.data(using: .utf8)!
        let decodedTimber = try decoder.decode(TimberMatchConfig.self, from: timberLegacy)
        XCTAssertEqual(decodedTimber.difficulty, 1)
        XCTAssertFalse(decodedTimber.useLivesMode)
        XCTAssertEqual(decodedTimber.livesCount, 3)

        let mathLegacy = #"{"level":2,"durationSeconds":60}"#.data(using: .utf8)!
        let decodedMath = try decoder.decode(MathleticsConfig.self, from: mathLegacy)
        XCTAssertFalse(decodedMath.useLivesMode)
        XCTAssertEqual(decodedMath.livesCount, 3)

        let brainLegacy = #"{"difficulty":2,"durationSeconds":45,"useLivesMode":true}"#.data(using: .utf8)!
        let decodedBrain = try decoder.decode(BrainMatchConfig.self, from: brainLegacy)
        XCTAssertNil(decodedBrain.livesCount)
        XCTAssertEqual(decodedBrain.resolvedMaxLives(for: .speedMatch), 3)

        let overloadLegacy = #"{"difficulty":2,"targetSectors":5}"#.data(using: .utf8)!
        let decodedOverload = try decoder.decode(OverloadConfig.self, from: overloadLegacy)
        XCTAssertEqual(decodedOverload.maxShields, 3)
        XCTAssertNil(decodedOverload.durationSeconds)

        let starSnatchLegacy = #"{"difficulty":2,"totalRounds":7}"#.data(using: .utf8)!
        let decodedStarSnatch = try decoder.decode(StarSnatchConfig.self, from: starSnatchLegacy)
        XCTAssertEqual(decodedStarSnatch.soloLives, 3)
        XCTAssertNil(decodedStarSnatch.soloDurationSeconds)

        // 2. Clamping guarantees across all 6 configs
        XCTAssertEqual(WantedMatchConfig(soloStartingClockSeconds: 5, livesCount: 99).soloStartingClockSeconds, 15.0)
        XCTAssertEqual(WantedMatchConfig(soloStartingClockSeconds: 200, livesCount: 0).livesCount, 1)
        XCTAssertEqual(TimberMatchConfig(difficulty: 9, livesCount: 99).difficulty, 2)
        XCTAssertEqual(TimberMatchConfig(difficulty: 0, livesCount: 99).livesCount, 5)
        XCTAssertEqual(MathleticsConfig(level: 9, durationSeconds: 200, livesCount: 0).livesCount, 1)
        XCTAssertEqual(BrainMatchConfig(useLivesMode: true, livesCount: 99).resolvedMaxLives(for: .speedMatch), 5)
        XCTAssertEqual(OverloadConfig(maxShields: 99, durationSeconds: 10).maxShields, 5)
        XCTAssertEqual(OverloadConfig(maxShields: 0, durationSeconds: 10).durationSeconds, 30.0)
        XCTAssertEqual(StarSnatchConfig(soloLives: 99, soloDurationSeconds: 10).soloLives, 5)
        XCTAssertEqual(StarSnatchConfig(soloLives: 0, soloDurationSeconds: 10).soloDurationSeconds, 30.0)

        // 3. BrainSessionViewModel custom livesCount (5 lives and 1 life)
        let store = FaceStore()
        let p2p = P2PMultiplayerSession(faceStore: store)
        let brainVM = BrainSessionViewModel(p2pSession: p2p)
        brainVM.eliminationRevealDelayNs = 0
        brainVM.startSolo(
            gameId: .speedMatch,
            config: BrainMatchConfig(difficulty: 2, durationSeconds: 60, useLivesMode: true, livesCount: 5),
            leadInMs: 0,
            seed: 555
        )
        XCTAssertTrue(brainVM.usesLives)
        XCTAssertEqual(brainVM.maxLives, 5)
        XCTAssertEqual(brainVM.remainingLives, 5)
        for _ in 0..<4 {
            brainVM.recordWrong()
            XCTAssertEqual(brainVM.phase, .playing)
        }
        brainVM.recordWrong()
        XCTAssertEqual(brainVM.remainingLives, 0)
        XCTAssertEqual(brainVM.phase, .finished)

        // 4. TimberTreeEngine Hard mode caps consecutive same-side branches at 2 & uses 0.7s stun
        var hardTree = TimberTreeEngine(seed: 0x71AB_2026, difficulty: 2, initialVisibleCount: 80)
        var maxRun = 1
        var currentRun = 1
        for i in 1..<hardTree.segments.count {
            if hardTree.segments[i].branch == hardTree.segments[i - 1].branch {
                currentRun += 1
                maxRun = max(maxRun, currentRun)
            } else {
                currentRun = 1
            }
        }
        XCTAssertLessThanOrEqual(maxRun, 2, "Hard Timber must cap consecutive same-side branches at 2")
        let dangerSide: TreeSide = (hardTree.segments[0].branch == .left) ? .left : .right
        if case .penalized(_, let penaltySeconds, _) = hardTree.attemptChop(on: dangerSide) {
            XCTAssertEqual(penaltySeconds, TimberTreeEngine.hardWrongSidePenaltySeconds, accuracy: 0.001)
        } else {
            XCTFail("Chopping into branch side should penalize")
        }

        // 5. TimberViewModel solo lives mode deducts life on bonk and finishes at 0 lives
        let timberVM = TimberViewModel(p2pSession: p2p)
        timberVM.startSoloSprint(
            config: TimberMatchConfig(targetChops: 60, durationSeconds: 30, difficulty: 2, useLivesMode: true, livesCount: 1),
            leadInMs: 0
        )
        XCTAssertTrue(timberVM.usesLives)
        XCTAssertEqual(timberVM.maxLives, 1)
        XCTAssertEqual(timberVM.remainingLives, 1)
        let timberBadSide: TreeSide = (timberVM.engine.segments[0].branch == .left) ? .left : .right
        timberVM.handleChopTap(side: timberBadSide)
        XCTAssertEqual(timberVM.remainingLives, 0)
        XCTAssertEqual(timberVM.phase, .finished)

        // 6. MathleticsViewModel solo lives mode finishes at 0 lives
        let mathVM = MathleticsViewModel(p2pSession: p2p)
        mathVM.startSolo(
            config: MathleticsConfig(level: 1, durationSeconds: 60, useLivesMode: true, livesCount: 1),
            leadInMs: 0
        )
        XCTAssertTrue(mathVM.usesLives)
        XCTAssertEqual(mathVM.maxLives, 1)
        let wrongDigit = (mathVM.engine.currentQuestion.answer == 9) ? 8 : 9
        mathVM.tapDigit(wrongDigit)
        if mathVM.engine.currentQuestion.answer == wrongDigit {
            mathVM.tapDigit(1)
        }
        mathVM.submitCurrentInput()
        XCTAssertEqual(mathVM.remainingLives, 0)
        XCTAssertEqual(mathVM.phase, .finished)
        timberVM.cancelActiveMatch()
        mathVM.cancelActiveMatch()
        brainVM.cancelActiveMatch()

        // 7. OverloadEngine custom maxShields & timed finishByTimeLimit
        var overloadEngine = OverloadEngine(
            epoch: 1,
            config: OverloadConfig(difficulty: 2, targetSectors: 0, maxShields: 5, durationSeconds: 90.0),
            seed: 42,
            startHostMs: 1_000,
            players: [PlayerProfile(id: "solo", displayName: "Solo", isHost: true)]
        )
        XCTAssertEqual(overloadEngine.currentSnapshot().shields, 5)
        XCTAssertEqual(overloadEngine.currentSnapshot().maxShields, 5)
        let timedEnd = overloadEngine.finishByTimeLimit()
        XCTAssertNotNil(timedEnd)
        XCTAssertTrue(overloadEngine.isFinished)
        XCTAssertEqual(timedEnd?.summary?.victory, true)
    }

    func testSpeedMatchLevelUpPausesBeforeNewLevelStarterCards() {
        var engine = SpeedMatchEngine(seed: 0x5EED_1234, difficulty: 1)
        XCTAssertEqual(engine.level, 1)
        XCTAssertEqual(engine.nBack, 1)
        XCTAssertFalse(engine.hasStartedMatching)

        // Deal Level 1 starter card
        XCTAssertTrue(engine.advanceStarterCard())
        XCTAssertTrue(engine.hasStartedMatching)

        // Answer 10 correct cards to finish Level 1 and unlock Level 2 (2-back)
        var didAdvanceLevel = false
        for _ in 0..<10 {
            let expectedMatch = engine.isCurrentMatch
            let outcome = engine.submitAnswer(matchesTarget: expectedMatch)
            XCTAssertEqual(outcome?.isCorrect, true)
            if outcome?.didLevelUp == true {
                didAdvanceLevel = true
                XCTAssertEqual(outcome?.previousLevel, 1)
                XCTAssertEqual(outcome?.newLevel, 2)
            }
        }
        XCTAssertTrue(didAdvanceLevel)
        XCTAssertEqual(engine.level, 2)
        XCTAssertEqual(engine.nBack, 2)
        XCTAssertFalse(engine.hasStartedMatching, "New level must wait for starter priming cards before matching resumes")
        XCTAssertEqual(engine.primingCardNumber, 1)

        // Level 2 requires 2 starter cards before matching starts
        XCTAssertFalse(engine.advanceStarterCard())
        XCTAssertEqual(engine.primingCardNumber, 2)
        XCTAssertTrue(engine.advanceStarterCard())
        XCTAssertTrue(engine.hasStartedMatching)
    }
}
