import SwiftUI

/// Classic Live Mathletics arithmetic race UI adapted for portrait iPhone:
/// Luminous aqua sky-stage backdrop, animated equation + answer box, rasterized metallic stopwatch,
/// live chevron arrow bars with isolated runner animation, checkered finish ribbon, and 0ms deadlock-free keypad.
public struct MathleticsGameView: View {
    @ObservedObject var viewModel: MathleticsViewModel
    let onExit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var showExitConfirm = false
    @State private var keypadResetToken: Int = 0

    private var isMotionOff: Bool {
        ArcadeTheme.isUITestQuiesce || reduceMotion
    }

    private var durationSecondsInt: Int {
        max(1, Int(viewModel.maxDurationSeconds.rounded()))
    }

    public init(viewModel: MathleticsViewModel, onExit: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onExit = onExit
    }

    public var body: some View {
        ZStack {
            if case .finished = viewModel.phase {
                MathleticsResultsView(
                    viewModel: viewModel,
                    onPlayAgain: {
                        guard viewModel.phase == .finished else { return }
                        if viewModel.mode == .solo {
                            viewModel.startSolo(config: viewModel.activeConfig)
                        } else if viewModel.isHost {
                            viewModel.startMultiplayerAsHost()
                        }
                    },
                    onExit: {
                        viewModel.leaveMatch()
                        onExit()
                    }
                )
                .transition(isMotionOff ? .identity : .opacity.combined(with: .scale(scale: 0.97)))
            } else {
                // Luminous sky-aqua daylight backdrop
                ZStack {
                    LinearGradient(
                        colors: [
                            Color(red: 0.21, green: 0.68, blue: 0.98),
                            Color(red: 0.40, green: 0.82, blue: 1.00),
                            Color(red: 0.58, green: 0.90, blue: 1.00)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    RadialGradient(
                        colors: [Color.white.opacity(0.32), Color.clear],
                        center: UnitPoint(x: 0.5, y: 0.06),
                        startRadius: 10,
                        endRadius: 340
                    )
                }
                .ignoresSafeArea()

                VStack(spacing: 7) {
                    topInfoBar
                    liveRaceTrackPanel
                    equationAndStopwatchBanner
                    zeroLatencyNumberPad
                }
                .padding(.horizontal, 12)
                .padding(.top, 2)
                .padding(.bottom, 8)
            }

            if case .readyLeadIn = viewModel.phase {
                let livesText = "\(viewModel.maxLives) \(viewModel.maxLives == 1 ? "life" : "lives")"
                GameCountdownOverlay(
                    title: "LIVE MATHLETICS",
                    subtitle: viewModel.usesLives
                        ? "Solve as many as you can with \(livesText)"
                        : "Solve as many as you can in \(durationSecondsInt)s",
                    accentColor: ArcadeTheme.sky,
                    countdownNumber: viewModel.countdownNumber,
                    isLightBackdrop: false
                )
            } else if viewModel.showGoFlash {
                GameCountdownOverlay(
                    title: "LIVE MATHLETICS",
                    subtitle: "SOLVE!",
                    accentColor: ArcadeTheme.sky,
                    countdownNumber: 0,
                    isLightBackdrop: false
                )
            }

            if let msg = viewModel.disconnectBanner {
                disconnectOverlay(message: msg)
            }
        }
        .statusBarHidden(true)
        .defersSystemGestures(on: .bottom)
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active {
                keypadResetToken &+= 1
            }
            viewModel.handleScenePhase(newPhase)
        }
        .onChange(of: showExitConfirm) { _, showing in
            if showing {
                keypadResetToken &+= 1
            }
            viewModel.setExitConfirmationPaused(showing)
        }
        .onChange(of: viewModel.phase) { _, _ in
            keypadResetToken &+= 1
        }
        .onDisappear {
            keypadResetToken &+= 1
        }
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
        HStack(spacing: 6) {
            Button {
                showExitConfirm = true
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .black))
                    .foregroundStyle(Color(red: 0.05, green: 0.24, blue: 0.50))
                    .frame(width: 32, height: 32)
                    .background(Color.white.opacity(0.82), in: Circle())
                    .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .accessibilityLabel("Leave Mathletics")
            .accessibilityIdentifier("mathletics.exitButton")
            .layoutPriority(2)

            HStack(spacing: 10) {
                Text("Level: \(viewModel.level)")
                    .font(.system(size: 13, weight: .black, design: .rounded))
                    .foregroundStyle(Color(red: 0.05, green: 0.24, blue: 0.50))
                Text(viewModel.mode == .solo ? "Solo Sprint" : "Players: \(viewModel.standings.count)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.05, green: 0.24, blue: 0.50).opacity(0.88))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.50), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.78), lineWidth: 1))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("mathletics.levelBadge")

            Spacer(minLength: 4)

            if viewModel.engine.currentStreak >= 3 {
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 12, weight: .black))
                        .foregroundStyle(Color(hex: 0xFFE66D))
                    Text("\(viewModel.engine.currentStreak)")
                        .font(.system(size: 13, weight: .black, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(red: 0.88, green: 0.34, blue: 0.08), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.82), lineWidth: 1.2))
                .fixedSize()
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Streak \(viewModel.engine.currentStreak)")
            } else {
                Text("MATHLETICS")
                    .font(.system(size: 11, weight: .black, design: .rounded))
                    .tracking(1.0)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(red: 0.07, green: 0.40, blue: 0.82).opacity(0.90), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.72), lineWidth: 1))
                    .fixedSize()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Glossy Equation Banner + Analog Stopwatch

    private var equationAndStopwatchBanner: some View {
        let isCorrectFlash = (viewModel.answerFeedback == .correct)
        let motionOff = isMotionOff
        let feedbackBorderColor: Color = {
            switch viewModel.answerFeedback {
            case .correct:
                return Color(red: 0.09, green: 0.72, blue: 0.22)
            case .wrong:
                return Color(red: 0.88, green: 0.14, blue: 0.16)
            case nil:
                return Color(red: 0.08, green: 0.16, blue: 0.28)
            }
        }()

        return ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.29, green: 0.75, blue: 1.00),
                            Color(red: 0.45, green: 0.85, blue: 1.00)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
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
                        .stroke(Color.white.opacity(0.86), lineWidth: 1.8)
                )
                .shadow(color: Color(red: 0.04, green: 0.30, blue: 0.62).opacity(0.24), radius: 8, y: 4)

            HStack(spacing: 10) {
                VStack(alignment: .center, spacing: 3) {
                    HStack(spacing: 10) {
                        ZStack {
                            Text(viewModel.engine.currentQuestion.promptText)
                                .font(.system(size: 32, weight: .black, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .shadow(color: Color(red: 0.04, green: 0.26, blue: 0.56).opacity(0.78), radius: 2, x: 0, y: 2)
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                                .id(viewModel.engine.currentQuestion.id)
                                .transition(
                                    motionOff
                                        ? .identity
                                        : .asymmetric(
                                            insertion: .move(edge: .bottom).combined(with: .opacity),
                                            removal: .move(edge: .top).combined(with: .opacity)
                                        )
                                )
                                .accessibilityIdentifier("mathletics.questionText")
                        }
                        .clipped()
                        .animation(motionOff ? nil : .easeOut(duration: 0.11), value: viewModel.engine.currentQuestion.id)

                        // White rectangular Live Mathletics answer box with crisp green pop on correct submit
                        ZStack {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isCorrectFlash ? Color(red: 0.90, green: 1.00, blue: 0.92) : Color.white)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .stroke(feedbackBorderColor, lineWidth: viewModel.answerFeedback == nil ? 2.0 : 3.2)
                                )
                                .shadow(
                                    color: isCorrectFlash
                                        ? Color(red: 0.08, green: 0.64, blue: 0.20).opacity(0.32)
                                        : Color.black.opacity(0.14),
                                    radius: isCorrectFlash ? 6 : 3,
                                    y: 1
                                )

                            if viewModel.typedInput.isEmpty {
                                Text("?")
                                    .font(.system(size: 24, weight: .bold, design: .rounded))
                                    .foregroundStyle(Color(red: 0.24, green: 0.34, blue: 0.46).opacity(0.38))
                            } else {
                                Text(viewModel.typedInput)
                                    .font(.system(size: 28, weight: .black, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(Color(red: 0.06, green: 0.14, blue: 0.24))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                        }
                        .frame(width: 86, height: 48)
                        .scaleEffect(isCorrectFlash && !motionOff ? 1.06 : 1.0)
                        .animation(motionOff ? nil : .spring(response: 0.18, dampingFraction: 0.58), value: isCorrectFlash)
                        .modifier(MathShakeEffect(animatableData: motionOff ? 0 : CGFloat(viewModel.shakeTrigger)))
                        .animation(motionOff ? nil : .easeOut(duration: 0.25), value: viewModel.shakeTrigger)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(viewModel.typedInput.isEmpty ? "Answer blank" : "Answer \(viewModel.typedInput)")
                        .accessibilityIdentifier("mathletics.answerBox")
                    }

                    Group {
                        if case .wrong(let correction) = viewModel.answerFeedback {
                            Label(correction, systemImage: "xmark.circle.fill")
                                .font(.system(size: 11, weight: .black, design: .rounded))
                                .foregroundStyle(Color(red: 0.62, green: 0.04, blue: 0.06))
                        } else if case .correct = viewModel.answerFeedback {
                            Label("CORRECT!", systemImage: "checkmark.circle.fill")
                                .font(.system(size: 11, weight: .black, design: .rounded))
                                .foregroundStyle(Color(red: 0.02, green: 0.38, blue: 0.11))
                        } else {
                            Text("Type answer & tap ENTER")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(Color(red: 0.04, green: 0.22, blue: 0.46))
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
                }
                .frame(maxWidth: .infinity)

                if viewModel.usesLives {
                    VStack(spacing: 4) {
                        Text("LIVES")
                            .font(.system(size: 11, weight: .black, design: .rounded))
                            .foregroundStyle(Color(red: 0.05, green: 0.24, blue: 0.50))
                        let rows = viewModel.maxLives > 3 ? [Array(0..<3), Array(3..<viewModel.maxLives)] : [Array(0..<max(1, viewModel.maxLives))]
                        VStack(spacing: 3) {
                            ForEach(0..<rows.count, id: \.self) { r in
                                HStack(spacing: 3) {
                                    ForEach(rows[r], id: \.self) { idx in
                                        let alive = idx < viewModel.remainingLives
                                        Image(systemName: alive ? "heart.fill" : "heart")
                                            .font(.system(size: 13.5, weight: .black))
                                            .foregroundStyle(alive ? Color(red: 0.86, green: 0.14, blue: 0.20) : Color(red: 0.05, green: 0.24, blue: 0.50).opacity(0.28))
                                    }
                                }
                            }
                        }
                    }
                    .frame(width: 72, height: 76)
                    .background(Color.white.opacity(0.86), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white, lineWidth: 1.5)
                    )
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(viewModel.remainingLives) of \(viewModel.maxLives) lives remaining")
                    .accessibilityIdentifier("mathletics.timerBadge")
                } else {
                    MathleticsAnalogStopwatch(
                        fallbackRemainingSeconds: viewModel.remainingSeconds,
                        totalSeconds: viewModel.maxDurationSeconds,
                        raceStartMonotonicSeconds: viewModel.raceStartMonotonicSeconds,
                        isRunning: viewModel.phase == .playing && !viewModel.isSoloClockPaused,
                        isMotionOff: motionOff
                    )
                    .frame(width: 72, height: 76)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Timer \(Int(ceil(viewModel.remainingSeconds))) seconds")
                    .accessibilityIdentifier("mathletics.timerBadge")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Live Race Track Panel (Strictly Only Joined Players, SE-Safe Layout, Isolated Runner Timeline)

    private var raceTrackAccessibilityValue: String {
        let sorted = viewModel.standings.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.wrongCount != rhs.wrongCount { return lhs.wrongCount < rhs.wrongCount }
            return lhs.playerId < rhs.playerId
        }
        let localScore = viewModel.localProgress?.score ?? viewModel.engine.score
        let rank = (sorted.firstIndex(where: { $0.playerId == viewModel.localPlayerId }) ?? 0) + 1
        if viewModel.mode == .solo {
            return "Score \(localScore), track scale \(viewModel.trackMaxScore)"
        }
        return "Rank \(rank) of \(max(1, sorted.count)), score \(localScore)"
    }

    private var liveRaceTrackPanel: some View {
        let trackMax = max(10, viewModel.trackMaxScore)
        let players = viewModel.standings
        let motionOff = isMotionOff
        let isPlaying = (viewModel.phase == .playing && !viewModel.isSoloClockPaused)

        return GeometryReader { geo in
            let profileColW: CGFloat = min(132, max(112, geo.size.width * 0.33))
            let trackOriginX = profileColW + 10
            let trackW = max(76, geo.size.width - trackOriginX - 10)
            let isCompact = players.count >= 4 && geo.size.height < 304
            let rowGap: CGFloat = isCompact ? 6 : 8
            let footerH: CGFloat = 20
            let topPad: CGFloat = 8
            let bottomPad: CGFloat = 4
            let availableRowsH = max(44, geo.size.height - topPad - bottomPad - footerH)
            let fittedRowH: CGFloat = {
                guard players.count > 0 else { return 60 }
                let raw = (availableRowsH - rowGap * CGFloat(players.count - 1)) / CGFloat(players.count)
                return min(isCompact ? 54 : 62, max(44, floor(raw)))
            }()
            let neededRowsH = fittedRowH * CGFloat(players.count) + rowGap * CGFloat(max(0, players.count - 1))
            let needsScroll = players.count > 4 || neededRowsH > availableRowsH + 1

            ZStack {
                // Static rasterized vertical gridlines & checkered finish-line ribbon at trackMax
                MathleticsTrackGridCanvas(trackOriginX: trackOriginX, trackW: trackW)
                    .allowsHitTesting(false)

                VStack(spacing: 0) {
                    if !needsScroll {
                        VStack(spacing: rowGap) {
                            ForEach(Array(players.enumerated()), id: \.element.playerId) { idx, player in
                                raceLaneRow(
                                    player: player,
                                    laneIndex: idx,
                                    profileColW: profileColW,
                                    rowHeight: fittedRowH,
                                    trackMax: trackMax,
                                    compact: isCompact || fittedRowH < 56,
                                    isPlaying: isPlaying,
                                    isMotionOff: motionOff
                                )
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 6)
                        .padding(.top, topPad)
                    } else {
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(spacing: 6) {
                                ForEach(Array(players.enumerated()), id: \.element.playerId) { idx, player in
                                    raceLaneRow(
                                        player: player,
                                        laneIndex: idx,
                                        profileColW: profileColW,
                                        rowHeight: 50,
                                        trackMax: trackMax,
                                        compact: true,
                                        isPlaying: isPlaying,
                                        isMotionOff: motionOff
                                    )
                                }
                            }
                            .padding(.horizontal, 6)
                            .padding(.top, topPad)
                        }
                    }

                    // Bottom scale tick labels aligned to gridlines (11pt floor)
                    HStack(spacing: 0) {
                        Spacer().frame(width: trackOriginX - 4)
                        HStack {
                            ForEach(0...5, id: \.self) { step in
                                let val = (trackMax * step) / 5
                                Text("\(val)")
                                    .font(.system(size: 11, weight: .black, design: .monospaced))
                                    .monospacedDigit()
                                    .minimumScaleFactor(0.78)
                                    .lineLimit(1)
                                    .foregroundStyle(Color(red: 0.04, green: 0.24, blue: 0.50).opacity(0.86))
                                if step < 5 { Spacer(minLength: 2) }
                            }
                        }
                        .padding(.trailing, 8)
                    }
                    .frame(height: footerH)
                    .padding(.bottom, bottomPad)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.white.opacity(0.22))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.white.opacity(0.74), lineWidth: 1.5)
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Mathletics Live Race Track")
            .accessibilityValue(raceTrackAccessibilityValue)
            .accessibilityIdentifier("mathletics.raceTrack")
        }
        .frame(minHeight: 112)
    }

    private func raceLaneRow(
        player: MathleticsPlayerProgress,
        laneIndex: Int,
        profileColW: CGFloat,
        rowHeight: CGFloat,
        trackMax: Int,
        compact: Bool,
        isPlaying: Bool,
        isMotionOff: Bool
    ) -> some View {
        let isLocal = (player.playerId == viewModel.localPlayerId)
        let avatarSize: CGFloat = compact ? 26 : 34
        let progressFrac = min(1.0, Double(player.score) / Double(max(1, trackMax)))
        let lanePalette = Self.laneColors[laneIndex % Self.laneColors.count]

        return HStack(spacing: 8) {
            // Left frosted player card
            HStack(spacing: 5) {
                Image(uiImage: CharacterPortraitCache.portrait(for: player.character))
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: avatarSize, height: avatarSize)
                    .padding(2)
                    .background(Color.white.opacity(0.82), in: Circle())
                    .overlay(Circle().stroke(lanePalette.bottom, lineWidth: 1.6))

                VStack(alignment: .leading, spacing: 0.5) {
                    Text(player.displayName)
                        .font(.system(size: compact ? 11.5 : 12, weight: .black, design: .rounded))
                        .foregroundStyle(isLocal ? Color(red: 1.0, green: 0.94, blue: 0.34) : .white)
                        .shadow(color: Color(red: 0.04, green: 0.22, blue: 0.48).opacity(0.88), radius: 1, y: 1)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    Text("Score: \(player.score)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color(red: 0.04, green: 0.22, blue: 0.46))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    if player.wrongCount > 0 && rowHeight >= 50 {
                        Text(player.wrongCount <= 3 ? String(repeating: "✕", count: player.wrongCount) : "✕\(player.wrongCount)")
                            .font(.system(size: 11, weight: .black, design: .rounded))
                            .foregroundStyle(Color(red: 0.78, green: 0.08, blue: 0.10))
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(width: profileColW, height: rowHeight)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isLocal ? 0.58 : 0.44),
                                Color(red: 0.46, green: 0.86, blue: 1.0).opacity(0.54)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(isLocal ? Color(red: 1.0, green: 0.92, blue: 0.30) : Color.white.opacity(0.88), lineWidth: isLocal ? 2.0 : 1.3)
            )

            // Right glossy pointed chevron arrow progress bar + isolated runner animation
            GeometryReader { barGeo in
                let showRunner = !compact || barGeo.size.width > 158
                let runnerReserve: CGFloat = showRunner ? 34 : 0
                let minBarW: CGFloat = 52
                let maxBarW = max(minBarW, barGeo.size.width - runnerReserve)
                let targetW = max(minBarW, minBarW + (maxBarW - minBarW) * CGFloat(progressFrac))
                let barH = max(32, rowHeight - 8)

                ZStack(alignment: .leading) {
                    ChevronArrowBarShape(tipLength: 13)
                        .fill(
                            LinearGradient(
                                colors: [lanePalette.top, lanePalette.bottom],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            ChevronArrowBarShape(tipLength: 13)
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
                            ChevronBarShimmerOverlay(
                                trigger: viewModel.trackScaleBumpTrigger,
                                isMotionOff: isMotionOff
                            )
                            .clipShape(ChevronArrowBarShape(tipLength: 13))
                        )
                        .overlay(
                            ChevronArrowBarShape(tipLength: 13)
                                .stroke(Color.white.opacity(0.62), lineWidth: 1.2)
                        )
                        .shadow(color: lanePalette.bottom.opacity(0.35), radius: 3, y: 2)
                        .frame(width: targetW, height: barH)
                        .overlay(alignment: .trailing) {
                            Text("\(player.score)")
                                .font(.system(size: compact ? 14.5 : 17.5, weight: .black, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .shadow(color: Color.black.opacity(0.45), radius: 1.5, y: 1)
                                .contentTransition(isMotionOff ? .identity : .numericText())
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .padding(.trailing, 14)
                        }
                        .animation(isMotionOff ? nil : .spring(response: 0.22, dampingFraction: 0.72), value: targetW)

                    if showRunner {
                        let runnerX = min(barGeo.size.width - 17, targetW + 15)
                        MathleticsRunnerSpriteView(
                            character: player.character,
                            laneIndex: laneIndex,
                            score: player.score,
                            progressFrac: progressFrac,
                            barHeight: barH,
                            compact: compact,
                            isPlaying: isPlaying,
                            isMotionOff: isMotionOff,
                            lastCorrectAt: isLocal ? viewModel.lastCorrectAtMonotonic : 0,
                            lastWrongAt: isLocal ? viewModel.lastWrongAtMonotonic : 0
                        )
                        .offset(x: runnerX - 22)
                        .allowsHitTesting(false)
                        .animation(isMotionOff ? nil : .spring(response: 0.22, dampingFraction: 0.72), value: runnerX)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .frame(height: rowHeight)
        }
    }

    private static let laneColors: [(top: Color, bottom: Color)] = [
        (Color(red: 0.24, green: 0.64, blue: 1.00), Color(red: 0.06, green: 0.36, blue: 0.90)),
        (Color(red: 0.74, green: 0.44, blue: 1.00), Color(red: 0.48, green: 0.16, blue: 0.90)),
        (Color(red: 0.34, green: 0.88, blue: 0.20), Color(red: 0.08, green: 0.58, blue: 0.06)),
        (Color(red: 1.00, green: 0.86, blue: 0.18), Color(red: 0.84, green: 0.58, blue: 0.02)),
        (Color(red: 1.00, green: 0.48, blue: 0.42), Color(red: 0.86, green: 0.18, blue: 0.18)),
        (Color(red: 0.18, green: 0.86, blue: 0.82), Color(red: 0.04, green: 0.56, blue: 0.58)),
        (Color(red: 1.00, green: 0.46, blue: 0.80), Color(red: 0.80, green: 0.14, blue: 0.56)),
        (Color(red: 0.44, green: 0.54, blue: 1.00), Color(red: 0.22, green: 0.26, blue: 0.82))
    ]

    // MARK: - Zero-Latency Glossy Number Pad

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
                    topColor: Color(red: 0.98, green: 0.40, blue: 0.38),
                    bottomColor: Color(red: 0.78, green: 0.15, blue: 0.18),
                    textColor: .white,
                    fontSize: 22,
                    resetToken: keypadResetToken
                ) {
                    viewModel.tapBackspace()
                }

                digitKey(0)

                ZeroLatencyPadKey(
                    label: "ENTER ↵",
                    accessibilityLabel: "Enter",
                    accessibilityId: "mathletics.key.enter",
                    topColor: Color(red: 0.22, green: 0.82, blue: 0.22),
                    bottomColor: Color(red: 0.06, green: 0.56, blue: 0.09),
                    textColor: .white,
                    fontSize: 16,
                    resetToken: keypadResetToken
                ) {
                    viewModel.submitCurrentInput()
                }
                .opacity(viewModel.isWrongCooldownActive ? 0.76 : 1.0)
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(red: 0.08, green: 0.34, blue: 0.66).opacity(0.28))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.white.opacity(0.72), lineWidth: 1.5)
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
            textColor: Color(red: 0.05, green: 0.22, blue: 0.48),
            fontSize: 24,
            resetToken: keypadResetToken
        ) {
            viewModel.tapDigit(digit)
        }
    }

    private func disconnectOverlay(message: String) -> some View {
        ZStack {
            Color.black.opacity(0.72).ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(ArcadeTheme.stageAmber)
                Text(message)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Button {
                    viewModel.leaveMatch()
                    onExit()
                } label: {
                    Text("Back to Home")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(ArcadeTheme.stageInk)
                        .padding(.horizontal, 24)
                        .frame(minHeight: 48)
                }
                .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 13))
            }
            .padding(28)
            .consolePanel(cornerRadius: 24, fill: ArcadeTheme.surfaceRaised)
        }
    }
}

// MARK: - Static Rasterized Track Grid + Checkered Finish-Line Ribbon

private struct MathleticsTrackGridCanvas: View {
    let trackOriginX: CGFloat
    let trackW: CGFloat

    var body: some View {
        Canvas { context, size in
            let bottomY = max(12, size.height - 24)
            let gridCount = 5
            for i in 0..<gridCount {
                let gx = trackOriginX + trackW * CGFloat(i) / CGFloat(gridCount)
                var line = Path()
                line.move(to: CGPoint(x: gx, y: 6))
                line.addLine(to: CGPoint(x: gx, y: bottomY))
                context.stroke(line, with: .color(Color.white.opacity(0.58)), lineWidth: 1.4)
            }

            // Two-column checkered finish-line ribbon pinned at trackMax
            let ribbonX = trackOriginX + trackW - 4
            let cell: CGFloat = 5
            let rows = max(1, Int((bottomY - 6) / cell))
            for r in 0..<rows {
                let ry = 6 + CGFloat(r) * cell
                let ch = min(cell, bottomY - ry)
                for c in 0..<2 {
                    let isLight = ((r + c) % 2 == 0)
                    let rect = CGRect(x: ribbonX + CGFloat(c) * cell, y: ry, width: cell, height: ch)
                    context.fill(
                        Path(rect),
                        with: .color(isLight ? Color.white.opacity(0.84) : Color(red: 0.05, green: 0.24, blue: 0.50).opacity(0.55))
                    )
                }
            }
        }
        .drawingGroup()
    }
}

// MARK: - Isolated 30fps Runner Sprite with Surge-Squash, Confetti & Stumble Puff

private struct MathleticsRunnerSpriteView: View {
    let character: PlayableCharacter
    let laneIndex: Int
    let score: Int
    let progressFrac: Double
    let barHeight: CGFloat
    let compact: Bool
    let isPlaying: Bool
    let isMotionOff: Bool
    let lastCorrectAt: Double
    let lastWrongAt: Double

    var body: some View {
        let shouldPause = isMotionOff || !isPlaying
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: shouldPause)) { _ in
            let now = isMotionOff ? 0.0 : MonotonicClock.nowSeconds()
            let correctAge = lastCorrectAt > 0 ? (now - lastCorrectAt) : 99.0
            let wrongAge = lastWrongAt > 0 ? (now - lastWrongAt) : 99.0
            let isSurging = !isMotionOff && correctAge >= 0 && correctAge < 0.42
            let isStumbling = !isMotionOff && wrongAge >= 0 && wrongAge < 0.36

            let pose: CharacterAnimPose = {
                guard isPlaying else { return .idle }
                if isStumbling { return .eliminated }
                if isSurging { return .jumping }
                if progressFrac >= 0.92 { return .celebrating }
                return score > 0 ? .running : .idle
            }()

            let surgeU = isSurging ? (correctAge / 0.42) : 0.0
            let surgeAltitude = isSurging ? CGFloat(sin(surgeU * .pi) * 6.5) : 0
            let surgeVelY = isSurging ? cos(surgeU * .pi) * 1.4 : 0.0
            let surgeOffsetX = isSurging ? CGFloat(sin(surgeU * .pi) * 4.5) : 0
            let landingSquash = isStumbling ? (1.0 - wrongAge / 0.36) * 0.55 : 0.0

            Canvas { ctx, sz in
                if pose == .running && !isMotionOff {
                    let puffPhase = (now * 4.5 + Double(laneIndex) * 0.7).truncatingRemainder(dividingBy: 1.0)
                    CharacterSpriteRenderer.drawDustPuff(
                        context: &ctx,
                        center: CGPoint(x: sz.width * 0.24 - CGFloat(puffPhase * 6.0), y: sz.height - 5),
                        radius: CGFloat(3.0 + puffPhase * 2.5),
                        color: .white,
                        alpha: (1.0 - puffPhase) * 0.62
                    )
                }

                if isSurging {
                    CharacterSpriteRenderer.drawConfettiBurst(
                        context: &ctx,
                        origin: CGPoint(x: sz.width * 0.44, y: sz.height * 0.48),
                        progress: surgeU,
                        spreadRadius: 18,
                        count: 7,
                        seed: score &+ laneIndex &* 13
                    )
                }

                if isStumbling {
                    let stumbleU = wrongAge / 0.36
                    CharacterSpriteRenderer.drawDustPuff(
                        context: &ctx,
                        center: CGPoint(x: sz.width * 0.48, y: sz.height - 6),
                        radius: CGFloat(4.5 + stumbleU * 5.0),
                        color: Color(red: 1.0, green: 0.86, blue: 0.84),
                        alpha: (1.0 - stumbleU) * 0.78
                    )
                }

                CharacterSpriteRenderer.drawFullBody(
                    context: &ctx,
                    character: character,
                    footPoint: CGPoint(x: sz.width * 0.52 + surgeOffsetX, y: sz.height - 3 - surgeAltitude),
                    scale: compact ? 0.33 : 0.40,
                    facingRight: true,
                    pose: pose,
                    time: now + Double(laneIndex) * 0.45,
                    altitude: surgeAltitude,
                    velocityY: surgeVelY,
                    landingSquash: landingSquash
                )
            }
            .frame(width: 44, height: barHeight + 6)
        }
    }
}

