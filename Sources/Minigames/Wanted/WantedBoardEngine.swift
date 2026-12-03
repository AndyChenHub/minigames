import Foundation

public struct WantedBoardEntity: Sendable, Identifiable, Equatable {
    public let id: Int
    public let faceId: String
    public let isTarget: Bool
    public let layerIndex: Int

    public let baseX: Double
    public let baseY: Double
    public let velX: Double
    public let velY: Double

    public let orbitCenterX: Double
    public let orbitCenterY: Double
    public let orbitRadiusX: Double
    public let orbitRadiusY: Double
    public let orbitAngle0: Double
    public let orbitAngularSpeed: Double

    public let baseRotation: Double
    public let wobbleSpeed: Double
    public let wobbleAmplitude: Double
    public let scaleFactor: Double
}

public struct EntityPose: Sendable, Equatable {
    public let x: Double
    public let y: Double
    /// Diameter normalized relative to board width.
    public let diameter: Double
    public let rotationRadians: Double
}

public struct SpotlightBeam: Sendable, Equatable {
    public let x: Double
    public let y: Double
    /// Radius normalized relative to board width.
    public let radius: Double
}

public enum BoardHitResult: Sendable, Equatable {
    case hitTarget(entityIndex: Int)
    case hitDecoy(entityIndex: Int)
    case missedEmptySpace
}

/// Pure, 100% deterministic board generator, analytical physics evaluator, and hit tester.
/// Every device running the same `(boardSeed, level, deckFaceIds, targetFaceId)` renders
/// identical pixel-accurate boards at every millisecond `t` with zero per-frame network traffic.
public struct WantedBoardEngine: Sendable {
    /// Fixed virtual board aspect ratio (`width / height`) so every iPhone screen size
    /// sees identical relative face spacing, overlap, and fairness.
    public static let boardAspectRatio: Double = 0.72

    public let levelSpec: WantedLevelSpec
    public let seed: UInt64
    public let targetFaceId: String
    /// Entities sorted ascending by `layerIndex` (back-to-front draw order).
    public let entities: [WantedBoardEntity]
    public let targetEntityIndex: Int

