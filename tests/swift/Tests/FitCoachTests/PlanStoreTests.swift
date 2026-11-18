import XCTest
@testable import FitCoachCore

@MainActor
final class PlanStoreTests: XCTestCase {

    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlanStoreTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func training(_ id: String) -> TrainingPlan {
        TrainingPlan(id: id, language: "de", duration_days: 1, days: [
            TrainingPlan.Day(day: "Mo", title: "Lauf", duration_minutes: 30, frequency: "-", training: "-", focus: "Ausdauer", notes: "-")
        ])
    }

    private func food(_ id: String) -> FoodPlan {
        FoodPlan(id: id, language: "de", duration_days: 1, days: [
            FoodPlan.Day(day: "Mo", breakfast: "A", lunch: "B", dinner: "C")
        ])
    }

    func testSaveInsertsNewestFirstAndUpserts() {
        let store = PlanStore(storageDirectory: directory)
        store.saveTrainingPlan(training("training-1"))
        store.saveTrainingPlan(training("training-2"))
        XCTAssertEqual(store.trainingPlans.map(\.id), ["training-2", "training-1"])

        store.saveTrainingPlan(training("training-1"))
        XCTAssertEqual(store.trainingPlans.count, 2)
    }

    func testDeleteTrainingPlanRemovesOnlyThatPlanAndPersists() {
        let store = PlanStore(storageDirectory: directory)
        store.saveTrainingPlan(training("training-1"))
        store.saveTrainingPlan(training("training-2"))

        store.deleteTrainingPlan(id: "training-1")
        XCTAssertEqual(store.trainingPlans.map(\.id), ["training-2"])

        let reloaded = PlanStore(storageDirectory: directory)
        XCTAssertEqual(reloaded.trainingPlans.map(\.id), ["training-2"])
    }

    func testDeleteFoodPlanRemovesOnlyThatPlanAndPersists() {
        let store = PlanStore(storageDirectory: directory)
        store.saveFoodPlan(food("food-1"))
        store.saveFoodPlan(food("food-2"))
        store.saveTrainingPlan(training("training-1"))

        store.deleteFoodPlan(id: "food-2")
        XCTAssertEqual(store.foodPlans.map(\.id), ["food-1"])
        XCTAssertEqual(store.trainingPlans.count, 1, "training plans untouched")

        let reloaded = PlanStore(storageDirectory: directory)
        XCTAssertEqual(reloaded.foodPlans.map(\.id), ["food-1"])
    }

    func testDeleteUnknownIdIsNoOp() {
        let store = PlanStore(storageDirectory: directory)
        store.saveFoodPlan(food("food-1"))
        store.deleteFoodPlan(id: "nope")
        store.deleteTrainingPlan(id: "food-1")
        XCTAssertEqual(store.foodPlans.map(\.id), ["food-1"])
    }

    func testDeletingLastPlanPersistsEmptyList() {
        let store = PlanStore(storageDirectory: directory)
        store.saveTrainingPlan(training("training-1"))
        store.deleteTrainingPlan(id: "training-1")

        XCTAssertTrue(PlanStore(storageDirectory: directory).trainingPlans.isEmpty)
    }
}
