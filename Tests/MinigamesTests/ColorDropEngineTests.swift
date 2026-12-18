import XCTest
@testable import Minigames

final class ColorDropEngineTests: XCTestCase {
    // MARK: - 1. Determinism & Progressive Acceleration

    func testDeterministicBallChainAndProgressiveAcceleration() {
        var normalA = ColorDropEngine(seed: 0xC010_AA11, difficulty: 1)
        var normalB = ColorDropEngine(seed: 0xC010_AA11, difficulty: 1)
        let hard = ColorDropEngine(seed: 0xC010_AA11, difficulty: 2)

        XCTAssertEqual(normalA.balls, normalB.balls, "Equal seeds must generate identical ball chains")
        XCTAssertGreaterThan(hard.baseFallSpeed, normalA.baseFallSpeed)
        XCTAssertGreaterThan(hard.accelerationPerSecond, normalA.accelerationPerSecond)
        XCTAssertGreaterThan(hard.wrongTapDrop, normalA.wrongTapDrop)

        let initialSpeed = normalA.currentFallSpeed
        XCTAssertEqual(initialSpeed, normalA.baseFallSpeed, accuracy: 1e-9)
        XCTAssertEqual(normalA.speedMultiplier, 1.0, accuracy: 1e-9)

        // Advance time while clearing balls so we stay alive and measure progressive fall speed ramp
        var lastSpeed = initialSpeed
        for _ in 0..<25 {
            if let target = normalA.targetBall {
                _ = normalA.attemptColor(target.color)
            }
            let tick = normalA.tick(dt: 0.25)
            XCTAssertEqual(tick, .falling)
            XCTAssertGreaterThan(normalA.currentFallSpeed, lastSpeed, "Fall speed must progressively increase over time")
            lastSpeed = normalA.currentFallSpeed
        }
        XCTAssertGreaterThan(normalA.speedMultiplier, 1.25)

        // Verify deterministic progression across 30 clears
        for _ in 0..<30 {
            let colorA = normalA.targetBall?.color
            let colorB = normalB.targetBall?.color
            XCTAssertNotNil(colorA)
            XCTAssertNotNil(colorB)
            // normalB starts from ball 0, so compare a fresh engine pair directly
        }
        var seqA = ColorDropEngine(seed: 7777, difficulty: 2)
        var seqB = ColorDropEngine(seed: 7777, difficulty: 2)
        for _ in 0..<40 {
            let targetA = seqA.targetBall!
            let targetB = seqB.targetBall!
            XCTAssertEqual(targetA, targetB)
            _ = seqA.attemptColor(targetA.color)
            _ = seqB.attemptColor(targetB.color)
        }
    }

    // MARK: - 2. Right-Color Clear, Wrong-Color Push Closer & Threshold Game Over

