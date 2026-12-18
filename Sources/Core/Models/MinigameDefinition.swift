import Foundation

public enum MinigameCategory: String, Codable, Hashable, CaseIterable, Sendable {
    case arcade = "arcade"
    case lumosity = "lumosity"
    case brainAge = "brainAge"

    public var displayTitle: String {
        switch self {
        case .arcade: return "Arcade Classics"
        case .lumosity: return "Lumosity Brain Gym"
        case .brainAge: return "DS Brain Age"
        }
    }
}

public enum BrainSessionRule: Equatable, Hashable, Sendable {
    /// Countdown speed sprint / attention / calculation drill.
    case timed
    /// Untimed memory or tracking challenge — no countdown clock, ends when all lives are lost.
    case lives(count: Int)
}

public enum MinigameID: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case wanted = "wanted"
    case timber = "timber"
    case colorDrop = "colorDrop"
    case mathletics = "mathletics"
    case overload = "overload"
    case starSnatch = "starSnatch"

    // Lumosity-inspired cognitive games
    case speedMatch = "speedMatch"
    case memoryMatrix = "memoryMatrix"
    case lostInMigration = "lostInMigration"
    case colorMatch = "colorMatch"
    case chalkboardChallenge = "chalkboardChallenge"
    case ebbAndFlow = "ebbAndFlow"
    case echoPulse = "echoPulse"

    // Nintendo DS Brain Age classics
    case lowToHigh = "lowToHigh"
    case headCount = "headCount"
    case triangleMath = "triangleMath"
    case connectMaze = "connectMaze"
    case numberCruncher = "numberCruncher"
    case timeLapse = "timeLapse"

    public var id: String { rawValue }

    public var isBrainTraining: Bool {
        switch self {
        case .wanted, .timber, .colorDrop, .mathletics, .overload, .starSnatch:
            return false
        case .speedMatch, .memoryMatrix, .lostInMigration, .colorMatch, .chalkboardChallenge, .ebbAndFlow, .echoPulse,
             .lowToHigh, .headCount, .triangleMath, .connectMaze, .numberCruncher, .timeLapse:
            return true
        }
    }

    /// Authentic session rule based on each game's genre and original release:
    /// untimed memory/tracking/sequence games (`memoryMatrix`, `lowToHigh`, `headCount`, `echoPulse`)
    /// use 3 lives with no timer; speed, reflex, attention, switching, and calculation games keep a countdown timer.
    public var brainSessionRule: BrainSessionRule {
        switch self {
        case .memoryMatrix, .lowToHigh, .headCount, .echoPulse:
            return .lives(count: 3)
        case .speedMatch, .lostInMigration, .colorMatch, .chalkboardChallenge, .ebbAndFlow,
             .triangleMath, .connectMaze, .numberCruncher, .timeLapse,
             .wanted, .timber, .colorDrop, .mathletics, .overload, .starSnatch:
            return .timed
        }
    }

    public var usesLives: Bool {
        if case .lives = brainSessionRule { return true }
        return false
    }

    public var defaultLivesCount: Int {
        if case .lives(let count) = brainSessionRule { return count }
        return 0
    }
}

public struct MinigameDefinition: Identifiable, Hashable, Sendable {
    public let id: MinigameID
    public let category: MinigameCategory
    public let skillTag: String
    public let title: String
    public let shortTitle: String
    public let subtitle: String
    public let summary: String
    public let systemImage: String
    public let minPlayers: Int
    public let maxPlayers: Int
    public let primaryHex: UInt32
    public let secondaryHex: UInt32
    public let supportsCustomFaces: Bool
    public let isCooperative: Bool

    public init(
        id: MinigameID,
        category: MinigameCategory = .arcade,
        skillTag: String = "Arcade",
        title: String,
        shortTitle: String,
        subtitle: String,
        summary: String,
        systemImage: String,
        minPlayers: Int,
        maxPlayers: Int,
        primaryHex: UInt32,
        secondaryHex: UInt32,
        supportsCustomFaces: Bool,
        isCooperative: Bool = false
    ) {
        self.id = id
        self.category = category
        self.skillTag = skillTag
        self.title = title
        self.shortTitle = shortTitle
        self.subtitle = subtitle
        self.summary = summary
        self.systemImage = systemImage
        self.minPlayers = minPlayers
        self.maxPlayers = maxPlayers
        self.primaryHex = primaryHex
        self.secondaryHex = secondaryHex
        self.supportsCustomFaces = supportsCustomFaces
        self.isCooperative = isCooperative
    }
}

