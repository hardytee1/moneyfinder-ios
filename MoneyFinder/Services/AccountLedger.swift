import Foundation
import SwiftData

enum AccountLedger {
    /// Balance per account: opening balance, plus money in, minus money out.
    static func balances(of accounts: [Account], transactions: [Expense]) -> [UUID: Int64] {
        let profiles = Dictionary(accounts.map { ($0.id, $0.profile) }, uniquingKeysWith: { first, _ in first })
        var balances = Dictionary(
            accounts.map { ($0.id, $0.openingBalanceMinorUnits) }, uniquingKeysWith: { first, _ in first })
        func add(_ amount: Int64, to id: UUID?, in profile: CurrencyProfile?) {
            // Amounts in another currency can't be added; the editor and restore both prevent them.
            guard let id, let accountProfile = profiles[id], profile == nil || profile == accountProfile else { return }
            balances[id] = CurrencyAmount.saturatedAdd(balances[id] ?? 0, amount)
        }
        for entry in transactions {
            switch entry.kind {
            case .payment:
                add(-entry.amountMinorUnits, to: entry.accountID, in: entry.profile)
            case .income:
                add(entry.amountMinorUnits, to: entry.accountID, in: entry.profile)
            case .transfer:
                add(-entry.amountMinorUnits, to: entry.accountID, in: entry.profile)
                if let received = entry.destinationAmountMinorUnits {
                    add(received, to: entry.destinationAccountID, in: nil)
                } else {
                    add(entry.amountMinorUnits, to: entry.destinationAccountID, in: entry.profile)
                }
            }
        }
        return balances
    }

    /// Total across active accounts, one line per currency.
    static func totals(of accounts: [Account], balances: [UUID: Int64]) -> [CurrencySpendingTotal] {
        CurrencySpendingTotals.combine(accounts.filter { !$0.isArchived }.map {
            ($0.profile, balances[$0.id] ?? $0.openingBalanceMinorUnits)
        })
    }

    static func active(_ accounts: [Account]) -> [Account] {
        accounts.filter { !$0.isArchived }.sorted {
            ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt)
        }
    }

    /// Active accounts, those with the most entries since `start` first. Ties keep the user's order.
    /// A transfer counts for both of its accounts.
    static func byActivity(_ accounts: [Account], transactions: [Expense], since start: Date) -> [Account] {
        var counts: [UUID: Int] = [:]
        for entry in transactions where entry.occurredAt >= start {
            for id in [entry.accountID, entry.destinationAccountID].compactMap({ $0 }) { counts[id, default: 0] += 1 }
        }
        return active(accounts).enumerated().sorted {
            let (first, second) = (counts[$0.element.id] ?? 0, counts[$1.element.id] ?? 0)
            return first == second ? $0.offset < $1.offset : first > second
        }.map(\.element)
    }

    /// Where an entry in this currency goes unless the user picks an account: the first one in their order.
    static func preferred(in accounts: [Account], for profile: CurrencyProfile) -> Account? {
        active(accounts).first { $0.profile == profile }
    }

    static func isUsed(_ id: UUID, transactions: [Expense]) -> Bool {
        transactions.contains { $0.accountID == id || $0.destinationAccountID == id }
    }
}

enum PlannedPaymentLedger {
    /// Adds the planned payment to the ledger and moves the plan to its next due date.
    @MainActor
    @discardableResult
    static func record(
        _ plan: PlannedPayment, on date: Date, minuteOfDay: Int?, in context: ModelContext,
        calendar: Calendar = .autoupdatingCurrent
    ) throws -> Expense {
        let entry = Expense(
            kind: plan.kind, amountMinorUnits: plan.amountMinorUnits, currencyCode: plan.currencyCode,
            currencyFractionDigits: plan.currencyFractionDigits, occurredAt: date)
        entry.minuteOfDay = minuteOfDay
        entry.categoryRawValue = plan.categoryRawValue
        entry.note = plan.note.trimmed.isEmpty ? plan.name : "\(plan.name) · \(plan.note)"
        let accounts = try context.fetch(FetchDescriptor<Account>())
        entry.accountID = accounts.first {
            $0.id == plan.accountID && !$0.isArchived && $0.profile == plan.profile
        }?.id
        context.insert(entry)
        advance(plan, in: context, calendar: calendar)
        do { try context.save() }
        catch { context.rollback(); throw error }
        return entry
    }

    /// Moves on without recording anything. A one-time plan has no next date, so it's deleted.
    @MainActor
    static func skip(
        _ plan: PlannedPayment, in context: ModelContext, calendar: Calendar = .autoupdatingCurrent
    ) throws {
        advance(plan, in: context, calendar: calendar)
        do { try context.save() }
        catch { context.rollback(); throw error }
    }

    @MainActor
    private static func advance(_ plan: PlannedPayment, in context: ModelContext, calendar: Calendar) {
        if let next = PlanSchedule.next(
            after: plan.nextDueAt, startsAt: plan.startsAt, frequency: plan.frequency,
            calendar: SpendingDate.periodCalendar(basedOn: calendar)) {
            plan.nextDueAt = next
        } else {
            context.delete(plan)
        }
    }
}
