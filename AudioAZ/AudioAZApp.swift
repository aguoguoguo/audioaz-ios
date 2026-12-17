import SwiftUI

@main
struct AudioAZApp: App {
    @StateObject private var settingsStore: SettingsStore
    @StateObject private var libraryStore: LibraryStore
    @StateObject private var downloadManager: DownloadManager
    @StateObject private var importedBooksStore: ImportedBooksStore
    @StateObject private var playerManager: AudioPlayerManager

    init() {
        let settings = SettingsStore()
        let library = LibraryStore()
        let downloads = DownloadManager()
        let imports = ImportedBooksStore()
        let player = AudioPlayerManager(
            libraryStore: library,
            downloadManager: downloads,
            importedBooksStore: imports,
            settingsStore: settings
        )
        _settingsStore = StateObject(wrappedValue: settings)
        _libraryStore = StateObject(wrappedValue: library)
        _downloadManager = StateObject(wrappedValue: downloads)
        _importedBooksStore = StateObject(wrappedValue: imports)
        _playerManager = StateObject(wrappedValue: player)
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(settingsStore)
                .environmentObject(libraryStore)
                .environmentObject(downloadManager)
                .environmentObject(importedBooksStore)
                .environmentObject(playerManager)
                .tint(AppTheme.accent)
                .preferredColorScheme(settingsStore.appearanceMode.colorScheme)
        }
    }
}
