import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The whole ledger as one JSON file. Screenshots awaiting review and AI service keys aren't included.
struct LedgerBackup: Codable, Equatable {
    static let formatName = "moneyfinder-backup"
    static let currentVersion = 1

    struct Transaction: Codable, Equatable {
        var id: UUID
        var kind: TransactionKind
        var amountMinorUnits: Int64
        var currencyCode: String
        var currencyFractionDigits: Int
        var category: String
        var occurredAt: Date
        var minuteOfDay: Int?
        var note: String
        var accountID: UUID?
        var destinationAccountID: UUID?
        var destinationAmountMinorUnits: Int64?
        var importFingerprint: String
        var createdAt: Date
        var image: Data?
    }

    struct AccountRecord: Codable, Equatable {
        var id: UUID
        var name: String
        var type: String
        var color: String
        var currencyCode: String
        var currencyFractionDigits: Int
        var openingBalanceMinorUnits: Int64
        var sortOrder: Int
        var isArchived: Bool
        var createdAt: Date
    }

    struct Plan: Codable, Equatable {
        var id: UUID
        var name: String
        var kind: TransactionKind
        var amountMinorUnits: Int64
        var currencyCode: String
        var currencyFractionDigits: Int
        var category: String
        var accountID: UUID?
        var note: String
        var startsAt: Date
        var nextDueAt: Date
        var frequency: PlanFrequency
        var reminderLeadDays: Int
        var createdAt: Date
    }

    struct BudgetRecord: Codable, Equatable {
        var id: UUID
        var name: String
        var amountMinorUnits: Int64
        var currencyCode: String
        var currencyFractionDigits: Int
        var period: String
        var categories: [String]
        var createdAt: Date
    }

    struct CategoryRecord: Codable, Equatable {
        var id: UUID
        var name: String
        var symbolName: String
        var color: String
        var isArchived: Bool
        var createdAt: Date
    }

    var format = formatName
    var version = currentVersion
    var createdAt: Date
    var appCurrencyCode: String
    var appCurrencyFractionDigits: Int
    var transactions: [Transaction]
    var accounts: [AccountRecord]
    var plannedPayments: [Plan]
    var budgets: [BudgetRecord]
    var categories: [CategoryRecord]

    var summary: String {
        func count(_ value: Int, _ one: String, _ many: String) -> String { "\(value) \(value == 1 ? one : many)" }
        return [
            count(transactions.count, "transaction", "transactions"),
            count(accounts.count, "account", "accounts"),
            count(plannedPayments.count, "planned payment", "planned payments"),
            count(budgets.count, "budget", "budgets"),
        ].joined(separator: ", ")
    }
}

// MARK: - File

extension LedgerBackup {
    enum BackupError: LocalizedError, Equatable {
        case unreadable, newerVersion
        var errorDescription: String? {
            switch self {
            case .unreadable: "This file isn’t a MoneyFinder backup, or it’s damaged. Nothing was changed."
            case .newerVersion: "This backup was made by a newer version of MoneyFinder. Update the app, then try again."
            }
        }
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    /// Reads and checks a file completely, before anything in the ledger changes.
    static func decoded(from data: Data) throws -> LedgerBackup {
        struct Header: Decodable { let format: String; let version: Int }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let header = try? decoder.decode(Header.self, from: data), header.format == formatName else {
            throw BackupError.unreadable
        }
        guard header.version <= currentVersion else { throw BackupError.newerVersion }
        guard var backup = try? decoder.decode(LedgerBackup.self, from: data), backup.isValid else {
            throw BackupError.unreadable
        }
        backup.removeBrokenAccountLinks()
        return backup
    }

    private var isValid: Bool {
        func unique(_ ids: [UUID]) -> Bool { Set(ids).count == ids.count }
        func currency(_ code: String, _ digits: Int) -> Bool { code.count == 3 && (0...4).contains(digits) }
        return unique(transactions.map(\.id)) && unique(accounts.map(\.id)) && unique(plannedPayments.map(\.id))
            && unique(budgets.map(\.id)) && unique(categories.map(\.id))
            && currency(appCurrencyCode, appCurrencyFractionDigits)
            && transactions.allSatisfy {
                $0.amountMinorUnits > 0 && currency($0.currencyCode, $0.currencyFractionDigits)
                    && ($0.destinationAmountMinorUnits ?? 1) > 0 && (0..<1440).contains($0.minuteOfDay ?? 0)
                    && SpendingDate.isCanonical($0.occurredAt)
            }
            && accounts.allSatisfy { currency($0.currencyCode, $0.currencyFractionDigits) }
            && plannedPayments.allSatisfy {
                $0.amountMinorUnits > 0 && currency($0.currencyCode, $0.currencyFractionDigits)
                    && SpendingDate.isCanonical($0.startsAt) && SpendingDate.isCanonical($0.nextDueAt)
            }
            && budgets.allSatisfy {
                $0.amountMinorUnits > 0 && currency($0.currencyCode, $0.currencyFractionDigits)
            }
    }

