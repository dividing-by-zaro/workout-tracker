import SwiftUI
import SwiftData

struct WorkoutDetailView: View {
    let workout: Workout

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Header
                VStack(alignment: .leading, spacing: 6) {
                    Text(workout.startedAt, format: .dateTime.weekday(.wide).month().day().year())
                        .font(DesignSystem.Typography.body)
                        .foregroundStyle(DesignSystem.Colors.ink3)

                    Text(workout.statsLabel)
                        .font(DesignSystem.Typography.number(20, weight: .semibold))
                        .foregroundStyle(DesignSystem.Colors.ink2)
                }
                .padding(.horizontal, DesignSystem.Spacing.page + 4)

                // Exercises
                ForEach(workout.sortedExercises) { workoutExercise in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(workoutExercise.exercise?.name ?? "Exercise")
                            .font(DesignSystem.Typography.heading)
                            .foregroundStyle(DesignSystem.Colors.ink)

                        ForEach(workoutExercise.sortedSets) { set in
                            HStack(alignment: .firstTextBaseline) {
                                Text("\(set.order + 1)")
                                    .font(DesignSystem.Typography.number(15, weight: .semibold))
                                    .foregroundStyle(DesignSystem.Colors.ink3)
                                    .frame(width: 28, alignment: .leading)

                                Spacer()

                                DetailedSetLabelView(
                                    set: set,
                                    equipmentType: workoutExercise.exercise?.resolvedEquipmentType ?? .barbell,
                                    style: .workoutDetail
                                )
                            }
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                    .padding(.horizontal, DesignSystem.Spacing.page)
                }

                Color.clear.frame(height: DesignSystem.Spacing.tabBarClearance)
            }
            .padding(.vertical, 16)
        }
        .screenBackground()
        .navigationTitle(workout.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
