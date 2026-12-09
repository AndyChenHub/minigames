import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Echo Pulse View (Machined Harmonic Resonator Ring)

struct EchoPulseGameView: View {
    private enum Stage: Equatable {
        case watching
        case repeating
        case clearing
        case mistake
    }

    private struct PadSpec {
        let litColor: Color
        let glowColor: Color
        let restTop: Color
        let restBottom: Color
        let rimColor: Color
        let glyph: String
        let accessibilityLabel: String
        let hapticIntensity: CGFloat
    }

    private struct PulseRipple: Identifiable {
        let id: UInt64
        let createdAt: Double
        let color: Color
        let angleRadians: Double
    }

    @ObservedObject var session: BrainSessionViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @GestureState private var isTouchDown: Bool = false
    @State private var engine: EchoPulseEngine
    @State private var stage: Stage = .watching
    @State private var litPad: Int? = nil
    @State private var mistakePad: Int? = nil
    @State private var pressedPad: Int? = nil
    @State private var playbackStep: Int = -1
    @State private var ripples: [PulseRipple] = []
    @State private var nextRippleId: UInt64 = 0
    @State private var playbackTask: Task<Void, Never>?
    @State private var padGlowTask: Task<Void, Never>?
    @State private var ripplePruneTask: Task<Void, Never>?

    private var isMotionOff: Bool { ArcadeTheme.isUITestQuiesce || reduceMotion }
    private var canAcceptInput: Bool {
        session.phase == .playing && !session.isLocalEliminated && stage == .repeating
    }

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: EchoPulseEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    private static let fourPadSpecs: [PadSpec] = [
        PadSpec(
            litColor: Color(hex: 0xFACC15),
            glowColor: Color(hex: 0xFEF08A),
            restTop: Color(hex: 0x3A2F11),
            restBottom: Color(hex: 0x1E1809),
            rimColor: Color(hex: 0xFACC15).opacity(0.42),
            glyph: "circle.fill",
            accessibilityLabel: "Gold circle pad",
            hapticIntensity: 0.48
        ),
        PadSpec(
            litColor: Color(hex: 0x38BDF8),
            glowColor: Color(hex: 0xBAE6FD),
            restTop: Color(hex: 0x102E40),
            restBottom: Color(hex: 0x091A26),
            rimColor: Color(hex: 0x38BDF8).opacity(0.42),
            glyph: "triangle.fill",
            accessibilityLabel: "Sapphire triangle pad",
            hapticIntensity: 0.64
        ),
        PadSpec(
            litColor: Color(hex: 0x34D399),
            glowColor: Color(hex: 0xA7F3D0),
            restTop: Color(hex: 0x0E3529),
            restBottom: Color(hex: 0x081E17),
            rimColor: Color(hex: 0x34D399).opacity(0.42),
            glyph: "diamond.fill",
            accessibilityLabel: "Mint diamond pad",
            hapticIntensity: 0.80
        ),
        PadSpec(
            litColor: Color(hex: 0xFB7185),
            glowColor: Color(hex: 0xFECDD3),
            restTop: Color(hex: 0x3E1521),
            restBottom: Color(hex: 0x220B12),
            rimColor: Color(hex: 0xFB7185).opacity(0.42),
            glyph: "square.fill",
            accessibilityLabel: "Rose square pad",
            hapticIntensity: 0.94
        )
    ]

