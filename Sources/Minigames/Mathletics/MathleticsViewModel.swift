import Foundation
import SwiftUI

public enum MathleticsGameMode: Equatable, Sendable {
    case solo
    case multiplayerHost
    case multiplayerClient
}

public enum MathleticsPhase: Equatable, Sendable {
    case readyLeadIn
    case playing
    case finished
}

public enum MathleticsAnswerFeedback: Equatable, Sendable {
    case correct
    case wrong(correctionText: String)
}

/// Zero-latency Live Mathletics ViewModel supporting Solo Sprint (only you)
/// and Synchronized P2P Multiplayer Races (strictly only joined players — zero AI bots!).
@MainActor
public final class MathleticsViewModel: ObservableObject {
    public static let wrongSubmitCooldownSeconds: Double = 0.40

    @Published public private(set) var mode: MathleticsGameMode = .solo
    @Published public private(set) var phase: MathleticsPhase = .readyLeadIn
    @Published public private(set) var countdownNumber: Int = 3
    @Published public private(set) var showGoFlash: Bool = false
    @Published public private(set) var engine: MathleticsEngine = MathleticsEngine(seed: 1, level: 2)
    @Published public private(set) var typedInput: String = ""
    @Published public private(set) var remainingSeconds: Double = 60.0
    @Published public private(set) var maxDurationSeconds: Double = 60.0
    @Published public private(set) var usesLives: Bool = false
    @Published public private(set) var maxLives: Int = 0
    @Published public private(set) var remainingLives: Int = 0
    @Published public private(set) var level: Int = 2
    @Published public private(set) var standings: [MathleticsPlayerProgress] = []
    @Published public private(set) var answerFeedback: MathleticsAnswerFeedback? = nil
    @Published public private(set) var isWrongCooldownActive: Bool = false
    @Published public private(set) var shakeTrigger: Int = 0
    @Published public private(set) var lastCorrectAtMonotonic: Double = 0.0
    @Published public private(set) var lastWrongAtMonotonic: Double = 0.0
    @Published public private(set) var trackScaleBumpTrigger: Int = 0
    @Published public private(set) var isSoloClockPaused: Bool = false
    @Published public private(set) var disconnectBanner: String?

    // Persisted Solo standard (Level 2, 60s) personal records
    @Published public private(set) var soloBestScore: Int
    @Published public private(set) var soloBestStreak: Int

    public let localPlayerId: String
    public let p2pSession: P2PMultiplayerSession

    private let arbiter = MathleticsRaceArbiter()
    private var currentEpoch: UInt64 = 0
    private var matchConfig: MathleticsConfig = .standard
    private var raceLocalStartSeconds: Double = 0.0
    private var progressPacketSeq: UInt32 = 0
    private var lastCountdownTickSecond: Int = -1
    private var lastLeadInSpokenSecond: Int = -1
    private var lastObservedTrackMax: Int = 10
    private var wrongCooldownEndsAt: Double = 0.0
    private var hasBoundMultiplayerCallbacks: Bool = false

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
    private var feedbackClearTask: Task<Void, Never>?
    private var wrongCooldownTask: Task<Void, Never>?
    private var goFlashTask: Task<Void, Never>?
    private var hostCoalesceTask: Task<Void, Never>?
    private var hostHeartbeatTask: Task<Void, Never>?

    public init(p2pSession: P2PMultiplayerSession) {
        self.p2pSession = p2pSession
        self.localPlayerId = p2pSession.localPlayerId
        self.soloBestScore = UserDefaults.standard.integer(forKey: "mathletics.soloBestScore")
        self.soloBestStreak = UserDefaults.standard.integer(forKey: "mathletics.soloBestStreak")
    }

    public var isHost: Bool { mode == .multiplayerHost }
    public var canRestart: Bool { mode == .solo || mode == .multiplayerHost }
    public var raceStartMonotonicSeconds: Double { raceLocalStartSeconds }
    public var activeConfig: MathleticsConfig { matchConfig }

    public var isStandardSoloConfig: Bool {
        mode == .solo
            && !usesLives
            && level == MathleticsConfig.standard.level
            && abs(maxDurationSeconds - MathleticsConfig.standard.durationSeconds) < 0.5
    }

