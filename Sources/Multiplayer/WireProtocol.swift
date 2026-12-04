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
    /// Setting this slightly in the future (~180ms) ensures all devices start on the exact same millisecond.
    public let hostStartUptimeMs: Int64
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
    public let standings: [TimberPlayerProgress]

    public init(
        epoch: UInt64,
        config: TimberMatchConfig,
        treeSeed: UInt64,
        hostStartUptimeMs: Int64,
        standings: [TimberPlayerProgress]
    ) {
        self.epoch = epoch
        self.config = config
        self.treeSeed = treeSeed
        self.hostStartUptimeMs = hostStartUptimeMs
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

public enum WireMessage: Codable, Sendable {
    case hello(profile: PlayerProfile)
    case lobbySnapshot(
        roomCode: String,
        selectedGame: MinigameID,
        config: WantedMatchConfig,
        timberConfig: TimberMatchConfig,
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
    case partyMatchStarted(payload: PartyMatchStartPayload)
    case partyTelemetry(telemetry: PartyPlayerTelemetry)
    case partyPlayerEliminated(epoch: UInt64, playerId: String, survivedMs: Int, score: Int)
    case partyStandingsSync(epoch: UInt64, standings: [PartyPlayerStanding])
    case partyMatchFinished(epoch: UInt64, finalStandings: [PartyPlayerStanding])
    case returnToLobby(epoch: UInt64)
}
