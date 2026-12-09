import XCTest
@testable import Minigames

final class WantedBoardEngineTests: XCTestCase {
    private let sampleDeck = ["face-a", "face-b", "face-c", "face-d", "face-e"]

    func testCrossDeviceDeterminismAcrossAllLevels() {
        for level in 1...14 {
            let seed: UInt64 = 100_000 + UInt64(level) * 7919
            let boardA = WantedBoardEngine(level: level, seed: seed, deckFaceIds: sampleDeck, targetFaceId: "face-c")
            let boardB = WantedBoardEngine(level: level, seed: seed, deckFaceIds: sampleDeck, targetFaceId: "face-c")

            XCTAssertEqual(boardA.entities, boardB.entities)
            XCTAssertEqual(boardA.targetEntityIndex, boardB.targetEntityIndex)

            for t in [0.0, 1.25, 7.891, 18.42] {
                for entity in boardA.entities {
                    XCTAssertEqual(boardA.pose(for: entity, at: t), boardB.pose(for: entity, at: t))
                }
                XCTAssertEqual(boardA.spotlights(at: t), boardB.spotlights(at: t))
            }
        }
    }

    func testTargetIsNeverCompletelyOccludedAtSpawn() {
        for level in 1...12 {
            for trial in 0..<8 {
                let seed = UInt64(level * 1000 + trial * 37 + 1)
                let board = WantedBoardEngine(
                    level: level,
                    seed: seed,
                    deckFaceIds: sampleDeck,
                    targetFaceId: "face-b"
                )
                let target = board.entities[board.targetEntityIndex]
                XCTAssertTrue(target.isTarget)
                XCTAssertEqual(target.faceId, "face-b")

                // Exactly one target on the board
                XCTAssertEqual(board.entities.filter(\.isTarget).count, 1)

                // Tapping the center of the target at t = 0 must ALWAYS succeed cleanly
                let targetPose = board.pose(for: target, at: 0.0)
                let hit = board.hitTest(normalizedX: targetPose.x, normalizedY: targetPose.y, at: 0.0)
                XCTAssertEqual(
                    hit,
                    .hitTarget(entityIndex: board.targetEntityIndex),
                    "Target was blocked on level \(level) trial \(trial)"
                )
            }
        }
    }

    func testEscalatingClutterUniformSizeAndCalmSpeed() {
        let lv1 = WantedLevelSpec.spec(for: 1)
        let lv2 = WantedLevelSpec.spec(for: 2)
        let lv4 = WantedLevelSpec.spec(for: 4)
        let lv6 = WantedLevelSpec.spec(for: 6)
        let lv7 = WantedLevelSpec.spec(for: 7)
        let lv10 = WantedLevelSpec.spec(for: 10)
        let lv14 = WantedLevelSpec.spec(for: 14)

        // Clutter increases steadily across levels
        XCTAssertLessThan(lv1.totalFaces, lv2.totalFaces)
        XCTAssertLessThan(lv2.totalFaces, lv4.totalFaces)
        XCTAssertLessThan(lv4.totalFaces, lv7.totalFaces)
        XCTAssertLessThan(lv7.totalFaces, lv10.totalFaces)

        // Stationary heavily cluttered levels exist (Lv.2, Lv.4, Lv.7, Lv.10)
        XCTAssertTrue(lv2.isStationary)
        XCTAssertTrue(lv4.isStationary)
        XCTAssertTrue(lv7.isStationary)
        XCTAssertTrue(lv10.isStationary)
        XCTAssertGreaterThanOrEqual(lv7.totalFaces, 100)
        XCTAssertGreaterThanOrEqual(lv10.totalFaces, 140)

        // Blackout spotlight stage remains active at Lv.6
        XCTAssertTrue(lv6.enableSpotlightDarkness)
        XCTAssertFalse(lv1.enableSpotlightDarkness)

        // Every single level & entity has the EXACT SAME enlarged face size and calm capped speed!
        for level in 1...16 {
            let spec = WantedLevelSpec.spec(for: level)
            XCTAssertEqual(spec.faceDiameterNormalized, WantedLevelSpec.uniformFaceDiameterNormalized, accuracy: 1e-9)
            XCTAssertGreaterThanOrEqual(spec.faceDiameterNormalized, 0.21)
            XCTAssertLessThanOrEqual(spec.motionSpeed, 0.13, "Speed should stay calm on level \(level)")

            let board = WantedBoardEngine(level: level, seed: UInt64(level * 41 + 7), deckFaceIds: sampleDeck, targetFaceId: "face-a")
            for entity in board.entities {
                XCTAssertEqual(entity.scaleFactor, 1.0, accuracy: 1e-9)
                let pose = board.pose(for: entity, at: 3.5)
                XCTAssertEqual(pose.diameter, WantedLevelSpec.uniformFaceDiameterNormalized, accuracy: 1e-9)
            }
        }

        // Endless scaling still grows clutter without speeding up
        XCTAssertGreaterThanOrEqual(lv14.totalFaces, lv6.totalFaces)
    }

