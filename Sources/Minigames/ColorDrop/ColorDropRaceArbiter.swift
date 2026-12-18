import Foundation

/// Strictly serialized Swift `actor` coordinating multiplayer COLOR DROP! survival & target races.
/// Guarantees a single decisive winner with out-of-order protection and epoch-fenced cancellation.
public actor ColorDropRaceArbiter {
    private let fairnessWindowMs: UInt64
    private var epoch: UInt64 = 0
    private var targetClears: Int = 0
    private var raceStartUptimeMs: Int64 = 0
    private var isFinished: Bool = false
    private var initialPlayerCount: Int = 0
    private var progressById: [String: ColorDropPlayerProgress] = [:]
    private var lastSeqById: [String: UInt32] = [:]
    private var fairnessTask: Task<Void, Never>?
    private var onMatchFinished: (@Sendable (UInt64, [ColorDropPlayerProgress]) async -> Void)?

    public init(fairnessWindowMs: UInt64 = 60) {
        self.fairnessWindowMs = fairnessWindowMs
    }

    public func setFinishedHandler(_ handler: @escaping @Sendable (UInt64, [ColorDropPlayerProgress]) async -> Void) {
        self.onMatchFinished = handler
    }

    public func startRace(
        epoch: UInt64,
        config: ColorDropMatchConfig,
        hostStartUptimeMs: Int64,
        players: [PlayerProfile]
    ) -> [ColorDropPlayerProgress] {
        cancelTimers()
        self.epoch = epoch
        self.targetClears = config.targetClears
        self.raceStartUptimeMs = hostStartUptimeMs
        self.isFinished = false
        self.lastSeqById.removeAll()

        var initialMap: [String: ColorDropPlayerProgress] = [:]
        initialMap.reserveCapacity(players.count)
        for player in players {
            initialMap[player.id] = ColorDropPlayerProgress(
                playerId: player.id,
                displayName: player.displayName,
                character: player.character,
                cleared: 0,
                score: 0,
                currentStreak: 0,
                bestStreak: 0,
                mistakes: 0,
                dangerPercent: Int((ColorDropEngine.initialHeadY * 100.0).rounded()),
                isEliminated: false
            )
        }
        self.progressById = initialMap
        self.initialPlayerCount = initialMap.count
        return sortedStandings()
    }

    @discardableResult
    public func removePlayerAndSnapshot(playerId: String) async -> (standings: [ColorDropPlayerProgress], didChange: Bool) {
        guard !isFinished, var existing = progressById[playerId] else {
            return (sortedStandings(), false)
        }
        lastSeqById.removeValue(forKey: playerId)

        if !existing.isEliminated && existing.finishedElapsedMs == nil {
            existing.isEliminated = true
            existing.dangerPercent = 100
            existing.eliminatedElapsedMs = max(0, Int(MonotonicClock.nowMs() - raceStartUptimeMs))
            progressById[playerId] = existing
        }

        if shouldFinishNow() {
            await finishRaceIfActive(epoch: epoch)
        }
        return (sortedStandings(), true)
    }

    /// Atomically merges a peer's progress update, preventing out-of-order regression or duplicate completions.
    public func submitProgressTracked(
        _ update: ColorDropProgressPayload,
        hostReceivedAtMs: Int64 = MonotonicClock.nowMs()
    ) async -> (standings: [ColorDropPlayerProgress], didTriggerFinish: Bool, didChange: Bool) {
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
            if update.cleared < existing.cleared {
                return (sortedStandings(), false, false)
            }
            lastSeqById[update.playerId] = seq
        } else if update.cleared < existing.cleared {
            return (sortedStandings(), false, false)
        }

        let previous = existing
        let hostElapsedMs = max(0, Int(hostReceivedAtMs - raceStartUptimeMs))

        existing.cleared = max(existing.cleared, update.cleared)
        existing.score = max(existing.score, update.score)
        if update.cleared > previous.cleared || update.mistakes > previous.mistakes || update.seq != nil {
            existing.currentStreak = max(0, update.currentStreak)
        }
        existing.bestStreak = max(existing.bestStreak, update.bestStreak)
        existing.mistakes = max(existing.mistakes, update.mistakes)

        if !existing.isEliminated {
            existing.dangerPercent = max(0, min(100, update.dangerPercent))
        }

        var triggerCandidate = false

        // 1. Check target-clear victory condition (when targetClears > 0)
        if targetClears > 0, existing.finishedElapsedMs == nil, !existing.isEliminated, existing.cleared >= targetClears {
            if let reported = update.finishedElapsedMs {
                let lower = max(0, hostElapsedMs - 600)
                let upper = hostElapsedMs + 150
                existing.finishedElapsedMs = max(lower, min(upper, max(0, reported)))
            } else {
                existing.finishedElapsedMs = hostElapsedMs
            }
            triggerCandidate = true
        }

        // 2. Check threshold breach elimination
        if update.isEliminated && !existing.isEliminated && existing.finishedElapsedMs == nil {
            existing.isEliminated = true
            existing.dangerPercent = 100
            if let reported = update.eliminatedElapsedMs {
                let lower = max(0, hostElapsedMs - 600)
                let upper = hostElapsedMs + 150
                existing.eliminatedElapsedMs = max(lower, min(upper, max(0, reported)))
            } else {
                existing.eliminatedElapsedMs = hostElapsedMs
            }
            triggerCandidate = true
        }

        let didChange = (existing != previous)
        if didChange {
            progressById[update.playerId] = existing
        }

        let standings = sortedStandings()
        if triggerCandidate && shouldFinishNow() {
            let aliveCount = progressById.values.filter { !$0.isEliminated }.count
            if fairnessWindowMs == 0 || initialPlayerCount <= 1 || aliveCount == 0 {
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

    public func stop(ifEpoch expectedEpoch: UInt64? = nil) {
        if let expectedEpoch, expectedEpoch != epoch {
            return
        }
        isFinished = true
        cancelTimers()
        progressById.removeAll()
        lastSeqById.removeAll()
    }

    public func currentStandings() -> [ColorDropPlayerProgress] {
        sortedStandings()
    }

    private func shouldFinishNow() -> Bool {
        guard !progressById.isEmpty else { return false }
        // Someone reached the target clear goal -> race won!
        if targetClears > 0 && progressById.values.contains(where: { $0.finishedElapsedMs != nil }) {
            return true
        }
        let aliveCount = progressById.values.filter { !$0.isEliminated }.count
        if initialPlayerCount <= 1 {
            return aliveCount == 0
        }
        // Multiplayer survival race: strictly 1 winner -> ends as soon as <= 1 survivor remains!
        return aliveCount <= 1
    }

    private func cancelTimers() {
        fairnessTask?.cancel()
        fairnessTask = nil
    }

    private func sortedStandings() -> [ColorDropPlayerProgress] {
        Self.rank(Array(progressById.values))
    }

    /// Strict total ordering ensuring a single deterministic winner:
    /// 1. Target finishers (fastest `finishedElapsedMs` first)
    /// 2. Surviving players (`!isEliminated`), ordered by `cleared` desc -> `score` desc -> `dangerPercent` asc
    /// 3. Eliminated players, ordered by survival time (`eliminatedElapsedMs` desc) -> `cleared` desc -> `score` desc -> `mistakes` asc -> `playerId` asc
    public static func rank(_ input: [ColorDropPlayerProgress]) -> [ColorDropPlayerProgress] {
        input.sorted { lhs, rhs in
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

            if lhs.isEliminated != rhs.isEliminated {
                return !lhs.isEliminated
            }

            if lhs.isEliminated {
                let lTime = lhs.eliminatedElapsedMs ?? 0
                let rTime = rhs.eliminatedElapsedMs ?? 0
                if lTime != rTime { return lTime > rTime }
            }

            if lhs.cleared != rhs.cleared { return lhs.cleared > rhs.cleared }
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if !lhs.isEliminated && lhs.dangerPercent != rhs.dangerPercent {
                return lhs.dangerPercent < rhs.dangerPercent
            }
            if lhs.mistakes != rhs.mistakes { return lhs.mistakes < rhs.mistakes }
            return lhs.playerId < rhs.playerId
        }
    }
}
