import SwiftData
import SwiftUI
import UIKit

/// Adds or edits a payment, income or transfer.
struct ExpenseEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var accounts: [Account]

    private struct Fields: Equatable {
        var kind: TransactionKind = .payment
        var amountText = ""
        var receivedText = ""
        var category = "uncategorized"
        var accountID: UUID?
        var destinationID: UUID?
        var occurredOn = Date.now
        var hasTime = true
        var note = ""
        var imageData: Data?
    }

    private enum AlertKind { case save, delete }

    @State private var fields: Fields
    @State private var original: Fields
    @State private var didPrepare = false
    @State private var showsNewCategory = false
    @State private var showsDiscardConfirmation = false
    @State private var showsDeleteConfirmation = false
    @State private var failure: AlertKind?
    @State private var amountIsFocused = false
    @State private var receivedIsFocused = false

    private let expense: Expense?
    private let requestedAccountID: UUID?

    init(request: TransactionEditorRequest) {
        expense = request.expense
        requestedAccountID = request.accountID
        var fields = Fields()
        if let expense = request.expense {
            fields.kind = expense.kind
            fields.amountText = Self.text(expense.amountMinorUnits, expense.profile)
            fields.category = expense.categoryRawValue
            fields.accountID = expense.accountID
            fields.destinationID = expense.destinationAccountID
            fields.occurredOn = SpendingDate.pickerDate(from: expense.occurredAt, minuteOfDay: expense.minuteOfDay)
            fields.hasTime = expense.minuteOfDay != nil
            fields.note = expense.note
        }
        _fields = State(initialValue: fields)
        _original = State(initialValue: fields)
    }

    private static func text(_ minorUnits: Int64, _ profile: CurrencyProfile) -> String {
        CurrencyAmount.formattedInput(CurrencyAmount.editableString(minorUnits: minorUnits, profile: profile))
    }

    // MARK: Derived values

    private func account(_ id: UUID?) -> Account? { accounts.first { $0.id == id } }

    /// A saved entry keeps its currency. A new one takes it from the chosen account.
    private var currency: CurrencyProfile {
        expense?.profile ?? account(fields.accountID)?.profile ?? AppCurrency.current()
    }

    private var sourceChoices: [Account] {
        let active = AccountLedger.active(accounts)
        guard let expense else { return active }
        let matching = active.filter { $0.profile == expense.profile }
        guard let current = account(expense.accountID), current.isArchived else { return matching }
        return matching + [current]
    }

    private var destinationChoices: [Account] {
        let choices = AccountLedger.active(accounts).filter { $0.id != fields.accountID }
        guard let current = account(expense?.destinationAccountID), current.isArchived else { return choices }
        return choices + [current]
    }

    private var parsedAmount: Int64? { try? CurrencyAmount.parseMinorUnits(fields.amountText, profile: currency) }

    /// Set only for a transfer into another currency, where the amount that arrives has to be entered.
    private var receivedCurrency: CurrencyProfile? {
        guard fields.kind == .transfer, let profile = account(fields.destinationID)?.profile, profile != currency
        else { return nil }
        return profile
    }

    private var parsedReceived: Int64? {
        receivedCurrency.flatMap { try? CurrencyAmount.parseMinorUnits(fields.receivedText, profile: $0) }
    }

    private var transferIsComplete: Bool {
        fields.kind != .transfer || (
            fields.accountID != nil && fields.destinationID != nil && fields.accountID != fields.destinationID
                && (receivedCurrency == nil || parsedReceived != nil))
    }

    private var hasChanges: Bool { fields != original }
    private var canSave: Bool { parsedAmount != nil && transferIsComplete && (expense == nil || hasChanges) }

    private func validationMessage(_ text: String, _ profile: CurrencyProfile) -> String? {
        guard !text.trimmed.isEmpty else { return nil }
        do {
            _ = try CurrencyAmount.parseMinorUnits(text, profile: profile)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: View

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $fields.kind) {
                        ForEach(TransactionKind.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("transactionKind")
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
                amountSection
                accountSection
                Section {
                    if fields.kind != .transfer {
                        CategoryPicker(kind: fields.kind, selection: $fields.category)
                        Button("New Category", systemImage: "plus.circle") {
                            dismissKeyboard()
                            showsNewCategory = true
                        }
                        .accessibilityIdentifier("newCategory")
                    }
                    DatePicker(
                        "Date", selection: $fields.occurredOn, in: ...SpendingDate.endOfToday(),
                        displayedComponents: .date
                    )
                    .accessibilityIdentifier("expenseDate")
                    if fields.hasTime {
                        DatePicker("Time", selection: $fields.occurredOn, displayedComponents: .hourAndMinute)
                            .accessibilityIdentifier("expenseTime")
                    } else {
                        Button("Add Time", systemImage: "clock") { fields.hasTime = true }
                            .accessibilityIdentifier("addExpenseTime")
                    }
                }
                Section("Notes") {
                    TextField("Merchant or note (optional)", text: $fields.note, axis: .vertical)
                        .lineLimit(1...6)
                        .accessibilityIdentifier("expenseNote")
                }
                AttachmentSection(imageData: $fields.imageData)
                if expense != nil {
                    Section {
                        Button("Delete Transaction", role: .destructive) {
                            dismissKeyboard()
                            showsDeleteConfirmation = true
                        }
                        .accessibilityIdentifier("deleteExpense")
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(expense == nil ? "New Transaction" : "Edit Transaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: cancel)
                        .accessibilityIdentifier("cancelExpense")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(!canSave)
                        .accessibilityIdentifier("saveExpense")
                }
            }
            .onAppear(perform: prepare)
            .sheet(isPresented: $showsNewCategory) { CategoryEditorView { fields.category = $0 } }
            .onChange(of: fields.kind) { _, kind in
                if kind == .transfer { chooseTransferAccounts() }
            }
            .onChange(of: fields.accountID) { _, accountID in
                if fields.destinationID == accountID { fields.destinationID = nil }
            }
            .confirmationDialog(
                "Delete this transaction?", isPresented: $showsDeleteConfirmation, titleVisibility: .visible
            ) {
                Button("Delete Transaction", role: .destructive, action: deleteExpense)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This transaction will be permanently deleted.")
            }
            .confirmationDialog(
                "Discard your changes?", isPresented: $showsDiscardConfirmation, titleVisibility: .visible
            ) {
                Button("Discard Changes", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            } message: {
                Text("Your changes haven’t been saved.")
            }
            .alert(
                failure == .delete ? "Unable to Delete" : "Unable to Save",
                isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(failure == .delete
                    ? "This transaction has not been deleted. Please try again."
                    : "Your changes are still here. Please try saving again.")
            }
        }
        .interactiveDismissDisabled(hasChanges)
        .accessibilityAction(.escape) { cancel() }
        .holdsIncomingCaptures()
    }

    private var amountSection: some View {
        Section {
            HStack {
                Text(currency.code).foregroundStyle(.secondary)
                CurrencyAmountField(
                    text: $fields.amountText, isFocused: $amountIsFocused, currency: currency,
                    textStyle: .title1, alignment: .right, canSave: canSave, onSave: save)
            }
        } header: {
            Text("Amount")
        } footer: {
            if let message = validationMessage(fields.amountText, currency) {
                Text(message).foregroundStyle(.red).accessibilityLabel("Amount error: \(message)")
            }
        }
    }

    @ViewBuilder
    private var accountSection: some View {
        if fields.kind == .transfer {
            Section {
                AccountPicker(title: "From", accounts: sourceChoices, allowsNone: false, selection: $fields.accountID)
                    .accessibilityIdentifier("transferSource")
                AccountPicker(title: "To", accounts: destinationChoices, allowsNone: false, selection: $fields.destinationID)
                    .accessibilityIdentifier("transferDestination")
                if let receivedCurrency {
                    HStack {
                        Text("Received · \(receivedCurrency.code)").foregroundStyle(.secondary)
                        CurrencyAmountField(
                            text: $fields.receivedText, isFocused: $receivedIsFocused, currency: receivedCurrency,
                            alignment: .right, accessibilityName: "Amount received in \(receivedCurrency.code)",
                            identifier: "receivedAmountField", canSave: canSave, onSave: save)
                    }
                }
            } header: {
                Text("Accounts")
            } footer: {
                if AccountLedger.active(accounts).count < 2 {
                    Text("A transfer needs two accounts. Add them in Settings → Accounts.")
                } else if let receivedCurrency, let message = validationMessage(fields.receivedText, receivedCurrency) {
                    Text(message).foregroundStyle(.red)
                }
            }
        } else if !sourceChoices.isEmpty {
            Section {
                AccountPicker(title: "Account", accounts: sourceChoices, selection: $fields.accountID)
                    .accessibilityIdentifier("expenseAccount")
            }
        }
    }

    // MARK: Actions

    /// Runs once, when the accounts and the attachment can be read.
    private func prepare() {
        guard !didPrepare else { return }
        didPrepare = true
        if let expense {
            fields.imageData = expense.attachment?.imageData
            if let received = expense.destinationAmountMinorUnits, let profile = account(expense.destinationAccountID)?.profile {
                fields.receivedText = Self.text(received, profile)
            }
        } else {
            let active = AccountLedger.active(accounts)
            fields.accountID = (active.first { $0.id == requestedAccountID } ?? active.first)?.id
            amountIsFocused = true
        }
        original = fields
    }

    private func chooseTransferAccounts() {
        if fields.accountID == nil { fields.accountID = sourceChoices.first?.id }
        if fields.destinationID == nil { fields.destinationID = destinationChoices.first?.id }
    }

    private func dismissKeyboard() {
        amountIsFocused = false
        receivedIsFocused = false
    }

    private func cancel() {
        if hasChanges {
            dismissKeyboard()
            showsDiscardConfirmation = true
        } else {
            dismiss()
        }
    }

    private func save() {
        guard canSave, let minorUnits = parsedAmount else { return }
        let entry: Expense
        if let expense {
            entry = expense
        } else {
            entry = Expense(
                amountMinorUnits: minorUnits, currencyCode: currency.code,
                currencyFractionDigits: currency.fractionDigits)
            modelContext.insert(entry)
        }
        entry.kind = fields.kind
        entry.amountMinorUnits = minorUnits
        entry.occurredAt = SpendingDate.canonicalDate(from: fields.occurredOn)
        entry.minuteOfDay = fields.hasTime ? SpendingDate.minuteOfDay(from: fields.occurredOn) : nil
        entry.note = fields.note.trimmed
        entry.categoryRawValue = fields.kind == .transfer ? "uncategorized" : fields.category
        entry.accountID = fields.accountID
        entry.destinationAccountID = fields.kind == .transfer ? fields.destinationID : nil
        entry.destinationAmountMinorUnits = parsedReceived
        if fields.imageData != original.imageData { entry.setAttachment(fields.imageData) }
        do {
            try modelContext.save()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            UIAccessibility.post(notification: .announcement, argument: "Transaction saved")
            dismiss()
        } catch {
            modelContext.rollback()
            failure = .save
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
            failure = .delete
        }
    }
}
