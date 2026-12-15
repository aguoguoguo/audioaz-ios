import SwiftUI

struct BrowseView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var player: AudioPlayerManager

    let onOpenReader: (AudiobookDetail) -> Void

    @State private var searchText = ""
    @State private var searchResults: [AudiobookSummary] = []
    @State private var completedSearch: String?
    @State private var searchFailed = false

    private var searchQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var searchID: String {
        "\(settings.languageCode)-\(settings.kidsMode)-\(searchQuery)"
    }

    @State private var sort: AudiobookSort = .popular
    @State private var readAlongOnly = false
    @State private var selectedLevel: String? = nil

    @State private var catalogBooks: [AudiobookSummary] = []
    @State private var currentPage = 1
    @State private var hasMore = true
    @State private var isLoadingCatalog = false

    @State private var genres: [GenreItem] = []
    @State private var authors: [AuthorProfile] = []
    @State private var browseScope: BrowseScope = .books

    enum BrowseScope: String, CaseIterable, Identifiable {
        case books = "Books"
        case genres = "Genres"
        case authors = "Authors"
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            Group {
                if !searchQuery.isEmpty {
                    searchResultsList
                } else {
                    VStack(spacing: 0) {
                        Picker("Browse", selection: $browseScope) {
                            ForEach(BrowseScope.allCases) { scope in
                                Text(scope.rawValue).tag(scope)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal)
                        .padding(.vertical, 8)

                        switch browseScope {
                        case .books:
                            booksBrowser
                        case .genres:
                            genresList
                        case .authors:
                            authorsList
                        }
                    }
                }
            }
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("Browse")
            .searchable(text: $searchText, prompt: "Search titles, authors, topics")
            .task(id: searchID) {
                await performDebouncedSearch()
            }
            .task(id: "\(settings.languageCode)-\(settings.kidsMode)-\(sort.rawValue)-\(readAlongOnly)-\(selectedLevel ?? "")") {
                await loadCatalog(reset: true)
            }
            .task(id: "meta-\(settings.languageCode)-\(settings.kidsMode)") {
                async let g = AudioAZAPI.shared.fetchGenres(languageCode: settings.languageCode, kidsMode: settings.kidsMode)
                async let a = AudioAZAPI.shared.fetchAuthors(languageCode: settings.languageCode, page: 1, limit: 50)
                genres = (try? await g) ?? []
                authors = (try? await a)?.items ?? []
            }
        }
    }

    // MARK: - Search Results

    private var searchResultsList: some View {
        List {
            if completedSearch != searchID {
                HStack {
                    Spacer()
                    ProgressView("Searching AudioAZ…")
                    Spacer()
                }
                .listRowBackground(Color.clear)
            } else if searchFailed {
                ContentUnavailableView("Couldn't Search AudioAZ", systemImage: "wifi.exclamationmark")
                    .listRowBackground(Color.clear)
            } else if searchResults.isEmpty {
                ContentUnavailableView.search(text: searchQuery)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(searchResults) { book in
                    NavigationLink {
                        BookDetailView(slug: book.slug, placeholderTitle: book.title, onOpenReader: onOpenReader)
                    } label: {
                        BookRowView(book: book)
                    }
                    .listRowBackground(AppTheme.surface)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: player.currentBook != nil ? 76 : 0)
        }
    }

    // MARK: - Books Browser

    private var booksBrowser: some View {
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Menu {
                            ForEach(AudiobookSort.allCases) { option in
                                Button {
                                    sort = option
                                } label: {
                                    Label(option.label, systemImage: sort == option ? "checkmark" : "")
                                }
                            }
                        } label: {
                            filterChip(title: "Sort: \(sort.label)", active: true, icon: "arrow.up.arrow.down")
                        }

                        Button {
                            readAlongOnly.toggle()
                        } label: {
                            filterChip(title: "Read-Along", active: readAlongOnly, icon: "book.pages")
                        }

                        Menu {
                            Button("Any Level") { selectedLevel = nil }
                            ForEach(["A2", "B1", "B2", "C1"], id: \.self) { lvl in
                                Button(lvl) { selectedLevel = lvl }
                            }
                        } label: {
                            filterChip(
                                title: selectedLevel.map { "Level \($0)" } ?? "CEFR Level",
                                active: selectedLevel != nil,
                                icon: "graduationcap"
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                .listRowBackground(Color.clear)
            }

            Section {
                ForEach(catalogBooks) { book in
                    NavigationLink {
                        BookDetailView(slug: book.slug, placeholderTitle: book.title, onOpenReader: onOpenReader)
                    } label: {
                        BookRowView(book: book)
                    }
                    .listRowBackground(AppTheme.surface)
                    .onAppear {
                        if book.id == catalogBooks.last?.id, hasMore, !isLoadingCatalog {
                            Task { await loadCatalog(reset: false) }
                        }
                    }
                }

                if isLoadingCatalog {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: player.currentBook != nil ? 76 : 0)
        }
    }

    private func filterChip(title: String, active: Bool, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(active ? AppTheme.onAccent : AppTheme.primaryText)
            .background(active ? AppTheme.accent : AppTheme.surface, in: Capsule())
            .overlay(
                Capsule().stroke(active ? Color.clear : AppTheme.hairline, lineWidth: 1)
            )
    }

    // MARK: - Genres & Authors

    private var genresList: some View {
        List(genres) { genre in
            NavigationLink {
                GenreBooksView(genre: genre, onOpenReader: onOpenReader)
            } label: {
                HStack {
                    Text(genre.name)
                        .font(.body)
                        .foregroundStyle(AppTheme.primaryText)
                    Spacer()
                    if let count = genre.count {
                        Text("\(count.formatted())")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                }
            }
            .listRowBackground(AppTheme.surface)
        }
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: player.currentBook != nil ? 76 : 0)
        }
    }

    private var authorsList: some View {
        List(authors) { author in
            NavigationLink {
                AuthorDetailView(authorSlug: author.slug, authorName: author.name, authorId: author.id, onOpenReader: onOpenReader)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(author.name)
                        .font(.system(.body, design: .serif, weight: .medium))
                        .foregroundStyle(AppTheme.primaryText)
                    if let life = author.lifespanText {
                        Text(life)
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                }
            }
            .listRowBackground(AppTheme.surface)
        }
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: player.currentBook != nil ? 76 : 0)
        }
    }

    // MARK: - Data Fetching

    private func performDebouncedSearch() async {
        let query = searchQuery
        let id = searchID
        completedSearch = nil
        guard !query.isEmpty else { return }
        do {
            try await Task.sleep(for: .milliseconds(250))
            let results = try await AudioAZAPI.shared.searchAudiobooks(
                query: query,
                languageCode: settings.languageCode,
                kidsMode: settings.kidsMode
            )
            guard !Task.isCancelled, id == searchID else { return }
            searchResults = results
            searchFailed = false
        } catch {
            guard !Task.isCancelled, id == searchID else { return }
            searchFailed = true
        }
        completedSearch = id
    }

    private func loadCatalog(reset: Bool) async {
        if reset {
            currentPage = 1
            hasMore = true
            catalogBooks = []
        }
        guard hasMore else { return }
        isLoadingCatalog = true
        do {
            let pageData = try await AudioAZAPI.shared.fetchAudiobooks(
                languageCode: settings.languageCode,
                sort: sort,
                hasEbook: readAlongOnly,
                level: selectedLevel,
                kidsMode: settings.kidsMode,
                page: currentPage,
                limit: 24
            )
            if reset {
                catalogBooks = pageData.items
            } else {
                let existingIds = Set(catalogBooks.map(\.id))
                catalogBooks.append(contentsOf: pageData.items.filter { !existingIds.contains($0.id) })
            }
            hasMore = pageData.hasMore ?? (pageData.items.count >= 24)
            currentPage += 1
        } catch {
            hasMore = false
        }
        isLoadingCatalog = false
    }
}

