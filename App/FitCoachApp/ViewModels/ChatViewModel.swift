import Foundation

@MainActor
final class ChatViewModel: ObservableObject {
    /// Conversation without the welcome text (the view shows that separately,
    /// so it is never sent to the model).
    @Published var messages: [ChatMessage] = []
    @Published var input: String = ""
    @Published var isLoading = false
    @Published var selectedReference: ChatReference?

    /// Live state while the model is working (cleared when the turn is done).
    @Published var liveStatus = ""
    @Published var liveThinking = ""
    @Published var liveAnswer = ""

    private let rag = RAGService.shared
    private let health = HealthDataService.shared
    #if USE_LLAMA_CPP
    private let localEngine = LocalGGUFModelEngine()
    #endif
    private let planStore: PlanStore

    private var toolWasCalled = false
    /// Language of the latest user message (app language when unclear). Drives the coach prompt and saved plans.
    private var responseLanguage: AppLanguage = .current
    /// The on-device engine, shared with the shopping extraction so the model is
    /// loaded only once. Nil in builds without llama.cpp.
    var engine: (any ModelEngine)? {
        #if USE_LLAMA_CPP
        localEngine
        #else
        nil
        #endif
    }

    /// Max. number of recent messages sent to the model. Keeps the prompt
    /// inside the 4096-token context instead of relying on mid-prompt truncation.
    static let maxHistoryMessages = 12
    /// Set when a plan was saved in the current tool round. The chat answer is
    /// then built from the saved data instead of asking the model to
    /// re-describe the plan (it tends to describe something different).
    private var savedPlanSummary: String?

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
        return rag.markdown(for: selectedReference.fileName) ?? L10n.string(.documentNotFound)
    }

    /// Starts a fresh conversation. Saved plans are kept.
    func newChat() {
        guard !isLoading else { return }
        messages = []
        input = ""
        selectedReference = nil
    }

    /// The fine-tuning data starts every conversation with this assistant turn
    /// right after the system prompt (see docs/generator.md). It is sent to the
    /// model but never shown in the UI, so the prompt matches the training format.
    static let trainingGreeting = ChatMessage(
        role: .assistant,
        content: "I am your local fitness coach. Ask about training, recovery, or nutrition."
    )

    /// The most recent messages that are sent to the model.
    static func historyWindow(_ messages: [ChatMessage]) -> [ChatMessage] {
        Array(messages.suffix(maxHistoryMessages))
    }

    private func runConversation(for query: String) async {
        isLoading = true
        liveStatus = L10n.string(.statusStarting)
        liveThinking = ""
        liveAnswer = ""
        defer {
            isLoading = false
            liveStatus = ""
            liveThinking = ""
            liveAnswer = ""
        }
        toolWasCalled = false
        savedPlanSummary = nil

        let hits = rag.search(query: query, limit: 3)
        let refs = hits.map { ChatReference(fileName: $0.fileName, title: $0.title) }

        responseLanguage = AppLanguage.detect(in: query, fallback: .current)
        let context = hits.map { "[\($0.fileName)] \($0.excerpt)" }.joined(separator: "\n\n")
        let system = ChatMessage(
            role: .system,
            content: CoachPromptProvider.shared.systemPrompt(locale: responseLanguage.rawValue) + "\n" + context
        )

        var convo = [system, Self.trainingGreeting] + Self.historyWindow(messages)
        let tools = makeToolSpecs()

        // The on-device GGUF model is the only engine. There is no fallback.
        let result: (text: String, thinking: String?, notices: [String])
        #if USE_LLAMA_CPP
        do {
            result = try await runToolLoop(engine: localEngine, convo: &convo, tools: tools)
        } catch let error as ModelEngineError {
            switch error {
            case .modelNotFound:
                result = (L10n.string(.errModelUnavailable), nil, [])
            case .modelLoadFailed(let detail):
                result = (L10n.string(.errModelLoad, detail), nil, [])
            case .badResponse:
                result = (L10n.string(.errBadResponse), nil, [])
            }
        } catch {
            result = (L10n.string(.errGeneric), nil, [])
        }
        #else
        result = (L10n.string(.errNoEngine), nil, [])
        #endif

        let citedRefs = refs.filter { answerCites(result.text, ref: $0) }
        messages.append(ChatMessage(role: .assistant, content: result.text, references: citedRefs, thinking: result.thinking))
        appendToolNotices(result.notices)
    }

    /// Runs the tool-calling loop against `engine` and returns the final
    /// assistant text plus any tool notices.
    private func runToolLoop(engine: ModelEngine, convo: inout [ChatMessage], tools: [ToolSpec]) async throws -> (text: String, thinking: String?, notices: [String]) {
        var notices: [String] = []
        let progress = makeProgressHandler()
        var turn = try await engine.chat(messages: convo, tools: tools, progress: progress)
        let saveFailedText = L10n.string(.saveFailed)

        // The model sometimes claims "saved" without calling the tool.
        // Ask once more for a tool block; never show a false confirmation.
        if case .assistant = turn, userAskedToSave(convo) {
            liveStatus = L10n.string(.statusSavingPlan)
            var retry = convo
            retry.append(ChatMessage(
                role: .system,
                content: "The user wants the plan discussed above to be saved. Reply now ONLY with one tool block (save_food_plan or save_training_plan) containing that plan. No other text."
            ))
            turn = try await engine.chat(messages: retry, tools: tools, progress: progress)
            if case .assistant = turn {
                return (saveFailedText, nil, notices)
            }
        }
        var remainingToolRounds = 4

        while case let .toolRequest(calls, assistantText) = turn, remainingToolRounds > 0 {
            if let assistantText {
                let visible = GGUFToolProtocol.splitThinking(assistantText).answer
                if !visible.isEmpty {
                    convo.append(ChatMessage(role: .assistant, content: visible))
                }
            }
            liveStatus = L10n.string(.statusRunningTool)
            let callIndex = convo.count
            let handled = await handleToolCalls(calls, convo: &convo, notices: &notices)
            if handled, convo.count > callIndex {
                // Show the model its own call before the result, as in the training data.
                convo.insert(
                    ChatMessage(role: .assistant, content: GGUFToolProtocol.toolBlock(calls)),
                    at: callIndex
                )
            }
            if !handled, calls.contains(where: { $0.function.name.hasPrefix("save_") }) {
                return (saveFailedText, nil, notices)
            }
            guard handled else { break }
            if let summary = savedPlanSummary {
                return (summary, nil, notices)
            }
            remainingToolRounds -= 1
            turn = try await engine.chat(messages: convo, tools: tools, progress: progress)
        }

        switch turn {
        case .assistant(let text):
            let split = GGUFToolProtocol.splitThinking(text)
            let answer = split.answer.isEmpty ? (split.thinking ?? text) : split.answer
            return (answer, split.thinking, notices)
        case .toolRequest:
            // Dead end (tool call unusable, repeated or too many rounds):
            // ask once more without tools so the user still gets an answer.
            if case .assistant(let text) = try await engine.chat(messages: convo, tools: [], progress: progress) {
                let split = GGUFToolProtocol.splitThinking(text)
                let answer = split.answer.isEmpty ? (split.thinking ?? text) : split.answer
                return (answer, split.thinking, notices)
            }
            return (L10n.string(.toolFlowFailed), nil, notices)
        }
    }

    /// True when the latest user message asks to save something.
    private func userAskedToSave(_ convo: [ChatMessage]) -> Bool {
        guard let last = convo.last(where: { $0.role == .user })?.content.lowercased() else { return false }
        return ["speicher", "save", "enregistr", "sauvegard", "salva", "memorizz"].contains { last.contains($0) }
    }

    /// True when the answer mentions the document (file name without extension).
    private func answerCites(_ answer: String, ref: ChatReference) -> Bool {
        let stem = ref.fileName.split(separator: ".").first.map(String.init) ?? ref.fileName
        return answer.contains(stem)
    }

    /// Progress callback handed to the engine. It runs on the engine's queue,
    /// so updates are forwarded to the main actor in order.
    private func makeProgressHandler() -> @Sendable (GenerationProgress) -> Void {
        { [weak self] progress in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.apply(progress)
                }
            }
        }
    }

    private func apply(_ progress: GenerationProgress) {
        guard isLoading else { return }
        switch progress {
        case .loadingModel:
            liveStatus = L10n.string(.statusLoadingModel)
        case .readingPrompt(let tokens, let reused):
            liveThinking = ""
            liveAnswer = ""
            liveStatus = reused > 0
                ? L10n.string(.statusReadingPromptNew, tokens - reused, tokens)
                : L10n.string(.statusReadingPrompt, tokens)
        case .generating(let text, let tokens, let tokensPerSecond):
            let split = GGUFToolProtocol.splitThinking(text)
            let visible = GGUFToolProtocol.visiblePrefix(split.answer)
            liveThinking = split.thinking ?? ""
            liveAnswer = visible.text
            let phase: String
            if visible.toolCallStarted {
                phase = L10n.string(.statusPreparingTool)
            } else if split.thinking != nil && visible.text.isEmpty {
                phase = L10n.string(.statusThinking)
            } else {
                phase = L10n.string(.statusWriting)
            }
            liveStatus = "\(phase) " + L10n.string(.statusStats, tokens, tokensPerSecond)
        }
    }

    private func appendToolNotices(_ notices: [String]) {
        for notice in notices {
            messages.append(ChatMessage(role: .assistant, content: notice))
        }
    }

    private func makeToolSpecs() -> [ToolSpec] {
        GGUFToolProtocol.appToolSpecs()
    }

    private func handleToolCalls(_ calls: [LLMToolCall], convo: inout [ChatMessage], notices: inout [String]) async -> Bool {
        var called = false
        for call in calls {
            if call.function.name == "get_user_health_data" {
                if toolWasCalled {
                    continue
                }
                let data = await health.get_user_health_data()
                let payload = data.toolPayload(healthDataAvailable: health.isHealthDataAvailable)
                convo.append(ChatMessage(role: .tool, content: payload))
                toolWasCalled = true
                called = true
                continue
            }

            if call.function.name == "save_food_plan",
               case let days = PlanArgumentParser.foodDays(from: call.function.arguments),
               !days.isEmpty {
                // Id, length and language are set by the app: the model tends
                // to copy schema placeholders ("string") and miscount days.
                let plan = FoodPlan(
                    id: "food-\(Int(Date().timeIntervalSince1970))",
                    language: responseLanguage.rawValue,
                    duration_days: days.count,
                    days: days
                )
                planStore.saveFoodPlan(plan)
                let result = SavedToolResult(
                    status: "saved",
                    tool: "save_food_plan",
                    plan_id: plan.id,
                    duration_days: plan.duration_days,
                    language: plan.language
                )
                let payload = (try? String(data: JSONEncoder().encode(result), encoding: .utf8)) ?? "{\"status\":\"saved\"}"
                convo.append(ChatMessage(role: .tool, content: payload))
                notices.append(L10n.string(.noticeFoodSaved))
                savedPlanSummary = plan.days
                    .map { "\($0.day): \($0.breakfast) / \($0.lunch) / \($0.dinner)" }
                    .joined(separator: "\n")
                called = true
                continue
            }

            if call.function.name == "save_training_plan",
               case let days = PlanArgumentParser.trainingDays(from: call.function.arguments),
               !days.isEmpty {
                let plan = TrainingPlan(
                    id: "training-\(Int(Date().timeIntervalSince1970))",
                    language: responseLanguage.rawValue,
                    duration_days: days.count,
                    days: days
                )
                planStore.saveTrainingPlan(plan)
                let result = SavedToolResult(
                    status: "saved",
                    tool: "save_training_plan",
                    plan_id: plan.id,
                    duration_days: plan.duration_days,
                    language: plan.language
                )
                let payload = (try? String(data: JSONEncoder().encode(result), encoding: .utf8)) ?? "{\"status\":\"saved\"}"
                convo.append(ChatMessage(role: .tool, content: payload))
                notices.append(L10n.string(.noticeTrainingSaved))
                savedPlanSummary = plan.days
                    .map { "\($0.day): \($0.title) – \($0.duration_minutes) min, \($0.frequency), \($0.focus)" }
                    .joined(separator: "\n")
                called = true
            }
        }
        return called
    }
}
