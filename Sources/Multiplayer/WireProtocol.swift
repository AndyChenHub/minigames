import Foundation

/// Monotonic device uptime clock (never jumps backwards on system clock adjustments).
public enum MonotonicClock {
    /// Current monotonic uptime in milliseconds.
    public static func nowMs() -> Int64 {
        Int64((ProcessInfo.processInfo.systemUptime * 1000.0).rounded())
    }

    /// Current monotonic uptime in high-precision seconds.
    public static func nowSeconds() -> Double {
        ProcessInfo.processInfo.systemUptime
    }
}

public struct RoundDescriptor: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let roundIndex: Int
    public let totalRounds: Int
    public let level: Int
    public let boardSeed: UInt64
    public let deckFaceIds: [String]
    public let targetFaceId: String
    /// Scheduled round start timestamp in the host's monotonic clock (milliseconds).
    /// Setting this slightly in the future (~650ms) ensures all devices start on the exact same millisecond.
    public let hostStartUptimeMs: Int64
    public let leadInMs: Int
    public let timeLimitSeconds: Double

    public init(
        epoch: UInt64,
        roundIndex: Int,
        totalRounds: Int,
        level: Int,
        boardSeed: UInt64,
        deckFaceIds: [String],
        targetFaceId: String,
        hostStartUptimeMs: Int64,
        leadInMs: Int = 650,
        timeLimitSeconds: Double
    ) {
        self.epoch = epoch
        self.roundIndex = roundIndex
        self.totalRounds = totalRounds
        self.level = level
        self.boardSeed = boardSeed
        self.deckFaceIds = deckFaceIds
        self.targetFaceId = targetFaceId
        self.hostStartUptimeMs = hostStartUptimeMs
        self.leadInMs = leadInMs
        self.timeLimitSeconds = timeLimitSeconds
    }
}

public struct TapClaimPayload: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let roundIndex: Int
    public let playerId: String
    public let normalizedX: Double
    public let normalizedY: Double
    public let syncedElapsedMs: Int

    public init(
        epoch: UInt64,
        roundIndex: Int,
        playerId: String,
        normalizedX: Double,
        normalizedY: Double,
        syncedElapsedMs: Int
    ) {
        self.epoch = epoch
        self.roundIndex = roundIndex
        self.playerId = playerId
        self.normalizedX = normalizedX
        self.normalizedY = normalizedY
        self.syncedElapsedMs = syncedElapsedMs
    }
}

public struct RoundResolutionPayload: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let roundIndex: Int
    public let winnerPlayerId: String?
    public let winnerDisplayName: String?
    public let winningReactionMs: Int?
    public let pointsAwarded: Int
    public let targetFaceId: String
    public let updatedStandings: [PlayerMatchStats]
    public let isFinalRound: Bool

    public init(
        epoch: UInt64,
        roundIndex: Int,
        winnerPlayerId: String?,
        winnerDisplayName: String?,
        winningReactionMs: Int?,
        pointsAwarded: Int,
        targetFaceId: String,
        updatedStandings: [PlayerMatchStats],
        isFinalRound: Bool
    ) {
        self.epoch = epoch
        self.roundIndex = roundIndex
        self.winnerPlayerId = winnerPlayerId
        self.winnerDisplayName = winnerDisplayName
        self.winningReactionMs = winningReactionMs
        self.pointsAwarded = pointsAwarded
        self.targetFaceId = targetFaceId
        self.updatedStandings = updatedStandings
        self.isFinalRound = isFinalRound
    }
}

public struct TimberMatchConfig: Codable, Hashable, Sendable {
    public var targetChops: Int
    public var durationSeconds: Double

    public static let standard = TimberMatchConfig(
        targetChops: 60,
        durationSeconds: 30.0
    )

    public init(targetChops: Int = 60, durationSeconds: Double = 30.0) {
        self.targetChops = max(20, min(200, targetChops))
        self.durationSeconds = max(15.0, min(90.0, durationSeconds))
    }
}

