// End-to-end check of the real LocalGGUFModelEngine against a real GGUF file on macOS.
// Build + run: tests/swift/LlamaEngineHarness/run.sh [path/to/model.gguf]
import Foundation

let path = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/Users/tobiasgrossmann/REPO/Model/model.gguf"
let engine = LocalGGUFModelEngine(modelPath: URL(fileURLWithPath: path), contextSize: 2048, maxTokens: 160)

func run(_ title: String, _ messages: [ChatMessage], tools: [ToolSpec] = []) async {
    let start = Date()
    do {
        let turn = try await engine.chat(messages: messages, tools: tools)
        let secs = String(format: "%.1f", Date().timeIntervalSince(start))
        switch turn {
        case .assistant(let text):
            print("[\(title)] (\(secs)s) assistant: \(text)\n")
        case .toolRequest(let calls, let text):
            print("[\(title)] (\(secs)s) TOOL CALLS: \(calls.map { "\($0.function.name) \($0.function.arguments)" }) text=\(text ?? "-")\n")
        }
    } catch {
        print("[\(title)] FAILED: \(error)")
        exit(1)
    }
}

let healthTool = ToolSpec(
    type: "function",
    function: ToolFunction(
        name: "get_user_health_data",
        description: "Returns the user's recent exercise minutes, active energy and heart rate.",
        parameters: JSONSchema(type: "object", properties: [:], required: [])
    )
)

Task {
    await run("smalltalk", [
        ChatMessage(role: .system, content: "Du bist ein hilfreicher Fitness-Coach. Antworte kurz auf Deutsch."),
        ChatMessage(role: .user, content: "Wie gehts dir?"),
    ])
    await run("tool", [
        ChatMessage(role: .system, content: "Du bist ein Fitness-Coach. Nutze Tools, wenn du Gesundheitsdaten brauchst."),
        ChatMessage(role: .user, content: "Wie viele Trainingsminuten hatte ich diese Woche? Schau in meine Gesundheitsdaten."),
    ], tools: [healthTool])
    exit(0)
}
RunLoop.main.run()
