import XCTest
@testable import FitCoachCore

final class LocalizationTests: XCTestCase {

    // MARK: - Completeness

    func testEveryKeyHasNonEmptyTextInAllLanguages() {
        for key in L10n.Key.allCases {
            for language in AppLanguage.allCases {
                let text = L10n.text(key, language)
                XCTAssertFalse(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                               "\(key) is empty in \(language)")
            }
        }
    }

    func testFormatSpecifiersMatchAcrossLanguages() throws {
        let regex = try NSRegularExpression(pattern: "%(?!%)[0-9$.]*(?:lld|ld|d|f|@)")
        func specifiers(_ text: String) -> [String] {
            regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map {
                String(text[Range($0.range, in: text)!])
            }
        }
        for key in L10n.Key.allCases {
            let reference = specifiers(L10n.text(key, .de))
            for language in [AppLanguage.fr, .it] {
                XCTAssertEqual(specifiers(L10n.text(key, language)), reference,
                               "\(key): format specifiers of \(language) differ from de")
            }
        }
    }

    func testNoTemplateHasUnbalancedPercentSigns() {
        // A lone "%" would make String(format:) read garbage arguments.
        for key in L10n.Key.allCases {
            for language in AppLanguage.allCases {
                let text = L10n.text(key, language)
                let stripped = text.replacingOccurrences(of: "%%", with: "")
                for (index, character) in stripped.enumerated() where character == "%" {
                    let rest = stripped.dropFirst(index + 1)
                    XCTAssertTrue(
                        rest.hasPrefix("d") || rest.hasPrefix("@") || rest.hasPrefix("lld") || rest.hasPrefix(".1f"),
                        "\(key) in \(language) has a stray % in: \(text)"
                    )
                }
            }
        }
    }

    // MARK: - Resolution

    func testResolvePrefersStoredLanguage() {
        XCTAssertEqual(AppLanguage.resolve(stored: "fr", deviceCode: "it"), .fr)
    }

    func testResolveFallsBackToDeviceLanguage() {
        XCTAssertEqual(AppLanguage.resolve(stored: nil, deviceCode: "it"), .it)
        XCTAssertEqual(AppLanguage.resolve(stored: "xx", deviceCode: "FR"), .fr)
    }

    func testResolveDefaultsToGerman() {
        XCTAssertEqual(AppLanguage.resolve(stored: nil, deviceCode: "en"), .de)
        XCTAssertEqual(AppLanguage.resolve(stored: nil, deviceCode: nil), .de)
    }

    // MARK: - Detection

    func testDetectsLanguageOfUserMessage() {
        XCTAssertEqual(AppLanguage.detect(in: "Crée-moi un plan d'entraînement de 3 jours pour perdre du poids.", fallback: .de), .fr)
        XCTAssertEqual(AppLanguage.detect(in: "Cosa dovrei mangiare prima di una corsa lunga?", fallback: .de), .it)
        XCTAssertEqual(AppLanguage.detect(in: "Quelle quantité de protéines me faut-il par jour ?", fallback: .de), .fr)
        XCTAssertEqual(AppLanguage.detect(in: "Wie viel Protein sollte ich täglich essen?", fallback: .fr), .de)
    }

    func testDetectFallsBackForShortOrForeignText() {
        XCTAssertEqual(AppLanguage.detect(in: "Ok", fallback: .it), .it)
        XCTAssertEqual(AppLanguage.detect(in: "", fallback: .fr), .fr)
        XCTAssertEqual(AppLanguage.detect(in: "How much protein should I eat every day?", fallback: .fr), .fr)
    }

    // MARK: - Formatting

    func testFormatInsertsArguments() {
        XCTAssertEqual(L10n.format(.dayN, [3], language: .de), "Tag 3")
        XCTAssertEqual(L10n.format(.dayN, [3], language: .fr), "Jour 3")
        XCTAssertEqual(L10n.format(.dayN, [3], language: .it), "Giorno 3")
    }

    func testPluralPicksSingularOnlyForOne() {
        XCTAssertEqual(L10n.plural(one: .summarySessionsOne, other: .summarySessionsOther, count: 1, language: .de), "1 Einheit")
        XCTAssertEqual(L10n.plural(one: .summarySessionsOne, other: .summarySessionsOther, count: 0, language: .de), "0 Einheiten")
        XCTAssertEqual(L10n.plural(one: .summarySessionsOne, other: .summarySessionsOther, count: 4, language: .it), "4 sessioni")
    }

    func testDownloadRetryTextUsesBothNumbers() {
        XCTAssertEqual(L10n.format(.dlRetry, [2, 5], language: .fr), "Tentative 2/5")
    }

    // MARK: - LanguageSettings

    @MainActor
    func testLanguageSettingsPersistsSelection() {
        let suite = "LocalizationTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = LanguageSettings(defaults: defaults, deviceCode: "en")
        XCTAssertEqual(settings.language, .de)

        settings.language = .it
        XCTAssertEqual(defaults.string(forKey: AppLanguage.storageKey), "it")
        XCTAssertEqual(settings.t(.cancel), "Annulla")

        let reloaded = LanguageSettings(defaults: defaults, deviceCode: "en")
        XCTAssertEqual(reloaded.language, .it)
    }
}
