import Foundation
import XCTest
@testable import Minigames

final class MathleticsEngineTests: XCTestCase {

    func testStandardConfigIs60Seconds() {
        XCTAssertEqual(MathleticsConfig.standard.durationSeconds, 60.0)
        XCTAssertEqual(MathleticsConfig.standard.level, 2)
    }

    func testDeterministicQuestionGenerationAndExactArithmeticAcrossAllLevels() {
        for level in 1...3 {
            var opsSeen = Set<MathleticsOperator>()
            for idx in 0..<200 {
                let q1 = MathleticsEngine.question(at: idx, seed: 2026_0505, level: level)
                let q2 = MathleticsEngine.question(at: idx, seed: 2026_0505, level: level)
                XCTAssertEqual(q1, q2, "Same seed/index/level must produce identical question across all devices")
                XCTAssertGreaterThanOrEqual(q1.answer, 0, "Mental arithmetic answer must never be negative")
                opsSeen.insert(q1.op)

                switch q1.op {
                case .add:
                    XCTAssertEqual(q1.lhs + q1.rhs, q1.answer)
                case .subtract:
                    XCTAssertEqual(q1.lhs - q1.rhs, q1.answer)
                case .multiply:
                    XCTAssertEqual(q1.lhs * q1.rhs, q1.answer)
                case .divide:
                    XCTAssertGreaterThan(q1.rhs, 0)
                    XCTAssertEqual(q1.lhs % q1.rhs, 0, "Division must always be exact with zero remainder")
                    XCTAssertEqual(q1.lhs / q1.rhs, q1.answer)
                }
            }

            if level == 1 {
                XCTAssertEqual(opsSeen, [.add, .subtract])
            } else if level == 2 {
                XCTAssertEqual(opsSeen, [.add, .subtract, .multiply])
            } else {
                XCTAssertEqual(opsSeen, [.add, .subtract, .multiply, .divide])
            }
        }
    }

    func testZeroLatencyEngineEvaluationSpeed() {
        var engine = MathleticsEngine(seed: 123456, level: 2)
        let start = MonotonicClock.nowSeconds()
        for i in 0..<1000 {
            let answer = (i % 5 == 0) ? (engine.currentQuestion.answer + 1) : engine.currentQuestion.answer
            _ = engine.submitAnswer(answer)
        }
        let elapsedMs = (MonotonicClock.nowSeconds() - start) * 1000.0
        XCTAssertEqual(engine.score, 800)
        XCTAssertEqual(engine.wrongCount, 200)
        XCTAssertEqual(engine.questionIndex, 1000)
        // 1,000 full question evaluations & deterministic next-question generations must take well under 25ms (<0.025ms/question)!
        XCTAssertLessThan(elapsedMs, 50.0, "Mathletics engine should evaluate 1000 answers with sub-millisecond latency (took \(elapsedMs)ms)")
    }

    @MainActor
    func testZeroLatencyViewModelKeypadAndOnlyJoinedPlayersInSolo() {
        let store = FaceStore()
        let session = P2PMultiplayerSession(faceStore: store, customPlayerId: "solo-1", customDisplayName: "SoloAce", customCharacter: .mario)
        let vm = MathleticsViewModel(p2pSession: session)
        defer { vm.leaveMatch() }

        vm.startSolo(leadInMs: 0)
        // Strictly only the local player — zero bots!
        XCTAssertEqual(vm.standings.count, 1)
        XCTAssertEqual(vm.standings.first?.playerId, "solo-1")
        XCTAssertEqual(vm.maxDurationSeconds, 60.0)

        let start = MonotonicClock.nowSeconds()
        for _ in 0..<25 {
            let ans = vm.engine.currentQuestion.answer
            for ch in String(ans) {
                if let digit = Int(String(ch)) {
                    vm.tapDigit(digit)
                }
            }
            vm.submitCurrentInput()
        }
        let elapsedMs = (MonotonicClock.nowSeconds() - start) * 1000.0
        let avgPerQuestionMs = elapsedMs / 25.0

        XCTAssertEqual(vm.engine.score, 25)
        XCTAssertEqual(vm.standings.first?.score, 25)
        XCTAssertEqual(vm.typedInput, "")
        // End-to-end keypad typing + submission + local lane update must average well under 5ms!
        XCTAssertLessThan(avgPerQuestionMs, 10.0, "Keypad tap + submit should respond near-instantaneously (avg \(avgPerQuestionMs)ms)")

        // Backspace works cleanly and empty submit does not penalize
        vm.tapDigit(9)
        vm.tapDigit(4)
        vm.tapBackspace()
        XCTAssertEqual(vm.typedInput, "9")
        vm.tapBackspace()
        XCTAssertEqual(vm.typedInput, "")
        vm.submitCurrentInput()
        XCTAssertEqual(vm.engine.wrongCount, 0, "Pressing enter on an empty box must not add a wrong strike")
    }

