import XCTest
@testable import Minigames

private actor PartyFinishRecorder {
    private(set) var calls: [(UInt64, [PartyPlayerStanding])] = []

    func record(epoch: UInt64, standings: [PartyPlayerStanding]) {
        calls.append((epoch, standings))
    }

    func count() -> Int { calls.count }
    func first() -> (UInt64, [PartyPlayerStanding])? { calls.first }
}

final class PartyMinigamesTests: XCTestCase {
    // MARK: - Playable Characters (Mario, Luigi, Peach, Yoshi)

    func testAllFourPlayableCharactersRenderCrispPortraits() {
        XCTAssertEqual(PlayableCharacter.allCases, [.mario, .luigi, .peach, .yoshi])
        for character in PlayableCharacter.allCases {
            XCTAssertEqual(character.otherCharacters.count, 3)
            XCTAssertFalse(character.otherCharacters.contains(character))

            let portrait = CharacterSpriteRenderer.renderPortrait(for: character, size: 256)
            XCTAssertEqual(Int(portrait.size.width), 256)
            XCTAssertEqual(Int(portrait.size.height), 256)
            XCTAssertNotNil(portrait.pngData(), "Portrait PNG should encode for \(character.displayName)")
        }

        // Starter Wanted! specs should use Mario, Luigi, Peach, and Yoshi
        XCTAssertEqual(BuiltinMascotRenderer.specs.count, 4)
        XCTAssertEqual(BuiltinMascotRenderer.specs.map(\.character), [.mario, .luigi, .peach, .yoshi])
    }

    // MARK: - Hot Rope Jump

    func testHotRopeJumpIsDeterministicAndEvaluatesSafeJumpsVsSinge() {
        let engineA = HotRopeJumpEngine(seed: 0xFACE_B00C_1234_5678)
        let engineB = HotRopeJumpEngine(seed: 0xFACE_B00C_1234_5678)

        for step in 0..<200 {
            let t = Double(step) * 0.13
            XCTAssertEqual(engineA.ropeState(at: t), engineB.ropeState(at: t))
        }

        // Find first exact ground strike moment
        var strikeSnapshot: RopeSnapshot?
        for ms in 0..<2500 {
            let snap = engineA.ropeState(at: Double(ms) / 1000.0)
            if snap.isStrikeZone {
                strikeSnapshot = snap
                break
            }
        }
        guard let strike = strikeSnapshot else {
            XCTFail("Expected rope strike zone within first 2.5 seconds")
            return
        }

        var grounded = HotRopeJumperState(
            id: "p1", displayName: "Mario", character: .mario, isBot: false, slotX: 0.3, botSkillSwings: 99
        )
        XCTAssertTrue(HotRopeJumpEngine.isSinged(jumper: grounded, rope: strike), "Grounded jumper should get singed at strike zone")

        // Jumping cleanly clears the fiery rope
        XCTAssertTrue(HotRopeJumpEngine.triggerJump(&grounded))
        for _ in 0..<12 {
            HotRopeJumpEngine.stepJumperPhysics(&grounded, dt: 0.016)
        }
        XCTAssertGreaterThan(grounded.height, HotRopeJumpEngine.ropeClearanceHeight)
        XCTAssertFalse(HotRopeJumpEngine.isSinged(jumper: grounded, rope: strike), "Airborne jumper above clearance height must clear rope safely")
    }

    // MARK: - Snowball Bumpers (Mario Party Bumper Balls Physics)

