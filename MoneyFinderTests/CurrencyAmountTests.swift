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
}
