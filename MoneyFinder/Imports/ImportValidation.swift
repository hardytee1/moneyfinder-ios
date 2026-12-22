import Foundation

enum ImportValidation {
    static let codes = ["IDR", "USD", "EUR", "GBP", "SGD", "AUD", "JPY"]
    static func profile(_ code: String) -> CurrencyProfile? {
        guard codes.contains(code) else { return nil }
        return CurrencyProfile(code: code, fractionDigits: ["IDR", "JPY"].contains(code) ? 0 : 2)
    }

    static func hasCurrencyEvidence(_ code: String, in text: String) -> Bool {
        let upper = text.uppercased()
        if upper.range(of: "\\b\(code)\\b", options: .regularExpression) != nil { return true }
        switch code {
        case "IDR": return upper.range(of: "\\bRP\\.?\\s*\\d", options: .regularExpression) != nil
        case "EUR": return text.contains("€")
        case "GBP": return text.contains("£")
        default: return false // A bare dollar or yen sign cannot identify a currency reliably.
        }
    }

    static func amount(_ raw: String, profile: CurrencyProfile) -> Int64? {
        // Models may copy an explicit currency label along with the amount. Only remove
        // known labels at the edges; arbitrary words or embedded codes remain invalid.
        var number = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let symbols: [String: [String]] = ["IDR": ["Rp.", "Rp"], "USD": ["US$", "$"],
                                          "AUD": ["A$", "$"], "SGD": ["S$", "$"],
                                          "EUR": ["€"], "GBP": ["£"], "JPY": ["¥", "￥"]]
        for label in [profile.code] + (symbols[profile.code] ?? []) {
            if number.uppercased().hasPrefix(label.uppercased()) {
                number = String(number.dropFirst(label.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
            if number.uppercased().hasSuffix(label.uppercased()) {
                number = String(number.dropLast(label.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        // Accept only an unambiguous locale interpretation. Different valid values require review.
        let candidates = ["en_US", "id_ID", "de_DE"].compactMap {
            try? CurrencyAmount.parseMinorUnits(number, profile: profile, locale: Locale(identifier: $0))
        }
        let unique = Set(candidates)
        return unique.count == 1 ? unique.first : nil
    }

    // The model resolves source locale/layout; this only validates its normalized numeric output.
    static func normalizedAmount(_ raw: String, profile: CurrencyProfile) -> Int64? {
        guard raw.range(of: #"^[0-9]+(?:\.[0-9]+)?$"#, options: .regularExpression) != nil else { return nil }
        var value = raw
        if profile.fractionDigits == 0, let dot = value.firstIndex(of: "."),
           value[value.index(after: dot)...].allSatisfy({ $0 == "0" }) {
            value = String(value[..<dot])
        }
        return try? CurrencyAmount.parseMinorUnits(value, profile: profile, locale: Locale(identifier: "en_US_POSIX"))
    }

    static func date(_ raw: String) -> Date? {
        let formats = ["yyyy-MM-dd", "yyyy/MM/dd", "dd MMM yyyy", "d MMMM yyyy", "MM/dd/yyyy", "dd/MM/yyyy"]
        var candidates = Set<Date>()
        for locale in ["en_US_POSIX", "id_ID"] {
            for format in formats {
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: locale)
                formatter.dateFormat = format
                formatter.isLenient = false
                if let date = formatter.date(from: raw), formatter.string(from: date).lowercased() == raw.lowercased(),
                   date <= SpendingDate.endOfToday() { candidates.insert(SpendingDate.canonicalDate(from: date)) }
            }
        }
        return candidates.count == 1 ? candidates.first : nil
    }

    /// A printed time of day as minutes after midnight, or nil. Accepts 24-hour "14:05" and 12-hour "2:05 PM";
    /// seconds are dropped. Anything else, including a time zone label, is rejected rather than guessed.
    static func minuteOfDay(_ raw: String) -> Int? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let pattern = #"^([0-9]{1,2}):([0-9]{2})(?::([0-9]{2}))?(?:\s*([AP])\.?M\.?)?$"#
        guard let match = try? NSRegularExpression(pattern: pattern)
            .firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        func group(_ index: Int) -> String? { Range(match.range(at: index), in: text).map { String(text[$0]) } }
        guard var hour = group(1).flatMap(Int.init), let minute = group(2).flatMap(Int.init), minute < 60,
              (group(3).flatMap(Int.init) ?? 0) < 60 else { return nil }
        if let meridiem = group(4) {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (meridiem == "P" ? 12 : 0)
        } else {
            guard hour < 24 else { return nil }
        }
        return hour * 60 + minute
    }
}
