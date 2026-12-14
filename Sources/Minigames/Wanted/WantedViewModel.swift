import Foundation
import SwiftUI

public enum WantedGameMode: Equatable, Sendable {
    case soloArcade
    case multiplayerHost
    case multiplayerClient
}

public enum WantedPhase: Equatable, Sendable {
    case readyLeadIn(level: Int, title: String)
    case playing
    case roundReveal(RoundRevealBanner)
    case finished
}

public struct RoundRevealBanner: Equatable, Sendable {
    public let didLocalWin: Bool
    public let winnerName: String?
    public let reactionMs: Int?
    public let pointsAwarded: Int
    public let timedOut: Bool
    public let timeBonusSeconds: Double?
}

public struct TapFeedbackEffect: Identifiable, Equatable {
    public let id = UUID()
    public let normalizedX: Double
    public let normalizedY: Double
    public let isCorrect: Bool
    public let createdAt: Double
    public let label: String
}

/// Coordinates the live Wanted! game loop for both Solo Endless Arcade
/// and synchronized low-latency P2P Multiplayer races.
@MainActor
public final class WantedViewModel: ObservableObject {
    @Published public private(set) var mode: WantedGameMode = .soloArcade
    @Published public private(set) var phase: WantedPhase = .readyLeadIn(level: 1, title: "WARMUP")
    @Published public private(set) var countdownNumber: Int = 3
    @Published public private(set) var isInitialCountdown: Bool = true
    @Published public private(set) var showGoFlash: Bool = false
    @Published public private(set) var board: WantedBoardEngine?
    @Published public private(set) var targetAsset: FaceAsset?
    @Published public private(set) var activeDeck: [FaceAsset] = []

    @Published public private(set) var currentRoundNumber: Int = 1
    @Published public private(set) var totalRounds: Int = 10
    @Published public private(set) var currentLevel: Int = 1
    @Published public private(set) var remainingSeconds: Double = 30.0
    @Published public private(set) var maxTimerSeconds: Double = 30.0
    @Published public private(set) var usesLives: Bool = false
    @Published public private(set) var maxLives: Int = 0
    @Published public private(set) var remainingLives: Int = 0
    @Published public private(set) var standings: [PlayerMatchStats] = []
    @Published public private(set) var tapEffects: [TapFeedbackEffect] = []
    @Published public private(set) var isTapLockedOut: Bool = false
    @Published public private(set) var shakeTrigger: Int = 0
    @Published public private(set) var lastWrongEntityIndex: Int? = nil
    @Published public private(set) var lastWrongAtMonotonic: Double = 0.0
    @Published public private(set) var lastTimerPenaltyAtMonotonic: Double = 0.0
    @Published public private(set) var revealFrozenElapsed: Double = 0.0
    @Published public private(set) var revealStartMonotonic: Double = 0.0
    @Published public private(set) var isSoloPaused: Bool = false
    @Published public private(set) var disconnectBanner: String?

    // Persisted Solo Arcade personal records
    @Published public private(set) var soloHighScore: Int
    @Published public private(set) var soloBestLevel: Int
    @Published public private(set) var soloFastestFindMs: Int?

    public let localPlayerId: String
    public let faceStore: FaceStore
    public let p2pSession: P2PMultiplayerSession

    private let arbiter = MatchArbiter(fairnessWindowMs: 45)
    private var matchConfig: WantedMatchConfig = .standard
    private var frozenTuning: OTAGameConfig.WantedTuning?
    private var cachedBoardKey: (epoch: UInt64, roundIndex: Int)?
    private var pendingClientRoundKey: (epoch: UInt64, roundIndex: Int)?
    private var maxClaimTransitMs: Int = 260
    private var currentEpoch: UInt64 = 0
    private var currentRoundDescriptor: RoundDescriptor?
    private var roundLocalStartSeconds: Double = 0.0
    private var internalRemainingSeconds: Double = 30.0
    private var soloScore: Int = 0
    private var soloStreak: Int = 0
    private var soloBestStreak: Int = 0
    private var soloFinds: Int = 0
    private var soloTotalReactionMs: Int = 0
    private var soloFastestMs: Int?
    private var soloWrongTaps: Int = 0
    private var lastCountdownTickSecond: Int = -1
    private var localClaimSentForRound: Int = -1
    private var soloInitialLeadInMs: Int = 3_000
    private var matchLeadInMs: Int = 3_000

    // Solo pause tracking (multiplayer races stay wall-clock synced and never pause locally)
    private var isSceneBackgrounded: Bool = false
    private var isExitDialogOpen: Bool = false
    private var pausedAtMonotonic: Double?
    private var pausedLeadInRemainingMs: Int64?
    private var activeSoloLeadInTargetMs: Int64 = 0
    private var activeSoloLeadInTotalMs: Int = 0
    private var activeSoloRevealDurationSec: Double = 1.55
    private var pausedRevealRemainingNs: UInt64?
    private var pendingSoloNextLevel: (level: Int, roundIndex: Int)?
    private var pendingSoloTimeoutFinish: Bool = false

    private var startTask: Task<Void, Never>?
    private var clockTickTask: Task<Void, Never>?
    private var phaseTransitionTask: Task<Void, Never>?
    private var lockoutTask: Task<Void, Never>?
    private var goFlashTask: Task<Void, Never>?
    private var fxCleanupTask: Task<Void, Never>?

    public init(faceStore: FaceStore, p2pSession: P2PMultiplayerSession) {
        self.faceStore = faceStore
        self.p2pSession = p2pSession
        self.localPlayerId = p2pSession.localPlayerId
        self.soloHighScore = UserDefaults.standard.integer(forKey: "wanted.soloHighScore")
        self.soloBestLevel = UserDefaults.standard.integer(forKey: "wanted.soloBestLevel")
        let savedFast = UserDefaults.standard.integer(forKey: "wanted.soloFastestFindMs")
        self.soloFastestFindMs = savedFast > 0 ? savedFast : nil
    }

    public var localStats: PlayerMatchStats? {
        standings.first(where: { $0.playerId == localPlayerId })
    }

    public var isHost: Bool {
        mode == .multiplayerHost
    }

    public var activeConfig: WantedMatchConfig {
        matchConfig
    }

    /// Computes exact deterministic elapsed seconds for the current board at a given monotonic clock time.
    public func boardElapsedSeconds(atMonotonicSeconds nowSeconds: Double = MonotonicClock.nowSeconds()) -> Double {
        if isSoloPaused {
            return revealFrozenElapsed
        }
        switch phase {
        case .roundReveal, .finished:
            return revealFrozenElapsed
        case .readyLeadIn:
            return 0.0
        case .playing:
            return max(0.0, nowSeconds - roundLocalStartSeconds)
        }
    }

