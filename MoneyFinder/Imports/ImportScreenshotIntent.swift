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
        let id = try await ImportStore.shared.receive(screenshot.data, source: .capture, automaticSaveAllowed: CapturePreferences.defaults.bool(forKey: CapturePreferences.autoSaveKey))
        CapturePreferences.defaults.set(Date.now, forKey: CapturePreferences.lastCaptureEventKey)
        CapturePreferences.defaults.set(id.uuidString, forKey: "pendingScreenshotImport")
        await MainActor.run { NotificationCenter.default.post(name: .init("MoneyFinderScreenshotReceived"), object: nil) }
        return .result(dialog: "Capture received. MoneyFinder will add eligible spending or keep it in Needs review.")
    }
}
