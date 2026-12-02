import Foundation
import Combine

/// The two switches of the shopping section in Settings. Consent is off by default: nothing talks
/// to Migros until the user allows it. Automatic search is on by default, so a basket fills itself
/// with pictures and prices (spec R9); a switch the user turned off stays off.
@MainActor
final class ShoppingSettings: ObservableObject {
    /// Nested so the keys are readable outside the main actor.
    enum Keys {
        static let searchConsent = "shopping.searchConsent"
        static let autoSearch = "shopping.autoSearch"
    }

    /// Allows contacting the Migros product search at all.
    @Published var searchConsent: Bool {
        didSet { defaults.set(searchConsent, forKey: Keys.searchConsent) }
    }

    /// Searches products automatically for basket items that have no article yet (needs `searchConsent`).
    @Published var autoSearch: Bool {
        didSet { defaults.set(autoSearch, forKey: Keys.autoSearch) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.searchConsent = defaults.bool(forKey: Keys.searchConsent)
        // On first launch the key is absent, and the default is on; an explicit off must survive.
        self.autoSearch = defaults.object(forKey: Keys.autoSearch) == nil
            || defaults.bool(forKey: Keys.autoSearch)
    }
}
