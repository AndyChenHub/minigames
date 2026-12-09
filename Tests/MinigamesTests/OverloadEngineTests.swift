import XCTest
@testable import Minigames

private actor OverloadFinishRecorder {
    private(set) var snapshots: [OverloadStateSnapshot] = []
    private(set) var finishes: [(UInt64, OverloadTeamSummary)] = []

    func recordSnapshot(_ snap: OverloadStateSnapshot) {
        snapshots.append(snap)
    }

    func recordFinish(epoch: UInt64, summary: OverloadTeamSummary) {
        finishes.append((epoch, summary))
    }

    func finishCount() -> Int { finishes.count }
    func lastFinish() -> (UInt64, OverloadTeamSummary)? { finishes.last }
}

final class OverloadEngineTests: XCTestCase {
    private func samplePlayers(count: Int) -> [PlayerProfile] {
        let chars = PlayableCharacter.allCases
        return (0..<count).map { index in
            PlayerProfile(
                id: "p\(index + 1)",
                displayName: "Crew\(index + 1)",
                character: chars[index % chars.count],
                isHost: index == 0
            )
        }
    }

    func testCatalogHas32UniqueModulesAndBalancedSubsystems() {
        let modules = OverloadCatalog.modules
        XCTAssertEqual(modules.count, 32)
        XCTAssertEqual(modules.map(\.id), Array(UInt8(0)..<UInt8(32)))
        XCTAssertEqual(Set(modules.map(\.name)).count, 32, "Every module name must be unique for shout-outs")

        for accent in OverloadModuleAccent.allCases {
            let count = modules.filter { $0.accent == accent }.count
            XCTAssertEqual(count, 8, "Subsystem \(accent.rawValue) should contain 8 modules")
        }

        for spec in modules {
            XCTAssertFalse(spec.name.isEmpty)
            XCTAssertFalse(spec.symbolName.isEmpty)
            XCTAssertNotEqual(spec.symbolName, "sparkles")
        }
    }

    func testEightPlayerPanelDealHasZeroDuplicatesAndFullCoverage() {
        var rng = SplitMix64(seed: 0x0102_0304_0506_0708)
        let ids = (1...8).map { "player-\($0)" }
        let assignments = OverloadRules.dealPanels(for: ids, rng: &rng)
        XCTAssertEqual(assignments.count, 8)

        var seenControls: Set<UInt8> = []
        for assignment in assignments {
            XCTAssertEqual(assignment.controlIds.count, 4)
            for cid in assignment.controlIds {
                XCTAssertTrue(seenControls.insert(cid).inserted, "Duplicate control \(cid) dealt across players")
            }
        }
        XCTAssertEqual(seenControls.count, 32)
    }

    func testSoloDealProvidesSixUniqueModulesAndDeduplicatesPlayerIds() {
        let duplicateRoster = [
            PlayerProfile(id: "dup", displayName: "Mario", character: .mario, isHost: true),
            PlayerProfile(id: "dup", displayName: "Clone", character: .luigi, isHost: false)
        ]
        let engine = OverloadEngine(
            epoch: 1,
            config: .standard,
            seed: 4242,
            startHostMs: 10_000,
            players: duplicateRoster
        )
        let snap = engine.currentSnapshot()
        XCTAssertEqual(snap.assignments.count, 1)
        XCTAssertEqual(snap.assignments[0].controlIds.count, 6)
        XCTAssertEqual(Set(snap.assignments[0].controlIds).count, 6)
        XCTAssertEqual(snap.directives.count, 1, "Normal solo starts with 1 warm-up directive")

        let hardEngine = OverloadEngine(
            epoch: 2,
            config: OverloadConfig(difficulty: 2, targetSectors: 5),
            seed: 4242,
            startHostMs: 10_000,
            players: samplePlayers(count: 1)
        )
        XCTAssertEqual(hardEngine.currentSnapshot().directives.count, 2, "Hard solo starts with 2 active directives")
    }