    func testSnowballSummitMarioPartyBumperPhysicsAndCliffElimination() {
        let roster = [
            PartyPlayerStanding(playerId: "p1", displayName: "Mario", character: .mario, isBot: false),
            PartyPlayerStanding(playerId: "p2", displayName: "Luigi", character: .luigi, isBot: false)
        ]
        var engine = SnowballSummitEngine(seed: 777, roster: roster)
        XCTAssertTrue(engine.projectiles.isEmpty, "Bumper Balls mode must never spawn projectiles")
        XCTAssertLessThanOrEqual(SnowballSummitEngine.maxRollSpeed, 0.55, "Rolling speed must be calm and controllable like Mario Party Bumper Balls")

        // 1. Verify weighted Mario Party momentum build-up (not instant max speed on first tick!)
        let p1Start = engine.players[0]
        let p2Start = engine.players[1]
        let toP2X = p2Start.x - p1Start.x
        let toP2Y = p2Start.y - p1Start.y
        let toP2Dist = max(0.001, hypot(toP2X, toP2Y))
        let dirX = toP2X / toP2Dist
        let dirY = toP2Y / toP2Dist

        _ = engine.step(dt: 0.02, humanInputs: ["p1": (dx: dirX, dy: dirY)])
        let speedAfterOneTick = hypot(engine.players[0].vx, engine.players[0].vy)
        XCTAssertLessThan(speedAfterOneTick, 0.05, "Bumper ball must build momentum gradually instead of snapping to top speed")

        // Build speed for 0.30s then release stick briefly to verify low-friction icy coasting glide
        for _ in 0..<14 {
            _ = engine.step(dt: 0.02, humanInputs: ["p1": (dx: dirX, dy: dirY)])
        }
        let speedBeforeCoast = hypot(engine.players[0].vx, engine.players[0].vy)
        XCTAssertGreaterThan(speedBeforeCoast, 0.14)
        for _ in 0..<5 {
            _ = engine.step(dt: 0.02, humanInputs: [:])
        }
        let speedDuringCoast = hypot(engine.players[0].vx, engine.players[0].vy)
        XCTAssertGreaterThan(speedDuringCoast, speedBeforeCoast * 0.65, "Ball must glide smoothly on icy snow when releasing controls")
        XCTAssertLessThan(speedDuringCoast, speedBeforeCoast, "Icy drag must gradually slow a coasting ball")

        // 2. Drive p1 steadily into stationary p2 and verify Mario Party Active Ramming Advantage!
        var bumped = false
        for _ in 0..<180 {
            let p1 = engine.players[0]
            let p2 = engine.players[1]
            let dx = p2.x - p1.x
            let dy = p2.y - p1.y
            let d = max(0.001, hypot(dx, dy))
            let res = engine.step(dt: 0.02, humanInputs: ["p1": (dx: dx / d, dy: dy / d)])
            if !res.impactPoints.isEmpty {
                bumped = true
                break
            }
        }
        XCTAssertTrue(bumped, "Rolling into a rival must trigger a bumper collision impact")
        XCTAssertTrue(engine.projectiles.isEmpty, "Bumper collision must never spawn projectiles")
        let rammerRecoilSpeed = hypot(engine.players[0].vx, engine.players[0].vy)
        let victimKnockbackSpeed = hypot(engine.players[1].vx, engine.players[1].vy)
        XCTAssertGreaterThan(victimKnockbackSpeed, 0.40, "Bumped stationary rival must receive strong Mario Party knockback")
        XCTAssertLessThanOrEqual(victimKnockbackSpeed, SnowballSummitEngine.maxBumpSpeed + 0.05, "Knockback speed must remain readable and bounded")
        XCTAssertGreaterThan(victimKnockbackSpeed, rammerRecoilSpeed * 1.8, "Active rammer must transfer dominant momentum to stationary rival while staying in control")
        XCTAssertEqual(engine.players[1].lastHitByPlayerId, "p1")

        // 3. Verify genuine knockout WITHOUT p2 helping: p2 actively counter-steers FULL INWARD
        //    on every tick after being hit, and p1's ram MUST still blast p2 clean off the cliff!
        var p2Eliminated = !engine.players[1].isAlive
        if !p2Eliminated {
            for _ in 0..<180 {
                let p1 = engine.players[0]
                let p2 = engine.players[1]
                let rad2 = max(0.001, hypot(p2.x, p2.y))
                // p2 fights for survival by steering straight back toward center!
                let p2Save = (dx: -p2.x / rad2, dy: -p2.y / rad2)
                // p1 keeps pressing into p2 if needed while staying safely inside the rim
                let toX = p2.x - p1.x
                let toY = p2.y - p1.y
                let d12 = max(0.001, hypot(toX, toY))
                let p1Rad = hypot(p1.x, p1.y)
                let p1Move = p1Rad > 0.72
                    ? (dx: -p1.x / max(0.001, p1Rad), dy: -p1.y / max(0.001, p1Rad))
                    : (dx: toX / d12, dy: toY / d12)

                let res = engine.step(dt: 0.02, humanInputs: ["p1": p1Move, "p2": p2Save])
                if res.eliminatedPlayerIds.contains("p2") {
                    p2Eliminated = true
                    break
                }
            }
        }
        XCTAssertTrue(p2Eliminated, "Ramming a rival must knock them off the cliff even while they actively counter-steer inward")
        XCTAssertFalse(engine.players[1].isAlive)
        XCTAssertEqual(engine.players[0].knockouts, 1, "Last bumper attacker must be awarded +1 KO")

        // 4. Verify a live 4-player match (1 human + 3 AI bots) produces decisive cliff KOs cleanly
        let partyRoster = [
            PartyPlayerStanding(playerId: "human", displayName: "Mario", character: .mario, isBot: false),
            PartyPlayerStanding(playerId: "bot-0", displayName: "Luigi", character: .luigi, isBot: true),
            PartyPlayerStanding(playerId: "bot-1", displayName: "Peach", character: .peach, isBot: true),
            PartyPlayerStanding(playerId: "bot-2", displayName: "Yoshi", character: .yoshi, isBot: true)
        ]
        var partyEngine = SnowballSummitEngine(seed: 2026, roster: partyRoster)
        for _ in 0..<1000 { // up to 20s of real match time
            let alive = partyEngine.players.filter(\.isAlive)
            if alive.count <= 1 { break }
            var inputs: [String: (dx: Double, dy: Double)] = [:]
            if let me = partyEngine.players.first(where: { $0.id == "human" && $0.isAlive }) {
                let dc = hypot(me.x, me.y)
                if dc > partyEngine.currentArenaRadius * 0.74 {
                    inputs["human"] = (-me.x / max(0.001, dc), -me.y / max(0.001, dc))
                } else if let target = alive.filter({ $0.id != "human" }).max(by: { hypot($0.x, $0.y) < hypot($1.x, $1.y) }) {
                    let dx = target.x - me.x
                    let dy = target.y - me.y
                    let d = max(0.001, hypot(dx, dy))
                    inputs["human"] = (dx / d, dy / d)
                }
            }
            _ = partyEngine.step(dt: 0.02, humanInputs: inputs)
        }
        let eliminatedCount = partyEngine.players.filter { !$0.isAlive }.count
        let totalKOs = partyEngine.players.reduce(0) { $0 + $1.knockouts }
        XCTAssertGreaterThanOrEqual(eliminatedCount, 2, "4-player Bumper Balls match must reliably knock rivals off the cliff")
        XCTAssertGreaterThanOrEqual(totalKOs, 2, "Cliff eliminations from bumps must award real KO credits")
    }

