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

    static var defaults: UserDefaults {
#if DEBUG
        if let session = SimulatorTestSupport.session {
            return UserDefaults(suiteName: "MoneyFinder.UITests.\(session)")!
        }
#endif
        return .standard
    }

    static var shouldPresentOnboarding: Bool {
#if DEBUG
        if SimulatorTestSupport.session != nil,
           !ProcessInfo.processInfo.arguments.contains("-testOnboarding") { return false }
#endif
        return !defaults.bool(forKey: setupSeenKey)
    }
}

@MainActor
enum CapturePresentation {
    static var setupCount = 0
    static var reviewCount = 0
}

struct CaptureOnboardingView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(CapturePreferences.autoSaveKey, store: CapturePreferences.defaults) private var autoSave = false
    @AppStorage(CapturePreferences.onboardingKey, store: CapturePreferences.defaults) private var completed = false
    @AppStorage(CapturePreferences.setupSeenKey, store: CapturePreferences.defaults) private var seen = false
    @AppStorage(CapturePreferences.setupStepKey, store: CapturePreferences.defaults) private var step = 0
    @State private var hasTestedCapture = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Step \(step + 1) of 5").foregroundStyle(.secondary)
                    ProgressView(value: Double(step + 1), total: 5)
                    Group {
                        switch step {
                        case 0:
                            Text("Track spending with a tap").font(.largeTitle.bold())
                            Text("After paying, show the receipt or payment confirmation and double-tap the back of your iPhone. Capture Spending sends a screenshot to MoneyFinder.")
                            Text(AIRouter.disclosure + " You can also add spending manually or import an image.")
                                .accessibilityIdentifier("captureDisclosure")
                        case 1:
                            Text("Choose how captures are saved").font(.title.bold())
                            Toggle("Automatically save eligible captures", isOn: $autoSave)
                                .accessibilityIdentifier("captureAutoSave")
                            Text("With this enabled, new completed expenses with valid details and no duplicate are added automatically. You can Undo or Edit them. Uncertain captures stay in Needs review and do not affect your total.")
                            Text("Leave this off to review every capture before saving.").foregroundStyle(.secondary)
                        case 2:
                            Text("Install Capture Spending").font(.title.bold())
                            AddCaptureShortcutButton()
                            Text("Confirm Add Shortcut in Apple’s Shortcuts app, then return here. The screenshot and MoneyFinder actions are already connected.")
                        case 3:
                            Text("Choose Back Tap").font(.title.bold())
                            Text("Open Settings → Accessibility → Touch → Back Tap → Double Tap.")
                            Text("Select Capture Spending from the shortcuts list, then return to MoneyFinder.").font(.headline)
                            Text("iOS requires you to make this selection in Settings. MoneyFinder cannot assign it automatically.").foregroundStyle(.secondary)
                        default:
                            Text("Try your first capture").font(.title.bold())
                            if hasTestedCapture {
                                Label("New capture received", systemImage: "checkmark.circle.fill")
                                    .accessibilityIdentifier("captureTestReceived")
                                Text("Finish setup to see the result on your dashboard. Receiving a capture confirms the shortcut handoff; MoneyFinder cannot inspect your Back Tap assignment.")
                            } else {
                                Text("Show a receipt or completed payment, double-tap your phone’s back, and return here. We’ll check for a new capture.")
                                Text("An old pending screenshot does not count as this test.").foregroundStyle(.secondary)
                                Button("Check for capture", action: refreshTest).accessibilityIdentifier("checkTestCapture")
                            }
                        }
                    }
                    .accessibilityElement(children: .contain)
                }
                .padding(24)
            }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button("Skip for now", action: leaveForLater).accessibilityIdentifier("skipCaptureSetup")
                    Spacer()
                    if step > 0 {
                        Button("Back") { step -= 1 }.accessibilityIdentifier("captureSetupBack")
                    }
                    Button(nextTitle, action: advance)
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("captureSetupNext")
                }
                .padding()
                .background(.regularMaterial)
            }
            .navigationTitle("Capture Finder Setup")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled()
            .onAppear {
                CapturePresentation.setupCount += 1
                step = min(max(step, 0), 4)
                if step == 4, CapturePreferences.defaults.object(forKey: CapturePreferences.testStartedAtKey) == nil {
                    CapturePreferences.defaults.set(Date.now, forKey: CapturePreferences.testStartedAtKey)
                }
                refreshTest()
            }
            .onDisappear {
                CapturePresentation.setupCount = max(0, CapturePresentation.setupCount - 1)
                NotificationCenter.default.post(name: .init("MoneyFinderSetupDismissed"), object: nil)
            }
            .onChange(of: scenePhase) { _, phase in if phase == .active { refreshTest() } }
            .onReceive(NotificationCenter.default.publisher(for: .init("MoneyFinderScreenshotReceived"))) { _ in refreshTest() }
        }
    }

    private var nextTitle: String { step < 4 ? "Next" : (hasTestedCapture ? "Finish" : "Set up later") }
    private func leaveForLater() { seen = true; dismiss() }
    private func advance() {
        if step < 4 {
            step += 1
            if step == 4 { CapturePreferences.defaults.set(Date.now, forKey: CapturePreferences.testStartedAtKey); hasTestedCapture = false }
        } else {
            if hasTestedCapture { completed = true }
            leaveForLater()
        }
    }
    private func refreshTest() {
        guard step == 4,
              let started = CapturePreferences.defaults.object(forKey: CapturePreferences.testStartedAtKey) as? Date,
              let event = CapturePreferences.defaults.object(forKey: CapturePreferences.lastCaptureEventKey) as? Date else { return }
        hasTestedCapture = event > started
    }
}
