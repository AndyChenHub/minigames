import Foundation

// MARK: - 1. Speed Match (Ascending N-Back Card Symbol Sprint)

public enum SpeedMatchSymbol: Int, CaseIterable, Codable, Hashable, Sendable {
    case circle = 0
    case triangle = 1
    case square = 2
    case star = 3
    case diamond = 4
    case clover = 5
    case hexagon = 6

    public var displayName: String {
        switch self {
        case .circle: return "Circle"
        case .triangle: return "Triangle"
        case .square: return "Square"
        case .star: return "Star"
        case .diamond: return "Diamond"
        case .clover: return "Clover"
        case .hexagon: return "Hexagon"
        }
    }

    public var systemImage: String {
        switch self {
        case .circle: return "circle.fill"
        case .triangle: return "triangle.fill"
        case .square: return "square.fill"
        case .star: return "star.fill"
        case .diamond: return "diamond.fill"
        case .clover: return "suit.club.fill"
        case .hexagon: return "hexagon.fill"
        }
    }

    public var colorHex: UInt32 {
        switch self {
        case .circle: return 0xEF4444
        case .triangle: return 0xF59E0B
        case .square: return 0x3B82F6
        case .star: return 0xEAB308
        case .diamond: return 0x10B981
        case .clover: return 0x8B5CF6
        case .hexagon: return 0xEC4899
        }
    }

    public var deepColorHex: UInt32 {
        switch self {
        case .circle: return 0xB91C1C
        case .triangle: return 0xB45309
        case .square: return 0x1D4ED8
        case .star: return 0xA16207
        case .diamond: return 0x047857
        case .clover: return 0x6D28D9
        case .hexagon: return 0xBE185D
        }
    }
}

public struct SpeedMatchAnswerOutcome: Equatable, Sendable {
    public let isCorrect: Bool
    public let expectedSymbol: SpeedMatchSymbol
    public let previousLevel: Int
    public let newLevel: Int
    public let didLevelUp: Bool
}

public struct SpeedMatchEngine: Sendable, Equatable {
    public static let defaultCardsPerLevel: Int = 10

    public let seed: UInt64
    public let difficulty: Int
    public let cardsPerLevel: Int
    /// Strictly increments on every dealt card across the match (drives distinct SwiftUI card transitions).
    public private(set) var cardIndex: Int = 0
    /// Current N-back level: Level 1 = 1 card back, Level 2 = 2 cards back, Level 3 = 3 cards back, etc.
    public private(set) var level: Int = 1
    /// Correct answers completed inside the current level (`0..<cardsPerLevel`).
    public private(set) var levelProgress: Int = 0
    /// Recent cards dealt within the current level (`history.last` is always `currentSymbol`).
    public private(set) var history: [SpeedMatchSymbol]
    public private(set) var currentSymbol: SpeedMatchSymbol
    public private(set) var hasStartedMatching: Bool = false

    private let pool: [SpeedMatchSymbol]
    private var rng: SplitMix64

    /// Number of positions behind the current card to compare against.
    public var nBack: Int { level }

    /// 1-based starter slot currently shown while memorizing a level's opening `nBack` cards.
    public var primingCardNumber: Int { min(history.count, nBack) }

    /// Reference symbol `nBack` cards behind `currentSymbol`, or `nil` while memorizing starter cards.
    public var targetSymbol: SpeedMatchSymbol? {
        guard hasStartedMatching, history.count > nBack else { return nil }
        return history[history.count - 1 - nBack]
    }

    /// Active comparison symbol while matching (1-back on Level 1, 2-back on Level 2, etc.).
    public var previousSymbol: SpeedMatchSymbol? {
        if let target = targetSymbol { return target }
        guard history.count >= 2 else { return nil }
        return history[history.count - 2]
    }

    public init(seed: UInt64, difficulty: Int = 1, cardsPerLevel: Int = SpeedMatchEngine.defaultCardsPerLevel) {
        self.seed = seed
        self.difficulty = max(1, min(2, difficulty))
        self.cardsPerLevel = max(1, cardsPerLevel)
        self.pool = self.difficulty >= 2
            ? SpeedMatchSymbol.allCases
            : Array(SpeedMatchSymbol.allCases.prefix(5))
        var gen = SplitMix64(seed: SplitMix64.deriveSeed(base: seed, salt: 0x50EED))
        let starter = self.pool[gen.nextInt(in: 0...(self.pool.count - 1))]
        self.currentSymbol = starter
        self.history = [starter]
        self.rng = gen
    }

    public var isCurrentMatch: Bool {
        guard let target = targetSymbol else { return false }
        return target == currentSymbol
    }

