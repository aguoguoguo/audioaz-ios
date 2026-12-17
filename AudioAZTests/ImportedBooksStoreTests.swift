import AVFoundation
import Combine
import XCTest
@testable import AudioAZ

final class ImportedBooksStoreTests: XCTestCase {
    @MainActor
    func testImportCopiesAudioAndPersistsUntilDeleted() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = try makeAudiobook(in: root)
        let sourceData = try Data(contentsOf: source)
        let importsDirectory = root.appendingPathComponent("Imports")
        let store = ImportedBooksStore(rootDirectory: importsDirectory)
        let book = try await store.importFile(at: source)
        let local = try XCTUnwrap(store.localAudioURL(slug: book.slug, trackId: ImportedBook.trackID))
        XCTAssertEqual(book.title, "Untitled Audio")
        XCTAssertEqual(book.duration, 1, accuracy: 0.1)
        XCTAssertNotEqual(local, source)
        XCTAssertEqual(try Data(contentsOf: local), sourceData)
        XCTAssertEqual(try Data(contentsOf: source), sourceData)

        try FileManager.default.removeItem(at: source)
        let reloaded = ImportedBooksStore(rootDirectory: importsDirectory)
        XCTAssertEqual(reloaded.books, [book])
        let detail = try XCTUnwrap(reloaded.detail(for: book.slug))
        XCTAssertEqual(detail.title, book.title)
        XCTAssertEqual(detail.tracks.count, 1)
        XCTAssertEqual(reloaded.localAudioURL(slug: book.slug, trackId: try XCTUnwrap(detail.tracks.first?.id)), local)

        let downloads = DownloadManager(rootDir: root.appendingPathComponent("Downloads"))
        downloads.deleteAllDownloads()
        XCTAssertTrue(FileManager.default.fileExists(atPath: local.path))

