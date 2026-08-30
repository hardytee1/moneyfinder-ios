import SwiftData
import SwiftUI

struct SpendingView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Expense.occurredAt, order: .reverse) private var expenses: [Expense]
    @State private var selectedPeriod: InsightPeriod = .week
    @State private var selectedAnchor: Date?
    @State private var editorPresentation: ExpenseEditorPresentation?
    @State private var appliedDebugPresentation = false

    private let calendar = Calendar.autoupdatingCurrent
    private let currency = AppCurrency.current()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            content(at: timeline.date)
        }
    }

    private func content(at now: Date) -> some View {
        let anchor = selectedAnchor ?? now
        let summary = PeriodSpendingCalculator.summary(
            records: expenses.map(\.spendingRecord),
            period: selectedPeriod,
            containing: anchor,
            calendar: calendar
        )
        let currentInterval = PeriodSpendingCalculator.interval(
            for: selectedPeriod,
            containing: now,
            calendar: calendar
        )
        let isCurrentPeriod = summary.interval.start >= currentInterval.start
        let expensesByID = Dictionary(uniqueKeysWithValues: expenses.map { ($0.id, $0) })
        let visibleExpenses = summary.records.compactMap { expensesByID[$0.id] }

        return NavigationStack {
            List {
                Section {
                    InsightCard(
                        selectedPeriod: $selectedPeriod,
                        periodTitle: periodTitle(for: summary),
                        amount: CurrencyAmount.formatted(
                            minorUnits: summary.totalMinorUnits,
                            profile: currency
                        ),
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
                            Label("No spending here", systemImage: "fork.knife.circle")
                        } description: {
                            Text("Add food and drinks spending for this \(selectedPeriod.title.lowercased()).")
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
                                .tint(.teal)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    delete(expense)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }

                Section("Reminder") {
                    ReminderControlView()
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Food & drinks")
            .safeAreaInset(edge: .bottom) {
                addButton
            }
            .sheet(item: $editorPresentation) { presentation in
                ExpenseEditorView(expense: presentation.expense)
            }
            .onChange(of: selectedPeriod) {
                withAnimation { selectedAnchor = nil }
            }
            .onAppear {
#if DEBUG
                if !appliedDebugPresentation,
                   ProcessInfo.processInfo.arguments.contains("-showAddExpense") {
                    appliedDebugPresentation = true
                    addExpense()
                }
#endif
            }
        }
    }

    private var addButton: some View {
        Button(action: addExpense) {
            Label("Add spending", systemImage: "plus")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 3)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .controlSize(.large)
        .tint(.teal)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(.bar)
    }

    private func periodTitle(for summary: PeriodSpendingSummary) -> String {
        switch summary.period {
        case .week:
            let formatter = DateIntervalFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            return formatter.string(
                from: summary.interval.start,
                to: summary.interval.end.addingTimeInterval(-1)
            )
        case .month:
            return summary.interval.start.formatted(.dateTime.month(.wide).year())
        }
    }

    private func movePeriod(
        by offset: Int,
        from summary: PeriodSpendingSummary,
        now: Date
    ) {
        guard let target = PeriodSpendingCalculator.shiftedAnchor(
            from: summary.interval,
            period: selectedPeriod,
            by: offset,
            calendar: calendar
        ) else { return }

        let currentInterval = PeriodSpendingCalculator.interval(
            for: selectedPeriod,
            containing: now,
            calendar: calendar
        )
        withAnimation {
            selectedAnchor = target >= currentInterval.start ? nil : target
        }
    }

    private func addExpense() {
        editorPresentation = ExpenseEditorPresentation(expense: nil)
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
        }
    }
}

private struct ExpenseEditorPresentation: Identifiable {
    let id = UUID()
    let expense: Expense?
}
