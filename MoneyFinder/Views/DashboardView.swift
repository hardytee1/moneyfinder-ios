import SwiftData
import SwiftUI

/// Home: what needs attention, this month, what's left, and the latest transactions.
struct DashboardView: View {
    @Environment(AppRouter.self) private var router
    @Environment(CaptureInbox.self) private var inbox
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query private var expenses: [Expense]
    @Query private var accounts: [Account]
    @AppStorage(CapturePreferences.onboardingKey, store: CapturePreferences.defaults) private var setupCompleted = false
    @State private var showsSetup = false
    @State private var showsNewAccount = false
    @State private var showsAllAccounts = false

    private static let recentCount = 5
    private static let accountCount = 3
    /// How far back entries count toward an account's activity.
    private static let activityDays = 30

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            content(today: SpendingDate.canonicalDate(from: timeline.date))
        }
    }

    private func content(today: Date) -> some View {
        List {
            if !setupCompleted {
                Section {
                    Button { showsSetup = true } label: { Label("Set up Capture Finder", systemImage: "hand.tap") }
                        .accessibilityIdentifier("dashboardCaptureSetup")
                } footer: {
                    Text("Capture completed payments with Back Tap. Automatic saving is opt-in; uncertain captures stay in Needs review.")
                }
            }
            captureSection
            monthSection(today: today)
            balanceSection(today: today)
            recentSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Dashboard")
        .navigationBarTitleDisplayMode(dynamicTypeSize.isAccessibilitySize ? .inline : .large)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { AddTransactionMenu() }
        }
        .sheet(isPresented: $showsSetup) { CaptureOnboardingView() }
        .sheet(isPresented: $showsNewAccount) { AccountEditorView() }
    }

    @ViewBuilder
    private var captureSection: some View {
        if !inbox.pendingDrafts.isEmpty || inbox.errorMessage != nil || inbox.isImporting {
            Section("Needs review") {
                ForEach(inbox.pendingDrafts) { draft in
                    Button { inbox.presentedDraft = draft } label: {
                        Label(draft.merchant.isEmpty ? "Screenshot capture" : draft.merchant, systemImage: "exclamationmark.circle")
                    }
                    .accessibilityIdentifier("pendingCapture.\(draft.id.uuidString)")
                }
                if inbox.isImporting { ProgressView("Importing screenshot…") }
                if let message = inbox.errorMessage { Text(message).foregroundStyle(.red) }
                NavigationLink { ImportInboxView() } label: { Label("Review screenshots", systemImage: "photo") }
                    .accessibilityIdentifier("reviewScreenshots")
            }
        }
    }

    private func balanceSection(today: Date) -> some View {
        let since = SpendingDate.periodCalendar().date(byAdding: .day, value: -Self.activityDays, to: today) ?? today
        let active = AccountLedger.byActivity(accounts, transactions: expenses, since: since)
        let balances = AccountLedger.balances(of: active, transactions: expenses)
        return Section {
            if active.isEmpty {
                Text("Add the places you keep money to see how much is left.")
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Total balance").font(.subheadline).foregroundStyle(.secondary)
                    Text(CurrencySpendingTotals.text(
                        AccountLedger.totals(of: active, balances: balances), fallback: AppCurrency.current()))
                        .font(.title.bold())
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("totalBalance")
                ForEach(showsAllAccounts ? active[...] : active.prefix(Self.accountCount)) { account in
                    Button { router.showTransactions(accountID: account.id) } label: {
                        AccountRow(account: account, balance: balances[account.id] ?? 0)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("accountRow.\(account.name)")
                    .accessibilityHint("Shows this account’s transactions")
                }
                if active.count > Self.accountCount {
                    Button { withAnimation { showsAllAccounts.toggle() } } label: {
                        Label(showsAllAccounts ? "Show Less" : "Show More",
                              systemImage: showsAllAccounts ? "chevron.up" : "chevron.down")
                    }
                    .accessibilityLabel(showsAllAccounts ? "Show Less Accounts" : "Show More Accounts")
                    .accessibilityIdentifier("toggleAllAccounts")
                }
            }
            Button { showsNewAccount = true } label: { Label("Add Account", systemImage: "plus.circle") }
                .accessibilityIdentifier("addAccount")
        } header: {
            Text("Balance")
        }
    }

    private func monthSection(today: Date) -> some View {
        let entries = TransactionFilter().apply(to: expenses, today: today)
        return Section("This month") {
            TotalsRow(title: "Spent", entries: entries.filter { $0.kind == .payment })
                .accessibilityIdentifier("monthSpent")
            TotalsRow(title: "Income", entries: entries.filter { $0.kind == .income })
                .accessibilityIdentifier("monthIncome")
        }
    }

    @ViewBuilder
    private var recentSection: some View {
        let recent = expenses.sorted(by: Expense.isNewer).prefix(Self.recentCount)
        Section("Recent transactions") {
            if recent.isEmpty {
                Text("No transactions yet.").foregroundStyle(.secondary)
            } else {
                ForEach(Array(recent)) { expense in
                    Button { router.transactionEditor = .init(expense: expense) } label: { ExpenseRow(expense: expense) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("expenseRow.\(expense.id.uuidString)")
                        .accessibilityHint("Opens this transaction for editing")
                }
                Button("Show All Transactions") { router.showTransactions() }
                    .accessibilityIdentifier("showAllTransactions")
            }
        }
    }
}

struct AddTransactionMenu: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        Menu {
            Button("New transaction", systemImage: "pencil") { router.transactionEditor = .init() }
                .accessibilityIdentifier("addManualSpending")
            Button("Import screenshot", systemImage: "photo") { router.showsPhotoPicker = true }
                .accessibilityIdentifier("importScreenshotAction")
            if CameraPhoto.isAvailable {
                Button("Take photo", systemImage: "camera") { router.showsCamera = true }
                    .accessibilityIdentifier("takePhotoAction")
            }
        } label: {
            Label("Add", systemImage: "plus")
        }
        .accessibilityIdentifier("addMenu")
    }
}

struct AccountRow: View {
    let account: Account
    let balance: Int64

    var body: some View {
        HStack(spacing: 12) {
            LedgerIcon(symbolName: account.type.symbolName, color: account.color)
            AmountRow(amount: CurrencyAmount.formatted(minorUnits: balance, profile: account.profile)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.name)
                    Text(account.type.title).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// A label with one total per currency.
struct TotalsRow: View {
    let title: String
    let entries: [Expense]

    var body: some View {
        LabeledContent(title) {
            Text(CurrencySpendingTotals.text(
                CurrencySpendingTotals.summarize(entries), fallback: AppCurrency.current()))
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .foregroundStyle(.primary)
        }
        .accessibilityElement(children: .combine)
    }
}
