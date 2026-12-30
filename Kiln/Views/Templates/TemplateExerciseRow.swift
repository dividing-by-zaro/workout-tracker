import SwiftUI
import SwiftData

struct TemplateExerciseRow: View {
    @Bindable var templateExercise: TemplateExercise

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(DesignSystem.Colors.ink3)

            VStack(alignment: .leading, spacing: 2) {
                Text(templateExercise.exercise?.name ?? "Unknown")
                    .font(DesignSystem.Typography.sans(16, weight: .medium))
                    .foregroundStyle(DesignSystem.Colors.ink)
                if let exercise = templateExercise.exercise {
                    Text(exercise.resolvedEquipmentType.displayName)
                        .font(DesignSystem.Typography.caption)
                        .foregroundStyle(DesignSystem.Colors.ink3)
                }
            }

            Spacer()

            Stepper(
                value: $templateExercise.defaultSets,
                in: 1...10
            ) {
                HStack(spacing: 0) {
                    Text("\(templateExercise.defaultSets)")
                        .font(DesignSystem.Typography.number(15, weight: .semibold))
                        .foregroundStyle(DesignSystem.Colors.ink2)
                        .monospacedDigit()
                    Text(" \u{00D7} sets")
                        .font(DesignSystem.Typography.sans(15, weight: .medium))
                        .foregroundStyle(DesignSystem.Colors.ink2)
                }
            }
            .fixedSize()
        }
        .padding(.vertical, 4)
    }
}