    @MainActor
    func testAllSixGamesBeginWithThreeSecondCountdown() {
        let appState = AppState()

        appState.wantedViewModel.startSoloArcade()
        if case .readyLeadIn = appState.wantedViewModel.phase {
            XCTAssertEqual(appState.wantedViewModel.countdownNumber, 3)
            XCTAssertTrue(appState.wantedViewModel.isInitialCountdown)
        } else {
            XCTFail("Wanted! must start with 3-second countdown")
        }
        appState.wantedViewModel.leaveMatch()

        appState.timberViewModel.startSoloSprint()
        XCTAssertEqual(appState.timberViewModel.phase, .readyLeadIn)
        XCTAssertEqual(appState.timberViewModel.countdownNumber, 3)
        appState.timberViewModel.leaveMatch()

        appState.hotRopeJumpViewModel.startSolo()
        XCTAssertEqual(appState.hotRopeJumpViewModel.phase, .readyLeadIn)
        XCTAssertEqual(appState.hotRopeJumpViewModel.countdownNumber, 3)
        appState.hotRopeJumpViewModel.leaveMatch()

        appState.snowballSummitViewModel.startSolo()
        XCTAssertEqual(appState.snowballSummitViewModel.phase, .readyLeadIn)
        XCTAssertEqual(appState.snowballSummitViewModel.countdownNumber, 3)
        appState.snowballSummitViewModel.leaveMatch()

        appState.booksquirmViewModel.startSolo()
        XCTAssertEqual(appState.booksquirmViewModel.phase, .readyLeadIn)
        XCTAssertEqual(appState.booksquirmViewModel.countdownNumber, 3)
        appState.booksquirmViewModel.leaveMatch()

        appState.mathleticsViewModel.startSolo()
        XCTAssertEqual(appState.mathleticsViewModel.phase, .readyLeadIn)
        XCTAssertEqual(appState.mathleticsViewModel.countdownNumber, 3)
        appState.mathleticsViewModel.leaveMatch()
    }

    // MARK: - Booksquirm