    /// Advances one starter card while memorizing the opening `nBack` cards of the current level.
    /// Returns `true` when the first comparison card is dealt and YES/NO input opens.
    @discardableResult
    public mutating func advanceStarterCard() -> Bool {
        guard !hasStartedMatching else { return true }
        if history.count < nBack {
            let next = randomPoolSymbol()
            history.append(next)
            currentSymbol = next
            cardIndex += 1
            return false
        }
        hasStartedMatching = true
        dealComparisonCard()
        return true
    }

    /// Advances through any remaining starter cards so the first comparison card of the level is active immediately.
    public mutating func beginMatching() {
        while !hasStartedMatching {
            _ = advanceStarterCard()
        }
    }

    /// Evaluates whether the current card matches the symbol `nBack` cards behind it.
    /// Every `cardsPerLevel` (default 10) correct answers advances to the next N-back level.
    @discardableResult
    public mutating func submitAnswer(matchesTarget guess: Bool) -> SpeedMatchAnswerOutcome? {
        guard hasStartedMatching, let expected = targetSymbol else { return nil }
        let prevLevel = level
        let correct = (guess == (expected == currentSymbol))
        if correct {
            levelProgress += 1
            if levelProgress >= cardsPerLevel {
                level += 1
                levelProgress = 0
                hasStartedMatching = false
                let starter = randomPoolSymbol()
                history = [starter]
                currentSymbol = starter
                cardIndex += 1
                return SpeedMatchAnswerOutcome(
                    isCorrect: true,
                    expectedSymbol: expected,
                    previousLevel: prevLevel,
                    newLevel: level,
                    didLevelUp: true
                )
            }
        }
        dealComparisonCard()
        return SpeedMatchAnswerOutcome(
            isCorrect: correct,
            expectedSymbol: expected,
            previousLevel: prevLevel,
            newLevel: level,
            didLevelUp: false
        )
    }

    /// Convenience wrapper evaluating against the active `nBack` comparison target.
    @discardableResult
    public mutating func answer(matchesPrevious guess: Bool) -> Bool {
        submitAnswer(matchesTarget: guess)?.isCorrect ?? false
    }

    private mutating func randomPoolSymbol() -> SpeedMatchSymbol {
        pool[rng.nextInt(in: 0...(pool.count - 1))]
    }

    private mutating func dealComparisonCard() {
        let target = history[history.count - nBack]
        cardIndex += 1
        // ~47% match probability against the N-back card prevents single-button spamming.
        let next: SpeedMatchSymbol
        if rng.nextBool(probability: 0.47) {
            next = target
        } else {
            let others = pool.filter { $0 != target }
            next = others[rng.nextInt(in: 0...(others.count - 1))]
        }
        history.append(next)
        let maxRetained = max(64, nBack + 8)
        if history.count > maxRetained {
            history.removeFirst(history.count - (nBack + 2))
        }
        currentSymbol = next
    }
}

// MARK: - 2. Memory Matrix (Adaptive Spatial Tile Recall)

public struct MatrixCoord: Hashable, Codable, Sendable {
    public let row: Int
    public let col: Int

    public init(row: Int, col: Int) {
        self.row = row
        self.col = col
    }
}

public enum MemoryMatrixTapResult: Equatable, Sendable {
    case ignored
    case hit(remaining: Int)
    case boardCleared(tileCount: Int, nextTileCount: Int)
    case miss(expected: Set<MatrixCoord>)
}

public struct MemoryMatrixEngine: Sendable, Equatable {
    public let seed: UInt64
    public let difficulty: Int
    public private(set) var boardIndex: Int = 0
    public private(set) var rows: Int = 3
    public private(set) var cols: Int = 3
    public private(set) var tileCount: Int = 3
    public private(set) var targetTiles: Set<MatrixCoord> = []
    public private(set) var foundTiles: Set<MatrixCoord> = []
    public private(set) var wrongTile: MatrixCoord? = nil
    public private(set) var peakTileCount: Int = 3

    private static let minTilesNormal = 3
    private static let minTilesHard = 4
    private static let maxTiles = 18

    public init(seed: UInt64, difficulty: Int = 1) {
        self.seed = seed
        self.difficulty = max(1, min(2, difficulty))
        self.tileCount = self.difficulty >= 2 ? 4 : 3
        self.peakTileCount = self.tileCount
        generateCurrentBoard()
    }

    /// Preview visibility duration in seconds scaled smoothly to tile count and difficulty.
    public var previewDurationSeconds: Double {
        let base = 0.95 + Double(max(0, tileCount - 3)) * 0.14
        return difficulty >= 2 ? max(0.75, base * 0.80) : base
    }

    public static func dimensions(for tileCount: Int) -> (rows: Int, cols: Int) {
        switch tileCount {
        case ...3: return (3, 3)
        case 4: return (3, 4)
        case 5...6: return (4, 4)
        case 7: return (4, 5)
        case 8...9: return (5, 5)
        case 10: return (5, 6)
        default: return (6, 6)
        }
    }

