import SwiftUI

/// Retro handheld-inspired Wanted! stage:
/// Top amber-gold WANTED poster + live multiplayer strip + bottom Metal-backed dark theater crowd stage.
public struct WantedGameView: View {
    @ObservedObject var viewModel: WantedViewModel
    let onExit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @GestureState private var isBoardDragActive = false
    @State private var showExitConfirm = false
    @State private var activeTouchProcessed = false
    @State private var boardRevealed = false
    @State private var timerPulseScale: CGFloat = 1.0
    @State private var penaltyToastOpacity: Double = 0.0
    @State private var penaltyToastOffsetY: CGFloat = 0.0

    public init(viewModel: WantedViewModel, onExit: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onExit = onExit
    }

    private var isMotionOff: Bool {
        ArcadeTheme.isUITestQuiesce || reduceMotion
    }

    private var isRevealing: Bool {
        if case .roundReveal = viewModel.phase { return true }
        return false
    }

    private var isTimeoutReveal: Bool {
        if case .roundReveal(let banner) = viewModel.phase { return banner.timedOut }
        return false
    }

    private var isInLeadIn: Bool {
        if case .readyLeadIn = viewModel.phase { return true }
        return false
    }

    private var boardHasDarkness: Bool {
        viewModel.board?.levelSpec.enableSpotlightDarkness ?? false
    }

    private var displayedRemainingSeconds: Double {
        let clamped = max(0.0, viewModel.remainingSeconds)
        return clamped <= 0.001 ? 0.0 : ceil(clamped * 10.0) / 10.0
    }

    private var urgentTickSecond: Int {
        guard case .playing = viewModel.phase, viewModel.remainingSeconds <= 5.0 else { return 0 }
        return max(0, Int(ceil(viewModel.remainingSeconds)))
    }

