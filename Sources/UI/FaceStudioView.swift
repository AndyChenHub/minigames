import PhotosUI
import SwiftUI
import UIKit

/// Custom Face Studio: add photos of friends, family, or pets, automatically detect & crop
/// faces to identical proportions, and play with them inside Wanted!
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
                ConsoleBackdropView()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        uploadHeroCard

                        if let summary = faceStore.lastImportSummary, summary.facesAdded > 0 {
                            importSummaryBanner(summary)
                        }

                        activeDeckStrip

                        // Uploaded Faces Grid
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("Your faces")
                                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                                    .foregroundStyle(ArcadeTheme.textPrimary)
                                if !faceStore.customFaces.isEmpty {
                                    Text("\(faceStore.customFaces.count)")
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(ArcadeTheme.textTertiary)
                                }
                                Spacer()
                                if !faceStore.customFaces.isEmpty {
                                    Button("Clear all", role: .destructive) {
                                        showClearConfirm = true
                                    }
                                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                }
                            }

                            if faceStore.customFaces.isEmpty {
                                VStack(spacing: 10) {
                                    Image(systemName: "person.crop.circle.badge.plus")
                                        .font(.system(size: 34, weight: .semibold))
                                        .foregroundStyle(ArcadeTheme.gold)
                                    Text("No custom faces yet")
                                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                                        .foregroundStyle(ArcadeTheme.textPrimary)
                                    Text("Add two or more photos of friends, family, or pets. Each face is found, straightened, and sized to match automatically.")
                                        .font(.system(size: 13, weight: .medium, design: .rounded))
                                        .foregroundStyle(ArcadeTheme.textSecondary)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(24)
                                .consolePanel(cornerRadius: 20, fill: Color(hex: 0x15233B))
                            } else {
                                LazyVGrid(columns: gridColumns, spacing: 12) {
                                    ForEach(faceStore.customFaces) { face in
                                        customFaceTile(face)
                                    }
                                }
                            }
                        }

                        // Built-in starter mascots option
                        VStack(alignment: .leading, spacing: 12) {
                            Toggle(isOn: $faceStore.includeBuiltinsWhenCustomAvailable) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Include starter mascots")
                                        .font(.system(size: 14.5, weight: .heavy, design: .rounded))
                                        .foregroundStyle(ArcadeTheme.textPrimary)
                                    Text("Hidden automatically once two or more custom faces are active.")
                                        .font(.system(size: 12, weight: .medium, design: .rounded))
                                        .foregroundStyle(ArcadeTheme.textSecondary)
                                }
                            }
                            .tint(ArcadeTheme.gold)
                            .onChange(of: faceStore.includeBuiltinsWhenCustomAvailable) { _, _ in
                                onDeckChanged?()
                            }

                            HStack(spacing: 10) {
                                ForEach(faceStore.builtinFaces) { mascot in
                                    VStack(spacing: 5) {
                                        Image(uiImage: faceStore.image(for: mascot))
                                            .resizable()
                                            .scaledToFit()
                                            .frame(width: 50, height: 50)
                                        Text(mascot.name)
                                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.78)
                                            .foregroundStyle(ArcadeTheme.textSecondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                            }
                        }
                        .padding(16)
                        .consolePanel(cornerRadius: 20, fill: ArcadeTheme.surfaceRaised)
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
                    .foregroundStyle(ArcadeTheme.gold)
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
            .alert("Rename face", isPresented: Binding(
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
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(ArcadeTheme.gold)
                    .frame(width: 44, height: 44)
                    .background(ArcadeTheme.gold.opacity(0.16), in: RoundedRectangle(cornerRadius: 13, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Play Wanted! with your photos")
                        .font(.system(size: 16, weight: .black, design: .rounded))
                        .foregroundStyle(ArcadeTheme.textPrimary)
                    Text("Pick single or group shots. Every face is cropped and scaled to match.")
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundStyle(ArcadeTheme.textSecondary)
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
                            ProgressView().tint(ArcadeTheme.inkOnGold)
                        } else {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 15, weight: .bold))
                        }
                        Text(faceStore.isProcessingPhotos ? "Cropping faces…" : "Choose photos")
                    }
                    .font(.system(size: 15, weight: .black, design: .rounded))
                    .foregroundStyle(ArcadeTheme.inkOnGold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        ZStack {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(ArcadeTheme.goldLip)
                                .offset(y: 3)
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(ArcadeTheme.goldButtonGradient)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.36), lineWidth: 1)
                                )
                        }
                    )
                    .padding(.bottom, 3)
                }
                .disabled(faceStore.isProcessingPhotos)
                .accessibilityIdentifier("faceStudio.uploadButton")

                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button {
                        showCamera = true
                    } label: {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(ArcadeTheme.textPrimary)
                            .frame(width: 52, height: 48)
                    }
                    .buttonStyle(
                        TactileKeycapStyle(
                            fill: ArcadeTheme.surfaceElevated,
                            lipColor: Color(hex: 0x0B1324),
                            cornerRadius: 14,
                            lipHeight: 3,
                            topRimOpacity: 0.18
                        )
                    )
                    .disabled(faceStore.isProcessingPhotos)
                    .accessibilityLabel("Take a photo")
                }
            }
        }
        .padding(16)
        .consolePanel(cornerRadius: 21, fill: ArcadeTheme.surfaceRaised, borderColor: ArcadeTheme.gold.opacity(0.32))
    }

    private func importSummaryBanner(_ summary: FaceImportSummary) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(ArcadeTheme.mint)
            Text("Added \(summary.facesAdded) face\(summary.facesAdded == 1 ? "" : "s") to your Wanted! deck.")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(ArcadeTheme.textPrimary)
            Spacer()
        }
        .padding(12)
        .background(Color(hex: 0x13302B), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(ArcadeTheme.mint.opacity(0.45), lineWidth: 1)
        )
    }

    private var activeDeckStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Active deck")
                    .font(.system(size: 13.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(ArcadeTheme.textPrimary)
                Spacer()
                Text("\(faceStore.activeLocalDeck.count) faces")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.gold)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(faceStore.activeLocalDeck) { face in
                        Image(uiImage: faceStore.image(for: face))
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: 52, height: 52)
                            .padding(4)
                            .background(Color(hex: 0x09101F), in: Circle())
                            .overlay(Circle().stroke(ArcadeTheme.gold.opacity(0.55), lineWidth: 1.6))
                    }
                }
            }
        }
        .padding(14)
        .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(ArcadeTheme.cardBorder, lineWidth: 1)
        )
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
                        .foregroundStyle(face.isEnabled ? ArcadeTheme.mint : ArcadeTheme.textTertiary)
                }
            }

            Image(uiImage: faceStore.image(for: face))
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 72, height: 72)
                .opacity(face.isEnabled ? 1.0 : 0.35)
                .padding(6)
                .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            Text(face.name)
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .foregroundStyle(ArcadeTheme.textPrimary)
                .lineLimit(1)

            HStack(spacing: 5) {
                Text(face.sourceKind == .customVisionCrop ? "Auto crop" : "Centered")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(face.sourceKind == .customVisionCrop ? ArcadeTheme.sky : ArcadeTheme.gold)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(ArcadeTheme.surfaceWell, in: Capsule())

                if face.hadPersonSegmentation {
                    Text("Cutout")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ArcadeTheme.mint)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(ArcadeTheme.surfaceWell, in: Capsule())
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .consolePanel(
            cornerRadius: 17,
            fill: ArcadeTheme.surfaceRaised,
            borderColor: face.isEnabled ? ArcadeTheme.gold.opacity(0.36) : ArcadeTheme.cardBorder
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
                Label(face.isEnabled ? "Exclude from deck" : "Include in deck", systemImage: face.isEnabled ? "eye.slash" : "eye")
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
