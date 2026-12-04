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

        // 2. Mario Party Squash-and-Stretch + Body Lean Computation
        var stretchX: CGFloat = 1.0
        var stretchY: CGFloat = 1.0
        var leanRad: Double = 0.0
        var celebHopY: CGFloat = 0.0

        switch pose {
        case .squished:
            stretchX = 1.38
            stretchY = 0.24
        case .jumping:
            let vClamped = max(-1.8, min(2.0, velocityY))
            stretchY = CGFloat(1.0 + vClamped * 0.08)
            stretchX = CGFloat(1.0 - vClamped * 0.05)
            leanRad = 0.08
        case .running:
            let bounce = abs(sin(time * 16.0))
            stretchY = CGFloat(0.95 + bounce * 0.10)
            stretchX = CGFloat(1.04 - bounce * 0.07)
            leanRad = 0.14
        case .pushing:
            let stride = abs(sin(time * 13.0))
            stretchY = CGFloat(0.94 + stride * 0.06)
            stretchX = CGFloat(1.05 - stride * 0.04)
            leanRad = 0.22
        case .chopping:
            let hitPeak = sin(actionProgress * .pi)
            stretchX = CGFloat(1.0 + hitPeak * 0.12)
            stretchY = CGFloat(1.0 - hitPeak * 0.09)
            leanRad = -0.14 + hitPeak * 0.34
        case .throwing:
            let toss = sin(actionProgress * .pi)
            stretchX = CGFloat(1.0 + toss * 0.11)
            stretchY = CGFloat(1.0 - toss * 0.08)
            leanRad = -0.10 + toss * 0.36
        case .celebrating:
            let hop = abs(sin(time * 9.5))
            celebHopY = -CGFloat(hop * 16.0)
            stretchY = CGFloat(0.93 + hop * 0.16)
            stretchX = CGFloat(1.06 - hop * 0.10)
        case .eliminated:
            stretchX = 1.06
            stretchY = 0.94
        case .idle:
            let breathe = sin(time * 4.4)
            stretchY = CGFloat(1.0 + breathe * 0.025)
            stretchX = CGFloat(1.0 - breathe * 0.018)
        }

        // Apply elastic landing squash on top when touching down
        if landingSquash > 0.005 && pose != .squished {
            let s = CGFloat(landingSquash)
            stretchX *= (1.0 + 0.22 * s)
            stretchY *= (1.0 - 0.19 * s)
        }

        var ctx = context
        ctx.translateBy(x: footPoint.x, y: footPoint.y + celebHopY)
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
            actionProgress: actionProgress,
            time: time,
            sleeveColor: sleeveColor(for: character),
            gloveColor: gloveColor,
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
            gown.addQuadCurve(to: CGPoint(x: -23 + hemSway * 0.5, y: -7 + idleBobY), controlPoint: CGPoint(x: 0, y: -3 + idleBobY))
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
            peplum.addQuadCurve(to: CGPoint(x: 13, y: -28 + idleBobY), controlPoint: CGPoint(x: 0, y: -17 + idleBobY))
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
            tail.addQuadCurve(to: CGPoint(x: -28, y: -20 + idleBobY + tailWag), controlPoint: CGPoint(x: -21, y: -13 + idleBobY))
            tail.addQuadCurve(to: CGPoint(x: -12, y: -27 + idleBobY), controlPoint: CGPoint(x: -20, y: -25 + idleBobY))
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

        // 7. HEAD + EXPRESSIVE MARIO PARTY FACE
        let headTopY = -75 - heightBoost + idleBobY
        let isDizzy = (pose == .eliminated || pose == .squished)
        let isExcited = (pose == .jumping || pose == .celebrating)

        switch character {
        case .mario, .luigi:
            // Hair back puff
            ctx.fill(Path(ellipseIn: CGRect(x: -18, y: headTopY + 6, width: 14, height: 16)), with: .color(Color(red: 0.34, green: 0.18, blue: 0.08)))
            let head = CGRect(x: -15, y: headTopY, width: 30, height: 30)
            ctx.fill(
                Path(ellipseIn: head),
                with: .radialGradient(
                    Gradient(colors: [Color(red: 1.0, green: 0.88, blue: 0.76), Color(red: 0.96, green: 0.75, blue: 0.58)]),
                    center: CGPoint(x: 4, y: headTopY + 12),
                    startRadius: 2,
                    endRadius: 20
                )
            )
            ctx.stroke(Path(ellipseIn: head), with: .color(outline), lineWidth: 2.3)

            // Signature Cap with glossy highlight + White Emblem Circle!
            let capDome = CGRect(x: -17, y: headTopY - 8, width: 34, height: 17)
            ctx.fill(Path(roundedRect: capDome, cornerRadius: 8), with: .color(character.primaryColor))
            ctx.fill(Path(ellipseIn: CGRect(x: -11, y: headTopY - 6, width: 12, height: 5)), with: .color(Color.white.opacity(0.32)))
            // Visor brim sticking forward
            let brim = CGRect(x: -2, y: headTopY + 3, width: 24, height: 6.5)
            ctx.fill(Path(roundedRect: brim, cornerRadius: 3.2), with: .color(character.primaryColor))
            ctx.stroke(Path(roundedRect: capDome, cornerRadius: 8), with: .color(outline), lineWidth: 2.1)
            ctx.stroke(Path(roundedRect: brim, cornerRadius: 3.2), with: .color(outline), lineWidth: 1.8)
            // White cap emblem dot
            ctx.fill(Path(ellipseIn: CGRect(x: 4, y: headTopY - 5, width: 9, height: 8)), with: .color(.white))

            // Expressive Eye
            drawExpressiveEye(ctx: &ctx, center: CGPoint(x: 7, y: headTopY + 14), isDizzy: isDizzy, isExcited: isExcited, outline: outline)

            // Big Mustache + Nose
            ctx.fill(Path(roundedRect: CGRect(x: 3, y: headTopY + 20, width: 15, height: 5.5), cornerRadius: 2.8), with: .color(Color(red: 0.16, green: 0.08, blue: 0.04)))
            let nose = CGRect(x: 9, y: headTopY + 14, width: 10, height: 8)
            ctx.fill(Path(ellipseIn: nose), with: .color(Color(red: 1.0, green: 0.80, blue: 0.64)))
            ctx.stroke(Path(ellipseIn: nose), with: .color(outline), lineWidth: 1.6)

        case .peach:
            // Springy Flowing Blonde Hair (sways dynamically when running or jumping!)
            let hairLift: CGFloat = (pose == .jumping) ? -5.0 : (isMoving ? CGFloat(sin(time * 16.0 - 0.8) * 3.0) : 0.0)
            let hairBack = CGRect(x: -22, y: headTopY - 2 + hairLift, width: 36, height: 38)
            ctx.fill(
                Path(ellipseIn: hairBack),
                with: .linearGradient(
                    Gradient(colors: [Color(red: 1.0, green: 0.88, blue: 0.34), Color(red: 0.90, green: 0.68, blue: 0.16)]),
                    startPoint: CGPoint(x: hairBack.minX, y: hairBack.minY),
                    endPoint: CGPoint(x: hairBack.maxX, y: hairBack.maxY)
                )
            )
            ctx.stroke(Path(ellipseIn: hairBack), with: .color(outline), lineWidth: 2.0)

            let head = CGRect(x: -14, y: headTopY + 1, width: 28, height: 28)
            ctx.fill(Path(ellipseIn: head), with: .color(Color(red: 1.0, green: 0.87, blue: 0.78)))
            ctx.stroke(Path(ellipseIn: head), with: .color(outline), lineWidth: 2.2)

            // Rosy cheek + side bangs
            ctx.fill(Path(ellipseIn: CGRect(x: 2, y: headTopY + 18, width: 7, height: 4.5)), with: .color(Color.pink.opacity(0.35)))
            ctx.fill(Path(ellipseIn: CGRect(x: -14, y: headTopY + 1, width: 16, height: 11)), with: .color(Color(red: 1.0, green: 0.86, blue: 0.30)))

            // Gleaming Royal Gold Crown with Gems
            var crown = Path()
            crown.move(to: CGPoint(x: -9, y: headTopY + 2))
            crown.addLine(to: CGPoint(x: -11, y: headTopY - 10))
            crown.addLine(to: CGPoint(x: -3, y: headTopY - 4))
            crown.addLine(to: CGPoint(x: 0, y: headTopY - 14))
            crown.addLine(to: CGPoint(x: 3, y: headTopY - 4))
            crown.addLine(to: CGPoint(x: 11, y: headTopY - 10))
            crown.addLine(to: CGPoint(x: 9, y: headTopY + 2))
            crown.closeSubpath()
            ctx.fill(crown, with: .color(Color(red: 1.0, green: 0.84, blue: 0.18)))
            ctx.stroke(crown, with: .color(outline), lineWidth: 1.8)
            ctx.fill(Path(ellipseIn: CGRect(x: -2, y: headTopY - 5, width: 4, height: 4)), with: .color(.pink))

            drawExpressiveEye(ctx: &ctx, center: CGPoint(x: 6.5, y: headTopY + 14), isDizzy: isDizzy, isExcited: isExcited, outline: outline)

        case .yoshi:
            // Orange Crest Spikes
            for (sx, sy) in [(-18.0, headTopY - 3), (-20.0, headTopY + 7), (-19.0, headTopY + 17)] as [(CGFloat, CGFloat)] {
                let sp = CGRect(x: sx, y: sy, width: 10, height: 10)
                ctx.fill(Path(ellipseIn: sp), with: .color(Color(red: 1.0, green: 0.45, blue: 0.14)))
                ctx.stroke(Path(ellipseIn: sp), with: .color(outline), lineWidth: 1.5)
            }
            // Eye Dome + White Cheek + Glossy Green Snout
            ctx.fill(Path(ellipseIn: CGRect(x: -12, y: headTopY - 9, width: 21, height: 25)), with: .color(character.primaryColor))
            ctx.stroke(Path(ellipseIn: CGRect(x: -12, y: headTopY - 9, width: 21, height: 25)), with: .color(outline), lineWidth: 2.0)
            ctx.fill(Path(ellipseIn: CGRect(x: -12, y: headTopY + 8, width: 27, height: 20)), with: .color(.white))
            let snout = CGRect(x: 2, y: headTopY + 1, width: 23, height: 20)
            ctx.fill(
                Path(ellipseIn: snout),
                with: .radialGradient(
                    Gradient(colors: [Color(red: 0.48, green: 0.96, blue: 0.36), character.primaryColor]),
                    center: CGPoint(x: 11, y: headTopY + 7),
                    startRadius: 1,
                    endRadius: 14
                )
            )
            ctx.stroke(Path(ellipseIn: snout), with: .color(outline), lineWidth: 2.1)
            // Nostril
            ctx.fill(Path(ellipseIn: CGRect(x: 16, y: headTopY + 6, width: 3.5, height: 4.5)), with: .color(outline))

            // Big Yoshi Eye
            let yoshiEye = CGRect(x: -3, y: headTopY - 6, width: 11, height: 15)
            ctx.fill(Path(ellipseIn: yoshiEye), with: .color(.white))
            ctx.stroke(Path(ellipseIn: yoshiEye), with: .color(outline), lineWidth: 1.7)
            if isDizzy {
                drawDizzyX(ctx: &ctx, center: CGPoint(x: 3, y: headTopY + 2), size: 3.5, color: outline)
            } else {
                ctx.fill(Path(ellipseIn: CGRect(x: 1.5, y: headTopY - 1, width: 5.5, height: 8.5)), with: .color(outline))
                ctx.fill(Path(ellipseIn: CGRect(x: 3.5, y: headTopY + 0.5, width: 2.2, height: 2.6)), with: .color(.white))
            }
        }

        // 8. FRONT ARM (drawn in front of torso & head!)
        drawArticulatedArm(
            ctx: &ctx,
            shoulder: CGPoint(x: 3, y: -35 - heightBoost + idleBobY),
            pose: pose,
            isFront: true,
            strideCycle: strideCycle,
            actionProgress: actionProgress,
            time: time,
            sleeveColor: sleeveColor(for: character),
            gloveColor: gloveColor,
            outline: outline
        )

        // 9. Mario Party Orbiting Golden 5-Point Dizzy Stars (when eliminated or squished!)
        if isDizzy {
            let starCenterY = (pose == .squished) ? (headTopY - 30) : (headTopY - 18)
            for i in 0..<3 {
                let a = time * 8.5 + Double(i) * (2.0 * .pi / 3.0)
                let sx = CGFloat(cos(a) * 19.0)
                let sy = starCenterY + CGFloat(sin(a) * 5.5)
                drawCartoonStar(
                    context: &ctx,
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
        outline: Color
    ) {
        let angle: Double
        switch pose {
        case .jumping:
            // Classic Mario fist-up + counterbalance back arm!
            angle = isFront ? -2.25 : 0.75
        case .celebrating:
            let wave = sin(time * 12.0 + (isFront ? 0 : .pi)) * 0.25
            angle = isFront ? (-2.35 + wave) : (-2.05 - wave)
        case .pushing:
            angle = isFront ? (-0.15 + strideCycle * 0.12) : (0.12 - strideCycle * 0.12)
        case .throwing:
            let toss = sin(actionProgress * .pi)
            angle = isFront ? (-1.2 + toss * 1.45) : (0.9 - toss * 0.5)
        case .chopping:
            let chop = sin(actionProgress * .pi)
            angle = isFront ? (-1.65 + chop * 2.15) : (0.55 - chop * 0.4)
        case .running:
            angle = isFront ? (0.45 - strideCycle * 0.95) : (0.45 + strideCycle * 0.95)
        case .eliminated:
            let flail = sin(time * 24.0 + (isFront ? 0 : .pi)) * 0.65
            angle = -1.6 + flail
        case .squished:
            angle = isFront ? 0.2 : 2.9
        case .idle:
            let sway = sin(time * 4.4 + (isFront ? 0 : 0.6)) * 0.08
            angle = isFront ? (0.65 + sway) : (0.95 - sway)
        }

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

        // Puffy Cartoon Glove
        let gloveRect = CGRect(x: 9, y: -6.5, width: 13, height: 13)
        aCtx.fill(Path(ellipseIn: gloveRect), with: .color(gloveColor))
        aCtx.stroke(Path(ellipseIn: gloveRect), with: .color(outline), lineWidth: 1.9)
    }

    private static func drawExpressiveEye(
        ctx: inout GraphicsContext,
        center: CGPoint,
        isDizzy: Bool,
        isExcited: Bool,
        outline: Color
    ) {
        if isDizzy {
            drawDizzyX(ctx: &ctx, center: center, size: 3.5, color: outline)
            return
        }
        let h: CGFloat = isExcited ? 9.5 : 8.0
        let eyeW = CGRect(x: center.x - 3.5, y: center.y - h * 0.5, width: 7, height: h)
        ctx.fill(Path(ellipseIn: eyeW), with: .color(.white))
        ctx.stroke(Path(ellipseIn: eyeW), with: .color(outline), lineWidth: 1.2)
        ctx.fill(Path(ellipseIn: CGRect(x: center.x - 1.5, y: center.y - 2.6, width: 4.0, height: 5.2)), with: .color(Color(red: 0.12, green: 0.48, blue: 0.94)))
        ctx.fill(Path(ellipseIn: CGRect(x: center.x - 0.5, y: center.y - 1.8, width: 2.5, height: 3.4)), with: .color(outline))
        ctx.fill(Path(ellipseIn: CGRect(x: center.x + 0.4, y: center.y - 2.2, width: 1.6, height: 1.8)), with: .color(.white))
    }

    private static func drawDizzyX(ctx: inout GraphicsContext, center: CGPoint, size: CGFloat, color: Color) {
        var xPath = Path()
        xPath.move(to: CGPoint(x: center.x - size, y: center.y - size))
        xPath.addLine(to: CGPoint(x: center.x + size, y: center.y + size))
        xPath.move(to: CGPoint(x: center.x + size, y: center.y - size))
        xPath.addLine(to: CGPoint(x: center.x - size, y: center.y + size))
        ctx.stroke(xPath, with: .color(color), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
    }

    // MARK: - Shared Mario Party Cartoon Particle & Star FX

    /// Draws a classic Nintendo multi-lobe cartoon dust cloud puff.
    public static func drawDustPuff(
        context: inout GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        color: Color = .white,
        alpha: Double
    ) {
        guard alpha > 0.01, radius > 1 else { return }
        let lobes: [(CGFloat, CGFloat, CGFloat)] = [
            (-0.55, 0.12, 0.72),
            (0.0, -0.18, 0.92),
            (0.55, 0.14, 0.70)
        ]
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

    /// Draws a bold-outlined Mario Party 5-point cartoon star!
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
        context.fill(path, with: .color(fill))
        context.stroke(path, with: .color(stroke), lineWidth: max(1.2, outerRadius * 0.22))
    }

    /// Draws a crisp Mario Party comic impact starburst radiating from `center`.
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
        var path = Path()
        let innerRadius = outerRadius * 0.42
        for i in 0..<(rays * 2) {
            let a = rotation + Double(i) * (.pi / Double(rays))
            let r = (i % 2 == 0) ? outerRadius : innerRadius
            let pt = CGPoint(x: center.x + CGFloat(cos(a)) * r, y: center.y + CGFloat(sin(a)) * r)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        context.fill(path, with: .color(fill.opacity(alpha)))
    }
}
