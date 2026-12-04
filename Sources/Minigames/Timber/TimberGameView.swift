import SwiftUI

/// Live 120Hz TIMBER! endless tree-chopping Mario Party stage with branch-at-every-chop rhythm,
/// smooth spring tree drop, playable Mario/Luigi/Peach/Yoshi axe animations, and 0ms two-thumb zones.
public struct TimberGameView: View {
    @ObservedObject var viewModel: TimberViewModel
    let onExit: () -> Void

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
                TimelineView(.animation(minimumInterval: nil, paused: isUITestQuiesce)) { _ in
                    let now = MonotonicClock.nowSeconds()
                    Canvas { context, size in
                        renderForestScene(context: &context, size: size, now: now)
                    }
                    .modifier(TimberShakeEffect(animatableData: CGFloat(viewModel.shakeTrigger)))
                    .animation(.easeOut(duration: 0.25), value: viewModel.shakeTrigger)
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
                    VStack(spacing: 6) {
                        Text("TIMBER! RACE")
                            .font(.system(size: 14, weight: .black, design: .rounded))
                            .tracking(2)
                            .foregroundStyle(ArcadeTheme.mint)
                        Text("GET READY!")
                            .font(.system(size: 34, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                        Text("First to \(viewModel.targetChops) chops wins!")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 20)
                    .background(.ultraThinMaterial.opacity(0.92), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(ArcadeTheme.mint.opacity(0.6), lineWidth: 2)
                    )
                    .allowsHitTesting(false)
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
            .animation(.spring(response: 0.14, dampingFraction: 0.6), value: active)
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
            branchSpringSway = sin(now * 2.2) * 0.015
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
        // Soft sunlit clouds drifting gently across sky
        for i in 0..<4 {
            let speed = 10.0 + Double(i) * 4.5
            let cx = CGFloat((Double(i) * 145.0 + now * speed).truncatingRemainder(dividingBy: Double(w + 140))) - 70
            let cy = h * CGFloat(0.10 + Double(i % 2) * 0.11)
            let cr: CGFloat = CGFloat(24 + (i % 3) * 8)
            CharacterSpriteRenderer.drawDustPuff(
                context: &context,
                center: CGPoint(x: cx, y: cy),
                radius: cr,
                color: Color.white,
                alpha: 0.68
            )
        }

        // Iconic rounded Mario-style distant hills
        let hills: [(CGFloat, CGFloat, CGFloat, Color)] = [
            (0.14, 150, 145, Color(red: 0.16, green: 0.56, blue: 0.36)),
            (0.86, 175, 165, Color(red: 0.14, green: 0.52, blue: 0.34)),
            (0.50, 125, 105, Color(red: 0.20, green: 0.62, blue: 0.38))
        ]
        for (xf, rw, rh, col) in hills {
            let hx = w * xf
            let rect = CGRect(x: hx - rw * 0.5, y: groundY - rh, width: rw, height: rh * 2)
            context.fill(Path(ellipseIn: rect), with: .color(col))
            context.stroke(Path(ellipseIn: rect), with: .color(Color(red: 0.08, green: 0.32, blue: 0.18).opacity(0.45)), lineWidth: 2)
        }

        // Gently swaying foreground pine trees
        let pinePositions: [(CGFloat, CGFloat)] = [
            (0.08, 86), (0.19, 64), (0.81, 72), (0.92, 92)
        ]
        for (idx, (xFrac, height)) in pinePositions.enumerated() {
            let px = w * xFrac
            let sway = CGFloat(sin(now * 1.8 + Double(idx)) * 2.5)
            var pine = Path()
            pine.move(to: CGPoint(x: px + sway, y: groundY - height))
            pine.addLine(to: CGPoint(x: px + height * 0.32, y: groundY))
            pine.addLine(to: CGPoint(x: px - height * 0.32, y: groundY))
            pine.closeSubpath()
            context.fill(pine, with: .color(Color(red: 0.09, green: 0.38, blue: 0.22)))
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
            let branchH = rect.height * 0.26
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
                    Gradient(colors: [Color(red: 0.54, green: 0.32, blue: 0.15), Color(red: 0.36, green: 0.20, blue: 0.08)]),
                    startPoint: CGPoint(x: bRect.midX, y: bRect.minY),
                    endPoint: CGPoint(x: bRect.midX, y: bRect.maxY)
                )
            )
            bCtx.stroke(branchPath, with: .color(Color(red: 0.16, green: 0.08, blue: 0.03)), lineWidth: 2.4)

            // Layered Mario Party evergreen foliage cluster
            let leafCenterX = isLeft ? -branchLen * 0.65 : branchLen * 0.65
            let leafW = branchLen * 0.82
            let leafH = rect.height * 0.56
            let leafRect = CGRect(
                x: leafCenterX - leafW * 0.5,
                y: -leafH * 0.58,
                width: leafW,
                height: leafH
            )
            let leafPath = Path(ellipseIn: leafRect)
            bCtx.fill(
                leafPath,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.34, green: 0.88, blue: 0.36),
                        Color(red: 0.14, green: 0.58, blue: 0.24)
                    ]),
                    startPoint: CGPoint(x: leafRect.midX, y: leafRect.minY),
                    endPoint: CGPoint(x: leafRect.midX, y: leafRect.maxY)
                )
            )
            // Bright glossy leaf top highlight
            let shineRect = CGRect(x: leafRect.minX + leafW * 0.18, y: leafRect.minY + 4, width: leafW * 0.45, height: leafH * 0.28)
            bCtx.fill(Path(ellipseIn: shineRect), with: .color(Color.white.opacity(0.26)))
            bCtx.stroke(
                leafPath,
                with: .color(isImmediateThreat ? Color(red: 1.0, green: 0.88, blue: 0.26) : Color(red: 0.06, green: 0.28, blue: 0.12)),
                lineWidth: isImmediateThreat ? 3.2 : 2.2
            )
        }

        // Main cedar trunk block with warm cel-shaded grain
        let shadeShift = (segment.id % 2 == 0) ? 0.0 : -0.045
        let baseLight = Color(red: 0.66 + shadeShift, green: 0.43 + shadeShift, blue: 0.21 + shadeShift)
        let baseDark = Color(red: 0.44 + shadeShift, green: 0.26 + shadeShift, blue: 0.11 + shadeShift)

        let trunkPath = Path(rect)
        context.fill(
            trunkPath,
            with: .linearGradient(
                Gradient(colors: [baseDark, baseLight, baseDark]),
                startPoint: CGPoint(x: rect.minX, y: rect.midY),
                endPoint: CGPoint(x: rect.maxX, y: rect.midY)
            )
        )

        let grainOffset = CGFloat((segment.barkVariant - 1)) * rect.width * 0.18
        let grain1 = CGRect(x: rect.midX + grainOffset - 3, y: rect.minY + 8, width: 5.5, height: rect.height - 16)
        context.fill(Path(roundedRect: grain1, cornerRadius: 2.7), with: .color(Color.black.opacity(0.15)))
        context.stroke(trunkPath, with: .color(Color(red: 0.18, green: 0.10, blue: 0.04)), lineWidth: 2.5)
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

        // 1. Articulated Mario / Luigi / Peach / Yoshi Body!
        CharacterSpriteRenderer.drawFullBody(
            context: &context,
            character: character,
            footPoint: CGPoint(x: jackX, y: groundY + 2),
            scale: scale,
            facingRight: facingRight,
            pose: pose,
            time: now,
            altitude: 0,
            velocityY: 0,
            landingSquash: bonkSquash,
            actionProgress: swingProgress
        )

        // 2. Gleaming Woodcutter Axe + Crescent Chop Smear Trail!
        let outline = Color(red: 0.08, green: 0.08, blue: 0.12)
        var axeCtx = context
        axeCtx.translateBy(x: jackX, y: groundY + 2)
        axeCtx.scaleBy(x: (facingRight ? 1.0 : -1.0) * scale, y: scale)
        axeCtx.translateBy(x: 12, y: -36)

        // Fast Mario Party anticipation -> snap swing -> follow-through curve!
        let swingAngle: Double
        if isSwinging {
            let ease = sin(pow(swingProgress, 0.72) * .pi)
            swingAngle = -1.15 + ease * 1.95
        } else if isStunned {
            swingAngle = -1.45 + sin(now * 20.0) * 0.15
        } else {
            swingAngle = -0.68 + sin(now * 4.4) * 0.06
        }
        axeCtx.rotate(by: .radians(swingAngle))

        // Wooden axe handle
        let handle = Path(roundedRect: CGRect(x: -4, y: -3.5, width: 38, height: 7), cornerRadius: 3)
        axeCtx.fill(handle, with: .color(Color(red: 0.68, green: 0.44, blue: 0.20)))
        axeCtx.stroke(handle, with: .color(outline), lineWidth: 1.9)

        // Gleaming steel axe blade with specular edge
        var blade = Path()
        blade.move(to: CGPoint(x: 26, y: -12))
        blade.addLine(to: CGPoint(x: 40, y: -15))
        blade.addQuadCurve(to: CGPoint(x: 40, y: 15), control: CGPoint(x: 49, y: 0))
        blade.addLine(to: CGPoint(x: 26, y: 12))
        blade.closeSubpath()
        axeCtx.fill(
            blade,
            with: .linearGradient(
                Gradient(colors: [.white, Color(red: 0.78, green: 0.86, blue: 0.95), Color(red: 0.56, green: 0.66, blue: 0.78)]),
                startPoint: CGPoint(x: 36, y: -14),
                endPoint: CGPoint(x: 36, y: 14)
            )
        )
        axeCtx.stroke(blade, with: .color(outline), lineWidth: 2.0)

        // Golden-white curved chop smear arc during swing!
        if isSwinging {
            var slashCtx = context
            slashCtx.translateBy(x: jackX, y: groundY + 2)
            slashCtx.scaleBy(x: (facingRight ? 1.0 : -1.0) * scale, y: scale)
            var slash = Path()
            slash.addArc(
                center: CGPoint(x: 12, y: -36),
                radius: 44,
                startAngle: .radians(-1.1),
                endAngle: .radians(0.65),
                clockwise: false
            )
            slashCtx.stroke(
                slash,
                with: .color(Color(red: 1.0, green: 0.96, blue: 0.65).opacity(max(0, 1.0 - swingProgress))),
                style: StrokeStyle(lineWidth: 6.0 * CGFloat(1.0 - swingProgress * 0.5), lineCap: .round)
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
