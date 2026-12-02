import XCTest
@testable import FitCoachCore

@MainActor
final class ShoppingStoreTests: XCTestCase {

    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShoppingStoreTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func product(_ uid: Int, title: String = "Milch", price: Double = 1.95) -> MigrosProduct {
        MigrosProduct(
            uid: uid,
            migrosId: "\(uid)",
            title: title,
            quantity: "1 l",
            price: price,
            imageURL: URL(string: "https://image.migros.ch/a.jpg"),
            url: URL(string: "https://www.migros.ch/de/product/\(uid)")!,
            inStoreOnly: false
        )
    }

    // MARK: - Adding

    /// Spec §5: ids look like `item-<unix time>-<n>`.
    func testItemIdsFollowTheDocumentedShape() throws {
        let store = ShoppingStore(storageDirectory: directory)
        let item = try XCTUnwrap(store.add(name: "Mehl"))
        let parts = item.id.split(separator: "-")
        XCTAssertEqual(parts.count, 3, "id \(item.id) is not item-<seconds>-<n>")
        XCTAssertEqual(parts[0], "item")
        XCTAssertNotNil(Int(parts[1]))
        XCTAssertNotNil(Int(parts[2]))
    }

    func testAddStoresTrimmedNameAndIgnoresBlankNames() {
        let store = ShoppingStore(storageDirectory: directory)
        let item = store.add(name: "  Haferflocken \n")
        XCTAssertEqual(item?.name, "Haferflocken")
        XCTAssertEqual(store.items.map(\.name), ["Haferflocken"])
        XCTAssertFalse(item?.isBought ?? true)
        XCTAssertEqual(item?.sourcePlanIDs, [])

        XCTAssertNil(store.add(name: "   "))
        XCTAssertNil(store.add(name: "\n"))
        XCTAssertEqual(store.items.count, 1)
    }

    func testAddKeepsIdsUniqueWithinTheSameSecond() {
        let store = ShoppingStore(storageDirectory: directory)
        let ids = (0..<5).compactMap { store.add(name: "Item \($0)")?.id }
        XCTAssertEqual(Set(ids).count, 5)
    }

    // MARK: - Merging extracted ingredients

    func testMergeAddsEachNameOnceAndKeepsFirstSpelling() {
        let store = ShoppingStore(storageDirectory: directory)
        store.add(name: "Milch")

        let added = store.merge(names: ["Milch", "Mehl", "mehl ", " Banane"], sourcePlanID: "food-1")
        XCTAssertEqual(added.count, 2)
        XCTAssertEqual(store.items.map(\.name), ["Milch", "Mehl", "Banane"])
    }

    func testMergeRecordsEverySourcePlanWithoutDuplicates() {
        let store = ShoppingStore(storageDirectory: directory)
        store.merge(names: ["Haferflocken", "Banane"], sourcePlanID: "food-1")
        store.merge(names: ["Haferflocken", "Reis"], sourcePlanID: "food-2")
        store.merge(names: ["haferflocken"], sourcePlanID: "food-1")

        let oats = store.items[0]
        XCTAssertEqual(oats.name, "Haferflocken")
        XCTAssertEqual(oats.sourcePlanIDs, ["food-1", "food-2"])
        XCTAssertEqual(store.items.count, 3)
    }

