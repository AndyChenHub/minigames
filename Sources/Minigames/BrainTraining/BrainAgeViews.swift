import SwiftUI

// MARK: - 7. Low to High View (DS Brain Age Ascending Number Recall)

struct LowToHighGameView: View {
    @ObservedObject var session: BrainSessionViewModel
    @State private var engine: LowToHighEngine
    @State private var isRevealingOutcome = false
    @State private var phaseTask: Task<Void, Never>?

    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: LowToHighEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        let totalCount = engine.sortedValues.count
        let remaining = max(0, totalCount - engine.nextIndex)
        let ink = Color(red: 0.14, green: 0.15, blue: 0.20)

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
                    ? Color(red: 0.12, green: 0.64, blue: 0.36)
                    : Color(red: 0.84, green: 0.20, blue: 0.20)
            }
            return Color(hex: 0xB45309)
        }()

        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: promptIcon)
                    .font(.system(size: 12, weight: .black))
                    .foregroundStyle(promptTint)
                Text(promptText)
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.90), in: Capsule())
            .overlay(Capsule().stroke(promptTint.opacity(0.40), lineWidth: 1.4))

            GeometryReader { geo in
                let gap: CGFloat = 8
                let cols = LowToHighEngine.cols
                let rows = LowToHighEngine.rows
                let cellW = (geo.size.width - 16 - gap * CGFloat(cols - 1)) / CGFloat(cols)
                let cellH = (geo.size.height - 16 - gap * CGFloat(rows - 1)) / CGFloat(rows)
                let side = max(36, min(cellW, cellH, 82))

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
                .padding(8)
                .modifier(BrainShakeEffect(animatableData: CGFloat(session.shakeTrigger)))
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
            .foregroundStyle(ink.opacity(0.72))
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.black.opacity(0.12), lineWidth: 1))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain.controls")
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            resetEngine()
        }
        .onDisappear {
            phaseTask?.cancel()
        }
    }

    @ViewBuilder
    private func cellView(coord: MatrixCoord, side: CGFloat) -> some View {
        if let val = engine.cellValues[coord] {
            let isRevealed = engine.revealedCoords.contains(coord)
            let isWrong = (engine.wrongCoord == coord)
            let isFlippedHidden = engine.areNumbersHidden && !isRevealed && !isRevealingOutcome && !isWrong
            let showNumber = !isFlippedHidden
            let isStartTile = !engine.areNumbersHidden && !isRevealingOutcome && !isWrong && val == 1
            let canTap = session.phase == .playing && !session.isLocalEliminated && !isRevealingOutcome && !isRevealed

            let bg: Color = {
                if isWrong { return Color(red: 0.88, green: 0.22, blue: 0.22) }
                if isRevealed { return Color(red: 0.14, green: 0.72, blue: 0.40) }
                if !engine.areNumbersHidden { return Color.white }
                if isRevealingOutcome { return Color(red: 0.99, green: 0.92, blue: 0.72) }
                return Color(red: 0.96, green: 0.76, blue: 0.24)
            }()

            let borderColor: Color = {
                if isStartTile { return Color(hex: 0xD97706) }
                if isRevealed { return Color(red: 0.08, green: 0.46, blue: 0.25) }
                if isWrong { return Color(red: 0.56, green: 0.10, blue: 0.10) }
                return Color(red: 0.18, green: 0.16, blue: 0.14)
            }()

            BrainTouchButton(
                accessibilityLabel: showNumber ? "Box \(val)" : "Hidden box",
                accessibilityId: "lowToHigh.cell.\(coord.row).\(coord.col)",
                isEnabled: true,
                onTouchDown: {
                    guard canTap else { return }
                    handleTap(coord)
                }
            ) { _ in
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(bg)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(borderColor, lineWidth: isStartTile ? 2.8 : 2.2)
                        )
                        .shadow(
                            color: isStartTile ? Color(hex: 0xF59E0B).opacity(0.42) : Color.black.opacity(0.14),
                            radius: isStartTile ? 5 : 2,
                            y: 2
                        )

                    if showNumber {
                        Text("\(val)")
                            .font(.system(size: min(30, side * 0.46), weight: .black, design: .rounded))
                            .foregroundStyle((isRevealed || isWrong) ? .white : (isStartTile ? Color(hex: 0xB45309) : Color(red: 0.14, green: 0.14, blue: 0.18)))
                    } else {
                        Text("?")
                            .font(.system(size: min(24, side * 0.36), weight: .black, design: .rounded))
                            .foregroundStyle(Color(red: 0.36, green: 0.24, blue: 0.04).opacity(0.60))
                            .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                    }
                }
                .rotation3DEffect(
                    .degrees(isFlippedHidden ? 180 : 0),
                    axis: (x: 0, y: 1, z: 0),
                    perspective: 0.48
                )
                .scaleEffect(isRevealed ? 1.03 : (isWrong ? 0.94 : 1.0))
                .animation(
                    isUITestQuiesce ? nil : .spring(response: 0.24, dampingFraction: 0.76),
                    value: isFlippedHidden
                )
                .animation(
                    isUITestQuiesce ? nil : .spring(response: 0.20, dampingFraction: 0.68),
                    value: isRevealed
                )
                .frame(width: side, height: side)
            }
            .transition(isUITestQuiesce ? .identity : .scale(scale: 0.82).combined(with: .opacity))
        } else {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.black.opacity(0.06), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .frame(width: side, height: side)
        }
    }

    private func resetEngine() {
        phaseTask?.cancel()
        engine = LowToHighEngine(seed: session.seed, difficulty: session.config.difficulty)
        isRevealingOutcome = false
    }

    private func handleTap(_ coord: MatrixCoord) {
        let res: LowToHighTapResult
        if isUITestQuiesce {
            res = engine.tap(coord)
        } else {
            res = withAnimation(.spring(response: 0.24, dampingFraction: 0.76)) {
                engine.tap(coord)
            }
        }
        switch res {
        case .ignored:
            break
        case .correct:
            ArcadeFeedback.shared.playKeyClick()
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
        if isUITestQuiesce {
            isRevealingOutcome = true
        } else {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                isRevealingOutcome = true
            }
        }
        phaseTask?.cancel()
        guard !session.isLocalEliminated else { return }
        phaseTask = Task {
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard session.phase == .playing, !session.isLocalEliminated else { return }
                if isUITestQuiesce {
                    isRevealingOutcome = false
                    engine.advanceToNextBoard()
                } else {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.80)) {
                        isRevealingOutcome = false
                        engine.advanceToNextBoard()
                    }
                }
            }
        }
    }
}

