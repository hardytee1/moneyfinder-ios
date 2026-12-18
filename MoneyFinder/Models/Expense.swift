import Foundation
import SwiftData

enum TransactionKind: String, Codable, CaseIterable, Identifiable {
    case payment, income, transfer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .payment: "Payment"
        case .income: "Income"
        case .transfer: "Transfer"
        }
    }

    var pluralTitle: String {
        switch self {
        case .payment: "Payments"
        case .income: "Income"
        case .transfer: "Transfers"
        }
    }
}

/// One ledger entry. The name predates income and transfers; existing stores depend on it.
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
    // Everything below was added after the first release, so each needs a default for migration.
    var kindRawValue: String = "payment"
    /// Local wall-clock time. `occurredAt` is only a calendar day. Nil when the time isn't known.
    var minuteOfDay: Int?
    var accountID: UUID?
    /// Transfers only: the account that receives the money.
    var destinationAccountID: UUID?
    /// Transfers between currencies only: what arrived, in the destination account's currency.
    var destinationAmountMinorUnits: Int64?
    @Relationship(deleteRule: .cascade, inverse: \ExpenseAttachment.expense)
    var attachment: ExpenseAttachment?

    init(
        id: UUID = UUID(),
        kind: TransactionKind = .payment,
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
        self.kindRawValue = kind.rawValue
    }

    var kind: TransactionKind {
        get { TransactionKind(rawValue: kindRawValue) ?? .payment }
        set { kindRawValue = newValue.rawValue }
    }

    var profile: CurrencyProfile {
        CurrencyProfile(code: currencyCode, fractionDigits: currencyFractionDigits)
    }

    var spendingRecord: SpendingRecord {
        SpendingRecord(
            id: id,
            amountMinorUnits: amountMinorUnits,
            occurredAt: occurredAt
        )
    }

    /// Newest first: day, then time of day, then when it was recorded.
    static func isNewer(_ lhs: Expense, _ rhs: Expense) -> Bool {
        if lhs.occurredAt != rhs.occurredAt { return lhs.occurredAt > rhs.occurredAt }
        let (left, right) = (lhs.minuteOfDay ?? -1, rhs.minuteOfDay ?? -1)
        if left != right { return left > right }
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}

/// A photo kept with a transaction. A separate model, so lists never load image data.
@Model
final class ExpenseAttachment {
    @Attribute(.externalStorage) var imageData: Data
    var expense: Expense?

    init(imageData: Data) {
        self.imageData = imageData
    }
}
