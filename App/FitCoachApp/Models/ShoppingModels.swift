import Foundation

/// One entry of the app-wide shopping basket (docs/shopping-basket-spec.md, section 5).
/// An item is what the user wants to buy; `product` is the Migros article they chose for it.
struct ShoppingItem: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    var isBought: Bool
    /// ids of the food plans this item came from; empty for hand-written items.
    var sourcePlanIDs: [String]
    var product: MigrosProduct?

    init(
        id: String,
        name: String,
        isBought: Bool = false,
        sourcePlanIDs: [String] = [],
        product: MigrosProduct? = nil
    ) {
        self.id = id
        self.name = name
        self.isBought = isBought
        self.sourcePlanIDs = sourcePlanIDs
        self.product = product
    }

    /// Comparison key of an item name: two names that normalize to the same key
    /// are the same shopping item.
    static func normalized(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func sameName(_ lhs: String, _ rhs: String) -> Bool {
        normalized(lhs) == normalized(rhs)
    }
}

/// A Migros article returned by the product search (docs/shopping-basket-spec.md, section 2.3).
struct MigrosProduct: Codable, Hashable, Identifiable {
    let uid: Int
    let migrosId: String
    let title: String
    let quantity: String?
    /// CHF; nil when the API sends no price for this article.
    let price: Double?
    /// Product image with the `{stack}` placeholder already replaced.
    let imageURL: URL?
    /// Product page in the Migros site.
    let url: URL
    let inStoreOnly: Bool

    var id: Int { uid }
}

/// Price text of a Migros article, e.g. `CHF 3.40`. Migros prices are always CHF, so the format is
/// fixed instead of following the locale.
enum ShoppingFormat {
    static func price(_ price: Double) -> String {
        String(format: "CHF %.2f", price)
    }
}