// MARK: - 8. Head Count View (DS Brain Age Cottage Crowd Tracker)

struct HeadCountGameView: View {
    private enum RoundStage {
        case watching
        case answering
        case revealed(actual: Int, wasCorrect: Bool)
    }

    @ObservedObject var session: BrainSessionViewModel
    @State private var engine: HeadCountEngine
    @State private var roundStartMono: Double = MonotonicClock.nowSeconds()
    @State private var stage: RoundStage = .watching
    @State private var typedInput: String = ""
    @State private var transitionTask: Task<Void, Never>?

    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: HeadCountEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    private var isAnswering: Bool {
        if case .answering = stage { return true }
        return false
    }

    var body: some View {
        let round = engine.currentRound
        let ink = Color(red: 0.16, green: 0.14, blue: 0.12)

        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("HOUSE #\(round.index + 1)")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color(hex: 0xEA580C), in: Capsule())

                Text(statusPrompt)
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                if round.usesChimney {
                    Text("CHIMNEY!")
                        .font(.system(size: 9, weight: .black, design: .rounded))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(Color(hex: 0x9A3412))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(hex: 0xEA580C).opacity(0.18), in: Capsule())
                }
            }

            // Animated DS Cottage Stage
            TimelineView(.animation(minimumInterval: nil, paused: isUITestQuiesce || session.phase == .readyLeadIn)) { _ in
                let elapsed = (isUITestQuiesce || session.phase == .readyLeadIn)
                    ? 0.25
                    : max(0.0, MonotonicClock.nowSeconds() - roundStartMono)
                Canvas { context, size in
                    drawCottageScene(context: &context, size: size, round: round, elapsed: elapsed)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                LinearGradient(
                    colors: [Color(red: 0.84, green: 0.93, blue: 0.99), Color(red: 0.94, green: 0.96, blue: 0.90)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.black.opacity(0.16), lineWidth: 1.8))
            .modifier(BrainShakeEffect(animatableData: CGFloat(session.shakeTrigger)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Head Count cottage stage")
            .accessibilityIdentifier("brain.stage")

            // Answer readout box
            HStack(spacing: 10) {
                Text("INSIDE NOW:")
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .foregroundStyle(ink.opacity(0.72))
                Text(answerDisplayText)
                    .font(.system(size: 24, weight: .black, design: .monospaced))
                    .foregroundStyle(ink)
                    .frame(minWidth: 58)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(isAnswering ? Color(hex: 0xEA580C) : Color.black.opacity(0.20), lineWidth: 2))
            }

            BrainCompactNumberPad(
                idPrefix: "headCount",
                accentColor: Color(hex: 0xEA580C),
                isEnabled: session.phase == .playing && isAnswering,
                onDigit: { d in
                    guard typedInput.count < 2 else { return }
                    typedInput = (typedInput == "0") ? "\(d)" : typedInput + "\(d)"
                    ArcadeFeedback.shared.playKeyClick()
                },
                onBackspace: {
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
            if newPhase == .playing {
                beginWatchingCurrentRound()
            }
        }
        .onAppear {
            if session.phase == .playing {
                beginWatchingCurrentRound()
            }
        }
        .onDisappear {
            transitionTask?.cancel()
        }
    }

    private var statusPrompt: String {
        switch stage {
        case .watching: return "Watch everyone enter & exit!"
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
        engine = HeadCountEngine(seed: session.seed, difficulty: session.config.difficulty)
        typedInput = ""
        stage = .watching
        roundStartMono = MonotonicClock.nowSeconds()
    }

    private func beginWatchingCurrentRound() {
        transitionTask?.cancel()
        typedInput = ""
        stage = .watching
        roundStartMono = MonotonicClock.nowSeconds()
        guard !isUITestQuiesce else { return }
        let waitNs = UInt64(engine.currentRound.totalWatchDuration * 1_000_000_000.0)
        transitionTask = Task {
            try? await Task.sleep(nanoseconds: waitNs)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard session.phase == .playing else { return }
                stage = .answering
                ArcadeFeedback.shared.playTick()
            }
        }
    }

    private func submitGuess() {
        guard session.phase == .playing, !session.isLocalEliminated, isAnswering, let val = Int(typedInput) else { return }
        let result = engine.submitAnswer(val)
        stage = .revealed(actual: result.actual, wasCorrect: result.correct)
        if result.correct {
            let pts = (220 + engine.currentRound.waves.count * 35) * session.streakMultiplier
            session.recordCorrect(points: pts, roundCompleted: true, feedbackText: "EXACT \(result.actual)! +\(pts)")
        } else {
            session.recordWrong(feedbackText: "THERE WERE \(result.actual) INSIDE!", roundCompleted: true)
        }
        transitionTask?.cancel()
        guard !session.isLocalEliminated else { return }
        transitionTask = Task {
            try? await Task.sleep(nanoseconds: 1_150_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard session.phase == .playing, !session.isLocalEliminated else { return }
                engine.advanceToNextRound()
                beginWatchingCurrentRound()
            }
        }
    }

    private func drawCottageScene(context: inout GraphicsContext, size: CGSize, round: HeadCountRound, elapsed: Double) {
        let groundY = size.height * 0.79
        let cx = size.width * 0.5
        let houseW = min(size.width * 0.46, 178)
        let houseH = min(size.height * 0.34, 96)
        let roofH = houseH * 0.44

        // Rolling grass yard
        let grassRect = CGRect(x: 0, y: groundY, width: size.width, height: size.height - groundY)
        context.fill(Path(grassRect), with: .color(Color(red: 0.48, green: 0.78, blue: 0.42)))
        var pathLine = Path()
        pathLine.move(to: CGPoint(x: 0, y: groundY))
        pathLine.addLine(to: CGPoint(x: size.width, y: groundY))
        context.stroke(pathLine, with: .color(Color(red: 0.28, green: 0.50, blue: 0.24)), lineWidth: 2)

        // Compute house lift factor (`1.0` = lifted up showing people inside, `0.0` = lowered onto ground)
        let liftFactor: Double
        if case .revealed = stage {
            liftFactor = 1.0
        } else if elapsed < round.introDuration {
            liftFactor = 1.0
        } else if elapsed < round.introDuration + round.houseDropDuration {
            let p = (elapsed - round.introDuration) / round.houseDropDuration
            liftFactor = 1.0 - p * p
        } else {
            liftFactor = 0.0
        }

        // Draw people standing inside yard when house is lifted (intro OR final reveal)
        if liftFactor > 0.15 {
            let visibleCount: Int
            if case .revealed(let actual, _) = stage {
                visibleCount = actual
            } else {
                visibleCount = round.startCount
            }
            let perRow = min(max(1, visibleCount), 6)
            let rowsNeeded = visibleCount == 0 ? 0 : ((visibleCount - 1) / perRow + 1)
            for i in 0..<visibleCount {
                let row = i / perRow
                let col = i % perRow
                let countInRow = (row == rowsNeeded - 1) ? (visibleCount - row * perRow) : perRow
                let spacing: CGFloat = min(24, (houseW - 18) / CGFloat(max(1, countInRow)))
                let px = cx + (CGFloat(col) - CGFloat(countInRow - 1) * 0.5) * spacing
                let py = groundY - CGFloat(rowsNeeded - 1 - row) * 18
                drawPerson(context: &context, foot: CGPoint(x: px, y: py), scale: 0.92, bob: 0)
            }
            if visibleCount > 0 {
                let badge = Text("\(visibleCount)")
                    .font(.system(size: 16, weight: .black, design: .rounded))
                    .foregroundColor(Color(red: 0.84, green: 0.16, blue: 0.16))
                context.draw(badge, at: CGPoint(x: cx, y: groundY + 18))
            } else {
                let badge = Text("0 (EMPTY!)")
                    .font(.system(size: 13, weight: .black, design: .rounded))
                    .foregroundColor(Color(red: 0.84, green: 0.16, blue: 0.16))
                context.draw(badge, at: CGPoint(x: cx, y: groundY + 18))
            }
        }

        // Draw moving people waves walking IN / OUT of doors & chimney
        if case .watching = stage {
            for wave in round.waves {
                for pIdx in 0..<wave.peopleCount {
                    let pDelay = Double(pIdx) * 0.20
                    let pDur = max(0.45, wave.duration - Double(wave.peopleCount - 1) * 0.20)
                    let t = (elapsed - (wave.startTime + pDelay)) / pDur
                    guard t >= 0.0 && t <= 1.0 else { continue }
                    let bob = abs(sin(t * .pi * 5.0)) * 4.0

                    switch wave.portal {
                    case .leftDoor:
                        let edgeX: CGFloat = 14
                        let doorX = cx - houseW * 0.42
                        let px = wave.entering
                            ? edgeX + (doorX - edgeX) * CGFloat(t)
                            : doorX + (edgeX - doorX) * CGFloat(t)
                        drawPerson(context: &context, foot: CGPoint(x: px, y: groundY), scale: 0.95, bob: CGFloat(bob))
                    case .rightDoor:
                        let edgeX = size.width - 14
                        let doorX = cx + houseW * 0.42
                        let px = wave.entering
                            ? edgeX + (doorX - edgeX) * CGFloat(t)
                            : doorX + (edgeX - doorX) * CGFloat(t)
                        drawPerson(context: &context, foot: CGPoint(x: px, y: groundY), scale: 0.95, bob: CGFloat(bob))
                    case .chimney:
                        let chimX = cx + houseW * 0.24
                        let skyY: CGFloat = 18
                        let chimTopY = groundY - houseH - roofH * 0.72
                        let py = wave.entering
                            ? skyY + (chimTopY - skyY) * CGFloat(t)
                            : chimTopY + (skyY - chimTopY) * CGFloat(t)
                        drawPerson(context: &context, foot: CGPoint(x: chimX, y: py), scale: 0.85, bob: 0)
                    }
                }
            }
        }

        // Draw cozy DS wooden cottage on top (so people disappear seamlessly behind doors!)
        let maxSafeLift = max(0, groundY - houseH - roofH - 8)
        let liftOffsetY = CGFloat(liftFactor) * min(maxSafeLift, houseH * 0.68 + 12)
        let bodyRect = CGRect(x: cx - houseW * 0.5, y: groundY - houseH - liftOffsetY, width: houseW, height: houseH)

        // Chimney
        if round.usesChimney {
            let chimRect = CGRect(x: cx + houseW * 0.16, y: bodyRect.minY - roofH * 0.95, width: houseW * 0.16, height: roofH * 0.72)
            context.fill(Path(roundedRect: chimRect, cornerRadius: 3), with: .color(Color(red: 0.58, green: 0.26, blue: 0.20)))
            context.stroke(Path(roundedRect: chimRect, cornerRadius: 3), with: .color(Color(red: 0.24, green: 0.12, blue: 0.10)), lineWidth: 2)
        }

        // Cottage walls
        context.fill(Path(roundedRect: bodyRect, cornerRadius: 6), with: .color(Color(red: 0.98, green: 0.93, blue: 0.80)))
        context.stroke(Path(roundedRect: bodyRect, cornerRadius: 6), with: .color(Color(red: 0.26, green: 0.18, blue: 0.12)), lineWidth: 2.4)

        // Left & right arch doorways
        let doorW = houseW * 0.15
        let doorH = houseH * 0.42
        let leftDoor = CGRect(x: bodyRect.minX + 6, y: bodyRect.maxY - doorH, width: doorW, height: doorH)
        let rightDoor = CGRect(x: bodyRect.maxX - doorW - 6, y: bodyRect.maxY - doorH, width: doorW, height: doorH)
        context.fill(Path(roundedRect: leftDoor, cornerRadius: 4), with: .color(Color(red: 0.30, green: 0.20, blue: 0.14)))
        context.fill(Path(roundedRect: rightDoor, cornerRadius: 4), with: .color(Color(red: 0.30, green: 0.20, blue: 0.14)))

        // Center window / question mark when answering
        let winSide = min(houseW, houseH) * 0.30
        let winRect = CGRect(x: cx - winSide * 0.5, y: bodyRect.minY + houseH * 0.24, width: winSide, height: winSide)
        context.fill(Path(roundedRect: winRect, cornerRadius: 5), with: .color(Color(red: 0.72, green: 0.88, blue: 0.98)))
        context.stroke(Path(roundedRect: winRect, cornerRadius: 5), with: .color(Color(red: 0.26, green: 0.18, blue: 0.12)), lineWidth: 1.8)
        if isAnswering {
            let q = Text("?").font(.system(size: 18, weight: .black, design: .rounded)).foregroundColor(Color(hex: 0x9A3412))
            context.draw(q, at: CGPoint(x: winRect.midX, y: winRect.midY))
        }

        // Pitched terracotta roof
        var roof = Path()
        roof.move(to: CGPoint(x: cx, y: bodyRect.minY - roofH))
        roof.addLine(to: CGPoint(x: bodyRect.maxX + 12, y: bodyRect.minY + 4))
        roof.addLine(to: CGPoint(x: bodyRect.minX - 12, y: bodyRect.minY + 4))
        roof.closeSubpath()
        context.fill(roof, with: .color(Color(red: 0.82, green: 0.30, blue: 0.18)))
        context.stroke(roof, with: .color(Color(red: 0.26, green: 0.12, blue: 0.08)), lineWidth: 2.4)
    }

    private func drawPerson(context: inout GraphicsContext, foot: CGPoint, scale: CGFloat, bob: CGFloat) {
        let y = foot.y - bob
        let headR: CGFloat = 6.5 * scale
        let bodyH: CGFloat = 15 * scale
        let bodyW: CGFloat = 11 * scale
        let torso = CGRect(x: foot.x - bodyW * 0.5, y: y - bodyH, width: bodyW, height: bodyH)
        context.fill(Path(roundedRect: torso, cornerRadius: bodyW * 0.4), with: .color(Color(red: 0.16, green: 0.24, blue: 0.42)))
        let head = CGRect(x: foot.x - headR, y: y - bodyH - headR * 1.75, width: headR * 2, height: headR * 2)
        context.fill(Path(ellipseIn: head), with: .color(Color(red: 0.14, green: 0.16, blue: 0.22)))
        context.stroke(Path(ellipseIn: head), with: .color(.white.opacity(0.65)), lineWidth: 1)
    }
}

// MARK: - 9. Triangle Math View (DS Brain Age Layered Pyramid)

struct TriangleMathGameView: View {
    @ObservedObject var session: BrainSessionViewModel
    @State private var engine: TriangleMathEngine
    @State private var typedInput: String = ""

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: TriangleMathEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        let puzzle = engine.currentPuzzle
        let ink = Color(red: 0.14, green: 0.16, blue: 0.22)
        let boxSize: CGFloat = puzzle.tierCount >= 4 ? 48 : 58

        VStack(spacing: 8) {
            Text("Solve adjacent pairs down to the bottom tip!")
                .font(.system(size: 12, weight: .black, design: .rounded))
                .foregroundStyle(ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.86), in: Capsule())
                .overlay(Capsule().stroke(Color(hex: 0x3B82F6).opacity(0.35), lineWidth: 1.2))

            Spacer(minLength: 2)

            VStack(spacing: puzzle.tierCount >= 4 ? 8 : 12) {
                ForEach(Array(0..<puzzle.tierCount), id: \.self) { r in
                    HStack(spacing: 4) {
                        ForEach(Array(0..<puzzle.values[r].count), id: \.self) { c in
                            pyramidCell(row: r, col: c, size: boxSize)
                            if c < puzzle.values[r].count - 1 {
                                let op = puzzle.operators[r][c]
                                let isActivePair = (r == engine.activeRow - 1) && (c == engine.activeCol)
                                Text(op.rawValue)
                                    .font(.system(size: puzzle.tierCount >= 4 ? 17 : 21, weight: .black, design: .rounded))
                                    .foregroundStyle(isActivePair ? Color(hex: 0x1D4ED8) : ink.opacity(0.55))
                                    .frame(width: puzzle.tierCount >= 4 ? 18 : 24)
                            }
                        }
                    }
                }
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.76), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.black.opacity(0.14), lineWidth: 1.5))
            .modifier(BrainShakeEffect(animatableData: CGFloat(session.shakeTrigger)))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain.stage")

            Spacer(minLength: 2)

            BrainCompactNumberPad(
                idPrefix: "triangle",
                accentColor: Color(hex: 0x2563EB),
                isEnabled: session.phase == .playing,
                onDigit: { d in
                    guard typedInput.count < 3 else { return }
                    typedInput = (typedInput == "0") ? "\(d)" : typedInput + "\(d)"
                    ArcadeFeedback.shared.playKeyClick()
                },
                onBackspace: {
                    if !typedInput.isEmpty {
                        typedInput.removeLast()
                        ArcadeFeedback.shared.playKeyClick()
                    }
                },
                onSubmit: submitCurrent
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brain.controls")
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            engine = TriangleMathEngine(seed: session.seed, difficulty: session.config.difficulty)
            typedInput = ""
        }
    }

    private func pyramidCell(row: Int, col: Int, size: CGFloat) -> some View {
        let isGiven = (row == 0)
        let isActive = (row == engine.activeRow && col == engine.activeCol)
        let isParentOfActive = (row == engine.activeRow - 1) && (col == engine.activeCol || col == engine.activeCol + 1)
        let filledVal = engine.filled[row][col]

        let bg: Color = {
            if isActive { return Color(red: 0.86, green: 0.93, blue: 1.0) }
            if isParentOfActive { return Color(red: 1.0, green: 0.95, blue: 0.76) }
            if isGiven { return Color.white }
            if filledVal != nil { return Color(red: 0.84, green: 0.97, blue: 0.88) }
            return Color(red: 0.93, green: 0.91, blue: 0.86)
        }()

        let border: Color = isActive ? Color(hex: 0x2563EB) : (isParentOfActive ? Color(hex: 0xD97706) : Color.black.opacity(0.24))

        let display: String = {
            if let v = filledVal { return "\(v)" }
            if isActive { return typedInput.isEmpty ? "?" : typedInput }
            return ""
        }()

        return Text(display)
            .font(.system(size: size * 0.42, weight: .black, design: .rounded))
            .foregroundStyle(isActive ? Color(hex: 0x1D4ED8) : Color(red: 0.14, green: 0.16, blue: 0.22))
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .frame(width: size, height: size * 0.84)
            .background(bg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(border, lineWidth: isActive ? 3.0 : 1.6))
    }

    private func submitCurrent() {
        guard session.phase == .playing, let val = Int(typedInput) else { return }
        typedInput = ""
        let res = engine.submit(val)
        switch res {
        case .cellCorrect:
            session.recordCorrect(points: 45, playSound: false)
        case .puzzleCleared:
            let pts = 160 * session.streakMultiplier
            session.recordCorrect(points: pts, roundCompleted: true, feedbackText: "PYRAMID SOLVED! +\(pts)")
        case .wrong(let expected):
            session.recordWrong(feedbackText: "TRY AGAIN (HINT: \(expected))")
        }
    }
}

