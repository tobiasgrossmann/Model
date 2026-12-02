import Foundation
import XCTest
@testable import FitCoachCore

/// Deterministic stand-in for the on-device model.
final class StubEngine: ModelEngine, @unchecked Sendable {
    struct Call {
        let messages: [ChatMessage]
        let tools: [ToolSpec]
        let temperature: Float?
        let forwardsProgress: Bool
    }

    private let lock = NSLock()
    private var recorded: [Call] = []
    private var count = 0

    /// One reply per model request; the last one repeats if more requests come in.
    let replies: [String]
    let error: Error?
    /// Awaited before the first reply, so a test can cancel in the middle of a run.
    let gate: Gate?
    /// Reported through the engine's progress callback before the reply.
    let progressEvents: [GenerationProgress]

    init(
        replies: [String] = ["{\"items\": []}"],
        error: Error? = nil,
        gate: Gate? = nil,
        progressEvents: [GenerationProgress] = []
    ) {
        self.replies = replies
        self.error = error
        self.gate = gate
        self.progressEvents = progressEvents
    }

    var calls: [Call] {
        lock.lock(); defer { lock.unlock() }
        return recorded
    }

    func chat(
        messages: [ChatMessage],
        tools: [ToolSpec],
        temperature: Float?,
        progress: (@Sendable (GenerationProgress) -> Void)?
    ) async throws -> LLMTurn {
        lock.lock()
        let index = count
        count += 1
        recorded.append(Call(
            messages: messages,
            tools: tools,
            temperature: temperature,
            forwardsProgress: progress != nil
        ))
        lock.unlock()

        progressEvents.forEach { progress?($0) }
        if index == 0 { await gate?.wait() }
        if let error { throw error }
        return .assistant(text: replies[min(index, replies.count - 1)])
    }
}

/// Searches Migros for a shopping item name.
/// One-shot latch: `wait()` returns immediately once the gate is open.
final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        await withCheckedContinuation { continuation in
            lock.lock()
            if isOpen {
                lock.unlock()
                continuation.resume()
                return
            }
            waiting.append(continuation)
            lock.unlock()
        }
    }

    func open() {
        lock.lock()
        isOpen = true
        let pending = waiting
        waiting.removeAll()
        lock.unlock()
        pending.forEach { $0.resume() }
    }
}

/// Product search used instead of MigrosService.
final class FakeSearcher: ProductSearching, @unchecked Sendable {
    struct Call {
        let term: String
        let language: AppLanguage
    }

    struct BatchCall {
        let uids: [Int]
        let language: AppLanguage
    }

    private let lock = NSLock()
    private var recorded: [Call] = []
    private var recordedBatches: [BatchCall] = []
    private var count = 0

    let productsByTerm: [String: [MigrosProduct]]
    let fallback: [MigrosProduct]
    let error: Error?
    /// What a price refresh answers; an uid missing here is missing from its answer.
    let productsByUID: [Int: MigrosProduct]
    let batchError: Error?
    /// Awaited before the first price answer, so a test can watch the running refresh.
    let batchGate: Gate?
    /// Awaited before the first answer, so a test can interrupt a running search.
    let gate: Gate?

    init(
        productsByTerm: [String: [MigrosProduct]] = [:],
        fallback: [MigrosProduct] = [],
        error: Error? = nil,
        productsByUID: [Int: MigrosProduct] = [:],
        batchError: Error? = nil,
        batchGate: Gate? = nil,
        gate: Gate? = nil
    ) {
        self.productsByTerm = productsByTerm
        self.fallback = fallback
        self.error = error
        self.productsByUID = productsByUID
        self.batchError = batchError
        self.batchGate = batchGate
        self.gate = gate
    }

    var calls: [Call] {
        lock.lock(); defer { lock.unlock() }
        return recorded
    }

    var batchCalls: [BatchCall] {
        lock.lock(); defer { lock.unlock() }
        return recordedBatches
    }

    func search(_ term: String, language: AppLanguage) async throws -> [MigrosProduct] {
        lock.lock()
        let index = count
        count += 1
        recorded.append(Call(term: term, language: language))
        lock.unlock()

        if index == 0 { await gate?.wait() }
        if let error { throw error }
        return productsByTerm[term] ?? fallback
    }

    func products(forUIDs uids: [Int], language: AppLanguage) async throws -> [MigrosProduct] {
        lock.lock()
        recordedBatches.append(BatchCall(uids: uids, language: language))
        let batchError = batchError
        lock.unlock()

        if let batchError { throw batchError }
        if let batchGate { await batchGate.wait() }
        // Like the real service: the requested order, and only the articles Migros still answers.
        return uids.compactMap { productsByUID[$0] }
    }
}

enum ShoppingFixtures {
    static func product(
        uid: Int,
        title: String = "Broccoli",
        quantity: String? = "1 kg",
        price: Double? = 4.8,
        inStoreOnly: Bool = false
    ) -> MigrosProduct {
        MigrosProduct(
            uid: uid,
            migrosId: "\(275704700000 + uid)",
            title: title,
            quantity: quantity,
            price: price,
            imageURL: URL(string: "https://image.migros.ch/d/mo-custom/v-w-175-h-150/\(uid).jpg"),
            url: URL(string: "https://www.migros.ch/de/product/\(275704700000 + uid)")!,
            inStoreOnly: inStoreOnly
        )
    }

    static func foodPlan(id: String = "food-1", days: Int) -> FoodPlan {
        let planDays = days > 0 ? (1...days).map { number in
            FoodPlan.Day(
                day: "Tag \(number)",
                breakfast: "Frühstück \(number)",
                lunch: "Mittag \(number)",
                dinner: "Abend \(number)"
            )
        } : []
        return FoodPlan(id: id, language: "de", duration_days: days, days: planDays)
    }

    static func ingredients(_ names: [String]) -> String {
        let list = names.map { "\"\($0)\"" }.joined(separator: ", ")
        return "{\"items\": [\(list)]}"
    }

    static func uniqueNames(count: Int, prefix: String = "Zutat") -> [String] {
        (1...count).map { "\(prefix) \($0)" }
    }
}

/// Repository paths, resolved from this file so the tests do not depend on the
/// working directory or on bundle resources.
enum Repo {
    static let root: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // FitCoachTests
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // swift
        .deletingLastPathComponent()  // tests
        .deletingLastPathComponent()  // repository root

    static func fixture(_ name: String) -> Data {
        let url = root
            .appendingPathComponent("App/FitCoachAppTests/Fixtures", isDirectory: true)
            .appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else {
            XCTFail("Missing fixture \(name) at \(url.path)")
            return Data()
        }
        return data
    }

    static func file(_ relativePath: String) -> URL {
        root.appendingPathComponent(relativePath)
    }
}

/// Waits for a condition the view model reaches asynchronously.
@MainActor
func waitUntil(timeout: TimeInterval = 3, _ description: String, _ predicate: () -> Bool) async throws {
    let deadline = Date().addingTimeInterval(timeout)
    while !predicate() {
        if Date() > deadline {
            XCTFail("Timed out waiting for \(description)")
            return
        }
        try? await Task.sleep(nanoseconds: 5_000_000)
    }
}
