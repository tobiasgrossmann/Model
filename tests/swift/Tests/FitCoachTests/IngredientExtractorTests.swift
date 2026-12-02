import XCTest
@testable import FitCoachCore

@MainActor
final class IngredientExtractorTests: XCTestCase {

    private let systemPrompt = "Gib nur JSON zurück."

    /// Engine of the extractor the test just built.
    private var extractorEngine = StubEngine()

    private func makeExtractor(replies: [String], error: Error? = nil, gate: Gate? = nil) -> IngredientExtractor {
        extractorEngine = StubEngine(replies: replies, error: error, gate: gate)
        return IngredientExtractor(
            engine: extractorEngine,
            promptProvider: { language in language == .de ? self.systemPrompt : nil }
        )
    }

    // MARK: - Prompt input

    func testMealLinesAreOneLocalizedLinePerMeal() {
        let days = [
            FoodPlan.Day(day: "Montag", breakfast: "Rührei mit Vollkornbrot", lunch: "Salat", dinner: "-"),
            FoodPlan.Day(day: "Dienstag", breakfast: "", lunch: "Pasta", dinner: "Polenta"),
        ]
        XCTAssertEqual(
            IngredientExtractor.mealLines(days: days, language: .de),
            [
                "Montag Frühstück: Rührei mit Vollkornbrot",
                "Montag Mittagessen: Salat",
                "Dienstag Mittagessen: Pasta",
                "Dienstag Abendessen: Polenta",
            ]
        )
    }

    func testMealLinesUseTheLanguageOfThePlan() {
        let days = [FoodPlan.Day(day: "Lundi", breakfast: "B", lunch: "M", dinner: "D")]
        XCTAssertEqual(
            IngredientExtractor.mealLines(days: days, language: .fr),
            ["Lundi Petit-déjeuner: B", "Lundi Déjeuner: M", "Lundi Dîner: D"]
        )
        XCTAssertEqual(
            IngredientExtractor.mealLines(days: days, language: .it),
            ["Lundi Colazione: B", "Lundi Pranzo: M", "Lundi Cena: D"]
        )
    }

    func testMealLinesFallBackToTheMealLabelWithoutADayName() {
        let days = [FoodPlan.Day(day: "  ", breakfast: "B", lunch: "-", dinner: "D")]
        XCTAssertEqual(
            IngredientExtractor.mealLines(days: days, language: .de),
            ["Frühstück: B", "Abendessen: D"]
        )
    }

    func testMealLinesOfAWholePlan() {
        let lines = IngredientExtractor.mealLines(for: ShoppingFixtures.foodPlan(days: 2), language: .de)
        XCTAssertEqual(lines.count, 6)
        XCTAssertEqual(lines.first, "Tag 1 Frühstück: Frühstück 1")
        XCTAssertEqual(lines.last, "Tag 2 Abendessen: Abend 2")
    }

    func testChunkingUsesSevenPlanDaysPerRequest() {
        XCTAssertEqual(IngredientExtractor.chunked([1, 2, 3], size: 7).count, 1)
        XCTAssertEqual(IngredientExtractor.chunked(Array(1...10), size: 7).map(\.count), [7, 3])
        XCTAssertEqual(IngredientExtractor.chunked(Array(1...14), size: 7).map(\.count), [7, 7])
        XCTAssertEqual(IngredientExtractor.chunked([Int](), size: 7), [])
        XCTAssertEqual(IngredientExtractor.chunked([1, 2], size: 0), [])
    }

    // MARK: - Reply parsing

    func testParseItemsReadsTheItemsObject() {
        XCTAssertEqual(
            IngredientExtractor.parseItems("{\"items\": [\"Haferflocken\", \"Banane\"]}"),
            ["Haferflocken", "Banane"]
        )
    }

    func testParseItemsToleratesCodeFencesAndSurroundingProse() {
        let fenced = """
        ```json
        {"items": ["Milch"]}
        ```
        """
        XCTAssertEqual(IngredientExtractor.parseItems(fenced), ["Milch"])
        XCTAssertEqual(
            IngredientExtractor.parseItems("Hier ist deine Liste:\n{\"items\": [\"Reis\"]}\nGuten Appetit!"),
            ["Reis"]
        )
    }

    func testParseItemsIgnoresThinkingTextIncludingAJSONDecoy() {
        let reply = "<think>Ich könnte {\"items\": [1, 2]} antworten, aber es geht um Milch.</think>\n{\"items\": [\"Milch\"]}"
        XCTAssertEqual(IngredientExtractor.parseItems(reply), ["Milch"])
    }

