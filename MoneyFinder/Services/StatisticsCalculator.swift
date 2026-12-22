import Foundation

struct CategorySpending: Identifiable {
    let categoryRawValue: String
    let minorUnits: Int64
    /// Share of all spending in the period, 0 to 1.
    let share: Double
    var id: String { categoryRawValue }
}

struct SpendingBucket: Identifiable {
    let interval: DateInterval
    let minorUnits: Int64
    var id: String { interval.start.formatted(.iso8601) }
}

/// Spending and income in one currency for one period. Transfers are neither.
struct PeriodStatistics {
    let spentMinorUnits: Int64
    let incomeMinorUnits: Int64
    let previousSpentMinorUnits: Int64
    let categories: [CategorySpending]
    let buckets: [SpendingBucket]

    var netMinorUnits: Int64 { CurrencyAmount.saturatedAdd(incomeMinorUnits, -spentMinorUnits) }

    /// Relative change from the previous period. Nil when there's nothing to compare with.
    var changeFromPrevious: Double? {
        guard previousSpentMinorUnits > 0 else { return nil }
        return Double(spentMinorUnits) / Double(previousSpentMinorUnits) - 1
    }
}

enum StatisticsCalculator {
    /// `calendar` must be the storage calendar from `SpendingDate.periodCalendar`.
    static func statistics(
        _ transactions: [Expense], profile: CurrencyProfile, period: InsightPeriod,
        interval: DateInterval, calendar: Calendar
    ) -> PeriodStatistics {
        func entries(_ kind: TransactionKind, in range: DateInterval) -> [Expense] {
            transactions.filter {
                $0.kind == kind && $0.profile == profile
                    && $0.occurredAt >= range.start && $0.occurredAt < range.end
            }
        }
        func sum(_ entries: [Expense]) -> Int64 { CurrencyAmount.saturatedSum(entries.map(\.amountMinorUnits)) }

        let payments = entries(.payment, in: interval)
        let spent = sum(payments)
        let previousAnchor = PeriodSpendingCalculator.shiftedAnchor(
            from: interval, period: period, by: -1, calendar: calendar)
        let previous = previousAnchor.map {
            sum(entries(.payment, in: PeriodSpendingCalculator.interval(for: period, containing: $0, calendar: calendar)))
        }
        let categories = Dictionary(grouping: payments, by: \.categoryRawValue)
            .map { key, group in
                let total = sum(group)
                return CategorySpending(
                    categoryRawValue: key, minorUnits: total, share: spent > 0 ? Double(total) / Double(spent) : 0)
            }
            .sorted { ($1.minorUnits, $0.categoryRawValue) < ($0.minorUnits, $1.categoryRawValue) }

        return .init(
            spentMinorUnits: spent,
            incomeMinorUnits: sum(entries(.income, in: interval)),
            previousSpentMinorUnits: previous ?? 0,
            categories: categories,
            buckets: buckets(payments, period: period, interval: interval, calendar: calendar))
    }

    /// Days in a week or month, months in a year. Empty ones are included, so gaps stay visible.
    private static func buckets(
        _ payments: [Expense], period: InsightPeriod, interval: DateInterval, calendar: Calendar
    ) -> [SpendingBucket] {
        let component: Calendar.Component = period == .year ? .month : .day
        var buckets: [SpendingBucket] = []
        var start = interval.start
        while start < interval.end, let end = calendar.date(byAdding: component, value: 1, to: start), end > start {
            let total = CurrencyAmount.saturatedSum(
                payments.lazy.filter { $0.occurredAt >= start && $0.occurredAt < end }.map(\.amountMinorUnits))
            buckets.append(.init(interval: DateInterval(start: start, end: end), minorUnits: total))
            start = end
        }
        return buckets
    }
}
