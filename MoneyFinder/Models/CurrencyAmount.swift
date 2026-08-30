import Foundation

struct CurrencyProfile: Equatable {
    let code: String
    let fractionDigits: Int

    static func inferred(from locale: Locale) -> CurrencyProfile {
        let code = locale.currency?.identifier ?? "USD"
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .currency
        formatter.currencyCode = code
        let fractionDigits = min(max(formatter.maximumFractionDigits, 0), 4)
        return CurrencyProfile(code: code, fractionDigits: fractionDigits)
    }
}

enum AppCurrency {
    private static let codeKey = "appCurrencyCode"
    private static let fractionDigitsKey = "appCurrencyFractionDigits"

    static func current(
        defaults: UserDefaults = .standard,
        locale: Locale = .autoupdatingCurrent
    ) -> CurrencyProfile {
        if let savedCode = defaults.string(forKey: codeKey), !savedCode.isEmpty {
            return CurrencyProfile(
                code: savedCode,
                fractionDigits: defaults.integer(forKey: fractionDigitsKey)
            )
        }

        let profile = CurrencyProfile.inferred(from: locale)
        defaults.set(profile.code, forKey: codeKey)
        defaults.set(profile.fractionDigits, forKey: fractionDigitsKey)
        return profile
    }
}

enum CurrencyInputError: LocalizedError, Equatable {
    case empty
    case invalid
    case nonPositive
    case tooManyFractionDigits(Int)
    case tooLarge

    var errorDescription: String? {
        switch self {
        case .empty:
            "Enter an amount."
        case .invalid:
            "Enter a valid amount."
        case .nonPositive:
            "Amount must be greater than zero."
        case .tooManyFractionDigits(let maximum):
            maximum == 0
                ? "Use a whole number for this currency."
                : "Use at most \(maximum) decimal places."
        case .tooLarge:
            "That amount is too large."
        }
    }
}

enum CurrencyAmount {
    static func saturatedSum<S: Sequence>(_ values: S) -> Int64 where S.Element == Int64 {
        values.reduce(Int64(0), saturatedAdd)
    }

    static func saturatedAdd(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        let (sum, overflowed) = lhs.addingReportingOverflow(rhs)
        guard overflowed else { return sum }
        return rhs >= 0 ? .max : .min
    }

    static func parseMinorUnits(
        _ text: String,
        profile: CurrencyProfile,
        locale: Locale = .autoupdatingCurrent
    ) throws -> Int64 {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CurrencyInputError.empty }

        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.generatesDecimalNumbers = true

        guard let number = formatter.number(from: trimmed) else {
            throw CurrencyInputError.invalid
        }

        let decimal = (number as? NSDecimalNumber)?.decimalValue ?? Decimal(number.doubleValue)
        guard decimal > 0 else { throw CurrencyInputError.nonPositive }

        let scaled = decimal * powerOfTen(profile.fractionDigits)
        var valueToRound = scaled
        var rounded = Decimal()
        NSDecimalRound(&rounded, &valueToRound, 0, .plain)

        guard rounded == scaled else {
            throw CurrencyInputError.tooManyFractionDigits(profile.fractionDigits)
        }
        guard rounded <= Decimal(Int64.max) else { throw CurrencyInputError.tooLarge }

        return NSDecimalNumber(decimal: rounded).int64Value
    }

    static func formatted(
        minorUnits: Int64,
        profile: CurrencyProfile,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let majorUnits = Decimal(minorUnits) / powerOfTen(profile.fractionDigits)

        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .currency
        formatter.currencyCode = profile.code
        formatter.minimumFractionDigits = profile.fractionDigits
        formatter.maximumFractionDigits = profile.fractionDigits
        return formatter.string(from: NSDecimalNumber(decimal: majorUnits))
            ?? "\(profile.code) \(majorUnits)"
    }

    static func editableString(
        minorUnits: Int64,
        profile: CurrencyProfile,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let majorUnits = Decimal(minorUnits) / powerOfTen(profile.fractionDigits)
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = profile.fractionDigits
        return formatter.string(from: NSDecimalNumber(decimal: majorUnits))
            ?? "\(majorUnits)"
    }

    private static func powerOfTen(_ exponent: Int) -> Decimal {
        guard exponent > 0 else { return 1 }
        return (0..<exponent).reduce(Decimal(1)) { value, _ in value * 10 }
    }
}
