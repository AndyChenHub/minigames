import Foundation

public struct ClockSyncState: Sendable, Equatable {
    /// Offset in milliseconds such that: `hostTimeMs ≈ localTimeMs + offsetMs`.
    public let offsetMs: Double
    /// Best (minimum) observed round-trip time in milliseconds within the active window.
    public let bestRttMs: Int
    /// Most recent valid round-trip time in milliseconds.
    public let latestRttMs: Int
    public let sampleCount: Int

    public var isSynced: Bool { sampleCount > 0 }
    /// Indicates at least 3 clean round-trip probes have converged on the link baseline.
    public var isLocked: Bool { sampleCount >= 3 }

    public init(
        offsetMs: Double,
        bestRttMs: Int,
        latestRttMs: Int,
        sampleCount: Int
    ) {
        self.offsetMs = offsetMs
        self.bestRttMs = bestRttMs
        self.latestRttMs = latestRttMs
        self.sampleCount = sampleCount
    }

    public static let unsynced = ClockSyncState(
        offsetMs: 0,
        bestRttMs: 0,
        latestRttMs: 0,
        sampleCount: 0
    )
}

/// NTP-inspired minimum-RTT monotonic clock synchronizer.
/// Rejects corrupt negative-transit probes, duplicate/unsolicited sequence replies,
/// and transient wireless jitter spikes while taking the median offset of the lowest-RTT cluster.
public actor ClockSynchronizer {
    private struct Sample: Sendable {
        let offsetMs: Double
        let rttMs: Int
    }

    private static let maxValidClientSpanMs: Int64 = 1_500
    private static let pendingPingTTLMs: Int64 = 2_000
    private static let consecutiveHighRttShiftThreshold = 4

    private let maxSamples: Int
    private var samples: [Sample] = []
    private var pendingPings: [UInt32: Int64] = [:]
    private var consecutiveHighRttCount: Int = 0
    private var currentState: ClockSyncState = .unsynced

    public init(maxSamples: Int = 12) {
        self.maxSamples = max(1, maxSamples)
    }

    public func reset() {
        samples.removeAll()
        pendingPings.removeAll()
        consecutiveHighRttCount = 0
        currentState = .unsynced
    }

    /// Registers an outbound clock ping so stale, duplicated, or unsolicited pongs are discarded.
    public func registerOutgoingPing(seq: UInt32, sentMs: Int64) {
        pendingPings = pendingPings.filter { _, timestamp in
            let (age, overflow) = sentMs.subtractingReportingOverflow(timestamp)
            return !overflow && age >= 0 && age <= Self.pendingPingTTLMs
        }
        pendingPings[seq] = sentMs
    }

    /// Validates `seq` and `clientSendMs` against registered outbound pings before recording the sample.
    /// Returns `nil` when the reply is stale, duplicated, unsolicited, or has corrupt transit timestamps.
    @discardableResult
    public func recordSample(
        seq: UInt32,
        clientSendMs t0: Int64,
        hostRecvMs t1: Int64,
        hostSendMs t2: Int64,
        clientRecvMs t3: Int64
    ) -> ClockSyncState? {
        guard let expectedSendMs = pendingPings.removeValue(forKey: seq),
              expectedSendMs == t0 else {
            return nil
        }
        return ingestSample(clientSendMs: t0, hostRecvMs: t1, hostSendMs: t2, clientRecvMs: t3)
    }

    /// Records an NTP 4-timestamp exchange:
    /// - t0: clientSendMs (local clock)
    /// - t1: hostRecvMs   (host clock)
    /// - t2: hostSendMs   (host clock)
    /// - t3: clientRecvMs (local clock)
    /// Corrupt negative-transit or excessively stale samples are rejected without altering the locked offset.
    @discardableResult
    public func recordSample(
        clientSendMs t0: Int64,
        hostRecvMs t1: Int64,
        hostSendMs t2: Int64,
        clientRecvMs t3: Int64
    ) -> ClockSyncState {
        ingestSample(clientSendMs: t0, hostRecvMs: t1, hostSendMs: t2, clientRecvMs: t3) ?? currentState
    }

    public func state() -> ClockSyncState {
        currentState
    }

    /// Converts a local monotonic timestamp to the estimated host monotonic timestamp.
    public func toHostTimeMs(_ localMs: Int64) -> Int64 {
        localMs &+ Int64(currentState.offsetMs.rounded())
    }

    /// Converts a host monotonic timestamp to the local monotonic clock.
    public func toLocalTimeMs(_ hostMs: Int64) -> Int64 {
        hostMs &- Int64(currentState.offsetMs.rounded())
    }

    /// Safe conversion for scheduled match/round start timestamps:
    /// - If clock sync has not completed yet (`!isSynced`), falls back immediately to
    ///   `nowMs + clampedLeadIn` instead of comparing two unrelated device uptime clocks.
    /// - If synced, converts via the measured offset and rejects impossible skew anomalies.
    public func safeLocalStartMs(
        hostStartUptimeMs: Int64,
        leadInMs: Int,
        nowMs: Int64 = MonotonicClock.nowMs()
    ) -> Int64 {
        let clampedLeadIn = Int64(max(0, min(5_000, leadInMs)))
        guard currentState.isSynced else {
            return nowMs + clampedLeadIn
        }
        let offsetRounded = Int64(currentState.offsetMs.rounded())
        let (converted, convertOverflow) = hostStartUptimeMs.subtractingReportingOverflow(offsetRounded)
        guard !convertOverflow else {
            return nowMs + clampedLeadIn
        }
        let (delta, deltaOverflow) = converted.subtractingReportingOverflow(nowMs)
        guard !deltaOverflow else {
            return nowMs + clampedLeadIn
        }
        let maxFutureDelta: Int64 = currentState.isLocked
            ? max(clampedLeadIn + 400, 1_000)
            : max(3_500, clampedLeadIn + 2_000)
        if delta < -1_500 || delta > maxFutureDelta {
            return nowMs + clampedLeadIn
        }
        return converted
    }

    // MARK: - Private Sample Filtering

    private func ingestSample(
        clientSendMs t0: Int64,
        hostRecvMs t1: Int64,
        hostSendMs t2: Int64,
        clientRecvMs t3: Int64
    ) -> ClockSyncState? {
        let (clientSpan, clientOverflow) = t3.subtractingReportingOverflow(t0)
        let (hostSpan, hostOverflow) = t2.subtractingReportingOverflow(t1)
        // Permit -1ms solely for integer millisecond rounding across ultra-fast loopback exchanges.
        guard !clientOverflow, !hostOverflow,
              clientSpan >= -1, hostSpan >= -1,
              clientSpan <= Self.maxValidClientSpanMs else {
            return nil
        }

        let (rawTransit, transitOverflow) = clientSpan.subtractingReportingOverflow(hostSpan)
        guard !transitOverflow, rawTransit >= -1 else {
            return nil
        }

        let rttMs = Int(min(Int64(Int.max), max(0, rawTransit)))

        let leg1 = Self.safeDeltaDouble(t1, t0)
        let leg2 = Self.safeDeltaDouble(t2, t3)
        let offsetMs = (leg1 + leg2) / 2.0

        // Once locked, discard transient RTT spikes instead of evicting clean low-RTT anchors.
        // Accept a new baseline only after repeated elevated probes (e.g. AWDL Wi-Fi -> Bluetooth switch).
        if samples.count >= 3 {
            let spikeCeiling = max(120, currentState.bestRttMs * 4)
            if rttMs > spikeCeiling {
                consecutiveHighRttCount += 1
                if consecutiveHighRttCount < Self.consecutiveHighRttShiftThreshold {
                    currentState = ClockSyncState(
                        offsetMs: currentState.offsetMs,
                        bestRttMs: currentState.bestRttMs,
                        latestRttMs: rttMs,
                        sampleCount: samples.count
                    )
                    return currentState
                }
                samples.removeAll()
                consecutiveHighRttCount = 0
            } else {
                consecutiveHighRttCount = 0
            }
        }

        samples.append(Sample(offsetMs: offsetMs, rttMs: rttMs))
        if samples.count > maxSamples {
            samples.removeFirst(samples.count - maxSamples)
        }

        let bestRtt = samples.map(\.rttMs).min() ?? rttMs
        let clusterBand = bestRtt + max(2, bestRtt / 5)
        let clusterOffsets = samples
            .filter { $0.rttMs <= clusterBand }
            .map(\.offsetMs)
            .sorted()

        let selectedOffset = Self.median(ofSorted: clusterOffsets) ?? offsetMs
        currentState = ClockSyncState(
            offsetMs: selectedOffset,
            bestRttMs: bestRtt,
            latestRttMs: rttMs,
            sampleCount: samples.count
        )
        return currentState
    }

    private static func safeDeltaDouble(_ lhs: Int64, _ rhs: Int64) -> Double {
        let (diff, overflow) = lhs.subtractingReportingOverflow(rhs)
        return overflow ? (Double(lhs) - Double(rhs)) : Double(diff)
    }

    private static func median(ofSorted values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let mid = values.count / 2
        if values.count % 2 == 1 {
            return values[mid]
        }
        return (values[mid - 1] + values[mid]) / 2.0
    }
}
