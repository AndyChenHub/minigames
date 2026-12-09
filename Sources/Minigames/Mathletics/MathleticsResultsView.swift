import SwiftUI

/// Live Mathletics post-match 60-second podium & accuracy summary screen.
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

    private func safeName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Player" : trimmed
    }

    public var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 18) {
                let winner = rankedPlayers.first
                let localWon = (winner?.playerId == viewModel.localPlayerId)

                VStack(spacing: 8) {
                    if let winner {
                        Image(uiImage: CharacterPortraitCache.portrait(for: winner.character))
                            .resizable()
                            .scaledToFit()
                            .frame(width: 72, height: 72)
                            .padding(6)
                            .background(Color.white.opacity(0.92), in: Circle())
                            .overlay(Circle().stroke(ArcadeTheme.gold, lineWidth: 3))
                            .shadow(color: Color.black.opacity(0.22), radius: 8, y: 4)

                        Text(viewModel.mode == .solo ? "\(winner.score) correct" : "\(safeName(winner.displayName)) wins")
                            .font(.system(size: 32, weight: .black))
                            .fontWidth(.condensed)
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .shadow(color: Color(red: 0.04, green: 0.28, blue: 0.56).opacity(0.75), radius: 4, y: 2)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.76)
                    }

                    Text(viewModel.mode == .solo ? "Time's up · 60s arithmetic sprint" : (localWon ? "First across the finish" : "Race complete"))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(red: 0.05, green: 0.28, blue: 0.54))

                    if viewModel.soloBestScore > 0 {
                        Text("Personal best: \(viewModel.soloBestScore) in 60s")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(Color(red: 0.05, green: 0.26, blue: 0.52))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.78), in: Capsule())
                    }
                }
                .padding(.top, 16)

                // Local performance quick stats
                if let me = rankedPlayers.first(where: { $0.playerId == viewModel.localPlayerId }) {
                    HStack(spacing: 10) {
                        statCard(title: "Score", value: "\(me.score)", accent: Color(red: 0.06, green: 0.36, blue: 0.78))
                        statCard(title: "Accuracy", value: "\(me.accuracyPercent)%", accent: Color(red: 0.06, green: 0.48, blue: 0.12))
                        statCard(title: "Streak", value: "\(me.bestStreak)", accent: Color(red: 0.64, green: 0.27, blue: 0.01))
                    }
                }

                // Ranked leaderboard (strictly only joined players!)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Final standings")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color(red: 0.05, green: 0.26, blue: 0.52))

                    ForEach(Array(rankedPlayers.enumerated()), id: \.element.playerId) { idx, player in
                        let isMe = (player.playerId == viewModel.localPlayerId)
                        let shownName = safeName(player.displayName)
                        HStack(spacing: 12) {
                            Text("#\(idx + 1)")
                                .font(.system(size: 15, weight: .black, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(idx == 0 ? Color(red: 0.56, green: 0.32, blue: 0.0) : Color(red: 0.08, green: 0.30, blue: 0.56))
                                .frame(width: 30, alignment: .leading)

                            Image(uiImage: CharacterPortraitCache.portrait(for: player.character))
                                .resizable()
                                .scaledToFit()
                                .frame(width: 34, height: 34)
                                .padding(2)
                                .background(Color.white, in: Circle())

                            VStack(alignment: .leading, spacing: 1) {
                                Text(isMe ? "\(shownName) (You)" : shownName)
                                    .font(.system(size: 15, weight: .black, design: .rounded))
                                    .foregroundStyle(Color(red: 0.06, green: 0.22, blue: 0.44))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Text("\(player.accuracyPercent)% accuracy · \(player.wrongCount) missed")
                                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.82)
                                    .foregroundStyle(Color(red: 0.10, green: 0.32, blue: 0.56))
                            }

                            Spacer(minLength: 4)

                            Text("\(player.score)")
                                .font(.system(size: 20, weight: .black, design: .monospaced))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(Color(red: 0.08, green: 0.42, blue: 0.84), in: Capsule())
                        }
                        .padding(10)
                        .background(Color.white.opacity(isMe ? 0.90 : 0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(isMe ? ArcadeTheme.gold : Color.white, lineWidth: isMe ? 2 : 1.2)
                        )
                    }
                }
                .padding(14)
                .background(Color.white.opacity(0.34), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.white.opacity(0.8), lineWidth: 1.5)
                )

                VStack(spacing: 10) {
                    if viewModel.canRestart {
                        Button {
                            ArcadeFeedback.shared.playButtonTap()
                            onPlayAgain()
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.clockwise")
                                Text("Play again (60s)")
                            }
                            .font(.system(size: 16.5, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 52)
                            .background(
                                LinearGradient(
                                    colors: [Color(red: 0.07, green: 0.52, blue: 0.14), Color(red: 0.04, green: 0.39, blue: 0.09)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .stroke(Color.white.opacity(0.85), lineWidth: 1.5)
                            )
                            .shadow(color: Color.black.opacity(0.20), radius: 8, y: 4)
                        }
                        .buttonStyle(CartridgePressStyle(depth: 1.5))
                        .accessibilityIdentifier("mathletics.playAgainButton")
                    }

                    Button {
                        ArcadeFeedback.shared.playButtonTap()
                        onExit()
                    } label: {
                        Text(viewModel.mode == .solo ? "Back to Home" : "Back to Room")
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Color(red: 0.05, green: 0.26, blue: 0.52))
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 50)
                            .background(Color.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                            .shadow(color: Color.black.opacity(0.12), radius: 6, y: 3)
                    }
                    .buttonStyle(CartridgePressStyle(depth: 1.5))
                    .accessibilityIdentifier("mathletics.backButton")
                }
            }
            .padding(18)
        }
    }

    private func statCard(title: String, value: String, accent: Color) -> some View {
        VStack(spacing: 3) {
            Text(title)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .foregroundStyle(Color(red: 0.08, green: 0.28, blue: 0.52))
            Text(value)
                .font(.system(size: 21, weight: .black, design: .monospaced))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .foregroundStyle(accent)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 6)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.86), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white, lineWidth: 1.4)
        )
    }
}
