import Foundation
import SwiftUI

public enum TimberGameMode: Equatable, Sendable {
    case soloSprint
    case multiplayerHost
    case multiplayerClient
}

public enum TimberPhase: Equatable, Sendable {
    case readyLeadIn
    case playing
    case finished
}

public struct FlyingLogEffect: Identifiable, Equatable {
    public let id = UUID()
    public let segment: TreeSegment
    public let flyDirection: Double // -1.0 flies left, +1.0 flies right
    public let createdAt: Double
}

public struct TimberPopupEffect: Identifiable, Equatable {
    public let id = UUID()
    public let text: String
    public let isPenalty: Bool
    public let side: TreeSide
    public let createdAt: Double
}

/// Coordinates Solo 30s Endless Tree Chop Blitz and synchronized P2P Multiplayer Timber! Races.
@MainActor
public final class TimberViewModel: ObservableObject {
    @Published public private(set) var mode: TimberGameMode = .soloSprint
    @Published public private(set) var phase: TimberPhase = .readyLeadIn
    @Published public private(set) var countdownNumber: Int = 3
    @Published public private(set) var showGoFlash: Bool = false
    @Published public private(set) var engine: TimberTreeEngine = TimberTreeEngine(seed: 1)
    @Published public private(set) var remainingSeconds: Double = 30.0
    @Published public private(set) var maxDurationSeconds: Double = 30.0
    @Published public private(set) var targetChops: Int = 60
    @Published public private(set) var standings: [TimberPlayerProgress] = []
    @Published public private(set) var isPenalized: Bool = false
    @Published public private(set) var penaltyEndsAtMonotonic: Double = 0.0
    @Published public private(set) var lastPenaltyAtMonotonic: Double = 0.0
    @Published public private(set) var lastSwingAtMonotonic: Double = 0.0
    @Published public private(set) var lastChopAtMonotonic: Double = 0.0
    @Published public private(set) var lastSideSwitchAtMonotonic: Double = 0.0
    @Published public private(set) var previousLumberjackSide: TreeSide = .left
    @Published public private(set) var flyingLogs: [FlyingLogEffect] = []
    @Published public private(set) var popups: [TimberPopupEffect] = []
    @Published public private(set) var shakeTrigger: Int = 0
    @Published public private(set) var disconnectBanner: String?

    // Persisted Solo personal records
    @Published public private(set) var soloBestChops: Int
    @Published public private(set) var soloHighScore: Int
    @Published public private(set) var soloBestStreak: Int

    public let localPlayerId: String
    public let p2pSession: P2PMultiplayerSession

    private let arbiter = TimberRaceArbiter()
    private var currentEpoch: UInt64 = 0
    private var matchConfig: TimberMatchConfig = .standard
    private var raceLocalStartSeconds: Double = 0.0
    private var lastCountdownTickSecond: Int = -1
    private var lastProgressBroadcastAt: Double = 0.0
    private var hasReportedFinish: Bool = false

    private var clockTickTask: Task<Void, Never>?
    private var leadInTask: Task<Void, Never>?
    private var penaltyTask: Task<Void, Never>?
    private var goFlashTask: Task<Void, Never>?

    public init(p2pSession: P2PMultiplayerSession) {
        self.p2pSession = p2pSession
        self.localPlayerId = p2pSession.localPlayerId
        self.soloBestChops = UserDefaults.standard.integer(forKey: "timber.soloBestChops")
        self.soloHighScore = UserDefaults.standard.integer(forKey: "timber.soloHighScore")
        self.soloBestStreak = UserDefaults.standard.integer(forKey: "timber.soloBestStreak")
    }

    public var isHost: Bool {
        mode == .multiplayerHost
    }

    public var localCharacter: PlayableCharacter {
        p2pSession.localCharacter
    }

    public var localProgress: TimberPlayerProgress? {
        standings.first(where: { $0.playerId == localPlayerId })
    }

    public var chopsPerSecond: Double {
        let elapsed = max(0.5, maxDurationSeconds - remainingSeconds)
        return Double(engine.chops) / elapsed
    }

