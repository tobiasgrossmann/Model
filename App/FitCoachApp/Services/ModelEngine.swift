import Foundation

/// Live progress reported by an engine while it works on a turn.
enum GenerationProgress: Sendable {
    /// The model file is being loaded into memory (first request only).
    case loadingModel
    /// The prompt is being evaluated. `reused` tokens came from the KV cache.
    case readingPrompt(tokens: Int, reused: Int)
    /// Token generation. `text` is the cumulative raw output so far.
    case generating(text: String, tokens: Int, tokensPerSecond: Double)
}

protocol ModelEngine {
    /// Runs one turn. `progress` is called from the engine's own thread.
    func chat(
        messages: [ChatMessage],
        tools: [ToolSpec],
        progress: (@Sendable (GenerationProgress) -> Void)?
    ) async throws -> LLMTurn
}

extension ModelEngine {
    func chat(messages: [ChatMessage], tools: [ToolSpec]) async throws -> LLMTurn {
        try await chat(messages: messages, tools: tools, progress: nil)
    }
}

enum ModelEngineError: Error {
    case badResponse
    case modelNotFound(String)
    case modelLoadFailed(String)
}