    func testDirectivesNeverGenerateNoOpTargetsAndAreDeterministic() {
        let players = samplePlayers(count: 4)
        var a = OverloadEngine(epoch: 7, config: .standard, seed: 99_111, startHostMs: 5_000, players: players)
        let b = OverloadEngine(epoch: 7, config: .standard, seed: 99_111, startHostMs: 5_000, players: players)
        XCTAssertEqual(a.currentSnapshot(), b.currentSnapshot())

        for step in 0..<25 {
            let snap = a.currentSnapshot()
            for dir in snap.directives {
                let spec = OverloadCatalog.module(for: dir.controlId)
                let current = snap.controlValues[dir.controlId] ?? 0
                if spec.kind == .press {
                    XCTAssertEqual(dir.targetValue, 1)
                } else {
                    XCTAssertNotEqual(dir.targetValue, current, "Step \(step): directive for \(spec.name) must differ from current state")
                }
            }
            guard let first = snap.directives.first else { break }
            _ = a.applyAction(
                senderPlayerId: first.ownerPlayerId,
                controlId: first.controlId,
                newValue: first.targetValue,
                nowHostMs: 5_200 + Int64(step) * 200
            )
            if a.isFinished { break }
        }
    }

    func testArbiterRejectsWrongEpochForgedSenderAndReplaySequence() async throws {
        let arbiter = OverloadCoopArbiter()
        let recorder = OverloadFinishRecorder()
        await arbiter.setHandlers(
            onStateSync: { snap in await recorder.recordSnapshot(snap) },
            onMatchFinished: { epoch, summary in await recorder.recordFinish(epoch: epoch, summary: summary) }
        )

        let players = samplePlayers(count: 3)
        let start = await arbiter.startMatch(
            epoch: 12,
            config: OverloadConfig(difficulty: 1, targetSectors: 0),
            seed: 777,
            hostStartUptimeMs: 1_000,
            players: players
        )
        let directive = try XCTUnwrap(start.initialSnapshot.directives.first)
        let otherPlayer = try XCTUnwrap(players.first { $0.id != directive.ownerPlayerId })

        // Wrong epoch rejected
        let wrongEpoch = await arbiter.submitAction(
            OverloadActionPayload(epoch: 11, seq: 1, playerId: directive.ownerPlayerId, controlId: directive.controlId, newValue: directive.targetValue, clientActionHostMs: 1_500),
            senderId: directive.ownerPlayerId,
            nowHostMs: 1_500
        )
        XCTAssertNil(wrongEpoch)

        // Forged senderId mismatch rejected
        let forged = await arbiter.submitAction(
            OverloadActionPayload(epoch: 12, seq: 1, playerId: directive.ownerPlayerId, controlId: directive.controlId, newValue: directive.targetValue, clientActionHostMs: 1_500),
            senderId: otherPlayer.id,
            nowHostMs: 1_500
        )
        XCTAssertNil(forged)

        // Valid sequence 2 accepted
        let accepted = await arbiter.submitAction(
            OverloadActionPayload(epoch: 12, seq: 2, playerId: directive.ownerPlayerId, controlId: directive.controlId, newValue: directive.targetValue, clientActionHostMs: 1_500),
            senderId: directive.ownerPlayerId,
            nowHostMs: 1_500
        )
        let validTransition = try XCTUnwrap(accepted)
        XCTAssertEqual(validTransition.snapshot.totalFixes, 1)
        XCTAssertGreaterThan(validTransition.snapshot.version, start.initialSnapshot.version)

        // Duplicate seq (2) and older seq (1) rejected
        let replay = await arbiter.submitAction(
            OverloadActionPayload(epoch: 12, seq: 2, playerId: directive.ownerPlayerId, controlId: directive.controlId, newValue: 1, clientActionHostMs: 1_600),
            senderId: directive.ownerPlayerId,
            nowHostMs: 1_600
        )
        XCTAssertNil(replay)
        let stale = await arbiter.submitAction(
            OverloadActionPayload(epoch: 12, seq: 1, playerId: directive.ownerPlayerId, controlId: directive.controlId, newValue: 1, clientActionHostMs: 1_700),
            senderId: directive.ownerPlayerId,
            nowHostMs: 1_700
        )
        XCTAssertNil(stale)
    }

