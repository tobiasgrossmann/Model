import XCTest
@testable import FitCoachCore

final class ChatModelsTests: XCTestCase {

    private func roundTrip<T: Codable>(_ value: T) throws -> T {
        let data = try JSONEncoder().encode(value)
        return try JSONDecoder().decode(T.self, from: data)
    }

    // MARK: - UserHealthData

    func testUserHealthDataRoundTrip() throws {
        let original = UserHealthData(
            age: 34,
            weight_kg: 82.5,
            height_cm: 181.0,
            sex: "male",
            pregnancy_status: false,
            active_calories_burned: 420,
            basal_energy_burned: 1750,
            exercise_minutes: 45,
            stand_hours: 10,
            sleep_duration_hours: 7.5,
            hrv_ms: 48,
            resting_heart_rate_bpm: 58
        )
        let decoded = try roundTrip(original)
        XCTAssertEqual(decoded.age, 34)
        XCTAssertEqual(decoded.weight_kg, 82.5)
        XCTAssertEqual(decoded.height_cm, 181.0)
        XCTAssertEqual(decoded.sex, "male")
        XCTAssertEqual(decoded.pregnancy_status, false)
        XCTAssertEqual(decoded.active_calories_burned, 420)
        XCTAssertEqual(decoded.basal_energy_burned, 1750)
        XCTAssertEqual(decoded.exercise_minutes, 45)
        XCTAssertEqual(decoded.stand_hours, 10)
        XCTAssertEqual(decoded.sleep_duration_hours, 7.5)
        XCTAssertEqual(decoded.hrv_ms, 48)
        XCTAssertEqual(decoded.resting_heart_rate_bpm, 58)
    }

    // MARK: - ChatRole

    func testChatRoleRawValues() {
        XCTAssertEqual(ChatRole.system.rawValue, "system")
        XCTAssertEqual(ChatRole.user.rawValue, "user")
        XCTAssertEqual(ChatRole.assistant.rawValue, "assistant")
        XCTAssertEqual(ChatRole.tool.rawValue, "tool")
        XCTAssertEqual(ChatRole(rawValue: "user"), .user)
        XCTAssertNil(ChatRole(rawValue: "unknown"))
    }

    // MARK: - ChatMessage

    func testChatMessageRoundTrip() throws {
        let original = ChatMessage(
            id: UUID(),
            role: .user,
            content: "How is my sleep?",
            references: [
                ChatReference(fileName: "013_schlafen.md", title: "Schlafen")
            ]
        )
        let decoded = try roundTrip(original)
        XCTAssertEqual(decoded.id, original.id)
        XCTAssertEqual(decoded.role, .user)
        XCTAssertEqual(decoded.content, "How is my sleep?")
        XCTAssertEqual(decoded.references.count, 1)
        // ChatReference.id is regenerated on decode, so compare the stable fields.
        XCTAssertEqual(decoded.references.first?.fileName, "013_schlafen.md")
        XCTAssertEqual(decoded.references.first?.title, "Schlafen")
    }

    func testChatMessageDefaultReferences() {
        let message = ChatMessage(role: .assistant, content: "Hi")
        XCTAssertEqual(message.references, [])
    }

    // MARK: - JSONSchema

    func testJSONSchemaRoundTrip() throws {
        let original = JSONSchema(
            type: "object",
            properties: [
                "name": JSONSchema(type: "string"),
                "days": JSONSchema(type: "array", items: JSONSchema(type: "integer"))
            ],
            required: ["name"]
        )
        let decoded = try roundTrip(original)
        XCTAssertEqual(decoded.type, "object")
        XCTAssertEqual(decoded.required, ["name"])
        XCTAssertEqual(decoded.properties?.count, 2)
        XCTAssertEqual(decoded.properties?["name"]?.type, "string")
        XCTAssertEqual(decoded.properties?["days"]?.type, "array")
        XCTAssertEqual(decoded.properties?["days"]?.items?.type, "integer")
    }

    func testJSONSchemaOptionalFieldsDefaultToNil() {
        let schema = JSONSchema(type: "string")
        XCTAssertNil(schema.properties)
        XCTAssertNil(schema.required)
        XCTAssertNil(schema.items)
    }