    @discardableResult
    public mutating func tap(_ coord: MatrixCoord) -> MemoryMatrixTapResult {
        guard coord.row >= 0, coord.row < rows, coord.col >= 0, coord.col < cols else {
            return .ignored
        }
        guard wrongTile == nil, !foundTiles.contains(coord) else {
            return .ignored
        }
        if targetTiles.contains(coord) {
            foundTiles.insert(coord)
            let remaining = targetTiles.count - foundTiles.count
            if remaining == 0 {
                let cleared = tileCount
                tileCount = min(Self.maxTiles, tileCount + 1)
                peakTileCount = max(peakTileCount, tileCount)
                return .boardCleared(tileCount: cleared, nextTileCount: tileCount)
            }
            return .hit(remaining: remaining)
        } else {
            wrongTile = coord
            let floorTiles = difficulty >= 2 ? Self.minTilesHard : Self.minTilesNormal
            tileCount = max(floorTiles, tileCount - 1)
            return .miss(expected: targetTiles)
        }
    }

    public mutating func advanceToNextBoard() {
        boardIndex += 1
        generateCurrentBoard()
    }

    private mutating func generateCurrentBoard() {
        let dims = Self.dimensions(for: tileCount)
        rows = dims.rows
        cols = dims.cols
        foundTiles.removeAll()
        wrongTile = nil

        var allCells: [MatrixCoord] = []
        allCells.reserveCapacity(rows * cols)
        for r in 0..<rows {
            for c in 0..<cols {
                allCells.append(MatrixCoord(row: r, col: c))
            }
        }
        let salt = UInt64(boardIndex &+ 1) &* 0xA24B_AED4_963E_E407 ^ UInt64(tileCount &* 17)
        var rng = SplitMix64(seed: SplitMix64.deriveSeed(base: seed, salt: salt))
        let shuffled = rng.shuffled(allCells)
        targetTiles = Set(shuffled.prefix(min(tileCount, shuffled.count)))
    }
}

// MARK: - 3. Lost in Migration (Eriksen Flanker Bird Flock)

public enum FlockFormation: Int, CaseIterable, Sendable {
    case vRight = 0
    case vUp = 1
    case cross = 2
    case diamond = 3
    case horizontalLine = 4
    case verticalLine = 5
    case vLeft = 6
    case vDown = 7

    /// Five normalized offsets relative to flock center; index `0` is ALWAYS the target center bird.
    /// Every pair of birds has normalized separation `>= 0.24` so beaks, wings, and tails never overlap.
    public var relativeOffsets: [(dx: Double, dy: Double)] {
        switch self {
        case .vRight:
            return [(0, 0), (-0.22, -0.18), (-0.22, 0.18), (-0.44, -0.36), (-0.44, 0.36)]
        case .vLeft:
            return [(0, 0), (0.22, -0.18), (0.22, 0.18), (0.44, -0.36), (0.44, 0.36)]
        case .vUp:
            return [(0, 0), (-0.19, 0.21), (0.19, 0.21), (-0.38, 0.42), (0.38, 0.42)]
        case .vDown:
            return [(0, 0), (-0.19, -0.21), (0.19, -0.21), (-0.38, -0.42), (0.38, -0.42)]
        case .cross:
            return [(0, 0), (0, -0.26), (0, 0.26), (-0.26, 0), (0.26, 0)]
        case .diamond:
            return [(0, 0), (-0.22, -0.22), (0.22, -0.22), (-0.22, 0.22), (0.22, 0.22)]
        case .horizontalLine:
            return [(0, 0), (-0.24, 0), (-0.48, 0), (0.24, 0), (0.48, 0)]
        case .verticalLine:
            return [(0, 0), (0, -0.24), (0, -0.48), (0, 0.24), (0, 0.48)]
        }
    }

    /// Precomputed purely spatial `(dy, dx)` draw order so index `0` receives zero layering highlight.
    public var sortedDrawOrder: [Int] {
        switch self {
        case .vRight: return [3, 1, 0, 2, 4]
        case .vLeft: return [3, 1, 0, 2, 4]
        case .vUp: return [0, 1, 2, 3, 4]
        case .vDown: return [3, 4, 1, 2, 0]
        case .cross: return [1, 3, 0, 4, 2]
        case .diamond: return [1, 2, 0, 3, 4]
        case .horizontalLine: return [2, 1, 0, 3, 4]
        case .verticalLine: return [2, 1, 0, 3, 4]
        }
    }

