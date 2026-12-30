import Foundation
import SwiftData

/// Short stable names (e12, w3, s40) for SwiftData objects, so the chat never has to
/// repeat UUIDs. A ref keeps its meaning for as long as the app runs.
@MainActor
final class ChatRefTable {
    private var refs: [UUID: String] = [:]
    private var ids: [String: UUID] = [:]
    private var counters: [String: Int] = [:]

    func ref(for id: UUID, prefix: String) -> String {
        if let existing = refs[id] { return existing }
        let next = (counters[prefix] ?? 0) + 1
        counters[prefix] = next
        let ref = "\(prefix)\(next)"
        register(ref, as: id)
        return ref
    }

    /// Also used for the refs the backend invents for objects it proposes (n1, n2, …).
    func register(_ ref: String, as id: UUID) {
        ids[ref] = id
        if refs[id] == nil { refs[id] = ref }
    }

    func id(for ref: String?) -> UUID? {
        ref.flatMap { ids[$0] }
    }
}

@MainActor
enum ChatSnapshotBuilder {
    static func make(
        context: ModelContext,
        activeWorkout: Workout?,
        restTimerRunning: Bool,
        alertSound: AlertSound,
        refs: ChatRefTable
    ) -> ChatSnapshot {
        let exercises = (try? context.fetch(FetchDescriptor<Exercise>(sortBy: [SortDescriptor(\.name)]))) ?? []
        let templates = (try? context.fetch(FetchDescriptor<WorkoutTemplate>(sortBy: [SortDescriptor(\.name)]))) ?? []
        let charts = (try? context.fetch(FetchDescriptor<ProfileChartConfig>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let workouts = WorkoutHistoryService.fetchCompletedWorkouts(context: context) ?? []
        let exerciseIds = Set(exercises.map(\.id))
        let templateIds = Set(templates.map(\.id))

        func state(_ workout: Workout) -> ChatSnapshot.WorkoutState {
            .init(
                id: refs.ref(for: workout.id, prefix: "w"),
                name: workout.name,
                notes: workout.notes,
                templateId: workout.templateId
                    .flatMap { templateIds.contains($0) ? refs.ref(for: $0, prefix: "t") : nil },
                startedAt: ChatDates.minute.string(from: workout.startedAt),
                durationMinutes: workout.durationSeconds.map { Int((Double($0) / 60).rounded()) },
                exercises: workout.sortedExercises.compactMap { entry in
                    guard let exercise = entry.exercise else { return nil }
                    return .init(
                        id: refs.ref(for: entry.id, prefix: "x"),
                        exerciseId: refs.ref(for: exercise.id, prefix: "e"),
                        sets: entry.sortedSets.map { set in
                            ChatSet(
                                id: refs.ref(for: set.id, prefix: "s"),
                                weight: set.weight,
                                reps: set.reps,
                                distance: set.distance,
                                seconds: set.seconds,
                                rpe: set.rpe,
                                done: set.isCompleted
                            )
                        }
                    )
                }
            )
        }

        return ChatSnapshot(
            exercises: exercises.map { exercise in
                .init(
                    id: refs.ref(for: exercise.id, prefix: "e"),
                    name: exercise.name,
                    equipmentType: exercise.resolvedEquipmentType,
                    bodyPart: exercise.resolvedBodyPart,
                    restSeconds: exercise.defaultRestSeconds,
                    notes: exercise.notes
                )
            },
            templates: templates.map { template in
                .init(
                    id: refs.ref(for: template.id, prefix: "t"),
                    name: template.name,
                    exercises: template.sortedExercises.compactMap { item in
                        guard let exercise = item.exercise else { return nil }
                        return .init(
                            exerciseId: refs.ref(for: exercise.id, prefix: "e"),
                            sets: item.defaultSets,
                            planned: item.activePlan(in: workouts)
                        )
                    }
                )
            },
            active: activeWorkout.map(state),
            workouts: workouts.map(state),
            charts: charts.filter { exerciseIds.contains($0.exerciseId) }.map { chart in
                .init(
                    id: refs.ref(for: chart.id, prefix: "c"),
                    exerciseId: refs.ref(for: chart.exerciseId, prefix: "e"),
                    metric: chart.metric.rawValue,
                    range: chart.range.rawValue,
                    startDate: chart.range == .custom ? chart.customStart.map(ChatDates.day.string(from:)) : nil,
                    endDate: chart.range == .custom ? chart.customEnd.map(ChatDates.day.string(from:)) : nil
                )
            },
            alertSound: alertSound.displayName,
            restTimerRunning: restTimerRunning
        )
    }
}
