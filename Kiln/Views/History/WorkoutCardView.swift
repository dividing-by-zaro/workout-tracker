import SwiftUI
import SwiftData

struct WorkoutCardView: View {
    let workout: Workout

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(workout.startedAt, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                .font(DesignSystem.Typography.caption)
                .foregroundStyle(DesignSystem.Colors.ink3)

            Text(workout.name)
                .font(DesignSystem.Typography.display(28))
                .tracking(-1.2)
                .foregroundStyle(DesignSystem.Colors.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            Text(workout.statsLabel)
                .font(DesignSystem.Typography.number(16, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.ink2)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

extension Workout {
    /// "45m, 6,200 lb"
    var statsLabel: String {
        guard totalVolume > 0 else { return formattedDuration }
        return "\(formattedDuration), \(Int(totalVolume.rounded()).formatted()) lb"
    }
}