    /// Maximum positive offset extents along each cardinal direction from `(0, 0)` for edge-safe clamping.
    public var maxExtents: (negX: Double, posX: Double, negY: Double, posY: Double) {
        switch self {
        case .vRight: return (0.44, 0.0, 0.36, 0.36)
        case .vLeft: return (0.0, 0.44, 0.36, 0.36)
        case .vUp: return (0.38, 0.38, 0.0, 0.42)
        case .vDown: return (0.38, 0.38, 0.42, 0.0)
        case .cross: return (0.26, 0.26, 0.26, 0.26)
        case .diamond: return (0.22, 0.22, 0.22, 0.22)
        case .horizontalLine: return (0.48, 0.48, 0.0, 0.0)
        case .verticalLine: return (0.0, 0.0, 0.48, 0.48)
        }
    }
}

public struct BirdFlockTrial: Equatable, Sendable {
    public let index: Int
    public let formation: FlockFormation
    public let centerDirection: CardinalDirection
    public let flankerDirection: CardinalDirection
    public let centerOffsetX: Double
    public let centerOffsetY: Double

    public var isCongruent: Bool {
        centerDirection == flankerDirection
    }
}

public struct LostInMigrationEngine: Sendable, Equatable {
    /// Shared layout constants guaranteeing clear sky separation between every bird in all 8 formations.
    public static let flockSpreadFactor: Double = 0.80
    public static let birdRadiusFactor: Double = 0.052
    public static let birdMaxReachMultiplier: Double = 1.52
    public static let birdBobAmplitudeFactor: Double = 0.004

    public let seed: UInt64
    public let difficulty: Int
    public private(set) var trialIndex: Int = 0
    public private(set) var currentTrial: BirdFlockTrial

    public init(seed: UInt64, difficulty: Int = 1) {
        self.seed = seed
        self.difficulty = max(1, min(2, difficulty))
        self.currentTrial = Self.generateTrial(at: 0, seed: seed, difficulty: self.difficulty)
    }

    @discardableResult
    public mutating func answer(_ guess: CardinalDirection) -> Bool {
        let previous = currentTrial
        let correct = (guess == previous.centerDirection)
        trialIndex += 1
        currentTrial = Self.generateTrial(at: trialIndex, seed: seed, difficulty: difficulty, avoiding: previous)
        return correct
    }

    public static func generateTrial(at index: Int, seed: UInt64, difficulty: Int) -> BirdFlockTrial {
        generateTrial(at: index, seed: seed, difficulty: difficulty, attempt: 0)
    }

    private static func generateTrial(
        at index: Int,
        seed: UInt64,
        difficulty: Int,
        avoiding previous: BirdFlockTrial
    ) -> BirdFlockTrial {
        for attempt in 0..<5 {
            let candidate = generateTrial(at: index, seed: seed, difficulty: difficulty, attempt: attempt)
            if candidate.formation != previous.formation
                || candidate.centerDirection != previous.centerDirection
                || candidate.flankerDirection != previous.flankerDirection {
                return candidate
            }
        }
        return generateTrial(at: index, seed: seed, difficulty: difficulty, attempt: 5)
    }

    private static func generateTrial(at index: Int, seed: UInt64, difficulty: Int, attempt: Int) -> BirdFlockTrial {
        let attemptSalt = UInt64(attempt) &* 0x517C_C1B7_2722_0A95
        let salt = UInt64(index &+ 1) &* 0x9E37_79B9_7F4A_7C15 ^ 0xB18D_F10C ^ attemptSalt
        var rng = SplitMix64(seed: SplitMix64.deriveSeed(base: seed, salt: salt))

        let dirs = CardinalDirection.allCases
        let centerDir = dirs[rng.nextInt(in: 0...(dirs.count - 1))]
        let formations = FlockFormation.allCases
        let formation = formations[rng.nextInt(in: 0...(formations.count - 1))]

        // Escalate incongruent flankers with trial index and difficulty.
        let baseIncongruent = difficulty >= 2 ? 0.78 : 0.58
        let incongruentProb = min(0.88, baseIncongruent + Double(min(index, 25)) * 0.01)
        let flankerDir: CardinalDirection
        if rng.nextBool(probability: incongruentProb) {
            let distractors = dirs.filter { $0 != centerDir }
            flankerDir = distractors[rng.nextInt(in: 0...(distractors.count - 1))]
        } else {
            flankerDir = centerDir
        }

        // Subtle shift inside the sky so the eye must relocate the flock center.
        let jitter = difficulty >= 2 ? 0.11 : 0.06
        let ox = rng.nextDouble(in: -jitter...jitter)
        let oy = rng.nextDouble(in: -jitter...jitter)

        return BirdFlockTrial(
            index: index,
            formation: formation,
            centerDirection: centerDir,
            flankerDirection: flankerDir,
            centerOffsetX: ox,
            centerOffsetY: oy
        )
    }
}

// MARK: - 4. Color Match (Two-Card Lumosity Stroop)

public enum StroopColor: Int, CaseIterable, Codable, Hashable, Sendable {
    case red = 0
    case blue = 1
    case green = 2
    case yellow = 3
    case purple = 4

