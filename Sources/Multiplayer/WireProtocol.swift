import Foundation

/// Wire compatibility identifier advertised via Bonjour TXT info and validated in invite context.
public enum WireProtocolVersion {
    public static let current = "2"
}

/// Monotonic device uptime clock (never jumps backwards on wall-clock adjustments).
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
    /// Setting this slightly in the future ensures synchronized peers enter play together.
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

// MARK: - Timber! Tree Chop Race Payloads

public struct TimberMatchConfig: Codable, Hashable, Sendable {
    public var targetChops: Int
    public var durationSeconds: Double
    /// 1 = Normal, 2 = Hard (more frequent branch switches & longer stun penalty)
    public var difficulty: Int
    /// Solo untimed survival mode: each branch bonk costs 1 life.
    public var useLivesMode: Bool
    public var livesCount: Int

    public static let standard = TimberMatchConfig(
        targetChops: 60,
        durationSeconds: 30.0,
        difficulty: 1,
        useLivesMode: false,
        livesCount: 3
    )

    private enum CodingKeys: String, CodingKey {
        case targetChops
        case durationSeconds
        case difficulty
        case useLivesMode
        case livesCount
    }

    public init(
        targetChops: Int = 60,
        durationSeconds: Double = 30.0,
        difficulty: Int = 1,
        useLivesMode: Bool = false,
        livesCount: Int = 3
    ) {
        self.targetChops = max(20, min(200, targetChops))
        self.durationSeconds = max(15.0, min(90.0, durationSeconds))
        self.difficulty = max(1, min(2, difficulty))
        self.useLivesMode = useLivesMode
        self.livesCount = max(1, min(5, livesCount))
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let chops = try container.decodeIfPresent(Int.self, forKey: .targetChops) ?? 60
        let duration = try container.decodeIfPresent(Double.self, forKey: .durationSeconds) ?? 30.0
        let diff = try container.decodeIfPresent(Int.self, forKey: .difficulty) ?? 1
        let livesMode = try container.decodeIfPresent(Bool.self, forKey: .useLivesMode) ?? false
        let lives = try container.decodeIfPresent(Int.self, forKey: .livesCount) ?? 3
        self.init(
            targetChops: chops,
            durationSeconds: duration,
            difficulty: diff,
            useLivesMode: livesMode,
            livesCount: lives
        )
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
    /// Optional monotonic per-player sequence number (backwards-compatible across wire revisions).
    public let seq: UInt32?

    public init(
        epoch: UInt64,
        playerId: String,
        chops: Int,
        score: Int,
        currentStreak: Int,
        bestStreak: Int,
        penalties: Int,
        finishedElapsedMs: Int?,
        seq: UInt32? = nil
    ) {
        self.epoch = epoch
        self.playerId = playerId
        self.chops = chops
        self.score = score
        self.currentStreak = currentStreak
        self.bestStreak = bestStreak
        self.penalties = penalties
        self.finishedElapsedMs = finishedElapsedMs
        self.seq = seq
    }
}

// MARK: - Mathletics 60-Second Mental Math Race Payloads

public struct MathleticsConfig: Codable, Hashable, Sendable {
    /// 1 = Addition & Subtraction, 2 = Add / Sub / Multiply (Classic Live Mathletics), 3 = All 4 Operations (+, -, ×, ÷)
    public var level: Int
    public var durationSeconds: Double
    /// Solo untimed mode: each wrong answer costs 1 life.
    public var useLivesMode: Bool
    public var livesCount: Int

    public static let standard = MathleticsConfig(level: 2, durationSeconds: 60.0, useLivesMode: false, livesCount: 3)

    private enum CodingKeys: String, CodingKey {
        case level
        case durationSeconds
        case useLivesMode
        case livesCount
    }

