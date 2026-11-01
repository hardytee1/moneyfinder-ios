import SwiftData
import SwiftUI

@main
struct MoneyFinderApp: App {
#if DEBUG
    private let storage = SimulatorTestSupport.makeContainer()
#endif
    @State private var reminderManager = ReminderManager(defaults: CapturePreferences.defaults)

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(reminderManager)
        }
#if DEBUG
        .modelContainer(storage)
#else
        .modelContainer(for: Expense.self)
#endif
    }
}
