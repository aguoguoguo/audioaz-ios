import SwiftUI

struct EbookReaderView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var player: AudioPlayerManager
    @EnvironmentObject private var downloads: DownloadManager

    let book: AudiobookDetail

    @State private var manifest: EbookManifest?
    @State private var currentChapterIndex: Int = 0
    @State private var blocks: [EbookBlock] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showTOC = false
    @State private var showTypography = false
    @State private var chapterRequestID: UUID?
    @ScaledMetric(relativeTo: .body) private var fontScale: CGFloat = 1

    private var theme: ReaderTheme { settings.readerTheme }
    private var readerFontSize: CGFloat { settings.readerFontSize * fontScale }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                AppTheme.background
                    .overlay {
                        if theme == .sepia {
                            AppTheme.Reader.sepiaWash.opacity(0.12)
                        }
                    }
                    .ignoresSafeArea()

                if isLoading && blocks.isEmpty {
                    ProgressView("Loading read-along text…")
                        .tint(AppTheme.accent)
                        .foregroundStyle(AppTheme.primaryText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage, blocks.isEmpty {
                    ContentUnavailableView {
                        Label("Couldn't Load Ebook", systemImage: "book.closed")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        Button("Retry") { Task { await loadManifest() } }
                            .foregroundStyle(AppTheme.onAccent)
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 16) {
                                Color.clear.frame(height: 1).id("top")

                                if let chapter = currentChapter {
                                    Text(chapter.title)
                                        .font(.system(size: readerFontSize + 6, weight: .bold, design: settings.readerFontStyle.design))
                                        .foregroundStyle(AppTheme.primaryText)
                                        .padding(.bottom, 6)
                                }

                                ForEach(blocks) { block in
                                    blockView(block)
                                }

                                chapterNavigationButtons
                                    .padding(.top, 24)
                            }
                            .padding(.horizontal, 22)
                            .padding(.top, 16)
                            .padding(.bottom, 110)
                        }
                        .onChange(of: currentChapterIndex) { _, _ in
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                                proxy.scrollTo("top", anchor: .top)
                            }
                        }
                    }
                }

                // Docked compact audio bar for reading along
                readerAudioBar
            }
            .navigationTitle(currentChapter?.title ?? book.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showTypography = true
                    } label: {
                        Image(systemName: "textformat.size")
                    }
                    Button {
                        showTOC = true
                    } label: {
                        Image(systemName: "list.bullet")
                    }
                }
            }
            .sheet(isPresented: $showTOC) {
                tocSheet
            }
            .sheet(isPresented: $showTypography) {
                typographySheet
                    .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(300), .large])
            }
            .task {
                await loadManifest()
            }
            .onChange(of: player.currentTrackIndex) { _, _ in
                syncChapterToPlayingTrack()
            }
        }
        .preferredColorScheme(theme.colorScheme ?? settings.appearanceMode.colorScheme)
    }

    private var currentChapter: EbookChapter? {
        guard let manifest, manifest.chapters.indices.contains(currentChapterIndex) else { return nil }
        return manifest.chapters[currentChapterIndex]
    }

    @ViewBuilder
    private func blockView(_ block: EbookBlock) -> some View {
        switch block.kind {
        case let .heading(level):
            Text(block.text)
                .font(.system(
                    size: readerFontSize + (level <= 2 ? 5 : 2),
                    weight: .bold,
                    design: settings.readerFontStyle.design
                ))
                .foregroundStyle(AppTheme.primaryText)
                .padding(.top, 8)
        case .paragraph:
            Text(block.text)
                .font(.system(size: readerFontSize, design: settings.readerFontStyle.design))
                .foregroundStyle(AppTheme.primaryText)
                .lineSpacing(readerFontSize * 0.38)
        case .quote:
            Text(block.text)
                .font(.system(size: readerFontSize - 1, design: settings.readerFontStyle.design))
                .italic()
                .foregroundStyle(AppTheme.secondaryText)
                .lineSpacing(readerFontSize * 0.32)
                .padding(.leading, 14)
                .overlay(alignment: .leading) {
                    Rectangle().fill(AppTheme.accent.opacity(0.6)).frame(width: 3)
                }
        case .divider:
            Divider()
                .overlay(AppTheme.hairline)
                .padding(.vertical, 8)
        }
    }

    private var chapterNavigationButtons: some View {
        HStack {
            if currentChapterIndex > 0 {
                Button {
                    Task { await selectChapter(index: currentChapterIndex - 1) }
                } label: {
                    Label("Previous", systemImage: "chevron.left")
                        .font(.subheadline.weight(.medium))
                }
            }
            Spacer()
            if let total = manifest?.chapters.count, currentChapterIndex + 1 < total {
                Button {
                    Task { await selectChapter(index: currentChapterIndex + 1) }
                } label: {
                    Label("Next Chapter", systemImage: "chevron.right")
                        .font(.subheadline.weight(.medium))
                }
            }
        }
        .foregroundStyle(AppTheme.accent)
    }

    private var readerAudioBar: some View {
        let isThisBookPlaying = player.currentBook?.slug == book.slug
        let isPlaybackRequested = isThisBookPlaying && player.isPlaybackRequested

        return HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(isThisBookPlaying ? (player.currentTrack?.title ?? book.title) : book.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                if isThisBookPlaying {
                    Text("\(TimeFormatter.format(player.currentTime)) / \(TimeFormatter.format(player.duration))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(AppTheme.secondaryText)
                } else {
                    Text("Tap play to listen along")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)

            if isThisBookPlaying {
                Button {
                    player.skipBackward()
                } label: {
                    Image(systemName: "gobackward.15")
                        .font(.body)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Skip backward")
            }

            Button {
                if isThisBookPlaying {
                    player.togglePlayPause()
                } else {
                    let trackIdx = matchingTrackIndex(for: currentChapter) ?? 0
                    player.play(book: book, trackIndex: trackIdx)
                }
            } label: {
                Image(systemName: isPlaybackRequested ? "pause.circle.fill" : "play.circle.fill")
                    .font(.title)
                    .foregroundStyle(AppTheme.accent)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(isPlaybackRequested ? "Pause" : "Play")

            if isThisBookPlaying {
                Button {
                    player.skipForward()
                } label: {
                    Image(systemName: "goforward.30")
                        .font(.body)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Skip forward")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .foregroundStyle(AppTheme.primaryText)
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.hairline, lineWidth: 1))
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    // MARK: - Sheets

    private var tocSheet: some View {
        NavigationStack {
            List {
                ForEach(Array((manifest?.chapters ?? []).enumerated()), id: \.element.id) { idx, ch in
                    Button {
                        showTOC = false
                        Task { await selectChapter(index: idx) }
                    } label: {
                        HStack {
                            Text(ch.title)
                                .font(.subheadline.weight(idx == currentChapterIndex ? .semibold : .regular))
                                .foregroundStyle(idx == currentChapterIndex ? AppTheme.accent : AppTheme.primaryText)
                            Spacer()
                            if let words = ch.words {
                                Text("\(words) w")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(AppTheme.secondaryText)
                            }
                        }
                    }
                    .listRowBackground(AppTheme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("Chapters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showTOC = false }
                }
            }
        }
    }

    private var typographySheet: some View {
        NavigationStack {
            Form {
                Section("Theme") {
                    Picker("Theme", selection: $settings.readerTheme) {
                        ForEach(ReaderTheme.allCases) { t in
                            Text(t.rawValue).tag(t)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(AppTheme.surface)
                }
                Section("Font") {
                    Picker("Font", selection: $settings.readerFontStyle) {
                        ForEach(ReaderFontStyle.allCases) { style in
                            Text(style.rawValue).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(AppTheme.surface)

                    HStack {
                        Text("A").font(.caption)
                        Slider(value: $settings.readerFontSize, in: 14...28, step: 1)
                        Text("A").font(.title3)
                    }
                    .listRowBackground(AppTheme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("Reader Display")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showTypography = false }
                }
            }
        }
    }

    // MARK: - Loading & Audio Sync

    private func loadManifest() async {
        guard let meta = book.ebook else {
            errorMessage = "No read-along ebook is available for this title."
            isLoading = false
            return
        }
        isLoading = true
        errorMessage = nil

        do {
            let loaded: EbookManifest
            if let local = downloads.localEbookManifest(slug: book.slug) {
                loaded = local
            } else {
                loaded = try await AudioAZAPI.shared.fetchEbookManifest(urlString: meta.manifestURL)
            }
            manifest = loaded
            let initialIdx = syncedChapterIndex(in: loaded) ?? 0
            await selectChapter(index: initialIdx)
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    private func selectChapter(index: Int) async {
        guard let manifest, manifest.chapters.indices.contains(index), let meta = book.ebook else { return }
        let requestID = UUID()
        chapterRequestID = requestID
        currentChapterIndex = index
        let chapter = manifest.chapters[index]
        isLoading = true
        errorMessage = nil
        do {
            let html: String
            if let local = downloads.localEbookChapterHTML(slug: book.slug, chapterFile: chapter.file) {
                html = local
            } else {
                html = try await AudioAZAPI.shared.fetchEbookChapterHTML(
                    manifestURLString: meta.manifestURL,
                    chapterFile: chapter.file
                )
            }
            guard !Task.isCancelled, chapterRequestID == requestID else { return }
            let parsed = await Task.detached { EbookHTMLParser.parse(html) }.value
            guard !Task.isCancelled, chapterRequestID == requestID else { return }
            blocks = parsed
        } catch {
            guard !Task.isCancelled, chapterRequestID == requestID else { return }
            blocks = []
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func syncChapterToPlayingTrack() {
        guard player.currentBook?.slug == book.slug, let manifest else { return }
        if let targetIdx = syncedChapterIndex(in: manifest), targetIdx != currentChapterIndex {
            Task { await selectChapter(index: targetIdx) }
        }
    }

    private func syncedChapterIndex(in manifest: EbookManifest) -> Int? {
        guard player.currentBook?.slug == book.slug, let track = player.currentTrack else { return nil }
        if let mappedChapterN = manifest.tracks?.first(where: { $0.order == track.order })?.chapters.first,
           let idx = manifest.chapters.firstIndex(where: { $0.n == mappedChapterN }) {
            return idx
        }
        return manifest.chapters.firstIndex { $0.trackOrder == track.order }
    }

    private func matchingTrackIndex(for chapter: EbookChapter?) -> Int? {
        guard let chapter else { return nil }
        if let order = chapter.trackOrder,
           let idx = book.sortedTracks.firstIndex(where: { $0.order == order }) {
            return idx
        }
        if let mappedOrder = manifest?.tracks?.first(where: { $0.chapters.contains(chapter.n) })?.order {
            return book.sortedTracks.firstIndex { $0.order == mappedOrder }
        }
        return nil
    }
}
