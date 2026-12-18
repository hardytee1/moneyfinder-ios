import Foundation

/// The parts of a plan that affect notifications. Comparing these shows when to reschedule.
struct PlannedPaymentSnapshot: Equatable {
    let id: UUID
    let name: String
    let kind: TransactionKind
    let amountMinorUnits: Int64
    let profile: CurrencyProfile
    let startsAt: Date
    let nextDueAt: Date
    let frequency: PlanFrequency
    let reminderLeadDays: Int

    init(_ plan: PlannedPayment) {
        id = plan.id
        name = plan.name
        kind = plan.kind
        amountMinorUnits = plan.amountMinorUnits
        profile = plan.profile
        startsAt = plan.startsAt
        nextDueAt = plan.nextDueAt
        frequency = plan.frequency
        reminderLeadDays = plan.reminderLeadDays
    }
}

struct PlannedReminder: Equatable {
    let identifier: String
    let fireAt: Date
    let title: String
    let body: String
}

enum PlannedPaymentReminders {
    static let identifierPrefix = "planned-payment."
    static let hour = 9
    /// iOS keeps 64 pending notifications per app and drops the rest. Leaves room for the daily reminder.
    static let maximumPending = 60
    /// Several due dates ahead, so reminders continue if the app isn't opened for a while.
    private static let occurrencesPerPlan = 12

    static func reminders(
        for plans: [PlannedPaymentSnapshot], now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent, locale: Locale = .autoupdatingCurrent
    ) -> [PlannedReminder] {
        let storageCalendar = SpendingDate.periodCalendar(basedOn: calendar)
        let all = plans.filter { $0.reminderLeadDays >= 0 }.flatMap { plan in
            PlanSchedule.occurrences(
                from: plan.nextDueAt, startsAt: plan.startsAt, frequency: plan.frequency,
                through: .distantFuture, limit: occurrencesPerPlan, calendar: storageCalendar
            ).compactMap { reminder(for: plan, dueAt: $0, now: now, calendar: calendar, locale: locale) }
        }
        return Array(all.sorted { ($0.fireAt, $0.identifier) < ($1.fireAt, $1.identifier) }.prefix(maximumPending))
    }

    /// If the chosen lead time has already passed, uses the next morning up to the due date.
    private static func reminder(
        for plan: PlannedPaymentSnapshot, dueAt: Date, now: Date, calendar: Calendar, locale: Locale
    ) -> PlannedReminder? {
        let dueDay = SpendingDate.pickerDate(from: dueAt, calendar: calendar)
        for daysBefore in stride(from: plan.reminderLeadDays, through: 0, by: -1) {
            guard let day = calendar.date(byAdding: .day, value: -daysBefore, to: dueDay),
                  let fireAt = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day),
                  fireAt > now else { continue }
            let amount = CurrencyAmount.formatted(
                minorUnits: plan.amountMinorUnits, profile: plan.profile, locale: locale)
            let timing = switch daysBefore {
            case 0: "today"
            case 1: "tomorrow"
            default: "in \(daysBefore) days"
            }
            let dueKey = dueAt.formatted(.iso8601.year().month().day())
            return .init(
                identifier: "\(identifierPrefix)\(plan.id.uuidString).\(dueKey)",
                fireAt: fireAt, title: plan.name,
                body: "\(amount) is \(plan.kind == .income ? "expected" : "due") \(timing).")
        }
        return nil
    }
}
