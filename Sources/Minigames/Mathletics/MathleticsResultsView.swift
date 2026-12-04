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

    public var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                let winner = rankedPlayers.first
                let localWon = (winner?.playerId == viewModel.localPlayerId)

                VStack(spacing: 8) {
                    Text(viewModel.mode == .solo ? "TIME'S UP!" : (localWon ? "CHAMPION!" : "RACE COMPLETE!"))
                        .font(.system(size: 13, weight: .black, design: .rounded))
                        .tracking(2.2)
                        .foregroundStyle(Color(red: 0.06, green: 0.34, blue: 0.68))

                    if let winner {
                        Image(uiImage: CharacterPortraitCache.portrait(for: winner.character))
                            .resizable()
                            .scaledToFit()
                            .frame(width: 72, height: 72)
                            .padding(6)
                            .background(Color.white.opacity(0.92), in: Circle())
                            .overlay(Circle().stroke(ArcadeTheme.gold, lineWidth: 3))
                            .shadow(color: Color.black.opacity(0.22), radius: 8, y: 4)

                        Text(viewModel.mode == .solo ? "\(winner.score) CORRECT!" : "\(winner.displayName) WINS!")
                            .font(.system(size: 30, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .shadow(color: Color(red: 0.04, green: 0.28, blue: 0.56).opacity(0.75), radius: 3, y: 2)
                    }

                    if viewModel.soloBestScore > 0 {
                        Text("PERSONAL BEST: \(viewModel.soloBestScore) IN 60s")
                            .font(.system(size: 12, weight: .black, design: .monospaced))
                            .foregroundStyle(Color(red: 0.06, green: 0.30, blue: 0.58))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.72), in: Capsule())
                    }
                }
                .padding(.top, 16)

                // Local performance quick stats
                if let me = rankedPlayers.first(where: { $0.playerId == viewModel.localPlayerId }) {
                    HStack(spacing: 10) {
                        statCard(title: "SCORE", value: "\(me.score)", accent: Color(red: 0.08, green: 0.44, blue: 0.90))
                        statCard(title: "ACCURACY", value: "\(me.accuracyPercent)%", accent: Color(red: 0.08, green: 0.62, blue: 0.14))
                        statCard(title: "STREAK", value: "\(me.bestStreak)", accent: Color(red: 0.90, green: 0.46, blue: 0.04))
                    }
                }

                // Ranked leaderboard (strictly only joined players!)
                VStack(alignment: .leading, spacing: 10) {
                    Text("FINAL STANDINGS")
                        .font(.system(size: 11, weight: .black, design: .rounded))
                        .tracking(1.6)
                        .foregroundStyle(Color(red: 0.06, green: 0.30, blue: 0.58))

                    ForEach(Array(rankedPlayers.enumerated()), id: \.element.playerId) { idx, player in
                        let isMe = (player.playerId == viewModel.localPlayerId)
                        HStack(spacing: 12) {
                            Text("#\(idx + 1)")
                                .font(.system(size: 16, weight: .black, design: .monospaced))
                                .foregroundStyle(idx == 0 ? Color(red: 0.84, green: 0.54, blue: 0.0) : Color(red: 0.08, green: 0.30, blue: 0.56))
                                .frame(width: 30, alignment: .leading)

                            Image(uiImage: CharacterPortraitCache.portrait(for: player.character))
                                .resizable()
                                .scaledToFit()
                                .frame(width: 34, height: 34)
                                .padding(2)
                                .background(Color.white, in: Circle())

                            VStack(alignment: .leading, spacing: 1) {
                                Text(isMe ? "\(player.displayName) (You)" : player.displayName)
                                    .font(.system(size: 15, weight: .black, design: .rounded))
                                    .foregroundStyle(Color(red: 0.06, green: 0.22, blue: 0.44))
                                    .lineLimit(1)
                                Text("\(player.accuracyPercent)% accuracy • \(player.wrongCount) missed")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundStyle(Color(red: 0.12, green: 0.36, blue: 0.60))
                            }

                            Spacer(minLength: 4)

                            Text("\(player.score)")
                                .font(.system(size: 22, weight: .black, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(Color(red: 0.10, green: 0.48, blue: 0.92), in: Capsule())
                        }
                        .padding(10)
                        .background(Color.white.opacity(isMe ? 0.88 : 0.68), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(isMe ? ArcadeTheme.gold : Color.white, lineWidth: isMe ? 2 : 1.2)
                        )
                    }
                }
                .padding(14)
                .background(Color.white.opacity(0.32), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.8), lineWidth: 1.5))

                VStack(spacing: 10) {
                    if viewModel.canRestart {
                        Button {
                            ArcadeFeedback.shared.playButtonTap()
                            onPlayAgain()
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.clockwise")
                                Text("Play Again (60s)")
                            }
                            .font(.system(size: 17, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(
                                LinearGradient(
                                    colors: [Color(red: 0.24, green: 0.84, blue: 0.22), Color(red: 0.08, green: 0.58, blue: 0.10)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                            )
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.85), lineWidth: 1.5))
                        }
                        .accessibilityIdentifier("mathletics.playAgainButton")
                    }

                    Button {
                        ArcadeFeedback.shared.playButtonTap()
                        onExit()
                    } label: {
                        Text(viewModel.mode == .solo ? "Back to Home" : "Back to Room")
                            .font(.system(size: 15, weight: .black, design: .rounded))
                            .foregroundStyle(Color(red: 0.06, green: 0.28, blue: 0.56))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.white.opacity(0.82), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .accessibilityIdentifier("mathletics.backButton")
                }
            }
            .padding(18)
        }
    }

    private func statCard(title: String, value: String, accent: Color) -> some View {
        VStack(spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .black, design: .rounded))
                .tracking(1.1)
                .foregroundStyle(Color(red: 0.10, green: 0.30, blue: 0.54))
            Text(value)
                .font(.system(size: 22, weight: .black, design: .monospaced))
                .foregroundStyle(accent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.82), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white, lineWidth: 1.4))
    }
}
