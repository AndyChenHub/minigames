import SwiftUI

/// Live adaptive-ProMotion TIMBER! endless tree-chopping Mario Party stage with branch-at-every-chop rhythm,
/// micro hit-stop tree drop, hand-rigged axe animations, streak golden-hour fever wash, and 0ms two-thumb zones.
public struct TimberGameView: View {
    @ObservedObject var viewModel: TimberViewModel
    let onExit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @GestureState private var isLeftDragActive = false
    @GestureState private var isRightDragActive = false
    @State private var showExitConfirm = false
    @State private var leftTouchActive = false
    @State private var rightTouchActive = false

    private var isMotionOff: Bool {
        ArcadeTheme.isUITestQuiesce || reduceMotion
    }

    public init(viewModel: TimberViewModel, onExit: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onExit = onExit
    }

    public var body: some View {
        ZStack {
            // Bright Mushroom Kingdom sky-to-woodland gradient with subtle warm fever lift on streaks
            LinearGradient(
                colors: [
                    Color(red: 0.14, green: 0.44, blue: 0.78),
                    Color(red: 0.28, green: 0.64, blue: 0.88),
                    Color(red: 0.46, green: 0.80, blue: 0.82)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            if case .finished = viewModel.phase {
                TimberResultsView(
                    viewModel: viewModel,
                    onPlayAgain: {
                        guard viewModel.phase == .finished else { return }
                        if viewModel.mode == .soloSprint {
                            viewModel.startSoloSprint(config: viewModel.activeConfig)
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
                    topHUDHeader
                    if viewModel.mode != .soloSprint {
                        liveRaceProgressStrip
                    }
                    treeArenaStage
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
                leftTouchActive = false
                rightTouchActive = false
            }
            viewModel.handleScenePhase(newPhase)
        }
        .onChange(of: showExitConfirm) { _, showing in
            if showing {
                leftTouchActive = false
                rightTouchActive = false
            }
            viewModel.setExitConfirmationPaused(showing)
        }
        .onChange(of: viewModel.phase) { _, _ in
            leftTouchActive = false
            rightTouchActive = false
        }
        .onDisappear {
            leftTouchActive = false
            rightTouchActive = false
        }
        .confirmationDialog("Leave this game?", isPresented: $showExitConfirm, titleVisibility: .visible) {
            Button("Leave Game", role: .destructive) {
                viewModel.leaveMatch()
                onExit()
            }
            Button("Keep Chopping", role: .cancel) {}
        }
    }

    // MARK: - Top Safe-Area HUD

    private var topHUDHeader: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    showExitConfirm = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .black))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Color.black.opacity(0.42), in: Circle())
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .accessibilityLabel("Leave Timber")
                .accessibilityIdentifier("timber.exitButton")
                .layoutPriority(2)

                Spacer(minLength: 4)

                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        TimberMiniAxeIcon()
                            .frame(width: 18, height: 18)
                        Text(
                            viewModel.mode == .soloSprint
                                ? "\(viewModel.engine.chops)"
                                : "\(viewModel.engine.chops)/\(viewModel.targetChops)"
                        )
                        .font(.system(size: 19, weight: .black, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .contentTransition(isMotionOff ? .identity : .numericText())
                    }

                    if viewModel.engine.currentStreak >= 5 {
                        HStack(spacing: 3) {
                            Image(systemName: "flame.fill")
                                .font(.system(size: 12, weight: .black))
                            Text("\(viewModel.engine.currentStreak)")
                                .font(.system(size: 13, weight: .black, design: .rounded))
                                .monospacedDigit()
                        }
                        .foregroundStyle(ArcadeTheme.gold)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Color.black.opacity(0.45), in: Capsule())
                .overlay(Capsule().stroke(streakAccentColor.opacity(0.65), lineWidth: 1.5))
                .accessibilityElement(children: .combine)
                .accessibilityLabel(
                    viewModel.mode == .soloSprint
                        ? "\(viewModel.engine.chops) chops, streak \(viewModel.engine.currentStreak)"
                        : "\(viewModel.engine.chops) of \(viewModel.targetChops) chops"
                )
                .accessibilityIdentifier("timber.chopsBadge")
                .layoutPriority(1)

                Spacer(minLength: 4)

                Group {
                    if viewModel.usesLives {
                        HStack(spacing: 3) {
                            ForEach(0..<max(1, viewModel.maxLives), id: \.self) { idx in
                                let alive = idx < viewModel.remainingLives
                                Image(systemName: alive ? "heart.fill" : "heart")
                                    .font(.system(size: viewModel.maxLives >= 5 ? 11.5 : 13.5, weight: .black))
                                    .foregroundStyle(alive ? ArcadeTheme.coral : Color.white.opacity(0.28))
                            }
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.45), in: Capsule())
                        .overlay(
                            Capsule().stroke(
                                viewModel.remainingLives <= 1 ? ArcadeTheme.coral.opacity(0.75) : Color.white.opacity(0.18),
                                lineWidth: 1
                            )
                        )
                    } else {
                        HStack(spacing: 4) {
                            Image(systemName: "timer")
                                .font(.system(size: 13, weight: .black))
                            Text(String(format: "%.1fs", viewModel.remainingSeconds))
                                .font(.system(size: 16, weight: .black, design: .monospaced))
                                .monospacedDigit()
                        }
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(viewModel.remainingSeconds <= 5.0 ? Color(red: 1.0, green: 0.35, blue: 0.35) : .white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(Color.black.opacity(0.45), in: Capsule())
                        .overlay(
                            Capsule().stroke(
                                viewModel.remainingSeconds <= 5.0 ? ArcadeTheme.coral.opacity(0.65) : Color.white.opacity(0.18),
                                lineWidth: 1
                            )
                        )
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(
                    viewModel.usesLives
                        ? "\(viewModel.remainingLives) of \(viewModel.maxLives) lives remaining"
                        : String(format: "%.1f seconds remaining", viewModel.remainingSeconds)
                )
                .accessibilityIdentifier("timber.timerBadge")
                .layoutPriority(2)
            }
            .padding(.horizontal, 10)

            if !viewModel.usesLives {
                GeometryReader { geo in
                    let fraction = max(0, min(1, viewModel.remainingSeconds / max(1, viewModel.maxDurationSeconds)))
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.black.opacity(0.32))
                        Capsule()
                            .fill(viewModel.remainingSeconds <= 5.0 ? ArcadeTheme.coral : streakAccentColor)
                            .frame(width: geo.size.width * CGFloat(fraction))
                    }
                }
                .frame(height: 5)
                .padding(.horizontal, 16)
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 8)
        .background {
            Color.black.opacity(0.24)
                .ignoresSafeArea(edges: .top)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var streakFeverIntensity: Double {
        let s = viewModel.engine.currentStreak
        if s >= 35 { return 1.0 }
        if s >= 20 { return 0.68 }
        if s >= 10 { return 0.38 }
        return 0.0
    }

    private var streakAccentColor: Color {
        let s = viewModel.engine.currentStreak
        if s >= 35 { return ArcadeTheme.stageAmber }
        if s >= 20 { return ArcadeTheme.gold }
        return ArcadeTheme.mint
    }

    // MARK: - Live Multiplayer Race Strip

    private var liveRaceProgressStrip: some View {
        VStack(spacing: 5) {
            ForEach(Array(viewModel.standings.prefix(4).enumerated()), id: \.element.id) { idx, stat in
                let fraction = min(1.0, Double(stat.chops) / Double(max(1, viewModel.targetChops)))
                HStack(spacing: 8) {
                    Group {
                        if idx == 0 {
                            Image(systemName: "crown.fill")
                                .font(.system(size: 11, weight: .black))
                                .foregroundStyle(ArcadeTheme.gold)
                                .accessibilityLabel("First place")
                        } else {
                            Text("#\(idx + 1)")
                                .font(.system(size: 11, weight: .black, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(ArcadeTheme.stageWhite.opacity(0.85))
                        }
                    }
                    .frame(width: 24)

                    Text(stat.displayName)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .frame(width: 68, alignment: .leading)

                    GeometryReader { barGeo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.14))
                            Capsule()
                                .fill(stat.playerId == viewModel.localPlayerId ? ArcadeTheme.mint : ArcadeTheme.gold)
                                .frame(width: max(8, barGeo.size.width * CGFloat(fraction)))
                        }
                    }
                    .frame(height: 8)

                    Text("\(stat.chops)")
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(ArcadeTheme.gold)
                        .frame(width: 30, alignment: .trailing)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.32))
    }

    // MARK: - Woodland Tree & Character Stage

    private var hasRecentActionBurst: Bool {
        let now = MonotonicClock.nowSeconds()
        return (viewModel.lastChopAtMonotonic > 0 && now - viewModel.lastChopAtMonotonic < 0.72)
            || (viewModel.lastSwingAtMonotonic > 0 && now - viewModel.lastSwingAtMonotonic < 0.22)
            || (viewModel.lastSideSwitchAtMonotonic > 0 && now - viewModel.lastSideSwitchAtMonotonic < 0.16)
            || (viewModel.lastPenaltyAtMonotonic > 0 && now - viewModel.lastPenaltyAtMonotonic < 0.72)
            || viewModel.isPenalized
    }

    private var treeArenaStage: some View {
        let motionOff = isMotionOff
        let parallaxOffsetX: CGFloat = motionOff ? 0 : (viewModel.engine.lumberjackSide == .left ? 6.0 : -6.0)
        let fever = streakFeverIntensity
        let burstActive = hasRecentActionBurst
        let timelinePaused = ArcadeTheme.isUITestQuiesce || (reduceMotion && !burstActive) || viewModel.isSoloPaused
        let frameInterval: TimeInterval? = burstActive ? nil : (1.0 / 30.0)

        return GeometryReader { geo in
            ZStack {
                // Golden-hour streak fever sky wash (10x / 20x / 35x+)
                if fever > 0.01 {
                    RadialGradient(
                        colors: [
                            Color(hex: 0xFFB020).opacity(0.34 * fever),
                            Color(hex: 0xEA580C).opacity(0.18 * fever),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.5, y: 0.14),
                        startRadius: 12,
                        endRadius: max(geo.size.width, geo.size.height) * 0.68
                    )
                    .animation(motionOff ? nil : .easeOut(duration: 0.35), value: fever)
                    .allowsHitTesting(false)
                }

                TimelineView(.animation(minimumInterval: frameInterval, paused: timelinePaused)) { _ in
                    let now = MonotonicClock.nowSeconds()
                    Canvas { context, size in
                        renderForestDynamicScene(
                            context: &context,
                            size: size,
                            now: now,
                            parallaxX: parallaxOffsetX,
                            fever: fever,
                            motionOff: motionOff
                        )
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .modifier(TimberShakeEffect(amount: motionOff ? 0 : 9, animatableData: CGFloat(viewModel.shakeTrigger)))
                .animation(motionOff ? nil : .easeOut(duration: 0.25), value: viewModel.shakeTrigger)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Timber Tree Arena")
                .accessibilityIdentifier("timber.arenaCanvas")

                // Independent Left / Right 0ms Touch-Down Zones + VoiceOver actions
                HStack(spacing: 0) {
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .updating($isLeftDragActive) { _, state, _ in
                                    state = true
                                }
                                .onChanged { _ in
                                    guard !leftTouchActive else { return }
                                    leftTouchActive = true
                                    viewModel.handleChopTap(side: .left)
                                }
                                .onEnded { _ in
                                    leftTouchActive = false
                                }
                        )
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Chop Left Side")
                        .accessibilityHint(viewModel.engine.segments.first?.branch == .left ? "Branch overhead on left" : "Safe side")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction {
                            viewModel.handleChopTap(side: .left)
                        }
                        .accessibilityIdentifier("timber.leftTapZone")

                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .updating($isRightDragActive) { _, state, _ in
                                    state = true
                                }
                                .onChanged { _ in
                                    guard !rightTouchActive else { return }
                                    rightTouchActive = true
                                    viewModel.handleChopTap(side: .right)
                                }
                                .onEnded { _ in
                                    rightTouchActive = false
                                }
                        )
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Chop Right Side")
                        .accessibilityHint(viewModel.engine.segments.first?.branch == .right ? "Branch overhead on right" : "Safe side")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction {
                            viewModel.handleChopTap(side: .right)
                        }
                        .accessibilityIdentifier("timber.rightTapZone")
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .onChange(of: isLeftDragActive) { _, active in
                    if !active { leftTouchActive = false }
                }
                .onChange(of: isRightDragActive) { _, active in
                    if !active { rightTouchActive = false }
                }

                VStack {
                    if viewModel.engine.chops == 0 && viewModel.phase == .playing {
                        Text("Tap the safe side opposite each branch")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Color.black.opacity(0.58), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.20), lineWidth: 1))
                            .padding(.top, 10)
                            .allowsHitTesting(false)
                    }

                    Spacer()

                    HStack {
                        tapHintPill(
                            label: "LEFT",
                            leadingChevron: true,
                            active: leftTouchActive,
                            isSafe: viewModel.phase == .playing && viewModel.engine.segments.first?.branch != .left
                        )
                        Spacer()
                        tapHintPill(
                            label: "RIGHT",
                            leadingChevron: false,
                            active: rightTouchActive,
                            isSafe: viewModel.phase == .playing && viewModel.engine.segments.first?.branch != .right
                        )
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 14)
                    .allowsHitTesting(false)
                }

                if case .readyLeadIn = viewModel.phase {
                    GameCountdownOverlay(
                        title: viewModel.mode == .soloSprint ? "TIMBER!" : "TIMBER! RACE",
                        subtitle: viewModel.mode == .soloSprint
                            ? "Chop opposite every branch"
                            : "First to \(viewModel.targetChops) chops wins",
                        accentColor: ArcadeTheme.mint,
                        countdownNumber: viewModel.countdownNumber
                    )
                } else if viewModel.showGoFlash {
                    GameCountdownOverlay(
                        title: "TIMBER!",
                        subtitle: "CHOP!",
                        accentColor: ArcadeTheme.mint,
                        countdownNumber: 0
                    )
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .background {
                // Rasterized static alpine ridge, sunlit hills, meadow turf & wildflowers (oversized for ±6pt parallax)
                TimberStaticWoodlandBackdrop(groundRatio: 0.84)
                    .frame(width: geo.size.width + 20, height: geo.size.height)
                    .offset(x: parallaxOffsetX)
                    .animation(motionOff ? nil : .easeOut(duration: 0.16), value: parallaxOffsetX)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .allowsHitTesting(false)
            }
            .clipped()
        }
    }

    private func tapHintPill(label: String, leadingChevron: Bool, active: Bool, isSafe: Bool) -> some View {
        HStack(spacing: 5) {
            if leadingChevron {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .black))
            }
            Text(label)
                .font(.system(size: 12.5, weight: .black, design: .rounded))
            if !leadingChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .black))
            }
        }
        .foregroundStyle(active ? ArcadeTheme.stageInk : .white.opacity(isSafe ? 0.96 : 0.68))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            active ? ArcadeTheme.mint : Color.black.opacity(isSafe ? 0.50 : 0.34),
            in: Capsule()
        )
        .overlay(
            Capsule().stroke(
                active ? Color.white.opacity(0.75) : (isSafe ? ArcadeTheme.mint.opacity(0.62) : Color.white.opacity(0.18)),
                lineWidth: isSafe ? 1.4 : 1.0
            )
        )
        .scaleEffect(active && !isMotionOff ? 0.94 : 1.0)
        .animation(isMotionOff ? nil : .spring(response: 0.14, dampingFraction: 0.6), value: active)
    }

    // MARK: - Dynamic Foreground Woodland Canvas

    private func renderForestDynamicScene(
        context: inout GraphicsContext,
        size: CGSize,
        now: Double,
        parallaxX: CGFloat,
        fever: Double,
        motionOff: Bool
    ) {
        let w = size.width
        let h = size.height
        let centerX = w * 0.5
        let groundY = h * 0.84
        let trunkWidth = min(w * 0.25, 102.0)
        let segHeight = min(h * 0.115, trunkWidth * 0.92)
        let stumpHeight = segHeight * 0.40
        let trunkBottomY = groundY - stumpHeight
        let ambT = motionOff ? 0.0 : now

        // 1. Drifting Volumetric Clouds, Swaying Evergreen Pines & Ambient Pollen / Fever Embers
        drawAmbientForestMotion(
            context: &context,
            w: w,
            h: h,
            groundY: groundY,
            ambT: ambT,
            parallaxX: parallaxX * 0.65,
            fever: fever,
            motionOff: motionOff
        )

        // 2. Clear Safe-vs-Threat Ground Cue beneath immediate bottom branch (segments[0])
        let sideOffset = trunkWidth * 1.03
        if let immediateBranch = viewModel.engine.segments.first?.branch, immediateBranch != .none {
            let threatSign: CGFloat = (immediateBranch == .left) ? -1.0 : 1.0
            let safeSign: CGFloat = -threatSign
            let threatX = centerX + threatSign * sideOffset
            let safeX = centerX + safeSign * sideOffset
            let padW = trunkWidth * 0.92
            let padH: CGFloat = 18

            // Soft warm coral-amber shadow directly below the threat branch
            context.fill(
                Path(ellipseIn: CGRect(x: threatX - padW * 0.5, y: groundY - padH * 0.36, width: padW, height: padH)),
                with: .radialGradient(
                    Gradient(colors: [
                        Color(hex: 0x7F1D1D).opacity(0.46),
                        Color(hex: 0xEF4444).opacity(0.18),
                        Color.clear
                    ]),
                    center: CGPoint(x: threatX, y: groundY + 2),
                    startRadius: 4,
                    endRadius: padW * 0.52
                )
            )

            // Fresh luminous mint landing cue under the safe chop stance
            let safePulse = motionOff ? 1.0 : (0.86 + 0.14 * sin(now * 6.0))
            context.fill(
                Path(ellipseIn: CGRect(x: safeX - padW * 0.5, y: groundY - padH * 0.36, width: padW, height: padH)),
                with: .radialGradient(
                    Gradient(colors: [
                        ArcadeTheme.mint.opacity(0.44 * safePulse),
                        Color(hex: 0xA7F3D0).opacity(0.16 * safePulse),
                        Color.clear
                    ]),
                    center: CGPoint(x: safeX, y: groundY + 2),
                    startRadius: 3,
                    endRadius: padW * 0.50
                )
            )
            context.stroke(
                Path(ellipseIn: CGRect(x: safeX - padW * 0.30, y: groundY - 3, width: padW * 0.60, height: 9)),
                with: .color(Color.white.opacity(0.38 * safePulse)),
                lineWidth: 1.4
            )
        }

        // 3. Tree Drop Physics with Crisp 35ms Micro Hit-Stop before Fall
        let rawChopAge = now - viewModel.lastChopAtMonotonic
        let hasActiveChop = rawChopAge >= 0 && viewModel.lastChopAtMonotonic > 0
        let hitStopDuration = 0.035
        let isInHitStop = !motionOff && hasActiveChop && rawChopAge < hitStopDuration
        let dropOffsetY: CGFloat
        let treeBounceScaleY: CGFloat
        let branchSpringSway: Double

        if !motionOff && hasActiveChop && rawChopAge < (hitStopDuration + 0.14) {
            if isInHitStop {
                dropOffsetY = -segHeight
                treeBounceScaleY = 1.015
                branchSpringSway = 0.05
            } else {
                let u = (rawChopAge - hitStopDuration) / 0.14
                if u < 0.65 {
                    let k = u / 0.65
                    let eased = 1.0 - pow(1.0 - k, 3.0)
                    dropOffsetY = -segHeight * CGFloat(1.0 - eased)
                    treeBounceScaleY = 1.0
                } else {
                    let k = (u - 0.65) / 0.35
                    let settle = sin(k * .pi)
                    dropOffsetY = CGFloat(settle * 3.5)
                    treeBounceScaleY = CGFloat(1.0 - settle * 0.028)
                }
                branchSpringSway = sin(u * .pi * 2.0) * (1.0 - u) * 0.08
            }
        } else {
            dropOffsetY = 0
            treeBounceScaleY = 1.0
            branchSpringSway = motionOff ? 0.0 : sin(now * 2.2) * 0.015
        }

        let bonkAge = now - viewModel.lastPenaltyAtMonotonic
        let bonkBranchShake: Double = (!motionOff && bonkAge >= 0 && bonkAge < 0.35 && viewModel.lastPenaltyAtMonotonic > 0)
            ? sin(bonkAge * 58.0) * (1.0 - bonkAge / 0.35) * 0.16
            : 0.0

        // 4. Flared Tree Root Stump with Ground Shadow & Pale Cut Surface Rim
        context.fill(
            Path(ellipseIn: CGRect(x: centerX - trunkWidth * 0.88, y: groundY - 4, width: trunkWidth * 1.76, height: 18)),
            with: .color(Color.black.opacity(0.26))
        )
        var stumpPath = Path()
        stumpPath.move(to: CGPoint(x: centerX - trunkWidth * 0.50, y: trunkBottomY))
        stumpPath.addLine(to: CGPoint(x: centerX + trunkWidth * 0.50, y: trunkBottomY))
        stumpPath.addLine(to: CGPoint(x: centerX + trunkWidth * 0.74, y: groundY + 8))
        stumpPath.addLine(to: CGPoint(x: centerX - trunkWidth * 0.74, y: groundY + 8))
        stumpPath.closeSubpath()
        context.fill(
            stumpPath,
            with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.42, green: 0.24, blue: 0.10),
                    Color(red: 0.62, green: 0.39, blue: 0.19),
                    Color(red: 0.34, green: 0.19, blue: 0.08)
                ]),
                startPoint: CGPoint(x: centerX - trunkWidth * 0.6, y: groundY),
                endPoint: CGPoint(x: centerX + trunkWidth * 0.6, y: groundY)
            )
        )
        context.fill(
            Path(ellipseIn: CGRect(x: centerX - trunkWidth * 0.48, y: trunkBottomY - 4, width: trunkWidth * 0.96, height: 8)),
            with: .color(Color(red: 0.93, green: 0.80, blue: 0.56))
        )
        context.stroke(stumpPath, with: .color(Color(red: 0.16, green: 0.09, blue: 0.04)), lineWidth: 3)

        // 5. Endless Tree Trunk Segments & Unified-Silhouette Branches
        let visibleSegments = viewModel.engine.segments
        let maxDraw = min(visibleSegments.count, Int(ceil(trunkBottomY / max(1, segHeight))) + 3)

        var treeCtx = context
        treeCtx.translateBy(x: centerX, y: trunkBottomY)
        treeCtx.scaleBy(x: 1.0, y: treeBounceScaleY)
        treeCtx.translateBy(x: -centerX, y: -trunkBottomY)

        for idx in 0..<maxDraw {
            let segment = visibleSegments[idx]
            let segBottomY = trunkBottomY - CGFloat(idx) * segHeight + dropOffsetY
            let segTopY = segBottomY - segHeight
            let segRect = CGRect(
                x: centerX - trunkWidth * 0.5,
                y: segTopY,
                width: trunkWidth,
                height: segHeight + 1.5
            )
            let swayAngle = branchSpringSway + (idx == 0 ? bonkBranchShake : 0.0)
            drawTrunkSegment(
                context: &treeCtx,
                rect: segRect,
                segment: segment,
                isImmediateThreat: (idx == 0 && segment.branch != .none),
                branchSwayRadians: swayAngle,
                castTopAO: idx < maxDraw - 1,
                notchSide: nil
            )
        }

        // Brief 35ms crisp contact hit-stop flash bar at the stump seam on chop impact
        if isInHitStop {
            let flashU = rawChopAge / hitStopDuration
            let sideSign: CGFloat = (viewModel.engine.lumberjackSide == .left) ? -1.0 : 1.0
            let notchX = centerX + sideSign * (trunkWidth * 0.44)
            let notchY = trunkBottomY - segHeight * 0.22
            let flashW = trunkWidth * CGFloat(0.68 + flashU * 0.36)
            let flashH = CGFloat(10.0 * (1.0 - flashU * 0.45))
            context.fill(
                Path(ellipseIn: CGRect(x: notchX - flashW * 0.5, y: notchY - flashH * 0.5, width: flashW, height: flashH)),
                with: .radialGradient(
                    Gradient(colors: [Color.white.opacity(0.95), Color(hex: 0xFDE68A).opacity(0.55), Color.clear]),
                    center: CGPoint(x: notchX, y: notchY),
                    startRadius: 1,
                    endRadius: flashW * 0.5
                )
            )
        }

        // 6. Flying Chopped Logs (pale wood-ring cut cap, wedge notch, sawdust spray & branch-side leaf burst)
        if !motionOff {
            for fx in viewModel.flyingLogs {
                let age = now - fx.createdAt
                guard age >= 0 && age < 0.62 else { continue }
                let t = age / 0.62
                let flyX = centerX + CGFloat(fx.flyDirection) * CGFloat(t * Double(w) * 0.78)
                let flyY = (trunkBottomY - segHeight * 0.5) - CGFloat(t * 92.0) + CGFloat(t * t * 270.0)
                let rot = Angle.radians(fx.flyDirection * t * 4.6)
                let struckSide: TreeSide = fx.flyDirection > 0 ? .left : .right
                let notchWorldX = centerX - CGFloat(fx.flyDirection) * (trunkWidth * 0.45)
                let notchWorldY = trunkBottomY - segHeight * 0.42

                if age < 0.14 {
                    let impactProg = age / 0.14
                    CharacterSpriteRenderer.drawImpactBurst(
                        context: &context,
                        center: CGPoint(x: notchWorldX, y: notchWorldY),
                        outerRadius: CGFloat(14 + impactProg * 26),
                        rays: 6,
                        rotation: impactProg * 1.1,
                        fill: Color(red: 1.0, green: 0.94, blue: 0.50),
                        alpha: (1.0 - impactProg) * 0.92
                    )
                }

                // World-space cream sawdust spray bursting outward from the struck axe notch
                if age < 0.36 {
                    let dustT = age / 0.36
                    let dustAlpha = max(0.0, 1.0 - dustT * dustT)
                    for sIdx in 0..<8 {
                        let spread = (Double(sIdx) - 3.5) * 0.34
                        let speed = 42.0 + Double((sIdx * 19) % 44)
                        let dirSign = (sIdx % 3 == 0) ? -fx.flyDirection : fx.flyDirection
                        let sx = notchWorldX + CGFloat(cos(spread) * speed * dustT * dirSign)
                        let sy = notchWorldY + CGFloat(sin(spread) * speed * 0.75 * dustT - 26.0 * dustT + 140.0 * dustT * dustT)
                        let sr: CGFloat = CGFloat(1.9 + Double(sIdx % 3) * 0.95) * CGFloat(1.0 - dustT * 0.4)
                        context.fill(
                            Path(ellipseIn: CGRect(x: sx - sr, y: sy - sr, width: sr * 2, height: sr * 2)),
                            with: .color(Color(red: 0.96, green: 0.85, blue: 0.62).opacity(dustAlpha * 0.90))
                        )
                    }
                }

                // Tumbled scalloped emerald leaf scatter emanating from the log's actual branch foliage side
                if fx.segment.branch != .none {
                    let branchDir: CGFloat = (fx.segment.branch == .left) ? -1.0 : 1.0
                    let leafOriginX = centerX + branchDir * (trunkWidth * 1.18)
                    let leafOriginY = trunkBottomY - segHeight * 0.66
                    let leafAlpha = max(0.0, 1.0 - pow(t, 1.65))
                    for lIdx in 0..<5 {
                        let hash = Double((fx.segment.id &* 17 + lIdx &* 31) % 100) / 100.0
                        let vx = Double(branchDir) * (28.0 + hash * 52.0) + fx.flyDirection * 32.0
                        let vy = -38.0 - Double(lIdx) * 14.0
                        let flutter = sin(t * 14.0 + Double(lIdx) * 1.7) * 9.0
                        let lx = leafOriginX + CGFloat(vx * t + flutter)
                        let ly = leafOriginY + CGFloat(vy * t + 195.0 * t * t)
                        var lCtx = context
                        lCtx.opacity = leafAlpha
                        lCtx.translateBy(x: lx, y: ly)
                        lCtx.rotate(by: .radians(t * Double(lIdx % 2 == 0 ? 5 : -5) + hash * 3.14))
                        let leafCol = (lIdx % 2 == 0)
                            ? Color(red: 0.30, green: 0.86, blue: 0.38)
                            : Color(red: 0.18, green: 0.68, blue: 0.28)
                        lCtx.fill(Path(ellipseIn: CGRect(x: -5.5, y: -3.0, width: 11, height: 6)), with: .color(leafCol))
                    }
                }

                var logCtx = context
                logCtx.opacity = max(0, 1.0 - pow(t, 1.85))
                logCtx.translateBy(x: flyX, y: flyY)
                logCtx.rotate(by: rot)
                let localRect = CGRect(x: -trunkWidth * 0.5, y: -segHeight * 0.5, width: trunkWidth, height: segHeight)
                drawTrunkSegment(
                    context: &logCtx,
                    rect: localRect,
                    segment: fx.segment,
                    isImmediateThreat: false,
                    branchSwayRadians: 0,
                    castTopAO: false,
                    notchSide: struckSide
                )

                // Fresh pale exposed wood-ring cut cap along the top rim of the flying cylinder
                let capRect = CGRect(x: localRect.minX + 2, y: localRect.minY - 5.5, width: localRect.width - 4, height: 11)
                logCtx.fill(Path(ellipseIn: capRect), with: .color(Color(red: 0.94, green: 0.82, blue: 0.58)))
                logCtx.stroke(Path(ellipseIn: capRect), with: .color(Color(red: 0.28, green: 0.16, blue: 0.07)), lineWidth: 1.6)
                logCtx.stroke(
                    Path(ellipseIn: capRect.insetBy(dx: localRect.width * 0.16, dy: 2.2)),
                    with: .color(Color(red: 0.72, green: 0.52, blue: 0.28).opacity(0.62)),
                    lineWidth: 1.1
                )
                logCtx.stroke(
                    Path(ellipseIn: capRect.insetBy(dx: localRect.width * 0.32, dy: 3.6)),
                    with: .color(Color(red: 0.64, green: 0.44, blue: 0.22).opacity(0.55)),
                    lineWidth: 1.0
                )

                // Spinning carved wood splinters trailing the flying segment
                for chipIdx in 0..<4 {
                    let seedA = (Double(chipIdx) - 1.5) * 0.48
                    let spd = 62.0 + Double(chipIdx % 3) * 26.0
                    let cx = CGFloat(cos(seedA) * t * spd * fx.flyDirection)
                    let cy = CGFloat(sin(seedA) * t * 52.0 - t * 32.0 + t * t * 130.0)
                    var chipCtx = logCtx
                    chipCtx.translateBy(x: cx, y: cy)
                    chipCtx.rotate(by: .radians(t * Double(chipIdx + 2) * 5.2))
                    chipCtx.fill(
                        Path(roundedRect: CGRect(x: -6, y: -2.4, width: 12, height: 4.8), cornerRadius: 1.8),
                        with: .color(Color(red: 0.95, green: 0.78, blue: 0.48))
                    )
                }
            }
        }

        // 7. Animated Character with Smooth Side Dash & Hand-Rigged Axe Swing
        let swingAge = now - viewModel.lastSwingAtMonotonic
        let isSwinging = !motionOff && swingAge >= 0 && swingAge < 0.14 && viewModel.lastSwingAtMonotonic > 0
        let swingProgress = isSwinging ? (swingAge / 0.14) : 0.0
        let penaltyRemaining = max(0.0, viewModel.penaltyEndsAtMonotonic - now)
        let showStun = viewModel.isPenalized && penaltyRemaining > 0.005

        let dashAge = now - viewModel.lastSideSwitchAtMonotonic
        let targetX = centerX + CGFloat(viewModel.engine.lumberjackSide.rawValue) * sideOffset
        let startX = centerX + CGFloat(viewModel.previousLumberjackSide.rawValue) * sideOffset
        let jackX: CGFloat
        if !motionOff && dashAge >= 0 && dashAge < 0.065 && viewModel.lastSideSwitchAtMonotonic > 0 {
            let u = dashAge / 0.065
            let eased = 1.0 - pow(1.0 - u, 3.0)
            jackX = startX + (targetX - startX) * CGFloat(eased)
            CharacterSpriteRenderer.drawDustPuff(
                context: &context,
                center: CGPoint(x: startX, y: groundY - 6),
                radius: CGFloat(10 + u * 12),
                color: .white,
                alpha: (1.0 - u) * 0.75
            )
        } else {
            jackX = targetX
        }

        drawPlayableWoodcutter(
            context: &context,
            character: viewModel.localCharacter,
            side: viewModel.engine.lumberjackSide,
            jackX: jackX,
            trunkWidth: trunkWidth,
            groundY: groundY,
            isSwinging: isSwinging,
            swingProgress: swingProgress,
            isStunned: showStun,
            bonkAge: bonkAge,
            penaltyRemaining: penaltyRemaining,
            now: now,
            motionOff: motionOff
        )

        // 8. Floating Score / Combo / BONK Popups (clamped cleanly within 375pt viewport edges)
        let minPopupX: CGFloat = min(72, w * 0.5)
        let maxPopupX: CGFloat = max(minPopupX, w - 72)
        for popup in viewModel.popups {
            let age = now - popup.createdAt
            guard age >= 0 && age < 0.65 else { continue }
            let progress = age / 0.65
            let popScale = motionOff
                ? 1.0
                : (progress < 0.18 ? (0.65 + (progress / 0.18) * 0.5) : (1.15 - (progress - 0.18) * 0.25))
            let alpha = max(0, 1.0 - pow(progress, 1.6))
            let sideSign: CGFloat = (popup.side == .left) ? -1 : 1
            let rawPx = centerX + sideSign * sideOffset
            let px = min(maxPopupX, max(minPopupX, rawPx))
            let py = (trunkBottomY - segHeight * 1.48) - CGFloat((motionOff ? 0.2 : progress) * 58.0)

            var popCtx = context
            popCtx.translateBy(x: px, y: py)
            popCtx.scaleBy(x: CGFloat(popScale), y: CGFloat(popScale))

            if popup.isComboMilestone {
                popCtx.fill(
                    Path(ellipseIn: CGRect(x: -56, y: -16, width: 112, height: 32)),
                    with: .radialGradient(
                        Gradient(colors: [ArcadeTheme.gold.opacity(alpha * 0.42), Color.clear]),
                        center: .zero,
                        startRadius: 4,
                        endRadius: 56
                    )
                )
            }

            let fontSize: CGFloat = popup.isPenalty ? 18.5 : (popup.isComboMilestone ? 18.0 : 16.0)
            let textColor: Color = popup.isPenalty
                ? Color(red: 1.0, green: 0.32, blue: 0.28)
                : (popup.isComboMilestone ? Color(hex: 0xFFE66D) : Color(red: 1.0, green: 0.92, blue: 0.30))

            let shadowText = Text(popup.text)
                .font(.system(size: fontSize, weight: .black, design: .rounded))
                .foregroundStyle(Color.black.opacity(alpha * 0.72))
            popCtx.draw(shadowText, at: CGPoint(x: 1.5, y: 2.0))

            let label = Text(popup.text)
                .font(.system(size: fontSize, weight: .black, design: .rounded))
                .foregroundStyle(textColor.opacity(alpha))
            popCtx.draw(label, at: .zero)
        }
    }

    private func drawAmbientForestMotion(
        context: inout GraphicsContext,
        w: CGFloat,
        h: CGFloat,
        groundY: CGFloat,
        ambT: Double,
        parallaxX: CGFloat,
        fever: Double,
        motionOff: Bool
    ) {
        // Volumetric drifting sunlit clouds
        let cloudColor = fever > 0.5 ? Color(red: 1.0, green: 0.95, blue: 0.86) : Color.white
        for i in 0..<4 {
            let speed = 9.0 + Double(i) * 4.0
            let cx = CGFloat((Double(i) * 145.0 + ambT * speed).truncatingRemainder(dividingBy: Double(w + 150))) - 75 + parallaxX * 0.45
            let cy = h * CGFloat(0.09 + Double(i % 2) * 0.11)
            let cr: CGFloat = CGFloat(24 + (i % 3) * 8)
            CharacterSpriteRenderer.drawDustPuff(
                context: &context,
                center: CGPoint(x: cx, y: cy),
                radius: cr,
                color: cloudColor,
                alpha: 0.74
            )
        }

        // Swaying 3-tier sculpted evergreen pines
        let pinePositions: [(CGFloat, CGFloat, Double)] = [
            (0.07, 94, 0.0), (0.18, 68, 1.3), (0.82, 74, 2.2), (0.93, 98, 3.5)
        ]
        for (xFrac, height, phase) in pinePositions {
            let px = w * xFrac + parallaxX
            let baseSway = motionOff ? CGFloat(0) : CGFloat(sin(ambT * 1.9 + phase) * 2.8)
            context.fill(
                Path(CGRect(x: px - 4, y: groundY - 14, width: 8, height: 14)),
                with: .color(Color(red: 0.34, green: 0.20, blue: 0.10))
            )
            for tier in 0..<3 {
                let frac = CGFloat(tier) / 3.0
                let tierBottom = groundY - 10 - height * frac * 0.56
                let tierTop = tierBottom - height * (0.48 - frac * 0.07)
                let halfW = height * (0.31 - frac * 0.07)
                let tipSway = baseSway * (0.45 + frac * 0.65)
                var bough = Path()
                bough.move(to: CGPoint(x: px + tipSway, y: tierTop))
                bough.addQuadCurve(
                    to: CGPoint(x: px + halfW, y: tierBottom),
                    control: CGPoint(x: px + halfW * 0.62 + tipSway * 0.4, y: (tierTop + tierBottom) * 0.55)
                )
                bough.addQuadCurve(
                    to: CGPoint(x: px - halfW, y: tierBottom),
                    control: CGPoint(x: px, y: tierBottom + 5)
                )
                bough.addQuadCurve(
                    to: CGPoint(x: px + tipSway, y: tierTop),
                    control: CGPoint(x: px - halfW * 0.62 + tipSway * 0.4, y: (tierTop + tierBottom) * 0.55)
                )
                bough.closeSubpath()
                let gCol = tier == 2
                    ? Color(red: 0.14, green: 0.52, blue: 0.28)
                    : (tier == 1 ? Color(red: 0.11, green: 0.44, blue: 0.24) : Color(red: 0.08, green: 0.35, blue: 0.20))
                context.fill(bough, with: .color(gCol))
            }
        }

        guard !motionOff else { return }

        // Sunlit woodland pollen motes
        for i in 0..<7 {
            let mx = CGFloat((Double(i) * 71.0 + ambT * (12.0 + Double(i % 3) * 4.0)).truncatingRemainder(dividingBy: Double(max(1, w))))
            let my = groundY * CGFloat(0.28 + Double(i % 4) * 0.16) + CGFloat(sin(ambT * 1.6 + Double(i) * 1.4) * 9.0)
            let mr: CGFloat = CGFloat(2.0 + Double(i % 2) * 1.2)
            context.fill(
                Path(ellipseIn: CGRect(x: mx - mr, y: my - mr, width: mr * 2, height: mr * 2)),
                with: .color(Color(red: 1.0, green: 0.96, blue: 0.68).opacity(0.42))
            )
        }

        // Streak fever rising embers & subtle outer vertical wind wisps (zero conic starburst rays)
        if fever > 0.01 {
            let emberCount = fever >= 0.9 ? 12 : (fever >= 0.6 ? 8 : 5)
            for i in 0..<emberCount {
                let cycle = (ambT * (0.42 + Double(i % 3) * 0.14) + Double(i) * 0.29).truncatingRemainder(dividingBy: 1.0)
                let ex = w * CGFloat(0.08 + Double((i * 37) % 84) / 100.0) + CGFloat(sin(ambT * 3.1 + Double(i)) * 8.0)
                let ey = groundY - CGFloat(cycle) * (groundY * 0.78)
                let er: CGFloat = CGFloat(2.1 + Double(i % 2) * 1.3) * CGFloat(1.0 - cycle * 0.45)
                let ea = sin(cycle * .pi) * 0.72 * fever
                context.fill(
                    Path(ellipseIn: CGRect(x: ex - er, y: ey - er, width: er * 2, height: er * 2)),
                    with: .color((i % 2 == 0 ? ArcadeTheme.gold : Color(hex: 0xF97316)).opacity(ea))
                )
            }

            let wispXFracs: [CGFloat] = [0.04, 0.09, 0.91, 0.96]
            for (idx, xf) in wispXFracs.enumerated() {
                let cycle = (ambT * (1.8 + Double(idx % 2) * 0.5) + Double(idx) * 0.37).truncatingRemainder(dividingBy: 1.0)
                let wx = w * xf
                let wy = CGFloat(cycle) * (groundY + 70) - 70
                let len: CGFloat = CGFloat(38 + (idx % 2) * 24)
                var streak = Path()
                streak.move(to: CGPoint(x: wx, y: wy))
                streak.addLine(to: CGPoint(x: wx, y: wy + len))
                context.stroke(
                    streak,
                    with: .linearGradient(
                        Gradient(colors: [Color.clear, Color(hex: 0xFEF3C7).opacity(0.24 * fever), Color.clear]),
                        startPoint: CGPoint(x: wx, y: wy),
                        endPoint: CGPoint(x: wx, y: wy + len)
                    ),
                    style: StrokeStyle(lineWidth: 2.0, lineCap: .round)
                )
            }
        }
    }

    private func drawTrunkSegment(
        context: inout GraphicsContext,
        rect: CGRect,
        segment: TreeSegment,
        isImmediateThreat: Bool,
        branchSwayRadians: Double,
        castTopAO: Bool,
        notchSide: TreeSide?
    ) {
        // Branch anchored slightly higher on the segment for clean head clearance and readable gaps
        if segment.branch != .none {
            let isLeft = (segment.branch == .left)
            let branchLen = rect.width * 1.12
            let branchH = rect.height * 0.24
            let attachX = isLeft ? rect.minX + 6 : rect.maxX - 6
            let attachY = rect.minY + rect.height * 0.34

            var bCtx = context
            bCtx.translateBy(x: attachX, y: attachY)
            bCtx.rotate(by: .radians(isLeft ? -branchSwayRadians : branchSwayRadians))

            let bRect = CGRect(
                x: isLeft ? -branchLen : 0,
                y: -branchH * 0.5,
                width: branchLen,
                height: branchH
            )
            let branchPath = Path(roundedRect: bRect, cornerRadius: branchH * 0.45)
            bCtx.fill(
                branchPath,
                with: .linearGradient(
                    Gradient(colors: [Color(red: 0.60, green: 0.36, blue: 0.17), Color(red: 0.34, green: 0.18, blue: 0.08)]),
                    startPoint: CGPoint(x: bRect.midX, y: bRect.minY),
                    endPoint: CGPoint(x: bRect.midX, y: bRect.maxY)
                )
            )
            bCtx.stroke(branchPath, with: .color(Color(red: 0.16, green: 0.08, blue: 0.03)), lineWidth: 2.4)

            // Unified 3-lobe scalloped evergreen silhouette: pass 1 strokes all lobes, pass 2 fills gradients (zero interior seam lines)
            let leafCenterX = isLeft ? -branchLen * 0.66 : branchLen * 0.66
            let leafW = branchLen * 0.86
            let leafH = rect.height * 0.56
            let backLobe = CGRect(x: leafCenterX - leafW * 0.54, y: -leafH * 0.46, width: leafW * 0.56, height: leafH * 0.78)
            let frontLobe = CGRect(x: leafCenterX - leafW * 0.02, y: -leafH * 0.44, width: leafW * 0.56, height: leafH * 0.78)
            let crownLobe = CGRect(x: leafCenterX - leafW * 0.38, y: -leafH * 0.64, width: leafW * 0.76, height: leafH * 0.88)
            let lobes = [backLobe, frontLobe, crownLobe]
            let rimColor = isImmediateThreat ? Color(red: 1.0, green: 0.90, blue: 0.28) : Color(red: 0.06, green: 0.26, blue: 0.12)
            let rimPad: CGFloat = isImmediateThreat ? 3.2 : 2.2

            for lobe in lobes {
                bCtx.fill(Path(ellipseIn: lobe.insetBy(dx: -rimPad, dy: -rimPad)), with: .color(rimColor))
            }
            for lobe in lobes {
                bCtx.fill(
                    Path(ellipseIn: lobe),
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(red: 0.40, green: 0.92, blue: 0.42),
                            Color(red: 0.12, green: 0.54, blue: 0.22)
                        ]),
                        startPoint: CGPoint(x: lobe.midX, y: lobe.minY),
                        endPoint: CGPoint(x: lobe.midX, y: lobe.maxY)
                    )
                )
            }
            let shineRect = CGRect(
                x: crownLobe.minX + crownLobe.width * 0.18,
                y: crownLobe.minY + 3,
                width: crownLobe.width * 0.52,
                height: crownLobe.height * 0.28
            )
            bCtx.fill(Path(ellipseIn: shineRect), with: .color(Color.white.opacity(0.32)))

            if segment.barkVariant % 2 == 0 {
                let berryX = leafCenterX + (isLeft ? -leafW * 0.14 : leafW * 0.14)
                bCtx.fill(
                    Path(ellipseIn: CGRect(x: berryX - 3, y: -2, width: 6, height: 6)),
                    with: .color(Color(red: 1.0, green: 0.36, blue: 0.32))
                )
            }
        }

        // Main cedar trunk block with cylindrical lighting, bark grooves, knots & underside AO seam
        let shadeShift = (segment.id % 2 == 0) ? 0.0 : -0.042
        let baseHighlight = Color(red: 0.74 + shadeShift, green: 0.50 + shadeShift, blue: 0.26 + shadeShift)
        let baseMid = Color(red: 0.60 + shadeShift, green: 0.38 + shadeShift, blue: 0.18 + shadeShift)
        let baseDark = Color(red: 0.38 + shadeShift, green: 0.22 + shadeShift, blue: 0.10 + shadeShift)

        let trunkPath = Path(rect)
        context.fill(
            trunkPath,
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: baseDark, location: 0.0),
                    .init(color: baseHighlight, location: 0.34),
                    .init(color: baseMid, location: 0.68),
                    .init(color: baseDark, location: 1.0)
                ]),
                startPoint: CGPoint(x: rect.minX, y: rect.midY),
                endPoint: CGPoint(x: rect.maxX, y: rect.midY)
            )
        )

        let grainOffset = CGFloat(segment.barkVariant - 1) * rect.width * 0.18
        let grain1 = CGRect(x: rect.midX + grainOffset - 3, y: rect.minY + 7, width: 5.5, height: max(4, rect.height - 14))
        context.fill(Path(roundedRect: grain1, cornerRadius: 2.7), with: .color(Color.black.opacity(0.16)))
        let grain2 = CGRect(x: rect.midX - grainOffset * 0.8 - 1.5, y: rect.minY + 12, width: 3.2, height: rect.height * 0.52)
        context.fill(Path(roundedRect: grain2, cornerRadius: 1.6), with: .color(Color.black.opacity(0.11)))
        if segment.id % 3 == 0 {
            let knot = CGRect(x: rect.midX - grainOffset * 0.5 - 5, y: rect.midY - 6, width: 10, height: 12)
            context.stroke(Path(ellipseIn: knot), with: .color(Color(red: 0.24, green: 0.12, blue: 0.05).opacity(0.36)), lineWidth: 1.6)
        }

        // Cast underside AO shadow beneath the stacked segment above
        if castTopAO {
            let topShadowRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 8)
            context.fill(
                Path(topShadowRect),
                with: .linearGradient(
                    Gradient(colors: [Color.black.opacity(0.24), Color.clear]),
                    startPoint: CGPoint(x: rect.midX, y: topShadowRect.minY),
                    endPoint: CGPoint(x: rect.midX, y: topShadowRect.maxY)
                )
            )
        }
        // Bottom ambient occlusion groove seam
        let bottomAORect = CGRect(x: rect.minX, y: rect.maxY - 6, width: rect.width, height: 6)
        context.fill(
            Path(bottomAORect),
            with: .linearGradient(
                Gradient(colors: [Color.clear, Color.black.opacity(0.26)]),
                startPoint: CGPoint(x: rect.midX, y: bottomAORect.minY),
                endPoint: CGPoint(x: rect.midX, y: bottomAORect.maxY)
            )
        )

        // Fresh pale diagonal axe wedge notch on flying severed logs
        if let notchSide {
            let isLeft = (notchSide == .left)
            let edgeX = isLeft ? rect.minX : rect.maxX
            let insetX = isLeft ? rect.minX + rect.width * 0.26 : rect.maxX - rect.width * 0.26
            let notchY = rect.midY + rect.height * 0.12
            var wedge = Path()
            wedge.move(to: CGPoint(x: edgeX, y: notchY - 11))
            wedge.addLine(to: CGPoint(x: insetX, y: notchY))
            wedge.addLine(to: CGPoint(x: edgeX, y: notchY + 9))
            wedge.closeSubpath()
            context.fill(wedge, with: .color(Color(red: 0.96, green: 0.85, blue: 0.62)))
            context.stroke(wedge, with: .color(Color(red: 0.42, green: 0.24, blue: 0.10)), lineWidth: 1.3)
        }

        context.stroke(trunkPath, with: .color(Color(red: 0.16, green: 0.09, blue: 0.04)), lineWidth: 2.5)
    }

    private func drawPlayableWoodcutter(
        context: inout GraphicsContext,
        character: PlayableCharacter,
        side: TreeSide,
        jackX: CGFloat,
        trunkWidth: CGFloat,
        groundY: CGFloat,
        isSwinging: Bool,
        swingProgress: Double,
        isStunned: Bool,
        bonkAge: Double,
        penaltyRemaining: Double,
        now: Double,
        motionOff: Bool
    ) {
        let scale = min(1.16, max(0.84, trunkWidth / 86.0))
        let facingRight = (side == .left)
        let pose: CharacterAnimPose = isStunned ? .eliminated : (isSwinging ? .chopping : .idle)
        let bonkSquash = (!motionOff && bonkAge >= 0 && bonkAge < 0.20 && viewModel.lastPenaltyAtMonotonic > 0)
            ? (1.0 - bonkAge / 0.20)
            : 0.0
        let spriteTime = motionOff ? 0.0 : now
        let footPoint = CGPoint(x: jackX, y: groundY + 2)

        // Subtle golden rhythm aura beneath woodcutter during active chop streaks
        let recentChopAge = now - viewModel.lastChopAtMonotonic
        if !motionOff && !isStunned && viewModel.engine.currentStreak >= 10 && recentChopAge >= 0 && recentChopAge < 0.55 {
            let auraAlpha = (1.0 - recentChopAge / 0.55) * 0.36
            let auraR = 48 * scale
            context.fill(
                Path(ellipseIn: CGRect(x: jackX - auraR, y: groundY - 38 * scale - auraR * 0.5, width: auraR * 2, height: auraR * 1.45)),
                with: .radialGradient(
                    Gradient(colors: [streakAccentColor.opacity(auraAlpha), .clear]),
                    center: CGPoint(x: jackX, y: groundY - 30 * scale),
                    startRadius: 6,
                    endRadius: auraR
                )
            )
        }

        // 1. Articulated full-body character sprite
        CharacterSpriteRenderer.drawFullBody(
            context: &context,
            character: character,
            footPoint: footPoint,
            scale: scale,
            facingRight: facingRight,
            pose: pose,
            time: spriteTime,
            altitude: 0,
            velocityY: 0,
            landingSquash: bonkSquash,
            actionProgress: swingProgress
        )

        // 2. Woodcutter axe anchored directly to CharacterSpriteRenderer's articulated front glove
        let handAnchor = CharacterSpriteRenderer.choppingHandAnchor(
            for: character,
            actionProgress: isSwinging ? swingProgress : 0.0,
            idleTime: spriteTime,
            facingRight: facingRight
        )
        let handCanvasPoint = CGPoint(
            x: footPoint.x + handAnchor.x * scale,
            y: footPoint.y + handAnchor.y * scale
        )
        let swingAngle: Double
        if isSwinging {
            let curve = CharacterSpriteRenderer.chopSwingProgress(raw: swingProgress)
            swingAngle = -0.95 + curve * 1.76
        } else if isStunned {
            swingAngle = -1.45 + (motionOff ? 0.0 : sin(now * 20.0) * 0.15)
        } else {
            swingAngle = -0.68 + (motionOff ? 0.0 : sin(now * 4.2) * 0.06)
        }

        let outline = Color(red: 0.08, green: 0.08, blue: 0.12)
        var axeCtx = context
        axeCtx.translateBy(x: handCanvasPoint.x, y: handCanvasPoint.y)
        axeCtx.scaleBy(x: (facingRight ? 1.0 : -1.0) * scale, y: scale)
        axeCtx.rotate(by: .radians(swingAngle))

        let handle = Path(roundedRect: CGRect(x: -10, y: -3.5, width: 41, height: 7), cornerRadius: 3)
        axeCtx.fill(
            handle,
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.78, green: 0.52, blue: 0.26), Color(red: 0.52, green: 0.30, blue: 0.12)]),
                startPoint: CGPoint(x: 0, y: -3.5),
                endPoint: CGPoint(x: 0, y: 3.5)
            )
        )
        axeCtx.fill(Path(roundedRect: CGRect(x: -5, y: -3.6, width: 10, height: 7.2), cornerRadius: 1.5), with: .color(Color(red: 0.36, green: 0.16, blue: 0.08)))
        axeCtx.stroke(handle, with: .color(outline), lineWidth: 1.9)

        var blade = Path()
        blade.move(to: CGPoint(x: 23, y: -12))
        blade.addLine(to: CGPoint(x: 37, y: -15.5))
        blade.addQuadCurve(to: CGPoint(x: 37, y: 15.5), control: CGPoint(x: 47, y: 0))
        blade.addLine(to: CGPoint(x: 23, y: 12))
        blade.closeSubpath()
        axeCtx.fill(
            blade,
            with: .linearGradient(
                Gradient(colors: [.white, Color(red: 0.76, green: 0.86, blue: 0.96), Color(red: 0.48, green: 0.58, blue: 0.72)]),
                startPoint: CGPoint(x: 35, y: -15),
                endPoint: CGPoint(x: 31, y: 15)
            )
        )
        var edge = Path()
        edge.move(to: CGPoint(x: 36, y: -14))
        edge.addQuadCurve(to: CGPoint(x: 36, y: 14), control: CGPoint(x: 45, y: 0))
        axeCtx.stroke(edge, with: .color(.white.opacity(0.92)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        axeCtx.stroke(blade, with: .color(outline), lineWidth: 2.0)

        // Variable-width tapered crescent smear during the active downward snap
        if isSwinging && !motionOff && swingProgress >= 0.16 && swingProgress <= 0.62 {
            let strikeU = (swingProgress - 0.16) / 0.46
            let smearAlpha = sin(strikeU * .pi) * 0.92
            let tailA = max(-1.38, swingAngle - 1.25 * (1.0 - strikeU * 0.35))
            var slashCtx = context
            slashCtx.translateBy(x: handCanvasPoint.x, y: handCanvasPoint.y)
            slashCtx.scaleBy(x: (facingRight ? 1.0 : -1.0) * scale, y: scale)
            CharacterSpriteRenderer.drawMotionSmearArc(
                context: &slashCtx,
                center: .zero,
                radius: 39,
                tailAngle: tailA,
                leadAngle: swingAngle + 0.04,
                maxThickness: 13.5,
                outerColor: Color(red: 1.0, green: 0.90, blue: 0.42),
                coreColor: .white,
                alpha: smearAlpha
            )
        }

        // 3. 0.5s bonk recovery bar above character when stunned
        if isStunned {
            let barY = groundY - 114 * scale
            let frac = max(0, min(1, penaltyRemaining / TimberTreeEngine.wrongSidePenaltySeconds))
            let barW: CGFloat = 58
            let barRect = CGRect(x: jackX - barW * 0.5, y: barY, width: barW, height: 8)
            context.fill(Path(roundedRect: barRect, cornerRadius: 4), with: .color(Color.black.opacity(0.68)))
            context.fill(
                Path(roundedRect: CGRect(x: barRect.minX, y: barRect.minY, width: barW * CGFloat(frac), height: 8), cornerRadius: 4),
                with: .color(ArcadeTheme.coral)
            )
            context.stroke(Path(roundedRect: barRect, cornerRadius: 4), with: .color(.white.opacity(0.6)), lineWidth: 1)
        }
    }

    private func disconnectOverlay(message: String) -> some View {
        ZStack {
            Color.black.opacity(0.75).ignoresSafeArea()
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

// MARK: - Rasterized Static Woodland Backdrop Layer

private struct TimberStaticWoodlandBackdrop: View {
    let groundRatio: CGFloat

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let groundY = h * groundRatio

            // Soft upper-left solar radial glow
            let sunCenter = CGPoint(x: w * 0.16, y: h * 0.12)
            context.fill(
                Path(ellipseIn: CGRect(x: sunCenter.x - 165, y: sunCenter.y - 165, width: 330, height: 330)),
                with: .radialGradient(
                    Gradient(colors: [Color(red: 1.0, green: 0.96, blue: 0.78).opacity(0.36), .clear]),
                    center: sunCenter,
                    startRadius: 8,
                    endRadius: 165
                )
            )

            // Subtle atmospheric horizon haze separating sky from alpine ridges
            context.fill(
                Path(CGRect(x: 0, y: groundY - 190, width: w, height: 190)),
                with: .linearGradient(
                    Gradient(colors: [Color.clear, Color(red: 0.78, green: 0.95, blue: 0.92).opacity(0.22)]),
                    startPoint: CGPoint(x: w * 0.5, y: groundY - 190),
                    endPoint: CGPoint(x: w * 0.5, y: groundY)
                )
            )

            // Distant misty mountain ridge
            var farRidge = Path()
            farRidge.move(to: CGPoint(x: 0, y: groundY))
            farRidge.addLine(to: CGPoint(x: 0, y: groundY - 122))
            farRidge.addQuadCurve(to: CGPoint(x: w * 0.34, y: groundY - 158), control: CGPoint(x: w * 0.17, y: groundY - 180))
            farRidge.addQuadCurve(to: CGPoint(x: w * 0.70, y: groundY - 118), control: CGPoint(x: w * 0.52, y: groundY - 104))
            farRidge.addQuadCurve(to: CGPoint(x: w, y: groundY - 148), control: CGPoint(x: w * 0.86, y: groundY - 172))
            farRidge.addLine(to: CGPoint(x: w, y: groundY))
            farRidge.closeSubpath()
            context.fill(
                farRidge,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.22, green: 0.56, blue: 0.62).opacity(0.56),
                        Color(red: 0.14, green: 0.44, blue: 0.46).opacity(0.46)
                    ]),
                    startPoint: CGPoint(x: w * 0.5, y: groundY - 180),
                    endPoint: CGPoint(x: w * 0.5, y: groundY)
                )
            )

            // Layered rounded hills
            let hills: [(CGFloat, CGFloat, CGFloat, Color, Color)] = [
                (0.14, 166, 148, Color(red: 0.24, green: 0.68, blue: 0.40), Color(red: 0.12, green: 0.46, blue: 0.28)),
                (0.86, 188, 166, Color(red: 0.20, green: 0.62, blue: 0.36), Color(red: 0.10, green: 0.42, blue: 0.26)),
                (0.50, 142, 108, Color(red: 0.28, green: 0.72, blue: 0.42), Color(red: 0.14, green: 0.50, blue: 0.30))
            ]
            for (xf, rw, rh, topCol, botCol) in hills {
                let hx = w * xf
                let rect = CGRect(x: hx - rw * 0.5, y: groundY - rh, width: rw, height: rh * 2)
                context.fill(
                    Path(ellipseIn: rect),
                    with: .linearGradient(
                        Gradient(colors: [topCol, botCol]),
                        startPoint: CGPoint(x: hx, y: groundY - rh),
                        endPoint: CGPoint(x: hx, y: groundY)
                    )
                )
                context.stroke(Path(ellipseIn: rect), with: .color(Color(red: 0.08, green: 0.30, blue: 0.16).opacity(0.45)), lineWidth: 2)
            }

            // Lush sunlit meadow turf ground
            let groundRect = CGRect(x: 0, y: groundY, width: w, height: h - groundY)
            context.fill(
                Path(groundRect),
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.24, green: 0.72, blue: 0.30),
                        Color(red: 0.11, green: 0.44, blue: 0.19)
                    ]),
                    startPoint: CGPoint(x: w * 0.5, y: groundY),
                    endPoint: CGPoint(x: w * 0.5, y: h)
                )
            )
            context.fill(
                Path(CGRect(x: 0, y: groundY, width: w, height: 6)),
                with: .color(Color(red: 0.48, green: 0.92, blue: 0.38))
            )
            context.stroke(
                Path(CGRect(x: 0, y: groundY, width: w, height: 1)),
                with: .color(Color(red: 0.08, green: 0.30, blue: 0.12)),
                lineWidth: 2
            )

            // Meadow wildflowers perched above the grass lip
            let flowers: [(CGFloat, Color)] = [
                (0.11, Color(hex: 0xFFE066)),
                (0.24, .white),
                (0.76, Color(hex: 0xFF8FAB)),
                (0.89, Color(hex: 0xFFE066))
            ]
            for (xf, col) in flowers {
                let fx = w * xf
                context.fill(Path(ellipseIn: CGRect(x: fx - 3, y: groundY - 4.5, width: 6, height: 6)), with: .color(col))
                context.fill(Path(ellipseIn: CGRect(x: fx - 1.2, y: groundY - 2.7, width: 2.4, height: 2.4)), with: .color(Color(hex: 0xF59E0B)))
            }
        }
        .drawingGroup()
    }
}

