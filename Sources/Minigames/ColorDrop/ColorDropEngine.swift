import Foundation

/// Four high-contrast, colorblind-friendly jewel orb colors for COLOR DROP!.
/// Each color pairs a distinct hue with an unmistakable geometric emblem.
public enum ColorDropBallColor: Int, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case red = 0
    case blue = 1
    case green = 2
    case gold = 3

    public var id: Int { rawValue }

    public var displayName: String {
        switch self {
        case .red: return "Red"
        case .blue: return "Blue"
        case .green: return "Green"
        case .gold: return "Gold"
        }
    }

    public var primaryHex: UInt32 {
        switch self {
        case .red: return 0xFF4757
        case .blue: return 0x38BDF8
        case .green: return 0x2ED47A
        case .gold: return 0xFFBE2E
        }
    }

    public var highlightHex: UInt32 {
        switch self {
        case .red: return 0xFF9AA2
        case .blue: return 0xBAE6FD
        case .green: return 0xA7F3D0
        case .gold: return 0xFEF08A
        }
    }

    public var deepHex: UInt32 {
        switch self {
        case .red: return 0xA81628
        case .blue: return 0x0C5B9E
        case .green: return 0x0E7A40
        case .gold: return 0xB45309
        }
    }

    public var symbolName: String {
        switch self {
        case .red: return "diamond.fill"
        case .blue: return "circle.circle.fill"
        case .green: return "triangle.fill"
        case .gold: return "star.fill"
        }
    }
}

public struct ColorDropBall: Identifiable, Hashable, Sendable {
    public let id: Int
    public let color: ColorDropBallColor

    public init(id: Int, color: ColorDropBallColor) {
        self.id = id
        self.color = color
    }
}

public enum ColorDropTickOutcome: Equatable, Sendable {
    case falling
    case thresholdBreached(
        remainingLivesAfter: Int,
        bouncedToY: Double,
        isGameOver: Bool
    )
}

public enum ColorDropTapOutcome: Equatable, Sendable {
    case cleared(
        ball: ColorDropBall,
        pointsAwarded: Int,
        totalCleared: Int,
        streak: Int,
        newHeadY: Double
    )
    case wrong(
        attempted: ColorDropBallColor,
        expected: ColorDropBallColor,
        dropDelta: Double,
        newHeadY: Double,
        totalMistakes: Int
    )
    case thresholdBreached(
        attempted: ColorDropBallColor,
        expected: ColorDropBallColor,
        remainingLivesAfter: Int,
        bouncedToY: Double,
        isGameOver: Bool
    )
    case ignored
}

/// Pure, 100% deterministic falling color-chain physics engine for COLOR DROP!.
/// Guarantees identical ball sequences and acceleration curves across all players sharing `seed`.
public struct ColorDropEngine: Sendable, Equatable {
    /// Normalized vertical chute positions (`0.0` top emitter -> `1.0` bottom laser threshold).
    public static let initialHeadY: Double = 0.34
    public static let minHeadY: Double = 0.18
    public static let reboundHeadY: Double = 0.42
    public static let thresholdY: Double = 1.0
    public static let ballSpacing: Double = 0.135
    public static let defaultBufferCount: Int = 14

    public let seed: UInt64
    public let difficulty: Int
    public let maxLives: Int

    public private(set) var balls: [ColorDropBall] = []
    public private(set) var chainHeadY: Double = ColorDropEngine.initialHeadY
    public private(set) var elapsedSeconds: Double = 0.0
    public private(set) var clearedCount: Int = 0
    public private(set) var score: Int = 0
    public private(set) var currentStreak: Int = 0
    public private(set) var bestStreak: Int = 0
    public private(set) var mistakes: Int = 0
    public private(set) var remainingLives: Int
    public private(set) var isGameOver: Bool = false

    private var rng: SplitMix64
    private var nextBallId: Int = 0
    private var lastColor: ColorDropBallColor? = nil
    private var sameColorRun: Int = 0

    public init(
        seed: UInt64,
        difficulty: Int = 1,
        maxLives: Int = 1,
        initialBufferCount: Int = ColorDropEngine.defaultBufferCount
    ) {
        self.seed = seed
        self.difficulty = max(1, min(2, difficulty))
        self.maxLives = max(1, min(5, maxLives))
        self.remainingLives = self.maxLives
        self.rng = SplitMix64(seed: SplitMix64.deriveSeed(base: seed, salt: 0xC010_D809))
        ensureBalls(count: max(10, initialBufferCount))
    }

    // MARK: - Difficulty Curve Parameters

    public var baseFallSpeed: Double {
        difficulty >= 2 ? 0.135 : 0.095
    }

    public var accelerationPerSecond: Double {
        difficulty >= 2 ? 0.0085 : 0.0055
    }

    public var maxFallSpeed: Double {
        difficulty >= 2 ? 0.68 : 0.54
    }

    public var wrongTapDrop: Double {
        difficulty >= 2 ? 0.145 : 0.110
    }

