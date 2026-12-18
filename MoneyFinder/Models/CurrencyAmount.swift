import Foundation

struct CurrencyProfile: Hashable {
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

    /// Captures, accounts and budgets must agree on a currency's scale, or their amounts can't be added up.
    static func standard(_ code: String) -> CurrencyProfile {
        if let supported = ImportValidation.profile(code) { return supported }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .currency
        formatter.currencyCode = code
        return CurrencyProfile(code: code, fractionDigits: min(max(formatter.maximumFractionDigits, 0), 4))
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
        set(profile, defaults: defaults)
        return profile
    }

    static func set(_ profile: CurrencyProfile, defaults: UserDefaults = .standard) {
        defaults.set(profile.code, forKey: codeKey)
        defaults.set(profile.fractionDigits, forKey: fractionDigitsKey)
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
        locale: Locale = .autoupdatingCurrent,
        allowsZero: Bool = false
    ) throws -> Int64 {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CurrencyInputError.empty }
        guard (0...18).contains(profile.fractionDigits),
              let input = InputNumber(trimmed, rules: InputRules(locale: locale)),
              input.hasDigits else {
            throw CurrencyInputError.invalid
        }
        let digits = input.integerDigits + input.fractionDigits
        guard !input.isNegative, allowsZero || digits.contains(where: { $0.wholeNumberValue != 0 }) else {
            throw CurrencyInputError.nonPositive
        }
        guard input.fractionDigits.count <= profile.fractionDigits else {
            throw CurrencyInputError.tooManyFractionDigits(profile.fractionDigits)
        }

