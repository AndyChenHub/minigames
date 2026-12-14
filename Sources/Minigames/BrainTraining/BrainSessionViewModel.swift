import Foundation
import SwiftUI

public enum BrainGameMode: Equatable, Sendable {
    case solo
    case multiplayerHost
    case multiplayerClient
}

public enum BrainGamePhase: Equatable, Sendable {
    case readyLeadIn
    case playing
    case finished
}

public enum BrainFeedbackBanner: Equatable, Sendable {
    case correct(text: String)
    case wrong(text: String)
    case info(text: String)
}

/// Shared lifecycle, synchronized lead-in, monotonic timer, personal-record persistence,
/// and coalesced P2P score-race ViewModel powering all Brain Training minigames.
@MainActor
public final class BrainSessionViewModel: ObservableObject {
    @Published public private(set) var gameId: MinigameID = .speedMatch
    @Published public private(set) var mode: BrainGameMode = .solo
    @Published public private(set) var phase: BrainGamePhase = .readyLeadIn
    @Published public private(set) var countdownNumber: Int = 3
    @Published public private(set) var showGoFlash: Bool = false
    @Published public private(set) var seed: UInt64 = 1
    @Published public private(set) var matchInstanceId: UInt64 = 0
    @Published public private(set) var config: BrainMatchConfig = .standard
    @Published public private(set) var remainingSeconds: Double = 60.0
    @Published public private(set) var pausedAccumulatedSeconds: Double = 0.0
    @Published public private(set) var usesLives: Bool = false
    @Published public private(set) var maxLives: Int = 0
    @Published public private(set) var remainingLives: Int = 0
    @Published public private(set) var isLocalEliminated: Bool = false
    @Published public private(set) var standings: [BrainPlayerProgress] = []
    @Published public private(set) var localScore: Int = 0
    @Published public private(set) var localCorrect: Int = 0
    @Published public private(set) var localWrong: Int = 0
    @Published public private(set) var localStreak: Int = 0
    @Published public private(set) var localBestStreak: Int = 0
    @Published public private(set) var localRoundsCompleted: Int = 0
    @Published public private(set) var didSetNewBestScore: Bool = false
    @Published public private(set) var didSetNewBestBrainAge: Bool = false
    @Published public private(set) var feedback: BrainFeedbackBanner? = nil
    @Published public private(set) var shakeTrigger: Int = 0
    @Published public private(set) var disconnectBanner: String? = nil

    @Published public private(set) var bestScores: [MinigameID: Int] = [:]
    @Published public private(set) var bestBrainAges: [MinigameID: Int] = [:]

    private var ruleBestScores: [String: Int] = [:]
    private var ruleBestBrainAges: [String: Int] = [:]

    public let localPlayerId: String
    public let p2pSession: P2PMultiplayerSession

    private let arbiter = BrainRaceArbiter()
    private var currentEpoch: UInt64 = 0
    private var raceLocalStartSeconds: Double = 0.0
    private var soloPauseStartedAt: Double? = nil
    private var progressSeq: UInt32 = 0
    private var lastCountdownTickSecond: Int = -1
    private var lastLeadInSpokenSecond: Int = -1
    private var lastPublishedWholeSecond: Int = -1

    // Host standings broadcast coalescing (~16.6 Hz cap with immediate first emit + 1 Hz heartbeat).
    private static let standingsCoalesceIntervalSeconds: Double = 0.060
    private var lastAppliedArbiterRevision: UInt64 = 0
    private var latestBroadcastStandings: [BrainPlayerProgress]? = nil
    private var standingsBroadcastDirty: Bool = false
    private var lastStandingsBroadcastMono: Double = -10.0

    private var startTask: Task<Void, Never>?
    private var clockTickTask: Task<Void, Never>?
    private var leadInTask: Task<Void, Never>?
    private var feedbackClearTask: Task<Void, Never>?
    private var goFlashTask: Task<Void, Never>?
    private var eliminationFinishTask: Task<Void, Never>?
    private var standingsFlushTask: Task<Void, Never>?
    private var standingsHeartbeatTask: Task<Void, Never>?

    /// Reveal delay before showing final results when a player spends their last life.
    public var eliminationRevealDelayNs: UInt64 = 950_000_000

    public init(p2pSession: P2PMultiplayerSession) {
        self.p2pSession = p2pSession
        self.localPlayerId = p2pSession.localPlayerId
        loadPersistedRecords()
    }

    public var isHost: Bool { mode == .multiplayerHost }
    public var canRestart: Bool { mode == .solo || mode == .multiplayerHost }
    public var definition: MinigameDefinition { MinigameCatalog.definition(for: gameId) }

    public var localProgress: BrainPlayerProgress? {
        standings.first(where: { $0.playerId == localPlayerId })
    }

