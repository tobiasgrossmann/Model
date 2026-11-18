import Foundation

/// Loads the localized coach system prompt (DE/FR/IT) bundled under
/// `Resources/prompts/system_<locale>.md`.
///
/// German is the source language per `specs/coach_behavior_spec.json`
/// (`prompts: "de"`, `target_locales: ["de", "fr", "it"]`) and is also the
/// fallback for any unsupported locale.
///
/// The prompt files end with a "RAG snippets" header; `ChatViewModel`
/// appends the actual snippets after the base prompt.
struct CoachPromptProvider {
    static let shared = CoachPromptProvider()

    /// Locales with a bundled prompt file.
    static let supportedLocales: [String] = ["de", "fr", "it"]

    /// The locale code to use for prompts: the language selected in the app
    /// (defaults to the device language when supported, otherwise "de").
    static var promptLocale: String {
        AppLanguage.current.rawValue
    }

    /// The base system prompt for the current locale.
    func systemPrompt() -> String {
        systemPrompt(locale: Self.promptLocale)
    }

    /// The base system prompt for a specific locale (falls back to "de").
    func systemPrompt(locale: String) -> String {
        let code = Self.supportedLocales.contains(locale) ? locale : "de"
        return Self.insertingLanguageInstruction(into: Self.basePrompt(code: code), code: code)
    }

    static func insertingLanguageInstruction(into base: String, code: String) -> String {
        let instruction = Self.languageInstruction(code: code)
        // Keep the instruction above the trailing snippets header: the snippets are appended after it.
        if let header = base.range(of: "\n## ", options: .backwards) {
            return base.replacingCharacters(in: header.lowerBound..<header.lowerBound, with: "\n" + instruction + "\n")
        }
        return base + "\n\n" + instruction
    }

    /// Last line of the system prompt: pins the answer language so the model
    /// does not drift into the language of the examples or the history.
    static func languageInstruction(code: String) -> String {
        switch code {
        case "fr": return "Langue de réponse : réponds uniquement en français, sans mélanger d'autres langues."
        case "it": return "Lingua della risposta: rispondi solo in italiano, senza mescolare altre lingue."
        default: return "Antwortsprache: Antworte ausschließlich auf Deutsch und mische keine anderen Sprachen."
        }
    }

    private static func basePrompt(code: String) -> String {
        if let text = Self.bundledPrompt(named: "system_\(code)") {
            return text
        }
        // Fallback to the source language, then to the built-in minimal prompt.
        if code != "de", let text = Self.bundledPrompt(named: "system_de") {
            return text
        }
        return Self.fallbackPrompt
    }

    private static func bundledPrompt(named name: String) -> String? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "md", subdirectory: "prompts") else {
            return nil
        }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Minimal built-in prompt used only when no bundled prompt file is found.
    private static let fallbackPrompt = """
    Du bist HEICO, ein präziser persönlicher KI-Fitness- und Ernährungstrainer. \
    Antworte in der Sprache des Nutzers, bleibe kurz und praxisnah. \
    Verwende die RAG-Snippets, wenn relevant, und zitiere die Quelldateinamen. \
    Erfinde niemals Quellen, Studien oder URLs. Rufe get_user_health_data nur auf, \
    wenn aktuelle Metriken nötig sind, und verwende deren Daten zwingend in der Antwort. \
    Harte Grenzen: max. 0,75 kg/Woche Gewichtsverlust, Kalorienuntergrenze 1500 (Männer) \
    / 1200 (Frauen) kcal/Tag, max. 700 kcal Defizit/Tag, keine Diätziele in Schwangerschaft \
    oder bei Essstörung.

    ## RAG-Snippets
    """
}
