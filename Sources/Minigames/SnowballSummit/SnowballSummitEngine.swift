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
    public var snowballRadius: Double = SnowballSummitEngine.bumperRadius
    public var isAlive: Bool = true
    public var knockouts: Int = 0
    public var survivedMs: Int = 0
    public var lastHitByPlayerId: String? = nil
    public var stunRemaining: Double = 0
    public var boostCooldown: Double = 0
    public var fallProgress: Double = 0 // 0 = on summit, 0..1 = tumbling off cliff
    public var rollDistance: Double = 0
    public var lastThrowAt: Double = -10.0 // timestamp of last ram-boost burst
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
    public var launchedOwners: [String] = [] // players who triggered a ram-boost dash this tick
    public var impactPoints: [(Double, Double, Double)] = [] // bumper collision points (x, y, radius)
}

/// Pure deterministic mountaintop Bumper-Ball physics modeled after Mario Party's Bumper Balls
/// on an eroding icy summit: steer to build momentum, ram rivals with bouncy elastic collisions,
/// and knock everyone else off the cliff!
public struct SnowballSummitEngine: Sendable {
    public static let matchDurationSeconds: Double = 45.0
    public static let bumperRadius: Double = 0.145
    public static let boostCooldownSeconds: Double = 1.6
    public static let maxRollSpeed: Double = 0.86

    // Compatibility radius constants
    public static let minSnowballRadius: Double = bumperRadius
    public static let maxSnowballRadius: Double = bumperRadius * 1.15
    public static let minLaunchRadius: Double = bumperRadius
    public static let playerBodyRadius: Double = bumperRadius

    public private(set) var players: [SnowballPlayerState] = []
    /// Empty in Bumper mode (kept for wire snapshot schema compatibility).
    public private(set) var projectiles: [SnowballProjectile] = []
    public private(set) var elapsedSeconds: Double = 0.0
    private var rng: SplitMix64

    public var currentArenaRadius: Double {
        // Gentle edge ice erosion after 18s to guarantee decisive bumper knock-offs
        guard elapsedSeconds > 18.0 else { return 1.0 }
        let shrinkFrac = min(1.0, (elapsedSeconds - 18.0) / 27.0)
        return 1.0 - shrinkFrac * 0.24
    }

    public init(seed: UInt64, roster: [PartyPlayerStanding]) {
        self.rng = SplitMix64(seed: seed)
        let count = max(1, roster.count)
        self.players = roster.enumerated().map { idx, entry in
            let angle = (Double(idx) / Double(count)) * 2.0 * .pi - .pi * 0.75
            let spawnR = 0.48
            return SnowballPlayerState(
                id: entry.playerId,
                displayName: entry.displayName,
                character: entry.character,
                isBot: entry.isBot,
                x: cos(angle) * spawnR,
                y: sin(angle) * spawnR,
                facingAngle: angle + .pi,
                snowballRadius: Self.bumperRadius
            )
        }
    }

    /// Triggers a snappy ramming speed burst along the player's facing direction (short cooldown).
    /// Also works as a clutch recovery burst if bumped near the cliff edge!
    @discardableResult
    public mutating func triggerBumpBoost(playerId: String) -> Bool {
        guard let idx = players.firstIndex(where: { $0.id == playerId }),
              players[idx].isAlive,
              players[idx].boostCooldown <= 0.01 else {
            return false
        }

        let dirX = cos(players[idx].facingAngle)
        let dirY = sin(players[idx].facingAngle)
        players[idx].vx = dirX * (Self.maxRollSpeed * 1.48)
        players[idx].vy = dirY * (Self.maxRollSpeed * 1.48)
        players[idx].stunRemaining = 0
        players[idx].boostCooldown = Self.boostCooldownSeconds
        players[idx].lastThrowAt = elapsedSeconds
        return true
    }

    /// Advances all bumper balls, AI bots, elastic bumper-to-bumper knockbacks, and cliff drop-offs by `dt`.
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

