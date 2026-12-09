import SwiftUI
import UIKit

@MainActor
public enum CharacterPortraitCache {
    private static var images: [PlayableCharacter: UIImage] = [:]

    public static func portrait(for character: PlayableCharacter) -> UIImage {
        if let cached = images[character] {
            return cached
        }
        let rendered = CharacterSpriteRenderer.renderPortrait(for: character, size: 256)
        images[character] = rendered
        return rendered
    }

    /// Drops cached portraits so newly hot-updated or reverted OTA sprites take effect immediately.
    public static func invalidateAll() {
        images.removeAll()
    }
}

/// Sleek tactile 4-character selector dock for Mario, Luigi, Peach, and Yoshi.
/// Supports standalone display on Home and borderless embedded display inside Lobby.
public struct CharacterPickerStrip: View {
    @Binding var selected: PlayableCharacter
    var title: String = "Playing as"
    var isEmbedded: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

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
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(ArcadeTheme.textSecondary)

                Text(selected.displayName)
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(selected.primaryColor)

                Spacer()
            }

            HStack(spacing: 8) {
                ForEach(PlayableCharacter.allCases) { character in
                    let isSelected = (character == selected)
                    Button {
                        ArcadeFeedback.shared.playButtonTap()
                        if isUITestQuiesce || reduceMotion {
                            selected = character
                        } else {
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) {
                                selected = character
                            }
                        }
                    } label: {
                        VStack(spacing: 5) {
                            ZStack {
                                Circle()
                                    .fill(
                                        isSelected
                                            ? character.primaryColor.opacity(0.28)
                                            : ArcadeTheme.surfaceWell
                                    )
                                    .frame(width: 44, height: 44)

                                Image(uiImage: CharacterPortraitCache.portrait(for: character))
                                    .resizable()
                                    .interpolation(.high)
                                    .scaledToFit()
                                    .frame(width: 36, height: 36)
                                    .saturation(isSelected ? 1.08 : 0.78)
                                    .opacity(isSelected ? 1.0 : 0.80)
                            }
                            .overlay(
                                Circle()
                                    .stroke(
                                        isSelected ? character.primaryColor : Color.white.opacity(0.10),
                                        lineWidth: isSelected ? 2.4 : 1.0
                                    )
                            )
                            .shadow(
                                color: isSelected ? character.primaryColor.opacity(0.38) : .clear,
                                radius: 6,
                                y: 2
                            )
                            .scaleEffect(isSelected ? 1.04 : 0.96)

                            Text(character.displayName)
                                .font(.system(size: 11, weight: isSelected ? .heavy : .semibold, design: .rounded))
                                .foregroundStyle(isSelected ? ArcadeTheme.textPrimary : ArcadeTheme.textTertiary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)

                            Capsule()
                                .fill(isSelected ? character.primaryColor : Color.clear)
                                .frame(width: 16, height: 3)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 7)
                        .padding(.bottom, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(isSelected ? character.primaryColor.opacity(0.12) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play as \(character.displayName)\(isSelected ? ", selected" : "")")
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    .accessibilityIdentifier("character.\(character.rawValue)")
                }
            }
            .padding(4)
            .background(ArcadeTheme.surfaceWell.opacity(0.85), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        }

        if isEmbedded {
            content
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("characterPicker.container")
        } else {
            content
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .consolePanel(cornerRadius: 21, fill: ArcadeTheme.surfaceRaised)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("characterPicker.container")
        }
    }
}
