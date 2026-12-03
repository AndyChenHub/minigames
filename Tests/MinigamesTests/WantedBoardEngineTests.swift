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

    func testEscalatingDifficultyCurve() {
        let lv1 = WantedLevelSpec.spec(for: 1)
        let lv4 = WantedLevelSpec.spec(for: 4)
        let lv6 = WantedLevelSpec.spec(for: 6)
        let lv9 = WantedLevelSpec.spec(for: 9)
        let lv12 = WantedLevelSpec.spec(for: 12)

        XCTAssertLessThan(lv1.totalFaces, lv4.totalFaces)
        XCTAssertLessThan(lv4.totalFaces, lv9.totalFaces)
        XCTAssertGreaterThan(lv1.faceDiameterNormalized, lv9.faceDiameterNormalized)
        XCTAssertTrue(lv6.enableSpotlightDarkness)
        XCTAssertFalse(lv1.enableSpotlightDarkness)
        XCTAssertGreaterThan(lv12.motionSpeed, lv4.motionSpeed)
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
}
