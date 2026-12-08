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

    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    private var textColor: Color {
        isLightTheme ? Color(red: 0.14, green: 0.14, blue: 0.18) : .white
    }

    private var pillBackground: Color {
        isLightTheme ? Color.black.opacity(0.07) : Color.white.opacity(0.14)
    }

    private var pillBorder: Color {
        isLightTheme ? Color.black.opacity(0.14) : Color.white.opacity(0.22)
    }

    var body: some View {
        let secs = max(0, Int(ceil(session.remainingSeconds)))
        let isUrgent = secs <= 10 && session.phase == .playing

        HStack(spacing: 8) {
            Button(action: onRequestExit) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .black))
                    .foregroundStyle(textColor)
                    .frame(width: 34, height: 34)
                    .background(pillBackground, in: Circle())
                    .overlay(Circle().stroke(pillBorder, lineWidth: 1))
            }
            .accessibilityIdentifier("brain.exitButton")
            .layoutPriority(2)

            VStack(alignment: .leading, spacing: 0) {
                Text(session.definition.shortTitle.uppercased())
                    .font(.system(size: 13, weight: .black, design: .rounded))
                    .foregroundStyle(textColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                Text(session.config.difficulty >= 2 ? "\(session.definition.skillTag) • HARD" : session.definition.skillTag)
                    .font(.system(size: 9, weight: .black, design: .rounded))
                    .tracking(1.0)
                    .foregroundStyle(accentColor)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain.titleBadge")

            Spacer(minLength: 4)

            HStack(spacing: 4) {
                if session.localStreak >= 3 {
                    Text("\(session.streakMultiplier)×")
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(ArcadeTheme.gold, in: Capsule())
                }
                Text("\(session.localScore)")
                    .font(.system(size: 14, weight: .black, design: .monospaced))
                    .foregroundStyle(textColor)
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(pillBackground, in: Capsule())
            .overlay(Capsule().stroke(pillBorder, lineWidth: 1))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain.scoreBadge")
            .layoutPriority(1)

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
                    isUITestQuiesce ? nil : .spring(response: 0.24, dampingFraction: 0.58),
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
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(session.remainingLives) of \(session.maxLives) lives remaining")
                .accessibilityIdentifier("brain.livesBadge")
                .layoutPriority(2)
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
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("brain.timerBadge")
                .layoutPriority(2)
            }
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
                                    .foregroundStyle(accentColor)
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

        // Crisp speed streaks flanking the swoosh
        let streakLen = unit * CGFloat(0.11 + ease * 0.09)
        let streakStyle = StrokeStyle(lineWidth: 2.2, lineCap: .round)
        let lateralOffsets: [CGFloat] = [-0.22, 0.22, -0.34, 0.34]
        for (i, lat) in lateralOffsets.enumerated() {
            let yOff = unit * lat
            let xBack = -unit * CGFloat(0.18 + Double(i % 2) * 0.08)
            var streak = Path()
            streak.move(to: CGPoint(x: xBack - streakLen * 0.5, y: yOff))
            streak.addLine(to: CGPoint(x: xBack + streakLen * 0.5, y: yOff))
            ctx.stroke(streak, with: .color(Color.white.opacity(alpha * 0.48)), style: streakStyle)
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
                .font(.system(size: 18, weight: .black, design: .rounded))
                .foregroundStyle(fg)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(bg.opacity(pressed ? 0.72 : 1.0), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(border, lineWidth: 1.4))
                .shadow(color: Color.black.opacity(pressed ? 0.04 : 0.12), radius: 2, y: pressed ? 0 : 1.5)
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
    let onExit: () -> Void

    @State private var selectedDifficulty: Int = 1

    public init(
        session: BrainSessionViewModel,
        isLightTheme: Bool,
        accentColor: Color,
        onPlayAgain: @escaping (_ difficulty: Int) -> Void,
        onExit: @escaping () -> Void
    ) {
        self.session = session
        self.isLightTheme = isLightTheme
        self.accentColor = accentColor
        self.onPlayAgain = onPlayAgain
        self.onExit = onExit
        self._selectedDifficulty = State(initialValue: session.config.difficulty)
    }

    private var primaryText: Color {
        isLightTheme ? Color(red: 0.14, green: 0.14, blue: 0.18) : .white
    }

    private var secondaryText: Color {
        isLightTheme ? Color(red: 0.32, green: 0.34, blue: 0.40) : .white.opacity(0.72)
    }

    private var cardBg: Color {
        isLightTheme ? Color.white.opacity(0.88) : Color.white.opacity(0.10)
    }

    private var cardStroke: Color {
        isLightTheme ? Color.black.opacity(0.12) : Color.white.opacity(0.18)
    }

    public var body: some View {
        let ranked = session.rankedStandings
        let winner = ranked.first
        let isBrainAgeGame = session.definition.category == .brainAge
        let computedAge = session.localBrainAge

        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 8) {
                    Text(session.definition.title)
                        .font(.system(size: 13, weight: .black, design: .rounded))
                        .tracking(2.0)
                        .foregroundStyle(accentColor)

                    if isBrainAgeGame {
                        // Classic DS red ink circular Brain Age stamp!
                        ZStack {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 112, height: 112)
                                .shadow(color: Color.black.opacity(0.12), radius: 8, y: 3)
                            Circle()
                                .stroke(Color(red: 0.84, green: 0.16, blue: 0.16), lineWidth: 4.5)
                                .frame(width: 104, height: 104)
                            Circle()
                                .stroke(Color(red: 0.84, green: 0.16, blue: 0.16).opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                                .frame(width: 92, height: 92)
                            VStack(spacing: 0) {
                                Text("BRAIN AGE")
                                    .font(.system(size: 9, weight: .black, design: .rounded))
                                    .tracking(1.0)
                                    .foregroundStyle(Color(red: 0.84, green: 0.16, blue: 0.16))
                                Text("\(computedAge)")
                                    .font(.system(size: 40, weight: .black, design: .rounded))
                                    .foregroundStyle(Color(red: 0.84, green: 0.16, blue: 0.16))
                                Text("YEARS")
                                    .font(.system(size: 8, weight: .black, design: .rounded))
                                    .foregroundStyle(Color(red: 0.84, green: 0.16, blue: 0.16).opacity(0.85))
                            }
                        }
                        .rotationEffect(.degrees(-5))

                        Text(BrainAgeCalculator.comment(for: computedAge))
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(secondaryText)
                            .multilineTextAlignment(.center)
                    } else if let winner {
                        Image(uiImage: CharacterPortraitCache.portrait(for: winner.character))
                            .resizable()
                            .scaledToFit()
                            .frame(width: 72, height: 72)
                            .padding(5)
                            .background(winner.character.primaryColor.opacity(0.24), in: Circle())
                            .overlay(Circle().stroke(ArcadeTheme.gold, lineWidth: 3))

                        Text(session.mode == .solo ? "\(winner.score) PTS" : "\(winner.displayName) WINS!")
                            .font(.system(size: 30, weight: .black, design: .rounded))
                            .foregroundStyle(primaryText)
                    }

                    HStack(spacing: 8) {
                        let best = session.bestScore(for: session.gameId)
                        if best > 0 {
                            Text("BEST \(best) PTS")
                                .font(.system(size: 11, weight: .black, design: .monospaced))
                                .foregroundStyle(accentColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(cardBg, in: Capsule())
                                .overlay(Capsule().stroke(cardStroke, lineWidth: 1))
                        }
                        if isBrainAgeGame, let bestAge = session.bestBrainAge(for: session.gameId) {
                            Text("YOUNGEST: \(bestAge) YRS")
                                .font(.system(size: 11, weight: .black, design: .monospaced))
                                .foregroundStyle(Color(red: 0.84, green: 0.16, blue: 0.16))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(cardBg, in: Capsule())
                                .overlay(Capsule().stroke(Color(red: 0.84, green: 0.16, blue: 0.16).opacity(0.35), lineWidth: 1))
                        }
                    }
                }
                .padding(.top, 14)

                // Quick stat cards
                let totalAttempts = session.localCorrect + session.localWrong
                let acc = totalAttempts > 0 ? Int((Double(session.localCorrect) / Double(totalAttempts) * 100.0).rounded()) : 100
                HStack(spacing: 8) {
                    statTile(title: "SCORE", value: "\(session.localScore)", color: accentColor)
                    statTile(title: "CORRECT", value: "\(session.localCorrect)", color: Color(red: 0.12, green: 0.68, blue: 0.36))
                    statTile(title: "ACCURACY", value: "\(acc)%", color: Color(red: 0.22, green: 0.56, blue: 0.96))
                    statTile(title: "STREAK", value: "\(session.localBestStreak)", color: Color(red: 0.92, green: 0.52, blue: 0.08))
                }

                // Ranked standings (shown for all joined players)
                if ranked.count > 1 {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("FINAL STANDINGS")
                            .font(.system(size: 11, weight: .black, design: .rounded))
                            .tracking(1.4)
                            .foregroundStyle(secondaryText)

                        ForEach(Array(ranked.enumerated()), id: \.element.playerId) { idx, player in
                            let isMe = player.playerId == session.localPlayerId
                            HStack(spacing: 10) {
                                Text("#\(idx + 1)")
                                    .font(.system(size: 15, weight: .black, design: .monospaced))
                                    .foregroundStyle(idx == 0 ? ArcadeTheme.gold : secondaryText)
                                    .frame(width: 28, alignment: .leading)

                                Image(uiImage: CharacterPortraitCache.portrait(for: player.character))
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 34, height: 34)
                                    .background(player.character.primaryColor.opacity(0.22), in: Circle())

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(isMe ? "\(player.displayName) (You)" : player.displayName)
                                        .font(.system(size: 14, weight: .black, design: .rounded))
                                        .foregroundStyle(primaryText)
                                        .lineLimit(1)
                                    Text("\(player.correctCount) right • \(player.accuracyPercent)% acc")
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundStyle(secondaryText)
                                }

                                Spacer()

                                Text("\(player.score)")
                                    .font(.system(size: 17, weight: .black, design: .monospaced))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(accentColor, in: Capsule())
                            }
                            .padding(10)
                            .background(cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(isMe ? accentColor : cardStroke, lineWidth: isMe ? 2 : 1)
                            )
                        }
                    }
                    .padding(12)
                    .background(cardBg.opacity(0.65), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }

                if session.mode == .solo {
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
                    .padding(12)
                    .background(cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(cardStroke, lineWidth: 1))
                }

                VStack(spacing: 10) {
                    if session.canRestart {
                        Button {
                            ArcadeFeedback.shared.playButtonTap()
                            onPlayAgain(selectedDifficulty)
                        } label: {
                            let retryLabel = session.usesLives
                                ? "Play Again (\(session.maxLives) Lives)"
                                : "Play Again (\(Int(session.config.durationSeconds))s)"
                            Label(retryLabel, systemImage: "arrow.clockwise")
                                .font(.system(size: 17, weight: .black, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 15)
                                .background(accentColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .accessibilityIdentifier("brain.playAgainButton")
                    } else {
                        Text("Waiting for host to start a rematch...")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(secondaryText)
                    }

                    Button {
                        ArcadeFeedback.shared.playButtonTap()
                        onExit()
                    } label: {
                        Text(session.mode == .solo ? "Back to Home" : "Back to Room")
                            .font(.system(size: 15, weight: .black, design: .rounded))
                            .foregroundStyle(primaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(cardBg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(cardStroke, lineWidth: 1))
                    }
                    .accessibilityIdentifier("brain.backButton")
                }
            }
            .padding(18)
        }
    }

    private func statTile(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 3) {
            Text(title)
                .font(.system(size: 9, weight: .black, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(secondaryText)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 17, weight: .black, design: .monospaced))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(cardBg, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(cardStroke, lineWidth: 1))
    }
}
