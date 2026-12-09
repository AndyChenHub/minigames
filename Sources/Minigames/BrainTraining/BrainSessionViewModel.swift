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

/// Shared zero-latency lifecycle, countdown, monotonic timer, personal-record persistence,
/// and P2P score-race ViewModel powering all 12 Lumosity-style & DS Brain Age minigames.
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
    @Published public private(set) var feedback: BrainFeedbackBanner? = nil
    @Published public private(set) var shakeTrigger: Int = 0
    @Published public private(set) var disconnectBanner: String? = nil

    @Published public private(set) var bestScores: [MinigameID: Int] = [:]
    @Published public private(set) var bestBrainAges: [MinigameID: Int] = [:]

    public let localPlayerId: String
    public let p2pSession: P2PMultiplayerSession

    private let arbiter = BrainRaceArbiter()
    private var currentEpoch: UInt64 = 0
    private var raceLocalStartSeconds: Double = 0.0
    private var progressSeq: UInt32 = 0
    private var lastCountdownTickSecond: Int = -1

    private var startTask: Task<Void, Never>?
    private var clockTickTask: Task<Void, Never>?
    private var leadInTask: Task<Void, Never>?
    private var feedbackClearTask: Task<Void, Never>?
    private var goFlashTask: Task<Void, Never>?
    private var eliminationFinishTask: Task<Void, Never>?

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

    /// Builds the player's last-selected solo rule (`3 lives` vs `60s`) for a brain game, falling back to its default rule.
    public func preferredSoloConfig(for id: MinigameID, base: BrainMatchConfig = .standard) -> BrainMatchConfig {
        guard base.useLivesMode == nil,
              !ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE") else {
            return base
        }
        let saved = UserDefaults.standard.object(forKey: modePreferenceKey(for: id)) as? Bool
        return BrainMatchConfig(
            difficulty: base.difficulty,
            durationSeconds: base.durationSeconds,
            useLivesMode: saved
        )
    }

    public func saveSoloModePreference(useLives: Bool, for id: MinigameID) {
        UserDefaults.standard.set(useLives, forKey: modePreferenceKey(for: id))
    }

    /// Switches between untimed 3-lives mode and 60-second timed mode for the active solo game and restarts cleanly.
    public func switchSoloMode(useLives: Bool) {
        guard mode == .solo else { return }
        saveSoloModePreference(useLives: useLives, for: gameId)
        let nextConfig = BrainMatchConfig(
            difficulty: config.difficulty,
            durationSeconds: 60.0,
            useLivesMode: useLives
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

    public func bestBrainAge(for id: MinigameID) -> Int? {
        bestBrainAges[id]
    }

    // MARK: - Start Solo

    public func startSolo(
        gameId: MinigameID,
        config: BrainMatchConfig = .standard,
        leadInMs: Int = 3_000,
        seed overrideSeed: UInt64? = nil
    ) {
        stopAllTasks()
        self.gameId = gameId
        self.mode = .solo
        self.config = config
        self.seed = overrideSeed ?? UInt64.random(in: 1...UInt64.max)
        self.currentEpoch &+= 1
        self.matchInstanceId &+= 1
        configureSessionRule(for: gameId)
        resetLocalStats()
        self.remainingSeconds = config.durationSeconds
        self.standings = [
            BrainPlayerProgress(
                playerId: localPlayerId,
                displayName: p2pSession.localDisplayName,
                character: p2pSession.localCharacter
            )
        ]

        ArcadeFeedback.shared.prepareHaptics()
        let localStartMs = MonotonicClock.nowMs() + Int64(max(0, leadInMs))
        startCountdownAndBegin(localStartMs: localStartMs)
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
        self.remainingSeconds = config.durationSeconds
        self.currentEpoch = UInt64(Date().timeIntervalSince1970 * 1000) ^ UInt64.random(in: 1...UInt64.max)
        self.seed = overrideSeed ?? UInt64.random(in: 1...UInt64.max)
        self.matchInstanceId &+= 1
        configureSessionRule(for: gameId)
        resetLocalStats()

        p2pSession.markMatchPhase(true)
        bindMultiplayerCallbacks()

        let matchSeed = self.seed
        let hostStartMs = MonotonicClock.nowMs() + Int64(leadInMs)
        let joinedRoster = p2pSession.players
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
                leadInMs: leadInMs,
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
        self.currentEpoch = payload.epoch
        self.config = payload.config
        self.seed = payload.seed
        self.matchInstanceId &+= 1
        self.remainingSeconds = payload.config.durationSeconds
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
        currentEpoch &+= 1
        stopAllTasks()
        Task { await arbiter.stop() }
    }

    public func leaveMatch() {
        let broadcastEpoch = currentEpoch
        currentEpoch &+= 1
        stopAllTasks()
        Task { await arbiter.stop() }
        if mode == .multiplayerHost {
            p2pSession.broadcast(.returnToLobby(epoch: broadcastEpoch), reliable: true)
            p2pSession.markMatchPhase(false)
        } else if mode == .multiplayerClient {
            p2pSession.disconnect()
        }
    }

    // MARK: - Instant Local Event Recording (0ms + immediate P2P sync)

    public func recordCorrect(
        points: Int = 100,
        roundCompleted: Bool = false,
        feedbackText: String? = nil,
        playSound: Bool = true
    ) {
        guard case .playing = phase, !isLocalEliminated else { return }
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
        guard case .playing = phase, !isLocalEliminated else { return }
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
        remainingLives = maxLives
        isLocalEliminated = false
        feedback = nil
        disconnectBanner = nil
        progressSeq = 0
        lastCountdownTickSecond = -1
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
        remainingSeconds = payload.config.durationSeconds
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
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            self?.showGoFlash = false
        }
    }

    private func startClockLoop() {
        clockTickTask?.cancel()
        // Untimed lives-based games have no countdown clock or timeout sound.
        guard !usesLives else { return }
        let sleepNs: UInt64 = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")
            ? 1_000_000_000
            : 50_000_000

        clockTickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: sleepNs)
                guard !Task.isCancelled, let self else { return }
                guard case .playing = self.phase else { return }

                let elapsed = max(0.0, MonotonicClock.nowSeconds() - self.raceLocalStartSeconds)
                self.remainingSeconds = max(0.0, self.config.durationSeconds - elapsed)

                let wholeSec = Int(ceil(self.remainingSeconds))
                if wholeSec <= 5 && wholeSec >= 1 && wholeSec != self.lastCountdownTickSecond {
                    self.lastCountdownTickSecond = wholeSec
                    ArcadeFeedback.shared.playTick()
                }

                if self.remainingSeconds <= 0.001 {
                    if self.mode == .solo {
                        self.finishSolo()
                    }
                    return
                }
            }
        }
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
        guard mode == .multiplayerHost else { return }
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
            let synced = await self.arbiter.submitProgress(update)
            guard epochCopy == self.currentEpoch, activeId == self.gameId, self.phase != .finished else { return }
            self.standings = synced
            self.p2pSession.broadcast(
                .brainStandingsSync(epoch: epochCopy, gameId: activeId, standings: synced),
                reliable: true
            )
        }
    }

    private func hostDidFinishRace(epoch: UInt64, gameId finishedGameId: MinigameID, finalStandings: [BrainPlayerProgress]) {
        guard mode == .multiplayerHost, epoch == currentEpoch, finishedGameId == gameId else { return }
        if usesLives && eliminationRevealDelayNs > 0 {
            eliminationFinishTask?.cancel()
            let delayNs = eliminationRevealDelayNs
            eliminationFinishTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled, let self else { return }
                guard self.mode == .multiplayerHost, epoch == self.currentEpoch, finishedGameId == self.gameId else { return }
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
        stopAllTasks()
        standings = finalStandings
        phase = .finished
        savePersonalRecords()
        if finalStandings.first?.playerId == localPlayerId {
            ArcadeFeedback.shared.playVictory()
        } else {
            ArcadeFeedback.shared.playRoundStart()
        }
    }

    private func finishSolo() {
        stopAllTasks()
        applyLocalProgressImmediately()
        savePersonalRecords()
        ArcadeFeedback.shared.playVictory()
        phase = .finished
    }

    private func loadPersistedRecords() {
        let defaults = UserDefaults.standard
        for id in MinigameID.allCases where id.isBrainTraining {
            let best = defaults.integer(forKey: "brain.\(id.rawValue).bestScore")
            if best > 0 {
                bestScores[id] = best
            }
            let age = defaults.integer(forKey: "brain.\(id.rawValue).bestAge")
            if age >= 20 && age <= 80 {
                bestBrainAges[id] = age
            }
        }
    }

    private func savePersonalRecords() {
        let defaults = UserDefaults.standard
        if localScore > (bestScores[gameId] ?? 0) {
            bestScores[gameId] = localScore
            defaults.set(localScore, forKey: "brain.\(gameId.rawValue).bestScore")
        }
        if localCorrect > 0 {
            let age = localBrainAge
            if let existing = bestBrainAges[gameId] {
                if age < existing {
                    bestBrainAges[gameId] = age
                    defaults.set(age, forKey: "brain.\(gameId.rawValue).bestAge")
                }
            } else {
                bestBrainAges[gameId] = age
                defaults.set(age, forKey: "brain.\(gameId.rawValue).bestAge")
            }
        }
    }

    private func bindMultiplayerCallbacks() {
        p2pSession.onBrainProgressReceived = { [weak self] update, senderId in
            self?.hostReceiveProgress(update, senderPlayerId: senderId)
        }
        p2pSession.onBrainStandingsSync = { [weak self] epoch, incomingGameId, synced in
            guard let self, epoch == self.currentEpoch, incomingGameId == self.gameId else { return }
            var merged = synced
            if let idx = merged.firstIndex(where: { $0.playerId == self.localPlayerId }) {
                merged[idx].score = max(merged[idx].score, self.localScore)
                merged[idx].correctCount = max(merged[idx].correctCount, self.localCorrect)
                merged[idx].wrongCount = max(merged[idx].wrongCount, self.localWrong)
                merged[idx].bestStreak = max(merged[idx].bestStreak, self.localBestStreak)
                merged[idx].roundsCompleted = max(merged[idx].roundsCompleted, self.localRoundsCompleted)
            }
            self.standings = merged
        }
        p2pSession.onBrainMatchFinished = { [weak self] epoch, incomingGameId, finalStandings in
            guard let self, epoch == self.currentEpoch, incomingGameId == self.gameId else { return }
            self.finishMultiplayer(finalStandings: finalStandings)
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
        showGoFlash = false
    }
}
