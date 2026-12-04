import Foundation

public struct PlayerProfile: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public var displayName: String
    public var badgeEmoji: String
    public var character: PlayableCharacter
    public var isHost: Bool
    public var isReady: Bool
    public var pingMs: Int?

    public init(
        id: String,
        displayName: String,
        badgeEmoji: String = "⭐️",
        character: PlayableCharacter = .mario,
        isHost: Bool = false,
        isReady: Bool = true,
        pingMs: Int? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.badgeEmoji = badgeEmoji
        self.character = character
        self.isHost = isHost
        self.isReady = isReady
        self.pingMs = pingMs
    }
}

public struct PlayerMatchStats: Codable, Hashable, Sendable, Identifiable {
    public var id: String { playerId }
    public let playerId: String
    public var displayName: String
    public var badgeEmoji: String
    public var score: Int
    public var roundsWon: Int
    public var currentStreak: Int
    public var bestStreak: Int
    public var fastestFindMs: Int?
    public var totalFinds: Int
    public var totalReactionMs: Int
    public var wrongTaps: Int

    public var averageReactionMs: Int? {
        guard totalFinds > 0 else { return nil }
        return totalReactionMs / totalFinds
    }

    public init(
        playerId: String,
        displayName: String,
        badgeEmoji: String = "⭐️",
        score: Int = 0,
        roundsWon: Int = 0,
        currentStreak: Int = 0,
        bestStreak: Int = 0,
        fastestFindMs: Int? = nil,
        totalFinds: Int = 0,
        totalReactionMs: Int = 0,
        wrongTaps: Int = 0
    ) {
        self.playerId = playerId
        self.displayName = displayName
        self.badgeEmoji = badgeEmoji
        self.score = score
        self.roundsWon = roundsWon
        self.currentStreak = currentStreak
        self.bestStreak = bestStreak
        self.fastestFindMs = fastestFindMs
        self.totalFinds = totalFinds
        self.totalReactionMs = totalReactionMs
        self.wrongTaps = wrongTaps
    }
}

public struct WantedMatchConfig: Codable, Hashable, Sendable {
    public var totalRounds: Int
    public var startingLevel: Int
    public var roundTimeLimitSeconds: Double
    public var soloStartingClockSeconds: Double

    public static let standard = WantedMatchConfig(
        totalRounds: 10,
        startingLevel: 1,
        roundTimeLimitSeconds: 20.0,
        soloStartingClockSeconds: 30.0
    )

    public init(
        totalRounds: Int = 10,
        startingLevel: Int = 1,
        roundTimeLimitSeconds: Double = 20.0,
        soloStartingClockSeconds: Double = 30.0
    ) {
        self.totalRounds = max(1, min(30, totalRounds))
        self.startingLevel = max(1, min(20, startingLevel))
        self.roundTimeLimitSeconds = max(8.0, min(45.0, roundTimeLimitSeconds))
        self.soloStartingClockSeconds = max(15.0, min(60.0, soloStartingClockSeconds))
    }
}

public struct NearbyRoom: Identifiable, Hashable, Sendable {
    public let id: String
    public let roomCode: String
    public let hostName: String
    public let gameId: MinigameID
    public let playerCount: Int

    public init(
        id: String,
        roomCode: String,
        hostName: String,
        gameId: MinigameID,
        playerCount: Int
    ) {
        self.id = id
        self.roomCode = roomCode
        self.hostName = hostName
        self.gameId = gameId
        self.playerCount = playerCount
    }
}
