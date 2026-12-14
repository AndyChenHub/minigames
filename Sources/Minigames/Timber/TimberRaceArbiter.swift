import Foundation

/// Strictly serialized Swift `actor` coordinating multiplayer TIMBER! races.
/// Prevents out-of-order progress regression, duplicate race completions, and concurrency races.
public actor TimberRaceArbiter {
    private let fairnessWindowMs: UInt64
    private var epoch: UInt64 = 0
    private var targetChops: Int = 60
    private var raceStartUptimeMs: Int64 = 0
    private var raceDurationMs: Int = 30_000
    private var isFinished: Bool = false
    private var progressById: [String: TimberPlayerProgress] = [:]
    private var lastSeqById: [String: UInt32] = [:]
    private var timeoutTask: Task<Void, Never>?
    private var fairnessTask: Task<Void, Never>?
    private var onMatchFinished: (@Sendable (UInt64, [TimberPlayerProgress]) async -> Void)?

    public init(fairnessWindowMs: UInt64 = 0) {
        self.fairnessWindowMs = fairnessWindowMs
    }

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
        cancelTimers()
        self.epoch = epoch
        self.targetChops = config.targetChops
        self.raceStartUptimeMs = hostStartUptimeMs
        self.raceDurationMs = Int((config.durationSeconds * 1000.0).rounded())
        self.isFinished = false
        self.lastSeqById.removeAll()

        var initialMap: [String: TimberPlayerProgress] = [:]
        initialMap.reserveCapacity(players.count)
        for player in players {
            initialMap[player.id] = TimberPlayerProgress(
                playerId: player.id,
                displayName: player.displayName,
                badgeEmoji: player.badgeEmoji
            )
        }
        self.progressById = initialMap

        if enableAutoTimeout {
            let startDelayMs = max(0, hostStartUptimeMs - MonotonicClock.nowMs())
            let totalWaitMs = UInt64(startDelayMs) + UInt64(self.raceDurationMs) + 200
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
        lastSeqById.removeValue(forKey: playerId)
    }

    @discardableResult
    public func removePlayerAndSnapshot(playerId: String) async -> (standings: [TimberPlayerProgress], didChange: Bool) {
        let removed = progressById.removeValue(forKey: playerId) != nil
        lastSeqById.removeValue(forKey: playerId)
        guard removed else {
            return (sortedStandings(), false)
        }
        if !isFinished,
           fairnessTask != nil,
           !progressById.isEmpty,
           progressById.values.allSatisfy({ $0.finishedElapsedMs != nil }) {
            await finishRaceIfActive(epoch: epoch)
        }
        return (sortedStandings(), true)
    }

    /// Atomically merges a peer's progress update, ignoring stale epochs, regressed `seq`, or regressed chop counts.
    /// Returns updated standings and whether this update triggered official race completion.
    public func submitProgress(
        _ update: TimberProgressPayload
    ) async -> (standings: [TimberPlayerProgress], didTriggerFinish: Bool) {
        let tracked = await submitProgressTracked(update)
        return (tracked.standings, tracked.didTriggerFinish)
    }

    /// Atomically merges a peer's progress update and reports whether any tracked field changed.
    public func submitProgressTracked(
        _ update: TimberProgressPayload,
        hostReceivedAtMs: Int64 = MonotonicClock.nowMs()
    ) async -> (standings: [TimberPlayerProgress], didTriggerFinish: Bool, didChange: Bool) {
        guard update.epoch == epoch, !isFinished else {
            return (sortedStandings(), false, false)
        }
        guard var existing = progressById[update.playerId] else {
            return (sortedStandings(), false, false)
        }

        if let seq = update.seq {
            if let prevSeq = lastSeqById[update.playerId], seq <= prevSeq {
                return (sortedStandings(), false, false)
            }
            if update.chops < existing.chops {
                return (sortedStandings(), false, false)
            }
            lastSeqById[update.playerId] = seq
        } else {
            if update.chops < existing.chops {
                return (sortedStandings(), false, false)
            }
            if update.chops == existing.chops && update.penalties < existing.penalties {
                return (sortedStandings(), false, false)
            }
        }

        let previous = existing
        existing.chops = max(existing.chops, update.chops)
        existing.score = max(existing.score, update.score)
        if update.chops > previous.chops || update.penalties > previous.penalties || update.seq != nil {
            existing.currentStreak = max(0, update.currentStreak)
        }
        existing.bestStreak = max(existing.bestStreak, update.bestStreak)
        existing.penalties = max(existing.penalties, update.penalties)

        var newlyFinished = false
        if existing.finishedElapsedMs == nil, existing.chops >= targetChops {
            let maxClockMs = raceDurationMs + 500
            let hostElapsedMs = max(0, Int(hostReceivedAtMs - raceStartUptimeMs))
            if let reported = update.finishedElapsedMs {
                let bounded = max(0, min(maxClockMs, reported))
                let lowerBound = max(0, hostElapsedMs - 600)
                let upperBound = min(maxClockMs, hostElapsedMs + 150)
                existing.finishedElapsedMs = max(lowerBound, min(upperBound, bounded))
            } else {
                existing.finishedElapsedMs = max(0, min(maxClockMs, hostElapsedMs))
            }
            newlyFinished = true
        }

        let didChange = (existing != previous)
        if didChange {
            progressById[update.playerId] = existing
        }

        let standings = sortedStandings()
        if newlyFinished {
            let allFinished = !progressById.isEmpty && progressById.values.allSatisfy { $0.finishedElapsedMs != nil }
            if fairnessWindowMs == 0 || progressById.count <= 1 || allFinished {
                await finishRaceIfActive(epoch: epoch)
                return (standings, true, didChange)
            }
            if fairnessTask == nil {
                let windowNs = fairnessWindowMs * 1_000_000
                let raceEpoch = epoch
                fairnessTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: windowNs)
                    guard !Task.isCancelled else { return }
                    await self?.finishRaceIfActive(epoch: raceEpoch)
                }
            }
        }
        return (standings, false, didChange)
    }

    public func finishRaceIfActive(epoch targetEpoch: UInt64) async {
        guard targetEpoch == epoch, !isFinished else { return }
        isFinished = true
        cancelTimers()
        let finalStandings = sortedStandings()
        if let handler = onMatchFinished {
            await handler(epoch, finalStandings)
        }
    }

    public func currentStandings() -> [TimberPlayerProgress] {
        sortedStandings()
    }

    public func stop(ifEpoch expectedEpoch: UInt64? = nil) {
        if let expectedEpoch, expectedEpoch != epoch {
            return
        }
        cancelTimers()
        isFinished = true
    }

    private func cancelTimers() {
        timeoutTask?.cancel()
        timeoutTask = nil
        fairnessTask?.cancel()
        fairnessTask = nil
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
