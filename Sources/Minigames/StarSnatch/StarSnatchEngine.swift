import Foundation

/// Deterministic round generator, solo closing-dome curve, scoring math, and
/// analytical feint lookup for STAR SNATCH!
public enum StarSnatchEngine: Sendable {
    public static let minCueDelayMs: Int = 1_800
    public static let maxCueDelayMs: Int = 5_200
    public static let normalMinClearGapMs: Int = 750
    public static let hardMinClearGapMs: Int = 500
    public static let normalFeintDurationRange: ClosedRange<Int> = 460...620
    public static let hardFeintDurationRange: ClosedRange<Int> = 360...520
    public static let soloStartingLives: Int = 3
    public static let foulPenaltyPoints: Int = 50
    public static let minClampedReactionMs: Int = 50
    public static let arrivalSlackMs: Int = 40
    public static let multiplayerGraceWindowMs: UInt64 = 160
    public static let multiplayerRoundTimeoutMs: UInt64 = 4_500
    public static let hitStopDurationNs: UInt64 = 90_000_000
    public static let firstRoundLeadInMs: Int = 3_000
    public static let subsequentRoundLeadInMs: Int = 650

    /// Minimum quiet clearance (ms) guaranteed both between consecutive decoy feints
    /// and between the final feint's disappearance and the true golden bell cue.
    public static func minClearGapMs(for difficulty: Int) -> Int {
        difficulty >= 2 ? hardMinClearGapMs : normalMinClearGapMs
    }

    /// Solo survival target window (ms) before the inanimate Clockwork Brass Dome
    /// snaps shut over the Golden Crown Bell.
    /// - Normal: starts at 520 ms, tightens by 45 ms per round, floors at 210 ms.
    /// - Hard: starts at 390 ms, tightens by 40 ms per round, floors at 170 ms.
    public static func soloTargetWindowMs(forRoundIndex roundIndex: Int, difficulty: Int) -> Int {
        let clampedRound = max(0, roundIndex)
        if difficulty >= 2 {
            return max(170, 390 - clampedRound * 40)
        }
        return max(210, 520 - clampedRound * 45)
    }

    /// Deterministically builds a single duel descriptor with guaranteed decoy clearance.
    public static func generateRound(
        epoch: UInt64,
        roundIndex: Int,
        totalRounds: Int,
        seed: UInt64,
        difficulty: Int,
        hostStartUptimeMs: Int64,
        leadInMs: Int,
        isSolo: Bool = false
    ) -> SnatchRoundDescriptor {
        let safeRound = max(0, roundIndex)
        let safeTotal = max(1, totalRounds)
        let safeDifficulty = max(1, min(2, difficulty))
        let roundSeed = SplitMix64.deriveSeed(base: seed, salt: UInt64(safeRound) &+ 0x5354_4152)
        var rng = SplitMix64(seed: roundSeed)

        let isHard = safeDifficulty >= 2
        let gapMs = minClearGapMs(for: safeDifficulty)
        let durationRange = isHard ? hardFeintDurationRange : normalFeintDurationRange
        let initialHoldMinMs = isHard ? 540 : 700

        let desiredFeints: Int
        if isHard {
            switch safeRound {
            case 0:
                desiredFeints = 1
            case 1:
                desiredFeints = rng.nextBool(probability: 0.55) ? 2 : 1
            default:
                desiredFeints = rng.nextBool(probability: 0.72) ? 2 : 1
            }
        } else {
            switch safeRound {
            case 0:
                desiredFeints = 0
            case 1:
                desiredFeints = rng.nextBool(probability: 0.65) ? 1 : 0
            default:
                desiredFeints = rng.nextBool(probability: 0.80) ? 1 : 0
            }
        }

        var durations: [Int] = []
        durations.reserveCapacity(desiredFeints)
        for _ in 0..<desiredFeints {
            durations.append(rng.nextInt(in: durationRange))
        }

        let totalDurationMs = durations.reduce(0, +)
        let minRequiredCueMs: Int
        if desiredFeints == 0 {
            minRequiredCueMs = minCueDelayMs
        } else {
            minRequiredCueMs = max(minCueDelayMs, initialHoldMinMs + totalDurationMs + desiredFeints * gapMs)
        }

        let boundedMinCue = min(maxCueDelayMs, minRequiredCueMs)
        let cueDelayMs = rng.nextInt(in: boundedMinCue...maxCueDelayMs)

        var feints: [SnatchFeintSpec] = []
        feints.reserveCapacity(desiredFeints)
        if desiredFeints > 0 {
            let totalSlack = max(0, cueDelayMs - (initialHoldMinMs + totalDurationMs + desiredFeints * gapMs))
            let bucketCount = desiredFeints + 1
            var weights: [Double] = []
            weights.reserveCapacity(bucketCount)
            var weightSum = 0.0
            for _ in 0..<bucketCount {
                let w = 0.25 + rng.nextUnitDouble()
                weights.append(w)
                weightSum += w
            }

            var extras: [Int] = Array(repeating: 0, count: bucketCount)
            var assignedSlack = 0
            for i in 0..<desiredFeints {
                let share = Int((Double(totalSlack) * (weights[i] / max(0.0001, weightSum))).rounded(.down))
                extras[i] = max(0, min(totalSlack - assignedSlack, share))
                assignedSlack += extras[i]
            }

            let allDecoys = SnatchDecoyKind.allCases
            var previousDecoy: SnatchDecoyKind?
            var cursorMs = initialHoldMinMs + extras[0]

            for i in 0..<desiredFeints {
                let duration = durations[i]
                let remainingAfter = durations[(i + 1)...].reduce(0, +) + (desiredFeints - i) * gapMs
                let maxAllowedOffset = cueDelayMs - duration - remainingAfter
                let offset = min(cursorMs, maxAllowedOffset)

                let pool = allDecoys.filter { $0 != previousDecoy }
                let choices = pool.isEmpty ? allDecoys : pool
                let decoy = choices[rng.nextInt(in: 0...(choices.count - 1))]
                previousDecoy = decoy

                feints.append(
                    SnatchFeintSpec(
                        id: i,
                        offsetMs: offset,
                        durationMs: duration,
                        decoyKind: decoy
                    )
                )
                cursorMs = offset + duration + gapMs + extras[i + 1]
            }
        }

        let isFinalMultiplier = !isSolo && safeTotal >= 2 && safeRound == safeTotal - 1

        return SnatchRoundDescriptor(
            epoch: epoch,
            roundIndex: safeRound,
            totalRounds: safeTotal,
            seed: roundSeed,
            hostStartUptimeMs: hostStartUptimeMs,
            cueDelayMs: cueDelayMs,
            feints: feints,
            leadInMs: max(0, leadInMs),
            isFinalMultiplier: isFinalMultiplier
        )
    }

