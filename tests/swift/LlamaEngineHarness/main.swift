// End-to-end check of the real LocalGGUFModelEngine against a real GGUF file on macOS.
// Build + run: tests/swift/LlamaEngineHarness/run.sh [path/to/model.gguf]
import Foundation

let path = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/Users/tobiasgrossmann/REPO/Model/model.gguf"
let env = ProcessInfo.processInfo.environment

if env["HARNESS_PRINT_TOOLS"] != nil {
    // Used by tests/tool_eval/check_instructions_match.mjs to compare with the JS mirror.
    print(GGUFToolProtocol.toolInstructions(GGUFToolProtocol.appToolSpecs()), terminator: "")
    exit(0)
}

let engine = LocalGGUFModelEngine(
    modelPath: URL(fileURLWithPath: path),
    contextSize: 4096,
    maxTokens: 512,
    toolTemperature: Float(env["HARNESS_TOOL_TEMP"] ?? "") ?? 0.15
)

final class Stats: @unchecked Sendable {
    private let lock = NSLock()
    private var t = 0, r = 0.0
    func set(tokens: Int, tps: Double) { lock.lock(); t = tokens; r = tps; lock.unlock() }
    var tokens: Int { lock.lock(); defer { lock.unlock() }; return t }
    var tps: Double { lock.lock(); defer { lock.unlock() }; return r }
}