    func testBooksquirmPagesAreValidAndSlamSeparatesSafeVsSquishedPlayers() {
        let seed: UInt64 = 0xB00C_5001
        for pageNum in 1...12 {
            let pageA = BooksquirmEngine.generatePage(pageNumber: pageNum, seed: seed)
            let pageB = BooksquirmEngine.generatePage(pageNumber: pageNum, seed: seed)
            XCTAssertEqual(pageA, pageB, "Booksquirm page \(pageNum) must be 100% deterministic")
            XCTAssertFalse(pageA.holes.isEmpty, "Page \(pageNum) must contain at least one safe cut-out hole")

            for hole in pageA.holes {
                XCTAssertGreaterThanOrEqual(hole.x, 0.14)
                XCTAssertLessThanOrEqual(hole.x, 0.86)
                XCTAssertGreaterThanOrEqual(hole.y, 0.14)
                XCTAssertLessThanOrEqual(hole.y, 0.86)
                XCTAssertGreaterThan(hole.radius, 0.06)
            }
        }

        // Verify slam keeps player inside cut-out hole alive and squishes player standing outside!
        let roster = [
            PartyPlayerStanding(playerId: "safe", displayName: "Peach", character: .peach, isBot: false),
            PartyPlayerStanding(playerId: "risk", displayName: "Yoshi", character: .yoshi, isBot: false)
        ]
        var engine = BooksquirmEngine(seed: 12345, roster: roster)
        let targetHole = engine.currentPage.holes[0]

        // Pick a guaranteed unsafe corner point outside every hole on page 1
        let corners: [(Double, Double)] = [(0.09, 0.11), (0.91, 0.11), (0.09, 0.89), (0.91, 0.89)]
        let unsafeSpot = corners.first { !engine.isPointSafe($0.0, $0.1) } ?? (0.09, 0.11)

        var slammed = false
        var eliminated: [String] = []
        var survived: [String] = []

        for _ in 0..<240 {
            let safeP = engine.players[0]
            let riskP = engine.players[1]
            let dxSafe = targetHole.x - safeP.x
            let dySafe = targetHole.y - safeP.y
            let dSafe = max(0.001, hypot(dxSafe, dySafe))
            let safeInput = dSafe > 0.02 ? (dxSafe / dSafe, dySafe / dSafe) : (0.0, 0.0)

            let dxRisk = unsafeSpot.0 - riskP.x
            let dyRisk = unsafeSpot.1 - riskP.y
            let dRisk = max(0.001, hypot(dxRisk, dyRisk))
            let riskInput = dRisk > 0.02 ? (dxRisk / dRisk, dyRisk / dRisk) : (0.0, 0.0)

            let step = engine.step(dt: 0.02, humanInputs: ["safe": safeInput, "risk": riskInput])
            if step.didSlamPage {
                slammed = true
                eliminated = step.eliminatedPlayerIds
                survived = step.survivedPlayerIds
                break
            }
        }

        XCTAssertTrue(slammed, "Page 1 should slam within its flip duration")
        XCTAssertTrue(survived.contains("safe"), "Player standing inside cut-out hole must survive slam")
        XCTAssertTrue(eliminated.contains("risk"), "Player outside cut-out holes must be squished & eliminated")
        XCTAssertTrue(engine.players[0].isAlive)
        XCTAssertEqual(engine.players[0].pagesSurvived, 1)
        XCTAssertFalse(engine.players[1].isAlive)
        XCTAssertTrue(engine.players[1].isSquished)
    }

    // MARK: - PartySurvivalArbiter Concurrency

    func testPartySurvivalArbiterConcurrencyEmitsExactlyOneFinishWithCorrectPodium() async throws {
        let arbiter = PartySurvivalArbiter()
        let recorder = PartyFinishRecorder()
        await arbiter.setFinishedHandler { epoch, standings in
            await recorder.record(epoch: epoch, standings: standings)
        }

        let roster = [
            PartyPlayerStanding(playerId: "p-mario", displayName: "Mario", character: .mario),
            PartyPlayerStanding(playerId: "p-luigi", displayName: "Luigi", character: .luigi),
            PartyPlayerStanding(playerId: "p-peach", displayName: "Peach", character: .peach),
            PartyPlayerStanding(playerId: "p-yoshi", displayName: "Yoshi", character: .yoshi)
        ]
        _ = await arbiter.startMatch(epoch: 555, roster: roster)

        // Storm 48 concurrent elimination attempts for Luigi, Peach, and Yoshi — Mario stays alive!
        let doomed: [(String, Int, Int)] = [
            ("p-luigi", 4_000, 3),
            ("p-peach", 7_500, 6),
            ("p-yoshi", 11_200, 10)
        ]

        await withTaskGroup(of: Void.self) { group in
            for burst in 0..<48 {
                let target = doomed[burst % doomed.count]
                group.addTask {
                    _ = await arbiter.reportElimination(
                        epoch: 555,
                        playerId: target.0,
                        survivedMs: target.1,
                        score: target.2,
                        finishWhenOneLeft: true
                    )
                }
            }
        }

        let finishCount = await recorder.count()
        XCTAssertEqual(finishCount, 1, "PartySurvivalArbiter must emit strictly one match finish under concurrency")

        let maybeFirst = await recorder.first()
        let (finishedEpoch, finalStandings) = try XCTUnwrap(maybeFirst)
        XCTAssertEqual(finishedEpoch, 555)
        XCTAssertEqual(finalStandings.first?.playerId, "p-mario", "Sole surviving player must place 1st")
        XCTAssertTrue(finalStandings.first?.isAlive ?? false)
    }
}
