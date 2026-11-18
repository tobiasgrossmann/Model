import Foundation
import Combine

/// Downloads the on-device GGUF model on first launch (or whenever it is missing)
/// and stores it in Application Support so the GGUF engine can load it.
///
/// The implementation intentionally keeps a single-threaded download flow:
/// one URLSession download task, one atomic save path, and explicit resume data.
/// This avoids the restart-at-90% behavior caused by re-entrant partial downloads,
/// temp-file races, and state drift between multiple in-flight tasks.
@MainActor
final class ModelDownloader: NSObject, ObservableObject {
    private static func log(_ level: String, _ message: String) {
        print("[ModelDownloader] [\(level)] \(message)")
    }

    enum State: Equatable {
        case idle
        case downloading
        case ready
        case failed(String)
    }

    static let modelURL = URL(string: "https://patientstrength.blob.core.windows.net/b2c/model.gguf")!
    static let estimatedModelSizeBytes: Int64 = 9_000_000_000

    @Published private(set) var state: State = .idle
    @Published private(set) var bytesWritten: Int64 = 0
    @Published private(set) var totalBytes: Int64 = 0
    @Published private(set) var freeSpaceBytes: Int64 = 0
    @Published private(set) var canResume: Bool = false
    @Published private(set) var updateAvailable: Bool = false
    @Published private(set) var retryCount: Int = 0

