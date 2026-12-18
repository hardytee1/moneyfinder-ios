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

    static func minuteOfDay(
        from date: Date,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Int {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    /// The stored day and time as a local date, for pickers. Without a time it's noon.
    static func pickerDate(
        from canonicalDate: Date,
        minuteOfDay: Int?,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Date {
        let day = pickerDate(from: canonicalDate, calendar: calendar)
        guard let minuteOfDay else { return day }
        return calendar.date(bySettingHour: minuteOfDay / 60, minute: minuteOfDay % 60, second: 0, of: day) ?? day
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

    /// Compact day and, when known, time: "17 Dec, 14:05".
    static func formattedDateTime(
        _ date: Date,
        minuteOfDay: Int?,
        locale: Locale = .autoupdatingCurrent,
        calendar: Calendar = .autoupdatingCurrent
    ) -> String {
        let storageCalendar = periodCalendar(basedOn: calendar)
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = storageCalendar
        formatter.timeZone = storageTimeZone
        formatter.setLocalizedDateFormatFromTemplate("d MMM")
        let day = formatter.string(from: date)
        guard let minuteOfDay else { return day }
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        let time = storageCalendar.startOfDay(for: date).addingTimeInterval(TimeInterval(minuteOfDay * 60))
        return "\(day), \(formatter.string(from: time))"
    }

    static func periodTitle(
        for period: InsightPeriod,
        interval: DateInterval,
        locale: Locale = .autoupdatingCurrent,
        calendar: Calendar = .autoupdatingCurrent
    ) -> String {
        let storageCalendar = periodCalendar(basedOn: calendar)
        switch period {
        case .week:
            let formatter = DateIntervalFormatter()
            formatter.locale = locale
            formatter.calendar = storageCalendar
            formatter.timeZone = storageTimeZone
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            return formatter.string(
                from: interval.start,
                to: interval.end.addingTimeInterval(-1)
            )
        case .month:
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.calendar = storageCalendar
            formatter.timeZone = storageTimeZone
            formatter.setLocalizedDateFormatFromTemplate("MMMM yyyy")
            return formatter.string(from: interval.start)
        case .year:
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.calendar = storageCalendar
            formatter.timeZone = storageTimeZone
            formatter.setLocalizedDateFormatFromTemplate("yyyy")
            return formatter.string(from: interval.start)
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
