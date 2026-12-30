import CoreText
import SwiftUI
import UIKit

/// Lettering that looks melted: the letters are blurred, then cut off at a threshold, so
/// neighbours flow into each other. `melt` is the blur in ems; animate it to melt or set.
struct GooText: View, Animatable {
    let layout: GooTextLayout
    let color: Color
    let label: String
    var melt: CGFloat = GooTextLayout.settled

    var animatableData: CGFloat {
        get { melt }
        set { melt = newValue }
    }

    /// Room for the blur, which would otherwise be cut off at the edge of the canvas.
    private var bleed: CGFloat { layout.fontSize * 0.2 }

    var body: some View {
        Canvas { context, _ in
            context.addFilter(.alphaThreshold(min: 0.4, color: color))
            context.addFilter(.blur(radius: max(melt, 0) * layout.fontSize))
            context.drawLayer { layer in
                layer.translateBy(x: bleed, y: bleed)
                layer.fill(layout.path, with: .color(.white))
            }
        }
        .padding(-bleed)
        .frame(width: layout.size.width, height: layout.size.height)
        .accessibilityElement()
        .accessibilityLabel(label)
    }
}

/// Outlines of one or more tightly packed lines, with their top left ink edge at zero.
struct GooTextLayout {
    static let settled: CGFloat = 0.028

    let path: Path
    let size: CGSize
    let fontSize: CGFloat

    /// - Parameters:
    ///   - tracking: extra space between letters, in ems.
    ///   - leading: distance between baselines, in ems.
    init(lines: [String], font name: String, width: CGFloat, maxFontSize: CGFloat, tracking: CGFloat, leading: CGFloat) {
        let unit: CGFloat = 100
        let font = CTFontCreateWithName(name as CFString, unit, nil)
        let outlines = lines.map { Self.outline($0, font: font, tracking: tracking * unit) }
        let widest = outlines.map(\.boundingBox.width).max() ?? 0

        let path = CGMutablePath()
        for (index, outline) in outlines.enumerated() where !outline.isEmpty {
            let box = outline.boundingBox
            // Alternate lines lean right, so the lines interlock.
            let x = (index.isMultiple(of: 2) ? 0 : widest - box.width) - box.minX
            path.addPath(outline, transform: CGAffineTransform(translationX: x, y: CGFloat(index) * leading * unit))
        }

        let box = path.isEmpty ? .zero : path.boundingBox
        let scale = box.width > 0 ? min(width / box.width, maxFontSize / unit) : 1
        self.path = Path(path).applying(
            CGAffineTransform(scaleX: scale, y: scale).translatedBy(x: -box.minX, y: -box.minY)
        )
        size = CGSize(width: box.width * scale, height: box.height * scale)
        fontSize = unit * scale
    }

    private static func outline(_ text: String, font: CTFont, tracking: CGFloat) -> CGPath {
        let string = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTKernAttributeName as String): tracking
        ])
        let path = CGMutablePath()
        for run in CTLineGetGlyphRuns(CTLineCreateWithAttributedString(string)) as! [CTRun] {
            // Characters the font lacks (emoji, other scripts) arrive in a substitute font.
            let attributes = CTRunGetAttributes(run) as! [CFString: Any]
            let runFont = attributes[kCTFontAttributeName].map { $0 as! CTFont } ?? font
            for index in 0..<CTRunGetGlyphCount(run) {
                var glyph = CGGlyph()
                var position = CGPoint.zero
                CTRunGetGlyphs(run, CFRange(location: index, length: 1), &glyph)
                CTRunGetPositions(run, CFRange(location: index, length: 1), &position)
                if let shape = CTFontCreatePathForGlyph(runFont, glyph, nil) {
                    path.addPath(shape, transform: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: position.x, ty: position.y))
                }
            }
        }
        return path
    }

    /// Splits a name into at most `limit` lines of similar length.
    static func lines(for text: String, limit: Int = 3) -> [String] {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count > 1 else { return [text] }
        var best: [String] = [words.joined(separator: " ")]
        var bestLength = best[0].count
        func search(_ start: Int, _ lines: [String]) {
            if start == words.count {
                let length = lines.map(\.count).max() ?? 0
                if length < bestLength { best = lines; bestLength = length }
                return
            }
            guard lines.count < limit else { return }
            for end in start..<words.count {
                search(end + 1, lines + [words[start...end].joined(separator: " ")])
            }
        }
        search(0, [])
        return best
    }
}