    public var localBrainAge: Int {
        BrainAgeCalculator.computeAge(
            gameId: gameId,
            correctCount: localCorrect,
            wrongCount: localWrong,
            durationSeconds: config.durationSeconds,
            difficulty: config.difficulty,
            usesLivesOverride: usesLives
        )
    }

    private func modePreferenceKey(for id: MinigameID) -> String {
        "minigames.brainMode.useLives.\(id.rawValue)"
    }

    private func scoreStorageKey(for id: MinigameID, usesLives: Bool) -> String {
        if usesLives == id.usesLives {
            return "brain.\(id.rawValue).bestScore"
        }
        return "brain.\(id.rawValue).\(usesLives ? "lives" : "timed").bestScore"
    }

    private func ageStorageKey(for id: MinigameID, usesLives: Bool) -> String {
        if usesLives == id.usesLives {
            return "brain.\(id.rawValue).bestAge"
        }
        return "brain.\(id.rawValue).\(usesLives ? "lives" : "timed").bestAge"
    }

    /// Builds the player's last-selected solo rule (`3 lives` vs `60s`) for a brain game, falling back to its default rule.
    public func preferredSoloConfig(for id: MinigameID, base: BrainMatchConfig = .standard) -> BrainMatchConfig {
        guard base.useLivesMode == nil, !ArcadeTheme.isUITestQuiesce else {
            return base
        }
        let saved = UserDefaults.standard.object(forKey: modePreferenceKey(for: id)) as? Bool
        return BrainMatchConfig(
            difficulty: base.difficulty,
            durationSeconds: base.durationSeconds,
            useLivesMode: saved,
            livesCount: base.livesCount
        )
    }

    public func saveSoloModePreference(useLives: Bool, for id: MinigameID) {
        UserDefaults.standard.set(useLives, forKey: modePreferenceKey(for: id))
    }

    /// Switches between untimed lives mode and timed mode for the active solo game and restarts cleanly.
    public func switchSoloMode(useLives: Bool) {
        guard mode == .solo else { return }
        saveSoloModePreference(useLives: useLives, for: gameId)
        let preservedDuration = config.durationSeconds > 0 ? config.durationSeconds : 60.0
        let nextConfig = BrainMatchConfig(
            difficulty: config.difficulty,
            durationSeconds: preservedDuration,
            useLivesMode: useLives,
            livesCount: config.livesCount
        )
        startSolo(gameId: gameId, config: nextConfig)
    }

