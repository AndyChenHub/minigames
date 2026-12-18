import Foundation
import XCTest
@testable import Minigames

/// End-to-end automated multiplayer synchronization test suite!
/// Wires real Host and Client `P2PMultiplayerSession` + ViewModel pairs together over
/// actual JSON-encoded `WireMessage` bytes to validate chop progress sync, target/winner
/// arbitration, live math score sync, lobby ack stability, snapshot ordering, and clock-skew resilience.
@MainActor
final class MultiplayerSyncTests: XCTestCase {

    // MARK: - In-Memory Loopback P2P Network Harness

    @MainActor
    private final class LoopbackP2PNetwork {
        let hostStore: FaceStore
        let clientStore: FaceStore
        let hostSession: P2PMultiplayerSession
        let clientSession: P2PMultiplayerSession
        var totalPacketsRouted: Int = 0

        init() {
            let hStore = FaceStore()
            let cStore = FaceStore()
            let host = P2PMultiplayerSession(
                faceStore: hStore,
                customPlayerId: "host-mario",
                customDisplayName: "HostMario",
                customCharacter: .mario
            )
            let client = P2PMultiplayerSession(
                faceStore: cStore,
                customPlayerId: "client-luigi",
                customDisplayName: "ClientLuigi",
                customCharacter: .luigi
            )

            self.hostStore = hStore
            self.clientStore = cStore
            self.hostSession = host
            self.clientSession = client

            let roster: [PlayerProfile] = [
                PlayerProfile(id: host.localPlayerId, displayName: host.localDisplayName, badgeEmoji: "👑", character: .mario, isHost: true),
                PlayerProfile(id: client.localPlayerId, displayName: client.localDisplayName, badgeEmoji: "⚡️", character: .luigi, isHost: false)
            ]
            host.configureForLoopbackHost(roomCode: "SYNC", players: roster)
            client.configureForLoopbackClient(roomCode: "SYNC", players: roster)

            host.loopbackSendHook = { [weak self, weak client] data, _, _, _ in
                guard let self, let client else { return }
                self.totalPacketsRouted += 1
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        client.receiveLoopbackData(data, fromPlayerId: "host-mario")
                    }
                }
            }

