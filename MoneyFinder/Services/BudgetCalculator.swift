import Foundation

struct BudgetProgress {
    let interval: DateInterval
    let spentMinorUnits: Int64
    let limitMinorUnits: Int64

    var remainingMinorUnits: Int64 { limitMinorUnits - spentMinorUnits }
    var isOver: Bool { spentMinorUnits > limitMinorUnits }
    var fraction: Double {
        limitMinorUnits > 0 ? Double(spentMinorUnits) / Double(limitMinorUnits) : 0
    }
}

enum BudgetCalculator {
    /// `today` is a canonical day.
    static func progress(
        of budget: Budget, transactions: [Expense], today: Date,
        calendar: Calendar = .autoupdatingCurrent
    ) -> BudgetProgress {
        let interval = PeriodSpendingCalculator.interval(
            for: budget.period, containing: today, calendar: SpendingDate.periodCalendar(basedOn: calendar))
        let categories = budget.categories
        let profile = budget.profile
        let spent = transactions.lazy.filter {
            $0.kind == .payment && $0.profile == profile
                && $0.occurredAt >= interval.start && $0.occurredAt < interval.end
                && (categories.isEmpty || categories.contains($0.categoryRawValue))
        }
        return .init(
            interval: interval,
            spentMinorUnits: CurrencyAmount.saturatedSum(spent.map(\.amountMinorUnits)),
            limitMinorUnits: budget.amountMinorUnits)
    }
}
