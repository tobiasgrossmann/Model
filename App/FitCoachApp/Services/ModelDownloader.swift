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
    static let estimatedModelSizeBytes: Int64 = 4_700_000_000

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

    private var downloadTask: URLSessionDownloadTask?
    private var session: URLSession?
    private var resumeData: Data?
    private var retryTimer: DispatchSourceTimer?
    private var retryAttempt = 0
    private let maxRetryAttempts = 4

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

            if freeSpaceBytes > 0 && freeSpaceBytes < Self.estimatedModelSizeBytes {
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

        if freeSpaceBytes > 0 && freeSpaceBytes < Self.estimatedModelSizeBytes {
            state = .failed("Not enough free space. You need about \(requiredSpaceText) available. Currently only \(freeSpaceText) is free. Free up storage and retry.")
            return
        }

        cancelRetryTimer()
        state = .downloading
        bytesWritten = 0
        totalBytes = 0

        do {
            try Self.ensureModelDirectoryExists()
        } catch {
            state = .failed("Could not create the model storage folder: \(error.localizedDescription)")
            return
        }

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 3600
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.session = session

        let task: URLSessionDownloadTask
        if let resume = resumeData, !resume.isEmpty {
            task = session.downloadTask(withResumeData: resume)
        } else {
            task = session.downloadTask(with: Self.modelURL)
        }

        task.priority = URLSessionTask.highPriority
        task.resume()
        self.downloadTask = task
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

        let delay = min(10.0 + Double(retryAttempt) * 10.0, 45.0)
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

            resumeData = nil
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
        downloadTask?.cancel(byProducingResumeData: { [weak self] data in
            Task { @MainActor in
                self?.resumeData = data
                self?.canResume = data != nil
            }
        })
        downloadTask = nil
        session?.invalidateAndCancel()
        session = nil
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

extension ModelDownloader: URLSessionTaskDelegate {

    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error else { return }

        Task { @MainActor in
            guard self.state == .downloading else { return }

            if let resume = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
                self.resumeData = resume
                self.canResume = true
                let message = "Network connection lost. Automatic retry is scheduled."
                Self.log("WARN", "\(message) (resumeData: \(resume.count) bytes)")
                self.state = .failed(message)
                self.scheduleRetry()
                return
            }

            self.resumeData = nil
            self.canResume = false
            let message = error.localizedDescription
            Self.log("ERROR", "Download task failed: \(message)")
            self.state = .failed(message)
            self.scheduleRetry()
        }
    }
}

extension ModelDownloader: URLSessionDownloadDelegate {

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // URLSession deletes `location` as soon as this method returns, so the file
        // must be moved here, synchronously. Only the state update hops to the main actor.
        var failure: String?
        if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            failure = "Server returned HTTP \(http.statusCode)."
        } else {
            do {
                try Self.persistDownloadedFile(at: location)
            } catch {
                failure = "Could not save the model: \(error.localizedDescription)"
            }
        }
        let failureMessage = failure
        let tempPath = location.path

        Task { @MainActor in
            if let failureMessage {
                Self.log("ERROR", "\(failureMessage) Temp URL: \(tempPath)")
                self.resumeData = nil
                self.canResume = false
                self.state = .failed(failureMessage)
                self.scheduleRetry()
                return
            }

            Self.log("INFO", "Model download finished and saved to \(Self.modelFileURL.path)")
            self.resumeData = nil
            self.canResume = false
            self.retryAttempt = 0
            self.retryCount = 0
            self.state = .ready
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        Task { @MainActor in
            self.bytesWritten = totalBytesWritten
            if totalBytesExpectedToWrite > 0 {
                self.totalBytes = totalBytesExpectedToWrite
            }
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didResumeAtOffset fileOffset: Int64,
        expectedTotalBytes: Int64
    ) {
        Task { @MainActor in
            self.bytesWritten = fileOffset
            if expectedTotalBytes > 0 {
                self.totalBytes = expectedTotalBytes
            }
        }
    }
}
