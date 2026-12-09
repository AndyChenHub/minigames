import AVFoundation
import PhotosUI
import SwiftUI
import UIKit

/// Custom Face Studio: add photos of friends, family, or pets, automatically detect & crop
/// faces to identical proportions, and play with them inside Wanted!
public struct FaceStudioView: View {
    @ObservedObject var faceStore: FaceStore
    var onDeckChanged: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ScaledMetric(relativeTo: .headline) private var heroTitleSize: CGFloat = 17
    @ScaledMetric(relativeTo: .subheadline) private var sectionTitleSize: CGFloat = 15
    @ScaledMetric(relativeTo: .footnote) private var bodyCopySize: CGFloat = 12.5
    @ScaledMetric(relativeTo: .caption) private var captionSize: CGFloat = 11.5

    @State private var selectedPickerItems: [PhotosPickerItem] = []
    @State private var showCamera = false
    @State private var showCameraDeniedAlert = false
    @State private var importErrorMessage: String? = nil
    @State private var renamingFace: FaceAsset? = nil
    @State private var renameDraft: String = ""
    @State private var showClearConfirm = false

    private let gridColumns = [
        GridItem(.adaptive(minimum: 102, maximum: 136), spacing: 12)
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

                        if let saveErr = faceStore.lastSaveError {
                            dismissibleErrorBanner(saveErr, dismissLabel: "Dismiss save error") {
                                faceStore.lastSaveError = nil
                            }
                        }

                        if let errorMsg = importErrorMessage {
                            dismissibleErrorBanner(errorMsg, dismissLabel: "Dismiss import error") {
                                importErrorMessage = nil
                            }
                        } else if let summary = faceStore.lastImportSummary, summary.facesAdded > 0 {
                            importSummaryBanner(summary)
                        }

                        activeDeckStrip

                        // Uploaded Faces Grid
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("Your faces")
                                    .font(.system(size: min(sectionTitleSize, 19), weight: .bold))
                                    .foregroundStyle(ArcadeTheme.textPrimary)
                                if !faceStore.customFaces.isEmpty {
                                    Text("\(faceStore.customFaces.count)")
                                        .font(.system(size: min(captionSize, 15), weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(ArcadeTheme.textTertiary)
                                }
                                Spacer()
                                if !faceStore.customFaces.isEmpty {
                                    Button("Clear all", role: .destructive) {
                                        showClearConfirm = true
                                    }
                                    .font(.system(size: min(bodyCopySize, 16), weight: .semibold))
                                    .padding(.horizontal, 6)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                            }
                            .accessibilityAddTraits(.isHeader)

                            if faceStore.customFaces.isEmpty {
                                VStack(spacing: 10) {
                                    Image(systemName: "person.crop.circle.badge.plus")
                                        .font(.system(size: 32, weight: .semibold))
                                        .foregroundStyle(ArcadeTheme.gold)
                                        .accessibilityHidden(true)
                                    Text("No custom faces yet")
                                        .font(.system(size: min(sectionTitleSize, 19), weight: .bold))
                                        .foregroundStyle(ArcadeTheme.textPrimary)
                                    Text("Add two or more photos of friends, family, or pets. Each face is found, straightened, and sized to match automatically.")
                                        .font(.system(size: min(bodyCopySize, 16), weight: .regular))
                                        .foregroundStyle(ArcadeTheme.textSecondary)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(24)
                                .consolePanel(cornerRadius: 20, fill: ArcadeTheme.surfaceRaised)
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
                                        .font(.system(size: min(sectionTitleSize, 18), weight: .semibold))
                                        .foregroundStyle(ArcadeTheme.textPrimary)
                                    Text("Hidden automatically once two or more custom faces are active.")
                                        .font(.system(size: min(captionSize, 15), weight: .regular))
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
                                            .accessibilityHidden(true)
                                        Text(mascot.name)
                                            .font(.system(size: min(captionSize, 14), weight: .semibold))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.82)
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
                    .frame(maxWidth: horizontalSizeClass == .regular ? 720 : .infinity)
                    .frame(maxWidth: .infinity)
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
                guard !newItems.isEmpty, !faceStore.isProcessingPhotos else { return }
                Task {
                    await processPickerItems(newItems)
                    selectedPickerItems = []
                }
            }
            .onChange(of: importErrorMessage) { _, message in
                if let message, !ArcadeTheme.isUITestQuiesce {
                    AccessibilityNotification.Announcement(message).post()
                }
            }
            .onChange(of: faceStore.lastSaveError) { _, message in
                if let message, !ArcadeTheme.isUITestQuiesce {
                    AccessibilityNotification.Announcement(message).post()
                }
            }
            .onChange(of: faceStore.lastImportSummary) { _, summary in
                if let summary, summary.facesAdded > 0, !ArcadeTheme.isUITestQuiesce {
                    AccessibilityNotification.Announcement("Added \(summary.facesAdded) face\(summary.facesAdded == 1 ? "" : "s") to your Wanted deck.").post()
                }
            }
            .sheet(isPresented: $showCamera) {
                CameraCaptureSheet { capturedImage in
                    if let img = capturedImage, !faceStore.isProcessingPhotos {
                        Task {
                            importErrorMessage = nil
                            let summary = await faceStore.importImages([img])
                            if summary.facesAdded > 0 {
                                ArcadeFeedback.shared.playFound()
                                onDeckChanged?()
                            } else {
                                importErrorMessage = "Couldn't crop a face from that photo. Try brighter light and face the camera."
                            }
                        }
                    }
                }
            }
            .alert("Camera access is off", isPresented: $showCameraDeniedAlert) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Allow camera access in Settings to snap player faces, or pick existing photos from your library.")
            }
            .alert("Rename face", isPresented: Binding(
                get: { renamingFace != nil },
                set: { if !$0 { renamingFace = nil } }
            )) {
                TextField("Name", text: $renameDraft)
                    .onChange(of: renameDraft) { _, newValue in
                        if newValue.count > 24 {
                            renameDraft = String(newValue.prefix(24))
                        }
                    }
                Button("Save") {
                    if let face = renamingFace {
                        faceStore.renameFace(id: face.id, to: renameDraft)
                        onDeckChanged?()
                    }
                    renamingFace = nil
                }
                .disabled(renameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancel", role: .cancel) { renamingFace = nil }
            } message: {
                Text("Up to 24 characters.")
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
                Image(systemName: "person.crop.rectangle.stack")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(ArcadeTheme.gold)
                    .frame(width: 44, height: 44)
                    .background(ArcadeTheme.gold.opacity(0.16), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Play Wanted! with your photos")
                        .font(.system(size: min(heroTitleSize, 22), weight: .black))
                        .fontWidth(.condensed)
                        .foregroundStyle(ArcadeTheme.textPrimary)
                    Text("Pick single or group shots. Every face is cropped and scaled to match.")
                        .font(.system(size: min(bodyCopySize, 16), weight: .regular))
                        .foregroundStyle(ArcadeTheme.textSecondary)
                }
            }

            HStack(spacing: 10) {
                PhotosPicker(
                    selection: $selectedPickerItems,
                    maxSelectionCount: 16,
                    matching: .images
                ) {
                    HStack(spacing: 8) {
                        if faceStore.isProcessingPhotos {
                            ProgressView().tint(ArcadeTheme.stageInk)
                        } else {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 15, weight: .bold))
                        }
                        Text(faceStore.isProcessingPhotos ? "Cropping faces…" : "Choose photos")
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(ArcadeTheme.stageInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(ArcadeTheme.stageWhite)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.60), lineWidth: 1)
                    )
                }
                .buttonStyle(StageActionButtonStyle(variant: .primaryWhite, cornerRadius: 13))
                .disabled(faceStore.isProcessingPhotos)
                .accessibilityIdentifier("faceStudio.uploadButton")

                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button {
                        requestCameraAndPresent()
                    } label: {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(ArcadeTheme.stageWhite)
                            .frame(width: 52, height: 48)
                    }
                    .buttonStyle(StageActionButtonStyle(variant: .secondaryBordered, cornerRadius: 13))
                    .disabled(faceStore.isProcessingPhotos)
                    .accessibilityLabel("Take a photo")
                }
            }
        }
        .padding(16)
        .consolePanel(cornerRadius: 20, fill: ArcadeTheme.surfaceRaised, borderColor: ArcadeTheme.gold.opacity(0.30))
    }

    private func importSummaryBanner(_ summary: FaceImportSummary) -> some View {
        let partialNote = summary.failures > 0
            ? " (\(summary.failures) photo\(summary.failures == 1 ? "" : "s") couldn't be cropped)"
            : ""
        return HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(ArcadeTheme.mint)
                .accessibilityHidden(true)
            Text("Added \(summary.facesAdded) face\(summary.facesAdded == 1 ? "" : "s") to your Wanted! deck\(partialNote).")
                .font(.system(size: min(bodyCopySize, 16), weight: .semibold))
                .foregroundStyle(ArcadeTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
        }
        .padding(12)
        .background(Color(hex: 0x13302B), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(ArcadeTheme.mint.opacity(0.45), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }

    private func dismissibleErrorBanner(_ message: String, dismissLabel: String, onDismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(ArcadeTheme.coral)
                .accessibilityHidden(true)
            Text(message)
                .font(.system(size: min(bodyCopySize, 16), weight: .semibold))
                .foregroundStyle(ArcadeTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ArcadeTheme.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(dismissLabel)
        }
        .padding(.leading, 12)
        .padding(.trailing, 2)
        .padding(.vertical, 6)
        .background(ArcadeTheme.coral.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(ArcadeTheme.coral.opacity(0.45), lineWidth: 1)
        )
    }

    private var activeDeckStrip: some View {
        let enabledCustomCount = faceStore.customFaces.filter(\.isEnabled).count

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Active deck")
                    .font(.system(size: min(sectionTitleSize, 18), weight: .bold))
                    .foregroundStyle(ArcadeTheme.textPrimary)
                Spacer()
                Text("\(faceStore.activeLocalDeck.count) faces")
                    .font(.system(size: min(captionSize, 15), weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(ArcadeTheme.gold)
            }

            if enabledCustomCount == 1 {
                Text("Add 1 more custom face to play exclusively with your photos.")
                    .font(.system(size: min(captionSize, 15), weight: .regular))
                    .foregroundStyle(ArcadeTheme.textSecondary)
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
                            .background(ArcadeTheme.void, in: Circle())
                            .overlay(Circle().stroke(ArcadeTheme.gold.opacity(0.55), lineWidth: 1.6))
                            .accessibilityLabel(face.name)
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
            Image(uiImage: faceStore.image(for: face))
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 72, height: 72)
                .opacity(face.isEnabled ? 1.0 : 0.35)
                .padding(6)
                .background(ArcadeTheme.surfaceWell, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityHidden(true)
                .overlay(alignment: .topLeading) {
                    Menu {
                        faceActionsMenuItems(for: face)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(ArcadeTheme.textPrimary)
                            .frame(width: 24, height: 24)
                            .background(ArcadeTheme.surfaceElevated.opacity(0.92), in: Circle())
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.9))
                            .frame(width: 44, height: 44, alignment: .topLeading)
                            .contentShape(Rectangle())
                    }
                    .offset(x: -6, y: -6)
                    .accessibilityLabel("Actions for \(face.name)")
                }
                .overlay(alignment: .topTrailing) {
                    Button {
                        ArcadeFeedback.shared.playButtonTap()
                        faceStore.toggleFaceEnabled(id: face.id)
                        onDeckChanged?()
                    } label: {
                        Image(systemName: face.isEnabled ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(face.isEnabled ? ArcadeTheme.mint : ArcadeTheme.textTertiary)
                            .background(ArcadeTheme.surfaceWell, in: Circle())
                            .frame(width: 44, height: 44, alignment: .topTrailing)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .offset(x: 6, y: -6)
                    .accessibilityLabel(face.isEnabled ? "Exclude \(face.name) from deck" : "Include \(face.name) in deck")
                }

            Text(face.name)
                .font(.system(size: min(bodyCopySize, 15.5), weight: .semibold))
                .foregroundStyle(ArcadeTheme.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)

            Text(face.hadPersonSegmentation ? "Cutout" : (face.sourceKind == .customVisionCrop ? "Auto crop" : "Centered"))
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.84)
                .foregroundStyle(face.hadPersonSegmentation ? ArcadeTheme.mint : (face.sourceKind == .customVisionCrop ? ArcadeTheme.sky : ArcadeTheme.gold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(ArcadeTheme.surfaceWell, in: Capsule())
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .consolePanel(
            cornerRadius: 17,
            fill: ArcadeTheme.surfaceRaised,
            borderColor: face.isEnabled ? ArcadeTheme.gold.opacity(0.36) : ArcadeTheme.cardBorder
        )
        .contextMenu {
            faceActionsMenuItems(for: face)
        }
    }

    @ViewBuilder
    private func faceActionsMenuItems(for face: FaceAsset) -> some View {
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

    private func requestCameraAndPresent() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            showCamera = true
        case .notDetermined:
            Task { @MainActor in
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                if granted {
                    showCamera = true
                } else {
                    showCameraDeniedAlert = true
                }
            }
        case .denied, .restricted:
            showCameraDeniedAlert = true
        @unknown default:
            showCameraDeniedAlert = true
        }
    }

    private func processPickerItems(_ items: [PhotosPickerItem]) async {
        importErrorMessage = nil
        var loadedImages: [UIImage] = []
        var loadFailures = 0
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self),
               let img = UIImage(data: data) {
                loadedImages.append(img)
            } else {
                loadFailures += 1
            }
        }
        guard !loadedImages.isEmpty else {
            importErrorMessage = "Could not load the selected photo\(items.count == 1 ? "" : "s"). Check iCloud download status and try again."
            return
        }
        let summary = await faceStore.importImages(loadedImages)
        if summary.facesAdded > 0 {
            ArcadeFeedback.shared.playFound()
            onDeckChanged?()
            if loadFailures > 0 {
                importErrorMessage = "Added \(summary.facesAdded) face\(summary.facesAdded == 1 ? "" : "s"), but \(loadFailures) photo\(loadFailures == 1 ? "" : "s") couldn't be loaded."
            }
        } else {
            let totalFailed = summary.failures + loadFailures
            importErrorMessage = "Couldn't detect a usable face in \(totalFailed) photo\(totalFailed == 1 ? "" : "s"). Try a brighter, closer shot."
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
        if UIImagePickerController.isCameraDeviceAvailable(.front) {
            picker.cameraDevice = .front
        }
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
