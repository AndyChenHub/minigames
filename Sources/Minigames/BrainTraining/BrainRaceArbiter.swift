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
/// based on normalized per-minute throughput and accuracy (or depth reached for untimed lives modes).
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
        case .echoPulse: return 44.0
        case .lowToHigh: return 32.0
        case .headCount: return 4.0
        case .triangleMath: return 18.0
        case .connectMaze: return 42.0
        case .numberCruncher: return 16.0
        case .timeLapse: return 14.0
        case .wanted, .timber, .colorDrop, .mathletics, .overload, .starSnatch: return 30.0
        }
    }

    /// Target total `correctCount` corresponding to an ideal Brain Age of 20 for untimed lives-based games.
    public static func peakCorrectForLivesGame(for gameId: MinigameID) -> Double {
        switch gameId {
        case .lowToHigh: return 42.0   // ~clearing boards 1–4 through 1–9+
        case .headCount: return 8.0    // ~8 escalating cottage rounds
        case .memoryMatrix: return 42.0
        case .echoPulse: return 45.0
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
        let safeCorrect = max(0, correctCount)
        let safeWrong = max(0, wrongCount)
        let composite: Double

        if usesLivesOverride ?? gameId.usesLives {
            // Untimed 3-lives runs always end with 3 misses in solo play, so score directly off depth
            // reached without penalizing the 3 terminal elimination misses or thinking duration.
            if safeCorrect == 0 {
                composite = 0.0
            } else {
                let target = max(1.0, peakCorrectForLivesGame(for: gameId))
                let progressRatio = min(1.0, (Double(safeCorrect) * difficultyBonus) / target)
                let extraMissPenalty = min(0.25, Double(max(0, safeWrong - 3)) * 0.05)
                composite = max(0.0, min(1.0, pow(progressRatio, 0.85) - extraMissPenalty))
            }
        } else {
            let safeDuration = max(15.0, durationSeconds)
            let scaledCorrectPerMin = Double(safeCorrect) * (60.0 / safeDuration)
            let target = max(1.0, peakCorrectPerMinute(for: gameId))
            let progressRatio = min(1.0, (scaledCorrectPerMin * difficultyBonus) / target)
            let totalAttempts = safeCorrect + safeWrong
            let accuracy: Double = totalAttempts > 0
                ? Double(safeCorrect) / Double(totalAttempts)
                : 0.0
            // Blend speed (70%) and accuracy (30%), matching classic Brain Age balance.
            composite = totalAttempts == 0 ? 0.0 : (progressRatio * 0.70 + accuracy * 0.30)
        }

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
/// for all Brain Training minigames across joined players.
public actor BrainRaceArbiter {
    public typealias FinishHandler = @Sendable (UInt64, MinigameID, [BrainPlayerProgress]) async -> Void

    /// Grace tail after the nominal timed end so in-flight buzzer-beater packets are counted.
    private static let hostTimeoutGraceMs: Int64 = 150

    private var epoch: UInt64 = 0
    private var gameId: MinigameID = .speedMatch
    private var maxLives: Int = 0
    private var isFinished: Bool = false
    private var revision: UInt64 = 0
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
        self.revision = 0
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
            let finishAtMs = hostStartUptimeMs
                + Int64((config.durationSeconds * 1000.0).rounded())
                + Self.hostTimeoutGraceMs
            let waitMs = max(50, finishAtMs - MonotonicClock.nowMs())
            let targetEpoch = epoch
            finishTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(waitMs) * 1_000_000)
                guard !Task.isCancelled, let self else { return }
                await self.finishByTimeout(epoch: targetEpoch)
            }
        }

        return orderedStandings()
    }

    public func submitProgressTracked(
        _ update: BrainProgressPayload
    ) async -> (standings: [BrainPlayerProgress], didChange: Bool, revision: UInt64) {
        guard update.epoch == epoch, update.gameId == gameId, !isFinished else {
            return (orderedStandings(), false, revision)
        }
        guard var entry = progressByPlayer[update.playerId] else {
            return (orderedStandings(), false, revision)
        }
        if let prevSeq = lastSeqByPlayer[update.playerId], update.seq <= prevSeq {
            return (orderedStandings(), false, revision)
        }
        lastSeqByPlayer[update.playerId] = update.seq

        let nextScore = max(entry.score, update.score)
        let nextCorrect = max(entry.correctCount, update.correctCount)
        let nextWrong = max(entry.wrongCount, update.wrongCount)
        let nextStreak = max(0, update.currentStreak)
        let nextBestStreak = max(entry.bestStreak, update.bestStreak)
        let nextRounds = max(entry.roundsCompleted, update.roundsCompleted)

        let changed = nextScore != entry.score
            || nextCorrect != entry.correctCount
            || nextWrong != entry.wrongCount
            || nextStreak != entry.currentStreak
            || nextBestStreak != entry.bestStreak
            || nextRounds != entry.roundsCompleted

        entry.score = nextScore
        entry.correctCount = nextCorrect
        entry.wrongCount = nextWrong
        entry.currentStreak = nextStreak
        entry.bestStreak = nextBestStreak
        entry.roundsCompleted = nextRounds
        progressByPlayer[update.playerId] = entry

        if changed {
            revision &+= 1
        }
        let currentRevision = revision
        let snapshot = orderedStandings()
        if maxLives > 0 && allPlayersEliminated() {
            await finishLocked()
        }
        return (snapshot, changed, currentRevision)
    }

    public func submitProgress(_ update: BrainProgressPayload) async -> [BrainPlayerProgress] {
        await submitProgressTracked(update).standings
    }

    public func finishByTimeout(epoch targetEpoch: UInt64) async {
        guard targetEpoch == epoch, !isFinished else { return }
        await finishLocked()
    }

    public func removePlayerTracked(
        playerId: String
    ) async -> (standings: [BrainPlayerProgress], didChange: Bool, revision: UInt64) {
        let removed = progressByPlayer.removeValue(forKey: playerId) != nil
        lastSeqByPlayer.removeValue(forKey: playerId)
        laneOrder.removeAll { $0 == playerId }

        if removed {
            revision &+= 1
        }
        let currentRevision = revision
        let snapshot = orderedStandings()

        // Prevent surviving/eliminated players from being stranded if the last active player leaves a lives match.
        if maxLives > 0, !isFinished, !progressByPlayer.isEmpty, allPlayersEliminated() {
            await finishLocked()
        }
        return (snapshot, removed, currentRevision)
    }

    public func removePlayer(playerId: String) async {
        _ = await removePlayerTracked(playerId: playerId)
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

    public func stop(ifEpoch expectedEpoch: UInt64? = nil) {
        if let expectedEpoch, expectedEpoch != epoch {
            return
        }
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
