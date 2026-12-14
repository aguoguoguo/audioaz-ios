import SwiftUI
import UIKit

enum AppTheme {
    static let background = Color(
        uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.118, green: 0.090, blue: 0.071, alpha: 1) // #1E1712
                : UIColor(red: 0.973, green: 0.961, blue: 0.933, alpha: 1) // #F8F5EE
        }
    )

    static let surface = Color(
        uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.165, green: 0.129, blue: 0.106, alpha: 1) // #2A211B
                : UIColor(red: 1.000, green: 0.996, blue: 0.988, alpha: 1) // #FFFEFC
        }
    )

    static let surfaceElevated = Color(
        uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.212, green: 0.169, blue: 0.137, alpha: 1)
                : UIColor(red: 0.945, green: 0.925, blue: 0.886, alpha: 1)
        }
    )

    static let accent = Color(
        uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.878, green: 0.522, blue: 0.333, alpha: 1) // #E08555
                : UIColor(red: 0.769, green: 0.388, blue: 0.243, alpha: 1) // #C4633E
        }
    )

    static let primaryText = Color(
        uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.961, green: 0.937, blue: 0.902, alpha: 1)
                : UIColor(red: 0.122, green: 0.098, blue: 0.082, alpha: 1)
        }
    )

    static let secondaryText = Color(
        uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.745, green: 0.686, blue: 0.627, alpha: 1)
                : UIColor(red: 0.427, green: 0.373, blue: 0.329, alpha: 1)
        }
    )

    static let hairline = Color(
        uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(white: 1.0, alpha: 0.09)
                : UIColor(red: 0.18, green: 0.13, blue: 0.09, alpha: 0.09)
        }
    )

    static let kidsAccent = Color(red: 0.220, green: 0.588, blue: 0.459)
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
