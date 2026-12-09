import Foundation

// MARK: - 7. Low to High (DS Brain Age Ascending Number Memory)

public enum LowToHighTapResult: Equatable, Sendable {
    case ignored
    case correct(value: Int, remaining: Int)
    case boardCleared(count: Int, nextCount: Int)
    case wrong(tappedValue: Int, expectedValue: Int)
}

public struct LowToHighEngine: Sendable, Equatable {
    public static let rows: Int = 5
    public static let cols: Int = 4

    public let seed: UInt64
    public let difficulty: Int
    public private(set) var boardIndex: Int = 0
    public private(set) var numberCount: Int
    public private(set) var peakCount: Int
    public private(set) var cellValues: [MatrixCoord: Int] = [:]
    public private(set) var sortedValues: [Int] = []
    public private(set) var revealedCoords: Set<MatrixCoord> = []
    public private(set) var wrongCoord: MatrixCoord? = nil
    public private(set) var nextIndex: Int = 0

    public init(seed: UInt64, difficulty: Int = 1) {
        self.seed = seed
        self.difficulty = max(1, min(2, difficulty))
        self.numberCount = self.difficulty >= 2 ? 5 : 4
        self.peakCount = self.numberCount
        generateBoard()
    }

    /// Numbers remain visible until the player taps `1` (the first sequential box).
    public var areNumbersHidden: Bool {
        nextIndex > 0
    }

    public var nextExpectedValue: Int? {
        guard nextIndex < sortedValues.count else { return nil }
        return sortedValues[nextIndex]
    }

    @discardableResult
    public mutating func tap(_ coord: MatrixCoord) -> LowToHighTapResult {
        guard wrongCoord == nil,
              let value = cellValues[coord],
              !revealedCoords.contains(coord),
              let expected = nextExpectedValue else {
            return .ignored
        }

        if value == expected {
            revealedCoords.insert(coord)
            nextIndex += 1
            let remaining = sortedValues.count - nextIndex
            if remaining == 0 {
                let cleared = numberCount
                numberCount = min(16, numberCount + 1)
                peakCount = max(peakCount, numberCount)
                return .boardCleared(count: cleared, nextCount: numberCount)
            }
            return .correct(value: value, remaining: remaining)
        } else {
            wrongCoord = coord
            let floorCount = difficulty >= 2 ? 5 : 4
            numberCount = max(floorCount, numberCount - 1)
            return .wrong(tappedValue: value, expectedValue: expected)
        }
    }

    public mutating func advanceToNextBoard() {
        boardIndex += 1
        generateBoard()
    }

    private mutating func generateBoard() {
        cellValues.removeAll()
        revealedCoords.removeAll()
        wrongCoord = nil
        nextIndex = 0

        let salt = UInt64(boardIndex &+ 1) &* 0x9E37_79B9_7F4A_7C15 ^ UInt64(numberCount &* 23)
        var rng = SplitMix64(seed: SplitMix64.deriveSeed(base: seed, salt: salt))

        var coords: [MatrixCoord] = []
        coords.reserveCapacity(Self.rows * Self.cols)
        for r in 0..<Self.rows {
            for c in 0..<Self.cols {
                coords.append(MatrixCoord(row: r, col: c))
            }
        }
        let chosenCoords = Array(rng.shuffled(coords).prefix(numberCount))
        let chosenNums = Array(1...numberCount)

        for (coord, val) in zip(chosenCoords, chosenNums) {
            cellValues[coord] = val
        }
        sortedValues = chosenNums
    }
}

// MARK: - 8. Head Count (DS Brain Age Cottage Crowd Tracker)

public enum HeadCountPortal: Int, Codable, Hashable, Sendable {
    case leftDoor = 0
    case rightDoor = 1
    case chimney = 2
}

public struct HeadCountWave: Equatable, Sendable, Identifiable {
    public let id: Int
    public let startTime: Double
    public let duration: Double
    public let portal: HeadCountPortal
    public let entering: Bool
    public let peopleCount: Int
}

public struct HeadCountRound: Equatable, Sendable {
    public let index: Int
    public let startCount: Int
    public let waves: [HeadCountWave]
    public let finalCount: Int
    public let introDuration: Double
    public let houseDropDuration: Double
    public let totalWatchDuration: Double
    public let usesChimney: Bool
}

