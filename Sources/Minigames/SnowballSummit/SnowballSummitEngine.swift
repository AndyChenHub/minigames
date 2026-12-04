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
/// - Calm, controllable rolling speed with force-based momentum build-up (no boost button)
/// - Low-friction snowy coasting glide and slippery icy knockback sliding so solid hits
///   genuinely carry rivals across the ice and knock them cleanly off the cliff
/// - Sloped ice cliff rim that tips unbalanced balls over the drop
/// - 2D equal-mass elastic collisions with Mario Party's Active Ramming Advantage:
///   charging into a slower/stationary rival transfers dominant knockback (~5.9x) while
///   keeping the attacker planted and ready to follow up.
public struct SnowballSummitEngine: Sendable {
    public static let matchDurationSeconds: Double = 45.0
    public static let erosionStartSeconds: Double = 12.0
    public static let bumperRadius: Double = 0.145
    /// Calm, controllable Mario Party rolling speed (no chaotic sprint or boost).
    public static let maxRollSpeed: Double = 0.52
    /// Rolling drive force (driveAcceleration / activeDragRate ≈ maxRollSpeed).
    public static let driveAcceleration: Double = 0.90
    public static let activeDragRate: Double = 1.73
    /// Low-friction icy surface glide when releasing the stick.
    public static let coastDragRate: Double = 0.92
    /// Slippery knockback slide drag while reeling from a bumper impact (lets hits carry off-cliff!).
    public static let knockbackDragRate: Double = 0.55
    /// Rounded ice cliff lip width, outward tilt gravity, and cliff tip-off threshold.
    public static let edgeSlopeZoneWidth: Double = 0.16
    public static let edgeSlopeAccel: Double = 1.25
    public static let cliffDropOffset: Double = -0.02
    /// Elastic bumper collision parameters tuned for satisfying Mario Party knockouts.
    public static let restitution: Double = 1.28
    public static let baseBumperPop: Double = 0.20
    public static let activeRammerRecoilPop: Double = 0.11
    public static let activeRamBonusFactor: Double = 0.56
    public static let maxBumpSpeed: Double = 1.24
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
    private let botPhaseOffsets: [Double]

    public var currentArenaRadius: Double {
        // Gradual edge ice erosion starting at 12s guarantees tense, decisive cliff knockouts
        guard elapsedSeconds > Self.erosionStartSeconds else { return 1.0 }
        let shrinkDuration = Self.matchDurationSeconds - Self.erosionStartSeconds
        let shrinkFrac = min(1.0, (elapsedSeconds - Self.erosionStartSeconds) / max(1.0, shrinkDuration))
        return 1.0 - shrinkFrac * 0.30
    }

    public init(seed: UInt64, roster: [PartyPlayerStanding]) {
        var localRng = SplitMix64(seed: seed)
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
        self.botPhaseOffsets = (0..<count).map { _ in localRng.nextUnitDouble() * 2.0 * .pi }
        self.rng = localRng
    }

