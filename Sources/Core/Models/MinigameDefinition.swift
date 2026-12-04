import Foundation

public enum MinigameID: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case wanted = "wanted"
    case timber = "timber"
    case hotRopeJump = "hotRopeJump"
    case snowballSummit = "snowballSummit"
    case booksquirm = "booksquirm"
    case mathletics = "mathletics"

    public var id: String { rawValue }
}

public struct MinigameDefinition: Identifiable, Hashable, Sendable {
    public let id: MinigameID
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

    public init(
        id: MinigameID,
        title: String,
        shortTitle: String,
        subtitle: String,
        summary: String,
        systemImage: String,
        minPlayers: Int,
        maxPlayers: Int,
        primaryHex: UInt32,
        secondaryHex: UInt32,
        supportsCustomFaces: Bool
    ) {
        self.id = id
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
    }
}

public enum MinigameCatalog {
    public static let wanted = MinigameDefinition(
        id: .wanted,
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

    public static let hotRopeJump = MinigameDefinition(
        id: .hotRopeJump,
        title: "HOT ROPE JUMP",
        shortTitle: "Hot Rope",
        subtitle: "Fiery Jump-Rope Survival",
        summary: "Leap over the blazing fireball jump rope as the rhythm speeds up and throws tricky fake-outs. Last jumper standing wins!",
        systemImage: "flame.fill",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0xFF6B2B,
        secondaryHex: 0xC91C1C,
        supportsCustomFaces: false
    )

    public static let snowballSummit = MinigameDefinition(
        id: .snowballSummit,
        title: "SNOWBALL BUMPERS",
        shortTitle: "Bumpers",
        subtitle: "Mountaintop Bumper Brawl",
        summary: "Ride giant snowy bumper balls across the shrinking icy peak and keep bumping rivals until they're knocked off the cliff!",
        systemImage: "snowflake",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0x4EC3FF,
        secondaryHex: 0x1E65C8,
        supportsCustomFaces: false
    )

    public static let booksquirm = MinigameDefinition(
        id: .booksquirm,
        title: "BOOKSQUIRM",
        shortTitle: "Booksquirm",
        subtitle: "Dodge the Flipping Pages",
        summary: "Sprint into the glowing cut-out holes before the giant picture-book page slams flat and squishes you!",
        systemImage: "book.pages.fill",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0xC678FF,
        secondaryHex: 0x6F33C9,
        supportsCustomFaces: false
    )

    public static let mathletics = MinigameDefinition(
        id: .mathletics,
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

    public static let all: [MinigameDefinition] = [
        wanted,
        timber,
        hotRopeJump,
        snowballSummit,
        booksquirm,
        mathletics
    ]

    public static func definition(for id: MinigameID) -> MinigameDefinition {
        switch id {
        case .wanted: return wanted
        case .timber: return timber
        case .hotRopeJump: return hotRopeJump
        case .snowballSummit: return snowballSummit
        case .booksquirm: return booksquirm
        case .mathletics: return mathletics
        }
    }
}
