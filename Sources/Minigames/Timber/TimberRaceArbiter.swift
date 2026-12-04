import Foundation

/// Strictly serialized Swift `actor` coordinating multiplayer TIMBER! races.
/// Prevents out-of-order progress regression, duplicate race completions, and concurrency races.
public actor TimberRaceArbiter {
    private var epoch: UInt64 = 0
    private var targetChops: Int = 60
    private var isFinished: Bool = false
    private var progressById: [String: TimberPlayerProgress] = [:]
    private var timeoutTask: Task<Void, Never>?
    private var onMatchFinished: (@Sendable (UInt64, [TimberPlayerProgress]) async -> Void)?

    public init() {}

    public func setFinishedHandler(_ handler: @escaping @Sendable (UInt64, [TimberPlayerProgress]) async -> Void) {
        self.onMatchFinished = handler
    }

    public func startRace(
        epoch: UInt64,
        config: TimberMatchConfig,
        hostStartUptimeMs: Int64,
        players: [PlayerProfile],
        enableAutoTimeout: Bool = true
    ) -> [TimberPlayerProgress] {
        timeoutTask?.cancel()
        timeoutTask = nil
        self.epoch = epoch
        self.targetChops = config.targetChops
        self.isFinished = false
        self.progressById = Dictionary(uniqueKeysWithValues: players.map { player in
            (
                player.id,
                TimberPlayerProgress(
                    playerId: player.id,
                    displayName: player.displayName,
                    badgeEmoji: player.badgeEmoji
                )
            )
        })

        if enableAutoTimeout {
            let startDelayMs = max(0, hostStartUptimeMs - MonotonicClock.nowMs())
            let totalWaitMs = UInt64(startDelayMs) + UInt64((config.durationSeconds * 1000.0).rounded()) + 200
            let raceEpoch = epoch
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: totalWaitMs * 1_000_000)
                guard !Task.isCancelled else { return }
                await self?.finishRaceIfActive(epoch: raceEpoch)
            }
        }

        return sortedStandings()
    }

    public func removePlayer(playerId: String) {
        progressById.removeValue(forKey: playerId)
    }

    /// Atomically merges a peer's progress update, ignoring stale epochs or regressed chop counts.
    /// Returns updated standings and whether this update triggered official race completion.
    public func submitProgress(
        _ update: TimberProgressPayload
    ) async -> (standings: [TimberPlayerProgress], didTriggerFinish: Bool) {
        guard update.epoch == epoch, !isFinished else {
            return (sortedStandings(), false)
        }
        guard var existing = progressById[update.playerId] else {
            return (sortedStandings(), false)
        }

        // Monotonic guard: ignore out-of-order older packets
        if update.chops < existing.chops {
            return (sortedStandings(), false)
        }

        existing.chops = update.chops
        existing.score = max(existing.score, update.score)
        existing.currentStreak = update.currentStreak
        existing.bestStreak = max(existing.bestStreak, update.bestStreak)
        existing.penalties = max(existing.penalties, update.penalties)
        if existing.finishedElapsedMs == nil,
           update.chops >= targetChops,
           let elapsed = update.finishedElapsedMs {
            existing.finishedElapsedMs = max(0, elapsed)
        }
        progressById[update.playerId] = existing

        let standings = sortedStandings()
        if existing.finishedElapsedMs != nil {
            await finishRaceIfActive(epoch: epoch)
            return (standings, true)
        }
        return (standings, false)
    }

    public func finishRaceIfActive(epoch targetEpoch: UInt64) async {
        guard targetEpoch == epoch, !isFinished else { return }
        isFinished = true
        timeoutTask?.cancel()
        timeoutTask = nil
        let finalStandings = sortedStandings()
        if let handler = onMatchFinished {
            await handler(epoch, finalStandings)
        }
    }

    public func currentStandings() -> [TimberPlayerProgress] {
        sortedStandings()
    }

    public func stop() {
        timeoutTask?.cancel()
        timeoutTask = nil
        isFinished = true
    }

    private func sortedStandings() -> [TimberPlayerProgress] {
        progressById.values.sorted { lhs, rhs in
            switch (lhs.finishedElapsedMs, rhs.finishedElapsedMs) {
            case let (l?, r?):
                if l != r { return l < r }
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                break
            }
            if lhs.chops != rhs.chops { return lhs.chops > rhs.chops }
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.penalties != rhs.penalties { return lhs.penalties < rhs.penalties }
            return lhs.playerId < rhs.playerId
        }
    }
}
