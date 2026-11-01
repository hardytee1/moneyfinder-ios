import XCTest
@testable import MoneyFinder

final class CurrencyAmountTests: XCTestCase {
    private let locale = Locale(identifier: "en_US")

    func testParsesTwoDigitCurrencyExactly() throws {
        let profile = CurrencyProfile(code: "USD", fractionDigits: 2)
        XCTAssertEqual(
            try CurrencyAmount.parseMinorUnits("12.34", profile: profile, locale: locale),
            1_234
        )
    }

    func testRejectsMorePrecisionThanCurrencySupports() {
        let profile = CurrencyProfile(code: "USD", fractionDigits: 2)

        XCTAssertThrowsError(
            try CurrencyAmount.parseMinorUnits("12.345", profile: profile, locale: locale)
        ) { error in
            XCTAssertEqual(error as? CurrencyInputError, .tooManyFractionDigits(2))
        }
    }

    func testZeroFractionCurrencyUsesWholeMinorUnits() throws {
        let profile = CurrencyProfile(code: "IDR", fractionDigits: 0)
        XCTAssertEqual(
            try CurrencyAmount.parseMinorUnits("12500", profile: profile, locale: locale),
            12_500
        )
    }

    func testEditableStringRoundTripsWithoutCurrencySymbol() throws {
        let profile = CurrencyProfile(code: "USD", fractionDigits: 2)
        let editable = CurrencyAmount.editableString(
            minorUnits: 1_234,
            profile: profile,
            locale: locale
        )

        XCTAssertEqual(editable, "12.34")
        XCTAssertEqual(
            try CurrencyAmount.parseMinorUnits(editable, profile: profile, locale: locale),
            1_234
        )
    }

    func testRejectsZeroAndEmptyInput() {
        let profile = CurrencyProfile(code: "USD", fractionDigits: 2)
        XCTAssertThrowsError(try CurrencyAmount.parseMinorUnits("", profile: profile, locale: locale))
        XCTAssertThrowsError(try CurrencyAmount.parseMinorUnits("0", profile: profile, locale: locale))
    }

    func testSaturatedSumCannotOverflow() {
        XCTAssertEqual(CurrencyAmount.saturatedSum([Int64.max, 1]), Int64.max)
        XCTAssertEqual(CurrencyAmount.saturatedSum([Int64.min, -1]), Int64.min)
        XCTAssertEqual(CurrencyAmount.saturatedSum([1_000, 250]), 1_250)
    }

    func testTypingAddsGroupingWithoutDiscardingDecimals() {
        XCTAssertEqual(CurrencyAmount.formattedInput("1234", locale: locale), "1,234")
        XCTAssertEqual(CurrencyAmount.formattedInput("1234567.80", locale: locale), "1,234,567.80")
        XCTAssertEqual(CurrencyAmount.formattedInput("1234.", locale: locale), "1,234.")
        XCTAssertEqual(CurrencyAmount.formattedInput("1234.567", locale: locale), "1,234.567")
        XCTAssertEqual(CurrencyAmount.formattedInput("12.00", locale: locale), "12.00")
        XCTAssertEqual(CurrencyAmount.formattedInput(".50", locale: locale), ".50")
        XCTAssertEqual(CurrencyAmount.formattedInput(".", locale: locale), ".")
        XCTAssertEqual(CurrencyAmount.formattedInput("", locale: locale), "")
    }

    func testFormattingKeepsMalformedInputVisible() {
        for input in ["12oops", "1,23", "1,234,", "1.2.3", "$1200", "1 234", "12\n34"] {
            XCTAssertEqual(CurrencyAmount.formattedInput(input, locale: locale), input)
        }
    }

