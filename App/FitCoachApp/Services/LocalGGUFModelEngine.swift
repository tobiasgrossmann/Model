import Foundation

// This engine depends on the llama.cpp C API (linked via a bridging header and
// static libraries). It is only compiled when the `USE_LLAMA_CPP` compilation
// condition is set (see the app target's SWIFT_ACTIVE_COMPILATION_CONDITIONS).
// Without llama.cpp the app still builds and runs using the remote engine and
// the rule-based fallback in ChatViewModel.
#if USE_LLAMA_CPP

/// On-device GGUF inference engine backed by the llama.cpp C API.
///
/// Requirements (see App/README.md for build steps):
/// - Build llama.cpp as a static library for iOS (CMake, arm64-apple-ios).
/// - Link `libllama.a` plus the ggml libraries into the app target.
/// - Add a bridging header that includes `llama.h`.
///
/// API generation: this file uses the current llama.cpp master API
/// (`llama_model_load_from_file`, `llama_init_from_model`, `llama_vocab_is_eog`).
/// If you link an older release, swap in the deprecated names
/// (`llama_load_model_from_file`, `llama_new_context_with_model`, `llama_token_is_eog`).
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
    let topK: Int32
    let topP: Float

    // MARK: - llama.cpp state (touched only on engineQueue)

    private var model: UnsafeMutablePointer<llama_model>?
    private var ctx: UnsafeMutablePointer<llama_context>?
    private var sampler: UnsafeMutablePointer<llama_sampler>?
    private var backendInitialized = false

    /// Serializes all llama.cpp calls — a context is not thread-safe.
    private let engineQueue = DispatchQueue(label: "fitcoach.gguf.engine")

    init(
        modelPath: URL? = nil,
        contextSize: Int32 = 4096,
        batchSize: Int32 = 512,
        maxTokens: Int32 = 512,
        temperature: Float = 0.8,
        topK: Int32 = 40,
        topP: Float = 0.9
    ) {
        self.modelPath = modelPath ?? Self.defaultModelPath()
        self.contextSize = contextSize
        self.batchSize = batchSize
        self.maxTokens = maxTokens
        self.temperature = temperature
        self.topK = topK
        self.topP = topP
    }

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

    func chat(messages: [ChatMessage], tools: [ToolSpec]) async throws -> LLMTurn {
        try await withCheckedThrowingContinuation { continuation in
            engineQueue.async {
                do {
                    let turn = try self.generate(messages: messages, tools: tools)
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

    private func ensureLoaded() throws {
        guard model == nil else { return }
        guard let path = modelPath, FileManager.default.fileExists(atPath: path.path) else {
            throw ModelEngineError.modelNotFound(modelPath?.path ?? "no model path configured")
        }

        if !backendInitialized {
            llama_backend_init()
            backendInitialized = true
        }

        var modelParams = llama_model_default_params()
        modelParams.n_gpu_layers = 0 // CPU-only on device
        guard let m = llama_model_load_from_file(path.path, modelParams) else {
            throw ModelEngineError.modelLoadFailed(path.path)
        }

        var ctxParams = llama_context_default_params()
        ctxParams.n_ctx = UInt32(contextSize)
        ctxParams.n_batch = UInt32(batchSize)
        let threads = Int32(ProcessInfo.processInfo.activeProcessorCount)
        ctxParams.n_threads = threads
        ctxParams.n_threads_batch = threads
        guard let c = llama_init_from_model(m, ctxParams) else {
            llama_model_free(m)
            throw ModelEngineError.modelLoadFailed(path.path)
        }

        guard let chain = llama_sampler_chain_init(llama_sampler_chain_default_params()) else {
            llama_free(c)
            llama_model_free(m)
            throw ModelEngineError.modelLoadFailed("sampler chain init failed")
        }
        // llama_sampler_chain_add takes ownership of each sampler.
        llama_sampler_chain_add(chain, llama_sampler_init_top_k(topK))
        llama_sampler_chain_add(chain, llama_sampler_init_top_p(topP, 0))
        llama_sampler_chain_add(chain, llama_sampler_init_temp(temperature))
        llama_sampler_chain_add(chain, llama_sampler_init_dist(LLAMA_DEFAULT_SEED))

        self.model = m
        self.ctx = c
        self.sampler = chain
    }

    private func teardown() {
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

    private func generate(messages: [ChatMessage], tools: [ToolSpec]) throws -> LLMTurn {
        try ensureLoaded()
        guard let model, let ctx, let sampler else {
            throw ModelEngineError.modelLoadFailed("model not loaded")
        }
        guard let vocab = llama_model_get_vocab(model) else {
            throw ModelEngineError.modelLoadFailed("model has no vocab")
        }

        // The app sends the full conversation on every turn → reset KV cache.
        llama_memory_clear(llama_get_memory(ctx), true)

        let prompt = makePrompt(messages: messages, tools: tools, model: model)
        let maxPromptTokens = Int32(llama_n_ctx(ctx)) - 1
        let tokens = tokenize(prompt, vocab: vocab, maxTokens: maxPromptTokens)
        guard !tokens.isEmpty else {
            throw ModelEngineError.badResponse
        }

        // Prompt evaluation in n_batch chunks.
        let nBatch = Int(llama_n_batch(ctx))
        var offset = 0
        while offset < tokens.count {
            let n = min(nBatch, tokens.count - offset)
            let rc: Int32
            tokens.withUnsafeMutableBufferPointer { buf in
                var batch = llama_batch_get_one(buf.baseAddress!.advanced(by: offset), Int32(n))
                rc = llama_decode(ctx, batch)
                llama_batch_free(batch)
            }
            guard rc == 0 else {
                throw ModelEngineError.modelLoadFailed("prompt decode failed (rc=\(rc))")
            }
            offset += n
        }

        // Token generation.
        var output = ""
        let pieceCapacity = 256
        let pieceBuf = UnsafeMutablePointer<CChar>.allocate(capacity: pieceCapacity)
        defer { pieceBuf.deallocate() }

        for _ in 0..<Int(maxTokens) {
            let token = llama_sampler_sample(sampler, ctx, -1)
            if llama_vocab_is_eog(vocab, token) { break }

            // llama_token_to_piece does NOT null-terminate.
            let len = llama_token_to_piece(vocab, token, pieceBuf, Int32(pieceCapacity), 0, false)
            if len > 0 {
                let bytes = UnsafeBufferPointer(start: pieceBuf, count: Int(len))
                output += String(decoding: bytes.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            }

            // Stop early once a complete tool block is present.
            if GGUFToolProtocol.hasCompleteToolBlock(output) { break }

            var t = token
            var batch = llama_batch_get_one(&t, 1)
            let rc = llama_decode(ctx, batch)
            llama_batch_free(batch)
            guard rc == 0 else { break }
        }

        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if let (calls, assistantText) = GGUFToolProtocol.parseToolCall(trimmed, allowedTools: tools.map(\.function.name)) {
            return .toolRequest(calls: calls, assistantText: assistantText)
        }
        return .assistant(text: trimmed)
    }

    // MARK: - Prompt building

    private func makePrompt(messages: [ChatMessage], tools: [ToolSpec], model: UnsafeMutablePointer<llama_model>) -> String {
        var msgs = messages
        if !tools.isEmpty {
            msgs.insert(ChatMessage(role: .system, content: GGUFToolProtocol.toolInstructions(tools)), at: 0)
        }

        if let tmpl = llama_model_chat_template(model, nil) {
            // Keep C strings alive for the duration of the template call.
            let cStrings = msgs.flatMap { [$0.role.rawValue, $0.content] }.map { strdup($0)! }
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
                        llama_chat_apply_template(tmpl, ptr.baseAddress, ptr.count, true, out.baseAddress, out.count)
                    }
                }
                if written > 0 {
                    return String(decoding: buf.prefix(Int(written)), as: UTF8.self)
                }
            }
        }

        // Fallback for models without a usable chat template.
        return msgs.map { "\n\n### \($0.role.rawValue)\n\($0.content)" }.joined() + "\n\n### assistant\n"
    }

    private func tokenize(_ text: String, vocab: UnsafePointer<llama_vocab>, maxTokens: Int32) -> [llama_token] {
        var text = text
        for _ in 0..<3 {
            let utf8 = Array(text.utf8)
            var buffer = [llama_token](repeating: 0, count: Int(maxTokens))
            let needed = utf8.withUnsafeBufferPointer { buf in
                buffer.withUnsafeMutableBufferPointer { out in
                    llama_tokenize(vocab, buf.baseAddress, Int32(buf.count), out.baseAddress, Int32(out.count), false, false)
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
