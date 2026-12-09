import SwiftUI

/// Single ranked finalist displayed on the shared post-match `StagePodiumHeader`.
public struct StagePodiumEntry: Identifiable, Equatable, Sendable {
    public let id: String
    public let displayName: String
    public let character: PlayableCharacter
    public let primaryValue: String
    public let secondaryValue: String?
    public let rank: Int
    public let isLocal: Bool

    public init(
        id: String,
        displayName: String,
        character: PlayableCharacter,
        primaryValue: String,
        secondaryValue: String? = nil,
        rank: Int,
        isLocal: Bool = false
    ) {
        self.id = id
        self.displayName = displayName
        self.character = character
        self.primaryValue = primaryValue
        self.secondaryValue = secondaryValue
        self.rank = rank
        self.isLocal = isLocal
    }
}

/// Shared staggered 2nd / 1st / 3rd results podium with circular fighter portraits,
/// soft non-ray radial champion halo, and subtle confetti flecks gated on Reduce Motion and `-UITEST_QUIESCE`.
public struct StagePodiumHeader: View {
    private let entries: [StagePodiumEntry]
    private let accentColor: Color
    private let isLightTheme: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .caption) private var nameFontSize: CGFloat = 12.5
    @ScaledMetric(relativeTo: .subheadline) private var valueFontSize: CGFloat = 15
    @State private var revealed = false
    @State private var confettiFinished = false
    @State private var appearedAtSeconds: Double = MonotonicClock.nowSeconds()

    public init(entries: [StagePodiumEntry], accentColor: Color, isLightTheme: Bool = false) {
        self.entries = entries
        self.accentColor = accentColor
        self.isLightTheme = isLightTheme
    }

    private var isMotionPaused: Bool {
        ArcadeTheme.isUITestQuiesce || reduceMotion
    }

    private var orderedSlots: [StagePodiumEntry] {
        let top = Array(entries.sorted { $0.rank < $1.rank }.prefix(3))
        switch top.count {
        case 3:
            return [top[1], top[0], top[2]]
        case 2:
            return [top[1], top[0]]
        default:
            return top
        }
    }

    private var accessibilitySummary: String {
        let top = Array(entries.sorted { $0.rank < $1.rank }.prefix(3))
        guard !top.isEmpty else { return "Match podium" }
        let parts = top.map { entry -> String in
            let safe = cleanedName(entry.displayName)
            let localSuffix = entry.isLocal ? " (you)" : ""
            let ordinal: String
            switch entry.rank {
            case 1: ordinal = "First place"
            case 2: ordinal = "Second place"
            case 3: ordinal = "Third place"
            default: ordinal = "Rank \(entry.rank)"
            }
            if let secondary = entry.secondaryValue, !secondary.isEmpty {
                return "\(ordinal): \(safe)\(localSuffix), \(entry.primaryValue), \(secondary)"
            }
            return "\(ordinal): \(safe)\(localSuffix), \(entry.primaryValue)"
        }
        return "Podium. " + parts.joined(separator: ". ")
    }

    public var body: some View {
        let slots = orderedSlots
        if slots.isEmpty {
            EmptyView()
        } else {
            ZStack(alignment: .top) {
                // Soft ambient radial halo anchoring the champion slot (zero starburst wedges)
                RadialGradient(
                    colors: [
                        (isLightTheme ? ArcadeTheme.stampRed : accentColor).opacity(isLightTheme ? 0.14 : 0.28),
                        (isLightTheme ? ArcadeTheme.paperShadow : accentColor).opacity(0.06),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.5, y: 0.28),
                    startRadius: 10,
                    endRadius: 148
                )
                .allowsHitTesting(false)

                if !isMotionPaused && !confettiFinished {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: scenePhase != .active || confettiFinished)) { _ in
                        let elapsed = max(0.0, MonotonicClock.nowSeconds() - appearedAtSeconds)
                        confettiCanvas(elapsed: elapsed)
                    }
                    .allowsHitTesting(false)
                }

                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(slots) { entry in
                        podiumColumn(for: entry)
                            .frame(maxWidth: slots.count == 1 ? 156 : .infinity)
                    }
                }
                .padding(.top, 10)
                .padding(.horizontal, 4)
            }
            .frame(maxWidth: 460)
            .clipped()
            .task {
                appearedAtSeconds = MonotonicClock.nowSeconds()
                if isMotionPaused {
                    revealed = true
                    confettiFinished = true
                    return
                }
                await Task.yield()
                guard !Task.isCancelled else { return }
                revealed = true
                try? await Task.sleep(nanoseconds: 3_300_000_000)
                guard !Task.isCancelled else { return }
                confettiFinished = true
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilitySummary)
        }
    }

    private func podiumColumn(for entry: StagePodiumEntry) -> some View {
        let isFirst = (entry.rank == 1)
        let ringColor = medalColor(for: entry.rank)
        let avatarSize: CGFloat = isFirst ? 60 : (entry.rank == 2 ? 48 : 44)
        let plinthHeight: CGFloat = isFirst ? 82 : (entry.rank == 2 ? 62 : 48)
        let delay: Double = isFirst ? 0.16 : (entry.rank == 2 ? 0.09 : 0.02)
        let isShown = isMotionPaused || revealed

        return VStack(spacing: 6) {
            ZStack(alignment: .top) {
                if isFirst {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(isLightTheme ? ArcadeTheme.stampRed : ArcadeTheme.gold)
                        .offset(y: -15)
                }

                Image(uiImage: CharacterPortraitCache.portrait(for: entry.character))
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: avatarSize - 10, height: avatarSize - 10)
                    .frame(width: avatarSize, height: avatarSize)
                    .background(
                        entry.character.primaryColor.opacity(isLightTheme ? 0.16 : 0.28),
                        in: Circle()
                    )
                    .overlay(Circle().stroke(ringColor, lineWidth: isFirst ? 2.6 : 1.8))
                    .shadow(color: Color.black.opacity(isLightTheme ? 0.14 : 0.36), radius: isFirst ? 10 : 6, y: 4)
            }
            .padding(.top, 14)

            Text(cleanedName(entry.displayName))
                .font(.system(size: min(nameFontSize, 15), weight: isFirst ? .bold : .semibold))
                .foregroundStyle(isLightTheme ? ArcadeTheme.paperInk : ArcadeTheme.stageWhite)
                .lineLimit(1)
                .minimumScaleFactor(0.82)

            VStack(spacing: 2) {
                Text("#\(entry.rank)")
                    .font(.system(size: 11, weight: .black))
                    .monospacedDigit()
                    .foregroundStyle(isFirst ? ringColor : (isLightTheme ? ArcadeTheme.paperMuted : ArcadeTheme.textSecondary))

                Text(entry.primaryValue)
                    .font(.system(size: min(valueFontSize, 18), weight: .black))
                    .fontWidth(.condensed)
                    .monospacedDigit()
                    .foregroundStyle(isLightTheme ? ArcadeTheme.paperInk : ArcadeTheme.stageWhite)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .contentTransition(isMotionPaused ? .identity : .numericText())

                if let secondary = entry.secondaryValue, !secondary.isEmpty {
                    Text(secondary)
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(isLightTheme ? ArcadeTheme.paperMuted : ArcadeTheme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .frame(height: plinthHeight)
            .background(plinthFill(isFirst: isFirst, isLocal: entry.isLocal))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isFirst ? ringColor.opacity(0.62) : (isLightTheme ? ArcadeTheme.paperShadow : Color.white.opacity(0.14)),
                        lineWidth: isFirst ? 1.3 : 1.0
                    )
            )
            .shadow(color: Color.black.opacity(isLightTheme ? 0.10 : 0.30), radius: 10, y: 5)
        }
        .offset(y: isShown ? 0 : 18)
        .opacity(isShown ? 1.0 : 0.0)
        .animation(
            isMotionPaused ? nil : .spring(response: 0.42, dampingFraction: 0.78).delay(delay),
            value: revealed
        )
    }

    private func plinthFill(isFirst: Bool, isLocal: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        if isLightTheme {
            return shape.fill(isFirst ? Color(hex: 0xFAF6EC) : Color.white.opacity(0.84))
        }
        if isFirst {
            return shape.fill(ArcadeTheme.surfaceElevated)
        }
        return shape.fill(isLocal ? ArcadeTheme.surfaceRaised.opacity(0.98) : ArcadeTheme.ink.opacity(0.92))
    }

    private func medalColor(for rank: Int) -> Color {
        switch rank {
        case 1: return isLightTheme ? ArcadeTheme.stampRed : ArcadeTheme.gold
        case 2: return isLightTheme ? Color(hex: 0x475569) : Color(hex: 0xCBD5E1)
        default: return isLightTheme ? Color(hex: 0x92400E) : Color(hex: 0xE2955A)
        }
    }

    private func cleanedName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Player" : trimmed
    }

    private func confettiCanvas(elapsed: Double) -> some View {
        let duration = 3.2
        return Canvas { context, size in
            guard elapsed < duration else { return }
            let progress = elapsed / duration
            let globalAlpha = progress < 0.70 ? 0.55 : max(0.0, 0.55 * (1.0 - (progress - 0.70) / 0.30))
            let palette: [Color] = isLightTheme
                ? [ArcadeTheme.stampRed, Color(hex: 0x92400E), Color(hex: 0x1D4ED8), Color(hex: 0x155E75)]
                : [ArcadeTheme.gold, accentColor, ArcadeTheme.stageWhite, ArcadeTheme.mint]

            var state: UInt64 = 0x243F_6A88_85A3_08D3
            for i in 0..<18 {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                let baseX = CGFloat((state >> 33) & 0xFFFF) / 65535.0
                let speed = 0.52 + Double((state >> 17) & 0xFF) / 255.0 * 0.55
                let swayPhase = Double(i) * 0.9
                let radius = CGFloat(2.0 + Double((state >> 12) & 0x7) * 0.35)

                let x = baseX * size.width + CGFloat(sin(elapsed * 2.4 + swayPhase) * 9.0)
                let y = CGFloat((progress * speed) * 1.18 - 0.08) * size.height
                guard y >= -radius && y <= size.height + radius else { continue }
                let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                context.fill(
                    Path(ellipseIn: rect),
                    with: .color(palette[i % palette.count].opacity(globalAlpha))
                )
            }
        }
    }
}
