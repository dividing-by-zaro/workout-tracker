import SwiftUI

/// What the views use for colours, type and spacing. Colours, type and corner radii come from
/// the active theme; reading them inside a view body makes that view follow theme changes.
enum DesignSystem {
    private static var theme: any AppTheme { ThemeStore.shared.theme }

    enum Colors {
        private static var palette: ThemePalette { theme.tokens.palette }

        static var background: Color { palette.background }
        static var surface: Color { palette.surface }
        static var surfaceStrong: Color { palette.surfaceStrong }
        static var ink: Color { palette.ink }
        static var ink2: Color { palette.ink2 }
        static var ink3: Color { palette.ink3 }
        static var hairline: Color { palette.hairline }
        static var accent: Color { palette.accent }
        static var onAccent: Color { palette.onAccent }
        static var danger: Color { palette.danger }
        static var onDanger: Color { palette.onDanger }
    }

    enum CornerRadius {
        static var card: CGFloat { theme.metrics.card }
        static var row: CGFloat { theme.metrics.row }
        static var control: CGFloat { theme.metrics.control }
        static var button: CGFloat { theme.metrics.button }
    }

    enum Typography {
        private static var fonts: ThemeFonts { theme.tokens.fonts }

        static func display(_ size: CGFloat) -> Font {
            .custom(fonts.display, fixedSize: size)
        }

        static func sans(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
            .custom(fonts.text(weight), fixedSize: size)
        }

        static func number(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
            sans(size, weight: weight).monospacedDigit()
        }

        static func uiNumber(_ size: CGFloat) -> UIFont {
            UIFont(name: fonts.bold, size: size) ?? .boldSystemFont(ofSize: size)
        }

        static var screenTitle: Font { display(44) }
        static var exerciseTitle: Font { display(38) }
        static var heading: Font { display(24) }
        static var body: Font { sans(16) }
        static var bodyBold: Font { sans(16, weight: .semibold) }
        static var button: Font { sans(16, weight: .bold) }
        static var buttonLarge: Font { sans(21, weight: .bold) }
        static var caption: Font { sans(14, weight: .semibold) }
    }

    enum Spacing {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 16
        static let lg: CGFloat = 24
        static let xl: CGFloat = 32
        static let xxl: CGFloat = 48

        /// Screen edge to cards and rows.
        static let page: CGFloat = 20
        /// Space between cards.
        static let card: CGFloat = 12
        /// Bottom space that keeps content clear of the tab bar.
        static let tabBarClearance: CGFloat = 110
    }

    enum Icon {
        static let add = "plus"
        static let edit = "pencil"
        static let delete = "trash"
    }
}

// MARK: - Shared building blocks

extension View {
    /// The theme's full-screen background, behind this view.
    func screenBackground() -> some View {
        ZStack(alignment: .top) {
            ThemeStore.shared.theme.background()
            self
        }
    }

    /// Puts the view on a card.
    func card(cornerRadius: CGFloat = DesignSystem.CornerRadius.card, fill: Color = DesignSystem.Colors.surface) -> some View {
        background(fill, in: .rect(cornerRadius: cornerRadius, style: .continuous))
            .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
            .contentShape(Rectangle())
    }

    /// Theme colours for a `Form` or `List`. Use `themedRows()` on the content.
    func themedForm() -> some View {
        scrollContentBackground(.hidden)
            .background(DesignSystem.Colors.background.ignoresSafeArea())
            .font(DesignSystem.Typography.body)
            .foregroundStyle(DesignSystem.Colors.ink)
    }

    func themedRows() -> some View {
        listRowBackground(DesignSystem.Colors.surface)
    }
}

/// Large heading of a tab.
struct ScreenTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(DesignSystem.Typography.screenTitle)
            .tracking(-2)
            .foregroundStyle(DesignSystem.Colors.ink)
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, DesignSystem.Spacing.page + 4)
            .padding(.top, DesignSystem.Spacing.md)
            .padding(.bottom, DesignSystem.Spacing.md)
    }
}

/// Full-width button for the main action of a screen.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DesignSystem.Typography.buttonLarge)
            .tracking(-0.6)
            .foregroundStyle(DesignSystem.Colors.onAccent)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(DesignSystem.Colors.accent, in: .rect(cornerRadius: DesignSystem.CornerRadius.button))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.5)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { .init() }
}
