import XCTest
@testable import FitCoachCore

final class HealthToolPayloadTests: XCTestCase {
    private func data(activity: Bool) -> UserHealthData {
        UserHealthData(
            age: 31, weight_kg: 82.5, height_cm: 180, sex: "male", pregnancy_status: false,
            active_calories_burned: activity ? 460 : 0,
            basal_energy_burned: activity ? 1680 : 0,
            exercise_minutes: activity ? 75 : 0,
            stand_hours: activity ? 8 : 0,
            sleep_duration_hours: activity ? 7 : 0,
            hrv_ms: activity ? 48 : 0,
            resting_heart_rate_bpm: activity ? 60 : 0
        )
    }

    func testUnavailableHealthDataReturnsError() {
        let payload = data(activity: false).toolPayload(healthDataAvailable: false)
        XCTAssertTrue(payload.contains("\"error\""))
        XCTAssertFalse(payload.contains("weight_kg"))
    }

    func testBodyOnlyPayloadOmitsEmptyMetrics() {
        let payload = data(activity: false).toolPayload(healthDataAvailable: true)
        XCTAssertTrue(payload.contains("\"weight_kg\":82.5"))
        XCTAssertFalse(payload.contains("sleep_duration_hours"))
        XCTAssertFalse(payload.contains("hrv_ms"))
    }

    func testFullPayloadKeepsAllFields() {
        let payload = data(activity: true).toolPayload(healthDataAvailable: true)
        XCTAssertTrue(payload.contains("\"sleep_duration_hours\":7"))
        XCTAssertTrue(payload.contains("\"resting_heart_rate_bpm\":60"))
    }

    func testPayloadContainsPrecomputedBMI() {
        // 82.5 / 1.8^2 = 25.46 -> 25.5, overweight
        for activity in [false, true] {
            let payload = data(activity: activity).toolPayload(healthDataAvailable: true)
            XCTAssertTrue(payload.contains("\"bmi\":25.5"), payload)
            XCTAssertTrue(payload.contains("\"bmi_category\":\"overweight\""), payload)
        }
    }

    func testBMICategories() {
        func cat(_ kg: Double, _ cm: Double) -> String? {
            UserHealthData(age: 30, weight_kg: kg, height_cm: cm, sex: "male", pregnancy_status: false,
                           active_calories_burned: 0, basal_energy_burned: 0, exercise_minutes: 0, stand_hours: 0,
                           sleep_duration_hours: 0, hrv_ms: 0, resting_heart_rate_bpm: 0).bmiCategory
        }
        XCTAssertEqual(cat(50, 180), "underweight")
        XCTAssertEqual(cat(70, 180), "normal")
        XCTAssertEqual(cat(95, 178), "obesity")  // 29.98 rounds to 30.0
        XCTAssertNil(cat(70, 0))
    }
}
