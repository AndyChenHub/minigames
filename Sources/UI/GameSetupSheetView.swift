import SwiftUI

/// Pre-game configuration sheet presented before launching any of the 18 games solo.
/// Lets players pick Difficulty and Timed vs. Lives rules (plus duration or life count)
/// with instant tactile feedback and per-game persistence.
public struct GameSetupSheetView: View {
    @ObservedObject var appState: AppState
    public let gameId: MinigameID

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @ScaledMetric(relativeTo: .title2) private var titleSize: CGFloat = 24
    @ScaledMetric(relativeTo: .headline) private var sectionHeadingSize: CGFloat = 15.5
    @ScaledMetric(relativeTo: .subheadline) private var bodySize: CGFloat = 13.5

    // Shared normalized selections initialized per gameId
    @State private var difficulty: Int
    @State private var useLivesMode: Bool
    @State private var durationSeconds: Double
    @State private var livesCount: Int
    @State private var overloadTargetSectors: Int

    public init(appState: AppState, gameId: MinigameID) {
        self.appState = appState
        self.gameId = gameId

        switch gameId {
        case .wanted:
            let cfg = appState.savedSoloWantedConfig()
            let snappedDiff = Self.snap(cfg.startingLevel, to: [1, 3, 6], fallback: 1)
            let snappedDur = Self.snap(cfg.soloStartingClockSeconds, to: [20.0, 30.0, 45.0, 60.0], fallback: 30.0)
            let snappedLives = Self.snap(cfg.livesCount, to: [1, 3, 5], fallback: 3)
            self._difficulty = State(initialValue: snappedDiff)
            self._useLivesMode = State(initialValue: cfg.useLivesMode)
            self._durationSeconds = State(initialValue: snappedDur)
            self._livesCount = State(initialValue: snappedLives)
            self._overloadTargetSectors = State(initialValue: 5)

        case .timber:
            let cfg = appState.savedSoloTimberConfig()
            let snappedDiff = Self.snap(cfg.difficulty, to: [1, 2], fallback: 1)
            let snappedDur = Self.snap(cfg.durationSeconds, to: [30.0, 45.0, 60.0], fallback: 30.0)
            let snappedLives = Self.snap(cfg.livesCount, to: [1, 3, 5], fallback: 3)
            self._difficulty = State(initialValue: snappedDiff)
            self._useLivesMode = State(initialValue: cfg.useLivesMode)
            self._durationSeconds = State(initialValue: snappedDur)
            self._livesCount = State(initialValue: snappedLives)
            self._overloadTargetSectors = State(initialValue: 5)

        case .colorDrop:
            let cfg = appState.savedSoloColorDropConfig()
            let snappedDiff = Self.snap(cfg.difficulty, to: [1, 2], fallback: 1)
            let isLives = (cfg.durationSeconds == nil)
            let snappedDur = Self.snap(cfg.durationSeconds ?? 60.0, to: [30.0, 60.0, 90.0], fallback: 60.0)
            let snappedLives = Self.snap(cfg.livesCount, to: [1, 3, 5], fallback: 1)
            self._difficulty = State(initialValue: snappedDiff)
            self._useLivesMode = State(initialValue: isLives)
            self._durationSeconds = State(initialValue: snappedDur)
            self._livesCount = State(initialValue: snappedLives)
            self._overloadTargetSectors = State(initialValue: 5)

        case .mathletics:
            let cfg = appState.savedSoloMathleticsConfig()
            let snappedDiff = Self.snap(cfg.level, to: [1, 2, 3], fallback: 2)
            let snappedDur = Self.snap(cfg.durationSeconds, to: [30.0, 60.0, 90.0], fallback: 60.0)
            let snappedLives = Self.snap(cfg.livesCount, to: [1, 3, 5], fallback: 3)
            self._difficulty = State(initialValue: snappedDiff)
            self._useLivesMode = State(initialValue: cfg.useLivesMode)
            self._durationSeconds = State(initialValue: snappedDur)
            self._livesCount = State(initialValue: snappedLives)
            self._overloadTargetSectors = State(initialValue: 5)

        case .overload:
            let cfg = appState.savedSoloOverloadConfig()
            let snappedDiff = Self.snap(cfg.difficulty, to: [1, 2], fallback: 1)
            let isLives = (cfg.durationSeconds == nil)
            let snappedDur = Self.snap(cfg.durationSeconds ?? 90.0, to: [60.0, 90.0, 120.0], fallback: 90.0)
            let snappedShields = Self.snap(cfg.maxShields, to: [1, 3, 5], fallback: 3)
            let snappedSectors = (cfg.targetSectors == 0) ? 0 : 5
            self._difficulty = State(initialValue: snappedDiff)
            self._useLivesMode = State(initialValue: isLives)
            self._durationSeconds = State(initialValue: snappedDur)
            self._livesCount = State(initialValue: snappedShields)
            self._overloadTargetSectors = State(initialValue: snappedSectors)

        case .starSnatch:
            let cfg = appState.savedSoloStarSnatchConfig()
            let snappedDiff = Self.snap(cfg.difficulty, to: [1, 2], fallback: 1)
            let isLives = (cfg.soloDurationSeconds == nil)
            let snappedDur = Self.snap(cfg.soloDurationSeconds ?? 60.0, to: [30.0, 60.0, 90.0], fallback: 60.0)
            let snappedLives = Self.snap(cfg.soloLives, to: [1, 3, 5], fallback: 3)
            self._difficulty = State(initialValue: snappedDiff)
            self._useLivesMode = State(initialValue: isLives)
            self._durationSeconds = State(initialValue: snappedDur)
            self._livesCount = State(initialValue: snappedLives)
            self._overloadTargetSectors = State(initialValue: 5)

        case .speedMatch, .memoryMatrix, .lostInMigration, .colorMatch, .chalkboardChallenge, .ebbAndFlow, .echoPulse,
             .lowToHigh, .headCount, .triangleMath, .connectMaze, .numberCruncher, .timeLapse:
            let cfg = appState.savedSoloBrainConfig(for: gameId)
            let snappedDiff = Self.snap(cfg.difficulty, to: [1, 2], fallback: 1)
            let isLives = cfg.resolvedUsesLives(for: gameId)
            let snappedDur = Self.snap(cfg.durationSeconds, to: [30.0, 45.0, 60.0, 90.0], fallback: 60.0)
            let snappedLives = Self.snap(cfg.livesCount ?? 3, to: [1, 3, 5], fallback: 3)
            self._difficulty = State(initialValue: snappedDiff)
            self._useLivesMode = State(initialValue: isLives)
            self._durationSeconds = State(initialValue: snappedDur)
            self._livesCount = State(initialValue: snappedLives)
            self._overloadTargetSectors = State(initialValue: 5)
        }
    }