    func testHullInvulnerabilityWindowPreventsSimultaneousExpiryWipe() async throws {
        let arbiter = OverloadCoopArbiter()
        let players = samplePlayers(count: 4)
        let start = await arbiter.startMatch(
            epoch: 3,
            config: OverloadConfig(difficulty: 1, targetSectors: 5),
            seed: 555,
            hostStartUptimeMs: 10_000,
            players: players
        )
        XCTAssertEqual(start.initialSnapshot.directives.count, 4)
        let deadline = try XCTUnwrap(start.initialSnapshot.directives.map(\.deadlineHostMs).max())

        // All 4 directives expire simultaneously -> strictly 1 shield deducted
        let maybeFirstHit = await arbiter.tickExpirations(epoch: 3, nowHostMs: deadline)
        let firstHit = try XCTUnwrap(maybeFirstHit)
        XCTAssertEqual(firstHit.snapshot.shields, 2)
        XCTAssertNil(firstHit.summary)

        // Another expiry cycle after the 0.9s window deducts a second shield
        let nextDeadline = try XCTUnwrap(firstHit.snapshot.directives.map(\.deadlineHostMs).max())
        XCTAssertGreaterThan(nextDeadline, deadline + OverloadRules.hullInvulnerabilityMs)
        let maybeSecondHit = await arbiter.tickExpirations(epoch: 3, nowHostMs: nextDeadline)
        let secondHit = try XCTUnwrap(maybeSecondHit)
        XCTAssertEqual(secondHit.snapshot.shields, 1)
        XCTAssertNil(secondHit.summary)
    }

    func testHullInvulnerabilityBlocksSecondExpiryWithin900Ms() throws {
        var engine = OverloadEngine(
            epoch: 4,
            config: OverloadConfig(difficulty: 2, targetSectors: 5),
            seed: 2026,
            startHostMs: 1_000,
            players: samplePlayers(count: 2)
        )
        // Stagger second directive deadline by solving the first at +400ms (< 900ms grace window).
        let firstDir = try XCTUnwrap(engine.currentSnapshot().directives.first)
        _ = engine.applyAction(
            senderPlayerId: firstDir.ownerPlayerId,
            controlId: firstDir.controlId,
            newValue: firstDir.targetValue,
            nowHostMs: 1_400
        )
        let sorted = engine.currentSnapshot().directives.sorted { $0.deadlineHostMs < $1.deadlineHostMs }
        XCTAssertEqual(sorted.count, 2)
        let gap = sorted[1].deadlineHostMs - sorted[0].deadlineHostMs
        XCTAssertEqual(gap, 400)

        let hit1 = try XCTUnwrap(engine.processExpirations(nowHostMs: sorted[0].deadlineHostMs))
        XCTAssertEqual(hit1.snapshot.shields, 2)

        let hit2 = try XCTUnwrap(engine.processExpirations(nowHostMs: sorted[1].deadlineHostMs))
        XCTAssertEqual(hit2.snapshot.shields, 2, "Second expiry inside 900ms window must not strip another shield")
    }

