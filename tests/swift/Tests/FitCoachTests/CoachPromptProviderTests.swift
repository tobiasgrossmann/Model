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
        // All fall back to the same built-in prompt in this environment.
        XCTAssertEqual(de, fr)
        XCTAssertEqual(de, it)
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
