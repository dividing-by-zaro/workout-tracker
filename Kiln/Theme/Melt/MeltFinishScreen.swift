import SwiftUI

struct MeltFinishScreen: View {
    let model: FinishScreenModel
    @State private var isSettled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.width / 390
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 330 * scale)
                    title(width: proxy.size.width - 40)
                    VStack(spacing: 6) {
                        ForEach(model.stats) { stat in
                            line(stat.label, stat.value)
                        }
                    }
                    .padding(.top, 34)
                    if !model.records.isEmpty { records.padding(.top, 28) }
                }
                .padding(.horizontal, DesignSystem.Spacing.page)
                .padding(.bottom, 24)
                .background(alignment: .top) {
                    photo
                }
            }
            .ignoresSafeArea(edges: .top)
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom) {
                Button("Done", action: model.done)
                    .buttonStyle(.primary)
                    .padding(.horizontal, DesignSystem.Spacing.page)
                    .padding(.vertical, 8)
            }
        }
        .background(MeltBackground())
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 1.1)) { isSettled = true }
        }
    }

    private var photo: MeltPhoto {
        switch model.kind {
        case .strength: return MeltPhoto(name: "melt_finish", width: 468, x: -39, y: 0, fade: 330...560)
        case .cardio: return MeltPhoto(name: "melt_cardio", width: 500, x: -60, y: -130, fade: 330...560)
        case .mobility: return MeltPhoto(name: "melt_mobility", width: 500, x: -70, y: -90, fade: 330...560)
        }
    }

    /// Arrives as a blob and sets into the number.
    private func title(width: CGFloat) -> some View {
        VStack(alignment: .trailing, spacing: 8) {
            GooText(
                layout: GooTextLayout(
                    lines: [model.workoutCount.ordinalString], font: ThemeTokens.melt.fonts.numeral,
                    width: width, maxFontSize: 170, tracking: -0.055, leading: 1
                ),
                color: DesignSystem.Colors.accent,
                label: "\(model.workoutCount.ordinalString) workout",
                melt: isSettled || reduceMotion ? GooTextLayout.settled : 0.16
            )
            .accessibilityAddTraits(.isHeader)
            Text("workout")
                .font(DesignSystem.Typography.display(26))
                .tracking(-1.2)
                .foregroundStyle(DesignSystem.Colors.ink)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(DesignSystem.Typography.sans(20, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.ink3)
            Spacer()
            Text(value)
                .font(DesignSystem.Typography.number(34))
                .tracking(-1.4)
                .foregroundStyle(DesignSystem.Colors.ink)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }

    private var records: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Personal records")
                .font(DesignSystem.Typography.heading)
                .tracking(-0.8)
                .foregroundStyle(DesignSystem.Colors.ink)
                .padding(.horizontal, 4)
            ForEach(Array(model.records.enumerated()), id: \.offset) { _, record in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(record.exerciseName).font(DesignSystem.Typography.bodyBold)
                        Text(record.newBest).font(DesignSystem.Typography.number(16))
                    }
                    .foregroundStyle(DesignSystem.Colors.ink)
                    Spacer()
                    if let previous = record.previousBest {
                        Text("was \(previous)")
                            .font(DesignSystem.Typography.caption)
                            .foregroundStyle(DesignSystem.Colors.ink3)
                    }
                }
                .padding(DesignSystem.Spacing.md)
                .card()
            }
        }
    }
}
