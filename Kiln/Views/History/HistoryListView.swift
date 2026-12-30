import SwiftUI
import SwiftData

struct HistoryListView: View {
    @Query(
        filter: #Predicate<Workout> { $0.isInProgress == false },
        sort: \Workout.startedAt,
        order: .reverse
    ) private var workouts: [Workout]
    @State private var openedWorkout: Workout?
    @State private var editingWorkout: Workout?
    @State private var workoutToDelete: Workout?

    var body: some View {
        ThemeStore.shared.theme.historyScreen(HistoryScreenModel(months: months))
            .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $openedWorkout) { workout in
            WorkoutDetailView(workout: workout)
        }
        .sheet(item: $editingWorkout) { workout in
            WorkoutEditView(workout: workout)
        }
        .deleteWorkoutAlert($workoutToDelete)
    }

    private var months: [HistoryScreenModel.Month] {
        let calendar = Calendar.current
        let byMonth = Dictionary(grouping: workouts) {
            calendar.dateInterval(of: .month, for: $0.startedAt)?.start ?? $0.startedAt
        }
        return byMonth.keys.sorted(by: >).map { month in
            HistoryScreenModel.Month(id: month, workouts: (byMonth[month] ?? []).map(item))
        }
    }

    private func item(_ workout: Workout) -> HistoryScreenModel.Item {
        HistoryScreenModel.Item(
            id: workout.id,
            name: workout.name,
            date: workout.startedAt,
            stats: { workout.stats },
            open: { openedWorkout = workout },
            edit: { editingWorkout = workout },
            delete: { workoutToDelete = workout }
        )
    }
}

extension View {
    /// Asks before deleting the workout here and on the server. `close` leaves a screen that
    /// shows the workout; it must be gone before the data is.
    func deleteWorkoutAlert(_ workout: Binding<Workout?>, closing close: (() -> Void)? = nil) -> some View {
        modifier(DeleteWorkoutAlert(workout: workout, close: close))
    }
}

private struct DeleteWorkoutAlert: ViewModifier {
    @Binding var workout: Workout?
    let close: (() -> Void)?
    @Environment(\.modelContext) private var modelContext
    @Environment(WorkoutSessionManager.self) private var sessionManager

    func body(content: Content) -> some View {
        content.alert("Delete this workout?", isPresented: Binding(
            get: { workout != nil },
            set: { if !$0 { workout = nil } }
        ), presenting: workout) { workout in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                guard let close else { return delete(workout) }
                close()
                Task {
                    try? await Task.sleep(for: .seconds(0.7))
                    delete(workout)
                }
            }
        } message: { _ in
            Text("This can't be undone.")
        }
    }

    private func delete(_ workout: Workout) {
        let localId = workout.id.uuidString
        modelContext.delete(workout)
        try? modelContext.save()
        sessionManager.syncService?.markWorkoutDeleted(localId: localId)
        Task { await sessionManager.syncService?.deleteWorkoutFromServer(localId: localId) }
    }
}