    public var rankedStandings: [BrainPlayerProgress] {
        standings.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.correctCount != rhs.correctCount { return lhs.correctCount > rhs.correctCount }
            if lhs.wrongCount != rhs.wrongCount { return lhs.wrongCount < rhs.wrongCount }
            if lhs.bestStreak != rhs.bestStreak { return lhs.bestStreak > rhs.bestStreak }
            return lhs.playerId < rhs.playerId
        }
    }

    public func bestScore(for id: MinigameID) -> Int {
        bestScores[id] ?? 0
    }

    public func bestScore(for id: MinigameID, usesLives: Bool) -> Int {
        ruleBestScores[scoreStorageKey(for: id, usesLives: usesLives)] ?? 0
    }

    public func bestBrainAge(for id: MinigameID) -> Int? {
        bestBrainAges[id]
    }

    public func bestBrainAge(for id: MinigameID, usesLives: Bool) -> Int? {
        ruleBestBrainAges[ageStorageKey(for: id, usesLives: usesLives)]
    }

    // MARK: - Solo Pause & Scene Lifecycle

    public func pauseSolo() {
        guard mode == .solo, case .playing = phase, soloPauseStartedAt == nil else { return }
        soloPauseStartedAt = MonotonicClock.nowSeconds()
        clockTickTask?.cancel()
        clockTickTask = nil
    }

    public func resumeSolo() {
        guard mode == .solo, let pausedAt = soloPauseStartedAt else { return }
        let delta = max(0.0, MonotonicClock.nowSeconds() - pausedAt)
        soloPauseStartedAt = nil
        pausedAccumulatedSeconds += delta
        raceLocalStartSeconds += delta
        if case .playing = phase, !usesLives {
            startClockLoop()
        }
    }

    public func handleScenePhase(_ phase: ScenePhase) {
        guard mode == .solo else { return }
        switch phase {
        case .active:
            resumeSolo()
        case .inactive, .background:
            pauseSolo()
        @unknown default:
            pauseSolo()
        }
    }

    // MARK: - Start Solo

    public func startSolo(
        gameId: MinigameID,
        config: BrainMatchConfig = .standard,
        leadInMs: Int = 3_000,
        seed overrideSeed: UInt64? = nil
    ) {
        stopAllTasks()
        clearMultiplayerCallbacks()
        self.gameId = gameId
        self.mode = .solo
        self.config = config
        self.seed = overrideSeed ?? UInt64.random(in: 1...UInt64.max)
        self.currentEpoch &+= 1
        self.matchInstanceId &+= 1
        configureSessionRule(for: gameId)
        resetLocalStats()
        setInitialRemainingSeconds(config.durationSeconds)
        self.standings = [
            BrainPlayerProgress(
                playerId: localPlayerId,
                displayName: p2pSession.localDisplayName,
                character: p2pSession.localCharacter
            )
        ]

        ArcadeFeedback.shared.prepareHaptics()
        let clampedLeadInMs = max(0, leadInMs)
        let localStartMs = MonotonicClock.nowMs() + Int64(clampedLeadInMs)
        startCountdownAndBegin(localStartMs: localStartMs, totalLeadInMs: clampedLeadInMs)
    }

    // MARK: - Start Multiplayer (Host — Strictly Joined Players)

    public func startMultiplayerAsHost(
        gameId: MinigameID,
        leadInMs: Int = 3_000,
        seed overrideSeed: UInt64? = nil
    ) {
        stopAllTasks()
        self.gameId = gameId
        self.mode = .multiplayerHost
        self.phase = .readyLeadIn
        self.config = p2pSession.brainConfig
        setInitialRemainingSeconds(config.durationSeconds)
        self.currentEpoch = UInt64(Date().timeIntervalSince1970 * 1000) ^ UInt64.random(in: 1...UInt64.max)
        self.seed = overrideSeed ?? UInt64.random(in: 1...UInt64.max)
        self.matchInstanceId &+= 1
        configureSessionRule(for: gameId)
        resetLocalStats()

        p2pSession.markMatchPhase(true)
        bindMultiplayerCallbacks()

        let matchSeed = self.seed
        let clampedLeadInMs = max(0, leadInMs)
        let hostStartMs = MonotonicClock.nowMs() + Int64(clampedLeadInMs)
        let joinedRoster = p2pSession.players.isEmpty ? [p2pSession.localProfile] : p2pSession.players
        self.countdownNumber = clampedLeadInMs > 0 ? max(1, min(3, Int(ceil(Double(clampedLeadInMs) / 1000.0)))) : 0
        self.standings = joinedRoster.map {
            BrainPlayerProgress(playerId: $0.id, displayName: $0.displayName, character: $0.character)
        }

        let epochCopy = currentEpoch
        let configCopy = config

        startTask = Task { [weak self] in
            guard let self else { return }
            await self.arbiter.setFinishedHandler { [weak self] finishedEpoch, finishedGameId, finalStandings in
                await MainActor.run {
                    self?.hostDidFinishRace(epoch: finishedEpoch, gameId: finishedGameId, finalStandings: finalStandings)
                }
            }
            guard !Task.isCancelled, self.currentEpoch == epochCopy else { return }
            let hostUsesLives = configCopy.resolvedUsesLives(for: gameId)
            let arbiterStandings = await self.arbiter.startRace(
                gameId: gameId,
                epoch: epochCopy,
                config: configCopy,
                hostStartUptimeMs: hostStartMs,
                players: joinedRoster,
                enableAutoTimeout: !hostUsesLives,
                maxLives: configCopy.resolvedMaxLives(for: gameId)
            )
            guard !Task.isCancelled, self.currentEpoch == epochCopy, self.mode == .multiplayerHost else { return }
            let payload = BrainMatchStartPayload(
                gameId: gameId,
                epoch: epochCopy,
                config: configCopy,
                seed: matchSeed,
                hostStartUptimeMs: hostStartMs,
                leadInMs: clampedLeadInMs,
                standings: arbiterStandings
            )
            self.p2pSession.broadcast(.brainMatchStarted(payload: payload), reliable: true)
            self.applySynchronizedStart(payload, localStartMs: hostStartMs)
        }
    }

    // MARK: - Attach Multiplayer (Client)

    public func attachAsMultiplayerClient(_ payload: BrainMatchStartPayload) {
        stopAllTasks()
        self.gameId = payload.gameId
        self.mode = .multiplayerClient
        self.phase = .readyLeadIn
        self.countdownNumber = payload.leadInMs > 0 ? max(1, min(3, Int(ceil(Double(payload.leadInMs) / 1000.0)))) : 0
        self.currentEpoch = payload.epoch
        self.config = payload.config
        self.seed = payload.seed
        self.matchInstanceId &+= 1
        setInitialRemainingSeconds(payload.config.durationSeconds)
        self.standings = payload.standings
        configureSessionRule(for: payload.gameId)
        resetLocalStats()
        bindMultiplayerCallbacks()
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

    /// Cancels active timers and arbitration when returning to the lobby without tearing down P2P.
    public func cancelActiveMatch() {
        let priorEpoch = currentEpoch
        currentEpoch &+= 1
        stopAllTasks()
        clearMultiplayerCallbacks()
        Task { await arbiter.stop(ifEpoch: priorEpoch) }
    }

    public func leaveMatch() {
        let broadcastEpoch = currentEpoch
        currentEpoch &+= 1
        stopAllTasks()
        clearMultiplayerCallbacks()
        Task { await arbiter.stop(ifEpoch: broadcastEpoch) }
        if mode == .multiplayerHost {
            p2pSession.broadcast(.returnToLobby(epoch: broadcastEpoch), reliable: true)
            p2pSession.markMatchPhase(false)
        } else if mode == .multiplayerClient {
            p2pSession.disconnect()
        }
    }

    // MARK: - Instant Local Event Recording

    private func canAcceptLocalInput() -> Bool {
        guard case .playing = phase, !isLocalEliminated else { return false }
        if mode == .solo && soloPauseStartedAt != nil { return false }
        if !usesLives && mode == .multiplayerClient && exactRemainingSeconds() <= 0.0 {
            return false
        }
        return true
    }

    private func exactRemainingSeconds() -> Double {
        let now = soloPauseStartedAt ?? MonotonicClock.nowSeconds()
        let elapsed = max(0.0, now - raceLocalStartSeconds)
        return max(0.0, config.durationSeconds - elapsed)
    }

    public func recordCorrect(
        points: Int = 100,
        roundCompleted: Bool = false,
        feedbackText: String? = nil,
        playSound: Bool = true
    ) {
        guard canAcceptLocalInput() else { return }
        localCorrect += 1
        localStreak += 1
        localBestStreak = max(localBestStreak, localStreak)
        let bonusPoints = max(1, points)
        localScore += bonusPoints
        if roundCompleted {
            localRoundsCompleted += 1
        }
        if playSound {
            ArcadeFeedback.shared.playFound()
        } else {
            ArcadeFeedback.shared.playKeyClick()
        }
        if let text = feedbackText {
            flashFeedback(.correct(text: text), durationNs: 420_000_000)
        }
        applyLocalProgressImmediately()
        if mode != .solo {
            sendProgressImmediately()
        }
    }

    public func recordWrong(
        feedbackText: String? = nil,
        roundCompleted: Bool = false
    ) {
        guard canAcceptLocalInput() else { return }
        localWrong += 1
        localStreak = 0
        if roundCompleted {
            localRoundsCompleted += 1
        }

        var didLoseFinalLife = false
        if usesLives {
            remainingLives = max(0, maxLives - localWrong)
            if remainingLives == 0 {
                isLocalEliminated = true
                didLoseFinalLife = true
            }
        }

        shakeTrigger += 1
        ArcadeFeedback.shared.playWrong()

        let resolvedFeedback: String? = {
            guard usesLives else { return feedbackText }
            let lifeCue = didLoseFinalLife
                ? "OUT OF LIVES!"
                : "\(remainingLives) \(remainingLives == 1 ? "LIFE" : "LIVES") LEFT"
            if let text = feedbackText, !text.isEmpty {
                return "\(text) • \(lifeCue)"
            }
            return lifeCue
        }()
        if let text = resolvedFeedback {
            flashFeedback(.wrong(text: text), durationNs: didLoseFinalLife ? 950_000_000 : 760_000_000)
        }

        applyLocalProgressImmediately()
        if mode != .solo {
            sendProgressImmediately()
        } else if didLoseFinalLife {
            scheduleSoloEliminationFinish()
        }
    }

    public func showInfo(_ text: String, durationNs: UInt64 = 750_000_000) {
        flashFeedback(.info(text: text), durationNs: durationNs)
    }

    /// Standard Lumosity-style streak multiplier: 1x -> 2x (5+) -> 3x (10+) -> 4x (18+).
    public var streakMultiplier: Int {
        switch localStreak {
        case 18...: return 4
        case 10..<18: return 3
        case 5..<10: return 2
        default: return 1
        }
    }

    // MARK: - Private Clock & Sync Helpers

    private func setInitialRemainingSeconds(_ duration: Double) {
        remainingSeconds = duration
        lastPublishedWholeSecond = Int(ceil(duration))
    }

    private func configureSessionRule(for id: MinigameID) {
        let resolvedLivesMode = config.resolvedUsesLives(for: id)
        let lives = config.resolvedMaxLives(for: id)
        usesLives = resolvedLivesMode
        maxLives = lives
        remainingLives = lives
        isLocalEliminated = false
    }

    private func resetLocalStats() {
        localScore = 0
        localCorrect = 0
        localWrong = 0
        localStreak = 0
        localBestStreak = 0
        localRoundsCompleted = 0
        didSetNewBestScore = false
        didSetNewBestBrainAge = false
        pausedAccumulatedSeconds = 0.0
        soloPauseStartedAt = nil
        remainingLives = maxLives
        isLocalEliminated = false
        feedback = nil
        disconnectBanner = nil
        progressSeq = 0
        lastCountdownTickSecond = -1
        lastLeadInSpokenSecond = -1
        lastAppliedArbiterRevision = 0
        latestBroadcastStandings = nil
        standingsBroadcastDirty = false
        lastStandingsBroadcastMono = -10.0
    }

    private func scheduleSoloEliminationFinish() {
        eliminationFinishTask?.cancel()
        let epochCopy = currentEpoch
        let delayNs = eliminationRevealDelayNs
        if delayNs == 0 {
            finishSolo()
            return
        }
        eliminationFinishTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled, let self else { return }
            guard self.currentEpoch == epochCopy, self.mode == .solo, case .playing = self.phase else { return }
            self.finishSolo()
        }
    }

    private func applySynchronizedStart(_ payload: BrainMatchStartPayload, localStartMs: Int64) {
        standings = payload.standings
        latestBroadcastStandings = payload.standings
        setInitialRemainingSeconds(payload.config.durationSeconds)
        raceLocalStartSeconds = Double(localStartMs) / 1000.0
        startCountdownAndBegin(localStartMs: localStartMs, totalLeadInMs: payload.leadInMs)
    }

    private func startCountdownAndBegin(localStartMs: Int64, totalLeadInMs: Int) {
        let nowMs = MonotonicClock.nowMs()
        let initialWaitMs = max(0, min(4_500, localStartMs - nowMs))
        let targetStartMs = initialWaitMs == 0 ? localStartMs : min(nowMs + 4_500, localStartMs)
        // Preserve synced targetLocalStartMs verbatim instead of overwriting after lead-in wake jitter.
        raceLocalStartSeconds = Double(targetStartMs) / 1000.0
        showGoFlash = false

        if initialWaitMs == 0 {
            countdownNumber = 0
            phase = .playing
            ArcadeFeedback.shared.playRoundStart()
            startClockLoop()
            startHostHeartbeatIfNeeded()
            return
        }

        phase = .readyLeadIn
        countdownNumber = max(1, min(3, Int(ceil(Double(initialWaitMs) / 1000.0))))
        let epochCopy = currentEpoch
        lastLeadInSpokenSecond = -1
        leadInTask?.cancel()
        leadInTask = Task { [weak self] in
            let completed = await SynchronizedLeadIn.run(
                targetLocalStartMs: targetStartMs,
                totalLeadInMs: max(1, totalLeadInMs),
                onTick: { [weak self] secondsRemaining, _ in
                    guard let self, self.currentEpoch == epochCopy, case .readyLeadIn = self.phase else { return }
                    guard secondsRemaining > 0 else { return }
                    let clamped = max(1, min(3, secondsRemaining))
                    if clamped != self.lastLeadInSpokenSecond {
                        self.lastLeadInSpokenSecond = clamped
                        self.countdownNumber = clamped
                        if targetStartMs - MonotonicClock.nowMs() > 250 {
                            ArcadeFeedback.shared.playTick()
                        }
                    }
                },
                shouldContinue: { [weak self] in
                    guard let self else { return false }
                    return self.currentEpoch == epochCopy && self.phase == .readyLeadIn
                }
            )
            guard completed, !Task.isCancelled, let self else { return }
            guard self.currentEpoch == epochCopy, case .readyLeadIn = self.phase else { return }
            self.countdownNumber = 0
            self.phase = .playing
            self.triggerGoFlash()
            ArcadeFeedback.shared.playRoundStart()
            self.startClockLoop()
            self.startHostHeartbeatIfNeeded()
        }
    }

    private func triggerGoFlash() {
        showGoFlash = true
        goFlashTask?.cancel()
        goFlashTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            self?.showGoFlash = false
        }
    }

    private func startClockLoop() {
        clockTickTask?.cancel()
        // Untimed lives-based games have no countdown clock or timeout sound.
        guard !usesLives else { return }
        let sleepNs: UInt64 = ArcadeTheme.isUITestQuiesce ? 1_000_000_000 : 50_000_000
        let epochCopy = currentEpoch

        clockTickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: sleepNs)
                guard !Task.isCancelled, let self else { return }
                guard self.currentEpoch == epochCopy, case .playing = self.phase else { return }
                if self.mode == .solo && self.soloPauseStartedAt != nil { return }

                let nextRemaining = self.exactRemainingSeconds()
                let wholeSec = max(0, Int(ceil(nextRemaining)))
                if nextRemaining <= 0.001 {
                    if self.lastPublishedWholeSecond != 0 || self.remainingSeconds != 0.0 {
                        self.lastPublishedWholeSecond = 0
                        self.remainingSeconds = 0.0
                    }
                    if self.mode == .solo {
                        self.finishSolo()
                    }
                    return
                }

                // Publish only when the displayed whole second rolls over to avoid 20 Hz full-tree redraws.
                if wholeSec != self.lastPublishedWholeSecond {
                    self.lastPublishedWholeSecond = wholeSec
                    self.remainingSeconds = Double(wholeSec)
                }

                if wholeSec <= 5 && wholeSec >= 1 && wholeSec != self.lastCountdownTickSecond {
                    self.lastCountdownTickSecond = wholeSec
                    ArcadeFeedback.shared.playTick()
                }
            }
        }
    }

    private func startHostHeartbeatIfNeeded() {
        standingsHeartbeatTask?.cancel()
        guard mode == .multiplayerHost else { return }
        let epochCopy = currentEpoch
        let activeId = gameId
        standingsHeartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self else { return }
                guard self.mode == .multiplayerHost,
                      self.currentEpoch == epochCopy,
                      self.gameId == activeId,
                      case .playing = self.phase else { return }
                if (MonotonicClock.nowSeconds() - self.lastStandingsBroadcastMono) >= 0.95 {
                    let snapshot = self.latestBroadcastStandings ?? self.standings
                    self.emitStandingsSnapshot(snapshot, epoch: epochCopy, gameId: activeId, reliable: false)
                }
            }
        }
    }

    private func scheduleCoalescedStandingsBroadcast(
        _ snapshot: [BrainPlayerProgress],
        epoch: UInt64,
        gameId activeId: MinigameID
    ) {
        latestBroadcastStandings = snapshot
        let now = MonotonicClock.nowSeconds()
        let sinceLast = now - lastStandingsBroadcastMono
        if !standingsBroadcastDirty && sinceLast >= Self.standingsCoalesceIntervalSeconds {
            emitStandingsSnapshot(snapshot, epoch: epoch, gameId: activeId, reliable: false)
            return
        }
        standingsBroadcastDirty = true
        guard standingsFlushTask == nil else { return }
        let waitMs = max(5, Int(((Self.standingsCoalesceIntervalSeconds - sinceLast) * 1000.0).rounded()))
        standingsFlushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(waitMs) * 1_000_000)
            guard let self else { return }
            self.standingsFlushTask = nil
            guard !Task.isCancelled,
                  self.standingsBroadcastDirty,
                  self.mode == .multiplayerHost,
                  self.currentEpoch == epoch,
                  self.gameId == activeId,
                  self.phase != .finished,
                  let latest = self.latestBroadcastStandings else { return }
            self.standingsBroadcastDirty = false
            self.emitStandingsSnapshot(latest, epoch: epoch, gameId: activeId, reliable: false)
        }
    }

    private func emitStandingsSnapshot(
        _ snapshot: [BrainPlayerProgress],
        epoch: UInt64,
        gameId activeId: MinigameID,
        reliable: Bool
    ) {
        lastStandingsBroadcastMono = MonotonicClock.nowSeconds()
        p2pSession.broadcast(
            .brainStandingsSync(epoch: epoch, gameId: activeId, standings: snapshot),
            reliable: reliable
        )
    }

    private func flashFeedback(_ banner: BrainFeedbackBanner, durationNs: UInt64) {
        feedback = banner
        feedbackClearTask?.cancel()
        feedbackClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: durationNs)
            guard !Task.isCancelled else { return }
            self?.feedback = nil
        }
    }

    private func applyLocalProgressImmediately() {
        if let idx = standings.firstIndex(where: { $0.playerId == localPlayerId }) {
            standings[idx].score = localScore
            standings[idx].correctCount = localCorrect
            standings[idx].wrongCount = localWrong
            standings[idx].currentStreak = localStreak
            standings[idx].bestStreak = localBestStreak
            standings[idx].roundsCompleted = localRoundsCompleted
        } else {
            standings.append(
                BrainPlayerProgress(
                    playerId: localPlayerId,
                    displayName: p2pSession.localDisplayName,
                    character: p2pSession.localCharacter,
                    score: localScore,
                    correctCount: localCorrect,
                    wrongCount: localWrong,
                    currentStreak: localStreak,
                    bestStreak: localBestStreak,
                    roundsCompleted: localRoundsCompleted
                )
            )
        }
    }

    private func mergeLocalAhead(_ synced: [BrainPlayerProgress]) -> [BrainPlayerProgress] {
        var merged = synced
        if let idx = merged.firstIndex(where: { $0.playerId == localPlayerId }) {
            let localAttempts = localCorrect + localWrong
            let syncedAttempts = merged[idx].correctCount + merged[idx].wrongCount
            merged[idx].score = max(merged[idx].score, localScore)
            merged[idx].correctCount = max(merged[idx].correctCount, localCorrect)
            merged[idx].wrongCount = max(merged[idx].wrongCount, localWrong)
            merged[idx].bestStreak = max(merged[idx].bestStreak, localBestStreak)
            merged[idx].roundsCompleted = max(merged[idx].roundsCompleted, localRoundsCompleted)
            if localAttempts > syncedAttempts {
                merged[idx].currentStreak = localStreak
            }
        }
        return merged
    }

    private func sendProgressImmediately() {
        progressSeq &+= 1
        let payload = BrainProgressPayload(
            gameId: gameId,
            epoch: currentEpoch,
            seq: progressSeq,
            playerId: localPlayerId,
            score: localScore,
            correctCount: localCorrect,
            wrongCount: localWrong,
            currentStreak: localStreak,
            bestStreak: localBestStreak,
            roundsCompleted: localRoundsCompleted
        )
        if mode == .multiplayerHost {
            hostMergeProgress(payload)
        } else {
            p2pSession.sendToHost(.brainProgress(update: payload), reliable: true)
        }
    }

    private func hostReceiveProgress(_ update: BrainProgressPayload, senderPlayerId: String) {
        guard mode == .multiplayerHost, phase != .finished else { return }
        let verified = BrainProgressPayload(
            gameId: update.gameId,
            epoch: update.epoch,
            seq: update.seq,
            playerId: senderPlayerId,
            score: update.score,
            correctCount: update.correctCount,
            wrongCount: update.wrongCount,
            currentStreak: update.currentStreak,
            bestStreak: update.bestStreak,
            roundsCompleted: update.roundsCompleted
        )
        hostMergeProgress(verified)
    }

    private func hostMergeProgress(_ update: BrainProgressPayload) {
        let epochCopy = currentEpoch
        let activeId = gameId
        Task { [weak self] in
            guard let self else { return }
            let result = await self.arbiter.submitProgressTracked(update)
            guard self.mode == .multiplayerHost,
                  epochCopy == self.currentEpoch,
                  activeId == self.gameId,
                  self.phase != .finished,
                  result.didChange,
                  result.revision > self.lastAppliedArbiterRevision else { return }
            self.lastAppliedArbiterRevision = result.revision
            self.standings = self.mergeLocalAhead(result.standings)
            self.scheduleCoalescedStandingsBroadcast(result.standings, epoch: epochCopy, gameId: activeId)
        }
    }

    private func hostDidFinishRace(epoch: UInt64, gameId finishedGameId: MinigameID, finalStandings: [BrainPlayerProgress]) {
        guard mode == .multiplayerHost, epoch == currentEpoch, finishedGameId == gameId, phase != .finished else { return }
        if usesLives && eliminationRevealDelayNs > 0 {
            eliminationFinishTask?.cancel()
            let delayNs = eliminationRevealDelayNs
            eliminationFinishTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled, let self else { return }
                guard self.mode == .multiplayerHost,
                      epoch == self.currentEpoch,
                      finishedGameId == self.gameId,
                      self.phase != .finished else { return }
                self.p2pSession.broadcast(
                    .brainMatchFinished(epoch: epoch, gameId: finishedGameId, finalStandings: finalStandings),
                    reliable: true
                )
                self.finishMultiplayer(finalStandings: finalStandings)
            }
            return
        }
        p2pSession.broadcast(
            .brainMatchFinished(epoch: epoch, gameId: finishedGameId, finalStandings: finalStandings),
            reliable: true
        )
        finishMultiplayer(finalStandings: finalStandings)
    }

    private func finishMultiplayer(finalStandings: [BrainPlayerProgress]) {
        guard phase != .finished else { return }
        stopAllTasks()
        standings = finalStandings
        phase = .finished
        savePersonalRecords()
        if finalStandings.first?.playerId == localPlayerId {
            ArcadeFeedback.shared.playVictory()
        } else {
            ArcadeFeedback.shared.playNeutralFinish()
        }
    }

    private func finishSolo() {
        guard phase != .finished else { return }
        stopAllTasks()
        applyLocalProgressImmediately()
        savePersonalRecords()
        ArcadeFeedback.shared.playVictory()
        phase = .finished
    }

    private func loadPersistedRecords() {
        let defaults = UserDefaults.standard
        for id in MinigameID.allCases where id.isBrainTraining {
            for ruleLives in [false, true] {
                let sKey = scoreStorageKey(for: id, usesLives: ruleLives)
                let best = defaults.integer(forKey: sKey)
                if best > 0 {
                    ruleBestScores[sKey] = best
                    if ruleLives == id.usesLives {
                        bestScores[id] = best
                    }
                }
                let aKey = ageStorageKey(for: id, usesLives: ruleLives)
                let age = defaults.integer(forKey: aKey)
                if age >= 20 && age <= 80 {
                    ruleBestBrainAges[aKey] = age
                    if ruleLives == id.usesLives {
                        bestBrainAges[id] = age
                    }
                }
            }
        }
    }

    private func savePersonalRecords() {
        let defaults = UserDefaults.standard
        let sKey = scoreStorageKey(for: gameId, usesLives: usesLives)
        let prevBestScore = ruleBestScores[sKey] ?? 0
        if localScore > 0 && localScore > prevBestScore {
            didSetNewBestScore = true
            ruleBestScores[sKey] = localScore
            defaults.set(localScore, forKey: sKey)
            if usesLives == gameId.usesLives {
                bestScores[gameId] = localScore
            }
        } else {
            didSetNewBestScore = false
        }

        if localCorrect > 0 {
            let age = localBrainAge
            let aKey = ageStorageKey(for: gameId, usesLives: usesLives)
            let prevAge = ruleBestBrainAges[aKey]
            let isYounger = prevAge.map { age < $0 } ?? true
            if isYounger {
                didSetNewBestBrainAge = true
                ruleBestBrainAges[aKey] = age
                defaults.set(age, forKey: aKey)
                if usesLives == gameId.usesLives {
                    bestBrainAges[gameId] = age
                }
            } else {
                didSetNewBestBrainAge = false
            }
        } else {
            didSetNewBestBrainAge = false
        }
    }

    private func bindMultiplayerCallbacks() {
        p2pSession.onBrainProgressReceived = { [weak self] update, senderId in
            self?.hostReceiveProgress(update, senderPlayerId: senderId)
        }
        p2pSession.onBrainStandingsSync = { [weak self] epoch, incomingGameId, synced in
            guard let self,
                  epoch == self.currentEpoch,
                  incomingGameId == self.gameId,
                  self.phase != .finished else { return }
            self.standings = self.mergeLocalAhead(synced)
        }
        p2pSession.onBrainMatchFinished = { [weak self] epoch, incomingGameId, finalStandings in
            guard let self,
                  epoch == self.currentEpoch,
                  incomingGameId == self.gameId,
                  self.phase != .finished else { return }
            self.finishMultiplayer(finalStandings: finalStandings)
        }
        p2pSession.onPlayerDisconnectedDuringMatch = { [weak self] playerId in
            guard let self, self.mode == .multiplayerHost else { return }
            let epochCopy = self.currentEpoch
            let activeId = self.gameId
            Task { [weak self] in
                guard let self else { return }
                let result = await self.arbiter.removePlayerTracked(playerId: playerId)
                guard self.mode == .multiplayerHost,
                      self.currentEpoch == epochCopy,
                      self.gameId == activeId,
                      self.phase != .finished,
                      result.didChange,
                      result.revision > self.lastAppliedArbiterRevision else { return }
                self.lastAppliedArbiterRevision = result.revision
                self.standings = self.mergeLocalAhead(result.standings)
                self.latestBroadcastStandings = result.standings
                self.standingsBroadcastDirty = false
                self.emitStandingsSnapshot(result.standings, epoch: epochCopy, gameId: activeId, reliable: true)
            }
        }
        p2pSession.onHostDisconnected = { [weak self] in
            self?.disconnectBanner = "Host left the game."
            self?.stopAllTasks()
        }
    }

    private func clearMultiplayerCallbacks() {
        p2pSession.onBrainProgressReceived = nil
        p2pSession.onBrainStandingsSync = nil
        p2pSession.onBrainMatchFinished = nil
        p2pSession.onPlayerDisconnectedDuringMatch = nil
        p2pSession.onHostDisconnected = nil
    }

    private func stopAllTasks() {
        startTask?.cancel()
        startTask = nil
        clockTickTask?.cancel()
        clockTickTask = nil
        leadInTask?.cancel()
        leadInTask = nil
        feedbackClearTask?.cancel()
        feedbackClearTask = nil
        goFlashTask?.cancel()
        goFlashTask = nil
        eliminationFinishTask?.cancel()
        eliminationFinishTask = nil
        standingsFlushTask?.cancel()
        standingsFlushTask = nil
        standingsHeartbeatTask?.cancel()
        standingsHeartbeatTask = nil
        standingsBroadcastDirty = false
        latestBroadcastStandings = nil
        soloPauseStartedAt = nil
        showGoFlash = false
    }
}