        // 1. Update rolling momentum, AI steering, and optional ram-boost bursts
        for i in players.indices {
            if !players[i].isAlive {
                players[i].fallProgress = min(1.0, players[i].fallProgress + dt * 1.6)
                players[i].x += players[i].vx * dt * 0.45
                players[i].y += players[i].vy * dt * 0.45
                continue
            }

            players[i].survivedMs = elapsedMs
            if players[i].stunRemaining > 0 {
                players[i].stunRemaining = max(0, players[i].stunRemaining - dt)
            }
            if players[i].boostCooldown > 0 {
                players[i].boostCooldown = max(0, players[i].boostCooldown - dt)
            }

            var moveX = 0.0
            var moveY = 0.0
            var wantBoost = false

            if players[i].isBot {
                let botDecision = computeBotDecision(forIndex: i, arenaRadius: arenaR)
                moveX = botDecision.dx
                moveY = botDecision.dy
                wantBoost = botDecision.boost
            } else if let input = humanInputs[players[i].id] {
                moveX = input.dx
                moveY = input.dy
                wantBoost = input.wantLaunch
            }

            let inputMag = hypot(moveX, moveY)
            if inputMag > 0.08 && players[i].stunRemaining <= 0 {
                let nx = moveX / max(1.0, inputMag)
                let ny = moveY / max(1.0, inputMag)
                // Smooth responsive acceleration with slight icy inertia for satisfying bumper physics!
                let accelBlend = min(1.0, dt * 6.2)
                players[i].vx += (nx * Self.maxRollSpeed - players[i].vx) * accelBlend
                players[i].vy += (ny * Self.maxRollSpeed - players[i].vy) * accelBlend
                players[i].facingAngle = atan2(ny, nx)
            } else {
                // Slippery snowy plateau friction so bumper knockbacks carry smoothly toward the edge!
                let damping = players[i].stunRemaining > 0 ? pow(0.32, dt) : pow(0.18, dt)
                players[i].vx *= damping
                players[i].vy *= damping
            }

            if wantBoost && triggerBumpBoost(playerId: players[i].id) {
                result.launchedOwners.append(players[i].id)
            }

            // Visual bumper size pulses slightly during an active ram-boost burst
            let boostAge = elapsedSeconds - players[i].lastThrowAt
            let boostPulse = (boostAge >= 0 && boostAge < 0.25) ? (1.0 + sin((boostAge / 0.25) * .pi) * 0.10) : 1.0
            players[i].snowballRadius = Self.bumperRadius * boostPulse

            players[i].x += players[i].vx * dt
            players[i].y += players[i].vy * dt
            players[i].rollDistance += hypot(players[i].vx, players[i].vy) * dt
        }

        // 2. Authentic Mario Party Bumper-Ball Elastic Collisions!
        let minSep = Self.bumperRadius * 2.0
        for i in 0..<players.count where players[i].isAlive {
            for j in (i + 1)..<players.count where players[j].isAlive {
                let dx = players[j].x - players[i].x
                let dy = players[j].y - players[i].y
                let dist = hypot(dx, dy)
                if dist > 1e-4 && dist < minSep {
                    let ux = dx / dist
                    let uy = dy / dist
                    let overlap = (minSep - dist) * 0.52

                    // Separate bumper spheres cleanly
                    players[i].x -= ux * overlap
                    players[i].y -= uy * overlap
                    players[j].x += ux * overlap
                    players[j].y += uy * overlap

                    // Relative approach speed along collision normal
                    let relVn = (players[i].vx - players[j].vx) * ux + (players[i].vy - players[j].vy) * uy
                    if relVn > -0.18 {
                        let speedI = hypot(players[i].vx, players[i].vy)
                        let speedJ = hypot(players[j].vx, players[j].vy)

                        // Lively elastic rubber-bumper bounce + strong momentum transfer to the slower player!
                        let baseBounce = max(0.74, relVn * 1.35 + 0.42)
                        let pushOnJ = baseBounce * max(0.68, min(1.65, 1.0 + (speedI - speedJ) * 0.72))
                        let pushOnI = baseBounce * max(0.68, min(1.65, 1.0 + (speedJ - speedI) * 0.72))

                        // Keep tangential slide while blasting cleanly along normal
                        let iTanX = players[i].vx - (players[i].vx * ux + players[i].vy * uy) * ux
                        let iTanY = players[i].vy - (players[i].vx * ux + players[i].vy * uy) * uy
                        let jTanX = players[j].vx - (players[j].vx * ux + players[j].vy * uy) * ux
                        let jTanY = players[j].vy - (players[j].vx * ux + players[j].vy * uy) * uy

                        players[i].vx = iTanX * 0.65 - ux * pushOnI
                        players[i].vy = iTanY * 0.65 - uy * pushOnI
                        players[j].vx = jTanX * 0.65 + ux * pushOnJ
                        players[j].vy = jTanY * 0.65 + uy * pushOnJ

                        // Track last attacker for KO credit & brief recoil stun so knocks carry toward the edge
                        players[i].lastHitByPlayerId = players[j].id
                        players[j].lastHitByPlayerId = players[i].id
                        players[i].stunRemaining = max(players[i].stunRemaining, speedJ >= speedI ? 0.16 : 0.08)
                        players[j].stunRemaining = max(players[j].stunRemaining, speedI >= speedJ ? 0.16 : 0.08)

                        let midX = (players[i].x + players[j].x) * 0.5
                        let midY = (players[i].y + players[j].y) * 0.5
                        result.impactPoints.append((midX, midY, Self.bumperRadius * 1.15))
                    }
                }
            }
        }

