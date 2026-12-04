import Foundation

public struct SnowballPlayerState: Identifiable, Sendable, Equatable {
    public let id: String
    public let displayName: String
    public let character: PlayableCharacter
    public let isBot: Bool
    public var x: Double // arena coords in [-1, 1]
    public var y: Double
    public var vx: Double = 0
    public var vy: Double = 0
    public var facingAngle: Double = 0
    public var snowballRadius: Double = 0.06
    public var isAlive: Bool = true
    public var knockouts: Int = 0
    public var survivedMs: Int = 0
    public var lastHitByPlayerId: String? = nil
    public var stunRemaining: Double = 0
    public var fallProgress: Double = 0 // 0 = on summit, 0..1 = tumbling off cliff
    public var rollDistance: Double = 0
    public var lastThrowAt: Double = -10.0
    public var lastActionSeq: Int = 0
}

public struct SnowballProjectile: Identifiable, Sendable, Equatable {
    public let id: Int
    public let ownerId: String
    public let ownerCharacter: PlayableCharacter
    public var x: Double
    public var y: Double
    public var vx: Double
    public var vy: Double
    public var radius: Double
    public var rollDistance: Double = 0
    public var age: Double = 0
}

public struct SnowTrackPoint: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let x: Double
    public let y: Double
    public let radius: Double
    public let createdAt: Double
}

public struct SnowKOCallout: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let x: Double
    public let y: Double
    public let text: String
    public let createdAt: Double
}

public struct SnowBurstEffect: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let x: Double
    public let y: Double
    public let radius: Double
    public let createdAt: Double
}

public struct SnowballStepResult: Sendable {
    public var eliminatedPlayerIds: [String] = []
    public var launchedOwners: [String] = []
    public var impactPoints: [(Double, Double, Double)] = []
}

/// Pure deterministic mountaintop snowball brawl physics modeled after Mario Party 3's Snowball Summit.
public struct SnowballSummitEngine: Sendable {
    public static let matchDurationSeconds: Double = 45.0
    public static let minSnowballRadius: Double = 0.055
    public static let maxSnowballRadius: Double = 0.215
    public static let minLaunchRadius: Double = 0.085
    public static let playerBodyRadius: Double = 0.095

    public private(set) var players: [SnowballPlayerState] = []
    public private(set) var projectiles: [SnowballProjectile] = []
    public private(set) var elapsedSeconds: Double = 0.0
    private var nextProjectileId: Int = 1
    private var rng: SplitMix64

    public var currentArenaRadius: Double {
        // Gentle edge ice erosion after 18s to guarantee decisive finishes
        guard elapsedSeconds > 18.0 else { return 1.0 }
        let shrinkFrac = min(1.0, (elapsedSeconds - 18.0) / 27.0)
        return 1.0 - shrinkFrac * 0.22
    }

    public init(seed: UInt64, roster: [PartyPlayerStanding]) {
        self.rng = SplitMix64(seed: seed)
        let count = max(1, roster.count)
        self.players = roster.enumerated().map { idx, entry in
            let angle = (Double(idx) / Double(count)) * 2.0 * .pi - .pi * 0.75
            let spawnR = 0.50
            return SnowballPlayerState(
                id: entry.playerId,
                displayName: entry.displayName,
                character: entry.character,
                isBot: entry.isBot,
                x: cos(angle) * spawnR,
                y: sin(angle) * spawnR,
                facingAngle: angle + .pi,
                snowballRadius: Self.minSnowballRadius
            )
        }
    }

    /// Launches a player's packed snowball straight along their facing vector.
    @discardableResult
    public mutating func launchSnowball(playerId: String) -> Bool {
        guard let idx = players.firstIndex(where: { $0.id == playerId }),
              players[idx].isAlive,
              players[idx].stunRemaining <= 0,
              players[idx].snowballRadius >= Self.minLaunchRadius else {
            return false
        }

        let p = players[idx]
        let launchSpeed = 1.38 + (Self.maxSnowballRadius - p.snowballRadius) * 1.4
        let dirX = cos(p.facingAngle)
        let dirY = sin(p.facingAngle)
        let offset = Self.playerBodyRadius + p.snowballRadius + 0.03

        let proj = SnowballProjectile(
            id: nextProjectileId,
            ownerId: p.id,
            ownerCharacter: p.character,
            x: p.x + dirX * offset,
            y: p.y + dirY * offset,
            vx: dirX * launchSpeed,
            vy: dirY * launchSpeed,
            radius: p.snowballRadius
        )
        nextProjectileId += 1
        projectiles.append(proj)

        // Small recoil & reset packed snowball
        players[idx].snowballRadius = Self.minSnowballRadius
        players[idx].lastThrowAt = elapsedSeconds
        players[idx].vx -= dirX * 0.14
        players[idx].vy -= dirY * 0.14
        return true
    }