    public init(
        level: Int = 2,
        durationSeconds: Double = 60.0,
        useLivesMode: Bool = false,
        livesCount: Int = 3
    ) {
        self.level = max(1, min(3, level))
        self.durationSeconds = max(15.0, min(120.0, durationSeconds))
        self.useLivesMode = useLivesMode
        self.livesCount = max(1, min(5, livesCount))
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedLevel = try container.decodeIfPresent(Int.self, forKey: .level) ?? 2
        let duration = try container.decodeIfPresent(Double.self, forKey: .durationSeconds) ?? 60.0
        let livesMode = try container.decodeIfPresent(Bool.self, forKey: .useLivesMode) ?? false
        let lives = try container.decodeIfPresent(Int.self, forKey: .livesCount) ?? 3
        self.init(level: decodedLevel, durationSeconds: duration, useLivesMode: livesMode, livesCount: lives)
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
    /// `nil` uses the game's default rule; `true` plays with lives (no timer); `false` plays timed (`durationSeconds`).
    public var useLivesMode: Bool?
    /// Custom lives budget when playing in lives mode (`nil` defaults to 3).
    public var livesCount: Int?

    public static let standard = BrainMatchConfig(difficulty: 1, durationSeconds: 60.0, useLivesMode: nil, livesCount: nil)

    private enum CodingKeys: String, CodingKey {
        case difficulty
        case durationSeconds
        case useLivesMode
        case livesCount
    }

    public init(
        difficulty: Int = 1,
        durationSeconds: Double = 60.0,
        useLivesMode: Bool? = nil,
        livesCount: Int? = nil
    ) {
        self.difficulty = max(1, min(2, difficulty))
        self.durationSeconds = max(30.0, min(120.0, durationSeconds))
        self.useLivesMode = useLivesMode
        self.livesCount = livesCount.map { max(1, min(5, $0)) }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let diff = try container.decodeIfPresent(Int.self, forKey: .difficulty) ?? 1
        let duration = try container.decodeIfPresent(Double.self, forKey: .durationSeconds) ?? 60.0
        let livesMode = try container.decodeIfPresent(Bool.self, forKey: .useLivesMode)
        let lives = try container.decodeIfPresent(Int.self, forKey: .livesCount)
        self.init(difficulty: diff, durationSeconds: duration, useLivesMode: livesMode, livesCount: lives)
    }

    public func resolvedUsesLives(for gameId: MinigameID) -> Bool {
        useLivesMode ?? gameId.usesLives
    }

    public func resolvedMaxLives(for gameId: MinigameID) -> Int {
        resolvedUsesLives(for: gameId) ? (livesCount ?? 3) : 0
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

// MARK: - Overload! Real-Time Co-op Reactor Payloads

public struct OverloadConfig: Codable, Hashable, Sendable {
    /// 1 = Normal, 2 = Hard
    public var difficulty: Int
    /// `0` = Endless shift; positive (default `5`) = target sectors to stabilize the reactor.
    public var targetSectors: Int
    /// Starting hull shields / lives (`1...5`, default `3`).
    public var maxShields: Int
    /// Optional timed shift cap in seconds (`nil` = classic sector/shields mode).
    public var durationSeconds: Double?

    public static let standard = OverloadConfig()

    private enum CodingKeys: String, CodingKey {
        case difficulty
        case targetSectors
        case maxShields
        case durationSeconds
    }

    public init(
        difficulty: Int = 1,
        targetSectors: Int = 5,
        maxShields: Int = 3,
        durationSeconds: Double? = nil
    ) {
        self.difficulty = max(1, min(2, difficulty))
        self.targetSectors = targetSectors <= 0 ? 0 : max(1, min(20, targetSectors))
        self.maxShields = max(1, min(5, maxShields))
        self.durationSeconds = durationSeconds.map { max(30.0, min(180.0, $0)) }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let diff = try container.decodeIfPresent(Int.self, forKey: .difficulty) ?? 1
        let sectors = try container.decodeIfPresent(Int.self, forKey: .targetSectors) ?? 5
        let shields = try container.decodeIfPresent(Int.self, forKey: .maxShields) ?? 3
        let duration = try container.decodeIfPresent(Double.self, forKey: .durationSeconds)
        self.init(difficulty: diff, targetSectors: sectors, maxShields: shields, durationSeconds: duration)
    }
}

public struct OverloadPanelAssignment: Codable, Hashable, Sendable {
    public let playerId: String
    public let controlIds: [UInt8]

    public init(playerId: String, controlIds: [UInt8]) {
        self.playerId = playerId
        self.controlIds = controlIds
    }
}

public struct OverloadDirective: Codable, Hashable, Sendable, Identifiable {
    public let id: UInt64
    public let viewerPlayerId: String
    public let ownerPlayerId: String
    public let controlId: UInt8
    public let targetValue: UInt8
    public let issuedHostMs: Int64
    public let deadlineHostMs: Int64

    public init(
        id: UInt64,
        viewerPlayerId: String,
        ownerPlayerId: String,
        controlId: UInt8,
        targetValue: UInt8,
        issuedHostMs: Int64,
        deadlineHostMs: Int64
    ) {
        self.id = id
        self.viewerPlayerId = viewerPlayerId
        self.ownerPlayerId = ownerPlayerId
        self.controlId = controlId
        self.targetValue = targetValue
        self.issuedHostMs = issuedHostMs
        self.deadlineHostMs = deadlineHostMs
    }
}

public enum OverloadEventKind: String, Codable, Hashable, Sendable {
    case fixed
    case wrongTap
    case expired
    case sectorCleared
    case reassigned
}

public struct OverloadEvent: Codable, Hashable, Sendable {
    public let id: UInt64
    public let kind: OverloadEventKind
    public let actorPlayerId: String?
    public let controlId: UInt8?
    public let pointsDelta: Int
    public let message: String

    public init(
        id: UInt64,
        kind: OverloadEventKind,
        actorPlayerId: String? = nil,
        controlId: UInt8? = nil,
        pointsDelta: Int = 0,
        message: String
    ) {
        self.id = id
        self.kind = kind
        self.actorPlayerId = actorPlayerId
        self.controlId = controlId
        self.pointsDelta = pointsDelta
        self.message = message
    }
}

public struct OverloadStateSnapshot: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let version: UInt64
    public let sector: Int
    public let sectorProgress: Int
    public let sectorGoal: Int
    public let shields: Int
    public let maxShields: Int
    public let teamScore: Int
    public let teamCombo: Int
    public let bestCombo: Int
    public let totalFixes: Int
    public let heat: Double
    public let assignments: [OverloadPanelAssignment]
    public let controlValues: [UInt8: UInt8]
    public let directives: [OverloadDirective]
    public let lastEvent: OverloadEvent?

    public init(
        epoch: UInt64,
        version: UInt64,
        sector: Int,
        sectorProgress: Int,
        sectorGoal: Int,
        shields: Int,
        maxShields: Int,
        teamScore: Int,
        teamCombo: Int,
        bestCombo: Int,
        totalFixes: Int,
        heat: Double,
        assignments: [OverloadPanelAssignment],
        controlValues: [UInt8: UInt8],
        directives: [OverloadDirective],
        lastEvent: OverloadEvent? = nil
    ) {
        self.epoch = epoch
        self.version = version
        self.sector = sector
        self.sectorProgress = sectorProgress
        self.sectorGoal = sectorGoal
        self.shields = shields
        self.maxShields = maxShields
        self.teamScore = teamScore
        self.teamCombo = teamCombo
        self.bestCombo = bestCombo
        self.totalFixes = totalFixes
        self.heat = heat
        self.assignments = assignments
        self.controlValues = controlValues
        self.directives = directives
        self.lastEvent = lastEvent
    }
}

public struct OverloadMatchStartPayload: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let config: OverloadConfig
    public let seed: UInt64
    public let hostStartUptimeMs: Int64
    public let leadInMs: Int
    public let initialSnapshot: OverloadStateSnapshot

    public init(
        epoch: UInt64,
        config: OverloadConfig,
        seed: UInt64,
        hostStartUptimeMs: Int64,
        leadInMs: Int = 3_000,
        initialSnapshot: OverloadStateSnapshot
    ) {
        self.epoch = epoch
        self.config = config
        self.seed = seed
        self.hostStartUptimeMs = hostStartUptimeMs
        self.leadInMs = leadInMs
        self.initialSnapshot = initialSnapshot
    }
}

public struct OverloadActionPayload: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let seq: UInt32
    public let playerId: String
    public let controlId: UInt8
    public let newValue: UInt8
    public let clientActionHostMs: Int64

