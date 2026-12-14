import Foundation

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var progressBySlug: [String: ListeningProgress] = [:]
    @Published private(set) var savedBooks: [AudiobookSummary] = []
    @Published private(set) var bookmarksBySlug: [String: [Bookmark]] = [:]

    private let storageURL: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private struct Snapshot: Codable {
        var progressBySlug: [String: ListeningProgress]
        var savedBooks: [AudiobookSummary]
        var bookmarksBySlug: [String: [Bookmark]]
    }

    init(storageURL: URL? = nil) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let dir = base.appendingPathComponent("AudioAZ", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.storageURL = dir.appendingPathComponent("library.json")
        }
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
        load()
    }

    // MARK: - Queries

    var continueListening: [ListeningProgress] {
        progressBySlug.values.sorted { $0.lastPlayedAt > $1.lastPlayedAt }
    }

    var allBookmarks: [Bookmark] {
        bookmarksBySlug.values
            .flatMap { $0 }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func progress(for slug: String) -> ListeningProgress? {
        progressBySlug[slug]
    }

    func isSaved(slug: String) -> Bool {
        savedBooks.contains { $0.slug == slug }
    }

    func bookmarks(for slug: String) -> [Bookmark] {
        (bookmarksBySlug[slug] ?? []).sorted { $0.createdAt > $1.createdAt }
    }

    // MARK: - Mutations

    func updateProgress(
        book: AudiobookDetail,
        trackIndex: Int,
        track: Track,
        currentTime: Double,
        duration: Double,
        markCompleted: Bool = false
    ) {
        var existing = progressBySlug[book.slug]
        var completed = existing?.completedTrackIds ?? []
        if markCompleted {
            completed.insert(track.id)
        }
        let updated = ListeningProgress(
            slug: book.slug,
            bookId: book.id,
            title: book.title,
            author: book.displayAuthor,
            imageURL: book.imageURL,
            trackIndex: trackIndex,
            trackId: track.id,
            trackTitle: track.title,
            totalTracks: max(book.tracks.count, 1),
            currentTime: max(0, currentTime),
            duration: max(0, duration),
            lastPlayedAt: Date(),
            completedTrackIds: completed
        )
        progressBySlug[book.slug] = updated
        persist()
    }

    func removeProgress(slug: String) {
        progressBySlug.removeValue(forKey: slug)
        persist()
    }

    func clearHistory() {
        progressBySlug.removeAll()
        persist()
    }

    func toggleSaved(_ book: AudiobookSummary) {
        if let idx = savedBooks.firstIndex(where: { $0.slug == book.slug }) {
            savedBooks.remove(at: idx)
        } else {
            savedBooks.insert(book, at: 0)
        }
        persist()
    }

    func addBookmark(_ bookmark: Bookmark) {
        var list = bookmarksBySlug[bookmark.slug] ?? []
        list.insert(bookmark, at: 0)
        bookmarksBySlug[bookmark.slug] = list
        persist()
    }

    func deleteBookmark(_ bookmark: Bookmark) {
        guard var list = bookmarksBySlug[bookmark.slug] else { return }
        list.removeAll { $0.id == bookmark.id }
        if list.isEmpty {
            bookmarksBySlug.removeValue(forKey: bookmark.slug)
        } else {
            bookmarksBySlug[bookmark.slug] = list
        }
        persist()
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: storageURL),
              let snap = try? decoder.decode(Snapshot.self, from: data) else {
            return
        }
        progressBySlug = snap.progressBySlug
        savedBooks = snap.savedBooks
        bookmarksBySlug = snap.bookmarksBySlug
    }

    private func persist() {
        let snap = Snapshot(
            progressBySlug: progressBySlug,
            savedBooks: savedBooks,
            bookmarksBySlug: bookmarksBySlug
        )
        guard let data = try? encoder.encode(snap) else { return }
        try? data.write(to: storageURL, options: .atomic)
    }
}
