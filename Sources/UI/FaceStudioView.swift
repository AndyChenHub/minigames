import PhotosUI
import SwiftUI
import UIKit

/// Custom Face Studio: Upload multiple photos (or snap selfies), automatically detect & crop faces
/// with Apple Vision, refine every face to identical canonical 256x256 proportions, and use them immediately in Wanted!
public struct FaceStudioView: View {
    @ObservedObject var faceStore: FaceStore
    var onDeckChanged: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var selectedPickerItems: [PhotosPickerItem] = []
    @State private var showCamera = false
    @State private var renamingFace: FaceAsset? = nil
    @State private var renameDraft: String = ""
    @State private var showClearConfirm = false

    private let gridColumns = [
        GridItem(.adaptive(minimum: 102, maximum: 132), spacing: 12)
    ]

    public init(faceStore: FaceStore, onDeckChanged: (() -> Void)? = nil) {
        self.faceStore = faceStore
        self.onDeckChanged = onDeckChanged
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                ArcadeTheme.backgroundGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        uploadHeroCard

                        if let summary = faceStore.lastImportSummary, summary.facesAdded > 0 {
                            importSummaryBanner(summary)
                        }

                        // Active Game Deck Preview Bar (proves every face is uniform in size!)
                        activeDeckStrip

                        // Custom Uploaded Faces Grid
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("YOUR FACES (\(faceStore.customFaces.count))")
                                    .font(.system(size: 12, weight: .black, design: .rounded))
                                    .tracking(1.4)
                                    .foregroundStyle(.white.opacity(0.65))
                                Spacer()
                                if !faceStore.customFaces.isEmpty {
                                    Button("Clear All", role: .destructive) {
                                        showClearConfirm = true
                                    }
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                }
                            }

                            if faceStore.customFaces.isEmpty {
                                VStack(spacing: 10) {
                                    Image(systemName: "person.crop.circle.badge.plus")
                                        .font(.system(size: 38))
                                        .foregroundStyle(ArcadeTheme.gold.opacity(0.85))
                                    Text("No custom faces yet!")
                                        .font(.system(size: 17, weight: .bold, design: .rounded))
                                        .foregroundStyle(.white)
                                    Text("Upload 2 or more photos of friends, family, or pets. Vision automatically finds each face, straightens it, removes backgrounds, and matches every head to the exact same size.")
                                        .font(.system(size: 13, weight: .medium, design: .rounded))
                                        .foregroundStyle(.white.opacity(0.68))
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(24)
                                .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            } else {
                                LazyVGrid(columns: gridColumns, spacing: 12) {
                                    ForEach(faceStore.customFaces) { face in
                                        customFaceTile(face)
                                    }
                                }
                            }
                        }

