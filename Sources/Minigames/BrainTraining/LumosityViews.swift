import SwiftUI

// MARK: - 1. Speed Match View

struct SpeedMatchGameView: View {
    @ObservedObject var session: BrainSessionViewModel
    @State private var engine: SpeedMatchEngine
    @State private var autoBeginTask: Task<Void, Never>?
    @State private var cardFlipScale: CGFloat = 1.0

    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: SpeedMatchEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        VStack(spacing: 12) {
            Text(engine.hasStartedMatching ? "Does this card match the PREVIOUS card?" : "MEMORIZE THIS FIRST CARD!")
                .font(.system(size: 13, weight: .black, design: .rounded))
                .foregroundStyle(.white.opacity(0.92))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.24), in: Capsule())

            Spacer(minLength: 4)

            // Layered card deck stack
            ZStack {
                if engine.hasStartedMatching {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 214, height: 248)
                        .offset(x: -16, y: 10)
                        .rotationEffect(.degrees(-4))
                }

                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Color.white)
                    .frame(width: 224, height: 262)
                    .shadow(color: Color.black.opacity(0.32), radius: 18, y: 8)
                    .overlay(
                        VStack(spacing: 12) {
                            HStack {
                                Text("CARD #\(engine.cardIndex + 1)")
                                    .font(.system(size: 10, weight: .black, design: .monospaced))
                                    .foregroundStyle(Color.black.opacity(0.45))
                                Spacer()
                                if !engine.hasStartedMatching {
                                    Text("STARTER")
                                        .font(.system(size: 9, weight: .black, design: .rounded))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Color(hex: 0xFF8C42), in: Capsule())
                                }
                            }
                            .padding(.horizontal, 18)

                            Spacer()

                            Image(systemName: engine.currentSymbol.systemImage)
                                .font(.system(size: 108, weight: .bold))
                                .foregroundStyle(Color(hex: engine.currentSymbol.colorHex))
                                .shadow(color: Color(hex: engine.currentSymbol.colorHex).opacity(0.35), radius: 10, y: 4)

                            Text(engine.currentSymbol.displayName.uppercased())
                                .font(.system(size: 13, weight: .black, design: .rounded))
                                .tracking(2.0)
                                .foregroundStyle(Color.black.opacity(0.50))

                            Spacer()
                        }
                        .padding(.vertical, 16)
                    )
                    .scaleEffect(x: cardFlipScale, y: 1.0)
                    .modifier(BrainShakeEffect(animatableData: CGFloat(session.shakeTrigger)))
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain.stage")
            .onTapGesture {
                if !engine.hasStartedMatching && session.phase == .playing {
                    flipToFirstMatch()
                }
            }

            if !engine.hasStartedMatching && session.phase == .playing {
                Text("Flipping in a moment… (or tap card)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.78))
            } else {
                Text("Streak: \(session.localStreak)  •  Multiplier: \(session.streakMultiplier)×")
                    .font(.system(size: 12, weight: .black, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
            }

            Spacer(minLength: 4)

            HStack(spacing: 12) {
                BrainTouchButton(
                    accessibilityLabel: "No Match",
                    accessibilityId: "speedMatch.noButton",
                    isEnabled: engine.hasStartedMatching && session.phase == .playing,
                    onTouchDown: { submit(matches: false) }
                ) { pressed in
                    HStack(spacing: 8) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 22, weight: .black))
                        Text("NO")
                            .font(.system(size: 22, weight: .black, design: .rounded))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 62)
                    .background(
                        Color(red: 0.88, green: 0.24, blue: 0.26).opacity(pressed ? 0.78 : 1.0),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                    )
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.35), lineWidth: 1.5))
                }

                BrainTouchButton(
                    accessibilityLabel: "Yes Match",
                    accessibilityId: "speedMatch.yesButton",
                    isEnabled: engine.hasStartedMatching && session.phase == .playing,
                    onTouchDown: { submit(matches: true) }
                ) { pressed in
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 22, weight: .black))
                        Text("YES")
                            .font(.system(size: 22, weight: .black, design: .rounded))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 62)
                    .background(
                        Color(red: 0.12, green: 0.72, blue: 0.42).opacity(pressed ? 0.78 : 1.0),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                    )
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.35), lineWidth: 1.5))
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brain.controls")
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            resetEngine()
        }
        .onChange(of: session.phase) { _, newPhase in
            if newPhase == .playing && !engine.hasStartedMatching {
                scheduleInitialFlip()
            }
        }
        .onAppear {
            if session.phase == .playing && !engine.hasStartedMatching {
                scheduleInitialFlip()
            }
        }
        .onDisappear {
            autoBeginTask?.cancel()
        }
    }

    private func resetEngine() {
        autoBeginTask?.cancel()
        engine = SpeedMatchEngine(seed: session.seed, difficulty: session.config.difficulty)
        cardFlipScale = 1.0
    }

    private func scheduleInitialFlip() {
        autoBeginTask?.cancel()
        guard !isUITestQuiesce else {
            engine.beginMatching()
            return
        }
        autoBeginTask = Task {
            try? await Task.sleep(nanoseconds: 1_050_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if !engine.hasStartedMatching && session.phase == .playing {
                    flipToFirstMatch()
                }
            }
        }
    }

    private func flipToFirstMatch() {
        autoBeginTask?.cancel()
        engine.beginMatching()
        ArcadeFeedback.shared.playKeyClick()
        animateCardSnap()
    }

    private func submit(matches: Bool) {
        guard session.phase == .playing, engine.hasStartedMatching else { return }
        let ok = engine.answer(matchesPrevious: matches)
        if ok {
            let pts = 50 * session.streakMultiplier
            session.recordCorrect(points: pts, feedbackText: "MATCH! +\(pts)")
        } else {
            session.recordWrong(feedbackText: matches ? "DIFFERENT SYMBOL!" : "THAT WAS A MATCH!")
        }
        animateCardSnap()
    }

    private func animateCardSnap() {
        guard !isUITestQuiesce else { return }
        cardFlipScale = 0.84
        withAnimation(.spring(response: 0.14, dampingFraction: 0.72)) {
            cardFlipScale = 1.0
        }
    }
}

