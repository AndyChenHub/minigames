import SwiftUI
import UIKit

/// Manages custom cropped faces on disk, built-in starter mascots,
/// and ephemeral remote peer faces synced during multiplayer lobbies.
@MainActor
public final class FaceStore: ObservableObject {
    @Published public private(set) var customFaces: [FaceAsset] = []
    @Published public private(set) var builtinFaces: [FaceAsset] = []
    @Published public var includeBuiltinsWhenCustomAvailable: Bool {
        didSet {
            UserDefaults.standard.set(includeBuiltinsWhenCustomAvailable, forKey: "minigames.includeBuiltins")
        }
    }
    @Published public private(set) var isProcessingPhotos = false
    @Published public private(set) var lastImportSummary: FaceImportSummary?

    private var imageCache: [String: UIImage] = [:] // keyed by contentHash
    private var pngDataCache: [String: Data] = [:]  // keyed by contentHash
    private var remoteSessionFaces: [FaceAsset] = []

    private let fileManager = FileManager.default
    private let storageDirectory: URL
    private let manifestURL: URL

    public init() {
        self.includeBuiltinsWhenCustomAvailable = UserDefaults.standard.bool(forKey: "minigames.includeBuiltins")
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        self.storageDirectory = appSupport.appendingPathComponent("Minigames/Faces", isDirectory: true)
        self.manifestURL = storageDirectory.appendingPathComponent("manifest.json")

        try? fileManager.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        loadBuiltins()
        loadCustomFacesFromDisk()
    }

    // MARK: - Active Game Deck

    /// Returns the face deck automatically used in Wanted!.
    /// As soon as the user uploads 2+ custom faces, those custom faces are used automatically!
    public var activeLocalDeck: [FaceAsset] {
        let enabledCustom = customFaces.filter(\.isEnabled)
        if enabledCustom.count >= 2 {
            if includeBuiltinsWhenCustomAvailable {
                return enabledCustom + builtinFaces
            }
            return enabledCustom
        } else if enabledCustom.count == 1 {
            // Ensure at least 2 distinct faces exist so decoys differ from target
            return enabledCustom + builtinFaces
        } else {
            return builtinFaces
        }
    }

    /// Returns the deck currently active for a match (remote synced deck when playing as client,
    /// otherwise local active deck).
    public func deckForMatch(useRemoteSessionDeck: Bool) -> [FaceAsset] {
        if useRemoteSessionDeck && !remoteSessionFaces.isEmpty {
            return remoteSessionFaces
        }
        return activeLocalDeck
    }

    public func image(for asset: FaceAsset) -> UIImage {
        if let cached = imageCache[asset.contentHash] {
            return cached
        }
        return image(forHash: asset.contentHash) ?? BuiltinMascotRenderer.render(spec: BuiltinMascotRenderer.specs[0])
    }

    public func image(forHash hash: String) -> UIImage? {
        if let cached = imageCache[hash] {
            return cached
        }
        if let data = pngDataCache[hash], let img = UIImage(data: data) {
            imageCache[hash] = img
            return img
        }
        return nil
    }

    public func pngData(for asset: FaceAsset) -> Data? {
        if let cached = pngDataCache[asset.contentHash] {
            return cached
        }
        let fileURL = storageDirectory.appendingPathComponent("\(asset.id).png")
        if let data = try? Data(contentsOf: fileURL) {
            pngDataCache[asset.contentHash] = data
            return data
        }
        return nil
    }

    public func hasCachedImage(forHash hash: String) -> Bool {
        imageCache[hash] != nil || pngDataCache[hash] != nil
    }

    /// Re-renders built-in mascot portraits immediately after an OTA sprite update or revert.
    /// Previous builtin hashes stay cached in memory for the session so an already-started
    /// `Wanted!` round never loses textures if background auto-sync finishes mid-game.
    public func reloadBuiltinFaces() {
        loadBuiltins()
    }

    // MARK: - Photo Import & Vision Cropping

    public func importImages(_ images: [UIImage]) async -> FaceImportSummary {
        guard !images.isEmpty else { return FaceImportSummary() }
        isProcessingPhotos = true
        defer { isProcessingPhotos = false }

        var summary = FaceImportSummary()
        var nextIndex = customFaces.count + 1

        for rawImage in images {
            summary.photosProcessed += 1
            let extracted = await FaceProcessor.extractAndRefineFaces(from: rawImage)
            if extracted.isEmpty {
                summary.failures += 1
                continue
            }
            if extracted.count > 1 {
                summary.multiFaceExtractions += 1
            }

            for item in extracted {
                if item.sourceKind == .customCenterCrop {
                    summary.fallbackCenterCrops += 1
                }
                let asset = FaceAsset(
                    name: "Face \(nextIndex)",
                    contentHash: item.contentHash,
                    sourceKind: item.sourceKind,
                    isEnabled: true,
                    createdAt: Date(),
                    hadPersonSegmentation: item.hadPersonSegmentation,
                    rollCorrectionDegrees: item.rollCorrectionDegrees
                )
                nextIndex += 1
                saveCustomFace(asset: asset, pngData: item.pngData)
                summary.facesAdded += 1
            }
        }

        persistManifest()
        lastImportSummary = summary
        return summary
    }