// MARK: - Drill-down List Views

struct GenreBooksView: View {
    let genre: GenreItem
    let onOpenReader: (AudiobookDetail) -> Void

    var body: some View {
        FilteredBooksListView(
            title: genre.name,
            genreId: genre.id,
            onOpenReader: onOpenReader
        )
    }
}

struct FilteredBooksListView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var player: AudioPlayerManager

    let title: String
    var genreId: Int? = nil
    var authorId: Int? = nil
    var level: String? = nil
    var hasEbook: Bool = false
    let onOpenReader: (AudiobookDetail) -> Void

    @State private var books: [AudiobookSummary] = []
    @State private var page = 1
    @State private var hasMore = true
    @State private var isLoading = false

    var body: some View {
        List {
            ForEach(books) { book in
                NavigationLink {
                    BookDetailView(slug: book.slug, placeholderTitle: book.title, onOpenReader: onOpenReader)
                } label: {
                    BookRowView(book: book)
                }
                .listRowBackground(AppTheme.surface)
                .onAppear {
                    if book.id == books.last?.id, hasMore, !isLoading {
                        Task { await loadMore() }
                    }
                }
            }
            if isLoading {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppTheme.background.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: player.currentBook != nil ? 76 : 0)
        }
        .task {
            if books.isEmpty {
                await loadMore()
            }
        }
    }

    private func loadMore() async {
        guard hasMore, !isLoading else { return }
        isLoading = true
        do {
            let res = try await AudioAZAPI.shared.fetchAudiobooks(
                languageCode: settings.languageCode,
                sort: .popular,
                genreId: genreId,
                authorId: authorId,
                hasEbook: hasEbook,
                level: level,
                kidsMode: settings.kidsMode,
                page: page,
                limit: 24
            )
            let existing = Set(books.map(\.id))
            books.append(contentsOf: res.items.filter { !existing.contains($0.id) })
            hasMore = res.hasMore ?? (res.items.count >= 24)
            page += 1
        } catch {
            hasMore = false
        }
        isLoading = false
    }
}

