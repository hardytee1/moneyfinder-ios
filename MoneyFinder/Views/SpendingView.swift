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
    @State private var showsAdd = false
    @State private var showsSetup = false
    @State private var incomingDraft: ImportDraft?
    @State private var pendingDrafts: [ImportDraft] = []
    @AppStorage(CapturePreferences.onboardingKey) private var setupCompleted = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase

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
            if !setupCompleted {
                Section {
                    Button { showsSetup = true } label: { Label("Set up Capture Finder", systemImage: "hand.tap") }
                } footer: {
                    Text("Capture completed payments with Back Tap. Automatic saving is opt-in; uncertain captures stay in Needs review.")
                }
            }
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

            if !pendingDrafts.isEmpty {
                Section("Needs review") {
                    Text("\(pendingDrafts.count) capture\(pendingDrafts.count == 1 ? "" : "s") need attention").font(.subheadline).foregroundStyle(.secondary)
                    ForEach(pendingDrafts) { draft in
                        Button {
                            incomingDraft = draft
                        } label: {
                            Label(draft.merchant.isEmpty ? "Screenshot capture" : draft.merchant, systemImage: "exclamationmark.circle")
                        }
                    }
                }
            }
            Section("More actions") {
                Button { showsAdd = true } label: { Label("Add spending", systemImage: "plus.circle") }
                NavigationLink { ImportInboxView() } label: { Label("Review screenshots", systemImage: "photo") }
            }

        }
        .listStyle(.insetGrouped)
        .navigationTitle("Insights")
        .navigationBarTitleDisplayMode(dynamicTypeSize.isAccessibilitySize ? .inline : .large)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Button("Manual spending", systemImage: "pencil") { showsAdd = true }
                    NavigationLink("Import screenshot", destination: ImportInboxView())
                } label: { Label("Add", systemImage: "plus") }
                .accessibilityIdentifier("addMenu")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") { showsSettings = true }
                    .accessibilityIdentifier("showSettings")
            }
        }
        .navigationDestination(isPresented: $showsAdd) { LogSpendingView() }
        .navigationDestination(isPresented: $showsSetup) { CaptureOnboardingView() }
        .sheet(item: $incomingDraft, onDismiss: { Task { await reloadPending(); await openIncomingDraft() } }) { ImportReviewView(draft: $0) }
        .task { await reloadPending(); await openIncomingDraft() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await reloadPending(); await openIncomingDraft() } } }
        .onReceive(NotificationCenter.default.publisher(for: .init("MoneyFinderScreenshotReceived"))) { _ in Task { await openIncomingDraft() } }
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

    private func openIncomingDraft() async {
        guard incomingDraft == nil,
              UserDefaults.standard.bool(forKey: CapturePreferences.setupSeenKey),
              let id = UserDefaults.standard.string(forKey: "pendingScreenshotImport") else { return }
        do {
            if let draft = try await ImportStore.shared.drafts().first(where: { $0.id.uuidString == id }) {
                incomingDraft = draft
                UserDefaults.standard.removeObject(forKey: "pendingScreenshotImport")
            }
        } catch { deletionError = "Couldn’t open the capture. Find it under Review screenshots." }
    }

    private func reloadPending() async {
        pendingDrafts = (try? await ImportStore.shared.drafts()) ?? []
    }
}

private struct SpendingSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(CapturePreferences.autoSaveKey) private var autoSave = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Capture Finder") {
                    Toggle("Automatically save eligible captures", isOn: $autoSave)
                    Text("Completed outgoing expenses with required fields and no duplicate are saved. Every saved item remains editable; uncertain captures stay in Needs review.").font(.caption)
                    NavigationLink("Set up Capture Finder", destination: CaptureOnboardingView())
                }
                Section {
                    ReminderControlView()
                } header: {
                    Text("Reminders")
                } footer: {
                    Text("An optional nudge to log your spending.")
                }
                Section("Optional transaction automations") {
                    Text("Shortcuts can trigger from a user-selected app notification or Wallet transaction. MoneyFinder does not currently read arbitrary notification text, and notifications may represent income, failures, refunds, or duplicates.")
                    Link("Apple: Notification and app automations", destination: URL(string: "https://support.apple.com/guide/shortcuts/apd932ff833f/ios")!)
                    Link("Apple: Wallet transaction automations", destination: URL(string: "https://support.apple.com/guide/shortcuts/apd65c67538a/ios")!)
                    Text("For now, use Back Tap Capture Finder for screenshot intake. Do not connect a notification trigger directly to the image-import action.").font(.caption).foregroundStyle(.secondary)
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
