import Foundation

// MARK: - Echo Pulse (Auditory-Visual Harmonic Sequence Recall)

public enum EchoPulseTapResult: Equatable, Sendable {
    case ignored
    case correct(stepIndex: Int, remaining: Int)
    case waveCleared(completedWave: Int, completedLength: Int, nextLength: Int)
    case wrong(expectedPad: Int, tappedPad: Int)
}

public struct EchoPulseCadence: Equatable, Sendable {
    public let litSeconds: Double
    public let gapSeconds: Double

    public init(litSeconds: Double, gapSeconds: Double) {
        self.litSeconds = litSeconds
        self.gapSeconds = gapSeconds
    }
}

/// Deterministic serial pulse-chain sequencer for Echo Pulse.
/// Normal uses 4 harmonic pads starting at length 2 (`C4, E4, G4, C5`);
/// Hard uses 6 hexatonic pads starting at length 3 (`C4, D4, E4, G4, A4, C5`).
public struct EchoPulseEngine: Sendable, Equatable {
    public let seed: UInt64
    public let difficulty: Int
    public let padCount: Int
    public let startingLength: Int
    public private(set) var waveIndex: Int = 0
    public private(set) var sequence: [Int] = []
    public private(set) var inputIndex: Int = 0
    public private(set) var peakLength: Int
    public private(set) var isWaveComplete: Bool = false

    private var rng: SplitMix64

    public var waveNumber: Int { waveIndex + 1 }

    public var expectedPad: Int? {
        guard !isWaveComplete, inputIndex >= 0, inputIndex < sequence.count else { return nil }
        return sequence[inputIndex]
    }

    public var currentCadence: EchoPulseCadence {
        Self.cadence(forWaveIndex: waveIndex, difficulty: difficulty)
    }

    public init(seed: UInt64, difficulty: Int = 1) {
        let clampedDifficulty = max(1, min(2, difficulty))
        self.seed = seed
        self.difficulty = clampedDifficulty
        self.padCount = clampedDifficulty >= 2 ? 6 : 4
        self.startingLength = clampedDifficulty >= 2 ? 3 : 2
        self.peakLength = self.startingLength
        self.rng = SplitMix64(seed: seed ^ 0x4543_484F)
        self.sequence.reserveCapacity(self.startingLength + 12)
        for _ in 0..<self.startingLength {
            self.sequence.append(self.nextNote())
        }
    }

    /// Maps pad index into `ArcadeFeedback.shared.playResonatorTone(index:)` (`0...5` = C4, D4, E4, G4, A4, C5).
    public static func resonatorToneIndex(forPad pad: Int, padCount: Int) -> Int {
        let majorFour = [0, 2, 3, 5]
        let hexatonicSix = [0, 1, 2, 3, 4, 5]
        let table = padCount <= 4 ? majorFour : hexatonicSix
        let safeIndex = ((pad % table.count) + table.count) % table.count
        return table[safeIndex]
    }

    public static func cadence(forWaveIndex waveIndex: Int, difficulty: Int) -> EchoPulseCadence {
        // Interpolates smoothly from Wave 1 (index 0) to its speed floor at Wave 7+ (index 6+).
        let progress = min(1.0, Double(max(0, waveIndex)) / 6.0)
        if difficulty >= 2 {
            let lit = 0.30 - (0.30 - 0.21) * progress
            let gap = 0.09 - (0.09 - 0.06) * progress
            return EchoPulseCadence(litSeconds: lit, gapSeconds: gap)
        } else {
            let lit = 0.38 - (0.38 - 0.26) * progress
            let gap = 0.12 - (0.12 - 0.08) * progress
            return EchoPulseCadence(litSeconds: lit, gapSeconds: gap)
        }
    }

    @discardableResult
    public mutating func tap(pad: Int) -> EchoPulseTapResult {
        guard !isWaveComplete,
              pad >= 0,
              pad < padCount,
              let expected = expectedPad else {
            return .ignored
        }
        if pad == expected {
            let completedStep = inputIndex
            inputIndex += 1
            let remaining = sequence.count - inputIndex
            if remaining == 0 {
                isWaveComplete = true
                let completedLen = sequence.count
                peakLength = max(peakLength, completedLen)
                return .waveCleared(
                    completedWave: waveNumber,
                    completedLength: completedLen,
                    nextLength: completedLen + 1
                )
            }
            return .correct(stepIndex: completedStep, remaining: remaining)
        } else {
            return .wrong(expectedPad: expected, tappedPad: pad)
        }
    }

    public mutating func advanceToNextWave() {
        waveIndex += 1
        inputIndex = 0
        isWaveComplete = false
        sequence.append(nextNote())
        peakLength = max(peakLength, sequence.count)
    }

    /// Resets playback position after a mistake.
    /// Lives mode replays the exact chain; timed override trims 1 note down to `startingLength`.
    public mutating func prepareReplayAfterMistake(usesLives: Bool) {
        inputIndex = 0
        isWaveComplete = false
        if !usesLives && sequence.count > startingLength {
            sequence.removeLast()
        }
    }

    /// Generates the next deterministic pad index while capping identical consecutive notes at 2.
    private mutating func nextNote() -> Int {
        if sequence.count >= 2 {
            let last = sequence[sequence.count - 1]
            let prev = sequence[sequence.count - 2]
            if last == prev {
                let candidates = (0..<padCount).filter { $0 != last }
                return candidates[rng.nextInt(in: 0...(candidates.count - 1))]
            }
        }
        return rng.nextInt(in: 0...(padCount - 1))
    }
}
