import SwiftUI

/// Refined arcade countdown medallion shared across all 15 minigames (`3, 2, 1, GO!`).
/// Always `allowsHitTesting(false)` so top exit controls remain responsive during lead-in.
public struct GameCountdownOverlay: View {
    public let title: String
    public let subtitle: String
    public let accentColor: Color
    /// `3`, `2`, `1` during the 3-second lead-in; `0` briefly for the `"GO!"` flash.
    public let countdownNumber: Int
    public let isLightBackdrop: Bool

    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    public init(
        title: String,
        subtitle: String,
        accentColor: Color,
        countdownNumber: Int,
        isLightBackdrop: Bool = false
    ) {
        self.title = title
        self.subtitle = subtitle
        self.accentColor = accentColor
        self.countdownNumber = countdownNumber
        self.isLightBackdrop = isLightBackdrop
    }

    private var badgeText: String {
        countdownNumber > 0 ? "\(countdownNumber)" : "GO!"
    }

    private var badgeColors: (top: Color, bottom: Color, lip: Color) {
        switch countdownNumber {
        case 3:
            return (Color(hex: 0xFFD95A), Color(hex: 0xF59F16), Color(hex: 0xAE6400))
        case 2:
            return (Color(hex: 0xFF9F43), Color(hex: 0xEE5223), Color(hex: 0xA82E0C))
        case 1:
            return (Color(hex: 0xFF6B6B), Color(hex: 0xD62839), Color(hex: 0x8F111E))
        default:
            return (Color(hex: 0x56E88D), Color(hex: 0x17B257), Color(hex: 0x0B7034))
        }
    }

    private var ringTrim: CGFloat {
        switch countdownNumber {
        case 3: return 0.33
        case 2: return 0.66
        case 1: return 0.92
        default: return 1.0
        }
    }

    public var body: some View {
        let colors = badgeColors

        VStack(spacing: 14) {
            Text(title)
                .font(.system(size: 16, weight: .black, design: isLightBackdrop ? .serif : .rounded))
                .foregroundStyle(isLightBackdrop ? ArcadeTheme.paperInk : ArcadeTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            ZStack {
                // Concentric progress dial ring
                Circle()
                    .stroke(
                        (isLightBackdrop ? Color.black : Color.white).opacity(0.10),
                        lineWidth: 5
                    )
                    .frame(width: 112, height: 112)

                Circle()
                    .trim(from: 0, to: ringTrim)
                    .stroke(
                        colors.top,
                        style: StrokeStyle(lineWidth: 5, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: 112, height: 112)

                // Physical 3D medallion cap
                Circle()
                    .fill(colors.lip)
                    .frame(width: 92, height: 92)
                    .offset(y: 4)

                Circle()
                    .fill(
                        LinearGradient(
                            colors: [colors.top, colors.bottom],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 92, height: 92)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.white.opacity(0.65), lineWidth: 2)
                    )

                Text(badgeText)
                    .font(.system(size: countdownNumber > 0 ? 48 : 32, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(color: Color.black.opacity(0.32), radius: 2, y: 2)
                    .id(badgeText)
                    .transition(isUITestQuiesce ? .identity : .scale(scale: 0.55).combined(with: .opacity))
            }
            .animation(isUITestQuiesce ? nil : .spring(response: 0.26, dampingFraction: 0.62), value: countdownNumber)

            Text(subtitle)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(isLightBackdrop ? ArcadeTheme.paperMuted : ArcadeTheme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .frame(maxWidth: 280)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(isLightBackdrop ? ArcadeTheme.paper.opacity(0.97) : ArcadeTheme.surfaceRaised.opacity(0.96))
                .shadow(color: Color.black.opacity(0.36), radius: 24, y: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(
                    isLightBackdrop ? ArcadeTheme.paperShadow : accentColor.opacity(0.55),
                    lineWidth: 1.5
                )
        )
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("game.countdownOverlay")
    }
}
