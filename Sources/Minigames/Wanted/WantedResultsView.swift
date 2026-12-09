import SwiftUI

/// Post-match summary screen for Wanted! aligned with the obsidian party-stage system.
public struct WantedResultsView: View {
    @ObservedObject var viewModel: WantedViewModel
    let onPlayAgain: () -> Void
    let onExit: () -> Void

    @State private var hasTriggeredReplay = false

    public init(
        viewModel: WantedViewModel,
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

    private func character(for playerId: String) -> PlayableCharacter {
        if let match = viewModel.p2pSession.players.first(where: { $0.id == playerId }) {
            return match.character
        }
        if playerId == viewModel.localPlayerId {
            return viewModel.p2pSession.localCharacter
        }
        let sum = playerId.utf8.reduce(0) { ($0 &+ Int($1)) }
        let all = PlayableCharacter.allCases
        return all[sum % max(1, all.count)]
    }

    private var podiumEntries: [StagePodiumEntry] {
        Array(viewModel.standings.prefix(3).enumerated()).map { index, stat in
            StagePodiumEntry(
                id: stat.playerId,
                displayName: safeName(stat.displayName),
                character: character(for: stat.playerId),
                primaryValue: "\(stat.score)",
                secondaryValue: stat.fastestFindMs.map { String(format: "%.2fs", Double($0) / 1000.0) },
                rank: index + 1,
                isLocal: stat.playerId == viewModel.localPlayerId
            )
        }
    }

    public var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 20) {
                VStack(spacing: 6) {
                    if let champion = viewModel.standings.first {
                        Text(
                            viewModel.mode == .soloArcade
                                ? "Level \(viewModel.currentLevel)"
                                : "\(safeName(champion.displayName)) wins"
                        )
                        .font(.system(size: 34, weight: .black))
                        .fontWidth(.condensed)
                        .monospacedDigit()
                        .foregroundStyle(ArcadeTheme.stageWhite)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.76)
                    } else {
                        Text("Wanted!")
                            .font(.system(size: 34, weight: .black))
                            .fontWidth(.condensed)
                            .foregroundStyle(ArcadeTheme.stageWhite)
                    }

                    Text(viewModel.mode == .soloArcade ? "Arcade run complete" : "Final match standings")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(ArcadeTheme.textSecondary)
                }
                .padding(.top, 20)

                if viewModel.standings.count >= 2 {
                    StagePodiumHeader(entries: podiumEntries, accentColor: ArcadeTheme.gold)
                        .padding(.horizontal, 18)
                }

                // Standings / Stats Cards
                VStack(spacing: 10) {
                    ForEach(Array(viewModel.standings.enumerated()), id: \.element.id) { index, stat in
                        let isLeader = (index == 0)
                        HStack(spacing: 12) {
                            rankMedallion(index)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(safeName(stat.displayName))
                                        .font(.system(size: 16.5, weight: .bold))
                                        .foregroundStyle(ArcadeTheme.textPrimary)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    if stat.playerId == viewModel.localPlayerId {
                                        Text("You")
                                            .font(.system(size: 11, weight: .heavy))
                                            .foregroundStyle(ArcadeTheme.inkOnGold)
                                            .fixedSize(horizontal: true, vertical: false)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(ArcadeTheme.gold, in: Capsule())
                                    }
                                }
                                HStack(spacing: 8) {
                                    Label("\(stat.roundsWon) find\(stat.roundsWon == 1 ? "" : "s")", systemImage: "checkmark.circle.fill")
                                    if let fastest = stat.fastestFindMs {
                                        Label(String(format: "%.2fs", Double(fastest) / 1000.0), systemImage: "bolt.fill")
                                    }
                                    if stat.bestStreak >= 2 {
                                        Label("\(stat.bestStreak)x", systemImage: "flame.fill")
                                    }
                                }
                                .font(.system(size: 11.5, weight: .semibold))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                                .foregroundStyle(ArcadeTheme.textSecondary)
                            }

                            Spacer(minLength: 6)

                            Text("\(stat.score)")
                                .font(.system(size: 21, weight: .black, design: .monospaced))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .foregroundStyle(ArcadeTheme.gold)
                        }
                        .padding(14)
                        .consolePanel(
                            cornerRadius: 17,
                            fill: isLeader ? Color(hex: 0x241F16) : ArcadeTheme.surfaceRaised,
                            borderColor: isLeader ? ArcadeTheme.gold.opacity(0.60) : ArcadeTheme.cardBorder
                        )
                    }
                }
                .padding(.horizontal, 18)

                // Personal Bests box in Solo mode
                if viewModel.mode == .soloArcade {
                    HStack(spacing: 10) {
                        recordTile(title: "High score", value: "\(viewModel.soloHighScore)")
                        recordTile(title: "Best level", value: "Lv.\(viewModel.soloBestLevel)")
                        if let fast = viewModel.soloFastestFindMs {
                            recordTile(title: "Fastest", value: String(format: "%.2fs", Double(fast) / 1000.0))
                        }
                    }
                    .padding(.horizontal, 18)
                }

                // Action Buttons
                VStack(spacing: 10) {
                    if viewModel.mode == .soloArcade || viewModel.isHost {
                        Button {
                            guard !hasTriggeredReplay, case .finished = viewModel.phase else { return }
                            hasTriggeredReplay = true
                            ArcadeFeedback.shared.playButtonTap()
                            onPlayAgain()
                        } label: {
                            Label(
                                viewModel.mode == .soloArcade ? "Play again" : "Rematch everyone",
                                systemImage: "arrow.counterclockwise"
                            )
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(ArcadeTheme.stageInk)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 52)
                        }
                        .disabled(hasTriggeredReplay)
                        .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 14))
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
                        Text(viewModel.mode == .soloArcade ? "Back to Home" : "Back to Room")
                            .font(.system(size: 15.5, weight: .semibold))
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
        .onAppear {
            hasTriggeredReplay = false
        }
        .onChange(of: viewModel.phase) { _, newPhase in
            if case .finished = newPhase {
                hasTriggeredReplay = false
            }
        }
    }

    private func rankMedallion(_ index: Int) -> some View {
        let ring: Color = {
            switch index {
            case 0: return ArcadeTheme.gold
            case 1: return Color(hex: 0xD1D5DB)
            case 2: return Color(hex: 0xD97706)
            default: return ArcadeTheme.cardBorder
            }
        }()

        return ZStack {
            Circle()
                .fill(index == 0 ? ArcadeTheme.gold.opacity(0.20) : ArcadeTheme.surfaceWell)
                .frame(width: 36, height: 36)
                .overlay(Circle().strokeBorder(ring, lineWidth: index < 3 ? 1.8 : 1.0))

            if index == 0 {
                Image(systemName: "trophy.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(ArcadeTheme.gold)
            } else {
                Text("#\(index + 1)")
                    .font(.system(size: 13, weight: .black, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(index < 3 ? ring : ArcadeTheme.textSecondary)
            }
        }
        .accessibilityLabel("Rank \(index + 1)")
    }

    private func recordTile(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ArcadeTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
            Text(value)
                .font(.system(size: 18, weight: .black, design: .monospaced))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(ArcadeTheme.textPrimary)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 8)
        .padding(.vertical, 12)
        .consolePanel(cornerRadius: 14, fill: ArcadeTheme.surfaceRaised)
    }
}
