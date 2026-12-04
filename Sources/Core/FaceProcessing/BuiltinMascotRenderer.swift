import UIKit

/// Generates crisp, uniform 256x256 classic arcade cartoon mascot head sprites
/// matching the exact silhouette & visual weight of custom cropped faces.
public enum BuiltinMascotRenderer {
    public struct Spec: Sendable {
        public let id: String
        public let name: String
        public let hatColor: UIColor
        public let hatTrimColor: UIColor
        public let skinColor: UIColor
        public let accentColor: UIColor
        public let hasMustache: Bool
        public let hasGlasses: Bool
        public let hasCrown: Bool
        public let cheekColor: UIColor
        public let badgeLetter: String
    }

    public static let specs: [Spec] = [
        Spec(
            id: "builtin-lino",
            name: "Lino",
            hatColor: UIColor(red: 0.12, green: 0.72, blue: 0.34, alpha: 1),
            hatTrimColor: UIColor(red: 0.06, green: 0.50, blue: 0.22, alpha: 1),
            skinColor: UIColor(red: 1.00, green: 0.84, blue: 0.70, alpha: 1),
            accentColor: UIColor(red: 0.22, green: 0.14, blue: 0.08, alpha: 1),
            hasMustache: true,
            hasGlasses: false,
            hasCrown: false,
            cheekColor: UIColor(red: 1.00, green: 0.56, blue: 0.56, alpha: 0.5),
            badgeLetter: "L"
        ),
        Spec(
            id: "builtin-rocco",
            name: "Rocco",
            hatColor: UIColor(red: 0.92, green: 0.20, blue: 0.22, alpha: 1),
            hatTrimColor: UIColor(red: 0.68, green: 0.10, blue: 0.12, alpha: 1),
            skinColor: UIColor(red: 0.99, green: 0.80, blue: 0.66, alpha: 1),
            accentColor: UIColor(red: 0.18, green: 0.12, blue: 0.08, alpha: 1),
            hasMustache: true,
            hasGlasses: false,
            hasCrown: false,
            cheekColor: UIColor(red: 1.00, green: 0.52, blue: 0.48, alpha: 0.5),
            badgeLetter: "R"
        ),
        Spec(
            id: "builtin-boro",
            name: "Boro",
            hatColor: UIColor(red: 0.98, green: 0.78, blue: 0.14, alpha: 1),
            hatTrimColor: UIColor(red: 0.78, green: 0.56, blue: 0.05, alpha: 1),
            skinColor: UIColor(red: 0.99, green: 0.82, blue: 0.68, alpha: 1),
            accentColor: UIColor(red: 0.42, green: 0.16, blue: 0.68, alpha: 1),
            hasMustache: false,
            hasGlasses: true,
            hasCrown: true,
            cheekColor: UIColor(red: 1.00, green: 0.60, blue: 0.68, alpha: 0.5),
            badgeLetter: "B"
        ),
        Spec(
            id: "builtin-zuzu",
            name: "Zuzu",
            hatColor: UIColor(red: 0.16, green: 0.58, blue: 0.96, alpha: 1),
            hatTrimColor: UIColor(red: 0.08, green: 0.36, blue: 0.72, alpha: 1),
            skinColor: UIColor(red: 0.40, green: 0.88, blue: 0.56, alpha: 1),
            accentColor: UIColor(red: 0.98, green: 0.42, blue: 0.18, alpha: 1),
            hasMustache: false,
            hasGlasses: false,
            hasCrown: false,
            cheekColor: UIColor(red: 1.00, green: 0.88, blue: 0.38, alpha: 0.6),
            badgeLetter: "Z"
        )
    ]

