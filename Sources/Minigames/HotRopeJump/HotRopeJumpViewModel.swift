import Foundation
import SwiftUI

public enum PartyGameMode: Equatable, Sendable {
    case soloWithBots
    case multiplayerHost
    case multiplayerClient
}

public enum PartyGamePhase: Equatable, Sendable {
    case readyLeadIn
    case playing
    case finished
}

@MainActor
public final class HotRopeJumpViewModel: ObservableObject {
    @Published public private(set) var mode: PartyGameMode = .soloWithBots
    @Published public private(set) var phase: PartyGamePhase = .readyLeadIn
    @Published public private(set) var countdownNumber: Int = 3
    @Published public private(set) var showGoFlash: Bool = false
    @Published public private(set) var engine: HotRopeJumpEngine = HotRopeJumpEngine(seed: 1)
    @Published public private(set) var jumpers: [HotRopeJumperState] = []
    @Published public private(set) var standings: [PartyPlayerStanding] = []
    @Published public private(set) var elapsedSeconds: Double = 0.0
    @Published public private(set) var ropeSnapshot: RopeSnapshot = RopeSnapshot(
        angleRadians: 0, completedSwings: 0, isInFront: false, isStrikeZone: false, tempoLabel: "WARMUP"
    )
    @Published public private(set) var shakeTrigger: Int = 0
    @Published public private(set) var disconnectBanner: String?
    @Published public private(set) var soloBestJumps: Int

    public let localPlayerId: String
    public let p2pSession: P2PMultiplayerSession

    private let arbiter = PartySurvivalArbiter()
    private var currentEpoch: UInt64 = 0
    private var localStartSeconds: Double = 0.0
    private var bufferedJumpUntil: Double = 0.0
    private var localJumpSeq: Int = 0
    private var actionPacketSeq: UInt32 = 0
    private var hostSnapshotSeq: UInt32 = 0
    private var lastHostSnapshotAt: Double = 0.0
    private var lastReceivedSnapshotSeq: UInt32 = 0
    private var lastRemoteJumpSeqById: [String: Int] = [:]
    private var botRng = SplitMix64(seed: 1)

    private var simTask: Task<Void, Never>?
    private var leadInTask: Task<Void, Never>?
    private var goFlashTask: Task<Void, Never>?

    public init(p2pSession: P2PMultiplayerSession) {
        self.p2pSession = p2pSession
        self.localPlayerId = p2pSession.localPlayerId
        self.soloBestJumps = UserDefaults.standard.integer(forKey: "hotrope.soloBestJumps")
    }

    public var isHost: Bool { mode == .multiplayerHost }
    public var canRestart: Bool { mode == .soloWithBots || mode == .multiplayerHost }

    public var localJumper: HotRopeJumperState? {
        jumpers.first(where: { $0.id == localPlayerId })
    }

    // MARK: - Start Solo (You + 3 Mario Party AI Characters)

    public func startSolo(leadInMs: Int = 3_000) {
        stopAllTasks()
        mode = .soloWithBots
        currentEpoch &+= 1
        disconnectBanner = nil

        let seed = UInt64.random(in: 1...UInt64.max)
        let playerChar = p2pSession.localCharacter
        var roster: [PartyPlayerStanding] = [
            PartyPlayerStanding(
                playerId: localPlayerId,
                displayName: p2pSession.localDisplayName,
                character: playerChar,
                isBot: false
            )
        ]
        for (i, botChar) in playerChar.otherCharacters.enumerated() {
            roster.append(
                PartyPlayerStanding(
                    playerId: "bot-\(i)-\(botChar.rawValue)",
                    displayName: botChar.displayName,
                    character: botChar,
                    isBot: true
                )
            )
        }

        setupMatch(epoch: currentEpoch, seed: seed, roster: roster, localStartMs: MonotonicClock.nowMs() + Int64(leadInMs))
    }

    // MARK: - Start Multiplayer (Host)

