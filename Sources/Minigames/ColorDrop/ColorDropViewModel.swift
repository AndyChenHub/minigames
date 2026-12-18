import Foundation
import SwiftUI

public enum ColorDropGameMode: Equatable, Sendable {
    case solo
    case multiplayerHost
    case multiplayerClient
}

public enum ColorDropPhase: Equatable, Sendable {
    case readyLeadIn
    case playing
    case finished
}

public struct ColorDropBurstEffect: Identifiable, Equatable, Sendable {
    public let id: UInt64
    public let normalizedY: Double
    public let color: ColorDropBallColor
    public let createdAtSeconds: Double
}

public struct ColorDropPopupEffect: Identifiable, Equatable, Sendable {
    public let id: UInt64
    public let text: String
    public let isPositive: Bool
    public let isShieldSave: Bool
    public let normalizedY: Double
    public let createdAtSeconds: Double
}

/// Coordinates Solo Survival / Timed COLOR DROP! runs and synchronized P2P Multiplayer Races
/// where only 1 survivor (or first to target) wins.
@MainActor
public final class ColorDropViewModel: ObservableObject {
    @Published public private(set) var mode: ColorDropGameMode = .solo
    @Published public private(set) var phase: ColorDropPhase = .readyLeadIn
    @Published public private(set) var countdownNumber: Int = 3
    @Published public private(set) var showGoFlash: Bool = false
    @Published public private(set) var engine: ColorDropEngine = ColorDropEngine(seed: 1)
    @Published public private(set) var remainingSeconds: Double? = nil
    @Published public private(set) var maxDurationSeconds: Double? = nil
    @Published public private(set) var targetClears: Int = 0
    @Published public private(set) var standings: [ColorDropPlayerProgress] = []
    @Published public private(set) var bursts: [ColorDropBurstEffect] = []
    @Published public private(set) var popups: [ColorDropPopupEffect] = []
    @Published public private(set) var shakeTrigger: Int = 0
    @Published public private(set) var lastClearAtMonotonic: Double = 0.0
    @Published public private(set) var lastWrongAtMonotonic: Double = 0.0
    @Published public private(set) var lastShieldSaveAtMonotonic: Double = 0.0
    @Published public private(set) var isLocalEliminated: Bool = false
    @Published public private(set) var didWinSoloTimed: Bool = false
    @Published public private(set) var disconnectBanner: String? = nil

    // Persisted Solo personal records
    @Published public private(set) var soloBestCleared: Int
    @Published public private(set) var soloHighScore: Int
    @Published public private(set) var soloBestStreak: Int

    public let localPlayerId: String
    public let p2pSession: P2PMultiplayerSession

    private let arbiter = ColorDropRaceArbiter(fairnessWindowMs: 60)
    private var currentEpoch: UInt64 = 0
    private var matchConfig: ColorDropMatchConfig = .standard
    private var raceLocalStartSeconds: Double = 0.0
    private var lastPhysicsTickSeconds: Double = 0.0
    private var lastCountdownTickSecond: Int = -1
    private var lastLeadInSpokenSecond: Int = -1
    private var lastProgressBroadcastAt: Double = -10.0
    private var progressPacketSeq: UInt32 = 0
    private var nextEffectId: UInt64 = 1
    private var hasReportedTerminalState: Bool = false
    private var hasBoundMultiplayerCallbacks: Bool = false

    // Host standings coalescer (~16 Hz on `.unreliable` + 1 Hz heartbeat)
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
    private var physicsTickTask: Task<Void, Never>?
    private var leadInTask: Task<Void, Never>?
    private var goFlashTask: Task<Void, Never>?
    private var clientThrottleFlushTask: Task<Void, Never>?
    private var hostCoalesceTask: Task<Void, Never>?
    private var hostHeartbeatTask: Task<Void, Never>?

    public init(p2pSession: P2PMultiplayerSession) {
        self.p2pSession = p2pSession
        self.localPlayerId = p2pSession.localPlayerId
        self.soloBestCleared = UserDefaults.standard.integer(forKey: "colorDrop.soloBestCleared")
        self.soloHighScore = UserDefaults.standard.integer(forKey: "colorDrop.soloHighScore")
        self.soloBestStreak = UserDefaults.standard.integer(forKey: "colorDrop.soloBestStreak")
    }

    public var isHost: Bool {
        mode == .multiplayerHost
    }

