import SwiftUI

// MARK: - 0ms Touch-Down Accessible Button

/// Fires `onTouchDown` immediately on frame 0 (`DragGesture(minimumDistance: 0)`)
/// while remaining a native accessibility button for VoiceOver and XCUITest `.tap()`.
/// Mirrors active gesture tracking with `@GestureState` so system gesture cancellations
/// (Control Center, Notification Center, alerts) never leave a button stuck pressed.
struct BrainTouchButton<Label: View>: View {
    let accessibilityLabel: String
    let accessibilityId: String
    let isEnabled: Bool
    let onTouchDown: () -> Void
    @ViewBuilder let label: (_ isPressed: Bool) -> Label

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var isGestureDown = false
    @State private var isPressed = false

    init(
        accessibilityLabel: String,
        accessibilityId: String,
        isEnabled: Bool = true,
        onTouchDown: @escaping () -> Void,
        @ViewBuilder label: @escaping (_ isPressed: Bool) -> Label
    ) {
        self.accessibilityLabel = accessibilityLabel
        self.accessibilityId = accessibilityId
        self.isEnabled = isEnabled
        self.onTouchDown = onTouchDown
        self.label = label
    }

    var body: some View {
        let isMotionOff = ArcadeTheme.isUITestQuiesce || reduceMotion
        label(isPressed)
            .scaleEffect((isPressed && !isMotionOff) ? 0.965 : 1.0)
            .opacity(isEnabled ? 1.0 : 0.45)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isGestureDown) { _, state, _ in
                        state = true
                    }
                    .onChanged { _ in
                        guard isEnabled, !isPressed else { return }
                        isPressed = true
                        onTouchDown()
                    }
                    .onEnded { _ in
                        isPressed = false
                    }
            )
            .onChange(of: isGestureDown) { _, down in
                if !down && isPressed {
                    isPressed = false
                }
            }
            .onChange(of: isEnabled) { _, enabled in
                if !enabled && isPressed {
                    isPressed = false
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                if isEnabled {
                    onTouchDown()
                }
            }
            .accessibilityIdentifier(accessibilityId)
    }
}

// MARK: - Shake Feedback Effect

struct BrainShakeEffect: GeometryEffect {
    var amount: CGFloat = 7
    var shakesPerUnit: CGFloat = 3
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(
            CGAffineTransform(
                translationX: amount * sin(animatableData * .pi * shakesPerUnit),
                y: 0
            )
        )
    }
}

extension View {
    func brainShake(trigger: Int, disabled: Bool) -> some View {
        self
            .modifier(BrainShakeEffect(animatableData: disabled ? 0 : CGFloat(trigger)))
            .animation(disabled ? nil : .easeOut(duration: 0.34), value: trigger)
    }
}

// MARK: - Shared Non-Overlapping Top HUD

struct BrainTopHUD: View {
    @ObservedObject var session: BrainSessionViewModel
    let isLightTheme: Bool
    let accentColor: Color
    let onRequestExit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var textColor: Color {
        isLightTheme ? ArcadeTheme.paperInk : ArcadeTheme.textPrimary
    }

    private var pillBackground: Color {
        isLightTheme ? Color.white.opacity(0.86) : Color.black.opacity(0.30)
    }

    private var pillBorder: Color {
        isLightTheme ? Color.black.opacity(0.12) : Color.white.opacity(0.16)
    }

