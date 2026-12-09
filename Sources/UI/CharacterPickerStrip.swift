import SwiftUI
import UIKit

@MainActor
public enum CharacterPortraitCache {
    private static var images: [PlayableCharacter: UIImage] = [:]

    public static func portrait(for character: PlayableCharacter) -> UIImage {
        if let cached = images[character] {
            return cached
        }
        let rendered = CharacterSpriteRenderer.renderPortrait(for: character, size: 384)
        images[character] = rendered
        return rendered
    }

    /// Drops cached portraits so newly hot-updated or reverted OTA sprites take effect immediately.
    public static func invalidateAll() {
        images.removeAll()
    }
}

/// Tactile 4-character selector dock for Mario, Luigi, Peach, and Yoshi aligned with the
/// pure-white active stage grammar shared with `HomeView`.
public struct CharacterPickerStrip: View {
    @Binding var selected: PlayableCharacter
    var title: String = "Playing as"
    var isEmbedded: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var headerSize: CGFloat = 12
    @ScaledMetric(relativeTo: .caption2) private var chipLabelSize: CGFloat = 11.5

    public init(
        selected: Binding<PlayableCharacter>,
        title: String = "Playing as",
        isEmbedded: Bool = false
    ) {
        self._selected = selected
        self.title = title
        self.isEmbedded = isEmbedded
    }

    public var body: some View {
        let content = VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: min(headerSize, 15), weight: .semibold))
                    .foregroundStyle(ArcadeTheme.textSecondary)

                Text(selected.displayName)
                    .font(.system(size: min(headerSize, 15), weight: .bold))
                    .foregroundStyle(selected.darkSurfaceLabelColor)

                Spacer()
            }

            HStack(spacing: 7) {
                ForEach(PlayableCharacter.allCases) { character in
                    let isSelected = (character == selected)
                    Button {
                        ArcadeFeedback.shared.playButtonTap()
                        if ArcadeTheme.isUITestQuiesce || reduceMotion {
                            selected = character
                        } else {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.74)) {
                                selected = character
                            }
                        }
                    } label: {
                        VStack(spacing: 5) {
                            ZStack {
                                Circle()
                                    .fill(
                                        character.primaryColor.opacity(isSelected ? 0.24 : 0.22)
                                    )
                                    .frame(width: 40, height: 40)

                                Image(uiImage: CharacterPortraitCache.portrait(for: character))
                                    .resizable()
                                    .interpolation(.high)
                                    .scaledToFit()
                                    .frame(width: 32, height: 32)
                                    .opacity(isSelected ? 1.0 : 0.84)
                            }
                            .overlay(
                                Circle()
                                    .stroke(
                                        isSelected ? character.primaryColor : Color.white.opacity(0.18),
                                        lineWidth: isSelected ? 2.2 : 1.0
                                    )
                            )

                            Text(character.displayName)
                                .font(.system(size: min(chipLabelSize, 13.5), weight: isSelected ? .bold : .semibold))
                                .foregroundStyle(isSelected ? ArcadeTheme.stageInk : ArcadeTheme.stageWhite)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 68)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .fill(isSelected ? ArcadeTheme.stageWhite : Color.white.opacity(0.06))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(
                                    isSelected ? Color.white : Color.white.opacity(0.12),
                                    lineWidth: 1.0
                                )
                        )
                        .shadow(
                            color: isSelected ? Color.black.opacity(0.28) : .clear,
                            radius: 8,
                            y: 4
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play as \(character.displayName)")
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    .accessibilityIdentifier("character.\(character.rawValue)")
                }
            }
            .padding(4)
            .background(ArcadeTheme.surfaceWell.opacity(0.90), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }

        if isEmbedded {
            content
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("characterPicker.container")
        } else {
            content
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .consolePanel(cornerRadius: 20, fill: ArcadeTheme.surfaceRaised)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("characterPicker.container")
        }
    }
}
