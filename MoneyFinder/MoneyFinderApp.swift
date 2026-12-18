import SwiftData
import SwiftUI
import UserNotifications

@main
struct MoneyFinderApp: App {
#if DEBUG
    private let storage = SimulatorTestSupport.makeContainer()
#endif
    @State private var reminderManager = ReminderManager(defaults: CapturePreferences.defaults)

    init() {
        // Must be set before launch finishes, or the tap that opened the app is lost.
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(reminderManager)
        }
#if DEBUG
        .modelContainer(storage)
#else
        .modelContainer(for: LedgerStore.models)
#endif
    }
}