    var body: some View {
        let secs = max(0, Int(ceil(session.remainingSeconds)))
        let isUrgent = secs <= 10 && session.phase == .playing
        let formattedSkill = session.definition.skillTag.capitalized
        let isMotionOff = ArcadeTheme.isUITestQuiesce || reduceMotion

        HStack(spacing: 6) {
            Button(action: onRequestExit) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(textColor)
                    .frame(width: 34, height: 34)
                    .background(pillBackground, in: Circle())
                    .overlay(Circle().strokeBorder(pillBorder, lineWidth: 1.1))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Exit game")
            .accessibilityIdentifier("brain.exitButton")
            .layoutPriority(2)

            VStack(alignment: .leading, spacing: 1) {
                Text(session.definition.shortTitle)
                    .font(
                        isLightTheme
                            ? .system(size: 14.5, weight: .bold, design: .serif)
                            : .system(size: 15, weight: .black)
                    )
                    .fontWidth(isLightTheme ? .standard : .condensed)
                    .foregroundStyle(textColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Text(session.config.difficulty >= 2 ? "\(formattedSkill), Hard" : formattedSkill)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isLightTheme ? Color(hex: session.definition.secondaryHex) : accentColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain.titleBadge")

            Spacer(minLength: 4)

            HStack(spacing: 5) {
                if session.streakMultiplier > 1 {
                    Text("\(session.streakMultiplier)×")
                        .font(.system(size: 11, weight: .black))
                        .monospacedDigit()
                        .foregroundStyle(ArcadeTheme.inkOnGold)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(ArcadeTheme.gold, in: Capsule())
                }
                Text("\(session.localScore)")
                    .font(.system(size: 14.5, weight: .heavy))
                    .monospacedDigit()
                    .contentTransition(isMotionOff ? .identity : .numericText(value: Double(session.localScore)))
                    .animation(isMotionOff ? nil : .easeOut(duration: 0.16), value: session.localScore)
                    .foregroundStyle(textColor)
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(pillBackground, in: Capsule())
            .overlay(Capsule().strokeBorder(pillBorder, lineWidth: 1.1))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain.scoreBadge")
            .layoutPriority(1)

            if session.mode == .solo {
                let menuDurationSecs = Int((session.config.durationSeconds > 0 ? session.config.durationSeconds : 60.0).rounded())
                let menuLivesCount = session.config.livesCount ?? max(1, session.maxLives > 0 ? session.maxLives : 3)
                let menuLivesText = menuLivesCount == 1 ? "1 Life (No Timer)" : "\(menuLivesCount) Lives (No Timer)"
                Menu {
                    Button {
                        guard session.usesLives else { return }
                        ArcadeFeedback.shared.playButtonTap()
                        session.switchSoloMode(useLives: false)
                    } label: {
                        Label("\(menuDurationSecs)s Timer", systemImage: session.usesLives ? "timer" : "checkmark")
                    }
                    Button {
                        guard !session.usesLives else { return }
                        ArcadeFeedback.shared.playButtonTap()
                        session.switchSoloMode(useLives: true)
                    } label: {
                        Label(menuLivesText, systemImage: session.usesLives ? "checkmark" : "heart.fill")
                    }
                } label: {
                    ruleStatusPill(secs: secs, isUrgent: isUrgent, showModeChevron: true)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    session.usesLives
                        ? "\(session.remainingLives) of \(session.maxLives) lives remaining"
                        : "\(secs) seconds remaining"
                )
                .accessibilityHint("Switch between timed mode and lives mode")
                .accessibilityIdentifier(session.usesLives ? "brain.livesBadge" : "brain.timerBadge")
                .layoutPriority(2)
            } else {
                ruleStatusPill(secs: secs, isUrgent: isUrgent, showModeChevron: false)
                    .accessibilityElement(children: session.usesLives ? .ignore : .combine)
                    .accessibilityLabel(
                        session.usesLives
                            ? "\(session.remainingLives) of \(session.maxLives) lives remaining"
                            : "\(secs)s"
                    )
                    .accessibilityIdentifier(session.usesLives ? "brain.livesBadge" : "brain.timerBadge")
                    .layoutPriority(2)
            }
        }
    }

    @ViewBuilder
    private func ruleStatusPill(secs: Int, isUrgent: Bool, showModeChevron: Bool) -> some View {
        let isMotionOff = ArcadeTheme.isUITestQuiesce || reduceMotion
        if session.usesLives {
            let isLastLife = session.remainingLives <= 1 && session.phase == .playing
            let heartColor = isLightTheme ? ArcadeTheme.stampRed : Color(red: 0.96, green: 0.30, blue: 0.35)
            let heartSize: CGFloat = session.maxLives >= 5 ? 10.5 : 12.5
            HStack(spacing: session.maxLives >= 5 ? 2 : 3) {
                ForEach(Array(0..<session.maxLives), id: \.self) { idx in
                    let isAlive = idx < session.remainingLives
                    Image(systemName: isAlive ? "heart.fill" : "heart")
                        .font(.system(size: heartSize, weight: .black))
                        .foregroundStyle(isAlive ? heartColor : textColor.opacity(0.28))
                        .scaleEffect(isAlive ? 1.0 : 0.82)
                }
                if showModeChevron {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(textColor.opacity(0.56))
                        .padding(.leading, 1)
                        .accessibilityHidden(true)
                }
            }
            .animation(isMotionOff ? nil : .spring(response: 0.24, dampingFraction: 0.58), value: session.remainingLives)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                isLastLife
                    ? ArcadeTheme.stampRed.opacity(isLightTheme ? 0.14 : 0.30)
                    : pillBackground,
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(
                    isLastLife ? ArcadeTheme.stampRed.opacity(0.75) : pillBorder,
                    lineWidth: isLastLife ? 1.4 : 1.0
                )
            )
        } else {
            HStack(spacing: 3.5) {
                Image(systemName: "timer")
                    .font(.system(size: 11, weight: .bold))
                Text("\(secs)s")
                    .font(.system(size: 13.5, weight: .black))
                    .monospacedDigit()
                    .lineLimit(1)
                if showModeChevron {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle((isUrgent ? Color.white : textColor).opacity(0.62))
                        .padding(.leading, 1)
                        .accessibilityHidden(true)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(isUrgent ? .white : textColor)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(isUrgent ? Color(hex: 0xDC2626).opacity(0.92) : pillBackground, in: Capsule())
            .overlay(Capsule().strokeBorder(isUrgent ? Color.white.opacity(0.55) : pillBorder, lineWidth: 1.0))
        }
    }
}

// MARK: - Live Joined-Players-Only P2P Race Strip

struct BrainMultiplayerStrip: View {
    @ObservedObject var session: BrainSessionViewModel
    let isLightTheme: Bool
    let accentColor: Color

    var body: some View {
        let topScore = max(100, session.standings.map(\.score).max() ?? 100)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(session.standings) { player in
                    let isMe = player.playerId == session.localPlayerId
                    let frac = min(1.0, Double(player.score) / Double(topScore))
                    HStack(spacing: 6) {
                        Image(uiImage: CharacterPortraitCache.portrait(for: player.character))
                            .resizable()
                            .scaledToFit()
                            .frame(width: 22, height: 22)
                            .background(player.character.primaryColor.opacity(0.25), in: Circle())
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(isMe ? "You" : player.displayName)
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(isLightTheme ? ArcadeTheme.paperInk : ArcadeTheme.textPrimary)
                                    .lineLimit(1)
                                Text("\(player.score)")
                                    .font(.system(size: 11, weight: .black))
                                    .monospacedDigit()
                                    .foregroundStyle(isLightTheme ? Color(hex: session.definition.secondaryHex) : accentColor)
                                if session.usesLives {
                                    let left = max(0, session.maxLives - player.wrongCount)
                                    if left > 0 {
                                        HStack(spacing: 1.5) {
                                            Image(systemName: "heart.fill")
                                                .font(.system(size: 9.5, weight: .bold))
                                                .accessibilityHidden(true)
                                            Text("\(left)")
                                                .font(.system(size: 11, weight: .bold))
                                                .monospacedDigit()
                                        }
                                        .foregroundStyle(isLightTheme ? ArcadeTheme.stampRed : Color(red: 0.96, green: 0.32, blue: 0.36))
                                    } else {
                                        Text("OUT")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(isLightTheme ? ArcadeTheme.paperMuted : ArcadeTheme.textTertiary)
                                    }
                                }
                            }
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(isLightTheme ? Color.black.opacity(0.10) : Color.white.opacity(0.15))
                                    .frame(width: 64, height: 4)
                                Capsule()
                                    .fill(isMe ? accentColor : player.character.primaryColor)
                                    .frame(width: max(6, CGFloat(frac) * 64), height: 4)
                            }
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        isLightTheme ? Color.white.opacity(isMe ? 0.92 : 0.68) : Color.white.opacity(isMe ? 0.16 : 0.08),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule().strokeBorder(isMe ? accentColor : Color.clear, lineWidth: 1.2)
                    )
                }
            }
        }
    }
}

