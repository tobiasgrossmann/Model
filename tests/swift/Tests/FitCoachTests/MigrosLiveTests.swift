import Foundation
import XCTest
@testable import FitCoachCore

/// Live checks against www.migros.ch (spec section 2 and 6).
///
/// Opt-in, because they need network and depend on a service we do not control:
///
///     cd tests/swift
///     MIGROS_LIVE_TESTS=1 DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
///       swift test --filter MigrosLiveTests
///
/// `MigrosServiceTests` pins the mapping against recorded fixtures and can therefore never notice
/// the live API changing. These tests are the early warning for exactly that: they ask for the keys
/// the decoder reads as optional (a rename would otherwise pass the fixture tests and show up as an
/// empty product list in the app), and they run both app paths end to end — the product search of a
/// basket item and the price refresh of the chosen articles.
///
/// Run before a release, and whenever the product search stops working. When one of them fails, fix
/// `MigrosWeb` / `MigrosService.ProductCard`, record the new answers into
/// `App/FitCoachAppTests/Fixtures/` and re-run the normal suite.
@MainActor
final class MigrosLiveTests: XCTestCase {
    private static let switchName = "MIGROS_LIVE_TESTS"
    /// One ordinary term per app language; the app searches the item name as the user wrote it.
    private static let terms: [(AppLanguage, String)] = [(.de, "Milch"), (.fr, "lait"), (.it, "latte")]
    private static let nonsenseTerm = "qzwkxjvqzwkx"
    /// Ordinary terms with more than one article, used to collect enough uids for a basket-sized batch.
    private static let batchTerms = ["Milch", "Brot", "Banane", "Käse", "Reis", "Pasta", "Joghurt", "Zucker"]

    private let session = URLSession(
        configuration: {
            let configuration = URLSessionConfiguration.default
            configuration.timeoutIntervalForRequest = MigrosWeb.requestTimeout
            configuration.httpShouldSetCookies = false
            return configuration
        }()
    )

