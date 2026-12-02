import XCTest
@testable import FitCoachCore

final class ShoppingLinkTests: XCTestCase {

    private func product(_ urlString: String) -> MigrosProduct {
        MigrosProduct(
            uid: 1,
            migrosId: "275704701000",
            title: "Broccoli",
            quantity: nil,
            price: nil,
            imageURL: nil,
            url: URL(string: urlString)!,
            inStoreOnly: false
        )
    }

    // MARK: - Site search

    func testSearchURLUsesTheAppLanguageAndTheSearchQueryParameter() {
        XCTAssertEqual(
            ShoppingLinks.searchURL(for: "Broccoli", language: .de)?.absoluteString,
            "https://www.migros.ch/de/search?query=Broccoli"
        )
        XCTAssertEqual(
            ShoppingLinks.searchURL(for: "Broccoli", language: .fr)?.absoluteString,
            "https://www.migros.ch/fr/search?query=Broccoli"
        )
        XCTAssertEqual(
            ShoppingLinks.searchURL(for: "Broccoli", language: .it)?.absoluteString,
            "https://www.migros.ch/it/search?query=Broccoli"
        )
    }

    func testSearchURLEscapesTheItemName() {
        let url = ShoppingLinks.searchURL(for: "Äpfel rot & bio", language: .de)
        XCTAssertNotNil(url)
        XCTAssertEqual(url?.scheme, "https")
        XCTAssertEqual(url?.host, ShoppingLinks.host)
        XCTAssertEqual(url?.path, "/de/search")
        let query = URLComponents(url: url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(query.count, 1)
        XCTAssertEqual(query.first?.name, "query")
        XCTAssertEqual(query.first?.value, "Äpfel rot & bio")
        XCTAssertFalse(url!.absoluteString.contains(" "))
        XCTAssertFalse(url!.absoluteString.contains("&bio"))
    }

    func testSearchURLTrimsTheItemNameAndRejectsEmptyNames() {
        XCTAssertEqual(
            ShoppingLinks.searchURL(for: "  Salz \n", language: .de)?.absoluteString,
            "https://www.migros.ch/de/search?query=Salz"
        )
        XCTAssertNil(ShoppingLinks.searchURL(for: "", language: .de))
        XCTAssertNil(ShoppingLinks.searchURL(for: "   ", language: .it))
    }

    // MARK: - Product page

    func testProductURLSwitchesTheLanguageSegment() {
        let chosen = product("https://www.migros.ch/de/product/275704701000")
        XCTAssertEqual(
            ShoppingLinks.productURL(chosen, language: .fr)?.absoluteString,
            "https://www.migros.ch/fr/product/275704701000"
        )
        XCTAssertEqual(
            ShoppingLinks.productURL(chosen, language: .it)?.absoluteString,
            "https://www.migros.ch/it/product/275704701000"
        )
        XCTAssertEqual(
            ShoppingLinks.productURL(chosen, language: .de)?.absoluteString,
            "https://www.migros.ch/de/product/275704701000"
        )
    }

    func testProductURLKeepsThePathAndForcesHTTPS() {
        let apiLink = product("http://www.migros.ch/de/product/275704701000?foo=bar")
        let url = ShoppingLinks.productURL(apiLink, language: .de)
        XCTAssertEqual(url?.scheme, "https")
        XCTAssertEqual(url?.path, "/de/product/275704701000")
        XCTAssertEqual(url?.query, "foo=bar")
    }

    func testProductURLKeepsPathsThatDoNotStartWithALanguage() {
        let link = product("https://www.migros.ch/p/aktion")
        XCTAssertEqual(ShoppingLinks.productURL(link, language: .fr)?.path, "/p/aktion")
    }

    func testProductURLIsOfferedOnlyForMigrosPages() {
        XCTAssertNil(ShoppingLinks.productURL(product("https://migros.ch/de/product/1"), language: .de))
        XCTAssertNil(ShoppingLinks.productURL(product("https://www.migros.ch.evil.com/de/product/1"), language: .de))
        XCTAssertNil(ShoppingLinks.productURL(product("https://example.com/de/product/1"), language: .de))
    }

    func testHostIsTheMigrosSite() {
        XCTAssertEqual(ShoppingLinks.host, "www.migros.ch")
    }
}
