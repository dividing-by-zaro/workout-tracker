import SwiftUI
import SwiftData

struct ExerciseListView: View {
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @Query(filter: #Predicate<Workout> { !$0.isInProgress }) private var completedWorkouts: [Workout]
    @State private var searchText = ""
    @State private var openedExercise: Exercise?
    /// Kept in state, because it reads every logged set.
    @State private var usage: [UUID: Usage] = [:]

    private struct Usage {
        var count = 0
        var best: Double?
    }

    var body: some View {
        ThemeStore.shared.theme.exercisesScreen(model)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $openedExercise) { ExerciseHistoryView(exercise: $0) }
            .onAppear(perform: loadUsage)
            .onChange(of: completedWorkouts.count, loadUsage)
    }

    private var model: ExercisesScreenModel {
        let shown = searchText.isEmpty
            ? exercises
            : exercises.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
        let nameCounts = Dictionary(exercises.map { ($0.name.lowercased(), 1) }, uniquingKeysWith: +)
        return ExercisesScreenModel(
            items: shown.map { exercise in
                let type = exercise.resolvedEquipmentType
                let usage = usage[exercise.id] ?? Usage()
                return ExercisesScreenModel.Item(
                    id: exercise.id,
                    name: exercise.name,
                    count: usage.count,
                    best: usage.best.map(type.formatProgress),
                    equipment: nameCounts[exercise.name.lowercased(), default: 1] > 1 ? type.displayName : nil,
                    open: { openedExercise = exercise }
                )
            },
            highestCount: usage.values.map(\.count).max() ?? 0,
            search: $searchText
        )
    }

    private func loadUsage() {
        var usage: [UUID: Usage] = [:]
        for workout in completedWorkouts {
            var counted: Set<UUID> = []
            for entry in workout.exercises {
                guard let exercise = entry.exercise, entry.sets.contains(where: \.isCompleted) else { continue }
                if counted.insert(exercise.id).inserted { usage[exercise.id, default: Usage()].count += 1 }
                if let value = exercise.resolvedEquipmentType.progressValue(of: entry.sets) {
                    usage[exercise.id, default: Usage()].best = max(usage[exercise.id]?.best ?? value, value)
                }
            }
        }
        self.usage = usage
    }
}