    public init(
        epoch: UInt64,
        seq: UInt32,
        playerId: String,
        controlId: UInt8,
        newValue: UInt8,
        clientActionHostMs: Int64
    ) {
        self.epoch = epoch
        self.seq = seq
        self.playerId = playerId
        self.controlId = controlId
        self.newValue = newValue
        self.clientActionHostMs = clientActionHostMs
    }
}

public struct OverloadPlayerStat: Codable, Hashable, Sendable, Identifiable {
    public var id: String { playerId }
    public let playerId: String
    public let displayName: String
    public let character: PlayableCharacter
    public let fixes: Int
    public let wrongTaps: Int
    public let tightestMarginMs: Int?

    public init(
        playerId: String,
        displayName: String,
        character: PlayableCharacter = .mario,
        fixes: Int = 0,
        wrongTaps: Int = 0,
        tightestMarginMs: Int? = nil
    ) {
        self.playerId = playerId
        self.displayName = displayName
        self.character = character
        self.fixes = fixes
        self.wrongTaps = wrongTaps
        self.tightestMarginMs = tightestMarginMs
    }
}

public struct OverloadTeamSummary: Codable, Hashable, Sendable {
    public let victory: Bool
    public let teamScore: Int
    public let sectorsCleared: Int
    public let reachedSector: Int
    public let totalFixes: Int
    public let bestCombo: Int
    public let shieldsRemaining: Int
    public let playerStats: [OverloadPlayerStat]