public struct HeadCountEngine: Sendable, Equatable {
    public let seed: UInt64
    public let difficulty: Int
    public private(set) var roundIndex: Int = 0
    public private(set) var currentRound: HeadCountRound

    public init(seed: UInt64, difficulty: Int = 1) {
        self.seed = seed
        self.difficulty = max(1, min(2, difficulty))
        self.currentRound = Self.generateRound(at: 0, seed: seed, difficulty: self.difficulty)
    }

    public mutating func submitAnswer(_ guess: Int) -> (correct: Bool, actual: Int) {
        let actual = currentRound.finalCount
        return (guess == actual, actual)
    }

    public mutating func advanceToNextRound() {
        roundIndex += 1
        currentRound = Self.generateRound(at: roundIndex, seed: seed, difficulty: difficulty)
    }

    public static func generateRound(at index: Int, seed: UInt64, difficulty: Int) -> HeadCountRound {
        let salt = UInt64(index &+ 1) &* 0xBF58_476D_1CE4_E5B9 ^ 0x4EAD_C007
        var rng = SplitMix64(seed: SplitMix64.deriveSeed(base: seed, salt: salt))

        let isHard = (difficulty >= 2)
        let minStart = isHard ? 5 : (index >= 2 ? 5 : 4)
        let maxStart = isHard ? 9 : (index >= 1 ? 8 : 7)
        let startCount = rng.nextInt(in: minStart...maxStart)
        let waveCount = min(isHard ? 14 : 12, (isHard ? 8 : 6) + index)
        let usesChimney = isHard || (index >= 1)

        let introDuration = isHard
            ? max(0.72, 0.90 - Double(index) * 0.04)
            : max(0.85, 1.12 - Double(index) * 0.05)
        let houseDropDuration = 0.36
        var cursor = introDuration + houseDropDuration + 0.12
        var inside = startCount
        var maxEndTime = cursor
        var prevWasOverlap = false
        var waves: [HeadCountWave] = []
        waves.reserveCapacity(waveCount)
        let maxInside = 18

        for w in 0..<waveCount {
            let prevWave = waves.last
            let allowOverlap = (isHard || index >= 1) && prevWave != nil && !prevWasOverlap
            let overlapChance = min(0.68, (isHard ? 0.48 : 0.34) + Double(index) * 0.06)
            let overlapsPrev = allowOverlap && rng.nextBool(probability: overlapChance)

            // Guard simultaneous waves so exiting walkers never exceed people already guaranteed inside.
            let guaranteedInside: Int
            if overlapsPrev, let prev = prevWave, prev.entering {
                guaranteedInside = inside - prev.peopleCount
            } else {
                guaranteedInside = inside
            }

            let canExit = guaranteedInside >= 1 && inside >= 1
            let canEnter = inside <= (maxInside - 2)
            let entering: Bool
            if !canExit {
                entering = true
            } else if !canEnter {
                entering = false
            } else {
                entering = rng.nextBool(probability: 0.54)
            }

            let maxBurst = (index == 0 && !isHard) ? 3 : 4
            let maxBatch = entering ? min(maxBurst, maxInside - inside) : min(maxBurst, min(inside, guaranteedInside))
            let count = rng.nextInt(in: 1...max(1, maxBatch))

            var portalCandidates: [HeadCountPortal] = usesChimney ? [.leftDoor, .rightDoor, .chimney] : [.leftDoor, .rightDoor]
            if overlapsPrev, let prevPortal = prevWave?.portal {
                portalCandidates.removeAll { $0 == prevPortal }
            }
            let portal: HeadCountPortal
            if portalCandidates.contains(.chimney) && rng.nextBool(probability: isHard ? 0.38 : 0.32) {
                portal = .chimney
            } else {
                let doors = portalCandidates.filter { $0 != .chimney }
                let pickPool = doors.isEmpty ? portalCandidates : doors
                portal = pickPool[rng.nextInt(in: 0...(pickPool.count - 1))]
            }

            let speedReduction = min(0.24, Double(index) * 0.035)
            let baseDur = (isHard ? 0.68 : 0.84) - speedReduction
            let perPersonStep = isHard ? 0.12 : 0.14
            let duration = baseDur + Double(count - 1) * perPersonStep

            let startTime: Double
            if overlapsPrev, let prev = prevWave {
                let stagger = Double(rng.nextInt(in: 0...3)) * 0.06
                startTime = prev.startTime + stagger
            } else {
                startTime = cursor
            }

            waves.append(
                HeadCountWave(
                    id: w,
                    startTime: startTime,
                    duration: duration,
                    portal: portal,
                    entering: entering,
                    peopleCount: count
                )
            )

            inside += entering ? count : -count
            maxEndTime = max(maxEndTime, startTime + duration)
            prevWasOverlap = overlapsPrev
            let gap = isHard
                ? max(0.10, 0.18 - Double(index) * 0.015)
                : max(0.14, 0.25 - Double(index) * 0.02)
            cursor = maxEndTime + gap
        }

        return HeadCountRound(
            index: index,
            startCount: startCount,
            waves: waves,
            finalCount: inside,
            introDuration: introDuration,
            houseDropDuration: houseDropDuration,
            totalWatchDuration: maxEndTime + 0.16,
            usesChimney: usesChimney
        )
    }
}

