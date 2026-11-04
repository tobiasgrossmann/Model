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
            "- Never invent tool results or data.",
            "- If no tool is needed, answer normally in the user's language.",
        ]
        return lines.joined(separator: "\n")
    }

    /// Renders a JSONSchema as a compact, human-readable type description.
    static func compactSchema(_ schema: JSONSchema) -> String {
        switch schema.type {
        case "object":
            let props = (schema.properties ?? [:])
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
