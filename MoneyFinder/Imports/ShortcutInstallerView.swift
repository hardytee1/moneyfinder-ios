import SwiftUI

/// Apple's shared-shortcut page opens the complete workflow in Shortcuts for confirmation.
enum CaptureShortcut {
    static let installationURL = URL(string: "https://www.icloud.com/shortcuts/6f7d66c637fa4709a4bf664d447fcd75")!
}

struct AddCaptureShortcutButton: View {
    @Environment(\.openURL) private var openURL
    @State private var showsOpenError = false

    var body: some View {
        if #available(iOS 18, *) {
            Button {
                openURL(CaptureShortcut.installationURL) { accepted in
                    showsOpenError = !accepted
                }
            } label: {
                Label("Add Capture Shortcut", systemImage: "plus.circle.fill")
            }
            .accessibilityIdentifier("addCaptureShortcut")
            .alert("Couldn’t Open Shortcut", isPresented: $showsOpenError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Check that Shortcuts is available and that your device allows opening links, then try again.")
            }
        } else {
            Text("Capture Spending requires iOS 18 or later. You can still import screenshots manually.")
                .foregroundStyle(.secondary)
        }
    }
}

enum CapturePreferences {
    static let autoSaveKey = "captureAutoSaveEnabled"
    static let onboardingKey = "captureSetupCompleted"
}