// MARK: - 9. Triangle Math (DS Brain Age Layered Pyramid)

public enum TriangleOp: String, Codable, Hashable, Sendable {
    case add = "+"
    case subtract = "−"
}

public struct TrianglePuzzle: Equatable, Sendable {
    public let index: Int
    /// `values[0]` is the given top row (`3` or `4` items); `values.last![0]` is the bottom tip.
    public let values: [[Int]]
    /// `operators[r][c]` combines `values[r][c]` and `values[r][c+1]` into `values[r+1][c]`.
    public let operators: [[TriangleOp]]

    public var tierCount: Int { values.count }
}

public enum TriangleSubmitResult: Equatable, Sendable {
    case cellCorrect(nextRow: Int, nextCol: Int)
    case puzzleCleared(tipValue: Int)
    case wrong(expected: Int)
}

public struct TriangleMathEngine: Sendable, Equatable {
    public let seed: UInt64
    public let difficulty: Int
    public private(set) var puzzleIndex: Int = 0
    public private(set) var currentPuzzle: TrianglePuzzle
    public private(set) var filled: [[Int?]] = []
    public private(set) var activeRow: Int = 1
    public private(set) var activeCol: Int = 0

    public init(seed: UInt64, difficulty: Int = 1) {
        self.seed = seed
        self.difficulty = max(1, min(2, difficulty))
        self.currentPuzzle = Self.generatePuzzle(at: 0, seed: seed, difficulty: self.difficulty)
        resetFilledState()
    }

    public var activeExpectedValue: Int {
        currentPuzzle.values[activeRow][activeCol]
    }

    @discardableResult
    public mutating func submit(_ value: Int) -> TriangleSubmitResult {
        let expected = activeExpectedValue
        guard value == expected else {
            return .wrong(expected: expected)
        }
        filled[activeRow][activeCol] = value

        // Advance left-to-right, top-to-bottom down the inverted pyramid
        if activeCol + 1 < currentPuzzle.values[activeRow].count {
            activeCol += 1
            return .cellCorrect(nextRow: activeRow, nextCol: activeCol)
        } else if activeRow + 1 < currentPuzzle.tierCount {
            activeRow += 1
            activeCol = 0
            return .cellCorrect(nextRow: activeRow, nextCol: activeCol)
        } else {
            let tip = expected
            puzzleIndex += 1
            currentPuzzle = Self.generatePuzzle(at: puzzleIndex, seed: seed, difficulty: difficulty)
            resetFilledState()
            return .puzzleCleared(tipValue: tip)
        }
    }

    private mutating func resetFilledState() {
        filled = currentPuzzle.values.enumerated().map { rIdx, row in
            rIdx == 0 ? row.map { Optional($0) } : Array(repeating: nil, count: row.count)
        }
        activeRow = 1
        activeCol = 0
    }

