import Foundation

public enum WantedMotionPattern: String, Codable, Sendable, CaseIterable {
    case staticGrid
    case stationaryClutter
    case scrollingLanes
    case elasticBounce
    case swirlOrbit
    case spotlightDarkness
    case crossTraffic
}

public struct WantedLevelSpec: Sendable, Equatable {
    /// Constant, generously enlarged face diameter across ALL levels and ALL entities
    /// (fraction of board width — identical uniform size just like the original DS Wanted!).
    public static let uniformFaceDiameterNormalized: Double = 0.215

    public let level: Int
    public let title: String
    public let pattern: WantedMotionPattern
    public let totalFaces: Int
    /// Constant uniform face diameter expressed as a fraction of the board width.
    public let faceDiameterNormalized: Double
    /// Calm base speed in normalized board widths per second (0.0 for stationary stages).
    public let motionSpeed: Double
    public let enableSpotlightDarkness: Bool
    public let enableHeadTilt: Bool
    public let soloTimeBonusSeconds: Double

    public var isStationary: Bool {
        motionSpeed <= 1e-6
    }

    public func applying(tuning: OTAGameConfig.WantedTuning?) -> WantedLevelSpec {
        guard let tuning else { return self }

        let tunedDiameter: Double
        if let d = tuning.faceDiameterNormalized, d.isFinite {
            tunedDiameter = min(0.30, max(0.15, d))
        } else {
            tunedDiameter = faceDiameterNormalized
        }

        let tunedBonus: Double
        if let b = tuning.soloTimeBonusSeconds, b.isFinite {
            tunedBonus = min(15.0, max(1.0, b))
        } else {
            tunedBonus = soloTimeBonusSeconds
        }

        let levelOverride = tuning.levelOverrides?["\(level)"]
        let tunedTitle: String
        if let rawTitle = levelOverride?.title?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawTitle.isEmpty {
            tunedTitle = String(rawTitle.prefix(28))
        } else {
            tunedTitle = title
        }

        let tunedFaces: Int
        if let f = levelOverride?.totalFaces {
            tunedFaces = min(260, max(4, f))
        } else {
            tunedFaces = totalFaces
        }

        let tunedSpeed: Double
        if let s = levelOverride?.motionSpeed, s.isFinite {
            tunedSpeed = min(0.35, max(0.0, s))
        } else {
            tunedSpeed = motionSpeed
        }

        return WantedLevelSpec(
            level: level,
            title: tunedTitle,
            pattern: pattern,
            totalFaces: tunedFaces,
            faceDiameterNormalized: tunedDiameter,
            motionSpeed: tunedSpeed,
            enableSpotlightDarkness: enableSpotlightDarkness,
            enableHeadTilt: enableHeadTilt,
            soloTimeBonusSeconds: tunedBonus
        )
    }

    public static func spec(for rawLevel: Int) -> WantedLevelSpec {
        spec(for: rawLevel, tuning: OTAAssetStore.shared.currentConfig()?.wanted)
    }

    public static func spec(for rawLevel: Int, tuning: OTAGameConfig.WantedTuning?) -> WantedLevelSpec {
        baseSpec(for: rawLevel).applying(tuning: tuning)
    }