            client.loopbackSendHook = { [weak self, weak host] data, _, _, _ in
                guard let self, let host else { return }
                self.totalPacketsRouted += 1
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        host.receiveLoopbackData(data, fromPlayerId: "client-luigi")
                    }
                }
            }
        }

        func teardown() {
            hostSession.loopbackSendHook = nil
            clientSession.loopbackSendHook = nil
        }
    }

    // MARK: - 1. Timber!: Live Multiplayer Chop Progress & Standings Sync

    func testTimberMultiplayerProgressSyncsReliably() async throws {
        let net = LoopbackP2PNetwork()
        defer { net.teardown() }

        let hostVM = TimberViewModel(p2pSession: net.hostSession)
        let clientVM = TimberViewModel(p2pSession: net.clientSession)
        defer {
            hostVM.leaveMatch()
            clientVM.leaveMatch()
        }

        net.clientSession.onTimberMatchStarted = { payload in
            clientVM.attachAsMultiplayerClient(payload)
        }

        hostVM.startMultiplayerAsHost(leadInMs: 40, seed: 9999)

        try await waitUntil(timeoutSeconds: 2.0) {
            hostVM.phase == .playing && clientVM.phase == .playing
        }

        // Both Host and Client chop the safe side 5 times each
        for _ in 0..<5 {
            let hostSafe: TreeSide = (hostVM.engine.segments[0].branch == .left) ? .right : .left
            hostVM.handleChopTap(side: hostSafe)
            let clientSafe: TreeSide = (clientVM.engine.segments[0].branch == .left) ? .right : .left
            clientVM.handleChopTap(side: clientSafe)
            try await Task.sleep(nanoseconds: 75_000_000)
        }

        try await waitUntil(timeoutSeconds: 2.0) {
            let clientSeesHost = (clientVM.standings.first(where: { $0.playerId == "host-mario" })?.chops ?? 0) >= 3
            let hostSeesClient = (hostVM.standings.first(where: { $0.playerId == "client-luigi" })?.chops ?? 0) >= 3
            return clientSeesHost && hostSeesClient
        }
    }

    // MARK: - 2. Wanted!: Synchronized Board, Target & Race-Free Winner Resolution

    func testWantedMultiplayerTargetAndWinnerSync() async throws {
        let net = LoopbackP2PNetwork()
        defer { net.teardown() }

        net.hostSession.matchConfig = WantedMatchConfig(totalRounds: 2, startingLevel: 1, roundTimeLimitSeconds: 15, soloStartingClockSeconds: 30)
        let hostVM = WantedViewModel(faceStore: net.hostStore, p2pSession: net.hostSession)
        let clientVM = WantedViewModel(faceStore: net.clientStore, p2pSession: net.clientSession)
        defer {
            hostVM.leaveMatch()
            clientVM.leaveMatch()
        }

        net.clientSession.onMatchStarted = { epoch, config, deck, standings, initialRound in
            clientVM.attachAsMultiplayerClient(
                epoch: epoch,
                config: config,
                deck: deck,
                initialStandings: standings,
                initialRound: initialRound
            )
        }

        hostVM.startMultiplayerAsHost(leadInMs: 50)

        try await waitUntil(timeoutSeconds: 2.0) {
            hostVM.phase == .playing && clientVM.phase == .playing && hostVM.board != nil && clientVM.board != nil
        }

        XCTAssertEqual(hostVM.targetAsset?.id, clientVM.targetAsset?.id, "Host and Client must search for the exact same Wanted target face")

        let clientBoard = try XCTUnwrap(clientVM.board)
        let elapsed = clientVM.boardElapsedSeconds()
        let targetPose = clientBoard.pose(for: clientBoard.entities[clientBoard.targetEntityIndex], at: elapsed)
        clientVM.handleBoardTap(normalizedX: targetPose.x, normalizedY: targetPose.y)

        try await waitUntil(timeoutSeconds: 2.0) {
            if case .roundReveal(let hostBanner) = hostVM.phase,
               case .roundReveal(let clientBanner) = clientVM.phase {
                return hostBanner.winnerName == "ClientLuigi" && clientBanner.didLocalWin
            }
            return false
        }
    }

    // MARK: - 3. Mathletics: Zero-Latency Live Score Sync & Strictly Joined Players Only

    func testMathleticsMultiplayerZeroLatencySyncAndOnlyJoinedPlayers() async throws {
        let net = LoopbackP2PNetwork()
        defer { net.teardown() }

        net.hostSession.mathleticsConfig = MathleticsConfig(level: 2, durationSeconds: 60.0)
        let hostVM = MathleticsViewModel(p2pSession: net.hostSession)
        let clientVM = MathleticsViewModel(p2pSession: net.clientSession)
        defer {
            hostVM.leaveMatch()
            clientVM.leaveMatch()
        }

        net.clientSession.onMathleticsMatchStarted = { payload in
            clientVM.attachAsMultiplayerClient(payload)
        }

        hostVM.startMultiplayerAsHost(leadInMs: 40, seed: 314159)

        try await waitUntil(timeoutSeconds: 2.0) {
            hostVM.phase == .playing && clientVM.phase == .playing
        }

        XCTAssertEqual(hostVM.standings.count, 2, "Only joined players must appear on Host Mathletics track")
        XCTAssertEqual(clientVM.standings.count, 2, "Only joined players must appear on Client Mathletics track")
        XCTAssertEqual(hostVM.maxDurationSeconds, 60.0)
        XCTAssertEqual(clientVM.maxDurationSeconds, 60.0)

        XCTAssertEqual(
            hostVM.engine.currentQuestion,
            clientVM.engine.currentQuestion,
            "Host and Client must receive identical deterministic Mathletics questions"
        )

        let syncStart = MonotonicClock.nowSeconds()
        for ch in String(clientVM.engine.currentQuestion.answer) {
            if let d = Int(String(ch)) { clientVM.tapDigit(d) }
        }
        clientVM.submitCurrentInput()

        XCTAssertEqual(clientVM.localProgress?.score, 1)

        try await waitUntil(timeoutSeconds: 1.5) {
            (hostVM.standings.first(where: { $0.playerId == "client-luigi" })?.score ?? 0) == 1
        }
        let syncLatencyMs = (MonotonicClock.nowSeconds() - syncStart) * 1000.0
        XCTAssertLessThan(syncLatencyMs, 250.0, "Mathletics answer sync should complete with near-zero latency (took \(syncLatencyMs)ms)")

        for _ in 0..<3 {
            for ch in String(hostVM.engine.currentQuestion.answer) {
                if let d = Int(String(ch)) { hostVM.tapDigit(d) }
            }
            hostVM.submitCurrentInput()
        }
        for ch in String(clientVM.engine.currentQuestion.answer) {
            if let d = Int(String(ch)) { clientVM.tapDigit(d) }
        }
        clientVM.submitCurrentInput()
        let wrongAns = clientVM.engine.currentQuestion.answer + 7
        for ch in String(wrongAns) {
            if let d = Int(String(ch)) { clientVM.tapDigit(d) }
        }
        clientVM.submitCurrentInput()

        try await waitUntil(timeoutSeconds: 2.0) {
            let clientSeesHost = (clientVM.standings.first(where: { $0.playerId == "host-mario" })?.score ?? 0) == 3
            let hostSeesClientScore = (hostVM.standings.first(where: { $0.playerId == "client-luigi" })?.score ?? 0) == 2
            let hostSeesClientWrong = (hostVM.standings.first(where: { $0.playerId == "client-luigi" })?.wrongCount ?? 0) == 1
            return clientSeesHost && hostSeesClientScore && hostSeesClientWrong
        }
    }

    // MARK: - 4. Brain Training: Shared Seed & Zero-Latency Score Sync (Joined Players Only)

    func testBrainTrainingMultiplayerLoopbackSyncAndOnlyJoinedPlayers() async throws {
        let net = LoopbackP2PNetwork()
        defer { net.teardown() }

        net.hostSession.brainConfig = BrainMatchConfig(difficulty: 2, durationSeconds: 60.0)
        let hostVM = BrainSessionViewModel(p2pSession: net.hostSession)
        let clientVM = BrainSessionViewModel(p2pSession: net.clientSession)
        defer {
            hostVM.leaveMatch()
            clientVM.leaveMatch()
        }

        net.clientSession.onBrainMatchStarted = { payload in
            clientVM.attachAsMultiplayerClient(payload)
        }

        hostVM.startMultiplayerAsHost(gameId: .colorMatch, leadInMs: 40, seed: 0xC010_2026)

        try await waitUntil(timeoutSeconds: 2.0) {
            hostVM.phase == .playing && clientVM.phase == .playing
        }

        XCTAssertEqual(hostVM.gameId, .colorMatch)
        XCTAssertEqual(clientVM.gameId, .colorMatch)
        XCTAssertEqual(hostVM.seed, clientVM.seed, "Host and Client must receive the exact same deterministic seed")
        XCTAssertEqual(hostVM.standings.count, 2, "Only joined players must appear in Brain Training race")
        XCTAssertEqual(clientVM.standings.count, 2)

        clientVM.recordCorrect(points: 100)
        clientVM.recordCorrect(points: 100)
        hostVM.recordCorrect(points: 150)
        hostVM.recordWrong()

        try await waitUntil(timeoutSeconds: 2.0) {
            let hostSeesClient = (hostVM.standings.first(where: { $0.playerId == "client-luigi" })?.score ?? 0) == 200
            let clientSeesHost = (clientVM.standings.first(where: { $0.playerId == "host-mario" })?.score ?? 0) == 150
            let clientSeesHostWrong = (clientVM.standings.first(where: { $0.playerId == "host-mario" })?.wrongCount ?? 0) == 1
            return hostSeesClient && clientSeesHost && clientSeesHostWrong
        }
    }

    // MARK: - 5. Clock Sync Resilience Against Multi-Day Uptime Skew

    func testUnsyncedClockWithFiveDayUptimeSkewDoesNotStallClient() async {
        let sync = ClockSynchronizer()
        let nowMs: Int64 = 12_000_000
        let fiveDaysAheadHostMs: Int64 = nowMs + 432_000_000
        let fiveDaysBehindHostMs: Int64 = nowMs - 432_000_000

        let localFromAhead = await sync.safeLocalStartMs(hostStartUptimeMs: fiveDaysAheadHostMs, leadInMs: 800, nowMs: nowMs)
        XCTAssertEqual(localFromAhead, nowMs + 800)

        let localFromBehind = await sync.safeLocalStartMs(hostStartUptimeMs: fiveDaysBehindHostMs, leadInMs: 800, nowMs: nowMs)
        XCTAssertEqual(localFromBehind, nowMs + 800)

        _ = await sync.recordSample(clientSendMs: 1_000, hostRecvMs: 6_005, hostSendMs: 6_005, clientRecvMs: 1_010)
        let syncedStart = await sync.safeLocalStartMs(hostStartUptimeMs: nowMs + 5_000 + 800, leadInMs: 800, nowMs: nowMs)
        XCTAssertEqual(syncedStart, nowMs + 800)
    }

    // MARK: - 6. Regression: Lobby Snapshot & Face Sync Ack Must Not Loop

    func testLobbySnapshotDoesNotTriggerInfiniteFaceSyncAckLoop() async throws {
        let net = LoopbackP2PNetwork()
        defer { net.teardown() }

        net.hostSession.overloadConfig = OverloadConfig(difficulty: 2, targetSectors: 0)
        net.hostSession.starSnatchConfig = StarSnatchConfig(difficulty: 2, totalRounds: 10)

        try await Task.sleep(nanoseconds: 250_000_000)

        XCTAssertEqual(net.clientSession.overloadConfig, OverloadConfig(difficulty: 2, targetSectors: 0))
        XCTAssertEqual(net.clientSession.starSnatchConfig, StarSnatchConfig(difficulty: 2, totalRounds: 10))
        // Expected: 2 config-change lobbySnapshots + at most 1 client faceSyncAck (+ 0 host rebroadcasts).
        XCTAssertLessThanOrEqual(net.totalPacketsRouted, 4, "lobbySnapshot <-> faceSyncAck must settle cleanly without looping")

        let countAfterFirst = net.totalPacketsRouted
        net.hostSession.sendLobbySnapshotNow()
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(net.totalPacketsRouted, countAfterFirst + 1, "Client must not re-ack an unchanged deck signature")
    }

    // MARK: - 7. Regression: Out-of-Order Unreliable Standings Snapshots Dropped

    func testOutOfOrderStandingsSnapshotSeqIsDropped() throws {
        let net = LoopbackP2PNetwork()
        defer { net.teardown() }

        var receivedChops: [Int] = []
        net.clientSession.onTimberStandingsSync = { _, standings in
            if let chops = standings.first?.chops {
                receivedChops.append(chops)
            }
        }

        let encoder = JSONEncoder()
        let newer = try encoder.encode(
            WireMessage.timberStandingsSync(
                epoch: 77,
                standings: [TimberPlayerProgress(playerId: "host-mario", displayName: "HostMario", chops: 12)],
                snapshotSeq: 5
            )
        )
        let stale = try encoder.encode(
            WireMessage.timberStandingsSync(
                epoch: 77,
                standings: [TimberPlayerProgress(playerId: "host-mario", displayName: "HostMario", chops: 4)],
                snapshotSeq: 3
            )
        )

        net.clientSession.receiveLoopbackData(newer, fromPlayerId: "host-mario")
        net.clientSession.receiveLoopbackData(stale, fromPlayerId: "host-mario")
        XCTAssertEqual(receivedChops, [12])
    }

    // MARK: - 8. Overload! & Star Snatch! Wire Codable Round-Trip & Config Clamping

    func testOverloadAndStarSnatchWireCodableRoundTripAndConfigClamping() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let snapshot = OverloadStateSnapshot(
            epoch: 101,
            version: 7,
            sector: 2,
            sectorProgress: 3,
            sectorGoal: 8,
            shields: 3,
            maxShields: 3,
            teamScore: 640,
            teamCombo: 4,
            bestCombo: 4,
            totalFixes: 11,
            heat: 0.42,
            assignments: [OverloadPanelAssignment(playerId: "p1", controlIds: [0, 4, 9, 15])],
            controlValues: [0: 1, 4: 2, 9: 0, 15: 1],
            directives: [
                OverloadDirective(
                    id: 5,
                    viewerPlayerId: "p2",
                    ownerPlayerId: "p1",
                    controlId: 4,
                    targetValue: 3,
                    issuedHostMs: 1_000,
                    deadlineHostMs: 9_850
                )
            ],
            lastEvent: OverloadEvent(id: 9, kind: .fixed, actorPlayerId: "p1", controlId: 0, pointsDelta: 145, message: "Valve sealed")
        )
        let summary = OverloadTeamSummary(
            victory: true,
            teamScore: 2_400,
            sectorsCleared: 5,
            reachedSector: 5,
            totalFixes: 40,
            bestCombo: 14,
            shieldsRemaining: 2,
            playerStats: [OverloadPlayerStat(playerId: "p1", displayName: "Mario", character: .mario, fixes: 22, wrongTaps: 1, tightestMarginMs: 420)]
        )
        let snatchScore = SnatchPlayerScore(playerId: "p1", displayName: "Mario", character: .mario, score: 450, wins: 1, streak: 1, bestReactionMs: 194, fouls: 0, isConnected: true, fouledCurrentRound: false)
        let snatchDescriptor = SnatchRoundDescriptor(
            epoch: 202,
            roundIndex: 6,
            totalRounds: 7,
            seed: 999,
            hostStartUptimeMs: 50_000,
            cueDelayMs: 2_400,
            feints: [SnatchFeintSpec(id: 0, offsetMs: 1_100, durationMs: 420, decoyKind: .cactus)],
            leadInMs: 650,
            isFinalMultiplier: true
        )
        let snatchOutcome = SnatchRoundOutcome(
            epoch: 202,
            roundIndex: 6,
            winnerPlayerId: "p1",
            winnerDisplayName: "Mario",
            winnerReactionMs: 194,
            winnerPoints: 604,
            runnerUpPlayerId: "p2",
            runnerUpDisplayName: "Luigi",
            runnerUpGapMs: 28,
            runnerUpPoints: 150,
            allFouled: false,
            standings: [snatchScore]
        )

        let messages: [WireMessage] = [
            .overloadMatchStarted(payload: OverloadMatchStartPayload(epoch: 101, config: OverloadConfig(difficulty: 2, targetSectors: 5), seed: 42, hostStartUptimeMs: 10_000, leadInMs: 3_000, initialSnapshot: snapshot)),
            .overloadControlAction(payload: OverloadActionPayload(epoch: 101, seq: 3, playerId: "p1", controlId: 4, newValue: 3, clientActionHostMs: 12_345)),
            .overloadStateSync(payload: snapshot),
            .overloadMatchFinished(epoch: 101, summary: summary),
            .starSnatchMatchStarted(payload: SnatchMatchStartPayload(epoch: 202, config: StarSnatchConfig(difficulty: 2, totalRounds: 7), seed: 77, standings: [snatchScore])),
            .starSnatchRoundStarted(descriptor: snatchDescriptor),
            .starSnatchClaim(payload: SnatchClaimPayload(epoch: 202, roundIndex: 6, playerId: "p1", syncedReactionMs: 194)),
            .starSnatchFoul(payload: SnatchFoulPayload(epoch: 202, roundIndex: 6, playerId: "p2")),
            .starSnatchRoundResolved(outcome: snatchOutcome),
            .starSnatchMatchFinished(epoch: 202, standings: [snatchScore])
        ]

        for message in messages {
            let encoded = try encoder.encode(message)
            _ = try decoder.decode(WireMessage.self, from: encoded)
        }

        // Clamped decoding prevents malformed wire configs from escaping safe ranges.
        let clampedOverload = try decoder.decode(OverloadConfig.self, from: Data("{\"difficulty\":99,\"targetSectors\":-5}".utf8))
        XCTAssertEqual(clampedOverload, OverloadConfig(difficulty: 2, targetSectors: 0))

        let clampedSnatch = try decoder.decode(StarSnatchConfig.self, from: Data("{\"difficulty\":0,\"totalRounds\":99}".utf8))
        XCTAssertEqual(clampedSnatch, StarSnatchConfig(difficulty: 1, totalRounds: 10))

        let clampedTimber = try decoder.decode(TimberMatchConfig.self, from: Data("{\"targetChops\":5,\"durationSeconds\":999}".utf8))
        XCTAssertEqual(clampedTimber, TimberMatchConfig(targetChops: 20, durationSeconds: 90))

        // Legacy TimberProgressPayload without optional `seq` field decodes cleanly.
        let legacyTimberJSON = Data("{\"epoch\":1,\"playerId\":\"p1\",\"chops\":5,\"score\":500,\"currentStreak\":5,\"bestStreak\":5,\"penalties\":0}".utf8)
        let decodedTimber = try decoder.decode(TimberProgressPayload.self, from: legacyTimberJSON)
        XCTAssertNil(decodedTimber.seq)
        XCTAssertEqual(decodedTimber.chops, 5)
    }

    // MARK: - 9. Regression: Multiplayer Timers Advance & Never Freeze Across Lead-In -> Play

    func testWantedAndStarSnatchAtomicInitialRoundStartAndClockTicking() async throws {
        // Wanted!: Client starts counting down and ticking solely from `.matchStarted(..., initialRound:)`
        do {
            let net = LoopbackP2PNetwork()
            defer { net.teardown() }

            net.hostSession.matchConfig = WantedMatchConfig(totalRounds: 2, startingLevel: 1, roundTimeLimitSeconds: 15, soloStartingClockSeconds: 30)
            let wantedHost = WantedViewModel(faceStore: net.hostStore, p2pSession: net.hostSession)
            let wantedClient = WantedViewModel(faceStore: net.clientStore, p2pSession: net.clientSession)
            defer {
                wantedHost.cancelActiveMatch()
                wantedClient.cancelActiveMatch()
            }

            var receivedInitialRound = false
            net.clientSession.onMatchStarted = { epoch, config, deck, standings, initialRound in
                receivedInitialRound = (initialRound != nil)
                wantedClient.attachAsMultiplayerClient(
                    epoch: epoch,
                    config: config,
                    deck: deck,
                    initialStandings: standings,
                    initialRound: initialRound
                )
            }

            wantedHost.startMultiplayerAsHost(leadInMs: 120)

            try await waitUntil(timeoutSeconds: 2.0) {
                wantedHost.phase == .playing && wantedClient.phase == .playing
            }
            XCTAssertTrue(receivedInitialRound, "Host must bundle Round 0 atomically in matchStarted")

            let hostStartRem = wantedHost.remainingSeconds
            let clientStartRem = wantedClient.remainingSeconds
            try await waitUntil(timeoutSeconds: 2.0) {
                wantedHost.remainingSeconds < hostStartRem - 0.15 && wantedClient.remainingSeconds < clientStartRem - 0.15
            }
        }

        // Star Snatch!: Client enters standoff atomically from `.starSnatchMatchStarted`
        do {
            let net = LoopbackP2PNetwork()
            defer { net.teardown() }

            let snatchHost = StarSnatchViewModel(p2pSession: net.hostSession)
            let snatchClient = StarSnatchViewModel(p2pSession: net.clientSession)
            defer {
                snatchHost.cancelActiveMatch()
                snatchClient.cancelActiveMatch()
            }

            var receivedSnatchInitialRound = false
            net.clientSession.onStarSnatchMatchStarted = { payload in
                receivedSnatchInitialRound = (payload.initialRound != nil)
                snatchClient.attachAsMultiplayerClient(payload)
            }

            snatchHost.startMultiplayerAsHost(leadInMs: 120, seed: 4242)

            try await waitUntil(timeoutSeconds: 2.0) {
                snatchHost.phase == .standoff && snatchClient.phase == .standoff
            }
            XCTAssertTrue(receivedSnatchInitialRound, "Star Snatch host must bundle Round 0 atomically in starSnatchMatchStarted")
        }
    }

    func testTimberMathleticsAndBrainMultiplayerClocksAdvancePastLeadIn() async throws {
        // Timber!
        do {
            let net = LoopbackP2PNetwork()
            defer { net.teardown() }

            let timberHost = TimberViewModel(p2pSession: net.hostSession)
            let timberClient = TimberViewModel(p2pSession: net.clientSession)
            defer {
                timberHost.cancelActiveMatch()
                timberClient.cancelActiveMatch()
            }
            net.clientSession.onTimberMatchStarted = { timberClient.attachAsMultiplayerClient($0) }
            timberHost.startMultiplayerAsHost(leadInMs: 100, seed: 101)
            try await waitUntil(timeoutSeconds: 2.0) {
                timberHost.phase == .playing && timberClient.phase == .playing
            }
            let timberHostRem = timberHost.remainingSeconds
            let timberClientRem = timberClient.remainingSeconds
            try await waitUntil(timeoutSeconds: 2.0) {
                timberHost.remainingSeconds < timberHostRem - 0.15 && timberClient.remainingSeconds < timberClientRem - 0.15
            }
        }

        // Mathletics
        do {
            let net = LoopbackP2PNetwork()
            defer { net.teardown() }

            let mathHost = MathleticsViewModel(p2pSession: net.hostSession)
            let mathClient = MathleticsViewModel(p2pSession: net.clientSession)
            defer {
                mathHost.cancelActiveMatch()
                mathClient.cancelActiveMatch()
            }
            net.clientSession.onMathleticsMatchStarted = { mathClient.attachAsMultiplayerClient($0) }
            mathHost.startMultiplayerAsHost(leadInMs: 100, seed: 202)
            try await waitUntil(timeoutSeconds: 2.0) {
                mathHost.phase == .playing && mathClient.phase == .playing
            }
            let mathHostRem = mathHost.remainingSeconds
            let mathClientRem = mathClient.remainingSeconds
            try await waitUntil(timeoutSeconds: 2.0) {
                mathHost.remainingSeconds < mathHostRem - 0.15 && mathClient.remainingSeconds < mathClientRem - 0.15
            }
        }

        // Brain Training (timed)
        do {
            let net = LoopbackP2PNetwork()
            defer { net.teardown() }

            net.hostSession.brainConfig = BrainMatchConfig(difficulty: 1, durationSeconds: 45.0, useLivesMode: false)
            let brainHost = BrainSessionViewModel(p2pSession: net.hostSession)
            let brainClient = BrainSessionViewModel(p2pSession: net.clientSession)
            defer {
                brainHost.cancelActiveMatch()
                brainClient.cancelActiveMatch()
            }
            net.clientSession.onBrainMatchStarted = { brainClient.attachAsMultiplayerClient($0) }
            brainHost.startMultiplayerAsHost(gameId: .speedMatch, leadInMs: 100, seed: 303)
            try await waitUntil(timeoutSeconds: 2.0) {
                brainHost.phase == .playing && brainClient.phase == .playing
            }
            let brainHostRem = brainHost.remainingSeconds
            let brainClientRem = brainClient.remainingSeconds
            try await waitUntil(timeoutSeconds: 2.5) {
                brainHost.remainingSeconds < brainHostRem && brainClient.remainingSeconds < brainClientRem
            }
        }
    }

    // MARK: - 10. Regression: AppState Lobby Mode Switching & Sheet-to-Game Handoff

    func testAppStateLobbyModeSwitchingAndDeterministicSheetToGameHandoff() async throws {
        let appState = AppState()
        defer {
            appState.timberViewModel.cancelActiveMatch()
            appState.dismissGame()
            appState.handleGameCoverDismissed()
            appState.p2pSession.disconnect()
        }

        appState.openCreateRoom(defaultGame: .timber)
        XCTAssertTrue(appState.isShowingLobby)
        XCTAssertEqual(appState.lobbyEntryMode, .createRoom)
        XCTAssertEqual(appState.p2pSession.role, .host)
        XCTAssertEqual(appState.p2pSession.phase, .inLobby)
        XCTAssertEqual(appState.p2pSession.roomCode.count, 4)

        // Switch seamlessly to Join lobby inside the open sheet
        appState.switchLobbyMode(to: .joinRoom)
        XCTAssertTrue(appState.isShowingLobby)
        XCTAssertEqual(appState.lobbyEntryMode, .joinRoom)
        XCTAssertEqual(appState.p2pSession.role, .client)
        XCTAssertEqual(appState.p2pSession.phase, .browsing)

        // Switch back to Host lobby and launch a multiplayer game
        appState.switchLobbyMode(to: .createRoom)
        XCTAssertEqual(appState.p2pSession.role, .host)
        XCTAssertEqual(appState.p2pSession.phase, .inLobby)

        appState.p2pSession.selectedGame = .timber
        appState.launchHostMultiplayerGame()
        XCTAssertFalse(appState.isShowingLobby)
        XCTAssertTrue(appState.isTransitioningToMatch)
        XCTAssertEqual(appState.p2pSession.phase, .inMatch)

        // Simulate SwiftUI's .sheet(onDismiss:) firing after dismissal completes
        appState.handleLobbySheetDismissed()
        try await waitUntil(timeoutSeconds: 1.5) {
            appState.activeGame == .timber && !appState.isTransitioningToMatch
        }
        // Ensure Timber did not get cancelled during transition and transitions smoothly into .playing
        try await waitUntil(timeoutSeconds: 4.5) {
            appState.timberViewModel.phase == .playing
        }
    }

    func testEpochFencedArbiterStopDoesNotCancelNewerMatch() async {
        let arbiter = TimberRaceArbiter()
        let roster = [PlayerProfile(id: "host", displayName: "Host", isHost: true)]
        _ = await arbiter.startRace(epoch: 200, config: .standard, hostStartUptimeMs: MonotonicClock.nowMs(), players: roster, enableAutoTimeout: false)
        // A stale stop for epoch 100 must be ignored once epoch 200 has started.
        await arbiter.stop(ifEpoch: 100)
        let update = TimberProgressPayload(epoch: 200, playerId: "host", chops: 5, score: 500, currentStreak: 5, bestStreak: 5, penalties: 0, finishedElapsedMs: nil, seq: 1)
        let result = await arbiter.submitProgressTracked(update)
        XCTAssertTrue(result.didChange, "Epoch 200 must remain active after stale epoch 100 stop")
        XCTAssertEqual(result.standings.first?.chops, 5)
        await arbiter.stop(ifEpoch: 200)
    }

    func testAppStatePreGameSetupSheetHandoffAndCustomConfigs() async throws {
        let touchedKeys = [
            "minigames.soloSetup.v1.wanted",
            "minigames.soloSetup.v1.overload",
            "minigames.soloSetup.v1.starSnatch"
        ]
        let savedDefaults = Dictionary(uniqueKeysWithValues: touchedKeys.map {
            ($0, UserDefaults.standard.data(forKey: $0))
        })

        let appState = AppState()
        defer {
            appState.wantedViewModel.cancelActiveMatch()
            appState.overloadViewModel.cancelActiveMatch()
            appState.starSnatchViewModel.cancelActiveMatch()
            appState.dismissGame()
            appState.handleGameCoverDismissed()
            appState.p2pSession.disconnect()
            for key in touchedKeys {
                if let prior = savedDefaults[key] ?? nil {
                    UserDefaults.standard.set(prior, forKey: key)
                } else {
                    UserDefaults.standard.removeObject(forKey: key)
                }
            }
        }

        // 1. Wanted! setup sheet -> custom Hard (Lv.3) + 5 Lives -> deterministic cover handoff
        appState.openGameSetup(for: .wanted)
        XCTAssertEqual(appState.setupGame, .wanted)

        let wantedCfg = WantedMatchConfig(
            totalRounds: 10,
            startingLevel: 3,
            soloStartingClockSeconds: 45.0,
            useLivesMode: true,
            livesCount: 5
        )
        appState.launchSoloWanted(config: wantedCfg)
        XCTAssertNil(appState.setupGame)
        XCTAssertTrue(appState.isTransitioningToMatch)
        appState.handleSetupSheetDismissed()
        try await waitUntil(timeoutSeconds: 1.5) {
            appState.activeGame == .wanted && !appState.isTransitioningToMatch
        }
        XCTAssertTrue(appState.wantedViewModel.usesLives)
        XCTAssertEqual(appState.wantedViewModel.maxLives, 5)
        XCTAssertEqual(appState.wantedViewModel.remainingLives, 5)

        appState.dismissGame()
        appState.handleGameCoverDismissed()

        // 2. Overload! setup sheet -> custom 5 shields + 90s timed shift
        appState.openGameSetup(for: .overload)
        XCTAssertEqual(appState.setupGame, .overload)
        appState.launchSoloOverload(
            config: OverloadConfig(difficulty: 2, targetSectors: 0, maxShields: 5, durationSeconds: 90.0)
        )
        appState.handleSetupSheetDismissed()
        try await waitUntil(timeoutSeconds: 1.5) {
            appState.activeGame == .overload && !appState.isTransitioningToMatch
        }
        XCTAssertEqual(appState.overloadViewModel.config.maxShields, 5)
        XCTAssertEqual(appState.overloadViewModel.config.durationSeconds, 90.0)
        XCTAssertNotNil(appState.overloadViewModel.remainingSeconds)

        appState.dismissGame()
        appState.handleGameCoverDismissed()

        // 3. Star Snatch! setup sheet -> Hard + 60s timed solo rush
        appState.openGameSetup(for: .starSnatch)
        XCTAssertEqual(appState.setupGame, .starSnatch)
        appState.launchSoloStarSnatch(
            config: StarSnatchConfig(difficulty: 2, totalRounds: 7, soloLives: 3, soloDurationSeconds: 60.0)
        )
        appState.handleSetupSheetDismissed()
        try await waitUntil(timeoutSeconds: 1.5) {
            appState.activeGame == .starSnatch && !appState.isTransitioningToMatch
        }
        XCTAssertEqual(appState.starSnatchViewModel.config.difficulty, 2)
        XCTAssertNotNil(appState.starSnatchViewModel.soloRemainingSeconds)
    }

    // MARK: - 11. Color Drop!: Synchronized Last-Standing Single-Winner Race

    func testColorDropMultiplayerLastStandingSingleWinnerRace() async throws {
        let net = LoopbackP2PNetwork()
        defer { net.teardown() }

        let hostVM = ColorDropViewModel(p2pSession: net.hostSession)
        let clientVM = ColorDropViewModel(p2pSession: net.clientSession)
        defer {
            hostVM.leaveMatch()
            clientVM.leaveMatch()
        }

        net.clientSession.onColorDropMatchStarted = { payload in
            clientVM.attachAsMultiplayerClient(payload)
        }

        net.hostSession.colorDropConfig = ColorDropMatchConfig(difficulty: 1, targetClears: 0, livesCount: 1, durationSeconds: nil)
        hostVM.startMultiplayerAsHost(leadInMs: 40, seed: 55_888)

        try await waitUntil(timeoutSeconds: 2.0) {
            hostVM.phase == .playing && clientVM.phase == .playing
        }
        XCTAssertEqual(hostVM.engine.balls.prefix(8), clientVM.engine.balls.prefix(8), "Host and client must share the identical falling ball sequence")

        // Host clears 4 balls cleanly
        for _ in 0..<4 {
            if let target = hostVM.engine.targetBall {
                hostVM.handleColorTap(target.color)
            }
        }

        // Client presses wrong colors until touching the laser threshold -> eliminated -> Host wins!
        for _ in 0..<15 {
            guard !clientVM.isLocalEliminated, let target = clientVM.engine.targetBall else { break }
            let wrong = ColorDropBallColor.allCases.first { $0 != target.color }!
            clientVM.handleColorTap(wrong)
        }
        XCTAssertTrue(clientVM.isLocalEliminated)

        try await waitUntil(timeoutSeconds: 2.5) {
            hostVM.phase == .finished && clientVM.phase == .finished
        }
        XCTAssertEqual(hostVM.standings.first?.playerId, "host-mario", "Surviving host must be crowned sole #1 winner")
        XCTAssertEqual(clientVM.standings.first?.playerId, "host-mario", "Client standings must agree on the exact same sole winner")
        XCTAssertEqual(hostVM.standings.last?.isEliminated, true)
    }

    // MARK: - Async Helper

    private func waitUntil(timeoutSeconds: Double, condition: () -> Bool) async throws {
        let deadline = MonotonicClock.nowSeconds() + timeoutSeconds
        while MonotonicClock.nowSeconds() < deadline {
            if condition() { return }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertTrue(condition(), "Timed out after \(timeoutSeconds)s waiting for multiplayer condition")
    }
}