    public init(
        level: Int,
        seed: UInt64,
        deckFaceIds: [String],
        targetFaceId: String
    ) {
        let spec = WantedLevelSpec.spec(for: level)
        self.levelSpec = spec
        self.seed = seed
        self.targetFaceId = targetFaceId

        let safeDeck = deckFaceIds.isEmpty ? [targetFaceId] : deckFaceIds
        let decoyFaceIds = safeDeck.filter { $0 != targetFaceId }
        let effectiveDecoys = decoyFaceIds.isEmpty ? [targetFaceId] : decoyFaceIds

        var rng = SplitMix64(seed: seed)
        let count = max(2, spec.totalFaces)
        let halfD = spec.faceDiameterNormalized * 0.5
        let marginX = min(0.18, halfD + 0.025)
        let marginY = min(0.18, (halfD * Self.boardAspectRatio) + 0.025)

        // Pick a fair, non-trivial layer slot for the target (never dead-bottom, rarely dead-top)
        let targetSlotMin = max(1, Int(Double(count) * 0.48))
        let targetSlotMax = max(targetSlotMin, Int(Double(count) * 0.88))
        let targetLayer = rng.nextInt(in: targetSlotMin...targetSlotMax)

        // Pre-compute balanced grid coordinates for staticGrid (e.g. 4x4 for 16 faces -> zero overlap)
        let gridCols = spec.pattern == .staticGrid
            ? max(3, Int(ceil(sqrt(Double(count)))))
            : max(3, Int(sqrt(Double(count) * Self.boardAspectRatio).rounded()))
        let gridRows = max(3, Int(ceil(Double(count) / Double(gridCols))))
        var gridCells: [(Double, Double)] = []
        for row in 0..<gridRows {
            for col in 0..<gridCols {
                let u = gridCols > 1 ? Double(col) / Double(gridCols - 1) : 0.5
                let v = gridRows > 1 ? Double(row) / Double(gridRows - 1) : 0.5
                let x = marginX + u * (1.0 - 2.0 * marginX)
                let y = marginY + v * (1.0 - 2.0 * marginY)
                gridCells.append((x, y))
            }
        }
        gridCells = rng.shuffled(gridCells)

        var rawEntities: [WantedBoardEntity] = []
        rawEntities.reserveCapacity(count)

        for idx in 0..<count {
            let isTarget = (idx == targetLayer)
            let faceId = isTarget
                ? targetFaceId
                : effectiveDecoys[rng.nextInt(in: 0...(effectiveDecoys.count - 1))]

            var baseX = rng.nextDouble(in: marginX...(1.0 - marginX))
            var baseY = rng.nextDouble(in: marginY...(1.0 - marginY))
            var velX = 0.0
            var velY = 0.0
            var orbitCX = 0.5
            var orbitCY = 0.5
            var orbitRX = 0.0
            var orbitRY = 0.0
            var orbitA0 = 0.0
            var orbitW = 0.0

            switch spec.pattern {
            case .staticGrid:
                let cell = gridCells[idx % gridCells.count]
                baseX = DeterministicMath.clamp(cell.0 + rng.nextDouble(in: -0.012...0.012), min: marginX, max: 1.0 - marginX)
                baseY = DeterministicMath.clamp(cell.1 + rng.nextDouble(in: -0.012...0.012), min: marginY, max: 1.0 - marginY)

            case .denseCrowd:
                // Organic scattered crowd with slight clustering
                baseX = rng.nextDouble(in: marginX...(1.0 - marginX))
                baseY = rng.nextDouble(in: marginY...(1.0 - marginY))

            case .scrollingLanes:
                let laneCount = max(5, min(10, Int((Double(count) / 5.5).rounded())))
                let lane = idx % laneCount
                let laneV = laneCount > 1 ? Double(lane) / Double(laneCount - 1) : 0.5
                baseY = marginY + laneV * (1.0 - 2.0 * marginY) + rng.nextDouble(in: -0.015...0.015)
                baseY = DeterministicMath.clamp(baseY, min: marginY, max: 1.0 - marginY)
                baseX = rng.nextDouble(in: 0.0...1.0)
                let dir = (lane % 2 == 0) ? 1.0 : -1.0
                let laneSpeedFactor = 0.8 + Double(lane % 3) * 0.2
                velX = dir * spec.motionSpeed * laneSpeedFactor

            case .elasticBounce, .frenzyBounce:
                let angle = rng.nextDouble(in: 0...(2.0 * .pi))
                let speed = spec.motionSpeed * rng.nextDouble(in: 0.72...1.28)
                velX = cos(angle) * speed
                velY = sin(angle) * speed * Self.boardAspectRatio

            case .swirlOrbit:
                let ringCount = 4
                let ring = idx % ringCount
                let ringFraction = 0.14 + (Double(ring) / Double(ringCount)) * 0.31
                orbitCX = 0.5
                orbitCY = 0.5
                orbitRX = ringFraction
                orbitRY = ringFraction * Self.boardAspectRatio * 1.15
                orbitA0 = rng.nextDouble(in: 0...(2.0 * .pi))
                let dir = (ring % 2 == 0) ? 1.0 : -1.0
                orbitW = dir * (spec.motionSpeed * 2.2) / max(0.18, ringFraction + 0.15)
                baseX = orbitCX + cos(orbitA0) * orbitRX
                baseY = orbitCY + sin(orbitA0) * orbitRY

            case .spotlightDarkness:
                // Gentle drift in darkness so players scan with the beams
                let angle = rng.nextDouble(in: 0...(2.0 * .pi))
                let speed = spec.motionSpeed * rng.nextDouble(in: 0.55...1.15)
                velX = cos(angle) * speed
                velY = sin(angle) * speed * Self.boardAspectRatio

            case .crossTraffic:
                let horizontal = (idx % 2 == 0)
                if horizontal {
                    let laneCount = 7
                    let lane = (idx / 2) % laneCount
                    baseY = marginY + (Double(lane) / Double(laneCount - 1)) * (1.0 - 2.0 * marginY)
                    baseX = rng.nextDouble(in: 0.0...1.0)
                    velX = (lane % 2 == 0 ? 1.0 : -1.0) * spec.motionSpeed * rng.nextDouble(in: 0.85...1.2)
                } else {
                    let colCount = 5
                    let col = (idx / 2) % colCount
                    baseX = marginX + (Double(col) / Double(colCount - 1)) * (1.0 - 2.0 * marginX)
                    baseY = rng.nextDouble(in: 0.0...1.0)
                    velY = (col % 2 == 0 ? 1.0 : -1.0) * spec.motionSpeed * Self.boardAspectRatio * rng.nextDouble(in: 0.85...1.2)
                }

            case .vortexSpin:
                let radius = rng.nextDouble(in: 0.09...0.43)
                orbitCX = 0.5 + rng.nextDouble(in: -0.04...0.04)
                orbitCY = 0.5 + rng.nextDouble(in: -0.04...0.04)
                orbitRX = radius
                orbitRY = radius * Self.boardAspectRatio * 1.12
                orbitA0 = rng.nextDouble(in: 0...(2.0 * .pi))
                let dir = (idx % 3 == 0) ? -1.0 : 1.0
                orbitW = dir * (spec.motionSpeed * 2.5) / max(0.22, radius + 0.14)
                baseX = orbitCX + cos(orbitA0) * orbitRX
                baseY = orbitCY + sin(orbitA0) * orbitRY
            }

            let baseRot = spec.enableHeadTilt ? rng.nextDouble(in: -0.26...0.26) : rng.nextDouble(in: -0.05...0.05)
            let wobbleSpeed = spec.enableHeadTilt ? rng.nextDouble(in: 1.4...3.2) : 0.0
            let wobbleAmp = spec.enableHeadTilt ? rng.nextDouble(in: 0.05...0.16) : 0.0
            let scaleFactor = rng.nextDouble(in: 0.96...1.04)

            rawEntities.append(
                WantedBoardEntity(
                    id: idx,
                    faceId: faceId,
                    isTarget: isTarget,
                    layerIndex: idx,
                    baseX: baseX,
                    baseY: baseY,
                    velX: velX,
                    velY: velY,
                    orbitCenterX: orbitCX,
                    orbitCenterY: orbitCY,
                    orbitRadiusX: orbitRX,
                    orbitRadiusY: orbitRY,
                    orbitAngle0: orbitA0,
                    orbitAngularSpeed: orbitW,
                    baseRotation: baseRot,
                    wobbleSpeed: wobbleSpeed,
                    wobbleAmplitude: wobbleAmp,
                    scaleFactor: scaleFactor
                )
            )
        }

        // Deterministic relaxation pass for denseCrowd so static crowds spread evenly without clumping
        if spec.pattern == .denseCrowd {
            let minSep = spec.faceDiameterNormalized * 0.90
            var xs = rawEntities.map(\.baseX)
            var ys = rawEntities.map(\.baseY)
            for _ in 0..<4 {
                for i in 0..<count {
                    for j in (i + 1)..<count {
                        let dx = xs[j] - xs[i]
                        let dy = (ys[j] - ys[i]) / Self.boardAspectRatio
                        let dist = hypot(dx, dy)
                        if dist < minSep {
                            let safeDist = max(1e-4, dist)
                            let push = (minSep - dist) * 0.45
                            let ux = dx / safeDist
                            let uy = dy / safeDist
                            xs[i] = DeterministicMath.clamp(xs[i] - ux * push, min: marginX, max: 1.0 - marginX)
                            ys[i] = DeterministicMath.clamp(ys[i] - uy * push * Self.boardAspectRatio, min: marginY, max: 1.0 - marginY)
                            xs[j] = DeterministicMath.clamp(xs[j] + ux * push, min: marginX, max: 1.0 - marginX)
                            ys[j] = DeterministicMath.clamp(ys[j] + uy * push * Self.boardAspectRatio, min: marginY, max: 1.0 - marginY)
                        }
                    }
                }
            }
            for i in 0..<count {
                let e = rawEntities[i]
                rawEntities[i] = WantedBoardEntity(
                    id: e.id, faceId: e.faceId, isTarget: e.isTarget, layerIndex: e.layerIndex,
                    baseX: xs[i], baseY: ys[i], velX: e.velX, velY: e.velY,
                    orbitCenterX: e.orbitCenterX, orbitCenterY: e.orbitCenterY,
                    orbitRadiusX: e.orbitRadiusX, orbitRadiusY: e.orbitRadiusY,
                    orbitAngle0: e.orbitAngle0, orbitAngularSpeed: e.orbitAngularSpeed,
                    baseRotation: e.baseRotation, wobbleSpeed: e.wobbleSpeed,
                    wobbleAmplitude: e.wobbleAmplitude, scaleFactor: e.scaleFactor
                )
            }
        }

        // Anti-occlusion fairness pass:
        // Ensure no decoy rendered ABOVE the target covers the target face at t = 0
        // (and permanently on static boards), so every single round is 100% fair and solvable!
        let targetEntity = rawEntities[targetLayer]
        let isStaticBoard = (spec.pattern == .staticGrid || spec.pattern == .denseCrowd)
        let isOrbitalBoard = (spec.pattern == .swirlOrbit || spec.pattern == .vortexSpin)
        let minClearance = spec.faceDiameterNormalized * (isStaticBoard ? 0.88 : 0.76)

        for idx in (targetLayer + 1)..<rawEntities.count {
            let decoy = rawEntities[idx]
            let dist = Self.aspectDistance(
                x1: decoy.baseX, y1: decoy.baseY,
                x2: targetEntity.baseX, y2: targetEntity.baseY
            )
            if dist < minClearance {
                let pushAngle = rng.nextDouble(in: 0...(2.0 * .pi))
                let pushDist = minClearance + spec.faceDiameterNormalized * 0.38
                var nx = targetEntity.baseX + cos(pushAngle) * pushDist
                var ny = targetEntity.baseY + sin(pushAngle) * pushDist * Self.boardAspectRatio
                if nx < marginX || nx > 1.0 - marginX {
                    nx = targetEntity.baseX - cos(pushAngle) * pushDist
                }
                if ny < marginY || ny > 1.0 - marginY {
                    ny = targetEntity.baseY - sin(pushAngle) * pushDist * Self.boardAspectRatio
                }
                nx = DeterministicMath.clamp(nx, min: marginX, max: 1.0 - marginX)
                ny = DeterministicMath.clamp(ny, min: marginY, max: 1.0 - marginY)

                var newOrbitA0 = decoy.orbitAngle0
                var newOrbitRX = decoy.orbitRadiusX
                var newOrbitRY = decoy.orbitRadiusY
                if isOrbitalBoard {
                    // Place obstructing orbital decoy on the opposite side of the ring & ensure safe separation
                    newOrbitA0 = decoy.orbitAngle0 + .pi
                    if newOrbitRX < minClearance * 0.65 {
                        newOrbitRX = min(0.42, minClearance * 0.85)
                        newOrbitRY = newOrbitRX * Self.boardAspectRatio * 1.12
                    }
                    nx = DeterministicMath.clamp(decoy.orbitCenterX + cos(newOrbitA0) * newOrbitRX, min: marginX, max: 1.0 - marginX)
                    ny = DeterministicMath.clamp(decoy.orbitCenterY + sin(newOrbitA0) * newOrbitRY, min: marginY, max: 1.0 - marginY)
                }

                rawEntities[idx] = WantedBoardEntity(
                    id: decoy.id,
                    faceId: decoy.faceId,
                    isTarget: false,
                    layerIndex: decoy.layerIndex,
                    baseX: nx,
                    baseY: ny,
                    velX: decoy.velX,
                    velY: decoy.velY,
                    orbitCenterX: decoy.orbitCenterX,
                    orbitCenterY: decoy.orbitCenterY,
                    orbitRadiusX: newOrbitRX,
                    orbitRadiusY: newOrbitRY,
                    orbitAngle0: newOrbitA0,
                    orbitAngularSpeed: decoy.orbitAngularSpeed,
                    baseRotation: decoy.baseRotation,
                    wobbleSpeed: decoy.wobbleSpeed,
                    wobbleAmplitude: decoy.wobbleAmplitude,
                    scaleFactor: decoy.scaleFactor
                )
            }
        }

        self.entities = rawEntities
        self.targetEntityIndex = targetLayer
    }