    /// Returns a brief suspenseful overhead spotlight flicker offset (ms) on Hard difficulty,
    /// positioned away from the opening beat and clear of the genuine bell cue.
    public static func spotlightFlickerOffsetMs(for descriptor: SnatchRoundDescriptor, difficulty: Int) -> Int? {
        guard difficulty >= 2 else { return nil }
        var rng = SplitMix64(seed: SplitMix64.deriveSeed(base: descriptor.seed, salt: 0x464C_4943))
        guard rng.nextBool(probability: 0.60) else { return nil }
        let lower = 420
        let upper = descriptor.cueDelayMs - 420
        guard upper > lower else { return nil }
        let candidate = rng.nextInt(in: lower...upper)
        for feint in descriptor.feints {
            if candidate >= feint.offsetMs - 140 && candidate <= feint.offsetMs + feint.durationMs + 140 {
                return nil
            }
        }
        return candidate
    }

    /// Stateless lookup for whichever decoy feint is visible at `elapsedMs` after standoff start.
    public static func activeFeint(
        in descriptor: SnatchRoundDescriptor,
        atElapsedMs elapsedMs: Int
    ) -> (feint: SnatchFeintSpec, progress: Double)? {
        guard elapsedMs >= 0, elapsedMs < descriptor.cueDelayMs else { return nil }
        for feint in descriptor.feints where feint.durationMs > 0 {
            let local = elapsedMs - feint.offsetMs
            if local >= 0 && local < feint.durationMs {
                let progress = DeterministicMath.clamp(Double(local) / Double(feint.durationMs), min: 0.0, max: 1.0)
                return (feint, progress)
            }
        }
        return nil
    }

    /// Clamps a player's clock-aligned reaction timestamp safely against host packet arrival.
    /// Guarantees `[50, max(50, arrivalElapsedMs + 40)]`.
    public static func clampSyncedReactionMs(_ reportedMs: Int, arrivalElapsedMs: Int) -> Int {
        let upperBound = max(minClampedReactionMs, arrivalElapsedMs + arrivalSlackMs)
        return max(minClampedReactionMs, min(upperBound, reportedMs))
    }

    /// Points awarded to the fastest valid grabber (1st place in multiplayer, or round clear in solo).
    public static func firstPlacePoints(reactionMs: Int, newStreak: Int, isFinalMultiplier: Bool) -> Int {
        let clampedReaction = max(0, reactionMs)
        let speedBonus = max(0, min(200, (500 - clampedReaction) / 2))
        let streakBonus = max(0, newStreak - 1) * 40
        let base = 250 + speedBonus + streakBonus
        return isFinalMultiplier ? Int((Double(base) * 1.5).rounded()) : base
    }

    /// Photo-finish bonus awarded to 2nd place inside the multiplayer grace window.
    public static func runnerUpPoints(isFinalMultiplier: Bool) -> Int {
        isFinalMultiplier ? 150 : 100
    }

    /// Deterministic podium sort: score desc, wins desc, fastest reaction asc, fouls asc, name/id asc.
    public static func sortedStandings(_ scores: [SnatchPlayerScore]) -> [SnatchPlayerScore] {
        scores.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.wins != rhs.wins { return lhs.wins > rhs.wins }
            let lhsBest = lhs.bestReactionMs ?? Int.max
            let rhsBest = rhs.bestReactionMs ?? Int.max
            if lhsBest != rhsBest { return lhsBest < rhsBest }
            if lhs.fouls != rhs.fouls { return lhs.fouls < rhs.fouls }
            let nameOrder = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            if nameOrder != .orderedSame { return nameOrder == .orderedAscending }
            return lhs.playerId < rhs.playerId
        }
    }

    public static func decoyLabel(for kind: SnatchDecoyKind) -> String {
        switch kind {
        case .cactus: return "Cactus"
        case .boot: return "Old Boot"
        case .tinCan: return "Tin Can"
        }
    }
}
