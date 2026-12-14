import Foundation
import SwiftUI

public enum OverloadGameMode: Equatable, Sendable {
    case solo
    case multiplayerHost
    case multiplayerClient
}

public enum OverloadPhase: Equatable, Sendable {
    case readyLeadIn
    case playing
    case paused
    case finished
}

/// Visual burst triggered inside the reactor core Canvas whenever an order clears or trips.
public struct OverloadCoreBurst: Identifiable, Equatable, Sendable {
    public let id: UInt64
    public let kind: OverloadEventKind
    public let accentHex: UInt32
    public let createdAtSeconds: Double
    public let label: String
    public let character: PlayableCharacter?

    public init(
        id: UInt64,
        kind: OverloadEventKind,
        accentHex: UInt32,
        createdAtSeconds: Double,
        label: String,
        character: PlayableCharacter?
    ) {
        self.id = id
        self.kind = kind
        self.accentHex = accentHex
        self.createdAtSeconds = createdAtSeconds
        self.label = label
        self.character = character
    }
}

/// Coordinates the live OVERLOAD! game loop across Solo (6-module dual-order zero-bot cockpit)
/// and host-authoritative 2–8 player local Wi-Fi co-op sessions.
@MainActor
public final class OverloadViewModel: ObservableObject {
    @Published public private(set) var mode: OverloadGameMode = .solo
    @Published public private(set) var phase: OverloadPhase = .readyLeadIn
    @Published public private(set) var config: OverloadConfig = .standard
    @Published public private(set) var countdownNumber: Int = 3
    @Published public private(set) var countdownProgress: Double = 0.0
    @Published public private(set) var remainingSeconds: Double? = nil
    @Published public private(set) var showGoFlash: Bool = false
    @Published public private(set) var snapshot: OverloadStateSnapshot?
    @Published public private(set) var finalSummary: OverloadTeamSummary?
    @Published public private(set) var playersById: [String: PlayerProfile] = [:]
    @Published public private(set) var activeBurst: OverloadCoreBurst?
    @Published public private(set) var wrongControlFlashId: UInt8?
    @Published public private(set) var shakeTrigger: Int = 0
    @Published public private(set) var shieldDamageTrigger: Int = 0
    @Published public private(set) var disconnectBanner: String?
    @Published public private(set) var isStartingMatch: Bool = false

    @Published public private(set) var soloBestScore: Int
    @Published public private(set) var soloBestSector: Int

    @Published private var optimisticValues: [UInt8: OptimisticControlEntry] = [:]

    private struct OptimisticControlEntry: Equatable {
        let value: UInt8
        let expiresAtMs: Int64
    }

    public let localPlayerId: String
    public let p2pSession: P2PMultiplayerSession

    private let arbiter = OverloadCoopArbiter()
    private var soloEngine: OverloadEngine?
    private var currentEpoch: UInt64 = 0
    private var lastAppliedVersion: UInt64 = 0
    private var lastHandledEventId: UInt64 = 0
    private var localActionSeq: UInt32 = 0
    private var localStartSeconds: Double = 0.0
    /// Additive delta mapping host monotonic milliseconds onto local monotonic milliseconds.
    private var hostToLocalDeltaMs: Int64 = 0
    private var soloPauseStartedMs: Int64?
    private var pausedFromLeadIn: Bool = false
    private var isPausedForBackground: Bool = false
    private var isPausedForExitPrompt: Bool = false
    private var lastCountdownTickSecond: Int = -1

    private var startTask: Task<Void, Never>?
    private var leadInTask: Task<Void, Never>?
    private var expiryTickTask: Task<Void, Never>?
    private var goFlashTask: Task<Void, Never>?
    private var wrongFlashTask: Task<Void, Never>?
    private var optimisticCleanupTask: Task<Void, Never>?

    private static let bestScoreKey = "minigames.overload.soloBestScore"
    private static let bestSectorKey = "minigames.overload.soloBestSector"

