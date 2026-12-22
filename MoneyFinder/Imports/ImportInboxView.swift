import PhotosUI
import SwiftUI
import UIKit

struct ImportInboxView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var drafts: [ImportDraft] = []
    @State private var selected: ImportDraft?
    @State private var photo: PhotosPickerItem?
    @State private var error: String?
    @State private var isLoading = false
    @State private var showsSetup = false
    @State private var showsCamera = false

    var body: some View {
        List {
            Section {
                Button("Set up Capture Finder") { showsSetup = true }
                PhotosPicker(selection: $photo, matching: .images) {
                    Label("Import Screenshot", systemImage: "photo.badge.plus")
                }.disabled(isLoading)
                if CameraPhoto.isAvailable {
                    Button { showsCamera = true } label: { Label("Take Photo", systemImage: "camera") }
                        .disabled(isLoading)
                }
                if isLoading { ProgressView("Importing…") }
            } footer: {
                Text("Screenshots and photos become drafts. Spending totals change only after you review and save.")
            }
            Section("Pending review") {
                if drafts.isEmpty { Text("No screenshots waiting for review.").foregroundStyle(.secondary) }
                ForEach(drafts) { draft in
                    Button { selected = draft } label: {
                        VStack(alignment: .leading) {
                            Text(draft.merchant.isEmpty ? "Screenshot" : draft.merchant)
                            Text(draft.createdAt, style: .date).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if let error { Section { Text(error).foregroundStyle(.red) } }
        }
        .sheet(isPresented: $showsSetup) { CaptureOnboardingView() }
        .navigationTitle("Imports")
        .task { await reload() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await reload() } }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                defer { photo = nil }
                await importImage {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw ImportError.invalidImage }
                    return data
                }
            }
        }
        .cameraImport(isPresented: $showsCamera) { data in await importImage { data } }
        .sheet(item: $selected, onDismiss: { Task { await reload() } }) { draft in
            ImportReviewView(draft: draft)
        }
    }

    private func importImage(_ load: () async throws -> Data) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let id = try await ImportStore.shared.receive(try await load())
            await reload()
            selected = drafts.first { $0.id == id }
        } catch { self.error = error.localizedDescription }
    }

    private func reload() async {
        do { drafts = try await ImportStore.shared.drafts(); error = nil }
        catch { self.error = "Couldn’t load imports: \(error.localizedDescription)" }
    }
}