    public var localProgress: MathleticsPlayerProgress? {
        standings.first(where: { $0.playerId == localPlayerId })
    }

    /// Dynamic Live Mathletics track scale: starts at 10, expands cleanly in multiples of 10
    /// as the fastest player races ahead!
    public var trackMaxScore: Int {
        let highest = standings.map(\.score).max() ?? 0
        let step = 10
        let scaled = ((highest / step) + 1) * step
        return max(10, scaled)
    }

    // MARK: - Start Solo (Strictly Only the Local Player)

    public func startSolo(config: MathleticsConfig = .standard, leadInMs: Int = 3_000) {
        stopAllTasks()
        clearMultiplayerCallbacksIfBound()
        resetPauseState()
        mode = .solo
        matchConfig = config
        currentEpoch &+= 1
        disconnectBanner = nil
        typedInput = ""
        answerFeedback = nil
        progressPacketSeq = 0
        lastCountdownTickSecond = -1
        lastObservedTrackMax = 10
        lastCorrectAtMonotonic = 0
        lastWrongAtMonotonic = 0
        wrongCooldownEndsAt = 0
        isWrongCooldownActive = false
        hostStandingsDirty = false
        lastHostBroadcastAt = -10.0

        let seed = UInt64.random(in: 1...UInt64.max)
        engine = MathleticsEngine(seed: seed, level: config.level)
        level = engine.level
        usesLives = config.useLivesMode
        maxLives = config.useLivesMode ? config.livesCount : 0
        remainingLives = maxLives
        maxDurationSeconds = config.durationSeconds
        remainingSeconds = config.durationSeconds

        standings = [
            MathleticsPlayerProgress(
                playerId: localPlayerId,
                displayName: p2pSession.localDisplayName,
                character: p2pSession.localCharacter
            )
        ]

        ArcadeFeedback.shared.prepareHaptics()
        let clampedLead = max(0, leadInMs)
        let localStartMs = MonotonicClock.nowMs() + Int64(clampedLead)
        startCountdownAndBegin(localStartMs: localStartMs, totalLeadInMs: clampedLead)
    }

    // MARK: - Start Multiplayer (Host — Strictly Only Joined Room Players)