    public var activeConfig: ColorDropMatchConfig {
        matchConfig
    }

    public var isSoloPaused: Bool {
        mode == .solo && (isPausedForScene || isPausedForExitDialog)
    }

    public var usesTimedMode: Bool {
        maxDurationSeconds != nil
    }

    public var localProgress: ColorDropPlayerProgress? {
        standings.first(where: { $0.playerId == localPlayerId })
    }

    // MARK: - Start Solo

    public func startSolo(
        config: ColorDropMatchConfig = .standard,
        leadInMs: Int = 3_000,
        seed: UInt64? = nil
    ) {
        stopAllTasks()
        clearMultiplayerCallbacksIfBound()
        resetPauseState()
        mode = .solo
        matchConfig = config
        currentEpoch &+= 1
        disconnectBanner = nil
        hasReportedTerminalState = false
        progressPacketSeq = 0
        lastProgressBroadcastAt = -10.0
        hostStandingsDirty = false
        lastHostBroadcastAt = -10.0

        let resolvedSeed = seed ?? UInt64.random(in: 1...UInt64.max)
        engine = ColorDropEngine(
            seed: resolvedSeed,
            difficulty: config.difficulty,
            maxLives: config.livesCount
        )
        bursts.removeAll()
        popups.removeAll()
        lastClearAtMonotonic = 0.0
        lastWrongAtMonotonic = 0.0
        lastShieldSaveAtMonotonic = 0.0
        lastCountdownTickSecond = -1
        lastLeadInSpokenSecond = -1
        isLocalEliminated = false
        didWinSoloTimed = false

        targetClears = 0
        maxDurationSeconds = config.durationSeconds
        remainingSeconds = config.durationSeconds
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
        bindMultiplayerCallbacks()

        let base = p2pSession.colorDropConfig
        // In multiplayer, everyone faces identical 1-strike threshold elimination so there is 1 clean winner.
        let cfg = ColorDropMatchConfig(
            difficulty: base.difficulty,
            targetClears: base.targetClears,
            livesCount: 1,
            durationSeconds: nil
        )
        matchConfig = cfg
        currentEpoch &+= 1
        let epochCopy = currentEpoch
        let resolvedSeed = seed ?? UInt64.random(in: 1...UInt64.max)
        let roster = p2pSession.players.isEmpty ? [p2pSession.localProfile] : p2pSession.players
        let clampedLead = max(0, leadInMs)
        let hostStartMs = MonotonicClock.nowMs() + Int64(clampedLead)

        disconnectBanner = nil
        hasReportedTerminalState = false
        progressPacketSeq = 0
        lastProgressBroadcastAt = -10.0
        hostStandingsDirty = false
        lastHostBroadcastAt = -10.0
        bursts.removeAll()
        popups.removeAll()
        isLocalEliminated = false
        didWinSoloTimed = false
        phase = .readyLeadIn
        countdownNumber = clampedLead > 0 ? max(1, min(3, Int(ceil(Double(clampedLead) / 1000.0)))) : 0
        targetClears = cfg.targetClears
        maxDurationSeconds = cfg.durationSeconds
        remainingSeconds = cfg.durationSeconds
        engine = ColorDropEngine(seed: resolvedSeed, difficulty: cfg.difficulty, maxLives: cfg.livesCount)

        p2pSession.markMatchPhase(true)
        ArcadeFeedback.shared.prepareHaptics()

        standings = roster.map {
            ColorDropPlayerProgress(
                playerId: $0.id,
                displayName: $0.displayName,
                character: $0.character,
                dangerPercent: Int((ColorDropEngine.initialHeadY * 100.0).rounded())
            )
        }

        startTask = Task { [weak self] in
            guard let self else { return }
            await self.arbiter.setFinishedHandler { [weak self] finishedEpoch, finalStandings in
                await MainActor.run {
                    self?.hostDidFinishRace(epoch: finishedEpoch, finalStandings: finalStandings)
                }
            }
            guard !Task.isCancelled, self.currentEpoch == epochCopy, self.mode == .multiplayerHost else { return }

            let arbiterStandings = await self.arbiter.startRace(
                epoch: epochCopy,
                config: cfg,
                hostStartUptimeMs: hostStartMs,
                players: roster
            )
            guard !Task.isCancelled, self.currentEpoch == epochCopy, self.mode == .multiplayerHost else { return }

            let syncedPayload = ColorDropMatchStartPayload(
                epoch: epochCopy,
                config: cfg,
                seed: resolvedSeed,
                hostStartUptimeMs: hostStartMs,
                leadInMs: clampedLead,
                standings: arbiterStandings
            )
            self.p2pSession.broadcast(.colorDropMatchStarted(payload: syncedPayload), reliable: true)
            self.applySynchronizedStart(syncedPayload, localStartMs: hostStartMs)
        }
    }

