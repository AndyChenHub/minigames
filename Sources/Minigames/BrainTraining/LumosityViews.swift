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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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

        let canTap = session.phase == .playing && !session.isLocalEliminated && !isPreviewing && !isRevealingOutcome && !isFound

        let isLit = (isPreviewing && isTarget) || isFound || (isRevealingOutcome && isTarget)
        let corner = min(14, side * 0.22)

        return BrainTouchButton(
            accessibilityLabel: "Tile row \(coord.row + 1) column \(coord.col + 1)",
            accessibilityId: "matrix.tile.\(coord.row).\(coord.col)",
            isEnabled: true,
            onTouchDown: {
                guard canTap else { return }
                handleTap(coord)
            }
        ) { pressed in
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: isLit
                            ? [fill, fill.opacity(0.82)]
                            : [fill, Color(red: 0.10, green: 0.16, blue: 0.20)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(isLit ? 0.32 : 0.07), .clear],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                        .padding(1.5)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .stroke(Color.white.opacity((isPreviewing && isTarget) || isFound ? 0.88 : 0.16), lineWidth: isFound ? 2.0 : 1.4)
                )
                .shadow(color: (isPreviewing && isTarget) || isFound ? Color(hex: 0x2DD4BF).opacity(0.48) : Color.black.opacity(0.24), radius: isLit ? 8 : 3, y: 2)
                .rotation3DEffect(
                    .degrees((!reduceMotion && !isUITestQuiesce) ? (isWrong ? 14 : (isLit ? 0 : -15)) : 0),
                    axis: (x: 1, y: 0, z: 0),
                    perspective: 0.52
                )
                .scaleEffect(pressed ? 0.92 : (isFound ? 1.04 : (isWrong ? 0.93 : 1.0)))
                .animation(
                    (isUITestQuiesce || reduceMotion)
                        ? nil
                        : .spring(response: 0.26, dampingFraction: 0.68).delay(isPreviewing ? Double(coord.row + coord.col) * 0.022 : 0),
                    value: isLit
                )
                .animation(
                    (isUITestQuiesce || reduceMotion) ? nil : .spring(response: 0.18, dampingFraction: 0.62),
                    value: isFound
                )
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
                if isUITestQuiesce || reduceMotion {
                    isPreviewing = false
                } else {
                    withAnimation(.easeOut(duration: 0.16)) {
                        isPreviewing = false
                    }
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
        guard !session.isLocalEliminated else { return }
        phaseTask = Task {
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard session.phase == .playing, !session.isLocalEliminated else { return }
                engine.advanceToNextBoard()
                startPreviewTimer()
            }
        }
    }
}

// MARK: - 3. Lost in Migration View

struct LostInMigrationGameView: View {
    @ObservedObject var session: BrainSessionViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @GestureState private var isSwipeActive = false
    @State private var engine: LostInMigrationEngine
    @State private var swipeHandled = false
    @State private var liveDragOffset: CGSize = .zero
    @State private var dragReleaseOrigin: CGSize = .zero
    @State private var dragReleaseTime: Double = -10.0
    @State private var departingTrial: BirdFlockTrial? = nil
    @State private var departingSwipeDir: CardinalDirection = .right
    @State private var departingWasCorrect: Bool = true
    @State private var transitionStartTime: Double = -10.0
    @State private var activeHintDir: CardinalDirection? = nil
    @State private var hintClearTask: Task<Void, Never>?

    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: LostInMigrationEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        let isMotionOff = isUITestQuiesce || reduceMotion