    /// Current descent speed in normalized chute-heights per second, ramping smoothly over time.
    public var currentFallSpeed: Double {
        min(maxFallSpeed, baseFallSpeed + elapsedSeconds * accelerationPerSecond)
    }

    /// Relative speed multiplier (`1.0×` at start, rising steadily as the match progresses).
    public var speedMultiplier: Double {
        currentFallSpeed / max(0.001, baseFallSpeed)
    }

    /// Normalized proximity to the bottom laser threshold (`0.0...1.0`).
    public var dangerFraction: Double {
        DeterministicMath.clamp(chainHeadY / Self.thresholdY, min: 0.0, max: 1.0)
    }

    public var dangerPercent: Int {
        Int((dangerFraction * 100.0).rounded())
    }

    /// The bottom-most active ball the player must match right now.
    public var targetBall: ColorDropBall? {
        balls.first
    }

    // MARK: - Physics Step & Player Input

    /// Advances the falling chain by `dt` seconds. Returns `.thresholdBreached` when the head ball touches `1.0`.
    @discardableResult
    public mutating func tick(dt: Double) -> ColorDropTickOutcome {
        guard !isGameOver, dt > 0.0 else { return .falling }
        let clampedDt = min(dt, 0.25)
        elapsedSeconds += clampedDt
        chainHeadY += currentFallSpeed * clampedDt

        if chainHeadY >= Self.thresholdY {
            if remainingLives > 1 {
                remainingLives -= 1
                chainHeadY = Self.reboundHeadY
                currentStreak = 0
                return .thresholdBreached(
                    remainingLivesAfter: remainingLives,
                    bouncedToY: chainHeadY,
                    isGameOver: false
                )
            } else {
                remainingLives = 0
                chainHeadY = Self.thresholdY
                isGameOver = true
                return .thresholdBreached(
                    remainingLivesAfter: 0,
                    bouncedToY: Self.thresholdY,
                    isGameOver: true
                )
            }
        }
        return .falling
    }

    /// Processes a player's color button press against the bottom-most active ball.
    @discardableResult
    public mutating func attemptColor(_ chosen: ColorDropBallColor) -> ColorDropTapOutcome {
        guard !isGameOver, let target = balls.first else {
            return .ignored
        }

        if chosen == target.color {
            balls.removeFirst()
            ensureBalls(count: Self.defaultBufferCount)
            chainHeadY = max(Self.minHeadY, chainHeadY - Self.ballSpacing)
            clearedCount += 1
            currentStreak += 1
            bestStreak = max(bestStreak, currentStreak)
            let points = 100 + min(currentStreak, 10) * 15
            score += points
            return .cleared(
                ball: target,
                pointsAwarded: points,
                totalCleared: clearedCount,
                streak: currentStreak,
                newHeadY: chainHeadY
            )
        } else {
            mistakes += 1
            currentStreak = 0
            chainHeadY += wrongTapDrop
            if chainHeadY >= Self.thresholdY {
                if remainingLives > 1 {
                    remainingLives -= 1
                    chainHeadY = Self.reboundHeadY
                    return .thresholdBreached(
                        attempted: chosen,
                        expected: target.color,
                        remainingLivesAfter: remainingLives,
                        bouncedToY: chainHeadY,
                        isGameOver: false
                    )
                } else {
                    remainingLives = 0
                    chainHeadY = Self.thresholdY
                    isGameOver = true
                    return .thresholdBreached(
                        attempted: chosen,
                        expected: target.color,
                        remainingLivesAfter: 0,
                        bouncedToY: Self.thresholdY,
                        isGameOver: true
                    )
                }
            }
            return .wrong(
                attempted: chosen,
                expected: target.color,
                dropDelta: wrongTapDrop,
                newHeadY: chainHeadY,
                totalMistakes: mistakes
            )
        }
    }

    // MARK: - Deterministic Ball Chain Generator

    private mutating func ensureBalls(count: Int) {
        while balls.count < count {
            balls.append(generateNextBall())
        }
    }

    private mutating func generateNextBall() -> ColorDropBall {
        let allColors = ColorDropBallColor.allCases
        let maxRun = difficulty >= 2 ? 2 : 3
        let switchProb = difficulty >= 2 ? 0.84 : 0.72

        let chosen: ColorDropBallColor
        if let prev = lastColor {
            if sameColorRun >= maxRun || rng.nextBool(probability: switchProb) {
                let others = allColors.filter { $0 != prev }
                chosen = others[rng.nextInt(in: 0...(others.count - 1))]
                sameColorRun = 1
            } else {
                chosen = prev
                sameColorRun += 1
            }
        } else {
            chosen = allColors[rng.nextInt(in: 0...(allColors.count - 1))]
            sameColorRun = 1
        }

        lastColor = chosen
        let ball = ColorDropBall(id: nextBallId, color: chosen)
        nextBallId += 1
        return ball
    }
}