    public var word: String {
        switch self {
        case .red: return "RED"
        case .blue: return "BLUE"
        case .green: return "GREEN"
        case .yellow: return "YELLOW"
        case .purple: return "PURPLE"
        }
    }

    /// Vibrant high-contrast ink hex optimized for dark obsidian cards.
    public var inkHex: UInt32 {
        switch self {
        case .red: return 0xFF4D5A
        case .blue: return 0x38BDF8
        case .green: return 0x34D399
        case .yellow: return 0xFACC15
        case .purple: return 0xC084FC
        }
    }
}

public struct ColorMatchTrial: Equatable, Sendable {
    public let index: Int
    /// Top card: player reads its written MEANING (neutral on Normal, double-Stroop tinted on Hard).
    public let meaningWord: StroopColor
    public let meaningCardInk: StroopColor
    /// Bottom card: player checks its INK COLOR (ignores its written word).
    public let colorCardWord: StroopColor
    public let colorCardInk: StroopColor

    /// True when the top card's written MEANING matches the bottom card's INK COLOR.
    public var isMatch: Bool {
        meaningWord == colorCardInk
    }
}

public struct ColorMatchEngine: Sendable, Equatable {
    public let seed: UInt64
    public let difficulty: Int
    public private(set) var trialIndex: Int = 0
    public private(set) var currentTrial: ColorMatchTrial

    public init(seed: UInt64, difficulty: Int = 1) {
        self.seed = seed
        self.difficulty = max(1, min(2, difficulty))
        self.currentTrial = Self.generateTrial(at: 0, seed: seed, difficulty: self.difficulty)
    }

    @discardableResult
    public mutating func answer(isMatch guess: Bool) -> Bool {
        let previous = currentTrial
        let correct = (guess == previous.isMatch)
        trialIndex += 1
        currentTrial = Self.generateTrial(at: trialIndex, seed: seed, difficulty: difficulty, avoiding: previous)
        return correct
    }

    public static func generateTrial(at index: Int, seed: UInt64, difficulty: Int) -> ColorMatchTrial {
        generateTrial(at: index, seed: seed, difficulty: difficulty, attempt: 0)
    }

    private static func generateTrial(
        at index: Int,
        seed: UInt64,
        difficulty: Int,
        avoiding previous: ColorMatchTrial
    ) -> ColorMatchTrial {
        for attempt in 0..<5 {
            let candidate = generateTrial(at: index, seed: seed, difficulty: difficulty, attempt: attempt)
            if candidate.meaningWord != previous.meaningWord
                || candidate.colorCardWord != previous.colorCardWord
                || candidate.colorCardInk != previous.colorCardInk {
                return candidate
            }
        }
        return generateTrial(at: index, seed: seed, difficulty: difficulty, attempt: 5)
    }

    private static func generateTrial(at index: Int, seed: UInt64, difficulty: Int, attempt: Int) -> ColorMatchTrial {
        let attemptSalt = UInt64(attempt) &* 0x94D0_49BB_1331_11EB
        let salt = UInt64(index &+ 1) &* 0xBF58_476D_1CE4_E5B9 ^ 0xC010_4AAA ^ attemptSalt
        var rng = SplitMix64(seed: SplitMix64.deriveSeed(base: seed, salt: salt))

        let pool = difficulty >= 2 ? StroopColor.allCases : Array(StroopColor.allCases.prefix(4))
        let meaningWord = pool[rng.nextInt(in: 0...(pool.count - 1))]
        let shouldMatch = rng.nextBool(probability: 0.5)

        let colorCardInk: StroopColor
        if shouldMatch {
            colorCardInk = meaningWord
        } else {
            let others = pool.filter { $0 != meaningWord }
            colorCardInk = others[rng.nextInt(in: 0...(others.count - 1))]
        }

        let trapProb = difficulty >= 2 ? 0.85 : 0.65
        let meaningCardInk: StroopColor = rng.nextBool(probability: trapProb)
            ? pool.filter { $0 != meaningWord }[rng.nextInt(in: 0...(pool.count - 2))]
            : meaningWord

        let colorCardWord: StroopColor
        if !shouldMatch && rng.nextBool(probability: 0.55) {
            colorCardWord = meaningWord
        } else if rng.nextBool(probability: trapProb) {
            let others = pool.filter { $0 != colorCardInk }
            colorCardWord = others[rng.nextInt(in: 0...(others.count - 1))]
        } else {
            colorCardWord = colorCardInk
        }

        return ColorMatchTrial(
            index: index,
            meaningWord: meaningWord,
            meaningCardInk: meaningCardInk,
            colorCardWord: colorCardWord,
            colorCardInk: colorCardInk
        )
    }
}

// MARK: - 5. Chalkboard Challenge (Compare Two Math Expressions)