    private mutating func removeBrokenAccountLinks() {
        let profiles = Dictionary(uniqueKeysWithValues: accounts.map {
            ($0.id, CurrencyProfile(code: $0.currencyCode, fractionDigits: $0.currencyFractionDigits))
        })
        for index in transactions.indices {
            let entry = transactions[index]
            let profile = CurrencyProfile(code: entry.currencyCode, fractionDigits: entry.currencyFractionDigits)
            if let id = entry.accountID, profiles[id] != profile { transactions[index].accountID = nil }
            if let id = entry.destinationAccountID, profiles[id] == nil { transactions[index].destinationAccountID = nil }
        }
        for index in plannedPayments.indices {
            let plan = plannedPayments[index]
            let profile = CurrencyProfile(code: plan.currencyCode, fractionDigits: plan.currencyFractionDigits)
            if let id = plan.accountID, profiles[id] != profile { plannedPayments[index].accountID = nil }
        }
    }
}

// MARK: - Ledger

extension LedgerBackup {
    @MainActor
    init(of context: ModelContext, now: Date = .now, currency: CurrencyProfile = AppCurrency.current()) throws {
        createdAt = now
        appCurrencyCode = currency.code
        appCurrencyFractionDigits = currency.fractionDigits
        transactions = try context.fetch(FetchDescriptor<Expense>()).sorted(by: Expense.isNewer).map {
            .init(id: $0.id, kind: $0.kind, amountMinorUnits: $0.amountMinorUnits, currencyCode: $0.currencyCode,
                  currencyFractionDigits: $0.currencyFractionDigits, category: $0.categoryRawValue,
                  occurredAt: $0.occurredAt, minuteOfDay: $0.minuteOfDay, note: $0.note, accountID: $0.accountID,
                  destinationAccountID: $0.destinationAccountID,
                  destinationAmountMinorUnits: $0.destinationAmountMinorUnits,
                  importFingerprint: $0.importFingerprint, createdAt: $0.createdAt, image: $0.attachment?.imageData)
        }
        accounts = try context.fetch(FetchDescriptor<Account>(sortBy: [.init(\.sortOrder)])).map {
            .init(id: $0.id, name: $0.name, type: $0.typeRawValue, color: $0.colorRawValue,
                  currencyCode: $0.currencyCode, currencyFractionDigits: $0.currencyFractionDigits,
                  openingBalanceMinorUnits: $0.openingBalanceMinorUnits, sortOrder: $0.sortOrder,
                  isArchived: $0.isArchived, createdAt: $0.createdAt)
        }
        plannedPayments = try context.fetch(FetchDescriptor<PlannedPayment>(sortBy: [.init(\.nextDueAt)])).map {
            .init(id: $0.id, name: $0.name, kind: $0.kind, amountMinorUnits: $0.amountMinorUnits,
                  currencyCode: $0.currencyCode, currencyFractionDigits: $0.currencyFractionDigits,
                  category: $0.categoryRawValue, accountID: $0.accountID, note: $0.note, startsAt: $0.startsAt,
                  nextDueAt: $0.nextDueAt, frequency: $0.frequency, reminderLeadDays: $0.reminderLeadDays,
                  createdAt: $0.createdAt)
        }
        budgets = try context.fetch(FetchDescriptor<Budget>(sortBy: [.init(\.createdAt)])).map {
            .init(id: $0.id, name: $0.name, amountMinorUnits: $0.amountMinorUnits, currencyCode: $0.currencyCode,
                  currencyFractionDigits: $0.currencyFractionDigits, period: $0.periodRawValue,
                  categories: $0.categories.sorted(), createdAt: $0.createdAt)
        }
        categories = try context.fetch(FetchDescriptor<CustomCategory>(sortBy: [.init(\.createdAt)])).map {
            .init(id: $0.id, name: $0.name, symbolName: $0.symbolName, color: $0.colorRawValue,
                  isArchived: $0.isArchived, createdAt: $0.createdAt)
        }
    }