// MARK: - 2. Memory Matrix View

struct MemoryMatrixGameView: View {
    @ObservedObject var session: BrainSessionViewModel
    @State private var engine: MemoryMatrixEngine
    @State private var isPreviewing: Bool = true
    @State private var isRevealingOutcome: Bool = false
    @State private var phaseTask: Task<Void, Never>?

    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: MemoryMatrixEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        let remainingCount = max(0, engine.targetTiles.count - engine.foundTiles.count)

        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Label("\(engine.rows)×\(engine.cols) GRID", systemImage: "square.grid.3x3.fill")
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .foregroundStyle(Color(hex: 0x2DD4BF))
                Text("•")
                    .foregroundStyle(.white.opacity(0.4))
                Text(isPreviewing ? "MEMORIZE \(engine.tileCount) TILES" : "FIND \(remainingCount) LEFT")
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.10), in: Capsule())

            GeometryReader { geo in
                let maxBoardW = max(120, geo.size.width - 28)
                let maxBoardH = max(120, geo.size.height - 28)
                let spacing: CGFloat = engine.cols >= 6 ? 6 : 8
                let tileW = (maxBoardW - spacing * CGFloat(engine.cols - 1)) / CGFloat(engine.cols)
                let tileH = (maxBoardH - spacing * CGFloat(engine.rows - 1)) / CGFloat(engine.rows)
                let tileSide = max(28, min(tileW, tileH, 76))

                VStack(spacing: spacing) {
                    ForEach(Array(0..<engine.rows), id: \.self) { row in
                        HStack(spacing: spacing) {
                            ForEach(Array(0..<engine.cols), id: \.self) { col in
                                let coord = MatrixCoord(row: row, col: col)
                                tileView(coord: coord, side: tileSide)
                            }
                        }
                    }
                }
                .padding(12)
                .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1.5))
                .modifier(BrainShakeEffect(animatableData: CGFloat(session.shakeTrigger)))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brain.stage")

            HStack {
                Text("BOARD #\(engine.boardIndex + 1)")
                Spacer()
                Text("PEAK: \(engine.peakTileCount) TILES")
            }
            .font(.system(size: 11, weight: .black, design: .monospaced))
            .foregroundStyle(.white.opacity(0.75))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain.controls")
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            resetEngine()
        }
        .onChange(of: session.phase) { _, newPhase in
            if newPhase == .playing {
                startPreviewTimer()
            }
        }
        .onAppear {
            if session.phase == .playing {
                startPreviewTimer()
            }
        }
        .onDisappear {
            phaseTask?.cancel()
        }
    }

    private func tileView(coord: MatrixCoord, side: CGFloat) -> some View {
        let isTarget = engine.targetTiles.contains(coord)
        let isFound = engine.foundTiles.contains(coord)
        let isWrong = (engine.wrongTile == coord)

        let fill: Color = {
            if isWrong { return Color(red: 0.92, green: 0.28, blue: 0.30) }
            if isFound { return Color(hex: 0x2DD4BF) }
            if isPreviewing && isTarget { return Color(hex: 0x5EEAD4) }
            if isRevealingOutcome && isTarget { return Color(hex: 0x2DD4BF).opacity(0.55) }
            return Color(red: 0.14, green: 0.22, blue: 0.26)
        }()

        let canTap = session.phase == .playing && !isPreviewing && !isRevealingOutcome && !isFound

        return BrainTouchButton(
            accessibilityLabel: "Tile row \(coord.row + 1) column \(coord.col + 1)",
            accessibilityId: "matrix.tile.\(coord.row).\(coord.col)",
            isEnabled: true,
            onTouchDown: {
                guard canTap else { return }
                handleTap(coord)
            }
        ) { _ in
            RoundedRectangle(cornerRadius: min(14, side * 0.22), style: .continuous)
                .fill(fill)
                .overlay(
                    RoundedRectangle(cornerRadius: min(14, side * 0.22), style: .continuous)
                        .stroke(Color.white.opacity((isPreviewing && isTarget) || isFound ? 0.85 : 0.16), lineWidth: 1.5)
                )
                .shadow(color: (isPreviewing && isTarget) || isFound ? Color(hex: 0x2DD4BF).opacity(0.45) : .clear, radius: 6)
                .frame(width: side, height: side)
        }
    }

    private func resetEngine() {
        phaseTask?.cancel()
        engine = MemoryMatrixEngine(seed: session.seed, difficulty: session.config.difficulty)
        isPreviewing = true
        isRevealingOutcome = false
    }

    private func startPreviewTimer() {
        phaseTask?.cancel()
        isPreviewing = true
        isRevealingOutcome = false
        guard !isUITestQuiesce else { return }
        let previewNs = UInt64(engine.previewDurationSeconds * 1_000_000_000.0)
        phaseTask = Task {
            try? await Task.sleep(nanoseconds: previewNs)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.16)) {
                    isPreviewing = false
                }
            }
        }
    }

    private func handleTap(_ coord: MatrixCoord) {
        let result = engine.tap(coord)
        switch result {
        case .ignored:
            break
        case .hit:
            session.recordCorrect(points: 35, playSound: false)
        case .boardCleared(let cleared, let nextCount):
            let bonus = cleared * 40
            session.recordCorrect(points: bonus, roundCompleted: true, feedbackText: "PERFECT \(cleared)! +\(bonus) → \(nextCount) TILES")
            scheduleNextBoard(delayNs: 420_000_000)
        case .miss:
            session.recordWrong(feedbackText: "MISSED — WATCH PATTERN!", roundCompleted: true)
            scheduleNextBoard(delayNs: 760_000_000)
        }
    }

    private func scheduleNextBoard(delayNs: UInt64) {
        isRevealingOutcome = true
        phaseTask?.cancel()
        phaseTask = Task {
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard session.phase == .playing else { return }
                engine.advanceToNextBoard()
                startPreviewTimer()
            }
        }
    }
}