public struct TimberPlayerProgress: Codable, Hashable, Sendable, Identifiable {
    public var id: String { playerId }
    public let playerId: String
    public var displayName: String
    public var badgeEmoji: String
    public var chops: Int
    public var score: Int
    public var currentStreak: Int
    public var bestStreak: Int
    public var penalties: Int
    public var finishedElapsedMs: Int?

    public init(
        playerId: String,
        displayName: String,
        badgeEmoji: String = "🪓",
        chops: Int = 0,
        score: Int = 0,
        currentStreak: Int = 0,
        bestStreak: Int = 0,
        penalties: Int = 0,
        finishedElapsedMs: Int? = nil
    ) {
        self.playerId = playerId
        self.displayName = displayName
        self.badgeEmoji = badgeEmoji
        self.chops = chops
        self.score = score
        self.currentStreak = currentStreak
        self.bestStreak = bestStreak
        self.penalties = penalties
        self.finishedElapsedMs = finishedElapsedMs
    }
}

public struct TimberMatchStartPayload: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let config: TimberMatchConfig
    public let treeSeed: UInt64
    public let hostStartUptimeMs: Int64
    public let leadInMs: Int
    public let standings: [TimberPlayerProgress]

    public init(
        epoch: UInt64,
        config: TimberMatchConfig,
        treeSeed: UInt64,
        hostStartUptimeMs: Int64,
        leadInMs: Int = 800,
        standings: [TimberPlayerProgress]
    ) {
        self.epoch = epoch
        self.config = config
        self.treeSeed = treeSeed
        self.hostStartUptimeMs = hostStartUptimeMs
        self.leadInMs = leadInMs
        self.standings = standings
    }
}

public struct TimberProgressPayload: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let playerId: String
    public let chops: Int
    public let score: Int
    public let currentStreak: Int
    public let bestStreak: Int
    public let penalties: Int
    public let finishedElapsedMs: Int?

    public init(
        epoch: UInt64,
        playerId: String,
        chops: Int,
        score: Int,
        currentStreak: Int,
        bestStreak: Int,
        penalties: Int,
        finishedElapsedMs: Int?
    ) {
        self.epoch = epoch
        self.playerId = playerId
        self.chops = chops
        self.score = score
        self.currentStreak = currentStreak
        self.bestStreak = bestStreak
        self.penalties = penalties
        self.finishedElapsedMs = finishedElapsedMs
    }
}

// MARK: - Mathletics 60-Second Mental Math Race Payloads

public struct MathleticsConfig: Codable, Hashable, Sendable {
    /// 1 = Addition & Subtraction, 2 = Add / Sub / Multiply (Classic Live Mathletics), 3 = All 4 Operations (+, -, ×, ÷)
    public var level: Int
    public var durationSeconds: Double

    public static let standard = MathleticsConfig(level: 2, durationSeconds: 60.0)

    public init(level: Int = 2, durationSeconds: Double = 60.0) {
        self.level = max(1, min(3, level))
        self.durationSeconds = max(15.0, min(120.0, durationSeconds))
    }
}

public struct MathleticsPlayerProgress: Codable, Hashable, Sendable, Identifiable {
    public var id: String { playerId }
    public let playerId: String
    public var displayName: String
    public var character: PlayableCharacter
    public var score: Int
    public var wrongCount: Int
    public var currentStreak: Int
    public var bestStreak: Int
    public var questionIndex: Int

    public var accuracyPercent: Int {
        let total = score + wrongCount
        guard total > 0 else { return 100 }
        return Int((Double(score) / Double(total) * 100.0).rounded())
    }

    public init(
        playerId: String,
        displayName: String,
        character: PlayableCharacter = .mario,
        score: Int = 0,
        wrongCount: Int = 0,
        currentStreak: Int = 0,
        bestStreak: Int = 0,
        questionIndex: Int = 0
    ) {
        self.playerId = playerId
        self.displayName = displayName
        self.character = character
        self.score = score
        self.wrongCount = wrongCount
        self.currentStreak = currentStreak
        self.bestStreak = bestStreak
        self.questionIndex = questionIndex
    }
}

