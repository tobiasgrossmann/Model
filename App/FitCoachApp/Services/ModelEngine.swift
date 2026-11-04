import Foundation

protocol ModelEngine {
    func chat(messages: [ChatMessage], tools: [ToolSpec]) async throws -> LLMTurn
}

enum ModelEngineError: Error {
    case badResponse
    case modelNotFound(String)
    case modelLoadFailed(String)
}
