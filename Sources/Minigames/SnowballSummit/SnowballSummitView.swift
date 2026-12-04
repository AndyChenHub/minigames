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

    // MARK: - 120Hz Mario Party 3 Mountain Canvas Renderer

    private func renderMountain(context: inout GraphicsContext, size: CGSize, now: Double) {
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        let maxR = min(size.width, size.height) * 0.44
        let currentR = maxR * CGFloat(viewModel.engine.currentArenaRadius)
        let simElapsed = viewModel.engine.elapsedSeconds

        // 0. Panoramic Snow-Capped Alpine Mountain Backdrop + Swirling Cloud Sea below the Summit!
        drawAlpineCloudsAndPeaks(context: &context, size: size, center: center, currentR: currentR, now: now)

        // 1. Steep icy rocky cliff underside & frost rim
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

        // 2. Snowy Summit Plateau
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

        // Dynamic Carved Snow Tracks trailing behind moving characters!
        for track in viewModel.snowTracks {
            let age = now - track.createdAt
            guard age >= 0 && age < 1.6 else { continue }
            let tx = center.x + CGFloat(track.x) * maxR
            let ty = center.y + CGFloat(track.y) * maxR
            let tr = CGFloat(track.radius) * maxR
            let alpha = (1.0 - age / 1.6) * 0.26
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
        let safeRect = CGRect(x: center.x - currentR * 0.72, y: center.y - currentR * 0.72, width: currentR * 1.44, height: currentR * 1.44)
        context.stroke(
            Path(ellipseIn: safeRect),
            with: .color(Color(red: 0.45, green: 0.70, blue: 0.92).opacity(0.32)),
            style: StrokeStyle(lineWidth: 2, dash: [6, 6])
        )

        // 3. Animated Aiming Trajectory Chevron Dots for local player
        if let me = viewModel.localPlayer, me.isAlive {
            let pPt = CGPoint(x: center.x + CGFloat(me.x) * maxR, y: center.y + CGFloat(me.y) * maxR)
            let march = (now * 2.2).truncatingRemainder(dividingBy: 1.0)
            for dotIdx in 1...5 {
                let u = (Double(dotIdx) - 0.5 + march) / 5.5
                let dx = pPt.x + CGFloat(cos(me.facingAngle) * u) * maxR * 0.58
                let dy = pPt.y + CGFloat(sin(me.facingAngle) * u) * maxR * 0.58
                let dr = CGFloat(4.5 - u * 1.8)
                context.fill(
                    Path(ellipseIn: CGRect(x: dx - dr, y: dy - dr, width: dr * 2, height: dr * 2)),
                    with: .color(me.character.primaryColor.opacity(max(0.15, 0.75 - u * 0.45)))
                )
            }
        }

        // 4. Characters sorted back-to-front by Y + their tumbling packed snowballs!
        let sortedPlayers = viewModel.engine.players.sorted { $0.y < $1.y }
        let charScale = min(0.80, max(0.58, maxR / 205.0))

        for p in sortedPlayers {
            let px = center.x + CGFloat(p.x) * maxR
            let py = center.y + CGFloat(p.y) * maxR
            let fallScale = p.isAlive ? 1.0 : max(0.08, 1.0 - p.fallProgress)
            let fallDropY: CGFloat = p.isAlive ? 0 : CGFloat(p.fallProgress * p.fallProgress * 65.0)
            let fallSpin: Double = p.isAlive ? 0.0 : (p.fallProgress * 12.0)

            // Held tumbling snowball right in front of the player
            if p.isAlive {
                let sbR = CGFloat(p.snowballRadius) * maxR
                let sbX = px + CGFloat(cos(p.facingAngle)) * (sbR + 12 * charScale)
                let sbY = py - 8 * charScale + CGFloat(sin(p.facingAngle)) * (sbR + 10 * charScale)
                drawSnowball(
                    context: &context,
                    center: CGPoint(x: sbX, y: sbY),
                    radius: sbR,
                    rollAngle: p.rollDistance * 7.5
                )
            }

            let speed = hypot(p.vx, p.vy)
            let throwAge = simElapsed - p.lastThrowAt
            let isThrowing = throwAge >= 0 && throwAge < 0.22
            let pose: CharacterAnimPose
            if !p.isAlive || p.stunRemaining > 0.02 {
                pose = .eliminated
            } else if isThrowing {
                pose = .throwing
            } else if speed > 0.10 {
                pose = .pushing
            } else {
                pose = .idle
            }

            CharacterSpriteRenderer.drawFullBody(
                context: &context,
                character: p.character,
                footPoint: CGPoint(x: px, y: py + 12 * charScale + fallDropY),
                scale: charScale * CGFloat(fallScale),
                facingRight: cos(p.facingAngle) >= 0,
                pose: pose,
                time: now,
                altitude: p.isAlive ? 0 : CGFloat(p.fallProgress * 22.0),
                actionProgress: isThrowing ? (throwAge / 0.22) : 0.0,
                spinAngleRadians: fallSpin
            )

            // Crisp pulsing YOU indicator above local character
            if p.id == viewModel.localPlayerId && p.isAlive {
                let bob = CGFloat(sin(now * 6.0) * 2.5)
                let tag = Text("▼ YOU")
                    .font(.system(size: 10, weight: .black, design: .rounded))
                    .foregroundStyle(Color(red: 0.08, green: 0.16, blue: 0.30))
                context.draw(tag, at: CGPoint(x: px, y: py - 60 * charScale + bob))
            }
        }

        // 5. Launched Giant Tumbling Snowball Projectiles with Speed Frost Trails!
        for proj in viewModel.engine.projectiles {
            let sx = center.x + CGFloat(proj.x) * maxR
            let sy = center.y + CGFloat(proj.y) * maxR
            let r = CGFloat(proj.radius) * maxR
            let pSpeed = max(0.1, hypot(proj.vx, proj.vy))
            let tailX = sx - CGFloat(proj.vx / pSpeed) * r * 1.25
            let tailY = sy - CGFloat(proj.vy / pSpeed) * r * 1.25
            CharacterSpriteRenderer.drawDustPuff(
                context: &context,
                center: CGPoint(x: tailX, y: tailY),
                radius: r * 0.72,
                color: Color(red: 0.86, green: 0.96, blue: 1.0),
                alpha: 0.55
            )
            drawSnowball(
                context: &context,
                center: CGPoint(x: sx, y: sy),
                radius: r,
                rollAngle: proj.rollDistance * 10.0
            )
        }

        // 6. Mario Party Impact Snow Puff Explosions + Comic Starbursts!
        for burst in viewModel.snowBursts {
            let age = now - burst.createdAt
            guard age >= 0 && age < 0.52 else { continue }
            let prog = age / 0.52
            let bx = center.x + CGFloat(burst.x) * maxR
            let by = center.y + CGFloat(burst.y) * maxR
            let br = CGFloat(burst.radius) * maxR

            if prog < 0.45 {
                CharacterSpriteRenderer.drawImpactBurst(
                    context: &context,
                    center: CGPoint(x: bx, y: by),
                    outerRadius: br * CGFloat(0.9 + prog * 2.2),
                    rays: 8,
                    rotation: prog * 2.4,
                    fill: Color(red: 0.78, green: 0.95, blue: 1.0),
                    alpha: (1.0 - prog / 0.45) * 0.90
                )
            }

            // Scattering cartoon snowballs / puffs radiating outward!
            for k in 0..<6 {
                let a = Double(k) * (.pi / 3.0) + 0.4
                let dist = br * CGFloat(0.4 + prog * 1.9)
                let px = bx + CGFloat(cos(a)) * dist
                let py = by + CGFloat(sin(a)) * dist
                CharacterSpriteRenderer.drawDustPuff(
                    context: &context,
                    center: CGPoint(x: px, y: py),
                    radius: CGFloat(max(4, Double(br) * 0.45 * (1.0 - prog * 0.5))),
                    color: .white,
                    alpha: max(0, 1.0 - prog)
                )
            }
        }

        // 7. Floating Mario Party KO! Callouts when rivals tumble off the cliff!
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

        // 8. Gentle falling alpine snow ambience
        for i in 0..<20 {
            let fx = CGFloat((Double(i) * 73.1 + now * 16.0 + sin(now * 1.2 + Double(i)) * 12.0).truncatingRemainder(dividingBy: Double(max(1, size.width))))
            let fy = CGFloat((Double(i) * 47.3 + now * 42.0).truncatingRemainder(dividingBy: Double(max(1, size.height))))
            let sz: CGFloat = (i % 3 == 0) ? 5.0 : 3.5
            context.fill(Path(ellipseIn: CGRect(x: fx, y: fy, width: sz, height: sz)), with: .color(.white.opacity(0.50)))
        }

        // 9. Translucent virtual joystick indicator while dragging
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
                with: .color(ArcadeTheme.sky.opacity(0.72))
            )
        }
    }

    private func drawAlpineCloudsAndPeaks(context: inout GraphicsContext, size: CGSize, center: CGPoint, currentR: CGFloat, now: Double) {
        // Distant icy alpine peaks along upper corners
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

        // Drifting puffy cloud ring swirling slowly below the summit cliff!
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

    private func drawSnowball(context: inout GraphicsContext, center: CGPoint, radius: CGFloat, rollAngle: Double) {
        let shadowRect = CGRect(x: center.x - radius, y: center.y - radius * 0.38 + radius * 0.56, width: radius * 2, height: radius * 0.84)
        context.fill(Path(ellipseIn: shadowRect), with: .color(Color(red: 0.25, green: 0.45, blue: 0.68).opacity(0.34)))

        let ballRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        context.fill(
            Path(ellipseIn: ballRect),
            with: .radialGradient(
                Gradient(colors: [.white, Color(red: 0.86, green: 0.95, blue: 1.0), Color(red: 0.56, green: 0.78, blue: 0.96)]),
                center: CGPoint(x: center.x - radius * 0.28, y: center.y - radius * 0.28),
                startRadius: 1,
                endRadius: radius * 1.15
            )
        )

        // Rotating snow clump texture spots so snowballs visibly tumble as they roll!
        for k in 0..<3 {
            let a = rollAngle + Double(k) * 2.1
            let sx = center.x + CGFloat(cos(a)) * radius * 0.44
            let sy = center.y + CGFloat(sin(a)) * radius * 0.44
            let sr = max(2.0, radius * 0.19)
            context.fill(
                Path(ellipseIn: CGRect(x: sx - sr, y: sy - sr, width: sr * 2, height: sr * 1.5)),
                with: .color(Color(red: 0.72, green: 0.86, blue: 0.98).opacity(0.55))
            )
        }

        context.stroke(Path(ellipseIn: ballRect), with: .color(Color(red: 0.22, green: 0.46, blue: 0.74)), lineWidth: 2.1)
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
