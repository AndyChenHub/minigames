import Foundation
import SwiftUI

@MainActor
public final class SnowballSummitViewModel: ObservableObject {
    @Published public private(set) var mode: PartyGameMode = .soloWithBots
    @Published public private(set) var phase: PartyGamePhase = .readyLeadIn
    @Published public private(set) var countdownNumber: Int = 3
    @Published public private(set) var showGoFlash: Bool = false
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
    private var pendingBoost: Bool = false

    // Host-authoritative multiplayer sync state
    private var localBoostSeq: Int = 0
    private var inputPacketSeq: UInt32 = 0
    private var lastSentInputX: Double = 0
    private var lastSentInputY: Double = 0
    private var lastInputSentAt: Double = 0

    private var remoteInputs: [String: (seq: UInt32, dx: Double, dy: Double, boostSeq: Int)] = [:]
    private var processedRemoteBoostSeq: [String: Int] = [:]
    private var hostSnapshotSeq: UInt32 = 0
    private var lastHostSnapshotAt: Double = 0
    private var pendingBroadcastBoostOwners: [String] = []
    private var pendingBroadcastImpacts: [(Double, Double, Double)] = []
    private var pendingBroadcastEliminations: [String] = []

    private var lastReceivedSnapshotSeq: UInt32 = 0
    private var lastTrackSampleAt: Double = 0

    private var simTask: Task<Void, Never>?
    private var leadInTask: Task<Void, Never>?
    private var goFlashTask: Task<Void, Never>?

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

    public var canBumpBoost: Bool {
        guard case .playing = phase, let me = localPlayer, me.isAlive else { return false }
        return me.boostCooldown <= 0.02 && me.stunRemaining <= 0.01
    }

    public var boostChargeFraction: Double {
        guard let me = localPlayer else { return 1.0 }
        let cd = SnowballSummitEngine.boostCooldownSeconds
        return max(0, min(1, 1.0 - (me.boostCooldown / max(0.01, cd))))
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

    public func requestBumpBoost() {
        guard case .playing = phase else { return }
        if mode == .multiplayerClient {
            guard canBumpBoost else { return }
            localBoostSeq += 1
            ArcadeFeedback.shared.playSnowballThrow()
            sendClientInputToHost(force: true)
        } else {
            pendingBoost = true
        }
    }

    // MARK: - Start Solo & Multiplayer (Synchronized 3-Second Countdown!)

    public func startSolo(leadInMs: Int = 3_000) {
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
        setupMatch(epoch: currentEpoch, seed: seed, roster: roster, localStartMs: MonotonicClock.nowMs() + Int64(leadInMs))
    }

    public func startMultiplayerAsHost(leadInMs: Int = 3_000, seed: UInt64? = nil) {
        stopAllTasks()
        mode = .multiplayerHost
        currentEpoch = UInt64(Date().timeIntervalSince1970 * 1000) ^ UInt64.random(in: 1...UInt64.max)
        disconnectBanner = nil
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
            gameId: .snowballSummit,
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
        phase = .readyLeadIn
        currentEpoch = payload.epoch
        disconnectBanner = nil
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

    // MARK: - Simulation & Synchronized 3-2-1-GO Countdown

    private func setupMatch(epoch: UInt64, seed: UInt64, roster: [PartyPlayerStanding], localStartMs: Int64) {
        self.engine = SnowballSummitEngine(seed: seed, roster: roster)
        self.standings = roster
        self.remainingSeconds = SnowballSummitEngine.matchDurationSeconds
        self.snowBursts.removeAll()
        self.snowTracks.removeAll()
        self.koCallouts.removeAll()
        self.localInputX = 0
        self.localInputY = 0
        self.pendingBoost = false
        self.localBoostSeq = 0
        self.inputPacketSeq = 0
        self.lastSentInputX = 0
        self.lastSentInputY = 0
        self.lastInputSentAt = 0
        self.remoteInputs.removeAll()
        self.processedRemoteBoostSeq.removeAll()
        self.hostSnapshotSeq = 0
        self.lastHostSnapshotAt = 0
        self.pendingBroadcastBoostOwners.removeAll()
        self.pendingBroadcastImpacts.removeAll()
        self.pendingBroadcastEliminations.removeAll()
        self.lastReceivedSnapshotSeq = 0
        self.lastTrackSampleAt = 0
        self.localStartSeconds = Double(localStartMs) / 1000.0
        self.showGoFlash = false
        self.phase = .readyLeadIn

        let initialWaitMs = max(0, min(4_500, localStartMs - MonotonicClock.nowMs()))
        self.countdownNumber = max(1, min(3, Int(ceil(Double(initialWaitMs) / 1000.0))))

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
                self.broadcastAuthoritativeSnapshot(force: true)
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

                if self.mode == .multiplayerClient {
                    self.stepClientVisuals(dt: dt, now: now)
                } else {
                    self.stepAuthoritativeHostOrSolo(dt: dt, now: now)
                }
            }
        }
    }

