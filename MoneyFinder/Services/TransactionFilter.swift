import Foundation

struct TransactionFilter: Equatable {
    enum DateRange: String, CaseIterable, Identifiable {
        case month, custom, all
        var id: String { rawValue }
        var title: String {
            switch self {
            case .month: "By Month"
            case .custom: "Date Range"
            case .all: "All Dates"
            }
        }
    }

    var dateRange: DateRange = .month
    /// A canonical day in the month to show. Nil follows the current month.
    var monthAnchor: Date?
    /// Canonical days, both included.
    var customStart: Date?
    var customEnd: Date?
    var kind: TransactionKind?
    var accountID: UUID?

    /// Filters beyond the default monthly view.
    var isNarrowed: Bool { dateRange != .month || kind != nil || accountID != nil }

    /// `today` is a canonical day.
    func interval(today: Date, calendar: Calendar) -> DateInterval? {
        switch dateRange {
        case .month:
            return PeriodSpendingCalculator.interval(for: .month, containing: monthAnchor ?? today, calendar: calendar)
        case .custom:
            let (first, last) = (customStart ?? today, customEnd ?? today)
            let start = calendar.startOfDay(for: min(first, last))
            let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: max(first, last)))
            return DateInterval(start: start, end: end ?? max(first, last))
        case .all:
            return nil
        }
    }

    func apply(to transactions: [Expense], today: Date, calendar: Calendar = .autoupdatingCurrent) -> [Expense] {
        let interval = interval(today: today, calendar: SpendingDate.periodCalendar(basedOn: calendar))
        return transactions.filter { entry in
            if let interval, entry.occurredAt < interval.start || entry.occurredAt >= interval.end { return false }
            if let kind, entry.kind != kind { return false }
            if let accountID, entry.accountID != accountID, entry.destinationAccountID != accountID { return false }
            return true
        }
    }
}

struct TransactionDay: Identifiable {
    let date: Date
    let entries: [Expense]
    var id: Date { date }

    static func group(_ transactions: [Expense], calendar: Calendar = .autoupdatingCurrent) -> [TransactionDay] {
        let storageCalendar = SpendingDate.periodCalendar(basedOn: calendar)
        return Dictionary(grouping: transactions) { storageCalendar.startOfDay(for: $0.occurredAt) }
            .map { .init(date: $0.key, entries: $0.value.sorted(by: Expense.isNewer)) }
            .sorted { $0.date > $1.date }
    }
}
