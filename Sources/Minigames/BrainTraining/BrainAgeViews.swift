import SwiftUI

// MARK: - 7. Low to High View (DS Brain Age Ascending Number Recall)

struct LowToHighGameView: View {
    @ObservedObject var session: BrainSessionViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var engine: LowToHighEngine
    @State private var isRevealingOutcome = false
    @State private var startPulse = false
    @State private var phaseTask: Task<Void, Never>?

    private var isMotionOff: Bool { ArcadeTheme.isUITestQuiesce || reduceMotion }

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: LowToHighEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        let totalCount = engine.sortedValues.count
        let remaining = max(0, totalCount - engine.nextIndex)
        let ink = ArcadeTheme.paperInk
        let didClearBoard = isRevealingOutcome && engine.wrongCoord == nil

        let promptIcon: String = {
            if isRevealingOutcome {
                return engine.wrongCoord == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
            }
            return engine.areNumbersHidden ? "hand.tap.fill" : "eye.fill"
        }()

        let promptText: String = {
            if isRevealingOutcome {
                if engine.wrongCoord == nil {
                    return "CLEAN 1–\(totalCount)!"
                }
                let expected = engine.nextExpectedValue ?? 1
                return expected == 1 ? "START AT 1!" : "NEXT WAS \(expected)!"
            }
            if engine.areNumbersHidden {
                let nextVal = engine.nextExpectedValue ?? totalCount
                return "FIND \(nextVal)  (\(remaining) LEFT)"
            }
            return "MEMORIZE 1–\(totalCount) — TAP 1 TO START!"
        }()

        let promptTint: Color = {
            if isRevealingOutcome {
                return engine.wrongCoord == nil
                    ? Color(hex: 0x15803D)
                    : ArcadeTheme.stampRed
            }
            return Color(hex: 0x92400E)
        }()

        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: promptIcon)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(promptTint)
                Text(promptText)
                    .font(.system(size: 12.5, weight: .bold, design: .serif))
                    .monospacedDigit()
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color(hex: 0xFCF9F1).opacity(0.94), in: Capsule())
            .overlay(Capsule().strokeBorder(promptTint.opacity(0.45), lineWidth: 1.3))
            .shadow(color: Color.black.opacity(0.06), radius: 4, y: 2)

            GeometryReader { geo in
                let gap: CGFloat = 8
                let cols = LowToHighEngine.cols
                let rows = LowToHighEngine.rows
                let framePad: CGFloat = 11
                let cellW = (geo.size.width - framePad * 2 - 8 - gap * CGFloat(cols - 1)) / CGFloat(cols)
                let cellH = (geo.size.height - framePad * 2 - 8 - gap * CGFloat(rows - 1)) / CGFloat(rows)
                let side = max(36, min(cellW, cellH, 80))

                ZStack {
                    VStack(spacing: gap) {
                        ForEach(0..<rows, id: \.self) { row in
                            HStack(spacing: gap) {
                                ForEach(0..<cols, id: \.self) { col in
                                    let coord = MatrixCoord(row: row, col: col)
                                    cellView(coord: coord, side: side)
                                }
                            }
                        }
                    }
                    .padding(framePad)
                    .background(
                        printedSheetBackdrop(rows: rows, cols: cols, side: side, gap: gap, pad: framePad)
                            .drawingGroup()
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color(hex: 0x16181D).opacity(0.18), lineWidth: 1.4)
                    )
                    .shadow(color: Color.black.opacity(0.09), radius: 8, y: 3)

                    if didClearBoard {
                        vermilionClearStamp
                            .transition(isMotionOff ? .identity : .scale(scale: 1.32).combined(with: .opacity))
                            .allowsHitTesting(false)
                    }
                }
                .brainShake(trigger: session.shakeTrigger, disabled: isMotionOff)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brain.stage")

            HStack {
                Text("BOARD #\(engine.boardIndex + 1)")
                Spacer()
                Text("RANGE: 1–\(totalCount)")
                Spacer()
                Text("PEAK: \(engine.peakCount)")
            }
            .font(.system(size: 11, weight: .black, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(ArcadeTheme.paperMuted)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color(hex: 0xFCF9F1).opacity(0.86), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.black.opacity(0.12), lineWidth: 1))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain.controls")
        }
        .onAppear {
            updateStartPulse()
        }
        .onChange(of: engine.areNumbersHidden) { _, _ in
            updateStartPulse()
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            resetEngine()
        }
        .onChange(of: session.phase) { _, newPhase in
            if newPhase != .playing {
                phaseTask?.cancel()
                phaseTask = nil
            }
        }
        .onDisappear {
            phaseTask?.cancel()
            phaseTask = nil
            startPulse = false
        }
    }

    private var vermilionClearStamp: some View {
        ZStack {
            Circle()
                .fill(Color(hex: 0xFCF9F1).opacity(0.82))
                .frame(width: 96, height: 96)
                .shadow(color: ArcadeTheme.stampRed.opacity(0.22), radius: 10, y: 3)
            Circle()
                .stroke(ArcadeTheme.stampRed, lineWidth: 5.5)
                .frame(width: 84, height: 84)
            Circle()
                .stroke(ArcadeTheme.stampRed.opacity(0.72), lineWidth: 2.2)
                .frame(width: 68, height: 68)
        }
        .rotationEffect(.degrees(-7))
        .accessibilityHidden(true)
    }

    private func printedSheetBackdrop(rows: Int, cols: Int, side: CGFloat, gap: CGFloat, pad: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(hex: 0xFCF9F1).opacity(0.84))
            Canvas { context, size in
                let lineColor = Color(hex: 0x627D9E).opacity(0.14)
                for c in 1..<cols {
                    let x = pad + CGFloat(c) * side + (CGFloat(c) - 0.5) * gap
                    var line = Path()
                    line.move(to: CGPoint(x: x, y: pad * 0.6))
                    line.addLine(to: CGPoint(x: x, y: size.height - pad * 0.6))
                    context.stroke(line, with: .color(lineColor), lineWidth: 0.9)
                }
                for r in 1..<rows {
                    let y = pad + CGFloat(r) * side + (CGFloat(r) - 0.5) * gap
                    var line = Path()
                    line.move(to: CGPoint(x: pad * 0.6, y: y))
                    line.addLine(to: CGPoint(x: size.width - pad * 0.6, y: y))
                    context.stroke(line, with: .color(lineColor), lineWidth: 0.9)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    @ViewBuilder
    private func cellView(coord: MatrixCoord, side: CGFloat) -> some View {
        if let val = engine.cellValues[coord] {
            let isRevealed = engine.revealedCoords.contains(coord)
            let isWrong = (engine.wrongCoord == coord)
            let isFlippedHidden = engine.areNumbersHidden && !isRevealed && !isRevealingOutcome && !isWrong
            let isStartTile = !engine.areNumbersHidden && !isRevealingOutcome && !isWrong && val == 1
            let canTap = session.phase == .playing && !session.isLocalEliminated && !isRevealingOutcome && !isRevealed

            let frontColors: [Color] = {
                if isWrong { return [Color(hex: 0xD12F2F), ArcadeTheme.stampRed] }
                if isRevealed { return [Color(hex: 0x1F9D55), Color(hex: 0x15803D)] }
                if !engine.areNumbersHidden { return [.white, Color(hex: 0xFAF6EC)] }
                return [Color(hex: 0xFEF3C7), Color(hex: 0xFDE68A)]
            }()

            let frontBorder: Color = {
                if isStartTile { return Color(hex: 0x92400E) }
                if isRevealed { return Color(hex: 0x14532D) }
                if isWrong { return Color(hex: 0x7F1D1D) }
                return Color(hex: 0x16181D).opacity(0.68)
            }()

            BrainTouchButton(
                accessibilityLabel: isFlippedHidden ? "Hidden box" : "Box \(val)",
                accessibilityId: "lowToHigh.cell.\(coord.row).\(coord.col)",
                isEnabled: true,
                onTouchDown: {
                    guard canTap else { return }
                    handleTap(coord)
                }
            ) { _ in
                ZStack {
                    LowToHighCardFlip(
                        progress: isFlippedHidden ? 1.0 : 0.0,
                        isMotionOff: isMotionOff
                    ) {
                        // Face-up numbered tile
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(LinearGradient(colors: frontColors, startPoint: .top, endPoint: .bottom))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(frontBorder, lineWidth: isStartTile ? 2.6 : 1.8)
                                )
                                .shadow(
                                    color: isStartTile ? Color(hex: 0x92400E).opacity(0.28) : Color.black.opacity(0.13),
                                    radius: isStartTile ? 6 : 3,
                                    y: 2
                                )

                            if isWrong {
                                Image(systemName: "xmark")
                                    .font(.system(size: side * 0.56, weight: .bold))
                                    .foregroundStyle(Color.white.opacity(0.22))
                                    .accessibilityHidden(true)
                            }

                            Text("\(val)")
                                .font(.system(size: min(30, side * 0.46), weight: .black, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(
                                    (isRevealed || isWrong)
                                        ? .white
                                        : (isStartTile ? Color(hex: 0x92400E) : ArcadeTheme.paperInk)
                                )
                        }
                    } back: {
                        // Face-down ochre tile with cross-hatch ink weave and high-contrast mark
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [Color(hex: 0xF7CD52), Color(hex: 0xE5AD1D)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .overlay(
                                    tileBackHatch
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(Color(hex: 0x78350F).opacity(0.75), lineWidth: 1.9)
                                )
                                .shadow(color: Color.black.opacity(0.14), radius: 3, y: 2)

                            Text("?")
                                .font(.system(size: min(25, side * 0.37), weight: .black, design: .rounded))
                                .foregroundStyle(Color(red: 0.25, green: 0.15, blue: 0.02).opacity(0.88))
                        }
                    }

                    if isStartTile {
                        CornerBracketsOverlay(color: Color(hex: 0x92400E), cornerLength: side * 0.20, lineWidth: 2.6)
                            .padding(-3.5)
                            .scaleEffect((!isMotionOff && startPulse) ? 1.07 : 0.99)
                            .opacity((!isMotionOff && startPulse) ? 0.95 : 0.65)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .scaleEffect(isRevealed && !isMotionOff ? 1.04 : (isWrong && !isMotionOff ? 0.93 : 1.0))
                .animation(
                    isMotionOff
                        ? nil
                        : .spring(response: 0.28, dampingFraction: 0.76).delay(isFlippedHidden ? Double(coord.row + coord.col) * 0.018 : 0),
                    value: isFlippedHidden
                )
                .animation(
                    isMotionOff ? nil : .spring(response: 0.20, dampingFraction: 0.64),
                    value: isRevealed
                )
                .frame(width: side, height: side)
            }
            .transition(isMotionOff ? .identity : .scale(scale: 0.84).combined(with: .opacity))
        } else {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color(hex: 0x16181D).opacity(0.025))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color(hex: 0x16181D).opacity(0.07), lineWidth: 0.9)
                )
                .frame(width: side, height: side)
        }
    }

    private var tileBackHatch: some View {
        Canvas { context, size in
            let step: CGFloat = 9
            var path = Path()
            var x: CGFloat = -size.height
            while x < size.width + size.height {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x + size.height, y: size.height))
                x += step
            }
            context.stroke(path, with: .color(Color(hex: 0x78350F).opacity(0.11)), lineWidth: 1)
        }
    }

    private func updateStartPulse() {
        guard !isMotionOff && !engine.areNumbersHidden else {
            startPulse = false
            return
        }
        startPulse = false
        withAnimation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true)) {
            startPulse = true
        }
    }

    private func resetEngine() {
        phaseTask?.cancel()
        phaseTask = nil
        engine = LowToHighEngine(seed: session.seed, difficulty: session.config.difficulty)
        isRevealingOutcome = false
        updateStartPulse()
    }

    private func handleTap(_ coord: MatrixCoord) {
        let res: LowToHighTapResult
        if isMotionOff {
            res = engine.tap(coord)
        } else {
            res = withAnimation(.spring(response: 0.26, dampingFraction: 0.76)) {
                engine.tap(coord)
            }
        }
        switch res {
        case .ignored:
            break
        case .correct:
            // `recordCorrect(playSound: false)` already plays the tactile key click.
            session.recordCorrect(points: 40, playSound: false)
        case .boardCleared(let count, let next):
            let bonus = count * 50
            session.recordCorrect(points: bonus, roundCompleted: true, feedbackText: "CLEAN 1–\(count)! +\(bonus) → \(next) BOXES")
            scheduleNext(delayNs: 460_000_000)
        case .wrong(_, let expected):
            let msg = expected == 1 ? "START AT 1!" : "NEXT WAS \(expected)!"
            session.recordWrong(feedbackText: msg, roundCompleted: true)
            scheduleNext(delayNs: 900_000_000)
        }
    }

    private func scheduleNext(delayNs: UInt64) {
        if isMotionOff {
            isRevealingOutcome = true
        } else {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) {
                isRevealingOutcome = true
            }
        }
        phaseTask?.cancel()
        guard !session.isLocalEliminated else { return }
        phaseTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled else { return }
            guard session.phase == .playing, !session.isLocalEliminated else { return }
            if isMotionOff {
                isRevealingOutcome = false
                engine.advanceToNextBoard()
            } else {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.80)) {
                    isRevealingOutcome = false
                    engine.advanceToNextBoard()
                }
            }
            updateStartPulse()
        }
    }
}

