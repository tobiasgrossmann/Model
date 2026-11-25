//
//  GGUFToolProtocol.swift
//  FitCoachApp
//
//  Pure tool-call protocol logic for the local GGUF engine: prompt
//  construction, fenced-JSON extraction and tool-call parsing.
//
//  This file intentionally has NO llama.cpp dependency so it can be
//  compiled and unit-tested on its own (see tests/swift).
//

import Foundation

enum GGUFToolProtocol {

    /// Splits reasoning (`<think>…</think>`) from the visible answer.
    /// An unclosed `<think>` (still being generated) counts as thinking only.
    static func splitThinking(_ text: String) -> (thinking: String?, answer: String) {
        guard let open = text.range(of: "<think>") else {
            return (nil, text)
        }
        let before = String(text[..<open.lowerBound])
        let rest = text[open.upperBound...]
        guard let close = rest.range(of: "</think>") else {
            let thinking = rest.trimmingCharacters(in: .whitespacesAndNewlines)
            return (thinking.isEmpty ? nil : thinking, before.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let thinking = rest[..<close.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        let after = String(rest[close.upperBound...])
        return (
            thinking.isEmpty ? nil : thinking,
            (before + after).trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    /// Text that is safe to show while streaming: everything before an
    /// opening ``` fence (a tool call in progress is not shown as chat text).
    static func visiblePrefix(_ text: String) -> (text: String, toolCallStarted: Bool) {
        guard let fence = text.range(of: "```") else { return (text, false) }
        return (String(text[..<fence.lowerBound]), true)
    }

    /// The tools offered by the app. Single source of truth: the training-data
    /// generator (`src/app_format.mjs`, `specs/app.json`) mirrors these definitions.
    static func appToolSpecs() -> [ToolSpec] {
        func planTool(_ name: String, _ description: String, _ fields: [(String, String)]) -> ToolSpec {
            var props: [String: JSONSchema] = [:]
            for (field, type) in fields { props[field] = JSONSchema(type: type) }
            let day = JSONSchema(type: "object", properties: props, required: fields.map { $0.0 })
            let plan = JSONSchema(
                type: "object",
                properties: ["days": JSONSchema(type: "array", items: day)],
                required: ["days"]
            )
            return ToolSpec(
                type: "function",
                function: ToolFunction(
                    name: name,
                    description: description,
                    parameters: JSONSchema(type: "object", properties: ["plan": plan], required: ["plan"])
                )
            )
        }

        return [
            ToolSpec(
                type: "function",
                function: ToolFunction(
                    name: "get_user_health_data",
                    description: "Return the user's latest health metrics (age, weight, sleep, HRV, exercise minutes).",
                    parameters: JSONSchema(type: "object", properties: [:], required: [])
                )
            ),
            planTool(
                "save_food_plan",
                "Save a meal plan the user asked to keep. Only call when the plan was already shown in the chat.",
                [("day", "string"), ("breakfast", "string"), ("lunch", "string"), ("dinner", "string")]
            ),
            planTool(
                "save_training_plan",
                "Save a training plan the user asked to keep. Only call when the plan was already shown in the chat.",
                [("day", "string"), ("title", "string"), ("duration_minutes", "integer"),
                 ("frequency", "string"), ("training", "string"), ("focus", "string"), ("notes", "string")]
            ),
        ]
    }

    /// Renders tool calls in the exact fenced format the model is asked to emit.
    static func toolBlock(_ calls: [LLMToolCall]) -> String {
        calls.map { "```tool\n{\"tool\":\"\($0.function.name)\",\"arguments\":\($0.function.arguments)}\n```" }
            .joined(separator: "\n")
    }

    /// Builds the tool-usage instructions appended to the system prompt.
    static func toolInstructions(_ tools: [ToolSpec]) -> String {
        var lines: [String] = [
            "TOOL USE PROTOCOL",
            "You have access to the following tools:",
        ]
        for tool in tools {
            lines.append("- \(tool.function.name): \(tool.function.description)")
            lines.append("  arguments: \(compactSchema(tool.function.parameters))")
        }
        lines += [
            "",
            "To call a tool, your ENTIRE reply must be exactly one fenced JSON block in this format:",
            "```tool",
            "{\"tool\": \"<tool name>\", \"arguments\": { ... }}",
            "```",
            "Rules:",
            "- Call a tool only when the user's request clearly requires it.",
            "- If a request is vague, ask a short clarifying question instead of calling a tool.",
            "- Never announce a tool call in words (no \"I will fetch your data\"): either reply with the block only, or answer normally.",
            "- Never invent tool results or data.",
            "- If no tool is needed, answer normally in the user's language.",
        ]
        return lines.joined(separator: "\n")
    }

    /// Renders a JSONSchema as a compact, human-readable type description.
    static func compactSchema(_ schema: JSONSchema) -> String {
        switch schema.type {
        case "object":
            // Deterministic order: `required` keys first (in declared order), then the rest alphabetically.
            let required = schema.required ?? []
            let props = (schema.properties ?? [:])
                .sorted { a, b in
                    let ia = required.firstIndex(of: a.key) ?? Int.max
                    let ib = required.firstIndex(of: b.key) ?? Int.max
                    return ia != ib ? ia < ib : a.key < b.key
                }
                .map { key, value in "\"\(key)\": \(compactSchema(value))" }
                .joined(separator: ", ")
            return "{\(props)}"
        case "array":
            if let items = schema.items { return "[\(compactSchema(items))]" }
            return "[]"
        case "string":
            return "\"string\""
        case "integer", "number":
            return "number"
        case "boolean":
            return "true|false"
        default:
            return schema.type
        }
    }

    /// True when the text contains a fenced block with a closing fence.
    static func hasCompleteToolBlock(_ text: String) -> Bool {
        guard let start = text.range(of: "```") else { return false }
        return text[start.upperBound...].contains("```")
    }

    /// Extracts the tool-call JSON from a model reply.
    /// Returns the JSON plus any text outside the fenced block.
    static func extractToolJSON(_ text: String) -> (json: String, outside: String)? {
        // 1) Any fenced code block whose content looks like a tool call.
        var searchStart = text.startIndex
        while let fence = text.range(of: "```", range: searchStart..<text.endIndex) {
            let after = text[fence.upperBound...]
            let contentStart = after.firstIndex(of: "\n").map { after.index(after: $0) } ?? after.startIndex
            if let close = after[contentStart...].range(of: "```") {
                let json = after[contentStart..<close.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                if json.hasPrefix("{"), json.contains("\"tool\"") {
                    let outside = (text[..<fence.lowerBound] + text[close.upperBound...])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    return (json, outside)
                }
                searchStart = close.upperBound
            } else {
                break
            }
        }
        // 2) The whole reply is a bare JSON object.
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{"), trimmed.contains("\"tool\"") {
            return (trimmed, "")
        }
        return nil
    }

    /// Parses a model reply into a tool call (if it is one).
    /// Returns nil when the reply is not a valid, allowed tool call.
    static func parseToolCall(_ text: String, allowedTools: [String]) -> (calls: [LLMToolCall], assistantText: String?)? {
        guard let (json, outside) = extractToolJSON(text),
              let data = json.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(GGUFToolCallJSON.self, from: data),
              allowedTools.contains(decoded.tool) else {
            return nil
        }

        var arguments = "{}"
        if let args = decoded.arguments,
           let argData = try? JSONEncoder().encode(args),
           let argString = String(data: argData, encoding: .utf8) {
            arguments = argString
        }

        let call = LLMToolCall(
            id: UUID().uuidString,
            type: "function",
            function: LLMToolFunctionCall(name: decoded.tool, arguments: arguments)
        )
        let outsideTrimmed = outside.trimmingCharacters(in: .whitespacesAndNewlines)
        return (calls: [call], assistantText: outsideTrimmed.isEmpty ? nil : outsideTrimmed)
    }
}

// MARK: - Tool-call JSON decoding

struct GGUFToolCallJSON: Codable {
    let tool: String
    let arguments: GGUFJSONValue?
}

enum GGUFJSONValue: Codable {
    case object([String: GGUFJSONValue])
    case array([GGUFJSONValue])
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let number = try? container.decode(Double.self) {
            self = .number(number)
        } else if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let array = try? container.decode([GGUFJSONValue].self) {
            self = .array(array)
        } else if let object = try? container.decode([String: GGUFJSONValue].self) {
            self = .object(object)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let value):
            try container.encode(value)
        case .number(let value):
            try container.encode(value)
        case .string(let value):
            try container.encode(value)
        case .array(let value):
            try container.encode(value)
        case .object(let value):
            try container.encode(value)
        }
    }
}