    func testMergeKeepsBoughtFlagAndChosenProductOfAnExistingItem() {
        let store = ShoppingStore(storageDirectory: directory)
        let item = store.add(name: "Milch")!
        store.toggleBought(id: item.id)
        store.setProduct(product(1, title: "Migrosmilch"), for: item.id)

        store.merge(names: ["milch"], sourcePlanID: "food-1")

        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items[0].product?.title, "Migrosmilch")
        XCTAssertTrue(store.items[0].isBought)
    }

    func testMergeSkipsBlankNames() {
        let store = ShoppingStore(storageDirectory: directory)
        let added = store.merge(names: ["", "  ", "\n", "Salz"], sourcePlanID: "food-1")
        XCTAssertEqual(added.count, 1)
        XCTAssertEqual(store.items.map(\.name), ["Salz"])
        XCTAssertEqual(added, [store.items[0].id])
    }

    // MARK: - Changing

    func testRenameKeepsItemAndDropsTheChosenProduct() {
        let store = ShoppingStore(storageDirectory: directory)
        let item = store.add(name: "Milch")!
        store.setProduct(product(1), for: item.id)
        store.toggleBought(id: item.id)

        store.rename(id: item.id, to: "H-Milch")

        XCTAssertEqual(store.items.map(\.name), ["H-Milch"])
        XCTAssertNil(store.items[0].product)
        XCTAssertTrue(store.items[0].isBought)
    }

    func testRenameIgnoresBlankNamesUnknownIdsAndEqualNames() {
        let store = ShoppingStore(storageDirectory: directory)
        let item = store.add(name: "Milch")!
        store.setProduct(product(1), for: item.id)

        store.rename(id: item.id, to: "  ")
        store.rename(id: "item-does-not-exist", to: "Butter")
        XCTAssertEqual(store.items.map(\.name), ["Milch"])
        XCTAssertEqual(store.items[0].product, product(1))

        store.rename(id: item.id, to: "Milch")
        XCTAssertEqual(store.items[0].product, product(1))
    }

    func testToggleBoughtMovesItemsBetweenSections() {
        let store = ShoppingStore(storageDirectory: directory)
        let item = store.add(name: "Milch")!
        XCTAssertEqual(store.toBuy.map(\.id), [item.id])
        XCTAssertEqual(store.bought, [])

        store.toggleBought(id: item.id)
        XCTAssertEqual(store.toBuy, [])
        XCTAssertEqual(store.bought.map(\.id), [item.id])

        store.toggleBought(id: item.id)
        XCTAssertEqual(store.toBuy.map(\.id), [item.id])
    }

    func testSetProductReplacesThePreviousChoice() {
        let store = ShoppingStore(storageDirectory: directory)
        let item = store.add(name: "Milch")!
        store.setProduct(product(1, title: "A"), for: item.id)
        store.setProduct(product(2, title: "B"), for: item.id)
        XCTAssertEqual(store.items[0].product?.title, "B")
    }

    // MARK: - Removing

    func testDeleteClearBoughtAndClearAll() {
        let store = ShoppingStore(storageDirectory: directory)
        let a = store.add(name: "Milch")!
        let b = store.add(name: "Brot")!
        let c = store.add(name: "Salz")!
        store.toggleBought(id: b.id)
        store.toggleBought(id: c.id)

        store.delete(id: a.id)
        XCTAssertEqual(store.items.map(\.name), ["Brot", "Salz"])

        store.clearBought()
        XCTAssertTrue(store.isEmpty)

        store.add(name: "Zwiebel")
        store.add(name: "Knoblauch")
        store.clearAll()
        XCTAssertTrue(store.isEmpty)
    }

    func testRemovingUnknownIdsDoesNothing() {
        let store = ShoppingStore(storageDirectory: directory)
        store.add(name: "Milch")
        store.delete(id: "item-nope")
        store.toggleBought(id: "item-nope")
        store.setProduct(product(1), for: "item-nope")
        XCTAssertEqual(store.items.count, 1)
        XCTAssertNil(store.items[0].product)
    }

    // MARK: - Persistence

    func testItemsChosenProductsAndFlagsSurviveARestart() throws {
        let store = ShoppingStore(storageDirectory: directory)
        let item = store.add(name: "Milch", sourcePlanID: "food-1")!
        store.setProduct(product(1, title: "Migrosmilch"), for: item.id)
        store.toggleBought(id: item.id)

        let reloaded = ShoppingStore(storageDirectory: directory)
        XCTAssertEqual(reloaded.items.count, 1)
        XCTAssertEqual(reloaded.items[0].id, item.id)
        XCTAssertEqual(reloaded.items[0].name, "Milch")
        XCTAssertEqual(reloaded.items[0].sourcePlanIDs, ["food-1"])
        XCTAssertEqual(reloaded.items[0].product, product(1, title: "Migrosmilch"))
        XCTAssertTrue(reloaded.items[0].isBought)
        XCTAssertEqual(reloaded.bought.count, 1)
    }

    func testBasketIsWrittenToTheSpecFileName() throws {
        let store = ShoppingStore(storageDirectory: directory)
        store.add(name: "Reis")
        let url = directory.appendingPathComponent(ShoppingStore.fileName)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        let decoded = try JSONDecoder().decode([ShoppingItem].self, from: Data(contentsOf: url))
        XCTAssertEqual(decoded.map(\.name), ["Reis"])
    }

    func testIdsStayUniqueAfterARestart() {
        let store = ShoppingStore(storageDirectory: directory)
        let existing = store.add(name: "Milch")!.id
        let reloaded = ShoppingStore(storageDirectory: directory)
        let added = reloaded.add(name: "Brot")!.id
        XCTAssertNotEqual(existing, added)
    }

    func testCorruptAndMissingFilesStartAnEmptyBasket() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try "not json".data(using: .utf8)!
            .write(to: directory.appendingPathComponent(ShoppingStore.fileName))
        XCTAssertTrue(ShoppingStore(storageDirectory: directory).isEmpty)

        try FileManager.default.removeItem(at: directory)
        XCTAssertTrue(ShoppingStore(storageDirectory: directory).isEmpty)
    }

    // MARK: - Fresh data of a chosen article

    func testUpdateProductReplacesTheArticleWithTheSameUid() throws {
        let store = ShoppingStore(storageDirectory: directory)
        let milk = store.add(name: "Milch")!
        let bread = store.add(name: "Brot")!
        store.setProduct(product(1, title: "Migrosmilch"), for: milk.id)
        store.setProduct(product(2, title: "Ruchbrot"), for: bread.id)

        store.updateProduct(product(1, title: "Migrosmilch", price: 2.45))

        XCTAssertEqual(store.items[0].product?.price, 2.45)
        XCTAssertEqual(store.items[1].product?.price, 1.95, "The other item keeps its own article")
    }

    func testUpdateProductReachesEveryItemThatChoseTheSameArticle() throws {
        let store = ShoppingStore(storageDirectory: directory)
        let milk = store.add(name: "Milch")!
        let wholeMilk = store.add(name: "Vollmilch")!
        store.setProduct(product(1), for: milk.id)
        store.setProduct(product(1), for: wholeMilk.id)

        store.updateProduct(product(1, title: "Migrosmilch", price: 2.45))

        XCTAssertEqual(store.items[0].product?.price, 2.45)
        XCTAssertEqual(store.items[1].product?.price, 2.45, "Both rows show the same, current price")
    }

    func testUpdateProductOfAnUnknownUidChangesNothing() throws {
        let store = ShoppingStore(storageDirectory: directory)
        let item = store.add(name: "Milch")!
        store.setProduct(product(1), for: item.id)

        store.updateProduct(product(99, title: "Verschwunden", price: 9.99))

        XCTAssertEqual(store.items[0].product, product(1))
    }

    func testAFreshArticleOfAnItemSurvivesARestart() throws {
        let store = ShoppingStore(storageDirectory: directory)
        let item = store.add(name: "Milch")!
        store.setProduct(product(1, price: 1.95), for: item.id)
        store.updateProduct(product(1, title: "Migrosmilch", price: 2.45))

        let reloaded = ShoppingStore(storageDirectory: directory)
        XCTAssertEqual(reloaded.items[0].product, product(1, title: "Migrosmilch", price: 2.45))
    }

    func testChosenUIDsListEachArticleOnceInBasketOrder() throws {
        let store = ShoppingStore(storageDirectory: directory)
        let milk = store.add(name: "Milch")!
        let bread = store.add(name: "Brot")!
        let eggs = store.add(name: "Eier")!
        store.setProduct(product(3), for: milk.id)
        store.setProduct(product(1), for: bread.id)

        XCTAssertEqual(store.chosenUIDs, [3, 1])

        store.setProduct(product(3), for: eggs.id)
        XCTAssertEqual(store.chosenUIDs, [3, 1], "Two items with the same article are asked once")

        store.delete(id: bread.id)
        XCTAssertEqual(store.chosenUIDs, [3])
    }
}
