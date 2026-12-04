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

// MARK: - Host-Authoritative Action Minigame Payloads (Snowball Summit, Booksquirm, Hot Rope Jump)

public struct SnowballInputPayload: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let seq: UInt32
    public let playerId: String
    public let dx: Double
    public let dy: Double
    public let throwSeq: Int

    public init(epoch: UInt64, seq: UInt32, playerId: String, dx: Double, dy: Double, throwSeq: Int) {
        self.epoch = epoch
        self.seq = seq
        self.playerId = playerId
        self.dx = dx
        self.dy = dy
        self.throwSeq = throwSeq
    }
}

public struct SnowballPlayerSnapshot: Codable, Hashable, Sendable {
    public let id: String
    public let x: Double
    public let y: Double
    public let vx: Double
    public let vy: Double
    public let facingAngle: Double
    public let snowballRadius: Double
    public let isAlive: Bool
    public let knockouts: Int
    public let survivedMs: Int
    public let stunRemaining: Double
    public let fallProgress: Double
    public let rollDistance: Double
    public let lastThrowAt: Double

    public init(
        id: String,
        x: Double,
        y: Double,
        vx: Double,
        vy: Double,
        facingAngle: Double,
        snowballRadius: Double,
        isAlive: Bool,
        knockouts: Int,
        survivedMs: Int,
        stunRemaining: Double,
        fallProgress: Double,
        rollDistance: Double,
        lastThrowAt: Double
    ) {
        self.id = id
        self.x = x
        self.y = y
        self.vx = vx
        self.vy = vy
        self.facingAngle = facingAngle
        self.snowballRadius = snowballRadius
        self.isAlive = isAlive
        self.knockouts = knockouts
        self.survivedMs = survivedMs
        self.stunRemaining = stunRemaining
        self.fallProgress = fallProgress
        self.rollDistance = rollDistance
        self.lastThrowAt = lastThrowAt
    }
}

public struct SnowballProjectileSnapshot: Codable, Hashable, Sendable {
    public let id: Int
    public let ownerId: String
    public let ownerCharacter: PlayableCharacter
    public let x: Double
    public let y: Double
    public let vx: Double
    public let vy: Double
    public let radius: Double
    public let rollDistance: Double
    public let age: Double

    public init(
        id: Int,
        ownerId: String,
        ownerCharacter: PlayableCharacter,
        x: Double,
        y: Double,
        vx: Double,
        vy: Double,
        radius: Double,
        rollDistance: Double,
        age: Double
    ) {
        self.id = id
        self.ownerId = ownerId
        self.ownerCharacter = ownerCharacter
        self.x = x
        self.y = y
        self.vx = vx
        self.vy = vy
        self.radius = radius
        self.rollDistance = rollDistance
        self.age = age
    }
}

public struct SnowballImpactEvent: Codable, Hashable, Sendable {
    public let x: Double
    public let y: Double
    public let radius: Double

    public init(x: Double, y: Double, radius: Double) {
        self.x = x
        self.y = y
        self.radius = radius
    }
}

public struct SnowballWorldSnapshot: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let seq: UInt32
    public let elapsedSeconds: Double
    public let players: [SnowballPlayerSnapshot]
    public let projectiles: [SnowballProjectileSnapshot]
    public let launchedOwners: [String]
    public let recentImpacts: [SnowballImpactEvent]
    public let newlyEliminatedIds: [String]

    public init(
        epoch: UInt64,
        seq: UInt32,
        elapsedSeconds: Double,
        players: [SnowballPlayerSnapshot],
        projectiles: [SnowballProjectileSnapshot],
        launchedOwners: [String] = [],
        recentImpacts: [SnowballImpactEvent] = [],
        newlyEliminatedIds: [String] = []
    ) {
        self.epoch = epoch
        self.seq = seq
        self.elapsedSeconds = elapsedSeconds
        self.players = players
        self.projectiles = projectiles
        self.launchedOwners = launchedOwners
        self.recentImpacts = recentImpacts
        self.newlyEliminatedIds = newlyEliminatedIds
    }
}

public struct BooksquirmInputPayload: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let seq: UInt32
    public let playerId: String
    public let dx: Double
    public let dy: Double

    public init(epoch: UInt64, seq: UInt32, playerId: String, dx: Double, dy: Double) {
        self.epoch = epoch
        self.seq = seq
        self.playerId = playerId
        self.dx = dx
        self.dy = dy
    }
}

public struct BooksquirmPlayerSnapshot: Codable, Hashable, Sendable {
    public let id: String
    public let x: Double
    public let y: Double
    public let vx: Double
    public let vy: Double
    public let facingRight: Bool
    public let isAlive: Bool
    public let isSquished: Bool
    public let pagesSurvived: Int
    public let survivedMs: Int

