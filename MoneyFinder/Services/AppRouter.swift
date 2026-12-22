import Foundation
import Observation
import UserNotifications

enum AppTab: Hashable { case dashboard, planning, transactions, statistics, settings }

/// Opens the transaction form: for a new entry, or for an existing one.
struct TransactionEditorRequest: Identifiable {
    let id = UUID()
    var expense: Expense?
    var accountID: UUID?
}

/// Navigation shared between tabs. Sheets any tab can open are presented by `RootView`.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()

    var tab: AppTab = .dashboard
    var transactionFilter = TransactionFilter()
    var transactionEditor: TransactionEditorRequest?
    var showsPhotoPicker = false
    var showsCamera = false

    func showTransactions(accountID: UUID? = nil) {
        transactionFilter = TransactionFilter()
        transactionFilter.accountID = accountID
        tab = .transactions
    }
}

/// Shows reminders while the app is open, and opens Planning from a planned-payment notification.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationPresenter()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let identifier = response.notification.request.identifier
        guard identifier.hasPrefix(PlannedPaymentReminders.identifierPrefix) else { return }
        await MainActor.run { AppRouter.shared.tab = .planning }
    }
}
