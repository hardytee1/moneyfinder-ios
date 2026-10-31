import Foundation
import SwiftData

@Model
final class Expense {
    @Attribute(.unique) var id: UUID
    var amountMinorUnits: Int64
    var currencyCode: String
    var currencyFractionDigits: Int
    // Keep historical category values when opening an existing store.
    var categoryRawValue: String
    var occurredAt: Date
    var importFingerprint: String = ""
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
        self.categoryRawValue = "uncategorized"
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
