import Foundation

// This engine depends on the llama.cpp C API, provided by `llama.xcframework`
// (App/FitCoachApp/Frameworks, see App/README.md). It is only compiled when the
// `USE_LLAMA_CPP` compilation condition is set, which the app target does by
// default. Without llama.cpp the app still builds; ChatViewModel then reports
// that the local model is unavailable.
#if USE_LLAMA_CPP
import llama

/// On-device GGUF inference engine backed by the llama.cpp C API.
///
/// API generation: this file uses the current llama.cpp API
/// (`llama_model_load_from_file`, `llama_init_from_model`, `llama_vocab_is_eog`).
///
/// Tool calling: GGUF models do not natively support OpenAI-style tool calls.
/// This engine injects a strict tool protocol into the prompt and parses a
/// fenced ```tool JSON block from the model output into `.toolRequest`.
final class LocalGGUFModelEngine: ModelEngine {
    // MARK: - Configuration

    let modelPath: URL?
    let contextSize: Int32
    let batchSize: Int32
    let maxTokens: Int32
    let temperature: Float
    /// Used while tools are offered: tool-call JSON needs near-greedy decoding.
    let toolTemperature: Float
    let topK: Int32
    let topP: Float

    // MARK: - llama.cpp state (touched only on engineQueue)

    private var model: OpaquePointer?
    private var ctx: OpaquePointer?
    private var sampler: UnsafeMutablePointer<llama_sampler>?
    private var toolSampler: UnsafeMutablePointer<llama_sampler>?
    private var backendInitialized = false
    /// Tokens currently held in the KV cache (prompt + generated), used to skip
    /// re-evaluating the shared prefix of consecutive prompts.
    private var cachedTokens: [llama_token] = []

    /// Serializes all llama.cpp calls — a context is not thread-safe.
    private let engineQueue = DispatchQueue(label: "fitcoach.gguf.engine")

    init(
        modelPath: URL? = nil,
        contextSize: Int32 = 4096,
        batchSize: Int32 = 512,
        maxTokens: Int32 = 512,
        temperature: Float = 0.6,
        toolTemperature: Float = 0.15,
        topK: Int32 = 40,
        topP: Float = 0.9
    ) {
        self.modelPath = modelPath ?? Self.defaultModelPath()
        self.contextSize = contextSize
        self.batchSize = batchSize
        self.maxTokens = maxTokens
        self.temperature = temperature
        self.toolTemperature = toolTemperature
        self.topK = topK
        self.topP = topP
    }

    /// 12 GB devices report slightly less than 12 * 2^30 bytes of physical memory.
    static let minimumPhysicalMemory: UInt64 = 11_000_000_000

