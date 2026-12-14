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
/// 1. Strictly ONE branch (.left or .right) on EVERY SINGLE choppable segment (branch at every chop!).
/// 2. Identical endless tree across all devices sharing the same 64-bit seed.
/// 3. Exact 0.5-second penalty whenever the player chops on the branch side.
public struct TimberTreeEngine: Sendable {
    public static let wrongSidePenaltySeconds: Double = 0.5
    public static let hardWrongSidePenaltySeconds: Double = 0.7
    public static let defaultVisibleCount: Int = 14
    private static let maxConsecutiveSameSide: Int = 4

    public let seed: UInt64
    public let difficulty: Int
    public private(set) var segments: [TreeSegment] = []
    public private(set) var lumberjackSide: TreeSide = .left
    public private(set) var chops: Int = 0
    public private(set) var score: Int = 0
    public private(set) var currentStreak: Int = 0
    public private(set) var bestStreak: Int = 0
    public private(set) var penalties: Int = 0

    private var rng: SplitMix64
    private var nextSegmentId: Int = 0
    private var lastBranchSide: BranchSide = .none
    private var sameSideRun: Int = 0

    public init(seed: UInt64, difficulty: Int = 1, initialVisibleCount: Int = TimberTreeEngine.defaultVisibleCount) {
        self.seed = seed
        self.difficulty = max(1, min(2, difficulty))
        self.rng = SplitMix64(seed: seed)
        ensureSegments(count: max(8, initialVisibleCount))
        // Start lumberjack cleanly on the safe side opposite the very first branch
        if let firstBranch = segments.first?.branch {
            self.lumberjackSide = (firstBranch == .left) ? .right : .left
        }
    }

    /// Returns the safe side opposite the active bottom segment's branch.
    public var safeSides: [TreeSide] {
        guard let bottom = segments.first else { return [.left, .right] }
        switch bottom.branch {
        case .left: return [.right]
        case .right: return [.left]
        case .none: return [.left, .right]
        }
    }

    /// Attempts to position the character on `side` and chop the bottom log.
    /// Chopping on the branch side triggers an exact 0.5s bonk penalty; opposite side cleanly chops!
    @discardableResult
    public mutating func attemptChop(on side: TreeSide) -> TimberChopOutcome {
        ensureSegments(count: Self.defaultVisibleCount)
        lumberjackSide = side

        let currentBottom = segments[0]

        // Wrong side: branch is on the side the player tried to chop!
        if currentBottom.branch.conflicts(with: side) {
            currentStreak = 0
            penalties += 1
            let penaltySec = difficulty >= 2 ? Self.hardWrongSidePenaltySeconds : Self.wrongSidePenaltySeconds
            return .penalized(
                attemptedSide: side,
                penaltySeconds: penaltySec,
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

    // MARK: - Deterministic Endless Generation (Branch on Every Single Segment!)

    private mutating func ensureSegments(count: Int) {
        while segments.count < count {
            appendNextSegment()
        }
    }

    private mutating func appendNextSegment() {
        let id = nextSegmentId
        nextSegmentId += 1
        let bark = rng.nextInt(in: 0...2)

        // Every segment strictly has a branch on either .left or .right
        // Normal caps at 4 same-side in a row (50/50); Hard switches much more aggressively (max 2 same-side, 72% flip).
        let maxRun = difficulty >= 2 ? 2 : Self.maxConsecutiveSameSide
        let side: BranchSide
        if lastBranchSide != .none && sameSideRun >= maxRun {
            side = (lastBranchSide == .left) ? .right : .left
        } else if difficulty >= 2 && lastBranchSide != .none {
            let shouldFlip = rng.nextBool(probability: 0.72)
            side = shouldFlip ? ((lastBranchSide == .left) ? .right : .left) : lastBranchSide
        } else {
            side = rng.nextBool(probability: 0.5) ? .left : .right
        }

        if side == lastBranchSide {
            sameSideRun += 1
        } else {
            lastBranchSide = side
            sameSideRun = 1
        }

        segments.append(TreeSegment(id: id, branch: side, barkVariant: bark))
    }
}