    public static func generatePuzzle(at index: Int, seed: UInt64, difficulty: Int) -> TrianglePuzzle {
        let salt = UInt64(index &+ 1) &* 0x94D0_49BB_1331_11EB ^ 0x741A_61E0
        var rng = SplitMix64(seed: SplitMix64.deriveSeed(base: seed, salt: salt))

        let tiers = (difficulty >= 2 || index >= 4) ? 4 : 3
        let topMax = tiers == 4 ? 9 : 12
        var topRow: [Int] = []
        topRow.reserveCapacity(tiers)
        for _ in 0..<tiers {
            topRow.append(rng.nextInt(in: 2...topMax))
        }

        var rows: [[Int]] = [topRow]
        var ops: [[TriangleOp]] = []

        for r in 0..<(tiers - 1) {
            let prev = rows[r]
            var nextRow: [Int] = []
            var rowOps: [TriangleOp] = []
            for c in 0..<(prev.count - 1) {
                let a = prev[c]
                let b = prev[c + 1]
                let wantSubtract = rng.nextBool(probability: 0.68)
                if wantSubtract && a >= b && (a - b) >= 0 {
                    rowOps.append(.subtract)
                    nextRow.append(a - b)
                } else {
                    rowOps.append(.add)
                    nextRow.append(a + b)
                }
            }
            ops.append(rowOps)
            rows.append(nextRow)
        }

        return TrianglePuzzle(index: index, values: rows, operators: ops)
    }
}

// MARK: - 10. Connect Maze (DS Brain Age A-1-B-2-C-3 Trail Making)

public struct ConnectMazeNode: Equatable, Hashable, Sendable, Identifiable {
    public let id: Int
    public let label: String
    public let isLetter: Bool
    /// Normalized position within `[0.10, 0.90]`.
    public let normX: Double
    public let normY: Double
}

public enum ConnectMazeVisitResult: Equatable, Sendable {
    case ignored
    case advanced(visitedLabel: String, nextLabel: String)
    case boardCleared(pairs: Int, nextPairs: Int)
    case wrong(tappedLabel: String, expectedLabel: String)
}

public struct ConnectMazeEngine: Sendable, Equatable {
    private static let letters = Array("ABCDEFGHIJKLM")

    public let seed: UInt64
    public let difficulty: Int
    public private(set) var boardIndex: Int = 0
    public private(set) var pairCount: Int
    public private(set) var nodes: [ConnectMazeNode] = []
    public private(set) var nextOrderIndex: Int = 0

    public init(seed: UInt64, difficulty: Int = 1) {
        self.seed = seed
        self.difficulty = max(1, min(2, difficulty))
        self.pairCount = self.difficulty >= 2 ? 8 : 6
        generateBoard()
    }

    public var expectedNode: ConnectMazeNode? {
        guard nextOrderIndex < nodes.count else { return nil }
        return nodes[nextOrderIndex]
    }

    public var visitedNodes: [ConnectMazeNode] {
        Array(nodes.prefix(nextOrderIndex))
    }

    @discardableResult
    public mutating func visit(nodeId: Int) -> ConnectMazeVisitResult {
        guard nodeId >= 0, nodeId < nodes.count, let expected = expectedNode else {
            return .ignored
        }
        // Ignore already-visited nodes so continuous finger dragging feels forgiving
        if nodeId < nextOrderIndex {
            return .ignored
        }
        if nodeId == expected.id {
            nextOrderIndex += 1
            if nextOrderIndex >= nodes.count {
                let cleared = pairCount
                let maxPairs = difficulty >= 2 ? 10 : 9
                pairCount = min(maxPairs, pairCount + 1)
                return .boardCleared(pairs: cleared, nextPairs: pairCount)
            }
            return .advanced(visitedLabel: expected.label, nextLabel: nodes[nextOrderIndex].label)
        } else {
            return .wrong(tappedLabel: nodes[nodeId].label, expectedLabel: expected.label)
        }
    }

    public mutating func advanceToNextBoard() {
        boardIndex += 1
        generateBoard()
    }

