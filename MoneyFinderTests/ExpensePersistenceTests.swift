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
        XCTAssertEqual(initiallySaved.categoryRawValue, "food")
        XCTAssertEqual(initiallySaved.note, "")

        initiallySaved.amountMinorUnits = 5_250
        initiallySaved.occurredAt = editedDate
        try context.save()

        saved = try context.fetch(FetchDescriptor<Expense>())
        let edited = try XCTUnwrap(saved.first)
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(edited.amountMinorUnits, 5_250)
        XCTAssertEqual(edited.occurredAt, editedDate)
        XCTAssertEqual(edited.categoryRawValue, "food")
        XCTAssertEqual(edited.note, "")
    }
}