    /// Advances all players, AI bots, snowball packing, projectile collisions, and cliff drop-offs by `dt`.
    @discardableResult
    public mutating func step(
        dt: Double,
        humanInputs: [String: (dx: Double, dy: Double, wantLaunch: Bool)]
    ) -> SnowballStepResult {
        guard dt > 0 else { return SnowballStepResult() }
        elapsedSeconds += dt
        let elapsedMs = Int((elapsedSeconds * 1000.0).rounded())
        let arenaR = currentArenaRadius
        var result = SnowballStepResult()

        // 1. Update player movement, AI decisions, and snowball packing
        for i in players.indices {
            if !players[i].isAlive {
                players[i].fallProgress = min(1.0, players[i].fallProgress + dt * 1.6)
                players[i].x += players[i].vx * dt * 0.4
                players[i].y += players[i].vy * dt * 0.4
                continue
            }

            players[i].survivedMs = elapsedMs
            if players[i].stunRemaining > 0 {
                players[i].stunRemaining = max(0, players[i].stunRemaining - dt)
            }

            var moveX = 0.0
            var moveY = 0.0
            var shouldLaunch = false

            if players[i].isBot {
                let botDecision = computeBotDecision(forIndex: i, arenaRadius: arenaR)
                moveX = botDecision.dx
                moveY = botDecision.dy
                shouldLaunch = botDecision.launch
            } else if let input = humanInputs[players[i].id] {
                moveX = input.dx
                moveY = input.dy
                shouldLaunch = input.wantLaunch
            }

            let inputMag = hypot(moveX, moveY)
            if inputMag > 0.08 && players[i].stunRemaining <= 0 {
                let nx = moveX / max(1.0, inputMag)
                let ny = moveY / max(1.0, inputMag)
                let weightPenalty = 1.0 - ((players[i].snowballRadius - Self.minSnowballRadius) / (Self.maxSnowballRadius - Self.minSnowballRadius)) * 0.30
                let maxSpeed = 0.68 * weightPenalty

                players[i].vx += (nx * maxSpeed - players[i].vx) * min(1.0, dt * 8.5)
                players[i].vy += (ny * maxSpeed - players[i].vy) * min(1.0, dt * 8.5)
                players[i].facingAngle = atan2(ny, nx)

                // Pack snow while rolling forward!
                let growthRate = 0.072 * min(1.0, inputMag)
                players[i].snowballRadius = min(Self.maxSnowballRadius, players[i].snowballRadius + growthRate * dt)
            } else {
                // Frosty mountain friction
                let damping = pow(0.08, dt)
                players[i].vx *= damping
                players[i].vy *= damping
            }

            players[i].x += players[i].vx * dt
            players[i].y += players[i].vy * dt
            players[i].rollDistance += hypot(players[i].vx, players[i].vy) * dt

            if shouldLaunch && launchSnowball(playerId: players[i].id) {
                result.launchedOwners.append(players[i].id)
            }
        }

        // 2. Gentle player-to-player bumping on the summit
        for i in 0..<players.count where players[i].isAlive {
            for j in (i + 1)..<players.count where players[j].isAlive {
                let dx = players[j].x - players[i].x
                let dy = players[j].y - players[i].y
                let dist = hypot(dx, dy)
                let minSep = Self.playerBodyRadius * 2.0
                if dist > 1e-4 && dist < minSep {
                    let push = (minSep - dist) * 0.5
                    let ux = dx / dist
                    let uy = dy / dist
                    players[i].x -= ux * push
                    players[i].y -= uy * push
                    players[j].x += ux * push
                    players[j].y += uy * push
                }
            }
        }

        // 3. Advance launched snowballs & check snowball-vs-snowball and snowball-vs-player hits!
        var deadProjectileIndices = Set<Int>()

        for i in projectiles.indices {
            projectiles[i].x += projectiles[i].vx * dt
            projectiles[i].y += projectiles[i].vy * dt
            projectiles[i].rollDistance += hypot(projectiles[i].vx, projectiles[i].vy) * dt
            projectiles[i].age += dt
            // Slight rolling snow growth while sliding on summit
            projectiles[i].radius = min(Self.maxSnowballRadius * 1.08, projectiles[i].radius + 0.012 * dt)

            if hypot(projectiles[i].x, projectiles[i].y) > 1.45 || projectiles[i].age > 3.5 {
                deadProjectileIndices.insert(i)
            }
        }

        // Snowball vs. Snowball crush collisions
        for i in 0..<projectiles.count where !deadProjectileIndices.contains(i) {
            for j in (i + 1)..<projectiles.count where !deadProjectileIndices.contains(j) {
                let dx = projectiles[j].x - projectiles[i].x
                let dy = projectiles[j].y - projectiles[i].y
                let dist = hypot(dx, dy)
                if dist < (projectiles[i].radius + projectiles[j].radius) * 0.88 {
                    let midX = (projectiles[i].x + projectiles[j].x) * 0.5
                    let midY = (projectiles[i].y + projectiles[j].y) * 0.5
                    result.impactPoints.append((midX, midY, max(projectiles[i].radius, projectiles[j].radius)))

                    if projectiles[i].radius > projectiles[j].radius * 1.18 {
                        deadProjectileIndices.insert(j)
                        projectiles[i].radius = max(Self.minSnowballRadius, projectiles[i].radius - 0.03)
                    } else if projectiles[j].radius > projectiles[i].radius * 1.18 {
                        deadProjectileIndices.insert(i)
                        projectiles[j].radius = max(Self.minSnowballRadius, projectiles[j].radius - 0.03)
                    } else {
                        deadProjectileIndices.insert(i)
                        deadProjectileIndices.insert(j)
                    }
                }
            }
        }

        // Snowball vs. Rival Character knockback!
        for pIdx in projectiles.indices where !deadProjectileIndices.contains(pIdx) {
            let proj = projectiles[pIdx]
            for cIdx in players.indices where players[cIdx].isAlive && players[cIdx].id != proj.ownerId {
                let dx = players[cIdx].x - proj.x
                let dy = players[cIdx].y - proj.y
                let dist = hypot(dx, dy)
                if dist < (proj.radius + Self.playerBodyRadius) * 0.92 {
                    let pSpeed = max(0.1, hypot(proj.vx, proj.vy))
                    let dirX = proj.vx / pSpeed
                    let dirY = proj.vy / pSpeed
                    let sizeFactor = (proj.radius - Self.minSnowballRadius) / (Self.maxSnowballRadius - Self.minSnowballRadius)
                    let knockback = 1.05 + sizeFactor * 1.65

                    players[cIdx].vx = dirX * knockback
                    players[cIdx].vy = dirY * knockback
                    players[cIdx].stunRemaining = 0.25 + sizeFactor * 0.30
                    players[cIdx].snowballRadius = Self.minSnowballRadius
                    players[cIdx].lastHitByPlayerId = proj.ownerId

                    deadProjectileIndices.insert(pIdx)
                    result.impactPoints.append((players[cIdx].x, players[cIdx].y, proj.radius * 1.2))
                    break
                }
            }
        }

        if !deadProjectileIndices.isEmpty {
            projectiles = projectiles.enumerated()
                .filter { !deadProjectileIndices.contains($0.offset) }
                .map(\.element)
        }

        // 4. Cliff drop-off eliminations!
        for i in players.indices where players[i].isAlive {
            let distFromCenter = hypot(players[i].x, players[i].y)
            if distFromCenter > arenaR + 0.03 {
                players[i].isAlive = false
                players[i].survivedMs = elapsedMs
                players[i].fallProgress = 0.05
                result.eliminatedPlayerIds.append(players[i].id)

                if let attackerId = players[i].lastHitByPlayerId,
                   let aIdx = players.firstIndex(where: { $0.id == attackerId }) {
                    players[aIdx].knockouts += 1
                }
            }
        }

        return result
    }