public enum MinigameCatalog {
    // MARK: - Arcade Classics

    public static let wanted = MinigameDefinition(
        id: .wanted,
        category: .arcade,
        skillTag: "Observation",
        title: "WANTED!",
        shortTitle: "Wanted!",
        subtitle: "Find the Target Face",
        summary: "Spot the wanted face hidden in cluttered and moving crowds. Add photos of your friends and race to tap first!",
        systemImage: "face.smiling.inverse",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0xFFC138,
        secondaryHex: 0xFF5A36,
        supportsCustomFaces: true
    )

    public static let timber = MinigameDefinition(
        id: .timber,
        category: .arcade,
        skillTag: "Reflex",
        title: "TIMBER!",
        shortTitle: "Timber!",
        subtitle: "Endless Tree Chop",
        summary: "Chop an endless tree with a branch at every chop! Tap the safe side opposite each branch or take a 0.5s bonk penalty.",
        systemImage: "tree.fill",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0x38E08F,
        secondaryHex: 0x1E8C5A,
        supportsCustomFaces: false
    )

    public static let colorDrop = MinigameDefinition(
        id: .colorDrop,
        category: .arcade,
        skillTag: "Color Reflex",
        title: "COLOR DROP!",
        shortTitle: "Color Drop",
        subtitle: "Clear the Falling Chain",
        summary: "A chain of colored balls drops faster and faster. Tap the bottom ball's color to pop it—wrong taps push the chain closer to the laser threshold. Outlast rivals to be the sole winner!",
        systemImage: "circle.hexagongrid.fill",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0xFF5E7E,
        secondaryHex: 0x06B6D4,
        supportsCustomFaces: false
    )

    public static let mathletics = MinigameDefinition(
        id: .mathletics,
        category: .arcade,
        skillTag: "Math Speed",
        title: "MATHLETICS",
        shortTitle: "Mathletics",
        subtitle: "60s Live Mental Math Race",
        summary: "Solve rapid-fire arithmetic like 2+23 and 4×10 on the number pad in 60 seconds and race joined friends across the live track!",
        systemImage: "number.square.fill",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0x38B6FF,
        secondaryHex: 0x0B74DE,
        supportsCustomFaces: false
    )

    public static let overload = MinigameDefinition(
        id: .overload,
        category: .arcade,
        skillTag: "Co-op",
        title: "OVERLOAD!",
        shortTitle: "Overload!",
        subtitle: "Shout Fast, Save the Core",
        summary: "Every phone controls a unique slice of the plasma reactor. Call out directives to teammates before fuses expire — 3 shared shields!",
        systemImage: "bolt.shield.fill",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0xF43F5E,
        secondaryHex: 0x881337,
        supportsCustomFaces: false,
        isCooperative: true
    )

    public static let starSnatch = MinigameDefinition(
        id: .starSnatch,
        category: .arcade,
        skillTag: "Reflex",
        title: "STAR SNATCH!",
        shortTitle: "Star Snatch",
        subtitle: "Wait for the Gold Bell",
        summary: "Hold steady past fake-out decoys and snatch the Golden Crown Bell the instant the cloche shatters. Flinch early and you foul!",
        systemImage: "star.circle.fill",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0xA78BFA,
        secondaryHex: 0x4C1D95,
        supportsCustomFaces: false
    )

    // MARK: - Lumosity-Inspired Brain Gym

    public static let speedMatch = MinigameDefinition(
        id: .speedMatch,
        category: .lumosity,
        skillTag: "SPEED",
        title: "SPEED MATCH",
        shortTitle: "Speed Match",
        subtitle: "Ascending N-Back Card Sprint",
        summary: "Cards flash one by one. Compare the current symbol to the target card N steps back, climbing from 1-Back upward every 10 matches!",
        systemImage: "rectangle.on.rectangle.angled",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0xFF8C42,
        secondaryHex: 0xD6451B,
        supportsCustomFaces: false
    )