/// True midpoint Y-axis flip swapping front and back content precisely at 90° so the hidden glyph never mirrors.
private struct LowToHighCardFlip<Front: View, Back: View>: View, Animatable {
    var progress: Double
    let isMotionOff: Bool
    @ViewBuilder let front: () -> Front
    @ViewBuilder let back: () -> Back

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        ZStack {
            if progress < 0.5 {
                front()
            } else {
                back()
                    .rotation3DEffect(.degrees(isMotionOff ? 0 : 180), axis: (x: 0, y: 1, z: 0))
            }
        }
        .rotation3DEffect(
            .degrees(isMotionOff ? 0 : progress * 180.0),
            axis: (x: 0, y: 1, z: 0),
            perspective: 0.48
        )
    }
}

private struct CornerBracketsOverlay: View {
    let color: Color
    let cornerLength: CGFloat
    let lineWidth: CGFloat

    var body: some View {
        Canvas { context, size in
            let l = cornerLength
            let inset = lineWidth * 0.5
            let minX = inset
            let minY = inset
            let maxX = size.width - inset
            let maxY = size.height - inset

            var path = Path()
            // Top-left
            path.move(to: CGPoint(x: minX, y: minY + l))
            path.addLine(to: CGPoint(x: minX, y: minY))
            path.addLine(to: CGPoint(x: minX + l, y: minY))
            // Top-right
            path.move(to: CGPoint(x: maxX - l, y: minY))
            path.addLine(to: CGPoint(x: maxX, y: minY))
            path.addLine(to: CGPoint(x: maxX, y: minY + l))
            // Bottom-right
            path.move(to: CGPoint(x: maxX, y: maxY - l))
            path.addLine(to: CGPoint(x: maxX, y: maxY))
            path.addLine(to: CGPoint(x: maxX - l, y: maxY))
            // Bottom-left
            path.move(to: CGPoint(x: minX + l, y: maxY))
            path.addLine(to: CGPoint(x: minX, y: maxY))
            path.addLine(to: CGPoint(x: minX, y: maxY - l))

            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - 8. Head Count View (DS Brain Age Cottage Crowd Tracker)

struct HeadCountGameView: View {
    private enum RoundStage: Equatable {
        case watching
        case answering
        case revealed(actual: Int, wasCorrect: Bool)
    }

    @ObservedObject var session: BrainSessionViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var engine: HeadCountEngine
    @State private var roundStartMono: Double = MonotonicClock.nowSeconds()
    @State private var pauseBaseline: Double = 0.0
    @State private var revealStartMono: Double? = nil
    @State private var revealPauseBaseline: Double = 0.0
    @State private var stage: RoundStage = .watching
    @State private var typedInput: String = ""
    @State private var transitionTask: Task<Void, Never>?

    private var isMotionOff: Bool { ArcadeTheme.isUITestQuiesce || reduceMotion }

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: HeadCountEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    private var isAnswering: Bool {
        if case .answering = stage { return true }
        return false
    }

    private func currentRoundElapsed(now: Double) -> Double {
        let pausedDuringRound = max(0.0, session.pausedAccumulatedSeconds - pauseBaseline)
        return max(0.0, (now - roundStartMono) - pausedDuringRound)
    }

    var body: some View {
        let round = engine.currentRound
        let ink = ArcadeTheme.paperInk
        let pauseCanvas = ArcadeTheme.isUITestQuiesce
            || scenePhase != .active
            || session.phase == .readyLeadIn
            || session.phase == .finished
            || (isAnswering && reduceMotion)

        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("HOUSE #\(round.index + 1)")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color(hex: 0xC2410C), in: Capsule())

                Text(statusPrompt)
                    .font(.system(size: 12.5, weight: .bold, design: .serif))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)

                if round.usesChimney {
                    Text("CHIMNEY")
                        .font(.system(size: 11, weight: .black, design: .rounded))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(Color(hex: 0x9A3412))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color(hex: 0xEA580C).opacity(0.18), in: Capsule())
                }
            }