    private static let sixPadSpecs: [PadSpec] = [
        PadSpec(
            litColor: Color(hex: 0xFACC15),
            glowColor: Color(hex: 0xFEF08A),
            restTop: Color(hex: 0x3A2F11),
            restBottom: Color(hex: 0x1E1809),
            rimColor: Color(hex: 0xFACC15).opacity(0.42),
            glyph: "circle.fill",
            accessibilityLabel: "Gold circle pad",
            hapticIntensity: 0.45
        ),
        PadSpec(
            litColor: Color(hex: 0x38BDF8),
            glowColor: Color(hex: 0xBAE6FD),
            restTop: Color(hex: 0x102E40),
            restBottom: Color(hex: 0x091A26),
            rimColor: Color(hex: 0x38BDF8).opacity(0.42),
            glyph: "triangle.fill",
            accessibilityLabel: "Sapphire triangle pad",
            hapticIntensity: 0.55
        ),
        PadSpec(
            litColor: Color(hex: 0x34D399),
            glowColor: Color(hex: 0xA7F3D0),
            restTop: Color(hex: 0x0E3529),
            restBottom: Color(hex: 0x081E17),
            rimColor: Color(hex: 0x34D399).opacity(0.42),
            glyph: "diamond.fill",
            accessibilityLabel: "Mint diamond pad",
            hapticIntensity: 0.65
        ),
        PadSpec(
            litColor: Color(hex: 0xFB7185),
            glowColor: Color(hex: 0xFECDD3),
            restTop: Color(hex: 0x3E1521),
            restBottom: Color(hex: 0x220B12),
            rimColor: Color(hex: 0xFB7185).opacity(0.42),
            glyph: "square.fill",
            accessibilityLabel: "Rose square pad",
            hapticIntensity: 0.75
        ),
        PadSpec(
            litColor: Color(hex: 0xC084FC),
            glowColor: Color(hex: 0xE9D5FF),
            restTop: Color(hex: 0x2E1A42),
            restBottom: Color(hex: 0x190E25),
            rimColor: Color(hex: 0xC084FC).opacity(0.42),
            glyph: "hexagon.fill",
            accessibilityLabel: "Violet hexagon pad",
            hapticIntensity: 0.85
        ),
        PadSpec(
            litColor: Color(hex: 0xFB923C),
            glowColor: Color(hex: 0xFED7AA),
            restTop: Color(hex: 0x3D210E),
            restBottom: Color(hex: 0x221208),
            rimColor: Color(hex: 0xFB923C).opacity(0.42),
            glyph: "plus",
            accessibilityLabel: "Tangerine plus pad",
            hapticIntensity: 0.95
        )
    ]

    private var padSpecs: [PadSpec] {
        engine.padCount <= 4 ? Self.fourPadSpecs : Self.sixPadSpecs
    }

    private var activeVisualPad: Int? {
        if ArcadeTheme.isUITestQuiesce && session.phase != .finished {
            return 0
        }
        return mistakePad ?? litPad ?? pressedPad
    }

    private var startOffsetRadians: Double {
        // 4 pads sit in balanced quadrants (TL, TR, BR, BL); 6 pads center top/bottom vertices cleanly.
        engine.padCount <= 4 ? -.pi : (-.pi * 0.5 - .pi / 6.0)
    }

    private var sectorSpanRadians: Double {
        (Double.pi * 2.0) / Double(engine.padCount)
    }

    private var hubAccent: Color {
        switch stage {
        case .watching: return Color(hex: 0xFACC15)
        case .repeating: return Color(hex: 0x34D399)
        case .clearing: return Color(hex: 0xFDE047)
        case .mistake: return Color(hex: 0xFB7185)
        }
    }

    private var hubTitle: String {
        switch stage {
        case .watching: return "WATCH"
        case .repeating: return "REPEAT"
        case .clearing: return "CLEAR"
        case .mistake: return "REPLAY"
        }
    }

    private var hubSubreadout: String {
        let total = max(1, engine.sequence.count)
        switch stage {
        case .watching:
            let shown = playbackStep >= 0 ? min(playbackStep + 1, total) : 0
            return "\(shown) / \(total)"
        case .repeating:
            return "\(engine.inputIndex) / \(total)"
        case .clearing:
            return "\(total) / \(total)"
        case .mistake:
            return session.usesLives ? "SAME WAVE" : (engine.sequence.count > engine.startingLength ? "−1 NOTE" : "TRY AGAIN")
        }
    }

    private var hubRingProgress: Double {
        let total = Double(max(1, engine.sequence.count))
        switch stage {
        case .watching:
            return playbackStep >= 0 ? min(1.0, Double(playbackStep + 1) / total) : 0.0
        case .repeating:
            return min(1.0, Double(engine.inputIndex) / total)
        case .clearing:
            return 1.0
        case .mistake:
            return 1.0
        }
    }