    func testRightColorClearsWrongColorPushesCloserAndThresholdEndsGame() {
        var engine = ColorDropEngine(seed: 4242, difficulty: 1, maxLives: 1)
        XCTAssertEqual(engine.chainHeadY, ColorDropEngine.initialHeadY, accuracy: 1e-9)

        // Let the chain fall slightly first
        let firstTick = engine.tick(dt: 0.20)
        XCTAssertEqual(firstTick, .falling)
        let afterFallY = engine.chainHeadY
        XCTAssertGreaterThan(afterFallY, ColorDropEngine.initialHeadY)

        // Tap the CORRECT color -> clears bottom ball and lifts chain up by ballSpacing
        let targetColor = engine.targetBall!.color
        let clearOutcome = engine.attemptColor(targetColor)
        if case .cleared(_, let pts, let totalCleared, let streak, let newHeadY) = clearOutcome {
            XCTAssertEqual(totalCleared, 1)
            XCTAssertEqual(streak, 1)
            XCTAssertGreaterThanOrEqual(pts, 100)
            XCTAssertEqual(newHeadY, max(ColorDropEngine.minHeadY, afterFallY - ColorDropEngine.ballSpacing), accuracy: 1e-9)
        } else {
            XCTFail("Matching the bottom ball color should clear it")
        }

        // Tap a WRONG color -> pushes chain closer to threshold and resets streak
        let nextExpected = engine.targetBall!.color
        let wrongColor = ColorDropBallColor.allCases.first { $0 != nextExpected }!
        let beforeWrongY = engine.chainHeadY
        let wrongOutcome = engine.attemptColor(wrongColor)
        if case .wrong(let attempted, let expected, let delta, let newHeadY, let mistakes) = wrongOutcome {
            XCTAssertEqual(attempted, wrongColor)
            XCTAssertEqual(expected, nextExpected)
            XCTAssertEqual(delta, engine.wrongTapDrop, accuracy: 1e-9)
            XCTAssertEqual(newHeadY, beforeWrongY + engine.wrongTapDrop, accuracy: 1e-9)
            XCTAssertEqual(mistakes, 1)
            XCTAssertEqual(engine.currentStreak, 0)
        } else {
            XCTFail("Wrong color should push chain closer to threshold")
        }

        // Keep tapping wrong until chain hits threshold -> immediate Game Over (1 life)
        var reachedGameOver = false
        for _ in 0..<20 {
            let exp = engine.targetBall!.color
            let bad = ColorDropBallColor.allCases.first { $0 != exp }!
            if case .thresholdBreached(_, _, let remLives, let bouncedY, let isGameOver) = engine.attemptColor(bad) {
                XCTAssertEqual(remLives, 0)
                XCTAssertEqual(bouncedY, ColorDropEngine.thresholdY, accuracy: 1e-9)
                XCTAssertTrue(isGameOver)
                reachedGameOver = true
                break
            }
        }
        XCTAssertTrue(reachedGameOver, "Repeated wrong taps must push the chain past the threshold into Game Over")
        XCTAssertTrue(engine.isGameOver)
        XCTAssertEqual(engine.attemptColor(.red), .ignored, "Inputs after Game Over must be ignored")
    }

    // MARK: - 3. Multi-Life Threshold Rebound & Config Codable Backwards Compatibility

    func testMultiLifeThresholdReboundAndConfigDecoding() throws {
        var engine = ColorDropEngine(seed: 1357, difficulty: 1, maxLives: 3)
        XCTAssertEqual(engine.remainingLives, 3)

        // Let gravity drop the chain to threshold twice -> shield rebounds, 3rd breach -> Game Over
        var rebounds = 0
        var finalGameOver = false
        for _ in 0..<300 {
            let outcome = engine.tick(dt: 0.20)
            if case .thresholdBreached(let rem, let bouncedY, let isOver) = outcome {
                if isOver {
                    XCTAssertEqual(rem, 0)
                    finalGameOver = true
                    break
                } else {
                    rebounds += 1
                    XCTAssertEqual(bouncedY, ColorDropEngine.reboundHeadY, accuracy: 1e-9)
                }
            }
        }
        XCTAssertEqual(rebounds, 2, "3-life mode should rebound twice before ending on the 3rd threshold breach")
        XCTAssertTrue(finalGameOver)

        // Config decoding & clamping
        let legacyJSON = #"{"difficulty":2}"#.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(ColorDropMatchConfig.self, from: legacyJSON)
        XCTAssertEqual(decoded.difficulty, 2)
        XCTAssertEqual(decoded.targetClears, 0)
        XCTAssertEqual(decoded.livesCount, 1)
        XCTAssertNil(decoded.durationSeconds)

        let clamped = ColorDropMatchConfig(difficulty: 9, targetClears: 5, livesCount: 99, durationSeconds: 5.0)
        XCTAssertEqual(clamped.difficulty, 2)
        XCTAssertEqual(clamped.targetClears, 15)
        XCTAssertEqual(clamped.livesCount, 5)
        XCTAssertEqual(clamped.durationSeconds, 15.0)
    }

    // MARK: - 4. Multiplayer Race Arbiter (Strictly 1 Winner — Last Standing & Target Race)

