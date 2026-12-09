import Foundation

/// Four-way direction shared by attention & task-switching engines (Lost in Migration, Ebb & Flow).
public enum CardinalDirection: Int, CaseIterable, Codable, Hashable, Sendable {
    case up = 0
    case right = 1
    case down = 2
    case left = 3

    public var label: String {
        switch self {
        case .up: return "UP"
        case .right: return "RIGHT"
        case .down: return "DOWN"
        case .left: return "LEFT"
        }
    }

    public var systemImage: String {
        switch self {
        case .up: return "arrow.up"
        case .right: return "arrow.right"
        case .down: return "arrow.down"
        case .left: return "arrow.left"
        }
    }

    /// Rotation angle in radians where `0` points to the right (`+x`).
    public var angleRadians: Double {
        switch self {
        case .right: return 0.0
        case .down: return .pi * 0.5
        case .left: return .pi
        case .up: return -.pi * 0.5
        }
    }

    public var unitVector: (dx: Double, dy: Double) {
        switch self {
        case .up: return (0.0, -1.0)
        case .right: return (1.0, 0.0)
        case .down: return (0.0, 1.0)
        case .left: return (-1.0, 0.0)
        }
    }

    public var opposite: CardinalDirection {
        switch self {
        case .up: return .down
        case .right: return .left
        case .down: return .up
        case .left: return .right
        }
    }
}

/// Computes a classic Nintendo DS Brain Age rating from `20` (peak sharpness) to `80`
/// based on normalized per-minute throughput and accuracy.
public enum BrainAgeCalculator {
    /// Target `correctCount` per 60 seconds corresponding to an ideal Brain Age of 20.
    public static func peakCorrectPerMinute(for gameId: MinigameID) -> Double {
        switch gameId {
        case .speedMatch: return 48.0
        case .memoryMatrix: return 36.0
        case .lostInMigration: return 45.0
        case .colorMatch: return 42.0
        case .chalkboardChallenge: return 28.0
        case .ebbAndFlow: return 36.0
        case .lowToHigh: return 32.0
        case .headCount: return 5.0
        case .triangleMath: return 18.0
        case .connectMaze: return 42.0
        case .numberCruncher: return 16.0
        case .timeLapse: return 14.0
        case .wanted, .timber, .mathletics: return 30.0
        }
    }

    /// Target total `correctCount` corresponding to an ideal Brain Age of 20 for untimed lives-based games.
    public static func peakCorrectForLivesGame(for gameId: MinigameID) -> Double {
        switch gameId {
        case .lowToHigh: return 42.0   // ~clearing boards 1–4 through 1–9+
        case .headCount: return 8.0    // ~8 escalating cottage rounds
        case .memoryMatrix: return 42.0
        default: return peakCorrectPerMinute(for: gameId)
        }
    }

    public static func computeAge(
        gameId: MinigameID,
        correctCount: Int,
        wrongCount: Int,
        durationSeconds: Double,
        difficulty: Int,
        usesLivesOverride: Bool? = nil
    ) -> Int {
        let difficultyBonus = difficulty >= 2 ? 1.18 : 1.0
        let progressRatio: Double
        if usesLivesOverride ?? gameId.usesLives {
            // Untimed memory/tracking games score purely on depth reached + accuracy, never penalizing thinking time.
            let target = peakCorrectForLivesGame(for: gameId)
            progressRatio = min(1.0, (Double(max(0, correctCount)) * difficultyBonus) / max(1.0, target))
        } else {
            let safeDuration = max(15.0, durationSeconds)
            let scaledCorrectPerMin = Double(max(0, correctCount)) * (60.0 / safeDuration)
            let target = peakCorrectPerMinute(for: gameId)
            progressRatio = min(1.0, (scaledCorrectPerMin * difficultyBonus) / max(1.0, target))
        }

        let totalAttempts = correctCount + wrongCount
        let accuracy: Double = totalAttempts > 0
            ? Double(correctCount) / Double(totalAttempts)
            : 0.0

        // Blend depth/speed (70%) and accuracy (30%), matching classic Brain Age balance
        let composite = totalAttempts == 0 ? 0.0 : (progressRatio * 0.70 + accuracy * 0.30)
        let rawAge = 80.0 - composite * 60.0
        return max(20, min(80, Int(rawAge.rounded())))
    }

    public static func comment(for age: Int) -> String {
        switch age {
        case ...22: return "Peak sharpness! Razor-fast recall!"
        case 23...29: return "Spry prefrontal cortex — awesome job!"
        case 30...39: return "Solid focus and steady accuracy."
        case 40...52: return "Good warm-up — push even further next round!"
        case 53...65: return "Room to sharpen — try another round!"
        default: return "Brain waking up — give it another go!"
        }
    }
}

