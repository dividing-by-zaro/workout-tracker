import SwiftUI

/// The active theme's colours and fonts for the Live Activity. The tokens are shared with the
/// app through `Kiln/Shared/ThemeTokens.swift`.
enum WidgetDesign {
    private static var tokens: ThemeTokens { ThemeID.stored.tokens }
    static var palette: ThemePalette { tokens.palette }

    static func text(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .custom(tokens.fonts.text(weight), fixedSize: size).monospacedDigit()
    }

    static func display(_ size: CGFloat) -> Font {
        .custom(tokens.fonts.display, fixedSize: size)
    }

    static func numeral(_ size: CGFloat) -> Font {
        .custom(tokens.fonts.numeral, fixedSize: size)
    }
}

/// Exercise name with one button, on top of the set and rest views.
struct ActivityHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack {
            Text(title)
                .font(WidgetDesign.display(24))
                .tracking(-0.9)
                .foregroundStyle(WidgetDesign.palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 8)
            trailing()
        }
    }
}

/// Every set of the exercise; the current one stands out, finished ones step back.
struct SetSummariesRow: View {
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        SetSummariesFlow(horizontalSpacing: 10, verticalSpacing: 4) {
            ForEach(Array(state.setSummaries.enumerated()), id: \.offset) { index, summary in
                let isCurrent = index == state.setNumber - 1
                Text(summary.label)
                    .font(WidgetDesign.text(isCurrent ? 13 : 12, isCurrent ? .bold : .medium))
                    .foregroundStyle(color(isCurrent: isCurrent, isCompleted: summary.isCompleted))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func color(isCurrent: Bool, isCompleted: Bool) -> Color {
        if isCurrent { return WidgetDesign.palette.ink }
        return isCompleted ? WidgetDesign.palette.ink3 : WidgetDesign.palette.ink2
    }
}

extension View {
    func activityChrome() -> some View {
        padding(.vertical, 14)
            .padding(.horizontal, 16)
            .activityBackgroundTint(WidgetDesign.palette.background)
            .activitySystemActionForegroundColor(WidgetDesign.palette.accent)
    }

    func activityButton() -> some View {
        font(WidgetDesign.text(15, .bold))
            .foregroundStyle(WidgetDesign.palette.onAccent)
            .frame(width: 76, height: 36)
            .background(WidgetDesign.palette.accent, in: .capsule)
    }
}