    func testIndonesianInputUsesDotsForGroupingAndCommaForDecimals() throws {
        let indonesian = Locale(identifier: "id_ID")
        XCTAssertEqual(CurrencyAmount.formattedInput("1234567", locale: indonesian), "1.234.567")
        XCTAssertEqual(CurrencyAmount.formattedInput("1234,50", locale: indonesian), "1.234,50")
        XCTAssertEqual(CurrencyAmount.formattedInput("1234,", locale: indonesian), "1.234,")
        XCTAssertEqual(
            try CurrencyAmount.parseMinorUnits(
                "12.345", profile: CurrencyProfile(code: "IDR", fractionDigits: 0), locale: indonesian
            ),
            12_345
        )
        XCTAssertEqual(
            try CurrencyAmount.parseMinorUnits(
                "12.345,60", profile: CurrencyProfile(code: "USD", fractionDigits: 2), locale: indonesian
            ),
            1_234_560
        )
    }

    func testFrenchGroupingAcceptsCommonPastedSpaceVariants() throws {
        let french = Locale(identifier: "fr_FR")
        let profile = CurrencyProfile(code: "EUR", fractionDigits: 2)
        for separator in [" ", "\u{00A0}", "\u{202F}"] {
            let input = "12\(separator)345,60"
            XCTAssertEqual(CurrencyAmount.formattedInput(input, locale: french), "12\u{202F}345,60")
            XCTAssertEqual(try CurrencyAmount.parseMinorUnits(input, profile: profile, locale: french), 1_234_560)
        }
        XCTAssertEqual(CurrencyAmount.formattedInput("1234567,00", locale: french), "1\u{202F}234\u{202F}567,00")
    }

    func testIndianInputUsesThreeThenTwoDigitGrouping() throws {
        let indian = Locale(identifier: "hi_IN")
        let profile = CurrencyProfile(code: "INR", fractionDigits: 2)
        XCTAssertEqual(CurrencyAmount.formattedInput("1234567.00", locale: indian), "12,34,567.00")
        XCTAssertEqual(CurrencyAmount.formattedInput("123456789", locale: indian), "12,34,56,789")
        XCTAssertEqual(try CurrencyAmount.parseMinorUnits("12,34,567.00", profile: profile, locale: indian), 123_456_700)
        assertParseError("1,234,567.00", .invalid, profile: profile, locale: indian)
        assertParseError("123,456.00", .invalid, profile: profile, locale: indian)
    }

    func testParserRejectsPartialNumbersAndMalformedGrouping() {
        for input in ["12oops", "12.00usd", "1e3", "NaN", "inf", "$12", "+12", "1,23", "1234,567",
                      "1,,234", "1,234,", ",123", "1,234.5,6", "12.3.4", "1 234.56", "12\n34", "."] {
            assertParseError(input, .invalid)
        }
    }

    func testParserRetainsSpecificEmptyNonPositiveAndPrecisionErrors() {
        assertParseError(" \n ", .empty)
        assertParseError("0.00", .nonPositive)
        assertParseError("-1,234.56", .nonPositive)
        assertParseError("12.000", .tooManyFractionDigits(2))
        assertParseError("1.0", .tooManyFractionDigits(0), profile: CurrencyProfile(code: "IDR", fractionDigits: 0))
    }

    func testParserAcceptsTrailingDecimalAndSurroundingWhitespace() throws {
        let profile = CurrencyProfile(code: "USD", fractionDigits: 2)
        XCTAssertEqual(try CurrencyAmount.parseMinorUnits(" \n 1,234. \n", profile: profile, locale: locale), 123_400)
        XCTAssertEqual(try CurrencyAmount.parseMinorUnits(".50", profile: profile, locale: locale), 50)
    }

    func testParserPreservesExactInt64Boundary() throws {
        let profile = CurrencyProfile(code: "USD", fractionDigits: 2)
        XCTAssertEqual(
            try CurrencyAmount.parseMinorUnits("92,233,720,368,547,758.07", profile: profile, locale: locale),
            Int64.max
        )
        assertParseError("92,233,720,368,547,758.08", .tooLarge)
        XCTAssertEqual(
            try CurrencyAmount.parseMinorUnits(
                "9,223,372,036,854,775,807", profile: CurrencyProfile(code: "IDR", fractionDigits: 0), locale: locale
            ),
            Int64.max
        )
        assertParseError(String(repeating: "9", count: 100), .tooLarge)
        XCTAssertEqual(try CurrencyAmount.parseMinorUnits("000000001.01", profile: profile, locale: locale), 101)
    }

