import SwiftUI
import UIKit

/// The colours and fonts of a theme. Compiled into the app and the widget extension, so the
/// Live Activity always matches the app.
struct ThemeTokens {
    let palette: ThemePalette
    let fonts: ThemeFonts
}

/// Every text colour must reach 4.5:1 on every surface it can sit on.
struct ThemePalette {
    /// Screen background.
    let background: Color
    /// Cards, rows and fields.
    let surface: Color
    /// A surface that needs attention, such as the current set.
    let surfaceStrong: Color
    /// Primary, secondary and de-emphasised text.
    let ink: Color
    let ink2: Color
    let ink3: Color
    let hairline: Color
    /// Primary buttons, finished sets and chart marks, and the text on top of them.
    let accent: Color
    let onAccent: Color
    let danger: Color
    let onDanger: Color
}

/// PostScript names of bundled fonts. Add new files to `Kiln/Resources/Fonts` and to
/// `UIAppFonts` of both targets in `project.yml`.
struct ThemeFonts {
    let medium: String
    let semibold: String
    let bold: String
    /// Large headings, with tight line spacing.
    let display: String
    /// Expressive digits, used for countdowns.
    let numeral: String

    func text(_ weight: Font.Weight) -> String {
        switch weight {
        case .bold, .heavy, .black: return bold
        case .semibold: return semibold
        default: return medium
        }
    }
}

enum ThemeID: String, CaseIterable {
    case melt

    var tokens: ThemeTokens {
        switch self {
        case .melt: return .melt
        }
    }

    // MARK: Selection, shared with the widget through the App Group

    private static let key = "theme"
    private static let suite = UserDefaults(suiteName: "group.app.izaro.kiln")

    static var stored: ThemeID {
        get { suite?.string(forKey: key).flatMap(ThemeID.init) ?? .melt }
        set { suite?.set(newValue.rawValue, forKey: key) }
    }
}

extension ThemeTokens {
    /// Charcoal and one warm bone colour.
    static let melt = ThemeTokens(
        palette: ThemePalette(
            background: Color(hex: 0x2B292A),
            surface: Color(hex: 0x3D3A3B),
            surfaceStrong: Color(hex: 0x5A5455),
            ink: Color(hex: 0xE4DCD9),
            ink2: Color(hex: 0xD6CDCA),
            ink3: Color(hex: 0xB8AFAC),
            hairline: Color(hex: 0x4A4647),
            accent: Color(hex: 0xD9D0CD),
            onAccent: Color(hex: 0x2B292A),
            danger: Color(hex: 0xF0A091),
            onDanger: Color(hex: 0x2B292A)
        ),
        fonts: ThemeFonts(
            medium: "InterTight-Medium",
            semibold: "InterTight-SemiBold",
            bold: "InterTight-Bold",
            display: "InterTightDisplay-Bold",
            numeral: "Caprasimo-Regular"
        )
    )
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
