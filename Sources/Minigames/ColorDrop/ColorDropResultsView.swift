import SwiftUI

/// Post-match summary & single-winner podium screen for COLOR DROP!.
public struct ColorDropResultsView: View {
    @ObservedObject public var viewModel: ColorDropViewModel
    public let onPlayAgain: () -> Void
    public let onExit: () -> Void

    private let accentRose = Color(hex: 0xFF5E7E)
    private let accentCyan = Color(hex: 0x06B6D4)

    public init(
        viewModel: ColorDropViewModel,
        onPlayAgain: @escaping () -> Void,
        onExit: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.onPlayAgain = onPlayAgain
        self.onExit = onExit
    }

    private func safeName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Player" : trimmed
    }

    private var podiumEntries: [StagePodiumEntry] {
        Array(viewModel.standings.prefix(3).enumerated()).map { idx, player in
            StagePodiumEntry(
                id: player.playerId,
                displayName: safeName(player.displayName),
                character: player.character,
                primaryValue: "\(player.cleared)",
                secondaryValue: player.isEliminated ? "Out" : "Survived",
                rank: idx + 1,
                isLocal: player.playerId == viewModel.localPlayerId
            )
        }
    }

    private var headlineText: String {
        if viewModel.mode == .solo {
            return "\(viewModel.engine.clearedCount) cleared"
        }
        if let winner = viewModel.standings.first {
            return winner.playerId == viewModel.localPlayerId
                ? "You win!"
                : "\(safeName(winner.displayName)) wins!"
        }
        return "Color Drop!"
    }

    private var subtitleText: String {
        if viewModel.mode == .solo {
            if let dur = viewModel.maxDurationSeconds {
                let secs = Int(dur.rounded())
                return viewModel.didWinSoloTimed
                    ? "\(secs)s Color Drop sprint cleared!"
                    : "Laser threshold hit during \(secs)s sprint"
            }
            let diff = viewModel.activeConfig.difficulty >= 2 ? "Hard" : "Normal"
            return "Laser threshold reached · \(diff) · Peak \(String(format: "%.1f×", viewModel.engine.speedMultiplier)) speed"
        }
        if viewModel.targetClears > 0 {
            return "First to \(viewModel.targetClears) balls · 1 winner"
        }
        return "Last survivor wins · Peak \(String(format: "%.1f×", viewModel.engine.speedMultiplier)) speed"
    }

    public var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x0E1226), Color(hex: 0x151B36), Color(hex: 0x090C18)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    VStack(spacing: 8) {
                        Image(systemName: viewModel.mode == .solo
                              ? (viewModel.didWinSoloTimed ? "trophy.fill" : "circle.hexagongrid.fill")
                              : "crown.fill")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(ArcadeTheme.gold)
                            .frame(width: 58, height: 58)
                            .background(accentRose.opacity(0.18), in: Circle())
                            .overlay(Circle().strokeBorder(accentRose.opacity(0.45), lineWidth: 1.2))
                            .accessibilityHidden(true)

                        Text(headlineText)
                            .font(.system(size: 34, weight: .black))
                            .fontWidth(.condensed)
                            .monospacedDigit()
                            .foregroundStyle(ArcadeTheme.stageWhite)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.76)

                        Text(subtitleText)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(ArcadeTheme.textSecondary)
                            .multilineTextAlignment(.center)

                        if viewModel.mode == .solo && viewModel.soloBestCleared > 0 {
                            Text("Personal best: \(viewModel.soloBestCleared) cleared")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(accentCyan)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(ArcadeTheme.surfaceRaised, in: Capsule())
                                .overlay(Capsule().strokeBorder(accentCyan.opacity(0.42), lineWidth: 1))
                        }
                    }
                    .padding(.top, 18)

                    if viewModel.standings.count >= 2 {
                        StagePodiumHeader(
                            entries: podiumEntries,
                            accentColor: accentRose,
                            isLightTheme: false
                        )
                        .padding(.horizontal, 18)
                    }

                    // Local summary stats row
                    HStack(spacing: 10) {
                        statTile(title: "Score", value: "\(viewModel.engine.score)", accent: accentCyan)
                        statTile(title: "Best streak", value: "\(viewModel.engine.bestStreak)", accent: ArcadeTheme.gold)
                        statTile(title: "Top speed", value: String(format: "%.1f×", viewModel.engine.speedMultiplier), accent: accentRose)
                    }
                    .padding(.horizontal, 18)

                    // Ranked standings rows
                    VStack(spacing: 9) {
                        ForEach(Array(viewModel.standings.enumerated()), id: \.element.playerId) { idx, player in
                            let isWinner = (idx == 0)
                            let isLocal = (player.playerId == viewModel.localPlayerId)
                            HStack(spacing: 12) {
                                Text("#\(idx + 1)")
                                    .font(.system(size: 13, weight: .black, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(isWinner ? ArcadeTheme.gold : ArcadeTheme.textSecondary)
                                    .frame(width: 28)

                                Image(uiImage: CharacterPortraitCache.portrait(for: player.character))
                                    .resizable()
                                    .interpolation(.high)
                                    .scaledToFit()
                                    .frame(width: 34, height: 34)
                                    .padding(2)
                                    .background(player.character.primaryColor.opacity(0.22), in: Circle())
                                    .overlay(Circle().strokeBorder(isWinner ? ArcadeTheme.gold : player.character.primaryColor, lineWidth: 1.5))

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(safeName(player.displayName))
                                            .font(.system(size: 15.5, weight: .bold))
                                            .foregroundStyle(ArcadeTheme.stageWhite)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        if isLocal {
                                            Text("You")
                                                .font(.system(size: 11, weight: .heavy))
                                                .foregroundStyle(ArcadeTheme.stageInk)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1.5)
                                                .background(accentCyan, in: Capsule())
                                        }
                                        if viewModel.standings.count >= 2 && isWinner {
                                            Text("WINNER")
                                                .font(.system(size: 11, weight: .black))
                                                .foregroundStyle(ArcadeTheme.inkOnGold)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1.5)
                                                .background(ArcadeTheme.gold, in: Capsule())
                                        }
                                    }

                                    Text(playerStatusDetail(player))
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(ArcadeTheme.textSecondary)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 6)

                                Text("\(player.cleared)")
                                    .font(.system(size: 20, weight: .black, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(isWinner ? ArcadeTheme.gold : ArcadeTheme.stageWhite)
                            }
                            .padding(.horizontal, 13)
                            .padding(.vertical, 11)
                            .consolePanel(
                                cornerRadius: 16,
                                fill: isWinner ? Color(hex: 0x1E2340) : ArcadeTheme.surfaceRaised,
                                borderColor: isWinner ? ArcadeTheme.gold.opacity(0.55) : ArcadeTheme.cardBorder
                            )
                        }
                    }
                    .padding(.horizontal, 18)

                    // Action buttons
                    VStack(spacing: 10) {
                        if viewModel.mode == .solo || viewModel.isHost {
                            Button {
                                ArcadeFeedback.shared.playButtonTap()
                                onPlayAgain()
                            } label: {
                                Label(
                                    viewModel.mode == .solo ? "Play again" : "Rematch everyone",
                                    systemImage: "arrow.counterclockwise"
                                )
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(ArcadeTheme.stageInk)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 52)
                            }
                            .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 14))
                            .accessibilityIdentifier("colorDrop.playAgainButton")
                        } else {
                            Text("Waiting for host to start a rematch…")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(ArcadeTheme.textSecondary)
                                .padding(.vertical, 8)
                        }

                        Button {
                            ArcadeFeedback.shared.playButtonTap()
                            onExit()
                        } label: {
                            Text(viewModel.mode == .solo ? "Back to Home" : "Back to Room")
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundStyle(ArcadeTheme.stageWhite)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 48)
                        }
                        .buttonStyle(StageActionButtonStyle(variant: .secondaryBordered, cornerRadius: 14))
                        .accessibilityIdentifier("colorDrop.backButton")
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 26)
                }
                .frame(maxWidth: 500)
                .frame(maxWidth: .infinity)
            }
        }
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("colorDrop.resultsView")
    }

    private func playerStatusDetail(_ player: ColorDropPlayerProgress) -> String {
        if let finMs = player.finishedElapsedMs {
            return String(format: "Finished in %.1fs · %d pts", Double(finMs) / 1000.0, player.score)
        }
        if player.isEliminated {
            if let outMs = player.eliminatedElapsedMs {
                return String(format: "Breached at %.1fs · %d mistakes", Double(outMs) / 1000.0, player.mistakes)
            }
            return "Threshold breached · \(player.mistakes) mistakes"
        }
        return "Survived · \(player.score) pts · \(player.mistakes) mistakes"
    }

    private func statTile(title: String, value: String, accent: Color) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 19, weight: .black, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.76)
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(ArcadeTheme.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .consolePanel(cornerRadius: 15, fill: ArcadeTheme.surfaceRaised, borderColor: accent.opacity(0.28))
    }
}