    /// Builds a compact, authoritative world snapshot of every player, bot, and projectile on the summit.
    public func makeWorldSnapshot(
        epoch: UInt64,
        seq: UInt32,
        launchedOwners: [String] = [],
        impacts: [(Double, Double, Double)] = [],
        eliminatedIds: [String] = []
    ) -> SnowballWorldSnapshot {
        SnowballWorldSnapshot(
            epoch: epoch,
            seq: seq,
            elapsedSeconds: elapsedSeconds,
            players: players.map { p in
                SnowballPlayerSnapshot(
                    id: p.id,
                    x: p.x,
                    y: p.y,
                    vx: p.vx,
                    vy: p.vy,
                    facingAngle: p.facingAngle,
                    snowballRadius: p.snowballRadius,
                    isAlive: p.isAlive,
                    knockouts: p.knockouts,
                    survivedMs: p.survivedMs,
                    stunRemaining: p.stunRemaining,
                    fallProgress: p.fallProgress,
                    rollDistance: p.rollDistance,
                    lastThrowAt: p.lastThrowAt
                )
            },
            projectiles: projectiles.map { pr in
                SnowballProjectileSnapshot(
                    id: pr.id,
                    ownerId: pr.ownerId,
                    ownerCharacter: pr.ownerCharacter,
                    x: pr.x,
                    y: pr.y,
                    vx: pr.vx,
                    vy: pr.vy,
                    radius: pr.radius,
                    rollDistance: pr.rollDistance,
                    age: pr.age
                )
            },
            launchedOwners: launchedOwners,
            recentImpacts: impacts.map { SnowballImpactEvent(x: $0.0, y: $0.1, radius: $0.2) },
            newlyEliminatedIds: eliminatedIds
        )
    }

