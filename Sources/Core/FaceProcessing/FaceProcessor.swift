import CoreImage
import CryptoKit
import UIKit
import Vision

/// On-device Vision + CoreImage pipeline that detects faces in uploaded photos,
/// straightens roll tilt, normalizes every face to identical canonical head proportions
/// inside a crisp 256x256 transparent RGBA sticker, balances exposure, and applies
/// smart person-segmentation + feathered head cutout masking.
public struct ProcessedFaceOutput: Sendable {
    public let pngData: Data
    public let contentHash: String
    public let sourceKind: FaceSourceKind
    public let hadPersonSegmentation: Bool
    public let rollCorrectionDegrees: Double
}

public enum FaceProcessor {
    public static let canonicalCanvasSize: CGFloat = 256.0
    /// Enlarged canonical height of the facial core (eyes-to-chin / face box) inside the 256px sprite
    /// so every person's head fills the sprite identically and reads crisply inside dense Wanted! crowds.
    public static let canonicalFaceCoreHeight: CGFloat = 148.0
    public static let canonicalEyeLineY: CGFloat = 114.0
    public static let canonicalHeadOvalRect = CGRect(x: 12, y: 6, width: 232, height: 244)

    private static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])
    private static let cachedOvalMaskCI: CIImage = buildFeatheredHeadOvalMaskCI(
        size: CGSize(width: canonicalCanvasSize, height: canonicalCanvasSize)
    )

    /// Processes a single uploaded UIImage and returns 1..6 uniformly refined 256x256 face cutouts.
    /// Runs off the main actor for silky UI responsiveness.
    public static func extractAndRefineFaces(
        from rawImage: UIImage,
        maxFacesPerPhoto: Int = 6
    ) async -> [ProcessedFaceOutput] {
        await Task.detached(priority: .userInitiated) {
            processSynchronously(rawImage: rawImage, maxFacesPerPhoto: maxFacesPerPhoto)
        }.value
    }

    private static func processSynchronously(
        rawImage: UIImage,
        maxFacesPerPhoto: Int
    ) -> [ProcessedFaceOutput] {
        let normalized = normalizeOrientationAndDownscale(rawImage, maxEdge: 1600)
        guard let cgImage = normalized.cgImage else { return [] }

        let landmarksRequest = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        do {
            try handler.perform([landmarksRequest])
        } catch {
            // Fall through to center crop
        }

        let detectedFaces = (landmarksRequest.results ?? [])
            .filter { $0.boundingBox.width >= 0.055 && $0.boundingBox.height >= 0.055 }
            .sorted { ($0.boundingBox.width * $0.boundingBox.height) > ($1.boundingBox.width * $1.boundingBox.height) }
            .prefix(maxFacesPerPhoto)

        // 2. Reuse the same Vision handler for optional person segmentation at native mask resolution
        let personMaskImage = generatePersonMaskImage(using: handler)

        if detectedFaces.isEmpty {
            if let fallback = renderCenterFallbackCutout(from: normalized, personMask: personMaskImage) {
                return [fallback]
            }
            return []
        }

        var outputs: [ProcessedFaceOutput] = []
        for observation in detectedFaces {
            if let output = renderNormalizedFaceCutout(
                from: normalized,
                observation: observation,
                personMask: personMaskImage
            ) {
                outputs.append(output)
            }
        }
        return outputs
    }

    // MARK: - Vision Landmark Geometry & Uniform Scale

    private static func renderNormalizedFaceCutout(
        from image: UIImage,
        observation: VNFaceObservation,
        personMask: UIImage?
    ) -> ProcessedFaceOutput? {
        let imgW = image.size.width
        let imgH = image.size.height
        let bbox = observation.boundingBox

        // Convert Vision bottom-left normalized rect to UIKit top-left pixel rect
        let boxRect = CGRect(
            x: bbox.origin.x * imgW,
            y: (1.0 - bbox.origin.y - bbox.size.height) * imgH,
            width: bbox.size.width * imgW,
            height: bbox.size.height * imgH
        )

        // Compute eye centers and roll correction angle if landmarks are available
        var rollRadians: CGFloat = 0
        var sourceAnchor = CGPoint(x: boxRect.midX, y: boxRect.midY)
        var targetAnchor = CGPoint(x: canonicalCanvasSize * 0.5, y: 132.0)
        var referenceHeight = max(boxRect.width, boxRect.height)

        var alignedFromEyes = false
        if let landmarks = observation.landmarks,
           let leftEyeCenter = averageLandmarkPoint(landmarks.leftEye, inside: bbox, imgW: imgW, imgH: imgH),
           let rightEyeCenter = averageLandmarkPoint(landmarks.rightEye, inside: bbox, imgW: imgW, imgH: imgH) {
            let dx = rightEyeCenter.x - leftEyeCenter.x
            let dy = rightEyeCenter.y - leftEyeCenter.y
            let interOcular = hypot(dx, dy)

            if dx > 2.0 && interOcular > 4.0 {
                let rawRoll = atan2(dy, dx)
                rollRadians = max(-0.55, min(0.55, rawRoll))
                sourceAnchor = CGPoint(
                    x: (leftEyeCenter.x + rightEyeCenter.x) * 0.5,
                    y: (leftEyeCenter.y + rightEyeCenter.y) * 0.5
                )
                targetAnchor = CGPoint(x: canonicalCanvasSize * 0.5, y: canonicalEyeLineY)

                // Blend bounding box height and inter-ocular span for super-consistent head sizing
                // across different hairstyles, beards, and camera angles.
                let eyeDerivedHeight = interOcular * 2.25
                referenceHeight = (boxRect.height * 0.55) + (eyeDerivedHeight * 0.45)
                alignedFromEyes = true
            }
        }
        if !alignedFromEyes, let rollNumber = observation.roll {
            // Vision reports roll CCW-positive (bottom-left coords), opposite UIKit top-left atan2(dy, dx).
            let rawRoll = -CGFloat(rollNumber.doubleValue)
            rollRadians = max(-0.55, min(0.55, rawRoll))
        }

        guard referenceHeight > 4.0 else { return nil }
        let uniformScale = canonicalFaceCoreHeight / referenceHeight

        // Render aligned face into canonical 256x256 RGBA canvas
        let alignedFace = renderAligned(
            image: image,
            sourceAnchor: sourceAnchor,
            targetAnchor: targetAnchor,
            rollRadians: rollRadians,
            scale: uniformScale
        )

        // Exposure / tone refinement so all faces share balanced visibility on the dark board
        let toneBalanced = balanceLuminance(of: alignedFace)

        // Render aligned person mask if available
        var usedSegmentation = false
        let alignedMask: UIImage?
        if let personMask, personMask.size.width > 0, personMask.size.height > 0 {
            let projected = renderAligned(
                image: personMask,
                sourceAnchor: sourceAnchor,
                targetAnchor: targetAnchor,
                rollRadians: rollRadians,
                scale: uniformScale,
                drawSize: image.size
            )
            // Validate mask actually covers the center face region (guards against non-human subjects)
            if maskHasSufficientCenterCoverage(projected) {
                alignedMask = projected
                usedSegmentation = true
            } else {
                alignedMask = nil
            }
        } else {
            alignedMask = nil
        }

        let finalSticker = compositeHeadSticker(
            faceImage: toneBalanced,
            personMask: alignedMask
        )

        guard let pngData = finalSticker.pngData() else { return nil }
        let hash = sha256Hex(pngData)
        return ProcessedFaceOutput(
            pngData: pngData,
            contentHash: hash,
            sourceKind: .customVisionCrop,
            hadPersonSegmentation: usedSegmentation,
            rollCorrectionDegrees: Double(rollRadians * 180.0 / .pi)
        )
    }

    private static func renderCenterFallbackCutout(
        from image: UIImage,
        personMask: UIImage?
    ) -> ProcessedFaceOutput? {
        let minSide = min(image.size.width, image.size.height)
        guard minSide > 4.0 else { return nil }

        let sourceAnchor = CGPoint(x: image.size.width * 0.5, y: image.size.height * 0.46)
        let targetAnchor = CGPoint(x: canonicalCanvasSize * 0.5, y: canonicalCanvasSize * 0.5)
        let uniformScale = (canonicalCanvasSize * 0.92) / minSide

        let aligned = renderAligned(
            image: image,
            sourceAnchor: sourceAnchor,
            targetAnchor: targetAnchor,
            rollRadians: 0,
            scale: uniformScale
        )
        let balanced = balanceLuminance(of: aligned)

        var usedSeg = false
        var alignedMask: UIImage?
        if let personMask, personMask.size.width > 0, personMask.size.height > 0 {
            let projected = renderAligned(
                image: personMask,
                sourceAnchor: sourceAnchor,
                targetAnchor: targetAnchor,
                rollRadians: 0,
                scale: uniformScale,
                drawSize: image.size
            )
            if maskHasSufficientCenterCoverage(projected) {
                alignedMask = projected
                usedSeg = true
            }
        }

        let finalSticker = compositeHeadSticker(faceImage: balanced, personMask: alignedMask)
        guard let pngData = finalSticker.pngData() else { return nil }
        return ProcessedFaceOutput(
            pngData: pngData,
            contentHash: sha256Hex(pngData),
            sourceKind: .customCenterCrop,
            hadPersonSegmentation: usedSeg,
            rollCorrectionDegrees: 0
        )
    }

    // MARK: - Rendering & Masking Helpers

    private static func renderAligned(
        image: UIImage,
        sourceAnchor: CGPoint,
        targetAnchor: CGPoint,
        rollRadians: CGFloat,
        scale: CGFloat,
        drawSize: CGSize? = nil
    ) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let canvas = CGSize(width: canonicalCanvasSize, height: canonicalCanvasSize)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: format)
        let resolvedDrawSize = drawSize ?? image.size

        return renderer.image { ctx in
            let cg = ctx.cgContext
            cg.interpolationQuality = .high
            cg.translateBy(x: targetAnchor.x, y: targetAnchor.y)
            cg.rotate(by: -rollRadians)
            cg.scaleBy(x: scale, y: scale)
            cg.translateBy(x: -sourceAnchor.x, y: -sourceAnchor.y)
            image.draw(in: CGRect(origin: .zero, size: resolvedDrawSize))
        }
    }

    private static func compositeHeadSticker(
        faceImage: UIImage,
        personMask: UIImage?
    ) -> UIImage {
        let canvasSize = CGSize(width: canonicalCanvasSize, height: canonicalCanvasSize)
        let canvasRect = CGRect(origin: .zero, size: canvasSize)

        // Build final alpha mask via CoreImage:
        // canonical feathered head oval (ensures uniform head-only silhouette without shoulders)
        // optionally combined with Vision person segmentation (removes busy backgrounds around hair/ears)
        let maskedFace: UIImage
        if let faceCG = faceImage.cgImage {
            let faceCI = CIImage(cgImage: faceCG)
            let ovalMaskCI = cachedOvalMaskCI

            let combinedMaskCI: CIImage
            if let personMaskCG = personMask?.cgImage {
                let segCI = CIImage(cgImage: personMaskCG)
                // Slight feather on segmentation edges for natural hair blending
                let softSeg = segCI
                    .clampedToExtent()
                    .applyingGaussianBlur(sigma: 1.4)
                    .cropped(to: canvasRect)
                combinedMaskCI = ovalMaskCI.applyingFilter(
                    "CIMultiplyCompositing",
                    parameters: [kCIInputBackgroundImageKey: softSeg]
                )
            } else {
                combinedMaskCI = ovalMaskCI
            }

            let transparentBG = CIImage(color: .clear).cropped(to: canvasRect)
            let blended = faceCI.applyingFilter(
                "CIBlendWithMask",
                parameters: [
                    kCIInputBackgroundImageKey: transparentBG,
                    kCIInputMaskImageKey: combinedMaskCI
                ]
            )

            if let outCG = sharedCIContext.createCGImage(blended, from: canvasRect) {
                maskedFace = UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
            } else {
                maskedFace = faceImage
            }
        } else {
            maskedFace = faceImage
        }

        // Only rescale visible opaque bounds when person segmentation altered the silhouette.
        // Unsegmented portraits already fill `canonicalHeadOvalRect` flush with the oval sticker rim.
        let sizeMatchedFace = (personMask != nil)
            ? normalizeVisibleBounds(of: maskedFace, targetSpan: 232.0)
            : maskedFace

        // Add subtle crisp arcade rim/drop shadow so heads separate crisply when overlapping
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: canvasSize, format: format)

        return renderer.image { ctx in
            let cg = ctx.cgContext
            cg.saveGState()
            cg.setShadow(
                offset: CGSize(width: 0, height: 3),
                blur: 5,
                color: UIColor.black.withAlphaComponent(0.75).cgColor
            )
            sizeMatchedFace.draw(in: canvasRect)
            cg.restoreGState()

            // When no person segmentation was used, draw a crisp subtle sticker rim along the oval
            // so cropped photos feel intentional and uniform like classic arcade portraits.
            if personMask == nil {
                let rimPath = UIBezierPath(ovalIn: canonicalHeadOvalRect.insetBy(dx: 2, dy: 2))
                UIColor(red: 0.08, green: 0.09, blue: 0.14, alpha: 0.92).setStroke()
                rimPath.lineWidth = 4.5
                rimPath.stroke()

                let innerHighlight = UIBezierPath(ovalIn: canonicalHeadOvalRect.insetBy(dx: 4.5, dy: 4.5))
                UIColor.white.withAlphaComponent(0.28).setStroke()
                innerHighlight.lineWidth = 1.5
                innerHighlight.stroke()
            }
        }
    }

    /// Measures the actual non-transparent silhouette bounding box of a masked 256x256 head
    /// and scales + centers it so every face has the exact same visual span (`targetSpan`).
    private static func normalizeVisibleBounds(of image: UIImage, targetSpan: CGFloat) -> UIImage {
        guard let cg = image.cgImage else { return image }
        let width = cg.width
        let height = cg.height
        guard width > 0 && height > 0 else { return image }

        let bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * height)
        guard let ctx = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return image
        }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))

        var minX = width
        var minY = height
        var maxX = -1
        var maxY = -1
        let alphaThreshold: UInt8 = 48

        for y in 0..<height {
            let rowOffset = y * bytesPerRow
            for x in 0..<width {
                let alpha = buffer[rowOffset + x * 4 + 3]
                if alpha >= alphaThreshold {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }

        guard maxX > minX && maxY > minY else { return image }
        let visW = CGFloat(maxX - minX + 1)
        let visH = CGFloat(maxY - minY + 1)
        let currentSpan = max(visW, visH)
        guard currentSpan > 16.0 else { return image }

        // Clamp rescale factor safely so partial-edge artifacts don't distort excessively
        let scale = max(0.85, min(1.55, targetSpan / currentSpan))
        guard abs(scale - 1.0) > 0.02 else { return image }

        let visMidX = CGFloat(minX) + visW * 0.5
        let visMidY = CGFloat(minY) + visH * 0.5

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let canvas = CGSize(width: canonicalCanvasSize, height: canonicalCanvasSize)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: format)

        return renderer.image { rCtx in
            let rCG = rCtx.cgContext
            rCG.interpolationQuality = .high
            rCG.translateBy(x: canonicalCanvasSize * 0.5, y: canonicalCanvasSize * 0.5)
            rCG.scaleBy(x: scale, y: scale)
            rCG.translateBy(x: -visMidX, y: -visMidY)
            image.draw(in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        }
    }

    private static func buildFeatheredHeadOvalMaskCI(size: CGSize) -> CIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)

        let maskUI = renderer.image { _ in
            UIColor.black.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            UIColor.white.setFill()
            UIBezierPath(ovalIn: canonicalHeadOvalRect).fill()
        }

        guard let cg = maskUI.cgImage else {
            return CIImage(color: .white).cropped(to: CGRect(origin: .zero, size: size))
        }
        let rect = CGRect(origin: .zero, size: size)
        return CIImage(cgImage: cg)
            .clampedToExtent()
            .applyingGaussianBlur(sigma: 2.2)
            .cropped(to: rect)
    }

    private static func generatePersonMaskImage(using handler: VNImageRequestHandler) -> UIImage? {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .balanced
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8

        do {
            try handler.perform([request])
            guard let pixelBuffer = request.results?.first?.pixelBuffer else { return nil }
            let maskCI = CIImage(cvPixelBuffer: pixelBuffer)
            guard !maskCI.extent.isEmpty,
                  let outCG = sharedCIContext.createCGImage(maskCI, from: maskCI.extent) else {
                return nil
            }
            return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
        } catch {
            return nil
        }
    }

    private static func maskHasSufficientCenterCoverage(_ mask: UIImage) -> Bool {
        guard let cg = mask.cgImage else { return false }
        let ci = CIImage(cgImage: cg)
        // Inspect the central face region (where eyes/nose/mouth must be visible)
        let centerROI = CGRect(x: 78, y: 78, width: 100, height: 100)
        let avg = ci.applyingFilter("CIAreaAverage", parameters: [
            kCIInputExtentKey: CIVector(cgRect: centerROI)
        ])
        var pixel = [UInt8](repeating: 0, count: 4)
        sharedCIContext.render(
            avg,
            toBitmap: &pixel,
            rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
        let brightness = Double(pixel[0]) / 255.0
        return brightness >= 0.42
    }

    private static func balanceLuminance(of image: UIImage) -> UIImage {
        guard let cg = image.cgImage else { return image }
        let ci = CIImage(cgImage: cg)
        let coreROI = CGRect(x: 64, y: 64, width: 128, height: 128)
        let avg = ci.applyingFilter("CIAreaAverage", parameters: [
            kCIInputExtentKey: CIVector(cgRect: coreROI)
        ])
        var pixel = [UInt8](repeating: 0, count: 4)
        sharedCIContext.render(
            avg,
            toBitmap: &pixel,
            rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )

        let r = Double(pixel[0]) / 255.0
        let g = Double(pixel[1]) / 255.0
        let b = Double(pixel[2]) / 255.0
        let luma = 0.299 * r + 0.587 * g + 0.114 * b

        // Gently pull very dark or very bright photos toward uniform visibility
        let targetLuma = 0.50
        let evShift = max(-0.42, min(0.55, (targetLuma - luma) * 1.15))
        guard abs(evShift) > 0.05 else { return image }

        let adjusted = ci
            .applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: evShift])
            .applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 1.04,
                kCIInputContrastKey: 1.03
            ])

        guard let outCG = sharedCIContext.createCGImage(adjusted, from: ci.extent) else {
            return image
        }
        return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
    }

    private static func averageLandmarkPoint(
        _ region: VNFaceLandmarkRegion2D?,
        inside bbox: CGRect,
        imgW: CGFloat,
        imgH: CGFloat
    ) -> CGPoint? {
        guard let region, region.pointCount > 0 else { return nil }
        let points = region.normalizedPoints
        var sumX: CGFloat = 0
        var sumY: CGFloat = 0
        for pt in points {
            let fullNormX = bbox.origin.x + pt.x * bbox.size.width
            let fullNormY = bbox.origin.y + pt.y * bbox.size.height
            sumX += fullNormX * imgW
            sumY += (1.0 - fullNormY) * imgH
        }
        let count = CGFloat(points.count)
        return CGPoint(x: sumX / count, y: sumY / count)
    }

    private static func normalizeOrientationAndDownscale(_ image: UIImage, maxEdge: CGFloat) -> UIImage {
        let origSize = image.size
        guard origSize.width > 0 && origSize.height > 0 else { return image }
        let imgScale = max(1.0, image.scale)
        let pixelW = origSize.width * imgScale
        let pixelH = origSize.height * imgScale
        let longest = max(pixelW, pixelH)
        let ratio = longest > maxEdge ? (maxEdge / longest) : 1.0
        let targetSize = CGSize(
            width: max(1, (pixelW * ratio).rounded()),
            height: max(1, (pixelH * ratio).rounded())
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }

    public static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
