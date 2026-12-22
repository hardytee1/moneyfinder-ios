import Foundation
import SwiftData

/// A spending limit per week, month or year. Only payments count; income and transfers don't.
@Model
final class Budget {
    @Attribute(.unique) var id: UUID
    var name: String
    var amountMinorUnits: Int64
    var currencyCode: String
    var currencyFractionDigits: Int
    var periodRawValue: String
    /// Comma-separated category values. Empty means all spending.
    var categoryList: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        amountMinorUnits: Int64,
        profile: CurrencyProfile,
        period: InsightPeriod = .month,
        categories: Set<String> = [],
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.amountMinorUnits = amountMinorUnits
        self.currencyCode = profile.code
        self.currencyFractionDigits = profile.fractionDigits
        self.periodRawValue = period.rawValue
        self.categoryList = categories.sorted().joined(separator: ",")
        self.createdAt = createdAt
    }

    var period: InsightPeriod {
        get { InsightPeriod(rawValue: periodRawValue) ?? .month }
        set { periodRawValue = newValue.rawValue }
    }

    var categories: Set<String> {
        get { Set(categoryList.split(separator: ",").map(String.init)) }
        set { categoryList = newValue.sorted().joined(separator: ",") }
    }

    var profile: CurrencyProfile {
        CurrencyProfile(code: currencyCode, fractionDigits: currencyFractionDigits)
    }
}