// MARK: - 3. Lost in Migration View

struct LostInMigrationGameView: View {
    @ObservedObject var session: BrainSessionViewModel
    @State private var engine: LostInMigrationEngine
    @State private var swipeHandled = false

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: LostInMigrationEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        VStack(spacing: 10) {
            Text("Tap or swipe the direction the CENTER bird faces")
                .font(.system(size: 12, weight: .black, design: .rounded))
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.24), in: Capsule())

            Canvas { context, size in
                drawSunsetClouds(context: &context, size: size)
                let trial = engine.currentTrial
                let unit = min(size.width, size.height)
                let spread = unit * 0.78
                let safeMargin = min(size.width, size.height) * 0.42
                let rawCenterX = size.width * 0.5 + CGFloat(trial.centerOffsetX) * size.width
                let rawCenterY = size.height * 0.5 + CGFloat(trial.centerOffsetY) * size.height
                let centerX = min(max(rawCenterX, safeMargin), max(safeMargin, size.width - safeMargin))
                let centerY = min(max(rawCenterY, safeMargin), max(safeMargin, size.height - safeMargin))

                let offsets = trial.formation.relativeOffsets
                for idx in (0..<offsets.count).reversed() {
                    let off = offsets[idx]
                    let isTarget = (idx == 0)
                    let px = centerX + CGFloat(off.dx) * spread
                    let py = centerY + CGFloat(off.dy) * spread
                    let dir = isTarget ? trial.centerDirection : trial.flankerDirection
                    drawBird(
                        context: &context,
                        at: CGPoint(x: px, y: py),
                        radius: unit * (isTarget ? 0.084 : 0.074),
                        angle: dir.angleRadians,
                        isCenter: isTarget
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                LinearGradient(
                    colors: [
                        Color(red: 0.99, green: 0.58, blue: 0.42),
                        Color(red: 0.98, green: 0.78, blue: 0.54),
                        Color(red: 0.62, green: 0.30, blue: 0.46)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.32), lineWidth: 1.5))
            .modifier(BrainShakeEffect(animatableData: CGFloat(session.shakeTrigger)))
            .gesture(
                DragGesture(minimumDistance: 22)
                    .onChanged { value in
                        guard !swipeHandled, session.phase == .playing else { return }
                        let dx = value.translation.width
                        let dy = value.translation.height
                        guard hypot(dx, dy) >= 24 else { return }
                        swipeHandled = true
                        let dir: CardinalDirection
                        if abs(dx) > abs(dy) {
                            dir = dx > 0 ? .right : .left
                        } else {
                            dir = dy > 0 ? .down : .up
                        }
                        handleAnswer(dir)
                    }
                    .onEnded { _ in
                        swipeHandled = false
                    }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Bird flock arena")
            .accessibilityIdentifier("brain.stage")

            BrainDirectionalPad(
                accentColor: Color(hex: 0xFDA4AF),
                isEnabled: session.phase == .playing,
                idPrefix: "migration",
                onDirection: handleAnswer
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brain.controls")
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            engine = LostInMigrationEngine(seed: session.seed, difficulty: session.config.difficulty)
        }
    }

    private func handleAnswer(_ dir: CardinalDirection) {
        guard session.phase == .playing else { return }
        let expected = engine.currentTrial.centerDirection
        let ok = engine.answer(dir)
        if ok {
            let pts = 50 * session.streakMultiplier
            session.recordCorrect(points: pts, feedbackText: "\(expected.label) ✓  +\(pts)")
        } else {
            session.recordWrong(feedbackText: "CENTER FACED \(expected.label)")
        }
    }

    private func drawSunsetClouds(context: inout GraphicsContext, size: CGSize) {
        let sunR = min(size.width, size.height) * 0.22
        let sunRect = CGRect(x: size.width * 0.5 - sunR, y: size.height * 0.62 - sunR, width: sunR * 2, height: sunR * 2)
        context.fill(Path(ellipseIn: sunRect), with: .color(Color.white.opacity(0.22)))

        let cloudColor = Color.white.opacity(0.18)
        let c1 = CGRect(x: size.width * 0.08, y: size.height * 0.14, width: size.width * 0.28, height: 18)
        let c2 = CGRect(x: size.width * 0.64, y: size.height * 0.22, width: size.width * 0.26, height: 16)
        let c3 = CGRect(x: size.width * 0.16, y: size.height * 0.78, width: size.width * 0.30, height: 14)
        context.fill(Path(roundedRect: c1, cornerRadius: 9), with: .color(cloudColor))
        context.fill(Path(roundedRect: c2, cornerRadius: 8), with: .color(cloudColor))
        context.fill(Path(roundedRect: c3, cornerRadius: 7), with: .color(cloudColor))
    }

    private func drawBird(context: inout GraphicsContext, at point: CGPoint, radius r: CGFloat, angle: Double, isCenter: Bool) {
        var ctx = context
        ctx.translateBy(x: point.x, y: point.y)
        ctx.rotate(by: .radians(angle))

        if isCenter {
            let halo = CGRect(x: -r * 1.42, y: -r * 1.42, width: r * 2.84, height: r * 2.84)
            ctx.stroke(Path(ellipseIn: halo), with: .color(Color.white.opacity(0.42)), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
        }

        // Sharp arrow-swept bird silhouette pointing along +x
        var body = Path()
        body.move(to: CGPoint(x: r * 1.15, y: 0))            // Head/beak base
        body.addLine(to: CGPoint(x: r * 0.22, y: -r * 0.34))
        body.addLine(to: CGPoint(x: -r * 0.42, y: -r * 1.05)) // Left swept wing tip
        body.addLine(to: CGPoint(x: -r * 0.52, y: -r * 0.26))
        body.addLine(to: CGPoint(x: -r * 1.05, y: -r * 0.38)) // Tail fork top
        body.addLine(to: CGPoint(x: -r * 0.78, y: 0))
        body.addLine(to: CGPoint(x: -r * 1.05, y: r * 0.38))  // Tail fork bottom
        body.addLine(to: CGPoint(x: -r * 0.52, y: r * 0.26))
        body.addLine(to: CGPoint(x: -r * 0.42, y: r * 1.05))  // Right swept wing tip
        body.addLine(to: CGPoint(x: r * 0.22, y: r * 0.34))
        body.closeSubpath()

        let fillColor = isCenter ? Color(red: 0.14, green: 0.18, blue: 0.34) : Color(red: 0.22, green: 0.20, blue: 0.34).opacity(0.86)
        ctx.fill(body, with: .color(fillColor))
        ctx.stroke(body, with: .color(Color.white.opacity(isCenter ? 0.95 : 0.45)), lineWidth: isCenter ? 2.0 : 1.0)

        // Bright golden beak pointing forward along +x for instant direction readability
        var beak = Path()
        beak.move(to: CGPoint(x: r * 1.48, y: 0))
        beak.addLine(to: CGPoint(x: r * 0.92, y: -r * 0.24))
        beak.addLine(to: CGPoint(x: r * 0.92, y: r * 0.24))
        beak.closeSubpath()
        ctx.fill(beak, with: .color(ArcadeTheme.gold))
    }
}

// MARK: - 4. Color Match View (Two-Card Lumosity Stroop)

struct ColorMatchGameView: View {
    @ObservedObject var session: BrainSessionViewModel
    @State private var engine: ColorMatchEngine

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: ColorMatchEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        let trial = engine.currentTrial

        VStack(spacing: 12) {
            Text("Does the top MEANING match the bottom INK COLOR?")
                .font(.system(size: 12, weight: .black, design: .rounded))
                .foregroundStyle(.white.opacity(0.92))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.24), in: Capsule())

            Spacer(minLength: 4)

            VStack(spacing: 14) {
                stroopCard(
                    roleLabel: "MEANING",
                    roleHint: "READ THE WORD",
                    badgeColor: Color(hex: 0x38BDF8),
                    word: trial.meaningWord.word,
                    inkColor: Color(hex: trial.meaningCardInk.inkHex)
                )

                Text("≟")
                    .font(.system(size: 24, weight: .black, design: .rounded))
                    .foregroundStyle(.white.opacity(0.75))

                stroopCard(
                    roleLabel: "INK COLOR",
                    roleHint: "CHECK THE COLOR",
                    badgeColor: Color(hex: 0xFACC15),
                    word: trial.colorCardWord.word,
                    inkColor: Color(hex: trial.colorCardInk.inkHex)
                )
            }
            .modifier(BrainShakeEffect(animatableData: CGFloat(session.shakeTrigger)))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain.stage")

            Spacer(minLength: 4)

            HStack(spacing: 12) {
                BrainTouchButton(
                    accessibilityLabel: "No Match",
                    accessibilityId: "colorMatch.noButton",
                    isEnabled: session.phase == .playing,
                    onTouchDown: { submit(isMatch: false) }
                ) { pressed in
                    HStack(spacing: 8) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 22, weight: .black))
                        Text("NO")
                            .font(.system(size: 22, weight: .black, design: .rounded))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 62)
                    .background(Color(red: 0.88, green: 0.24, blue: 0.26).opacity(pressed ? 0.78 : 1.0), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.35), lineWidth: 1.5))
                }

                BrainTouchButton(
                    accessibilityLabel: "Yes Match",
                    accessibilityId: "colorMatch.yesButton",
                    isEnabled: session.phase == .playing,
                    onTouchDown: { submit(isMatch: true) }
                ) { pressed in
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 22, weight: .black))
                        Text("YES")
                            .font(.system(size: 22, weight: .black, design: .rounded))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 62)
                    .background(Color(red: 0.12, green: 0.72, blue: 0.42).opacity(pressed ? 0.78 : 1.0), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.35), lineWidth: 1.5))
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brain.controls")
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            engine = ColorMatchEngine(seed: session.seed, difficulty: session.config.difficulty)
        }
    }

    private func stroopCard(roleLabel: String, roleHint: String, badgeColor: Color, word: String, inkColor: Color) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text(roleLabel)
                    .font(.system(size: 11, weight: .black, design: .rounded))
                    .tracking(1.4)
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(badgeColor, in: Capsule())
                Spacer()
                Text(roleHint)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.58))
            }

            Text(word)
                .font(.system(size: 46, weight: .black, design: .rounded))
                .tracking(2.0)
                .foregroundStyle(inkColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.vertical, 8)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background(Color(red: 0.08, green: 0.08, blue: 0.14), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(badgeColor.opacity(0.55), lineWidth: 2))
        .shadow(color: Color.black.opacity(0.28), radius: 10, y: 4)
    }

    private func submit(isMatch guess: Bool) {
        guard session.phase == .playing else { return }
        let trial = engine.currentTrial
        let ok = engine.answer(isMatch: guess)
        if ok {
            let pts = 50 * session.streakMultiplier
            session.recordCorrect(points: pts, feedbackText: "SHARP! +\(pts)")
        } else {
            session.recordWrong(feedbackText: "\(trial.meaningWord.word) vs \(trial.colorCardInk.word) INK")
        }
    }
}

