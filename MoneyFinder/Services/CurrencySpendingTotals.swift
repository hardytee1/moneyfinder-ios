import Foundation

struct CurrencySpendingTotal {
    let profile: CurrencyProfile
    let minorUnits: Int64
}

enum CurrencySpendingTotals {
    static func summarize(_ expenses: [Expense]) -> [CurrencySpendingTotal] {
        combine(expenses.map { ($0.profile, $0.amountMinorUnits) })
    }

    /// Sum only compatible minor units. No implicit currency conversion or scale change.
    static func combine(_ amounts: [(profile: CurrencyProfile, minorUnits: Int64)]) -> [CurrencySpendingTotal] {
        Dictionary(grouping: amounts, by: \.profile)
            .map { .init(profile: $0.key, minorUnits: CurrencyAmount.saturatedSum($0.value.map(\.minorUnits))) }
            .sorted { ($0.profile.code, $0.profile.fractionDigits) < ($1.profile.code, $1.profile.fractionDigits) }
    }

    /// One line per currency, or zero in `fallback` when there is nothing to add up.
    static func text(_ totals: [CurrencySpendingTotal], fallback: CurrencyProfile) -> String {
        guard !totals.isEmpty else { return CurrencyAmount.formatted(minorUnits: 0, profile: fallback) }
        return totals.map { CurrencyAmount.formatted(minorUnits: $0.minorUnits, profile: $0.profile) }
            .joined(separator: "\n")
    }
}
