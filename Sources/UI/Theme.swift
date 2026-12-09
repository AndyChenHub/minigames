import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Visual design tokens for the obsidian full-bleed vertical party-stage system.
/// Preserves existing `ArcadeTheme` static members so all minigames and shared sheets stay unified.
public enum ArcadeTheme {
    /// Cached process-launch quiesce flag so looping animations and transitions freeze cleanly during UI tests.
    public static let isUITestQuiesce: Bool = ProcessInfo.processInfo.arguments.contains("-UITEST_QUIESCE")

    // MARK: - Core Neutral & Material Palette
    public static let void = Color(hex: 0x0A0A0A)
    public static let ink = Color(hex: 0x121316)
    public static let slate = Color(hex: 0x1E2026)
    public static let mist = Color(hex: 0x2A2F39)
    public static let fog = Color(hex: 0x5A6472)
    public static let dusk = Color(hex: 0x8B857E)
    public static let sand = Color(hex: 0xC7B9A6)

    // Mapped surface roles shared across sheets & HUD
    public static let bgTop = Color(hex: 0x121316)
    public static let bgBottom = Color(hex: 0x0A0A0A)
    public static let surfaceRaised = Color(hex: 0x1B1D22)
    public static let surfaceElevated = Color(hex: 0x252830)
    public static let surfaceWell = Color(hex: 0x0F1013)
    public static let cardSurface = Color(hex: 0x181A1F)
    public static let cardBorder = Color.white.opacity(0.14)
    public static let topHighlight = Color.white.opacity(0.22)

    // MARK: - Stage Glow & Semantic Accents
    public static let stageWhite = Color(hex: 0xF5F6F8)
    public static let stageInk = Color(hex: 0x0A0A0C)
    public static let stageAmber = Color(hex: 0xF59E0B)
    public static let stageEmber = Color(hex: 0xC2410C)

    public static let gold = Color(hex: 0xFFBE2E)
    public static let goldTop = Color(hex: 0xFFD25A)
    public static let goldLip = Color(hex: 0xB87306)
    public static let inkOnGold = Color(hex: 0x140E02)

    public static let sky = Color(hex: 0x3EA8FF)
    public static let skyLip = Color(hex: 0x185EA8)

    public static let coral = Color(hex: 0xFF5252)
    public static let coralSoft = Color(hex: 0xFF8FA3)
    public static let coralLip = Color(hex: 0xA82424)

    public static let mint = Color(hex: 0x2ED47A)
    public static let mintLip = Color(hex: 0x137D43)

    // MARK: - Brain Age Warm Archival Sand-Paper Tokens
    public static let paper = Color(hex: 0xF3EDE0)
    public static let paperShadow = Color(hex: 0xC7B9A6)
    public static let paperRule = Color(hex: 0x627D9E, alpha: 0.18)
    public static let paperMargin = Color(hex: 0xCE4A42, alpha: 0.22)
    public static let paperInk = Color(hex: 0x16181D)
    public static let paperMuted = Color(hex: 0x52514E)
    public static let stampRed = Color(hex: 0xBE2626)
    public static let stampRedDeep = Color(hex: 0xA91E1E)

    // MARK: - Text Hierarchy (Tinted Warm Off-White, Never Cold Flat Gray)
    public static let textPrimary = Color(hex: 0xF5F6F8)
    public static let textSecondary = Color(hex: 0xC2BCB4)
    public static let textTertiary = Color(hex: 0x8B857E)