    public static let memoryMatrix = MinigameDefinition(
        id: .memoryMatrix,
        category: .lumosity,
        skillTag: "MEMORY",
        title: "MEMORY MATRIX",
        shortTitle: "Matrix",
        subtitle: "Spatial Tile Pattern Recall",
        summary: "A pattern of glowing tiles flashes briefly on a grid. Take your time recalling every tile — no timer, 3 lives as the matrix expands!",
        systemImage: "square.grid.3x3.fill",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0x2DD4BF,
        secondaryHex: 0x0F766E,
        supportsCustomFaces: false
    )

    public static let lostInMigration = MinigameDefinition(
        id: .lostInMigration,
        category: .lumosity,
        skillTag: "ATTENTION",
        title: "LOST IN MIGRATION",
        shortTitle: "Migration",
        subtitle: "Flanker Bird Flock Focus",
        summary: "Ignore the surrounding flock and swipe the direction the CENTER bird is facing!",
        systemImage: "bird.fill",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0xFB7185,
        secondaryHex: 0xBE123C,
        supportsCustomFaces: false
    )

    public static let colorMatch = MinigameDefinition(
        id: .colorMatch,
        category: .lumosity,
        skillTag: "FLEXIBILITY",
        title: "COLOR MATCH",
        shortTitle: "Color Match",
        subtitle: "Two-Card Stroop Challenge",
        summary: "Does the MEANING of the top word match the INK COLOR of the bottom word? Override your reading reflex!",
        systemImage: "paintpalette.fill",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0xA855F7,
        secondaryHex: 0x6B21A8,
        supportsCustomFaces: false
    )

    public static let chalkboardChallenge = MinigameDefinition(
        id: .chalkboardChallenge,
        category: .lumosity,
        skillTag: "LOGIC",
        title: "CHALKBOARD",
        shortTitle: "Chalkboard",
        subtitle: "Compare Two Expressions",
        summary: "Rapidly evaluate two chalk equations and tap the greater value — or hit EQUAL if both sides match!",
        systemImage: "equal.square.fill",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0x4ADE80,
        secondaryHex: 0x166534,
        supportsCustomFaces: false
    )

    public static let ebbAndFlow = MinigameDefinition(
        id: .ebbAndFlow,
        category: .lumosity,
        skillTag: "SWITCHING",
        title: "EBB & FLOW",
        shortTitle: "Ebb & Flow",
        subtitle: "Leaf Rule-Switching Focus",
        summary: "Green leaves: swipe which way they POINT. Orange leaves: swipe which way they MOVE across the pond!",
        systemImage: "leaf.fill",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0x34D399,
        secondaryHex: 0x0E7490,
        supportsCustomFaces: false
    )

    public static let echoPulse = MinigameDefinition(
        id: .echoPulse,
        category: .lumosity,
        skillTag: "SEQUENCE",
        title: "ECHO PULSE",
        shortTitle: "Echo Pulse",
        subtitle: "Watch the Melody, Echo It Back",
        summary: "Watch and hear glowing resonator arcs pulse a rising melody chain, then echo every note back in exact order. No timer, 3 lives!",
        systemImage: "waveform.circle.fill",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0xFACC15,
        secondaryHex: 0x854D0E,
        supportsCustomFaces: false
    )

    // MARK: - Nintendo DS Brain Age Classics

    public static let lowToHigh = MinigameDefinition(
        id: .lowToHigh,
        category: .brainAge,
        skillTag: "MEMORY",
        title: "LOW TO HIGH",
        shortTitle: "Low to High",
        subtitle: "Ascending Number Recall",
        summary: "Sequential numbers starting from 1 stay visible until you tap 1, then flip hidden. No timer, 3 lives — tap every box in order!",
        systemImage: "arrow.up.right.square.fill",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0xF59E0B,
        secondaryHex: 0x92400E,
        supportsCustomFaces: false
    )

