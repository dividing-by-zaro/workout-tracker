import Foundation
import SwiftData

@Model
final class TemplateExercise {
    var id: UUID
    var order: Int
    var defaultSets: Int
    var exercise: Exercise?
    var template: WorkoutTemplate?

    /// JSON-encoded `[PlannedSet]`, set when the template came from the workout
    /// chat. Optional so existing stores migrate without a schema version.
    var plannedSetsData: Data?
    var plannedAt: Date?

    var plannedSets: [PlannedSet] {
        guard let plannedSetsData else { return [] }
        return (try? JSONDecoder().decode([PlannedSet].self, from: plannedSetsData)) ?? []
    }

    /// The planned sets sized to `defaultSets`, or nil once the exercise has been
    /// trained since the plan was written. From then on history is the better guide.
    func activePlan(in completedWorkouts: [Workout]) -> [PlannedSet]? {
        let planned = plannedSets
        guard let last = planned.last, let plannedAt, let exerciseId = exercise?.id else { return nil }
        let trainedSince = completedWorkouts.contains { workout in
            workout.startedAt > plannedAt && workout.exercises.contains {
                $0.exercise?.id == exerciseId && $0.sets.contains(where: \.isCompleted)
            }
        }
        guard !trainedSince else { return nil }
        return (0..<defaultSets).map { $0 < planned.count ? planned[$0] : last }
    }

    init(
        id: UUID = UUID(),
        order: Int = 0,
        defaultSets: Int = 3,
        exercise: Exercise? = nil,
        template: WorkoutTemplate? = nil,
        plannedSets: [PlannedSet] = []
    ) {
        self.id = id
        self.order = order
        self.defaultSets = defaultSets
        self.exercise = exercise
        self.template = template
        if !plannedSets.isEmpty { setPlan(plannedSets) }
    }

    func setPlan(_ sets: [PlannedSet]) {
        plannedSetsData = try? JSONEncoder().encode(sets)
        plannedAt = .now
    }
}
