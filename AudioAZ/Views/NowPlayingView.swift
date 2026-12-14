import SwiftUI

struct NowPlayingView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var player: AudioPlayerManager
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var settings: SettingsStore

    let onOpenReader: (AudiobookDetail) -> Void

    @State private var isScrubbing = false
    @State private var scrubValue: Double = 0
    @State private var showChapters = false
    @State private var showSleepTimer = false
    @State private var showAddBookmark = false
    @State private var bookmarkNote = ""

    private let rates: [Double] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    var body: some View {
        NavigationStack {
            if let book = player.currentBook, let track = player.currentTrack {
                VStack(spacing: 22) {
                    Spacer(minLength: 4)

                    CoverImageView(url: book.coverURL, title: book.title, cornerRadius: 20)
                        .frame(maxWidth: 290, maxHeight: 290)
                        .shadow(color: .black.opacity(0.24), radius: 22, y: 12)

                    VStack(spacing: 6) {
                        Text(book.title)
                            .font(.system(.title3, design: .serif, weight: .bold))
                            .foregroundStyle(AppTheme.primaryText)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)

                        Text(track.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppTheme.accent)
                            .lineLimit(1)

                        Text(book.displayAuthor)
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 24)

                    if let err = player.errorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }

                    // Scrubber
                    VStack(spacing: 6) {
                        let maxVal = max(player.duration, 1)
                        Slider(
                            value: Binding(
                                get: { isScrubbing ? scrubValue : min(player.currentTime, maxVal) },
                                set: { newVal in
                                    scrubValue = newVal
                                }
                            ),
                            in: 0...maxVal,
                            onEditingChanged: { editing in
                                isScrubbing = editing
                                if !editing {
                                    player.seek(to: scrubValue)
                                }
                            }
                        )
                        .tint(AppTheme.accent)

                        HStack {
                            Text(TimeFormatter.format(isScrubbing ? scrubValue : player.currentTime))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(AppTheme.secondaryText)
                            Spacer()
                            let remaining = max(0, player.duration - (isScrubbing ? scrubValue : player.currentTime))
                            Text("-\(TimeFormatter.format(remaining))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                    }
                    .padding(.horizontal, 24)

                    // Main Transport Controls
                    HStack(spacing: 28) {
                        Button {
                            player.previousTrack()
                        } label: {
                            Image(systemName: "backward.end.fill")
                                .font(.title2)
                                .foregroundStyle(AppTheme.primaryText)
                        }

                        Button {
                            player.skipBackward()
                        } label: {
                            Image(systemName: skipIcon(forward: false, seconds: settings.skipBackwardSeconds))
                                .font(.title)
                                .foregroundStyle(AppTheme.primaryText)
                        }

                        Button {
                            player.togglePlayPause()
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(AppTheme.accent)
                                    .frame(width: 68, height: 68)
                                if player.isBuffering {
                                    ProgressView()
                                        .tint(.white)
                                } else {
                                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.title.weight(.bold))
                                        .foregroundStyle(.white)
                                        .offset(x: player.isPlaying ? 0 : 2)
                                }
                            }
                        }

                        Button {
                            player.skipForward()
                        } label: {
                            Image(systemName: skipIcon(forward: true, seconds: settings.skipForwardSeconds))
                                .font(.title)
                                .foregroundStyle(AppTheme.primaryText)
                        }

                        Button {
                            player.nextTrack()
                        } label: {
                            Image(systemName: "forward.end.fill")
                                .font(.title2)
                                .foregroundStyle(player.hasNextTrack ? AppTheme.primaryText : AppTheme.secondaryText.opacity(0.4))
                        }
                        .disabled(!player.hasNextTrack)
                    }

                    // Utility Bar
                    HStack(spacing: 0) {
                        Menu {
                            ForEach(rates, id: \.self) { rate in
                                Button {
                                    player.playbackRate = rate
                                } label: {
                                    Label(formatRate(rate), systemImage: abs(player.playbackRate - rate) < 0.01 ? "checkmark" : "")
                                }
                            }
                        } label: {
                            utilityItem(title: formatRate(player.playbackRate), icon: "gauge.with.needle")
                        }

                        Button {
                            showSleepTimer = true
                        } label: {
                            utilityItem(
                                title: sleepTimerLabel,
                                icon: player.sleepTimerOption == .off ? "moon" : "moon.fill",
                                active: player.sleepTimerOption != .off
                            )
                        }

                        Button {
                            showChapters = true
                        } label: {
                            utilityItem(
                                title: "\(player.currentTrackIndex + 1)/\(book.sortedTracks.count)",
                                icon: "list.bullet"
                            )
                        }

                        if book.ebook != nil {
                            Button {
                                onOpenReader(book)
                            } label: {
                                utilityItem(title: "Read", icon: "book.pages", active: true)
                            }
                        }

                        Button {
                            bookmarkNote = ""
                            showAddBookmark = true
                        } label: {
                            utilityItem(title: "Mark", icon: "bookmark")
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                }
                .background(AppTheme.background.ignoresSafeArea())
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.headline)
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            library.toggleSaved(book.summary)
                        } label: {
                            Image(systemName: library.isSaved(slug: book.slug) ? "heart.fill" : "heart")
                                .foregroundStyle(library.isSaved(slug: book.slug) ? AppTheme.accent : AppTheme.primaryText)
                        }
                    }
                }
                .sheet(isPresented: $showChapters) {
                    chaptersSheet(book: book)
                }
                .confirmationDialog("Sleep Timer", isPresented: $showSleepTimer, titleVisibility: .visible) {
                    ForEach(SleepTimerOption.allCases) { option in
                        Button(option.rawValue) {
                            player.setSleepTimer(option)
                        }
                    }
                }
                .alert("Add Bookmark", isPresented: $showAddBookmark) {
                    TextField("Optional note", text: $bookmarkNote)
                    Button("Save") {
                        let mark = Bookmark(
                            slug: book.slug,
                            bookTitle: book.title,
                            bookImageURL: book.imageURL,
                            trackIndex: player.currentTrackIndex,
                            trackId: track.id,
                            trackTitle: track.title,
                            timestamp: player.currentTime,
                            note: bookmarkNote.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                        library.addBookmark(mark)
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("\(track.title) at \(TimeFormatter.format(player.currentTime))")
                }
            } else {
                ContentUnavailableView("Nothing Playing", systemImage: "headphones")
            }
        }
    }

    private func utilityItem(title: String, icon: String, active: Bool = false) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.body.weight(.medium))
            Text(title)
                .font(.caption2.monospacedDigit())
                .lineLimit(1)
        }
        .foregroundStyle(active ? AppTheme.accent : AppTheme.secondaryText)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private var sleepTimerLabel: String {
        if let remaining = player.sleepTimeRemaining {
            return TimeFormatter.format(remaining)
        }
        if player.sleepTimerOption == .endOfChapter {
            return "Ch. end"
        }
        return "Sleep"
    }

    private func formatRate(_ rate: Double) -> String {
        if rate == floor(rate) {
            return String(format: "%.1fx", rate)
        }
        return String(format: "%.2gx", rate)
    }

    private func skipIcon(forward: Bool, seconds: Double) -> String {
        let s = Int(seconds)
        let prefix = forward ? "goforward" : "gobackward"
        if [5, 10, 15, 30, 45, 60].contains(s) {
            return "\(prefix).\(s)"
        }
        return "\(prefix).15"
    }

    private func chaptersSheet(book: AudiobookDetail) -> some View {
        NavigationStack {
            List {
                ForEach(Array(book.sortedTracks.enumerated()), id: \.element.id) { idx, track in
                    Button {
                        player.selectTrack(at: idx)
                        showChapters = false
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .font(.subheadline.weight(idx == player.currentTrackIndex ? .semibold : .regular))
                                    .foregroundStyle(idx == player.currentTrackIndex ? AppTheme.accent : AppTheme.primaryText)
                                if let dur = track.formattedDuration {
                                    Text(dur)
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(AppTheme.secondaryText)
                                }
                            }
                            Spacer()
                            if idx == player.currentTrackIndex {
                                Image(systemName: "waveform")
                                    .foregroundStyle(AppTheme.accent)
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
                    Button("Done") { showChapters = false }
                }
            }
        }
    }
}