public struct MathleticsMatchStartPayload: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let config: MathleticsConfig
    public let seed: UInt64
    public let hostStartUptimeMs: Int64
    public let leadInMs: Int
    public let standings: [MathleticsPlayerProgress]

    public init(
        epoch: UInt64,
        config: MathleticsConfig,
        seed: UInt64,
        hostStartUptimeMs: Int64,
        leadInMs: Int = 800,
        standings: [MathleticsPlayerProgress]
    ) {
        self.epoch = epoch
        self.config = config
        self.seed = seed
        self.hostStartUptimeMs = hostStartUptimeMs
        self.leadInMs = leadInMs
        self.standings = standings
    }
}

public struct MathleticsProgressPayload: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let seq: UInt32
    public let playerId: String
    public let score: Int
    public let wrongCount: Int
    public let currentStreak: Int
    public let bestStreak: Int
    public let questionIndex: Int

    public init(
        epoch: UInt64,
        seq: UInt32,
        playerId: String,
        score: Int,
        wrongCount: Int,
        currentStreak: Int,
        bestStreak: Int,
        questionIndex: Int
    ) {
        self.epoch = epoch
        self.seq = seq
        self.playerId = playerId
        self.score = score
        self.wrongCount = wrongCount
        self.currentStreak = currentStreak
        self.bestStreak = bestStreak
        self.questionIndex = questionIndex
    }
}

// MARK: - Shared Brain Training P2P Score-Race Payloads (Lumosity & DS Brain Age)

public struct BrainMatchConfig: Codable, Hashable, Sendable {
    /// 1 = Normal, 2 = Hard
    public var difficulty: Int
    public var durationSeconds: Double
    /// `nil` uses the game's default rule; `true` plays with 3 lives (no timer); `false` plays timed (`durationSeconds`).
    public var useLivesMode: Bool?

    public static let standard = BrainMatchConfig(difficulty: 1, durationSeconds: 60.0, useLivesMode: nil)

    public init(difficulty: Int = 1, durationSeconds: Double = 60.0, useLivesMode: Bool? = nil) {
        self.difficulty = max(1, min(2, difficulty))
        self.durationSeconds = max(30.0, min(120.0, durationSeconds))
        self.useLivesMode = useLivesMode
    }

    public func resolvedUsesLives(for gameId: MinigameID) -> Bool {
        useLivesMode ?? gameId.usesLives
    }

    public func resolvedMaxLives(for gameId: MinigameID) -> Int {
        resolvedUsesLives(for: gameId) ? 3 : 0
    }
}

public struct BrainPlayerProgress: Codable, Hashable, Sendable, Identifiable {
    public var id: String { playerId }
    public let playerId: String
    public var displayName: String
    public var character: PlayableCharacter
    public var score: Int
    public var correctCount: Int
    public var wrongCount: Int
    public var currentStreak: Int
    public var bestStreak: Int
    public var roundsCompleted: Int

    public var accuracyPercent: Int {
        let total = correctCount + wrongCount
        guard total > 0 else { return 100 }
        return Int((Double(correctCount) / Double(total) * 100.0).rounded())
    }

    public init(
        playerId: String,
        displayName: String,
        character: PlayableCharacter = .mario,
        score: Int = 0,
        correctCount: Int = 0,
        wrongCount: Int = 0,
        currentStreak: Int = 0,
        bestStreak: Int = 0,
        roundsCompleted: Int = 0
    ) {
        self.playerId = playerId
        self.displayName = displayName
        self.character = character
        self.score = score
        self.correctCount = correctCount
        self.wrongCount = wrongCount
        self.currentStreak = currentStreak
        self.bestStreak = bestStreak
        self.roundsCompleted = roundsCompleted
    }
}

public struct BrainMatchStartPayload: Codable, Hashable, Sendable {
    public let gameId: MinigameID
    public let epoch: UInt64
    public let config: BrainMatchConfig
    public let seed: UInt64
    public let hostStartUptimeMs: Int64
    public let leadInMs: Int
    public let standings: [BrainPlayerProgress]