public enum ChalkboardChoice: Equatable, Sendable {
    case left
    case equal
    case right
}

public struct ChalkboardTrial: Equatable, Sendable {
    public let index: Int
    public let tier: Int
    public let leftText: String
    public let rightText: String
    public let leftValue: Int
    public let rightValue: Int

    public var expected: ChalkboardChoice {
        if leftValue > rightValue { return .left }
        if rightValue > leftValue { return .right }
        return .equal
    }
}

public struct ChalkboardEngine: Sendable, Equatable {
    public let seed: UInt64
    public let difficulty: Int
    public private(set) var trialIndex: Int = 0
    public private(set) var level: Int = 1
    public private(set) var tierCorrectStreak: Int = 0
    public private(set) var currentTrial: ChalkboardTrial

    public init(seed: UInt64, difficulty: Int = 1) {
        self.seed = seed
        self.difficulty = max(1, min(2, difficulty))
        self.level = self.difficulty >= 2 ? 2 : 1
        self.currentTrial = Self.generateTrial(at: 0, tier: self.level, seed: seed)
    }

    @discardableResult
    public mutating func answer(_ choice: ChalkboardChoice) -> Bool {
        let correct = (choice == currentTrial.expected)
        if correct {
            tierCorrectStreak += 1
            if tierCorrectStreak >= 3 {
                tierCorrectStreak = 0
                level = min(4, level + 1)
            }
        } else {
            tierCorrectStreak = 0
            level = max(difficulty >= 2 ? 2 : 1, level - 1)
        }
        trialIndex += 1
        currentTrial = Self.generateTrial(at: trialIndex, tier: level, seed: seed)
        return correct
    }

    public static func generateTrial(at index: Int, tier: Int, seed: UInt64) -> ChalkboardTrial {
        let salt = UInt64(index &+ 1) &* 0x94D0_49BB_1331_11EB ^ UInt64(tier &* 41)
        var rng = SplitMix64(seed: SplitMix64.deriveSeed(base: seed, salt: salt))

        let makeEqual = rng.nextBool(probability: 0.24)
        let left = expression(tier: tier, rng: &rng)
        let right: (text: String, value: Int)

        if makeEqual {
            right = expressionTargeting(value: left.value, tier: tier, avoiding: left.text, rng: &rng)
        } else {
            let deltaOptions = tier <= 1 ? [-4, -3, -2, -1, 1, 2, 3, 4] : [-8, -5, -3, -2, -1, 1, 2, 3, 5, 8]
            let delta = deltaOptions[rng.nextInt(in: 0...(deltaOptions.count - 1))]
            let target = max(2, left.value + delta)
            if target == left.value {
                right = expressionTargeting(value: left.value + 2, tier: tier, avoiding: left.text, rng: &rng)
            } else {
                right = expressionTargeting(value: target, tier: tier, avoiding: left.text, rng: &rng)
            }
        }

        return ChalkboardTrial(
            index: index,
            tier: tier,
            leftText: left.text,
            rightText: right.text,
            leftValue: left.value,
            rightValue: right.value
        )
    }

    private static func expression(tier: Int, rng: inout SplitMix64) -> (text: String, value: Int) {
        switch tier {
        case 1:
            let kind = rng.nextInt(in: 0...2)
            if kind == 0 {
                let a = rng.nextInt(in: 4...19)
                let b = rng.nextInt(in: 3...15)
                return ("\(a) + \(b)", a + b)
            } else if kind == 1 {
                let b = rng.nextInt(in: 3...14)
                let ans = rng.nextInt(in: 5...24)
                return ("\(b + ans) − \(b)", ans)
            } else {
                let a = rng.nextInt(in: 2...8)
                let b = rng.nextInt(in: 2...7)
                return ("\(a) × \(b)", a * b)
            }
        case 2:
            let kind = rng.nextInt(in: 0...3)
            if kind == 0 {
                let a = rng.nextInt(in: 14...42)
                let b = rng.nextInt(in: 9...32)
                return ("\(a) + \(b)", a + b)
            } else if kind == 1 {
                let b = rng.nextInt(in: 11...28)
                let ans = rng.nextInt(in: 12...45)
                return ("\(b + ans) − \(b)", ans)
            } else if kind == 2 {
                let a = rng.nextInt(in: 4...12)
                let b = rng.nextInt(in: 3...9)
                return ("\(a) × \(b)", a * b)
            } else {
                let d = rng.nextInt(in: 2...9)
                let q = rng.nextInt(in: 4...12)
                return ("\(d * q) ÷ \(d)", q)
            }
        case 3:
            let kind = rng.nextInt(in: 0...2)
            if kind == 0 {
                let a = rng.nextInt(in: 3...9)
                let b = rng.nextInt(in: 3...8)
                let c = rng.nextInt(in: 4...16)
                return ("(\(a) × \(b)) + \(c)", a * b + c)
            } else if kind == 1 {
                let a = rng.nextInt(in: 5...11)
                let b = rng.nextInt(in: 4...9)
                let c = rng.nextInt(in: 3...min(15, a * b - 2))
                return ("(\(a) × \(b)) − \(c)", a * b - c)
            } else {
                let half = rng.nextInt(in: 8...38)
                return ("50% of \(half * 2)", half)
            }
        default:
            let kind = rng.nextInt(in: 0...3)
            if kind == 0 {
                let q = rng.nextInt(in: 6...24)
                return ("25% of \(q * 4)", q)
            } else if kind == 1 {
                let tenth = rng.nextInt(in: 3...18)
                let pct = [20, 30, 40][rng.nextInt(in: 0...2)]
                return ("\(pct)% of \(tenth * 10)", (tenth * pct) / 10)
            } else if kind == 2 {
                let d = rng.nextInt(in: 3...8)
                let q = rng.nextInt(in: 4...12)
                let m = rng.nextInt(in: 2...5)
                return ("(\(d * q) ÷ \(d)) × \(m)", q * m)
            } else {
                let third = rng.nextInt(in: 5...22)
                return ("2/3 of \(third * 3)", third * 2)
            }
        }
    }