    func testMidMatchDisconnectReroutesOrphanedDirectivesWithFreshFuses() async throws {
        let arbiter = OverloadCoopArbiter()
        let players = samplePlayers(count: 3)
        let start = await arbiter.startMatch(
            epoch: 9,
            config: OverloadConfig(difficulty: 1, targetSectors: 5),
            seed: 808,
            hostStartUptimeMs: 20_000,
            players: players
        )
        let disconnectAt: Int64 = 25_000
        let expectedFuse = OverloadRules.fuseDurationMs(sector: 1, difficulty: 1, isSolo: false)

        let maybeTransition = await arbiter.removePlayer(playerId: "p2", nowHostMs: disconnectAt)
        let transition = try XCTUnwrap(maybeTransition)
        let snap = transition.snapshot
        XCTAssertGreaterThan(snap.version, start.initialSnapshot.version)
        XCTAssertEqual(snap.lastEvent?.kind, .reassigned)
        XCTAssertFalse(snap.assignments.contains { $0.playerId == "p2" })
        XCTAssertEqual(snap.directives.count, 2)

        let p2Controls = Set(start.initialSnapshot.assignments.first { $0.playerId == "p2" }?.controlIds ?? [])
        for dir in snap.directives {
            XCTAssertNotEqual(dir.viewerPlayerId, "p2")
            XCTAssertNotEqual(dir.ownerPlayerId, "p2")
            XCTAssertFalse(p2Controls.contains(dir.controlId))
        }
        // Any directive originally owned by p2 was replaced with a full fuse anchored at disconnectAt.
        let newDirectives = snap.directives.filter { dir in
            !start.initialSnapshot.directives.contains { $0.id == dir.id }
        }
        for replacement in newDirectives {
            XCTAssertEqual(replacement.issuedHostMs, disconnectAt)
            XCTAssertEqual(replacement.deadlineHostMs, disconnectAt + expectedFuse)
        }
    }

    func testFlawlessSectorRestoresShieldCappedAtMaxAndDamagedSectorDoesNot() throws {
        var engine = OverloadEngine(
            epoch: 5,
            config: OverloadConfig(difficulty: 1, targetSectors: 0),
            seed: 314,
            startHostMs: 1_000,
            players: samplePlayers(count: 1)
        )
        var now: Int64 = 1_100

        // Clear Sector 1 flawlessly while already at max shields -> remains capped at 3
        while engine.currentSnapshot().sector == 1 {
            let dir = try XCTUnwrap(engine.currentSnapshot().directives.first)
            _ = engine.applyAction(senderPlayerId: dir.ownerPlayerId, controlId: dir.controlId, newValue: dir.targetValue, nowHostMs: now)
            now += 100
        }
        XCTAssertEqual(engine.currentSnapshot().sector, 2)
        XCTAssertEqual(engine.currentSnapshot().shields, OverloadRules.maxShields)

        // Take 1 hit in Sector 2 then finish Sector 2 -> damaged sector does NOT regen shield
        let s2Deadline = try XCTUnwrap(engine.nextDirectiveDeadlineHostMs())
        _ = engine.processExpirations(nowHostMs: s2Deadline)
        XCTAssertEqual(engine.currentSnapshot().shields, 2)
        now = s2Deadline + 100

        while engine.currentSnapshot().sector == 2 {
            let dir = try XCTUnwrap(engine.currentSnapshot().directives.first)
            _ = engine.applyAction(senderPlayerId: dir.ownerPlayerId, controlId: dir.controlId, newValue: dir.targetValue, nowHostMs: now)
            now += 100
        }
        XCTAssertEqual(engine.currentSnapshot().sector, 3)
        XCTAssertEqual(engine.currentSnapshot().shields, 2)

        // Clear Sector 3 flawlessly -> shield regenerates back to 3
        while engine.currentSnapshot().sector == 3 {
            let dir = try XCTUnwrap(engine.currentSnapshot().directives.first)
            _ = engine.applyAction(senderPlayerId: dir.ownerPlayerId, controlId: dir.controlId, newValue: dir.targetValue, nowHostMs: now)
            now += 100
        }
        XCTAssertEqual(engine.currentSnapshot().sector, 4)
        XCTAssertEqual(engine.currentSnapshot().shields, 3)
    }