                        // Built-in starter mascots option
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle(isOn: $faceStore.includeBuiltinsWhenCustomAvailable) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Mix in Starter Mascots")
                                        .font(.system(size: 15, weight: .bold, design: .rounded))
                                        .foregroundStyle(.white)
                                    Text("Automatically hidden once you add 2+ custom faces unless enabled.")
                                        .font(.system(size: 12, weight: .medium, design: .rounded))
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                            }
                            .tint(ArcadeTheme.gold)
                            .onChange(of: faceStore.includeBuiltinsWhenCustomAvailable) { _, _ in
                                onDeckChanged?()
                            }

                            HStack(spacing: 12) {
                                ForEach(faceStore.builtinFaces) { mascot in
                                    VStack(spacing: 4) {
                                        Image(uiImage: faceStore.image(for: mascot))
                                            .resizable()
                                            .scaledToFit()
                                            .frame(width: 56, height: 56)
                                        Text(mascot.name)
                                            .font(.system(size: 11, weight: .bold, design: .rounded))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.78)
                                            .foregroundStyle(.white.opacity(0.75))
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                            }
                        }
                        .padding(16)
                        .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 20).stroke(ArcadeTheme.cardBorder, lineWidth: 1))
                    }
                    .padding(18)
                }
            }
            .navigationTitle("Face Studio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        onDeckChanged?()
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .accessibilityIdentifier("faceStudio.doneButton")
                }
            }
            .onChange(of: selectedPickerItems) { _, newItems in
                guard !newItems.isEmpty else { return }
                Task {
                    await processPickerItems(newItems)
                    selectedPickerItems = []
                }
            }
            .sheet(isPresented: $showCamera) {
                CameraCaptureSheet { capturedImage in
                    if let img = capturedImage {
                        Task {
                            _ = await faceStore.importImages([img])
                            ArcadeFeedback.shared.playFound()
                            onDeckChanged?()
                        }
                    }
                }
            }
            .alert("Rename Face", isPresented: Binding(
                get: { renamingFace != nil },
                set: { if !$0 { renamingFace = nil } }
            )) {
                TextField("Name", text: $renameDraft)
                Button("Save") {
                    if let face = renamingFace {
                        faceStore.renameFace(id: face.id, to: renameDraft)
                        onDeckChanged?()
                    }
                    renamingFace = nil
                }
                Button("Cancel", role: .cancel) { renamingFace = nil }
            }
            .confirmationDialog("Delete all custom faces?", isPresented: $showClearConfirm, titleVisibility: .visible) {
                Button("Delete All Custom Faces", role: .destructive) {
                    faceStore.deleteAllCustomFaces()
                    onDeckChanged?()
                }
                Button("Cancel", role: .cancel) {}
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Subviews

    private var uploadHeroCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "wand.and.stars.inverse")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(ArcadeTheme.gold)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Auto Face Crop & Size Match")
                        .font(.system(size: 17, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                    Text("Pick single or group photos — every face is cropped, aligned, and refined to identical size for Wanted!")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.72))
                }
            }

            HStack(spacing: 10) {
                PhotosPicker(
                    selection: $selectedPickerItems,
                    maxSelectionCount: 16,
                    matching: .images,
                    photoLibrary: .shared()
                ) {
                    HStack(spacing: 8) {
                        if faceStore.isProcessingPhotos {
                            ProgressView().tint(.black)
                        } else {
                            Image(systemName: "photo.on.rectangle.angled")
                        }
                        Text(faceStore.isProcessingPhotos ? "Refining Faces..." : "Upload Photos")
                    }
                    .font(.system(size: 15, weight: .black, design: .rounded))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(ArcadeTheme.goldButtonGradient, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                .disabled(faceStore.isProcessingPhotos)
                .accessibilityIdentifier("faceStudio.uploadButton")

                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button {
                        showCamera = true
                    } label: {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 52, height: 48)
                            .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    }
                    .disabled(faceStore.isProcessingPhotos)
                }
            }
        }
        .padding(16)
        .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(ArcadeTheme.gold.opacity(0.35), lineWidth: 1.5))
    }

    private func importSummaryBanner(_ summary: FaceImportSummary) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(ArcadeTheme.mint)
            Text("Added \(summary.facesAdded) refined face\(summary.facesAdded == 1 ? "" : "s") (256×256 uniform scale) — active in Wanted! now.")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Spacer()
        }
        .padding(12)
        .background(ArcadeTheme.mint.opacity(0.16), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(ArcadeTheme.mint.opacity(0.45), lineWidth: 1))
    }

    private var activeDeckStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("ACTIVE WANTED! DECK (\(faceStore.activeLocalDeck.count) FACES)", systemImage: "gamecontroller.fill")
                    .font(.system(size: 11, weight: .black, design: .rounded))
                    .foregroundStyle(ArcadeTheme.gold)
                Spacer()
                Text("256px uniform")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.5))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(faceStore.activeLocalDeck) { face in
                        Image(uiImage: faceStore.image(for: face))
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: 54, height: 54)
                            .padding(4)
                            .background(Color.black, in: Circle())
                            .overlay(Circle().stroke(ArcadeTheme.gold.opacity(0.55), lineWidth: 1.5))
                    }
                }
            }
        }
        .padding(14)
        .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.10), lineWidth: 1))
    }

    private func customFaceTile(_ face: FaceAsset) -> some View {
        VStack(spacing: 8) {
            HStack {
                Spacer()
                Button {
                    faceStore.toggleFaceEnabled(id: face.id)
                    onDeckChanged?()
                } label: {
                    Image(systemName: face.isEnabled ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(face.isEnabled ? ArcadeTheme.mint : .white.opacity(0.45))
                }
            }

            Image(uiImage: faceStore.image(for: face))
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 74, height: 74)
                .opacity(face.isEnabled ? 1.0 : 0.35)
                .padding(6)
                .background(Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            Text(face.name)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)

            HStack(spacing: 6) {
                Text(face.sourceKind == .customVisionCrop ? "Vision" : "Center")
                    .font(.system(size: 9, weight: .black, design: .rounded))
                    .foregroundStyle(face.sourceKind == .customVisionCrop ? ArcadeTheme.sky : ArcadeTheme.gold)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.08), in: Capsule())

                if face.hadPersonSegmentation {
                    Text("Cutout")
                        .font(.system(size: 9, weight: .black, design: .rounded))
                        .foregroundStyle(ArcadeTheme.mint)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(ArcadeTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(face.isEnabled ? ArcadeTheme.gold.opacity(0.35) : Color.white.opacity(0.08), lineWidth: 1)
        )
        .contextMenu {
            Button {
                renamingFace = face
                renameDraft = face.name
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            Button {
                faceStore.toggleFaceEnabled(id: face.id)
                onDeckChanged?()
            } label: {
                Label(face.isEnabled ? "Exclude from Deck" : "Include in Deck", systemImage: face.isEnabled ? "eye.slash" : "eye")
            }
            Button(role: .destructive) {
                faceStore.deleteFace(id: face.id)
                onDeckChanged?()
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func processPickerItems(_ items: [PhotosPickerItem]) async {
        var loadedImages: [UIImage] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self),
               let img = UIImage(data: data) {
                loadedImages.append(img)
            }
        }
        guard !loadedImages.isEmpty else { return }
        let summary = await faceStore.importImages(loadedImages)
        if summary.facesAdded > 0 {
            ArcadeFeedback.shared.playFound()
            onDeckChanged?()
        }
    }
}

// MARK: - SwiftUI Camera Capture Wrapper

private struct CameraCaptureSheet: UIViewControllerRepresentable {
    let onCapture: (UIImage?) -> Void
    @Environment(\.dismiss) private var dismiss

    init(onCapture: @escaping (UIImage?) -> Void) {
        self.onCapture = onCapture
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraDevice = .front
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: CameraCaptureSheet
        init(_ parent: CameraCaptureSheet) { self.parent = parent }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            let image = info[.originalImage] as? UIImage
            parent.onCapture(image)
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.onCapture(nil)
            parent.dismiss()
        }
    }
}
