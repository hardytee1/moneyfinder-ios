import SwiftData
import SwiftUI

struct BudgetEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.ledgerDirectory) private var directory
    @Query private var accounts: [Account]
    @State private var name: String
    @State private var amountText: String
    @State private var currency: CurrencyProfile
    @State private var period: InsightPeriod
    @State private var categories: Set<String>
    @State private var amountIsFocused = false
    @State private var confirmsDeletion = false
    @State private var saveFailed = false

    private let budget: Budget?

    init(budget: Budget? = nil) {
        self.budget = budget
        _name = State(initialValue: budget?.name ?? "")
        _amountText = State(initialValue: budget.map {
            CurrencyAmount.formattedInput(
                CurrencyAmount.editableString(minorUnits: $0.amountMinorUnits, profile: $0.profile))
        } ?? "")
        _currency = State(initialValue: budget?.profile ?? AppCurrency.current())
        _period = State(initialValue: budget?.period ?? .month)
        _categories = State(initialValue: budget?.categories ?? [])
    }

    private var amount: Int64? { try? CurrencyAmount.parseMinorUnits(amountText, profile: currency) }
    private var canSave: Bool { !name.trimmed.isEmpty && amount != nil }

    /// Currencies the user actually has, not every one in the world.
    private var currencyChoices: [CurrencyProfile] {
        var seen = Set<CurrencyProfile>()
        return ([currency, AppCurrency.current()] + AccountLedger.active(accounts).map(\.profile))
            .filter { seen.insert($0).inserted }
    }

    private var categoryChoices: [CategoryInfo] {
        let choices = directory.categories.choices(for: .payment)
        let missing = categories.subtracting(choices.map(\.id)).sorted().map { directory.categories.info(for: $0) }
        return choices + missing
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, such as Eating out", text: $name).accessibilityIdentifier("budgetName")
                    HStack {
                        Text(currency.code).foregroundStyle(.secondary)
                        CurrencyAmountField(
                            text: $amountText, isFocused: $amountIsFocused, currency: currency,
                            textStyle: .title2, alignment: .right, identifier: "budgetAmount",
                            canSave: canSave, onSave: save)
                    }
                    Picker("Every", selection: $period) {
                        ForEach(InsightPeriod.allCases) { Text($0.title).tag($0) }
                    }
                    if currencyChoices.count > 1 {
                        Picker("Currency", selection: $currency) {
                            ForEach(currencyChoices, id: \.self) { Text($0.code).tag($0) }
                        }
                    }
                } footer: {
                    if !amountText.trimmed.isEmpty, amount == nil {
                        Text("Enter a valid amount.").foregroundStyle(.red)
                    }
                }
                Section {
                    ForEach(categoryChoices) { category in
                        Button { categories.formSymmetricDifference([category.id]) } label: {
                            HStack {
                                CategoryLabel(info: category)
                                if categories.contains(category.id) {
                                    Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("budgetCategory.\(category.id)")
                        .accessibilityAddTraits(categories.contains(category.id) ? .isSelected : [])
                    }
                } header: {
                    Text("Categories")
                } footer: {
                    Text(categories.isEmpty ? "Nothing selected: this budget covers all spending." : "Only selected categories count.")
                }
                if budget != nil {
                    Section {
                        Button("Delete Budget", role: .destructive) { confirmsDeletion = true }
                            .accessibilityIdentifier("deleteBudget")
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(budget == nil ? "New Budget" : "Edit Budget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(!canSave).accessibilityIdentifier("saveBudget")
                }
            }
            .confirmationDialog("Delete this budget?", isPresented: $confirmsDeletion, titleVisibility: .visible) {
                Button("Delete Budget", role: .destructive, action: delete)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your transactions aren’t affected.")
            }
            .alert("Couldn’t Save Budget", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Nothing was changed. Please try again.")
            }
        }
        .interactiveDismissDisabled(budget == nil && !(name.isEmpty && amountText.isEmpty))
        .holdsIncomingCaptures()
    }

    private func save() {
        guard let amount, canSave else { return }
        let saved: Budget
        if let budget {
            saved = budget
        } else {
            saved = Budget(name: "", amountMinorUnits: amount, profile: currency)
            modelContext.insert(saved)
        }
        saved.name = name.trimmed
        saved.amountMinorUnits = amount
        saved.currencyCode = currency.code
        saved.currencyFractionDigits = currency.fractionDigits
        saved.period = period
        saved.categories = categories
        commit()
    }

    private func delete() {
        guard let budget else { return }
        modelContext.delete(budget)
        commit()
    }

    private func commit() {
        do {
            try modelContext.save()
            dismiss()
        } catch {
            modelContext.rollback()
            saveFailed = true
        }
    }
}