    public init(p2pSession: P2PMultiplayerSession) {
        self.p2pSession = p2pSession
        self.localPlayerId = p2pSession.localPlayerId
        self.soloBestScore = UserDefaults.standard.integer(forKey: Self.bestScoreKey)
        self.soloBestSector = UserDefaults.standard.integer(forKey: Self.bestSectorKey)
    }

    public var isHost: Bool { mode == .multiplayerHost }
    public var isSolo: Bool { mode == .solo }
    public var canRestart: Bool { mode == .solo || mode == .multiplayerHost }
    public var crewCount: Int { max(1, snapshot?.assignments.count ?? playersById.count) }

    public var localControlIds: [UInt8] {
        snapshot?.assignments.first(where: { $0.playerId == localPlayerId })?.controlIds ?? []
    }

    public var localDirectives: [OverloadDirective] {
        (snapshot?.directives ?? []).filter { $0.viewerPlayerId == localPlayerId }
    }

    public func displayedValue(for controlId: UInt8) -> UInt8 {
        if let entry = optimisticValues[controlId], entry.expiresAtMs > MonotonicClock.nowMs() {
            return entry.value
        }
        return snapshot?.controlValues[controlId] ?? 0
    }

    public func ownerCharacter(for directive: OverloadDirective) -> PlayableCharacter? {
        playersById[directive.ownerPlayerId]?.character
    }

    public func ownerDisplayName(for directive: OverloadDirective) -> String {
        if directive.ownerPlayerId == localPlayerId {
            return "Your deck"
        }
        return playersById[directive.ownerPlayerId]?.displayName ?? "Crew"
    }

    /// Normalized remaining fuse in `[0.0, 1.0]` evaluated against local monotonic milliseconds.
    public func fuseFraction(for directive: OverloadDirective, atLocalMs nowLocalMs: Int64) -> Double {
        let effectiveNow = frozenLocalNowMsIfPaused() ?? nowLocalMs
        let issuedLocal = directive.issuedHostMs &+ hostToLocalDeltaMs
        let deadlineLocal = directive.deadlineHostMs &+ hostToLocalDeltaMs
        let span = Double(max(1, deadlineLocal - issuedLocal))
        let remaining = Double(deadlineLocal - effectiveNow)
        return DeterministicMath.clamp(remaining / span, min: 0.0, max: 1.0)
    }

    public func remainingSeconds(for directive: OverloadDirective, atLocalMs nowLocalMs: Int64) -> Double {
        let effectiveNow = frozenLocalNowMsIfPaused() ?? nowLocalMs
        let deadlineLocal = directive.deadlineHostMs &+ hostToLocalDeltaMs
        return max(0.0, Double(deadlineLocal - effectiveNow) / 1_000.0)
    }

    /// Blends authoritative base core heat with the tightest active directive fuse urgency.
    public func effectiveHeat(atLocalMs nowLocalMs: Int64) -> Double {
        let base = snapshot?.heat ?? 0.16
        guard phase == .playing || phase == .paused else {
            return phase == .finished && (finalSummary?.victory == false) ? 1.0 : base
        }
        var maxUrgency = 0.0
        for dir in localDirectives {
            let remaining = fuseFraction(for: dir, atLocalMs: nowLocalMs)
            maxUrgency = max(maxUrgency, 1.0 - remaining)
        }
        return DeterministicMath.clamp(max(base, maxUrgency * 0.92), min: 0.08, max: 1.0)
    }

    // MARK: - Launch Entry Points

