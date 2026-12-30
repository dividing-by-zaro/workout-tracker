import Foundation

/// A workout proposed by the chat. Mirrors `WorkoutDraft` in
/// `timer-backend/workout_agent.py`. Nothing in here touches SwiftData until
/// `WorkoutDraftService` or `WorkoutSessionManager` applies it.
struct WorkoutDraft: Codable, Equatable {
    enum Action: String, Codable {
        case start
        case addToActive = "add_to_active"
        case log
        case template
        case exercises
    }

    var action: Action
    var name: String
    var notes: String?
    var templateId: String?
    /// Local wall-clock time as `yyyy-MM-dd'T'HH:mm`, only for `.log`.
    var performedAt: String?
    var durationMinutes: Int?
    var exercises: [DraftExercise]

    var performedDate: Date? {
        performedAt.flatMap { Self.localTimeFormatter.date(from: $0) }
    }

    private static let localTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return f
    }()
}

struct DraftExercise: Codable, Equatable {
    /// Nil when the exercise isn't in the library yet.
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

    var label: String {
        var parts: [String] = []
        if let weight { parts.append("\(weight.formattedWeight) lb") }
        if let reps { parts.append("\u{00D7} \(reps)") }
        if let distance { parts.append("\(distance.formatted(.number.precision(.fractionLength(0...2)))) mi") }
        if let seconds { parts.append("\(Int(seconds)) s") }
        if let rpe { parts.append("RPE \(rpe.formattedWeight)") }
        return parts.isEmpty ? "fill in as you go" : parts.joined(separator: " ")
    }
}

extension Array where Element == PlannedSet {
    /// Consecutive identical sets collapsed: `["3 sets · 135 lb × 10", "1 set · 145 lb × 8"]`.
    var summaryLines: [String] {
        var groups: [(set: PlannedSet, count: Int)] = []
        for set in self {
            if groups.last?.set == set {
                groups[groups.count - 1].count += 1
            } else {
                groups.append((set, 1))
            }
        }
        return groups.map { "\($0.count) set\($0.count == 1 ? "" : "s") \u{00B7} \($0.set.label)" }
    }
}
