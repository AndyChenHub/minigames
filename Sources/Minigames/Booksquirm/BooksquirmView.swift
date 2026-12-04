import SwiftUI

/// Mario Party Booksquirm screen:
/// Sprint across an enchanted open storybook into the punched-out holes before the giant page slams flat!
public struct BooksquirmView: View {
    @ObservedObject var viewModel: BooksquirmViewModel
    let onExit: () -> Void

    @State private var showExitConfirm = false
    @State private var dragOrigin: CGPoint? = nil
    @State private var dragCurrent: CGPoint? = nil
    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    public init(viewModel: BooksquirmViewModel, onExit: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onExit = onExit
    }

    public var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.22, green: 0.13, blue: 0.08),
                    Color(red: 0.14, green: 0.08, blue: 0.05),
                    Color(red: 0.09, green: 0.05, blue: 0.03)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            if case .finished = viewModel.phase {
                PartyResultsView(
                    gameTitle: "Booksquirm",
                    metricLabel: "PAGES",
                    accentColor: ArcadeTheme.gold,
                    standings: viewModel.standings,
                    localPlayerId: viewModel.localPlayerId,
                    canRestart: viewModel.canRestart,
                    bestRecordText: viewModel.soloBestPages > 0 ? "BEST RECORD: \(viewModel.soloBestPages) PAGES" : nil,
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
                    storybookArena
                    bottomStatusDock
                }
            }

            if let msg = viewModel.disconnectBanner {
                disconnectOverlay(message: msg)
            }
        }
        .statusBarHidden(true)
        .confirmationDialog("Leave Booksquirm?", isPresented: $showExitConfirm, titleVisibility: .visible) {
            Button("Leave Game", role: .destructive) {
                viewModel.leaveMatch()
                onExit()
            }
            Button("Keep Turning", role: .cancel) {}
        }
    }

    // MARK: - Safe-Area Top HUD

    private var topHUDHeader: some View {
        HStack(spacing: 10) {
            Button {
                showExitConfirm = true
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .black))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.black.opacity(0.45), in: Circle())
            }
            .accessibilityIdentifier("booksquirm.exitButton")
            .layoutPriority(2)

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                Image(systemName: "book.pages.fill")
                    .foregroundStyle(ArcadeTheme.gold)
                Text("PAGE \(viewModel.engine.currentPage.pageNumber)")
                    .font(.system(size: 15, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.black.opacity(0.48), in: Capsule())
            .overlay(Capsule().stroke(ArcadeTheme.gold.opacity(0.55), lineWidth: 1.5))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("booksquirm.pageBadge")
            .layoutPriority(1)

            Spacer(minLength: 4)

            let aliveCount = viewModel.engine.players.filter(\.isAlive).count
            HStack(spacing: 5) {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(ArcadeTheme.mint)
                Text("\(aliveCount)/\(viewModel.engine.players.count) SAFE")
                    .font(.system(size: 13, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(Color.black.opacity(0.48), in: Capsule())
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("booksquirm.aliveBadge")
            .layoutPriority(2)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background {
            Color.black.opacity(0.26)
                .ignoresSafeArea(edges: .top)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - 120Hz Storybook Arena + Drag-Anywhere Thumbstick

    private var storybookArena: some View {
        GeometryReader { geo in
            ZStack {
                TimelineView(.animation(minimumInterval: nil, paused: isUITestQuiesce)) { _ in
                    let now = MonotonicClock.nowSeconds()
                    Canvas { context, size in
                        renderStorybook(context: &context, size: size, now: now)
                    }
                    .modifier(BookSlamShakeEffect(animatableData: CGFloat(viewModel.shakeTrigger)))
                    .animation(.easeOut(duration: 0.28), value: viewModel.shakeTrigger)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Booksquirm Storybook Arena")
                .accessibilityIdentifier("booksquirm.arenaCanvas")

                // Drag-anywhere virtual thumbstick for zero-latency movement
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
                                let maxDrag: CGFloat = 50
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
                        Text("BOOKSQUIRM")
                            .font(.system(size: 14, weight: .black, design: .rounded))
                            .tracking(2)
                            .foregroundStyle(ArcadeTheme.gold)
                        Text("FIND THE CUT-OUTS!")
                            .font(.system(size: 26, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 26)
                    .padding(.vertical, 20)
                    .background(.ultraThinMaterial.opacity(0.92), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22).stroke(ArcadeTheme.gold.opacity(0.65), lineWidth: 2))
                    .allowsHitTesting(false)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    // MARK: - Dedicated Non-Overlapping Bottom Status & Flip Meter Dock

    private var bottomStatusDock: some View {
        let isSafe = viewModel.isLocalPlayerSafeRightNow
        let isAlive = viewModel.localPlayer?.isAlive ?? false
        let statusTitle: String = {
            if !isAlive { return "SQUISHED! WATCHING REMAINING PLAYERS..." }
            return isSafe ? "SAFE INSIDE CUT-OUT!" : "DRAG TO SPRINT INTO A CUT-OUT!"
        }()
        let accent: Color = !isAlive ? ArcadeTheme.coral : (isSafe ? ArcadeTheme.mint : ArcadeTheme.gold)

        return VStack(spacing: 8) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: isSafe ? "checkmark.circle.fill" : "figure.run")
                        .font(.system(size: 14, weight: .black))
                        .foregroundStyle(accent)
                    Text(statusTitle)
                        .font(.system(size: 12, weight: .black, design: .rounded))
                        .foregroundStyle(accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                Spacer(minLength: 8)

                let cleared = viewModel.localPlayer?.pagesSurvived ?? 0
                Text("CLEARED \(cleared)")
                    .font(.system(size: 12, weight: .black, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                    .fixedSize()
            }

            // Falling Page Countdown Meter
            GeometryReader { barGeo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.14))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [ArcadeTheme.gold, ArcadeTheme.coral],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(8, barGeo.size.width * CGFloat(viewModel.pageFlipProgress)))
                }
            }
            .frame(height: 9)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background {
            Color.black.opacity(0.42)
                .ignoresSafeArea(edges: .bottom)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("booksquirm.statusDock")
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - 120Hz Storybook & 3D Falling Cut-Out Page Renderer

    private func renderStorybook(context: inout GraphicsContext, size: CGSize, now: Double) {
        let padX: CGFloat = 14
        let padY: CGFloat = 14
        let availW = max(120, size.width - padX * 2)
        let availH = max(160, size.height - padY * 2)

        // Maintain crisp storybook page proportions with visible leather spine on left
        let spineWidth: CGFloat = min(28, availW * 0.08)
        let pageW = min(availW - spineWidth - 10, availH * 0.84)
        let pageH = min(availH - 12, pageW / 0.78)
        let totalBookW = spineWidth + pageW
        let bookOriginX = (size.width - totalBookW) * 0.5
        let bookOriginY = (size.height - pageH) * 0.5

        let spineRect = CGRect(x: bookOriginX, y: bookOriginY, width: spineWidth, height: pageH)
        let pageRect = CGRect(x: bookOriginX + spineWidth, y: bookOriginY, width: pageW, height: pageH)

        // 1. Thick gilded leather book cover lip & shadow
        let coverRect = CGRect(
            x: bookOriginX - 10,
            y: bookOriginY - 8,
            width: totalBookW + 20,
            height: pageH + 18
        )
        context.fill(
            Path(roundedRect: coverRect.offsetBy(dx: 0, dy: 8), cornerRadius: 16),
            with: .color(Color.black.opacity(0.48))
        )
        context.fill(
            Path(roundedRect: coverRect, cornerRadius: 14),
            with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.48, green: 0.12, blue: 0.14),
                    Color(red: 0.30, green: 0.07, blue: 0.09)
                ]),
                startPoint: CGPoint(x: coverRect.minX, y: coverRect.minY),
                endPoint: CGPoint(x: coverRect.maxX, y: coverRect.maxY)
            )
        )
        context.stroke(
            Path(roundedRect: coverRect, cornerRadius: 14),
            with: .color(ArcadeTheme.gold.opacity(0.75)),
            lineWidth: 2.5
        )

        // 2. Stacked page thickness edges on right & bottom
        let stackRect = pageRect.offsetBy(dx: 5, dy: 5)
        context.fill(
            Path(roundedRect: stackRect, cornerRadius: 8),
            with: .color(Color(red: 0.84, green: 0.77, blue: 0.64))
        )

        // 3. Playable Cream Parchment Right Page
        context.fill(
            Path(roundedRect: pageRect, cornerRadius: 8),
            with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.99, green: 0.96, blue: 0.88),
                    Color(red: 0.95, green: 0.90, blue: 0.78)
                ]),
                startPoint: CGPoint(x: pageRect.minX, y: pageRect.minY),
                endPoint: CGPoint(x: pageRect.maxX, y: pageRect.maxY)
            )
        )
        // Subtle ruled story lines & decorative frame
        let innerFrame = pageRect.insetBy(dx: 10, dy: 10)
        context.stroke(
            Path(roundedRect: innerFrame, cornerRadius: 5),
            with: .color(Color(red: 0.75, green: 0.64, blue: 0.46).opacity(0.45)),
            lineWidth: 1.5
        )
        for lineIdx in 1...10 {
            let ly = innerFrame.minY + innerFrame.height * CGFloat(lineIdx) / 11.0
            var line = Path()
            line.move(to: CGPoint(x: innerFrame.minX + 10, y: ly))
            line.addLine(to: CGPoint(x: innerFrame.maxX - 10, y: ly))
            context.stroke(line, with: .color(Color(red: 0.72, green: 0.63, blue: 0.48).opacity(0.22)), lineWidth: 1)
        }

        // Left Spine Gutter
        context.fill(
            Path(roundedRect: spineRect, cornerRadius: 4),
            with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.34, green: 0.25, blue: 0.18),
                    Color(red: 0.62, green: 0.54, blue: 0.42),
                    Color(red: 0.24, green: 0.17, blue: 0.12)
                ]),
                startPoint: CGPoint(x: spineRect.minX, y: spineRect.midY),
                endPoint: CGPoint(x: spineRect.maxX, y: spineRect.midY)
            )
        )

        // 4. Cut-Out Landing Target Guides projected on the parchment page!
        let localSafe = viewModel.isLocalPlayerSafeRightNow
        let pulse = 0.65 + 0.35 * sin(now * 8.0)

        for hole in viewModel.engine.currentPage.holes {
            let hx = pageRect.minX + CGFloat(hole.x) * pageRect.width
            let hy = pageRect.minY + CGFloat(hole.y) * pageRect.height
            let hr = CGFloat(hole.radius) * min(pageRect.width, pageRect.height)

            let holePath = cutoutShapePath(shape: hole.shape, center: CGPoint(x: hx, y: hy), radius: hr)
            context.fill(
                holePath,
                with: .color((localSafe ? ArcadeTheme.mint : ArcadeTheme.gold).opacity(0.18))
            )
            context.stroke(
                holePath,
                with: .color((localSafe ? ArcadeTheme.mint : Color(red: 0.88, green: 0.48, blue: 0.10)).opacity(pulse)),
                style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [7, 5])
            )
        }

        // 5. Animated Characters running on the page (sorted back-to-front by Y)
        let sortedPlayers = viewModel.engine.players.sorted { $0.y < $1.y }
        let charScale = min(0.72, max(0.50, min(pageRect.width, pageRect.height) / 420.0))

        for p in sortedPlayers {
            let px = pageRect.minX + CGFloat(p.x) * pageRect.width
            let py = pageRect.minY + CGFloat(p.y) * pageRect.height
            let speed = hypot(p.vx, p.vy)
            let pose: CharacterAnimPose = p.isSquished ? .squished : (speed > 0.06 ? .running : .idle)

            CharacterSpriteRenderer.drawFullBody(
                context: &context,
                character: p.character,
                footPoint: CGPoint(x: px, y: py + 12 * charScale),
                scale: charScale,
                facingRight: p.facingRight,
                pose: pose,
                time: now
            )

            if p.id == viewModel.localPlayerId && p.isAlive {
                let tag = Text("YOU")
                    .font(.system(size: 10, weight: .black, design: .rounded))
                    .foregroundStyle(Color(red: 0.16, green: 0.10, blue: 0.05))
                context.draw(tag, at: CGPoint(x: px, y: py - 56 * charScale))
            }
        }

        // 6. Dramatic 3D-Projected Falling Page with genuine punched-out transparent cut-outs!
        let flipProg = viewModel.pageFlipProgress
        // Accelerated heavy-paper fall curve (lifts smoothly, slams rapidly!)
        let sweep = flipProg < 1.0 ? (0.12 + 0.88 * pow(flipProg, 1.85)) : 1.0
        let fallingW = pageRect.width * CGFloat(sweep)
        let liftOffsetY = CGFloat(sin(flipProg * .pi)) * 18.0
        let fallingRect = CGRect(
            x: pageRect.minX,
            y: pageRect.minY - liftOffsetY * 0.35,
            width: max(8, fallingW),
            height: pageRect.height + liftOffsetY * 0.15
        )

        // Soft moving drop shadow cast by descending page
        if flipProg < 0.99 {
            let shadowStrip = CGRect(
                x: fallingRect.maxX - 4,
                y: pageRect.minY,
                width: min(28, pageRect.maxX - fallingRect.maxX + 12),
                height: pageRect.height
            )
            context.fill(
                Path(shadowStrip),
                with: .linearGradient(
                    Gradient(colors: [Color.black.opacity(0.32 * (1.0 - flipProg * 0.4)), .clear]),
                    startPoint: CGPoint(x: shadowStrip.minX, y: shadowStrip.midY),
                    endPoint: CGPoint(x: shadowStrip.maxX, y: shadowStrip.midY)
                )
            )
        }

        // Draw falling page on an isolated layer so `.destinationOut` punches crystal-clear holes right through it!
        context.drawLayer { layerCtx in
            let pageAlpha: Double = flipProg < 0.98 ? 0.88 : 0.95
            layerCtx.fill(
                Path(roundedRect: fallingRect, cornerRadius: 8),
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.96, green: 0.89, blue: 0.72).opacity(pageAlpha),
                        Color(red: 0.91, green: 0.82, blue: 0.62).opacity(pageAlpha)
                    ]),
                    startPoint: CGPoint(x: fallingRect.minX, y: fallingRect.minY),
                    endPoint: CGPoint(x: fallingRect.maxX, y: fallingRect.maxY)
                )
            )
            layerCtx.stroke(
                Path(roundedRect: fallingRect, cornerRadius: 8),
                with: .color(Color(red: 0.65, green: 0.48, blue: 0.24)),
                lineWidth: 2.5
            )

            // Punch out each shaped hole compressed horizontally by `sweep` so holes align 1:1 on slam!
            layerCtx.blendMode = .destinationOut
            for hole in viewModel.engine.currentPage.holes {
                let hx = fallingRect.minX + CGFloat(hole.x) * fallingRect.width
                let hy = fallingRect.minY + CGFloat(hole.y) * fallingRect.height
                let hrX = CGFloat(hole.radius) * min(pageRect.width, pageRect.height) * CGFloat(sweep)
                let hrY = CGFloat(hole.radius) * min(pageRect.width, pageRect.height)
                let punched = cutoutShapePath(
                    shape: hole.shape,
                    center: CGPoint(x: hx, y: hy),
                    radiusX: max(4, hrX),
                    radiusY: hrY
                )
                layerCtx.fill(punched, with: .color(.black))
            }
        }

        // Crisp cut-out paper rim borders on the falling sheet
        for hole in viewModel.engine.currentPage.holes {
            let hx = fallingRect.minX + CGFloat(hole.x) * fallingRect.width
            let hy = fallingRect.minY + CGFloat(hole.y) * fallingRect.height
            let hrX = CGFloat(hole.radius) * min(pageRect.width, pageRect.height) * CGFloat(sweep)
            let hrY = CGFloat(hole.radius) * min(pageRect.width, pageRect.height)
            let rim = cutoutShapePath(
                shape: hole.shape,
                center: CGPoint(x: hx, y: hy),
                radiusX: max(4, hrX),
                radiusY: hrY
            )
            context.stroke(rim, with: .color(Color(red: 0.45, green: 0.30, blue: 0.14).opacity(0.85)), lineWidth: 2.5)
        }

        // Brief warm impact flash on slam
        if viewModel.slamFlashOpacity > 0.01 {
            context.fill(
                Path(roundedRect: pageRect, cornerRadius: 8),
                with: .color(Color.white.opacity(viewModel.slamFlashOpacity * 0.45))
            )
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
                Path(ellipseIn: CGRect(x: knobX - 15, y: knobY - 15, width: 30, height: 30)),
                with: .color(ArcadeTheme.gold.opacity(0.75))
            )
        }
    }

    private func cutoutShapePath(shape: BookCutoutShape, center: CGPoint, radius: CGFloat) -> Path {
        cutoutShapePath(shape: shape, center: center, radiusX: radius, radiusY: radius)
    }

    private func cutoutShapePath(shape: BookCutoutShape, center: CGPoint, radiusX: CGFloat, radiusY: CGFloat) -> Path {
        switch shape {
        case .circle:
            return Path(ellipseIn: CGRect(x: center.x - radiusX, y: center.y - radiusY, width: radiusX * 2, height: radiusY * 2))
        case .roundedSquare:
            let rect = CGRect(x: center.x - radiusX, y: center.y - radiusY, width: radiusX * 2, height: radiusY * 2)
            return Path(roundedRect: rect, cornerRadius: min(radiusX, radiusY) * 0.35)
        case .star:
            var path = Path()
            let points = 5
            for i in 0..<(points * 2) {
                let angle = Double(i) * .pi / Double(points) - .pi / 2.0
                let factor: CGFloat = (i % 2 == 0) ? 1.12 : 0.68
                let pt = CGPoint(
                    x: center.x + CGFloat(cos(angle)) * radiusX * factor,
                    y: center.y + CGFloat(sin(angle)) * radiusY * factor
                )
                if i == 0 {
                    path.move(to: pt)
                } else {
                    path.addLine(to: pt)
                }
            }
            path.closeSubpath()
            return path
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
            .background(Color(red: 0.16, green: 0.11, blue: 0.08), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }
}

private struct BookSlamShakeEffect: GeometryEffect {
    var amount: CGFloat = 10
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
