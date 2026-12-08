import Foundation
import XCTest
@testable import Minigames

/// End-to-end automated multiplayer synchronization test suite!
/// Wires real Host and Client `P2PMultiplayerSession` + ViewModel pairs together over
/// actual JSON-encoded `WireMessage` bytes to validate chop progress sync, target/winner
/// arbitration, live math score sync, and clock-skew resilience.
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
