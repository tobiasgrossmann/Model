import XCTest
@testable import FitCoachCore

/// The price text of the basket rows and product lists (docs/shopping-basket-spec.md, requirement 5).
final class ShoppingFormatTests: XCTestCase {
    func testEveryPriceIsShownWithTwoDecimals() {
        XCTAssertEqual(ShoppingFormat.price(3.4), "CHF 3.40")
        XCTAssertEqual(ShoppingFormat.price(5), "CHF 5.00")
        XCTAssertEqual(ShoppingFormat.price(0), "CHF 0.00")
    }

    /// Migros prices are always CHF, so the text is fixed instead of following the app language: a
    /// French or Italian user reads the same price as a German one.
    func testThePriceTextIsTheSameInEveryLanguageAndWithoutThousandsSeparators() {
        XCTAssertEqual(ShoppingFormat.price(1234.5), "CHF 1234.50")
    }
}
