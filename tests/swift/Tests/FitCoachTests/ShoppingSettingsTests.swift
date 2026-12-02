import XCTest
@testable import FitCoachCore

@MainActor
final class ShoppingSettingsTests: XCTestCase {

    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        suiteName = "ShoppingSettingsTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    /// Consent stays the opt-in; automatic search is on from the first launch, so a basket fills
    /// itself with picture and price (spec R9).
    func testConsentDefaultsToOffAndAutomaticSearchDefaultsToOn() {
        let settings = ShoppingSettings(defaults: defaults)
        XCTAssertFalse(settings.searchConsent)
        XCTAssertTrue(settings.autoSearch)
    }

    func testAutomaticSearchTurnedOffStaysOffAfterARestart() {
        let first = ShoppingSettings(defaults: defaults)
        first.autoSearch = false

        let restarted = ShoppingSettings(defaults: defaults)
        XCTAssertFalse(restarted.autoSearch, "The default must not overwrite an explicit off")
    }

    /// The key names come from the spec (§6 and R6); `MigrosService`'s default consent check
    /// reads the first one, so a rename here must stay deliberate.
    func testSwitchesAreStoredUnderTheDocumentedKeys() {
        let settings = ShoppingSettings(defaults: defaults)
        settings.searchConsent = true
        settings.autoSearch = true

        XCTAssertEqual(ShoppingSettings.Keys.searchConsent, "shopping.searchConsent")
        XCTAssertEqual(ShoppingSettings.Keys.autoSearch, "shopping.autoSearch")
        XCTAssertTrue(defaults.bool(forKey: "shopping.searchConsent"))
        XCTAssertTrue(defaults.bool(forKey: "shopping.autoSearch"))
    }

    func testSwitchesSurviveARestart() {
        let first = ShoppingSettings(defaults: defaults)
        first.searchConsent = true
        first.autoSearch = true

        let restarted = ShoppingSettings(defaults: defaults)
        XCTAssertTrue(restarted.searchConsent)
        XCTAssertTrue(restarted.autoSearch)
    }

    func testTurningConsentOffIsStoredAndKeepsTheOtherSwitch() {
        let first = ShoppingSettings(defaults: defaults)
        first.searchConsent = true
        first.autoSearch = true
        first.searchConsent = false

        let restarted = ShoppingSettings(defaults: defaults)
        XCTAssertFalse(restarted.searchConsent)
        XCTAssertTrue(restarted.autoSearch)
    }
}
