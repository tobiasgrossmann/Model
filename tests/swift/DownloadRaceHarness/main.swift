// Regression harness: reproduces the "The file doesn't exist" save failure with a real URLSession
// download and proves ModelDownloader.persistDownloadedFile (used synchronously) avoids it.
//
// Build & run (from repo root):
//   swiftc App/FitCoachApp/Services/ModelDownloader.swift App/FitCoachApp/Services/Localization.swift tests/swift/DownloadRaceHarness/main.swift -o /tmp/race_harness && /tmp/race_harness
import Foundation

final class Delegate: NSObject, URLSessionDownloadDelegate {
    let finalURL: URL
    let stagedURL: URL
    let synchronous: Bool
    let done = DispatchSemaphore(value: 0)
    var error: String?

    init(finalURL: URL, stagedURL: URL, synchronous: Bool) {
        self.finalURL = finalURL
        self.stagedURL = stagedURL
        self.synchronous = synchronous
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if synchronous {
            // New behaviour: move the file before the delegate method returns.
            do {
                try ModelDownloader.persistDownloadedFile(at: location, to: finalURL, staging: stagedURL)
            } catch {
                self.error = error.localizedDescription
            }
            done.signal()
        } else {
            // Old behaviour: hop to another task first (like Task { @MainActor in ... }).
            let loc = location
            Task.detached {
                try? await Task.sleep(nanoseconds: 100_000_000)
                do {
                    try ModelDownloader.persistDownloadedFile(at: loc, to: self.finalURL, staging: self.stagedURL)
                } catch {
                    self.error = error.localizedDescription
                }
                self.done.signal()
            }
        }
    }
}

func run(synchronous: Bool, source: URL, root: URL) -> (ok: Bool, error: String?) {
    let dir = root.appendingPathComponent(synchronous ? "sync" : "async").appendingPathComponent("FitCoachApp")
    let finalURL = dir.appendingPathComponent("model.gguf")
    let stagedURL = dir.appendingPathComponent("model.gguf.staged")
    let delegate = Delegate(finalURL: finalURL, stagedURL: stagedURL, synchronous: synchronous)
    let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
    session.downloadTask(with: source).resume()
    delegate.done.wait()
    let ok = ModelDownloader.isGGUFFile(at: finalURL)
    return (ok, delegate.error)
}

let root = FileManager.default.temporaryDirectory.appendingPathComponent("race-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
let source: URL
if CommandLine.arguments.count > 1, let url = URL(string: CommandLine.arguments[1]) {
    // Real HTTP download (URLSession only deletes its temp file promptly for network downloads).
    source = url
} else {
    source = root.appendingPathComponent("small.gguf")
    var payload = Data("GGUF".utf8)
    payload.append(Data(repeating: 0x42, count: 1_000_000))
    try payload.write(to: source)
}

let old = run(synchronous: false, source: source, root: root)
let new = run(synchronous: true, source: source, root: root)

print("old async-hop pattern : saved=\(old.ok) error=\(old.error ?? "none")")
print("new synchronous move  : saved=\(new.ok) error=\(new.error ?? "none")")

// Non-GGUF payload (e.g. an HTML error page) must be rejected, not saved as model.gguf.
let badSource = root.appendingPathComponent("bad.gguf")
try Data("<html>404</html>".utf8).write(to: badSource)
let bad = run(synchronous: true, source: badSource, root: root.appendingPathComponent("bad"))
print("non-GGUF payload      : saved=\(bad.ok) error=\(bad.error ?? "none")")

exit((new.ok && !bad.ok) ? 0 : 1)
