import SwiftUI

// MARK: - 1. Speed Match View

struct SpeedMatchGameView: View {
    @ObservedObject var session: BrainSessionViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var engine: SpeedMatchEngine
    @State private var autoBeginTask: Task<Void, Never>?
    @State private var levelIntroTask: Task<Void, Never>?
    @State private var deckEffectTask: Task<Void, Never>?
    @State private var showingLevelIntro: Bool = !ArcadeTheme.isUITestQuiesce
    @State private var levelIntroCompletedLevel: Int? = nil
    @State private var levelIntroFillProgress: CGFloat = 0.0
    @State private var lastPresentedIntroLevel: Int = 0
    @State private var starterInputUnlockAt: Double = 0.0
    @State private var lastOutcomeFlash: Color?
    @State private var lastOutcomeWasCorrect: Bool = true
    @State private var lastSwipeMatched: Bool = true
    @State private var discardBump: Bool = false
    @State private var starterFillProgress: CGFloat = 0.0
    @State private var matchingInputUnlockAt: Double = 0.0
    @State private var levelUpShimmer: Bool = false

    private var isMotionOff: Bool { ArcadeTheme.isUITestQuiesce || reduceMotion }
    private var canInteract: Bool { session.phase == .playing && !session.isLocalEliminated }

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: SpeedMatchEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    private var levelRuleTitle: String {
        engine.nBack == 1
            ? "Match the previous card"
            : "Match \(engine.nBack) cards back"
    }

    private var levelRuleSubtitle: String {
        engine.nBack == 1
            ? "Remember the first card, then tap YES or NO."
            : "Memorize the next \(engine.nBack) cards, then compare \(engine.nBack) back."
    }

    private var promptText: String {
        if showingLevelIntro {
            return "Level \(engine.level) · \(levelRuleTitle)"
        }
        if !engine.hasStartedMatching {
            return "Memorize card \(engine.primingCardNumber) of \(engine.nBack)"
        }
        return engine.nBack == 1
            ? "Match the previous card?"
            : "Match \(engine.nBack) cards back?"
    }

    private var starterActionTitle: String {
        engine.primingCardNumber < engine.nBack
            ? "Next starter (\(engine.primingCardNumber)/\(engine.nBack))"
            : "Start matching"
    }

