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
                .accessibilityValue(image.shapeDescription)
                .accessibilityHint("Opens the image")
                .accessibilityIdentifier("attachmentImage")
                .sheet(isPresented: $showsPreview) {
                    // Edits replace the image here; the transaction keeps it only when the form is saved.
                    ImageViewer(source: imageData, edit: Binding(get: { ImageEdit() }, set: apply), tools: .afterEditButton)
                }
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

    private func apply(_ edit: ImageEdit) {
        guard !edit.isIdentity, let imageData else { return }
        // The kept image is already at most 1600 pixels, so this is quick.
        do {
            self.imageData = try AttachmentImage.prepared(imageData, edit: edit)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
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
