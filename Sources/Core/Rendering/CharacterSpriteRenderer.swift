import SwiftUI
import UIKit

public enum CharacterAnimPose: Sendable, Equatable {
    case idle
    case running
    case jumping
    case pushing
    case eliminated
    case squished
}

/// Crisp vector procedural renderer for Mario, Luigi, Peach, and Yoshi.
/// Renders both 256x256 portrait sprites (UIImage) and animated 120Hz full-body Canvas sprites.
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

        // Expressive blue eyes + lashes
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

        // Orange crest spikes at top back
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

        // Big cheerful green snout bulb!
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

    // MARK: - Full-Body 120Hz Animated Sprite on SwiftUI Canvas

    /// Draws an animated full-body Mario, Luigi, Peach, or Yoshi centered horizontally at `footPoint.x`
    /// with feet resting at `footPoint.y`.
    public static func drawFullBody(
        context: inout GraphicsContext,
        character: PlayableCharacter,
        footPoint: CGPoint,
        scale: CGFloat = 1.0,
        facingRight: Bool = true,
        pose: CharacterAnimPose = .idle,
        time: Double = 0.0
    ) {
        var ctx = context
        ctx.translateBy(x: footPoint.x, y: footPoint.y)

        let scaleX: CGFloat = (facingRight ? 1.0 : -1.0) * scale
        let scaleY: CGFloat = (pose == .squished ? 0.28 : 1.0) * scale
        ctx.scaleBy(x: scaleX, y: scaleY)

        let outline = Color(red: 0.07, green: 0.08, blue: 0.12)
        let stridePhase = (pose == .running || pose == .pushing) ? sin(time * 16.0) : 0.0
        let bobY: CGFloat = (pose == .idle) ? CGFloat(sin(time * 4.5) * 1.8) : 0.0
        let heightBoost: CGFloat = (character == .luigi) ? 5.0 : 0.0

        // Soft ground shadow
        if pose != .jumping {
            ctx.fill(
                Path(ellipseIn: CGRect(x: -18, y: -5, width: 36, height: 10)),
                with: .color(Color.black.opacity(0.32))
            )
        }

        // Legs / Boots
        let leftFootX = -11.0 + CGFloat(stridePhase) * 6.0
        let rightFootX = 3.0 - CGFloat(stridePhase) * 6.0
        let bootColor: Color = (character == .yoshi)
            ? Color(red: 0.92, green: 0.24, blue: 0.18)
            : (character == .peach ? Color(red: 0.95, green: 0.34, blue: 0.62) : Color(red: 0.42, green: 0.22, blue: 0.09))

        ctx.fill(Path(roundedRect: CGRect(x: leftFootX - 6, y: -12, width: 15, height: 12), cornerRadius: 5), with: .color(bootColor))
        ctx.fill(Path(roundedRect: CGRect(x: rightFootX - 5, y: -12, width: 15, height: 12), cornerRadius: 5), with: .color(bootColor))

        // Body / Outfit
        switch character {
        case .mario, .luigi:
            let shirtColor = character.primaryColor
            let overallColor = character.accentColor
            let torso = CGRect(x: -15, y: -42 - heightBoost + bobY, width: 30, height: 32 + heightBoost)
            ctx.fill(Path(roundedRect: torso, cornerRadius: 9), with: .color(shirtColor))
            // Overalls bib
            let bib = CGRect(x: -12, y: -32 - heightBoost + bobY, width: 24, height: 22 + heightBoost)
            ctx.fill(Path(roundedRect: bib, cornerRadius: 6), with: .color(overallColor))
            // Gold overall buttons
            ctx.fill(Path(ellipseIn: CGRect(x: -8, y: -28 - heightBoost + bobY, width: 5, height: 5)), with: .color(.yellow))
            ctx.fill(Path(ellipseIn: CGRect(x: 3, y: -28 - heightBoost + bobY, width: 5, height: 5)), with: .color(.yellow))
            ctx.stroke(Path(roundedRect: torso, cornerRadius: 9), with: .color(outline), lineWidth: 2.2)

        case .peach:
            // Flowing royal pink gown
            var gown = Path()
            gown.move(to: CGPoint(x: -10, y: -42 + bobY))
            gown.addLine(to: CGPoint(x: 10, y: -42 + bobY))
            gown.addLine(to: CGPoint(x: 21, y: -8 + bobY))
            gown.addLine(to: CGPoint(x: -21, y: -8 + bobY))
            gown.closeSubpath()
            ctx.fill(gown, with: .color(Color(red: 1.0, green: 0.48, blue: 0.74)))
            ctx.stroke(gown, with: .color(outline), lineWidth: 2.2)
            // Brooch gem
            ctx.fill(Path(ellipseIn: CGRect(x: -4, y: -38 + bobY, width: 8, height: 8)), with: .color(.cyan))

        case .yoshi:
            // Yoshi tail + green body + white belly + red saddle shell
            var tail = Path()
            tail.move(to: CGPoint(x: -12, y: -16 + bobY))
            tail.addLine(to: CGPoint(x: -25, y: -19 + bobY))
            tail.addLine(to: CGPoint(x: -12, y: -26 + bobY))
            tail.closeSubpath()
            ctx.fill(tail, with: .color(character.primaryColor))
            ctx.fill(Path(ellipseIn: CGRect(x: -17, y: -36 + bobY, width: 12, height: 15)), with: .color(Color(red: 0.92, green: 0.24, blue: 0.18)))

            let body = CGRect(x: -14, y: -40 + bobY, width: 28, height: 30)
            ctx.fill(Path(roundedRect: body, cornerRadius: 12), with: .color(character.primaryColor))
            ctx.fill(Path(ellipseIn: CGRect(x: -4, y: -34 + bobY, width: 16, height: 22)), with: .color(.white))
            ctx.stroke(Path(roundedRect: body, cornerRadius: 12), with: .color(outline), lineWidth: 2.2)
        }

        // Animated Arm (fist raised when jumping, forward when pushing!)
        let armY: CGFloat = (pose == .jumping) ? (-52 - heightBoost) : (-30 - heightBoost + bobY)
        let armX: CGFloat = (pose == .pushing) ? 16 : (pose == .jumping ? 11 : 10 + CGFloat(-stridePhase) * 4)
        let gloveColor: Color = (character == .yoshi) ? character.primaryColor : .white
        ctx.fill(Path(ellipseIn: CGRect(x: armX - 6, y: armY - 6, width: 12, height: 12)), with: .color(gloveColor))
        ctx.stroke(Path(ellipseIn: CGRect(x: armX - 6, y: armY - 6, width: 12, height: 12)), with: .color(outline), lineWidth: 1.8)

        // Head
        let headTopY = -74 - heightBoost + bobY
        switch character {
        case .mario, .luigi:
            let head = CGRect(x: -15, y: headTopY, width: 30, height: 30)
            ctx.fill(Path(ellipseIn: head), with: .color(Color(red: 1.0, green: 0.83, blue: 0.69)))
            ctx.stroke(Path(ellipseIn: head), with: .color(outline), lineWidth: 2.2)
            // Cap
            let cap = CGRect(x: -17, y: headTopY - 7, width: 34, height: 15)
            ctx.fill(Path(roundedRect: cap, cornerRadius: 7), with: .color(character.primaryColor))
            ctx.fill(Path(roundedRect: CGRect(x: -4, y: headTopY + 3, width: 24, height: 6), cornerRadius: 3), with: .color(character.primaryColor))
            ctx.stroke(Path(roundedRect: cap, cornerRadius: 7), with: .color(outline), lineWidth: 2)
            // Eye + Mustache
            ctx.fill(Path(ellipseIn: CGRect(x: 4, y: headTopY + 10, width: 5, height: 6)), with: .color(outline))
            ctx.fill(Path(roundedRect: CGRect(x: 3, y: headTopY + 19, width: 14, height: 5), cornerRadius: 2.5), with: .color(Color(red: 0.18, green: 0.10, blue: 0.04)))

        case .peach:
            // Blonde hair back
            ctx.fill(Path(ellipseIn: CGRect(x: -19, y: headTopY - 2, width: 34, height: 34)), with: .color(Color(red: 1.0, green: 0.84, blue: 0.28)))
            let head = CGRect(x: -14, y: headTopY + 1, width: 28, height: 28)
            ctx.fill(Path(ellipseIn: head), with: .color(Color(red: 1.0, green: 0.87, blue: 0.78)))
            ctx.stroke(Path(ellipseIn: head), with: .color(outline), lineWidth: 2.2)
            // Crown
            var crown = Path()
            crown.move(to: CGPoint(x: -9, y: headTopY + 2))
            crown.addLine(to: CGPoint(x: -11, y: headTopY - 10))
            crown.addLine(to: CGPoint(x: -3, y: headTopY - 4))
            crown.addLine(to: CGPoint(x: 0, y: headTopY - 13))
            crown.addLine(to: CGPoint(x: 3, y: headTopY - 4))
            crown.addLine(to: CGPoint(x: 11, y: headTopY - 10))
            crown.addLine(to: CGPoint(x: 9, y: headTopY + 2))
            crown.closeSubpath()
            ctx.fill(crown, with: .color(.yellow))
            ctx.stroke(crown, with: .color(outline), lineWidth: 1.8)
            ctx.fill(Path(ellipseIn: CGRect(x: 4, y: headTopY + 11, width: 5, height: 6)), with: .color(outline))

        case .yoshi:
            // Orange head spikes
            ctx.fill(Path(ellipseIn: CGRect(x: -18, y: headTopY - 2, width: 10, height: 10)), with: .color(.orange))
            ctx.fill(Path(ellipseIn: CGRect(x: -19, y: headTopY + 8, width: 10, height: 10)), with: .color(.orange))
            // Eye dome + white cheek + big green snout
            ctx.fill(Path(ellipseIn: CGRect(x: -12, y: headTopY - 8, width: 20, height: 24)), with: .color(character.primaryColor))
            ctx.fill(Path(ellipseIn: CGRect(x: -12, y: headTopY + 8, width: 26, height: 20)), with: .color(.white))
            let snout = CGRect(x: 2, y: headTopY + 2, width: 22, height: 19)
            ctx.fill(Path(ellipseIn: snout), with: .color(character.primaryColor))
            ctx.stroke(Path(ellipseIn: snout), with: .color(outline), lineWidth: 2)
            // Big white eye
            ctx.fill(Path(ellipseIn: CGRect(x: -3, y: headTopY - 5, width: 10, height: 14)), with: .color(.white))
            ctx.fill(Path(ellipseIn: CGRect(x: 1, y: headTopY - 1, width: 5, height: 8)), with: .color(outline))
        }

        // Dizzy stars when eliminated/squished
        if pose == .eliminated || pose == .squished {
            for i in 0..<3 {
                let a = time * 8.0 + Double(i) * (2.0 * .pi / 3.0)
                let sx = CGFloat(cos(a) * 16.0)
                let sy = (headTopY - 14) + CGFloat(sin(a) * 5.0)
                ctx.fill(Path(ellipseIn: CGRect(x: sx - 3.5, y: sy - 3.5, width: 7, height: 7)), with: .color(.yellow))
            }
        }
    }
}
