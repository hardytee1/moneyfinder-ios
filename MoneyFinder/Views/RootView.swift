import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ReminderManager.self) private var reminderManager
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(CapturePreferences.setupSeenKey) private var setupSeen = false

    var body: some View {
        NavigationStack { SpendingView() }
            .sheet(isPresented: Binding(get: { !setupSeen && !ProcessInfo.processInfo.arguments.contains("-uiTesting") }, set: { setupSeen = !$0 })) {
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
