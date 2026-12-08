import SwiftUI

/// Refined arcade countdown medallion shared across all 15 minigames (`3, 2, 1, GO!`).
/// Always `allowsHitTesting(false)` so top exit controls remain responsive during lead-in.
/// Uses soft ambient shadows (no hard offset lips) and respects `-UITEST_QUIESCE` and Reduce Motion.
public struct GameCountdownOverlay: View {
    public let title: String
    public let subtitle: String
    public let accentColor: Color
    /// `3`, `2`, `1` during the 3-second lead-in; `0` briefly for the `"GO!"` flash.
    public let countdownNumber: Int
    public let isLightBackdrop: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulseRingScale: CGFloat = 0.90
    @State private var pulseRingOpacity: Double = 0.0

    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    private var isMotionPaused: Bool {
        isUITestQuiesce || reduceMotion
    }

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

    // Rich deep-saturated gradients so crisp white numerals pass strong legibility on every beat
    private var badgeColors: (top: Color, bottom: Color, ring: Color, glow: Color) {
        switch countdownNumber {
        case 3:
            return (Color(hex: 0xE58E0B), Color(hex: 0xB45309), Color(hex: 0xFCD34D), Color(hex: 0xF59E0B))
        case 2:
            return (Color(hex: 0xEA580C), Color(hex: 0xB8320A), Color(hex: 0xFDBA74), Color(hex: 0xEA580C))
        case 1:
            return (Color(hex: 0xDC2626), Color(hex: 0x991B1B), Color(hex: 0xFCA5A5), Color(hex: 0xEF4444))
        default:
            return (Color(hex: 0x16A34A), Color(hex: 0x15803D), Color(hex: 0x86EFAC), Color(hex: 0x2ED47A))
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
                .font(
                    isLightBackdrop
                        ? .system(size: 16, weight: .bold, design: .serif)
                        : .system(size: 17, weight: .black)
                )
                .fontWidth(isLightBackdrop ? .standard : .condensed)
                .foregroundStyle(isLightBackdrop ? ArcadeTheme.paperInk : ArcadeTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            ZStack {
                // Expanding beat shockwave ring driven across runloop turn via `.task(id:)` (no @State coalescing)
                if !isMotionPaused {
                    Circle()
                        .stroke(colors.ring.opacity(pulseRingOpacity), lineWidth: 3.0)
                        .frame(width: 112, height: 112)
                        .scaleEffect(pulseRingScale)
                }

                // Soft ambient radial backlight behind medallion
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [colors.glow.opacity(isLightBackdrop ? 0.22 : 0.34), .clear],
                            center: .center,
                            startRadius: 20,
                            endRadius: 68
                        )
                    )
                    .frame(width: 136, height: 136)

                // Concentric progress dial track
                Circle()
                    .stroke(
                        (isLightBackdrop ? Color.black : Color.white).opacity(0.11),
                        lineWidth: 5
                    )
                    .frame(width: 112, height: 112)

                Circle()
                    .trim(from: 0, to: ringTrim)
                    .stroke(
                        AngularGradient(
                            colors: [colors.bottom, colors.ring, .white.opacity(0.95)],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 5.5, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: 112, height: 112)

                // Soft-elevated glossy medallion sphere (zero hard offset lip; subtle rim glint keeping numeral contrast high)
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [colors.top, colors.bottom],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 92, height: 92)
                    .overlay(
                        Ellipse()
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.22), Color.white.opacity(0.0)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 56, height: 18)
                            .offset(y: -29)
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(Color.white.opacity(0.62), lineWidth: 1.8)
                    )
                    .shadow(color: colors.glow.opacity(0.42), radius: 14, y: 6)
                    .shadow(color: Color.black.opacity(0.28), radius: 8, y: 4)

                Text(badgeText)
                    .font(.system(size: countdownNumber > 0 ? 48 : 31, weight: .black))
                    .fontWidth(.condensed)
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .shadow(color: Color.black.opacity(0.45), radius: 3, y: 2)
                    .id(badgeText)
                    .transition(isMotionPaused ? .identity : .scale(scale: 0.52).combined(with: .opacity))
            }
            .animation(isMotionPaused ? nil : .spring(response: 0.25, dampingFraction: 0.62), value: countdownNumber)
            .task(id: countdownNumber) {
                guard !isMotionPaused else {
                    pulseRingScale = 1.0
                    pulseRingOpacity = 0.0
                    return
                }
                // Commit reset frame without animation first, then yield one frame so SwiftUI animates 0.90 -> 1.38
                var resetTx = Transaction()
                resetTx.disablesAnimations = true
                withTransaction(resetTx) {
                    pulseRingScale = 0.90
                    pulseRingOpacity = 0.74
                }
                try? await Task.sleep(nanoseconds: 16_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.52)) {
                    pulseRingScale = 1.38
                    pulseRingOpacity = 0.0
                }
            }

            Text(subtitle)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isLightBackdrop ? ArcadeTheme.paperMuted : ArcadeTheme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
        .frame(maxWidth: 280)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(isLightBackdrop ? ArcadeTheme.paper.opacity(0.97) : ArcadeTheme.surfaceRaised.opacity(0.96))
                .shadow(color: Color.black.opacity(0.38), radius: 24, y: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(
                    isLightBackdrop ? ArcadeTheme.paperShadow : Color.white.opacity(0.18),
                    lineWidth: 1.2
                )
        )
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("game.countdownOverlay")
    }
}
