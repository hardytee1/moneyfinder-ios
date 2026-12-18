import Foundation

enum InsightPeriod: String, CaseIterable, Identifiable {
    case week
    case month
    case year

    var id: Self { self }

    var title: String {
        switch self {
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        }
    }

    fileprivate var calendarComponent: Calendar.Component {
        switch self {
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }
}

struct SpendingRecord: Identifiable, Equatable {
    let id: UUID
    let amountMinorUnits: Int64
    let occurredAt: Date
}

struct PeriodSpendingSummary: Equatable {
    let period: InsightPeriod
    let interval: DateInterval
    let records: [SpendingRecord]

    var totalMinorUnits: Int64 {
        CurrencyAmount.saturatedSum(records.map(\.amountMinorUnits))
    }
}

enum PeriodSpendingCalculator {
    static func summary(
        records: [SpendingRecord],
        period: InsightPeriod,
        containing anchor: Date,
        calendar: Calendar = .autoupdatingCurrent
    ) -> PeriodSpendingSummary {
        let interval = interval(for: period, containing: anchor, calendar: calendar)
        let periodRecords = records
            .filter { $0.occurredAt >= interval.start && $0.occurredAt < interval.end }
            .sorted {
                if $0.occurredAt == $1.occurredAt {
                    return $0.id.uuidString < $1.id.uuidString
                }
                return $0.occurredAt > $1.occurredAt
            }

        return PeriodSpendingSummary(
            period: period,
            interval: interval,
            records: periodRecords
        )
    }

    static func interval(
        for period: InsightPeriod,
        containing date: Date,
        calendar: Calendar = .autoupdatingCurrent
    ) -> DateInterval {
        if let interval = calendar.dateInterval(of: period.calendarComponent, for: date) {
            return interval
        }

        let start = calendar.startOfDay(for: date)
        let fallbackDays = switch period {
        case .week: 7
        case .month: 31
        case .year: 366
        }
        let end = calendar.date(byAdding: .day, value: fallbackDays, to: start)
            ?? start.addingTimeInterval(TimeInterval(fallbackDays * 86_400))
        return DateInterval(start: start, end: end)
    }

    static func shiftedAnchor(
        from interval: DateInterval,
        period: InsightPeriod,
        by offset: Int,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Date? {
        calendar.date(
            byAdding: period.calendarComponent,
            value: offset,
            to: interval.start
        )
    }
}
