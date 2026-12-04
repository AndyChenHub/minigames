import Foundation

public enum TreeSide: Int, Codable, Hashable, Sendable {
    case left = -1
    case right = 1

    public var opposite: TreeSide {
        self == .left ? .right : .left
    }
}

public enum BranchSide: Int, Codable, Hashable, Sendable {
    case none = 0
    case left = -1
    case right = 1

    public func conflicts(with playerSide: TreeSide) -> Bool {
        switch (self, playerSide) {
        case (.left, .left), (.right, .right):
            return true
        default:
            return false
        }
    }
}

public struct TreeSegment: Identifiable, Hashable, Sendable {
    public let id: Int
    public let branch: BranchSide
    public let barkVariant: Int

    public init(id: Int, branch: BranchSide, barkVariant: Int) {
        self.id = id
        self.branch = branch
        self.barkVariant = barkVariant
    }
}

public enum TimberChopOutcome: Equatable, Sendable {
    case chopped(
        removed: TreeSegment,
        chopSide: TreeSide,
        pointsAwarded: Int,
        totalChops: Int,
        streak: Int
    )
    case penalized(
        attemptedSide: TreeSide,
        penaltySeconds: Double,
        totalPenalties: Int
    )
}

/// Pure, 100% deterministic endless-tree engine for TIMBER!.
/// Guarantees:
/// 1. Only ONE branch per segment (either left, right, or none).
/// 2. Guaranteed empty gap segment between every pair of branches (never back-to-back).
/// 3. Identical endless tree across all devices sharing the same 64-bit seed.
/// 4. Exact 0.5-second penalty whenever the player chops on the branch side.
public struct TimberTreeEngine: Sendable {
    public static let wrongSidePenaltySeconds: Double = 0.5
    public static let defaultVisibleCount: Int = 14

    public let seed: UInt64
    public private(set) var segments: [TreeSegment] = []
    public private(set) var lumberjackSide: TreeSide = .left
    public private(set) var chops: Int = 0
    public private(set) var score: Int = 0
    public private(set) var currentStreak: Int = 0
    public private(set) var bestStreak: Int = 0
    public private(set) var penalties: Int = 0

    private var rng: SplitMix64
    private var nextSegmentId: Int = 0
    private var lastBranchSegment: BranchSide = .none
    private var consecutiveEmptyGaps: Int = 0

    public init(seed: UInt64, initialVisibleCount: Int = TimberTreeEngine.defaultVisibleCount) {
        self.seed = seed
        self.rng = SplitMix64(seed: seed)
        ensureSegments(count: max(8, initialVisibleCount))
    }

    /// Returns the side(s) that are currently safe to chop without getting hit by a branch.
    public var safeSides: [TreeSide] {
        guard segments.count >= 2 else { return [.left, .right] }
        let bottom = segments[0].branch
        let above = segments[1].branch
        var result: [TreeSide] = []
        if !bottom.conflicts(with: .left) && !above.conflicts(with: .left) {
            result.append(.left)
        }
        if !bottom.conflicts(with: .right) && !above.conflicts(with: .right) {
            result.append(.right)
        }
        return result
    }

    /// Attempts to position the lumberjack on `side` and chop the bottom log.
    /// If a branch occupies `side` at the bottom or drops directly onto `side`, returns `.penalized` (0.5s stun).
    @discardableResult
    public mutating func attemptChop(on side: TreeSide) -> TimberChopOutcome {
        ensureSegments(count: Self.defaultVisibleCount)
        lumberjackSide = side

        let currentBottom = segments[0]
        let droppingNext = segments[1]

        // Wrong side: either hitting a branch already at lumberjack height or catching the dropping branch
        if currentBottom.branch.conflicts(with: side) || droppingNext.branch.conflicts(with: side) {
            currentStreak = 0
            penalties += 1
            return .penalized(
                attemptedSide: side,
                penaltySeconds: Self.wrongSidePenaltySeconds,
                totalPenalties: penalties
            )
        }

        // Clean chop!
        let removed = segments.removeFirst()
        appendNextSegment()

        chops += 1
        currentStreak += 1
        bestStreak = max(bestStreak, currentStreak)

        let points = Self.pointsForChop(streak: currentStreak)
        score += points

        return .chopped(
            removed: removed,
            chopSide: side,
            pointsAwarded: points,
            totalChops: chops,
            streak: currentStreak
        )
    }

    public static func pointsForChop(streak: Int) -> Int {
        let multiplier: Double
        switch streak {
        case ...4: multiplier = 1.0
        case 5...9: multiplier = 1.25
        case 10...19: multiplier = 1.6
        case 20...34: multiplier = 2.0
        case 35...54: multiplier = 2.5
        default: multiplier = 3.0
        }
        return Int((100.0 * multiplier).rounded())
    }

    // MARK: - Deterministic Endless Generation

    private mutating func ensureSegments(count: Int) {
        while segments.count < count {
            appendNextSegment()
        }
    }

    private mutating func appendNextSegment() {
        let id = nextSegmentId
        nextSegmentId += 1
        let bark = rng.nextInt(in: 0...2)

        // Bottom 2 starter logs are always branch-free so the player starts cleanly
        if id < 2 {
            segments.append(TreeSegment(id: id, branch: .none, barkVariant: bark))
            lastBranchSegment = .none
            consecutiveEmptyGaps += 1
            return
        }

        // INVARIANT: Always leave at least 1 gap (.none) immediately after ANY branch!
        if lastBranchSegment != .none {
            segments.append(TreeSegment(id: id, branch: .none, barkVariant: bark))
            lastBranchSegment = .none
            consecutiveEmptyGaps = 1
            return
        }

        // Early game occasionally includes a 2-log breathing gap; later settles into crisp 1-log gaps
        let extraGapProbability: Double
        if id < 18 {
            extraGapProbability = 0.34
        } else if id < 45 {
            extraGapProbability = 0.20
        } else {
            extraGapProbability = 0.12
        }

        if consecutiveEmptyGaps == 1 && rng.nextBool(probability: extraGapProbability) {
            segments.append(TreeSegment(id: id, branch: .none, barkVariant: bark))
            lastBranchSegment = .none
            consecutiveEmptyGaps += 1
            return
        }

        // Spawn strictly ONE branch on either the left or right side
        let side: BranchSide = rng.nextBool(probability: 0.5) ? .left : .right
        segments.append(TreeSegment(id: id, branch: side, barkVariant: bark))
        lastBranchSegment = side
        consecutiveEmptyGaps = 0
    }
}
