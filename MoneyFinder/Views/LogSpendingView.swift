import SwiftData
import SwiftUI
import UIKit

/// The app's default destination. Analysis is deliberately one navigation step away.
struct LogSpendingView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var incomingDraft: ImportDraft?
    @State private var category = "uncategorized"
    @State private var amountText = ""
    @State private var occurredOn = Date.now
    @State private var dateWasEdited = false
    @State private var savedExpense: Expense?
    @State private var errorMessage: String?
    @State private var showsInsights = false
    @State private var showsImports = false
    @State private var amountIsFocused = false

    private let currency = AppCurrency.current()

    private var parsedAmount: Int64? {
        try? CurrencyAmount.parseMinorUnits(amountText, profile: currency)
    }

    private var inputError: String? {
        guard !amountText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        do {
            _ = try CurrencyAmount.parseMinorUnits(amountText, profile: currency)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("What did you spend?")
                            .font(.title2.bold())
                        Text("A quick note of anything you spend.")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                }

                if #available(iOS 18, *) {
                    Section {
                        AddCaptureShortcutButton()
                    } footer: {
                        Text("Add the ready-made Capture Spending shortcut, then choose it for Back Tap in Settings.")
                    }
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Amount · \(currency.code)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        CurrencyAmountField(
                            text: $amountText,
                            isFocused: $amountIsFocused,
                            currency: currency,
                            textStyle: .largeTitle,
                            canSave: parsedAmount != nil,
                            onSave: save
                        )
                    }
                    .padding(.vertical, 8)

                    DatePicker(
                        "Date",
                        selection: Binding(
                            get: { occurredOn },
                            set: {
                                occurredOn = $0
                                dateWasEdited = true
                            }
                        ),
                        in: ...SpendingDate.endOfToday(),
                        displayedComponents: .date
                    )
                    .datePickerStyle(.compact)
                    .accessibilityIdentifier("expenseDate")
                    Picker("Category", selection: $category) {
                        ForEach(ExpenseCategory.allCases) { Text($0.title).tag($0.rawValue) }
                    }.accessibilityIdentifier("expenseCategory")
                } footer: {
                    if let inputError {
                        Label(inputError, systemImage: "exclamationmark.circle")
                            .foregroundStyle(.red)
                    }
                }

                if !amountIsFocused {
                    Section {
                        Button(action: save) {
                            Text("Save Spending")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(parsedAmount == nil)
                        .accessibilityIdentifier("saveExpense")
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                }

                if let savedExpense, !savedExpense.isDeleted, savedExpense.modelContext != nil {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Spending saved", systemImage: "checkmark.circle.fill")
                                .font(.headline)
                            Text(
                                "\(CurrencyAmount.formatted(minorUnits: savedExpense.amountMinorUnits, profile: currency)) · \(SpendingDate.formattedDate(savedExpense.occurredAt))"
                            )
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)

                        Button("Undo Last Save", action: undoSave)
                            .accessibilityIdentifier("undoSave")
                    }
                }
            }
            .navigationTitle("Spending")
            .navigationBarTitleDisplayMode(dynamicTypeSize.isAccessibilitySize ? .inline : .large)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Imports") { showsImports = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Insights") {
                        amountIsFocused = false
                        showsInsights = true
                    }
                    .accessibilityIdentifier("showInsights")
                }
            }
            .navigationDestination(isPresented: $showsImports) { ImportInboxView() }
            .navigationDestination(isPresented: $showsInsights) {
                SpendingView()
            }
            .alert(
                "Couldn’t Save Changes",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "Please try again.")
            }
            .sheet(item: $incomingDraft) { ImportReviewView(draft: $0) }
            .task { await openIncomingDraft() }
            .onReceive(NotificationCenter.default.publisher(for: .init("MoneyFinderScreenshotReceived"))) { _ in
                Task { await openIncomingDraft() }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await openIncomingDraft() } }
                // A blank form should still default to today after an overnight pause.
                if phase == .active, amountText.isEmpty, !dateWasEdited {
                    occurredOn = .now
                }
            }
            #if DEBUG
                .onAppear {
                    let arguments = ProcessInfo.processInfo.arguments
                    if arguments.contains("-showImports") { showsImports = true }
                    if arguments.contains("-showInsights") { showsInsights = true }
                    if arguments.contains("-showAddExpense") { amountIsFocused = true }
                }
            #endif
        }
    }

    private func openIncomingDraft() async {
        guard incomingDraft == nil,
              let id = UserDefaults.standard.string(forKey: "pendingScreenshotImport") else { return }
        do {
            if let draft = try await ImportStore.shared.drafts().first(where: { $0.id.uuidString == id }) {
                incomingDraft = draft
                UserDefaults.standard.removeObject(forKey: "pendingScreenshotImport")
            }
        } catch { errorMessage = "Couldn’t open the imported screenshot. Try Imports again." }
    }

    private func save() {
        guard let minorUnits = parsedAmount else { return }
        let expense = Expense(
            amountMinorUnits: minorUnits,
            currencyCode: currency.code,
            currencyFractionDigits: currency.fractionDigits,
            occurredAt: SpendingDate.canonicalDate(from: occurredOn)
        )
        expense.categoryRawValue = category
        modelContext.insert(expense)
        do {
            try modelContext.save()
            savedExpense = expense
            category = "uncategorized"
            amountText = ""
            occurredOn = .now
            dateWasEdited = false
            amountIsFocused = false
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            UIAccessibility.post(notification: .announcement, argument: "Spending saved")
        } catch {
            modelContext.rollback()
            errorMessage =
                "Your entry couldn’t be saved. Your amount and date are still here so you can try again."
        }
    }

    private func undoSave() {
        guard let expense = savedExpense, !expense.isDeleted, expense.modelContext != nil else {
            savedExpense = nil
            return
        }
        // Preserve any newer draft when undoing the previous entry.
        let restoredAmount = CurrencyAmount.editableString(
            minorUnits: expense.amountMinorUnits, profile: currency)
        let restoredDate = SpendingDate.pickerDate(from: expense.occurredAt)
        let restoredCategory = expense.categoryRawValue
        modelContext.delete(expense)
        do {
            try modelContext.save()
            savedExpense = nil
            if amountText.isEmpty, !dateWasEdited, category == "uncategorized" {
                category = restoredCategory
                amountText = CurrencyAmount.formattedInput(restoredAmount)
                occurredOn = restoredDate
                dateWasEdited = true
            }
            UIAccessibility.post(notification: .announcement, argument: "Last save undone")
        } catch {
            modelContext.rollback()
            errorMessage = "The entry couldn’t be removed. Please try Undo again."
        }
    }
}