    public func startSolo(
        config: OverloadConfig = .standard,
        leadInMs: Int = 3_000,
        seed: UInt64? = nil
    ) {
        let resolvedSeed = seed ?? UInt64.random(in: 1...UInt64.max)
        resetForNewMatch(mode: .solo, config: config, leadInMs: leadInMs, stopArbiter: true)
        let epoch = currentEpoch

        let profile = p2pSession.localProfile
        var roster: [String: PlayerProfile] = [:]
        roster[profile.id] = profile
        playersById = roster

        let clampedLeadIn = max(0, leadInMs)
        let nowMs = MonotonicClock.nowMs()
        let targetStartMs = nowMs &+ Int64(clampedLeadIn)
        hostToLocalDeltaMs = 0
        localStartSeconds = Double(targetStartMs) / 1_000.0

        let engine = OverloadEngine(
            epoch: epoch,
            config: config,
            seed: resolvedSeed,
            startHostMs: targetStartMs,
            players: [profile]
        )
        soloEngine = engine
        let initial = engine.currentSnapshot()
        snapshot = initial
        lastAppliedVersion = initial.version

        ArcadeFeedback.shared.prepareHaptics()
        if clampedLeadIn == 0 {
            enterPlayingState(epoch: epoch)
        } else {
            runCountdown(epoch: epoch, targetLocalStartMs: targetStartMs, totalLeadInMs: clampedLeadIn)
        }
    }

    public func startMultiplayerAsHost(
        leadInMs: Int = 3_000,
        seed: UInt64? = nil
    ) {
        guard !isStartingMatch else { return }
        let selectedConfig = p2pSession.overloadConfig
        let resolvedSeed = seed ?? UInt64.random(in: 1...UInt64.max)
        let clampedLeadIn = max(0, leadInMs)

        resetForNewMatch(mode: .multiplayerHost, config: selectedConfig, leadInMs: clampedLeadIn, stopArbiter: false)
        isStartingMatch = true
        let epoch = currentEpoch
        let rosterList = p2pSession.players.isEmpty ? [p2pSession.localProfile] : p2pSession.players
        playersById = indexProfiles(rosterList)
        bindMultiplayerCallbacks()
        p2pSession.markMatchPhase(true)
        ArcadeFeedback.shared.prepareHaptics()

        startTask = Task { [weak self] in
            guard let self else { return }
            await self.arbiter.setHandlers(
                onStateSync: { [weak self] synced in
                    await MainActor.run {
                        self?.hostDidEmitSnapshot(synced)
                    }
                },
                onMatchFinished: { [weak self] finishedEpoch, summary in
                    await MainActor.run {
                        self?.hostDidEmitFinish(epoch: finishedEpoch, summary: summary)
                    }
                }
            )

            let hostStartMs = MonotonicClock.nowMs() &+ Int64(clampedLeadIn)
            let payload = await self.arbiter.startMatch(
                epoch: epoch,
                config: selectedConfig,
                seed: resolvedSeed,
                hostStartUptimeMs: hostStartMs,
                leadInMs: clampedLeadIn,
                players: rosterList
            )

            guard !Task.isCancelled,
                  self.currentEpoch == epoch,
                  self.mode == .multiplayerHost else {
                return
            }

            self.isStartingMatch = false
            self.hostToLocalDeltaMs = 0
            self.localStartSeconds = Double(payload.hostStartUptimeMs) / 1_000.0
            self.snapshot = payload.initialSnapshot
            self.lastAppliedVersion = payload.initialSnapshot.version

            self.p2pSession.broadcast(.overloadMatchStarted(payload: payload), reliable: true)

            if clampedLeadIn == 0 {
                self.enterPlayingState(epoch: epoch)
            } else {
                self.runCountdown(
                    epoch: epoch,
                    targetLocalStartMs: payload.hostStartUptimeMs,
                    totalLeadInMs: clampedLeadIn
                )
            }
        }
    }

