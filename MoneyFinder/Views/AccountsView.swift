import SwiftData
import SwiftUI

struct AccountsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var accounts: [Account]
    @Query private var expenses: [Expense]
    @State private var editing: Account?
    @State private var showsNew = false
    @State private var saveFailed = false

    var body: some View {
        let active = AccountLedger.active(accounts)
        let archived = accounts.filter(\.isArchived).sorted { $0.name < $1.name }
        let balances = AccountLedger.balances(of: accounts, transactions: expenses)
        List {
            Section {
                ForEach(active) { account in
                    Button { editing = account } label: {
                        AccountRow(account: account, balance: balances[account.id] ?? 0)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Edits this account")
                }
                .onMove { source, destination in
                    var order = active
                    order.move(fromOffsets: source, toOffset: destination)
                    for (index, account) in order.enumerated() { account.sortOrder = index }
                    save()
                }
                Button { showsNew = true } label: { Label("Add Account", systemImage: "plus.circle") }
                    .accessibilityIdentifier("addAccountInSettings")
            } footer: {
                Text("New transactions and captures go to the first account in their currency. Use Edit to change the order.")
            }
            if !archived.isEmpty {
                Section {
                    ForEach(archived) { account in
                        HStack {
                            Text(account.name)
                            Spacer()
                            Button("Restore") {
                                account.isArchived = false
                                save()
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                } header: {
                    Text("Archived")
                } footer: {
                    Text("Archived accounts keep their transactions and aren’t part of your total balance.")
                }
            }
        }
        .navigationTitle("Accounts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if active.count > 1 { EditButton() } }
        .sheet(isPresented: $showsNew) { AccountEditorView() }
        .sheet(item: $editing) { AccountEditorView(account: $0) }
        .alert("Couldn’t Save Accounts", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Nothing was changed. Please try again.")
        }
    }

    private func save() {
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            saveFailed = true
        }
    }
}

struct AccountEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var accounts: [Account]
    @Query private var expenses: [Expense]
    @Query private var plans: [PlannedPayment]
    @State private var name: String
    @State private var type: AccountType
    @State private var color: LedgerColor
    @State private var currencyCode: String
    @State private var balanceText = ""
    @State private var isNegative = false
    @State private var didPrepare = false
    @State private var balanceIsFocused = false
    @State private var confirmsRemoval = false
    @State private var saveFailed = false

    private let account: Account?

    init(account: Account? = nil) {
        self.account = account
        _name = State(initialValue: account?.name ?? "")
        _type = State(initialValue: account?.type ?? .bank)
        _color = State(initialValue: account?.color ?? .blue)
        _currencyCode = State(initialValue: account?.currencyCode ?? AppCurrency.current().code)
    }

    private var profile: CurrencyProfile {
        if let account, account.currencyCode == currencyCode { return account.profile }
        return .standard(currencyCode)
    }

    private var currentBalance: Int64 {
        guard let account else { return 0 }
        return AccountLedger.balances(of: [account], transactions: expenses)[account.id] ?? 0
    }

    private var isUsed: Bool { account.map { AccountLedger.isUsed($0.id, transactions: expenses) } ?? false }

    /// An empty field means zero.
    private var parsedBalance: Int64? {
        if balanceText.trimmed.isEmpty { return 0 }
        guard let value = try? CurrencyAmount.parseMinorUnits(balanceText, profile: profile, allowsZero: true)
        else { return nil }
        return isNegative ? -value : value
    }

    private var currencyChoices: [String] {
        var seen = Set<String>()
        return ([currencyCode, AppCurrency.current().code] + ImportValidation.codes + Locale.commonISOCurrencyCodes)
            .filter { seen.insert($0).inserted }
    }

    private var canSave: Bool { !name.trimmed.isEmpty && parsedBalance != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, such as BCA or Wallet", text: $name)
                        .accessibilityIdentifier("accountName")
                    Picker("Type", selection: $type) {
                        ForEach(AccountType.allCases) { Label($0.title, systemImage: $0.symbolName).tag($0) }
                    }
                    .accessibilityValue(type.title)
                    .accessibilityIdentifier("accountType")
                    ColorChoicePicker(selection: $color)
                }
                Section {
                    if isUsed {
                        LabeledContent("Currency", value: currencyCode)
                    } else {
                        Picker("Currency", selection: $currencyCode) {
                            ForEach(currencyChoices, id: \.self) { code in
                                Text([code, Locale.autoupdatingCurrent.localizedString(forCurrencyCode: code)]
                                    .compactMap { $0 }.joined(separator: " · ")).tag(code)
                            }
                        }
                        .pickerStyle(.navigationLink)
                        .accessibilityIdentifier("accountCurrency")
                    }
                    HStack {
                        Text("Current balance")
                        CurrencyAmountField(
                            text: $balanceText, isFocused: $balanceIsFocused, currency: profile, alignment: .right,
                            accessibilityName: "Current balance in \(currencyCode)", identifier: "accountBalance",
                            canSave: canSave, onSave: save)
                    }
                    Toggle("I owe this amount", isOn: $isNegative)
                        .accessibilityIdentifier("accountIsNegative")
                } footer: {
                    if parsedBalance == nil {
                        Text("Enter a valid amount.").foregroundStyle(.red)
                    } else if account == nil {
                        Text("How much is in this account now. Transactions you add to it change the balance from here.")
                    } else {
                        Text("Changing the balance here corrects the starting balance. Your transactions stay as they are.")
                    }
                }
                if account != nil {
                    Section {
                        Button(isUsed ? "Archive Account" : "Delete Account", role: .destructive) { confirmsRemoval = true }
                            .accessibilityIdentifier("removeAccount")
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(account == nil ? "New Account" : "Edit Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(!canSave).accessibilityIdentifier("saveAccount")
                }
            }
            .onAppear {
                guard !didPrepare else { return }
                didPrepare = true
                guard account != nil, currentBalance != 0 else { return }
                isNegative = currentBalance < 0
                balanceText = CurrencyAmount.formattedInput(
                    CurrencyAmount.editableString(minorUnits: abs(currentBalance), profile: profile))
            }
            .confirmationDialog(
                isUsed ? "Archive this account?" : "Delete this account?",
                isPresented: $confirmsRemoval, titleVisibility: .visible
            ) {
                Button(isUsed ? "Archive Account" : "Delete Account", role: .destructive, action: remove)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(isUsed
                    ? "Its transactions stay in your history. The account leaves your total balance, and you can restore it later."
                    : "It has no transactions.")
            }
            .alert("Couldn’t Save Account", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Nothing was changed. Please try again.")
            }
        }
        .interactiveDismissDisabled(account == nil && !(name.isEmpty && balanceText.isEmpty))
        .holdsIncomingCaptures()
    }

    private func save() {
        guard canSave, let balance = parsedBalance else { return }
        if let account {
            let correction = balance - currentBalance
            account.openingBalanceMinorUnits = CurrencyAmount.saturatedAdd(account.openingBalanceMinorUnits, correction)
            account.name = name.trimmed
            account.type = type
            account.color = color
            account.currencyCode = profile.code
            account.currencyFractionDigits = profile.fractionDigits
            // A plan keeps its own currency, so it can't stay with an account that changed to another one.
            for plan in plans where plan.accountID == account.id && plan.profile != account.profile {
                plan.accountID = nil
            }
        } else {
            modelContext.insert(Account(
                name: name.trimmed, type: type, color: color, profile: profile, openingBalanceMinorUnits: balance,
                sortOrder: (accounts.map(\.sortOrder).max() ?? -1) + 1))
        }
        commit()
    }

    private func remove() {
        guard let account else { return }
        if isUsed {
            account.isArchived = true
        } else {
            for plan in plans where plan.accountID == account.id { plan.accountID = nil }
            modelContext.delete(account)
        }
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

struct ColorChoicePicker: View {
    @Binding var selection: LedgerColor

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(LedgerColor.allCases) { choice in
                    Button { selection = choice } label: {
                        Circle()
                            .fill(choice.color)
                            .frame(width: 28, height: 28)
                            .overlay {
                                if choice == selection {
                                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                                }
                            }
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(choice.title)
                    .accessibilityAddTraits(choice == selection ? .isSelected : [])
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Color")
    }
}