    func testCompetitiveSpeedScoring() {
        let fastPoints = WantedScoring.pointsForFind(level: 3, reactionMs: 450, nextStreak: 1, timeLimitSeconds: 20)
        let slowPoints = WantedScoring.pointsForFind(level: 3, reactionMs: 5500, nextStreak: 1, timeLimitSeconds: 20)
        XCTAssertGreaterThan(fastPoints, slowPoints)

        let streakPoints = WantedScoring.pointsForFind(level: 3, reactionMs: 1000, nextStreak: 4, timeLimitSeconds: 20)
        let noStreakPoints = WantedScoring.pointsForFind(level: 3, reactionMs: 1000, nextStreak: 1, timeLimitSeconds: 20)
        XCTAssertGreaterThan(streakPoints, noStreakPoints)

        let higherLevel = WantedScoring.pointsForFind(level: 8, reactionMs: 1000, nextStreak: 1, timeLimitSeconds: 20)
        let lowerLevel = WantedScoring.pointsForFind(level: 1, reactionMs: 1000, nextStreak: 1, timeLimitSeconds: 20)
        XCTAssertGreaterThan(higherLevel, lowerLevel)
    }

    func testLevel1WarmupHasStrictlyZeroFaceOverlap() {
        for seed in UInt64(1)...UInt64(30) {
            let board = WantedBoardEngine(
                level: 1,
                seed: seed * 997,
                deckFaceIds: sampleDeck,
                targetFaceId: "face-a"
            )
            for i in 0..<board.entities.count {
                let poseA = board.pose(for: board.entities[i], at: 0.0)
                for j in (i + 1)..<board.entities.count {
                    let poseB = board.pose(for: board.entities[j], at: 0.0)
                    let dist = WantedBoardEngine.aspectDistance(
                        x1: poseA.x, y1: poseA.y,
                        x2: poseB.x, y2: poseB.y
                    )
                    let minAllowed = (poseA.diameter + poseB.diameter) * 0.5
                    XCTAssertGreaterThan(
                        dist,
                        minAllowed,
                        "Level 1 faces \(i) and \(j) overlapped on seed \(seed): dist=\(dist) min=\(minAllowed)"
                    )
                }
            }
        }
    }

    func testWrappingLanesStayInsideUnitBoundsWithSeamEdgeHitTesting() {
        for level in [3, 9] { // scrollingLanes & crossTraffic
            let board = WantedBoardEngine(
                level: level,
                seed: UInt64(level * 4099 + 17),
                deckFaceIds: sampleDeck,
                targetFaceId: "face-c"
            )
            let target = board.entities[board.targetEntityIndex]
            for step in 0..<80 {
                let t = Double(step) * 0.25
                let pose = board.pose(for: target, at: t)
                XCTAssertGreaterThanOrEqual(pose.x, 0.0, "Wrapped pose.x left [0, 1) on level \(level)")
                XCTAssertLessThan(pose.x, 1.0, "Wrapped pose.x left [0, 1) on level \(level)")
                XCTAssertGreaterThanOrEqual(pose.y, 0.0, "Wrapped pose.y left [0, 1) on level \(level)")
                XCTAssertLessThan(pose.y, 1.0, "Wrapped pose.y left [0, 1) on level \(level)")

                let offsets = board.wrappedDrawOffsets(for: pose)
                XCTAssertTrue(offsets.contains(where: { $0.dx == 0.0 && $0.dy == 0.0 }))
                let halfX = pose.diameter * 0.55
                if pose.x < halfX {
                    XCTAssertTrue(offsets.contains(where: { $0.dx == 1.0 }), "Expected right ghost copy near left seam")
                } else if pose.x > 1.0 - halfX {
                    XCTAssertTrue(offsets.contains(where: { $0.dx == -1.0 }), "Expected left ghost copy near right seam")
                }
            }

            // Periodic horizontal distance wraps seamlessly across 0.0 / 1.0
            let seamDist = WantedBoardEngine.patternDistance(
                pattern: board.levelSpec.pattern,
                x1: 0.02, y1: 0.5,
                x2: 0.98, y2: 0.5
            )
            XCTAssertEqual(seamDist, 0.04, accuracy: 1e-9)
        }
    }

    func testFrozenLevelSpecInitializerMatchesStandardSpec() {
        let frozen = WantedLevelSpec.spec(for: 4, tuning: nil)
        let board = WantedBoardEngine(levelSpec: frozen, seed: 98765, deckFaceIds: sampleDeck, targetFaceId: "face-a")
        XCTAssertEqual(board.levelSpec, frozen)
        XCTAssertEqual(board.entities.count, frozen.totalFaces)
        XCTAssertEqual(board.levelSpec.faceDiameterNormalized, WantedLevelSpec.uniformFaceDiameterNormalized, accuracy: 1e-9)
    }
}
