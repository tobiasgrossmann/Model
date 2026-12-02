import Foundation
import Combine

/// Product search state of one basket item.
enum ProductSearchState: Equatable {
    case idle
    case searching
    case results([MigrosProduct])
    case noResults
    case failed(MigrosServiceError)
}

/// State of the price refresh of the chosen articles. Only one refresh runs at a time.
enum PriceRefreshState: Equatable {
    case idle
    case updating
    case failed(MigrosServiceError)
}

/// State of the "add plan ingredients" action. Only one extraction runs at a time.
enum ExtractionState: Equatable {
    case idle
    /// The shared model is loaded before the first chunk is read.
    case loadingModel
    /// Chunk `current` of `total` is being read by the model.
    case reading(current: Int, total: Int)
    /// The model is writing the ingredient list of chunk `current` of `total`.
    case generating(current: Int, total: Int)
    case added(Int)
    case failed(ExtractionFailure)
}

enum ExtractionFailure: Equatable {
    /// No model to read the plan with (missing model file or build without llama.cpp).
    case noModel
    /// The model answer could not be read as an ingredient list.
    case notRead
}

/// Drives the shopping tab: per-item Migros searches and plan extraction.
/// All network work and all model work is started here, so the rules about
/// concurrent searches, consent and the single extraction are testable.
@MainActor
final class ShoppingViewModel: ObservableObject {
    /// Prices are read as current for this long before the view asks again.
    static let priceRefreshInterval: TimeInterval = 15 * 60

    /// Search state per item id.
    @Published private(set) var states: [String: ProductSearchState] = [:]
    @Published private(set) var extraction = ExtractionState.idle
    @Published private(set) var isExtracting = false
    @Published private(set) var priceRefresh = PriceRefreshState.idle
    /// Set when an action needs the user's consent first; the view shows the dialog.
    @Published var pendingConsentItemID: String?

    private let store: ShoppingStore
    private let settings: ShoppingSettings
    private let searcher: ProductSearching
    private let engineProvider: @MainActor () -> (any ModelEngine)?
    private let isChatBusy: @MainActor () -> Bool
    private let promptProvider: (AppLanguage) -> String?

    private var searchTasks: [String: Task<Void, Never>] = [:]
    private var searchGenerations: [String: Int] = [:]
    /// Items waiting for the sequential automatic search.
    private var autoQueue: [String] = []
    /// Items the automatic search already asked about in this app run, so opening the tab again does
    /// not repeat a call Migros already answered with nothing or with an error.
    private var autoAttempted: Set<String> = []
    private var autoTask: Task<Void, Never>?
    private var autoItemID: String?
    private var extractionTask: Task<Void, Never>?
    /// Chunk the running extraction is at; used to label model progress.
    private var extractionChunk = (current: 1, total: 1)
    private var priceTask: Task<Void, Never>?
    /// When the prices were last read successfully; in memory only.
    private var lastPriceRefresh: Date?

    init(
        store: ShoppingStore,
        settings: ShoppingSettings,
        searcher: ProductSearching,
        engineProvider: @escaping @MainActor () -> (any ModelEngine)? = { nil },
        isChatBusy: @escaping @MainActor () -> Bool = { false },
        promptProvider: @escaping (AppLanguage) -> String? = IngredientPromptProvider.prompt(for:)
    ) {
        self.store = store
        self.settings = settings
        self.searcher = searcher
        self.engineProvider = engineProvider
        self.isChatBusy = isChatBusy
        self.promptProvider = promptProvider
    }

    func state(for itemID: String) -> ProductSearchState {
        states[itemID] ?? .idle
    }

    // MARK: - Basket edits

    func addItem(_ name: String) {
        guard let item = store.add(name: name) else { return }
        autoSearch([item.id])
    }

    /// Renaming invalidates the products found for the old name.
    func rename(itemID: String, to name: String) {
        store.rename(id: itemID, to: name)
        cancelSearch(itemID)
        states[itemID] = .idle
        autoSearch([itemID])
    }

    func toggleBought(id: String) { store.toggleBought(id: id) }

    func delete(itemID: String) {
        cancelSearch(itemID)
        autoQueue.removeAll { $0 == itemID }
        autoAttempted.remove(itemID)
        states.removeValue(forKey: itemID)
        store.delete(id: itemID)
    }

    func clearBought() {
        for item in store.bought {
            cancelSearch(item.id)
            autoQueue.removeAll { $0 == item.id }
            autoAttempted.remove(item.id)
            states.removeValue(forKey: item.id)
        }
        store.clearBought()
    }

    func clearAll() {
        stopAutoSearch()
        for itemID in states.keys { cancelSearch(itemID) }
        states = [:]
        autoAttempted.removeAll()
        store.clearAll()
    }

    // MARK: - Product search

