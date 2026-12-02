import Foundation
import XCTest
@testable import FitCoachCore

@MainActor
final class ShoppingViewModelTests: XCTestCase {

    private var directory: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShoppingViewModelTests-\(UUID().uuidString)", isDirectory: true)
        suiteName = "ShoppingViewModelTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
        defaults.removePersistentDomain(forName: suiteName)
    }

    // MARK: - Helpers

    private struct Harness {
        let store: ShoppingStore
        let settings: ShoppingSettings
        let viewModel: ShoppingViewModel
    }

    private func harness(
        consent: Bool = true,
        autoSearch: Bool = false,
        searcher: FakeSearcher = FakeSearcher(),
        engine: StubEngine? = nil,
        chatBusy: Bool = false,
        prompt: String? = "SYS"
    ) -> Harness {
        let store = ShoppingStore(storageDirectory: directory)
        let settings = ShoppingSettings(defaults: defaults)
        settings.searchConsent = consent
        settings.autoSearch = autoSearch
        let viewModel = ShoppingViewModel(
            store: store,
            settings: settings,
            searcher: searcher,
            engineProvider: { engine },
            isChatBusy: { chatBusy },
            promptProvider: { _ in prompt }
        )
        return Harness(store: store, settings: settings, viewModel: viewModel)
    }

    private func products(_ titles: String..., term: String) -> FakeSearcher {
        FakeSearcher(productsByTerm: [
            term: titles.enumerated().map { ShoppingFixtures.product(uid: $0.offset + 1, title: $0.element) }
        ])
    }

    // MARK: - Consent

    func testSearchWithoutConsentOpensTheDialogInsteadOfRequesting() {
        let searcher = FakeSearcher(fallback: [ShoppingFixtures.product(uid: 1)])
        let harness = harness(consent: false, searcher: searcher)
        let item = harness.store.add(name: "Milch")!

        harness.viewModel.searchProducts(for: item.id)

        XCTAssertEqual(harness.viewModel.pendingConsentItemID, item.id)
        XCTAssertEqual(harness.viewModel.state(for: item.id), .idle)
        XCTAssertTrue(searcher.calls.isEmpty)
    }

    func testGrantingConsentStoresTheSwitchAndRunsTheInterruptedSearch() async throws {
        let searcher = FakeSearcher(fallback: [ShoppingFixtures.product(uid: 1, title: "Migrosmilch")])
        let harness = harness(consent: false, searcher: searcher)
        let item = harness.store.add(name: "Milch")!
        harness.viewModel.searchProducts(for: item.id)

        harness.viewModel.grantConsent()

        XCTAssertTrue(harness.settings.searchConsent)
        XCTAssertNil(harness.viewModel.pendingConsentItemID)
        try await waitUntil("the search of the consented item finishes") {
            harness.viewModel.state(for: item.id) == .results([
                ShoppingFixtures.product(uid: 1, title: "Migrosmilch")
            ])
        }
        XCTAssertEqual(searcher.calls.map(\.term), ["Milch"])
    }

    func testDecliningConsentRequestsNothing() {
        let searcher = FakeSearcher(fallback: [ShoppingFixtures.product(uid: 1)])
        let harness = harness(consent: false, searcher: searcher)
        let item = harness.store.add(name: "Milch")!
        harness.viewModel.searchProducts(for: item.id)

        harness.viewModel.declineConsent()

        XCTAssertNil(harness.viewModel.pendingConsentItemID)
        XCTAssertFalse(harness.settings.searchConsent)
        XCTAssertTrue(searcher.calls.isEmpty)
    }

    // MARK: - Search state

    func testSuccessfulSearchPublishesTheProducts() async throws {
        let searcher = products("Migrosmilch", "H-Milch", term: "Milch")
        let harness = harness(searcher: searcher)
        let item = harness.store.add(name: "Milch")!

        harness.viewModel.searchProducts(for: item.id)
        try await waitUntil("results") { harness.viewModel.state(for: item.id).isResults }

        guard case .results(let found) = harness.viewModel.state(for: item.id) else {
            XCTFail("Expected results"); return
        }
        XCTAssertEqual(found.map(\.title), ["Migrosmilch", "H-Milch"])
        XCTAssertEqual(searcher.calls.count, 1)
    }

    func testSearchWithoutProductsPublishesNoResults() async throws {
        let harness = harness(searcher: FakeSearcher(fallback: []))
        let item = harness.store.add(name: "Xybclothing")!

        harness.viewModel.searchProducts(for: item.id)
        try await waitUntil("noResults") { harness.viewModel.state(for: item.id) == .noResults }
    }

    func testFailedSearchPublishesTheServiceError() async throws {
        let harness = harness(searcher: FakeSearcher(error: MigrosServiceError.blocked))
        let item = harness.store.add(name: "Milch")!

        harness.viewModel.searchProducts(for: item.id)
        try await waitUntil("blocked") { harness.viewModel.state(for: item.id) == .failed(.blocked) }
    }

    func testUnexpectedSearchFailureBecomesABadResponse() async throws {
        struct Boom: Error {}
        let harness = harness(searcher: FakeSearcher(error: Boom()))
        let item = harness.store.add(name: "Milch")!

        harness.viewModel.searchProducts(for: item.id)
        try await waitUntil("badResponse") { harness.viewModel.state(for: item.id) == .failed(.badResponse) }
    }

    func testSearchOfAnUnknownItemIsIgnored() {
        let searcher = FakeSearcher()
        let harness = harness(searcher: searcher)
        harness.viewModel.searchProducts(for: "item-nope")
        XCTAssertEqual(harness.viewModel.state(for: "item-nope"), .idle)
        XCTAssertTrue(searcher.calls.isEmpty)
    }

    func testChooseStoresTheProductForTheItem() {
        let harness = harness()
        let item = harness.store.add(name: "Milch")!
        let chosen = ShoppingFixtures.product(uid: 42, title: "Migrosmilch")

        harness.viewModel.choose(chosen, for: item.id)

        XCTAssertEqual(harness.store.items[0].product, chosen)
    }

    func testToggleBoughtForwardsToTheStore() {
        let harness = harness()
        let item = harness.store.add(name: "Milch")!
        harness.viewModel.toggleBought(id: item.id)
        XCTAssertEqual(harness.store.bought.map(\.id), [item.id])
    }

    // MARK: - Cancelling and invalidating

    func testRenameCancelsARunningSearchAndResetsTheState() async throws {
        let gate = Gate()
        let searcher = FakeSearcher(fallback: [ShoppingFixtures.product(uid: 1)], gate: gate)
        let harness = harness(searcher: searcher)
        let item = harness.store.add(name: "Milch")!

        harness.viewModel.searchProducts(for: item.id)
        try await waitUntil("the first search is running") { searcher.calls.count == 1 }
        XCTAssertEqual(harness.viewModel.state(for: item.id), .searching)

        harness.viewModel.rename(itemID: item.id, to: "H-Milch")
        XCTAssertEqual(harness.viewModel.state(for: item.id), .idle)

        gate.open()
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(harness.viewModel.state(for: item.id), .idle, "A cancelled answer must not come back")
        XCTAssertEqual(harness.store.items[0].name, "H-Milch")
    }

    func testDeleteDropsTheItemAndItsSearchState() async throws {
        let harness = harness(searcher: products("A", term: "Milch"))
        let item = harness.store.add(name: "Milch")!
        harness.viewModel.searchProducts(for: item.id)
        try await waitUntil("results") { harness.viewModel.state(for: item.id).isResults }

        harness.viewModel.delete(itemID: item.id)

        XCTAssertTrue(harness.store.items.isEmpty)
        XCTAssertEqual(harness.viewModel.state(for: item.id), .idle)
    }

    func testClearingTheBasketDropsEverySearchState() async throws {
        let searcher = FakeSearcher(fallback: [ShoppingFixtures.product(uid: 1, title: "A")])
        let harness = harness(searcher: searcher)
        let kept = harness.store.add(name: "Milch")!
        let bought = harness.store.add(name: "Brot")!
        harness.store.toggleBought(id: bought.id)
        harness.viewModel.searchProducts(for: kept.id)
        harness.viewModel.searchProducts(for: bought.id)
        try await waitUntil("both searches finished") {
            harness.viewModel.state(for: kept.id).isResults
                && harness.viewModel.state(for: bought.id).isResults
        }

        harness.viewModel.clearBought()
        XCTAssertEqual(harness.viewModel.state(for: bought.id), .idle)
        XCTAssertEqual(harness.viewModel.state(for: kept.id).isResults, true)

        harness.viewModel.clearAll()
        XCTAssertTrue(harness.store.isEmpty)
        XCTAssertEqual(harness.viewModel.state(for: kept.id), .idle)
    }

    // MARK: - Automatic search

    func testNewItemsAreSearchedAutomaticallyWhenBothSwitchesAreOn() async throws {
        let searcher = products("Migrosmilch", term: "Milch")
        let harness = harness(autoSearch: true, searcher: searcher)

        harness.viewModel.addItem("Milch")

        let id = harness.store.items[0].id
        try await waitUntil("the automatic search finished") {
            harness.viewModel.state(for: id).isResults
        }
        XCTAssertEqual(searcher.calls.map(\.term), ["Milch"])
    }

    func testAutomaticSearchStaysOffUnlessBothSwitchesAreOn() {
        let searcher = FakeSearcher(fallback: [ShoppingFixtures.product(uid: 1)])
        let autoOnConsentOff = harness(consent: false, autoSearch: true, searcher: searcher)
        autoOnConsentOff.viewModel.addItem("Milch")
        XCTAssertTrue(searcher.calls.isEmpty)
        XCTAssertNil(autoOnConsentOff.viewModel.pendingConsentItemID, "Adding an item must not open the dialog")

        let autoOff = harness(consent: true, autoSearch: false, searcher: searcher)
        autoOff.viewModel.addItem("Brot")
        XCTAssertTrue(searcher.calls.isEmpty)
    }

    func testAutomaticSearchWorksOffOneItemAtATime() async throws {
        let gate = Gate()
        let searcher = FakeSearcher(fallback: [ShoppingFixtures.product(uid: 1)], gate: gate)
        let harness = harness(autoSearch: true, searcher: searcher)

        harness.viewModel.addItem("Milch")
        harness.viewModel.addItem("Brot")

        try await waitUntil("the first item is searched") { searcher.calls.count == 1 }
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(searcher.calls.count, 1, "The second item must wait for the first")

        gate.open()
        try await waitUntil("both items are searched") { searcher.calls.count == 2 }
        XCTAssertEqual(searcher.calls.map(\.term), ["Milch", "Brot"])
    }

    /// Cancelling the item the automatic queue is working on must not strand the items behind it.
    func testManualSearchOfTheRunningAutomaticItemKeepsTheQueueMoving() async throws {
        let gate = Gate()
        let searcher = FakeSearcher(fallback: [ShoppingFixtures.product(uid: 1)], gate: gate)
        let harness = harness(autoSearch: true, searcher: searcher)

        harness.viewModel.addItem("Milch")
        harness.viewModel.addItem("Brot")
        harness.viewModel.addItem("Eier")
        let milkID = try XCTUnwrap(harness.store.items.first(where: { $0.name == "Milch" })?.id)

        try await waitUntil("the first item is searched") { searcher.calls.count == 1 }
        harness.viewModel.searchProducts(for: milkID)
        gate.open()

        try await waitUntil("every item ends up searched") { searcher.calls.count == 4 }
        XCTAssertEqual(searcher.calls.map(\.term).sorted(), ["Brot", "Eier", "Milch", "Milch"])
        try await waitUntil("the interrupted item gets its products") {
            harness.viewModel.state(for: milkID).isResults
        }
    }

    // MARK: - Picture and price of every item (R9)

    /// Items put into the store directly have never been searched; opening the tab must fix that.
    func testOpeningTheTabSearchesEveryItemWithoutAnArticle() async throws {
        let searcher = FakeSearcher(productsByTerm: [
            "Milch": [ShoppingFixtures.product(uid: 1, title: "Migrosmilch", price: 2.25)],
            "Brot": [ShoppingFixtures.product(uid: 2, title: "Vollkornbrot", price: 3.40)],
        ])
        let harness = harness(autoSearch: true, searcher: searcher)
        let milk = harness.store.add(name: "Milch")!
        let bread = harness.store.add(name: "Brot")!

        harness.viewModel.fillMissingProducts()

        try await waitUntil("every item has an article") {
            harness.store.items.allSatisfy { $0.product != nil }
        }
        XCTAssertEqual(searcher.calls.map(\.term), ["Milch", "Brot"])
        XCTAssertEqual(harness.store.items.first { $0.id == milk.id }?.product?.title, "Migrosmilch")
        XCTAssertEqual(harness.store.items.first { $0.id == bread.id }?.product?.price, 3.40)
    }

    func testTheTabPassLeavesItemsAloneThatAlreadyHaveAnArticle() async throws {
        let searcher = FakeSearcher(productsByTerm: ["Brot": [ShoppingFixtures.product(uid: 7, title: "Vollkornbrot")]])
        let harness = harness(autoSearch: true, searcher: searcher)
        let milk = harness.store.add(name: "Milch")!
        harness.store.add(name: "Brot")
        harness.viewModel.choose(ShoppingFixtures.product(uid: 99, title: "Meine Milch"), for: milk.id)

        harness.viewModel.fillMissingProducts()
        try await waitUntil("the item without an article is searched") { searcher.calls.count == 1 }
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(searcher.calls.map(\.term), ["Brot"], "A row that already has an article is not searched")
        XCTAssertEqual(harness.store.items.first { $0.id == milk.id }?.product?.uid, 99)
    }

    func testTheTabPassRequestsNothingWithoutConsent() {
        let searcher = FakeSearcher(fallback: [ShoppingFixtures.product(uid: 1)])
        let harness = harness(consent: false, autoSearch: true, searcher: searcher)
        harness.store.add(name: "Milch")

        harness.viewModel.fillMissingProducts()

        XCTAssertTrue(searcher.calls.isEmpty)
        XCTAssertNil(harness.viewModel.pendingConsentItemID, "Opening the tab must not open the dialog")
    }

    /// Migros answers some terms with nothing; the tab must not ask the same question on every visit.
    func testTheTabPassAsksAboutATriedItemAgainOnlyWhenForced() async throws {
        let searcher = FakeSearcher(productsByTerm: [:])
        let harness = harness(autoSearch: true, searcher: searcher)
        harness.store.add(name: "Zitronen-Dressing")

        harness.viewModel.fillMissingProducts()
        try await waitUntil("the item was searched") { searcher.calls.count == 1 }

        harness.viewModel.fillMissingProducts()
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(searcher.calls.count, 1, "An item Migros answered with nothing is not asked again")

        harness.viewModel.fillMissingProducts(force: true)
        try await waitUntil("the forced pass asks again") { searcher.calls.count == 2 }
    }

    func testTheTabPassWorksOffOneItemAtATime() async throws {
        let gate = Gate()
        let searcher = FakeSearcher(fallback: [ShoppingFixtures.product(uid: 1)], gate: gate)
        let harness = harness(autoSearch: true, searcher: searcher)
        harness.store.add(name: "Milch")
        harness.store.add(name: "Brot")

        harness.viewModel.fillMissingProducts()
        try await waitUntil("the first item is searched") { searcher.calls.count == 1 }
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(searcher.calls.count, 1, "The second item waits for the first")

        gate.open()
        try await waitUntil("both items are searched") { searcher.calls.count == 2 }
    }

    /// With nothing but consent set, a new item already gets its picture and price.
    func testANewItemIsSearchedWithoutTurningAnySwitchOn() async throws {
        let searcher = products("Migrosmilch", term: "Milch")
        let store = ShoppingStore(storageDirectory: directory)
        let settings = ShoppingSettings(defaults: defaults)
        settings.searchConsent = true
        let viewModel = ShoppingViewModel(store: store, settings: settings, searcher: searcher)

        viewModel.addItem("Milch")

        try await waitUntil("the new item is searched by itself") { searcher.calls.count == 1 }
        XCTAssertEqual(store.items.first?.product?.title, "Migrosmilch")
    }

    // MARK: - Delete button (R10)

    /// The row's trash button calls this path; a search that is still running must not bring the item
    /// or its answer back.
    func testDeletingAnItemWhileItsAutomaticSearchRunsKeepsItDeleted() async throws {
        let gate = Gate()
        let searcher = FakeSearcher(fallback: [ShoppingFixtures.product(uid: 1)], gate: gate)
        let harness = harness(autoSearch: true, searcher: searcher)
        let milk = harness.store.add(name: "Milch")!
        harness.store.add(name: "Brot")

        harness.viewModel.fillMissingProducts()
        try await waitUntil("the first item is searched") { searcher.calls.count == 1 }

        harness.viewModel.delete(itemID: milk.id)
        gate.open()

        try await waitUntil("the other item is searched") { searcher.calls.count == 2 }
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(harness.store.items.map(\.name), ["Brot"])
        XCTAssertEqual(harness.viewModel.state(for: milk.id), .idle, "A deleted item has no search state")
    }

    // MARK: - Extraction


    func testExtractionMergesIngredientsIntoTheBasket() async throws {
        let engine = StubEngine(replies: [ShoppingFixtures.ingredients(["Milch", "Banane", "salat"])])
        let harness = harness(engine: engine)
        let plan = ShoppingFixtures.foodPlan(id: "food-7", days: 3)

        harness.viewModel.extractIngredients(from: plan)

        try await waitUntil("the extraction finished") { harness.viewModel.extraction == .added(2) }
        XCTAssertFalse(harness.viewModel.isExtracting)
        XCTAssertEqual(harness.store.items.map(\.name), ["Milch", "Banane"])
        XCTAssertEqual(harness.store.items.flatMap(\.sourcePlanIDs), ["food-7", "food-7"])
        XCTAssertEqual(engine.calls.count, 1)
    }

    func testExtractionOfKnownIngredientsAddsNothingNew() async throws {
        let engine = StubEngine(replies: [ShoppingFixtures.ingredients(["Milch"])])
        let harness = harness(engine: engine)
        harness.store.add(name: "Milch")

        harness.viewModel.extractIngredients(from: ShoppingFixtures.foodPlan(days: 2))

        try await waitUntil("the extraction finished") { harness.viewModel.extraction == .added(0) }
        XCTAssertEqual(harness.store.items.count, 1)
    }

    func testExtractionDoesNotRunWhileTheChatIsBusy() {
        let engine = StubEngine(replies: [ShoppingFixtures.ingredients(["Milch"])])
        let harness = harness(engine: engine, chatBusy: true)

        harness.viewModel.extractIngredients(from: ShoppingFixtures.foodPlan(days: 2))

        XCTAssertEqual(harness.viewModel.extraction, .idle)
        XCTAssertFalse(harness.viewModel.isExtracting)
        XCTAssertTrue(engine.calls.isEmpty)
    }

    func testExtractionWithoutAModelReportsNoModel() {
        let harness = harness(engine: nil)
        harness.viewModel.extractIngredients(from: ShoppingFixtures.foodPlan(days: 2))
        XCTAssertEqual(harness.viewModel.extraction, .failed(.noModel))
    }

    func testExtractionWithAnUnreadableAnswerReportsNotRead() async throws {
        let engine = StubEngine(replies: ["Deine Zutaten sind Milch und Banane."])
        let harness = harness(engine: engine)

        harness.viewModel.extractIngredients(from: ShoppingFixtures.foodPlan(days: 2))

        try await waitUntil("the extraction failed") { harness.viewModel.extraction == .failed(.notRead) }
        XCTAssertTrue(harness.store.items.isEmpty)
    }

    func testExtractionWithoutAPromptReportsNotRead() async throws {
        let engine = StubEngine(replies: [ShoppingFixtures.ingredients(["Milch"])])
        let harness = harness(engine: engine, prompt: nil)

        harness.viewModel.extractIngredients(from: ShoppingFixtures.foodPlan(days: 2))

        try await waitUntil("the extraction failed") { harness.viewModel.extraction == .failed(.notRead) }
        XCTAssertTrue(engine.calls.isEmpty)
    }

    func testMissingModelFileDuringExtractionReportsNoModel() async throws {
        let engine = StubEngine(error: ModelEngineError.modelNotFound("coach.gguf"))
        let harness = harness(engine: engine)

        harness.viewModel.extractIngredients(from: ShoppingFixtures.foodPlan(days: 2))

        try await waitUntil("the extraction failed") { harness.viewModel.extraction == .failed(.noModel) }
        XCTAssertFalse(harness.viewModel.isExtracting)
    }

    func testOnlyOneExtractionRunsAtATime() async throws {
        let gate = Gate()
        let engine = StubEngine(replies: [ShoppingFixtures.ingredients(["Milch"])], gate: gate)
        let harness = harness(engine: engine)
        let plan = ShoppingFixtures.foodPlan(days: 2)

        harness.viewModel.extractIngredients(from: plan)
        try await waitUntil("the extraction is running") { engine.calls.count == 1 }
        XCTAssertTrue(harness.viewModel.isExtracting)

        harness.viewModel.extractIngredients(from: plan)
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(engine.calls.count, 1, "A second extraction must wait for the first to finish")

        gate.open()
        try await waitUntil("the first extraction finished") { harness.viewModel.extraction == .added(1) }
    }

    func testCancelExtractionClearsTheStatusAndDiscardsTheAnswer() async throws {
        let gate = Gate()
        let engine = StubEngine(replies: [ShoppingFixtures.ingredients(["Milch"])], gate: gate)
        let harness = harness(engine: engine)

        harness.viewModel.extractIngredients(from: ShoppingFixtures.foodPlan(days: 2))
        try await waitUntil("progress is shown") { harness.viewModel.extraction == .reading(current: 1, total: 1) }

        harness.viewModel.cancelExtraction()

        XCTAssertEqual(harness.viewModel.extraction, .idle)
        XCTAssertFalse(harness.viewModel.isExtracting)
        gate.open()
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(harness.store.items.isEmpty, "A cancelled extraction must not fill the basket")
        XCTAssertEqual(harness.viewModel.extraction, .idle)
    }

    func testExtractionShowsTheModelStagesLikeTheChatDoes() async throws {
        let gate = Gate()
        let engine = StubEngine(
            replies: [ShoppingFixtures.ingredients(["Milch"])],
            gate: gate,
            progressEvents: [
                .loadingModel,
                .generating(text: "{\"items\": [\"Milch\"]}", tokens: 12, tokensPerSecond: 8),
            ]
        )
        let harness = harness(engine: engine)

        harness.viewModel.extractIngredients(from: ShoppingFixtures.foodPlan(days: 2))

        try await waitUntil("the model reports that it is generating") {
            guard case .generating(let current, let total) = harness.viewModel.extraction else { return false }
            return current == 1 && total == 1
        }
        XCTAssertTrue(engine.calls[0].forwardsProgress)

        gate.open()
        try await waitUntil("the extraction finished") { harness.viewModel.extraction == .added(1) }
    }

    func testResetStatusClearsAFinishedMessageButNotARunningOne() async throws {
        let gate = Gate()
        let engine = StubEngine(replies: [ShoppingFixtures.ingredients(["Milch"])], gate: gate)
        let harness = harness(engine: engine)

        harness.viewModel.extractIngredients(from: ShoppingFixtures.foodPlan(days: 2))
        try await waitUntil("progress is shown") { harness.viewModel.extraction == .reading(current: 1, total: 1) }
        harness.viewModel.resetExtractionStatus()
        XCTAssertEqual(harness.viewModel.extraction, .reading(current: 1, total: 1))

        gate.open()
        try await waitUntil("the extraction finished") { harness.viewModel.extraction == .added(1) }
        harness.viewModel.resetExtractionStatus()
        XCTAssertEqual(harness.viewModel.extraction, .idle)
    }

    func testExtractionSearchesTheNewItemsWhenAutoSearchIsOn() async throws {
        let searcher = FakeSearcher(fallback: [ShoppingFixtures.product(uid: 1, title: "Migrosmilch")])
        let engine = StubEngine(replies: [ShoppingFixtures.ingredients(["Milch"])])
        let harness = harness(autoSearch: true, searcher: searcher, engine: engine)

        harness.viewModel.extractIngredients(from: ShoppingFixtures.foodPlan(days: 2))

        try await waitUntil("the new item was searched") { searcher.calls.map(\.term) == ["Milch"] }
    }

    // MARK: - The article an item shows

    /// Image, price and link of a row come from the article of the item, so the top hit is attached
    /// without asking the user first (docs/shopping-basket-spec.md, requirement 5).
    func testASuccessfulSearchSetsTheTopArticleOfTheItem() async throws {
        let searcher = products("Migrosmilch", "H-Milch", term: "Milch")
        let harness = harness(searcher: searcher)
        let item = harness.store.add(name: "Milch")!

        harness.viewModel.searchProducts(for: item.id)

        try await waitUntil("the item has an article") { harness.store.items[0].product != nil }
        XCTAssertEqual(harness.store.items[0].product?.uid, 1, "The first hit is the one shown")
    }

    func testTheAutomaticSearchAlsoSetsTheArticle() async throws {
        let searcher = products("Migrosmilch", term: "Milch")
        let harness = harness(autoSearch: true, searcher: searcher)

        harness.viewModel.addItem("Milch")

        try await waitUntil("the automatic search attached its top article") { harness.store.items[0].product != nil }
        XCTAssertEqual(harness.store.items[0].product?.title, "Migrosmilch")
    }

    func testANewSearchNeverReplacesAnArticleTheUserChose() async throws {
        let searcher = products("Migrosmilch", "H-Milch", term: "Milch")
        let harness = harness(searcher: searcher)
        let item = harness.store.add(name: "Milch")!
        let chosen = ShoppingFixtures.product(uid: 77, title: "Buuremilch")
        harness.viewModel.choose(chosen, for: item.id)

        harness.viewModel.searchProducts(for: item.id)

        try await waitUntil("the search finished") { harness.viewModel.state(for: item.id).isResults }
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(harness.store.items[0].product, chosen, "A chosen article is the user's decision")
    }

    func testRenamingSearchesTheNewItemNameWhenAutoSearchIsOn() async throws {
        let searcher = FakeSearcher(productsByTerm: [
            "Milch": [ShoppingFixtures.product(uid: 1, title: "Migrosmilch")],
            "Hafermilch": [ShoppingFixtures.product(uid: 2, title: "Haferdrink")],
        ])
        let harness = harness(autoSearch: true, searcher: searcher)
        harness.viewModel.addItem("Milch")
        let id = harness.store.items[0].id
        try await waitUntil("the first article is attached") { harness.store.items[0].product?.uid == 1 }

        harness.viewModel.rename(itemID: id, to: "Hafermilch")

        try await waitUntil("the new name is searched and shown") { harness.store.items[0].product?.uid == 2 }
        XCTAssertEqual(searcher.calls.map(\.term), ["Milch", "Hafermilch"])
    }

    // MARK: - Current price, image and link of the chosen articles

    private func refresh(_ viewModel: ShoppingViewModel, force: Bool = false) async {
        if let task = viewModel.refreshPrices(force: force) { await task.value }
    }

    func testRefreshReadsTheChosenArticlesAndUpdatesTheirPrice() async throws {
        let searcher = FakeSearcher(productsByUID: [
            1: ShoppingFixtures.product(uid: 1, title: "Migrosmilch", price: 2.45)
        ])
        let harness = harness(searcher: searcher)
        let item = harness.store.add(name: "Milch")!
        harness.viewModel.choose(ShoppingFixtures.product(uid: 1, title: "Migrosmilch", price: 1.95), for: item.id)

        await refresh(harness.viewModel, force: true)

        XCTAssertEqual(harness.store.items[0].product?.price, 2.45, "The row shows the current price")
        XCTAssertEqual(searcher.batchCalls.map(\.uids), [[1]])
        XCTAssertEqual(searcher.batchCalls.first?.language, .current)
        XCTAssertEqual(harness.viewModel.priceRefresh, .idle)
        XCTAssertTrue(harness.viewModel.canRefreshPrices)
    }

    func testRefreshAsksForEveryChosenArticleOnceInBasketOrder() async throws {
        let searcher = FakeSearcher(productsByUID: [
            5: ShoppingFixtures.product(uid: 5),
            7: ShoppingFixtures.product(uid: 7),
        ])
        let harness = harness(searcher: searcher)
        for name in ["Milch", "Brot", "Milch"] {
            let item = harness.store.add(name: name)!
            let uid = name == "Brot" ? 7 : 5
            harness.viewModel.choose(ShoppingFixtures.product(uid: uid), for: item.id)
        }

        await refresh(harness.viewModel, force: true)

        XCTAssertEqual(searcher.batchCalls.count, 1, "One call reads the whole basket")
        XCTAssertEqual(searcher.batchCalls.first?.uids, [5, 7])
    }

    func testRefreshIsSkippedWithoutConsent() async throws {
        let searcher = FakeSearcher(productsByUID: [1: ShoppingFixtures.product(uid: 1)])
        let harness = harness(consent: false, searcher: searcher)
        let item = harness.store.add(name: "Milch")!
        harness.viewModel.choose(ShoppingFixtures.product(uid: 1), for: item.id)

        XCTAssertFalse(harness.viewModel.canRefreshPrices)
        await refresh(harness.viewModel, force: true)

        XCTAssertTrue(searcher.batchCalls.isEmpty)
        XCTAssertEqual(harness.viewModel.priceRefresh, .idle, "A skipped refresh is not a failure")
    }

    func testRefreshIsSkippedWhileNothingIsChosen() async throws {
        let searcher = FakeSearcher(productsByUID: [1: ShoppingFixtures.product(uid: 1)])
        let harness = harness(searcher: searcher)
        harness.viewModel.addItem("Milch")

        XCTAssertFalse(harness.viewModel.canRefreshPrices)
        await refresh(harness.viewModel, force: true)

        XCTAssertTrue(searcher.batchCalls.isEmpty)
    }

    func testRefreshRunsOncePerIntervalAndImmediatelyWhenForced() async throws {
        let searcher = FakeSearcher(productsByUID: [1: ShoppingFixtures.product(uid: 1, price: 2.45)])
        let harness = harness(searcher: searcher)
        let item = harness.store.add(name: "Milch")!
        harness.viewModel.choose(ShoppingFixtures.product(uid: 1, price: 1.95), for: item.id)

        await refresh(harness.viewModel)
        await refresh(harness.viewModel)
        XCTAssertEqual(searcher.batchCalls.count, 1, "The basket is not read again within the interval")

        await refresh(harness.viewModel, force: true)
        XCTAssertEqual(searcher.batchCalls.count, 2, "Pull-to-refresh always reads again")

        XCTAssertEqual(
            ShoppingViewModel.priceRefreshInterval,
            15 * 60,
            "The spec promises prices are read again after a quarter of an hour at the latest"
        )
    }

    func testAFailedRefreshKeepsTheStoredArticleAndSaysWhy() async throws {
        let searcher = FakeSearcher(productsByUID: [:], batchError: MigrosServiceError.blocked)
        let harness = harness(searcher: searcher)
        let item = harness.store.add(name: "Milch")!
        harness.viewModel.choose(ShoppingFixtures.product(uid: 1, title: "Migrosmilch", price: 1.95), for: item.id)

        await refresh(harness.viewModel, force: true)

        XCTAssertEqual(harness.store.items[0].product?.price, 1.95, "The last known price stays visible")
        XCTAssertEqual(harness.viewModel.priceRefresh, .failed(.blocked))
    }

    func testAnArticleMigrosNoLongerAnswersKeepsItsData() async throws {
        let searcher = FakeSearcher(productsByUID: [:])
        let harness = harness(searcher: searcher)
        let item = harness.store.add(name: "Milch")!
        harness.viewModel.choose(ShoppingFixtures.product(uid: 1, title: "Migrosmilch", price: 1.95), for: item.id)

        await refresh(harness.viewModel, force: true)

        XCTAssertEqual(harness.store.items[0].product?.title, "Migrosmilch")
        XCTAssertEqual(harness.viewModel.priceRefresh, .idle, "An answer without the article is not an error")
    }

    func testRefreshIsShownAsUpdatingWhileItRuns() async throws {
        let gate = Gate()
        let searcher = FakeSearcher(productsByUID: [1: ShoppingFixtures.product(uid: 1)], batchGate: gate)
        let harness = harness(searcher: searcher)
        let item = harness.store.add(name: "Milch")!
        harness.viewModel.choose(ShoppingFixtures.product(uid: 1), for: item.id)

        let task = harness.viewModel.refreshPrices(force: true)
        XCTAssertNotNil(task)
        try await waitUntil("the refresh is reported as running") { harness.viewModel.priceRefresh == .updating }

        gate.open()
        await task?.value
        XCTAssertEqual(harness.viewModel.priceRefresh, .idle)
    }

    func testOnlyOneRefreshRunsAtATime() async throws {
        let gate = Gate()
        let searcher = FakeSearcher(productsByUID: [1: ShoppingFixtures.product(uid: 1)], batchGate: gate)
        let harness = harness(searcher: searcher)
        let item = harness.store.add(name: "Milch")!
        harness.viewModel.choose(ShoppingFixtures.product(uid: 1), for: item.id)

        let first = harness.viewModel.refreshPrices(force: true)
        XCTAssertNotNil(first)
        try await waitUntil("the running refresh reached Migros") { searcher.batchCalls.count == 1 }
        XCTAssertNil(harness.viewModel.refreshPrices(force: true), "A second call while one runs is dropped")
        XCTAssertEqual(searcher.batchCalls.count, 1)

        gate.open()
        await first?.value
        XCTAssertEqual(harness.viewModel.priceRefresh, .idle)
    }
}

private extension ProductSearchState {
    var isResults: Bool {
        if case .results = self { return true }
        return false
    }
}