    public init(
        victory: Bool,
        teamScore: Int,
        sectorsCleared: Int,
        reachedSector: Int,
        totalFixes: Int,
        bestCombo: Int,
        shieldsRemaining: Int,
        playerStats: [OverloadPlayerStat]
    ) {
        self.victory = victory
        self.teamScore = teamScore
        self.sectorsCleared = sectorsCleared
        self.reachedSector = reachedSector
        self.totalFixes = totalFixes
        self.bestCombo = bestCombo
        self.shieldsRemaining = shieldsRemaining
        self.playerStats = playerStats
    }
}

// MARK: - Star Snatch! Reflex Duel Payloads

public struct StarSnatchConfig: Codable, Hashable, Sendable {
    /// 1 = Normal, 2 = Hard
    public var difficulty: Int
    public var totalRounds: Int
    /// Starting lives for solo survival (`1...5`, default `3`).
    public var soloLives: Int
    /// Optional timed solo rush duration in seconds (`nil` = classic lives survival).
    public var soloDurationSeconds: Double?

    public static let standard = StarSnatchConfig()

    private enum CodingKeys: String, CodingKey {
        case difficulty
        case totalRounds
        case soloLives
        case soloDurationSeconds
    }

    public init(
        difficulty: Int = 1,
        totalRounds: Int = 7,
        soloLives: Int = 3,
        soloDurationSeconds: Double? = nil
    ) {
        self.difficulty = max(1, min(2, difficulty))
        self.totalRounds = max(5, min(10, totalRounds))
        self.soloLives = max(1, min(5, soloLives))
        self.soloDurationSeconds = soloDurationSeconds.map { max(30.0, min(120.0, $0)) }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let diff = try container.decodeIfPresent(Int.self, forKey: .difficulty) ?? 1
        let rounds = try container.decodeIfPresent(Int.self, forKey: .totalRounds) ?? 7
        let lives = try container.decodeIfPresent(Int.self, forKey: .soloLives) ?? 3
        let duration = try container.decodeIfPresent(Double.self, forKey: .soloDurationSeconds)
        self.init(difficulty: diff, totalRounds: rounds, soloLives: lives, soloDurationSeconds: duration)
    }
}

public enum SnatchDecoyKind: String, CaseIterable, Codable, Hashable, Sendable {
    case cactus
    case boot
    case tinCan
}

public struct SnatchFeintSpec: Codable, Hashable, Sendable, Identifiable {
    public let id: Int
    public let offsetMs: Int
    public let durationMs: Int
    public let decoyKind: SnatchDecoyKind

    public init(
        id: Int,
        offsetMs: Int,
        durationMs: Int,
        decoyKind: SnatchDecoyKind
    ) {
        self.id = id
        self.offsetMs = offsetMs
        self.durationMs = durationMs
        self.decoyKind = decoyKind
    }
}

public struct SnatchRoundDescriptor: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let roundIndex: Int
    public let totalRounds: Int
    public let seed: UInt64
    public let hostStartUptimeMs: Int64
    public let cueDelayMs: Int
    public let feints: [SnatchFeintSpec]
    public let leadInMs: Int
    public let isFinalMultiplier: Bool