    /// Gives every basket item without an article its first Migros hit, so picture and price are in
    /// the row without another tap. Called when the Shopping tab opens; items already searched in this
    /// app run are skipped unless the caller forces it (pull to refresh).
    func fillMissingProducts(force: Bool = false) {
        guard settings.searchConsent else { return }
        if force { autoAttempted.removeAll() }
        let missing = store.items.compactMap { item -> String? in
            guard item.product == nil, searchTasks[item.id] == nil else { return nil }
            return item.id
        }
        autoSearch(missing.filter { force || !autoAttempted.contains($0) })
    }

    /// Searches Migros for one item. A search already running for that item is cancelled.
    func searchProducts(for itemID: String) {
        guard let item = store.items.first(where: { $0.id == itemID }) else { return }
        guard settings.searchConsent else {
            pendingConsentItemID = itemID
            return
        }
        stopAutoSearch(of: itemID)
        cancelSearch(itemID)
        let generation = nextGeneration(for: itemID)
        let term = item.name
        searchTasks[itemID] = Task { await self.search(itemID: itemID, term: term, generation: generation) }
    }

    func choose(_ product: MigrosProduct, for itemID: String) {
        store.setProduct(product, for: itemID)
    }

    /// The first hit becomes the article of an item that has none, so its image, price and link are
    /// visible without another tap. An article the user picked in the list is never replaced.
    private func attach(_ product: MigrosProduct, to itemID: String) {
        guard let item = store.items.first(where: { $0.id == itemID }), item.product == nil else { return }
        store.setProduct(product, for: itemID)
    }

    /// The user allowed Migros requests in the consent dialog: store it and retry.
    func grantConsent() {
        settings.searchConsent = true
        let itemID = pendingConsentItemID
        pendingConsentItemID = nil
        if let itemID { searchProducts(for: itemID) }
    }

    func declineConsent() {
        pendingConsentItemID = nil
    }

    private func search(itemID: String, term: String, generation: Int) async {
        // A task cancelled before it first ran must not set `.searching` (rename/delete/clear).
        guard owns(itemID, generation), !Task.isCancelled else { return }
        states[itemID] = .searching
        do {
            let products = try await searcher.search(term, language: .current)
            guard owns(itemID, generation), !Task.isCancelled else { return }
            states[itemID] = products.isEmpty ? .noResults : .results(products)
            if let first = products.first { attach(first, to: itemID) }
        } catch is CancellationError {
            // A newer search took over; it reports its own state.
        } catch let error as MigrosServiceError {
            guard owns(itemID, generation), !Task.isCancelled else { return }
            states[itemID] = .failed(error)
        } catch {
            guard owns(itemID, generation), !Task.isCancelled else { return }
            states[itemID] = .failed(.badResponse)
        }
    }

    /// Sequential search of new basket items when "search automatically" is on.
    private func autoSearch(_ itemIDs: [String]) {
        guard settings.autoSearch, settings.searchConsent else { return }
        autoAttempted.formUnion(itemIDs)
        for itemID in itemIDs where !autoQueue.contains(itemID) && autoItemID != itemID {
            autoQueue.append(itemID)
        }
        runNextAutoSearch()
    }

    private func runNextAutoSearch() {
        guard autoTask == nil else { return }
        while let itemID = autoQueue.first {
            autoQueue.removeFirst()
            guard let item = store.items.first(where: { $0.id == itemID }), item.product == nil else { continue }
            let generation = nextGeneration(for: itemID)
            autoItemID = itemID
            autoTask = Task { [weak self] in
                guard let self else { return }
                await self.search(itemID: itemID, term: item.name, generation: generation)
                // A cancelled task leaves the queue to whoever cancelled it.
                guard !Task.isCancelled, self.autoItemID == itemID else { return }
                self.autoTask = nil
                self.autoItemID = nil
                self.runNextAutoSearch()
            }
            return
        }
    }

    private func stopAutoSearch() {
        autoQueue.removeAll()
        autoTask?.cancel()
        autoTask = nil
        autoItemID = nil
    }

    /// Drops the queued and running automatic search of one item; the others continue.
    private func stopAutoSearch(of itemID: String) {
        autoQueue.removeAll { $0 == itemID }
        guard autoItemID == itemID else { return }
        autoTask?.cancel()
        autoTask = nil
        autoItemID = nil
        // The cancelled task leaves the queue to this call; without it the rest would wait forever.
        runNextAutoSearch()
    }

    private func cancelSearch(_ itemID: String) {
        searchTasks[itemID]?.cancel()
        searchTasks.removeValue(forKey: itemID)
        // Bumping the generation makes a late answer of the cancelled task irrelevant.
        _ = nextGeneration(for: itemID)
    }

    private func nextGeneration(for itemID: String) -> Int {
        let generation = (searchGenerations[itemID] ?? 0) + 1
        searchGenerations[itemID] = generation
        return generation
    }

