import SwiftUI

struct CategoryInfo: Identifiable, Hashable {
    let id: String
    let title: String
    let symbolName: String
    let color: LedgerColor
}

/// Separate from `ExpenseCategory`, which is also the list of answers the capture models may give.
enum IncomeCategory: String, CaseIterable, Identifiable {
    case salary = "income.salary"
    case business = "income.business"
    case gift = "income.gift"
    case refund = "income.refund"
    case interest = "income.interest"
    case other = "income.other"

    var id: String { rawValue }

    var info: CategoryInfo {
        switch self {
        case .salary: .init(id: rawValue, title: "Salary", symbolName: "briefcase", color: .green)
        case .business: .init(id: rawValue, title: "Business", symbolName: "storefront", color: .teal)
        case .gift: .init(id: rawValue, title: "Gifts received", symbolName: "gift", color: .pink)
        case .refund: .init(id: rawValue, title: "Refunds", symbolName: "arrow.uturn.backward", color: .orange)
        case .interest: .init(id: rawValue, title: "Interest & dividends", symbolName: "percent", color: .indigo)
        case .other: .init(id: rawValue, title: "Other income", symbolName: "plus.circle", color: .gray)
        }
    }
}

extension ExpenseCategory {
    var info: CategoryInfo {
        let (symbolName, color): (String, LedgerColor) = switch self {
        case .uncategorized: ("questionmark.circle", .gray)
        case .food: ("fork.knife", .orange)
        case .groceries: ("cart", .green)
        case .transport: ("car", .blue)
        case .shopping: ("bag", .pink)
        case .bills: ("doc.text", .indigo)
        case .entertainment: ("film", .purple)
        case .health: ("cross.case", .red)
        case .other: ("ellipsis.circle", .brown)
        }
        return .init(id: rawValue, title: title, symbolName: symbolName, color: color)
    }
}

/// Resolves stored category values, including custom, removed and historical ones.
struct CategoryCatalog: Equatable {
    private let custom: [CategoryInfo]
    private let removed: Set<String>

    init(_ categories: [CustomCategory] = []) {
        custom = categories
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map { .init(id: $0.rawValue, title: $0.name, symbolName: $0.symbolName, color: $0.color) }
        removed = Set(categories.filter(\.isArchived).map(\.rawValue))
    }

    func info(for rawValue: String) -> CategoryInfo {
        if let category = ExpenseCategory(rawValue: rawValue) { return category.info }
        if let category = IncomeCategory(rawValue: rawValue) { return category.info }
        if let category = custom.first(where: { $0.id == rawValue }) { return category }
        let isMissingCustom = rawValue.hasPrefix(CustomCategory.prefix)
        return .init(id: rawValue, title: isMissingCustom ? "Removed category" : rawValue,
                     symbolName: "tag", color: .gray)
    }

    /// Pass the stored value as `current` so an entry's historical or removed category stays selectable.
    func choices(for kind: TransactionKind, current: String? = nil) -> [CategoryInfo] {
        let builtIn = kind == .income
            ? [ExpenseCategory.uncategorized.info] + IncomeCategory.allCases.map(\.info)
            : ExpenseCategory.allCases.map(\.info)
        var choices = builtIn + custom.filter { !removed.contains($0.id) }
        if let current, !choices.contains(where: { $0.id == current }) { choices.append(info(for: current)) }
        return choices
    }
}

/// Names and icons for the IDs stored on transactions. `RootView` keeps it current.
struct LedgerDirectory: Equatable {
    struct AccountInfo: Equatable {
        let name: String
        let symbolName: String
        let color: LedgerColor
    }

    var categories = CategoryCatalog()
    var accounts: [UUID: AccountInfo] = [:]

    init() {}

    init(categories: [CustomCategory], accounts: [Account]) {
        self.categories = CategoryCatalog(categories)
        self.accounts = Dictionary(
            accounts.map { ($0.id, AccountInfo(name: $0.name, symbolName: $0.type.symbolName, color: $0.color)) },
            uniquingKeysWith: { first, _ in first })
    }

    func accountName(_ id: UUID?) -> String? { id.flatMap { accounts[$0]?.name } }

    /// What a transaction is called in lists. Transfers have no category.
    func title(for entry: Expense) -> String {
        entry.kind == .transfer ? entry.kind.title : categories.info(for: entry.categoryRawValue).title
    }
}

private struct LedgerDirectoryKey: EnvironmentKey {
    static let defaultValue = LedgerDirectory()
}

extension EnvironmentValues {
    var ledgerDirectory: LedgerDirectory {
        get { self[LedgerDirectoryKey.self] }
        set { self[LedgerDirectoryKey.self] = newValue }
    }
}
