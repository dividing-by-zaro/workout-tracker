import Foundation

/// One edit proposed by the chat. Mirrors `Change` in `timer-backend/workout_state.py`,
/// where the rules live; which fields are set depends on `op`. IDs are refs from
/// `ChatRefTable`, not UUIDs.
struct ChatChange: Codable, Equatable {
    enum Op: String, Codable {
        case addExercise = "add_exercise"
        case removeExercise = "remove_exercise"
        case swapExercise = "swap_exercise"
        case moveExercise = "move_exercise"
        case addSets = "add_sets"
        case updateSets = "update_sets"
        case removeSets = "remove_sets"
        case updateWorkout = "update_workout"
        case deleteWorkout = "delete_workout"
        case startTemplate = "start_template"
        case finishWorkout = "finish_workout"
        case finishAndUpdateTemplate = "finish_and_update_template"
        case discardWorkout = "discard_workout"
        case skipRest = "skip_rest"
        case updateTemplate = "update_template"
        case deleteTemplate = "delete_template"
        case createExercise = "create_exercise"
        case updateExercise = "update_exercise"
        case mergeExercise = "merge_exercise"
        case deleteExercise = "delete_exercise"
        case saveChart = "save_chart"
        case deleteChart = "delete_chart"
        case setAlertSound = "set_alert_sound"
        case logOut = "log_out"

        /// Swaps the screen behind the chat, so the sheet has to close first.
        var changesSession: Bool {
            switch self {
            case .startTemplate, .finishWorkout, .finishAndUpdateTemplate, .discardWorkout, .logOut: return true
            default: return false
            }
        }
    }

    struct TemplateItem: Codable, Equatable {
        var exerciseId: String
        var sets: Int
        var planned: [PlannedSet]?
    }

    let op: Op
    var summary: String = ""
    var permanent: Bool = false
    var workoutId: String?
    var entryId: String?
    var exerciseId: String?
    var intoId: String?
    var templateId: String?
    var chartId: String?
    var setIds: [String]?
    var position: Int?
    var sets: [ChatSet]?
    var values: PlannedSet?
    var fields: [String]?
    var done: Bool?
    var name: String?
    var notes: String?
    var restSeconds: Int?
    var bodyPart: BodyPart?
    var equipmentType: EquipmentType?
    var items: [TemplateItem]?
    var metric: String?
    var range: String?
    var startDate: String?
    var endDate: String?
    var sound: String?
    var startedAt: String?
    var durationMinutes: Int?
}

struct ChatSet: Codable, Equatable {
    var id: String
    var weight: Double?
    var reps: Int?
    var distance: Double?
    var seconds: Double?
    var rpe: Double?
    var done: Bool
}

/// Everything the chat can see. Mirrors `Snapshot` in `workout_state.py`.
struct ChatSnapshot: Codable, Equatable {
    struct LibraryExercise: Codable, Equatable {
        var id: String
        var name: String
        var equipmentType: EquipmentType
        var bodyPart: BodyPart
        var restSeconds: Int
        var notes: String?
    }

    struct Template: Codable, Equatable {
        var id: String
        var name: String
        var exercises: [ChatChange.TemplateItem]
    }

    struct Entry: Codable, Equatable {
        var id: String
        var exerciseId: String
        var sets: [ChatSet]
    }

    struct WorkoutState: Codable, Equatable {
        var id: String
        var name: String
        var notes: String?
        var templateId: String?
        var startedAt: String
        var durationMinutes: Int?
        var exercises: [Entry]
    }

    struct Chart: Codable, Equatable {
        var id: String
        var exerciseId: String
        var metric: String
        var range: String
        var startDate: String?
        var endDate: String?
    }

    var exercises: [LibraryExercise]
    var templates: [Template]
    var active: WorkoutState?
    var workouts: [WorkoutState]
    var charts: [Chart]
    var alertSound: String
    var restTimerRunning: Bool
}

/// Local wall-clock times as the backend writes them.
enum ChatDates {
    static let minute = formatter("yyyy-MM-dd'T'HH:mm")
    static let day = formatter("yyyy-MM-dd")

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format
        return f
    }
}