    // MARK: - Attach Multiplayer (Client)

    public func attachAsMultiplayerClient(_ payload: ColorDropMatchStartPayload) {
        stopAllTasks()
        resetPauseState()
        mode = .multiplayerClient
        phase = .readyLeadIn
        bindMultiplayerCallbacks()
        matchConfig = payload.config
        currentEpoch = payload.epoch
        targetClears = payload.config.targetClears
        maxDurationSeconds = payload.config.durationSeconds
        remainingSeconds = payload.config.durationSeconds
        countdownNumber = payload.leadInMs > 0 ? max(1, min(3, Int(ceil(Double(payload.leadInMs) / 1000.0)))) : 0
        standings = payload.standings
        engine = ColorDropEngine(
            seed: payload.seed,
            difficulty: payload.config.difficulty,
            maxLives: payload.config.livesCount
        )
        disconnectBanner = nil
        hasReportedTerminalState = false
        progressPacketSeq = 0
        lastProgressBroadcastAt = -10.0
        hostStandingsDirty = false
        lastHostBroadcastAt = -10.0
        bursts.removeAll()
        popups.removeAll()
        isLocalEliminated = false
        didWinSoloTimed = false

        ArcadeFeedback.shared.prepareHaptics()

        let epochCopy = payload.epoch
        startTask = Task { [weak self] in
            guard let self else { return }
            let localStartMs = await self.p2pSession.clockSync.safeLocalStartMs(
                hostStartUptimeMs: payload.hostStartUptimeMs,
                leadInMs: payload.leadInMs
            )
            guard !Task.isCancelled, self.currentEpoch == epochCopy, self.mode == .multiplayerClient else { return }
            self.applySynchronizedStart(payload, localStartMs: localStartMs)
        }
    }

    public func bindMultiplayerCallbacks() {
        hasBoundMultiplayerCallbacks = true

        p2pSession.onColorDropProgressReceived = { [weak self] update, senderId in
            self?.hostReceiveProgress(update, senderPlayerId: senderId)
        }

        p2pSession.onColorDropStandingsSync = { [weak self] epoch, synced in
            guard let self, epoch == self.currentEpoch, self.phase != .finished else { return }
            self.mergeStandingsForClient(synced)
        }

        p2pSession.onColorDropMatchFinished = { [weak self] epoch, finalStandings in
            guard let self, epoch == self.currentEpoch else { return }
            self.finishMultiplayerRace(finalStandings: finalStandings)
        }

        p2pSession.onPlayerDisconnectedDuringMatch = { [weak self] playerId in
            guard let self, self.mode == .multiplayerHost, self.phase != .finished else { return }
            let epochCopy = self.currentEpoch
            Task { [weak self] in
                guard let self else { return }
                let result = await self.arbiter.removePlayerAndSnapshot(playerId: playerId)
                guard self.currentEpoch == epochCopy, self.phase != .finished else { return }
                if result.didChange {
                    self.standings = result.standings
                    self.scheduleHostStandingsBroadcast(force: true, reliable: true)
                }
            }
        }

        p2pSession.onHostDisconnected = { [weak self] in
            guard let self, self.mode == .multiplayerClient else { return }
            self.stopAllTasks()
            self.disconnectBanner = "Host disconnected. Returning to lobby."
        }
    }

    private func clearMultiplayerCallbacksIfBound() {
        guard hasBoundMultiplayerCallbacks else { return }
        hasBoundMultiplayerCallbacks = false
        p2pSession.onColorDropProgressReceived = nil
        p2pSession.onColorDropStandingsSync = nil
        p2pSession.onColorDropMatchFinished = nil
        p2pSession.onPlayerDisconnectedDuringMatch = nil
        p2pSession.onHostDisconnected = nil
    }

    public func cancelActiveMatch() {
        let stopEpoch = currentEpoch
        currentEpoch &+= 1
        stopAllTasks()
        resetPauseState()
        clearMultiplayerCallbacksIfBound()
        let arbiterRef = arbiter
        Task { await arbiterRef.stop(ifEpoch: stopEpoch) }
    }