    func testParseItemsRepairsATrailingComma() {
        XCTAssertEqual(IngredientExtractor.parseItems("{\"items\": [\"Milch\", \"Reis\",]}"), ["Milch", "Reis"])
    }

    func testParseItemsAcceptsABareArrayAndADanglingObject() {
        XCTAssertEqual(IngredientExtractor.parseItems("[\"Milch\", \"Reis\"]"), ["Milch", "Reis"])
        XCTAssertEqual(IngredientExtractor.parseItems("{\"items\": [\"Milch\"],"), ["Milch"])
    }

    func testParseItemsDropsNonStringEntriesAndBlankNames() {
        XCTAssertEqual(IngredientExtractor.parseItems("{\"items\": [\"Milch\", 3, null, [], \"  \"]}"), ["Milch"])
    }

    func testParseItemsReturnsNilForUnusableReplies() {
        XCTAssertNil(IngredientExtractor.parseItems("Ich habe keine Zutaten gefunden."))
        XCTAssertNil(IngredientExtractor.parseItems(""))
        XCTAssertNil(IngredientExtractor.parseItems("{\"items\": []}"))
        XCTAssertNil(IngredientExtractor.parseItems("{\"items\": \"Milch\"}"))
        XCTAssertNil(IngredientExtractor.parseItems("{\"zutaten\": [\"Milch\"]}"))
        XCTAssertNil(IngredientExtractor.parseItems("{\"items\": [\"Milch\", \"Reis\""))
    }

    // MARK: - Cleanup

    func testCleanStripsBulletsAndDashes() {
        XCTAssertEqual(
            IngredientExtractor.clean(["- Haferflocken", "* Banane", "• Reis", "  Salz  ", "-", ""]),
            ["Haferflocken", "Banane", "Reis", "Salz"]
        )
    }

    func testCleanMergesCaseAndWhitespaceDuplicates() {
        XCTAssertEqual(
            IngredientExtractor.clean(["Milch", "  MILCH ", "Milch\n", "mehl", "Banane", "Mehl"]),
            ["Milch", "mehl", "Banane"]
        )
    }

    func testCleanDropsWordsThatNameADish() {
        XCTAssertEqual(
            IngredientExtractor.clean(["Salat", "Curry mit Reis", "Curry", "Dressing", "Rührei", "Salat mit Tomaten"]),
            ["Curry mit Reis", "Salat mit Tomaten"]
        )
    }

    func testCleanCapsTheBasket() {
        // Spec R2: at most 60 items per plan (§9 still mentions the old limit of 40).
        XCTAssertEqual(IngredientExtractor.maxItems, 60)
        let cleaned = IngredientExtractor.clean(ShoppingFixtures.uniqueNames(count: 100))
        XCTAssertEqual(cleaned.count, 60)
        XCTAssertEqual(cleaned.first, "Zutat 1")
        XCTAssertEqual(cleaned.last, "Zutat 60")
    }

    // MARK: - Extraction

    func testExtractSendsOneRequestPerSevenDaysAndMergesTheAnswers() async throws {
        let extractor = makeExtractor(replies: [
            "{\"items\": [\"Haferflocken\", \"Banane\"]}",
            "{\"items\": [\"Banane\", \"Reis\", \"Salat\"]}",
        ])
        var chunks: [String] = []
        let names = try await extractor.extract(
            from: ShoppingFixtures.foodPlan(days: 10),
            language: .de,
            onChunk: { current, total in chunks.append("\(current)/\(total)") },
            progress: { _ in }
        )

        XCTAssertEqual(names, ["Haferflocken", "Banane", "Reis"])
        XCTAssertEqual(chunks, ["1/2", "2/2"])

        let engine = extractorEngine
        XCTAssertEqual(engine.calls.count, 2)
        XCTAssertEqual(engine.calls[0].messages.first?.role, .system)
        XCTAssertEqual(engine.calls[0].messages.first?.content, systemPrompt)
        XCTAssertEqual(engine.calls[0].temperature, IngredientExtractor.samplingTemperature)
        XCTAssertEqual(IngredientExtractor.samplingTemperature, 0.2)
        XCTAssertTrue(engine.calls[0].tools.isEmpty)
        XCTAssertTrue(engine.calls[0].forwardsProgress)

        let firstUser = engine.calls[0].messages.last?.content ?? ""
        XCTAssertTrue(firstUser.contains("Tag 1 Frühstück: Frühstück 1"))
        XCTAssertTrue(firstUser.contains("Tag 7 Abendessen: Abend 7"))
        XCTAssertFalse(firstUser.contains("Tag 8"))

        let secondUser = engine.calls[1].messages.last?.content ?? ""
        XCTAssertTrue(secondUser.contains("Tag 8 Frühstück: Frühstück 8"))
        XCTAssertFalse(secondUser.contains("Tag 7 "))
    }

