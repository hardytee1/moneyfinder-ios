import PhotosUI
import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ReminderManager.self) private var reminderManager
    @Environment(\.scenePhase) private var scenePhase
    @Query private var accounts: [Account]
    @Query private var categories: [CustomCategory]
    @Query private var plans: [PlannedPayment]
    @State private var router = AppRouter.shared
    @State private var inbox = CaptureInbox()
    @State private var photo: PhotosPickerItem?
    @State private var showsOnboarding = CapturePreferences.shouldPresentOnboarding

    var body: some View {
        TabView(selection: $router.tab) {
            NavigationStack { DashboardView() }
                .tabItem { Label("Dashboard", systemImage: "square.grid.2x2") }
                .tag(AppTab.dashboard)
            NavigationStack { PlanningView() }
                .tabItem { Label("Planning", systemImage: "calendar") }
                .tag(AppTab.planning)
            NavigationStack { TransactionsView() }
                .tabItem { Label("Transactions", systemImage: "list.bullet.rectangle") }
                .tag(AppTab.transactions)
            NavigationStack { StatisticsView() }
                .tabItem { Label("Statistics", systemImage: "chart.bar") }
                .tag(AppTab.statistics)
            NavigationStack { SettingsView() }
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .sheet(isPresented: $showsOnboarding) { CaptureOnboardingView() }
        .sheet(item: $router.transactionEditor) { ExpenseEditorView(request: $0) }
        .sheet(item: $inbox.presentedDraft, onDismiss: { Task { await inbox.reload() } }) {
            ImportReviewView(draft: $0)
        }
        .photosPicker(isPresented: $router.showsPhotoPicker, selection: $photo, matching: .images)
        .cameraImport(isPresented: $router.showsCamera) { await inbox.importCameraPhoto($0) }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                await inbox.importPhoto(item)
                photo = nil
            }
        }
        .task {
            SpendingDateMigration.runIfNeeded(in: modelContext)
#if DEBUG
            DebugPreviewDataSeeder.seedIfRequested(in: modelContext)
            await SimulatorTestSupport.importFixtureIfRequested()
#endif
            await refreshCaptures()
        }
        // Reschedules whenever a plan is added, changed, recorded, skipped, deleted or restored.
        // Also runs at launch, which removes the retired daily reminder.
        .task(id: plans.map(PlannedPaymentSnapshot.init)) { await syncReminders() }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                Task { await BackupService().backUpAutomaticallyIfDue(from: modelContext) }
            }
            guard newPhase == .active else { return }
            Task {
                await refreshCaptures()
                await reminderManager.refreshAuthorizationStatus()
                await syncReminders()
            }
        }
        .onChange(of: showsOnboarding) { _, visible in if !visible { Task { await refreshCaptures() } } }
        .onReceive(NotificationCenter.default.publisher(for: .captureReceived)) { _ in
            Task { await refreshCaptures() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .capturePresentationCleared)) { _ in
            Task { await refreshCaptures() }
        }
        // Must come after the sheets: a sheet only inherits what is applied outside it.
        .environment(router)
        .environment(inbox)
        .environment(\.ledgerDirectory, LedgerDirectory(categories: categories, accounts: accounts))
        .defaultAppStorage(CapturePreferences.defaults)
    }

    private func refreshCaptures() async {
        await inbox.reload()
        guard !showsOnboarding else { return }
        await inbox.openIncoming()
    }

    private func syncReminders() async {
        await reminderManager.syncPlannedPayments(plans.map(PlannedPaymentSnapshot.init))
    }
}