// MARK: - Fixed-Height Feedback Line (prevents layout jitter)

struct BrainFeedbackStrip: View {
    let feedback: BrainFeedbackBanner?
    let isLightTheme: Bool

    var body: some View {
        ZStack {
            if let feedback {
                let (text, bg, fg): (String, Color, Color) = {
                    switch feedback {
                    case .correct(let t):
                        return (t, Color(red: 0.10, green: 0.66, blue: 0.34), .white)
                    case .wrong(let t):
                        return (t, ArcadeTheme.stampRed, .white)
                    case .info(let t):
                        return (
                            t,
                            isLightTheme ? Color.black.opacity(0.09) : Color.white.opacity(0.16),
                            isLightTheme ? ArcadeTheme.paperInk : ArcadeTheme.textPrimary
                        )
                    }
                }()
                Text(text)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(fg)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(bg, in: Capsule())
            }
        }
        .frame(height: 24)
        .allowsHitTesting(false)
    }
}

// MARK: - Non-Interactive Swipe Hint Bar (Lost in Migration & Ebb & Flow)

struct BrainSwipeHintBar: View {
    let accentColor: Color
    let activeDirection: CardinalDirection?
    let lastWasCorrect: Bool

    var body: some View {
        HStack(spacing: 12) {
            directionGlyph(.left)
            directionGlyph(.up)
            Text("SWIPE ANYWHERE")
                .font(.system(size: 11, weight: .bold))
                .tracking(0.9)
                .foregroundStyle(ArcadeTheme.textPrimary.opacity(0.90))
                .lineLimit(1)
                .minimumScaleFactor(0.82)
            directionGlyph(.down)
            directionGlyph(.right)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.28), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(borderColor, lineWidth: 1.2)
        )
        .allowsHitTesting(false)
    }

    private var borderColor: Color {
        if activeDirection != nil {
            return lastWasCorrect ? Color(hex: 0x34D399).opacity(0.90) : Color(hex: 0xFB7185).opacity(0.90)
        }
        return accentColor.opacity(0.45)
    }

    private func directionGlyph(_ dir: CardinalDirection) -> some View {
        let isLit = (activeDirection == dir)
        let color: Color = {
            if isLit {
                return lastWasCorrect ? Color(hex: 0x6EE7B7) : Color(hex: 0xFDA4AF)
            }
            return Color.white.opacity(0.62)
        }()
        return Image(systemName: dir.systemImage)
            .font(.system(size: 12, weight: .black))
            .foregroundStyle(color)
            .scaleEffect(isLit ? 1.32 : 1.0)
    }
}

// MARK: - Shared Directional Swipe Canvas Feedback FX