    /// Evaluates an entity's exact deterministic pose at `elapsedSeconds`.
    /// Analytical (no iterative physics) -> zero drift across devices forever.
    public func pose(for entity: WantedBoardEntity, at elapsedSeconds: Double) -> EntityPose {
        let t = max(0.0, elapsedSeconds)
        let d = levelSpec.faceDiameterNormalized * entity.scaleFactor
        let halfD = d * 0.5
        let minX = min(0.18, halfD + 0.015)
        let maxX = 1.0 - minX
        let minY = min(0.18, (halfD * Self.boardAspectRatio) + 0.015)
        let maxY = 1.0 - minY

        var x = entity.baseX
        var y = entity.baseY

        switch levelSpec.pattern {
        case .staticGrid, .denseCrowd:
            // Subtle alive micro-breathing bob
            let bobPhase = Double(entity.id) * 0.73
            y += sin(t * 2.1 + bobPhase) * 0.0025

        case .scrollingLanes:
            let wrapPad = halfD + 0.04
            x = DeterministicMath.wrap(
                value: entity.baseX + entity.velX * t,
                minBound: -wrapPad,
                maxBound: 1.0 + wrapPad
            )

        case .crossTraffic:
            let wrapPadX = halfD + 0.04
            let wrapPadY = (halfD * Self.boardAspectRatio) + 0.04
            if abs(entity.velX) > 1e-6 {
                x = DeterministicMath.wrap(
                    value: entity.baseX + entity.velX * t,
                    minBound: -wrapPadX,
                    maxBound: 1.0 + wrapPadX
                )
            }
            if abs(entity.velY) > 1e-6 {
                y = DeterministicMath.wrap(
                    value: entity.baseY + entity.velY * t,
                    minBound: -wrapPadY,
                    maxBound: 1.0 + wrapPadY
                )
            }

        case .elasticBounce, .spotlightDarkness, .frenzyBounce:
            x = DeterministicMath.triangleWave(value: entity.baseX + entity.velX * t, minBound: minX, maxBound: maxX)
            y = DeterministicMath.triangleWave(value: entity.baseY + entity.velY * t, minBound: minY, maxBound: maxY)

        case .swirlOrbit, .vortexSpin:
            let angle = entity.orbitAngle0 + entity.orbitAngularSpeed * t
            x = DeterministicMath.clamp(entity.orbitCenterX + cos(angle) * entity.orbitRadiusX, min: minX, max: maxX)
            y = DeterministicMath.clamp(entity.orbitCenterY + sin(angle) * entity.orbitRadiusY, min: minY, max: maxY)
        }

        let rot = entity.baseRotation + sin(t * entity.wobbleSpeed + Double(entity.id)) * entity.wobbleAmplitude
        return EntityPose(x: x, y: y, diameter: d, rotationRadians: rot)
    }

