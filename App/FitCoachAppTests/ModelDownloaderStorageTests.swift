import XCTest
import Foundation

final class ModelDownloaderStorageTests: XCTestCase {

    private func ensureModelDirectoryExists(_ modelFileURL: URL) throws {
        let directory = modelFileURL.deletingLastPathComponent()
        var isDirectory: ObjCBool = false

        if FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory) {
            if isDirectory.boolValue {
                return
            }
            try FileManager.default.removeItem(at: directory)
        }

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func finalizeDownload(from sourceURL: URL, finalURL: URL, stagedURL: URL) throws {
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            throw CocoaError(.fileNoSuchFile)
        }

        try ensureModelDirectoryExists(finalURL)

        if FileManager.default.fileExists(atPath: stagedURL.path) {
            try? FileManager.default.removeItem(at: stagedURL)
        }

        try FileManager.default.moveItem(at: sourceURL, to: stagedURL)

        if FileManager.default.fileExists(atPath: finalURL.path) {
            try? FileManager.default.removeItem(at: finalURL)
        }

        do {
            try FileManager.default.moveItem(at: stagedURL, to: finalURL)
        } catch {
            if FileManager.default.fileExists(atPath: finalURL.path) {
                try? FileManager.default.removeItem(at: finalURL)
            }
            try FileManager.default.moveItem(at: stagedURL, to: finalURL)
        }

        try? FileManager.default.removeItem(at: stagedURL)
    }

    func testEnsuresDirectoryIsRecreatedWhenStaleFileExists() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let modelDir = root.appendingPathComponent("FitCoachApp")
        let finalURL = modelDir.appendingPathComponent("model.gguf")
        let stagedURL = modelDir.appendingPathComponent("model.gguf.staged")
        let sourceURL = root.appendingPathComponent("downloaded-small-model.bin")

        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try "tiny model payload\nsecond line\n".write(to: sourceURL, atomically: true, encoding: .utf8)

        let staleFileURL = modelDir
        try "stale-file".write(to: staleFileURL, atomically: true, encoding: .utf8)
        try "old-model-data".write(to: finalURL, atomically: true, encoding: .utf8)

        try finalizeDownload(from: sourceURL, finalURL: finalURL, stagedURL: stagedURL)

        XCTAssertTrue(FileManager.default.fileExists(atPath: finalURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedURL.path))
        let savedData = try String(contentsOf: finalURL, encoding: .utf8)
        XCTAssertEqual(savedData, "tiny model payload\nsecond line\n")
    }

    func testRemovesStaleStagedFileBeforeReplacingModel() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let modelDir = root.appendingPathComponent("FitCoachApp")
        let finalURL = modelDir.appendingPathComponent("model.gguf")
        let stagedURL = modelDir.appendingPathComponent("model.gguf.staged")
        let sourceURL = root.appendingPathComponent("downloaded-small-model.bin")

        try FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true)
        try "stale temp data".write(to: stagedURL, atomically: true, encoding: .utf8)
        try "new tiny model data".write(to: sourceURL, atomically: true, encoding: .utf8)

        try finalizeDownload(from: sourceURL, finalURL: finalURL, stagedURL: stagedURL)

        XCTAssertTrue(FileManager.default.fileExists(atPath: finalURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedURL.path))
        XCTAssertEqual(try String(contentsOf: finalURL, encoding: .utf8), "new tiny model data")
    }

    func testRejectsPlainTextFileAsGGUFModel() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("model.gguf")

        try FileManager.default.createDirectory(
            at: tempURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try "not a real gguf file".write(to: tempURL, atomically: true, encoding: .utf8)

        XCTAssertFalse(ModelDownloader.isGGUFFile(at: tempURL))
    }

    func testRecognizesValidModelWhenTemporaryDownloadFileIsMissing() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let modelDir = root.appendingPathComponent("FitCoachApp")
        let finalURL = modelDir.appendingPathComponent("model.gguf")
        let missingSourceURL = root.appendingPathComponent("vanished-download.tmp")

        try FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true)
        try "GGUFrest-of-file".write(to: finalURL, atomically: true, encoding: .utf8)

        XCTAssertTrue(FileManager.default.fileExists(atPath: finalURL.path))
        XCTAssertTrue(ModelDownloader.isGGUFFile(at: finalURL))
        XCTAssertFalse(FileManager.default.fileExists(atPath: missingSourceURL.path))
    }
}
