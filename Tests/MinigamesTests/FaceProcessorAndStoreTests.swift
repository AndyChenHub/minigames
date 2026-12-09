import UIKit
import XCTest
@testable import Minigames

final class FaceProcessorAndStoreTests: XCTestCase {
    func testBuiltinMascotsRenderUniform256Sprites() {
        XCTAssertEqual(BuiltinMascotRenderer.specs.count, 4)
        for spec in BuiltinMascotRenderer.specs {
            let img = BuiltinMascotRenderer.render(spec: spec)
            XCTAssertEqual(Int(img.size.width * img.scale), 256)
            XCTAssertEqual(Int(img.size.height * img.scale), 256)
            XCTAssertNotNil(img.pngData())
        }
    }

    func testFaceProcessorNormalizesDifferentPhotoSizesToExact256Square() async throws {
        let sizes = [
            CGSize(width: 320, height: 240),
            CGSize(width: 1080, height: 1920),
            CGSize(width: 1800, height: 1200)
        ]

        var hashes = Set<String>()
        for (index, size) in sizes.enumerated() {
            let synthetic = makeSyntheticPortrait(size: size, hue: CGFloat(index) * 0.25)
            let outputs = await FaceProcessor.extractAndRefineFaces(from: synthetic)
            XCTAssertFalse(outputs.isEmpty, "Expected refined face output for size \(size)")

            for output in outputs {
                let decoded = try XCTUnwrap(UIImage(data: output.pngData))
                XCTAssertEqual(Int(decoded.size.width * decoded.scale), 256)
                XCTAssertEqual(Int(decoded.size.height * decoded.scale), 256)
                XCTAssertEqual(output.contentHash.count, 64)
                hashes.insert(output.contentHash)
            }
        }

        XCTAssertEqual(hashes.count, sizes.count, "Each distinct photo should yield a unique content hash")
    }

    @MainActor
    func testFaceStoreAutoSwitchesToCustomFacesOnceTwoAdded() async {
        let store = FaceStore()
        store.deleteAllCustomFaces()
        store.includeBuiltinsWhenCustomAvailable = false

        // Initially uses built-in mascots
        XCTAssertEqual(store.activeLocalDeck.count, 4)
        XCTAssertTrue(store.activeLocalDeck.allSatisfy { !$0.isCustom })

        // Import 3 custom photos -> automatically activates custom deck!
        let photos = [
            makeSyntheticPortrait(size: CGSize(width: 600, height: 800), hue: 0.1),
            makeSyntheticPortrait(size: CGSize(width: 900, height: 600), hue: 0.4),
            makeSyntheticPortrait(size: CGSize(width: 700, height: 700), hue: 0.7)
        ]
        let summary = await store.importImages(photos)
        XCTAssertEqual(summary.facesAdded, 3)
        XCTAssertEqual(store.activeLocalDeck.count, 3)
        XCTAssertTrue(store.activeLocalDeck.allSatisfy(\.isCustom))

        // Cleanup persisted test artifacts
        store.deleteAllCustomFaces()
    }

    @MainActor
    func testFaceStoreDeduplicatesSameBatchImport() async {
        let store = FaceStore()
        store.deleteAllCustomFaces()
        defer { store.deleteAllCustomFaces() }

        let portraitA = makeSyntheticPortrait(size: CGSize(width: 320, height: 320), hue: 0.22)
        let summary = await store.importImages([portraitA, portraitA])
        XCTAssertEqual(summary.photosProcessed, 2)
        XCTAssertEqual(summary.facesAdded, 1, "Duplicate photo in same batch must not create twin decoy assets")
        XCTAssertEqual(store.customFaces.count, 1)
        XCTAssertNil(store.lastSaveError)
    }

    @MainActor
    func testFaceStoreDeduplicatesReimportedFace() async throws {
        let store = FaceStore()
        store.deleteAllCustomFaces()
        defer { store.deleteAllCustomFaces() }

        let portraitA = makeSyntheticPortrait(size: CGSize(width: 320, height: 320), hue: 0.22)
        let first = await store.importImages([portraitA])
        XCTAssertEqual(first.facesAdded, 1)
        let original = try XCTUnwrap(store.customFaces.first)

        let second = await store.importImages([portraitA])
        XCTAssertEqual(second.facesAdded, 0, "Re-importing an existing face contentHash must be skipped")
        XCTAssertEqual(store.customFaces.count, 1)
        XCTAssertEqual(store.customFaces.first?.id, original.id)
        XCTAssertEqual(store.customFaces.first?.contentHash, original.contentHash)
        XCTAssertNil(store.lastSaveError)
    }

    @MainActor
    func testIngestRemoteFacePayloadRejectsCorruptDigest() {
        let store = FaceStore()
        defer { store.clearRemoteSessionFaces() }

        let badAsset = FaceAsset(
            id: "remote-bad",
            name: "Spoof",
            contentHash: String(repeating: "0", count: 64),
            sourceKind: .customVisionCrop
        )
        let validImg = makeSyntheticPortrait(size: CGSize(width: 256, height: 256), hue: 0.35)
        let png = validImg.pngData() ?? Data()
        store.ingestRemoteFacePayload(FaceTransferPayload(asset: badAsset, pngData: png))
        XCTAssertFalse(store.hasCachedImage(forHash: badAsset.contentHash))
    }

    private func makeSyntheticPortrait(size: CGSize, hue: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in
            UIColor(hue: hue, saturation: 0.45, brightness: 0.72, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))

            let minSide = min(size.width, size.height)
            let faceRect = CGRect(
                x: (size.width - minSide * 0.55) / 2,
                y: (size.height - minSide * 0.62) / 2,
                width: minSide * 0.55,
                height: minSide * 0.62
            )
            UIColor(red: 0.96, green: 0.78, blue: 0.64, alpha: 1).setFill()
            UIBezierPath(ovalIn: faceRect).fill()

            // Eyes & smile
            UIColor.black.setFill()
            let eyeSize = minSide * 0.055
            UIBezierPath(ovalIn: CGRect(x: faceRect.minX + faceRect.width * 0.28, y: faceRect.minY + faceRect.height * 0.36, width: eyeSize, height: eyeSize)).fill()
            UIBezierPath(ovalIn: CGRect(x: faceRect.maxX - faceRect.width * 0.28 - eyeSize, y: faceRect.minY + faceRect.height * 0.36, width: eyeSize, height: eyeSize)).fill()
        }
    }
}
