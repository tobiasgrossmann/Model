import Foundation

/// Searches Migros articles for a shopping item name.
protocol ProductSearching {
    func search(_ term: String, language: AppLanguage) async throws -> [MigrosProduct]

    /// Fresh data of already known articles, in the order of `uids`.
    /// An article Migros does not answer is missing from the result, so the caller keeps what it has.
    func products(forUIDs uids: [Int], language: AppLanguage) async throws -> [MigrosProduct]
}

enum MigrosServiceError: Error, Equatable {
    /// No network connection or the request did not get through.
    case offline
    /// Migros answered 403 or 429.
    case blocked
    /// The guest token stayed rejected after one refresh.
    case unauthorized
    /// Unexpected HTTP status or body.
    case badResponse
    /// The user has not allowed product searches.
    case noConsent
}

extension MigrosServiceError {
    /// Text shown for a failed search; `.noConsent` normally opens the consent dialog instead.
    var messageKey: L10n.Key {
        switch self {
        case .offline: .shoppingErrOffline
        case .blocked: .shoppingErrBlocked
        case .unauthorized, .badResponse, .noConsent: .shoppingErrBadResponse
        }
    }
}

/// Endpoints and browser identity of the Migros web API (docs/shopping-basket-spec.md, section 2).
enum MigrosWeb {
    static let baseURL = URL(string: "https://www.migros.ch")!
    static let userAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"
    static let peerID = "website-js-1308.0.0"
    static let guestTokenHeader = "leshopch"
    /// Migros answers 415 Unsupported Media Type to a POST without it (seen live 2026-12-02).
    static let jsonContentType = "application/json"
    static let requestTimeout: TimeInterval = 10
    /// Replaces the `{stack}` placeholder in image URLs (175x150 web crop).
    static let imageOperation = "mo-custom/v-w-175-h-150"

    static let guestPath = "/authentication/public/v1/api/guest"
    static let autocompletePath = "/product-display/public/v1/autocomplete"
    static let productCardsPath = "/product-display/public/v4/product-cards"

    static let maxProducts = 5
    /// One product-cards call answers every uid it is given (verified live 2026-12-02: 60 of 60),
    /// so a basket is read back in as few calls as this allows.
    static let maxUIDsPerRequest = 40
}

/// Talks to the Migros web API the same way the migros.ch website does:
/// guest token, then autocomplete, then product cards.
@MainActor
final class MigrosService: ProductSearching {
    private let session: URLSession
    private let hasConsent: @Sendable () -> Bool
    /// Guest token, kept in memory only and reused until a call answers 401.
    private var cachedToken: String?

    /// `hasConsent` is injectable for tests; the app reads the settings switch.
    init(
        session: URLSession = MigrosService.defaultSession(),
        hasConsent: @escaping @Sendable () -> Bool = {
            UserDefaults.standard.bool(forKey: ShoppingSettings.Keys.searchConsent)
        }
    ) {
        self.session = session
        self.hasConsent = hasConsent
    }

