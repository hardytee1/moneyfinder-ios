import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ReminderManager.self) private var reminderManager
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack { SpendingView() }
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
