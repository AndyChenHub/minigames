import Foundation

public enum MathleticsOperator: String, Codable, Sendable, Equatable {
    case add = "+"
    case subtract = "-"
    case multiply = "×"
    case divide = "÷"

    public var symbol: String { rawValue }
}

public struct MathleticsQuestion: Sendable, Equatable, Identifiable {
    public var id: Int { index }
    public let index: Int
    public let lhs: Int
    public let rhs: Int
    public let op: MathleticsOperator
    public let answer: Int

    public var promptText: String {
        "\(lhs) \(op.symbol) \(rhs) ="
    }

    public var solvedText: String {
        "\(lhs) \(op.symbol) \(rhs) = \(answer)"
    }

    public init(index: Int, lhs: Int, rhs: Int, op: MathleticsOperator, answer: Int) {
        self.index = index
        self.lhs = lhs
        self.rhs = rhs
        self.op = op
        self.answer = answer
    }
}

public enum MathleticsSubmitOutcome: Sendable, Equatable {
    case correct(
        question: MathleticsQuestion,
        score: Int,
        streak: Int,
        nextQuestion: MathleticsQuestion
    )
    case wrong(
        question: MathleticsQuestion,
        submitted: Int,
        wrongCount: Int,
        nextQuestion: MathleticsQuestion
    )
}

/// Pure, 100% deterministic, zero-allocation Live Mathletics arithmetic engine.
/// Generates fast mental arithmetic questions (`2 + 23`, `4 × 10`, `20 - 5`, `36 ÷ 4`)
/// identically across every device in a room from a shared seed.
public struct MathleticsEngine: Sendable, Equatable {
    public let seed: UInt64
    public let level: Int
    public private(set) var currentQuestion: MathleticsQuestion
    public private(set) var questionIndex: Int = 0
    public private(set) var score: Int = 0
    public private(set) var wrongCount: Int = 0
    public private(set) var currentStreak: Int = 0
    public private(set) var bestStreak: Int = 0

    public init(seed: UInt64, level: Int = 2) {
        self.seed = seed
        self.level = max(1, min(3, level))
        self.currentQuestion = Self.question(at: 0, seed: seed, level: self.level)
    }

    /// Evaluates the player's submitted integer answer in O(1) time and advances immediately
    /// to the next deterministic question for zero-latency speed play.
    @discardableResult
    public mutating func submitAnswer(_ submitted: Int) -> MathleticsSubmitOutcome {
        let answered = currentQuestion
        questionIndex += 1
        let next = Self.question(at: questionIndex, seed: seed, level: level)
        currentQuestion = next

        if submitted == answered.answer {
            score += 1
            currentStreak += 1
            bestStreak = max(bestStreak, currentStreak)
            return .correct(question: answered, score: score, streak: currentStreak, nextQuestion: next)
        } else {
            wrongCount += 1
            currentStreak = 0
            return .wrong(question: answered, submitted: submitted, wrongCount: wrongCount, nextQuestion: next)
        }
    }

    /// Deterministically generates question `index` for `(seed, level)` in O(1) time.
    /// Guarantees clean, positive integer answers with no remainders, no negatives,
    /// and suppresses back-to-back identical expressions via stateless re-salting.
    public static func question(at index: Int, seed: UInt64, level: Int) -> MathleticsQuestion {
        let safeIndex = max(0, index)
        let clampedLevel = max(1, min(3, level))
        let base = rawQuestion(at: safeIndex, seed: seed, level: clampedLevel, attempt: 0)
        guard safeIndex > 0 else { return base }

        let prev = resolvedPreviousBase(at: safeIndex - 1, seed: seed, level: clampedLevel)
        if !isSameExpression(base, prev) {
            return base
        }
        for attempt in UInt64(1)...6 {
            let candidate = rawQuestion(at: safeIndex, seed: seed, level: clampedLevel, attempt: attempt)
            if !isSameExpression(candidate, prev) {
                return candidate
            }
        }
        return base
    }

