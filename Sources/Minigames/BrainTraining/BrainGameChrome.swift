import SwiftUI

// MARK: - 0ms Touch-Down Accessible Button

/// Fires `onTouchDown` immediately on frame 0 (`DragGesture(minimumDistance: 0)`)
/// while remaining a native accessibility button for VoiceOver and XCUITest `.tap()`.
struct BrainTouchButton<Label: View>: View {
    let accessibilityLabel: String
    let accessibilityId: String
    let isEnabled: Bool
    let onTouchDown: () -> Void
    @ViewBuilder let label: (_ isPressed: Bool) -> Label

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
        label(isPressed)
            .scaleEffect(isPressed ? 0.95 : 1.0)
            .opacity(isEnabled ? 1.0 : 0.45)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard isEnabled, !isPressed else { return }
                        isPressed = true
                        onTouchDown()
                    }
                    .onEnded { _ in
                        isPressed = false
                    }
            )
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

// MARK: - Shared Non-Overlapping Top HUD

struct BrainTopHUD: View {
    @ObservedObject var session: BrainSessionViewModel
    let isLightTheme: Bool
    let accentColor: Color
    let onRequestExit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    private var textColor: Color {
        isLightTheme ? ArcadeTheme.paperInk : ArcadeTheme.textPrimary
    }

    private var pillBackground: Color {
        isLightTheme ? Color.white.opacity(0.84) : Color.black.opacity(0.28)
    }

    private var pillBorder: Color {
        isLightTheme ? Color.black.opacity(0.12) : Color.white.opacity(0.16)
    }

