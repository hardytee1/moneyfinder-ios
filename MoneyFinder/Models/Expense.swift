import Foundation
import SwiftData

@Model
final class Expense {
    @Attribute(.unique) var id: UUID
    var amountMinorUnits: Int64
    var currencyCode: String
    var currencyFractionDigits: Int
    // Retained so existing SwiftData stores remain compatible after the UI simplification.
    // Every new entry is implicitly food and drinks, and neither field is shown in the app.
    var categoryRawValue: String
    var occurredAt: Date
    var note: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        amountMinorUnits: Int64,
        currencyCode: String,
        currencyFractionDigits: Int,
        occurredAt: Date = .now,
        createdAt: Date = .now
    ) {
        self.id = id
        self.amountMinorUnits = amountMinorUnits
        self.currencyCode = currencyCode
        self.currencyFractionDigits = currencyFractionDigits
        self.categoryRawValue = "food"
        self.occurredAt = occurredAt
        self.note = ""
        self.createdAt = createdAt
    }

    var spendingRecord: SpendingRecord {
        SpendingRecord(
            id: id,
            amountMinorUnits: amountMinorUnits,
            occurredAt: occurredAt
        )
    }
}
