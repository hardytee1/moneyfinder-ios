import SwiftData
import XCTest
@testable import MoneyFinder

final class ExpensePersistenceTests: XCTestCase {
    @MainActor
    func testSimplifiedExpenseDefaultsAndEditsPersistInMemory() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Expense.self, configurations: configuration)
        let context = container.mainContext

        let originalDate = try XCTUnwrap(
            ISO8601DateFormatter().date(from: "2026-08-24T00:00:00Z")
        )
        let editedDate = try XCTUnwrap(
            ISO8601DateFormatter().date(from: "2026-08-25T00:00:00Z")
        )

        let expense = Expense(
            amountMinorUnits: 4_500,
            currencyCode: "USD",
            currencyFractionDigits: 2,
            occurredAt: originalDate
        )
        context.insert(expense)
        try context.save()

        var saved = try context.fetch(FetchDescriptor<Expense>())
        let initiallySaved = try XCTUnwrap(saved.first)
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(initiallySaved.amountMinorUnits, 4_500)
        XCTAssertEqual(initiallySaved.occurredAt, originalDate)
        XCTAssertEqual(initiallySaved.categoryRawValue, "uncategorized")
        XCTAssertEqual(initiallySaved.note, "")

        initiallySaved.amountMinorUnits = 5_250
        initiallySaved.occurredAt = editedDate
        try context.save()

        saved = try context.fetch(FetchDescriptor<Expense>())
        let edited = try XCTUnwrap(saved.first)
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(edited.amountMinorUnits, 5_250)
        XCTAssertEqual(edited.occurredAt, editedDate)
        XCTAssertEqual(edited.categoryRawValue, "uncategorized")
        XCTAssertEqual(edited.note, "")
    }

    @MainActor
    func testLegacyTimestampIsCanonicalizedOnlyOnce() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Expense.self, configurations: configuration)
        let context = container.mainContext
        var eastCalendar = Calendar(identifier: .gregorian)
        eastCalendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Makassar"))
        let originalDate = try XCTUnwrap(
            eastCalendar.date(from: DateComponents(year: 2026, month: 8, day: 1, hour: 0))
        )
        let expense = Expense(
            amountMinorUnits: 4_500,
            currencyCode: "USD",
            currencyFractionDigits: 2,
            occurredAt: originalDate
        )
        context.insert(expense)
        try context.save()

        let suiteName = "SpendingDateMigrationTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        SpendingDateMigration.runIfNeeded(
            in: context,
            defaults: defaults,
            calendar: eastCalendar
        )
        let canonicalDate = expense.occurredAt

        // Simulate termination after the store save but before the UserDefaults marker write.
        defaults.removePersistentDomain(forName: suiteName)
        var farEastCalendar = Calendar(identifier: .gregorian)
        farEastCalendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Pacific/Kiritimati"))
        SpendingDateMigration.runIfNeeded(
            in: context,
            defaults: defaults,
            calendar: farEastCalendar
        )

        XCTAssertEqual(expense.occurredAt, canonicalDate)
        let components = SpendingDate.periodCalendar(basedOn: farEastCalendar)
            .dateComponents([.year, .month, .day], from: expense.occurredAt)
        XCTAssertEqual(components.year, 2026)
        XCTAssertEqual(components.month, 8)
        XCTAssertEqual(components.day, 1)
    }
}
