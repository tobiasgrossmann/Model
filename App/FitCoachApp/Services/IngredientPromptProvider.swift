import Foundation

/// Loads the localized ingredient-extraction prompt bundled under
/// `Resources/prompts/ingredients_<lang>.md`.
///
/// The same three files are used by `tests/extraction_eval`; a test in
/// `tests/swift` compares them byte for byte so app and evaluation never drift apart.
enum IngredientPromptProvider {
    static let resourceSubdirectory = "prompts"

    static func prompt(for language: AppLanguage) -> String? {
        if let text = bundled(named: "ingredients_\(language.rawValue)") { return text }
        guard language != .de else { return nil }
        return bundled(named: "ingredients_de")
    }

    private static func bundled(named name: String) -> String? {
        guard let url = Bundle.main.url(
            forResource: name,
            withExtension: "md",
            subdirectory: resourceSubdirectory
        ) else { return nil }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
