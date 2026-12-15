import SwiftUI
import UIKit

enum AppTheme {
    // Catppuccin Latte / Mocha: https://catppuccin.com/palette
    static let background = adaptive(0xEFF1F5, 0x1E1E2E)      // Base
    static let surface = adaptive(0xE6E9EF, 0x181825)         // Mantle
    static let surfaceElevated = adaptive(0xCCD0DA, 0x313244) // Surface 0
    static let accent = Color("AccentColor")                  // Mauve
    static let onAccent = adaptive(0xFFFFFF, 0x1E1E2E)
    static let primaryText = adaptive(0x4C4F69, 0xCDD6F4)     // Text
    static let secondaryText = adaptive(0x5C5F77, 0xA6ADC8)   // Subtext 1 / 0
    static let hairline = adaptive(0xBCC0CC, 0x45475A)         // Surface 1
    static let kidsAccent = adaptive(0x40A02B, 0xA6E3A1)       // Green
    static let onKidsAccent = Color(uiColor: uiColor(0x181825)) // Mocha Mantle
    static let error = adaptive(0xD20F39, 0xF38BA8)           // Red

    enum Reader {
        static let sepiaWash = Color(uiColor: uiColor(0xDC8A78)) // Latte Rosewater
    }

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { trait in
            uiColor(trait.userInterfaceStyle == .dark ? dark : light)
        })
    }

    private static func uiColor(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1)
    }
}

struct AppPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.66 : 1)
            .animation(reduceMotion || configuration.isPressed ? nil : .easeOut(duration: 0.18),
                       value: configuration.isPressed)
    }
}
