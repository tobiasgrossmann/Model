import Foundation
import Combine

/// Downloads the on-device GGUF model on first launch (or whenever it is missing)
/// and stores it in Application Support so the GGUF engine can load it.
///
/// Uses a delegate-based `URLSessionDownloadTask` so the multi-GB file is
/// streamed to disk (never into memory), with progress reporting and
/// resume support via `resumeData`.
@MainActor
final class ModelDownloader: NSObject, ObservableObject {

    enum State: Equatable {
        case idle
        case downloading
        case ready
        case failed(String)
    }

    /// Remote location of the model.
    static let modelURL = URL(string: "https://patientstrength.blob.core.windows.net/b2c/model.gguf")!

    @Published private(set) var state: State = .idle
    @Published private(set) var bytesWritten: Int64 = 0
    @Published private(set) var totalBytes: Int64 = 0

    /// 0...1 progress of the current download.
    var progress: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(bytesWritten) / Double(totalBytes)
    }

    private var downloadTask: URLSessionDownloadTask?
    private var session: URLSession?
    private var resumeData: Data?

    /// Local destination: Application Support/FitCoachApp/model.gguf
    /// (matches `LocalGGUFModelEngine.defaultModelPath()`).
    static var modelFileURL: URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("FitCoachApp", isDirectory: true)
            .appendingPathComponent("model.gguf")
    }

    /// Returns true when a complete, non-empty model file already exists.
    static func modelExists() -> Bool {
        let url = modelFileURL
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
        return size > 0
    }

    /// Starts the download if the model is not present yet.
    func startIfNeeded() {
        guard state != .downloading else { return }
        if Self.modelExists() {
            state = .ready
            return
        }
        startDownload()
    }

    /// (Re)starts the download, resuming from saved resume data when possible.
    func startDownload() {
        guard state != .downloading else { return }
        state = .downloading
        bytesWritten = 0
        totalBytes = 0

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 3600
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.session = session

        let resumeToUse = self.resumeData
        self.resumeData = nil

        let task: URLSessionDownloadTask
        if let resumeToUse {
            task = session.downloadTask(withResumeData: resumeToUse)
        } else {
            task = session.downloadTask(with: Self.modelURL)
        }
        task.priority = URLSessionTask.highPriority
        task.resume()
        self.downloadTask = task
    }

    /// Cancels the in-flight download, keeping resume data so it can continue later.
    func cancel() {
        downloadTask?.cancel(byProducingResumeData: { [weak self] data in
            Task { @MainActor in
                self?.resumeData = data
            }
        })
        downloadTask = nil
        session?.invalidateAndCancel()
        session = nil
        if state == .downloading {
            state = .idle
        }
    }
}

// MARK: - URLSessionTaskDelegate

extension ModelDownloader: URLSessionTaskDelegate {

    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error else { return } // success handled in didFinishDownloadingTo
        Task { @MainActor in
            guard self.state == .downloading else { return }
            self.resumeData = nil
            self.state = .failed(error.localizedDescription)
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        Task { @MainActor in
            do {
                let dir = Self.modelFileURL.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try FileManager.default.removeItem(at: Self.modelFileURL)
                try FileManager.default.moveItem(at: location, to: Self.modelFileURL)
                self.resumeData = nil
                self.state = .ready
            } catch {
                self.state = .failed("Could not save the model: \(error.localizedDescription)")
            }
        }
    }
}

// MARK: - URLSessionDownloadDelegate (progress + completion)

extension ModelDownloader: URLSessionDownloadDelegate {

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