    override func setUpWithError() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment[Self.switchName] == "1",
            "Live Migros check is opt-in. Run it with: \(Self.switchName)=1 swift test --filter MigrosLiveTests"
        )
    }

    // MARK: - The three endpoints, one by one

    func testGuestEndpointStillHandsOutAToken() async throws {
        let token = try await guestToken()
        XCTAssertGreaterThan(token.count, 8, "The guest token is only \(token.count) characters long.")
    }

    func testAutocompleteStillAnswersWithProductIds() async throws {
        let term = Self.terms[0].1
        let token = try await guestToken()
        let ids = try await autocompleteUIDs(term, token: token)
        XCTAssertFalse(
            ids.isEmpty,
            """
            Autocomplete found no article for "\(term)". Either the request body changed \
            (MigrosService.autocompleteUIDs) or Migros renamed the productIds field. The app treats \
            both the same way: an empty product list with no error message anywhere.
            """
        )
        XCTAssertTrue(ids.allSatisfy { $0 > 0 }, "Autocomplete returned a non-positive uid: \(ids)")
    }

    func testProductCardsStillCarryEveryFieldTheAppMaps() async throws {
        let token = try await guestToken()
        let uids = Array(try await autocompleteUIDs(Self.terms[0].1, token: token).prefix(MigrosWeb.maxProducts))
        try XCTSkipIf(uids.isEmpty, "Nothing to ask product-cards for; see the autocomplete failure above.")

        let (data, _) = try await call(
            "POST",
            MigrosWeb.productCardsPath,
            body: [
                "offerFilter": [
                    "storeType": "OFFLINE",
                    "region": "national",
                    "ongoingOfferDate": MigrosService.ongoingOfferDate(),
                ],
                "productFilter": ["uids": uids],
            ],
            token: token
        )

        let cards: [MigrosService.ProductCard]
        do {
            cards = try JSONDecoder().decode([MigrosService.ProductCard].self, from: data)
        } catch {
            return XCTFail(
                """
                The product-cards answer no longer fits MigrosService.ProductCard (\(error)). Adjust the \
                decoder and re-record the fixtures in App/FitCoachAppTests/Fixtures/.
                """
            )
        }
        XCTAssertFalse(cards.isEmpty, "product-cards returned no card at all for the uids \(uids).")

        // A renamed field stays invisible to the optional decoder fields, so look at the raw keys.
        guard let answers = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return XCTFail("product-cards no longer answers with an array of objects.")
        }
        let keys = Set(answers.first?.keys.map { String($0) } ?? [])
        let missing = ["uid", "migrosId", "title", "productUrls"].filter { !keys.contains($0) }
        XCTAssert(
            keys.isEmpty || missing.isEmpty,
            """
            product-cards no longer sends \(missing.joined(separator: ", ")) \
            (keys of the first card: \(keys.sorted())). MigrosService.product(from:) drops such cards, \
            which the user sees as "no products".
            """
        )

        let products = cards.compactMap(MigrosService.product(from:))
        XCTAssertFalse(
            products.isEmpty,
            """
            MigrosService.product(from:) dropped every card, although the answer carries \
            \(keys.sorted()). One of the required fields (migrosId, title, productUrls) is somewhere \
            else now.
            """
        )
        XCTAssertNotNil(
            products.first { $0.price != nil },
            "No card carries offer.price.effectiveValue, so the product sheet would show no price. "
                + "Offer of the first card: " + Self.snippet(answers.first?["offer"])
        )
        XCTAssertNotNil(
            products.first { $0.quantity != nil },
            "No card carries offer.quantity, so the product sheet would show no quantity. "
                + "Offer of the first card: " + Self.snippet(answers.first?["offer"])
        )
        XCTAssertNotNil(
            products.first { $0.imageURL != nil },
            "No card produced an image URL: the images field or the {stack} placeholder of "
                + "MigrosWeb.imageOperation changed."
        )
        XCTAssertNotNil(
            products.first { $0.url.host == "www.migros.ch" },
            "No product URL points at www.migros.ch, so ShoppingLinks.productURL would refuse to offer "
                + "the \"Open in Migros\" link. First one: " + (products.first?.url.absoluteString ?? "none")
        )
    }

    /// The price refresh reads the chosen articles by uid (requirement 5). It works because one
    /// product-cards call answers every uid it is given — measured live 2026-12-02: 60 of 60. If Migros
    /// ever cuts a request short, the basket silently shows stale prices instead of current ones.
    func testKnownArticlesAreAllAnsweredInOneBatch() async throws {
        // Autocomplete answers about five uids per term, so the terms together give a batch that is
        // clearly bigger than one search — that is the size a basket of chosen articles has.
        let token = try await guestToken()
        var collected: [Int] = []
        for term in Self.batchTerms where collected.count < 12 {
            collected.append(contentsOf: try await autocompleteUIDs(term, token: token))
        }
        let uids = Array(MigrosService.unique(collected).prefix(12))
        try XCTSkipIf(
            uids.count < 6,
            "Collected only \(uids.count) uids from \(Self.batchTerms); nothing worth batching."
        )
        XCTAssertGreaterThan(uids.count, MigrosWeb.maxProducts, "A batch this small is already covered by a search")
        XCTAssertLessThanOrEqual(uids.count, MigrosWeb.maxUIDsPerRequest)

        let service = MigrosService(session: session, hasConsent: { true })
        let products = try await service.products(forUIDs: uids, language: .de)

        XCTAssertEqual(
            products.map(\.uid),
            uids,
            """
            The article read answers \(products.count) of the \(uids.count) requested uids, in the order \
            \(products.map(\.uid)). The refresh expects all of them in the requested order; what is \
            missing keeps its old price and image in the basket.
            """
        )
        XCTAssertNotNil(
            products.first { $0.price != nil },
            "None of the batched articles carries a price, so the basket would show no price."
        )
        XCTAssertNotNil(
            products.first { $0.imageURL != nil },
            "None of the batched articles carries an image, so the basket would show placeholders."
        )
        print("live Migros batch → \(products.count) articles, "
            + "\(products.filter { $0.price != nil }.count) priced, "
            + "\(products.filter { $0.imageURL != nil }.count) with image")
    }

    // MARK: - The search path the app itself uses

    func testTheAppSearchPathStillReturnsUsableProductsInEveryAppLanguage() async throws {
        for (language, term) in Self.terms {
            let service = MigrosService(session: session, hasConsent: { true })
            let products: [MigrosProduct]
            do {
                products = try await service.search(term, language: language)
            } catch let error as MigrosServiceError {
                XCTFail("Search for \"\(term)\" (\(language.rawValue)) failed with .\(error). "
                    + "MigrosService shows the message of that error in the product sheet.")
                continue
            } catch {
                XCTFail("Search for \"\(term)\" (\(language.rawValue)) failed unexpectedly: \(error)")
                continue
            }

            XCTAssertFalse(
                products.isEmpty,
                "Search for \"\(term)\" (\(language.rawValue)) returned nothing. A field the mapping "
                    + "needs has probably moved; in the app this is the \"no products\" state."
            )
            XCTAssertLessThanOrEqual(products.count, MigrosWeb.maxProducts)
            for product in products {
                XCTAssertFalse(product.title.isEmpty, "A mapped product has an empty title: \(product.uid)")
                XCTAssertFalse(product.migrosId.isEmpty, "A mapped product has an empty migrosId: \(product.uid)")
                XCTAssertTrue(
                    product.url.absoluteString.hasPrefix("https://"),
                    "Product \(product.uid) has a non-HTTPS url: \(product.url)"
                )
            }
            if let first = products.first {
                let price = first.price.map { " " + ShoppingFormat.price($0) } ?? ""
                let quantity = first.quantity ?? "-"
                print("live Migros [\(language.rawValue)] \"\(term)\" → \(products.count) products, first: \(first.title) \(quantity)\(price)")
            }
        }
    }

    func testAnUnknownTermEndsInTheEmptyStateInsteadOfAnError() async throws {
        let service = MigrosService(session: session, hasConsent: { true })
        // Whatever Migros answers for a term without any article — no suggestions or fuzzy hits — it
        // must not become .badResponse. That is the difference between the empty state and the error
        // message in the product sheet.
        let products = try await service.search(Self.nonsenseTerm, language: .de)
        XCTAssertLessThanOrEqual(products.count, MigrosWeb.maxProducts)
    }

    // MARK: - Live calls with the production request identity

    private func guestToken() async throws -> String {
        let (_, token) = try await call("GET", "\(MigrosWeb.guestPath)?authorizationNotRequired=true")
        return try XCTUnwrap(
            token.flatMap { $0.isEmpty ? nil : $0 },
            "The guest call no longer answers with the \"\(MigrosWeb.guestTokenHeader)\" header. Without "
                + "that token every product search fails before it starts (MigrosService.guestToken)."
        )
    }

    private func autocompleteUIDs(_ term: String, token: String?) async throws -> [Int] {
        let (data, _) = try await call(
            "POST",
            MigrosWeb.autocompletePath,
            body: ["region": "national", "searchTerm": term, "algorithm": "DEFAULT"],
            token: token
        )
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return object?["productIds"] as? [Int] ?? []
    }

    /// Same request identity as `MigrosService.request`, so the probe measures production behaviour.
    private func call(
        _ method: String,
        _ path: String,
        body: [String: Any]? = nil,
        token: String? = nil
    ) async throws -> (data: Data, token: String?) {
        var request = URLRequest(url: URL(string: path, relativeTo: MigrosWeb.baseURL)!)
        request.httpMethod = method
        request.timeoutInterval = MigrosWeb.requestTimeout
        request.setValue(MigrosWeb.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        request.setValue(AppLanguage.de.httpAcceptLanguage, forHTTPHeaderField: "Accept-Language")
        request.setValue(AppLanguage.de.rawValue, forHTTPHeaderField: "Migros-Language")
        request.setValue(MigrosWeb.peerID, forHTTPHeaderField: "Peer-Id")
        request.setValue("https://www.migros.ch/de/product", forHTTPHeaderField: "Referer")
        request.setValue("same-site", forHTTPHeaderField: "Sec-Fetch-Site")
        request.setValue("cors", forHTTPHeaderField: "Sec-Fetch-Mode")
        request.setValue("no-cors", forHTTPHeaderField: "Sec-Fetch-Dest")
        if let token { request.setValue(token, forHTTPHeaderField: MigrosWeb.guestTokenHeader) }
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue(MigrosWeb.jsonContentType, forHTTPHeaderField: "Content-Type")
        }

        let data: Data
        let http: HTTPURLResponse
        do {
            let (bodyData, urlResponse) = try await session.data(for: request)
            guard let httpResponse = urlResponse as? HTTPURLResponse else {
                throw Self.problem("\(method) \(path): the answer is not an HTTP response.")
            }
            data = bodyData
            http = httpResponse
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as MigrosDrift {
            throw error
        } catch {
            throw Self.problem(
                "\(method) \(path): Migros did not answer (\(error.localizedDescription)). These tests "
                    + "need network access; on a blocked network skip them instead of trusting the result."
            )
        }

        guard (200...299).contains(http.statusCode) else {
            throw Self.problem(Self.statusMessage(method, path: path, status: http.statusCode, body: data))
        }
        return (data, http.value(forHTTPHeaderField: MigrosWeb.guestTokenHeader))
    }

    private static func statusMessage(_ method: String, path: String, status: Int, body: Data) -> String {
        var message = "\(method) \(path) answered \(status), expected 2xx."
        switch status {
        case 401:
            message += " The guest token is not accepted any more; MigrosService.token refreshes it "
                + "once and then gives up."
        case 403, 429:
            message += " Migros refuses the request. The browser identity in MigrosWeb (User-Agent, "
                + "Peer-Id) is the usual reason; the app shows the \"currently not possible\" message here."
        default:
            break
        }
        return message + " Body: " + snippet(body)
    }

    private static func snippet(_ body: Data) -> String {
        String(data: body, encoding: .utf8).map { String($0.prefix(200)) } ?? "<\(body.count) bytes, not UTF-8>"
    }

    private static func snippet(_ value: Any?) -> String {
        guard let value else { return "none" }
        guard let data = try? JSONSerialization.data(withJSONObject: value),
              let text = String(data: data, encoding: .utf8) else { return String(describing: value) }
        return String(text.prefix(200))
    }

    private static func problem(_ text: String) -> MigrosDrift { MigrosDrift(description: text) }
}

/// Failure text for a drift no assertion can express as a wrong value.
private struct MigrosDrift: Error, CustomStringConvertible {
    let description: String
}
