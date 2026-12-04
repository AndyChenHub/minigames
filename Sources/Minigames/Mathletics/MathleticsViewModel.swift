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

/// Zero-latency 60-second Live Mathletics ViewModel supporting Solo Sprint (only you)
/// and Synchronized P2P Multiplayer Races (strictly only joined players — zero AI bots!).
@MainActor
public final class MathleticsViewModel: ObservableObject {
    @Published public private(set) var mode: MathleticsGameMode = .solo
    @Published public private(set) var phase: MathleticsPhase = .readyLeadIn
    @Published public private(set) var countdownNumber: Int = 3
    @Published public private(set) var showGoFlash: Bool = false
    @Published public private(set) var engine: MathleticsEngine = MathleticsEngine(seed: 1, level: 2)
    @Published public private(set) var typedInput: String = ""
    @Published public private(set) var remainingSeconds: Double = 60.0
    @Published public private(set) var maxDurationSeconds: Double = 60.0
    @Published public private(set) var level: Int = 2
    @Published public private(set) var standings: [MathleticsPlayerProgress] = []
    @Published public private(set) var answerFeedback: MathleticsAnswerFeedback? = nil
    @Published public private(set) var shakeTrigger: Int = 0
    @Published public private(set) var disconnectBanner: String?

    // Persisted Solo personal records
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

    private var clockTickTask: Task<Void, Never>?
    private var leadInTask: Task<Void, Never>?
    private var feedbackClearTask: Task<Void, Never>?
    private var goFlashTask: Task<Void, Never>?

    public init(p2pSession: P2PMultiplayerSession) {
        self.p2pSession = p2pSession
        self.localPlayerId = p2pSession.localPlayerId
        self.soloBestScore = UserDefaults.standard.integer(forKey: "mathletics.soloBestScore")
        self.soloBestStreak = UserDefaults.standard.integer(forKey: "mathletics.soloBestStreak")
    }

    public var isHost: Bool { mode == .multiplayerHost }
    public var canRestart: Bool { mode == .solo || mode == .multiplayerHost }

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
        mode = .solo
        matchConfig = config
        level = config.level
        currentEpoch &+= 1
        disconnectBanner = nil
        typedInput = ""
        answerFeedback = nil
        progressPacketSeq = 0
        lastCountdownTickSecond = -1

        let seed = UInt64.random(in: 1...UInt64.max)
        engine = MathleticsEngine(seed: seed, level: config.level)
        maxDurationSeconds = config.durationSeconds
        remainingSeconds = config.durationSeconds

        // Strictly only the local player — zero bots!
        standings = [
            MathleticsPlayerProgress(
                playerId: localPlayerId,
                displayName: p2pSession.localDisplayName,
                character: p2pSession.localCharacter
            )
        ]

