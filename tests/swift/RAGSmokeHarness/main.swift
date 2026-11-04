// Runs the real RAGService scoring against the real rag/ markdown documents (no XCTest needed).
//
//   swiftc App/FitCoachApp/Services/RAGService.swift App/FitCoachApp/Models/ChatModels.swift \
//     tests/swift/RAGSmokeHarness/main.swift -o /tmp/rag_smoke && /tmp/rag_smoke rag
import Foundation

let dir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "rag")
let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
var chunks: [RAGService.Chunk] = []
for file in files.filter({ $0.pathExtension == "md" }).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
    guard let body = try? String(contentsOf: file, encoding: .utf8) else { continue }
    let title = RAGService.firstContentLine(body).replacingOccurrences(of: "#", with: "").trimmingCharacters(in: .whitespaces)
    for (i, text) in RAGService.splitIntoChunks(body, chunkChars: 900, overlapChars: 120).enumerated() {
        chunks.append(RAGService.Chunk(fileName: file.lastPathComponent, chunkIndex: i, title: title, text: text, tokens: Set(RAGService.tokens(text))))
    }
}
print("indexed \(chunks.count) chunks from \(files.count) files")

var failed = false
func check(_ query: String, expectEmpty: Bool) {
    let hits = RAGService.shared.search(query: query, limit: 3, chunks: chunks)
    print("\(query.padding(toLength: 40, withPad: " ", startingAt: 0)) -> \(hits.map { "\($0.fileName) (\($0.score))" })")
    if expectEmpty && !hits.isEmpty { failed = true }
    if !expectEmpty && hits.isEmpty { failed = true }
}

check("Wie gehts dir", expectEmpty: true)
check("Hallo", expectEmpty: true)
check("Wie geht es dir heute?", expectEmpty: true)
check("Wie viel Protein brauche ich nach dem Krafttraining?", expectEmpty: false)
check("Hilft Intervallfasten beim Abnehmen?", expectEmpty: false)
exit(failed ? 1 : 0)
