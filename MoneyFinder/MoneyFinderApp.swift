import SwiftData
import SwiftUI

@main
struct MoneyFinderApp: App {
    @State private var reminderManager = ReminderManager()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(reminderManager)
        }
        .modelContainer(for: Expense.self)
    }
}
