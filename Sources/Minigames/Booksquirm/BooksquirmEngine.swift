import Foundation

public enum BookCutoutShape: String, Codable, Sendable, CaseIterable {
    case circle
    case roundedSquare
    case star
}

public struct BookCutoutHole: Identifiable, Sendable, Equatable {
    public let id: Int
    public let x: Double      // Normalized [0, 1] on right book page
    public let y: Double      // Normalized [0, 1] on right book page
    public let radius: Double // Fair circular safe radius
    public let shape: BookCutoutShape

    public init(id: Int, x: Double, y: Double, radius: Double, shape: BookCutoutShape) {
        self.id = id
        self.x = x
        self.y = y
        self.radius = radius
        self.shape = shape
    }
}

public struct BookPageSpec: Sendable, Equatable {
    public let pageNumber: Int
    public let flipDuration: Double
    public let holes: [BookCutoutHole]

    public init(pageNumber: Int, flipDuration: Double, holes: [BookCutoutHole]) {
        self.pageNumber = pageNumber
        self.flipDuration = flipDuration
        self.holes = holes
    }
}

public enum BookFlipSubphase: Sendable, Equatable {
    case turning(progress: Double)   // 0.0 (left spine) -> 1.0 (slam!)
    case slammed(remainingHold: Double)
}

public struct BooksquirmPlayerState: Identifiable, Sendable, Equatable {
    public let id: String
    public let displayName: String
    public let character: PlayableCharacter
    public let isBot: Bool
    public var x: Double
    public var y: Double
    public var vx: Double
    public var vy: Double
    public var facingRight: Bool
    public var isAlive: Bool
    public var isSquished: Bool
    public var pagesSurvived: Int
    public var survivedMs: Int
    public var targetHoleId: Int?
    public var botReactionDelay: Double

    public init(
        id: String,
        displayName: String,
        character: PlayableCharacter,
        isBot: Bool,
        x: Double,
        y: Double
    ) {
        self.id = id
        self.displayName = displayName
        self.character = character
        self.isBot = isBot
        self.x = x
        self.y = y
        self.vx = 0
        self.vy = 0
        self.facingRight = true
        self.isAlive = true
        self.isSquished = false
        self.pagesSurvived = 0
        self.survivedMs = 0
        self.targetHoleId = nil
        self.botReactionDelay = 0
    }
}

public struct BooksquirmStepResult: Sendable {
    public let didSlamPage: Bool
    public let slammedPageNumber: Int?
    public let eliminatedPlayerIds: [String]
    public let survivedPlayerIds: [String]

    public init(
        didSlamPage: Bool,
        slammedPageNumber: Int?,
        eliminatedPlayerIds: [String],
        survivedPlayerIds: [String]
    ) {
        self.didSlamPage = didSlamPage
        self.slammedPageNumber = slammedPageNumber
        self.eliminatedPlayerIds = eliminatedPlayerIds
        self.survivedPlayerIds = survivedPlayerIds
    }
}

/// Deterministic, zero-latency Mario Party Booksquirm simulation engine.
/// Players sprint across an open storybook page to stand inside shaped cut-out holes
/// before the giant falling page slams flat and squishes anyone outside!
public struct BooksquirmEngine: Sendable {
    public static let minX: Double = 0.08
    public static let maxX: Double = 0.92
    public static let minY: Double = 0.10
    public static let maxY: Double = 0.90
    public static let moveSpeed: Double = 0.78
    public static let slamHoldSeconds: Double = 0.68
    public static let playerCollisionRadius: Double = 0.042

    public let seed: UInt64
    public private(set) var elapsedSeconds: Double = 0
    public private(set) var currentPage: BookPageSpec
    public private(set) var subphase: BookFlipSubphase = .turning(progress: 0)
    public private(set) var players: [BooksquirmPlayerState]

    private var pageElapsed: Double = 0
    private var botRng: SplitMix64