            // Animated DS Cottage Stage (clipped cleanly to its rounded bezel)
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: pauseCanvas)) { _ in
                let now = MonotonicClock.nowSeconds()
                let elapsed = (ArcadeTheme.isUITestQuiesce || session.phase == .readyLeadIn)
                    ? 0.25
                    : currentRoundElapsed(now: now)
                let revealElapsed: Double = {
                    guard let start = revealStartMono else { return 0.0 }
                    if isMotionOff { return 1.0 }
                    let pausedDuringReveal = max(0.0, session.pausedAccumulatedSeconds - revealPauseBaseline)
                    return max(0.0, (now - start) - pausedDuringReveal)
                }()
                Canvas { context, size in
                    drawCottageScene(
                        context: &context,
                        size: size,
                        round: round,
                        elapsed: elapsed,
                        revealElapsed: revealElapsed
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                LinearGradient(
                    colors: [Color(red: 0.81, green: 0.92, blue: 0.99), Color(red: 0.94, green: 0.96, blue: 0.89)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.black.opacity(0.18), lineWidth: 1.6))
            .shadow(color: Color.black.opacity(0.09), radius: 7, y: 3)
            .brainShake(trigger: session.shakeTrigger, disabled: isMotionOff)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Head Count cottage stage")
            .accessibilityIdentifier("brain.stage")

            // Answer readout box
            HStack(spacing: 10) {
                Text("INSIDE NOW:")
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .foregroundStyle(ArcadeTheme.paperMuted)
                Text(answerDisplayText)
                    .font(.system(size: 24, weight: .black, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(ink)
                    .frame(minWidth: 60)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(isAnswering ? Color(hex: 0xC2410C) : Color.black.opacity(0.20), lineWidth: 2)
                    )
                    .shadow(color: Color.black.opacity(0.06), radius: 3, y: 1.5)
            }

            BrainCompactNumberPad(
                idPrefix: "headCount",
                accentColor: Color(hex: 0xC2410C),
                isEnabled: session.phase == .playing && !session.isLocalEliminated && isAnswering,
                onDigit: { d in
                    guard session.phase == .playing, !session.isLocalEliminated, isAnswering else { return }
                    guard typedInput.count < 2 else { return }
                    typedInput = (typedInput == "0") ? "\(d)" : typedInput + "\(d)"
                    ArcadeFeedback.shared.playKeyClick()
                },
                onBackspace: {
                    guard session.phase == .playing, !session.isLocalEliminated, isAnswering else { return }
                    if !typedInput.isEmpty {
                        typedInput.removeLast()
                        ArcadeFeedback.shared.playKeyClick()
                    }
                },
                onSubmit: submitGuess
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brain.controls")
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            resetEngine()
        }
        .onChange(of: session.phase) { _, newPhase in
            if newPhase == .playing && !session.isLocalEliminated {
                beginWatchingCurrentRound()
            } else {
                transitionTask?.cancel()
                transitionTask = nil
            }
        }
        .onChange(of: session.pausedAccumulatedSeconds) { _, _ in
            guard stage == .watching,
                  session.phase == .playing,
                  !session.isLocalEliminated,
                  !ArcadeTheme.isUITestQuiesce else { return }
            let elapsed = currentRoundElapsed(now: MonotonicClock.nowSeconds())
            let remaining = max(0.02, engine.currentRound.totalWatchDuration - elapsed)
            scheduleWatchCompletion(afterSeconds: remaining)
        }
        .onAppear {
            if session.phase == .playing && !session.isLocalEliminated {
                beginWatchingCurrentRound()
            }
        }
        .onDisappear {
            transitionTask?.cancel()
            transitionTask = nil
        }
    }

    private var statusPrompt: String {
        switch stage {
        case .watching: return "Watch everyone enter & exit"
        case .answering: return "How many people are inside?"
        case .revealed(let actual, let ok): return ok ? "Exact! \(actual) inside!" : "Actually \(actual) inside!"
        }
    }

    private var answerDisplayText: String {
        switch stage {
        case .watching: return "…"
        case .answering: return typedInput.isEmpty ? "?" : typedInput
        case .revealed(let actual, _): return "\(actual)"
        }
    }

    private func resetEngine() {
        transitionTask?.cancel()
        transitionTask = nil
        engine = HeadCountEngine(seed: session.seed, difficulty: session.config.difficulty)
        typedInput = ""
        stage = .watching
        roundStartMono = MonotonicClock.nowSeconds()
        pauseBaseline = session.pausedAccumulatedSeconds
        revealStartMono = nil
        revealPauseBaseline = session.pausedAccumulatedSeconds
        if session.phase == .playing && !session.isLocalEliminated {
            beginWatchingCurrentRound()
        }
    }

    private func beginWatchingCurrentRound() {
        transitionTask?.cancel()
        transitionTask = nil
        typedInput = ""
        stage = .watching
        roundStartMono = MonotonicClock.nowSeconds()
        pauseBaseline = session.pausedAccumulatedSeconds
        revealStartMono = nil
        revealPauseBaseline = session.pausedAccumulatedSeconds
        guard !ArcadeTheme.isUITestQuiesce else { return }
        scheduleWatchCompletion(afterSeconds: engine.currentRound.totalWatchDuration)
    }

    private func scheduleWatchCompletion(afterSeconds seconds: Double) {
        transitionTask?.cancel()
        let waitNs = UInt64(max(0.02, seconds) * 1_000_000_000.0)
        transitionTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: waitNs)
            guard !Task.isCancelled else { return }
            guard session.phase == .playing, !session.isLocalEliminated, stage == .watching else { return }
            // Re-check against paused monotonic clock in case a solo pause just occurred during sleep.
            let remaining = engine.currentRound.totalWatchDuration - currentRoundElapsed(now: MonotonicClock.nowSeconds())
            if remaining > 0.04 {
                scheduleWatchCompletion(afterSeconds: remaining)
                return
            }
            stage = .answering
            ArcadeFeedback.shared.playTick()
        }
    }

    private func submitGuess() {
        guard session.phase == .playing, !session.isLocalEliminated, isAnswering, let val = Int(typedInput) else { return }
        let result = engine.submitAnswer(val)
        revealStartMono = MonotonicClock.nowSeconds()
        revealPauseBaseline = session.pausedAccumulatedSeconds
        stage = .revealed(actual: result.actual, wasCorrect: result.correct)
        if result.correct {
            let pts = (220 + engine.currentRound.waves.count * 35) * session.streakMultiplier
            session.recordCorrect(points: pts, roundCompleted: true, feedbackText: "EXACT \(result.actual)! +\(pts)")
        } else {
            session.recordWrong(feedbackText: "THERE WERE \(result.actual) INSIDE!", roundCompleted: true)
        }
        transitionTask?.cancel()
        guard !session.isLocalEliminated else { return }
        let revealDelayNs: UInt64 = session.usesLives ? 1_150_000_000 : 750_000_000
        transitionTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: revealDelayNs)
            guard !Task.isCancelled else { return }
            guard session.phase == .playing, !session.isLocalEliminated else { return }
            engine.advanceToNextRound()
            beginWatchingCurrentRound()
        }
    }

    private func drawCottageScene(
        context: inout GraphicsContext,
        size: CGSize,
        round: HeadCountRound,
        elapsed: Double,
        revealElapsed: Double
    ) {
        let groundY = size.height * 0.78
        let cx = size.width * 0.5
        let houseW = min(size.width * 0.46, 178)
        let houseH = min(size.height * 0.34, 96)
        let roofH = houseH * 0.46
        let ambT = isMotionOff ? 0.0 : elapsed

        // Soft upper-left morning sun glow (pure concentric radial halo, no starburst rays)
        let sunCenter = CGPoint(x: size.width * 0.14, y: size.height * 0.18)
        let sunGlowR = min(size.width, size.height) * 0.24
        context.fill(
            Path(ellipseIn: CGRect(x: sunCenter.x - sunGlowR, y: sunCenter.y - sunGlowR, width: sunGlowR * 2, height: sunGlowR * 2)),
            with: .radialGradient(
                Gradient(colors: [Color(hex: 0xFEF9C3).opacity(0.78), Color(hex: 0xFDE68A).opacity(0.24), .clear]),
                center: sunCenter,
                startRadius: 4,
                endRadius: sunGlowR
            )
        )

        // Soft drifting storybook clouds in sky above cottage
        for i in 0..<3 {
            let speed = 7.5 + Double(i) * 2.5
            let cloudX = CGFloat((Double(i) * 125.0 + ambT * speed).truncatingRemainder(dividingBy: Double(size.width + 90))) - 45
            let cloudY = size.height * CGFloat(0.14 + Double(i % 2) * 0.11)
            CharacterSpriteRenderer.drawDustPuff(
                context: &context,
                center: CGPoint(x: cloudX, y: cloudY),
                radius: CGFloat(14 + (i % 2) * 5),
                color: .white,
                alpha: 0.74
            )
        }

        // Distant soft rolling meadow mound behind cottage
        var bgHill = Path()
        bgHill.move(to: CGPoint(x: 0, y: groundY))
        bgHill.addQuadCurve(to: CGPoint(x: size.width * 0.52, y: groundY - 12), control: CGPoint(x: size.width * 0.24, y: groundY - 30))
        bgHill.addQuadCurve(to: CGPoint(x: size.width, y: groundY), control: CGPoint(x: size.width * 0.78, y: groundY - 26))
        bgHill.closeSubpath()
        context.fill(bgHill, with: .color(Color(red: 0.62, green: 0.84, blue: 0.54).opacity(0.68)))

        // Low garden picket fence flanking outer cottage yard
        let fenceColor = Color(hex: 0xFAF6EC).opacity(0.82)
        let fenceStroke = Color(red: 0.42, green: 0.46, blue: 0.36).opacity(0.45)
        let fenceH: CGFloat = 14
        let picketRanges: [ClosedRange<CGFloat>] = [
            8...(max(10, cx - houseW * 0.58)),
            (min(size.width - 10, cx + houseW * 0.58))...(size.width - 8)
        ]
        for range in picketRanges where range.upperBound - range.lowerBound >= 14 {
            let rail = CGRect(x: range.lowerBound, y: groundY - fenceH * 0.58, width: range.upperBound - range.lowerBound, height: 2.5)
            context.fill(Path(rail), with: .color(fenceColor))
            var fx = range.lowerBound + 2
            while fx <= range.upperBound - 4 {
                let picket = CGRect(x: fx, y: groundY - fenceH, width: 4.2, height: fenceH)
                context.fill(Path(roundedRect: picket, cornerRadius: 1.5), with: .color(fenceColor))
                context.stroke(Path(roundedRect: picket, cornerRadius: 1.5), with: .color(fenceStroke), lineWidth: 0.7)
                fx += 10.5
            }
        }

        // Shaded lush grass yard with highlight turf edge & stepping stones
        let grassRect = CGRect(x: 0, y: groundY, width: size.width, height: size.height - groundY)
        context.fill(
            Path(grassRect),
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.52, green: 0.82, blue: 0.44), Color(red: 0.34, green: 0.64, blue: 0.30)]),
                startPoint: CGPoint(x: cx, y: groundY),
                endPoint: CGPoint(x: cx, y: size.height)
            )
        )
        context.fill(Path(CGRect(x: 0, y: groundY, width: size.width, height: 4)), with: .color(Color(red: 0.68, green: 0.92, blue: 0.56)))
        var pathLine = Path()
        pathLine.move(to: CGPoint(x: 0, y: groundY))
        pathLine.addLine(to: CGPoint(x: size.width, y: groundY))
        context.stroke(pathLine, with: .color(Color(red: 0.24, green: 0.46, blue: 0.22)), lineWidth: 2)

        for side in [-1.0, 1.0] as [CGFloat] {
            for stepIdx in 0..<3 {
                let sx = cx + side * (houseW * 0.42 + CGFloat(stepIdx) * 16)
                let stone = CGRect(x: sx - 5.5, y: groundY + 4.5 + CGFloat(stepIdx % 2) * 2.0, width: 11, height: 4.0)
                context.fill(Path(ellipseIn: stone), with: .color(Color(hex: 0xEDE5D2).opacity(0.62)))
            }
        }

        // Subtle wildflowers along outer lawn edges
        let blossoms: [(CGFloat, Color)] = [
            (0.08, Color(hex: 0xFFE066)), (0.15, .white), (0.85, Color(hex: 0xFF8FAB)), (0.93, Color(hex: 0xFFE066))
        ]
        for (xf, col) in blossoms {
            let fx = size.width * xf
            context.fill(Path(ellipseIn: CGRect(x: fx - 2.6, y: groundY - 3.6, width: 5.2, height: 5.2)), with: .color(col))
        }

        // Compute house lift factor (`1.0` = lifted showing people inside, `0.0` = seated on ground)
        let dropEnd = round.introDuration + round.houseDropDuration
        let liftFactor: Double
        var houseSquashY: CGFloat = 1.0
        var touchdownDustProgress: Double? = nil
        if case .revealed = stage {
            let liftDuration = 0.30
            let u = min(1.0, max(0.0, revealElapsed / liftDuration))
            let inv = 1.0 - u
            liftFactor = 1.0 - inv * inv * inv
        } else if elapsed < round.introDuration {
            liftFactor = 1.0
        } else if elapsed < dropEnd {
            let p = (elapsed - round.introDuration) / max(0.01, round.houseDropDuration)
            liftFactor = 1.0 - p * p
        } else {
            liftFactor = 0.0
            let sinceLand = elapsed - dropEnd
            if !isMotionOff && sinceLand >= 0 && sinceLand < 0.34 {
                let u = sinceLand / 0.34
                houseSquashY = CGFloat(1.0 - sin(u * .pi) * 0.085 * (1.0 - u))
                touchdownDustProgress = u
            }
        }

        // Soft ground shadow under cottage
        let shW = houseW * CGFloat(1.08 - liftFactor * 0.22)
        context.fill(
            Path(ellipseIn: CGRect(x: cx - shW * 0.5, y: groundY - 4, width: shW, height: 11)),
            with: .color(Color.black.opacity(0.24 * (1.0 - liftFactor * 0.45)))
        )

        // Draw people standing inside yard when cottage is lifted (intro OR reveal)
        if liftFactor > 0.15 {
            let visibleCount: Int
            var isRevealCheer = false
            var revealOutcome: Bool? = nil
            if case .revealed(let actual, let wasOk) = stage {
                visibleCount = actual
                isRevealCheer = wasOk && !isMotionOff
                revealOutcome = wasOk
            } else {
                visibleCount = round.startCount
            }
            let perRow = min(max(1, visibleCount), 6)
            let rowsNeeded = visibleCount == 0 ? 0 : ((visibleCount - 1) / perRow + 1)
            for i in 0..<visibleCount {
                let row = i / perRow
                let col = i % perRow
                let countInRow = (row == rowsNeeded - 1) ? (visibleCount - row * perRow) : perRow
                let spacing: CGFloat = min(25, (houseW - 18) / CGFloat(max(1, countInRow)))
                let px = cx + (CGFloat(col) - CGFloat(countInRow - 1) * 0.5) * spacing
                let rowStep: CGFloat = rowsNeeded >= 3 ? 14 : 18
                let py = groundY - CGFloat(rowsNeeded - 1 - row) * rowStep
                let cheerBob: CGFloat = isRevealCheer ? CGFloat(abs(sin(ambT * 8.5 + Double(i) * 0.8)) * 4.5) : 0
                drawPerson(
                    context: &context,
                    foot: CGPoint(x: px, y: py),
                    scale: 0.94,
                    bob: cheerBob,
                    stridePhase: 0,
                    colorIndex: i,
                    facingRight: i % 2 == 0,
                    isCheering: isRevealCheer
                )
            }

            // High-contrast archival white capsule backing the vermilion yard count badge over green turf
            let badgeText = visibleCount > 0 ? "\(visibleCount)" : "0 (EMPTY)"
            let badgeColor: Color = {
                if let ok = revealOutcome {
                    return ok ? Color(hex: 0x15803D) : ArcadeTheme.stampRed
                }
                return ArcadeTheme.stampRed
            }()
            let pillCenterY = min(size.height - 15, groundY + 19)
            let pillW: CGFloat = visibleCount > 0 ? (revealOutcome != nil ? 58 : 42) : (revealOutcome != nil ? 114 : 96)
            let pillH: CGFloat = 24
            let pillRect = CGRect(x: cx - pillW * 0.5, y: pillCenterY - pillH * 0.5, width: pillW, height: pillH)
            let pillPath = Path(roundedRect: pillRect, cornerRadius: pillH * 0.5)
            context.fill(pillPath.offsetBy(dx: 0, dy: 1.5), with: .color(Color.black.opacity(0.18)))
            context.fill(pillPath, with: .color(Color(hex: 0xFAF6EC).opacity(0.94)))
            context.stroke(pillPath, with: .color(badgeColor.opacity(0.65)), lineWidth: 1.5)

            if let ok = revealOutcome {
                let markX = pillRect.minX + 14
                if ok {
                    context.stroke(
                        Path(ellipseIn: CGRect(x: markX - 4.5, y: pillCenterY - 4.5, width: 9, height: 9)),
                        with: .color(badgeColor),
                        lineWidth: 2.0
                    )
                } else {
                    var cross = Path()
                    cross.move(to: CGPoint(x: markX - 4, y: pillCenterY - 4))
                    cross.addLine(to: CGPoint(x: markX + 4, y: pillCenterY + 4))
                    cross.move(to: CGPoint(x: markX + 4, y: pillCenterY - 4))
                    cross.addLine(to: CGPoint(x: markX - 4, y: pillCenterY + 4))
                    context.stroke(cross, with: .color(badgeColor), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                }
            }

            let badge = Text(badgeText)
                .font(.system(size: visibleCount > 0 ? 14.5 : 11.5, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundColor(badgeColor)
            let textX = revealOutcome != nil ? cx + 7 : cx
            context.draw(badge, at: CGPoint(x: textX, y: pillCenterY))
        }

        // Draw moving articulated storybook people waves & detect active doorway glow
        var leftDoorActive = false
        var rightDoorActive = false
        if case .watching = stage {
            for (waveIdx, wave) in round.waves.enumerated() {
                let pStep: Double = {
                    guard wave.peopleCount > 1 else { return 0.0 }
                    if wave.portal == .chimney {
                        return min(0.17, wave.duration * 0.22)
                    }
                    return min(0.14, wave.duration * 0.18)
                }()
                let minPerPersonDur = wave.portal == .chimney ? 0.28 : 0.30
                for pIdx in 0..<wave.peopleCount {
                    let pDelay = Double(pIdx) * pStep
                    let pDur = max(minPerPersonDur, wave.duration - Double(max(0, wave.peopleCount - 1)) * pStep)
                    let t = (elapsed - (wave.startTime + pDelay)) / pDur
                    guard t >= 0.0 && t <= 1.0 else { continue }
                    let stride = t * .pi * 6.0
                    let bob = abs(sin(stride)) * 4.2
                    let cIdx = waveIdx * 3 + pIdx
                    let nearThreshold = (wave.entering && t > 0.70) || (!wave.entering && t < 0.30)

                    switch wave.portal {
                    case .leftDoor:
                        if nearThreshold { leftDoorActive = true }
                        let edgeX: CGFloat = -8
                        let doorX = cx - houseW * 0.42
                        let px = wave.entering
                            ? edgeX + (doorX - edgeX) * CGFloat(t)
                            : doorX + (edgeX - doorX) * CGFloat(t)
                        if !isMotionOff {
                            drawFootstepDust(context: &context, x: px, groundY: groundY, movingRight: wave.entering, stride: stride)
                        }
                        drawPerson(
                            context: &context,
                            foot: CGPoint(x: px, y: groundY),
                            scale: 0.96,
                            bob: CGFloat(bob),
                            stridePhase: stride,
                            colorIndex: cIdx,
                            facingRight: wave.entering,
                            isCheering: false
                        )
                    case .rightDoor:
                        if nearThreshold { rightDoorActive = true }
                        let edgeX = size.width + 8
                        let doorX = cx + houseW * 0.42
                        let px = wave.entering
                            ? edgeX + (doorX - edgeX) * CGFloat(t)
                            : doorX + (edgeX - doorX) * CGFloat(t)
                        if !isMotionOff {
                            drawFootstepDust(context: &context, x: px, groundY: groundY, movingRight: !wave.entering, stride: stride)
                        }
                        drawPerson(
                            context: &context,
                            foot: CGPoint(x: px, y: groundY),
                            scale: 0.96,
                            bob: CGFloat(bob),
                            stridePhase: stride,
                            colorIndex: cIdx,
                            facingRight: !wave.entering,
                            isCheering: false
                        )
                    case .chimney:
                        let chimX = cx + houseW * 0.24
                        let skyY: CGFloat = 4
                        let chimTopY = groundY - houseH - roofH * 0.96 + 26
                        let py = wave.entering
                            ? skyY + (chimTopY - skyY) * CGFloat(t * t)
                            : chimTopY + (skyY - chimTopY) * CGFloat(1.0 - (1.0 - t) * (1.0 - t))
                        drawPerson(
                            context: &context,
                            foot: CGPoint(x: chimX, y: py),
                            scale: 0.86,
                            bob: 0,
                            stridePhase: t * .pi * 4.0,
                            colorIndex: cIdx,
                            facingRight: true,
                            isCheering: !wave.entering
                        )
                    }
                }
            }
        }

        // Draw cozy shaded DS storybook wooden cottage on top so walkers cross behind doorways seamlessly
        let maxSafeLift = max(0, groundY - houseH - roofH - 8)
        let liftOffsetY = CGFloat(liftFactor) * min(maxSafeLift, houseH * 0.68 + 12)
        let bodyRect = CGRect(x: cx - houseW * 0.5, y: groundY - houseH - liftOffsetY, width: houseW, height: houseH)
        let houseStretchX: CGFloat = 1.0 + (1.0 - houseSquashY) * 0.7

        var hCtx = context
        hCtx.translateBy(x: cx, y: bodyRect.maxY)
        hCtx.scaleBy(x: houseStretchX, y: houseSquashY)
        hCtx.translateBy(x: -cx, y: -bodyRect.maxY)

        // Brick chimney + gentle curling chimney smoke puffs
        if round.usesChimney {
            let chimRect = CGRect(x: cx + houseW * 0.16, y: bodyRect.minY - roofH * 0.96, width: houseW * 0.16, height: roofH * 0.76)
            if !isMotionOff && liftFactor < 0.2 {
                for sIdx in 0..<2 {
                    let sp = (ambT * 0.65 + Double(sIdx) * 0.5).truncatingRemainder(dividingBy: 1.0)
                    let sx = chimRect.midX + CGFloat(sin(sp * .pi * 2.0 + Double(sIdx)) * 6.0)
                    let sy = chimRect.minY - 6 - CGFloat(sp * 22.0)
                    CharacterSpriteRenderer.drawDustPuff(
                        context: &hCtx,
                        center: CGPoint(x: sx, y: sy),
                        radius: CGFloat(4.2 + sp * 4.8),
                        color: Color.white,
                        alpha: (1.0 - sp) * 0.52
                    )
                }
            }
            hCtx.fill(
                Path(roundedRect: chimRect, cornerRadius: 3),
                with: .linearGradient(
                    Gradient(colors: [Color(red: 0.68, green: 0.31, blue: 0.23), Color(red: 0.48, green: 0.20, blue: 0.15)]),
                    startPoint: CGPoint(x: chimRect.minX, y: chimRect.midY),
                    endPoint: CGPoint(x: chimRect.maxX, y: chimRect.midY)
                )
            )
            let capRect = CGRect(x: chimRect.minX - 3, y: chimRect.minY - 2, width: chimRect.width + 6, height: 6)
            hCtx.fill(Path(roundedRect: capRect, cornerRadius: 2), with: .color(Color(red: 0.44, green: 0.18, blue: 0.14)))
            hCtx.stroke(Path(roundedRect: chimRect, cornerRadius: 3), with: .color(Color(red: 0.24, green: 0.12, blue: 0.10)), lineWidth: 2)
        }

        // Warm cream plaster cottage walls & corner timber beams
        hCtx.fill(
            Path(roundedRect: bodyRect, cornerRadius: 6),
            with: .linearGradient(
                Gradient(colors: [Color(red: 1.0, green: 0.96, blue: 0.86), Color(red: 0.92, green: 0.84, blue: 0.68)]),
                startPoint: CGPoint(x: cx, y: bodyRect.minY),
                endPoint: CGPoint(x: cx, y: bodyRect.maxY)
            )
        )
        hCtx.fill(Path(CGRect(x: bodyRect.minX + 1, y: bodyRect.minY, width: bodyRect.width - 2, height: 11)), with: .color(Color(red: 0.32, green: 0.20, blue: 0.10).opacity(0.18)))
        let beamColor = Color(red: 0.54, green: 0.34, blue: 0.18)
        hCtx.fill(Path(CGRect(x: bodyRect.minX + 1, y: bodyRect.minY + 1, width: 5, height: bodyRect.height - 2)), with: .color(beamColor.opacity(0.65)))
        hCtx.fill(Path(CGRect(x: bodyRect.maxX - 6, y: bodyRect.minY + 1, width: 5, height: bodyRect.height - 2)), with: .color(beamColor.opacity(0.65)))
        hCtx.stroke(Path(roundedRect: bodyRect, cornerRadius: 6), with: .color(Color(red: 0.26, green: 0.17, blue: 0.11)), lineWidth: 2.4)

        // Left & right arched wooden doorways with warm candlelit open glow when walkers pass through
        let doorW = houseW * 0.16
        let doorH = houseH * 0.45
        for isLeft in [true, false] {
            let isLit = isLeft ? leftDoorActive : rightDoorActive
            let dx = isLeft ? (bodyRect.minX + 8) : (bodyRect.maxX - doorW - 8)
            let dRect = CGRect(x: dx, y: bodyRect.maxY - doorH, width: doorW, height: doorH)
            let dPath = Path(roundedRect: dRect, cornerRadius: doorW * 0.45)
            if isLit {
                let spillRect = dRect.insetBy(dx: -5, dy: -4)
                hCtx.fill(
                    Path(ellipseIn: spillRect),
                    with: .radialGradient(
                        Gradient(colors: [Color(hex: 0xFDE68A).opacity(0.55), .clear]),
                        center: CGPoint(x: dRect.midX, y: dRect.midY + 4),
                        startRadius: 2,
                        endRadius: doorH * 0.72
                    )
                )
                hCtx.fill(
                    dPath,
                    with: .linearGradient(
                        Gradient(colors: [Color(hex: 0xFEF3C7), Color(hex: 0xF59E0B)]),
                        startPoint: CGPoint(x: dRect.midX, y: dRect.minY),
                        endPoint: CGPoint(x: dRect.midX, y: dRect.maxY)
                    )
                )
            } else {
                hCtx.fill(dPath, with: .color(Color(red: 0.26, green: 0.16, blue: 0.10)))
            }
            hCtx.stroke(dPath, with: .color(isLit ? Color(hex: 0x92400E) : beamColor), lineWidth: 1.6)
            if !isLit {
                let knobX = isLeft ? dRect.maxX - 5 : dRect.minX + 5
                hCtx.fill(Path(ellipseIn: CGRect(x: knobX - 1.5, y: dRect.midY + 2, width: 3, height: 3)), with: .color(Color(hex: 0xFCD34D)))
            }
        }

        // Glowing 4-pane center window + wooden sill box
        let winSide = min(houseW, houseH) * 0.34
        let winRect = CGRect(x: cx - winSide * 0.5, y: bodyRect.minY + houseH * 0.22, width: winSide, height: winSide)
        hCtx.fill(
            Path(roundedRect: winRect, cornerRadius: 5),
            with: .linearGradient(
                Gradient(colors: isAnswering
                    ? [Color(hex: 0xFEF3C7), Color(hex: 0xFDE68A)]
                    : [Color(red: 0.80, green: 0.94, blue: 1.0), Color(red: 0.52, green: 0.78, blue: 0.94)]),
                startPoint: CGPoint(x: winRect.minX, y: winRect.minY),
                endPoint: CGPoint(x: winRect.maxX, y: winRect.maxY)
            )
        )
        if !isAnswering {
            var muntin = Path()
            muntin.move(to: CGPoint(x: winRect.midX, y: winRect.minY))
            muntin.addLine(to: CGPoint(x: winRect.midX, y: winRect.maxY))
            muntin.move(to: CGPoint(x: winRect.minX, y: winRect.midY))
            muntin.addLine(to: CGPoint(x: winRect.maxX, y: winRect.midY))
            hCtx.stroke(muntin, with: .color(Color.white.opacity(0.75)), lineWidth: 1.5)
        } else {
            let qScale: CGFloat = isMotionOff ? 1.0 : CGFloat(1.0 + sin(ambT * 6.0) * 0.08)
            var qCtx = hCtx
            qCtx.translateBy(x: winRect.midX, y: winRect.midY)
            qCtx.scaleBy(x: qScale, y: qScale)
            let q = Text("?").font(.system(size: 19, weight: .black, design: .rounded)).foregroundColor(Color(hex: 0x92400E))
            qCtx.draw(q, at: .zero)
        }
        hCtx.stroke(Path(roundedRect: winRect, cornerRadius: 5), with: .color(Color(red: 0.28, green: 0.18, blue: 0.12)), lineWidth: 2.0)
        hCtx.fill(Path(roundedRect: CGRect(x: winRect.minX - 3, y: winRect.maxY - 1, width: winRect.width + 6, height: 5), cornerRadius: 2), with: .color(beamColor))

        // Pitched terracotta roof with horizontal shingle courses
        var roof = Path()
        roof.move(to: CGPoint(x: cx, y: bodyRect.minY - roofH))
        roof.addLine(to: CGPoint(x: bodyRect.maxX + 13, y: bodyRect.minY + 4))
        roof.addLine(to: CGPoint(x: bodyRect.minX - 13, y: bodyRect.minY + 4))
        roof.closeSubpath()
        hCtx.fill(
            roof,
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.92, green: 0.39, blue: 0.24), Color(red: 0.72, green: 0.24, blue: 0.14)]),
                startPoint: CGPoint(x: cx - 30, y: bodyRect.minY - roofH),
                endPoint: CGPoint(x: cx + 40, y: bodyRect.minY + 4)
            )
        )
        hCtx.drawLayer { layer in
            layer.clip(to: roof)
            for row in 1..<4 {
                let sy = bodyRect.minY - roofH + roofH * CGFloat(row) / 3.8
                var line = Path()
                line.move(to: CGPoint(x: bodyRect.minX - 14, y: sy))
                line.addLine(to: CGPoint(x: bodyRect.maxX + 14, y: sy))
                layer.stroke(line, with: .color(Color.black.opacity(0.14)), lineWidth: 1.4)
            }
        }
        hCtx.stroke(roof, with: .color(Color(red: 0.26, green: 0.11, blue: 0.08)), lineWidth: 2.4)

        // Elastic touchdown dust puffs flanking cottage base when landing
        if let u = touchdownDustProgress {
            let spread = CGFloat(u * 18.0)
            let alpha = (1.0 - u) * 0.72
            CharacterSpriteRenderer.drawDustPuff(
                context: &context,
                center: CGPoint(x: bodyRect.minX - spread, y: groundY - 2),
                radius: CGFloat(6 + u * 6),
                color: .white,
                alpha: alpha
            )
            CharacterSpriteRenderer.drawDustPuff(
                context: &context,
                center: CGPoint(x: bodyRect.maxX + spread, y: groundY - 2),
                radius: CGFloat(6 + u * 6),
                color: .white,
                alpha: alpha
            )
        }
    }

    private func drawFootstepDust(
        context: inout GraphicsContext,
        x: CGFloat,
        groundY: CGFloat,
        movingRight: Bool,
        stride: Double
    ) {
        let trailDir: CGFloat = movingRight ? -1.0 : 1.0
        let pulse = abs(cos(stride))
        guard pulse > 0.35 else { return }
        let r = CGFloat(2.0 + pulse * 2.2)
        let alpha = (pulse - 0.35) * 0.56
        let pt = CGPoint(x: x + trailDir * 8.5, y: groundY - r * 0.6)
        context.fill(
            Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)),
            with: .color(Color(hex: 0xFAF6EC).opacity(alpha))
        )
    }

    private func drawPerson(
        context: inout GraphicsContext,
        foot: CGPoint,
        scale: CGFloat,
        bob: CGFloat,
        stridePhase: Double = 0,
        colorIndex: Int = 0,
        facingRight: Bool = true,
        isCheering: Bool = false
    ) {
        let tunics: [Color] = [
            Color(hex: 0x1D4ED8),
            Color(hex: 0xBE2626),
            Color(hex: 0x15803D),
            Color(hex: 0x92400E),
            Color(hex: 0x7E22CE),
            Color(hex: 0x0E7490)
        ]
        let outline = Color(red: 0.12, green: 0.11, blue: 0.14)
        let tunic = tunics[abs(colorIndex) % tunics.count]
        let skin = Color(red: 1.0, green: 0.85, blue: 0.72)
        let dir: CGFloat = facingRight ? 1.0 : -1.0
        let swing = CGFloat(sin(stridePhase))
        let y = foot.y - bob

        let shW: CGFloat = 13 * scale * max(0.6, 1.0 - bob / 18.0)
        context.fill(
            Path(ellipseIn: CGRect(x: foot.x - shW * 0.5, y: foot.y - 2.0, width: shW, height: 4.2)),
            with: .color(Color.black.opacity(0.24))
        )

        let legLen: CGFloat = 7.0 * scale
        let hipY = y - legLen
        var leftLeg = Path()
        leftLeg.move(to: CGPoint(x: foot.x - 2.2 * scale, y: hipY))
        leftLeg.addLine(to: CGPoint(x: foot.x - (2.2 + swing * 4.2) * scale, y: y - max(0, -swing) * 2.5 * scale))
        var rightLeg = Path()
        rightLeg.move(to: CGPoint(x: foot.x + 2.2 * scale, y: hipY))
        rightLeg.addLine(to: CGPoint(x: foot.x + (2.2 + swing * 4.2) * scale, y: y - max(0, swing) * 2.5 * scale))
        context.stroke(leftLeg, with: .color(outline), style: StrokeStyle(lineWidth: 2.6 * scale, lineCap: .round))
        context.stroke(rightLeg, with: .color(outline), style: StrokeStyle(lineWidth: 2.6 * scale, lineCap: .round))

        let bodyH: CGFloat = 11.5 * scale
        let bodyW: CGFloat = 10.8 * scale
        let torso = CGRect(x: foot.x - bodyW * 0.5, y: hipY - bodyH + 1.5, width: bodyW, height: bodyH)
        context.fill(Path(roundedRect: torso, cornerRadius: bodyW * 0.42), with: .color(tunic))
        context.stroke(Path(roundedRect: torso, cornerRadius: bodyW * 0.42), with: .color(outline), lineWidth: 1.3 * scale)

        let shY = torso.minY + 3.2 * scale
        var armL = Path()
        var armR = Path()
        if isCheering {
            armL.move(to: CGPoint(x: torso.minX + 1, y: shY))
            armL.addLine(to: CGPoint(x: torso.minX - 4.5 * scale, y: shY - 6.5 * scale))
            armR.move(to: CGPoint(x: torso.maxX - 1, y: shY))
            armR.addLine(to: CGPoint(x: torso.maxX + 4.5 * scale, y: shY - 6.5 * scale))
        } else {
            armL.move(to: CGPoint(x: foot.x, y: shY))
            armL.addLine(to: CGPoint(x: foot.x - swing * 4.8 * scale, y: shY + 5.5 * scale))
            armR.move(to: CGPoint(x: foot.x, y: shY))
            armR.addLine(to: CGPoint(x: foot.x + swing * 4.8 * scale, y: shY + 5.5 * scale))
        }
        context.stroke(armL, with: .color(tunic), style: StrokeStyle(lineWidth: 2.3 * scale, lineCap: .round))
        context.stroke(armR, with: .color(tunic), style: StrokeStyle(lineWidth: 2.3 * scale, lineCap: .round))

        let headR: CGFloat = 6.2 * scale
        let headCenter = CGPoint(x: foot.x, y: torso.minY - headR * 0.88)
        let headRect = CGRect(x: headCenter.x - headR, y: headCenter.y - headR, width: headR * 2, height: headR * 2)
        context.fill(Path(ellipseIn: headRect), with: .color(skin))
        var hair = Path()
        hair.addArc(center: headCenter, radius: headR, startAngle: .degrees(190), endAngle: .degrees(350), clockwise: false)
        hair.closeSubpath()
        context.fill(hair, with: .color(outline))
        context.stroke(Path(ellipseIn: headRect), with: .color(outline), lineWidth: 1.3 * scale)
        let eyeR: CGFloat = 1.15 * scale
        context.fill(
            Path(ellipseIn: CGRect(x: headCenter.x + dir * 2.2 * scale - eyeR, y: headCenter.y + 0.5 * scale - eyeR, width: eyeR * 2, height: eyeR * 2)),
            with: .color(outline)
        )
    }
}

