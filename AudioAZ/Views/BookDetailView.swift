import SwiftUI

struct BookDetailView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var imports: ImportedBooksStore
    @EnvironmentObject private var player: AudioPlayerManager

    let slug: String
    let placeholderTitle: String
    let onOpenReader: (AudiobookDetail) -> Void

    @State private var book: AudiobookDetail?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var descriptionExpanded = false

    var body: some View {
        ScrollView {
            if let book {
                VStack(alignment: .leading, spacing: 22) {
                    headerSection(book)
                    primaryActionsSection(book)
                    metadataBadges(book)
                    descriptionSection(book)
                    if !ImportedBook.isImported(slug: book.slug) {
                        chaptersSection(book)
                    }
                    bookmarksSection(book)
                    if !settings.kidsMode {
                        collectionsSection(book)
                    }
                }
                .padding(.vertical, 16)
                .padding(.bottom, player.currentBook != nil ? 96 : 24)
            } else if isLoading {
                ProgressView("Loading audiobook…")
                    .frame(maxWidth: .infinity)
                    .padding(.top, 100)
            } else {
                ContentUnavailableView {
                    Label("Couldn't Load Book", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(errorMessage ?? "Please check your connection.")
                } actions: {
                    Button("Retry") { Task { await loadBook() } }
                        .foregroundStyle(AppTheme.onAccent)
                        .buttonStyle(.borderedProminent)
                }
                .padding(.top, 60)
            }
        }
        .background(AppTheme.background.ignoresSafeArea())
        .navigationTitle(book?.title ?? placeholderTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: slug) {
            await loadBook()
        }
    }

    // MARK: - Header

    private func headerSection(_ book: AudiobookDetail) -> some View {
        VStack(spacing: 14) {
            CoverImageView(url: book.coverURL, title: book.title, cornerRadius: 16)
                .frame(width: 210, height: 210)
                .shadow(color: .black.opacity(0.18), radius: 16, y: 8)

            VStack(spacing: 6) {
                Text(book.title)
                    .font(.system(.title2, design: .serif, weight: .bold))
                    .foregroundStyle(AppTheme.primaryText)
                    .multilineTextAlignment(.center)

                if let authors = book.authors, !authors.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(authors.prefix(2), id: \.author.id) { wrapper in
                            NavigationLink {
                                AuthorDetailView(
                                    authorSlug: wrapper.author.slug,
                                    authorName: wrapper.author.name,
                                    authorId: wrapper.author.id,
                                    onOpenReader: onOpenReader
                                )
                            } label: {
                                Text(wrapper.author.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(AppTheme.accent)
                            }
                        }
                    }
                } else {
                    Text(book.displayAuthor)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            .padding(.horizontal, 20)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Actions

    private func primaryActionsSection(_ book: AudiobookDetail) -> some View {
        let progress = library.progress(for: book.slug)
        let isCurrentlyPlayingThis = player.currentBook?.slug == book.slug && player.isPlaying
        let isDownloadingBook = downloads.activeBookDownloads.contains(book.slug)
        let isFullyDownloaded = downloads.isBookFullyDownloaded(book)

        return VStack(spacing: 10) {
            Button {
                if player.currentBook?.slug == book.slug {
                    player.togglePlayPause()
                } else {
                    player.play(book: book)
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: isCurrentlyPlayingThis ? "pause.fill" : "play.fill")
                    Text(playButtonLabel(isCurrentlyPlayingThis: isCurrentlyPlayingThis, progress: progress))
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(AppTheme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .foregroundStyle(AppTheme.onAccent)
            }
            .buttonStyle(AppPressStyle())

            HStack(spacing: 10) {
                Button {
                    library.toggleSaved(book.summary)
                } label: {
                    let saved = library.isSaved(slug: book.slug)
                    Label(saved ? "Saved" : "Save", systemImage: saved ? "bookmark.fill" : "bookmark")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppTheme.hairline, lineWidth: 1))
                }
                .foregroundStyle(AppTheme.primaryText)

                if !ImportedBook.isImported(slug: book.slug) {
                    Button {
                        if isDownloadingBook {
                            downloads.cancelBookDownload(slug: book.slug)
                        } else if isFullyDownloaded {
                            downloads.deleteBook(slug: book.slug)
                        } else {
                            downloads.downloadBook(book)
                        }
                    } label: {
                        if isDownloadingBook {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text("Downloading")
                            }
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppTheme.hairline, lineWidth: 1))
                        } else {
                            Label(
                                isFullyDownloaded ? "Downloaded" : "Download",
                                systemImage: isFullyDownloaded ? "checkmark.circle.fill" : "arrow.down.circle"
                            )
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppTheme.hairline, lineWidth: 1))
                        }
                    }
                    .foregroundStyle(isFullyDownloaded ? AppTheme.accent : AppTheme.primaryText)
                }

                if book.ebook != nil {
                    Button {
                        onOpenReader(book)
                    } label: {
                        Label("Read", systemImage: "book.pages")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppTheme.hairline, lineWidth: 1))
                    }
                    .foregroundStyle(AppTheme.accent)
                }
            }
        }
        .padding(.horizontal)
    }

    private func playButtonLabel(isCurrentlyPlayingThis: Bool, progress: ListeningProgress?) -> String {
        if isCurrentlyPlayingThis { return "Pause" }
        if let progress, progress.currentTime > 5 || progress.trackIndex > 0 {
            return "Resume · \(progress.trackTitle)"
        }
        return "Play Audiobook"
    }

    // MARK: - Badges & Description

    private func metadataBadges(_ book: AudiobookDetail) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                badge("\(book.sortedTracks.count) chapters", icon: "list.bullet")
                if let dur = book.computedDuration {
                    badge(TimeFormatter.formatHoursMinutes(dur), icon: "clock")
                }
                if let level = book.level, !level.isEmpty {
                    badge("CEFR \(level)", icon: "graduationcap")
                }
                if book.ebook != nil {
                    badge("Read-Along", icon: "book.pages")
                }
                if let lang = book.languageDisplay {
                    badge(lang, icon: "globe")
                }
                if let genres = book.genres {
                    ForEach(genres, id: \.genre.id) { g in
                        if !settings.kidsMode || AudioAZAPI.kidsSafeGenreIds.contains(g.genre.id) {
                            NavigationLink {
                                GenreBooksView(
                                    genre: GenreItem(id: g.genre.id, slug: g.genre.slug, name: g.genre.name, parentId: nil, count: nil),
                                    onOpenReader: onOpenReader
                                )
                            } label: {
                                badge(g.genre.name, icon: "tag")
                            }
                            .buttonStyle(.plain)
                        } else {
                            badge(g.genre.name, icon: "tag")
                        }
                    }
                }
            }
            .padding(.horizontal)
        }
    }

    private func badge(_ text: String, icon: String) -> some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.medium))
            .foregroundStyle(AppTheme.secondaryText)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(AppTheme.surface, in: Capsule())
            .overlay(Capsule().stroke(AppTheme.hairline, lineWidth: 1))
    }

    @ViewBuilder
    private func descriptionSection(_ book: AudiobookDetail) -> some View {
        if let desc = book.description, !desc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("About this audiobook")
                    .font(.system(.headline, design: .serif, weight: .bold))
                    .foregroundStyle(AppTheme.primaryText)

                Text(desc)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(descriptionExpanded ? nil : 4)

                Button(descriptionExpanded ? "Show less" : "Read more") {
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
                        descriptionExpanded.toggle()
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.accent)
            }
            .padding(.horizontal)
        }
    }

    // MARK: - Chapters

    private func chaptersSection(_ book: AudiobookDetail) -> some View {
        let tracks = book.sortedTracks
        let progress = library.progress(for: book.slug)

        return VStack(alignment: .leading, spacing: 10) {
            SectionHeaderView(title: "Chapters", subtitle: "\(tracks.count) tracks")

            VStack(spacing: 0) {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                    let isCurrent = player.currentBook?.slug == book.slug && player.currentTrackIndex == index
                    let isCompleted = progress?.completedTrackIds.contains(track.id) == true
                    let isDownloaded = downloads.isTrackDownloaded(slug: book.slug, trackId: track.id)
                    let isDownloading = downloads.activeTrackProgress[track.id] != nil

                    HStack(spacing: 12) {
                        Button {
                            player.play(book: book, trackIndex: index, startTime: 0)
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle()
                                        .fill(isCurrent ? AppTheme.accent : AppTheme.surfaceElevated)
                                        .frame(width: 34, height: 34)
                                    Image(systemName: isCurrent && player.isPlaying ? "waveform" : (isCompleted ? "checkmark" : "play.fill"))
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(isCurrent ? AppTheme.onAccent : AppTheme.primaryText)
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                                        .foregroundStyle(isCurrent ? AppTheme.accent : AppTheme.primaryText)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)

                                    HStack(spacing: 8) {
                                        if let dur = track.formattedDuration {
                                            Text(dur)
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(AppTheme.secondaryText)
                                        }
                                        if let reader = track.readers?.first?.name {
                                            Text("Read by \(reader)")
                                                .font(.caption2)
                                                .foregroundStyle(AppTheme.secondaryText)
                                                .lineLimit(1)
                                        }
                                    }
                                }
                                Spacer(minLength: 4)
                            }
                        }
                        .buttonStyle(.plain)

                        Button {
                            if isDownloaded {
                                downloads.deleteTrack(slug: book.slug, trackId: track.id)
                            } else {
                                downloads.downloadTrack(book: book, track: track)
                            }
                        } label: {
                            if isDownloading {
                                ProgressView().controlSize(.small)
                                    .frame(width: 28, height: 28)
                            } else {
                                Image(systemName: isDownloaded ? "checkmark.circle.fill" : "arrow.down.circle")
                                    .font(.body)
                                    .foregroundStyle(isDownloaded ? AppTheme.accent : AppTheme.secondaryText)
                                    .frame(width: 28, height: 28)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                    if index < tracks.count - 1 {
                        Divider().padding(.leading, 60)
                    }
                }
            }
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.hairline, lineWidth: 1))
            .padding(.horizontal)
        }
    }

    // MARK: - Bookmarks & Collections

    @ViewBuilder
    private func bookmarksSection(_ book: AudiobookDetail) -> some View {
        let marks = library.bookmarks(for: book.slug)
        if !marks.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeaderView(title: "Your Bookmarks")
                VStack(spacing: 0) {
                    ForEach(marks) { mark in
                        HStack {
                            Button {
                                player.play(book: book, trackIndex: mark.trackIndex, startTime: mark.timestamp)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(mark.trackTitle) · \(TimeFormatter.format(mark.timestamp))")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(AppTheme.primaryText)
                                    if !mark.note.isEmpty {
                                        Text(mark.note)
                                            .font(.caption)
                                            .foregroundStyle(AppTheme.secondaryText)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            Spacer()
                            Button(role: .destructive) {
                                library.deleteBookmark(mark)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                            }
                        }
                        .padding(12)
                    }
                }
                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.hairline, lineWidth: 1))
                .padding(.horizontal)
            }
        }
    }

    @ViewBuilder
    private func collectionsSection(_ book: AudiobookDetail) -> some View {
        if let cols = book.collections, !cols.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeaderView(title: "Featured In")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(cols) { col in
                            NavigationLink {
                                CollectionDetailView(
                                    collection: CollectionSummary(
                                        slug: col.slug,
                                        title: col.title,
                                        shortTitle: col.shortTitle,
                                        description: nil,
                                        bookCount: nil,
                                        covers: nil
                                    ),
                                    onOpenReader: onOpenReader
                                )
                            } label: {
                                Label(col.displayTitle, systemImage: "rectangle.stack")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(AppTheme.surface, in: Capsule())
                                    .overlay(Capsule().stroke(AppTheme.hairline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
    }

    private func loadBook() async {
        if ImportedBook.isImported(slug: slug) {
            book = imports.detail(for: slug)
            errorMessage = book == nil ? "This imported audiobook is no longer available." : nil
            isLoading = false
            return
        }

        // Offline-first fallback if already downloaded
        if let downloaded = downloads.downloadedBooks[slug] {
            book = downloaded.book
        }
        isLoading = true
        errorMessage = nil
        do {
            book = try await AudioAZAPI.shared.fetchAudiobookDetail(slug: slug)
        } catch {
            if book == nil {
                errorMessage = error.localizedDescription
            }
        }
        isLoading = false
    }
}
