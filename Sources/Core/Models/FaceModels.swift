import Foundation

public enum FaceSourceKind: String, Codable, Hashable, Sendable {
    case customVisionCrop
    case customCenterCrop
    case builtinMascot
}

public struct FaceAsset: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public var name: String
    public let contentHash: String
    public let sourceKind: FaceSourceKind
    public var isEnabled: Bool
    public let createdAt: Date
    public let hadPersonSegmentation: Bool
    public let rollCorrectionDegrees: Double

    public var isCustom: Bool {
        sourceKind != .builtinMascot
    }

    public init(
        id: String = UUID().uuidString,
        name: String,
        contentHash: String,
        sourceKind: FaceSourceKind,
        isEnabled: Bool = true,
        createdAt: Date = Date(),
        hadPersonSegmentation: Bool = false,
        rollCorrectionDegrees: Double = 0
    ) {
        self.id = id
        self.name = name
        self.contentHash = contentHash
        self.sourceKind = sourceKind
        self.isEnabled = isEnabled
        self.createdAt = createdAt
        self.hadPersonSegmentation = hadPersonSegmentation
        self.rollCorrectionDegrees = rollCorrectionDegrees
    }
}

public struct FaceTransferPayload: Codable, Sendable {
    public let asset: FaceAsset
    public let pngData: Data

    public init(asset: FaceAsset, pngData: Data) {
        self.asset = asset
        self.pngData = pngData
    }
}

public struct FaceImportSummary: Sendable, Equatable {
    public var facesAdded: Int
    public var photosProcessed: Int
    public var multiFaceExtractions: Int
    public var fallbackCenterCrops: Int
    public var failures: Int

    public init(
        facesAdded: Int = 0,
        photosProcessed: Int = 0,
        multiFaceExtractions: Int = 0,
        fallbackCenterCrops: Int = 0,
        failures: Int = 0
    ) {
        self.facesAdded = facesAdded
        self.photosProcessed = photosProcessed
        self.multiFaceExtractions = multiFaceExtractions
        self.fallbackCenterCrops = fallbackCenterCrops
        self.failures = failures
    }
}
