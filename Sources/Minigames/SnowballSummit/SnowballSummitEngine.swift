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
    public var fallProgress: Double = 0 // 0 = on summit, 0..1 = tumbling off cliff
    public var rollDistance: Double = 0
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
    public var impactPoints: [(Double, Double, Double)] = [] // bumper collision points (x, y, radius)
}

/// Pure deterministic mountaintop Bumper Balls physics modeled directly after Mario Party's
/// icy Bumper Balls minigame:
/// - Deliberate, controllable rolling speed with force-based momentum build-up (no boost gimmick)
/// - Low-friction snowy coasting glide and directional-commitment counter-steering
/// - Subtle cliff-rim tilt gravity once a ball rolls onto the outer ice lip
/// - True 2D equal-mass elastic collisions with Mario Party's Active Ramming Advantage:
///   charging into a slower or stationary rival transfers dominant knockback while keeping
///   the attacker in control; head-on clashes rebound symmetrically.
public struct SnowballSummitEngine: Sendable {
    public static let matchDurationSeconds: Double = 45.0
    public static let bumperRadius: Double = 0.145
    /// Deliberate Mario Party cruising speed (~42% calmer than arcade sprint so positioning & angles shine).
    public static let maxRollSpeed: Double = 0.50
    /// Rolling drive force (driveAcceleration / activeDragRate == maxRollSpeed).
    public static let driveAcceleration: Double = 0.88
    public static let activeDragRate: Double = 1.76
    /// Icy glide drag when releasing the stick (ball smoothly coasts ~1.5 ball widths).
    public static let coastDragRate: Double = 1.15
    /// Rounded ice cliff lip width and outward tilt gravity.
    public static let edgeSlopeZoneWidth: Double = 0.08
    public static let edgeSlopeAccel: Double = 0.55
    /// Elastic bumper collision parameters tuned for Mario Party Active Ramming Advantage.
    public static let restitution: Double = 1.12
    public static let minBumperPop: Double = 0.10
    public static let activeRamBonusFactor: Double = 0.24
    public static let maxBumpSpeed: Double = 0.82
    public static let tangentialRetention: Double = 0.85

    // Compatibility radius constants
    public static let minSnowballRadius: Double = bumperRadius
    public static let maxSnowballRadius: Double = bumperRadius
    public static let minLaunchRadius: Double = bumperRadius
    public static let playerBodyRadius: Double = bumperRadius

    public private(set) var players: [SnowballPlayerState] = []
    /// Always empty in Bumper Balls mode (kept for wire snapshot schema compatibility).
    public private(set) var projectiles: [SnowballProjectile] = []
    public private(set) var elapsedSeconds: Double = 0.0
    private var rng: SplitMix64

    public var currentArenaRadius: Double {
        // Gentle edge ice erosion after 20s so matches finish decisively without feeling rushed
        guard elapsedSeconds > 20.0 else { return 1.0 }
        let shrinkFrac = min(1.0, (elapsedSeconds - 20.0) / 25.0)
        return 1.0 - shrinkFrac * 0.24
    }

