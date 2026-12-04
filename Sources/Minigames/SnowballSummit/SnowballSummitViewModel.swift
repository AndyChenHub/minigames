import Foundation
import SwiftUI

@MainActor
public final class SnowballSummitViewModel: ObservableObject {
    @Published public private(set) var mode: PartyGameMode = .soloWithBots
    @Published public private(set) var phase: PartyGamePhase = .playing
    @Published public private(set) var engine: SnowballSummitEngine = SnowballSummitEngine(seed: 1, roster: [])
    @Published public private(set) var standings: [PartyPlayerStanding] = []
    @Published public private(set) var remainingSeconds: Double = SnowballSummitEngine.matchDurationSeconds
    @Published public private(set) var snowBursts: [SnowBurstEffect] = []
    @Published public private(set) var snowTracks: [SnowTrackPoint] = []
    @Published public private(set) var koCallouts: [SnowKOCallout] = []
    @Published public private(set) var shakeTrigger: Int = 0
    @Published public private(set) var disconnectBanner: String?
    @Published public private(set) var soloWins: Int

    public let localPlayerId: String
    public let p2pSession: P2PMultiplayerSession

    private let arbiter = PartySurvivalArbiter()
    private var currentEpoch: UInt64 = 0
    private var localStartSeconds: Double = 0.0
    private var localInputX: Double = 0
    private var localInputY: Double = 0
    private var pendingLaunch: Bool = false
    private var localLaunchSeq: Int = 0
    private var lastTelemetryAt: Double = 0
    private var lastTrackSampleAt: Double = 0

    private var simTask: Task<Void, Never>?
    private var leadInTask: Task<Void, Never>?

    public init(p2pSession: P2PMultiplayerSession) {
        self.p2pSession = p2pSession
        self.localPlayerId = p2pSession.localPlayerId
        self.soloWins = UserDefaults.standard.integer(forKey: "snowball.soloWins")
    }

    public var isHost: Bool { mode == .multiplayerHost }
    public var canRestart: Bool { mode == .soloWithBots || mode == .multiplayerHost }

    public var localPlayer: SnowballPlayerState? {
        engine.players.first(where: { $0.id == localPlayerId })
    }

    public var canThrowSnowball: Bool {
        guard case .playing = phase, let me = localPlayer, me.isAlive else { return false }
        return me.snowballRadius >= SnowballSummitEngine.minLaunchRadius
    }

    public var snowballChargeFraction: Double {
        guard let me = localPlayer else { return 0 }
        let span = SnowballSummitEngine.maxSnowballRadius - SnowballSummitEngine.minSnowballRadius
        return max(0, min(1, (me.snowballRadius - SnowballSummitEngine.minSnowballRadius) / max(0.01, span)))
    }

    // MARK: - Controls

    public func setMoveInput(dx: Double, dy: Double) {
        localInputX = dx
        localInputY = dy
    }

    public func requestThrowSnowball() {
        guard case .playing = phase else { return }
        pendingLaunch = true
    }

    // MARK: - Start Solo & Multiplayer

