import Foundation
import XCTest
@testable import FitCoachCore

// MARK: - HTTP stub

private struct StubReply {
    var status = 200
    var body = Data()
    var headers: [String: String] = [:]
    var error: Error?
}

private struct StubRequest {
    let method: String
    let path: String
    let query: String?
    let headers: [String: String]
    let body: Data?

    var json: [String: Any] {
        guard let body,
              let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return [:] }
        return object
    }
}

/// Answers Migros requests from a test-provided script instead of the network.
private final class MigrosStubProtocol: URLProtocol {
    /// `occurrence` counts how often this very path was requested before.
    nonisolated(unsafe) static var responder: ((StubRequest, Int) -> StubReply)?
    nonisolated(unsafe) private static var entries: [StubRequest] = []
    nonisolated(unsafe) private static let lock = NSLock()

    static func stage(_ responder: @escaping (StubRequest, Int) -> StubReply) {
        lock.lock(); entries = []; MigrosStubProtocol.responder = responder; lock.unlock()
    }

    static var requests: [StubRequest] {
        lock.lock(); defer { lock.unlock() }
        return entries
    }

    static func count(of path: String) -> Int {
        requests.filter { $0.path == path }.count
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url ?? URL(string: "https://www.migros.ch")!
        let entry = StubRequest(
            method: request.httpMethod ?? "GET",
            path: url.path,
            query: url.query,
            headers: request.allHTTPHeaderFields ?? [:],
            body: MigrosStubProtocol.body(of: request)
        )

        MigrosStubProtocol.lock.lock()
        let occurrence = MigrosStubProtocol.entries.filter { $0.path == entry.path }.count
        MigrosStubProtocol.entries.append(entry)
        let reply = MigrosStubProtocol.responder?(entry, occurrence) ?? StubReply(status: 599)
        MigrosStubProtocol.lock.unlock()

        if let error = reply.error {
            client?.urlProtocol(self, didFailWithError: error)
            return
        }
        let response = HTTPURLResponse(
            url: url,
            statusCode: reply.status,
            httpVersion: "HTTP/1.1",
            headerFields: reply.headers
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !reply.body.isEmpty { client?.urlProtocol(self, didLoad: reply.body) }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    /// URLSession moves `httpBody` into a stream before the protocol sees it.
    private static func body(of request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let capacity = 4096
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: capacity)
            guard read > 0 else { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

/// A product-cards answer with one card per uid, in the given order.
private func cardsJSON(for uids: [Int], price: Double = 4.8) -> Data {
    let cards: [[String: Any]] = uids.map { uid in
        [
            "uid": uid,
            "migrosId": "\(uid)",
            "title": "Produkt \(uid)",
            "offer": ["price": ["effectiveValue": price], "quantity": "1 kg"],
            "images": [["url": "https://image.migros.ch/d/mo-custom/v-w-175-h-150/\(uid).jpg{stack}"]],
            "productUrls": "https://www.migros.ch/de/product/\(uid)",
        ]
    }
    return (try? JSONSerialization.data(withJSONObject: cards)) ?? Data()
}

// MARK: - Tests

@MainActor
final class MigrosServiceTests: XCTestCase {

    private let guestBody = Data(#"{"userid":"guest-00000000-0000-0000-0000-000000000000"}"#.utf8)

    override func tearDown() {
        MigrosStubProtocol.stage { _, _ in StubReply(status: 599) }
        super.tearDown()
    }

    private func makeService() -> MigrosService {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MigrosStubProtocol.self]
        return MigrosService(session: URLSession(configuration: configuration)) { true }
    }

    private func makeServiceWithoutConsent() -> MigrosService {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MigrosStubProtocol.self]
        return MigrosService(session: URLSession(configuration: configuration)) { false }
    }

    /// The documented happy path: guest token, autocomplete, product cards.
    ///
    /// Both POSTs answer 415 without a JSON `Content-Type`, as www.migros.ch does live: a service that
    /// stops sending the header has to fail here and not only in the opt-in `MigrosLiveTests`.
    private func stageHappyPath(cards: Data? = nil) {
        let cardsJSON = cards ?? Repo.fixture("migros_product_cards_brokkoli.json")
        let guestBody = self.guestBody
        MigrosStubProtocol.stage { request, _ in
            let isJSON = request.headers["Content-Type"] == MigrosWeb.jsonContentType
            switch request.path {
            case MigrosWeb.guestPath:
                return StubReply(body: guestBody, headers: [MigrosWeb.guestTokenHeader: "token-a"])
            case MigrosWeb.autocompletePath where isJSON:
                return StubReply(body: Repo.fixture("migros_autocomplete_brokkoli.json"))
            case MigrosWeb.productCardsPath where isJSON:
                return StubReply(body: cardsJSON)
            case MigrosWeb.autocompletePath, MigrosWeb.productCardsPath:
                return StubReply(status: 415, body: Data(#"{"status":415,"error":"Unsupported Media Type"}"#.utf8))
            default:
                return StubReply(status: 404)
            }
        }
    }

    private func shuffled(_ cards: Data, seed: UInt64 = 7) -> Data {
        var generator = SeededGenerator(seed: seed)
        guard let array = try? JSONSerialization.jsonObject(with: cards) as? [Any] else { return cards }
        let shuffled = array.shuffled(using: &generator)
        return (try? JSONSerialization.data(withJSONObject: shuffled)) ?? cards
    }

    // MARK: - Flow

    func testSearchRunsGuestTokenAutocompleteAndProductCardsInThatOrder() async throws {
        stageHappyPath()
        let products = try await makeService().search("Broccoli", language: .de)

        XCTAssertEqual(products.count, 5)
        XCTAssertEqual(MigrosStubProtocol.requests.map(\.path), [
            MigrosWeb.guestPath,
            MigrosWeb.autocompletePath,
            MigrosWeb.productCardsPath,
        ])
        XCTAssertEqual(MigrosStubProtocol.requests[0].method, "GET")
        XCTAssertEqual(MigrosStubProtocol.requests[0].query, "authorizationNotRequired=true")
        XCTAssertEqual(MigrosStubProtocol.requests[1].method, "POST")
        XCTAssertEqual(MigrosStubProtocol.requests[2].method, "POST")
    }

    func testRequestsCarryTheBrowserIdentityAndTheGuestToken() async throws {
        stageHappyPath()
        _ = try await makeService().search("Broccoli", language: .fr)

        let autocomplete = MigrosStubProtocol.requests[1]
        XCTAssertEqual(autocomplete.headers["User-Agent"], MigrosWeb.userAgent)
        XCTAssertEqual(autocomplete.headers["Peer-Id"], MigrosWeb.peerID)
        XCTAssertEqual(autocomplete.headers["Migros-Language"], "fr")
        XCTAssertEqual(autocomplete.headers["Accept-Language"], "fr-CH,fr;q=0.9")
        XCTAssertEqual(autocomplete.headers[MigrosWeb.guestTokenHeader], "token-a")
        XCTAssertEqual(autocomplete.headers["Referer"], "https://www.migros.ch/fr/product")

        let cards = MigrosStubProtocol.requests[2]
        XCTAssertEqual(cards.headers[MigrosWeb.guestTokenHeader], "token-a")

        // The guest call has no token yet, but the same identity.
        let guest = MigrosStubProtocol.requests[0]
        XCTAssertNil(guest.headers[MigrosWeb.guestTokenHeader])
        XCTAssertEqual(guest.headers["Migros-Language"], "fr")
    }

    /// www.migros.ch answers 415 Unsupported Media Type to a POST without a JSON `Content-Type`
    /// (seen live 2026-12-02, on both endpoints). The search then fails with `.badResponse`.
    func testBothPostRequestsSendTheJSONContentTypeTheApiDemands() async throws {
        stageHappyPath()
        _ = try await makeService().search("Broccoli", language: .de)

        for path in [MigrosWeb.autocompletePath, MigrosWeb.productCardsPath] {
            let request = try XCTUnwrap(MigrosStubProtocol.requests.first { $0.path == path })
            XCTAssertEqual(request.headers["Content-Type"], MigrosWeb.jsonContentType, "\(path) needs a JSON Content-Type.")
        }
    }

    func testAPostWithoutTheJSONContentTypeFailsAsItDoesLive() async throws {
        // Same endpoints, but the stub refuses anything but a JSON Content-Type: the search must end
        // in `.badResponse` instead of pretending the basket is empty.
        let guestBody = self.guestBody
        MigrosStubProtocol.stage { request, _ in
            switch request.path {
            case MigrosWeb.guestPath:
                return StubReply(body: guestBody, headers: [MigrosWeb.guestTokenHeader: "token-a"])
            case MigrosWeb.autocompletePath, MigrosWeb.productCardsPath:
                return StubReply(status: 415, body: Data(#"{"status":415,"error":"Unsupported Media Type"}"#.utf8))
            default:
                return StubReply(status: 404)
            }
        }
        do {
            _ = try await makeService().search("Broccoli", language: .de)
            XCTFail("A 415 must not produce products.")
        } catch let error as MigrosServiceError {
            XCTAssertEqual(error, .badResponse)
        }
        XCTAssertEqual(MigrosStubProtocol.count(of: MigrosWeb.productCardsPath), 0, "A rejected autocomplete must not be followed by the cards call.")
    }

    func testAcceptLanguageMatchesEveryAppLanguage() {
        XCTAssertEqual(AppLanguage.de.httpAcceptLanguage, "de-CH,de;q=0.9")
        XCTAssertEqual(AppLanguage.fr.httpAcceptLanguage, "fr-CH,fr;q=0.9")
        XCTAssertEqual(AppLanguage.it.httpAcceptLanguage, "it-CH,it;q=0.9")
    }

    func testRequestBodyFollowsTheDocumentedShape() async throws {
        stageHappyPath()
        _ = try await makeService().search("  Broccoli  ", language: .de)

        let autocomplete = MigrosStubProtocol.requests[1].json
        XCTAssertEqual(autocomplete["region"] as? String, "national")
        XCTAssertEqual(autocomplete["searchTerm"] as? String, "Broccoli")
        XCTAssertEqual(autocomplete["algorithm"] as? String, "DEFAULT")

        let cards = MigrosStubProtocol.requests[2].json
        let offerFilter = cards["offerFilter"] as? [String: Any]
        XCTAssertEqual(offerFilter?["storeType"] as? String, "OFFLINE")
        XCTAssertEqual(offerFilter?["region"] as? String, "national")
        XCTAssertNotNil(offerFilter?["ongoingOfferDate"])
        let productFilter = cards["productFilter"] as? [String: Any]
        XCTAssertEqual(
            (productFilter?["uids"] as? [Int]) ?? [],
            [100025235, 100142530, 100170127, 100143175, 100056295]
        )
    }

    // MARK: - Results

    func testProductsKeepTheAutocompleteOrderEvenIfTheCardsComeShuffled() async throws {
        let orderedUIDs = [100025235, 100142530, 100170127, 100143175, 100056295]
        stageHappyPath(cards: shuffled(Repo.fixture("migros_product_cards_brokkoli.json")))
        let products = try await makeService().search("Broccoli", language: .de)
        XCTAssertEqual(products.map(\.uid), orderedUIDs)
    }

    func testProductFieldsComeFromTheFixture() async throws {
        stageHappyPath()
        let products = try await makeService().search("Broccoli", language: .de)

        let first = products[0]
        XCTAssertEqual(first.uid, 100025235)
        XCTAssertEqual(first.migrosId, "275704701000")
        XCTAssertEqual(first.title, "Migros · Broccoli")
        XCTAssertEqual(first.quantity, "1 kg")
        XCTAssertEqual(first.price, 4.8)
        XCTAssertEqual(first.url.absoluteString, "https://www.migros.ch/de/product/275704701000")
        XCTAssertFalse(first.inStoreOnly)
        let image = try XCTUnwrap(first.imageURL?.absoluteString)
        XCTAssertFalse(image.contains("{stack}"))
        XCTAssertTrue(image.contains(MigrosWeb.imageOperation))

        // A card without price and quantity stays usable.
        let bio = try XCTUnwrap(products.first { $0.uid == 100142530 })
        XCTAssertEqual(bio.title, "Broccoli · Bio")
        XCTAssertNil(bio.quantity)
        XCTAssertNil(bio.price)
        XCTAssertTrue(bio.inStoreOnly)
    }

    func testOnlyTheFirstFiveSuggestionsAreLookedUp() async throws {
        MigrosStubProtocol.stage { request, _ in
            switch request.path {
            case MigrosWeb.guestPath:
                return StubReply(headers: [MigrosWeb.guestTokenHeader: "token-a"])
            case MigrosWeb.autocompletePath:
                return StubReply(body: Data(#"{"productIds":[1,2,3,4,5,6,7]}"#.utf8))
            case MigrosWeb.productCardsPath:
                return StubReply(body: Data(#"""
                [{"uid":1,"migrosId":"1","title":"A","productUrls":"https://www.migros.ch/de/product/1"},
                 {"uid":2,"migrosId":"2","title":"B","productUrls":"https://www.migros.ch/de/product/2"},
                 {"uid":3,"migrosId":"3","title":"C","productUrls":"https://www.migros.ch/de/product/3"},
                 {"uid":4,"migrosId":"4","title":"D","productUrls":"https://www.migros.ch/de/product/4"},
                 {"uid":5,"migrosId":"5","title":"E","productUrls":"https://www.migros.ch/de/product/5"},
                 {"uid":6,"migrosId":"6","title":"F","productUrls":"https://www.migros.ch/de/product/6"}]
                """#.utf8))
            default:
                return StubReply(status: 404)
            }
        }
        let products = try await makeService().search("Joghurt", language: .de)

        XCTAssertEqual(MigrosWeb.maxProducts, 5)
        let uids = MigrosStubProtocol.requests[2].json["productFilter"] as? [String: Any]
        XCTAssertEqual((uids?["uids"] as? [Int]) ?? [], [1, 2, 3, 4, 5])
        XCTAssertEqual(products.map(\.uid), [1, 2, 3, 4, 5])
    }

    func testNoSuggestionMeansNoProductsAndNoCardRequest() async throws {
        MigrosStubProtocol.stage { request, _ in
            switch request.path {
            case MigrosWeb.guestPath:
                return StubReply(headers: [MigrosWeb.guestTokenHeader: "token-a"])
            case MigrosWeb.autocompletePath:
                return StubReply(body: Data(#"{"productIds":[]}"#.utf8))
            default:
                return StubReply(status: 599)
            }
        }
        let products = try await makeService().search("Xybclothing", language: .de)
        XCTAssertEqual(products, [])
        XCTAssertEqual(MigrosStubProtocol.count(of: MigrosWeb.autocompletePath), 1)
        XCTAssertEqual(MigrosStubProtocol.count(of: MigrosWeb.productCardsPath), 0)
    }

    func testSuggestionAnswerWithoutProductIdsIsTreatedAsEmpty() async throws {
        MigrosStubProtocol.stage { request, _ in
            switch request.path {
            case MigrosWeb.guestPath:
                return StubReply(headers: [MigrosWeb.guestTokenHeader: "token-a"])
            case MigrosWeb.autocompletePath:
                return StubReply(body: Data(#"{"content":[]}"#.utf8))
            default:
                return StubReply(status: 599)
            }
        }
        let found = try await makeService().search("Nichts", language: .de)
        XCTAssertEqual(found, [])
    }

    // MARK: - Fresh data of known articles

    /// The price refresh of the basket: the articles are already known, so no autocomplete is involved.
    private func stageCards(_ data: Data) {
        let guestBody = self.guestBody
        MigrosStubProtocol.stage { request, _ in
            switch request.path {
            case MigrosWeb.guestPath:
                return StubReply(body: guestBody, headers: [MigrosWeb.guestTokenHeader: "token-a"])
            case MigrosWeb.productCardsPath where request.headers["Content-Type"] == MigrosWeb.jsonContentType:
                return StubReply(body: data)
            default:
                return StubReply(status: 599)
            }
        }
    }

    func testKnownArticlesAreReadWithoutAutocomplete() async throws {
        stageCards(cardsJSON(for: [7, 3]))
        let products = try await makeService().products(forUIDs: [7, 3], language: .de)

        XCTAssertEqual(MigrosStubProtocol.count(of: MigrosWeb.autocompletePath), 0)
        XCTAssertEqual(MigrosStubProtocol.count(of: MigrosWeb.productCardsPath), 1)
        XCTAssertEqual(MigrosStubProtocol.count(of: MigrosWeb.guestPath), 1)
        let body = MigrosStubProtocol.requests.last?.json
        let filter = body?["productFilter"] as? [String: Any]
        XCTAssertEqual(filter?["uids"] as? [Int] ?? [], [7, 3], "The chosen articles must be asked for as they are")
        XCTAssertEqual(products.map(\.uid), [7, 3], "The basket keeps its order even if the cards come shuffled")
        XCTAssertEqual(products.map(\.title), ["Produkt 7", "Produkt 3"])
        XCTAssertEqual(products.first?.price, 4.8, "Without a price the product sheet shows no price")
        XCTAssertNotNil(products.first?.imageURL, "Without an image the basket row shows a placeholder")
    }

    func testRepeatedUIDsAreAskedForOnce() async throws {
        stageCards(cardsJSON(for: [1, 2]))
        _ = try await makeService().products(forUIDs: [1, 2, 1, 1], language: .de)
        let filter = MigrosStubProtocol.requests.last?.json["productFilter"] as? [String: Any]
        XCTAssertEqual(filter?["uids"] as? [Int] ?? [], [1, 2])
    }

    func testManyArticlesAreReadInRequestsOfTheDocumentedSize() async throws {
        let uids = Array(1...45)
        let guestBody = self.guestBody
        MigrosStubProtocol.stage { request, _ in
            switch request.path {
            case MigrosWeb.guestPath:
                return StubReply(body: guestBody, headers: [MigrosWeb.guestTokenHeader: "token-a"])
            case MigrosWeb.productCardsPath:
                // Like the real API: only the articles of this request are answered.
                let filter = request.json["productFilter"] as? [String: Any]
                return StubReply(body: cardsJSON(for: (filter?["uids"] as? [Int]) ?? []))
            default:
                return StubReply(status: 599)
            }
        }
        let products = try await makeService().products(forUIDs: uids, language: .de)

        XCTAssertLessThanOrEqual(MigrosWeb.maxUIDsPerRequest, 45, "The chunk size has to be reachable in a test")
        let sizes = MigrosStubProtocol.requests.filter { $0.path == MigrosWeb.productCardsPath }.map {
            (($0.json["productFilter"] as? [String: Any])?["uids"] as? [Int])?.count ?? 0
        }
        XCTAssertEqual(sizes, [MigrosWeb.maxUIDsPerRequest, 45 - MigrosWeb.maxUIDsPerRequest])
        XCTAssertEqual(products.map(\.uid), uids, "A chunked read must not lose or reorder articles")
    }

    func testAnArticleMigrosDoesNotAnswerIsMissingInsteadOfFailing() async throws {
        stageCards(cardsJSON(for: [7]))
        let products = try await makeService().products(forUIDs: [7, 999], language: .de)
        XCTAssertEqual(products.map(\.uid), [7], "The basket keeps its own data of 999")
    }

    func testNoUIDsMeansNoRequest() async throws {
        stageCards(cardsJSON(for: [1]))
        let products = try await makeService().products(forUIDs: [], language: .de)
        XCTAssertEqual(products, [])
        XCTAssertEqual(MigrosStubProtocol.count(of: MigrosWeb.guestPath), 0)
        XCTAssertEqual(MigrosStubProtocol.count(of: MigrosWeb.productCardsPath), 0)
    }

    func testARefreshedTokenIsAlsoUsedForTheArticleRead() async throws {
        let guestBody = self.guestBody
        let cards = cardsJSON(for: [5])
        MigrosStubProtocol.stage { request, occurrence in
            switch request.path {
            case MigrosWeb.guestPath:
                return StubReply(body: guestBody, headers: [MigrosWeb.guestTokenHeader: "token-\(occurrence + 1)"])
            case MigrosWeb.productCardsPath:
                let accepted = request.headers[MigrosWeb.guestTokenHeader] == "token-2"
                return accepted
                    ? StubReply(body: cards)
                    : StubReply(status: 401, body: Data(#"{"status":401}"#.utf8))
            default:
                return StubReply(status: 599)
            }
        }
        let products = try await makeService().products(forUIDs: [5], language: .de)

        XCTAssertEqual(MigrosStubProtocol.count(of: MigrosWeb.guestPath), 2)
        XCTAssertEqual(products.map(\.uid), [5])
    }

    func testTheArticleReadReportsTheSameErrorsAsASearch() async throws {
        MigrosStubProtocol.stage { request, _ in
            switch request.path {
            case MigrosWeb.guestPath:
                return StubReply(headers: [MigrosWeb.guestTokenHeader: "token-a"])
            case MigrosWeb.productCardsPath:
                return StubReply(status: 403, body: Data(#"{"status":403}"#.utf8))
            default:
                return StubReply(status: 599)
            }
        }
        do {
            _ = try await makeService().products(forUIDs: [1], language: .de)
            XCTFail("Expected .blocked")
        } catch let error as MigrosServiceError {
            XCTAssertEqual(error, .blocked)
        }
    }

    func testTheArticleReadNeedsConsentAndAsksNothingWithoutIt() async throws {
        stageCards(cardsJSON(for: [1]))
        do {
            _ = try await makeServiceWithoutConsent().products(forUIDs: [1], language: .de)
            XCTFail("Expected .noConsent")
        } catch let error as MigrosServiceError {
            XCTAssertEqual(error, .noConsent)
        }
        XCTAssertEqual(MigrosStubProtocol.requests.count, 0)
    }

    // MARK: - Token handling

    func testGuestTokenIsFetchedOnceAndReusedForLaterSearches() async throws {
        stageHappyPath()
        let service = makeService()
        _ = try await service.search("Broccoli", language: .de)
        _ = try await service.search("Milch", language: .de)

        XCTAssertEqual(MigrosStubProtocol.count(of: MigrosWeb.guestPath), 1)
        XCTAssertEqual(MigrosStubProtocol.count(of: MigrosWeb.autocompletePath), 2)
    }

    func testRejectedTokenIsRefreshedExactlyOnce() async throws {
        MigrosStubProtocol.stage { request, occurrence in
            switch request.path {
            case MigrosWeb.guestPath:
                return StubReply(headers: [MigrosWeb.guestTokenHeader: "token-\(occurrence + 1)"])
            case MigrosWeb.autocompletePath:
                guard occurrence == 0 else { return StubReply(body: Repo.fixture("migros_autocomplete_brokkoli.json")) }
                return StubReply(status: 401)
            case MigrosWeb.productCardsPath:
                return StubReply(body: Repo.fixture("migros_product_cards_brokkoli.json"))
            default:
                return StubReply(status: 599)
            }
        }
        let products = try await makeService().search("Broccoli", language: .de)

        XCTAssertEqual(products.count, 5)
        XCTAssertEqual(MigrosStubProtocol.count(of: MigrosWeb.guestPath), 2)
        let tokens = MigrosStubProtocol.requests.compactMap { $0.headers[MigrosWeb.guestTokenHeader] }
        XCTAssertEqual(tokens, ["token-1", "token-2", "token-2"])
    }

    func testSearchFailsAfterOneRefreshStillBeingRejected() async throws {
        MigrosStubProtocol.stage { request, occurrence in
            switch request.path {
            case MigrosWeb.guestPath:
                return StubReply(headers: [MigrosWeb.guestTokenHeader: "token-\(occurrence + 1)"])
            case MigrosWeb.autocompletePath:
                return StubReply(status: 401)
            default:
                return StubReply(status: 599)
            }
        }
        do {
            _ = try await makeService().search("Broccoli", language: .de)
            XCTFail("Expected unauthorized")
        } catch let error as MigrosServiceError {
            XCTAssertEqual(error, .unauthorized)
        }
        // Two attempts, two tokens, no third try.
        XCTAssertEqual(MigrosStubProtocol.count(of: MigrosWeb.guestPath), 2)
        XCTAssertEqual(MigrosStubProtocol.count(of: MigrosWeb.autocompletePath), 2)
    }

    // MARK: - Failure handling

    func testForbiddenAndRateLimitReportBlocked() async throws {
        for status in [403, 429] {
            MigrosStubProtocol.stage { request, _ in
                switch request.path {
                case MigrosWeb.guestPath:
                    return StubReply(status: status)
                default:
                    return StubReply(status: 599)
                }
            }
            do {
                _ = try await makeService().search("Broccoli", language: .de)
                XCTFail("Expected blocked for \(status)")
            } catch let error as MigrosServiceError {
                XCTAssertEqual(error, .blocked, "status \(status)")
            }
        }
    }

    func testBlockedDuringProductSearchAlsoReportsBlocked() async throws {
        MigrosStubProtocol.stage { request, _ in
            switch request.path {
            case MigrosWeb.guestPath:
                return StubReply(headers: [MigrosWeb.guestTokenHeader: "token-a"])
            case MigrosWeb.autocompletePath:
                return StubReply(status: 429)
            default:
                return StubReply(status: 599)
            }
        }
        do {
            _ = try await makeService().search("Broccoli", language: .de)
            XCTFail("Expected blocked")
        } catch let error as MigrosServiceError {
            XCTAssertEqual(error, .blocked)
        }
    }

    func testUnexpectedStatusAndUnusableBodiesAreBadResponses() async throws {
        MigrosStubProtocol.stage { _, _ in StubReply(status: 500) }
        await assertServiceError(.badResponse)

        let guestBody = self.guestBody
        MigrosStubProtocol.stage { request, _ in
            request.path == MigrosWeb.guestPath ? StubReply(body: guestBody) : StubReply(status: 599)
        }
        await assertServiceError(.badResponse)

        MigrosStubProtocol.stage { request, _ in
            switch request.path {
            case MigrosWeb.guestPath:
                return StubReply(headers: [MigrosWeb.guestTokenHeader: "token-a"])
            case MigrosWeb.autocompletePath:
                return StubReply(body: Repo.fixture("migros_autocomplete_brokkoli.json"))
            default:
                return StubReply(body: Data("<html>nope</html>".utf8))
            }
        }
        await assertServiceError(.badResponse)
    }

    private func assertServiceError(
        _ expected: MigrosServiceError,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            _ = try await makeService().search("Broccoli", language: .de)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch let error as MigrosServiceError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("Expected \(expected), got \(error)", file: file, line: line)
        }
    }

    func testTransportFailureReportsOffline() async throws {
        MigrosStubProtocol.stage { _, _ in StubReply(error: URLError(.notConnectedToInternet)) }
        await assertServiceError(.offline)
    }

    // MARK: - Consent

    func testNothingIsRequestedWithoutConsent() async throws {
        MigrosStubProtocol.stage { _, _ in StubReply(status: 599) }
        do {
            _ = try await makeServiceWithoutConsent().search("Broccoli", language: .de)
            XCTFail("Expected noConsent")
        } catch let error as MigrosServiceError {
            XCTAssertEqual(error, .noConsent)
        }
        XCTAssertTrue(MigrosStubProtocol.requests.isEmpty)
    }

    func testBlankItemNamesAreNotSearchedAtAll() async throws {
        stageHappyPath()
        let found = try await makeService().search("   ", language: .de)
        XCTAssertEqual(found, [])
        XCTAssertTrue(MigrosStubProtocol.requests.isEmpty)
    }

    // MARK: - Error texts

    func testEveryErrorHasItsOwnMessageText() {
        XCTAssertEqual(MigrosServiceError.offline.messageKey, .shoppingErrOffline)
        XCTAssertEqual(MigrosServiceError.blocked.messageKey, .shoppingErrBlocked)
        XCTAssertEqual(MigrosServiceError.unauthorized.messageKey, .shoppingErrBadResponse)
        XCTAssertEqual(MigrosServiceError.badResponse.messageKey, .shoppingErrBadResponse)
        XCTAssertEqual(MigrosServiceError.noConsent.messageKey, .shoppingErrBadResponse)
        for key in [L10n.Key.shoppingErrOffline, .shoppingErrBlocked, .shoppingErrBadResponse] {
            for language in AppLanguage.allCases {
                XCTAssertFalse(L10n.text(key, language).isEmpty)
            }
        }
    }

    // MARK: - Mapping helpers

    private func card(uid: Int, migrosId: String?, title: String?, urls: String?) -> MigrosService.ProductCard {
        MigrosService.ProductCard(
            uid: uid,
            migrosId: migrosId,
            title: title,
            offer: nil,
            images: nil,
            productUrls: urls,
            productAvailability: "ONLINE_AND_INSTORE"
        )
    }

    func testIncompleteCardsAreDropped() {
        let valid = card(uid: 1, migrosId: "1", title: "A", urls: "https://www.migros.ch/de/product/1")
        XCTAssertNotNil(MigrosService.product(from: valid))
        XCTAssertNil(MigrosService.product(from: card(uid: 2, migrosId: nil, title: "A", urls: "https://www.migros.ch/de/product/2")))
        XCTAssertNil(MigrosService.product(from: card(uid: 3, migrosId: "", title: "A", urls: "https://www.migros.ch/de/product/3")))
        XCTAssertNil(MigrosService.product(from: card(uid: 4, migrosId: "4", title: nil, urls: "https://www.migros.ch/de/product/4")))
        XCTAssertNil(MigrosService.product(from: card(uid: 5, migrosId: "5", title: "A", urls: nil)))
    }

    func testProductsAreSortedIntoTheSuggestionOrder() {
        let products = [
            ShoppingFixtures.product(uid: 3, title: "C"),
            ShoppingFixtures.product(uid: 1, title: "A"),
            ShoppingFixtures.product(uid: 2, title: "B"),
        ]
        XCTAssertEqual(
            MigrosService.ordered(products, by: [1, 2, 3]).map(\.uid),
            [1, 2, 3]
        )
        // Cards the suggestions do not mention move to the end.
        let unranked = MigrosService.ordered(products, by: [2]).map(\.uid)
        XCTAssertEqual(unranked.first, 2)
        XCTAssertEqual(Set(unranked.dropFirst()), [1, 3])
        // A repeated suggestion must not crash the sort.
        XCTAssertEqual(
            MigrosService.ordered(products, by: [3, 3, 1]).map(\.uid),
            [3, 1, 2]
        )
    }

    func testImageOperationReplacesTheStackPlaceholder() {
        let url = MigrosService.imageURL(
            from: "https://image.migros.ch/d/{stack}/abc/milch.jpg"
        )
        XCTAssertEqual(url?.absoluteString, "https://image.migros.ch/d/\(MigrosWeb.imageOperation)/abc/milch.jpg")
        XCTAssertNil(MigrosService.imageURL(from: "https:// /{stack}/milch.jpg"))
        XCTAssertNil(MigrosService.imageURL(from: ""))
    }

    func testOngoingOfferDateIsTheDocumentedFormat() {
        let date = Date(timeIntervalSince1970: 0)
        let formatted = MigrosService.ongoingOfferDate(now: date)
        XCTAssertTrue(
            formatted.range(of: #"^\d{4}-\d{2}-\d{2}T00:00:00$"#, options: .regularExpression) != nil,
            formatted
        )
    }
}

/// Deterministic shuffle so the test result does not change between runs.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
