import Foundation

public enum MinigameID: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case wanted = "wanted"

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
        summary: "Spot the wanted face hidden in an escalating crowd of moving faces. Add photos of your friends and race to tap first for speed bonuses!",
        systemImage: "face.smiling.inverse",
        minPlayers: 1,
        maxPlayers: 8,
        primaryHex: 0xFFC138,
        secondaryHex: 0xFF5A36,
        supportsCustomFaces: true
    )

    public static let all: [MinigameDefinition] = [
        wanted
    ]

    public static func definition(for id: MinigameID) -> MinigameDefinition {
        switch id {
        case .wanted:
            return wanted
        }
    }
}
