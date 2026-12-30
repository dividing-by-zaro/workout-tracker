import Foundation
import SwiftData

enum ChatApplyError: LocalizedError {
    case outOfDate

    var errorDescription: String? {
        "Something changed since this was prepared. Nothing was applied. Ask again and it'll use the latest."
    }
}

/// Applies chat changes to SwiftData, using the same services as the screens do.
/// `validate` runs first so a stale proposal is refused as a whole.
@MainActor
final class ChatChangeApplier {
    private let context: ModelContext
    private let session: WorkoutSessionManager
    private let alertSounds: AlertSoundService
    private let refs: ChatRefTable
    private let logOut: () -> Void

    private var exercises: [UUID: Exercise] = [:]
    private var workouts: [UUID: Workout] = [:]
    private var templates: [UUID: WorkoutTemplate] = [:]
    private var charts: [UUID: ProfileChartConfig] = [:]

    private var editedFinished: [UUID: Workout] = [:]
    private var editedExercises: [UUID: Exercise] = [:]
    private var newlyCompleted: [WorkoutSet] = []
    private var touchedActive = false

    init(
        context: ModelContext,
        session: WorkoutSessionManager,
        alertSounds: AlertSoundService,
        refs: ChatRefTable,
        logOut: @escaping () -> Void
    ) {
        self.context = context
        self.session = session
        self.alertSounds = alertSounds
        self.refs = refs
        self.logOut = logOut
    }

    // MARK: - Validate

    /// Throws unless every object the changes mention still exists and the session
    /// (workout running or not) is in the state they expect.
    func validate(_ changes: [ChatChange]) throws {
        try load()
        let entries = workouts.values.flatMap(\.exercises)
        var known = Set(exercises.keys).union(workouts.keys).union(templates.keys).union(charts.keys)
        known.formUnion(entries.map(\.id))
        known.formUnion(entries.flatMap(\.sets).map(\.id))

        var created: Set<String> = []
        var hasActive = session.activeWorkout != nil

        for change in changes {
            var needed = [change.workoutId, change.entryId, change.exerciseId, change.intoId,
                          change.templateId, change.chartId].compactMap { $0 }
            needed += change.setIds ?? []
            needed += change.items?.map(\.exerciseId) ?? []

            var new = change.sets?.map(\.id) ?? []
            switch change.op {
            case .addExercise: new.append(contentsOf: [change.entryId].compactMap { $0 })
            case .createExercise: new.append(contentsOf: [change.exerciseId].compactMap { $0 })
            case .startTemplate: new.append(contentsOf: [change.workoutId].compactMap { $0 })
            case .saveChart where isNewChart(change):
                new.append(contentsOf: [change.chartId].compactMap { $0 })
            default: break
            }
            created.formUnion(new)
            for ref in needed where !created.contains(ref) {
                guard let id = refs.id(for: ref), known.contains(id) else { throw ChatApplyError.outOfDate }
            }

            switch change.op {
            case .startTemplate:
                guard !hasActive else { throw ChatApplyError.outOfDate }
                hasActive = true
            case .finishWorkout, .discardWorkout:
                guard hasActive else { throw ChatApplyError.outOfDate }
                hasActive = false
            case .finishAndUpdateTemplate:
                guard hasActive, let templateId = session.activeWorkout?.templateId,
                      templates[templateId] != nil else { throw ChatApplyError.outOfDate }
                hasActive = false
            default: break
            }
        }
    }

    /// The backend may reuse the ref of something that has since been deleted, so a
    /// ref that resolves isn't enough to call the graph an existing one.
    private func isNewChart(_ change: ChatChange) -> Bool {
        change.chartId?.hasPrefix("n") == true && refs.id(for: change.chartId).flatMap { charts[$0] } == nil
    }

    private func load() throws {
        func index<T: PersistentModel>(_ type: T.Type, by id: KeyPath<T, UUID>) throws -> [UUID: T] {
            Dictionary(try context.fetch(FetchDescriptor<T>()).map { ($0[keyPath: id], $0) },
                       uniquingKeysWith: { first, _ in first })
        }
        exercises = try index(Exercise.self, by: \.id)
        workouts = try index(Workout.self, by: \.id)
        templates = try index(WorkoutTemplate.self, by: \.id)
        charts = try index(ProfileChartConfig.self, by: \.id)
    }

    // MARK: - Apply

