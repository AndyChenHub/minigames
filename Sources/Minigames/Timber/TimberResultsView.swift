import SwiftUI

/// Post-match summary screen for Timber! with high-contrast dark matte cards over the woodland sky.
public struct TimberResultsView: View {
    @ObservedObject var viewModel: TimberViewModel
    let onPlayAgain: () -> Void
    let onExit: () -> Void

    public init(
        viewModel: TimberViewModel,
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

    public var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 20) {
                VStack(spacing: 6) {
                    if let winner = viewModel.standings.first {
                        Text(
                            viewModel.mode == .soloSprint
                                ? "\(viewModel.engine.chops) chops"
                                : "\(safeName(winner.displayName)) wins"
                        )
                        .font(.system(size: 34, weight: .black))
                        .fontWidth(.condensed)
                        .monospacedDigit()
                        .foregroundStyle(ArcadeTheme.stageWhite)
                        .shadow(color: Color.black.opacity(0.42), radius: 6, y: 2)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.76)
                    } else {
                        Text("Timber!")
                            .font(.system(size: 34, weight: .black))
                            .fontWidth(.condensed)
                            .foregroundStyle(ArcadeTheme.stageWhite)
                    }

                    Text(viewModel.mode == .soloSprint ? "Timber! blitz complete" : "Final race standings")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(ArcadeTheme.stageWhite.opacity(0.92))
                        .shadow(color: Color.black.opacity(0.35), radius: 4, y: 1)
                }
                .padding(.top, 20)

                // Standings cards
                VStack(spacing: 10) {
                    ForEach(Array(viewModel.standings.enumerated()), id: \.element.id) { index, stat in
                        let isLeader = (index == 0)
                        HStack(spacing: 12) {
                            rankMedallion(index)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(stat.badgeEmoji)
                                        .accessibilityHidden(true)
                                    Text(safeName(stat.displayName))
                                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                                        .foregroundStyle(ArcadeTheme.textPrimary)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    if stat.playerId == viewModel.localPlayerId {
                                        Text("You")
                                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                                            .foregroundStyle(ArcadeTheme.stageInk)
                                            .fixedSize(horizontal: true, vertical: false)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(ArcadeTheme.mint, in: Capsule())
                                    }
                                }
                                HStack(spacing: 8) {
                                    Label("\(stat.chops) chop\(stat.chops == 1 ? "" : "s")", systemImage: "hammer.fill")
                                    if stat.bestStreak >= 3 {
                                        Label("\(stat.bestStreak)x", systemImage: "flame.fill")
                                    }
                                    if stat.penalties > 0 {
                                        Label("\(stat.penalties) hit\(stat.penalties == 1 ? "" : "s")", systemImage: "exclamationmark.triangle.fill")
                                    }
                                }
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.80)
                                .foregroundStyle(ArcadeTheme.textSecondary)
                            }

                            Spacer(minLength: 6)

                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(stat.score)")
                                    .font(.system(size: 20, weight: .black, design: .monospaced))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.72)
                                    .foregroundStyle(ArcadeTheme.gold)
                                if let ms = stat.finishedElapsedMs {
                                    Text(String(format: "%.2fs", Double(ms) / 1000.0))
                                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(ArcadeTheme.mint)
                                }
                            }
                        }
                        .padding(14)
                        .consolePanel(
                            cornerRadius: 17,
                            fill: ArcadeTheme.ink.opacity(isLeader ? 0.88 : 0.78),
                            borderColor: isLeader ? ArcadeTheme.mint.opacity(0.72) : Color.white.opacity(0.20)
                        )
                    }
                }
                .padding(.horizontal, 18)

                if viewModel.mode == .soloSprint {
                    HStack(spacing: 10) {
                        statTile(title: "Best chops", value: "\(viewModel.soloBestChops)")
                        statTile(title: "High score", value: "\(viewModel.soloHighScore)")
                        statTile(title: "Speed", value: String(format: "%.1f/s", viewModel.chopsPerSecond))
                    }
                    .padding(.horizontal, 18)
                }

                VStack(spacing: 10) {
                    if viewModel.mode == .soloSprint || viewModel.isHost {
                        Button {
                            ArcadeFeedback.shared.playButtonTap()
                            onPlayAgain()
                        } label: {
                            Label(
                                viewModel.mode == .soloSprint ? "Chop again" : "Rematch everyone",
                                systemImage: "arrow.counterclockwise"
                            )
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(ArcadeTheme.stageInk)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 52)
                        }
                        .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 14))
                    } else {
                        Text("Waiting for host to start a rematch…")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(ArcadeTheme.stageWhite.opacity(0.90))
                            .padding(.vertical, 8)
                    }

                    Button {
                        ArcadeFeedback.shared.playButtonTap()
                        onExit()
                    } label: {
                        Text(viewModel.mode == .soloSprint ? "Back to Home" : "Back to Room")
                            .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(ArcadeTheme.stageWhite)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 50)
                    }
                    .buttonStyle(StageActionButtonStyle(variant: .secondaryBordered, cornerRadius: 14))
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 32)
            }
        }
    }

    private func rankMedallion(_ index: Int) -> some View {
        let ring: Color = {
            switch index {
            case 0: return ArcadeTheme.mint
            case 1: return Color(hex: 0xD1D5DB)
            case 2: return Color(hex: 0xD97706)
            default: return Color.white.opacity(0.24)
            }
        }()

        return ZStack {
            Circle()
                .fill(index == 0 ? ArcadeTheme.mint.opacity(0.20) : ArcadeTheme.surfaceWell)
                .frame(width: 36, height: 36)
                .overlay(Circle().strokeBorder(ring, lineWidth: index < 3 ? 1.8 : 1.0))

            if index == 0 {
                Image(systemName: "trophy.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(ArcadeTheme.mint)
            } else {
                Text("#\(index + 1)")
                    .font(.system(size: 13, weight: .black, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(index < 3 ? ring : ArcadeTheme.textSecondary)
            }
        }
        .accessibilityLabel("Rank \(index + 1)")
    }

    private func statTile(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(ArcadeTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
            Text(value)
                .font(.system(size: 17, weight: .black, design: .monospaced))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .foregroundStyle(ArcadeTheme.textPrimary)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 8)
        .padding(.vertical, 12)
        .consolePanel(cornerRadius: 14, fill: ArcadeTheme.ink.opacity(0.80), borderColor: Color.white.opacity(0.20))
    }
}