    public func attachAsMultiplayerClient(_ payload: OverloadMatchStartPayload) {
        let clampedLeadIn = max(0, payload.leadInMs)
        resetForNewMatch(
            mode: .multiplayerClient,
            config: payload.config,
            leadInMs: clampedLeadIn,
            explicitEpoch: payload.epoch,
            stopArbiter: true
        )
        let epoch = payload.epoch
        let rosterList = p2pSession.players.isEmpty ? [p2pSession.localProfile] : p2pSession.players
        playersById = indexProfiles(rosterList)
        snapshot = payload.initialSnapshot
        lastAppliedVersion = payload.initialSnapshot.version
        bindMultiplayerCallbacks()
        ArcadeFeedback.shared.prepareHaptics()

        startTask = Task { [weak self] in
            guard let self else { return }
            let targetLocalStartMs = await self.p2pSession.clockSync.safeLocalStartMs(
                hostStartUptimeMs: payload.hostStartUptimeMs,
                leadInMs: clampedLeadIn
            )
            guard !Task.isCancelled,
                  self.currentEpoch == epoch,
                  self.mode == .multiplayerClient,
                  self.phase != .finished else {
                return
            }

            self.hostToLocalDeltaMs = targetLocalStartMs &- payload.hostStartUptimeMs
            self.localStartSeconds = Double(targetLocalStartMs) / 1_000.0

            let remainingLeadIn = Int(max(0, targetLocalStartMs - MonotonicClock.nowMs()))
            if remainingLeadIn == 0 {
                self.enterPlayingState(epoch: epoch)
            } else {
                self.runCountdown(
                    epoch: epoch,
                    targetLocalStartMs: targetLocalStartMs,
                    totalLeadInMs: max(clampedLeadIn, remainingLeadIn)
                )
            }
        }
    }

    public func restartFromResults(with nextConfig: OverloadConfig) {
        guard !isStartingMatch else { return }
        if mode == .solo {
            startSolo(config: nextConfig)
        } else if mode == .multiplayerHost {
            p2pSession.overloadConfig = nextConfig
            startMultiplayerAsHost()
        }
    }

    // MARK: - Player Control Interaction

    public func actuateControl(_ controlId: UInt8, newValue: UInt8) {
        guard phase == .playing, finalSummary == nil else { return }
        guard localControlIds.contains(controlId) else { return }

        let spec = OverloadCatalog.module(for: controlId)
        guard let validValue = OverloadRules.normalizedInputValue(newValue, for: spec.kind) else {
            return
        }

        if spec.kind != .press {
            let currentShown = displayedValue(for: controlId)
            let matchesDirective = localDirectives.contains {
                $0.controlId == controlId && $0.targetValue == validValue
            } || (snapshot?.directives.contains {
                $0.controlId == controlId && $0.targetValue == validValue
            } ?? false)
            if currentShown == validValue && !matchesDirective {
                return
            }
        }

        ArcadeFeedback.shared.playSwitchSnap()

        let nowLocalMs = MonotonicClock.nowMs()
        if mode == .solo {
            guard var engine = soloEngine else { return }
            if let transition = engine.applyAction(
                senderPlayerId: localPlayerId,
                controlId: controlId,
                newValue: validValue,
                nowHostMs: nowLocalMs
            ) {
                soloEngine = engine
                applyAuthoritativeSnapshot(transition.snapshot)
                if let summary = transition.summary {
                    finishMatch(summary: summary)
                }
            }
            return
        }

        // Apply 0ms optimistic state snap for toggles and discrete levels while host verifies.
        if spec.kind != .press {
            optimisticValues[controlId] = OptimisticControlEntry(
                value: validValue,
                expiresAtMs: nowLocalMs &+ 650
            )
            scheduleOptimisticCleanup(afterNs: 680_000_000)
        }

        localActionSeq &+= 1
        let action = OverloadActionPayload(
            epoch: currentEpoch,
            seq: localActionSeq,
            playerId: localPlayerId,
            controlId: controlId,
            newValue: validValue,
            clientActionHostMs: nowLocalMs &- hostToLocalDeltaMs
        )

        if mode == .multiplayerHost {
            Task { [weak self] in
                guard let self else { return }
                await self.arbiter.submitAction(
                    action,
                    senderId: self.localPlayerId,
                    nowHostMs: nowLocalMs
                )
            }
        } else {
            p2pSession.sendToHost(.overloadControlAction(payload: action), reliable: true)
        }
    }

    // MARK: - Lifecycle & Pause

    public func setExitPromptPresented(_ presented: Bool) {
        isPausedForExitPrompt = presented
        updateSoloPauseState()
    }

