import SwiftUI

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum ReaderTheme: String, CaseIterable, Identifiable {
    case paper = "Paper"
    case sepia = "Sepia"
    case night = "Night"

    var id: String { rawValue }

    var colorScheme: ColorScheme {
        self == .night ? .dark : .light
    }

    var backgroundColor: Color {
        switch self {
        case .paper: return Color(red: 0.973, green: 0.961, blue: 0.933) // #F8F5EE
        case .sepia: return Color(red: 0.949, green: 0.906, blue: 0.824) // #F2E7D2
        case .night: return Color(red: 0.118, green: 0.090, blue: 0.071) // #1E1712
        }
    }

    var textColor: Color {
        switch self {
        case .paper: return Color(red: 0.141, green: 0.114, blue: 0.094)
        case .sepia: return Color(red: 0.239, green: 0.173, blue: 0.118)
        case .night: return Color(red: 0.925, green: 0.894, blue: 0.847)
        }
    }

    var secondaryTextColor: Color {
        textColor.opacity(0.65)
    }
}

enum ReaderFontStyle: String, CaseIterable, Identifiable {
    case serif = "Serif"
    case sans = "Sans"

    var id: String { rawValue }

    var design: Font.Design {
        switch self {
        case .serif: return .serif
        case .sans: return .default
        }
    }
}

@MainActor
final class SettingsStore: ObservableObject {
    @Published var languageCode: String {
        didSet { UserDefaults.standard.set(languageCode, forKey: Keys.languageCode) }
    }
    @Published var kidsMode: Bool {
        didSet { UserDefaults.standard.set(kidsMode, forKey: Keys.kidsMode) }
    }
    @Published var appearanceMode: AppearanceMode {
        didSet { UserDefaults.standard.set(appearanceMode.rawValue, forKey: Keys.appearanceMode) }
    }
    @Published var defaultPlaybackRate: Double {
        didSet { UserDefaults.standard.set(defaultPlaybackRate, forKey: Keys.defaultPlaybackRate) }
    }
    @Published var skipBackwardSeconds: Double {
        didSet { UserDefaults.standard.set(skipBackwardSeconds, forKey: Keys.skipBackwardSeconds) }
    }
    @Published var skipForwardSeconds: Double {
        didSet { UserDefaults.standard.set(skipForwardSeconds, forKey: Keys.skipForwardSeconds) }
    }
    @Published var showSkipHistory: Bool {
        didSet { UserDefaults.standard.set(showSkipHistory, forKey: Keys.showSkipHistory) }
    }
    @Published var readerFontSize: Double {
        didSet { UserDefaults.standard.set(readerFontSize, forKey: Keys.readerFontSize) }
    }
    @Published var readerFontStyle: ReaderFontStyle {
        didSet { UserDefaults.standard.set(readerFontStyle.rawValue, forKey: Keys.readerFontStyle) }
    }
    @Published var readerTheme: ReaderTheme {
        didSet { UserDefaults.standard.set(readerTheme.rawValue, forKey: Keys.readerTheme) }
    }

    private enum Keys {
        static let languageCode = "audioaz.languageCode"
        static let kidsMode = "audioaz.kidsMode"
        static let appearanceMode = "audioaz.appearanceMode"
        static let defaultPlaybackRate = "audioaz.defaultPlaybackRate"
        static let skipBackwardSeconds = "audioaz.skipBackwardSeconds"
        static let skipForwardSeconds = "audioaz.skipForwardSeconds"
        static let showSkipHistory = "audioaz.showSkipHistory"
        static let readerFontSize = "audioaz.readerFontSize"
        static let readerFontStyle = "audioaz.readerFontStyle"
        static let readerTheme = "audioaz.readerTheme"
    }

    init() {
        let d = UserDefaults.standard
        self.languageCode = d.string(forKey: Keys.languageCode) ?? "en"
        self.kidsMode = d.bool(forKey: Keys.kidsMode)
        self.appearanceMode = AppearanceMode(rawValue: d.string(forKey: Keys.appearanceMode) ?? "") ?? .system
        let savedRate = d.double(forKey: Keys.defaultPlaybackRate)
        self.defaultPlaybackRate = savedRate > 0 ? savedRate : 1.0
        let savedBack = d.double(forKey: Keys.skipBackwardSeconds)
        self.skipBackwardSeconds = savedBack > 0 ? savedBack : 15
        let savedFwd = d.double(forKey: Keys.skipForwardSeconds)
        self.skipForwardSeconds = savedFwd > 0 ? savedFwd : 30
        if d.object(forKey: Keys.showSkipHistory) == nil {
            self.showSkipHistory = true
        } else {
            self.showSkipHistory = d.bool(forKey: Keys.showSkipHistory)
        }
        let savedSize = d.double(forKey: Keys.readerFontSize)
        self.readerFontSize = savedSize >= 12 ? savedSize : 18
        self.readerFontStyle = ReaderFontStyle(rawValue: d.string(forKey: Keys.readerFontStyle) ?? "") ?? .serif
        self.readerTheme = ReaderTheme(rawValue: d.string(forKey: Keys.readerTheme) ?? "") ?? .paper
    }
}
