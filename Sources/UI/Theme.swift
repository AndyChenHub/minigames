import SwiftUI

public enum ArcadeTheme {
    public static let bgTop = Color(red: 0.06, green: 0.07, blue: 0.13)
    public static let bgBottom = Color(red: 0.03, green: 0.03, blue: 0.07)
    public static let cardSurface = Color.white.opacity(0.07)
    public static let cardBorder = Color.white.opacity(0.12)
    public static let gold = Color(red: 1.00, green: 0.78, blue: 0.22)
    public static let coral = Color(red: 1.00, green: 0.36, blue: 0.24)
    public static let mint = Color(red: 0.22, green: 0.88, blue: 0.56)
    public static let sky = Color(red: 0.28, green: 0.68, blue: 1.00)

    public static var backgroundGradient: LinearGradient {
        LinearGradient(
            colors: [bgTop, bgBottom],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    public static var goldButtonGradient: LinearGradient {
        LinearGradient(
            colors: [Color(red: 1.0, green: 0.86, blue: 0.28), Color(red: 1.0, green: 0.58, blue: 0.16)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

public extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}