    // MARK: - Start Solo Blitz

    public func startSoloSprint(config: TimberMatchConfig = .standard, leadInMs: Int = 3_000) {
        stopAllTasks()
        mode = .soloSprint
        matchConfig = config
        currentEpoch &+= 1
        disconnectBanner = nil
        hasReportedFinish = false

        let seed = UInt64.random(in: 1...UInt64.max)
        engine = TimberTreeEngine(seed: seed)
        flyingLogs.removeAll()
        popups.removeAll()
        isPenalized = false
        penaltyEndsAtMonotonic = 0
        lastPenaltyAtMonotonic = 0
        lastSwingAtMonotonic = 0
        lastChopAtMonotonic = 0
        lastSideSwitchAtMonotonic = 0
        previousLumberjackSide = engine.lumberjackSide
        lastCountdownTickSecond = -1

        maxDurationSeconds = config.durationSeconds
        remainingSeconds = config.durationSeconds
        targetChops = config.targetChops
        updateSoloStandings()

        ArcadeFeedback.shared.prepareHaptics()
        let localStartMs = MonotonicClock.nowMs() + Int64(max(0, leadInMs))
        startCountdownAndBegin(localStartMs: localStartMs)
    }

    // MARK: - Start Multiplayer (Host)

    public func startMultiplayerAsHost(leadInMs: Int = 3_000, seed: UInt64? = nil) {
        stopAllTasks()
        mode = .multiplayerHost
        phase = .readyLeadIn
        matchConfig = p2pSession.timberConfig
        currentEpoch = UInt64(Date().timeIntervalSince1970 * 1000) ^ UInt64.random(in: 1...UInt64.max)
        disconnectBanner = nil
        hasReportedFinish = false

        p2pSession.markMatchPhase(true)
        bindMultiplayerCallbacks()

        let matchSeed = seed ?? UInt64.random(in: 1...UInt64.max)
        let hostStartMs = MonotonicClock.nowMs() + Int64(leadInMs)
        let roster = p2pSession.players
        let epochCopy = currentEpoch
        let configCopy = matchConfig

        Task { [weak self] in
            guard let self else { return }
            await self.arbiter.setFinishedHandler { [weak self] finishedEpoch, finalStandings in
                await MainActor.run {
                    self?.hostDidFinishRace(epoch: finishedEpoch, finalStandings: finalStandings)
                }
            }
            let initial = await self.arbiter.startRace(
                epoch: epochCopy,
                config: configCopy,
                hostStartUptimeMs: hostStartMs,
                players: roster,
                enableAutoTimeout: true
            )
            let payload = TimberMatchStartPayload(
                epoch: epochCopy,
                config: configCopy,
                treeSeed: matchSeed,
                hostStartUptimeMs: hostStartMs,
                leadInMs: leadInMs,
                standings: initial
            )
            self.p2pSession.broadcast(.timberMatchStarted(payload: payload), reliable: true)
            self.applySynchronizedRaceStart(payload, localStartMs: hostStartMs)
        }
    }

    // MARK: - Attach Multiplayer (Client)

    public func attachAsMultiplayerClient(_ payload: TimberMatchStartPayload) {
        stopAllTasks()
        mode = .multiplayerClient
        phase = .readyLeadIn
        currentEpoch = payload.epoch
        matchConfig = payload.config
        disconnectBanner = nil
        hasReportedFinish = false
        bindMultiplayerCallbacks()
        ArcadeFeedback.shared.prepareHaptics()

        Task { [weak self] in
            guard let self else { return }
            let localStartMs = await self.p2pSession.clockSync.safeLocalStartMs(
                hostStartUptimeMs: payload.hostStartUptimeMs,
                leadInMs: payload.leadInMs
            )
            self.applySynchronizedRaceStart(payload, localStartMs: localStartMs)
        }
    }

