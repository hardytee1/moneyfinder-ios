import SwiftData
import UIKit
import XCTest
@testable import MoneyFinder

@MainActor
final class LedgerTests: XCTestCase {
    private let usd = CurrencyProfile(code: "USD", fractionDigits: 2)
    private let idr = CurrencyProfile(code: "IDR", fractionDigits: 0)
    private let calendar = SpendingDate.periodCalendar(basedOn: Calendar(identifier: .gregorian))

    /// A context doesn't keep its container alive, and using one without it crashes.
    private var containers: [ModelContainer] = []

    private func makeContainer() throws -> ModelContainer {
        let container = try LedgerStore.makeContainer(ModelConfiguration(isStoredInMemoryOnly: true))
        containers.append(container)
        return container
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func entry(
        _ kind: TransactionKind, _ amount: Int64, _ profile: CurrencyProfile, on date: Date? = nil,
        category: String = "uncategorized", from source: Account? = nil, to destination: Account? = nil,
        received: Int64? = nil
    ) -> Expense {
        let entry = Expense(
            kind: kind, amountMinorUnits: amount, currencyCode: profile.code,
            currencyFractionDigits: profile.fractionDigits, occurredAt: date ?? day(2026, 12, 17))
        entry.categoryRawValue = category
        entry.accountID = source?.id
        entry.destinationAccountID = destination?.id
        entry.destinationAmountMinorUnits = received
        return entry
    }

    // MARK: Accounts

    func testBalancesFollowPaymentsIncomeAndTransfers() {
        let bank = Account(name: "Bank", profile: usd, openingBalanceMinorUnits: 100_000)
        let cash = Account(name: "Cash", profile: usd)
        let rupiah = Account(name: "Rupiah", profile: idr)
        let balances = AccountLedger.balances(of: [bank, cash, rupiah], transactions: [
            entry(.payment, 2_500, usd, from: bank),
            entry(.income, 10_000, usd, from: bank),
            entry(.transfer, 5_000, usd, from: bank, to: cash),
            entry(.transfer, 1_000, usd, from: bank, to: rupiah, received: 163_000),
            entry(.payment, 999, usd),
        ])
        XCTAssertEqual(balances[bank.id], 101_500)
        XCTAssertEqual(balances[cash.id], 5_000)
        XCTAssertEqual(balances[rupiah.id], 163_000, "A transfer between currencies adds what arrived")
        let totals = AccountLedger.totals(of: [bank, cash, rupiah], balances: balances)
        XCTAssertEqual(totals.map(\.profile), [idr, usd])
        XCTAssertEqual(totals.map(\.minorUnits), [163_000, 106_500])
    }

    func testAmountsInAnotherCurrencyNeverReachABalance() {
        let bank = Account(name: "Bank", profile: usd, openingBalanceMinorUnits: 100)
        let balances = AccountLedger.balances(of: [bank], transactions: [entry(.payment, 50, idr, from: bank)])
        XCTAssertEqual(balances[bank.id], 100)
    }

    func testPreferredAccountIsTheFirstActiveOneInTheCurrency() {
        let archived = Account(name: "Old", profile: usd, sortOrder: 0, isArchived: true)
        let rupiah = Account(name: "Rupiah", profile: idr, sortOrder: 1)
        let second = Account(name: "Second", profile: usd, sortOrder: 3)
        let first = Account(name: "First", profile: usd, sortOrder: 2)
        let accounts = [archived, rupiah, second, first]
        XCTAssertEqual(AccountLedger.preferred(in: accounts, for: usd)?.id, first.id)
        XCTAssertEqual(AccountLedger.preferred(in: accounts, for: idr)?.id, rupiah.id)
        XCTAssertNil(AccountLedger.preferred(in: accounts, for: .init(code: "EUR", fractionDigits: 2)))
    }

    func testZeroIsOnlyAcceptedWhereAllowed() throws {
        let locale = Locale(identifier: "en_US")
        XCTAssertThrowsError(try CurrencyAmount.parseMinorUnits("0", profile: usd, locale: locale))
        XCTAssertEqual(try CurrencyAmount.parseMinorUnits("0.00", profile: usd, locale: locale, allowsZero: true), 0)
        XCTAssertThrowsError(try CurrencyAmount.parseMinorUnits("-1", profile: usd, locale: locale, allowsZero: true))
    }

    // MARK: Captures

    func testCaptureIsSavedToTheMatchingAccountWithItsTime() throws {
        let context = try makeContainer().mainContext
        let dollars = Account(name: "Dollars", profile: usd, sortOrder: 0)
        let rupiah = Account(name: "Rupiah", profile: idr, sortOrder: 1)
        let other = Account(name: "Other rupiah", profile: idr, sortOrder: 2)
        [dollars, rupiah, other].forEach(context.insert)
        let now = Date.now
        func draft(_ fingerprint: String, _ amount: String) -> ImportDraft {
            var draft = ImportDraft(fingerprint: fingerprint)
            draft.source = .capture
            draft.createdAt = now
            draft.amount = amount
            draft.currencyCode = "IDR"
            draft.date = SpendingDate.canonicalDate(from: now)
            return draft
        }
        let saved = try ImportExpenseCommit.save(draft("default", "1000"), in: context, allowSimilar: false, now: now)
        XCTAssertEqual(saved.accountID, rupiah.id)
        XCTAssertEqual(saved.kind, .payment)
        XCTAssertEqual(saved.minuteOfDay, SpendingDate.minuteOfDay(from: now))

        var chosen = draft("chosen", "2000")
        chosen.accountChosen = true
        chosen.accountID = other.id
        XCTAssertEqual(try ImportExpenseCommit.save(chosen, in: context, allowSimilar: false, now: now).accountID, other.id)

        var none = draft("none", "3000")
        none.accountChosen = true
        XCTAssertNil(try ImportExpenseCommit.save(none, in: context, allowSimilar: false, now: now).accountID)

        var mismatched = draft("mismatched", "4000")
        mismatched.accountChosen = true
        mismatched.accountID = dollars.id
        XCTAssertEqual(
            try ImportExpenseCommit.save(mismatched, in: context, allowSimilar: false, now: now).accountID, rupiah.id,
            "Rupiah must never be saved to a dollar account")

        var imported = draft("imported", "5000")
        imported.source = .manual
        XCTAssertNil(try ImportExpenseCommit.save(imported, in: context, allowSimilar: false, now: now).minuteOfDay,
                     "An imported photo may be old, so its time isn't known")
    }

    // MARK: Transactions

    func testDefaultFilterShowsTheCurrentMonthAndNarrows() {
        let account = Account(name: "Bank", profile: usd)
        let other = Account(name: "Cash", profile: usd)
        let today = day(2026, 12, 17)
        let december = entry(.payment, 1, usd, on: day(2026, 12, 1), from: account)
        let income = entry(.income, 2, usd, on: day(2026, 12, 31), from: other)
        let transfer = entry(.transfer, 3, usd, on: today, from: other, to: account)
        let november = entry(.payment, 4, usd, on: day(2026, 11, 30))
        let all = [december, income, transfer, november]
        func amounts(_ filter: TransactionFilter) -> Set<Int64> {
            Set(filter.apply(to: all, today: today, calendar: calendar).map(\.amountMinorUnits))
        }
        var filter = TransactionFilter()
        XCTAssertFalse(filter.isNarrowed)
        XCTAssertEqual(amounts(filter), [1, 2, 3])
        filter.kind = .income
        XCTAssertEqual(amounts(filter), [2])
        filter.kind = nil
        filter.accountID = account.id
        XCTAssertEqual(amounts(filter), [1, 3], "Transfers into an account belong to it too")
        filter = TransactionFilter(monthAnchor: day(2026, 11, 2))
        XCTAssertEqual(amounts(filter), [4])
        filter = TransactionFilter(dateRange: .all)
        XCTAssertEqual(amounts(filter), [1, 2, 3, 4])
        filter = TransactionFilter(dateRange: .custom, customStart: day(2026, 12, 1), customEnd: day(2026, 11, 30))
        XCTAssertEqual(amounts(filter), [1, 4], "Both days count, in either order")
    }

    func testDaysAreNewestFirstAndOrderedByTime() {
        let early = entry(.payment, 1, usd, on: day(2026, 12, 17)); early.minuteOfDay = 60
        let late = entry(.payment, 2, usd, on: day(2026, 12, 17)); late.minuteOfDay = 1200
        let untimed = entry(.payment, 3, usd, on: day(2026, 12, 17))
        let yesterday = entry(.payment, 4, usd, on: day(2026, 12, 16)); yesterday.minuteOfDay = 1300
        let days = TransactionDay.group([yesterday, untimed, early, late], calendar: calendar)
        XCTAssertEqual(days.map { $0.entries.map(\.amountMinorUnits) }, [[2, 1, 3], [4]])
    }

    func testDateAndTimeUseTheStoredDayInEveryTimeZone() throws {
        for identifier in ["Pacific/Kiritimati", "Pacific/Pago_Pago"] {
            var local = Calendar(identifier: .gregorian)
            local.timeZone = try XCTUnwrap(TimeZone(identifier: identifier))
            let picked = try XCTUnwrap(local.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 23, minute: 5)))
            let stored = SpendingDate.canonicalDate(from: picked, calendar: local)
            let minute = SpendingDate.minuteOfDay(from: picked, calendar: local)
            XCTAssertEqual(stored, day(2026, 12, 17))
            XCTAssertEqual(minute, 23 * 60 + 5)
            XCTAssertEqual(SpendingDate.pickerDate(from: stored, minuteOfDay: minute, calendar: local), picked)
            let text = SpendingDate.formattedDateTime(
                stored, minuteOfDay: minute, locale: Locale(identifier: "en_GB"), calendar: local)
            XCTAssertEqual(text, "17 Dec, 23:05")
        }
    }

    // MARK: Budgets and statistics

    func testBudgetCountsOnlyMatchingPaymentsInThePeriod() {
        let today = day(2026, 12, 17)
        let transactions = [
            entry(.payment, 3_000, usd, on: day(2026, 12, 2), category: "food"),
            entry(.payment, 2_500, usd, on: today, category: "groceries"),
            entry(.payment, 1_000, usd, on: day(2026, 11, 30), category: "food"),
            entry(.payment, 9_000, idr, on: today, category: "food"),
            entry(.income, 7_000, usd, on: today, category: "food"),
            entry(.transfer, 8_000, usd, on: today),
        ]
        let food = Budget(name: "Food", amountMinorUnits: 2_000, profile: usd, categories: ["food"])
        let foodProgress = BudgetCalculator.progress(of: food, transactions: transactions, today: today, calendar: calendar)
        XCTAssertEqual(foodProgress.spentMinorUnits, 3_000)
        XCTAssertTrue(foodProgress.isOver)
        XCTAssertEqual(foodProgress.remainingMinorUnits, -1_000)
        let everything = Budget(name: "All", amountMinorUnits: 11_000, profile: usd)
        let progress = BudgetCalculator.progress(of: everything, transactions: transactions, today: today, calendar: calendar)
        XCTAssertEqual(progress.spentMinorUnits, 5_500)
        XCTAssertEqual(progress.fraction, 0.5, accuracy: 0.001)
        everything.period = .year
        XCTAssertEqual(BudgetCalculator.progress(
            of: everything, transactions: transactions, today: today, calendar: calendar).spentMinorUnits, 6_500)
    }

    func testStatisticsSeparateKindsAndKeepEmptyBuckets() {
        let interval = PeriodSpendingCalculator.interval(for: .month, containing: day(2026, 12, 17), calendar: calendar)
        let statistics = StatisticsCalculator.statistics([
            entry(.payment, 300, usd, on: day(2026, 12, 1), category: "food"),
            entry(.payment, 100, usd, on: day(2026, 12, 31), category: "bills"),
            entry(.payment, 800, usd, on: day(2026, 11, 15), category: "food"),
            entry(.payment, 5_000, idr, on: day(2026, 12, 5)),
            entry(.income, 1_000, usd, on: day(2026, 12, 3)),
            entry(.transfer, 9_999, usd, on: day(2026, 12, 3)),
        ], profile: usd, period: .month, interval: interval, calendar: calendar)
        XCTAssertEqual(statistics.spentMinorUnits, 400)
        XCTAssertEqual(statistics.incomeMinorUnits, 1_000)
        XCTAssertEqual(statistics.netMinorUnits, 600)
        XCTAssertEqual(statistics.changeFromPrevious ?? 0, -0.5, accuracy: 0.001)
        XCTAssertEqual(statistics.categories.map(\.categoryRawValue), ["food", "bills"])
        XCTAssertEqual(statistics.categories.map(\.share), [0.75, 0.25])
        XCTAssertEqual(statistics.buckets.count, 31)
        XCTAssertEqual(statistics.buckets.first?.minorUnits, 300)
        XCTAssertEqual(statistics.buckets.last?.minorUnits, 100)
    }

    // MARK: Planned payments

    func testMonthEndPlansReturnToTheirDay() {
        var dates = [day(2026, 1, 31)]
        for _ in 0..<3 {
            dates.append(PlanSchedule.next(after: dates.last!, startsAt: dates[0], frequency: .monthly, calendar: calendar)!)
        }
        XCTAssertEqual(dates, [day(2026, 1, 31), day(2026, 2, 28), day(2026, 3, 31), day(2026, 4, 30)])
        XCTAssertEqual(PlanSchedule.next(after: day(2028, 3, 1), startsAt: day(2024, 2, 29), frequency: .yearly, calendar: calendar),
                       day(2029, 2, 28))
        XCTAssertEqual(PlanSchedule.next(after: day(2026, 12, 17), startsAt: day(2026, 12, 3), frequency: .biweekly, calendar: calendar),
                       day(2026, 12, 31))
        XCTAssertNil(PlanSchedule.next(after: day(2026, 1, 31), startsAt: day(2026, 1, 31), frequency: .once, calendar: calendar))
    }

    func testRecordingAPlanAddsOneTransactionAndMovesOn() throws {
        let context = try makeContainer().mainContext
        let bank = Account(name: "Bank", profile: usd)
        context.insert(bank)
        let plan = PlannedPayment(name: "Claude subscription", amountMinorUnits: 2_000, profile: usd,
                                  category: "entertainment", accountID: bank.id, dueAt: day(2026, 12, 10))
        let once = PlannedPayment(name: "Gift", amountMinorUnits: 500, profile: usd, dueAt: day(2026, 12, 10), frequency: .once)
        context.insert(plan)
        context.insert(once)
        try context.save()

        let saved = try PlannedPaymentLedger.record(plan, on: day(2026, 12, 17), minuteOfDay: 600, in: context, calendar: calendar)
        XCTAssertEqual(saved.note, "Claude subscription")
        XCTAssertEqual(saved.occurredAt, day(2026, 12, 17))
        XCTAssertEqual(saved.accountID, bank.id)
        XCTAssertEqual(saved.categoryRawValue, "entertainment")
        XCTAssertEqual(plan.nextDueAt, day(2027, 1, 10), "The next due date follows the plan, not the day it was paid")

        try PlannedPaymentLedger.skip(plan, in: context, calendar: calendar)
        XCTAssertEqual(plan.nextDueAt, day(2027, 2, 10))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Expense>()), 1)

        try PlannedPaymentLedger.record(once, on: day(2026, 12, 17), minuteOfDay: nil, in: context, calendar: calendar)
        XCTAssertEqual(try context.fetch(FetchDescriptor<PlannedPayment>()).map(\.name), ["Claude subscription"])
    }

    func testRemindersUseTheNextMorningBeforeThePaymentIsDue() throws {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Makassar"))
        let locale = Locale(identifier: "en_US")
        func date(_ day: Int, _ hour: Int) -> Date {
            local.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
        }
        func reminders(lead: Int, due: Date, frequency: PlanFrequency = .once, now: Date) -> [PlannedReminder] {
            let plan = PlannedPayment(name: "Netflix", amountMinorUnits: 1_500, profile: usd, dueAt: due,
                                      frequency: frequency, reminderLeadDays: lead)
            return PlannedPaymentReminders.reminders(for: [.init(plan)], now: now, calendar: local, locale: locale)
        }
        let early = reminders(lead: 3, due: day(2026, 12, 20), now: date(16, 20))
        XCTAssertEqual(early.map(\.fireAt), [date(17, 9)])
        XCTAssertEqual(early.first?.body, "$15.00 is due in 3 days.")
        let late = reminders(lead: 3, due: day(2026, 12, 20), now: date(18, 20))
        XCTAssertEqual(late.map(\.fireAt), [date(19, 9)])
        XCTAssertEqual(late.first?.body, "$15.00 is due tomorrow.")
        XCTAssertTrue(reminders(lead: 1, due: day(2026, 12, 20), now: date(20, 10)).isEmpty)
        XCTAssertTrue(reminders(lead: PlannedPayment.noReminder, due: day(2026, 12, 20), now: date(1, 0)).isEmpty)
        let repeating = reminders(lead: 0, due: day(2026, 12, 20), frequency: .monthly, now: date(18, 0))
        XCTAssertEqual(repeating.count, 12)
        XCTAssertEqual(Set(repeating.map(\.identifier)).count, 12)
    }

    func testRemindersStayWithinTheSystemLimit() {
        let plans = (0..<20).map {
            PlannedPaymentSnapshot(PlannedPayment(
                name: "Plan \($0)", amountMinorUnits: 100, profile: usd, dueAt: day(2030, 1, 1 + $0), frequency: .weekly))
        }
        let reminders = PlannedPaymentReminders.reminders(for: plans, now: day(2026, 12, 17))
        XCTAssertEqual(reminders.count, PlannedPaymentReminders.maximumPending)
        XCTAssertEqual(reminders.map(\.fireAt), reminders.map(\.fireAt).sorted(), "The soonest reminders are the ones kept")
        XCTAssertTrue(reminders.allSatisfy { $0.identifier.hasPrefix(PlannedPaymentReminders.identifierPrefix) })
    }

    // MARK: Categories

    func testCategoriesResolveCustomRemovedAndHistoricalValues() {
        let pets = CustomCategory(name: "Pets", symbolName: "pawprint", color: .brown)
        let old = CustomCategory(name: "Old", isArchived: true)
        let catalog = CategoryCatalog([pets, old])
        XCTAssertEqual(catalog.info(for: pets.rawValue).title, "Pets")
        XCTAssertEqual(catalog.info(for: old.rawValue).title, "Old")
        XCTAssertEqual(catalog.info(for: "legacy label").title, "legacy label")
        let choices = catalog.choices(for: .payment).map(\.id)
        XCTAssertTrue(choices.contains(pets.rawValue))
        XCTAssertFalse(choices.contains(old.rawValue))
        XCTAssertFalse(choices.contains(IncomeCategory.salary.rawValue))
        XCTAssertTrue(catalog.choices(for: .payment, current: old.rawValue).map(\.id).contains(old.rawValue))
        XCTAssertTrue(catalog.choices(for: .income).map(\.id).contains(IncomeCategory.salary.rawValue))
    }

    func testEveryIconExists() {
        let symbols = CustomCategory.symbolChoices + ExpenseCategory.allCases.map(\.info.symbolName)
            + IncomeCategory.allCases.map(\.info.symbolName) + AccountType.allCases.map(\.symbolName)
        for symbol in symbols { XCTAssertNotNil(UIImage(systemName: symbol), symbol) }
    }

    // MARK: Attachments

    func testAttachmentIsReducedReplacedAndDeletedWithItsTransaction() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let original = UIGraphicsImageRenderer(size: CGSize(width: 4000, height: 2000), format: format).pngData {
            UIColor.orange.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 4000, height: 2000))
        }
        let prepared = try AttachmentImage.prepared(original)
        XCTAssertEqual(UIImage(data: prepared)?.size, CGSize(width: 1600, height: 800))
        XCTAssertThrowsError(try AttachmentImage.prepared(Data("not an image".utf8)))

        let context = try makeContainer().mainContext
        let expense = entry(.payment, 100, usd)
        context.insert(expense)
        expense.setAttachment(prepared)
        try context.save()
        XCTAssertEqual(expense.attachment?.imageData, prepared)
        expense.setAttachment(nil)
        try context.save()
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ExpenseAttachment>()), 0)
        expense.setAttachment(prepared)
        try context.save()
        context.delete(expense)
        try context.save()
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ExpenseAttachment>()), 0)
    }

    // MARK: Backup

    private func fill(_ context: ModelContext) throws {
        let bank = Account(name: "Bank", type: .savings, color: .teal, profile: usd, openingBalanceMinorUnits: -500,
                           createdAt: day(2026, 1, 1))
        let cash = Account(name: "Cash", type: .cash, profile: idr, sortOrder: 1, isArchived: true, createdAt: day(2026, 1, 2))
        let pets = CustomCategory(name: "Pets", symbolName: "pawprint", color: .brown, createdAt: day(2026, 1, 3))
        let payment = entry(.payment, 1_250, usd, category: pets.rawValue, from: bank)
        payment.note = "Vet · “check-up”"
        payment.minuteOfDay = 605
        payment.importFingerprint = "fingerprint"
        payment.createdAt = day(2026, 12, 17)
        let transfer = entry(.transfer, 1_000, usd, on: day(2026, 12, 16), from: bank, to: cash, received: 163_000)
        transfer.createdAt = day(2026, 12, 16)
        let plan = PlannedPayment(name: "Netflix", amountMinorUnits: 1_500, profile: usd, category: "entertainment",
                                  accountID: bank.id, note: "Family", dueAt: day(2026, 1, 31), frequency: .monthly,
                                  reminderLeadDays: 3, createdAt: day(2026, 1, 4))
        plan.nextDueAt = day(2026, 2, 28)
        let budget = Budget(name: "Fun", amountMinorUnits: 9_000, profile: usd, period: .week,
                            categories: ["entertainment", pets.rawValue], createdAt: day(2026, 1, 5))
        [bank, cash].forEach(context.insert)
        context.insert(pets)
        [payment, transfer].forEach(context.insert)
        payment.setAttachment(Data([1, 2, 3]))
        context.insert(plan)
        context.insert(budget)
        try context.save()
    }

    private func temporaryDefaults() throws -> UserDefaults {
        let name = "LedgerTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    func testBackupRestoresEverythingOnAnotherDevice() throws {
        let source = try makeContainer()
        try fill(source.mainContext)
        let backup = try LedgerBackup(of: source.mainContext, now: day(2026, 12, 17), currency: idr)
        XCTAssertEqual(backup.transactions.count, 2)
        XCTAssertEqual(backup.transactions.first?.image, Data([1, 2, 3]))
        let decoded = try LedgerBackup.decoded(from: backup.encoded())
        XCTAssertEqual(decoded, backup)

        let target = try makeContainer()
        let defaults = try temporaryDefaults()
        try decoded.restore(in: target.mainContext, defaults: defaults)
        XCTAssertEqual(try LedgerBackup(of: target.mainContext, now: day(2026, 12, 17), currency: idr), backup)
        XCTAssertEqual(AppCurrency.current(defaults: defaults, locale: Locale(identifier: "en_US")), idr)
    }

    func testRestoreReplacesChangesAndLaterEntries() throws {
        let container = try makeContainer()
        let context = container.mainContext
        try fill(context)
        let backup = try LedgerBackup(of: context, now: day(2026, 12, 17), currency: usd)
        for expense in try context.fetch(FetchDescriptor<Expense>()) {
            expense.amountMinorUnits = 1
            expense.setAttachment(expense.kind == .transfer ? Data([9]) : nil)
        }
        try context.fetch(FetchDescriptor<Budget>()).forEach(context.delete)
        context.insert(entry(.payment, 77, usd))
        context.insert(Account(name: "Later", profile: usd))
        try context.save()

        try backup.restore(in: context, defaults: temporaryDefaults())
        XCTAssertEqual(try LedgerBackup(of: context, now: day(2026, 12, 17), currency: usd), backup)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ExpenseAttachment>()), 1)
    }

    func testDamagedForeignAndNewerBackupsAreRefused() throws {
        let container = try makeContainer()
        try fill(container.mainContext)
        let backup = try LedgerBackup(of: container.mainContext, now: day(2026, 12, 17), currency: usd)
        func assertRefused(_ data: Data, _ expected: LedgerBackup.BackupError, line: UInt = #line) {
            XCTAssertThrowsError(try LedgerBackup.decoded(from: data), line: line) {
                XCTAssertEqual($0 as? LedgerBackup.BackupError, expected, line: line)
            }
        }
        assertRefused(Data("{}".utf8), .unreadable)
        assertRefused(Data("{\"format\":\"something-else\",\"version\":1}".utf8), .unreadable)
        assertRefused(try backup.encoded().dropLast(20), .unreadable)
        var newer = backup
        newer.version = LedgerBackup.currentVersion + 1
        assertRefused(try newer.encoded(), .newerVersion)
        let mutations: [(inout LedgerBackup) -> Void] = [
            { $0.transactions[0].amountMinorUnits = 0 }, { $0.transactions[0].minuteOfDay = 1440 },
            { $0.transactions[1].id = $0.transactions[0].id }, { $0.transactions[0].currencyFractionDigits = 40 },
            { $0.transactions[0].occurredAt += 60 }, { $0.budgets[0].amountMinorUnits = -1 },
        ]
        for mutate in mutations {
            var damaged = backup
            mutate(&damaged)
            assertRefused(try damaged.encoded(), .unreadable)
        }
    }

    func testRestoreDropsLinksToMissingOrMismatchedAccounts() throws {
        let container = try makeContainer()
        try fill(container.mainContext)
        var backup = try LedgerBackup(of: container.mainContext, now: day(2026, 12, 17), currency: usd)
        backup.transactions[0].accountID = UUID()
        backup.plannedPayments[0].accountID = backup.accounts[1].id
        let decoded = try LedgerBackup.decoded(from: backup.encoded())
        XCTAssertNil(decoded.transactions[0].accountID)
        XCTAssertNil(decoded.plannedPayments[0].accountID, "The plan is in dollars and the account in rupiah")
    }
}
