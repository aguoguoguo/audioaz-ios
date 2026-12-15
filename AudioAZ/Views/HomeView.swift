import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: AudioPlayerManager

    let onOpenReader: (AudiobookDetail) -> Void

    @State private var popularBooks: [AudiobookSummary] = []
    @State private var readAlongBooks: [AudiobookSummary] = []
    @State private var newestBooks: [AudiobookSummary] = []
    @State private var collections: [CollectionSummary] = []
    @State private var topGenres: [GenreItem] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    private let cefrLevels = ["A2", "B1", "B2", "C1"]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 26) {
                    if settings.kidsMode {
                        kidsBanner
                    }

                    if !library.continueListening.isEmpty {
                        continueListeningSection
                    }

                    if !collections.isEmpty && !settings.kidsMode {
                        collectionsSection
                    }

                    if !popularBooks.isEmpty {
                        carouselSection(
                            title: settings.kidsMode ? "Popular for Kids" : "Popular Audiobooks",
                            subtitle: "Most listened right now",
                            books: popularBooks
                        )
                    }

                    if !readAlongBooks.isEmpty {
                        carouselSection(
                            title: "Listen & Read Along",
                            subtitle: "Synced audio and ebook text",
                            books: readAlongBooks
                        )
                    }

                    if settings.languageCode == "en" && !settings.kidsMode {
                        cefrLevelsSection
                    }

                    if !newestBooks.isEmpty {
                        carouselSection(
                            title: "New Releases",
                            subtitle: "Freshly added to AudioAZ",
                            books: newestBooks
                        )
                    }

                    if !topGenres.isEmpty {
                        genresGridSection
                    }

                    if isLoading && popularBooks.isEmpty {
                        ProgressView("Loading AudioAZ catalog…")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 60)
                    } else if let errorMessage, popularBooks.isEmpty {
                        ContentUnavailableView {
                            Label("Couldn't Load Catalog", systemImage: "wifi.exclamationmark")
                        } description: {
                            Text(errorMessage)
                        } actions: {
                            Button("Try Again") {
                                Task { await loadHome() }
                            }
                            .foregroundStyle(AppTheme.onAccent)
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(.top, 40)
                    }
                }
                .padding(.vertical, 12)
                .padding(.bottom, player.currentBook != nil ? 90 : 20)
            }
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("AudioAZ")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        settings.kidsMode.toggle()
                    } label: {
                        Label(
                            settings.kidsMode ? "Kids On" : "Kids",
                            systemImage: settings.kidsMode ? "sparkles" : "face.smiling"
                        )
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(settings.kidsMode ? AppTheme.onKidsAccent : AppTheme.primaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            settings.kidsMode ? AppTheme.kidsAccent : AppTheme.surfaceElevated,
                            in: Capsule()
                        )
                    }
                }
            }
            .refreshable {
                await loadHome()
            }
            .task(id: "\(settings.languageCode)-\(settings.kidsMode)") {
                await loadHome()
            }
        }
    }

    // MARK: - Sections

    private var kidsBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.title3)
                .foregroundStyle(AppTheme.onKidsAccent)
                .padding(8)
                .background(AppTheme.kidsAccent, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text("Kids Mode Active")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Text("Showing children's stories and family-friendly audiobooks.")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            }
            Spacer()
        }
        .padding(14)
        .background(AppTheme.kidsAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal)
    }

    private var continueListeningSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeaderView(title: "Continue Listening")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(library.continueListening.prefix(10)) { item in
                        NavigationLink {
                            BookDetailView(slug: item.slug, placeholderTitle: item.title, onOpenReader: onOpenReader)
                        } label: {
                            ContinueCardView(progress: item)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private var collectionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeaderView(title: "Curated Collections", subtitle: "Hand-picked listening lists")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(collections) { col in
                        NavigationLink {
                            CollectionDetailView(collection: col, onOpenReader: onOpenReader)
                        } label: {
                            CollectionCardView(collection: col)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private func carouselSection(title: String, subtitle: String, books: [AudiobookSummary]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeaderView(title: title, subtitle: subtitle)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(books) { book in
                        NavigationLink {
                            BookDetailView(slug: book.slug, placeholderTitle: book.title, onOpenReader: onOpenReader)
                        } label: {
                            BookCardView(book: book)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private var cefrLevelsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeaderView(title: "Learn English by Level", subtitle: "Graded audiobooks with read-along text")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(cefrLevels, id: \.self) { level in
                        NavigationLink {
                            FilteredBooksListView(
                                title: "Level \(level) Audiobooks",
                                level: level,
                                hasEbook: true,
                                onOpenReader: onOpenReader
                            )
                        } label: {
                            VStack(spacing: 4) {
                                Text(level)
                                    .font(.system(.headline, design: .serif, weight: .bold))
                                    .foregroundStyle(AppTheme.accent)
                                Text(levelLabel(level))
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.secondaryText)
                            }
                            .frame(width: 92, height: 64)
                            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(AppTheme.hairline, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private var genresGridSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeaderView(title: "Explore Genres")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(topGenres.prefix(10)) { genre in
                    NavigationLink {
                        GenreBooksView(genre: genre, onOpenReader: onOpenReader)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(genre.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .lineLimit(1)
                                if let count = genre.count {
                                    Text("\(count.formatted()) books")
                                        .font(.caption2)
                                        .foregroundStyle(AppTheme.secondaryText)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                        .padding(12)
                        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(AppTheme.hairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
        }
    }

    private func levelLabel(_ level: String) -> String {
        switch level {
        case "A1": return "Beginner"
        case "A2": return "Elementary"
        case "B1": return "Intermediate"
        case "B2": return "Upper Int."
        case "C1": return "Advanced"
        default: return level
        }
    }

    // MARK: - Loading

    private func loadHome() async {
        isLoading = true
        errorMessage = nil
        let lang = settings.languageCode
        let kids = settings.kidsMode

        async let popReq = AudioAZAPI.shared.fetchAudiobooks(languageCode: lang, sort: .popular, kidsMode: kids, limit: 16)
        async let ebookReq = AudioAZAPI.shared.fetchAudiobooks(languageCode: lang, sort: .popular, hasEbook: true, kidsMode: kids, limit: 16)
        async let newReq = AudioAZAPI.shared.fetchAudiobooks(languageCode: lang, sort: .latest, kidsMode: kids, limit: 16)
        async let colReq = AudioAZAPI.shared.fetchCollections(languageCode: lang)
        async let genreReq = AudioAZAPI.shared.fetchGenres(languageCode: lang, kidsMode: kids)

        do {
            let pop = try await popReq
            popularBooks = pop.items
        } catch {
            errorMessage = error.localizedDescription
        }
        readAlongBooks = (try? await ebookReq)?.items ?? []
        newestBooks = (try? await newReq)?.items ?? []
        collections = (try? await colReq) ?? []
        let allGenres = (try? await genreReq) ?? []
        topGenres = allGenres.filter { $0.parentId == nil || kids }
        isLoading = false
    }
}

private struct ContinueCardView: View {
    let progress: ListeningProgress

    var body: some View {
        HStack(spacing: 12) {
            CoverImageView(
                url: progress.imageURL.flatMap(URL.init(string:)),
                title: progress.title,
                cornerRadius: 10
            )
            .frame(width: 68, height: 68)

            VStack(alignment: .leading, spacing: 5) {
                Text(progress.title)
                    .font(.system(.subheadline, design: .serif, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)

                Text(progress.trackTitle)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)

                ProgressView(value: progress.overallFraction)
                    .tint(AppTheme.accent)

                HStack {
                    Text("\(Int(progress.overallFraction * 100))% complete")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.secondaryText)
                    Spacer()
                    Text(TimeFormatter.format(progress.currentTime))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(AppTheme.accent)
                }
            }
            .frame(width: 170, alignment: .leading)
        }
        .padding(10)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(AppTheme.hairline, lineWidth: 1)
        )
    }
}

private struct CollectionCardView: View {
    let collection: CollectionSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let covers = Array((collection.covers ?? []).prefix(4))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 3), GridItem(.flexible(), spacing: 3)], spacing: 3) {
                ForEach(0..<4, id: \.self) { idx in
                    let url = idx < covers.count ? URL(string: covers[idx]) : nil
                    CoverImageView(url: url, title: collection.displayTitle, cornerRadius: 5)
                }
            }
            .frame(width: 152, height: 152)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            Text(collection.displayTitle)
                .font(.system(.subheadline, design: .serif, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(2)

            if let count = collection.bookCount {
                Text("\(count) audiobooks")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            }
        }
        .frame(width: 152, alignment: .leading)
    }
}