    public init(
        epoch: UInt64,
        roundIndex: Int,
        totalRounds: Int,
        seed: UInt64,
        hostStartUptimeMs: Int64,
        cueDelayMs: Int,
        feints: [SnatchFeintSpec],
        leadInMs: Int = 3_000,
        isFinalMultiplier: Bool
    ) {
        self.epoch = epoch
        self.roundIndex = roundIndex
        self.totalRounds = totalRounds
        self.seed = seed
        self.hostStartUptimeMs = hostStartUptimeMs
        self.cueDelayMs = cueDelayMs
        self.feints = feints
        self.leadInMs = leadInMs
        self.isFinalMultiplier = isFinalMultiplier
    }
}

public struct SnatchPlayerScore: Codable, Hashable, Sendable, Identifiable {
    public var id: String { playerId }
    public let playerId: String
    public let displayName: String
    public let character: PlayableCharacter
    public var score: Int
    public var wins: Int
    public var streak: Int
    public var bestReactionMs: Int?
    public var fouls: Int
    public var isConnected: Bool
    public var fouledCurrentRound: Bool

    public init(
        playerId: String,
        displayName: String,
        character: PlayableCharacter = .mario,
        score: Int = 0,
        wins: Int = 0,
        streak: Int = 0,
        bestReactionMs: Int? = nil,
        fouls: Int = 0,
        isConnected: Bool = true,
        fouledCurrentRound: Bool = false
    ) {
        self.playerId = playerId
        self.displayName = displayName
        self.character = character
        self.score = score
        self.wins = wins
        self.streak = streak
        self.bestReactionMs = bestReactionMs
        self.fouls = fouls
        self.isConnected = isConnected
        self.fouledCurrentRound = fouledCurrentRound
    }
}

public struct SnatchMatchStartPayload: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let config: StarSnatchConfig
    public let seed: UInt64
    public let standings: [SnatchPlayerScore]
    /// Optional Round-0 descriptor bundled atomically so clients begin their countdown
    /// immediately on match start without waiting for a separate second packet.
    public let initialRound: SnatchRoundDescriptor?

    public init(
        epoch: UInt64,
        config: StarSnatchConfig,
        seed: UInt64,
        standings: [SnatchPlayerScore],
        initialRound: SnatchRoundDescriptor? = nil
    ) {
        self.epoch = epoch
        self.config = config
        self.seed = seed
        self.standings = standings
        self.initialRound = initialRound
    }
}

public struct SnatchClaimPayload: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let roundIndex: Int
    public let playerId: String
    public let syncedReactionMs: Int

    public init(
        epoch: UInt64,
        roundIndex: Int,
        playerId: String,
        syncedReactionMs: Int
    ) {
        self.epoch = epoch
        self.roundIndex = roundIndex
        self.playerId = playerId
        self.syncedReactionMs = syncedReactionMs
    }
}

public struct SnatchFoulPayload: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let roundIndex: Int
    public let playerId: String

    public init(
        epoch: UInt64,
        roundIndex: Int,
        playerId: String
    ) {
        self.epoch = epoch
        self.roundIndex = roundIndex
        self.playerId = playerId
    }
}

public struct SnatchRoundOutcome: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let roundIndex: Int
    public let winnerPlayerId: String?
    public let winnerDisplayName: String?
    public let winnerReactionMs: Int?
    public let winnerPoints: Int
    public let runnerUpPlayerId: String?
    public let runnerUpDisplayName: String?
    public let runnerUpGapMs: Int?
    public let runnerUpPoints: Int
    public let allFouled: Bool
    public let standings: [SnatchPlayerScore]

    public init(
        epoch: UInt64,
        roundIndex: Int,
        winnerPlayerId: String? = nil,
        winnerDisplayName: String? = nil,
        winnerReactionMs: Int? = nil,
        winnerPoints: Int = 0,
        runnerUpPlayerId: String? = nil,
        runnerUpDisplayName: String? = nil,
        runnerUpGapMs: Int? = nil,
        runnerUpPoints: Int = 0,
        allFouled: Bool = false,
        standings: [SnatchPlayerScore]
    ) {
        self.epoch = epoch
        self.roundIndex = roundIndex
        self.winnerPlayerId = winnerPlayerId
        self.winnerDisplayName = winnerDisplayName
        self.winnerReactionMs = winnerReactionMs
        self.winnerPoints = winnerPoints
        self.runnerUpPlayerId = runnerUpPlayerId
        self.runnerUpDisplayName = runnerUpDisplayName
        self.runnerUpGapMs = runnerUpGapMs
        self.runnerUpPoints = runnerUpPoints
        self.allFouled = allFouled
        self.standings = standings
    }
}