// MARK: - Chevron Bar Rescale Shimmer Sweep

private struct ChevronBarShimmerOverlay: View {
    let trigger: Int
    let isMotionOff: Bool

    @State private var sweepProgress: CGFloat = -0.45
    @State private var shimmerOpacity: Double = 0.0

    var body: some View {
        GeometryReader { geo in
            if shimmerOpacity > 0.01 {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [.clear, Color.white.opacity(0.65), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(28, geo.size.width * 0.34), height: geo.size.height * 1.8)
                    .rotationEffect(.degrees(18))
                    .offset(x: sweepProgress * geo.size.width, y: -geo.size.height * 0.4)
                    .opacity(shimmerOpacity)
            }
        }
        .allowsHitTesting(false)
        .task(id: trigger) {
            guard trigger > 0, !isMotionOff else { return }
            var resetTx = Transaction()
            resetTx.disablesAnimations = true
            withTransaction(resetTx) {
                sweepProgress = -0.45
                shimmerOpacity = 0.92
            }
            await Task.yield()
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.44)) {
                sweepProgress = 1.25
                shimmerOpacity = 0.0
            }
        }
    }
}

// MARK: - Metallic Silver & Blue Analog Stopwatch (Rasterized Static Dial + Isolated Sweep & Final-10s Urgency)

