import SwiftUI
import SwiftData

struct TemplateDetailSheet: View {
    let template: WorkoutTemplate
    let summary: String
    let timesCompleted: Int
    let onStart: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSystem.Spacing.lg) {
                VStack(alignment: .leading, spacing: DesignSystem.Spacing.sm) {
                    Text(template.name)
                        .font(DesignSystem.Typography.exerciseTitle)
                        .tracking(-1.8)
                        .foregroundStyle(DesignSystem.Colors.ink)
                    Text(timesCompleted > 0 ? "\(summary), done \(timesCompleted)×" : summary)
                        .font(DesignSystem.Typography.bodyBold)
                        .foregroundStyle(DesignSystem.Colors.ink3)
                }

                VStack(alignment: .leading, spacing: 14) {
                    ForEach(template.sortedExercises) { templateExercise in
                        if let exercise = templateExercise.exercise {
                            HStack(spacing: DesignSystem.Spacing.md) {
                                Image(exercise.resolvedBodyPart.iconAsset)
                                    .resizable()
                                    .scaledToFit()
                                    .foregroundStyle(DesignSystem.Colors.ink3)
                                    .frame(width: 24, height: 24)
                                    .accessibilityHidden(true)
                                Text(exercise.name)
                                    .font(DesignSystem.Typography.sans(18, weight: .semibold))
                                    .foregroundStyle(DesignSystem.Colors.ink)
                                Spacer()
                                Text("\(templateExercise.defaultSets) set\(templateExercise.defaultSets == 1 ? "" : "s")")
                                    .font(DesignSystem.Typography.body)
                                    .foregroundStyle(DesignSystem.Colors.ink3)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 36)
        }
        .safeAreaInset(edge: .bottom) {
            Button("Start workout") {
                dismiss()
                onStart()
            }
            .buttonStyle(.primary)
            .padding(DesignSystem.Spacing.page)
        }
        .screenBackground()
    }
}
