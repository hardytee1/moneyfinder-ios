import Foundation
import AppIntents
import UniformTypeIdentifiers

@available(iOS 18, *)
struct ImportScreenshotIntent: AppIntent {
    static var title: LocalizedStringResource = "Import Screenshot"
    static var description = IntentDescription("Send a receipt or payment screenshot to MoneyFinder for review.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Screenshot", supportedContentTypes: [.image])
    var screenshot: IntentFile

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let id = try await ImportStore.shared.receive(screenshot.data)
        try await ImportStore.shared.markCapture(id)
        UserDefaults.standard.set(Date.now, forKey: CapturePreferences.lastCaptureEventKey)
        UserDefaults.standard.set(id.uuidString, forKey: "pendingScreenshotImport")
        await MainActor.run { NotificationCenter.default.post(name: .init("MoneyFinderScreenshotReceived"), object: nil) }
        return .result(dialog: "Screenshot added to MoneyFinder. Open Imports to review and save it.")
    }
}
