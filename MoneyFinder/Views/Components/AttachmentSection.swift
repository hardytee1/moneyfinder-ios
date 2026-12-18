import PhotosUI
import SwiftUI
import UIKit

/// One optional photo, such as a receipt, kept with a transaction.
struct AttachmentSection: View {
    @Binding var imageData: Data?
    @State private var selection: PhotosPickerItem?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showsPreview = false

    var body: some View {
        Section {
            if let imageData, let image = UIImage(data: imageData) {
                Button { showsPreview = true } label: {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 200)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Attached image")
                .accessibilityHint("Opens the image")
                .accessibilityIdentifier("attachmentImage")
                .sheet(isPresented: $showsPreview) { AttachmentPreview(image: image) }
            }
            PhotosPicker(selection: $selection, matching: .images) {
                Label(imageData == nil ? "Add Image" : "Replace Image", systemImage: "photo.badge.plus")
            }
            .disabled(isLoading)
            .accessibilityIdentifier("addAttachment")
            if isLoading { ProgressView("Adding image…") }
            if imageData != nil {
                Button("Remove Image", systemImage: "trash", role: .destructive) { imageData = nil }
                    .accessibilityIdentifier("removeAttachment")
            }
            if let errorMessage { Text(errorMessage).font(.footnote).foregroundStyle(.red) }
        } header: {
            Text("Image")
        }
        .onChange(of: selection) { _, item in
            guard let item else { return }
            Task { await load(item) }
        }
    }

    private func load(_ item: PhotosPickerItem) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false; selection = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw AttachmentImage.AttachmentError.unreadable
            }
            imageData = try await Task.detached { try AttachmentImage.prepared(data) }.value
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct AttachmentPreview: View {
    @Environment(\.dismiss) private var dismiss
    let image: UIImage
    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let scale = min(max(zoom * pinch, 1), 5)
                ScrollView([.horizontal, .vertical]) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: geometry.size.width * scale, height: geometry.size.height * scale)
                }
                .gesture(
                    MagnifyGesture()
                        .updating($pinch) { value, state, _ in state = value.magnification }
                        .onEnded { zoom = min(max(zoom * $0.magnification, 1), 5) }
                )
            }
            .navigationTitle("Image")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
    }
}
