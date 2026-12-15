import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var player: AudioPlayerManager

    @State private var languages: [LanguageItem] = [
        LanguageItem(code: "en", name: "English", nativeName: "English", count: nil),
        LanguageItem(code: "vi", name: "Vietnamese", nativeName: "Tiếng Việt", count: nil),
        LanguageItem(code: "de", name: "German", nativeName: "Deutsch", count: nil),
        LanguageItem(code: "es", name: "Spanish", nativeName: "Español", count: nil),
        LanguageItem(code: "ru", name: "Russian", nativeName: "Русский", count: nil),
        LanguageItem(code: "zh", name: "Chinese", nativeName: "中文", count: nil),
    ]
    @State private var showClearHistoryConfirm = false
    @State private var showClearDownloadsConfirm = false

    private let skipChoices: [Double] = [10, 15, 30, 45, 60]
    private let speedChoices: [Double] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: $settings.kidsMode) {
                        Label("Kids Mode", systemImage: "sparkles")
                    }
                    .listRowBackground(AppTheme.surface)
                } header: {
                    Text("Listening Mode")
                } footer: {
                    Text("Limits browse, search, and recommendations to children's audiobooks and hides mature content.")
                }

                Section("Catalog Language") {
                    Picker("Language", selection: $settings.languageCode) {
                        ForEach(languages) { lang in
                            HStack {
                                Text(lang.displayName)
                                if let count = lang.count {
                                    Text("(\(count.formatted()))")
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tag(lang.code)
                        }
                    }
                    .listRowBackground(AppTheme.surface)
                }

                Section("Appearance") {
                    Picker("Theme", selection: $settings.appearanceMode) {
                        ForEach(AppearanceMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(AppTheme.surface)
                }

                Section {
                    Toggle(isOn: $settings.showSkipHistory) {
                        Label("Time Skip History & Undo", systemImage: "clock.arrow.circlepath")
                    }
                    .listRowBackground(AppTheme.surface)

                    Picker("Default Speed", selection: $settings.defaultPlaybackRate) {
                        ForEach(speedChoices, id: \.self) { rate in
                            Text(String(format: "%.2gx", rate)).tag(rate)
                        }
                    }
                    .listRowBackground(AppTheme.surface)

                    Picker("Skip Backward", selection: $settings.skipBackwardSeconds) {
                        ForEach(skipChoices, id: \.self) { sec in
                            Text("\(Int(sec)) seconds").tag(sec)
                        }
                    }
                    .listRowBackground(AppTheme.surface)

                    Picker("Skip Forward", selection: $settings.skipForwardSeconds) {
                        ForEach(skipChoices, id: \.self) { sec in
                            Text("\(Int(sec)) seconds").tag(sec)
                        }
                    }
                    .listRowBackground(AppTheme.surface)
                } header: {
                    Text("Playback")
                } footer: {
                    Text("Records every scrub, skip, and chapter jump while listening so you can undo an accidental skip in one tap or browse your jump history.")
                }

                Section("Storage & Data") {
                    HStack {
                        Text("Offline Downloads")
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: downloads.totalStorageBytes(), countStyle: .file))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .listRowBackground(AppTheme.surface)

                    Button("Delete All Downloads", role: .destructive) {
                        showClearDownloadsConfirm = true
                    }
                    .disabled(downloads.downloadedBooks.isEmpty)
                    .listRowBackground(AppTheme.surface)

                    Button("Clear Listening History", role: .destructive) {
                        showClearHistoryConfirm = true
                    }
                    .disabled(library.progressBySlug.isEmpty)
                    .listRowBackground(AppTheme.surface)
                }

                Section("About") {
                    LabeledContent("App", value: "AudioAZ (Ad-Free)")
                        .listRowBackground(AppTheme.surface)
                    LabeledContent("Catalog", value: "audioaz.com")
                        .listRowBackground(AppTheme.surface)
                    LabeledContent("Ads & Tracking", value: "None")
                        .listRowBackground(AppTheme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("Settings")
            .safeAreaInset(edge: .bottom) {
                Color.clear.frame(height: player.currentBook != nil ? 76 : 0)
            }
            .confirmationDialog("Delete all offline downloads?", isPresented: $showClearDownloadsConfirm, titleVisibility: .visible) {
                Button("Delete All Downloads", role: .destructive) {
                    downloads.deleteAllDownloads()
                }
            }
            .confirmationDialog("Clear all listening history?", isPresented: $showClearHistoryConfirm, titleVisibility: .visible) {
                Button("Clear History", role: .destructive) {
                    library.clearHistory()
                }
            }
            .task {
                if let fetched = try? await AudioAZAPI.shared.fetchLanguages(), !fetched.isEmpty {
                    languages = fetched
                }
            }
        }
    }
}
