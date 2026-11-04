import XCTest
@testable import FitCoachCore

final class GGUFToolProtocolTests: XCTestCase {

    private func healthTool() -> ToolSpec {
        ToolSpec(
            type: "function",
            function: ToolFunction(
                name: "get_user_health_data",
                description: "Fetch the user's latest health metrics",
                parameters: JSONSchema(type: "object")
            )
        )
    }

    // MARK: - toolInstructions

    func testToolInstructionsHeaderAndToolLines() {
        let text = GGUFToolProtocol.toolInstructions([healthTool()])
        XCTAssertTrue(text.hasPrefix("TOOL USE PROTOCOL\nYou have access to the following tools:"))
        XCTAssertTrue(text.contains("- get_user_health_data: Fetch the user's latest health metrics"))
        XCTAssertTrue(text.contains("  arguments: {}"))
    }

    func testToolInstructionsFencedFormatAndRules() {
        let text = GGUFToolProtocol.toolInstructions([healthTool()])
        XCTAssertTrue(text.contains("```tool"))
        XCTAssertTrue(text.contains("{\"tool\": \"<tool name>\", \"arguments\": { ... }}"))
        XCTAssertTrue(text.contains("Rules:"))
        XCTAssertTrue(text.contains("- Never invent tool results or data."))
    }

    func testToolInstructionsMultipleTools() {
        let save = ToolSpec(
            type: "function",
            function: ToolFunction(
                name: "save_food_plan",
                description: "Save a food plan",
                parameters: JSONSchema(type: "object")
            )
        )
        let text = GGUFToolProtocol.toolInstructions([healthTool(), save])
        XCTAssertTrue(text.contains("- get_user_health_data:"))
        XCTAssertTrue(text.contains("- save_food_plan: Save a food plan"))
    }

    // MARK: - compactSchema

    func testCompactSchemaObjectWithProperties() {
        let schema = JSONSchema(
            type: "object",
            properties: ["name": JSONSchema(type: "string"), "days": JSONSchema(type: "integer")]
        )
        XCTAssertEqual(GGUFToolProtocol.compactSchema(schema), "{\"name\": \"string\", \"days\": number}")
    }

    func testCompactSchemaEmptyObject() {
        XCTAssertEqual(GGUFToolProtocol.compactSchema(JSONSchema(type: "object")), "{}")
    }

    func testCompactSchemaArray() {
        XCTAssertEqual(GGUFToolProtocol.compactSchema(JSONSchema(type: "array", items: JSONSchema(type: "string"))), "[\"string\"]")
        XCTAssertEqual(GGUFToolProtocol.compactSchema(JSONSchema(type: "array")), "[]")
    }

    func testCompactSchemaScalars() {
        XCTAssertEqual(GGUFToolProtocol.compactSchema(JSONSchema(type: "string")), "\"string\"")
        XCTAssertEqual(GGUFToolProtocol.compactSchema(JSONSchema(type: "integer")), "number")
        XCTAssertEqual(GGUFToolProtocol.compactSchema(JSONSchema(type: "number")), "number")
        XCTAssertEqual(GGUFToolProtocol.compactSchema(JSONSchema(type: "boolean")), "true|false")
        XCTAssertEqual(GGUFToolProtocol.compactSchema(JSONSchema(type: "weird")), "weird")
    }

    // MARK: - hasCompleteToolBlock

    func testHasCompleteToolBlock() {
        XCTAssertTrue(GGUFToolProtocol.hasCompleteToolBlock("```tool\n{}\n```"))
        XCTAssertFalse(GGUFToolProtocol.hasCompleteToolBlock("```tool\n{}"))
        XCTAssertFalse(GGUFToolProtocol.hasCompleteToolBlock("no fence here"))
    }

    // MARK: - extractToolJSON

    func testExtractToolJSONFencedBlock() {
        let text = "```tool\n{\"tool\": \"get_user_health_data\", \"arguments\": {}}\n```"
        let result = GGUFToolProtocol.extractToolJSON(text)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.json, "{\"tool\": \"get_user_health_data\", \"arguments\": {}}")
        XCTAssertEqual(result?.outside, "")
    }

    func testExtractToolJSONKeepsOutsideText() {
        let text = "Sure!\n```tool\n{\"tool\": \"get_user_health_data\", \"arguments\": {}}\n```\nDone."
        let result = GGUFToolProtocol.extractToolJSON(text)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.outside, "Sure!\n\nDone.")
    }

    func testExtractToolJSONBareJSON() {
        let text = "{\"tool\": \"get_user_health_data\", \"arguments\": {}}"
        let result = GGUFToolProtocol.extractToolJSON(text)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.json, text)
        XCTAssertEqual(result?.outside, "")
    }

    func testExtractToolJSONNoMatch() {
        XCTAssertNil(GGUFToolProtocol.extractToolJSON("hello world"))
        // A fenced block that is not a tool call is ignored.
        XCTAssertNil(GGUFToolProtocol.extractToolJSON("```python\nprint(1)\n```"))
    }

    // MARK: - parseToolCall

    func testParseToolCallValid() {
        let text = "```tool\n{\"tool\": \"get_user_health_data\", \"arguments\": {}}\n```"
        let result = GGUFToolProtocol.parseToolCall(text, allowedTools: ["get_user_health_data"])
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.calls.count, 1)
        XCTAssertEqual(result?.calls.first?.function.name, "get_user_health_data")
        XCTAssertEqual(result?.calls.first?.function.arguments, "{}")
        XCTAssertEqual(result?.calls.first?.type, "function")
        XCTAssertNil(result?.assistantText)
    }

    func testParseToolCallDisallowedTool() {
        let text = "```tool\n{\"tool\": \"get_user_health_data\", \"arguments\": {}}\n```"
        XCTAssertNil(GGUFToolProtocol.parseToolCall(text, allowedTools: ["save_food_plan"]))
    }

    func testParseToolCallReencodesArguments() {
        let text = "```tool\n{\"tool\": \"save_food_plan\", \"arguments\": {\"days\": 7}}\n```"
        let result = GGUFToolProtocol.parseToolCall(text, allowedTools: ["save_food_plan"])
        XCTAssertNotNil(result)
        let args = result?.calls.first?.function.arguments ?? ""
        XCTAssertTrue(args.contains("\"days\""))
        XCTAssertTrue(args.contains("7"))
    }

    func testParseToolCallAssistantTextFromOutside() {
        let text = "Sure\n```tool\n{\"tool\": \"get_user_health_data\", \"arguments\": {}}\n```"
        let result = GGUFToolProtocol.parseToolCall(text, allowedTools: ["get_user_health_data"])
        XCTAssertEqual(result?.assistantText, "Sure")
    }

    func testParseToolCallBareJSON() {
        let text = "{\"tool\": \"get_user_health_data\", \"arguments\": {}}"
        let result = GGUFToolProtocol.parseToolCall(text, allowedTools: ["get_user_health_data"])
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.calls.first?.function.name, "get_user_health_data")
    }

    func testParseToolCallNotAToolCall() {
        XCTAssertNil(GGUFToolProtocol.parseToolCall("Just a normal answer.", allowedTools: ["get_user_health_data"]))
    }
}