    public func handleScenePhase(_ scenePhase: ScenePhase) {
        switch scenePhase {
        case .inactive, .background:
            isPausedForBackground = true
            updateSoloPauseState()
        case .active:
            isPausedForBackground = false
            updateSoloPauseState()
        @unknown default:
            break
        }
    }

    public func cancelActiveMatch() {
        let priorEpoch = currentEpoch
        currentEpoch &+= 1
        isStartingMatch = false
        stopAllTasks()
        clearOwnedMultiplayerCallbacks()
        soloEngine = nil
        soloPauseStartedMs = nil
        pausedFromLeadIn = false
        isPausedForBackground = false
        isPausedForExitPrompt = false
        optimisticValues.removeAll()
        Task { await arbiter.stop(ifEpoch: priorEpoch) }
    }

    public func leaveMatch() {
        let leavingMode = mode
        let leavingEpoch = currentEpoch
        cancelActiveMatch()
        if leavingMode == .multiplayerHost {
            p2pSession.broadcast(.returnToLobby(epoch: leavingEpoch), reliable: true)
            p2pSession.markMatchPhase(false)
        } else if leavingMode == .multiplayerClient {
            p2pSession.disconnect()
        }
    }

    // MARK: - Private Flow

    private func resetForNewMatch(
        mode: OverloadGameMode,
        config: OverloadConfig,
        leadInMs: Int,
        explicitEpoch: UInt64? = nil,
        stopArbiter: Bool
    ) {
        let priorEpoch = self.currentEpoch
        stopAllTasks()
        clearOwnedMultiplayerCallbacks()
        self.mode = mode
        self.config = config
        self.currentEpoch = explicitEpoch ?? (self.currentEpoch &+ 1)
        self.lastAppliedVersion = 0
        self.lastHandledEventId = 0
        self.localActionSeq = 0
        self.lastCountdownTickSecond = -1
        self.soloEngine = nil
        self.finalSummary = nil
        self.activeBurst = nil
        self.wrongControlFlashId = nil
        self.disconnectBanner = nil
        self.isStartingMatch = false
        self.soloPauseStartedMs = nil
        self.pausedFromLeadIn = false
        self.isPausedForBackground = false
        self.isPausedForExitPrompt = false
        self.optimisticValues.removeAll()
        self.showGoFlash = false
        self.countdownProgress = 0.0
        self.countdownNumber = leadInMs > 0 ? 3 : 0
        self.remainingSeconds = config.durationSeconds
        self.phase = leadInMs > 0 ? .readyLeadIn : .playing
        if stopArbiter {
            Task { await arbiter.stop(ifEpoch: priorEpoch) }
        }
    }

    private func runCountdown(epoch: UInt64, targetLocalStartMs: Int64, totalLeadInMs: Int) {
        leadInTask?.cancel()
        leadInTask = Task { [weak self] in
            guard let self else { return }
            let completed = await SynchronizedLeadIn.run(
                targetLocalStartMs: targetLocalStartMs,
                totalLeadInMs: totalLeadInMs,
                onTick: { [weak self] secondsRemaining, progress in
                    guard let self, self.currentEpoch == epoch else { return }
                    self.countdownNumber = secondsRemaining
                    self.countdownProgress = progress
                    if secondsRemaining > 0 && secondsRemaining != self.lastCountdownTickSecond {
                        self.lastCountdownTickSecond = secondsRemaining
                        ArcadeFeedback.shared.playTick()
                    }
                },
                shouldContinue: { [weak self] in
                    guard let self else { return false }
                    return self.currentEpoch == epoch && self.phase == .readyLeadIn
                }
            )
            guard completed, !Task.isCancelled, self.currentEpoch == epoch else { return }
            self.enterPlayingState(epoch: epoch)
        }
    }