    func apply(_ changes: [ChatChange]) throws {
        try validate(changes)
        do {
            for change in changes { try apply(change) }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }

        if touchedActive, session.activeWorkout != nil {
            session.refreshAfterChatEdits(newlyCompleted: newlyCompleted, context: context)
        }
        if let sync = session.syncService {
            let edited = editedFinished.values.filter { !$0.isDeleted }
            edited.forEach(sync.markWorkoutEdited)
            Task { for workout in edited { await sync.updateWorkout(workout) } }
            for exercise in editedExercises.values where !exercise.isDeleted {
                sync.syncExerciseMetadataChange(for: exercise, in: context)
            }
        }
    }

    private func apply(_ change: ChatChange) throws {
        switch change.op {
        case .addExercise:
            let workout = try workout(change)
            let entry = WorkoutExercise(exercise: try exercise(change.exerciseId), workout: workout)
            context.insert(entry)
            register(change.entryId, entry.id)
            var ordered = workout.sortedExercises.filter { $0.id != entry.id }
            ordered.insert(entry, at: index(change.position, count: ordered.count))
            renumber(ordered)
            insertSets(change, into: entry, at: nil, of: workout)

        case .removeExercise:
            let workout = try workout(change)
            let entry = try entry(change, in: workout)
            workout.exercises.removeAll { $0.id == entry.id }
            context.delete(entry)
            renumber(workout.sortedExercises)

        case .swapExercise:
            let workout = try workout(change)
            let entry = try entry(change, in: workout)
            let old = entry.sets
            entry.sets.removeAll()
            old.forEach(context.delete)
            entry.exercise = try exercise(change.exerciseId)
            insertSets(change, into: entry, at: nil, of: workout)

        case .moveExercise:
            let workout = try workout(change)
            let entry = try entry(change, in: workout)
            var ordered = workout.sortedExercises.filter { $0.id != entry.id }
            ordered.insert(entry, at: index(change.position, count: ordered.count))
            renumber(ordered)

        case .addSets:
            let workout = try workout(change)
            insertSets(change, into: try entry(change, in: workout), at: change.position, of: workout)

        case .updateSets:
            let workout = try workout(change)
            for set in try sets(change, in: workout) { update(set, with: change, in: workout) }

        case .removeSets:
            let workout = try workout(change)
            for set in try sets(change, in: workout) {
                guard let entry = set.workoutExercise else { continue }
                entry.sets.removeAll { $0.id == set.id }
                context.delete(set)
                renumber(entry.sortedSets)
            }

        case .updateWorkout:
            updateDetails(of: try workout(change), with: change)

        case .deleteWorkout:
            let workout = try find(change.workoutId, in: workouts)
            let localId = workout.id.uuidString
            workouts[workout.id] = nil
            editedFinished[workout.id] = nil
            context.delete(workout)
            try context.save()
            if let sync = session.syncService {
                sync.markWorkoutDeleted(localId: localId)
                Task { await sync.deleteWorkoutFromServer(localId: localId) }
            }

        case .startTemplate:
            session.startWorkout(from: try find(change.templateId, in: templates), context: context)
            guard let workout = session.activeWorkout else { throw ChatApplyError.outOfDate }
            workouts[workout.id] = workout
            register(change.workoutId, workout.id)

        case .finishWorkout:
            endActive { session.finishWorkout(context: context) }

        case .finishAndUpdateTemplate:
            endActive { session.finishAndUpdateTemplate(context: context) }

        case .discardWorkout:
            if let id = session.activeWorkout?.id { workouts[id] = nil }
            endActive { session.discardWorkout(context: context) }

        case .skipRest:
            session.skipRestTimer()

        case .updateTemplate:
            try updateTemplate(try find(change.templateId, in: templates), with: change)

        case .deleteTemplate:
            let template = try find(change.templateId, in: templates)
            templates[template.id] = nil
            context.delete(template)

        case .createExercise:
            guard let name = change.name, let equipment = change.equipmentType else { throw ChatApplyError.outOfDate }
            // The user may have created the same one by hand in the meantime.
            let key = Exercise.identityKey(name: name, equipmentType: equipment)
            let exercise = exercises.values.first { $0.identityKey == key } ?? {
                let new = Exercise.make(
                    name: name, equipmentType: equipment, bodyPart: change.bodyPart,
                    restSeconds: change.restSeconds, notes: change.notes)
                context.insert(new)
                exercises[new.id] = new
                return new
            }()
            register(change.exerciseId, exercise.id)

        case .updateExercise:
            try updateExercise(try exercise(change.exerciseId), with: change)

        case .mergeExercise:
            try mergeExercise(try exercise(change.exerciseId), into: try exercise(change.intoId))

        case .deleteExercise:
            let exercise = try exercise(change.exerciseId)
            exercises[exercise.id] = nil
            editedExercises[exercise.id] = nil
            finishMutation(try ExerciseManagementService.delete(
                exercise,
                workouts: Array(workouts.values),
                templates: Array(templates.values),
                charts: Array(charts.values),
                context: context
            ))

        case .saveChart:
            try saveChart(change)

        case .deleteChart:
            let chart = try find(change.chartId, in: charts)
            charts[chart.id] = nil
            context.delete(chart)

        case .setAlertSound:
            guard let sound = AlertSound.allCases.first(where: { $0.displayName == change.sound }) else {
                throw ChatApplyError.outOfDate
            }
            alertSounds.selected = sound

        case .logOut:
            try context.save()
            logOut()
        }
    }

