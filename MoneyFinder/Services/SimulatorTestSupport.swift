#if DEBUG
import AppIntents
import Foundation
import SwiftData

/// Opt-in UI-test storage and synthetic intake. Compiled out of Release builds.
enum SimulatorTestSupport {
    static var session: String? {
        guard ProcessInfo.processInfo.arguments.contains("-uiTesting"),
              let value = ProcessInfo.processInfo.environment["MONEYFINDER_UI_SESSION"],
              UUID(uuidString: value) != nil else { return nil }
        return value
    }
    static var directory: URL? {
        session.map { URL.applicationSupportDirectory.appending(path: "UITestSessions/\($0)") }
    }
    static var configuration: ModelConfiguration {
        guard let directory else { return ModelConfiguration() }
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        catch { fatalError("Cannot prepare isolated UI-test storage: \(error)") }
        return ModelConfiguration(url: directory.appending(path: "expenses.store"))
    }
    static func makeContainer() -> ModelContainer {
        do { return try ModelContainer(for: Expense.self, configurations: configuration) }
        catch { fatalError("Cannot open expense storage: \(error)") }
    }
    @MainActor
    static func importFixtureIfRequested() async {
        guard session != nil,
              let encoded = ProcessInfo.processInfo.environment["MONEYFINDER_UI_IMAGE"],
              let data = Data(base64Encoded: encoded) else { return }
        if #available(iOS 18, *) {
            do {
                let intent = ImportScreenshotIntent()
                intent.screenshot = IntentFile(data: data, filename: "synthetic-receipt.png", type: .png)
                _ = try await intent.perform()
            } catch { assertionFailure("Synthetic intake failed: \(error)") }
        }
    }
}
#endif
