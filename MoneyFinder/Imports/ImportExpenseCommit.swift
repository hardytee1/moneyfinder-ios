import Foundation
import SwiftData

/// The only draft-to-ledger boundary. Revalidates fields and duplicates at save time.
@MainActor
enum ImportExpenseCommit {
    static func automaticallyEligible(_ draft: ImportDraft, now: Date = .now, calendar: Calendar = .autoupdatingCurrent) -> Bool {
        guard !draft.fingerprint.isEmpty, !draft.currencyInferred, draft.source == .capture, draft.automaticSaveAllowed, !draft.automaticSaveAttempted,
              draft.extractionSucceeded, draft.isPurchase, !draft.amountNeedsReview,
              let profile = ImportValidation.profile(draft.currencyCode),
              let amount = try? CurrencyAmount.parseMinorUnits(draft.amount, profile: profile), amount > 0,
              let date = draft.date, date <= SpendingDate.canonicalDate(from: now, calendar: calendar),
              ExpenseCategory(rawValue: draft.category) != nil else { return false }
        return true
    }
    @discardableResult
    static func save(_ draft: ImportDraft, in context: ModelContext, allowSimilar: Bool, now: Date = .now, calendar: Calendar = .autoupdatingCurrent, automatic: Bool = false) throws -> Expense {
        guard (!automatic || automaticallyEligible(draft, now: now, calendar: calendar)),
              !draft.fingerprint.isEmpty,
              let profile = ImportValidation.profile(draft.currencyCode),
              let amount = try? CurrencyAmount.parseMinorUnits(draft.amount, profile: profile),
              let date = draft.date, date <= SpendingDate.canonicalDate(from: now, calendar: calendar),
              ExpenseCategory(rawValue: draft.category) != nil else { throw CommitError.invalidFields }
        let fingerprint = draft.fingerprint
        let exact = FetchDescriptor<Expense>(predicate: #Predicate { $0.importFingerprint == fingerprint })
        guard try context.fetchCount(exact) == 0 else { throw CommitError.alreadySaved }
        let code = draft.currencyCode
        let similar = FetchDescriptor<Expense>(predicate: #Predicate {
            $0.amountMinorUnits == amount && $0.currencyCode == code && $0.occurredAt == date
        })
        if (!allowSimilar || automatic), try context.fetchCount(similar) > 0 { throw CommitError.similarExpense }
        let expense = Expense(amountMinorUnits: amount, currencyCode: profile.code,
                              currencyFractionDigits: profile.fractionDigits, occurredAt: date)
        expense.categoryRawValue = draft.category
        expense.note = draft.merchant
        expense.importFingerprint = fingerprint
        context.insert(expense)
        do { try context.save() }
        catch { context.rollback(); throw error }
        return expense
    }

    enum CommitError: LocalizedError {
        case invalidFields, alreadySaved, similarExpense
        var errorDescription: String? {
            switch self {
            case .invalidFields: "Check the amount, currency, date, and category."
            case .alreadySaved: "This screenshot has already been saved. Close to remove the draft."
            case .similarExpense: "A similar expense exists. Confirm that this is a separate purchase."
            }
        }
    }
}