    private static func expressionTargeting(
        value: Int,
        tier: Int,
        avoiding existing: String,
        rng: inout SplitMix64
    ) -> (text: String, value: Int) {
        let safeVal = max(2, value)
        for _ in 0..<10 {
            let roll = rng.nextInt(in: 0...4)
            let candidate: String
            switch roll {
            case 0:
                if safeVal <= 3 {
                    candidate = "1 + \(safeVal - 1)"
                } else {
                    let minSplit = max(2, min(safeVal / 2, tier >= 2 ? safeVal / 4 : 2))
                    let maxSplit = max(minSplit, safeVal - minSplit)
                    let split = rng.nextInt(in: minSplit...maxSplit)
                    candidate = "\(split) + \(safeVal - split)"
                }
            case 1:
                let minExtra = tier >= 2 ? 7 : 3
                let maxExtra = max(minExtra, tier * 9 + 8)
                let extra = rng.nextInt(in: minExtra...maxExtra)
                candidate = "\(safeVal + extra) − \(extra)"
            case 2 where tier >= 2 && safeVal <= 12:
                let d = rng.nextInt(in: 2...9)
                candidate = "\(safeVal * d) ÷ \(d)"
            case 3 where tier >= 3:
                if safeVal >= 14 && rng.nextBool(probability: 0.55) {
                    let a = rng.nextInt(in: 2...8)
                    let b = rng.nextInt(in: 2...max(2, min(9, (safeVal - 2) / a)))
                    let prod = a * b
                    let rem = safeVal - prod
                    if rem > 0 {
                        candidate = "(\(a) × \(b)) + \(rem)"
                    } else if rem < 0 {
                        candidate = "(\(a) × \(b)) − \(-rem)"
                    } else {
                        candidate = "\(a) × \(b)"
                    }
                } else if tier >= 4 && safeVal <= 28 && rng.nextBool(probability: 0.5) {
                    candidate = "25% of \(safeVal * 4)"
                } else {
                    candidate = "50% of \(safeVal * 2)"
                }
            default:
                let divisors = (2...12).filter { safeVal % $0 == 0 && safeVal / $0 >= 2 && safeVal / $0 <= 12 }
                if let f = divisors.isEmpty ? nil : divisors[rng.nextInt(in: 0...(divisors.count - 1))] {
                    candidate = "\(f) × \(safeVal / f)"
                } else {
                    let minSplit = max(1, min(safeVal / 2, safeVal / 3))
                    let maxSplit = max(minSplit, safeVal - minSplit)
                    let split = rng.nextInt(in: minSplit...maxSplit)
                    candidate = "\(split) + \(safeVal - split)"
                }
            }
            if candidate != existing {
                return (candidate, safeVal)
            }
        }
        return ("\(safeVal)", safeVal)
    }
}

// MARK: - 6. Ebb and Flow (Task-Switching Pond Leaves)

public enum EbbFlowRule: Int, Codable, Hashable, Sendable {
    /// Green leaves: answer which direction the leaf tips are POINTING.
    case pointing = 0
    /// Orange leaves: answer which direction the leaves are MOVING across the pond.
    case moving = 1

    public var badgeTitle: String {
        switch self {
        case .pointing: return "GREEN → POINTING"
        case .moving: return "ORANGE → MOVING"
        }
    }

    public var promptHint: String {
        switch self {
        case .pointing: return "Which way do the leaves POINT?"
        case .moving: return "Which way do the leaves DRIFT?"
        }
    }
}

