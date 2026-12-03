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
        self.standingsById = Dictionary(uniqueKeysWithValues: players.map { player in
            (
                player.id,
                PlayerMatchStats(
                    playerId: player.id,
                    displayName: player.displayName,
                    badgeEmoji: player.badgeEmoji
                )
            )
        })
        return sortedStandings()
    }

    public func removePlayer(playerId: String) {
        standingsById.removeValue(forKey: playerId)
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
            let startDelayMs = max(0, descriptor.hostStartUptimeMs - MonotonicClock.nowMs())
            let timeoutTotalMs = UInt64(startDelayMs) + UInt64((descriptor.timeLimitSeconds * 1000.0).rounded()) + 150

            timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: timeoutTotalMs * 1_000_000)
                guard !Task.isCancelled else { return }
                await self?.handleRoundTimeout(epoch: roundEpoch, roundIndex: roundIdx)
            }
        }
    }

    /// Atomically evaluates a player's tap claim.
    /// Safe to invoke concurrently from any number of peer sessions or tasks.
    public func submitTapClaim(
        _ claim: TapClaimPayload,
        hostElapsedMs: Int,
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

        // Bound reaction time against host clock to prevent negative/spoofed times while
        // preserving exact client-synced reaction accuracy within reasonable wireless skew.
        let safeHostElapsed = max(0, hostElapsedMs)
        let upperBound = safeHostElapsed + 50
        let effectiveReactionMs = max(0, min(claim.syncedElapsedMs, upperBound))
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

        // Single-player or zero fairness window, or all players have already claimed -> resolve right away!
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
        // Reset streaks on timeout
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

    public func stop() {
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

        // Strictly deterministic sort: fastest reaction wins; exact ms ties break by playerId
        let winner = candidates.min { lhs, rhs in
            if lhs.effectiveReactionMs != rhs.effectiveReactionMs {
                return lhs.effectiveReactionMs < rhs.effectiveReactionMs
            }
            return lhs.playerId < rhs.playerId
        }

        var pointsAwarded = 0
        var winnerName: String?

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

            // Reset streaks of players who didn't win this round
            for key in standingsById.keys where key != winner.playerId {
                standingsById[key]?.currentStreak = 0
            }
        }

        phase = .resolved(roundIndex: round.roundIndex, winnerPlayerId: winner?.playerId)

        return RoundResolutionPayload(
            epoch: round.epoch,
            roundIndex: round.roundIndex,
            winnerPlayerId: winner?.playerId,
            winnerDisplayName: winnerName,
            winningReactionMs: winner?.effectiveReactionMs,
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
