import SwiftUI

/// Mario Party Snowball Bumper Brawl screen:
/// Ride glossy character-striped snow-bumper balls across an eroding icy summit,
/// steer to build momentum, and keep bumping rivals until they're knocked off the cliff!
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
                    gameTitle: "Snowball Bumpers",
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
                    bottomBoostControlDock
                }
            }

            if let msg = viewModel.disconnectBanner {
                disconnectOverlay(message: msg)
            }
        }
        .statusBarHidden(true)
        .confirmationDialog("Leave Snowball Bumpers?", isPresented: $showExitConfirm, titleVisibility: .visible) {
            Button("Leave Game", role: .destructive) {
                viewModel.leaveMatch()
                onExit()
            }
            Button("Keep Bumping", role: .cancel) {}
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

    // MARK: - Snowy Mountain Peak Bumper Arena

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
                .accessibilityLabel("Snowball Bumpers Arena")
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
                    GameCountdownOverlay(
                        title: "SNOWBALL BUMPERS",
                        subtitle: "BUMP RIVALS OFF THE CLIFF!",
                        accentColor: ArcadeTheme.sky,
                        countdownNumber: viewModel.countdownNumber
                    )
                } else if viewModel.showGoFlash {
                    GameCountdownOverlay(
                        title: "SNOWBALL BUMPERS",
                        subtitle: "BUMP THEM OFF!",
                        accentColor: ArcadeTheme.sky,
                        countdownNumber: 0
                    )
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    // MARK: - Dedicated Non-Overlapping Bottom Bumper Boost Dock

    private var bottomBoostControlDock: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text("DRAG ARENA TO BUMP RIVALS OFF")
                    .font(.system(size: 10, weight: .black, design: .rounded))
                    .tracking(1.1)
                    .foregroundStyle(.white.opacity(0.76))
                    .lineLimit(1)

                GeometryReader { barGeo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.16))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [ArcadeTheme.sky, ArcadeTheme.gold],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(8, barGeo.size.width * CGFloat(viewModel.boostChargeFraction)))
                    }
                }
                .frame(height: 10)

                Text(viewModel.canBumpBoost ? "Ram Boost Ready!" : "Recharging boost...")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(viewModel.canBumpBoost ? ArcadeTheme.gold : .white.opacity(0.6))
                    .lineLimit(1)
            }

            Button {
                viewModel.requestBumpBoost()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "bolt.fill")
                    Text("BOOST")
                }
                .font(.system(size: 16, weight: .black, design: .rounded))
                .foregroundStyle(viewModel.canBumpBoost ? .black : .white.opacity(0.5))
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .background(
                    viewModel.canBumpBoost
                        ? AnyShapeStyle(LinearGradient(colors: [Color.white, ArcadeTheme.gold], startPoint: .top, endPoint: .bottom))
                        : AnyShapeStyle(Color.white.opacity(0.12)),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            }
            .disabled(!viewModel.canBumpBoost)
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

    // MARK: - 120Hz Mario Party Bumper Balls Canvas Renderer

    private func renderMountain(context: inout GraphicsContext, size: CGSize, now: Double) {
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        let maxR = min(size.width, size.height) * 0.44
        let currentR = maxR * CGFloat(viewModel.engine.currentArenaRadius)
        let simElapsed = viewModel.engine.elapsedSeconds

        // 0. Panoramic Snow-Capped Alpine Peaks + Swirling Cloud Sea below Summit
        drawAlpineCloudsAndPeaks(context: &context, size: size, center: center, currentR: currentR, now: now)

        // 1. Steep icy rocky cliff underside
        let cliffRect = CGRect(x: center.x - currentR - 7, y: center.y - currentR + 14, width: (currentR + 7) * 2, height: (currentR + 7) * 2)
        context.fill(
            Path(ellipseIn: cliffRect),
            with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.24, green: 0.42, blue: 0.66),
                    Color(red: 0.11, green: 0.22, blue: 0.40)
                ]),
                startPoint: CGPoint(x: center.x, y: cliffRect.minY),
                endPoint: CGPoint(x: center.x, y: cliffRect.maxY)
            )
        )

        // 2. Snowy Bumper Plateau
        let plateauRect = CGRect(x: center.x - currentR, y: center.y - currentR, width: currentR * 2, height: currentR * 2)
        context.fill(
            Path(ellipseIn: plateauRect),
            with: .radialGradient(
                Gradient(colors: [
                    Color(red: 0.98, green: 1.00, blue: 1.00),
                    Color(red: 0.84, green: 0.93, blue: 1.00),
                    Color(red: 0.64, green: 0.82, blue: 0.97)
                ]),
                center: CGPoint(x: center.x - currentR * 0.12, y: center.y - currentR * 0.14),
                startRadius: 8,
                endRadius: currentR * 1.05
            )
        )

        // Dynamic Carved Snow Tracks trailing behind rolling bumper balls!
        for track in viewModel.snowTracks {
            let age = now - track.createdAt
            guard age >= 0 && age < 1.6 else { continue }
            let tx = center.x + CGFloat(track.x) * maxR
            let ty = center.y + CGFloat(track.y) * maxR
            let tr = CGFloat(track.radius) * maxR
            let alpha = (1.0 - age / 1.6) * 0.24
            context.fill(
                Path(ellipseIn: CGRect(x: tx - tr, y: ty - tr * 0.72, width: tr * 2, height: tr * 1.44)),
                with: .color(Color(red: 0.46, green: 0.68, blue: 0.90).opacity(alpha))
            )
        }

        // Danger ice rim (flashes cyan-white with cracking shards once plateau begins eroding at 18s!)
        let isEroding = simElapsed > 18.0
        let rimPulse = isEroding ? (0.65 + 0.35 * sin(now * 9.0)) : 1.0
        context.stroke(
            Path(ellipseIn: plateauRect),
            with: .color(isEroding ? Color(red: 0.45, green: 0.92, blue: 1.0).opacity(rimPulse) : Color(red: 0.35, green: 0.72, blue: 1.0)),
            lineWidth: isEroding ? 6 : 5
        )
        if isEroding {
            for shardIdx in 0..<8 {
                let a = Double(shardIdx) * (.pi / 4.0) + now * 0.35
                let drop = (now * 1.8 + Double(shardIdx) * 0.37).truncatingRemainder(dividingBy: 1.0)
                let sx = center.x + CGFloat(cos(a)) * (currentR + CGFloat(drop * 18.0))
                let sy = center.y + CGFloat(sin(a)) * (currentR + CGFloat(drop * 18.0)) + CGFloat(drop * drop * 22.0)
                let sr = CGFloat(6.0 * (1.0 - drop * 0.6))
                context.fill(
                    Path(roundedRect: CGRect(x: sx - sr, y: sy - sr, width: sr * 2, height: sr * 1.5), cornerRadius: 2),
                    with: .color(Color(red: 0.72, green: 0.95, blue: 1.0).opacity((1.0 - drop) * 0.8))
                )
            }
        }

        // Inner safe ring guide
        let safeRect = CGRect(x: center.x - currentR * 0.70, y: center.y - currentR * 0.70, width: currentR * 1.40, height: currentR * 1.40)
        context.stroke(
            Path(ellipseIn: safeRect),
            with: .color(Color(red: 0.45, green: 0.70, blue: 0.92).opacity(0.32)),
            style: StrokeStyle(lineWidth: 2, dash: [6, 6])
        )

        // 3. Characters Riding Glossy Bumper Balls sorted back-to-front by Y!
        let sortedPlayers = viewModel.engine.players.sorted { $0.y < $1.y }
        let charScale = min(0.76, max(0.54, maxR / 215.0))

        for p in sortedPlayers {
            let px = center.x + CGFloat(p.x) * maxR
            let py = center.y + CGFloat(p.y) * maxR
            let fallScale = p.isAlive ? 1.0 : max(0.08, 1.0 - p.fallProgress)
            let fallDropY: CGFloat = p.isAlive ? 0 : CGFloat(p.fallProgress * p.fallProgress * 68.0)
            let fallSpin: Double = p.isAlive ? 0.0 : (p.fallProgress * 12.0)
            let ballR = CGFloat(p.snowballRadius) * maxR * CGFloat(fallScale)
            let boostAge = simElapsed - p.lastThrowAt
            let isBoosting = (boostAge >= 0 && boostAge < 0.28)

            // Speed-boost golden aura ring & trailing snow puff when dashing!
            if p.isAlive && isBoosting {
                let u = boostAge / 0.28
                context.stroke(
                    Path(ellipseIn: CGRect(x: px - ballR * 1.25, y: py - ballR * 1.25, width: ballR * 2.5, height: ballR * 2.5)),
                    with: .color(ArcadeTheme.gold.opacity((1.0 - u) * 0.85)),
                    lineWidth: 3.5
                )
                let speed = max(0.1, hypot(p.vx, p.vy))
                let tailX = px - CGFloat(p.vx / speed) * ballR * 1.2
                let tailY = py - CGFloat(p.vy / speed) * ballR * 1.2
                CharacterSpriteRenderer.drawDustPuff(
                    context: &context,
                    center: CGPoint(x: tailX, y: tailY),
                    radius: ballR * 0.55,
                    color: .white,
                    alpha: (1.0 - u) * 0.72
                )
            }

            // Giant Glossy Character-Striped Bumper Ball underneath the rider!
            drawBumperBall(
                context: &context,
                center: CGPoint(x: px, y: py + fallDropY),
                radius: ballR,
                accentColor: p.character.primaryColor,
                rollAngle: p.rollDistance * 8.5,
                isLocal: p.id == viewModel.localPlayerId
            )

            // Character balancing / scrambling right on top of their rolling bumper ball!
            let speed = hypot(p.vx, p.vy)
            let pose: CharacterAnimPose
            if !p.isAlive || p.stunRemaining > 0.02 {
                pose = .eliminated
            } else if isBoosting {
                pose = .running
            } else if speed > 0.12 {
                pose = .running
            } else {
                pose = .idle
            }

            let riderFootY = py + fallDropY - ballR * 0.52
            CharacterSpriteRenderer.drawFullBody(
                context: &context,
                character: p.character,
                footPoint: CGPoint(x: px, y: riderFootY),
                scale: charScale * CGFloat(fallScale),
                facingRight: cos(p.facingAngle) >= 0,
                pose: pose,
                time: now,
                altitude: p.isAlive ? 0 : CGFloat(p.fallProgress * 22.0),
                spinAngleRadians: fallSpin
            )

            // Crisp pulsing YOU indicator above local rider
            if p.id == viewModel.localPlayerId && p.isAlive {
                let bob = CGFloat(sin(now * 6.0) * 2.5)
                let tag = Text("▼ YOU")
                    .font(.system(size: 10, weight: .black, design: .rounded))
                    .foregroundStyle(Color(red: 0.08, green: 0.16, blue: 0.30))
                context.draw(tag, at: CGPoint(x: px, y: riderFootY - 62 * charScale + bob))
            }
        }

        // 4. Juicy Bumper-Collision Comic Starbursts & Snow Puff Explosions!
        for burst in viewModel.snowBursts {
            let age = now - burst.createdAt
            guard age >= 0 && age < 0.50 else { continue }
            let prog = age / 0.50
            let bx = center.x + CGFloat(burst.x) * maxR
            let by = center.y + CGFloat(burst.y) * maxR
            let br = CGFloat(burst.radius) * maxR

            if prog < 0.45 {
                CharacterSpriteRenderer.drawImpactBurst(
                    context: &context,
                    center: CGPoint(x: bx, y: by),
                    outerRadius: br * CGFloat(0.7 + prog * 1.8),
                    rays: 9,
                    rotation: prog * 3.0,
                    fill: ArcadeTheme.gold,
                    alpha: (1.0 - prog / 0.45) * 0.92
                )
            }

            for k in 0..<6 {
                let a = Double(k) * (.pi / 3.0) + 0.35
                let dist = br * CGFloat(0.35 + prog * 1.65)
                let px = bx + CGFloat(cos(a)) * dist
                let py = by + CGFloat(sin(a)) * dist
                if k % 2 == 0 {
                    CharacterSpriteRenderer.drawCartoonStar(
                        context: &context,
                        center: CGPoint(x: px, y: py),
                        outerRadius: CGFloat(max(3, 8.5 * (1.0 - prog))),
                        rotation: now * 8.0 + Double(k),
                        fill: ArcadeTheme.gold,
                        stroke: .black.opacity(max(0, 1.0 - prog))
                    )
                } else {
                    CharacterSpriteRenderer.drawDustPuff(
                        context: &context,
                        center: CGPoint(x: px, y: py),
                        radius: CGFloat(max(4, Double(br) * 0.36 * (1.0 - prog * 0.5))),
                        color: .white,
                        alpha: max(0, 1.0 - prog)
                    )
                }
            }
        }

        // 5. Floating Mario Party KO! Callouts when rivals get bumped off the cliff!
        for ko in viewModel.koCallouts {
            let age = now - ko.createdAt
            guard age >= 0 && age < 1.05 else { continue }
            let u = age / 1.05
            let kx = max(62, min(size.width - 62, center.x + CGFloat(ko.x) * maxR * 0.85))
            let ky = max(40, min(size.height - 40, center.y + CGFloat(ko.y) * maxR * 0.85)) - CGFloat(u * 38.0)
            let popScale = u < 0.18 ? (0.6 + (u / 0.18) * 0.6) : 1.1
            var koCtx = context
            koCtx.translateBy(x: kx, y: ky)
            koCtx.scaleBy(x: CGFloat(popScale), y: CGFloat(popScale))
            let alpha = max(0, 1.0 - pow(u, 1.8))
            CharacterSpriteRenderer.drawCartoonStar(
                context: &koCtx,
                center: CGPoint(x: 0, y: -16),
                outerRadius: 9,
                rotation: now * 6.0,
                fill: ArcadeTheme.gold,
                stroke: .black
            )
            let lbl = Text(ko.text)
                .font(.system(size: 14, weight: .black, design: .rounded))
                .foregroundStyle(Color.white.opacity(alpha))
            koCtx.draw(lbl, at: .zero)
        }

        // 6. Gentle falling alpine snow ambience
        for i in 0..<18 {
            let fx = CGFloat((Double(i) * 73.1 + now * 16.0 + sin(now * 1.2 + Double(i)) * 12.0).truncatingRemainder(dividingBy: Double(max(1, size.width))))
            let fy = CGFloat((Double(i) * 47.3 + now * 42.0).truncatingRemainder(dividingBy: Double(max(1, size.height))))
            let sz: CGFloat = (i % 3 == 0) ? 5.0 : 3.5
            context.fill(Path(ellipseIn: CGRect(x: fx, y: fy, width: sz, height: sz)), with: .color(.white.opacity(0.48)))
        }

        // 7. Translucent virtual joystick indicator while dragging
        if let origin = dragOrigin, let current = dragCurrent {
            context.stroke(
                Path(ellipseIn: CGRect(x: origin.x - 36, y: origin.y - 36, width: 72, height: 72)),
                with: .color(Color.white.opacity(0.38)),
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
                with: .color(ArcadeTheme.sky.opacity(0.75))
            )
        }
    }

    private func drawAlpineCloudsAndPeaks(context: inout GraphicsContext, size: CGSize, center: CGPoint, currentR: CGFloat, now: Double) {
        let peaks: [(CGFloat, CGFloat, CGFloat)] = [
            (size.width * 0.12, size.height * 0.24, 95),
            (size.width * 0.88, size.height * 0.26, 105),
            (size.width * 0.16, size.height * 0.88, 80),
            (size.width * 0.86, size.height * 0.86, 85)
        ]
        for (px, py, ph) in peaks {
            var tri = Path()
            tri.move(to: CGPoint(x: px, y: py - ph * 0.65))
            tri.addLine(to: CGPoint(x: px + ph * 0.60, y: py + ph * 0.35))
            tri.addLine(to: CGPoint(x: px - ph * 0.60, y: py + ph * 0.35))
            tri.closeSubpath()
            context.fill(tri, with: .color(Color(red: 0.24, green: 0.42, blue: 0.64).opacity(0.35)))
        }

        for i in 0..<8 {
            let a = Double(i) * (.pi / 4.0) + now * 0.14
            let orbitR = currentR + 34.0
            let cx = center.x + CGFloat(cos(a)) * orbitR
            let cy = center.y + CGFloat(sin(a)) * orbitR + 10
            CharacterSpriteRenderer.drawDustPuff(
                context: &context,
                center: CGPoint(x: cx, y: cy),
                radius: 26,
                color: Color(red: 0.86, green: 0.94, blue: 1.0),
                alpha: 0.26
            )
        }
    }

    private func drawBumperBall(
        context: inout GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        accentColor: Color,
        rollAngle: Double,
        isLocal: Bool
    ) {
        // Ground shadow
        let shadowRect = CGRect(x: center.x - radius * 0.95, y: center.y + radius * 0.36, width: radius * 1.9, height: radius * 0.72)
        context.fill(Path(ellipseIn: shadowRect), with: .color(Color(red: 0.16, green: 0.34, blue: 0.56).opacity(0.38)))

        let ballRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)

        // Glossy snowy bumper sphere
        context.fill(
            Path(ellipseIn: ballRect),
            with: .radialGradient(
                Gradient(colors: [
                    .white,
                    Color(red: 0.88, green: 0.96, blue: 1.0),
                    accentColor.opacity(0.58)
                ]),
                center: CGPoint(x: center.x - radius * 0.30, y: center.y - radius * 0.30),
                startRadius: 2,
                endRadius: radius * 1.15
            )
        )

        // Character-colored bouncy equatorial bumper band + rotating tumbling dots
        let bandRect = CGRect(x: center.x - radius * 0.92, y: center.y - radius * 0.28, width: radius * 1.84, height: radius * 0.56)
        context.stroke(Path(ellipseIn: bandRect), with: .color(accentColor.opacity(0.85)), lineWidth: max(3.0, radius * 0.16))

        for k in 0..<3 {
            let a = rollAngle + Double(k) * 2.1
            let sx = center.x + CGFloat(cos(a)) * radius * 0.52
            let sy = center.y + CGFloat(sin(a)) * radius * 0.44
            let sr = max(2.2, radius * 0.16)
            context.fill(
                Path(ellipseIn: CGRect(x: sx - sr, y: sy - sr, width: sr * 2, height: sr * 1.6)),
                with: .color(accentColor.opacity(0.55))
            )
        }

        // Crisp specular shine spot
        let shineRect = CGRect(x: center.x - radius * 0.56, y: center.y - radius * 0.62, width: radius * 0.46, height: radius * 0.30)
        context.fill(Path(ellipseIn: shineRect), with: .color(Color.white.opacity(0.75)))

        // Outer rubber-bumper rim
        context.stroke(
            Path(ellipseIn: ballRect),
            with: .color(isLocal ? ArcadeTheme.gold : accentColor),
            lineWidth: isLocal ? 3.2 : 2.4
        )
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
