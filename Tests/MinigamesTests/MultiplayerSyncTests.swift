import Foundation
import XCTest
@testable import Minigames

/// End-to-end automated multiplayer synchronization test suite!
/// Wires real Host and Client `P2PMultiplayerSession` + ViewModel pairs together over
/// actual JSON-encoded `WireMessage` bytes to validate movement visibility, snowball launches,
/// bot synchronization, page slam sync, jump sync, clock-skew resilience, and out-of-order rejection.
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

    // MARK: - 1. Snowball Summit: Bidirectional Movement, Throw Launch & Zero Ball Glitching

    func testSnowballSummitMultiplayerMovementThrowAndSnapshotSync() async throws {
        let net = LoopbackP2PNetwork()
        defer { net.teardown() }

        let hostVM = SnowballSummitViewModel(p2pSession: net.hostSession)
        let clientVM = SnowballSummitViewModel(p2pSession: net.clientSession)
        defer {
            hostVM.leaveMatch()
            clientVM.leaveMatch()
        }

        net.clientSession.onPartyMatchStarted = { payload in
            clientVM.attachAsMultiplayerClient(payload)
        }

        hostVM.startMultiplayerAsHost(leadInMs: 40, seed: 4242)

        // Wait until both Host and Client enter .playing cleanly
        try await waitUntil(timeoutSeconds: 2.0) {
            hostVM.phase == .playing && clientVM.phase == .playing
        }

        guard let hostStartOnClient = clientVM.engine.players.first(where: { $0.id == "host-mario" }),
              let clientStartOnHost = hostVM.engine.players.first(where: { $0.id == "client-luigi" }) else {
            return XCTFail("Missing initial players in Snowball Summit roster")
        }

        // Both Host (-0.35, -0.35) and Client (+0.35, -0.35) roll SOUTH (+Y) along parallel safe lanes on the summit!
        hostVM.setMoveInput(dx: 0.0, dy: 1.0)
        clientVM.setMoveInput(dx: 0.0, dy: 1.0)

        // Wait until both have visibly moved on the OTHER player's device AND packed a launchable snowball
        try await waitUntil(timeoutSeconds: 2.5) {
            guard let hostSeenByClient = clientVM.engine.players.first(where: { $0.id == "host-mario" }),
                  let clientSeenByHost = hostVM.engine.players.first(where: { $0.id == "client-luigi" }) else {
                return false
            }
            let hostMoved = (hostSeenByClient.y - hostStartOnClient.y) > 0.14
            let clientMoved = (clientSeenByHost.y - clientStartOnHost.y) > 0.14
            return hostMoved && clientMoved && clientVM.canThrowSnowball && hostVM.canThrowSnowball
        }

        let hostSeenByClient = try XCTUnwrap(clientVM.engine.players.first(where: { $0.id == "host-mario" }))
        let clientSeenByHost = try XCTUnwrap(hostVM.engine.players.first(where: { $0.id == "client-luigi" }))

        // Verify velocity is synced so running/pushing & snowball rolling animations actually play on remote devices!
        XCTAssertGreaterThan(hypot(hostSeenByClient.vx, hostSeenByClient.vy), 0.10, "Client must receive Host's velocity for walk/roll animations")
        XCTAssertGreaterThan(hypot(clientSeenByHost.vx, clientSeenByHost.vy), 0.10, "Host must receive Client's velocity for walk/roll animations")
        XCTAssertGreaterThan(hostSeenByClient.rollDistance, 0.05, "Client must see Host's snowball visibly rolling")

        // Verify AI bots stay tightly synchronized between Host and Client (no split-brain bots!)
        for hostBot in hostVM.engine.players where hostBot.isBot {
            let clientBot = try XCTUnwrap(clientVM.engine.players.first(where: { $0.id == hostBot.id }))
            let botDrift = hypot(hostBot.x - clientBot.x, hostBot.y - clientBot.y)
            XCTAssertLessThan(botDrift, 0.18, "Bot \(hostBot.id) drifted too far between Host and Client: \(botDrift)")
        }

        // CLIENT THROWS SNOWBALL -> Both Host and Client must see the EXACT same projectile ID & trajectory!
        clientVM.requestThrowSnowball()

        try await waitUntil(timeoutSeconds: 1.5) {
            let hostHasClientBall = hostVM.engine.projectiles.contains(where: { $0.ownerId == "client-luigi" })
            let clientHasClientBall = clientVM.engine.projectiles.contains(where: { $0.ownerId == "client-luigi" })
            return hostHasClientBall && clientHasClientBall
        }

        let hostBall = try XCTUnwrap(hostVM.engine.projectiles.first(where: { $0.ownerId == "client-luigi" }))
        let clientBall = try XCTUnwrap(clientVM.engine.projectiles.first(where: { $0.ownerId == "client-luigi" }))
        XCTAssertEqual(hostBall.id, clientBall.id, "Host and Client must track the exact same authoritative projectile ID")
        XCTAssertGreaterThanOrEqual(clientBall.radius, SnowballSummitEngine.minLaunchRadius, "Launched snowball must preserve real packed radius")
        XCTAssertLessThan(hypot(hostBall.x - clientBall.x, hostBall.y - clientBall.y), 0.20, "Snowball position must stay smoothly synced without glitching")

        // HOST THROWS SNOWBALL -> Client must also see Host's authoritative snowball cleanly!
        hostVM.requestThrowSnowball()

        try await waitUntil(timeoutSeconds: 1.5) {
            let hostHasOwnBall = hostVM.engine.projectiles.contains(where: { $0.ownerId == "host-mario" })
            let clientHasHostBall = clientVM.engine.projectiles.contains(where: { $0.ownerId == "host-mario" })
            return hostHasOwnBall && clientHasHostBall
        }

        // Verify out-of-order stale snapshots (seq: 1) are cleanly rejected so nothing snaps backwards!
        let posBeforeStale = try XCTUnwrap(clientVM.engine.players.first(where: { $0.id == "host-mario" })).x
        let bogusSnapshot = SnowballWorldSnapshot(
            epoch: 999_999, // wrong epoch
            seq: 1,
            elapsedSeconds: 0,
            players: [
                SnowballPlayerSnapshot(
                    id: "host-mario", x: 99.0, y: 99.0, vx: 0, vy: 0, facingAngle: 0,
                    snowballRadius: 0.055, isAlive: true, knockouts: 0, survivedMs: 0,
                    stunRemaining: 0, fallProgress: 0, rollDistance: 0, lastThrowAt: -10
                )
            ],
            projectiles: []
        )
        if let bogusData = try? JSONEncoder().encode(WireMessage.snowballWorldSnapshot(snapshot: bogusSnapshot)) {
            net.clientSession.receiveLoopbackData(bogusData, fromPlayerId: "host-mario")
        }
        let posAfterStale = try XCTUnwrap(clientVM.engine.players.first(where: { $0.id == "host-mario" })).x
        XCTAssertLessThan(abs(posAfterStale - posBeforeStale), 0.15, "Stale/wrong-epoch snapshot must never teleport characters")
        XCTAssertGreaterThan(net.totalPacketsRouted, 8, "Real WireMessage packets should have flowed between Host and Client")
    }

    // MARK: - 2. Booksquirm: Bidirectional Movement, Identical Holes & Synced Page Flip

    func testBooksquirmMultiplayerMovementPageAndBotSync() async throws {
        let net = LoopbackP2PNetwork()
        defer { net.teardown() }

        let hostVM = BooksquirmViewModel(p2pSession: net.hostSession)
        let clientVM = BooksquirmViewModel(p2pSession: net.clientSession)
        defer {
            hostVM.leaveMatch()
            clientVM.leaveMatch()
        }

        net.clientSession.onPartyMatchStarted = { payload in
            clientVM.attachAsMultiplayerClient(payload)
        }

        hostVM.startMultiplayerAsHost(leadInMs: 40, seed: 7777)

        try await waitUntil(timeoutSeconds: 2.0) {
            hostVM.phase == .playing && clientVM.phase == .playing
        }

        // Identical cut-out holes on Page 1
        XCTAssertEqual(hostVM.engine.currentPage.holes, clientVM.engine.currentPage.holes, "Host and Client must render identical Booksquirm cut-out holes")

        let hostStartOnClient = try XCTUnwrap(clientVM.engine.players.first(where: { $0.id == "host-mario" }))
        let clientStartOnHost = try XCTUnwrap(hostVM.engine.players.first(where: { $0.id == "client-luigi" }))

        // Host runs LEFT (-1, 0) and Client runs RIGHT (+1, 0) away from each other with zero jostling!
        hostVM.setMoveInput(dx: -1.0, dy: 0.0)
        clientVM.setMoveInput(dx: 1.0, dy: 0.0)

        try await waitUntil(timeoutSeconds: 2.0) {
            guard let hostSeen = clientVM.engine.players.first(where: { $0.id == "host-mario" }),
                  let clientSeen = hostVM.engine.players.first(where: { $0.id == "client-luigi" }) else {
                return false
            }
            return (hostStartOnClient.x - hostSeen.x) > 0.12 && (clientSeen.x - clientStartOnHost.x) > 0.12
        }

        let hostSeen = try XCTUnwrap(clientVM.engine.players.first(where: { $0.id == "host-mario" }))
        let clientSeen = try XCTUnwrap(hostVM.engine.players.first(where: { $0.id == "client-luigi" }))
        XCTAssertGreaterThan(hypot(hostSeen.vx, hostSeen.vy), 0.10, "Client must see Host running velocity in Booksquirm")
        XCTAssertGreaterThan(hypot(clientSeen.vx, clientSeen.vy), 0.10, "Host must see Client running velocity in Booksquirm")

        // Page flip progress stays tightly locked between Host and Client
        XCTAssertLessThan(abs(hostVM.pageFlipProgress - clientVM.pageFlipProgress), 0.16, "Booksquirm falling page must stay tightly synced")

        // AI Bots stay synced
        for hostBot in hostVM.engine.players where hostBot.isBot {
            let clientBot = try XCTUnwrap(clientVM.engine.players.first(where: { $0.id == hostBot.id }))
            XCTAssertLessThan(hypot(hostBot.x - clientBot.x, hostBot.y - clientBot.y), 0.15, "Booksquirm bots must stay synced across devices")
        }
    }

    // MARK: - 3. Hot Rope Jump: Bidirectional Human Jumps + Synced AI Bot Jumps

    func testHotRopeJumpMultiplayerHumanAndBotJumpSync() async throws {
        let net = LoopbackP2PNetwork()
        defer { net.teardown() }

        let hostVM = HotRopeJumpViewModel(p2pSession: net.hostSession)
        let clientVM = HotRopeJumpViewModel(p2pSession: net.clientSession)
        defer {
            hostVM.leaveMatch()
            clientVM.leaveMatch()
        }

        net.clientSession.onPartyMatchStarted = { payload in
            clientVM.attachAsMultiplayerClient(payload)
        }

        hostVM.startMultiplayerAsHost(leadInMs: 40, seed: 8888)

        try await waitUntil(timeoutSeconds: 2.0) {
            hostVM.phase == .playing && clientVM.phase == .playing
        }

        // Client taps Jump -> Host must see Client jump cleanly!
        clientVM.handleJumpTap()
        // Host taps Jump -> Client must see Host jump cleanly!
        hostVM.handleJumpTap()

        try await waitUntil(timeoutSeconds: 1.5) {
            let hostSeesClientJump = (hostVM.jumpers.first(where: { $0.id == "client-luigi" })?.lastJumpAtSeconds ?? -10) >= 0
            let clientSeesHostJump = (clientVM.jumpers.first(where: { $0.id == "host-mario" })?.lastJumpAtSeconds ?? -10) >= 0
            return hostSeesClientJump && clientSeesHostJump
        }

        // Wait for the first rope swing (~0.9s) and verify Client ALSO sees Host's AI Bots jump (no longer frozen statues!)
        try await waitUntil(timeoutSeconds: 2.5) {
            clientVM.jumpers.contains { $0.isBot && ($0.lastJumpAtSeconds >= 0 || $0.height > 0.02) }
        }
    }

    // MARK: - 4. Timber!: Live Multiplayer Chop Progress & Standings Sync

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

    // MARK: - 5. Wanted!: Synchronized Board, Target & Race-Free Winner Resolution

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

        net.clientSession.onMatchStarted = { epoch, config, deck, standings in
            clientVM.attachAsMultiplayerClient(epoch: epoch, config: config, deck: deck, initialStandings: standings)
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

    // MARK: - 6. Mathletics: Zero-Latency Live Score Sync & Strictly Joined Players Only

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

        // Strictly ONLY the 2 joined human players — ZERO AI bots!
        XCTAssertEqual(hostVM.standings.count, 2, "Only joined players must appear on Host Mathletics track")
        XCTAssertEqual(clientVM.standings.count, 2, "Only joined players must appear on Client Mathletics track")
        XCTAssertEqual(hostVM.maxDurationSeconds, 60.0)
        XCTAssertEqual(clientVM.maxDurationSeconds, 60.0)

        // Identical deterministic starting question across Host and Client
        XCTAssertEqual(
            hostVM.engine.currentQuestion,
            clientVM.engine.currentQuestion,
            "Host and Client must receive identical deterministic Mathletics questions"
        )

        // Measure end-to-end sync latency when Client types answer & taps ENTER!
        let syncStart = MonotonicClock.nowSeconds()
        for ch in String(clientVM.engine.currentQuestion.answer) {
            if let d = Int(String(ch)) { clientVM.tapDigit(d) }
        }
        clientVM.submitCurrentInput()

        // Client's own bar updates at 0ms locally!
        XCTAssertEqual(clientVM.localProgress?.score, 1)

        try await waitUntil(timeoutSeconds: 1.5) {
            (hostVM.standings.first(where: { $0.playerId == "client-luigi" })?.score ?? 0) == 1
        }
        let syncLatencyMs = (MonotonicClock.nowSeconds() - syncStart) * 1000.0
        XCTAssertLessThan(syncLatencyMs, 250.0, "Mathletics answer sync should complete with near-zero latency (took \(syncLatencyMs)ms)")

        // Host answers 3 right; Client answers 1 more right + 1 wrong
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
        // Submit an intentional wrong answer on Client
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

    // MARK: - 7. Clock Sync Resilience Against Multi-Day Uptime Skew

    func testUnsyncedClockWithFiveDayUptimeSkewDoesNotStallClient() async {
        let sync = ClockSynchronizer()
        let nowMs: Int64 = 12_000_000 // Device B uptime ~3.3 hours
        let fiveDaysAheadHostMs: Int64 = nowMs + 432_000_000 // Device A uptime ~5 days ahead!
        let fiveDaysBehindHostMs: Int64 = nowMs - 432_000_000

        // Unsynced clock must immediately fall back to `nowMs + leadInMs` instead of stalling 5 days!
        let localFromAhead = await sync.safeLocalStartMs(hostStartUptimeMs: fiveDaysAheadHostMs, leadInMs: 800, nowMs: nowMs)
        XCTAssertEqual(localFromAhead, nowMs + 800)

        let localFromBehind = await sync.safeLocalStartMs(hostStartUptimeMs: fiveDaysBehindHostMs, leadInMs: 800, nowMs: nowMs)
        XCTAssertEqual(localFromBehind, nowMs + 800)

        // Once synced with exact +5000ms offset, conversion uses real NTP offset accurately!
        _ = await sync.recordSample(clientSendMs: 1_000, hostRecvMs: 6_005, hostSendMs: 6_005, clientRecvMs: 1_010)
        let syncedStart = await sync.safeLocalStartMs(hostStartUptimeMs: nowMs + 5_000 + 800, leadInMs: 800, nowMs: nowMs)
        XCTAssertEqual(syncedStart, nowMs + 800)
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
