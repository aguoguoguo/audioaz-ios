import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var imports: ImportedBooksStore
    @EnvironmentObject private var player: AudioPlayerManager

    let onOpenReader: (AudiobookDetail) -> Void

    @State private var segment: LibrarySegment = .history
    @State private var showsFileImporter = false
    @State private var isImporting = false
    @State private var importingFileName = ""
    @State private var copyProgress: Double?
    @State private var errorMessage: String?
    @State private var showsError = false

    private static let importTypes: [UTType] = [
        UTType(filenameExtension: "m4b", conformingTo: .audio) ?? .audio,
        .audio
    ]

    enum LibrarySegment: String, CaseIterable, Identifiable {
        case history = "History"
        case saved = "Saved"
        case downloads = "Downloads"
        case bookmarks = "Bookmarks"
        case imports = "Imports"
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

                if isImporting {
                    importProgressView
                }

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
                    case .imports:
                        importsList
                    }
                }
            }
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        ImportLog.shared.record("Library Import tapped")
                        showsFileImporter = true
                    } label: {
                        Label("Import", systemImage: "plus")
                    }
                    .disabled(isImporting)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        ImportLogView()
                    } label: {
                        Label("Import Log", systemImage: "list.bullet.rectangle")
                    }
                }
            }
            .onChange(of: showsFileImporter) { _, presented in
                ImportLog.shared.record("Picker presentation requested=\(presented)")
            }
            .fileImporter(isPresented: $showsFileImporter, allowedContentTypes: Self.importTypes, allowsMultipleSelection: true) { result in
                ImportLog.shared.record("File picker completion entered")
                switch result {
                case .success(let urls):
                    ImportLog.shared.record("File picker returned count=\(urls.count)")
                    guard !urls.isEmpty else {
                        showError("Selecting audiobook: Files returned no selection.")
                        return
                    }
                    isImporting = true
                    Task { await importFiles(urls) }
                case .failure(let error):
                    ImportLog.shared.record("File picker failed: \(ImportLog.describe(error))")
                    showError("Selecting audiobook: \(error.localizedDescription)")
                }
            }
            .alert("Audiobook Imports", isPresented: $showsError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private var importProgressView: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let copyProgress, copyProgress < 1 {
                ProgressView(value: copyProgress) {
                    Text("Copying audiobook…")
                }
            } else {
                ProgressView(copyProgress == nil ? "Preparing audiobook…" : "Finishing import…")
            }
            Text(importingFileName)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private func importFiles(_ urls: [URL]) async {
        defer {
            isImporting = false
            importingFileName = ""
            copyProgress = nil
        }
        var failures: [String] = []
        for url in urls {
            importingFileName = url.lastPathComponent
            copyProgress = nil
            let (updates, continuation) = AsyncStream<Double>.makeStream(bufferingPolicy: .bufferingNewest(1))
            let monitor = Task { @MainActor in
                for await progress in updates {
                    copyProgress = progress
                }
            }
            do {
                try await imports.importFile(at: url) { progress in
                    continuation.yield(progress)
                }
                segment = .imports
            } catch {
                let message: String
                let failure = error as? ImportFailure
                if let cocoa = (failure?.underlying ?? error) as? CocoaError, cocoa.code == .fileWriteOutOfSpace {
                    message = "\(failure?.step ?? "Importing audiobook"): Not enough storage. Free up space on your device and try again."
                } else {
                    message = error.localizedDescription
                }
                failures.append("\(url.lastPathComponent): \(message)")
            }
            continuation.finish()
            await monitor.value
        }
        if !failures.isEmpty {
            showError(failures.joined(separator: "\n"))
        }
    }

    private func showError(_ message: String) {
        errorMessage = message
        showsError = true
    }

    private var importsList: some View {
        Group {
            if imports.books.isEmpty {
                ContentUnavailableView(
                    "No Imported Audiobooks",
                    systemImage: "waveform",
                    description: Text("Tap Import to add an M4B audiobook from Files.")
                )
            } else {
                List {
                    ForEach(imports.books) { book in
                        if let detail = imports.detail(for: book.slug) {
                            NavigationLink {
                                BookDetailView(slug: book.slug, placeholderTitle: book.title, onOpenReader: onOpenReader)
                            } label: {
                                BookRowView(book: detail.summary)
                            }
                            .listRowBackground(AppTheme.surface)
                            .swipeActions {
                                Button(role: .destructive) {
                                    do {
                                        try imports.delete(book)
                                        player.stopIfPlaying(slug: book.slug)
                                        library.removeBookData(slug: book.slug)
                                    } catch {
                                        showError(error.localizedDescription)
                                    }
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
                    ForEach(library.savedBooks, id: \.slug) { book in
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
                                if ImportedBook.isImported(slug: mark.slug) {
                                    detail = imports.detail(for: mark.slug)
                                } else if let local = downloads.downloadedBooks[mark.slug]?.book {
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