    // MARK: - Gradients
    public static var backgroundGradient: LinearGradient {
        LinearGradient(
            colors: [bgTop, bgBottom],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    public static var primaryWhiteGradient: LinearGradient {
        LinearGradient(
            colors: [stageWhite, Color(hex: 0xEAECEF)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Legacy alias retained for existing call sites across minigame views.
    public static var goldButtonGradient: LinearGradient {
        primaryWhiteGradient
    }

    public static var skyButtonGradient: LinearGradient {
        LinearGradient(
            colors: [Color(hex: 0x5AC0FF), Color(hex: 0x2486E8)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Relative sRGB luminance check (`< 0.30` prefers white ink; brighter fills use deep void ink).
    public static func prefersLightInk(onHex hex: UInt32) -> Bool {
        relativeLuminance(ofHex: hex) < 0.30
    }

    /// High-contrast foreground ink (`white` or deep void `#0A0A0C`) paired with a hex fill.
    public static func inkColor(onHex hex: UInt32) -> Color {
        prefersLightInk(onHex: hex) ? .white : stageInk
    }

    /// Adjusts low-luminance accent hues upward when drawn as small text over obsidian cards (`#121316` / `#1B1D22`)
    /// so labels consistently clear WCAG AA (`>= 4.5:1`).
    public static func darkReadableAccent(forHex hex: UInt32) -> Color {
        switch hex {
        case 0x6366F1:
            return Color(hex: 0x9398FF)
        case 0xA855F7:
            return Color(hex: 0xC48BFF)
        case 0xE62429:
            return Color(hex: 0xFF5A5E)
        default:
            return Color(hex: hex)
        }
    }

    private static func relativeLuminance(ofHex hex: UInt32) -> Double {
        func linearize(_ channel: Double) -> Double {
            channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        let r = linearize(Double((hex >> 16) & 0xFF) / 255.0)
        let g = linearize(Double((hex >> 8) & 0xFF) / 255.0)
        let b = linearize(Double(hex & 0xFF) / 255.0)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }
}

// MARK: - Obsidian Stage Backdrop & Cached Tileable Film Grain

/// Low-glare theater obsidian surface with a whisper of warm top glow and cached film grain.
public struct ConsoleBackdropView: View {
    public init() {}

    public var body: some View {
        ZStack {
            ArcadeTheme.void

            RadialGradient(
                colors: [
                    Color(hex: 0x2A2F39, alpha: 0.42),
                    Color(hex: 0x121316, alpha: 0.16),
                    Color.clear
                ],
                center: UnitPoint(x: 0.5, y: 0.0),
                startRadius: 16,
                endRadius: 380
            )

            StageFilmGrainOverlay(opacity: 0.032)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

#if canImport(UIKit)
private enum FilmGrainTileCache {
    static let tileImage: UIImage = makeDeterministicTile(dimension: 128)

    private static func makeDeterministicTile(dimension: Int) -> UIImage {
        let bytesPerRow = dimension * 4
        var pixels = [UInt8](repeating: 0, count: dimension * bytesPerRow)
        var state: UInt64 = 0x517C_C1B7_2722_0A95

        // Sparse deterministic monochrome specks matching subtle 35mm grain at tiled resolution.
        let speckCount = 260
        for _ in 0..<speckCount {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let x = Int((state >> 33) % UInt64(dimension))
            let y = Int((state >> 17) % UInt64(dimension))
            let isLight = ((state >> 16) & 1) == 0
            let isStrong = ((state >> 15) & 1) == 0
            let luma: UInt8 = isLight ? 255 : 0
            let alpha: UInt8 = isLight ? (isStrong ? 240 : 185) : (isStrong ? 255 : 205)

            let idx = y * bytesPerRow + x * 4
            // Premultiplied RGBA bytes for CGImageAlphaInfo.premultipliedLast
            let premul = isLight ? alpha : 0
            pixels[idx] = premul
            pixels[idx + 1] = premul
            pixels[idx + 2] = premul
            pixels[idx + 3] = alpha

            if !isStrong, x + 1 < dimension {
                let nIdx = idx + 4
                let softAlpha = alpha / 2
                let softPremul = luma == 255 ? softAlpha : 0
                pixels[nIdx] = softPremul
                pixels[nIdx + 1] = softPremul
                pixels[nIdx + 2] = softPremul
                pixels[nIdx + 3] = softAlpha
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let cgImage = CGImage(
                  width: dimension,
                  height: dimension,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: bytesPerRow,
                  space: colorSpace,
                  bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .defaultIntent
              ) else {
            return UIImage()
        }
        return UIImage(cgImage: cgImage, scale: 1.0, orientation: .up)
    }
}
#endif

/// Static deterministic micro-grain texture shared as a single cached 128×128 tileable image.
public struct StageFilmGrainOverlay: View {
    public var opacity: Double = 0.042

    public init(opacity: Double = 0.042) {
        self.opacity = opacity
    }

    public var body: some View {
        #if canImport(UIKit)
        Image(uiImage: FilmGrainTileCache.tileImage)
            .resizable(resizingMode: .tile)
            .interpolation(.none)
            .opacity(opacity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        #else
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        #endif
    }
}

// MARK: - Refined Stage Button & Panel Styles

/// Primary solid-white or hairline-bordered secondary button style matching the full-bleed stage grammar.
public struct StageActionButtonStyle: ButtonStyle {
    public enum Variant: Sendable, Equatable {
        case primaryWhite
        case secondaryBordered
        case tintedAccent(Color)
    }

    public let variant: Variant
    public let cornerRadius: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(variant: Variant, cornerRadius: CGFloat = 13) {
        self.variant = variant
        self.cornerRadius = cornerRadius
    }

    public func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let disableAnim = ArcadeTheme.isUITestQuiesce || reduceMotion

        configuration.label
            .background(backgroundShape(pressed: pressed))
            .overlay(borderShape(pressed: pressed))
            .shadow(
                color: shadowColor(pressed: pressed),
                radius: pressed ? 4 : 12,
                y: pressed ? 2 : 6
            )
            .scaleEffect(pressed ? 0.98 : 1.0)
            .animation(disableAnim ? nil : .easeOut(duration: 0.14), value: pressed)
    }

    @ViewBuilder
    private func backgroundShape(pressed: Bool) -> some View {
        switch variant {
        case .primaryWhite:
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(ArcadeTheme.stageWhite.opacity(pressed ? 0.88 : 1.0))
        case .secondaryBordered:
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color(hex: 0x16181D, alpha: pressed ? 0.92 : 0.72))
        case .tintedAccent(let color):
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(color.opacity(pressed ? 0.86 : 1.0))
        }
    }

    @ViewBuilder
    private func borderShape(pressed: Bool) -> some View {
        switch variant {
        case .primaryWhite:
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.60), lineWidth: 1)
        case .secondaryBordered:
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(pressed ? 0.65 : 0.36), lineWidth: 1.1)
        case .tintedAccent:
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.24), lineWidth: 1)
        }
    }

    private func shadowColor(pressed: Bool) -> Color {
        switch variant {
        case .primaryWhite:
            return Color.black.opacity(pressed ? 0.18 : 0.34)
        case .secondaryBordered:
            return Color.black.opacity(pressed ? 0.12 : 0.24)
        case .tintedAccent:
            return Color.black.opacity(pressed ? 0.16 : 0.30)
        }
    }
}

/// Clean soft-elevated press button preserving existing `TactileKeycapStyle` call sites across sheets & results.
public struct TactileKeycapStyle<Fill: ShapeStyle>: ButtonStyle {
    public let fill: Fill
    public let lipColor: Color
    public let cornerRadius: CGFloat
    public let lipHeight: CGFloat
    public let topRimOpacity: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        fill: Fill,
        lipColor: Color,
        cornerRadius: CGFloat = 13,
        lipHeight: CGFloat = 0,
        topRimOpacity: Double = 0.28
    ) {
        self.fill = fill
        self.lipColor = lipColor
        self.cornerRadius = cornerRadius
        self.lipHeight = lipHeight
        self.topRimOpacity = topRimOpacity
    }

    public func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let disableAnim = ArcadeTheme.isUITestQuiesce || reduceMotion

        configuration.label
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(fill)
                    .opacity(pressed ? 0.88 : 1.0)
                    .shadow(
                        color: Color.black.opacity(pressed ? 0.16 : 0.32),
                        radius: pressed ? 4 : 10,
                        y: pressed ? 2 : 5
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(topRimOpacity), lineWidth: 1.0)
            )
            .scaleEffect(pressed ? 0.982 : 1.0)
            .animation(disableAnim ? nil : .easeOut(duration: 0.14), value: pressed)
    }
}

/// Subtle physical press response for poster tiles, rail glyphs, and rows.
public struct CartridgePressStyle: ButtonStyle {
    public var depth: CGFloat = 2
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(depth: CGFloat = 2) {
        self.depth = depth
    }

    public func makeBody(configuration: Configuration) -> some View {
        let disableAnim = ArcadeTheme.isUITestQuiesce || reduceMotion
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.976 : 1.0)
            .opacity(configuration.isPressed ? 0.90 : 1.0)
            .animation(disableAnim ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

/// Hairline-framed dark matte panel modifier with soft offset elevation shadow.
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
                    .shadow(color: shadowColor, radius: 14, y: 6)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 1.0)
            )
    }
}

public extension View {
    func consolePanel(
        cornerRadius: CGFloat = 18,
        fill: Color = ArcadeTheme.surfaceRaised,
        borderColor: Color = ArcadeTheme.cardBorder,
        shadowColor: Color = Color.black.opacity(0.32)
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
