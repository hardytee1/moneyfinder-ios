import Foundation
import SwiftData

enum PlanFrequency: String, Codable, CaseIterable, Identifiable {
    case once, weekly, biweekly, monthly, quarterly, yearly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .once: "Never"
        case .weekly: "Every week"
        case .biweekly: "Every 2 weeks"
        case .monthly: "Every month"
        case .quarterly: "Every 3 months"
        case .yearly: "Every year"
        }
    }

    var summary: String { self == .once ? "One time" : title }

    fileprivate var step: (component: Calendar.Component, value: Int)? {
        switch self {
        case .once: nil
        case .weekly: (.day, 7)
        case .biweekly: (.day, 14)
        case .monthly: (.month, 1)
        case .quarterly: (.month, 3)
        case .yearly: (.year, 1)
        }
    }
}

/// Dates are canonical calendar days (see `SpendingDate`), so pass its storage calendar.
enum PlanSchedule {
    /// Counted from the start each time, so a plan on the 31st returns to the 31st after February.
    static func occurrence(
        _ index: Int, startsAt: Date, frequency: PlanFrequency, calendar: Calendar
    ) -> Date? {
        guard index > 0 else { return startsAt }
        guard let step = frequency.step else { return nil }
        return calendar.date(byAdding: step.component, value: step.value * index, to: startsAt)
    }

    /// The first occurrence strictly after `date`. Nil for a one-time plan that has passed.
    static func next(
        after date: Date, startsAt: Date, frequency: PlanFrequency, calendar: Calendar
    ) -> Date? {
        if startsAt > date { return startsAt }
        guard let step = frequency.step else { return nil }
        let elapsed = calendar.dateComponents([step.component], from: startsAt, to: date)
            .value(for: step.component) ?? 0
        var index = max(elapsed / step.value - 1, 1)
        while let candidate = occurrence(index, startsAt: startsAt, frequency: frequency, calendar: calendar) {
            if candidate > date { return candidate }
            index += 1
        }
        return nil
    }

    static func occurrences(
        from nextDue: Date, startsAt: Date, frequency: PlanFrequency,
        through end: Date, limit: Int, calendar: Calendar
    ) -> [Date] {
        var dates: [Date] = []
        var current: Date? = nextDue
        while let date = current, date <= end, dates.count < limit {
            dates.append(date)
            current = next(after: date, startsAt: startsAt, frequency: frequency, calendar: calendar)
        }
        return dates
    }
}

/// A subscription, bill or expected income. It reaches the ledger only when the user records it.
@Model
final class PlannedPayment {
    static let noReminder = -1

    @Attribute(.unique) var id: UUID
    var name: String
    var kindRawValue: String
    var amountMinorUnits: Int64
    var currencyCode: String
    var currencyFractionDigits: Int
    var categoryRawValue: String
    var accountID: UUID?
    var note: String
    /// Anchor for repeats. `nextDueAt` moves forward; this doesn't.
    var startsAt: Date
    var nextDueAt: Date
    var frequencyRawValue: String
    /// Days before the due date to notify, or `noReminder`.
    var reminderLeadDays: Int
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        kind: TransactionKind = .payment,
        amountMinorUnits: Int64,
        profile: CurrencyProfile,
        category: String = "uncategorized",
        accountID: UUID? = nil,
        note: String = "",
        dueAt: Date,
        frequency: PlanFrequency = .monthly,
        reminderLeadDays: Int = 1,
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.kindRawValue = kind.rawValue
        self.amountMinorUnits = amountMinorUnits
        self.currencyCode = profile.code
        self.currencyFractionDigits = profile.fractionDigits
        self.categoryRawValue = category
        self.accountID = accountID
        self.note = note
        self.startsAt = dueAt
        self.nextDueAt = dueAt
        self.frequencyRawValue = frequency.rawValue
        self.reminderLeadDays = reminderLeadDays
        self.createdAt = createdAt
    }

    var kind: TransactionKind {
        get { TransactionKind(rawValue: kindRawValue) ?? .payment }
        set { kindRawValue = newValue.rawValue }
    }

    var frequency: PlanFrequency {
        get { PlanFrequency(rawValue: frequencyRawValue) ?? .once }
        set { frequencyRawValue = newValue.rawValue }
    }

    var profile: CurrencyProfile {
        CurrencyProfile(code: currencyCode, fractionDigits: currencyFractionDigits)
    }
}