    private static func baseSpec(for rawLevel: Int) -> WantedLevelSpec {
        let level = max(1, rawLevel)
        let size = uniformFaceDiameterNormalized

        switch level {
        case 1:
            return WantedLevelSpec(
                level: 1,
                title: "WARMUP",
                pattern: .staticGrid,
                totalFaces: 16,
                faceDiameterNormalized: size,
                motionSpeed: 0.0,
                enableSpotlightDarkness: false,
                enableHeadTilt: false,
                soloTimeBonusSeconds: 5.0
            )
        case 2:
            return WantedLevelSpec(
                level: 2,
                title: "CLUTTERED",
                pattern: .stationaryClutter,
                totalFaces: 44,
                faceDiameterNormalized: size,
                motionSpeed: 0.0,
                enableSpotlightDarkness: false,
                enableHeadTilt: false,
                soloTimeBonusSeconds: 5.0
            )
        case 3:
            return WantedLevelSpec(
                level: 3,
                title: "SLOW LANES",
                pattern: .scrollingLanes,
                totalFaces: 48,
                faceDiameterNormalized: size,
                motionSpeed: 0.11,
                enableSpotlightDarkness: false,
                enableHeadTilt: false,
                soloTimeBonusSeconds: 5.0
            )
        case 4:
            return WantedLevelSpec(
                level: 4,
                title: "PACKED PILE",
                pattern: .stationaryClutter,
                totalFaces: 76,
                faceDiameterNormalized: size,
                motionSpeed: 0.0,
                enableSpotlightDarkness: false,
                enableHeadTilt: false,
                soloTimeBonusSeconds: 5.0
            )
        case 5:
            return WantedLevelSpec(
                level: 5,
                title: "GENTLE DRIFT",
                pattern: .elasticBounce,
                totalFaces: 68,
                faceDiameterNormalized: size,
                motionSpeed: 0.12,
                enableSpotlightDarkness: false,
                enableHeadTilt: false,
                soloTimeBonusSeconds: 5.0
            )
        case 6:
            return WantedLevelSpec(
                level: 6,
                title: "BLACKOUT!",
                pattern: .spotlightDarkness,
                totalFaces: 78,
                faceDiameterNormalized: size,
                motionSpeed: 0.04,
                enableSpotlightDarkness: true,
                enableHeadTilt: false,
                soloTimeBonusSeconds: 5.0
            )
        case 7:
            return WantedLevelSpec(
                level: 7,
                title: "MEGA CLUTTER",
                pattern: .stationaryClutter,
                totalFaces: 112,
                faceDiameterNormalized: size,
                motionSpeed: 0.0,
                enableSpotlightDarkness: false,
                enableHeadTilt: false,
                soloTimeBonusSeconds: 5.0
            )
        case 8:
            return WantedLevelSpec(
                level: 8,
                title: "CAROUSEL",
                pattern: .swirlOrbit,
                totalFaces: 92,
                faceDiameterNormalized: size,
                motionSpeed: 0.11,
                enableSpotlightDarkness: false,
                enableHeadTilt: false,
                soloTimeBonusSeconds: 5.0
            )
        case 9:
            return WantedLevelSpec(
                level: 9,
                title: "CROSS LANES",
                pattern: .crossTraffic,
                totalFaces: 110,
                faceDiameterNormalized: size,
                motionSpeed: 0.12,
                enableSpotlightDarkness: false,
                enableHeadTilt: false,
                soloTimeBonusSeconds: 5.0
            )
        case 10:
            return WantedLevelSpec(
                level: 10,
                title: "FACE MOUNTAIN",
                pattern: .stationaryClutter,
                totalFaces: 150,
                faceDiameterNormalized: size,
                motionSpeed: 0.0,
                enableSpotlightDarkness: false,
                enableHeadTilt: false,
                soloTimeBonusSeconds: 5.0
            )
        default:
            // Endless scaling: keep face size identical and speed calm — escalate ONLY via heavier clutter!
            let extra = level - 11
            let cyclePatterns: [WantedMotionPattern] = [
                .stationaryClutter,
                .spotlightDarkness,
                .scrollingLanes,
                .stationaryClutter,
                .elasticBounce
            ]
            let pattern = cyclePatterns[extra % cyclePatterns.count]
            let isDark = (pattern == .spotlightDarkness)
            let isStill = (pattern == .stationaryClutter)

            let baseFaces = isStill ? 162 : (isDark ? 104 : 124)
            let faces = min(220, baseFaces + extra * 10)
            let speed: Double
            switch pattern {
            case .stationaryClutter: speed = 0.0
            case .spotlightDarkness: speed = 0.04
            case .scrollingLanes: speed = 0.12
            default: speed = 0.12
            }

            let title: String
            switch pattern {
            case .stationaryClutter: title = "ENDLESS PILE"
            case .spotlightDarkness: title = "DEEP BLACKOUT!"
            case .scrollingLanes: title = "CROWDED LANES"
            default: title = "CROWDED DRIFT"
            }

            return WantedLevelSpec(
                level: level,
                title: title,
                pattern: pattern,
                totalFaces: faces,
                faceDiameterNormalized: size,
                motionSpeed: speed,
                enableSpotlightDarkness: isDark,
                enableHeadTilt: false,
                soloTimeBonusSeconds: 5.0
            )
        }
    }
}
