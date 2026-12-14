import Foundation

/// Sleeps directly to integer-second countdown boundaries anchored to `targetLocalStartMs`
/// so connected iPhones step through `"3, 2, 1, GO!"` in tight lockstep without 50ms poll stagger.
/// Callers must preserve `localStartSeconds = Double(targetLocalStartMs) / 1000.0` verbatim
/// instead of overwriting it with `MonotonicClock.nowSeconds()` once `run` returns `true`.
@MainActor
public enum SynchronizedLeadIn {
    @discardableResult
    public static func run(
        targetLocalStartMs: Int64,
        totalLeadInMs: Int,
        onTick: @escaping @MainActor (_ secondsRemaining: Int, _ progress: Double) -> Void,
        shouldContinue: @escaping @MainActor () -> Bool
    ) async -> Bool {
        let clampedTotal = Double(max(1, totalLeadInMs))
        let maxSeconds = max(1, Int(ceil(clampedTotal / 1000.0)))
        var lastSpoken = Int.min

        while !Task.isCancelled && shouldContinue() {
            let nowMs = MonotonicClock.nowMs()
            let remMs = targetLocalStartMs - nowMs
            if remMs <= 0 {
                return !Task.isCancelled && shouldContinue()
            }

            let secondsRemaining = max(1, min(maxSeconds, Int(ceil(Double(remMs) / 1000.0))))
            if secondsRemaining != lastSpoken {
                lastSpoken = secondsRemaining
                let progress = min(1.0, max(0.0, 1.0 - (Double(remMs) / clampedTotal)))
                onTick(secondsRemaining, progress)
                guard !Task.isCancelled && shouldContinue() else {
                    return false
                }
            }

            // Wake directly on the next integer-second mark (e.g. 2000ms, 1000ms, 0ms).
            // Aim 2ms early on longer spans so scheduler wake jitter finishes right on the beat.
            let nextBoundaryMs = ((remMs - 1) / 1000) * 1000
            let deltaToBoundaryMs = remMs - nextBoundaryMs
            let rawSleepMs: Int64 = deltaToBoundaryMs > 6 ? (deltaToBoundaryMs - 2) : max(1, deltaToBoundaryMs)
            let clampedSleepMs = UInt64(max(1, min(1_000, rawSleepMs)))
            do {
                try await Task.sleep(nanoseconds: clampedSleepMs * 1_000_000)
            } catch {
                return false
            }
        }

        return false
    }
}