    public func startSolo() {
        stopAllTasks()
        mode = .soloWithBots
        currentEpoch &+= 1
        disconnectBanner = nil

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
            gameId: .snowballSummit,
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
        self.engine = SnowballSummitEngine(seed: seed, roster: roster)
        self.standings = roster
        self.remainingSeconds = SnowballSummitEngine.matchDurationSeconds
        self.snowBursts.removeAll()
        self.snowTracks.removeAll()
        self.koCallouts.removeAll()
        self.localInputX = 0
        self.localInputY = 0
        self.pendingLaunch = false
        self.localLaunchSeq = 0
        self.localStartSeconds = Double(localStartMs) / 1000.0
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

                let wantLaunch = self.pendingLaunch
                self.pendingLaunch = false
                let stepResult = self.engine.step(
                    dt: dt,
                    humanInputs: [self.localPlayerId: (self.localInputX, self.localInputY, wantLaunch)]
                )

                if stepResult.launchedOwners.contains(self.localPlayerId) {
                    self.localLaunchSeq += 1
                    ArcadeFeedback.shared.playSnowballThrow()
                    self.sendLocalTelemetry(force: true)
                }

                for (ix, iy, ir) in stepResult.impactPoints {
                    self.snowBursts.append(SnowBurstEffect(x: ix, y: iy, radius: ir, createdAt: now))
                }
                self.snowBursts.removeAll { now - $0.createdAt > 0.55 }

                // Leave crisp rolling snow tracks behind moving brawlers
                if (now - self.lastTrackSampleAt) >= 0.085 {
                    self.lastTrackSampleAt = now
                    for p in self.engine.players where p.isAlive && hypot(p.vx, p.vy) > 0.14 {
                        self.snowTracks.append(SnowTrackPoint(x: p.x, y: p.y, radius: p.snowballRadius * 0.55, createdAt: now))
                    }
                    self.snowTracks.removeAll { now - $0.createdAt > 1.6 }
                    if self.snowTracks.count > 72 {
                        self.snowTracks.removeFirst(self.snowTracks.count - 72)
                    }
                }

                for elimId in stepResult.eliminatedPlayerIds {
                    if elimId == self.localPlayerId {
                        self.shakeTrigger += 1
                        ArcadeFeedback.shared.playWrong()
                    } else {
                        ArcadeFeedback.shared.playFound()
                    }
                    let playerState = self.engine.players.first(where: { $0.id == elimId })
                    if let ps = playerState {
                        self.koCallouts.append(SnowKOCallout(x: ps.x, y: ps.y, text: "\(ps.character.displayName.uppercased()) KO!", createdAt: now))
                    }
                    self.reportElimination(
                        playerId: elimId,
                        survivedMs: playerState?.survivedMs ?? Int(self.engine.elapsedSeconds * 1000),
                        koScore: playerState?.knockouts ?? 0
                    )
                }
                self.koCallouts.removeAll { now - $0.createdAt > 1.1 }

                self.remainingSeconds = max(0, SnowballSummitEngine.matchDurationSeconds - self.engine.elapsedSeconds)
                if self.remainingSeconds <= 0.001 {
                    if self.mode == .soloWithBots || self.mode == .multiplayerHost {
                        let epochCopy = self.currentEpoch
                        Task { [weak self] in
                            guard let self else { return }
                            for p in self.engine.players {
                                _ = await self.arbiter.updateScore(
                                    epoch: epochCopy,
                                    playerId: p.id,
                                    score: p.knockouts,
                                    survivedMs: p.survivedMs
                                )
                            }
                            _ = await self.arbiter.finishByTimeout(epoch: epochCopy)
                        }
                    }
                    return
                }

                self.sendLocalTelemetry(force: false)
            }
        }
    }

    private func reportElimination(playerId: String, survivedMs: Int, koScore: Int) {
        if mode == .multiplayerClient {
            if playerId == localPlayerId {
                p2pSession.sendToHost(
                    .partyPlayerEliminated(epoch: currentEpoch, playerId: playerId, survivedMs: survivedMs, score: koScore),
                    reliable: true
                )
            }
            return
        }

        let epochCopy = currentEpoch
        Task { [weak self] in
            guard let self else { return }
            for p in self.engine.players {
                _ = await self.arbiter.updateScore(epoch: epochCopy, playerId: p.id, score: p.knockouts, survivedMs: p.survivedMs)
            }
            let (updated, didFinish) = await self.arbiter.reportElimination(
                epoch: epochCopy,
                playerId: playerId,
                survivedMs: survivedMs,
                score: koScore,
                finishWhenOneLeft: true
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
        if finalStandings.first?.playerId == localPlayerId {
            soloWins += 1
            UserDefaults.standard.set(soloWins, forKey: "snowball.soloWins")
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
                aux1: me.snowballRadius,
                aux2: me.facingAngle,
                score: me.knockouts,
                isAlive: me.isAlive,
                triggerActionSeq: localLaunchSeq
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
                snowballRadius: telemetry.aux1,
                facingAngle: telemetry.aux2,
                isAlive: telemetry.isAlive,
                actionSeq: telemetry.triggerActionSeq
            )
            if self.mode == .multiplayerHost {
                self.p2pSession.broadcast(.partyTelemetry(telemetry: telemetry), reliable: false)
            }
        }
        p2pSession.onPartyPlayerEliminated = { [weak self] epoch, playerId, survivedMs, score in
            guard let self, epoch == self.currentEpoch, self.mode == .multiplayerHost else { return }
            self.reportElimination(playerId: playerId, survivedMs: survivedMs, koScore: score)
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
