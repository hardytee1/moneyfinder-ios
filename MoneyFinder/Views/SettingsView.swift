import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(CapturePreferences.autoSaveKey, store: CapturePreferences.defaults) private var autoSave = false
    @State private var showsCaptureSetup = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Your money") {
                    NavigationLink { AccountsView() } label: { Label("Accounts", systemImage: "building.columns") }
                        .accessibilityIdentifier("settingsAccounts")
                    NavigationLink { CategoriesView() } label: { Label("Categories", systemImage: "tag") }
                        .accessibilityIdentifier("settingsCategories")
                    NavigationLink { BackupView() } label: { Label("Backup & Restore", systemImage: "externaldrive") }
                        .accessibilityIdentifier("settingsBackup")
                }
                Section("Capture Finder") {
                    Toggle("Automatically save eligible captures", isOn: $autoSave)
                    Text("Completed outgoing expenses with required fields and no duplicate are saved. Every saved item remains editable; uncertain captures stay in Needs review.").font(.caption)
                    Button("Set up Capture Finder") { showsCaptureSetup = true }
                        .accessibilityIdentifier("reopenCaptureSetup")
                    NavigationLink("AI Services") { AIServicesView() }
                        .accessibilityIdentifier("aiServices")
                }
                Section {
                    ReminderControlView()
                } header: {
                    Text("Reminders")
                } footer: {
                    Text("An optional nudge to log your spending. Reminders for planned payments are set on each payment in Planning.")
                }
                Section("Optional transaction automations") {
                    Text("Shortcuts can trigger from a user-selected app notification or Wallet transaction. MoneyFinder does not currently read arbitrary notification text, and notifications may represent income, failures, refunds, or duplicates.")
                    Link("Apple: Notification and app automations", destination: URL(string: "https://support.apple.com/guide/shortcuts/apd932ff833f/ios")!)
                    Link("Apple: Wallet transaction automations", destination: URL(string: "https://support.apple.com/guide/shortcuts/apd65c67538a/ios")!)
                    Text("For now, use Back Tap Capture Finder for screenshot intake. Do not connect a notification trigger directly to the image-import action.").font(.caption).foregroundStyle(.secondary)
                }
            }
            .sheet(isPresented: $showsCaptureSetup) { CaptureOnboardingView() }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .holdsIncomingCaptures()
    }
}