        // 3. Cliff drop-off eliminations!
        for i in players.indices where players[i].isAlive {
            let distFromCenter = hypot(players[i].x, players[i].y)
            if distFromCenter > arenaR + 0.02 {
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

    /// Builds a compact, authoritative world snapshot of every bumper ball on the summit.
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
            projectiles: [],
            launchedOwners: launchedOwners,
            recentImpacts: impacts.map { SnowballImpactEvent(x: $0.0, y: $0.1, radius: $0.2) },
            newlyEliminatedIds: eliminatedIds
        )
    }

    /// Reconciles client visual state smoothly with an authoritative Host bumper snapshot.
    public mutating func applyAuthoritativeSnapshot(_ snapshot: SnowballWorldSnapshot, localPlayerId: String) {
        self.elapsedSeconds = snapshot.elapsedSeconds

        for s in snapshot.players {
            guard let idx = players.firstIndex(where: { $0.id == s.id }) else { continue }
            let isLocal = (s.id == localPlayerId)
            let err = hypot(s.x - players[idx].x, s.y - players[idx].y)

            if !s.isAlive || s.stunRemaining > 0.01 || err > 0.22 {
                players[idx].x = s.x
                players[idx].y = s.y
            } else {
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
            let boostAge = snapshot.elapsedSeconds - s.lastThrowAt
            players[idx].boostCooldown = (boostAge >= 0 && boostAge < Self.boostCooldownSeconds)
                ? (Self.boostCooldownSeconds - boostAge)
                : 0.0
        }

        self.projectiles = []
    }

    /// Smoothly extrapolates 60Hz/120Hz client visuals between 30Hz Host bumper snapshots.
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
                players[i].x += players[i].vx * dt * 0.45
                players[i].y += players[i].vy * dt * 0.45
                continue
            }

            if players[i].stunRemaining > 0 {
                players[i].stunRemaining = max(0, players[i].stunRemaining - dt)
            }
            if players[i].boostCooldown > 0 {
                players[i].boostCooldown = max(0, players[i].boostCooldown - dt)
            }

            if players[i].id == localPlayerId && players[i].stunRemaining <= 0 {
                let inputMag = hypot(localInput.dx, localInput.dy)
                if inputMag > 0.08 {
                    let nx = localInput.dx / max(1.0, inputMag)
                    let ny = localInput.dy / max(1.0, inputMag)
                    let accelBlend = min(1.0, dt * 6.2)
                    players[i].vx += (nx * Self.maxRollSpeed - players[i].vx) * accelBlend
                    players[i].vy += (ny * Self.maxRollSpeed - players[i].vy) * accelBlend
                    players[i].facingAngle = atan2(ny, nx)
                } else {
                    let damping = pow(0.18, dt)
                    players[i].vx *= damping
                    players[i].vy *= damping
                }
            }

            players[i].x += players[i].vx * dt
            players[i].y += players[i].vy * dt
            players[i].rollDistance += hypot(players[i].vx, players[i].vy) * dt
        }
    }

    // MARK: - Aggressive Bumper-Ball Bot AI

    private mutating func computeBotDecision(forIndex idx: Int, arenaRadius: Double) -> (dx: Double, dy: Double, boost: Bool) {
        let me = players[idx]

        // Priority 1: Stay safely away from the icy cliff drop-off!
        let distCenter = hypot(me.x, me.y)
        if distCenter > arenaRadius * 0.68 {
            return (-me.x / max(0.01, distCenter), -me.y / max(0.01, distCenter), false)
        }

        // Priority 2: Target the living rival closest to the cliff edge (or nearest) and RAM them!
        var bestTarget: SnowballPlayerState?
        var bestScore = -Double.greatestFiniteMagnitude
        for other in players where other.isAlive && other.id != me.id {
            let edgeVulnerability = hypot(other.x, other.y) * 1.4
            let dist = hypot(other.x - me.x, other.y - me.y)
            let priority = edgeVulnerability - dist * 0.75
            if priority > bestScore {
                bestScore = priority
                bestTarget = other
            }
        }

        guard let target = bestTarget else { return (0, 0, false) }
        let toX = target.x - me.x
        let toY = target.y - me.y
        let dist = max(0.01, hypot(toX, toY))
        let targetAngle = atan2(toY, toX)
        let angleDiff = abs(atan2(sin(targetAngle - me.facingAngle), cos(targetAngle - me.facingAngle)))

        // Fire a ram-boost when lined up to smash the rival off the edge (while bot itself is safely inside)!
        let shouldBoost = (me.boostCooldown <= 0.01 && dist < 0.70 && dist > 0.24 && angleDiff < 0.35 && distCenter < arenaRadius * 0.56)
        return (toX / dist, toY / dist, shouldBoost)
    }
}
