import Foundation

// MARK: - API Envelopes

struct APIEnvelope<T: Decodable>: Decodable {
    let data: T
}

struct PaginatedAudiobooks: Decodable {
    let items: [AudiobookSummary]
    let total: Int?
    let hasMore: Bool?

    enum CodingKeys: String, CodingKey {
        case items
        case total
        case hasMore = "has_more"
    }
}

struct SearchResultsData: Decodable {
    let query: String?
    let items: [AudiobookSummary]
}

struct GenresData: Decodable {
    let genres: [GenreItem]
}

struct PaginatedAuthors: Decodable {
    let items: [AuthorProfile]
    let hasMore: Bool?

    enum CodingKeys: String, CodingKey {
        case items
        case hasMore = "has_more"
    }
}

struct LanguagesData: Decodable {
    let items: [LanguageItem]
}

// MARK: - Core Domain Models

struct LanguageRef: Codable, Hashable, Sendable {
    let name: String
    let code: String
}

struct LanguageItem: Codable, Identifiable, Hashable, Sendable {
    let code: String
    let name: String
    let nativeName: String?
    let count: Int?

    var id: String { code }

    var displayName: String {
        if let native = nativeName, !native.isEmpty, native != name {
            return "\(name) (\(native))"
        }
        return name
    }

    enum CodingKeys: String, CodingKey {
        case code
        case name
        case nativeName = "native_name"
        case count
    }
}

struct AuthorRef: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let slug: String
}

struct AuthorWrapper: Codable, Hashable, Sendable {
    let author: AuthorRef
}

struct AuthorProfile: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let slug: String
    let name: String
    let firstName: String?
    let lastName: String?
    let dob: Int?
    let dod: Int?
    let bio: String?
    let websiteURL: String?
    let imageURL: String?

    var lifespanText: String? {
        switch (dob, dod) {
        case let (b?, d?): return "\(b) – \(d)"
        case let (b?, nil): return "b. \(b)"
        case let (nil, d?): return "d. \(d)"
        default: return nil
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, slug, name, dob, dod, bio
        case firstName = "first_name"
        case lastName = "last_name"
        case websiteURL = "website_url"
        case imageURL = "image_url"
    }
}

struct GenreRef: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let slug: String
}

struct GenreWrapper: Codable, Hashable, Sendable {
    let genre: GenreRef
}

struct GenreItem: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let slug: String
    let name: String
    let parentId: Int?
    let count: Int?

    enum CodingKeys: String, CodingKey {
        case id, slug, name, count
        case parentId = "parent_id"
    }
}

struct ReaderRef: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let slug: String?
}

struct Track: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let audioURL: String?
    let order: Int
    let size: Int64?
    let duration: Double?
    let contentType: String?
    let readers: [ReaderRef]?

    var streamURL: URL? {
        guard let raw = audioURL, !raw.isEmpty else { return nil }
        return URL(string: raw)
    }

    var formattedDuration: String? {
        guard let duration, duration > 0 else { return nil }
        return TimeFormatter.format(duration)
    }

    enum CodingKeys: String, CodingKey {
        case id, title, order, size, duration, readers
        case audioURL = "audio_url"
        case contentType = "content_type"
    }
}

struct EbookMeta: Codable, Hashable, Sendable {
    let manifestURL: String
    let version: String?
    let chapters: Int?
    let words: Int?
    let language: String?
    let followDefault: Bool?
    let level: String?

    enum CodingKeys: String, CodingKey {
        case version, chapters, words, language, level
        case manifestURL = "manifest_url"
        case followDefault = "follow_default"
    }
}

struct CollectionRef: Codable, Identifiable, Hashable, Sendable {
    let slug: String
    let title: String
    let shortTitle: String?
    let locale: String?

    var id: String { slug }
    var displayTitle: String { shortTitle ?? title }

    enum CodingKeys: String, CodingKey {
        case slug, title, locale
        case shortTitle = "short_title"
    }
}

struct CollectionSummary: Codable, Identifiable, Hashable, Sendable {
    let slug: String
    let title: String
    let shortTitle: String?
    let description: String?
    let bookCount: Int?
    let covers: [String]?

    var id: String { slug }
    var displayTitle: String { shortTitle ?? title }

    enum CodingKeys: String, CodingKey {
        case slug, title, description, covers
        case shortTitle = "short_title"
        case bookCount = "book_count"
    }
}

struct CollectionDetail: Decodable {
    let slug: String
    let title: String
    let shortTitle: String?
    let description: String?
    let bookCount: Int?
    let total: Int?
    let covers: [String]?
    let items: [AudiobookSummary]