public struct LeafSeed: Equatable, Sendable {
    public let baseX: Double
    public let baseY: Double
    public let scale: Double
    public let speedFactor: Double
}

public struct EbbAndFlowTrial: Equatable, Sendable {
    public let index: Int
    public let rule: EbbFlowRule
    public let pointingDirection: CardinalDirection
    public let movingDirection: CardinalDirection
    public let leaves: [LeafSeed]

    public var expectedDirection: CardinalDirection {
        switch rule {
        case .pointing: return pointingDirection
        case .moving: return movingDirection
        }
    }
}

public struct EbbAndFlowEngine: Sendable, Equatable {
    public let seed: UInt64
    public let difficulty: Int
    public private(set) var trialIndex: Int = 0
    public private(set) var currentTrial: EbbAndFlowTrial

    public init(seed: UInt64, difficulty: Int = 1) {
        self.seed = seed
        self.difficulty = max(1, min(2, difficulty))
        self.currentTrial = Self.generateTrial(at: 0, previousRule: nil, seed: seed, difficulty: self.difficulty)
    }

    @discardableResult
    public mutating func answer(_ guess: CardinalDirection) -> Bool {
        let previous = currentTrial
        let correct = (guess == previous.expectedDirection)
        trialIndex += 1
        currentTrial = Self.generateTrial(
            at: trialIndex,
            previousRule: previous.rule,
            seed: seed,
            difficulty: difficulty,
            avoiding: previous
        )
        return correct
    }

    public static func generateTrial(
        at index: Int,
        previousRule: EbbFlowRule?,
        seed: UInt64,
        difficulty: Int
    ) -> EbbAndFlowTrial {
        generateTrial(at: index, previousRule: previousRule, seed: seed, difficulty: difficulty, attempt: 0)
    }

    private static func generateTrial(
        at index: Int,
        previousRule: EbbFlowRule?,
        seed: UInt64,
        difficulty: Int,
        avoiding previous: EbbAndFlowTrial
    ) -> EbbAndFlowTrial {
        for attempt in 0..<5 {
            let candidate = generateTrial(
                at: index,
                previousRule: previousRule,
                seed: seed,
                difficulty: difficulty,
                attempt: attempt
            )
            if candidate.rule != previous.rule
                || candidate.pointingDirection != previous.pointingDirection
                || candidate.movingDirection != previous.movingDirection {
                return candidate
            }
        }
        return generateTrial(at: index, previousRule: previousRule, seed: seed, difficulty: difficulty, attempt: 5)
    }

    private static func generateTrial(
        at index: Int,
        previousRule: EbbFlowRule?,
        seed: UInt64,
        difficulty: Int,
        attempt: Int
    ) -> EbbAndFlowTrial {
        let attemptSalt = UInt64(attempt) &* 0xBF58_476D_1CE4_E5B9
        let salt = UInt64(index &+ 1) &* 0xD6E8_FEB8_6659_FD93 ^ 0xEBBF_1000 ^ attemptSalt
        var rng = SplitMix64(seed: SplitMix64.deriveSeed(base: seed, salt: salt))

        let rule: EbbFlowRule
        if let prev = previousRule {
            let switchProb = difficulty >= 2 ? 0.58 : 0.42
            rule = rng.nextBool(probability: switchProb) ? (prev == .pointing ? .moving : .pointing) : prev
        } else {
            rule = .pointing
        }

        let dirs = CardinalDirection.allCases
        let pointing = dirs[rng.nextInt(in: 0...(dirs.count - 1))]
        let conflictProb = difficulty >= 2 ? 0.85 : 0.72
        let moving: CardinalDirection
        if rng.nextBool(probability: conflictProb) {
            let others = dirs.filter { $0 != pointing }
            moving = others[rng.nextInt(in: 0...(others.count - 1))]
        } else {
            moving = pointing
        }

        // 9 well-spaced pond leaves (3x3 jittered grid) for clear motion perception.
        var leaves: [LeafSeed] = []
        leaves.reserveCapacity(9)
        for row in 0..<3 {
            for col in 0..<3 {
                let bx = (Double(col) + 0.5) / 3.0 + rng.nextDouble(in: -0.09...0.09)
                let by = (Double(row) + 0.5) / 3.0 + rng.nextDouble(in: -0.09...0.09)
                leaves.append(
                    LeafSeed(
                        baseX: DeterministicMath.wrap(value: bx, minBound: 0.0, maxBound: 1.0),
                        baseY: DeterministicMath.wrap(value: by, minBound: 0.0, maxBound: 1.0),
                        scale: 1.0,
                        speedFactor: rng.nextDouble(in: 0.92...1.08)
                    )
                )
            }
        }

        return EbbAndFlowTrial(
            index: index,
            rule: rule,
            pointingDirection: pointing,
            movingDirection: moving,
            leaves: leaves
        )
    }
}
