import Foundation

/// Host-authoritative state coordinator for local Wi-Fi co-op OVERLOAD! sessions.
/// Enforces epoch fencing, transport-authenticated sender ownership, strictly monotonic
/// per-player sequence deduplication, monotonic snapshot versions, and single-shot finishing.
public actor OverloadCoopArbiter {
    private var engine: OverloadEngine?
    private var activeEpoch: UInt64 = 0
    private var lastSeqByPlayer: [String: UInt32] = [:]
    private var didEmitFinish: Bool = false

    private var onStateSync: (@Sendable (OverloadStateSnapshot) async -> Void)?
    private var onMatchFinished: (@Sendable (UInt64, OverloadTeamSummary) async -> Void)?

    public init() {}

    public func setHandlers(
        onStateSync: (@Sendable (OverloadStateSnapshot) async -> Void)?,
        onMatchFinished: (@Sendable (UInt64, OverloadTeamSummary) async -> Void)?
    ) {
        self.onStateSync = onStateSync
        self.onMatchFinished = onMatchFinished
    }

    /// Initializes a new authoritative match for `epoch` and returns the start payload for broadcast.
    public func startMatch(
        epoch: UInt64,
        config: OverloadConfig,
        seed: UInt64,
        hostStartUptimeMs: Int64,
        leadInMs: Int = 3_000,
        players: [PlayerProfile]
    ) -> OverloadMatchStartPayload {
        let created = OverloadEngine(
            epoch: epoch,
            config: config,
            seed: seed,
            startHostMs: hostStartUptimeMs,
            players: players
        )
        self.engine = created
        self.activeEpoch = epoch
        self.lastSeqByPlayer = [:]
        self.didEmitFinish = false

        return OverloadMatchStartPayload(
            epoch: epoch,
            config: config,
            seed: seed,
            hostStartUptimeMs: hostStartUptimeMs,
            leadInMs: leadInMs,
            initialSnapshot: created.currentSnapshot()
        )
    }

    /// Validates and executes a control actuation using the transport-authenticated `senderId`.
    /// Stale epochs, forged player IDs, and duplicate or out-of-order sequence numbers are dropped.
    @discardableResult
    public func submitAction(
        _ action: OverloadActionPayload,
        senderId: String,
        nowHostMs: Int64 = MonotonicClock.nowMs()
    ) async -> OverloadTransition? {
        guard !didEmitFinish,
              action.epoch == activeEpoch,
              action.playerId == senderId,
              var current = engine else {
            return nil
        }

        if let lastSeq = lastSeqByPlayer[senderId], action.seq <= lastSeq {
            return nil
        }
        lastSeqByPlayer[senderId] = action.seq

        guard let transition = current.applyAction(
            senderPlayerId: senderId,
            controlId: action.controlId,
            newValue: action.newValue,
            nowHostMs: nowHostMs
        ) else {
            return nil
        }

        engine = current
        return await publishIfNeeded(transition, epoch: activeEpoch)
    }

    /// Sweeps expired directive fuses at `nowHostMs`.
    @discardableResult
    public func tickExpirations(
        epoch: UInt64,
        nowHostMs: Int64 = MonotonicClock.nowMs()
    ) async -> OverloadTransition? {
        guard !didEmitFinish,
              epoch == activeEpoch,
              var current = engine,
              let transition = current.processExpirations(nowHostMs: nowHostMs) else {
            return nil
        }

        engine = current
        return await publishIfNeeded(transition, epoch: activeEpoch)
    }

    /// Removes a disconnected player, rerouting any orphaned directives to surviving crew decks.
    @discardableResult
    public func removePlayer(
        playerId: String,
        nowHostMs: Int64 = MonotonicClock.nowMs()
    ) async -> OverloadTransition? {
        guard !didEmitFinish,
              var current = engine,
              let transition = current.removePlayer(playerId: playerId, nowHostMs: nowHostMs) else {
            return nil
        }

        lastSeqByPlayer.removeValue(forKey: playerId)
        engine = current
        return await publishIfNeeded(transition, epoch: activeEpoch)
    }

    /// Concludes a timed multiplayer shift when its clock expires.
    @discardableResult
    public func finishByTimeLimit(epoch: UInt64) async -> OverloadTransition? {
        guard !didEmitFinish,
              epoch == activeEpoch,
              var current = engine,
              let transition = current.finishByTimeLimit() else {
            return nil
        }

        engine = current
        return await publishIfNeeded(transition, epoch: activeEpoch)
    }

    /// Returns the most recent snapshot for the active match, if one is running.
    public func snapshot(for epoch: UInt64) -> OverloadStateSnapshot? {
        guard epoch == activeEpoch else { return nil }
        return engine?.currentSnapshot()
    }

    /// Clears active match state (fenced by optional `expectedEpoch` so a stale stop never cancels a newer match).
    public func stop(ifEpoch expectedEpoch: UInt64? = nil) {
        if let expectedEpoch, expectedEpoch != activeEpoch {
            return
        }
        activeEpoch &+= 1
        engine = nil
        lastSeqByPlayer = [:]
        didEmitFinish = true
    }

    private func publishIfNeeded(
        _ transition: OverloadTransition,
        epoch: UInt64
    ) async -> OverloadTransition {
        let stateHandler = onStateSync
        let finishHandler = onMatchFinished

        if let summary = transition.summary {
            guard !didEmitFinish, epoch == activeEpoch else {
                return OverloadTransition(snapshot: transition.snapshot, summary: nil)
            }
            didEmitFinish = true
            await stateHandler?(transition.snapshot)
            await finishHandler?(epoch, summary)
            return transition
        }

        await stateHandler?(transition.snapshot)
        return transition
    }
}