    private func owns(_ itemID: String, _ generation: Int) -> Bool {
        searchGenerations[itemID] == generation
    }

    // MARK: - Price refresh

    /// Reads the current price, image and link of every chosen article in as few Migros calls as possible.
    /// Nothing happens without consent, without chosen articles, while a refresh already runs, or before
    /// `priceRefreshInterval` has passed since the last success; `force` ignores that last rule.
    /// The returned task is nil when the refresh was skipped, so pull-to-refresh can end right away.
    @discardableResult
    func refreshPrices(force: Bool = false) -> Task<Void, Never>? {
        guard settings.searchConsent, priceTask == nil else { return nil }
        let uids = store.chosenUIDs
        guard !uids.isEmpty else { return nil }
        if !force, let last = lastPriceRefresh,
           Date().timeIntervalSince(last) < Self.priceRefreshInterval { return nil }

        let task = Task { [weak self] in
            guard let self else { return }
            self.priceRefresh = .updating
            do {
                let latest = try await self.searcher.products(forUIDs: uids, language: .current)
                guard !Task.isCancelled else { return self.finishPriceRefresh() }
                // An article Migros no longer answers keeps the data the basket already has.
                latest.forEach { self.store.updateProduct($0) }
                self.lastPriceRefresh = Date()
                self.finishPriceRefresh()
            } catch is CancellationError {
                self.finishPriceRefresh()
            } catch let error as MigrosServiceError {
                self.finishPriceRefresh(error)
            } catch {
                self.finishPriceRefresh(.badResponse)
            }
        }
        priceTask = task
        return task
    }

    private func finishPriceRefresh(_ failure: MigrosServiceError? = nil) {
        priceTask = nil
        priceRefresh = failure.map(PriceRefreshState.failed) ?? .idle
    }

    /// A refresh is possible when the user allowed Migros requests and the basket has chosen articles.
    var canRefreshPrices: Bool { settings.searchConsent && !store.chosenUIDs.isEmpty }

    // MARK: - Plan extraction

    /// Reads the ingredients of `plan` with the on-device model and merges them into the basket.
    func extractIngredients(from plan: FoodPlan) {
        guard !isExtracting, !isChatBusy() else { return }
        guard let engine = engineProvider() else {
            extraction = .failed(.noModel)
            return
        }
        let language = AppLanguage.current
        let total = IngredientExtractor.chunked(plan.days, size: IngredientExtractor.daysPerRequest).count
        extraction = .reading(current: 1, total: total)

        let extractor = IngredientExtractor(engine: engine, promptProvider: promptProvider)
        extractionChunk = (1, total)
        isExtracting = true
        extractionTask = Task { [weak self] in
            guard let self else { return }
            do {
                let names = try await extractor.extract(
                    from: plan,
                    language: language,
                    onChunk: { current, total in
                        guard self.isExtracting else { return }
                        self.extractionChunk = (current, total)
                        self.extraction = .reading(current: current, total: total)
                    },
                    progress: Self.makeProgressHandler(for: self)
                )
                guard self.isExtracting else { return }
                self.finishExtraction()
                let added = self.store.merge(names: names, sourcePlanID: plan.id)
                self.extraction = .added(added.count)
                self.autoSearch(added)
            } catch is CancellationError {
                self.finishExtraction()
                self.extraction = .idle
            } catch IngredientExtractionError.promptMissing,
                     IngredientExtractionError.parseFailed,
                     IngredientExtractionError.emptyResult {
                self.finishExtraction()
                self.extraction = .failed(.notRead)
            } catch let error as ModelEngineError {
                self.finishExtraction()
                switch error {
                case .modelNotFound: self.extraction = .failed(.noModel)
                default: self.extraction = .failed(.notRead)
                }
            } catch {
                self.finishExtraction()
                self.extraction = .failed(.notRead)
            }
        }
    }

    /// The engine reports progress on its own queue; updates go to the main actor in order.
    private static func makeProgressHandler(for viewModel: ShoppingViewModel) -> @Sendable (GenerationProgress) -> Void {
        { [weak viewModel] progress in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    viewModel?.apply(progress)
                }
            }
        }
    }

    private func apply(_ progress: GenerationProgress) {
        guard isExtracting else { return }
        switch progress {
        case .loadingModel:
            extraction = .loadingModel
        case .readingPrompt, .generating:
            extraction = .generating(current: extractionChunk.current, total: extractionChunk.total)
        }
    }

    private func finishExtraction() {
        extractionTask = nil
        isExtracting = false
    }

    func cancelExtraction() {
        extractionTask?.cancel()
        extractionTask = nil
        isExtracting = false
        extraction = .idle
    }

    /// Clears a finished extraction message (e.g. when the plan view disappears).
    func resetExtractionStatus() {
        guard !isExtracting else { return }
        extraction = .idle
    }
}