    private nonisolated static func defaultSession() -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = MigrosWeb.requestTimeout
        configuration.timeoutIntervalForResource = 120
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration)
    }

    func search(_ term: String, language: AppLanguage) async throws -> [MigrosProduct] {
        guard hasConsent() else { throw MigrosServiceError.noConsent }
        let query = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }

        var guest = try await token(language: language)
        do {
            return try await products(matching: query, language: language, token: guest)
        } catch MigrosServiceError.unauthorized {
            // Exactly one token refresh, then give up.
            guest = try await token(language: language, refreshing: true)
            return try await products(matching: query, language: language, token: guest)
        }
    }

    // MARK: - Prices of known articles

    func products(forUIDs uids: [Int], language: AppLanguage) async throws -> [MigrosProduct] {
        guard hasConsent() else { throw MigrosServiceError.noConsent }
        let wanted = Self.unique(uids)
        guard !wanted.isEmpty else { return [] }

        var guest = try await token(language: language)
        do {
            return try await cards(for: wanted, language: language, token: guest)
        } catch MigrosServiceError.unauthorized {
            guest = try await token(language: language, refreshing: true)
            return try await cards(for: wanted, language: language, token: guest)
        }
    }

    private func cards(for uids: [Int], language: AppLanguage, token: String) async throws -> [MigrosProduct] {
        var found: [MigrosProduct] = []
        for start in stride(from: 0, to: uids.count, by: MigrosWeb.maxUIDsPerRequest) {
            let chunk = Array(uids[start..<min(start + MigrosWeb.maxUIDsPerRequest, uids.count)])
            found.append(contentsOf: try await productCards(uids: chunk, language: language, token: token))
        }
        return Self.ordered(found, by: uids)
    }

    /// Keeps the first position of a repeated uid, so one article is asked for once.
    static func unique(_ uids: [Int]) -> [Int] {
        var seen = Set<Int>()
        return uids.filter { seen.insert($0).inserted }
    }

    // MARK: - Steps 2 and 3

    private func products(
        matching query: String,
        language: AppLanguage,
        token: String
    ) async throws -> [MigrosProduct] {
        let uids = try await autocompleteUIDs(matching: query, language: language, token: token)
        guard !uids.isEmpty else { return [] }
        let cards = try await productCards(uids: uids, language: language, token: token)
        // Extra cards beyond the requested uids stay out of the app.
        return Self.ordered(cards.filter { uids.contains($0.uid) }, by: uids)
    }

    private func autocompleteUIDs(
        matching query: String,
        language: AppLanguage,
        token: String
    ) async throws -> [Int] {
        var request = request(path: MigrosWeb.autocompletePath, language: language, token: token)
        request.httpMethod = "POST"
        request.setValue(MigrosWeb.jsonContentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(
            withJSONObject: [
                "region": "national",
                "searchTerm": query,
                "algorithm": "DEFAULT",
            ]
        )
        let data = try await data(for: request)
        let response = (try? JSONDecoder().decode(AutocompleteResponse.self, from: data))
            ?? AutocompleteResponse(productIds: nil)
        return Array((response.productIds ?? []).prefix(MigrosWeb.maxProducts))
    }

    private func productCards(
        uids: [Int],
        language: AppLanguage,
        token: String
    ) async throws -> [MigrosProduct] {
        var request = request(path: MigrosWeb.productCardsPath, language: language, token: token)
        request.httpMethod = "POST"
        request.setValue(MigrosWeb.jsonContentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(
            ProductCardsRequest(
                offerFilter: .init(
                    storeType: "OFFLINE",
                    region: "national",
                    ongoingOfferDate: Self.ongoingOfferDate()
                ),
                productFilter: .init(uids: uids)
            )
        )
        let data = try await data(for: request)
        guard let cards = try? JSONDecoder().decode([ProductCard].self, from: data) else {
            throw MigrosServiceError.badResponse
        }
        return cards.compactMap(Self.product(from:))
    }

    // MARK: - Step 1: guest token

    private func token(language: AppLanguage, refreshing: Bool = false) async throws -> String {
        if let cachedToken, !refreshing { return cachedToken }
        let token = try await guestToken(language: language)
        cachedToken = token
        return token
    }

    private func guestToken(language: AppLanguage) async throws -> String {
        let request = request(
            path: "\(MigrosWeb.guestPath)?authorizationNotRequired=true",
            language: language,
            token: nil
        )
        let result = try await response(for: request)
        guard let header = result.header, !header.isEmpty else {
            throw MigrosServiceError.badResponse
        }
        return header
    }

    // MARK: - HTTP

    private func request(path: String, language: AppLanguage, token: String?) -> URLRequest {
        var request = URLRequest(url: URL(string: path, relativeTo: MigrosWeb.baseURL)!)
        request.timeoutInterval = MigrosWeb.requestTimeout
        request.setValue(MigrosWeb.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        request.setValue(language.httpAcceptLanguage, forHTTPHeaderField: "Accept-Language")
        request.setValue(language.rawValue, forHTTPHeaderField: "Migros-Language")
        request.setValue(MigrosWeb.peerID, forHTTPHeaderField: "Peer-Id")
        request.setValue(
            "https://www.migros.ch/\(language.rawValue)/product",
            forHTTPHeaderField: "Referer"
        )
        request.setValue("same-site", forHTTPHeaderField: "Sec-Fetch-Site")
        request.setValue("cors", forHTTPHeaderField: "Sec-Fetch-Mode")
        request.setValue("no-cors", forHTTPHeaderField: "Sec-Fetch-Dest")
        if let token {
            request.setValue(token, forHTTPHeaderField: MigrosWeb.guestTokenHeader)
        }
        return request
    }

    private func response(for request: URLRequest) async throws -> (status: Int, data: Data, header: String?) {
        do {
            let (body, urlResponse) = try await session.data(for: request)
            guard let http = urlResponse as? HTTPURLResponse else {
                throw MigrosServiceError.badResponse
            }
            switch http.statusCode {
            case 200...299:
                let token = http.value(forHTTPHeaderField: MigrosWeb.guestTokenHeader)
                return (http.statusCode, body, token)
            case 401:
                throw MigrosServiceError.unauthorized
            case 403, 429:
                throw MigrosServiceError.blocked
            default:
                throw MigrosServiceError.badResponse
            }
        } catch let error as MigrosServiceError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw MigrosServiceError.offline
        }
    }

    private func data(for request: URLRequest) async throws -> Data {
        try await response(for: request).data
    }

    // MARK: - Mapping

    /// The API answers in arbitrary order; the app keeps the autocomplete order.
    static func ordered(_ products: [MigrosProduct], by uids: [Int]) -> [MigrosProduct] {
        // The remote list may repeat a uid; the first position wins.
        let rank = Dictionary(uids.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        return products.sorted {
            (rank[$0.uid] ?? Int.max) < (rank[$1.uid] ?? Int.max)
        }
    }

    /// Drops cards without `migrosId`, `title` or `productUrls` (spec section 6).
    static func product(from card: ProductCard) -> MigrosProduct? {
        guard let migrosId = card.migrosId, !migrosId.isEmpty else { return nil }
        guard let title = card.title, !title.isEmpty else { return nil }
        guard let urlString = card.productUrls,
              let url = URL(string: urlString) else { return nil }

        return MigrosProduct(
            uid: card.uid,
            migrosId: migrosId,
            title: title,
            quantity: card.offer?.quantity,
            price: card.offer?.price?.effectiveValue,
            imageURL: card.images?.first?.url.flatMap(Self.imageURL(from:)),
            url: url,
            inStoreOnly: card.productAvailability == "INSTORE_ONLY"
        )
    }

    static func imageURL(from template: String) -> URL? {
        URL(string: template.replacingOccurrences(of: "{stack}", with: MigrosWeb.imageOperation))
    }

    static func ongoingOfferDate(now: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd'T'00:00:00"
        return formatter.string(from: now)
    }

    // MARK: - Wire format

    struct AutocompleteResponse: Decodable {
        let productIds: [Int]?
    }

    struct ProductCardsRequest: Encodable {
        struct OfferFilter: Encodable {
            let storeType: String
            let region: String
            let ongoingOfferDate: String
        }
        struct ProductFilter: Encodable {
            let uids: [Int]
        }
        let offerFilter: OfferFilter
        let productFilter: ProductFilter
    }

    struct ProductCard: Decodable {
        struct Image: Decodable {
            let url: String?
        }
        struct Price: Decodable {
            let effectiveValue: Double?
        }
        struct Offer: Decodable {
            let quantity: String?
            let price: Price?
        }
        let uid: Int
        let migrosId: String?
        let title: String?
        let offer: Offer?
        let images: [Image]?
        let productUrls: String?
        let productAvailability: String?
    }
}

extension AppLanguage {
    /// Value for the `Accept-Language` header of the Migros calls.
    var httpAcceptLanguage: String {
        switch self {
        case .de: return "de-CH,de;q=0.9"
        case .fr: return "fr-CH,fr;q=0.9"
        case .it: return "it-CH,it;q=0.9"
        }
    }
}
