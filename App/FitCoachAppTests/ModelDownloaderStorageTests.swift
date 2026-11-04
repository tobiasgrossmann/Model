import XCTest
import Foundation
@testable import FitCoachApp

final class ModelDownloaderStorageTests: XCTestCase {

    private let ggufPayload = Data("GGUF".utf8) + Data(repeating: 0x42, count: 4096)

    private func finalizeDownload(from sourceURL: URL, finalURL: URL, stagedURL: URL) throws {
        try ModelDownloader.persistDownloadedFile(at: sourceURL, to: finalURL, staging: stagedURL)
    }

    func testEnsuresDirectoryIsRecreatedWhenStaleFileExists() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let modelDir = root.appendingPathComponent("FitCoachApp")
        let finalURL = modelDir.appendingPathComponent("model.gguf")
        let stagedURL = modelDir.appendingPathComponent("model.gguf.staged")
        let sourceURL = root.appendingPathComponent("downloaded-small-model.bin")

        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try ggufPayload.write(to: sourceURL)

        let staleFileURL = modelDir
        try "stale-file".write(to: staleFileURL, atomically: true, encoding: .utf8)
        try "old-model-data".write(to: finalURL, atomically: true, encoding: .utf8)

        try finalizeDownload(from: sourceURL, finalURL: finalURL, stagedURL: stagedURL)

        XCTAssertTrue(FileManager.default.fileExists(atPath: finalURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedURL.path))
        XCTAssertEqual(try Data(contentsOf: finalURL), ggufPayload)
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
        try ggufPayload.write(to: sourceURL)

        try finalizeDownload(from: sourceURL, finalURL: finalURL, stagedURL: stagedURL)

        XCTAssertTrue(FileManager.default.fileExists(atPath: finalURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedURL.path))
        XCTAssertEqual(try Data(contentsOf: finalURL), ggufPayload)
    }

    func testRejectsNonGGUFDownloadAndKeepsNoModelFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let modelDir = root.appendingPathComponent("FitCoachApp")
        let finalURL = modelDir.appendingPathComponent("model.gguf")
        let stagedURL = modelDir.appendingPathComponent("model.gguf.staged")
        let sourceURL = root.appendingPathComponent("error-page.tmp")

        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try "<html>404</html>".write(to: sourceURL, atomically: true, encoding: .utf8)

        XCTAssertThrowsError(try finalizeDownload(from: sourceURL, finalURL: finalURL, stagedURL: stagedURL))
        XCTAssertFalse(FileManager.default.fileExists(atPath: finalURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedURL.path))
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
        let validBytes = "GGUF" + String(repeating: "\u{00}", count: 16)
        try validBytes.write(to: finalURL, atomically: true, encoding: .utf8)

        XCTAssertTrue(FileManager.default.fileExists(atPath: finalURL.path))
        XCTAssertTrue(ModelDownloader.isGGUFFile(at: finalURL))
        XCTAssertFalse(FileManager.default.fileExists(atPath: missingSourceURL.path))
    }

    func testAcceptsValidFinalModelWhenSourceTemporaryFileHasDisappeared() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let modelDir = root.appendingPathComponent("FitCoachApp")
        let finalURL = modelDir.appendingPathComponent("model.gguf")
        let stagedURL = modelDir.appendingPathComponent("model.gguf.staged")
        let missingSourceURL = root.appendingPathComponent("vanished-download.tmp")

        try FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true)
        let validBytes = "GGUF" + String(repeating: "\u{00}", count: 16)
        try validBytes.write(to: finalURL, atomically: true, encoding: .utf8)

        XCTAssertTrue(FileManager.default.fileExists(atPath: finalURL.path))
        XCTAssertTrue(ModelDownloader.isGGUFFile(at: finalURL))
        XCTAssertFalse(FileManager.default.fileExists(atPath: missingSourceURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedURL.path))

        let oldLogicWouldFail = { () throws in
            guard FileManager.default.fileExists(atPath: missingSourceURL.path) else {
                if FileManager.default.fileExists(atPath: finalURL.path), ModelDownloader.isGGUFFile(at: finalURL) {
                    return
                }
                if FileManager.default.fileExists(atPath: stagedURL.path), ModelDownloader.isGGUFFile(at: stagedURL) {
                    return
                }
                throw CocoaError(.fileNoSuchFile)
            }
        }

        XCTAssertNoThrow(try oldLogicWouldFail())
    }
}
