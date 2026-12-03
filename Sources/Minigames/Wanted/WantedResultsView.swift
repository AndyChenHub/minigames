import SwiftUI

public struct WantedResultsView: View {
    @ObservedObject var viewModel: WantedViewModel
    let onPlayAgain: () -> Void
    let onExit: () -> Void

    public init(
        viewModel: WantedViewModel,
        onPlayAgain: @escaping () -> Void,
        onExit: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.onPlayAgain = onPlayAgain
        self.onExit = onExit
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 8) {
                    Text(viewModel.mode == .soloArcade ? "ARCADE RUN COMPLETE" : "MATCH RESULTS")
                        .font(.system(size: 13, weight: .black, design: .rounded))
                        .tracking(2)
                        .foregroundStyle(Color(red: 1.0, green: 0.80, blue: 0.26))

                    if let champion = viewModel.standings.first {
                        Text(viewModel.mode == .soloArcade ? "LEVEL \(viewModel.currentLevel)" : "🏆 \(champion.displayName) WINS!")
                            .font(.system(size: 32, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.top, 18)

                // Standings / Stats Cards
                VStack(spacing: 10) {
                    ForEach(Array(viewModel.standings.enumerated()), id: \.element.id) { index, stat in
                        HStack(spacing: 12) {
                            Text(rankBadge(index))
                                .font(.system(size: 20, weight: .black, design: .rounded))
                                .frame(width: 36)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(stat.badgeEmoji)
                                    Text(stat.displayName)
                                        .font(.system(size: 17, weight: .black, design: .rounded))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    if stat.playerId == viewModel.localPlayerId {
                                        Text("YOU")
                                            .font(.system(size: 10, weight: .black, design: .rounded))
                                            .foregroundStyle(.black)
                                            .fixedSize(horizontal: true, vertical: false)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color(red: 1.0, green: 0.82, blue: 0.25), in: Capsule())
                                    }
                                }
                                HStack(spacing: 8) {
                                    Label("\(stat.roundsWon) finds", systemImage: "checkmark.circle.fill")
                                    if let fastest = stat.fastestFindMs {
                                        Label(String(format: "%.2fs", Double(fastest) / 1000.0), systemImage: "bolt.fill")
                                    }
                                    if stat.bestStreak >= 2 {
                                        Label("\(stat.bestStreak)x", systemImage: "flame.fill")
                                    }
                                }
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .foregroundStyle(.white.opacity(0.72))
                            }

                            Spacer()

                            Text("\(stat.score)")
                                .font(.system(size: 22, weight: .black, design: .monospaced))
                                .foregroundStyle(Color(red: 1.0, green: 0.84, blue: 0.28))
                        }
                        .padding(14)
                        .background(
                            index == 0
                                ? Color(red: 1.0, green: 0.78, blue: 0.22).opacity(0.18)
                                : Color.white.opacity(0.07),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(
                                    index == 0 ? Color(red: 1.0, green: 0.80, blue: 0.24).opacity(0.7) : Color.white.opacity(0.10),
                                    lineWidth: 1.5
                                )
                        )
                    }
                }
                .padding(.horizontal, 18)

                // Personal Bests box in Solo mode
                if viewModel.mode == .soloArcade {
                    HStack(spacing: 12) {
                        recordTile(title: "HIGH SCORE", value: "\(viewModel.soloHighScore)")
                        recordTile(title: "BEST LEVEL", value: "LV.\(viewModel.soloBestLevel)")
                        if let fast = viewModel.soloFastestFindMs {
                            recordTile(title: "FASTEST FIND", value: String(format: "%.2fs", Double(fast) / 1000.0))
                        }
                    }
                    .padding(.horizontal, 18)
                }

                // Action Buttons
                VStack(spacing: 12) {
                    if viewModel.mode == .soloArcade || viewModel.isHost {
                        Button(action: onPlayAgain) {
                            Label(
                                viewModel.mode == .soloArcade ? "Play Again" : "Rematch Everyone",
                                systemImage: "arrow.counterclockwise"
                            )
                            .font(.system(size: 18, weight: .black, design: .rounded))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(
                                LinearGradient(
                                    colors: [Color(red: 1.0, green: 0.85, blue: 0.26), Color(red: 1.0, green: 0.62, blue: 0.16)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                            )
                        }
                    } else {
                        Text("Waiting for host to start a rematch...")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.7))
                            .padding(.vertical, 8)
                    }

                    Button(action: onExit) {
                        Text("Back to Hub")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 32)
            }
        }
    }

    private func rankBadge(_ index: Int) -> String {
        switch index {
        case 0: return "🥇"
        case 1: return "🥈"
        case 2: return "🥉"
        default: return "#\(index + 1)"
        }
    }

    private func recordTile(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .black, design: .rounded))
                .foregroundStyle(.white.opacity(0.6))
            Text(value)
                .font(.system(size: 18, weight: .black, design: .monospaced))
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