    // MARK: - Lifecycle & Solo Pause

    public func handleScenePhase(_ scenePhase: ScenePhase) {
        isSceneBackgrounded = (scenePhase != .active)
        reconcileSoloPauseState()
    }

    public func setSoloExitDialogPresented(_ presented: Bool) {
        isExitDialogOpen = presented
        reconcileSoloPauseState()
    }

    private func reconcileSoloPauseState() {
        let shouldPause = (mode == .soloArcade) && (isSceneBackgrounded || isExitDialogOpen) && (phase != .finished)
        if shouldPause && !isSoloPaused {
            pauseSolo()
        } else if !shouldPause && isSoloPaused {
            resumeSolo()
        }
    }

    private func pauseSolo() {
        guard mode == .soloArcade, !isSoloPaused, phase != .finished else { return }
        let now = MonotonicClock.nowSeconds()
        isSoloPaused = true
        pausedAtMonotonic = now

        switch phase {
        case .playing:
            revealFrozenElapsed = max(0.0, now - roundLocalStartSeconds)
            clockTickTask?.cancel()
            clockTickTask = nil
        case .readyLeadIn:
            pausedLeadInRemainingMs = max(120, activeSoloLeadInTargetMs - MonotonicClock.nowMs())
            phaseTransitionTask?.cancel()
            phaseTransitionTask = nil
        case .roundReveal:
            let elapsedReveal = max(0.0, now - revealStartMonotonic)
            let remSec = max(0.08, activeSoloRevealDurationSec - elapsedReveal)
            pausedRevealRemainingNs = UInt64((remSec * 1_000_000_000.0).rounded())
            phaseTransitionTask?.cancel()
            phaseTransitionTask = nil
        case .finished:
            break
        }
    }

    private func resumeSolo() {
        guard isSoloPaused else { return }
        let now = MonotonicClock.nowSeconds()
        let pausedDuration = max(0.0, now - (pausedAtMonotonic ?? now))
        isSoloPaused = false
        pausedAtMonotonic = nil

        guard mode == .soloArcade, phase != .finished else { return }

        switch phase {
        case .playing:
            roundLocalStartSeconds += pausedDuration
            startSoloClockLoop()
        case .readyLeadIn:
            let remMs = pausedLeadInRemainingMs ?? 550
            pausedLeadInRemainingMs = nil
            let totalMs = max(Int(remMs), activeSoloLeadInTotalMs)
            scheduleSoloLeadIn(targetStartMs: MonotonicClock.nowMs() + remMs, totalLeadInMs: totalMs)
        case .roundReveal:
            revealStartMonotonic += pausedDuration
            let remNs = pausedRevealRemainingNs ?? 250_000_000
            pausedRevealRemainingNs = nil
            scheduleSoloPostReveal(delayNs: remNs)
        case .finished:
            break
        }
    }

    private func resetPauseState() {
        isSceneBackgrounded = false
        isExitDialogOpen = false
        isSoloPaused = false
        pausedAtMonotonic = nil
        pausedLeadInRemainingMs = nil
        pausedRevealRemainingNs = nil
        pendingSoloNextLevel = nil
        pendingSoloTimeoutFinish = false
    }

    // MARK: - Start Solo Arcade

    public func startSoloArcade(config: WantedMatchConfig = .standard, leadInMs: Int = 3_000) {
        stopAllTasks()
        clearMultiplayerCallbacks()
        resetPauseState()
        mode = .soloArcade
        matchConfig = config
        frozenTuning = OTAAssetStore.shared.currentConfig()?.wanted
        cachedBoardKey = nil
        pendingClientRoundKey = nil
        soloInitialLeadInMs = max(0, leadInMs)
        currentEpoch &+= 1
        currentRoundDescriptor = nil
        disconnectBanner = nil
        lastWrongEntityIndex = nil
        lastWrongAtMonotonic = 0.0
        lastTimerPenaltyAtMonotonic = 0.0

        activeDeck = resolvedPlayableDeck(preferred: faceStore.activeLocalDeck)
        currentRoundNumber = 1
        totalRounds = 999
        currentLevel = config.startingLevel
        usesLives = config.useLivesMode
        maxLives = config.useLivesMode ? config.livesCount : 0
        remainingLives = maxLives
        internalRemainingSeconds = config.soloStartingClockSeconds
        remainingSeconds = config.soloStartingClockSeconds
        maxTimerSeconds = max(50.0, config.soloStartingClockSeconds)

        soloScore = 0
        soloStreak = 0
        soloBestStreak = 0
        soloFinds = 0
        soloTotalReactionMs = 0
        soloFastestMs = nil
        soloWrongTaps = 0
        updateSoloStandings()

        ArcadeFeedback.shared.prepareHaptics()
        launchSoloLevel(level: currentLevel, roundIndex: 0)
    }

    // MARK: - Start Multiplayer (Host)