    private mutating func generateBoard() {
        nextOrderIndex = 0
        let total = pairCount * 2 // 12...20 nodes
        let cols = 4
        let rows = (total + cols - 1) / cols // 3...5 rows

        let salt = UInt64(boardIndex &+ 1) &* 0xD6E8_FEB8_6659_FD93 ^ UInt64(pairCount &* 53)
        var rng = SplitMix64(seed: SplitMix64.deriveSeed(base: seed, salt: salt))

        var slots: [(Int, Int)] = []
        slots.reserveCapacity(rows * cols)
        for r in 0..<rows {
            for c in 0..<cols {
                slots.append((r, c))
            }
        }
        let chosenSlots = Array(rng.shuffled(slots).prefix(total))

        var built: [ConnectMazeNode] = []
        built.reserveCapacity(total)
        let padX = 0.09
        let padY = 0.10
        let cellW = (1.0 - padX * 2.0) / Double(cols)
        let cellH = (1.0 - padY * 2.0) / Double(rows)

        for order in 0..<total {
            let isLetter = (order % 2 == 0)
            let pairIdx = order / 2
            let label = isLetter ? String(Self.letters[pairIdx]) : "\(pairIdx + 1)"
            let (r, c) = chosenSlots[order]
            let jx = rng.nextDouble(in: -0.14...0.14) * cellW
            let jy = rng.nextDouble(in: -0.12...0.12) * cellH
            let nx = DeterministicMath.clamp(padX + (Double(c) + 0.5) * cellW + jx, min: 0.10, max: 0.90)
            let ny = DeterministicMath.clamp(padY + (Double(r) + 0.5) * cellH + jy, min: 0.11, max: 0.89)
            built.append(ConnectMazeNode(id: order, label: label, isLetter: isLetter, normX: nx, normY: ny))
        }
        nodes = built
    }
}

// MARK: - 11. Number Cruncher (DS Brain Age Selective Animated Counting)

public enum CruncherColor: Int, CaseIterable, Codable, Hashable, Sendable {
    case red = 0
    case blue = 1
    case green = 2
    case ink = 3

    public var name: String {
        switch self {
        case .red: return "RED"
        case .blue: return "BLUE"
        case .green: return "GREEN"
        case .ink: return "BLACK"
        }
    }

    public var hex: UInt32 {
        switch self {
        case .red: return 0xDC2626
        case .blue: return 0x2563EB
        case .green: return 0x059669
        case .ink: return 0x1F2937
        }
    }
}

public enum CruncherMotion: Int, CaseIterable, Codable, Hashable, Sendable {
    case still = 0
    case sliding = 1
    case spinning = 2
    case pulsing = 3

    public var adjective: String {
        switch self {
        case .still: return "STILL"
        case .sliding: return "MOVING"
        case .spinning: return "SPINNING"
        case .pulsing: return "PULSING"
        }
    }
}

public enum CruncherQuery: Equatable, Sendable {
    case countColor(CruncherColor)
    case countValue(Int)
    case countMotion(CruncherMotion)
    case highestValue

    public var promptText: String {
        switch self {
        case .countColor(let c): return "How many \(c.name) numbers?"
        case .countValue(let v): return "How many \(v)s are there?"
        case .countMotion(let m): return "How many are \(m.adjective)?"
        case .highestValue: return "What is the HIGHEST number?"
        }
    }
}

public struct CruncherItem: Equatable, Sendable, Identifiable {
    public let id: Int
    public let value: Int
    public let color: CruncherColor
    public let motion: CruncherMotion
    public let fontScale: Double
    public let normX: Double
    public let normY: Double
    public let phase: Double
}

public struct NumberCruncherTrial: Equatable, Sendable {
    public let index: Int
    public let query: CruncherQuery
    public let items: [CruncherItem]
    /// Always guaranteed to be in `0...9` so a single 0ms tap on `0–9` answers immediately!
    public let expectedAnswer: Int
}

public struct NumberCruncherEngine: Sendable, Equatable {
    public let seed: UInt64
    public let difficulty: Int
    public private(set) var trialIndex: Int = 0
    public private(set) var currentTrial: NumberCruncherTrial

    public init(seed: UInt64, difficulty: Int = 1) {
        self.seed = seed
        self.difficulty = max(1, min(2, difficulty))
        self.currentTrial = Self.generateTrial(at: 0, seed: seed, difficulty: self.difficulty)
    }

    @discardableResult
    public mutating func answer(_ guess: Int) -> Bool {
        let ok = (guess == currentTrial.expectedAnswer)
        trialIndex += 1
        currentTrial = Self.generateTrial(at: trialIndex, seed: seed, difficulty: difficulty)
        return ok
    }