    func testExtractStopsWhenTheBasketIsFull() async throws {
        let replies = [
            ShoppingFixtures.ingredients(ShoppingFixtures.uniqueNames(count: 40)),
            ShoppingFixtures.ingredients(ShoppingFixtures.uniqueNames(count: 40, prefix: "Weitere")),
        ]
        let extractor = makeExtractor(replies: replies)
        let names = try await extractor.extract(from: ShoppingFixtures.foodPlan(days: 21), language: .de)

        XCTAssertEqual(names.count, IngredientExtractor.maxItems)
        XCTAssertEqual(extractorEngine.calls.count, 2)
    }

    func testExtractFailsWhenTheLanguageHasNoPrompt() async throws {
        let extractor = makeExtractor(replies: ["{\"items\": [\"Milch\"]}"])
        do {
            _ = try await extractor.extract(from: ShoppingFixtures.foodPlan(days: 1), language: .fr)
            XCTFail("Expected promptMissing")
        } catch let error as IngredientExtractionError {
            XCTAssertEqual(error, .promptMissing)
        }
        XCTAssertTrue(extractorEngine.calls.isEmpty)
    }

    func testExtractFailsOnAnEmptyPlan() async throws {
        let extractor = makeExtractor(replies: ["{\"items\": [\"Milch\"]}"])
        do {
            _ = try await extractor.extract(from: ShoppingFixtures.foodPlan(days: 0), language: .de)
            XCTFail("Expected emptyResult")
        } catch let error as IngredientExtractionError {
            XCTAssertEqual(error, .emptyResult)
        }
    }

    func testExtractFailsWhenTheAnswerIsNotAnIngredientList() async throws {
        let extractor = makeExtractor(replies: ["Klar, hier kommen deine Zutaten als Fließtext."])
        do {
            _ = try await extractor.extract(from: ShoppingFixtures.foodPlan(days: 1), language: .de)
            XCTFail("Expected parseFailed")
        } catch let error as IngredientExtractionError {
            XCTAssertEqual(error, .parseFailed)
        }
    }

    func testExtractFailsWhenOnlyDishNamesComeBack() async throws {
        let extractor = makeExtractor(replies: ["{\"items\": [\"Salat\", \"Curry\", \"Bowl\"]}"])
        do {
            _ = try await extractor.extract(from: ShoppingFixtures.foodPlan(days: 1), language: .de)
            XCTFail("Expected emptyResult")
        } catch let error as IngredientExtractionError {
            XCTAssertEqual(error, .emptyResult)
        }
    }

    func testExtractPropagatesEngineErrors() async throws {
        let extractor = makeExtractor(
            replies: ["{\"items\": [\"Milch\"]}"],
            error: ModelEngineError.modelNotFound("model.gguf")
        )
        do {
            _ = try await extractor.extract(from: ShoppingFixtures.foodPlan(days: 1), language: .de)
            XCTFail("Expected modelNotFound")
        } catch let error as ModelEngineError {
            guard case .modelNotFound(let name) = error else {
                XCTFail("Expected modelNotFound, got \(error)")
                return
            }
            XCTAssertEqual(name, "model.gguf")
        }
    }

    func testExtractStopsBetweenChunksWhenCancelled() async throws {
        let gate = Gate()
        let extractor = makeExtractor(
            replies: [
                ShoppingFixtures.ingredients(["Milch"]),
                ShoppingFixtures.ingredients(["Reis"]),
            ],
            gate: gate
        )
        let plan = ShoppingFixtures.foodPlan(days: 10)
        let task = Task { try await extractor.extract(from: plan, language: .de) }

        try await waitUntil("the first model request is running") { self.extractorEngine.calls.count == 1 }
        task.cancel()
        gate.open()

        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
            // Expected: the second chunk is never requested.
        }
        XCTAssertEqual(extractorEngine.calls.count, 1)
    }

    // MARK: - Generic dish words

    func testGenericDishWordsCoverTheSpecListAndThePromptVocabulary() {
        for word in ["salat", "suppe", "curry", "sauce", "wrap", "bowl", "smoothie", "porridge"] {
            XCTAssertTrue(IngredientExtractor.genericDishWords.contains(word), "\(word) is missing")
        }
        XCTAssertTrue(IngredientExtractor.genericDishWords.allSatisfy { $0 == $0.lowercased() })
    }
}
