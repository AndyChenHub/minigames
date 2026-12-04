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

    // MARK: - 120Hz Mario Party 4 Storybook & Curved 3D Falling Cut-Out Page Renderer

    private func renderStorybook(context: inout GraphicsContext, size: CGSize, now: Double) {
        let padX: CGFloat = 14
        let padY: CGFloat = 14
        let availW = max(120, size.width - padX * 2)
        let availH = max(160, size.height - padY * 2)

        let spineWidth: CGFloat = min(28, availW * 0.08)
        let pageW = min(availW - spineWidth - 10, availH * 0.84)
        let pageH = min(availH - 12, pageW / 0.78)
        let totalBookW = spineWidth + pageW
        let bookOriginX = (size.width - totalBookW) * 0.5
        let bookOriginY = (size.height - pageH) * 0.5

        // Subtle elastic table impact bounce right when the giant page slams flat!
        let slamAge = now - viewModel.lastSlamAtMonotonic
        let isFreshSlam = (slamAge >= 0 && slamAge < 0.52 && viewModel.lastSlamAtMonotonic > 0)
        let slamRecoil: CGFloat = (slamAge >= 0 && slamAge < 0.16 && viewModel.lastSlamAtMonotonic > 0)
            ? CGFloat(sin((slamAge / 0.16) * .pi) * 0.018)
            : 0.0

        var bookCtx = context
        if slamRecoil > 0.0001 {
            bookCtx.translateBy(x: size.width * 0.5, y: size.height * 0.5)
            bookCtx.scaleBy(x: 1.0 + slamRecoil, y: 1.0 - slamRecoil * 0.85)
            bookCtx.translateBy(x: -size.width * 0.5, y: -size.height * 0.5)
        }

        let spineRect = CGRect(x: bookOriginX, y: bookOriginY, width: spineWidth, height: pageH)
        let pageRect = CGRect(x: bookOriginX + spineWidth, y: bookOriginY, width: pageW, height: pageH)

        // 0. Gold Silk Bookmark Ribbon peeking out from the bottom spine!
        var ribbon = Path()
        let rx = spineRect.midX
        let ry = pageRect.maxY + 4
        ribbon.move(to: CGPoint(x: rx - 7, y: ry - 6))
        ribbon.addLine(to: CGPoint(x: rx + 7, y: ry - 6))
        ribbon.addLine(to: CGPoint(x: rx + 8, y: ry + 20))
        ribbon.addLine(to: CGPoint(x: rx, y: ry + 13))
        ribbon.addLine(to: CGPoint(x: rx - 8, y: ry + 20))
        ribbon.closeSubpath()
        bookCtx.fill(ribbon, with: .color(Color(red: 0.90, green: 0.22, blue: 0.22)))
        bookCtx.stroke(ribbon, with: .color(ArcadeTheme.gold.opacity(0.8)), lineWidth: 1.5)

        // 1. Thick gilded leather book cover lip & shadow
        let coverRect = CGRect(
            x: bookOriginX - 10,
            y: bookOriginY - 8,
            width: totalBookW + 20,
            height: pageH + 18
        )
        bookCtx.fill(
            Path(roundedRect: coverRect.offsetBy(dx: 0, dy: 9), cornerRadius: 16),
            with: .color(Color.black.opacity(0.50))
        )
        bookCtx.fill(
            Path(roundedRect: coverRect, cornerRadius: 14),
            with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.52, green: 0.12, blue: 0.16),
                    Color(red: 0.30, green: 0.06, blue: 0.09)
                ]),
                startPoint: CGPoint(x: coverRect.minX, y: coverRect.minY),
                endPoint: CGPoint(x: coverRect.maxX, y: coverRect.maxY)
            )
        )
        bookCtx.stroke(
            Path(roundedRect: coverRect, cornerRadius: 14),
            with: .color(ArcadeTheme.gold.opacity(0.82)),
            lineWidth: 2.5
        )

        // 2. Stacked page thickness edges on right & bottom
        for layer in [6.0, 3.0] as [CGFloat] {
            bookCtx.fill(
                Path(roundedRect: pageRect.offsetBy(dx: layer, dy: layer), cornerRadius: 8),
                with: .color(Color(red: 0.86 - Double(layer) * 0.015, green: 0.79 - Double(layer) * 0.015, blue: 0.65 - Double(layer) * 0.015))
            )
        }

        // 3. Playable Cream Parchment Right Page + Storybook Watercolor Illustrations!
        bookCtx.fill(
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
        drawStorybookPageIllustration(context: &bookCtx, pageRect: pageRect, pageNumber: viewModel.engine.currentPage.pageNumber)

        let innerFrame = pageRect.insetBy(dx: 10, dy: 10)
        bookCtx.stroke(
            Path(roundedRect: innerFrame, cornerRadius: 5),
            with: .color(Color(red: 0.72, green: 0.60, blue: 0.40).opacity(0.45)),
            lineWidth: 1.5
        )

        // Left Spine Gutter with stitched binding crease
        bookCtx.fill(
            Path(roundedRect: spineRect, cornerRadius: 4),
            with: .linearGradient(
                Gradient(colors: [
                    Color(red: 0.34, green: 0.25, blue: 0.18),
                    Color(red: 0.66, green: 0.56, blue: 0.42),
                    Color(red: 0.22, green: 0.16, blue: 0.10)
                ]),
                startPoint: CGPoint(x: spineRect.minX, y: spineRect.midY),
                endPoint: CGPoint(x: spineRect.maxX, y: spineRect.midY)
            )
        )

        // 4. Cut-Out Landing Target Guides projected softly onto the parchment page!
        let localSafe = viewModel.isLocalPlayerSafeRightNow
        let pulse = 0.68 + 0.32 * sin(now * 9.0)

        for hole in viewModel.engine.currentPage.holes {
            let hx = pageRect.minX + CGFloat(hole.x) * pageRect.width
            let hy = pageRect.minY + CGFloat(hole.y) * pageRect.height
            let hr = CGFloat(hole.radius) * min(pageRect.width, pageRect.height)

            let holePath = cutoutShapePath(shape: hole.shape, center: CGPoint(x: hx, y: hy), radius: hr)
            bookCtx.fill(
                holePath,
                with: .color((localSafe ? ArcadeTheme.mint : ArcadeTheme.gold).opacity(0.20))
            )
            bookCtx.stroke(
                holePath,
                with: .color((localSafe ? ArcadeTheme.mint : Color(red: 0.88, green: 0.46, blue: 0.08)).opacity(pulse)),
                style: StrokeStyle(lineWidth: 3.2, lineCap: .round, dash: [7, 5])
            )
        }

        // 4b. Sprinting Cartoon Footstep Dust Puffs behind dashing characters!
        for dust in viewModel.footstepDust {
            let age = now - dust.createdAt
            guard age >= 0 && age < 0.42 else { continue }
            let u = age / 0.42
            let dx = pageRect.minX + CGFloat(dust.x) * pageRect.width
            let dy = pageRect.minY + CGFloat(dust.y) * pageRect.height + 6
            CharacterSpriteRenderer.drawDustPuff(
                context: &bookCtx,
                center: CGPoint(x: dx, y: dy),
                radius: CGFloat(5 + u * 6),
                color: Color(red: 0.90, green: 0.84, blue: 0.72),
                alpha: (1.0 - u) * 0.55
            )
        }

        // 5. Animated Characters running / celebrating / squished on the storybook page!
        let sortedPlayers = viewModel.engine.players.sorted { $0.y < $1.y }
        let charScale = min(0.75, max(0.52, min(pageRect.width, pageRect.height) / 410.0))
        let isSlamHold: Bool = {
            if case .slammed = viewModel.engine.subphase { return true }
            return false
        }()

        for p in sortedPlayers {
            let px = pageRect.minX + CGFloat(p.x) * pageRect.width
            let py = pageRect.minY + CGFloat(p.y) * pageRect.height
            let speed = hypot(p.vx, p.vy)
            let pose: CharacterAnimPose
            if p.isSquished {
                pose = .squished
            } else if isSlamHold && p.isAlive {
                pose = .celebrating
            } else if speed > 0.06 {
                pose = .running
            } else {
                pose = .idle
            }

            CharacterSpriteRenderer.drawFullBody(
                context: &bookCtx,
                character: p.character,
                footPoint: CGPoint(x: px, y: py + 12 * charScale),
                scale: charScale,
                facingRight: p.facingRight,
                pose: pose,
                time: now
            )

            // Joyful Mario Party golden star sparkles above survivors right after slam!
            if isSlamHold && p.isAlive && isFreshSlam {
                let u = min(1.0, slamAge / 0.52)
                CharacterSpriteRenderer.drawCartoonStar(
                    context: &bookCtx,
                    center: CGPoint(x: px + CGFloat(sin(now * 8.0) * 10.0), y: py - 58 * charScale - CGFloat(u * 14.0)),
                    outerRadius: CGFloat(8.5 * (1.0 - u * 0.3)),
                    rotation: now * 6.0,
                    fill: ArcadeTheme.gold,
                    stroke: Color(red: 0.20, green: 0.12, blue: 0.04)
                )
            }

            if p.id == viewModel.localPlayerId && p.isAlive {
                let bob = CGFloat(sin(now * 6.5) * 2.5)
                let tag = Text("▼ YOU")
                    .font(.system(size: 10, weight: .black, design: .rounded))
                    .foregroundStyle(Color(red: 0.18, green: 0.10, blue: 0.04))
                bookCtx.draw(tag, at: CGPoint(x: px, y: py - 58 * charScale + bob))
            }
        }

        // 6. Dramatic Curved 3D-Projected Falling Page with genuine punched-out transparent cut-outs!
        let flipProg = viewModel.pageFlipProgress
        // Heavy storybook page acceleration curve (lifted calmly at start, accelerates rapidly to slam!)
        let sweep = flipProg < 1.0 ? (0.10 + 0.90 * pow(flipProg, 1.95)) : 1.0
        let fallingW = pageRect.width * CGFloat(sweep)
        let archLift = CGFloat(sin(flipProg * .pi)) * 24.0
        let fallingRect = CGRect(
            x: pageRect.minX,
            y: pageRect.minY - archLift * 0.32,
            width: max(8, fallingW),
            height: pageRect.height + archLift * 0.16
        )

        // Realistic deepening shadow sweeping across the characters beneath the falling page!
        if flipProg < 0.99 {
            let shadowStrip = CGRect(
                x: fallingRect.maxX - 4,
                y: pageRect.minY,
                width: min(44, pageRect.maxX - fallingRect.maxX + 18),
                height: pageRect.height
            )
            bookCtx.fill(
                Path(shadowStrip),
                with: .linearGradient(
                    Gradient(colors: [Color.black.opacity(0.36 * (0.55 + flipProg * 0.45)), .clear]),
                    startPoint: CGPoint(x: shadowStrip.minX, y: shadowStrip.midY),
                    endPoint: CGPoint(x: shadowStrip.maxX, y: shadowStrip.midY)
                )
            )
        }

        // Curved page sheet silhouette (subtle wind bow along top & bottom edges while mid-turn!)
        var curvedSheet = Path()
        let bow = archLift * 0.42
        curvedSheet.move(to: CGPoint(x: fallingRect.minX, y: fallingRect.minY))
        curvedSheet.addQuadCurve(
            to: CGPoint(x: fallingRect.maxX, y: fallingRect.minY),
            control: CGPoint(x: fallingRect.midX, y: fallingRect.minY - bow)
        )
        curvedSheet.addLine(to: CGPoint(x: fallingRect.maxX, y: fallingRect.maxY))
        curvedSheet.addQuadCurve(
            to: CGPoint(x: fallingRect.minX, y: fallingRect.maxY),
            control: CGPoint(x: fallingRect.midX, y: fallingRect.maxY + bow * 0.55)
        )
        curvedSheet.closeSubpath()

        // Isolated Canvas layer so `.destinationOut` punches crisp transparent cut-out holes right through the sheet!
        bookCtx.drawLayer { layerCtx in
            let pageAlpha: Double = flipProg < 0.98 ? 0.90 : 0.96
            layerCtx.fill(
                curvedSheet,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.98, green: 0.93, blue: 0.78).opacity(pageAlpha),
                        Color(red: 0.92, green: 0.84, blue: 0.64).opacity(pageAlpha),
                        Color(red: 0.85, green: 0.75, blue: 0.54).opacity(pageAlpha)
                    ]),
                    startPoint: CGPoint(x: fallingRect.minX, y: fallingRect.midY),
                    endPoint: CGPoint(x: fallingRect.maxX, y: fallingRect.midY)
                )
            )
            // Specular paper curl highlight along the curved paper belly while flipping
            if flipProg < 0.95 {
                let sheenRect = CGRect(x: fallingRect.minX + fallingRect.width * 0.62, y: fallingRect.minY, width: fallingRect.width * 0.24, height: fallingRect.height)
                layerCtx.fill(Path(sheenRect), with: .color(Color.white.opacity(0.24 * (1.0 - flipProg))))
            }
            layerCtx.stroke(curvedSheet, with: .color(Color(red: 0.62, green: 0.45, blue: 0.22)), lineWidth: 2.5)

            // Punch out each shaped cut-out hole compressed horizontally by `sweep` so holes align 1:1 on slam!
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

        // Crisp 3D cut-out paper edge rims on the falling page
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
            bookCtx.stroke(rim, with: .color(Color(red: 0.42, green: 0.28, blue: 0.12).opacity(0.88)), lineWidth: 2.6)
        }

        // 7. Page-Slam Shockwave Dust Clouds bursting outward from the outer book corners!
        if isFreshSlam {
            let u = slamAge / 0.52
            let burstPoints: [(CGPoint, CGFloat, CGFloat)] = [
                (CGPoint(x: pageRect.maxX, y: pageRect.minY + 24), 1, -0.5),
                (CGPoint(x: pageRect.maxX, y: pageRect.midY), 1.2, 0),
                (CGPoint(x: pageRect.maxX, y: pageRect.maxY - 24), 1, 0.5),
                (CGPoint(x: pageRect.midX, y: pageRect.maxY), 0, 1.1)
            ]
            for (pt, vx, vy) in burstPoints {
                let cx = pt.x + vx * CGFloat(u * 26.0)
                let cy = pt.y + vy * CGFloat(u * 26.0)
                CharacterSpriteRenderer.drawDustPuff(
                    context: &bookCtx,
                    center: CGPoint(x: cx, y: cy),
                    radius: CGFloat(10 + u * 16),
                    color: Color(red: 0.98, green: 0.94, blue: 0.84),
                    alpha: (1.0 - u) * 0.72
                )
            }
        }

        // Brief warm impact flash on slam
        if viewModel.slamFlashOpacity > 0.01 {
            bookCtx.fill(
                Path(roundedRect: pageRect, cornerRadius: 8),
                with: .color(Color.white.opacity(viewModel.slamFlashOpacity * 0.42))
            )
        }

        // 8. Translucent virtual joystick indicator while dragging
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
                with: .color(ArcadeTheme.gold.opacity(0.78))
            )
        }
    }

    private func drawStorybookPageIllustration(context: inout GraphicsContext, pageRect: CGRect, pageNumber: Int) {
        // Subtle Mario Party picture-book watercolor motifs rotating across pages!
        let tint = Color(red: 0.72, green: 0.62, blue: 0.44).opacity(0.20)
        let motif = pageNumber % 3
        switch motif {
        case 1:
            // Rolling Mushroom-Kingdom Storybook Hills + Distant Sun
            var hill = Path()
            hill.move(to: CGPoint(x: pageRect.minX + 12, y: pageRect.maxY - 14))
            hill.addQuadCurve(
                to: CGPoint(x: pageRect.maxX - 12, y: pageRect.maxY - 14),
                control: CGPoint(x: pageRect.midX, y: pageRect.maxY - pageRect.height * 0.34)
            )
            hill.closeSubpath()
            context.fill(hill, with: .color(Color(red: 0.45, green: 0.68, blue: 0.42).opacity(0.16)))
            context.fill(
                Path(ellipseIn: CGRect(x: pageRect.maxX - 58, y: pageRect.minY + 22, width: 34, height: 34)),
                with: .color(Color(red: 0.96, green: 0.72, blue: 0.22).opacity(0.18))
            )
        case 2:
            // Whimsical Storybook Castle Spire Silhouette
            let cx = pageRect.midX
            let baseY = pageRect.maxY - 18
            context.fill(
                Path(roundedRect: CGRect(x: cx - 42, y: baseY - 64, width: 84, height: 64), cornerRadius: 4),
                with: .color(tint)
            )
            var spire = Path()
            spire.move(to: CGPoint(x: cx - 22, y: baseY - 64))
            spire.addLine(to: CGPoint(x: cx, y: baseY - 106))
            spire.addLine(to: CGPoint(x: cx + 22, y: baseY - 64))
            spire.closeSubpath()
            context.fill(spire, with: .color(Color(red: 0.82, green: 0.34, blue: 0.42).opacity(0.16)))
        default:
            // Starry Fairy-Tale Clouds
            for k in 0..<4 {
                let sx = pageRect.minX + pageRect.width * CGFloat(0.22 + Double(k) * 0.19)
                let sy = pageRect.minY + pageRect.height * CGFloat(0.20 + Double(k % 2) * 0.14)
                CharacterSpriteRenderer.drawCartoonStar(
                    context: &context,
                    center: CGPoint(x: sx, y: sy),
                    outerRadius: 11,
                    rotation: Double(k) * 0.5,
                    fill: Color(red: 0.90, green: 0.72, blue: 0.24).opacity(0.22),
                    stroke: Color.clear
                )
            }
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
