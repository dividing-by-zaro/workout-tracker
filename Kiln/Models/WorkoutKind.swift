import Foundation

/// What a workout mostly consists of.
enum WorkoutKind {
    case strength, cardio, mobility

    init(exercises: [Exercise]) {
        let kinds = exercises.map(WorkoutKind.init(exercise:))
        let cardio = kinds.filter { $0 == .cardio }.count
        let mobility = kinds.filter { $0 == .mobility }.count
        let strength = kinds.count - cardio - mobility
        if cardio > strength, cardio >= mobility {
            self = .cardio
        } else if mobility > strength {
            self = .mobility
        } else {
            self = .strength
        }
    }

    private init(exercise: Exercise) {
        if exercise.resolvedBodyPart == .cardio || exercise.resolvedEquipmentType == .distance {
            self = .cardio
        } else if exercise.resolvedEquipmentType == .duration {
            self = .mobility
        } else {
            self = .strength
        }
    }
}