    public init(seed: UInt64, roster: [PartyPlayerStanding]) {
        self.seed = seed
        self.botRng = SplitMix64(seed: seed ^ 0x517CC1B727220A95)
        self.currentPage = Self.generatePage(pageNumber: 1, seed: seed)

        // Starting cluster near center of the open right page
        let startOffsets: [(Double, Double)] = [
            (0.42, 0.44),
            (0.58, 0.44),
            (0.42, 0.58),
            (0.58, 0.58)
        ]

        self.players = roster.enumerated().map { idx, member in
            let spot = startOffsets[idx % startOffsets.count]
            return BooksquirmPlayerState(
                id: member.playerId,
                displayName: member.displayName,
                character: member.character,
                isBot: member.isBot,
                x: spot.0,
                y: spot.1
            )
        }
        assignBotTargets()
    }

    /// Deterministically generates a fair, non-overlapping set of cut-out holes for `pageNumber`.
    public static func generatePage(pageNumber: Int, seed: UInt64) -> BookPageSpec {
        let p = max(1, pageNumber)
        var rng = SplitMix64(seed: seed ^ (UInt64(p) &* 0x9E3779B97F4A7C15))

        // Smooth speed escalation from relaxed 3.15s down to intense 1.45s
        let flipDuration = max(1.45, 3.15 - Double(p - 1) * 0.16)

        // Escalating scarcity & tighter cut-outs
        let holeCount: Int
        let baseRadius: Double
        switch p {
        case 1...2:
            holeCount = 3
            baseRadius = 0.135
        case 3...5:
            holeCount = 2
            baseRadius = 0.115
        case 6...8:
            holeCount = 2
            baseRadius = 0.098
        default:
            holeCount = 1
            baseRadius = max(0.078, 0.092 - Double(p - 9) * 0.0025)
        }

        let shapes = BookCutoutShape.allCases
        var holes: [BookCutoutHole] = []
        let margin = max(0.17, baseRadius + 0.05)

        for idx in 0..<holeCount {
            var placed: BookCutoutHole?
            for _ in 0..<48 {
                let cx = rng.nextDouble(in: margin...(1.0 - margin))
                let cy = rng.nextDouble(in: margin...(1.0 - margin))
                let overlaps = holes.contains { existing in
                    hypot(existing.x - cx, existing.y - cy) < (existing.radius + baseRadius + 0.065)
                }
                if !overlaps {
                    let shape = shapes[rng.nextInt(in: 0...(shapes.count - 1))]
                    placed = BookCutoutHole(id: idx, x: cx, y: cy, radius: baseRadius, shape: shape)
                    break
                }
            }
            if let placed {
                holes.append(placed)
            } else {
                // Deterministic fallback slot guaranteeing every page always has reachable holes
                let fx = 0.25 + Double(idx) * 0.25
                let fy = 0.30 + Double(idx % 2) * 0.36
                let shape = shapes[idx % shapes.count]
                holes.append(BookCutoutHole(id: idx, x: min(0.80, fx), y: fy, radius: baseRadius, shape: shape))
            }
        }

        return BookPageSpec(pageNumber: p, flipDuration: flipDuration, holes: holes)
    }

    public func isPointSafe(_ x: Double, _ y: Double, on page: BookPageSpec? = nil) -> Bool {
        let targetPage = page ?? currentPage
        return targetPage.holes.contains { hole in
            hypot(x - hole.x, y - hole.y) <= hole.radius
        }
    }