    func testArbiterLastStandingSingleWinnerAndTargetRace() async {
        // A. 3-player Last Standing survival race -> ends only when 1 survivor remains
        let arbiter = ColorDropRaceArbiter(fairnessWindowMs: 0)
        let players = [
            PlayerProfile(id: "p1", displayName: "Mario", character: .mario, isHost: true),
            PlayerProfile(id: "p2", displayName: "Luigi", character: .luigi, isHost: false),
            PlayerProfile(id: "p3", displayName: "Peach", character: .peach, isHost: false)
        ]

        actor FinishCapture {
            var finishedStandings: [ColorDropPlayerProgress]?
            func record(_ standings: [ColorDropPlayerProgress]) { finishedStandings = standings }
            func value() -> [ColorDropPlayerProgress]? { finishedStandings }
        }
        let capture = FinishCapture()
        await arbiter.setFinishedHandler { _, standings in
            await capture.record(standings)
        }

        _ = await arbiter.startRace(
            epoch: 10,
            config: ColorDropMatchConfig(difficulty: 1, targetClears: 0, livesCount: 1, durationSeconds: nil),
            hostStartUptimeMs: 1_000,
            players: players
        )

        // p2 eliminated first -> 2 survivors left -> match MUST stay active
        let r1 = await arbiter.submitProgressTracked(
            ColorDropProgressPayload(
                epoch: 10, playerId: "p2", cleared: 8, score: 900, currentStreak: 0,
                bestStreak: 4, mistakes: 3, dangerPercent: 100, isEliminated: true,
                eliminatedElapsedMs: 5_000, seq: 1
            ),
            hostReceivedAtMs: 6_000
        )
        XCTAssertFalse(r1.didTriggerFinish, "Match must continue while 2 survivors remain")
        let midFinish = await capture.value()
        XCTAssertNil(midFinish)

        // p1 advances while alive
        _ = await arbiter.submitProgressTracked(
            ColorDropProgressPayload(
                epoch: 10, playerId: "p1", cleared: 15, score: 2_100, currentStreak: 5,
                bestStreak: 6, mistakes: 0, dangerPercent: 35, isEliminated: false, seq: 1
            ),
            hostReceivedAtMs: 8_000
        )

        // p3 eliminated second -> only p1 survives -> match finishes immediately with p1 as sole #1 winner!
        let r2 = await arbiter.submitProgressTracked(
            ColorDropProgressPayload(
                epoch: 10, playerId: "p3", cleared: 12, score: 1_400, currentStreak: 0,
                bestStreak: 5, mistakes: 2, dangerPercent: 100, isEliminated: true,
                eliminatedElapsedMs: 9_000, seq: 1
            ),
            hostReceivedAtMs: 10_000
        )
        XCTAssertTrue(r2.didTriggerFinish)
        let finalStandings = await capture.value()
        XCTAssertEqual(finalStandings?.map(\.playerId), ["p1", "p3", "p2"])
        XCTAssertEqual(finalStandings?.first?.isEliminated, false)

        // B. Target-clears race (first to 20 balls wins immediately)
        let targetCapture = FinishCapture()
        await arbiter.setFinishedHandler { _, standings in
            await targetCapture.record(standings)
        }
        _ = await arbiter.startRace(
            epoch: 20,
            config: ColorDropMatchConfig(difficulty: 2, targetClears: 20, livesCount: 1, durationSeconds: nil),
            hostStartUptimeMs: 10_000,
            players: Array(players.prefix(2))
        )
        // Stale epoch stop must not cancel epoch 20
        await arbiter.stop(ifEpoch: 10)
        let winRes = await arbiter.submitProgressTracked(
            ColorDropProgressPayload(
                epoch: 20, playerId: "p2", cleared: 20, score: 3_200, currentStreak: 10,
                bestStreak: 10, mistakes: 0, dangerPercent: 22, isEliminated: false,
                finishedElapsedMs: 8_400, seq: 1
            ),
            hostReceivedAtMs: 18_450
        )
        XCTAssertTrue(winRes.didTriggerFinish)
        let targetFinal = await targetCapture.value()
        XCTAssertEqual(targetFinal?.first?.playerId, "p2")
        await arbiter.stop(ifEpoch: 20)
    }
}
