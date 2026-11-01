import Foundation

struct CurrencySpendingTotal {
    let profile: CurrencyProfile
    let minorUnits: Int64
}

enum CurrencySpendingTotals {
    /// Sum only compatible minor units. No implicit currency conversion or scale change.
    static func summarize(_ expenses: [Expense]) -> [CurrencySpendingTotal] {
        let groups = Dictionary(grouping: expenses) { "\($0.currencyCode)|\($0.currencyFractionDigits)" }
        return groups.keys.sorted().compactMap { key in
            guard let entries = groups[key], let first = entries.first else { return nil }
            return CurrencySpendingTotal(
                profile: .init(code: first.currencyCode, fractionDigits: first.currencyFractionDigits),
                minorUnits: CurrencyAmount.saturatedSum(entries.map(\.amountMinorUnits)))
        }
    }
}
