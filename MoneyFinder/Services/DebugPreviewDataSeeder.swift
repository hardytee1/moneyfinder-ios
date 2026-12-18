#if DEBUG
import Foundation
import SwiftData

enum DebugPreviewDataSeeder {
    @MainActor
    static func seedIfRequested(in context: ModelContext) {
        guard ProcessInfo.processInfo.arguments.contains("-seedSampleData") else { return }

        var descriptor = FetchDescriptor<Expense>()
        descriptor.fetchLimit = 1
        guard (try? context.fetch(descriptor))?.isEmpty == true else { return }
        seed(in: context)
        try? context.save()
    }

    @MainActor
    private static func seed(in context: ModelContext, now: Date = .now) {
        let currency = AppCurrency.current()
        let storageCalendar = SpendingDate.periodCalendar()
        let today = SpendingDate.canonicalDate(from: now)
        let scale = (0..<currency.fractionDigits).reduce(Int64(1)) { value, _ in value * 10 }
        // Amounts below are in dollars; other currencies get roughly similar everyday figures.
        func amount(_ dollars: Int64) -> Int64 { dollars * scale * (currency.code == "IDR" ? 15_000 : 1) }
        func day(_ offset: Int) -> Date { storageCalendar.date(byAdding: .day, value: offset, to: today) ?? today }

        let bank = Account(name: "Everyday Bank", type: .bank, color: .blue, profile: currency,
                           openingBalanceMinorUnits: amount(2_400), sortOrder: 0)
        let wallet = Account(name: "Cash", type: .cash, color: .green, profile: currency,
                             openingBalanceMinorUnits: amount(80), sortOrder: 1)
        let card = Account(name: "Credit Card", type: .card, color: .purple, profile: currency,
                           openingBalanceMinorUnits: -amount(150), sortOrder: 2)
        [bank, wallet, card].forEach(context.insert)

        func add(_ kind: TransactionKind, _ dollars: Int64, _ category: String, _ note: String, daysAgo: Int,
                 at minuteOfDay: Int, from account: Account, to destination: Account? = nil) {
            let entry = Expense(
                kind: kind, amountMinorUnits: amount(dollars), currencyCode: currency.code,
                currencyFractionDigits: currency.fractionDigits, occurredAt: day(-daysAgo))
            entry.categoryRawValue = category
            entry.note = note
            entry.minuteOfDay = minuteOfDay
            entry.accountID = account.id
            entry.destinationAccountID = destination?.id
            context.insert(entry)
        }
        add(.payment, 18, "food", "Lunch with Sam", daysAgo: 0, at: 12 * 60 + 35, from: wallet)
        add(.payment, 7, "transport", "", daysAgo: 0, at: 8 * 60 + 10, from: bank)
        add(.payment, 54, "groceries", "Weekly shop", daysAgo: 1, at: 18 * 60 + 5, from: card)
        add(.payment, 11, "entertainment", "Cinema", daysAgo: 2, at: 20 * 60, from: card)
        add(.transfer, 100, "uncategorized", "Cash withdrawal", daysAgo: 3, at: 10 * 60 + 20, from: bank, to: wallet)
        add(.payment, 32, "shopping", "T-shirt", daysAgo: 5, at: 15 * 60 + 45, from: bank)
        add(.income, 2_100, "income.salary", "Monthly salary", daysAgo: 8, at: 9 * 60, from: bank)
        add(.payment, 61, "bills", "Electricity", daysAgo: 9, at: 11 * 60, from: bank)
        add(.payment, 14, "health", "Pharmacy", daysAgo: 13, at: 16 * 60 + 30, from: wallet)
        add(.payment, 22, "food", "", daysAgo: 19, at: 19 * 60 + 15, from: card)
        add(.payment, 48, "groceries", "Weekly shop", daysAgo: 28, at: 17 * 60 + 50, from: card)
        add(.payment, 29, "food", "Dinner", daysAgo: 35, at: 20 * 60 + 40, from: bank)

        func plan(_ name: String, _ dollars: Int64, _ category: String, dueIn days: Int, _ frequency: PlanFrequency) {
            context.insert(PlannedPayment(
                name: name, amountMinorUnits: amount(dollars), profile: currency, category: category,
                accountID: bank.id, dueAt: day(days), frequency: frequency))
        }
        plan("Internet", 35, "bills", dueIn: -1, .monthly)
        plan("Claude subscription", 20, "entertainment", dueIn: 3, .monthly)
        plan("Netflix", 15, "entertainment", dueIn: 9, .monthly)

        context.insert(Budget(name: "Eating out", amountMinorUnits: amount(100), profile: currency, categories: ["food"]))
        context.insert(Budget(name: "Shopping", amountMinorUnits: amount(25), profile: currency, categories: ["shopping"]))
        context.insert(Budget(name: "Everything", amountMinorUnits: amount(600), profile: currency))
    }
}
#endif