    public func startMultiplayerAsHost(leadInMs: Int = 3_000) {
        stopAllTasks()
        resetPauseState()
        mode = .multiplayerHost
        matchLeadInMs = max(0, leadInMs)
        matchConfig = p2pSession.matchConfig
        frozenTuning = OTAAssetStore.shared.currentConfig()?.wanted
        cachedBoardKey = nil
        pendingClientRoundKey = nil
        currentEpoch = UInt64(Date().timeIntervalSince1970 * 1000) ^ UInt64.random(in: 1...UInt64.max)
        currentRoundDescriptor = nil
        board = nil
        targetAsset = nil
        disconnectBanner = nil
        lastWrongEntityIndex = nil
        lastWrongAtMonotonic = 0.0
        lastTimerPenaltyAtMonotonic = 0.0

        activeDeck = resolvedPlayableDeck(preferred: faceStore.activeLocalDeck)
        totalRounds = matchConfig.totalRounds
        currentRoundNumber = 1
        currentLevel = matchConfig.startingLevel
        usesLives = false
        maxLives = 0
        remainingLives = 0
        maxTimerSeconds = matchConfig.roundTimeLimitSeconds
        internalRemainingSeconds = matchConfig.roundTimeLimitSeconds
        remainingSeconds = matchConfig.roundTimeLimitSeconds
        isInitialCountdown = (matchLeadInMs >= 900)
        countdownNumber = matchLeadInMs > 0 ? max(1, min(3, Int(ceil(Double(matchLeadInMs) / 1000.0)))) : 0
        let openingSpec = WantedLevelSpec.spec(for: matchConfig.startingLevel, tuning: frozenTuning)
        phase = .readyLeadIn(level: matchConfig.startingLevel, title: openingSpec.title)

        let maxPeerRtt = p2pSession.players.compactMap(\.pingMs).max() ?? 20
        let adaptiveWindowMs = UInt64(max(45, min(90, maxPeerRtt / 2 + 30)))
        maxClaimTransitMs = max(220, maxPeerRtt * 2 + 120)

        p2pSession.markMatchPhase(true)
        bindMultiplayerCallbacks()
        ArcadeFeedback.shared.prepareHaptics()

        let roster = p2pSession.players.isEmpty ? [p2pSession.localProfile] : p2pSession.players
        let epochCopy = currentEpoch
        let configCopy = matchConfig
        let deckCopy = activeDeck
        let initialLeadMs = matchLeadInMs

        startTask = Task { [weak self] in
            guard let self else { return }
            await self.arbiter.setFairnessWindowMs(adaptiveWindowMs)
            await self.arbiter.setResolutionHandler { [weak self] resolution in
                await MainActor.run {
                    self?.hostDidResolveRound(resolution)
                }
            }
            let initialStandings = await self.arbiter.startMatch(
                epoch: epochCopy,
                totalRounds: configCopy.totalRounds,
                players: roster
            )
            guard !Task.isCancelled, self.currentEpoch == epochCopy, self.mode == .multiplayerHost else { return }

            let round0 = self.makeRoundDescriptor(
                epoch: epochCopy,
                roundIndex: 0,
                deck: deckCopy,
                leadMs: initialLeadMs
            )
            if let round0 {
                await self.arbiter.beginRound(round0, enableAutoTimeout: true)
            }
            guard !Task.isCancelled, self.currentEpoch == epochCopy, self.mode == .multiplayerHost else { return }

            self.standings = initialStandings
            self.p2pSession.broadcast(
                .matchStarted(
                    epoch: epochCopy,
                    config: configCopy,
                    deck: deckCopy,
                    standings: initialStandings,
                    initialRound: round0
                ),
                reliable: true
            )
            if let round0 {
                self.applySynchronizedRoundStart(round0, localStartMs: round0.hostStartUptimeMs)
            }
        }
    }

    // MARK: - Attach Multiplayer (Client)

    public func attachAsMultiplayerClient(
        epoch: UInt64,
        config: WantedMatchConfig,
        deck: [FaceAsset],
        initialStandings: [PlayerMatchStats],
        initialRound: RoundDescriptor? = nil
    ) {
        stopAllTasks()
        resetPauseState()
        mode = .multiplayerClient
        currentEpoch = epoch
        matchConfig = config
        frozenTuning = OTAAssetStore.shared.currentConfig()?.wanted
        cachedBoardKey = nil
        pendingClientRoundKey = nil
        currentRoundDescriptor = nil
        board = nil
        targetAsset = nil
        let preferred = deck.isEmpty ? faceStore.deckForMatch(useRemoteSessionDeck: true) : deck
        activeDeck = resolvedPlayableDeck(preferred: preferred)
        standings = initialStandings
        totalRounds = config.totalRounds
        currentRoundNumber = 1
        currentLevel = config.startingLevel
        usesLives = false
        maxLives = 0
        remainingLives = 0
        maxTimerSeconds = config.roundTimeLimitSeconds
        internalRemainingSeconds = config.roundTimeLimitSeconds
        remainingSeconds = config.roundTimeLimitSeconds
        isInitialCountdown = true
        countdownNumber = 3
        let openingSpec = WantedLevelSpec.spec(for: config.startingLevel, tuning: frozenTuning)
        phase = .readyLeadIn(level: config.startingLevel, title: openingSpec.title)
        disconnectBanner = nil
        lastWrongEntityIndex = nil
        lastWrongAtMonotonic = 0.0
        lastTimerPenaltyAtMonotonic = 0.0
        bindMultiplayerCallbacks()
        ArcadeFeedback.shared.prepareHaptics()

        if let initialRound {
            clientApplyRoundStart(initialRound)
        }
    }

    public func bindMultiplayerCallbacks() {
        p2pSession.onRoundStarted = { [weak self] descriptor in
            self?.clientApplyRoundStart(descriptor)
        }
        // Subscribe strictly to timestamped handler (passes transport-verified claim.playerId + receive-thread ms)
        // so incoming tap claims are never evaluated twice.
        p2pSession.onTapClaimReceived = nil
        p2pSession.onTapClaimReceivedWithTimestamp = { [weak self] verifiedClaim, receivedAtMs in
            guard let self, self.mode == .multiplayerHost else { return }
            self.hostEvaluateClaim(verifiedClaim, receivedAtMs: receivedAtMs)
        }
        p2pSession.onWrongTapNotice = { [weak self] epoch, roundIndex, playerId, updatedStandings in
            guard let self, epoch == self.currentEpoch, self.phase != .finished else { return }
            self.standings = updatedStandings
            if playerId == self.localPlayerId,
               let round = self.currentRoundDescriptor,
               round.roundIndex == roundIndex {
                self.localClaimSentForRound = -1
            }
        }
        p2pSession.onRoundResolved = { [weak self] resolution in
            self?.applyRoundResolution(resolution)
        }
        p2pSession.onMatchFinished = { [weak self] epoch, finalStandings in
            guard let self, epoch == self.currentEpoch else { return }
            self.finishMultiplayerMatch(finalStandings: finalStandings)
        }
        p2pSession.onPlayerDisconnectedDuringMatch = { [weak self] playerId in
            guard let self, self.mode == .multiplayerHost else { return }
            let epochCopy = self.currentEpoch
            Task { [weak self] in
                guard let self else { return }
                await self.arbiter.removePlayer(playerId: playerId)
                let refreshed = await self.arbiter.currentStandings()
                guard !Task.isCancelled, self.currentEpoch == epochCopy, self.mode == .multiplayerHost else { return }
                self.standings = refreshed
                if self.phase != .finished, let round = self.currentRoundDescriptor {
                    self.p2pSession.broadcast(
                        .wrongTapNotice(
                            epoch: epochCopy,
                            roundIndex: round.roundIndex,
                            playerId: playerId,
                            updatedStandings: refreshed
                        ),
                        reliable: true
                    )
                }
            }
        }
        p2pSession.onHostDisconnected = { [weak self] in
            guard let self, self.mode == .multiplayerClient else { return }
            self.disconnectBanner = "Host left the game."
            self.stopAllTasks()
        }
    }