    /// Builds a compact, authoritative snapshot of the current page, flip timing, and all characters/bots.
    public func makeWorldSnapshot(
        epoch: UInt64,
        seq: UInt32,
        didSlamThisTick: Bool = false,
        eliminatedIds: [String] = [],
        survivedIds: [String] = []
    ) -> BooksquirmWorldSnapshot {
        let isSlammed: Bool
        let flipProgress: Double
        let slamHoldRemaining: Double
        switch subphase {
        case .turning(let progress):
            isSlammed = false
            flipProgress = progress
            slamHoldRemaining = 0
        case .slammed(let remaining):
            isSlammed = true
            flipProgress = 1.0
            slamHoldRemaining = remaining
        }

        return BooksquirmWorldSnapshot(
            epoch: epoch,
            seq: seq,
            elapsedSeconds: elapsedSeconds,
            pageNumber: currentPage.pageNumber,
            isSlammed: isSlammed,
            flipProgress: flipProgress,
            slamHoldRemaining: slamHoldRemaining,
            didSlamThisTick: didSlamThisTick,
            players: players.map { p in
                BooksquirmPlayerSnapshot(
                    id: p.id,
                    x: p.x,
                    y: p.y,
                    vx: p.vx,
                    vy: p.vy,
                    facingRight: p.facingRight,
                    isAlive: p.isAlive,
                    isSquished: p.isSquished,
                    pagesSurvived: p.pagesSurvived,
                    survivedMs: p.survivedMs
                )
            },
            newlyEliminatedIds: eliminatedIds,
            newlySurvivedIds: survivedIds
        )
    }

    /// Reconciles client Booksquirm state with an authoritative Host snapshot.
    public mutating func applyAuthoritativeSnapshot(_ snapshot: BooksquirmWorldSnapshot, localPlayerId: String) {
        self.elapsedSeconds = snapshot.elapsedSeconds

        if snapshot.pageNumber != currentPage.pageNumber {
            self.currentPage = Self.generatePage(pageNumber: snapshot.pageNumber, seed: seed)
        }
        if snapshot.isSlammed {
            self.subphase = .slammed(remainingHold: snapshot.slamHoldRemaining)
            self.pageElapsed = currentPage.flipDuration
        } else {
            self.subphase = .turning(progress: snapshot.flipProgress)
            self.pageElapsed = snapshot.flipProgress * currentPage.flipDuration
        }

        for s in snapshot.players {
            guard let idx = players.firstIndex(where: { $0.id == s.id }) else { continue }
            let isLocal = (s.id == localPlayerId)
            let err = hypot(s.x - players[idx].x, s.y - players[idx].y)
            if snapshot.isSlammed || !s.isAlive || err > 0.16 {
                players[idx].x = max(Self.minX, min(Self.maxX, s.x))
                players[idx].y = max(Self.minY, min(Self.maxY, s.y))
            } else {
                let blend = isLocal ? 0.52 : 0.72
                players[idx].x = max(Self.minX, min(Self.maxX, players[idx].x + (s.x - players[idx].x) * blend))
                players[idx].y = max(Self.minY, min(Self.maxY, players[idx].y + (s.y - players[idx].y) * blend))
            }
            players[idx].vx = s.vx
            players[idx].vy = s.vy
            players[idx].facingRight = s.facingRight
            players[idx].isAlive = s.isAlive
            players[idx].isSquished = s.isSquished
            players[idx].pagesSurvived = max(players[idx].pagesSurvived, s.pagesSurvived)
            players[idx].survivedMs = max(players[idx].survivedMs, s.survivedMs)
        }
    }

    /// Smoothly extrapolates client visuals between 30Hz Host snapshots without running conflicting slams/bots.
    public mutating func extrapolateClientVisuals(
        dt: Double,
        localPlayerId: String,
        localInput: (dx: Double, dy: Double)
    ) {
        let clampedDt = min(0.05, max(0.001, dt))
        elapsedSeconds += clampedDt

        if case .turning(let progress) = subphase {
            let nextProg = min(0.992, progress + clampedDt / max(0.25, currentPage.flipDuration))
            subphase = .turning(progress: nextProg)

            for i in players.indices where players[i].isAlive {
                if players[i].id == localPlayerId {
                    var ix = localInput.dx
                    var iy = localInput.dy
                    let mag = hypot(ix, iy)
                    if mag > 1.0 { ix /= mag; iy /= mag }
                    let blend = min(1.0, clampedDt * 18.0)
                    players[i].vx += (ix * Self.moveSpeed - players[i].vx) * blend
                    players[i].vy += (iy * Self.moveSpeed - players[i].vy) * blend
                    if abs(players[i].vx) > 0.03 {
                        players[i].facingRight = players[i].vx >= 0
                    }
                }
                players[i].x = max(Self.minX, min(Self.maxX, players[i].x + players[i].vx * clampedDt))
                players[i].y = max(Self.minY, min(Self.maxY, players[i].y + players[i].vy * clampedDt))
            }
        }
    }

