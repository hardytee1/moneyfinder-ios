import Observation
import PhotosUI
import SwiftUI

extension Notification.Name {
    /// Posted by `ImportScreenshotIntent` after a capture is stored.
    static let captureReceived = Notification.Name("MoneyFinderScreenshotReceived")
    /// The last sheet that was holding back an incoming capture has closed.
    static let capturePresentationCleared = Notification.Name("MoneyFinderCapturePresentationCleared")
}

/// Incoming captures wait while any of these sheets is open, so a review never replaces unsaved work.
@MainActor
enum CapturePresentation {
    private static var holds: Set<UUID> = []
    static var isClear: Bool { holds.isEmpty }
    static func hold(_ id: UUID) { holds.insert(id) }
    static func release(_ id: UUID) {
        guard holds.remove(id) != nil, holds.isEmpty else { return }
        NotificationCenter.default.post(name: .capturePresentationCleared, object: nil)
    }
}

private struct CaptureHold: ViewModifier {
    let isActive: Bool
    @State private var id = UUID()
    func body(content: Content) -> some View {
        content
            .onAppear { if isActive { CapturePresentation.hold(id) } }
            .onChange(of: isActive) { _, active in
                if active { CapturePresentation.hold(id) } else { CapturePresentation.release(id) }
            }
            .onDisappear { CapturePresentation.release(id) }
    }
}

extension View {
    /// Apply to the content of every sheet. iOS can't show a capture review on top of one it doesn't know about.
    /// For a system sheet whose content isn't ours, such as the file picker, apply it to the presenting view
    /// and pass whether the sheet is open.
    func holdsIncomingCaptures(while isActive: Bool = true) -> some View { modifier(CaptureHold(isActive: isActive)) }
}

/// Pending screenshot drafts, and the one under review. Owned by `RootView`, so captures open from any tab.
@MainActor
@Observable
final class CaptureInbox {
    private(set) var pendingDrafts: [ImportDraft] = []
    private(set) var errorMessage: String?
    private(set) var isImporting = false
    var presentedDraft: ImportDraft?

    func reload() async {
        do {
            pendingDrafts = try await ImportStore.shared.drafts()
            errorMessage = nil
        } catch {
            errorMessage = "Couldn’t load pending captures. Try reopening Imports. Your saved transactions are unchanged."
        }
    }

    /// Opens the capture delivered by the Shortcut, once nothing else is on screen.
    func openIncoming() async {
        let defaults = CapturePreferences.defaults
        guard presentedDraft == nil, CapturePresentation.isClear,
              let id = defaults.string(forKey: CapturePreferences.pendingImportKey) else { return }
        do {
            guard let draft = try await ImportStore.shared.drafts().first(where: { $0.id.uuidString == id }),
                  presentedDraft == nil, CapturePresentation.isClear else { return }
            presentedDraft = draft
            if defaults.string(forKey: CapturePreferences.pendingImportKey) == id {
                defaults.removeObject(forKey: CapturePreferences.pendingImportKey)
            }
        } catch {
            errorMessage = "Couldn’t open the capture. Find it under Review screenshots."
        }
    }

    func importPhoto(_ item: PhotosPickerItem) async {
        await importImage {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw ImportError.invalidImage }
            return data
        }
    }

    /// A camera photo is a manual import, like one from Photos: it's always reviewed before it's saved.
    func importCameraPhoto(_ data: Data) async {
        await importImage { data }
    }

    private func importImage(_ load: () async throws -> Data) async {
        isImporting = true
        defer { isImporting = false }
        do {
            let data = try await load()
            let id = try await ImportStore.shared.receive(data)
            await reload()
            presentedDraft = pendingDrafts.first { $0.id == id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
