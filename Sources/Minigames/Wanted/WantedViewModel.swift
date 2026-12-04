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
/// and synchronized zero-latency P2P Multiplayer races.
@MainActor
public final class WantedViewModel: ObservableObject {
    @Published public private(set) var mode: WantedGameMode = .soloArcade
    @Published public private(set) var phase: WantedPhase = .readyLeadIn(level: 1, title: "Warmup")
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
    @Published public private(set) var standings: [PlayerMatchStats] = []
    @Published public private(set) var tapEffects: [TapFeedbackEffect] = []
    @Published public private(set) var isTapLockedOut: Bool = false
    @Published public private(set) var shakeTrigger: Int = 0
    @Published public private(set) var revealFrozenElapsed: Double = 0.0
    @Published public private(set) var revealStartMonotonic: Double = 0.0
    @Published public private(set) var disconnectBanner: String?

    // Persisted Solo Arcade personal records
    @Published public private(set) var soloHighScore: Int
    @Published public private(set) var soloBestLevel: Int
    @Published public private(set) var soloFastestFindMs: Int?

    public let localPlayerId: String
    public let faceStore: FaceStore
    public let p2pSession: P2PMultiplayerSession

    private let arbiter = MatchArbiter(fairnessWindowMs: 35)
    private var matchConfig: WantedMatchConfig = .standard
    private var currentEpoch: UInt64 = 0
    private var currentRoundDescriptor: RoundDescriptor?
    private var roundLocalStartSeconds: Double = 0.0
    private var soloScore: Int = 0
    private var soloStreak: Int = 0
    private var soloBestStreak: Int = 0
    private var soloFinds: Int = 0
    private var soloTotalReactionMs: Int = 0
    private var soloFastestMs: Int?
    private var soloWrongTaps: Int = 0
    private var lastCountdownTickSecond: Int = -1
    private var localClaimSentForRound: Int = -1

    private var clockTickTask: Task<Void, Never>?
    private var phaseTransitionTask: Task<Void, Never>?
    private var lockoutTask: Task<Void, Never>?
    private var goFlashTask: Task<Void, Never>?
    private var soloInitialLeadInMs: Int = 3_000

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

    /// Computes exact deterministic elapsed seconds for the current board at a given monotonic clock time.
    public func boardElapsedSeconds(atMonotonicSeconds nowSeconds: Double = MonotonicClock.nowSeconds()) -> Double {
        switch phase {
        case .roundReveal, .finished:
            return revealFrozenElapsed
        case .readyLeadIn:
            return 0.0
        case .playing:
            return max(0.0, nowSeconds - roundLocalStartSeconds)
        }
    }

    // MARK: - Start Solo Arcade

