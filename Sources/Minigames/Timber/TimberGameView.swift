import SwiftUI

/// Live 120Hz TIMBER! endless tree-chopping arcade view with zero-latency two-thumb touch-down zones.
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
            // Twilight evergreen forest backdrop extending cleanly behind safe areas
            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.13, blue: 0.19),
                    Color(red: 0.07, green: 0.21, blue: 0.24),
                    Color(red: 0.09, green: 0.26, blue: 0.20)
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
                        .background(Color.black.opacity(0.38), in: Circle())
                }
                .accessibilityIdentifier("timber.exitButton")
                .layoutPriority(2)

                Spacer(minLength: 4)

                // Center Chops & Combo Pill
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
                .background(Color.black.opacity(0.42), in: Capsule())
                .overlay(Capsule().stroke(ArcadeTheme.mint.opacity(0.45), lineWidth: 1.5))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("timber.chopsBadge")
                .layoutPriority(1)

                Spacer(minLength: 4)

                // Countdown Clock Badge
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
                .background(Color.black.opacity(0.42), in: Capsule())
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("timber.timerBadge")
                .layoutPriority(2)
            }
            .padding(.horizontal, 14)

            // Slim timer progress bar
            GeometryReader { geo in
                let fraction = max(0, min(1, viewModel.remainingSeconds / max(1, viewModel.maxDurationSeconds)))
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.black.opacity(0.32))
                    Capsule()
                        .fill(viewModel.remainingSeconds <= 5.0 ? Color.red : ArcadeTheme.mint)
                        .frame(width: geo.size.width * fraction)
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
                            Capsule().fill(Color.white.opacity(0.12))
                            Capsule()
                                .fill(stat.playerId == viewModel.localPlayerId ? ArcadeTheme.mint : ArcadeTheme.gold)
                                .frame(width: max(8, barGeo.size.width * fraction))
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

    // MARK: - 120Hz Endless Tree & Lumberjack Stage

    private var treeArenaStage: some View {
        GeometryReader { geo in
            ZStack {
                TimelineView(.animation(minimumInterval: nil, paused: isUITestQuiesce)) { _ in
                    let now = MonotonicClock.nowSeconds()
                    Canvas { context, size in
                        renderForestScene(context: &context, size: size, now: now)
                    }
                    .modifier(TimberShakeEffect(animatableData: CGFloat(viewModel.shakeTrigger)))
                    .animation(.easeOut(duration: 0.28), value: viewModel.shakeTrigger)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Timber Tree Arena")
                .accessibilityIdentifier("timber.arenaCanvas")

                // Independent Left / Right 0ms Touch-Down Zones (supports ultra-fast two-thumb alternating!)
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

                // Bottom Left/Right Guide Pills (fade subtly once chopping begins)
                VStack {
                    if viewModel.engine.chops == 0 && viewModel.phase == .playing {
                        Text("Tap the SAFE side away from the branch!")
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

                // Synchronized Multiplayer Lead-In Banner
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
            .foregroundStyle(active ? .black : .white.opacity(0.82))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                active ? ArcadeTheme.mint : Color.black.opacity(0.40),
                in: Capsule()
            )
            .overlay(
                Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1)
            )
    }

    // MARK: - Procedural 120Hz Forest, Endless Tree & Lumberjack Canvas

    private func renderForestScene(context: inout GraphicsContext, size: CGSize, now: Double) {
        let w = size.width
        let h = size.height
        let centerX = w * 0.5
        let groundY = h * 0.84
        let trunkWidth = min(w * 0.27, 108.0)
        let segHeight = min(h * 0.105, trunkWidth * 0.78)
        let stumpHeight = segHeight * 0.42
        let trunkBottomY = groundY - stumpHeight

        // 1. Distant silhouetted mountain pine ridges
        drawBackgroundHills(context: &context, w: w, groundY: groundY)

        // 2. Lush mossy forest ground
        let groundRect = CGRect(x: 0, y: groundY, width: w, height: h - groundY)
        context.fill(
            Path(groundRect),
            with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.14, green: 0.46, blue: 0.24),
                    Color(red: 0.08, green: 0.26, blue: 0.14)
                ]),
                startPoint: CGPoint(x: centerX, y: groundY),
                endPoint: CGPoint(x: centerX, y: h)
            )
        )
        context.fill(
            Path(CGRect(x: 0, y: groundY, width: w, height: 4)),
            with: .color(Color(red: 0.30, green: 0.78, blue: 0.40).opacity(0.65))
        )

        // 3. Flared Tree Root Stump
        var stumpPath = Path()
        stumpPath.move(to: CGPoint(x: centerX - trunkWidth * 0.50, y: trunkBottomY))
        stumpPath.addLine(to: CGPoint(x: centerX + trunkWidth * 0.50, y: trunkBottomY))
        stumpPath.addLine(to: CGPoint(x: centerX + trunkWidth * 0.72, y: groundY + 8))
        stumpPath.addLine(to: CGPoint(x: centerX - trunkWidth * 0.72, y: groundY + 8))
        stumpPath.closeSubpath()
        context.fill(stumpPath, with: .color(Color(red: 0.36, green: 0.21, blue: 0.10)))
        context.stroke(stumpPath, with: .color(Color(red: 0.16, green: 0.09, blue: 0.04)), lineWidth: 3)

        // 4. Endless Tree Trunk Segments & Branches (bottom segment index 0 upward)
        let visibleSegments = viewModel.engine.segments
        let maxDraw = min(visibleSegments.count, Int(ceil(trunkBottomY / max(1, segHeight))) + 2)

        for idx in 0..<maxDraw {
            let segment = visibleSegments[idx]
            let segBottomY = trunkBottomY - CGFloat(idx) * segHeight
            let segTopY = segBottomY - segHeight
            let segRect = CGRect(
                x: centerX - trunkWidth * 0.5,
                y: segTopY,
                width: trunkWidth,
                height: segHeight + 1
            )

            drawTrunkSegment(
                context: &context,
                rect: segRect,
                segment: segment,
                isImmediateThreat: (idx <= 1 && segment.branch != .none)
            )
        }

        // 5. Flying Chopped Log Segments & Wood Chips
        for fx in viewModel.flyingLogs {
            let age = now - fx.createdAt
            guard age >= 0 && age < 0.6 else { continue }
            let t = age / 0.6
            let flyX = centerX + CGFloat(fx.flyDirection) * CGFloat(t * Double(w) * 0.72)
            let flyY = (trunkBottomY - segHeight * 0.5) - CGFloat(t * 70.0) + CGFloat(t * t * 230.0)
            let rot = Angle.radians(fx.flyDirection * t * 3.6)

            var logCtx = context
            logCtx.opacity = max(0, 1.0 - t * 1.1)
            logCtx.translateBy(x: flyX, y: flyY)
            logCtx.rotate(by: rot)
            let localRect = CGRect(x: -trunkWidth * 0.5, y: -segHeight * 0.5, width: trunkWidth, height: segHeight)
            drawTrunkSegment(context: &logCtx, rect: localRect, segment: fx.segment, isImmediateThreat: false)

            // Flying wood splinters
            for chipIdx in 0..<4 {
                let chipAngle = (Double(chipIdx) - 1.5) * 0.45
                let cx = CGFloat(cos(chipAngle) * t * 55.0 * fx.flyDirection)
                let cy = CGFloat(sin(chipAngle) * t * 45.0 + t * t * 90.0)
                let chipRect = CGRect(x: cx - 5, y: cy - 2.5, width: 10, height: 5)
                logCtx.fill(Path(roundedRect: chipRect, cornerRadius: 2), with: .color(Color(red: 0.88, green: 0.68, blue: 0.40)))
            }
        }

        // 6. Animated Lumberjack (LEFT or RIGHT of the bottom trunk segment)
        let swingAge = now - viewModel.lastSwingAtMonotonic
        let isSwinging = swingAge >= 0 && swingAge < 0.12
        let swingProgress = isSwinging ? (swingAge / 0.12) : 0.0
        let penaltyRemaining = max(0.0, viewModel.penaltyEndsAtMonotonic - now)
        let showStun = viewModel.isPenalized && penaltyRemaining > 0.005

        drawLumberjack(
            context: &context,
            side: viewModel.engine.lumberjackSide,
            centerX: centerX,
            trunkWidth: trunkWidth,
            groundY: groundY,
            segHeight: segHeight,
            isSwinging: isSwinging,
            swingProgress: swingProgress,
            isStunned: showStun,
            penaltyRemaining: penaltyRemaining,
            now: now
        )

        // 7. Floating Score / Combo / BONK Popups
        for popup in viewModel.popups {
            let age = now - popup.createdAt
            guard age >= 0 && age < 0.65 else { continue }
            let progress = age / 0.65
            let alpha = max(0, 1.0 - progress)
            let sideSign: CGFloat = (popup.side == .left) ? -1 : 1
            let px = centerX + sideSign * (trunkWidth * 0.92)
            let py = (trunkBottomY - segHeight * 1.4) - CGFloat(progress * 52.0)

            let label = Text(popup.text)
                .font(.system(size: popup.isPenalty ? 19 : 16, weight: .black, design: .rounded))
                .foregroundStyle((popup.isPenalty ? Color(red: 1.0, green: 0.34, blue: 0.30) : Color(red: 1.0, green: 0.88, blue: 0.30)).opacity(alpha))
            context.draw(label, at: CGPoint(x: px, y: py))
        }
    }

    private func drawBackgroundHills(context: inout GraphicsContext, w: CGFloat, groundY: CGFloat) {
        var backHill = Path()
        backHill.move(to: CGPoint(x: 0, y: groundY))
        backHill.addQuadCurve(to: CGPoint(x: w * 0.55, y: groundY), control: CGPoint(x: w * 0.25, y: groundY - 120))
        backHill.addQuadCurve(to: CGPoint(x: w, y: groundY), control: CGPoint(x: w * 0.82, y: groundY - 95))
        backHill.closeSubpath()
        context.fill(backHill, with: .color(Color(red: 0.04, green: 0.14, blue: 0.14).opacity(0.65)))

        // Distant silhouetted pine trees
        let pinePositions: [(CGFloat, CGFloat)] = [
            (0.10, 82), (0.20, 62), (0.82, 74), (0.91, 90)
        ]
        for (xFrac, height) in pinePositions {
            let px = w * xFrac
            var pine = Path()
            pine.move(to: CGPoint(x: px, y: groundY - height))
            pine.addLine(to: CGPoint(x: px + height * 0.32, y: groundY))
            pine.addLine(to: CGPoint(x: px - height * 0.32, y: groundY))
            pine.closeSubpath()
            context.fill(pine, with: .color(Color(red: 0.04, green: 0.16, blue: 0.13).opacity(0.75)))
        }
    }

    private func drawTrunkSegment(
        context: inout GraphicsContext,
        rect: CGRect,
        segment: TreeSegment,
        isImmediateThreat: Bool
    ) {
        // Draw single LEFT or RIGHT branch behind the trunk seam
        if segment.branch != .none {
            let isLeft = (segment.branch == .left)
            let branchLen = rect.width * 1.15
            let branchH = rect.height * 0.30
            let branchY = rect.midY - branchH * 0.5

            let bRect = CGRect(
                x: isLeft ? rect.minX - branchLen + 6 : rect.maxX - 6,
                y: branchY,
                width: branchLen,
                height: branchH
            )
            let branchPath = Path(roundedRect: bRect, cornerRadius: branchH * 0.42)
            context.fill(branchPath, with: .color(Color(red: 0.42, green: 0.24, blue: 0.11)))
            context.stroke(branchPath, with: .color(Color(red: 0.16, green: 0.08, blue: 0.03)), lineWidth: 2.5)

            // Lush evergreen foliage tufts on branch
            let leafCenterX = isLeft ? (rect.minX - branchLen * 0.62) : (rect.maxX + branchLen * 0.62)
            let leafW = branchLen * 0.85
            let leafH = rect.height * 0.72
            let leafRect = CGRect(
                x: leafCenterX - leafW * 0.5,
                y: rect.midY - leafH * 0.56,
                width: leafW,
                height: leafH
            )
            let leafPath = Path(ellipseIn: leafRect)
            context.fill(
                leafPath,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.22, green: 0.78, blue: 0.36),
                        Color(red: 0.09, green: 0.48, blue: 0.22)
                    ]),
                    startPoint: CGPoint(x: leafRect.midX, y: leafRect.minY),
                    endPoint: CGPoint(x: leafRect.midX, y: leafRect.maxY)
                )
            )
            context.stroke(
                leafPath,
                with: .color(isImmediateThreat ? Color(red: 1.0, green: 0.82, blue: 0.24) : Color(red: 0.05, green: 0.26, blue: 0.12)),
                lineWidth: isImmediateThreat ? 3.0 : 2.2
            )
        }

        // Main cedar trunk block with subtle alternating shade so individual logs read crisply
        let shadeShift = (segment.id % 2 == 0) ? 0.0 : -0.045
        let baseLight = Color(red: 0.60 + shadeShift, green: 0.38 + shadeShift, blue: 0.18 + shadeShift)
        let baseDark = Color(red: 0.42 + shadeShift, green: 0.24 + shadeShift, blue: 0.10 + shadeShift)

        let trunkPath = Path(rect)
        context.fill(
            trunkPath,
            with: .linearGradient(
                Gradient(colors: [baseDark, baseLight, baseDark]),
                startPoint: CGPoint(x: rect.minX, y: rect.midY),
                endPoint: CGPoint(x: rect.maxX, y: rect.midY)
            )
        )

        // Vertical wood grain streaks
        let grainOffset = CGFloat((segment.barkVariant - 1)) * rect.width * 0.16
        let grain1 = CGRect(x: rect.midX + grainOffset - 3, y: rect.minY + 6, width: 5, height: rect.height - 12)
        context.fill(Path(roundedRect: grain1, cornerRadius: 2.5), with: .color(Color.black.opacity(0.16)))

        // Crisp side outline & horizontal log seam
        context.stroke(trunkPath, with: .color(Color(red: 0.18, green: 0.10, blue: 0.04)), lineWidth: 2.5)
    }

    private func drawLumberjack(
        context: inout GraphicsContext,
        side: TreeSide,
        centerX: CGFloat,
        trunkWidth: CGFloat,
        groundY: CGFloat,
        segHeight: CGFloat,
        isSwinging: Bool,
        swingProgress: Double,
        isStunned: Bool,
        penaltyRemaining: Double,
        now: Double
    ) {
        let dir: CGFloat = (side == .left) ? -1 : 1
        let jackX = centerX + dir * (trunkWidth * 0.92)
        let scale = min(1.08, max(0.75, trunkWidth / 96.0))

        var ctx = context
        ctx.translateBy(x: jackX, y: groundY)
        // Mirror horizontally when on right side so lumberjack always faces the trunk!
        let facingSign: CGFloat = (side == .left) ? 1 : -1
        ctx.scaleBy(x: facingSign * scale, y: scale)

        let outline = Color(red: 0.09, green: 0.08, blue: 0.12)

        // Boots
        ctx.fill(Path(roundedRect: CGRect(x: -18, y: -14, width: 16, height: 14), cornerRadius: 4), with: .color(Color(red: 0.26, green: 0.15, blue: 0.08)))
        ctx.fill(Path(roundedRect: CGRect(x: 2, y: -14, width: 16, height: 14), cornerRadius: 4), with: .color(Color(red: 0.26, green: 0.15, blue: 0.08)))

        // Jeans
        ctx.fill(Path(roundedRect: CGRect(x: -17, y: -34, width: 34, height: 22), cornerRadius: 5), with: .color(Color(red: 0.18, green: 0.34, blue: 0.58)))

        // Plaid Flannel Torso (flashes crimson when bonked)
        let torsoColor = isStunned ? Color(red: 1.0, green: 0.24, blue: 0.22) : Color(red: 0.86, green: 0.20, blue: 0.22)
        let torsoRect = CGRect(x: -20, y: -70, width: 40, height: 38)
        ctx.fill(Path(roundedRect: torsoRect, cornerRadius: 10), with: .color(torsoColor))
        // Subtle plaid cross-stripe
        ctx.fill(Path(CGRect(x: -20, y: -55, width: 40, height: 7)), with: .color(Color.black.opacity(0.26)))
        ctx.fill(Path(CGRect(x: -4, y: -70, width: 8, height: 38)), with: .color(Color.black.opacity(0.24)))
        ctx.stroke(Path(roundedRect: torsoRect, cornerRadius: 10), with: .color(outline), lineWidth: 3)

        // Head
        let headRect = CGRect(x: -18, y: -102, width: 36, height: 36)
        ctx.fill(Path(ellipseIn: headRect), with: .color(Color(red: 1.0, green: 0.82, blue: 0.67)))
        ctx.stroke(Path(ellipseIn: headRect), with: .color(outline), lineWidth: 3)

        // Classic Lumberjack Beard
        let beardRect = CGRect(x: -15, y: -82, width: 32, height: 18)
        ctx.fill(Path(roundedRect: beardRect, cornerRadius: 8), with: .color(Color(red: 0.32, green: 0.18, blue: 0.09)))

        // Eye facing trunk
        ctx.fill(Path(ellipseIn: CGRect(x: 4, y: -90, width: 6, height: 7)), with: .color(outline))

        // Knit Beanie Cap
        let beanieRect = CGRect(x: -20, y: -112, width: 40, height: 18)
        ctx.fill(Path(roundedRect: beanieRect, cornerRadius: 9), with: .color(Color(red: 0.96, green: 0.72, blue: 0.18)))
        ctx.stroke(Path(roundedRect: beanieRect, cornerRadius: 9), with: .color(outline), lineWidth: 2.8)

        // Axe Arm + Steel Axe Head (rotates briskly into the trunk when chopping!)
        var axeCtx = ctx
        axeCtx.translateBy(x: 10, y: -54)
        let swingAngle: Double = isSwinging ? (-0.75 + sin(swingProgress * .pi) * 1.45) : (isStunned ? -1.1 : -0.45)
        axeCtx.rotate(by: .radians(swingAngle))

        // Wooden handle
        let handle = Path(roundedRect: CGRect(x: 0, y: -4, width: 42, height: 8), cornerRadius: 3)
        axeCtx.fill(handle, with: .color(Color(red: 0.64, green: 0.42, blue: 0.20)))
        axeCtx.stroke(handle, with: .color(outline), lineWidth: 2)

        // Gleaming axe blade
        var blade = Path()
        blade.move(to: CGPoint(x: 32, y: -14))
        blade.addLine(to: CGPoint(x: 46, y: -17))
        blade.addQuadCurve(to: CGPoint(x: 46, y: 17), control: CGPoint(x: 54, y: 0))
        blade.addLine(to: CGPoint(x: 32, y: 13))
        blade.closeSubpath()
        axeCtx.fill(blade, with: .color(Color(red: 0.82, green: 0.87, blue: 0.94)))
        axeCtx.stroke(blade, with: .color(outline), lineWidth: 2.2)

        // Crisp white axe-slash arc on chop!
        if isSwinging {
            var slash = Path()
            slash.addArc(
                center: CGPoint(x: 14, y: -54),
                radius: 48,
                startAngle: .radians(-0.8),
                endAngle: .radians(0.55),
                clockwise: false
            )
            ctx.stroke(slash, with: .color(Color.white.opacity(max(0, 1.0 - swingProgress))), lineWidth: 4.5)
        }

        // Stunned orbiting stars + 0.5s penalty progress bar above lumberjack!
        if isStunned {
            let starY = groundY - 128 * scale
            for i in 0..<3 {
                let phase = now * 9.0 + Double(i) * (2.0 * .pi / 3.0)
                let sx = jackX + CGFloat(cos(phase) * 20.0)
                let sy = starY + CGFloat(sin(phase) * 6.0)
                context.fill(Path(ellipseIn: CGRect(x: sx - 4, y: sy - 4, width: 8, height: 8)), with: .color(.yellow))
            }

            let frac = max(0, min(1, penaltyRemaining / TimberTreeEngine.wrongSidePenaltySeconds))
            let barW: CGFloat = 56
            let barRect = CGRect(x: jackX - barW * 0.5, y: starY - 18, width: barW, height: 7)
            context.fill(Path(roundedRect: barRect, cornerRadius: 3.5), with: .color(Color.black.opacity(0.65)))
            context.fill(
                Path(roundedRect: CGRect(x: barRect.minX, y: barRect.minY, width: barW * CGFloat(frac), height: 7), cornerRadius: 3.5),
                with: .color(Color(red: 1.0, green: 0.30, blue: 0.28))
            )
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