// MARK: - 5. Chalkboard Challenge View

struct ChalkboardChallengeGameView: View {
    @ObservedObject var session: BrainSessionViewModel
    @State private var engine: ChalkboardEngine

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: ChalkboardEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        let trial = engine.currentTrial

        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Text("TAP THE GREATER VALUE")
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .foregroundStyle(.white.opacity(0.95))
                Text("TIER \(trial.tier)")
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color(hex: 0x4ADE80), in: Capsule())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.26), in: Capsule())

            // Wooden-framed green slate chalkboard
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    chalkBoardCard(
                        sideLabel: "LEFT",
                        expression: trial.leftText,
                        id: "chalkboard.leftButton",
                        choice: .left
                    )

                    Text("VS")
                        .font(.system(size: 13, weight: .black, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.55))

                    chalkBoardCard(
                        sideLabel: "RIGHT",
                        expression: trial.rightText,
                        id: "chalkboard.rightButton",
                        choice: .right
                    )
                }
                .frame(maxHeight: .infinity)
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                LinearGradient(
                    colors: [Color(red: 0.11, green: 0.26, blue: 0.18), Color(red: 0.08, green: 0.20, blue: 0.14)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color(red: 0.56, green: 0.36, blue: 0.18), lineWidth: 6)
            )
            .modifier(BrainShakeEffect(animatableData: CGFloat(session.shakeTrigger)))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brain.stage")

            HStack {
                BrainTouchButton(
                    accessibilityLabel: "Equal Values",
                    accessibilityId: "chalkboard.equalButton",
                    isEnabled: session.phase == .playing,
                    onTouchDown: { submit(.equal) }
                ) { pressed in
                    HStack(spacing: 8) {
                        Text("=")
                            .font(.system(size: 26, weight: .black, design: .rounded))
                        Text("EQUAL")
                            .font(.system(size: 18, weight: .black, design: .rounded))
                            .tracking(1.5)
                    }
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .background(
                        ArcadeTheme.gold.opacity(pressed ? 0.78 : 1.0),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                    )
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.65), lineWidth: 1.5))
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brain.controls")
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            engine = ChalkboardEngine(seed: session.seed, difficulty: session.config.difficulty)
        }
    }

    private func chalkBoardCard(sideLabel: String, expression: String, id: String, choice: ChalkboardChoice) -> some View {
        BrainTouchButton(
            accessibilityLabel: "\(sideLabel): \(expression)",
            accessibilityId: id,
            isEnabled: session.phase == .playing,
            onTouchDown: { submit(choice) }
        ) { pressed in
            VStack(spacing: 10) {
                Text(sideLabel)
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .tracking(1.6)
                    .foregroundStyle(Color.white.opacity(0.55))
                Spacer()
                Text(expression)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.96, green: 0.97, blue: 0.92))
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.55)
                    .padding(.horizontal, 6)
                Spacer()
                Text("TAP IF BIGGER")
                    .font(.system(size: 9, weight: .black, design: .rounded))
                    .foregroundStyle(Color(hex: 0x4ADE80).opacity(0.85))
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Color.white.opacity(pressed ? 0.20 : 0.08),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.white.opacity(pressed ? 0.85 : 0.30), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            )
        }
    }

    private func submit(_ choice: ChalkboardChoice) {
        guard session.phase == .playing else { return }
        let trial = engine.currentTrial
        let ok = engine.answer(choice)
        if ok {
            let pts = (60 + trial.tier * 20) * session.streakMultiplier
            session.recordCorrect(points: pts, feedbackText: "\(trial.leftValue) vs \(trial.rightValue) ✓ +\(pts)")
        } else {
            session.recordWrong(feedbackText: "\(trial.leftValue) vs \(trial.rightValue)")
        }
    }
}