/// Strictly serialized Swift `actor` that arbitrates live synchronized score races
/// for all 12 Lumosity-style and DS Brain Age minigames across joined players.
public actor BrainRaceArbiter {
    public typealias FinishHandler = @Sendable (UInt64, MinigameID, [BrainPlayerProgress]) async -> Void

    private var epoch: UInt64 = 0
    private var gameId: MinigameID = .speedMatch
    private var maxLives: Int = 0
    private var isFinished: Bool = false
    private var progressByPlayer: [String: BrainPlayerProgress] = [:]
    private var lastSeqByPlayer: [String: UInt32] = [:]
    private var laneOrder: [String] = []
    private var finishTask: Task<Void, Never>?
    private var onFinished: FinishHandler?

    public init() {}

    public func setFinishedHandler(_ handler: @escaping FinishHandler) {
        self.onFinished = handler
    }

    @discardableResult
    public func startRace(
        gameId: MinigameID,
        epoch: UInt64,
        config: BrainMatchConfig,
        hostStartUptimeMs: Int64,
        players: [PlayerProfile],
        enableAutoTimeout: Bool = true,
        maxLives overrideMaxLives: Int? = nil
    ) -> [BrainPlayerProgress] {
        finishTask?.cancel()
        finishTask = nil

        let resolvedMaxLives = max(0, overrideMaxLives ?? config.resolvedMaxLives(for: gameId))
        self.gameId = gameId
        self.epoch = epoch
        self.maxLives = resolvedMaxLives
        self.isFinished = false
        self.lastSeqByPlayer.removeAll()
        self.laneOrder = players.map(\.id)

        var map: [String: BrainPlayerProgress] = [:]
        for p in players {
            map[p.id] = BrainPlayerProgress(
                playerId: p.id,
                displayName: p.displayName,
                character: p.character
            )
        }
        self.progressByPlayer = map

        // Only timed games arm a countdown auto-finish task; lives games end once every joined player runs out of lives.
        if enableAutoTimeout && resolvedMaxLives == 0 {
            let finishAtMs = hostStartUptimeMs + Int64((config.durationSeconds * 1000.0).rounded())
            let waitMs = max(50, finishAtMs - MonotonicClock.nowMs())
            let targetEpoch = epoch
            finishTask = Task {
                try? await Task.sleep(nanoseconds: UInt64(waitMs) * 1_000_000)
                guard !Task.isCancelled else { return }
                await self.finishByTimeout(epoch: targetEpoch)
            }
        }

        return orderedStandings()
    }

    public func submitProgress(_ update: BrainProgressPayload) async -> [BrainPlayerProgress] {
        guard update.epoch == epoch, update.gameId == gameId, !isFinished else {
            return orderedStandings()
        }
        guard var entry = progressByPlayer[update.playerId] else {
            return orderedStandings()
        }
        if let prevSeq = lastSeqByPlayer[update.playerId], update.seq <= prevSeq {
            return orderedStandings()
        }
        lastSeqByPlayer[update.playerId] = update.seq

        entry.score = max(entry.score, update.score)
        entry.correctCount = max(entry.correctCount, update.correctCount)
        entry.wrongCount = max(entry.wrongCount, update.wrongCount)
        entry.currentStreak = max(0, update.currentStreak)
        entry.bestStreak = max(entry.bestStreak, update.bestStreak)
        entry.roundsCompleted = max(entry.roundsCompleted, update.roundsCompleted)
        progressByPlayer[update.playerId] = entry

        let snapshot = orderedStandings()
        if maxLives > 0 && allPlayersEliminated() {
            await finishLocked()
        }
        return snapshot
    }

    public func finishByTimeout(epoch targetEpoch: UInt64) async {
        guard targetEpoch == epoch, !isFinished else { return }
        await finishLocked()
    }

    public func removePlayer(playerId: String) async {
        progressByPlayer.removeValue(forKey: playerId)
        lastSeqByPlayer.removeValue(forKey: playerId)
        laneOrder.removeAll { $0 == playerId }

        // Prevent surviving/eliminated players from being stranded if the last active player leaves a lives match.
        if maxLives > 0, !isFinished, !progressByPlayer.isEmpty, allPlayersEliminated() {
            await finishLocked()
        }
    }

    private func allPlayersEliminated() -> Bool {
        guard maxLives > 0, !progressByPlayer.isEmpty else { return false }
        return progressByPlayer.values.allSatisfy { $0.wrongCount >= maxLives }
    }

    private func finishLocked() async {
        guard !isFinished else { return }
        isFinished = true
        finishTask?.cancel()
        finishTask = nil
        let finishedEpoch = epoch
        let finishedGame = gameId
        let final = rankedStandings()
        let handler = onFinished
        if let handler {
            await handler(finishedEpoch, finishedGame, final)
        }
    }

    public func stop() {
        finishTask?.cancel()
        finishTask = nil
        isFinished = true
    }

    private func orderedStandings() -> [BrainPlayerProgress] {
        laneOrder.compactMap { progressByPlayer[$0] }
    }

    /// Deterministic ranking: highest score -> most correct -> fewest wrong -> best streak -> player ID.
    public func rankedStandings() -> [BrainPlayerProgress] {
        progressByPlayer.values.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.correctCount != rhs.correctCount { return lhs.correctCount > rhs.correctCount }
            if lhs.wrongCount != rhs.wrongCount { return lhs.wrongCount < rhs.wrongCount }
            if lhs.bestStreak != rhs.bestStreak { return lhs.bestStreak > rhs.bestStreak }
            return lhs.playerId < rhs.playerId
        }
    }
}