    public func renameFace(id: String, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = customFaces.firstIndex(where: { $0.id == id }) else { return }
        customFaces[idx].name = String(trimmed.prefix(24))
        persistManifest()
    }

    public func toggleFaceEnabled(id: String) {
        guard let idx = customFaces.firstIndex(where: { $0.id == id }) else { return }
        customFaces[idx].isEnabled.toggle()
        persistManifest()
    }

    public func deleteFace(id: String) {
        guard let idx = customFaces.firstIndex(where: { $0.id == id }) else { return }
        let removed = customFaces.remove(at: idx)
        let fileURL = storageDirectory.appendingPathComponent("\(removed.id).png")
        try? fileManager.removeItem(at: fileURL)
        if !customFaces.contains(where: { $0.contentHash == removed.contentHash }) &&
            !builtinFaces.contains(where: { $0.contentHash == removed.contentHash }) {
            imageCache.removeValue(forKey: removed.contentHash)
            pngDataCache.removeValue(forKey: removed.contentHash)
        }
        persistManifest()
    }

    public func deleteAllCustomFaces() {
        for face in customFaces {
            let fileURL = storageDirectory.appendingPathComponent("\(face.id).png")
            try? fileManager.removeItem(at: fileURL)
        }
        customFaces.removeAll()
        persistManifest()
    }

    // MARK: - Multiplayer Remote Face Sync

    public func clearRemoteSessionFaces() {
        remoteSessionFaces.removeAll()
    }

    public func registerRemoteDeckManifest(_ assets: [FaceAsset]) {
        remoteSessionFaces = assets
    }

    public func ingestRemoteFacePayload(_ payload: FaceTransferPayload) {
        if let img = UIImage(data: payload.pngData) {
            imageCache[payload.asset.contentHash] = img
            pngDataCache[payload.asset.contentHash] = payload.pngData
        }
        if !remoteSessionFaces.contains(where: { $0.id == payload.asset.id }) {
            remoteSessionFaces.append(payload.asset)
        }
    }

    public func makeTransferPayloads(for hashes: Set<String>) -> [FaceTransferPayload] {
        var result: [FaceTransferPayload] = []
        let allKnown = activeLocalDeck + customFaces + builtinFaces
        var emitted = Set<String>()
        for asset in allKnown where hashes.contains(asset.contentHash) && !emitted.contains(asset.contentHash) {
            if let data = pngData(for: asset) {
                result.append(FaceTransferPayload(asset: asset, pngData: data))
                emitted.insert(asset.contentHash)
            }
        }
        return result
    }

    // MARK: - Private Storage

    private func loadBuiltins() {
        var loaded: [FaceAsset] = []
        for spec in BuiltinMascotRenderer.specs {
            let image = BuiltinMascotRenderer.render(spec: spec)
            guard let data = image.pngData() else { continue }
            let hash = FaceProcessor.sha256Hex(data)
            imageCache[hash] = image
            pngDataCache[hash] = data
            loaded.append(
                FaceAsset(
                    id: spec.id,
                    name: spec.name,
                    contentHash: hash,
                    sourceKind: .builtinMascot,
                    isEnabled: true,
                    createdAt: Date(timeIntervalSince1970: 0),
                    hadPersonSegmentation: true,
                    rollCorrectionDegrees: 0
                )
            )
        }
        builtinFaces = loaded
    }

    private func saveCustomFace(asset: FaceAsset, pngData: Data) {
        let fileURL = storageDirectory.appendingPathComponent("\(asset.id).png")
        try? pngData.write(to: fileURL, options: .atomic)
        pngDataCache[asset.contentHash] = pngData
        if let img = UIImage(data: pngData) {
            imageCache[asset.contentHash] = img
        }
        customFaces.insert(asset, at: 0)
    }

    private func loadCustomFacesFromDisk() {
        guard let data = try? Data(contentsOf: manifestURL),
              let decoded = try? JSONDecoder().decode([FaceAsset].self, from: data) else {
            return
        }
        var valid: [FaceAsset] = []
        for asset in decoded {
            let fileURL = storageDirectory.appendingPathComponent("\(asset.id).png")
            if let png = try? Data(contentsOf: fileURL),
               let img = UIImage(data: png) {
                pngDataCache[asset.contentHash] = png
                imageCache[asset.contentHash] = img
                valid.append(asset)
            }
        }
        customFaces = valid
    }

    private func persistManifest() {
        if let data = try? JSONEncoder().encode(customFaces) {
            try? data.write(to: manifestURL, options: .atomic)
        }
    }
}