    private func enterPlayingState(epoch: UInt64) {
        guard currentEpoch == epoch, finalSummary == nil else { return }
        countdownNumber = 0
        countdownProgress = 1.0
        phase = .playing
        showGoFlash = !ArcadeTheme.isUITestQuiesce
        ArcadeFeedback.shared.playRoundStart()

        // Preserve synced localStartSeconds verbatim (never overwrite with MonotonicClock.nowSeconds()).
        if localStartSeconds <= 0 {
            localStartSeconds = Double(MonotonicClock.nowMs()) / 1_000.0
        }

        if showGoFlash {
            goFlashTask?.cancel()
            goFlashTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 520_000_000)
                guard let self, !Task.isCancelled, self.currentEpoch == epoch else { return }
                self.showGoFlash = false
            }
        }

        if mode == .solo || mode == .multiplayerHost || config.durationSeconds != nil {
            startExpiryTicker(epoch: epoch)
        }
        updateSoloPauseState()
    }

    private func startExpiryTicker(epoch: UInt64) {
        expiryTickTask?.cancel()
        guard !ArcadeTheme.isUITestQuiesce else { return }

        expiryTickTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 75_000_000)
                guard !Task.isCancelled,
                      self.currentEpoch == epoch,
                      self.finalSummary == nil else {
                    return
                }
                guard self.phase == .playing else { continue }
                let nowMs = MonotonicClock.nowMs()

                if let limitSec = self.config.durationSeconds {
                    let elapsed = max(0.0, (Double(nowMs) / 1_000.0) - self.localStartSeconds)
                    let nextRem = max(0.0, limitSec - elapsed)
                    let prevWhole = Int(ceil(self.remainingSeconds ?? limitSec))
                    let nextWhole = Int(ceil(nextRem))
                    if prevWhole != nextWhole || nextRem <= 0.001 {
                        self.remainingSeconds = nextRem
                    }
                    if nextRem <= 0.001 {
                        if self.mode == .solo {
                            if var engine = self.soloEngine, let transition = engine.finishByTimeLimit() {
                                self.soloEngine = engine
                                self.applyAuthoritativeSnapshot(transition.snapshot)
                                if let summary = transition.summary {
                                    self.finishMatch(summary: summary)
                                }
                            }
                            return
                        } else if self.mode == .multiplayerHost {
                            await self.arbiter.finishByTimeLimit(epoch: epoch)
                            return
                        } else {
                            // Client only runs this loop for the timed countdown display; stop ticking once zero.
                            return
                        }
                    }
                }

                if self.mode == .solo {
                    guard var engine = self.soloEngine else { continue }
                    if let transition = engine.processExpirations(nowHostMs: nowMs) {
                        self.soloEngine = engine
                        self.applyAuthoritativeSnapshot(transition.snapshot)
                        if let summary = transition.summary {
                            self.finishMatch(summary: summary)
                            return
                        }
                    }
                } else if self.mode == .multiplayerHost {
                    await self.arbiter.tickExpirations(epoch: epoch, nowHostMs: nowMs)
                }
            }
        }
    }

    private func updateSoloPauseState() {
        guard mode == .solo, finalSummary == nil else { return }
        let shouldPause = isPausedForBackground || isPausedForExitPrompt

        if shouldPause && (phase == .playing || phase == .readyLeadIn) {
            soloPauseStartedMs = MonotonicClock.nowMs()
            pausedFromLeadIn = (phase == .readyLeadIn)
            leadInTask?.cancel()
            leadInTask = nil
            phase = .paused
        } else if !shouldPause && phase == .paused {
            if let pausedAt = soloPauseStartedMs {
                let delta = max(0, MonotonicClock.nowMs() &- pausedAt)
                localStartSeconds = Double(Int64((localStartSeconds * 1_000.0).rounded()) &+ delta) / 1_000.0
                if var engine = soloEngine {
                    engine.shiftClocks(by: delta)
                    soloEngine = engine
                    let shifted = engine.currentSnapshot()
                    snapshot = shifted
                    lastAppliedVersion = shifted.version
                }
            }
            soloPauseStartedMs = nil
            if pausedFromLeadIn {
                pausedFromLeadIn = false
                let targetMs = Int64((localStartSeconds * 1_000.0).rounded())
                let remainingMs = Int(max(0, targetMs - MonotonicClock.nowMs()))
                if remainingMs == 0 {
                    enterPlayingState(epoch: currentEpoch)
                } else {
                    phase = .readyLeadIn
                    runCountdown(epoch: currentEpoch, targetLocalStartMs: targetMs, totalLeadInMs: max(1, remainingMs))
                }
            } else {
                phase = .playing
            }
        }
    }

    private func frozenLocalNowMsIfPaused() -> Int64? {
        if phase == .readyLeadIn {
            return Int64((localStartSeconds * 1_000.0).rounded())
        }
        if phase == .paused {
            return soloPauseStartedMs
        }
        return nil
    }

    // MARK: - Multiplayer Bindings (Preserves AppState's onOverloadMatchStarted)

    private func bindMultiplayerCallbacks() {
        if mode == .multiplayerHost {
            p2pSession.onOverloadControlActionReceived = { [weak self] action, senderId in
                guard let self, action.epoch == self.currentEpoch else { return }
                let nowHostMs = MonotonicClock.nowMs()
                Task { [weak self] in
                    guard let self else { return }
                    await self.arbiter.submitAction(action, senderId: senderId, nowHostMs: nowHostMs)
                }
            }
            p2pSession.onPlayerDisconnectedDuringMatch = { [weak self] playerId in
                guard let self, self.mode == .multiplayerHost else { return }
                let nowHostMs = MonotonicClock.nowMs()
                Task { [weak self] in
                    guard let self else { return }
                    await self.arbiter.removePlayer(playerId: playerId, nowHostMs: nowHostMs)
                }
            }
        } else {
            p2pSession.onOverloadStateSync = { [weak self] synced in
                self?.clientDidReceiveSnapshot(synced)
            }
            p2pSession.onOverloadMatchFinished = { [weak self] epoch, summary in
                guard let self, epoch == self.currentEpoch else { return }
                self.finishMatch(summary: summary)
            }
            p2pSession.onHostDisconnected = { [weak self] in
                guard let self, self.finalSummary == nil else { return }
                self.disconnectBanner = "Host left the reactor room."
                self.stopAllTasks()
            }
        }
    }

    private func clearOwnedMultiplayerCallbacks() {
        p2pSession.onOverloadControlActionReceived = nil
        p2pSession.onOverloadStateSync = nil
        p2pSession.onOverloadMatchFinished = nil
        p2pSession.onPlayerDisconnectedDuringMatch = nil
        p2pSession.onHostDisconnected = nil
    }

    private func hostDidEmitSnapshot(_ synced: OverloadStateSnapshot) {
        guard synced.epoch == currentEpoch else { return }
        applyAuthoritativeSnapshot(synced)
        p2pSession.broadcast(.overloadStateSync(payload: synced), reliable: true)
    }

    private func hostDidEmitFinish(epoch: UInt64, summary: OverloadTeamSummary) {
        guard epoch == currentEpoch, finalSummary == nil else { return }
        p2pSession.broadcast(.overloadMatchFinished(epoch: epoch, summary: summary), reliable: true)
        finishMatch(summary: summary)
    }

    private func clientDidReceiveSnapshot(_ synced: OverloadStateSnapshot) {
        guard synced.epoch == currentEpoch,
              synced.version > lastAppliedVersion,
              phase != .finished else {
            return
        }
        applyAuthoritativeSnapshot(synced)
    }

    private func applyAuthoritativeSnapshot(_ synced: OverloadStateSnapshot) {
        guard synced.version >= lastAppliedVersion else { return }
        let previousShields = snapshot?.shields ?? synced.shields
        snapshot = synced
        lastAppliedVersion = synced.version

        // Reconcile optimistic snapshots once acknowledged by value match or local event.
        if !optimisticValues.isEmpty {
            let nowMs = MonotonicClock.nowMs()
            let localActedControl = synced.lastEvent?.actorPlayerId == localPlayerId
                ? synced.lastEvent?.controlId
                : nil
            var remaining: [UInt8: OptimisticControlEntry] = [:]
            for (cid, entry) in optimisticValues {
                if entry.expiresAtMs <= nowMs { continue }
                if synced.controlValues[cid] == entry.value { continue }
                if localActedControl == cid { continue }
                remaining[cid] = entry
            }
            optimisticValues = remaining
        }

        if synced.shields < previousShields {
            shieldDamageTrigger += 1
        }

        if let event = synced.lastEvent, event.id != lastHandledEventId {
            lastHandledEventId = event.id
            triggerEventFeedback(event, combo: synced.teamCombo)
        }
    }

    private func triggerEventFeedback(_ event: OverloadEvent, combo: Int) {
        let nowSec = MonotonicClock.nowSeconds()
        let actorCharacter = event.actorPlayerId.flatMap { playersById[$0]?.character }
        let accentHex: UInt32
        switch event.kind {
        case .fixed:
            accentHex = event.controlId.map { OverloadCatalog.module(for: $0).accent.primaryHex } ?? 0x2ED47A
            ArcadeFeedback.shared.playVentSuccess(comboStep: combo)
        case .sectorCleared:
            accentHex = 0x2ED47A
            ArcadeFeedback.shared.playVentSuccess(comboStep: max(4, combo + 2))
        case .wrongTap:
            accentHex = 0xF43F5E
            if event.actorPlayerId == localPlayerId {
                shakeTrigger += 1
                wrongControlFlashId = event.controlId
                ArcadeFeedback.shared.playWrong()
                wrongFlashTask?.cancel()
                wrongFlashTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 260_000_000)
                    guard let self, !Task.isCancelled else { return }
                    self.wrongControlFlashId = nil
                }
            }
        case .expired:
            accentHex = 0xFF5252
            shakeTrigger += 1
            ArcadeFeedback.shared.playHullAlarm()
        case .reassigned:
            accentHex = 0xFFBE2E
            ArcadeFeedback.shared.playTick()
        }

        activeBurst = OverloadCoreBurst(
            id: event.id,
            kind: event.kind,
            accentHex: accentHex,
            createdAtSeconds: nowSec,
            label: event.message,
            character: actorCharacter
        )
    }

    private func finishMatch(summary: OverloadTeamSummary) {
        guard finalSummary == nil else { return }
        stopAllTasks()
        optimisticValues.removeAll()
        finalSummary = summary
        phase = .finished
        isStartingMatch = false

        if mode == .solo {
            if summary.teamScore > soloBestScore {
                soloBestScore = summary.teamScore
                UserDefaults.standard.set(soloBestScore, forKey: Self.bestScoreKey)
            }
            if summary.reachedSector > soloBestSector {
                soloBestSector = summary.reachedSector
                UserDefaults.standard.set(soloBestSector, forKey: Self.bestSectorKey)
            }
        }

        if summary.victory {
            ArcadeFeedback.shared.playVictory()
        } else if mode == .solo && summary.sectorsCleared >= 3 {
            ArcadeFeedback.shared.playVictory()
        } else {
            ArcadeFeedback.shared.playNeutralFinish()
        }
    }

    private func scheduleOptimisticCleanup(afterNs: UInt64) {
        optimisticCleanupTask?.cancel()
        optimisticCleanupTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: afterNs)
            guard let self, !Task.isCancelled else { return }
            let nowMs = MonotonicClock.nowMs()
            self.optimisticValues = self.optimisticValues.filter { $0.value.expiresAtMs > nowMs }
        }
    }

    private func stopAllTasks() {
        startTask?.cancel()
        startTask = nil
        leadInTask?.cancel()
        leadInTask = nil
        expiryTickTask?.cancel()
        expiryTickTask = nil
        goFlashTask?.cancel()
        goFlashTask = nil
        wrongFlashTask?.cancel()
        wrongFlashTask = nil
        optimisticCleanupTask?.cancel()
        optimisticCleanupTask = nil
    }

    private func indexProfiles(_ profiles: [PlayerProfile]) -> [String: PlayerProfile] {
        var map: [String: PlayerProfile] = [:]
        for profile in profiles {
            map[profile.id] = profile
        }
        return map
    }
}