    func testUnicodeDecimalDigitsAreAcceptedButOtherNumericCharactersAreNot() throws {
        let profile = CurrencyProfile(code: "USD", fractionDigits: 2)
        XCTAssertEqual(try CurrencyAmount.parseMinorUnits("１２３.４５", profile: profile, locale: locale), 12_345)
        XCTAssertEqual(try CurrencyAmount.parseMinorUnits("١٢٣.٤٥", profile: profile, locale: locale), 12_345)
        XCTAssertEqual(CurrencyAmount.formattedInput("１２３４.５０", locale: locale), "１,２３４.５０")
        assertParseError("²", .invalid)
        assertParseError("Ⅳ", .invalid)
        let arabic = Locale(identifier: "ar_EG")
        XCTAssertEqual(try CurrencyAmount.parseMinorUnits("١٬٢٣٤٫٥٠", profile: profile, locale: arabic), 123_450)
    }

    func testSequentialTypingAndBackspaceRegroupTheNumber() throws {
        var text = ""
        for character in "1234567.80" {
            let edit = try XCTUnwrap(CurrencyAmount.reformatEdit(
                currentText: text, range: NSRange(location: text.utf16.count, length: 0),
                replacement: String(character), locale: locale
            ))
            text = edit.text
            XCTAssertEqual(edit.selectionOffset, text.utf16.count)
        }
        XCTAssertEqual(text, "1,234,567.80")
        for expected in ["1,234,567.8", "1,234,567.", "1,234,567", "123,456", "12,345", "1,234", "123"] {
            let edit = try XCTUnwrap(CurrencyAmount.reformatEdit(
                currentText: text, range: NSRange(location: text.utf16.count - 1, length: 1),
                replacement: "", locale: locale
            ))
            XCTAssertEqual(edit.text, expected)
            XCTAssertEqual(edit.selectionOffset, expected.utf16.count)
            text = edit.text
        }
    }

    func testInsertionAndReplacementInMiddlePreserveCaret() throws {
        let inserted = try XCTUnwrap(CurrencyAmount.reformatEdit(
            currentText: "1,234", range: NSRange(location: 3, length: 0), replacement: "9", locale: locale
        ))
        XCTAssertEqual(inserted.text, "12,934")
        XCTAssertEqual(inserted.selectionOffset, 4)

        let replaced = try XCTUnwrap(CurrencyAmount.reformatEdit(
            currentText: "1,234,567", range: NSRange(location: 2, length: 3), replacement: "9", locale: locale
        ))
        XCTAssertEqual(replaced.text, "19,567")
        XCTAssertEqual(replaced.selectionOffset, 2)
    }

    func testBackspaceOverSeparatorRemovesPrecedingDigit() throws {
        let edit = try XCTUnwrap(CurrencyAmount.reformatEdit(
            currentText: "1,234", range: NSRange(location: 1, length: 1), replacement: "", locale: locale
        ))
        XCTAssertEqual(edit.text, "234")
        XCTAssertEqual(edit.selectionOffset, 0)
    }

    func testSelectAllPasteAndDelete() throws {
        let pasted = try XCTUnwrap(CurrencyAmount.reformatEdit(
            currentText: "1,234", range: NSRange(location: 0, length: 5), replacement: "98765.00", locale: locale
        ))
        XCTAssertEqual(pasted.text, "98,765.00")
        XCTAssertEqual(pasted.selectionOffset, 9)
        let groupedPaste = try XCTUnwrap(CurrencyAmount.reformatEdit(
            currentText: "", range: NSRange(location: 0, length: 0), replacement: "12,345.60", locale: locale
        ))
        XCTAssertEqual(groupedPaste.text, "12,345.60")
        XCTAssertEqual(groupedPaste.selectionOffset, 9)
        let deleted = try XCTUnwrap(CurrencyAmount.reformatEdit(
            currentText: "1,234", range: NSRange(location: 0, length: 5), replacement: "", locale: locale
        ))
        XCTAssertEqual(deleted.text, "")
        XCTAssertEqual(deleted.selectionOffset, 0)
    }