// MARK: - Color Drop! Falling Color-Chain Race Payloads

public struct ColorDropMatchConfig: Codable, Hashable, Sendable {
    /// 1 = Normal, 2 = Hard (brisker start, faster acceleration, stronger wrong-tap push)
    public var difficulty: Int
    /// Multiplayer target clears (`0` = Last Standing survival race; `> 0` = first to clear N balls or sole survivor).
    public var targetClears: Int
    /// Threshold saves (`1` = classic one-strike threshold game over; `3` or `5` = extra threshold rebounds).
    public var livesCount: Int
    /// Optional solo countdown duration in seconds (`nil` = untimed survival until threshold breach).
    public var durationSeconds: Double?

    public static let standard = ColorDropMatchConfig(
        difficulty: 1,
        targetClears: 0,
        livesCount: 1,
        durationSeconds: nil
    )

    private enum CodingKeys: String, CodingKey {
        case difficulty
        case targetClears
        case livesCount
        case durationSeconds
    }

    public init(
        difficulty: Int = 1,
        targetClears: Int = 0,
        livesCount: Int = 1,
        durationSeconds: Double? = nil
    ) {
        self.difficulty = max(1, min(2, difficulty))
        self.targetClears = targetClears <= 0 ? 0 : max(15, min(200, targetClears))
        self.livesCount = max(1, min(5, livesCount))
        if let durationSeconds {
            self.durationSeconds = max(15.0, min(180.0, durationSeconds))
        } else {
            self.durationSeconds = nil
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let diff = try container.decodeIfPresent(Int.self, forKey: .difficulty) ?? 1
        let target = try container.decodeIfPresent(Int.self, forKey: .targetClears) ?? 0
        let lives = try container.decodeIfPresent(Int.self, forKey: .livesCount) ?? 1
        let duration = try container.decodeIfPresent(Double.self, forKey: .durationSeconds)
        self.init(
            difficulty: diff,
            targetClears: target,
            livesCount: lives,
            durationSeconds: duration
        )
    }
}

public struct ColorDropPlayerProgress: Codable, Hashable, Sendable, Identifiable {
    public var id: String { playerId }
    public let playerId: String
    public var displayName: String
    public var character: PlayableCharacter
    public var cleared: Int
    public var score: Int
    public var currentStreak: Int
    public var bestStreak: Int
    public var mistakes: Int
    /// Normalized proximity to the bottom laser threshold (`0...100`).
    public var dangerPercent: Int
    public var isEliminated: Bool
    public var eliminatedElapsedMs: Int?
    public var finishedElapsedMs: Int?

    public init(
        playerId: String,
        displayName: String,
        character: PlayableCharacter = .mario,
        cleared: Int = 0,
        score: Int = 0,
        currentStreak: Int = 0,
        bestStreak: Int = 0,
        mistakes: Int = 0,
        dangerPercent: Int = 34,
        isEliminated: Bool = false,
        eliminatedElapsedMs: Int? = nil,
        finishedElapsedMs: Int? = nil
    ) {
        self.playerId = playerId
        self.displayName = displayName
        self.character = character
        self.cleared = max(0, cleared)
        self.score = max(0, score)
        self.currentStreak = max(0, currentStreak)
        self.bestStreak = max(0, bestStreak)
        self.mistakes = max(0, mistakes)
        self.dangerPercent = max(0, min(100, dangerPercent))
        self.isEliminated = isEliminated
        self.eliminatedElapsedMs = eliminatedElapsedMs
        self.finishedElapsedMs = finishedElapsedMs
    }
}

public struct ColorDropMatchStartPayload: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let config: ColorDropMatchConfig
    public let seed: UInt64
    public let hostStartUptimeMs: Int64
    public let leadInMs: Int
    public let standings: [ColorDropPlayerProgress]

    public init(
        epoch: UInt64,
        config: ColorDropMatchConfig,
        seed: UInt64,
        hostStartUptimeMs: Int64,
        leadInMs: Int = 3_000,
        standings: [ColorDropPlayerProgress]
    ) {
        self.epoch = epoch
        self.config = config
        self.seed = seed
        self.hostStartUptimeMs = hostStartUptimeMs
        self.leadInMs = leadInMs
        self.standings = standings
    }
}

