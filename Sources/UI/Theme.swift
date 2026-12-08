import SwiftUI

/// Published handheld-console design tokens shared across all screens and games.
/// Preserves legacy `ArcadeTheme` static colors while introducing tactile tabletop surfaces,
/// 3D keycap extrusion lips, notebook stationery tokens, and reusable press styles.
public enum ArcadeTheme {
    // MARK: - Core Base Palette (Cobalt Tabletop & Raised Surfaces)
    public static let bgTop = Color(hex: 0x132038)
    public static let bgBottom = Color(hex: 0x0B1324)
    public static let surfaceRaised = Color(hex: 0x1C2C49)
    public static let surfaceElevated = Color(hex: 0x233558)
    public static let surfaceWell = Color(hex: 0x0E182C)
    public static let cardSurface = Color(hex: 0x1A2944)
    public static let cardBorder = Color.white.opacity(0.11)
    public static let topHighlight = Color.white.opacity(0.16)

    // MARK: - Signal & Keycap Accents
    public static let gold = Color(hex: 0xFFC233)
    public static let goldTop = Color(hex: 0xFFD452)
    public static let goldLip = Color(hex: 0xB86D04)
    public static let inkOnGold = Color(hex: 0x1D1302)

    public static let sky = Color(hex: 0x3EA8FF)
    public static let skyLip = Color(hex: 0x1562AD)

    public static let coral = Color(hex: 0xFF5D47)
    public static let coralLip = Color(hex: 0xB32818)

    public static let mint = Color(hex: 0x2ED47A)
    public static let mintLip = Color(hex: 0x138045)

    // MARK: - DS Brain Age Ruled Stationery Tokens
    public static let paper = Color(hex: 0xF7F2E4)
    public static let paperShadow = Color(hex: 0xCFC5A9)
    public static let paperRule = Color(hex: 0x628EC4, alpha: 0.22)
    public static let paperMargin = Color(hex: 0xDF5C52, alpha: 0.26)
    public static let paperInk = Color(hex: 0x1E232E)
    public static let paperMuted = Color(hex: 0x525866)
    public static let stampRed = Color(hex: 0xCE2E2E)

    // MARK: - Shared Text Hierarchy
    public static let textPrimary = Color(hex: 0xF5F7FB)
    public static let textSecondary = Color(hex: 0xA4B4CF)
    public static let textTertiary = Color(hex: 0x6E81A3)

    // MARK: - Gradients
    public static var backgroundGradient: LinearGradient {
        LinearGradient(
            colors: [bgTop, bgBottom],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    public static var goldButtonGradient: LinearGradient {
        LinearGradient(
            colors: [goldTop, Color(hex: 0xF59F16)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    public static var skyButtonGradient: LinearGradient {
        LinearGradient(
            colors: [Color(hex: 0x5AC0FF), Color(hex: 0x2486E8)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Relative sRGB luminance check (`< 0.30` prefers crisp white ink; bright accents prefer deep console ink).
    public static func prefersLightInk(onHex hex: UInt32) -> Bool {
        func linearize(_ channel: Double) -> Double {
            channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        let r = linearize(Double((hex >> 16) & 0xFF) / 255.0)
        let g = linearize(Double((hex >> 8) & 0xFF) / 255.0)
        let b = linearize(Double(hex & 0xFF) / 255.0)
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return luminance < 0.30
    }

    /// High-contrast foreground ink (`white` or deep slate `#0B1324`) paired with a hex accent fill.
    public static func inkColor(onHex hex: UInt32) -> Color {
        prefersLightInk(onHex: hex) ? .white : Color(hex: 0x0B1324)
    }
}

// MARK: - Matte Tabletop Console Backdrop

/// Rich cobalt tabletop surface with a soft overhead spotlight and micro dot-matrix pattern.
/// Static vector drawing keeps rendering crisp and zero-CPU during idle frames.
public struct ConsoleBackdropView: View {
    public init() {}

    public var body: some View {
        ZStack {
            ArcadeTheme.backgroundGradient

            RadialGradient(
                colors: [
                    Color(hex: 0x264170, alpha: 0.48),
                    Color(hex: 0x162744, alpha: 0.14),
                    Color.clear
                ],
                center: UnitPoint(x: 0.5, y: 0.04),
                startRadius: 20,
                endRadius: 420
            )

            Canvas { context, size in
                let step: CGFloat = 24
                let dotR: CGFloat = 0.85
                let dotColor = Color.white.opacity(0.045)
                var y: CGFloat = step * 0.5
                while y < size.height {
                    var x: CGFloat = step * 0.5
                    while x < size.width {
                        let rect = CGRect(x: x - dotR, y: y - dotR, width: dotR * 2, height: dotR * 2)
                        context.fill(Path(ellipseIn: rect), with: .color(dotColor))
                        x += step
                    }
                    y += step
                }
            }
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }
}

// MARK: - Tactile Physical Button Styles

/// Physical 3D console keycap button that depresses cleanly into its solid underside lip.
public struct TactileKeycapStyle<Fill: ShapeStyle>: ButtonStyle {
    public let fill: Fill
    public let lipColor: Color
    public let cornerRadius: CGFloat
    public let lipHeight: CGFloat
    public let topRimOpacity: Double

    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    public init(
        fill: Fill,
        lipColor: Color,
        cornerRadius: CGFloat = 15,
        lipHeight: CGFloat = 4,
        topRimOpacity: Double = 0.34
    ) {
        self.fill = fill
        self.lipColor = lipColor
        self.cornerRadius = cornerRadius
        self.lipHeight = lipHeight
        self.topRimOpacity = topRimOpacity
    }

    public func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(lipColor)
                        .offset(y: pressed ? 0 : lipHeight)

                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(fill)
                        .overlay(
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [Color.white.opacity(topRimOpacity), Color.black.opacity(0.08)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 1.2
                                )
                        )
                }
            )
            .offset(y: pressed ? lipHeight : 0)
            .padding(.bottom, lipHeight)
            .animation(isUITestQuiesce ? nil : .spring(response: 0.14, dampingFraction: 0.78), value: pressed)
    }
}

/// Subtle physical press response for compact game tiles and list rows.
public struct CartridgePressStyle: ButtonStyle {
    public var depth: CGFloat = 3
    private let isUITestQuiesce = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    public init(depth: CGFloat = 3) {
        self.depth = depth
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1.0)
            .offset(y: configuration.isPressed ? depth * 0.7 : 0)
            .animation(isUITestQuiesce ? nil : .spring(response: 0.16, dampingFraction: 0.78), value: configuration.isPressed)
    }
}

/// Shared matte panel surface modifier with a crisp top highlight edge.
public struct ConsolePanelModifier: ViewModifier {
    public let cornerRadius: CGFloat
    public let fill: Color
    public let borderColor: Color
    public let shadowColor: Color

    public func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(fill)
                    .shadow(color: shadowColor, radius: 10, y: 5)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [borderColor, borderColor.opacity(0.42)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1.1
                    )
            )
    }
}

public extension View {
    func consolePanel(
        cornerRadius: CGFloat = 20,
        fill: Color = ArcadeTheme.surfaceRaised,
        borderColor: Color = ArcadeTheme.cardBorder,
        shadowColor: Color = Color.black.opacity(0.28)
    ) -> some View {
        modifier(
            ConsolePanelModifier(
                cornerRadius: cornerRadius,
                fill: fill,
                borderColor: borderColor,
                shadowColor: shadowColor
            )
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
