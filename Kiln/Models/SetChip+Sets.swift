import Foundation

extension Array where Element == SetChip {
    init(_ sets: [WorkoutSet], type: EquipmentType) {
        self.init(sets.map {
            PlannedSet(weight: $0.weight, reps: $0.reps, distance: $0.distance, seconds: $0.seconds, rpe: $0.rpe)
        }, type: type)
    }

    init(_ sets: [PlannedSet], type: EquipmentType) {
        let heaviest = type.tracksWeight ? sets.compactMap(\.weight).max() ?? 0 : 0
        self = sets.map { set in
            let text = Self.text(set, type: type)
            let weight = Swift.max(set.weight ?? 0, 0)
            return SetChip(
                value: text.value, reps: text.reps,
                intensity: heaviest > 0 ? weight / heaviest : 1,
                rpe: set.rpe
            )
        }
    }

    private static func text(_ set: PlannedSet, type: EquipmentType) -> (value: String, reps: String?) {
        if type.tracksDuration { return (set.seconds.map(SetFormat.duration) ?? "–", nil) }
        let weight = type.tracksWeight ? set.weight : nil
        if type.tracksDistance {
            let distance = set.distance.map(SetFormat.distance)
            guard let weight else { return (distance ?? "–", nil) }
            return ("\(weight.formattedWeight) lb", distance)
        }
        if let weight, weight != 0 || type != .weightedBodyweight {
            guard let reps = set.reps else { return ("\(weight.formattedWeight) lb", nil) }
            return (weight.formattedWeight, "\(reps)")
        }
        return (set.reps.map(SetFormat.reps) ?? "–", nil)
    }
}

enum SetFormat {
    static func distance(_ miles: Double) -> String {
        "\(miles.formatted(.number.precision(.fractionLength(0...2)))) mi"
    }

    static func duration(_ seconds: Double) -> String {
        let seconds = Int(seconds.rounded())
        return seconds < 120 ? "\(seconds) s" : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    static func reps(_ reps: Int) -> String { "\(reps) rep\(reps == 1 ? "" : "s")" }
}

extension EquipmentType {
    /// What "better" means for an exercise of this type: heavier, longer, farther or more reps.
    var progressTitle: String {
        if tracksDuration { return "Longest set" }
        if tracksDistance { return "Farthest set" }
        return tracksWeight ? "Heaviest set" : "Most reps"
    }

    func progressValue(of sets: [WorkoutSet]) -> Double? {
        sets.filter(\.isCompleted).compactMap { set in
            if tracksDuration { return set.seconds }
            if tracksDistance { return set.distance }
            return tracksWeight ? set.weight : set.reps.map(Double.init)
        }.max()
    }

    func formatProgress(_ value: Double) -> String {
        if tracksDuration { return SetFormat.duration(value) }
        if tracksDistance { return SetFormat.distance(value) }
        return tracksWeight ? "\(value.formattedWeight) lb" : SetFormat.reps(Int(value))
    }
}

extension Workout {
    /// Duration, then weight lifted or distance covered: ["45 min", "6,200 lb"].
    var stats: [String] {
        let minutes = (durationSeconds ?? 0) / 60
        var stats = [minutes < 60 ? "\(minutes) min" : "\(minutes / 60)h \(minutes % 60)m"]
        let volume = totalVolume
        if volume > 0 {
            stats.append("\(Int(volume.rounded()).formatted()) lb")
        } else {
            let distance = exercises
                .filter { $0.exercise?.resolvedEquipmentType.tracksDistance == true }
                .flatMap(\.sets).filter(\.isCompleted).compactMap(\.distance).reduce(0, +)
            if distance > 0 { stats.append(SetFormat.distance(distance)) }
        }
        return stats
    }
}