    public func startMultiplayerAsHost(leadInMs: Int = 3_000, seed: UInt64? = nil) {
        stopAllTasks()
        mode = .multiplayerHost
        currentEpoch = UInt64(Date().timeIntervalSince1970 * 1000) ^ UInt64.random(in: 1...UInt64.max)
        disconnectBanner = nil
        p2pSession.markMatchPhase(true)
        bindMultiplayerCallbacks()

        let matchSeed = seed ?? UInt64.random(in: 1...UInt64.max)
        let hostStartMs = MonotonicClock.nowMs() + Int64(leadInMs)
        var roster: [PartyPlayerStanding] = p2pSession.players.map {
            PartyPlayerStanding(playerId: $0.id, displayName: $0.displayName, character: $0.character, isBot: false)
        }
        let usedChars = Set(roster.map(\.character))
        let unused = PlayableCharacter.allCases.filter { !usedChars.contains($0) }
        for (i, botChar) in unused.enumerated() where roster.count < 4 {
            roster.append(
                PartyPlayerStanding(
                    playerId: "bot-\(i)-\(botChar.rawValue)",
                    displayName: botChar.displayName,
                    character: botChar,
                    isBot: true
                )
            )
        }

        let payload = PartyMatchStartPayload(
            gameId: .hotRopeJump,
            epoch: currentEpoch,
            seed: matchSeed,
            hostStartUptimeMs: hostStartMs,
            leadInMs: leadInMs,
            roster: roster
        )
        p2pSession.broadcast(.partyMatchStarted(payload: payload), reliable: true)
        setupMatch(epoch: currentEpoch, seed: matchSeed, roster: roster, localStartMs: hostStartMs)
    }

    // MARK: - Attach Multiplayer (Client)

    public func attachAsMultiplayerClient(_ payload: PartyMatchStartPayload) {
        stopAllTasks()
        mode = .multiplayerClient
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

    // MARK: - 0ms Local Jump Input

    public func handleJumpTap() {
        guard case .playing = phase else { return }
        guard let idx = jumpers.firstIndex(where: { $0.id == localPlayerId }), jumpers[idx].isAlive else { return }

        if HotRopeJumpEngine.triggerJump(&jumpers[idx], now: elapsedSeconds) {
            localJumpSeq += 1
            ArcadeFeedback.shared.playJump()
            notifyJumpTriggered()
        } else {
            // 90ms jump buffer so rapid landings never eat a tap!
            bufferedJumpUntil = MonotonicClock.nowSeconds() + 0.09
        }
    }

    private func notifyJumpTriggered() {
        if mode == .multiplayerClient {
            actionPacketSeq &+= 1
            let payload = HotRopeJumpActionPayload(
                epoch: currentEpoch,
                seq: actionPacketSeq,
                playerId: localPlayerId,
                jumpSeq: localJumpSeq,
                elapsedSeconds: elapsedSeconds
            )
            p2pSession.sendToHost(.hotRopeJumpAction(payload: payload), reliable: true)
        } else if mode == .multiplayerHost {
            broadcastHostWorldSnapshot(force: true)
        }
    }

    // MARK: - Setup & Simulation Loop

    private func setupMatch(
        epoch: UInt64,
        seed: UInt64,
        roster: [PartyPlayerStanding],
        localStartMs: Int64
    ) {
        self.engine = HotRopeJumpEngine(seed: seed)
        self.botRng = SplitMix64(seed: SplitMix64.deriveSeed(base: seed, salt: 0xB075))
        self.standings = roster
        self.elapsedSeconds = 0
        self.ropeSnapshot = engine.ropeState(at: 0)
        self.bufferedJumpUntil = 0
        self.localJumpSeq = 0
        self.actionPacketSeq = 0
        self.hostSnapshotSeq = 0
        self.lastHostSnapshotAt = 0
        self.lastReceivedSnapshotSeq = 0
        self.lastRemoteJumpSeqById.removeAll()
        self.localStartSeconds = Double(localStartMs) / 1000.0
        self.phase = .readyLeadIn

        let count = max(1, roster.count)
        self.jumpers = roster.enumerated().map { idx, entry in
            let frac = count > 1 ? Double(idx) / Double(count - 1) : 0.5
            let slotX = 0.22 + frac * 0.56
            let skill = botRng.nextInt(in: 7...26)
            return HotRopeJumperState(
                id: entry.playerId,
                displayName: entry.displayName,
                character: entry.character,
                isBot: entry.isBot,
                slotX: slotX,
                botSkillSwings: skill
            )
        }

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
            self.localStartSeconds = MonotonicClock.nowSeconds()
            self.phase = .playing
            self.triggerGoFlash()
            ArcadeFeedback.shared.playRoundStart()
            if self.mode == .multiplayerHost {
                self.broadcastHostWorldSnapshot(force: true)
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

                let elapsed = max(0.0, now - self.localStartSeconds)
                self.elapsedSeconds = elapsed
                let rope = self.engine.ropeState(at: elapsed)
                self.ropeSnapshot = rope

                let hadNotableEvent = self.stepAllJumpers(dt: dt, now: now, elapsed: elapsed, rope: rope)
                if self.mode == .multiplayerHost {
                    self.broadcastHostWorldSnapshot(force: hadNotableEvent)
                }
            }
        }
    }