    /// Smoothly updates a remote P2P player's position from live telemetry.
    public mutating func syncRemotePlayer(
        playerId: String,
        x: Double,
        y: Double,
        facingRight: Bool,
        isAlive: Bool,
        pagesSurvived: Int
    ) {
        guard let idx = players.firstIndex(where: { $0.id == playerId }) else { return }
        players[idx].x = max(Self.minX, min(Self.maxX, x))
        players[idx].y = max(Self.minY, min(Self.maxY, y))
        players[idx].facingRight = facingRight
        if !isAlive {
            players[idx].isAlive = false
            players[idx].isSquished = true
        }
        players[idx].pagesSurvived = max(players[idx].pagesSurvived, pagesSurvived)
    }

    /// Advances movement, page turning animation, slam evaluation, and bot AI by `dt`.
    public mutating func step(
        dt: Double,
        humanInputs: [String: (dx: Double, dy: Double)]
    ) -> BooksquirmStepResult {
        let clampedDt = min(0.05, max(0.001, dt))
        elapsedSeconds += clampedDt

        // 1. Update movement only while page is turning (frozen dramatically during slam hold!)
        let canMove: Bool
        if case .turning = subphase {
            canMove = true
        } else {
            canMove = false
        }

        if canMove {
            for i in players.indices {
                guard players[i].isAlive else { continue }
                players[i].survivedMs = Int(elapsedSeconds * 1000.0)

                var inputX = 0.0
                var inputY = 0.0

                if players[i].isBot {
                    let botVec = computeBotSteering(for: i, dt: clampedDt)
                    inputX = botVec.dx
                    inputY = botVec.dy
                } else if let input = humanInputs[players[i].id] {
                    inputX = input.dx
                    inputY = input.dy
                }

                let mag = hypot(inputX, inputY)
                if mag > 1.0 {
                    inputX /= mag
                    inputY /= mag
                }

                let targetVX = inputX * Self.moveSpeed
                let targetVY = inputY * Self.moveSpeed
                let blend = min(1.0, clampedDt * 18.0)
                players[i].vx += (targetVX - players[i].vx) * blend
                players[i].vy += (targetVY - players[i].vy) * blend

                players[i].x = max(Self.minX, min(Self.maxX, players[i].x + players[i].vx * clampedDt))
                players[i].y = max(Self.minY, min(Self.maxY, players[i].y + players[i].vy * clampedDt))

                if abs(players[i].vx) > 0.03 {
                    players[i].facingRight = players[i].vx >= 0
                }
            }

            resolvePlayerJostling()
        }

        // 2. Advance page turn / slam subphase
        switch subphase {
        case .turning:
            pageElapsed += clampedDt
            let progress = min(1.0, pageElapsed / max(0.25, currentPage.flipDuration))
            if progress >= 1.0 {
                let (eliminated, survived) = evaluatePageSlam()
                subphase = .slammed(remainingHold: Self.slamHoldSeconds)
                return BooksquirmStepResult(
                    didSlamPage: true,
                    slammedPageNumber: currentPage.pageNumber,
                    eliminatedPlayerIds: eliminated,
                    survivedPlayerIds: survived
                )
            } else {
                subphase = .turning(progress: progress)
                return BooksquirmStepResult(didSlamPage: false, slammedPageNumber: nil, eliminatedPlayerIds: [], survivedPlayerIds: [])
            }

        case .slammed(let remainingHold):
            let nextHold = remainingHold - clampedDt
            if nextHold <= 0 {
                let nextPageNum = currentPage.pageNumber + 1
                currentPage = Self.generatePage(pageNumber: nextPageNum, seed: seed)
                pageElapsed = 0
                subphase = .turning(progress: 0)
                assignBotTargets()
            } else {
                subphase = .slammed(remainingHold: nextHold)
            }
            return BooksquirmStepResult(didSlamPage: false, slammedPageNumber: nil, eliminatedPlayerIds: [], survivedPlayerIds: [])
        }
    }

