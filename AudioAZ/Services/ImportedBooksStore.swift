import AVFoundation
import Combine
import Foundation
import UniformTypeIdentifiers

@MainActor
final class ImportedBooksStore: ObservableObject {
    @Published private(set) var books: [ImportedBook] = []

    private let rootDirectory: URL
    private var indexURL: URL { rootDirectory.appendingPathComponent("index.json") }
    private var indexError: Error?
    private static let partialPrefix = ".partial-"
    private nonisolated static let copyQueue = DispatchQueue(label: "AudioAZ.ImportCopy", qos: .userInitiated)

    init(rootDirectory: URL? = nil) {
        self.rootDirectory = rootDirectory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AudioAZ/Imports", isDirectory: true)
        do {
            let data = try Data(contentsOf: indexURL)
            books = try JSONDecoder().decode([ImportedBook].self, from: data)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // A first import may have been interrupted before the index was created.
        } catch {
            ImportLog.shared.record("Reading import index failed: \(ImportLog.describe(error))")
            indexError = ImportError.unreadableIndex
            return
        }
        recoverPartialImports()
    }

    func detail(for slug: String) -> AudiobookDetail? {
        guard let book = books.first(where: { $0.slug == slug }) else { return nil }
        let artworkURL = directory(for: book).appendingPathComponent("cover")
        return book.detail(artworkURL: FileManager.default.fileExists(atPath: artworkURL.path) ? artworkURL : nil)
    }

