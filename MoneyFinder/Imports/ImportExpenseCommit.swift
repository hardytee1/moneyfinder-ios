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
              (0..<1440).contains(draft.minuteOfDay ?? 0),
              ExpenseCategory(rawValue: draft.category) != nil else { throw CommitError.invalidFields }
        let fingerprint = draft.fingerprint
        let exact = FetchDescriptor<Expense>(predicate: #Predicate { $0.importFingerprint == fingerprint })
        guard try context.fetchCount(exact) == 0 else { throw CommitError.alreadySaved }
        let code = draft.currencyCode
        let similar = FetchDescriptor<Expense>(predicate: #Predicate {
            $0.amountMinorUnits == amount && $0.currencyCode == code && $0.occurredAt == date
        })
        if (!allowSimilar || automatic), try context.fetchCount(similar) > 0 { throw CommitError.similarExpense }
        // Every imported entry keeps its screenshot, as the user rotated and cropped it, reduced and without
        // metadata like any other attachment.
        guard let screenshot = draft.imageData,
              let attachment = try? AttachmentImage.prepared(screenshot, edit: draft.imageEdit) else { throw CommitError.screenshotUnavailable }
        let expense = Expense(amountMinorUnits: amount, currencyCode: profile.code,
                              currencyFractionDigits: profile.fractionDigits, occurredAt: date)
        expense.categoryRawValue = draft.category
        expense.note = draft.merchant
        expense.importFingerprint = fingerprint
        expense.minuteOfDay = draft.minuteOfDay
        expense.accountID = account(for: draft, in: try context.fetch(FetchDescriptor<Account>()))?.id
        context.insert(expense)
        expense.setAttachment(attachment)
        do { try context.save() }
        catch { context.rollback(); throw error }
        return expense
    }

    /// The account a draft would be saved to. A choice in another currency, or a removed account, doesn't count.
    static func account(for draft: ImportDraft, in accounts: [Account]) -> Account? {
        guard let profile = ImportValidation.profile(draft.currencyCode) else { return nil }
        if draft.accountChosen {
            guard let id = draft.accountID else { return nil }
            if let chosen = accounts.first(where: { $0.id == id && !$0.isArchived && $0.profile == profile }) { return chosen }
        }
        return AccountLedger.preferred(in: accounts, for: profile)
    }

    enum CommitError: LocalizedError {
        case invalidFields, alreadySaved, similarExpense, screenshotUnavailable
        var errorDescription: String? {
            switch self {
            case .invalidFields: "Check the amount, currency, date, and category."
            case .alreadySaved: "This screenshot has already been saved. Close to remove the draft."
            case .similarExpense: "A similar expense exists. Confirm that this is a separate purchase."
            case .screenshotUnavailable: "The screenshot couldn’t be kept with this expense. Discard this draft and import it again."
            }
        }
    }
}