    private func clearMultiplayerCallbacks() {
        p2pSession.onRoundStarted = nil
        p2pSession.onTapClaimReceived = nil
        p2pSession.onTapClaimReceivedWithTimestamp = nil
        p2pSession.onWrongTapNotice = nil
        p2pSession.onRoundResolved = nil
        p2pSession.onMatchFinished = nil
        p2pSession.onPlayerDisconnectedDuringMatch = nil
        p2pSession.onHostDisconnected = nil
    }

    /// Cancels all active round/sync/clock tasks and invalidates the current match epoch without disconnecting peers.
    public func cancelActiveMatch() {
        let priorEpoch = currentEpoch
        currentEpoch &+= 1
        stopAllTasks()
        clearMultiplayerCallbacks()
        resetPauseState()
        localClaimSentForRound = -1
        currentRoundDescriptor = nil
        cachedBoardKey = nil
        pendingClientRoundKey = nil
        disconnectBanner = nil
        Task { await arbiter.stop(ifEpoch: priorEpoch) }
    }

    public func leaveMatch() {
        let previousMode = mode
        let previousEpoch = currentEpoch
        cancelActiveMatch()
        if previousMode == .multiplayerHost {
            p2pSession.broadcast(.returnToLobby(epoch: previousEpoch), reliable: true)
            p2pSession.markMatchPhase(false)
        } else if previousMode == .multiplayerClient {
            p2pSession.disconnect()
        }
    }

    // MARK: - Player Tap Input (0ms Immediate Local Response)

    public func handleBoardTap(normalizedX: Double, normalizedY: Double) {
        guard case .playing = phase,
              !isSoloPaused,
              !isTapLockedOut,
              let board else { return }

        let nowSec = MonotonicClock.nowSeconds()
        let elapsedSec = max(0.0, nowSec - roundLocalStartSeconds)
        let elapsedMs = Int((elapsedSec * 1000.0).rounded())

        let result = board.hitTest(normalizedX: normalizedX, normalizedY: normalizedY, at: elapsedSec)

        switch result {
        case .missedEmptySpace:
            return

        case .hitDecoy(let entityIndex):
            triggerWrongTapFeedback(x: normalizedX, y: normalizedY, entityIndex: entityIndex, now: nowSec)
            switch mode {
            case .soloArcade:
                soloStreak = 0
                soloWrongTaps += 1
                soloScore = max(0, soloScore - WantedScoring.wrongTapPenaltyPoints)
                if usesLives {
                    remainingLives = max(0, remainingLives - 1)
                    updateSoloStandings()
                    if remainingLives <= 0 {
                        beginSoloTimeoutReveal()
                    }
                } else {
                    internalRemainingSeconds = max(0.0, internalRemainingSeconds - 3.0)
                    remainingSeconds = internalRemainingSeconds
                    lastTimerPenaltyAtMonotonic = nowSec
                    updateSoloStandings()
                    if internalRemainingSeconds <= 0.01 {
                        beginSoloTimeoutReveal()
                    }
                }
            case .multiplayerHost, .multiplayerClient:
                triggerMultiplayerLockout()
                submitMultiplayerClaim(
                    x: normalizedX,
                    y: normalizedY,
                    elapsedMs: elapsedMs
                )
            }

        case .hitTarget:
            switch mode {
            case .soloArcade:
                ArcadeFeedback.shared.playLocalTargetHitPulse()
                spawnTapEffect(x: normalizedX, y: normalizedY, isCorrect: true, label: "FOUND!")
                handleSoloTargetFound(elapsedSec: elapsedSec, reactionMs: elapsedMs)
            case .multiplayerHost, .multiplayerClient:
                guard let round = currentRoundDescriptor,
                      localClaimSentForRound != round.roundIndex else { return }
                localClaimSentForRound = round.roundIndex
                ArcadeFeedback.shared.playLocalTargetHitPulse()
                spawnTapEffect(x: normalizedX, y: normalizedY, isCorrect: true, label: "FOUND!")
                submitMultiplayerClaim(
                    x: normalizedX,
                    y: normalizedY,
                    elapsedMs: elapsedMs
                )
            }
        }
    }

    // MARK: - Solo Arcade Mechanics

    private func launchSoloLevel(level: Int, roundIndex: Int) {
        phaseTransitionTask?.cancel()
        clockTickTask?.cancel()
        fxCleanupTask?.cancel()
        isTapLockedOut = false
        lastWrongEntityIndex = nil
        lastWrongAtMonotonic = 0.0
        tapEffects.removeAll()
        pendingSoloNextLevel = nil
        pendingSoloTimeoutFinish = false

        let deck = resolvedPlayableDeck(preferred: activeDeck)
        guard !deck.isEmpty else { return }
        activeDeck = deck

        let seed = UInt64.random(in: 1...UInt64.max)
        var rng = SplitMix64(seed: seed)
        let target = deck[rng.nextInt(in: 0...(deck.count - 1))]
        let frozenSpec = WantedLevelSpec.spec(for: level, tuning: frozenTuning)

        let newBoard = WantedBoardEngine(
            levelSpec: frozenSpec,
            seed: seed,
            deckFaceIds: deck.map(\.id),
            targetFaceId: target.id
        )

        self.currentLevel = level
        self.currentRoundNumber = roundIndex + 1
        self.targetAsset = target
        self.board = newBoard
        self.cachedBoardKey = (currentEpoch, roundIndex)
        self.lastCountdownTickSecond = -1
        let leadMs = (roundIndex == 0) ? soloInitialLeadInMs : 550
        self.isInitialCountdown = (roundIndex == 0 && leadMs >= 900)
        self.showGoFlash = false
        self.countdownNumber = leadMs > 0 ? max(1, min(3, Int(ceil(Double(leadMs) / 1000.0)))) : 0
        self.phase = .readyLeadIn(level: level, title: newBoard.levelSpec.title)

        let targetStartMs = MonotonicClock.nowMs() + Int64(leadMs)
        self.roundLocalStartSeconds = Double(targetStartMs) / 1000.0

        if leadMs == 0 {
            self.countdownNumber = 0
            self.isInitialCountdown = false
            self.phase = .playing
            ArcadeFeedback.shared.playRoundStart()
            self.startSoloClockLoop()
            return
        }

        if isSoloPaused {
            activeSoloLeadInTotalMs = leadMs
            pausedLeadInRemainingMs = Int64(leadMs)
        } else {
            scheduleSoloLeadIn(targetStartMs: targetStartMs, totalLeadInMs: leadMs)
        }
    }