    private var headerHint: String {
        switch stage {
        case .watching: return "Watch the melody carefully"
        case .repeating: return "Echo the \(engine.sequence.count)-note sequence"
        case .clearing: return "Resonance locked"
        case .mistake: return session.usesLives ? "Replaying sequence" : "Trimming & replaying"
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            // Compact status & sequence progress strip
            VStack(spacing: 7) {
                HStack(spacing: 8) {
                    Image(systemName: stage == .repeating ? "hand.tap.fill" : "waveform")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(hubAccent)
                    Text(headerHint)
                        .font(.system(size: 12.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(ArcadeTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                    Text("\(engine.padCount)-PAD")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(ArcadeTheme.sand)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }

                sequencePipRow
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.black.opacity(0.30), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(hubAccent.opacity(0.28), lineWidth: 1)
            )

            // Machined concentric annular resonator stage
            GeometryReader { geo in
                let diameter = max(220, min(geo.size.width - 8, geo.size.height - 8, 344))
                let outerR = diameter * 0.468
                let innerR = diameter * 0.196
                let midR = (innerR + outerR) * 0.5
                let hubDiameter = max(84, (innerR - 7) * 2)
                let padGap: CGFloat = engine.padCount <= 4 ? 10 : 8
                let cornerR: CGFloat = engine.padCount <= 4 ? 16 : 12
                let center = CGPoint(x: geo.size.width * 0.5, y: geo.size.height * 0.5)
                let pauseRipples = isMotionOff || scenePhase != .active || ripples.isEmpty || session.phase == .finished

                ZStack {
                    // Static machined recessed chassis grooves
                    resonatorChassis(outerR: outerR, innerR: innerR)
                        .frame(width: diameter, height: diameter)
                        .drawingGroup()
                        .allowsHitTesting(false)

                    // Soft radial bloom beneath the currently lit pad
                    if let active = activeVisualPad, padSpecs.indices.contains(active) {
                        let spec = padSpecs[active]
                        let angle = midAngle(for: active)
                        let bx = cos(angle) * Double(midR)
                        let by = sin(angle) * Double(midR)
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [spec.litColor.opacity(0.34), spec.litColor.opacity(0.08), .clear],
                                    center: .center,
                                    startRadius: 8,
                                    endRadius: outerR * 0.68
                                )
                            )
                            .frame(width: outerR * 1.36, height: outerR * 1.36)
                            .offset(x: CGFloat(bx), y: CGFloat(by))
                            .allowsHitTesting(false)
                    }

                    // Dual expanding radial acoustic ripple overlay (pauses automatically when ripples empty)
                    TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: pauseRipples)) { _ in
                        let now = ArcadeTheme.isUITestQuiesce ? 0.0 : MonotonicClock.nowSeconds()
                        Canvas { context, size in
                            let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                            for ripple in ripples {
                                let elapsed = now - ripple.createdAt
                                let duration = 0.56
                                guard elapsed >= 0.0 && elapsed < duration else { continue }
                                let p = elapsed / duration
                                let inv = 1.0 - p
                                let ease = 1.0 - inv * inv * inv

                                // Outer concentric acoustic wave around the chassis
                                let r1 = innerR + (outerR * 1.12 - innerR) * CGFloat(ease)
                                let rect1 = CGRect(x: c.x - r1, y: c.y - r1, width: r1 * 2, height: r1 * 2)
                                context.stroke(
                                    Path(ellipseIn: rect1),
                                    with: .color(ripple.color.opacity(inv * inv * 0.55)),
                                    lineWidth: CGFloat(1.2 + inv * 2.6)
                                )

                                // Secondary harmonic ripple radiating from the struck pad centroid
                                let ox = c.x + CGFloat(cos(ripple.angleRadians)) * midR
                                let oy = c.y + CGFloat(sin(ripple.angleRadians)) * midR
                                let r2 = 14 + outerR * 0.42 * CGFloat(ease)
                                let rect2 = CGRect(x: ox - r2, y: oy - r2, width: r2 * 2, height: r2 * 2)
                                context.stroke(
                                    Path(ellipseIn: rect2),
                                    with: .color(Color.white.opacity(inv * inv * 0.44)),
                                    lineWidth: CGFloat(1.0 + inv * 1.8)
                                )
                            }
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .allowsHitTesting(false)

                    // Annular arc-sector pads
                    ForEach(0..<engine.padCount, id: \.self) { index in
                        let spec = padSpecs[index]
                        let isLit = (activeVisualPad == index)
                        let isMistakeFlash = (mistakePad == index)
                        let isDown = (pressedPad == index)
                        let startA = startOffsetRadians + Double(index) * sectorSpanRadians
                        let endA = startA + sectorSpanRadians
                        let midA = (startA + endA) * 0.5
                        let shape = AnnularArcPadShape(
                            innerRadius: innerR,
                            outerRadius: outerR,
                            startAngle: startA,
                            endAngle: endA,
                            gapWidth: padGap,
                            cornerRadius: cornerR
                        )

                        ZStack {
                            shape
                                .fill(
                                    LinearGradient(
                                        colors: isLit
                                            ? [spec.glowColor, spec.litColor]
                                            : [spec.restTop, spec.restBottom],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .overlay(
                                    shape.strokeBorder(
                                        isMistakeFlash
                                            ? Color.white
                                            : (isLit ? Color.white.opacity(0.92) : spec.rimColor),
                                        lineWidth: isLit ? 2.2 : 1.15
                                    )
                                )
                                .shadow(
                                    color: isLit ? spec.litColor.opacity(0.50) : Color.black.opacity(0.42),
                                    radius: isLit ? 12 : 6,
                                    y: isLit ? 2 : 4
                                )
                                .scaleEffect(isDown && !isMotionOff ? 0.975 : (isLit && !isMotionOff ? 1.015 : 1.0))

                            Image(systemName: spec.glyph)
                                .font(.system(size: engine.padCount <= 4 ? 26 : 21, weight: .black))
                                .foregroundStyle(isLit ? ArcadeTheme.stageInk : spec.litColor.opacity(0.86))
                                .shadow(
                                    color: isLit ? Color.white.opacity(0.35) : Color.black.opacity(0.45),
                                    radius: 3,
                                    y: 1
                                )
                                .scaleEffect(isLit && !isMotionOff ? 1.16 : 1.0)
                                .offset(
                                    x: CGFloat(cos(midA)) * midR,
                                    y: CGFloat(sin(midA)) * midR
                                )
                        }
                        .frame(width: diameter, height: diameter)
                        .animation(isMotionOff ? nil : .easeOut(duration: 0.11), value: isLit)
                        .allowsHitTesting(false)
                    }

                    // Center hub + directional indicator spoke pointing to active pad
                    centerHubView(diameter: hubDiameter, innerR: innerR)
                        .allowsHitTesting(false)

                    // Invisible VoiceOver button overlays aligned to each pad centroid
                    ForEach(0..<engine.padCount, id: \.self) { index in
                        let spec = padSpecs[index]
                        let angle = midAngle(for: index)
                        Color.clear
                            .frame(width: 74, height: 74)
                            .position(
                                x: center.x + CGFloat(cos(angle)) * midR,
                                y: center.y + CGFloat(sin(angle)) * midR
                            )
                            .allowsHitTesting(false)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(spec.accessibilityLabel)
                            .accessibilityHint("Echo this resonator note")
                            .accessibilityAddTraits(.isButton)
                            .accessibilityIdentifier("echoPulse.pad.\(index)")
                            .accessibilityAction {
                                handlePadTap(index)
                            }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .updating($isTouchDown) { _, state, _ in
                            state = true
                        }
                        .onChanged { value in
                            guard canAcceptInput, pressedPad == nil else { return }
                            if let hit = padIndex(
                                at: value.location,
                                center: center,
                                innerRadius: innerR - 6,
                                outerRadius: outerR + 14
                            ) {
                                pressedPad = hit
                                handlePadTap(hit)
                            }
                        }
                        .onEnded { _ in
                            pressedPad = nil
                        }
                )
                .brainShake(trigger: session.shakeTrigger, disabled: isMotionOff)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brain.stage")

            // Bottom telemetry footer matching Brain Gym layout contract
            HStack {
                Text("WAVE #\(engine.waveNumber)")
                    .monospacedDigit()
                Spacer()
                Text("PEAK: \(engine.peakLength) NOTES")
                    .monospacedDigit()
            }
            .font(.system(size: 11, weight: .black, design: .monospaced))
            .foregroundStyle(ArcadeTheme.textSecondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            )
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain.controls")
        }
        .onChange(of: isTouchDown) { _, active in
            if !active {
                pressedPad = nil
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active {
                pressedPad = nil
                if session.mode == .solo && (stage == .watching || stage == .clearing || stage == .mistake) {
                    cancelPlaybackTasks()
                    litPad = nil
                    mistakePad = nil
                }
            } else if session.mode == .solo
                && session.phase == .playing
                && !session.isLocalEliminated
                && !ArcadeTheme.isUITestQuiesce
                && playbackTask == nil {
                switch stage {
                case .watching:
                    startPlayback(initialDelayNs: 280_000_000)
                case .clearing:
                    if engine.isWaveComplete {
                        engine.advanceToNextWave()
                    }
                    startPlayback(initialDelayNs: 240_000_000)
                case .mistake:
                    engine.prepareReplayAfterMistake(usesLives: session.usesLives)
                    startPlayback(initialDelayNs: 240_000_000)
                case .repeating:
                    break
                }
            }
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            resetEngine()
        }
        .onChange(of: session.phase) { _, newPhase in
            if newPhase == .playing && !session.isLocalEliminated {
                startPlayback(initialDelayNs: 240_000_000)
            } else {
                pressedPad = nil
                cancelPlaybackTasks()
            }
        }
        .onChange(of: session.isLocalEliminated) { _, eliminated in
            if eliminated {
                pressedPad = nil
                cancelPlaybackTasks()
            }
        }
        .onAppear {
            if session.phase == .playing && !session.isLocalEliminated {
                startPlayback(initialDelayNs: 240_000_000)
            }
        }
        .onDisappear {
            pressedPad = nil
            cancelPlaybackTasks()
            ripplePruneTask?.cancel()
            ripplePruneTask = nil
        }
    }

    @ViewBuilder
    private var sequencePipRow: some View {
        let count = engine.sequence.count
        if count <= 14 {
            HStack(spacing: 5) {
                ForEach(0..<count, id: \.self) { idx in
                    let fill: Color = {
                        switch stage {
                        case .watching:
                            if idx == playbackStep { return Color(hex: 0xFACC15) }
                            return idx < playbackStep ? Color(hex: 0xFACC15).opacity(0.42) : Color.white.opacity(0.18)
                        case .repeating:
                            if idx < engine.inputIndex { return Color(hex: 0x34D399) }
                            return idx == engine.inputIndex ? Color.white.opacity(0.68) : Color.white.opacity(0.18)
                        case .clearing:
                            return Color(hex: 0xFDE047)
                        case .mistake:
                            return idx == engine.inputIndex ? Color(hex: 0xFB7185) : Color.white.opacity(0.20)
                        }
                    }()
                    let isHighlighted = (stage == .watching && idx == playbackStep)
                        || (stage == .repeating && idx == engine.inputIndex)
                    Capsule()
                        .fill(fill)
                        .frame(width: isHighlighted ? 14 : 8, height: 6)
                }
            }
            .animation(isMotionOff ? nil : .spring(response: 0.22, dampingFraction: 0.78), value: playbackStep)
            .animation(isMotionOff ? nil : .spring(response: 0.22, dampingFraction: 0.78), value: engine.inputIndex)
            .accessibilityHidden(true)
        } else {
            Text("NOTE \(hubSubreadout)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(hubAccent)
                .accessibilityHidden(true)
        }
    }

    private func resonatorChassis(outerR: CGFloat, innerR: CGFloat) -> some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)

            // Recessed circular housing dish
            let dishR = outerR + 8
            let dishRect = CGRect(x: c.x - dishR, y: c.y - dishR, width: dishR * 2, height: dishR * 2)
            context.fill(
                Path(ellipseIn: dishRect),
                with: .radialGradient(
                    Gradient(colors: [Color(hex: 0x0B0C11).opacity(0.92), Color(hex: 0x161410).opacity(0.76)]),
                    center: c,
                    startRadius: innerR * 0.5,
                    endRadius: dishR
                )
            )
            context.stroke(
                Path(ellipseIn: dishRect),
                with: .color(Color(hex: 0xFACC15).opacity(0.18)),
                lineWidth: 1.2
            )

            // Fine concentric machined track hairlines (strictly concentric rings, zero radial wedges)
            for factor in [1.02, 0.74, 0.44] as [CGFloat] {
                let r = innerR + (outerR - innerR) * factor
                let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
                context.stroke(
                    Path(ellipseIn: rect),
                    with: .color(Color.white.opacity(factor == 1.02 ? 0.12 : 0.06)),
                    lineWidth: 1.0
                )
            }
        }
    }

    private func centerHubView(diameter: CGFloat, innerR: CGFloat) -> some View {
        let spokeColor: Color = {
            if let active = activeVisualPad, padSpecs.indices.contains(active) {
                return padSpecs[active].litColor
            }
            return hubAccent
        }()

        return ZStack {
            // Directional pointer spoke toward the currently illuminated pad
            if let active = activeVisualPad {
                let angle = midAngle(for: active)
                let hubR = diameter * 0.5
                Canvas { context, size in
                    let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                    let p0 = CGPoint(x: c.x + CGFloat(cos(angle)) * (hubR - 1), y: c.y + CGFloat(sin(angle)) * (hubR - 1))
                    let p1 = CGPoint(x: c.x + CGFloat(cos(angle)) * (innerR + 2), y: c.y + CGFloat(sin(angle)) * (innerR + 2))
                    var spoke = Path()
                    spoke.move(to: p0)
                    spoke.addLine(to: p1)
                    context.stroke(spoke, with: .color(spokeColor.opacity(0.95)), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
                    let tipR: CGFloat = 3.6
                    context.fill(
                        Path(ellipseIn: CGRect(x: p1.x - tipR, y: p1.y - tipR, width: tipR * 2, height: tipR * 2)),
                        with: .color(.white)
                    )
                }
                .frame(width: (innerR + 8) * 2, height: (innerR + 8) * 2)
            }

            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(hex: 0x1A1C24), Color(hex: 0x0C0D12)],
                        center: UnitPoint(x: 0.38, y: 0.30),
                        startRadius: 4,
                        endRadius: diameter * 0.62
                    )
                )
                .frame(width: diameter, height: diameter)
                .shadow(color: Color.black.opacity(0.55), radius: 10, y: 4)

            Circle()
                .stroke(Color.white.opacity(0.11), lineWidth: 3.5)
                .frame(width: diameter - 8, height: diameter - 8)

            Circle()
                .trim(from: 0, to: CGFloat(hubRingProgress))
                .stroke(hubAccent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: diameter - 8, height: diameter - 8)
                .animation(isMotionOff ? nil : .easeOut(duration: 0.16), value: hubRingProgress)

            VStack(spacing: 2) {
                Text(hubTitle)
                    .font(.system(size: 14, weight: .black))
                    .fontWidth(.condensed)
                    .tracking(0.8)
                    .foregroundStyle(hubAccent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Text(hubSubreadout)
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.textPrimary.opacity(0.92))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 10)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(hubTitle), \(hubSubreadout)")
    }

    private func midAngle(for pad: Int) -> Double {
        startOffsetRadians + (Double(pad) + 0.5) * sectorSpanRadians
    }

    private func padIndex(
        at point: CGPoint,
        center: CGPoint,
        innerRadius: CGFloat,
        outerRadius: CGFloat
    ) -> Int? {
        let dx = Double(point.x - center.x)
        let dy = Double(point.y - center.y)
        let dist = CGFloat(hypot(dx, dy))
        guard dist >= innerRadius && dist <= outerRadius else { return nil }
        var rel = atan2(dy, dx) - startOffsetRadians
        let twoPi = Double.pi * 2.0
        rel = rel.truncatingRemainder(dividingBy: twoPi)
        if rel < 0 { rel += twoPi }
        let idx = Int(floor(rel / sectorSpanRadians))
        guard idx >= 0 && idx < engine.padCount else { return nil }
        return idx
    }

    private func triggerPadHaptic(intensity: CGFloat) {
        #if canImport(UIKit)
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.impactOccurred(intensity: intensity)
        #endif
    }

    private func spawnRipple(for pad: Int) {
        guard !isMotionOff, padSpecs.indices.contains(pad) else { return }
        let now = MonotonicClock.nowSeconds()
        nextRippleId &+= 1
        ripples.append(
            PulseRipple(
                id: nextRippleId,
                createdAt: now,
                color: padSpecs[pad].litColor,
                angleRadians: midAngle(for: pad)
            )
        )
        ripples.removeAll { now - $0.createdAt >= 0.60 }
        ripplePruneTask?.cancel()
        ripplePruneTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 620_000_000)
            guard !Task.isCancelled else { return }
            let cutoff = MonotonicClock.nowSeconds()
            ripples.removeAll { cutoff - $0.createdAt >= 0.58 }
        }
    }

    private func resetEngine() {
        cancelPlaybackTasks()
        ripplePruneTask?.cancel()
        ripplePruneTask = nil
        engine = EchoPulseEngine(seed: session.seed, difficulty: session.config.difficulty)
        stage = .watching
        litPad = nil
        mistakePad = nil
        pressedPad = nil
        playbackStep = -1
        ripples.removeAll()
        if session.phase == .playing && !session.isLocalEliminated {
            startPlayback(initialDelayNs: 240_000_000)
        }
    }

    private func cancelPlaybackTasks() {
        playbackTask?.cancel()
        playbackTask = nil
        padGlowTask?.cancel()
        padGlowTask = nil
    }

    private func startPlayback(initialDelayNs: UInt64) {
        cancelPlaybackTasks()
        stage = .watching
        litPad = nil
        mistakePad = nil
        playbackStep = -1
        guard !ArcadeTheme.isUITestQuiesce,
              session.phase == .playing,
              !session.isLocalEliminated else { return }

        let notes = engine.sequence
        let cadence = engine.currentCadence
        let count = engine.padCount
        let litNs = UInt64(cadence.litSeconds * 1_000_000_000.0)
        let gapNs = UInt64(cadence.gapSeconds * 1_000_000_000.0)

        playbackTask = Task { @MainActor in
            if initialDelayNs > 0 {
                try? await Task.sleep(nanoseconds: initialDelayNs)
                guard !Task.isCancelled, session.phase == .playing, !session.isLocalEliminated else { return }
            }
            for (idx, pad) in notes.enumerated() {
                playbackStep = idx
                litPad = pad
                let toneIdx = EchoPulseEngine.resonatorToneIndex(forPad: pad, padCount: count)
                ArcadeFeedback.shared.playResonatorTone(index: toneIdx)
                spawnRipple(for: pad)
                try? await Task.sleep(nanoseconds: litNs)
                guard !Task.isCancelled, session.phase == .playing, !session.isLocalEliminated else { return }
                litPad = nil
                let pauseNs = idx + 1 < notes.count ? gapNs : 90_000_000
                try? await Task.sleep(nanoseconds: pauseNs)
                guard !Task.isCancelled, session.phase == .playing, !session.isLocalEliminated else { return }
            }
            playbackStep = -1
            stage = .repeating
            playbackTask = nil
        }
    }

    private func handlePadTap(_ pad: Int) {
        guard canAcceptInput else { return }
        let result = engine.tap(pad: pad)
        let toneIdx = EchoPulseEngine.resonatorToneIndex(forPad: pad, padCount: engine.padCount)

        switch result {
        case .ignored:
            break

        case .correct:
            litPad = pad
            ArcadeFeedback.shared.playResonatorTone(index: toneIdx)
            if padSpecs.indices.contains(pad) {
                triggerPadHaptic(intensity: padSpecs[pad].hapticIntensity)
            }
            spawnRipple(for: pad)
            session.recordCorrect(points: 15, playSound: false)
            padGlowTask?.cancel()
            padGlowTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 190_000_000)
                guard !Task.isCancelled else { return }
                if litPad == pad {
                    litPad = nil
                }
            }

        case .waveCleared(let completedWave, let completedLength, _):
            cancelPlaybackTasks()
            stage = .clearing
            litPad = pad
            if padSpecs.indices.contains(pad) {
                triggerPadHaptic(intensity: padSpecs[pad].hapticIntensity)
            }
            spawnRipple(for: pad)
            ArcadeFeedback.shared.playChordSweep()
            let bonus = 20 + completedLength * 15
            session.recordCorrect(
                points: bonus,
                roundCompleted: true,
                feedbackText: "WAVE \(completedWave) CLEAR! +\(bonus)",
                playSound: false
            )
            guard !ArcadeTheme.isUITestQuiesce, !session.isLocalEliminated else { return }
            let totalPads = engine.padCount
            let stepNs = UInt64((0.48 / Double(max(1, totalPads))) * 1_000_000_000.0)
            playbackTask = Task { @MainActor in
                if !isMotionOff {
                    for offset in 0..<totalPads {
                        let sweepPad = (pad + offset) % totalPads
                        litPad = sweepPad
                        try? await Task.sleep(nanoseconds: stepNs)
                        guard !Task.isCancelled, session.phase == .playing, !session.isLocalEliminated else { return }
                    }
                } else {
                    try? await Task.sleep(nanoseconds: 480_000_000)
                    guard !Task.isCancelled, session.phase == .playing, !session.isLocalEliminated else { return }
                }
                litPad = nil
                engine.advanceToNextWave()
                startPlayback(initialDelayNs: 180_000_000)
            }

        case .wrong(let expectedPad, _):
            cancelPlaybackTasks()
            stage = .mistake
            litPad = nil
            session.recordWrong(feedbackText: "REPLAY")
            guard !ArcadeTheme.isUITestQuiesce,
                  !session.isLocalEliminated,
                  session.phase == .playing else { return }
            let usesLives = session.usesLives
            playbackTask = Task { @MainActor in
                for flash in 0..<2 {
                    mistakePad = expectedPad
                    spawnRipple(for: expectedPad)
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    guard !Task.isCancelled, session.phase == .playing, !session.isLocalEliminated else { return }
                    mistakePad = nil
                    try? await Task.sleep(nanoseconds: flash == 0 ? 100_000_000 : 150_000_000)
                    guard !Task.isCancelled, session.phase == .playing, !session.isLocalEliminated else { return }
                }
                engine.prepareReplayAfterMistake(usesLives: usesLives)
                startPlayback(initialDelayNs: 180_000_000)
            }
        }
    }
}