    public static func generateTrial(at index: Int, seed: UInt64, difficulty: Int) -> NumberCruncherTrial {
        let salt = UInt64(index &+ 1) &* 0x9E37_79B9_7F4A_7C15 ^ 0xC400_C4E4
        var rng = SplitMix64(seed: SplitMix64.deriveSeed(base: seed, salt: salt))

        let itemCount = difficulty >= 2 ? rng.nextInt(in: 12...15) : rng.nextInt(in: 9...12)
        let cols = 4
        let rows = 4
        var slots: [(Int, Int)] = []
        for r in 0..<rows {
            for c in 0..<cols {
                slots.append((r, c))
            }
        }
        let chosenSlots = Array(rng.shuffled(slots).prefix(itemCount))

        // Pick query category first so we can guarantee clean, unambiguous 1...8 counts
        let kindRoll = rng.nextInt(in: 0...3)
        let query: CruncherQuery
        switch kindRoll {
        case 0:
            let colors = CruncherColor.allCases
            query = .countColor(colors[rng.nextInt(in: 0...(colors.count - 1))])
        case 1:
            query = .countValue(rng.nextInt(in: 1...9))
        case 2:
            let animated: [CruncherMotion] = [.sliding, .spinning, .pulsing]
            query = .countMotion(animated[rng.nextInt(in: 0...(animated.count - 1))])
        default:
            query = .highestValue
        }

        let targetCount = rng.nextInt(in: 1...min(8, itemCount - 2))
        let matchIndices = Set(rng.shuffled(Array(0..<itemCount)).prefix(targetCount))
        let maxValForHighest = rng.nextInt(in: 5...9)
        let highestIdx = rng.nextInt(in: 0...(itemCount - 1))

        var items: [CruncherItem] = []
        items.reserveCapacity(itemCount)

        for i in 0..<itemCount {
            let (r, c) = chosenSlots[i]
            let rawX = 0.14 + Double(c) * 0.24 + rng.nextDouble(in: -0.020...0.020)
            let rawY = 0.15 + Double(r) * 0.233 + rng.nextDouble(in: -0.018...0.018)
            let nx = DeterministicMath.clamp(rawX, min: 0.11, max: 0.89)
            let ny = DeterministicMath.clamp(rawY, min: 0.11, max: 0.89)
            let phase = rng.nextDouble(in: 0...(Double.pi * 2.0))

            var val = rng.nextInt(in: 1...9)
            var color = CruncherColor.allCases[rng.nextInt(in: 0...(CruncherColor.allCases.count - 1))]
            var motion = CruncherMotion.still
            var fontScale = rng.nextDouble(in: 0.78...1.32)

            if rng.nextBool(probability: 0.32) {
                let anims: [CruncherMotion] = [.sliding, .spinning, .pulsing]
                motion = anims[rng.nextInt(in: 0...(anims.count - 1))]
            }

            switch query {
            case .countColor(let targetColor):
                if matchIndices.contains(i) {
                    color = targetColor
                } else {
                    let others = CruncherColor.allCases.filter { $0 != targetColor }
                    color = others[rng.nextInt(in: 0...(others.count - 1))]
                }
            case .countValue(let targetVal):
                if matchIndices.contains(i) {
                    val = targetVal
                } else {
                    let others = (1...9).filter { $0 != targetVal }
                    val = others[rng.nextInt(in: 0...(others.count - 1))]
                }
            case .countMotion(let targetMotion):
                if matchIndices.contains(i) {
                    motion = targetMotion
                } else {
                    let others = CruncherMotion.allCases.filter { $0 != targetMotion }
                    motion = rng.nextBool(probability: 0.65) ? .still : others[rng.nextInt(in: 0...(others.count - 1))]
                }
            case .highestValue:
                if i == highestIdx {
                    val = maxValForHighest
                    // Classic DS Brain Age visual trick: make the highest value slightly smaller!
                    fontScale = rng.nextDouble(in: 0.72...0.95)
                } else {
                    val = rng.nextInt(in: 1...(maxValForHighest - 1))
                    if val <= 3 && rng.nextBool(probability: 0.4) {
                        fontScale = rng.nextDouble(in: 1.28...1.48)
                    }
                }
            }

            items.append(
                CruncherItem(
                    id: i,
                    value: val,
                    color: color,
                    motion: motion,
                    fontScale: fontScale,
                    normX: nx,
                    normY: ny,
                    phase: phase
                )
            )
        }

        let answer: Int
        switch query {
        case .countColor(let c):
            answer = items.filter { $0.color == c }.count
        case .countValue(let v):
            answer = items.filter { $0.value == v }.count
        case .countMotion(let m):
            answer = items.filter { $0.motion == m }.count
        case .highestValue:
            answer = items.map(\.value).max() ?? 1
        }

        return NumberCruncherTrial(
            index: index,
            query: query,
            items: items,
            expectedAnswer: max(0, min(9, answer))
        )
    }
}