private struct MathleticsAnalogStopwatch: View {
    let fallbackRemainingSeconds: Double
    let totalSeconds: Double
    let raceStartMonotonicSeconds: Double
    let isRunning: Bool
    let isMotionOff: Bool

    var body: some View {
        let paused = isMotionOff || !isRunning
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: paused)) { _ in
            let clamped: Double = {
                guard isRunning, !isMotionOff, raceStartMonotonicSeconds > 0 else {
                    return max(0.0, fallbackRemainingSeconds)
                }
                let elapsed = max(0.0, MonotonicClock.nowSeconds() - raceStartMonotonicSeconds)
                return max(0.0, totalSeconds - elapsed)
            }()
            let whole = Int(ceil(clamped))
            let frac = totalSeconds > 0 ? max(0.0, min(1.0, clamped / totalSeconds)) : 0.0
            let handAngle = (1.0 - frac) * 2.0 * .pi - .pi / 2.0
            let isUrgent = whole <= 10 && whole > 0
            let beatFrac = isUrgent ? (Double(whole) - clamped) : 1.0 // 0.0 at start of each second -> 1.0 at end
            let wobbleDeg: Double = (isUrgent && isRunning && !isMotionOff && beatFrac < 0.24)
                ? sin((beatFrac / 0.24) * .pi * 2.0) * (1.0 - beatFrac / 0.24) * 4.0
                : 0.0

            ZStack {
                if isUrgent && isRunning && !isMotionOff {
                    Circle()
                        .stroke(ArcadeTheme.coral.opacity(max(0.0, (1.0 - beatFrac) * 0.72)), lineWidth: 2.6)
                        .frame(width: 60, height: 60)
                        .scaleEffect(1.0 + CGFloat(beatFrac) * 0.28)
                        .offset(y: 4)
                }

                StopwatchStaticDial()

                Canvas { context, size in
                    let cx = size.width * 0.5
                    let cy = size.height * 0.55
                    let r = min(size.width, size.height) * 0.42
                    let dialR = r * 0.80

                    var needle = Path()
                    needle.move(to: CGPoint(x: cx, y: cy))
                    needle.addLine(to: CGPoint(x: cx + CGFloat(cos(handAngle)) * (dialR * 0.76), y: cy + CGFloat(sin(handAngle)) * (dialR * 0.76)))
                    context.stroke(needle, with: .color(Color(red: 0.92, green: 0.14, blue: 0.12)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))

                    let label = Text("\(whole)")
                        .font(.system(size: 21, weight: .black, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isUrgent ? Color(red: 0.88, green: 0.10, blue: 0.12) : Color(red: 0.08, green: 0.24, blue: 0.48))
                    context.draw(label, at: CGPoint(x: cx, y: cy + 1))
                }
            }
            .rotationEffect(.degrees(wobbleDeg))
        }
    }
}