// MARK: - 9. Triangle Math View (DS Brain Age Layered Pyramid)

struct TriangleMathGameView: View {
    @ObservedObject var session: BrainSessionViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var engine: TriangleMathEngine
    @State private var typedInput: String = ""
    @State private var consecutiveCellMisses: Int = 0
    @State private var cursorVisible: Bool = true
    @State private var showClearFlash: Bool = false
    @State private var clearFlashTask: Task<Void, Never>?

    private var isMotionOff: Bool { ArcadeTheme.isUITestQuiesce || reduceMotion }
    private var canInteract: Bool { session.phase == .playing && !session.isLocalEliminated }

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: TriangleMathEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        let puzzle = engine.currentPuzzle
        let ink = ArcadeTheme.paperInk

        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("PUZZLE #\(puzzle.index + 1)")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color(hex: 0x1D4ED8), in: Capsule())

                Text("Solve down to the bottom tip")
                    .font(.system(size: 12.5, weight: .bold, design: .serif))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Color(hex: 0xFCF9F1).opacity(0.92), in: Capsule())
            .overlay(Capsule().strokeBorder(Color(hex: 0x1D4ED8).opacity(0.32), lineWidth: 1.2))

            GeometryReader { geo in
                let isCompactFour = puzzle.tierCount >= 4 && geo.size.height < 220
                let boxSize: CGFloat = puzzle.tierCount >= 4
                    ? (isCompactFour ? 44 : 48)
                    : (geo.size.height < 195 ? 52 : 58)
                let cellH = boxSize * 0.84
                let opWidth: CGFloat = puzzle.tierCount >= 4 ? 18 : 24
                let hGap: CGFloat = 4
                let vGap: CGFloat = puzzle.tierCount >= 4 ? (isCompactFour ? 8 : 11) : 15

                ZStack {
                    pyramidStack(
                        puzzle: puzzle,
                        boxSize: boxSize,
                        cellH: cellH,
                        opWidth: opWidth,
                        hGap: hGap,
                        vGap: vGap,
                        ink: ink
                    )
                    .id(puzzle.index)
                    .transition(
                        isMotionOff
                            ? .identity
                            : .asymmetric(
                                insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .move(edge: .leading).combined(with: .opacity)
                            )
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    Color(hex: 0xFCF9F1).opacity(0.88),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(
                            showClearFlash ? Color(hex: 0x15803D) : Color.black.opacity(0.15),
                            lineWidth: showClearFlash ? 2.8 : 1.4
                        )
                )
                .shadow(color: Color.black.opacity(0.08), radius: 7, y: 3)
                .clipped()
                .brainShake(trigger: session.shakeTrigger, disabled: isMotionOff)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain.stage")

            BrainCompactNumberPad(
                idPrefix: "triangle",
                accentColor: Color(hex: 0x1D4ED8),
                isEnabled: canInteract,
                onDigit: { d in
                    guard canInteract, typedInput.count < 3 else { return }
                    typedInput = (typedInput == "0") ? "\(d)" : typedInput + "\(d)"
                    ArcadeFeedback.shared.playKeyClick()
                },
                onBackspace: {
                    guard canInteract, !typedInput.isEmpty else { return }
                    typedInput.removeLast()
                    ArcadeFeedback.shared.playKeyClick()
                },
                onSubmit: submitCurrent
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brain.controls")
        }
        .task(id: "\(isMotionOff)-\(canInteract)") {
            guard !isMotionOff && canInteract else {
                cursorVisible = true
                return
            }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 540_000_000)
                guard !Task.isCancelled else { return }
                cursorVisible.toggle()
            }
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            clearFlashTask?.cancel()
            clearFlashTask = nil
            showClearFlash = false
            engine = TriangleMathEngine(seed: session.seed, difficulty: session.config.difficulty)
            typedInput = ""
            consecutiveCellMisses = 0
        }
        .onDisappear {
            clearFlashTask?.cancel()
            clearFlashTask = nil
        }
    }

    private func pyramidStack(
        puzzle: TrianglePuzzle,
        boxSize: CGFloat,
        cellH: CGFloat,
        opWidth: CGFloat,
        hGap: CGFloat,
        vGap: CGFloat,
        ink: Color
    ) -> some View {
        let stepX = boxSize + opWidth + hGap * 2
        let stepY = cellH + vGap

        return ZStack {
            // Angled archival ink V-connector lines linking each adjacent pair down to its result slot
            Canvas { context, size in
                let cx = size.width * 0.5
                let totalH = CGFloat(puzzle.tierCount) * cellH + CGFloat(max(0, puzzle.tierCount - 1)) * vGap
                let originY = (size.height - totalH) * 0.5

                func cellCenter(row: Int, col: Int) -> CGPoint {
                    let count = puzzle.values[row].count
                    let offset = (CGFloat(col) - CGFloat(count - 1) * 0.5) * stepX
                    return CGPoint(x: cx + offset, y: originY + CGFloat(row) * stepY + cellH * 0.5)
                }

                for r in 0..<(puzzle.tierCount - 1) {
                    for c in 0..<puzzle.operators[r].count {
                        let leftP = cellCenter(row: r, col: c)
                        let rightP = cellCenter(row: r, col: c + 1)
                        let childP = cellCenter(row: r + 1, col: c)

                        let isActivePair = (r == engine.activeRow - 1) && (c == engine.activeCol)
                        let isSolved = engine.filled.indices.contains(r + 1)
                            && engine.filled[r + 1].indices.contains(c)
                            && engine.filled[r + 1][c] != nil

                        let startY = leftP.y + cellH * 0.5 - 1
                        let endY = childP.y - cellH * 0.5 + 1
                        var vPath = Path()
                        vPath.move(to: CGPoint(x: leftP.x + boxSize * 0.10, y: startY))
                        vPath.addLine(to: CGPoint(x: childP.x, y: endY))
                        vPath.addLine(to: CGPoint(x: rightP.x - boxSize * 0.10, y: startY))

                        let strokeColor: Color = isActivePair
                            ? Color(hex: 0x1D4ED8)
                            : (isSolved ? Color(hex: 0x15803D).opacity(0.46) : ink.opacity(0.18))
                        let lineWidth: CGFloat = isActivePair ? 2.7 : (isSolved ? 2.0 : 1.5)
                        context.stroke(
                            vPath,
                            with: .color(strokeColor),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                        )

                        if isActivePair {
                            var tip = Path()
                            tip.move(to: CGPoint(x: childP.x, y: endY + 1))
                            tip.addLine(to: CGPoint(x: childP.x - 4.5, y: endY - 5.5))
                            tip.addLine(to: CGPoint(x: childP.x + 4.5, y: endY - 5.5))
                            tip.closeSubpath()
                            context.fill(tip, with: .color(Color(hex: 0x1D4ED8)))
                        }
                    }
                }
            }
            .allowsHitTesting(false)

            VStack(spacing: vGap) {
                ForEach(0..<puzzle.tierCount, id: \.self) { r in
                    HStack(spacing: hGap) {
                        ForEach(0..<puzzle.values[r].count, id: \.self) { c in
                            pyramidCell(row: r, col: c, width: boxSize, height: cellH, isTip: r == puzzle.tierCount - 1)
                            if c < puzzle.values[r].count - 1 {
                                let op = puzzle.operators[r][c]
                                let isActivePair = (r == engine.activeRow - 1) && (c == engine.activeCol)
                                Text(op.rawValue)
                                    .font(.system(size: puzzle.tierCount >= 4 ? 17 : 21, weight: .black, design: .rounded))
                                    .foregroundStyle(isActivePair ? Color(hex: 0x1D4ED8) : ink.opacity(0.55))
                                    .frame(width: opWidth)
                            }
                        }
                    }
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 10)
        }
    }

    private func pyramidCell(row: Int, col: Int, width: CGFloat, height: CGFloat, isTip: Bool) -> some View {
        let isGiven = (row == 0)
        let isActive = (row == engine.activeRow && col == engine.activeCol)
        let isParentOfActive = (row == engine.activeRow - 1) && (col == engine.activeCol || col == engine.activeCol + 1)
        let filledVal = engine.filled[row][col]

        let bg: Color = {
            if isActive { return Color(hex: 0xDBEAFE) }
            if isParentOfActive { return Color(hex: 0xFEF3C7) }
            if isGiven { return .white }
            if filledVal != nil { return Color(hex: 0xDCFCE7) }
            return isTip ? Color(hex: 0xF5EFE0) : Color(hex: 0xF1ECE1)
        }()

        let border: Color = {
            if isActive { return Color(hex: 0x1D4ED8) }
            if isParentOfActive { return Color(hex: 0x92400E) }
            if filledVal != nil { return Color(hex: 0x15803D).opacity(0.60) }
            if isTip { return Color(hex: 0x1D4ED8).opacity(0.42) }
            return Color.black.opacity(0.24)
        }()

        return ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(bg)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(border, lineWidth: isActive ? 2.8 : (isTip ? 2.0 : 1.5))
                )
                .shadow(
                    color: isActive ? Color(hex: 0x1D4ED8).opacity(0.18) : Color.black.opacity(0.06),
                    radius: isActive ? 5 : 2,
                    y: 1.5
                )

            if let v = filledVal {
                Text("\(v)")
                    .font(.system(size: width * 0.42, weight: .black, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.paperInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            } else if isActive {
                if typedInput.isEmpty {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(Color(hex: 0x1D4ED8))
                        .frame(width: 2.6, height: height * 0.50)
                        .opacity(cursorVisible ? 0.90 : 0.14)
                } else {
                    Text(typedInput)
                        .font(.system(size: width * 0.42, weight: .black, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color(hex: 0x1D4ED8))
                        .lineLimit(1)
                        .minimumScaleFactor(0.62)
                }
            }
        }
        .frame(width: width, height: height)
        .scaleEffect(isActive && !isMotionOff ? 1.04 : 1.0)
        .animation(isMotionOff ? nil : .spring(response: 0.20, dampingFraction: 0.72), value: isActive)
    }

    private func submitCurrent() {
        guard canInteract, let val = Int(typedInput) else { return }
        let activeR = engine.activeRow
        let activeC = engine.activeCol
        let puzzleSnapshot = engine.currentPuzzle
        typedInput = ""

        let res: TriangleSubmitResult
        if isMotionOff {
            res = engine.submit(val)
        } else {
            res = withAnimation(.spring(response: 0.26, dampingFraction: 0.80)) {
                engine.submit(val)
            }
        }

        switch res {
        case .cellCorrect:
            consecutiveCellMisses = 0
            session.recordCorrect(points: 45, playSound: false)
        case .puzzleCleared:
            consecutiveCellMisses = 0
            let pts = 160 * session.streakMultiplier
            session.recordCorrect(points: pts, roundCompleted: true, feedbackText: "PYRAMID SOLVED! +\(pts)")
            triggerClearFlash()
        case .wrong(let expected):
            consecutiveCellMisses += 1
            if activeR >= 1,
               puzzleSnapshot.values[activeR - 1].indices.contains(activeC + 1),
               puzzleSnapshot.operators[activeR - 1].indices.contains(activeC) {
                let a = puzzleSnapshot.values[activeR - 1][activeC]
                let b = puzzleSnapshot.values[activeR - 1][activeC + 1]
                let op = puzzleSnapshot.operators[activeR - 1][activeC]
                let message = consecutiveCellMisses >= 2
                    ? "\(a) \(op.rawValue) \(b) = \(expected)"
                    : "CHECK \(a) \(op.rawValue) \(b)!"
                session.recordWrong(feedbackText: message)
            } else {
                session.recordWrong(feedbackText: consecutiveCellMisses >= 2 ? "ANSWER: \(expected)" : "TRY AGAIN!")
            }
        }
    }

    private func triggerClearFlash() {
        guard !isMotionOff else { return }
        clearFlashTask?.cancel()
        showClearFlash = true
        clearFlashTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 260_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.16)) {
                showClearFlash = false
            }
        }
    }
}