    var progress: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(bytesWritten) / Double(totalBytes), 0), 1)
    }

    var freeSpaceText: String {
        ByteCountFormatter.string(fromByteCount: freeSpaceBytes, countStyle: .memory)
    }

    var requiredSpaceText: String {
        ByteCountFormatter.string(fromByteCount: Self.estimatedModelSizeBytes, countStyle: .memory)
    }

    var retryStatusText: String? {
        guard retryCount > 0 else { return nil }
        return "Retry \(retryCount)/\(maxRetryAttempts)"
    }

    private var dataTask: URLSessionDataTask?
    private var session: URLSession?
    private var activeDownloadID: UUID?
    private var retryTimer: DispatchSourceTimer?
    private var retryAttempt = 0
    private let maxRetryAttempts = 30

    nonisolated static var modelFileURL: URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("FitCoachApp", isDirectory: true)
            .appendingPathComponent("model.gguf")
    }

    nonisolated static var stagedModelFileURL: URL {
        let dir = modelFileURL.deletingLastPathComponent()
        return dir.appendingPathComponent("model.gguf.staged")
    }

    /// Partially downloaded data. Kept on disk across failures and app launches so a retry
    /// continues with an HTTP Range request instead of starting over.
    nonisolated static var partialModelFileURL: URL {
        modelFileURL.deletingLastPathComponent().appendingPathComponent("model.gguf.part")
    }

    /// ETag / Last-Modified of the remote file the partial data belongs to (sent as If-Range).
    nonisolated static var partialValidatorFileURL: URL {
        modelFileURL.deletingLastPathComponent().appendingPathComponent("model.gguf.part.validator")
    }

    nonisolated static func partialBytesOnDisk() -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: partialModelFileURL.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    nonisolated static func discardPartialDownload() {
        try? FileManager.default.removeItem(at: partialModelFileURL)
        try? FileManager.default.removeItem(at: partialValidatorFileURL)
    }

    /// Returns the offset to resume from and the validator, or (0, nil) if nothing safe to resume.
    nonisolated static func resumeState() -> (offset: Int64, validator: String?) {
        let size = partialBytesOnDisk()
        guard size > 0 else { return (0, nil) }
        let validator = (try? String(contentsOf: partialValidatorFileURL, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let validator, !validator.isEmpty else {
            discardPartialDownload()
            return (0, nil)
        }
        return (size, validator)
    }

    /// Checks the 4-byte GGUF magic header without loading the whole file into memory.
    nonisolated static func isGGUFFile(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 4), header.count == 4 else { return false }
        return header == Data("GGUF".utf8)
    }

    nonisolated static func modelExists() -> Bool {
        isGGUFFile(at: modelFileURL)
    }

    nonisolated static func stagedModelExists() -> Bool {
        isGGUFFile(at: stagedModelFileURL)
    }

    nonisolated static func validModelAlreadyOnDisk() -> Bool {
        modelExists() || stagedModelExists()
    }

    struct SaveError: LocalizedError {
        let errorDescription: String?
    }

    /// Moves the file URLSession just downloaded into its final place.
    ///
    /// IMPORTANT: this must run synchronously inside `didFinishDownloadingTo`.
    /// URLSession deletes `location` as soon as that delegate method returns, so
    /// hopping to another task/actor first makes the file vanish ("The file doesn't exist").
    nonisolated static func persistDownloadedFile(
        at location: URL,
        to finalURL: URL = modelFileURL,
        staging stagedURL: URL = stagedModelFileURL
    ) throws {
        let fm = FileManager.default

        try ensureDirectoryExists(for: finalURL)
        try? fm.removeItem(at: stagedURL)
        try fm.moveItem(at: location, to: stagedURL)

        guard isGGUFFile(at: stagedURL) else {
            try? fm.removeItem(at: stagedURL)
            throw SaveError(errorDescription: "The downloaded file is not a valid GGUF model.")
        }

        if fm.fileExists(atPath: finalURL.path) {
            try fm.removeItem(at: finalURL)
        }
        try fm.moveItem(at: stagedURL, to: finalURL)
    }

    nonisolated static func ensureDirectoryExists(for fileURL: URL) throws {
        let directory = fileURL.deletingLastPathComponent()
        var isDirectory: ObjCBool = false

        if FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory) {
            if isDirectory.boolValue {
                return
            }
            try FileManager.default.removeItem(at: directory)
        }

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func startIfNeeded() {
        canResume = Self.partialBytesOnDisk() > 0
        Task { await startIfNeededAsync() }
    }

    private func startIfNeededAsync() async {
        refreshFreeSpace()
        guard state != .downloading else { return }

        if !Self.modelExists() {
            if FileManager.default.fileExists(atPath: Self.modelFileURL.path) {
                try? FileManager.default.removeItem(at: Self.modelFileURL)
            }
            if FileManager.default.fileExists(atPath: Self.stagedModelFileURL.path) {
                try? FileManager.default.removeItem(at: Self.stagedModelFileURL)
            }

            if freeSpaceBytes > 0 && freeSpaceBytes < Self.estimatedModelSizeBytes - Self.partialBytesOnDisk() {
                state = .failed("Not enough free space. You need about \(requiredSpaceText) available. Currently only \(freeSpaceText) is free. Free up storage and retry.")
                return
            }
            startDownload()
            return
        }

        guard let remoteDate = await remoteModelLastModifiedDate() else {
            state = .ready
            return
        }

        guard let localDate = Self.localModelLastModifiedDate() else {
            state = .ready
            return
        }

        if remoteDate > localDate {
            updateAvailable = true
            state = .failed("A newer model version is available. Update now to download the latest model?")
            return
        }

        updateAvailable = false
        state = .ready
    }

    func keepCurrentModel() {
        updateAvailable = false
        state = .ready
    }

    func updateNow() {
        updateAvailable = false
        deleteDownloadedModel()
        startDownload()
    }

    func startDownload() {
        guard state != .downloading else { return }
        refreshFreeSpace()

        let resume = Self.resumeState()
        let remainingBytes = max(Self.estimatedModelSizeBytes - resume.offset, 0)
        if freeSpaceBytes > 0 && freeSpaceBytes < remainingBytes {
            state = .failed("Not enough free space. You need about \(requiredSpaceText) available. Currently only \(freeSpaceText) is free. Free up storage and retry.")
            return
        }

        cancelRetryTimer()
        dataTask?.cancel()
        session?.invalidateAndCancel()
        dataTask = nil
        session = nil
        state = .downloading
        bytesWritten = resume.offset
        if resume.offset == 0 { totalBytes = 0 }
        canResume = resume.offset > 0

        do {
            try Self.ensureModelDirectoryExists()
        } catch {
            state = .failed("Could not create the model storage folder: \(error.localizedDescription)")
            return
        }

        let config = URLSessionConfiguration.default
        // A ~15 GB file can take many hours on slow links. The request timeout only fires
        // when no data arrives for this long; the resource timeout must not cap total time.
        config.timeoutIntervalForRequest = 180
        config.timeoutIntervalForResource = 7 * 24 * 3600
        config.waitsForConnectivity = true
        config.allowsExpensiveNetworkAccess = true
        config.allowsConstrainedNetworkAccess = true
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData

        let downloadID = UUID()
        activeDownloadID = downloadID
        let delegate = PartialDownloadDelegate(
            requestedOffset: resume.offset,
            onProgress: { [weak self] written, total in
                Task { @MainActor in self?.handleProgress(id: downloadID, written: written, total: total) }
            },
            onFinish: { [weak self] outcome in
                Task { @MainActor in self?.handleFinish(id: downloadID, outcome: outcome) }
            }
        )
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: queue)
        self.session = session

        var request = URLRequest(url: Self.modelURL)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if resume.offset > 0, let validator = resume.validator {
            request.setValue("bytes=\(resume.offset)-", forHTTPHeaderField: "Range")
            request.setValue(validator, forHTTPHeaderField: "If-Range")
            Self.log("INFO", "Resuming model download at byte \(resume.offset)")
        }

        let task = session.dataTask(with: request)
        task.resume()
        self.dataTask = task
    }

    private func handleProgress(id: UUID, written: Int64, total: Int64) {
        guard id == activeDownloadID, state == .downloading else { return }
        if written > bytesWritten {
            // Real progress means the connection works again: restart the retry budget.
            retryAttempt = 0
            retryCount = 0
        }
        bytesWritten = written
        if total > 0 { totalBytes = total }
    }

    private func handleFinish(id: UUID, outcome: PartialDownloadDelegate.Outcome) {
        guard id == activeDownloadID, state == .downloading else { return }
        activeDownloadID = nil
        dataTask = nil
        session?.finishTasksAndInvalidate()
        session = nil

        switch outcome {
        case .completed:
            Self.log("INFO", "Model download finished and saved to \(Self.modelFileURL.path)")
            canResume = false
            retryAttempt = 0
            retryCount = 0
            state = .ready
        case .restartFromScratch:
            Self.log("WARN", "Server rejected the resume request; restarting download from the beginning.")
            Self.discardPartialDownload()
            bytesWritten = 0
            totalBytes = 0
            canResume = false
            state = .idle
            startDownload()
        case .failed(let reason):
            // The partial file is intentionally kept so the retry continues where it stopped.
            canResume = Self.partialBytesOnDisk() > 0
            Self.log("WARN", "Download interrupted: \(reason). Keeping \(Self.partialBytesOnDisk()) bytes for resume.")
            state = .failed("Network connection lost. Automatic retry is scheduled.")
            scheduleRetry()
        }
    }

    private func scheduleRetry() {
        guard retryAttempt < maxRetryAttempts else {
            retryCount = retryAttempt
            let message = "The model could not be downloaded after multiple attempts. Please reconnect to the internet and reopen the app."
            Self.log("ERROR", message)
            state = .failed(message)
            return
        }

        retryAttempt += 1
        retryCount = retryAttempt

        let delay = min(5.0 + Double(retryAttempt) * 5.0, 30.0)
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + delay)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            Self.log("INFO", "Retrying model download in \(String(format: "%.0f", delay))s (attempt \(self.retryAttempt)/\(self.maxRetryAttempts))")
            self.startDownload()
        }
        retryTimer = timer
        timer.resume()
    }

    private func cancelRetryTimer() {
        retryTimer?.cancel()
        retryTimer = nil
    }

    func deleteDownloadedModel() {
        do {
            let files = [Self.modelFileURL, Self.stagedModelFileURL]
            for url in files where FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            Self.discardPartialDownload()

            canResume = false
            updateAvailable = false
            bytesWritten = 0
            totalBytes = 0
            state = .idle
        } catch {
            state = .failed("Could not delete the previous model: \(error.localizedDescription)")
        }
    }

    func cancel() {
        // The partial file stays on disk, so a later start resumes from it.
        activeDownloadID = nil
        cancelRetryTimer()
        dataTask?.cancel()
        dataTask = nil
        session?.invalidateAndCancel()
        session = nil
        canResume = Self.partialBytesOnDisk() > 0
        if state == .downloading {
            state = .idle
        }
    }

    private static func localModelLastModifiedDate() -> Date? {
        guard Self.modelExists() else { return nil }
        let attrs = try? FileManager.default.attributesOfItem(atPath: Self.modelFileURL.path)
        return attrs?[.modificationDate] as? Date
    }

    private func remoteModelLastModifiedDate() async -> Date? {
        var request = URLRequest(url: Self.modelURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.httpMethod = "HEAD"

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return nil }
            guard (200...299).contains(http.statusCode) else { return nil }
            let header = http.value(forHTTPHeaderField: "Last-Modified") ?? ""
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            if let date = formatter.date(from: header) {
                return date
            }
            formatter.dateFormat = "EEEE, dd-MMM-yy HH:mm:ss zzz"
            return formatter.date(from: header)
        } catch {
            return nil
        }
    }

    private func refreshFreeSpace() {
        freeSpaceBytes = Self.availableDiskSpaceBytes() ?? 0
    }

    private static func availableDiskSpaceBytes() -> Int64? {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSHomeDirectory())
        do {
            let values = try url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            if let capacity = values.volumeAvailableCapacityForImportantUsage {
                return Int64(capacity)
            }
            return nil
        } catch {
            return nil
        }
    }

    private static func ensureModelDirectoryExists() throws {
        try ensureDirectoryExists(for: modelFileURL)
    }
}