    private var definition: MinigameDefinition {
        MinigameCatalog.definition(for: gameId)
    }

    private var accentColor: Color {
        Color(hex: definition.primaryHex)
    }

    private var readableAccent: Color {
        ArcadeTheme.darkReadableAccent(forHex: definition.primaryHex)
    }

    private var livesNounSingular: String {
        gameId == .overload ? "shield" : "life"
    }

    private var livesNounPlural: String {
        gameId == .overload ? "shields" : "lives"
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                ArcadeTheme.backgroundGradient.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 11) {
                        headerCard
                        difficultyCard
                        modeAndRuleCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 14)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomActionBar
            }
            .navigationTitle("Game Setup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") {
                        ArcadeFeedback.shared.playButtonTap()
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ArcadeTheme.textPrimary)
                    .accessibilityIdentifier("pregame.closeButton")
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDragIndicator(.visible)
    }

    // MARK: - Header Summary

    private var headerCard: some View {
        let def = definition
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: def.systemImage)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(ArcadeTheme.inkColor(onHex: def.primaryHex))
                    .frame(width: 46, height: 46)
                    .background(accentColor, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(def.shortTitle)
                        .font(.system(size: min(titleSize, 30), weight: .black))
                        .fontWidth(.condensed)
                        .foregroundStyle(ArcadeTheme.stageWhite)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    HStack(spacing: 6) {
                        Text(def.category.displayTitle)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(readableAccent)
                        if def.isCooperative {
                            Text("· Co-op & Solo")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(ArcadeTheme.coralSoft)
                        }
                    }
                }

                Spacer(minLength: 4)
            }

            Text(gameNoteText)
                .font(.system(size: min(bodySize, 15.5), weight: .regular))
                .foregroundStyle(ArcadeTheme.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(13)
        .consolePanel(cornerRadius: 18, fill: ArcadeTheme.surfaceRaised, borderColor: accentColor.opacity(0.36))
    }

    private var gameNoteText: String {
        if gameId == .speedMatch {
            return "Level 1 matches the previous card. Every 10 correct answers unlocks the next level (2 back, 3 back, and beyond)."
        }
        return definition.summary
    }

    // MARK: - Difficulty Selector Card

    private var difficultyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Difficulty", systemImage: "gauge.with.dots.needle.67percent")
                    .font(.system(size: min(sectionHeadingSize, 18), weight: .bold))
                    .foregroundStyle(ArcadeTheme.textPrimary)
                Spacer()
                Text(difficultyBadgeLabel)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(readableAccent)
            }

            difficultyPickerControl
                .accessibilityIdentifier("pregame.difficultyPicker")

            Text(difficultyExplanation)
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(ArcadeTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(13)
        .consolePanel(cornerRadius: 18, fill: ArcadeTheme.surfaceRaised)
    }

    @ViewBuilder
    private var difficultyPickerControl: some View {
        switch gameId {
        case .wanted:
            Picker("Difficulty", selection: $difficulty) {
                Text("Lv.1").tag(1)
                Text("Lv.3").tag(3)
                Text("Lv.6").tag(6)
            }
            .pickerStyle(.segmented)

        case .mathletics:
            Picker("Difficulty", selection: $difficulty) {
                Text("Lv.1").tag(1)
                Text("Lv.2").tag(2)
                Text("Lv.3").tag(3)
            }
            .pickerStyle(.segmented)

        default:
            Picker("Difficulty", selection: $difficulty) {
                Text("Normal").tag(1)
                Text("Hard").tag(2)
            }
            .pickerStyle(.segmented)
        }
    }

    private var difficultyBadgeLabel: String {
        switch gameId {
        case .wanted:
            switch difficulty {
            case 6: return "Expert"
            case 3: return "Hard"
            default: return "Normal"
            }
        case .mathletics:
            return "Level \(difficulty)"
        default:
            return difficulty >= 2 ? "Hard" : "Normal"
        }
    }

    private var difficultyExplanation: String {
        switch gameId {
        case .wanted:
            switch difficulty {
            case 6: return "Starts at Level 6 with fast drifting crowds and dense decoys."
            case 3: return "Starts at Level 3 with moving faces right from the opening round."
            default: return "Starts at Level 1 and escalates smoothly as you spot each target."
            }
        case .timber:
            return difficulty >= 2
                ? "Frequent left/right branch switches and a tougher 0.7s stun on bonks."
                : "Balanced branch rhythm with a 0.5s bonk stun."
        case .colorDrop:
            return difficulty >= 2
                ? "Faster chain acceleration, more color switches, and heavier wrong-tap drops."
                : "Steady progressive fall speed and smooth color chain rhythm."
        case .mathletics:
            switch difficulty {
            case 3: return "Fast mixed operations including division and larger values."
            case 2: return "Addition, subtraction, and multiplication sprints."
            default: return "Clean addition and subtraction warm-up."
            }
        case .overload:
            return difficulty >= 2
                ? "Tighter directive fuses and rapid reactor heat escalation."
                : "Standard fuse timers and steady sector ramp."
        case .starSnatch:
            return difficulty >= 2
                ? "More fake-out decoys, spotlight flickers, and tighter closing domes."
                : "Classic lantern standoffs with steady reaction windows."
        default:
            return difficulty >= 2
                ? "Harder puzzles, tighter margins, and higher score potential."
                : "Standard pacing designed for steady accuracy and streaks."
        }
    }

    // MARK: - Time / Lives Mode Card

    private var modeAndRuleCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Time or Lives", systemImage: useLivesMode ? "heart.fill" : "timer")
                    .font(.system(size: min(sectionHeadingSize, 18), weight: .bold))
                    .foregroundStyle(ArcadeTheme.textPrimary)
                Spacer()
                Text(ruleSummaryPill)
                    .font(.system(size: 11.5, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(useLivesMode ? ArcadeTheme.coralSoft : ArcadeTheme.gold)
            }

            Picker("Mode", selection: $useLivesMode) {
                Text("Timed").tag(false)
                Text(gameId == .overload ? "Shields" : "Lives").tag(true)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("pregame.modePicker")

            if useLivesMode {
                valueRow(title: gameId == .overload ? "Shields" : "Lives") {
                    Picker(gameId == .overload ? "Shields" : "Lives", selection: $livesCount) {
                        Text(gameId == .overload ? "1 shield" : "1 life").tag(1)
                        Text(gameId == .overload ? "3 shields" : "3 lives").tag(3)
                        Text(gameId == .overload ? "5 shields" : "5 lives").tag(5)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("pregame.valuePicker")
                }

                if gameId == .overload {
                    valueRow(title: "Shift length") {
                        Picker("Shift length", selection: $overloadTargetSectors) {
                            Text("5 sectors").tag(5)
                            Text("Endless").tag(0)
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("pregame.shiftPicker")
                    }
                }
            } else {
                valueRow(title: "Time limit") {
                    timedValuePicker
                        .accessibilityIdentifier("pregame.valuePicker")
                }

                if gameId == .overload {
                    valueRow(title: "Shields") {
                        Picker("Shields", selection: $livesCount) {
                            Text("1").tag(1)
                            Text("3").tag(3)
                            Text("5").tag(5)
                        }
                        .pickerStyle(.segmented)
                    }
                }
            }

            Text(modeExplanation)
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(ArcadeTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(13)
        .consolePanel(cornerRadius: 18, fill: ArcadeTheme.surfaceRaised)
    }

    @ViewBuilder
    private var timedValuePicker: some View {
        switch gameId {
        case .wanted:
            Picker("Time limit", selection: $durationSeconds) {
                Text("20s").tag(20.0)
                Text("30s").tag(30.0)
                Text("45s").tag(45.0)
                Text("60s").tag(60.0)
            }
            .pickerStyle(.segmented)

        case .timber:
            Picker("Time limit", selection: $durationSeconds) {
                Text("30s").tag(30.0)
                Text("45s").tag(45.0)
                Text("60s").tag(60.0)
            }
            .pickerStyle(.segmented)

        case .colorDrop, .mathletics, .starSnatch:
            Picker("Time limit", selection: $durationSeconds) {
                Text("30s").tag(30.0)
                Text("60s").tag(60.0)
                Text("90s").tag(90.0)
            }
            .pickerStyle(.segmented)

        case .overload:
            Picker("Time limit", selection: $durationSeconds) {
                Text("60s").tag(60.0)
                Text("90s").tag(90.0)
                Text("120s").tag(120.0)
            }
            .pickerStyle(.segmented)

        default:
            Picker("Time limit", selection: $durationSeconds) {
                Text("30s").tag(30.0)
                Text("45s").tag(45.0)
                Text("60s").tag(60.0)
                Text("90s").tag(90.0)
            }
            .pickerStyle(.segmented)
        }
    }

    @ViewBuilder
    private func valueRow<Control: View>(title: String, @ViewBuilder control: () -> Control) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(ArcadeTheme.textSecondary)
                .lineLimit(1)
            control()
        }
    }

    private var ruleSummaryPill: String {
        if useLivesMode {
            let unit = livesCount == 1 ? livesNounSingular : livesNounPlural
            return "\(livesCount) \(unit) · Untimed"
        }
        return "\(Int(durationSeconds.rounded()))s · Timed"
    }

    private var modeExplanation: String {
        if useLivesMode {
            let unit = livesCount == 1 ? livesNounSingular : livesNounPlural
            if gameId == .overload {
                let shiftText = overloadTargetSectors == 0 ? "endless sectors" : "5 escalating sectors"
                return "No shift timer. Survive \(shiftText) with \(livesCount) reactor \(unit)."
            }
            if gameId == .colorDrop {
                return livesCount == 1
                    ? "Classic endless drop. Wrong taps push the chain closer; touching the laser ends the run."
                    : "Untimed survival with \(livesCount) laser-threshold saves. Wrong taps push the chain closer."
            }
            return "No countdown clock. Play until you run out of \(livesCount) \(unit)."
        } else {
            let secs = Int(durationSeconds.rounded())
            if gameId == .wanted {
                return "Starts with \(secs)s on the clock. Spots add time; wrong taps cost time."
            }
            if gameId == .colorDrop {
                return "Survive the accelerating chain for \(secs)s without hitting the laser threshold."
            }
            if gameId == .overload {
                let unit = livesCount == 1 ? "shield" : "shields"
                return "Race a \(secs)-second shift with \(livesCount) reactor \(unit) to rack up fixes."
            }
            return "Score as high as possible before the \(secs)-second timer expires."
        }
    }

    // MARK: - Bottom Action Bar

    private var bottomActionBar: some View {
        VStack(spacing: 4) {
            Button {
                ArcadeFeedback.shared.playButtonTap()
                launchSelectedGame()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .bold))
                    Text("Start \(definition.shortTitle)")
                        .font(.system(size: 16, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                }
                .foregroundStyle(ArcadeTheme.stageInk)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 50)
            }
            .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 14))
            .accessibilityIdentifier("pregame.startButton")

            Button {
                ArcadeFeedback.shared.playButtonTap()
                appState.transitionSetupToCreateRoom(for: gameId)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Play with friends in a lobby")
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                }
                .foregroundStyle(ArcadeTheme.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("pregame.hostLobbyButton")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(
            ArcadeTheme.bgBottom.opacity(0.96)
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Color.white.opacity(0.10))
                        .frame(height: 1)
                }
        )
    }

    // MARK: - Launch

    private func launchSelectedGame() {
        switch gameId {
        case .wanted:
            let cfg = WantedMatchConfig(
                totalRounds: 10,
                startingLevel: difficulty,
                roundTimeLimitSeconds: 20.0,
                soloStartingClockSeconds: durationSeconds,
                useLivesMode: useLivesMode,
                livesCount: livesCount
            )
            appState.launchSoloWanted(config: cfg)

        case .timber:
            let cfg = TimberMatchConfig(
                targetChops: 60,
                durationSeconds: durationSeconds,
                difficulty: difficulty,
                useLivesMode: useLivesMode,
                livesCount: livesCount
            )
            appState.launchSoloTimber(config: cfg)

        case .colorDrop:
            let cfg = ColorDropMatchConfig(
                difficulty: difficulty,
                targetClears: 0,
                livesCount: useLivesMode ? livesCount : 1,
                durationSeconds: useLivesMode ? nil : durationSeconds
            )
            appState.launchSoloColorDrop(config: cfg)

        case .mathletics:
            let cfg = MathleticsConfig(
                level: difficulty,
                durationSeconds: durationSeconds,
                useLivesMode: useLivesMode,
                livesCount: livesCount
            )
            appState.launchSoloMathletics(config: cfg)

        case .overload:
            let cfg = OverloadConfig(
                difficulty: difficulty,
                targetSectors: useLivesMode ? overloadTargetSectors : 0,
                maxShields: livesCount,
                durationSeconds: useLivesMode ? nil : durationSeconds
            )
            appState.launchSoloOverload(config: cfg)

        case .starSnatch:
            let cfg = StarSnatchConfig(
                difficulty: difficulty,
                totalRounds: 7,
                soloLives: livesCount,
                soloDurationSeconds: useLivesMode ? nil : durationSeconds
            )
            appState.launchSoloStarSnatch(config: cfg)

        case .speedMatch, .memoryMatrix, .lostInMigration, .colorMatch, .chalkboardChallenge, .ebbAndFlow, .echoPulse,
             .lowToHigh, .headCount, .triangleMath, .connectMaze, .numberCruncher, .timeLapse:
            let cfg = BrainMatchConfig(
                difficulty: difficulty,
                durationSeconds: durationSeconds,
                useLivesMode: useLivesMode,
                livesCount: livesCount
            )
            appState.launchSoloBrainGame(gameId, config: cfg)
        }
    }

    // MARK: - Tag Snapping Helpers

    private static func snap(_ value: Int, to options: [Int], fallback: Int) -> Int {
        if options.contains(value) { return value }
        return options.min(by: { abs($0 - value) < abs($1 - value) }) ?? fallback
    }

    private static func snap(_ value: Double, to options: [Double], fallback: Double) -> Double {
        if let exact = options.first(where: { abs($0 - value) < 0.01 }) { return exact }
        return options.min(by: { abs($0 - value) < abs($1 - value) }) ?? fallback
    }
}
