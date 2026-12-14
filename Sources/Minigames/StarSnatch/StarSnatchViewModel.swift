import SwiftUI

public enum StarSnatchMode: Equatable, Sendable {
    case solo
    case multiplayerHost
    case multiplayerClient
}

public enum StarSnatchPhase: Equatable, Sendable {
    case readyLeadIn
    case standoff
    case cueLive
    case hitStop
    case roundReveal
    case finished
}

public struct SnatchRevealBanner: Equatable, Sendable {
    public let headline: String
    public let detail: String
    public let reactionMs: Int?
    public let runnerUpLine: String?
    public let isPositive: Bool
    public let isFoul: Bool
    public let winnerPlayerId: String?
    public let winnerCharacter: PlayableCharacter?
    public let isFinalMultiplier: Bool

    public init(
        headline: String,
        detail: String,
        reactionMs: Int? = nil,
        runnerUpLine: String? = nil,
        isPositive: Bool,
        isFoul: Bool = false,
        winnerPlayerId: String? = nil,
        winnerCharacter: PlayableCharacter? = nil,
        isFinalMultiplier: Bool = false
    ) {
        self.headline = headline
        self.detail = detail
        self.reactionMs = reactionMs
        self.runnerUpLine = runnerUpLine
        self.isPositive = isPositive
        self.isFoul = isFoul
        self.winnerPlayerId = winnerPlayerId
        self.winnerCharacter = winnerCharacter
        self.isFinalMultiplier = isFinalMultiplier
    }
}

/// Manages solo survival Reflex Trial and clock-synced 2–8 player STAR SNATCH! duels.
@MainActor
public final class StarSnatchViewModel: ObservableObject {
    @Published public private(set) var mode: StarSnatchMode = .solo
    @Published public private(set) var phase: StarSnatchPhase = .readyLeadIn
    @Published public private(set) var config: StarSnatchConfig = .standard
    @Published public private(set) var currentRound: SnatchRoundDescriptor?
    @Published public private(set) var roundIndex: Int = 0
    @Published public private(set) var countdownNumber: Int = 3
    @Published public private(set) var countdownProgress: Double = 0.0
    @Published public private(set) var isInitialCountdown: Bool = true
    @Published public private(set) var showGoFlash: Bool = false
    @Published public private(set) var roundLocalStartSeconds: Double = 0
    @Published public private(set) var spotlightFlickerMs: Int?

    @Published public private(set) var isPaused: Bool = false
    @Published public private(set) var pausedAtSeconds: Double?
    @Published public private(set) var isExitDialogPresented: Bool = false

    @Published public private(set) var standings: [SnatchPlayerScore] = []
    @Published public private(set) var soloScore: Int = 0
    @Published public private(set) var soloStreak: Int = 0
    @Published public private(set) var soloBestStreak: Int = 0
    @Published public private(set) var soloLives: Int = StarSnatchEngine.soloStartingLives
    @Published public private(set) var soloMaxLives: Int = StarSnatchEngine.soloStartingLives
    @Published public private(set) var soloRemainingSeconds: Double? = nil
    @Published public private(set) var soloRoundsCleared: Int = 0
    @Published public private(set) var soloRunBestReactionMs: Int?
    @Published public private(set) var soloBestReactionMs: Int?
    @Published public private(set) var soloBestRound: Int = 0

    @Published public private(set) var localFouledThisRound: Bool = false
    @Published public private(set) var localClaimedThisRound: Bool = false
    @Published public private(set) var localPendingReactionMs: Int?
    @Published public private(set) var foulFlashTrigger: Int = 0
    @Published public private(set) var latestFoulCallout: String?
    @Published public private(set) var hitStopFrozenElapsedSeconds: Double?
    @Published public private(set) var revealStartedAtSeconds: Double = 0
    @Published public private(set) var revealBanner: SnatchRevealBanner?
    @Published public private(set) var lastOutcome: SnatchRoundOutcome?
    @Published public private(set) var disconnectBanner: String?
    @Published public private(set) var isStartingRematch: Bool = false

    public let localPlayerId: String

    private let p2pSession: P2PMultiplayerSession
    private let arbiter = StarSnatchArbiter()
    private var currentEpoch: UInt64 = 0
    private var matchSeed: UInt64 = 0
    private var callbacksBound: Bool = false
    private var pausedByBackground: Bool = false
    private var lastCountdownTickNumber: Int = -1

    private var startTask: Task<Void, Never>?
    private var stopArbiterTask: Task<Void, Never>?
    private var leadInTask: Task<Void, Never>?
    private var cueScheduleTask: Task<Void, Never>?
    private var feintTasks: [Task<Void, Never>] = []
    private var heartbeatTask: Task<Void, Never>?
    private var soloTimeoutTask: Task<Void, Never>?
    private var hitStopTask: Task<Void, Never>?
    private var roundAdvanceTask: Task<Void, Never>?
    private var goFlashTask: Task<Void, Never>?
    private var foulBannerTask: Task<Void, Never>?
    private var soloClockTask: Task<Void, Never>?
    private var soloTimerEndSeconds: Double = 0.0

    private static let bestReactionKey = "minigames.starSnatch.soloBestReactionMs"
    private static let bestRoundKey = "minigames.starSnatch.soloBestRound"

    public init(p2pSession: P2PMultiplayerSession) {
        self.p2pSession = p2pSession
        self.localPlayerId = p2pSession.localPlayerId
        let savedReaction = UserDefaults.standard.integer(forKey: Self.bestReactionKey)
        self.soloBestReactionMs = savedReaction > 0 ? savedReaction : nil
        self.soloBestRound = max(0, UserDefaults.standard.integer(forKey: Self.bestRoundKey))
    }

    public var localCharacter: PlayableCharacter {
        p2pSession.localCharacter
    }

    public var localDisplayName: String {
        let trimmed = p2pSession.localDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Player" : trimmed
    }

    public var isSolo: Bool {
        mode == .solo
    }

    public var isHost: Bool {
        mode == .multiplayerHost
    }

    public var canRestart: Bool {
        mode == .solo || mode == .multiplayerHost
    }

    public var soloCurrentTargetWindowMs: Int {
        StarSnatchEngine.soloTargetWindowMs(forRoundIndex: roundIndex, difficulty: config.difficulty)
    }

    public var totalMultiplayerRounds: Int {
        currentRound?.totalRounds ?? config.totalRounds
    }

    public var localScoreValue: Int {
        if isSolo {
            return soloScore
        }
        return standings.first(where: { $0.playerId == localPlayerId })?.score ?? 0
    }

    // MARK: - Lifecycle Entry Points