// MARK: - 10. Connect Maze View (DS Brain Age A-1-B-2-C-3 Trail Making)

struct ConnectMazeGameView: View {
    @ObservedObject var session: BrainSessionViewModel
    @State private var engine: ConnectMazeEngine
    @State private var dragPoint: CGPoint? = nil
    @State private var awaitingLiftAfterClear: Bool = false
    @State private var wrongFlashNodeId: Int? = nil
    @State private var wrongFlashTask: Task<Void, Never>?

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: ConnectMazeEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        let ink = Color(red: 0.14, green: 0.16, blue: 0.22)
        let nextLabel = engine.expectedNode?.label ?? "✓"

        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Text("DRAG OR TAP:")
                    .font(.system(size: 11, weight: .black, design: .rounded))
                    .foregroundStyle(ink.opacity(0.68))
                Text("A → 1 → B → 2 …")
                    .font(.system(size: 12, weight: .black, design: .monospaced))
                    .foregroundStyle(ink)
                Spacer()
                HStack(spacing: 4) {
                    Text("NEXT")
                        .font(.system(size: 9, weight: .black, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                    Text(nextLabel)
                        .font(.system(size: 14, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color(hex: 0xEC4899), in: Capsule())
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.88), in: Capsule())
            .overlay(Capsule().stroke(Color(hex: 0xEC4899).opacity(0.35), lineWidth: 1.4))

            GeometryReader { geo in
                let size = geo.size
                let rows = max(3, (engine.nodes.count + 3) / 4)
                let nodeRadius = max(14, min(size.width * 0.064, size.height / (CGFloat(rows) * 2.55)))

                ZStack {
                    // Glowing connecting trail + active finger ink path
                    Canvas { context, canvasSize in
                        let visited = engine.visitedNodes
                        if visited.count >= 2 {
                            var trail = Path()
                            for (i, node) in visited.enumerated() {
                                let pt = CGPoint(x: CGFloat(node.normX) * canvasSize.width, y: CGFloat(node.normY) * canvasSize.height)
                                if i == 0 { trail.move(to: pt) } else { trail.addLine(to: pt) }
                            }
                            context.stroke(trail, with: .color(Color(hex: 0xEC4899).opacity(0.28)), style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round))
                            context.stroke(trail, with: .color(Color(hex: 0xDB2777)), style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
                        }

                        if let last = visited.last, let finger = dragPoint {
                            var live = Path()
                            live.move(to: CGPoint(x: CGFloat(last.normX) * canvasSize.width, y: CGFloat(last.normY) * canvasSize.height))
                            live.addLine(to: finger)
                            context.stroke(live, with: .color(Color(hex: 0xEC4899).opacity(0.55)), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, dash: [6, 5]))
                        }
                    }

                    // Scattered circles
                    ForEach(engine.nodes) { node in
                        let isVisited = node.id < engine.nextOrderIndex
                        let isWrong = (wrongFlashNodeId == node.id)
                        let isStartHint = (engine.nextOrderIndex == 0 && node.id == 0)
                        let px = CGFloat(node.normX) * size.width
                        let py = CGFloat(node.normY) * size.height

                        ZStack {
                            Circle()
                                .fill(
                                    isWrong ? Color(red: 0.88, green: 0.20, blue: 0.22)
                                        : (isVisited ? Color(hex: 0xDB2777) : Color.white)
                                )
                                .overlay(
                                    Circle()
                                        .stroke(
                                            isStartHint ? Color(hex: 0xEC4899)
                                                : (isVisited ? Color.white : (node.isLetter ? Color(red: 0.16, green: 0.34, blue: 0.66) : Color(red: 0.18, green: 0.18, blue: 0.22))),
                                            lineWidth: isStartHint ? 3.2 : 2.0
                                        )
                                )
                                .shadow(color: Color.black.opacity(0.14), radius: 2, y: 1.5)

                            Text(node.label)
                                .font(.system(size: nodeRadius * 0.84, weight: .black, design: .rounded))
                                .foregroundStyle((isVisited || isWrong) ? .white : (node.isLetter ? Color(red: 0.12, green: 0.30, blue: 0.62) : ink))
                        }
                        .frame(width: nodeRadius * 2, height: nodeRadius * 2)
                        .position(x: px, y: py)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard session.phase == .playing, !awaitingLiftAfterClear else { return }
                            dragPoint = value.location
                            checkHit(at: value.location, in: size, hitRadius: nodeRadius * 1.24)
                        }
                        .onEnded { _ in
                            dragPoint = nil
                            awaitingLiftAfterClear = false
                        }
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(0.76), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.black.opacity(0.16), lineWidth: 1.6))
            .modifier(BrainShakeEffect(animatableData: CGFloat(session.shakeTrigger)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Connect Maze trail board")
            .accessibilityIdentifier("brain.stage")

            HStack {
                Text("MAZE #\(engine.boardIndex + 1)")
                Spacer()
                Text("LINKED \(engine.nextOrderIndex)/\(engine.nodes.count)")
            }
            .font(.system(size: 11, weight: .black, design: .monospaced))
            .foregroundStyle(ink.opacity(0.72))
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.78), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.black.opacity(0.12), lineWidth: 1))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain.controls")
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            wrongFlashTask?.cancel()
            engine = ConnectMazeEngine(seed: session.seed, difficulty: session.config.difficulty)
            dragPoint = nil
            awaitingLiftAfterClear = false
            wrongFlashNodeId = nil
        }
        .onDisappear {
            wrongFlashTask?.cancel()
        }
    }

    private func checkHit(at point: CGPoint, in size: CGSize, hitRadius: CGFloat) {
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
        guard let hit = closest else { return }

        // Avoid firing repeated wrong-node buzz while finger lingers on the same wrong circle
        if hit.node.id == wrongFlashNodeId { return }

        let res = engine.visit(nodeId: hit.node.id)
        switch res {
        case .ignored:
            break
        case .advanced:
            wrongFlashNodeId = nil
            session.recordCorrect(points: 30, playSound: false)
        case .boardCleared(let pairs, _):
            wrongFlashNodeId = nil
            dragPoint = nil
            awaitingLiftAfterClear = true
            let bonus = pairs * 45
            session.recordCorrect(points: bonus, roundCompleted: true, feedbackText: "MAZE CLEARED! +\(bonus)")
            engine.advanceToNextBoard()
        case .wrong(_, let expected):
            wrongFlashNodeId = hit.node.id
            session.recordWrong(feedbackText: "FIND \(expected) NEXT!")
            wrongFlashTask?.cancel()
            wrongFlashTask = Task {
                try? await Task.sleep(nanoseconds: 420_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run { wrongFlashNodeId = nil }
            }
        }
    }
}

