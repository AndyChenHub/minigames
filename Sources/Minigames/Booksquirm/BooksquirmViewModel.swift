import Foundation
import SwiftUI

public struct BookFootstepDust: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let x: Double
    public let y: Double
    public let createdAt: Double
}

@MainActor
public final class BooksquirmViewModel: ObservableObject {
    @Published public private(set) var mode: PartyGameMode = .soloWithBots
    @Published public private(set) var phase: PartyGamePhase = .readyLeadIn
    @Published public private(set) var countdownNumber: Int = 3
    @Published public private(set) var showGoFlash: Bool = false
    @Published public private(set) var engine: BooksquirmEngine = BooksquirmEngine(seed: 1, roster: [])
    @Published public private(set) var standings: [PartyPlayerStanding] = []
    @Published public private(set) var shakeTrigger: Int = 0
    @Published public private(set) var slamFlashOpacity: Double = 0
    @Published public private(set) var lastSlamAtMonotonic: Double = -10.0
    @Published public private(set) var footstepDust: [BookFootstepDust] = []
    @Published public private(set) var disconnectBanner: String?
    @Published public private(set) var soloBestPages: Int

    public let localPlayerId: String
    public let p2pSession: P2PMultiplayerSession

    private let arbiter = PartySurvivalArbiter()
    private var currentEpoch: UInt64 = 0
    private var localInputX: Double = 0
    private var localInputY: Double = 0

    // Host-authoritative multiplayer sync state
    private var inputPacketSeq: UInt32 = 0
    private var lastSentInputX: Double = 0
    private var lastSentInputY: Double = 0
    private var lastInputSentAt: Double = 0

    private var remoteInputs: [String: (seq: UInt32, dx: Double, dy: Double)] = [:]
    private var hostSnapshotSeq: UInt32 = 0
    private var lastHostSnapshotAt: Double = 0
    private var lastReceivedSnapshotSeq: UInt32 = 0

    private var lastDustAt: Double = 0
    private var soloFinishScheduled: Bool = false

    private var simTask: Task<Void, Never>?
    private var leadInTask: Task<Void, Never>?
    private var goFlashTask: Task<Void, Never>?

    public init(p2pSession: P2PMultiplayerSession) {
        self.p2pSession = p2pSession
        self.localPlayerId = p2pSession.localPlayerId
        self.soloBestPages = UserDefaults.standard.integer(forKey: "booksquirm.soloBestPages")
    }

    public var isHost: Bool { mode == .multiplayerHost }
    public var canRestart: Bool { mode == .soloWithBots || mode == .multiplayerHost }

    public var localPlayer: BooksquirmPlayerState? {
        engine.players.first(where: { $0.id == localPlayerId })
    }

    public var isLocalPlayerSafeRightNow: Bool {
        guard let me = localPlayer, me.isAlive else { return false }
        return engine.isPointSafe(me.x, me.y)
    }

    public var pageFlipProgress: Double {
        switch engine.subphase {
        case .turning(let progress):
            return progress
        case .slammed:
            return 1.0
        }
    }

    // MARK: - Controls

    public func setMoveInput(dx: Double, dy: Double) {
        localInputX = dx
        localInputY = dy
        if mode == .multiplayerClient, case .playing = phase {
            let delta = hypot(dx - lastSentInputX, dy - lastSentInputY)
            let stopped = (hypot(dx, dy) < 0.05 && hypot(lastSentInputX, lastSentInputY) >= 0.05)
            if delta >= 0.14 || stopped {
                sendClientInputToHost(force: true)
            }
        }
    }

    // MARK: - Start Solo & Multiplayer

    public func startSolo(leadInMs: Int = 3_000) {
        stopAllTasks()
        mode = .soloWithBots
        currentEpoch &+= 1
        disconnectBanner = nil
        soloFinishScheduled = false

        let seed = UInt64.random(in: 1...UInt64.max)
        let myChar = p2pSession.localCharacter
        var roster = [
            PartyPlayerStanding(playerId: localPlayerId, displayName: p2pSession.localDisplayName, character: myChar, isBot: false)
        ]
        for (i, botChar) in myChar.otherCharacters.enumerated() {
            roster.append(
                PartyPlayerStanding(playerId: "bot-\(i)-\(botChar.rawValue)", displayName: botChar.displayName, character: botChar, isBot: true)
            )
        }
        setupMatch(epoch: currentEpoch, seed: seed, roster: roster, localStartMs: MonotonicClock.nowMs() + Int64(leadInMs))
    }

