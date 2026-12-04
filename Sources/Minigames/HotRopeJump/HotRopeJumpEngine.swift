import Foundation

public struct RopeSnapshot: Sendable, Equatable {
    /// Rope swing angle in `[0, 2π)`:
    /// `0` = overhead, `π/2` = descending in front, `π` = bottom ground strike, `3π/2` = rising behind.
    public let angleRadians: Double
    public let completedSwings: Int
    public let isInFront: Bool
    public let isStrikeZone: Bool
    public let tempoLabel: String
}

public struct HotRopeJumperState: Identifiable, Sendable, Equatable {
    public let id: String
    public let displayName: String
    public let character: PlayableCharacter
    public let isBot: Bool
    public let slotX: Double // normalized [0.22 ... 0.78]
    public var height: Double = 0.0 // 0 = ground, peak ≈ 0.25
    public var velocityY: Double = 0.0
    public var isAlive: Bool = true
    public var jumpsCleared: Int = 0
    public var survivedMs: Int = 0
    public var lastClearedSwing: Int = -1
    public var singedAtSeconds: Double? = nil
    public var lastJumpAtSeconds: Double = -10.0
    public var lastLandAtSeconds: Double = -10.0
    /// Deterministic AI skill ceiling (swing count around which bot starts risking mistimed jumps)
    public let botSkillSwings: Int
}

/// Pure, 100% deterministic fiery jump-rope engine modeled after Mario Party's Hot Rope Jump.
/// Analytical swing table ensures identical fireball rope angles across all P2P devices.
public struct HotRopeJumpEngine: Sendable {
    public static let gravity: Double = 8.4
    public static let jumpImpulse: Double = 2.08
    /// Minimum jump height needed to clear the blazing fireball rope at `angle ≈ π`.
    public static let ropeClearanceHeight: Double = 0.085

    public let seed: UInt64
    private let swingEndTimes: [Double]
    private let swingLabels: [String]

    public init(seed: UInt64, maxPrecomputedSwings: Int = 220) {
        self.seed = seed
        var rng = SplitMix64(seed: seed)
        var ends: [Double] = []
        var labels: [String] = []
        ends.reserveCapacity(maxPrecomputedSwings)
        labels.reserveCapacity(maxPrecomputedSwings)

        var t = 0.0
        var prevWasSlowFakeout = false

        for idx in 0..<maxPrecomputedSwings {
            let duration: Double
            let label: String

            if idx < 4 {
                duration = 1.68 - Double(idx) * 0.08
                label = "WARMUP"
                prevWasSlowFakeout = false
            } else if idx < 11 {
                duration = max(0.96, 1.34 - Double(idx - 4) * 0.055)
                label = "PICKING UP"
                prevWasSlowFakeout = false
            } else if prevWasSlowFakeout {
                // Classic Mario Party sudden snap speedup right after a slow fake-out!
                duration = max(0.58, 0.74 - Double(min(25, idx - 11)) * 0.006)
                label = "SPEED UP!"
                prevWasSlowFakeout = false
            } else if idx >= 11 && rng.nextBool(probability: 0.24) {
                // Tricky Mario Party slowdown fake-out!
                duration = rng.nextDouble(in: 1.24...1.46)
                label = "FAKE-OUT!"
                prevWasSlowFakeout = true
            } else {
                let base = max(0.56, 0.94 - Double(idx - 11) * 0.012)
                duration = base + rng.nextDouble(in: -0.04...0.04)
                label = idx >= 22 ? "BLAZING!" : "HOT TEMPO!"
            }

            t += duration
            ends.append(t)
            labels.append(label)
        }

        self.swingEndTimes = ends
        self.swingLabels = labels
    }

    /// Evaluates the exact deterministic rope angle & strike state at `elapsedSeconds`.
    public func ropeState(at elapsedSeconds: Double) -> RopeSnapshot {
        let t = max(0.0, elapsedSeconds)

        // Binary search the active swing bucket
        var low = 0
        var high = swingEndTimes.count - 1
        while low < high {
            let mid = (low + high) / 2
            if swingEndTimes[mid] <= t {
                low = mid + 1
            } else {
                high = mid
            }
        }

        let swingIndex: Int
        let localFraction: Double
        let label: String

        if t < swingEndTimes.last! {
            swingIndex = low
            let start = (low == 0) ? 0.0 : swingEndTimes[low - 1]
            let end = swingEndTimes[low]
            localFraction = (t - start) / max(0.05, end - start)
            label = swingLabels[low]
        } else {
            // Endless tail beyond 220 swings
            let extra = t - swingEndTimes.last!
            let tailPeriod = 0.56
            let extraSwings = Int(floor(extra / tailPeriod))
            swingIndex = swingEndTimes.count + extraSwings
            localFraction = (extra / tailPeriod).truncatingRemainder(dividingBy: 1.0)
            label = "INFERNO!"
        }

        let angle = localFraction * 2.0 * .pi
        let isInFront = (angle > 0.0 && angle < .pi)
        // Rope sweeps across the ground bridge around `angle ≈ π`
        let isStrike = abs(angle - .pi) <= 0.165

        // Completed swings increment cleanly right after the rope passes the bottom strike zone
        let completed = swingIndex + (angle > (.pi + 0.17) ? 1 : 0)

        return RopeSnapshot(
            angleRadians: angle,
            completedSwings: completed,
            isInFront: isInFront,
            isStrikeZone: isStrike,
            tempoLabel: label
        )
    }

    /// Advances a jumper's vertical jump physics by `dt` seconds and stamps exact landing time for squash/dust FX.
    public static func stepJumperPhysics(_ jumper: inout HotRopeJumperState, dt: Double, now: Double = 0.0) {
        guard dt > 0 else { return }
        let wasAirborne = jumper.height > 0.012
        if jumper.height > 0 || jumper.velocityY > 0 {
            jumper.height += jumper.velocityY * dt
            jumper.velocityY -= gravity * dt
            if jumper.height <= 0 {
                jumper.height = 0
                jumper.velocityY = 0
                if wasAirborne {
                    jumper.lastLandAtSeconds = now
                }
            }
        }
    }

    public static func triggerJump(_ jumper: inout HotRopeJumperState, now: Double = 0.0) -> Bool {
        guard jumper.isAlive, jumper.height <= 0.005 else { return false }
        jumper.velocityY = jumpImpulse
        jumper.height = 0.006
        jumper.lastJumpAtSeconds = now
        return true
    }

    /// Evaluates whether a jumper is singed by the fiery rope at `rope`.
    public static func isSinged(jumper: HotRopeJumperState, rope: RopeSnapshot) -> Bool {
        guard jumper.isAlive, rope.isStrikeZone else { return false }
        return jumper.height < ropeClearanceHeight
    }
}
