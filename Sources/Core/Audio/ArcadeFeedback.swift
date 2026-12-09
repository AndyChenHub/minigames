import AVFoundation
import UIKit

/// Procedural retro-arcade synthesizer with an 8-voice round-robin pool and crisp tactile haptics.
/// Zero external audio files required; respects the hardware silent switch and mixes with music.
@MainActor
public final class ArcadeFeedback {
    public static let shared = ArcadeFeedback()

    public var soundEnabled: Bool {
        didSet {
            UserDefaults.standard.set(soundEnabled, forKey: "minigames.soundEnabled")
            if !soundEnabled {
                pauseAudioEngine()
            }
        }
    }

    public var hapticsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(hapticsEnabled, forKey: "minigames.hapticsEnabled")
        }
    }

    private static let voiceCount = 8
    private static let sampleRate: Double = 44_100

    private let engine = AVAudioEngine()
    private let playerNodes: [AVAudioPlayerNode]
    private var nextVoiceIndex: Int = 0
    private let format: AVAudioFormat?
    private var isGraphConfigured = false
    private var isEngineReady = false
    private var lastEngineRetryAt: Double = -10.0
    private var observerTokens: [NSObjectProtocol] = []

    private var foundBuffer: AVAudioPCMBuffer?
    private var wrongBuffer: AVAudioPCMBuffer?
    private var startBuffer: AVAudioPCMBuffer?
    private var tickBuffer: AVAudioPCMBuffer?
    private var victoryBuffer: AVAudioPCMBuffer?
    private var tapBuffer: AVAudioPCMBuffer?
    private var chopBuffers: [AVAudioPCMBuffer] = []
    private var hollowBonkBuffer: AVAudioPCMBuffer?
    private var neutralFinishBuffer: AVAudioPCMBuffer?
    private var switchSnapBuffer: AVAudioPCMBuffer?
    private var ventSuccessBuffers: [AVAudioPCMBuffer] = []
    private var hullAlarmBuffer: AVAudioPCMBuffer?
    private var standoffPulseBuffer: AVAudioPCMBuffer?
    private var decoyBoingBuffer: AVAudioPCMBuffer?
    private var crownBellBuffer: AVAudioPCMBuffer?
    private var resonatorBuffers: [AVAudioPCMBuffer] = []
    private var chordSweepBuffer: AVAudioPCMBuffer?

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

        self.playerNodes = (0..<Self.voiceCount).map { _ in AVAudioPlayerNode() }
        self.format = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 1)
        installAudioObservers()
        prebuildBuffers()
        // Intentionally defer AVAudioSession activation & engine.start() until first audible sound.
    }

    // MARK: - Audio Engine Lifecycle & Recovery

    private func installAudioObservers() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()

        let interruption = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session,
            queue: .main
        ) { [weak self] notification in
            let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let type = rawType.flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            Task { @MainActor [weak self] in
                self?.handleAudioInterruption(type)
            }
        }

        let routeChange = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: session,
            queue: .main
        ) { [weak self] notification in
            let rawReason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            let reason = rawReason.flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
            Task { @MainActor [weak self] in
                self?.handleRouteChange(reason)
            }
        }

        let configChange = center.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleEngineConfigurationChange()
            }
        }

        observerTokens = [interruption, routeChange, configChange]
    }

    private func handleAudioInterruption(_ type: AVAudioSession.InterruptionType?) {
        switch type {
        case .began:
            pauseAudioEngine()
        case .ended:
            isEngineReady = false
            lastEngineRetryAt = -10.0
        case .none:
            break
        @unknown default:
            isEngineReady = false
        }
    }

    private func handleRouteChange(_ reason: AVAudioSession.RouteChangeReason?) {
        guard let reason else { return }
        switch reason {
        case .oldDeviceUnavailable, .newDeviceAvailable, .categoryChange, .override, .wakeFromSleep, .routeConfigurationChange:
            isEngineReady = false
            lastEngineRetryAt = -10.0
        default:
            break
        }
    }

    private func handleEngineConfigurationChange() {
        stopVoicesSafely()
        engine.stop()
        isGraphConfigured = false
        isEngineReady = false
        lastEngineRetryAt = -10.0
    }

    /// Suspends audio IO cleanly when the application transitions into the background.
    public func pauseForBackground() {
        pauseAudioEngine()
        lastEngineRetryAt = -10.0
    }

    private func pauseAudioEngine() {
        stopVoicesSafely()
        if engine.isRunning {
            engine.pause()
        }
        isEngineReady = false
    }

    private func stopVoicesSafely() {
        for node in playerNodes where node.engine === engine && node.isPlaying {
            node.stop()
        }
    }

    private func configureGraphIfNeeded(format: AVAudioFormat) {
        guard !isGraphConfigured else { return }
        let mixer = engine.mainMixerNode
        for node in playerNodes {
            if node.engine !== engine {
                engine.attach(node)
            }
            engine.disconnectNodeOutput(node)
            engine.connect(node, to: mixer, format: format)
            node.volume = 0.82
        }
        mixer.outputVolume = 0.46
        isGraphConfigured = true
    }

    private func ensureEngineRunning() -> Bool {
        guard let format else { return false }
        if isGraphConfigured && isEngineReady && engine.isRunning {
            return true
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard (now - lastEngineRetryAt) >= 1.5 else { return false }
        lastEngineRetryAt = now

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            configureGraphIfNeeded(format: format)
            engine.prepare()
            try engine.start()
            isEngineReady = true
            return true
        } catch {
            isEngineReady = false
            return false
        }
    }

    // MARK: - Buffer Synthesis

    private func prebuildBuffers() {
        // Rising classic find arpeggio (C5 -> E5 -> G5 -> C6)
        foundBuffer = synthesizeSequence([
            ToneSpec(freqStart: 523.25, duration: 0.062, wave: .triangle, gain: 0.62),
            ToneSpec(freqStart: 659.25, duration: 0.062, wave: .triangle, gain: 0.68),
            ToneSpec(freqStart: 783.99, duration: 0.072, wave: .triangle, gain: 0.72),
            ToneSpec(freqStart: 1046.50, duration: 0.185, wave: .squareSoft, gain: 0.60)
        ])

        // Retro buzzer for wrong answer / decoy tap
        wrongBuffer = synthesizeSequence([
            ToneSpec(freqStart: 178.0, freqEnd: 164.0, duration: 0.090, wave: .saw, gain: 0.48),
            ToneSpec(freqStart: 142.0, freqEnd: 126.0, duration: 0.135, wave: .saw, gain: 0.44)
        ])

        // Crisp round-start ready chime
        startBuffer = synthesizeSequence([
            ToneSpec(freqStart: 440.0, duration: 0.055, wave: .triangle, gain: 0.52),
            ToneSpec(freqStart: 880.0, duration: 0.115, wave: .triangle, gain: 0.58)
        ])

        // Subtle timer tick
        tickBuffer = synthesizeSequence([
            ToneSpec(freqStart: 980.0, freqEnd: 920.0, duration: 0.036, wave: .sine, gain: 0.30)
        ])

        // Soft UI tap / keypad click
        tapBuffer = synthesizeSequence([
            ToneSpec(freqStart: 690.0, freqEnd: 610.0, duration: 0.024, wave: .sine, gain: 0.24)
        ])

        // Upgraded wood-crack axe chop variants pitched gently upward with streak (0...5)
        let chopPitchMultipliers: [Double] = [1.0, 1.045, 1.095, 1.15, 1.21, 1.28]
        chopBuffers = chopPitchMultipliers.enumerated().compactMap { idx, mult in
            synthesizeWoodChop(pitchMultiplier: mult, seed: UInt64(0xC409_1001 + idx * 97))
        }

        // Hollow woody bonk for branch collision
        hollowBonkBuffer = synthesizeHollowBonk()

        // Calm neutral cue when a multiplayer round/match concludes with another winner
        neutralFinishBuffer = synthesizeSequence([
            ToneSpec(freqStart: 659.25, duration: 0.070, wave: .triangle, gain: 0.40),
            ToneSpec(freqStart: 587.33, duration: 0.070, wave: .triangle, gain: 0.38),
            ToneSpec(freqStart: 523.25, duration: 0.145, wave: .sine, gain: 0.36)
        ])

        // Crisp tactile switch snap for Overload control deck
        switchSnapBuffer = synthesizeSwitchSnap()

        // Rising pentatonic vent-success cues (comboStep 0...5)
        let ventBaseFreqs: [Double] = [523.25, 587.33, 659.25, 783.99, 880.00, 1046.50]
        ventSuccessBuffers = ventBaseFreqs.compactMap { base in
            synthesizeSequence([
                ToneSpec(freqStart: base, duration: 0.052, wave: .triangle, gain: 0.54),
                ToneSpec(freqStart: base * 1.25, duration: 0.058, wave: .triangle, gain: 0.58),
                ToneSpec(freqStart: base * 1.5, duration: 0.115, wave: .sine, gain: 0.52)
            ])
        }

        // Urgent dual reactor hull alarm pulse
        hullAlarmBuffer = synthesizeSequence([
            ToneSpec(freqStart: 392.0, freqEnd: 311.13, duration: 0.115, wave: .squareSoft, gain: 0.50),
            ToneSpec(freqStart: 277.18, freqEnd: 207.65, duration: 0.155, wave: .saw, gain: 0.44)
        ])

        // Muted low heartbeat standoff tension pulse
        standoffPulseBuffer = synthesizeStandoffPulse()

        // Playful springy pitch-bent decoy boing
        decoyBoingBuffer = synthesizeDecoyBoing()

        // Bright harmonic crown bell strike
        crownBellBuffer = synthesizeCrownBell()

        // Echo Pulse pentatonic resonators: C4, D4, E4, G4, A4, C5
        let pentatonic: [Double] = [261.63, 293.66, 329.63, 392.00, 440.00, 523.25]
        resonatorBuffers = pentatonic.compactMap { synthesizeResonator(freq: $0) }

        // Ascending resonant harmonic chord sweep
        chordSweepBuffer = synthesizeChordSweep()

        // Match victory fanfare
        victoryBuffer = synthesizeSequence([
            ToneSpec(freqStart: 523.25, duration: 0.082, wave: .squareSoft, gain: 0.50),
            ToneSpec(freqStart: 659.25, duration: 0.082, wave: .squareSoft, gain: 0.54),
            ToneSpec(freqStart: 783.99, duration: 0.082, wave: .squareSoft, gain: 0.56),
            ToneSpec(freqStart: 1046.50, duration: 0.118, wave: .squareSoft, gain: 0.60),
            ToneSpec(freqStart: 783.99, duration: 0.072, wave: .triangle, gain: 0.52),
            ToneSpec(freqStart: 1046.50, duration: 0.290, wave: .squareSoft, gain: 0.64)
        ])
    }

    // MARK: - Public Playback API

    public func prepareHaptics() {
        guard hapticsEnabled else { return }
        notificationHaptic.prepare()
        lightImpact.prepare()
        mediumImpact.prepare()
        heavyImpact.prepare()
    }

    public func playFound() {
        triggerNotification(.success)
        play(buffer: foundBuffer)
    }

    public func playWrong() {
        triggerNotification(.error)
        play(buffer: wrongBuffer)
    }

    public func playRoundStart() {
        triggerLight(intensity: 0.7)
        play(buffer: startBuffer)
    }

    public func playTick() {
        triggerLight(intensity: 0.4)
        play(buffer: tickBuffer)
    }

    public func playButtonTap() {
        triggerLight(intensity: 0.5)
        play(buffer: tapBuffer)
    }

    public func playKeyClick() {
        triggerLight(intensity: 0.35)
        play(buffer: tapBuffer)
    }

    public func playLocalTargetHitPulse() {
        if hapticsEnabled {
            mediumImpact.impactOccurred(intensity: 1.0)
            mediumImpact.prepare()
        }
    }

    public func playWoodChop() {
        playChop(streak: 0)
    }

    public func playChop() {
        playChop(streak: 0)
    }

    public func playChop(streak: Int) {
        triggerLight(intensity: 0.85)
        guard !chopBuffers.isEmpty else { return }
        let bucket = max(0, min(chopBuffers.count - 1, streak / 5))
        play(buffer: chopBuffers[bucket])
    }

    public func playHollowBonk() {
        triggerNotification(.error)
        play(buffer: hollowBonkBuffer)
    }

    public func playNeutralFinish() {
        triggerLight(intensity: 0.55)
        play(buffer: neutralFinishBuffer)
    }

    public func playSwitchSnap() {
        triggerLight(intensity: 0.55)
        play(buffer: switchSnapBuffer)
    }

    public func playVentSuccess(comboStep: Int) {
        triggerNotification(.success)
        guard !ventSuccessBuffers.isEmpty else { return }
        let idx = max(0, min(ventSuccessBuffers.count - 1, comboStep))
        play(buffer: ventSuccessBuffers[idx])
    }

    public func playHullAlarm() {
        triggerHeavy(intensity: 0.88)
        play(buffer: hullAlarmBuffer)
    }

    public func playStandoffPulse() {
        if hapticsEnabled {
            mediumImpact.impactOccurred(intensity: 0.62)
            mediumImpact.prepare()
        }
        play(buffer: standoffPulseBuffer)
    }

    public func playDecoyBoing() {
        triggerNotification(.warning)
        play(buffer: decoyBoingBuffer)
    }

    public func playCrownBell() {
        triggerNotification(.success)
        play(buffer: crownBellBuffer)
    }

    public func playResonatorTone(index: Int) {
        triggerLight(intensity: 0.60)
        guard !resonatorBuffers.isEmpty else { return }
        let count = resonatorBuffers.count
        let safeIndex = ((index % count) + count) % count
        play(buffer: resonatorBuffers[safeIndex])
    }

    public func playChordSweep() {
        triggerNotification(.success)
        play(buffer: chordSweepBuffer)
    }

    public func playVictory() {
        triggerNotification(.success)
        play(buffer: victoryBuffer)
    }

    public func playDefeat() {
        triggerHeavy(intensity: 0.9)
        play(buffer: wrongBuffer)
    }

    private func triggerNotification(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        guard hapticsEnabled else { return }
        notificationHaptic.notificationOccurred(type)
        notificationHaptic.prepare()
    }

    private func triggerLight(intensity: CGFloat) {
        guard hapticsEnabled else { return }
        lightImpact.impactOccurred(intensity: intensity)
        lightImpact.prepare()
    }

    private func triggerHeavy(intensity: CGFloat) {
        guard hapticsEnabled else { return }
        heavyImpact.impactOccurred(intensity: intensity)
        heavyImpact.prepare()
    }

    private func play(buffer: AVAudioPCMBuffer?) {
        guard soundEnabled, let buffer else { return }
        guard ensureEngineRunning() else { return }

        let node = playerNodes[nextVoiceIndex]
        nextVoiceIndex = (nextVoiceIndex + 1) % playerNodes.count
        guard node.engine === engine, engine.isRunning else { return }

        node.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        if !node.isPlaying {
            node.play()
        }
    }

    // MARK: - Procedural Waveform Helpers

    private enum Waveform {
        case sine
        case triangle
        case squareSoft
        case saw
    }

    private struct ToneSpec {
        let freqStart: Double
        let freqEnd: Double
        let duration: Double
        let wave: Waveform
        let gain: Float

        init(freqStart: Double, freqEnd: Double? = nil, duration: Double, wave: Waveform, gain: Float) {
            self.freqStart = freqStart
            self.freqEnd = freqEnd ?? freqStart
            self.duration = duration
            self.wave = wave
            self.gain = gain
        }
    }

    private func makeBuffer(duration: Double) -> (AVAudioPCMBuffer, UnsafeMutablePointer<Float>, Int)? {
        let count = Int((duration * Self.sampleRate).rounded())
        guard count > 0,
              let format,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let channel = buffer.floatChannelData?[0] else {
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(count)
        return (buffer, channel, count)
    }

    private static func smoothEnvelope(index: Int, count: Int, attackSec: Double, releaseSec: Double) -> Double {
        let attackSamples = max(1, Int(attackSec * sampleRate))
        let releaseSamples = max(1, Int(releaseSec * sampleRate))
        let attackEnv: Double
        if index < attackSamples {
            let u = Double(index) / Double(attackSamples)
            attackEnv = 0.5 * (1.0 - cos(.pi * u))
        } else {
            attackEnv = 1.0
        }
        let remaining = max(0, count - 1 - index)
        let releaseEnv: Double
        if remaining < releaseSamples {
            let u = Double(remaining) / Double(releaseSamples)
            let raised = 0.5 * (1.0 - cos(.pi * u))
            releaseEnv = pow(raised, 1.35)
        } else {
            releaseEnv = 1.0
        }
        return min(attackEnv, releaseEnv)
    }

    private static func sampleWave(_ wave: Waveform, phase: Double) -> Double {
        let p = phase - floor(phase)
        switch wave {
        case .sine:
            return sin(2.0 * .pi * p)
        case .triangle:
            return 1.0 - 4.0 * abs(p - 0.5)
        case .squareSoft:
            let s = sin(2.0 * .pi * p)
            let h3 = sin(6.0 * .pi * p) * 0.28
            let h5 = sin(10.0 * .pi * p) * 0.10
            return max(-1.0, min(1.0, (s + h3 + h5) * 0.82))
        case .saw:
            return (2.0 * p - 1.0) * 0.68
        }
    }

    private static func nextWhiteNoise(state: inout UInt64) -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        let top = Double((state >> 11) & ((1 << 53) - 1)) / Double(1 << 53)
        return top * 2.0 - 1.0
    }

    private func synthesizeSequence(_ notes: [ToneSpec]) -> AVAudioPCMBuffer? {
        let totalSamples = notes.reduce(0) { $0 + Int(($1.duration * Self.sampleRate).rounded()) }
        guard totalSamples > 0,
              let format,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(totalSamples)),
              let channel = buffer.floatChannelData?[0] else {
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(totalSamples)

        var cursor = 0
        for note in notes {
            let count = Int((note.duration * Self.sampleRate).rounded())
            var phase = 0.0
            let attackSec = min(0.007, note.duration * 0.25)
            let releaseSec = min(0.048, note.duration * 0.48)
            for i in 0..<count where cursor < totalSamples {
                let u = count > 1 ? Double(i) / Double(count - 1) : 0.0
                let freq = note.freqStart + (note.freqEnd - note.freqStart) * u
                phase += freq / Self.sampleRate
                let raw = Self.sampleWave(note.wave, phase: phase)
                let env = Self.smoothEnvelope(index: i, count: count, attackSec: attackSec, releaseSec: releaseSec)
                channel[cursor] = Float(raw * env) * note.gain
                cursor += 1
            }
        }
        return buffer
    }

    private func synthesizeWoodChop(pitchMultiplier: Double, seed: UInt64) -> AVAudioPCMBuffer? {
        let duration = 0.068
        guard let (buffer, channel, count) = makeBuffer(duration: duration) else { return nil }
        var rng = seed
        var prevNoise = 0.0
        var prevBand = 0.0
        var bodyPhase = 0.0
        var knockPhase = 0.0
        for i in 0..<count {
            let t = Double(i) / Self.sampleRate
            let u = t / duration
            // Fast bandpass-shaped crack transient (~14ms)
            let white = Self.nextWhiteNoise(state: &rng)
            let highPassed = white - prevNoise * 0.72
            prevNoise = white
            let band = prevBand * 0.42 + highPassed * 0.58
            prevBand = band
            let crackEnv = exp(-t / 0.0055)

            // Downward pitched woody body thump + hollow resonance click
            let bodyFreq = (320.0 * exp(-u * 1.45) + 115.0) * pitchMultiplier
            bodyPhase += bodyFreq / Self.sampleRate
            let body = Self.sampleWave(.triangle, phase: bodyPhase) * exp(-t / 0.022)

            let knockFreq = 760.0 * pitchMultiplier * (1.0 - 0.35 * u)
            knockPhase += knockFreq / Self.sampleRate
            let knock = sin(2.0 * .pi * knockPhase) * exp(-t / 0.009)

            let edge = Self.smoothEnvelope(index: i, count: count, attackSec: 0.0018, releaseSec: 0.016)
            let mixed = (band * crackEnv * 0.56 + body * 0.62 + knock * 0.28) * edge
            channel[i] = Float(max(-1.0, min(1.0, mixed)))
        }
        return buffer
    }

    private func synthesizeHollowBonk() -> AVAudioPCMBuffer? {
        let duration = 0.145
        guard let (buffer, channel, count) = makeBuffer(duration: duration) else { return nil }
        var p1 = 0.0
        var p2 = 0.0
        for i in 0..<count {
            let t = Double(i) / Self.sampleRate
            let f1 = 295.0 * exp(-t / 0.042) + 118.0
            let f2 = 540.0 * exp(-t / 0.024) + 210.0
            p1 += f1 / Self.sampleRate
            p2 += f2 / Self.sampleRate
            let tone = sin(2.0 * .pi * p1) * exp(-t / 0.058) * 0.68
                + sin(2.0 * .pi * p2) * exp(-t / 0.026) * 0.32
            let edge = Self.smoothEnvelope(index: i, count: count, attackSec: 0.0025, releaseSec: 0.032)
            channel[i] = Float(tone * edge)
        }
        return buffer
    }

    private func synthesizeSwitchSnap() -> AVAudioPCMBuffer? {
        let duration = 0.034
        guard let (buffer, channel, count) = makeBuffer(duration: duration) else { return nil }
        var rng: UInt64 = 0x517C_4A11
        var prev = 0.0
        var phase = 0.0
        for i in 0..<count {
            let t = Double(i) / Self.sampleRate
            let white = Self.nextWhiteNoise(state: &rng)
            let click = (white - prev * 0.80) * exp(-t / 0.0032)
            prev = white
            let freq = 1280.0 - (t / duration) * 560.0
            phase += freq / Self.sampleRate
            let pop = sin(2.0 * .pi * phase) * exp(-t / 0.009)
            let edge = Self.smoothEnvelope(index: i, count: count, attackSec: 0.0012, releaseSec: 0.009)
            channel[i] = Float(max(-1.0, min(1.0, (click * 0.44 + pop * 0.38) * edge)))
        }
        return buffer
    }

    private func synthesizeStandoffPulse() -> AVAudioPCMBuffer? {
        let duration = 0.095
        guard let (buffer, channel, count) = makeBuffer(duration: duration) else { return nil }
        var lowPhase = 0.0
        var tickPhase = 0.0
        for i in 0..<count {
            let t = Double(i) / Self.sampleRate
            let lowFreq = 152.0 * exp(-t / 0.035) + 78.0
            lowPhase += lowFreq / Self.sampleRate
            tickPhase += 840.0 / Self.sampleRate
            let thump = sin(2.0 * .pi * lowPhase) * exp(-t / 0.040) * 0.62
            let rim = sin(2.0 * .pi * tickPhase) * exp(-t / 0.006) * 0.22
            let edge = Self.smoothEnvelope(index: i, count: count, attackSec: 0.003, releaseSec: 0.025)
            channel[i] = Float((thump + rim) * edge)
        }
        return buffer
    }

    private func synthesizeDecoyBoing() -> AVAudioPCMBuffer? {
        let duration = 0.24
        guard let (buffer, channel, count) = makeBuffer(duration: duration) else { return nil }
        var phase = 0.0
        for i in 0..<count {
            let t = Double(i) / Self.sampleRate
            let u = t / duration
            let base = 410.0 * pow(0.54, u)
            let wobble = sin(2.0 * .pi * 24.0 * t) * 52.0 * (1.0 - u * 0.65)
            phase += max(90.0, base + wobble) / Self.sampleRate
            let raw = Self.sampleWave(.triangle, phase: phase) * exp(-t / 0.14)
            let edge = Self.smoothEnvelope(index: i, count: count, attackSec: 0.004, releaseSec: 0.048)
            channel[i] = Float(raw * edge * 0.60)
        }
        return buffer
    }

    private func synthesizeCrownBell() -> AVAudioPCMBuffer? {
        let duration = 0.42
        guard let (buffer, channel, count) = makeBuffer(duration: duration) else { return nil }
        for i in 0..<count {
            let t = Double(i) / Self.sampleRate
            let f1 = sin(2.0 * .pi * 1046.50 * t) * exp(-t / 0.19) * 0.52
            let f2 = sin(2.0 * .pi * 2093.00 * t) * exp(-t / 0.12) * 0.28
            let f3 = sin(2.0 * .pi * 2637.02 * t) * exp(-t / 0.085) * 0.18
            let f4 = sin(2.0 * .pi * 3135.96 * t) * exp(-t / 0.055) * 0.10
            let edge = Self.smoothEnvelope(index: i, count: count, attackSec: 0.0025, releaseSec: 0.08)
            channel[i] = Float((f1 + f2 + f3 + f4) * edge * 0.78)
        }
        return buffer
    }

    private func synthesizeResonator(freq: Double) -> AVAudioPCMBuffer? {
        let duration = 0.34
        guard let (buffer, channel, count) = makeBuffer(duration: duration) else { return nil }
        for i in 0..<count {
            let t = Double(i) / Self.sampleRate
            let fundamental = sin(2.0 * .pi * freq * t) * exp(-t / 0.16) * 0.62
            let harmonic2 = sin(2.0 * .pi * freq * 2.0 * t) * exp(-t / 0.085) * 0.24
            let harmonic3 = sin(2.0 * .pi * freq * 3.0 * t) * exp(-t / 0.040) * 0.11
            let edge = Self.smoothEnvelope(index: i, count: count, attackSec: 0.004, releaseSec: 0.065)
            channel[i] = Float((fundamental + harmonic2 + harmonic3) * edge * 0.80)
        }
        return buffer
    }

    private func synthesizeChordSweep() -> AVAudioPCMBuffer? {
        let freqs: [Double] = [261.63, 329.63, 392.00, 493.88, 587.33, 783.99]
        let stagger = 0.036
        let noteTail = 0.30
        let duration = stagger * Double(freqs.count - 1) + noteTail
        guard let (buffer, channel, count) = makeBuffer(duration: duration) else { return nil }
        for i in 0..<count {
            let t = Double(i) / Self.sampleRate
            var sum = 0.0
            for (idx, freq) in freqs.enumerated() {
                let localT = t - Double(idx) * stagger
                guard localT >= 0 else { continue }
                let attack = min(1.0, localT / 0.008)
                let decay = exp(-localT / 0.145)
                let voice = sin(2.0 * .pi * freq * localT) * 0.75
                    + sin(2.0 * .pi * freq * 2.0 * localT) * 0.25 * exp(-localT / 0.07)
                sum += voice * attack * decay
            }
            let edge = Self.smoothEnvelope(index: i, count: count, attackSec: 0.004, releaseSec: 0.085)
            channel[i] = Float(max(-1.0, min(1.0, (sum / 3.2) * edge)))
        }
        return buffer
    }
}
