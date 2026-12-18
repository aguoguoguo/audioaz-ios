import SwiftUI

struct NowPlayingView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var player: AudioPlayerManager
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var settings: SettingsStore

    let onOpenReader: (AudiobookDetail) -> Void

    @State private var isScrubbing = false
    @State private var scrubValue: Double = 0
    @State private var showChapters = false
    @State private var showSleepTimer = false
    @State private var showAddBookmark = false
    @State private var showJumpHistory = false
    @State private var bookmarkNote = ""
    @State private var pendingBookmarkTrackIndex = 0
    @State private var pendingBookmarkTrackId = 0
    @State private var pendingBookmarkTrackTitle = ""
    @State private var pendingBookmarkTimestamp: Double = 0

    private let rates: [Double] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    var body: some View {
        NavigationStack {
            if let book = player.currentBook, let track = player.currentTrack {
                ScrollView {
                  VStack(spacing: 20) {
                    CoverImageView(url: book.coverURL, title: book.title, cornerRadius: 20)
                        .frame(maxWidth: 290, maxHeight: 290)
                        .shadow(color: .black.opacity(0.24), radius: 22, y: 12)

                    VStack(spacing: 6) {
                        Text(book.title)
                            .font(.system(.title3, design: .serif, weight: .bold))
                            .foregroundStyle(AppTheme.primaryText)
                            .multilineTextAlignment(.center)
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)

                        Text(track.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppTheme.accent)
                            .multilineTextAlignment(.center)
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)

                        Text(book.displayAuthor)
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 24)

                    if let err = player.errorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(AppTheme.error)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }

                    let bookJumps = library.jumpHistory(for: book.slug)
                    if settings.showSkipHistory, let lastJump = bookJumps.first {
                        undoJumpPill(lastJump)
                            .padding(.horizontal, 24)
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
                    HStack(spacing: 0) {
                        Button {
                            player.previousTrack()
                        } label: {
                            Image(systemName: "backward.end.fill")
                                .font(.title2)
                                .foregroundStyle(AppTheme.primaryText)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Previous Chapter")

                        Button {
                            player.skipBackward()
                        } label: {
                            Image(systemName: skipIcon(forward: false, seconds: settings.skipBackwardSeconds))
                                .font(.title)
                                .foregroundStyle(AppTheme.primaryText)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Back \(Int(settings.skipBackwardSeconds)) seconds")

                        Button {
                            player.togglePlayPause()
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(AppTheme.accent)
                                    .frame(width: 68, height: 68)
                                if player.isBuffering {
                                    ProgressView()
                                        .tint(AppTheme.onAccent)
                                } else {
                                    Image(systemName: player.isPlaybackRequested ? "pause.fill" : "play.fill")
                                        .font(.title.weight(.bold))
                                        .foregroundStyle(AppTheme.onAccent)
                                        .offset(x: player.isPlaybackRequested ? 0 : 2)
                                }
                            }
                        }
                        .accessibilityLabel(player.isPlaybackRequested ? "Pause" : "Play")

                        Button {
                            player.skipForward()
                        } label: {
                            Image(systemName: skipIcon(forward: true, seconds: settings.skipForwardSeconds))
                                .font(.title)
                                .foregroundStyle(AppTheme.primaryText)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Forward \(Int(settings.skipForwardSeconds)) seconds")

                        Button {
                            player.nextTrack()
                        } label: {
                            Image(systemName: "forward.end.fill")
                                .font(.title2)
                                .foregroundStyle(player.hasNextTrack ? AppTheme.primaryText : AppTheme.secondaryText.opacity(0.4))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Next Chapter")
                        .disabled(!player.hasNextTrack)
                    }
                    .padding(.horizontal, 16)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .buttonStyle(AppPressStyle())

                    // Utility Bar
                    let utilityColumns = typeSize.isAccessibilitySize ? 2 : 4 + (book.ebook == nil ? 0 : 1) + (settings.showSkipHistory ? 1 : 0)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: utilityColumns), spacing: 8) {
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

                        if settings.showSkipHistory {
                            Button {
                                showJumpHistory = true
                            } label: {
                                let count = bookJumps.count
                                utilityItem(
                                    title: count > 0 ? "Skips (\(count))" : "Skips",
                                    icon: "clock.arrow.circlepath",
                                    active: count > 0
                                )
                            }
                        }

                        Button {
                            bookmarkNote = ""
                            pendingBookmarkTrackIndex = player.currentTrackIndex
                            pendingBookmarkTrackId = track.id
                            pendingBookmarkTrackTitle = track.title
                            pendingBookmarkTimestamp = player.currentTime
                            showAddBookmark = true
                        } label: {
                            utilityItem(title: "Mark", icon: "bookmark")
                        }
                    }
                    .buttonStyle(AppPressStyle())
                    .padding(.horizontal, 16)
                  }
                  .frame(maxWidth: 540)
                  .padding(.vertical, 16)
                  .frame(maxWidth: .infinity)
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
                        .accessibilityLabel("Close Now Playing")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            library.toggleSaved(book.summary)
                        } label: {
                            Image(systemName: library.isSaved(slug: book.slug) ? "heart.fill" : "heart")
                                .foregroundStyle(library.isSaved(slug: book.slug) ? AppTheme.accent : AppTheme.primaryText)
                        }
                        .accessibilityLabel(library.isSaved(slug: book.slug) ? "Remove from Library" : "Save to Library")
                    }
                }
                .sheet(isPresented: $showChapters) {
                    chaptersSheet(book: book)
                }
                .sheet(isPresented: $showJumpHistory) {
                    jumpHistorySheet(book: book)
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
                            trackIndex: pendingBookmarkTrackIndex,
                            trackId: pendingBookmarkTrackId,
                            trackTitle: pendingBookmarkTrackTitle,
                            timestamp: pendingBookmarkTimestamp,
                            note: bookmarkNote.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                        library.addBookmark(mark)
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("\(pendingBookmarkTrackTitle) at \(TimeFormatter.format(pendingBookmarkTimestamp))")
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
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(active ? AppTheme.accent : AppTheme.secondaryText)
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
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

    private func undoJumpPill(_ jump: PositionJumpEvent) -> some View {
        HStack(spacing: 8) {
            Button {
                player.undoLastJump()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.uturn.backward.circle.fill")
                        .foregroundStyle(AppTheme.accent)
                    let target = jump.isSameTrack
                        ? TimeFormatter.format(jump.fromTime)
                        : "\(jump.fromTrackTitle) · \(TimeFormatter.format(jump.fromTime))"
                    Text("Undo \(jump.reason) · back to \(target)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            Button {
                showJumpHistory = true
            } label: {
                Text("All")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(AppTheme.accent.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(AppTheme.surface, in: Capsule())
        .overlay(Capsule().stroke(AppTheme.hairline, lineWidth: 1))
    }

    private func jumpHistorySheet(book: AudiobookDetail) -> some View {
        let jumps = library.jumpHistory(for: book.slug)
        return NavigationStack {
            Group {
                if jumps.isEmpty {
                    ContentUnavailableView(
                        "No Time Skips Yet",
                        systemImage: "clock.arrow.circlepath",
                        description: Text("Whenever you scrub, skip, or change chapters, your previous position will be saved here so you can jump back in one tap.")
                    )
                } else {
                    List {
                        Section {
                            ForEach(jumps) { jump in
                                Button {
                                    player.restorePosition(
                                        trackIndex: jump.fromTrackIndex,
                                        time: jump.fromTime,
                                        reason: "Jump Back"
                                    )
                                    showJumpHistory = false
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack {
                                            Text(jump.reason)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(AppTheme.primaryText)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 2)
                                                .background(AppTheme.accent.opacity(0.14), in: Capsule())
                                            Spacer()
                                            Text(jump.timestamp, style: .relative)
                                                .font(.caption2)
                                                .foregroundStyle(AppTheme.secondaryText)
                                        }

                                        HStack(spacing: 6) {
                                            Text(TimeFormatter.format(jump.fromTime))
                                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                                .foregroundStyle(AppTheme.primaryText)
                                            Image(systemName: "arrow.right")
                                                .font(.caption2)
                                                .foregroundStyle(AppTheme.secondaryText)
                                            Text(TimeFormatter.format(jump.toTime))
                                                .font(.subheadline.monospacedDigit())
                                                .foregroundStyle(AppTheme.secondaryText)
                                            Spacer()
                                            Text("Jump back")
                                                .font(.caption.weight(.medium))
                                                .foregroundStyle(AppTheme.accent)
                                        }

                                        if jump.isSameTrack {
                                            Text(jump.fromTrackTitle)
                                                .font(.caption)
                                                .foregroundStyle(AppTheme.secondaryText)
                                                .lineLimit(1)
                                        } else {
                                            Text("\(jump.fromTrackTitle) → \(jump.toTrackTitle)")
                                                .font(.caption)
                                                .foregroundStyle(AppTheme.secondaryText)
                                                .lineLimit(1)
                                        }
                                    }
                                    .padding(.vertical, 4)
                                }
                                .listRowBackground(AppTheme.surface)
                            }
                        } header: {
                            Text("Tap any skip to jump back to where you were")
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("Time Skip History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !jumps.isEmpty {
                        Button("Clear", role: .destructive) {
                            player.clearCurrentBookJumpHistory()
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showJumpHistory = false }
                }
            }
        }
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