    public func leaveMatch() {
        let priorMode = mode
        let priorEpoch = currentEpoch
        cancelActiveMatch()
        if priorMode == .multiplayerHost {
            p2pSession.broadcast(.returnToLobby(epoch: priorEpoch), reliable: true)
            p2pSession.markMatchPhase(false)
        } else if priorMode == .multiplayerClient {
            p2pSession.disconnect()
        }
    }

    // MARK: - Scene & Exit Pause (Solo Only)

    public func handleScenePhase(_ scenePhase: ScenePhase) {
        isPausedForScene = (scenePhase != .active)
        updateSoloPauseState()
    }

    public func setExitConfirmationPaused(_ paused: Bool) {
        isPausedForExitDialog = paused
        updateSoloPauseState()
    }

    // MARK: - 0ms Touch-Down Color Input

    public func handleColorTap(_ color: ColorDropBallColor) {
        guard case .playing = phase,
              !isSoloPaused,
              !isLocalEliminated,
              !(mode != .solo && hasReportedTerminalState) else {
            return
        }
        let now = MonotonicClock.nowSeconds()
        let headBeforeTap = engine.chainHeadY

        let outcome = engine.attemptColor(color)
        switch outcome {
        case .cleared(let ball, let points, let totalCleared, let streak, _):
            lastClearAtMonotonic = now
            ArcadeFeedback.shared.playChop(streak: streak)
            spawnBurst(atY: headBeforeTap, color: ball.color, now: now)
            spawnPopup(
                text: streak >= 5 ? "+\(points) · \(streak)×" : "+\(points)",
                isPositive: true,
                isShieldSave: false,
                atY: max(0.16, headBeforeTap - 0.04),
                now: now
            )
            applyLocalProgressImmediately()

            if mode != .solo {
                let reachedTarget = (targetClears > 0 && totalCleared >= targetClears)
                if reachedTarget && !hasReportedTerminalState {
                    hasReportedTerminalState = true
                    let elapsedMs = max(0, Int(((now - raceLocalStartSeconds) * 1000.0).rounded()))
                    sendMultiplayerProgress(isEliminated: false, eliminatedElapsedMs: nil, finishedElapsedMs: elapsedMs, force: true, reliable: true)
                } else {
                    sendMultiplayerProgress(isEliminated: false, eliminatedElapsedMs: nil, finishedElapsedMs: nil, force: false, reliable: false)
                }
            }

        case .wrong(_, _, _, let newHeadY, _):
            lastWrongAtMonotonic = now
            shakeTrigger &+= 1
            ArcadeFeedback.shared.playHollowBonk()
            spawnPopup(
                text: "WRONG! ↓",
                isPositive: false,
                isShieldSave: false,
                atY: min(0.90, newHeadY - 0.03),
                now: now
            )
            applyLocalProgressImmediately()
            if mode != .solo {
                sendMultiplayerProgress(isEliminated: false, eliminatedElapsedMs: nil, finishedElapsedMs: nil, force: false, reliable: false)
            }

        case .thresholdBreached(_, _, _, let bouncedToY, let isGameOver):
            handleThresholdBreach(bouncedToY: bouncedToY, isGameOver: isGameOver, now: now)

        case .ignored:
            break
        }
    }

    private func handleThresholdBreach(bouncedToY: Double, isGameOver: Bool, now: Double) {
        shakeTrigger &+= 1
        if !isGameOver {
            lastShieldSaveAtMonotonic = now
            ArcadeFeedback.shared.playHullAlarm()
            spawnPopup(
                text: "SHIELD SAVE!",
                isPositive: true,
                isShieldSave: true,
                atY: max(0.32, bouncedToY),
                now: now
            )
            applyLocalProgressImmediately()
            return
        }

        lastWrongAtMonotonic = now
        isLocalEliminated = true
        ArcadeFeedback.shared.playDefeat()
        spawnPopup(
            text: "THRESHOLD HIT!",
            isPositive: false,
            isShieldSave: false,
            atY: 0.88,
            now: now
        )
        applyLocalProgressImmediately()

        if mode == .solo {
            finishSoloRun(wonTimed: false)
        } else if !hasReportedTerminalState {
            hasReportedTerminalState = true
            let elapsedMs = max(0, Int(((now - raceLocalStartSeconds) * 1000.0).rounded()))
            sendMultiplayerProgress(
                isEliminated: true,
                eliminatedElapsedMs: elapsedMs,
                finishedElapsedMs: nil,
                force: true,
                reliable: true
            )
        }
    }

