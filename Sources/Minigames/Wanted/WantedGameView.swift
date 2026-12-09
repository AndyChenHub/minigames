import SwiftUI

/// Authentic retro DS-inspired Wanted! game screen:
/// Top golden WANTED poster + live scoreboard strip + bottom 120Hz Metal-accelerated dark crowd stage.
public struct WantedGameView: View {
    @ObservedObject var viewModel: WantedViewModel
    let onExit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @GestureState private var isBoardDragActive = false
    @State private var showExitConfirm = false
    @State private var activeTouchProcessed = false
    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    public init(viewModel: WantedViewModel, onExit: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onExit = onExit
    }

    public var body: some View {
        ZStack {
            Color(red: 0.04, green: 0.04, blue: 0.07)
                .ignoresSafeArea()

            if case .finished = viewModel.phase {
                WantedResultsView(
                    viewModel: viewModel,
                    onPlayAgain: {
                        if viewModel.mode == .soloArcade {
                            viewModel.startSoloArcade()
                        } else if viewModel.isHost {
                            viewModel.startMultiplayerAsHost()
                        }
                    },
                    onExit: {
                        viewModel.leaveMatch()
                        onExit()
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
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
        .confirmationDialog("Leave this match?", isPresented: $showExitConfirm, titleVisibility: .visible) {
            Button("Leave Match", role: .destructive) {
                viewModel.leaveMatch()
                onExit()
            }
            Button("Keep Playing", role: .cancel) {}
        }
    }

    // MARK: - Top DS-Style WANTED Poster Screen

    private var wantedPosterHeader: some View {
        VStack(spacing: 6) {
            // Top HUD row: Exit, Level pill, Score
            HStack(spacing: 8) {
                Button {
                    showExitConfirm = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .black))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Color.black.opacity(0.35), in: Circle())
                }
                .accessibilityIdentifier("wanted.exitButton")
                .layoutPriority(2)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text("LV.\(viewModel.currentLevel)")
                            .font(.system(size: 13, weight: .black, design: .rounded))
                            .foregroundStyle(Color(red: 0.16, green: 0.08, blue: 0.02))
                            .fixedSize(horizontal: true, vertical: false)
                        if let title = viewModel.board?.levelSpec.title {
                            Text(title)
                                .font(.system(size: 11, weight: .heavy, design: .rounded))
                                .foregroundStyle(Color.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color(red: 0.16, green: 0.09, blue: 0.03).opacity(0.78), in: Capsule())
                        }
                    }
                    if viewModel.mode != .soloArcade {
                        Text("ROUND \(viewModel.currentRoundNumber) / \(viewModel.totalRounds)")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(Color(red: 0.25, green: 0.12, blue: 0.02))
                            .lineLimit(1)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("wanted.levelHeader")

                Spacer(minLength: 4)

                // Score & Streak Pill
                if let me = viewModel.localStats {
                    HStack(spacing: 5) {
                        if me.currentStreak >= 2 {
                            Text("🔥\(me.currentStreak)x")
                                .font(.system(size: 12, weight: .black, design: .rounded))
                                .foregroundStyle(.yellow)
                        }
                        Text("\(me.score)")
                            .font(.system(size: 15, weight: .black, design: .monospaced))
                            .foregroundStyle(.white)
                            .contentTransition(.numericText())
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.42), in: Capsule())
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("wanted.scorePill")
                    .layoutPriority(2)
                }
            }
            .padding(.horizontal, 14)

            // Center WANTED Poster Portrait Frame
            HStack(spacing: 10) {
                // Left timer column
                VStack(spacing: 2) {
                    Text("TIME")
                        .font(.system(size: 10, weight: .black, design: .rounded))
                        .foregroundStyle(Color(red: 0.28, green: 0.12, blue: 0.02))
                    Text(String(format: "%.1f", viewModel.remainingSeconds))
                        .font(.system(size: 24, weight: .black, design: .monospaced))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(viewModel.remainingSeconds <= 5.0 ? Color(red: 0.85, green: 0.08, blue: 0.08) : Color(red: 0.14, green: 0.06, blue: 0.01))
                        .scaleEffect(viewModel.remainingSeconds <= 5.0 ? 1.06 : 1.0)
                        .animation(.easeInOut(duration: 0.25), value: Int(viewModel.remainingSeconds))
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("wanted.timerBox")

                // Iconic Wanted Portrait Frame
                VStack(spacing: 3) {
                    Text("★ WANTED ★")
                        .font(.system(size: 14, weight: .black, design: .rounded))
                        .tracking(1.4)
                        .lineLimit(1)
                        .foregroundStyle(Color(red: 0.16, green: 0.06, blue: 0.01))

                    let isMotionOff = isUITestQuiesce || reduceMotion
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color(red: 0.10, green: 0.08, blue: 0.12))
                            .frame(width: 88, height: 88)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(Color(red: 0.22, green: 0.10, blue: 0.02), lineWidth: 4)
                            )
                            .shadow(color: .black.opacity(0.35), radius: 5, y: 2)

                        if !isInLeadIn, let asset = viewModel.targetAsset {
                            Image(uiImage: viewModel.faceStore.image(for: asset))
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .frame(width: 80, height: 80)
                                .id(asset.id)
                                .transition(isMotionOff ? .identity : .scale(scale: 0.84).combined(with: .opacity))
                        } else if isInLeadIn {
                            Text("?")
                                .font(.system(size: 38, weight: .black, design: .rounded))
                                .foregroundStyle(Color(red: 1.0, green: 0.84, blue: 0.32).opacity(0.75))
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
                            .font(.system(size: 10, weight: .black, design: .rounded))
                            .foregroundStyle(Color(red: 0.28, green: 0.12, blue: 0.02))
                        Text("\(max(viewModel.soloHighScore, viewModel.localStats?.score ?? 0))")
                            .font(.system(size: 17, weight: .black, design: .monospaced))
                            .foregroundStyle(Color(red: 0.16, green: 0.07, blue: 0.02))
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                    } else {
                        Text("PING")
                            .font(.system(size: 10, weight: .black, design: .rounded))
                            .foregroundStyle(Color(red: 0.28, green: 0.12, blue: 0.02))
                        let pingText = viewModel.isHost
                            ? "HOST"
                            : (viewModel.p2pSession.clockSyncState.isSynced
                               ? "\(viewModel.p2pSession.clockSyncState.bestRttMs)ms"
                               : "SYNC")
                        Text(pingText)
                            .font(.system(size: 14, weight: .black, design: .monospaced))
                            .foregroundStyle(Color(red: 0.06, green: 0.36, blue: 0.12))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("wanted.rightStatBox")
            }
            .padding(.horizontal, 12)

            // Slim countdown progress bar along bottom edge of poster
            GeometryReader { geo in
                let fraction = max(0, min(1, viewModel.remainingSeconds / max(1, viewModel.maxTimerSeconds)))
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.black.opacity(0.28))
                    Capsule()
                        .fill(viewModel.remainingSeconds <= 5.0 ? Color.red : Color.white)
                        .frame(width: geo.size.width * fraction)
                }
            }
            .frame(height: 5)
            .padding(.horizontal, 16)
        }
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background {
            // Extend golden poster backdrop seamlessly behind notch/Dynamic Island
            // while keeping all interactive HUD strictly inside the safe area.
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.96, green: 0.72, blue: 0.22),
                        Color(red: 0.85, green: 0.54, blue: 0.12)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                RadialGradient(
                    colors: [
                        Color(red: 1.0, green: 0.94, blue: 0.65).opacity(0.65),
                        Color.clear
                    ],
                    center: .center,
                    startRadius: 10,
                    endRadius: 180
                )
            }
            .ignoresSafeArea(edges: .top)
        }
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color(red: 0.35, green: 0.20, blue: 0.05))
                .frame(height: 3)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("wanted.posterHeader")
    }

    // MARK: - Live Multiplayer Scoreboard Strip

    private var liveMultiplayerStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(viewModel.standings.enumerated()), id: \.element.id) { index, stat in
                    HStack(spacing: 5) {
                        Text(index == 0 ? "👑" : "#\(index + 1)")
                            .font(.system(size: 11, weight: .black, design: .rounded))
                        Text(stat.displayName)
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .lineLimit(1)
                        Text("\(stat.score)")
                            .font(.system(size: 12, weight: .black, design: .monospaced))
                            .foregroundStyle(Color(red: 1.0, green: 0.82, blue: 0.28))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        stat.playerId == viewModel.localPlayerId
                            ? Color(red: 0.25, green: 0.45, blue: 0.95).opacity(0.55)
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
        .background(Color(red: 0.08, green: 0.09, blue: 0.14))
    }

    // MARK: - Bottom 120Hz Pitch-Black Wanted! Crowd Stage

    private var crowdArenaStage: some View {
        GeometryReader { outerGeo in
            let fitted = fittedBoardSize(in: outerGeo.size)
            ZStack {
                Color.black

                if let board = viewModel.board {
                    ZStack {
                        Color(red: 0.02, green: 0.02, blue: 0.04)

                        if !isInLeadIn {
                            TimelineView(.animation(minimumInterval: nil, paused: isUITestQuiesce)) { _ in
                                let nowMono = MonotonicClock.nowSeconds()
                                let elapsed = viewModel.boardElapsedSeconds(atMonotonicSeconds: nowMono)
                                let revealAge = max(0.0, nowMono - viewModel.revealStartMonotonic)
                                let isRevealing: Bool = {
                                    if case .roundReveal = viewModel.phase { return true }
                                    return false
                                }()

                                Canvas { context, size in
                                    renderBoard(
                                        context: &context,
                                        size: size,
                                        board: board,
                                        elapsed: elapsed,
                                        isRevealing: isRevealing,
                                        revealAge: revealAge,
                                        nowMono: nowMono
                                    )
                                }
                            }
                        }
                    }
                    .frame(width: fitted.width, height: fitted.height)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(
                                viewModel.isTapLockedOut ? Color.red.opacity(0.85) : Color.white.opacity(0.12),
                                lineWidth: viewModel.isTapLockedOut ? 3 : 1.5
                            )
                    )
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
                    .onChange(of: scenePhase) { _, phase in
                        if phase != .active { activeTouchProcessed = false }
                    }
                    .onChange(of: showExitConfirm) { _, showing in
                        if showing { activeTouchProcessed = false }
                    }
                    .onChange(of: viewModel.phase) { _, _ in
                        activeTouchProcessed = false
                    }
                    .onDisappear {
                        activeTouchProcessed = false
                    }
                    .modifier(ShakeEffect(amount: (isUITestQuiesce || reduceMotion) ? 0 : 10, animatableData: CGFloat(viewModel.shakeTrigger)))
                    .animation((isUITestQuiesce || reduceMotion) ? nil : .easeOut(duration: 0.35), value: viewModel.shakeTrigger)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Wanted Crowd Arena")
                    .accessibilityAddTraits(.allowsDirectInteraction)
                    .accessibilityIdentifier("wanted.arenaCanvas")
                }

                // Ready Lead-In Title / 3-2-1-GO Countdown Overlay
                if case .readyLeadIn(let level, let title) = viewModel.phase {
                    if viewModel.isInitialCountdown {
                        GameCountdownOverlay(
                            title: "WANTED! • LEVEL \(level)",
                            subtitle: boardHasDarkness ? "WATCH THE SPOTLIGHTS!" : "SPOT THE WANTED FACE FAST!",
                            accentColor: ArcadeTheme.gold,
                            countdownNumber: viewModel.countdownNumber
                        )
                    } else {
                        VStack(spacing: 8) {
                            Text("LEVEL \(level)")
                                .font(.system(size: 16, weight: .black, design: .rounded))
                                .tracking(3)
                                .foregroundStyle(Color(red: 1.0, green: 0.82, blue: 0.28))
                            Text(title)
                                .font(.system(size: 34, weight: .black, design: .rounded))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.7), radius: 8, y: 3)
                            if boardHasDarkness {
                                Label("Watch the spotlights!", systemImage: "flashlight.on.fill")
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundStyle(.yellow)
                            }
                        }
                        .padding(.horizontal, 28)
                        .padding(.vertical, 20)
                        .background(.ultraThinMaterial.opacity(0.9), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .stroke(Color(red: 1.0, green: 0.80, blue: 0.25).opacity(0.65), lineWidth: 2)
                        )
                        .allowsHitTesting(false)
                        .transition(.scale.combined(with: .opacity))
                    }
                } else if viewModel.showGoFlash {
                    GameCountdownOverlay(
                        title: "WANTED!",
                        subtitle: "FIND IT!",
                        accentColor: ArcadeTheme.gold,
                        countdownNumber: 0
                    )
                }

                // Freeze-Frame Reveal Banner (authentic Wanted! celebration)
                if case .roundReveal(let banner) = viewModel.phase {
                    VStack {
                        Spacer()
                        roundRevealCard(banner)
                            .padding(.bottom, 26)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                // Anti-spam lockout pill
                if viewModel.isTapLockedOut {
                    VStack {
                        Text("WRONG FACE! COOLDOWN")
                            .font(.system(size: 12, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(Color.red.opacity(0.9), in: Capsule())
                            .padding(.top, 12)
                        Spacer()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var isInLeadIn: Bool {
        if case .readyLeadIn = viewModel.phase { return true }
        return false
    }

    private var boardHasDarkness: Bool {
        viewModel.board?.levelSpec.enableSpotlightDarkness ?? false
    }

    // MARK: - Metal-Backed Canvas Renderer

    private func renderBoard(
        context: inout GraphicsContext,
        size: CGSize,
        board: WantedBoardEngine,
        elapsed: Double,
        isRevealing: Bool,
        revealAge: Double,
        nowMono: Double
    ) {
        // Resolve unique face images ONCE per frame (only ~4-12 images even with 160 entities!)
        var resolvedImages: [String: GraphicsContext.ResolvedImage] = [:]
        for asset in viewModel.activeDeck {
            let uiImg = viewModel.faceStore.image(for: asset)
            resolvedImages[asset.id] = context.resolve(Image(uiImage: uiImg))
        }

        // Smooth decoy drop/fade progress during Wanted! spotlight reveal
        let revealProgress = isRevealing ? min(1.0, revealAge / 0.42) : 0.0
        let decoyAlpha = isRevealing ? max(0.0, 1.0 - revealProgress * 1.15) : 1.0
        let decoyDropY = isRevealing ? (revealProgress * revealProgress * size.height * 0.32) : 0.0

        let targetEntity = board.entities[board.targetEntityIndex]
        let targetPose = board.pose(for: targetEntity, at: elapsed)
        let targetCx = CGFloat(targetPose.x) * size.width
        let targetCy = CGFloat(targetPose.y) * size.height

        // Crisp fade-and-pop only after play starts (faces stay hidden during countdown/lead-in).
        let allowMotion = !isUITestQuiesce && !reduceMotion
        let entranceDuration = 0.16
        let entranceU = (!isRevealing && allowMotion && elapsed >= 0 && elapsed < entranceDuration)
            ? (elapsed / entranceDuration)
            : 1.0
        let entranceScale: CGFloat = {
            guard entranceU < 1.0 else { return 1.0 }
            let ease = 1.0 - pow(1.0 - entranceU, 3.0)
            let overshoot = 1.0 + 0.04 * sin(entranceU * .pi)
            return CGFloat((0.86 + 0.14 * ease) * overshoot)
        }()
        let entranceOpacity: Double = entranceU < 1.0 ? min(1.0, entranceU / 0.45) : 1.0

        if !isRevealing {
            // Single back-to-front pass with subtle depth shadow & organic micro-breathe
            for (entityIdx, entity) in board.entities.enumerated() {
                guard let resolved = resolvedImages[entity.faceId] else { continue }
                let pose = board.pose(for: entity, at: elapsed)
                let breathe: CGFloat = allowMotion
                    ? CGFloat(1.0 + sin(elapsed * 3.1 + Double(entityIdx) * 0.9) * 0.016)
                    : 1.0
                let diameterPx = CGFloat(pose.diameter) * size.width * entranceScale * breathe
                let cx = CGFloat(pose.x) * size.width
                let cy = CGFloat(pose.y) * size.height

                // Soft depth contact shadow lifting overlapping portraits off layers behind
                let shR = diameterPx * 0.44
                context.fill(
                    Path(ellipseIn: CGRect(x: cx - shR, y: cy - shR + diameterPx * 0.09, width: shR * 2, height: shR * 2)),
                    with: .color(Color.black.opacity(0.28 * entranceOpacity))
                )

                var faceCtx = context
                if entranceOpacity < 1.0 {
                    faceCtx.opacity = entranceOpacity
                }
                faceCtx.translateBy(x: cx, y: cy)
                if abs(pose.rotationRadians) > 0.001 {
                    faceCtx.rotate(by: .radians(pose.rotationRadians))
                }
                let rect = CGRect(x: -diameterPx * 0.5, y: -diameterPx * 0.5, width: diameterPx, height: diameterPx)
                faceCtx.draw(resolved, in: rect)
            }
        } else if decoyAlpha > 0.01 {
            // Reveal state: decoys tumble outward & downward away from the found target!
            for entity in board.entities where !entity.isTarget {
                guard let resolved = resolvedImages[entity.faceId] else { continue }
                let pose = board.pose(for: entity, at: elapsed)
                let diameterPx = CGFloat(pose.diameter) * size.width
                let baseCx = CGFloat(pose.x) * size.width
                let baseCy = CGFloat(pose.y) * size.height
                let spreadX = (baseCx - targetCx) * CGFloat(revealProgress * 0.16)
                let cx = baseCx + spreadX
                let cy = baseCy + decoyDropY

                var faceCtx = context
                faceCtx.opacity = decoyAlpha
                faceCtx.translateBy(x: cx, y: cy)
                faceCtx.rotate(by: .radians(pose.rotationRadians + (baseCx < targetCx ? -1.0 : 1.0) * revealProgress * 0.65))
                let rect = CGRect(x: -diameterPx * 0.5, y: -diameterPx * 0.5, width: diameterPx, height: diameterPx)
                faceCtx.draw(resolved, in: rect)
            }
        }

        // 3. Classic DS Blackout Spotlight Mask (during active play on darkness levels)
        if board.levelSpec.enableSpotlightDarkness && !isRevealing {
            let beams = board.spotlights(at: elapsed)
            context.drawLayer { layerCtx in
                layerCtx.fill(
                    Path(CGRect(origin: .zero, size: size)),
                    with: .color(Color.black.opacity(0.95))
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
                                .init(color: .white.opacity(0.92), location: 0.65),
                                .init(color: .clear, location: 1.0)
                            ]),
                            center: CGPoint(x: bx, y: by),
                            startRadius: 0,
                            endRadius: br
                        )
                    )
                }
            }
        }

        // 4. Classic DS Freeze-Frame Theater Spotlight + Mario Party Star Celebration!
        if isRevealing {
            let allowFx = !isUITestQuiesce && !reduceMotion
            let popT = allowFx ? min(1.0, revealAge / 0.24) : 1.0
            let elasticPop = allowFx
                ? (1.0 + 0.44 * (1.0 - pow(1.0 - popT, 3.0)) + 0.06 * sin(popT * .pi * 2.0) * (1.0 - popT))
                : 1.25
            let joyBounceY = allowFx ? -CGFloat(abs(sin(revealAge * 9.5)) * 12.0 * max(0.25, 1.0 - revealAge * 0.5)) : 0
            let joyTilt = allowFx ? (sin(revealAge * 11.0) * 0.11 * max(0.2, 1.0 - revealAge * 0.45)) : 0
            let spotRadius = CGFloat(targetPose.diameter) * size.width * 1.42

            // Dramatic conical theater spotlight beam descending from top of stage!
            var cone = Path()
            cone.move(to: CGPoint(x: size.width * 0.5 - 22, y: 0))
            cone.addLine(to: CGPoint(x: size.width * 0.5 + 22, y: 0))
            cone.addLine(to: CGPoint(x: targetCx + spotRadius * 0.85, y: targetCy + spotRadius * 0.25))
            cone.addLine(to: CGPoint(x: targetCx - spotRadius * 0.85, y: targetCy + spotRadius * 0.25))
            cone.closeSubpath()
            context.fill(
                cone,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 1.0, green: 0.94, blue: 0.52).opacity(0.36 * popT),
                        Color(red: 1.0, green: 0.86, blue: 0.28).opacity(0.18 * popT),
                        Color.clear
                    ]),
                    startPoint: CGPoint(x: size.width * 0.5, y: 0),
                    endPoint: CGPoint(x: targetCx, y: targetCy + spotRadius * 0.3)
                )
            )

            // Golden radial spotlight floor pool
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
                        Color(red: 1.0, green: 0.90, blue: 0.36).opacity(0.72),
                        Color(red: 1.0, green: 0.72, blue: 0.16).opacity(0.24),
                        Color.clear
                    ]),
                    center: CGPoint(x: targetCx, y: targetCy),
                    startRadius: 8,
                    endRadius: spotRadius
                )
            )

            // Rotating Mario Party starburst rays behind found face
            CharacterSpriteRenderer.drawImpactBurst(
                context: &context,
                center: CGPoint(x: targetCx, y: targetCy + joyBounceY),
                outerRadius: CGFloat(targetPose.diameter) * size.width * 0.78 * CGFloat(popT),
                rays: 10,
                rotation: revealAge * 1.4,
                fill: Color(red: 1.0, green: 0.92, blue: 0.35),
                alpha: 0.36
            )

            // Crisp animated gold halo ring + expanding shockwave + confetti scatter
            let ringRadius = CGFloat(targetPose.diameter) * size.width * 0.58 * CGFloat(elasticPop)
            let ringRect = CGRect(
                x: targetCx - ringRadius,
                y: targetCy + joyBounceY - ringRadius,
                width: ringRadius * 2,
                height: ringRadius * 2
            )
            context.stroke(
                Path(ellipseIn: ringRect),
                with: .color(Color(red: 1.0, green: 0.90, blue: 0.26)),
                lineWidth: 4.5
            )
            if allowFx && revealAge < 0.60 {
                let shockU = revealAge / 0.60
                let shockR = ringRadius * CGFloat(1.0 + shockU * 0.92)
                context.stroke(
                    Path(ellipseIn: CGRect(x: targetCx - shockR, y: targetCy + joyBounceY - shockR, width: shockR * 2, height: shockR * 2)),
                    with: .color(Color.white.opacity((1.0 - shockU) * 0.55)),
                    lineWidth: max(1.0, 3.5 * CGFloat(1.0 - shockU))
                )
            }
            if allowFx && revealAge < 0.95 {
                CharacterSpriteRenderer.drawConfettiBurst(
                    context: &context,
                    origin: CGPoint(x: targetCx, y: targetCy + joyBounceY),
                    progress: revealAge / 0.95,
                    spreadRadius: max(68, ringRadius * 1.9),
                    count: 16,
                    seed: board.targetEntityIndex
                )
            }

            // 6 Orbiting 5-point Mario Party cartoon stars!
            for sIdx in 0..<6 {
                let a = revealAge * 3.8 + Double(sIdx) * (.pi / 3.0)
                let orbitR = ringRadius * 1.18
                let sx = targetCx + CGFloat(cos(a)) * orbitR
                let sy = targetCy + joyBounceY + CGFloat(sin(a)) * orbitR
                CharacterSpriteRenderer.drawCartoonStar(
                    context: &context,
                    center: CGPoint(x: sx, y: sy),
                    outerRadius: CGFloat(8.5 * popT),
                    rotation: revealAge * 5.0 + Double(sIdx),
                    fill: Color(red: 1.0, green: 0.92, blue: 0.28),
                    stroke: Color(red: 0.24, green: 0.12, blue: 0.02)
                )
            }

            if let targetResolved = resolvedImages[targetEntity.faceId] {
                let dPx = CGFloat(targetPose.diameter) * size.width * CGFloat(elasticPop)
                var tCtx = context
                tCtx.translateBy(x: targetCx, y: targetCy + joyBounceY)
                tCtx.rotate(by: .radians(joyTilt))
                tCtx.draw(
                    targetResolved,
                    in: CGRect(x: -dPx * 0.5, y: -dPx * 0.5, width: dPx, height: dPx)
                )
            }
        }

        // 5. Instant Tap Ripple / Starburst / Wrong-Tap X Feedback Effects
        for fx in viewModel.tapEffects {
            let age = nowMono - fx.createdAt
            guard age >= 0 && age < 0.75 else { continue }
            let progress = age / 0.75
            let alpha = max(0, 1.0 - pow(progress, 1.5))
            let px = CGFloat(fx.normalizedX) * size.width
            let py = CGFloat(fx.normalizedY) * size.height

            if fx.isCorrect && progress < 0.45 {
                CharacterSpriteRenderer.drawImpactBurst(
                    context: &context,
                    center: CGPoint(x: px, y: py),
                    outerRadius: CGFloat(18 + progress * 64),
                    rays: 8,
                    rotation: progress * 3.0,
                    fill: .yellow,
                    alpha: (1.0 - progress / 0.45) * 0.85
                )
            }

            let ringR = CGFloat(14.0 + progress * 38.0)
            let ringRect = CGRect(x: px - ringR, y: py - ringR, width: ringR * 2, height: ringR * 2)
            context.stroke(
                Path(ellipseIn: ringRect),
                with: .color((fx.isCorrect ? Color.yellow : Color.red).opacity(alpha)),
                lineWidth: 3.5
            )

            let popScale = progress < 0.18 ? (0.7 + (progress / 0.18) * 0.45) : 1.05
            let floatY = py - CGFloat(progress * 42.0)
            var lblCtx = context
            lblCtx.translateBy(x: px, y: floatY)
            lblCtx.scaleBy(x: CGFloat(popScale), y: CGFloat(popScale))
            let text = Text(fx.isCorrect ? "★ \(fx.label)" : "✕ \(fx.label)")
                .font(.system(size: 16, weight: .black, design: .rounded))
                .foregroundStyle((fx.isCorrect ? Color.yellow : Color(red: 1.0, green: 0.35, blue: 0.35)).opacity(alpha))
            lblCtx.draw(text, at: .zero)
        }
    }

    private func roundRevealCard(_ banner: RoundRevealBanner) -> some View {
        VStack(spacing: 4) {
            if banner.timedOut {
                Text("TIME'S UP!")
                    .font(.system(size: 20, weight: .black, design: .rounded))
                    .foregroundStyle(Color(red: 1.0, green: 0.42, blue: 0.36))
            } else {
                Text(banner.didLocalWin ? "YOU FOUND THEM!" : "\(banner.winnerName ?? "RIVAL") WAS FIRST!")
                    .font(.system(size: 19, weight: .black, design: .rounded))
                    .foregroundStyle(banner.didLocalWin ? Color(red: 1.0, green: 0.86, blue: 0.28) : .white)

                HStack(spacing: 12) {
                    if let ms = banner.reactionMs {
                        Label(String(format: "%.2fs", Double(ms) / 1000.0), systemImage: "bolt.fill")
                            .font(.system(size: 14, weight: .heavy, design: .monospaced))
                            .foregroundStyle(.cyan)
                    }
                    Text("+\(banner.pointsAwarded) PTS")
                        .font(.system(size: 14, weight: .black, design: .rounded))
                        .foregroundStyle(.green)
                    if let bonus = banner.timeBonusSeconds {
                        Text("+\(Int(bonus))s")
                            .font(.system(size: 14, weight: .black, design: .rounded))
                            .foregroundStyle(.yellow)
                    }
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(Color(red: 0.08, green: 0.09, blue: 0.14).opacity(0.94), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(
                    banner.didLocalWin ? Color(red: 1.0, green: 0.82, blue: 0.25) : Color.white.opacity(0.25),
                    lineWidth: 2
                )
        )
        .shadow(color: .black.opacity(0.6), radius: 14, y: 6)
    }

    private func disconnectOverlay(message: String) -> some View {
        ZStack {
            Color.black.opacity(0.75).ignoresSafeArea()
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
                .background(Color(red: 1.0, green: 0.80, blue: 0.25), in: Capsule())
            }
            .padding(28)
            .background(Color(red: 0.12, green: 0.13, blue: 0.19), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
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
