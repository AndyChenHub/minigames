import SwiftUI

/// Post-match summary screen for Live Mathletics harmonized onto the obsidian + electric-sky
/// party-stage design system with shared podium header and flat standings stack.
public struct MathleticsResultsView: View {
    @ObservedObject var viewModel: MathleticsViewModel
    let onPlayAgain: () -> Void
    let onExit: () -> Void

    public init(
        viewModel: MathleticsViewModel,
        onPlayAgain: @escaping () -> Void,
        onExit: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.onPlayAgain = onPlayAgain
        self.onExit = onExit
    }

    private var rankedPlayers: [MathleticsPlayerProgress] {
        viewModel.standings.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.wrongCount != rhs.wrongCount { return lhs.wrongCount < rhs.wrongCount }
            if lhs.bestStreak != rhs.bestStreak { return lhs.bestStreak > rhs.bestStreak }
            return lhs.playerId < rhs.playerId
        }
    }

    private var durationSecondsInt: Int {
        max(1, Int(viewModel.maxDurationSeconds.rounded()))
    }

    private func safeName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Player" : trimmed
    }

    private var podiumEntries: [StagePodiumEntry] {
        Array(rankedPlayers.prefix(3).enumerated()).map { idx, player in
            StagePodiumEntry(
                id: player.playerId,
                displayName: safeName(player.displayName),
                character: player.character,
                primaryValue: "\(player.score)",
                secondaryValue: "\(player.accuracyPercent)%",
                rank: idx + 1,
                isLocal: player.playerId == viewModel.localPlayerId
            )
        }
    }

    public var body: some View {
        let ranked = rankedPlayers
        let winner = ranked.first
        let localWon = (winner?.playerId == viewModel.localPlayerId)

        ZStack {
            ArcadeTheme.void.ignoresSafeArea()

            RadialGradient(
                colors: [
                    ArcadeTheme.sky.opacity(0.36),
                    Color(hex: 0x0C3566, alpha: 0.22),
                    Color.clear
                ],
                center: UnitPoint(x: 0.5, y: 0.0),
                startRadius: 16,
                endRadius: 400
            )
            .ignoresSafeArea()
            .accessibilityHidden(true)

            StageFilmGrainOverlay(opacity: 0.036)
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    VStack(spacing: 8) {
                        if ranked.count < 2, let winner {
                            Image(uiImage: CharacterPortraitCache.portrait(for: winner.character))
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .frame(width: 72, height: 72)
                                .padding(6)
                                .background(ArcadeTheme.surfaceRaised, in: Circle())
                                .overlay(Circle().strokeBorder(ArcadeTheme.sky, lineWidth: 2.6))
                                .shadow(color: Color.black.opacity(0.42), radius: 12, y: 6)
                        }

                        if let winner {
                            Text(
                                viewModel.mode == .solo
                                    ? "\(winner.score) correct"
                                    : "\(safeName(winner.displayName)) wins"
                            )
                            .font(.system(size: 34, weight: .black))
                            .fontWidth(.condensed)
                            .monospacedDigit()
                            .foregroundStyle(ArcadeTheme.stageWhite)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.76)
                        } else {
                            Text("Mathletics")
                                .font(.system(size: 34, weight: .black))
                                .fontWidth(.condensed)
                                .foregroundStyle(ArcadeTheme.stageWhite)
                        }

                        let soloLivesLabel = "\(viewModel.maxLives) \(viewModel.maxLives == 1 ? "life" : "lives")"
                        Text(
                            viewModel.mode == .solo
                                ? (viewModel.usesLives
                                    ? "Level \(viewModel.level) · \(soloLivesLabel) arithmetic trial"
                                    : "Level \(viewModel.level) · \(durationSecondsInt)s arithmetic sprint")
                                : (localWon ? "First across the finish · Level \(viewModel.level)" : "Race complete · Level \(viewModel.level)")
                        )
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundStyle(ArcadeTheme.textSecondary)

                        if viewModel.soloBestScore > 0 && viewModel.mode == .solo {
                            Text("Personal best: \(viewModel.soloBestScore) (Lv.2 · 60s)")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(ArcadeTheme.sky)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(ArcadeTheme.surfaceRaised, in: Capsule())
                                .overlay(Capsule().strokeBorder(ArcadeTheme.sky.opacity(0.42), lineWidth: 1))
                        }
                    }
                    .padding(.top, 20)

                    if ranked.count >= 2 {
                        StagePodiumHeader(
                            entries: podiumEntries,
                            accentColor: ArcadeTheme.sky,
                            isLightTheme: false
                        )
                        .padding(.horizontal, 18)
                    }

                    // Local performance summary tiles
                    if let me = ranked.first(where: { $0.playerId == viewModel.localPlayerId }) {
                        HStack(spacing: 10) {
                            statTile(title: "Score", value: "\(me.score)", accent: ArcadeTheme.sky)
                            statTile(title: "Accuracy", value: "\(me.accuracyPercent)%", accent: ArcadeTheme.mint)
                            statTile(title: "Best streak", value: "\(me.bestStreak)", accent: ArcadeTheme.gold)
                        }
                        .padding(.horizontal, 18)
                    }

                    // Flat ranked standings rows (zero nested cards)
                    VStack(spacing: 10) {
                        ForEach(Array(ranked.enumerated()), id: \.element.playerId) { idx, player in
                            let isLeader = (idx == 0)
                            let isMe = (player.playerId == viewModel.localPlayerId)
                            HStack(spacing: 12) {
                                rankMedallion(idx)

                                Image(uiImage: CharacterPortraitCache.portrait(for: player.character))
                                    .resizable()
                                    .interpolation(.high)
                                    .scaledToFit()
                                    .frame(width: 34, height: 34)
                                    .padding(2)
                                    .background(ArcadeTheme.surfaceWell, in: Circle())
                                    .overlay(
                                        Circle().strokeBorder(
                                            isLeader ? ArcadeTheme.sky.opacity(0.8) : Color.white.opacity(0.20),
                                            lineWidth: 1.4
                                        )
                                    )

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(safeName(player.displayName))
                                            .font(.system(size: 16, weight: .bold, design: .rounded))
                                            .foregroundStyle(ArcadeTheme.textPrimary)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        if isMe {
                                            Text("You")
                                                .font(.system(size: 11, weight: .heavy, design: .rounded))
                                                .foregroundStyle(ArcadeTheme.stageInk)
                                                .fixedSize(horizontal: true, vertical: false)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(ArcadeTheme.sky, in: Capsule())
                                        }
                                    }
                                    HStack(spacing: 8) {
                                        Label("\(player.accuracyPercent)%", systemImage: "checkmark.circle.fill")
                                        Label("\(player.wrongCount) missed", systemImage: "xmark.circle.fill")
                                    }
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.82)
                                    .foregroundStyle(ArcadeTheme.textSecondary)
                                }

                                Spacer(minLength: 6)

                                Text("\(player.score)")
                                    .font(.system(size: 21, weight: .black, design: .monospaced))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.72)
                                    .foregroundStyle(ArcadeTheme.sky)
                            }
                            .padding(14)
                            .consolePanel(
                                cornerRadius: 17,
                                fill: isLeader ? Color(hex: 0x132030) : ArcadeTheme.surfaceRaised,
                                borderColor: isLeader ? ArcadeTheme.sky.opacity(0.62) : ArcadeTheme.cardBorder
                            )
                        }
                    }
                    .padding(.horizontal, 18)

                    // Action Buttons (Pure-White Primary Rule)
                    VStack(spacing: 10) {
                        if viewModel.canRestart {
                            Button {
                                ArcadeFeedback.shared.playButtonTap()
                                onPlayAgain()
                            } label: {
                                let soloRetryLabel = viewModel.usesLives
                                    ? "Play again (\(viewModel.maxLives) \(viewModel.maxLives == 1 ? "life" : "lives"))"
                                    : "Play again (\(durationSecondsInt)s)"
                                Label(
                                    viewModel.mode == .solo ? soloRetryLabel : "Rematch everyone",
                                    systemImage: "arrow.counterclockwise"
                                )
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(ArcadeTheme.stageInk)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 52)
                            }
                            .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 14))
                            .accessibilityIdentifier("mathletics.playAgainButton")
                        } else {
                            Text("Waiting for host to start a rematch…")
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(ArcadeTheme.textSecondary)
                                .padding(.vertical, 8)
                        }

                        Button {
                            ArcadeFeedback.shared.playButtonTap()
                            onExit()
                        } label: {
                            Text(viewModel.mode == .solo ? "Back to Home" : "Back to Room")
                                .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(ArcadeTheme.stageWhite)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 50)
                        }
                        .buttonStyle(StageActionButtonStyle(variant: .secondaryBordered, cornerRadius: 14))
                        .accessibilityIdentifier("mathletics.backButton")
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 32)
                }
            }
        }
    }

    private func rankMedallion(_ index: Int) -> some View {
        let ring: Color = {
            switch index {
            case 0: return ArcadeTheme.sky
            case 1: return Color(hex: 0xD1D5DB)
            case 2: return Color(hex: 0xD97706)
            default: return ArcadeTheme.cardBorder
            }
        }()

        return ZStack {
            Circle()
                .fill(index == 0 ? ArcadeTheme.sky.opacity(0.20) : ArcadeTheme.surfaceWell)
                .frame(width: 36, height: 36)
                .overlay(Circle().strokeBorder(ring, lineWidth: index < 3 ? 1.8 : 1.0))

            if index == 0 {
                Image(systemName: "trophy.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(ArcadeTheme.sky)
            } else {
                Text("#\(index + 1)")
                    .font(.system(size: 13, weight: .black, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(index < 3 ? ring : ArcadeTheme.textSecondary)
            }
        }
        .accessibilityLabel("Rank \(index + 1)")
    }

    private func statTile(title: String, value: String, accent: Color) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .foregroundStyle(ArcadeTheme.textSecondary)
            Text(value)
                .font(.system(size: 20, weight: .black, design: .monospaced))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .foregroundStyle(accent)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 6)
        .padding(.vertical, 12)
        .consolePanel(cornerRadius: 14, fill: ArcadeTheme.surfaceRaised)
    }
}
