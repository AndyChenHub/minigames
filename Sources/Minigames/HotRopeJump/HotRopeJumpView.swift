import SwiftUI

/// Authentic Mario Party Hot Rope Jump screen:
/// Volcanic magma cavern, leaping Podoboo bubbles, rotating pillar crank wheels, 15-fireball 3D rope,
/// squash-and-stretch animated Mario/Luigi/Peach/Yoshi with takeoff/landing dust puffs & 0ms touch-down jump!
public struct HotRopeJumpView: View {
    @ObservedObject var viewModel: HotRopeJumpViewModel
    let onExit: () -> Void

    @State private var showExitConfirm = false
    @State private var touchDownActive = false
    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    public init(viewModel: HotRopeJumpViewModel, onExit: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onExit = onExit
    }

    public var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.12, green: 0.03, blue: 0.06),
                    Color(red: 0.28, green: 0.06, blue: 0.04),
                    Color(red: 0.48, green: 0.12, blue: 0.03)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            if case .finished = viewModel.phase {
                PartyResultsView(
                    gameTitle: "Hot Rope Jump",
                    metricLabel: "JUMPS",
                    accentColor: Color(hex: 0xFF6B2B),
                    standings: viewModel.standings,
                    localPlayerId: viewModel.localPlayerId,
                    canRestart: viewModel.canRestart,
                    bestRecordText: viewModel.soloBestJumps > 0 ? "PERSONAL BEST: \(viewModel.soloBestJumps) JUMPS" : nil,
                    onPlayAgain: {
                        if viewModel.mode == .soloWithBots {
                            viewModel.startSolo()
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
                VStack(spacing: 0) {
                    topHUDHeader
                    volcanicStage
                }
            }

            if let msg = viewModel.disconnectBanner {
                disconnectOverlay(message: msg)
            }
        }
        .statusBarHidden(true)
        .confirmationDialog("Leave Hot Rope Jump?", isPresented: $showExitConfirm, titleVisibility: .visible) {
            Button("Leave Game", role: .destructive) {
                viewModel.leaveMatch()
                onExit()
            }
            Button("Keep Jumping", role: .cancel) {}
        }
    }

    // MARK: - Top Safe-Area HUD

    private var topHUDHeader: some View {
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
            .accessibilityIdentifier("hotRope.exitButton")
            .layoutPriority(2)

            Spacer(minLength: 4)

            HStack(spacing: 8) {
                Image(systemName: "flame.fill")
                    .foregroundStyle(.orange)
                Text("\(viewModel.localJumper?.jumpsCleared ?? viewModel.ropeSnapshot.completedSwings)")
                    .font(.system(size: 20, weight: .black, design: .monospaced))
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                Text("JUMPS")
                    .font(.system(size: 11, weight: .black, design: .rounded))
                    .foregroundStyle(.yellow)
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Color.black.opacity(0.45), in: Capsule())
            .overlay(Capsule().stroke(Color.orange.opacity(0.65), lineWidth: 1.5))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("hotRope.jumpsBadge")
            .layoutPriority(1)

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 1) {
                let alive = viewModel.jumpers.filter(\.isAlive).count
                Text("\(alive)/\(viewModel.jumpers.count) ALIVE")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .foregroundStyle(.white)
                Text(viewModel.ropeSnapshot.tempoLabel)
                    .font(.system(size: 10, weight: .black, design: .rounded))
                    .foregroundStyle(tempoColor(for: viewModel.ropeSnapshot.tempoLabel))
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("hotRope.statusBadge")
            .layoutPriority(2)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background {
            Color.black.opacity(0.28)
                .ignoresSafeArea(edges: .top)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tempoColor(for label: String) -> Color {
        switch label {
        case "FAKE-OUT!": return Color(red: 0.45, green: 0.88, blue: 1.0)
        case "SPEED UP!", "BLAZING!", "INFERNO!": return Color(red: 1.0, green: 0.34, blue: 0.24)
        default: return Color(red: 1.0, green: 0.80, blue: 0.24)
        }
    }

    // MARK: - 120Hz Volcanic Arena Canvas + 0ms Jump Trigger

    private var volcanicStage: some View {
        GeometryReader { geo in
            ZStack {
                TimelineView(.animation(minimumInterval: nil, paused: isUITestQuiesce)) { _ in
                    let now = MonotonicClock.nowSeconds()
                    Canvas { context, size in
                        renderLavaStage(context: &context, size: size, now: now)
                    }
                    .modifier(RopeShakeEffect(animatableData: CGFloat(viewModel.shakeTrigger)))
                    .animation(.easeOut(duration: 0.28), value: viewModel.shakeTrigger)
                }

                // 0ms Touch-Down Full Arena Jump Trigger
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { _ in
                                guard !touchDownActive else { return }
                                touchDownActive = true
                                viewModel.handleJumpTap()
                            }
                            .onEnded { _ in
                                touchDownActive = false
                            }
                    )
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Jump Over Fire Rope")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("hotRope.jumpZone")

                // Expressive Mario Party Tempo Callout Badge during Fake-Out / Speed Up!
                VStack {
                    if case .playing = viewModel.phase,
                       viewModel.ropeSnapshot.tempoLabel == "FAKE-OUT!" || viewModel.ropeSnapshot.tempoLabel == "SPEED UP!" || viewModel.ropeSnapshot.tempoLabel == "INFERNO!" {
                        Text(viewModel.ropeSnapshot.tempoLabel)
                            .font(.system(size: 16, weight: .black, design: .rounded))
                            .tracking(2.0)
                            .foregroundStyle(.black)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 6)
                            .background(tempoColor(for: viewModel.ropeSnapshot.tempoLabel), in: Capsule())
                            .shadow(color: .black.opacity(0.45), radius: 8, y: 3)
                            .padding(.top, 14)
                            .transition(.scale.combined(with: .opacity))
                            .allowsHitTesting(false)
                    }

                    Spacer()

                    Text("TAP ANYWHERE TO JUMP!")
                        .font(.system(size: 13, weight: .black, design: .rounded))
                        .tracking(1.2)
                        .foregroundStyle(.white.opacity(0.90))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.48), in: Capsule())
                        .overlay(Capsule().stroke(Color.orange.opacity(0.50), lineWidth: 1.2))
                        .scaleEffect(touchDownActive ? 0.94 : 1.0)
                        .animation(.spring(response: 0.14, dampingFraction: 0.6), value: touchDownActive)
                        .padding(.bottom, 18)
                        .allowsHitTesting(false)
                }

                if case .readyLeadIn = viewModel.phase {
                    VStack(spacing: 6) {
                        Text("HOT ROPE JUMP")
                            .font(.system(size: 14, weight: .black, design: .rounded))
                            .tracking(2)
                            .foregroundStyle(.orange)
                        Text("GET READY!")
                            .font(.system(size: 32, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 20)
                    .background(.ultraThinMaterial.opacity(0.92), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.orange.opacity(0.65), lineWidth: 2))
                    .allowsHitTesting(false)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    // MARK: - 120Hz Mario Party Volcanic Cavern Renderer

    private func renderLavaStage(context: inout GraphicsContext, size: CGSize, now: Double) {
        let w = size.width
        let h = size.height
        let bridgeY = h * 0.72
        let lavaY = h * 0.80
        let ropeCenterY = h * 0.45
        let ropeAmpY = bridgeY - ropeCenterY + 6

        // 1. Background Volcanic Cavern Silhouettes & Distant Magma Falls
        drawVolcanicCavernBackdrop(context: &context, w: w, h: h, lavaY: lavaY, now: now)

        // 2. Leaping Angry Podoboo Lava Bubbles behind the bridge!
        drawLeapingPodoboos(context: &context, w: w, lavaY: lavaY, now: now)

        // 3. Bubbling Magma Sea
        context.fill(
            Path(CGRect(x: 0, y: lavaY, width: w, height: h - lavaY)),
            with: .linearGradient(
                Gradient(colors: [
                    Color(red: 1.0, green: 0.56, blue: 0.12),
                    Color(red: 0.92, green: 0.24, blue: 0.05),
                    Color(red: 0.58, green: 0.08, blue: 0.03)
                ]),
                startPoint: CGPoint(x: w * 0.5, y: lavaY),
                endPoint: CGPoint(x: w * 0.5, y: h)
            )
        )
        // Bright shimmering surface glow + rising lava bubbles
        context.fill(
            Path(CGRect(x: 0, y: lavaY, width: w, height: 5)),
            with: .color(Color(red: 1.0, green: 0.90, blue: 0.36).opacity(0.75))
        )
        for i in 0..<8 {
            let bx: CGFloat = w * CGFloat(0.08 + Double(i) * 0.12) + CGFloat(sin(now * 1.5 + Double(i)) * 12.0)
            let br: CGFloat = CGFloat(10.0 + sin(now * 3.4 + Double(i) * 1.7) * 5.0)
            let by: CGFloat = lavaY + CGFloat(12.0 + Double(i % 2) * 16.0)
            context.fill(
                Path(ellipseIn: CGRect(x: bx - br, y: by, width: br * 2, height: br * 0.68)),
                with: .color(Color(red: 1.0, green: 0.88, blue: 0.32).opacity(0.62))
            )
        }

        // 4. Twin Volcanic Stone Pillars + Physically Rotating Rope Crank Wheels!
        let pillarW: CGFloat = 34
        let rope = viewModel.ropeSnapshot
        let crankRadius: CGFloat = 13
        let crankOffsetY = CGFloat(-cos(rope.angleRadians)) * crankRadius
        let crankOffsetX = CGFloat(sin(rope.angleRadians)) * 5.0
        let leftAnchor = CGPoint(x: pillarW * 0.88 + crankOffsetX, y: ropeCenterY + crankOffsetY)
        let rightAnchor = CGPoint(x: w - pillarW * 0.88 - crankOffsetX, y: ropeCenterY + crankOffsetY)

        for isLeft in [true, false] {
            let px: CGFloat = isLeft ? 0.0 : (w - pillarW)
            let pRect = CGRect(x: px, y: ropeCenterY - 30, width: pillarW, height: h - ropeCenterY + 30)
            context.fill(
                Path(pRect),
                with: .linearGradient(
                    Gradient(colors: [Color(red: 0.28, green: 0.22, blue: 0.27), Color(red: 0.16, green: 0.12, blue: 0.16)]),
                    startPoint: CGPoint(x: pRect.minX, y: pRect.midY),
                    endPoint: CGPoint(x: pRect.maxX, y: pRect.midY)
                )
            )
            context.stroke(Path(pRect), with: .color(Color.black.opacity(0.65)), lineWidth: 2)

            // Mechanical Bowser-Castle Flame Crank Wheel spinning with the rope!
            let wheelCenter = CGPoint(x: isLeft ? pillarW * 0.82 : (w - pillarW * 0.82), y: ropeCenterY)
            let wheelRect = CGRect(x: wheelCenter.x - 16, y: wheelCenter.y - 16, width: 32, height: 32)
            context.fill(Path(ellipseIn: wheelRect), with: .color(Color(red: 0.24, green: 0.19, blue: 0.22)))
            context.stroke(Path(ellipseIn: wheelRect), with: .color(Color.orange.opacity(0.85)), lineWidth: 2.5)
            // Crank arm connecting wheel center to rope anchor
            var arm = Path()
            arm.move(to: wheelCenter)
            arm.addLine(to: isLeft ? leftAnchor : rightAnchor)
            context.stroke(arm, with: .color(Color(red: 1.0, green: 0.82, blue: 0.28)), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
            context.fill(Path(ellipseIn: CGRect(x: wheelCenter.x - 4, y: wheelCenter.y - 4, width: 8, height: 8)), with: .color(.orange))
        }

        // 5. Stone Castle Bridge with Dynamic Heat-Reflection Glow when Fire Rope Sweeps Low!
        let bridgeRect = CGRect(x: pillarW - 4, y: bridgeY, width: w - (pillarW - 4) * 2, height: 24)
        context.fill(
            Path(roundedRect: bridgeRect, cornerRadius: 6),
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.36, green: 0.29, blue: 0.32), Color(red: 0.20, green: 0.16, blue: 0.19)]),
                startPoint: CGPoint(x: bridgeRect.midX, y: bridgeRect.minY),
                endPoint: CGPoint(x: bridgeRect.midX, y: bridgeRect.maxY)
            )
        )
        // Carved stone brick joints
        let brickCount = 8
        for b in 1..<brickCount {
            let bx = bridgeRect.minX + bridgeRect.width * CGFloat(b) / CGFloat(brickCount)
            var seam = Path()
            seam.move(to: CGPoint(x: bx, y: bridgeRect.minY))
            seam.addLine(to: CGPoint(x: bx, y: bridgeRect.maxY))
            context.stroke(seam, with: .color(Color.black.opacity(0.45)), lineWidth: 1.5)
        }
        // Dynamic fiery glow sweeping along top of bridge as rope nears ground strike (`angle ≈ π`)!
        let strikeProximity = max(0.0, 1.0 - abs(rope.angleRadians - .pi) / 0.85)
        if strikeProximity > 0.02 {
            let glowStrip = CGRect(x: bridgeRect.minX + 6, y: bridgeRect.minY - 3, width: bridgeRect.width - 12, height: 8)
            context.fill(
                Path(roundedRect: glowStrip, cornerRadius: 4),
                with: .color(Color(red: 1.0, green: 0.64, blue: 0.14).opacity(strikeProximity * 0.85))
            )
        }
        context.stroke(Path(roundedRect: bridgeRect, cornerRadius: 6), with: .color(Color.black.opacity(0.70)), lineWidth: 2.5)

        // 6. Draw Fire Rope BEHIND characters when `angle >= π`
        if !rope.isInFront {
            drawFireRope(context: &context, left: leftAnchor, right: rightAnchor, centerY: ropeCenterY, ampY: ropeAmpY, rope: rope, now: now)
        }

        // 7. Draw All 4 Characters (Mario, Luigi, Peach, Yoshi) with Full Mario Party Jump Squash & Dust FX!
        let jumpPixelScale = h * 0.62
        let charScale = min(1.06, max(0.76, w / 375.0))
        let simElapsed = viewModel.elapsedSeconds

        for jumper in viewModel.jumpers {
            let x = CGFloat(jumper.slotX) * w
            let altPx = CGFloat(jumper.height) * jumpPixelScale

            // Comedic singed knock-up spin tumble when hit by the fiery rope!
            var y = bridgeY - altPx
            var spinRad = 0.0
            if let singedAt = jumper.singedAtSeconds {
                let age = max(0, simElapsed - singedAt)
                if age < 0.75 {
                    let popArc = sin(min(1.0, age / 0.55) * .pi)
                    y = bridgeY - CGFloat(popArc * 52.0)
                    spinRad = age * 14.0 * (jumper.slotX < 0.5 ? -1.0 : 1.0)
                }
            }

            // Takeoff dust puff right as character launches off stone bridge
            let jumpAge = simElapsed - jumper.lastJumpAtSeconds
            if jumpAge >= 0 && jumpAge < 0.24 {
                let u = jumpAge / 0.24
                CharacterSpriteRenderer.drawDustPuff(
                    context: &context,
                    center: CGPoint(x: x - CGFloat(u * 14.0), y: bridgeY - 4),
                    radius: CGFloat(7 + u * 8),
                    color: .white,
                    alpha: (1.0 - u) * 0.65
                )
                CharacterSpriteRenderer.drawDustPuff(
                    context: &context,
                    center: CGPoint(x: x + CGFloat(u * 14.0), y: bridgeY - 4),
                    radius: CGFloat(7 + u * 8),
                    color: .white,
                    alpha: (1.0 - u) * 0.65
                )
            }

            // Elastic landing squash + landing dust cloud
            let landAge = simElapsed - jumper.lastLandAtSeconds
            let landingSquash: Double = (landAge >= 0 && landAge < 0.14) ? (1.0 - landAge / 0.14) : 0.0
            if landAge >= 0 && landAge < 0.20 {
                let u = landAge / 0.20
                CharacterSpriteRenderer.drawDustPuff(
                    context: &context,
                    center: CGPoint(x: x, y: bridgeY - 2),
                    radius: CGFloat(9 + u * 11),
                    color: Color(red: 1.0, green: 0.94, blue: 0.84),
                    alpha: (1.0 - u) * 0.60
                )
            }

            let pose: CharacterAnimPose = !jumper.isAlive ? .eliminated : (jumper.height > 0.01 ? .jumping : .idle)

            // Crisp pulsing player indicator arrow above your character
            if jumper.id == viewModel.localPlayerId {
                let arrowBob = CGFloat(sin(now * 6.5) * 3.0)
                let tag = Text("▼ YOU")
                    .font(.system(size: 10, weight: .black, design: .rounded))
                    .foregroundStyle(.yellow)
                context.draw(tag, at: CGPoint(x: x, y: y - 94 * charScale + arrowBob))
            }

            CharacterSpriteRenderer.drawFullBody(
                context: &context,
                character: jumper.character,
                footPoint: CGPoint(x: x, y: y),
                scale: charScale,
                facingRight: jumper.slotX < 0.5,
                pose: pose,
                time: now,
                altitude: jumper.isAlive ? altPx : 0,
                velocityY: jumper.velocityY,
                landingSquash: landingSquash,
                spinAngleRadians: spinRad
            )

            // Comedic Singed Flame + Rising Cartoon Smoke Rings when eliminated!
            if let singedAt = jumper.singedAtSeconds {
                let age = max(0, simElapsed - singedAt)
                if age < 0.90 {
                    let u = age / 0.90
                    if age < 0.35 {
                        CharacterSpriteRenderer.drawImpactBurst(
                            context: &context,
                            center: CGPoint(x: x, y: y - 28 * charScale),
                            outerRadius: CGFloat(20 + (age / 0.35) * 28),
                            rays: 9,
                            rotation: age * 6.0,
                            fill: Color(red: 1.0, green: 0.62, blue: 0.14),
                            alpha: max(0, 1.0 - age / 0.35)
                        )
                    }
                    // Rising soot smoke puffs
                    for puff in 0..<3 {
                        let py = y - 34 * charScale - CGFloat(u * 55.0 + Double(puff) * 14.0)
                        let px = x + CGFloat(sin(age * 9.0 + Double(puff) * 2.1) * 14.0)
                        CharacterSpriteRenderer.drawDustPuff(
                            context: &context,
                            center: CGPoint(x: px, y: py),
                            radius: CGFloat(10 + u * 12),
                            color: Color(red: 0.25, green: 0.22, blue: 0.24),
                            alpha: max(0, 0.72 * (1.0 - u))
                        )
                    }
                }
            }
        }

        // 8. Draw Fire Rope IN FRONT of characters when swinging down (`0 < angle < π`)
        if rope.isInFront {
            drawFireRope(context: &context, left: leftAnchor, right: rightAnchor, centerY: ropeCenterY, ampY: ropeAmpY, rope: rope, now: now)
        }
    }

    private func drawVolcanicCavernBackdrop(context: inout GraphicsContext, w: CGFloat, h: CGFloat, lavaY: CGFloat, now: Double) {
        // Distant dark stalactites along upper cavern ceiling
        for i in 0..<6 {
            let sx = w * CGFloat(0.08 + Double(i) * 0.17)
            let sh = CGFloat(38 + (i % 3) * 20)
            var stal = Path()
            stal.move(to: CGPoint(x: sx - 20, y: 0))
            stal.addLine(to: CGPoint(x: sx + 20, y: 0))
            stal.addLine(to: CGPoint(x: sx, y: sh))
            stal.closeSubpath()
            context.fill(stal, with: .color(Color.black.opacity(0.32)))
        }

        // Glowing background magma falls shimmering subtly
        for xf in [0.24, 0.76] as [CGFloat] {
            let fx = w * xf
            let fallW: CGFloat = 18 + CGFloat(sin(now * 3.0 + Double(xf) * 10.0) * 2.5)
            let fallRect = CGRect(x: fx - fallW * 0.5, y: h * 0.24, width: fallW, height: lavaY - h * 0.24)
            context.fill(
                Path(roundedRect: fallRect, cornerRadius: 8),
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 1.0, green: 0.44, blue: 0.08).opacity(0.22),
                        Color(red: 1.0, green: 0.64, blue: 0.14).opacity(0.42)
                    ]),
                    startPoint: CGPoint(x: fx, y: fallRect.minY),
                    endPoint: CGPoint(x: fx, y: fallRect.maxY)
                )
            )
        }

        // Ambient rising volcanic embers
        for i in 0..<12 {
            let ex = CGFloat((Double(i) * 67.3 + sin(now * 1.4 + Double(i)) * 24.0).truncatingRemainder(dividingBy: Double(max(1, w))))
            let rawY = Double(h) - (now * (30.0 + Double(i % 4) * 10.0) + Double(i) * 61.0).truncatingRemainder(dividingBy: Double(max(1, h)))
            context.fill(
                Path(ellipseIn: CGRect(x: ex, y: CGFloat(rawY), width: 3.5, height: 3.5)),
                with: .color(Color(red: 1.0, green: 0.80, blue: 0.24).opacity(0.55))
            )
        }
    }

    private func drawLeapingPodoboos(context: inout GraphicsContext, w: CGFloat, lavaY: CGFloat, now: Double) {
        // Two classic Mario Podoboo lava fireballs jumping gracefully in arcs out of the magma!
        let specs: [(CGFloat, Double, Double, CGFloat)] = [
            (0.28, 3.6, 0.0, 95),
            (0.72, 4.3, 1.9, 82)
        ]
        for (xFrac, period, phaseOffset, peakH) in specs {
            let cycle = (now + phaseOffset).truncatingRemainder(dividingBy: period) / period
            guard cycle < 0.42 else { continue }
            let u = cycle / 0.42
            let arc = sin(u * .pi)
            let px = w * xFrac
            let py = lavaY + 8 - CGFloat(arc) * peakH
            let r: CGFloat = 12
            // Glow halo
            context.fill(
                Path(ellipseIn: CGRect(x: px - r * 1.6, y: py - r * 1.6, width: r * 3.2, height: r * 3.2)),
                with: .color(Color.orange.opacity(0.30))
            )
            // Fireball body
            let rect = CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)
            context.fill(
                Path(ellipseIn: rect),
                with: .radialGradient(
                    Gradient(colors: [.white, .yellow, .orange, Color(red: 0.88, green: 0.14, blue: 0.04)]),
                    center: CGPoint(x: px, y: py),
                    startRadius: 1,
                    endRadius: r
                )
            )
            // Classic cute angry Podoboo eyes!
            context.fill(Path(ellipseIn: CGRect(x: px - 5, y: py - 3, width: 3.5, height: 5)), with: .color(.black))
            context.fill(Path(ellipseIn: CGRect(x: px + 1.5, y: py - 3, width: 3.5, height: 5)), with: .color(.black))
        }
    }

    private func drawFireRope(
        context: inout GraphicsContext,
        left: CGPoint,
        right: CGPoint,
        centerY: CGFloat,
        ampY: CGFloat,
        rope: RopeSnapshot,
        now: Double
    ) {
        let depth = sin(rope.angleRadians)
        let sagY = -cos(rope.angleRadians) * Double(ampY)
        let orbCount = 15

        // Fiery core energy tether
        var tether = Path()
        tether.move(to: left)
        let control = CGPoint(x: (left.x + right.x) * 0.5, y: centerY + CGFloat(sagY) * 1.18)
        tether.addQuadCurve(to: right, control: control)
        context.stroke(
            tether,
            with: .color(Color.orange.opacity(rope.isInFront ? 0.92 : 0.42)),
            lineWidth: rope.isInFront ? 6.5 : 3.5
        )
        context.stroke(
            tether,
            with: .color(Color.yellow.opacity(rope.isInFront ? 0.85 : 0.25)),
            lineWidth: rope.isInFront ? 2.5 : 1.5
        )

        // 15 Linked Podoboo Fireball Orbs + Trailing Sparks!
        for i in 0..<orbCount {
            let u = Double(i) / Double(orbCount - 1)
            let arch = sin(u * .pi)
            let ox = left.x + (right.x - left.x) * CGFloat(u)
            let oy = centerY + CGFloat(sagY * arch)
            let baseR = (rope.isStrikeZone ? 15.0 : 11.5) * (0.76 + 0.30 * ((depth + 1.0) * 0.5)) * (0.70 + 0.38 * arch)
            let flicker = sin(now * 26.0 + Double(i) * 1.4) * 1.8
            let r = CGFloat(max(5, baseR + flicker))

            // Trailing flame spark wisp opposite rope velocity
            let trailDy: CGFloat = CGFloat(-sin(rope.angleRadians) * 12.0 * arch)
            let sparkR = r * 0.48
            context.fill(
                Path(ellipseIn: CGRect(x: ox - sparkR, y: oy + trailDy - sparkR, width: sparkR * 2, height: sparkR * 2)),
                with: .color(Color(red: 1.0, green: 0.46, blue: 0.08).opacity(rope.isInFront ? 0.48 : 0.22))
            )

            // Outer heat bloom
            let glowRect = CGRect(x: ox - r * 1.55, y: oy - r * 1.55, width: r * 3.1, height: r * 3.1)
            context.fill(
                Path(ellipseIn: glowRect),
                with: .color(Color.orange.opacity(rope.isInFront ? 0.36 : 0.14))
            )

            // Blazing orb core
            let orbRect = CGRect(x: ox - r, y: oy - r, width: r * 2, height: r * 2)
            context.fill(
                Path(ellipseIn: orbRect),
                with: .radialGradient(
                    Gradient(colors: [.white, .yellow, .orange, Color(red: 0.90, green: 0.14, blue: 0.04)]),
                    center: CGPoint(x: ox, y: oy),
                    startRadius: 1,
                    endRadius: r
                )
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
                .background(ArcadeTheme.gold, in: Capsule())
            }
            .padding(28)
            .background(Color(red: 0.14, green: 0.10, blue: 0.14), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }
}

private struct RopeShakeEffect: GeometryEffect {
    var amount: CGFloat = 10
    var shakesPerUnit: CGFloat = 3
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(
            CGAffineTransform(translationX: amount * sin(animatableData * .pi * shakesPerUnit), y: 0)
        )
    }
}
