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

    static var modelFileURL: URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("FitCoachApp", isDirectory: true)
            .appendingPathComponent("model.gguf")
    }

    static var stagedModelFileURL: URL {
        let dir = modelFileURL.deletingLastPathComponent()
        return dir.appendingPathComponent("model.gguf.staged")
    }

    static func isGGUFFile(at url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }

        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
        guard size >= 4 else { return false }

        guard let data = try? Data(contentsOf: url), data.count >= 4 else { return false }
        let ggufMagic = "GGUF".data(using: .ascii) ?? Data()
        return data.prefix(4).elementsEqual(ggufMagic)
    }

    static func modelExists() -> Bool {
        isGGUFFile(at: modelFileURL)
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
            state = .failed("The model could not be downloaded after multiple attempts. Please reconnect to the internet and reopen the app.")
            return
        }

        retryAttempt += 1
        retryCount = retryAttempt

        let delay = min(5.0 + Double(retryAttempt) * 3.0, 20.0)
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + delay)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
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
        let directory = Self.modelFileURL.deletingLastPathComponent()
        var isDirectory: ObjCBool = false

        if FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory) {
            if isDirectory.boolValue {
                return
            }
            try FileManager.default.removeItem(at: directory)
        }

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func finalizeDownload(from location: URL) throws {
        if !FileManager.default.fileExists(atPath: location.path) {
            if Self.modelExists() {
                return
            }

            if FileManager.default.fileExists(atPath: Self.stagedModelFileURL.path), Self.isGGUFFile(at: Self.stagedModelFileURL) {
                if FileManager.default.fileExists(atPath: Self.modelFileURL.path) {
                    try? FileManager.default.removeItem(at: Self.modelFileURL)
                }
                try FileManager.default.moveItem(at: Self.stagedModelFileURL, to: Self.modelFileURL)
                return
            }

            throw CocoaError(.fileNoSuchFile)
        }

        try Self.ensureModelDirectoryExists()

        let stagedURL = Self.stagedModelFileURL
        if FileManager.default.fileExists(atPath: stagedURL.path) {
            try? FileManager.default.removeItem(at: stagedURL)
        }

        do {
            try FileManager.default.moveItem(at: location, to: stagedURL)
        } catch {
            if Self.modelExists() {
                return
            }
            throw error
        }

        if FileManager.default.fileExists(atPath: Self.modelFileURL.path) {
            try? FileManager.default.removeItem(at: Self.modelFileURL)
        }

        do {
            try FileManager.default.moveItem(at: stagedURL, to: Self.modelFileURL)
        } catch {
            if FileManager.default.fileExists(atPath: Self.modelFileURL.path) {
                try? FileManager.default.removeItem(at: Self.modelFileURL)
            }
            if Self.modelExists() {
                try? FileManager.default.removeItem(at: stagedURL)
                return
            }
            try FileManager.default.moveItem(at: stagedURL, to: Self.modelFileURL)
        }

        try? FileManager.default.removeItem(at: stagedURL)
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
                self.state = .failed("Network connection lost. Automatic retry is scheduled.")
                self.scheduleRetry()
                return
            }

            self.resumeData = nil
            self.canResume = false
            self.state = .failed(error.localizedDescription)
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
        Task { @MainActor in
            do {
                try self.finalizeDownload(from: location)
                if Self.modelExists() {
                    self.resumeData = nil
                    self.canResume = false
                    self.state = .ready
                    return
                }

                self.state = .failed("The model file disappeared while saving. The app will retry the download.")
                self.scheduleRetry()
            } catch {
                if Self.modelExists() {
                    self.resumeData = nil
                    self.canResume = false
                    self.state = .ready
                    return
                }

                try? FileManager.default.removeItem(at: Self.stagedModelFileURL)
                try? FileManager.default.removeItem(at: Self.modelFileURL)
                self.state = .failed("Could not save the model: \(error.localizedDescription)")
                self.scheduleRetry()
            }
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