// MARK: - Crisp Procedural Vector Mini Axe Glyph (Replaces Emoji in HUD & Results)

struct TimberMiniAxeIcon: View {
    var body: some View {
        Canvas { context, size in
            let s = min(size.width, size.height)
            var ctx = context
            ctx.translateBy(x: size.width * 0.5, y: size.height * 0.5)
            ctx.rotate(by: .degrees(-40))
            let handleRect = CGRect(x: -s * 0.44, y: -s * 0.09, width: s * 0.78, height: s * 0.18)
            ctx.fill(Path(roundedRect: handleRect, cornerRadius: s * 0.08), with: .color(Color(red: 0.85, green: 0.60, blue: 0.32)))
            var blade = Path()
            blade.move(to: CGPoint(x: s * 0.06, y: -s * 0.28))
            blade.addLine(to: CGPoint(x: s * 0.34, y: -s * 0.36))
            blade.addQuadCurve(to: CGPoint(x: s * 0.34, y: s * 0.36), control: CGPoint(x: s * 0.50, y: 0))
            blade.addLine(to: CGPoint(x: s * 0.06, y: s * 0.28))
            blade.closeSubpath()
            ctx.fill(blade, with: .color(Color(red: 0.90, green: 0.95, blue: 1.0)))
        }
        .accessibilityHidden(true)
    }
}

private struct TimberShakeEffect: GeometryEffect {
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
