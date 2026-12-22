import SwiftData
import SwiftUI

/// Every transaction, by month and grouped by day unless the user filters differently.
struct TransactionsView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.ledgerDirectory) private var directory
    @Query private var expenses: [Expense]
    @Query private var accounts: [Account]
    @State private var pendingDeletion: Expense?
    @State private var deletionFailed = false

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            content(today: SpendingDate.canonicalDate(from: timeline.date))
        }
    }

    private func content(today: Date) -> some View {
        @Bindable var router = router
        let visible = router.transactionFilter.apply(to: expenses, today: today, directory: directory)
        let days = TransactionDay.group(visible)
        return List {
            Section {
                dateControls(today: today)
                Picker("Type", selection: $router.transactionFilter.kind) {
                    Text("All").tag(TransactionKind?.none)
                    ForEach(TransactionKind.allCases) { Text($0.pluralTitle).tag(TransactionKind?.some($0)) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("typeFilter")
                if let name = accounts.first(where: { $0.id == router.transactionFilter.accountID })?.name {
                    HStack {
                        Label(name, systemImage: "line.3.horizontal.decrease")
                        Spacer()
                        Button("Show All Accounts") { router.transactionFilter.accountID = nil }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("clearAccountFilter")
                    }
                    .font(.subheadline)
                }
                if router.transactionFilter.kind != .income, router.transactionFilter.kind != .transfer {
                    TotalsRow(title: "Spent", entries: visible.filter { $0.kind == .payment })
                        .accessibilityIdentifier("visibleSpent")
                }
                if router.transactionFilter.kind != .payment, router.transactionFilter.kind != .transfer {
                    TotalsRow(title: "Income", entries: visible.filter { $0.kind == .income })
                        .accessibilityIdentifier("visibleIncome")
                }
            }
            if days.isEmpty, router.transactionFilter.isSearching, !router.transactionFilter.isNarrowed {
                ContentUnavailableView.search(text: router.transactionFilter.searchText.trimmed)
                    .listRowBackground(Color.clear)
            } else if days.isEmpty {
                ContentUnavailableView(
                    "No Transactions", systemImage: "list.bullet.rectangle",
                    description: Text(expenses.isEmpty
                        ? "Tap Add to record a payment, income or transfer."
                        : "Nothing matches these filters."))
                    .listRowBackground(Color.clear)
            }
            ForEach(days) { day in
                Section(SpendingDate.formattedDate(day.date)) {
                    ForEach(day.entries) { row($0) }
                }
            }
        }
        .listStyle(.insetGrouped)
        // Always shown: the other placements hide the field until the list is pulled down.
        .searchable(
            text: $router.transactionFilter.searchText, placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Note, category, account or amount")
        .autocorrectionDisabled()
        .navigationTitle("Transactions")
        .navigationBarTitleDisplayMode(dynamicTypeSize.isAccessibilitySize ? .inline : .large)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { AddTransactionMenu() }
            ToolbarItem(placement: .topBarTrailing) { filterMenu(today: today) }
        }
        .confirmationDialog(
            "Delete this transaction?",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible, presenting: pendingDeletion
        ) { expense in
            Button("Delete Transaction", role: .destructive) { delete(expense) }
            Button("Cancel", role: .cancel) {}
        } message: { expense in
            Text("\(CurrencyAmount.formatted(minorUnits: expense.amountMinorUnits, profile: expense.profile)) on \(SpendingDate.formattedDate(expense.occurredAt)) will be permanently deleted.")
        }
        .alert("Couldn’t Delete Transaction", isPresented: $deletionFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your transaction is still saved. Please try deleting it again.")
        }
    }

    @ViewBuilder
    private func dateControls(today: Date) -> some View {
        @Bindable var router = router
        let calendar = SpendingDate.periodCalendar()
        switch router.transactionFilter.effectiveDateRange {
        case .month:
            let interval = PeriodSpendingCalculator.interval(
                for: .month, containing: router.transactionFilter.monthAnchor ?? today, calendar: calendar)
            let current = PeriodSpendingCalculator.interval(for: .month, containing: today, calendar: calendar)
            PeriodNavigator(
                period: .month, title: SpendingDate.periodTitle(for: .month, interval: interval),
                isCurrent: interval.start >= current.start
            ) { offset in
                router.transactionFilter.monthAnchor = PeriodNavigator.anchor(
                    moving: offset, from: interval, period: .month, today: today, calendar: calendar)
            }
        case .custom:
            DatePicker("From", selection: day($router.transactionFilter.customStart, today: today),
                       in: ...SpendingDate.endOfToday(), displayedComponents: .date)
                .accessibilityIdentifier("filterFrom")
            DatePicker("To", selection: day($router.transactionFilter.customEnd, today: today),
                       in: ...SpendingDate.endOfToday(), displayedComponents: .date)
                .accessibilityIdentifier("filterTo")
        case .all:
            Text("All dates").font(.headline)
        }
    }

    private func day(_ date: Binding<Date?>, today: Date) -> Binding<Date> {
        Binding(
            get: { SpendingDate.pickerDate(from: date.wrappedValue ?? today) },
            set: { date.wrappedValue = SpendingDate.canonicalDate(from: $0) })
    }

    private func filterMenu(today: Date) -> some View {
        @Bindable var router = router
        return Menu {
            Picker("Dates", selection: Binding(
                get: { router.transactionFilter.dateRange },
                set: { choose($0, today: today) }
            )) {
                ForEach(TransactionFilter.DateRange.allCases) { Text($0.title).tag($0) }
            }
            let choices = AccountLedger.active(accounts)
            if !choices.isEmpty {
                Picker("Account", selection: $router.transactionFilter.accountID) {
                    Text("All Accounts").tag(UUID?.none)
                    ForEach(choices) { Text($0.name).tag(UUID?.some($0.id)) }
                }
            }
            if router.transactionFilter.isNarrowed {
                Button("Reset Filters", systemImage: "arrow.counterclockwise") {
                    router.transactionFilter = TransactionFilter()
                }
            }
        } label: {
            Label("Filter", systemImage: router.transactionFilter.isNarrowed
                ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
        .accessibilityIdentifier("filterMenu")
    }

    /// A new date range starts with the month that was on screen.
    private func choose(_ dateRange: TransactionFilter.DateRange, today: Date) {
        if dateRange == .custom, router.transactionFilter.customStart == nil {
            let calendar = SpendingDate.periodCalendar()
            let month = PeriodSpendingCalculator.interval(
                for: .month, containing: router.transactionFilter.monthAnchor ?? today, calendar: calendar)
            let noon: TimeInterval = 12 * 3600
            router.transactionFilter.customStart = month.start.addingTimeInterval(noon)
            router.transactionFilter.customEnd = min(today, month.end.addingTimeInterval(-noon))
        }
        router.transactionFilter.dateRange = dateRange
    }

    private func row(_ expense: Expense) -> some View {
        Button { router.transactionEditor = .init(expense: expense) } label: { ExpenseRow(expense: expense) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("expenseRow.\(expense.id.uuidString)")
            .accessibilityHint("Opens this transaction for editing")
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button("Delete", systemImage: "trash") { pendingDeletion = expense }.tint(.red)
            }
            .contextMenu {
                Button("Edit", systemImage: "pencil") { router.transactionEditor = .init(expense: expense) }
                Button("Delete", systemImage: "trash", role: .destructive) { pendingDeletion = expense }
            }
    }

    private func delete(_ expense: Expense) {
        modelContext.delete(expense)
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            deletionFailed = true
        }
    }
}
