import SwiftUI

/// Classic Live Mathletics 60-second arithmetic race UI adapted cleanly for portrait iPhone:
/// Glossy sky-blue aqua backdrop, equation + white black-bordered answer box, animated analog stopwatch,
/// live racing glossy chevron arrow bars (strictly only joined players!), and a 0ms touch-down number pad.
public struct MathleticsGameView: View {
    @ObservedObject var viewModel: MathleticsViewModel
    let onExit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showExitConfirm = false
    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    public init(viewModel: MathleticsViewModel, onExit: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onExit = onExit
    }

    public var body: some View {
        ZStack {
            // Classic Live Mathletics bright sky-blue aqua gradient
            LinearGradient(
                colors: [
                    Color(red: 0.25, green: 0.72, blue: 0.99),
                    Color(red: 0.44, green: 0.85, blue: 1.00),
                    Color(red: 0.62, green: 0.92, blue: 1.00)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            if case .finished = viewModel.phase {
                MathleticsResultsView(
                    viewModel: viewModel,
                    onPlayAgain: {
                        if viewModel.mode == .solo {
                            viewModel.startSolo(config: MathleticsConfig(level: viewModel.level, durationSeconds: viewModel.maxDurationSeconds))
                        } else if viewModel.isHost {
                            viewModel.startMultiplayerAsHost()
                        }
                    },
                    onExit: {
                        viewModel.leaveMatch()
                        onExit()
                    }
                )
            } else {
                VStack(spacing: 8) {
                    topInfoBar
                    liveRaceTrackPanel
                    equationAndStopwatchBanner
                    zeroLatencyNumberPad
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 8)
            }

            if case .readyLeadIn = viewModel.phase {
                GameCountdownOverlay(
                    title: "LIVE MATHLETICS",
                    subtitle: "SOLVE AS MANY AS YOU CAN IN 60s!",
                    accentColor: Color(red: 0.14, green: 0.54, blue: 0.96),
                    countdownNumber: viewModel.countdownNumber,
                    isLightBackdrop: true
                )
            } else if viewModel.showGoFlash {
                GameCountdownOverlay(
                    title: "LIVE MATHLETICS",
                    subtitle: "SOLVE!",
                    accentColor: Color(red: 0.14, green: 0.54, blue: 0.96),
                    countdownNumber: 0,
                    isLightBackdrop: true
                )
            }

            if let msg = viewModel.disconnectBanner {
                disconnectOverlay(message: msg)
            }
        }
        .statusBarHidden(true)
        .confirmationDialog("Leave Mathletics?", isPresented: $showExitConfirm, titleVisibility: .visible) {
            Button("Leave Game", role: .destructive) {
                viewModel.leaveMatch()
                onExit()
            }
            Button("Keep Solving", role: .cancel) {}
        }
    }

    // MARK: - Top Info Bar (Exit, Level, Joined Player Count)

    private var topInfoBar: some View {
        HStack(spacing: 10) {
            Button {
                showExitConfirm = true
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .black))
                    .foregroundStyle(Color(red: 0.06, green: 0.28, blue: 0.56))
                    .frame(width: 32, height: 32)
                    .background(Color.white.opacity(0.75), in: Circle())
                    .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
            }
            .accessibilityIdentifier("mathletics.exitButton")
            .layoutPriority(2)

            HStack(spacing: 12) {
                Text("Level: \(viewModel.level)")
                    .font(.system(size: 13, weight: .black, design: .rounded))
                    .foregroundStyle(Color(red: 0.06, green: 0.28, blue: 0.56))
                Text(viewModel.mode == .solo ? "Solo Sprint" : "Players: \(viewModel.standings.count)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.06, green: 0.28, blue: 0.56).opacity(0.85))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.45), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.75), lineWidth: 1))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("mathletics.levelBadge")

            Spacer(minLength: 4)

            if viewModel.engine.currentStreak >= 3 {
                HStack(spacing: 4) {
                    Text("🔥")
                        .font(.system(size: 12))
                    Text("\(viewModel.engine.currentStreak)")
                        .font(.system(size: 13, weight: .black, design: .monospaced))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color(red: 0.96, green: 0.44, blue: 0.12), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.8), lineWidth: 1.2))
                .fixedSize()
            } else {
                Text("MATHLETICS")
                    .font(.system(size: 11, weight: .black, design: .rounded))
                    .tracking(1.1)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(red: 0.08, green: 0.44, blue: 0.86).opacity(0.85), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.7), lineWidth: 1))
                    .fixedSize()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Glossy Equation Banner + Iconic Analog Stopwatch

