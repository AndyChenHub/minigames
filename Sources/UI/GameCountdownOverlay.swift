import SwiftUI

/// Vibrant Mario Party-style synchronized `3... 2... 1... GO!` countdown overlay
/// shared across all 15 minigames. Always `allowsHitTesting(false)` so exit controls stay active.
public struct GameCountdownOverlay: View {
    public let title: String
    public let subtitle: String
    public let accentColor: Color
    /// `3`, `2`, `1` during the 3-second lead-in; `0` briefly for the `"GO!"` flash.
    public let countdownNumber: Int
    public let isLightBackdrop: Bool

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

    private var badgeColors: [Color] {
        switch countdownNumber {
        case 3:
            return [Color(red: 1.0, green: 0.90, blue: 0.30), Color(red: 0.98, green: 0.56, blue: 0.10)]
        case 2:
            return [Color(red: 1.0, green: 0.68, blue: 0.24), Color(red: 0.94, green: 0.30, blue: 0.16)]
        case 1:
            return [Color(red: 1.0, green: 0.42, blue: 0.34), Color(red: 0.86, green: 0.14, blue: 0.22)]
        default:
            return [Color(red: 0.36, green: 0.96, blue: 0.46), Color(red: 0.08, green: 0.72, blue: 0.28)]
        }
    }

    public var body: some View {
        VStack(spacing: 10) {
            Text(title.uppercased())
                .font(.system(size: 13, weight: .black, design: .rounded))
                .tracking(2.0)
                .foregroundStyle(isLightBackdrop ? Color(red: 0.06, green: 0.38, blue: 0.82) : accentColor)

            ZStack {
                Circle()
                    .fill(
                        LinearGradient(colors: badgeColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    .frame(width: 96, height: 96)
                    .overlay(Circle().stroke(Color.white, lineWidth: 3.5))
                    .shadow(color: badgeColors[1].opacity(0.55), radius: 14, y: 4)

                Text(badgeText)
                    .font(.system(size: countdownNumber > 0 ? 54 : 36, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(color: Color.black.opacity(0.42), radius: 2, y: 2)
                    .id(badgeText)
                    .transition(.scale(scale: 0.45).combined(with: .opacity))
            }
            .animation(.spring(response: 0.28, dampingFraction: 0.56), value: countdownNumber)

            Text(subtitle)
                .font(.system(size: 14, weight: .black, design: .rounded))
                .foregroundStyle(isLightBackdrop ? Color(red: 0.08, green: 0.18, blue: 0.34) : .white.opacity(0.92))
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 22)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(isLightBackdrop ? AnyShapeStyle(Color.white.opacity(0.94)) : AnyShapeStyle(.ultraThinMaterial.opacity(0.94)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(accentColor.opacity(0.75), lineWidth: 2.2)
        )
        .shadow(color: Color.black.opacity(0.28), radius: 18, y: 6)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("game.countdownOverlay")
    }
}
