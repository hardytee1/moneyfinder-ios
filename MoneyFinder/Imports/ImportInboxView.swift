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

    var body: some View {
        List {
            Section {
                NavigationLink("Set up Capture Finder", destination: CaptureOnboardingView())
                PhotosPicker(selection: $photo, matching: .images) {
                    Label("Import Screenshot", systemImage: "photo.badge.plus")
                }.disabled(isLoading)
                if isLoading { ProgressView("Importing…") }
            } footer: {
                Text("Screenshots become drafts. Spending totals change only after you review and save.")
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
        .navigationTitle("Imports")
        .task { await reload() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await reload() } }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                isLoading = true
                defer { isLoading = false; photo = nil }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw ImportError.invalidImage }
                    let id = try await ImportStore.shared.receive(data)
                    await reload()
                    selected = drafts.first { $0.id == id }
                } catch { self.error = error.localizedDescription }
            }
        }
        .sheet(item: $selected, onDismiss: { Task { await reload() } }) { draft in
            ImportReviewView(draft: draft)
        }
    }

    private func reload() async {
        do { drafts = try await ImportStore.shared.drafts(); error = nil }
        catch { self.error = "Couldn’t load imports: \(error.localizedDescription)" }
    }
}

struct ImportSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var autoSave = UserDefaults.standard.bool(forKey: CapturePreferences.autoSaveKey)
    var body: some View {
        List {
            Section("1. Add the shortcut") {
                AddCaptureShortcutButton()
                Text("Tap Add Capture Shortcut, then confirm Add Shortcut in Apple’s Shortcuts app. The ready-made Capture Spending shortcut is already connected to MoneyFinder.")
            }
            Section("2. Choose automatic saving") {
                Toggle("Automatically save eligible captures", isOn: $autoSave)
                Text("Only completed outgoing expenses with a valid amount, currency, date, and no duplicate are saved. Unclear captures remain in Needs review.").font(.caption)
            }
            Section("3. Choose Back Tap") {
                Text("Open Settings → Accessibility → Touch → Back Tap → Double Tap, then select Capture Spending.")
                Text("MoneyFinder cannot assign Back Tap for you. Use this path if a direct Settings link is unavailable on your iOS version.")
                Text("MoneyFinder cannot open the Back Tap destination directly. This app-settings URL, when available, only opens MoneyFinder’s own settings. Use the path above.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Capture and review") {
                Text("With a completed payment on screen, double-tap the back of your iPhone. Eligible captures show an Added confirmation; uncertain captures appear in Needs review.")
                Text("Choose the shortcut in Back Tap settings. Choosing only the Screenshot system action does not send the image to MoneyFinder.")
                Text("Back Tap requires a supported iPhone. Unlock your phone first. You can also import an existing image from Imports.")
            }
            Section("On-device processing") {
                Text(ScreenshotExtraction.availabilityMessage)
                Text("MoneyFinder does not upload screenshots. Imported images are removed from its private storage after saving or discarding the draft. Originals in Photos are untouched.")
            }
        }
        .navigationTitle("Capture Finder Setup")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { UserDefaults.standard.set(autoSave, forKey: CapturePreferences.autoSaveKey); UserDefaults.standard.set(true, forKey: CapturePreferences.onboardingKey); dismiss() } } }
    }
}
