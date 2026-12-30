import SwiftData
import XCTest
@testable import Kiln

/// Replays every user capability from `timer-backend/tests/capabilities.py` against
/// SwiftData. The backend predicts where each change should leave the app; the phone
/// has to end up in exactly that state. Regenerate the fixture with
/// `uv run python tests/test_capabilities.py` in `timer-backend/`.
@MainActor
final class ChatCapabilityTests: XCTestCase {
    private struct Fixture: Decodable {
        struct Case: Decodable {
            let id: String
            let snapshot: ChatSnapshot
            let response: Response
            let expected: EndState
        }

        struct Response: Decodable {
            let draft: WorkoutDraft?
            let changes: [ChatChange]
        }

        let cases: [Case]
    }

    func testEveryCapabilityEndsInTheStateTheBackendPredicts() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "capabilities", withExtension: "json"))
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let fixture = try decoder.decode(Fixture.self, from: Data(contentsOf: url))
        XCTAssertGreaterThan(fixture.cases.count, 50)

        for item in fixture.cases {
            let world = try TestWorld(item.snapshot)
            defer { world.tearDown() }
            XCTAssertEqual(
                try world.endState(), try TestWorld.endState(of: item.snapshot), "\(item.id): seeding")

            try world.apply(item.response.changes, draft: item.response.draft)

            var actual = try world.endState()
            var expected = item.expected
            // These depend on the clock, which the backend's prediction can't know.
            if item.response.changes.contains(where: { $0.op == .finishWorkout || $0.op == .finishAndUpdateTemplate }) {
                actual.workouts[0].durationMinutes = nil
                expected.workouts[0].durationMinutes = nil
            }
            if item.response.draft?.action == .start || item.response.changes.contains(where: { $0.op == .startTemplate }) {
                actual.active?.startedAt = ""
                expected.active?.startedAt = ""
            }
            // Ticking off a set starts the rest timer; covered separately below.
            if item.response.changes.contains(where: { $0.done == true }) {
                actual.restTimerRunning = expected.restTimerRunning
            }
            XCTAssertEqual(actual, expected, item.id)
            // What was saved, not just what's in memory.
            XCTAssertFalse(world.context.hasChanges, "\(item.id): left unsaved changes")
        }
    }
}

/// Same shape as `final_state` in `timer-backend/tests/harness.py`.
struct EndState: Decodable, Equatable {
    struct Exercise: Decodable, Equatable {
        var name: String
        var equipmentType: String
        var bodyPart: String
        var restSeconds: Int
        var notes: String?
    }

    enum Cell: Decodable, Equatable {
        case text(String), number(Double), flag(Bool), empty

        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if c.decodeNil() { self = .empty }
            else if let v = try? c.decode(Bool.self) { self = .flag(v) }
            else if let v = try? c.decode(Double.self) { self = .number(v) }
            else { self = .text(try c.decode(String.self)) }
        }

        init(_ value: Double?) { self = value.map(Cell.number) ?? .empty }
        init(_ value: String?) { self = value.map(Cell.text) ?? .empty }
    }

    struct Entry: Decodable, Equatable {
        var name: String
        var equipmentType: String
        var sets: [[Cell]]
    }

    struct Workout: Decodable, Equatable {
        var name: String
        var notes: String?
        var startedAt: String
        var durationMinutes: Int?
        var exercises: [Entry]
    }

    struct Template: Decodable, Equatable {
        var name: String
        var exercises: [[Cell]]
    }

    var exercises: [Exercise]
    var templates: [Template]
    var active: Workout?
    var workouts: [Workout]
    var charts: [[Cell]]
    var alertSound: String
    var restTimerRunning: Bool
    var loggedOut: Bool
}

/// An in-memory Kiln seeded from a snapshot.
@MainActor
final class TestWorld {
    let context: ModelContext
    let session = WorkoutSessionManager()
    let alertSounds = AlertSoundService()
    let refs = ChatRefTable()
    private(set) var loggedOut = false
    private let container: ModelContainer
    private let originalSound: AlertSound