    // MARK: - Lookups

    private func register(_ ref: String?, _ id: UUID) {
        if let ref { refs.register(ref, as: id) }
    }

    private func find<T>(_ ref: String?, in items: [UUID: T]) throws -> T {
        guard let id = refs.id(for: ref), let item = items[id] else { throw ChatApplyError.outOfDate }
        return item
    }

    private func exercise(_ ref: String?) throws -> Exercise {
        try find(ref, in: exercises)
    }

    /// The workout an edit targets, noting what needs refreshing or re-uploading after.
    private func workout(_ change: ChatChange) throws -> Workout {
        let workout = try find(change.workoutId, in: workouts)
        if workout.isInProgress {
            touchedActive = true
        } else {
            editedFinished[workout.id] = workout
        }
        return workout
    }

    private func entry(_ change: ChatChange, in workout: Workout) throws -> WorkoutExercise {
        guard let id = refs.id(for: change.entryId),
              let entry = workout.exercises.first(where: { $0.id == id }) else { throw ChatApplyError.outOfDate }
        return entry
    }

    private func sets(_ change: ChatChange, in workout: Workout) throws -> [WorkoutSet] {
        let all = Dictionary(workout.exercises.flatMap(\.sets).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return try (change.setIds ?? []).map { try find($0, in: all) }
    }

    /// 1-based position to an insertion index; nil means the end.
    private func index(_ position: Int?, count: Int) -> Int {
        guard let position else { return count }
        return min(max(position - 1, 0), count)
    }

    private func renumber(_ entries: [WorkoutExercise]) {
        for (index, entry) in entries.enumerated() { entry.order = index }
    }

    private func renumber(_ sets: [WorkoutSet]) {
        for (index, set) in sets.enumerated() { set.order = index }
    }

    // MARK: - Workouts

    private func insertSets(_ change: ChatChange, into entry: WorkoutExercise, at position: Int?, of workout: Workout) {
        var ordered = entry.sortedSets
        var at = index(position, count: ordered.count)
        for new in change.sets ?? [] {
            let set = WorkoutSet(
                weight: new.weight, reps: new.reps, distance: new.distance, seconds: new.seconds, rpe: new.rpe,
                isCompleted: new.done,
                completedAt: new.done ? completionDate(in: workout) : nil,
                workoutExercise: entry
            )
            context.insert(set)
            register(new.id, set.id)
            ordered.insert(set, at: at)
            at += 1
        }
        renumber(ordered)
    }

    private func completionDate(in workout: Workout) -> Date {
        workout.isInProgress ? .now : (workout.completedAt ?? workout.startedAt)
    }

    private func update(_ set: WorkoutSet, with change: ChatChange, in workout: Workout) {
        let values = change.values
        for field in change.fields ?? [] {
            switch field {
            case "weight": set.weight = values?.weight
            case "reps": set.reps = values?.reps
            case "distance": set.distance = values?.distance
            case "seconds": set.seconds = values?.seconds
            case "rpe": set.rpe = values?.rpe
            default: break
            }
        }
        guard let done = change.done, done != set.isCompleted else { return }
        set.isCompleted = done
        set.completedAt = done ? completionDate(in: workout) : nil
        newlyCompleted.removeAll { $0.id == set.id }
        if done, workout.isInProgress { newlyCompleted.append(set) }
    }

    private func updateDetails(of workout: Workout, with change: ChatChange) {
        if let name = change.name { workout.name = name }
        if let notes = change.notes { workout.notes = notes.isEmpty ? nil : notes }
        guard change.startedAt != nil || change.durationMinutes != nil else { return }
        if let start = change.startedAt.flatMap(ChatDates.minute.date(from:)) { workout.startedAt = start }
        if let minutes = change.durationMinutes { workout.durationSeconds = minutes * 60 }
        workout.completedAt = workout.startedAt.addingTimeInterval(TimeInterval(workout.durationSeconds ?? 0))
    }

    private func endActive(_ end: () -> Void) {
        // Pending edits must be stored before the session is torn down.
        try? context.save()
        end()
        touchedActive = false
        newlyCompleted = []
    }

    // MARK: - Templates, exercises, graphs

    private func updateTemplate(_ template: WorkoutTemplate, with change: ChatChange) throws {
        if let name = change.name { template.name = name }
        guard let items = change.items else { return }
        var remaining = template.sortedExercises
        var ordered: [TemplateExercise] = []
        for item in items {
            let exercise = try exercise(item.exerciseId)
            let entry: TemplateExercise
            // Reuse the existing row so its planned sets survive.
            if let match = remaining.firstIndex(where: { $0.exercise?.id == exercise.id }) {
                entry = remaining.remove(at: match)
            } else {
                entry = TemplateExercise(exercise: exercise, template: template)
                context.insert(entry)
            }
            entry.defaultSets = item.sets
            if let planned = item.planned { entry.setPlan(planned) }
            ordered.append(entry)
        }
        for (index, entry) in ordered.enumerated() { entry.order = index }
        let removed = Set(remaining.map(\.id))
        template.exercises.removeAll { removed.contains($0.id) }
        remaining.forEach(context.delete)
    }

    private func updateExercise(_ exercise: Exercise, with change: ChatChange) throws {
        if let name = change.name {
            finishMutation(try ExerciseManagementService.rename(
                exercise,
                to: name,
                allExercises: Array(exercises.values),
                workouts: Array(workouts.values),
                charts: Array(charts.values),
                context: context
            ))
        }
        if let notes = change.notes { exercise.notes = notes.isEmpty ? nil : notes }
        if let rest = change.restSeconds { exercise.defaultRestSeconds = rest }
        if let bodyPart = change.bodyPart { exercise.bodyPart = bodyPart }
        editedExercises[exercise.id] = exercise
        // Rest times are part of the lock screen queue.
        touchedActive = touchedActive || session.activeWorkout != nil
    }

    private func mergeExercise(_ source: Exercise, into target: Exercise) throws {
        let workouts = Array(workouts.values), templates = Array(templates.values), charts = Array(charts.values)
        let preview = ExerciseManagementService.makeMergePreview(
            source: source, target: target, workouts: workouts, templates: templates, charts: charts)
        let sourceId = source.id
        let result = try ExerciseManagementService.merge(
            source: source, into: target, preview: preview,
            workouts: workouts, templates: templates, charts: charts, context: context)
        exercises[sourceId] = nil
        editedExercises[sourceId] = nil
        finishMutation(result)
    }

    private func finishMutation(_ result: ExerciseMutationResult) {
        session.handleExerciseLibraryMutation(context: context)
        session.syncService?.syncExerciseMutation(result)
    }

    private func saveChart(_ change: ChatChange) throws {
        let exercise = try exercise(change.exerciseId)
        guard let metric = change.metric.flatMap(ChartMetric.init(rawValue:)),
              let range = change.range.flatMap(ChartRange.init(rawValue:)) else { throw ChatApplyError.outOfDate }

        let chart: ProfileChartConfig
        if let id = refs.id(for: change.chartId), let existing = charts[id] {
            chart = existing
            chart.exerciseId = exercise.id
            chart.exerciseName = exercise.name
            chart.metric = metric
            chart.range = range
        } else {
            chart = ProfileChartConfig(
                sortOrder: (charts.values.map(\.sortOrder).max() ?? -1) + 1,
                exerciseId: exercise.id, exerciseName: exercise.name, metric: metric, range: range)
            context.insert(chart)
            charts[chart.id] = chart
            register(change.chartId, chart.id)
        }
        chart.customStart = change.startDate.flatMap(ChatDates.day.date(from:))
        // Include workouts on the last day itself.
        chart.customEnd = change.endDate.flatMap(ChatDates.day.date(from:)).map { $0.addingTimeInterval(86_399) }
    }
}
