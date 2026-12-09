import SwiftUI

/// Refined chronograph countdown medallion shared across all minigames (`3, 2, 1, GO!`).
/// Renders as a deep saturated stage dial on dark arenas and a dry-ink archival vermilion seal
/// on Brain Age paper backdrops (`isLightBackdrop == true`). Always `allowsHitTesting(false)`
/// so exit controls stay responsive during lead-in, and honors `-UITEST_QUIESCE` and Reduce Motion.
public struct GameCountdownOverlay: View {
    public let title: String
    public let subtitle: String
    public let accentColor: Color
    /// `3`, `2`, `1` during the 3-second lead-in; `0` briefly for the `"GO!"` flash.
    public let countdownNumber: Int
    public let isLightBackdrop: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .headline) private var titleSize: CGFloat = 17
    @ScaledMetric(relativeTo: .footnote) private var subtitleSize: CGFloat = 13
    @State private var pulseRingScale: CGFloat = 0.90
    @State private var pulseRingOpacity: Double = 0.0
    @State private var sweptRingTrim: CGFloat = 0.33
    @State private var goBloomScale: CGFloat = 1.0
    @State private var goBloomOpacity: Double = 1.0

    private var isMotionPaused: Bool {
        ArcadeTheme.isUITestQuiesce || reduceMotion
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
        let initialTrim: CGFloat
        switch countdownNumber {
        case 3: initialTrim = 0.33
        case 2: initialTrim = 0.66
        case 1: initialTrim = 0.96
        default: initialTrim = 1.0
        }
        self._sweptRingTrim = State(initialValue: initialTrim)
    }

    private var badgeText: String {
        countdownNumber > 0 ? "\(countdownNumber)" : "GO!"
    }

    private var badgeColors: (top: Color, bottom: Color, ring: Color, glow: Color) {
        switch countdownNumber {
        case 3:
            return (Color(hex: 0xC97306), Color(hex: 0x9A4A06), Color(hex: 0xFCD34D), Color(hex: 0xD97706))
        case 2:
            return (Color(hex: 0xD94E08), Color(hex: 0xA22B08), Color(hex: 0xFDBA74), Color(hex: 0xEA580C))
        case 1:
            return (Color(hex: 0xDC2626), Color(hex: 0x991B1B), Color(hex: 0xFCA5A5), Color(hex: 0xEF4444))
        default:
            return (Color(hex: 0x15803D), Color(hex: 0x166534), Color(hex: 0x86EFAC), Color(hex: 0x2ED47A))
        }
    }

    private var lightSealInk: Color {
        countdownNumber > 0 ? ArcadeTheme.stampRed : Color(hex: 0x166534)
    }

    private var beatTrimRange: (start: CGFloat, end: CGFloat) {
        switch countdownNumber {
        case 3: return (0.04, 0.34)
        case 2: return (0.34, 0.67)
        case 1: return (0.67, 1.0)
        default: return (1.0, 1.0)
        }
    }

    private var staticRingTrim: CGFloat {
        switch countdownNumber {
        case 3: return 0.33
        case 2: return 0.66
        case 1: return 0.92
        default: return 1.0
        }
    }

    public var body: some View {
        let colors = badgeColors
        let activeTrim = isMotionPaused ? staticRingTrim : sweptRingTrim

        VStack(spacing: 14) {
            Text(title)
                .font(
                    isLightBackdrop
                        ? .system(size: min(titleSize, 21), weight: .bold, design: .serif)
                        : .system(size: min(titleSize, 22), weight: .black)
                )
                .fontWidth(isLightBackdrop ? .standard : .condensed)
                .foregroundStyle(isLightBackdrop ? ArcadeTheme.paperInk : ArcadeTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)

            ZStack {
                if !isMotionPaused {
                    Circle()
                        .stroke(
                            (isLightBackdrop ? lightSealInk : colors.ring).opacity(pulseRingOpacity),
                            lineWidth: isLightBackdrop ? 2.4 : 3.0
                        )
                        .frame(width: 112, height: 112)
                        .scaleEffect(pulseRingScale)
                }

                if !isLightBackdrop {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [colors.glow.opacity(0.32), .clear],
                                center: .center,
                                startRadius: 20,
                                endRadius: 68
                            )
                        )
                        .frame(width: 136, height: 136)
                }

                // 12 radial chronograph hairline ticks framing the dial perimeter
                chronographTicks(
                    color: (isLightBackdrop ? lightSealInk : Color.white).opacity(isLightBackdrop ? 0.30 : 0.24)
                )
                .frame(width: 126, height: 126)

                // Concentric progress dial track
                Circle()
                    .stroke(
                        (isLightBackdrop ? lightSealInk : Color.white).opacity(isLightBackdrop ? 0.14 : 0.11),
                        lineWidth: isLightBackdrop ? 4.0 : 5.0
                    )
                    .frame(width: 110, height: 110)

                if isLightBackdrop {
                    Circle()
                        .trim(from: 0, to: activeTrim)
                        .stroke(
                            lightSealInk,
                            style: StrokeStyle(lineWidth: 4.5, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .frame(width: 110, height: 110)

                    dryInkSealMedallion
                } else {
                    Circle()
                        .trim(from: 0, to: activeTrim)
                        .stroke(
                            AngularGradient(
                                colors: [colors.bottom, colors.ring, .white.opacity(0.95)],
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 5.5, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .frame(width: 110, height: 110)

                    darkStageMedallion(colors: colors)
                }

                Text(badgeText)
                    .font(
                        isLightBackdrop
                            ? .system(size: countdownNumber > 0 ? 46 : 29, weight: .black, design: .serif)
                            : .system(size: countdownNumber > 0 ? 48 : 31, weight: .black)
                    )
                    .fontWidth(isLightBackdrop ? .standard : .condensed)
                    .monospacedDigit()
                    .foregroundStyle(isLightBackdrop ? lightSealInk : .white)
                    .shadow(color: isLightBackdrop ? .clear : Color.black.opacity(0.45), radius: 3, y: 2)
                    .id(badgeText)
                    .transition(isMotionPaused ? .identity : .scale(scale: 0.56).combined(with: .opacity))
            }
            .scaleEffect(isMotionPaused ? 1.0 : goBloomScale)
            .opacity(isMotionPaused ? 1.0 : goBloomOpacity)
            .animation(isMotionPaused ? nil : .spring(response: 0.25, dampingFraction: 0.64), value: countdownNumber)
            .task(id: countdownNumber) {
                if !ArcadeTheme.isUITestQuiesce {
                    AccessibilityNotification.Announcement(badgeText).post()
                }
                guard !isMotionPaused else {
                    pulseRingScale = 1.0
                    pulseRingOpacity = 0.0
                    sweptRingTrim = staticRingTrim
                    goBloomScale = 1.0
                    goBloomOpacity = 1.0
                    return
                }

                let range = beatTrimRange
                var resetTx = Transaction()
                resetTx.disablesAnimations = true
                withTransaction(resetTx) {
                    pulseRingScale = 0.90
                    pulseRingOpacity = 0.72
                    sweptRingTrim = range.start
                    goBloomScale = 1.0
                    goBloomOpacity = 1.0
                }

                await Task.yield()
                guard !Task.isCancelled else { return }

                withAnimation(.easeOut(duration: 0.52)) {
                    pulseRingScale = 1.38
                    pulseRingOpacity = 0.0
                }
                if countdownNumber > 0 {
                    withAnimation(.linear(duration: 0.92)) {
                        sweptRingTrim = range.end
                    }
                } else {
                    sweptRingTrim = 1.0
                    withAnimation(.spring(response: 0.20, dampingFraction: 0.62)) {
                        goBloomScale = 1.08
                    }
                    try? await Task.sleep(nanoseconds: 240_000_000)
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeOut(duration: 0.18)) {
                        goBloomScale = 1.18
                        goBloomOpacity = 0.86
                    }
                }
            }

            Text(subtitle)
                .font(.system(size: min(subtitleSize, 16), weight: .semibold))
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

    private func darkStageMedallion(colors: (top: Color, bottom: Color, ring: Color, glow: Color)) -> some View {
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
                            colors: [Color.white.opacity(0.18), Color.white.opacity(0.0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 54, height: 16)
                    .offset(y: -29)
            )
            .overlay(
                Circle()
                    .strokeBorder(Color.white.opacity(0.60), lineWidth: 1.8)
            )
            .shadow(color: colors.glow.opacity(0.38), radius: 14, y: 6)
            .shadow(color: Color.black.opacity(0.28), radius: 8, y: 4)
    }

    /// Dry-ink archival hanko seal dial reserved for DS Brain Age paper backdrops.
    private var dryInkSealMedallion: some View {
        ZStack {
            Circle()
                .fill(Color(hex: 0xFAF6EC))
                .frame(width: 92, height: 92)
                .shadow(color: Color.black.opacity(0.10), radius: 8, y: 3)
            Circle()
                .stroke(lightSealInk, lineWidth: 3.0)
                .frame(width: 86, height: 86)
            Circle()
                .stroke(lightSealInk.opacity(0.45), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                .frame(width: 76, height: 76)
        }
    }

    private func chronographTicks(color: Color) -> some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let outerR = min(size.width, size.height) * 0.5
            var majorPath = Path()
            var minorPath = Path()
            for index in 0..<12 {
                let angle = (Double(index) / 12.0) * (.pi * 2.0) - (.pi * 0.5)
                let isCardinal = (index % 3 == 0)
                let innerR = outerR - (isCardinal ? 5.5 : 3.5)
                let cosA = CGFloat(cos(angle))
                let sinA = CGFloat(sin(angle))
                let p1 = CGPoint(x: center.x + cosA * innerR, y: center.y + sinA * innerR)
                let p2 = CGPoint(x: center.x + cosA * outerR, y: center.y + sinA * outerR)
                if isCardinal {
                    majorPath.move(to: p1)
                    majorPath.addLine(to: p2)
                } else {
                    minorPath.move(to: p1)
                    minorPath.addLine(to: p2)
                }
            }
            context.stroke(majorPath, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            context.stroke(minorPath, with: .color(color.opacity(0.65)), style: StrokeStyle(lineWidth: 1.0, lineCap: .round))
        }
    }
}
