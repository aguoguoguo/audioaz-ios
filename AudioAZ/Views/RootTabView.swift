import SwiftUI

enum MainTab: Hashable {
    case home
    case browse
    case library
    case settings
}

struct RootTabView: View {
    @EnvironmentObject private var player: AudioPlayerManager
    @State private var selectedTab: MainTab = .home
    @State private var showNowPlaying = false
    @State private var readerBook: AudiobookDetail?
    @State private var pendingReaderBook: AudiobookDetail?

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(onOpenReader: { readerBook = $0 })
                .tabItem {
                    Label("Listen", systemImage: "headphones")
                }
                .tag(MainTab.home)

            BrowseView(onOpenReader: { readerBook = $0 })
                .tabItem {
                    Label("Browse", systemImage: "magnifyingglass")
                }
                .tag(MainTab.browse)

            LibraryView(onOpenReader: { readerBook = $0 })
                .tabItem {
                    Label("Library", systemImage: "books.vertical")
                }
                .tag(MainTab.library)

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape")
                }
                .tag(MainTab.settings)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if player.currentBook != nil {
                MiniPlayerBar {
                    showNowPlaying = true
                }
                .padding(.bottom, 49)
            }
        }
        .sheet(isPresented: $showNowPlaying, onDismiss: {
            readerBook = pendingReaderBook
            pendingReaderBook = nil
        }) {
            NowPlayingView(onOpenReader: { book in
                pendingReaderBook = book
                showNowPlaying = false
            })
        }
        .fullScreenCover(item: $readerBook) { book in
            EbookReaderView(book: book)
        }
    }
}
