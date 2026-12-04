import Foundation

public struct PartyPlayerStanding: Codable, Hashable, Sendable, Identifiable {
    public var id: String { playerId }
    public let playerId: String
    public var displayName: String
    public var character: PlayableCharacter
    public var isBot: Bool
    public var isAlive: Bool
    public var score: Int
    public var survivedMs: Int
    public var eliminationOrder: Int? // 1 = first eliminated, higher = survived longer

    public init(
        playerId: String,
        displayName: String,
        character: PlayableCharacter,
        isBot: Bool = false,
        isAlive: Bool = true,
        score: Int = 0,
        survivedMs: Int = 0,
        eliminationOrder: Int? = nil
    ) {
        self.playerId = playerId
        self.displayName = displayName
        self.character = character
        self.isBot = isBot
        self.isAlive = isAlive
        self.score = score
        self.survivedMs = survivedMs
        self.eliminationOrder = eliminationOrder
    }
}

public struct PartyMatchStartPayload: Codable, Hashable, Sendable {
    public let gameId: MinigameID
    public let epoch: UInt64
    public let seed: UInt64
    public let hostStartUptimeMs: Int64
    public let leadInMs: Int
    public let roster: [PartyPlayerStanding]

    public init(
        gameId: MinigameID,
        epoch: UInt64,
        seed: UInt64,
        hostStartUptimeMs: Int64,
        leadInMs: Int = 800,
        roster: [PartyPlayerStanding]
    ) {
        self.gameId = gameId
        self.epoch = epoch
        self.seed = seed
        self.hostStartUptimeMs = hostStartUptimeMs
        self.leadInMs = leadInMs
        self.roster = roster
    }
}

/// Compact peer-to-peer live telemetry packet shared across Hot Rope Jump, Snowball Summit & Booksquirm.
public struct PartyPlayerTelemetry: Codable, Hashable, Sendable {
    public let epoch: UInt64
    public let playerId: String
    public let x: Double
    public let y: Double
    public let aux1: Double // e.g., jumpHeight or snowballRadius
    public let aux2: Double // e.g., facingAngle or isJumping
    public let score: Int
    public let isAlive: Bool
    public let triggerActionSeq: Int // increments when throwing snowball or jumping

    public init(
        epoch: UInt64,
        playerId: String,
        x: Double,
        y: Double,
        aux1: Double = 0,
        aux2: Double = 0,
        score: Int = 0,
        isAlive: Bool = true,
        triggerActionSeq: Int = 0
    ) {
        self.epoch = epoch
        self.playerId = playerId
        self.x = x
        self.y = y
        self.aux1 = aux1
        self.aux2 = aux2
        self.score = score
        self.isAlive = isAlive
        self.triggerActionSeq = triggerActionSeq
    }
}

/// Strictly serialized Swift `actor` providing race-free elimination & final podium arbitration
/// for survival Mario Party minigames (Hot Rope Jump, Snowball Summit, Booksquirm).
public actor PartySurvivalArbiter {
    private var epoch: UInt64 = 0
    private var isFinished: Bool = false
    private var nextElimOrder: Int = 1
    private var standingsById: [String: PartyPlayerStanding] = [:]
    private var onFinished: (@Sendable (UInt64, [PartyPlayerStanding]) async -> Void)?

    public init() {}

    public func setFinishedHandler(_ handler: @escaping @Sendable (UInt64, [PartyPlayerStanding]) async -> Void) {
        self.onFinished = handler
    }

    public func startMatch(epoch: UInt64, roster: [PartyPlayerStanding]) -> [PartyPlayerStanding] {
        self.epoch = epoch
        self.isFinished = false
        self.nextElimOrder = 1
        self.standingsById = Dictionary(uniqueKeysWithValues: roster.map { ($0.playerId, $0) })
        return sortedStandings()
    }

    public func updateScore(epoch targetEpoch: UInt64, playerId: String, score: Int, survivedMs: Int) -> [PartyPlayerStanding] {
        guard targetEpoch == epoch, !isFinished, var entry = standingsById[playerId] else {
            return sortedStandings()
        }
        entry.score = max(entry.score, score)
        if entry.isAlive {
            entry.survivedMs = max(entry.survivedMs, survivedMs)
        }
        standingsById[playerId] = entry
        return sortedStandings()
    }

    /// Atomically eliminates a player (idempotent) and finishes the match when <= 1 player remains alive
    /// (or 0 players remain in solo endless mode when `finishWhenOneLeft == false`).
    public func reportElimination(
        epoch targetEpoch: UInt64,
        playerId: String,
        survivedMs: Int,
        score: Int,
        finishWhenOneLeft: Bool = true
    ) async -> (standings: [PartyPlayerStanding], didFinish: Bool) {
        guard targetEpoch == epoch, !isFinished else {
            return (sortedStandings(), false)
        }
        guard var entry = standingsById[playerId], entry.isAlive else {
            return (sortedStandings(), false)
        }

        entry.isAlive = false
        entry.survivedMs = max(0, survivedMs)
        entry.score = max(entry.score, score)
        entry.eliminationOrder = nextElimOrder
        nextElimOrder += 1
        standingsById[playerId] = entry

        let aliveCount = standingsById.values.filter(\.isAlive).count
        let totalCount = standingsById.count
        let shouldFinish = (totalCount > 1 && finishWhenOneLeft && aliveCount <= 1) || aliveCount == 0

        if shouldFinish {
            // Give surviving winner the highest survival ms cleanly (avoid optional-chain read/write exclusivity conflict)
            let aliveKeys = standingsById.compactMap { $0.value.isAlive ? $0.key : nil }
            for key in aliveKeys {
                if var winner = standingsById[key] {
                    winner.survivedMs = max(winner.survivedMs, survivedMs + 1)
                    standingsById[key] = winner
                }
            }
            isFinished = true
            let finalStandings = sortedStandings()
            if let handler = onFinished {
                await handler(epoch, finalStandings)
            }
            return (finalStandings, true)
        }

        return (sortedStandings(), false)
    }

    public func finishByTimeout(epoch targetEpoch: UInt64) async -> [PartyPlayerStanding] {
        guard targetEpoch == epoch, !isFinished else { return sortedStandings() }
        isFinished = true
        let finalStandings = sortedStandings()
        if let handler = onFinished {
            await handler(epoch, finalStandings)
        }
        return finalStandings
    }

    public func currentStandings() -> [PartyPlayerStanding] {
        sortedStandings()
    }

    public func stop() {
        isFinished = true
    }

    private func sortedStandings() -> [PartyPlayerStanding] {
        standingsById.values.sorted { lhs, rhs in
            if lhs.isAlive != rhs.isAlive { return lhs.isAlive }
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.survivedMs != rhs.survivedMs { return lhs.survivedMs > rhs.survivedMs }
            let lOrder = lhs.eliminationOrder ?? Int.max
            let rOrder = rhs.eliminationOrder ?? Int.max
            if lOrder != rOrder { return lOrder > rOrder }
            return lhs.playerId < rhs.playerId
        }
    }
}