    var body: some View {
        VStack(spacing: 8) {
            if session.mode == .solo {
                soloModeToggle
            }

            levelProgressBar

            HStack(spacing: 7) {
                Text(promptText)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(ArcadeTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)

                if !showingLevelIntro && !engine.hasStartedMatching && engine.nBack > 1 {
                    if engine.nBack <= 6 {
                        HStack(spacing: 4) {
                            ForEach(0..<engine.nBack, id: \.self) { idx in
                                Circle()
                                    .fill(idx < engine.primingCardNumber ? Color(hex: 0xFFE082) : Color.white.opacity(0.28))
                                    .frame(width: 6, height: 6)
                            }
                        }
                        .accessibilityHidden(true)
                    } else {
                        Text("\(engine.primingCardNumber)/\(engine.nBack)")
                            .font(.system(size: 11, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(ArcadeTheme.inkOnGold)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Color(hex: 0xFFE082), in: Capsule())
                            .accessibilityHidden(true)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.30), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))

            // Adaptive layered draw/discard piles with keyed deck-deal slide transition per cardIndex
            GeometryReader { geo in
                let cardH = max(172, min(232, geo.size.height - 22))
                let cardW = min(214, cardH * 0.91)
                let backW = cardW * 0.95
                let backH = cardH * 0.95

                ZStack {
                    faceDownPileCard(width: backW, height: backH)
                        .offset(x: 24, y: 11)
                        .rotationEffect(.degrees(7.5))
                        .opacity(0.45)

                    faceDownPileCard(width: backW, height: backH)
                        .offset(x: 16, y: 7)
                        .rotationEffect(.degrees(4.5))
                        .opacity(0.82)

                    if engine.cardIndex > 0 {
                        let tilt: Double = lastSwipeMatched ? -5.0 : -8.5
                        faceDownPileCard(width: backW, height: backH)
                            .offset(x: -16, y: 7)
                            .rotationEffect(.degrees(discardBump ? tilt : -4.5))
                            .scaleEffect(discardBump ? 1.05 : 1.0)
                    }

                    if showingLevelIntro {
                        levelIntroCard(width: cardW, height: cardH)
                            .id("level-intro-\(engine.level)")
                            .transition(
                                isMotionOff
                                    ? .identity
                                    : .scale(scale: 0.92).combined(with: .opacity)
                            )
                    } else {
                        activeCard(
                            symbol: engine.currentSymbol,
                            cardNumber: engine.cardIndex + 1,
                            isStarter: !engine.hasStartedMatching,
                            primingNumber: engine.primingCardNumber,
                            nBack: engine.nBack,
                            width: cardW,
                            height: cardH
                        )
                        .id(engine.cardIndex)
                        .transition(
                            isMotionOff
                                ? .identity
                                : .asymmetric(
                                    insertion: .move(edge: .trailing)
                                        .combined(with: .scale(scale: 0.87))
                                        .combined(with: .opacity),
                                    removal: .move(edge: .leading)
                                        .combined(with: .scale(scale: 0.84))
                                        .combined(with: .opacity)
                                )
                        )
                    }

                    if let flashColor = lastOutcomeFlash {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(flashColor, lineWidth: 3.5)
                            .frame(width: cardW + 4, height: cardH + 4)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: lastOutcomeWasCorrect ? "checkmark.circle.fill" : "xmark.circle.fill")
                                    .font(.system(size: 24, weight: .black))
                                    .foregroundStyle(flashColor)
                                    .background(Color(hex: 0x161414), in: Circle())
                                    .padding(12)
                            }
                            .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: 256)
            .contentShape(Rectangle())
            .clipped()
            .brainShake(trigger: session.shakeTrigger, disabled: isMotionOff)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain.stage")
            .onTapGesture {
                guard canInteract else { return }
                if showingLevelIntro {
                    dismissLevelIntroAndDeal(triggeredAutomatically: false)
                } else if !engine.hasStartedMatching {
                    advanceStarter(triggeredAutomatically: false)
                }
            }

            if showingLevelIntro && session.phase == .playing {
                Text("Dealing Level \(engine.level) cards… or tap to start now")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(ArcadeTheme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
            } else if !engine.hasStartedMatching && session.phase == .playing {
                Text(engine.primingCardNumber < engine.nBack ? "Showing next starter… or tap card" : "Dealing match card… or tap card")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(ArcadeTheme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
            } else {
                Text("Streak \(session.localStreak) · \(session.streakMultiplier)× multiplier")
                    .font(.system(size: 12, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.textSecondary)
            }

            Group {
                if showingLevelIntro {
                    BrainTouchButton(
                        accessibilityLabel: "Start Level \(engine.level), \(levelRuleTitle)",
                        accessibilityId: "speedMatch.continueLevelButton",
                        isEnabled: canInteract,
                        onTouchDown: { dismissLevelIntroAndDeal(triggeredAutomatically: false) }
                    ) { pressed in
                        ZStack(alignment: .bottomLeading) {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color(hex: 0xFCD34D).opacity(pressed ? 0.84 : 1.0))

                            if !isMotionOff && session.phase == .playing {
                                GeometryReader { barGeo in
                                    Rectangle()
                                        .fill(Color(hex: 0x92400E).opacity(0.28))
                                        .frame(width: barGeo.size.width * levelIntroFillProgress, height: 5)
                                        .frame(maxHeight: .infinity, alignment: .bottom)
                                }
                            }

                            HStack(spacing: 8) {
                                Text("Deal Level \(engine.level) cards")
                                    .font(.system(size: 17, weight: .black))
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 19, weight: .bold))
                            }
                            .foregroundStyle(ArcadeTheme.inkOnGold)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.45), lineWidth: 1.2))
                        .shadow(color: Color.black.opacity(pressed ? 0.14 : 0.32), radius: pressed ? 4 : 10, y: pressed ? 2 : 5)
                    }
                } else if engine.hasStartedMatching {
                    HStack(spacing: 12) {
                        BrainTouchButton(
                            accessibilityLabel: "No Match",
                            accessibilityId: "speedMatch.noButton",
                            isEnabled: canInteract,
                            onTouchDown: { submit(matches: false) }
                        ) { pressed in
                            HStack(spacing: 8) {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 21, weight: .bold))
                                Text("NO")
                                    .font(.system(size: 21, weight: .black))
                                    .fontWidth(.condensed)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 60)
                            .background(
                                LinearGradient(
                                    colors: [
                                        Color(hex: 0xDC2626).opacity(pressed ? 0.80 : 1.0),
                                        Color(hex: 0xB91C1C).opacity(pressed ? 0.80 : 1.0)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                            )
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.28), lineWidth: 1.2))
                            .shadow(color: Color.black.opacity(pressed ? 0.16 : 0.34), radius: pressed ? 4 : 10, y: pressed ? 2 : 5)
                        }

                        BrainTouchButton(
                            accessibilityLabel: "Yes Match",
                            accessibilityId: "speedMatch.yesButton",
                            isEnabled: canInteract,
                            onTouchDown: { submit(matches: true) }
                        ) { pressed in
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 21, weight: .bold))
                                Text("YES")
                                    .font(.system(size: 21, weight: .black))
                                    .fontWidth(.condensed)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 60)
                            .background(
                                LinearGradient(
                                    colors: [
                                        Color(hex: 0x16A34A).opacity(pressed ? 0.80 : 1.0),
                                        Color(hex: 0x15803D).opacity(pressed ? 0.80 : 1.0)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                            )
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.28), lineWidth: 1.2))
                            .shadow(color: Color.black.opacity(pressed ? 0.16 : 0.34), radius: pressed ? 4 : 10, y: pressed ? 2 : 5)
                        }
                    }
                } else {
                    BrainTouchButton(
                        accessibilityLabel: starterActionTitle,
                        accessibilityId: "speedMatch.nextStarterButton",
                        isEnabled: canInteract,
                        onTouchDown: { advanceStarter(triggeredAutomatically: false) }
                    ) { pressed in
                        ZStack(alignment: .bottomLeading) {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color(hex: 0xFCD34D).opacity(pressed ? 0.84 : 1.0))

                            if !isMotionOff && session.phase == .playing {
                                GeometryReader { barGeo in
                                    Rectangle()
                                        .fill(Color(hex: 0x92400E).opacity(0.28))
                                        .frame(width: barGeo.size.width * starterFillProgress, height: 5)
                                        .frame(maxHeight: .infinity, alignment: .bottom)
                                }
                            }

                            HStack(spacing: 8) {
                                Text(starterActionTitle)
                                    .font(.system(size: 17, weight: .black))
                                Image(systemName: "arrow.right.circle.fill")
                                    .font(.system(size: 19, weight: .bold))
                            }
                            .foregroundStyle(ArcadeTheme.inkOnGold)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.45), lineWidth: 1.2))
                        .shadow(color: Color.black.opacity(pressed ? 0.14 : 0.32), radius: pressed ? 4 : 10, y: pressed ? 2 : 5)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brain.controls")
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            resetEngine()
        }
        .onChange(of: session.phase) { _, newPhase in
            if newPhase == .playing && !engine.hasStartedMatching && !session.isLocalEliminated {
                if lastPresentedIntroLevel != engine.level {
                    presentLevelIntro(completedLevel: nil)
                } else if !showingLevelIntro {
                    scheduleStarterAdvance()
                }
            } else if newPhase != .playing {
                autoBeginTask?.cancel()
                levelIntroTask?.cancel()
                starterFillProgress = 0.0
                levelIntroFillProgress = 0.0
            }
        }
        .onChange(of: session.isLocalEliminated) { _, eliminated in
            if eliminated {
                autoBeginTask?.cancel()
                levelIntroTask?.cancel()
                starterFillProgress = 0.0
                levelIntroFillProgress = 0.0
            }
        }
        .onAppear {
            if canInteract && !engine.hasStartedMatching {
                if lastPresentedIntroLevel != engine.level {
                    presentLevelIntro(completedLevel: nil)
                } else if !showingLevelIntro {
                    scheduleStarterAdvance()
                }
            }
        }
        .onDisappear {
            autoBeginTask?.cancel()
            levelIntroTask?.cancel()
            deckEffectTask?.cancel()
        }
    }

    private var soloModeToggle: some View {
        let secs = Int((session.config.durationSeconds > 0 ? session.config.durationSeconds : 60.0).rounded())
        let lives = session.config.livesCount ?? max(1, session.maxLives > 0 ? session.maxLives : 3)
        let livesLabel = lives == 1 ? "1 Life" : "\(lives) Lives"
        return HStack(spacing: 3) {
            modeOptionButton(title: "\(secs)s", systemImage: "timer", isSelected: !session.usesLives) {
                guard session.usesLives else { return }
                ArcadeFeedback.shared.playButtonTap()
                session.switchSoloMode(useLives: false)
            }
            modeOptionButton(title: livesLabel, systemImage: "heart.fill", isSelected: session.usesLives) {
                guard !session.usesLives else { return }
                ArcadeFeedback.shared.playButtonTap()
                session.switchSoloMode(useLives: true)
            }
        }
        .padding(2)
        .background(Color.black.opacity(0.30), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("speedMatch.modeToggle")
    }

    private func modeOptionButton(
        title: String,
        systemImage: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .bold))
                Text(title)
                    .font(.system(size: 12, weight: .bold))
            }
            .foregroundStyle(isSelected ? ArcadeTheme.stageInk : ArcadeTheme.textPrimary.opacity(0.86))
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(isSelected ? ArcadeTheme.stageWhite : Color.clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var levelProgressBar: some View {
        VStack(spacing: 5) {
            HStack(spacing: 7) {
                Text("LEVEL \(engine.level)")
                    .font(.system(size: 12, weight: .black))
                    .foregroundStyle(ArcadeTheme.textPrimary)
                Text("\(engine.nBack)-BACK")
                    .font(.system(size: 11, weight: .black))
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.inkOnGold)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color(hex: 0xFCD34D), in: Capsule())
                Spacer()
                Text("\(engine.levelProgress)/\(engine.cardsPerLevel)")
                    .font(.system(size: 12, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.textPrimary.opacity(0.92))
            }

            HStack(spacing: 4) {
                ForEach(0..<engine.cardsPerLevel, id: \.self) { idx in
                    Capsule()
                        .fill(idx < engine.levelProgress ? Color(hex: 0x34D399) : Color.white.opacity(0.20))
                        .frame(height: 5.5)
                }
            }
            .animation(isMotionOff ? nil : .spring(response: 0.24, dampingFraction: 0.80), value: engine.levelProgress)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 7)
        .frame(maxWidth: 324)
        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(levelUpShimmer ? ArcadeTheme.gold.opacity(0.88) : Color.white.opacity(0.14), lineWidth: levelUpShimmer ? 1.8 : 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Level \(engine.level), \(engine.nBack) back, \(engine.levelProgress) of \(engine.cardsPerLevel) completed")
    }

    private func faceDownPileCard(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0x4A1D1B), Color(hex: 0x261014)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Canvas { context, size in
                let step: CGFloat = 16
                var lattice = Path()
                var x: CGFloat = -size.height
                while x < size.width + size.height {
                    lattice.move(to: CGPoint(x: x, y: 0))
                    lattice.addLine(to: CGPoint(x: x + size.height, y: size.height))
                    lattice.move(to: CGPoint(x: x, y: size.height))
                    lattice.addLine(to: CGPoint(x: x + size.height, y: 0))
                    x += step
                }
                context.stroke(lattice, with: .color(Color(hex: 0xFCD34D).opacity(0.13)), lineWidth: 1)

                let cx = size.width * 0.5
                let cy = size.height * 0.5
                let r: CGFloat = min(size.width, size.height) * 0.14
                var crest = Path()
                crest.move(to: CGPoint(x: cx, y: cy - r))
                crest.addLine(to: CGPoint(x: cx + r * 0.78, y: cy))
                crest.addLine(to: CGPoint(x: cx, y: cy + r))
                crest.addLine(to: CGPoint(x: cx - r * 0.78, y: cy))
                crest.closeSubpath()
                context.fill(crest, with: .color(Color(hex: 0xFCD34D).opacity(0.24)))
            }
            .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .strokeBorder(Color(hex: 0xFCD34D).opacity(0.30), lineWidth: 1)
            )
            .padding(8)
            .drawingGroup()
        }
        .frame(width: width, height: height)
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.24), lineWidth: 1.2)
        )
        .shadow(color: Color.black.opacity(0.36), radius: 10, y: 5)
        .accessibilityHidden(true)
    }

    private func activeCard(
        symbol: SpeedMatchSymbol,
        cardNumber: Int,
        isStarter: Bool,
        primingNumber: Int,
        nBack: Int,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        let emblemSide = min(width * 0.54, height * 0.48)
        let pipSide: CGFloat = 17

        return RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Color(hex: 0xFDFBF7), Color(hex: 0xEFE9DC)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: width, height: height)
            .overlay(
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .strokeBorder(Color(hex: symbol.colorHex).opacity(0.22), lineWidth: 1)
                    .padding(6)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.90), lineWidth: 1.4)
            )
            .shadow(color: Color.black.opacity(0.40), radius: 16, y: 8)
            .overlay(
                VStack(spacing: 6) {
                    HStack {
                        HStack(spacing: 5) {
                            SpeedMatchEmblemCanvas(symbol: symbol, isPip: true)
                                .frame(width: pipSide, height: pipSide)
                            Text("#\(cardNumber)")
                                .font(.system(size: 11, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(Color(hex: 0x3D3A36))
                        }
                        Spacer()
                        if isStarter {
                            Text(nBack > 1 ? "STARTER \(primingNumber)/\(nBack)" : "STARTER")
                                .font(.system(size: 11, weight: .black))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2.5)
                                .background(Color(hex: 0xB45309), in: Capsule())
                        } else {
                            Text("\(nBack)-BACK")
                                .font(.system(size: 11, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(Color(hex: 0x3D3A36))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.black.opacity(0.07), in: Capsule())
                        }
                    }
                    .padding(.horizontal, 14)

                    Spacer(minLength: 2)

                    SpeedMatchEmblemCanvas(symbol: symbol, isPip: false)
                        .frame(width: emblemSide, height: emblemSide)
                        .shadow(color: Color(hex: symbol.deepColorHex).opacity(0.28), radius: 8, y: 4)

                    Text(symbol.displayName.uppercased())
                        .font(.system(size: 12.5, weight: .black))
                        .tracking(1.6)
                        .foregroundStyle(Color(hex: 0x3A3632))

                    Spacer(minLength: 0)

                    HStack {
                        Spacer()
                        SpeedMatchEmblemCanvas(symbol: symbol, isPip: true)
                            .frame(width: pipSide, height: pipSide)
                            .rotationEffect(.degrees(180))
                    }
                    .padding(.horizontal, 14)
                }
                .padding(.vertical, 12)
            )
    }

    private func levelIntroCard(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Color(hex: 0x2C181C), Color(hex: 0x170D12)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: width, height: height)
            .overlay(
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .strokeBorder(Color(hex: 0xFCD34D).opacity(0.38), lineWidth: 1.2)
                    .padding(6)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color(hex: 0xFCD34D).opacity(0.75), lineWidth: 1.6)
            )
            .shadow(color: Color.black.opacity(0.45), radius: 16, y: 8)
            .overlay(
                VStack(spacing: 8) {
                    if let completed = levelIntroCompletedLevel {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 11, weight: .bold))
                            Text("LEVEL \(completed) COMPLETE")
                                .font(.system(size: 11, weight: .black))
                                .tracking(0.8)
                        }
                        .foregroundStyle(ArcadeTheme.stageInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(ArcadeTheme.mint, in: Capsule())
                    } else {
                        Text("\(engine.nBack)-BACK RULE")
                            .font(.system(size: 11, weight: .black))
                            .tracking(0.8)
                            .foregroundStyle(ArcadeTheme.inkOnGold)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(Color(hex: 0xFCD34D), in: Capsule())
                    }

                    Text("LEVEL \(engine.level)")
                        .font(.system(size: 32, weight: .black))
                        .fontWidth(.condensed)
                        .foregroundStyle(Color(hex: 0xFEF3C7))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    Text(levelRuleTitle)
                        .font(.system(size: 16.5, weight: .black))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.84)

                    Text(levelRuleSubtitle)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.76))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .minimumScaleFactor(0.82)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            )
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("speedMatch.levelIntroCard")
    }

    private func resetEngine() {
        autoBeginTask?.cancel()
        levelIntroTask?.cancel()
        deckEffectTask?.cancel()
        lastOutcomeFlash = nil
        discardBump = false
        starterFillProgress = 0.0
        levelIntroFillProgress = 0.0
        matchingInputUnlockAt = 0.0
        starterInputUnlockAt = 0.0
        levelUpShimmer = false
        levelIntroCompletedLevel = nil
        lastPresentedIntroLevel = 0
        showingLevelIntro = !ArcadeTheme.isUITestQuiesce
        engine = SpeedMatchEngine(seed: session.seed, difficulty: session.config.difficulty)
        if canInteract {
            presentLevelIntro(completedLevel: nil)
        }
    }

    private func presentLevelIntro(completedLevel: Int?) {
        autoBeginTask?.cancel()
        levelIntroTask?.cancel()
        starterFillProgress = 0.0
        levelIntroFillProgress = 0.0
        lastPresentedIntroLevel = engine.level
        levelIntroCompletedLevel = completedLevel

        guard !ArcadeTheme.isUITestQuiesce else {
            showingLevelIntro = false
            engine.beginMatching()
            return
        }

        if isMotionOff {
            showingLevelIntro = true
        } else {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                showingLevelIntro = true
            }
        }

        let delaySeconds: Double = completedLevel == nil ? 1.55 : 1.95
        let delayNs = UInt64(delaySeconds * 1_000_000_000.0)
        if !isMotionOff {
            withAnimation(.linear(duration: delaySeconds)) {
                levelIntroFillProgress = 1.0
            }
        }
        levelIntroTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled else { return }
            if showingLevelIntro && canInteract {
                dismissLevelIntroAndDeal(triggeredAutomatically: true)
            }
        }
    }

    private func dismissLevelIntroAndDeal(triggeredAutomatically: Bool) {
        guard showingLevelIntro, canInteract else { return }
        levelIntroTask?.cancel()
        levelIntroFillProgress = 0.0
        starterInputUnlockAt = triggeredAutomatically ? MonotonicClock.nowSeconds() + 0.18 : MonotonicClock.nowSeconds() + 0.14
        if isMotionOff {
            showingLevelIntro = false
        } else {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.80)) {
                showingLevelIntro = false
            }
        }
        ArcadeFeedback.shared.playKeyClick()
        scheduleStarterAdvance()
    }

    private func scheduleStarterAdvance() {
        autoBeginTask?.cancel()
        guard !showingLevelIntro else { return }
        guard !ArcadeTheme.isUITestQuiesce else {
            engine.beginMatching()
            return
        }
        let delaySeconds: Double = engine.level == 1 ? 1.05 : 1.45
        let delayNs = UInt64(delaySeconds * 1_000_000_000.0)
        starterFillProgress = 0.0
        if !isMotionOff {
            withAnimation(.linear(duration: delaySeconds)) {
                starterFillProgress = 1.0
            }
        }
        autoBeginTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled else { return }
            if !showingLevelIntro && !engine.hasStartedMatching && canInteract {
                advanceStarter(triggeredAutomatically: true)
            }
        }
    }

    private func advanceStarter(triggeredAutomatically: Bool) {
        guard !showingLevelIntro, !engine.hasStartedMatching, canInteract else { return }
        if !triggeredAutomatically && MonotonicClock.nowSeconds() < starterInputUnlockAt {
            return
        }
        autoBeginTask?.cancel()
        starterFillProgress = 0.0
        lastSwipeMatched = true
        let startedMatching: Bool
        if isMotionOff {
            startedMatching = engine.advanceStarterCard()
        } else {
            startedMatching = withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                engine.advanceStarterCard()
            }
        }
        if startedMatching && triggeredAutomatically {
            // Brief latch prevents a thumb reaching for "Start matching" from tripping NO/YES on frame 0.
            matchingInputUnlockAt = MonotonicClock.nowSeconds() + 0.20
        } else {
            matchingInputUnlockAt = 0.0
        }
        ArcadeFeedback.shared.playKeyClick()
        triggerDeckEffect(flash: nil, wasCorrect: true, didLevelUp: false)
        if !startedMatching && canInteract {
            scheduleStarterAdvance()
        }
    }

    private func submit(matches: Bool) {
        guard canInteract, !showingLevelIntro, engine.hasStartedMatching else { return }
        guard MonotonicClock.nowSeconds() >= matchingInputUnlockAt else { return }
        lastSwipeMatched = matches
        let outcome: SpeedMatchAnswerOutcome?
        if isMotionOff {
            outcome = engine.submitAnswer(matchesTarget: matches)
        } else {
            outcome = withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                engine.submitAnswer(matchesTarget: matches)
            }
        }
        guard let outcome else { return }
        if outcome.isCorrect {
            let pts = 50 * session.streakMultiplier
            if outcome.didLevelUp {
                session.recordCorrect(
                    points: pts + 100,
                    roundCompleted: true,
                    feedbackText: "LEVEL \(outcome.newLevel)! MATCH \(outcome.newLevel) CARDS BACK"
                )
                triggerDeckEffect(flash: ArcadeTheme.gold, wasCorrect: true, didLevelUp: true)
                if canInteract {
                    presentLevelIntro(completedLevel: outcome.previousLevel)
                }
            } else {
                session.recordCorrect(
                    points: pts,
                    feedbackText: matches ? "MATCH! +\(pts)" : "DIFFERENT! +\(pts)"
                )
                triggerDeckEffect(flash: Color(hex: 0x22C55E), wasCorrect: true, didLevelUp: false)
            }
        } else {
            let expectedName = outcome.expectedSymbol.displayName.uppercased()
            let message = outcome.previousLevel == 1
                ? "PREVIOUS WAS \(expectedName)"
                : "\(outcome.previousLevel) BACK WAS \(expectedName)"
            session.recordWrong(feedbackText: message)
            triggerDeckEffect(flash: Color(hex: 0xEF4444), wasCorrect: false, didLevelUp: false)
        }
    }

    private func triggerDeckEffect(flash: Color?, wasCorrect: Bool, didLevelUp: Bool) {
        guard !isMotionOff else { return }
        deckEffectTask?.cancel()
        lastOutcomeWasCorrect = wasCorrect
        lastOutcomeFlash = flash
        if didLevelUp {
            levelUpShimmer = true
        }
        withAnimation(.easeOut(duration: 0.09)) {
            discardBump = true
        }
        deckEffectTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 110_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.14)) {
                discardBump = false
            }
            if flash != nil || didLevelUp {
                try? await Task.sleep(nanoseconds: didLevelUp ? 340_000_000 : 150_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.14)) {
                    lastOutcomeFlash = nil
                    levelUpShimmer = false
                }
            }
        }
    }
}

