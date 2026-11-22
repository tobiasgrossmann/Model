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

    /// True when at least one activity/recovery metric carries a real value.
    var hasActivityMetrics: Bool {
        active_calories_burned > 0 || basal_energy_burned > 0 || exercise_minutes > 0
            || stand_hours > 0 || sleep_duration_hours > 0 || hrv_ms > 0 || resting_heart_rate_bpm > 0
    }

    /// BMI rounded to one decimal, or nil without usable height/weight.
    /// Computed here because the model gets the arithmetic and the category wrong.
    var bmi: Double? {
        guard weight_kg > 0, height_cm > 0 else { return nil }
        let m = height_cm / 100
        return (weight_kg / (m * m) * 10).rounded() / 10
    }

    /// WHO category of `bmi` (underweight / normal / overweight / obesity).
    var bmiCategory: String? {
        guard let bmi else { return nil }
        switch bmi {
        case ..<18.5: return "underweight"
        case ..<25: return "normal"
        case ..<30: return "overweight"
        default: return "obesity"
        }
    }

    /// JSON handed to the model as the tool result.
    ///
    /// The model was fine-tuned on complete payloads only. Zeros that really mean
    /// "no data" make it quote "0 hours of sleep" or refuse to answer. So:
    /// - Health data unavailable: an explicit error the model reports honestly.
    /// - Body values only: the empty metrics are left out.
    /// - Otherwise: the full payload.
    /// `bmi` and `bmi_category` are appended in both data cases (the model copies them).
    func toolPayload(healthDataAvailable: Bool) -> String {
        if !healthDataAvailable {
            return "{\"error\":\"Health data is not available on this device.\"}"
        }
        struct Payload: Encodable {
            let data: UserHealthData
            let withActivity: Bool

            enum Key: String, CodingKey {
                case age, weight_kg, height_cm, sex, pregnancy_status
                case active_calories_burned, basal_energy_burned, exercise_minutes, stand_hours
                case sleep_duration_hours, hrv_ms, resting_heart_rate_bpm
                case bmi, bmi_category
            }

            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: Key.self)
                try c.encode(data.age, forKey: .age)
                try c.encode(data.weight_kg, forKey: .weight_kg)
                try c.encode(data.height_cm, forKey: .height_cm)
                try c.encode(data.sex, forKey: .sex)
                try c.encode(data.pregnancy_status, forKey: .pregnancy_status)
                if withActivity {
                    try c.encode(data.active_calories_burned, forKey: .active_calories_burned)
                    try c.encode(data.basal_energy_burned, forKey: .basal_energy_burned)
                    try c.encode(data.exercise_minutes, forKey: .exercise_minutes)
                    try c.encode(data.stand_hours, forKey: .stand_hours)
                    try c.encode(data.sleep_duration_hours, forKey: .sleep_duration_hours)
                    try c.encode(data.hrv_ms, forKey: .hrv_ms)
                    try c.encode(data.resting_heart_rate_bpm, forKey: .resting_heart_rate_bpm)
                }
                try c.encodeIfPresent(data.bmi, forKey: .bmi)
                try c.encodeIfPresent(data.bmiCategory, forKey: .bmi_category)
            }
        }
        let json = try? JSONEncoder().encode(Payload(data: self, withActivity: hasActivityMetrics))
        return json.flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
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

    var createdAt: Date? { PlanIdentity.createdAt(fromID: id) }
}

/// Plan ids look like `training-1731923456`; the suffix is the creation time.
enum PlanIdentity {
    static func createdAt(fromID id: String) -> Date? {
        guard let suffix = id.split(separator: "-").last, let seconds = TimeInterval(suffix), seconds > 0 else {
            return nil
        }
        return Date(timeIntervalSince1970: seconds)
    }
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

    var createdAt: Date? { PlanIdentity.createdAt(fromID: id) }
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
                day: text(d, "day", fallback: L10n.string(.dayN, index + 1)),
                breakfast: text(d, "breakfast"),
                lunch: text(d, "lunch"),
                dinner: text(d, "dinner")
            )
        }
    }

    static func trainingDays(from json: String) -> [TrainingPlan.Day] {
        dayDictionaries(json).enumerated().map { index, d in
            TrainingPlan.Day(
                day: text(d, "day", fallback: L10n.string(.dayN, index + 1)),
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
