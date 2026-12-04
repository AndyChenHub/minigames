import SwiftUI
import UIKit

@MainActor
public enum CharacterPortraitCache {
    private static var images: [PlayableCharacter: UIImage] = [:]

    public static func portrait(for character: PlayableCharacter) -> UIImage {
        if let cached = images[character] {
            return cached
        }
        let rendered = CharacterSpriteRenderer.renderPortrait(for: character, size: 128)
        images[character] = rendered
        return rendered
    }
}

/// Compact 4-character selector strip for Mario, Luigi, Peach, and Yoshi.
/// Fits cleanly in both the Home Hub and Local Party Lobby without overlapping adjacent cards.
public struct CharacterPickerStrip: View {
    @Binding var selected: PlayableCharacter
    var title: String = "PLAY AS"

    public init(selected: Binding<PlayableCharacter>, title: String = "PLAY AS") {
        self._selected = selected
        self.title = title
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.system(size: 10, weight: .black, design: .rounded))
                    .tracking(1.5)
                    .foregroundStyle(.white.opacity(0.60))

                Spacer()

                Text(selected.displayName.uppercased())
                    .font(.system(size: 11, weight: .black, design: .rounded))
                    .foregroundStyle(selected.primaryColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(selected.primaryColor.opacity(0.18), in: Capsule())
            }

            HStack(spacing: 8) {
                ForEach(PlayableCharacter.allCases) { character in
                    let isSelected = (character == selected)
                    Button {
                        ArcadeFeedback.shared.playButtonTap()
                        selected = character
                    } label: {
                        VStack(spacing: 4) {
                            Image(uiImage: CharacterPortraitCache.portrait(for: character))
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .frame(width: 40, height: 40)
                                .padding(3)
                                .background(
                                    Circle()
                                        .fill(isSelected ? character.primaryColor.opacity(0.28) : Color.black.opacity(0.42))
                                )
                                .overlay(
                                    Circle()
                                        .stroke(isSelected ? character.primaryColor : Color.white.opacity(0.16), lineWidth: isSelected ? 2.5 : 1)
                                )

                            Text(character.displayName)
                                .font(.system(size: 11, weight: isSelected ? .black : .bold, design: .rounded))
                                .foregroundStyle(isSelected ? .white : .white.opacity(0.68))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(isSelected ? character.primaryColor.opacity(0.16) : Color.white.opacity(0.04))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(isSelected ? character.primaryColor.opacity(0.75) : Color.white.opacity(0.08), lineWidth: isSelected ? 1.5 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("character.\(character.rawValue)")
                }
            }
        }
        .padding(12)
        .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(ArcadeTheme.cardBorder, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("characterPicker.container")
    }
}
