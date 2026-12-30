import SwiftUI
import SwiftData

struct WorkoutDetailView: View {
    let workout: Workout
    @Environment(\.dismiss) private var dismiss
    @State private var editingWorkout: Workout?
    @State private var workoutToDelete: Workout?

    var body: some View {
        ThemeStore.shared.theme.workoutDetailScreen(model)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Edit", systemImage: DesignSystem.Icon.edit) { editingWorkout = workout }
                        Button("Delete", systemImage: DesignSystem.Icon.delete, role: .destructive) { workoutToDelete = workout }
                    } label: {
                        Image(systemName: "ellipsis").fontWeight(.bold)
                    }
                    .accessibilityLabel("Edit or delete this workout")
                }
            }
            .sheet(item: $editingWorkout) { WorkoutEditView(workout: $0) }
            .deleteWorkoutAlert($workoutToDelete, closing: { dismiss() })
    }

    private var model: WorkoutDetailModel {
        let exercises = workout.sortedExercises
        let setCount = exercises.reduce(0) { $0 + $1.sets.filter(\.isCompleted).count }
        return WorkoutDetailModel(
            name: workout.name,
            kind: WorkoutKind(exercises: exercises.compactMap(\.exercise)),
            date: workout.startedAt,
            summary: (workout.stats + ["\(setCount) set\(setCount == 1 ? "" : "s")"]).joined(separator: ", "),
            entries: exercises.map { entry in
                WorkoutDetailModel.Entry(
                    id: entry.id,
                    name: entry.exercise?.name ?? "Exercise",
                    sets: Array(entry.sortedSets.filter(\.isCompleted), type: entry.exercise?.resolvedEquipmentType ?? .barbell)
                )
            }
        )
    }
}
