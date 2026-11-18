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
}
