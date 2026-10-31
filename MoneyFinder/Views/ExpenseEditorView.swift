import SwiftData
import SwiftUI

struct ExpenseEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var note: String
    @State private var originalNote: String
    @State private var category: String
    @State private var originalCategory: String
    @State private var amountText: String
    @State private var occurredOn: Date
    @State private var originalAmountMinorUnits: Int64?
    @State private var originalDate: Date
    @State private var showsDiscardConfirmation = false
    @State private var showsDeleteConfirmation = false
    @State private var showsPersistenceError = false
    @State private var persistenceErrorTitle = "Unable to Save"
    @State private var persistenceErrorMessage = ""
    @State private var amountIsFocused = false

    let expense: Expense?

    init(expense: Expense? = nil) {
        self.expense = expense
        _note = State(initialValue: expense?.note ?? "")
        _originalNote = State(initialValue: expense?.note ?? "")
        _category = State(initialValue: expense?.categoryRawValue ?? "uncategorized")
        _originalCategory = State(initialValue: expense?.categoryRawValue ?? "uncategorized")
        let profile =
            expense.map {
                CurrencyProfile(code: $0.currencyCode, fractionDigits: $0.currencyFractionDigits)
            } ?? AppCurrency.current()
        _amountText = State(
            initialValue: expense.map {
                CurrencyAmount.formattedInput(
                    CurrencyAmount.editableString(minorUnits: $0.amountMinorUnits, profile: profile)
                )
            } ?? "")
        let initialDate = expense.map {
            SpendingDate.pickerDate(from: $0.occurredAt)
        } ?? .now
        _occurredOn = State(initialValue: initialDate)
        _originalAmountMinorUnits = State(initialValue: expense?.amountMinorUnits)
        _originalDate = State(initialValue: SpendingDate.canonicalDate(from: initialDate))
    }

    private var currency: CurrencyProfile {
        expense.map {
            CurrencyProfile(code: $0.currencyCode, fractionDigits: $0.currencyFractionDigits)
        } ?? AppCurrency.current()
    }

    private var parsedAmount: Int64? {
        try? CurrencyAmount.parseMinorUnits(amountText, profile: currency)
    }

    private var hasChanges: Bool {
        if note != originalNote { return true }
        if category != originalCategory { return true }
        if SpendingDate.canonicalDate(from: occurredOn) != originalDate {
            return true
        }

        if let originalAmountMinorUnits {
            return parsedAmount != originalAmountMinorUnits
        }

        return !amountText.isEmpty
    }

    private var canSave: Bool {
        parsedAmount != nil && hasChanges
    }

    private var validationMessage: String? {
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
                    HStack {
                        Text(currency.code)
                            .foregroundStyle(.secondary)

                        CurrencyAmountField(
                            text: $amountText,
                            isFocused: $amountIsFocused,
                            currency: currency,
                            textStyle: .body,
                            alignment: .right,
                            canSave: canSave,
                            onSave: save
                        )
                        .accessibilityLabel("Amount in \(currency.code)")
                        .accessibilityIdentifier("amountField")
                    }
                } header: {
                    Text("Amount")
                } footer: {
                    if let validationMessage {
                        Text(validationMessage)
                            .foregroundStyle(.red)
                            .accessibilityLabel("Amount error: \(validationMessage)")
                    }
                }

                Section {
                    DatePicker(
                        "Date",
                        selection: $occurredOn,
                        in: ...SpendingDate.endOfToday(),
                        displayedComponents: .date
                    )
                    .datePickerStyle(.compact)
                    .accessibilityIdentifier("expenseDate")
                } footer: {
                    Text("Choose the day you made this purchase.")
                }

                Section {
                    TextField("Merchant / note (optional)", text: $note).accessibilityIdentifier("expenseNote")
                    Picker("Category", selection: $category) {
                        if ExpenseCategory(rawValue: category) == nil { Text(category).tag(category) }
                        ForEach(ExpenseCategory.allCases) { Text($0.title).tag($0.rawValue) }
                    }.accessibilityIdentifier("expenseCategory")
                }
                if expense != nil {
                    Section {
                        Button("Delete Spending", role: .destructive) {
                            amountIsFocused = false
                            showsDeleteConfirmation = true
                        }
                        .accessibilityIdentifier("deleteExpense")
                    }
                }
            }
            .navigationTitle(expense == nil ? "Add Spending" : "Edit Spending")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: cancel)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(!canSave)
                        .accessibilityIdentifier("saveExpense")
                }
            }
            .onAppear {
                if expense == nil {
                    amountIsFocused = true
                }
            }
            .confirmationDialog(
                "Delete this spending entry?",
                isPresented: $showsDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete Spending", role: .destructive, action: deleteExpense)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This entry will be permanently deleted.")
            }
            .confirmationDialog(
                "Discard your changes?",
                isPresented: $showsDiscardConfirmation,
                titleVisibility: .visible
            ) {
                Button("Discard Changes", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            } message: {
                Text("Your changes haven’t been saved.")
            }
            .alert(persistenceErrorTitle, isPresented: $showsPersistenceError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(persistenceErrorMessage)
            }
        }
        .presentationDetents([.large])
        .interactiveDismissDisabled(hasChanges)
        .accessibilityAction(.escape) { cancel() }
    }

    private func cancel() {
        if hasChanges {
            amountIsFocused = false
            showsDiscardConfirmation = true
        } else {
            dismiss()
        }
    }

    private func save() {
        guard canSave, let minorUnits = parsedAmount else { return }

        do {
            let normalizedDate = SpendingDate.canonicalDate(from: occurredOn)

            if let expense {
                expense.note = note
                expense.categoryRawValue = category
                expense.amountMinorUnits = minorUnits
                expense.occurredAt = normalizedDate
            } else {
                let newExpense = Expense(
                    amountMinorUnits: minorUnits,
                    currencyCode: currency.code,
                    currencyFractionDigits: currency.fractionDigits,
                    occurredAt: normalizedDate
                )
                newExpense.note = note
                newExpense.categoryRawValue = category
                modelContext.insert(newExpense)
            }

            try modelContext.save()
            dismiss()
        } catch {
            modelContext.rollback()
            persistenceErrorTitle = "Unable to Save"
            persistenceErrorMessage = "Your changes are still here. Please try saving again."
            showsPersistenceError = true
        }
    }

    private func deleteExpense() {
        guard let expense else { return }

        modelContext.delete(expense)
        do {
            try modelContext.save()
            dismiss()
        } catch {
            modelContext.rollback()
            persistenceErrorTitle = "Unable to Delete"
            persistenceErrorMessage = "This entry has not been deleted. Please try again."
            showsPersistenceError = true
        }
    }
}
