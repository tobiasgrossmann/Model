import Foundation

enum IngredientExtractionError: Error, Equatable {
    /// No extraction prompt for this language in the app bundle.
    case promptMissing
    /// The model answered something that is not an ingredient list.
    case parseFailed
    /// Nothing usable came back.
    case emptyResult
}

/// Reads the shopping ingredients out of a saved food plan with the on-device model.
struct IngredientExtractor {
    /// A single model request covers at most this many plan days.
    static let daysPerRequest = 7
    /// The basket never grows by more than this many items per plan.
    static let maxItems = 60
    /// Near-greedy decoding: the expected answer is a JSON list, not creative text.
    static let samplingTemperature: Float = 0.2

    /// Words that name a dish rather than a purchasable food: the list from the spec
    /// plus every dish word the bundled extraction prompts mention themselves.
    static let genericDishWords: Set<String> = [
        "salat", "salade", "insalata",
        "suppe", "soupe", "zuppa",
        "curry", "sauce", "salsa",
        "wrap", "bowl", "smoothie",
        "porridge", "rührei", "ofengemüse", "omelette", "frittata", "dressing",
    ]

    private let engine: any ModelEngine
    private let prompt: (AppLanguage) -> String?

    init(
        engine: any ModelEngine,
        promptProvider: @escaping (AppLanguage) -> String? = IngredientPromptProvider.prompt(for:)
    ) {
        self.engine = engine
        self.prompt = promptProvider
    }

    /// Extracts the ingredients of a whole plan: one request per at most
    /// seven plan days, results merged, cleaned and capped at `maxItems`.
    func extract(
        from plan: FoodPlan,
        language: AppLanguage,
        onChunk: (@MainActor (_ current: Int, _ total: Int) -> Void)? = nil,
        progress: (@Sendable (GenerationProgress) -> Void)? = nil
    ) async throws -> [String] {
        guard let systemPrompt = prompt(language) else {
            throw IngredientExtractionError.promptMissing
        }
        let chunks = Self.chunked(plan.days, size: Self.daysPerRequest)
        guard !chunks.isEmpty else { throw IngredientExtractionError.emptyResult }

        var names: [String] = []
        for (index, chunk) in chunks.enumerated() {
            try Task.checkCancellation()
            await onChunk?(index + 1, chunks.count)
            let reply = try await engine.chat(
                messages: [
                    ChatMessage(role: .system, content: systemPrompt),
                    ChatMessage(role: .user, content: Self.mealLines(days: chunk, language: language).joined(separator: "\n")),
                ],
                tools: [],
                temperature: Self.samplingTemperature,
                progress: progress
            )
            guard case .assistant(let text) = reply else { throw IngredientExtractionError.parseFailed }
            guard let parsed = Self.parseItems(text) else { throw IngredientExtractionError.parseFailed }
            names.append(contentsOf: parsed)
            if names.count >= Self.maxItems { break }
        }

        let cleaned = Self.clean(names)
        guard !cleaned.isEmpty else { throw IngredientExtractionError.emptyResult }
        return cleaned
    }

    // MARK: - Prompt input

    /// Meal lines for the model, one per line: `Montag Frühstück: Rührei mit Vollkornbrot`.
    static func mealLines(days: [FoodPlan.Day], language: AppLanguage) -> [String] {
        let labels = mealLabels(language)
        var lines: [String] = []
        for day in days {
            let dayLabel = day.day.trimmingCharacters(in: .whitespacesAndNewlines)
            for (label, meal) in zip(labels, [day.breakfast, day.lunch, day.dinner]) {
                let text = meal.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty, text != "-" else { continue }
                lines.append("\(dayLabel.isEmpty ? label : "\(dayLabel) \(label)"): \(text)")
            }
        }
        return lines
    }

    static func mealLines(for plan: FoodPlan, language: AppLanguage) -> [String] {
        mealLines(days: plan.days, language: language)
    }

    static func mealLabels(_ language: AppLanguage) -> [String] {
        switch language {
        case .de: return ["Frühstück", "Mittagessen", "Abendessen"]
        case .fr: return ["Petit-déjeuner", "Déjeuner", "Dîner"]
        case .it: return ["Colazione", "Pranzo", "Cena"]
        }
    }

    static func chunked<T>(_ values: [T], size: Int) -> [[T]] {
        guard size > 0, !values.isEmpty else { return [] }
        return stride(from: 0, to: values.count, by: size).map {
            Array(values[$0..<min($0 + size, values.count)])
        }
    }

    // MARK: - Reply parsing

    /// Reads `{"items": [...]}` from a model reply. Thinking blocks, prose around
    /// the JSON, code fences and a missing wrapper object are tolerated.
    static func parseItems(_ reply: String) -> [String]? {
        let answer = GGUFToolProtocol.splitThinking(reply).answer
        guard let value = jsonObject(in: answer) else { return nil }
        let rawItems: [Any]?
        if let object = value as? [String: Any] {
            rawItems = object["items"] as? [Any]
        } else {
            rawItems = value as? [Any]
        }
        guard let rawItems else { return nil }
        let names = rawItems.compactMap { item -> String? in
            guard let text = item as? String else { return nil }
            return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
        }
        return names.isEmpty ? nil : names
    }

    /// First JSON value in `text`, or nil when it is missing or truncated.
    private static func jsonObject(in text: String) -> Any? {
        if let range = balancedRange(in: text, open: "{", close: "}") {
            if let value = jsonValue(String(text[range])) { return value }
        }
        if let range = balancedRange(in: text, open: "[", close: "]"),
           let value = jsonValue(String(text[range])) as? [Any] {
            return value
        }
        return nil
    }

    private static func jsonValue(_ json: String) -> Any? {
        // Models sometimes leave a trailing comma before the closing bracket.
        let repaired = json.replacingOccurrences(of: ",\\s*([}\\]])", with: "$1", options: .regularExpression)
        for candidate in [json, repaired] {
            guard let data = candidate.data(using: .utf8),
                  let value = try? JSONSerialization.jsonObject(with: data) else { continue }
            return value
        }
        return nil
    }

    /// Range of the first balanced `open`…`close` group, string-aware.
    private static func balancedRange(in text: String, open: Character, close: Character) -> Range<String.Index>? {
        guard let start = text.firstIndex(of: open) else { return nil }
        var depth = 0
        var insideString = false
        var escaped = false
        var index = start
        while index < text.endIndex {
            let character = text[index]
            if insideString {
                if escaped {
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == "\"" {
                    insideString = false
                }
            } else if character == "\"" {
                insideString = true
            } else if character == open {
                depth += 1
            } else if character == close {
                depth -= 1
                if depth == 0 { return start..<text.index(after: index) }
            }
            index = text.index(after: index)
        }
        return nil
    }

    // MARK: - Cleanup

    /// Drops blank and generic entries, merges case-insensitive duplicates and caps the list.
    static func clean(_ names: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for name in names {
            var item = name.trimmingCharacters(in: .whitespacesAndNewlines)
            while let first = item.first, ["-", "*", "•"].contains(first) {
                item = String(item.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard !item.isEmpty, item != "-" else { continue }
            let key = ShoppingItem.normalized(item)
            guard !genericDishWords.contains(key), seen.insert(key).inserted else { continue }
            result.append(item)
            if result.count == maxItems { break }
        }
        return result
    }
}
