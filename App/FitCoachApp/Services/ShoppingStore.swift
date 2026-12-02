import Foundation
import Combine

/// Holds the one shopping basket of the app and persists it to `shopping-list.json`.
/// All mutation is done here; views and the extraction only call these methods.
@MainActor
final class ShoppingStore: ObservableObject {
    @Published private(set) var items: [ShoppingItem] = []

    static let fileName = "shopping-list.json"

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let storageDirectory: URL
    /// Keeps ids unique when several items are created in the same second.
    private var sequence = 0

    /// `storageDirectory` is injectable for tests; the app uses Application Support.
    init(storageDirectory: URL? = nil) {
        self.storageDirectory = storageDirectory ?? Self.defaultStorageDirectory
        load()
    }

    // MARK: - Adding

    /// Adds a hand-written item. Returns nil when the name is only whitespace.
    @discardableResult
    func add(name: String, sourcePlanID: String? = nil) -> ShoppingItem? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let item = ShoppingItem(
            id: newID(),
            name: trimmed,
            sourcePlanIDs: sourcePlanID.map { [$0] } ?? []
        )
        items.append(item)
        persistItems()
        return item
    }

    /// Mingles extracted ingredient names into the basket: an item with the same name
    /// (case- and whitespace-insensitive) is not added again, it only learns about the
    /// additional source plan. Returns the ids of the newly created items.
    @discardableResult
    func merge(names: [String], sourcePlanID: String) -> [String] {
        var addedIDs: [String] = []
        for rawName in names {
            let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            if let index = items.firstIndex(where: { ShoppingItem.sameName($0.name, name) }) {
                if !items[index].sourcePlanIDs.contains(sourcePlanID) {
                    items[index].sourcePlanIDs.append(sourcePlanID)
                }
                continue
            }
            let item = ShoppingItem(id: newID(), name: name, sourcePlanIDs: [sourcePlanID])
            items.append(item)
            addedIDs.append(item.id)
        }
        persistItems()
        return addedIDs
    }

    // MARK: - Changing

    /// Renames an item and drops the product chosen for the old name. Unknown ids are ignored.
    func rename(id: String, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = index(of: id) else { return }
        guard items[index].name != trimmed else { return }
        items[index].name = trimmed
        items[index].product = nil
        persistItems()
    }

    func toggleBought(id: String) {
        guard let index = index(of: id) else { return }
        items[index].isBought.toggle()
        persistItems()
    }

    func setProduct(_ product: MigrosProduct, for id: String) {
        guard let index = index(of: id) else { return }
        guard items[index].product != product else { return }
        items[index].product = product
        persistItems()
    }

    /// Replaces a chosen article with its fresh data (price, image) in every item that chose it;
    /// unknown uids are ignored.
    func updateProduct(_ product: MigrosProduct) {
        var changed = false
        for index in items.indices where items[index].product?.uid == product.uid && items[index].product != product {
            items[index].product = product
            changed = true
        }
        if changed { persistItems() }
    }

    // MARK: - Removing

    func delete(id: String) {
        guard items.contains(where: { $0.id == id }) else { return }
        items.removeAll { $0.id == id }
        persistItems()
    }

    func clearBought() {
        guard items.contains(where: \.isBought) else { return }
        items.removeAll { $0.isBought }
        persistItems()
    }

    func clearAll() {
        guard !items.isEmpty else { return }
        items.removeAll()
        persistItems()
    }

    // MARK: - Queries

    var toBuy: [ShoppingItem] { items.filter { !$0.isBought } }
    var bought: [ShoppingItem] { items.filter { $0.isBought } }
    var isEmpty: Bool { items.isEmpty }

    /// uids of the chosen articles, in basket order, each once.
    var chosenUIDs: [Int] {
        var seen = Set<Int>()
        return items.compactMap { $0.product?.uid }.filter { seen.insert($0).inserted }
    }

    // MARK: - Private

    private func index(of id: String) -> Int? {
        items.firstIndex { $0.id == id }
    }

    private func newID() -> String {
        let seconds = Int(Date().timeIntervalSince1970)
        let n = sequence
        sequence += 1
        return "item-\(seconds)-\(n)"
    }

    private func load() {
        items = loadArray(from: storageURL)
        sequence = items.count
    }

    private var storageURL: URL {
        storageDirectory.appendingPathComponent(Self.fileName)
    }

    private func loadArray(from url: URL) -> [ShoppingItem] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? decoder.decode([ShoppingItem].self, from: data)) ?? []
    }

    private func persistItems() {
        do {
            let data = try encoder.encode(items)
            try FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
            try data.write(to: storageURL, options: .atomic)
        } catch {
            // Keep the app usable even if persistence fails.
        }
    }

    private static var defaultStorageDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("FitCoachApp", isDirectory: true)
    }
}