        // Accumulate digits directly: floating-point / NumberFormatter conversion can
        // round large amounts or accept only a valid prefix of malformed input.
        let paddedDigits = digits + String(
            repeating: "0",
            count: profile.fractionDigits - input.fractionDigits.count
        )
        return try paddedDigits.reduce(Int64(0)) { result, character in
            let (scaled, multiplicationOverflow) = result.multipliedReportingOverflow(by: 10)
            let (next, additionOverflow) = scaled.addingReportingOverflow(Int64(character.wholeNumberValue!))
            guard !multiplicationOverflow, !additionOverflow else {
                throw CurrencyInputError.tooLarge
            }
            return next
        }
    }

    /// Adds region-appropriate grouping without rounding or losing an unfinished
    /// decimal separator or trailing zeros. Invalid input stays visible for validation.
    static func formattedInput(
        _ text: String,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let rules = InputRules(locale: locale)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let input = InputNumber(trimmed, rules: rules) else { return text }
        return input.formatted(using: rules)
    }

    /// Applies a text-field edit and returns a UTF-16 caret offset. Removing an
    /// automatically inserted grouping separator also removes its preceding digit,
    /// so backspace never gets stuck on a separator that immediately reappears.
    static func reformatEdit(
        currentText: String,
        range: NSRange,
        replacement: String,
        locale: Locale = .autoupdatingCurrent
    ) -> (text: String, selectionOffset: Int)? {
        let utf16Count = currentText.utf16.count
        guard range.location >= 0, range.length >= 0,
              range.location <= utf16Count, range.length <= utf16Count - range.location,
              let stringRange = Range(range, in: currentText),
              stringRange.lowerBound.samePosition(in: currentText.unicodeScalars) != nil,
              stringRange.upperBound.samePosition(in: currentText.unicodeScalars) != nil
        else { return nil }
        let rules = InputRules(locale: locale)
        let currentIsValid = InputNumber(currentText, rules: rules) != nil
        let replacementHasGrouping = rules.removingGrouping(from: replacement) != replacement
        let replacementGroupingIsValid = !replacementHasGrouping
            || InputNumber(replacement, rules: rules) != nil

        var candidate: String
        var caretOffset: Int
        if currentIsValid && replacementGroupingIsValid {
            let prefix = rules.removingGrouping(from: String(currentText[..<stringRange.lowerBound]))
            let selected = rules.removingGrouping(from: String(currentText[stringRange]))
            let ungrouped = rules.removingGrouping(from: currentText)
            let inserted = rules.removingGrouping(from: replacement)
            var rawRange = NSRange(location: prefix.utf16.count, length: selected.utf16.count)
            if replacement.isEmpty, range.length > 0, selected.isEmpty,
               let previous = prefix.last, previous.isDecimalDigit {
                rawRange.location -= String(previous).utf16.count
                rawRange.length += String(previous).utf16.count
            }
            guard let editRange = Range(rawRange, in: ungrouped) else { return nil }
            candidate = ungrouped.replacingCharacters(in: editRange, with: inserted)
            caretOffset = rawRange.location + inserted.utf16.count
        } else {
            candidate = currentText.replacingCharacters(in: stringRange, with: replacement)
            caretOffset = range.location + replacement.utf16.count
        }

        let formatted = formattedInput(candidate, locale: locale)
        guard formatted != candidate else { return (candidate, caretOffset) }
        let candidatePrefix = String(decoding: candidate.utf16.prefix(caretOffset), as: UTF16.self)
        let ungroupedOffset = rules.removingGrouping(from: candidatePrefix)
            .trimmingCharacters(in: .whitespacesAndNewlines).utf16.count
        return (formatted, rules.formattedOffset(for: ungroupedOffset, in: formatted))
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

    private struct InputRules {
        let decimalSeparator: String
        let groupingSeparator: String
        let minusSign: String
        let groupingSize: Int
        let secondaryGroupingSize: Int

        init(locale: Locale) {
            let formatter = NumberFormatter()
            formatter.locale = locale
            formatter.numberStyle = .decimal
            decimalSeparator = formatter.decimalSeparator ?? "."
            groupingSeparator = formatter.groupingSeparator ?? ","
            minusSign = formatter.minusSign ?? "-"
            groupingSize = max(formatter.groupingSize, 1)
            secondaryGroupingSize = formatter.secondaryGroupingSize > 0
                ? formatter.secondaryGroupingSize : groupingSize
        }

        func normalizedGrouping(in text: String) -> String {
            guard groupingSeparator.allSatisfy(\.isWhitespace) else { return text }
            // Pasted French numbers commonly use ordinary or non-breaking spaces
            // in place of the locale's narrow non-breaking grouping space.
            return text.replacingOccurrences(of: " ", with: groupingSeparator)
                .replacingOccurrences(of: "\u{00A0}", with: groupingSeparator)
                .replacingOccurrences(of: "\u{202F}", with: groupingSeparator)
        }

        func removingGrouping(from text: String) -> String {
            normalizedGrouping(in: text).replacingOccurrences(of: groupingSeparator, with: "")
        }

        func formattedOffset(for ungroupedOffset: Int, in text: String) -> Int {
            guard ungroupedOffset > 0 else { return 0 }
            var rawOffset = 0
            var formattedOffset = 0
            for character in text {
                let length = String(character).utf16.count
                formattedOffset += length
                if String(character) != groupingSeparator { rawOffset += length }
                if rawOffset >= ungroupedOffset { return formattedOffset }
            }
            return text.utf16.count
        }
    }

    private struct InputNumber {
        let integerDigits: String
        let fractionDigits: String
        let hasDecimalSeparator: Bool
        let isNegative: Bool
        let sign: String

        var hasDigits: Bool { !integerDigits.isEmpty || !fractionDigits.isEmpty }

        init?(_ text: String, rules: InputRules) {
            var body = rules.normalizedGrouping(in: text)
            if body.hasPrefix(rules.minusSign) {
                sign = rules.minusSign
                body.removeFirst(sign.count)
            } else if body.hasPrefix("-") {
                sign = "-"
                body.removeFirst()
            } else {
                sign = ""
            }
            isNegative = !sign.isEmpty
            let decimalParts = body.components(separatedBy: rules.decimalSeparator)
            guard decimalParts.count <= 2 else { return nil }
            hasDecimalSeparator = decimalParts.count == 2
            fractionDigits = hasDecimalSeparator ? decimalParts[1] : ""
            guard fractionDigits.allSatisfy(\.isDecimalDigit) else { return nil }

            let groups = decimalParts[0].components(separatedBy: rules.groupingSeparator)
            if groups.count > 1 {
                guard let first = groups.first, let last = groups.last,
                      (1...rules.secondaryGroupingSize).contains(first.count),
                      last.count == rules.groupingSize,
                      groups.dropFirst().dropLast().allSatisfy({ $0.count == rules.secondaryGroupingSize })
                else { return nil }
            }
            integerDigits = groups.joined()
            guard integerDigits.allSatisfy(\.isDecimalDigit) else { return nil }
        }

        func formatted(using rules: InputRules) -> String {
            var remaining = integerDigits[...]
            var remainingCount = integerDigits.count
            var groups: [String] = []
            var size = rules.groupingSize
            while remainingCount > size {
                let split = remaining.index(remaining.endIndex, offsetBy: -size)
                groups.append(String(remaining[split...]))
                remaining = remaining[..<split]
                remainingCount -= size
                size = rules.secondaryGroupingSize
            }
            groups.append(String(remaining))
            return sign + groups.reversed().joined(separator: rules.groupingSeparator)
                + (hasDecimalSeparator ? rules.decimalSeparator + fractionDigits : "")
        }
    }
}

private extension Character {
    var isDecimalDigit: Bool {
        unicodeScalars.count == 1 && unicodeScalars.allSatisfy(CharacterSet.decimalDigits.contains)
            && wholeNumberValue != nil
    }
}