    /// Replaces the ledger with this backup in one save; on failure nothing changes.
    /// Records with the same ID are updated in place, because deleting and inserting one ID in a single save conflicts.
    @MainActor
    func restore(in context: ModelContext, defaults: UserDefaults = .standard) throws {
        do {
            try replace(accounts, in: context, id: \.id, modelID: \Account.id) {
                Account(id: $0.id, name: $0.name, profile: .init(code: $0.currencyCode, fractionDigits: $0.currencyFractionDigits))
            } update: { model, record in
                model.name = record.name
                model.typeRawValue = record.type
                model.colorRawValue = record.color
                model.currencyCode = record.currencyCode
                model.currencyFractionDigits = record.currencyFractionDigits
                model.openingBalanceMinorUnits = record.openingBalanceMinorUnits
                model.sortOrder = record.sortOrder
                model.isArchived = record.isArchived
                model.createdAt = record.createdAt
            }
            try replace(categories, in: context, id: \.id, modelID: \CustomCategory.id) {
                CustomCategory(id: $0.id, name: $0.name)
            } update: { model, record in
                model.name = record.name
                model.symbolName = record.symbolName
                model.colorRawValue = record.color
                model.isArchived = record.isArchived
                model.createdAt = record.createdAt
            }
            try replace(budgets, in: context, id: \.id, modelID: \Budget.id) {
                Budget(id: $0.id, name: $0.name, amountMinorUnits: $0.amountMinorUnits,
                       profile: .init(code: $0.currencyCode, fractionDigits: $0.currencyFractionDigits))
            } update: { model, record in
                model.name = record.name
                model.amountMinorUnits = record.amountMinorUnits
                model.currencyCode = record.currencyCode
                model.currencyFractionDigits = record.currencyFractionDigits
                model.periodRawValue = record.period
                model.categories = Set(record.categories)
                model.createdAt = record.createdAt
            }
            try replace(plannedPayments, in: context, id: \.id, modelID: \PlannedPayment.id) {
                PlannedPayment(id: $0.id, name: $0.name, amountMinorUnits: $0.amountMinorUnits,
                               profile: .init(code: $0.currencyCode, fractionDigits: $0.currencyFractionDigits),
                               dueAt: $0.nextDueAt)
            } update: { model, record in
                model.name = record.name
                model.kind = record.kind
                model.amountMinorUnits = record.amountMinorUnits
                model.currencyCode = record.currencyCode
                model.currencyFractionDigits = record.currencyFractionDigits
                model.categoryRawValue = record.category
                model.accountID = record.accountID
                model.note = record.note
                model.startsAt = record.startsAt
                model.nextDueAt = record.nextDueAt
                model.frequency = record.frequency
                model.reminderLeadDays = record.reminderLeadDays
                model.createdAt = record.createdAt
            }
            try replace(transactions, in: context, id: \.id, modelID: \Expense.id) {
                Expense(id: $0.id, amountMinorUnits: $0.amountMinorUnits, currencyCode: $0.currencyCode,
                        currencyFractionDigits: $0.currencyFractionDigits)
            } update: { model, record in
                model.kind = record.kind
                model.amountMinorUnits = record.amountMinorUnits
                model.currencyCode = record.currencyCode
                model.currencyFractionDigits = record.currencyFractionDigits
                model.categoryRawValue = record.category
                model.occurredAt = record.occurredAt
                model.minuteOfDay = record.minuteOfDay
                model.note = record.note
                model.accountID = record.accountID
                model.destinationAccountID = record.destinationAccountID
                model.destinationAmountMinorUnits = record.destinationAmountMinorUnits
                model.importFingerprint = record.importFingerprint
                model.createdAt = record.createdAt
                model.setAttachment(record.image)
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        AppCurrency.set(.init(code: appCurrencyCode, fractionDigits: appCurrencyFractionDigits), defaults: defaults)
    }

    @MainActor
    private func replace<Record, Model: PersistentModel>(
        _ records: [Record], in context: ModelContext, id: KeyPath<Record, UUID>, modelID: KeyPath<Model, UUID>,
        create: (Record) -> Model, update: (Model, Record) -> Void
    ) throws {
        var existing = Dictionary(
            try context.fetch(FetchDescriptor<Model>()).map { ($0[keyPath: modelID], $0) },
            uniquingKeysWith: { first, _ in first })
        for record in records {
            if let model = existing.removeValue(forKey: record[keyPath: id]) {
                update(model, record)
            } else {
                let model = create(record)
                context.insert(model)
                update(model, record)
            }
        }
        existing.values.forEach(context.delete)
    }
}

extension Expense {
    /// Replaces or removes the attached image. The caller saves the context.
    func setAttachment(_ data: Data?) {
        if let attachment {
            guard attachment.imageData != data else { return }
            if let data {
                attachment.imageData = data
            } else {
                self.attachment = nil
                attachment.modelContext?.delete(attachment)
            }
        } else if let data {
            attachment = ExpenseAttachment(imageData: data)
        }
    }
}

struct BackupFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { .init(regularFileWithContents: data) }
}