    var body: some View {
        let secs = max(0, Int(ceil(session.remainingSeconds)))
        let isUrgent = secs <= 10 && session.phase == .playing
        let formattedSkill = session.definition.skillTag.capitalized

        HStack(spacing: 8) {
            Button(action: onRequestExit) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(textColor)
                    .frame(width: 34, height: 34)
                    .background(pillBackground, in: Circle())
                    .overlay(Circle().strokeBorder(pillBorder, lineWidth: 1.1))
            }
            .accessibilityLabel("Exit game")
            .accessibilityIdentifier("brain.exitButton")
            .layoutPriority(2)

            VStack(alignment: .leading, spacing: 0) {
                Text(session.definition.shortTitle)
                    .font(.system(size: 14.5, weight: isLightTheme ? .bold : .black, design: isLightTheme ? .serif : .rounded))
                    .foregroundStyle(textColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.74)
                Text(session.config.difficulty >= 2 ? "\(formattedSkill), Hard" : formattedSkill)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(isLightTheme ? Color(hex: session.definition.secondaryHex) : accentColor)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain.titleBadge")

            Spacer(minLength: 4)

            HStack(spacing: 5) {
                if session.localStreak >= 3 {
                    Text("\(session.streakMultiplier)×")
                        .font(.system(size: 10, weight: .black, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(ArcadeTheme.inkOnGold)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(ArcadeTheme.gold, in: Capsule())
                }
                Text("\(session.localScore)")
                    .font(.system(size: 14.5, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(textColor)
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(pillBackground, in: Capsule())
            .overlay(Capsule().strokeBorder(pillBorder, lineWidth: 1.1))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain.scoreBadge")
            .layoutPriority(1)

            if session.mode == .solo {
                Menu {
                    Button {
                        guard session.usesLives else { return }
                        ArcadeFeedback.shared.playButtonTap()
                        session.switchSoloMode(useLives: false)
                    } label: {
                        Label("60s Timer", systemImage: session.usesLives ? "timer" : "checkmark")
                    }
                    Button {
                        guard !session.usesLives else { return }
                        ArcadeFeedback.shared.playButtonTap()
                        session.switchSoloMode(useLives: true)
                    } label: {
                        Label("3 Lives (No Timer)", systemImage: session.usesLives ? "checkmark" : "heart.fill")
                    }
                } label: {
                    ruleStatusPill(secs: secs, isUrgent: isUrgent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    session.usesLives
                        ? "\(session.remainingLives) of \(session.maxLives) lives remaining"
                        : "\(secs) seconds remaining"
                )
                .accessibilityHint("Switch between 60-second timer and 3 lives")
                .accessibilityIdentifier(session.usesLives ? "brain.livesBadge" : "brain.timerBadge")
                .layoutPriority(2)
            } else {
                ruleStatusPill(secs: secs, isUrgent: isUrgent)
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
    private func ruleStatusPill(secs: Int, isUrgent: Bool) -> some View {
        if session.usesLives {
            let isLastLife = session.remainingLives <= 1 && session.phase == .playing
            HStack(spacing: 3) {
                ForEach(Array(0..<session.maxLives), id: \.self) { idx in
                    let isAlive = idx < session.remainingLives
                    Image(systemName: isAlive ? "heart.fill" : "heart")
                        .font(.system(size: 13, weight: .black))
                        .foregroundStyle(
                            isAlive
                                ? Color(red: 0.92, green: 0.22, blue: 0.28)
                                : textColor.opacity(0.28)
                        )
                        .scaleEffect(isAlive ? 1.0 : 0.82)
                }
            }
            .animation(
                (isUITestQuiesce || reduceMotion) ? nil : .spring(response: 0.24, dampingFraction: 0.58),
                value: session.remainingLives
            )
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                isLastLife
                    ? Color.red.opacity(isLightTheme ? 0.16 : 0.30)
                    : pillBackground,
                in: Capsule()
            )
            .overlay(
                Capsule().stroke(
                    isLastLife ? Color.red.opacity(0.75) : pillBorder,
                    lineWidth: isLastLife ? 1.4 : 1
                )
            )
        } else {
            HStack(spacing: 4) {
                Image(systemName: "timer")
                    .font(.system(size: 11, weight: .black))
                Text("\(secs)s")
                    .font(.system(size: 14, weight: .black, design: .monospaced))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(isUrgent ? .white : textColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(isUrgent ? Color.red.opacity(0.88) : pillBackground, in: Capsule())
            .overlay(Capsule().stroke(isUrgent ? Color.white.opacity(0.6) : pillBorder, lineWidth: 1))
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

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(isMe ? "You" : player.displayName)
                                    .font(.system(size: 10, weight: .black, design: .rounded))
                                    .foregroundStyle(isLightTheme ? Color(red: 0.14, green: 0.14, blue: 0.18) : .white)
                                    .lineLimit(1)
                                Text("\(player.score)")
                                    .font(.system(size: 10, weight: .black, design: .monospaced))
                                    .foregroundStyle(isLightTheme ? Color(hex: session.definition.secondaryHex) : accentColor)
                                if session.usesLives {
                                    let left = max(0, session.maxLives - player.wrongCount)
                                    Text(left > 0 ? "♥\(left)" : "OUT")
                                        .font(.system(size: 9, weight: .black, design: .monospaced))
                                        .foregroundStyle(
                                            left > 0
                                                ? Color(red: 0.92, green: 0.22, blue: 0.28)
                                                : (isLightTheme ? Color.black.opacity(0.42) : Color.white.opacity(0.45))
                                        )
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
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(
                        isLightTheme ? Color.white.opacity(isMe ? 0.92 : 0.65) : Color.white.opacity(isMe ? 0.16 : 0.08),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule().stroke(isMe ? accentColor : Color.clear, lineWidth: 1.2)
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
                        return (t, Color(red: 0.10, green: 0.72, blue: 0.36), .white)
                    case .wrong(let t):
                        return (t, Color(red: 0.86, green: 0.22, blue: 0.22), .white)
                    case .info(let t):
                        return (t, isLightTheme ? Color.black.opacity(0.10) : Color.white.opacity(0.18), isLightTheme ? Color(red: 0.16, green: 0.16, blue: 0.22) : .white)
                    }
                }()
                Text(text)
                    .font(.system(size: 11, weight: .black, design: .rounded))
                    .foregroundStyle(fg)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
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
                .font(.system(size: 11, weight: .black, design: .rounded))
                .tracking(1.1)
                .foregroundStyle(.white.opacity(0.90))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            directionGlyph(.down)
            directionGlyph(.right)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.24), in: Capsule())
        .overlay(
            Capsule()
                .stroke(borderColor, lineWidth: 1.3)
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

        // Soft directional edge tint along the swiped border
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

        // Centered traveling chevron + trailing twin chevrons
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

        // Crisp speed streaks + glowing leading diamond sparks flanking the swoosh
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
        VStack(spacing: 6) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row, id: \.self) { digit in
                        padKey(
                            title: "\(digit)",
                            label: "Digit \(digit)",
                            id: "\(idPrefix).key.\(digit)",
                            bg: Color.white,
                            fg: Color(red: 0.14, green: 0.16, blue: 0.22),
                            border: Color.black.opacity(0.18),
                            action: { onDigit(digit) }
                        )
                    }
                }
            }
            HStack(spacing: 6) {
                padKey(
                    title: "⌫",
                    label: "Backspace",
                    id: "\(idPrefix).key.backspace",
                    bg: Color(red: 0.92, green: 0.90, blue: 0.85),
                    fg: Color(red: 0.24, green: 0.22, blue: 0.20),
                    border: Color.black.opacity(0.18),
                    action: onBackspace
                )
                padKey(
                    title: "0",
                    label: "Digit 0",
                    id: "\(idPrefix).key.0",
                    bg: Color.white,
                    fg: Color(red: 0.14, green: 0.16, blue: 0.22),
                    border: Color.black.opacity(0.18),
                    action: { onDigit(0) }
                )
                padKey(
                    title: "OK ✓",
                    label: "Submit",
                    id: "\(idPrefix).key.enter",
                    bg: accentColor,
                    fg: .white,
                    border: accentColor.opacity(0.9),
                    action: onSubmit
                )
            }
        }
    }

    private func padKey(
        title: String,
        label: String,
        id: String,
        bg: Color,
        fg: Color,
        border: Color,
        action: @escaping () -> Void
    ) -> some View {
        BrainTouchButton(
            accessibilityLabel: label,
            accessibilityId: id,
            isEnabled: isEnabled,
            onTouchDown: action
        ) { pressed in
            Text(title)
                .font(.system(size: 18, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(fg)
                .frame(maxWidth: .infinity)
                .frame(height: 39)
                .background(
                    ZStack {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(Color.black.opacity(0.22))
                            .offset(y: pressed ? 0 : 2.5)
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(bg.opacity(pressed ? 0.88 : 1.0))
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(border, lineWidth: 1.1)
                            )
                    }
                )
                .offset(y: pressed ? 2.5 : 0)
                .padding(.bottom, 2.5)
        }
    }
}

// MARK: - DS Notebook Ruled Paper Backdrop

struct DSNotebookBackdrop: View {
    var body: some View {
        ZStack {
            Color(red: 0.97, green: 0.95, blue: 0.90).ignoresSafeArea()
            Canvas { context, size in
                let step: CGFloat = 26
                var y: CGFloat = step
                while y < size.height {
                    var line = Path()
                    line.move(to: CGPoint(x: 0, y: y))
                    line.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(line, with: .color(Color(red: 0.42, green: 0.62, blue: 0.84).opacity(0.18)), lineWidth: 1)
                    y += step
                }
                var margin = Path()
                margin.move(to: CGPoint(x: 24, y: 0))
                margin.addLine(to: CGPoint(x: 24, y: size.height))
                context.stroke(margin, with: .color(Color(red: 0.90, green: 0.36, blue: 0.32).opacity(0.18)), lineWidth: 1.2)
            }
            .ignoresSafeArea()
        }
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
    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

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
        isLightTheme ? Color.white.opacity(0.92) : Color.black.opacity(0.26)
    }

    private var cardStroke: Color {
        isLightTheme ? Color.black.opacity(0.11) : Color.white.opacity(0.14)
    }

    private var lipColor: Color {
        Color(hex: session.definition.secondaryHex)
    }

    public var body: some View {
        let ranked = session.rankedStandings
        let winner = ranked.first
        let isBrainAgeGame = session.definition.category == .brainAge
        let computedAge = session.localBrainAge

        ScrollView(showsIndicators: false) {
            VStack(spacing: 18) {
                VStack(spacing: 10) {
                    Text(session.definition.shortTitle)
                        .font(.system(size: isBrainAgeGame ? 20 : 16, weight: isBrainAgeGame ? .bold : .heavy, design: isBrainAgeGame ? .serif : .rounded))
                        .foregroundStyle(isBrainAgeGame ? ArcadeTheme.paperInk : accentColor)

                    if isBrainAgeGame {
                        // Authentic DS red ink circular hanko stamp
                        ZStack {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 122, height: 122)
                                .shadow(color: Color.black.opacity(0.11), radius: 10, y: 4)
                            Circle()
                                .stroke(ArcadeTheme.stampRed, lineWidth: 4.5)
                                .frame(width: 112, height: 112)
                            Circle()
                                .stroke(ArcadeTheme.stampRed.opacity(0.45), style: StrokeStyle(lineWidth: 1.4, dash: [4, 3]))
                                .frame(width: 100, height: 100)
                            VStack(spacing: -1) {
                                Text("BRAIN AGE")
                                    .font(.system(size: 8.5, weight: .black, design: .rounded))
                                    .tracking(1.1)
                                    .foregroundStyle(ArcadeTheme.stampRed)
                                Text("\(computedAge)")
                                    .font(.system(size: 44, weight: .black, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(ArcadeTheme.stampRed)
                                Text("YEARS")
                                    .font(.system(size: 8, weight: .bold, design: .rounded))
                                    .tracking(0.8)
                                    .foregroundStyle(ArcadeTheme.stampRed.opacity(0.82))
                            }
                        }
                        .scaleEffect((isUITestQuiesce || reduceMotion || didStampAppear) ? 1.0 : 1.44)
                        .rotationEffect(.degrees((isUITestQuiesce || reduceMotion || didStampAppear) ? -5 : -14))
                        .opacity((isUITestQuiesce || reduceMotion || didStampAppear) ? 1.0 : 0.15)
                        .padding(.vertical, 2)
                        .onAppear {
                            guard !isUITestQuiesce && !reduceMotion else {
                                didStampAppear = true
                                return
                            }
                            withAnimation(.spring(response: 0.36, dampingFraction: 0.58)) {
                                didStampAppear = true
                            }
                        }

                        Text(BrainAgeCalculator.comment(for: computedAge))
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(secondaryText)
                            .multilineTextAlignment(.center)
                    } else if let winner {
                        ZStack {
                            Circle()
                                .fill(
                                    RadialGradient(
                                        colors: [accentColor.opacity(0.35), Color.clear],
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
                        }
                        .padding(.vertical, -10)

                        Text(session.mode == .solo ? "\(winner.score) points" : "\(winner.displayName) wins!")
                            .font(.system(size: 32, weight: .black, design: .rounded))
                            .tracking(-0.5)
                            .monospacedDigit()
                            .foregroundStyle(primaryText)
                    }

                    HStack(spacing: 8) {
                        let best = session.bestScore(for: session.gameId)
                        if best > 0 {
                            Text("Best \(best)")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(isLightTheme ? lipColor : accentColor)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(cardBg, in: Capsule())
                                .overlay(Capsule().strokeBorder(cardStroke, lineWidth: 1))
                        }
                        if isBrainAgeGame, let bestAge = session.bestBrainAge(for: session.gameId) {
                            Text("Youngest \(bestAge) yrs")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(ArcadeTheme.stampRed)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(cardBg, in: Capsule())
                                .overlay(Capsule().strokeBorder(ArcadeTheme.stampRed.opacity(0.32), lineWidth: 1))
                        }
                    }
                }
                .padding(.top, 16)

                // Unified 4-column metric bar with hairline dividers
                let totalAttempts = session.localCorrect + session.localWrong
                let acc = totalAttempts > 0 ? Int((Double(session.localCorrect) / Double(totalAttempts) * 100.0).rounded()) : 100
                HStack(spacing: 0) {
                    statColumn(title: "Score", value: "\(session.localScore)", color: isLightTheme ? lipColor : accentColor)
                    metricDivider
                    statColumn(title: "Correct", value: "\(session.localCorrect)", color: Color(hex: 0x1FB364))
                    metricDivider
                    statColumn(title: "Accuracy", value: "\(acc)%", color: Color(hex: 0x3A86F5))
                    metricDivider
                    statColumn(title: "Streak", value: "\(session.localBestStreak)", color: Color(hex: 0xEA8A18))
                }
                .padding(.vertical, 13)
                .background(cardBg, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(cardStroke, lineWidth: 1))

                // Ranked standings (shown for all joined players)
                if ranked.count > 1 {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("Final standings")
                            .font(.system(size: 13.5, weight: .heavy, design: .rounded))
                            .foregroundStyle(secondaryText)

                        ForEach(Array(ranked.enumerated()), id: \.element.playerId) { idx, player in
                            let isMe = player.playerId == session.localPlayerId
                            HStack(spacing: 10) {
                                rankMedal(rank: idx + 1)

                                Image(uiImage: CharacterPortraitCache.portrait(for: player.character))
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 34, height: 34)
                                    .background(player.character.primaryColor.opacity(0.22), in: Circle())

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(isMe ? "\(player.displayName) (you)" : player.displayName)
                                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                                        .foregroundStyle(primaryText)
                                        .lineLimit(1)
                                    Text("\(player.correctCount) right, \(player.accuracyPercent)% accuracy")
                                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(secondaryText)
                                }

                                Spacer()

                                Text("\(player.score)")
                                    .font(.system(size: 16, weight: .black, design: .rounded))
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
                    VStack(spacing: 10) {
                        HStack {
                            Text("Difficulty")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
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
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(primaryText)
                            Spacer()
                            Picker("Mode", selection: $selectedUsesLives) {
                                Text("60s").tag(false)
                                Text("3 lives").tag(true)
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
                        Button {
                            ArcadeFeedback.shared.playButtonTap()
                            if session.mode == .solo, let onPlayAgainWithConfig {
                                onPlayAgainWithConfig(
                                    BrainMatchConfig(
                                        difficulty: selectedDifficulty,
                                        durationSeconds: 60.0,
                                        useLivesMode: selectedUsesLives
                                    )
                                )
                            } else {
                                onPlayAgain(selectedDifficulty)
                            }
                        } label: {
                            let retryLabel: String = {
                                if session.mode == .solo {
                                    return selectedUsesLives ? "Play again (3 lives)" : "Play again (60s)"
                                }
                                return session.usesLives
                                    ? "Play again (\(session.maxLives) lives)"
                                    : "Play again (\(Int(session.config.durationSeconds))s)"
                            }()
                            let buttonFg: Color = isLightTheme
                                ? .white
                                : ArcadeTheme.inkColor(onHex: session.definition.primaryHex)
                            Label(retryLabel, systemImage: "arrow.clockwise")
                                .font(.system(size: 16.5, weight: .black, design: .rounded))
                                .foregroundStyle(buttonFg)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 15)
                        }
                        .buttonStyle(
                            TactileKeycapStyle(
                                fill: isLightTheme ? lipColor : accentColor,
                                lipColor: isLightTheme ? Color(hex: 0x1A1E28) : lipColor,
                                cornerRadius: 16,
                                lipHeight: 4,
                                topRimOpacity: isLightTheme ? 0.25 : 0.35
                            )
                        )
                        .accessibilityIdentifier("brain.playAgainButton")
                    } else {
                        Text("Waiting for host to start a rematch…")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(secondaryText)
                            .padding(.vertical, 6)
                    }

                    Button {
                        ArcadeFeedback.shared.playButtonTap()
                        onExit()
                    } label: {
                        Text(session.mode == .solo ? "Back to home" : "Back to room")
                            .font(.system(size: 15, weight: .heavy, design: .rounded))
                            .foregroundStyle(primaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(cardBg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(cardStroke, lineWidth: 1))
                    }
                    .buttonStyle(CartridgePressStyle(depth: 1.5))
                    .accessibilityIdentifier("brain.backButton")
                }
            }
            .padding(18)
        }
    }

    private var metricDivider: some View {
        Rectangle()
            .fill(cardStroke)
            .frame(width: 1, height: 30)
    }

    private func statColumn(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 19, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
            Text(title)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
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
            .font(.system(size: 13, weight: .black, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(rank <= 3 ? Color(hex: 0x1A1305) : secondaryText)
            .frame(width: 26, height: 26)
            .background(medalColor, in: Circle())
    }
}
