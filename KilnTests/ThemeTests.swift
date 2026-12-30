import SwiftUI
import XCTest
@testable import Kiln

/// Checks that hold for every theme, so a new one is covered as soon as it has a `ThemeID`.
final class ThemeTests: XCTestCase {
    func testEveryFontIsBundled() {
        for id in ThemeID.allCases {
            let fonts = id.tokens.fonts
            for name in [fonts.medium, fonts.semibold, fonts.bold, fonts.display, fonts.numeral] {
                XCTAssertNotNil(UIFont(name: name, size: 16), "\(id): \(name)")
            }
        }
        XCTAssertNotNil(UIFont(name: "YoungSerif-Regular", size: 16))
    }

    func testTextIsReadableOnEverySurface() {
        for id in ThemeID.allCases {
            let palette = id.tokens.palette
            for surface in [palette.background, palette.surface] {
                for text in [palette.ink, palette.ink2, palette.ink3, palette.accent, palette.danger] {
                    assertReadable(text, on: surface, "\(id)")
                }
            }
            assertReadable(palette.ink, on: palette.surfaceStrong, "\(id) strong surface")
            assertReadable(palette.ink2, on: palette.surfaceStrong, "\(id) strong surface")
            assertReadable(palette.onAccent, on: palette.accent, "\(id) accent")
            assertReadable(palette.onDanger, on: palette.danger, "\(id) danger")
            for state in [SetRowState.done, .current, .upcoming] {
                let row = id.theme.setRowColors(state)
                assertReadable(row.ink, on: row.fill, "\(id) \(state) row")
                assertReadable(row.ink2, on: row.fill, "\(id) \(state) row")
            }
        }
    }

    func testLongNamesSplitIntoBalancedLines() {
        XCTAssertEqual(GooTextLayout.lines(for: "Legs"), ["Legs"])
        XCTAssertEqual(GooTextLayout.lines(for: "Leg day"), ["Leg", "day"])
        XCTAssertEqual(GooTextLayout.lines(for: "New Legs/full Body A"), ["New", "Legs/full", "Body A"])
        XCTAssertEqual(GooTextLayout.lines(for: ""), [""])
    }

    /// WCAG AA for normal text.
    private func assertReadable(_ text: Color, on surface: Color, _ context: String, line: UInt = #line) {
        let a = luminance(text), b = luminance(surface)
        let contrast = (max(a, b) + 0.05) / (min(a, b) + 0.05)
        XCTAssertGreaterThanOrEqual(contrast, 4.5, "\(context): \(text) on \(surface)", line: line)
    }

    private func luminance(_ color: Color) -> Double {
        let c = color.resolve(in: EnvironmentValues())
        return 0.2126 * Double(c.linearRed) + 0.7152 * Double(c.linearGreen) + 0.0722 * Double(c.linearBlue)
    }
}
