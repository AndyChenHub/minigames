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
    @Published public private(set) var phase: PartyGamePhase = .playing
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
    private var lastTelemetrySentAt: Double = 0.0
    private var botRng = SplitMix64(seed: 1)

    private var simTask: Task<Void, Never>?
    private var leadInTask: Task<Void, Never>?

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

    public func startSolo() {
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

        setupMatch(epoch: currentEpoch, seed: seed, roster: roster, localStartMs: MonotonicClock.nowMs() + 500)
    }

    // MARK: - Start Multiplayer (Host)

    public func startMultiplayerAsHost() {
        stopAllTasks()
        mode = .multiplayerHost
        currentEpoch = UInt64(Date().timeIntervalSince1970 * 1000) ^ UInt64.random(in: 1...UInt64.max)
        disconnectBanner = nil
        p2pSession.markMatchPhase(true)
        bindMultiplayerCallbacks()

        let seed = UInt64.random(in: 1...UInt64.max)
        let hostStartMs = MonotonicClock.nowMs() + 650
        var roster: [PartyPlayerStanding] = p2pSession.players.map {
            PartyPlayerStanding(playerId: $0.id, displayName: $0.displayName, character: $0.character, isBot: false)
        }
        // Fill remaining seats up to 4 with unused Mario/Luigi/Peach/Yoshi AI bots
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
            seed: seed,
            hostStartUptimeMs: hostStartMs,
            roster: roster
        )
        p2pSession.broadcast(.partyMatchStarted(payload: payload), reliable: true)
        setupMatch(epoch: currentEpoch, seed: seed, roster: roster, localStartMs: hostStartMs)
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

    // MARK: - 0ms Local Jump Input

    public func handleJumpTap() {
        guard case .playing = phase else { return }
        guard let idx = jumpers.firstIndex(where: { $0.id == localPlayerId }), jumpers[idx].isAlive else { return }

        if HotRopeJumpEngine.triggerJump(&jumpers[idx], now: elapsedSeconds) {
            localJumpSeq += 1
            ArcadeFeedback.shared.playJump()
            sendLocalTelemetryIfNeeded(force: true)
        } else {
            // 90ms jump buffer so rapid landings never eat a tap!
            bufferedJumpUntil = MonotonicClock.nowSeconds() + 0.09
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

                let elapsed = max(0.0, now - self.localStartSeconds)
                self.elapsedSeconds = elapsed
                let rope = self.engine.ropeState(at: elapsed)
                self.ropeSnapshot = rope

                self.stepAllJumpers(dt: dt, now: now, elapsed: elapsed, rope: rope)
                self.sendLocalTelemetryIfNeeded(force: false)
            }
        }
    }

    private func stepAllJumpers(dt: Double, now: Double, elapsed: Double, rope: RopeSnapshot) {
        let elapsedMs = Int((elapsed * 1000.0).rounded())
        let isAuthoritativeForBots = (mode == .soloWithBots || mode == .multiplayerHost)

        for i in jumpers.indices {
            HotRopeJumpEngine.stepJumperPhysics(&jumpers[i], dt: dt, now: elapsed)

            // Execute buffered local jump immediately on landing
            if jumpers[i].id == localPlayerId && jumpers[i].isAlive && jumpers[i].height <= 0.005 && now <= bufferedJumpUntil {
                bufferedJumpUntil = 0
                if HotRopeJumpEngine.triggerJump(&jumpers[i], now: elapsed) {
                    localJumpSeq += 1
                    ArcadeFeedback.shared.playJump()
                    sendLocalTelemetryIfNeeded(force: true)
                }
            }

            // AI bot jumping behavior
            if jumpers[i].isBot && jumpers[i].isAlive && isAuthoritativeForBots {
                // Jump right as the fiery rope swings past angle ~2.35 rad down toward the ground
                if rope.angleRadians >= 2.25 && rope.angleRadians <= 2.68 && jumpers[i].height <= 0.005 {
                    let overSkill = max(0, rope.completedSwings - jumpers[i].botSkillSwings)
                    let failChance = overSkill > 0 ? min(0.45, 0.08 + Double(overSkill) * 0.07) : 0.015
                    if !botRng.nextBool(probability: failChance) {
                        _ = HotRopeJumpEngine.triggerJump(&jumpers[i], now: elapsed)
                    }
                }
            }

            // Check rope collision for locally-simulated jumpers (local player + host bots)
            let locallySimulated = (jumpers[i].id == localPlayerId) || (jumpers[i].isBot && isAuthoritativeForBots)
            if locallySimulated && jumpers[i].isAlive {
                if HotRopeJumpEngine.isSinged(jumper: jumpers[i], rope: rope) {
                    jumpers[i].isAlive = false
                    jumpers[i].survivedMs = elapsedMs
                    jumpers[i].singedAtSeconds = elapsed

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
            }
        }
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

        // In Solo mode let the player keep chasing their endless high score even after all 3 bots are out;
        // once the human is eliminated, finish immediately!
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
                // Human was eliminated in Solo -> finalize standings right away!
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

    // MARK: - P2P Telemetry Sync

    private func sendLocalTelemetryIfNeeded(force: Bool) {
        guard mode != .soloWithBots else { return }
        let now = MonotonicClock.nowSeconds()
        if !force && (now - lastTelemetrySentAt) < 0.05 { return }
        lastTelemetrySentAt = now

        guard let me = localJumper else { return }
        let msg = WireMessage.partyTelemetry(
            telemetry: PartyPlayerTelemetry(
                epoch: currentEpoch,
                playerId: localPlayerId,
                x: me.slotX,
                y: 0,
                aux1: me.height,
                aux2: me.velocityY,
                score: me.jumpsCleared,
                isAlive: me.isAlive,
                triggerActionSeq: localJumpSeq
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
            if let idx = self.jumpers.firstIndex(where: { $0.id == senderId }) {
                self.jumpers[idx].height = telemetry.aux1
                self.jumpers[idx].velocityY = telemetry.aux2
                let updatedJumps = max(self.jumpers[idx].jumpsCleared, telemetry.score)
                self.jumpers[idx].jumpsCleared = updatedJumps
                self.jumpers[idx].isAlive = telemetry.isAlive
            }
            if self.mode == .multiplayerHost {
                // Relay peer telemetry to other peers
                self.p2pSession.broadcast(.partyTelemetry(telemetry: telemetry), reliable: false)
            }
        }
        p2pSession.onPartyPlayerEliminated = { [weak self] epoch, playerId, survivedMs, score in
            guard let self, epoch == self.currentEpoch, self.mode == .multiplayerHost else { return }
            if let idx = self.jumpers.firstIndex(where: { $0.id == playerId }) {
                self.jumpers[idx].isAlive = false
                self.jumpers[idx].singedAtSeconds = Double(survivedMs) / 1000.0
            }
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
