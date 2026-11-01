import Foundation

enum ExpenseCategory: String, CaseIterable, Identifiable {
    case uncategorized, food, groceries, transport, shopping, bills, entertainment, health, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .uncategorized: "Uncategorized"
        case .food: "Food & drinks"
        case .groceries: "Groceries"
        case .transport: "Transport"
        case .shopping: "Shopping"
        case .bills: "Bills"
        case .entertainment: "Entertainment"
        case .health: "Health"
        case .other: "Other"
        }
    }
}
