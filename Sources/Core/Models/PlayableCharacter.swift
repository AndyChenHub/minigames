import SwiftUI

/// Playable Party characters selectable on Home & Lobby and rendered across all minigames.
public enum PlayableCharacter: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case mario
    case luigi
    case peach
    case yoshi

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .mario: return "Mario"
        case .luigi: return "Luigi"
        case .peach: return "Peach"
        case .yoshi: return "Yoshi"
        }
    }

    public var badgeLetter: String {
        switch self {
        case .mario: return "M"
        case .luigi: return "L"
        case .peach: return "P"
        case .yoshi: return "Y"
        }
    }

    public var primaryHex: UInt32 {
        switch self {
        case .mario: return 0xE62429
        case .luigi: return 0x1FB84D
        case .peach: return 0xFF79B8
        case .yoshi: return 0x4CD938
        }
    }

    /// WCAG AA-safe tint for small character-name text placed on dark matte surfaces (`#0F1013` / `#1B1D22`).
    public var darkSurfaceLabelHex: UInt32 {
        switch self {
        case .mario: return 0xFF5A5E
        case .luigi, .peach, .yoshi: return primaryHex
        }
    }

    public var accentHex: UInt32 {
        switch self {
        case .mario: return 0x1D58C8
        case .luigi: return 0x173F9C
        case .peach: return 0xFFD23F
        case .yoshi: return 0xFF5A2A
        }
    }

    public var primaryColor: Color {
        Color(hex: primaryHex)
    }

    public var darkSurfaceLabelColor: Color {
        Color(hex: darkSurfaceLabelHex)
    }

    public var accentColor: Color {
        Color(hex: accentHex)
    }

    /// Returns the other 3 characters in deterministic order.
    public var otherCharacters: [PlayableCharacter] {
        Self.allCases.filter { $0 != self }
    }
}
