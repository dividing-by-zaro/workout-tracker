import SwiftUI

/// A colour to put things on, with the text colours that are readable on it.
struct MeltGround {
    let fill: Color
    let ink: Color
    let ink2: Color

    static var background: MeltGround {
        .init(fill: DesignSystem.Colors.background, ink: DesignSystem.Colors.accent, ink2: DesignSystem.Colors.ink3)
    }
    static var surface: MeltGround { .init(ThemeStore.shared.theme.setRowColors(.upcoming)) }
    /// Charcoal pieces on an accent-colored ground.
    static var onAccent: MeltGround {
        .init(fill: DesignSystem.Colors.onAccent, ink: DesignSystem.Colors.accent, ink2: DesignSystem.Colors.ink3)
    }
    static var strong: MeltGround { .init(ThemeStore.shared.theme.setRowColors(.current)) }
    static var accent: MeltGround { .init(ThemeStore.shared.theme.setRowColors(.done)) }

    private init(fill: Color, ink: Color, ink2: Color) {
        self.fill = fill
        self.ink = ink
        self.ink2 = ink2
    }

    private init(_ colors: SetRowColors) {
        self.init(fill: colors.fill, ink: colors.ink, ink2: colors.ink2)
    }
}

extension Path {
    static func drop(at center: CGPoint, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    /// The bridge between two round ends on a horizontal or vertical line, `a` being the left or
    /// upper one. It leaves each end along its curve and is at least `waist` thick on either
    /// side of the line.
    static func neck(
        from a: CGPoint, _ aRadius: CGFloat, to b: CGPoint, _ bRadius: CGFloat, waist: CGFloat, axis: Axis = .horizontal
    ) -> Path {
        if axis == .vertical {
            let flip = CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
            return neck(from: a.applying(flip), aRadius, to: b.applying(flip), bRadius, waist: waist).applying(flip)
        }
        let diagonal = CGFloat(0.5).squareRoot()
        let start = CGPoint(x: a.x + aRadius * diagonal, y: aRadius * diagonal)
        let end = CGPoint(x: b.x - bRadius * diagonal, y: bRadius * diagonal)
        let reach = max(0, end.x - start.x) * 0.45
        let startPull = max(0, min(reach, (start.y - waist) / (0.75 * diagonal))) * diagonal
        let endPull = max(0, min(reach, (end.y - waist) / (0.75 * diagonal))) * diagonal

        var path = Path()
        path.move(to: CGPoint(x: start.x, y: a.y - start.y))
        path.addCurve(
            to: CGPoint(x: end.x, y: b.y - end.y),
            control1: CGPoint(x: start.x + startPull, y: a.y - start.y + startPull),
            control2: CGPoint(x: end.x - endPull, y: b.y - end.y + endPull)
        )
        path.addLine(to: CGPoint(x: end.x, y: b.y + end.y))
        path.addCurve(
            to: CGPoint(x: start.x, y: a.y + start.y),
            control1: CGPoint(x: end.x - endPull, y: b.y + end.y - endPull),
            control2: CGPoint(x: start.x + startPull, y: a.y + start.y - startPull)
        )
        path.closeSubpath()
        return path
    }
}

/// Sets as drops that run into each other. Heavier sets are bigger.
struct MeltSetChain: View {
    let sets: [SetChip]
    let width: CGFloat
    var height: CGFloat = 64
    let ground: MeltGround
    /// For the RPE line below the drops.
    var captionColor = DesignSystem.Colors.ink3

    private static let gap: CGFloat = 8

