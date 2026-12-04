import SwiftUI

/// Authentic Mario Party Hot Rope Jump screen:
/// Volcanic lava cavern, 3D depth-sorted blazing fireball jump rope, 4 animated characters, 0ms jump touch-down!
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
                    Color(red: 0.14, green: 0.04, blue: 0.06),
                    Color(red: 0.28, green: 0.07, blue: 0.05),
                    Color(red: 0.45, green: 0.12, blue: 0.04)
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
                    .background(Color.black.opacity(0.40), in: Circle())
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
            .overlay(Capsule().stroke(Color.orange.opacity(0.6), lineWidth: 1.5))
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
                    .foregroundStyle(Color(red: 1.0, green: 0.78, blue: 0.24))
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
                    .animation(.easeOut(duration: 0.3), value: viewModel.shakeTrigger)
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

                VStack {
                    Spacer()
                    Text("TAP ANYWHERE TO JUMP!")
                        .font(.system(size: 13, weight: .black, design: .rounded))
                        .tracking(1.2)
                        .foregroundStyle(.white.opacity(0.88))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.48), in: Capsule())
                        .overlay(Capsule().stroke(Color.orange.opacity(0.45), lineWidth: 1))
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

    private func renderLavaStage(context: inout GraphicsContext, size: CGSize, now: Double) {
        let w = size.width
        let h = size.height
        let bridgeY = h * 0.72
        let lavaY = h * 0.80
        let ropeCenterY = h * 0.45
        let ropeAmpY = bridgeY - ropeCenterY + 6

        // 1. Bubbling Magma Sea
        context.fill(
            Path(CGRect(x: 0, y: lavaY, width: w, height: h - lavaY)),
            with: .linearGradient(
                Gradient(colors: [
                    Color(red: 1.0, green: 0.44, blue: 0.08),
                    Color(red: 0.78, green: 0.14, blue: 0.04)
                ]),
                startPoint: CGPoint(x: w * 0.5, y: lavaY),
                endPoint: CGPoint(x: w * 0.5, y: h)
            )
        )
        for i in 0..<7 {
            let bx: CGFloat = w * CGFloat(0.1 + Double(i) * 0.13) + CGFloat(sin(now * 1.4 + Double(i)) * 12.0)
            let br: CGFloat = CGFloat(12.0 + sin(now * 3.0 + Double(i) * 1.7) * 5.0)
            context.fill(
                Path(ellipseIn: CGRect(x: bx - br, y: lavaY + 12, width: br * 2, height: br * 0.7)),
                with: .color(Color.yellow.opacity(0.5))
            )
        }

        // 2. Twin Volcanic Stone Pillars & Bridge Platform
        let pillarW: CGFloat = 32
        let leftAnchor = CGPoint(x: pillarW * 0.85, y: ropeCenterY)
        let rightAnchor = CGPoint(x: w - pillarW * 0.85, y: ropeCenterY)

        for px in [0.0, w - pillarW] {
            context.fill(
                Path(CGRect(x: px, y: ropeCenterY - 24, width: pillarW, height: h - ropeCenterY + 24)),
                with: .color(Color(red: 0.22, green: 0.18, blue: 0.22))
            )
        }

        let bridgeRect = CGRect(x: pillarW - 4, y: bridgeY, width: w - (pillarW - 4) * 2, height: 22)
        context.fill(Path(roundedRect: bridgeRect, cornerRadius: 6), with: .color(Color(red: 0.30, green: 0.24, blue: 0.26)))
        context.stroke(Path(roundedRect: bridgeRect, cornerRadius: 6), with: .color(Color.black.opacity(0.65)), lineWidth: 2.5)

        let rope = viewModel.ropeSnapshot

        // 3. Draw Fire Rope BEHIND characters when `angle >= π`
        if !rope.isInFront {
            drawFireRope(context: &context, left: leftAnchor, right: rightAnchor, centerY: ropeCenterY, ampY: ropeAmpY, rope: rope, now: now)
        }

        // 4. Draw All 4 Characters (Mario, Luigi, Peach, Yoshi)
        let jumpPixelScale = h * 0.62
        let charScale = min(1.02, max(0.74, w / 390.0))

        for jumper in viewModel.jumpers {
            let x = CGFloat(jumper.slotX) * w
            let y = bridgeY - CGFloat(jumper.height) * jumpPixelScale
            let pose: CharacterAnimPose = !jumper.isAlive ? .eliminated : (jumper.height > 0.01 ? .jumping : .idle)

            // Crisp player indicator arrow above your own character
            if jumper.id == viewModel.localPlayerId {
                let tag = Text("▼ YOU")
                    .font(.system(size: 10, weight: .black, design: .rounded))
                    .foregroundStyle(.yellow)
                context.draw(tag, at: CGPoint(x: x, y: y - 92 * charScale))
            }

            CharacterSpriteRenderer.drawFullBody(
                context: &context,
                character: jumper.character,
                footPoint: CGPoint(x: x, y: y),
                scale: charScale,
                facingRight: jumper.slotX < 0.5,
                pose: pose,
                time: now
            )

            // Singed flame burst when eliminated
            if let singedAt = jumper.singedAtSeconds {
                let age = max(0, viewModel.elapsedSeconds - singedAt)
                if age < 0.7 {
                    let radius = CGFloat(24 + age * 45)
                    context.fill(
                        Path(ellipseIn: CGRect(x: x - radius, y: y - 36 - radius * 0.5, width: radius * 2, height: radius)),
                        with: .color(Color.orange.opacity(max(0, 0.75 - age)))
                    )
                }
            }
        }

        // 5. Draw Fire Rope IN FRONT of characters when swinging down (`0 < angle < π`)
        if rope.isInFront {
            drawFireRope(context: &context, left: leftAnchor, right: rightAnchor, centerY: ropeCenterY, ampY: ropeAmpY, rope: rope, now: now)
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
        let depth = sin(rope.angleRadians) // +1 in front, -1 behind
        let sagY = -cos(rope.angleRadians) * Double(ampY) // -amp at top, +amp at bottom strike!
        let orbCount = 13

        // Glowing core fiery tether curve
        var tether = Path()
        tether.move(to: left)
        let control = CGPoint(x: (left.x + right.x) * 0.5, y: centerY + CGFloat(sagY) * 1.18)
        tether.addQuadCurve(to: right, control: control)
        context.stroke(
            tether,
            with: .color(Color.orange.opacity(rope.isInFront ? 0.9 : 0.45)),
            lineWidth: rope.isInFront ? 6 : 3.5
        )

        // Linked Podoboo fireball orbs along the rope
        for i in 0..<orbCount {
            let u = Double(i) / Double(orbCount - 1)
            let arch = sin(u * .pi)
            let ox = left.x + (right.x - left.x) * CGFloat(u)
            let oy = centerY + CGFloat(sagY * arch)
            let baseR = (rope.isStrikeZone ? 14.5 : 11.5) * (0.78 + 0.28 * ((depth + 1.0) * 0.5)) * (0.72 + 0.35 * arch)
            let flicker = sin(now * 24.0 + Double(i) * 1.3) * 1.8
            let r = CGFloat(max(5, baseR + flicker))

            let glowRect = CGRect(x: ox - r * 1.45, y: oy - r * 1.45, width: r * 2.9, height: r * 2.9)
            context.fill(
                Path(ellipseIn: glowRect),
                with: .color(Color.orange.opacity(rope.isInFront ? 0.38 : 0.16))
            )

            let orbRect = CGRect(x: ox - r, y: oy - r, width: r * 2, height: r * 2)
            context.fill(
                Path(ellipseIn: orbRect),
                with: .radialGradient(
                    Gradient(colors: [.white, .yellow, .orange, Color(red: 0.9, green: 0.16, blue: 0.04)]),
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
