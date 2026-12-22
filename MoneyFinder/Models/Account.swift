import Foundation
import SwiftData
import SwiftUI

enum AccountType: String, Codable, CaseIterable, Identifiable {
    case bank, cash, eWallet, card, savings, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bank: "Bank account"
        case .cash: "Cash"
        case .eWallet: "E-wallet"
        case .card: "Credit card"
        case .savings: "Savings"
        case .other: "Other"
        }
    }

    var symbolName: String {
        switch self {
        case .bank: "building.columns"
        case .cash: "banknote"
        case .eWallet: "iphone"
        case .card: "creditcard"
        case .savings: "lock.shield"
        case .other: "tray"
        }
    }
}

/// Named colors, so stored accounts and categories adapt to light and dark.
enum LedgerColor: String, Codable, CaseIterable, Identifiable {
    case blue, teal, green, yellow, orange, red, pink, purple, indigo, brown, gray

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var color: Color {
        switch self {
        case .blue: .blue
        case .teal: .teal
        case .green: .green
        case .yellow: .yellow
        case .orange: .orange
        case .red: .red
        case .pink: .pink
        case .purple: .purple
        case .indigo: .indigo
        case .brown: .brown
        case .gray: .gray
        }
    }
}

/// Somewhere money is kept. The balance is always computed: opening balance plus its transactions.
@Model
final class Account {
    @Attribute(.unique) var id: UUID
    var name: String
    var typeRawValue: String
    var colorRawValue: String
    var currencyCode: String
    var currencyFractionDigits: Int
    /// May be negative, for example money owed on a credit card.
    var openingBalanceMinorUnits: Int64
    /// The first active account in a currency receives new entries and captures in that currency.
    var sortOrder: Int
    var isArchived: Bool
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        type: AccountType = .bank,
        color: LedgerColor = .blue,
        profile: CurrencyProfile,
        openingBalanceMinorUnits: Int64 = 0,
        sortOrder: Int = 0,
        isArchived: Bool = false,
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.typeRawValue = type.rawValue
        self.colorRawValue = color.rawValue
        self.currencyCode = profile.code
        self.currencyFractionDigits = profile.fractionDigits
        self.openingBalanceMinorUnits = openingBalanceMinorUnits
        self.sortOrder = sortOrder
        self.isArchived = isArchived
        self.createdAt = createdAt
    }

    var type: AccountType {
        get { AccountType(rawValue: typeRawValue) ?? .other }
        set { typeRawValue = newValue.rawValue }
    }

    var color: LedgerColor {
        get { LedgerColor(rawValue: colorRawValue) ?? .gray }
        set { colorRawValue = newValue.rawValue }
    }

    var profile: CurrencyProfile {
        CurrencyProfile(code: currencyCode, fractionDigits: currencyFractionDigits)
    }
}
