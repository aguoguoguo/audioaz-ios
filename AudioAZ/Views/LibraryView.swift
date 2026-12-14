import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var player: AudioPlayerManager

    let onOpenReader: (AudiobookDetail) -> Void

    @State private var segment: LibrarySegment = .history

    enum LibrarySegment: String, CaseIterable, Identifiable {
        case history = "History"
        case saved = "Saved"
        case downloads = "Downloads"
        case bookmarks = "Bookmarks"
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Section", selection: $segment) {
                    ForEach(LibrarySegment.allCases) { seg in
                        Text(seg.rawValue).tag(seg)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                Group {
                    switch segment {
                    case .history:
                        historyList
                    case .saved:
                        savedList
                    case .downloads:
                        downloadsList
                    case .bookmarks:
                        bookmarksList
                    }
                }
            }
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("Library")
        }
    }

    // MARK: - History

    private var historyList: some View {
        Group {
            if library.continueListening.isEmpty {
                ContentUnavailableView(
                    "No Listening History",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("Books you start listening to will appear here so you can pick up right where you left off.")
                )
            } else {
                List {
                    ForEach(library.continueListening) { item in
                        NavigationLink {
                            BookDetailView(slug: item.slug, placeholderTitle: item.title, onOpenReader: onOpenReader)
                        } label: {
                            HStack(spacing: 12) {
                                CoverImageView(
                                    url: item.imageURL.flatMap(URL.init(string:)),
                                    title: item.title,
                                    cornerRadius: 8
                                )
                                .frame(width: 56, height: 56)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title)
                                        .font(.system(.subheadline, design: .serif, weight: .semibold))
                                        .foregroundStyle(AppTheme.primaryText)
                                        .lineLimit(1)
                                    Text("\(item.trackTitle) · \(TimeFormatter.format(item.currentTime))")
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.secondaryText)
                                        .lineLimit(1)
                                    ProgressView(value: item.overallFraction)
                                        .tint(AppTheme.accent)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .listRowBackground(AppTheme.surface)
                        .swipeActions {
                            Button(role: .destructive) {
                                library.removeProgress(slug: item.slug)
                            } label: {
                                Label("Remove", systemImage: "trash")
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .safeAreaInset(edge: .bottom) {
                    Color.clear.frame(height: player.currentBook != nil ? 76 : 0)
                }
            }
        }
    }

    // MARK: - Saved

    private var savedList: some View {
        Group {
            if library.savedBooks.isEmpty {
                ContentUnavailableView(
                    "No Saved Books",
                    systemImage: "bookmark",
                    description: Text("Save audiobooks you want to listen to later.")
                )
            } else {
                List {
                    ForEach(library.savedBooks) { book in
                        NavigationLink {
                            BookDetailView(slug: book.slug, placeholderTitle: book.title, onOpenReader: onOpenReader)
                        } label: {
                            BookRowView(book: book)
                        }
                        .listRowBackground(AppTheme.surface)
                        .swipeActions {
                            Button(role: .destructive) {
                                library.toggleSaved(book)
                            } label: {
                                Label("Unsave", systemImage: "bookmark.slash")
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .safeAreaInset(edge: .bottom) {
                    Color.clear.frame(height: player.currentBook != nil ? 76 : 0)
                }
            }
        }
    }

    // MARK: - Downloads

    private var downloadsList: some View {
        Group {
            if downloads.sortedDownloadedBooks.isEmpty {
                ContentUnavailableView(
                    "No Offline Downloads",
                    systemImage: "arrow.down.circle",
                    description: Text("Download unlimited audiobooks and read-along ebooks for offline listening.")
                )
            } else {
                List {
                    Section {
                        HStack {
                            Text("Offline Storage Used")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.secondaryText)
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: downloads.totalStorageBytes(), countStyle: .file))
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(AppTheme.primaryText)
                        }
                        .listRowBackground(AppTheme.surface)
                    }

                    Section("Downloaded Books") {
                        ForEach(downloads.sortedDownloadedBooks) { record in
                            NavigationLink {
                                BookDetailView(slug: record.slug, placeholderTitle: record.book.title, onOpenReader: onOpenReader)
                            } label: {
                                HStack(spacing: 12) {
                                    CoverImageView(url: record.book.coverURL, title: record.book.title, cornerRadius: 8)
                                        .frame(width: 56, height: 56)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(record.book.title)
                                            .font(.system(.subheadline, design: .serif, weight: .semibold))
                                            .foregroundStyle(AppTheme.primaryText)
                                            .lineLimit(1)
                                        Text("\(record.downloadedTrackIds.count)/\(record.book.tracks.count) chapters" + (record.ebookDownloaded ? " · Ebook" : ""))
                                            .font(.caption)
                                            .foregroundStyle(AppTheme.secondaryText)
                                        Text(ByteCountFormatter.string(fromByteCount: downloads.storageBytes(for: record.slug), countStyle: .file))
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(AppTheme.accent)
                                    }
                                }
                            }
                            .listRowBackground(AppTheme.surface)
                            .swipeActions {
                                Button(role: .destructive) {
                                    downloads.deleteBook(slug: record.slug)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .safeAreaInset(edge: .bottom) {
                    Color.clear.frame(height: player.currentBook != nil ? 76 : 0)
                }
            }
        }
    }

    // MARK: - Bookmarks

    private var bookmarksList: some View {
        Group {
            if library.allBookmarks.isEmpty {
                ContentUnavailableView(
                    "No Bookmarks Yet",
                    systemImage: "bookmark.circle",
                    description: Text("Tap Mark in the player to save a timestamped quote or moment.")
                )
            } else {
                List {
                    ForEach(library.allBookmarks) { mark in
                        Button {
                            Task {
                                let detail: AudiobookDetail?
                                if let local = downloads.downloadedBooks[mark.slug]?.book {
                                    detail = local
                                } else {
                                    detail = try? await AudioAZAPI.shared.fetchAudiobookDetail(slug: mark.slug)
                                }
                                if let detail {
                                    player.play(book: detail, trackIndex: mark.trackIndex, startTime: mark.timestamp)
                                }
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(mark.bookTitle)
                                    .font(.system(.subheadline, design: .serif, weight: .semibold))
                                    .foregroundStyle(AppTheme.primaryText)
                                Text("\(mark.trackTitle) · \(TimeFormatter.format(mark.timestamp))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(AppTheme.accent)
                                if !mark.note.isEmpty {
                                    Text(mark.note)
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.secondaryText)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .listRowBackground(AppTheme.surface)
                        .swipeActions {
                            Button(role: .destructive) {
                                library.deleteBookmark(mark)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .safeAreaInset(edge: .bottom) {
                    Color.clear.frame(height: player.currentBook != nil ? 76 : 0)
                }
            }
        }
    }
}