    // MARK: - Visual Effect Helpers

    private func spawnBurst(atY normalizedY: Double, color: ColorDropBallColor, now: Double) {
        guard !ArcadeTheme.isUITestQuiesce else { return }
        bursts.removeAll { (now - $0.createdAtSeconds) > 0.45 }
        bursts.append(
            ColorDropBurstEffect(
                id: nextEffectId,
                normalizedY: normalizedY,
                color: color,
                createdAtSeconds: now
            )
        )
        nextEffectId &+= 1
        if bursts.count > 12 {
            bursts.removeFirst(bursts.count - 12)
        }
    }

    private func spawnPopup(text: String, isPositive: Bool, isShieldSave: Bool, atY normalizedY: Double, now: Double) {
        guard !ArcadeTheme.isUITestQuiesce else { return }
        popups.removeAll { (now - $0.createdAtSeconds) > 0.65 }
        popups.append(
            ColorDropPopupEffect(
                id: nextEffectId,
                text: text,
                isPositive: isPositive,
                isShieldSave: isShieldSave,
                normalizedY: normalizedY,
                createdAtSeconds: now
            )
        )
        nextEffectId &+= 1
        if popups.count > 6 {
            popups.removeFirst(popups.count - 6)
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
        guard mode == .solo else { return }
        let shouldPause = isPausedForScene || isPausedForExitDialog

        if shouldPause {
            guard soloPauseStartedAt == nil else { return }
            let now = MonotonicClock.nowSeconds()
            soloPauseStartedAt = now
            if case .playing = phase {
                physicsTickTask?.cancel()
                physicsTickTask = nil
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
                lastPhysicsTickSeconds = now
                startPhysicsLoop()
            } else if case .readyLeadIn = phase {
                let remMs = pausedLeadInRemainingMs ?? 500
                pausedLeadInRemainingMs = nil
                let targetMs = MonotonicClock.nowMs() + Int64(remMs)
                startCountdownAndBegin(localStartMs: targetMs, totalLeadInMs: activeLeadInTotalMs)
            }
        }
    }

    // MARK: - Synchronized Countdown & Physics Tick Loop

    private func applySynchronizedStart(_ payload: ColorDropMatchStartPayload, localStartMs: Int64) {
        engine = ColorDropEngine(
            seed: payload.seed,
            difficulty: payload.config.difficulty,
            maxLives: payload.config.livesCount
        )
        standings = payload.standings
        targetClears = payload.config.targetClears
        maxDurationSeconds = payload.config.durationSeconds
        remainingSeconds = payload.config.durationSeconds
        lastCountdownTickSecond = -1
        lastLeadInSpokenSecond = -1
        isLocalEliminated = false
        didWinSoloTimed = false
        startCountdownAndBegin(localStartMs: localStartMs, totalLeadInMs: max(0, payload.leadInMs))
    }

    private func startCountdownAndBegin(localStartMs: Int64, totalLeadInMs: Int) {
        let nowMs = MonotonicClock.nowMs()
        let cappedTargetMs = min(nowMs + 4_500, localStartMs)
        let targetStartMs = (mode == .solo) ? max(nowMs, cappedTargetMs) : cappedTargetMs
        raceLocalStartSeconds = Double(targetStartMs) / 1000.0
        activeLeadInTotalMs = max(1, totalLeadInMs)
        showGoFlash = false
        leadInTask?.cancel()
        leadInTask = nil

        let initialWaitMs = targetStartMs - nowMs
        if initialWaitMs <= 0 {
            countdownNumber = 0
            phase = .playing
            lastPhysicsTickSeconds = MonotonicClock.nowSeconds()
            ArcadeFeedback.shared.playRoundStart()
            startPhysicsLoop()
            if mode == .multiplayerHost {
                startHostHeartbeatLoop(epoch: currentEpoch)
            }
            return
        }

        let initialSec = min(3, max(1, Int(ceil(Double(initialWaitMs) / 1000.0))))
        countdownNumber = initialSec
        lastLeadInSpokenSecond = initialSec
        phase = .readyLeadIn
        ArcadeFeedback.shared.playTick()

        let epochCopy = currentEpoch
        leadInTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.currentEpoch == epochCopy else { return }
                if self.isSoloPaused { return }
                let remainingMs = targetStartMs - MonotonicClock.nowMs()
                if remainingMs <= 0 {
                    break
                }
                let displayNum = min(3, max(1, Int(ceil(Double(remainingMs) / 1000.0))))
                if displayNum != self.countdownNumber {
                    self.countdownNumber = displayNum
                }
                if displayNum != self.lastLeadInSpokenSecond {
                    self.lastLeadInSpokenSecond = displayNum
                    ArcadeFeedback.shared.playTick()
                }
                let sleepMs = min(35, max(8, remainingMs))
                try? await Task.sleep(nanoseconds: UInt64(sleepMs) * 1_000_000)
            }
            guard !Task.isCancelled, let self, self.currentEpoch == epochCopy, !self.isSoloPaused else { return }
            self.countdownNumber = 0
            self.phase = .playing
            self.lastPhysicsTickSeconds = MonotonicClock.nowSeconds()
            ArcadeFeedback.shared.playRoundStart()
            if !ArcadeTheme.isUITestQuiesce {
                self.showGoFlash = true
                self.goFlashTask?.cancel()
                self.goFlashTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 520_000_000)
                    guard !Task.isCancelled, let self, self.currentEpoch == epochCopy else { return }
                    self.showGoFlash = false
                }
            }
            self.startPhysicsLoop()
            if self.mode == .multiplayerHost {
                self.startHostHeartbeatLoop(epoch: epochCopy)
            }
        }
    }

    private func startPhysicsLoop() {
        physicsTickTask?.cancel()
        physicsTickTask = nil
        guard !ArcadeTheme.isUITestQuiesce else { return }

        let epochCopy = currentEpoch
        lastPhysicsTickSeconds = MonotonicClock.nowSeconds()

        physicsTickTask = Task { [weak self] in
            var lastSyncDanger: Int = -1
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 16_666_667)
                guard !Task.isCancelled, let self, self.currentEpoch == epochCopy else { return }
                guard case .playing = self.phase, !self.isSoloPaused else { return }

                let now = MonotonicClock.nowSeconds()
                let dt = max(0.0, now - self.lastPhysicsTickSeconds)
                self.lastPhysicsTickSeconds = now

                // Optional timed solo sprint countdown
                if let maxDur = self.maxDurationSeconds {
                    let elapsed = max(0.0, now - self.raceLocalStartSeconds)
                    let nextRem = max(0.0, maxDur - elapsed)
                    let nextTenth = Int((nextRem * 10.0).rounded())
                    let prevTenth = Int(((self.remainingSeconds ?? maxDur) * 10.0).rounded())
                    if nextTenth != prevTenth || nextRem <= 0.001 {
                        self.remainingSeconds = nextRem
                    }
                    let wholeSec = Int(ceil(nextRem))
                    if wholeSec <= 5 && wholeSec >= 1 && wholeSec != self.lastCountdownTickSecond {
                        self.lastCountdownTickSecond = wholeSec
                        ArcadeFeedback.shared.playTick()
                    }
                    if nextRem <= 0.001 {
                        self.finishSoloRun(wonTimed: true)
                        return
                    }
                }

                // Stop physics loop once local player has reached a terminal state (eliminated or target finished)
                if self.isLocalEliminated || (self.mode != .solo && self.hasReportedTerminalState) {
                    return
                }

                // Advance falling chain while local player is still alive
                let tickOutcome = self.engine.tick(dt: dt)
                switch tickOutcome {
                case .falling:
                    let currentDanger = self.engine.dangerPercent
                    if self.mode != .solo && abs(currentDanger - lastSyncDanger) >= 3 {
                        lastSyncDanger = currentDanger
                        self.applyLocalProgressImmediately()
                        self.sendMultiplayerProgress(
                            isEliminated: false,
                            eliminatedElapsedMs: nil,
                            finishedElapsedMs: nil,
                            force: false,
                            reliable: false
                        )
                    }
                case .thresholdBreached(_, let bouncedToY, let isGameOver):
                    lastSyncDanger = self.engine.dangerPercent
                    self.handleThresholdBreach(bouncedToY: bouncedToY, isGameOver: isGameOver, now: now)
                    if isGameOver {
                        return
                    }
                }
            }
        }
    }

    // MARK: - Multiplayer Progress & Host Coalescing

    private func sendMultiplayerProgress(
        isEliminated: Bool,
        eliminatedElapsedMs: Int?,
        finishedElapsedMs: Int?,
        force: Bool,
        reliable: Bool
    ) {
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

        let payload = ColorDropProgressPayload(
            epoch: currentEpoch,
            playerId: localPlayerId,
            cleared: engine.clearedCount,
            score: engine.score,
            currentStreak: engine.currentStreak,
            bestStreak: engine.bestStreak,
            mistakes: engine.mistakes,
            dangerPercent: engine.dangerPercent,
            isEliminated: isEliminated,
            eliminatedElapsedMs: eliminatedElapsedMs,
            finishedElapsedMs: finishedElapsedMs,
            seq: progressPacketSeq
        )

        if mode == .multiplayerHost {
            hostMergeProgress(payload)
        } else {
            p2pSession.sendToHost(.colorDropProgress(update: payload), reliable: reliable)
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
                  self.mode != .solo,
                  !self.hasReportedTerminalState else { return }
            self.sendMultiplayerProgress(
                isEliminated: self.isLocalEliminated,
                eliminatedElapsedMs: nil,
                finishedElapsedMs: nil,
                force: true,
                reliable: false
            )
        }
    }

    private func hostReceiveProgress(_ update: ColorDropProgressPayload, senderPlayerId: String) {
        guard mode == .multiplayerHost, update.epoch == currentEpoch else { return }
        let verified = ColorDropProgressPayload(
            epoch: update.epoch,
            playerId: senderPlayerId,
            cleared: update.cleared,
            score: update.score,
            currentStreak: update.currentStreak,
            bestStreak: update.bestStreak,
            mistakes: update.mistakes,
            dangerPercent: update.dangerPercent,
            isEliminated: update.isEliminated,
            eliminatedElapsedMs: update.eliminatedElapsedMs,
            finishedElapsedMs: update.finishedElapsedMs,
            seq: update.seq
        )
        hostMergeProgress(verified)
    }

    private func hostMergeProgress(_ update: ColorDropProgressPayload) {
        let epochCopy = currentEpoch
        let receivedAtMs = MonotonicClock.nowMs()
        let isUrgent = update.isEliminated || update.finishedElapsedMs != nil
        Task { [weak self] in
            guard let self else { return }
            let result = await self.arbiter.submitProgressTracked(update, hostReceivedAtMs: receivedAtMs)
            guard self.currentEpoch == epochCopy else { return }
            if result.didChange {
                self.standings = result.standings
                if !result.didTriggerFinish && self.phase != .finished {
                    self.scheduleHostStandingsBroadcast(force: isUrgent, reliable: isUrgent)
                }
            }
        }
    }

    private func scheduleHostStandingsBroadcast(force: Bool, reliable: Bool) {
        guard mode == .multiplayerHost, phase != .finished else { return }
        let now = MonotonicClock.nowSeconds()
        let sinceLast = now - lastHostBroadcastAt
        if force || sinceLast >= hostCoalesceInterval {
            hostCoalesceTask?.cancel()
            hostCoalesceTask = nil
            hostStandingsDirty = false
            lastHostBroadcastAt = now
            p2pSession.broadcast(
                .colorDropStandingsSync(epoch: currentEpoch, standings: standings),
                reliable: reliable
            )
            return
        }

        hostStandingsDirty = true
        guard hostCoalesceTask == nil else { return }
        let epochCopy = currentEpoch
        let delay = max(0.005, hostCoalesceInterval - sinceLast)
        hostCoalesceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((delay * 1_000_000_000.0).rounded()))
            guard !Task.isCancelled, let self else { return }
            self.hostCoalesceTask = nil
            guard self.currentEpoch == epochCopy,
                  self.mode == .multiplayerHost,
                  self.phase != .finished,
                  self.hostStandingsDirty else { return }
            self.hostStandingsDirty = false
            self.lastHostBroadcastAt = MonotonicClock.nowSeconds()
            self.p2pSession.broadcast(
                .colorDropStandingsSync(epoch: epochCopy, standings: self.standings),
                reliable: false
            )
        }
    }

    private func startHostHeartbeatLoop(epoch: UInt64) {
        hostHeartbeatTask?.cancel()
        hostHeartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled,
                      let self,
                      self.currentEpoch == epoch,
                      self.mode == .multiplayerHost,
                      self.phase == .playing else {
                    return
                }
                self.lastHostBroadcastAt = MonotonicClock.nowSeconds()
                self.p2pSession.broadcast(
                    .colorDropStandingsSync(epoch: epoch, standings: self.standings),
                    reliable: false
                )
            }
        }
    }

    private func mergeStandingsForClient(_ remoteStandings: [ColorDropPlayerProgress]) {
        var merged = remoteStandings
        if let idx = merged.firstIndex(where: { $0.playerId == localPlayerId }) {
            let remote = merged[idx]
            merged[idx].cleared = max(remote.cleared, engine.clearedCount)
            merged[idx].score = max(remote.score, engine.score)
            merged[idx].bestStreak = max(remote.bestStreak, engine.bestStreak)
            merged[idx].mistakes = max(remote.mistakes, engine.mistakes)
            if !remote.isEliminated && !isLocalEliminated {
                merged[idx].currentStreak = engine.currentStreak
                merged[idx].dangerPercent = engine.dangerPercent
            } else if isLocalEliminated {
                merged[idx].isEliminated = true
                merged[idx].dangerPercent = 100
            }
            merged = ColorDropRaceArbiter.rank(merged)
        }
        standings = merged
    }

    private func applyLocalProgressImmediately() {
        var updated = standings
        if let idx = updated.firstIndex(where: { $0.playerId == localPlayerId }) {
            updated[idx].cleared = engine.clearedCount
            updated[idx].score = engine.score
            updated[idx].currentStreak = engine.currentStreak
            updated[idx].bestStreak = engine.bestStreak
            updated[idx].mistakes = engine.mistakes
            updated[idx].dangerPercent = engine.dangerPercent
            updated[idx].isEliminated = isLocalEliminated
        } else {
            updated.append(
                ColorDropPlayerProgress(
                    playerId: localPlayerId,
                    displayName: p2pSession.localDisplayName,
                    character: p2pSession.localCharacter,
                    cleared: engine.clearedCount,
                    score: engine.score,
                    currentStreak: engine.currentStreak,
                    bestStreak: engine.bestStreak,
                    mistakes: engine.mistakes,
                    dangerPercent: engine.dangerPercent,
                    isEliminated: isLocalEliminated
                )
            )
        }
        standings = updated.count > 1 ? ColorDropRaceArbiter.rank(updated) : updated
    }

    // MARK: - Match Completion

    private func hostDidFinishRace(epoch: UInt64, finalStandings: [ColorDropPlayerProgress]) {
        guard mode == .multiplayerHost, epoch == currentEpoch, phase != .finished else { return }
        p2pSession.broadcast(
            .colorDropMatchFinished(epoch: epoch, finalStandings: finalStandings),
            reliable: true
        )
        finishMultiplayerRace(finalStandings: finalStandings)
    }

    private func finishMultiplayerRace(finalStandings: [ColorDropPlayerProgress]) {
        guard phase != .finished else { return }
        stopAllTasks()
        standings = ColorDropRaceArbiter.rank(finalStandings)
        phase = .finished
        if standings.first?.playerId == localPlayerId {
            ArcadeFeedback.shared.playVictory()
        } else {
            ArcadeFeedback.shared.playNeutralFinish()
        }
    }

    private func finishSoloRun(wonTimed: Bool) {
        guard phase != .finished else { return }
        stopAllTasks()
        didWinSoloTimed = wonTimed
        applyLocalProgressImmediately()

        if engine.clearedCount > soloBestCleared {
            soloBestCleared = engine.clearedCount
            UserDefaults.standard.set(soloBestCleared, forKey: "colorDrop.soloBestCleared")
        }
        if engine.score > soloHighScore {
            soloHighScore = engine.score
            UserDefaults.standard.set(soloHighScore, forKey: "colorDrop.soloHighScore")
        }
        if engine.bestStreak > soloBestStreak {
            soloBestStreak = engine.bestStreak
            UserDefaults.standard.set(soloBestStreak, forKey: "colorDrop.soloBestStreak")
        }

        if wonTimed || engine.clearedCount >= 20 {
            ArcadeFeedback.shared.playVictory()
        } else {
            ArcadeFeedback.shared.playNeutralFinish()
        }
        phase = .finished
    }

    private func stopAllTasks() {
        startTask?.cancel()
        startTask = nil
        physicsTickTask?.cancel()
        physicsTickTask = nil
        leadInTask?.cancel()
        leadInTask = nil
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
    }
}
