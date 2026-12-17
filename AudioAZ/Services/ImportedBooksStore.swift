import AVFoundation
import Combine
import Foundation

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
    func importFile(at source: URL, onCopyProgress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> ImportedBook {
        if let indexError { throw indexError }
        let id = UUID()
        let partial = rootDirectory.appendingPathComponent(Self.partialPrefix + id.uuidString, isDirectory: true)
        let book = try await Self.copyAndReadMetadata(source: source, to: partial, id: id, onCopyProgress: onCopyProgress)
        let updated = [book] + books
        do {
            try writeIndex(updated)
        } catch {
            try? FileManager.default.removeItem(at: partial)
            throw error
        }
        do {
            try FileManager.default.moveItem(at: partial, to: directory(for: book))
        } catch {
            do {
                try writeIndex(books)
                try? FileManager.default.removeItem(at: partial)
            } catch {
                indexError = error
            }
            throw error
        }
        books = updated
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
        source: URL, to directory: URL, id: UUID, onCopyProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> ImportedBook {
        guard source.pathExtension.lowercased() == "m4b" else { throw ImportError.unsupportedType }

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let audioURL = directory.appendingPathComponent("audio.m4b")
        do {
            try await copyFile(from: source, to: audioURL, onCopyProgress: onCopyProgress)
            let asset = AVURLAsset(url: audioURL)
            guard (try? await asset.load(.isPlayable)) == true,
                  let audioTracks = try? await asset.loadTracks(withMediaType: .audio),
                  !audioTracks.isEmpty,
                  let duration = try? await asset.load(.duration).seconds,
                  duration.isFinite, duration > 0 else {
                throw ImportError.unplayableAudio
            }

            let metadata = (try? await asset.load(.commonMetadata)) ?? []
            let title = await text(for: .commonIdentifierTitle, in: metadata)
            var author = await text(for: .commonIdentifierArtist, in: metadata)
            if author == nil {
                author = await text(for: .commonIdentifierAuthor, in: metadata)
            }
            if let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierArtwork).first,
               let artwork = try? await item.load(.dataValue) {
                try artwork.write(to: directory.appendingPathComponent("cover"))
            }
            return ImportedBook(
                id: id,
                title: title ?? source.deletingPathExtension().lastPathComponent,
                author: author,
                duration: duration
            )
        } catch {
            try? fileManager.removeItem(at: directory)
            throw error
        }
    }

    private nonisolated static func copyFile(
        from source: URL, to destination: URL, onCopyProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            copyQueue.async {
                continuation.resume(with: Result {
                    try coordinatedCopy(from: source, to: destination, onCopyProgress: onCopyProgress)
                })
            }
        }
    }

    private nonisolated static func coordinatedCopy(
        from source: URL, to destination: URL, onCopyProgress: @Sendable (Double) -> Void
    ) throws {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }

        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { readableURL in
            do {
                try streamCopy(from: readableURL, to: destination, onCopyProgress: onCopyProgress)
            } catch {
                copyError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let copyError { throw copyError }
        onCopyProgress(1)
    }

    private nonisolated static func streamCopy(
        from source: URL, to destination: URL, onCopyProgress: @Sendable (Double) -> Void
    ) throws {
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
            }
        }
    }

    private nonisolated static func text(for identifier: AVMetadataIdentifier, in metadata: [AVMetadataItem]) async -> String? {
        for item in AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: identifier) {
            if let value = try? await item.load(.stringValue)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !value.isEmpty {
                return value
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