// MARK: - 10. Connect Maze View (DS Brain Age A-1-B-2-C-3 Trail Making)

struct ConnectMazeGameView: View {
    @ObservedObject var session: BrainSessionViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @GestureState private var isDragging: Bool = false
    @State private var engine: ConnectMazeEngine
    @State private var dragPoint: CGPoint? = nil
    @State private var dragStartPoint: CGPoint? = nil
    @State private var hasExceededTapSlop: Bool = false
    @State private var penalizedTouchDown: Bool = false
    @State private var awaitingLiftAfterClear: Bool = false
    @State private var wrongFlashNodeId: Int? = nil
    @State private var grazeDeflectNodeId: Int? = nil
    @State private var clearedTrailPoints: [CGPoint] = []
    @State private var clearedTrailOpacity: Double = 0.0
    @State private var wrongFlashTask: Task<Void, Never>?
    @State private var grazeFlashTask: Task<Void, Never>?
    @State private var clearSnapshotTask: Task<Void, Never>?

    private var isMotionOff: Bool { ArcadeTheme.isUITestQuiesce || reduceMotion }
    private var canInteract: Bool { session.phase == .playing && !session.isLocalEliminated }

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: ConnectMazeEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        let ink = ArcadeTheme.paperInk
        let nextLabel = engine.expectedNode?.label ?? ""

        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("DRAG OR TAP:")
                    .font(.system(size: 11, weight: .black, design: .rounded))
                    .foregroundStyle(ArcadeTheme.paperMuted)
                    .lineLimit(1)
                Text("A → 1 → B → 2 …")
                    .font(.system(size: 12, weight: .black, design: .monospaced))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Spacer(minLength: 4)
                if engine.difficulty >= 2 {
                    Text("HARD")
                        .font(.system(size: 11, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color(hex: 0x9D174D), in: Capsule())
                        .fixedSize(horizontal: true, vertical: false)
                } else {
                    HStack(spacing: 4) {
                        Text("NEXT")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.90))
                        Text(nextLabel)
                            .font(.system(size: 13.5, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color(hex: 0xBE185D), in: Capsule())
                    .fixedSize(horizontal: true, vertical: false)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color(hex: 0xFCF9F1).opacity(0.92), in: Capsule())
            .overlay(Capsule().strokeBorder(Color(hex: 0xBE185D).opacity(0.32), lineWidth: 1.3))

            GeometryReader { geo in
                let size = geo.size
                let rows = max(3, (engine.nodes.count + 3) / 4)
                let maxByCol = size.width * 0.1476 * 0.445
                let maxByRow = size.height * (0.76 * 0.80 / CGFloat(rows)) * 0.445
                let nodeRadius = max(14, min(23, size.width * 0.064, maxByCol, maxByRow))

                ZStack {
                    if clearedTrailPoints.count >= 2 {
                        Path { ghost in
                            for (i, pt) in clearedTrailPoints.enumerated() {
                                if i == 0 { ghost.move(to: pt) } else { ghost.addLine(to: pt) }
                            }
                        }
                        .stroke(
                            Color(hex: 0x15803D).opacity(0.65),
                            style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round)
                        )
                        .opacity(clearedTrailOpacity)
                        .allowsHitTesting(false)
                    }

                    // Completed fountain-pen trail, midpoint direction chevrons, live dashed leader & ink nib dot
                    Canvas { context, canvasSize in

                        let visited = engine.visitedNodes
                        if visited.count >= 2 {
                            var trail = Path()
                            var points: [CGPoint] = []
                            points.reserveCapacity(visited.count)
                            for (i, node) in visited.enumerated() {
                                let pt = CGPoint(x: CGFloat(node.normX) * canvasSize.width, y: CGFloat(node.normY) * canvasSize.height)
                                points.append(pt)
                                if i == 0 { trail.move(to: pt) } else { trail.addLine(to: pt) }
                            }
                            context.stroke(
                                trail,
                                with: .color(Color(hex: 0xBE185D).opacity(0.22)),
                                style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round)
                            )
                            context.stroke(
                                trail,
                                with: .color(Color(hex: 0xBE185D)),
                                style: StrokeStyle(lineWidth: 4.0, lineCap: .round, lineJoin: .round)
                            )

                            // Directional mini trail arrows on segments long enough to clear node rims
                            let arrowSize: CGFloat = 5.2
                            for i in 0..<(points.count - 1) {
                                let a = points[i]
                                let b = points[i + 1]
                                let dx = b.x - a.x
                                let dy = b.y - a.y
                                let dist = hypot(dx, dy)
                                guard dist > nodeRadius * 2.25 else { continue }
                                let mid = CGPoint(x: (a.x + b.x) * 0.5, y: (a.y + b.y) * 0.5)
                                let angle = atan2(dy, dx)
                                var chevCtx = context
                                chevCtx.translateBy(x: mid.x, y: mid.y)
                                chevCtx.rotate(by: .radians(angle))
                                var arrow = Path()
                                arrow.move(to: CGPoint(x: -arrowSize * 0.65, y: -arrowSize * 0.72))
                                arrow.addLine(to: CGPoint(x: arrowSize * 0.72, y: 0))
                                arrow.addLine(to: CGPoint(x: -arrowSize * 0.65, y: arrowSize * 0.72))
                                chevCtx.stroke(
                                    arrow,
                                    with: .color(Color(hex: 0xFCF9F1).opacity(0.95)),
                                    style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)
                                )
                            }
                        }

                        if let finger = dragPoint {
                            if let last = visited.last {
                                var live = Path()
                                live.move(to: CGPoint(x: CGFloat(last.normX) * canvasSize.width, y: CGFloat(last.normY) * canvasSize.height))
                                live.addLine(to: finger)
                                context.stroke(
                                    live,
                                    with: .color(Color(hex: 0xBE185D).opacity(0.55)),
                                    style: StrokeStyle(lineWidth: 3.2, lineCap: .round, dash: [6, 5])
                                )
                            }
                            let haloR: CGFloat = 8.5
                            let nibR: CGFloat = 4.0
                            context.fill(
                                Path(ellipseIn: CGRect(x: finger.x - haloR, y: finger.y - haloR, width: haloR * 2, height: haloR * 2)),
                                with: .color(Color(hex: 0xBE185D).opacity(0.22))
                            )
                            context.fill(
                                Path(ellipseIn: CGRect(x: finger.x - nibR, y: finger.y - nibR, width: nibR * 2, height: nibR * 2)),
                                with: .color(Color(hex: 0x9D174D))
                            )
                        }
                    }
                    .allowsHitTesting(false)