    var displayTitle: String { shortTitle ?? title }

    enum CodingKeys: String, CodingKey {
        case slug, title, description, covers, items, total
        case shortTitle = "short_title"
        case bookCount = "book_count"
    }
}

struct AudiobookSummary: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let slug: String
    let authorDisplay: String?
    let authors: [AuthorWrapper]?
    let imageURL: String?
    let description: String?
    let languageDisplay: String?
    let languages: [LanguageRef]?
    let isAdult: Bool?
    let aiNarrated: Bool?
    let hasEbook: Bool?
    let level: String?
    let durationSeconds: Double?
    let contentSource: String?
    let genres: [GenreWrapper]?

    var coverURL: URL? {
        guard let raw = imageURL, !raw.isEmpty else { return nil }
        return URL(string: raw)
    }

    var displayAuthor: String {
        if let display = authorDisplay, !display.isEmpty {
            return display
        }
        if let names = authors?.map(\.author.name), !names.isEmpty {
            return names.joined(separator: ", ")
        }
        return "Unknown Author"
    }

    var formattedDuration: String? {
        guard let durationSeconds, durationSeconds > 0 else { return nil }
        return TimeFormatter.formatHoursMinutes(durationSeconds)
    }

    enum CodingKeys: String, CodingKey {
        case id, title, slug, authors, description, languages, level, genres
        case authorDisplay = "author_display"
        case imageURL = "image_url"
        case languageDisplay = "language_display"
        case isAdult = "is_adult"
        case aiNarrated = "ai_narrated"
        case hasEbook = "has_ebook"
        case durationSeconds = "duration_seconds"
        case contentSource = "content_source"
    }
}

struct AudiobookDetail: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let slug: String
    let authorDisplay: String?
    let authors: [AuthorWrapper]?
    let imageURL: String?
    let description: String?
    let languageDisplay: String?
    let languages: [LanguageRef]?
    let isAdult: Bool?
    let aiNarrated: Bool?
    let hasEbook: Bool?
    let level: String?
    let durationSeconds: Double?
    let totalDuration: Double?
    let contentSource: String?
    let genres: [GenreWrapper]?
    let tracks: [Track]
    let ebook: EbookMeta?
    let collections: [CollectionRef]?

    var coverURL: URL? {
        guard let raw = imageURL, !raw.isEmpty else { return nil }
        return URL(string: raw)
    }

    var displayAuthor: String {
        if let display = authorDisplay, !display.isEmpty {
            return display
        }
        if let names = authors?.map(\.author.name), !names.isEmpty {
            return names.joined(separator: ", ")
        }
        return "Unknown Author"
    }

    var sortedTracks: [Track] {
        tracks.sorted { $0.order < $1.order }
    }

    var computedDuration: Double? {
        if let d = durationSeconds ?? totalDuration, d > 0 { return d }
        let sum = tracks.compactMap(\.duration).reduce(0, +)
        return sum > 0 ? sum : nil
    }

    var summary: AudiobookSummary {
        AudiobookSummary(
            id: id,
            title: title,
            slug: slug,
            authorDisplay: authorDisplay,
            authors: authors,
            imageURL: imageURL,
            description: description,
            languageDisplay: languageDisplay,
            languages: languages,
            isAdult: isAdult,
            aiNarrated: aiNarrated,
            hasEbook: hasEbook ?? (ebook != nil),
            level: level,
            durationSeconds: computedDuration,
            contentSource: contentSource,
            genres: genres
        )
    }

    enum CodingKeys: String, CodingKey {
        case id, title, slug, authors, description, languages, level, genres, tracks, ebook, collections
        case authorDisplay = "author_display"
        case imageURL = "image_url"
        case languageDisplay = "language_display"
        case isAdult = "is_adult"
        case aiNarrated = "ai_narrated"
        case hasEbook = "has_ebook"
        case durationSeconds = "duration_seconds"
        case totalDuration = "total_duration"
        case contentSource = "content_source"
    }
}

// MARK: - Ebook Models

struct EbookChapter: Codable, Identifiable, Hashable, Sendable {
    let n: Int
    let title: String
    let file: String
    let words: Int?
    let blocks: Int?
    let trackOrder: Int?

    var id: Int { n }

    enum CodingKeys: String, CodingKey {
        case n, title, file, words, blocks
        case trackOrder = "track_order"
    }
}

struct EbookTrackMapping: Codable, Hashable, Sendable {
    let order: Int
    let chapters: [Int]
}