public struct ColorDropProgressPayload: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let playerId: String
    public let cleared: Int
    public let score: Int
    public let currentStreak: Int
    public let bestStreak: Int
    public let mistakes: Int
    public let dangerPercent: Int
    public let isEliminated: Bool
    public let eliminatedElapsedMs: Int?
    public let finishedElapsedMs: Int?
    public let seq: UInt32?

    public init(
        epoch: UInt64,
        playerId: String,
        cleared: Int,
        score: Int,
        currentStreak: Int,
        bestStreak: Int,
        mistakes: Int,
        dangerPercent: Int,
        isEliminated: Bool = false,
        eliminatedElapsedMs: Int? = nil,
        finishedElapsedMs: Int? = nil,
        seq: UInt32? = nil
    ) {
        self.epoch = epoch
        self.playerId = playerId
        self.cleared = cleared
        self.score = score
        self.currentStreak = currentStreak
        self.bestStreak = bestStreak
        self.mistakes = mistakes
        self.dangerPercent = max(0, min(100, dangerPercent))
        self.isEliminated = isEliminated
        self.eliminatedElapsedMs = eliminatedElapsedMs
        self.finishedElapsedMs = finishedElapsedMs
        self.seq = seq
    }
}

// MARK: - Top-Level Wire Envelope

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
        syncedPlayerIds: [String],
        overloadConfig: OverloadConfig? = nil,
        starSnatchConfig: StarSnatchConfig? = nil,
        colorDropConfig: ColorDropMatchConfig? = nil
    )
    case playerReady(playerId: String, isReady: Bool)
    case clockPing(seq: UInt32, clientSendMs: Int64, clientRttMs: Int? = nil)
    case clockPong(seq: UInt32, clientSendMs: Int64, hostRecvMs: Int64, hostSendMs: Int64)
    case requestMissingFaces(playerId: String, hashes: [String])
    case faceAssetChunk(payload: FaceTransferPayload)
    case faceSyncAck(playerId: String, deckSignature: String)
    case matchStarted(
        epoch: UInt64,
        config: WantedMatchConfig,
        deck: [FaceAsset],
        standings: [PlayerMatchStats],
        initialRound: RoundDescriptor? = nil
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
    case timberStandingsSync(epoch: UInt64, standings: [TimberPlayerProgress], snapshotSeq: UInt32? = nil)
    case timberMatchFinished(epoch: UInt64, finalStandings: [TimberPlayerProgress])
    case colorDropMatchStarted(payload: ColorDropMatchStartPayload)
    case colorDropProgress(update: ColorDropProgressPayload)
    case colorDropStandingsSync(epoch: UInt64, standings: [ColorDropPlayerProgress], snapshotSeq: UInt32? = nil)
    case colorDropMatchFinished(epoch: UInt64, finalStandings: [ColorDropPlayerProgress])
    case mathleticsMatchStarted(payload: MathleticsMatchStartPayload)
    case mathleticsProgress(update: MathleticsProgressPayload)
    case mathleticsStandingsSync(epoch: UInt64, standings: [MathleticsPlayerProgress], snapshotSeq: UInt32? = nil)
    case mathleticsMatchFinished(epoch: UInt64, finalStandings: [MathleticsPlayerProgress])
    case brainMatchStarted(payload: BrainMatchStartPayload)
    case brainProgress(update: BrainProgressPayload)
    case brainStandingsSync(epoch: UInt64, gameId: MinigameID, standings: [BrainPlayerProgress], snapshotSeq: UInt32? = nil)
    case brainMatchFinished(epoch: UInt64, gameId: MinigameID, finalStandings: [BrainPlayerProgress])
    case overloadMatchStarted(payload: OverloadMatchStartPayload)
    case overloadControlAction(payload: OverloadActionPayload)
    case overloadStateSync(payload: OverloadStateSnapshot)
    case overloadMatchFinished(epoch: UInt64, summary: OverloadTeamSummary)
    case starSnatchMatchStarted(payload: SnatchMatchStartPayload)
    case starSnatchRoundStarted(descriptor: SnatchRoundDescriptor)
    case starSnatchClaim(payload: SnatchClaimPayload)
    case starSnatchFoul(payload: SnatchFoulPayload)
    case starSnatchRoundResolved(outcome: SnatchRoundOutcome)
    case starSnatchMatchFinished(epoch: UInt64, standings: [SnatchPlayerScore])
    case returnToLobby(epoch: UInt64)
}
