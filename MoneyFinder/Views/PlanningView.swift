import SwiftData
import SwiftUI

/// Planned payments and budgets.
struct PlanningView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query(sort: \PlannedPayment.nextDueAt) private var plans: [PlannedPayment]
    @Query(sort: \Budget.createdAt) private var budgets: [Budget]
    @Query private var expenses: [Expense]
    @State private var planEditor: PlanEditorRequest?
    @State private var budgetEditor: BudgetEditorRequest?
    @State private var recording: PlannedPayment?
    @State private var editsPlans = false
    @State private var editsBudgets = false
    @State private var deletingPlan: PlannedPayment?
    @State private var deletingBudget: Budget?
    @State private var saveFailed = false

    private struct PlanEditorRequest: Identifiable {
        let id = UUID()
        var plan: PlannedPayment?
    }

    private struct BudgetEditorRequest: Identifiable {
        let id = UUID()
        var budget: Budget?
    }

    private static let outlookDays = 30

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            content(today: SpendingDate.canonicalDate(from: timeline.date))
        }
    }

    private func content(today: Date) -> some View {
        List {
            plansSection(today: today)
            budgetsSection(today: today)
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Planning")
        .navigationBarTitleDisplayMode(dynamicTypeSize.isAccessibilitySize ? .inline : .large)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Button("Planned payment", systemImage: "calendar.badge.plus") { planEditor = .init() }
                        .accessibilityIdentifier("addPlan")
                    Button("Budget", systemImage: "chart.pie") { budgetEditor = .init() }
                        .accessibilityIdentifier("addBudget")
                } label: {
                    Label("Add", systemImage: "plus")
                }
                .accessibilityIdentifier("addPlanningMenu")
            }
        }
        .sheet(item: $planEditor) { PlannedPaymentEditorView(plan: $0.plan) }
        .sheet(item: $budgetEditor) { BudgetEditorView(budget: $0.budget) }
        .confirmationDialog(
            recording.map { "Record \($0.name)?" } ?? "",
            isPresented: Binding(get: { recording != nil }, set: { if !$0 { recording = nil } }),
            titleVisibility: .visible, presenting: recording
        ) { plan in
            Button(plan.kind == .income ? "Received Today" : "Paid Today") {
                record(plan, on: today, minuteOfDay: SpendingDate.minuteOfDay(from: .now))
            }
            if plan.nextDueAt < today {
                Button("\(plan.kind == .income ? "Received" : "Paid") on \(SpendingDate.formattedDateTime(plan.nextDueAt, minuteOfDay: nil))") {
                    record(plan, on: plan.nextDueAt, minuteOfDay: nil)
                }
            }
            Button("Skip This One") { skip(plan) }
            Button("Cancel", role: .cancel) {}
        } message: { plan in
            Text("\(CurrencyAmount.formatted(minorUnits: plan.amountMinorUnits, profile: plan.profile)) is added to your transactions. Skipping adds nothing.")
        }
        .confirmationDialog(
            deletingPlan.map { "Delete \($0.name)?" } ?? "",
            isPresented: Binding(get: { deletingPlan != nil }, set: { if !$0 { deletingPlan = nil } }),
            titleVisibility: .visible, presenting: deletingPlan
        ) { plan in
            Button("Delete Planned Payment", role: .destructive) { delete(plan) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Transactions you already recorded stay in your history.")
        }
        .confirmationDialog(
            deletingBudget.map { "Delete \($0.name)?" } ?? "",
            isPresented: Binding(get: { deletingBudget != nil }, set: { if !$0 { deletingBudget = nil } }),
            titleVisibility: .visible, presenting: deletingBudget
        ) { budget in
            Button("Delete Budget", role: .destructive) { delete(budget) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Your transactions aren’t affected.")
        }
        // Leaves editing once the last item is gone, so the next one added isn't shown in edit mode.
        .onChange(of: plans.isEmpty) { _, empty in if empty { editsPlans = false } }
        .onChange(of: budgets.isEmpty) { _, empty in if empty { editsBudgets = false } }
        .alert("Couldn’t Save", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Nothing was changed. Please try again.")
        }
    }

    private func plansSection(today: Date) -> some View {
        Section {
            if plans.isEmpty {
                EmptyPlanningRow(
                    message: "Add subscriptions, bills and expected income to see them before they’re due.",
                    title: "Add Planned Payment", identifier: "addFirstPlan"
                ) { planEditor = .init() }
            }
            ForEach(plans) { plan in
                HStack(spacing: 8) {
                    if editsPlans {
                        DeleteRowButton(name: plan.name, identifier: "deletePlan.\(plan.name)") { deletingPlan = plan }
                    }
                    Button { planEditor = .init(plan: plan) } label: { PlannedPaymentRow(plan: plan, today: today) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("planRow.\(plan.name)")
                        .accessibilityHint("Edits this planned payment")
                    if !editsPlans {
                        Button { recording = plan } label: {
                            Image(systemName: "checkmark.circle").font(.title2).frame(width: 44, height: 44)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Record \(plan.name)")
                        .accessibilityIdentifier("recordPlan.\(plan.name)")
                    }
                }
            }
            if !plans.isEmpty, !editsPlans {
                AddMoreButton(accessibilityLabel: "Add More Planned Payments", identifier: "addMorePlans") {
                    planEditor = .init()
                }
            }
        } header: {
            SectionEditHeader(
                title: "Upcoming", items: "Planned Payments", showsEdit: !plans.isEmpty,
                isEditing: $editsPlans, identifier: "editPlans")
        } footer: {
            let totals = outlook(today: today)
            if !totals.isEmpty {
                Text("Payments due in the next \(Self.outlookDays) days: \(totals.map { CurrencyAmount.formatted(minorUnits: $0.minorUnits, profile: $0.profile) }.joined(separator: ", ")).")
                    .accessibilityIdentifier("planOutlook")
            }
        }
    }

    private func budgetsSection(today: Date) -> some View {
        Section {
            if budgets.isEmpty {
                EmptyPlanningRow(
                    message: "Set a spending limit for a category, or for everything.",
                    title: "Add Budget", identifier: "addFirstBudget"
                ) { budgetEditor = .init() }
            }
            ForEach(budgets) { budget in
                HStack(spacing: 8) {
                    if editsBudgets {
                        DeleteRowButton(name: budget.name, identifier: "deleteBudget.\(budget.name)") {
                            deletingBudget = budget
                        }
                    }
                    Button { budgetEditor = .init(budget: budget) } label: {
                        BudgetRow(budget: budget, progress: BudgetCalculator.progress(
                            of: budget, transactions: expenses, today: today))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("budgetRow.\(budget.name)")
                    .accessibilityHint("Edits this budget")
                }
            }
            if !budgets.isEmpty, !editsBudgets {
                AddMoreButton(accessibilityLabel: "Add More Budgets", identifier: "addMoreBudgets") {
                    budgetEditor = .init()
                }
            }
        } header: {
            SectionEditHeader(
                title: "Budgets", items: "Budgets", showsEdit: !budgets.isEmpty,
                isEditing: $editsBudgets, identifier: "editBudgets")
        }
    }

    /// Every payment due soon, counting repeats, and anything overdue.
    private func outlook(today: Date) -> [CurrencySpendingTotal] {
        let calendar = SpendingDate.periodCalendar()
        let end = calendar.date(byAdding: .day, value: Self.outlookDays, to: today) ?? today
        return CurrencySpendingTotals.combine(plans.filter { $0.kind == .payment }.flatMap { plan in
            PlanSchedule.occurrences(
                from: plan.nextDueAt, startsAt: plan.startsAt, frequency: plan.frequency,
                through: end, limit: 100, calendar: calendar
            ).map { _ in (plan.profile, plan.amountMinorUnits) }
        })
    }

    private func record(_ plan: PlannedPayment, on date: Date, minuteOfDay: Int?) {
        do { try PlannedPaymentLedger.record(plan, on: date, minuteOfDay: minuteOfDay, in: modelContext) }
        catch { saveFailed = true }
    }

    private func skip(_ plan: PlannedPayment) {
        do { try PlannedPaymentLedger.skip(plan, in: modelContext) }
        catch { saveFailed = true }
    }

    /// Reminders for a deleted plan are removed when `RootView` sees the plans change.
    private func delete(_ model: some PersistentModel) {
        modelContext.delete(model)
        do { try modelContext.save() }
        catch {
            modelContext.rollback()
            saveFailed = true
        }
    }
}

/// An empty section's explanation and the button that adds its first item.
private struct EmptyPlanningRow: View {
    let message: String
    let title: String
    let identifier: String
    let perform: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(message).foregroundStyle(.secondary)
            Button(title, action: perform)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier(identifier)
        }
        .padding(.vertical, 6)
    }
}

private struct AddMoreButton: View {
    let accessibilityLabel: String
    let identifier: String
    let perform: () -> Void

    var body: some View {
        Button(action: perform) { Label("Add More", systemImage: "plus.circle") }
            .accessibilityLabel(accessibilityLabel)
            .accessibilityIdentifier(identifier)
    }
}

/// A section title with Edit and Done for that section only, so plans and budgets are edited separately.
private struct SectionEditHeader: View {
    let title: String
    let items: String
    let showsEdit: Bool
    @Binding var isEditing: Bool
    let identifier: String

    var body: some View {
        // At large text sizes the button moves under the title instead of crowding it.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                Spacer(minLength: 16)
                editButton
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                editButton
            }
        }
    }

    @ViewBuilder private var editButton: some View {
        if showsEdit {
            Button(isEditing ? "Done" : "Edit") { withAnimation { isEditing.toggle() } }
                .fontWeight(isEditing ? .semibold : .regular)
                .textCase(nil)
                .accessibilityLabel(isEditing ? "Done Editing \(items)" : "Edit \(items)")
                .accessibilityIdentifier(identifier)
        }
    }
}