        ArcadeFeedback.shared.prepareHaptics()
        let localStartMs = MonotonicClock.nowMs() + Int64(max(0, leadInMs))
        startCountdownAndBegin(localStartMs: localStartMs)
    }

    // MARK: - Start Multiplayer (Host — Strictly Only Joined Room Players)

    public func startMultiplayerAsHost(leadInMs: Int = 3_000, seed: UInt64? = nil) {
        stopAllTasks()
        mode = .multiplayerHost
        phase = .readyLeadIn
        matchConfig = p2pSession.mathleticsConfig
        level = matchConfig.level
        maxDurationSeconds = matchConfig.durationSeconds
        remainingSeconds = matchConfig.durationSeconds
        currentEpoch = UInt64(Date().timeIntervalSince1970 * 1000) ^ UInt64.random(in: 1...UInt64.max)
        disconnectBanner = nil
        typedInput = ""
        answerFeedback = nil
        progressPacketSeq = 0
        lastCountdownTickSecond = -1

        p2pSession.markMatchPhase(true)
        bindMultiplayerCallbacks()

        let matchSeed = seed ?? UInt64.random(in: 1...UInt64.max)
        let hostStartMs = MonotonicClock.nowMs() + Int64(leadInMs)
        // Strictly only joined human players — ZERO AI bots!
        let joinedRoster = p2pSession.players
        let initialStandings = joinedRoster.map {
            MathleticsPlayerProgress(playerId: $0.id, displayName: $0.displayName, character: $0.character)
        }
        self.engine = MathleticsEngine(seed: matchSeed, level: matchConfig.level)
        self.standings = initialStandings

        let epochCopy = currentEpoch
        let configCopy = matchConfig

        Task { [weak self] in
            guard let self else { return }
            await self.arbiter.setFinishedHandler { [weak self] finishedEpoch, finalStandings in
                await MainActor.run {
                    self?.hostDidFinishRace(epoch: finishedEpoch, finalStandings: finalStandings)
                }
            }
            let arbiterStandings = await self.arbiter.startRace(
                epoch: epochCopy,
                config: configCopy,
                hostStartUptimeMs: hostStartMs,
                players: joinedRoster,
                enableAutoTimeout: true
            )
            let payload = MathleticsMatchStartPayload(
                epoch: epochCopy,
                config: configCopy,
                seed: matchSeed,
                hostStartUptimeMs: hostStartMs,
                leadInMs: leadInMs,
                standings: arbiterStandings
            )
            self.p2pSession.broadcast(.mathleticsMatchStarted(payload: payload), reliable: true)
            self.applySynchronizedStart(payload, localStartMs: hostStartMs)
        }
    }

    // MARK: - Attach Multiplayer (Client)

    public func attachAsMultiplayerClient(_ payload: MathleticsMatchStartPayload) {
        stopAllTasks()
        mode = .multiplayerClient
        phase = .readyLeadIn
        currentEpoch = payload.epoch
        matchConfig = payload.config
        level = payload.config.level
        maxDurationSeconds = payload.config.durationSeconds
        remainingSeconds = payload.config.durationSeconds
        engine = MathleticsEngine(seed: payload.seed, level: payload.config.level)
        standings = payload.standings
        disconnectBanner = nil
        typedInput = ""
        answerFeedback = nil
        progressPacketSeq = 0
        lastCountdownTickSecond = -1
        bindMultiplayerCallbacks()
        ArcadeFeedback.shared.prepareHaptics()

        Task { [weak self] in
            guard let self else { return }
            let localStartMs = await self.p2pSession.clockSync.safeLocalStartMs(
                hostStartUptimeMs: payload.hostStartUptimeMs,
                leadInMs: payload.leadInMs
            )
            self.applySynchronizedStart(payload, localStartMs: localStartMs)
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

    // MARK: - 0ms Local Number Pad Input

    public func tapDigit(_ digit: Int) {
        guard case .playing = phase, (0...9).contains(digit) else { return }
        guard typedInput.count < 4 else { return }
        if typedInput == "0" {
            typedInput = "\(digit)"
        } else {
            typedInput.append("\(digit)")
        }
        ArcadeFeedback.shared.playKeyClick()
    }

    public func tapBackspace() {
        guard case .playing = phase, !typedInput.isEmpty else { return }
        typedInput.removeLast()
        ArcadeFeedback.shared.playKeyClick()
    }

    public func tapClear() {
        guard case .playing = phase, !typedInput.isEmpty else { return }
        typedInput = ""
        ArcadeFeedback.shared.playKeyClick()
    }

    /// Evaluates the currently typed answer immediately at 0ms local latency and
    /// syncs progress reliably to all peers right away with zero throttle delay!
    public func submitCurrentInput() {
        guard case .playing = phase else { return }
        let cleaned = typedInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, let submittedValue = Int(cleaned) else { return }

        typedInput = ""
        let outcome = engine.submitAnswer(submittedValue)

        switch outcome {
        case .correct:
            ArcadeFeedback.shared.playFound()
            flashFeedback(.correct, durationNs: 280_000_000)

        case .wrong(let question, _, _, _):
            shakeTrigger += 1
            ArcadeFeedback.shared.playWrong()
            flashFeedback(.wrong(correctionText: question.solvedText), durationNs: 550_000_000)
        }

        // Update local lane immediately at 0ms so your chevron arrow leaps forward with zero lag!
        applyLocalProgressImmediately()

        if mode != .solo {
            sendProgressImmediately()
        }
    }

    // MARK: - Private Sync & Clock Helpers

    private func applySynchronizedStart(_ payload: MathleticsMatchStartPayload, localStartMs: Int64) {
        engine = MathleticsEngine(seed: payload.seed, level: payload.config.level)
        standings = payload.standings
        level = payload.config.level
        maxDurationSeconds = payload.config.durationSeconds
        remainingSeconds = payload.config.durationSeconds
        typedInput = ""
        answerFeedback = nil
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
            : 50_000_000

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
        feedbackClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: durationNs)
            guard !Task.isCancelled else { return }
            self?.answerFeedback = nil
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
        guard mode == .multiplayerHost else { return }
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
            let synced = await self.arbiter.submitProgress(update)
            guard epochCopy == self.currentEpoch else { return }
            self.standings = synced
            self.p2pSession.broadcast(
                .mathleticsStandingsSync(epoch: epochCopy, standings: synced),
                reliable: true
            )
        }
    }

    private func hostDidFinishRace(epoch: UInt64, finalStandings: [MathleticsPlayerProgress]) {
        guard mode == .multiplayerHost, epoch == currentEpoch else { return }
        p2pSession.broadcast(
            .mathleticsMatchFinished(epoch: epoch, finalStandings: finalStandings),
            reliable: true
        )
        finishMultiplayerRace(finalStandings: finalStandings)
    }

    private func finishMultiplayerRace(finalStandings: [MathleticsPlayerProgress]) {
        stopAllTasks()
        standings = finalStandings
        phase = .finished
        updatePersonalRecords()
        if finalStandings.first?.playerId == localPlayerId {
            ArcadeFeedback.shared.playVictory()
        } else {
            ArcadeFeedback.shared.playRoundStart()
        }
    }

    private func finishSoloRace() {
        stopAllTasks()
        applyLocalProgressImmediately()
        updatePersonalRecords()
        ArcadeFeedback.shared.playVictory()
        phase = .finished
    }

    private func updatePersonalRecords() {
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
        p2pSession.onMathleticsProgressReceived = { [weak self] update, senderId in
            self?.hostReceiveProgress(update, senderPlayerId: senderId)
        }
        p2pSession.onMathleticsStandingsSync = { [weak self] epoch, synced in
            guard let self, epoch == self.currentEpoch else { return }
            // Preserve immediate local optimistic score if local device is slightly ahead of round-trip
            var merged = synced
            if let idx = merged.firstIndex(where: { $0.playerId == self.localPlayerId }) {
                merged[idx].score = max(merged[idx].score, self.engine.score)
                merged[idx].wrongCount = max(merged[idx].wrongCount, self.engine.wrongCount)
                merged[idx].questionIndex = max(merged[idx].questionIndex, self.engine.questionIndex)
            }
            self.standings = merged
        }
        p2pSession.onMathleticsMatchFinished = { [weak self] epoch, finalStandings in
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

    private func stopAllTasks() {
        clockTickTask?.cancel()
        clockTickTask = nil
        leadInTask?.cancel()
        leadInTask = nil
        feedbackClearTask?.cancel()
        feedbackClearTask = nil
        goFlashTask?.cancel()
        goFlashTask = nil
        showGoFlash = false
    }
}
