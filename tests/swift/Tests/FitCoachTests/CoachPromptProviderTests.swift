import XCTest
@testable import FitCoachCore

final class CoachPromptProviderTests: XCTestCase {

    func testSupportedLocales() {
        XCTAssertEqual(CoachPromptProvider.supportedLocales, ["de", "fr", "it"])
    }

    func testPromptLocaleIsAlwaysSupported() {
        XCTAssertTrue(CoachPromptProvider.supportedLocales.contains(CoachPromptProvider.promptLocale))
    }

    func testSystemPromptFallsBackToBuiltInPrompt() {
        // In the test bundle there are no bundled prompt files, so every
        // locale resolves to the built-in fallback prompt.
        let provider = CoachPromptProvider()
        let de = provider.systemPrompt(locale: "de")
        let fr = provider.systemPrompt(locale: "fr")
        let it = provider.systemPrompt(locale: "it")

        for prompt in [de, fr, it] {
            XCTAssertTrue(prompt.hasSuffix("## RAG-Snippets"))
            XCTAssertTrue(prompt.contains("HEICO"))
        }
        // Same built-in prompt for every locale; only the language instruction differs.
        for (prompt, code) in [(de, "de"), (fr, "fr"), (it, "it")] {
            let instruction = CoachPromptProvider.languageInstruction(code: code)
            XCTAssertTrue(prompt.contains(instruction))
            XCTAssertEqual(prompt.replacingOccurrences(of: instruction + "\n\n", with: ""), de.replacingOccurrences(of: CoachPromptProvider.languageInstruction(code: "de") + "\n\n", with: ""))
        }
        XCTAssertNotEqual(de, fr)
        XCTAssertNotEqual(de, it)
    }

    func testLanguageInstructionSitsAboveSnippetsHeader() {
        let prompt = CoachPromptProvider().systemPrompt(locale: "fr")
        let instruction = CoachPromptProvider.languageInstruction(code: "fr")
        let instructionEnd = prompt.range(of: instruction)!.upperBound
        let headerStart = prompt.range(of: "## RAG-Snippets", options: .backwards)!.lowerBound
        XCTAssertLessThan(instructionEnd, headerStart)
    }

    func testSystemPromptUnsupportedLocaleFallsBackToGerman() {
        let provider = CoachPromptProvider()
        let unknown = provider.systemPrompt(locale: "xx")
        let german = provider.systemPrompt(locale: "de")
        XCTAssertEqual(unknown, german)
        XCTAssertTrue(unknown.hasSuffix("## RAG-Snippets"))
    }

    func testSystemPromptDefaultUsesCurrentLocale() {
        let provider = CoachPromptProvider()
        let prompt = provider.systemPrompt()
        XCTAssertTrue(prompt.hasSuffix("## RAG-Snippets"))
    }
}