    func testInvalidPasteStaysVisibleAndCanBeCorrected() throws {
        let pasted = try XCTUnwrap(CurrencyAmount.reformatEdit(
            currentText: "", range: NSRange(location: 0, length: 0), replacement: "1234x", locale: locale
        ))
        XCTAssertEqual(pasted.text, "1234x")
        XCTAssertEqual(pasted.selectionOffset, 5)
        let corrected = try XCTUnwrap(CurrencyAmount.reformatEdit(
            currentText: pasted.text, range: NSRange(location: 4, length: 1), replacement: "", locale: locale
        ))
        XCTAssertEqual(corrected.text, "1,234")
        XCTAssertEqual(corrected.selectionOffset, 5)
    }

    func testEditRejectsInvalidUTF16RangesAndKeepsUnicodeCaretCorrect() throws {
        XCTAssertNil(CurrencyAmount.reformatEdit(
            currentText: "12", range: NSRange(location: 3, length: 0), replacement: "4", locale: locale
        ))
        XCTAssertNil(CurrencyAmount.reformatEdit(
            currentText: "𝟙", range: NSRange(location: 1, length: 0), replacement: "4", locale: locale
        ))
        for invalidRange in [
            NSRange(location: 0, length: 1),
            NSRange(location: 1, length: 1),
            NSRange(location: 0, length: 3),
            NSRange(location: -1, length: 1),
            NSRange(location: 0, length: -1),
            NSRange(location: Int.max, length: Int.max)
        ] {
            XCTAssertNil(CurrencyAmount.reformatEdit(
                currentText: "𝟙", range: invalidRange, replacement: "4", locale: locale
            ), "Invalid range: \(invalidRange)")
        }
        let replaced = try XCTUnwrap(CurrencyAmount.reformatEdit(
            currentText: "𝟙", range: NSRange(location: 0, length: 2), replacement: "4", locale: locale
        ))
        XCTAssertEqual(replaced.text, "4")
        XCTAssertEqual(replaced.selectionOffset, 1)
        let edit = try XCTUnwrap(CurrencyAmount.reformatEdit(
            currentText: "𝟙𝟚𝟛", range: NSRange(location: 6, length: 0), replacement: "𝟜", locale: locale
        ))
        XCTAssertEqual(edit.text, "𝟙,𝟚𝟛𝟜")
        XCTAssertEqual(edit.selectionOffset, 9)
    }

    func testLocaleSpecificTypingAndCaret() throws {
        for (identifier, current, inserted, expected) in [
            ("id_ID", "1.234,5", "0", "1.234,50"),
            ("fr_FR", "1\u{202F}234,5", "0", "1\u{202F}234,50"),
            ("hi_IN", "12,345", "6", "1,23,456")
        ] {
            let edit = try XCTUnwrap(CurrencyAmount.reformatEdit(
                currentText: current, range: NSRange(location: current.utf16.count, length: 0),
                replacement: inserted, locale: Locale(identifier: identifier)
            ))
            XCTAssertEqual(edit.text, expected)
            XCTAssertEqual(edit.selectionOffset, expected.utf16.count)
        }
    }

    private func assertParseError(
        _ input: String,
        _ expectedError: CurrencyInputError,
        profile: CurrencyProfile = CurrencyProfile(code: "USD", fractionDigits: 2),
        locale: Locale = Locale(identifier: "en_US"),
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertThrowsError(
            try CurrencyAmount.parseMinorUnits(input, profile: profile, locale: locale),
            "Input: \(input)", file: file, line: line
        ) { error in
            XCTAssertEqual(error as? CurrencyInputError, expectedError, "Input: \(input)", file: file, line: line)
        }
    }
}