    @discardableResult
    private func stepAllJumpers(dt: Double, now: Double, elapsed: Double, rope: RopeSnapshot) -> Bool {
        let elapsedMs = Int((elapsed * 1000.0).rounded())
        let isAuthoritativeForBots = (mode == .soloWithBots || mode == .multiplayerHost)
        var hadNotableEvent = false

        for i in jumpers.indices {
            HotRopeJumpEngine.stepJumperPhysics(&jumpers[i], dt: dt, now: elapsed)

            // Execute buffered local jump immediately on landing
            if jumpers[i].id == localPlayerId && jumpers[i].isAlive && jumpers[i].height <= 0.005 && now <= bufferedJumpUntil {
                bufferedJumpUntil = 0
                if HotRopeJumpEngine.triggerJump(&jumpers[i], now: elapsed) {
                    localJumpSeq += 1
                    ArcadeFeedback.shared.playJump()
                    notifyJumpTriggered()
                    hadNotableEvent = true
                }
            }

            // Authoritative AI bot jumping (Host / Solo only; Clients receive live bot jumps via HotRopeWorldSnapshot!)
            if jumpers[i].isBot && jumpers[i].isAlive && isAuthoritativeForBots {
                if rope.angleRadians >= 2.25 && rope.angleRadians <= 2.68 && jumpers[i].height <= 0.005 {
                    let overSkill = max(0, rope.completedSwings - jumpers[i].botSkillSwings)
                    let failChance = overSkill > 0 ? min(0.45, 0.08 + Double(overSkill) * 0.07) : 0.015
                    if !botRng.nextBool(probability: failChance) {
                        if HotRopeJumpEngine.triggerJump(&jumpers[i], now: elapsed) {
                            hadNotableEvent = true
                        }
                    }
                }
            }

            // Check rope collision for locally-authoritative jumpers (local human + Host's AI bots)
            let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")
            let locallyAuthoritative = (jumpers[i].id == localPlayerId) || (jumpers[i].isBot && isAuthoritativeForBots)
            if !isUITestQuiesce && locallyAuthoritative && jumpers[i].isAlive {
                if HotRopeJumpEngine.isSinged(jumper: jumpers[i], rope: rope) {
                    jumpers[i].isAlive = false
                    jumpers[i].survivedMs = elapsedMs
                    jumpers[i].singedAtSeconds = elapsed
                    hadNotableEvent = true

                    if jumpers[i].id == localPlayerId {
                        shakeTrigger += 1
                        ArcadeFeedback.shared.playWrong()
                    }
                    reportElimination(playerId: jumpers[i].id, survivedMs: elapsedMs, jumps: jumpers[i].jumpsCleared)
                } else if rope.completedSwings > jumpers[i].lastClearedSwing && rope.completedSwings > 0 {
                    jumpers[i].lastClearedSwing = rope.completedSwings
                    jumpers[i].jumpsCleared = rope.completedSwings
                    jumpers[i].survivedMs = elapsedMs
                    if jumpers[i].id == localPlayerId {
                        ArcadeFeedback.shared.playTick()
                    }
                }
            } else if mode == .multiplayerHost && !jumpers[i].isBot && jumpers[i].isAlive {
                // Keep remote human players' cleared swings fresh on Host while alive
                if rope.completedSwings > jumpers[i].lastClearedSwing && rope.completedSwings > 0 {
                    jumpers[i].lastClearedSwing = rope.completedSwings
                    jumpers[i].jumpsCleared = rope.completedSwings
                    jumpers[i].survivedMs = elapsedMs
                }
            }
        }
        return hadNotableEvent
    }