    private var equationAndStopwatchBanner: some View {
        let feedbackBorderColor: Color = {
            switch viewModel.answerFeedback {
            case .correct:
                return Color(red: 0.12, green: 0.78, blue: 0.24)
            case .wrong:
                return Color(red: 0.94, green: 0.18, blue: 0.18)
            case nil:
                return Color(red: 0.10, green: 0.16, blue: 0.24)
            }
        }()

        return ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.32, green: 0.77, blue: 1.00),
                            Color(red: 0.46, green: 0.86, blue: 1.00)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    // Glossy Aqua upper reflection sheen
                    VStack(spacing: 0) {
                        RoundedRectangle(cornerRadius: 17, style: .continuous)
                            .fill(Color.white.opacity(0.22))
                            .frame(height: 36)
                            .padding(2)
                        Spacer()
                    }
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.white.opacity(0.85), lineWidth: 2)
                )
                .shadow(color: Color(red: 0.04, green: 0.34, blue: 0.66).opacity(0.22), radius: 6, y: 3)

            HStack(spacing: 10) {
                VStack(alignment: .center, spacing: 3) {
                    HStack(spacing: 10) {
                        Text(viewModel.engine.currentQuestion.promptText)
                            .font(.system(size: 32, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .shadow(color: Color(red: 0.06, green: 0.34, blue: 0.64).opacity(0.75), radius: 2, x: 0, y: 2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                            .accessibilityIdentifier("mathletics.questionText")

                        // Iconic white rectangular Live Mathletics answer box
                        ZStack {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.white)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(feedbackBorderColor, lineWidth: viewModel.answerFeedback == nil ? 2.0 : 3.2)
                                )
                                .shadow(color: Color.black.opacity(0.14), radius: 2, y: 1)

                            if viewModel.typedInput.isEmpty {
                                Text("?")
                                    .font(.system(size: 24, weight: .bold, design: .rounded))
                                    .foregroundStyle(Color.gray.opacity(0.32))
                            } else {
                                Text(viewModel.typedInput)
                                    .font(.system(size: 28, weight: .black, design: .rounded))
                                    .foregroundStyle(Color(red: 0.08, green: 0.14, blue: 0.24))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                        }
                        .frame(width: 86, height: 48)
                        .modifier(MathShakeEffect(animatableData: (isUITestQuiesce || reduceMotion) ? 0 : CGFloat(viewModel.shakeTrigger)))
                        .animation((isUITestQuiesce || reduceMotion) ? nil : .easeOut(duration: 0.25), value: viewModel.shakeTrigger)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("mathletics.answerBox")
                    }

                    // Brief non-blocking correction or nice-job caption
                    Group {
                        if case .wrong(let correction) = viewModel.answerFeedback {
                            Text("✗ \(correction)")
                                .font(.system(size: 11, weight: .black, design: .rounded))
                                .foregroundStyle(Color(red: 0.78, green: 0.08, blue: 0.08))
                        } else if case .correct = viewModel.answerFeedback {
                            Text("✓ CORRECT!")
                                .font(.system(size: 11, weight: .black, design: .rounded))
                                .foregroundStyle(Color(red: 0.04, green: 0.48, blue: 0.14))
                        } else {
                            Text("Type answer & tap ENTER")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(Color(red: 0.05, green: 0.30, blue: 0.58).opacity(0.8))
                        }
                    }
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity)

                MathleticsAnalogStopwatch(
                    remainingSeconds: viewModel.remainingSeconds,
                    totalSeconds: viewModel.maxDurationSeconds
                )
                .frame(width: 72, height: 76)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Timer \(Int(ceil(viewModel.remainingSeconds))) seconds")
                .accessibilityIdentifier("mathletics.timerBadge")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Live Race Track Panel (Strictly Only Joined Players + Glossy Chevron Bars!)

    private var liveRaceTrackPanel: some View {
        let trackMax = max(10, viewModel.trackMaxScore)
        let players = viewModel.standings

        return GeometryReader { geo in
            ZStack {
                // Vertical white gridlines across the right race track area (just like Live Mathletics!)
                let profileColW: CGFloat = min(124, max(106, geo.size.width * 0.31))
                let trackOriginX = profileColW + 8
                let trackW = max(80, geo.size.width - trackOriginX - 8)

                Canvas { context, size in
                    let gridCount = 5
                    for i in 0...gridCount {
                        let gx = trackOriginX + trackW * CGFloat(i) / CGFloat(gridCount)
                        var line = Path()
                        line.move(to: CGPoint(x: gx, y: 6))
                        line.addLine(to: CGPoint(x: gx, y: size.height - 20))
                        context.stroke(line, with: .color(Color.white.opacity(0.65)), lineWidth: 1.5)
                    }
                }

                let isMotionOff = isUITestQuiesce || reduceMotion
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: isMotionOff || viewModel.phase != .playing)) { _ in
                    let animTime = isMotionOff ? 0.0 : MonotonicClock.nowSeconds()
                    VStack(spacing: 0) {
                        if players.count <= 4 {
                            VStack(spacing: 8) {
                                ForEach(Array(players.enumerated()), id: \.element.playerId) { idx, player in
                                    raceLaneRow(
                                        player: player,
                                        laneIndex: idx,
                                        profileColW: profileColW,
                                        trackMax: trackMax,
                                        compact: players.count >= 4 && geo.size.height < 245,
                                        animTime: animTime,
                                        isMotionOff: isMotionOff
                                    )
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 6)
                            .padding(.top, 8)
                        } else {
                            ScrollView(.vertical, showsIndicators: false) {
                                VStack(spacing: 7) {
                                    ForEach(Array(players.enumerated()), id: \.element.playerId) { idx, player in
                                        raceLaneRow(
                                            player: player,
                                            laneIndex: idx,
                                            profileColW: profileColW,
                                            trackMax: trackMax,
                                            compact: true,
                                            animTime: animTime,
                                            isMotionOff: isMotionOff
                                        )
                                    }
                                }
                                .padding(.horizontal, 6)
                                .padding(.top, 8)
                            }
                        }

                        // Bottom scale tick labels aligned to gridlines
                        HStack(spacing: 0) {
                            Spacer().frame(width: trackOriginX)
                            HStack {
                                ForEach(0...5, id: \.self) { step in
                                    let val = (trackMax * step) / 5
                                    Text("\(val)")
                                        .font(.system(size: 10, weight: .black, design: .monospaced))
                                        .foregroundStyle(Color(red: 0.06, green: 0.30, blue: 0.58).opacity(0.75))
                                    if step < 5 { Spacer() }
                                }
                            }
                            .padding(.trailing, 8)
                        }
                        .padding(.bottom, 4)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.white.opacity(0.20))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.white.opacity(0.72), lineWidth: 1.5)
                    )
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Mathletics Live Race Track")
            .accessibilityIdentifier("mathletics.raceTrack")
        }
        .frame(minHeight: 112)
    }

    private func raceLaneRow(
        player: MathleticsPlayerProgress,
        laneIndex: Int,
        profileColW: CGFloat,
        trackMax: Int,
        compact: Bool,
        animTime: Double,
        isMotionOff: Bool
    ) -> some View {
        let isLocal = (player.playerId == viewModel.localPlayerId)
        let rowHeight: CGFloat = compact ? 52 : 62
        let avatarSize: CGFloat = compact ? 30 : 36
        let progressFrac = min(1.0, Double(player.score) / Double(max(1, trackMax)))
        let lanePalette = Self.laneColors[laneIndex % Self.laneColors.count]

        return HStack(spacing: 8) {
            // Left Frosted Player Card (matching Live Mathletics avatar + yellow/white name + Score + red X)
            HStack(spacing: 6) {
                Image(uiImage: CharacterPortraitCache.portrait(for: player.character))
                    .resizable()
                    .scaledToFit()
                    .frame(width: avatarSize, height: avatarSize)
                    .padding(2)
                    .background(Color.white.opacity(0.75), in: Circle())
                    .overlay(Circle().stroke(lanePalette.bottom, lineWidth: 1.8))

                VStack(alignment: .leading, spacing: 1) {
                    Text(isLocal ? "\(player.displayName)" : player.displayName)
                        .font(.system(size: compact ? 11 : 12, weight: .black, design: .rounded))
                        .foregroundStyle(isLocal ? Color(red: 1.0, green: 0.94, blue: 0.34) : .white)
                        .shadow(color: Color(red: 0.04, green: 0.24, blue: 0.50).opacity(0.85), radius: 1, y: 1)
                        .lineLimit(1)

                    Text("Score: \(player.score)")
                        .font(.system(size: compact ? 10 : 11, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(red: 0.05, green: 0.24, blue: 0.48))
                        .lineLimit(1)

                    if player.wrongCount > 0 {
                        Text(player.wrongCount <= 4 ? String(repeating: "✕", count: player.wrongCount) : "✕\(player.wrongCount)")
                            .font(.system(size: 10, weight: .black, design: .rounded))
                            .foregroundStyle(Color(red: 0.88, green: 0.12, blue: 0.12))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7)
            .frame(width: profileColW, height: rowHeight)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isLocal ? 0.55 : 0.42),
                                Color(red: 0.46, green: 0.86, blue: 1.0).opacity(0.55)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(isLocal ? Color(red: 1.0, green: 0.92, blue: 0.30) : Color.white.opacity(0.88), lineWidth: isLocal ? 2.0 : 1.4)
            )

            // Right Glossy Pointed Chevron Arrow Progress Bar!
            GeometryReader { barGeo in
                let showRunner = !compact || barGeo.size.width > 165
                let runnerReserve: CGFloat = showRunner ? 32 : 0
                let minBarW: CGFloat = 54
                let maxBarW = max(minBarW, barGeo.size.width - runnerReserve)
                let targetW = max(minBarW, minBarW + (maxBarW - minBarW) * CGFloat(progressFrac))
                let barH = rowHeight - 8

                ZStack(alignment: .leading) {
                    ChevronArrowBarShape(tipLength: 14)
                        .fill(
                            LinearGradient(
                                colors: [lanePalette.top, lanePalette.bottom],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            // Glossy top Aqua reflection
                            ChevronArrowBarShape(tipLength: 14)
                                .fill(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.46), Color.white.opacity(0.06)],
                                        startPoint: .top,
                                        endPoint: .center
                                    )
                                )
                                .padding(1.5)
                        )
                        .overlay(
                            ChevronArrowBarShape(tipLength: 14)
                                .stroke(Color.white.opacity(0.60), lineWidth: 1.2)
                        )
                        .shadow(color: lanePalette.bottom.opacity(0.35), radius: 3, y: 2)
                        .frame(width: targetW, height: barH)
                        .overlay(alignment: .trailing) {
                            Text("\(player.score)")
                                .font(.system(size: compact ? 15 : 18, weight: .black, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .shadow(color: Color.black.opacity(0.45), radius: 1.5, y: 1)
                                .contentTransition(isMotionOff ? .identity : .numericText())
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .padding(.trailing, 15)
                        }
                        .animation(isMotionOff ? nil : .spring(response: 0.22, dampingFraction: 0.72), value: player.score)

                    // Articulated mini sprinting character driven by single hoisted TimelineView (zero score overlap!)
                    if showRunner {
                        let runnerX = min(barGeo.size.width - 16, targetW + 14)
                        let isActivelyPlaying = (viewModel.phase == .playing)
                        let pose: CharacterAnimPose = isActivelyPlaying
                            ? (progressFrac >= 0.92 ? .celebrating : (player.score > 0 ? .running : .idle))
                            : .idle
                        Canvas { ctx, sz in
                            if pose == .running && !isMotionOff {
                                let puffPhase = (animTime * 4.5 + Double(laneIndex) * 0.7).truncatingRemainder(dividingBy: 1.0)
                                CharacterSpriteRenderer.drawDustPuff(
                                    context: &ctx,
                                    center: CGPoint(x: sz.width * 0.22 - CGFloat(puffPhase * 6.0), y: sz.height - 5),
                                    radius: CGFloat(3.2 + puffPhase * 2.6),
                                    color: .white,
                                    alpha: (1.0 - puffPhase) * 0.62
                                )
                            }
                            CharacterSpriteRenderer.drawFullBody(
                                context: &ctx,
                                character: player.character,
                                footPoint: CGPoint(x: sz.width * 0.56, y: sz.height - 3),
                                scale: compact ? 0.34 : 0.41,
                                facingRight: true,
                                pose: pose,
                                time: animTime + Double(laneIndex) * 0.45
                            )
                        }
                        .frame(width: 34, height: barH + 2)
                        .offset(x: runnerX - 17)
                        .allowsHitTesting(false)
                        .animation(isMotionOff ? nil : .spring(response: 0.22, dampingFraction: 0.72), value: player.score)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .frame(height: rowHeight)
        }
    }

    // Classic Live Mathletics glossy lane colors: Blue, Purple, Green, Gold (+ Coral, Teal, Pink, Indigo for 5–8)
    private static let laneColors: [(top: Color, bottom: Color)] = [
        (Color(red: 0.24, green: 0.64, blue: 1.00), Color(red: 0.06, green: 0.36, blue: 0.90)), // Blue
        (Color(red: 0.74, green: 0.44, blue: 1.00), Color(red: 0.48, green: 0.16, blue: 0.90)), // Purple
        (Color(red: 0.34, green: 0.88, blue: 0.20), Color(red: 0.08, green: 0.58, blue: 0.06)), // Green
        (Color(red: 1.00, green: 0.88, blue: 0.20), Color(red: 0.88, green: 0.62, blue: 0.02)), // Gold
        (Color(red: 1.00, green: 0.48, blue: 0.42), Color(red: 0.86, green: 0.18, blue: 0.18)), // Coral
        (Color(red: 0.18, green: 0.86, blue: 0.82), Color(red: 0.04, green: 0.56, blue: 0.58)), // Teal
        (Color(red: 1.00, green: 0.46, blue: 0.80), Color(red: 0.80, green: 0.14, blue: 0.56)), // Pink
        (Color(red: 0.44, green: 0.54, blue: 1.00), Color(red: 0.22, green: 0.26, blue: 0.82))  // Indigo
    ]

    // MARK: - Zero-Latency Glossy Phone Number Pad

    private var zeroLatencyNumberPad: some View {
        VStack(spacing: 7) {
            HStack(spacing: 7) {
                digitKey(1)
                digitKey(2)
                digitKey(3)
            }
            HStack(spacing: 7) {
                digitKey(4)
                digitKey(5)
                digitKey(6)
            }
            HStack(spacing: 7) {
                digitKey(7)
                digitKey(8)
                digitKey(9)
            }
            HStack(spacing: 7) {
                ZeroLatencyPadKey(
                    label: "⌫",
                    accessibilityLabel: "Backspace",
                    accessibilityId: "mathletics.key.backspace",
                    topColor: Color(red: 1.00, green: 0.46, blue: 0.44),
                    bottomColor: Color(red: 0.82, green: 0.18, blue: 0.20),
                    textColor: .white,
                    fontSize: 22
                ) {
                    viewModel.tapBackspace()
                }

                digitKey(0)

                ZeroLatencyPadKey(
                    label: "ENTER ↵",
                    accessibilityLabel: "Enter",
                    accessibilityId: "mathletics.key.enter",
                    topColor: Color(red: 0.30, green: 0.88, blue: 0.26),
                    bottomColor: Color(red: 0.08, green: 0.62, blue: 0.10),
                    textColor: .white,
                    fontSize: 16
                ) {
                    viewModel.submitCurrentInput()
                }
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(red: 0.08, green: 0.36, blue: 0.68).opacity(0.28))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.white.opacity(0.70), lineWidth: 1.5)
                )
        )
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mathletics.keypad")
    }

    private func digitKey(_ digit: Int) -> some View {
        ZeroLatencyPadKey(
            label: "\(digit)",
            accessibilityLabel: "\(digit)",
            accessibilityId: "mathletics.key.\(digit)",
            topColor: Color.white,
            bottomColor: Color(red: 0.86, green: 0.94, blue: 1.00),
            textColor: Color(red: 0.06, green: 0.24, blue: 0.50),
            fontSize: 24
        ) {
            viewModel.tapDigit(digit)
        }
    }

    // MARK: - Overlays

    private func disconnectOverlay(message: String) -> some View {
        ZStack {
            Color.black.opacity(0.65).ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Button("Back to Home") {
                    viewModel.leaveMatch()
                    onExit()
                }
                .font(.system(size: 16, weight: .black, design: .rounded))
                .foregroundStyle(.black)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(ArcadeTheme.gold, in: Capsule())
            }
            .padding(28)
            .background(Color(red: 0.10, green: 0.18, blue: 0.30), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }
}

// MARK: - Iconic Metallic Silver & Blue Analog Stopwatch

private struct MathleticsAnalogStopwatch: View {
    let remainingSeconds: Double
    let totalSeconds: Double

    var body: some View {
        let clamped = max(0.0, remainingSeconds)
        let whole = Int(ceil(clamped))
        let frac = totalSeconds > 0 ? max(0.0, min(1.0, clamped / totalSeconds)) : 0.0
        let handAngle = (1.0 - frac) * 2.0 * .pi - .pi / 2.0
        let isUrgent = whole <= 10

        Canvas { context, size in
            let cx = size.width * 0.5
            let cy = size.height * 0.55
            let r = min(size.width, size.height) * 0.42

            // Top metallic crown stem & push button
            let stem = CGRect(x: cx - 4.5, y: cy - r - 9, width: 9, height: 8)
            context.fill(Path(roundedRect: stem, cornerRadius: 2), with: .color(Color(red: 0.78, green: 0.84, blue: 0.90)))
            context.stroke(Path(roundedRect: stem, cornerRadius: 2), with: .color(Color(red: 0.25, green: 0.35, blue: 0.45)), lineWidth: 1.2)

            let cap = CGRect(x: cx - 9, y: cy - r - 13, width: 18, height: 6)
            context.fill(Path(roundedRect: cap, cornerRadius: 3), with: .color(Color(red: 0.86, green: 0.91, blue: 0.96)))
            context.stroke(Path(roundedRect: cap, cornerRadius: 3), with: .color(Color(red: 0.25, green: 0.35, blue: 0.45)), lineWidth: 1.2)

            // Side stopwatch pusher
            let pusherCenter = CGPoint(x: cx + r * 0.72, y: cy - r * 0.72)
            context.fill(
                Path(ellipseIn: CGRect(x: pusherCenter.x - 4.5, y: pusherCenter.y - 4.5, width: 9, height: 9)),
                with: .color(Color(red: 0.80, green: 0.86, blue: 0.92))
            )

            // Outer metallic blue bezel
            let outerRect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
            context.fill(
                Path(ellipseIn: outerRect),
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.78, green: 0.92, blue: 1.0),
                        Color(red: 0.14, green: 0.54, blue: 0.92),
                        Color(red: 0.06, green: 0.34, blue: 0.68)
                    ]),
                    startPoint: CGPoint(x: outerRect.minX, y: outerRect.minY),
                    endPoint: CGPoint(x: outerRect.maxX, y: outerRect.maxY)
                )
            )
            context.stroke(Path(ellipseIn: outerRect), with: .color(Color(red: 0.08, green: 0.26, blue: 0.48)), lineWidth: 1.8)

            // Inner white/silver stopwatch dial
            let dialR = r * 0.80
            let dialRect = CGRect(x: cx - dialR, y: cy - dialR, width: dialR * 2, height: dialR * 2)
            context.fill(
                Path(ellipseIn: dialRect),
                with: .radialGradient(
                    Gradient(colors: [.white, Color(red: 0.90, green: 0.95, blue: 0.99)]),
                    center: CGPoint(x: cx - 3, y: cy - 3),
                    startRadius: 2,
                    endRadius: dialR
                )
            )
            context.stroke(Path(ellipseIn: dialRect), with: .color(Color(red: 0.35, green: 0.52, blue: 0.70)), lineWidth: 1.2)

            // 12 Stopwatch dial ticks
            for i in 0..<12 {
                let a = Double(i) * (.pi / 6.0)
                let innerTick = dialR * (i % 3 == 0 ? 0.72 : 0.82)
                var tick = Path()
                tick.move(to: CGPoint(x: cx + CGFloat(cos(a)) * innerTick, y: cy + CGFloat(sin(a)) * innerTick))
                tick.addLine(to: CGPoint(x: cx + CGFloat(cos(a)) * (dialR - 1.5), y: cy + CGFloat(sin(a)) * (dialR - 1.5)))
                context.stroke(tick, with: .color(Color(red: 0.30, green: 0.38, blue: 0.46)), lineWidth: i % 3 == 0 ? 1.8 : 1.0)
            }

            // Sweeping red stopwatch hand
            var needle = Path()
            needle.move(to: CGPoint(x: cx, y: cy))
            needle.addLine(to: CGPoint(x: cx + CGFloat(cos(handAngle)) * (dialR * 0.76), y: cy + CGFloat(sin(handAngle)) * (dialR * 0.76)))
            context.stroke(needle, with: .color(Color(red: 0.92, green: 0.14, blue: 0.12)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))

            // Center bold remaining seconds readout (exact Live Mathletics white-outlined style!)
            let label = Text("\(whole)")
                .font(.system(size: 21, weight: .black, design: .rounded))
                .foregroundStyle(isUrgent ? Color(red: 0.94, green: 0.14, blue: 0.14) : Color(red: 0.08, green: 0.24, blue: 0.48))
            context.draw(label, at: CGPoint(x: cx, y: cy + 1))
        }
    }
}