    public func startMultiplayerAsHost(leadInMs: Int = 3_000, seed: UInt64? = nil) {
        stopAllTasks()
        mode = .multiplayerHost
        currentEpoch = UInt64(Date().timeIntervalSince1970 * 1000) ^ UInt64.random(in: 1...UInt64.max)
        disconnectBanner = nil
        soloFinishScheduled = false
        p2pSession.markMatchPhase(true)
        bindMultiplayerCallbacks()

        let matchSeed = seed ?? UInt64.random(in: 1...UInt64.max)
        let hostStartMs = MonotonicClock.nowMs() + Int64(leadInMs)
        var roster = p2pSession.players.map {
            PartyPlayerStanding(playerId: $0.id, displayName: $0.displayName, character: $0.character, isBot: false)
        }
        let used = Set(roster.map(\.character))
        for (i, botChar) in PlayableCharacter.allCases.filter({ !used.contains($0) }).enumerated() where roster.count < 4 {
            roster.append(
                PartyPlayerStanding(playerId: "bot-\(i)-\(botChar.rawValue)", displayName: botChar.displayName, character: botChar, isBot: true)
            )
        }

        let payload = PartyMatchStartPayload(
            gameId: .booksquirm,
            epoch: currentEpoch,
            seed: matchSeed,
            hostStartUptimeMs: hostStartMs,
            leadInMs: leadInMs,
            roster: roster
        )
        p2pSession.broadcast(.partyMatchStarted(payload: payload), reliable: true)
        setupMatch(epoch: currentEpoch, seed: matchSeed, roster: roster, localStartMs: hostStartMs)
    }

    public func attachAsMultiplayerClient(_ payload: PartyMatchStartPayload) {
        stopAllTasks()
        mode = .multiplayerClient
        currentEpoch = payload.epoch
        disconnectBanner = nil
        soloFinishScheduled = false
        bindMultiplayerCallbacks()

        Task { [weak self] in
            guard let self else { return }
            let localStartMs = await self.p2pSession.clockSync.safeLocalStartMs(
                hostStartUptimeMs: payload.hostStartUptimeMs,
                leadInMs: payload.leadInMs
            )
            self.setupMatch(epoch: payload.epoch, seed: payload.seed, roster: payload.roster, localStartMs: localStartMs)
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

    // MARK: - Simulation Loop

    private func setupMatch(epoch: UInt64, seed: UInt64, roster: [PartyPlayerStanding], localStartMs: Int64) {
        self.engine = BooksquirmEngine(seed: seed, roster: roster)
        self.standings = roster
        self.localInputX = 0
        self.localInputY = 0
        self.inputPacketSeq = 0
        self.lastSentInputX = 0
        self.lastSentInputY = 0
        self.lastInputSentAt = 0
        self.remoteInputs.removeAll()
        self.hostSnapshotSeq = 0
        self.lastHostSnapshotAt = 0
        self.lastReceivedSnapshotSeq = 0
        self.slamFlashOpacity = 0
        self.lastSlamAtMonotonic = -10.0
        self.footstepDust.removeAll()
        self.phase = .readyLeadIn

        ArcadeFeedback.shared.prepareHaptics()

        Task { [weak self] in
            guard let self else { return }
            await self.arbiter.setFinishedHandler { [weak self] finishedEpoch, finalStandings in
                await MainActor.run {
                    self?.handleArbiterFinished(epoch: finishedEpoch, finalStandings: finalStandings)
                }
            }
            _ = await self.arbiter.startMatch(epoch: epoch, roster: roster)
        }

        let initialWaitMs = max(0, min(4_500, localStartMs - MonotonicClock.nowMs()))
        self.showGoFlash = false
        self.countdownNumber = max(1, min(3, Int(ceil(Double(initialWaitMs) / 1000.0))))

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
            self.phase = .playing
            self.triggerGoFlash()
            ArcadeFeedback.shared.playRoundStart()
            if self.mode == .multiplayerHost {
                self.broadcastAuthoritativeSnapshot(force: true, didSlam: false, eliminatedIds: [], survivedIds: [])
            }
            self.startSimLoop()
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

    private func startSimLoop() {
        simTask?.cancel()
        let sleepNs: UInt64 = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")
            ? 250_000_000
            : 16_000_000

        simTask = Task { [weak self] in
            var lastTick = MonotonicClock.nowSeconds()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: sleepNs)
                guard !Task.isCancelled, let self else { return }
                guard case .playing = self.phase else { return }

                let now = MonotonicClock.nowSeconds()
                let dt = min(0.05, max(0.001, now - lastTick))
                lastTick = now

                if self.slamFlashOpacity > 0 {
                    self.slamFlashOpacity = max(0, self.slamFlashOpacity - dt * 2.8)
                }

                if self.mode == .multiplayerClient {
                    self.engine.extrapolateClientVisuals(
                        dt: dt,
                        localPlayerId: self.localPlayerId,
                        localInput: (self.localInputX, self.localInputY)
                    )
                    self.sampleFootstepDust(now: now)
                    self.sendClientInputToHost(force: false)
                } else {
                    self.stepAuthoritativeHostOrSolo(dt: dt, now: now)
                }
            }
        }
    }

    private func stepAuthoritativeHostOrSolo(dt: Double, now: Double) {
        let prevPage = engine.currentPage.pageNumber
        var humanInputs: [String: (dx: Double, dy: Double)] = [
            localPlayerId: (localInputX, localInputY)
        ]
        if mode == .multiplayerHost {
            for (playerId, input) in remoteInputs {
                humanInputs[playerId] = (input.dx, input.dy)
            }
        }

        let stepResult = engine.step(dt: dt, humanInputs: humanInputs)
        sampleFootstepDust(now: now)

        if stepResult.didSlamPage {
            slamFlashOpacity = 0.55
            lastSlamAtMonotonic = now
            ArcadeFeedback.shared.playPageSlam()

            if stepResult.survivedPlayerIds.contains(localPlayerId) {
                ArcadeFeedback.shared.playFound()
            }
            if stepResult.eliminatedPlayerIds.contains(localPlayerId) {
                shakeTrigger += 1
                ArcadeFeedback.shared.playWrong()
            }

            let epochCopy = currentEpoch
            let currentPlayers = engine.players
            Task { [weak self] in
                guard let self else { return }
                for p in currentPlayers where p.isAlive {
                    _ = await self.arbiter.updateScore(
                        epoch: epochCopy,
                        playerId: p.id,
                        score: p.pagesSurvived,
                        survivedMs: p.survivedMs
                    )
                }
            }

            let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")
            if !isUITestQuiesce {
                for elimId in stepResult.eliminatedPlayerIds {
                    let p = engine.players.first(where: { $0.id == elimId })
                    reportElimination(
                        playerId: elimId,
                        survivedMs: p?.survivedMs ?? Int(engine.elapsedSeconds * 1000),
                        pagesSurvived: p?.pagesSurvived ?? 0
                    )
                }
            }

            if !isUITestQuiesce && mode == .soloWithBots && stepResult.eliminatedPlayerIds.contains(localPlayerId) && !soloFinishScheduled {
                soloFinishScheduled = true
                let finishEpoch = currentEpoch
                Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 650_000_000)
                    guard let self, finishEpoch == self.currentEpoch, case .playing = self.phase else { return }
                    _ = await self.arbiter.finishByTimeout(epoch: finishEpoch)
                }
            }
        }

