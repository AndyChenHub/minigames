import Foundation

/// Cross-device deterministic SplitMix64 PRNG.
/// Produces bit-for-bit identical sequences on all Apple devices for a given 64-bit seed.
public struct SplitMix64: Sendable, Hashable {
    private var state: UInt64

    public init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    public mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Returns a uniform Double in [0.0, 1.0).
    public mutating func nextUnitDouble() -> Double {
        let top53 = nextUInt64() >> 11
        return Double(top53) / Double(UInt64(1) << 53)
    }

    public mutating func nextDouble(in range: ClosedRange<Double>) -> Double {
        guard range.upperBound > range.lowerBound else { return range.lowerBound }
        return range.lowerBound + nextUnitDouble() * (range.upperBound - range.lowerBound)
    }

    public mutating func nextInt(in range: ClosedRange<Int>) -> Int {
        guard range.upperBound > range.lowerBound else { return range.lowerBound }
        let span = UInt64(range.upperBound - range.lowerBound + 1)
        return range.lowerBound + Int(nextUInt64() % span)
    }

    public mutating func nextBool(probability: Double = 0.5) -> Bool {
        nextUnitDouble() < probability
    }

    public mutating func shuffled<T>(_ input: [T]) -> [T] {
        var result = input
        guard result.count > 1 else { return result }
        for i in stride(from: result.count - 1, through: 1, by: -1) {
            let j = nextInt(in: 0...i)
            if i != j {
                result.swapAt(i, j)
            }
        }
        return result
    }

    public static func deriveSeed(base: UInt64, salt: UInt64) -> UInt64 {
        var rng = SplitMix64(seed: base ^ (salt &* 0xD6E8_FEB8_6659_FD93))
        return rng.nextUInt64()
    }
}

/// Analytical, stateless math functions for zero-drift multi-device synchronization.
public enum DeterministicMath {
    /// Reflects `value` elastically between `minBound` and `maxBound` like a bouncing ball.
    /// Stateless and exact for any `t` with zero accumulated floating-point drift.
    public static func triangleWave(value: Double, minBound: Double, maxBound: Double) -> Double {
        let span = maxBound - minBound
        guard span > 1e-9 else { return minBound }
        let period = span * 2.0
        var offset = (value - minBound).truncatingRemainder(dividingBy: period)
        if offset < 0 {
            offset += period
        }
        if offset <= span {
            return minBound + offset
        } else {
            return maxBound - (offset - span)
        }
    }

    /// Wraps `value` smoothly into `[minBound, maxBound)`.
    public static func wrap(value: Double, minBound: Double, maxBound: Double) -> Double {
        let span = maxBound - minBound
        guard span > 1e-9 else { return minBound }
        var offset = (value - minBound).truncatingRemainder(dividingBy: span)
        if offset < 0 {
            offset += span
        }
        return minBound + offset
    }

    public static func clamp(_ value: Double, min lower: Double, max upper: Double) -> Double {
        Swift.min(upper, Swift.max(lower, value))
    }
}
