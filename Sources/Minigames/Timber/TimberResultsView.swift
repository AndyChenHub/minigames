import SwiftUI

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

    public var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 8) {
                    Text(viewModel.mode == .soloSprint ? "TIMBER! BLITZ COMPLETE" : "RACE RESULTS")
                        .font(.system(size: 13, weight: .black, design: .rounded))
                        .tracking(2)
                        .foregroundStyle(ArcadeTheme.mint)

                    if let winner = viewModel.standings.first {
                        Text(
                            viewModel.mode == .soloSprint
                                ? "🪓 \(viewModel.engine.chops) CHOPS"
                                : "🏆 \(winner.displayName) WINS!"
                        )
                        .font(.system(size: 32, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    }
                }
                .padding(.top, 18)

                // Standings cards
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
                                            .background(ArcadeTheme.mint, in: Capsule())
                                    }
                                }
                                HStack(spacing: 8) {
                                    Label("\(stat.chops) chops", systemImage: "hammer.fill")
                                    if stat.bestStreak >= 3 {
                                        Label("\(stat.bestStreak)x", systemImage: "flame.fill")
                                    }
                                    if stat.penalties > 0 {
                                        Label("\(stat.penalties) bonks", systemImage: "exclamationmark.triangle.fill")
                                    }
                                }
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .foregroundStyle(.white.opacity(0.74))
                            }

                            Spacer()

                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(stat.score)")
                                    .font(.system(size: 20, weight: .black, design: .monospaced))
                                    .foregroundStyle(ArcadeTheme.gold)
                                if let ms = stat.finishedElapsedMs {
                                    Text(String(format: "%.2fs", Double(ms) / 1000.0))
                                        .font(.system(size: 11, weight: .black, design: .monospaced))
                                        .foregroundStyle(ArcadeTheme.mint)
                                }
                            }
                        }
                        .padding(14)
                        .background(
                            index == 0 ? ArcadeTheme.mint.opacity(0.16) : Color.white.opacity(0.07),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(
                                    index == 0 ? ArcadeTheme.mint.opacity(0.65) : Color.white.opacity(0.10),
                                    lineWidth: 1.5
                                )
                        )
                    }
                }
                .padding(.horizontal, 18)

                if viewModel.mode == .soloSprint {
                    HStack(spacing: 12) {
                        statTile(title: "BEST CHOPS", value: "\(viewModel.soloBestChops)")
                        statTile(title: "HIGH SCORE", value: "\(viewModel.soloHighScore)")
                        statTile(title: "SPEED", value: String(format: "%.1f/s", viewModel.chopsPerSecond))
                    }
                    .padding(.horizontal, 18)
                }

                VStack(spacing: 12) {
                    if viewModel.mode == .soloSprint || viewModel.isHost {
                        Button(action: onPlayAgain) {
                            Label(
                                viewModel.mode == .soloSprint ? "Chop Again" : "Rematch Everyone",
                                systemImage: "arrow.counterclockwise"
                            )
                            .font(.system(size: 18, weight: .black, design: .rounded))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(
                                LinearGradient(
                                    colors: [ArcadeTheme.mint, Color(red: 0.14, green: 0.68, blue: 0.42)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                            )
                        }
                    } else {
                        Text("Waiting for host to start a rematch...")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.72))
                    }

                    Button(action: onExit) {
                        Text("Back to Hub")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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

    private func statTile(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .black, design: .rounded))
                .foregroundStyle(.white.opacity(0.6))
            Text(value)
                .font(.system(size: 17, weight: .black, design: .monospaced))
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
