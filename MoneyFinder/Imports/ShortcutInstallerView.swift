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
    static let setupSeenKey = "captureSetupSeen"
    static let setupStepKey = "captureSetupStep"
    static let testStartedAtKey = "captureTestStartedAt"
    static let lastCaptureEventKey = "captureLastEvent"
}

struct CaptureOnboardingView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(CapturePreferences.autoSaveKey) private var autoSave = false
    @AppStorage(CapturePreferences.onboardingKey) private var completed = false
    @AppStorage(CapturePreferences.setupSeenKey) private var seen = false
    @AppStorage(CapturePreferences.setupStepKey) private var step = 0
    @State private var hasTestedCapture = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                ProgressView(value: Double(step + 1), total: 5)
                Group {
                    switch step {
                    case 0:
                        Text("Capture spending with Back Tap").font(.largeTitle.bold())
                        Text("MoneyFinder can receive a screenshot from the ready-made Capture Spending shortcut and keep your dashboard current.")
                    case 1:
                        Text("Choose automatic saving").font(.title.bold())
                        Toggle("Automatically save eligible captures", isOn: $autoSave)
                        Text("Only completed outgoing expenses with required fields and no exact or possible duplicate are saved. Other captures remain in Needs review.").font(.callout).foregroundStyle(.secondary)
                    case 2:
                        Text("Install Capture Spending").font(.title.bold())
                        AddCaptureShortcutButton()
                        Text("The shortcut is already connected: Take Screenshot → MoneyFinder Import Screenshot. Confirm the existing Capture Spending name in Shortcuts.")
                    case 3:
                        Text("Assign Back Tap").font(.title.bold())
                        Text("In Settings, open Accessibility → Touch → Back Tap → Double Tap, then choose Capture Spending. iOS does not provide a supported public deep link for this destination, so MoneyFinder cannot assign it for you.")
                    default:
                        Text("Test one capture").font(.title.bold())
                        Text(hasTestedCapture ? "A test capture was received. Future captures can use the choices above." : "Start a capture from Back Tap, then return here. Setup is not marked tested until MoneyFinder receives a new capture.")
                        if !hasTestedCapture { Button("Refresh for test capture") { Task { hasTestedCapture = await receivedCapture() } } }
                    }
                }
                Spacer()
                HStack {
                    Button("Skip for now") { seen = true; dismiss() }.accessibilityIdentifier("skipCaptureSetup")
                    Spacer()
                    if step > 0 { Button("Back") { step -= 1 } }
                    Button(step == 4 ? "Finish" : "Next") {
                        if step < 4 { step += 1; if step == 4 { UserDefaults.standard.set(Date.now, forKey: CapturePreferences.testStartedAtKey) } }
                        else if hasTestedCapture { completed = true; seen = true; dismiss() }
                        else { seen = true; dismiss() }
                    }.buttonStyle(.borderedProminent).accessibilityIdentifier("captureSetupNext")
                }
            }
            .padding(24)
            .navigationTitle("Capture Finder Setup")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func receivedCapture() async -> Bool {
        guard let started = UserDefaults.standard.object(forKey: CapturePreferences.testStartedAtKey) as? Date,
              let event = UserDefaults.standard.object(forKey: CapturePreferences.lastCaptureEventKey) as? Date else { return false }
        return event > started
    }
}
