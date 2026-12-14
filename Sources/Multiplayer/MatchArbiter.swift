import Foundation

/// Outcome of submitting a player's tap claim to the authoritative arbiter.
public enum TapClaimOutcome: Sendable, Equatable {
    case ignoredStaleOrResolved
    case wrongTap(updatedStandings: [PlayerMatchStats])
    case acceptedPendingTieBreak
    case resolvedImmediately(RoundResolutionPayload)
}

/// Scoring helper shared between Solo and Multiplayer Wanted! rounds.
public enum WantedScoring {
    /// Computes points awarded for a successful target find.
    /// Rewards escalating level difficulty, rapid reaction time, and consecutive clean streaks.
    public static func pointsForFind(
        level: Int,
        reactionMs: Int,
        nextStreak: Int,
        timeLimitSeconds: Double
    ) -> Int {
        let clampedReactionSec = max(0.05, Double(reactionMs) / 1000.0)
        let basePoints = 500 + max(0, level - 1) * 150

        // Par time scales gently with level complexity so fast finds always feel huge
        let parSeconds = max(2.2, min(timeLimitSeconds * 0.45, 2.4 + Double(level - 1) * 0.35))
        let speedBonus = Int((1000.0 * exp(-clampedReactionSec / parSeconds)).rounded())

        let multiplier: Double
        switch nextStreak {
        case ...1: multiplier = 1.0
        case 2: multiplier = 1.2
        case 3: multiplier = 1.4
        case 4: multiplier = 1.65
        default: multiplier = 2.0
        }

        return Int((Double(basePoints + speedBonus) * multiplier).rounded())
    }

    public static let wrongTapPenaltyPoints = 100
}

