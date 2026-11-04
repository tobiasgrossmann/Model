import XCTest
@testable import FitCoachCore

final class RAGServiceTests: XCTestCase {

    // MARK: - normalize

    func testNormalizeStripsDiacriticsAndLowercases() {
        XCTAssertEqual(RAGService.normalize("Café Müller naïve"), "cafe muller naive")
        XCTAssertEqual(RAGService.normalize("ÜBER"), "uber")
        XCTAssertEqual(RAGService.normalize("naïve"), "naive")
    }

    func testNormalizeReplacesNonAlphanumericsWithSpaces() {
        // Each non-alphanumeric character becomes a space (consecutive spaces are kept;
        // tokens() splits on spaces, so this is harmless for tokenization).
        XCTAssertEqual(RAGService.normalize("Hello, World!"), "hello  world")
        XCTAssertEqual(RAGService.normalize("a1-é"), "a1 e")
        XCTAssertEqual(RAGService.normalize("a_b c"), "a b c")
    }

    func testNormalizeTrimsAndKeepsDigits() {
        XCTAssertEqual(RAGService.normalize("  spaces  "), "spaces")
        XCTAssertEqual(RAGService.normalize("123"), "123")
        XCTAssertEqual(RAGService.normalize(""), "")
    }

    // MARK: - tokens

    func testTokensFiltersSingleCharacters() {
        XCTAssertEqual(RAGService.tokens("a b cd"), ["cd"])
        XCTAssertEqual(RAGService.tokens("I am a bot"), ["am", "bot"])
        XCTAssertEqual(RAGService.tokens("x"), [])
        XCTAssertEqual(RAGService.tokens(""), [])
    }

    func testTokensKeepsMultiCharTokens() {
        XCTAssertEqual(RAGService.tokens("hello world"), ["hello", "world"])
        XCTAssertEqual(RAGService.tokens("a1 b2"), ["a1", "b2"])
        XCTAssertEqual(RAGService.tokens("ab"), ["ab"])
    }

    // MARK: - overlapScore

    func testOverlapScoreFormula() {
        let q: Set<String> = ["a", "b"]
        let d: Set<String> = ["a", "b", "c"]
        XCTAssertEqual(RAGService.overlapScore(queryTokens: q, docTokens: d), 2.0 / sqrt(6.0), accuracy: 1e-9)
    }

    func testOverlapScorePerfectMatchIsOne() {
        let q: Set<String> = ["a", "b"]
        let d: Set<String> = ["a", "b"]
        XCTAssertEqual(RAGService.overlapScore(queryTokens: q, docTokens: d), 1.0, accuracy: 1e-9)
    }

    func testOverlapScoreNoOverlapIsZero() {
        let q: Set<String> = ["a"]
        let d: Set<String> = ["b"]
        XCTAssertEqual(RAGService.overlapScore(queryTokens: q, docTokens: d), 0.0)
    }

    func testOverlapScoreEmptyInputsAreZero() {
        let q: Set<String> = []
        let d: Set<String> = ["a"]
        XCTAssertEqual(RAGService.overlapScore(queryTokens: q, docTokens: d), 0.0)
        XCTAssertEqual(RAGService.overlapScore(queryTokens: ["a"], docTokens: []), 0.0)
    }

    // MARK: - splitParagraphs

    func testSplitParagraphsOnBlankLines() {
        XCTAssertEqual(RAGService.splitParagraphs("para one\n\npara two"), ["para one", "para two"])
        XCTAssertEqual(RAGService.splitParagraphs("a\n\n\n\nb"), ["a", "b"])
        XCTAssertEqual(RAGService.splitParagraphs("single"), ["single"])
    }

    func testSplitParagraphsCollapsesInternalWhitespace() {
        XCTAssertEqual(RAGService.splitParagraphs("line1\nline2\n\npara two"), ["line1 line2", "para two"])
    }

    func testSplitParagraphsDropsEmptyAndTrims() {
        XCTAssertEqual(RAGService.splitParagraphs("  spaced  "), ["spaced"])
        XCTAssertEqual(RAGService.splitParagraphs(""), [])
    }

    // MARK: - splitIntoChunks

    func testSplitIntoChunksNoOverflowSingleChunk() {
        let result = RAGService.splitIntoChunks("One.\n\nTwo.", chunkChars: 900, overlapChars: 120)
        XCTAssertEqual(result, ["One.\n\nTwo."])
    }

