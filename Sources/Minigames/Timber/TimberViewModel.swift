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
    public let isComboMilestone: Bool
    public let side: TreeSide
    public let createdAt: Double

    public init(
        text: String,
        isPenalty: Bool,
        isComboMilestone: Bool = false,
        side: TreeSide,
        createdAt: Double
    ) {
        self.text = text
        self.isPenalty = isPenalty
        self.isComboMilestone = isComboMilestone
        self.side = side
        self.createdAt = createdAt
    }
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
    @Published public private(set) var usesLives: Bool = false
    @Published public private(set) var maxLives: Int = 0
    @Published public private(set) var remainingLives: Int = 0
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

    private let arbiter = TimberRaceArbiter(fairnessWindowMs: 60)
    private var currentEpoch: UInt64 = 0
    private var matchConfig: TimberMatchConfig = .standard
    private var raceLocalStartSeconds: Double = 0.0
    private var soloFinishedElapsedSeconds: Double? = nil
    private var lastCountdownTickSecond: Int = -1
    private var lastLeadInSpokenSecond: Int = -1
    private var lastProgressBroadcastAt: Double = -10.0
    private var progressPacketSeq: UInt32 = 0
    private var hasReportedFinish: Bool = false
    private var hasBoundMultiplayerCallbacks: Bool = false
    private var playerCharacters: [String: PlayableCharacter] = [:]

    // Host dirty-flag coalescer state (60ms cadence on `.unreliable` + 1 Hz heartbeat)
    private var hostStandingsDirty: Bool = false
    private var lastHostBroadcastAt: Double = -10.0
    private let hostCoalesceInterval: Double = 0.060

    // Solo-only pause tracking (scene lifecycle & exit confirmation dialog)
    private var isPausedForScene: Bool = false
    private var isPausedForExitDialog: Bool = false
    private var soloPauseStartedAt: Double?
    private var pausedLeadInRemainingMs: Int?
    private var activeLeadInTotalMs: Int = 3_000

    private var startTask: Task<Void, Never>?
    private var clockTickTask: Task<Void, Never>?
    private var leadInTask: Task<Void, Never>?
    private var penaltyTask: Task<Void, Never>?
    private var goFlashTask: Task<Void, Never>?
    private var clientThrottleFlushTask: Task<Void, Never>?
    private var hostCoalesceTask: Task<Void, Never>?
    private var hostHeartbeatTask: Task<Void, Never>?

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

    public var activeConfig: TimberMatchConfig {
        matchConfig
    }

    public var localCharacter: PlayableCharacter {
        p2pSession.localCharacter
    }

    public var isSoloPaused: Bool {
        mode == .soloSprint && (isPausedForScene || isPausedForExitDialog)
    }

    public var localProgress: TimberPlayerProgress? {
        standings.first(where: { $0.playerId == localPlayerId })
    }

    public var chopsPerSecond: Double {
        let elapsed: Double
        if usesLives {
            let liveElapsed = soloFinishedElapsedSeconds ?? max(0.0, MonotonicClock.nowSeconds() - raceLocalStartSeconds)
            elapsed = max(0.5, liveElapsed)
        } else {
            elapsed = max(0.5, maxDurationSeconds - remainingSeconds)
        }
        return Double(engine.chops) / elapsed
    }

    public func character(for playerId: String, fallbackIndex: Int) -> PlayableCharacter {
        if let cached = playerCharacters[playerId] {
            return cached
        }
        if let profile = p2pSession.players.first(where: { $0.id == playerId }) {
            return profile.character
        }
        if playerId == localPlayerId {
            return localCharacter
        }
        let all = PlayableCharacter.allCases
        return all[abs(fallbackIndex) % all.count]
    }

    // MARK: - Start Solo Blitz

    public func startSoloSprint(config: TimberMatchConfig = .standard, leadInMs: Int = 3_000) {
        stopAllTasks()
        clearMultiplayerCallbacksIfBound()
        resetPauseState()
        mode = .soloSprint
        matchConfig = config
        currentEpoch &+= 1
        disconnectBanner = nil
        hasReportedFinish = false
        progressPacketSeq = 0
        lastProgressBroadcastAt = -10.0
        hostStandingsDirty = false
        lastHostBroadcastAt = -10.0
        playerCharacters = [localPlayerId: localCharacter]

        let seed = UInt64.random(in: 1...UInt64.max)
        engine = TimberTreeEngine(seed: seed, difficulty: config.difficulty)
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

        usesLives = config.useLivesMode
        maxLives = config.useLivesMode ? config.livesCount : 0
        remainingLives = maxLives
        soloFinishedElapsedSeconds = nil
        maxDurationSeconds = config.durationSeconds
        remainingSeconds = config.durationSeconds
        targetChops = config.targetChops
        applyLocalProgressImmediately()

        ArcadeFeedback.shared.prepareHaptics()
        let clampedLead = max(0, leadInMs)
        let localStartMs = MonotonicClock.nowMs() + Int64(clampedLead)
        startCountdownAndBegin(localStartMs: localStartMs, totalLeadInMs: clampedLead)
    }

    // MARK: - Start Multiplayer (Host)

    public func startMultiplayerAsHost(leadInMs: Int = 3_000, seed: UInt64? = nil) {
        stopAllTasks()
        resetPauseState()
        mode = .multiplayerHost
        phase = .readyLeadIn
        matchConfig = p2pSession.timberConfig
        usesLives = false
        maxLives = 0
        remainingLives = 0
        currentEpoch = UInt64(Date().timeIntervalSince1970 * 1000) ^ UInt64.random(in: 1...UInt64.max)
        disconnectBanner = nil
        hasReportedFinish = false
        progressPacketSeq = 0
        lastProgressBroadcastAt = -10.0
        hostStandingsDirty = false
        lastHostBroadcastAt = -10.0

        p2pSession.markMatchPhase(true)
        bindMultiplayerCallbacks()
        snapshotRosterCharacters()
        ArcadeFeedback.shared.prepareHaptics()

        let matchSeed = seed ?? UInt64.random(in: 1...UInt64.max)
        let clampedLead = max(0, leadInMs)
        let hostStartMs = MonotonicClock.nowMs() + Int64(clampedLead)
        let roster = p2pSession.players.isEmpty ? [p2pSession.localProfile] : p2pSession.players
        maxDurationSeconds = matchConfig.durationSeconds
        remainingSeconds = matchConfig.durationSeconds
        targetChops = matchConfig.targetChops
        countdownNumber = clampedLead > 0 ? max(1, min(3, Int(ceil(Double(clampedLead) / 1000.0)))) : 0
        let epochCopy = currentEpoch
        let configCopy = matchConfig

        startTask = Task { [weak self] in
            guard let self else { return }
            await self.arbiter.setFinishedHandler { [weak self] finishedEpoch, finalStandings in
                await MainActor.run {
                    self?.hostDidFinishRace(epoch: finishedEpoch, finalStandings: finalStandings)
                }
            }
            guard !Task.isCancelled, self.currentEpoch == epochCopy, self.mode == .multiplayerHost else { return }

            let initial = await self.arbiter.startRace(
                epoch: epochCopy,
                config: configCopy,
                hostStartUptimeMs: hostStartMs,
                players: roster,
                enableAutoTimeout: true
            )
            guard !Task.isCancelled, self.currentEpoch == epochCopy, self.mode == .multiplayerHost else { return }

            let payload = TimberMatchStartPayload(
                epoch: epochCopy,
                config: configCopy,
                treeSeed: matchSeed,
                hostStartUptimeMs: hostStartMs,
                leadInMs: clampedLead,
                standings: initial
            )
            self.p2pSession.broadcast(.timberMatchStarted(payload: payload), reliable: true)
            self.applySynchronizedRaceStart(payload, localStartMs: hostStartMs)
        }
    }

    // MARK: - Attach Multiplayer (Client)

    public func attachAsMultiplayerClient(_ payload: TimberMatchStartPayload) {
        stopAllTasks()
        resetPauseState()
        mode = .multiplayerClient
        phase = .readyLeadIn
        currentEpoch = payload.epoch
        matchConfig = payload.config
        usesLives = false
        maxLives = 0
        remainingLives = 0
        maxDurationSeconds = payload.config.durationSeconds
        remainingSeconds = payload.config.durationSeconds
        targetChops = payload.config.targetChops
        countdownNumber = payload.leadInMs > 0 ? max(1, min(3, Int(ceil(Double(payload.leadInMs) / 1000.0)))) : 0
        disconnectBanner = nil
        hasReportedFinish = false
        progressPacketSeq = 0
        lastProgressBroadcastAt = -10.0
        hostStandingsDirty = false
        lastHostBroadcastAt = -10.0
        bindMultiplayerCallbacks()
        snapshotRosterCharacters()
        ArcadeFeedback.shared.prepareHaptics()

        let epochCopy = payload.epoch
        startTask = Task { [weak self] in
            guard let self else { return }
            let localStartMs = await self.p2pSession.clockSync.safeLocalStartMs(
                hostStartUptimeMs: payload.hostStartUptimeMs,
                leadInMs: payload.leadInMs
            )
            guard !Task.isCancelled, self.currentEpoch == epochCopy, self.mode == .multiplayerClient else { return }
            self.applySynchronizedRaceStart(payload, localStartMs: localStartMs)
        }
    }

    public func bindMultiplayerCallbacks() {
        hasBoundMultiplayerCallbacks = true
        p2pSession.onTimberProgressReceived = { [weak self] update, senderPlayerId in
            self?.hostReceiveProgress(update, senderPlayerId: senderPlayerId)
        }
        p2pSession.onTimberStandingsSync = { [weak self] epoch, synced in
            guard let self, epoch == self.currentEpoch, self.phase != .finished else { return }
            self.applyMergedRemoteStandings(synced)
        }
        p2pSession.onTimberMatchFinished = { [weak self] epoch, finalStandings in
            guard let self, epoch == self.currentEpoch else { return }
            self.finishMultiplayerRace(finalStandings: finalStandings)
        }
        p2pSession.onPlayerDisconnectedDuringMatch = { [weak self] playerId in
            guard let self, self.mode == .multiplayerHost else { return }
            let epochCopy = self.currentEpoch
            Task { [weak self] in
                guard let self else { return }
                let snap = await self.arbiter.removePlayerAndSnapshot(playerId: playerId)
                guard self.currentEpoch == epochCopy,
                      self.mode == .multiplayerHost,
                      self.phase != .finished else { return }
                if snap.didChange {
                    self.standings = snap.standings
                    self.emitHostStandingsNow(epoch: epochCopy)
                }
            }
        }
        p2pSession.onHostDisconnected = { [weak self] in
            guard let self, self.mode == .multiplayerClient else { return }
            self.disconnectBanner = "Host left the game."
            self.stopAllTasks()
        }
    }

    private func clearMultiplayerCallbacksIfBound() {
        guard hasBoundMultiplayerCallbacks else { return }
        hasBoundMultiplayerCallbacks = false
        p2pSession.onTimberProgressReceived = nil
        p2pSession.onTimberStandingsSync = nil
        p2pSession.onTimberMatchFinished = nil
        p2pSession.onPlayerDisconnectedDuringMatch = nil
        p2pSession.onHostDisconnected = nil
    }

    /// Cancels all in-flight timers, async tasks, and multiplayer callbacks without altering the P2P room connection.
    public func cancelActiveMatch() {
        let priorEpoch = currentEpoch
        currentEpoch &+= 1
        stopAllTasks()
        clearMultiplayerCallbacksIfBound()
        resetPauseState()
        hasReportedFinish = false
        hostStandingsDirty = false
        Task { await arbiter.stop(ifEpoch: priorEpoch) }
    }

    public func leaveMatch() {
        let departingMode = mode
        let departingEpoch = currentEpoch
        cancelActiveMatch()
        if departingMode == .multiplayerHost {
            p2pSession.broadcast(.returnToLobby(epoch: departingEpoch), reliable: true)
            p2pSession.markMatchPhase(false)
        } else if departingMode == .multiplayerClient {
            p2pSession.disconnect()
        }
    }

    /// Pauses solo blitz countdowns and active stun timers cleanly while inactive or backgrounded.
    /// Multiplayer races remain wall-clock locked to the host start instant.
    public func handleScenePhase(_ scenePhase: ScenePhase) {
        isPausedForScene = (scenePhase != .active)
        updateSoloPauseState()
    }

    public func setExitConfirmationPaused(_ paused: Bool) {
        isPausedForExitDialog = paused
        updateSoloPauseState()
    }

    // MARK: - Zero-Latency Chop Input

    public func handleChopTap(side: TreeSide) {
        guard case .playing = phase, !isSoloPaused else { return }
        if mode != .soloSprint && hasReportedFinish { return }

        let now = MonotonicClock.nowSeconds()
        if mode != .soloSprint && (now - raceLocalStartSeconds) >= maxDurationSeconds {
            return
        }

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
            ArcadeFeedback.shared.playChop(streak: streak)

            let flyDir: Double = (chopSide == .left) ? 1.0 : -1.0
            flyingLogs.append(FlyingLogEffect(segment: removed, flyDirection: flyDir, createdAt: now))
            flyingLogs.removeAll { now - $0.createdAt > 0.65 }

            if streak > 0 && streak % 10 == 0 {
                popups.append(
                    TimberPopupEffect(
                        text: "\(streak)x COMBO!",
                        isPenalty: false,
                        isComboMilestone: true,
                        side: chopSide,
                        createdAt: now
                    )
                )
            } else {
                popups.append(
                    TimberPopupEffect(
                        text: "+\(points)",
                        isPenalty: false,
                        isComboMilestone: false,
                        side: chopSide,
                        createdAt: now
                    )
                )
            }
            popups.removeAll { now - $0.createdAt > 0.7 }

            applyLocalProgressImmediately()

            if mode != .soloSprint {
                if totalChops >= targetChops && !hasReportedFinish {
                    hasReportedFinish = true
                    let elapsedMs = Int(max(0, (now - raceLocalStartSeconds) * 1000.0).rounded())
                    sendMultiplayerProgress(finishedElapsedMs: elapsedMs, force: true, reliable: true)
                } else {
                    sendMultiplayerProgress(finishedElapsedMs: nil, force: false, reliable: false)
                }
            }

        case .penalized(let attemptedSide, let penaltySeconds, _):
            isPenalized = true
            lastPenaltyAtMonotonic = now
            penaltyEndsAtMonotonic = now + penaltySeconds
            shakeTrigger += 1
            ArcadeFeedback.shared.playHollowBonk()

            let penaltyText: String
            if mode == .soloSprint && usesLives {
                remainingLives = max(0, remainingLives - 1)
                penaltyText = remainingLives == 0 ? "OUT OF LIVES!" : "BONK! -1 LIFE"
            } else {
                penaltyText = String(format: "BONK! %.1fs", penaltySeconds)
            }

            popups.append(
                TimberPopupEffect(
                    text: penaltyText,
                    isPenalty: true,
                    isComboMilestone: false,
                    side: attemptedSide,
                    createdAt: now
                )
            )
            popups.removeAll { now - $0.createdAt > 0.85 }

            schedulePenaltyClear(after: penaltySeconds)
            applyLocalProgressImmediately()

            if mode == .soloSprint && usesLives && remainingLives <= 0 {
                finishSoloSprint()
                return
            }

            if mode != .soloSprint {
                sendMultiplayerProgress(finishedElapsedMs: nil, force: true, reliable: true)
            }
        }
    }

    // MARK: - Private Pause Helpers

    private func resetPauseState() {
        isPausedForScene = false
        isPausedForExitDialog = false
        soloPauseStartedAt = nil
        pausedLeadInRemainingMs = nil
    }

    private func updateSoloPauseState() {
        guard mode == .soloSprint else { return }
        let shouldPause = isPausedForScene || isPausedForExitDialog

        if shouldPause {
            guard soloPauseStartedAt == nil else { return }
            let now = MonotonicClock.nowSeconds()
            soloPauseStartedAt = now
            if case .playing = phase {
                clockTickTask?.cancel()
                clockTickTask = nil
                penaltyTask?.cancel()
                penaltyTask = nil
            } else if case .readyLeadIn = phase {
                let remMs = max(100, Int(((raceLocalStartSeconds - now) * 1000.0).rounded()))
                pausedLeadInRemainingMs = remMs
                leadInTask?.cancel()
                leadInTask = nil
            }
        } else {
            guard let startedAt = soloPauseStartedAt else { return }
            let now = MonotonicClock.nowSeconds()
            let pausedDelta = max(0.0, now - startedAt)
            soloPauseStartedAt = nil

            if case .playing = phase {
                raceLocalStartSeconds += pausedDelta
                if isPenalized {
                    penaltyEndsAtMonotonic += pausedDelta
                    lastPenaltyAtMonotonic += pausedDelta
                    let remainingPenalty = penaltyEndsAtMonotonic - now
                    if remainingPenalty > 0.005 {
                        schedulePenaltyClear(after: remainingPenalty)
                    } else {
                        isPenalized = false
                    }
                }
                startClockLoop()
            } else if case .readyLeadIn = phase {
                let remMs = pausedLeadInRemainingMs ?? 500
                pausedLeadInRemainingMs = nil
                let targetMs = MonotonicClock.nowMs() + Int64(remMs)
                startCountdownAndBegin(localStartMs: targetMs, totalLeadInMs: activeLeadInTotalMs)
            }
        }
    }

    private func schedulePenaltyClear(after seconds: Double) {
        penaltyTask?.cancel()
        let epochCopy = currentEpoch
        let waitNs = UInt64(max(1.0, (seconds * 1_000_000_000.0).rounded()))
        penaltyTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: waitNs)
            guard !Task.isCancelled, let self, self.currentEpoch == epochCopy else { return }
            self.isPenalized = false
        }
    }

    // MARK: - Private Clock & Sync Helpers

    private func snapshotRosterCharacters() {
        var map: [String: PlayableCharacter] = [localPlayerId: localCharacter]
        for profile in p2pSession.players {
            map[profile.id] = profile.character
        }
        playerCharacters = map
    }

    private func applySynchronizedRaceStart(_ payload: TimberMatchStartPayload, localStartMs: Int64) {
        engine = TimberTreeEngine(seed: payload.treeSeed, difficulty: payload.config.difficulty)
        standings = payload.standings
        targetChops = payload.config.targetChops
        maxDurationSeconds = payload.config.durationSeconds
        remainingSeconds = payload.config.durationSeconds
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
        lastProgressBroadcastAt = -10.0
        hostStandingsDirty = false
        lastHostBroadcastAt = -10.0
        snapshotRosterCharacters()
        startCountdownAndBegin(localStartMs: localStartMs, totalLeadInMs: max(0, payload.leadInMs))
    }

    private func startCountdownAndBegin(localStartMs: Int64, totalLeadInMs: Int) {
        let nowMs = MonotonicClock.nowMs()
        let cappedTargetMs = min(nowMs + 4_500, localStartMs)
        let targetStartMs = (mode == .soloSprint) ? max(nowMs, cappedTargetMs) : cappedTargetMs
        raceLocalStartSeconds = Double(targetStartMs) / 1000.0
        activeLeadInTotalMs = max(1, totalLeadInMs)
        showGoFlash = false
        leadInTask?.cancel()
        leadInTask = nil

        let initialWaitMs = targetStartMs - nowMs
        if initialWaitMs <= 0 {
            countdownNumber = 0
            phase = .playing
            ArcadeFeedback.shared.playRoundStart()
            startClockLoop()
            if mode == .multiplayerHost {
                startHostHeartbeatLoop(epoch: currentEpoch)
            }
            return
        }

        phase = .readyLeadIn
        countdownNumber = max(1, min(3, Int(ceil(Double(initialWaitMs) / 1000.0))))
        let epochCopy = currentEpoch
        let leadTotal = max(1, totalLeadInMs)
        lastLeadInSpokenSecond = -1

        leadInTask = Task { [weak self] in
            let completed = await SynchronizedLeadIn.run(
                targetLocalStartMs: targetStartMs,
                totalLeadInMs: leadTotal,
                onTick: { [weak self] secondsRemaining, _ in
                    guard let self, self.currentEpoch == epochCopy, self.phase == .readyLeadIn else { return }
                    self.countdownNumber = secondsRemaining
                    if secondsRemaining > 0 && secondsRemaining != self.lastLeadInSpokenSecond {
                        self.lastLeadInSpokenSecond = secondsRemaining
                        let remMs = targetStartMs - MonotonicClock.nowMs()
                        if remMs > 250 {
                            ArcadeFeedback.shared.playTick()
                        }
                    }
                },
                shouldContinue: { [weak self] in
                    guard let self else { return false }
                    return self.currentEpoch == epochCopy && self.phase == .readyLeadIn && !self.isSoloPaused
                }
            )
            guard completed,
                  !Task.isCancelled,
                  let self,
                  self.currentEpoch == epochCopy,
                  self.phase == .readyLeadIn else { return }
            self.countdownNumber = 0
            self.phase = .playing
            self.triggerGoFlash()
            ArcadeFeedback.shared.playRoundStart()
            self.startClockLoop()
            if self.mode == .multiplayerHost {
                self.startHostHeartbeatLoop(epoch: epochCopy)
            }
        }
    }

    private func triggerGoFlash() {
        showGoFlash = true
        goFlashTask?.cancel()
        let epochCopy = currentEpoch
        goFlashTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 480_000_000)
            guard !Task.isCancelled, let self, self.currentEpoch == epochCopy else { return }
            self.showGoFlash = false
        }
    }

    private func startClockLoop() {
        clockTickTask?.cancel()
        guard !(mode == .soloSprint && usesLives) else { return }
        let epochCopy = currentEpoch
        let sleepNs: UInt64 = ArcadeTheme.isUITestQuiesce ? 1_000_000_000 : 33_000_000
        clockTickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: sleepNs)
                guard !Task.isCancelled, let self, self.currentEpoch == epochCopy else { return }
                guard case .playing = self.phase, !self.isSoloPaused else { return }

                let elapsed = max(0.0, MonotonicClock.nowSeconds() - self.raceLocalStartSeconds)
                let nextRemaining = max(0.0, self.maxDurationSeconds - elapsed)
                let nextTenth = Int((nextRemaining * 10.0).rounded())
                let currentTenth = Int((self.remainingSeconds * 10.0).rounded())
                if nextTenth != currentTenth || nextRemaining <= 0.001 {
                    self.remainingSeconds = nextRemaining
                }

                let wholeSec = Int(ceil(nextRemaining))
                if wholeSec <= 5 && wholeSec >= 1 && wholeSec != self.lastCountdownTickSecond {
                    self.lastCountdownTickSecond = wholeSec
                    ArcadeFeedback.shared.playTick()
                }

                if nextRemaining <= 0.001 {
                    if self.mode == .soloSprint {
                        self.finishSoloSprint()
                    }
                    return
                }
            }
        }
    }

    private func sendMultiplayerProgress(finishedElapsedMs: Int?, force: Bool, reliable: Bool) {
        let now = MonotonicClock.nowSeconds()
        let elapsedSinceLast = now - lastProgressBroadcastAt
        if !force && elapsedSinceLast < 0.065 {
            scheduleTrailingClientFlush(delay: max(0.005, 0.065 - elapsedSinceLast))
            return
        }

        clientThrottleFlushTask?.cancel()
        clientThrottleFlushTask = nil
        lastProgressBroadcastAt = now
        progressPacketSeq &+= 1

        let payload = TimberProgressPayload(
            epoch: currentEpoch,
            playerId: localPlayerId,
            chops: engine.chops,
            score: engine.score,
            currentStreak: engine.currentStreak,
            bestStreak: engine.bestStreak,
            penalties: engine.penalties,
            finishedElapsedMs: finishedElapsedMs,
            seq: progressPacketSeq
        )

        if mode == .multiplayerHost {
            hostMergeProgress(payload)
        } else {
            p2pSession.sendToHost(.timberProgress(update: payload), reliable: reliable)
        }
    }

    private func scheduleTrailingClientFlush(delay: Double) {
        guard clientThrottleFlushTask == nil else { return }
        let epochCopy = currentEpoch
        let waitNs = UInt64((delay * 1_000_000_000.0).rounded())
        clientThrottleFlushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: waitNs)
            guard !Task.isCancelled, let self else { return }
            self.clientThrottleFlushTask = nil
            guard self.currentEpoch == epochCopy,
                  case .playing = self.phase,
                  self.mode != .soloSprint,
                  !self.hasReportedFinish else { return }
            self.sendMultiplayerProgress(finishedElapsedMs: nil, force: true, reliable: true)
        }
    }

    private func hostReceiveProgress(_ update: TimberProgressPayload, senderPlayerId: String) {
        guard mode == .multiplayerHost, update.epoch == currentEpoch else { return }
        let verified = TimberProgressPayload(
            epoch: update.epoch,
            playerId: senderPlayerId,
            chops: update.chops,
            score: update.score,
            currentStreak: update.currentStreak,
            bestStreak: update.bestStreak,
            penalties: update.penalties,
            finishedElapsedMs: update.finishedElapsedMs,
            seq: update.seq
        )
        hostMergeProgress(verified)
    }

    private func hostMergeProgress(_ update: TimberProgressPayload) {
        let epochCopy = currentEpoch
        let receivedAtMs = MonotonicClock.nowMs()
        Task { [weak self] in
            guard let self else { return }
            let result = await self.arbiter.submitProgressTracked(update, hostReceivedAtMs: receivedAtMs)
            guard self.currentEpoch == epochCopy,
                  self.mode == .multiplayerHost,
                  self.phase != .finished else { return }
            guard result.didChange else { return }
            self.standings = result.standings
            if !result.didTriggerFinish {
                self.markHostStandingsDirty(epoch: epochCopy)
            }
        }
    }

    private func markHostStandingsDirty(epoch: UInt64) {
        let now = MonotonicClock.nowSeconds()
        let sinceLast = now - lastHostBroadcastAt
        if !hostStandingsDirty && sinceLast >= hostCoalesceInterval {
            emitHostStandingsNow(epoch: epoch)
            return
        }
        hostStandingsDirty = true
        guard hostCoalesceTask == nil else { return }
        let delay = max(0.005, hostCoalesceInterval - sinceLast)
        hostCoalesceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((delay * 1_000_000_000.0).rounded()))
            guard !Task.isCancelled, let self else { return }
            self.hostCoalesceTask = nil
            guard self.hostStandingsDirty,
                  self.currentEpoch == epoch,
                  self.mode == .multiplayerHost,
                  self.phase != .finished else { return }
            self.emitHostStandingsNow(epoch: epoch)
        }
    }

    private func emitHostStandingsNow(epoch: UInt64) {
        hostStandingsDirty = false
        lastHostBroadcastAt = MonotonicClock.nowSeconds()
        p2pSession.broadcast(
            .timberStandingsSync(epoch: epoch, standings: standings),
            reliable: false
        )
    }

    private func startHostHeartbeatLoop(epoch: UInt64) {
        hostHeartbeatTask?.cancel()
        guard !ArcadeTheme.isUITestQuiesce else { return }
        hostHeartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled,
                      let self,
                      self.currentEpoch == epoch,
                      self.mode == .multiplayerHost,
                      case .playing = self.phase else { return }
                if (MonotonicClock.nowSeconds() - self.lastHostBroadcastAt) >= 0.95 {
                    self.emitHostStandingsNow(epoch: epoch)
                }
            }
        }
    }

    private func applyMergedRemoteStandings(_ synced: [TimberPlayerProgress]) {
        var merged = synced
        if let idx = merged.firstIndex(where: { $0.playerId == localPlayerId }) {
            let remote = merged[idx]
            let localIsAhead = engine.chops > remote.chops
                || (engine.chops == remote.chops && engine.penalties > remote.penalties)
            merged[idx].chops = max(remote.chops, engine.chops)
            merged[idx].score = max(remote.score, engine.score)
            merged[idx].bestStreak = max(remote.bestStreak, engine.bestStreak)
            merged[idx].penalties = max(remote.penalties, engine.penalties)
            if localIsAhead {
                merged[idx].currentStreak = engine.currentStreak
            }
            if localIsAhead {
                merged = sortedStandings(merged)
            }
        }
        standings = merged
    }

    private func applyLocalProgressImmediately() {
        var updated = standings
        if let idx = updated.firstIndex(where: { $0.playerId == localPlayerId }) {
            updated[idx].chops = engine.chops
            updated[idx].score = engine.score
            updated[idx].currentStreak = engine.currentStreak
            updated[idx].bestStreak = engine.bestStreak
            updated[idx].penalties = engine.penalties
        } else {
            updated.append(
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
            )
        }
        standings = updated.count > 1 ? sortedStandings(updated) : updated
    }

    private func sortedStandings(_ input: [TimberPlayerProgress]) -> [TimberPlayerProgress] {
        input.sorted { lhs, rhs in
            switch (lhs.finishedElapsedMs, rhs.finishedElapsedMs) {
            case let (l?, r?):
                if l != r { return l < r }
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                break
            }
            if lhs.chops != rhs.chops { return lhs.chops > rhs.chops }
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.penalties != rhs.penalties { return lhs.penalties < rhs.penalties }
            return lhs.playerId < rhs.playerId
        }
    }

    private func hostDidFinishRace(epoch: UInt64, finalStandings: [TimberPlayerProgress]) {
        guard mode == .multiplayerHost, epoch == currentEpoch, phase != .finished else { return }
        p2pSession.broadcast(
            .timberMatchFinished(epoch: epoch, finalStandings: finalStandings),
            reliable: true
        )
        finishMultiplayerRace(finalStandings: finalStandings)
    }

    private func finishMultiplayerRace(finalStandings: [TimberPlayerProgress]) {
        guard phase != .finished else { return }
        stopAllTasks()
        standings = finalStandings
        phase = .finished
        if finalStandings.first?.playerId == localPlayerId {
            ArcadeFeedback.shared.playVictory()
        } else {
            ArcadeFeedback.shared.playNeutralFinish()
        }
    }

    private func finishSoloSprint() {
        guard phase != .finished else { return }
        if usesLives {
            soloFinishedElapsedSeconds = max(0.5, MonotonicClock.nowSeconds() - raceLocalStartSeconds)
        }
        stopAllTasks()
        applyLocalProgressImmediately()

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

    private func stopAllTasks() {
        startTask?.cancel()
        startTask = nil
        clockTickTask?.cancel()
        clockTickTask = nil
        leadInTask?.cancel()
        leadInTask = nil
        penaltyTask?.cancel()
        penaltyTask = nil
        goFlashTask?.cancel()
        goFlashTask = nil
        clientThrottleFlushTask?.cancel()
        clientThrottleFlushTask = nil
        hostCoalesceTask?.cancel()
        hostCoalesceTask = nil
        hostHeartbeatTask?.cancel()
        hostHeartbeatTask = nil
        hostStandingsDirty = false
        showGoFlash = false
        isPenalized = false
    }
}