    /// Bundle resource `model.gguf` first, then Application Support fallback.
    static func defaultModelPath() -> URL? {
        if let url = Bundle.main.url(forResource: "model", withExtension: "gguf") {
            return url
        }
        if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            return support.appendingPathComponent("FitCoachApp/model.gguf")
        }
        return nil
    }

    var isLoaded: Bool {
        engineQueue.sync { model != nil }
    }

    // MARK: - ModelEngine

    func chat(
        messages: [ChatMessage],
        tools: [ToolSpec],
        temperature: Float?,
        progress: (@Sendable (GenerationProgress) -> Void)?
    ) async throws -> LLMTurn {
        try await withCheckedThrowingContinuation { continuation in
            engineQueue.async {
                do {
                    let turn = try self.generate(
                        messages: messages,
                        tools: tools,
                        temperature: temperature,
                        progress: progress
                    )
                    continuation.resume(returning: turn)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    deinit {
        engineQueue.sync { self.teardown() }
    }

    // MARK: - Loading

    private func ensureLoaded(progress: (@Sendable (GenerationProgress) -> Void)?) throws {
        guard model == nil else { return }
        guard let path = modelPath, FileManager.default.fileExists(atPath: path.path) else {
            throw ModelEngineError.modelNotFound(modelPath?.path ?? "no model path configured")
        }
        // The ~6.7 GB Q6_K model needs ~7.5 GB at runtime: refuse early on devices with less RAM
        // instead of being killed by the system (simulator/Mac report plenty of memory).
        if ProcessInfo.processInfo.physicalMemory < Self.minimumPhysicalMemory {
            throw ModelEngineError.modelLoadFailed("Not enough memory: this model needs a device with at least 12 GB RAM (iPad Pro M4/M5 or newer).")
        }
        progress?(.loadingModel)

        if !backendInitialized {
            llama_backend_init()
            backendInitialized = true
        }

        var modelParams = llama_model_default_params()
        #if targetEnvironment(simulator)
        modelParams.n_gpu_layers = 0 // Metal is not usable in the simulator
        #else
        modelParams.n_gpu_layers = 999 // offload everything to the GPU (Metal)
        #endif
        guard let m = llama_model_load_from_file(path.path, modelParams) else {
            throw ModelEngineError.modelLoadFailed(path.path)
        }

        var ctxParams = llama_context_default_params()
        ctxParams.n_ctx = UInt32(contextSize)
        ctxParams.n_batch = UInt32(batchSize)
        // Leave a couple of cores free; efficiency cores slow down the CPU path.
        let threads = Int32(max(1, min(8, ProcessInfo.processInfo.activeProcessorCount - 2)))
        ctxParams.n_threads = threads
        ctxParams.n_threads_batch = threads
        guard let c = llama_init_from_model(m, ctxParams) else {
            llama_model_free(m)
            throw ModelEngineError.modelLoadFailed(path.path)
        }

        guard let chain = Self.makeSampler(temperature: temperature, topK: topK, topP: topP),
              let toolChain = Self.makeSampler(temperature: toolTemperature, topK: topK, topP: topP) else {
            llama_free(c)
            llama_model_free(m)
            throw ModelEngineError.modelLoadFailed("sampler chain init failed")
        }

        self.model = m
        self.ctx = c
        self.sampler = chain
        self.toolSampler = toolChain
    }

    private static func makeSampler(temperature: Float, topK: Int32, topP: Float) -> UnsafeMutablePointer<llama_sampler>? {
        guard let chain = llama_sampler_chain_init(llama_sampler_chain_default_params()) else { return nil }
        // llama_sampler_chain_add takes ownership of each sampler.
        llama_sampler_chain_add(chain, llama_sampler_init_top_k(topK))
        llama_sampler_chain_add(chain, llama_sampler_init_top_p(topP, 0))
        llama_sampler_chain_add(chain, llama_sampler_init_temp(temperature))
        llama_sampler_chain_add(chain, llama_sampler_init_dist(LLAMA_DEFAULT_SEED))
        return chain
    }

    private func teardown() {
        if let toolSampler {
            llama_sampler_free(toolSampler)
            self.toolSampler = nil
        }
        if let sampler {
            llama_sampler_free(sampler)
            self.sampler = nil
        }
        if let ctx {
            llama_free(ctx)
            self.ctx = nil
        }
        if let model {
            llama_model_free(model)
            self.model = nil
        }
    }

    // MARK: - Generation

    private func generate(
        messages: [ChatMessage],
        tools: [ToolSpec],
        temperature requestedTemperature: Float?,
        progress: (@Sendable (GenerationProgress) -> Void)?
    ) throws -> LLMTurn {
        try ensureLoaded(progress: progress)
        guard let model, let ctx, let answerSampler = sampler, let toolSampler else {
            throw ModelEngineError.modelLoadFailed("model not loaded")
        }
        guard let vocab = llama_model_get_vocab(model) else {
            throw ModelEngineError.modelLoadFailed("model has no vocab")
        }

        // A caller-supplied temperature gets a throwaway chain; the cached chains stay untouched.
        var temporarySampler: UnsafeMutablePointer<llama_sampler>?
        defer { if let temporarySampler { llama_sampler_free(temporarySampler) } }
        let activeSampler: UnsafeMutablePointer<llama_sampler>
        if !tools.isEmpty {
            activeSampler = toolSampler
        } else if let requestedTemperature, requestedTemperature != temperature {
            guard let chain = Self.makeSampler(temperature: requestedTemperature, topK: topK, topP: topP) else {
                throw ModelEngineError.modelLoadFailed("sampler chain init failed")
            }
            temporarySampler = chain
            activeSampler = chain
        } else {
            activeSampler = answerSampler
        }

        let prompt = makePrompt(messages: messages, tools: tools, model: model)
        let maxPromptTokens = Int32(llama_n_ctx(ctx)) - 1
        var tokens = tokenize(prompt, vocab: vocab, maxTokens: maxPromptTokens)
        guard !tokens.isEmpty else {
            throw ModelEngineError.badResponse
        }

        // Reuse the KV cache for the prefix shared with the previous prompt
        // (tool instructions + coach system prompt). At least one token is
        // always re-evaluated so that logits are available for sampling.
        let memory = llama_get_memory(ctx)
        var reuse = 0
        let limit = min(cachedTokens.count, tokens.count - 1)
        while reuse < limit && cachedTokens[reuse] == tokens[reuse] { reuse += 1 }
        if reuse < cachedTokens.count || reuse == 0 {
            if reuse == 0 || !llama_memory_seq_rm(memory, 0, llama_pos(reuse), -1) {
                llama_memory_clear(memory, true)
                reuse = 0
            }
        }
        cachedTokens = Array(tokens.prefix(reuse))
        progress?(.readingPrompt(tokens: tokens.count, reused: reuse))

        // Prompt evaluation in n_batch chunks.
        let nBatch = Int(llama_n_batch(ctx))
        var offset = reuse
        while offset < tokens.count {
            let n = min(nBatch, tokens.count - offset)
            var rc: Int32 = 0
            tokens.withUnsafeMutableBufferPointer { buf in
                // llama_batch_get_one wraps the pointer; it must not be freed.
                let batch = llama_batch_get_one(buf.baseAddress!.advanced(by: offset), Int32(n))
                rc = llama_decode(ctx, batch)
            }
            guard rc == 0 else {
                resetCache()
                throw ModelEngineError.modelLoadFailed("prompt decode failed (rc=\(rc))")
            }
            cachedTokens.append(contentsOf: tokens[offset..<(offset + n)])
            offset += n
        }

        // Token generation. Pieces are collected as bytes because a single
        // character can be split across several tokens.
        var outputBytes: [UInt8] = []
        let pieceCapacity = 256
        let pieceBuf = UnsafeMutablePointer<CChar>.allocate(capacity: pieceCapacity)
        defer { pieceBuf.deallocate() }
        let generationStart = Date()
        var generated = 0

        for _ in 0..<Int(maxTokens) {
            let token = llama_sampler_sample(activeSampler, ctx, -1)
            if llama_vocab_is_eog(vocab, token) { break }

            // llama_token_to_piece does NOT null-terminate.
            let len = llama_token_to_piece(vocab, token, pieceBuf, Int32(pieceCapacity), 0, false)
            if len > 0 {
                let bytes = UnsafeBufferPointer(start: pieceBuf, count: Int(len))
                outputBytes.append(contentsOf: bytes.map { UInt8(bitPattern: $0) })
            }
            generated += 1

            let output = String(decoding: outputBytes, as: UTF8.self)
            if let progress {
                let elapsed = max(Date().timeIntervalSince(generationStart), 0.001)
                // Hide a trailing, still-incomplete multi-byte character.
                let shown = output.hasSuffix("\u{FFFD}") ? String(output.dropLast()) : output
                progress(.generating(text: shown, tokens: generated, tokensPerSecond: Double(generated) / elapsed))
            }

            // Stop early once a complete tool block is present.
            if GGUFToolProtocol.hasCompleteToolBlock(output) { break }

            var t = token
            let rc = withUnsafeMutablePointer(to: &t) { ptr in
                llama_decode(ctx, llama_batch_get_one(ptr, 1))
            }
            guard rc == 0 else {
                resetCache()
                break
            }
            cachedTokens.append(token)
        }

        let trimmed = String(decoding: outputBytes, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let (calls, assistantText) = GGUFToolProtocol.parseToolCall(trimmed, allowedTools: tools.map(\.function.name)) {
            return .toolRequest(calls: calls, assistantText: assistantText)
        }
        return .assistant(text: trimmed)
    }

    private func resetCache() {
        if let ctx { llama_memory_clear(llama_get_memory(ctx), true) }
        cachedTokens = []
    }

    // MARK: - Prompt building

    private func makePrompt(messages: [ChatMessage], tools: [ToolSpec], model: OpaquePointer) -> String {
        var msgs = messages
        if !tools.isEmpty {
            msgs.insert(ChatMessage(role: .system, content: GGUFToolProtocol.toolInstructions(tools)), at: 0)
        }

        if let tmpl = llama_model_chat_template(model, nil) {
            // Qwen3 (thinking-capable template): render the prompt exactly as in training.
            if String(cString: tmpl).contains("enable_thinking") {
                return Self.qwen3Prompt(messages: msgs)
            }

            // Keep C strings alive for the duration of the template call.
            var cStrings: [UnsafeMutablePointer<CChar>] = []
            for m in msgs {
                cStrings.append(strdup(m.role.rawValue)!)
                cStrings.append(strdup(m.content)!)
            }
            defer { cStrings.forEach { free($0) } }

            var cMsgs: [llama_chat_message] = []
            var i = 0
            for _ in msgs {
                cMsgs.append(llama_chat_message(role: cStrings[i], content: cStrings[i + 1]))
                i += 2
            }

            let size = cMsgs.withUnsafeBufferPointer { ptr in
                llama_chat_apply_template(tmpl, ptr.baseAddress, ptr.count, true, nil, 0)
            }
            if size > 0 {
                var buf = [CChar](repeating: 0, count: Int(size) + 1)
                let written = cMsgs.withUnsafeBufferPointer { ptr in
                    buf.withUnsafeMutableBufferPointer { out in
                        llama_chat_apply_template(tmpl, ptr.baseAddress, ptr.count, true, out.baseAddress, Int32(out.count))
                    }
                }
                if written > 0 {
                    return String(decoding: buf.prefix(Int(written)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
                }
            }
        }

        // Fallback for models without a usable chat template.
        return msgs.map { "\n\n### \($0.role.rawValue)\n\($0.content)" }.joined() + "\n\n### assistant\n"
    }

    /// ChatML as rendered by `training/chatml.py` (`render_chatml`):
    /// - tool results are sent as a user turn wrapped in `<tool_response>` (Qwen convention),
    /// - every assistant turn starts with an empty think block, so thinking stays off.
    ///   The generation prompt ends with that block as well and the model continues after it.
    static func qwen3Prompt(messages: [ChatMessage]) -> String {
        let emptyThink = "<think>\n\n</think>\n\n"
        var out = ""
        for m in messages {
            switch m.role {
            case .system:
                out += "<|im_start|>system\n\(m.content)<|im_end|>\n"
            case .user:
                out += "<|im_start|>user\n\(m.content)<|im_end|>\n"
            case .tool:
                out += "<|im_start|>user\n<tool_response>\n\(m.content)\n</tool_response><|im_end|>\n"
            case .assistant:
                out += "<|im_start|>assistant\n\(emptyThink)\(m.content)<|im_end|>\n"
            }
        }
        return out + "<|im_start|>assistant\n" + emptyThink
    }

    private func tokenize(_ text: String, vocab: OpaquePointer, maxTokens: Int32) -> [llama_token] {
        var text = text
        for _ in 0..<3 {
            let utf8 = Array(text.utf8)
            var buffer = [llama_token](repeating: 0, count: Int(maxTokens))
            let needed = utf8.withUnsafeBufferPointer { buf in
                buffer.withUnsafeMutableBufferPointer { out in
                    llama_tokenize(vocab, buf.baseAddress, Int32(buf.count), out.baseAddress, Int32(out.count), false, true)
                }
            }
            if needed >= 0 {
                return Array(buffer.prefix(Int(needed)))
            }
            // Prompt too long: keep the head (system rules) and the tail (recent turns).
            let required = needed == Int32.min ? Int.max : Int(-needed)
            let excess = max(required - Int(maxTokens), 1)
            let head = String(text.prefix(text.count / 4))
            let tail = String(text.suffix(text.count - max(text.count / 4, excess * 2)))
            text = head + "\n[...]\n" + tail
        }
        return []
    }

}

#endif // USE_LLAMA_CPP