    public func startSolo(
        config: StarSnatchConfig = .standard,
        leadInMs: Int = StarSnatchEngine.firstRoundLeadInMs,
        seed: UInt64? = nil
    ) {
        cancelActiveMatch()
        let nextEpoch = bumpEpoch()
        let resolvedSeed = seed ?? UInt64.random(in: 1...UInt64.max)

        self.mode = .solo
        self.config = config
        self.matchSeed = resolvedSeed
        self.roundIndex = 0
        self.soloScore = 0
        self.soloStreak = 0
        self.soloBestStreak = 0
        self.soloLives = config.soloLives
        self.soloMaxLives = config.soloLives
        self.soloRemainingSeconds = config.soloDurationSeconds
        self.soloRoundsCleared = 0
        self.soloRunBestReactionMs = nil
        self.lastOutcome = nil
        self.revealBanner = nil
        self.disconnectBanner = nil
        self.latestFoulCallout = nil
        self.standings = [
            SnatchPlayerScore(
                playerId: localPlayerId,
                displayName: localDisplayName,
                character: localCharacter,
                score: 0,
                wins: 0,
                streak: 0,
                bestReactionMs: nil,
                fouls: 0,
                isConnected: true,
                fouledCurrentRound: false
            )
        ]
        ArcadeFeedback.shared.prepareHaptics()

        let safeLeadIn = max(0, leadInMs)
        let nowMs = MonotonicClock.nowMs()
        let targetLocalStartMs = nowMs &+ Int64(safeLeadIn)
        let descriptor = StarSnatchEngine.generateRound(
            epoch: nextEpoch,
            roundIndex: 0,
            totalRounds: 99,
            seed: resolvedSeed,
            difficulty: config.difficulty,
            hostStartUptimeMs: targetLocalStartMs,
            leadInMs: safeLeadIn,
            isSolo: true
        )
        beginLocalRound(descriptor: descriptor, targetLocalStartMs: targetLocalStartMs, expectedMode: .solo)
    }

    public func startMultiplayerAsHost(
        leadInMs: Int = StarSnatchEngine.firstRoundLeadInMs,
        seed: UInt64? = nil
    ) {
        cancelActiveMatch(stopArbiter: false)
        let nextEpoch = bumpEpoch()
        let resolvedSeed = seed ?? UInt64.random(in: 1...UInt64.max)
        let activeConfig = p2pSession.starSnatchConfig
        let roster = p2pSession.players.isEmpty ? [p2pSession.localProfile] : p2pSession.players
        let safeLeadIn = max(0, leadInMs)

        self.mode = .multiplayerHost
        self.config = activeConfig
        self.soloRemainingSeconds = nil
        self.matchSeed = resolvedSeed
        self.roundIndex = 0
        self.currentRound = nil
        self.lastOutcome = nil
        self.revealBanner = nil
        self.disconnectBanner = nil
        self.latestFoulCallout = nil
        self.localFouledThisRound = false
        self.localClaimedThisRound = false
        self.localPendingReactionMs = nil
        self.hitStopFrozenElapsedSeconds = nil
        self.showGoFlash = false
        self.isInitialCountdown = safeLeadIn >= 1_500
        self.countdownNumber = initialCountdownDigit(for: safeLeadIn)
        self.countdownProgress = 0.0
        self.phase = .readyLeadIn
        self.standings = deduplicatedInitialScores(from: roster)

        p2pSession.markMatchPhase(true)
        bindMultiplayerCallbacks()
        ArcadeFeedback.shared.prepareHaptics()

        startTask = Task { [weak self] in
            guard let self else { return }
            if let pendingStop = self.stopArbiterTask {
                self.stopArbiterTask = nil
                await pendingStop.value
            }
            guard !Task.isCancelled,
                  self.currentEpoch == nextEpoch,
                  self.mode == .multiplayerHost else {
                return
            }
            await self.arbiter.setRoundResolvedHandler { [weak self] outcome in
                await MainActor.run { [weak self] in
                    self?.hostBroadcastAndApplyOutcome(outcome)
                }
            }
            await self.arbiter.setMatchFinishedHandler { [weak self] finishedEpoch, finalStandings in
                await MainActor.run { [weak self] in
                    self?.hostBroadcastAndFinishMatch(epoch: finishedEpoch, finalStandings: finalStandings)
                }
            }

            let basePayload = await self.arbiter.startMatch(
                epoch: nextEpoch,
                config: activeConfig,
                seed: resolvedSeed,
                players: roster
            )
            let targetHostStartMs = MonotonicClock.nowMs() &+ Int64(safeLeadIn)
            let round0 = await self.arbiter.beginRound(
                roundIndex: 0,
                hostStartUptimeMs: targetHostStartMs,
                leadInMs: safeLeadIn,
                enableAutoTimeout: true
            )
            guard !Task.isCancelled,
                  self.currentEpoch == nextEpoch,
                  self.mode == .multiplayerHost else {
                return
            }

            let startPayload = SnatchMatchStartPayload(
                epoch: basePayload.epoch,
                config: basePayload.config,
                seed: basePayload.seed,
                standings: basePayload.standings,
                initialRound: round0
            )
            self.standings = startPayload.standings
            self.resetRoundFlagsInStandings()
            self.p2pSession.broadcast(.starSnatchMatchStarted(payload: startPayload), reliable: true)
            if let round0 {
                self.beginLocalRound(
                    descriptor: round0,
                    targetLocalStartMs: round0.hostStartUptimeMs,
                    expectedMode: .multiplayerHost
                )
            }
        }
    }

    public func attachAsMultiplayerClient(_ payload: SnatchMatchStartPayload) {
        cancelActiveMatch()
        self.currentEpoch = payload.epoch
        self.mode = .multiplayerClient
        self.config = payload.config
        self.soloRemainingSeconds = nil
        self.matchSeed = payload.seed
        self.roundIndex = 0
        self.currentRound = nil
        self.standings = payload.standings
        self.lastOutcome = nil
        self.revealBanner = nil
        self.disconnectBanner = nil
        self.latestFoulCallout = nil
        self.localFouledThisRound = false
        self.localClaimedThisRound = false
        self.localPendingReactionMs = nil
        self.hitStopFrozenElapsedSeconds = nil
        self.showGoFlash = false
        self.isInitialCountdown = true
        self.countdownNumber = 3
        self.countdownProgress = 0.0
        self.phase = .readyLeadIn
        self.isStartingRematch = false

        bindMultiplayerCallbacks()
        ArcadeFeedback.shared.prepareHaptics()

        if let initialRound = payload.initialRound {
            clientHandleRoundStarted(initialRound)
        }
    }