        if mode == .multiplayerHost {
            let pageChanged = (engine.currentPage.pageNumber != prevPage)
            broadcastAuthoritativeSnapshot(
                force: stepResult.didSlamPage || pageChanged,
                didSlam: stepResult.didSlamPage,
                eliminatedIds: stepResult.eliminatedPlayerIds,
                survivedIds: stepResult.survivedPlayerIds
            )
        }
    }

    private func sampleFootstepDust(now: Double) {
        guard (now - lastDustAt) >= 0.095 else { return }
        lastDustAt = now
        for p in engine.players where p.isAlive && hypot(p.vx, p.vy) > 0.16 {
            footstepDust.append(BookFootstepDust(x: p.x, y: p.y, createdAt: now))
        }
        footstepDust.removeAll { now - $0.createdAt > 0.42 }
    }

    private func reportElimination(playerId: String, survivedMs: Int, pagesSurvived: Int) {
        guard mode != .multiplayerClient else { return }

        let epochCopy = currentEpoch
        let finishWhenOneLeft = (mode == .multiplayerHost)
        Task { [weak self] in
            guard let self else { return }
            let (updated, didFinish) = await self.arbiter.reportElimination(
                epoch: epochCopy,
                playerId: playerId,
                survivedMs: survivedMs,
                score: pagesSurvived,
                finishWhenOneLeft: finishWhenOneLeft
            )
            self.standings = updated
            if self.mode == .multiplayerHost && !didFinish {
                self.p2pSession.broadcast(.partyStandingsSync(epoch: epochCopy, standings: updated), reliable: true)
            }
        }
    }

    private func handleArbiterFinished(epoch: UInt64, finalStandings: [PartyPlayerStanding]) {
        guard epoch == currentEpoch else { return }
        if mode == .multiplayerHost {
            p2pSession.broadcast(.partyMatchFinished(epoch: epoch, finalStandings: finalStandings), reliable: true)
        }
        finishMatch(finalStandings: finalStandings)
    }

    private func finishMatch(finalStandings: [PartyPlayerStanding]) {
        stopAllTasks()
        standings = finalStandings
        phase = .finished

        let myPages = finalStandings.first(where: { $0.playerId == localPlayerId })?.score ?? localPlayer?.pagesSurvived ?? 0
        if myPages > soloBestPages {
            soloBestPages = myPages
            UserDefaults.standard.set(soloBestPages, forKey: "booksquirm.soloBestPages")
        }

        if finalStandings.first?.playerId == localPlayerId {
            ArcadeFeedback.shared.playVictory()
        } else {
            ArcadeFeedback.shared.playRoundStart()
        }
    }

    // MARK: - Host-Authoritative P2P Sync

    private func sendClientInputToHost(force: Bool) {
        guard mode == .multiplayerClient else { return }
        let now = MonotonicClock.nowSeconds()
        if !force && (now - lastInputSentAt) < 0.033 { return }
        lastInputSentAt = now
        lastSentInputX = localInputX
        lastSentInputY = localInputY
        inputPacketSeq &+= 1

        let payload = BooksquirmInputPayload(
            epoch: currentEpoch,
            seq: inputPacketSeq,
            playerId: localPlayerId,
            dx: localInputX,
            dy: localInputY
        )
        p2pSession.sendToHost(.booksquirmInput(payload: payload), reliable: true)
    }

    private func broadcastAuthoritativeSnapshot(
        force: Bool,
        didSlam: Bool,
        eliminatedIds: [String],
        survivedIds: [String]
    ) {
        guard mode == .multiplayerHost else { return }
        let now = MonotonicClock.nowSeconds()
        if !force && (now - lastHostSnapshotAt) < 0.033 { return }
        lastHostSnapshotAt = now
        hostSnapshotSeq &+= 1

        let snapshot = engine.makeWorldSnapshot(
            epoch: currentEpoch,
            seq: hostSnapshotSeq,
            didSlamThisTick: didSlam,
            eliminatedIds: eliminatedIds,
            survivedIds: survivedIds
        )
        p2pSession.broadcast(.booksquirmWorldSnapshot(snapshot: snapshot), reliable: true)
    }

    private func bindMultiplayerCallbacks() {
        p2pSession.onBooksquirmInputReceived = { [weak self] payload, senderId in
            guard let self,
                  self.mode == .multiplayerHost,
                  payload.epoch == self.currentEpoch,
                  senderId != self.localPlayerId else { return }
            if let existing = self.remoteInputs[senderId], payload.seq <= existing.seq {
                return
            }
            self.remoteInputs[senderId] = (
                payload.seq,
                max(-1.0, min(1.0, payload.dx)),
                max(-1.0, min(1.0, payload.dy))
            )
        }

        p2pSession.onBooksquirmWorldSnapshot = { [weak self] snapshot in
            guard let self,
                  self.mode == .multiplayerClient,
                  snapshot.epoch == self.currentEpoch,
                  snapshot.seq > self.lastReceivedSnapshotSeq else { return }
            self.lastReceivedSnapshotSeq = snapshot.seq
            let now = MonotonicClock.nowSeconds()

            self.engine.applyAuthoritativeSnapshot(snapshot, localPlayerId: self.localPlayerId)

            if snapshot.didSlamThisTick {
                self.slamFlashOpacity = 0.55
                self.lastSlamAtMonotonic = now
                ArcadeFeedback.shared.playPageSlam()
                if snapshot.newlySurvivedIds.contains(self.localPlayerId) {
                    ArcadeFeedback.shared.playFound()
                }
                if snapshot.newlyEliminatedIds.contains(self.localPlayerId) {
                    self.shakeTrigger += 1
                    ArcadeFeedback.shared.playWrong()
                }
            }
        }

        p2pSession.onPartyStandingsSync = { [weak self] epoch, synced in
            guard let self, epoch == self.currentEpoch else { return }
            self.standings = synced
        }
        p2pSession.onPartyMatchFinished = { [weak self] epoch, finalStandings in
            guard let self, epoch == self.currentEpoch else { return }
            self.finishMatch(finalStandings: finalStandings)
        }
        p2pSession.onPlayerDisconnectedDuringMatch = { [weak self] playerId in
            guard let self, self.mode == .multiplayerHost else { return }
            self.remoteInputs.removeValue(forKey: playerId)
            self.reportElimination(playerId: playerId, survivedMs: Int(self.engine.elapsedSeconds * 1000), pagesSurvived: 0)
        }
        p2pSession.onHostDisconnected = { [weak self] in
            self?.disconnectBanner = "Host left the game."
            self?.stopAllTasks()
        }
    }

    private func stopAllTasks() {
        simTask?.cancel()
        simTask = nil
        leadInTask?.cancel()
        leadInTask = nil
        goFlashTask?.cancel()
        goFlashTask = nil
        showGoFlash = false
    }
}
