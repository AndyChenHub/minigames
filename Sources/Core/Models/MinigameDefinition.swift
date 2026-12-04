import Foundation

public enum MinigameID: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case wanted = "wanted"
    case timber = "timber"

    public var id: String { rawValue }
}

public struct MinigameDefinition: Identifiable, Hashable, Sendable {
    public let id: MinigameID
    public let title: String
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
        subtitle: "Find the Target Face",
        summary: "Spot the wanted face hidden in cluttered and moving crowds. Add photos of your friends and race to tap first for speed bonuses!",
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
        subtitle: "Endless Tree Chop",
        summary: "Chop down an endless tree by tapping the safe side opposite each branch. Watch the gaps — one wrong side triggers a 0.5s bonk penalty!",
        systemImage: "tree.fill",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0x38E08F,
        secondaryHex: 0x1E8C5A,
        supportsCustomFaces: false
    )

    public static let all: [MinigameDefinition] = [
        wanted,
        timber
    ]

    public static func definition(for id: MinigameID) -> MinigameDefinition {
        switch id {
        case .wanted:
            return wanted
        case .timber:
            return timber
        }
    }
}
