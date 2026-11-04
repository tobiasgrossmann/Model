import XCTest
import Foundation

final class ModelDownloadStorageTests: XCTestCase {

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

    func testFinalizeDownloadHandlesStaleDirectoryAndDataFile() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("FitCoachModelDownloadTests")
            .appendingPathComponent(UUID().uuidString)

        let modelDir = tempRoot.appendingPathComponent("FitCoachApp")
        let finalURL = modelDir.appendingPathComponent("model.gguf")
        let stagedURL = modelDir.appendingPathComponent("model.gguf.staged")

        let sourceFileURL = tempRoot.appendingPathComponent("downloaded-small-model.bin")
        let smallPayload = "tiny model payload\nsecond line\n".data(using: .utf8)!
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        try smallPayload.write(to: sourceFileURL)

        let staleFileAtDirectory = modelDir
        try "stale-file".write(to: staleFileAtDirectory, atomically: true, encoding: .utf8)

        let previousVersion = "old-model-data".data(using: .utf8)!
        try previousVersion.write(to: finalURL)

        try finalizeDownload(from: sourceFileURL, finalURL: finalURL, stagedURL: stagedURL)

        XCTAssertTrue(FileManager.default.fileExists(atPath: finalURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedURL.path))

        let savedData = try Data(contentsOf: finalURL)
        XCTAssertEqual(savedData, smallPayload)

        let savedDirectoryAttributes = try FileManager.default.attributesOfItem(atPath: modelDir.path)
        XCTAssertNotNil(savedDirectoryAttributes[.type])
    }

    func testFinalizeDownloadRemovesStaleTempFileBeforeMove() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("FitCoachModelDownloadTests")
            .appendingPathComponent(UUID().uuidString)

        let modelDir = tempRoot.appendingPathComponent("FitCoachApp")
        let finalURL = modelDir.appendingPathComponent("model.gguf")
        let stagedURL = modelDir.appendingPathComponent("model.gguf.staged")

        try FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true)

        let legacyStagedData = "stale temp data".data(using: .utf8)!
        try legacyStagedData.write(to: stagedURL)

        let downloadedData = "new tiny model data".data(using: .utf8)!
        let sourceURL = tempRoot.appendingPathComponent("downloaded-small-model.bin")
        try downloadedData.write(to: sourceURL)

        try finalizeDownload(from: sourceURL, finalURL: finalURL, stagedURL: stagedURL)

        XCTAssertTrue(FileManager.default.fileExists(atPath: finalURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedURL.path))
        XCTAssertEqual(try Data(contentsOf: finalURL), downloadedData)
    }
}