    public init(
        gameId: MinigameID,
        epoch: UInt64,
        config: BrainMatchConfig,
        seed: UInt64,
        hostStartUptimeMs: Int64,
        leadInMs: Int = 800,
        standings: [BrainPlayerProgress]
    ) {
        self.gameId = gameId
        self.epoch = epoch
        self.config = config
        self.seed = seed
        self.hostStartUptimeMs = hostStartUptimeMs
        self.leadInMs = leadInMs
        self.standings = standings
    }
}

public struct BrainProgressPayload: Codable, Hashable, Sendable {
    public let gameId: MinigameID
    public let epoch: UInt64
    public let seq: UInt32
    public let playerId: String
    public let score: Int
    public let correctCount: Int
    public let wrongCount: Int
    public let currentStreak: Int
    public let bestStreak: Int
    public let roundsCompleted: Int

    public init(
        gameId: MinigameID,
        epoch: UInt64,
        seq: UInt32,
        playerId: String,
        score: Int,
        correctCount: Int,
        wrongCount: Int,
        currentStreak: Int,
        bestStreak: Int,
        roundsCompleted: Int
    ) {
        self.gameId = gameId
        self.epoch = epoch
        self.seq = seq
        self.playerId = playerId
        self.score = score
        self.correctCount = correctCount
        self.wrongCount = wrongCount
        self.currentStreak = currentStreak
        self.bestStreak = bestStreak
        self.roundsCompleted = roundsCompleted
    }
}

public enum WireMessage: Codable, Sendable {
    case hello(profile: PlayerProfile)
    case lobbySnapshot(
        roomCode: String,
        selectedGame: MinigameID,
        config: WantedMatchConfig,
        timberConfig: TimberMatchConfig,
        mathleticsConfig: MathleticsConfig,
        brainConfig: BrainMatchConfig,
        players: [PlayerProfile],
        deckManifest: [FaceAsset],
        syncedPlayerIds: [String]
    )
    case playerReady(playerId: String, isReady: Bool)
    case clockPing(seq: UInt32, clientSendMs: Int64)
    case clockPong(seq: UInt32, clientSendMs: Int64, hostRecvMs: Int64, hostSendMs: Int64)
    case requestMissingFaces(playerId: String, hashes: [String])
    case faceAssetChunk(payload: FaceTransferPayload)
    case faceSyncAck(playerId: String, deckSignature: String)
    case matchStarted(
        epoch: UInt64,
        config: WantedMatchConfig,
        deck: [FaceAsset],
        standings: [PlayerMatchStats]
    )
    case roundStarted(round: RoundDescriptor)
    case tapClaim(claim: TapClaimPayload)
    case wrongTapNotice(
        epoch: UInt64,
        roundIndex: Int,
        playerId: String,
        updatedStandings: [PlayerMatchStats]
    )
    case roundResolved(resolution: RoundResolutionPayload)
    case matchFinished(epoch: UInt64, finalStandings: [PlayerMatchStats])
    case timberMatchStarted(payload: TimberMatchStartPayload)
    case timberProgress(update: TimberProgressPayload)
    case timberStandingsSync(epoch: UInt64, standings: [TimberPlayerProgress])
    case timberMatchFinished(epoch: UInt64, finalStandings: [TimberPlayerProgress])
    case mathleticsMatchStarted(payload: MathleticsMatchStartPayload)
    case mathleticsProgress(update: MathleticsProgressPayload)
    case mathleticsStandingsSync(epoch: UInt64, standings: [MathleticsPlayerProgress])
    case mathleticsMatchFinished(epoch: UInt64, finalStandings: [MathleticsPlayerProgress])
    case brainMatchStarted(payload: BrainMatchStartPayload)
    case brainProgress(update: BrainProgressPayload)
    case brainStandingsSync(epoch: UInt64, gameId: MinigameID, standings: [BrainPlayerProgress])
    case brainMatchFinished(epoch: UInt64, gameId: MinigameID, finalStandings: [BrainPlayerProgress])
    case returnToLobby(epoch: UInt64)
}