                    // Scattered trail nodes: circles with navy double-rim for letters, rounded squares for numbers
                    ForEach(engine.nodes) { node in
                        let isVisited = node.id < engine.nextOrderIndex
                        let isWrong = (wrongFlashNodeId == node.id)
                        let isGrazed = (grazeDeflectNodeId == node.id)
                        let isStartHint = (engine.nextOrderIndex == 0 && node.id == 0)
                        let px = CGFloat(node.normX) * size.width
                        let py = CGFloat(node.normY) * size.height

                        mazeNodeView(
                            node: node,
                            radius: nodeRadius,
                            isVisited: isVisited,
                            isWrong: isWrong,
                            isGrazed: isGrazed,
                            isStartHint: isStartHint
                        )
                        .frame(width: nodeRadius * 2, height: nodeRadius * 2)
                        .scaleEffect(
                            isMotionOff ? 1.0 : (isVisited ? 0.94 : (isStartHint ? 1.07 : (isGrazed ? 1.04 : 1.0)))
                        )
                        .animation(isMotionOff ? nil : .spring(response: 0.20, dampingFraction: 0.70), value: isVisited)
                        .position(x: px, y: py)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(node.isLetter ? "Letter" : "Number") \(node.label)")
                        .accessibilityValue(isVisited ? "Connected" : "Not connected")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction {
                            handleDirectNodeVisit(node.id, in: size)
                        }
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .updating($isDragging) { _, state, _ in
                            state = true
                        }
                        .onChanged { value in
                            guard canInteract, !awaitingLiftAfterClear else { return }
                            let location = value.location
                            dragPoint = location
                            if let start = dragStartPoint {
                                if !hasExceededTapSlop && hypot(location.x - start.x, location.y - start.y) >= 6.0 {
                                    hasExceededTapSlop = true
                                }
                            } else {
                                dragStartPoint = location
                                hasExceededTapSlop = false
                                penalizedTouchDown = false
                            }
                            processPointer(at: location, in: size, nodeRadius: nodeRadius, isContinuousDrag: hasExceededTapSlop)
                        }
                        .onEnded { _ in
                            clearGestureTracking()
                        }
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: 0xFAF6EC).opacity(0.92), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.black.opacity(0.16), lineWidth: 1.5))
            .shadow(color: Color.black.opacity(0.08), radius: 7, y: 3)
            .brainShake(trigger: session.shakeTrigger, disabled: isMotionOff)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Connect Maze trail board")
            .accessibilityIdentifier("brain.stage")

            HStack {
                Text("MAZE #\(engine.boardIndex + 1)")
                Spacer()
                Text("LINKED \(engine.nextOrderIndex)/\(engine.nodes.count)")
            }
            .font(.system(size: 11, weight: .black, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(ArcadeTheme.paperMuted)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color(hex: 0xFCF9F1).opacity(0.88), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.black.opacity(0.12), lineWidth: 1))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain.controls")
        }
        .onChange(of: isDragging) { _, active in
            if !active {
                clearGestureTracking()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active {
                clearGestureTracking()
            }
        }
        .onChange(of: session.phase) { _, newPhase in
            if newPhase != .playing {
                clearGestureTracking()
            }
        }
        .onChange(of: session.isLocalEliminated) { _, eliminated in
            if eliminated {
                clearGestureTracking()
            }
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            resetEngine()
        }
        .onDisappear {
            wrongFlashTask?.cancel()
            grazeFlashTask?.cancel()
            clearSnapshotTask?.cancel()
            clearGestureTracking()
        }
    }

    @ViewBuilder
    private func mazeNodeView(
        node: ConnectMazeNode,
        radius: CGFloat,
        isVisited: Bool,
        isWrong: Bool,
        isGrazed: Bool,
        isStartHint: Bool
    ) -> some View {
        let fill: Color = {
            if isWrong { return ArcadeTheme.stampRed }
            if isVisited { return Color(hex: 0xBE185D) }
            if isGrazed { return Color(hex: 0xFEF3C7) }
            return node.isLetter ? .white : Color(hex: 0xF7F1E3)
        }()

        let border: Color = {
            if isWrong { return Color(hex: 0x7F1D1D) }
            if isGrazed { return Color(hex: 0xD97706) }
            if isStartHint { return Color(hex: 0xBE185D) }
            if isVisited { return .white }
            return node.isLetter ? Color(hex: 0x1D3557) : ArcadeTheme.paperInk
        }()

        let lineW: CGFloat = isStartHint ? 3.0 : (isGrazed ? 2.4 : 1.9)
        let labelColor: Color = (isVisited || isWrong)
            ? .white
            : (node.isLetter ? Color(hex: 0x1D3557) : ArcadeTheme.paperInk)

        ZStack {
            if node.isLetter {
                Circle()
                    .fill(fill)
                    .overlay(Circle().strokeBorder(border, lineWidth: lineW))
                    .overlay(
                        Circle()
                            .inset(by: 3.2)
                            .strokeBorder(border.opacity(isVisited || isWrong ? 0.32 : 0.24), lineWidth: 0.9)
                    )
                    .shadow(color: Color.black.opacity(0.14), radius: 3, y: 1.5)
            } else {
                let corner = radius * 0.56
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(fill)
                    .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(border, lineWidth: lineW))
                    .shadow(color: Color.black.opacity(0.14), radius: 3, y: 1.5)
            }

            Text(node.label)
                .font(.system(size: radius * 0.84, weight: .black, design: node.isLetter ? .serif : .rounded))
                .monospacedDigit()
                .foregroundStyle(labelColor)
        }
    }

    private func clearGestureTracking() {
        dragPoint = nil
        dragStartPoint = nil
        hasExceededTapSlop = false
        penalizedTouchDown = false
        awaitingLiftAfterClear = false
    }

    private func resetEngine() {
        wrongFlashTask?.cancel()
        grazeFlashTask?.cancel()
        clearSnapshotTask?.cancel()
        engine = ConnectMazeEngine(seed: session.seed, difficulty: session.config.difficulty)
        wrongFlashNodeId = nil
        grazeDeflectNodeId = nil
        clearedTrailPoints = []
        clearedTrailOpacity = 0.0
        clearGestureTracking()
    }

    private func processPointer(at point: CGPoint, in size: CGSize, nodeRadius: CGFloat, isContinuousDrag: Bool) {
        if isContinuousDrag {
            // While dragging continuously, generously capture the expected node and deflect decoy grazes softly.
            if let expected = engine.expectedNode {
                let ex = CGFloat(expected.normX) * size.width
                let ey = CGFloat(expected.normY) * size.height
                if hypot(point.x - ex, point.y - ey) <= max(24, nodeRadius * 1.28) {
                    applyVisit(nodeId: expected.id, in: size)
                    return
                }
            }
            if let grazed = closestUnvisitedNode(at: point, in: size, hitRadius: nodeRadius * 1.02),
               grazed.id != engine.expectedNode?.id {
                flashGrazeDeflection(nodeId: grazed.id)
            }
            return
        }

        // Initial touch-down acts as a precise direct tap with wrong-node enforcement.
        guard !penalizedTouchDown else { return }
        guard let hit = closestUnvisitedNode(at: point, in: size, hitRadius: max(22, nodeRadius * 1.24)) else { return }
        if hit.id == wrongFlashNodeId { return }
        if hit.id != engine.expectedNode?.id {
            penalizedTouchDown = true
        }
        applyVisit(nodeId: hit.id, in: size)
    }

    private func handleDirectNodeVisit(_ nodeId: Int, in size: CGSize) {
        guard canInteract else { return }
        applyVisit(nodeId: nodeId, in: size)
    }

    private func closestUnvisitedNode(at point: CGPoint, in size: CGSize, hitRadius: CGFloat) -> ConnectMazeNode? {
        var closest: (node: ConnectMazeNode, dist: CGFloat)? = nil
        for node in engine.nodes where node.id >= engine.nextOrderIndex {
            let nx = CGFloat(node.normX) * size.width
            let ny = CGFloat(node.normY) * size.height
            let d = hypot(point.x - nx, point.y - ny)
            if d <= hitRadius {
                if let best = closest {
                    if d < best.dist { closest = (node, d) }
                } else {
                    closest = (node, d)
                }
            }
        }
        return closest?.node
    }

    private func flashGrazeDeflection(nodeId: Int) {
        guard grazeDeflectNodeId != nodeId else { return }
        grazeDeflectNodeId = nodeId
        grazeFlashTask?.cancel()
        grazeFlashTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled else { return }
            if grazeDeflectNodeId == nodeId {
                grazeDeflectNodeId = nil
            }
        }
    }

    private func applyVisit(nodeId: Int, in size: CGSize) {
        let res = engine.visit(nodeId: nodeId)
        switch res {
        case .ignored:
            break
        case .advanced:
            wrongFlashNodeId = nil
            grazeDeflectNodeId = nil
            session.recordCorrect(points: 30, playSound: false)
        case .boardCleared(let pairs, _):
            if !isMotionOff {
                clearedTrailPoints = engine.nodes.map {
                    CGPoint(x: CGFloat($0.normX) * size.width, y: CGFloat($0.normY) * size.height)
                }
                clearedTrailOpacity = 1.0
                clearSnapshotTask?.cancel()
                clearSnapshotTask = Task { @MainActor in
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeOut(duration: 0.30)) {
                        clearedTrailOpacity = 0.0
                    }
                    try? await Task.sleep(nanoseconds: 320_000_000)
                    guard !Task.isCancelled else { return }
                    clearedTrailPoints = []
                }
            }
            wrongFlashNodeId = nil
            grazeDeflectNodeId = nil
            dragPoint = nil
            awaitingLiftAfterClear = true
            let bonus = pairs * 45
            session.recordCorrect(points: bonus, roundCompleted: true, feedbackText: "MAZE CLEARED! +\(bonus)")
            engine.advanceToNextBoard()
        case .wrong(_, let expected):
            wrongFlashNodeId = nodeId
            grazeDeflectNodeId = nil
            session.recordWrong(feedbackText: engine.difficulty >= 2 ? "WRONG ORDER!" : "FIND \(expected) NEXT!")
            wrongFlashTask?.cancel()
            wrongFlashTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 420_000_000)
                guard !Task.isCancelled else { return }
                wrongFlashNodeId = nil
            }
        }
    }
}

