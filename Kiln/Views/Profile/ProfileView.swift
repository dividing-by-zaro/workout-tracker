import SwiftUI
import SwiftData

struct ProfileView: View {
    @Query(filter: #Predicate<Workout> { $0.isInProgress == false }) private var completedWorkouts: [Workout]

    @Environment(WorkoutSessionManager.self) private var sessionManager
    @Environment(AuthService.self) private var authService
    @Environment(WorkoutSyncService.self) private var syncService
    @Environment(AlertSoundService.self) private var alertSoundService

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ProfileChartConfig.sortOrder) private var graphConfigs: [ProfileChartConfig]

    @State private var showLogoutConfirmation = false
    @State private var showingNewGraph = false
    @State private var editingGraph: ProfileChartConfig?

    // MARK: - Derived

    private var setCount: Int {
        completedWorkouts.reduce(0) { sum, workout in
            sum + workout.exercises.reduce(0) { $0 + $1.sets.filter(\.isCompleted).count }
        }
    }

    var body: some View {
        ThemeStore.shared.theme.profileScreen(ProfileScreenModel(
            name: authService.userName ?? "User",
            workoutCount: completedWorkouts.count,
            setCount: setCount,
            weeks: weeks,
            graphs: graphConfigs.map(graph),
            newGraph: { showingNewGraph = true },
            sounds: AlertSound.allCases.map { sound in
                .init(id: sound.id, name: sound.displayName, isSelected: alertSoundService.selected == sound) {
                    alertSoundService.selected = sound
                    alertSoundService.preview(sound)
                }
            },
            syncStatus: syncStatus,
            logOut: { showLogoutConfirmation = true }
        ))
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showingNewGraph) {
            ChartConfigEditorView(mode: .create) { exerciseId, exerciseName, metric, range, customStart, customEnd in
                modelContext.insert(ProfileChartConfig(
                    sortOrder: (graphConfigs.map(\.sortOrder).max() ?? -1) + 1,
                    exerciseId: exerciseId,
                    exerciseName: exerciseName,
                    metric: metric,
                    range: range,
                    customStart: customStart,
                    customEnd: customEnd
                ))
                try? modelContext.save()
            }
        }
        .sheet(item: $editingGraph) { config in
            ChartConfigEditorView(mode: .edit(config)) { exerciseId, exerciseName, metric, range, customStart, customEnd in
                config.exerciseId = exerciseId
                config.exerciseName = exerciseName
                config.metric = metric
                config.range = range
                config.customStart = customStart
                config.customEnd = customEnd
                try? modelContext.save()
            }
        }
        .onAppear {
            syncService.totalCompletedCount = completedWorkouts.count
        }
        .alert("Log out of Kiln?", isPresented: $showLogoutConfirmation) {
            Button("Log Out", role: .destructive) {
                if sessionManager.activeWorkout != nil {
                    sessionManager.reset()
                }
                authService.logout()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if sessionManager.activeWorkout != nil {
                Text("Your active workout will be lost.")
            } else {
                Text("You'll need to enter your API key to log back in.")
            }
        }
    }

    // MARK: - Model

    private var syncStatus: String {
        if syncService.isSyncing { return "Backing up workouts" }
        let pending = syncService.pendingCount
        if pending == 0 { return "All workouts backed up" }
        return "\(pending) workout\(pending == 1 ? "" : "s") not backed up yet"
    }

    private var weeks: [WeekCount] {
        let calendar = Calendar.current
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: .now)?.start else { return [] }
        let completions = completedWorkouts.compactMap(\.completedAt)
        return (0..<8).reversed().compactMap { weeksAgo in
            guard let start = calendar.date(byAdding: .weekOfYear, value: -weeksAgo, to: thisWeek),
                  let end = calendar.date(byAdding: .weekOfYear, value: 1, to: start) else { return nil }
            return WeekCount(
                id: start,
                label: start.formatted(.dateTime.month(.abbreviated).day()),
                count: completions.filter { $0 >= start && $0 < end }.count
            )
        }
    }

    private func graph(_ config: ProfileChartConfig) -> ProfileScreenModel.Graph {
        ProfileScreenModel.Graph(
            id: config.id,
            exerciseName: config.exerciseName,
            metric: config.metric.displayName,
            unit: config.metric.shortUnit,
            points: ChartDataService.series(for: config, workouts: completedWorkouts),
            ranges: ChartRange.allCases.map { range in
                .init(id: range.displayName, isSelected: config.range == range) {
                    // A custom range needs dates first.
                    if range == .custom, config.customStart == nil || config.customEnd == nil {
                        editingGraph = config
                        return
                    }
                    config.range = range
                    try? modelContext.save()
                }
            },
            edit: { editingGraph = config },
            delete: {
                modelContext.delete(config)
                try? modelContext.save()
            }
        )
    }
}
