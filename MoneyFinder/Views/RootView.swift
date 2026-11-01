import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ReminderManager.self) private var reminderManager
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsOnboarding = CapturePreferences.shouldPresentOnboarding

    var body: some View {
        NavigationStack { SpendingView(onboardingPresented: $showsOnboarding) }
            .defaultAppStorage(CapturePreferences.defaults)
            .sheet(isPresented: $showsOnboarding) {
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