    public init(seed: UInt64, roster: [PartyPlayerStanding]) {
        self.rng = SplitMix64(seed: seed)
        let count = max(1, roster.count)
        self.players = roster.enumerated().map { idx, entry in
            let angle = (Double(idx) / Double(count)) * 2.0 * .pi - .pi * 0.75
            let spawnR = 0.46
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

    /// Applies authentic Mario Party Bumper Balls rolling momentum, icy coasting drag,
    /// brief recoil control dampening, and rounded cliff-rim gravity.
    private static func applyMovementPhysics(
        player: inout SnowballPlayerState,
        inputX: Double,
        inputY: Double,
        dt: Double,
        arenaRadius: Double
    ) {
        let inputMag = hypot(inputX, inputY)
        // Taking a hard bump briefly dampens steering authority (35%) instead of freezing controls
        let controlScale = player.stunRemaining > 0.001 ? 0.35 : 1.0

        if inputMag > 0.08 {
            let clampedMag = min(1.0, inputMag)
            let nx = inputX / inputMag
            let ny = inputY / inputMag

            let drag = exp(-activeDragRate * dt)
            player.vx = player.vx * drag + nx * clampedMag * driveAcceleration * controlScale * dt
            player.vy = player.vy * drag + ny * clampedMag * driveAcceleration * controlScale * dt

            if player.stunRemaining <= 0.02 {
                player.facingAngle = atan2(ny, nx)
            }
        } else {
            // Low-friction icy surface glide when neutral stick
            let coastDrag = exp(-coastDragRate * dt)
            player.vx *= coastDrag
            player.vy *= coastDrag
        }

        // Subtle Mario Party cliff-rim tilt gravity once ball rolls onto the outer ice lip
        let distCenter = hypot(player.x, player.y)
        let rimStart = max(0.25, arenaRadius - edgeSlopeZoneWidth)
        if distCenter > rimStart && distCenter > 1e-4 {
            let rimFrac = min(1.0, (distCenter - rimStart) / edgeSlopeZoneWidth)
            let outX = player.x / distCenter
            let outY = player.y / distCenter
            player.vx += outX * (edgeSlopeAccel * rimFrac * dt)
            player.vy += outY * (edgeSlopeAccel * rimFrac * dt)
        }
    }

    /// Advances all bumper balls, tactical AI bots, elastic bumper collisions, and cliff drop-offs by `dt`.
    @discardableResult
    public mutating func step(
        dt: Double,
        humanInputs: [String: (dx: Double, dy: Double)]
    ) -> SnowballStepResult {
        guard dt > 0 else { return SnowballStepResult() }
        elapsedSeconds += dt
        let elapsedMs = Int((elapsedSeconds * 1000.0).rounded())
        let arenaR = currentArenaRadius
        var result = SnowballStepResult()

        // 1. Update rolling momentum, icy coasting, rim slope gravity, and AI steering
        for i in players.indices {
            if !players[i].isAlive {
                players[i].fallProgress = min(1.0, players[i].fallProgress + dt * 1.45)
                players[i].x += players[i].vx * dt * 0.45
                players[i].y += players[i].vy * dt * 0.45
                continue
            }

            players[i].survivedMs = elapsedMs
            if players[i].stunRemaining > 0 {
                players[i].stunRemaining = max(0, players[i].stunRemaining - dt)
            }

            var moveX = 0.0
            var moveY = 0.0

            if players[i].isBot {
                let botDecision = computeBotDecision(forIndex: i, arenaRadius: arenaR)
                moveX = botDecision.dx
                moveY = botDecision.dy
            } else if let input = humanInputs[players[i].id] {
                moveX = input.dx
                moveY = input.dy
            }

            Self.applyMovementPhysics(
                player: &players[i],
                inputX: moveX,
                inputY: moveY,
                dt: dt,
                arenaRadius: arenaR
            )

            players[i].snowballRadius = Self.bumperRadius
            players[i].x += players[i].vx * dt
            players[i].y += players[i].vy * dt
            players[i].rollDistance += hypot(players[i].vx, players[i].vy) * dt
        }

        // 2. Authentic Mario Party Bumper Balls 2D Elastic Collisions + Active Ramming Advantage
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

                    // Project velocities along collision normal (from i -> j)
                    let viN = players[i].vx * ux + players[i].vy * uy
                    let vjN = players[j].vx * ux + players[j].vy * uy
                    let relVn = viN - vjN // positive when approaching

                    if relVn > -0.05 {
                        let closing = max(0.0, relVn)
                        let avgN = 0.5 * (viN + vjN)

                        // Mario Party Active Ramming Rule:
                        // A moving ball striking a slower/stationary ball transfers dominant kinetic energy
                        // to the victim while the rammer absorbs only gentle recoil and stays in control!
                        let ramI = max(0.0, viN)
                        let ramJ = max(0.0, -vjN)
                        let popI = Self.minBumperPop + max(0.0, ramJ - ramI) * Self.activeRamBonusFactor
                        let popJ = Self.minBumperPop + max(0.0, ramI - ramJ) * Self.activeRamBonusFactor

                        var newViN = avgN - 0.5 * Self.restitution * closing - popI
                        var newVjN = avgN + 0.5 * Self.restitution * closing + popJ

                        newViN = max(-Self.maxBumpSpeed, min(Self.maxBumpSpeed, newViN))
                        newVjN = max(-Self.maxBumpSpeed, min(Self.maxBumpSpeed, newVjN))

                        // Preserve 85% of tangential velocity for authentic glancing/side-swipe deflections
                        let iTanX = players[i].vx - viN * ux
                        let iTanY = players[i].vy - viN * uy
                        let jTanX = players[j].vx - vjN * ux
                        let jTanY = players[j].vy - vjN * uy

                        players[i].vx = iTanX * Self.tangentialRetention + newViN * ux
                        players[i].vy = iTanY * Self.tangentialRetention + newViN * uy
                        players[j].vx = jTanX * Self.tangentialRetention + newVjN * ux
                        players[j].vy = jTanY * Self.tangentialRetention + newVjN * uy

                        // Track last attacker for KO credit
                        players[i].lastHitByPlayerId = players[j].id
                        players[j].lastHitByPlayerId = players[i].id

                        if closing > 0.08 {
                            let iStun = ramJ >= ramI ? 0.14 : 0.06
                            let jStun = ramI >= ramJ ? 0.14 : 0.06
                            players[i].stunRemaining = max(players[i].stunRemaining, iStun)
                            players[j].stunRemaining = max(players[j].stunRemaining, jStun)
                        }

                        let midX = (players[i].x + players[j].x) * 0.5
                        let midY = (players[i].y + players[j].y) * 0.5
                        let burstRadius = Self.bumperRadius * (0.95 + min(0.45, closing * 0.55))
                        result.impactPoints.append((midX, midY, burstRadius))
                    }
                }
            }
        }

