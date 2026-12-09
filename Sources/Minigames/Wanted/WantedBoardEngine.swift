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
/// Every face on the board shares the exact same uniform size (`scaleFactor = 1.0`),
/// while difficulty escalates through denser clutter and layered peek-a-boo hiding.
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

    private let spotlightPhase1: Double
    private let spotlightPhase2: Double
    private let spotlightPhase3: Double

    public init(
        level: Int,
        seed: UInt64,
        deckFaceIds: [String],
        targetFaceId: String
    ) {
        self.init(
            levelSpec: WantedLevelSpec.spec(for: level),
            seed: seed,
            deckFaceIds: deckFaceIds,
            targetFaceId: targetFaceId
        )
    }

    public init(
        levelSpec spec: WantedLevelSpec,
        seed: UInt64,
        deckFaceIds: [String],
        targetFaceId: String
    ) {
        self.levelSpec = spec
        self.seed = seed
        self.targetFaceId = targetFaceId

        var spotRng = SplitMix64(seed: SplitMix64.deriveSeed(base: seed, salt: 0x5007_1167))
        self.spotlightPhase1 = spotRng.nextDouble(in: 0...(2.0 * .pi))
        self.spotlightPhase2 = spotRng.nextDouble(in: 0...(2.0 * .pi))
        self.spotlightPhase3 = spotRng.nextDouble(in: 0...(2.0 * .pi))

        let safeDeck = deckFaceIds.isEmpty ? [targetFaceId] : deckFaceIds
        let decoyFaceIds = safeDeck.filter { $0 != targetFaceId }
        let effectiveDecoys = decoyFaceIds.isEmpty ? [targetFaceId] : decoyFaceIds

        var rng = SplitMix64(seed: seed)
        let count = max(2, spec.totalFaces)
        let halfD = spec.faceDiameterNormalized * 0.5
        let marginX = min(0.16, halfD + 0.012)
        let marginY = min(0.14, (halfD * Self.boardAspectRatio) + 0.012)

        // Place target deeper in heavily cluttered stationary stacks so neighbors naturally
        // tuck around its edges (classic DS Wanted! peek-a-boo hiding!) while staying fair.
        let targetSlotMin: Int
        let targetSlotMax: Int
        if spec.pattern == .stationaryClutter {
            targetSlotMin = max(1, Int(Double(count) * 0.28))
            targetSlotMax = max(targetSlotMin, Int(Double(count) * 0.65))
        } else {
            targetSlotMin = max(1, Int(Double(count) * 0.45))
            targetSlotMax = max(targetSlotMin, Int(Double(count) * 0.85))
        }
        let targetLayer = rng.nextInt(in: targetSlotMin...targetSlotMax)

        // Pre-compute stratified grid coordinates for both clean Level 1 grid and
        // wall-to-wall stationary cluttered mosaics (avoids awkward empty voids!).
        let gridCols: Int
        let gridRows: Int
        if spec.pattern == .staticGrid {
            gridCols = max(3, Int(ceil(sqrt(Double(count)))))
            gridRows = max(3, Int(ceil(Double(count) / Double(gridCols))))
        } else {
            gridCols = max(4, Int(sqrt(Double(count) * Self.boardAspectRatio).rounded()))
            gridRows = max(4, Int(ceil(Double(count) / Double(gridCols))))
        }

        var gridCells: [(Double, Double)] = []
        gridCells.reserveCapacity(gridCols * gridRows)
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
                // Level 1 Warmup: crisp 4x4 grid with strictly zero face overlap
                let cell = gridCells[idx % gridCells.count]
                baseX = DeterministicMath.clamp(cell.0 + rng.nextDouble(in: -0.008...0.008), min: marginX, max: 1.0 - marginX)
                baseY = DeterministicMath.clamp(cell.1 + rng.nextDouble(in: -0.008...0.008), min: marginY, max: 1.0 - marginY)

            case .stationaryClutter:
                // Classic DS Wanted! dense stationary portrait pile covering the whole stage wall-to-wall
                let cell = gridCells[idx % gridCells.count]
                let cellStepX = (1.0 - 2.0 * marginX) / Double(max(1, gridCols - 1))
                let cellStepY = (1.0 - 2.0 * marginY) / Double(max(1, gridRows - 1))
                let jitterX = max(0.055, cellStepX * 0.65)
                let jitterY = max(0.045, cellStepY * 0.65)
                baseX = DeterministicMath.clamp(
                    cell.0 + rng.nextDouble(in: -jitterX...jitterX),
                    min: marginX,
                    max: 1.0 - marginX
                )
                baseY = DeterministicMath.clamp(
                    cell.1 + rng.nextDouble(in: -jitterY...jitterY),
                    min: marginY,
                    max: 1.0 - marginY
                )

            case .scrollingLanes:
                let laneCount = max(5, min(9, Int((Double(count) / 7.0).rounded())))
                let lane = idx % laneCount
                let laneV = laneCount > 1 ? Double(lane) / Double(laneCount - 1) : 0.5
                baseY = marginY + laneV * (1.0 - 2.0 * marginY) + rng.nextDouble(in: -0.016...0.016)
                baseY = DeterministicMath.clamp(baseY, min: marginY, max: 1.0 - marginY)
                let slotInLane = idx / laneCount
                let slotsPerLane = max(1, Int(ceil(Double(count) / Double(laneCount))))
                let laneOffset = Double((lane * 37 + 11) % 100) / 100.0
                let slotStep = 1.0 / Double(slotsPerLane)
                let slotJitter = min(0.032, slotStep * 0.28)
                baseX = DeterministicMath.wrap(
                    value: laneOffset + (Double(slotInLane) + 0.5) * slotStep + rng.nextDouble(in: -slotJitter...slotJitter),
                    minBound: 0.0,
                    maxBound: 1.0
                )
                let dir = (lane % 2 == 0) ? 1.0 : -1.0
                let laneSpeedFactor = 0.85 + Double(lane % 3) * 0.12
                velX = dir * spec.motionSpeed * laneSpeedFactor

            case .elasticBounce:
                let angle = rng.nextDouble(in: 0...(2.0 * .pi))
                let speed = spec.motionSpeed * rng.nextDouble(in: 0.82...1.15)
                velX = cos(angle) * speed
                velY = sin(angle) * speed * Self.boardAspectRatio

            case .swirlOrbit:
                let ringCount = 4
                let ring = idx % ringCount
                let ringFraction = 0.13 + (Double(ring) / Double(ringCount)) * 0.30
                orbitCX = 0.5
                orbitCY = 0.5
                orbitRX = ringFraction
                orbitRY = ringFraction * Self.boardAspectRatio * 1.15
                orbitA0 = rng.nextDouble(in: 0...(2.0 * .pi))
                let dir = (ring % 2 == 0) ? 1.0 : -1.0
                orbitW = dir * (spec.motionSpeed * 1.65) / max(0.22, ringFraction + 0.16)
                baseX = orbitCX + cos(orbitA0) * orbitRX
                baseY = orbitCY + sin(orbitA0) * orbitRY

            case .spotlightDarkness:
                // Nearly stationary heavily cluttered dark stage illuminated by sweeping spotlights
                let cell = gridCells[idx % gridCells.count]
                baseX = DeterministicMath.clamp(cell.0 + rng.nextDouble(in: -0.06...0.06), min: marginX, max: 1.0 - marginX)
                baseY = DeterministicMath.clamp(cell.1 + rng.nextDouble(in: -0.05...0.05), min: marginY, max: 1.0 - marginY)
                let angle = rng.nextDouble(in: 0...(2.0 * .pi))
                let speed = spec.motionSpeed * rng.nextDouble(in: 0.70...1.10)
                velX = cos(angle) * speed
                velY = sin(angle) * speed * Self.boardAspectRatio

            case .crossTraffic:
                let horizontal = (idx % 2 == 0)
                let streamIdx = idx / 2
                let streamTotal = max(1, (count + (horizontal ? 1 : 0)) / 2)
                if horizontal {
                    let laneCount = 7
                    let lane = streamIdx % laneCount
                    let slot = streamIdx / laneCount
                    let slotsPerLane = max(1, Int(ceil(Double(streamTotal) / Double(laneCount))))
                    let laneOffset = Double((lane * 41 + 7) % 100) / 100.0
                    let step = 1.0 / Double(slotsPerLane)
                    let jitter = min(0.030, step * 0.26)
                    baseY = marginY + (Double(lane) / Double(laneCount - 1)) * (1.0 - 2.0 * marginY)
                    baseX = DeterministicMath.wrap(
                        value: laneOffset + (Double(slot) + 0.5) * step + rng.nextDouble(in: -jitter...jitter),
                        minBound: 0.0,
                        maxBound: 1.0
                    )
                    velX = (lane % 2 == 0 ? 1.0 : -1.0) * spec.motionSpeed * rng.nextDouble(in: 0.88...1.12)
                } else {
                    let colCount = 5
                    let col = streamIdx % colCount
                    let slot = streamIdx / colCount
                    let slotsPerCol = max(1, Int(ceil(Double(streamTotal) / Double(colCount))))
                    let colOffset = Double((col * 29 + 13) % 100) / 100.0
                    let step = 1.0 / Double(slotsPerCol)
                    let jitter = min(0.030, step * 0.26)
                    baseX = marginX + (Double(col) / Double(colCount - 1)) * (1.0 - 2.0 * marginX)
                    baseY = DeterministicMath.wrap(
                        value: colOffset + (Double(slot) + 0.5) * step + rng.nextDouble(in: -jitter...jitter),
                        minBound: 0.0,
                        maxBound: 1.0
                    )
                    velY = (col % 2 == 0 ? 1.0 : -1.0) * spec.motionSpeed * Self.boardAspectRatio * rng.nextDouble(in: 0.88...1.12)
                }
            }

            // Strictly upright and strictly identical size (scaleFactor = 1.0) on every face!
            let baseRot = spec.enableHeadTilt ? rng.nextDouble(in: -0.18...0.18) : 0.0
            let wobbleSpeed = spec.enableHeadTilt ? rng.nextDouble(in: 1.2...2.2) : 0.0
            let wobbleAmp = spec.enableHeadTilt ? rng.nextDouble(in: 0.04...0.10) : 0.0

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
                    scaleFactor: 1.0
                )
            )
        }

        // Smart Peek-a-Boo Anti-Occlusion Pass:
        // On heavily cluttered stationary stages, allow upper-layer decoys to overlap the outer rim
        // of the target (making it legitimately hard to spot!) while ALWAYS keeping the target's
        // recognizable core (eyes/nose/mouth) unobstructed and fairly tappable.
        let targetEntity = rawEntities[targetLayer]
        let isOrbitalBoard = (spec.pattern == .swirlOrbit)
        let coreClearance: Double
        if spec.pattern == .stationaryClutter {
            // Keep recognizable facial core open even on 100–220 face stacks while neighbors tuck around the rim
            if count >= 100 {
                coreClearance = spec.faceDiameterNormalized * 0.64
            } else if count >= 65 {
                coreClearance = spec.faceDiameterNormalized * 0.66
            } else {
                coreClearance = spec.faceDiameterNormalized * 0.70
            }
        } else {
            coreClearance = spec.faceDiameterNormalized * 0.72
        }

        let rimZone = spec.faceDiameterNormalized * 0.88
        var rimOverlapCount = 0
        let maxRimNeighbors = (spec.pattern == .stationaryClutter) ? (count >= 100 ? 2 : 3) : 2

        for idx in (targetLayer + 1)..<rawEntities.count {
            let decoy = rawEntities[idx]
            let dist = Self.patternDistance(
                pattern: spec.pattern,
                x1: decoy.baseX, y1: decoy.baseY,
                x2: targetEntity.baseX, y2: targetEntity.baseY
            )

            let violatesCore = dist < coreClearance
            let inRimZone = !violatesCore && dist < rimZone
            var shouldRelocate = violatesCore

            if inRimZone {
                if rimOverlapCount < maxRimNeighbors {
                    rimOverlapCount += 1
                } else {
                    shouldRelocate = true
                }
            }

            if shouldRelocate {
                var nx = decoy.baseX
                var ny = decoy.baseY
                if spec.pattern == .scrollingLanes {
                    // Preserve crisp lane vertical alignment by shifting the decoy halfway around its track
                    let shift = rng.nextDouble(in: 0.34...0.66)
                    nx = DeterministicMath.wrap(value: targetEntity.baseX + shift, minBound: 0.0, maxBound: 1.0)
                    if Self.patternDistance(pattern: spec.pattern, x1: nx, y1: ny, x2: targetEntity.baseX, y2: targetEntity.baseY) < coreClearance {
                        nx = DeterministicMath.wrap(value: targetEntity.baseX + 0.5, minBound: 0.0, maxBound: 1.0)
                    }
                } else {
                    // Pick a deterministic spot well clear of the target across the arena
                    for _ in 0..<12 {
                        let candX = rng.nextDouble(in: marginX...(1.0 - marginX))
                        let candY = rng.nextDouble(in: marginY...(1.0 - marginY))
                        if Self.patternDistance(pattern: spec.pattern, x1: candX, y1: candY, x2: targetEntity.baseX, y2: targetEntity.baseY) >= rimZone + 0.05 {
                            nx = candX
                            ny = candY
                            break
                        }
                    }
                    // Fallback direct push if arena is extreme
                    if Self.patternDistance(pattern: spec.pattern, x1: nx, y1: ny, x2: targetEntity.baseX, y2: targetEntity.baseY) < coreClearance {
                        let pushAngle = rng.nextDouble(in: 0...(2.0 * .pi))
                        let pushDist = rimZone + 0.08
                        nx = targetEntity.baseX + cos(pushAngle) * pushDist
                        ny = targetEntity.baseY + sin(pushAngle) * pushDist * Self.boardAspectRatio
                        if spec.pattern == .crossTraffic {
                            nx = DeterministicMath.wrap(value: nx, minBound: 0.0, maxBound: 1.0)
                            ny = DeterministicMath.wrap(value: ny, minBound: 0.0, maxBound: 1.0)
                        } else {
                            if nx < marginX || nx > 1.0 - marginX {
                                nx = targetEntity.baseX - cos(pushAngle) * pushDist
                            }
                            if ny < marginY || ny > 1.0 - marginY {
                                ny = targetEntity.baseY - sin(pushAngle) * pushDist * Self.boardAspectRatio
                            }
                            nx = DeterministicMath.clamp(nx, min: marginX, max: 1.0 - marginX)
                            ny = DeterministicMath.clamp(ny, min: marginY, max: 1.0 - marginY)
                        }
                    }
                }

                var newOrbitA0 = decoy.orbitAngle0
                var newOrbitRX = decoy.orbitRadiusX
                var newOrbitRY = decoy.orbitRadiusY
                if isOrbitalBoard {
                    newOrbitA0 = decoy.orbitAngle0 + .pi
                    if newOrbitRX < coreClearance * 0.65 {
                        newOrbitRX = min(0.42, coreClearance * 0.85)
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
                    scaleFactor: 1.0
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
        // Strictly identical uniform diameter for every entity on every level!
        let d = levelSpec.faceDiameterNormalized
        let halfD = d * 0.5
        let minX = min(0.16, halfD + 0.012)
        let maxX = 1.0 - minX
        let minY = min(0.14, (halfD * Self.boardAspectRatio) + 0.012)
        let maxY = 1.0 - minY

        var x = entity.baseX
        var y = entity.baseY

        switch levelSpec.pattern {
        case .staticGrid, .stationaryClutter:
            // Authentic stationary Wanted! board — rock-still portraits
            break

        case .scrollingLanes:
            // Seamless modulo-1.0 horizontal wrap so no face (especially target) ever vanishes off-screen
            x = DeterministicMath.wrap(
                value: entity.baseX + entity.velX * t,
                minBound: 0.0,
                maxBound: 1.0
            )

        case .crossTraffic:
            // Seamless modulo-1.0 wrap on active travel axis; twin ghost draws bridge viewport edges
            if abs(entity.velX) > 1e-6 {
                x = DeterministicMath.wrap(
                    value: entity.baseX + entity.velX * t,
                    minBound: 0.0,
                    maxBound: 1.0
                )
            }
            if abs(entity.velY) > 1e-6 {
                y = DeterministicMath.wrap(
                    value: entity.baseY + entity.velY * t,
                    minBound: 0.0,
                    maxBound: 1.0
                )
            }

        case .elasticBounce, .spotlightDarkness:
            x = DeterministicMath.triangleWave(value: entity.baseX + entity.velX * t, minBound: minX, maxBound: maxX)
            y = DeterministicMath.triangleWave(value: entity.baseY + entity.velY * t, minBound: minY, maxBound: maxY)

        case .swirlOrbit:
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
        let p1 = spotlightPhase1
        let p2 = spotlightPhase2
        let p3 = spotlightPhase3

        let beam1 = SpotlightBeam(
            x: 0.5 + 0.36 * sin(t * 0.85 + p1),
            y: 0.5 + 0.38 * cos(t * 0.65 + p1 * 0.5),
            radius: 0.27
        )
        let beam2 = SpotlightBeam(
            x: 0.5 + 0.35 * cos(t * 0.74 + p2),
            y: 0.5 + 0.37 * sin(t * 0.92 + p2 * 0.7),
            radius: 0.25
        )
        let targetPose = pose(for: entities[targetEntityIndex], at: t)
        let beam3 = SpotlightBeam(
            x: DeterministicMath.clamp(targetPose.x + 0.22 * sin(t * 0.95 + p3), min: 0.14, max: 0.86),
            y: DeterministicMath.clamp(targetPose.y + 0.22 * cos(t * 0.78 + p3), min: 0.14, max: 0.86),
            radius: 0.23
        )
        return [beam1, beam2, beam3]
    }

    /// Returns normalized `(dx, dy)` draw offsets so wrapping lanes render seamlessly across board edges.
    public func wrappedDrawOffsets(for pose: EntityPose) -> [(dx: Double, dy: Double)] {
        let wrapsX = (levelSpec.pattern == .scrollingLanes || levelSpec.pattern == .crossTraffic)
        let wrapsY = (levelSpec.pattern == .crossTraffic)
        guard wrapsX || wrapsY else { return [(0.0, 0.0)] }

        let halfX = pose.diameter * 0.55
        let halfY = halfX * Self.boardAspectRatio

        var xOffsets: [Double] = [0.0]
        if wrapsX {
            if pose.x < halfX { xOffsets.append(1.0) }
            if pose.x > 1.0 - halfX { xOffsets.append(-1.0) }
        }
        var yOffsets: [Double] = [0.0]
        if wrapsY {
            if pose.y < halfY { yOffsets.append(1.0) }
            if pose.y > 1.0 - halfY { yOffsets.append(-1.0) }
        }

        var result: [(dx: Double, dy: Double)] = []
        result.reserveCapacity(xOffsets.count * yOffsets.count)
        for dx in xOffsets {
            for dy in yOffsets {
                result.append((dx, dy))
            }
        }
        return result
    }

    /// Exact deterministic hit-testing used identically on client (0ms local feedback)
    /// and host (`MatchArbiter` authoritative verification), honoring seamless seam wrap.
    public func hitTest(
        normalizedX: Double,
        normalizedY: Double,
        at elapsedSeconds: Double
    ) -> BoardHitResult {
        let targetEntity = entities[targetEntityIndex]
        let targetPose = pose(for: targetEntity, at: elapsedSeconds)
        let targetDist = Self.patternDistance(
            pattern: levelSpec.pattern,
            x1: normalizedX, y1: normalizedY,
            x2: targetPose.x, y2: targetPose.y
        )
        // Slight finger-friendly forgiveness (+12%) on the target circle
        let targetHitRadius = (targetPose.diameter * 0.5) * 1.12

        if targetDist <= targetHitRadius {
            // Confirm no higher-layer decoy sits squarely over the exact tapped spot
            var blockedByUpperDecoy = false
            if targetEntityIndex + 1 < entities.count {
                for idx in (targetEntityIndex + 1)..<entities.count {
                    let upperPose = pose(for: entities[idx], at: elapsedSeconds)
                    let upperDist = Self.patternDistance(
                        pattern: levelSpec.pattern,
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
            let dist = Self.patternDistance(pattern: levelSpec.pattern, x1: normalizedX, y1: normalizedY, x2: p.x, y2: p.y)
            if dist <= (p.diameter * 0.5) * 0.96 {
                return entity.isTarget ? .hitTarget(entityIndex: idx) : .hitDecoy(entityIndex: idx)
            }
        }

        return .missedEmptySpace
    }

    /// Distance measured in board-width units respecting periodic boundaries on wrapping patterns.
    public static func patternDistance(
        pattern: WantedMotionPattern,
        x1: Double, y1: Double,
        x2: Double, y2: Double
    ) -> Double {
        var dx = x1 - x2
        var dy = y1 - y2
        if pattern == .scrollingLanes || pattern == .crossTraffic {
            if dx > 0.5 { dx -= 1.0 } else if dx < -0.5 { dx += 1.0 }
        }
        if pattern == .crossTraffic {
            if dy > 0.5 { dy -= 1.0 } else if dy < -0.5 { dy += 1.0 }
        }
        return hypot(dx, dy / boardAspectRatio)
    }

    /// Distance measured in board-width units (`dx` in width units, `dy` scaled by `1 / aspectRatio`).
    public static func aspectDistance(x1: Double, y1: Double, x2: Double, y2: Double) -> Double {
        let dx = x1 - x2
        let dy = (y1 - y2) / boardAspectRatio
        return hypot(dx, dy)
    }
}