        try reloaded.delete(book)
        XCTAssertFalse(FileManager.default.fileExists(atPath: local.path))
        XCTAssertNil(reloaded.detail(for: book.slug))
        XCTAssertTrue(ImportedBooksStore(rootDirectory: importsDirectory).books.isEmpty)
    }

    @MainActor
    func testImportAdoptsTemporaryPickerCopy() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let original = try makeAudiobook(in: root)
        let pickerDirectory = root.appendingPathComponent("Picker")
        try FileManager.default.createDirectory(at: pickerDirectory, withIntermediateDirectories: true)
        let pickerCopy = pickerDirectory.appendingPathComponent(original.lastPathComponent)
        try FileManager.default.copyItem(at: original, to: pickerCopy)

        let imports = ImportedBooksStore(rootDirectory: root.appendingPathComponent("Imports"))
        let book = try await imports.importFile(at: pickerCopy, isPickerCopy: true)
        let local = try XCTUnwrap(imports.localAudioURL(slug: book.slug, trackId: ImportedBook.trackID))
        XCTAssertEqual(try Data(contentsOf: original), try Data(contentsOf: local))
        XCTAssertFalse(FileManager.default.fileExists(atPath: pickerCopy.path))
        XCTAssertEqual(book.title, "Untitled Audio")
    }

    @MainActor
    func testRejectedPickerCopyIsRemoved() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let pickerCopy = root.appendingPathComponent("Wrong Extension.m4a")
        try Data([0]).write(to: pickerCopy)
        let imports = ImportedBooksStore(rootDirectory: root.appendingPathComponent("Imports"))
        do {
            try await imports.importFile(at: pickerCopy, isPickerCopy: true)
            XCTFail("Expected the non-M4B selection to be rejected")
        } catch {
            XCTAssertFalse(FileManager.default.fileExists(atPath: pickerCopy.path))
            XCTAssertTrue(imports.books.isEmpty)
        }
    }

    @MainActor
    func testMultiChunkImportReportsProgressAndPreservesAudio() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = try makeAudiobook(in: root)
        let paddingSize: UInt32 = 8 * 1024 * 1024
        do {
            let file = try FileHandle(forWritingTo: source)
            defer { try? file.close() }
            let initialSize = try file.seekToEnd()
            var atomSize = paddingSize.bigEndian
            try file.write(contentsOf: withUnsafeBytes(of: &atomSize) { Data($0) })
            try file.write(contentsOf: Data("free".utf8))
            try file.truncate(atOffset: initialSize + UInt64(paddingSize))
        }

        let imports = ImportedBooksStore(rootDirectory: root.appendingPathComponent("Imports"))
        let (updates, continuation) = AsyncStream<(Double, Bool)>.makeStream()
        defer { continuation.finish() }
        let imported = try await imports.importFile(at: source) { progress in
            continuation.yield((progress, Thread.isMainThread))
        }
        continuation.finish()
        var progress: [Double] = []
        for await (fraction, onMainThread) in updates {
            XCTAssertFalse(onMainThread)
            progress.append(fraction)
        }

        XCTAssertEqual(progress.first, 0)
        XCTAssertTrue(progress.contains { $0 > 0 && $0 < 1 })
        XCTAssertEqual(progress.last, 1)
        XCTAssertEqual(progress, progress.sorted())
        let local = try XCTUnwrap(imports.localAudioURL(slug: imported.slug, trackId: ImportedBook.trackID))
        XCTAssertEqual(try Data(contentsOf: local), try Data(contentsOf: source))
        XCTAssertEqual(imported.duration, 1, accuracy: 0.1)
    }

    @MainActor
    func testInvalidM4BDoesNotCreateLibraryEntry() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = root.appendingPathComponent("Invalid.m4b")
        try Data("Not audio".utf8).write(to: source)
        let importsDirectory = root.appendingPathComponent("Imports")
        let store = ImportedBooksStore(rootDirectory: importsDirectory)
        do {
            try await store.importFile(at: source)
            XCTFail("Expected invalid audio to be rejected")
        } catch {
            XCTAssertTrue(store.books.isEmpty)
            XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: importsDirectory.path).isEmpty)
        }
    }

    @MainActor
    func testReloadRecoversIndexedPartialAndOnlyRemovesUnindexedPartials() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }

        let book = ImportedBook(id: UUID(), title: "Indexed Audio", author: nil, duration: 30)
        let indexed = root.appendingPathComponent(book.id.uuidString, isDirectory: true)
        let pending = root.appendingPathComponent(".partial-" + book.id.uuidString, isDirectory: true)
        let interrupted = root.appendingPathComponent(".partial-" + UUID().uuidString, isDirectory: true)
        let unindexed = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        for directory in [pending, interrupted, unindexed] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data([0]).write(to: directory.appendingPathComponent("audio.m4b"))
        }
        try JSONEncoder().encode([book]).write(to: root.appendingPathComponent("index.json"))

        let reloaded = ImportedBooksStore(rootDirectory: root)
        XCTAssertEqual(reloaded.books, [book])
        XCTAssertNotNil(reloaded.localAudioURL(slug: book.slug, trackId: ImportedBook.trackID))
        XCTAssertTrue(FileManager.default.fileExists(atPath: indexed.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: unindexed.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: pending.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: interrupted.path))
    }

    @MainActor
    func testInvalidIndexIsNotReplacedByImport() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let imports = root.appendingPathComponent("Imports", isDirectory: true)
        let existing = imports.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: existing, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let index = imports.appendingPathComponent("index.json")
        let invalidData = Data("not a valid index".utf8)
        try invalidData.write(to: index)
        let source = try makeAudiobook(in: root)
        let store = ImportedBooksStore(rootDirectory: imports)
        do {
            try await store.importFile(at: source)
            XCTFail("Expected import to fail rather than overwrite the unreadable index")
        } catch {
            XCTAssertEqual(try Data(contentsOf: index), invalidData)
            XCTAssertTrue(FileManager.default.fileExists(atPath: existing.path))
            XCTAssertEqual(
                Set(try FileManager.default.contentsOfDirectory(atPath: imports.path)),
                [index.lastPathComponent, existing.lastPathComponent]
            )
        }
    }

    @MainActor
    func testImportedBookRestartsFromBeginningAtEnd() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let imports = ImportedBooksStore(rootDirectory: root.appendingPathComponent("Imports"))
        let imported = try await imports.importFile(at: makeAudiobook(in: root))
        let book = try XCTUnwrap(imports.detail(for: imported.slug))
        let track = try XCTUnwrap(book.tracks.first)
        let library = LibraryStore(storageURL: root.appendingPathComponent("library.json"))
        let player = AudioPlayerManager(
            libraryStore: library,
            downloadManager: DownloadManager(rootDir: root.appendingPathComponent("Downloads")),
            importedBooksStore: imports,
            settingsStore: SettingsStore()
        )
        defer { player.stopIfPlaying(slug: book.slug) }

        library.updateProgress(
            book: book, trackIndex: 0, track: track,
            currentTime: imported.duration, duration: imported.duration, markCompleted: true
        )
        player.play(book: book)
        XCTAssertEqual(player.currentTime, 0)

        player.pause()
        player.seek(to: player.duration)
        XCTAssertEqual(player.currentTime, imported.duration)
        player.resumeAfterInterruption()
        XCTAssertEqual(player.currentTime, imported.duration)
        XCTAssertFalse(player.isPlaying)
        player.resume()
        XCTAssertEqual(player.currentTime, 0)
    }

    @MainActor
    func testFailedImportedBookPlaybackStaysStoppedOnRetry() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let imports = ImportedBooksStore(rootDirectory: root.appendingPathComponent("Imports"))
        let imported = try await imports.importFile(at: makeAudiobook(in: root))
        let book = try XCTUnwrap(imports.detail(for: imported.slug))
        let local = try XCTUnwrap(imports.localAudioURL(slug: imported.slug, trackId: ImportedBook.trackID))
        try Data("Not audio".utf8).write(to: local)
        let player = AudioPlayerManager(
            libraryStore: LibraryStore(storageURL: root.appendingPathComponent("library.json")),
            downloadManager: DownloadManager(rootDir: root.appendingPathComponent("Downloads")),
            importedBooksStore: imports,
            settingsStore: SettingsStore()
        )
        defer { player.stopIfPlaying(slug: book.slug) }

        for isRetry in [false, true] {
            let failed = expectation(description: isRetry ? "Retry fails" : "Initial playback fails")
            let observation = player.$errorMessage.dropFirst().compactMap { $0 }.first().sink { _ in
                failed.fulfill()
            }
            if isRetry {
                player.togglePlayPause()
            } else {
                player.play(book: book)
            }
            XCTAssertNil(player.errorMessage)
            XCTAssertFalse(player.isPlaying)
            await fulfillment(of: [failed], timeout: 5)
            observation.cancel()
            XCTAssertNotNil(player.errorMessage)
            XCTAssertFalse(player.isPlaying)
            XCTAssertFalse(player.isPlaybackRequested)
            XCTAssertFalse(player.isBuffering)
        }
    }

    private func makeAudiobook(in directory: URL) throws -> URL {
        let m4a = directory.appendingPathComponent("Untitled Audio.m4a")
        let m4b = directory.appendingPathComponent("Untitled Audio.M4B")
        let sampleRate = 44_100.0
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sampleRate)))
        buffer.frameLength = buffer.frameCapacity
        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
        for index in 0..<Int(buffer.frameLength) {
            samples[index] = 0
        }
        do {
            let file = try AVAudioFile(forWriting: m4a, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: 1
            ])
            try file.write(from: buffer)
        }
        try FileManager.default.moveItem(at: m4a, to: m4b)
        return m4b
    }
}