private struct StopwatchStaticDial: View {
    var body: some View {
        Canvas { context, size in
            let cx = size.width * 0.5
            let cy = size.height * 0.55
            let r = min(size.width, size.height) * 0.42

            let stem = CGRect(x: cx - 4.5, y: cy - r - 9, width: 9, height: 8)
            context.fill(Path(roundedRect: stem, cornerRadius: 2), with: .color(Color(red: 0.78, green: 0.84, blue: 0.90)))
            context.stroke(Path(roundedRect: stem, cornerRadius: 2), with: .color(Color(red: 0.25, green: 0.35, blue: 0.45)), lineWidth: 1.2)

            let cap = CGRect(x: cx - 9, y: cy - r - 13, width: 18, height: 6)
            context.fill(Path(roundedRect: cap, cornerRadius: 3), with: .color(Color(red: 0.86, green: 0.91, blue: 0.96)))
            context.stroke(Path(roundedRect: cap, cornerRadius: 3), with: .color(Color(red: 0.25, green: 0.35, blue: 0.45)), lineWidth: 1.2)

            let pusherCenter = CGPoint(x: cx + r * 0.72, y: cy - r * 0.72)
            context.fill(
                Path(ellipseIn: CGRect(x: pusherCenter.x - 4.5, y: pusherCenter.y - 4.5, width: 9, height: 9)),
                with: .color(Color(red: 0.80, green: 0.86, blue: 0.92))
            )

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

            for i in 0..<12 {
                let a = Double(i) * (.pi / 6.0)
                let innerTick = dialR * (i % 3 == 0 ? 0.72 : 0.82)
                var tick = Path()
                tick.move(to: CGPoint(x: cx + CGFloat(cos(a)) * innerTick, y: cy + CGFloat(sin(a)) * innerTick))
                tick.addLine(to: CGPoint(x: cx + CGFloat(cos(a)) * (dialR - 1.5), y: cy + CGFloat(sin(a)) * (dialR - 1.5)))
                context.stroke(tick, with: .color(Color(red: 0.30, green: 0.38, blue: 0.46)), lineWidth: i % 3 == 0 ? 1.8 : 1.0)
            }
        }
        .drawingGroup()
    }
}