// MARK: - Glossy Live Mathletics Chevron Arrow Bar Shape

private struct ChevronArrowBarShape: Shape {
    var tipLength: CGFloat = 14

    func path(in rect: CGRect) -> Path {
        let r: CGFloat = min(9, rect.height * 0.24)
        let tip = min(tipLength, rect.width * 0.35)
        let rightBodyX = max(rect.minX + r, rect.maxX - tip)

        var p = Path()
        p.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        p.addLine(to: CGPoint(x: rightBodyX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        p.addLine(to: CGPoint(x: rightBodyX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - 0ms Touch-Down Glossy Number Pad Key

private struct ZeroLatencyPadKey: View {
    let label: String
    let accessibilityLabel: String
    let accessibilityId: String
    let topColor: Color
    let bottomColor: Color
    let textColor: Color
    let fontSize: CGFloat
    let onTouchDown: () -> Void

    @State private var isPressed = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: isPressed ? [bottomColor, topColor] : [topColor, bottomColor],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.white.opacity(0.85), lineWidth: 1.4)
                )
                .shadow(color: Color(red: 0.04, green: 0.22, blue: 0.44).opacity(isPressed ? 0.12 : 0.28), radius: isPressed ? 1 : 3, y: isPressed ? 1 : 2)

            Text(label)
                .font(.system(size: fontSize, weight: .black, design: .rounded))
                .foregroundStyle(textColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 46)
        .scaleEffect(isPressed ? 0.95 : 1.0)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !isPressed else { return }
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
            onTouchDown()
        }
        .accessibilityIdentifier(accessibilityId)
    }
}

private struct MathShakeEffect: GeometryEffect {
    var amount: CGFloat = 8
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