    public init(
        id: String,
        x: Double,
        y: Double,
        vx: Double,
        vy: Double,
        facingRight: Bool,
        isAlive: Bool,
        isSquished: Bool,
        pagesSurvived: Int,
        survivedMs: Int
    ) {
        self.id = id
        self.x = x
        self.y = y
        self.vx = vx
        self.vy = vy
        self.facingRight = facingRight
        self.isAlive = isAlive
        self.isSquished = isSquished
        self.pagesSurvived = pagesSurvived
        self.survivedMs = survivedMs
    }
}

public struct BooksquirmWorldSnapshot: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let seq: UInt32
    public let elapsedSeconds: Double
    public let pageNumber: Int
    public let isSlammed: Bool
    public let flipProgress: Double
    public let slamHoldRemaining: Double
    public let didSlamThisTick: Bool
    public let players: [BooksquirmPlayerSnapshot]
    public let newlyEliminatedIds: [String]
    public let newlySurvivedIds: [String]

    public init(
        epoch: UInt64,
        seq: UInt32,
        elapsedSeconds: Double,
        pageNumber: Int,
        isSlammed: Bool,
        flipProgress: Double,
        slamHoldRemaining: Double,
        didSlamThisTick: Bool,
        players: [BooksquirmPlayerSnapshot],
        newlyEliminatedIds: [String] = [],
        newlySurvivedIds: [String] = []
    ) {
        self.epoch = epoch
        self.seq = seq
        self.elapsedSeconds = elapsedSeconds
        self.pageNumber = pageNumber
        self.isSlammed = isSlammed
        self.flipProgress = flipProgress
        self.slamHoldRemaining = slamHoldRemaining
        self.didSlamThisTick = didSlamThisTick
        self.players = players
        self.newlyEliminatedIds = newlyEliminatedIds
        self.newlySurvivedIds = newlySurvivedIds
    }
}

public struct HotRopeJumpActionPayload: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let seq: UInt32
    public let playerId: String
    public let jumpSeq: Int
    public let elapsedSeconds: Double

    public init(epoch: UInt64, seq: UInt32, playerId: String, jumpSeq: Int, elapsedSeconds: Double) {
        self.epoch = epoch
        self.seq = seq
        self.playerId = playerId
        self.jumpSeq = jumpSeq
        self.elapsedSeconds = elapsedSeconds
    }
}

public struct HotRopeJumperSnapshot: Codable, Hashable, Sendable {
    public let id: String
    public let height: Double
    public let velocityY: Double
    public let isAlive: Bool
    public let jumpsCleared: Int
    public let survivedMs: Int
    public let singedAtSeconds: Double?
    public let lastJumpAtSeconds: Double
    public let lastLandAtSeconds: Double

    public init(
        id: String,
        height: Double,
        velocityY: Double,
        isAlive: Bool,
        jumpsCleared: Int,
        survivedMs: Int,
        singedAtSeconds: Double?,
        lastJumpAtSeconds: Double,
        lastLandAtSeconds: Double
    ) {
        self.id = id
        self.height = height
        self.velocityY = velocityY
        self.isAlive = isAlive
        self.jumpsCleared = jumpsCleared
        self.survivedMs = survivedMs
        self.singedAtSeconds = singedAtSeconds
        self.lastJumpAtSeconds = lastJumpAtSeconds
        self.lastLandAtSeconds = lastLandAtSeconds
    }
}

public struct HotRopeWorldSnapshot: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let seq: UInt32
    public let elapsedSeconds: Double
    public let jumpers: [HotRopeJumperSnapshot]

    public init(epoch: UInt64, seq: UInt32, elapsedSeconds: Double, jumpers: [HotRopeJumperSnapshot]) {
        self.epoch = epoch
        self.seq = seq
        self.elapsedSeconds = elapsedSeconds
        self.jumpers = jumpers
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

public enum WireMessage: Codable, Sendable {
    case hello(profile: PlayerProfile)
    case lobbySnapshot(
        roomCode: String,
        selectedGame: MinigameID,
        config: WantedMatchConfig,
        timberConfig: TimberMatchConfig,
        mathleticsConfig: MathleticsConfig,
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
    case partyMatchStarted(payload: PartyMatchStartPayload)
    case partyTelemetry(telemetry: PartyPlayerTelemetry)
    case snowballInput(payload: SnowballInputPayload)
    case snowballWorldSnapshot(snapshot: SnowballWorldSnapshot)
    case booksquirmInput(payload: BooksquirmInputPayload)
    case booksquirmWorldSnapshot(snapshot: BooksquirmWorldSnapshot)
    case hotRopeJumpAction(payload: HotRopeJumpActionPayload)
    case hotRopeWorldSnapshot(snapshot: HotRopeWorldSnapshot)
    case partyPlayerEliminated(epoch: UInt64, playerId: String, survivedMs: Int, score: Int)
    case partyStandingsSync(epoch: UInt64, standings: [PartyPlayerStanding])
    case partyMatchFinished(epoch: UInt64, finalStandings: [PartyPlayerStanding])
    case returnToLobby(epoch: UInt64)
}