private struct SpeedMatchEmblemCanvas: View {
    let symbol: SpeedMatchSymbol
    let isPip: Bool

    var body: some View {
        Canvas { context, size in
            let s = min(size.width, size.height)
            let cx = size.width * 0.5
            let cy = size.height * 0.5
            let r = s * 0.44
            let light = Color(hex: symbol.colorHex)
            let deep = Color(hex: symbol.deepColorHex)
            let fill = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [light, deep]),
                startPoint: CGPoint(x: cx - r, y: cy - r),
                endPoint: CGPoint(x: cx + r, y: cy + r)
            )
            let shape = emblemPath(center: CGPoint(x: cx, y: cy), radius: r)
            context.fill(shape, with: fill)

            if !isPip {
                var inner = Path()
                let ir = r * 0.56
                inner.addEllipse(in: CGRect(x: cx - ir * 0.85, y: cy - ir * 1.05, width: ir * 1.4, height: ir * 0.9))
                context.drawLayer { layer in
                    layer.clip(to: shape)
                    layer.fill(inner, with: .color(Color.white.opacity(0.28)))
                }
                context.stroke(shape, with: .color(deep.opacity(0.55)), lineWidth: 2.0)
            }
        }
        .accessibilityHidden(true)
    }

    private func emblemPath(center c: CGPoint, radius r: CGFloat) -> Path {
        switch symbol {
        case .circle:
            return Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        case .square:
            let side = r * 1.76
            return Path(roundedRect: CGRect(x: c.x - side * 0.5, y: c.y - side * 0.5, width: side, height: side), cornerRadius: r * 0.24)
        case .triangle:
            var p = Path()
            for i in 0..<3 {
                let a = Double(i) * (.pi * 2.0 / 3.0) - .pi * 0.5
                let pt = CGPoint(x: c.x + CGFloat(cos(a)) * r * 1.06, y: c.y + r * 0.14 + CGFloat(sin(a)) * r * 1.06)
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            p.closeSubpath()
            return p
        case .diamond:
            var p = Path()
            p.move(to: CGPoint(x: c.x, y: c.y - r * 1.08))
            p.addLine(to: CGPoint(x: c.x + r * 0.86, y: c.y))
            p.addLine(to: CGPoint(x: c.x, y: c.y + r * 1.08))
            p.addLine(to: CGPoint(x: c.x - r * 0.86, y: c.y))
            p.closeSubpath()
            return p
        case .star:
            var p = Path()
            let innerR = r * 0.46
            for i in 0..<10 {
                let rad = i.isMultiple(of: 2) ? r * 1.08 : innerR
                let a = Double(i) * (.pi / 5.0) - .pi * 0.5
                let pt = CGPoint(x: c.x + CGFloat(cos(a)) * rad, y: c.y + r * 0.05 + CGFloat(sin(a)) * rad)
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            p.closeSubpath()
            return p
        case .hexagon:
            var p = Path()
            for i in 0..<6 {
                let a = Double(i) * (.pi / 3.0) - .pi * 0.5
                let pt = CGPoint(x: c.x + CGFloat(cos(a)) * r * 1.02, y: c.y + CGFloat(sin(a)) * r * 1.02)
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            p.closeSubpath()
            return p
        case .clover:
            var p = Path()
            let lobeR = r * 0.44
            let offsets: [(CGFloat, CGFloat)] = [(0, -r * 0.40), (-r * 0.42, r * 0.16), (r * 0.42, r * 0.16)]
            for (ox, oy) in offsets {
                p.addEllipse(in: CGRect(x: c.x + ox - lobeR, y: c.y + oy - lobeR, width: lobeR * 2, height: lobeR * 2))
            }
            p.move(to: CGPoint(x: c.x - r * 0.10, y: c.y + r * 0.25))
            p.addLine(to: CGPoint(x: c.x + r * 0.10, y: c.y + r * 0.25))
            p.addLine(to: CGPoint(x: c.x + r * 0.20, y: c.y + r * 0.94))
            p.addLine(to: CGPoint(x: c.x - r * 0.20, y: c.y + r * 0.94))
            p.closeSubpath()
            return p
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
    @State private var previewProgress: CGFloat = 1.0
    @State private var clearPulse: Bool = false
    @State private var phaseTask: Task<Void, Never>?

    private var isMotionOff: Bool { ArcadeTheme.isUITestQuiesce || reduceMotion }

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: MemoryMatrixEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        let remainingCount = max(0, engine.targetTiles.count - engine.foundTiles.count)
        let statusLabel: String = {
            if isPreviewing {
                return "MEMORIZE \(engine.tileCount) TILES"
            }
            if isRevealingOutcome {
                return engine.wrongTile == nil ? "BOARD CLEARED!" : "MISSED — STUDY PATTERN"
            }
            return "FIND \(remainingCount) LEFT"
        }()

        VStack(spacing: 10) {
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    Label("\(engine.rows)×\(engine.cols) GRID", systemImage: "square.grid.3x3.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color(hex: 0x2DD4BF))
                    Text("·")
                        .foregroundStyle(.white.opacity(0.4))
                    Text(statusLabel)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(ArcadeTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Color.black.opacity(0.30), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))

                GeometryReader { barGeo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.10))
                        Capsule()
                            .fill(Color(hex: 0x2DD4BF))
                            .frame(width: barGeo.size.width * (isPreviewing ? previewProgress : 0.0))
                    }
                }
                .frame(maxWidth: 220)
                .frame(height: 3.5)
                .opacity(isPreviewing ? 1.0 : 0.0)
            }

            GeometryReader { geo in
                let maxBoardW = max(120, geo.size.width - 36)
                let maxBoardH = max(120, geo.size.height - 36)
                let spacing: CGFloat = engine.cols >= 6 ? 6 : 8
                let tileW = (maxBoardW - spacing * CGFloat(engine.cols - 1)) / CGFloat(engine.cols)
                let tileH = (maxBoardH - spacing * CGFloat(engine.rows - 1)) / CGFloat(engine.rows)
                let tileSide = max(28, min(tileW, tileH, 76))

                ZStack {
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
                    .id(engine.boardIndex)
                    .padding(14)
                    .background(
                        LinearGradient(
                            colors: [Color(hex: 0x101C22).opacity(0.92), Color(hex: 0x0A1116).opacity(0.96)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(
                                clearPulse ? Color(hex: 0x2DD4BF).opacity(0.85) : Color.white.opacity(0.14),
                                lineWidth: clearPulse ? 2.2 : 1.3
                            )
                    )
                    .shadow(color: Color.black.opacity(0.42), radius: 18, y: 8)
                    .brainShake(trigger: session.shakeTrigger, disabled: isMotionOff)

                    if clearPulse && !isMotionOff {
                        Circle()
                            .stroke(Color(hex: 0x5EEAD4).opacity(0.45), lineWidth: 3)
                            .frame(width: min(maxBoardW, maxBoardH) * 0.85, height: min(maxBoardW, maxBoardH) * 0.85)
                            .allowsHitTesting(false)
                            .transition(.scale(scale: 0.45).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brain.stage")

            HStack {
                Text("BOARD #\(engine.boardIndex + 1)")
                Spacer()
                Text("PEAK \(engine.peakTileCount) TILES")
            }
            .font(.system(size: 11, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(ArcadeTheme.textSecondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain.controls")
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            resetEngine()
        }
        .onChange(of: session.phase) { _, newPhase in
            if newPhase == .playing && !session.isLocalEliminated {
                startPreviewTimer()
            } else {
                phaseTask?.cancel()
            }
        }
        .onChange(of: session.isLocalEliminated) { _, eliminated in
            if eliminated {
                phaseTask?.cancel()
            }
        }
        .onAppear {
            if session.phase == .playing && !session.isLocalEliminated {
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
        let isMissedReveal = isRevealingOutcome && isTarget && !isFound

        let fill: Color = {
            if isWrong { return Color(hex: 0xDC2626) }
            if isFound { return Color(hex: 0x14B8A6) }
            if isPreviewing && isTarget { return Color(hex: 0x2DD4BF) }
            if isMissedReveal { return Color(hex: 0x0F766E).opacity(0.55) }
            return Color(hex: 0x17262E)
        }()

        let canTap = session.phase == .playing && !session.isLocalEliminated && !isPreviewing && !isRevealingOutcome && !isFound
        let isLit = (isPreviewing && isTarget) || isFound || isMissedReveal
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
            ZStack {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: isLit
                                ? [fill, fill.opacity(0.80)]
                                : [fill, Color(hex: 0x101A20)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(isLit ? 0.30 : 0.06), .clear],
                                    startPoint: .top,
                                    endPoint: .center
                                )
                            )
                            .padding(1.5)
                    )

                if isMissedReveal {
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(Color(hex: 0x5EEAD4).opacity(0.92), style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
                } else {
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(
                            Color.white.opacity((isPreviewing && isTarget) || isFound ? 0.85 : 0.14),
                            lineWidth: isFound ? 1.8 : 1.2
                        )
                }

                if isWrong {
                    Image(systemName: "xmark")
                        .font(.system(size: max(12, side * 0.36), weight: .black))
                        .foregroundStyle(.white)
                        .accessibilityHidden(true)
                } else if (isPreviewing && isTarget) || isFound {
                    Image(systemName: "diamond.fill")
                        .font(.system(size: max(9, side * 0.24), weight: .bold))
                        .foregroundStyle(Color.white.opacity(isFound ? 0.72 : 0.42))
                        .accessibilityHidden(true)
                }
            }
            .shadow(
                color: Color.black.opacity(isLit ? 0.30 : 0.24),
                radius: isLit ? 6 : 3,
                y: 2
            )
            .rotation3DEffect(
                .degrees(!isMotionOff ? (isWrong ? 14 : (isLit ? 0 : -15)) : 0),
                axis: (x: 1, y: 0, z: 0),
                perspective: 0.52
            )
            .scaleEffect((pressed && canTap) ? 0.92 : (isFound ? 1.03 : (isWrong ? 0.93 : 1.0)))
            .animation(
                isMotionOff
                    ? nil
                    : .spring(response: 0.25, dampingFraction: 0.70).delay(isPreviewing ? Double(coord.row + coord.col) * 0.022 : 0),
                value: isLit
            )
            .animation(isMotionOff ? nil : .spring(response: 0.18, dampingFraction: 0.64), value: isFound)
            .frame(width: side, height: side)
        }
    }

    private func resetEngine() {
        phaseTask?.cancel()
        engine = MemoryMatrixEngine(seed: session.seed, difficulty: session.config.difficulty)
        isPreviewing = true
        isRevealingOutcome = false
        previewProgress = 1.0
        clearPulse = false
        if session.phase == .playing && !session.isLocalEliminated {
            startPreviewTimer()
        }
    }

    private func startPreviewTimer() {
        phaseTask?.cancel()
        isPreviewing = true
        isRevealingOutcome = false
        clearPulse = false
        previewProgress = 1.0
        guard !ArcadeTheme.isUITestQuiesce else { return }
        let previewSecs = engine.previewDurationSeconds
        let previewNs = UInt64(previewSecs * 1_000_000_000.0)
        if !isMotionOff {
            withAnimation(.linear(duration: previewSecs)) {
                previewProgress = 0.0
            }
        }
        phaseTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: previewNs)
            guard !Task.isCancelled, session.phase == .playing, !session.isLocalEliminated else { return }
            if isMotionOff {
                isPreviewing = false
            } else {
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
            if !isMotionOff {
                withAnimation(.easeOut(duration: 0.28)) {
                    clearPulse = true
                }
            }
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
        phaseTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled, session.phase == .playing, !session.isLocalEliminated else { return }
            engine.advanceToNextBoard()
            startPreviewTimer()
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

    private var canInteract: Bool { session.phase == .playing && !session.isLocalEliminated }

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: LostInMigrationEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        let isMotionOff = ArcadeTheme.isUITestQuiesce || reduceMotion
        let isTimelinePaused = isMotionOff || scenePhase != .active || session.phase == .finished

        VStack(spacing: 10) {
            Text("Swipe the direction the center bird faces")
                .font(.system(size: 12.5, weight: .bold))
                .foregroundStyle(ArcadeTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.28), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))

            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: isTimelinePaused)) { _ in
                let t = isMotionOff ? 0.0 : MonotonicClock.nowSeconds()
                let elapsed = isMotionOff ? 1.0 : max(0.0, t - transitionStartTime)
                Canvas { context, size in
                    drawSunsetSky(context: &context, size: size, time: t)

                    if let prev = departingTrial, elapsed < 0.24 {
                        drawDepartingFlock(
                            context: &context,
                            size: size,
                            trial: prev,
                            time: t,
                            progress: elapsed / 0.24
                        )
                    }

                    if let prev = departingTrial, elapsed < 0.30, !isMotionOff {
                        drawFeatherPuffs(
                            context: &context,
                            size: size,
                            origin: flockCenter(for: prev, in: size),
                            direction: departingSwipeDir,
                            seedIndex: prev.index,
                            elapsed: elapsed
                        )
                    }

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
                        Color(red: 0.96, green: 0.52, blue: 0.38),
                        Color(red: 0.98, green: 0.76, blue: 0.50),
                        Color(red: 0.56, green: 0.26, blue: 0.44)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.white.opacity(0.32), lineWidth: 1.4))
            .shadow(color: Color.black.opacity(0.32), radius: 14, y: 6)
            .brainShake(trigger: session.shakeTrigger, disabled: isMotionOff)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Bird flock arena. Swipe up, down, left, or right.")
            .accessibilityAction(named: "Swipe Up") { handleAnswer(.up) }
            .accessibilityAction(named: "Swipe Down") { handleAnswer(.down) }
            .accessibilityAction(named: "Swipe Left") { handleAnswer(.left) }
            .accessibilityAction(named: "Swipe Right") { handleAnswer(.right) }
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
            DragGesture(minimumDistance: 12)
                .updating($isSwipeActive) { _, state, _ in
                    state = true
                }
                .onChanged { value in
                    guard !swipeHandled, canInteract else { return }
                    let dx = value.translation.width
                    let dy = value.translation.height
                    let dist = hypot(dx, dy)
                    if dist >= 18 {
                        commitSwipe(dx: dx, dy: dy)
                    } else if !ArcadeTheme.isUITestQuiesce {
                        liveDragOffset = CGSize(
                            width: min(max(dx * 0.42, -12), 12),
                            height: min(max(dy * 0.42, -12), 12)
                        )
                    }
                }
                .onEnded { value in
                    if !swipeHandled, canInteract {
                        let dx = value.translation.width
                        let dy = value.translation.height
                        let pdx = value.predictedEndTranslation.width
                        let pdy = value.predictedEndTranslation.height
                        if hypot(dx, dy) >= 12 && hypot(pdx, pdy) >= 28 {
                            commitSwipe(dx: abs(dx) + abs(dy) > 0 ? dx : pdx, dy: abs(dx) + abs(dy) > 0 ? dy : pdy)
                        }
                    }
                    let wasHandled = swipeHandled
                    swipeHandled = false
                    if !wasHandled && liveDragOffset != .zero {
                        if !ArcadeTheme.isUITestQuiesce {
                            dragReleaseOrigin = liveDragOffset
                            dragReleaseTime = MonotonicClock.nowSeconds()
                        }
                        liveDragOffset = .zero
                    }
                }
        )
        .onChange(of: isSwipeActive) { _, active in
            if !active {
                if !swipeHandled && liveDragOffset != .zero && !ArcadeTheme.isUITestQuiesce {
                    dragReleaseOrigin = liveDragOffset
                    dragReleaseTime = MonotonicClock.nowSeconds()
                }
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
        .onChange(of: session.isLocalEliminated) { _, eliminated in
            if eliminated {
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

    private func commitSwipe(dx: CGFloat, dy: CGFloat) {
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
        if liveDragOffset != .zero || ArcadeTheme.isUITestQuiesce || reduceMotion {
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
        guard canInteract else { return }
        let previousTrial = engine.currentTrial
        let expected = previousTrial.centerDirection
        let ok = engine.answer(dir)

        if !ArcadeTheme.isUITestQuiesce {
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
            hintClearTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled else { return }
                activeHintDir = nil
            }
        }

        if ok {
            let pts = 50 * session.streakMultiplier
            session.recordCorrect(points: pts, feedbackText: "\(expected.label)  +\(pts)")
        } else {
            session.recordWrong(feedbackText: "CENTER FACED \(expected.label)")
        }
    }

    private func flockCenter(for trial: BirdFlockTrial, in size: CGSize) -> CGPoint {
        let unit = min(size.width, size.height)
        let spread = unit * CGFloat(LostInMigrationEngine.flockSpreadFactor)
        let radius = unit * CGFloat(LostInMigrationEngine.birdRadiusFactor)
        let pad = radius * CGFloat(LostInMigrationEngine.birdMaxReachMultiplier + 0.08) + 8.0
        let ext = trial.formation.maxExtents
        let minX = CGFloat(ext.negX) * spread + pad
        let maxX = size.width - (CGFloat(ext.posX) * spread + pad)
        let minY = CGFloat(ext.negY) * spread + pad
        let maxY = size.height - (CGFloat(ext.posY) * spread + pad)
        let rawX = size.width * 0.5 + CGFloat(trial.centerOffsetX) * size.width
        let rawY = size.height * 0.5 + CGFloat(trial.centerOffsetY) * size.height
        let clampedX = minX <= maxX ? min(max(rawX, minX), maxX) : size.width * 0.5
        let clampedY = minY <= maxY ? min(max(rawY, minY), maxY) : size.height * 0.5
        return CGPoint(x: clampedX, y: clampedY)
    }

    private func drawFeatherPuffs(
        context: inout GraphicsContext,
        size: CGSize,
        origin: CGPoint,
        direction: CardinalDirection,
        seedIndex: Int,
        elapsed: Double
    ) {
        let p = elapsed / 0.30
        let inv = 1.0 - p
        let ease = 1.0 - inv * inv
        let unit = min(size.width, size.height)
        let vec = direction.unitVector
        let perpX = -vec.dy
        let perpY = vec.dx

        for i in 0..<6 {
            let spreadLat = (Double(i) - 2.5) * 0.085
            let driftLen = 0.09 + Double((seedIndex + i * 3) % 4) * 0.048
            let px = origin.x + CGFloat(vec.dx * driftLen * ease + perpX * spreadLat * (0.65 + 0.5 * ease)) * unit
            let py = origin.y + CGFloat(vec.dy * driftLen * ease + perpY * spreadLat * (0.65 + 0.5 * ease)) * unit
            let rot = direction.angleRadians + spreadLat * 2.8 + p * (i.isMultiple(of: 2) ? 1.1 : -1.1)
            let fw = max(4.5, unit * 0.022) * CGFloat(0.65 + 0.35 * inv)
            let fh = fw * 0.36
            var fCtx = context
            fCtx.translateBy(x: px, y: py)
            fCtx.rotate(by: .radians(rot))
            fCtx.fill(
                Path(ellipseIn: CGRect(x: -fw * 0.5, y: -fh * 0.5, width: fw, height: fh)),
                with: .color(Color(red: 0.16, green: 0.20, blue: 0.38).opacity(inv * 0.58))
            )
        }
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
        let spread = unit * CGFloat(LostInMigrationEngine.flockSpreadFactor)
        let birdRadius = unit * CGFloat(LostInMigrationEngine.birdRadiusFactor)
        let baseCenter = flockCenter(for: trial, in: size)
        let vec = departingSwipeDir.unitVector

        let shiftX: CGFloat
        let shiftY: CGFloat
        let scale: CGFloat
        if departingWasCorrect {
            shiftX = CGFloat(vec.dx) * unit * CGFloat(0.54 * ease)
            shiftY = CGFloat(vec.dy) * unit * CGFloat(0.54 * ease)
            scale = CGFloat(1.0 + 0.08 * ease)
        } else {
            shiftX = CGFloat(vec.dx) * unit * CGFloat(0.06 * sin(progress * .pi))
            shiftY = unit * CGFloat(0.09 * ease)
            scale = CGFloat(1.0 - 0.14 * ease)
        }

        var layer = context
        layer.opacity = max(0.0, inv * inv)

        let offsets = trial.formation.relativeOffsets
        for idx in trial.formation.sortedDrawOrder {
            let off = offsets[idx]
            let px = baseCenter.x + CGFloat(off.dx) * spread * scale + shiftX
            let py = baseCenter.y + CGFloat(off.dy) * spread * scale + shiftY
            let dir = (idx == 0) ? trial.centerDirection : trial.flankerDirection
            let phase = Double(trial.index) * 1.7 + Double(idx) * 0.85
            drawBird(
                context: &layer,
                at: CGPoint(x: px, y: py),
                radius: birdRadius * scale,
                angle: dir.angleRadians,
                flap: sin(time * 18.0 + phase)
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
        let isMotionOff = ArcadeTheme.isUITestQuiesce || reduceMotion
        let enterDur = 0.21
        let p = min(1.0, max(0.0, enterElapsed / enterDur))
        let inv = 1.0 - p
        let ease = 1.0 - inv * inv * inv
        let popScale: CGFloat = p < 1.0
            ? CGFloat(0.76 + 0.24 * ease + sin(p * .pi) * 0.04)
            : 1.0
        let vec = departingSwipeDir.unitVector
        let unit = min(size.width, size.height)
        let entryShiftX: CGFloat = p < 1.0 ? -CGFloat(vec.dx) * unit * CGFloat(0.13 * (1.0 - ease)) : 0
        let entryShiftY: CGFloat = p < 1.0 ? -CGFloat(vec.dy) * unit * CGFloat(0.13 * (1.0 - ease)) : 0

        let spread = unit * CGFloat(LostInMigrationEngine.flockSpreadFactor)
        let birdRadius = unit * CGFloat(LostInMigrationEngine.birdRadiusFactor)
        let bobAmp = Double(unit) * LostInMigrationEngine.birdBobAmplitudeFactor
        let baseCenter = flockCenter(for: trial, in: size)
        let dragOffset = effectiveDragOffset(at: time)

        var layer = context
        layer.opacity = p < 1.0 ? min(1.0, p * 2.4) : 1.0

        let offsets = trial.formation.relativeOffsets
        for idx in trial.formation.sortedDrawOrder {
            let off = offsets[idx]
            let phase = Double(trial.index) * 1.7 + Double(idx) * 0.92
            let flap = isMotionOff ? 0.18 : sin(time * 10.2 + phase)
            let bobY = isMotionOff ? CGFloat(0) : CGFloat(sin(time * 5.1 + phase) * bobAmp)
            let px = baseCenter.x + CGFloat(off.dx) * spread * popScale + entryShiftX + dragOffset.width
            let py = baseCenter.y + CGFloat(off.dy) * spread * popScale + entryShiftY + dragOffset.height + bobY
            let dir = (idx == 0) ? trial.centerDirection : trial.flankerDirection
            drawBird(
                context: &layer,
                at: CGPoint(x: px, y: py),
                radius: birdRadius * popScale,
                angle: dir.angleRadians,
                flap: flap
            )
        }
    }

    private func drawSunsetSky(context: inout GraphicsContext, size: CGSize, time: Double) {
        let isMotionOff = ArcadeTheme.isUITestQuiesce || reduceMotion
        let unit = min(size.width, size.height)
        let pulse = isMotionOff ? 0.0 : sin(time * 0.95) * 0.03
        let sunCenter = CGPoint(x: size.width * 0.5, y: size.height * 0.68)
        let sunR = unit * CGFloat(0.19 + pulse * 0.16)

        // Warm layered radial sun glow (no starburst rays)
        let glowGrad = GraphicsContext.Shading.radialGradient(
            Gradient(colors: [
                Color(red: 1.0, green: 0.96, blue: 0.82).opacity(0.44),
                Color(red: 1.0, green: 0.84, blue: 0.58).opacity(0.16),
                Color.clear
            ]),
            center: sunCenter,
            startRadius: sunR * 0.35,
            endRadius: sunR * 2.35
        )
        context.fill(
            Path(ellipseIn: CGRect(x: sunCenter.x - sunR * 2.35, y: sunCenter.y - sunR * 2.35, width: sunR * 4.7, height: sunR * 4.7)),
            with: glowGrad
        )

        let coreRect = CGRect(x: sunCenter.x - sunR * 0.86, y: sunCenter.y - sunR * 0.86, width: sunR * 1.72, height: sunR * 1.72)
        context.fill(Path(ellipseIn: coreRect), with: .color(Color(red: 1.0, green: 0.96, blue: 0.86).opacity(0.36)))

        // Subtle atmospheric horizon haze strip
        let hazeRect = CGRect(x: 0, y: size.height * 0.62, width: size.width, height: size.height * 0.30)
        context.fill(
            Path(hazeRect),
            with: .linearGradient(
                Gradient(colors: [Color.clear, Color(red: 1.0, green: 0.86, blue: 0.68).opacity(0.20), Color.clear]),
                startPoint: CGPoint(x: 0, y: hazeRect.minY),
                endPoint: CGPoint(x: 0, y: hazeRect.maxY)
            )
        )

        // Delicate high-altitude wind ribbons drifting horizontally
        let ribbonSpecs: [(baseX: Double, y: Double, len: Double, speed: Double)] = [
            (0.16, 0.25, 0.24, 0.042),
            (0.72, 0.44, 0.20, 0.034),
            (0.40, 0.71, 0.26, 0.028)
        ]
        for spec in ribbonSpecs {
            let rx = CGFloat(DeterministicMath.wrap(value: spec.baseX + time * spec.speed, minBound: -0.32, maxBound: 1.32)) * size.width
            let ry = size.height * CGFloat(spec.y)
            let len = size.width * CGFloat(spec.len)
            var ribbon = Path()
            ribbon.move(to: CGPoint(x: rx - len * 0.5, y: ry))
            ribbon.addCurve(
                to: CGPoint(x: rx + len * 0.5, y: ry - 2),
                control1: CGPoint(x: rx - len * 0.18, y: ry - 7),
                control2: CGPoint(x: rx + len * 0.18, y: ry + 5)
            )
            context.stroke(ribbon, with: .color(Color.white.opacity(0.18)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        }

        // Drifting layered clouds wrapped seamlessly beyond card edges
        let cloudSpecs: [(baseX: Double, y: Double, w: Double, h: Double, speed: Double, opacity: Double)] = [
            (0.12, 0.13, 0.30, 18, 0.018, 0.22),
            (0.68, 0.20, 0.26, 15, 0.013, 0.18),
            (0.38, 0.33, 0.22, 13, 0.021, 0.13),
            (0.82, 0.72, 0.32, 16, 0.015, 0.17),
            (0.18, 0.81, 0.28, 14, 0.011, 0.15)
        ]
        for spec in cloudSpecs {
            let nx = DeterministicMath.wrap(value: spec.baseX + time * spec.speed, minBound: -0.36, maxBound: 1.36)
            let w = size.width * CGFloat(spec.w)
            let h = CGFloat(spec.h)
            let cx = CGFloat(nx) * size.width
            let cy = size.height * CGFloat(spec.y)
            let color = Color.white.opacity(spec.opacity)
            context.fill(Path(roundedRect: CGRect(x: cx - w * 0.5, y: cy, width: w, height: h), cornerRadius: h * 0.5), with: .color(color))
            context.fill(Path(ellipseIn: CGRect(x: cx - w * 0.32, y: cy - h * 0.45, width: w * 0.38, height: h * 1.15)), with: .color(color))
            context.fill(Path(ellipseIn: CGRect(x: cx - w * 0.02, y: cy - h * 0.62, width: w * 0.42, height: h * 1.32)), with: .color(color))
        }

        // Parallax distant mountain ridge
        let farShift = isMotionOff ? CGFloat(0) : CGFloat(sin(time * 0.22) * 8.0)
        var distantRidge = Path()
        distantRidge.move(to: CGPoint(x: -16, y: size.height))
        distantRidge.addLine(to: CGPoint(x: -16, y: size.height * 0.87))
        distantRidge.addQuadCurve(
            to: CGPoint(x: size.width * 0.42 + farShift, y: size.height * 0.84),
            control: CGPoint(x: size.width * 0.18 + farShift, y: size.height * 0.77)
        )
        distantRidge.addQuadCurve(
            to: CGPoint(x: size.width + 16, y: size.height * 0.86),
            control: CGPoint(x: size.width * 0.74 + farShift, y: size.height * 0.76)
        )
        distantRidge.addLine(to: CGPoint(x: size.width + 16, y: size.height))
        distantRidge.closeSubpath()
        context.fill(distantRidge, with: .color(Color(red: 0.44, green: 0.20, blue: 0.38).opacity(0.26)))

        // Closer twilight horizon hill silhouette
        var nearHill = Path()
        nearHill.move(to: CGPoint(x: 0, y: size.height))
        nearHill.addLine(to: CGPoint(x: 0, y: size.height * 0.91))
        nearHill.addQuadCurve(
            to: CGPoint(x: size.width * 0.56, y: size.height * 0.89),
            control: CGPoint(x: size.width * 0.28, y: size.height * 0.83)
        )
        nearHill.addQuadCurve(
            to: CGPoint(x: size.width, y: size.height * 0.92),
            control: CGPoint(x: size.width * 0.82, y: size.height * 0.85)
        )
        nearHill.addLine(to: CGPoint(x: size.width, y: size.height))
        nearHill.closeSubpath()
        context.fill(nearHill, with: .color(Color(red: 0.30, green: 0.13, blue: 0.28).opacity(0.42)))
    }

    private func birdSilhouettePath(radius r: CGFloat, flap: Double) -> Path {
        let f = CGFloat(flap)
        let wingSpan = r * (0.98 + f * 0.22)
        let wingSweep = r * (-0.36 - f * 0.14)
        let wingFrontCtrlY = r * (-0.56 - f * 0.08)
        let wingBackCtrlX = r * (-0.60 - f * 0.08)
        let tailSpread = r * (0.36 - f * 0.05)

        var body = Path()
        body.move(to: CGPoint(x: r * 1.12, y: 0))
        body.addQuadCurve(to: CGPoint(x: r * 0.22, y: -r * 0.30), control: CGPoint(x: r * 0.72, y: -r * 0.34))
        body.addQuadCurve(to: CGPoint(x: wingSweep, y: -wingSpan), control: CGPoint(x: r * 0.06, y: wingFrontCtrlY))
        // Subtle feathered primary wingtip notch (identical across every bird in the flock)
        body.addLine(to: CGPoint(x: wingSweep - r * 0.14, y: -wingSpan * 0.80))
        body.addLine(to: CGPoint(x: wingSweep - r * 0.04, y: -wingSpan * 0.72))
        body.addQuadCurve(to: CGPoint(x: -r * 0.48, y: -r * 0.24), control: CGPoint(x: wingBackCtrlX, y: -wingSpan * 0.52))
        body.addLine(to: CGPoint(x: -r * 1.06, y: -tailSpread))
        body.addLine(to: CGPoint(x: -r * 0.78, y: 0))
        body.addLine(to: CGPoint(x: -r * 1.06, y: tailSpread))
        body.addLine(to: CGPoint(x: -r * 0.48, y: r * 0.24))
        body.addQuadCurve(to: CGPoint(x: wingSweep - r * 0.04, y: wingSpan * 0.72), control: CGPoint(x: wingBackCtrlX, y: wingSpan * 0.52))
        body.addLine(to: CGPoint(x: wingSweep - r * 0.14, y: wingSpan * 0.80))
        body.addLine(to: CGPoint(x: wingSweep, y: wingSpan))
        body.addQuadCurve(to: CGPoint(x: r * 0.22, y: r * 0.30), control: CGPoint(x: r * 0.06, y: -wingFrontCtrlY))
        body.addQuadCurve(to: CGPoint(x: r * 1.12, y: 0), control: CGPoint(x: r * 0.72, y: r * 0.34))
        body.closeSubpath()
        return body
    }

    /// Draws an intentionally uniform, unhighlighted bird silhouette matching every flock member equally.
    private func drawBird(
        context: inout GraphicsContext,
        at point: CGPoint,
        radius r: CGFloat,
        angle: Double,
        flap: Double
    ) {
        let silhouette = birdSilhouettePath(radius: r, flap: flap)

        var shadowCtx = context
        shadowCtx.translateBy(x: point.x + 2, y: point.y + max(5, r * 0.26))
        shadowCtx.rotate(by: .radians(angle))
        shadowCtx.fill(silhouette, with: .color(Color(red: 0.22, green: 0.08, blue: 0.18).opacity(0.22)))

        var ctx = context
        ctx.translateBy(x: point.x, y: point.y)
        ctx.rotate(by: .radians(angle))

        let topColor = Color(red: 0.21, green: 0.26, blue: 0.48)
        let botColor = Color(red: 0.10, green: 0.13, blue: 0.29)
        let bodyShading = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [topColor, botColor]),
            startPoint: CGPoint(x: r, y: -r * 0.8),
            endPoint: CGPoint(x: -r, y: r * 0.8)
        )
        ctx.fill(silhouette, with: bodyShading)

        let sweepY = CGFloat(flap) * r * 0.28
        var featherSheen = Path()
        featherSheen.move(to: CGPoint(x: r * 0.56, y: -r * 0.14))
        featherSheen.addQuadCurve(
            to: CGPoint(x: -r * 0.40, y: -r * 0.62 - sweepY),
            control: CGPoint(x: r * 0.08, y: -r * 0.46 - sweepY * 0.5)
        )
        featherSheen.move(to: CGPoint(x: r * 0.56, y: r * 0.14))
        featherSheen.addQuadCurve(
            to: CGPoint(x: -r * 0.40, y: r * 0.62 + sweepY),
            control: CGPoint(x: r * 0.08, y: r * 0.46 + sweepY * 0.5)
        )
        ctx.stroke(
            featherSheen,
            with: .color(Color.white.opacity(0.30)),
            style: StrokeStyle(lineWidth: max(1.1, r * 0.065), lineCap: .round)
        )

        ctx.stroke(silhouette, with: .color(Color.white.opacity(0.68)), lineWidth: 1.4)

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
        ctx.stroke(beak, with: .color(Color.white.opacity(0.55)), lineWidth: 0.9)

        let eyeR = max(1.6, r * 0.088)
        let eyeRect = CGRect(x: r * 0.66 - eyeR, y: -eyeR, width: eyeR * 2, height: eyeR * 2)
        ctx.fill(Path(ellipseIn: eyeRect), with: .color(Color.white.opacity(0.86)))
    }
}

// MARK: - 4. Color Match View (Two-Card Lumosity Stroop)

struct ColorMatchGameView: View {
    @ObservedObject var session: BrainSessionViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var engine: ColorMatchEngine
    @State private var outcomeIsCorrect: Bool? = nil
    @State private var flashTask: Task<Void, Never>?

    private var isMotionOff: Bool { ArcadeTheme.isUITestQuiesce || reduceMotion }
    private var canInteract: Bool { session.phase == .playing && !session.isLocalEliminated }

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: ColorMatchEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        let trial = engine.currentTrial
        // Neutral top ink on Normal matches classic two-card Stroop; Hard activates double-Stroop tint.
        let topInk: Color = session.config.difficulty >= 2
            ? Color(hex: trial.meaningCardInk.inkHex)
            : ArcadeTheme.stageWhite
        let bottomInk = Color(hex: trial.colorCardInk.inkHex)
        let cardBorderColor: Color = {
            guard let ok = outcomeIsCorrect else { return Color.white.opacity(0.18) }
            return ok ? Color(hex: 0x34D399).opacity(0.88) : Color(hex: 0xFB7185).opacity(0.88)
        }()

        VStack(spacing: 10) {
            Text("Does the top meaning match the bottom ink color?")
                .font(.system(size: 12.5, weight: .bold))
                .foregroundStyle(ArcadeTheme.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.84)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.28), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))

            Spacer(minLength: 2)

            // Monochrome satin card chrome avoids introducing blue/yellow peripheral Stroop bias.
            ZStack {
                VStack(spacing: 12) {
                    stroopCard(
                        roleLabel: "MEANING",
                        roleIcon: "textformat",
                        roleHint: "Read the word",
                        word: trial.meaningWord.word,
                        inkColor: topInk,
                        showInkBloom: false,
                        borderColor: cardBorderColor
                    )

                    stroopCard(
                        roleLabel: "INK COLOR",
                        roleIcon: "drop.fill",
                        roleHint: "Check the ink",
                        word: trial.colorCardWord.word,
                        inkColor: bottomInk,
                        showInkBloom: true,
                        borderColor: cardBorderColor
                    )
                }
                .id(trial.index)
                .transition(
                    isMotionOff
                        ? .identity
                        : .asymmetric(
                            insertion: .move(edge: .trailing).combined(with: .opacity),
                            removal: .move(edge: .leading).combined(with: .opacity)
                        )
                )

                // Center circular comparison medallion replacing raw Unicode glyph
                let badgeIcon: String = {
                    guard let ok = outcomeIsCorrect else { return "equal" }
                    return ok ? "checkmark" : "xmark"
                }()
                let badgeBg: Color = {
                    guard let ok = outcomeIsCorrect else { return Color(hex: 0x1D1A2B) }
                    return ok ? Color(hex: 0x16A34A) : Color(hex: 0xDC2626)
                }()
                Image(systemName: badgeIcon)
                    .font(.system(size: 16, weight: .black))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(badgeBg, in: Circle())
                    .overlay(Circle().strokeBorder(cardBorderColor, lineWidth: 1.6))
                    .shadow(color: Color.black.opacity(0.42), radius: 8, y: 3)
                    .scaleEffect((outcomeIsCorrect != nil && !isMotionOff) ? 1.14 : 1.0)
                    .animation(isMotionOff ? nil : .spring(response: 0.20, dampingFraction: 0.65), value: outcomeIsCorrect)
                    .accessibilityHidden(true)
            }
            .clipped()
            .brainShake(trigger: session.shakeTrigger, disabled: isMotionOff)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Meaning \(trial.meaningWord.word), ink color card shows \(trial.colorCardWord.word)")
            .accessibilityIdentifier("brain.stage")

            Text("Streak \(session.localStreak) · \(session.streakMultiplier)× multiplier")
                .font(.system(size: 12, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(ArcadeTheme.textSecondary)

            Spacer(minLength: 2)

            HStack(spacing: 12) {
                BrainTouchButton(
                    accessibilityLabel: "No Match",
                    accessibilityId: "colorMatch.noButton",
                    isEnabled: canInteract,
                    onTouchDown: { submit(isMatch: false) }
                ) { pressed in
                    HStack(spacing: 8) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 21, weight: .bold))
                        Text("NO")
                            .font(.system(size: 21, weight: .black))
                            .fontWidth(.condensed)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 60)
                    .background(
                        LinearGradient(
                            colors: [
                                Color(hex: 0xDC2626).opacity(pressed ? 0.80 : 1.0),
                                Color(hex: 0xB91C1C).opacity(pressed ? 0.80 : 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.28), lineWidth: 1.2))
                    .shadow(color: Color.black.opacity(pressed ? 0.16 : 0.34), radius: pressed ? 4 : 10, y: pressed ? 2 : 5)
                }

                BrainTouchButton(
                    accessibilityLabel: "Yes Match",
                    accessibilityId: "colorMatch.yesButton",
                    isEnabled: canInteract,
                    onTouchDown: { submit(isMatch: true) }
                ) { pressed in
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 21, weight: .bold))
                        Text("YES")
                            .font(.system(size: 21, weight: .black))
                            .fontWidth(.condensed)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 60)
                    .background(
                        LinearGradient(
                            colors: [
                                Color(hex: 0x16A34A).opacity(pressed ? 0.80 : 1.0),
                                Color(hex: 0x15803D).opacity(pressed ? 0.80 : 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.28), lineWidth: 1.2))
                    .shadow(color: Color.black.opacity(pressed ? 0.16 : 0.34), radius: pressed ? 4 : 10, y: pressed ? 2 : 5)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brain.controls")
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            flashTask?.cancel()
            outcomeIsCorrect = nil
            engine = ColorMatchEngine(seed: session.seed, difficulty: session.config.difficulty)
        }
        .onDisappear {
            flashTask?.cancel()
        }
    }

    private func stroopCard(
        roleLabel: String,
        roleIcon: String,
        roleHint: String,
        word: String,
        inkColor: Color,
        showInkBloom: Bool,
        borderColor: Color
    ) -> some View {
        ZStack {
            if showInkBloom {
                RadialGradient(
                    colors: [inkColor.opacity(0.18), Color.clear],
                    center: .center,
                    startRadius: 8,
                    endRadius: 130
                )
            }

            VStack(spacing: 8) {
                HStack {
                    HStack(spacing: 5) {
                        Image(systemName: roleIcon)
                            .font(.system(size: 10.5, weight: .bold))
                        Text(roleLabel)
                            .font(.system(size: 11, weight: .black))
                            .tracking(1.1)
                    }
                    .foregroundStyle(ArcadeTheme.stageInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3.5)
                    .background(ArcadeTheme.stageWhite.opacity(0.92), in: Capsule())

                    Spacer()

                    Text(roleHint)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(ArcadeTheme.textSecondary)
                }

                Text(word)
                    .font(.system(size: 46, weight: .black))
                    .fontWidth(.condensed)
                    .tracking(2.0)
                    .foregroundStyle(inkColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.vertical, 10)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
        }
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(
                colors: [Color(hex: 0x161421), Color(hex: 0x0F0E17)],
                startPoint: .top,
                endPoint: .bottom
            ),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(borderColor, lineWidth: outcomeIsCorrect == nil ? 1.4 : 2.2)
        )
        .shadow(color: Color.black.opacity(0.36), radius: 14, y: 6)
    }

    private func submit(isMatch guess: Bool) {
        guard canInteract else { return }
        let trial = engine.currentTrial
        let ok: Bool
        if isMotionOff {
            ok = engine.answer(isMatch: guess)
        } else {
            ok = withAnimation(.spring(response: 0.22, dampingFraction: 0.80)) {
                engine.answer(isMatch: guess)
            }
        }
        if !isMotionOff {
            outcomeIsCorrect = ok
            flashTask?.cancel()
            flashTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 220_000_000)
                guard !Task.isCancelled else { return }
                outcomeIsCorrect = nil
            }
        }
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var engine: ChalkboardEngine
    @State private var revealedStamp: (left: Int, right: Int, wasCorrect: Bool)? = nil
    @State private var stampTask: Task<Void, Never>?

    private var isMotionOff: Bool { ArcadeTheme.isUITestQuiesce || reduceMotion }
    private var canInteract: Bool { session.phase == .playing && !session.isLocalEliminated }

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: ChalkboardEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        let trial = engine.currentTrial

        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("Tap the greater expression")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(ArcadeTheme.textPrimary)
                Text("TIER \(trial.tier)")
                    .font(.system(size: 11, weight: .black))
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.stageInk)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(Color(hex: 0x4ADE80), in: Capsule())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.28), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))

            // Heritage cedar-framed slate chalkboard with rasterized erased-chalk grain & bottom ledge
            ZStack(alignment: .bottom) {
                ZStack {
                    LinearGradient(
                        colors: [Color(hex: 0x163222), Color(hex: 0x0E2217)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    chalkDustTexture

                    // Side-by-side panels with floating center VS emblem to maximize portrait card width on 375pt SE
                    ZStack {
                        HStack(spacing: 10) {
                            chalkBoardCard(
                                sideLabel: "LEFT",
                                expression: formattedExpression(trial.leftText),
                                trialIndex: trial.index,
                                id: "chalkboard.leftButton",
                                choice: .left
                            )

                            chalkBoardCard(
                                sideLabel: "RIGHT",
                                expression: formattedExpression(trial.rightText),
                                trialIndex: trial.index,
                                id: "chalkboard.rightButton",
                                choice: .right
                            )
                        }

                        Text("VS")
                            .font(.system(size: 11, weight: .black))
                            .tracking(0.6)
                            .foregroundStyle(Color(hex: 0xF3F5EC).opacity(0.88))
                            .frame(width: 30, height: 30)
                            .background(Color(hex: 0x11281B), in: Circle())
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.30), style: StrokeStyle(lineWidth: 1.2, dash: [3, 2])))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)

                        if let stamp = revealedStamp {
                            let tint = stamp.wasCorrect ? Color(hex: 0x4ADE80) : Color(hex: 0xFB7185)
                            Text("\(stamp.left) vs \(stamp.right)")
                                .font(.system(size: 12, weight: .black))
                                .monospacedDigit()
                                .foregroundStyle(ArcadeTheme.stageInk)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(tint.opacity(0.95), in: Capsule())
                                .shadow(color: Color.black.opacity(0.32), radius: 6, y: 2)
                                .frame(maxHeight: .infinity, alignment: .top)
                                .padding(.top, 4)
                                .allowsHitTesting(false)
                                .transition(.opacity.combined(with: .scale(scale: 0.90)))
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 12)
                    .padding(.bottom, 22)
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color(hex: 0x9C6B3B), Color(hex: 0x6B4423), Color(hex: 0x8A5A2F)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 6
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.35), lineWidth: 1.2)
                        .padding(5.5)
                )
                .shadow(color: Color.black.opacity(0.42), radius: 16, y: 8)

                // Wooden chalk ledge with ivory/gold chalk sticks and felt eraser
                chalkLedgeView
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .brainShake(trigger: session.shakeTrigger, disabled: isMotionOff)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brain.stage")

            HStack {
                BrainTouchButton(
                    accessibilityLabel: "Equal Values",
                    accessibilityId: "chalkboard.equalButton",
                    isEnabled: canInteract,
                    onTouchDown: { submit(.equal) }
                ) { pressed in
                    HStack(spacing: 8) {
                        Image(systemName: "equal")
                            .font(.system(size: 20, weight: .black))
                        Text("EQUAL")
                            .font(.system(size: 19, weight: .black))
                            .fontWidth(.condensed)
                            .tracking(1.2)
                    }
                    .foregroundStyle(ArcadeTheme.inkOnGold)
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .background(
                        ArcadeTheme.gold.opacity(pressed ? 0.82 : 1.0),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.55), lineWidth: 1.2))
                    .shadow(color: Color.black.opacity(pressed ? 0.14 : 0.34), radius: pressed ? 4 : 10, y: pressed ? 2 : 5)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brain.controls")
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            stampTask?.cancel()
            revealedStamp = nil
            engine = ChalkboardEngine(seed: session.seed, difficulty: session.config.difficulty)
        }
        .onDisappear {
            stampTask?.cancel()
        }
    }

    private var chalkDustTexture: some View {
        Canvas { context, size in
            // Faint erased chalk smudge clouds
            let smudges: [(CGFloat, CGFloat, CGFloat, CGFloat, Double)] = [
                (0.24, 0.30, 0.42, 0.22, 0.055),
                (0.74, 0.38, 0.38, 0.24, 0.048),
                (0.48, 0.68, 0.56, 0.20, 0.042),
                (0.20, 0.76, 0.30, 0.16, 0.036)
            ]
            for (xf, yf, wf, hf, alpha) in smudges {
                let rect = CGRect(
                    x: size.width * (xf - wf * 0.5),
                    y: size.height * (yf - hf * 0.5),
                    width: size.width * wf,
                    height: size.height * hf
                )
                let grad = GraphicsContext.Shading.radialGradient(
                    Gradient(colors: [Color(hex: 0xF5F7EE).opacity(alpha), .clear]),
                    center: CGPoint(x: rect.midX, y: rect.midY),
                    startRadius: 2,
                    endRadius: max(rect.width, rect.height) * 0.52
                )
                context.fill(Path(ellipseIn: rect), with: grad)
            }

            // Whisper-light horizontal slate guidelines
            var lines = Path()
            let step: CGFloat = 34
            var y: CGFloat = step
            while y < size.height {
                lines.move(to: CGPoint(x: 12, y: y))
                lines.addLine(to: CGPoint(x: size.width - 12, y: y))
                y += step
            }
            context.stroke(lines, with: .color(Color.white.opacity(0.035)), lineWidth: 1)

            // Deterministic chalk dust micro-speckles
            var state: UInt64 = 0xC4A1_4B0A_4D55_5701
            for _ in 0..<260 {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                let nx = CGFloat((state >> 33) & 0xFFFF) / 65535.0
                let ny = CGFloat((state >> 17) & 0xFFFF) / 65535.0
                let dot: CGFloat = ((state >> 15) & 1) == 0 ? 1.0 : 1.5
                context.fill(
                    Path(CGRect(x: nx * size.width, y: ny * size.height, width: dot, height: dot)),
                    with: .color(Color(hex: 0xF6F8F0).opacity(0.06))
                )
            }
        }
        .drawingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var chalkLedgeView: some View {
        HStack(spacing: 10) {
            Spacer()
            Capsule()
                .fill(Color(hex: 0xF5F5EE))
                .frame(width: 28, height: 5)
                .shadow(color: Color.black.opacity(0.35), radius: 2, y: 1)
            Capsule()
                .fill(Color(hex: 0xFDE68A))
                .frame(width: 20, height: 5)
                .shadow(color: Color.black.opacity(0.35), radius: 2, y: 1)
            Spacer().frame(width: 14)
            VStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Color(hex: 0x5A3A20))
                    .frame(width: 34, height: 5)
                Rectangle()
                    .fill(Color(hex: 0x2F3530))
                    .frame(width: 34, height: 3.5)
            }
            .shadow(color: Color.black.opacity(0.38), radius: 2, y: 1)
            Spacer().frame(width: 18)
        }
        .padding(.bottom, 5)
        .frame(maxWidth: .infinity)
        .background(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0xA4713F), Color(hex: 0x6F4624)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: 8)
                .padding(.horizontal, 12)
                .shadow(color: Color.black.opacity(0.35), radius: 4, y: 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Prevents ugly mid-parenthesis wrapping on compact 375pt iPhone SE screens.
    private func formattedExpression(_ raw: String) -> String {
        let nbsp = "\u{00A0}"
        if raw.contains(") ") {
            let parts = raw.components(separatedBy: ") ")
            if parts.count == 2 {
                let first = parts[0].replacingOccurrences(of: " ", with: nbsp) + ")"
                let second = parts[1].replacingOccurrences(of: " ", with: nbsp)
                return "\(first)\n\(second)"
            }
        }
        if raw.contains(" of ") {
            return raw.replacingOccurrences(of: " of ", with: "\(nbsp)of\n")
        }
        return raw
    }

    private func chalkBoardCard(
        sideLabel: String,
        expression: String,
        trialIndex: Int,
        id: String,
        choice: ChalkboardChoice
    ) -> some View {
        BrainTouchButton(
            accessibilityLabel: "\(sideLabel): \(expression.replacingOccurrences(of: "\n", with: " "))",
            accessibilityId: id,
            isEnabled: canInteract,
            onTouchDown: { submit(choice) }
        ) { pressed in
            VStack(spacing: 10) {
                Text(sideLabel)
                    .font(.system(size: 11, weight: .bold))
                    .tracking(1.3)
                    .foregroundStyle(Color(hex: 0xDDE5DC).opacity(0.72))

                Spacer()

                Text(expression)
                    .font(.system(size: 27, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color(hex: 0xF7F8F2))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.62)
                    .shadow(color: Color.white.opacity(0.16), radius: 2, y: 0)
                    .padding(.horizontal, 4)
                    .id(trialIndex)
                    .transition(isMotionOff ? .identity : .opacity.combined(with: .scale(scale: 0.90)))

                Spacer()

                Text("Tap if greater")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x86EFAC))
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Color.white.opacity(pressed ? 0.16 : 0.05),
                in: RoundedRectangle(cornerRadius: 15, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(
                        Color(hex: 0xF3F6EC).opacity(pressed ? 0.78 : 0.24),
                        style: StrokeStyle(lineWidth: 1.6, dash: [6, 4])
                    )
            )
        }
    }

    private func submit(_ choice: ChalkboardChoice) {
        guard canInteract else { return }
        let trial = engine.currentTrial
        let ok: Bool
        if isMotionOff {
            ok = engine.answer(choice)
        } else {
            ok = withAnimation(.easeOut(duration: 0.16)) {
                engine.answer(choice)
            }
        }
        if !isMotionOff {
            revealedStamp = (trial.leftValue, trial.rightValue, ok)
            stampTask?.cancel()
            stampTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 420_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.14)) {
                    revealedStamp = nil
                }
            }
        }
        if ok {
            let pts = (60 + trial.tier * 20) * session.streakMultiplier
            session.recordCorrect(points: pts, feedbackText: "\(trial.leftValue) vs \(trial.rightValue)  +\(pts)")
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
    @State private var trialStartTime: Double = MonotonicClock.nowSeconds()
    @State private var departingTrial: EbbAndFlowTrial? = nil
    @State private var departingTrialStartTime: Double = MonotonicClock.nowSeconds()
    @State private var departingSwipeDir: CardinalDirection = .right
    @State private var departingWasCorrect: Bool = true
    @State private var transitionStartTime: Double = -10.0
    @State private var ruleSwitchTime: Double = -10.0
    @State private var ruleBadgeScale: CGFloat = 1.0
    @State private var badgePopTask: Task<Void, Never>?
    @State private var activeHintDir: CardinalDirection? = nil
    @State private var hintClearTask: Task<Void, Never>?

    private var canInteract: Bool { session.phase == .playing && !session.isLocalEliminated }

    init(session: BrainSessionViewModel) {
        self.session = session
        self._engine = State(initialValue: EbbAndFlowEngine(seed: session.seed, difficulty: session.config.difficulty))
    }

    var body: some View {
        let trial = engine.currentTrial
        let isPointing = (trial.rule == .pointing)
        let ruleColor = isPointing
            ? Color(red: 0.22, green: 0.88, blue: 0.50)
            : Color(red: 1.00, green: 0.58, blue: 0.18)
        let pondTop = isPointing
            ? Color(red: 0.05, green: 0.30, blue: 0.37)
            : Color(red: 0.08, green: 0.25, blue: 0.34)
        let pondBottom = isPointing
            ? Color(red: 0.03, green: 0.17, blue: 0.25)
            : Color(red: 0.04, green: 0.15, blue: 0.23)

        let isMotionOff = ArcadeTheme.isUITestQuiesce || reduceMotion
        let isTimelinePaused = ArcadeTheme.isUITestQuiesce || scenePhase != .active || session.phase == .finished
        let frameInterval: Double = reduceMotion ? (1.0 / 30.0) : (1.0 / 60.0)

        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: isPointing ? "location.north.fill" : "wind")
                    .font(.system(size: 13.5, weight: .black))
                Text(trial.rule.badgeTitle)
                    .font(.system(size: 13, weight: .black))
                    .tracking(0.6)
            }
            .foregroundStyle(ArcadeTheme.stageInk)
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .background(ruleColor, in: Capsule())
            .shadow(color: Color.black.opacity(0.28), radius: 8, y: 3)
            .animation(isMotionOff ? nil : .easeInOut(duration: 0.22), value: isPointing)
            .scaleEffect(isMotionOff ? 1.0 : ruleBadgeScale)

            // Keep TimelineView running under reduceMotion (at 30fps / gentler drift) so `.moving` trials stay readable.
            TimelineView(.animation(minimumInterval: frameInterval, paused: isTimelinePaused)) { _ in
                let t = ArcadeTheme.isUITestQuiesce ? 0.0 : MonotonicClock.nowSeconds()
                let activeDriftT = ArcadeTheme.isUITestQuiesce ? 0.0 : max(0.0, t - trialStartTime)
                let departDriftT = ArcadeTheme.isUITestQuiesce ? 0.0 : max(0.0, t - departingTrialStartTime)
                let elapsed = isMotionOff ? 1.0 : max(0.0, t - transitionStartTime)
                let switchElapsed = isMotionOff ? 1.0 : max(0.0, t - ruleSwitchTime)

                Canvas { context, size in
                    drawPondAtmosphere(
                        context: &context,
                        size: size,
                        time: activeDriftT,
                        ruleColor: ruleColor,
                        ruleSwitchElapsed: switchElapsed
                    )

                    if let prev = departingTrial, elapsed < 0.24 {
                        drawTrialLeaves(
                            context: &context,
                            size: size,
                            trial: prev,
                            driftTime: departDriftT,
                            clockTime: t,
                            transitionMode: .exiting(progress: elapsed / 0.24)
                        )
                    }

                    drawTrialLeaves(
                        context: &context,
                        size: size,
                        trial: trial,
                        driftTime: activeDriftT,
                        clockTime: t,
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
                .animation(isMotionOff ? nil : .easeInOut(duration: 0.28), value: isPointing)
            )
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(ruleColor.opacity(0.72), lineWidth: 2.0)
                    .animation(isMotionOff ? nil : .easeInOut(duration: 0.28), value: isPointing)
            )
            .shadow(color: Color.black.opacity(0.32), radius: 14, y: 6)
            .brainShake(trigger: session.shakeTrigger, disabled: isMotionOff)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(trial.rule.promptHint) Swipe up, down, left, or right.")
            .accessibilityAction(named: "Swipe Up") { handleAnswer(.up) }
            .accessibilityAction(named: "Swipe Down") { handleAnswer(.down) }
            .accessibilityAction(named: "Swipe Left") { handleAnswer(.left) }
            .accessibilityAction(named: "Swipe Right") { handleAnswer(.right) }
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
            DragGesture(minimumDistance: 12)
                .updating($isSwipeActive) { _, state, _ in
                    state = true
                }
                .onChanged { value in
                    guard !swipeHandled, canInteract else { return }
                    let dx = value.translation.width
                    let dy = value.translation.height
                    if hypot(dx, dy) >= 18 {
                        commitSwipe(dx: dx, dy: dy)
                    } else if !ArcadeTheme.isUITestQuiesce {
                        liveDragOffset = CGSize(
                            width: min(max(dx * 0.38, -12), 12),
                            height: min(max(dy * 0.38, -12), 12)
                        )
                    }
                }
                .onEnded { value in
                    if !swipeHandled, canInteract {
                        let dx = value.translation.width
                        let dy = value.translation.height
                        let pdx = value.predictedEndTranslation.width
                        let pdy = value.predictedEndTranslation.height
                        if hypot(dx, dy) >= 12 && hypot(pdx, pdy) >= 28 {
                            commitSwipe(dx: abs(dx) + abs(dy) > 0 ? dx : pdx, dy: abs(dx) + abs(dy) > 0 ? dy : pdy)
                        }
                    }
                    let wasHandled = swipeHandled
                    swipeHandled = false
                    if !wasHandled && liveDragOffset != .zero {
                        if !ArcadeTheme.isUITestQuiesce {
                            dragReleaseOrigin = liveDragOffset
                            dragReleaseTime = MonotonicClock.nowSeconds()
                        }
                        liveDragOffset = .zero
                    }
                }
        )
        .onChange(of: isSwipeActive) { _, active in
            if !active {
                if !swipeHandled && liveDragOffset != .zero && !ArcadeTheme.isUITestQuiesce {
                    dragReleaseOrigin = liveDragOffset
                    dragReleaseTime = MonotonicClock.nowSeconds()
                }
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
        .onChange(of: session.isLocalEliminated) { _, eliminated in
            if eliminated {
                swipeHandled = false
                liveDragOffset = .zero
            }
        }
        .onChange(of: session.matchInstanceId) { _, _ in
            resetState()
        }
        .onAppear {
            trialStartTime = MonotonicClock.nowSeconds()
            departingTrialStartTime = trialStartTime
        }
        .onDisappear {
            swipeHandled = false
            liveDragOffset = .zero
            hintClearTask?.cancel()
            badgePopTask?.cancel()
        }
    }

    private func commitSwipe(dx: CGFloat, dy: CGFloat) {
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
    }

    private enum LeafTransitionMode {
        case steady
        case entering(progress: Double)
        case exiting(progress: Double)
    }

    private func resetState() {
        hintClearTask?.cancel()
        badgePopTask?.cancel()
        let now = MonotonicClock.nowSeconds()
        engine = EbbAndFlowEngine(seed: session.seed, difficulty: session.config.difficulty)
        swipeHandled = false
        liveDragOffset = .zero
        dragReleaseOrigin = .zero
        dragReleaseTime = -10.0
        trialStartTime = now
        departingTrial = nil
        departingTrialStartTime = now
        transitionStartTime = -10.0
        ruleSwitchTime = -10.0
        ruleBadgeScale = 1.0
        activeHintDir = nil
    }

    private func effectiveDragOffset(at time: Double) -> CGSize {
        if liveDragOffset != .zero || ArcadeTheme.isUITestQuiesce || reduceMotion {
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
        guard canInteract else { return }
        let now = MonotonicClock.nowSeconds()
        let previousTrial = engine.currentTrial
        let previousStart = trialStartTime
        let ok = engine.answer(dir)
        let ruleChanged = (engine.currentTrial.rule != previousTrial.rule)
        trialStartTime = now

        if !ArcadeTheme.isUITestQuiesce {
            departingWasCorrect = ok
            if !reduceMotion {
                departingTrial = previousTrial
                departingTrialStartTime = previousStart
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
                    badgePopTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 90_000_000)
                        guard !Task.isCancelled else { return }
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.50)) {
                            ruleBadgeScale = 1.0
                        }
                    }
                }
            }

            hintClearTask?.cancel()
            hintClearTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled else { return }
                activeHintDir = nil
            }
        }

        if ok {
            let pts = 60 * session.streakMultiplier
            session.recordCorrect(points: pts, feedbackText: "\(previousTrial.expectedDirection.label)  +\(pts)")
        } else {
            let kind = previousTrial.rule == .pointing ? "POINTED" : "MOVED"
            session.recordWrong(feedbackText: "LEAVES \(kind) \(previousTrial.expectedDirection.label)")
        }
    }

    private func drawTrialLeaves(
        context: inout GraphicsContext,
        size: CGSize,
        trial: EbbAndFlowTrial,
        driftTime: Double,
        clockTime: Double,
        transitionMode: LeafTransitionMode
    ) {
        let isMotionOff = ArcadeTheme.isUITestQuiesce || reduceMotion
        let vec = trial.movingDirection.unitVector
        let perpX = -vec.dy
        let perpY = vec.dx
        let baseSpeed = session.config.difficulty >= 2 ? 0.34 : 0.26
        let speed = reduceMotion ? baseSpeed * 0.65 : baseSpeed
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
        let dragOffset = effectiveDragOffset(at: clockTime)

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
            let startX = wrapMin + leaf.baseX * wrapSpan
            let startY = wrapMin + leaf.baseY * wrapSpan
            let sway = isMotionOff ? 0.0 : sin(driftTime * 2.4 + phase) * 0.016

            let nx = DeterministicMath.wrap(
                value: startX + vec.dx * driftTime * speed * leaf.speedFactor + perpX * sway,
                minBound: wrapMin,
                maxBound: wrapMax
            )
            let ny = DeterministicMath.wrap(
                value: startY + vec.dy * driftTime * speed * leaf.speedFactor + perpY * sway,
                minBound: wrapMin,
                maxBound: wrapMax
            )
            let pt = CGPoint(
                x: CGFloat(nx) * size.width + globalShiftX,
                y: CGFloat(ny) * size.height + globalShiftY
            )
            let flutter = isMotionOff ? 0.0 : sin(driftTime * 3.1 + phase * 1.25) * 0.062
            let scaledLen = leafLen * baseScale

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
        let isMotionOff = ArcadeTheme.isUITestQuiesce || reduceMotion
        let base = min(size.width, size.height)

        // Subtle resting river-pebble silhouettes far below surface (low contrast, non-directional)
        let stones: [(CGFloat, CGFloat, CGFloat, CGFloat, Double)] = [
            (0.20, 0.78, 0.16, 0.11, 0.25),
            (0.80, 0.24, 0.14, 0.09, -0.40),
            (0.66, 0.80, 0.11, 0.08, 0.55)
        ]
        for (xf, yf, wf, hf, rot) in stones {
            var sCtx = context
            sCtx.translateBy(x: size.width * xf, y: size.height * yf)
            sCtx.rotate(by: .radians(rot))
            sCtx.fill(
                Path(ellipseIn: CGRect(x: -base * wf * 0.5, y: -base * hf * 0.5, width: base * wf, height: base * hf)),
                with: .color(Color.black.opacity(0.11))
            )
        }

        // Subtle underwater caustic glow pools
        let causticCenters: [(x: Double, y: Double, r: Double, speed: Double)] = [
            (0.24, 0.28, 0.34, 0.65),
            (0.76, 0.64, 0.38, 0.52),
            (0.52, 0.44, 0.30, 0.78)
        ]
        for (i, c) in causticCenters.enumerated() {
            let drift = isMotionOff ? 0.0 : sin(time * c.speed + Double(i) * 2.1) * 0.03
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
            let alpha = sin(phase * .pi) * 0.13
            context.stroke(Path(ellipseIn: rect), with: .color(Color.white.opacity(alpha)), lineWidth: 1.2)
        }

        // Expanding accent ring whenever the rule switches between Green and Orange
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

        // Equalized 0.21 wake opacity across both rules keeps task-switching interference completely fair.
        let wakeColor = isGreen
            ? Color(red: 0.68, green: 1.00, blue: 0.92).opacity(0.21)
            : Color(red: 1.00, green: 0.88, blue: 0.68).opacity(0.21)
        var wake = Path()
        wake.move(to: CGPoint(x: -len * 0.42, y: -len * 0.22))
        wake.addQuadCurve(to: CGPoint(x: -len * 1.16, y: -len * 0.45), control: CGPoint(x: -len * 0.80, y: -len * 0.30))
        wake.move(to: CGPoint(x: -len * 0.42, y: len * 0.22))
        wake.addQuadCurve(to: CGPoint(x: -len * 1.16, y: len * 0.45), control: CGPoint(x: -len * 0.80, y: len * 0.30))
        ctx.stroke(wake, with: .color(wakeColor), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
    }

    /// Unified sleek teardrop leaf silhouette shared identically by both green and orange trials.
    private func leafOutlinePath(length len: CGFloat) -> Path {
        var leaf = Path()
        leaf.move(to: CGPoint(x: len * 0.72, y: 0))
        leaf.addQuadCurve(to: CGPoint(x: -len * 0.52, y: 0), control: CGPoint(x: -len * 0.04, y: -len * 0.46))
        leaf.addQuadCurve(to: CGPoint(x: len * 0.72, y: 0), control: CGPoint(x: -len * 0.04, y: len * 0.46))
        leaf.closeSubpath()
        return leaf
    }

    private func drawLeaf(
        context: inout GraphicsContext,
        at point: CGPoint,
        length len: CGFloat,
        angle: Double,
        isGreen: Bool
    ) {
        let leaf = leafOutlinePath(length: len)

        var shadowCtx = context
        shadowCtx.translateBy(x: point.x + 2.5, y: point.y + 5.5)
        shadowCtx.rotate(by: .radians(angle))
        shadowCtx.fill(leaf, with: .color(Color.black.opacity(0.28)))

        var ctx = context
        ctx.translateBy(x: point.x, y: point.y)
        ctx.rotate(by: .radians(angle))

        ctx.stroke(leaf, with: .color(Color.white.opacity(0.14)), lineWidth: 3.8)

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

        var veins = Path()
        veins.move(to: CGPoint(x: -len * 0.74, y: 0))
        veins.addLine(to: CGPoint(x: len * 0.50, y: 0))

        veins.move(to: CGPoint(x: -len * 0.18, y: 0))
        veins.addLine(to: CGPoint(x: len * 0.04, y: -len * 0.24))
        veins.move(to: CGPoint(x: -len * 0.18, y: 0))
        veins.addLine(to: CGPoint(x: len * 0.04, y: len * 0.24))

        veins.move(to: CGPoint(x: len * 0.14, y: 0))
        veins.addLine(to: CGPoint(x: len * 0.32, y: -len * 0.15))
        veins.move(to: CGPoint(x: len * 0.14, y: 0))
        veins.addLine(to: CGPoint(x: len * 0.32, y: len * 0.15))

        ctx.stroke(veins, with: .color(border.opacity(0.84)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))

        let tipDotR = max(1.9, len * 0.056)
        ctx.fill(
            Path(ellipseIn: CGRect(x: len * 0.52 - tipDotR, y: -len * 0.04 - tipDotR, width: tipDotR * 2, height: tipDotR * 2)),
            with: .color(Color.white.opacity(0.76))
        )
    }
}
