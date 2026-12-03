import Foundation

public enum WantedMotionPattern: String, Codable, Sendable, CaseIterable {
    case staticGrid
    case denseCrowd
    case scrollingLanes
    case elasticBounce
    case swirlOrbit
    case spotlightDarkness
    case crossTraffic
    case vortexSpin
    case frenzyBounce
}

public struct WantedLevelSpec: Sendable, Equatable {
    public let level: Int
    public let title: String
    public let pattern: WantedMotionPattern
    public let totalFaces: Int
    /// Face diameter expressed as a fraction of the board width (e.g. 0.16 = 16% of width).
    public let faceDiameterNormalized: Double
    /// Base speed in normalized board widths per second.
    public let motionSpeed: Double
    public let enableSpotlightDarkness: Bool
    public let enableHeadTilt: Bool
    public let soloTimeBonusSeconds: Double

    public static func spec(for rawLevel: Int) -> WantedLevelSpec {
        let level = max(1, rawLevel)
        switch level {
        case 1:
            return WantedLevelSpec(
                level: 1,
                title: "WARMUP",
                pattern: .staticGrid,
                totalFaces: 16,
                faceDiameterNormalized: 0.180,
                motionSpeed: 0.0,
                enableSpotlightDarkness: false,
                enableHeadTilt: false,
                soloTimeBonusSeconds: 5.0
            )
        case 2:
            return WantedLevelSpec(
                level: 2,
                title: "CROWDED",
                pattern: .denseCrowd,
                totalFaces: 28,
                faceDiameterNormalized: 0.165,
                motionSpeed: 0.0,
                enableSpotlightDarkness: false,
                enableHeadTilt: false,
                soloTimeBonusSeconds: 5.0
            )
        case 3:
            return WantedLevelSpec(
                level: 3,
                title: "CONVEYOR",
                pattern: .scrollingLanes,
                totalFaces: 38,
                faceDiameterNormalized: 0.152,
                motionSpeed: 0.14,
                enableSpotlightDarkness: false,
                enableHeadTilt: false,
                soloTimeBonusSeconds: 5.0
            )
        case 4:
            return WantedLevelSpec(
                level: 4,
                title: "BOUNCE HOUSE",
                pattern: .elasticBounce,
                totalFaces: 50,
                faceDiameterNormalized: 0.142,
                motionSpeed: 0.19,
                enableSpotlightDarkness: false,
                enableHeadTilt: true,
                soloTimeBonusSeconds: 5.0
            )
        case 5:
            return WantedLevelSpec(
                level: 5,
                title: "CAROUSEL",
                pattern: .swirlOrbit,
                totalFaces: 66,
                faceDiameterNormalized: 0.132,
                motionSpeed: 0.22,
                enableSpotlightDarkness: false,
                enableHeadTilt: true,
                soloTimeBonusSeconds: 5.0
            )
        case 6:
            return WantedLevelSpec(
                level: 6,
                title: "BLACKOUT!",
                pattern: .spotlightDarkness,
                totalFaces: 62,
                faceDiameterNormalized: 0.132,
                motionSpeed: 0.12,
                enableSpotlightDarkness: true,
                enableHeadTilt: false,
                soloTimeBonusSeconds: 5.0
            )
        case 7:
            return WantedLevelSpec(
                level: 7,
                title: "CROSSFIRE",
                pattern: .crossTraffic,
                totalFaces: 86,
                faceDiameterNormalized: 0.122,
                motionSpeed: 0.24,
                enableSpotlightDarkness: false,
                enableHeadTilt: true,
                soloTimeBonusSeconds: 5.0
            )
        case 8:
            return WantedLevelSpec(
                level: 8,
                title: "VORTEX",
                pattern: .vortexSpin,
                totalFaces: 102,
                faceDiameterNormalized: 0.114,
                motionSpeed: 0.28,
                enableSpotlightDarkness: false,
                enableHeadTilt: true,
                soloTimeBonusSeconds: 5.0
            )
        case 9:
            return WantedLevelSpec(
                level: 9,
                title: "FRENZY",
                pattern: .frenzyBounce,
                totalFaces: 124,
                faceDiameterNormalized: 0.106,
                motionSpeed: 0.30,
                enableSpotlightDarkness: false,
                enableHeadTilt: true,
                soloTimeBonusSeconds: 5.0
            )
        default:
            // Endless competitive escalation for Level 10+
            let extra = level - 10
            let cyclePatterns: [WantedMotionPattern] = [
                .spotlightDarkness,
                .crossTraffic,
                .vortexSpin,
                .frenzyBounce
            ]
            let pattern = cyclePatterns[extra % cyclePatterns.count]
            let isDark = (pattern == .spotlightDarkness)
            let faces = min(176, (isDark ? 96 : 132) + extra * 8)
            let diameter = max(0.088, 0.104 - Double(extra) * 0.0025)
            let speed = min(0.44, (isDark ? 0.18 : 0.31) + Double(extra) * 0.018)
            let title: String
            switch pattern {
            case .spotlightDarkness: title = "HYPER BLACKOUT!"
            case .crossTraffic: title = "HYPER CROSSFIRE"
            case .vortexSpin: title = "HYPER VORTEX"
            default: title = "GRANDMASTER"
            }
            return WantedLevelSpec(
                level: level,
                title: title,
                pattern: pattern,
                totalFaces: faces,
                faceDiameterNormalized: diameter,
                motionSpeed: speed,
                enableSpotlightDarkness: isDark,
                enableHeadTilt: true,
                soloTimeBonusSeconds: 5.0
            )
        }
    }
}
