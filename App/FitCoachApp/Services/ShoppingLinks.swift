import Foundation

/// The links the shopping list offers (docs/shopping-basket-spec.md, requirement 5).
enum ShoppingLinks {
    static let host = "www.migros.ch"

    /// Product page of a chosen article, in the app language. Returns nil when the API
    /// link does not point to www.migros.ch; such a link is never offered.
    static func productURL(_ product: MigrosProduct, language: AppLanguage) -> URL? {
        guard var components = URLComponents(url: product.url, resolvingAgainstBaseURL: false),
              components.host?.lowercased() == host else { return nil }
        components.scheme = "https"
        var segments = components.path.split(separator: "/").map(String.init)
        if !segments.isEmpty, AppLanguage(rawValue: segments[0]) != nil {
            segments[0] = language.rawValue
        }
        components.path = "/" + segments.joined(separator: "/")
        return components.url
    }

    /// Migros site search for an item name; used for items without a chosen article.
    static func searchURL(for name: String, language: AppLanguage) -> URL? {
        let query = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/\(language.rawValue)/search"
        components.queryItems = [URLQueryItem(name: "query", value: query)]
        return components.url
    }
}
