import XCTest
@testable import MoneyFinder

final class PeriodSpendingCalculatorTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.firstWeekday = 2
        return calendar
    }

    func testWeekSummaryIncludesStartAndExcludesEnd() throws {
        let anchor = try date("2026-08-26T12:00:00Z")
        let interval = PeriodSpendingCalculator.interval(
            for: .week,
            containing: anchor,
            calendar: calendar
        )
        let records = [
            record(amount: 1_000, date: interval.start),
            record(amount: 250, date: interval.end.addingTimeInterval(-1)),
            record(amount: 9_999, date: interval.end),
            record(amount: 9_999, date: interval.start.addingTimeInterval(-1))
        ]

        let summary = PeriodSpendingCalculator.summary(
            records: records,
            period: .week,
            containing: anchor,
            calendar: calendar
        )

        XCTAssertEqual(summary.interval, interval)
        XCTAssertEqual(summary.records.count, 2)
        XCTAssertEqual(summary.totalMinorUnits, 1_250)
    }

    func testMonthSummaryUsesHalfOpenCalendarMonthBoundary() throws {
        let anchor = try date("2026-02-15T12:00:00Z")
        let records = [
            record(amount: 100, date: try date("2026-02-01T00:00:00Z")),
            record(amount: 200, date: try date("2026-02-28T23:59:59Z")),
            record(amount: 8_000, date: try date("2026-01-31T23:59:59Z")),
            record(amount: 9_000, date: try date("2026-03-01T00:00:00Z"))
        ]

        let summary = PeriodSpendingCalculator.summary(
            records: records,
            period: .month,
            containing: anchor,
            calendar: calendar
        )

        XCTAssertEqual(summary.interval.start, try date("2026-02-01T00:00:00Z"))
        XCTAssertEqual(summary.interval.end, try date("2026-03-01T00:00:00Z"))
        XCTAssertEqual(summary.records.count, 2)
        XCTAssertEqual(summary.totalMinorUnits, 300)
    }

    func testWeekRespectsCalendarFirstWeekdayAcrossYearBoundary() throws {
        var sundayCalendar = calendar
        sundayCalendar.firstWeekday = 1
        let anchor = try date("2027-01-01T12:00:00Z")

        let interval = PeriodSpendingCalculator.interval(
            for: .week,
            containing: anchor,
            calendar: sundayCalendar
        )

        XCTAssertEqual(interval.start, try date("2026-12-27T00:00:00Z"))
        XCTAssertEqual(interval.end, try date("2027-01-03T00:00:00Z"))
    }

    func testSummaryIncludesEveryEntryWhenSeveralShareTheSameDay() throws {
        let sharedDate = try date("2026-08-26T00:00:00Z")
        let records = [
            record(amount: 125, date: sharedDate),
            record(amount: 375, date: sharedDate),
            record(amount: 500, date: sharedDate)
        ]

        let summary = PeriodSpendingCalculator.summary(
            records: records,
            period: .week,
            containing: sharedDate,
            calendar: calendar
        )

        XCTAssertEqual(summary.records.count, records.count)
        XCTAssertEqual(Set(summary.records.map(\.id)), Set(records.map(\.id)))
        XCTAssertEqual(summary.totalMinorUnits, 1_000)
    }

    func testShiftedAnchorsMoveByWholeWeekAndMonth() throws {
        let weekInterval = PeriodSpendingCalculator.interval(
            for: .week,
            containing: try date("2027-01-01T12:00:00Z"),
            calendar: calendar
        )
        let previousWeek = try XCTUnwrap(
            PeriodSpendingCalculator.shiftedAnchor(
                from: weekInterval,
                period: .week,
                by: -1,
                calendar: calendar
            )
        )

        XCTAssertEqual(previousWeek, try date("2026-12-21T00:00:00Z"))

        let monthInterval = PeriodSpendingCalculator.interval(
            for: .month,
            containing: try date("2024-02-15T12:00:00Z"),
            calendar: calendar
        )
        let nextMonth = try XCTUnwrap(
            PeriodSpendingCalculator.shiftedAnchor(
                from: monthInterval,
                period: .month,
                by: 1,
                calendar: calendar
            )
        )

        XCTAssertEqual(nextMonth, try date("2024-03-01T00:00:00Z"))
    }

    func testCanonicalSpendingDateKeepsItsCalendarDayAcrossTimeZones() throws {
        var eastCalendar = calendar
        eastCalendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Makassar"))
        let selectedDate = try XCTUnwrap(
            eastCalendar.date(from: DateComponents(year: 2026, month: 8, day: 1, hour: 9))
        )
        let canonicalDate = SpendingDate.canonicalDate(
            from: selectedDate,
            calendar: eastCalendar
        )

        var westCalendar = calendar
        westCalendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let pickerDate = SpendingDate.pickerDate(
            from: canonicalDate,
            calendar: westCalendar
        )
        let pickerComponents = westCalendar.dateComponents([.year, .month, .day], from: pickerDate)
        let storedComponents = SpendingDate.periodCalendar(basedOn: westCalendar)
            .dateComponents([.year, .month, .day], from: canonicalDate)

        XCTAssertEqual(pickerComponents.year, 2026)
        XCTAssertEqual(pickerComponents.month, 8)
        XCTAssertEqual(pickerComponents.day, 1)
        XCTAssertEqual(storedComponents.year, 2026)
        XCTAssertEqual(storedComponents.month, 8)
        XCTAssertEqual(storedComponents.day, 1)
    }

    private func record(amount: Int64, date: Date) -> SpendingRecord {
        SpendingRecord(
            id: UUID(),
            amountMinorUnits: amount,
            occurredAt: date
        )
    }

    private func date(_ string: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: string))
    }
}