// MARK: - 11. Number Cruncher View (DS Brain Age Animated Counting)

struct NumberCruncherGameView: View {
    @ObservedObject var session: BrainSessionViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var engine: NumberCruncherEngine
    @State private var trialStartMono: Double = MonotonicClock.nowSeconds()
    @State private var answerFlashColor: Color? = nil
    @State private var flashTask: Task<Void, Never>?

    private var isMotionOff: Bool { ArcadeTheme.isUITestQuiesce || reduceMotion }
    private var canInteract: Bool { session.phase == .playing && !session.isLocalEliminated }

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: NumberCruncherEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    private func queryIcon(for query: CruncherQuery) -> String {
        switch query {
        case .countColor: return "paintpalette.fill"
        case .countValue: return "number.circle.fill"
        case .countMotion: return "arrow.triangle.2.circlepath"
        case .highestValue: return "arrow.up.to.line"
        }
    }

    var body: some View {
        let trial = engine.currentTrial
        let symbolBaseFont: CGFloat = 38
        let pauseCanvas = ArcadeTheme.isUITestQuiesce || scenePhase != .active || session.phase == .finished

        VStack(spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: queryIcon(for: trial.query))
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white.opacity(0.92))
                Text(trial.query.promptText)
                    .font(.system(size: 15.5, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity)
            .background(Color(hex: 0x0F4C5C), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.10), radius: 5, y: 2)

            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: pauseCanvas)) { _ in
                let rawT = max(0.0, MonotonicClock.nowSeconds() - trialStartMono)
                let t = ArcadeTheme.isUITestQuiesce ? 0.0 : (reduceMotion ? rawT * 0.35 : rawT)

                Canvas { context, size in
                    drawArchivalSlateMarks(context: &context, size: size)

                    let targetBaseFont = max(22, min(size.width, size.height) * 0.108)
                    let baseScale = targetBaseFont / symbolBaseFont
                    let cellW = size.width * 0.24
                    let cellH = size.height * 0.233
                    let slideAmpX = min(12.0, cellW * 0.17)
                    let slideAmpY = min(7.0, cellH * 0.14)

                    for item in trial.items {
                        guard let resolved = context.resolveSymbol(id: item.id) else { continue }
                        var px = CGFloat(item.normX) * size.width
                        var py = CGFloat(item.normY) * size.height
                        var angle: Double = 0.0
                        var scale = CGFloat(item.fontScale) * baseScale

                        switch item.motion {
                        case .still:
                            break
                        case .sliding:
                            px += CGFloat(sin(t * 3.8 + item.phase)) * slideAmpX
                            py += CGFloat(cos(t * 2.6 + item.phase)) * slideAmpY
                        case .spinning:
                            angle = t * 3.4 + item.phase
                        case .pulsing:
                            scale *= CGFloat(0.76 + 0.40 * abs(sin(t * 4.2 + item.phase)))
                        }

                        var ctx = context
                        ctx.translateBy(x: px, y: py)
                        if angle != 0 {
                            ctx.rotate(by: .radians(angle))
                        }
                        ctx.scaleBy(x: scale, y: scale)
                        ctx.draw(resolved, at: .zero)
                    }
                } symbols: {
                    ForEach(trial.items) { item in
                        cruncherDigitSymbol(for: item, baseFont: symbolBaseFont)
                            .tag(item.id)
                    }
                }
                .id(trial.index)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: 0xFCF9F1).opacity(0.96))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(
                        answerFlashColor ?? Color(hex: 0x0F4C5C).opacity(0.26),
                        lineWidth: answerFlashColor != nil ? 2.8 : 1.7
                    )
            )
            .shadow(color: Color.black.opacity(0.08), radius: 7, y: 3)
            .brainShake(trigger: session.shakeTrigger, disabled: isMotionOff)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(trial.query.promptText)
            .accessibilityIdentifier("brain.stage")

            // Instant 1-tap 0-9 strip
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(0..<5, id: \.self) { digit in
                        quickDigitButton(digit)
                    }
                }
                HStack(spacing: 6) {
                    ForEach(5..<10, id: \.self) { digit in
                        quickDigitButton(digit)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brain.controls")
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            flashTask?.cancel()
            flashTask = nil
            answerFlashColor = nil
            engine = NumberCruncherEngine(seed: session.seed, difficulty: session.config.difficulty)
            trialStartMono = MonotonicClock.nowSeconds()
        }
        .onDisappear {
            flashTask?.cancel()
            flashTask = nil
        }
    }

    private func drawArchivalSlateMarks(context: inout GraphicsContext, size: CGSize) {
        let dotColor = Color(hex: 0x627D9E).opacity(0.14)
        for r in 0..<4 {
            let y = size.height * CGFloat(0.15 + Double(r) * 0.233)
            for c in 0..<4 {
                let x = size.width * CGFloat(0.14 + Double(c) * 0.24)
                context.fill(Path(ellipseIn: CGRect(x: x - 1.3, y: y - 1.3, width: 2.6, height: 2.6)), with: .color(dotColor))
            }
        }
        let m: CGFloat = 12
        let len: CGFloat = 11
        var corners = Path()
        corners.move(to: CGPoint(x: m, y: m + len))
        corners.addLine(to: CGPoint(x: m, y: m))
        corners.addLine(to: CGPoint(x: m + len, y: m))
        corners.move(to: CGPoint(x: size.width - m - len, y: m))
        corners.addLine(to: CGPoint(x: size.width - m, y: m))
        corners.addLine(to: CGPoint(x: size.width - m, y: m + len))
        corners.move(to: CGPoint(x: size.width - m, y: size.height - m - len))
        corners.addLine(to: CGPoint(x: size.width - m, y: size.height - m))
        corners.addLine(to: CGPoint(x: size.width - m - len, y: size.height - m))
        corners.move(to: CGPoint(x: m + len, y: size.height - m))
        corners.addLine(to: CGPoint(x: m, y: size.height - m))
        corners.addLine(to: CGPoint(x: m, y: size.height - m - len))
        context.stroke(
            corners,
            with: .color(Color(hex: 0x16181D).opacity(0.14)),
            style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round)
        )
    }

    private func cruncherDigitSymbol(for item: CruncherItem, baseFont: CGFloat) -> some View {
        let color = Color(hex: item.color.hex)
        let needsBaseline = (item.value == 6 || item.value == 9)
        return VStack(spacing: -2) {
            if needsBaseline {
                Color.clear.frame(width: 1, height: 2)
            }
            Text("\(item.value)")
                .font(.system(size: baseFont, weight: .black, design: .rounded))
                .foregroundStyle(color)
                .shadow(color: Color.black.opacity(0.10), radius: 1.5, y: 1.5)
            if needsBaseline {
                // Unambiguous orientation bar under every 6 and 9 so spinning digits remain solvable.
                Capsule()
                    .fill(color)
                    .frame(width: baseFont * 0.46, height: 3.6)
            }
        }
        .padding(4)
    }

    private func quickDigitButton(_ digit: Int) -> some View {
        BrainTouchButton(
            accessibilityLabel: "Answer \(digit)",
            accessibilityId: "cruncher.key.\(digit)",
            isEnabled: canInteract,
            onTouchDown: { submit(digit) }
        ) { pressed in
            Text("\(digit)")
                .font(.system(size: 22, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(pressed ? .white : ArcadeTheme.paperInk)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(pressed ? Color(hex: 0x0F4C5C) : Color.white, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color(hex: 0x0F4C5C).opacity(0.42), lineWidth: 1.5))
                .shadow(color: Color.black.opacity(pressed ? 0.04 : 0.11), radius: 3, y: 2)
        }
    }

    private func submit(_ guess: Int) {
        guard canInteract else { return }
        let expected = engine.currentTrial.expectedAnswer
        let ok = engine.answer(guess)
        trialStartMono = MonotonicClock.nowSeconds()
        if !isMotionOff {
            flashTask?.cancel()
            answerFlashColor = ok ? Color(hex: 0x15803D) : ArcadeTheme.stampRed
            flashTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 220_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.14)) {
                    answerFlashColor = nil
                }
            }
        }
        if ok {
            let pts = 90 * session.streakMultiplier
            session.recordCorrect(points: pts, roundCompleted: true, feedbackText: "\(expected) ✓  +\(pts)")
        } else {
            session.recordWrong(feedbackText: "ANSWER WAS \(expected)!", roundCompleted: true)
        }
    }
}

// MARK: - 12. Time Lapse View (DS Brain Age Dual Analog Clocks)

struct TimeLapseGameView: View {
    @ObservedObject var session: BrainSessionViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var engine: TimeLapseEngine
    @State private var startHourTurns: Double
    @State private var startMinuteTurns: Double
    @State private var endHourTurns: Double
    @State private var endMinuteTurns: Double
    @State private var answerFlashColor: Color? = nil
    @State private var flashTask: Task<Void, Never>?

    private var isMotionOff: Bool { ArcadeTheme.isUITestQuiesce || reduceMotion }
    private var canInteract: Bool { session.phase == .playing && !session.isLocalEliminated }

    init(session: BrainSessionViewModel) {
        self.session = session
        let initial = TimeLapseEngine(seed: session.seed, difficulty: session.config.difficulty)
        let trial = initial.currentTrial
        self._engine = State(initialValue: initial)
        self._startHourTurns = State(initialValue: Self.hourFraction(hour: trial.startHour, minute: trial.startMinute))
        self._startMinuteTurns = State(initialValue: Double(trial.startMinute) / 60.0)
        self._endHourTurns = State(initialValue: Self.hourFraction(hour: trial.endHour, minute: trial.endMinute))
        self._endMinuteTurns = State(initialValue: Double(trial.endMinute) / 60.0)
    }

    private static func hourFraction(hour: Int, minute: Int) -> Double {
        (Double(hour % 12) + Double(minute) / 60.0) / 12.0
    }

