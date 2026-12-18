import SwiftData
import SwiftUI
import UIKit

struct PlannedPaymentEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Environment(ReminderManager.self) private var reminderManager
    @Query private var accounts: [Account]
    @State private var name: String
    @State private var kind: TransactionKind
    @State private var amountText: String
    @State private var category: String
    @State private var accountID: UUID?
    @State private var dueOn: Date
    @State private var frequency: PlanFrequency
    @State private var reminderLeadDays: Int
    @State private var note: String
    @State private var didPrepare = false
    @State private var amountIsFocused = false
    @State private var isSaving = false
    @State private var confirmsDeletion = false
    @State private var saveFailed = false

    private let plan: PlannedPayment?

    init(plan: PlannedPayment? = nil) {
        self.plan = plan
        _name = State(initialValue: plan?.name ?? "")
        _kind = State(initialValue: plan?.kind ?? .payment)
        _amountText = State(initialValue: plan.map {
            CurrencyAmount.formattedInput(
                CurrencyAmount.editableString(minorUnits: $0.amountMinorUnits, profile: $0.profile))
        } ?? "")
        _category = State(initialValue: plan?.categoryRawValue ?? "uncategorized")
        _accountID = State(initialValue: plan?.accountID)
        _dueOn = State(initialValue: plan.map { SpendingDate.pickerDate(from: $0.nextDueAt) } ?? .now)
        _frequency = State(initialValue: plan?.frequency ?? .monthly)
        _reminderLeadDays = State(initialValue: plan?.reminderLeadDays ?? 1)
        _note = State(initialValue: plan?.note ?? "")
    }

    private var currency: CurrencyProfile {
        accounts.first { $0.id == accountID }?.profile ?? plan?.profile ?? AppCurrency.current()
    }

    private var amount: Int64? { try? CurrencyAmount.parseMinorUnits(amountText, profile: currency) }
    private var canSave: Bool { !name.trimmed.isEmpty && amount != nil && !isSaving }

    private static let reminderChoices: [(days: Int, title: String)] = [
        (PlannedPayment.noReminder, "None"), (0, "On the day"), (1, "1 day before"),
        (3, "3 days before"), (7, "1 week before"),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, such as Netflix", text: $name).accessibilityIdentifier("planName")
                    Picker("Type", selection: $kind) {
                        Text(TransactionKind.payment.title).tag(TransactionKind.payment)
                        Text(TransactionKind.income.title).tag(TransactionKind.income)
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        Text(currency.code).foregroundStyle(.secondary)
                        CurrencyAmountField(
                            text: $amountText, isFocused: $amountIsFocused, currency: currency,
                            textStyle: .title2, alignment: .right, identifier: "planAmount",
                            canSave: canSave, onSave: save)
                    }
                } footer: {
                    if !amountText.trimmed.isEmpty, amount == nil {
                        Text("Enter a valid amount.").foregroundStyle(.red)
                    }
                }
                Section {
                    DatePicker(plan == nil ? "First due" : "Next due", selection: $dueOn, displayedComponents: .date)
                        .accessibilityIdentifier("planDate")
                    Picker("Repeats", selection: $frequency) {
                        ForEach(PlanFrequency.allCases) { Text($0.title).tag($0) }
                    }
                    .accessibilityIdentifier("planFrequency")
                    Picker("Reminder", selection: $reminderLeadDays) {
                        ForEach(Self.reminderChoices, id: \.days) { Text($0.title).tag($0.days) }
                    }
                    .accessibilityIdentifier("planReminder")
                } footer: {
                    if reminderLeadDays != PlannedPayment.noReminder {
                        if reminderManager.authorizationState == .denied {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Notifications are off for MoneyFinder, so this reminder can’t be shown.")
                                Button("Open iOS Settings") {
                                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                                }
                                .font(.footnote)
                            }
                        } else {
                            Text("You’ll get a notification at 9:00 in the morning.")
                        }
                    }
                }
                Section {
                    CategoryPicker(kind: kind, selection: $category)
                    let choices = AccountLedger.active(accounts)
                    if !choices.isEmpty {
                        AccountPicker(title: "Account", accounts: choices, selection: $accountID)
                            .accessibilityIdentifier("planAccount")
                    }
                }
                Section("Notes") {
                    TextField("Optional", text: $note, axis: .vertical).lineLimit(1...4)
                }
                if plan != nil {
                    Section {
                        Button("Delete Planned Payment", role: .destructive) { confirmsDeletion = true }
                            .accessibilityIdentifier("deletePlan")
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(plan == nil ? "New Planned Payment" : "Edit Planned Payment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(!canSave).accessibilityIdentifier("savePlan")
                }
            }
            .onAppear(perform: prepare)
            .task { await reminderManager.refreshAuthorizationStatus() }
            .confirmationDialog("Delete this planned payment?", isPresented: $confirmsDeletion, titleVisibility: .visible) {
                Button("Delete Planned Payment", role: .destructive, action: delete)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Transactions you already recorded stay in your history.")
            }
            .alert("Couldn’t Save", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Nothing was changed. Please try again.")
            }
        }
        .interactiveDismissDisabled(plan == nil && !(name.isEmpty && amountText.isEmpty))
        .holdsIncomingCaptures()
    }

    private func prepare() {
        guard !didPrepare else { return }
        didPrepare = true
        let active = AccountLedger.active(accounts)
        if plan == nil {
            accountID = active.first?.id
        } else if !active.contains(where: { $0.id == accountID }) {
            accountID = nil
        }
    }

    /// Asks for notification permission here, where the reason for it is on screen.
    private func save() {
        guard canSave else { return }
        isSaving = true
        Task {
            if reminderLeadDays != PlannedPayment.noReminder { _ = await reminderManager.requestAuthorization() }
            store()
            isSaving = false
        }
    }

    private func store() {
        guard let amount else { return }
        let dueAt = SpendingDate.canonicalDate(from: dueOn)
        let saved: PlannedPayment
        if let plan {
            saved = plan
            // Only a new date or rhythm moves the anchor; otherwise a plan on the 31st would drift after February.
            if plan.nextDueAt != dueAt || plan.frequency != frequency {
                plan.startsAt = dueAt
                plan.nextDueAt = dueAt
            }
        } else {
            saved = PlannedPayment(name: "", amountMinorUnits: amount, profile: currency, dueAt: dueAt)
            modelContext.insert(saved)
        }
        saved.name = name.trimmed
        saved.kind = kind
        saved.amountMinorUnits = amount
        saved.currencyCode = currency.code
        saved.currencyFractionDigits = currency.fractionDigits
        saved.categoryRawValue = category
        saved.accountID = accountID
        saved.frequency = frequency
        saved.reminderLeadDays = reminderLeadDays
        saved.note = note.trimmed
        commit()
    }

    private func delete() {
        guard let plan else { return }
        modelContext.delete(plan)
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
