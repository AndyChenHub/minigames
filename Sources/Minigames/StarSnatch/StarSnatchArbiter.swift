import Foundation

public enum SnatchFoulResult: Sendable, Equatable {
    case ignored
    case recorded(standings: [SnatchPlayerScore], allFouled: Bool)
}

public enum SnatchClaimResult: Sendable, Equatable {
    case ignored
    case accepted
    case resolvedImmediately(SnatchRoundOutcome)
}

/// Host-authoritative referee for 2–8 player STAR SNATCH! duels.
/// Provides strict epoch and round fencing, a 160 ms photo-finish grace window so faster
/// higher-RTT peers beat slower arrivals fairly, clock-skew reaction clamping, live foul lockout,
/// mid-match disconnect unlocking, and single-shot round/match resolution.
public actor StarSnatchArbiter {
    public typealias RoundResolvedHandler = @Sendable (SnatchRoundOutcome) async -> Void
    public typealias MatchFinishedHandler = @Sendable (UInt64, [SnatchPlayerScore]) async -> Void

    private let graceWindowMs: UInt64
    private let roundTimeoutMs: UInt64

    private var epoch: UInt64 = 0
    private var config: StarSnatchConfig = .standard
    private var seed: UInt64 = 0
    private var scoresById: [String: SnatchPlayerScore] = [:]
    private var currentRound: SnatchRoundDescriptor?
    private var claimsByPlayerId: [String: Int] = [:]
    private var roundResolved: Bool = false
    private var matchFinished: Bool = true

    private var graceTask: Task<Void, Never>?
    private var timeoutTask: Task<Void, Never>?

    private var roundResolvedHandler: RoundResolvedHandler?
    private var matchFinishedHandler: MatchFinishedHandler?

    public init(
        graceWindowMs: UInt64 = StarSnatchEngine.multiplayerGraceWindowMs,
        roundTimeoutMs: UInt64 = StarSnatchEngine.multiplayerRoundTimeoutMs
    ) {
        self.graceWindowMs = graceWindowMs
        self.roundTimeoutMs = roundTimeoutMs
    }

    public func setRoundResolvedHandler(_ handler: RoundResolvedHandler?) {
        self.roundResolvedHandler = handler
    }

    public func setMatchFinishedHandler(_ handler: MatchFinishedHandler?) {
        self.matchFinishedHandler = handler
    }

    /// Initializes a fresh multiplayer match using safe loop insertion (tolerates duplicate player IDs).
    @discardableResult
    public func startMatch(
        epoch: UInt64,
        config: StarSnatchConfig,
        seed: UInt64,
        players: [PlayerProfile]
    ) -> SnatchMatchStartPayload {
        cancelRoundTimers()
        self.epoch = epoch
        self.config = config
        self.seed = seed
        self.currentRound = nil
        self.claimsByPlayerId.removeAll()
        self.roundResolved = false
        self.matchFinished = false

        var nextScores: [String: SnatchPlayerScore] = [:]
        nextScores.reserveCapacity(players.count)
        for player in players {
            guard nextScores[player.id] == nil else { continue }
            nextScores[player.id] = SnatchPlayerScore(
                playerId: player.id,
                displayName: player.displayName,
                character: player.character,
                score: 0,
                wins: 0,
                streak: 0,
                bestReactionMs: nil,
                fouls: 0,
                isConnected: true,
                fouledCurrentRound: false
            )
        }
        self.scoresById = nextScores

        return SnatchMatchStartPayload(
            epoch: epoch,
            config: config,
            seed: seed,
            standings: currentStandings()
        )
    }

    /// Generates and opens the specified duel round for claims and foul notices.
    @discardableResult
    public func beginRound(
        roundIndex: Int,
        hostStartUptimeMs: Int64,
        leadInMs: Int,
        enableAutoTimeout: Bool = true
    ) -> SnatchRoundDescriptor? {
        guard !matchFinished, roundIndex >= 0, roundIndex < config.totalRounds else {
            return nil
        }
        let descriptor = StarSnatchEngine.generateRound(
            epoch: epoch,
            roundIndex: roundIndex,
            totalRounds: config.totalRounds,
            seed: seed,
            difficulty: config.difficulty,
            hostStartUptimeMs: hostStartUptimeMs,
            leadInMs: leadInMs,
            isSolo: false
        )
        return openRound(descriptor, enableAutoTimeout: enableAutoTimeout)
    }

    /// Opens an explicit round descriptor (useful for deterministic timing tests).
    @discardableResult
    public func openRound(
        _ descriptor: SnatchRoundDescriptor,
        enableAutoTimeout: Bool = true
    ) -> SnatchRoundDescriptor? {
        guard !matchFinished,
              descriptor.epoch == epoch,
              descriptor.roundIndex >= 0,
              descriptor.roundIndex < config.totalRounds else {
            return nil
        }
        cancelRoundTimers()
        currentRound = descriptor
        claimsByPlayerId.removeAll()
        roundResolved = false

        for key in scoresById.keys {
            scoresById[key]?.fouledCurrentRound = false
        }

        if enableAutoTimeout {
            let capturedEpoch = epoch
            let capturedRound = descriptor.roundIndex
            let cueHostMs = descriptor.hostStartUptimeMs &+ Int64(descriptor.cueDelayMs)
            let deadlineHostMs = cueHostMs &+ Int64(roundTimeoutMs)
            timeoutTask = Task {
                let remainingMs = deadlineHostMs &- MonotonicClock.nowMs()
                if remainingMs > 0 {
                    let nanos = UInt64(remainingMs) &* 1_000_000
                    try? await Task.sleep(nanoseconds: nanos)
                }
                guard !Task.isCancelled else { return }
                await self.resolveByTimeout(epoch: capturedEpoch, roundIndex: capturedRound)
            }
        }

        return descriptor
    }

    /// Records a flinch foul (-50 pts floored at 0, streak reset, locked out for the current duel).
    /// Immediately finishes the duel if all connected players have fouled or if every remaining
    /// eligible player has already submitted a valid claim.
    public func recordFoul(
        epoch: UInt64,
        roundIndex: Int,
        playerId: String
    ) async -> SnatchFoulResult {
        guard !matchFinished,
              !roundResolved,
              epoch == self.epoch,
              let round = currentRound,
              round.roundIndex == roundIndex,
              var player = scoresById[playerId],
              player.isConnected,
              !player.fouledCurrentRound,
              claimsByPlayerId[playerId] == nil else {
            return .ignored
        }

        player.score = max(0, player.score - StarSnatchEngine.foulPenaltyPoints)
        player.streak = 0
        player.fouls += 1
        player.fouledCurrentRound = true
        scoresById[playerId] = player

        let eligible = eligibleConnectedPlayerIds()
        if eligible.isEmpty && claimsByPlayerId.isEmpty {
            let outcome = commitRoundResolution(allFouled: true)
            let standings = outcome.standings
            await emitRoundResolved(outcome)
            return .recorded(standings: standings, allFouled: true)
        }

        if !claimsByPlayerId.isEmpty && eligible.allSatisfy({ claimsByPlayerId[$0] != nil }) {
            let outcome = commitRoundResolution(allFouled: false)
            let standings = outcome.standings
            await emitRoundResolved(outcome)
            return .recorded(standings: standings, allFouled: false)
        }

        return .recorded(standings: currentStandings(), allFouled: false)
    }

    /// Evaluates a valid post-cue snatch claim authenticated by transport `senderPlayerId`.
    public func submitClaim(
        _ claim: SnatchClaimPayload,
        senderPlayerId: String,
        receivedAtHostMs: Int64
    ) async -> SnatchClaimResult {
        guard !matchFinished,
              !roundResolved,
              claim.epoch == self.epoch,
              claim.playerId == senderPlayerId,
              let round = currentRound,
              claim.roundIndex == round.roundIndex,
              let player = scoresById[senderPlayerId],
              player.isConnected,
              !player.fouledCurrentRound,
              claimsByPlayerId[senderPlayerId] == nil else {
            return .ignored
        }

        let cueHostMs = round.hostStartUptimeMs &+ Int64(round.cueDelayMs)
        let rawArrival = receivedAtHostMs &- cueHostMs
        let boundedArrival = Int(max(Int64(Int.min / 2), min(Int64(Int.max / 2), rawArrival)))
        let clampedReaction = StarSnatchEngine.clampSyncedReactionMs(
            claim.syncedReactionMs,
            arrivalElapsedMs: boundedArrival
        )
        claimsByPlayerId[senderPlayerId] = clampedReaction

        let eligible = eligibleConnectedPlayerIds()
        if eligible.allSatisfy({ claimsByPlayerId[$0] != nil }) {
            let outcome = commitRoundResolution(allFouled: false)
            await emitRoundResolved(outcome)
            return .resolvedImmediately(outcome)
        }

        if graceTask == nil {
            let capturedEpoch = epoch
            let capturedRound = round.roundIndex
            let delayNs = graceWindowMs &* 1_000_000
            graceTask = Task {
                if delayNs > 0 {
                    try? await Task.sleep(nanoseconds: delayNs)
                }
                guard !Task.isCancelled else { return }
                await self.resolveAfterGraceWindow(epoch: capturedEpoch, roundIndex: capturedRound)
            }
        }

        return .accepted
    }

    /// Marks a peer disconnected and immediately unlocks the active duel if all remaining
    /// active peers have already claimed or fouled.
    @discardableResult
    public func removePlayer(playerId: String) async -> [SnatchPlayerScore]? {
        guard !matchFinished, var player = scoresById[playerId], player.isConnected else {
            return nil
        }
        player.isConnected = false
        scoresById[playerId] = player

        if !roundResolved, currentRound != nil {
            let eligible = eligibleConnectedPlayerIds()
            if eligible.isEmpty {
                if !claimsByPlayerId.isEmpty {
                    let outcome = commitRoundResolution(allFouled: false)
                    let standings = outcome.standings
                    await emitRoundResolved(outcome)
                    return standings
                } else {
                    let someoneFouled = scoresById.values.contains(where: { $0.fouledCurrentRound })
                    let outcome = commitRoundResolution(allFouled: someoneFouled)
                    let standings = outcome.standings
                    await emitRoundResolved(outcome)
                    return standings
                }
            } else if !claimsByPlayerId.isEmpty && eligible.allSatisfy({ claimsByPlayerId[$0] != nil }) {
                let outcome = commitRoundResolution(allFouled: false)
                let standings = outcome.standings
                await emitRoundResolved(outcome)
                return standings
            }
        }

        return currentStandings()
    }

    public func resolveByTimeout(epoch: UInt64, roundIndex: Int) async {
        guard !matchFinished,
              !roundResolved,
              epoch == self.epoch,
              currentRound?.roundIndex == roundIndex else {
            return
        }
        let outcome = commitRoundResolution(allFouled: false)
        await emitRoundResolved(outcome)
    }

    /// Single-shot match finish emitter guarded against concurrent invocations and stale epochs.
    @discardableResult
    public func finishMatch(epoch: UInt64) async -> [SnatchPlayerScore]? {
        guard !matchFinished, epoch == self.epoch else {
            return nil
        }
        matchFinished = true
        roundResolved = true
        cancelRoundTimers()
        let finalStandings = currentStandings()
        if let handler = matchFinishedHandler {
            await handler(epoch, finalStandings)
        }
        return finalStandings
    }

    public func currentStandings() -> [SnatchPlayerScore] {
        StarSnatchEngine.sortedStandings(Array(scoresById.values))
    }

    public func stop() {
        epoch &+= 1
        matchFinished = true
        roundResolved = true
        currentRound = nil
        claimsByPlayerId.removeAll()
        cancelRoundTimers()
    }

    // MARK: - Private Resolution Helpers

    private func resolveAfterGraceWindow(epoch: UInt64, roundIndex: Int) async {
        guard !matchFinished,
              !roundResolved,
              epoch == self.epoch,
              currentRound?.roundIndex == roundIndex else {
            return
        }
        let outcome = commitRoundResolution(allFouled: false)
        await emitRoundResolved(outcome)
    }

    private func eligibleConnectedPlayerIds() -> [String] {
        scoresById.values
            .filter { $0.isConnected && !$0.fouledCurrentRound }
            .map(\.playerId)
    }

    private func commitRoundResolution(allFouled: Bool) -> SnatchRoundOutcome {
        roundResolved = true
        cancelRoundTimers()

        let round = currentRound
        let roundIndex = round?.roundIndex ?? 0
        let isFinalMultiplier = round?.isFinalMultiplier ?? false

        let rankedClaims: [(playerId: String, reactionMs: Int)] = claimsByPlayerId
            .map { ($0.key, $0.value) }
            .sorted { lhs, rhs in
                if lhs.reactionMs != rhs.reactionMs {
                    return lhs.reactionMs < rhs.reactionMs
                }
                let lhsBest = scoresById[lhs.playerId]?.bestReactionMs ?? Int.max
                let rhsBest = scoresById[rhs.playerId]?.bestReactionMs ?? Int.max
                if lhsBest != rhsBest {
                    return lhsBest < rhsBest
                }
                return lhs.playerId < rhs.playerId
            }

        var winnerId: String?
        var winnerName: String?
        var winnerReaction: Int?
        var winnerPoints = 0

        var runnerUpId: String?
        var runnerUpName: String?
        var runnerUpGap: Int?
        var runnerUpPoints = 0

        for (index, entry) in rankedClaims.enumerated() {
            guard var score = scoresById[entry.playerId] else { continue }
            if let existing = score.bestReactionMs {
                score.bestReactionMs = min(existing, entry.reactionMs)
            } else {
                score.bestReactionMs = entry.reactionMs
            }

            if index == 0 {
                score.wins += 1
                score.streak += 1
                let awarded = StarSnatchEngine.firstPlacePoints(
                    reactionMs: entry.reactionMs,
                    newStreak: score.streak,
                    isFinalMultiplier: isFinalMultiplier
                )
                score.score += awarded
                winnerId = score.playerId
                winnerName = score.displayName
                winnerReaction = entry.reactionMs
                winnerPoints = awarded
            } else if index == 1 {
                score.streak = 0
                let awarded = StarSnatchEngine.runnerUpPoints(isFinalMultiplier: isFinalMultiplier)
                score.score += awarded
                runnerUpId = score.playerId
                runnerUpName = score.displayName
                runnerUpGap = max(0, entry.reactionMs - (winnerReaction ?? entry.reactionMs))
                runnerUpPoints = awarded
            } else {
                score.streak = 0
            }
            scoresById[entry.playerId] = score
        }

        // Reset streak for everyone who did not win this duel.
        for key in scoresById.keys where key != winnerId {
            scoresById[key]?.streak = 0
        }

        return SnatchRoundOutcome(
            epoch: epoch,
            roundIndex: roundIndex,
            winnerPlayerId: winnerId,
            winnerDisplayName: winnerName,
            winnerReactionMs: winnerReaction,
            winnerPoints: winnerPoints,
            runnerUpPlayerId: runnerUpId,
            runnerUpDisplayName: runnerUpName,
            runnerUpGapMs: runnerUpGap,
            runnerUpPoints: runnerUpPoints,
            allFouled: allFouled && winnerId == nil,
            standings: currentStandings()
        )
    }

    private func emitRoundResolved(_ outcome: SnatchRoundOutcome) async {
        if let handler = roundResolvedHandler {
            await handler(outcome)
        }
    }

    private func cancelRoundTimers() {
        graceTask?.cancel()
        graceTask = nil
        timeoutTask?.cancel()
        timeoutTask = nil
    }
}