enum BrainSwipeCanvasFX {
    /// Draws an expanding directional swoosh chevron, wind speed lines, and soft edge glow
    /// in response to a swipe (`elapsed` in seconds since swipe).
    static func drawSwipeBurst(
        context: inout GraphicsContext,
        size: CGSize,
        direction: CardinalDirection,
        wasCorrect: Bool,
        elapsed: Double
    ) {
        let duration = 0.28
        guard elapsed >= 0.0 && elapsed < duration else { return }

        let p = elapsed / duration
        let inv = 1.0 - p
        let ease = 1.0 - inv * inv * inv
        let alpha = inv * inv
        let tint = wasCorrect
            ? Color(red: 0.25, green: 0.94, blue: 0.64)
            : Color(red: 1.00, green: 0.40, blue: 0.46)
        let unit = min(size.width, size.height)
        let vec = direction.unitVector

        let edgeCenter = CGPoint(
            x: size.width * (0.5 + CGFloat(vec.dx) * 0.48),
            y: size.height * (0.5 + CGFloat(vec.dy) * 0.48)
        )
        let edgeGrad = GraphicsContext.Shading.radialGradient(
            Gradient(colors: [tint.opacity(alpha * 0.28), tint.opacity(0.0)]),
            center: edgeCenter,
            startRadius: 4,
            endRadius: unit * 0.62
        )
        context.fill(Path(CGRect(origin: .zero, size: size)), with: edgeGrad)

        var ctx = context
        let travel = unit * CGFloat(0.06 + ease * 0.22)
        ctx.translateBy(
            x: size.width * 0.5 + CGFloat(vec.dx) * travel,
            y: size.height * 0.5 + CGFloat(vec.dy) * travel
        )
        ctx.rotate(by: .radians(direction.angleRadians))

        let chevSize = unit * CGFloat(0.085 + ease * 0.035)
        let strokeStyle = StrokeStyle(lineWidth: max(3.0, unit * 0.015), lineCap: .round, lineJoin: .round)

        for idx in 0..<2 {
            let lag = CGFloat(idx) * chevSize * 0.68
            let layerAlpha = alpha * (idx == 0 ? 0.85 : 0.42)
            var chevron = Path()
            chevron.move(to: CGPoint(x: -chevSize * 0.45 - lag, y: -chevSize * 0.72))
            chevron.addLine(to: CGPoint(x: chevSize * 0.42 - lag, y: 0))
            chevron.addLine(to: CGPoint(x: -chevSize * 0.45 - lag, y: chevSize * 0.72))
            ctx.stroke(chevron, with: .color(tint.opacity(layerAlpha)), style: strokeStyle)
        }

        let streakLen = unit * CGFloat(0.11 + ease * 0.10)
        let streakStyle = StrokeStyle(lineWidth: 2.3, lineCap: .round)
        let lateralOffsets: [CGFloat] = [-0.22, 0.22, -0.34, 0.34]
        for (i, lat) in lateralOffsets.enumerated() {
            let yOff = unit * lat
            let xBack = -unit * CGFloat(0.18 + Double(i % 2) * 0.08)
            var streak = Path()
            streak.move(to: CGPoint(x: xBack - streakLen * 0.5, y: yOff))
            streak.addLine(to: CGPoint(x: xBack + streakLen * 0.5, y: yOff))
            ctx.stroke(streak, with: .color(Color.white.opacity(alpha * 0.52)), style: streakStyle)

            let sparkX = xBack + streakLen * 0.72 + unit * CGFloat(ease * 0.04)
            let sr: CGFloat = max(2.0, unit * 0.009) * CGFloat(inv)
            var diamond = Path()
            diamond.move(to: CGPoint(x: sparkX + sr * 1.4, y: yOff))
            diamond.addLine(to: CGPoint(x: sparkX, y: yOff - sr))
            diamond.addLine(to: CGPoint(x: sparkX - sr * 1.4, y: yOff))
            diamond.addLine(to: CGPoint(x: sparkX, y: yOff + sr))
            diamond.closeSubpath()
            ctx.fill(diamond, with: .color(tint.opacity(alpha * 0.85)))
        }
    }
}

// MARK: - Compact DS-Styled 0ms Number Pad (Head Count & Triangle Math)

struct BrainCompactNumberPad: View {
    let idPrefix: String
    let accentColor: Color
    let isEnabled: Bool
    let onDigit: (Int) -> Void
    let onBackspace: () -> Void
    let onSubmit: () -> Void

    private let rows: [[Int]] = [
        [7, 8, 9],
        [4, 5, 6],
        [1, 2, 3]
    ]

