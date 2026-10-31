import SwiftData
import SwiftUI

struct SpendingView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Expense.occurredAt, order: .reverse) private var expenses: [Expense]
    @State private var selectedPeriod: InsightPeriod = .week
    @State private var selectedAnchor: Date?
    @State private var editorPresentation: ExpenseEditorPresentation?
    @State private var showsSettings = false
    @State private var pendingDeletion: Expense?
    @State private var deletionError: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let calendar = Calendar.autoupdatingCurrent
    private let currency = AppCurrency.current()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            content(at: timeline.date)
        }
    }

    private func content(at now: Date) -> some View {
        let periodCalendar = SpendingDate.periodCalendar(basedOn: calendar)
        let currentDate = SpendingDate.canonicalDate(from: now, calendar: calendar)
        let anchor = selectedAnchor ?? currentDate
        let summary = PeriodSpendingCalculator.summary(
            records: expenses.map(\.spendingRecord),
            period: selectedPeriod,
            containing: anchor,
            calendar: periodCalendar
        )
        let currentInterval = PeriodSpendingCalculator.interval(
            for: selectedPeriod,
            containing: currentDate,
            calendar: periodCalendar
        )
        let isCurrentPeriod = summary.interval.start >= currentInterval.start
        let expensesByID = Dictionary(uniqueKeysWithValues: expenses.map { ($0.id, $0) })
        let visibleExpenses = summary.records.compactMap { expensesByID[$0.id] }

        return List {
            Section {
                InsightCard(
                    selectedPeriod: $selectedPeriod,
                    periodTitle: SpendingDate.periodTitle(for: summary, calendar: calendar),
                    amount: visibleExpenses.isEmpty
                        ? CurrencyAmount.formatted(minorUnits: 0, profile: currency)
                        : CurrencySpendingTotals.summarize(visibleExpenses).map {
                            CurrencyAmount.formatted(minorUnits: $0.minorUnits, profile: $0.profile)
                        }.joined(separator: "\n"),
                    entryCount: summary.records.count,
                    isCurrentPeriod: isCurrentPeriod,
                    movePrevious: { movePeriod(by: -1, from: summary, now: now) },
                    moveNext: { movePeriod(by: 1, from: summary, now: now) }
                )
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            Section("Entries") {
                if visibleExpenses.isEmpty {
                    ContentUnavailableView {
                        Label("No Spending", systemImage: "list.bullet.rectangle")
                    } description: {
                        Text(
                            "There are no entries for this \(selectedPeriod.title.lowercased()). Log spending from the main screen, or choose another period."
                        )
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(visibleExpenses) { expense in
                        Button {
                            edit(expense)
                        } label: {
                            ExpenseRow(expense: expense)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens this entry for editing")
                        .swipeActions(edge: .leading, allowsFullSwipe: false) {
                            Button {
                                edit(expense)
                            } label: {
                                Label("Edit", systemImage: "pencil")
                            }
                            .tint(.accentColor)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                pendingDeletion = expense
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                        .contextMenu {
                            Button("Edit Spending", systemImage: "pencil") { edit(expense) }
                            Button("Delete Spending", systemImage: "trash", role: .destructive) {
                                pendingDeletion = expense
                            }
                        }
                    }
                }
            }

        }
        .listStyle(.insetGrouped)
        .navigationTitle("Insights")
        .navigationBarTitleDisplayMode(dynamicTypeSize.isAccessibilitySize ? .inline : .large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") { showsSettings = true }
                    .accessibilityIdentifier("showSettings")
            }
        }
        .sheet(item: $editorPresentation) { presentation in
            ExpenseEditorView(expense: presentation.expense)
        }
        .sheet(isPresented: $showsSettings) {
            SpendingSettingsView()
        }
        .confirmationDialog(
            "Delete this spending entry?",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ), titleVisibility: .visible, presenting: pendingDeletion
        ) { expense in
            Button("Delete Spending", role: .destructive) { delete(expense) }
            Button("Cancel", role: .cancel) { pendingDeletion = nil }
        } message: { expense in
            Text(
                "\(CurrencyAmount.formatted(minorUnits: expense.amountMinorUnits, profile: CurrencyProfile(code: expense.currencyCode, fractionDigits: expense.currencyFractionDigits))) on \(SpendingDate.formattedDate(expense.occurredAt)) will be removed."
            )
        }
        .alert(
            "Couldn’t Delete Spending",
            isPresented: Binding(
                get: { deletionError != nil },
                set: { if !$0 { deletionError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { deletionError = nil }
        } message: {
            Text(deletionError ?? "Please try again.")
        }
        .onChange(of: selectedPeriod) {
            selectedAnchor = nil
        }
    }

    private func movePeriod(
        by offset: Int,
        from summary: PeriodSpendingSummary,
        now: Date
    ) {
        let periodCalendar = SpendingDate.periodCalendar(basedOn: calendar)
        let currentDate = SpendingDate.canonicalDate(from: now, calendar: calendar)
        guard
            let target = PeriodSpendingCalculator.shiftedAnchor(
                from: summary.interval,
                period: selectedPeriod,
                by: offset,
                calendar: periodCalendar
            )
        else { return }

        let currentInterval = PeriodSpendingCalculator.interval(
            for: selectedPeriod,
            containing: currentDate,
            calendar: periodCalendar
        )
        selectedAnchor = target >= currentInterval.start ? nil : target
    }

    private func edit(_ expense: Expense) {
        editorPresentation = ExpenseEditorPresentation(expense: expense)
    }

    private func delete(_ expense: Expense) {
        modelContext.delete(expense)
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            deletionError = "Your entry is still saved. Please try deleting it again."
        }
    }
}

private struct SpendingSettingsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ReminderControlView()
                } header: {
                    Text("Reminders")
                } footer: {
                    Text("An optional nudge to log your spending.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct ExpenseEditorPresentation: Identifiable {
    let id = UUID()
    let expense: Expense?
}