    func localAudioURL(slug: String, trackId: Int) -> URL? {
        guard trackId == ImportedBook.trackID,
              let book = books.first(where: { $0.slug == slug }) else { return nil }
        let url = directory(for: book).appendingPathComponent("audio.m4b")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    @discardableResult
    func importFile(
        at source: URL, isPickerCopy: Bool = false, onCopyProgress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> ImportedBook {
        let id = UUID()
        let trace = ImportTrace(id: id)
        trace.record("Import started; extensionIsM4B=\(source.pathExtension.lowercased() == "m4b") pickerCopy=\(isPickerCopy)")
        defer {
            if isPickerCopy, FileManager.default.fileExists(atPath: source.path) {
                do {
                    try FileManager.default.removeItem(at: source)
                    trace.record("Temporary picker copy removed")
                } catch {
                    trace.record("Temporary picker copy cleanup failed: \(ImportLog.describe(error))")
                }
            }
        }
        if let indexError { throw trace.failure("Reading import index", indexError) }
        let partial = rootDirectory.appendingPathComponent(Self.partialPrefix + id.uuidString, isDirectory: true)
        let book = try await Self.copyAndReadMetadata(
            source: source, to: partial, isPickerCopy: isPickerCopy, trace: trace, onCopyProgress: onCopyProgress
        )
        let updated = [book] + books
        do {
            trace.record("Writing index; entries=\(updated.count)")
            try trace.perform("Writing import index") { try writeIndex(updated) }
            trace.record("Index written")
        } catch {
            try? FileManager.default.removeItem(at: partial)
            throw error
        }
        do {
            trace.record("Moving staged audiobook")
            try trace.perform("Moving audiobook into Library") {
                try FileManager.default.moveItem(at: partial, to: directory(for: book))
            }
        } catch {
            do {
                try writeIndex(books)
                trace.record("Index rollback completed")
                try? FileManager.default.removeItem(at: partial)
            } catch {
                trace.record("Index rollback failed: \(ImportLog.describe(error))")
                indexError = error
            }
            throw error
        }
        books = updated
        trace.record("Import complete")
        return book
    }

    func delete(_ book: ImportedBook) throws {
        let fileManager = FileManager.default
        let directory = directory(for: book)
        let deletedDirectory = rootDirectory.appendingPathComponent(".deleted-\(book.id.uuidString)")
        let hasFiles = fileManager.fileExists(atPath: directory.path)
        if hasFiles {
            try fileManager.moveItem(at: directory, to: deletedDirectory)
        }
        do {
            let updated = books.filter { $0.id != book.id }
            try writeIndex(updated)
            books = updated
        } catch {
            if hasFiles {
                try? fileManager.moveItem(at: deletedDirectory, to: directory)
            }
            throw error
        }
        if hasFiles {
            try? fileManager.removeItem(at: deletedDirectory)
        }
    }

    private func directory(for book: ImportedBook) -> URL {
        rootDirectory.appendingPathComponent(book.id.uuidString, isDirectory: true)
    }

    private func recoverPartialImports() {
        let fileManager = FileManager.default
        let indexedIDs = Set(books.map(\.id))
        let entries = try? fileManager.contentsOfDirectory(
            at: rootDirectory, includingPropertiesForKeys: nil
        )
        let prefix = Self.partialPrefix
        for entry in entries ?? [] {
            let name = entry.lastPathComponent
            guard name.hasPrefix(prefix), let id = UUID(uuidString: String(name.dropFirst(prefix.count))) else { continue }
            let destination = rootDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
            if indexedIDs.contains(id), !fileManager.fileExists(atPath: destination.path) {
                try? fileManager.moveItem(at: entry, to: destination)
            } else {
                try? fileManager.removeItem(at: entry)
            }
        }
    }

    private func writeIndex(_ updated: [ImportedBook]) throws {
        if let indexError { throw indexError }
        try JSONEncoder().encode(updated).write(to: indexURL, options: .atomic)
    }

    private nonisolated static func copyAndReadMetadata(
        source: URL, to directory: URL, isPickerCopy: Bool, trace: ImportTrace,
        onCopyProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> ImportedBook {
        guard source.pathExtension.lowercased() == "m4b" else {
            throw trace.failure("Checking file type", ImportError.unsupportedType)
        }

        let fileManager = FileManager.default
        try trace.perform("Preparing import storage") {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        trace.record("Staging directory ready")
        let audioURL = directory.appendingPathComponent("audio.m4b")
        do {
            try await stageFile(
                from: source, to: audioURL, isPickerCopy: isPickerCopy, trace: trace, onCopyProgress: onCopyProgress
            )
            let asset = AVURLAsset(url: audioURL)
            trace.record("Checking copied audio")
            let duration: Double
            do {
                let isPlayable = try await asset.load(.isPlayable)
                trace.record("Asset isPlayable=\(isPlayable)")
                guard isPlayable else { throw ImportError.unplayableAudio }
                let audioTracks = try await asset.loadTracks(withMediaType: .audio)
                trace.record("Asset audioTracks=\(audioTracks.count)")
                guard !audioTracks.isEmpty else { throw ImportError.unplayableAudio }
                duration = try await asset.load(.duration).seconds
                trace.record("Asset durationSeconds=\(duration)")
                guard duration.isFinite, duration > 0 else { throw ImportError.unplayableAudio }
            } catch {
                throw trace.failure("Checking copied audio", error)
            }

            trace.record("Reading metadata")
            let metadata: [AVMetadataItem]
            do {
                metadata = try await asset.load(.commonMetadata)
            } catch {
                trace.record("Optional metadata unavailable: \(ImportLog.describe(error))")
                metadata = []
            }
            let title = await text(for: .commonIdentifierTitle, in: metadata, trace: trace)
            var author = await text(for: .commonIdentifierArtist, in: metadata, trace: trace)
            if author == nil {
                author = await text(for: .commonIdentifierAuthor, in: metadata, trace: trace)
            }
            if let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierArtwork).first {
                let artwork: Data?
                do {
                    artwork = try await item.load(.dataValue)
                } catch {
                    trace.record("Optional artwork unavailable: \(ImportLog.describe(error))")
                    artwork = nil
                }
                if let artwork {
                    try trace.perform("Saving artwork") { try artwork.write(to: directory.appendingPathComponent("cover")) }
                    trace.record("Artwork saved; bytes=\(artwork.count)")
                }
            }
            trace.record("Metadata read; items=\(metadata.count) title=\(title != nil) author=\(author != nil)")
            return ImportedBook(
                id: trace.id,
                title: title ?? source.deletingPathExtension().lastPathComponent,
                author: author,
                duration: duration
            )
        } catch {
            try? fileManager.removeItem(at: directory)
            throw error
        }
    }

    private nonisolated static func stageFile(
        from source: URL, to destination: URL, isPickerCopy: Bool, trace: ImportTrace,
        onCopyProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            copyQueue.async {
                continuation.resume(with: Result {
                    if isPickerCopy {
                        logResourceValues(source, label: "Temporary picker copy", trace: trace)
                        do {
                            try FileManager.default.moveItem(at: source, to: destination)
                            trace.record("Temporary picker copy moved to staging")
                        } catch {
                            trace.record("Temporary picker copy move failed; trying a streamed copy: \(ImportLog.describe(error))")
                            try trace.perform("Copying audiobook") {
                                try streamCopy(from: source, to: destination, trace: trace, onCopyProgress: onCopyProgress)
                            }
                        }
                        onCopyProgress(1)
                    } else {
                        try coordinatedCopy(from: source, to: destination, trace: trace, onCopyProgress: onCopyProgress)
                    }
                })
            }
        }
    }

    private nonisolated static func coordinatedCopy(
        from source: URL, to destination: URL, trace: ImportTrace, onCopyProgress: @Sendable (Double) -> Void
    ) throws {
        let scoped = source.startAccessingSecurityScopedResource()
        trace.record("Security scope started=\(scoped)")
        defer {
            if scoped {
                source.stopAccessingSecurityScopedResource()
                trace.record("Security scope ended")
            }
        }

        logResourceValues(source, label: "Selected file", trace: trace)
        var coordinationError: NSError?
        var copyError: Error?
        var didCopy = false
        trace.record("File coordination started")
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { readableURL in
            trace.record("File coordinator granted access")
            logResourceValues(readableURL, label: "Coordinated file", trace: trace)
            do {
                try streamCopy(from: readableURL, to: destination, trace: trace, onCopyProgress: onCopyProgress)
                didCopy = true
            } catch {
                copyError = error
            }
        }
        if let coordinationError { throw trace.failure("Coordinating file access", coordinationError) }
        trace.record("File coordination returned")
        if let copyError { throw trace.failure("Copying audiobook", copyError) }
        guard didCopy else { throw trace.failure("Coordinating file access", CocoaError(.fileReadUnknown)) }
        onCopyProgress(1)
    }

    private nonisolated static func logResourceValues(_ url: URL, label: String, trace: ImportTrace) {
        do {
            let values = try url.resourceValues(forKeys: [
                .fileSizeKey, .contentTypeKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey
            ])
            let size = values.fileSize.map(String.init) ?? "unknown"
            let type = values.contentType?.identifier ?? "unknown"
            let cloud = values.isUbiquitousItem.map { String($0) } ?? "unknown"
            let download = values.ubiquitousItemDownloadingStatus?.rawValue ?? "unknown"
            trace.record("\(label): bytes=\(size) type=\(type) iCloud=\(cloud) downloadStatus=\(download)")
        } catch {
            trace.record("\(label) resource values unavailable: \(ImportLog.describe(error))")
        }
    }

    private nonisolated static func streamCopy(
        from source: URL, to destination: URL, trace: ImportTrace, onCopyProgress: @Sendable (Double) -> Void
    ) throws {
        trace.record("Copy started")
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }

        let fileSize = try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize
        var copied = 0
        var lastPercent = 0
        var lastMilestone = 0
        if let fileSize, fileSize > 0 { onCopyProgress(0) }
        while true {
            let bytesCopied = try autoreleasepool {
                guard let chunk = try input.read(upToCount: 1024 * 1024), !chunk.isEmpty else { return 0 }
                try output.write(contentsOf: chunk)
                return chunk.count
            }
            guard bytesCopied > 0 else { break }
            copied += bytesCopied
            if let fileSize, fileSize > 0 {
                let percent = Int(min(Double(copied) / Double(fileSize), 0.99) * 100)
                if percent > lastPercent {
                    lastPercent = percent
                    onCopyProgress(Double(percent) / 100)
                }
                if percent / 10 > lastMilestone {
                    lastMilestone = percent / 10
                    trace.record("Copy progress: \(percent)% bytes=\(copied)/\(fileSize)")
                }
            } else if copied / (64 * 1024 * 1024) > lastMilestone {
                lastMilestone = copied / (64 * 1024 * 1024)
                trace.record("Copy progress: bytes=\(copied)")
            }
        }
        trace.record("Copy completed: bytes=\(copied)")
    }

    private nonisolated static func text(
        for identifier: AVMetadataIdentifier, in metadata: [AVMetadataItem], trace: ImportTrace
    ) async -> String? {
        for item in AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: identifier) {
            do {
                if let value = try await item.load(.stringValue)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !value.isEmpty {
                    return value
                }
            } catch {
                trace.record("Optional metadata field unavailable: \(ImportLog.describe(error))")
            }
        }
        return nil
    }