    private func stepAuthoritativeHostOrSolo(dt: Double, now: Double) {
        let wantBoost = pendingBoost
        pendingBoost = false

        var humanInputs: [String: (dx: Double, dy: Double, wantLaunch: Bool)] = [
            localPlayerId: (localInputX, localInputY, wantBoost)
        ]

        if mode == .multiplayerHost {
            for (playerId, input) in remoteInputs {
                let lastDone = processedRemoteBoostSeq[playerId] ?? 0
                let remoteWantsBoost = input.boostSeq > lastDone
                if remoteWantsBoost {
                    processedRemoteBoostSeq[playerId] = input.boostSeq
                }
                humanInputs[playerId] = (input.dx, input.dy, remoteWantsBoost)
            }
        }

        let stepResult = engine.step(dt: dt, humanInputs: humanInputs)

        if stepResult.launchedOwners.contains(localPlayerId) {
            ArcadeFeedback.shared.playSnowballThrow()
        }

        if !stepResult.impactPoints.isEmpty {
            ArcadeFeedback.shared.playWoodChop()
            for (ix, iy, ir) in stepResult.impactPoints {
                snowBursts.append(SnowBurstEffect(x: ix, y: iy, radius: ir, createdAt: now))
            }
        }
        snowBursts.removeAll { now - $0.createdAt > 0.55 }

        sampleSnowTracks(now: now)

        for elimId in stepResult.eliminatedPlayerIds {
            handleEliminationVisualAndArbiter(elimId: elimId, now: now)
        }
        koCallouts.removeAll { now - $0.createdAt > 1.1 }

        remainingSeconds = max(0, SnowballSummitEngine.matchDurationSeconds - engine.elapsedSeconds)

        if mode == .multiplayerHost {
            pendingBroadcastBoostOwners.append(contentsOf: stepResult.launchedOwners)
            pendingBroadcastImpacts.append(contentsOf: stepResult.impactPoints)
            pendingBroadcastEliminations.append(contentsOf: stepResult.eliminatedPlayerIds)
            let hasCriticalEvent = !pendingBroadcastBoostOwners.isEmpty
                || !pendingBroadcastImpacts.isEmpty
                || !pendingBroadcastEliminations.isEmpty
            broadcastAuthoritativeSnapshot(force: hasCriticalEvent)
        }

        if remainingSeconds <= 0.001 {
            let epochCopy = currentEpoch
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
    }

    private func stepClientVisuals(dt: Double, now: Double) {
        engine.extrapolateClientVisuals(
            dt: dt,
            localPlayerId: localPlayerId,
            localInput: (localInputX, localInputY)
        )
        snowBursts.removeAll { now - $0.createdAt > 0.55 }
        koCallouts.removeAll { now - $0.createdAt > 1.1 }
        sampleSnowTracks(now: now)
        remainingSeconds = max(0, SnowballSummitEngine.matchDurationSeconds - engine.elapsedSeconds)
        sendClientInputToHost(force: false)
    }

    private func sampleSnowTracks(now: Double) {
        guard (now - lastTrackSampleAt) >= 0.085 else { return }
        lastTrackSampleAt = now
        for p in engine.players where p.isAlive && hypot(p.vx, p.vy) > 0.14 {
            snowTracks.append(SnowTrackPoint(x: p.x, y: p.y, radius: p.snowballRadius * 0.50, createdAt: now))
        }
        snowTracks.removeAll { now - $0.createdAt > 1.6 }
        if snowTracks.count > 72 {
            snowTracks.removeFirst(snowTracks.count - 72)
        }
    }

    private func handleEliminationVisualAndArbiter(elimId: String, now: Double) {
        if elimId == localPlayerId {
            shakeTrigger += 1
            ArcadeFeedback.shared.playWrong()
        } else {
            ArcadeFeedback.shared.playFound()
        }
        let playerState = engine.players.first(where: { $0.id == elimId })
        if let ps = playerState {
            koCallouts.append(SnowKOCallout(x: ps.x, y: ps.y, text: "\(ps.character.displayName.uppercased()) KO!", createdAt: now))
        }
        reportElimination(
            playerId: elimId,
            survivedMs: playerState?.survivedMs ?? Int(engine.elapsedSeconds * 1000),
            koScore: playerState?.knockouts ?? 0
        )
    }

    private func reportElimination(playerId: String, survivedMs: Int, koScore: Int) {
        guard mode != .multiplayerClient else { return }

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

    // MARK: - Host-Authoritative P2P Sync

    private func sendClientInputToHost(force: Bool) {
        guard mode == .multiplayerClient else { return }
        let now = MonotonicClock.nowSeconds()
        if !force && (now - lastInputSentAt) < 0.033 { return }
        lastInputSentAt = now
        lastSentInputX = localInputX
        lastSentInputY = localInputY
        inputPacketSeq &+= 1

        let payload = SnowballInputPayload(
            epoch: currentEpoch,
            seq: inputPacketSeq,
            playerId: localPlayerId,
            dx: localInputX,
            dy: localInputY,
            throwSeq: localBoostSeq
        )
        p2pSession.sendToHost(.snowballInput(payload: payload), reliable: true)
    }

    private func broadcastAuthoritativeSnapshot(force: Bool) {
        guard mode == .multiplayerHost else { return }
        let now = MonotonicClock.nowSeconds()
        if !force && (now - lastHostSnapshotAt) < 0.033 { return }
        lastHostSnapshotAt = now
        hostSnapshotSeq &+= 1

        let snapshot = engine.makeWorldSnapshot(
            epoch: currentEpoch,
            seq: hostSnapshotSeq,
            launchedOwners: pendingBroadcastBoostOwners,
            impacts: pendingBroadcastImpacts,
            eliminatedIds: pendingBroadcastEliminations
        )
        pendingBroadcastBoostOwners.removeAll()
        pendingBroadcastImpacts.removeAll()
        pendingBroadcastEliminations.removeAll()

        p2pSession.broadcast(.snowballWorldSnapshot(snapshot: snapshot), reliable: true)
    }

    private func bindMultiplayerCallbacks() {
        p2pSession.onSnowballInputReceived = { [weak self] payload, senderId in
            guard let self,
                  self.mode == .multiplayerHost,
                  payload.epoch == self.currentEpoch,
                  senderId != self.localPlayerId else { return }
            if let existing = self.remoteInputs[senderId], payload.seq <= existing.seq {
                return
            }
            let clampedDX = max(-1.0, min(1.0, payload.dx))
            let clampedDY = max(-1.0, min(1.0, payload.dy))
            self.remoteInputs[senderId] = (payload.seq, clampedDX, clampedDY, payload.throwSeq)
        }

        p2pSession.onSnowballWorldSnapshot = { [weak self] snapshot in
            guard let self,
                  self.mode == .multiplayerClient,
                  snapshot.epoch == self.currentEpoch,
                  snapshot.seq > self.lastReceivedSnapshotSeq else { return }
            self.lastReceivedSnapshotSeq = snapshot.seq
            let now = MonotonicClock.nowSeconds()

            self.engine.applyAuthoritativeSnapshot(snapshot, localPlayerId: self.localPlayerId)
            self.remainingSeconds = max(0, SnowballSummitEngine.matchDurationSeconds - snapshot.elapsedSeconds)

            for ownerId in snapshot.launchedOwners where ownerId != self.localPlayerId {
                ArcadeFeedback.shared.playSnowballThrow()
            }
            if !snapshot.recentImpacts.isEmpty {
                ArcadeFeedback.shared.playWoodChop()
                for impact in snapshot.recentImpacts {
                    self.snowBursts.append(SnowBurstEffect(x: impact.x, y: impact.y, radius: impact.radius, createdAt: now))
                }
            }
            for elimId in snapshot.newlyEliminatedIds {
                if elimId == self.localPlayerId {
                    self.shakeTrigger += 1
                    ArcadeFeedback.shared.playWrong()
                } else {
                    ArcadeFeedback.shared.playFound()
                }
                if let ps = self.engine.players.first(where: { $0.id == elimId }) {
                    self.koCallouts.append(SnowKOCallout(x: ps.x, y: ps.y, text: "\(ps.character.displayName.uppercased()) KO!", createdAt: now))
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
            self.reportElimination(playerId: playerId, survivedMs: Int(self.engine.elapsedSeconds * 1000), koScore: 0)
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