    func testFiveSectorVictoryAndMeltdownEmitStrictlyOnce() async throws {
        // 1. Victory path (5 Sectors)
        let winArbiter = OverloadCoopArbiter()
        let winRecorder = OverloadFinishRecorder()
        await winArbiter.setHandlers(
            onStateSync: { snap in await winRecorder.recordSnapshot(snap) },
            onMatchFinished: { epoch, summary in await winRecorder.recordFinish(epoch: epoch, summary: summary) }
        )

        var start = await winArbiter.startMatch(
            epoch: 21,
            config: OverloadConfig(difficulty: 1, targetSectors: 5),
            seed: 42,
            hostStartUptimeMs: 1_000,
            players: samplePlayers(count: 2)
        )
        var seqByPlayer: [String: UInt32] = [:]
        var now: Int64 = 1_100
        var latest = start.initialSnapshot
        var safety = 0

        while safety < 80 {
            safety += 1
            guard let dir = latest.directives.first else { break }
            let nextSeq = (seqByPlayer[dir.ownerPlayerId] ?? 0) + 1
            seqByPlayer[dir.ownerPlayerId] = nextSeq
            if let transition = await winArbiter.submitAction(
                OverloadActionPayload(epoch: 21, seq: nextSeq, playerId: dir.ownerPlayerId, controlId: dir.controlId, newValue: dir.targetValue, clientActionHostMs: now),
                senderId: dir.ownerPlayerId,
                nowHostMs: now
            ) {
                latest = transition.snapshot
                if transition.summary != nil { break }
            }
            now += 100
        }

        // Extra expiry ticks after finish cannot emit a second callback
        _ = await winArbiter.tickExpirations(epoch: 21, nowHostMs: now + 99_000)
        let winCount = await winRecorder.finishCount()
        let maybeWinResult = await winRecorder.lastFinish()
        let winResult = try XCTUnwrap(maybeWinResult)
        XCTAssertEqual(winCount, 1)
        XCTAssertEqual(winResult.0, 21)
        XCTAssertTrue(winResult.1.victory)
        XCTAssertEqual(winResult.1.sectorsCleared, 5)

        // 2. Meltdown path (0 shields)
        let loseArbiter = OverloadCoopArbiter()
        let loseRecorder = OverloadFinishRecorder()
        await loseArbiter.setHandlers(
            onStateSync: nil,
            onMatchFinished: { epoch, summary in await loseRecorder.recordFinish(epoch: epoch, summary: summary) }
        )
        start = await loseArbiter.startMatch(
            epoch: 22,
            config: OverloadConfig(difficulty: 2, targetSectors: 0),
            seed: 99,
            hostStartUptimeMs: 2_000,
            players: samplePlayers(count: 2)
        )
        var loseSnap = start.initialSnapshot
        for _ in 0..<3 {
            let deadline = try XCTUnwrap(loseSnap.directives.map(\.deadlineHostMs).max())
            let maybeHit = await loseArbiter.tickExpirations(epoch: 22, nowHostMs: deadline)
            let hit = try XCTUnwrap(maybeHit)
            loseSnap = hit.snapshot
        }
        await withTaskGroup(of: Void.self) { group in
            for i in 0..<6 {
                group.addTask {
                    _ = await loseArbiter.tickExpirations(epoch: 22, nowHostMs: 90_000 + Int64(i) * 1_000)
                }
            }
        }
        let loseCount = await loseRecorder.finishCount()
        let maybeLoseResult = await loseRecorder.lastFinish()
        let loseResult = try XCTUnwrap(maybeLoseResult)
        XCTAssertEqual(loseCount, 1)
        XCTAssertFalse(loseResult.1.victory)
        XCTAssertEqual(loseResult.1.shieldsRemaining, 0)
    }

    func testCrewAwardsAssignWorkhorseClutchSaverAndCoolestHead() {
        let stats = [
            OverloadPlayerStat(playerId: "p1", displayName: "Mario", character: .mario, fixes: 12, wrongTaps: 4, tightestMarginMs: 1_200),
            OverloadPlayerStat(playerId: "p2", displayName: "Luigi", character: .luigi, fixes: 7, wrongTaps: 2, tightestMarginMs: 240),
            OverloadPlayerStat(playerId: "p3", displayName: "Peach", character: .peach, fixes: 6, wrongTaps: 0, tightestMarginMs: 950)
        ]
        let awards = OverloadCrewAward.compute(from: stats)
        XCTAssertEqual(awards.count, 3)
        XCTAssertEqual(awards.first { $0.id == "workhorse" }?.player.playerId, "p1")
        XCTAssertEqual(awards.first { $0.id == "clutch" }?.player.playerId, "p2")
        XCTAssertEqual(awards.first { $0.id == "coolest" }?.player.playerId, "p3")
    }
}