    public var body: some View {
        ZStack {
            ArcadeTheme.void
                .ignoresSafeArea()

            if case .finished = viewModel.phase {
                WantedResultsView(
                    viewModel: viewModel,
                    onPlayAgain: {
                        guard case .finished = viewModel.phase else { return }
                        if viewModel.mode == .soloArcade {
                            viewModel.startSoloArcade(config: viewModel.activeConfig)
                        } else if viewModel.isHost {
                            viewModel.startMultiplayerAsHost()
                        }
                    },
                    onExit: {
                        viewModel.leaveMatch()
                        onExit()
                    }
                )
                .transition(isMotionOff ? .identity : .opacity.combined(with: .scale(scale: 0.96)))
            } else {
                VStack(spacing: 0) {
                    wantedPosterHeader
                    if viewModel.mode != .soloArcade {
                        liveMultiplayerStrip
                    }
                    crowdArenaStage
                }
            }

            if let disconnectMessage = viewModel.disconnectBanner {
                disconnectOverlay(message: disconnectMessage)
            }
        }
        .statusBarHidden(true)
        .defersSystemGestures(on: .bottom)
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active {
                activeTouchProcessed = false
            }
            viewModel.handleScenePhase(newPhase)
        }
        .onChange(of: showExitConfirm) { _, showing in
            if showing {
                activeTouchProcessed = false
            }
            viewModel.setSoloExitDialogPresented(showing)
        }
        .onChange(of: viewModel.phase) { _, newPhase in
            activeTouchProcessed = false
            if case .finished = newPhase {
                showExitConfirm = false
            } else if case .playing = newPhase {
                if isMotionOff {
                    boardRevealed = true
                } else {
                    boardRevealed = false
                    withAnimation(.easeOut(duration: 0.16)) {
                        boardRevealed = true
                    }
                }
            } else if case .readyLeadIn = newPhase {
                boardRevealed = false
            }
        }
        .onAppear {
            if case .playing = viewModel.phase {
                boardRevealed = true
            }
        }
        .onDisappear {
            activeTouchProcessed = false
        }
        .confirmationDialog("Leave this match?", isPresented: $showExitConfirm, titleVisibility: .visible) {
            Button("Leave Match", role: .destructive) {
                viewModel.leaveMatch()
                onExit()
            }
            Button("Keep Playing", role: .cancel) {}
        }
    }

    // MARK: - Top Poster Header

    private var wantedPosterHeader: some View {
        let posterInk = Color(red: 0.14, green: 0.06, blue: 0.01)
        let posterMutedInk = Color(red: 0.24, green: 0.11, blue: 0.02)

        return VStack(spacing: 6) {
            // Top HUD row: Exit (44x44 touch target), Level & mode pill, Score
            HStack(spacing: 6) {
                Button {
                    showExitConfirm = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13.5, weight: .black))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Color.black.opacity(0.38), in: Circle())
                        .overlay(Circle().stroke(Color.white.opacity(0.20), lineWidth: 1))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .padding(.leading, -6)
                .accessibilityLabel("Leave match")
                .accessibilityIdentifier("wanted.exitButton")
                .layoutPriority(2)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text("LV.\(viewModel.currentLevel)")
                            .font(.system(size: 13.5, weight: .black))
                            .fontWidth(.condensed)
                            .monospacedDigit()
                            .foregroundStyle(posterInk)
                            .fixedSize(horizontal: true, vertical: false)
                        if let title = viewModel.board?.levelSpec.title {
                            Text(title)
                                .font(.system(size: 11, weight: .heavy))
                                .foregroundStyle(ArcadeTheme.stageWhite)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color(red: 0.14, green: 0.08, blue: 0.02).opacity(0.82), in: Capsule())
                        }
                    }
                    if viewModel.mode != .soloArcade {
                        Text("Round \(viewModel.currentRoundNumber) / \(viewModel.totalRounds)")
                            .font(.system(size: 11, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(posterMutedInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("wanted.levelHeader")

                Spacer(minLength: 4)

                // Score & Streak Pill
                if let me = viewModel.localStats {
                    HStack(spacing: 5) {
                        if me.currentStreak >= 2 {
                            HStack(spacing: 2) {
                                Image(systemName: "flame.fill")
                                    .font(.system(size: 11, weight: .bold))
                                Text("\(me.currentStreak)x")
                                    .font(.system(size: 12, weight: .black))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(ArcadeTheme.gold)
                        }
                        Text("\(me.score)")
                            .font(.system(size: 15, weight: .black, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(ArcadeTheme.stageWhite)
                            .contentTransition(isMotionOff ? .identity : .numericText())
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.46), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("wanted.scorePill")
                    .layoutPriority(2)
                }
            }
            .padding(.horizontal, 14)

            // Center WANTED Poster Portrait Frame
            HStack(spacing: 10) {
                // Left timer / lives column
                VStack(spacing: 2) {
                    if viewModel.usesLives {
                        Text("LIVES")
                            .font(.system(size: 11, weight: .black))
                            .foregroundStyle(posterMutedInk)
                        HStack(spacing: 3) {
                            ForEach(0..<max(1, viewModel.maxLives), id: \.self) { idx in
                                let alive = idx < viewModel.remainingLives
                                Image(systemName: alive ? "heart.fill" : "heart")
                                    .font(.system(size: viewModel.maxLives >= 5 ? 12 : 15, weight: .black))
                                    .foregroundStyle(alive ? Color(red: 0.78, green: 0.08, blue: 0.08) : posterMutedInk.opacity(0.32))
                            }
                        }
                        .frame(minHeight: 28)
                    } else {
                        Text("TIME")
                            .font(.system(size: 11, weight: .black))
                            .foregroundStyle(posterMutedInk)
                        Text(String(format: "%.1f", displayedRemainingSeconds))
                            .font(.system(size: 24, weight: .black, design: .monospaced))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.76)
                            .foregroundStyle(
                                viewModel.remainingSeconds <= 5.0
                                    ? Color(red: 0.72, green: 0.05, blue: 0.05)
                                    : posterInk
                            )
                            .scaleEffect(timerPulseScale)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if penaltyToastOpacity > 0.01 {
                        Text("-3s")
                            .font(.system(size: 11.5, weight: .black, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(red: 0.78, green: 0.08, blue: 0.08), in: Capsule())
                            .shadow(color: Color.black.opacity(0.28), radius: 3, y: 1)
                            .offset(x: 4, y: -6 + penaltyToastOffsetY)
                            .opacity(penaltyToastOpacity)
                            .allowsHitTesting(false)
                    }
                }
                .task(id: urgentTickSecond) {
                    guard urgentTickSecond >= 1, !isMotionOff else {
                        timerPulseScale = 1.0
                        return
                    }
                    timerPulseScale = 1.13
                    withAnimation(.easeOut(duration: 0.28)) {
                        timerPulseScale = 1.0
                    }
                }
                .task(id: viewModel.lastTimerPenaltyAtMonotonic) {
                    guard viewModel.lastTimerPenaltyAtMonotonic > 0 else { return }
                    var resetTx = Transaction()
                    resetTx.disablesAnimations = true
                    withTransaction(resetTx) {
                        penaltyToastOpacity = 1.0
                        penaltyToastOffsetY = 0.0
                    }
                    if !isMotionOff {
                        withAnimation(.easeOut(duration: 0.62)) {
                            penaltyToastOffsetY = -16.0
                            penaltyToastOpacity = 0.0
                        }
                    } else {
                        try? await Task.sleep(nanoseconds: 550_000_000)
                        guard !Task.isCancelled else { return }
                        penaltyToastOpacity = 0.0
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("wanted.timerBox")

                // Iconic Wanted Portrait Frame
                VStack(spacing: 3) {
                    HStack(spacing: 5) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 8.5, weight: .bold))
                            .accessibilityHidden(true)
                        Text("WANTED")
                            .font(.system(size: 15, weight: .black))
                            .fontWidth(.condensed)
                            .tracking(1.6)
                            .lineLimit(1)
                        Image(systemName: "star.fill")
                            .font(.system(size: 8.5, weight: .bold))
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(posterInk)

                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(
                                RadialGradient(
                                    colors: [
                                        Color(red: 0.16, green: 0.13, blue: 0.20),
                                        Color(red: 0.07, green: 0.06, blue: 0.10)
                                    ],
                                    center: .center,
                                    startRadius: 6,
                                    endRadius: 56
                                )
                            )
                            .frame(width: 88, height: 88)
                            .overlay(
                                RoundedRectangle(cornerRadius: 11.5, style: .continuous)
                                    .stroke(ArcadeTheme.gold.opacity(0.28), lineWidth: 1)
                                    .padding(4)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(Color(red: 0.22, green: 0.10, blue: 0.02), lineWidth: 3.5)
                            )
                            .overlay(portraitCornerRivets)
                            .shadow(color: .black.opacity(0.36), radius: 6, y: 3)

                        if !isInLeadIn, let asset = viewModel.targetAsset {
                            Image(uiImage: viewModel.faceStore.image(for: asset))
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .frame(width: 78, height: 78)
                                .id(asset.id)
                                .transition(isMotionOff ? .identity : .scale(scale: 0.80).combined(with: .opacity))
                        } else if isInLeadIn {
                            Text("?")
                                .font(.system(size: 38, weight: .black))
                                .fontWidth(.condensed)
                                .foregroundStyle(Color(red: 1.0, green: 0.84, blue: 0.34).opacity(0.78))
                                .transition(isMotionOff ? .identity : .opacity)
                        }
                    }
                    .animation(isMotionOff ? nil : .spring(response: 0.24, dampingFraction: 0.72), value: isInLeadIn)
                    .animation(isMotionOff ? nil : .spring(response: 0.24, dampingFraction: 0.72), value: viewModel.targetAsset?.id)
                }
                .fixedSize()
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("wanted.portraitFrame")

                // Right side: High Score or Ping Indicator
                VStack(spacing: 2) {
                    if viewModel.mode == .soloArcade {
                        Text("BEST")
                            .font(.system(size: 11, weight: .black))
                            .foregroundStyle(posterMutedInk)
                        Text("\(max(viewModel.soloHighScore, viewModel.localStats?.score ?? 0))")
                            .font(.system(size: 17, weight: .black, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(posterInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    } else {
                        Text("PING")
                            .font(.system(size: 11, weight: .black))
                            .foregroundStyle(posterMutedInk)
                        let pingText = viewModel.isHost
                            ? "HOST"
                            : (viewModel.p2pSession.clockSyncState.isSynced
                               ? "\(viewModel.p2pSession.clockSyncState.bestRttMs)ms"
                               : "SYNC")
                        Text(pingText)
                            .font(.system(size: 14, weight: .black, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(Color(red: 0.04, green: 0.28, blue: 0.09))
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("wanted.rightStatBox")
            }
            .padding(.horizontal, 12)

            // Slim countdown progress bar along bottom edge of poster (timed mode only)
            if !viewModel.usesLives {
                GeometryReader { geo in
                    let fraction = max(0, min(1, viewModel.remainingSeconds / max(1, viewModel.maxTimerSeconds)))
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.black.opacity(0.28))
                        Capsule()
                            .fill(viewModel.remainingSeconds <= 5.0 ? Color(red: 0.80, green: 0.08, blue: 0.08) : Color.white)
                            .frame(width: geo.size.width * fraction)
                            .animation(isMotionOff ? nil : .linear(duration: 0.10), value: fraction)
                    }
                }
                .frame(height: 5)
                .padding(.horizontal, 16)
            }
        }
        .padding(.top, 2)
        .padding(.bottom, 9)
        .background {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.96, green: 0.72, blue: 0.22),
                        Color(red: 0.84, green: 0.53, blue: 0.11)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                RadialGradient(
                    colors: [
                        Color(red: 1.0, green: 0.94, blue: 0.66).opacity(0.62),
                        Color.clear
                    ],
                    center: .center,
                    startRadius: 10,
                    endRadius: 185
                )
                StageFilmGrainOverlay(opacity: 0.045)
            }
            .ignoresSafeArea(edges: .top)
        }
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color(red: 0.32, green: 0.18, blue: 0.04))
                .frame(height: 2.5)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("wanted.posterHeader")
    }

    private var portraitCornerRivets: some View {
        let rivet = Circle()
            .fill(ArcadeTheme.gold.opacity(0.55))
            .frame(width: 3.5, height: 3.5)
        return VStack {
            HStack { rivet; Spacer(); rivet }
            Spacer()
            HStack { rivet; Spacer(); rivet }
        }
        .padding(7)
        .allowsHitTesting(false)
    }

    // MARK: - Live Multiplayer Scoreboard Strip

    private var liveMultiplayerStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(viewModel.standings.enumerated()), id: \.element.id) { index, stat in
                    HStack(spacing: 5) {
                        if index == 0 {
                            Image(systemName: "crown.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(ArcadeTheme.gold)
                                .accessibilityHidden(true)
                        } else {
                            Text("#\(index + 1)")
                                .font(.system(size: 11, weight: .black, design: .monospaced))
                                .monospacedDigit()
                        }
                        Text(stat.displayName)
                            .font(.system(size: 12, weight: .bold))
                            .lineLimit(1)
                        Text("\(stat.score)")
                            .font(.system(size: 12, weight: .black, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(ArcadeTheme.gold)
                    }
                    .foregroundStyle(ArcadeTheme.stageWhite)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        stat.playerId == viewModel.localPlayerId
                            ? Color(red: 0.20, green: 0.44, blue: 0.90).opacity(0.58)
                            : Color.white.opacity(0.10),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .stroke(
                                stat.playerId == viewModel.localPlayerId ? Color.white.opacity(0.45) : Color.clear,
                                lineWidth: 1
                            )
                    )
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        }
        .background(Color(red: 0.08, green: 0.09, blue: 0.13))
    }

    // MARK: - Bottom Theater Crowd Stage

    private var crowdArenaStage: some View {
        GeometryReader { outerGeo in
            let fitted = fittedBoardSize(in: outerGeo.size)
            ZStack {
                ArcadeTheme.void

                if let board = viewModel.board {
                    let isStationaryActive = board.levelSpec.isStationary && !isRevealing
                    let hasActiveFX = !viewModel.tapEffects.isEmpty || viewModel.lastWrongEntityIndex != nil
                    let pauseTimeline = ArcadeTheme.isUITestQuiesce
                        || viewModel.isSoloPaused
                        || (isStationaryActive && !hasActiveFX)
                    let cadence: Double? = isRevealing ? nil : (1.0 / 60.0)

                    ZStack {
                        theaterStageBackdrop

                        if !isInLeadIn {
                            if isStationaryActive {
                                WantedStaticCrowdCanvas(
                                    board: board,
                                    activeDeck: viewModel.activeDeck,
                                    faceStore: viewModel.faceStore,
                                    hiddenEntityIndex: viewModel.lastWrongEntityIndex
                                )
                                .drawingGroup()
                            }

                            TimelineView(.animation(minimumInterval: cadence, paused: pauseTimeline)) { _ in
                                let nowMono = MonotonicClock.nowSeconds()
                                let elapsed = viewModel.boardElapsedSeconds(atMonotonicSeconds: nowMono)
                                let revealAge = max(0.0, nowMono - viewModel.revealStartMonotonic)

                                Canvas { context, size in
                                    renderDynamicLayer(
                                        context: &context,
                                        size: size,
                                        board: board,
                                        elapsed: elapsed,
                                        isStationaryCached: isStationaryActive,
                                        isRevealing: isRevealing,
                                        isTimeout: isTimeoutReveal,
                                        revealAge: revealAge,
                                        nowMono: nowMono
                                    )
                                }
                            }
                        }
                    }
                    .scaleEffect((!isInLeadIn && !boardRevealed && !isRevealing && !isMotionOff) ? 0.94 : 1.0)
                    .opacity((!isInLeadIn && !boardRevealed && !isRevealing && !isMotionOff) ? 0.0 : 1.0)
                    .blur(radius: viewModel.isSoloPaused ? 16 : 0)
                    .frame(width: fitted.width, height: fitted.height)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(
                                viewModel.isTapLockedOut ? ArcadeTheme.coral.opacity(0.90) : Color.white.opacity(0.14),
                                lineWidth: viewModel.isTapLockedOut ? 2.5 : 1.0
                            )
                    )
                    .shadow(color: Color.black.opacity(0.55), radius: 14, y: 6)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .updating($isBoardDragActive) { _, state, _ in
                                state = true
                            }
                            .onChanged { value in
                                guard !activeTouchProcessed else { return }
                                activeTouchProcessed = true
                                let nx = Double(value.location.x / max(1, fitted.width))
                                let ny = Double(value.location.y / max(1, fitted.height))
                                if nx >= 0 && nx <= 1 && ny >= 0 && ny <= 1 {
                                    viewModel.handleBoardTap(normalizedX: nx, normalizedY: ny)
                                }
                            }
                            .onEnded { _ in
                                activeTouchProcessed = false
                            }
                    )
                    .onChange(of: isBoardDragActive) { _, active in
                        if !active { activeTouchProcessed = false }
                    }
                    .modifier(ShakeEffect(amount: isMotionOff ? 0 : 9, animatableData: CGFloat(viewModel.shakeTrigger)))
                    .animation(isMotionOff ? nil : .easeOut(duration: 0.30), value: viewModel.shakeTrigger)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Wanted Crowd Arena")
                    .accessibilityAddTraits(.allowsDirectInteraction)
                    .accessibilityIdentifier("wanted.arenaCanvas")
                }

                // Ready Lead-In Title / 3-2-1-GO Countdown Overlay
                if case .readyLeadIn(let level, let title) = viewModel.phase {
                    if viewModel.isInitialCountdown {
                        GameCountdownOverlay(
                            title: "WANTED! · LEVEL \(level)",
                            subtitle: boardHasDarkness ? "Watch the spotlights." : "Spot the wanted face fast.",
                            accentColor: ArcadeTheme.gold,
                            countdownNumber: viewModel.countdownNumber
                        )
                    } else {
                        VStack(spacing: 6) {
                            Text("Level \(level)")
                                .font(.system(size: 13, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(ArcadeTheme.gold)
                            Text(title)
                                .font(.system(size: 32, weight: .black))
                                .fontWidth(.condensed)
                                .foregroundStyle(ArcadeTheme.stageWhite)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                            if boardHasDarkness {
                                Label("Watch the spotlights", systemImage: "flashlight.on.fill")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(ArcadeTheme.gold)
                            }
                        }
                        .padding(.horizontal, 28)
                        .padding(.vertical, 20)
                        .background(ArcadeTheme.surfaceRaised.opacity(0.95), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .stroke(ArcadeTheme.gold.opacity(0.55), lineWidth: 1.5)
                        )
                        .shadow(color: Color.black.opacity(0.48), radius: 18, y: 8)
                        .allowsHitTesting(false)
                        .transition(isMotionOff ? .identity : .scale(scale: 0.92).combined(with: .opacity))
                    }
                } else if viewModel.showGoFlash {
                    GameCountdownOverlay(
                        title: "WANTED!",
                        subtitle: "Find it!",
                        accentColor: ArcadeTheme.gold,
                        countdownNumber: 0
                    )
                }

                if viewModel.isSoloPaused && !showExitConfirm {
                    Label("Paused", systemImage: "pause.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(ArcadeTheme.stageWhite)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(ArcadeTheme.surfaceRaised.opacity(0.92), in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 1))
                        .shadow(color: Color.black.opacity(0.45), radius: 12, y: 4)
                        .allowsHitTesting(false)
                }

                // Freeze-Frame Reveal Banner
                if case .roundReveal(let banner) = viewModel.phase {
                    VStack {
                        Spacer()
                        roundRevealCard(banner)
                            .padding(.horizontal, 18)
                            .padding(.bottom, 22)
                    }
                    .allowsHitTesting(false)
                    .transition(isMotionOff ? .identity : .move(edge: .bottom).combined(with: .opacity))
                }

                // Anti-spam lockout pill in multiplayer
                if viewModel.isTapLockedOut {
                    VStack {
                        Text("Wrong face · cooldown")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(Color(red: 0.80, green: 0.14, blue: 0.14).opacity(0.92), in: Capsule())
                            .shadow(color: Color.black.opacity(0.35), radius: 6, y: 2)
                            .padding(.top, 12)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var theaterStageBackdrop: some View {
        ZStack {
            RadialGradient(
                colors: [
                    Color(red: 0.08, green: 0.09, blue: 0.15),
                    Color(red: 0.03, green: 0.03, blue: 0.06),
                    Color(red: 0.015, green: 0.015, blue: 0.025)
                ],
                center: UnitPoint(x: 0.5, y: 0.42),
                startRadius: 16,
                endRadius: 340
            )
            // Soft velvet side-curtain edge vignette framing the stage
            HStack(spacing: 0) {
                LinearGradient(
                    colors: [Color.black.opacity(0.52), Color.clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 28)
                Spacer()
                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.52)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 28)
            }
            LinearGradient(
                colors: [Color.black.opacity(0.36), Color.clear, Color.black.opacity(0.42)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .allowsHitTesting(false)
    }

    // MARK: - Dynamic Metal-Backed Canvas Renderer

    private func renderDynamicLayer(
        context: inout GraphicsContext,
        size: CGSize,
        board: WantedBoardEngine,
        elapsed: Double,
        isStationaryCached: Bool,
        isRevealing: Bool,
        isTimeout: Bool,
        revealAge: Double,
        nowMono: Double
    ) {
        let allowMotion = !isMotionOff
        let wrongIdx = viewModel.lastWrongEntityIndex
        let wrongAge = nowMono - viewModel.lastWrongAtMonotonic
        let hasWrongRecoil = (wrongIdx != nil && wrongAge >= 0 && wrongAge < 0.60)

        var resolvedImages: [String: GraphicsContext.ResolvedImage] = [:]
        func resolvedImage(for faceId: String) -> GraphicsContext.ResolvedImage? {
            if let existing = resolvedImages[faceId] { return existing }
            guard let asset = viewModel.activeDeck.first(where: { $0.id == faceId })
                ?? (viewModel.targetAsset?.id == faceId ? viewModel.targetAsset : nil) else {
                return nil
            }
            let img = context.resolve(Image(uiImage: viewModel.faceStore.image(for: asset)))
            resolvedImages[faceId] = img
            return img
        }

        if isStationaryCached {
            // Only animate the single recoiling wrong-tap decoy atop the `.drawingGroup()` crowd cache.
            if hasWrongRecoil, let idx = wrongIdx, board.entities.indices.contains(idx) {
                let entity = board.entities[idx]
                if let resolved = resolvedImage(for: entity.faceId) {
                    let pose = board.pose(for: entity, at: elapsed)
                    drawEntityWithRecoil(
                        context: &context,
                        resolved: resolved,
                        size: size,
                        pose: pose,
                        offset: (0.0, 0.0),
                        wrongAge: wrongAge,
                        allowMotion: allowMotion
                    )
                }
            }
        } else if !isRevealing {
            // Moving crowd stage with seamless modulo-1.0 ghost wrap across stage edges
            for asset in viewModel.activeDeck {
                resolvedImages[asset.id] = context.resolve(Image(uiImage: viewModel.faceStore.image(for: asset)))
            }
            for (entityIdx, entity) in board.entities.enumerated() {
                guard let resolved = resolvedImages[entity.faceId] else { continue }
                let pose = board.pose(for: entity, at: elapsed)
                let offsets = board.wrappedDrawOffsets(for: pose)
                if hasWrongRecoil, wrongIdx == entityIdx {
                    for offset in offsets {
                        drawEntityWithRecoil(
                            context: &context,
                            resolved: resolved,
                            size: size,
                            pose: pose,
                            offset: offset,
                            wrongAge: wrongAge,
                            allowMotion: allowMotion
                        )
                    }
                    continue
                }
                let breathe: CGFloat = allowMotion
                    ? CGFloat(1.0 + sin(elapsed * 2.9 + Double(entityIdx) * 0.9) * 0.012)
                    : 1.0
                let diameterPx = CGFloat(pose.diameter) * size.width * breathe
                for offset in offsets {
                    let cx = CGFloat(pose.x + offset.dx) * size.width
                    let cy = CGFloat(pose.y + offset.dy) * size.height
                    WantedBoardDrawHelper.drawPortrait(
                        context: &context,
                        resolved: resolved,
                        center: CGPoint(x: cx, y: cy),
                        diameter: diameterPx,
                        rotation: pose.rotationRadians,
                        opacity: 1.0
                    )
                }
            }

            // Blackout Spotlight Mask + subtle drifting dust motes
            if board.levelSpec.enableSpotlightDarkness {
                let beams = board.spotlights(at: elapsed)
                context.drawLayer { layerCtx in
                    layerCtx.fill(
                        Path(CGRect(origin: .zero, size: size)),
                        with: .color(Color.black.opacity(0.94))
                    )
                    layerCtx.blendMode = .destinationOut
                    for beam in beams {
                        let bx = CGFloat(beam.x) * size.width
                        let by = CGFloat(beam.y) * size.height
                        let br = CGFloat(beam.radius) * size.width
                        let beamRect = CGRect(x: bx - br, y: by - br, width: br * 2, height: br * 2)
                        layerCtx.fill(
                            Path(ellipseIn: beamRect),
                            with: .radialGradient(
                                Gradient(stops: [
                                    .init(color: .white, location: 0.0),
                                    .init(color: .white.opacity(0.92), location: 0.64),
                                    .init(color: .clear, location: 1.0)
                                ]),
                                center: CGPoint(x: bx, y: by),
                                startRadius: 0,
                                endRadius: br
                            )
                        )
                    }
                }
                if allowMotion {
                    drawDustMotes(context: &context, size: size, time: elapsed, count: 10, seed: 0xB1AC_0071, alpha: 0.22)
                }
            }
        } else {
            // Reveal with crisp 0.11s impact hit-stop freeze + instant decoy dim before staggered drop
            let hitStopSec = allowMotion ? 0.11 : 0.0
            let targetEntity = board.entities[board.targetEntityIndex]
            let targetPose = board.pose(for: targetEntity, at: elapsed)
            let targetCx = CGFloat(targetPose.x) * size.width
            let targetCy = CGFloat(targetPose.y) * size.height
            let targetOffsets = board.wrappedDrawOffsets(for: targetPose)

            for asset in viewModel.activeDeck {
                resolvedImages[asset.id] = context.resolve(Image(uiImage: viewModel.faceStore.image(for: asset)))
            }

            for (entityIdx, entity) in board.entities.enumerated() where !entity.isTarget {
                guard let resolved = resolvedImages[entity.faceId] else { continue }
                let pose = board.pose(for: entity, at: elapsed)
                let diameterPx = CGFloat(pose.diameter) * size.width
                let stagger = Double(entityIdx % 7) * 0.018
                let dropElapsed = max(0.0, revealAge - hitStopSec - stagger)
                let dropU = allowMotion ? min(1.0, dropElapsed / 0.40) : 1.0
                let decoyAlpha: Double
                if revealAge < hitStopSec {
                    decoyAlpha = 0.50
                } else {
                    decoyAlpha = allowMotion ? max(0.0, 0.50 * (1.0 - dropU * 1.18)) : 0.0
                }
                guard decoyAlpha > 0.01 else { continue }
                let dropY = CGFloat(dropU * dropU) * size.height * 0.30
                for offset in board.wrappedDrawOffsets(for: pose) {
                    let baseCx = CGFloat(pose.x + offset.dx) * size.width
                    let baseCy = CGFloat(pose.y + offset.dy) * size.height
                    let spreadX = (baseCx - targetCx) * CGFloat(dropU * 0.15)
                    let rot = pose.rotationRadians + (baseCx < targetCx ? -1.0 : 1.0) * dropU * 0.62
                    var faceCtx = context
                    faceCtx.opacity = decoyAlpha
                    faceCtx.translateBy(x: baseCx + spreadX, y: baseCy + dropY)
                    faceCtx.rotate(by: .radians(rot))
                    let rect = CGRect(x: -diameterPx * 0.5, y: -diameterPx * 0.5, width: diameterPx, height: diameterPx)
                    faceCtx.draw(resolved, in: rect)
                }
            }

            let popT = allowMotion ? min(1.0, revealAge / 0.24) : 1.0
            let elasticPop: Double
            let joyBounceY: CGFloat
            let joyTilt: Double
            if allowMotion && !isTimeout {
                elasticPop = 1.0 + 0.42 * (1.0 - pow(1.0 - popT, 3.0)) + 0.06 * sin(popT * .pi * 2.0) * (1.0 - popT)
                joyBounceY = -CGFloat(abs(sin(max(0.0, revealAge - hitStopSec) * 9.5)) * 11.0 * max(0.25, 1.0 - revealAge * 0.5))
                joyTilt = sin(max(0.0, revealAge - hitStopSec) * 10.5) * 0.10 * max(0.2, 1.0 - revealAge * 0.45)
            } else {
                elasticPop = 1.24
                joyBounceY = 0
                joyTilt = 0
            }

            let spotRadius = CGFloat(targetPose.diameter) * size.width * 1.48
            let accentTint = isTimeout
                ? Color(red: 1.0, green: 0.72, blue: 0.34)
                : Color(red: 1.0, green: 0.90, blue: 0.36)

            // Descending soft theater spotlight cone
            var cone = Path()
            cone.move(to: CGPoint(x: size.width * 0.5 - 24, y: 0))
            cone.addLine(to: CGPoint(x: size.width * 0.5 + 24, y: 0))
            cone.addLine(to: CGPoint(x: targetCx + spotRadius * 0.88, y: targetCy + spotRadius * 0.26))
            cone.addLine(to: CGPoint(x: targetCx - spotRadius * 0.88, y: targetCy + spotRadius * 0.26))
            cone.closeSubpath()
            context.fill(
                cone,
                with: .linearGradient(
                    Gradient(colors: [
                        accentTint.opacity(0.30 * popT),
                        accentTint.opacity(0.14 * popT),
                        Color.clear
                    ]),
                    startPoint: CGPoint(x: size.width * 0.5, y: 0),
                    endPoint: CGPoint(x: targetCx, y: targetCy + spotRadius * 0.32)
                )
            )

            if allowMotion {
                drawDustMotes(context: &context, size: size, time: revealAge * 1.4, count: 12, seed: 0x5907_BEEF, alpha: 0.28)
            }

            // Layered warm radial spotlight floor pool
            let spotRect = CGRect(
                x: targetCx - spotRadius,
                y: targetCy - spotRadius,
                width: spotRadius * 2,
                height: spotRadius * 2
            )
            context.fill(
                Path(ellipseIn: spotRect),
                with: .radialGradient(
                    Gradient(colors: [
                        accentTint.opacity(0.64),
                        Color(red: 1.0, green: 0.68, blue: 0.14).opacity(0.20),
                        Color.clear
                    ]),
                    center: CGPoint(x: targetCx, y: targetCy),
                    startRadius: 8,
                    endRadius: spotRadius
                )
            )

            let ringCenter = CGPoint(x: targetCx, y: targetCy + joyBounceY)
            let ringRadius = CGFloat(targetPose.diameter) * size.width * 0.57 * CGFloat(elasticPop)

            // Hit-stop white-gold impact bloom during first 0.11s
            if allowMotion && revealAge < 0.16 {
                let flashU = 1.0 - (revealAge / 0.16)
                let flashR = ringRadius * CGFloat(1.45 - 0.25 * flashU)
                context.fill(
                    Path(ellipseIn: CGRect(x: ringCenter.x - flashR, y: ringCenter.y - flashR, width: flashR * 2, height: flashR * 2)),
                    with: .radialGradient(
                        Gradient(colors: [Color.white.opacity(0.75 * flashU), accentTint.opacity(0.25 * flashU), .clear]),
                        center: ringCenter,
                        startRadius: 2,
                        endRadius: flashR
                    )
                )
            }

            // Dual concentric hairline gold orbital rings + soft bokeh motes (zero starburst wedges)
            let outerOrbitR = ringRadius * 1.34
            context.stroke(
                Path(ellipseIn: CGRect(x: ringCenter.x - outerOrbitR, y: ringCenter.y - outerOrbitR, width: outerOrbitR * 2, height: outerOrbitR * 2)),
                with: .color(Color.white.opacity(0.28 * popT)),
                lineWidth: 1.1
            )
            let farOrbitR = ringRadius * 1.66
            context.stroke(
                Path(ellipseIn: CGRect(x: ringCenter.x - farOrbitR, y: ringCenter.y - farOrbitR, width: farOrbitR * 2, height: farOrbitR * 2)),
                with: .color(accentTint.opacity(0.14 * popT)),
                lineWidth: 1.0
            )
            context.stroke(
                Path(ellipseIn: CGRect(x: ringCenter.x - ringRadius, y: ringCenter.y - ringRadius, width: ringRadius * 2, height: ringRadius * 2)),
                with: .color(accentTint),
                lineWidth: 3.6
            )

            // Soft golden bokeh motes orbiting the hairline track
            for mIdx in 0..<6 {
                let angle = -revealAge * 1.15 + Double(mIdx) * (.pi / 3.0) + 0.4
                let rTrack = (mIdx % 2 == 0) ? outerOrbitR : farOrbitR * 0.92
                let mr: CGFloat = (mIdx % 2 == 0) ? 5.5 : 3.8
                let mx = ringCenter.x + CGFloat(cos(angle)) * rTrack
                let my = ringCenter.y + CGFloat(sin(angle)) * rTrack
                context.fill(
                    Path(ellipseIn: CGRect(x: mx - mr, y: my - mr, width: mr * 2, height: mr * 2)),
                    with: .radialGradient(
                        Gradient(colors: [Color.white.opacity(0.72 * popT), accentTint.opacity(0.32 * popT), .clear]),
                        center: CGPoint(x: mx, y: my),
                        startRadius: 0.5,
                        endRadius: mr
                    )
                )
            }

            if allowMotion && !isTimeout && revealAge < 0.60 {
                let shockU = revealAge / 0.60
                let shockR = ringRadius * CGFloat(1.0 + shockU * 0.92)
                context.stroke(
                    Path(ellipseIn: CGRect(x: ringCenter.x - shockR, y: ringCenter.y - shockR, width: shockR * 2, height: shockR * 2)),
                    with: .color(Color.white.opacity((1.0 - shockU) * 0.55)),
                    lineWidth: max(1.0, 3.0 * CGFloat(1.0 - shockU))
                )
            }

            if allowMotion && !isTimeout && revealAge < 0.95 {
                CharacterSpriteRenderer.drawConfettiBurst(
                    context: &context,
                    origin: ringCenter,
                    progress: revealAge / 0.95,
                    spreadRadius: max(68, ringRadius * 1.9),
                    count: 16,
                    seed: board.targetEntityIndex
                )
            }

            if !isTimeout {
                for sIdx in 0..<6 {
                    let a = (allowMotion ? revealAge * 3.4 : 0.25) + Double(sIdx) * (.pi / 3.0)
                    let orbitR = ringRadius * 1.18
                    let sx = ringCenter.x + CGFloat(cos(a)) * orbitR
                    let sy = ringCenter.y + CGFloat(sin(a)) * orbitR
                    CharacterSpriteRenderer.drawCartoonStar(
                        context: &context,
                        center: CGPoint(x: sx, y: sy),
                        outerRadius: CGFloat(7.8 * popT),
                        rotation: (allowMotion ? revealAge * 4.5 : 0.0) + Double(sIdx),
                        fill: ArcadeTheme.gold,
                        stroke: Color(red: 0.24, green: 0.12, blue: 0.02)
                    )
                }
            }

            if let targetResolved = resolvedImage(for: targetEntity.faceId) {
                let dPx = CGFloat(targetPose.diameter) * size.width * CGFloat(elasticPop)
                for offset in targetOffsets {
                    var tCtx = context
                    tCtx.translateBy(
                        x: CGFloat(targetPose.x + offset.dx) * size.width,
                        y: CGFloat(targetPose.y + offset.dy) * size.height + joyBounceY
                    )
                    tCtx.rotate(by: .radians(joyTilt))
                    tCtx.draw(
                        targetResolved,
                        in: CGRect(x: -dPx * 0.5, y: -dPx * 0.5, width: dPx, height: dPx)
                    )
                }
            }
        }

        // Instant Tap Ripple, Spark Dots & High-Contrast Labels
        for fx in viewModel.tapEffects {
            let age = nowMono - fx.createdAt
            guard age >= 0 && age < 0.75 else { continue }
            let progress = age / 0.75
            let alpha = max(0, 1.0 - pow(progress, 1.5))
            let px = min(max(46, CGFloat(fx.normalizedX) * size.width), max(46, size.width - 46))
            let py = CGFloat(fx.normalizedY) * size.height
            let rawX = CGFloat(fx.normalizedX) * size.width
            let tint = fx.isCorrect ? ArcadeTheme.gold : ArcadeTheme.coral

            if fx.isCorrect && progress < 0.42 {
                let glowAlpha = (1.0 - progress / 0.42) * 0.58
                let glowR = CGFloat(20 + progress * 44)
                context.fill(
                    Path(ellipseIn: CGRect(x: rawX - glowR, y: py - glowR, width: glowR * 2, height: glowR * 2)),
                    with: .radialGradient(
                        Gradient(colors: [Color.white.opacity(glowAlpha), tint.opacity(glowAlpha * 0.45), .clear]),
                        center: CGPoint(x: rawX, y: py),
                        startRadius: 1,
                        endRadius: glowR
                    )
                )
                for dIdx in 0..<6 {
                    let a = Double(dIdx) * (.pi / 3.0) + progress * 0.6
                    let dist = CGFloat(14 + progress * 48)
                    let r = CGFloat(3.2 * (1.0 - progress / 0.42))
                    let dx = rawX + CGFloat(cos(a)) * dist
                    let dy = py + CGFloat(sin(a)) * dist
                    context.fill(
                        Path(ellipseIn: CGRect(x: dx - r, y: dy - r, width: r * 2, height: r * 2)),
                        with: .color(tint.opacity(alpha))
                    )
                }
            }

            let ringR = CGFloat(14.0 + progress * 38.0)
            context.stroke(
                Path(ellipseIn: CGRect(x: rawX - ringR, y: py - ringR, width: ringR * 2, height: ringR * 2)),
                with: .color(tint.opacity(alpha)),
                lineWidth: max(1.2, 3.2 * CGFloat(1.0 - progress * 0.6))
            )

            let popScale = progress < 0.18 ? (0.76 + (progress / 0.18) * 0.34) : 1.04
            let floatY = max(22, py - CGFloat(progress * 42.0))
            var lblCtx = context
            lblCtx.translateBy(x: px, y: floatY)
            lblCtx.scaleBy(x: CGFloat(popScale), y: CGFloat(popScale))
            let shadowText = Text(fx.label)
                .font(.system(size: 15, weight: .black))
                .monospacedDigit()
                .foregroundStyle(Color.black.opacity(alpha * 0.85))
            lblCtx.draw(shadowText, at: CGPoint(x: 0, y: 1.5))
            let labelText = Text(fx.label)
                .font(.system(size: 15, weight: .black))
                .monospacedDigit()
                .foregroundStyle(tint.opacity(alpha))
            lblCtx.draw(labelText, at: .zero)
        }
    }

    private func drawEntityWithRecoil(
        context: inout GraphicsContext,
        resolved: GraphicsContext.ResolvedImage,
        size: CGSize,
        pose: EntityPose,
        offset: (dx: Double, dy: Double),
        wrongAge: Double,
        allowMotion: Bool
    ) {
        let u = max(0.0, min(1.0, wrongAge / 0.60))
        let decay = 1.0 - u
        let wobbleX: CGFloat = allowMotion ? CGFloat(sin(u * .pi * 6.0) * decay * 6.5) : 0.0
        let squash: CGFloat = allowMotion ? CGFloat(sin(min(1.0, u * 3.2) * .pi) * 0.15) : 0.0
        let scaleX = 1.0 + squash
        let scaleY = 1.0 / scaleX
        let diameterPx = CGFloat(pose.diameter) * size.width
        let cx = CGFloat(pose.x + offset.dx) * size.width + wobbleX
        let cy = CGFloat(pose.y + offset.dy) * size.height

        var ctx = context
        ctx.translateBy(x: cx, y: cy)
        ctx.scaleBy(x: scaleX, y: scaleY)
        ctx.rotate(by: .radians(pose.rotationRadians + (allowMotion ? sin(u * .pi * 5.0) * decay * 0.14 : 0.0)))
        ctx.opacity = 0.62 + 0.38 * u
        let rect = CGRect(x: -diameterPx * 0.5, y: -diameterPx * 0.5, width: diameterPx, height: diameterPx)
        ctx.draw(resolved, in: rect)

        if decay > 0.05 {
            let rimR = diameterPx * 0.47
            ctx.stroke(
                Path(ellipseIn: CGRect(x: -rimR, y: -rimR, width: rimR * 2, height: rimR * 2)),
                with: .color(ArcadeTheme.coral.opacity(decay * 0.72)),
                lineWidth: 2.5
            )
        }
    }

    private func drawDustMotes(
        context: inout GraphicsContext,
        size: CGSize,
        time: Double,
        count: Int,
        seed: Int,
        alpha: Double
    ) {
        for i in 0..<count {
            let h1 = Double((i &* 2654435761 ^ seed) & 0xFFFF) / 65535.0
            let h2 = Double((i &* 2246822519 ^ (seed &* 13)) & 0xFFFF) / 65535.0
            let driftX = sin(time * (0.45 + h1 * 0.45) + h2 * .pi * 2.0) * 14.0
            let driftY = (h2 + time * (0.018 + h1 * 0.022)).truncatingRemainder(dividingBy: 1.0)
            let mx = CGFloat(h1) * size.width + CGFloat(driftX)
            let my = CGFloat(1.0 - driftY) * size.height
            let r = CGFloat(1.3 + h1 * 1.9)
            let twinkle = 0.55 + 0.45 * sin(time * 2.3 + Double(i) * 1.7)
            context.fill(
                Path(ellipseIn: CGRect(x: mx - r, y: my - r, width: r * 2, height: r * 2)),
                with: .color(Color(red: 1.0, green: 0.94, blue: 0.72).opacity(alpha * twinkle))
            )
        }
    }

    private func roundRevealCard(_ banner: RoundRevealBanner) -> some View {
        VStack(spacing: 4) {
            if banner.timedOut {
                Text(viewModel.usesLives ? "OUT OF LIVES" : "TIME'S UP")
                    .font(.system(size: 21, weight: .black))
                    .fontWidth(.condensed)
                    .foregroundStyle(ArcadeTheme.coral)
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
            } else {
                Text(banner.didLocalWin ? "YOU FOUND THEM" : "\(banner.winnerName ?? "Rival") was first")
                    .font(.system(size: 20, weight: .black))
                    .fontWidth(.condensed)
                    .foregroundStyle(banner.didLocalWin ? ArcadeTheme.gold : ArcadeTheme.stageWhite)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)

                HStack(spacing: 12) {
                    if let ms = banner.reactionMs {
                        Label(String(format: "%.2fs", Double(ms) / 1000.0), systemImage: "bolt.fill")
                            .font(.system(size: 13.5, weight: .heavy, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(ArcadeTheme.sky)
                    }
                    Text("+\(banner.pointsAwarded) pts")
                        .font(.system(size: 13.5, weight: .black))
                        .monospacedDigit()
                        .foregroundStyle(ArcadeTheme.mint)
                    if let bonus = banner.timeBonusSeconds {
                        Text("+\(Int(bonus))s")
                            .font(.system(size: 13.5, weight: .black))
                            .monospacedDigit()
                            .foregroundStyle(ArcadeTheme.gold)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.82)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(Color(red: 0.08, green: 0.09, blue: 0.14).opacity(0.94), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(
                    banner.didLocalWin ? ArcadeTheme.gold.opacity(0.80) : Color.white.opacity(0.22),
                    lineWidth: 1.6
                )
        )
        .shadow(color: .black.opacity(0.58), radius: 14, y: 6)
    }

    private func disconnectOverlay(message: String) -> some View {
        ZStack {
            Color.black.opacity(0.76).ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 38, weight: .bold))
                    .foregroundStyle(ArcadeTheme.gold)
                Text(message)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(ArcadeTheme.stageWhite)
                    .multilineTextAlignment(.center)
                Button {
                    viewModel.leaveMatch()
                    onExit()
                } label: {
                    Text("Back to Home")
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(ArcadeTheme.stageInk)
                        .frame(minWidth: 168, minHeight: 48)
                }
                .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 13))
            }
            .padding(26)
            .background(ArcadeTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.55), radius: 22, y: 10)
            .padding(.horizontal, 28)
        }
    }

    private func fittedBoardSize(in available: CGSize) -> CGSize {
        let padW = max(100, available.width - 16)
        let padH = max(100, available.height - 16)
        let targetAspect = CGFloat(WantedBoardEngine.boardAspectRatio)
        if padW / padH > targetAspect {
            return CGSize(width: padH * targetAspect, height: padH)
        } else {
            return CGSize(width: padW, height: padW / targetAspect)
        }
    }
}

private enum WantedBoardDrawHelper {
    static func drawPortrait(
        context: inout GraphicsContext,
        resolved: GraphicsContext.ResolvedImage,
        center: CGPoint,
        diameter: CGFloat,
        rotation: Double,
        opacity: Double
    ) {
        // Dual-step soft contact shadow separating stacked faces without heavy per-sprite Gaussian blur
        let outerR = diameter * 0.47
        context.fill(
            Path(ellipseIn: CGRect(x: center.x - outerR, y: center.y - outerR + diameter * 0.085, width: outerR * 2, height: outerR * 2)),
            with: .color(Color.black.opacity(0.16 * opacity))
        )
        let innerR = diameter * 0.41
        context.fill(
            Path(ellipseIn: CGRect(x: center.x - innerR, y: center.y - innerR + diameter * 0.065, width: innerR * 2, height: innerR * 2)),
            with: .color(Color.black.opacity(0.24 * opacity))
        )

        var faceCtx = context
        if opacity < 0.999 {
            faceCtx.opacity = opacity
        }
        faceCtx.translateBy(x: center.x, y: center.y)
        if abs(rotation) > 0.001 {
            faceCtx.rotate(by: .radians(rotation))
        }
        let rect = CGRect(x: -diameter * 0.5, y: -diameter * 0.5, width: diameter, height: diameter)
        faceCtx.draw(resolved, in: rect)
    }
}

/// Static crowd rasterized via `.drawingGroup()` on stationary Wanted! stages (`Lv.1, 2, 4, 7, 10...`).
private struct WantedStaticCrowdCanvas: View {
    let board: WantedBoardEngine
    let activeDeck: [FaceAsset]
    let faceStore: FaceStore
    let hiddenEntityIndex: Int?

    var body: some View {
        Canvas { context, size in
            var resolvedImages: [String: GraphicsContext.ResolvedImage] = [:]
            resolvedImages.reserveCapacity(activeDeck.count)
            for asset in activeDeck {
                resolvedImages[asset.id] = context.resolve(Image(uiImage: faceStore.image(for: asset)))
            }
            for (entityIdx, entity) in board.entities.enumerated() {
                if entityIdx == hiddenEntityIndex { continue }
                guard let resolved = resolvedImages[entity.faceId] else { continue }
                let pose = board.pose(for: entity, at: 0.0)
                let diameterPx = CGFloat(pose.diameter) * size.width
                WantedBoardDrawHelper.drawPortrait(
                    context: &context,
                    resolved: resolved,
                    center: CGPoint(x: CGFloat(pose.x) * size.width, y: CGFloat(pose.y) * size.height),
                    diameter: diameterPx,
                    rotation: pose.rotationRadians,
                    opacity: 1.0
                )
            }
        }
    }
}

private struct ShakeEffect: GeometryEffect {
    var amount: CGFloat = 9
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
