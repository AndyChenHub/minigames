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

public enum WireMessage: Codable, Sendable {
    case hello(profile: PlayerProfile)
    case lobbySnapshot(
        roomCode: String,
        config: WantedMatchConfig,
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
    case returnToLobby(epoch: UInt64)
}
