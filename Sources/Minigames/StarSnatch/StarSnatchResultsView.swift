import SwiftUI

/// Post-match summary view for STAR SNATCH! styled in the twilight-violet obsidian register.
/// Shows `StagePodiumHeader` for multiplayer matches (2+ players), concise reaction stats,
/// inline rematch settings for solo/host, and `StageActionButtonStyle` CTAs.
public struct StarSnatchResultsView: View {
    @ObservedObject public var viewModel: StarSnatchViewModel
    public let onPlayAgain: (StarSnatchConfig) -> Void
    public let onExit: () -> Void

    @State private var selectedDifficulty: Int
    @State private var selectedRounds: Int

    private let twilightAccent = Color(hex: 0xA78BFA)

    public init(
        viewModel: StarSnatchViewModel,
        onPlayAgain: @escaping (StarSnatchConfig) -> Void,
        onExit: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.onPlayAgain = onPlayAgain
        self.onExit = onExit
        self._selectedDifficulty = State(initialValue: viewModel.config.difficulty)
        self._selectedRounds = State(initialValue: viewModel.config.totalRounds)
    }

    private func safeName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Player" : trimmed
    }

    private var podiumEntries: [StagePodiumEntry] {
        Array(viewModel.standings.prefix(3).enumerated()).map { index, player in
            StagePodiumEntry(
                id: player.playerId,
                displayName: safeName(player.displayName),
                character: player.character,
                primaryValue: "\(player.score)",
                secondaryValue: player.bestReactionMs.map { "\($0) ms" },
                rank: index + 1,
                isLocal: player.playerId == viewModel.localPlayerId
            )
        }
    }

    private var nextConfig: StarSnatchConfig {
        StarSnatchConfig(
            difficulty: selectedDifficulty,
            totalRounds: selectedRounds,
            soloLives: viewModel.config.soloLives,
            soloDurationSeconds: viewModel.config.soloDurationSeconds
        )
    }

    private var headlineText: String {
        if viewModel.isSolo {
            let count = viewModel.soloRoundsCleared
            if count == 0 {
                return "No grabs yet"
            }
            return "\(count) star\(count == 1 ? "" : "s") snatched"
        }
        if let leader = viewModel.standings.first {
            return "\(safeName(leader.displayName)) wins"
        }
        return "Star Snatch"
    }

    private var subtitleText: String {
        if viewModel.isSolo {
            let diffLabel = viewModel.config.difficulty >= 2 ? "Hard" : "Normal"
            if let fast = viewModel.soloRunBestReactionMs {
                return "\(diffLabel) trial · fastest grab \(fast) ms"
            }
            return "\(diffLabel) reflex trial complete"
        }
        if let leader = viewModel.standings.first {
            if let fast = leader.bestReactionMs {
                return "\(leader.score) pts · fastest \(fast) ms across \(viewModel.totalMultiplayerRounds) duels"
            }
            return "\(leader.score) pts across \(viewModel.totalMultiplayerRounds) duels"
        }
        return "Final duel standings"
    }

    public var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 20) {
                VStack(spacing: 6) {
                    Text(headlineText)
                        .font(.system(size: 34, weight: .black))
                        .fontWidth(.condensed)
                        .monospacedDigit()
                        .foregroundStyle(ArcadeTheme.stageWhite)
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)

                    Text(subtitleText)
                        .font(.system(size: 13.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Color(hex: 0xCFC5E0))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.84)
                }
                .padding(.top, 22)

                if !viewModel.isSolo && viewModel.standings.count >= 2 {
                    StagePodiumHeader(
                        entries: podiumEntries,
                        accentColor: twilightAccent,
                        isLightTheme: false
                    )
                    .padding(.top, 4)

                    multiplayerStandingsList
                } else {
                    soloSummaryLedger
                }

                if viewModel.canRestart {
                    rematchSettingsPanel
                }

                actionButtons
                    .padding(.bottom, 30)
            }
            .padding(.horizontal, 18)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Solo Ledger (Flat Hairline Matrix, No Nested Cards)

    private var soloSummaryLedger: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(uiImage: CharacterPortraitCache.portrait(for: viewModel.localCharacter))
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 54, height: 54)
                    .padding(3)
                    .background(viewModel.localCharacter.primaryColor.opacity(0.24), in: Circle())
                    .overlay(Circle().strokeBorder(viewModel.localCharacter.primaryColor, lineWidth: 2))

                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.localDisplayName)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(ArcadeTheme.stageWhite)
                        .lineLimit(1)
                    Text(viewModel.soloBestRound > 0
                         ? "Best run: Round \(viewModel.soloBestRound)"
                         : "First trial recorded")
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Color(hex: 0xCFC5E0))
                }

                Spacer(minLength: 6)

                Text("\(viewModel.soloScore)")
                    .font(.system(size: 28, weight: .black, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.gold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(16)

            Rectangle()
                .fill(Color.white.opacity(0.11))
                .frame(height: 1)

            HStack(spacing: 0) {
                ledgerCell(
                    label: "Fastest grab",
                    value: viewModel.soloRunBestReactionMs.map { "\($0) ms" } ?? "—",
                    accent: ArcadeTheme.gold
                )
                Rectangle()
                    .fill(Color.white.opacity(0.11))
                    .frame(width: 1, height: 58)
                ledgerCell(
                    label: "Best streak",
                    value: "\(viewModel.soloBestStreak)×",
                    accent: ArcadeTheme.stageWhite
                )
            }

            Rectangle()
                .fill(Color.white.opacity(0.11))
                .frame(height: 1)

            HStack(spacing: 0) {
                ledgerCell(
                    label: "Record reaction",
                    value: viewModel.soloBestReactionMs.map { "\($0) ms" } ?? "—",
                    accent: twilightAccent
                )
                Rectangle()
                    .fill(Color.white.opacity(0.11))
                    .frame(width: 1, height: 58)
                ledgerCell(
                    label: "Next dome",
                    value: "\(viewModel.soloCurrentTargetWindowMs) ms",
                    accent: Color(hex: 0xCFC5E0)
                )
            }
        }
        .consolePanel(cornerRadius: 20, fill: Color(hex: 0x171026), borderColor: twilightAccent.opacity(0.32))
    }

    private func ledgerCell(label: String, value: String, accent: Color) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 19, weight: .black, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color(hex: 0xBFB4D4))
                .lineLimit(1)
                .minimumScaleFactor(0.84)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 13)
    }

    // MARK: - Multiplayer Standings Rows

    private var multiplayerStandingsList: some View {
        VStack(spacing: 9) {
            ForEach(Array(viewModel.standings.enumerated()), id: \.element.id) { index, player in
                let isLeader = index == 0
                let isLocal = player.playerId == viewModel.localPlayerId

                HStack(spacing: 11) {
                    rankBadge(index: index)

                    Image(uiImage: CharacterPortraitCache.portrait(for: player.character))
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 34, height: 34)
                        .padding(2)
                        .background(player.character.primaryColor.opacity(0.22), in: Circle())
                        .overlay(Circle().strokeBorder(player.character.primaryColor, lineWidth: 1.5))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(safeName(player.displayName))
                                .font(.system(size: 15.5, weight: .bold))
                                .foregroundStyle(ArcadeTheme.stageWhite)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            if isLocal {
                                Text("You")
                                    .font(.system(size: 11, weight: .heavy))
                                    .foregroundStyle(ArcadeTheme.inkOnGold)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(ArcadeTheme.gold, in: Capsule())
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            if !player.isConnected {
                                Text("Left")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(ArcadeTheme.textTertiary)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }

                        HStack(spacing: 9) {
                            Label("\(player.wins)", systemImage: "trophy.fill")
                            if let bestMs = player.bestReactionMs {
                                Label("\(bestMs) ms", systemImage: "bolt.fill")
                            }
                            if player.streak >= 2 {
                                Label("\(player.streak)×", systemImage: "flame.fill")
                            }
                            if player.fouls > 0 {
                                Label("\(player.fouls)", systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(Color(hex: 0xFCA5A5))
                            }
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .foregroundStyle(Color(hex: 0xC6BBD9))
                    }

                    Spacer(minLength: 6)

                    Text("\(player.score)")
                        .font(.system(size: 20, weight: .black, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(isLeader ? ArcadeTheme.gold : ArcadeTheme.stageWhite)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 11)
                .consolePanel(
                    cornerRadius: 16,
                    fill: isLeader ? Color(hex: 0x261B38) : Color(hex: 0x160F24),
                    borderColor: isLeader ? ArcadeTheme.gold.opacity(0.55) : Color.white.opacity(0.12)
                )
            }
        }
    }

    private func rankBadge(index: Int) -> some View {
        let tint: Color
        switch index {
        case 0: tint = ArcadeTheme.gold
        case 1: tint = Color(hex: 0xD1D5DB)
        case 2: tint = Color(hex: 0xD97706)
        default: tint = Color(hex: 0xA89EC0)
        }
        return Text("#\(index + 1)")
            .font(.system(size: 12.5, weight: .black, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(tint)
            .frame(width: 28, alignment: .center)
    }

    // MARK: - Inline Difficulty / Duel Count Controls

    private var rematchSettingsPanel: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Difficulty")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xCFC5E0))
                Spacer(minLength: 8)
                Picker("Difficulty", selection: $selectedDifficulty) {
                    Text("Normal").tag(1)
                    Text("Hard").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(width: 164)
            }

            if viewModel.isHost {
                HStack {
                    Text("Duels")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(hex: 0xCFC5E0))
                    Spacer(minLength: 8)
                    Picker("Duels", selection: $selectedRounds) {
                        Text("5").tag(5)
                        Text("7").tag(7)
                        Text("10").tag(10)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 164)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .consolePanel(cornerRadius: 17, fill: Color(hex: 0x171026), borderColor: Color.white.opacity(0.13))
    }

    // MARK: - Actions

    private var actionButtons: some View {
        VStack(spacing: 10) {
            if viewModel.canRestart {
                Button {
                    ArcadeFeedback.shared.playButtonTap()
                    onPlayAgain(nextConfig)
                } label: {
                    Label(
                        viewModel.isSolo ? "Play again" : "Rematch everyone",
                        systemImage: "arrow.counterclockwise"
                    )
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(ArcadeTheme.stageInk)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 52)
                }
                .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 14))
                .disabled(viewModel.isStartingRematch)
                .opacity(viewModel.isStartingRematch ? 0.60 : 1.0)
                .accessibilityIdentifier("starSnatch.playAgainButton")
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(twilightAccent)
                    Text("Waiting for host to start a rematch…")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color(hex: 0xCFC5E0))
                }
                .padding(.vertical, 10)
            }

            Button {
                ArcadeFeedback.shared.playButtonTap()
                onExit()
            } label: {
                Text(viewModel.isSolo ? "Back to Home" : "Back to Room")
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(ArcadeTheme.stageWhite)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 50)
            }
            .buttonStyle(StageActionButtonStyle(variant: .secondaryBordered, cornerRadius: 14))
            .accessibilityIdentifier("starSnatch.backButton")
        }
    }
}
