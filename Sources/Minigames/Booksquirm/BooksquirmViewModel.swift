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
    @Published public private(set) var phase: PartyGamePhase = .playing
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
    private var lastTelemetryAt: Double = 0
    private var lastDustAt: Double = 0
    private var soloFinishScheduled: Bool = false

    private var simTask: Task<Void, Never>?
    private var leadInTask: Task<Void, Never>?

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
    }

    // MARK: - Start Solo & Multiplayer

    public func startSolo() {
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
        setupMatch(epoch: currentEpoch, seed: seed, roster: roster, localStartMs: MonotonicClock.nowMs() + 500)
    }

    public func startMultiplayerAsHost() {
        stopAllTasks()
        mode = .multiplayerHost
        currentEpoch = UInt64(Date().timeIntervalSince1970 * 1000) ^ UInt64.random(in: 1...UInt64.max)
        disconnectBanner = nil
        soloFinishScheduled = false
        p2pSession.markMatchPhase(true)
        bindMultiplayerCallbacks()

        let seed = UInt64.random(in: 1...UInt64.max)
        let hostStartMs = MonotonicClock.nowMs() + 650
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
            seed: seed,
            hostStartUptimeMs: hostStartMs,
            roster: roster
        )
        p2pSession.broadcast(.partyMatchStarted(payload: payload), reliable: true)
        setupMatch(epoch: currentEpoch, seed: seed, roster: roster, localStartMs: hostStartMs)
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
            let localStartMs = await self.p2pSession.clockSync.toLocalTimeMs(payload.hostStartUptimeMs)
            self.setupMatch(epoch: payload.epoch, seed: payload.seed, roster: payload.roster, localStartMs: localStartMs)
        }
    }

    public func leaveMatch() {
        stopAllTasks()
        Task { await arbiter.stop() }
        if mode == .multiplayerHost {
            p2pSession.broadcast(.returnToLobby(epoch: currentEpoch), reliable: true)
            p2pSession.markMatchPhase(false)
        }
    }

    // MARK: - Simulation Loop

    private func setupMatch(epoch: UInt64, seed: UInt64, roster: [PartyPlayerStanding], localStartMs: Int64) {
        self.engine = BooksquirmEngine(seed: seed, roster: roster)
        self.standings = roster
        self.localInputX = 0
        self.localInputY = 0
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

        let waitMs = max(0, localStartMs - MonotonicClock.nowMs())
        leadInTask?.cancel()
        leadInTask = Task { [weak self] in
            if waitMs > 0 {
                try? await Task.sleep(nanoseconds: UInt64(waitMs) * 1_000_000)
            }
            guard !Task.isCancelled, let self else { return }
            self.phase = .playing
            ArcadeFeedback.shared.playRoundStart()
            self.startSimLoop()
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

                let stepResult = self.engine.step(
                    dt: dt,
                    humanInputs: [self.localPlayerId: (self.localInputX, self.localInputY)]
                )

                if self.slamFlashOpacity > 0 {
                    self.slamFlashOpacity = max(0, self.slamFlashOpacity - dt * 2.8)
                }

                // Spawn crisp cartoon sprinting footstep puffs behind running characters
                if (now - self.lastDustAt) >= 0.095 {
                    self.lastDustAt = now
                    for p in self.engine.players where p.isAlive && hypot(p.vx, p.vy) > 0.16 {
                        self.footstepDust.append(BookFootstepDust(x: p.x, y: p.y, createdAt: now))
                    }
                    self.footstepDust.removeAll { now - $0.createdAt > 0.42 }
                }

                if stepResult.didSlamPage {
                    self.slamFlashOpacity = 0.55
                    self.lastSlamAtMonotonic = now
                    ArcadeFeedback.shared.playPageSlam()

                    if stepResult.survivedPlayerIds.contains(self.localPlayerId) {
                        ArcadeFeedback.shared.playFound()
                    }
                    if stepResult.eliminatedPlayerIds.contains(self.localPlayerId) {
                        self.shakeTrigger += 1
                        ArcadeFeedback.shared.playWrong()
                    }

                    // Update scores for all survivors
                    let epochCopy = self.currentEpoch
                    let currentPlayers = self.engine.players
                    if self.mode != .multiplayerClient {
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
                    }

                    for elimId in stepResult.eliminatedPlayerIds {
                        let p = self.engine.players.first(where: { $0.id == elimId })
                        self.reportElimination(
                            playerId: elimId,
                            survivedMs: p?.survivedMs ?? Int(self.engine.elapsedSeconds * 1000),
                            pagesSurvived: p?.pagesSurvived ?? 0
                        )
                    }

                    // In Solo mode, if the human player got squished while bots are still alive,
                    // let the dramatic pancake pose show for 0.65s and then wrap cleanly to the podium!
                    if self.mode == .soloWithBots && stepResult.eliminatedPlayerIds.contains(self.localPlayerId) && !self.soloFinishScheduled {
                        self.soloFinishScheduled = true
                        let finishEpoch = self.currentEpoch
                        Task { [weak self] in
                            try? await Task.sleep(nanoseconds: 650_000_000)
                            guard let self, finishEpoch == self.currentEpoch, case .playing = self.phase else { return }
                            _ = await self.arbiter.finishByTimeout(epoch: finishEpoch)
                        }
                    }
                }

                self.sendLocalTelemetry(force: stepResult.didSlamPage)
            }
        }
    }

    private func reportElimination(playerId: String, survivedMs: Int, pagesSurvived: Int) {
        if mode == .multiplayerClient {
            if playerId == localPlayerId {
                p2pSession.sendToHost(
                    .partyPlayerEliminated(epoch: currentEpoch, playerId: playerId, survivedMs: survivedMs, score: pagesSurvived),
                    reliable: true
                )
            }
            return
        }

        let epochCopy = currentEpoch
        // In solo mode, allow human to keep breaking Endless Pages records even after all 3 bots are squished!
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

    // MARK: - P2P Sync

    private func sendLocalTelemetry(force: Bool) {
        guard mode != .soloWithBots else { return }
        let now = MonotonicClock.nowSeconds()
        if !force && (now - lastTelemetryAt) < 0.045 { return }
        lastTelemetryAt = now

        guard let me = localPlayer else { return }
        let msg = WireMessage.partyTelemetry(
            telemetry: PartyPlayerTelemetry(
                epoch: currentEpoch,
                playerId: localPlayerId,
                x: me.x,
                y: me.y,
                aux1: me.facingRight ? 1.0 : 0.0,
                aux2: Double(engine.currentPage.pageNumber),
                score: me.pagesSurvived,
                isAlive: me.isAlive,
                triggerActionSeq: me.pagesSurvived
            )
        )
        if mode == .multiplayerHost {
            p2pSession.broadcast(msg, reliable: false)
        } else {
            p2pSession.sendToHost(msg, reliable: false)
        }
    }

    private func bindMultiplayerCallbacks() {
        p2pSession.onPartyTelemetryReceived = { [weak self] telemetry, senderId in
            guard let self, telemetry.epoch == self.currentEpoch, senderId != self.localPlayerId else { return }
            self.engine.syncRemotePlayer(
                playerId: senderId,
                x: telemetry.x,
                y: telemetry.y,
                facingRight: telemetry.aux1 >= 0.5,
                isAlive: telemetry.isAlive,
                pagesSurvived: telemetry.score
            )
            if self.mode == .multiplayerHost {
                self.p2pSession.broadcast(.partyTelemetry(telemetry: telemetry), reliable: false)
            }
        }
        p2pSession.onPartyPlayerEliminated = { [weak self] epoch, playerId, survivedMs, score in
            guard let self, epoch == self.currentEpoch, self.mode == .multiplayerHost else { return }
            self.reportElimination(playerId: playerId, survivedMs: survivedMs, pagesSurvived: score)
        }
        p2pSession.onPartyStandingsSync = { [weak self] epoch, synced in
            guard let self, epoch == self.currentEpoch else { return }
            self.standings = synced
        }
        p2pSession.onPartyMatchFinished = { [weak self] epoch, finalStandings in
            guard let self, epoch == self.currentEpoch else { return }
            self.finishMatch(finalStandings: finalStandings)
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
    }
}
