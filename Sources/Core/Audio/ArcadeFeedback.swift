import AVFoundation
import UIKit

/// Procedural retro-arcade synthesizer + crisp tactile haptics.
/// Zero external audio files required; mixes politely with background music.
@MainActor
public final class ArcadeFeedback {
    public static let shared = ArcadeFeedback()

    public var soundEnabled: Bool {
        didSet {
            UserDefaults.standard.set(soundEnabled, forKey: "minigames.soundEnabled")
        }
    }

    public var hapticsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(hapticsEnabled, forKey: "minigames.hapticsEnabled")
        }
    }

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let sampleRate: Double = 44_100
    private let format: AVAudioFormat
    private var isEngineReady = false
    private var lastEngineRetryAt: Double = -10.0

    private var foundBuffer: AVAudioPCMBuffer?
    private var wrongBuffer: AVAudioPCMBuffer?
    private var startBuffer: AVAudioPCMBuffer?
    private var tickBuffer: AVAudioPCMBuffer?
    private var victoryBuffer: AVAudioPCMBuffer?
    private var tapBuffer: AVAudioPCMBuffer?
    private var chopBuffer: AVAudioPCMBuffer?
    private var jumpBuffer: AVAudioPCMBuffer?
    private var throwBuffer: AVAudioPCMBuffer?
    private var slamBuffer: AVAudioPCMBuffer?

    private let notificationHaptic = UINotificationFeedbackGenerator()
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let heavyImpact = UIImpactFeedbackGenerator(style: .heavy)

    private init() {
        if UserDefaults.standard.object(forKey: "minigames.soundEnabled") == nil {
            self.soundEnabled = true
        } else {
            self.soundEnabled = UserDefaults.standard.bool(forKey: "minigames.soundEnabled")
        }
        if UserDefaults.standard.object(forKey: "minigames.hapticsEnabled") == nil {
            self.hapticsEnabled = true
        } else {
            self.hapticsEnabled = UserDefaults.standard.bool(forKey: "minigames.hapticsEnabled")
        }

        self.format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        setupAudioEngine()
        prebuildBuffers()
    }

    private func setupAudioEngine() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            engine.attach(playerNode)
            engine.connect(playerNode, to: engine.mainMixerNode, format: format)
            engine.mainMixerNode.outputVolume = 0.45
            engine.prepare()
            try engine.start()
            isEngineReady = true
        } catch {
            isEngineReady = false
            lastEngineRetryAt = ProcessInfo.processInfo.systemUptime
        }
    }

    private func prebuildBuffers() {
        // Rising classic DS-style Wanted! find arpeggio (C5 -> E5 -> G5 -> C6)
        foundBuffer = synthesizeSequence([
            (freq: 523.25, duration: 0.065, wave: .triangle, gain: 0.65),
            (freq: 659.25, duration: 0.065, wave: .triangle, gain: 0.70),
            (freq: 783.99, duration: 0.075, wave: .triangle, gain: 0.75),
            (freq: 1046.50, duration: 0.190, wave: .squareSoft, gain: 0.65)
        ])

        // Retro buzzer for wrong face tap
        wrongBuffer = synthesizeSequence([
            (freq: 175.0, duration: 0.095, wave: .saw, gain: 0.55),
            (freq: 138.0, duration: 0.140, wave: .saw, gain: 0.50)
        ])

        // Crisp round-start ready chime
        startBuffer = synthesizeSequence([
            (freq: 440.0, duration: 0.055, wave: .triangle, gain: 0.55),
            (freq: 880.0, duration: 0.110, wave: .triangle, gain: 0.60)
        ])

        // Subtle timer tick
        tickBuffer = synthesizeSequence([
            (freq: 980.0, duration: 0.038, wave: .sine, gain: 0.32)
        ])

        // Soft UI tap
        tapBuffer = synthesizeSequence([
            (freq: 660.0, duration: 0.025, wave: .sine, gain: 0.24)
        ])

        // Punchy wooden axe chop thwack
        chopBuffer = synthesizeSequence([
            (freq: 290.0, duration: 0.024, wave: .triangle, gain: 0.65),
            (freq: 165.0, duration: 0.032, wave: .saw, gain: 0.42)
        ])

        // Classic bright rising Mario-style jump boing
        jumpBuffer = synthesizeSequence([
            (freq: 360.0, duration: 0.035, wave: .triangle, gain: 0.55),
            (freq: 540.0, duration: 0.045, wave: .triangle, gain: 0.60),
            (freq: 760.0, duration: 0.060, wave: .sine, gain: 0.50)
        ])

        // Crisp snowy whoosh launch
        throwBuffer = synthesizeSequence([
            (freq: 520.0, duration: 0.040, wave: .sine, gain: 0.45),
            (freq: 320.0, duration: 0.060, wave: .triangle, gain: 0.42)
        ])

        // Deep heavy book page slam thump
        slamBuffer = synthesizeSequence([
            (freq: 120.0, duration: 0.070, wave: .saw, gain: 0.68),
            (freq: 82.0, duration: 0.110, wave: .triangle, gain: 0.62)
        ])

        // Match victory fanfare
        victoryBuffer = synthesizeSequence([
            (freq: 523.25, duration: 0.085, wave: .squareSoft, gain: 0.55),
            (freq: 659.25, duration: 0.085, wave: .squareSoft, gain: 0.58),
            (freq: 783.99, duration: 0.085, wave: .squareSoft, gain: 0.60),
            (freq: 1046.50, duration: 0.120, wave: .squareSoft, gain: 0.65),
            (freq: 783.99, duration: 0.075, wave: .triangle, gain: 0.55),
            (freq: 1046.50, duration: 0.300, wave: .squareSoft, gain: 0.70)
        ])
    }

    public func prepareHaptics() {
        guard hapticsEnabled else { return }
        notificationHaptic.prepare()
        lightImpact.prepare()
        mediumImpact.prepare()
        heavyImpact.prepare()
    }

    public func playFound() {
        if hapticsEnabled {
            notificationHaptic.notificationOccurred(.success)
        }
        play(buffer: foundBuffer)
    }

    public func playWrong() {
        if hapticsEnabled {
            notificationHaptic.notificationOccurred(.error)
        }
        play(buffer: wrongBuffer)
    }

    public func playRoundStart() {
        if hapticsEnabled {
            lightImpact.impactOccurred(intensity: 0.7)
        }
        play(buffer: startBuffer)
    }

    public func playTick() {
        if hapticsEnabled {
            lightImpact.impactOccurred(intensity: 0.4)
        }
        play(buffer: tickBuffer)
    }

    public func playButtonTap() {
        if hapticsEnabled {
            lightImpact.impactOccurred(intensity: 0.5)
        }
        play(buffer: tapBuffer)
    }

    public func playKeyClick() {
        if hapticsEnabled {
            lightImpact.impactOccurred(intensity: 0.35)
        }
        play(buffer: tapBuffer)
    }

    public func playLocalTargetHitPulse() {
        if hapticsEnabled {
            mediumImpact.impactOccurred(intensity: 1.0)
        }
    }

    public func playWoodChop() {
        if hapticsEnabled {
            lightImpact.impactOccurred(intensity: 0.85)
        }
        play(buffer: chopBuffer)
    }

    public func playJump() {
        if hapticsEnabled {
            lightImpact.impactOccurred(intensity: 0.65)
        }
        play(buffer: jumpBuffer)
    }

    public func playSnowballThrow() {
        if hapticsEnabled {
            mediumImpact.impactOccurred(intensity: 0.85)
        }
        play(buffer: throwBuffer)
    }

    public func playPageSlam() {
        if hapticsEnabled {
            heavyImpact.impactOccurred(intensity: 0.95)
        }
        play(buffer: slamBuffer)
    }

    public func playVictory() {
        if hapticsEnabled {
            notificationHaptic.notificationOccurred(.success)
        }
        play(buffer: victoryBuffer)
    }

    public func playDefeat() {
        if hapticsEnabled {
            heavyImpact.impactOccurred(intensity: 0.9)
        }
        play(buffer: wrongBuffer)
    }

    private func play(buffer: AVAudioPCMBuffer?) {
        guard soundEnabled, let buffer else { return }
        if !isEngineReady || !engine.isRunning {
            let now = ProcessInfo.processInfo.systemUptime
            guard (now - lastEngineRetryAt) >= 3.0 else { return }
            lastEngineRetryAt = now
            do {
                try engine.start()
                isEngineReady = true
            } catch {
                isEngineReady = false
                return
            }
        }
        // Schedule with `.interrupts` directly without calling synchronous `playerNode.stop()`
        // so rapid keypad taps and chops achieve true sub-millisecond main-thread latency!
        playerNode.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        if !playerNode.isPlaying {
            playerNode.play()
        }
    }

    private enum Waveform {
        case sine
        case triangle
        case squareSoft
        case saw
    }

    private func synthesizeSequence(
        _ notes: [(freq: Double, duration: Double, wave: Waveform, gain: Float)]
    ) -> AVAudioPCMBuffer? {
        let totalSamples = notes.reduce(0) { $0 + Int($1.duration * sampleRate) }
        guard totalSamples > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(totalSamples)),
              let channel = buffer.floatChannelData?[0] else {
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(totalSamples)

        var cursor = 0
        for note in notes {
            let count = Int(note.duration * sampleRate)
            let attackSamples = max(1, Int(0.008 * sampleRate))
            let releaseSamples = max(1, Int(min(0.045, note.duration * 0.45) * sampleRate))

            for i in 0..<count where cursor < totalSamples {
                let t = Double(i) / sampleRate
                let phase = (t * note.freq).truncatingRemainder(dividingBy: 1.0)
                let raw: Double
                switch note.wave {
                case .sine:
                    raw = sin(2.0 * .pi * phase)
                case .triangle:
                    raw = 1.0 - 4.0 * abs(phase - 0.5)
                case .squareSoft:
                    let s = sin(2.0 * .pi * phase)
                    let h3 = sin(6.0 * .pi * phase) * 0.30
                    raw = max(-1.0, min(1.0, (s + h3) * 0.85))
                case .saw:
                    raw = (2.0 * phase - 1.0) * 0.7
                }

                var env: Double = 1.0
                if i < attackSamples {
                    env = Double(i) / Double(attackSamples)
                } else if i > count - releaseSamples {
                    env = Double(count - i) / Double(releaseSamples)
                }

                channel[cursor] = Float(raw * env) * note.gain
                cursor += 1
            }
        }
        return buffer
    }
}