    public func startSoloArcade(config: WantedMatchConfig = .standard, leadInMs: Int = 3_000) {
        stopAllTasks()
        mode = .soloArcade
        matchConfig = config
        soloInitialLeadInMs = max(0, leadInMs)
        currentEpoch &+= 1
        disconnectBanner = nil

        activeDeck = faceStore.activeLocalDeck
        currentRoundNumber = 1
        totalRounds = 999 // Endless escalation until timer hits 0!
        currentLevel = config.startingLevel
        remainingSeconds = config.soloStartingClockSeconds
        maxTimerSeconds = 50.0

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

    private var matchLeadInMs: Int = 3_000

    public func startMultiplayerAsHost(leadInMs: Int = 3_000) {
        stopAllTasks()
        mode = .multiplayerHost
        matchLeadInMs = leadInMs
        matchConfig = p2pSession.matchConfig
        currentEpoch = UInt64(Date().timeIntervalSince1970 * 1000) ^ UInt64.random(in: 1...UInt64.max)
        disconnectBanner = nil

        activeDeck = faceStore.activeLocalDeck
        totalRounds = matchConfig.totalRounds
        currentRoundNumber = 1
        currentLevel = matchConfig.startingLevel
        p2pSession.markMatchPhase(true)
        bindMultiplayerCallbacks()

        let roster = p2pSession.players
        let epochCopy = currentEpoch
        let configCopy = matchConfig
        let deckCopy = activeDeck

        Task { [weak self] in
            guard let self else { return }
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
            self.standings = initialStandings
            self.p2pSession.broadcast(
                .matchStarted(
                    epoch: epochCopy,
                    config: configCopy,
                    deck: deckCopy,
                    standings: initialStandings
                ),
                reliable: true
            )
            self.hostLaunchRound(roundIndex: 0)
        }
    }

    // MARK: - Attach Multiplayer (Client)

    public func attachAsMultiplayerClient(
        epoch: UInt64,
        config: WantedMatchConfig,
        deck: [FaceAsset],
        initialStandings: [PlayerMatchStats]
    ) {
        stopAllTasks()
        mode = .multiplayerClient
        currentEpoch = epoch
        matchConfig = config
        activeDeck = deck.isEmpty ? faceStore.deckForMatch(useRemoteSessionDeck: true) : deck
        standings = initialStandings
        totalRounds = config.totalRounds
        currentRoundNumber = 1
        currentLevel = config.startingLevel
        disconnectBanner = nil
        bindMultiplayerCallbacks()
        ArcadeFeedback.shared.prepareHaptics()
    }

    public func bindMultiplayerCallbacks() {
        p2pSession.onRoundStarted = { [weak self] descriptor in
            self?.clientApplyRoundStart(descriptor)
        }
        p2pSession.onTapClaimReceived = { [weak self] claim, senderPlayerId in
            self?.hostReceiveRemoteClaim(claim, senderPlayerId: senderPlayerId)
        }
        p2pSession.onWrongTapNotice = { [weak self] epoch, _, _, updatedStandings in
            guard let self, epoch == self.currentEpoch else { return }
            self.standings = updatedStandings
        }
        p2pSession.onRoundResolved = { [weak self] resolution in
            self?.applyRoundResolution(resolution)
        }
        p2pSession.onMatchFinished = { [weak self] epoch, finalStandings in
            guard let self, epoch == self.currentEpoch else { return }
            self.finishMultiplayerMatch(finalStandings: finalStandings)
        }
        p2pSession.onPlayerDisconnectedDuringMatch = { [weak self] playerId in
            guard let self else { return }
            Task {
                await self.arbiter.removePlayer(playerId: playerId)
            }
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

    // MARK: - Player Tap Input (0ms Immediate Local Response)

    public func handleBoardTap(normalizedX: Double, normalizedY: Double) {
        guard case .playing = phase,
              !isTapLockedOut,
              let board else { return }

        let nowSec = MonotonicClock.nowSeconds()
        let elapsedSec = max(0.0, nowSec - roundLocalStartSeconds)
        let elapsedMs = Int((elapsedSec * 1000.0).rounded())

        let result = board.hitTest(normalizedX: normalizedX, normalizedY: normalizedY, at: elapsedSec)

        switch result {
        case .missedEmptySpace:
            return

        case .hitDecoy:
            triggerWrongTapFeedback(x: normalizedX, y: normalizedY)
            switch mode {
            case .soloArcade:
                soloStreak = 0
                soloWrongTaps += 1
                soloScore = max(0, soloScore - WantedScoring.wrongTapPenaltyPoints)
                remainingSeconds = max(0.0, remainingSeconds - 3.0)
                updateSoloStandings()
                if remainingSeconds <= 0.01 {
                    finishSoloArcade()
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
            // Instant 0ms local visual & tactile confirmation!
            ArcadeFeedback.shared.playLocalTargetHitPulse()
            spawnTapEffect(x: normalizedX, y: normalizedY, isCorrect: true, label: "FOUND!")

            switch mode {
            case .soloArcade:
                handleSoloTargetFound(elapsedSec: elapsedSec, reactionMs: elapsedMs)
            case .multiplayerHost, .multiplayerClient:
                guard let round = currentRoundDescriptor,
                      localClaimSentForRound != round.roundIndex else { return }
                localClaimSentForRound = round.roundIndex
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
        isTapLockedOut = false
        tapEffects.removeAll()

        let deck = activeDeck.isEmpty ? faceStore.activeLocalDeck : activeDeck
        let seed = UInt64.random(in: 1...UInt64.max)
        var rng = SplitMix64(seed: seed)
        let target = deck[rng.nextInt(in: 0...(deck.count - 1))]

        let newBoard = WantedBoardEngine(
            level: level,
            seed: seed,
            deckFaceIds: deck.map(\.id),
            targetFaceId: target.id
        )

        self.currentLevel = level
        self.currentRoundNumber = roundIndex + 1
        self.targetAsset = target
        self.board = newBoard
        self.lastCountdownTickSecond = -1
        let leadMs = (roundIndex == 0) ? soloInitialLeadInMs : 550
        self.isInitialCountdown = (roundIndex == 0 && leadMs >= 900)
        self.showGoFlash = false
        self.countdownNumber = max(1, min(3, Int(ceil(Double(leadMs) / 1000.0))))
        self.phase = .readyLeadIn(level: level, title: newBoard.levelSpec.title)

        let targetStartMs = MonotonicClock.nowMs() + Int64(leadMs)
        phaseTransitionTask = Task { [weak self] in
            var lastSpoken = -1
            while !Task.isCancelled {
                let remMs = targetStartMs - MonotonicClock.nowMs()
                if remMs <= 0 { break }
                if self?.isInitialCountdown == true {
                    let sec = max(1, min(3, Int(ceil(Double(remMs) / 1000.0))))
                    if sec != lastSpoken {
                        lastSpoken = sec
                        self?.countdownNumber = sec
                        if remMs > 250 { ArcadeFeedback.shared.playTick() }
                    }
                }
                let stepMs = min(remMs, 50)
                try? await Task.sleep(nanoseconds: UInt64(stepMs) * 1_000_000)
            }
            guard !Task.isCancelled, let self else { return }
            let wasCountdown = self.isInitialCountdown
            self.countdownNumber = 0
            self.isInitialCountdown = false
            self.roundLocalStartSeconds = MonotonicClock.nowSeconds()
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
        let sleepNs: UInt64 = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")
            ? 1_000_000_000
            : 33_000_000
        clockTickTask = Task { [weak self] in
            var lastTick = MonotonicClock.nowSeconds()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: sleepNs)
                guard !Task.isCancelled, let self else { return }
                guard case .playing = self.phase else { return }
                let now = MonotonicClock.nowSeconds()
                let dt = max(0, now - lastTick)
                lastTick = now

                self.remainingSeconds = max(0.0, self.remainingSeconds - dt)
                let wholeSec = Int(ceil(self.remainingSeconds))
                if wholeSec <= 5 && wholeSec >= 1 && wholeSec != self.lastCountdownTickSecond {
                    self.lastCountdownTickSecond = wholeSec
                    ArcadeFeedback.shared.playTick()
                }
                if self.remainingSeconds <= 0.001 {
                    self.finishSoloArcade()
                    return
                }
            }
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

        let bonusTime = board.levelSpec.soloTimeBonusSeconds
        remainingSeconds = min(maxTimerSeconds, remainingSeconds + bonusTime)
        updateSoloStandings()

        revealFrozenElapsed = elapsedSec
        revealStartMonotonic = MonotonicClock.nowSeconds()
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

        let nextLevel = currentLevel + 1
        let nextRoundIndex = currentRoundNumber
        phaseTransitionTask?.cancel()
        phaseTransitionTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_550_000_000)
            guard !Task.isCancelled, let self else { return }
            self.launchSoloLevel(level: nextLevel, roundIndex: nextRoundIndex)
        }
    }

    private func finishSoloArcade() {
        stopAllTasks()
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

        ArcadeFeedback.shared.playDefeat()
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

    private func hostLaunchRound(roundIndex: Int) {
        guard mode == .multiplayerHost else { return }
        let deck = activeDeck.isEmpty ? faceStore.activeLocalDeck : activeDeck
        let seed = UInt64.random(in: 1...UInt64.max)
        var rng = SplitMix64(seed: seed)
        let target = deck[rng.nextInt(in: 0...(deck.count - 1))]
        let level = matchConfig.startingLevel + roundIndex

        // Full 3-second countdown on Round 1; crisp transition on subsequent rounds!
        let leadMs = (roundIndex == 0) ? matchLeadInMs : min(matchLeadInMs, 650)
        let hostStartMs = MonotonicClock.nowMs() + Int64(leadMs)

        let descriptor = RoundDescriptor(
            epoch: currentEpoch,
            roundIndex: roundIndex,
            totalRounds: matchConfig.totalRounds,
            level: level,
            boardSeed: seed,
            deckFaceIds: deck.map(\.id),
            targetFaceId: target.id,
            hostStartUptimeMs: hostStartMs,
            leadInMs: leadMs,
            timeLimitSeconds: matchConfig.roundTimeLimitSeconds
        )

        Task { [weak self] in
            guard let self else { return }
            await self.arbiter.beginRound(descriptor, enableAutoTimeout: true)
            self.p2pSession.broadcast(.roundStarted(round: descriptor), reliable: true)
            self.applySynchronizedRoundStart(descriptor, localStartMs: hostStartMs)
        }
    }

    private func clientApplyRoundStart(_ descriptor: RoundDescriptor) {
        guard descriptor.epoch == currentEpoch else { return }
        Task { [weak self] in
            guard let self else { return }
            let localStartMs = await self.p2pSession.clockSync.safeLocalStartMs(
                hostStartUptimeMs: descriptor.hostStartUptimeMs,
                leadInMs: descriptor.leadInMs
            )
            self.applySynchronizedRoundStart(descriptor, localStartMs: localStartMs)
        }
    }

    private func applySynchronizedRoundStart(_ descriptor: RoundDescriptor, localStartMs: Int64) {
        phaseTransitionTask?.cancel()
        clockTickTask?.cancel()
        isTapLockedOut = false
        tapEffects.removeAll()
        localClaimSentForRound = -1

        currentRoundDescriptor = descriptor
        currentRoundNumber = descriptor.roundIndex + 1
        totalRounds = descriptor.totalRounds
        currentLevel = descriptor.level
        maxTimerSeconds = descriptor.timeLimitSeconds
        remainingSeconds = descriptor.timeLimitSeconds
        lastCountdownTickSecond = -1

        let newBoard = WantedBoardEngine(
            level: descriptor.level,
            seed: descriptor.boardSeed,
            deckFaceIds: descriptor.deckFaceIds,
            targetFaceId: descriptor.targetFaceId
        )
        self.board = newBoard
        self.targetAsset = activeDeck.first(where: { $0.id == descriptor.targetFaceId })
        self.roundLocalStartSeconds = Double(localStartMs) / 1000.0
        self.phase = .readyLeadIn(level: descriptor.level, title: newBoard.levelSpec.title)

        let initialWaitMs = max(0, min(4_500, localStartMs - MonotonicClock.nowMs()))
        self.isInitialCountdown = (descriptor.roundIndex == 0 && initialWaitMs >= 900)
        self.showGoFlash = false
        self.countdownNumber = max(1, min(3, Int(ceil(Double(initialWaitMs) / 1000.0))))
        let targetStartMs = MonotonicClock.nowMs() + initialWaitMs

        phaseTransitionTask = Task { [weak self] in
            var lastSpoken = -1
            while !Task.isCancelled {
                let remMs = targetStartMs - MonotonicClock.nowMs()
                if remMs <= 0 { break }
                if self?.isInitialCountdown == true {
                    let sec = max(1, min(3, Int(ceil(Double(remMs) / 1000.0))))
                    if sec != lastSpoken {
                        lastSpoken = sec
                        self?.countdownNumber = sec
                        if remMs > 250 { ArcadeFeedback.shared.playTick() }
                    }
                }
                let stepMs = min(remMs, 50)
                try? await Task.sleep(nanoseconds: UInt64(stepMs) * 1_000_000)
            }
            guard !Task.isCancelled, let self else { return }
            let wasCountdown = self.isInitialCountdown
            self.countdownNumber = 0
            self.isInitialCountdown = false
            self.roundLocalStartSeconds = MonotonicClock.nowSeconds()
            self.phase = .playing
            if wasCountdown { self.triggerGoFlash() }
            ArcadeFeedback.shared.playRoundStart()
            self.startMultiplayerRoundClock(limitSeconds: descriptor.timeLimitSeconds)
        }
    }

    private func startMultiplayerRoundClock(limitSeconds: Double) {
        clockTickTask?.cancel()
        clockTickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 33_000_000)
                guard !Task.isCancelled, let self else { return }
                guard case .playing = self.phase else { return }
                let elapsed = max(0.0, MonotonicClock.nowSeconds() - self.roundLocalStartSeconds)
                self.remainingSeconds = max(0.0, limitSeconds - elapsed)
                let wholeSec = Int(ceil(self.remainingSeconds))
                if wholeSec <= 5 && wholeSec >= 1 && wholeSec != self.lastCountdownTickSecond {
                    self.lastCountdownTickSecond = wholeSec
                    ArcadeFeedback.shared.playTick()
                }
                if self.remainingSeconds <= 0.001 {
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
            hostEvaluateClaim(claim)
        } else {
            p2pSession.sendToHost(.tapClaim(claim: claim), reliable: true)
        }
    }

    private func hostReceiveRemoteClaim(_ claim: TapClaimPayload, senderPlayerId: String) {
        guard mode == .multiplayerHost else { return }
        // Enforce authoritative player identity from transport peer mapping
        let verifiedClaim = TapClaimPayload(
            epoch: claim.epoch,
            roundIndex: claim.roundIndex,
            playerId: senderPlayerId,
            normalizedX: claim.normalizedX,
            normalizedY: claim.normalizedY,
            syncedElapsedMs: claim.syncedElapsedMs
        )
        hostEvaluateClaim(verifiedClaim)
    }

    private func hostEvaluateClaim(_ claim: TapClaimPayload) {
        guard let round = currentRoundDescriptor, round.epoch == currentEpoch else { return }
        let hostElapsedMs = Int(max(0, MonotonicClock.nowMs() - round.hostStartUptimeMs))
        let validator: MatchArbiter.HitValidator = { descriptor, nx, ny, elapsedSec in
            let verifyBoard = WantedBoardEngine(
                level: descriptor.level,
                seed: descriptor.boardSeed,
                deckFaceIds: descriptor.deckFaceIds,
                targetFaceId: descriptor.targetFaceId
            )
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
                hitValidator: validator
            )
            if case .wrongTap(let updatedStandings) = outcome {
                self.standings = updatedStandings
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

        let nextRoundIndex = resolution.roundIndex + 1
        phaseTransitionTask?.cancel()
        phaseTransitionTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_300_000_000)
            guard !Task.isCancelled, let self else { return }
            if resolution.isFinalRound {
                let finalStandings = await self.arbiter.currentStandings()
                self.p2pSession.broadcast(
                    .matchFinished(epoch: self.currentEpoch, finalStandings: finalStandings),
                    reliable: true
                )
                self.finishMultiplayerMatch(finalStandings: finalStandings)
            } else {
                self.hostLaunchRound(roundIndex: nextRoundIndex)
            }
        }
    }

    private func applyRoundResolution(_ resolution: RoundResolutionPayload) {
        guard resolution.epoch == currentEpoch else { return }
        clockTickTask?.cancel()
        standings = resolution.updatedStandings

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
            ArcadeFeedback.shared.playRoundStart()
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
            ArcadeFeedback.shared.playRoundStart()
        }
    }

    // MARK: - Visual Feedback Helpers

    private func triggerWrongTapFeedback(x: Double, y: Double) {
        ArcadeFeedback.shared.playWrong()
        shakeTrigger += 1
        let penaltyLabel = (mode == .soloArcade) ? "-3s" : "-100"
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
        // Trim expired effects
        tapEffects.removeAll { now - $0.createdAt > 1.0 }
    }

    private func stopAllTasks() {
        clockTickTask?.cancel()
        clockTickTask = nil
        phaseTransitionTask?.cancel()
        phaseTransitionTask = nil
        lockoutTask?.cancel()
        lockoutTask = nil
        goFlashTask?.cancel()
        goFlashTask = nil
        showGoFlash = false
        isTapLockedOut = false
    }
}