// MARK: - 6. Ebb and Flow View (Task-Switching Pond Leaves)

struct EbbAndFlowGameView: View {
    @ObservedObject var session: BrainSessionViewModel
    @State private var engine: EbbAndFlowEngine
    @State private var swipeHandled = false

    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: EbbAndFlowEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        let trial = engine.currentTrial
        let isPointing = (trial.rule == .pointing)
        let ruleColor = isPointing ? Color(red: 0.22, green: 0.86, blue: 0.48) : Color(red: 1.0, green: 0.56, blue: 0.16)

        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: isPointing ? "location.north.fill" : "wind")
                    .font(.system(size: 14, weight: .black))
                Text(trial.rule.badgeTitle)
                    .font(.system(size: 13, weight: .black, design: .rounded))
                    .tracking(0.8)
            }
            .foregroundStyle(.black)
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .background(ruleColor, in: Capsule())
            .shadow(color: ruleColor.opacity(0.45), radius: 6, y: 2)

            TimelineView(.animation(minimumInterval: nil, paused: isUITestQuiesce)) { _ in
                let t = isUITestQuiesce ? 0.0 : MonotonicClock.nowSeconds()
                Canvas { context, size in
                    drawPondRipples(context: &context, size: size, time: t)
                    let vec = trial.movingDirection.unitVector
                    let speed = session.config.difficulty >= 2 ? 0.36 : 0.28
                    let leafLen = min(size.width, size.height) * 0.115

                    for leaf in trial.leaves {
                        let nx = DeterministicMath.wrap(
                            value: leaf.baseX + vec.dx * t * speed * leaf.speedFactor,
                            minBound: 0.0,
                            maxBound: 1.0
                        )
                        let ny = DeterministicMath.wrap(
                            value: leaf.baseY + vec.dy * t * speed * leaf.speedFactor,
                            minBound: 0.0,
                            maxBound: 1.0
                        )
                        let pt = CGPoint(x: CGFloat(nx) * size.width, y: CGFloat(ny) * size.height)
                        drawLeaf(
                            context: &context,
                            at: pt,
                            length: leafLen * CGFloat(leaf.scale),
                            angle: trial.pointingDirection.angleRadians,
                            isGreen: isPointing
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                LinearGradient(
                    colors: [Color(red: 0.06, green: 0.30, blue: 0.38), Color(red: 0.04, green: 0.20, blue: 0.28)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(ruleColor.opacity(0.65), lineWidth: 2.2))
            .modifier(BrainShakeEffect(animatableData: CGFloat(session.shakeTrigger)))
            .gesture(
                DragGesture(minimumDistance: 22)
                    .onChanged { value in
                        guard !swipeHandled, session.phase == .playing else { return }
                        let dx = value.translation.width
                        let dy = value.translation.height
                        guard hypot(dx, dy) >= 24 else { return }
                        swipeHandled = true
                        let dir: CardinalDirection
                        if abs(dx) > abs(dy) {
                            dir = dx > 0 ? .right : .left
                        } else {
                            dir = dy > 0 ? .down : .up
                        }
                        handleAnswer(dir)
                    }
                    .onEnded { _ in
                        swipeHandled = false
                    }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(trial.rule.promptHint)
            .accessibilityIdentifier("brain.stage")

            BrainDirectionalPad(
                accentColor: ruleColor,
                isEnabled: session.phase == .playing,
                idPrefix: "ebbflow",
                onDirection: handleAnswer
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brain.controls")
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            engine = EbbAndFlowEngine(seed: session.seed, difficulty: session.config.difficulty)
        }
    }

    private func handleAnswer(_ dir: CardinalDirection) {
        guard session.phase == .playing else { return }
        let trial = engine.currentTrial
        let ok = engine.answer(dir)
        if ok {
            let pts = 60 * session.streakMultiplier
            session.recordCorrect(points: pts, feedbackText: "\(trial.expectedDirection.label) ✓ +\(pts)")
        } else {
            let kind = trial.rule == .pointing ? "POINTED" : "MOVED"
            session.recordWrong(feedbackText: "LEAVES \(kind) \(trial.expectedDirection.label)")
        }
    }

    private func drawPondRipples(context: inout GraphicsContext, size: CGSize, time: Double) {
        let base = min(size.width, size.height)
        for i in 0..<3 {
            let phase = DeterministicMath.wrap(value: time * 0.22 + Double(i) * 0.33, minBound: 0.0, maxBound: 1.0)
            let r = base * CGFloat(0.12 + phase * 0.38)
            let cx = size.width * (i == 0 ? 0.30 : (i == 1 ? 0.72 : 0.48))
            let cy = size.height * (i == 0 ? 0.32 : (i == 1 ? 0.66 : 0.50))
            let rect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
            context.stroke(Path(ellipseIn: rect), with: .color(Color.white.opacity((1.0 - phase) * 0.14)), lineWidth: 1.4)
        }
    }

    private func drawLeaf(context: inout GraphicsContext, at point: CGPoint, length len: CGFloat, angle: Double, isGreen: Bool) {
        var ctx = context
        ctx.translateBy(x: point.x, y: point.y)
        ctx.rotate(by: .radians(angle))

        // Drop shadow in pond
        var shadow = Path()
        shadow.move(to: CGPoint(x: len * 0.68, y: 3))
        shadow.addQuadCurve(to: CGPoint(x: -len * 0.55, y: 3), control: CGPoint(x: 0, y: -len * 0.46 + 3))
        shadow.addQuadCurve(to: CGPoint(x: len * 0.68, y: 3), control: CGPoint(x: 0, y: len * 0.46 + 3))
        ctx.fill(shadow, with: .color(Color.black.opacity(0.24)))

        // Teardrop pointed leaf: unmistakable sharp tip along +x, short stem along -x
        var leaf = Path()
        leaf.move(to: CGPoint(x: len * 0.68, y: 0))
        leaf.addQuadCurve(to: CGPoint(x: -len * 0.52, y: 0), control: CGPoint(x: -len * 0.06, y: -len * 0.46))
        leaf.addQuadCurve(to: CGPoint(x: len * 0.68, y: 0), control: CGPoint(x: -len * 0.06, y: len * 0.46))
        leaf.closeSubpath()

        let fill = isGreen
            ? Color(red: 0.22, green: 0.86, blue: 0.48)
            : Color(red: 1.00, green: 0.54, blue: 0.16)
        let border = isGreen
            ? Color(red: 0.78, green: 1.00, blue: 0.86)
            : Color(red: 1.00, green: 0.90, blue: 0.72)

        ctx.fill(leaf, with: .color(fill))
        ctx.stroke(leaf, with: .color(border), lineWidth: 1.6)

        // Central vein + small stem on the back (-x) so tip (+x) is unmistakable
        var vein = Path()
        vein.move(to: CGPoint(x: -len * 0.72, y: 0))
        vein.addLine(to: CGPoint(x: len * 0.46, y: 0))
        ctx.stroke(vein, with: .color(border.opacity(0.9)), lineWidth: 1.8)
    }
}
