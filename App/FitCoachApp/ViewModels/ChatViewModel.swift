import Foundation

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = [
        ChatMessage(role: .assistant, content: "I am your local fitness coach. Ask about training, recovery, or nutrition.")
    ]
    @Published var input: String = ""
    @Published var isLoading = false
    @Published var selectedReference: ChatReference?

    private let rag = RAGService.shared
    private let health = HealthDataService.shared
    #if USE_LLAMA_CPP
    private let localEngine = LocalGGUFModelEngine()
    #endif
    private let planStore: PlanStore

    private var toolWasCalled = false

    init(planStore: PlanStore) {
        self.planStore = planStore
        Task {
            await health.requestAuthorizationIfNeeded()
        }
    }

    func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        input = ""
        messages.append(ChatMessage(role: .user, content: text))

        Task {
            await runConversation(for: text)
        }
    }

    func markdownForSelectedReference() -> String {
        guard let selectedReference else { return "" }
        return rag.markdown(for: selectedReference.fileName) ?? "Document not found."
    }

    private func runConversation(for query: String) async {
        isLoading = true
        defer { isLoading = false }
        toolWasCalled = false

        let hits = rag.search(query: query, limit: 3)
        let refs = hits.map { ChatReference(fileName: $0.fileName, title: $0.title) }

        let context = hits.map { "[\($0.fileName)] \($0.excerpt)" }.joined(separator: "\n\n")
        let system = ChatMessage(
            role: .system,
            content: CoachPromptProvider.shared.systemPrompt() + "\n" + context
        )

        var convo = [system] + messages
        let tools = makeToolSpecs()

        // The on-device GGUF model is the only engine. There is no fallback.
        let result: (text: String, notices: [String])
        #if USE_LLAMA_CPP
        do {
            result = try await runToolLoop(engine: localEngine, convo: &convo, tools: tools)
        } catch let error as ModelEngineError {
            switch error {
            case .modelNotFound:
                result = ("The local model is not available yet. It will be downloaded automatically on first launch — please try again once the download has finished.", [])
            case .modelLoadFailed(let detail):
                result = ("The local model could not be loaded (\(detail)). Please delete the model and let it download again.", [])
            case .badResponse:
                result = ("The model returned an unexpected response. Please try again.", [])
            }
        } catch {
            result = ("The local model could not be used. Please try again.", [])
        }
        #else
        result = ("The local model is not available in this build. The app is built without the on-device inference engine (llama.cpp).", [])
        #endif

        messages.append(ChatMessage(role: .assistant, content: result.text, references: refs))
        appendToolNotices(result.notices)
    }

    /// Runs the tool-calling loop against `engine` and returns the final
    /// assistant text plus any tool notices.
    private func runToolLoop(engine: ModelEngine, convo: inout [ChatMessage], tools: [ToolSpec]) async throws -> (text: String, notices: [String]) {
        var notices: [String] = []
        var turn = try await engine.chat(messages: convo, tools: tools)
        var remainingToolRounds = 4

        while case let .toolRequest(calls, assistantText) = turn, remainingToolRounds > 0 {
            if let assistantText, !assistantText.isEmpty {
                convo.append(ChatMessage(role: .assistant, content: assistantText))
            }
            let handled = await handleToolCalls(calls, convo: &convo, notices: &notices)
            guard handled else { break }
            remainingToolRounds -= 1
            turn = try await engine.chat(messages: convo, tools: tools)
        }

        switch turn {
        case .assistant(let text):
            return (text, notices)
        case .toolRequest:
            return ("I could not complete the tool flow. Please try again.", notices)
        }
    }

    private func appendToolNotices(_ notices: [String]) {
        for notice in notices {
            messages.append(ChatMessage(role: .assistant, content: notice))
        }
    }

    private func makeToolSpecs() -> [ToolSpec] {
        [
            ToolSpec(
                type: "function",
                function: ToolFunction(
                    name: "get_user_health_data",
                    description: "Return latest user health metrics from Apple HealthKit.",
                    parameters: JSONSchema(type: "object", properties: [:], required: [])
                )
            ),
            ToolSpec(
                type: "function",
                function: ToolFunction(
                    name: "save_food_plan",
                    description: "Persist a food plan for the selected language.",
                    parameters: JSONSchema(
                        type: "object",
                        properties: [
                            "plan": JSONSchema(
                                type: "object",
                                properties: [
                                    "id": JSONSchema(type: "string"),
                                    "language": JSONSchema(type: "string"),
                                    "duration_days": JSONSchema(type: "integer"),
                                    "days": JSONSchema(
                                        type: "array",
                                        items: JSONSchema(
                                            type: "object",
                                            properties: [
                                                "day": JSONSchema(type: "string"),
                                                "breakfast": JSONSchema(type: "string"),
                                                "lunch": JSONSchema(type: "string"),
                                                "dinner": JSONSchema(type: "string")
                                            ],
                                            required: ["day", "breakfast", "lunch", "dinner"]
                                        )
                                    )
                                ],
                                required: ["id", "language", "duration_days", "days"]
                            )
                        ],
                        required: ["plan"]
                    )
                )
            ),
            ToolSpec(
                type: "function",
                function: ToolFunction(
                    name: "save_training_plan",
                    description: "Persist a training plan for the selected language.",
                    parameters: JSONSchema(
                        type: "object",
                        properties: [
                            "plan": JSONSchema(
                                type: "object",
                                properties: [
                                    "id": JSONSchema(type: "string"),
                                    "language": JSONSchema(type: "string"),
                                    "duration_days": JSONSchema(type: "integer"),
                                    "days": JSONSchema(
                                        type: "array",
                                        items: JSONSchema(
                                            type: "object",
                                            properties: [
                                                "day": JSONSchema(type: "string"),
                                                "title": JSONSchema(type: "string"),
                                                "duration_minutes": JSONSchema(type: "integer"),
                                                "frequency": JSONSchema(type: "string"),
                                                "training": JSONSchema(type: "string"),
                                                "focus": JSONSchema(type: "string"),
                                                "notes": JSONSchema(type: "string")
                                            ],
                                            required: ["day", "title", "duration_minutes", "frequency", "training", "focus", "notes"]
                                        )
                                    )
                                ],
                                required: ["id", "language", "duration_days", "days"]
                            )
                        ],
                        required: ["plan"]
                    )
                )
            )
        ]
    }

    private func handleToolCalls(_ calls: [LLMToolCall], convo: inout [ChatMessage], notices: inout [String]) async -> Bool {
        var called = false
        for call in calls {
            if call.function.name == "get_user_health_data" {
                if toolWasCalled {
                    continue
                }
                let data = await health.get_user_health_data()
                let payload = (try? String(data: JSONEncoder().encode(data), encoding: .utf8)) ?? "{}"
                convo.append(ChatMessage(role: .tool, content: payload))
                toolWasCalled = true
                called = true
                continue
            }

            if call.function.name == "save_food_plan",
               let raw = call.function.arguments.data(using: .utf8),
               let args = try? JSONDecoder().decode(FoodPlanToolArguments.self, from: raw) {
                planStore.saveFoodPlan(args.plan)
                let result = SavedToolResult(
                    status: "saved",
                    tool: "save_food_plan",
                    plan_id: args.plan.id,
                    duration_days: args.plan.duration_days,
                    language: args.plan.language
                )
                let payload = (try? String(data: JSONEncoder().encode(result), encoding: .utf8)) ?? "{\"status\":\"saved\"}"
                convo.append(ChatMessage(role: .tool, content: payload))
                notices.append("Saved food plan \"\(args.plan.id)\" (\(args.plan.duration_days) days, \(args.plan.language.uppercased())). You can view it in the Plans tab.")
                called = true
                continue
            }

            if call.function.name == "save_training_plan",
               let raw = call.function.arguments.data(using: .utf8),
               let args = try? JSONDecoder().decode(TrainingPlanToolArguments.self, from: raw) {
                planStore.saveTrainingPlan(args.plan)
                let result = SavedToolResult(
                    status: "saved",
                    tool: "save_training_plan",
                    plan_id: args.plan.id,
                    duration_days: args.plan.duration_days,
                    language: args.plan.language
                )
                let payload = (try? String(data: JSONEncoder().encode(result), encoding: .utf8)) ?? "{\"status\":\"saved\"}"
                convo.append(ChatMessage(role: .tool, content: payload))
                notices.append("Saved training plan \"\(args.plan.id)\" (\(args.plan.duration_days) days, \(args.plan.language.uppercased())). You can view it in the Plans tab.")
                called = true
            }
        }
        return called
    }
}
