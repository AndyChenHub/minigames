import SwiftUI

/// Mario Party Snowball Summit screen:
/// Snowy mountain plateau, drag-anywhere thumbstick to pack & steer your snowball, and dedicated Throw button!
public struct SnowballSummitView: View {
    @ObservedObject var viewModel: SnowballSummitViewModel
    let onExit: () -> Void

    @State private var showExitConfirm = false
    @State private var dragOrigin: CGPoint? = nil
    @State private var dragCurrent: CGPoint? = nil
    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    public init(viewModel: SnowballSummitViewModel, onExit: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onExit = onExit
    }

    public var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.16, blue: 0.30),
                    Color(red: 0.13, green: 0.28, blue: 0.48),
                    Color(red: 0.18, green: 0.38, blue: 0.58)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            if case .finished = viewModel.phase {
                PartyResultsView(
                    gameTitle: "Snowball Summit",
                    metricLabel: "KOs",
                    accentColor: ArcadeTheme.sky,
                    standings: viewModel.standings,
                    localPlayerId: viewModel.localPlayerId,
                    canRestart: viewModel.canRestart,
                    bestRecordText: viewModel.soloWins > 0 ? "SUMMIT VICTORIES: \(viewModel.soloWins)" : nil,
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
                    mountainArena
                    bottomThrowControlDock
                }
            }

            if let msg = viewModel.disconnectBanner {
                disconnectOverlay(message: msg)
            }
        }
        .statusBarHidden(true)
        .confirmationDialog("Leave Snowball Summit?", isPresented: $showExitConfirm, titleVisibility: .visible) {
            Button("Leave Game", role: .destructive) {
                viewModel.leaveMatch()
                onExit()
            }
            Button("Keep Brawling", role: .cancel) {}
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
                    .background(Color.black.opacity(0.38), in: Circle())
            }
            .accessibilityIdentifier("snowball.exitButton")
            .layoutPriority(2)

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                Image(systemName: "snowflake")
                    .foregroundStyle(ArcadeTheme.sky)
                let alive = viewModel.engine.players.filter(\.isAlive).count
                Text("\(alive)/\(viewModel.engine.players.count) ON SUMMIT")
                    .font(.system(size: 14, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.black.opacity(0.42), in: Capsule())
            .overlay(Capsule().stroke(ArcadeTheme.sky.opacity(0.5), lineWidth: 1.5))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("snowball.aliveBadge")
            .layoutPriority(1)

            Spacer(minLength: 4)

            HStack(spacing: 4) {
                Image(systemName: "timer")
                    .font(.system(size: 12, weight: .black))
                Text(String(format: "%.0fs", ceil(viewModel.remainingSeconds)))
                    .font(.system(size: 16, weight: .black, design: .monospaced))
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(viewModel.remainingSeconds <= 5.0 ? Color(red: 1.0, green: 0.35, blue: 0.35) : .white)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(Color.black.opacity(0.42), in: Capsule())
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("snowball.timerBadge")
            .layoutPriority(2)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background {
            Color.black.opacity(0.22)
                .ignoresSafeArea(edges: .top)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Snowy Mountain Peak Arena

    private var mountainArena: some View {
        GeometryReader { geo in
            ZStack {
                TimelineView(.animation(minimumInterval: nil, paused: isUITestQuiesce)) { _ in
                    let now = MonotonicClock.nowSeconds()
                    Canvas { context, size in
                        renderMountain(context: &context, size: size, now: now)
                    }
                    .modifier(SnowShakeEffect(animatableData: CGFloat(viewModel.shakeTrigger)))
                    .animation(.easeOut(duration: 0.3), value: viewModel.shakeTrigger)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Snowball Summit Arena")
                .accessibilityIdentifier("snowball.arenaCanvas")

                // Drag-anywhere dynamic virtual thumbstick
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if dragOrigin == nil {
                                    dragOrigin = value.startLocation
                                }
                                dragCurrent = value.location
                                let origin = dragOrigin ?? value.startLocation
                                let maxDrag: CGFloat = 52
                                let rawDX = (value.location.x - origin.x) / maxDrag
                                let rawDY = (value.location.y - origin.y) / maxDrag
                                let mag = hypot(rawDX, rawDY)
                                if mag > 1.0 {
                                    viewModel.setMoveInput(dx: Double(rawDX / mag), dy: Double(rawDY / mag))
                                } else {
                                    viewModel.setMoveInput(dx: Double(rawDX), dy: Double(rawDY))
                                }
                            }
                            .onEnded { _ in
                                dragOrigin = nil
                                dragCurrent = nil
                                viewModel.setMoveInput(dx: 0, dy: 0)
                            }
                    )

                if case .readyLeadIn = viewModel.phase {
                    VStack(spacing: 6) {
                        Text("SNOWBALL SUMMIT")
                            .font(.system(size: 14, weight: .black, design: .rounded))
                            .tracking(2)
                            .foregroundStyle(ArcadeTheme.sky)
                        Text("PACK & BLAST!")
                            .font(.system(size: 30, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 20)
                    .background(.ultraThinMaterial.opacity(0.92), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22).stroke(ArcadeTheme.sky.opacity(0.65), lineWidth: 2))
                    .allowsHitTesting(false)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    // MARK: - Dedicated Non-Overlapping Bottom Control Dock

    private var bottomThrowControlDock: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text("DRAG ARENA TO ROLL SNOW")
                    .font(.system(size: 10, weight: .black, design: .rounded))
                    .tracking(1.1)
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)

                GeometryReader { barGeo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.16))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [ArcadeTheme.sky, .white],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(8, barGeo.size.width * CGFloat(viewModel.snowballChargeFraction)))
                    }
                }
                .frame(height: 10)

                Text(viewModel.canThrowSnowball ? "Snowball Ready!" : "Keep moving to pack snow...")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(viewModel.canThrowSnowball ? ArcadeTheme.sky : .white.opacity(0.6))
                    .lineLimit(1)
            }

            Button {
                viewModel.requestThrowSnowball()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "snowflake")
                    Text("THROW")
                }
                .font(.system(size: 16, weight: .black, design: .rounded))
                .foregroundStyle(viewModel.canThrowSnowball ? .black : .white.opacity(0.5))
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .background(
                    viewModel.canThrowSnowball
                        ? AnyShapeStyle(LinearGradient(colors: [Color.white, ArcadeTheme.sky], startPoint: .top, endPoint: .bottom))
                        : AnyShapeStyle(Color.white.opacity(0.12)),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            }
            .disabled(!viewModel.canThrowSnowball)
            .accessibilityIdentifier("snowball.throwButton")
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background {
            Color.black.opacity(0.36)
                .ignoresSafeArea(edges: .bottom)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - 120Hz Mountain Canvas Renderer

    private func renderMountain(context: inout GraphicsContext, size: CGSize, now: Double) {
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        let maxR = min(size.width, size.height) * 0.44
        let currentR = maxR * CGFloat(viewModel.engine.currentArenaRadius)

        // 1. Steep icy cliff underside & cloud ring
        let cliffRect = CGRect(x: center.x - currentR - 6, y: center.y - currentR + 12, width: (currentR + 6) * 2, height: (currentR + 6) * 2)
        context.fill(Path(ellipseIn: cliffRect), with: .color(Color(red: 0.16, green: 0.28, blue: 0.46)))

        // 2. Snowy Summit Plateau
        let plateauRect = CGRect(x: center.x - currentR, y: center.y - currentR, width: currentR * 2, height: currentR * 2)
        context.fill(
            Path(ellipseIn: plateauRect),
            with: .radialGradient(
                Gradient(colors: [
                    Color(red: 0.96, green: 0.99, blue: 1.00),
                    Color(red: 0.80, green: 0.91, blue: 0.99),
                    Color(red: 0.62, green: 0.80, blue: 0.96)
                ]),
                center: center,
                startRadius: 10,
                endRadius: currentR
            )
        )
        // Danger ice rim
        context.stroke(
            Path(ellipseIn: plateauRect),
            with: .color(Color(red: 0.35, green: 0.72, blue: 1.0)),
            lineWidth: 5
        )
        // Inner safe ring guide
        let safeRect = CGRect(x: center.x - currentR * 0.72, y: center.y - currentR * 0.72, width: currentR * 1.44, height: currentR * 1.44)
        context.stroke(
            Path(ellipseIn: safeRect),
            with: .color(Color(red: 0.45, green: 0.70, blue: 0.92).opacity(0.35)),
            style: StrokeStyle(lineWidth: 2, dash: [6, 6])
        )

        // 3. Aiming trajectory dotted indicator for local player
        if let me = viewModel.localPlayer, me.isAlive {
            let pPt = CGPoint(x: center.x + CGFloat(me.x) * maxR, y: center.y + CGFloat(me.y) * maxR)
            var aimPath = Path()
            aimPath.move(to: pPt)
            aimPath.addLine(to: CGPoint(
                x: pPt.x + CGFloat(cos(me.facingAngle)) * maxR * 0.55,
                y: pPt.y + CGFloat(sin(me.facingAngle)) * maxR * 0.55
            ))
            context.stroke(
                aimPath,
                with: .color(me.character.primaryColor.opacity(0.55)),
                style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [6, 6])
            )
        }

        // 4. Characters sorted back-to-front by Y + their packed snowballs!
        let sortedPlayers = viewModel.engine.players.sorted { $0.y < $1.y }
        let charScale = min(0.76, max(0.56, maxR / 215.0))

        for p in sortedPlayers {
            let px = center.x + CGFloat(p.x) * maxR
            let py = center.y + CGFloat(p.y) * maxR
            let fallScale = p.isAlive ? 1.0 : max(0.1, 1.0 - p.fallProgress)

            // Held snowball right in front of the player
            if p.isAlive {
                let sbR = CGFloat(p.snowballRadius) * maxR
                let sbX = px + CGFloat(cos(p.facingAngle)) * (sbR + 12 * charScale)
                let sbY = py - 8 * charScale + CGFloat(sin(p.facingAngle)) * (sbR + 10 * charScale)
                drawSnowball(context: &context, center: CGPoint(x: sbX, y: sbY), radius: sbR)
            }

            let speed = hypot(p.vx, p.vy)
            let pose: CharacterAnimPose = !p.isAlive ? .eliminated : (speed > 0.12 ? .pushing : .idle)
            CharacterSpriteRenderer.drawFullBody(
                context: &context,
                character: p.character,
                footPoint: CGPoint(x: px, y: py + 12 * charScale),
                scale: charScale * CGFloat(fallScale),
                facingRight: cos(p.facingAngle) >= 0,
                pose: pose,
                time: now
            )

            if p.id == viewModel.localPlayerId && p.isAlive {
                let tag = Text("YOU")
                    .font(.system(size: 10, weight: .black, design: .rounded))
                    .foregroundStyle(Color(red: 0.08, green: 0.16, blue: 0.30))
                context.draw(tag, at: CGPoint(x: px, y: py - 58 * charScale))
            }
        }

        // 5. Launched Giant Snowball Projectiles
        for proj in viewModel.engine.projectiles {
            let sx = center.x + CGFloat(proj.x) * maxR
            let sy = center.y + CGFloat(proj.y) * maxR
            let r = CGFloat(proj.radius) * maxR
            drawSnowball(context: &context, center: CGPoint(x: sx, y: sy), radius: r)
        }

        // 6. Impact Snow Bursts
        for burst in viewModel.snowBursts {
            let age = now - burst.createdAt
            guard age >= 0 && age < 0.5 else { continue }
            let prog = age / 0.5
            let bx = center.x + CGFloat(burst.x) * maxR
            let by = center.y + CGFloat(burst.y) * maxR
            let br = CGFloat(burst.radius) * maxR * CGFloat(0.8 + prog * 1.4)
            context.stroke(
                Path(ellipseIn: CGRect(x: bx - br, y: by - br, width: br * 2, height: br * 2)),
                with: .color(Color.white.opacity(max(0, 1.0 - prog))),
                lineWidth: 4
            )
        }

        // 7. Gentle falling snow ambience
        for i in 0..<18 {
            let fx = CGFloat((Double(i) * 73.1 + now * 16.0).truncatingRemainder(dividingBy: Double(max(1, size.width))))
            let fy = CGFloat((Double(i) * 47.3 + now * 38.0).truncatingRemainder(dividingBy: Double(max(1, size.height))))
            context.fill(Path(ellipseIn: CGRect(x: fx, y: fy, width: 4, height: 4)), with: .color(.white.opacity(0.45)))
        }

        // 8. Translucent virtual joystick indicator while dragging
        if let origin = dragOrigin, let current = dragCurrent {
            context.stroke(
                Path(ellipseIn: CGRect(x: origin.x - 36, y: origin.y - 36, width: 72, height: 72)),
                with: .color(Color.white.opacity(0.35)),
                lineWidth: 2
            )
            let dx = current.x - origin.x
            let dy = current.y - origin.y
            let mag = max(1, hypot(dx, dy))
            let clamped = min(36, mag)
            let knobX = origin.x + (dx / mag) * clamped
            let knobY = origin.y + (dy / mag) * clamped
            context.fill(
                Path(ellipseIn: CGRect(x: knobX - 16, y: knobY - 16, width: 32, height: 32)),
                with: .color(ArcadeTheme.sky.opacity(0.65))
            )
        }
    }

    private func drawSnowball(context: inout GraphicsContext, center: CGPoint, radius: CGFloat) {
        let shadowRect = CGRect(x: center.x - radius, y: center.y - radius * 0.4 + radius * 0.55, width: radius * 2, height: radius * 0.85)
        context.fill(Path(ellipseIn: shadowRect), with: .color(Color(red: 0.25, green: 0.45, blue: 0.68).opacity(0.35)))

        let ballRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        context.fill(
            Path(ellipseIn: ballRect),
            with: .radialGradient(
                Gradient(colors: [.white, Color(red: 0.84, green: 0.94, blue: 1.0), Color(red: 0.58, green: 0.78, blue: 0.96)]),
                center: CGPoint(x: center.x - radius * 0.28, y: center.y - radius * 0.28),
                startRadius: 1,
                endRadius: radius * 1.15
            )
        )
        context.stroke(Path(ellipseIn: ballRect), with: .color(Color(red: 0.25, green: 0.50, blue: 0.78)), lineWidth: 2)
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
                .background(ArcadeTheme.sky, in: Capsule())
            }
            .padding(28)
            .background(Color(red: 0.10, green: 0.16, blue: 0.26), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }
}

private struct SnowShakeEffect: GeometryEffect {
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