// MARK: - Chevron Arrow Bar Shape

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

// MARK: - 0ms Touch-Down Number Pad Key (Deadlock-Free Cancellation Handling)

private struct ZeroLatencyPadKey: View {
    let label: String
    let accessibilityLabel: String
    let accessibilityId: String
    let topColor: Color
    let bottomColor: Color
    let textColor: Color
    let fontSize: CGFloat
    let resetToken: Int
    let onTouchDown: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @GestureState private var isDragActive = false
    @State private var isPressed = false

    private var isMotionOff: Bool {
        ArcadeTheme.isUITestQuiesce || reduceMotion
    }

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
                        .stroke(Color.white.opacity(0.85), lineWidth: 1.3)
                )
                .shadow(
                    color: Color(red: 0.04, green: 0.22, blue: 0.44).opacity(isPressed ? 0.14 : 0.28),
                    radius: isPressed ? 2 : 5,
                    y: isPressed ? 1 : 3
                )

            Text(label)
                .font(.system(size: fontSize, weight: .black, design: .rounded))
                .foregroundStyle(textColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 46)
        .scaleEffect(isPressed && !isMotionOff ? 0.95 : 1.0)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($isDragActive) { _, state, _ in
                    state = true
                }
                .onChanged { _ in
                    guard !isPressed else { return }
                    isPressed = true
                    onTouchDown()
                }
                .onEnded { _ in
                    isPressed = false
                }
        )
        .onChange(of: isDragActive) { _, active in
            if !active { isPressed = false }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active { isPressed = false }
        }
        .onChange(of: resetToken) { _, _ in
            isPressed = false
        }
        .onDisappear {
            isPressed = false
        }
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
