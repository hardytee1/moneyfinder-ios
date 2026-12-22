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
    var searchText = ""

    var isSearching: Bool { !searchText.trimmed.isEmpty }

    /// A search covers every month, so a match is found wherever it is. Chosen dates still apply.
    var effectiveDateRange: DateRange { isSearching && dateRange == .month ? .all : dateRange }

    /// Filters beyond the default monthly view. The search field shows its own text, so it isn't one.
    var isNarrowed: Bool { dateRange != .month || kind != nil || accountID != nil }

    /// `today` is a canonical day.
    func interval(today: Date, calendar: Calendar) -> DateInterval? {
        switch effectiveDateRange {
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

    /// `directory` supplies the category and account names a search looks in.
    func apply(
        to transactions: [Expense], today: Date, directory: LedgerDirectory = .init(),
        calendar: Calendar = .autoupdatingCurrent, locale: Locale = .autoupdatingCurrent
    ) -> [Expense] {
        let interval = interval(today: today, calendar: SpendingDate.periodCalendar(basedOn: calendar))
        let search = TransactionSearch(searchText, locale: locale)
        return transactions.filter { entry in
            if let interval, entry.occurredAt < interval.start || entry.occurredAt >= interval.end { return false }
            if let kind, entry.kind != kind { return false }
            if let accountID, entry.accountID != accountID, entry.destinationAccountID != accountID { return false }
            return search.matches(entry, directory: directory)
        }
    }
}

/// Every word must appear in the entry's title, accounts or note, or be how its amount starts.
struct TransactionSearch {
    private struct Word {
        let text: String
        /// The word as digits with "." for the decimal separator, or nil if it can't be an amount.
        let amount: String?
    }

    private let words: [Word]

    init(_ text: String, locale: Locale) {
        let decimalSeparator = locale.decimalSeparator ?? "."
        words = text.split(whereSeparator: \.isWhitespace).map { word in
            let isAmount = word.contains(where: \.isNumber) && !word.contains(where: \.isLetter)
            // Dropping everything else lets "$1,234.50" match as well as "1234.5".
            let amount = word.compactMap { character in
                character.wholeNumberValue.map(String.init) ?? (String(character) == decimalSeparator ? "." : nil)
            }.joined()
            return Word(text: String(word), amount: isAmount && !amount.isEmpty ? amount : nil)
        }
    }

    func matches(_ entry: Expense, directory: LedgerDirectory) -> Bool {
        guard !words.isEmpty else { return true }
        let texts = [
            directory.title(for: entry), entry.note, directory.accountName(entry.accountID),
            directory.accountName(entry.destinationAccountID),
        ].compactMap { $0 }
        return words.allSatisfy { word in
            if let amount = word.amount {
                // Without decimal places the separator can only be grouping, as in "Rp 125.000".
                let start = entry.currencyFractionDigits > 0 ? amount : amount.filter { $0 != "." }
                if Self.digits(of: entry).hasPrefix(start) { return true }
            }
            return texts.contains { $0.localizedStandardContains(word.text) }
        }
    }

    /// "1234.50" for 123450 minor units with two decimal places.
    private static func digits(of entry: Expense) -> String {
        let scale = max(entry.currencyFractionDigits, 0)
        let digits = String(entry.amountMinorUnits.magnitude)
        guard scale > 0 else { return digits }
        let padded = String(repeating: "0", count: max(scale + 1 - digits.count, 0)) + digits
        return "\(padded.dropLast(scale)).\(padded.suffix(scale))"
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