    /// Guarded Play Again entry point blocking double-taps during rematch transition or countdown.
    public func requestPlayAgain(with nextConfig: StarSnatchConfig) {
        guard canRestart, !isStartingRematch, phase != .readyLeadIn else { return }
        isStartingRematch = true
        if mode == .solo {
            startSolo(config: nextConfig)
        } else if mode == .multiplayerHost {
            p2pSession.starSnatchConfig = nextConfig
            startMultiplayerAsHost()
        }
        isStartingRematch = false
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

    public func cancelActiveMatch() {
        cancelActiveMatch(stopArbiter: true)
    }

    private func cancelActiveMatch(stopArbiter: Bool) {
        currentEpoch &+= 1
        isStartingRematch = false
        isPaused = false
        pausedAtSeconds = nil
        pausedByBackground = false
        isExitDialogPresented = false
        showGoFlash = false
        lastCountdownTickNumber = -1
        cancelAllTasks()
        clearOwnedMultiplayerCallbacks()
        if stopArbiter {
            let arbiterRef = arbiter
            let previousStop = stopArbiterTask
            stopArbiterTask = Task {
                await previousStop?.value
                await arbiterRef.stop()
            }
        }
    }

    public func handleScenePhase(_ scenePhase: ScenePhase) {
        switch scenePhase {
        case .background:
            ArcadeFeedback.shared.pauseForBackground()
            if isSolo && (phase == .standoff || phase == .cueLive) {
                pausedByBackground = true
                pauseSoloTimersIfNeeded()
            }
        case .inactive:
            if isSolo && (phase == .standoff || phase == .cueLive) {
                pausedByBackground = true
                pauseSoloTimersIfNeeded()
            }
        case .active:
            break
        @unknown default:
            break
        }
    }

    public func setExitDialogPresented(_ presented: Bool) {
        isExitDialogPresented = presented
        guard isSolo else { return }
        if presented {
            if phase == .standoff || phase == .cueLive {
                pauseSoloTimersIfNeeded()
            }
        } else if isPaused && !pausedByBackground {
            resumeSolo()
        }
    }

    public func resumeSolo() {
        guard isSolo, isPaused, !isExitDialogPresented,
              let pausedAt = pausedAtSeconds,
              let descriptor = currentRound else {
            return
        }
        let now = MonotonicClock.nowSeconds()
        let pausedDuration = max(0.0, now - pausedAt)
        roundLocalStartSeconds += pausedDuration
        if soloRemainingSeconds != nil {
            soloTimerEndSeconds += pausedDuration
        }
        isPaused = false
        pausedAtSeconds = nil
        pausedByBackground = false
        scheduleActiveRoundTimers(for: descriptor, expectedMode: .solo)
        startSoloClockIfNeeded(epoch: currentEpoch)
    }

    // MARK: - 0ms Touch-Down Input

    public func handleTapDown(atSeconds tapSeconds: Double = MonotonicClock.nowSeconds()) {
        guard !isPaused,
              !isExitDialogPresented,
              disconnectBanner == nil,
              !localFouledThisRound,
              !localClaimedThisRound,
              let descriptor = currentRound,
              descriptor.epoch == currentEpoch,
              (phase == .standoff || phase == .cueLive) else {
            return
        }

        let elapsedMs = Int(((tapSeconds - roundLocalStartSeconds) * 1000.0).rounded())
        if elapsedMs < descriptor.cueDelayMs {
            let activeDecoy = StarSnatchEngine.activeFeint(in: descriptor, atElapsedMs: elapsedMs)?.feint.decoyKind
            handleFlinchFoul(descriptor: descriptor, baitedBy: activeDecoy)
            return
        }

        let reactionMs = max(0, elapsedMs - descriptor.cueDelayMs)
        handleValidCueSnatch(descriptor: descriptor, reactionMs: reactionMs, tapSeconds: tapSeconds)
    }

    // MARK: - Multiplayer Binding

    private func bindMultiplayerCallbacks() {
        callbacksBound = true
        p2pSession.onStarSnatchRoundStarted = { [weak self] descriptor in
            self?.clientHandleRoundStarted(descriptor)
        }
        p2pSession.onStarSnatchClaimReceived = { [weak self] payload, senderPlayerId, receivedAtHostMs in
            self?.hostHandleRemoteClaim(payload, senderPlayerId: senderPlayerId, receivedAtHostMs: receivedAtHostMs)
        }
        p2pSession.onStarSnatchFoulReceived = { [weak self] payload, senderPlayerId in
            self?.handleIncomingFoul(payload, senderPlayerId: senderPlayerId)
        }
        p2pSession.onStarSnatchRoundResolved = { [weak self] outcome in
            self?.applyRoundOutcome(outcome)
        }
        p2pSession.onStarSnatchMatchFinished = { [weak self] epoch, finalStandings in
            self?.applyMatchFinished(epoch: epoch, finalStandings: finalStandings)
        }
        p2pSession.onPlayerDisconnectedDuringMatch = { [weak self] playerId in
            self?.handlePeerDisconnected(playerId)
        }
        p2pSession.onHostDisconnected = { [weak self] in
            guard let self, self.mode == .multiplayerClient, self.phase != .finished else { return }
            self.disconnectBanner = "Host left the game."
            self.cancelRoundTasks()
        }
    }

    private func clearOwnedMultiplayerCallbacks() {
        guard callbacksBound else { return }
        callbacksBound = false
        // Preserve `onStarSnatchMatchStarted` (registered permanently by AppState).
        p2pSession.onStarSnatchRoundStarted = nil
        p2pSession.onStarSnatchClaimReceived = nil
        p2pSession.onStarSnatchFoulReceived = nil
        p2pSession.onStarSnatchRoundResolved = nil
        p2pSession.onStarSnatchMatchFinished = nil
        p2pSession.onPlayerDisconnectedDuringMatch = nil
        p2pSession.onHostDisconnected = nil
    }

    // MARK: - Round Flow (Solo, Host, Client)

    private func hostLaunchRound(index: Int, leadInMs: Int, epoch: UInt64) async {
        let nowMs = MonotonicClock.nowMs()
        let targetHostStartMs = nowMs &+ Int64(max(0, leadInMs))
        guard let descriptor = await arbiter.beginRound(
            roundIndex: index,
            hostStartUptimeMs: targetHostStartMs,
            leadInMs: leadInMs,
            enableAutoTimeout: true
        ) else {
            return
        }
        guard !Task.isCancelled,
              self.currentEpoch == epoch,
              self.mode == .multiplayerHost,
              self.phase != .finished else {
            return
        }

        // Reset per-round foul flags immediately before broadcasting round start.
        resetRoundFlagsInStandings()
        p2pSession.broadcast(.starSnatchRoundStarted(descriptor: descriptor), reliable: true)
        beginLocalRound(descriptor: descriptor, targetLocalStartMs: descriptor.hostStartUptimeMs, expectedMode: .multiplayerHost)
    }

    private func clientHandleRoundStarted(_ descriptor: SnatchRoundDescriptor) {
        guard mode == .multiplayerClient,
              descriptor.epoch == currentEpoch,
              phase != .finished else {
            return
        }
        if let existing = currentRound,
           existing.epoch == descriptor.epoch,
           existing.roundIndex == descriptor.roundIndex {
            return
        }

        let expectedEpoch = descriptor.epoch
        leadInTask?.cancel()
        leadInTask = Task { [weak self] in
            guard let self else { return }
            let targetLocalStartMs = await self.p2pSession.clockSync.safeLocalStartMs(
                hostStartUptimeMs: descriptor.hostStartUptimeMs,
                leadInMs: descriptor.leadInMs
            )
            guard !Task.isCancelled,
                  self.currentEpoch == expectedEpoch,
                  self.mode == .multiplayerClient,
                  self.phase != .finished else {
                return
            }
            self.resetRoundFlagsInStandings()
            self.beginLocalRound(
                descriptor: descriptor,
                targetLocalStartMs: targetLocalStartMs,
                expectedMode: .multiplayerClient
            )
        }
    }

    private func beginLocalRound(
        descriptor: SnatchRoundDescriptor,
        targetLocalStartMs: Int64,
        expectedMode: StarSnatchMode
    ) {
        cancelRoundTasks()

        let expectedEpoch = descriptor.epoch
        let expectedRound = descriptor.roundIndex
        currentRound = descriptor
        roundIndex = expectedRound
        let nowMs = MonotonicClock.nowMs()
        let clampedTargetMs = min(nowMs &+ 4_500, targetLocalStartMs)
        let remainingLeadMs = clampedTargetMs &- nowMs
        roundLocalStartSeconds = Double(clampedTargetMs) / 1000.0
        spotlightFlickerMs = StarSnatchEngine.spotlightFlickerOffsetMs(for: descriptor, difficulty: config.difficulty)
        localFouledThisRound = false
        localClaimedThisRound = false
        localPendingReactionMs = nil
        hitStopFrozenElapsedSeconds = nil
        revealBanner = nil
        latestFoulCallout = nil
        isPaused = false
        pausedAtSeconds = nil
        pausedByBackground = false
        showGoFlash = false
        lastCountdownTickNumber = -1

        let showFullCountdown = expectedRound == 0 && descriptor.leadInMs >= 1_500
        isInitialCountdown = showFullCountdown

        if descriptor.leadInMs <= 0 || remainingLeadMs <= 0 {
            countdownNumber = 0
            countdownProgress = 1.0
            enterStandoff(descriptor: descriptor, targetLocalStartMs: clampedTargetMs, expectedMode: expectedMode, flashGo: false)
            return
        }

        let initialDigit = initialCountdownDigit(for: Int(remainingLeadMs))
        countdownNumber = initialDigit
        countdownProgress = 0.0
        phase = .readyLeadIn

        if showFullCountdown && !ArcadeTheme.isUITestQuiesce {
            lastCountdownTickNumber = initialDigit
            ArcadeFeedback.shared.playTick()
        }

        leadInTask = Task { [weak self] in
            guard let self else { return }
            let completed = await SynchronizedLeadIn.run(
                targetLocalStartMs: clampedTargetMs,
                totalLeadInMs: max(descriptor.leadInMs, Int(remainingLeadMs)),
                onTick: { [weak self] secondsRemaining, progress in
                    guard let self else { return }
                    let clampedDigit = max(0, min(3, secondsRemaining))
                    self.countdownNumber = clampedDigit
                    self.countdownProgress = progress
                    if showFullCountdown && clampedDigit > 0 && clampedDigit != self.lastCountdownTickNumber && !ArcadeTheme.isUITestQuiesce {
                        self.lastCountdownTickNumber = clampedDigit
                        ArcadeFeedback.shared.playTick()
                    }
                },
                shouldContinue: { [weak self] in
                    guard let self else { return false }
                    return self.currentEpoch == expectedEpoch
                        && self.mode == expectedMode
                        && self.currentRound?.roundIndex == expectedRound
                        && self.phase == .readyLeadIn
                        && self.disconnectBanner == nil
                }
            )
            guard completed,
                  !Task.isCancelled,
                  self.currentEpoch == expectedEpoch,
                  self.mode == expectedMode,
                  self.currentRound?.roundIndex == expectedRound,
                  self.phase == .readyLeadIn,
                  self.disconnectBanner == nil else {
                return
            }

            // Preserve the exact synced target start instant verbatim (never overwrite with nowSeconds()).
            self.enterStandoff(
                descriptor: descriptor,
                targetLocalStartMs: clampedTargetMs,
                expectedMode: expectedMode,
                flashGo: showFullCountdown
            )
        }
    }

    private func enterStandoff(
        descriptor: SnatchRoundDescriptor,
        targetLocalStartMs: Int64,
        expectedMode: StarSnatchMode,
        flashGo: Bool
    ) {
        roundLocalStartSeconds = Double(targetLocalStartMs) / 1000.0
        countdownNumber = 0
        countdownProgress = 1.0
        phase = .standoff

        if flashGo {
            if !ArcadeTheme.isUITestQuiesce {
                ArcadeFeedback.shared.playRoundStart()
            }
            showGoFlash = true
            let expectedEpoch = descriptor.epoch
            let expectedRound = descriptor.roundIndex
            goFlashTask?.cancel()
            goFlashTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 420_000_000)
                guard !Task.isCancelled, let self,
                      self.currentEpoch == expectedEpoch,
                      self.currentRound?.roundIndex == expectedRound else {
                    return
                }
                self.showGoFlash = false
            }
        }