    public func bindMultiplayerCallbacks() {
        p2pSession.onTimberProgressReceived = { [weak self] update, senderPlayerId in
            self?.hostReceiveProgress(update, senderPlayerId: senderPlayerId)
        }
        p2pSession.onTimberStandingsSync = { [weak self] epoch, synced in
            guard let self, epoch == self.currentEpoch else { return }
            self.standings = synced
        }
        p2pSession.onTimberMatchFinished = { [weak self] epoch, finalStandings in
            guard let self, epoch == self.currentEpoch else { return }
            self.finishMultiplayerRace(finalStandings: finalStandings)
        }
        p2pSession.onPlayerDisconnectedDuringMatch = { [weak self] playerId in
            guard let self else { return }
            Task { await self.arbiter.removePlayer(playerId: playerId) }
        }
        p2pSession.onHostDisconnected = { [weak self] in
            self?.disconnectBanner = "Host left the game."
            self?.stopAllTasks()
        }
    }

    public func leaveMatch() {
        stopAllTasks()
        Task { await arbiter.stop() }
        if mode == .multiplayerHost {
            p2pSession.broadcast(.returnToLobby(epoch: currentEpoch), reliable: true)
            p2pSession.markMatchPhase(false)
        } else if mode == .multiplayerClient {
            p2pSession.disconnect()
        }
    }

    // MARK: - Zero-Latency Chop Input

    public func handleChopTap(side: TreeSide) {
        guard case .playing = phase else { return }

        let now = MonotonicClock.nowSeconds()
        if isPenalized && now < penaltyEndsAtMonotonic {
            return
        }
        if isPenalized && now >= penaltyEndsAtMonotonic {
            isPenalized = false
        }

        let oldSide = engine.lumberjackSide
        let outcome = engine.attemptChop(on: side)
        if oldSide != side {
            previousLumberjackSide = oldSide
            lastSideSwitchAtMonotonic = now
        }
        switch outcome {
        case .chopped(let removed, let chopSide, let points, let totalChops, let streak):
            lastSwingAtMonotonic = now
            lastChopAtMonotonic = now
            ArcadeFeedback.shared.playWoodChop()

            // Launch chopped log flying away from the axe!
            let flyDir: Double = (chopSide == .left) ? 1.0 : -1.0
            flyingLogs.append(FlyingLogEffect(segment: removed, flyDirection: flyDir, createdAt: now))
            flyingLogs.removeAll { now - $0.createdAt > 0.65 }

            if streak > 0 && streak % 10 == 0 {
                popups.append(TimberPopupEffect(text: "🔥 \(streak) COMBO!", isPenalty: false, side: chopSide, createdAt: now))
            } else {
                popups.append(TimberPopupEffect(text: "+\(points)", isPenalty: false, side: chopSide, createdAt: now))
            }
            popups.removeAll { now - $0.createdAt > 0.7 }

            if mode == .soloSprint {
                updateSoloStandings()
            } else {
                let reachedTarget = (totalChops >= targetChops)
                if reachedTarget && !hasReportedFinish {
                    hasReportedFinish = true
                    let elapsedMs = Int(max(0, (now - raceLocalStartSeconds) * 1000.0).rounded())
                    sendMultiplayerProgress(finishedElapsedMs: elapsedMs, force: true)
                } else {
                    sendMultiplayerProgress(finishedElapsedMs: nil, force: false)
                }
            }

        case .penalized(let attemptedSide, let penaltySeconds, _):
            isPenalized = true
            lastPenaltyAtMonotonic = now
            penaltyEndsAtMonotonic = now + penaltySeconds
            shakeTrigger += 1
            ArcadeFeedback.shared.playWrong()

            popups.append(
                TimberPopupEffect(
                    text: "BONK! 0.5s",
                    isPenalty: true,
                    side: attemptedSide,
                    createdAt: now
                )
            )
            popups.removeAll { now - $0.createdAt > 0.85 }

            penaltyTask?.cancel()
            let waitNs = UInt64((penaltySeconds * 1_000_000_000.0).rounded())
            penaltyTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: waitNs)
                guard !Task.isCancelled else { return }
                self?.isPenalized = false
            }

