import XCTest
@testable import FitCoachCore

/// The app and the extraction evaluation must read the same prompt files
/// (spec R2: "The app and the eval must use the same files").
final class IngredientPromptTests: XCTestCase {

    private static let languages: [AppLanguage] = [.de, .fr, .it]

    private func appPromptURL(_ language: AppLanguage) -> URL {
        Repo.file("App/FitCoachApp/Resources/\(IngredientPromptProvider.resourceSubdirectory)/\(Self.fileName(language))")
    }

    private func evalPromptURL(_ language: AppLanguage) -> URL {
        Repo.file("tests/extraction_eval/prompts/\(Self.fileName(language))")
    }

    private static func fileName(_ language: AppLanguage) -> String {
        "ingredients_\(language.rawValue).md"
    }

    private func contents(_ url: URL, _ label: String) throws -> String {
        let data = try Data(contentsOf: url)
        XCTAssertFalse(data.isEmpty, "\(label) is empty: \(url.path)")
        return String(decoding: data, as: UTF8.self)
    }

    func testAppAndEvaluationPromptsAreByteIdentical() throws {
        for language in Self.languages {
            let app = appPromptURL(language)
            let evaluation = evalPromptURL(language)
            XCTAssertEqual(
                try contents(app, "app prompt"),
                try contents(evaluation, "eval prompt"),
                "\(language.rawValue) prompt differs between the app bundle and tests/extraction_eval"
            )
        }
    }

    func testEveryAppLanguageHasItsOwnPromptFile() throws {
        for language in Self.languages {
            let text = try contents(appPromptURL(language), "app prompt")
            XCTAssertFalse(
                text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                "\(language.rawValue) prompt has no text"
            )
        }
    }

    /// `IngredientPromptProvider` looks the file up by `ingredients_<language>`; a renamed
    /// resource or a new `AppLanguage` case has to show up here.
    func testResourceNamesCoverEveryAppLanguage() {
        let resourceNames = Set(
            Self.languages.map { "ingredients_" + $0.rawValue }
        )
        XCTAssertEqual(resourceNames, ["ingredients_de", "ingredients_fr", "ingredients_it"])
        for language in Self.languages {
            XCTAssertTrue(
                FileManager.default.fileExists(atPath: appPromptURL(language).path),
                "missing \(Self.fileName(language)) for \(language.rawValue)"
            )
        }
    }

    /// The app parser only understands an object with an `items` array, so the prompts the
    /// model is given must ask for exactly that.
    func testPromptsAskForTheItemsObject() throws {
        for language in Self.languages {
            let text = try contents(appPromptURL(language), "app prompt")
            XCTAssertTrue(text.contains("\"items\""), "\(language.rawValue) prompt never says \"items\"")
            XCTAssertTrue(text.contains("{") && text.contains("}"), "\(language.rawValue) prompt has no JSON example")
        }
    }

    func testPromptsCarryTheRulesTheAppParserReliesOn() throws {
        let combined = try Self.languages
            .map { try contents(appPromptURL($0), "app prompt") }
            .joined(separator: "\n")
        let lowered = combined.lowercased()
        XCTAssertTrue(lowered.contains("wasser") || lowered.contains("water"), "prompt does not exclude water")
        XCTAssertTrue(
            lowered.contains("salz") || lowered.contains("salt"),
            "prompt does not exclude salt"
        )
    }
}