    var body: some View {
        let (perRow, fontSize) = fit
        let dropWidth = (min(width, perRow < 3 ? width * CGFloat(perRow) / 3 : width) - Self.gap * CGFloat(perRow - 1)) / CGFloat(perRow)
        VStack(alignment: .leading, spacing: Self.gap) {
            ForEach(Array(stride(from: 0, to: sets.count, by: perRow)), id: \.self) { start in
                let row = Array(sets[start..<min(start + perRow, sets.count)])
                HStack(spacing: Self.gap) {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, set in
                        label(set, fontSize: fontSize).frame(width: dropWidth, height: height)
                    }
                }
                .background {
                    ChainShape(heights: row.map { height * (0.8 + 0.2 * $0.intensity) }, dropWidth: dropWidth, gap: Self.gap)
                        .fill(ground.fill)
                }
            }
            if let rpeLine {
                Text(rpeLine)
                    .font(DesignSystem.Typography.caption)
                    .foregroundStyle(captionColor)
                    .padding(.leading, 4)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(([sets.map(\.label).joined(separator: ", ")] + [rpeLine].compactMap { $0 }).joined(separator: ". "))
    }

    private var rpeLine: String? {
        guard sets.contains(where: { $0.rpe != nil }) else { return nil }
        return "RPE " + sets.map { $0.rpe?.formattedWeight ?? "–" }.joined(separator: ", ")
    }

    private func label(_ set: SetChip, fontSize: CGFloat) -> some View {
        var text = Text(set.value)
        if let reps = set.reps {
            text = text + Text(verbatim: " × ").font(DesignSystem.Typography.number(fontSize * 0.6)) + Text(reps)
        }
        return text
            .font(DesignSystem.Typography.number(fontSize))
            .tracking(-fontSize * 0.03)
            .foregroundStyle(ground.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 6)
    }

    /// Slightly smaller numbers beat a second row; beyond that, wrap.
    private var fit: (perRow: Int, fontSize: CGFloat) {
        let fontSize = height * 0.38
        let count = max(1, sets.count)
        let font = DesignSystem.Typography.uiNumber(fontSize)
        let widest = sets.map { ($0.label as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        let room = (width - Self.gap * CGFloat(count - 1)) / CGFloat(count) - 12
        if room >= widest * 0.78 { return (count, fontSize * min(1, room / max(widest, 1))) }

        let fitting = max(1, Int((width + Self.gap) / (widest + 12 + Self.gap)))
        // Even rows look better than one full row and a leftover.
        let rows = (count + fitting - 1) / fitting
        return ((count + rows - 1) / rows, fontSize)
    }
}

private struct ChainShape: Shape {
    let heights: [CGFloat]
    let dropWidth: CGFloat
    let gap: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for (index, height) in heights.enumerated() {
            let x = CGFloat(index) * (dropWidth + gap)
            let radius = min(height, dropWidth) / 2
            path = path.union(Path(
                roundedRect: CGRect(x: x, y: rect.midY - height / 2, width: dropWidth, height: height),
                cornerRadius: radius
            ))
            if index > 0 {
                let previous = min(heights[index - 1], dropWidth) / 2
                path = path.union(.neck(
                    from: CGPoint(x: x - gap - previous, y: rect.midY), previous,
                    to: CGPoint(x: x + radius, y: rect.midY), radius,
                    waist: min(height, heights[index - 1]) * 0.17
                ))
            }
        }
        return path
    }
}

/// A chart as a landscape: the area under a smooth line through all points, from edge to edge.
struct MeltHill: View {
    let points: [ChartPoint]
    let fill: Color
    let marker: Color
    /// Height of the highest point above the bottom of the hill.
    let height: CGFloat
    /// The point under the finger while the user holds and drags.
    @Binding var selection: ChartPoint?

    var body: some View {
        GeometryReader { proxy in
            let curve = HillCurve(points: points, size: CGSize(width: proxy.size.width, height: height))
            curve.area.fill(fill)
            if let selection, let position = curve.position(of: selection) {
                Rectangle()
                    .fill(marker.opacity(0.5))
                    .frame(width: 2, height: max(0, height - position.y))
                    .position(x: position.x, y: (height + position.y) / 2)
                Circle()
                    .fill(marker)
                    .overlay(Circle().strokeBorder(fill, lineWidth: 4))
                    .frame(width: 24, height: 24)
                    .position(position)
            }
            ScrubArea { x in select(x.flatMap(curve.nearestPoint)) }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    private func select(_ point: ChartPoint?) {
        guard point != selection else { return }
        if selection == nil { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        selection = point
    }
}

/// Reports where the finger is after a short hold, nil when it lifts. UIKit's recognizer leaves
/// scrolling alone until the hold is recognized, which SwiftUI's gestures don't do reliably.
private struct ScrubArea: UIViewRepresentable {
    let onScrub: (CGFloat?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onScrub: onScrub) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let hold = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.changed))
        hold.minimumPressDuration = 0.15
        view.addGestureRecognizer(hold)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.onScrub = onScrub }

    final class Coordinator: NSObject {
        var onScrub: (CGFloat?) -> Void
        init(onScrub: @escaping (CGFloat?) -> Void) { self.onScrub = onScrub }

        @objc func changed(_ hold: UILongPressGestureRecognizer) {
            switch hold.state {
            case .began, .changed: onScrub(hold.location(in: hold.view).x)
            default: onScrub(nil)
            }
        }
    }
}

/// Monotone cubic interpolation, so the line never rises above or dips below the data.
struct HillCurve {
    private let points: [ChartPoint]
    private let positions: [CGPoint]
    private let size: CGSize

    init(points: [ChartPoint], size: CGSize) {
        self.points = points
        self.size = size
        guard let first = points.first?.date, let last = points.last?.date else {
            positions = []
            return
        }
        let span = last.timeIntervalSince(first)
        // From zero, so heights compare fairly. Assisted weights go below it.
        let low = min(0, points.map(\.value).min() ?? 0)
        let high = max(points.map(\.value).max() ?? 0, low + 0.001)
        positions = points.map { point in
            CGPoint(
                x: span > 0 ? size.width * point.date.timeIntervalSince(first) / span : size.width / 2,
                y: size.height * (1 - 0.94 * (point.value - low) / (high - low) - 0.06)
            )
        }
    }

    /// The highest spot of the line between two x positions, for placing labels above it.
    func top(from start: CGFloat, to end: CGFloat) -> CGFloat {
        let samples = stride(from: start, through: end, by: 6).map { x -> CGFloat in
            guard let after = positions.firstIndex(where: { $0.x >= x }) else { return positions.last?.y ?? size.height }
            guard after > 0 else { return positions[0].y }
            let a = positions[after - 1], b = positions[after]
            return b.x > a.x ? a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x) : min(a.y, b.y)
        }
        return samples.min() ?? size.height
    }

    func position(of point: ChartPoint) -> CGPoint? {
        points.firstIndex(of: point).map { positions[$0] }
    }

    func nearestPoint(toX x: CGFloat) -> ChartPoint? {
        positions.indices.min { abs(positions[$0].x - x) < abs(positions[$1].x - x) }.map { points[$0] }
    }

    var area: Path {
        // Points on the same spot would make the slopes infinite.
        let line = positions.reduce(into: [CGPoint]()) { result, next in
            if let last = result.last, next.x - last.x < 0.5 { result[result.count - 1].y = min(last.y, next.y) } else { result.append(next) }
        }
        let top = line.first?.y ?? size.height * 0.94
        var path = Path()
        path.move(to: CGPoint(x: 0, y: size.height))
        path.addLine(to: CGPoint(x: 0, y: top))
        let tangents = Self.tangents(line)
        for index in line.indices.dropFirst() {
            let from = line[index - 1], to = line[index]
            let third = (to.x - from.x) / 3
            path.addCurve(
                to: to,
                control1: CGPoint(x: from.x + third, y: from.y + tangents[index - 1] * third),
                control2: CGPoint(x: to.x - third, y: to.y - tangents[index] * third)
            )
        }
        path.addLine(to: CGPoint(x: size.width, y: line.last?.y ?? top))
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.closeSubpath()
        return path
    }

    /// Fritsch–Butland: flat at peaks and valleys, otherwise a mean of the slopes on both sides.
    private static func tangents(_ line: [CGPoint]) -> [CGFloat] {
        guard line.count > 1 else { return line.map { _ in 0 } }
        let slopes = zip(line, line.dropFirst()).map { ($1.y - $0.y) / ($1.x - $0.x) }
        return line.indices.map { index in
            guard index > 0 else { return slopes[0] }
            guard index < slopes.count else { return slopes[slopes.count - 1] }
            let before = slopes[index - 1], after = slopes[index]
            return before * after > 0 ? 2 * before * after / (before + after) : 0
        }
    }
}

/// Dates below a hill, evenly spaced from the first point to the last.
struct MeltDateScale: View {
    let points: [ChartPoint]
    let color: Color

    var body: some View {
        HStack {
            ForEach(Array(labels.enumerated()), id: \.offset) { index, label in
                if index > 0 { Spacer(minLength: 4) }
                Text(label)
            }
        }
        .font(DesignSystem.Typography.caption)
        .foregroundStyle(color)
        .lineLimit(1)
        .accessibilityHidden(true)
    }

    private var labels: [String] {
        guard let first = points.first?.date, let last = points.last?.date else { return [] }
        let span = last.timeIntervalSince(first)
        let days = span / 86_400
        guard days >= 1 else { return [first.formatted(.dateTime.month(.abbreviated).day())] }
        let count = days < 4 ? 2 : 4
        return (0..<count).map { index in
            let date = first.addingTimeInterval(span * Double(index) / Double(count - 1))
            if days > 330 { return date.formatted(.dateTime.month(.abbreviated).year(.twoDigits)) }
            return date.formatted(.dateTime.month(.abbreviated).day())
        }
    }
}