    var body: some View {
        VStack(spacing: 5) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row, id: \.self) { digit in
                        padKey(
                            label: "Digit \(digit)",
                            id: "\(idPrefix).key.\(digit)",
                            bg: Color.white,
                            fg: ArcadeTheme.paperInk,
                            border: Color.black.opacity(0.14),
                            action: { onDigit(digit) }
                        ) {
                            Text("\(digit)")
                                .font(.system(size: 19, weight: .bold))
                                .monospacedDigit()
                        }
                    }
                }
            }
            HStack(spacing: 6) {
                padKey(
                    label: "Backspace",
                    id: "\(idPrefix).key.backspace",
                    bg: Color(hex: 0xE8E1D3),
                    fg: ArcadeTheme.paperInk,
                    border: Color.black.opacity(0.14),
                    action: onBackspace
                ) {
                    Image(systemName: "delete.left.fill")
                        .font(.system(size: 17, weight: .semibold))
                }
                padKey(
                    label: "Digit 0",
                    id: "\(idPrefix).key.0",
                    bg: Color.white,
                    fg: ArcadeTheme.paperInk,
                    border: Color.black.opacity(0.14),
                    action: { onDigit(0) }
                ) {
                    Text("0")
                        .font(.system(size: 19, weight: .bold))
                        .monospacedDigit()
                }
                padKey(
                    label: "Submit",
                    id: "\(idPrefix).key.enter",
                    bg: accentColor,
                    fg: .white,
                    border: accentColor.opacity(0.85),
                    action: onSubmit
                ) {
                    HStack(spacing: 4) {
                        Text("OK")
                            .font(.system(size: 16, weight: .black))
                        Image(systemName: "checkmark")
                            .font(.system(size: 13.5, weight: .black))
                    }
                }
            }
        }
    }

    private func padKey<Content: View>(
        label: String,
        id: String,
        bg: Color,
        fg: Color,
        border: Color,
        action: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        BrainTouchButton(
            accessibilityLabel: label,
            accessibilityId: id,
            isEnabled: isEnabled,
            onTouchDown: action
        ) { pressed in
            content()
                .foregroundStyle(fg)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(
                    bg.opacity(pressed ? 0.86 : 1.0),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(border, lineWidth: 1.1)
                )
                .shadow(
                    color: Color.black.opacity(pressed ? 0.06 : 0.14),
                    radius: pressed ? 2 : 5,
                    y: pressed ? 1 : 2.5
                )
        }
    }
}

// MARK: - DS Notebook Ruled Paper Backdrop