// MARK: - 11. Number Cruncher View (DS Brain Age Animated Counting)

struct NumberCruncherGameView: View {
    @ObservedObject var session: BrainSessionViewModel
    @State private var engine: NumberCruncherEngine

    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: NumberCruncherEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        let trial = engine.currentTrial

        VStack(spacing: 10) {
            Text(trial.query.promptText)
                .font(.system(size: 16, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity)
                .background(Color(hex: 0x0E7490), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            TimelineView(.animation(minimumInterval: nil, paused: isUITestQuiesce)) { _ in
                let t = isUITestQuiesce ? 0.0 : MonotonicClock.nowSeconds()
                Canvas { context, size in
                    let baseFont = max(22, min(size.width, size.height) * 0.11)
                    for item in trial.items {
                        var px = CGFloat(item.normX) * size.width
                        var py = CGFloat(item.normY) * size.height
                        var angle: Double = 0.0
                        var scale = CGFloat(item.fontScale)

                        switch item.motion {
                        case .still:
                            break
                        case .sliding:
                            px += CGFloat(sin(t * 3.8 + item.phase)) * 18.0
                            py += CGFloat(cos(t * 2.6 + item.phase)) * 8.0
                        case .spinning:
                            angle = t * 3.4 + item.phase
                        case .pulsing:
                            scale *= CGFloat(0.76 + 0.42 * abs(sin(t * 4.2 + item.phase)))
                        }

                        var ctx = context
                        ctx.translateBy(x: px, y: py)
                        if angle != 0 {
                            ctx.rotate(by: .radians(angle))
                        }
                        ctx.scaleBy(x: scale, y: scale)

                        let digitText = Text("\(item.value)")
                            .font(.system(size: baseFont, weight: .black, design: .rounded))
                            .foregroundColor(Color(hex: item.color.hex))
                        ctx.draw(digitText, at: .zero)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.black.opacity(0.18), lineWidth: 1.8))
            .modifier(BrainShakeEffect(animatableData: CGFloat(session.shakeTrigger)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(trial.query.promptText)
            .accessibilityIdentifier("brain.stage")

            // Instant 1-tap 0-9 strip (zero extra Enter press needed!)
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
            engine = NumberCruncherEngine(seed: session.seed, difficulty: session.config.difficulty)
        }
    }

    private func quickDigitButton(_ digit: Int) -> some View {
        BrainTouchButton(
            accessibilityLabel: "Answer \(digit)",
            accessibilityId: "cruncher.key.\(digit)",
            isEnabled: session.phase == .playing,
            onTouchDown: { submit(digit) }
        ) { pressed in
            Text("\(digit)")
                .font(.system(size: 22, weight: .black, design: .rounded))
                .foregroundStyle(pressed ? .white : Color(red: 0.14, green: 0.16, blue: 0.22))
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(pressed ? Color(hex: 0x06B6D4) : Color.white, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(Color(hex: 0x0E7490).opacity(0.45), lineWidth: 1.6))
                .shadow(color: Color.black.opacity(pressed ? 0.04 : 0.12), radius: 2, y: 1.5)
        }
    }

    private func submit(_ guess: Int) {
        guard session.phase == .playing else { return }
        let expected = engine.currentTrial.expectedAnswer
        let ok = engine.answer(guess)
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
    @State private var engine: TimeLapseEngine

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: TimeLapseEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        let trial = engine.currentTrial
        let ink = Color(red: 0.14, green: 0.16, blue: 0.22)

        VStack(spacing: 12) {
            Text(trial.isMinimalDial ? "How much time passed? (Minimal Dial)" : "How much time passed from BEFORE to AFTER?")
                .font(.system(size: 12, weight: .black, design: .rounded))
                .foregroundStyle(ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.88), in: Capsule())
                .overlay(Capsule().stroke(Color(hex: 0x6366F1).opacity(0.35), lineWidth: 1.3))

            Spacer(minLength: 2)

            HStack(spacing: 10) {
                clockCard(
                    title: "BEFORE",
                    hour: trial.startHour,
                    minute: trial.startMinute,
                    minimal: trial.isMinimalDial,
                    tint: Color(hex: 0x4F46E5)
                )

                Image(systemName: "arrow.right")
                    .font(.system(size: 20, weight: .black))
                    .foregroundStyle(Color(hex: 0x4F46E5))

                clockCard(
                    title: "AFTER",
                    hour: trial.endHour,
                    minute: trial.endMinute,
                    minimal: trial.isMinimalDial,
                    tint: Color(hex: 0x059669)
                )
            }
            .modifier(BrainShakeEffect(animatableData: CGFloat(session.shakeTrigger)))
            .accessibilityElement(children: .combine)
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
            engine = TimeLapseEngine(seed: session.seed, difficulty: session.config.difficulty)
        }
    }

    private func clockCard(title: String, hour: Int, minute: Int, minimal: Bool, tint: Color) -> some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .black, design: .rounded))
                .tracking(1.6)
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(tint, in: Capsule())

            DSAnalogClockCanvas(hour: hour, minute: minute, minimal: minimal, accent: tint)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 162, maxHeight: 162)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(tint.opacity(0.32), lineWidth: 1.8))
        .shadow(color: Color.black.opacity(0.08), radius: 6, y: 3)
    }

    private func optionButton(_ option: TimeLapseOption, index: Int) -> some View {
        BrainTouchButton(
            accessibilityLabel: option.label,
            accessibilityId: "timeLapse.option.\(index)",
            isEnabled: session.phase == .playing,
            onTouchDown: { submit(option) }
        ) { pressed in
            Text(option.label)
                .font(.system(size: 20, weight: .black, design: .rounded))
                .foregroundStyle(pressed ? .white : Color(red: 0.14, green: 0.16, blue: 0.24))
                .frame(maxWidth: .infinity)
                .frame(height: 58)
                .background(pressed ? Color(hex: 0x4F46E5) : Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color(hex: 0x4F46E5).opacity(0.45), lineWidth: 1.8))
                .shadow(color: Color.black.opacity(pressed ? 0.04 : 0.12), radius: 2, y: 1.5)
        }
    }

    private func submit(_ option: TimeLapseOption) {
        guard session.phase == .playing else { return }
        let expected = engine.currentTrial.expectedLabel
        let ok = engine.answer(minutes: option.minutes)
        if ok {
            let pts = 110 * session.streakMultiplier
            session.recordCorrect(points: pts, roundCompleted: true, feedbackText: "\(expected) ✓  +\(pts)")
        } else {
            session.recordWrong(feedbackText: "ELAPSED: \(expected)", roundCompleted: true)
        }
    }
}

