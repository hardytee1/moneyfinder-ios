import Foundation
import Observation
import UserNotifications

enum ReminderAuthorizationState: Equatable {
    case unknown
    case allowed
    case denied
}

enum ReminderSchedule {
    static let hour = 20
    static let minute = 0

    static func dailyComponents() -> DateComponents {
        var components = DateComponents()
        components.hour = hour
        components.minute = minute
        return components
    }
}

@MainActor
@Observable
final class ReminderManager {
    static let requestIdentifier = "daily-spending-reminder"

    private let center: UNUserNotificationCenter
    private let defaults: UserDefaults
    private let enabledKey = "dailyReminderEnabled"

    private(set) var isEnabled: Bool
    private(set) var authorizationState: ReminderAuthorizationState = .unknown
    private(set) var lastErrorMessage: String?
    private var plannedPaymentSync: Task<Void, Never>?

    init(
        center: UNUserNotificationCenter = .current(),
        defaults: UserDefaults = .standard
    ) {
        self.center = center
        self.defaults = defaults
        self.isEnabled = defaults.bool(forKey: enabledKey)
    }

    func refreshAuthorizationStatus() async {
        let settings = await center.notificationSettings()
        authorizationState = Self.authorizationState(for: settings.authorizationStatus)
        if authorizationState == .denied, isEnabled {
            isEnabled = false
            defaults.set(false, forKey: enabledKey)
        }
    }

    /// Asks for permission the first time; afterwards reports the user's earlier choice.
    func requestAuthorization() async -> Bool {
        lastErrorMessage = nil
        await refreshAuthorizationStatus()
        if authorizationState == .unknown {
            do {
                let granted = try await center.requestAuthorization(options: [.alert, .sound])
                authorizationState = granted ? .allowed : .denied
            } catch {
                lastErrorMessage = "Notifications could not be enabled. Please try again."
            }
        }
        return authorizationState == .allowed
    }

    @discardableResult
    func enable() async -> Bool {
        guard await requestAuthorization() else {
            isEnabled = false
            defaults.set(false, forKey: enabledKey)
            return false
        }

        do {
            try await scheduleDailyReminder()
            isEnabled = true
            defaults.set(true, forKey: enabledKey)
            return true
        } catch {
            isEnabled = false
            defaults.set(false, forKey: enabledKey)
            lastErrorMessage = "The daily reminder could not be scheduled."
            return false
        }
    }

    func disable() {
        center.removePendingNotificationRequests(withIdentifiers: [Self.requestIdentifier])
        isEnabled = false
        defaults.set(false, forKey: enabledKey)
        lastErrorMessage = nil
    }

    func restoreScheduleIfNeeded() async {
        await refreshAuthorizationStatus()
        guard isEnabled, authorizationState == .allowed else { return }
        do {
            try await scheduleDailyReminder()
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = "The daily reminder could not be refreshed."
        }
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
            $0.hasPrefix(PlannedPaymentReminders.identifierPrefix) && !wanted.contains($0)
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

    private func scheduleDailyReminder() async throws {
        let content = UNMutableNotificationContent()
        content.title = "Quick spending check-in"
        content.body = "Log today’s spending while it’s still fresh."
        content.sound = .default

        let components = ReminderSchedule.dailyComponents()
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        let request = UNNotificationRequest(
            identifier: Self.requestIdentifier,
            content: content,
            trigger: trigger
        )
        try await center.add(request)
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
