import AVFoundation
import Foundation
import MediaPlayer
import UIKit

@MainActor
final class AudioPlayerManager: ObservableObject {
    @Published private(set) var currentBook: AudiobookDetail?
    @Published private(set) var currentTrackIndex: Int = 0
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var isBuffering: Bool = false
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published var playbackRate: Double = 1.0 {
        didSet {
            if isPlaybackRequested {
                player.rate = Float(playbackRate)
            }
            updateNowPlayingInfo()
        }
    }
    @Published private(set) var sleepTimerOption: SleepTimerOption = .off
    @Published private(set) var sleepTimeRemaining: TimeInterval?
    @Published var errorMessage: String?

    var currentTrack: Track? {
        guard let book = currentBook else { return nil }
        let tracks = book.sortedTracks
        guard tracks.indices.contains(currentTrackIndex) else { return nil }
        return tracks[currentTrackIndex]
    }

    var hasPreviousTrack: Bool {
        currentTrackIndex > 0
    }

    var hasNextTrack: Bool {
        guard let book = currentBook else { return false }
        return currentTrackIndex + 1 < book.sortedTracks.count
    }

    var currentBookJumpHistory: [PositionJumpEvent] {
        guard let slug = currentBook?.slug else { return [] }
        return libraryStore.jumpHistory(for: slug)
    }

    var latestJump: PositionJumpEvent? {
        currentBookJumpHistory.first
    }

    private let player = AVPlayer()
    private let libraryStore: LibraryStore
    private let downloadManager: DownloadManager
    private let importedBooksStore: ImportedBooksStore
    private let settingsStore: SettingsStore

    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var sleepTimer: Timer?
    private var sleepEndDate: Date?
    private var lastPersistTime: Date = .distantPast
    private var didReachEnd = false
    private var cachedArtwork: (url: String, image: MPMediaItemArtwork)?

    private var isFinishedImport: Bool {
        guard let book = currentBook, ImportedBook.isImported(slug: book.slug) else { return false }
        return didReachEnd || (duration > 0 && currentTime >= duration)
    }

    var isPlaybackRequested: Bool {
        guard let item = player.currentItem, item.status != .failed else { return false }
        return player.timeControlStatus != .paused
    }

    init(
        libraryStore: LibraryStore,
        downloadManager: DownloadManager,
        importedBooksStore: ImportedBooksStore,
        settingsStore: SettingsStore
    ) {
        self.libraryStore = libraryStore
        self.downloadManager = downloadManager
        self.importedBooksStore = importedBooksStore
        self.settingsStore = settingsStore
        self.playbackRate = settingsStore.defaultPlaybackRate

        configureAudioSession()
        configureRemoteCommands()
        observePlayer()
        observeAudioSessionNotifications()
    }

    deinit {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
        if let routeChangeObserver {
            NotificationCenter.default.removeObserver(routeChangeObserver)
        }
    }

    // MARK: - Playback Controls

    func play(book: AudiobookDetail, trackIndex: Int? = nil, startTime: Double? = nil) {
        let tracks = book.sortedTracks
        guard !tracks.isEmpty else {
            errorMessage = "This audiobook has no playable tracks."
            return
        }

        let resolvedIndex: Int
        let resolvedStartTime: Double
        if let trackIndex {
            resolvedIndex = min(max(trackIndex, 0), tracks.count - 1)
            resolvedStartTime = startTime ?? 0
        } else if let saved = libraryStore.progress(for: book.slug) {
            resolvedIndex = min(max(saved.trackIndex, 0), tracks.count - 1)
            let restart = ImportedBook.isImported(slug: book.slug)
                && saved.duration > 0 && saved.currentTime >= saved.duration
            resolvedStartTime = startTime ?? (restart ? 0 : saved.currentTime)
        } else {
            resolvedIndex = 0
            resolvedStartTime = startTime ?? 0
        }

        currentBook = book
        currentTrackIndex = resolvedIndex
        loadAndPlayCurrentTrack(seekTo: resolvedStartTime)
    }

    func togglePlayPause() {
        guard currentBook != nil else { return }
        if isPlaybackRequested {
            pause()
        } else {
            resume()
        }
    }

    func pause() {
        player.pause()
        updatePlaybackState()
        persistCurrentProgress(force: true)
        updateNowPlayingInfo()
    }