func run(_ title: String, _ messages: [ChatMessage], tools: [ToolSpec] = []) async {
    let start = Date()
    let stats = Stats()
    do {
        let turn = try await engine.chat(messages: messages, tools: tools) { p in
            switch p {
            case .loadingModel: print("  ... loading model")
            case .readingPrompt(let tokens, let reused): print("  ... prompt \(tokens) tokens, \(reused) reused")
            case .generating(_, let tokens, let tps): stats.set(tokens: tokens, tps: tps)
            }
        }
        print("  ... generated \(stats.tokens) tokens @ \(String(format: "%.1f", stats.tps)) tok/s")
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

// Chat mode: HARNESS_CHAT=cases.json, an array of
// {id, prompt_lang, instruction (bool), greeting (bool), rag (string), messages: [{role, content}]}.
// Builds the prompt like the app does and prints the first model turn for each case.
// HARNESS_VARIANT_<n> is not needed: put variants into the cases file.
if let chatPath = env["HARNESS_CHAT"] {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let greeting = "I am your local fitness coach. Ask about training, recovery, or nutrition."
    Task {
        let data = try! Data(contentsOf: URL(fileURLWithPath: chatPath))
        let cases = try! JSONSerialization.jsonObject(with: data) as! [[String: Any]]
        let tools = GGUFToolProtocol.appToolSpecs()
        for c in cases {
            let id = c["id"] as! String
            let lang = c["prompt_lang"] as? String ?? "de"
            var sys = (try? String(contentsOf: root.appendingPathComponent("App/FitCoachApp/Resources/prompts/system_\(lang).md"), encoding: .utf8)) ?? ""
            sys = sys.trimmingCharacters(in: .whitespacesAndNewlines)
            if c["instruction"] as? Bool ?? false {
                sys = CoachPromptProvider.insertingLanguageInstruction(into: sys, code: lang)
            }
            var msgs = [ChatMessage(role: .system, content: sys + "\n" + (c["rag"] as? String ?? ""))]
            if c["greeting"] as? Bool ?? true { msgs.append(ChatMessage(role: .assistant, content: greeting)) }
            for m in c["messages"] as! [[String: String]] {
                msgs.append(ChatMessage(role: ChatRole(rawValue: m["role"] ?? "user") ?? .user, content: m["content"] ?? ""))
            }
            await run(id, msgs, tools: tools)
        }
        exit(0)
    }
    RunLoop.main.run()
}

if ProcessInfo.processInfo.environment["HARNESS_APP"] != nil {
    // Mirrors the app: real system prompt + all tools.
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let sys = (try? String(contentsOf: root.appendingPathComponent("App/FitCoachApp/Resources/prompts/system_de.md"), encoding: .utf8)) ?? ""
    let tools = GGUFToolProtocol.appToolSpecs()
    let query = ProcessInfo.processInfo.environment["HARNESS_APP"] ?? "Ich brauche einen Plan"
    Task {
        var history: [ChatMessage] = []
        if ProcessInfo.processInfo.environment["HARNESS_HISTORY"] != nil {
            history = [
                ChatMessage(role: .assistant, content: "I am your local fitness coach. Ask about training, recovery, or nutrition."),
                ChatMessage(role: .user, content: "Ich brauche einen Plan"),
                ChatMessage(role: .assistant, content: "Klar: Für wie viele Tage und welche Sprache möchtest du den Plan haben?"),
                ChatMessage(role: .user, content: "Ich möchte abnehmen. Erstelle mir einen 3-Tage Essensplan."),
                ChatMessage(role: .assistant, content: "Montag: Frühstück Quark mit Beeren, Mittag Linsen-Risotto, Abend Hähnchen mit Brokkoli. Dienstag: Frühstück Haferflocken mit Joghurt, Mittag Gemüse-Salat mit Olivenöl, Abend Fisch mit Kartoffeln. Mittwoch: Frühstück Rührei mit Vollkornbrot, Mittag Gemüsesuppe, Abend Reis mit Hähnchen."),
            ]
        }
        await run("app", [
            ChatMessage(role: .system, content: sys + "\n[009_fakten-kalorien.md] Kalorien sind eine Energieeinheit."),
        ] + history + [
            ChatMessage(role: .user, content: query),
        ], tools: tools)
        exit(0)
    }
    RunLoop.main.run()
}

// Eval mode: HARNESS_EVAL=tests/tool_eval/cases.json [HARNESS_EVAL_OUT=results.json]
// Runs each case as the app would (system prompt + greeting + history + user, all tools)
// and checks the FIRST model turn against `expect` ("no_tool" or "tool:<name>").
if let casesPath = env["HARNESS_EVAL"] {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let greeting = "I am your local fitness coach. Ask about training, recovery, or nutrition."
    let claimWords = ["gespeichert", "saved", "enregistr", "sauvegard", "salvat", "memorizzat"]
    let negationWords = ["aucun", "pas de", "kein", "nessun", "non c'è", "no plan", "nothing to", "noch nicht", "pas encore", "ancora"]
    Task {
        let data = try! Data(contentsOf: URL(fileURLWithPath: casesPath))
        let cases = try! JSONSerialization.jsonObject(with: data) as! [[String: Any]]
        let tools = GGUFToolProtocol.appToolSpecs()
        var passed = 0
        var results: [[String: Any]] = []
        for c in cases {
            let id = c["id"] as! String
            let lang = c["lang"] as! String
            let expect = c["expect"] as! String
            let sys = (try? String(contentsOf: root.appendingPathComponent("App/FitCoachApp/Resources/prompts/system_\(lang).md"), encoding: .utf8)) ?? ""
            var msgs = [ChatMessage(role: .system, content: sys + "\n"), ChatMessage(role: .assistant, content: greeting)]
            for h in (c["history"] as? [[String: String]]) ?? [] {
                msgs.append(ChatMessage(role: ChatRole(rawValue: h["role"] ?? "user") ?? .user, content: h["content"] ?? ""))
            }
            msgs.append(ChatMessage(role: .user, content: c["user"] as! String))

            var got = "error"
            var detail = ""
            var ok = false
            do {
                let turn = try await engine.chat(messages: msgs, tools: tools, progress: nil)
                switch turn {
                case .assistant(let text):
                    got = "no_tool"
                    detail = text
                    let lowered = text.lowercased()
                    let claimsSaved = claimWords.contains { lowered.contains($0) } && !negationWords.contains { lowered.contains($0) }
                    ok = expect == "no_tool" && !claimsSaved
                    if claimsSaved { detail = "FALSE SAVE CLAIM: " + text }
                case .toolRequest(let calls, _):
                    let call = calls[0]
                    got = "tool:" + call.function.name
                    detail = call.function.arguments
                    ok = got == expect
                    if ok && call.function.name == "save_food_plan" {
                        ok = !PlanArgumentParser.foodDays(from: call.function.arguments).isEmpty
                    }
                    if ok && call.function.name == "save_training_plan" {
                        ok = !PlanArgumentParser.trainingDays(from: call.function.arguments).isEmpty
                    }
                }
            } catch {
                detail = "\(error)"
            }
            if ok { passed += 1 }
            print("\(ok ? "PASS" : "FAIL") \(id) expect=\(expect) got=\(got) :: \(detail.prefix(160).replacingOccurrences(of: "\n", with: " "))")
            results.append(["id": id, "expect": expect, "got": got, "pass": ok, "detail": detail])
        }
        print("\nEVAL \(passed)/\(cases.count) passed")
        if let out = env["HARNESS_EVAL_OUT"],
           let json = try? JSONSerialization.data(withJSONObject: results, options: [.prettyPrinted]) {
            try? json.write(to: URL(fileURLWithPath: out))
        }
        exit(passed == cases.count ? 0 : 2)
    }
    RunLoop.main.run()
}

Task {
    await run("smalltalk", [
        ChatMessage(role: .system, content: "Du bist ein hilfreicher Fitness-Coach. Antworte kurz auf Deutsch."),
        ChatMessage(role: .user, content: "Wie gehts dir?"),
    ])
    await run("smalltalk-2 (shared prefix)", [
        ChatMessage(role: .system, content: "Du bist ein hilfreicher Fitness-Coach. Antworte kurz auf Deutsch."),
        ChatMessage(role: .user, content: "Wie viel Eiweiss brauche ich pro Tag?"),
    ])
    await run("tool", [
        ChatMessage(role: .system, content: "Du bist ein Fitness-Coach. Nutze Tools, wenn du Gesundheitsdaten brauchst."),
        ChatMessage(role: .user, content: "Wie viele Trainingsminuten hatte ich diese Woche? Schau in meine Gesundheitsdaten."),
    ], tools: [healthTool])
    exit(0)
}
RunLoop.main.run()