    // MARK: - Slam Evaluation, Jostling & Bot AI

    private mutating func evaluatePageSlam() -> (eliminated: [String], survived: [String]) {
        var eliminated: [String] = []
        var survived: [String] = []

        for i in players.indices {
            guard players[i].isAlive else { continue }
            players[i].vx = 0
            players[i].vy = 0

            if isPointSafe(players[i].x, players[i].y) {
                players[i].pagesSurvived += 1
                players[i].survivedMs = Int(elapsedSeconds * 1000.0)
                survived.append(players[i].id)
            } else {
                players[i].isAlive = false
                players[i].isSquished = true
                players[i].survivedMs = Int(elapsedSeconds * 1000.0)
                eliminated.append(players[i].id)
            }
        }
        return (eliminated, survived)
    }

    private mutating func resolvePlayerJostling() {
        let minDist = Self.playerCollisionRadius * 1.45
        for i in 0..<players.count {
            guard players[i].isAlive else { continue }
            for j in (i + 1)..<players.count {
                guard players[j].isAlive else { continue }
                let dx = players[j].x - players[i].x
                let dy = players[j].y - players[i].y
                let d = hypot(dx, dy)
                if d > 0.0001 && d < minDist {
                    let push = (minDist - d) * 0.35
                    let nx = dx / d
                    let ny = dy / d
                    players[i].x = max(Self.minX, min(Self.maxX, players[i].x - nx * push))
                    players[i].y = max(Self.minY, min(Self.maxY, players[i].y - ny * push))
                    players[j].x = max(Self.minX, min(Self.maxX, players[j].x + nx * push))
                    players[j].y = max(Self.minY, min(Self.maxY, players[j].y + ny * push))
                }
            }
        }
    }

    private mutating func assignBotTargets() {
        for i in players.indices where players[i].isBot && players[i].isAlive {
            let p = players[i]
            // Pick nearest cut-out hole with organic reaction delay that gets riskier on high pages
            let bestHole = currentPage.holes.min { lhs, rhs in
                hypot(lhs.x - p.x, lhs.y - p.y) < hypot(rhs.x - p.x, rhs.y - p.y)
            }
            players[i].targetHoleId = bestHole?.id

            // Reaction delay scales slightly with page speed so bots are competitive yet beatable
            let highPageFatigue = max(0.0, Double(currentPage.pageNumber - 4) * 0.08)
            players[i].botReactionDelay = botRng.nextDouble(in: 0.14...(0.46 + highPageFatigue))
        }
    }

    private mutating func computeBotSteering(for index: Int, dt: Double) -> (dx: Double, dy: Double) {
        if players[index].botReactionDelay > 0 {
            players[index].botReactionDelay = max(0, players[index].botReactionDelay - dt)
            return (0, 0)
        }
        guard let targetId = players[index].targetHoleId,
              let hole = currentPage.holes.first(where: { $0.id == targetId }) ?? currentPage.holes.first else {
            return (0, 0)
        }

        let dx = hole.x - players[index].x
        let dy = hole.y - players[index].y
        let dist = hypot(dx, dy)
        if dist < hole.radius * 0.32 {
            return (0, 0)
        }
        // Slightly slower stride on very high pages so skilled human players can outlast bots
        let pace = max(0.68, 0.94 - Double(max(0, currentPage.pageNumber - 5)) * 0.03)
        return ((dx / dist) * pace, (dy / dist) * pace)
    }
}