    /// Reconciles client visual state smoothly with an authoritative Host snapshot.
    /// Projectiles, collisions, knockbacks, bots, and eliminations come 100% from Host (zero phantom/glitching balls!).
    public mutating func applyAuthoritativeSnapshot(_ snapshot: SnowballWorldSnapshot, localPlayerId: String) {
        self.elapsedSeconds = snapshot.elapsedSeconds

        for s in snapshot.players {
            guard let idx = players.firstIndex(where: { $0.id == s.id }) else { continue }
            let isLocal = (s.id == localPlayerId)
            let err = hypot(s.x - players[idx].x, s.y - players[idx].y)

            if !s.isAlive || s.stunRemaining > 0.01 || err > 0.22 {
                // Hard snap immediately on KO, hit-stun knockback, or large drift so impacts feel instant
                players[idx].x = s.x
                players[idx].y = s.y
            } else {
                // Smooth reconciliation between 30Hz host snapshots
                let blend = isLocal ? 0.50 : 0.72
                players[idx].x += (s.x - players[idx].x) * blend
                players[idx].y += (s.y - players[idx].y) * blend
            }

            players[idx].vx = s.vx
            players[idx].vy = s.vy
            players[idx].facingAngle = s.facingAngle
            players[idx].snowballRadius = s.snowballRadius
            players[idx].isAlive = s.isAlive
            players[idx].knockouts = s.knockouts
            players[idx].survivedMs = s.survivedMs
            players[idx].stunRemaining = s.stunRemaining
            players[idx].fallProgress = s.fallProgress
            players[idx].rollDistance = s.rollDistance
            players[idx].lastThrowAt = s.lastThrowAt
        }

        self.projectiles = snapshot.projectiles.map { pr in
            SnowballProjectile(
                id: pr.id,
                ownerId: pr.ownerId,
                ownerCharacter: pr.ownerCharacter,
                x: pr.x,
                y: pr.y,
                vx: pr.vx,
                vy: pr.vy,
                radius: pr.radius,
                rollDistance: pr.rollDistance,
                age: pr.age
            )
        }
    }