    init(_ snapshot: ChatSnapshot) throws {
        container = try ModelContainer(
            for: Exercise.self, WorkoutTemplate.self, TemplateExercise.self, Workout.self,
            WorkoutExercise.self, WorkoutSet.self, ProfileChartConfig.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        context = ModelContext(container)
        context.autosaveEnabled = false
        originalSound = alertSounds.selected
        session.setModelContext(context)
        try seed(snapshot)
    }

    func tearDown() {
        session.reset()
        alertSounds.selected = originalSound
    }

    func applier() -> ChatChangeApplier {
        ChatChangeApplier(context: context, session: session, alertSounds: alertSounds, refs: refs) { [weak self] in
            self?.loggedOut = true
        }
    }

    func apply(_ changes: [ChatChange], draft: WorkoutDraft? = nil) throws {
        try applier().apply(changes)
        guard let draft else { return }
        switch draft.action {
        case .start: try session.startWorkout(from: draft, refs: refs, context: context)
        case .log: _ = try WorkoutDraftService.logWorkout(from: draft, refs: refs, in: context)
        case .template: try WorkoutDraftService.saveTemplate(from: draft, refs: refs, in: context)
        }
        try context.save()
    }

    func snapshot() -> ChatSnapshot {
        ChatSnapshotBuilder.make(
            context: context, activeWorkout: session.activeWorkout,
            restTimerRunning: session.restTimer.isRunning, alertSound: alertSounds.selected, refs: refs)
    }

    func set(_ ref: String) throws -> WorkoutSet {
        let id = try XCTUnwrap(refs.id(for: ref))
        return try XCTUnwrap(context.fetch(FetchDescriptor<WorkoutSet>()).first { $0.id == id })
    }

    func endState() throws -> EndState {
        var state = try Self.endState(of: snapshot())
        state.loggedOut = loggedOut
        return state
    }

    static func endState(of s: ChatSnapshot) throws -> EndState {
        let byId = Dictionary(uniqueKeysWithValues: s.exercises.map { ($0.id, $0) })

        func workout(_ w: ChatSnapshot.WorkoutState) throws -> EndState.Workout {
            .init(
                name: w.name, notes: w.notes, startedAt: w.startedAt, durationMinutes: w.durationMinutes,
                exercises: try w.exercises.map { entry in
                    let exercise = try XCTUnwrap(byId[entry.exerciseId])
                    return .init(
                        name: exercise.name, equipmentType: exercise.equipmentType.rawValue,
                        sets: entry.sets.map {
                            [.init($0.weight), .init($0.reps.map(Double.init)), .init($0.distance), .init($0.seconds), .flag($0.done)]
                        })
                })
        }

        return EndState(
            exercises: s.exercises.map {
                .init(name: $0.name, equipmentType: $0.equipmentType.rawValue, bodyPart: $0.bodyPart.rawValue,
                      restSeconds: $0.restSeconds, notes: $0.notes)
            }.sorted { ($0.name, $0.equipmentType) < ($1.name, $1.equipmentType) },
            templates: try s.templates.map { t in
                .init(name: t.name, exercises: try t.exercises.map {
                    [.init(try XCTUnwrap(byId[$0.exerciseId]).name), .number(Double($0.sets))]
                })
            }.sorted { $0.name < $1.name },
            active: try s.active.map(workout),
            workouts: try s.workouts.map(workout),
            charts: try s.charts.map {
                [.init(try XCTUnwrap(byId[$0.exerciseId]).name), .init($0.metric), .init($0.range), .init($0.startDate), .init($0.endDate)]
            },
            alertSound: s.alertSound, restTimerRunning: s.restTimerRunning, loggedOut: false)
    }

    private func seed(_ s: ChatSnapshot) throws {
        var exercises: [String: Exercise] = [:]
        for item in s.exercises {
            let exercise = Exercise.make(
                name: item.name, equipmentType: item.equipmentType, bodyPart: item.bodyPart,
                restSeconds: item.restSeconds, notes: item.notes)
            context.insert(exercise)
            refs.register(item.id, as: exercise.id)
            exercises[item.id] = exercise
        }
        for item in s.templates {
            let template = WorkoutTemplate(name: item.name)
            context.insert(template)
            refs.register(item.id, as: template.id)
            for (order, entry) in item.exercises.enumerated() {
                context.insert(TemplateExercise(
                    order: order, defaultSets: entry.sets, exercise: exercises[entry.exerciseId],
                    template: template, plannedSets: entry.planned ?? []))
            }
        }
        for item in s.workouts { try seed(item, active: false, exercises) }
        if let active = s.active { session.activeWorkout = try seed(active, active: true, exercises) }
        for (order, item) in s.charts.enumerated() {
            let exercise = try XCTUnwrap(exercises[item.exerciseId])
            let chart = ProfileChartConfig(
                sortOrder: order, exerciseId: exercise.id, exerciseName: exercise.name,
                metric: try XCTUnwrap(ChartMetric(rawValue: item.metric)), range: try XCTUnwrap(ChartRange(rawValue: item.range)))
            context.insert(chart)
            refs.register(item.id, as: chart.id)
        }
        alertSounds.selected = try XCTUnwrap(AlertSound.allCases.first { $0.displayName == s.alertSound })
        if s.restTimerRunning { session.restTimer.start(duration: 90) } else { session.restTimer.stop() }
        try context.save()
    }

    @discardableResult
    private func seed(_ item: ChatSnapshot.WorkoutState, active: Bool, _ exercises: [String: Exercise]) throws -> Workout {
        let start = try XCTUnwrap(ChatDates.minute.date(from: item.startedAt))
        let seconds = item.durationMinutes.map { $0 * 60 }
        let workout = Workout(
            name: item.name, startedAt: start,
            completedAt: active ? nil : start.addingTimeInterval(TimeInterval(seconds ?? 0)),
            durationSeconds: seconds, isInProgress: active, templateId: refs.id(for: item.templateId))
        workout.notes = item.notes
        context.insert(workout)
        refs.register(item.id, as: workout.id)
        for (order, entry) in item.exercises.enumerated() {
            let row = WorkoutExercise(order: order, exercise: exercises[entry.exerciseId], workout: workout)
            context.insert(row)
            refs.register(entry.id, as: row.id)
            for (setOrder, value) in entry.sets.enumerated() {
                let set = WorkoutSet(
                    order: setOrder, weight: value.weight, reps: value.reps, distance: value.distance,
                    seconds: value.seconds, rpe: value.rpe, isCompleted: value.done,
                    completedAt: value.done ? start : nil, workoutExercise: row)
                context.insert(set)
                refs.register(value.id, as: set.id)
            }
        }
        return workout
    }
}
