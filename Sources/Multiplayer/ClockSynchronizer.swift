import Foundation

public struct ClockSyncState: Sendable, Equatable {
    /// Offset in milliseconds such that: `hostTimeMs ≈ localTimeMs + offsetMs`.
    public let offsetMs: Double
    /// Best (minimum) observed round-trip time in milliseconds.
    public let bestRttMs: Int
    /// Most recent round-trip time in milliseconds.
    public let latestRttMs: Int
    public let sampleCount: Int

    public var isSynced: Bool { sampleCount > 0 }

    public static let unsynced = ClockSyncState(
        offsetMs: 0,
        bestRttMs: 0,
        latestRttMs: 0,
        sampleCount: 0
    )
}

/// NTP-inspired minimum-RTT monotonic clock synchronizer.
/// Uses the lowest-RTT sample in a sliding window to minimize wireless jitter asymmetry.
public actor ClockSynchronizer {
    private struct Sample: Sendable {
        let offsetMs: Double
        let rttMs: Int
    }

    private let maxSamples: Int
    private var samples: [Sample] = []
    private var currentState: ClockSyncState = .unsynced

    public init(maxSamples: Int = 8) {
        self.maxSamples = max(1, maxSamples)
    }

    public func reset() {
        samples.removeAll()
        currentState = .unsynced
    }

    /// Records an NTP 4-timestamp exchange:
    /// - t0: clientSendMs (local clock)
    /// - t1: hostRecvMs   (host clock)
    /// - t2: hostSendMs   (host clock)
    /// - t3: clientRecvMs (local clock)
    @discardableResult
    public func recordSample(
        clientSendMs t0: Int64,
        hostRecvMs t1: Int64,
        hostSendMs t2: Int64,
        clientRecvMs t3: Int64
    ) -> ClockSyncState {
        let totalTransit = max(0, (t3 - t0) - (t2 - t1))
        let rttMs = Int(min(Int64(Int.max), totalTransit))
        // Classic NTP offset formula: ((t1 - t0) + (t2 - t3)) / 2
        let offsetMs = (Double(t1 - t0) + Double(t2 - t3)) / 2.0

        samples.append(Sample(offsetMs: offsetMs, rttMs: rttMs))
        if samples.count > maxSamples {
            samples.removeFirst(samples.count - maxSamples)
        }

        // Min-RTT sample has the tightest bound on path asymmetry
        let bestSample = samples.min(by: { $0.rttMs < $1.rttMs }) ?? Sample(offsetMs: offsetMs, rttMs: rttMs)

        // Average all samples within 2ms of best RTT for smooth sub-millisecond stability
        let nearBest = samples.filter { $0.rttMs <= bestSample.rttMs + 2 }
        let smoothedOffset = nearBest.reduce(0.0) { $0 + $1.offsetMs } / Double(max(1, nearBest.count))

        currentState = ClockSyncState(
            offsetMs: smoothedOffset,
            bestRttMs: bestSample.rttMs,
            latestRttMs: rttMs,
            sampleCount: samples.count
        )
        return currentState
    }

    public func state() -> ClockSyncState {
        currentState
    }

    /// Converts a local monotonic timestamp to the estimated host monotonic timestamp.
    public func toHostTimeMs(_ localMs: Int64) -> Int64 {
        localMs + Int64(currentState.offsetMs.rounded())
    }

    /// Converts a host monotonic timestamp to the local monotonic clock.
    public func toLocalTimeMs(_ hostMs: Int64) -> Int64 {
        hostMs - Int64(currentState.offsetMs.rounded())
    }

    /// Safe conversion for scheduled match/round start timestamps:
    /// - If NTP clock sync has not completed yet (`!isSynced`), falls back immediately to
    ///   `nowMs + leadInMs` instead of blindly comparing two unrelated device `systemUptime` clocks
    ///   (which can differ by hours or days!).
    /// - If synced, converts via the measured offset and clamps out any impossible skew anomaly.
    public func safeLocalStartMs(
        hostStartUptimeMs: Int64,
        leadInMs: Int,
        nowMs: Int64 = MonotonicClock.nowMs()
    ) -> Int64 {
        let clampedLeadIn = Int64(max(0, min(5_000, leadInMs)))
        guard currentState.isSynced else {
            return nowMs + clampedLeadIn
        }
        let converted = hostStartUptimeMs - Int64(currentState.offsetMs.rounded())
        let delta = converted - nowMs
        if delta < -1_500 || delta > max(3_500, clampedLeadIn + 2_000) {
            return nowMs + clampedLeadIn
        }
        return converted
    }
}