    /// Advances smooth 60Hz/120Hz client-side dead-reckoning & local movement prediction between 30Hz Host snapshots.
    /// Does NOT spawn phantom projectiles or run conflicting client collisions.
    public mutating func extrapolateClientVisuals(
        dt: Double,
        localPlayerId: String,
        localInput: (dx: Double, dy: Double)
    ) {
        guard dt > 0 else { return }
        elapsedSeconds += dt

        for i in players.indices {
            if !players[i].isAlive {
                players[i].fallProgress = min(1.0, players[i].fallProgress + dt * 1.6)
                players[i].x += players[i].vx * dt * 0.4
                players[i].y += players[i].vy * dt * 0.4
                continue
            }

            if players[i].stunRemaining > 0 {
                players[i].stunRemaining = max(0, players[i].stunRemaining - dt)
            }

            if players[i].id == localPlayerId && players[i].stunRemaining <= 0 {
                let inputMag = hypot(localInput.dx, localInput.dy)
                if inputMag > 0.08 {
                    let nx = localInput.dx / max(1.0, inputMag)
                    let ny = localInput.dy / max(1.0, inputMag)
                    let weightPenalty = 1.0 - ((players[i].snowballRadius - Self.minSnowballRadius) / (Self.maxSnowballRadius - Self.minSnowballRadius)) * 0.30
                    let maxSpeed = 0.68 * weightPenalty
                    players[i].vx += (nx * maxSpeed - players[i].vx) * min(1.0, dt * 8.5)
                    players[i].vy += (ny * maxSpeed - players[i].vy) * min(1.0, dt * 8.5)
                    players[i].facingAngle = atan2(ny, nx)
                } else {
                    let damping = pow(0.08, dt)
                    players[i].vx *= damping
                    players[i].vy *= damping
                }
            }

            players[i].x += players[i].vx * dt
            players[i].y += players[i].vy * dt
            players[i].rollDistance += hypot(players[i].vx, players[i].vy) * dt
        }

        for i in projectiles.indices {
            projectiles[i].x += projectiles[i].vx * dt
            projectiles[i].y += projectiles[i].vy * dt
            projectiles[i].rollDistance += hypot(projectiles[i].vx, projectiles[i].vy) * dt
            projectiles[i].age += dt
        }
    }

    public mutating func syncRemotePlayer(
        playerId: String,
        x: Double,
        y: Double,
        snowballRadius: Double,
        facingAngle: Double,
        isAlive: Bool,
        actionSeq: Int
    ) {
        guard let idx = players.firstIndex(where: { $0.id == playerId }) else { return }
        players[idx].x = x
        players[idx].y = y
        players[idx].snowballRadius = snowballRadius
        players[idx].facingAngle = facingAngle
        players[idx].isAlive = isAlive
        if actionSeq > players[idx].lastActionSeq {
            players[idx].lastActionSeq = actionSeq
            _ = launchSnowball(playerId: playerId)
        }
    }

    // MARK: - Smart Mountain Bot AI

    private mutating func computeBotDecision(forIndex idx: Int, arenaRadius: Double) -> (dx: Double, dy: Double, launch: Bool) {
        let me = players[idx]

        // Priority 1: Stay safely away from the icy cliff edge!
        let distCenter = hypot(me.x, me.y)
        if distCenter > arenaRadius * 0.72 {
            return (-me.x / max(0.01, distCenter), -me.y / max(0.01, distCenter), false)
        }

        // Priority 2: Dodge incoming hostile snowballs heading toward us
        for proj in projectiles where proj.ownerId != me.id {
            let toMeX = me.x - proj.x
            let toMeY = me.y - proj.y
            let dist = hypot(toMeX, toMeY)
            if dist < 0.55 {
                let dot = toMeX * proj.vx + toMeY * proj.vy
                if dot > 0 {
                    // Sidestep perpendicular to incoming snowball velocity
                    let perpX = -proj.vy
                    let perpY = proj.vx
                    let mag = max(0.01, hypot(perpX, perpY))
                    return (perpX / mag, perpY / mag, false)
                }
            }
        }

        // Priority 3: Find nearest living rival, pack snow, aim & launch!
        var nearest: SnowballPlayerState?
        var bestDist = Double.greatestFiniteMagnitude
        for other in players where other.isAlive && other.id != me.id {
            let d = hypot(other.x - me.x, other.y - me.y)
            if d < bestDist {
                bestDist = d
                nearest = other
            }
        }

        guard let target = nearest else { return (0, 0, false) }
        let toTargetX = target.x - me.x
        let toTargetY = target.y - me.y
        let targetAngle = atan2(toTargetY, toTargetX)

        // If snowball is chunky enough and aimed cleanly at target, LAUNCH!
        let desiredRadius = 0.135 + Double(idx % 3) * 0.022
        let angleDiff = abs(atan2(sin(targetAngle - me.facingAngle), cos(targetAngle - me.facingAngle)))
        if me.snowballRadius >= desiredRadius && angleDiff < 0.28 && bestDist < 1.35 {
            return (cos(targetAngle), sin(targetAngle), true)
        }

        // Orbit & pack snow until big enough, then steer toward target to line up aim
        if me.snowballRadius < desiredRadius {
            let orbitAngle = atan2(me.y, me.x) + 1.25
            return (cos(orbitAngle), sin(orbitAngle), false)
        } else {
            return (cos(targetAngle), sin(targetAngle), false)
        }
    }
}
