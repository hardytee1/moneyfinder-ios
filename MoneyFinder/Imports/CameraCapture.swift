import AVFoundation
import SwiftUI
import UIKit

extension View {
    /// Presents the camera. A photo arrives as upright JPEG data once the camera has closed, and is then read
    /// the same way as an imported screenshot.
    func cameraImport(isPresented: Binding<Bool>, onPhoto: @escaping (Data) async -> Void) -> some View {
        modifier(CameraImport(isPresented: isPresented, onPhoto: onPhoto))
    }
}

enum CameraPhoto {
    /// Not on a simulator, or where the camera is restricted by Screen Time.
    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    /// Well below the import limit of 40 megapixels, and plenty for reading a receipt.
    static let maxPixelSize: CGFloat = 4096

    /// An upright JPEG without metadata. Text recognition reads the pixels, not the orientation tag.
    static func jpeg(_ image: UIImage) -> Data? {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        guard pixels.width >= 1, pixels.height >= 1 else { return nil }
        let factor = min(1, maxPixelSize / max(pixels.width, pixels.height))
        let size = CGSize(width: (pixels.width * factor).rounded(), height: (pixels.height * factor).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.9) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

private struct CameraImport: ViewModifier {
    @Binding var isPresented: Bool
    let onPhoto: (Data) async -> Void
    @State private var photo: UIImage?

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $isPresented, onDismiss: deliver) {
            CameraScreen(onPhoto: { photo = $0; isPresented = false }, onClose: { isPresented = false })
                .holdsIncomingCaptures()
        }
    }

    /// Waits for the camera to close, so the review can open in its place.
    private func deliver() {
        guard let taken = photo else { return }
        photo = nil
        Task {
            guard let data = await Task.detached(priority: .userInitiated, operation: { CameraPhoto.jpeg(taken) }).value else { return }
            await onPhoto(data)
        }
    }
}

/// The camera, or a way to Settings when access was turned off.
private struct CameraScreen: View {
    let onPhoto: (UIImage) -> Void
    let onClose: () -> Void
    private let status = AVCaptureDevice.authorizationStatus(for: .video)

    var body: some View {
        if status == .denied || status == .restricted {
            NavigationStack {
                ContentUnavailableView {
                    Label("Camera Access Is Off", systemImage: "camera")
                } description: {
                    Text("To photograph a receipt or payment screen, allow MoneyFinder to use the camera in Settings.")
                } actions: {
                    if status == .denied, let settings = URL(string: UIApplication.openSettingsURLString) {
                        Button("Open Settings") { UIApplication.shared.open(settings) }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onClose) }
                }
            }
        } else {
            // iOS asks for access the first time the camera opens.
            CameraPicker(onPhoto: onPhoto, onCancel: onClose).ignoresSafeArea()
        }
    }
}

private struct CameraPicker: UIViewControllerRepresentable {
    let onPhoto: (UIImage) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {
        context.coordinator.parent = self
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var parent: CameraPicker
        init(parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onPhoto(image) } else { parent.onCancel() }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.onCancel() }
    }
}
