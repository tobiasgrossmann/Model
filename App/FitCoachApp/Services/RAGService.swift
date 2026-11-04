import Foundation

/// Local retrieval over the bundled RAG markdown docs.
///
/// Mirrors the scoring model of the Node.js pipeline (`local_rag.mjs`):
/// documents are split into overlapping chunks, and each chunk is scored
/// with a token-overlap score against the query tokens.
///
///     score = hits / sqrt(queryTokens.count * chunkTokens.count)
///
/// where `hits` is the number of query tokens present in the chunk's token
/// set. Chunks scoring <= 0.03 are dropped, the best chunk per document is
/// kept, and the top `limit` are returned.
final class RAGService {
    static let shared = RAGService()

    /// A searchable slice of a document.
    struct Chunk {
        let fileName: String
        let chunkIndex: Int
        let title: String
        let text: String
        let tokens: Set<String>
    }

    private var docs: [String: String] = [:]
    private var chunks: [Chunk] = []

    private init() {
        loadDocs()
        indexChunks()
    }

    func search(query: String, limit: Int = 3) -> [DocumentHit] {
        search(query: query, limit: limit, chunks: chunks)
    }

    /// Testable variant of `search` over an explicit chunk list (the
    /// production `search` uses the chunks indexed from the bundled docs).
    func search(query: String, limit: Int = 3, chunks: [Chunk]) -> [DocumentHit] {
        // Stopwords are dropped from the query: otherwise small talk like
        // "Wie gehts dir" matches every document containing "wie" / "dir".
        let queryTokens = Set(Self.contentTokens(query))
        guard !queryTokens.isEmpty else { return [] }

        var scored: [(chunk: Chunk, score: Double)] = []
        for chunk in chunks {
            let score = Self.overlapScore(queryTokens: queryTokens, docTokens: chunk.tokens)
            if score > 0.03 {
                scored.append((chunk, score))
            }
        }

        scored.sort { a, b in
            if a.score == b.score {
                return a.chunk.fileName < b.chunk.fileName
            }
            return a.score > b.score
        }

        // Keep only the best chunk per document. Hits scoring below half of the
        // best hit are dropped: they are usually incidental word matches.
        let minScore = (scored.first?.score ?? 0) * 0.5
        var seenFiles = Set<String>()
        var hits: [DocumentHit] = []
        for (chunk, score) in scored {
            guard score >= minScore else { break }
            guard seenFiles.insert(chunk.fileName).inserted else { continue }
            let excerpt = chunk.text.prefix(700)
                .replacingOccurrences(of: "\n", with: " ")
            hits.append(DocumentHit(
                fileName: chunk.fileName,
                title: chunk.title,
                excerpt: String(excerpt).trimmingCharacters(in: .whitespaces),
                score: (score * 10000).rounded() / 10000
            ))
            if hits.count >= limit { break }
        }
        return hits
    }

    func markdown(for fileName: String) -> String? {
        docs[fileName]
    }

    // MARK: - Indexing

    private func indexChunks() {
        chunks = docs
            .sorted { $0.key < $1.key }
            .flatMap { name, body -> [Chunk] in
                let title = Self.firstContentLine(body)
                    .replacingOccurrences(of: "#", with: "")
                    .trimmingCharacters(in: .whitespaces)
                return Self.splitIntoChunks(body, chunkChars: 900, overlapChars: 120)
                    .enumerated()
                    .map { index, text in
                        Chunk(
                            fileName: name,
                            chunkIndex: index,
                            title: title.isEmpty ? name : title,
                            text: text,
                            tokens: Set(Self.tokens(text))
                        )
                    }
            }
    }

    // MARK: - Text processing (Swift port of local_rag.mjs)

    /// Normalize: strip diacritics, lowercase, replace non-alphanumerics
    /// with spaces.
    ///
    /// Uses `folding` (diacritic + case insensitive) plus the standard
    /// library's `Character.isLetter`/`isNumber` so it compiles under both
    /// full Xcode and the Command Line Tools SDK.
    static func normalize(_ text: String) -> String {
        let folded = text.folding(
            options: [.diacriticInsensitive, .caseInsensitive],
            locale: nil
        )
        let filtered = folded.map { ($0.isLetter || $0.isNumber) ? $0 : " " }
        return String(filtered).trimmingCharacters(in: .whitespaces)
    }

    /// Tokenize: normalize, split on whitespace, keep tokens longer than 1 char.
    static func tokens(_ text: String) -> [String] {
        normalize(text)
            .split(separator: " ")
            .map(String.init)
            .filter { $0.count > 1 }
    }

