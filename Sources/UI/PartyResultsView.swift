import SwiftUI

/// Reusable Mario Party style podium & results screen for Hot Rope Jump, Snowball Summit, and Booksquirm.
public struct PartyResultsView: View {
    public let gameTitle: String
    public let metricLabel: String
    public let accentColor: Color
    public let standings: [PartyPlayerStanding]
    public let localPlayerId: String
    public let canRestart: Bool
    public let bestRecordText: String?
    public let onPlayAgain: () -> Void
    public let onExit: () -> Void

    public init(
        gameTitle: String,
        metricLabel: String,
        accentColor: Color,
        standings: [PartyPlayerStanding],
        localPlayerId: String,
        canRestart: Bool,
        bestRecordText: String? = nil,
        onPlayAgain: @escaping () -> Void,
        onExit: @escaping () -> Void
    ) {
        self.gameTitle = gameTitle
        self.metricLabel = metricLabel
        self.accentColor = accentColor
        self.standings = standings
        self.localPlayerId = localPlayerId
        self.canRestart = canRestart
        self.bestRecordText = bestRecordText
        self.onPlayAgain = onPlayAgain
        self.onExit = onExit
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 8) {
                    Text(gameTitle.uppercased())
                        .font(.system(size: 13, weight: .black, design: .rounded))
                        .tracking(2)
                        .foregroundStyle(accentColor)

                    if let champ = standings.first {
                        Image(uiImage: CharacterSpriteRenderer.renderPortrait(for: champ.character, size: 160))
                            .resizable()
                            .scaledToFit()
                            .frame(width: 84, height: 84)
                            .padding(6)
                            .background(champ.character.primaryColor.opacity(0.28), in: Circle())
                            .overlay(Circle().stroke(ArcadeTheme.gold, lineWidth: 3))

                        Text("🏆 \(champ.displayName) WINS!")
                            .font(.system(size: 28, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                    }

                    if let record = bestRecordText {
                        Text(record)
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(ArcadeTheme.gold)
                    }
                }
                .padding(.top, 18)

                VStack(spacing: 10) {
                    ForEach(Array(standings.enumerated()), id: \.element.id) { idx, player in
                        HStack(spacing: 12) {
                            Text(rankBadge(idx))
                                .font(.system(size: 20, weight: .black, design: .rounded))
                                .frame(width: 34)

                            Image(uiImage: CharacterSpriteRenderer.renderPortrait(for: player.character, size: 96))
                                .resizable()
                                .scaledToFit()
                                .frame(width: 42, height: 42)
                                .padding(3)
                                .background(player.character.primaryColor.opacity(0.25), in: Circle())

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(player.displayName)
                                        .font(.system(size: 16, weight: .black, design: .rounded))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    if player.playerId == localPlayerId {
                                        Text("YOU")
                                            .font(.system(size: 10, weight: .black, design: .rounded))
                                            .foregroundStyle(.black)
                                            .fixedSize(horizontal: true, vertical: false)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(ArcadeTheme.gold, in: Capsule())
                                    } else if player.isBot {
                                        Text("CPU")
                                            .font(.system(size: 9, weight: .black, design: .rounded))
                                            .foregroundStyle(.white.opacity(0.8))
                                            .fixedSize(horizontal: true, vertical: false)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(Color.white.opacity(0.14), in: Capsule())
                                    }
                                }
                                Text(player.isAlive ? "Survivor • \(String(format: "%.1fs", Double(player.survivedMs) / 1000.0))" : "Survived \(String(format: "%.1fs", Double(player.survivedMs) / 1000.0))")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.7))
                            }

                            Spacer()

                            VStack(alignment: .trailing, spacing: 1) {
                                Text("\(player.score)")
                                    .font(.system(size: 20, weight: .black, design: .monospaced))
                                    .foregroundStyle(ArcadeTheme.gold)
                                Text(metricLabel)
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                        }
                        .padding(12)
                        .background(
                            idx == 0 ? accentColor.opacity(0.20) : Color.white.opacity(0.07),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(idx == 0 ? accentColor.opacity(0.75) : Color.white.opacity(0.10), lineWidth: 1.5)
                        )
                    }
                }
                .padding(.horizontal, 18)

                VStack(spacing: 12) {
                    if canRestart {
                        Button(action: onPlayAgain) {
                            Label("Play Again", systemImage: "arrow.counterclockwise")
                                .font(.system(size: 18, weight: .black, design: .rounded))
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                                .background(
                                    LinearGradient(
                                        colors: [accentColor, ArcadeTheme.gold],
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
}