    public static func render(spec: Spec, size: CGFloat = 256) -> UIImage {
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
            // Slightly enlarge mascot fill around center to match the enlarged 232x244 custom Vision cutouts 1:1
            cg.translateBy(x: 128, y: 128)
            cg.scaleBy(x: 1.07, y: 1.07)
            cg.translateBy(x: -128, y: -128)

            let outlineColor = UIColor(red: 0.06, green: 0.07, blue: 0.11, alpha: 1)

            // Ears
            let leftEar = UIBezierPath(ovalIn: CGRect(x: 24, y: 112, width: 32, height: 42))
            let rightEar = UIBezierPath(ovalIn: CGRect(x: 200, y: 112, width: 32, height: 42))
            spec.skinColor.setFill()
            outlineColor.setStroke()
            leftEar.lineWidth = 6
            rightEar.lineWidth = 6
            leftEar.fill(); leftEar.stroke()
            rightEar.fill(); rightEar.stroke()

            // Main head oval (canonical 256x256 proportion matching Vision face crops)
            let headRect = CGRect(x: 38, y: 48, width: 180, height: 188)
            let headPath = UIBezierPath(ovalIn: headRect)
            spec.skinColor.setFill()
            headPath.fill()

            // Subtle lower jaw shade
            cg.saveGState()
            headPath.addClip()
            UIColor.black.withAlphaComponent(0.08).setFill()
            UIBezierPath(ovalIn: CGRect(x: 36, y: 184, width: 184, height: 70)).fill()
            cg.restoreGState()

            outlineColor.setStroke()
            headPath.lineWidth = 7
            headPath.stroke()

            // Hat or Crown top
            if spec.hasCrown {
                let crown = UIBezierPath()
                crown.move(to: CGPoint(x: 56, y: 82))
                crown.addLine(to: CGPoint(x: 46, y: 24))
                crown.addLine(to: CGPoint(x: 92, y: 52))
                crown.addLine(to: CGPoint(x: 128, y: 16))
                crown.addLine(to: CGPoint(x: 164, y: 52))
                crown.addLine(to: CGPoint(x: 210, y: 24))
                crown.addLine(to: CGPoint(x: 200, y: 82))
                crown.close()
                spec.hatColor.setFill()
                crown.fill()
                outlineColor.setStroke()
                crown.lineWidth = 6.5
                crown.lineJoinStyle = .round
                crown.stroke()

                // Crown jewel
                let jewel = UIBezierPath(ovalIn: CGRect(x: 116, y: 52, width: 24, height: 20))
                spec.accentColor.setFill()
                jewel.fill()
                outlineColor.setStroke()
                jewel.lineWidth = 4
                jewel.stroke()
            } else {
                // Retro cap dome
                let capPath = UIBezierPath(
                    roundedRect: CGRect(x: 34, y: 16, width: 188, height: 74),
                    byRoundingCorners: [.topLeft, .topRight],
                    cornerRadii: CGSize(width: 92, height: 64)
                )
                spec.hatColor.setFill()
                capPath.fill()
                outlineColor.setStroke()
                capPath.lineWidth = 7
                capPath.stroke()

                // Cap brim
                let brim = UIBezierPath(roundedRect: CGRect(x: 26, y: 74, width: 204, height: 22), cornerRadius: 11)
                spec.hatTrimColor.setFill()
                brim.fill()
                brim.lineWidth = 6
                outlineColor.setStroke()
                brim.stroke()

                // Cap white emblem circle
                let emblem = UIBezierPath(ovalIn: CGRect(x: 103, y: 27, width: 50, height: 42))
                UIColor.white.setFill()
                emblem.fill()
                outlineColor.setStroke()
                emblem.lineWidth = 4
                emblem.stroke()

                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 28, weight: .black),
                    .foregroundColor: spec.hatColor
                ]
                let letterSize = (spec.badgeLetter as NSString).size(withAttributes: attrs)
                let letterOrigin = CGPoint(
                    x: 128 - letterSize.width / 2,
                    y: 48 - letterSize.height / 2
                )
                (spec.badgeLetter as NSString).draw(at: letterOrigin, withAttributes: attrs)
            }

            // Cheeks
            spec.cheekColor.setFill()
            UIBezierPath(ovalIn: CGRect(x: 56, y: 146, width: 32, height: 20)).fill()
            UIBezierPath(ovalIn: CGRect(x: 168, y: 146, width: 32, height: 20)).fill()

            // Eyes (placed at exact canonical eye y ≈ 116)
            for eyeX in [82.0, 146.0] {
                let eyeWhite = UIBezierPath(ovalIn: CGRect(x: eyeX, y: 102, width: 28, height: 38))
                UIColor.white.setFill()
                eyeWhite.fill()
                outlineColor.setStroke()
                eyeWhite.lineWidth = 4.5
                eyeWhite.stroke()

                let pupil = UIBezierPath(ovalIn: CGRect(x: eyeX + 7, y: 112, width: 14, height: 20))
                outlineColor.setFill()
                pupil.fill()

                let shine = UIBezierPath(ovalIn: CGRect(x: eyeX + 10, y: 114, width: 6, height: 6))
                UIColor.white.setFill()
                shine.fill()
            }

            // Optional funky glasses
            if spec.hasGlasses {
                spec.accentColor.setStroke()
                let gLeft = UIBezierPath(roundedRect: CGRect(x: 72, y: 98, width: 46, height: 44), cornerRadius: 12)
                let gRight = UIBezierPath(roundedRect: CGRect(x: 138, y: 98, width: 46, height: 44), cornerRadius: 12)
                gLeft.lineWidth = 5.5
                gRight.lineWidth = 5.5
                gLeft.stroke()
                gRight.stroke()

                let bridge = UIBezierPath()
                bridge.move(to: CGPoint(x: 118, y: 118))
                bridge.addLine(to: CGPoint(x: 138, y: 118))
                bridge.lineWidth = 5.5
                bridge.stroke()
            }

            // Big iconic cartoon nose
            let nose = UIBezierPath(ovalIn: CGRect(x: 106, y: 132, width: 44, height: 34))
            spec.skinColor.setFill()
            nose.fill()
            outlineColor.setStroke()
            nose.lineWidth = 5
            nose.stroke()

            // Nose highlight
            UIColor.white.withAlphaComponent(0.35).setFill()
            UIBezierPath(ovalIn: CGRect(x: 116, y: 138, width: 14, height: 9)).fill()

            // Mustache or Big Smile
            if spec.hasMustache {
                let stache = UIBezierPath()
                stache.move(to: CGPoint(x: 128, y: 164))
                stache.addCurve(
                    to: CGPoint(x: 68, y: 174),
                    controlPoint1: CGPoint(x: 106, y: 158),
                    controlPoint2: CGPoint(x: 80, y: 160)
                )
                stache.addCurve(
                    to: CGPoint(x: 128, y: 186),
                    controlPoint1: CGPoint(x: 74, y: 196),
                    controlPoint2: CGPoint(x: 106, y: 196)
                )
                stache.addCurve(
                    to: CGPoint(x: 188, y: 174),
                    controlPoint1: CGPoint(x: 150, y: 196),
                    controlPoint2: CGPoint(x: 182, y: 196)
                )
                stache.addCurve(
                    to: CGPoint(x: 128, y: 164),
                    controlPoint1: CGPoint(x: 176, y: 160),
                    controlPoint2: CGPoint(x: 150, y: 158)
                )
                stache.close()
                spec.accentColor.setFill()
                stache.fill()
                outlineColor.setStroke()
                stache.lineWidth = 4.5
                stache.stroke()
            } else {
                let smile = UIBezierPath()
                smile.move(to: CGPoint(x: 88, y: 178))
                smile.addQuadCurve(to: CGPoint(x: 168, y: 178), controlPoint: CGPoint(x: 128, y: 212))
                outlineColor.setStroke()
                smile.lineWidth = 6.5
                smile.lineCapStyle = .round
                smile.stroke()
            }
        }
    }
}