    public func startMultiplayerAsHost(leadInMs: Int = 3_000, seed: UInt64? = nil) {
        stopAllTasks()
        resetPauseState()
        mode = .multiplayerHost
        phase = .readyLeadIn
        matchConfig = p2pSession.mathleticsConfig
        usesLives = false
        maxLives = 0
        remainingLives = 0
        maxDurationSeconds = matchConfig.durationSeconds
        remainingSeconds = matchConfig.durationSeconds
        currentEpoch = UInt64(Date().timeIntervalSince1970 * 1000) ^ UInt64.random(in: 1...UInt64.max)
        disconnectBanner = nil
        typedInput = ""
        answerFeedback = nil
        progressPacketSeq = 0
        lastCountdownTickSecond = -1
        lastObservedTrackMax = 10
        lastCorrectAtMonotonic = 0
        lastWrongAtMonotonic = 0
        wrongCooldownEndsAt = 0
        isWrongCooldownActive = false
        hostStandingsDirty = false
        lastHostBroadcastAt = -10.0

        p2pSession.markMatchPhase(true)
        bindMultiplayerCallbacks()
        ArcadeFeedback.shared.prepareHaptics()

        let matchSeed = seed ?? UInt64.random(in: 1...UInt64.max)
        let clampedLead = max(0, leadInMs)
        let hostStartMs = MonotonicClock.nowMs() + Int64(clampedLead)
        let joinedRoster = p2pSession.players.isEmpty ? [p2pSession.localProfile] : p2pSession.players
        countdownNumber = clampedLead > 0 ? max(1, min(3, Int(ceil(Double(clampedLead) / 1000.0)))) : 0
        let initialStandings = joinedRoster.map {
            MathleticsPlayerProgress(playerId: $0.id, displayName: $0.displayName, character: $0.character)
        }
        engine = MathleticsEngine(seed: matchSeed, level: matchConfig.level)
        level = engine.level
        standings = initialStandings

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

            let arbiterStandings = await self.arbiter.startRace(
                epoch: epochCopy,
                config: configCopy,
                hostStartUptimeMs: hostStartMs,
                players: joinedRoster,
                enableAutoTimeout: true
            )
            guard !Task.isCancelled, self.currentEpoch == epochCopy, self.mode == .multiplayerHost else { return }

            let payload = MathleticsMatchStartPayload(
                epoch: epochCopy,
                config: configCopy,
                seed: matchSeed,
                hostStartUptimeMs: hostStartMs,
                leadInMs: clampedLead,
                standings: arbiterStandings
            )
            self.p2pSession.broadcast(.mathleticsMatchStarted(payload: payload), reliable: true)
            self.applySynchronizedStart(payload, localStartMs: hostStartMs)
        }
    }

    // MARK: - Attach Multiplayer (Client)

    public func attachAsMultiplayerClient(_ payload: MathleticsMatchStartPayload) {
        stopAllTasks()
        resetPauseState()
        mode = .multiplayerClient
        phase = .readyLeadIn
        countdownNumber = payload.leadInMs > 0 ? max(1, min(3, Int(ceil(Double(payload.leadInMs) / 1000.0)))) : 0
        currentEpoch = payload.epoch
        matchConfig = payload.config
        usesLives = false
        maxLives = 0
        remainingLives = 0
        maxDurationSeconds = payload.config.durationSeconds
        remainingSeconds = payload.config.durationSeconds
        engine = MathleticsEngine(seed: payload.seed, level: payload.config.level)
        level = engine.level
        standings = payload.standings
        disconnectBanner = nil
        typedInput = ""
        answerFeedback = nil
        progressPacketSeq = 0
        lastCountdownTickSecond = -1
        lastObservedTrackMax = 10
        lastCorrectAtMonotonic = 0
        lastWrongAtMonotonic = 0
        wrongCooldownEndsAt = 0
        isWrongCooldownActive = false
        hostStandingsDirty = false
        lastHostBroadcastAt = -10.0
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

    /// Cancels all in-flight timers, async tasks, and multiplayer callbacks without changing the P2P room connection.
    public func cancelActiveMatch() {
        let priorEpoch = currentEpoch
        currentEpoch &+= 1
        stopAllTasks()
        clearMultiplayerCallbacksIfBound()
        resetPauseState()
        hostStandingsDirty = false
        wrongCooldownEndsAt = 0
        isWrongCooldownActive = false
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

    /// Pauses solo sprint countdown and wrong-answer cooldown while inactive/backgrounded.
    /// Multiplayer races stay wall-clock synced with the host.
    public func handleScenePhase(_ scenePhase: ScenePhase) {
        isPausedForScene = (scenePhase != .active)
        updateSoloPauseState()
    }

    public func setExitConfirmationPaused(_ paused: Bool) {
        isPausedForExitDialog = paused
        updateSoloPauseState()
    }

    // MARK: - 0ms Local Number Pad Input

    private func canAcceptLiveInput() -> Bool {
        guard case .playing = phase, !isSoloClockPaused else { return false }
        if mode != .solo && (MonotonicClock.nowSeconds() - raceLocalStartSeconds) >= maxDurationSeconds {
            return false
        }
        return true
    }

    public func tapDigit(_ digit: Int) {
        guard canAcceptLiveInput(), (0...9).contains(digit) else { return }
        guard typedInput.count < 4 else { return }
        if typedInput == "0" {
            typedInput = "\(digit)"
        } else {
            typedInput.append("\(digit)")
        }
        ArcadeFeedback.shared.playKeyClick()
    }

    public func tapBackspace() {
        guard canAcceptLiveInput(), !typedInput.isEmpty else { return }
        typedInput.removeLast()
        ArcadeFeedback.shared.playKeyClick()
    }

    public func tapClear() {
        guard canAcceptLiveInput(), !typedInput.isEmpty else { return }
        typedInput = ""
        ArcadeFeedback.shared.playKeyClick()
    }

    /// Evaluates the currently typed answer immediately at 0ms local latency and
    /// syncs progress to the host right away. Enforces a brief 400ms cooldown after a
    /// wrong answer to prevent rapid spam-skipping while allowing digits of the next answer to be queued.
    public func submitCurrentInput() {
        guard canAcceptLiveInput() else { return }
        let now = MonotonicClock.nowSeconds()
        if isWrongCooldownActive && now < wrongCooldownEndsAt {
            return
        }
        if isWrongCooldownActive && now >= wrongCooldownEndsAt {
            isWrongCooldownActive = false
        }

        let cleaned = typedInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, let submittedValue = Int(cleaned) else { return }

        typedInput = ""
        let outcome = engine.submitAnswer(submittedValue)

        switch outcome {
        case .correct:
            lastCorrectAtMonotonic = now
            ArcadeFeedback.shared.playFound()
            flashFeedback(.correct, durationNs: 280_000_000)

        case .wrong(let question, _, _, _):
            lastWrongAtMonotonic = now
            shakeTrigger += 1
            isWrongCooldownActive = true
            wrongCooldownEndsAt = now + Self.wrongSubmitCooldownSeconds
            scheduleWrongCooldownClear(after: Self.wrongSubmitCooldownSeconds)
            ArcadeFeedback.shared.playWrong()
            if mode == .solo && usesLives {
                remainingLives = max(0, remainingLives - 1)
                let suffix = remainingLives == 0 ? "OUT OF LIVES" : "\(remainingLives) LEFT"
                flashFeedback(.wrong(correctionText: "\(question.solvedText) · \(suffix)"), durationNs: 600_000_000)
            } else {
                flashFeedback(.wrong(correctionText: question.solvedText), durationNs: 550_000_000)
            }
        }

        applyLocalProgressImmediately()

        if mode == .solo && usesLives && remainingLives <= 0 {
            finishSoloRace()
            return
        }

        if mode != .solo {
            sendProgressImmediately()
        }
    }

    // MARK: - Private Pause & Cooldown Helpers

    private func resetPauseState() {
        isPausedForScene = false
        isPausedForExitDialog = false
        soloPauseStartedAt = nil
        pausedLeadInRemainingMs = nil
        isSoloClockPaused = false
    }

    private func updateSoloPauseState() {
        guard mode == .solo else {
            isSoloClockPaused = false
            return
        }
        let shouldPause = isPausedForScene || isPausedForExitDialog
        isSoloClockPaused = shouldPause

        if shouldPause {
            guard soloPauseStartedAt == nil else { return }
            let now = MonotonicClock.nowSeconds()
            soloPauseStartedAt = now
            if case .playing = phase {
                clockTickTask?.cancel()
                clockTickTask = nil
                wrongCooldownTask?.cancel()
                wrongCooldownTask = nil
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
                if isWrongCooldownActive {
                    wrongCooldownEndsAt += pausedDelta
                    let remainingCooldown = wrongCooldownEndsAt - now
                    if remainingCooldown > 0.005 {
                        scheduleWrongCooldownClear(after: remainingCooldown)
                    } else {
                        isWrongCooldownActive = false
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

    private func scheduleWrongCooldownClear(after seconds: Double) {
        wrongCooldownTask?.cancel()
        let epochCopy = currentEpoch
        let waitNs = UInt64(max(1.0, (seconds * 1_000_000_000.0).rounded()))
        wrongCooldownTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: waitNs)
            guard !Task.isCancelled, let self, self.currentEpoch == epochCopy else { return }
            self.isWrongCooldownActive = false
        }
    }

    private func checkTrackScaleBump() {
        let nextMax = trackMaxScore
        if nextMax > lastObservedTrackMax {
            lastObservedTrackMax = nextMax
            trackScaleBumpTrigger &+= 1
        }
    }

    // MARK: - Private Sync & Clock Helpers

    private func applySynchronizedStart(_ payload: MathleticsMatchStartPayload, localStartMs: Int64) {
        engine = MathleticsEngine(seed: payload.seed, level: payload.config.level)
        level = engine.level
        standings = payload.standings
        maxDurationSeconds = payload.config.durationSeconds
        remainingSeconds = payload.config.durationSeconds
        typedInput = ""
        answerFeedback = nil
        lastCountdownTickSecond = -1
        lastObservedTrackMax = trackMaxScore
        lastCorrectAtMonotonic = 0
        lastWrongAtMonotonic = 0
        wrongCooldownEndsAt = 0
        isWrongCooldownActive = false
        hostStandingsDirty = false
        lastHostBroadcastAt = -10.0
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
                    return self.currentEpoch == epochCopy && self.phase == .readyLeadIn && !self.isSoloClockPaused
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
        guard !(mode == .solo && usesLives) else { return }
        let epochCopy = currentEpoch
        let sleepNs: UInt64 = ArcadeTheme.isUITestQuiesce ? 1_000_000_000 : 50_000_000

        clockTickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: sleepNs)
                guard !Task.isCancelled, let self, self.currentEpoch == epochCopy else { return }
                guard case .playing = self.phase, !self.isSoloClockPaused else { return }

                let elapsed = max(0.0, MonotonicClock.nowSeconds() - self.raceLocalStartSeconds)
                let nextRemaining = max(0.0, self.maxDurationSeconds - elapsed)
                let nextTenth = Int((nextRemaining * 10.0).rounded())
                let currentTenth = Int((self.remainingSeconds * 10.0).rounded())
                if nextTenth != currentTenth || nextRemaining <= 0.001 {
                    self.remainingSeconds = nextRemaining
                }

                let wholeSec = Int(ceil(nextRemaining))
                if wholeSec <= 10 && wholeSec >= 1 && wholeSec != self.lastCountdownTickSecond {
                    self.lastCountdownTickSecond = wholeSec
                    if wholeSec <= 5 {
                        ArcadeFeedback.shared.playTick()
                    }
                }

                if nextRemaining <= 0.001 {
                    if self.mode == .solo {
                        self.finishSoloRace()
                    }
                    return
                }
            }
        }
    }

    private func flashFeedback(_ feedback: MathleticsAnswerFeedback, durationNs: UInt64) {
        answerFeedback = feedback
        feedbackClearTask?.cancel()
        let epochCopy = currentEpoch
        feedbackClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: durationNs)
            guard !Task.isCancelled, let self, self.currentEpoch == epochCopy else { return }
            self.answerFeedback = nil
        }
    }

    private func applyLocalProgressImmediately() {
        if let idx = standings.firstIndex(where: { $0.playerId == localPlayerId }) {
            standings[idx].score = engine.score
            standings[idx].wrongCount = engine.wrongCount
            standings[idx].currentStreak = engine.currentStreak
            standings[idx].bestStreak = engine.bestStreak
            standings[idx].questionIndex = engine.questionIndex
        } else {
            standings.append(
                MathleticsPlayerProgress(
                    playerId: localPlayerId,
                    displayName: p2pSession.localDisplayName,
                    character: p2pSession.localCharacter,
                    score: engine.score,
                    wrongCount: engine.wrongCount,
                    currentStreak: engine.currentStreak,
                    bestStreak: engine.bestStreak,
                    questionIndex: engine.questionIndex
                )
            )
        }
        checkTrackScaleBump()
    }

    private func sendProgressImmediately() {
        progressPacketSeq &+= 1
        let payload = MathleticsProgressPayload(
            epoch: currentEpoch,
            seq: progressPacketSeq,
            playerId: localPlayerId,
            score: engine.score,
            wrongCount: engine.wrongCount,
            currentStreak: engine.currentStreak,
            bestStreak: engine.bestStreak,
            questionIndex: engine.questionIndex
        )
        if mode == .multiplayerHost {
            hostMergeProgress(payload)
        } else {
            p2pSession.sendToHost(.mathleticsProgress(update: payload), reliable: true)
        }
    }

    private func hostReceiveProgress(_ update: MathleticsProgressPayload, senderPlayerId: String) {
        guard mode == .multiplayerHost, update.epoch == currentEpoch else { return }
        let verified = MathleticsProgressPayload(
            epoch: update.epoch,
            seq: update.seq,
            playerId: senderPlayerId,
            score: update.score,
            wrongCount: update.wrongCount,
            currentStreak: update.currentStreak,
            bestStreak: update.bestStreak,
            questionIndex: update.questionIndex
        )
        hostMergeProgress(verified)
    }

    private func hostMergeProgress(_ update: MathleticsProgressPayload) {
        let epochCopy = currentEpoch
        Task { [weak self] in
            guard let self else { return }
            let result = await self.arbiter.submitProgressTracked(update)
            guard self.currentEpoch == epochCopy,
                  self.mode == .multiplayerHost,
                  self.phase != .finished else { return }
            guard result.didChange else { return }
            self.applyMergedStandings(result.standings)
            self.markHostStandingsDirty(epoch: epochCopy)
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
            .mathleticsStandingsSync(epoch: epoch, standings: standings),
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

    private func applyMergedStandings(_ synced: [MathleticsPlayerProgress]) {
        var merged = synced
        if let idx = merged.firstIndex(where: { $0.playerId == localPlayerId }) {
            let localAttempts = engine.score + engine.wrongCount
            let syncedAttempts = merged[idx].score + merged[idx].wrongCount
            merged[idx].score = max(merged[idx].score, engine.score)
            merged[idx].wrongCount = max(merged[idx].wrongCount, engine.wrongCount)
            merged[idx].bestStreak = max(merged[idx].bestStreak, engine.bestStreak)
            merged[idx].questionIndex = max(merged[idx].questionIndex, engine.questionIndex)
            if localAttempts > syncedAttempts {
                merged[idx].currentStreak = engine.currentStreak
            }
        }
        standings = merged
        checkTrackScaleBump()
    }

    private func hostDidFinishRace(epoch: UInt64, finalStandings: [MathleticsPlayerProgress]) {
        guard mode == .multiplayerHost, epoch == currentEpoch, phase != .finished else { return }
        p2pSession.broadcast(
            .mathleticsMatchFinished(epoch: epoch, finalStandings: finalStandings),
            reliable: true
        )
        finishMultiplayerRace(finalStandings: finalStandings)
    }

    private func finishMultiplayerRace(finalStandings: [MathleticsPlayerProgress]) {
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

    private func finishSoloRace() {
        guard phase != .finished else { return }
        stopAllTasks()
        applyLocalProgressImmediately()
        updatePersonalRecordsIfStandardSolo()
        ArcadeFeedback.shared.playVictory()
        phase = .finished
    }

    private func updatePersonalRecordsIfStandardSolo() {
        guard isStandardSoloConfig else { return }
        if engine.score > soloBestScore {
            soloBestScore = engine.score
            UserDefaults.standard.set(soloBestScore, forKey: "mathletics.soloBestScore")
        }
        if engine.bestStreak > soloBestStreak {
            soloBestStreak = engine.bestStreak
            UserDefaults.standard.set(soloBestStreak, forKey: "mathletics.soloBestStreak")
        }
    }

    private func bindMultiplayerCallbacks() {
        hasBoundMultiplayerCallbacks = true
        p2pSession.onMathleticsProgressReceived = { [weak self] update, senderId in
            self?.hostReceiveProgress(update, senderPlayerId: senderId)
        }
        p2pSession.onMathleticsStandingsSync = { [weak self] epoch, synced in
            guard let self, epoch == self.currentEpoch, self.phase != .finished else { return }
            self.applyMergedStandings(synced)
        }
        p2pSession.onMathleticsMatchFinished = { [weak self] epoch, finalStandings in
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
        p2pSession.onMathleticsProgressReceived = nil
        p2pSession.onMathleticsStandingsSync = nil
        p2pSession.onMathleticsMatchFinished = nil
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
        wrongCooldownTask?.cancel()
        wrongCooldownTask = nil
        goFlashTask?.cancel()
        goFlashTask = nil
        hostCoalesceTask?.cancel()
        hostCoalesceTask = nil
        hostHeartbeatTask?.cancel()
        hostHeartbeatTask = nil
        hostStandingsDirty = false
        isWrongCooldownActive = false
        showGoFlash = false
    }
}
