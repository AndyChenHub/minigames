import Foundation

/// Strictly serialized Swift `actor` that arbitrates live 60-second Mathletics races
/// across all joined players with zero data races and deterministic ranking.
public actor MathleticsRaceArbiter {
    public typealias FinishHandler = @Sendable (UInt64, [MathleticsPlayerProgress]) async -> Void

    private var epoch: UInt64 = 0
    private var config: MathleticsConfig = .standard
    private var isFinished: Bool = false
    private var progressByPlayer: [String: MathleticsPlayerProgress] = [:]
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
        epoch: UInt64,
        config: MathleticsConfig,
        hostStartUptimeMs: Int64,
        players: [PlayerProfile],
        enableAutoTimeout: Bool = true
    ) -> [MathleticsPlayerProgress] {
        finishTask?.cancel()
        finishTask = nil

        self.epoch = epoch
        self.config = config
        self.isFinished = false
        self.lastSeqByPlayer.removeAll()

        var map: [String: MathleticsPlayerProgress] = [:]
        map.reserveCapacity(players.count)
        var order: [String] = []
        order.reserveCapacity(players.count)
        for p in players {
            if map[p.id] == nil {
                order.append(p.id)
            }
            map[p.id] = MathleticsPlayerProgress(
                playerId: p.id,
                displayName: p.displayName,
                character: p.character
            )
        }
        self.laneOrder = order
        self.progressByPlayer = map

        if enableAutoTimeout {
            // +150ms grace tail so in-flight buzzer-beater answers arrive before finalizing.
            let finishAtMs = hostStartUptimeMs + Int64((config.durationSeconds * 1000.0).rounded()) + 150
            let waitMs = max(50, finishAtMs - MonotonicClock.nowMs())
            let targetEpoch = epoch
            finishTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(waitMs) * 1_000_000)
                guard !Task.isCancelled else { return }
                await self?.finishByTimeout(epoch: targetEpoch)
            }
        }

        return orderedStandings()
    }

    public func submitProgress(_ update: MathleticsProgressPayload) -> [MathleticsPlayerProgress] {
        submitProgressTracked(update).standings
    }

    public func submitProgressTracked(
        _ update: MathleticsProgressPayload
    ) -> (standings: [MathleticsPlayerProgress], didChange: Bool) {
        guard update.epoch == epoch, !isFinished else {
            return (orderedStandings(), false)
        }
        guard var entry = progressByPlayer[update.playerId] else {
            return (orderedStandings(), false)
        }
        if let prevSeq = lastSeqByPlayer[update.playerId], update.seq <= prevSeq {
            return (orderedStandings(), false)
        }
        lastSeqByPlayer[update.playerId] = update.seq

        let previous = entry
        entry.score = max(entry.score, update.score)
        entry.wrongCount = max(entry.wrongCount, update.wrongCount)
        entry.currentStreak = max(0, update.currentStreak)
        entry.bestStreak = max(entry.bestStreak, update.bestStreak)
        entry.questionIndex = max(entry.questionIndex, update.questionIndex)

        let didChange = (entry != previous)
        if didChange {
            progressByPlayer[update.playerId] = entry
        }
        return (orderedStandings(), didChange)
    }

    public func finishByTimeout(epoch targetEpoch: UInt64) async {
        guard targetEpoch == epoch, !isFinished else { return }
        isFinished = true
        finishTask?.cancel()
        finishTask = nil
        let final = rankedStandings()
        if let onFinished {
            await onFinished(epoch, final)
        }
    }

    public func removePlayer(playerId: String) {
        progressByPlayer.removeValue(forKey: playerId)
        lastSeqByPlayer.removeValue(forKey: playerId)
        laneOrder.removeAll { $0 == playerId }
    }

    @discardableResult
    public func removePlayerAndSnapshot(
        playerId: String
    ) -> (standings: [MathleticsPlayerProgress], didChange: Bool) {
        let removed = progressByPlayer.removeValue(forKey: playerId) != nil
        lastSeqByPlayer.removeValue(forKey: playerId)
        laneOrder.removeAll { $0 == playerId }
        return (orderedStandings(), removed)
    }

    public func stop(ifEpoch expectedEpoch: UInt64? = nil) {
        if let expectedEpoch, expectedEpoch != epoch {
            return
        }
        finishTask?.cancel()
        finishTask = nil
        isFinished = true
    }

    /// Preserves stable join-order lanes during live racing so player bars glide cleanly horizontally.
    private func orderedStandings() -> [MathleticsPlayerProgress] {
        laneOrder.compactMap { progressByPlayer[$0] }
    }

    /// Final podium ranking: highest score -> fewest wrong -> best streak -> stable player ID.
    public func rankedStandings() -> [MathleticsPlayerProgress] {
        progressByPlayer.values.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.wrongCount != rhs.wrongCount { return lhs.wrongCount < rhs.wrongCount }
            if lhs.bestStreak != rhs.bestStreak { return lhs.bestStreak > rhs.bestStreak }
            return lhs.playerId < rhs.playerId
        }
    }
}
