import Foundation

struct UserHealthData: Codable {
    let age: Int
    let weight_kg: Double
    let height_cm: Double
    let sex: String
    let pregnancy_status: Bool
    let active_calories_burned: Int
    let basal_energy_burned: Int
    let exercise_minutes: Int
    let stand_hours: Int
    let sleep_duration_hours: Double
    let hrv_ms: Int
    let resting_heart_rate_bpm: Int
}

struct ChatReference: Identifiable, Hashable, Codable {
    let id = UUID()
    let fileName: String
    let title: String
}

enum ChatRole: String, Codable {
    case system
    case user
    case assistant
    case tool
}

struct ChatMessage: Identifiable, Codable {
    let id: UUID
    let role: ChatRole
    let content: String
    let references: [ChatReference]
    /// The model's reasoning (`<think>…</think>`), shown separately from the answer.
    let thinking: String?

    init(id: UUID = UUID(), role: ChatRole, content: String, references: [ChatReference] = [], thinking: String? = nil) {
        self.id = id
        self.role = role
        self.content = content
        self.references = references
        self.thinking = thinking
    }
}

struct ToolSpec: Codable {
    let type: String
    let function: ToolFunction
}

struct ToolFunction: Codable {
    let name: String
    let description: String
    let parameters: JSONSchema
}

/// A JSON Schema fragment. Modeled as a class because it is recursive
/// (`items` / `properties` reference further `JSONSchema` values); a struct
/// with a self-referential stored property would have infinite size.
final class JSONSchema: Codable {
    var type: String
    var properties: [String: JSONSchema]?
    var required: [String]?
    var items: JSONSchema?

    init(type: String, properties: [String: JSONSchema]? = nil, required: [String]? = nil, items: JSONSchema? = nil) {
        self.type = type
        self.properties = properties
        self.required = required
        self.items = items
    }
}

struct LLMToolCall: Codable {
    let id: String
    let type: String
    let function: LLMToolFunctionCall
}

struct LLMToolFunctionCall: Codable {
    let name: String
    let arguments: String
}

struct FoodPlan: Codable, Identifiable, Hashable {
    struct Day: Codable, Identifiable, Hashable {
        let day: String
        let breakfast: String
        let lunch: String
        let dinner: String

        var id: String { day }
    }

    let id: String
    let language: String
    let duration_days: Int
    let days: [Day]
}

struct TrainingPlan: Codable, Identifiable, Hashable {
    struct Day: Codable, Identifiable, Hashable {
        let day: String
        let title: String
        let duration_minutes: Int
        let frequency: String
        let training: String
        let focus: String
        let notes: String

        var id: String { day }
    }

    let id: String
    let language: String
    let duration_days: Int
    let days: [Day]
}

struct FoodPlanToolArguments: Codable {
    let plan: FoodPlan
}

/// Tolerant parsing of `save_*_plan` arguments. The on-device model often
/// misplaces fields (`language` outside `plan`), omits some or writes numbers
/// as strings; only the `days` list matters, everything else is set by the app.
enum PlanArgumentParser {
    private static func dayDictionaries(_ json: String) -> [[String: Any]] {
        guard let data = json.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        let plan = (root["plan"] as? [String: Any]) ?? root
        return (plan["days"] as? [[String: Any]]) ?? (root["days"] as? [[String: Any]]) ?? []
    }

    private static func text(_ d: [String: Any], _ key: String, fallback: String = "-") -> String {
        if let s = d[key] as? String, !s.trimmingCharacters(in: .whitespaces).isEmpty { return s }
        if let n = d[key] as? NSNumber { return n.stringValue }
        return fallback
    }

    static func foodDays(from json: String) -> [FoodPlan.Day] {
        dayDictionaries(json).enumerated().map { index, d in
            FoodPlan.Day(
                day: text(d, "day", fallback: "Day \(index + 1)"),
                breakfast: text(d, "breakfast"),
                lunch: text(d, "lunch"),
                dinner: text(d, "dinner")
            )
        }
    }

    static func trainingDays(from json: String) -> [TrainingPlan.Day] {
        dayDictionaries(json).enumerated().map { index, d in
            TrainingPlan.Day(
                day: text(d, "day", fallback: "Day \(index + 1)"),
                title: text(d, "title"),
                duration_minutes: (d["duration_minutes"] as? NSNumber)?.intValue ?? Int(text(d, "duration_minutes", fallback: "")) ?? 0,
                frequency: text(d, "frequency"),
                training: text(d, "training"),
                focus: text(d, "focus"),
                notes: text(d, "notes")
            )
        }
    }
}

struct TrainingPlanToolArguments: Codable {
    let plan: TrainingPlan
}

struct SavedToolResult: Codable {
    let status: String
    let tool: String
    let plan_id: String
    let duration_days: Int
    let language: String
}

enum LLMTurn {
    case assistant(text: String)
    case toolRequest(calls: [LLMToolCall], assistantText: String?)
}

struct DocumentHit {
    let fileName: String
    let title: String
    let excerpt: String
    let score: Double
}