        scheduleActiveRoundTimers(for: descriptor, expectedMode: expectedMode)
        if expectedMode == .solo, descriptor.roundIndex == 0, let dur = config.soloDurationSeconds {
            soloTimerEndSeconds = roundLocalStartSeconds + dur
            soloRemainingSeconds = dur
            startSoloClockIfNeeded(epoch: descriptor.epoch)
        }
    }

    private func startSoloClockIfNeeded(epoch: UInt64) {
        soloClockTask?.cancel()
        guard mode == .solo, config.soloDurationSeconds != nil, !isPaused else { return }
        let sleepNs: UInt64 = ArcadeTheme.isUITestQuiesce ? 1_000_000_000 : 100_000_000
        soloClockTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: sleepNs)
                guard !Task.isCancelled, let self, self.currentEpoch == epoch, self.mode == .solo, !self.isPaused, self.phase != .finished else {
                    return
                }
                let rem = max(0.0, self.soloTimerEndSeconds - MonotonicClock.nowSeconds())
                let prevWhole = Int(ceil(self.soloRemainingSeconds ?? rem))
                let nextWhole = Int(ceil(rem))
                if prevWhole != nextWhole || rem <= 0.001 {
                    self.soloRemainingSeconds = rem
                }
                if rem <= 0.001 {
                    self.cancelRoundTasks()
                    self.phase = .finished
                    if self.soloRoundsCleared >= 3 {
                        ArcadeFeedback.shared.playVictory()
                    } else {
                        ArcadeFeedback.shared.playNeutralFinish()
                    }
                    return
                }
            }
        }
    }

    private func scheduleActiveRoundTimers(for descriptor: SnatchRoundDescriptor, expectedMode: StarSnatchMode) {
        cancelStandoffAudioAndCueTasks()

        let expectedEpoch = descriptor.epoch
        let expectedRound = descriptor.roundIndex
        let nowSeconds = MonotonicClock.nowSeconds()
        let cueSeconds = roundLocalStartSeconds + Double(descriptor.cueDelayMs) / 1000.0
        let quiesced = ArcadeTheme.isUITestQuiesce

        if !quiesced {
            // Subtle accelerating pulse drum ticks during the quiet standoff window.
            let pulseOffsets = standoffPulseOffsetsSeconds(cueDelaySeconds: Double(descriptor.cueDelayMs) / 1000.0)
            heartbeatTask = Task { [weak self] in
                for offset in pulseOffsets {
                    guard let self else { return }
                    let delay = (self.roundLocalStartSeconds + offset) - MonotonicClock.nowSeconds()
                    if delay > 0.01 {
                        try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000.0))
                    } else if delay < -0.08 {
                        continue
                    }
                    guard !Task.isCancelled,
                          !self.isPaused,
                          self.currentEpoch == expectedEpoch,
                          self.mode == expectedMode,
                          self.currentRound?.roundIndex == expectedRound,
                          self.phase == .standoff else {
                        return
                    }
                    ArcadeFeedback.shared.playStandoffPulse()
                }
            }

            // One distinct boing chime timed to each decoy feint reveal.
            for feint in descriptor.feints {
                let feintAt = roundLocalStartSeconds + Double(feint.offsetMs) / 1000.0
                let delay = feintAt - nowSeconds
                guard delay > -0.04 else { continue }
                let task = Task { [weak self] in
                    if delay > 0 {
                        try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000.0))
                    }
                    guard !Task.isCancelled,
                          let self,
                          !self.isPaused,
                          self.currentEpoch == expectedEpoch,
                          self.mode == expectedMode,
                          self.currentRound?.roundIndex == expectedRound,
                          self.phase == .standoff else {
                        return
                    }
                    ArcadeFeedback.shared.playDecoyBoing()
                }
                feintTasks.append(task)
            }
        }

        // Transition to golden bell cue at the exact synchronized offset.
        if phase == .standoff {
            let cueDelay = cueSeconds - nowSeconds
            cueScheduleTask = Task { [weak self] in
                if cueDelay > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(cueDelay * 1_000_000_000.0))
                }
                guard !Task.isCancelled,
                      let self,
                      !self.isPaused,
                      self.currentEpoch == expectedEpoch,
                      self.mode == expectedMode,
                      self.currentRound?.roundIndex == expectedRound,
                      self.phase == .standoff else {
                    return
                }
                self.activateCue(descriptor: descriptor, expectedMode: expectedMode)
            }
        } else if phase == .cueLive && expectedMode == .solo {
            scheduleSoloClosingDomeTimeout(descriptor: descriptor)
        }
    }

    private func activateCue(descriptor: SnatchRoundDescriptor, expectedMode: StarSnatchMode) {
        heartbeatTask?.cancel()
        heartbeatTask = nil
        showGoFlash = false
        phase = .cueLive
        if !ArcadeTheme.isUITestQuiesce {
            ArcadeFeedback.shared.playCrownBell()
        }
        if expectedMode == .solo {
            scheduleSoloClosingDomeTimeout(descriptor: descriptor)
        }
    }

    private func scheduleSoloClosingDomeTimeout(descriptor: SnatchRoundDescriptor) {
        soloTimeoutTask?.cancel()
        let expectedEpoch = descriptor.epoch
        let expectedRound = descriptor.roundIndex
        let windowSeconds = Double(soloCurrentTargetWindowMs) / 1000.0
        let deadlineSeconds = roundLocalStartSeconds + Double(descriptor.cueDelayMs) / 1000.0 + windowSeconds
        let remaining = deadlineSeconds - MonotonicClock.nowSeconds()

        soloTimeoutTask = Task { [weak self] in
            if remaining > 0 {
                try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000.0))
            }
            guard !Task.isCancelled,
                  let self,
                  !self.isPaused,
                  self.currentEpoch == expectedEpoch,
                  self.mode == .solo,
                  self.currentRound?.roundIndex == expectedRound,
                  self.phase == .cueLive,
                  !self.localClaimedThisRound,
                  !self.localFouledThisRound else {
                return
            }
            self.handleSoloMissedWindow(descriptor: descriptor, actualMs: nil)
        }
    }

    // MARK: - Tap Resolution (Solo & Multiplayer)

    private func handleFlinchFoul(descriptor: SnatchRoundDescriptor, baitedBy decoy: SnatchDecoyKind?) {
        localFouledThisRound = true
        foulFlashTrigger += 1
        ArcadeFeedback.shared.playHollowBonk()

        if isSolo {
            cancelStandoffAudioAndCueTasks()
            let isTimedSolo = config.soloDurationSeconds != nil
            if !isTimedSolo {
                soloLives = max(0, soloLives - 1)
            }
            soloStreak = 0
            soloScore = max(0, soloScore - StarSnatchEngine.foulPenaltyPoints)
            updateSoloStandingSnapshot(fouled: true)

            let headline = decoy != nil ? "Baited" : "Too early"
            let penaltySuffix = isTimedSolo ? "-\(StarSnatchEngine.foulPenaltyPoints) pts" : "-1 life"
            let detail: String
            if let decoy {
                detail = "\(StarSnatchEngine.decoyLabel(for: decoy)) fake-out · \(penaltySuffix)"
            } else {
                detail = "Wait for the gold bell · \(penaltySuffix)"
            }
            revealBanner = SnatchRevealBanner(
                headline: headline,
                detail: detail,
                isPositive: false,
                isFoul: true,
                isFinalMultiplier: false
            )
            revealStartedAtSeconds = MonotonicClock.nowSeconds()
            phase = .roundReveal
            scheduleSoloNextStep(afterNs: 1_300_000_000, epoch: descriptor.epoch)
            return
        }

        let payload = SnatchFoulPayload(
            epoch: descriptor.epoch,
            roundIndex: descriptor.roundIndex,
            playerId: localPlayerId
        )
        if mode == .multiplayerHost {
            let capturedEpoch = descriptor.epoch
            let capturedRound = descriptor.roundIndex
            Task { [weak self] in
                guard let self else { return }
                let result = await self.arbiter.recordFoul(
                    epoch: capturedEpoch,
                    roundIndex: capturedRound,
                    playerId: self.localPlayerId
                )
                guard self.currentEpoch == capturedEpoch,
                      self.mode == .multiplayerHost else {
                    return
                }
                if case .recorded(let updatedStandings, let allFouled) = result {
                    self.standings = updatedStandings
                    self.p2pSession.broadcast(.starSnatchFoul(payload: payload), reliable: true)
                    if !allFouled {
                        self.showTransientFoulCallout(for: self.localDisplayName)
                    }
                }
            }
        } else {
            markPlayerFouledOptimistically(localPlayerId)
            p2pSession.sendToHost(.starSnatchFoul(payload: payload), reliable: true)
        }
    }

    private func handleValidCueSnatch(descriptor: SnatchRoundDescriptor, reactionMs: Int, tapSeconds: Double) {
        localClaimedThisRound = true
        localPendingReactionMs = reactionMs
        if phase == .standoff {
            phase = .cueLive
        }
        ArcadeFeedback.shared.playLocalTargetHitPulse()

        if isSolo {
            cancelStandoffAudioAndCueTasks()
            let windowMs = soloCurrentTargetWindowMs
            if reactionMs > windowMs {
                handleSoloMissedWindow(descriptor: descriptor, actualMs: reactionMs)
                return
            }

            soloRoundsCleared += 1
            soloStreak += 1
            soloBestStreak = max(soloBestStreak, soloStreak)
            if let existing = soloRunBestReactionMs {
                soloRunBestReactionMs = min(existing, reactionMs)
            } else {
                soloRunBestReactionMs = reactionMs
            }

            let isNewRecord: Bool
            if let savedBest = soloBestReactionMs {
                isNewRecord = reactionMs < savedBest
                if isNewRecord {
                    soloBestReactionMs = reactionMs
                    UserDefaults.standard.set(reactionMs, forKey: Self.bestReactionKey)
                }
            } else {
                isNewRecord = true
                soloBestReactionMs = reactionMs
                UserDefaults.standard.set(reactionMs, forKey: Self.bestReactionKey)
            }

            if soloRoundsCleared > soloBestRound {
                soloBestRound = soloRoundsCleared
                UserDefaults.standard.set(soloRoundsCleared, forKey: Self.bestRoundKey)
            }

            let gained = StarSnatchEngine.firstPlacePoints(
                reactionMs: reactionMs,
                newStreak: soloStreak,
                isFinalMultiplier: false
            )
            soloScore += gained
            updateSoloStandingSnapshot(fouled: false)

            let recordNote = isNewRecord ? "New best · " : ""
            revealBanner = SnatchRevealBanner(
                headline: "Snatched",
                detail: "\(recordNote)+\(gained) pts (under \(windowMs) ms)",
                reactionMs: reactionMs,
                runnerUpLine: soloStreak >= 2 ? "\(soloStreak) in a row" : nil,
                isPositive: true,
                isFoul: false,
                winnerPlayerId: localPlayerId,
                winnerCharacter: localCharacter,
                isFinalMultiplier: false
            )
            ArcadeFeedback.shared.playFound()
            enterHitStopThenReveal(
                frozenElapsed: max(Double(descriptor.cueDelayMs) / 1000.0, tapSeconds - roundLocalStartSeconds),
                epoch: descriptor.epoch,
                roundIndex: descriptor.roundIndex
            )
            scheduleSoloNextStep(afterNs: 1_380_000_000, epoch: descriptor.epoch)
            return
        }

        let claim = SnatchClaimPayload(
            epoch: descriptor.epoch,
            roundIndex: descriptor.roundIndex,
            playerId: localPlayerId,
            syncedReactionMs: reactionMs
        )
        if mode == .multiplayerHost {
            let hostRecvMs = MonotonicClock.nowMs()
            Task { [weak self] in
                guard let self else { return }
                _ = await self.arbiter.submitClaim(
                    claim,
                    senderPlayerId: self.localPlayerId,
                    receivedAtHostMs: hostRecvMs
                )
            }
        } else {
            p2pSession.sendToHost(.starSnatchClaim(payload: claim), reliable: true)
        }
    }

    private func handleSoloMissedWindow(descriptor: SnatchRoundDescriptor, actualMs: Int?) {
        guard isSolo, phase == .cueLive, currentEpoch == descriptor.epoch else { return }
        cancelStandoffAudioAndCueTasks()
        localFouledThisRound = true
        let isTimedSolo = config.soloDurationSeconds != nil
        if !isTimedSolo {
            soloLives = max(0, soloLives - 1)
        }
        soloStreak = 0
        foulFlashTrigger += 1
        updateSoloStandingSnapshot(fouled: true)
        ArcadeFeedback.shared.playHollowBonk()

        let windowMs = soloCurrentTargetWindowMs
        let missSuffix = isTimedSolo ? "streak reset" : "-1 life"
        let detail = actualMs.map { "\($0) ms · dome shut at \(windowMs) ms" } ?? "Dome shut at \(windowMs) ms · \(missSuffix)"
        revealBanner = SnatchRevealBanner(
            headline: "Too slow",
            detail: detail,
            reactionMs: actualMs,
            isPositive: false,
            isFoul: false,
            isFinalMultiplier: false
        )
        revealStartedAtSeconds = MonotonicClock.nowSeconds()
        phase = .roundReveal
        scheduleSoloNextStep(afterNs: 1_350_000_000, epoch: descriptor.epoch)
    }

    private func scheduleSoloNextStep(afterNs: UInt64, epoch: UInt64) {
        roundAdvanceTask?.cancel()
        roundAdvanceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: afterNs)
            guard !Task.isCancelled,
                  let self,
                  self.currentEpoch == epoch,
                  self.mode == .solo,
                  self.phase != .finished else {
                return
            }
            let isTimedSolo = self.config.soloDurationSeconds != nil
            if (!isTimedSolo && self.soloLives <= 0) || (isTimedSolo && (self.soloRemainingSeconds ?? 0) <= 0.001) {
                self.soloClockTask?.cancel()
                self.soloClockTask = nil
                self.phase = .finished
                if self.soloRoundsCleared >= 3 {
                    ArcadeFeedback.shared.playVictory()
                } else {
                    ArcadeFeedback.shared.playNeutralFinish()
                }
                return
            }
            let nextIndex = self.roundIndex + 1
            let leadIn = StarSnatchEngine.subsequentRoundLeadInMs
            let targetStartMs = MonotonicClock.nowMs() &+ Int64(leadIn)
            let nextRound = StarSnatchEngine.generateRound(
                epoch: epoch,
                roundIndex: nextIndex,
                totalRounds: 99,
                seed: self.matchSeed,
                difficulty: self.config.difficulty,
                hostStartUptimeMs: targetStartMs,
                leadInMs: leadIn,
                isSolo: true
            )
            self.beginLocalRound(descriptor: nextRound, targetLocalStartMs: targetStartMs, expectedMode: .solo)
        }
    }

    // MARK: - Host & Client Network Handlers

    private func hostHandleRemoteClaim(_ payload: SnatchClaimPayload, senderPlayerId: String, receivedAtHostMs: Int64) {
        guard mode == .multiplayerHost,
              payload.epoch == currentEpoch,
              phase != .finished else {
            return
        }
        Task { [weak self] in
            guard let self else { return }
            _ = await self.arbiter.submitClaim(
                payload,
                senderPlayerId: senderPlayerId,
                receivedAtHostMs: receivedAtHostMs
            )
        }
    }

    private func handleIncomingFoul(_ payload: SnatchFoulPayload, senderPlayerId: String) {
        guard payload.epoch == currentEpoch,
              let round = currentRound,
              payload.roundIndex == round.roundIndex,
              phase != .finished,
              phase != .roundReveal,
              phase != .hitStop else {
            return
        }

        if mode == .multiplayerHost {
            guard payload.playerId == senderPlayerId else { return }
            let capturedEpoch = payload.epoch
            let capturedRound = payload.roundIndex
            Task { [weak self] in
                guard let self else { return }
                let result = await self.arbiter.recordFoul(
                    epoch: capturedEpoch,
                    roundIndex: capturedRound,
                    playerId: senderPlayerId
                )
                guard self.currentEpoch == capturedEpoch,
                      self.mode == .multiplayerHost else {
                    return
                }
                if case .recorded(let updatedStandings, let allFouled) = result {
                    self.standings = updatedStandings
                    self.p2pSession.broadcast(.starSnatchFoul(payload: payload), reliable: true)
                    if !allFouled, let name = updatedStandings.first(where: { $0.playerId == senderPlayerId })?.displayName {
                        self.showTransientFoulCallout(for: name)
                        if senderPlayerId != self.localPlayerId {
                            ArcadeFeedback.shared.playHollowBonk()
                        }
                    }
                }
            }
        } else if mode == .multiplayerClient {
            let wasAlreadyFouled = standings.first(where: { $0.playerId == payload.playerId })?.fouledCurrentRound ?? false
            markPlayerFouledOptimistically(payload.playerId)
            if payload.playerId == localPlayerId {
                localFouledThisRound = true
            } else if !wasAlreadyFouled,
                      let name = standings.first(where: { $0.playerId == payload.playerId })?.displayName {
                showTransientFoulCallout(for: name)
                ArcadeFeedback.shared.playHollowBonk()
            }
        }
    }

    private func hostBroadcastAndApplyOutcome(_ outcome: SnatchRoundOutcome) {
        guard mode == .multiplayerHost,
              outcome.epoch == currentEpoch,
              phase != .finished else {
            return
        }
        p2pSession.broadcast(.starSnatchRoundResolved(outcome: outcome), reliable: true)
        applyRoundOutcome(outcome)

        let capturedEpoch = outcome.epoch
        let nextIndex = outcome.roundIndex + 1
        let delayNs: UInt64 = outcome.winnerPlayerId != nil ? 1_900_000_000 : 1_250_000_000
        roundAdvanceTask?.cancel()
        roundAdvanceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled,
                  let self,
                  self.currentEpoch == capturedEpoch,
                  self.mode == .multiplayerHost,
                  self.phase != .finished else {
                return
            }
            if nextIndex < self.config.totalRounds {
                await self.hostLaunchRound(
                    index: nextIndex,
                    leadInMs: StarSnatchEngine.subsequentRoundLeadInMs,
                    epoch: capturedEpoch
                )
            } else {
                _ = await self.arbiter.finishMatch(epoch: capturedEpoch)
            }
        }
    }

    private func applyRoundOutcome(_ outcome: SnatchRoundOutcome) {
        guard outcome.epoch == currentEpoch, phase != .finished else { return }
        if let previous = lastOutcome,
           previous.epoch == outcome.epoch,
           previous.roundIndex == outcome.roundIndex {
            return
        }

        cancelStandoffAudioAndCueTasks()
        showGoFlash = false
        latestFoulCallout = nil
        lastOutcome = outcome
        standings = outcome.standings

        let isFinal = currentRound?.isFinalMultiplier ?? false
        if let winnerId = outcome.winnerPlayerId, let winnerMs = outcome.winnerReactionMs {
            let winnerScore = outcome.standings.first(where: { $0.playerId == winnerId })
            let winnerName = safeDisplayName(outcome.winnerDisplayName ?? winnerScore?.displayName ?? "Player")
            let isLocalWinner = winnerId == localPlayerId

            let runnerLine: String?
            if let runnerNameRaw = outcome.runnerUpDisplayName,
               let gapMs = outcome.runnerUpGapMs,
               outcome.runnerUpPoints > 0 {
                runnerLine = "2nd \(safeDisplayName(runnerNameRaw)) · +\(gapMs) ms · +\(outcome.runnerUpPoints)"
            } else {
                runnerLine = nil
            }

            revealBanner = SnatchRevealBanner(
                headline: isLocalWinner ? "You snatched it" : "\(winnerName) wins",
                detail: "+\(outcome.winnerPoints) pts",
                reactionMs: winnerMs,
                runnerUpLine: runnerLine,
                isPositive: isLocalWinner,
                isFoul: false,
                winnerPlayerId: winnerId,
                winnerCharacter: winnerScore?.character,
                isFinalMultiplier: isFinal
            )
            if isLocalWinner {
                ArcadeFeedback.shared.playFound()
            } else {
                ArcadeFeedback.shared.playHollowBonk()
            }

            let cueSec = Double(currentRound?.cueDelayMs ?? 0) / 1000.0
            let frozenElapsed = cueSec + Double(winnerMs) / 1000.0
            enterHitStopThenReveal(frozenElapsed: frozenElapsed, epoch: outcome.epoch, roundIndex: outcome.roundIndex)
        } else {
            revealBanner = SnatchRevealBanner(
                headline: outcome.allFouled ? "All flinched" : "No snatch",
                detail: outcome.allFouled ? "Everyone jumped early" : "No one grabbed the bell",
                isPositive: false,
                isFoul: outcome.allFouled,
                isFinalMultiplier: isFinal
            )
            ArcadeFeedback.shared.playHollowBonk()
            revealStartedAtSeconds = MonotonicClock.nowSeconds()
            phase = .roundReveal
        }
    }

    private func hostBroadcastAndFinishMatch(epoch: UInt64, finalStandings: [SnatchPlayerScore]) {
        guard mode == .multiplayerHost, epoch == currentEpoch, phase != .finished else { return }
        p2pSession.broadcast(.starSnatchMatchFinished(epoch: epoch, standings: finalStandings), reliable: true)
        applyMatchFinished(epoch: epoch, finalStandings: finalStandings)
    }

    private func applyMatchFinished(epoch: UInt64, finalStandings: [SnatchPlayerScore]) {
        guard epoch == currentEpoch, phase != .finished else { return }
        cancelRoundTasks()
        showGoFlash = false
        standings = finalStandings
        phase = .finished
        if finalStandings.first?.playerId == localPlayerId {
            ArcadeFeedback.shared.playVictory()
        } else {
            ArcadeFeedback.shared.playNeutralFinish()
        }
    }

    private func handlePeerDisconnected(_ playerId: String) {
        guard mode == .multiplayerHost, phase != .finished else { return }
        let capturedEpoch = currentEpoch
        Task { [weak self] in
            guard let self else { return }
            if let updated = await self.arbiter.removePlayer(playerId: playerId),
               self.currentEpoch == capturedEpoch,
               self.mode == .multiplayerHost {
                self.standings = updated
            }
        }
    }

    // MARK: - Hit-Stop & Pause Helpers

    private func enterHitStopThenReveal(frozenElapsed: Double, epoch: UInt64, roundIndex: Int) {
        hitStopTask?.cancel()
        if ArcadeTheme.isUITestQuiesce {
            hitStopFrozenElapsedSeconds = nil
            revealStartedAtSeconds = MonotonicClock.nowSeconds()
            phase = .roundReveal
            return
        }
        hitStopFrozenElapsedSeconds = frozenElapsed
        revealStartedAtSeconds = MonotonicClock.nowSeconds()
        phase = .hitStop
        hitStopTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: StarSnatchEngine.hitStopDurationNs)
            guard !Task.isCancelled,
                  let self,
                  self.currentEpoch == epoch,
                  self.currentRound?.roundIndex == roundIndex,
                  self.phase == .hitStop else {
                return
            }
            self.hitStopFrozenElapsedSeconds = nil
            self.revealStartedAtSeconds = MonotonicClock.nowSeconds()
            self.phase = .roundReveal
        }
    }

    private func pauseSoloTimersIfNeeded() {
        guard isSolo, !isPaused else { return }
        pausedAtSeconds = MonotonicClock.nowSeconds()
        isPaused = true
        soloClockTask?.cancel()
        soloClockTask = nil
        cancelStandoffAudioAndCueTasks()
    }

    private func showTransientFoulCallout(for rawName: String) {
        latestFoulCallout = "\(safeDisplayName(rawName)) flinched"
        let capturedEpoch = currentEpoch
        foulBannerTask?.cancel()
        foulBannerTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            guard !Task.isCancelled, let self, self.currentEpoch == capturedEpoch else { return }
            self.latestFoulCallout = nil
        }
    }

    private func updateSoloStandingSnapshot(fouled: Bool) {
        standings = [
            SnatchPlayerScore(
                playerId: localPlayerId,
                displayName: localDisplayName,
                character: localCharacter,
                score: soloScore,
                wins: soloRoundsCleared,
                streak: soloStreak,
                bestReactionMs: soloRunBestReactionMs,
                fouls: max(0, soloMaxLives - soloLives),
                isConnected: true,
                fouledCurrentRound: fouled
            )
        ]
    }

    private func markPlayerFouledOptimistically(_ playerId: String) {
        guard let index = standings.firstIndex(where: { $0.playerId == playerId }),
              !standings[index].fouledCurrentRound else {
            return
        }
        standings[index].fouledCurrentRound = true
        standings[index].score = max(0, standings[index].score - StarSnatchEngine.foulPenaltyPoints)
        standings[index].streak = 0
        standings[index].fouls += 1
    }

    private func resetRoundFlagsInStandings() {
        for index in standings.indices {
            standings[index].fouledCurrentRound = false
        }
    }

    private func deduplicatedInitialScores(from roster: [PlayerProfile]) -> [SnatchPlayerScore] {
        var seen = Set<String>()
        var result: [SnatchPlayerScore] = []
        result.reserveCapacity(roster.count)
        for player in roster where seen.insert(player.id).inserted {
            result.append(
                SnatchPlayerScore(
                    playerId: player.id,
                    displayName: player.displayName,
                    character: player.character,
                    score: 0,
                    wins: 0,
                    streak: 0,
                    bestReactionMs: nil,
                    fouls: 0,
                    isConnected: true,
                    fouledCurrentRound: false
                )
            )
        }
        return result
    }

    private func standoffPulseOffsetsSeconds(cueDelaySeconds: Double) -> [Double] {
        let stopBefore = cueDelaySeconds - 0.24
        guard stopBefore > 0.35 else { return [] }
        var offsets: [Double] = []
        var cursor = 0.42
        var step = 0.78
        while cursor < stopBefore {
            offsets.append(cursor)
            step = max(0.38, step * 0.86)
            cursor += step
        }
        return offsets
    }

    private func initialCountdownDigit(for leadInMs: Int) -> Int {
        guard leadInMs > 0 else { return 0 }
        return min(3, max(1, Int(ceil(Double(leadInMs) / 1000.0))))
    }

    private func bumpEpoch() -> UInt64 {
        let floorEpoch = UInt64(max(1, MonotonicClock.nowMs()))
        currentEpoch = max(currentEpoch &+ 1, floorEpoch)
        return currentEpoch
    }

    private func safeDisplayName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Player" : trimmed
    }

    private func cancelStandoffAudioAndCueTasks() {
        cueScheduleTask?.cancel()
        cueScheduleTask = nil
        heartbeatTask?.cancel()
        heartbeatTask = nil
        soloTimeoutTask?.cancel()
        soloTimeoutTask = nil
        for task in feintTasks {
            task.cancel()
        }
        feintTasks.removeAll()
    }

    private func cancelRoundTasks() {
        leadInTask?.cancel()
        leadInTask = nil
        cancelStandoffAudioAndCueTasks()
        hitStopTask?.cancel()
        hitStopTask = nil
        roundAdvanceTask?.cancel()
        roundAdvanceTask = nil
        goFlashTask?.cancel()
        goFlashTask = nil
        foulBannerTask?.cancel()
        foulBannerTask = nil
    }

    private func cancelAllTasks() {
        startTask?.cancel()
        startTask = nil
        soloClockTask?.cancel()
        soloClockTask = nil
        cancelRoundTasks()
    }
}
