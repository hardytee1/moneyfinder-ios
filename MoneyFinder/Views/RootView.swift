import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ReminderManager.self) private var reminderManager
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(CapturePreferences.onboardingKey) private var setupCompleted = false
    @AppStorage(CapturePreferences.setupStepKey) private var setupStep = 0

    var body: some View {
        NavigationStack { SpendingView() }
            .sheet(isPresented: Binding(get: { !setupCompleted }, set: { if $0 == false { setupStep = 0 } })) {
                CaptureOnboardingView()
            }
            .task {
                SpendingDateMigration.runIfNeeded(in: modelContext)
#if DEBUG
                DebugPreviewDataSeeder.seedIfRequested(in: modelContext)
                await SimulatorTestSupport.importFixtureIfRequested()
#endif
                await reminderManager.restoreScheduleIfNeeded()
            }
            .onChange(of: scenePhase) { _, newPhase in
                guard newPhase == .active else { return }
                Task { await reminderManager.refreshAuthorizationStatus() }
            }
    }
}