private struct DeleteRowButton: View {
    let name: String
    let identifier: String
    let perform: () -> Void

    var body: some View {
        Button(action: perform) {
            Image(systemName: "minus.circle.fill")
                .font(.title2)
                .foregroundStyle(.white, .red)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Delete \(name)")
        .accessibilityIdentifier(identifier)
        .transition(.move(edge: .leading).combined(with: .opacity))
    }
}

struct PlannedPaymentRow: View {
    let plan: PlannedPayment
    let today: Date
    @Environment(\.ledgerDirectory) private var directory

    private var daysUntilDue: Int {
        SpendingDate.periodCalendar().dateComponents([.day], from: today, to: plan.nextDueAt).day ?? 0
    }

    private var dueText: String {
        switch daysUntilDue {
        case ..<0: "Overdue since \(SpendingDate.formattedDateTime(plan.nextDueAt, minuteOfDay: nil))"
        case 0: "Due today"
        case 1: "Due tomorrow"
        default: "Due \(SpendingDate.formattedDateTime(plan.nextDueAt, minuteOfDay: nil))"
        }
    }

    private var amount: String {
        (plan.kind == .income ? "+" : "−") + CurrencyAmount.formatted(minorUnits: plan.amountMinorUnits, profile: plan.profile)
    }

    var body: some View {
        let category = directory.categories.info(for: plan.categoryRawValue)
        HStack(spacing: 12) {
            LedgerIcon(symbolName: category.symbolName, color: category.color)
            VStack(alignment: .leading, spacing: 2) {
                AmountRow(amount: amount) { Text(plan.name) }
                Text(dueText)
                    .font(.caption)
                    .foregroundStyle(daysUntilDue < 0 ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                Text([plan.frequency.summary, directory.accountName(plan.accountID)].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct BudgetRow: View {
    let budget: Budget
    let progress: BudgetProgress
    @Environment(\.ledgerDirectory) private var directory
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var categoryText: String {
        let categories = budget.categories
        guard !categories.isEmpty else { return "All spending" }
        return categories.map { directory.categories.info(for: $0).title }.sorted().joined(separator: ", ")
    }

    private func money(_ minorUnits: Int64) -> String {
        CurrencyAmount.formatted(minorUnits: minorUnits, profile: budget.profile)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AmountRow(
                amount: "\(money(progress.spentMinorUnits)) of \(money(progress.limitMinorUnits))", font: .subheadline
            ) { Text(budget.name) }
            ProgressView(value: min(max(progress.fraction, 0), 1))
                .tint(progress.isOver ? .red : .accentColor)
                .accessibilityHidden(true)
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
            layout {
                Text("\(categoryText) · per \(budget.period.title.lowercased())")
                    .foregroundStyle(.secondary)
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                if progress.isOver {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
                        Text("\(money(-progress.remainingMinorUnits)) over")
                    }
                    .foregroundStyle(.red)
                } else {
                    Text("\(money(progress.remainingMinorUnits)) left").foregroundStyle(.secondary)
                }
            }
            .font(.caption)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