    public static let headCount = MinigameDefinition(
        id: .headCount,
        category: .brainAge,
        skillTag: "TRACKING",
        title: "HEAD COUNT",
        shortTitle: "Head Count",
        subtitle: "Cottage Crowd Tally",
        summary: "Watch people walk in and out of the cottage doors and chimney, then enter the exact count left inside. No timer, 3 lives!",
        systemImage: "house.fill",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0xEA580C,
        secondaryHex: 0x9A3412,
        supportsCustomFaces: false
    )

    public static let triangleMath = MinigameDefinition(
        id: .triangleMath,
        category: .brainAge,
        skillTag: "CALCULATION",
        title: "TRIANGLE MATH",
        shortTitle: "Triangle",
        subtitle: "Layered Number Pyramid",
        summary: "Add and subtract adjacent pairs down the inverted pyramid until you solve the final bottom tip!",
        systemImage: "triangle.fill",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0x3B82F6,
        secondaryHex: 0x1D4ED8,
        supportsCustomFaces: false
    )

    public static let connectMaze = MinigameDefinition(
        id: .connectMaze,
        category: .brainAge,
        skillTag: "AGILITY",
        title: "CONNECT MAZE",
        shortTitle: "Connect",
        subtitle: "A → 1 → B → 2 Trail Maze",
        summary: "Link scattered circles in strict alternating order (A-1-B-2-C-3...) by dragging or tapping as fast as possible!",
        systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0xEC4899,
        secondaryHex: 0x9D174D,
        supportsCustomFaces: false
    )

    public static let numberCruncher = MinigameDefinition(
        id: .numberCruncher,
        category: .brainAge,
        skillTag: "ATTENTION",
        title: "NUMBER CRUNCHER",
        shortTitle: "Cruncher",
        subtitle: "Count Animated Digits",
        summary: "Scan the jumbled animated digits and answer the prompt: count by color, value, motion, spin, pulse, or highest digit!",
        systemImage: "textformat.123",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0x06B6D4,
        secondaryHex: 0x155E75,
        supportsCustomFaces: false
    )

    public static let timeLapse = MinigameDefinition(
        id: .timeLapse,
        category: .brainAge,
        skillTag: "TIME LOGIC",
        title: "TIME LAPSE",
        shortTitle: "Time Lapse",
        subtitle: "Analog Clock Difference",
        summary: "Read two analog clocks and pick the exact elapsed hours and minutes between BEFORE and AFTER!",
        systemImage: "clock.fill",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0x6366F1,
        secondaryHex: 0x3730A3,
        supportsCustomFaces: false
    )

    public static let arcadeGames: [MinigameDefinition] = [
        wanted,
        timber,
        colorDrop,
        mathletics,
        overload,
        starSnatch
    ]

    public static let lumosityGames: [MinigameDefinition] = [
        speedMatch,
        memoryMatrix,
        lostInMigration,
        colorMatch,
        chalkboardChallenge,
        ebbAndFlow,
        echoPulse
    ]

    public static let brainAgeGames: [MinigameDefinition] = [
        lowToHigh,
        headCount,
        triangleMath,
        connectMaze,
        numberCruncher,
        timeLapse
    ]

    public static let all: [MinigameDefinition] = arcadeGames + lumosityGames + brainAgeGames

    public static func definition(for id: MinigameID) -> MinigameDefinition {
        switch id {
        case .wanted: return wanted
        case .timber: return timber
        case .colorDrop: return colorDrop
        case .mathletics: return mathletics
        case .overload: return overload
        case .starSnatch: return starSnatch
        case .speedMatch: return speedMatch
        case .memoryMatrix: return memoryMatrix
        case .lostInMigration: return lostInMigration
        case .colorMatch: return colorMatch
        case .chalkboardChallenge: return chalkboardChallenge
        case .ebbAndFlow: return ebbAndFlow
        case .echoPulse: return echoPulse
        case .lowToHigh: return lowToHigh
        case .headCount: return headCount
        case .triangleMath: return triangleMath
        case .connectMaze: return connectMaze
        case .numberCruncher: return numberCruncher
        case .timeLapse: return timeLapse
        }
    }
}