    private static func advanceClockwise(from current: Double, to targetUnit: Double) -> Double {
        var curMod = current.truncatingRemainder(dividingBy: 1.0)
        if curMod < 0 { curMod += 1.0 }
        var delta = targetUnit - curMod
        if delta < -1e-6 { delta += 1.0 }
        return current + delta
    }

    var body: some View {
        let trial = engine.currentTrial
        let ink = ArcadeTheme.paperInk

        VStack(spacing: 12) {
            Text(trial.isMinimalDial ? "How much time passed? (Minimal Dial)" : "How much time passed from BEFORE to AFTER?")
                .font(.system(size: 12.5, weight: .bold, design: .serif))
                .foregroundStyle(ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color(hex: 0xFCF9F1).opacity(0.92), in: Capsule())
                .overlay(Capsule().strokeBorder(Color(hex: 0x4338CA).opacity(0.32), lineWidth: 1.3))

            Spacer(minLength: 2)

            HStack(spacing: 8) {
                clockCard(
                    title: "BEFORE",
                    hourTurns: startHourTurns,
                    minuteTurns: startMinuteTurns,
                    minimal: trial.isMinimalDial,
                    tint: Color(hex: 0x4338CA)
                )

                VStack(spacing: 3) {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 18, weight: .black))
                        .foregroundStyle(answerFlashColor ?? Color(hex: 0x4338CA))
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(ArcadeTheme.paperMuted)
                }
                .frame(width: 24)
                .accessibilityHidden(true)

                clockCard(
                    title: "AFTER",
                    hourTurns: endHourTurns,
                    minuteTurns: endMinuteTurns,
                    minimal: trial.isMinimalDial,
                    tint: Color(hex: 0x047857)
                )
            }
            .brainShake(trigger: session.shakeTrigger, disabled: isMotionOff)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Before clock and after clock")
            .accessibilityIdentifier("brain.stage")

            Spacer(minLength: 2)

            // 2x2 crisp 0ms duration option buttons
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    if trial.options.indices.contains(0) { optionButton(trial.options[0], index: 0) }
                    if trial.options.indices.contains(1) { optionButton(trial.options[1], index: 1) }
                }
                HStack(spacing: 10) {
                    if trial.options.indices.contains(2) { optionButton(trial.options[2], index: 2) }
                    if trial.options.indices.contains(3) { optionButton(trial.options[3], index: 3) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brain.controls")
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            flashTask?.cancel()
            flashTask = nil
            answerFlashColor = nil
            engine = TimeLapseEngine(seed: session.seed, difficulty: session.config.difficulty)
            let fresh = engine.currentTrial
            startHourTurns = Self.hourFraction(hour: fresh.startHour, minute: fresh.startMinute)
            startMinuteTurns = Double(fresh.startMinute) / 60.0
            endHourTurns = Self.hourFraction(hour: fresh.endHour, minute: fresh.endMinute)
            endMinuteTurns = Double(fresh.endMinute) / 60.0
        }
        .onDisappear {
            flashTask?.cancel()
            flashTask = nil
        }
    }

    private func clockCard(title: String, hourTurns: Double, minuteTurns: Double, minimal: Bool, tint: Color) -> some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .black, design: .rounded))
                .tracking(1.4)
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(tint, in: Capsule())

            DSAnalogClockCanvas(
                hourTurns: hourTurns,
                minuteTurns: minuteTurns,
                minimal: minimal,
                accent: tint
            )
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 162, maxHeight: 162)
            .shadow(color: Color.black.opacity(0.14), radius: 5, y: 2.5)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(Color(hex: 0xFCF9F1).opacity(0.95), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    (answerFlashColor ?? tint).opacity(answerFlashColor != nil ? 0.72 : 0.30),
                    lineWidth: answerFlashColor != nil ? 2.4 : 1.6
                )
        )
        .shadow(color: Color.black.opacity(0.08), radius: 6, y: 3)
    }

    private func optionButton(_ option: TimeLapseOption, index: Int) -> some View {
        BrainTouchButton(
            accessibilityLabel: option.label,
            accessibilityId: "timeLapse.option.\(index)",
            isEnabled: canInteract,
            onTouchDown: { submit(option) }
        ) { pressed in
            Text(option.label)
                .font(.system(size: 20, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(pressed ? .white : ArcadeTheme.paperInk)
                .frame(maxWidth: .infinity)
                .frame(height: 58)
                .background(pressed ? Color(hex: 0x4338CA) : Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color(hex: 0x4338CA).opacity(0.42), lineWidth: 1.6))
                .shadow(color: Color.black.opacity(pressed ? 0.04 : 0.11), radius: 3, y: 2)
        }
    }

    private func submit(_ option: TimeLapseOption) {
        guard canInteract else { return }
        let expected = engine.currentTrial.expectedLabel
        let ok = engine.answer(minutes: option.minutes)
        let next = engine.currentTrial
        let nextSH = Self.hourFraction(hour: next.startHour, minute: next.startMinute)
        let nextSM = Double(next.startMinute) / 60.0
        let nextEH = Self.hourFraction(hour: next.endHour, minute: next.endMinute)
        let nextEM = Double(next.endMinute) / 60.0

        if isMotionOff {
            startHourTurns = nextSH
            startMinuteTurns = nextSM
            endHourTurns = nextEH
            endMinuteTurns = nextEM
        } else {
            withAnimation(.easeOut(duration: 0.30)) {
                startHourTurns = Self.advanceClockwise(from: startHourTurns, to: nextSH)
                startMinuteTurns = Self.advanceClockwise(from: startMinuteTurns, to: nextSM)
                endHourTurns = Self.advanceClockwise(from: endHourTurns, to: nextEH)
                endMinuteTurns = Self.advanceClockwise(from: endMinuteTurns, to: nextEM)
            }
            flashTask?.cancel()
            answerFlashColor = ok ? Color(hex: 0x15803D) : ArcadeTheme.stampRed
            flashTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 230_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.14)) {
                    answerFlashColor = nil
                }
            }
        }

        if ok {
            let pts = 110 * session.streakMultiplier
            session.recordCorrect(points: pts, roundCompleted: true, feedbackText: "\(expected) ✓  +\(pts)")
        } else {
            session.recordWrong(feedbackText: "ELAPSED: \(expected)", roundCompleted: true)
        }
    }
}

private struct DSAnalogClockCanvas: View, Animatable {
    var hourTurns: Double
    var minuteTurns: Double
    let minimal: Bool
    let accent: Color

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(hourTurns, minuteTurns) }
        set {
            hourTurns = newValue.first
            minuteTurns = newValue.second
        }
    }

    var body: some View {
        Canvas { context, size in
            let cx = size.width * 0.5
            let cy = size.height * 0.5
            let r = min(size.width, size.height) * 0.46
            let dialRect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)

            // Warm archival porcelain radial dial face
            context.fill(
                Path(ellipseIn: dialRect),
                with: .radialGradient(
                    Gradient(colors: [.white, Color(hex: 0xFAF6EC), Color(hex: 0xEAE1CE)]),
                    center: CGPoint(x: cx - r * 0.22, y: cy - r * 0.22),
                    startRadius: 2,
                    endRadius: r * 1.15
                )
            )

            // Fine inner railroad chapter ring
            let innerTrackR = r * 0.81
            context.stroke(
                Path(ellipseIn: CGRect(x: cx - innerTrackR, y: cy - innerTrackR, width: innerTrackR * 2, height: innerTrackR * 2)),
                with: .color(Color(red: 0.16, green: 0.18, blue: 0.24).opacity(0.12)),
                lineWidth: 0.8
            )

            // Smooth domed glass upper reflection (soft vertical fade clipped inside dial)
            context.drawLayer { layer in
                layer.clip(to: Path(ellipseIn: dialRect.insetBy(dx: 2.5, dy: 2.5)))
                let glossRect = CGRect(x: cx - r * 0.78, y: cy - r * 0.94, width: r * 1.56, height: r * 0.84)
                layer.fill(
                    Path(ellipseIn: glossRect),
                    with: .linearGradient(
                        Gradient(colors: [Color.white.opacity(0.56), Color.white.opacity(0.14), .clear]),
                        startPoint: CGPoint(x: cx, y: dialRect.minY),
                        endPoint: CGPoint(x: cx, y: cy - r * 0.08)
                    )
                )
            }

            // Dual brushed outer bezel
            context.stroke(
                Path(ellipseIn: dialRect),
                with: .linearGradient(
                    Gradient(colors: [Color(red: 0.34, green: 0.36, blue: 0.44), Color(red: 0.12, green: 0.14, blue: 0.20)]),
                    startPoint: CGPoint(x: dialRect.minX, y: dialRect.minY),
                    endPoint: CGPoint(x: dialRect.maxX, y: dialRect.maxY)
                ),
                lineWidth: 3.8
            )
            context.stroke(
                Path(ellipseIn: dialRect.insetBy(dx: 2.2, dy: 2.2)),
                with: .color(Color.white.opacity(0.36)),
                lineWidth: 0.8
            )

            // 60 minute ticks / 12 hour ticks
            for i in 0..<60 {
                let isHour = (i % 5 == 0)
                let a = Double(i) * (.pi / 30.0) - .pi * 0.5
                let inner = r * (isHour ? 0.81 : 0.89)
                let outer = r * 0.94
                var tick = Path()
                tick.move(to: CGPoint(x: cx + CGFloat(cos(a)) * inner, y: cy + CGFloat(sin(a)) * inner))
                tick.addLine(to: CGPoint(x: cx + CGFloat(cos(a)) * outer, y: cy + CGFloat(sin(a)) * outer))
                context.stroke(
                    tick,
                    with: .color(Color(red: 0.16, green: 0.18, blue: 0.24).opacity(isHour ? 0.92 : 0.36)),
                    lineWidth: isHour ? 2.1 : 0.95
                )
            }

            // Hour numerals (1...12 on Normal, 12/3/6/9 on Hard minimal dial)
            for h in 1...12 {
                if minimal && h % 3 != 0 { continue }
                let a = Double(h) * (.pi / 6.0) - .pi * 0.5
                let nr = r * 0.65
                let pt = CGPoint(x: cx + CGFloat(cos(a)) * nr, y: cy + CGFloat(sin(a)) * nr)
                let lbl = Text("\(h)")
                    .font(.system(size: max(11, r * 0.19), weight: .black, design: .rounded))
                    .foregroundColor(ArcadeTheme.paperInk)
                context.draw(lbl, at: pt)
            }

            let center = CGPoint(x: cx, y: cy)
            let hourAngle = hourTurns * (.pi * 2.0) - .pi * 0.5
            let minAngle = minuteTurns * (.pi * 2.0) - .pi * 0.5

            // Tapered dauphin hour hand
            drawTaperedHand(
                context: &context,
                center: center,
                angle: hourAngle,
                forwardLength: r * 0.50,
                tailLength: r * 0.12,
                baseHalfWidth: 3.1,
                tipHalfWidth: 0.9,
                color: ArcadeTheme.paperInk
            )

            // Tapered dauphin minute hand
            drawTaperedHand(
                context: &context,
                center: center,
                angle: minAngle,
                forwardLength: r * 0.74,
                tailLength: r * 0.16,
                baseHalfWidth: 2.2,
                tipHalfWidth: 0.65,
                color: accent
            )

            // Beveled brass center pivot cap
            let outerCap = CGRect(x: cx - 4.8, y: cy - 4.8, width: 9.6, height: 9.6)
            context.fill(Path(ellipseIn: outerCap), with: .color(ArcadeTheme.paperInk))
            let midCap = CGRect(x: cx - 2.6, y: cy - 2.6, width: 5.2, height: 5.2)
            context.fill(Path(ellipseIn: midCap), with: .color(Color(hex: 0xF59E0B)))
            let glintCap = CGRect(x: cx - 1.2, y: cy - 1.5, width: 2.0, height: 2.0)
            context.fill(Path(ellipseIn: glintCap), with: .color(Color(hex: 0xFEF3C7)))
        }
    }

    private func drawTaperedHand(
        context: inout GraphicsContext,
        center: CGPoint,
        angle: Double,
        forwardLength: CGFloat,
        tailLength: CGFloat,
        baseHalfWidth: CGFloat,
        tipHalfWidth: CGFloat,
        color: Color
    ) {
        var hand = Path()
        hand.move(to: CGPoint(x: -tailLength, y: -baseHalfWidth * 0.62))
        hand.addLine(to: CGPoint(x: 0, y: -baseHalfWidth))
        hand.addLine(to: CGPoint(x: forwardLength, y: -tipHalfWidth))
        hand.addLine(to: CGPoint(x: forwardLength + tipHalfWidth * 1.4, y: 0))
        hand.addLine(to: CGPoint(x: forwardLength, y: tipHalfWidth))
        hand.addLine(to: CGPoint(x: 0, y: baseHalfWidth))
        hand.addLine(to: CGPoint(x: -tailLength, y: baseHalfWidth * 0.62))
        hand.closeSubpath()

        var shadowCtx = context
        shadowCtx.translateBy(x: center.x + 1.2, y: center.y + 1.8)
        shadowCtx.rotate(by: .radians(angle))
        shadowCtx.fill(hand, with: .color(Color.black.opacity(0.16)))

        var ctx = context
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: .radians(angle))
        ctx.fill(hand, with: .color(color))
    }
}