private struct DSAnalogClockCanvas: View {
    let hour: Int
    let minute: Int
    let minimal: Bool
    let accent: Color

    var body: some View {
        Canvas { context, size in
            let cx = size.width * 0.5
            let cy = size.height * 0.5
            let r = min(size.width, size.height) * 0.46
            let dialRect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)

            context.fill(Path(ellipseIn: dialRect), with: .color(.white))
            context.stroke(Path(ellipseIn: dialRect), with: .color(Color(red: 0.16, green: 0.18, blue: 0.24)), lineWidth: 3.0)

            // 60 minute ticks / 12 hour ticks
            for i in 0..<60 {
                let isHour = (i % 5 == 0)
                let a = Double(i) * (.pi / 30.0) - .pi * 0.5
                let inner = r * (isHour ? 0.82 : 0.90)
                let outer = r * 0.95
                var tick = Path()
                tick.move(to: CGPoint(x: cx + CGFloat(cos(a)) * inner, y: cy + CGFloat(sin(a)) * inner))
                tick.addLine(to: CGPoint(x: cx + CGFloat(cos(a)) * outer, y: cy + CGFloat(sin(a)) * outer))
                context.stroke(
                    tick,
                    with: .color(Color(red: 0.16, green: 0.18, blue: 0.24).opacity(isHour ? 0.92 : 0.35)),
                    lineWidth: isHour ? 2.2 : 1.0
                )
            }

            // Hour numbers (all 12 on Normal, 12/3/6/9 on Hard minimal dial)
            for h in 1...12 {
                if minimal && h % 3 != 0 { continue }
                let a = Double(h) * (.pi / 6.0) - .pi * 0.5
                let nr = r * 0.66
                let pt = CGPoint(x: cx + CGFloat(cos(a)) * nr, y: cy + CGFloat(sin(a)) * nr)
                let lbl = Text("\(h)")
                    .font(.system(size: max(9, r * 0.19), weight: .black, design: .rounded))
                    .foregroundColor(Color(red: 0.16, green: 0.18, blue: 0.24))
                context.draw(lbl, at: pt)
            }

            // Hour hand (smoothly advances with minutes!)
            let hourFrac = Double(hour % 12) + Double(minute) / 60.0
            let hourAngle = hourFrac * (.pi / 6.0) - .pi * 0.5
            var hourHand = Path()
            hourHand.move(to: CGPoint(x: cx, y: cy))
            hourHand.addLine(to: CGPoint(x: cx + CGFloat(cos(hourAngle)) * r * 0.48, y: cy + CGFloat(sin(hourAngle)) * r * 0.48))
            context.stroke(hourHand, with: .color(Color(red: 0.12, green: 0.14, blue: 0.20)), style: StrokeStyle(lineWidth: 4.6, lineCap: .round))

            // Minute hand
            let minAngle = Double(minute) * (.pi / 30.0) - .pi * 0.5
            var minHand = Path()
            minHand.move(to: CGPoint(x: cx, y: cy))
            minHand.addLine(to: CGPoint(x: cx + CGFloat(cos(minAngle)) * r * 0.72, y: cy + CGFloat(sin(minAngle)) * r * 0.72))
            context.stroke(minHand, with: .color(accent), style: StrokeStyle(lineWidth: 3.0, lineCap: .round))

            // Center cap
            let cap = CGRect(x: cx - 4.2, y: cy - 4.2, width: 8.4, height: 8.4)
            context.fill(Path(ellipseIn: cap), with: .color(Color(red: 0.12, green: 0.14, blue: 0.20)))
        }
    }
}