/// Streams the response body straight into `model.gguf.part` (appending on resume).
/// All callbacks run on the session's serial delegate queue, so no locking is needed.
private final class PartialDownloadDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    enum Outcome {
        case completed
        case restartFromScratch
        case failed(String)
    }

    private let requestedOffset: Int64
    private let onProgress: @Sendable (Int64, Int64) -> Void
    private let onFinish: @Sendable (Outcome) -> Void

    private var handle: FileHandle?
    private var written: Int64
    private var total: Int64 = 0
    private var lastReported: Int64 = 0
    private var failure: String?
    private var rangeRejected = false

    init(
        requestedOffset: Int64,
        onProgress: @escaping @Sendable (Int64, Int64) -> Void,
        onFinish: @escaping @Sendable (Outcome) -> Void
    ) {
        self.requestedOffset = requestedOffset
        self.written = requestedOffset
        self.onProgress = onProgress
        self.onFinish = onFinish
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse else {
            failure = "Invalid server response."
            completionHandler(.cancel)
            return
        }

        do {
            switch http.statusCode {
            case 206:
                guard requestedOffset > 0,
                      let range = Self.parseContentRange(http.value(forHTTPHeaderField: "Content-Range")),
                      range.start == requestedOffset else {
                    failure = "Server returned an unexpected byte range."
                    rangeRejected = requestedOffset > 0
                    completionHandler(.cancel)
                    return
                }
                total = range.total
                written = requestedOffset
                try openHandle(truncatingTo: requestedOffset)
            case 200:
                // Fresh download, or the remote file changed so the server ignored If-Range.
                total = http.expectedContentLength > 0 ? http.expectedContentLength : 0
                written = 0
                lastReported = 0
                try openHandle(truncatingTo: 0)
                let validator = http.value(forHTTPHeaderField: "ETag") ?? http.value(forHTTPHeaderField: "Last-Modified")
                if let validator {
                    try validator.write(to: ModelDownloader.partialValidatorFileURL, atomically: true, encoding: .utf8)
                } else {
                    try? FileManager.default.removeItem(at: ModelDownloader.partialValidatorFileURL)
                }
            case 416:
                rangeRejected = requestedOffset > 0
                failure = "Server returned HTTP 416."
                completionHandler(.cancel)
                return
            default:
                failure = "Server returned HTTP \(http.statusCode)."
                completionHandler(.cancel)
                return
            }
        } catch {
            failure = "Could not write the model file: \(error.localizedDescription)"
            completionHandler(.cancel)
            return
        }

        onProgress(written, total)
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let handle else { return }
        do {
            try handle.write(contentsOf: data)
        } catch {
            failure = "Could not write the model file: \(error.localizedDescription)"
            dataTask.cancel()
            return
        }
        written += Int64(data.count)
        if written - lastReported >= 262_144 {
            lastReported = written
            onProgress(written, total)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        try? handle?.synchronize()
        try? handle?.close()
        handle = nil

        if rangeRejected {
            onFinish(.restartFromScratch)
            return
        }
        if let failure {
            onFinish(.failed(failure))
            return
        }
        if let error {
            onFinish(.failed(error.localizedDescription))
            return
        }
        if total > 0 && written != total {
            onFinish(.failed("Download ended early (\(written) of \(total) bytes)."))
            return
        }

        onProgress(written, total)
        do {
            try ModelDownloader.persistDownloadedFile(at: ModelDownloader.partialModelFileURL)
            try? FileManager.default.removeItem(at: ModelDownloader.partialValidatorFileURL)
            onFinish(.completed)
        } catch {
            ModelDownloader.discardPartialDownload()
            onFinish(.failed("Could not save the model: \(error.localizedDescription)"))
        }
    }

    private func openHandle(truncatingTo offset: Int64) throws {
        let fm = FileManager.default
        let url = ModelDownloader.partialModelFileURL
        if !fm.fileExists(atPath: url.path) {
            fm.createFile(atPath: url.path, contents: nil)
        }
        let file = try FileHandle(forWritingTo: url)
        try file.truncate(atOffset: UInt64(offset))
        try file.seek(toOffset: UInt64(offset))
        handle = file
    }

    /// Parses `bytes <start>-<end>/<total>`.
    private static func parseContentRange(_ header: String?) -> (start: Int64, total: Int64)? {
        guard let header else { return nil }
        let parts = header.replacingOccurrences(of: "bytes ", with: "").split(separator: "/")
        guard parts.count == 2,
              let start = parts[0].split(separator: "-").first.flatMap({ Int64($0) }) else { return nil }
        return (start, Int64(parts[1]) ?? 0)
    }
}