struct AuthorDetailView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var player: AudioPlayerManager

    let authorSlug: String
    let authorName: String
    let authorId: Int
    let onOpenReader: (AudiobookDetail) -> Void

    @State private var profile: AuthorProfile?
    @State private var books: [AudiobookSummary] = []
    @State private var page = 1
    @State private var hasMore = false
    @State private var isLoading = true
    @State private var isLoadingMore = false

    var body: some View {
        List {
            if let profile {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(profile.name)
                            .font(.system(.title2, design: .serif, weight: .bold))
                            .foregroundStyle(AppTheme.primaryText)
                        if let life = profile.lifespanText {
                            Text(life)
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                        if let bio = profile.bio, !bio.isEmpty {
                            Text(bio)
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.secondaryText)
                                .padding(.top, 4)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(AppTheme.surface)
            }

            Section("Audiobooks") {
                if isLoading && books.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(books) { book in
                        NavigationLink {
                            BookDetailView(slug: book.slug, placeholderTitle: book.title, onOpenReader: onOpenReader)
                        } label: {
                            BookRowView(book: book)
                        }
                        .listRowBackground(AppTheme.surface)
                        .onAppear {
                            if book.id == books.last?.id, hasMore, !isLoadingMore {
                                Task { await loadBooks(reset: false) }
                            }
                        }
                    }

                    if isLoadingMore {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .listRowBackground(Color.clear)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppTheme.background.ignoresSafeArea())
        .navigationTitle(authorName)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: player.currentBook != nil ? 76 : 0)
        }
        .task(id: "\(settings.languageCode)-\(settings.kidsMode)") {
            isLoading = true
            async let p = AudioAZAPI.shared.fetchAuthorDetail(slug: authorSlug)
            profile = try? await p
            await loadBooks(reset: true)
            isLoading = false
        }
    }

    private func loadBooks(reset: Bool) async {
        if reset {
            page = 1
        } else {
            isLoadingMore = true
        }
        defer { isLoadingMore = false }
        if let result = try? await AudioAZAPI.shared.fetchAudiobooks(
            languageCode: settings.languageCode,
            sort: .popular,
            authorId: authorId,
            kidsMode: settings.kidsMode,
            page: page,
            limit: 40
        ) {
            if reset {
                books = result.items
            } else {
                let existing = Set(books.map(\.id))
                books.append(contentsOf: result.items.filter { !existing.contains($0.id) })
            }
            hasMore = result.hasMore ?? (result.items.count >= 40)
            page += 1
        } else if reset {
            books = []
            hasMore = false
        }
    }
}

struct CollectionDetailView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var player: AudioPlayerManager

    let collection: CollectionSummary
    let onOpenReader: (AudiobookDetail) -> Void

    @State private var detail: CollectionDetail?
    @State private var items: [AudiobookSummary] = []
    @State private var page = 1
    @State private var hasMore = false
    @State private var isLoading = true
    @State private var isLoadingMore = false

    var body: some View {
        Group {
            if settings.kidsMode {
                ContentUnavailableView(
                    "Hidden in Kids Mode",
                    systemImage: "figure.and.child.holdinghands",
                    description: Text("Curated collections are hidden while Kids Mode is turned on.")
                )
            } else {
                List {
                    if let desc = detail?.description ?? collection.description, !desc.isEmpty {
                        Section {
                            Text(desc)
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                        .listRowBackground(AppTheme.surface)
                    }

                    Section("Books in Collection") {
                        if isLoading && items.isEmpty {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .listRowBackground(Color.clear)
                        } else {
                            ForEach(items) { book in
                                NavigationLink {
                                    BookDetailView(slug: book.slug, placeholderTitle: book.title, onOpenReader: onOpenReader)
                                } label: {
                                    BookRowView(book: book)
                                }
                                .listRowBackground(AppTheme.surface)
                                .onAppear {
                                    if book.id == items.last?.id, hasMore, !isLoadingMore {
                                        Task { await loadCollection(reset: false) }
                                    }
                                }
                            }

                            if isLoadingMore {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                                    .listRowBackground(Color.clear)
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
        .background(AppTheme.background.ignoresSafeArea())
        .navigationTitle(collection.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: player.currentBook != nil ? 76 : 0)
        }
        .task(id: settings.kidsMode) {
            guard !settings.kidsMode else { return }
            isLoading = true
            await loadCollection(reset: true)
            isLoading = false
        }
    }

    private func loadCollection(reset: Bool) async {
        if reset {
            page = 1
        } else {
            isLoadingMore = true
        }
        defer { isLoadingMore = false }
        if let result = try? await AudioAZAPI.shared.fetchCollectionDetail(slug: collection.slug, page: page, limit: 40) {
            detail = result
            if reset {
                items = result.items
            } else {
                let existing = Set(items.map(\.id))
                items.append(contentsOf: result.items.filter { !existing.contains($0.id) })
            }
            let expectedTotal = result.total ?? result.bookCount ?? items.count
            hasMore = items.count < expectedTotal && !result.items.isEmpty
            page += 1
        } else if reset {
            items = []
            hasMore = false
        }
    }
}
