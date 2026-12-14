import Foundation

enum AudioAZAPIError: LocalizedError {
    case invalidURL
    case httpError(Int)
    case decodingError(Error)
    case networkError(Error)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Could not construct AudioAZ request URL."
        case let .httpError(code):
            return "AudioAZ server returned status \(code)."
        case let .decodingError(err):
            return "Failed to read AudioAZ data: \(err.localizedDescription)"
        case let .networkError(err):
            return err.localizedDescription
        }
    }
}

enum AudiobookSort: String, CaseIterable, Identifiable {
    case popular = "popular"
    case latest = "latest"
    case title = "title"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .popular: return "Popular"
        case .latest: return "Newest"
        case .title: return "A–Z"
        }
    }
}

actor AudioAZAPI {
    static let shared = AudioAZAPI()
    static let baseURL = "https://api.audioaz.com/v1"
    static let kidsGenreId = 28 // Children's Fiction
    static let kidsSafeGenreIds: Set<Int> = [28, 29, 1, 9, 68, 79, 89, 168, 174, 182, 238, 239, 240, 241, 249]

    private let session: URLSession
    private let decoder: JSONDecoder
    private var detailCache: [String: AudiobookDetail] = [:]
    private var manifestCache: [String: EbookManifest] = [:]

    init(session: URLSession = .shared) {
        self.session = session
        self.decoder = JSONDecoder()
    }

    // MARK: - Audiobooks

    func fetchAudiobooks(
        languageCode: String = "en",
        sort: AudiobookSort = .popular,
        genreId: Int? = nil,
        authorId: Int? = nil,
        hasEbook: Bool = false,
        level: String? = nil,
        kidsMode: Bool = false,
        page: Int = 1,
        limit: Int = 20
    ) async throws -> PaginatedAudiobooks {
        var items: [URLQueryItem] = [
            URLQueryItem(name: "language_code", value: languageCode),
            URLQueryItem(name: "sort", value: sort.rawValue),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        let effectiveGenre: Int?
        if kidsMode {
            if let genreId, Self.kidsSafeGenreIds.contains(genreId) {
                effectiveGenre = genreId
            } else {
                effectiveGenre = Self.kidsGenreId
            }
        } else {
            effectiveGenre = genreId
        }
        if let effectiveGenre {
            items.append(URLQueryItem(name: "genre_id", value: String(effectiveGenre)))
        }
        if let authorId {
            items.append(URLQueryItem(name: "author_id", value: String(authorId)))
        }
        if hasEbook {
            items.append(URLQueryItem(name: "has_ebook", value: "true"))
        }
        if let level, !level.isEmpty {
            items.append(URLQueryItem(name: "level", value: level))
        }

        let envelope: APIEnvelope<PaginatedAudiobooks> = try await get(path: "/audiobooks", queryItems: items)
        if kidsMode {
            let safe = envelope.data.items.filter { $0.isAdult != true }
            return PaginatedAudiobooks(items: safe, total: envelope.data.total, hasMore: envelope.data.hasMore)
        }
        return envelope.data
    }

    func fetchAudiobookDetail(slug: String, forceRefresh: Bool = false) async throws -> AudiobookDetail {
        if !forceRefresh, let cached = detailCache[slug] {
            return cached
        }
        let encoded = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        let envelope: APIEnvelope<AudiobookDetail> = try await get(path: "/audiobooks/\(encoded)")
        detailCache[slug] = envelope.data
        return envelope.data
    }

    func searchAudiobooks(
        query: String,
        languageCode: String = "en",
        kidsMode: Bool = false,
        limit: Int = 30
    ) async throws -> [AudiobookSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var items = [
            URLQueryItem(name: "q", value: trimmed),
            URLQueryItem(name: "language_code", value: languageCode),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        if kidsMode {
            items.append(URLQueryItem(name: "genre_id", value: String(Self.kidsGenreId)))
        }
        let envelope: APIEnvelope<SearchResultsData> = try await get(path: "/search", queryItems: items)
        if kidsMode {
            return envelope.data.items.filter { $0.isAdult != true }
        }
        return envelope.data.items
    }

    // MARK: - Genres, Authors, Collections, Languages

    func fetchGenres(languageCode: String = "en", kidsMode: Bool = false) async throws -> [GenreItem] {
        let envelope: APIEnvelope<GenresData> = try await get(
            path: "/genres",
            queryItems: [URLQueryItem(name: "language_code", value: languageCode)]
        )
        let all = envelope.data.genres
        if kidsMode {
            return all.filter {
                $0.id == Self.kidsGenreId ||
                $0.parentId == Self.kidsGenreId ||
                $0.slug.contains("children") ||
                $0.slug.contains("fairy")
            }
        }
        return all
    }

    func fetchAuthors(languageCode: String = "en", page: Int = 1, limit: Int = 40) async throws -> PaginatedAuthors {
        let clampedLimit = min(max(limit, 1), 50)
        let envelope: APIEnvelope<PaginatedAuthors> = try await get(
            path: "/authors",
            queryItems: [
                URLQueryItem(name: "language_code", value: languageCode),
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "limit", value: String(clampedLimit)),
            ]
        )
        return envelope.data
    }

    func fetchAuthorDetail(slug: String) async throws -> AuthorProfile {
        let encoded = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        let envelope: APIEnvelope<AuthorProfile> = try await get(path: "/authors/\(encoded)")
        return envelope.data
    }

    func fetchCollections(languageCode: String = "en") async throws -> [CollectionSummary] {
        let envelope: APIEnvelope<[CollectionSummary]> = try await get(
            path: "/collections",
            queryItems: [URLQueryItem(name: "locale", value: languageCode)]
        )
        return envelope.data
    }

    func fetchCollectionDetail(slug: String, page: Int = 1, limit: Int = 40) async throws -> CollectionDetail {
        let encoded = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        let envelope: APIEnvelope<CollectionDetail> = try await get(
            path: "/collections/\(encoded)",
            queryItems: [
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "limit", value: String(limit)),
            ]
        )
        return envelope.data
    }

    func fetchLanguages() async throws -> [LanguageItem] {
        let envelope: APIEnvelope<LanguagesData> = try await get(path: "/languages")
        return envelope.data.items
    }

    // MARK: - Ebook Read-Along

    func fetchEbookManifest(urlString: String) async throws -> EbookManifest {
        if let cached = manifestCache[urlString] {
            return cached
        }
        guard let url = URL(string: urlString) else {
            throw AudioAZAPIError.invalidURL
        }
        let data = try await rawData(from: url)
        do {
            let manifest = try decoder.decode(EbookManifest.self, from: data)
            manifestCache[urlString] = manifest
            return manifest
        } catch {
            throw AudioAZAPIError.decodingError(error)
        }
    }

    func fetchEbookChapterHTML(manifestURLString: String, chapterFile: String) async throws -> String {
        guard let chapterURL = Self.chapterURL(manifestURLString: manifestURLString, chapterFile: chapterFile) else {
            throw AudioAZAPIError.invalidURL
        }
        let data = try await rawData(from: chapterURL)
        return String(data: data, encoding: .utf8) ?? ""
    }

    nonisolated static func chapterURL(manifestURLString: String, chapterFile: String) -> URL? {
        guard let manifestURL = URL(string: manifestURLString) else { return nil }
        return manifestURL.deletingLastPathComponent().appendingPathComponent(chapterFile)
    }

    // MARK: - Networking Core

    private func get<T: Decodable>(path: String, queryItems: [URLQueryItem] = []) async throws -> T {
        guard var components = URLComponents(string: Self.baseURL + path) else {
            throw AudioAZAPIError.invalidURL
        }
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else {
            throw AudioAZAPIError.invalidURL
        }
        let data = try await rawData(from: url)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw AudioAZAPIError.decodingError(error)
        }
    }

    private func rawData(from url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("AudioAZ-iOS/1.0", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw AudioAZAPIError.networkError(error)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw AudioAZAPIError.httpError(http.statusCode)
        }
        return data
    }
}