    private func scheduleSoloLeadIn(targetStartMs: Int64, totalLeadInMs: Int) {
        let epochCopy = currentEpoch
        activeSoloLeadInTargetMs = targetStartMs
        activeSoloLeadInTotalMs = totalLeadInMs
        roundLocalStartSeconds = Double(targetStartMs) / 1000.0

        phaseTransitionTask?.cancel()
        phaseTransitionTask = Task { [weak self] in
            guard let self else { return }
            let completed = await SynchronizedLeadIn.run(
                targetLocalStartMs: targetStartMs,
                totalLeadInMs: totalLeadInMs,
                onTick: { [weak self] secondsRemaining, _ in
                    guard let self, self.currentEpoch == epochCopy, self.isInitialCountdown else { return }
                    let clamped = max(1, min(3, secondsRemaining))
                    self.countdownNumber = clamped
                    if (targetStartMs - MonotonicClock.nowMs()) > 250 {
                        ArcadeFeedback.shared.playTick()
                    }
                },
                shouldContinue: { [weak self] in
                    guard let self else { return false }
                    return self.currentEpoch == epochCopy && self.mode == .soloArcade && !self.isSoloPaused
                }
            )
            guard completed, !Task.isCancelled, self.currentEpoch == epochCopy, self.mode == .soloArcade else { return }
            let wasCountdown = self.isInitialCountdown
            self.countdownNumber = 0
            self.isInitialCountdown = false
            // Preserve synchronized roundLocalStartSeconds verbatim.
            self.phase = .playing
            if wasCountdown { self.triggerGoFlash() }
            ArcadeFeedback.shared.playRoundStart()
            self.startSoloClockLoop()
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

    private func startSoloClockLoop() {
        clockTickTask?.cancel()
        guard !usesLives else { return }
        let epochCopy = currentEpoch
        let sleepNs: UInt64 = ArcadeTheme.isUITestQuiesce ? 1_000_000_000 : 33_000_000
        clockTickTask = Task { [weak self] in
            var lastTick = MonotonicClock.nowSeconds()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: sleepNs)
                guard !Task.isCancelled, let self, self.currentEpoch == epochCopy else { return }
                guard case .playing = self.phase, !self.isSoloPaused else { return }
                let now = MonotonicClock.nowSeconds()
                let dt = max(0.0, now - lastTick)
                lastTick = now

                self.internalRemainingSeconds = max(0.0, self.internalRemainingSeconds - dt)
                self.publishRemainingIfNeeded(self.internalRemainingSeconds)

                let wholeSec = Int(ceil(self.internalRemainingSeconds))
                if wholeSec <= 5 && wholeSec >= 1 && wholeSec != self.lastCountdownTickSecond {
                    self.lastCountdownTickSecond = wholeSec
                    ArcadeFeedback.shared.playTick()
                }
                if self.internalRemainingSeconds <= 0.001 {
                    self.beginSoloTimeoutReveal()
                    return
                }
            }
        }
    }

    private func publishRemainingIfNeeded(_ value: Double) {
        let clamped = max(0.0, value)
        if clamped <= 0.001 {
            if remainingSeconds != 0.0 {
                remainingSeconds = 0.0
            }
            return
        }
        let nextTenth = Int((clamped * 10.0).rounded(.down))
        let prevTenth = Int((remainingSeconds * 10.0).rounded(.down))
        if nextTenth != prevTenth || abs(clamped - remainingSeconds) >= 0.1 {
            remainingSeconds = clamped
        }
    }

    private func handleSoloTargetFound(elapsedSec: Double, reactionMs: Int) {
        clockTickTask?.cancel()
        guard let board else { return }

        soloStreak += 1
        soloBestStreak = max(soloBestStreak, soloStreak)
        soloFinds += 1
        soloTotalReactionMs += reactionMs
        if let fastest = soloFastestMs {
            soloFastestMs = min(fastest, reactionMs)
        } else {
            soloFastestMs = reactionMs
        }

        let awarded = WantedScoring.pointsForFind(
            level: currentLevel,
            reactionMs: reactionMs,
            nextStreak: soloStreak,
            timeLimitSeconds: matchConfig.roundTimeLimitSeconds
        )
        soloScore += awarded

        let bonusTime: Double?
        if usesLives {
            bonusTime = nil
        } else {
            let bonus = board.levelSpec.soloTimeBonusSeconds
            internalRemainingSeconds = min(maxTimerSeconds, internalRemainingSeconds + bonus)
            remainingSeconds = internalRemainingSeconds
            bonusTime = bonus
        }
        updateSoloStandings()

        revealFrozenElapsed = elapsedSec
        revealStartMonotonic = MonotonicClock.nowSeconds()
        lastWrongEntityIndex = nil
        ArcadeFeedback.shared.playFound()

        phase = .roundReveal(
            RoundRevealBanner(
                didLocalWin: true,
                winnerName: p2pSession.localDisplayName,
                reactionMs: reactionMs,
                pointsAwarded: awarded,
                timedOut: false,
                timeBonusSeconds: bonusTime
            )
        )

        activeSoloRevealDurationSec = 1.55
        pendingSoloNextLevel = (level: currentLevel + 1, roundIndex: currentRoundNumber)
        pendingSoloTimeoutFinish = false
        scheduleSoloPostReveal(delayNs: 1_550_000_000)
    }

    private func beginSoloTimeoutReveal() {
        guard mode == .soloArcade, case .playing = phase else { return }
        clockTickTask?.cancel()
        clockTickTask = nil
        isTapLockedOut = false
        internalRemainingSeconds = 0.0
        remainingSeconds = 0.0
        revealFrozenElapsed = boardElapsedSeconds()
        revealStartMonotonic = MonotonicClock.nowSeconds()
        lastWrongEntityIndex = nil
        updateSoloStandings()
        ArcadeFeedback.shared.playDefeat()

        phase = .roundReveal(
            RoundRevealBanner(
                didLocalWin: false,
                winnerName: nil,
                reactionMs: nil,
                pointsAwarded: 0,
                timedOut: true,
                timeBonusSeconds: nil
            )
        )

        activeSoloRevealDurationSec = 1.40
        pendingSoloNextLevel = nil
        pendingSoloTimeoutFinish = true
        scheduleSoloPostReveal(delayNs: 1_400_000_000)
    }