/// Strictly serialized Swift `actor` providing race-free, atomic round arbitration.
/// Eliminates double-wins, stale packet corruption, and concurrency races under heavy load.
public actor MatchArbiter {
    private struct VerifiedCandidate: Sendable {
        let playerId: String
        let effectiveReactionMs: Int
    }

    private enum RoundPhase: Sendable {
        case idle
        case active(RoundDescriptor)
        case collectingTieBreak(RoundDescriptor, [VerifiedCandidate])
        case resolved(roundIndex: Int, winnerPlayerId: String?)
    }

    public typealias HitValidator = @Sendable (RoundDescriptor, Double, Double, Double) -> Bool

    private var epoch: UInt64 = 0
    private var totalRounds: Int = 10
    private var fairnessWindowMs: UInt64
    private var standingsById: [String: PlayerMatchStats] = [:]
    private var phase: RoundPhase = .idle
    private var tieBreakTask: Task<Void, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var onResolution: (@Sendable (RoundResolutionPayload) async -> Void)?

    public init(fairnessWindowMs: UInt64 = 35) {
        self.fairnessWindowMs = fairnessWindowMs
    }

    public func setFairnessWindowMs(_ ms: UInt64) {
        self.fairnessWindowMs = ms
    }

    public func setResolutionHandler(_ handler: @escaping @Sendable (RoundResolutionPayload) async -> Void) {
        self.onResolution = handler
    }

    /// Starts a fresh match epoch, clearing all prior round tasks and resetting standings.
    public func startMatch(
        epoch: UInt64,
        totalRounds: Int,
        players: [PlayerProfile]
    ) -> [PlayerMatchStats] {
        cancelTimers()
        self.epoch = epoch
        self.totalRounds = max(1, totalRounds)
        self.phase = .idle
        var map: [String: PlayerMatchStats] = [:]
        for player in players {
            map[player.id] = PlayerMatchStats(
                playerId: player.id,
                displayName: player.displayName,
                badgeEmoji: player.badgeEmoji
            )
        }
        self.standingsById = map
        return sortedStandings()
    }

    /// Removes a disconnected peer safely, pruning any pending tie-break bucket so a departed
    /// player never resolves as a nameless 0-point winner.
    @discardableResult
    public func removePlayer(playerId: String) async -> [PlayerMatchStats] {
        standingsById.removeValue(forKey: playerId)

        if case .collectingTieBreak(let round, let candidates) = phase {
            let remaining = candidates.filter { $0.playerId != playerId && standingsById[$0.playerId] != nil }
            if standingsById.isEmpty {
                cancelTimers()
                phase = .idle
            } else if remaining.isEmpty {
                tieBreakTask?.cancel()
                tieBreakTask = nil
                phase = .active(round)
                let elapsedMs = MonotonicClock.nowMs() - round.hostStartUptimeMs
                let limitMs = Int64((round.timeLimitSeconds * 1000.0).rounded())
                if elapsedMs >= limitMs {
                    await handleRoundTimeout(epoch: round.epoch, roundIndex: round.roundIndex)
                }
            } else if standingsById.count <= 1 || remaining.count >= standingsById.count {
                let resolution = commitWinner(round: round, candidates: remaining)
                if let handler = onResolution {
                    await handler(resolution)
                }
            } else {
                phase = .collectingTieBreak(round, remaining)
            }
        }

        return sortedStandings()
    }

    /// Activates a new round atomically and arms its deterministic timeout guard.
    public func beginRound(
        _ descriptor: RoundDescriptor,
        enableAutoTimeout: Bool = true
    ) {
        guard descriptor.epoch == epoch else { return }
        cancelTimers()
        phase = .active(descriptor)

        if enableAutoTimeout {
            let roundEpoch = descriptor.epoch
            let roundIdx = descriptor.roundIndex
            let startDelayMs = max(0, min(60_000, descriptor.hostStartUptimeMs - MonotonicClock.nowMs()))
            let limitMs = UInt64(max(0.0, (descriptor.timeLimitSeconds * 1000.0).rounded()))
            let timeoutTotalMs = UInt64(startDelayMs) + limitMs + 150

            timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: timeoutTotalMs * 1_000_000)
                guard !Task.isCancelled else { return }
                await self?.handleRoundTimeout(epoch: roundEpoch, roundIndex: roundIdx)
            }
        }
    }

    /// Atomically evaluates a player's tap claim.
    /// Safe to invoke concurrently from any number of peer sessions or tasks.
    /// When `maxClaimTransitMs` is provided, also bounds `syncedElapsedMs` from below against
    /// `hostElapsedMs - maxClaimTransitMs` so lagging or spoofed claims cannot rewind board time.
    public func submitTapClaim(
        _ claim: TapClaimPayload,
        hostElapsedMs: Int,
        maxClaimTransitMs: Int? = nil,
        hitValidator: HitValidator
    ) async -> TapClaimOutcome {
        guard claim.epoch == epoch else { return .ignoredStaleOrResolved }
        guard standingsById[claim.playerId] != nil else { return .ignoredStaleOrResolved }

        let activeRound: RoundDescriptor
        var existingCandidates: [VerifiedCandidate]

        switch phase {
        case .active(let round):
            guard round.roundIndex == claim.roundIndex else { return .ignoredStaleOrResolved }
            activeRound = round
            existingCandidates = []
        case .collectingTieBreak(let round, let candidates):
            guard round.roundIndex == claim.roundIndex else { return .ignoredStaleOrResolved }
            // Ignore duplicate claims from a player already in the tie-break bucket
            if candidates.contains(where: { $0.playerId == claim.playerId }) {
                return .ignoredStaleOrResolved
            }
            activeRound = round
            existingCandidates = candidates
        case .idle, .resolved:
            return .ignoredStaleOrResolved
        }

        // Bound reaction time against host clock to prevent negative/spoofed/stale-clock times
        // while preserving accurate client-synced reaction timing within observed wireless transit slack.
        let safeHostElapsed = max(0, hostElapsedMs)
        let upperBound = safeHostElapsed + 50
        let lowerBound = maxClaimTransitMs.map { max(0, safeHostElapsed - max(0, $0)) } ?? 0
        let effectiveReactionMs = max(lowerBound, min(claim.syncedElapsedMs, upperBound))
        let evalElapsedSeconds = Double(effectiveReactionMs) / 1000.0

        // Independently verify hit on the deterministic board
        let validHit = hitValidator(
            activeRound,
            claim.normalizedX,
            claim.normalizedY,
            evalElapsedSeconds
        )

        guard validHit else {
            // Apply wrong-tap penalty only if round is still active (not already won)
            if case .active = phase, var stats = standingsById[claim.playerId] {
                stats.score = max(0, stats.score - WantedScoring.wrongTapPenaltyPoints)
                stats.currentStreak = 0
                stats.wrongTaps += 1
                standingsById[claim.playerId] = stats
            }
            return .wrongTap(updatedStandings: sortedStandings())
        }

        existingCandidates.append(
            VerifiedCandidate(playerId: claim.playerId, effectiveReactionMs: effectiveReactionMs)
        )

        // Single-player or zero fairness window, or all players have already claimed -> resolve right away.
        let shouldResolveNow =
            fairnessWindowMs == 0 ||
            standingsById.count <= 1 ||
            existingCandidates.count >= standingsById.count

        if shouldResolveNow {
            let resolution = commitWinner(round: activeRound, candidates: existingCandidates)
            if let handler = onResolution {
                await handler(resolution)
            }
            return .resolvedImmediately(resolution)
        }

        // First valid claim opens the micro fairness window so near-simultaneous taps from
        // peers with slightly higher wireless latency are judged fairly by true reaction time.
        let wasFirstClaim = existingCandidates.count == 1
        phase = .collectingTieBreak(activeRound, existingCandidates)

        if wasFirstClaim {
            let roundEpoch = activeRound.epoch
            let roundIdx = activeRound.roundIndex
            let waitNs = fairnessWindowMs * 1_000_000
            tieBreakTask?.cancel()
            tieBreakTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: waitNs)
                guard !Task.isCancelled else { return }
                await self?.finalizeTieBreak(epoch: roundEpoch, roundIndex: roundIdx)
            }
        }

        return .acceptedPendingTieBreak
    }

    /// Forces timeout resolution if the round clock expired without any valid hit.
    public func handleRoundTimeout(epoch targetEpoch: UInt64, roundIndex: Int) async {
        guard targetEpoch == epoch else { return }
        guard case .active(let round) = phase, round.roundIndex == roundIndex else { return }

        cancelTimers()
        for key in standingsById.keys {
            standingsById[key]?.currentStreak = 0
        }
        phase = .resolved(roundIndex: round.roundIndex, winnerPlayerId: nil)

        let resolution = RoundResolutionPayload(
            epoch: round.epoch,
            roundIndex: round.roundIndex,
            winnerPlayerId: nil,
            winnerDisplayName: nil,
            winningReactionMs: nil,
            pointsAwarded: 0,
            targetFaceId: round.targetFaceId,
            updatedStandings: sortedStandings(),
            isFinalRound: (round.roundIndex + 1) >= totalRounds
        )
        if let handler = onResolution {
            await handler(resolution)
        }
    }

    public func currentStandings() -> [PlayerMatchStats] {
        sortedStandings()
    }

    public func currentEpoch() -> UInt64 {
        epoch
    }

    public func stop(ifEpoch expectedEpoch: UInt64? = nil) {
        if let expectedEpoch, expectedEpoch != epoch {
            return
        }
        cancelTimers()
        phase = .idle
    }

    // MARK: - Private Resolution

    private func finalizeTieBreak(epoch targetEpoch: UInt64, roundIndex: Int) async {
        guard targetEpoch == epoch else { return }
        guard case .collectingTieBreak(let round, let candidates) = phase,
              round.roundIndex == roundIndex else {
            return
        }
        let resolution = commitWinner(round: round, candidates: candidates)
        if let handler = onResolution {
            await handler(resolution)
        }
    }

    private func commitWinner(
        round: RoundDescriptor,
        candidates: [VerifiedCandidate]
    ) -> RoundResolutionPayload {
        cancelTimers()

        // Filter to players still present in standings so a departed peer never becomes a nameless winner.
        let eligible = candidates.filter { standingsById[$0.playerId] != nil }

        // Strictly deterministic sort: fastest reaction wins; exact ms ties break by playerId.
        let winner = eligible.min { lhs, rhs in
            if lhs.effectiveReactionMs != rhs.effectiveReactionMs {
                return lhs.effectiveReactionMs < rhs.effectiveReactionMs
            }
            return lhs.playerId < rhs.playerId
        }

        var pointsAwarded = 0
        var winnerName: String?
        var committedWinnerId: String?
        var committedReactionMs: Int?

        if let winner, var stats = standingsById[winner.playerId] {
            let nextStreak = stats.currentStreak + 1
            pointsAwarded = WantedScoring.pointsForFind(
                level: round.level,
                reactionMs: winner.effectiveReactionMs,
                nextStreak: nextStreak,
                timeLimitSeconds: round.timeLimitSeconds
            )
            stats.score += pointsAwarded
            stats.roundsWon += 1
            stats.currentStreak = nextStreak
            stats.bestStreak = max(stats.bestStreak, nextStreak)
            stats.totalFinds += 1
            stats.totalReactionMs += winner.effectiveReactionMs
            if let existingFastest = stats.fastestFindMs {
                stats.fastestFindMs = min(existingFastest, winner.effectiveReactionMs)
            } else {
                stats.fastestFindMs = winner.effectiveReactionMs
            }
            standingsById[winner.playerId] = stats
            winnerName = stats.displayName
            committedWinnerId = winner.playerId
            committedReactionMs = winner.effectiveReactionMs

            for key in standingsById.keys where key != winner.playerId {
                standingsById[key]?.currentStreak = 0
            }
        } else {
            for key in standingsById.keys {
                standingsById[key]?.currentStreak = 0
            }
        }

        phase = .resolved(roundIndex: round.roundIndex, winnerPlayerId: committedWinnerId)

        return RoundResolutionPayload(
            epoch: round.epoch,
            roundIndex: round.roundIndex,
            winnerPlayerId: committedWinnerId,
            winnerDisplayName: winnerName,
            winningReactionMs: committedReactionMs,
            pointsAwarded: pointsAwarded,
            targetFaceId: round.targetFaceId,
            updatedStandings: sortedStandings(),
            isFinalRound: (round.roundIndex + 1) >= totalRounds
        )
    }

    private func sortedStandings() -> [PlayerMatchStats] {
        standingsById.values.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.roundsWon != rhs.roundsWon { return lhs.roundsWon > rhs.roundsWon }
            let lFast = lhs.fastestFindMs ?? Int.max
            let rFast = rhs.fastestFindMs ?? Int.max
            if lFast != rFast { return lFast < rFast }
            return lhs.playerId < rhs.playerId
        }
    }

    private func cancelTimers() {
        tieBreakTask?.cancel()
        tieBreakTask = nil
        timeoutTask?.cancel()
        timeoutTask = nil
    }
}
