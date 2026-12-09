import SwiftUI

/// Live 120Hz TIMBER! endless tree-chopping Mario Party stage with branch-at-every-chop rhythm,
/// smooth spring tree drop, playable Mario/Luigi/Peach/Yoshi axe animations, and 0ms two-thumb zones.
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
    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    public init(viewModel: TimberViewModel, onExit: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onExit = onExit
    }

    public var body: some View {
        ZStack {
            // Bright Mario Party Mushroom Kingdom sky-to-woodland gradient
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
                        if viewModel.mode == .soloSprint {
                            viewModel.startSoloSprint()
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
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    showExitConfirm = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .black))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Color.black.opacity(0.42), in: Circle())
                }
                .accessibilityIdentifier("timber.exitButton")
                .layoutPriority(2)

                Spacer(minLength: 4)

                HStack(spacing: 8) {
                    Text(
                        viewModel.mode == .soloSprint
                            ? "🪓 \(viewModel.engine.chops)"
                            : "🪓 \(viewModel.engine.chops)/\(viewModel.targetChops)"
                    )
                    .font(.system(size: 19, weight: .black, design: .monospaced))
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())

                    if viewModel.engine.currentStreak >= 5 {
                        Text("🔥\(viewModel.engine.currentStreak)")
                            .font(.system(size: 13, weight: .black, design: .rounded))
                            .foregroundStyle(.yellow)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Color.black.opacity(0.45), in: Capsule())
                .overlay(Capsule().stroke(ArcadeTheme.mint.opacity(0.55), lineWidth: 1.5))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("timber.chopsBadge")
                .layoutPriority(1)

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Image(systemName: "timer")
                        .font(.system(size: 13, weight: .black))
                    Text(String(format: "%.1fs", viewModel.remainingSeconds))
                        .font(.system(size: 16, weight: .black, design: .monospaced))
                }
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(viewModel.remainingSeconds <= 5.0 ? Color(red: 1.0, green: 0.35, blue: 0.35) : .white)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(Color.black.opacity(0.45), in: Capsule())
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("timber.timerBadge")
                .layoutPriority(2)
            }
            .padding(.horizontal, 14)

            GeometryReader { geo in
                let fraction = max(0, min(1, viewModel.remainingSeconds / max(1, viewModel.maxDurationSeconds)))
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.black.opacity(0.32))
                    Capsule()
                        .fill(viewModel.remainingSeconds <= 5.0 ? Color.red : ArcadeTheme.mint)
                        .frame(width: geo.size.width * CGFloat(fraction))
                }
            }
            .frame(height: 5)
            .padding(.horizontal, 16)
        }
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background {
            Color.black.opacity(0.24)
                .ignoresSafeArea(edges: .top)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Live Multiplayer Race Strip

    private var liveRaceProgressStrip: some View {
        VStack(spacing: 5) {
            ForEach(Array(viewModel.standings.prefix(4).enumerated()), id: \.element.id) { idx, stat in
                let fraction = min(1.0, Double(stat.chops) / Double(max(1, viewModel.targetChops)))
                HStack(spacing: 8) {
                    Text(idx == 0 ? "👑" : "#\(idx + 1)")
                        .font(.system(size: 11, weight: .black, design: .rounded))
                        .frame(width: 24)
                    Text(stat.displayName)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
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
                        .foregroundStyle(ArcadeTheme.gold)
                        .frame(width: 30, alignment: .trailing)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.32))
    }

    // MARK: - 120Hz Woodland Tree & Mario Party Character Stage

    private var treeArenaStage: some View {
        GeometryReader { geo in
            ZStack {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: isUITestQuiesce)) { _ in
                    let now = MonotonicClock.nowSeconds()
                    Canvas { context, size in
                        renderForestScene(context: &context, size: size, now: now)
                    }
                    .modifier(TimberShakeEffect(amount: reduceMotion ? 0 : 9, animatableData: CGFloat(viewModel.shakeTrigger)))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: viewModel.shakeTrigger)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Timber Tree Arena")
                .accessibilityIdentifier("timber.arenaCanvas")

                // Independent Left / Right 0ms Touch-Down Zones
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
                        .accessibilityAddTraits(.isButton)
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
                        .accessibilityAddTraits(.isButton)
                        .accessibilityIdentifier("timber.rightTapZone")
                }
                .onChange(of: isLeftDragActive) { _, active in
                    if !active { leftTouchActive = false }
                }
                .onChange(of: isRightDragActive) { _, active in
                    if !active { rightTouchActive = false }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase != .active {
                        leftTouchActive = false
                        rightTouchActive = false
                    }
                }
                .onChange(of: showExitConfirm) { _, showing in
                    if showing {
                        leftTouchActive = false
                        rightTouchActive = false
                    }
                }
                .onChange(of: viewModel.phase) { _, _ in
                    leftTouchActive = false
                    rightTouchActive = false
                }
                .onDisappear {
                    leftTouchActive = false
                    rightTouchActive = false
                }

                VStack {
                    if viewModel.engine.chops == 0 && viewModel.phase == .playing {
                        Text("Tap the SAFE side away from every branch!")
                            .font(.system(size: 13, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Color.black.opacity(0.55), in: Capsule())
                            .padding(.top, 10)
                            .allowsHitTesting(false)
                    }

                    Spacer()

                    HStack {
                        tapHintPill(label: "◀ LEFT", active: leftTouchActive)
                        Spacer()
                        tapHintPill(label: "RIGHT ▶", active: rightTouchActive)
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 14)
                    .allowsHitTesting(false)
                }

                if case .readyLeadIn = viewModel.phase {
                    GameCountdownOverlay(
                        title: viewModel.mode == .soloSprint ? "TIMBER!" : "TIMBER! RACE",
                        subtitle: viewModel.mode == .soloSprint ? "CHOP OPPOSITE EVERY BRANCH!" : "FIRST TO \(viewModel.targetChops) CHOPS WINS!",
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
        }
    }

    private func tapHintPill(label: String, active: Bool) -> some View {
        Text(label)
            .font(.system(size: 13, weight: .black, design: .rounded))
            .foregroundStyle(active ? .black : .white.opacity(0.90))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                active ? ArcadeTheme.mint : Color.black.opacity(0.45),
                in: Capsule()
            )
            .overlay(
                Capsule().stroke(Color.white.opacity(0.24), lineWidth: 1.2)
            )
            .scaleEffect(active ? 0.94 : 1.0)
            .animation((isUITestQuiesce || reduceMotion) ? nil : .spring(response: 0.14, dampingFraction: 0.6), value: active)
    }

    // MARK: - 120Hz Mario Party Woodland Canvas

    private func renderForestScene(context: inout GraphicsContext, size: CGSize, now: Double) {
        let w = size.width
        let h = size.height
        let centerX = w * 0.5
        let groundY = h * 0.84
        let trunkWidth = min(w * 0.25, 102.0)
        // Tall, crisp log spacing so every single choppable branch reads cleanly with clear space between boughs!
        let segHeight = min(h * 0.115, trunkWidth * 0.92)
        let stumpHeight = segHeight * 0.40
        let trunkBottomY = groundY - stumpHeight

        // 1. Drifting Cartoon Clouds & Layered Mario Hills
        drawMarioWoodlandBackdrop(context: &context, w: w, h: h, groundY: groundY, now: now)

        // 2. Lush Sunlit Mushroom-Kingdom Meadow Ground
        let groundRect = CGRect(x: 0, y: groundY, width: w, height: h - groundY)
        context.fill(
            Path(groundRect),
            with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.24, green: 0.72, blue: 0.30),
                    Color(red: 0.12, green: 0.46, blue: 0.20)
                ]),
                startPoint: CGPoint(x: centerX, y: groundY),
                endPoint: CGPoint(x: centerX, y: h)
            )
        )
        // Bright cel-shaded grass turf stripe + little wildflowers
        context.fill(
            Path(CGRect(x: 0, y: groundY, width: w, height: 6)),
            with: .color(Color(red: 0.48, green: 0.92, blue: 0.38))
        )
        context.stroke(
            Path(CGRect(x: 0, y: groundY, width: w, height: 1)),
            with: .color(Color(red: 0.08, green: 0.30, blue: 0.12)),
            lineWidth: 2
        )

        // 3. Smooth Spring Tree Drop Physics after Every Chop!
        let chopAge = now - viewModel.lastChopAtMonotonic
        let dropOffsetY: CGFloat
        let treeBounceScaleY: CGFloat
        let branchSpringSway: Double
        if chopAge >= 0 && chopAge < 0.14 && viewModel.lastChopAtMonotonic > 0 {
            let u = chopAge / 0.14
            if u < 0.65 {
                // Crisp cubic ease-out drop from 1 segment height down to 0
                let k = u / 0.65
                let eased = 1.0 - pow(1.0 - k, 3.0)
                dropOffsetY = -segHeight * CGFloat(1.0 - eased)
                treeBounceScaleY = 1.0
            } else {
                // Juicy Mario Party impact settle bounce on the stump!
                let k = (u - 0.65) / 0.35
                let settle = sin(k * .pi)
                dropOffsetY = CGFloat(settle * 3.5)
                treeBounceScaleY = CGFloat(1.0 - settle * 0.025)
            }
            branchSpringSway = sin(u * .pi * 2.0) * (1.0 - u) * 0.08
        } else {
            dropOffsetY = 0
            treeBounceScaleY = 1.0
            branchSpringSway = (isUITestQuiesce || reduceMotion) ? 0.0 : sin(now * 2.2) * 0.015
        }

        // Branch shudder when player gets bonked on wrong side!
        let bonkAge = now - viewModel.lastPenaltyAtMonotonic
        let bonkBranchShake: Double = (bonkAge >= 0 && bonkAge < 0.35 && viewModel.lastPenaltyAtMonotonic > 0)
            ? sin(bonkAge * 58.0) * (1.0 - bonkAge / 0.35) * 0.16
            : 0.0

        // 4. Flared Tree Root Stump with Ground Shadow
        context.fill(
            Path(ellipseIn: CGRect(x: centerX - trunkWidth * 0.88, y: groundY - 4, width: trunkWidth * 1.76, height: 18)),
            with: .color(Color.black.opacity(0.24))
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
                    Color(red: 0.44, green: 0.25, blue: 0.11),
                    Color(red: 0.62, green: 0.39, blue: 0.19),
                    Color(red: 0.36, green: 0.20, blue: 0.09)
                ]),
                startPoint: CGPoint(x: centerX - trunkWidth * 0.6, y: groundY),
                endPoint: CGPoint(x: centerX + trunkWidth * 0.6, y: groundY)
            )
        )
        context.stroke(stumpPath, with: .color(Color(red: 0.16, green: 0.09, blue: 0.04)), lineWidth: 3)

        // 5. Endless Tree Trunk Segments & Branch at Every Chop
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
                branchSwayRadians: swayAngle
            )
        }

        // 6. Flying Chopped Log Segments, Spinning Wood Chips, Leaf Flutter & Impact Starburst!
        for fx in viewModel.flyingLogs {
            let age = now - fx.createdAt
            guard age >= 0 && age < 0.62 else { continue }
            let t = age / 0.62
            let flyX = centerX + CGFloat(fx.flyDirection) * CGFloat(t * Double(w) * 0.78)
            let flyY = (trunkBottomY - segHeight * 0.5) - CGFloat(t * 88.0) + CGFloat(t * t * 265.0)
            let rot = Angle.radians(fx.flyDirection * t * 4.4)

            // Crisp comic impact starburst at chop notch during first 0.14s!
            if age < 0.14 {
                let impactProg = age / 0.14
                let notchX = centerX - CGFloat(fx.flyDirection) * (trunkWidth * 0.45)
                let notchY = trunkBottomY - segHeight * 0.42
                CharacterSpriteRenderer.drawImpactBurst(
                    context: &context,
                    center: CGPoint(x: notchX, y: notchY),
                    outerRadius: CGFloat(14 + impactProg * 24),
                    rays: 7,
                    rotation: impactProg * 1.2,
                    fill: Color(red: 1.0, green: 0.94, blue: 0.48),
                    alpha: 1.0 - impactProg
                )
            }

            var logCtx = context
            logCtx.opacity = max(0, 1.0 - pow(t, 1.8))
            logCtx.translateBy(x: flyX, y: flyY)
            logCtx.rotate(by: rot)
            let localRect = CGRect(x: -trunkWidth * 0.5, y: -segHeight * 0.5, width: trunkWidth, height: segHeight)
            drawTrunkSegment(context: &logCtx, rect: localRect, segment: fx.segment, isImmediateThreat: false, branchSwayRadians: 0)

            // Spinning Wood Splinters & Fluttering Leaves
            for chipIdx in 0..<6 {
                let seedA = (Double(chipIdx) - 2.5) * 0.42
                let spd = 65.0 + Double(chipIdx % 3) * 28.0
                let cx = CGFloat(cos(seedA) * t * spd * fx.flyDirection)
                let cy = CGFloat(sin(seedA) * t * 55.0 - t * 35.0 + t * t * 135.0)
                var chipCtx = logCtx
                chipCtx.translateBy(x: cx, y: cy)
                chipCtx.rotate(by: .radians(t * Double(chipIdx + 2) * 5.0))
                if chipIdx < 4 {
                    chipCtx.fill(
                        Path(roundedRect: CGRect(x: -6, y: -2.5, width: 12, height: 5), cornerRadius: 2),
                        with: .color(Color(red: 0.94, green: 0.76, blue: 0.46))
                    )
                } else {
                    chipCtx.fill(
                        Path(ellipseIn: CGRect(x: -5, y: -3, width: 10, height: 6)),
                        with: .color(Color(red: 0.28, green: 0.84, blue: 0.36))
                    )
                }
            }
        }

        // 7. Animated Mario / Luigi / Peach / Yoshi Woodcutter with Smooth Side Dash & Axe Swing!
        let swingAge = now - viewModel.lastSwingAtMonotonic
        let isSwinging = swingAge >= 0 && swingAge < 0.14 && viewModel.lastSwingAtMonotonic > 0
        let swingProgress = isSwinging ? (swingAge / 0.14) : 0.0
        let penaltyRemaining = max(0.0, viewModel.penaltyEndsAtMonotonic - now)
        let showStun = viewModel.isPenalized && penaltyRemaining > 0.005

        // Smooth horizontal dash interpolation when flipping LEFT <-> RIGHT
        let dashAge = now - viewModel.lastSideSwitchAtMonotonic
        let sideOffset = trunkWidth * 0.95
        let targetX = centerX + CGFloat(viewModel.engine.lumberjackSide.rawValue) * sideOffset
        let startX = centerX + CGFloat(viewModel.previousLumberjackSide.rawValue) * sideOffset
        let jackX: CGFloat
        if dashAge >= 0 && dashAge < 0.065 && viewModel.lastSideSwitchAtMonotonic > 0 {
            let u = dashAge / 0.065
            let eased = 1.0 - pow(1.0 - u, 3.0)
            jackX = startX + (targetX - startX) * CGFloat(eased)
            // Takeoff cartoon dust cloud on side dash!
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
            now: now
        )

        // 8. Floating Score / Combo / BONK Popups with Spring Scale-In
        for popup in viewModel.popups {
            let age = now - popup.createdAt
            guard age >= 0 && age < 0.65 else { continue }
            let progress = age / 0.65
            let popScale = progress < 0.18 ? (0.65 + (progress / 0.18) * 0.5) : (1.15 - (progress - 0.18) * 0.25)
            let alpha = max(0, 1.0 - pow(progress, 1.6))
            let sideSign: CGFloat = (popup.side == .left) ? -1 : 1
            let px = centerX + sideSign * (trunkWidth * 0.98)
            let py = (trunkBottomY - segHeight * 1.45) - CGFloat(progress * 58.0)

            var popCtx = context
            popCtx.translateBy(x: px, y: py)
            popCtx.scaleBy(x: CGFloat(popScale), y: CGFloat(popScale))

            let textColor = popup.isPenalty ? Color(red: 1.0, green: 0.30, blue: 0.26) : Color(red: 1.0, green: 0.92, blue: 0.28)
            let shadowText = Text(popup.text)
                .font(.system(size: popup.isPenalty ? 19 : 16, weight: .black, design: .rounded))
                .foregroundStyle(Color.black.opacity(alpha * 0.65))
            popCtx.draw(shadowText, at: CGPoint(x: 1.5, y: 2.0))

            let label = Text(popup.text)
                .font(.system(size: popup.isPenalty ? 19 : 16, weight: .black, design: .rounded))
                .foregroundStyle(textColor.opacity(alpha))
            popCtx.draw(label, at: .zero)
        }
    }

    private func drawMarioWoodlandBackdrop(context: inout GraphicsContext, w: CGFloat, h: CGFloat, groundY: CGFloat, now: Double) {
        let ambT = (isUITestQuiesce || reduceMotion) ? 0.0 : now

        // Soft warm upper-left sun glow + gentle diagonal light haze
        let sunCenter = CGPoint(x: w * 0.16, y: h * 0.12)
        context.fill(
            Path(ellipseIn: CGRect(x: sunCenter.x - 160, y: sunCenter.y - 160, width: 320, height: 320)),
            with: .radialGradient(
                Gradient(colors: [Color(red: 1.0, green: 0.96, blue: 0.78).opacity(0.32), .clear]),
                center: sunCenter,
                startRadius: 8,
                endRadius: 160
            )
        )

        // Distant misty twilight mountain ridge (far parallax layer)
        var farRidge = Path()
        farRidge.move(to: CGPoint(x: 0, y: groundY))
        farRidge.addLine(to: CGPoint(x: 0, y: groundY - 122))
        farRidge.addQuadCurve(to: CGPoint(x: w * 0.34, y: groundY - 156), control: CGPoint(x: w * 0.17, y: groundY - 178))
        farRidge.addQuadCurve(to: CGPoint(x: w * 0.70, y: groundY - 118), control: CGPoint(x: w * 0.52, y: groundY - 104))
        farRidge.addQuadCurve(to: CGPoint(x: w, y: groundY - 148), control: CGPoint(x: w * 0.86, y: groundY - 172))
        farRidge.addLine(to: CGPoint(x: w, y: groundY))
        farRidge.closeSubpath()
        context.fill(
            farRidge,
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.22, green: 0.56, blue: 0.62).opacity(0.55), Color(red: 0.14, green: 0.44, blue: 0.46).opacity(0.45)]),
                startPoint: CGPoint(x: w * 0.5, y: groundY - 180),
                endPoint: CGPoint(x: w * 0.5, y: groundY)
            )
        )

        // Soft volumetric sunlit clouds drifting gently across sky
        for i in 0..<4 {
            let speed = 9.0 + Double(i) * 4.0
            let cx = CGFloat((Double(i) * 145.0 + ambT * speed).truncatingRemainder(dividingBy: Double(w + 150))) - 75
            let cy = h * CGFloat(0.09 + Double(i % 2) * 0.11)
            let cr: CGFloat = CGFloat(24 + (i % 3) * 8)
            CharacterSpriteRenderer.drawDustPuff(
                context: &context,
                center: CGPoint(x: cx, y: cy),
                radius: cr,
                color: Color.white,
                alpha: 0.74
            )
        }

        // Layered rounded hills with radial sunlit top-edge rim highlights
        let hills: [(CGFloat, CGFloat, CGFloat, Color, Color)] = [
            (0.14, 162, 148, Color(red: 0.24, green: 0.68, blue: 0.40), Color(red: 0.12, green: 0.46, blue: 0.28)),
            (0.86, 184, 166, Color(red: 0.20, green: 0.62, blue: 0.36), Color(red: 0.10, green: 0.42, blue: 0.26)),
            (0.50, 138, 108, Color(red: 0.28, green: 0.72, blue: 0.42), Color(red: 0.14, green: 0.50, blue: 0.30))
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

        // Tiered swaying evergreen pines (3 sculpted bough layers + warm rim instead of flat triangles!)
        let pinePositions: [(CGFloat, CGFloat, Double)] = [
            (0.07, 94, 0.0), (0.18, 68, 1.3), (0.82, 74, 2.2), (0.93, 98, 3.5)
        ]
        for (xFrac, height, phase) in pinePositions {
            let px = w * xFrac
            let baseSway = CGFloat(sin(ambT * 1.9 + phase) * 2.8)
            // Small trunk stub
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
                bough.addQuadCurve(to: CGPoint(x: px + halfW, y: tierBottom), control: CGPoint(x: px + halfW * 0.62 + tipSway * 0.4, y: (tierTop + tierBottom) * 0.55))
                bough.addQuadCurve(to: CGPoint(x: px - halfW, y: tierBottom), control: CGPoint(x: px, y: tierBottom + 5))
                bough.addQuadCurve(to: CGPoint(x: px + tipSway, y: tierTop), control: CGPoint(x: px - halfW * 0.62 + tipSway * 0.4, y: (tierTop + tierBottom) * 0.55))
                bough.closeSubpath()
                let gCol = tier == 2 ? Color(red: 0.14, green: 0.52, blue: 0.28) : (tier == 1 ? Color(red: 0.11, green: 0.44, blue: 0.24) : Color(red: 0.08, green: 0.35, blue: 0.20))
                context.fill(bough, with: .color(gCol))
            }
        }

        // Gentle floating sunlit woodland pollen motes
        if !reduceMotion {
            for i in 0..<7 {
                let mx = CGFloat((Double(i) * 71.0 + ambT * (12.0 + Double(i % 3) * 4.0)).truncatingRemainder(dividingBy: Double(max(1, w))))
                let my = groundY * CGFloat(0.28 + Double(i % 4) * 0.16) + CGFloat(sin(ambT * 1.6 + Double(i) * 1.4) * 9.0)
                let mr: CGFloat = CGFloat(2.0 + Double(i % 2) * 1.2)
                context.fill(
                    Path(ellipseIn: CGRect(x: mx - mr, y: my - mr, width: mr * 2, height: mr * 2)),
                    with: .color(Color(red: 1.0, green: 0.96, blue: 0.68).opacity(0.42))
                )
            }
        }

        // Small colorful meadow wildflowers perched right above the grass horizon
        let flowers: [(CGFloat, Color)] = [
            (0.11, Color(hex: 0xFFE066)), (0.24, .white), (0.76, Color(hex: 0xFF8FAB)), (0.89, Color(hex: 0xFFE066))
        ]
        for (xf, col) in flowers {
            let fx = w * xf
            context.fill(Path(ellipseIn: CGRect(x: fx - 3, y: groundY - 4.5, width: 6, height: 6)), with: .color(col))
            context.fill(Path(ellipseIn: CGRect(x: fx - 1.2, y: groundY - 2.7, width: 2.4, height: 2.4)), with: .color(Color(hex: 0xF59E0B)))
        }
    }

    private func drawTrunkSegment(
        context: inout GraphicsContext,
        rect: CGRect,
        segment: TreeSegment,
        isImmediateThreat: Bool,
        branchSwayRadians: Double
    ) {
        // Draw single LEFT or RIGHT branch rooted cleanly near upper portion of log so vertical gaps stay crystal clear!
        if segment.branch != .none {
            let isLeft = (segment.branch == .left)
            let branchLen = rect.width * 1.18
            let branchH = rect.height * 0.25
            let attachX = isLeft ? rect.minX + 6 : rect.maxX - 6
            let attachY = rect.minY + rect.height * 0.42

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

            // Multi-lobe scalloped evergreen foliage cluster with sunlit top rim & bright berries!
            let leafCenterX = isLeft ? -branchLen * 0.66 : branchLen * 0.66
            let leafW = branchLen * 0.86
            let leafH = rect.height * 0.58
            let backLobe = CGRect(x: leafCenterX - leafW * 0.54, y: -leafH * 0.46, width: leafW * 0.56, height: leafH * 0.78)
            let frontLobe = CGRect(x: leafCenterX - leafW * 0.02, y: -leafH * 0.44, width: leafW * 0.56, height: leafH * 0.78)
            let crownLobe = CGRect(x: leafCenterX - leafW * 0.38, y: -leafH * 0.64, width: leafW * 0.76, height: leafH * 0.88)
            let rimColor = isImmediateThreat ? Color(red: 1.0, green: 0.90, blue: 0.28) : Color(red: 0.06, green: 0.26, blue: 0.12)
            let rimW: CGFloat = isImmediateThreat ? 3.2 : 2.1

            for lobe in [backLobe, frontLobe, crownLobe] {
                let p = Path(ellipseIn: lobe)
                bCtx.fill(
                    p,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(red: 0.38, green: 0.92, blue: 0.40),
                            Color(red: 0.12, green: 0.54, blue: 0.22)
                        ]),
                        startPoint: CGPoint(x: lobe.midX, y: lobe.minY),
                        endPoint: CGPoint(x: lobe.midX, y: lobe.maxY)
                    )
                )
                bCtx.stroke(p, with: .color(rimColor), lineWidth: rimW)
            }
            // Glossy leaf crown highlight
            let shineRect = CGRect(x: crownLobe.minX + crownLobe.width * 0.18, y: crownLobe.minY + 3, width: crownLobe.width * 0.52, height: crownLobe.height * 0.28)
            bCtx.fill(Path(ellipseIn: shineRect), with: .color(Color.white.opacity(0.32)))
            // Tiny golden threat dot accents for crisp silhouette reading
            if segment.barkVariant % 2 == 0 {
                let berryX = leafCenterX + (isLeft ? -leafW * 0.14 : leafW * 0.14)
                bCtx.fill(Path(ellipseIn: CGRect(x: berryX - 3, y: -2, width: 6, height: 6)), with: .color(Color(red: 1.0, green: 0.36, blue: 0.32)))
            }
        }

        // Main cedar trunk block with warm cel-shaded cylindrical lighting, knots & AO seam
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

        // Subtle dual bark grooves + organic cedar wood knot
        let grainOffset = CGFloat(segment.barkVariant - 1) * rect.width * 0.18
        let grain1 = CGRect(x: rect.midX + grainOffset - 3, y: rect.minY + 7, width: 5.5, height: rect.height - 14)
        context.fill(Path(roundedRect: grain1, cornerRadius: 2.7), with: .color(Color.black.opacity(0.16)))
        let grain2 = CGRect(x: rect.midX - grainOffset * 0.8 - 1.5, y: rect.minY + 12, width: 3.2, height: rect.height * 0.52)
        context.fill(Path(roundedRect: grain2, cornerRadius: 1.6), with: .color(Color.black.opacity(0.11)))
        if segment.id % 3 == 0 {
            let knot = CGRect(x: rect.midX - grainOffset * 0.5 - 5, y: rect.midY - 6, width: 10, height: 12)
            context.stroke(Path(ellipseIn: knot), with: .color(Color(red: 0.24, green: 0.12, blue: 0.05).opacity(0.36)), lineWidth: 1.6)
        }
        // Subtle ambient occlusion seam at bottom of segment
        context.fill(
            Path(CGRect(x: rect.minX, y: rect.maxY - 4, width: rect.width, height: 4)),
            with: .color(Color.black.opacity(0.14))
        )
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
        now: Double
    ) {
        let scale = min(1.16, max(0.84, trunkWidth / 86.0))
        let facingRight = (side == .left) // Face inward toward the tree trunk!
        let pose: CharacterAnimPose = isStunned ? .eliminated : (isSwinging ? .chopping : .idle)
        let bonkSquash = (bonkAge >= 0 && bonkAge < 0.20 && viewModel.lastPenaltyAtMonotonic > 0)
            ? (1.0 - bonkAge / 0.20)
            : 0.0

        // Subtle golden rhythm aura beneath woodcutter during fast chop streaks!
        let recentChopAge = now - viewModel.lastChopAtMonotonic
        if !reduceMotion && !isStunned && viewModel.engine.chops >= 10 && recentChopAge >= 0 && recentChopAge < 0.55 {
            let auraAlpha = (1.0 - recentChopAge / 0.55) * 0.34
            let auraR = 46 * scale
            context.fill(
                Path(ellipseIn: CGRect(x: jackX - auraR, y: groundY - 38 * scale - auraR * 0.5, width: auraR * 2, height: auraR * 1.45)),
                with: .radialGradient(
                    Gradient(colors: [Color(hex: 0xFFE066).opacity(auraAlpha), .clear]),
                    center: CGPoint(x: jackX, y: groundY - 30 * scale),
                    startRadius: 6,
                    endRadius: auraR
                )
            )
        }

        // 1. Articulated Mario / Luigi / Peach / Yoshi Body!
        CharacterSpriteRenderer.drawFullBody(
            context: &context,
            character: character,
            footPoint: CGPoint(x: jackX, y: groundY + 2),
            scale: scale,
            facingRight: facingRight,
            pose: pose,
            time: (isUITestQuiesce || reduceMotion) ? 0.0 : now,
            altitude: 0,
            velocityY: 0,
            landingSquash: bonkSquash,
            actionProgress: swingProgress
        )

        // 2. Gleaming Woodcutter Axe + Active Downward Tapered Crescent Smear!
        let outline = Color(red: 0.08, green: 0.08, blue: 0.12)
        var axeCtx = context
        axeCtx.translateBy(x: jackX, y: groundY + 2)
        axeCtx.scaleBy(x: (facingRight ? 1.0 : -1.0) * scale, y: scale)
        axeCtx.translateBy(x: 12, y: -36)

        // 3-beat curve: quick anticipation lift -> snappy downward chop -> slight hit-stop hold -> return
        let swingAngle: Double
        if isSwinging {
            if swingProgress < 0.16 {
                let a = swingProgress / 0.16
                swingAngle = -0.95 - a * 0.42
            } else if swingProgress < 0.58 {
                let u = (swingProgress - 0.16) / 0.42
                let snap = 1.0 - pow(1.0 - u, 3.0)
                swingAngle = -1.37 + snap * 2.18
            } else {
                let r = (swingProgress - 0.58) / 0.42
                swingAngle = 0.81 - r * r * 1.49
            }
        } else if isStunned {
            swingAngle = -1.45 + ((isUITestQuiesce || reduceMotion) ? 0.0 : sin(now * 20.0) * 0.15)
        } else {
            swingAngle = -0.68 + ((isUITestQuiesce || reduceMotion) ? 0.0 : sin(now * 4.2) * 0.06)
        }
        axeCtx.rotate(by: .radians(swingAngle))

        // Wooden axe handle with leather grip wrap & brass collar
        let handle = Path(roundedRect: CGRect(x: -5, y: -3.5, width: 39, height: 7), cornerRadius: 3)
        axeCtx.fill(
            handle,
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.78, green: 0.52, blue: 0.26), Color(red: 0.52, green: 0.30, blue: 0.12)]),
                startPoint: CGPoint(x: 0, y: -3.5),
                endPoint: CGPoint(x: 0, y: 3.5)
            )
        )
        axeCtx.fill(Path(roundedRect: CGRect(x: 0, y: -3.6, width: 10, height: 7.2), cornerRadius: 1.5), with: .color(Color(red: 0.36, green: 0.16, blue: 0.08)))
        axeCtx.stroke(handle, with: .color(outline), lineWidth: 1.9)

        // Gleaming double-bevel steel axe blade with razor-bright cutting edge
        var blade = Path()
        blade.move(to: CGPoint(x: 26, y: -12))
        blade.addLine(to: CGPoint(x: 40, y: -15.5))
        blade.addQuadCurve(to: CGPoint(x: 40, y: 15.5), control: CGPoint(x: 50, y: 0))
        blade.addLine(to: CGPoint(x: 26, y: 12))
        blade.closeSubpath()
        axeCtx.fill(
            blade,
            with: .linearGradient(
                Gradient(colors: [.white, Color(red: 0.76, green: 0.86, blue: 0.96), Color(red: 0.48, green: 0.58, blue: 0.72)]),
                startPoint: CGPoint(x: 38, y: -15),
                endPoint: CGPoint(x: 34, y: 15)
            )
        )
        var edge = Path()
        edge.move(to: CGPoint(x: 39, y: -14))
        edge.addQuadCurve(to: CGPoint(x: 39, y: 14), control: CGPoint(x: 48, y: 0))
        axeCtx.stroke(edge, with: .color(.white.opacity(0.92)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        axeCtx.stroke(blade, with: .color(outline), lineWidth: 2.0)

        // Variable-width tapered crescent smear STRICTLY during downward strike (starts at exact 0.16 snap!)
        if isSwinging && !reduceMotion && swingProgress >= 0.16 && swingProgress <= 0.62 {
            let strikeU = (swingProgress - 0.16) / 0.46
            let smearAlpha = sin(strikeU * .pi) * 0.92
            let tailA = max(-1.37, swingAngle - 1.25 * (1.0 - strikeU * 0.35))
            var slashCtx = context
            slashCtx.translateBy(x: jackX, y: groundY + 2)
            slashCtx.scaleBy(x: (facingRight ? 1.0 : -1.0) * scale, y: scale)
            CharacterSpriteRenderer.drawMotionSmearArc(
                context: &slashCtx,
                center: CGPoint(x: 12, y: -36),
                radius: 42,
                tailAngle: tailA,
                leadAngle: swingAngle + 0.04,
                maxThickness: 13.5,
                outerColor: Color(red: 1.0, green: 0.90, blue: 0.42),
                coreColor: .white,
                alpha: smearAlpha
            )
        }

        // 3. Crisp 0.5s Bonk Recovery Bar above character when stunned
        if isStunned {
            let barY = groundY - 114 * scale
            let frac = max(0, min(1, penaltyRemaining / TimberTreeEngine.wrongSidePenaltySeconds))
            let barW: CGFloat = 58
            let barRect = CGRect(x: jackX - barW * 0.5, y: barY, width: barW, height: 8)
            context.fill(Path(roundedRect: barRect, cornerRadius: 4), with: .color(Color.black.opacity(0.68)))
            context.fill(
                Path(roundedRect: CGRect(x: barRect.minX, y: barRect.minY, width: barW * CGFloat(frac), height: 8), cornerRadius: 4),
                with: .color(Color(red: 1.0, green: 0.30, blue: 0.26))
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
                .background(ArcadeTheme.mint, in: Capsule())
            }
            .padding(28)
            .background(Color(red: 0.10, green: 0.14, blue: 0.18), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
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