/// Smoothly filleted annular arc-sector shape with uniform parallel pixel gaps between pads.
private struct AnnularArcPadShape: InsettableShape {
    let innerRadius: CGFloat
    let outerRadius: CGFloat
    let startAngle: Double
    let endAngle: Double
    let gapWidth: CGFloat
    let cornerRadius: CGFloat
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> AnnularArcPadShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let cx = rect.midX
        let cy = rect.midY
        let rIn = max(4, innerRadius + insetAmount)
        let rOut = max(rIn + 6, outerRadius - insetAmount)
        let halfGap = Double(gapWidth * 0.5 + insetAmount)

        let inPad = halfGap / Double(rIn)
        let outPad = halfGap / Double(rOut)
        let aInStart = startAngle + inPad
        let aInEnd = max(aInStart + 0.04, endAngle - inPad)
        let aOutStart = startAngle + outPad
        let aOutEnd = max(aOutStart + 0.04, endAngle - outPad)

        let maxRadialCorner = (rOut - rIn) * 0.34
        let maxInnerArcCorner = CGFloat(aInEnd - aInStart) * rIn * 0.28
        let cr = max(2, min(cornerRadius, maxRadialCorner, maxInnerArcCorner))
        let outCornerAngle = Double(cr / rOut)
        let inCornerAngle = Double(cr / rIn)