    /// Deterministic sweeping spotlights for Blackout levels.
    public func spotlights(at elapsedSeconds: Double) -> [SpotlightBeam] {
        guard levelSpec.enableSpotlightDarkness else { return [] }
        let t = max(0.0, elapsedSeconds)
        var rng = SplitMix64(seed: SplitMix64.deriveSeed(base: seed, salt: 0x5007_1167))
        let p1 = rng.nextDouble(in: 0...(2.0 * .pi))
        let p2 = rng.nextDouble(in: 0...(2.0 * .pi))
        let p3 = rng.nextDouble(in: 0...(2.0 * .pi))

        let beam1 = SpotlightBeam(
            x: 0.5 + 0.36 * sin(t * 0.95 + p1),
            y: 0.5 + 0.38 * cos(t * 0.72 + p1 * 0.5),
            radius: 0.25
        )
        let beam2 = SpotlightBeam(
            x: 0.5 + 0.35 * cos(t * 0.83 + p2),
            y: 0.5 + 0.37 * sin(t * 1.08 + p2 * 0.7),
            radius: 0.23
        )
        // Third beam gently tracks a figure-8 around the target's hemisphere so players aren't waiting forever
        let targetPose = pose(for: entities[targetEntityIndex], at: t)
        let beam3 = SpotlightBeam(
            x: DeterministicMath.clamp(targetPose.x + 0.22 * sin(t * 1.15 + p3), min: 0.14, max: 0.86),
            y: DeterministicMath.clamp(targetPose.y + 0.22 * cos(t * 0.89 + p3), min: 0.14, max: 0.86),
            radius: 0.21
        )
        return [beam1, beam2, beam3]
    }