        VStack(spacing: 10) {
            Text("Swipe the direction the CENTER bird faces")
                .font(.system(size: 12, weight: .black, design: .rounded))
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.24), in: Capsule())

            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: isMotionOff)) { _ in
                let t = isMotionOff ? 0.0 : MonotonicClock.nowSeconds()
                let elapsed = isMotionOff ? 1.0 : max(0.0, t - transitionStartTime)
                Canvas { context, size in
                    drawSunsetSky(context: &context, size: size, time: t)

                    // Exiting flock sweeps away smoothly along the swiped direction
                    if let prev = departingTrial, elapsed < 0.24 {
                        drawDepartingFlock(
                            context: &context,
                            size: size,
                            trial: prev,
                            time: t,
                            progress: elapsed / 0.24
                        )
                    }

                    // Entering / active flock with gentle wingbeats and subtle drag lean
                    drawActiveFlock(
                        context: &context,
                        size: size,
                        trial: engine.currentTrial,
                        time: t,
                        enterElapsed: departingTrial == nil ? 1.0 : elapsed
                    )

                    if departingTrial != nil, elapsed < 0.28 {
                        BrainSwipeCanvasFX.drawSwipeBurst(
                            context: &context,
                            size: size,
                            direction: departingSwipeDir,
                            wasCorrect: departingWasCorrect,
                            elapsed: elapsed
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                LinearGradient(
                    colors: [
                        Color(red: 0.99, green: 0.56, blue: 0.40),
                        Color(red: 0.99, green: 0.78, blue: 0.52),
                        Color(red: 0.64, green: 0.30, blue: 0.46)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.36), lineWidth: 1.6))
            .shadow(color: Color.black.opacity(0.22), radius: 12, y: 4)
            .modifier(BrainShakeEffect(animatableData: isMotionOff ? 0 : CGFloat(session.shakeTrigger)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Bird flock arena. Swipe up, down, left, or right.")
            .accessibilityIdentifier("brain.stage")

            BrainSwipeHintBar(
                accentColor: Color(hex: 0xFDA4AF),
                activeDirection: activeHintDir,
                lastWasCorrect: departingWasCorrect
            )
            .animation(isMotionOff ? nil : .easeOut(duration: 0.16), value: activeHintDir)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Swipe anywhere to answer")
            .accessibilityIdentifier("brain.controls")
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 14)
                .updating($isSwipeActive) { _, state, _ in
                    state = true
                }
                .onChanged { value in
                    guard !swipeHandled, session.phase == .playing else { return }
                    let dx = value.translation.width
                    let dy = value.translation.height
                    let dist = hypot(dx, dy)
                    if dist >= 20 {
                        swipeHandled = true
                        liveDragOffset = .zero
                        dragReleaseOrigin = .zero
                        let dir: CardinalDirection
                        if abs(dx) >= abs(dy) {
                            dir = dx > 0 ? .right : .left
                        } else {
                            dir = dy > 0 ? .down : .up
                        }
                        handleAnswer(dir)
                    } else if !isUITestQuiesce {
                        liveDragOffset = CGSize(
                            width: min(max(dx * 0.45, -14), 14),
                            height: min(max(dy * 0.45, -14), 14)
                        )
                    }
                }
                .onEnded { _ in
                    swipeHandled = false
                    if liveDragOffset != .zero {
                        if !isUITestQuiesce {
                            dragReleaseOrigin = liveDragOffset
                            dragReleaseTime = MonotonicClock.nowSeconds()
                        }
                        liveDragOffset = .zero
                    }
                }
        )
        .onChange(of: isSwipeActive) { _, active in
            if !active {
                swipeHandled = false
                if liveDragOffset != .zero { liveDragOffset = .zero }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                swipeHandled = false
                liveDragOffset = .zero
            }
        }
        .onChange(of: session.phase) { _, phase in
            if phase != .playing {
                swipeHandled = false
                liveDragOffset = .zero
            }
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            resetState()
        }
        .onDisappear {
            swipeHandled = false
            liveDragOffset = .zero
            hintClearTask?.cancel()
        }
    }

    private func resetState() {
        hintClearTask?.cancel()
        engine = LostInMigrationEngine(seed: session.seed, difficulty: session.config.difficulty)
        swipeHandled = false
        liveDragOffset = .zero
        dragReleaseOrigin = .zero
        dragReleaseTime = -10.0
        departingTrial = nil
        transitionStartTime = -10.0
        activeHintDir = nil
    }

    private func effectiveDragOffset(at time: Double) -> CGSize {
        if liveDragOffset != .zero || isUITestQuiesce || reduceMotion {
            return liveDragOffset
        }
        let dt = time - dragReleaseTime
        let dur = 0.16
        guard dt >= 0.0 && dt < dur, dragReleaseOrigin != .zero else { return .zero }
        let rem = 1.0 - dt / dur
        let factor = CGFloat(rem * rem * rem)
        return CGSize(width: dragReleaseOrigin.width * factor, height: dragReleaseOrigin.height * factor)
    }

    private func handleAnswer(_ dir: CardinalDirection) {
        guard session.phase == .playing else { return }
        let previousTrial = engine.currentTrial
        let expected = previousTrial.centerDirection
        let ok = engine.answer(dir)

        if !isUITestQuiesce {
            departingWasCorrect = ok
            if !reduceMotion {
                departingTrial = previousTrial
                departingSwipeDir = dir
                transitionStartTime = MonotonicClock.nowSeconds()
            } else {
                departingTrial = nil
            }
            activeHintDir = dir
            hintClearTask?.cancel()
            hintClearTask = Task {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    activeHintDir = nil
                }
            }
        }

        if ok {
            let pts = 50 * session.streakMultiplier
            session.recordCorrect(points: pts, feedbackText: "\(expected.label) ✓  +\(pts)")
        } else {
            session.recordWrong(feedbackText: "CENTER FACED \(expected.label)")
        }
    }

    private func flockCenter(for trial: BirdFlockTrial, in size: CGSize) -> CGPoint {
        let unit = min(size.width, size.height)
        let safeMargin = unit * 0.41
        let rawX = size.width * 0.5 + CGFloat(trial.centerOffsetX) * size.width
        let rawY = size.height * 0.5 + CGFloat(trial.centerOffsetY) * size.height
        return CGPoint(
            x: min(max(rawX, safeMargin), max(safeMargin, size.width - safeMargin)),
            y: min(max(rawY, safeMargin), max(safeMargin, size.height - safeMargin))
        )
    }

    private func drawDepartingFlock(
        context: inout GraphicsContext,
        size: CGSize,
        trial: BirdFlockTrial,
        time: Double,
        progress: Double
    ) {
        let inv = 1.0 - progress
        let ease = 1.0 - inv * inv * inv
        let unit = min(size.width, size.height)
        let spread = unit * 0.78
        let baseCenter = flockCenter(for: trial, in: size)
        let vec = departingSwipeDir.unitVector

        let shiftX: CGFloat
        let shiftY: CGFloat
        let scale: CGFloat
        if departingWasCorrect {
            shiftX = CGFloat(vec.dx) * unit * CGFloat(0.56 * ease)
            shiftY = CGFloat(vec.dy) * unit * CGFloat(0.56 * ease)
            scale = CGFloat(1.0 + 0.08 * ease)
        } else {
            shiftX = CGFloat(vec.dx) * unit * CGFloat(0.06 * sin(progress * .pi))
            shiftY = unit * CGFloat(0.09 * ease)
            scale = CGFloat(1.0 - 0.14 * ease)
        }

        var layer = context
        layer.opacity = max(0.0, inv * inv)

        let offsets = trial.formation.relativeOffsets
        for idx in (0..<offsets.count).reversed() {
            let off = offsets[idx]
            let isTarget = (idx == 0)
            let px = baseCenter.x + CGFloat(off.dx) * spread * scale + shiftX
            let py = baseCenter.y + CGFloat(off.dy) * spread * scale + shiftY
            let dir = isTarget ? trial.centerDirection : trial.flankerDirection
            let phase = Double(trial.index) * 1.7 + Double(idx) * 0.85
            let flap = sin(time * 18.0 + phase)
            drawBird(
                context: &layer,
                at: CGPoint(x: px, y: py),
                radius: unit * (isTarget ? 0.088 : 0.075) * scale,
                angle: dir.angleRadians,
                flap: flap,
                time: time,
                isCenter: isTarget
            )
        }
    }

    private func drawActiveFlock(
        context: inout GraphicsContext,
        size: CGSize,
        trial: BirdFlockTrial,
        time: Double,
        enterElapsed: Double
    ) {
        let enterDur = 0.21
        let p = min(1.0, max(0.0, enterElapsed / enterDur))
        let inv = 1.0 - p
        let ease = 1.0 - inv * inv * inv
        let popScale: CGFloat = p < 1.0
            ? CGFloat(0.76 + 0.24 * ease + sin(p * .pi) * 0.045)
            : 1.0
        let vec = departingSwipeDir.unitVector
        let unit = min(size.width, size.height)
        let entryShiftX: CGFloat = p < 1.0 ? -CGFloat(vec.dx) * unit * CGFloat(0.14 * (1.0 - ease)) : 0
        let entryShiftY: CGFloat = p < 1.0 ? -CGFloat(vec.dy) * unit * CGFloat(0.14 * (1.0 - ease)) : 0

        let spread = unit * 0.78
        let baseCenter = flockCenter(for: trial, in: size)
        let dragOffset = effectiveDragOffset(at: time)

        var layer = context
        layer.opacity = p < 1.0 ? min(1.0, p * 2.4) : 1.0

        let offsets = trial.formation.relativeOffsets
        for idx in (0..<offsets.count).reversed() {
            let off = offsets[idx]
            let isTarget = (idx == 0)
            let phase = Double(trial.index) * 1.7 + Double(idx) * 0.92
            let flap = (isUITestQuiesce || reduceMotion) ? 0.18 : sin(time * 10.2 + phase)
            let bobY = (isUITestQuiesce || reduceMotion) ? CGFloat(0) : CGFloat(sin(time * 5.1 + phase) * Double(unit) * 0.0085)
            let px = baseCenter.x + CGFloat(off.dx) * spread * popScale + entryShiftX + dragOffset.width
            let py = baseCenter.y + CGFloat(off.dy) * spread * popScale + entryShiftY + dragOffset.height + bobY
            let dir = isTarget ? trial.centerDirection : trial.flankerDirection
            drawBird(
                context: &layer,
                at: CGPoint(x: px, y: py),
                radius: unit * (isTarget ? 0.088 : 0.075) * popScale,
                angle: dir.angleRadians,
                flap: flap,
                time: time,
                isCenter: isTarget
            )
        }
    }

    private func drawSunsetSky(context: inout GraphicsContext, size: CGSize, time: Double) {
        let unit = min(size.width, size.height)
        let pulse = (isUITestQuiesce || reduceMotion) ? 0.0 : sin(time * 0.95) * 0.03
        let sunCenter = CGPoint(x: size.width * 0.5, y: size.height * 0.66)
        let sunR = unit * CGFloat(0.20 + pulse * 0.18)

        // Warm layered sun glow
        let glowGrad = GraphicsContext.Shading.radialGradient(
            Gradient(colors: [
                Color(red: 1.0, green: 0.96, blue: 0.82).opacity(0.42),
                Color(red: 1.0, green: 0.84, blue: 0.58).opacity(0.16),
                Color.clear
            ]),
            center: sunCenter,
            startRadius: sunR * 0.4,
            endRadius: sunR * 2.4
        )
        context.fill(
            Path(ellipseIn: CGRect(x: sunCenter.x - sunR * 2.4, y: sunCenter.y - sunR * 2.4, width: sunR * 4.8, height: sunR * 4.8)),
            with: glowGrad
        )

        let coreRect = CGRect(x: sunCenter.x - sunR * 0.88, y: sunCenter.y - sunR * 0.88, width: sunR * 1.76, height: sunR * 1.76)
        context.fill(Path(ellipseIn: coreRect), with: .color(Color(red: 1.0, green: 0.95, blue: 0.84).opacity(0.32)))

        // Drifting layered clouds wrapped seamlessly beyond card edges
        let cloudSpecs: [(baseX: Double, y: Double, w: Double, h: Double, speed: Double, opacity: Double)] = [
            (0.12, 0.13, 0.30, 18, 0.018, 0.22),
            (0.68, 0.20, 0.26, 15, 0.013, 0.18),
            (0.38, 0.33, 0.22, 13, 0.021, 0.13),
            (0.82, 0.72, 0.32, 16, 0.015, 0.17),
            (0.18, 0.81, 0.28, 14, 0.011, 0.15)
        ]
        for spec in cloudSpecs {
            let nx = DeterministicMath.wrap(
                value: spec.baseX + time * spec.speed,
                minBound: -0.36,
                maxBound: 1.36
            )
            let w = size.width * CGFloat(spec.w)
            let h = CGFloat(spec.h)
            let cx = CGFloat(nx) * size.width
            let cy = size.height * CGFloat(spec.y)
            let color = Color.white.opacity(spec.opacity)

            let baseRect = CGRect(x: cx - w * 0.5, y: cy, width: w, height: h)
            let puffLeft = CGRect(x: cx - w * 0.32, y: cy - h * 0.45, width: w * 0.38, height: h * 1.15)
            let puffRight = CGRect(x: cx - w * 0.02, y: cy - h * 0.62, width: w * 0.42, height: h * 1.32)
            context.fill(Path(roundedRect: baseRect, cornerRadius: h * 0.5), with: .color(color))
            context.fill(Path(ellipseIn: puffLeft), with: .color(color))
            context.fill(Path(ellipseIn: puffRight), with: .color(color))
        }

        // Distant soft horizon hills at bottom edge
        var farHill = Path()
        farHill.move(to: CGPoint(x: 0, y: size.height))
        farHill.addLine(to: CGPoint(x: 0, y: size.height * 0.90))
        farHill.addQuadCurve(
            to: CGPoint(x: size.width * 0.54, y: size.height * 0.88),
            control: CGPoint(x: size.width * 0.26, y: size.height * 0.82)
        )
        farHill.addQuadCurve(
            to: CGPoint(x: size.width, y: size.height * 0.91),
            control: CGPoint(x: size.width * 0.80, y: size.height * 0.84)
        )
        farHill.addLine(to: CGPoint(x: size.width, y: size.height))
        farHill.closeSubpath()
        context.fill(farHill, with: .color(Color(red: 0.36, green: 0.16, blue: 0.32).opacity(0.32)))
    }

    private func birdSilhouettePath(radius r: CGFloat, flap: Double) -> Path {
        let f = CGFloat(flap)
        let wingSpan = r * (0.98 + f * 0.22)
        let wingSweep = r * (-0.36 - f * 0.14)
        let wingFrontCtrlY = r * (-0.56 - f * 0.08)
        let wingBackCtrlX = r * (-0.64 - f * 0.08)
        let tailSpread = r * (0.36 - f * 0.05)

        var body = Path()
        body.move(to: CGPoint(x: r * 1.12, y: 0))
        body.addQuadCurve(
            to: CGPoint(x: r * 0.22, y: -r * 0.30),
            control: CGPoint(x: r * 0.72, y: -r * 0.34)
        )
        body.addQuadCurve(
            to: CGPoint(x: wingSweep, y: -wingSpan),
            control: CGPoint(x: r * 0.06, y: wingFrontCtrlY)
        )
        body.addQuadCurve(
            to: CGPoint(x: -r * 0.48, y: -r * 0.24),
            control: CGPoint(x: wingBackCtrlX, y: -wingSpan * 0.56)
        )
        body.addLine(to: CGPoint(x: -r * 1.06, y: -tailSpread))
        body.addLine(to: CGPoint(x: -r * 0.78, y: 0))
        body.addLine(to: CGPoint(x: -r * 1.06, y: tailSpread))
        body.addLine(to: CGPoint(x: -r * 0.48, y: r * 0.24))
        body.addQuadCurve(
            to: CGPoint(x: wingSweep, y: wingSpan),
            control: CGPoint(x: wingBackCtrlX, y: wingSpan * 0.56)
        )
        body.addQuadCurve(
            to: CGPoint(x: r * 0.22, y: r * 0.30),
            control: CGPoint(x: r * 0.06, y: -wingFrontCtrlY)
        )
        body.addQuadCurve(
            to: CGPoint(x: r * 1.12, y: 0),
            control: CGPoint(x: r * 0.72, y: r * 0.34)
        )
        body.closeSubpath()
        return body
    }

    private func drawBird(
        context: inout GraphicsContext,
        at point: CGPoint,
        radius r: CGFloat,
        angle: Double,
        flap: Double,
        time: Double,
        isCenter: Bool
    ) {
        let silhouette = birdSilhouettePath(radius: r, flap: flap)

        // World-space soft drop shadow beneath each bird
        var shadowCtx = context
        shadowCtx.translateBy(x: point.x + 2, y: point.y + max(5, r * 0.26))
        shadowCtx.rotate(by: .radians(angle))
        shadowCtx.fill(silhouette, with: .color(Color(red: 0.22, green: 0.08, blue: 0.18).opacity(isCenter ? 0.28 : 0.18)))

        // Pulsing, gently rotating focus halo behind center target bird
        if isCenter {
            let haloPulse = (isUITestQuiesce || reduceMotion) ? CGFloat(1.0) : CGFloat(1.0 + sin(time * 4.2) * 0.045)
            let haloR = r * 1.44 * haloPulse
            let haloRect = CGRect(x: point.x - haloR, y: point.y - haloR, width: haloR * 2, height: haloR * 2)
            context.fill(Path(ellipseIn: haloRect), with: .color(Color.white.opacity(0.11)))

            var ringCtx = context
            ringCtx.translateBy(x: point.x, y: point.y)
            if !(isUITestQuiesce || reduceMotion) {
                ringCtx.rotate(by: .radians(time * 0.65))
            }
            let ringRect = CGRect(x: -haloR, y: -haloR, width: haloR * 2, height: haloR * 2)
            ringCtx.stroke(
                Path(ellipseIn: ringRect),
                with: .color(Color.white.opacity(0.58)),
                style: StrokeStyle(lineWidth: 2.0, lineCap: .round, dash: [6, 5])
            )
        }

        var ctx = context
        ctx.translateBy(x: point.x, y: point.y)
        ctx.rotate(by: .radians(angle))

        let topColor = isCenter
            ? Color(red: 0.19, green: 0.27, blue: 0.52)
            : Color(red: 0.30, green: 0.25, blue: 0.44).opacity(0.90)
        let botColor = isCenter
            ? Color(red: 0.09, green: 0.12, blue: 0.28)
            : Color(red: 0.18, green: 0.15, blue: 0.30).opacity(0.90)
        let bodyShading = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [topColor, botColor]),
            startPoint: CGPoint(x: r, y: -r * 0.8),
            endPoint: CGPoint(x: -r, y: r * 0.8)
        )
        ctx.fill(silhouette, with: bodyShading)

        // Subtle feathered wing-ridge specular sheen giving layered 3D plumage depth
        let sweepY = CGFloat(flap) * r * 0.28
        var featherSheen = Path()
        featherSheen.move(to: CGPoint(x: r * 0.56, y: -r * 0.14))
        featherSheen.addQuadCurve(
            to: CGPoint(x: -r * 0.42, y: -r * 0.62 - sweepY),
            control: CGPoint(x: r * 0.08, y: -r * 0.46 - sweepY * 0.5)
        )
        featherSheen.move(to: CGPoint(x: r * 0.56, y: r * 0.14))
        featherSheen.addQuadCurve(
            to: CGPoint(x: -r * 0.42, y: r * 0.62 + sweepY),
            control: CGPoint(x: r * 0.08, y: r * 0.46 + sweepY * 0.5)
        )
        ctx.stroke(
            featherSheen,
            with: .color(Color.white.opacity(isCenter ? 0.40 : 0.20)),
            style: StrokeStyle(lineWidth: max(1.1, r * 0.065), lineCap: .round)
        )

        ctx.stroke(silhouette, with: .color(Color.white.opacity(isCenter ? 0.96 : 0.48)), lineWidth: isCenter ? 2.0 : 1.1)

        // Bright beveled golden arrow-beak pointing along +x for instant direction readability
        var beak = Path()
        beak.move(to: CGPoint(x: r * 1.52, y: 0))
        beak.addLine(to: CGPoint(x: r * 0.92, y: -r * 0.25))
        beak.addLine(to: CGPoint(x: r * 0.92, y: r * 0.25))
        beak.closeSubpath()
        ctx.fill(
            beak,
            with: .linearGradient(
                Gradient(colors: [Color(hex: 0xFFE57F), ArcadeTheme.gold, Color(hex: 0xD97706)]),
                startPoint: CGPoint(x: r * 1.2, y: -r * 0.24),
                endPoint: CGPoint(x: r * 1.2, y: r * 0.24)
            )
        )
        ctx.stroke(beak, with: .color(Color.white.opacity(isCenter ? 0.78 : 0.34)), lineWidth: 0.9)

        // Expressive twin highlight eyes + golden center-bird forehead crest dot
        let eyeR = max(1.6, r * 0.088)
        let eyeRect = CGRect(x: r * 0.66 - eyeR, y: -eyeR, width: eyeR * 2, height: eyeR * 2)
        ctx.fill(Path(ellipseIn: eyeRect), with: .color(Color.white.opacity(isCenter ? 0.96 : 0.58)))
        if isCenter {
            let dotR = max(1.0, r * 0.042)
            ctx.fill(Path(ellipseIn: CGRect(x: r * 0.36 - dotR, y: -dotR, width: dotR * 2, height: dotR * 2)), with: .color(ArcadeTheme.gold.opacity(0.92)))
        }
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @GestureState private var isSwipeActive = false
    @State private var engine: EbbAndFlowEngine
    @State private var swipeHandled = false
    @State private var liveDragOffset: CGSize = .zero
    @State private var dragReleaseOrigin: CGSize = .zero
    @State private var dragReleaseTime: Double = -10.0
    @State private var departingTrial: EbbAndFlowTrial? = nil
    @State private var departingSwipeDir: CardinalDirection = .right
    @State private var departingWasCorrect: Bool = true
    @State private var transitionStartTime: Double = -10.0
    @State private var ruleSwitchTime: Double = -10.0
    @State private var ruleBadgeScale: CGFloat = 1.0
    @State private var badgePopTask: Task<Void, Never>?
    @State private var activeHintDir: CardinalDirection? = nil
    @State private var hintClearTask: Task<Void, Never>?

    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: EbbAndFlowEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        let trial = engine.currentTrial
        let isPointing = (trial.rule == .pointing)
        let ruleColor = isPointing
            ? Color(red: 0.22, green: 0.88, blue: 0.50)
            : Color(red: 1.00, green: 0.56, blue: 0.16)
        let pondTop = isPointing
            ? Color(red: 0.05, green: 0.31, blue: 0.38)
            : Color(red: 0.08, green: 0.26, blue: 0.34)
        let pondBottom = isPointing
            ? Color(red: 0.03, green: 0.19, blue: 0.27)
            : Color(red: 0.05, green: 0.16, blue: 0.24)

        let isMotionOff = isUITestQuiesce || reduceMotion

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
            .shadow(color: ruleColor.opacity(0.48), radius: 7, y: 2)
            .animation(isMotionOff ? nil : .easeInOut(duration: 0.22), value: isPointing)
            .scaleEffect(isMotionOff ? 1.0 : ruleBadgeScale)

            // Keep TimelineView running under reduceMotion so linear leaf drift remains readable for `.moving` trials.
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: isUITestQuiesce)) { _ in
                let t = isUITestQuiesce ? 0.0 : MonotonicClock.nowSeconds()
                let elapsed = isMotionOff ? 1.0 : max(0.0, t - transitionStartTime)
                let switchElapsed = isMotionOff ? 1.0 : max(0.0, t - ruleSwitchTime)

                Canvas { context, size in
                    drawPondAtmosphere(
                        context: &context,
                        size: size,
                        time: t,
                        ruleColor: ruleColor,
                        ruleSwitchElapsed: switchElapsed
                    )

                    // Exiting trial leaves glide gently off along swiped direction and dissolve
                    if let prev = departingTrial, elapsed < 0.24 {
                        drawTrialLeaves(
                            context: &context,
                            size: size,
                            trial: prev,
                            time: t,
                            transitionMode: .exiting(progress: elapsed / 0.24)
                        )
                    }

                    // Active trial leaves drifting smoothly with zero edge popping
                    drawTrialLeaves(
                        context: &context,
                        size: size,
                        trial: trial,
                        time: t,
                        transitionMode: departingTrial == nil
                            ? .steady
                            : .entering(progress: min(1.0, elapsed / 0.22))
                    )

                    if departingTrial != nil, elapsed < 0.28 {
                        BrainSwipeCanvasFX.drawSwipeBurst(
                            context: &context,
                            size: size,
                            direction: departingSwipeDir,
                            wasCorrect: departingWasCorrect,
                            elapsed: elapsed
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                LinearGradient(
                    colors: [pondTop, pondBottom],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(ruleColor.opacity(0.72), lineWidth: 2.2)
            )
            .shadow(color: Color.black.opacity(0.24), radius: 12, y: 4)
            .animation(isMotionOff ? nil : .easeInOut(duration: 0.28), value: isPointing)
            .modifier(BrainShakeEffect(animatableData: isMotionOff ? 0 : CGFloat(session.shakeTrigger)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(trial.rule.promptHint) Swipe up, down, left, or right.")
            .accessibilityIdentifier("brain.stage")

            BrainSwipeHintBar(
                accentColor: ruleColor,
                activeDirection: activeHintDir,
                lastWasCorrect: departingWasCorrect
            )
            .animation(isMotionOff ? nil : .easeOut(duration: 0.16), value: activeHintDir)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Swipe anywhere to answer")
            .accessibilityIdentifier("brain.controls")
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 14)
                .updating($isSwipeActive) { _, state, _ in
                    state = true
                }
                .onChanged { value in
                    guard !swipeHandled, session.phase == .playing else { return }
                    let dx = value.translation.width
                    let dy = value.translation.height
                    let dist = hypot(dx, dy)
                    if dist >= 20 {
                        swipeHandled = true
                        liveDragOffset = .zero
                        dragReleaseOrigin = .zero
                        let dir: CardinalDirection
                        if abs(dx) >= abs(dy) {
                            dir = dx > 0 ? .right : .left
                        } else {
                            dir = dy > 0 ? .down : .up
                        }
                        handleAnswer(dir)
                    } else if !isUITestQuiesce {
                        liveDragOffset = CGSize(
                            width: min(max(dx * 0.38, -12), 12),
                            height: min(max(dy * 0.38, -12), 12)
                        )
                    }
                }
                .onEnded { _ in
                    swipeHandled = false
                    if liveDragOffset != .zero {
                        if !isUITestQuiesce {
                            dragReleaseOrigin = liveDragOffset
                            dragReleaseTime = MonotonicClock.nowSeconds()
                        }
                        liveDragOffset = .zero
                    }
                }
        )
        .onChange(of: isSwipeActive) { _, active in
            if !active {
                swipeHandled = false
                if liveDragOffset != .zero { liveDragOffset = .zero }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                swipeHandled = false
                liveDragOffset = .zero
            }
        }
        .onChange(of: session.phase) { _, phase in
            if phase != .playing {
                swipeHandled = false
                liveDragOffset = .zero
            }
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            resetState()
        }
        .onDisappear {
            swipeHandled = false
            liveDragOffset = .zero
            hintClearTask?.cancel()
            badgePopTask?.cancel()
        }
    }

    private enum LeafTransitionMode {
        case steady
        case entering(progress: Double)
        case exiting(progress: Double)
    }

    private func resetState() {
        hintClearTask?.cancel()
        badgePopTask?.cancel()
        engine = EbbAndFlowEngine(seed: session.seed, difficulty: session.config.difficulty)
        swipeHandled = false
        liveDragOffset = .zero
        dragReleaseOrigin = .zero
        dragReleaseTime = -10.0
        departingTrial = nil
        transitionStartTime = -10.0
        ruleSwitchTime = -10.0
        ruleBadgeScale = 1.0
        activeHintDir = nil
    }

    private func effectiveDragOffset(at time: Double) -> CGSize {
        if liveDragOffset != .zero || isUITestQuiesce || reduceMotion {
            return liveDragOffset
        }
        let dt = time - dragReleaseTime
        let dur = 0.16
        guard dt >= 0.0 && dt < dur, dragReleaseOrigin != .zero else { return .zero }
        let rem = 1.0 - dt / dur
        let factor = CGFloat(rem * rem * rem)
        return CGSize(width: dragReleaseOrigin.width * factor, height: dragReleaseOrigin.height * factor)
    }

    private func handleAnswer(_ dir: CardinalDirection) {
        guard session.phase == .playing else { return }
        let previousTrial = engine.currentTrial
        let ok = engine.answer(dir)
        let ruleChanged = (engine.currentTrial.rule != previousTrial.rule)

        if !isUITestQuiesce {
            let now = MonotonicClock.nowSeconds()
            departingWasCorrect = ok
            if !reduceMotion {
                departingTrial = previousTrial
                departingSwipeDir = dir
                transitionStartTime = now
            } else {
                departingTrial = nil
            }
            activeHintDir = dir

            if ruleChanged {
                badgePopTask?.cancel()
                if reduceMotion {
                    ruleBadgeScale = 1.0
                } else {
                    ruleSwitchTime = now
                    withAnimation(.spring(response: 0.12, dampingFraction: 0.65)) {
                        ruleBadgeScale = 1.18
                    }
                    badgePopTask = Task {
                        try? await Task.sleep(nanoseconds: 90_000_000)
                        guard !Task.isCancelled else { return }
                        await MainActor.run {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.50)) {
                                ruleBadgeScale = 1.0
                            }
                        }
                    }
                }
            }

            hintClearTask?.cancel()
            hintClearTask = Task {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    activeHintDir = nil
                }
            }
        }

        if ok {
            let pts = 60 * session.streakMultiplier
            session.recordCorrect(points: pts, feedbackText: "\(previousTrial.expectedDirection.label) ✓ +\(pts)")
        } else {
            let kind = previousTrial.rule == .pointing ? "POINTED" : "MOVED"
            session.recordWrong(feedbackText: "LEAVES \(kind) \(previousTrial.expectedDirection.label)")
        }
    }

    private func drawTrialLeaves(
        context: inout GraphicsContext,
        size: CGSize,
        trial: EbbAndFlowTrial,
        time: Double,
        transitionMode: LeafTransitionMode
    ) {
        let vec = trial.movingDirection.unitVector
        let perpX = -vec.dy
        let perpY = vec.dx
        let speed = session.config.difficulty >= 2 ? 0.34 : 0.26
        let unit = min(size.width, size.height)
        let leafLen = unit * 0.122
        let isGreen = (trial.rule == .pointing)
        let wrapMin = -0.14
        let wrapMax = 1.14
        let wrapSpan = wrapMax - wrapMin
        let swipeVec = departingSwipeDir.unitVector

        var globalShiftX: CGFloat = 0
        var globalShiftY: CGFloat = 0
        var baseOpacity: Double = 1.0
        var baseScale: CGFloat = 1.0

        let dragOffset = effectiveDragOffset(at: time)

        switch transitionMode {
        case .steady:
            globalShiftX = dragOffset.width
            globalShiftY = dragOffset.height
        case .entering(let p):
            globalShiftX = dragOffset.width
            globalShiftY = dragOffset.height
            let inv = 1.0 - p
            let ease = 1.0 - inv * inv * inv
            baseOpacity = min(1.0, p * 2.0)
            baseScale = CGFloat(0.72 + 0.28 * ease)
        case .exiting(let p):
            let inv = 1.0 - p
            let ease = 1.0 - inv * inv * inv
            let push = departingWasCorrect ? 0.28 : 0.08
            globalShiftX = CGFloat(swipeVec.dx) * unit * CGFloat(push * ease)
            globalShiftY = CGFloat(swipeVec.dy) * unit * CGFloat(push * ease)
            baseOpacity = max(0.0, inv * inv)
            baseScale = CGFloat(1.0 - 0.14 * ease)
        }

        var layer = context
        layer.opacity = baseOpacity

        for (idx, leaf) in trial.leaves.enumerated() {
            let phase = Double(trial.index) * 1.9 + Double(idx) * 1.15
            // Map base coords uniformly across [-0.14, 1.14] so wrapped edges stay evenly spaced with zero pop
            let startX = wrapMin + leaf.baseX * wrapSpan
            let startY = wrapMin + leaf.baseY * wrapSpan
            let sway = (isUITestQuiesce || reduceMotion) ? 0.0 : sin(time * 2.4 + phase) * 0.017

            let nx = DeterministicMath.wrap(
                value: startX + vec.dx * time * speed * leaf.speedFactor + perpX * sway,
                minBound: wrapMin,
                maxBound: wrapMax
            )
            let ny = DeterministicMath.wrap(
                value: startY + vec.dy * time * speed * leaf.speedFactor + perpY * sway,
                minBound: wrapMin,
                maxBound: wrapMax
            )
            let pt = CGPoint(
                x: CGFloat(nx) * size.width + globalShiftX,
                y: CGFloat(ny) * size.height + globalShiftY
            )
            let flutter = (isUITestQuiesce || reduceMotion) ? 0.0 : sin(time * 3.1 + phase * 1.25) * 0.065
            let scaledLen = leafLen * CGFloat(leaf.scale) * baseScale

            drawLeafWake(
                context: &layer,
                at: pt,
                length: scaledLen,
                moveAngle: trial.movingDirection.angleRadians,
                isGreen: isGreen
            )
            drawLeaf(
                context: &layer,
                at: pt,
                length: scaledLen,
                angle: trial.pointingDirection.angleRadians + flutter,
                isGreen: isGreen
            )
        }
    }

    private func drawPondAtmosphere(
        context: inout GraphicsContext,
        size: CGSize,
        time: Double,
        ruleColor: Color,
        ruleSwitchElapsed: Double
    ) {
        let base = min(size.width, size.height)

        // Subtle underwater caustic glow pools
        let causticCenters: [(x: Double, y: Double, r: Double, speed: Double)] = [
            (0.24, 0.28, 0.34, 0.65),
            (0.76, 0.64, 0.38, 0.52),
            (0.52, 0.44, 0.30, 0.78)
        ]
        for (i, c) in causticCenters.enumerated() {
            let drift = (isUITestQuiesce || reduceMotion) ? 0.0 : sin(time * c.speed + Double(i) * 2.1) * 0.03
            let center = CGPoint(x: size.width * CGFloat(c.x + drift), y: size.height * CGFloat(c.y - drift * 0.7))
            let rad = base * CGFloat(c.r)
            let shading = GraphicsContext.Shading.radialGradient(
                Gradient(colors: [Color(red: 0.48, green: 0.96, blue: 0.92).opacity(0.075), Color.clear]),
                center: center,
                startRadius: 2,
                endRadius: rad
            )
            context.fill(
                Path(ellipseIn: CGRect(x: center.x - rad, y: center.y - rad, width: rad * 2, height: rad * 2)),
                with: shading
            )
        }

        // Four staggered expanding concentric pond ripples
        let ripplePos: [(CGFloat, CGFloat)] = [(0.26, 0.28), (0.74, 0.36), (0.34, 0.74), (0.68, 0.70)]
        for i in 0..<ripplePos.count {
            let phase = DeterministicMath.wrap(value: time * 0.19 + Double(i) * 0.25, minBound: 0.0, maxBound: 1.0)
            let r = base * CGFloat(0.08 + phase * 0.36)
            let cx = size.width * ripplePos[i].0
            let cy = size.height * ripplePos[i].1
            let rect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
            let alpha = sin(phase * .pi) * 0.14
            context.stroke(Path(ellipseIn: rect), with: .color(Color.white.opacity(alpha)), lineWidth: 1.3)
        }

        // Crisp expanding accent ring whenever the rule switches between Green & Orange
        if ruleSwitchElapsed >= 0.0 && ruleSwitchElapsed < 0.45 {
            let p = ruleSwitchElapsed / 0.45
            let inv = 1.0 - p
            let ease = 1.0 - inv * inv * inv
            let rad = base * CGFloat(0.10 + ease * 0.68)
            let cx = size.width * 0.5
            let cy = size.height * 0.5
            let rect = CGRect(x: cx - rad, y: cy - rad, width: rad * 2, height: rad * 2)
            context.stroke(
                Path(ellipseIn: rect),
                with: .color(ruleColor.opacity(inv * 0.48)),
                lineWidth: CGFloat(1.5 + inv * 3.5)
            )
        }
    }

    private func drawLeafWake(
        context: inout GraphicsContext,
        at point: CGPoint,
        length len: CGFloat,
        moveAngle: Double,
        isGreen: Bool
    ) {
        var ctx = context
        ctx.translateBy(x: point.x, y: point.y)
        ctx.rotate(by: .radians(moveAngle))

        let wakeColor = isGreen
            ? Color(red: 0.65, green: 1.00, blue: 0.90).opacity(0.20)
            : Color(red: 1.00, green: 0.88, blue: 0.68).opacity(0.24)
        var wake = Path()
        wake.move(to: CGPoint(x: -len * 0.42, y: -len * 0.22))
        wake.addQuadCurve(
            to: CGPoint(x: -len * 1.18, y: -len * 0.46),
            control: CGPoint(x: -len * 0.82, y: -len * 0.30)
        )
        wake.move(to: CGPoint(x: -len * 0.42, y: len * 0.22))
        wake.addQuadCurve(
            to: CGPoint(x: -len * 1.18, y: len * 0.46),
            control: CGPoint(x: -len * 0.82, y: len * 0.30)
        )
        ctx.stroke(wake, with: .color(wakeColor), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
    }

    private func drawLeaf(
        context: inout GraphicsContext,
        at point: CGPoint,
        length len: CGFloat,
        angle: Double,
        isGreen: Bool
    ) {
        // Pointed teardrop leaf shape along +x
        var leaf = Path()
        leaf.move(to: CGPoint(x: len * 0.72, y: 0))
        leaf.addQuadCurve(to: CGPoint(x: -len * 0.52, y: 0), control: CGPoint(x: -len * 0.04, y: -len * 0.48))
        leaf.addQuadCurve(to: CGPoint(x: len * 0.72, y: 0), control: CGPoint(x: -len * 0.04, y: len * 0.48))
        leaf.closeSubpath()

        // World-space soft shadow beneath the floating leaf
        var shadowCtx = context
        shadowCtx.translateBy(x: point.x + 2.5, y: point.y + 5.5)
        shadowCtx.rotate(by: .radians(angle))
        shadowCtx.fill(leaf, with: .color(Color.black.opacity(0.28)))

        var ctx = context
        ctx.translateBy(x: point.x, y: point.y)
        ctx.rotate(by: .radians(angle))

        // Subtle sunlit water-contact meniscus glow
        ctx.stroke(leaf, with: .color(Color.white.opacity(0.14)), lineWidth: 4.0)

        let lightFill = isGreen
            ? Color(red: 0.34, green: 0.95, blue: 0.58)
            : Color(red: 1.00, green: 0.72, blue: 0.24)
        let deepFill = isGreen
            ? Color(red: 0.12, green: 0.68, blue: 0.38)
            : Color(red: 0.92, green: 0.38, blue: 0.10)
        let border = isGreen
            ? Color(red: 0.82, green: 1.00, blue: 0.88)
            : Color(red: 1.00, green: 0.92, blue: 0.74)

        let shading = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [lightFill, deepFill]),
            startPoint: CGPoint(x: len * 0.45, y: -len * 0.42),
            endPoint: CGPoint(x: -len * 0.42, y: len * 0.44)
        )
        ctx.fill(leaf, with: shading)
        ctx.stroke(leaf, with: .color(border.opacity(0.92)), lineWidth: 1.5)

        // Central midrib + short rear stem + forward-angled side veins pointing toward tip (+x)
        var veins = Path()
        veins.move(to: CGPoint(x: -len * 0.74, y: 0))
        veins.addLine(to: CGPoint(x: len * 0.50, y: 0))

        // Rear pair of lateral veins
        veins.move(to: CGPoint(x: -len * 0.18, y: 0))
        veins.addLine(to: CGPoint(x: len * 0.04, y: -len * 0.24))
        veins.move(to: CGPoint(x: -len * 0.18, y: 0))
        veins.addLine(to: CGPoint(x: len * 0.04, y: len * 0.24))

        // Front pair of lateral veins
        veins.move(to: CGPoint(x: len * 0.14, y: 0))
        veins.addLine(to: CGPoint(x: len * 0.32, y: -len * 0.17))
        veins.move(to: CGPoint(x: len * 0.14, y: 0))
        veins.addLine(to: CGPoint(x: len * 0.32, y: len * 0.17))

        ctx.stroke(veins, with: .color(border.opacity(0.84)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))

        // Glossy specular sheen along sunlit upper lobe + morning dew-drop glint near tip
        var upperSheen = Path()
        upperSheen.move(to: CGPoint(x: len * 0.56, y: -len * 0.03))
        upperSheen.addQuadCurve(to: CGPoint(x: -len * 0.34, y: -len * 0.04), control: CGPoint(x: len * 0.05, y: -len * 0.34))
        upperSheen.addQuadCurve(to: CGPoint(x: len * 0.56, y: -len * 0.03), control: CGPoint(x: len * 0.08, y: -len * 0.14))
        upperSheen.closeSubpath()
        ctx.fill(upperSheen, with: .color(Color.white.opacity(0.22)))

        let tipDotR = max(1.9, len * 0.058)
        let tipRect = CGRect(x: len * 0.52 - tipDotR, y: -len * 0.05 - tipDotR, width: tipDotR * 2, height: tipDotR * 2)
        ctx.fill(Path(ellipseIn: tipRect), with: .color(Color.white.opacity(0.76)))
        let dewR = max(1.4, len * 0.044)
        ctx.fill(Path(ellipseIn: CGRect(x: -len * 0.06 - dewR, y: -len * 0.15 - dewR, width: dewR * 2, height: dewR * 2)), with: .color(Color.white.opacity(0.55)))
    }
}