struct EbookManifest: Codable, Sendable {
    let slug: String
    let version: String?
    let title: String
    let author: String?
    let language: String?
    let words: Int?
    let chapters: [EbookChapter]
    let tracks: [EbookTrackMapping]?
    let followDefault: Bool?

    enum CodingKeys: String, CodingKey {
        case slug, version, title, author, language, words, chapters, tracks
        case followDefault = "follow_default"
    }
}

// MARK: - Local Persistence Models

struct ListeningProgress: Codable, Identifiable, Hashable, Sendable {
    var id: String { slug }
    let slug: String
    let bookId: Int
    var title: String
    var author: String
    var imageURL: String?
    var trackIndex: Int
    var trackId: Int
    var trackTitle: String
    var totalTracks: Int
    var currentTime: Double
    var duration: Double
    var lastPlayedAt: Date
    var completedTrackIds: Set<Int>

    var trackFraction: Double {
        guard duration > 0 else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    var overallFraction: Double {
        guard totalTracks > 0 else { return trackFraction }
        let completed = Double(completedTrackIds.count)
        let currentContribution = completedTrackIds.contains(trackId) ? 0 : trackFraction
        return min(max((completed + currentContribution) / Double(totalTracks), 0), 1)
    }
}

struct Bookmark: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let slug: String
    let bookTitle: String
    let bookImageURL: String?
    let trackIndex: Int
    let trackId: Int
    let trackTitle: String
    let timestamp: Double
    var note: String
    let createdAt: Date

    init(
        id: UUID = UUID(),
        slug: String,
        bookTitle: String,
        bookImageURL: String?,
        trackIndex: Int,
        trackId: Int,
        trackTitle: String,
        timestamp: Double,
        note: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.slug = slug
        self.bookTitle = bookTitle
        self.bookImageURL = bookImageURL
        self.trackIndex = trackIndex
        self.trackId = trackId
        self.trackTitle = trackTitle
        self.timestamp = timestamp
        self.note = note
        self.createdAt = createdAt
    }
}

struct DownloadedBookRecord: Codable, Identifiable, Hashable, Sendable {
    var id: String { slug }
    let slug: String
    let book: AudiobookDetail
    var downloadedTrackIds: Set<Int>
    var ebookDownloaded: Bool
    var updatedAt: Date
}

struct PositionJumpEvent: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let slug: String
    let fromTrackIndex: Int
    let fromTrackTitle: String
    let fromTime: Double
    let toTrackIndex: Int
    let toTrackTitle: String
    let toTime: Double
    let reason: String
    let timestamp: Date

    init(
        id: UUID = UUID(),
        slug: String,
        fromTrackIndex: Int,
        fromTrackTitle: String,
        fromTime: Double,
        toTrackIndex: Int,
        toTrackTitle: String,
        toTime: Double,
        reason: String,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.slug = slug
        self.fromTrackIndex = fromTrackIndex
        self.fromTrackTitle = fromTrackTitle
        self.fromTime = fromTime
        self.toTrackIndex = toTrackIndex
        self.toTrackTitle = toTrackTitle
        self.toTime = toTime
        self.reason = reason
        self.timestamp = timestamp
    }

    var isSameTrack: Bool {
        fromTrackIndex == toTrackIndex
    }
}

enum SleepTimerOption: String, CaseIterable, Identifiable, Sendable {
    case off = "Off"
    case fiveMinutes = "5 min"
    case fifteenMinutes = "15 min"
    case thirtyMinutes = "30 min"
    case fortyFiveMinutes = "45 min"
    case sixtyMinutes = "60 min"
    case endOfChapter = "End of chapter"

    var id: String { rawValue }

    var seconds: TimeInterval? {
        switch self {
        case .off, .endOfChapter: return nil
        case .fiveMinutes: return 5 * 60
        case .fifteenMinutes: return 15 * 60
        case .thirtyMinutes: return 30 * 60
        case .fortyFiveMinutes: return 45 * 60
        case .sixtyMinutes: return 60 * 60
        }
    }
}

// MARK: - Formatting Helpers

enum TimeFormatter {
    static func format(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }

    static func formatHoursMinutes(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds > 0 else { return "" }
        let totalMinutes = Int(seconds / 60)
        let h = totalMinutes / 60
        let m = totalMinutes % 60
        if h > 0 && m > 0 {
            return "\(h)h \(m)m"
        } else if h > 0 {
            return "\(h)h"
        } else {
            return "\(max(1, m))m"
        }
    }
}