    private func scheduleSoloPostReveal(delayNs: UInt64) {
        let epochCopy = currentEpoch
        phaseTransitionTask?.cancel()
        phaseTransitionTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled, let self,
                  self.currentEpoch == epochCopy,
                  self.mode == .soloArcade,
                  !self.isSoloPaused else { return }
            if self.pendingSoloTimeoutFinish {
                self.pendingSoloTimeoutFinish = false
                self.finishSoloArcade(playSound: false)
            } else if let next = self.pendingSoloNextLevel {
                self.pendingSoloNextLevel = nil
                self.launchSoloLevel(level: next.level, roundIndex: next.roundIndex)
            }
        }
    }

    private func finishSoloArcade(playSound: Bool = true) {
        stopAllTasks()
        resetPauseState()
        revealFrozenElapsed = boardElapsedSeconds()
        revealStartMonotonic = MonotonicClock.nowSeconds()
        updateSoloStandings()

        if soloScore > soloHighScore {
            soloHighScore = soloScore
            UserDefaults.standard.set(soloHighScore, forKey: "wanted.soloHighScore")
        }
        if currentLevel > soloBestLevel {
            soloBestLevel = currentLevel
            UserDefaults.standard.set(soloBestLevel, forKey: "wanted.soloBestLevel")
        }
        if let fast = soloFastestMs, (soloFastestFindMs == nil || fast < soloFastestFindMs!) {
            soloFastestFindMs = fast
            UserDefaults.standard.set(fast, forKey: "wanted.soloFastestFindMs")
        }

        if playSound {
            ArcadeFeedback.shared.playDefeat()
        }
        phase = .finished
    }

    private func updateSoloStandings() {
        standings = [
            PlayerMatchStats(
                playerId: localPlayerId,
                displayName: p2pSession.localDisplayName,
                badgeEmoji: p2pSession.localBadgeEmoji,
                score: soloScore,
                roundsWon: soloFinds,
                currentStreak: soloStreak,
                bestStreak: soloBestStreak,
                fastestFindMs: soloFastestMs,
                totalFinds: soloFinds,
                totalReactionMs: soloTotalReactionMs,
                wrongTaps: soloWrongTaps
            )
        ]
    }

    // MARK: - Multiplayer Synchronization & Arbitration

    private func makeRoundDescriptor(
        epoch: UInt64,
        roundIndex: Int,
        deck: [FaceAsset],
        leadMs: Int
    ) -> RoundDescriptor? {
        guard !deck.isEmpty else { return nil }
        let seed = UInt64.random(in: 1...UInt64.max)
        var rng = SplitMix64(seed: seed)
        let target = deck[rng.nextInt(in: 0...(deck.count - 1))]
        let level = matchConfig.startingLevel + roundIndex
        let hostStartMs = MonotonicClock.nowMs() + Int64(max(0, leadMs))

        return RoundDescriptor(
            epoch: epoch,
            roundIndex: roundIndex,
            totalRounds: matchConfig.totalRounds,
            level: level,
            boardSeed: seed,
            deckFaceIds: deck.map(\.id),
            targetFaceId: target.id,
            hostStartUptimeMs: hostStartMs,
            leadInMs: max(0, leadMs),
            timeLimitSeconds: matchConfig.roundTimeLimitSeconds
        )
    }

    private func hostLaunchRound(roundIndex: Int) {
        guard mode == .multiplayerHost else { return }
        let deck = resolvedPlayableDeck(preferred: activeDeck)
        guard !deck.isEmpty else { return }
        activeDeck = deck

        let leadMs = (roundIndex == 0) ? matchLeadInMs : min(matchLeadInMs, 650)
        let epochCopy = currentEpoch
        guard let descriptor = makeRoundDescriptor(
            epoch: epochCopy,
            roundIndex: roundIndex,
            deck: deck,
            leadMs: leadMs
        ) else { return }

        startTask?.cancel()
        startTask = Task { [weak self] in
            guard let self else { return }
            await self.arbiter.beginRound(descriptor, enableAutoTimeout: true)
            guard !Task.isCancelled, self.currentEpoch == epochCopy, self.mode == .multiplayerHost else { return }
            self.p2pSession.broadcast(.roundStarted(round: descriptor), reliable: true)
            self.applySynchronizedRoundStart(descriptor, localStartMs: descriptor.hostStartUptimeMs)
        }
    }

    private func clientApplyRoundStart(_ descriptor: RoundDescriptor) {
        guard mode == .multiplayerClient, descriptor.epoch == currentEpoch else { return }
        if let existing = currentRoundDescriptor,
           existing.epoch == descriptor.epoch,
           existing.roundIndex == descriptor.roundIndex {
            return
        }
        if let pending = pendingClientRoundKey,
           pending.epoch == descriptor.epoch,
           pending.roundIndex == descriptor.roundIndex {
            return
        }
        let epochCopy = descriptor.epoch
        pendingClientRoundKey = (descriptor.epoch, descriptor.roundIndex)
        startTask?.cancel()
        startTask = Task { [weak self] in
            guard let self else { return }
            let localStartMs = await self.p2pSession.clockSync.safeLocalStartMs(
                hostStartUptimeMs: descriptor.hostStartUptimeMs,
                leadInMs: descriptor.leadInMs
            )
            guard !Task.isCancelled, self.currentEpoch == epochCopy, self.mode == .multiplayerClient else { return }
            self.pendingClientRoundKey = nil
            self.applySynchronizedRoundStart(descriptor, localStartMs: localStartMs)
        }
    }

    private func applySynchronizedRoundStart(_ descriptor: RoundDescriptor, localStartMs: Int64) {
        guard descriptor.epoch == currentEpoch else { return }
        phaseTransitionTask?.cancel()
        clockTickTask?.cancel()
        fxCleanupTask?.cancel()
        isTapLockedOut = false
        lastWrongEntityIndex = nil
        lastWrongAtMonotonic = 0.0
        tapEffects.removeAll()
        localClaimSentForRound = -1

        currentRoundDescriptor = descriptor
        currentRoundNumber = descriptor.roundIndex + 1
        totalRounds = descriptor.totalRounds
        currentLevel = descriptor.level
        maxTimerSeconds = descriptor.timeLimitSeconds
        internalRemainingSeconds = descriptor.timeLimitSeconds
        remainingSeconds = descriptor.timeLimitSeconds
        lastCountdownTickSecond = -1

        let frozenSpec = WantedLevelSpec.spec(for: descriptor.level, tuning: frozenTuning)
        let newBoard = WantedBoardEngine(
            levelSpec: frozenSpec,
            seed: descriptor.boardSeed,
            deckFaceIds: descriptor.deckFaceIds,
            targetFaceId: descriptor.targetFaceId
        )
        self.board = newBoard
        self.cachedBoardKey = (descriptor.epoch, descriptor.roundIndex)
        self.targetAsset = resolveTargetAsset(id: descriptor.targetFaceId)

        let nowMs = MonotonicClock.nowMs()
        let clampedWaitMs = max(0, min(4_500, localStartMs - nowMs))
        // Keep exact synchronized target start timestamp without post-sleep drift overwrite.
        let targetStartMs = (localStartMs > nowMs + 4_500) ? (nowMs + clampedWaitMs) : localStartMs
        self.roundLocalStartSeconds = Double(targetStartMs) / 1000.0
        self.phase = .readyLeadIn(level: descriptor.level, title: newBoard.levelSpec.title)

        self.isInitialCountdown = (descriptor.roundIndex == 0 && clampedWaitMs >= 900)
        self.showGoFlash = false
        self.countdownNumber = clampedWaitMs > 0 ? max(1, min(3, Int(ceil(Double(clampedWaitMs) / 1000.0)))) : 0

        if clampedWaitMs == 0 {
            self.countdownNumber = 0
            self.isInitialCountdown = false
            self.phase = .playing
            ArcadeFeedback.shared.playRoundStart()
            self.startMultiplayerRoundClock(limitSeconds: descriptor.timeLimitSeconds)
            return
        }

        let epochCopy = descriptor.epoch
        let roundIndexCopy = descriptor.roundIndex
        let totalLeadMs = max(Int(clampedWaitMs), descriptor.leadInMs)

        phaseTransitionTask = Task { [weak self] in
            guard let self else { return }
            let completed = await SynchronizedLeadIn.run(
                targetLocalStartMs: targetStartMs,
                totalLeadInMs: totalLeadMs,
                onTick: { [weak self] secondsRemaining, _ in
                    guard let self, self.currentEpoch == epochCopy, self.isInitialCountdown else { return }
                    self.countdownNumber = max(1, min(3, secondsRemaining))
                    if (targetStartMs - MonotonicClock.nowMs()) > 250 {
                        ArcadeFeedback.shared.playTick()
                    }
                },
                shouldContinue: { [weak self] in
                    guard let self else { return false }
                    return self.currentEpoch == epochCopy && self.currentRoundDescriptor?.roundIndex == roundIndexCopy
                }
            )
            guard completed,
                  !Task.isCancelled,
                  self.currentEpoch == epochCopy,
                  self.currentRoundDescriptor?.roundIndex == roundIndexCopy else { return }
            let wasCountdown = self.isInitialCountdown
            self.countdownNumber = 0
            self.isInitialCountdown = false
            // Preserve synchronized roundLocalStartSeconds verbatim.
            self.phase = .playing
            if wasCountdown { self.triggerGoFlash() }
            ArcadeFeedback.shared.playRoundStart()
            self.startMultiplayerRoundClock(limitSeconds: descriptor.timeLimitSeconds)
        }
    }

    private func startMultiplayerRoundClock(limitSeconds: Double) {
        clockTickTask?.cancel()
        let epochCopy = currentEpoch
        let sleepNs: UInt64 = ArcadeTheme.isUITestQuiesce ? 1_000_000_000 : 33_000_000
        clockTickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: sleepNs)
                guard !Task.isCancelled, let self, self.currentEpoch == epochCopy else { return }
                guard case .playing = self.phase else { return }
                let elapsed = max(0.0, MonotonicClock.nowSeconds() - self.roundLocalStartSeconds)
                let rem = max(0.0, limitSeconds - elapsed)
                self.internalRemainingSeconds = rem
                self.publishRemainingIfNeeded(rem)
                let wholeSec = Int(ceil(rem))
                if wholeSec <= 5 && wholeSec >= 1 && wholeSec != self.lastCountdownTickSecond {
                    self.lastCountdownTickSecond = wholeSec
                    ArcadeFeedback.shared.playTick()
                }
                if rem <= 0.001 {
                    return
                }
            }
        }
    }

    private func submitMultiplayerClaim(x: Double, y: Double, elapsedMs: Int) {
        guard let round = currentRoundDescriptor else { return }
        let claim = TapClaimPayload(
            epoch: round.epoch,
            roundIndex: round.roundIndex,
            playerId: localPlayerId,
            normalizedX: x,
            normalizedY: y,
            syncedElapsedMs: elapsedMs
        )
        if mode == .multiplayerHost {
            hostEvaluateClaim(claim, receivedAtMs: MonotonicClock.nowMs())
        } else {
            p2pSession.sendToHost(.tapClaim(claim: claim), reliable: true)
        }
    }

    private func hostEvaluateClaim(_ claim: TapClaimPayload, receivedAtMs: Int64) {
        guard mode == .multiplayerHost,
              let round = currentRoundDescriptor,
              round.epoch == currentEpoch,
              claim.epoch == currentEpoch else { return }

        let hostElapsedMs = Int(max(0, receivedAtMs - round.hostStartUptimeMs))
        let cachedBoard = self.board
        let cachedKey = self.cachedBoardKey
        let tuningSnapshot = self.frozenTuning
        let transitBoundMs = self.maxClaimTransitMs
        let epochCopy = currentEpoch

        let validator: MatchArbiter.HitValidator = { descriptor, nx, ny, elapsedSec in
            let verifyBoard: WantedBoardEngine
            if let cachedBoard, let cachedKey,
               cachedKey.epoch == descriptor.epoch,
               cachedKey.roundIndex == descriptor.roundIndex {
                verifyBoard = cachedBoard
            } else {
                let spec = WantedLevelSpec.spec(for: descriptor.level, tuning: tuningSnapshot)
                verifyBoard = WantedBoardEngine(
                    levelSpec: spec,
                    seed: descriptor.boardSeed,
                    deckFaceIds: descriptor.deckFaceIds,
                    targetFaceId: descriptor.targetFaceId
                )
            }
            if case .hitTarget = verifyBoard.hitTest(normalizedX: nx, normalizedY: ny, at: elapsedSec) {
                return true
            }
            return false
        }

        Task { [weak self] in
            guard let self else { return }
            let outcome = await self.arbiter.submitTapClaim(
                claim,
                hostElapsedMs: hostElapsedMs,
                maxClaimTransitMs: transitBoundMs,
                hitValidator: validator
            )
            guard !Task.isCancelled,
                  self.currentEpoch == epochCopy,
                  self.mode == .multiplayerHost,
                  self.phase != .finished else { return }
            if case .wrongTap(let updatedStandings) = outcome {
                self.standings = updatedStandings
                if claim.playerId == self.localPlayerId,
                   self.currentRoundDescriptor?.roundIndex == claim.roundIndex {
                    self.localClaimSentForRound = -1
                }
                self.p2pSession.broadcast(
                    .wrongTapNotice(
                        epoch: claim.epoch,
                        roundIndex: claim.roundIndex,
                        playerId: claim.playerId,
                        updatedStandings: updatedStandings
                    ),
                    reliable: true
                )
            }
        }
    }

    private func hostDidResolveRound(_ resolution: RoundResolutionPayload) {
        guard mode == .multiplayerHost, resolution.epoch == currentEpoch else { return }
        p2pSession.broadcast(.roundResolved(resolution: resolution), reliable: true)
        applyRoundResolution(resolution)

        let epochCopy = currentEpoch
        let nextRoundIndex = resolution.roundIndex + 1
        phaseTransitionTask?.cancel()
        phaseTransitionTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_300_000_000)
            guard !Task.isCancelled, let self,
                  self.currentEpoch == epochCopy,
                  self.mode == .multiplayerHost else { return }
            if resolution.isFinalRound {
                let finalStandings = await self.arbiter.currentStandings()
                guard !Task.isCancelled,
                      self.currentEpoch == epochCopy,
                      self.mode == .multiplayerHost else { return }
                self.p2pSession.broadcast(
                    .matchFinished(epoch: epochCopy, finalStandings: finalStandings),
                    reliable: true
                )
                self.finishMultiplayerMatch(finalStandings: finalStandings)
            } else {
                self.hostLaunchRound(roundIndex: nextRoundIndex)
            }
        }
    }

    private func applyRoundResolution(_ resolution: RoundResolutionPayload) {
        guard resolution.epoch == currentEpoch, phase != .finished else { return }
        clockTickTask?.cancel()
        standings = resolution.updatedStandings
        lastWrongEntityIndex = nil

        if let reactionMs = resolution.winningReactionMs {
            revealFrozenElapsed = Double(reactionMs) / 1000.0
        } else {
            revealFrozenElapsed = boardElapsedSeconds()
        }
        revealStartMonotonic = MonotonicClock.nowSeconds()

        let didLocalWin = (resolution.winnerPlayerId == localPlayerId)
        if didLocalWin {
            ArcadeFeedback.shared.playFound()
        } else if resolution.winnerPlayerId == nil {
            ArcadeFeedback.shared.playWrong()
        } else {
            ArcadeFeedback.shared.playNeutralFinish()
        }

        phase = .roundReveal(
            RoundRevealBanner(
                didLocalWin: didLocalWin,
                winnerName: resolution.winnerDisplayName,
                reactionMs: resolution.winningReactionMs,
                pointsAwarded: resolution.pointsAwarded,
                timedOut: resolution.winnerPlayerId == nil,
                timeBonusSeconds: nil
            )
        )
    }

    private func finishMultiplayerMatch(finalStandings: [PlayerMatchStats]) {
        stopAllTasks()
        standings = finalStandings
        phase = .finished
        if finalStandings.first?.playerId == localPlayerId {
            ArcadeFeedback.shared.playVictory()
        } else {
            ArcadeFeedback.shared.playNeutralFinish()
        }
    }

    // MARK: - Deck Resolution & Visual Feedback Helpers

    private func resolvedPlayableDeck(preferred: [FaceAsset]) -> [FaceAsset] {
        let base = preferred.isEmpty ? faceStore.activeLocalDeck : preferred
        return base.isEmpty ? faceStore.builtinFaces : base
    }

    private func resolveTargetAsset(id: String) -> FaceAsset? {
        activeDeck.first(where: { $0.id == id })
            ?? faceStore.activeLocalDeck.first(where: { $0.id == id })
            ?? faceStore.builtinFaces.first(where: { $0.id == id })
            ?? activeDeck.first
    }

    private func triggerWrongTapFeedback(x: Double, y: Double, entityIndex: Int, now: Double) {
        ArcadeFeedback.shared.playWrong()
        shakeTrigger += 1
        lastWrongEntityIndex = entityIndex
        lastWrongAtMonotonic = now
        let penaltyLabel = (mode == .soloArcade)
            ? (usesLives ? "-1 LIFE · -100" : "-3s · -100")
            : "-100"
        spawnTapEffect(x: x, y: y, isCorrect: false, label: penaltyLabel)
    }

    private func triggerMultiplayerLockout() {
        isTapLockedOut = true
        lockoutTask?.cancel()
        lockoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 680_000_000)
            guard !Task.isCancelled else { return }
            self?.isTapLockedOut = false
        }
    }

    private func spawnTapEffect(x: Double, y: Double, isCorrect: Bool, label: String) {
        let now = MonotonicClock.nowSeconds()
        let effect = TapFeedbackEffect(
            normalizedX: x,
            normalizedY: y,
            isCorrect: isCorrect,
            createdAt: now,
            label: label
        )
        tapEffects.append(effect)
        tapEffects.removeAll { now - $0.createdAt > 0.85 }
        scheduleFXCleanup()
    }

    /// Clears expired tap ripple & decoy recoil markers so stationary boards can immediately pause `TimelineView`.
    private func scheduleFXCleanup() {
        fxCleanupTask?.cancel()
        fxCleanupTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, let self else { return }
            let now = MonotonicClock.nowSeconds()
            self.tapEffects.removeAll { now - $0.createdAt >= 0.75 }
            if self.lastWrongEntityIndex != nil && (now - self.lastWrongAtMonotonic) >= 0.62 {
                self.lastWrongEntityIndex = nil
            }
        }
    }

    private func stopAllTasks() {
        startTask?.cancel()
        startTask = nil
        clockTickTask?.cancel()
        clockTickTask = nil
        phaseTransitionTask?.cancel()
        phaseTransitionTask = nil
        lockoutTask?.cancel()
        lockoutTask = nil
        goFlashTask?.cancel()
        goFlashTask = nil
        fxCleanupTask?.cancel()
        fxCleanupTask = nil
        showGoFlash = false
        isTapLockedOut = false
    }
}