    func testSplitIntoChunksOverflowCarriesOverlap() {
        let text = "First paragraph here.\n\nSecond paragraph here."
        let result = RAGService.splitIntoChunks(text, chunkChars: 20, overlapChars: 5)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[0], "First paragraph here.")
        // The second chunk starts with the 5-char tail of the first ("here.").
        XCTAssertEqual(result[1], "here.\n\nSecond paragraph here.")
        XCTAssertTrue(result[1].hasPrefix("here."))
    }

    // MARK: - firstContentLine

    func testFirstContentLine() {
        XCTAssertEqual(RAGService.firstContentLine("  Title  \nbody"), "Title")
        XCTAssertEqual(RAGService.firstContentLine("\n\n\nHello"), "Hello")
        XCTAssertEqual(RAGService.firstContentLine("Line1\nLine2"), "Line1")
        XCTAssertEqual(RAGService.firstContentLine(""), "")
        XCTAssertEqual(RAGService.firstContentLine("   "), "")
    }

    // MARK: - search(query:limit:chunks:)

    private func chunk(_ fileName: String, _ title: String, _ text: String, _ tokens: Set<String>) -> RAGService.Chunk {
        RAGService.Chunk(fileName: fileName, chunkIndex: 0, title: title, text: text, tokens: tokens)
    }

    func testSearchRanksByScoreAndDropsLowScores() {
        let chunks = [
            chunk("a.md", "A", "Protein intake is important", ["protein", "intake", "food"]),
            chunk("b.md", "B", "Protein builds muscle", ["protein", "muscle"]),
            chunk("c.md", "C", "Sleep and rest", ["sleep", "rest"]),
        ]
        let hits = RAGService.shared.search(query: "protein intake", limit: 3, chunks: chunks)
        XCTAssertEqual(hits.count, 2)
        XCTAssertEqual(hits[0].fileName, "a.md")
        XCTAssertEqual(hits[1].fileName, "b.md")
        // a.md: 2/sqrt(2*3) ≈ 0.8165 ; b.md: 1/sqrt(2*2) = 0.5 ; c.md dropped (0).
        XCTAssertEqual(hits[0].score, 0.8165, accuracy: 0.0001)
        XCTAssertEqual(hits[1].score, 0.5, accuracy: 0.0001)
    }

    func testSearchKeepsBestChunkPerDocument() {
        let chunks = [
            chunk("a.md", "A1", "t1", ["protein", "intake", "food", "extra1", "extra2"]),
            chunk("a.md", "A2", "t2", ["protein", "intake"]),
        ]
        let hits = RAGService.shared.search(query: "protein intake", limit: 3, chunks: chunks)
        XCTAssertEqual(hits.count, 1)
        // A2 (score 1.0) beats A1 (score 2/sqrt(10) ≈ 0.6325) for the same file.
        XCTAssertEqual(hits[0].title, "A2")
    }

    func testSearchRespectsLimit() {
        let chunks = [
            chunk("a.md", "A", "Protein intake is important", ["protein", "intake", "food"]),
            chunk("b.md", "B", "Protein builds muscle", ["protein", "muscle"]),
        ]
        let hits = RAGService.shared.search(query: "protein intake", limit: 1, chunks: chunks)
        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits[0].fileName, "a.md")
    }

    func testSearchEmptyOrSingleCharQueryReturnsNothing() {
        let chunks = [chunk("a.md", "A", "Protein intake", ["protein", "intake"])]
        XCTAssertEqual(RAGService.shared.search(query: "", limit: 3, chunks: chunks).count, 0)
        XCTAssertEqual(RAGService.shared.search(query: "a", limit: 3, chunks: chunks).count, 0)
    }

    func testSearchExcerptFlattensNewlines() {
        let chunks = [chunk("a.md", "A", "Line one\nLine two", ["line", "one", "two"])]
        let hits = RAGService.shared.search(query: "line one two", limit: 3, chunks: chunks)
        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits[0].excerpt, "Line one Line two")
    }

    // MARK: - stopwords / small talk

    func testContentTokensDropsStopwordsAndGreetings() {
        XCTAssertEqual(RAGService.contentTokens("Wie gehts dir?"), [])
        XCTAssertEqual(RAGService.contentTokens("Hallo, wie geht's?"), [])
        XCTAssertEqual(RAGService.contentTokens("Wie viel Protein brauche ich?"), ["protein", "brauche"])
        XCTAssertEqual(RAGService.contentTokens("How are you?"), [])
    }

    func testSmallTalkReturnsNoDocuments() {
        // Chunk text contains the small-talk words, as nearly every German document does.
        let chunks = [chunk("087_meditation.md", "Meditation", "Wie du dir Ruhe gönnst", ["wie", "du", "dir", "ruhe", "gehts"])]
        XCTAssertEqual(RAGService.shared.search(query: "Wie gehts dir", limit: 3, chunks: chunks).count, 0)
    }

    func testTopicQueryStillFindsDocumentDespiteStopwords() {
        let chunks = [
            chunk("051_protein.md", "Protein", "Protein Bedarf", ["protein", "bedarf", "wie", "viel"]),
            chunk("087_meditation.md", "Meditation", "Wie du dir Ruhe gönnst", ["wie", "du", "dir", "ruhe"]),
        ]
        let hits = RAGService.shared.search(query: "Wie viel Protein brauche ich?", limit: 3, chunks: chunks)
        XCTAssertEqual(hits.map(\.fileName), ["051_protein.md"])
    }
}
