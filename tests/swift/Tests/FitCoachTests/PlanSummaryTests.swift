import XCTest
@testable import FitCoachCore

final class PlanSummaryTests: XCTestCase {

    private func trainingDay(_ day: String, title: String = "Lauf", minutes: Int = 30, focus: String = "Ausdauer") -> TrainingPlan.Day {
        TrainingPlan.Day(day: day, title: title, duration_minutes: minutes, frequency: "-", training: "-", focus: focus, notes: "-")
    }

    private func trainingPlan(id: String = "training-1731923456", days: [TrainingPlan.Day]) -> TrainingPlan {
        TrainingPlan(id: id, language: "de", duration_days: days.count, days: days)
    }

    func testTrainingSummaryHasCountAverageAndFocus() {
        let plan = trainingPlan(days: [
            trainingDay("Mo", minutes: 30, focus: "Ausdauer"),
            trainingDay("Mi", minutes: 45, focus: "Kraft"),
            trainingDay("Fr", minutes: 30, focus: "ausdauer"),
        ])
        XCTAssertEqual(PlanSummary.summary(for: plan, language: .de), "3 Einheiten · Ø 35 Min. · Fokus: Ausdauer, Kraft")
    }

    func testTrainingSummaryFallsBackToTitlesWhenFocusIsPlaceholder() {
        let plan = trainingPlan(days: [
            trainingDay("Mo", title: "Joggen", minutes: 0, focus: "-"),
        ])
        let summary = PlanSummary.summary(for: plan, language: .de)
        XCTAssertTrue(summary.hasPrefix("1 Einheit"))
        XCTAssertTrue(summary.contains("Joggen"))
        XCTAssertFalse(summary.contains("Ø"), "no average without durations")
    }

    func testTrainingSummaryLimitsFocusToThreeTopics() {
        let plan = trainingPlan(days: ["A", "B", "C", "D"].map { trainingDay($0, focus: $0) })
        XCTAssertTrue(PlanSummary.summary(for: plan, language: .de).hasSuffix("A, B, C"))
    }

    func testFoodSummaryUsesFirstDayMeals() {
        let plan = FoodPlan(id: "food-1731923456", language: "de", duration_days: 2, days: [
            FoodPlan.Day(day: "Mo", breakfast: "Haferflocken", lunch: "Linsensuppe", dinner: "Fisch"),
            FoodPlan.Day(day: "Di", breakfast: "Joghurt", lunch: "Salat", dinner: "Pasta"),
        ])
        XCTAssertEqual(PlanSummary.summary(for: plan, language: .de), "2 Tage · z. B. Haferflocken, Linsensuppe")
    }

    func testFoodSummaryWithoutUsableMealsShowsOnlyCount() {
        let plan = FoodPlan(id: "food-1", language: "de", duration_days: 1, days: [
            FoodPlan.Day(day: "Mo", breakfast: "-", lunch: " ", dinner: "-"),
        ])
        XCTAssertEqual(PlanSummary.summary(for: plan, language: .de), "1 Tag")
    }

    func testTitleIncludesDateWhenIdHasTimestamp() {
        let plan = trainingPlan(days: [])
        let title = PlanSummary.title(for: plan, language: .de)
        XCTAssertTrue(title.hasPrefix("Trainingsplan · "), title)
    }

    func testTitleWithoutTimestampIsJustTheKind() {
        let plan = trainingPlan(id: "training-abc", days: [])
        XCTAssertEqual(PlanSummary.title(for: plan, language: .de), L10n.text(.planTrainingName, .de))
    }

    func testSummaryIsTranslated() {
        let plan = trainingPlan(days: [trainingDay("Lu", minutes: 20, focus: "Cardio")])
        XCTAssertEqual(PlanSummary.summary(for: plan, language: .fr), "1 séance · ≈ 20 min · Objectif : Cardio")
    }

    func testCreatedAtParsedFromPlanId() {
        XCTAssertEqual(PlanIdentity.createdAt(fromID: "training-1731923456"), Date(timeIntervalSince1970: 1731923456))
        XCTAssertNil(PlanIdentity.createdAt(fromID: "training-"))
        XCTAssertNil(PlanIdentity.createdAt(fromID: "training-0"))
        XCTAssertNil(PlanIdentity.createdAt(fromID: "garbage"))
    }
}