        // 3. Cliff drop-off eliminations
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
                    lastThrowAt: -10.0
                )
            },
            projectiles: [],
            launchedOwners: [],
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

            if !s.isAlive || s.stunRemaining > 0.01 || err > 0.18 {
                players[idx].x = s.x
                players[idx].y = s.y
            } else {
                let blend = isLocal ? 0.45 : 0.72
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
        }

        self.projectiles = []
    }

    /// Smoothly extrapolates 60Hz/120Hz client visuals between 30Hz Host bumper snapshots
    /// using the exact same Mario Party rolling & icy-coast physics as the Host.
    public mutating func extrapolateClientVisuals(
        dt: Double,
        localPlayerId: String,
        localInput: (dx: Double, dy: Double)
    ) {
        guard dt > 0 else { return }
        elapsedSeconds += dt
        let arenaR = currentArenaRadius

        for i in players.indices {
            if !players[i].isAlive {
                players[i].fallProgress = min(1.0, players[i].fallProgress + dt * 1.45)
                players[i].x += players[i].vx * dt * 0.45
                players[i].y += players[i].vy * dt * 0.45
                continue
            }

            if players[i].stunRemaining > 0 {
                players[i].stunRemaining = max(0, players[i].stunRemaining - dt)
            }

            if players[i].id == localPlayerId {
                Self.applyMovementPhysics(
                    player: &players[i],
                    inputX: localInput.dx,
                    inputY: localInput.dy,
                    dt: dt,
                    arenaRadius: arenaR
                )
            }

            players[i].x += players[i].vx * dt
            players[i].y += players[i].vy * dt
            players[i].rollDistance += hypot(players[i].vx, players[i].vy) * dt
        }
    }

    // MARK: - Tactical Mario Party Bumper Balls Bot AI

    private mutating func computeBotDecision(forIndex idx: Int, arenaRadius: Double) -> (dx: Double, dy: Double) {
        let me = players[idx]

        // Priority 1: Stay safely away from the sloping ice cliff rim!
        let distCenter = hypot(me.x, me.y)
        if distCenter > arenaRadius * 0.64 {
            let throttle = 0.90
            return ((-me.x / max(0.01, distCenter)) * throttle, (-me.y / max(0.01, distCenter)) * throttle)
        }

        // Priority 2: Sidestep an incoming fast rammer (classic Mario Party Bumper Balls baiting!)
        for other in players where other.isAlive && other.id != me.id {
            let relX = me.x - other.x
            let relY = me.y - other.y
            let dist = hypot(relX, relY)
            if dist > 0.05 && dist < 0.46 {
                let approach = (other.vx * relX + other.vy * relY) / dist
                if approach > 0.32 {
                    // Dodge perpendicular toward whichever side is closer to arena center
                    let perpAX = -relY / dist
                    let perpAY = relX / dist
                    let candADist = hypot(me.x + perpAX * 0.2, me.y + perpAY * 0.2)
                    let candBDist = hypot(me.x - perpAX * 0.2, me.y - perpAY * 0.2)
                    let sign = candADist <= candBDist ? 1.0 : -1.0
                    return (perpAX * sign * 0.85, perpAY * sign * 0.85)
                }
            }
        }

        // Priority 3: Build momentum and angle into the most edge-vulnerable rival from the center side!
        var bestTarget: SnowballPlayerState?
        var bestScore = -Double.greatestFiniteMagnitude
        for other in players where other.isAlive && other.id != me.id {
            let edgeVulnerability = hypot(other.x, other.y) * 1.45
            let dist = hypot(other.x - me.x, other.y - me.y)
            let priority = edgeVulnerability - dist * 0.65
            if priority > bestScore {
                bestScore = priority
                bestTarget = other
            }
        }

        guard let target = bestTarget else { return (0, 0) }

        // Aim slightly toward the inside flank of the target so the bump knocks them outward toward the cliff
        let tRad = hypot(target.x, target.y)
        let aimX: Double
        let aimY: Double
        if tRad > 0.12 {
            let inwardOffset = 0.08
            aimX = target.x - (target.x / tRad) * inwardOffset
            aimY = target.y - (target.y / tRad) * inwardOffset
        } else {
            aimX = target.x
            aimY = target.y
        }

        let toX = aimX - me.x
        let toY = aimY - me.y
        let dist = max(0.01, hypot(toX, toY))
        let botThrottle = 0.86
        return ((toX / dist) * botThrottle, (toY / dist) * botThrottle)
    }
}
