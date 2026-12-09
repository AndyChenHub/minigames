import SwiftUI
import UIKit

public enum CharacterAnimPose: Sendable, Equatable {
    case idle
    case running
    case jumping
    case pushing
    case chopping
    case throwing
    case celebrating
    case eliminated
    case squished
}

/// Crisp vector procedural renderer for Mario, Luigi, Peach, and Yoshi.
/// Renders both 256x256 portrait sprites (UIImage) and articulated 120Hz Mario Party full-body Canvas sprites
/// with squash-and-stretch, height-scaled ground shadows, dynamic expressions, and shared cartoon particle FX.
public enum CharacterSpriteRenderer {
    // MARK: - 256x256 Portrait UIImage (Character Picker, Lobby Badges & Wanted! Starter Deck)

    public static func renderPortrait(for character: PlayableCharacter, size: CGFloat = 256) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format)

        // Prefer active in-app OTA portrait override (when synced from GitHub), then pixel-verified Assets.xcassets sprite
        let assetName = "character_\(character.rawValue)"
        if let sourceImage = OTAAssetStore.shared.portraitImage(for: character)
            ?? UIImage(named: assetName, in: .main, compatibleWith: nil) {
            return renderer.image { ctx in
                let cg = ctx.cgContext
                cg.setAllowsAntialiasing(true)
                cg.setShouldAntialias(true)
                cg.interpolationQuality = .high
                let srcSize = sourceImage.size
                if srcSize.width > 0 && srcSize.height > 0 {
                    let fitScale = min(size / srcSize.width, size / srcSize.height)
                    let drawW = srcSize.width * fitScale
                    let drawH = srcSize.height * fitScale
                    let drawRect = CGRect(
                        x: (size - drawW) * 0.5,
                        y: (size - drawH) * 0.5,
                        width: drawW,
                        height: drawH
                    )
                    sourceImage.draw(in: drawRect)
                }
            }
        }

        // Deterministic cel-shaded CoreGraphics fallback when running without an asset catalog
        return renderer.image { ctx in
            let cg = ctx.cgContext
            cg.setAllowsAntialiasing(true)
            cg.setShouldAntialias(true)

            let scale = size / 256.0
            cg.scaleBy(x: scale, y: scale)
            // Enlarge slightly around center to match custom 232x244 Vision cutouts 1:1
            cg.translateBy(x: 128, y: 128)
            cg.scaleBy(x: 1.06, y: 1.06)
            cg.translateBy(x: -128, y: -128)

            switch character {
            case .mario:
                drawPlumberPortrait(
                    cg: cg,
                    capColor: UIColor(red: 0.90, green: 0.14, blue: 0.16, alpha: 1),
                    brimColor: UIColor(red: 0.68, green: 0.08, blue: 0.10, alpha: 1),
                    hairColor: UIColor(red: 0.34, green: 0.18, blue: 0.08, alpha: 1),
                    badgeLetter: "M",
                    tallHead: false
                )
            case .luigi:
                drawPlumberPortrait(
                    cg: cg,
                    capColor: UIColor(red: 0.12, green: 0.72, blue: 0.30, alpha: 1),
                    brimColor: UIColor(red: 0.06, green: 0.50, blue: 0.18, alpha: 1),
                    hairColor: UIColor(red: 0.28, green: 0.16, blue: 0.08, alpha: 1),
                    badgeLetter: "L",
                    tallHead: true
                )
            case .peach:
                drawPeachPortrait(cg: cg)
            case .yoshi:
                drawYoshiPortrait(cg: cg)
            }
        }
    }

    private static func drawPlumberPortrait(
        cg: CGContext,
        capColor: UIColor,
        brimColor: UIColor,
        hairColor: UIColor,
        badgeLetter: String,
        tallHead: Bool
    ) {
        let outline = UIColor(red: 0.06, green: 0.07, blue: 0.11, alpha: 1)
        let skin = UIColor(red: 1.0, green: 0.83, blue: 0.69, alpha: 1)

        // Ears
        let earY: CGFloat = tallHead ? 116 : 114
        let leftEar = UIBezierPath(ovalIn: CGRect(x: 24, y: earY, width: 30, height: 40))
        let rightEar = UIBezierPath(ovalIn: CGRect(x: 202, y: earY, width: 30, height: 40))
        skin.setFill(); outline.setStroke()
        leftEar.lineWidth = 6; rightEar.lineWidth = 6
        leftEar.fill(); leftEar.stroke(); rightEar.fill(); rightEar.stroke()

        // Sideburns
        hairColor.setFill()
        UIBezierPath(roundedRect: CGRect(x: 38, y: 84, width: 22, height: 44), cornerRadius: 8).fill()
        UIBezierPath(roundedRect: CGRect(x: 196, y: 84, width: 22, height: 44), cornerRadius: 8).fill()

        // Head oval (Luigi slightly leaner/taller)
        let headRect = tallHead
            ? CGRect(x: 44, y: 44, width: 168, height: 196)
            : CGRect(x: 38, y: 48, width: 180, height: 188)
        let headPath = UIBezierPath(ovalIn: headRect)
        skin.setFill(); headPath.fill()
        outline.setStroke(); headPath.lineWidth = 7; headPath.stroke()

        // Cap dome
        let capPath = UIBezierPath(
            roundedRect: CGRect(x: 32, y: 14, width: 192, height: 76),
            byRoundingCorners: [.topLeft, .topRight],
            cornerRadii: CGSize(width: 94, height: 68)
        )
        capColor.setFill(); capPath.fill()
        outline.setStroke(); capPath.lineWidth = 7; capPath.stroke()

        // Cap brim
        let brim = UIBezierPath(roundedRect: CGRect(x: 24, y: 74, width: 208, height: 22), cornerRadius: 11)
        brimColor.setFill(); brim.fill()
        brim.lineWidth = 6; outline.setStroke(); brim.stroke()

        // Cap white emblem circle + letter
        let emblem = UIBezierPath(ovalIn: CGRect(x: 102, y: 24, width: 52, height: 44))
        UIColor.white.setFill(); emblem.fill()
        outline.setStroke(); emblem.lineWidth = 4; emblem.stroke()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 28, weight: .black),
            .foregroundColor: capColor
        ]
        let sz = (badgeLetter as NSString).size(withAttributes: attrs)
        (badgeLetter as NSString).draw(at: CGPoint(x: 128 - sz.width / 2, y: 46 - sz.height / 2), withAttributes: attrs)

        // Bright blue eyes
        for eyeX in [82.0, 148.0] {
            let eyeWhite = UIBezierPath(ovalIn: CGRect(x: eyeX, y: 102, width: 26, height: 38))
            UIColor.white.setFill(); eyeWhite.fill()
            outline.setStroke(); eyeWhite.lineWidth = 4.5; eyeWhite.stroke()

            let iris = UIBezierPath(ovalIn: CGRect(x: eyeX + 5, y: 110, width: 16, height: 24))
            UIColor(red: 0.14, green: 0.54, blue: 0.94, alpha: 1).setFill(); iris.fill()

            let pupil = UIBezierPath(ovalIn: CGRect(x: eyeX + 8, y: 114, width: 10, height: 15))
            outline.setFill(); pupil.fill()

            let shine = UIBezierPath(ovalIn: CGRect(x: eyeX + 10, y: 114, width: 5, height: 5))
            UIColor.white.setFill(); shine.fill()
        }

        // Iconic scalloped mustache
        let stache = UIBezierPath()
        stache.move(to: CGPoint(x: 128, y: 162))
        stache.addCurve(to: CGPoint(x: 64, y: 172), controlPoint1: CGPoint(x: 104, y: 154), controlPoint2: CGPoint(x: 78, y: 158))
        stache.addCurve(to: CGPoint(x: 128, y: 192), controlPoint1: CGPoint(x: 70, y: 198), controlPoint2: CGPoint(x: 106, y: 202))
        stache.addCurve(to: CGPoint(x: 192, y: 172), controlPoint1: CGPoint(x: 150, y: 202), controlPoint2: CGPoint(x: 186, y: 198))
        stache.addCurve(to: CGPoint(x: 128, y: 162), controlPoint1: CGPoint(x: 178, y: 158), controlPoint2: CGPoint(x: 152, y: 154))
        stache.close()
        UIColor(red: 0.14, green: 0.08, blue: 0.04, alpha: 1).setFill(); stache.fill()
        outline.setStroke(); stache.lineWidth = 4.5; stache.stroke()

        // Big nose overlapping top of mustache
        let nose = UIBezierPath(ovalIn: CGRect(x: 104, y: 132, width: 48, height: 38))
        skin.setFill(); nose.fill()
        outline.setStroke(); nose.lineWidth = 5; nose.stroke()
        UIColor.white.withAlphaComponent(0.35).setFill()
        UIBezierPath(ovalIn: CGRect(x: 116, y: 139, width: 14, height: 10)).fill()
    }

    private static func drawPeachPortrait(cg: CGContext) {
        let outline = UIColor(red: 0.06, green: 0.07, blue: 0.11, alpha: 1)
        let blonde = UIColor(red: 1.00, green: 0.85, blue: 0.30, alpha: 1)
        let blondeShade = UIColor(red: 0.92, green: 0.72, blue: 0.18, alpha: 1)
        let skin = UIColor(red: 1.00, green: 0.87, blue: 0.78, alpha: 1)
        let gold = UIColor(red: 1.00, green: 0.78, blue: 0.14, alpha: 1)
        let pink = UIColor(red: 1.00, green: 0.42, blue: 0.70, alpha: 1)

        // Flowing golden back hair silhouette
        let backHair = UIBezierPath(ovalIn: CGRect(x: 24, y: 54, width: 208, height: 192))
        blondeShade.setFill(); backHair.fill()
        outline.setStroke(); backHair.lineWidth = 7; backHair.stroke()

        // Blue gem earrings
        UIColor(red: 0.22, green: 0.66, blue: 1.0, alpha: 1).setFill()
        let lEarGem = UIBezierPath(ovalIn: CGRect(x: 34, y: 146, width: 22, height: 22))
        let rEarGem = UIBezierPath(ovalIn: CGRect(x: 200, y: 146, width: 22, height: 22))
        lEarGem.fill(); lEarGem.lineWidth = 4; outline.setStroke(); lEarGem.stroke()
        rEarGem.fill(); rEarGem.lineWidth = 4; rEarGem.stroke()

        // Face oval
        let head = UIBezierPath(ovalIn: CGRect(x: 48, y: 66, width: 160, height: 168))
        skin.setFill(); head.fill()
        outline.setStroke(); head.lineWidth = 6.5; head.stroke()

        // Sweeping golden bangs
        let bangs = UIBezierPath()
        bangs.move(to: CGPoint(x: 44, y: 122))
        bangs.addQuadCurve(to: CGPoint(x: 128, y: 60), controlPoint: CGPoint(x: 56, y: 52))
        bangs.addQuadCurve(to: CGPoint(x: 212, y: 122), controlPoint: CGPoint(x: 200, y: 52))
        bangs.addQuadCurve(to: CGPoint(x: 166, y: 92), controlPoint: CGPoint(x: 194, y: 98))
        bangs.addQuadCurve(to: CGPoint(x: 128, y: 104), controlPoint: CGPoint(x: 144, y: 84))
        bangs.addQuadCurve(to: CGPoint(x: 90, y: 92), controlPoint: CGPoint(x: 112, y: 84))
        bangs.addQuadCurve(to: CGPoint(x: 44, y: 122), controlPoint: CGPoint(x: 62, y: 98))
        bangs.close()
        blonde.setFill(); bangs.fill()
        outline.setStroke(); bangs.lineWidth = 5.5; bangs.stroke()

        // Princess Crown
        let crown = UIBezierPath()
        crown.move(to: CGPoint(x: 78, y: 74))
        crown.addLine(to: CGPoint(x: 70, y: 24))
        crown.addLine(to: CGPoint(x: 102, y: 48))
        crown.addLine(to: CGPoint(x: 128, y: 14))
        crown.addLine(to: CGPoint(x: 154, y: 48))
        crown.addLine(to: CGPoint(x: 186, y: 24))
        crown.addLine(to: CGPoint(x: 178, y: 74))
        crown.close()
        gold.setFill(); crown.fill()
        outline.setStroke(); crown.lineWidth = 6; crown.lineJoinStyle = .round; crown.stroke()

        // Crown jewels (pink center + blue side gems)
        pink.setFill()
        let centerGem = UIBezierPath(ovalIn: CGRect(x: 118, y: 46, width: 20, height: 20))
        centerGem.fill(); centerGem.lineWidth = 3.5; outline.setStroke(); centerGem.stroke()

        UIColor(red: 0.22, green: 0.66, blue: 1.0, alpha: 1).setFill()
        UIBezierPath(ovalIn: CGRect(x: 90, y: 52, width: 14, height: 14)).fill()
        UIBezierPath(ovalIn: CGRect(x: 152, y: 52, width: 14, height: 14)).fill()

        // Rosy cheeks
        pink.withAlphaComponent(0.35).setFill()
        UIBezierPath(ovalIn: CGRect(x: 62, y: 152, width: 28, height: 18)).fill()
        UIBezierPath(ovalIn: CGRect(x: 166, y: 152, width: 28, height: 18)).fill()

        // Expressive blue eyes
        for eyeX in [84.0, 146.0] {
            let eyeWhite = UIBezierPath(ovalIn: CGRect(x: eyeX, y: 112, width: 26, height: 34))
            UIColor.white.setFill(); eyeWhite.fill()
            outline.setStroke(); eyeWhite.lineWidth = 4; eyeWhite.stroke()

            let iris = UIBezierPath(ovalIn: CGRect(x: eyeX + 5, y: 118, width: 16, height: 22))
            UIColor(red: 0.16, green: 0.56, blue: 0.96, alpha: 1).setFill(); iris.fill()

            let pupil = UIBezierPath(ovalIn: CGRect(x: eyeX + 8, y: 122, width: 10, height: 14))
            outline.setFill(); pupil.fill()

            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(x: eyeX + 10, y: 121, width: 5, height: 5)).fill()
        }

        // Sweet pink smile
        let lips = UIBezierPath(ovalIn: CGRect(x: 110, y: 182, width: 36, height: 18))
        pink.setFill(); lips.fill()
        outline.setStroke(); lips.lineWidth = 3.5; lips.stroke()
    }

    private static func drawYoshiPortrait(cg: CGContext) {
        let outline = UIColor(red: 0.06, green: 0.07, blue: 0.11, alpha: 1)
        let green = UIColor(red: 0.28, green: 0.84, blue: 0.22, alpha: 1)
        let orange = UIColor(red: 1.00, green: 0.42, blue: 0.14, alpha: 1)

        // Orange crest spikes
        orange.setFill(); outline.setStroke()
        for (sx, sy) in [(94.0, 18.0), (128.0, 12.0), (162.0, 18.0)] {
            let spike = UIBezierPath(ovalIn: CGRect(x: sx - 16, y: sy, width: 32, height: 36))
            spike.fill(); spike.lineWidth = 5; spike.stroke()
        }

        // Tall iconic eye domes
        let eyeDomeL = UIBezierPath(ovalIn: CGRect(x: 68, y: 34, width: 64, height: 92))
        let eyeDomeR = UIBezierPath(ovalIn: CGRect(x: 124, y: 34, width: 64, height: 92))
        green.setFill()
        eyeDomeL.fill(); eyeDomeR.fill()
        outline.setStroke()
        eyeDomeL.lineWidth = 6.5; eyeDomeR.lineWidth = 6.5
        eyeDomeL.stroke(); eyeDomeR.stroke()

        // White cheeks & chin base
        let cheeks = UIBezierPath(ovalIn: CGRect(x: 30, y: 102, width: 196, height: 136))
        UIColor.white.setFill(); cheeks.fill()
        outline.setStroke(); cheeks.lineWidth = 7; cheeks.stroke()

        // Eyes inside domes
        for eyeX in [82.0, 144.0] {
            let eyeW = UIBezierPath(ovalIn: CGRect(x: eyeX, y: 48, width: 32, height: 52))
            UIColor.white.setFill(); eyeW.fill()
            outline.setStroke(); eyeW.lineWidth = 4.5; eyeW.stroke()

            let pupil = UIBezierPath(ovalIn: CGRect(x: eyeX + 9, y: 60, width: 15, height: 28))
            outline.setFill(); pupil.fill()

            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(x: eyeX + 12, y: 64, width: 6, height: 8)).fill()
        }

        // Big cheerful green snout bulb
        let snout = UIBezierPath(ovalIn: CGRect(x: 56, y: 94, width: 144, height: 104))
        green.setFill(); snout.fill()
        outline.setStroke(); snout.lineWidth = 6.5; snout.stroke()

        // Cute nostrils
        outline.setFill()
        UIBezierPath(ovalIn: CGRect(x: 104, y: 118, width: 10, height: 15)).fill()
        UIBezierPath(ovalIn: CGRect(x: 142, y: 118, width: 10, height: 15)).fill()

        // Big happy smile under snout
        let smile = UIBezierPath()
        smile.move(to: CGPoint(x: 78, y: 194))
        smile.addQuadCurve(to: CGPoint(x: 178, y: 194), controlPoint: CGPoint(x: 128, y: 226))
        outline.setStroke(); smile.lineWidth = 6; smile.lineCapStyle = .round; smile.stroke()
    }

    // MARK: - Shared Chop Timing & Hand Rig Helpers

    /// Shared 3-beat timber chop arc mapped from normalized progress `raw` in `[0, 1]`.
    /// Negative values represent brief overhead anticipation wind-up (`0..<0.16`),
    /// peaking at `1.0` on impact (`0.58`), followed by eased follow-through return (`0.58...1.0`).
    public static func chopSwingProgress(raw: Double) -> Double {
        let u = max(0.0, min(1.0, raw))
        if u < 0.16 {
            let a = u / 0.16
            return -(a * a) * 0.24
        } else if u < 0.58 {
            let k = (u - 0.16) / 0.42
            let snap = 1.0 - pow(1.0 - k, 3.0)
            return -0.24 + snap * 1.24
        } else {
            let r = (u - 0.58) / 0.42
            return 1.0 - (r * r) * 0.88
        }
    }

    /// Computes the front glove center in `drawFullBody`'s unscaled local coordinate space
    /// relative to the character's foot-ground origin `(0, 0)`.
    public static func choppingHandAnchor(
        for character: PlayableCharacter,
        actionProgress: Double,
        idleTime: Double,
        facingRight: Bool
    ) -> CGPoint {
        let clampedAction = max(0.0, min(1.0, actionProgress))
        let isSwinging = clampedAction > 0.0001 && clampedAction < 0.9999
        let pose: CharacterAnimPose = isSwinging ? .chopping : .idle
        let xform = computeBodyTransform(pose: pose, time: idleTime, velocityY: 0, clampedAction: clampedAction)
        let heightBoost: CGFloat = (character == .luigi) ? 5.5 : 0.0
        let idleBobY: CGFloat = (pose == .idle) ? CGFloat(sin(idleTime * 4.4) * 1.6) : 0.0
        let shoulder = CGPoint(x: 3, y: -35 - heightBoost + idleBobY)
        let armAngle = computeArmAngle(
            pose: pose,
            isFront: true,
            strideCycle: 0,
            actionProgress: clampedAction,
            time: idleTime
        )
        let gloveReach: CGFloat = 15.5
        let armPoint = CGPoint(
            x: shoulder.x + CGFloat(cos(armAngle)) * gloveReach,
            y: shoulder.y + CGFloat(sin(armAngle)) * gloveReach
        )
        let cosL = CGFloat(cos(xform.leanRad))
        let sinL = CGFloat(sin(xform.leanRad))
        let leanedX = armPoint.x * cosL - armPoint.y * sinL
        let leanedY = armPoint.x * sinL + armPoint.y * cosL
        let sign: CGFloat = facingRight ? 1.0 : -1.0
        return CGPoint(x: leanedX * sign * xform.stretchX, y: leanedY * xform.stretchY)
    }

    private struct BodyTransform {
        let stretchX: CGFloat
        let stretchY: CGFloat
        let leanRad: Double
        let celebHopY: CGFloat
    }

    private static func computeBodyTransform(
        pose: CharacterAnimPose,
        time: Double,
        velocityY: Double,
        clampedAction: Double
    ) -> BodyTransform {
        var stretchX: CGFloat = 1.0
        var stretchY: CGFloat = 1.0
        var leanRad: Double = 0.0
        var celebHopY: CGFloat = 0.0

        switch pose {
        case .squished:
            stretchX = 1.40
            stretchY = 0.24
        case .jumping:
            let vClamped = max(-1.8, min(2.0, velocityY))
            stretchY = CGFloat(1.0 + vClamped * 0.09)
            stretchX = CGFloat(pow(1.0 / max(0.70, Double(stretchY)), 0.68))
            leanRad = 0.09
        case .running:
            let bounce = abs(sin(time * 16.0))
            stretchY = CGFloat(0.94 + bounce * 0.11)
            stretchX = CGFloat(pow(1.0 / Double(stretchY), 0.70))
            leanRad = 0.15 + cos(time * 16.0) * 0.03
        case .pushing:
            let stride = abs(sin(time * 13.0))
            stretchY = CGFloat(0.93 + stride * 0.07)
            stretchX = CGFloat(pow(1.0 / Double(stretchY), 0.72))
            leanRad = 0.23
        case .chopping:
            let swing = chopSwingProgress(raw: clampedAction)
            let windUp = max(0.0, -swing / 0.24)
            let strike = max(0.0, swing)
            stretchX = CGFloat(1.0 - windUp * 0.05 + strike * 0.13)
            stretchY = CGFloat(1.0 + windUp * 0.05 - strike * 0.10)
            leanRad = -0.20 * windUp + strike * 0.34
        case .throwing:
            let toss = sin(clampedAction * .pi)
            stretchX = CGFloat(1.0 + toss * 0.12)
            stretchY = CGFloat(pow(1.0 / Double(stretchX), 0.72))
            leanRad = -0.12 + toss * 0.38
        case .celebrating:
            let hop = abs(sin(time * 9.5))
            celebHopY = -CGFloat(hop * 17.0)
            stretchY = CGFloat(0.91 + hop * 0.18)
            stretchX = CGFloat(pow(1.0 / Double(stretchY), 0.68))
            leanRad = sin(time * 4.75) * 0.06
        case .eliminated:
            let wobble = sin(time * 11.0)
            stretchX = CGFloat(1.06 + wobble * 0.025)
            stretchY = CGFloat(0.94 - wobble * 0.020)
            leanRad = wobble * 0.08
        case .idle:
            let breathe = sin(time * 4.2)
            stretchY = CGFloat(1.0 + breathe * 0.028)
            stretchX = CGFloat(pow(1.0 / Double(stretchY), 0.68))
        }

        return BodyTransform(stretchX: stretchX, stretchY: stretchY, leanRad: leanRad, celebHopY: celebHopY)
    }

    private static func computeArmAngle(
        pose: CharacterAnimPose,
        isFront: Bool,
        strideCycle: Double,
        actionProgress: Double,
        time: Double
    ) -> Double {
        switch pose {
        case .jumping:
            return isFront ? -2.25 : 0.75
        case .celebrating:
            let wave = sin(time * 12.0 + (isFront ? 0 : .pi)) * 0.25
            return isFront ? (-2.35 + wave) : (-2.05 - wave)
        case .pushing:
            return isFront ? (-0.15 + strideCycle * 0.12) : (0.12 - strideCycle * 0.12)
        case .throwing:
            let toss = sin(actionProgress * .pi)
            return isFront ? (-1.2 + toss * 1.45) : (0.9 - toss * 0.5)
        case .chopping:
            let swing = chopSwingProgress(raw: actionProgress)
            return isFront ? (-1.18 + swing * 1.98) : (0.52 - max(0.0, swing) * 0.38)
        case .running:
            return isFront ? (0.45 - strideCycle * 0.95) : (0.45 + strideCycle * 0.95)
        case .eliminated:
            let flail = sin(time * 24.0 + (isFront ? 0 : .pi)) * 0.65
            return -1.6 + flail
        case .squished:
            return isFront ? 0.2 : 2.9
        case .idle:
            let sway = sin(time * 4.4 + (isFront ? 0 : 0.6)) * 0.08
            return isFront ? (0.65 + sway) : (0.95 - sway)
        }
    }

    // MARK: - Articulated 120Hz Mario Party Full-Body Sprite

    /// Draws a richly shaded, articulated Mario Party character sprite centered at `footPoint.x`
    /// with feet resting at `footPoint.y`. Supports squash-and-stretch, height-scaled ground shadows,
    /// expressive faces, articulated limb cycles, and comedic dizzy/squished states.
    public static func drawFullBody(
        context: inout GraphicsContext,
        character: PlayableCharacter,
        footPoint: CGPoint,
        scale: CGFloat = 1.0,
        facingRight: Bool = true,
        pose: CharacterAnimPose = .idle,
        time: Double = 0.0,
        altitude: CGFloat = 0.0,
        velocityY: Double = 0.0,
        landingSquash: Double = 0.0,
        actionProgress: Double = 0.0,
        spinAngleRadians: Double = 0.0
    ) {
        guard scale > 0.001 else { return }
        let clampedAction = max(0.0, min(1.0, actionProgress))
        let clampedSquash = max(0.0, min(1.0, landingSquash))
        let outline = Color(red: 0.07, green: 0.08, blue: 0.13)

        // 1. Anchored Ground Shadow (scales and softens naturally with jump height!)
        if pose != .squished {
            let shadowY = footPoint.y + max(0, altitude)
            let altRatio = min(1.0, max(0.0, Double(altitude) / 140.0))
            let shadowW = 40.0 * scale * CGFloat(1.0 - altRatio * 0.48)
            let shadowH = 11.0 * scale * CGFloat(1.0 - altRatio * 0.42)
            let shadowAlpha = 0.34 * (1.0 - altRatio * 0.55)
            context.fill(
                Path(ellipseIn: CGRect(x: footPoint.x - shadowW * 0.5, y: shadowY - shadowH * 0.45, width: shadowW, height: shadowH)),
                with: .color(Color.black.opacity(shadowAlpha))
            )
        }

        // 2. Volume-Preserving Squash-and-Stretch + Anticipation / Lean Computation
        let baseTransform = computeBodyTransform(pose: pose, time: time, velocityY: velocityY, clampedAction: clampedAction)
        var stretchX = baseTransform.stretchX
        var stretchY = baseTransform.stretchY
        let leanRad = baseTransform.leanRad
        let celebHopY = baseTransform.celebHopY

        // Apply elastic landing squash on top when touching down
        if clampedSquash > 0.005 && pose != .squished {
            let s = CGFloat(clampedSquash)
            stretchX *= (1.0 + 0.22 * s)
            stretchY *= (1.0 - 0.19 * s)
        }

        var ctx = context
        ctx.translateBy(x: footPoint.x, y: footPoint.y + celebHopY * scale)
        if abs(spinAngleRadians) > 0.001 {
            ctx.translateBy(x: 0, y: -36 * scale)
            ctx.rotate(by: .radians(spinAngleRadians))
            ctx.translateBy(x: 0, y: 36 * scale)
        }
        ctx.scaleBy(x: (facingRight ? 1.0 : -1.0) * scale * stretchX, y: scale * stretchY)
        if abs(leanRad) > 0.001 {
            ctx.rotate(by: .radians(leanRad))
        }

        let isMoving = (pose == .running || pose == .pushing)
        let strideCycle = isMoving ? sin(time * (pose == .running ? 16.5 : 13.0)) : 0.0
        let strideLift = isMoving ? max(0.0, cos(time * (pose == .running ? 16.5 : 13.0))) : 0.0
        let backLift = isMoving ? max(0.0, -cos(time * (pose == .running ? 16.5 : 13.0))) : 0.0
        let idleBobY: CGFloat = (pose == .idle) ? CGFloat(sin(time * 4.4) * 1.6) : (isMoving ? -CGFloat(abs(strideCycle) * 3.0) : 0.0)
        let heightBoost: CGFloat = (character == .luigi) ? 5.5 : 0.0
        let gloveColor: Color = (character == .yoshi) ? character.primaryColor : .white
        let bootColor: Color = (character == .yoshi)
            ? Color(red: 0.94, green: 0.28, blue: 0.16)
            : (character == .peach ? Color(red: 0.96, green: 0.34, blue: 0.64) : Color(red: 0.44, green: 0.22, blue: 0.09))

        // 3. BACK ARM (drawn behind torso for crisp depth!)
        drawArticulatedArm(
            ctx: &ctx,
            shoulder: CGPoint(x: -7, y: -35 - heightBoost + idleBobY),
            pose: pose,
            isFront: false,
            strideCycle: strideCycle,
            actionProgress: clampedAction,
            time: time,
            sleeveColor: sleeveColor(for: character),
            gloveColor: gloveColor,
            hasGloveCuff: character != .yoshi,
            outline: outline
        )

        // 4. BACK LEG + BOOT (classic Mario jump rear knee kick or Yoshi flutter!)
        let backFootOffset: CGPoint
        let backFootRot: Double
        if pose == .jumping {
            let flutter = (character == .yoshi || character == .luigi) ? sin(time * 28.0) * 5.0 : 0.0
            backFootOffset = CGPoint(x: -14 + CGFloat(flutter * 0.4), y: -6 - CGFloat(abs(flutter)))
            backFootRot = 0.42
        } else if pose == .eliminated {
            backFootOffset = CGPoint(x: -14, y: -7 + CGFloat(sin(time * 20.0) * 3.0))
            backFootRot = 0.5
        } else {
            backFootOffset = CGPoint(x: -9 - CGFloat(strideCycle) * 9.0, y: -CGFloat(backLift) * 6.5)
            backFootRot = strideCycle * 0.35
        }
        drawBoot(ctx: &ctx, pos: backFootOffset, rotation: backFootRot, color: bootColor.opacity(0.86), outline: outline)

        // 5. FRONT LEG + BOOT
        let frontFootOffset: CGPoint
        let frontFootRot: Double
        if pose == .jumping {
            let flutter = (character == .yoshi || character == .luigi) ? -sin(time * 28.0) * 5.0 : 0.0
            frontFootOffset = CGPoint(x: 9 + CGFloat(flutter * 0.4), y: -10 - CGFloat(abs(flutter)))
            frontFootRot = -0.35
        } else if pose == .eliminated {
            frontFootOffset = CGPoint(x: 11, y: -9 - CGFloat(sin(time * 20.0) * 3.0))
            frontFootRot = -0.45
        } else {
            frontFootOffset = CGPoint(x: 5 + CGFloat(strideCycle) * 9.5, y: -CGFloat(strideLift) * 7.5)
            frontFootRot = -strideCycle * 0.35
        }
        drawBoot(ctx: &ctx, pos: frontFootOffset, rotation: frontFootRot, color: bootColor, outline: outline)

        // 6. BODY / OUTFIT (Cel-shaded!)
        switch character {
        case .mario, .luigi:
            let shirt = character.primaryColor
            let overall = character.accentColor
            let torso = CGRect(x: -15.5, y: -43 - heightBoost + idleBobY, width: 31, height: 33 + heightBoost)
            ctx.fill(
                Path(roundedRect: torso, cornerRadius: 10),
                with: .linearGradient(
                    Gradient(colors: [shirt, shirt.opacity(0.82)]),
                    startPoint: CGPoint(x: torso.minX, y: torso.minY),
                    endPoint: CGPoint(x: torso.maxX, y: torso.maxY)
                )
            )
            // Denim Overalls with rounded hip flare + crisp straps
            let bib = CGRect(x: -12.5, y: -31 - heightBoost + idleBobY, width: 25, height: 22 + heightBoost)
            ctx.fill(
                Path(roundedRect: bib, cornerRadius: 7),
                with: .linearGradient(
                    Gradient(colors: [overall, Color(red: 0.08, green: 0.22, blue: 0.56)]),
                    startPoint: CGPoint(x: bib.minX, y: bib.minY),
                    endPoint: CGPoint(x: bib.maxX, y: bib.maxY)
                )
            )
            // Overall Straps
            ctx.fill(Path(roundedRect: CGRect(x: -9.5, y: -41 - heightBoost + idleBobY, width: 5, height: 13), cornerRadius: 2), with: .color(overall))
            ctx.fill(Path(roundedRect: CGRect(x: 4.5, y: -41 - heightBoost + idleBobY, width: 5, height: 13), cornerRadius: 2), with: .color(overall))
            // Gleaming Gold Buttons
            for bx in [-9.5, 4.5] as [CGFloat] {
                let btn = CGRect(x: bx, y: -30 - heightBoost + idleBobY, width: 5.5, height: 5.5)
                ctx.fill(Path(ellipseIn: btn), with: .color(Color(red: 1.0, green: 0.86, blue: 0.20)))
                ctx.stroke(Path(ellipseIn: btn), with: .color(outline), lineWidth: 1.1)
            }
            ctx.stroke(Path(roundedRect: torso, cornerRadius: 10), with: .color(outline), lineWidth: 2.3)

        case .peach:
            // Billowing Royal Pink Gown (hem sways softly with stride or jump!)
            let hemSway: CGFloat = isMoving ? CGFloat(sin(time * 16.0) * 3.5) : (pose == .jumping ? 4.0 : 0.0)
            var gown = Path()
            gown.move(to: CGPoint(x: -10, y: -43 + idleBobY))
            gown.addLine(to: CGPoint(x: 10, y: -43 + idleBobY))
            gown.addQuadCurve(to: CGPoint(x: 23 + hemSway, y: -7 + idleBobY), control: CGPoint(x: 19, y: -24 + idleBobY))
            gown.addQuadCurve(to: CGPoint(x: -23 + hemSway * 0.5, y: -7 + idleBobY), control: CGPoint(x: 0, y: -3 + idleBobY))
            gown.addQuadCurve(to: CGPoint(x: -10, y: -43 + idleBobY), control: CGPoint(x: -18, y: -24 + idleBobY))
            gown.closeSubpath()
            ctx.fill(
                gown,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 1.0, green: 0.62, blue: 0.82),
                        Color(red: 0.98, green: 0.42, blue: 0.70),
                        Color(red: 0.86, green: 0.28, blue: 0.58)
                    ]),
                    startPoint: CGPoint(x: -14, y: -43),
                    endPoint: CGPoint(x: 18, y: -6)
                )
            )
            // Lighter pink scalloped pannier peplum + hem ruffle
            var peplum = Path()
            peplum.move(to: CGPoint(x: -13, y: -28 + idleBobY))
            peplum.addQuadCurve(to: CGPoint(x: 13, y: -28 + idleBobY), control: CGPoint(x: 0, y: -17 + idleBobY))
            ctx.stroke(peplum, with: .color(Color(red: 1.0, green: 0.78, blue: 0.90)), lineWidth: 3)
            ctx.stroke(gown, with: .color(outline), lineWidth: 2.3)
            // Sapphire Chest Brooch with gold trim
            let brooch = CGRect(x: -4.5, y: -39 + idleBobY, width: 9, height: 9)
            ctx.fill(Path(ellipseIn: brooch), with: .color(Color(red: 0.22, green: 0.74, blue: 1.0)))
            ctx.stroke(Path(ellipseIn: brooch), with: .color(Color(red: 1.0, green: 0.84, blue: 0.24)), lineWidth: 1.8)

        case .yoshi:
            // Wagging Yoshi Tail!
            let tailWag = CGFloat(sin(time * (isMoving ? 20.0 : 8.0)) * 3.5)
            var tail = Path()
            tail.move(to: CGPoint(x: -12, y: -16 + idleBobY))
            tail.addQuadCurve(to: CGPoint(x: -28, y: -20 + idleBobY + tailWag), control: CGPoint(x: -21, y: -13 + idleBobY))
            tail.addQuadCurve(to: CGPoint(x: -12, y: -27 + idleBobY), control: CGPoint(x: -20, y: -25 + idleBobY))
            tail.closeSubpath()
            ctx.fill(tail, with: .color(character.primaryColor))
            ctx.stroke(tail, with: .color(outline), lineWidth: 2.0)

            // Red Yoshi Saddle Shell with white rim
            let saddle = CGRect(x: -19, y: -37 + idleBobY, width: 14, height: 16)
            ctx.fill(Path(ellipseIn: saddle), with: .color(Color(red: 0.94, green: 0.22, blue: 0.16)))
            ctx.stroke(Path(ellipseIn: saddle), with: .color(.white), lineWidth: 2.0)
            ctx.stroke(Path(ellipseIn: saddle), with: .color(outline), lineWidth: 1.2)

            // Smooth Curved Green Body + White Belly
            let body = CGRect(x: -14.5, y: -41 + idleBobY, width: 29, height: 31)
            ctx.fill(
                Path(roundedRect: body, cornerRadius: 13),
                with: .linearGradient(
                    Gradient(colors: [Color(red: 0.42, green: 0.92, blue: 0.30), Color(red: 0.22, green: 0.72, blue: 0.16)]),
                    startPoint: CGPoint(x: body.minX, y: body.minY),
                    endPoint: CGPoint(x: body.maxX, y: body.maxY)
                )
            )
            ctx.fill(Path(ellipseIn: CGRect(x: -3, y: -35 + idleBobY, width: 17, height: 23)), with: .color(.white))
            ctx.stroke(Path(roundedRect: body, cornerRadius: 13), with: .color(outline), lineWidth: 2.3)
        }

        // 7. HEAD + EXPRESSIVE FACE (periodic natural blink, chop effort squint, happy crescent, secondary cap/hair lag)
        let headTopY = -75 - heightBoost + idleBobY
        let isDizzy = (pose == .eliminated || pose == .squished)
        let isExcited = (pose == .jumping)
        let isHappy = (pose == .celebrating)
        let isEffort = (pose == .chopping && clampedAction >= 0.20 && clampedAction <= 0.62)
        let charBlinkPhaseOffset: Double = {
            switch character {
            case .mario: return 0.0
            case .luigi: return 0.85
            case .peach: return 1.70
            case .yoshi: return 2.55
            }
        }()
        let blinkCycle = (time + charBlinkPhaseOffset).truncatingRemainder(dividingBy: 3.4)
        let isBlinking = !isDizzy && !isHappy && !isEffort && time > 0.01 && blinkCycle > 3.24 && blinkCycle < 3.37
        let capLagX: CGFloat = isMoving ? CGFloat(-strideCycle * 1.4) : (pose == .chopping ? CGFloat(-sin(clampedAction * .pi) * 1.8) : 0)
        let capLagY: CGFloat = (pose == .jumping && velocityY < 0) ? -1.4 : (pose == .celebrating ? CGFloat(-abs(sin(time * 9.5 - 0.4)) * 1.6) : 0)

        switch character {
        case .mario, .luigi:
            // Hair back puff with soft shading
            let backHairRect = CGRect(x: -19, y: headTopY + 6, width: 15, height: 17)
            ctx.fill(Path(ellipseIn: backHairRect), with: .color(Color(red: 0.34, green: 0.18, blue: 0.08)))
            ctx.stroke(Path(ellipseIn: backHairRect), with: .color(outline), lineWidth: 1.4)
            let head = CGRect(x: -15, y: headTopY, width: 30, height: 30)
            ctx.fill(
                Path(ellipseIn: head),
                with: .radialGradient(
                    Gradient(colors: [Color(red: 1.0, green: 0.92, blue: 0.82), Color(red: 0.96, green: 0.76, blue: 0.58)]),
                    center: CGPoint(x: 4, y: headTopY + 11),
                    startRadius: 2,
                    endRadius: 20
                )
            )
            // Soft rosy cheek blush
            ctx.fill(Path(ellipseIn: CGRect(x: 0.5, y: headTopY + 18, width: 6.5, height: 4.0)), with: .color(Color(red: 1.0, green: 0.42, blue: 0.38).opacity(0.32)))
            ctx.stroke(Path(ellipseIn: head), with: .color(outline), lineWidth: 2.3)

            // Signature Cap with secondary lag, radial specular dome highlight & white emblem!
            let capDome = CGRect(x: -17 + capLagX, y: headTopY - 8 + capLagY, width: 34, height: 17)
            ctx.fill(
                Path(roundedRect: capDome, cornerRadius: 8),
                with: .linearGradient(
                    Gradient(colors: [character.primaryColor, character.primaryColor.opacity(0.76)]),
                    startPoint: CGPoint(x: capDome.minX, y: capDome.minY),
                    endPoint: CGPoint(x: capDome.maxX, y: capDome.maxY)
                )
            )
            ctx.fill(Path(ellipseIn: CGRect(x: -12 + capLagX, y: headTopY - 6.5 + capLagY, width: 14, height: 5.5)), with: .color(Color.white.opacity(0.38)))
            let brim = CGRect(x: -2 + capLagX, y: headTopY + 3 + capLagY, width: 24, height: 6.5)
            ctx.fill(Path(roundedRect: brim, cornerRadius: 3.2), with: .color(character.primaryColor))
            ctx.fill(Path(roundedRect: CGRect(x: 1 + capLagX, y: headTopY + 3.8 + capLagY, width: 16, height: 2.0), cornerRadius: 1), with: .color(Color.white.opacity(0.28)))
            ctx.stroke(Path(roundedRect: capDome, cornerRadius: 8), with: .color(outline), lineWidth: 2.1)
            ctx.stroke(Path(roundedRect: brim, cornerRadius: 3.2), with: .color(outline), lineWidth: 1.8)
            let emblemRect = CGRect(x: 4 + capLagX, y: headTopY - 5.5 + capLagY, width: 9.5, height: 8.5)
            ctx.fill(Path(ellipseIn: emblemRect), with: .color(.white))
            ctx.stroke(Path(ellipseIn: emblemRect), with: .color(outline), lineWidth: 1.0)
            var emblemTextCtx = ctx
            emblemTextCtx.translateBy(x: emblemRect.midX, y: emblemRect.midY)
            if !facingRight {
                emblemTextCtx.scaleBy(x: -1.0, y: 1.0)
            }
            let badgeGlyph = Text(character.badgeLetter)
                .font(.system(size: 6.2, weight: .black))
                .foregroundStyle(character.primaryColor)
            emblemTextCtx.draw(badgeGlyph, at: .zero)

            // Expressive Eyebrow + Eye (blink, chop effort, happy crescent, dizzy X)
            var brow = Path()
            let browY = headTopY + (isEffort ? 10.0 : (isExcited || isHappy ? 7.5 : 8.8))
            brow.move(to: CGPoint(x: 3.2, y: browY + (isEffort ? -1.2 : 0.4)))
            brow.addLine(to: CGPoint(x: 10.5, y: browY + (isEffort ? 1.5 : -0.6)))
            ctx.stroke(brow, with: .color(Color(red: 0.24, green: 0.12, blue: 0.05)), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))

            drawExpressiveEye(
                ctx: &ctx,
                center: CGPoint(x: 7, y: headTopY + 14),
                isDizzy: isDizzy,
                isExcited: isExcited,
                isHappy: isHappy,
                isBlinking: isBlinking,
                isEffort: isEffort,
                outline: outline
            )

            // Cheerful peeking smile under mustache when happy/running/idle
            if isHappy || isExcited {
                ctx.fill(Path(ellipseIn: CGRect(x: 5, y: headTopY + 23.5, width: 7.5, height: 4.5)), with: .color(Color(red: 0.58, green: 0.12, blue: 0.16)))
            }

            // Sculpted Mustache + Glossy Nose
            let stacheRect = CGRect(x: 3, y: headTopY + 19.5, width: 15.5, height: 5.8)
            ctx.fill(Path(roundedRect: stacheRect, cornerRadius: 2.9), with: .color(Color(red: 0.16, green: 0.08, blue: 0.04)))
            ctx.fill(Path(roundedRect: CGRect(x: 5, y: headTopY + 20.4, width: 9, height: 1.6), cornerRadius: 0.8), with: .color(Color(red: 0.56, green: 0.36, blue: 0.22).opacity(0.42)))
            let nose = CGRect(x: 9, y: headTopY + 13.5, width: 10.5, height: 8.2)
            ctx.fill(
                Path(ellipseIn: nose),
                with: .radialGradient(
                    Gradient(colors: [Color(red: 1.0, green: 0.92, blue: 0.84), Color(red: 0.94, green: 0.68, blue: 0.50)]),
                    center: CGPoint(x: 13, y: headTopY + 16),
                    startRadius: 0.8,
                    endRadius: 6.5
                )
            )
            ctx.fill(Path(ellipseIn: CGRect(x: 11.2, y: headTopY + 15.0, width: 3.6, height: 2.2)), with: .color(Color.white.opacity(0.55)))
            ctx.stroke(Path(ellipseIn: nose), with: .color(outline), lineWidth: 1.6)

        case .peach:
            // Springy Flowing Blonde Hair (secondary lag on running, jumping, chopping & celebrating!)
            let hairLift: CGFloat = (pose == .jumping)
                ? -5.5
                : (isMoving ? CGFloat(sin(time * 16.0 - 0.85) * 3.4) : (pose == .chopping ? CGFloat(-sin(clampedAction * .pi) * 4.2) : CGFloat(sin(time * 4.2 - 0.6) * 0.9)))
            let hairBack = CGRect(x: -23, y: headTopY - 2 + hairLift, width: 37, height: 39)
            ctx.fill(
                Path(ellipseIn: hairBack),
                with: .linearGradient(
                    Gradient(colors: [Color(red: 1.0, green: 0.90, blue: 0.38), Color(red: 0.88, green: 0.64, blue: 0.14)]),
                    startPoint: CGPoint(x: hairBack.minX, y: hairBack.minY),
                    endPoint: CGPoint(x: hairBack.maxX, y: hairBack.maxY)
                )
            )
            ctx.fill(Path(ellipseIn: CGRect(x: -18, y: headTopY + 3 + hairLift, width: 11, height: 18)), with: .color(Color.white.opacity(0.28)))
            ctx.stroke(Path(ellipseIn: hairBack), with: .color(outline), lineWidth: 2.0)

            let head = CGRect(x: -14, y: headTopY + 1, width: 28, height: 28)
            ctx.fill(
                Path(ellipseIn: head),
                with: .radialGradient(
                    Gradient(colors: [Color(red: 1.0, green: 0.94, blue: 0.89), Color(red: 0.96, green: 0.78, blue: 0.68)]),
                    center: CGPoint(x: 4, y: headTopY + 11),
                    startRadius: 2,
                    endRadius: 19
                )
            )
            ctx.stroke(Path(ellipseIn: head), with: .color(outline), lineWidth: 2.2)

            // Rosy cheek + gleaming sapphire earring + sculpted side bangs
            ctx.fill(Path(ellipseIn: CGRect(x: 2, y: headTopY + 18, width: 7.5, height: 4.5)), with: .color(Color(red: 1.0, green: 0.42, blue: 0.68).opacity(0.38)))
            ctx.fill(Path(ellipseIn: CGRect(x: -6, y: headTopY + 19, width: 5.5, height: 5.5)), with: .color(Color(red: 0.20, green: 0.72, blue: 1.0)))
            ctx.fill(Path(ellipseIn: CGRect(x: -14, y: headTopY + 1, width: 17, height: 11.5)), with: .color(Color(red: 1.0, green: 0.88, blue: 0.34)))
            ctx.fill(Path(ellipseIn: CGRect(x: -10, y: headTopY + 3, width: 9, height: 3.5)), with: .color(Color.white.opacity(0.38)))

            // Gleaming Royal Gold Crown with metallic gradient & ruby gem
            var crown = Path()
            crown.move(to: CGPoint(x: -9 + capLagX * 0.6, y: headTopY + 2 + capLagY))
            crown.addLine(to: CGPoint(x: -11 + capLagX * 0.6, y: headTopY - 10 + capLagY))
            crown.addLine(to: CGPoint(x: -3 + capLagX * 0.6, y: headTopY - 4 + capLagY))
            crown.addLine(to: CGPoint(x: 0 + capLagX * 0.6, y: headTopY - 14 + capLagY))
            crown.addLine(to: CGPoint(x: 3 + capLagX * 0.6, y: headTopY - 4 + capLagY))
            crown.addLine(to: CGPoint(x: 11 + capLagX * 0.6, y: headTopY - 10 + capLagY))
            crown.addLine(to: CGPoint(x: 9 + capLagX * 0.6, y: headTopY + 2 + capLagY))
            crown.closeSubpath()
            ctx.fill(
                crown,
                with: .linearGradient(
                    Gradient(colors: [Color(red: 1.0, green: 0.94, blue: 0.46), Color(red: 0.88, green: 0.60, blue: 0.08)]),
                    startPoint: CGPoint(x: -10, y: headTopY - 14),
                    endPoint: CGPoint(x: 10, y: headTopY + 2)
                )
            )
            ctx.stroke(crown, with: .color(outline), lineWidth: 1.8)
            ctx.fill(Path(ellipseIn: CGRect(x: -2.2 + capLagX * 0.6, y: headTopY - 5.2 + capLagY, width: 4.4, height: 4.6)), with: .color(Color(red: 0.96, green: 0.24, blue: 0.56)))

            drawExpressiveEye(
                ctx: &ctx,
                center: CGPoint(x: 6.5, y: headTopY + 14),
                isDizzy: isDizzy,
                isExcited: isExcited,
                isHappy: isHappy,
                isBlinking: isBlinking,
                isEffort: isEffort,
                outline: outline
            )
            // Sweet rose smile
            ctx.fill(Path(ellipseIn: CGRect(x: 5.5, y: headTopY + 22, width: 5.8, height: isHappy ? 4.2 : 2.8)), with: .color(Color(red: 0.96, green: 0.34, blue: 0.62)))

        case .yoshi:
            // Orange Crest Spikes with subtle bounce lag
            let spikePositions: [(CGFloat, CGFloat)] = [(-18.0, headTopY - 3), (-20.0, headTopY + 7), (-19.0, headTopY + 17)]
            for (idx, pos) in spikePositions.enumerated() {
                let (sx, sy) = pos
                let lag = capLagX * 0.55 - CGFloat(idx) * 0.2
                let sp = CGRect(x: sx + lag, y: sy + capLagY * 0.5, width: 10.5, height: 10.5)
                ctx.fill(
                    Path(ellipseIn: sp),
                    with: .radialGradient(
                        Gradient(colors: [Color(red: 1.0, green: 0.68, blue: 0.28), Color(red: 0.92, green: 0.28, blue: 0.08)]),
                        center: CGPoint(x: sp.midX - 1.5, y: sp.midY - 1.5),
                        startRadius: 0.5,
                        endRadius: 6.5
                    )
                )
                ctx.stroke(Path(ellipseIn: sp), with: .color(outline), lineWidth: 1.5)
            }
            // Far peeking eye dome edge for iconic dual-dome silhouette
            let farDome = CGRect(x: 0.5, y: headTopY - 8.5, width: 13.5, height: 18.0)
            ctx.fill(Path(ellipseIn: farDome), with: .color(Color(red: 0.22, green: 0.74, blue: 0.18)))
            ctx.stroke(Path(ellipseIn: farDome), with: .color(outline), lineWidth: 1.7)
            // Eye Dome + White Cheek + Glossy Green Snout
            ctx.fill(Path(ellipseIn: CGRect(x: -12, y: headTopY - 9, width: 21, height: 25)), with: .color(character.primaryColor))
            ctx.stroke(Path(ellipseIn: CGRect(x: -12, y: headTopY - 9, width: 21, height: 25)), with: .color(outline), lineWidth: 2.0)
            ctx.fill(Path(ellipseIn: CGRect(x: -12, y: headTopY + 8, width: 27, height: 20)), with: .color(.white))
            ctx.stroke(Path(ellipseIn: CGRect(x: -12, y: headTopY + 8, width: 27, height: 20)), with: .color(outline.opacity(0.65)), lineWidth: 1.4)
            // Cheerful tucked smile arc under snout
            var yoshiSmile = Path()
            yoshiSmile.move(to: CGPoint(x: 0.5, y: headTopY + 21.5))
            yoshiSmile.addQuadCurve(
                to: CGPoint(x: 11.8, y: headTopY + (isHappy ? 18.8 : 20.4)),
                control: CGPoint(x: 6.5, y: headTopY + (isHappy ? 25.6 : 24.0))
            )
            ctx.stroke(yoshiSmile, with: .color(outline.opacity(0.85)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            let snout = CGRect(x: 2, y: headTopY + 1, width: 23.5, height: 20.5)
            ctx.fill(
                Path(ellipseIn: snout),
                with: .radialGradient(
                    Gradient(colors: [Color(red: 0.56, green: 0.98, blue: 0.42), Color(red: 0.16, green: 0.68, blue: 0.14)]),
                    center: CGPoint(x: 10, y: headTopY + 6.5),
                    startRadius: 1,
                    endRadius: 15
                )
            )
            // Specular highlight bean on snout
            ctx.fill(Path(ellipseIn: CGRect(x: 7, y: headTopY + 4, width: 8.5, height: 4.2)), with: .color(Color.white.opacity(0.42)))
            ctx.stroke(Path(ellipseIn: snout), with: .color(outline), lineWidth: 2.1)
            ctx.fill(Path(ellipseIn: CGRect(x: 16, y: headTopY + 6, width: 3.5, height: 4.6)), with: .color(Color(red: 0.08, green: 0.30, blue: 0.09)))

            // Big Expressive Yoshi Eye (supports blink, happy crescent, effort squint, dizzy X!)
            let yoshiEye = CGRect(x: -3, y: headTopY - 6, width: 11, height: 15)
            ctx.fill(Path(ellipseIn: yoshiEye), with: .color(.white))
            ctx.stroke(Path(ellipseIn: yoshiEye), with: .color(outline), lineWidth: 1.7)
            if isDizzy {
                drawDizzyX(ctx: &ctx, center: CGPoint(x: 3, y: headTopY + 2), size: 3.5, color: outline)
            } else if isHappy {
                var arc = Path()
                arc.addArc(center: CGPoint(x: 3, y: headTopY + 4), radius: 3.5, startAngle: .degrees(195), endAngle: .degrees(345), clockwise: false)
                ctx.stroke(arc, with: .color(outline), style: StrokeStyle(lineWidth: 2.1, lineCap: .round))
            } else if isBlinking {
                var lid = Path()
                lid.move(to: CGPoint(x: -1, y: headTopY + 2))
                lid.addLine(to: CGPoint(x: 6.8, y: headTopY + 2))
                ctx.stroke(lid, with: .color(outline), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
            } else if isEffort {
                var sq = Path()
                sq.move(to: CGPoint(x: -0.5, y: headTopY - 0.5))
                sq.addLine(to: CGPoint(x: 6.2, y: headTopY + 2.2))
                sq.addLine(to: CGPoint(x: -0.5, y: headTopY + 4.8))
                ctx.stroke(sq, with: .color(outline), style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
            } else {
                ctx.fill(Path(ellipseIn: CGRect(x: 1.4, y: headTopY - 1.2, width: 5.8, height: 8.8)), with: .color(outline))
                ctx.fill(Path(ellipseIn: CGRect(x: 3.4, y: headTopY + 0.3, width: 2.4, height: 2.8)), with: .color(.white))
                ctx.fill(Path(ellipseIn: CGRect(x: 2.0, y: headTopY + 4.8, width: 1.4, height: 1.5)), with: .color(.white.opacity(0.75)))
            }
        }

        // 8. FRONT ARM (drawn in front of torso & head!)
        drawArticulatedArm(
            ctx: &ctx,
            shoulder: CGPoint(x: 3, y: -35 - heightBoost + idleBobY),
            pose: pose,
            isFront: true,
            strideCycle: strideCycle,
            actionProgress: clampedAction,
            time: time,
            sleeveColor: sleeveColor(for: character),
            gloveColor: gloveColor,
            hasGloveCuff: character != .yoshi,
            outline: outline
        )

        // 9. Orbiting Golden 5-Point Dizzy Stars drawn outside the squash matrix so they stay crisp!
        if isDizzy {
            var starCtx = context
            starCtx.translateBy(x: footPoint.x, y: footPoint.y + celebHopY * scale)
            starCtx.scaleBy(x: scale, y: scale)
            let starCenterY: CGFloat = (pose == .squished)
                ? -32.0
                : (headTopY * stretchY - 18.0)
            for i in 0..<3 {
                let a = time * 8.5 + Double(i) * (2.0 * .pi / 3.0)
                let sx = CGFloat(cos(a) * 19.0)
                let sy = starCenterY + CGFloat(sin(a) * 5.5)
                drawCartoonStar(
                    context: &starCtx,
                    center: CGPoint(x: sx, y: sy),
                    outerRadius: 5.5,
                    rotation: time * 5.0 + Double(i),
                    fill: Color(red: 1.0, green: 0.90, blue: 0.22),
                    stroke: outline
                )
            }
        }
    }

    // MARK: - Articulated Limb & Facial Helpers

    private static func sleeveColor(for character: PlayableCharacter) -> Color {
        switch character {
        case .mario, .luigi, .yoshi: return character.primaryColor
        case .peach: return Color(red: 1.0, green: 0.62, blue: 0.82)
        }
    }

    private static func drawBoot(
        ctx: inout GraphicsContext,
        pos: CGPoint,
        rotation: Double,
        color: Color,
        outline: Color
    ) {
        var bCtx = ctx
        bCtx.translateBy(x: pos.x, y: pos.y - 6)
        bCtx.rotate(by: .radians(rotation))
        let bootRect = CGRect(x: -7.5, y: -6, width: 17, height: 12)
        bCtx.fill(Path(roundedRect: bootRect, cornerRadius: 5.5), with: .color(color))
        // Sole highlight
        bCtx.fill(Path(roundedRect: CGRect(x: -6, y: 2.5, width: 14, height: 3), cornerRadius: 1.5), with: .color(Color.black.opacity(0.28)))
        bCtx.stroke(Path(roundedRect: bootRect, cornerRadius: 5.5), with: .color(outline), lineWidth: 2.0)
    }

    private static func drawArticulatedArm(
        ctx: inout GraphicsContext,
        shoulder: CGPoint,
        pose: CharacterAnimPose,
        isFront: Bool,
        strideCycle: Double,
        actionProgress: Double,
        time: Double,
        sleeveColor: Color,
        gloveColor: Color,
        hasGloveCuff: Bool,
        outline: Color
    ) {
        let angle = computeArmAngle(
            pose: pose,
            isFront: isFront,
            strideCycle: strideCycle,
            actionProgress: actionProgress,
            time: time
        )

        var aCtx = ctx
        aCtx.translateBy(x: shoulder.x, y: shoulder.y)
        aCtx.rotate(by: .radians(angle))
        if !isFront {
            aCtx.opacity = 0.88
        }

        // Upper arm sleeve
        let armRect = CGRect(x: -3, y: -4.5, width: 15, height: 9)
        aCtx.fill(Path(roundedRect: armRect, cornerRadius: 4.5), with: .color(sleeveColor))
        aCtx.stroke(Path(roundedRect: armRect, cornerRadius: 4.5), with: .color(outline), lineWidth: 1.8)

        if hasGloveCuff {
            let cuffRect = CGRect(x: 7.2, y: -5.8, width: 3.8, height: 11.6)
            aCtx.fill(Path(roundedRect: cuffRect, cornerRadius: 1.8), with: .color(gloveColor))
            aCtx.stroke(Path(roundedRect: cuffRect, cornerRadius: 1.8), with: .color(outline.opacity(0.85)), lineWidth: 1.2)
        }

        // Puffy Cartoon Glove with subtle rim light
        let gloveRect = CGRect(x: 9, y: -6.5, width: 13, height: 13)
        aCtx.fill(Path(ellipseIn: gloveRect), with: .color(gloveColor))
        aCtx.fill(
            Path(ellipseIn: CGRect(x: 11.2, y: -4.8, width: 6.4, height: 3.4)),
            with: .color(Color.white.opacity(hasGloveCuff ? 0.65 : 0.36))
        )
        aCtx.stroke(Path(ellipseIn: gloveRect), with: .color(outline), lineWidth: 1.9)
    }

    private static func drawExpressiveEye(
        ctx: inout GraphicsContext,
        center: CGPoint,
        isDizzy: Bool,
        isExcited: Bool,
        isHappy: Bool = false,
        isBlinking: Bool = false,
        isEffort: Bool = false,
        outline: Color
    ) {
        if isDizzy {
            drawDizzyX(ctx: &ctx, center: center, size: 3.5, color: outline)
            return
        }
        if isHappy {
            var arc = Path()
            arc.addArc(center: CGPoint(x: center.x, y: center.y + 1.5), radius: 3.4, startAngle: .degrees(195), endAngle: .degrees(345), clockwise: false)
            ctx.stroke(arc, with: .color(outline), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
            return
        }
        if isBlinking {
            var lid = Path()
            lid.move(to: CGPoint(x: center.x - 3.3, y: center.y + 0.6))
            lid.addLine(to: CGPoint(x: center.x + 3.3, y: center.y + 0.6))
            ctx.stroke(lid, with: .color(outline), style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
            return
        }
        if isEffort {
            var sq = Path()
            sq.move(to: CGPoint(x: center.x - 2.8, y: center.y - 2.4))
            sq.addLine(to: CGPoint(x: center.x + 2.8, y: center.y))
            sq.addLine(to: CGPoint(x: center.x - 2.8, y: center.y + 2.4))
            ctx.stroke(sq, with: .color(outline), style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
            return
        }
        let h: CGFloat = isExcited ? 9.6 : 8.2
        let eyeW = CGRect(x: center.x - 3.6, y: center.y - h * 0.5, width: 7.2, height: h)
        ctx.fill(Path(ellipseIn: eyeW), with: .color(.white))
        ctx.stroke(Path(ellipseIn: eyeW), with: .color(outline), lineWidth: 1.25)
        ctx.fill(Path(ellipseIn: CGRect(x: center.x - 1.5, y: center.y - 2.7, width: 4.2, height: 5.4)), with: .color(Color(red: 0.12, green: 0.52, blue: 0.96)))
        ctx.fill(Path(ellipseIn: CGRect(x: center.x - 0.5, y: center.y - 1.8, width: 2.5, height: 3.4)), with: .color(outline))
        ctx.fill(Path(ellipseIn: CGRect(x: center.x + 0.4, y: center.y - 2.3, width: 1.8, height: 2.0)), with: .color(.white))
        ctx.fill(Path(ellipseIn: CGRect(x: center.x - 0.8, y: center.y + 1.1, width: 1.1, height: 1.1)), with: .color(.white.opacity(0.75)))
    }

    private static func drawDizzyX(ctx: inout GraphicsContext, center: CGPoint, size: CGFloat, color: Color) {
        var xPath = Path()
        xPath.move(to: CGPoint(x: center.x - size, y: center.y - size))
        xPath.addLine(to: CGPoint(x: center.x + size, y: center.y + size))
        xPath.move(to: CGPoint(x: center.x + size, y: center.y - size))
        xPath.addLine(to: CGPoint(x: center.x - size, y: center.y + size))
        ctx.stroke(xPath, with: .color(color), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
    }

    // MARK: - Shared Volumetric Particle, Star, Smear & Confetti FX

    /// Draws a soft two-tone volumetric multi-lobe cartoon dust cloud puff.
    public static func drawDustPuff(
        context: inout GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        color: Color = .white,
        alpha: Double
    ) {
        guard alpha > 0.01, radius > 1 else { return }
        let lobes: [(CGFloat, CGFloat, CGFloat)] = [
            (-0.56, 0.14, 0.72),
            (0.0, -0.18, 0.94),
            (0.56, 0.14, 0.70)
        ]
        // Subtle cool underside volume shadow
        for (ox, oy, rf) in lobes {
            let r = radius * rf
            let rect = CGRect(
                x: center.x + ox * radius - r,
                y: center.y + oy * radius - r + radius * 0.14,
                width: r * 2,
                height: r * 2
            )
            context.fill(Path(ellipseIn: rect), with: .color(Color(red: 0.74, green: 0.80, blue: 0.88).opacity(alpha * 0.45)))
        }
        // Main sunlit lobes
        for (ox, oy, rf) in lobes {
            let r = radius * rf
            let rect = CGRect(
                x: center.x + ox * radius - r,
                y: center.y + oy * radius - r,
                width: r * 2,
                height: r * 2
            )
            context.fill(Path(ellipseIn: rect), with: .color(color.opacity(alpha)))
        }
    }

    /// Draws a bold-outlined glossy beveled 5-point cartoon star with specular highlight.
    public static func drawCartoonStar(
        context: inout GraphicsContext,
        center: CGPoint,
        outerRadius: CGFloat,
        rotation: Double = 0,
        fill: Color = Color(red: 1.0, green: 0.88, blue: 0.22),
        stroke: Color = Color(red: 0.18, green: 0.10, blue: 0.03)
    ) {
        var path = Path()
        let innerRadius = outerRadius * 0.46
        for i in 0..<10 {
            let angle = rotation + Double(i) * (.pi / 5.0) - (.pi / 2.0)
            let r = (i % 2 == 0) ? outerRadius : innerRadius
            let pt = CGPoint(
                x: center.x + CGFloat(cos(angle)) * r,
                y: center.y + CGFloat(sin(angle)) * r
            )
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        context.fill(
            path,
            with: .radialGradient(
                Gradient(colors: [Color.white.opacity(0.95), fill, Color(red: 0.90, green: 0.58, blue: 0.06)]),
                center: CGPoint(x: center.x - outerRadius * 0.22, y: center.y - outerRadius * 0.22),
                startRadius: 0.5,
                endRadius: outerRadius * 1.15
            )
        )
        context.stroke(path, with: .color(stroke), lineWidth: max(1.1, outerRadius * 0.20))
    }

    /// Draws tapered kinetic spark darts radiating around a soft glowing impact ring (zero harsh flat wedges).
    public static func drawImpactBurst(
        context: inout GraphicsContext,
        center: CGPoint,
        outerRadius: CGFloat,
        rays: Int = 8,
        rotation: Double = 0,
        fill: Color = .yellow,
        alpha: Double = 1.0
    ) {
        guard alpha > 0.01, outerRadius > 2 else { return }
        let ringR = outerRadius * 0.46
        let ringRect = CGRect(x: center.x - ringR, y: center.y - ringR, width: ringR * 2, height: ringR * 2)
        context.fill(
            Path(ellipseIn: ringRect),
            with: .radialGradient(
                Gradient(colors: [Color.white.opacity(alpha * 0.82), fill.opacity(alpha * 0.42), .clear]),
                center: center,
                startRadius: 0,
                endRadius: ringR
            )
        )
        let sparkCount = max(4, rays)
        for i in 0..<sparkCount {
            let a = rotation + Double(i) * (2.0 * .pi / Double(sparkCount))
            let innerR = outerRadius * (i % 2 == 0 ? 0.34 : 0.44)
            let tipR = outerRadius * (i % 2 == 0 ? 1.0 : 0.78)
            let halfSpread = 0.09
            var dart = Path()
            dart.move(to: CGPoint(x: center.x + CGFloat(cos(a)) * tipR, y: center.y + CGFloat(sin(a)) * tipR))
            dart.addLine(to: CGPoint(x: center.x + CGFloat(cos(a + halfSpread)) * innerR, y: center.y + CGFloat(sin(a + halfSpread)) * innerR))
            dart.addLine(to: CGPoint(x: center.x + CGFloat(cos(a)) * (innerR * 0.80), y: center.y + CGFloat(sin(a)) * (innerR * 0.80)))
            dart.addLine(to: CGPoint(x: center.x + CGFloat(cos(a - halfSpread)) * innerR, y: center.y + CGFloat(sin(a - halfSpread)) * innerR))
            dart.closeSubpath()
            context.fill(dart, with: .color(fill.opacity(alpha)))
        }
    }

    /// Draws a variable-width tapered crescent motion smear arc from `tailAngle` (razor tip) to `leadAngle` (thick bright edge).
    public static func drawMotionSmearArc(
        context: inout GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        tailAngle: Double,
        leadAngle: Double,
        maxThickness: CGFloat,
        outerColor: Color,
        coreColor: Color = .white,
        alpha: Double
    ) {
        guard alpha > 0.01, radius > 0.5, maxThickness > 0.1, abs(leadAngle - tailAngle) > 0.04 else { return }
        let steps = 14
        func buildCrescent(thickness: CGFloat) -> Path {
            var p = Path()
            for i in 0...steps {
                let u = Double(i) / Double(steps)
                let a = tailAngle + (leadAngle - tailAngle) * u
                let w = thickness * CGFloat(pow(u, 1.35))
                let rOut = radius + w * 0.55
                let pt = CGPoint(x: center.x + CGFloat(cos(a)) * rOut, y: center.y + CGFloat(sin(a)) * rOut)
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            for i in stride(from: steps, through: 0, by: -1) {
                let u = Double(i) / Double(steps)
                let a = tailAngle + (leadAngle - tailAngle) * u
                let w = thickness * CGFloat(pow(u, 1.35))
                let rIn = radius - w * 0.45
                p.addLine(to: CGPoint(x: center.x + CGFloat(cos(a)) * rIn, y: center.y + CGFloat(sin(a)) * rIn))
            }
            p.closeSubpath()
            return p
        }
        context.fill(buildCrescent(thickness: maxThickness), with: .color(outerColor.opacity(alpha * 0.62)))
        context.fill(buildCrescent(thickness: maxThickness * 0.44), with: .color(coreColor.opacity(alpha * 0.94)))
    }

    /// Deterministic festive rotating confetti burst for round reveals and podium celebrations.
    public static func drawConfettiBurst(
        context: inout GraphicsContext,
        origin: CGPoint,
        progress: Double,
        spreadRadius: CGFloat,
        count: Int = 14,
        seed: Int = 0
    ) {
        guard progress >= 0 && progress < 1.0 else { return }
        let palette: [Color] = [
            ArcadeTheme.gold,
            ArcadeTheme.coral,
            ArcadeTheme.sky,
            ArcadeTheme.mint,
            Color(hex: 0xFF79B8),
            .white
        ]
        let alpha = max(0.0, 1.0 - pow(progress, 1.85))
        for i in 0..<count {
            let h = Double((i &* 2654435761 ^ seed &* 2246822519) & 0xFFFF) / 65535.0
            let angle = (Double(i) / Double(count)) * 2.0 * .pi + h * 0.55
            let dist = spreadRadius * CGFloat(0.45 + h * 0.65) * CGFloat(1.0 - pow(1.0 - progress, 2.4))
            let px = origin.x + CGFloat(cos(angle)) * dist
            let py = origin.y + CGFloat(sin(angle)) * dist * 0.86 + CGFloat(progress * progress) * 44.0
            let spin = progress * (5.0 + h * 6.0) * (i % 2 == 0 ? 1.0 : -1.0)
            let flutter = CGFloat(0.35 + 0.65 * abs(cos(spin * 1.4)))
            var cCtx = context
            cCtx.translateBy(x: px, y: py)
            cCtx.rotate(by: .radians(spin))
            cCtx.scaleBy(x: 1.0, y: flutter)
            let rect = CGRect(x: -4.2, y: -2.2, width: 8.4, height: 4.4)
            cCtx.fill(Path(roundedRect: rect, cornerRadius: 1.4), with: .color(palette[i % palette.count].opacity(alpha)))
        }
    }
}
