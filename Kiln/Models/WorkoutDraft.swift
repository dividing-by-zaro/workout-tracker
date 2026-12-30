import Foundation

/// A workout proposed by the chat. Mirrors `WorkoutDraft` in
/// `timer-backend/workout_agent.py`. Nothing in here touches SwiftData until
/// `WorkoutDraftService` or `WorkoutSessionManager` applies it.
struct WorkoutDraft: Codable, Equatable {
    enum Action: String, Codable {
        case start
        case log
        case template
    }

    var action: Action
    var name: String
    var notes: String?
    /// Local wall-clock time as `yyyy-MM-dd'T'HH:mm`, only for `.log`.
    var performedAt: String?
    var durationMinutes: Int?
    var exercises: [DraftExercise]

    var performedDate: Date? {
        performedAt.flatMap(ChatDates.minute.date(from:))
    }
}

struct DraftExercise: Codable, Equatable {
    /// A `ChatRefTable` ref; nil when the exercise isn't in the library yet.
    var exerciseId: String?
    var name: String
    var equipmentType: EquipmentType
    var bodyPart: BodyPart
    var restSeconds: Int?
    var notes: String?
    var sets: [PlannedSet]

    var isNew: Bool { exerciseId == nil }
}

/// Target values for one set. Used by chat drafts and stored on templates.
struct PlannedSet: Codable, Equatable {
    var weight: Double?
    var reps: Int?
    var distance: Double?
    var seconds: Double?
    var rpe: Double?

    func makeWorkoutSet(order: Int, for workoutExercise: WorkoutExercise) -> WorkoutSet {
        WorkoutSet(
            order: order,
            weight: weight,
            reps: reps,
            distance: distance,
            seconds: seconds,
            rpe: rpe,
            workoutExercise: workoutExercise
        )
    }
}