// MARK: - 12. Time Lapse (DS Brain Age Analog Clock Difference)

public struct TimeLapseOption: Equatable, Hashable, Sendable, Identifiable {
    public var id: Int { minutes }
    public let minutes: Int
    public let label: String
}

public struct TimeLapseTrial: Equatable, Sendable {
    public let index: Int
    /// Total minutes from 0 (`12:00`) to `719` (`11:59`).
    public let startTotalMinutes: Int
    public let elapsedMinutes: Int
    public let isMinimalDial: Bool
    public let options: [TimeLapseOption]

    public var endTotalMinutes: Int {
        (startTotalMinutes + elapsedMinutes) % 720
    }

    public var startHour: Int {
        let h = (startTotalMinutes / 60) % 12
        return h == 0 ? 12 : h
    }

    public var startMinute: Int { startTotalMinutes % 60 }

    public var endHour: Int {
        let h = (endTotalMinutes / 60) % 12
        return h == 0 ? 12 : h
    }

    public var endMinute: Int { endTotalMinutes % 60 }

    public var expectedLabel: String {
        TimeLapseEngine.formatDuration(minutes: elapsedMinutes)
    }
}

public struct TimeLapseEngine: Sendable, Equatable {
    public let seed: UInt64
    public let difficulty: Int
    public private(set) var trialIndex: Int = 0
    public private(set) var currentTrial: TimeLapseTrial

    public init(seed: UInt64, difficulty: Int = 1) {
        self.seed = seed
        self.difficulty = max(1, min(2, difficulty))
        self.currentTrial = Self.generateTrial(at: 0, seed: seed, difficulty: self.difficulty)
    }

    @discardableResult
    public mutating func answer(minutes guess: Int) -> Bool {
        let ok = (guess == currentTrial.elapsedMinutes)
        trialIndex += 1
        currentTrial = Self.generateTrial(at: trialIndex, seed: seed, difficulty: difficulty)
        return ok
    }

    public static func formatDuration(minutes: Int) -> String {
        let h = minutes / 60
        let m = minutes % 60
        if h == 0 {
            return "\(m)m"
        } else if m == 0 {
            return "\(h)h 00m"
        } else {
            return String(format: "%dh %02dm", h, m)
        }
    }

    public static func generateTrial(at index: Int, seed: UInt64, difficulty: Int) -> TimeLapseTrial {
        let salt = UInt64(index &+ 1) &* 0xA24B_AED4_963E_E407 ^ 0x71AE_C10C
        var rng = SplitMix64(seed: SplitMix64.deriveSeed(base: seed, salt: salt))

        let step = difficulty >= 2 ? 5 : 15
        let startSteps = rng.nextInt(in: 0...(720 / step - 1))
        let startMinutes = startSteps * step

        // Elapsed duration stays within 30m .. 6h 00m (Normal) / 6h 55m (Hard) so forward clock delta is unambiguous
        let minElapsedSteps = 30 / step
        let maxElapsedSteps = (difficulty >= 2 ? 415 : 360) / step
        let elapsedMinutes = rng.nextInt(in: minElapsedSteps...maxElapsedSteps) * step

        // Build 3 unique plausible distractors
        let offsets = difficulty >= 2
            ? [-60, -30, -15, -10, -5, 5, 10, 15, 30, 60]
            : [-60, -45, -30, -15, 15, 30, 45, 60]
        var optionMins: Set<Int> = [elapsedMinutes]
        let shuffledOffsets = rng.shuffled(offsets)
        for off in shuffledOffsets where optionMins.count < 4 {
            let cand = elapsedMinutes + off
            if cand >= 15 && cand <= 480 && cand != elapsedMinutes {
                optionMins.insert(cand)
            }
        }
        var fallback = elapsedMinutes + step
        while optionMins.count < 4 {
            optionMins.insert(fallback)
            fallback += step
        }

        let builtOptions = rng.shuffled(optionMins.sorted()).map {
            TimeLapseOption(minutes: $0, label: formatDuration(minutes: $0))
        }

        return TimeLapseTrial(
            index: index,
            startTotalMinutes: startMinutes,
            elapsedMinutes: elapsedMinutes,
            isMinimalDial: difficulty >= 2,
            options: builtOptions
        )
    }
}