    /// Exact deterministic hit-testing used identically on client (0ms local feedback)
    /// and host (`MatchArbiter` authoritative verification).
    public func hitTest(
        normalizedX: Double,
        normalizedY: Double,
        at elapsedSeconds: Double
    ) -> BoardHitResult {
        let targetEntity = entities[targetEntityIndex]
        let targetPose = pose(for: targetEntity, at: elapsedSeconds)
        let targetDist = Self.aspectDistance(
            x1: normalizedX, y1: normalizedY,
            x2: targetPose.x, y2: targetPose.y
        )
        // Slight finger-friendly forgiveness (+12%) on the target circle
        let targetHitRadius = (targetPose.diameter * 0.5) * 1.12

        if targetDist <= targetHitRadius {
            // Confirm no higher-layer decoy sits squarely over the tap point itself
            var blockedByUpperDecoy = false
            if targetEntityIndex + 1 < entities.count {
                for idx in (targetEntityIndex + 1)..<entities.count {
                    let upperPose = pose(for: entities[idx], at: elapsedSeconds)
                    let upperDist = Self.aspectDistance(
                        x1: normalizedX, y1: normalizedY,
                        x2: upperPose.x, y2: upperPose.y
                    )
                    if upperDist < (upperPose.diameter * 0.5) * 0.68 {
                        blockedByUpperDecoy = true
                        break
                    }
                }
            }
            if !blockedByUpperDecoy {
                return .hitTarget(entityIndex: targetEntityIndex)
            }
        }

        // Otherwise resolve front-to-back top decoy hit
        for idx in stride(from: entities.count - 1, through: 0, by: -1) {
            let entity = entities[idx]
            let p = pose(for: entity, at: elapsedSeconds)
            let dist = Self.aspectDistance(x1: normalizedX, y1: normalizedY, x2: p.x, y2: p.y)
            if dist <= (p.diameter * 0.5) * 0.96 {
                return entity.isTarget ? .hitTarget(entityIndex: idx) : .hitDecoy(entityIndex: idx)
            }
        }

        return .missedEmptySpace
    }

    /// Distance measured in board-width units (`dx` in width units, `dy` scaled by `1 / aspectRatio`).
    public static func aspectDistance(x1: Double, y1: Double, x2: Double, y2: Double) -> Double {
        let dx = x1 - x2
        let dy = (y1 - y2) / boardAspectRatio
        return hypot(dx, dy)
    }
}