    /// Function words and greetings (DE/EN/FR/IT, diacritics already folded)
    /// that carry no topic information. Used for queries only; documents keep
    /// all their tokens.
    static let stopwords: Set<String> = [
        // German
        "wie", "was", "wer", "wo", "wann", "warum", "wieso", "weshalb", "welche", "welcher", "welches",
        "ich", "du", "er", "sie", "es", "wir", "ihr", "mich", "dich", "mir", "dir", "uns", "euch", "ihm", "ihn",
        "mein", "meine", "meinen", "meinem", "dein", "deine", "deinen", "unser", "unsere",
        "der", "die", "das", "den", "dem", "des", "ein", "eine", "einen", "einem", "einer", "eines",
        "und", "oder", "aber", "denn", "wenn", "dass", "als", "ob", "auch", "nicht", "nur", "noch", "sehr", "mehr",
        "ist", "sind", "bin", "bist", "war", "waren", "hat", "habe", "haben", "hast", "wird", "werden", "geht", "gehts",
        "kann", "kannst", "konnen", "soll", "sollte", "muss", "musst", "mussen", "darf", "will", "viel", "viele",
        "mit", "von", "zu", "zum", "zur", "fur", "auf", "im", "an", "am", "bei", "nach", "aus", "um", "uber", "vor",
        "beim", "vom", "ins", "ans", "hilft", "heute", "jetzt", "gerade",
        "hallo", "hi", "hey", "moin", "servus", "danke", "bitte", "tschuss", "gruezi",
        // English
        "the", "and", "but", "is", "are", "am", "was", "were", "be", "been", "do", "does", "did",
        "how", "what", "why", "when", "where", "who", "which", "you", "your", "yours", "me", "my", "we", "our",
        "it", "its", "this", "that", "these", "those", "to", "of", "in", "on", "at", "for", "with", "from", "by",
        "can", "could", "should", "would", "will", "have", "has", "had", "not", "if", "about", "today", "now",
        "hello", "thanks", "thank", "please", "bye",
        // French
        "le", "la", "les", "un", "une", "des", "du", "de", "et", "ou", "mais", "est", "sont", "suis", "es", "etes",
        "je", "tu", "il", "elle", "nous", "vous", "ils", "elles", "te", "se", "ce", "cette", "ces",
        "mon", "ma", "mes", "ton", "ta", "tes", "que", "qui", "quoi", "comment", "pourquoi", "quand",
        "dans", "sur", "avec", "pour", "par", "pas", "ne", "plus", "tres", "bonjour", "salut", "merci", "va", "ca",
        // Italian
        "il", "lo", "gli", "uno", "di", "da", "con", "su", "per", "tra", "fra", "ma", "che", "chi", "come", "cosa",
        "perche", "quando", "sono", "sei", "siamo", "io", "lui", "lei", "noi", "voi", "loro", "mi", "ti", "ci", "vi",
        "mio", "tuo", "ciao", "grazie", "prego", "non", "piu", "molto",
    ]

    /// Query tokens that carry topic information (tokens minus stopwords).
    static func contentTokens(_ text: String) -> [String] {
        tokens(text).filter { !stopwords.contains($0) }
    }

    /// Token-overlap score: hits / sqrt(|query| * |doc|).
    /// Both token sets are deduplicated, mirroring `local_rag.mjs`.
    static func overlapScore(queryTokens: Set<String>, docTokens: Set<String>) -> Double {
        guard !queryTokens.isEmpty, !docTokens.isEmpty else { return 0 }
        let hits = queryTokens.filter { docTokens.contains($0) }.count
        return Double(hits) / sqrt(Double(queryTokens.count) * Double(docTokens.count))
    }

    /// Split text into chunks of at most `chunkChars` characters, keeping
    /// `overlapChars` of the previous chunk at the start of the next one.
    /// Splits on paragraph boundaries (blank lines) so chunks never cut
    /// mid-paragraph when avoidable.
    static func splitIntoChunks(_ text: String, chunkChars: Int, overlapChars: Int) -> [String] {
        // Split into paragraphs on blank lines (one or more), collapsing
        // internal whitespace of each paragraph to a single space.
        let paragraphs = splitParagraphs(text)

        var result: [String] = []
        var current = ""
        for paragraph in paragraphs {
            let candidate = current.isEmpty ? paragraph : current + "\n\n" + paragraph
            if candidate.count <= chunkChars {
                current = candidate
            } else {
                if !current.isEmpty {
                    result.append(current)
                }
                let tail = current.suffix(overlapChars).trimmingCharacters(in: .whitespaces)
                current = tail.isEmpty ? paragraph : tail + "\n\n" + paragraph
            }
        }
        if !current.isEmpty {
            result.append(current)
        }
        return result
    }

    /// Split text into paragraphs on blank lines (one or more), collapsing
    /// internal whitespace of each paragraph to a single space.
    static func splitParagraphs(_ text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: "\\n\\s*\\n") else {
            return [text.trimmingCharacters(in: .whitespacesAndNewlines)]
        }
        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        var paragraphs: [String] = []
        var start = 0
        for match in matches {
            let paragraph = nsText.substring(with: NSRange(location: start, length: match.range.location - start))
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            if !paragraph.isEmpty {
                paragraphs.append(paragraph)
            }
            start = match.range.location + match.range.length
        }
        let last = nsText.substring(with: NSRange(location: start, length: nsText.length - start))
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if !last.isEmpty {
            paragraphs.append(last)
        }
        return paragraphs
    }

    /// First non-empty line of the document (used as the display title).
    static func firstContentLine(_ text: String) -> String {
        text
            .split(separator: "\n", omittingEmptySubsequences: true)
            .first
            .map { $0.trimmingCharacters(in: .whitespaces) }
            ?? ""
    }

    private func loadDocs() {
        if let urls = Bundle.main.urls(forResourcesWithExtension: "md", subdirectory: "RAG") {
            for url in urls {
                if let text = try? String(contentsOf: url, encoding: .utf8) {
                    docs[url.lastPathComponent] = text
                }
            }
        }

        // Fallback for development when resources are missing from bundle.
        if docs.isEmpty {
            let fm = FileManager.default
            if let cwd = fm.currentDirectoryPath as String? {
                let localPath = URL(fileURLWithPath: cwd).appendingPathComponent("rag")
                if let files = try? fm.contentsOfDirectory(at: localPath, includingPropertiesForKeys: nil) {
                    for file in files where file.pathExtension == "md" {
                        if let text = try? String(contentsOf: file, encoding: .utf8) {
                            docs[file.lastPathComponent] = text
                        }
                    }
                }
            }
        }
    }
}
