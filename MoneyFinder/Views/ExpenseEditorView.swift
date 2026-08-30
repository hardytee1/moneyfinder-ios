import SwiftData
import SwiftUI

struct ExpenseEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var amountText: String
    @State private var occurredOn: Date
    @State private var validationMessage: String?
    @FocusState private var amountIsFocused: Bool

    let expense: Expense?

    init(expense: Expense? = nil) {
        self.expense = expense
        let profile = expense.map {
            CurrencyProfile(code: $0.currencyCode, fractionDigits: $0.currencyFractionDigits)
        } ?? AppCurrency.current()
        _amountText = State(initialValue: expense.map {
            CurrencyAmount.editableString(minorUnits: $0.amountMinorUnits, profile: profile)
        } ?? "")
        _occurredOn = State(initialValue: expense.map {
            SpendingDate.pickerDate(from: $0.occurredAt)
        } ?? .now)
    }

    private var currency: CurrencyProfile {
        expense.map {
            CurrencyProfile(code: $0.currencyCode, fractionDigits: $0.currencyFractionDigits)
        } ?? AppCurrency.current()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Amount") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(currency.code)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        TextField("0", text: $amountText)
                            .font(.system(.largeTitle, design: .rounded, weight: .bold))
                            .keyboardType(.decimalPad)
                            .focused($amountIsFocused)
                            .accessibilityLabel("Amount in \(currency.code)")

                        if let validationMessage {
                            Text(validationMessage)
                                .font(.caption)
                                .foregroundStyle(.red)
                                .accessibilityLabel("Amount error: \(validationMessage)")
                        }
                    }
                    .padding(.vertical, 8)
                }

                Section {
                    DatePicker(
                        "Date",
                        selection: $occurredOn,
                        in: ...SpendingDate.endOfToday(),
                        displayedComponents: .date
                    )
                } footer: {
                    Text("That’s all you need to log.")
                }
            }
            .navigationTitle(expense == nil ? "Add spending" : "Edit spending")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .fontWeight(.semibold)
                }
            }
            .onAppear {
                if expense == nil {
                    amountIsFocused = true
                }
            }
            .onChange(of: amountText) {
                validationMessage = nil
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        do {
            let minorUnits = try CurrencyAmount.parseMinorUnits(amountText, profile: currency)
            let normalizedDate = SpendingDate.canonicalDate(from: occurredOn)

            if let expense {
                expense.amountMinorUnits = minorUnits
                expense.occurredAt = normalizedDate
            } else {
                modelContext.insert(
                    Expense(
                        amountMinorUnits: minorUnits,
                        currencyCode: currency.code,
                        currencyFractionDigits: currency.fractionDigits,
                        occurredAt: normalizedDate
                    )
                )
            }

            try modelContext.save()
            dismiss()
        } catch let error as CurrencyInputError {
            validationMessage = error.localizedDescription
        } catch {
            modelContext.rollback()
            validationMessage = "This entry could not be saved. Please try again."
        }
    }
}
