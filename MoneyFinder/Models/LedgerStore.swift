import SwiftData

/// Every model in the SwiftData store. A model missing here can't be fetched.
enum LedgerStore {
    static let models: [any PersistentModel.Type] = [
        Expense.self, ExpenseAttachment.self, Account.self,
        PlannedPayment.self, Budget.self, CustomCategory.self,
    ]

    static func makeContainer(_ configuration: ModelConfiguration = ModelConfiguration()) throws -> ModelContainer {
        try ModelContainer(for: Schema(models), configurations: configuration)
    }
}