    private func reportElimination(playerId: String, survivedMs: Int, jumps: Int) {
        if mode == .multiplayerClient {
            if playerId == localPlayerId {
                p2pSession.sendToHost(
                    .partyPlayerEliminated(epoch: currentEpoch, playerId: playerId, survivedMs: survivedMs, score: jumps),
                    reliable: true
                )
            }
            return
        }

        let finishWhenOneLeft = (mode == .multiplayerHost)
        let epochCopy = currentEpoch
        Task { [weak self] in
            guard let self else { return }
            let (updated, didFinish) = await self.arbiter.reportElimination(
                epoch: epochCopy,
                playerId: playerId,
                survivedMs: survivedMs,
                score: jumps,
                finishWhenOneLeft: finishWhenOneLeft
            )
            self.standings = updated
            if self.mode == .soloWithBots && playerId == self.localPlayerId && !didFinish {
                // Let the comedic Mario Party singed spin-tumble & soot smoke play for 0.65s before podium!
                try? await Task.sleep(nanoseconds: 650_000_000)
                guard epochCopy == self.currentEpoch, case .playing = self.phase else { return }
                for j in self.jumpers where j.isAlive {
                    _ = await self.arbiter.updateScore(
                        epoch: epochCopy,
                        playerId: j.id,
                        score: j.jumpsCleared,
                        survivedMs: survivedMs + 50
                    )
                }
                _ = await self.arbiter.finishByTimeout(epoch: epochCopy)
            } else if self.mode == .multiplayerHost && !didFinish {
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

        if let me = jumpers.first(where: { $0.id == localPlayerId }), me.jumpsCleared > soloBestJumps {
            soloBestJumps = me.jumpsCleared
            UserDefaults.standard.set(soloBestJumps, forKey: "hotrope.soloBestJumps")
        }

        if finalStandings.first?.playerId == localPlayerId {
            ArcadeFeedback.shared.playVictory()
        } else {
            ArcadeFeedback.shared.playRoundStart()
        }
    }

    // MARK: - Host-Authoritative World Snapshot Sync (Syncs Host, Clients, AND AI Bots!)

    private func broadcastHostWorldSnapshot(force: Bool) {
        guard mode == .multiplayerHost else { return }
        let now = MonotonicClock.nowSeconds()
        if !force && (now - lastHostSnapshotAt) < 0.040 { return }
        lastHostSnapshotAt = now
        hostSnapshotSeq &+= 1

        let snapshot = HotRopeWorldSnapshot(
            epoch: currentEpoch,
            seq: hostSnapshotSeq,
            elapsedSeconds: elapsedSeconds,
            jumpers: jumpers.map { j in
                HotRopeJumperSnapshot(
                    id: j.id,
                    height: j.height,
                    velocityY: j.velocityY,
                    isAlive: j.isAlive,
                    jumpsCleared: j.jumpsCleared,
                    survivedMs: j.survivedMs,
                    singedAtSeconds: j.singedAtSeconds,
                    lastJumpAtSeconds: j.lastJumpAtSeconds,
                    lastLandAtSeconds: j.lastLandAtSeconds
                )
            }
        )
        p2pSession.broadcast(.hotRopeWorldSnapshot(snapshot: snapshot), reliable: true)
    }

    private func bindMultiplayerCallbacks() {
        p2pSession.onHotRopeJumpActionReceived = { [weak self] payload, senderId in
            guard let self,
                  self.mode == .multiplayerHost,
                  payload.epoch == self.currentEpoch,
                  senderId != self.localPlayerId else { return }
            let lastSeq = self.lastRemoteJumpSeqById[senderId] ?? 0
            guard payload.jumpSeq > lastSeq else { return }
            self.lastRemoteJumpSeqById[senderId] = payload.jumpSeq

            if let idx = self.jumpers.firstIndex(where: { $0.id == senderId }), self.jumpers[idx].isAlive {
                self.jumpers[idx].velocityY = HotRopeJumpEngine.jumpImpulse
                self.jumpers[idx].height = max(0.006, self.jumpers[idx].height)
                self.jumpers[idx].lastJumpAtSeconds = self.elapsedSeconds
                self.broadcastHostWorldSnapshot(force: true)
            }
        }

        p2pSession.onHotRopeWorldSnapshot = { [weak self] snapshot in
            guard let self,
                  self.mode == .multiplayerClient,
                  snapshot.epoch == self.currentEpoch,
                  snapshot.seq > self.lastReceivedSnapshotSeq else { return }
            self.lastReceivedSnapshotSeq = snapshot.seq

            // Keep rope clock tightly aligned to Host without visual jitter
            let nowSec = MonotonicClock.nowSeconds()
            let localElapsed = max(0.0, nowSec - self.localStartSeconds)
            if abs(snapshot.elapsedSeconds - localElapsed) > 0.12 {
                self.localStartSeconds = nowSec - snapshot.elapsedSeconds
                self.elapsedSeconds = snapshot.elapsedSeconds
                self.ropeSnapshot = self.engine.ropeState(at: snapshot.elapsedSeconds)
            }

            // Sync EVERY non-local jumper (Host, other human Clients, AND all AI bots!)
            for js in snapshot.jumpers where js.id != self.localPlayerId {
                guard let idx = self.jumpers.firstIndex(where: { $0.id == js.id }) else { continue }
                self.jumpers[idx].height = js.height
                self.jumpers[idx].velocityY = js.velocityY
                self.jumpers[idx].isAlive = js.isAlive
                self.jumpers[idx].jumpsCleared = max(self.jumpers[idx].jumpsCleared, js.jumpsCleared)
                self.jumpers[idx].survivedMs = max(self.jumpers[idx].survivedMs, js.survivedMs)
                self.jumpers[idx].singedAtSeconds = js.singedAtSeconds
                self.jumpers[idx].lastJumpAtSeconds = js.lastJumpAtSeconds
                self.jumpers[idx].lastLandAtSeconds = js.lastLandAtSeconds
            }
        }

        p2pSession.onPartyPlayerEliminated = { [weak self] epoch, playerId, survivedMs, score in
            guard let self, epoch == self.currentEpoch, self.mode == .multiplayerHost else { return }
            if let idx = self.jumpers.firstIndex(where: { $0.id == playerId }) {
                self.jumpers[idx].isAlive = false
                self.jumpers[idx].singedAtSeconds = Double(survivedMs) / 1000.0
                self.jumpers[idx].jumpsCleared = max(self.jumpers[idx].jumpsCleared, score)
            }
            self.broadcastHostWorldSnapshot(force: true)
            self.reportElimination(playerId: playerId, survivedMs: survivedMs, jumps: score)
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
            if let idx = self.jumpers.firstIndex(where: { $0.id == playerId }) {
                self.jumpers[idx].isAlive = false
            }
            self.broadcastHostWorldSnapshot(force: true)
            self.reportElimination(playerId: playerId, survivedMs: Int(self.elapsedSeconds * 1000), jumps: 0)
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