struct DSNotebookBackdrop: View {
    var body: some View {
        ZStack {
            ArcadeTheme.paper
            Canvas { context, size in
                let step: CGFloat = 26
                var rules = Path()
                var y: CGFloat = step
                while y < size.height {
                    rules.move(to: CGPoint(x: 0, y: y))
                    rules.addLine(to: CGPoint(x: size.width, y: y))
                    y += step
                }
                context.stroke(rules, with: .color(ArcadeTheme.paperRule), lineWidth: 1)

                var margin = Path()
                margin.move(to: CGPoint(x: 24, y: 0))
                margin.addLine(to: CGPoint(x: 24, y: size.height))
                context.stroke(margin, with: .color(ArcadeTheme.paperMargin), lineWidth: 1.2)
            }
            .drawingGroup()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Shared Podium & Brain Age Results View

public struct BrainResultsView: View {
    @ObservedObject var session: BrainSessionViewModel
    let isLightTheme: Bool
    let accentColor: Color
    let onPlayAgain: (_ difficulty: Int) -> Void
    let onPlayAgainWithConfig: ((BrainMatchConfig) -> Void)?
    let onExit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedDifficulty: Int = 1
    @State private var selectedUsesLives: Bool = false
    @State private var didStampAppear: Bool = false
    @State private var didTapPlayAgain: Bool = false

    public init(
        session: BrainSessionViewModel,
        isLightTheme: Bool,
        accentColor: Color,
        onPlayAgain: @escaping (_ difficulty: Int) -> Void,
        onPlayAgainWithConfig: ((BrainMatchConfig) -> Void)? = nil,
        onExit: @escaping () -> Void
    ) {
        self.session = session
        self.isLightTheme = isLightTheme
        self.accentColor = accentColor
        self.onPlayAgain = onPlayAgain
        self.onPlayAgainWithConfig = onPlayAgainWithConfig
        self.onExit = onExit
        self._selectedDifficulty = State(initialValue: session.config.difficulty)
        self._selectedUsesLives = State(initialValue: session.usesLives)
    }

    private var primaryText: Color {
        isLightTheme ? ArcadeTheme.paperInk : ArcadeTheme.textPrimary
    }

    private var secondaryText: Color {
        isLightTheme ? ArcadeTheme.paperMuted : ArcadeTheme.textSecondary
    }

    private var cardBg: Color {
        isLightTheme ? Color.white.opacity(0.92) : Color.black.opacity(0.30)
    }

    private var cardStroke: Color {
        isLightTheme ? Color.black.opacity(0.11) : Color.white.opacity(0.14)
    }

    private var lipColor: Color {
        Color(hex: session.definition.secondaryHex)
    }

    private var isMotionOff: Bool {
        ArcadeTheme.isUITestQuiesce || reduceMotion
    }

    private var showNewBestStamp: Bool {
        let isBrainAgeGame = session.definition.category == .brainAge
        return session.didSetNewBestScore || (isBrainAgeGame && session.didSetNewBestBrainAge)
    }

    public var body: some View {
        let ranked = session.rankedStandings
        let winner = ranked.first
        let isBrainAgeGame = session.definition.category == .brainAge
        let computedAge = session.localBrainAge

        ScrollView(showsIndicators: false) {
            VStack(spacing: 16) {
                VStack(spacing: 10) {
                    Text(session.definition.shortTitle)
                        .font(
                            isBrainAgeGame
                                ? .system(size: 21, weight: .bold, design: .serif)
                                : .system(size: 18, weight: .black)
                        )
                        .fontWidth(isBrainAgeGame ? .standard : .condensed)
                        .foregroundStyle(isBrainAgeGame ? ArcadeTheme.paperInk : accentColor)

                    if isBrainAgeGame {
                        if ranked.count > 1, let winner {
                            Text(winner.playerId == session.localPlayerId ? "You win!" : "\(winner.displayName) wins!")
                                .font(.system(size: 24, weight: .bold, design: .serif))
                                .foregroundStyle(primaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }

                        ZStack(alignment: .topTrailing) {
                            ZStack {
                                Circle()
                                    .fill(Color.white)
                                    .frame(width: 122, height: 122)
                                    .shadow(color: Color.black.opacity(0.12), radius: 10, y: 4)
                                Circle()
                                    .stroke(ArcadeTheme.stampRed, lineWidth: 4.5)
                                    .frame(width: 112, height: 112)
                                Circle()
                                    .stroke(ArcadeTheme.stampRed.opacity(0.45), style: StrokeStyle(lineWidth: 1.4, dash: [4, 3]))
                                    .frame(width: 100, height: 100)
                                VStack(spacing: -1) {
                                    Text("BRAIN AGE")
                                        .font(.system(size: 8.5, weight: .black))
                                        .tracking(1.1)
                                        .foregroundStyle(ArcadeTheme.stampRed)
                                    Text("\(computedAge)")
                                        .font(.system(size: 44, weight: .black))
                                        .monospacedDigit()
                                        .contentTransition(isMotionOff ? .identity : .numericText(value: Double(computedAge)))
                                        .foregroundStyle(ArcadeTheme.stampRed)
                                    Text("YEARS")
                                        .font(.system(size: 8, weight: .bold))
                                        .tracking(0.8)
                                        .foregroundStyle(ArcadeTheme.stampRed.opacity(0.82))
                                }
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Brain Age \(computedAge) years")
                            .scaleEffect((isMotionOff || didStampAppear) ? 1.0 : 1.44)
                            .rotationEffect(.degrees((isMotionOff || didStampAppear) ? -5 : -14))
                            .opacity((isMotionOff || didStampAppear) ? 1.0 : 0.15)
                            .onAppear {
                                guard !isMotionOff else {
                                    didStampAppear = true
                                    return
                                }
                                withAnimation(.spring(response: 0.36, dampingFraction: 0.58)) {
                                    didStampAppear = true
                                }
                            }

                            if showNewBestStamp {
                                newBestHankoStamp(isLight: true)
                                    .offset(x: 34, y: -4)
                            }
                        }
                        .padding(.vertical, 2)

                        Text(BrainAgeCalculator.comment(for: computedAge))
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(secondaryText)
                            .multilineTextAlignment(.center)
                    } else if let winner {
                        if ranked.count == 1 {
                            ZStack(alignment: .topTrailing) {
                                ZStack {
                                    Circle()
                                        .fill(
                                            RadialGradient(
                                                colors: [accentColor.opacity(0.32), Color.clear],
                                                center: .center,
                                                startRadius: 10,
                                                endRadius: 68
                                            )
                                        )
                                        .frame(width: 132, height: 132)

                                    Image(uiImage: CharacterPortraitCache.portrait(for: winner.character))
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 78, height: 78)
                                        .padding(6)
                                        .background(winner.character.primaryColor.opacity(0.24), in: Circle())
                                        .overlay(Circle().stroke(ArcadeTheme.gold, lineWidth: 3))
                                        .shadow(color: Color.black.opacity(0.38), radius: 12, y: 6)
                                }
                                .accessibilityHidden(true)

                                if showNewBestStamp {
                                    newBestHankoStamp(isLight: false)
                                        .offset(x: 24, y: 8)
                                }
                            }
                            .padding(.vertical, -8)

                            Text("\(winner.score) points")
                                .font(.system(size: 34, weight: .black))
                                .fontWidth(.condensed)
                                .monospacedDigit()
                                .contentTransition(isMotionOff ? .identity : .numericText(value: Double(winner.score)))
                                .foregroundStyle(primaryText)
                        } else {
                            VStack(spacing: 6) {
                                Text(winner.playerId == session.localPlayerId ? "You win!" : "\(winner.displayName) wins!")
                                    .font(.system(size: 30, weight: .black))
                                    .fontWidth(.condensed)
                                    .foregroundStyle(primaryText)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.82)
                                if showNewBestStamp {
                                    newBestHankoStamp(isLight: false)
                                }
                            }
                        }
                    }

                    if ranked.count > 1 {
                        let podiumEntries = Array(ranked.prefix(3).enumerated()).map { idx, player in
                            StagePodiumEntry(
                                id: player.playerId,
                                displayName: player.displayName,
                                character: player.character,
                                primaryValue: "\(player.score)",
                                secondaryValue: "\(player.correctCount) right",
                                rank: idx + 1,
                                isLocal: player.playerId == session.localPlayerId
                            )
                        }
                        StagePodiumHeader(
                            entries: podiumEntries,
                            accentColor: isLightTheme ? lipColor : accentColor,
                            isLightTheme: isLightTheme
                        )
                        .padding(.top, 2)
                    }

                    HStack(spacing: 8) {
                        let best = session.bestScore(for: session.gameId, usesLives: session.usesLives)
                        let livesValue = session.config.livesCount ?? max(1, session.maxLives)
                        let modeSuffix = session.usesLives
                            ? "\(livesValue) \(livesValue == 1 ? "life" : "lives")"
                            : "\(Int(session.config.durationSeconds.rounded()))s"
                        if best > 0 {
                            Text("Best \(best) (\(modeSuffix))")
                                .font(.system(size: 12, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(isLightTheme ? lipColor : accentColor)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(cardBg, in: Capsule())
                                .overlay(Capsule().strokeBorder(cardStroke, lineWidth: 1))
                        }
                        if isBrainAgeGame, let bestAge = session.bestBrainAge(for: session.gameId, usesLives: session.usesLives) {
                            Text("Youngest \(bestAge) yrs")
                                .font(.system(size: 12, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(ArcadeTheme.stampRed)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(cardBg, in: Capsule())
                                .overlay(Capsule().strokeBorder(ArcadeTheme.stampRed.opacity(0.32), lineWidth: 1))
                        }
                    }
                }
                .padding(.top, 14)

                // Unified 4-column metric bar with hairline dividers
                let totalAttempts = session.localCorrect + session.localWrong
                let accuracyDisplay = totalAttempts > 0
                    ? "\(Int((Double(session.localCorrect) / Double(totalAttempts) * 100.0).rounded()))%"
                    : "—"
                HStack(spacing: 0) {
                    statColumn(title: "Score", value: "\(session.localScore)", numericValue: Double(session.localScore), color: isLightTheme ? lipColor : accentColor)
                    metricDivider
                    statColumn(title: "Correct", value: "\(session.localCorrect)", numericValue: Double(session.localCorrect), color: Color(hex: 0x16A34A))
                    metricDivider
                    statColumn(title: "Accuracy", value: accuracyDisplay, numericValue: nil, color: Color(hex: 0x2563EB))
                    metricDivider
                    statColumn(title: "Streak", value: "\(session.localBestStreak)", numericValue: Double(session.localBestStreak), color: Color(hex: 0xD97706))
                }
                .padding(.vertical, 13)
                .background(cardBg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(cardStroke, lineWidth: 1))

                // Ranked standings (shown for all joined players)
                if ranked.count > 1 {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("Final standings")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(secondaryText)

                        ForEach(Array(ranked.enumerated()), id: \.element.playerId) { idx, player in
                            let isMe = player.playerId == session.localPlayerId
                            let attempts = player.correctCount + player.wrongCount
                            let playerAcc = attempts > 0 ? "\(player.accuracyPercent)% accuracy" : "no attempts"
                            HStack(spacing: 10) {
                                rankMedal(rank: idx + 1)

                                Image(uiImage: CharacterPortraitCache.portrait(for: player.character))
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 34, height: 34)
                                    .background(player.character.primaryColor.opacity(0.22), in: Circle())
                                    .accessibilityHidden(true)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(isMe ? "\(player.displayName) (you)" : player.displayName)
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(primaryText)
                                        .lineLimit(1)
                                    Text("\(player.correctCount) right, \(playerAcc)")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(secondaryText)
                                }

                                Spacer()

                                Text("\(player.score)")
                                    .font(.system(size: 15.5, weight: .black))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5)
                                    .background(idx == 0 ? lipColor : lipColor.opacity(0.84), in: Capsule())
                            }
                            .padding(10)
                            .background(cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(isMe ? accentColor : cardStroke, lineWidth: isMe ? 1.8 : 1)
                            )
                        }
                    }
                }

                if session.mode == .solo {
                    let timedLabel = "\(Int((session.config.durationSeconds > 0 ? session.config.durationSeconds : 60.0).rounded()))s"
                    let preservedLives = session.config.livesCount ?? 3
                    let livesLabel = preservedLives == 1 ? "1 life" : "\(preservedLives) lives"
                    VStack(spacing: 10) {
                        HStack {
                            Text("Difficulty")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(primaryText)
                            Spacer()
                            Picker("Difficulty", selection: $selectedDifficulty) {
                                Text("Normal").tag(1)
                                Text("Hard").tag(2)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 170)
                        }

                        Divider()
                            .overlay(cardStroke)

                        HStack {
                            Text("Mode")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(primaryText)
                            Spacer()
                            Picker("Mode", selection: $selectedUsesLives) {
                                Text(timedLabel).tag(false)
                                Text(livesLabel).tag(true)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 170)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(cardBg, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(cardStroke, lineWidth: 1))
                }

                VStack(spacing: 10) {
                    if session.canRestart {
                        let preservedDuration = session.config.durationSeconds > 0 ? session.config.durationSeconds : 60.0
                        let preservedLives = session.config.livesCount ?? max(1, session.maxLives > 0 ? session.maxLives : 3)
                        let livesLabel = preservedLives == 1 ? "1 life" : "\(preservedLives) lives"
                        Button {
                            guard !didTapPlayAgain, session.phase == .finished else { return }
                            didTapPlayAgain = true
                            ArcadeFeedback.shared.playButtonTap()
                            if session.mode == .solo, let onPlayAgainWithConfig {
                                onPlayAgainWithConfig(
                                    BrainMatchConfig(
                                        difficulty: selectedDifficulty,
                                        durationSeconds: preservedDuration,
                                        useLivesMode: selectedUsesLives,
                                        livesCount: preservedLives
                                    )
                                )
                            } else {
                                onPlayAgain(selectedDifficulty)
                            }
                        } label: {
                            let retryLabel: String = {
                                if session.mode == .solo {
                                    return selectedUsesLives
                                        ? "Play again (\(livesLabel))"
                                        : "Play again (\(Int(preservedDuration.rounded()))s)"
                                }
                                let mpLivesLabel = session.maxLives == 1 ? "1 life" : "\(session.maxLives) lives"
                                return session.usesLives
                                    ? "Play again (\(mpLivesLabel))"
                                    : "Play again (\(Int(preservedDuration.rounded()))s)"
                            }()
                            let buttonFg: Color = isLightTheme
                                ? .white
                                : ArcadeTheme.inkColor(onHex: session.definition.primaryHex)
                            Label(retryLabel, systemImage: "arrow.clockwise")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(buttonFg)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 50)
                        }
                        .disabled(didTapPlayAgain)
                        .buttonStyle(
                            TactileKeycapStyle(
                                fill: isLightTheme ? lipColor : accentColor,
                                lipColor: isLightTheme ? Color(hex: 0x1A1E28) : lipColor,
                                cornerRadius: 14,
                                lipHeight: 0,
                                topRimOpacity: isLightTheme ? 0.22 : 0.30
                            )
                        )
                        .accessibilityIdentifier("brain.playAgainButton")
                    } else {
                        Text("Waiting for host to start a rematch…")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(secondaryText)
                            .padding(.vertical, 6)
                    }

                    Button {
                        ArcadeFeedback.shared.playButtonTap()
                        onExit()
                    } label: {
                        Text(session.mode == .solo ? "Back to home" : "Back to room")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(primaryText)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 48)
                            .background(cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(cardStroke, lineWidth: 1))
                    }
                    .buttonStyle(CartridgePressStyle(depth: 1.5))
                    .accessibilityIdentifier("brain.backButton")
                }
            }
            .padding(18)
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            didTapPlayAgain = false
        }
    }

    private func newBestHankoStamp(isLight: Bool) -> some View {
        Text("NEW BEST")
            .font(.system(size: 11, weight: .black))
            .tracking(0.8)
            .foregroundStyle(isLight ? ArcadeTheme.stampRed : .white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                (isLight ? Color(hex: 0xFAF6EC).opacity(0.96) : ArcadeTheme.stampRed),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(isLight ? ArcadeTheme.stampRed : Color.white.opacity(0.65), lineWidth: 1.8)
            )
            .shadow(color: Color.black.opacity(isLight ? 0.14 : 0.34), radius: 5, y: 2)
            .rotationEffect(.degrees(isMotionOff ? 0 : 8))
            .scaleEffect((isMotionOff || didStampAppear) ? 1.0 : 1.35)
            .onAppear {
                guard !didStampAppear else { return }
                if isMotionOff {
                    didStampAppear = true
                } else {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.56).delay(0.08)) {
                        didStampAppear = true
                    }
                }
            }
    }

    private var metricDivider: some View {
        Rectangle()
            .fill(cardStroke)
            .frame(width: 1, height: 30)
    }

    private func statColumn(title: String, value: String, numericValue: Double?, color: Color) -> some View {
        VStack(spacing: 3) {
            Group {
                if let numericValue, !isMotionOff {
                    Text(value)
                        .contentTransition(.numericText(value: numericValue))
                } else {
                    Text(value)
                }
            }
            .font(.system(size: 19, weight: .black))
            .monospacedDigit()
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.82)
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(secondaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private func rankMedal(rank: Int) -> some View {
        let medalColor: Color = {
            switch rank {
            case 1: return ArcadeTheme.gold
            case 2: return Color(hex: 0xC9D1DC)
            case 3: return Color(hex: 0xD98B4E)
            default: return Color.clear
            }
        }()
        return Text("\(rank)")
            .font(.system(size: 13, weight: .black))
            .monospacedDigit()
            .foregroundStyle(rank <= 3 ? Color(hex: 0x1A1305) : secondaryText)
            .frame(width: 26, height: 26)
            .background(medalColor, in: Circle())
    }
}