    private enum ImportError: LocalizedError {
        case unsupportedType
        case unplayableAudio
        case unreadableIndex

        var errorDescription: String? {
            switch self {
            case .unsupportedType: return "Only M4B audiobook files can be imported."
            case .unplayableAudio: return "This file does not contain playable audiobook audio."
            case .unreadableIndex: return "The imported audiobooks index couldn't be read. No files were imported."
            }
        }
    }
}

struct ImportedBook: Codable, Identifiable, Equatable, Sendable {
    static let trackID = 1
    private static let slugPrefix = "import:"

    let id: UUID
    let title: String
    let author: String?
    let duration: Double

    var slug: String { Self.slugPrefix + id.uuidString }

    static func isImported(slug: String) -> Bool {
        slug.hasPrefix(slugPrefix)
    }

    func detail(artworkURL: URL?) -> AudiobookDetail {
        let track = Track(
            id: Self.trackID, title: title, audioURL: nil, order: 1, size: nil,
            duration: duration, contentType: "audio/mp4", readers: nil
        )
        return AudiobookDetail(
            id: Self.trackID, title: title, slug: slug, authorDisplay: author, authors: nil,
            imageURL: artworkURL?.absoluteString, description: nil, languageDisplay: nil,
            languages: nil, isAdult: nil, aiNarrated: nil, hasEbook: false, level: nil,
            durationSeconds: duration, totalDuration: nil, contentSource: nil, genres: nil,
            tracks: [track], ebook: nil, collections: nil
        )
    }
}
