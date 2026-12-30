import Foundation
import SwiftData

/// Turns a chat draft into SwiftData objects. Callers save the context, so a
/// failed apply can be rolled back as a whole.
enum WorkoutDraftService {
    /// Finds each drafted exercise in the library, creating the ones that are missing.
    static func resolveExercises(
        for draft: WorkoutDraft,
        in context: ModelContext
    ) throws -> [(exercise: Exercise, draft: DraftExercise)] {
        let library = try context.fetch(FetchDescriptor<Exercise>())
        var byId = Dictionary(library.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { first, _ in first })
        var byIdentity = Dictionary(library.map { ($0.identityKey, $0) }, uniquingKeysWith: { first, _ in first })

        return draft.exercises.map { item in
            let key = Exercise.identityKey(name: item.name, equipmentType: item.equipmentType)
            if let match = item.exerciseId.flatMap({ byId[$0] }) ?? byIdentity[key] {
                return (match, item)
            }
            let exercise = Exercise(
                name: item.name,
                exerciseType: item.equipmentType.tracksWeight ? .strength :
                    (item.equipmentType == .repsOnly ? .bodyweight : .cardio),
                defaultRestSeconds: item.restSeconds ?? 120,
                bodyPart: item.bodyPart,
                equipmentType: item.equipmentType,
                notes: item.notes
            )
            context.insert(exercise)
            byId[exercise.id.uuidString] = exercise
            byIdentity[key] = exercise
            return (exercise, item)
        }
    }

    /// Appends the drafted exercises and their sets to a workout.
    @discardableResult
    static func insertExercises(
        from draft: WorkoutDraft,
        into workout: Workout,
        in context: ModelContext
    ) throws -> [WorkoutSet] {
        let resolved = try resolveExercises(for: draft, in: context)
        let firstOrder = (workout.exercises.map(\.order).max() ?? -1) + 1
        var inserted: [WorkoutSet] = []
        for (index, item) in resolved.enumerated() {
            let entry = WorkoutExercise(order: firstOrder + index, exercise: item.exercise, workout: workout)
            context.insert(entry)
            for (setIndex, planned) in item.draft.sets.enumerated() {
                let set = planned.makeWorkoutSet(order: setIndex, for: entry)
                context.insert(set)
                inserted.append(set)
            }
        }
        return inserted
    }

    /// Records a workout that already happened, with every set completed.
    static func logWorkout(from draft: WorkoutDraft, in context: ModelContext) throws -> Workout {
        let start = draft.performedDate ?? .now
        let duration = draft.durationMinutes.map { $0 * 60 }
        let end = start.addingTimeInterval(TimeInterval(duration ?? 0))
        let workout = Workout(
            name: draft.name,
            startedAt: start,
            completedAt: end,
            durationSeconds: duration,
            isInProgress: false
        )
        workout.notes = draft.notes
        context.insert(workout)
        for set in try insertExercises(from: draft, into: workout, in: context) {
            set.isCompleted = true
            set.completedAt = end
        }
        return workout
    }

    /// Creates a template, or replaces the contents of the one the draft refers to.
    @discardableResult
    static func saveTemplate(from draft: WorkoutDraft, in context: ModelContext) throws -> WorkoutTemplate {
        let resolved = try resolveExercises(for: draft, in: context)

        let template: WorkoutTemplate
        if let id = draft.templateId.flatMap(UUID.init(uuidString:)),
           let existing = try context.fetch(
               FetchDescriptor<WorkoutTemplate>(predicate: #Predicate { $0.id == id })
           ).first {
            template = existing
            template.name = draft.name
            for old in existing.exercises { context.delete(old) }
        } else {
            template = WorkoutTemplate(name: draft.name)
            context.insert(template)
        }

        for (index, item) in resolved.enumerated() {
            context.insert(TemplateExercise(
                order: index,
                defaultSets: item.draft.sets.count,
                exercise: item.exercise,
                template: template,
                plannedSets: item.draft.sets
            ))
        }
        return template
    }
}
