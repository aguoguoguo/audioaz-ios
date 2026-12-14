import Foundation

@MainActor
final class DownloadManager: ObservableObject {
    @Published private(set) var downloadedBooks: [String: DownloadedBookRecord] = [:]
    @Published private(set) var activeTrackProgress: [Int: Double] = [:]
    @Published private(set) var activeBookDownloads: Set<String> = []

    private let rootDir: URL
    private let indexURL: URL
    private var runningTasks: [String: Task<Void, Never>] = [:]
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(rootDir: URL? = nil) {
        if let rootDir {
            self.rootDir = rootDir
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.rootDir = base.appendingPathComponent("AudioAZ/Downloads", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: self.rootDir, withIntermediateDirectories: true)
        self.indexURL = self.rootDir.appendingPathComponent("index.json")
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
        loadIndex()
    }

    // MARK: - Queries

    var sortedDownloadedBooks: [DownloadedBookRecord] {
        downloadedBooks.values.sorted { $0.updatedAt > $1.updatedAt }
    }

    func isTrackDownloaded(slug: String, trackId: Int) -> Bool {
        guard let record = downloadedBooks[slug], record.downloadedTrackIds.contains(trackId) else {
            return false
        }
        return localAudioURL(slug: slug, trackId: trackId) != nil
    }

    func isBookFullyDownloaded(_ book: AudiobookDetail) -> Bool {
        guard !book.tracks.isEmpty, let record = downloadedBooks[book.slug] else { return false }
        let ids = Set(book.tracks.map(\.id))
        guard ids.isSubset(of: record.downloadedTrackIds) else { return false }
        if book.ebook != nil && !record.ebookDownloaded {
            return false
        }
        return true
    }

    func downloadedTrackCount(for slug: String) -> Int {
        downloadedBooks[slug]?.downloadedTrackIds.count ?? 0
    }

    func localAudioURL(slug: String, trackId: Int) -> URL? {
        let dir = bookDirectory(slug: slug)
        for ext in ["m4a", "mp3", "m4b", "aac", "ogg", "audio"] {
            let candidate = dir.appendingPathComponent("track-\(trackId).\(ext)")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    func localEbookManifest(slug: String) -> EbookManifest? {
        let url = bookDirectory(slug: slug).appendingPathComponent("ebook/manifest.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(EbookManifest.self, from: data)
    }

    func localEbookChapterHTML(slug: String, chapterFile: String) -> String? {
        let url = bookDirectory(slug: slug).appendingPathComponent("ebook/\(chapterFile)")
        return try? String(contentsOf: url, encoding: .utf8)
    }

    func totalStorageBytes() -> Int64 {
        directorySize(at: rootDir)
    }

    func storageBytes(for slug: String) -> Int64 {
        directorySize(at: bookDirectory(slug: slug))
    }

    // MARK: - Actions

    func downloadTrack(book: AudiobookDetail, track: Track) {
        guard let remoteURL = track.streamURL else { return }
        if isTrackDownloaded(slug: book.slug, trackId: track.id) { return }

        Task {
            await performTrackDownload(book: book, track: track, remoteURL: remoteURL)
        }
    }

    func downloadBook(_ book: AudiobookDetail) {
        if activeBookDownloads.contains(book.slug) { return }
        activeBookDownloads.insert(book.slug)

        let task = Task {
            defer {
                activeBookDownloads.remove(book.slug)
                runningTasks.removeValue(forKey: book.slug)
            }
            for track in book.sortedTracks {
                if Task.isCancelled { break }
                if isTrackDownloaded(slug: book.slug, trackId: track.id) { continue }
                guard let url = track.streamURL else { continue }
                await performTrackDownload(book: book, track: track, remoteURL: url)
            }
            if !Task.isCancelled, let ebook = book.ebook {
                await downloadEbook(book: book, meta: ebook)
            }
        }
        runningTasks[book.slug] = task
    }

    func cancelBookDownload(slug: String) {
        runningTasks[slug]?.cancel()
        runningTasks.removeValue(forKey: slug)
        activeBookDownloads.remove(slug)
    }

    func deleteTrack(slug: String, trackId: Int) {
        if let url = localAudioURL(slug: slug, trackId: trackId) {
            try? FileManager.default.removeItem(at: url)
        }
        if var record = downloadedBooks[slug] {
            record.downloadedTrackIds.remove(trackId)
            record.updatedAt = Date()
            if record.downloadedTrackIds.isEmpty && !record.ebookDownloaded {
                downloadedBooks.removeValue(forKey: slug)
                try? FileManager.default.removeItem(at: bookDirectory(slug: slug))
            } else {
                downloadedBooks[slug] = record
            }
            persistIndex()
        }
    }

    func deleteBook(slug: String) {
        cancelBookDownload(slug: slug)
        try? FileManager.default.removeItem(at: bookDirectory(slug: slug))
        downloadedBooks.removeValue(forKey: slug)
        persistIndex()
    }

    func deleteAllDownloads() {
        for slug in Array(runningTasks.keys) {
            cancelBookDownload(slug: slug)
        }
        for slug in Array(downloadedBooks.keys) {
            try? FileManager.default.removeItem(at: bookDirectory(slug: slug))
        }
        downloadedBooks.removeAll()
        persistIndex()
    }

    // MARK: - Internal Download Helpers

    private func performTrackDownload(book: AudiobookDetail, track: Track, remoteURL: URL) async {
        activeTrackProgress[track.id] = 0.05
        defer { activeTrackProgress.removeValue(forKey: track.id) }

        do {
            var request = URLRequest(url: remoteURL)
            request.setValue("AudioAZ-iOS/1.0", forHTTPHeaderField: "User-Agent")
            let (tempURL, response) = try await URLSession.shared.download(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return
            }

            let ext = remoteURL.pathExtension.isEmpty ? "mp3" : remoteURL.pathExtension.lowercased()
            let dir = bookDirectory(slug: book.slug)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let dest = dir.appendingPathComponent("track-\(track.id).\(ext)")
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.moveItem(at: tempURL, to: dest)
            activeTrackProgress[track.id] = 1.0

            var record = downloadedBooks[book.slug] ?? DownloadedBookRecord(
                slug: book.slug,
                book: book,
                downloadedTrackIds: [],
                ebookDownloaded: false,
                updatedAt: Date()
            )
            record.downloadedTrackIds.insert(track.id)
            record.updatedAt = Date()
            downloadedBooks[book.slug] = record
            persistIndex()
        } catch {
            // Silently ignore cancelled or failed downloads; user can retry
        }
    }

    private func downloadEbook(book: AudiobookDetail, meta: EbookMeta) async {
        do {
            let manifest = try await AudioAZAPI.shared.fetchEbookManifest(urlString: meta.manifestURL)
            let ebookDir = bookDirectory(slug: book.slug).appendingPathComponent("ebook", isDirectory: true)
            try FileManager.default.createDirectory(at: ebookDir, withIntermediateDirectories: true)

            let manifestData = try JSONEncoder().encode(manifest)
            try manifestData.write(to: ebookDir.appendingPathComponent("manifest.json"), options: .atomic)

            for chapter in manifest.chapters {
                if Task.isCancelled { return }
                let html = try await AudioAZAPI.shared.fetchEbookChapterHTML(
                    manifestURLString: meta.manifestURL,
                    chapterFile: chapter.file
                )
                let fileURL = ebookDir.appendingPathComponent(chapter.file)
                try html.write(to: fileURL, atomically: true, encoding: .utf8)
            }

            var record = downloadedBooks[book.slug] ?? DownloadedBookRecord(
                slug: book.slug,
                book: book,
                downloadedTrackIds: [],
                ebookDownloaded: true,
                updatedAt: Date()
            )
            record.ebookDownloaded = true
            record.updatedAt = Date()
            downloadedBooks[book.slug] = record
            persistIndex()
        } catch {
            // Non-fatal: ebook can still be streamed online
        }
    }

    private func bookDirectory(slug: String) -> URL {
        let safe = slug.replacingOccurrences(of: "/", with: "_")
        return rootDir.appendingPathComponent(safe, isDirectory: true)
    }

    private func directorySize(at url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let saved = try? decoder.decode([String: DownloadedBookRecord].self, from: data) else {
            return
        }
        downloadedBooks = saved
    }

    private func persistIndex() {
        guard let data = try? encoder.encode(downloadedBooks) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }
}