    // MARK: - ToolSpec / ToolFunction

    func testToolSpecRoundTrip() throws {
        let original = ToolSpec(
            type: "function",
            function: ToolFunction(
                name: "save_food_plan",
                description: "Save a food plan",
                parameters: JSONSchema(type: "object", properties: ["plan": JSONSchema(type: "object")])
            )
        )
        let decoded = try roundTrip(original)
        XCTAssertEqual(decoded.type, "function")
        XCTAssertEqual(decoded.function.name, "save_food_plan")
        XCTAssertEqual(decoded.function.description, "Save a food plan")
        XCTAssertEqual(decoded.function.parameters.type, "object")
        XCTAssertEqual(decoded.function.parameters.properties?["plan"]?.type, "object")
    }

    // MARK: - LLMToolCall

    func testLLMToolCallRoundTrip() throws {
        let original = LLMToolCall(
            id: "call-1",
            type: "function",
            function: LLMToolFunctionCall(name: "get_user_health_data", arguments: "{}")
        )
        let decoded = try roundTrip(original)
        XCTAssertEqual(decoded.id, "call-1")
        XCTAssertEqual(decoded.type, "function")
        XCTAssertEqual(decoded.function.name, "get_user_health_data")
        XCTAssertEqual(decoded.function.arguments, "{}")
    }

    // MARK: - FoodPlan

    func testFoodPlanRoundTrip() throws {
        let original = FoodPlan(
            id: "plan-1",
            language: "de",
            duration_days: 2,
            days: [
                FoodPlan.Day(day: "1", breakfast: "Porridge", lunch: "Salad", dinner: "Fish"),
                FoodPlan.Day(day: "2", breakfast: "Yogurt", lunch: "Rice", dinner: "Chicken")
            ]
        )
        let decoded = try roundTrip(original)
        XCTAssertEqual(decoded.id, "plan-1")
        XCTAssertEqual(decoded.language, "de")
        XCTAssertEqual(decoded.duration_days, 2)
        XCTAssertEqual(decoded.days.count, 2)
        XCTAssertEqual(decoded.days.first?.id, "1")
        XCTAssertEqual(decoded.days.first?.breakfast, "Porridge")
        XCTAssertEqual(decoded.days.last?.dinner, "Chicken")
    }

    // MARK: - TrainingPlan

    func testTrainingPlanRoundTrip() throws {
        let original = TrainingPlan(
            id: "tp-1",
            language: "fr",
            duration_days: 1,
            days: [
                TrainingPlan.Day(
                    day: "1",
                    title: "Cardio",
                    duration_minutes: 30,
                    frequency: "daily",
                    training: "Jogging",
                    focus: "endurance",
                    notes: "easy pace"
                )
            ]
        )
        let decoded = try roundTrip(original)
        XCTAssertEqual(decoded.id, "tp-1")
        XCTAssertEqual(decoded.language, "fr")
        XCTAssertEqual(decoded.duration_days, 1)
        XCTAssertEqual(decoded.days.first?.id, "1")
        XCTAssertEqual(decoded.days.first?.title, "Cardio")
        XCTAssertEqual(decoded.days.first?.duration_minutes, 30)
        XCTAssertEqual(decoded.days.first?.frequency, "daily")
        XCTAssertEqual(decoded.days.first?.training, "Jogging")
        XCTAssertEqual(decoded.days.first?.focus, "endurance")
        XCTAssertEqual(decoded.days.first?.notes, "easy pace")
    }

    // MARK: - SavedToolResult

    func testSavedToolResultRoundTrip() throws {
        let original = SavedToolResult(
            status: "saved",
            tool: "save_food_plan",
            plan_id: "plan-1",
            duration_days: 7,
            language: "de"
        )
        let decoded = try roundTrip(original)
        XCTAssertEqual(decoded.status, "saved")
        XCTAssertEqual(decoded.tool, "save_food_plan")
        XCTAssertEqual(decoded.plan_id, "plan-1")
        XCTAssertEqual(decoded.duration_days, 7)
        XCTAssertEqual(decoded.language, "de")
    }
}