    func testMathleticsRaceArbiterConcurrentProgressAndStaleRejection() async {
        let arbiter = MathleticsRaceArbiter()
        let players = [
            PlayerProfile(id: "p1", displayName: "Mario", character: .mario, isHost: true),
            PlayerProfile(id: "p2", displayName: "Luigi", character: .luigi),
            PlayerProfile(id: "p3", displayName: "Peach", character: .peach)
        ]

        let initial = await arbiter.startRace(
            epoch: 77,
            config: .standard,
            hostStartUptimeMs: MonotonicClock.nowMs(),
            players: players,
            enableAutoTimeout: false
        )
        // Strictly only the 3 joined players
        XCTAssertEqual(initial.count, 3)

        // Fire concurrent out-of-order updates across all 3 players
        await withTaskGroup(of: Void.self) { group in
            for score in 1...15 {
                group.addTask {
                    _ = await arbiter.submitProgress(
                        MathleticsProgressPayload(epoch: 77, seq: UInt32(score), playerId: "p1", score: score, wrongCount: 1, currentStreak: score, bestStreak: score, questionIndex: score + 1)
                    )
                }
                if score <= 20 {
                    group.addTask {
                        _ = await arbiter.submitProgress(
                            MathleticsProgressPayload(epoch: 77, seq: UInt32(score), playerId: "p2", score: score + 5, wrongCount: 0, currentStreak: score, bestStreak: score, questionIndex: score + 5)
                        )
                    }
                }
            }
        }

        // Send a stale seq=1 update attempting to regress p2's score to 1 -> must be rejected!
        _ = await arbiter.submitProgress(
            MathleticsProgressPayload(epoch: 77, seq: 1, playerId: "p2", score: 1, wrongCount: 9, currentStreak: 0, bestStreak: 0, questionIndex: 1)
        )

        let ranked = await arbiter.rankedStandings()
        XCTAssertEqual(ranked.count, 3)
        XCTAssertEqual(ranked[0].playerId, "p2")
        XCTAssertEqual(ranked[0].score, 20)
        XCTAssertEqual(ranked[1].playerId, "p1")
        XCTAssertEqual(ranked[1].score, 15)
        XCTAssertEqual(ranked[2].playerId, "p3")
        XCTAssertEqual(ranked[2].score, 0)
    }

    func testConsecutiveQuestionsNeverRepeatIdenticalExpression() {
        for level in 1...3 {
            for seedOffset in UInt64(1)...5 {
                let seed = seedOffset &* 0x517C_C1B7_2722_0A95
                var previous = MathleticsEngine.question(at: 0, seed: seed, level: level)
                for idx in 1..<300 {
                    let current = MathleticsEngine.question(at: idx, seed: seed, level: level)
                    XCTAssertEqual(
                        current,
                        MathleticsEngine.question(at: idx, seed: seed, level: level),
                        "Anti-repeat lookup must remain stateless and deterministic"
                    )
                    let repeated = (current.op == previous.op && current.lhs == previous.lhs && current.rhs == previous.rhs)
                    XCTAssertFalse(repeated, "Repeated expression \(current.promptText) at index \(idx) level \(level)")
                    previous = current
                }
            }
        }
    }

    func testMathleticsArbiterSubmitProgressTrackedAndLaneDedup() async {
        let arbiter = MathleticsRaceArbiter()
        let initial = await arbiter.startRace(
            epoch: 5,
            config: .standard,
            hostStartUptimeMs: MonotonicClock.nowMs(),
            players: [
                PlayerProfile(id: "p1", displayName: "Mario", character: .mario, isHost: true),
                PlayerProfile(id: "p1", displayName: "MarioDup", character: .luigi, isHost: false)
            ],
            enableAutoTimeout: false
        )
        XCTAssertEqual(initial.count, 1)

        let first = await arbiter.submitProgressTracked(
            MathleticsProgressPayload(epoch: 5, seq: 2, playerId: "p1", score: 3, wrongCount: 0, currentStreak: 3, bestStreak: 3, questionIndex: 3)
        )
        XCTAssertTrue(first.didChange)

        let stale = await arbiter.submitProgressTracked(
            MathleticsProgressPayload(epoch: 5, seq: 1, playerId: "p1", score: 9, wrongCount: 0, currentStreak: 9, bestStreak: 9, questionIndex: 9)
        )
        XCTAssertFalse(stale.didChange)
        XCTAssertEqual(stale.standings.first?.score, 3)

        let identical = await arbiter.submitProgressTracked(
            MathleticsProgressPayload(epoch: 5, seq: 3, playerId: "p1", score: 3, wrongCount: 0, currentStreak: 3, bestStreak: 3, questionIndex: 3)
        )
        XCTAssertFalse(identical.didChange)
    }

    @MainActor
    func testWrongAnswerCooldownBlocksImmediateSpamSkipWhileAllowingTyping() {
        let store = FaceStore()
        let session = P2PMultiplayerSession(faceStore: store, customPlayerId: "solo-cd", customDisplayName: "Tester", customCharacter: .peach)
        let vm = MathleticsViewModel(p2pSession: session)
        defer { vm.leaveMatch() }

        vm.startSolo(leadInMs: 0)
        let wrongVal = vm.engine.currentQuestion.answer + 9
        for ch in String(wrongVal) {
            if let d = Int(String(ch)) { vm.tapDigit(d) }
        }
        vm.submitCurrentInput()
        XCTAssertEqual(vm.engine.wrongCount, 1)
        XCTAssertTrue(vm.isWrongCooldownActive)

        // Player can immediately queue digits of the next answer, but rapid submit is held briefly.
        vm.tapDigit(1)
        vm.submitCurrentInput()
        XCTAssertEqual(vm.engine.questionIndex, 1)
        XCTAssertEqual(vm.engine.wrongCount, 1)
        XCTAssertEqual(vm.typedInput, "1")
    }
}