    /// Applies authentic Mario Party Bumper Balls rolling momentum, slippery icy knockback
    /// sliding (low friction while reeling so bumps genuinely carry rivals over the cliff),
    /// and rounded cliff-rim slope gravity.
    private static func applyMovementPhysics(
        player: inout SnowballPlayerState,
        inputX: Double,
        inputY: Double,
        dt: Double,
        arenaRadius: Double
    ) {
        let inputMag = hypot(inputX, inputY)
        let currentSpeed = hypot(player.vx, player.vy)

        if player.stunRemaining > 0.001 {
            // Reeling on slippery ice from a bumper hit: low knockback drag & weak steering grip
            // so solid hits slide 0.55–0.65+ units and cleanly blast edge rivals off the cliff!
            let kbDrag = exp(-knockbackDragRate * dt)
            player.vx *= kbDrag
            player.vy *= kbDrag

            if inputMag > 0.08 {
                let clampedMag = min(1.0, inputMag)
                let nx = inputX / inputMag
                let ny = inputY / inputMag
                player.vx += nx * clampedMag * driveAcceleration * 0.18 * dt
                player.vy += ny * clampedMag * driveAcceleration * 0.18 * dt
            }
        } else if inputMag > 0.08 {
            let clampedMag = min(1.0, inputMag)
            let nx = inputX / inputMag
            let ny = inputY / inputMag

            // While sliding faster than normal roll speed (tail end of knockback), keep icy slide drag
            // instead of snapping into high rubber-brake drag!
            let dragRate = currentSpeed > (maxRollSpeed * 1.08) ? knockbackDragRate : activeDragRate
            let drag = exp(-dragRate * dt)
            player.vx = player.vx * drag + nx * clampedMag * driveAcceleration * dt
            player.vy = player.vy * drag + ny * clampedMag * driveAcceleration * dt
            player.facingAngle = atan2(ny, nx)
        } else {
            // Low-friction snowy coasting glide when neutral stick
            let coastDrag = exp(-coastDragRate * dt)
            player.vx *= coastDrag
            player.vy *= coastDrag
        }

        // Rounded Mario Party cliff-rim tilt gravity once ball rolls onto the outer ice lip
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

        // 1. Update rolling momentum, slippery knockback sliding, rim slope gravity, and AI steering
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
                        // Charging into a slower/stationary rival transfers dominant knockback (~5.9x)
                        // while the attacker takes minimal recoil and keeps full positional control!
                        let ramI = max(0.0, viN)
                        let ramJ = max(0.0, -vjN)
                        let baseI = (ramI > ramJ + 0.06) ? Self.activeRammerRecoilPop : Self.baseBumperPop
                        let baseJ = (ramJ > ramI + 0.06) ? Self.activeRammerRecoilPop : Self.baseBumperPop
                        let popI = baseI + max(0.0, ramJ - ramI) * Self.activeRamBonusFactor
                        let popJ = baseJ + max(0.0, ramI - ramJ) * Self.activeRamBonusFactor

                        var newViN = avgN - 0.5 * Self.restitution * closing - popI
                        var newVjN = avgN + 0.5 * Self.restitution * closing + popJ

                        newViN = max(-Self.maxBumpSpeed, min(Self.maxBumpSpeed, newViN))
                        newVjN = max(-Self.maxBumpSpeed, min(Self.maxBumpSpeed, newVjN))

                        // Preserve 85% of tangential velocity for crisp glancing/side-swipe deflections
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

                        if closing > 0.06 {
                            // Knocked-back victim reels on slippery ice (0.44s) so hits actually knock rivals off;
                            // equal head-on clash reels both briefly (0.28s); active rammer recovers fast (0.10s)!
                            let iStun: Double
                            let jStun: Double
                            if ramI > ramJ + 0.06 {
                                iStun = 0.10
                                jStun = 0.44
                            } else if ramJ > ramI + 0.06 {
                                iStun = 0.44
                                jStun = 0.10
                            } else {
                                iStun = 0.28
                                jStun = 0.28
                            }
                            players[i].stunRemaining = max(players[i].stunRemaining, iStun)
                            players[j].stunRemaining = max(players[j].stunRemaining, jStun)
                        }

                        let midX = (players[i].x + players[j].x) * 0.5
                        let midY = (players[i].y + players[j].y) * 0.5
                        let burstRadius = Self.bumperRadius * (1.0 + min(0.55, closing * 0.65))
                        result.impactPoints.append((midX, midY, burstRadius))
                    }
                }
            }
        }

        // 3. Cliff drop-off eliminations (tips cleanly as ball base crosses the icy cliff edge!)
        for i in players.indices where players[i].isAlive {
            let distFromCenter = hypot(players[i].x, players[i].y)
            if distFromCenter > arenaR + Self.cliffDropOffset {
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
    /// using the exact same Mario Party rolling & icy-knockback physics as the Host.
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

    // MARK: - Fair, Aggressive Mario Party Bumper Balls Bot AI

    private mutating func computeBotDecision(forIndex idx: Int, arenaRadius: Double) -> (dx: Double, dy: Double) {
        let me = players[idx]

        // Priority 1: Pull back toward center when getting close to the icy rim (leaves real KO openings!)
        let distCenter = hypot(me.x, me.y)
        if distCenter > arenaRadius * 0.74 {
            let throttle = 0.86
            return ((-me.x / max(0.01, distCenter)) * throttle, (-me.y / max(0.01, distCenter)) * throttle)
        }

        // Priority 2: Commit to brawling rivals (no superhuman frame-perfect auto-dodging!)
        var bestTarget: SnowballPlayerState?
        var bestScore = -Double.greatestFiniteMagnitude
        for other in players where other.isAlive && other.id != me.id {
            let edgeVulnerability = hypot(other.x, other.y) * 1.25
            let dist = hypot(other.x - me.x, other.y - me.y)
            let priority = edgeVulnerability - dist * 0.70
            if priority > bestScore {
                bestScore = priority
                bestTarget = other
            }
        }

        guard let target = bestTarget else { return (0, 0) }

        let toX = target.x - me.x
        let toY = target.y - me.y
        let dist = max(0.01, hypot(toX, toY))
        let nx = toX / dist
        let ny = toY / dist

        // Gentle organic steering wobble so bots feel like lively Mario Party players and can be baited!
        let phase = idx < botPhaseOffsets.count ? botPhaseOffsets[idx] : 0.0
        let wobble = sin(elapsedSeconds * 2.1 + phase) * 0.22
        let wx = nx * cos(wobble) - ny * sin(wobble)
        let wy = nx * sin(wobble) + ny * cos(wobble)
        let botThrottle = 0.84
        return (wx * botThrottle, wy * botThrottle)
    }
}
