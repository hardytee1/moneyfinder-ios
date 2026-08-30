import Foundation
import SwiftData

enum SpendingDate {
    static let storageTimeZone = TimeZone(secondsFromGMT: 0)!

    static func canonicalDate(
        from date: Date,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Date {
        let source = calendar.dateComponents([.era, .year, .month, .day], from: date)
        var components = DateComponents()
        components.era = source.era
        components.year = source.year
        components.month = source.month
        components.day = source.day
        components.hour = 12
        return periodCalendar(basedOn: calendar).date(from: components) ?? date
    }

    static func pickerDate(
        from canonicalDate: Date,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Date {
        let storedComponents = periodCalendar(basedOn: calendar).dateComponents(
            [.era, .year, .month, .day],
            from: canonicalDate
        )
        var localComponents = DateComponents()
        localComponents.era = storedComponents.era
        localComponents.year = storedComponents.year
        localComponents.month = storedComponents.month
        localComponents.day = storedComponents.day
        localComponents.hour = 12
        return calendar.date(from: localComponents) ?? canonicalDate
    }

    static func isCanonical(
        _ date: Date,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Bool {
        let components = periodCalendar(basedOn: calendar).dateComponents(
            [.hour, .minute, .second],
            from: date
        )
        return components.hour == 12
            && components.minute == 0
            && components.second == 0
    }

    static func periodCalendar(
        basedOn calendar: Calendar = .autoupdatingCurrent
    ) -> Calendar {
        var storageCalendar = calendar
        storageCalendar.timeZone = storageTimeZone
        return storageCalendar
    }

    static func endOfToday(
        now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Date {
        let start = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: 1, to: start)?.addingTimeInterval(-1)
            ?? now
    }

    static func formattedDate(
        _ date: Date,
        locale: Locale = .autoupdatingCurrent,
        calendar: Calendar = .autoupdatingCurrent
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = periodCalendar(basedOn: calendar)
        formatter.timeZone = storageTimeZone
        formatter.setLocalizedDateFormatFromTemplate("EEE d MMM yyyy")
        return formatter.string(from: date)
    }

    static func periodTitle(
        for summary: PeriodSpendingSummary,
        locale: Locale = .autoupdatingCurrent,
        calendar: Calendar = .autoupdatingCurrent
    ) -> String {
        let storageCalendar = periodCalendar(basedOn: calendar)
        switch summary.period {
        case .week:
            let formatter = DateIntervalFormatter()
            formatter.locale = locale
            formatter.calendar = storageCalendar
            formatter.timeZone = storageTimeZone
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            return formatter.string(
                from: summary.interval.start,
                to: summary.interval.end.addingTimeInterval(-1)
            )
        case .month:
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.calendar = storageCalendar
            formatter.timeZone = storageTimeZone
            formatter.setLocalizedDateFormatFromTemplate("MMMM yyyy")
            return formatter.string(from: summary.interval.start)
        }
    }
}

enum SpendingDateMigration {
    private static let migrationKey = "didCanonicalizeSpendingDatesV1"

    @MainActor
    static func runIfNeeded(
        in context: ModelContext,
        defaults: UserDefaults = .standard,
        calendar: Calendar = .autoupdatingCurrent
    ) {
        guard !defaults.bool(forKey: migrationKey) else { return }

        do {
            let expenses = try context.fetch(FetchDescriptor<Expense>())
            for expense in expenses {
                guard !SpendingDate.isCanonical(expense.occurredAt, calendar: calendar) else {
                    continue
                }
                expense.occurredAt = SpendingDate.canonicalDate(
                    from: expense.occurredAt,
                    calendar: calendar
                )
            }
            try context.save()
            defaults.set(true, forKey: migrationKey)
        } catch {
            context.rollback()
        }
    }
}
