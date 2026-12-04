import UIKit

/// Renders the 4 classic playable starter characters (Mario, Luigi, Peach, Yoshi)
/// as uniform 256x256 sprites for Wanted! starter decks and Face Studio.
public enum BuiltinMascotRenderer {
    public struct Spec: Sendable {
        public let id: String
        public let name: String
        public let character: PlayableCharacter
    }

    public static let specs: [Spec] = PlayableCharacter.allCases.map { char in
        Spec(id: "builtin-\(char.rawValue)", name: char.displayName, character: char)
    }

    public static func render(spec: Spec, size: CGFloat = 256) -> UIImage {
        CharacterSpriteRenderer.renderPortrait(for: spec.character, size: size)
    }
}