    private static func resolvedPreviousBase(at prevIndex: Int, seed: UInt64, level: Int) -> MathleticsQuestion {
        let p0 = rawQuestion(at: prevIndex, seed: seed, level: level, attempt: 0)
        guard prevIndex > 0 else { return p0 }
        let pp0 = rawQuestion(at: prevIndex - 1, seed: seed, level: level, attempt: 0)
        guard isSameExpression(p0, pp0) else { return p0 }
        for attempt in UInt64(1)...6 {
            let alt = rawQuestion(at: prevIndex, seed: seed, level: level, attempt: attempt)
            if !isSameExpression(alt, pp0) {
                return alt
            }
        }
        return p0
    }

    private static func isSameExpression(_ lhs: MathleticsQuestion, _ rhs: MathleticsQuestion) -> Bool {
        lhs.op == rhs.op && lhs.lhs == rhs.lhs && lhs.rhs == rhs.rhs
    }

    private static func rawQuestion(
        at safeIndex: Int,
        seed: UInt64,
        level clampedLevel: Int,
        attempt: UInt64
    ) -> MathleticsQuestion {
        let baseSalt = UInt64(safeIndex &+ 1) &* 0x9E37_79B9_7F4A_7C15 ^ UInt64(clampedLevel &* 31)
        let salt = attempt == 0 ? baseSalt : (baseSalt ^ (attempt &* 0xBF58_476D_1CE4_E5B9))
        var rng = SplitMix64(seed: SplitMix64.deriveSeed(base: seed, salt: salt))

        let roll = rng.nextInt(in: 0...99)

        switch clampedLevel {
        case 1:
            // Level 1: Friendly Addition & Subtraction
            if roll < 58 {
                let a = rng.nextInt(in: 1...25)
                let b = rng.nextInt(in: 1...20)
                return MathleticsQuestion(index: safeIndex, lhs: a, rhs: b, op: .add, answer: a + b)
            } else {
                let b = rng.nextInt(in: 1...15)
                let ans = rng.nextInt(in: 1...20)
                let a = b + ans
                return MathleticsQuestion(index: safeIndex, lhs: a, rhs: b, op: .subtract, answer: ans)
            }

        case 2:
            // Level 2 (Classic Live Mathletics): Add, Subtract, Multiply (e.g. 2 + 23, 20 - 5, 4 × 10)
            if roll < 38 {
                let a = rng.nextBool(probability: 0.5) ? rng.nextInt(in: 2...19) : rng.nextInt(in: 10...45)
                let b = rng.nextInt(in: 2...29)
                return MathleticsQuestion(index: safeIndex, lhs: a, rhs: b, op: .add, answer: a + b)
            } else if roll < 70 {
                let b = rng.nextInt(in: 2...19)
                let ans = rng.nextInt(in: 2...35)
                let a = b + ans
                return MathleticsQuestion(index: safeIndex, lhs: a, rhs: b, op: .subtract, answer: ans)
            } else {
                let a = rng.nextInt(in: 2...12)
                let b = rng.nextInt(in: 2...10)
                return MathleticsQuestion(index: safeIndex, lhs: a, rhs: b, op: .multiply, answer: a * b)
            }

        default:
            // Level 3: Full Sprint (+, -, ×, exact ÷)
            if roll < 25 {
                let a = rng.nextInt(in: 12...64)
                let b = rng.nextInt(in: 7...39)
                return MathleticsQuestion(index: safeIndex, lhs: a, rhs: b, op: .add, answer: a + b)
            } else if roll < 50 {
                let b = rng.nextInt(in: 8...39)
                let ans = rng.nextInt(in: 5...55)
                let a = b + ans
                return MathleticsQuestion(index: safeIndex, lhs: a, rhs: b, op: .subtract, answer: ans)
            } else if roll < 80 {
                let a = rng.nextInt(in: 3...12)
                let b = rng.nextInt(in: 3...12)
                return MathleticsQuestion(index: safeIndex, lhs: a, rhs: b, op: .multiply, answer: a * b)
            } else {
                let divisor = rng.nextInt(in: 2...12)
                let quotient = rng.nextInt(in: 2...12)
                let dividend = divisor * quotient
                return MathleticsQuestion(index: safeIndex, lhs: dividend, rhs: divisor, op: .divide, answer: quotient)
            }
        }
    }
}