            if mode == .soloSprint {
                updateSoloStandings()
            } else {
                sendMultiplayerProgress(finishedElapsedMs: nil, force: true)
            }
        }
    }

    // MARK: - Private Clock & Sync Helpers

    private func applySynchronizedRaceStart(_ payload: TimberMatchStartPayload, localStartMs: Int64) {
        engine = TimberTreeEngine(seed: payload.treeSeed)
        standings = payload.standings
        targetChops = payload.config.targetChops
        maxDurationSeconds = payload.config.durationSeconds
        remainingSeconds = payload.config.durationSeconds
        flyingLogs.removeAll()
        popups.removeAll()
        isPenalized = false
        penaltyEndsAtMonotonic = 0
        lastPenaltyAtMonotonic = 0
        lastChopAtMonotonic = 0
        lastSideSwitchAtMonotonic = 0
        previousLumberjackSide = engine.lumberjackSide
        lastCountdownTickSecond = -1
        raceLocalStartSeconds = Double(localStartMs) / 1000.0
        startCountdownAndBegin(localStartMs: localStartMs)
    }

    private func startCountdownAndBegin(localStartMs: Int64) {
        let initialWaitMs = max(0, min(4_500, localStartMs - MonotonicClock.nowMs()))
        showGoFlash = false
        if initialWaitMs == 0 {
            countdownNumber = 0
            raceLocalStartSeconds = MonotonicClock.nowSeconds()
            phase = .playing
            ArcadeFeedback.shared.playRoundStart()
            startClockLoop()
            return
        }

        phase = .readyLeadIn
        countdownNumber = max(1, min(3, Int(ceil(Double(initialWaitMs) / 1000.0))))
        let targetStartMs = MonotonicClock.nowMs() + initialWaitMs
        leadInTask?.cancel()
        leadInTask = Task { [weak self] in
            var lastSpoken = -1
            while !Task.isCancelled {
                let remMs = targetStartMs - MonotonicClock.nowMs()
                if remMs <= 0 { break }
                let sec = max(1, min(3, Int(ceil(Double(remMs) / 1000.0))))
                if sec != lastSpoken {
                    lastSpoken = sec
                    self?.countdownNumber = sec
                    if remMs > 250 { ArcadeFeedback.shared.playTick() }
                }
                let stepMs = min(remMs, 50)
                try? await Task.sleep(nanoseconds: UInt64(stepMs) * 1_000_000)
            }
            guard !Task.isCancelled, let self else { return }
            self.countdownNumber = 0
            self.raceLocalStartSeconds = MonotonicClock.nowSeconds()
            self.phase = .playing
            self.triggerGoFlash()
            ArcadeFeedback.shared.playRoundStart()
            self.startClockLoop()
        }
    }

    private func triggerGoFlash() {
        showGoFlash = true
        goFlashTask?.cancel()
        goFlashTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 480_000_000)
            guard !Task.isCancelled else { return }
            self?.showGoFlash = false
        }
    }

    private func startClockLoop() {
        clockTickTask?.cancel()
        let sleepNs: UInt64 = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")
            ? 1_000_000_000
            : 33_000_000
        clockTickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: sleepNs)
                guard !Task.isCancelled, let self else { return }
                guard case .playing = self.phase else { return }

                let elapsed = max(0.0, MonotonicClock.nowSeconds() - self.raceLocalStartSeconds)
                self.remainingSeconds = max(0.0, self.maxDurationSeconds - elapsed)

                let wholeSec = Int(ceil(self.remainingSeconds))
                if wholeSec <= 5 && wholeSec >= 1 && wholeSec != self.lastCountdownTickSecond {
                    self.lastCountdownTickSecond = wholeSec
                    ArcadeFeedback.shared.playTick()
                }

                if self.remainingSeconds <= 0.001 {
                    if self.mode == .soloSprint {
                        self.finishSoloSprint()
                    }
                    return
                }
            }
        }
    }

    private func sendMultiplayerProgress(finishedElapsedMs: Int?, force: Bool) {
        let now = MonotonicClock.nowSeconds()
        // Keep network traffic ultra-lean (~15Hz max) while sending finishes immediately
        if !force && (now - lastProgressBroadcastAt) < 0.065 {
            return
        }
        lastProgressBroadcastAt = now

        let payload = TimberProgressPayload(
            epoch: currentEpoch,
            playerId: localPlayerId,
            chops: engine.chops,
            score: engine.score,
            currentStreak: engine.currentStreak,
            bestStreak: engine.bestStreak,
            penalties: engine.penalties,
            finishedElapsedMs: finishedElapsedMs
        )

        if mode == .multiplayerHost {
            hostMergeProgress(payload)
        } else {
            p2pSession.sendToHost(.timberProgress(update: payload), reliable: true)
        }
    }

    private func hostReceiveProgress(_ update: TimberProgressPayload, senderPlayerId: String) {
        guard mode == .multiplayerHost else { return }
        let verified = TimberProgressPayload(
            epoch: update.epoch,
            playerId: senderPlayerId,
            chops: update.chops,
            score: update.score,
            currentStreak: update.currentStreak,
            bestStreak: update.bestStreak,
            penalties: update.penalties,
            finishedElapsedMs: update.finishedElapsedMs
        )
        hostMergeProgress(verified)
    }

    private func hostMergeProgress(_ update: TimberProgressPayload) {
        Task { [weak self] in
            guard let self else { return }
            let result = await self.arbiter.submitProgress(update)
            self.standings = result.standings
            if !result.didTriggerFinish {
                self.p2pSession.broadcast(
                    .timberStandingsSync(epoch: self.currentEpoch, standings: result.standings),
                    reliable: true
                )
            }
        }
    }

    private func hostDidFinishRace(epoch: UInt64, finalStandings: [TimberPlayerProgress]) {
        guard mode == .multiplayerHost, epoch == currentEpoch else { return }
        p2pSession.broadcast(
            .timberMatchFinished(epoch: epoch, finalStandings: finalStandings),
            reliable: true
        )
        finishMultiplayerRace(finalStandings: finalStandings)
    }

    private func finishMultiplayerRace(finalStandings: [TimberPlayerProgress]) {
        stopAllTasks()
        standings = finalStandings
        phase = .finished
        if finalStandings.first?.playerId == localPlayerId {
            ArcadeFeedback.shared.playVictory()
        } else {
            ArcadeFeedback.shared.playRoundStart()
        }
    }

    private func finishSoloSprint() {
        stopAllTasks()
        updateSoloStandings()

        if engine.chops > soloBestChops {
            soloBestChops = engine.chops
            UserDefaults.standard.set(soloBestChops, forKey: "timber.soloBestChops")
        }
        if engine.score > soloHighScore {
            soloHighScore = engine.score
            UserDefaults.standard.set(soloHighScore, forKey: "timber.soloHighScore")
        }
        if engine.bestStreak > soloBestStreak {
            soloBestStreak = engine.bestStreak
            UserDefaults.standard.set(soloBestStreak, forKey: "timber.soloBestStreak")
        }

        ArcadeFeedback.shared.playVictory()
        phase = .finished
    }

    private func updateSoloStandings() {
        standings = [
            TimberPlayerProgress(
                playerId: localPlayerId,
                displayName: p2pSession.localDisplayName,
                badgeEmoji: p2pSession.localBadgeEmoji,
                chops: engine.chops,
                score: engine.score,
                currentStreak: engine.currentStreak,
                bestStreak: engine.bestStreak,
                penalties: engine.penalties,
                finishedElapsedMs: nil
            )
        ]
    }

    private func stopAllTasks() {
        clockTickTask?.cancel()
        clockTickTask = nil
        leadInTask?.cancel()
        leadInTask = nil
        penaltyTask?.cancel()
        penaltyTask = nil
        goFlashTask?.cancel()
        goFlashTask = nil
        showGoFlash = false
        isPenalized = false
    }
}
