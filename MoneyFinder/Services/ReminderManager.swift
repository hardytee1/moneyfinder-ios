import Foundation
import Observation
import UserNotifications

enum ReminderAuthorizationState: Equatable {
    case unknown
    case allowed
    case denied
}

/// Schedules reminders for planned payments that are coming due. These are the app's only notifications.
@MainActor
@Observable
final class ReminderManager {
    /// Earlier versions offered a repeating daily reminder to log spending. It keeps firing until removed.
    static let retiredDailyReminderIdentifier = "daily-spending-reminder"

    private let center: UNUserNotificationCenter

    private(set) var authorizationState: ReminderAuthorizationState = .unknown
    private var plannedPaymentSync: Task<Void, Never>?

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func refreshAuthorizationStatus() async {
        let settings = await center.notificationSettings()
        authorizationState = Self.authorizationState(for: settings.authorizationStatus)
    }

    /// Asks for permission the first time; afterwards reports the user's earlier choice.
    func requestAuthorization() async -> Bool {
        await refreshAuthorizationStatus()
        if authorizationState == .unknown,
           let granted = try? await center.requestAuthorization(options: [.alert, .sound]) {
            authorizationState = granted ? .allowed : .denied
        }
        return authorizationState == .allowed
    }

    /// Makes the pending planned-payment notifications match these plans. Waits for an earlier
    /// call to finish, so an old set can't be scheduled after a newer one.
    func syncPlannedPayments(_ plans: [PlannedPaymentSnapshot]) async {
        let previous = plannedPaymentSync
        let sync = Task {
            await previous?.value
            await replacePlannedPaymentRequests(PlannedPaymentReminders.reminders(for: plans))
        }
        plannedPaymentSync = sync
        await sync.value
    }

    private func replacePlannedPaymentRequests(_ reminders: [PlannedReminder]) async {
        let wanted = Set(reminders.map(\.identifier))
        let stale = await center.pendingNotificationRequests().map(\.identifier).filter {
            $0 == Self.retiredDailyReminderIdentifier
                || ($0.hasPrefix(PlannedPaymentReminders.identifierPrefix) && !wanted.contains($0))
        }
        center.removePendingNotificationRequests(withIdentifiers: stale)
        await refreshAuthorizationStatus()
        guard authorizationState == .allowed else { return }
        for reminder in reminders {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = .default
            let components = Calendar.autoupdatingCurrent.dateComponents(
                [.year, .month, .day, .hour, .minute], from: reminder.fireAt)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            try? await center.add(
                UNNotificationRequest(identifier: reminder.identifier, content: content, trigger: trigger))
        }
    }

    private static func authorizationState(
        for status: UNAuthorizationStatus
    ) -> ReminderAuthorizationState {
        switch status {
        case .authorized, .provisional, .ephemeral:
            .allowed
        case .denied:
            .denied
        case .notDetermined:
            .unknown
        @unknown default:
            .unknown
        }
    }
}