        func pt(_ r: CGFloat, _ a: Double) -> CGPoint {
            CGPoint(x: cx + CGFloat(cos(a)) * r, y: cy + CGFloat(sin(a)) * r)
        }

        var path = Path()
        path.move(to: pt(rOut - cr, aOutStart))
        path.addQuadCurve(to: pt(rOut, aOutStart + outCornerAngle), control: pt(rOut, aOutStart))
        path.addArc(
            center: CGPoint(x: cx, y: cy),
            radius: rOut,
            startAngle: .radians(aOutStart + outCornerAngle),
            endAngle: .radians(aOutEnd - outCornerAngle),
            clockwise: false
        )
        path.addQuadCurve(to: pt(rOut - cr, aOutEnd), control: pt(rOut, aOutEnd))
        path.addLine(to: pt(rIn + cr, aInEnd))
        path.addQuadCurve(to: pt(rIn, aInEnd - inCornerAngle), control: pt(rIn, aInEnd))
        path.addArc(
            center: CGPoint(x: cx, y: cy),
            radius: rIn,
            startAngle: .radians(aInEnd - inCornerAngle),
            endAngle: .radians(aInStart + inCornerAngle),
            clockwise: true
        )
        path.addQuadCurve(to: pt(rIn + cr, aInStart), control: pt(rIn, aInStart))
        path.closeSubpath()
        return path
    }
}