    func resume() {
        guard currentBook != nil else { return }
        if isFinishedImport {
            loadAndPlayCurrentTrack(seekTo: 0)
            return
        }
        guard let item = player.currentItem, item.status != .failed else {
            loadAndPlayCurrentTrack(seekTo: currentTime)
            return
        }
        activateAudioSession()
        player.playImmediately(atRate: Float(playbackRate))
    }

    func resumeAfterInterruption() {
        guard !isFinishedImport else { return }
        resume()
    }

    func stopIfPlaying(slug: String) {
        guard currentBook?.slug == slug else { return }
        player.pause()
        statusObservation?.invalidate()
        statusObservation = nil
        player.replaceCurrentItem(with: nil)
        currentBook = nil
        currentTrackIndex = 0
        currentTime = 0
        duration = 0
        didReachEnd = false
        isPlaying = false
        isBuffering = false
        errorMessage = nil
        setSleepTimer(.off)
        updateNowPlayingInfo()
    }

    func seek(to seconds: Double, reason: String? = "Scrub", recordJump: Bool = true) {
        let clamped = max(0, min(seconds, duration > 0 ? duration : seconds))
        if recordJump,
           let reason,
           let book = currentBook,
           let track = currentTrack,
           abs(clamped - currentTime) >= 1.5 {
            libraryStore.recordJump(PositionJumpEvent(
                slug: book.slug,
                fromTrackIndex: currentTrackIndex,
                fromTrackTitle: track.title,
                fromTime: currentTime,
                toTrackIndex: currentTrackIndex,
                toTrackTitle: track.title,
                toTime: clamped,
                reason: reason
            ))
        }
        currentTime = clamped
        if clamped < duration {
            didReachEnd = false
        }
        let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                self?.updateNowPlayingInfo()
                self?.persistCurrentProgress(force: true)
            }
        }
    }

    func skipForward() {
        let delta = settingsStore.skipForwardSeconds
        seek(to: currentTime + delta, reason: "Skip +\(Int(delta))s")
    }

    func skipBackward() {
        let delta = settingsStore.skipBackwardSeconds
        seek(to: currentTime - delta, reason: "Skip -\(Int(delta))s")
    }

    func nextTrack() {
        guard hasNextTrack, let book = currentBook else { return }
        let tracks = book.sortedTracks
        let nextIdx = currentTrackIndex + 1
        if let fromTrack = currentTrack, tracks.indices.contains(nextIdx) {
            libraryStore.recordJump(PositionJumpEvent(
                slug: book.slug,
                fromTrackIndex: currentTrackIndex,
                fromTrackTitle: fromTrack.title,
                fromTime: currentTime,
                toTrackIndex: nextIdx,
                toTrackTitle: tracks[nextIdx].title,
                toTime: 0,
                reason: "Next Chapter"
            ))
        }
        persistCurrentProgress(force: true)
        currentTrackIndex = nextIdx
        loadAndPlayCurrentTrack(seekTo: 0)
    }

    func previousTrack() {
        if currentTime > 5 {
            seek(to: 0, reason: "Restart Chapter")
            return
        }
        guard hasPreviousTrack, let book = currentBook else {
            seek(to: 0, reason: "Restart Chapter")
            return
        }
        let tracks = book.sortedTracks
        let prevIdx = currentTrackIndex - 1
        if let fromTrack = currentTrack, tracks.indices.contains(prevIdx) {
            libraryStore.recordJump(PositionJumpEvent(
                slug: book.slug,
                fromTrackIndex: currentTrackIndex,
                fromTrackTitle: fromTrack.title,
                fromTime: currentTime,
                toTrackIndex: prevIdx,
                toTrackTitle: tracks[prevIdx].title,
                toTime: 0,
                reason: "Previous Chapter"
            ))
        }
        persistCurrentProgress(force: true)
        currentTrackIndex = prevIdx
        loadAndPlayCurrentTrack(seekTo: 0)
    }

    func selectTrack(at index: Int) {
        guard let book = currentBook else { return }
        let tracks = book.sortedTracks
        guard tracks.indices.contains(index) else { return }
        if index != currentTrackIndex, let fromTrack = currentTrack {
            libraryStore.recordJump(PositionJumpEvent(
                slug: book.slug,
                fromTrackIndex: currentTrackIndex,
                fromTrackTitle: fromTrack.title,
                fromTime: currentTime,
                toTrackIndex: index,
                toTrackTitle: tracks[index].title,
                toTime: 0,
                reason: "Chapter Select"
            ))
        }
        persistCurrentProgress(force: true)
        currentTrackIndex = index
        loadAndPlayCurrentTrack(seekTo: 0)
    }

    func undoLastJump() {
        guard let event = latestJump else { return }
        libraryStore.removeJump(event)
        restorePosition(trackIndex: event.fromTrackIndex, time: event.fromTime, recordJump: false)
    }

    func restorePosition(trackIndex: Int, time: Double, reason: String = "Jump Back", recordJump: Bool = true) {
        guard let book = currentBook else { return }
        let tracks = book.sortedTracks
        guard tracks.indices.contains(trackIndex) else { return }
        if trackIndex == currentTrackIndex {
            seek(to: time, reason: reason, recordJump: recordJump)
        } else {
            if recordJump, let fromTrack = currentTrack {
                libraryStore.recordJump(PositionJumpEvent(
                    slug: book.slug,
                    fromTrackIndex: currentTrackIndex,
                    fromTrackTitle: fromTrack.title,
                    fromTime: currentTime,
                    toTrackIndex: trackIndex,
                    toTrackTitle: tracks[trackIndex].title,
                    toTime: time,
                    reason: reason
                ))
            }
            persistCurrentProgress(force: true)
            currentTrackIndex = trackIndex
            loadAndPlayCurrentTrack(seekTo: time)
        }
    }

    func clearCurrentBookJumpHistory() {
        guard let slug = currentBook?.slug else { return }
        libraryStore.clearJumpHistory(for: slug)
    }

    // MARK: - Sleep Timer

    func setSleepTimer(_ option: SleepTimerOption) {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepEndDate = nil
        sleepTimeRemaining = nil
        sleepTimerOption = option

        guard let seconds = option.seconds else { return }
        let endDate = Date().addingTimeInterval(seconds)
        sleepEndDate = endDate
        sleepTimeRemaining = seconds

        sleepTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickSleepTimer()
            }
        }
    }

    private func tickSleepTimer() {
        guard let endDate = sleepEndDate else { return }
        let remaining = endDate.timeIntervalSinceNow
        if remaining <= 0 {
            pause()
            setSleepTimer(.off)
        } else {
            sleepTimeRemaining = remaining
        }
    }

    // MARK: - Internal Track Loading

    private func loadAndPlayCurrentTrack(seekTo startTime: Double) {
        guard let book = currentBook, let track = currentTrack else { return }
        didReachEnd = false

        let url: URL?
        if ImportedBook.isImported(slug: book.slug) {
            url = importedBooksStore.localAudioURL(slug: book.slug, trackId: track.id)
        } else {
            url = downloadManager.localAudioURL(slug: book.slug, trackId: track.id) ?? track.streamURL
        }

        guard let playableURL = url else {
            errorMessage = "Missing audio URL for \(track.title)."
            return
        }

        errorMessage = nil
        isPlaying = false
        isBuffering = true
        currentTime = startTime
        duration = track.duration ?? 0

        let item = AVPlayerItem(url: playableURL)
        statusObservation?.invalidate()
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self, self.player.currentItem === item else { return }
                switch item.status {
                case .readyToPlay:
                    let itemDuration = item.duration.seconds
                    if itemDuration.isFinite && itemDuration > 0 {
                        self.duration = itemDuration
                    }
                case .failed:
                    self.errorMessage = item.error?.localizedDescription ?? "Failed to load audio."
                default:
                    break
                }
                self.updatePlaybackState()
                self.updateNowPlayingInfo()
            }
        }

        activateAudioSession()
        player.replaceCurrentItem(with: item)

        if startTime > 0.5 {
            let target = CMTime(seconds: startTime, preferredTimescale: 600)
            player.seek(to: target) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.player.currentItem === item, item.status != .failed else { return }
                    self.player.playImmediately(atRate: Float(self.playbackRate))
                }
            }
        } else {
            player.playImmediately(atRate: Float(playbackRate))
        }

        updateNowPlayingInfo()
        loadArtworkIfNeeded(for: book)
        persistCurrentProgress(force: true)
    }

    // MARK: - Observers & Audio Session

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .spokenAudio)
        } catch {
            // Best-effort configuration
        }
    }

    private func activateAudioSession() {
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    private func observePlayer() {
        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                self.updatePlaybackState()
                self.updateNowPlayingInfo()
            }
        }

        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                let secs = time.seconds
                if !self.didReachEnd && secs.isFinite && secs >= 0 {
                    self.currentTime = secs
                }
                if let itemDur = self.player.currentItem?.duration.seconds, itemDur.isFinite && itemDur > 0 {
                    self.duration = itemDur
                }
                self.persistCurrentProgress(force: false)
                self.updateNowPlayingInfo()
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor in
                guard let self,
                      let endedItem = notification.object as? AVPlayerItem,
                      endedItem == self.player.currentItem else { return }
                self.handleTrackEnded()
            }
        }
    }

    private func updatePlaybackState() {
        let itemStatus = player.currentItem?.status
        let timeControlStatus = player.timeControlStatus
        isPlaying = itemStatus == .readyToPlay && timeControlStatus == .playing
        isBuffering = itemStatus == .unknown
            || (itemStatus == .readyToPlay && timeControlStatus == .waitingToPlayAtSpecifiedRate)
    }

    private func observeAudioSessionNotifications() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor in
                guard let self,
                      let info = notification.userInfo,
                      let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
                switch type {
                case .began:
                    self.pause()
                case .ended:
                    if let optsValue = info[AVAudioSessionInterruptionOptionKey] as? UInt {
                        let opts = AVAudioSession.InterruptionOptions(rawValue: optsValue)
                        if opts.contains(.shouldResume) {
                            self.resumeAfterInterruption()
                        }
                    }
                @unknown default:
                    break
                }
            }
        }

        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor in
                guard let self,
                      let reasonValue = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue),
                      reason == .oldDeviceUnavailable else { return }
                self.pause()
            }
        }
    }

    private func handleTrackEnded() {
        if let book = currentBook, ImportedBook.isImported(slug: book.slug) {
            didReachEnd = true
            if duration > 0 {
                currentTime = duration
            }
        }
        persistCurrentProgress(force: true, markCompleted: true)
        if sleepTimerOption == .endOfChapter {
            setSleepTimer(.off)
            isPlaying = false
            return
        }
        if hasNextTrack {
            currentTrackIndex += 1
            loadAndPlayCurrentTrack(seekTo: 0)
        } else {
            isPlaying = false
            updateNowPlayingInfo()
        }
    }

    private func persistCurrentProgress(force: Bool, markCompleted: Bool = false) {
        guard let book = currentBook, let track = currentTrack else { return }
        let now = Date()
        if !force && now.timeIntervalSince(lastPersistTime) < 5 {
            return
        }
        lastPersistTime = now
        libraryStore.updateProgress(
            book: book,
            trackIndex: currentTrackIndex,
            track: track,
            currentTime: currentTime,
            duration: duration,
            markCompleted: markCompleted
        )
    }

    // MARK: - Lock Screen & Control Center

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }

        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: settingsStore.skipBackwardSeconds)]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skipBackward() }
            return .success
        }

        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: settingsStore.skipForwardSeconds)]
        center.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skipForward() }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.nextTrack() }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previousTrack() }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            Task { @MainActor in self?.seek(to: positionEvent.positionTime) }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        guard let book = currentBook, let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyAlbumTitle: book.title,
            MPMediaItemPropertyArtist: book.displayAuthor,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? playbackRate : 0.0,
        ]
        if let cached = cachedArtwork, cached.url == book.imageURL {
            info[MPMediaItemPropertyArtwork] = cached.image
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func loadArtworkIfNeeded(for book: AudiobookDetail) {
        guard let urlStr = book.imageURL, let url = URL(string: urlStr) else { return }
        if cachedArtwork?.url == urlStr { return }
        Task {
            let image: UIImage?
            if url.isFileURL {
                image = UIImage(contentsOfFile: url.path)
            } else if let (data, _) = try? await URLSession.shared.data(from: url) {
                image = UIImage(data: data)
            } else {
                image = nil
            }
            guard let image else { return }
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            self.cachedArtwork = (urlStr, artwork)
            self.updateNowPlayingInfo()
        }
    }
}
