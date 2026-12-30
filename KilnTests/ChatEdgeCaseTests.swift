import SwiftData
import XCTest
@testable import Kiln

/// What the phone does when the app moved on between a proposal and the tap, plus
/// rest timer behaviour that the backend doesn't model.
@MainActor
final class ChatEdgeCaseTests: XCTestCase {
    private var world: TestWorld!

    override func setUp() async throws {
        let sets = [("s1", true), ("s2", false), ("s3", false)].map {
            ChatSet(id: $0.0, weight: 135, reps: 10, done: $0.1)
        }
        world = try TestWorld(ChatSnapshot(
            exercises: [
                .init(id: "e1", name: "Bench Press", equipmentType: .barbell, bodyPart: .chest, restSeconds: 90),
                .init(id: "e2", name: "Squat", equipmentType: .barbell, bodyPart: .legs, restSeconds: 90)
            ],
            templates: [.init(id: "t1", name: "Push", exercises: [.init(exerciseId: "e1", sets: 3)])],
            active: .init(id: "w1", name: "Push", templateId: "t1", startedAt: "2026-01-02T09:00",
                          exercises: [.init(id: "x1", exerciseId: "e1", sets: sets)]),
            workouts: [], charts: [], alertSound: "Default", restTimerRunning: false))
    }

    override func tearDown() async throws {
        world.tearDown()
        world = nil
    }

    private func tick(_ refs: String..., done: Bool = true) -> ChatChange {
        ChatChange(op: .updateSets, workoutId: "w1", setIds: refs, fields: [], done: done)
    }

    func testTickingOffOneSetStartsRestLikeATapDoes() throws {
        try world.apply([tick("s2")])
        XCTAssertTrue(world.session.restTimer.isRunning)
        XCTAssertEqual(world.session.restTimer.totalSeconds, 90)
        XCTAssertEqual(world.session.lastCompletedSetId, try world.set("s2").id)
    }

    func testCatchingUpOnSeveralSetsDoesNotStartRest() throws {
        try world.apply([tick("s2", "s3")])
        XCTAssertFalse(world.session.restTimer.isRunning)
    }

    func testLastSetOfAnExerciseDoesNotStartRest() throws {
        try world.set("s2").isCompleted = true
        try world.apply([tick("s3")])
        XCTAssertFalse(world.session.restTimer.isRunning)
    }

    func testUntickingOrRemovingTheRestingSetStopsRest() throws {
        try world.apply([tick("s2")])
        try world.apply([tick("s2", done: false)])
        XCTAssertFalse(world.session.restTimer.isRunning)

        try world.apply([tick("s2")])
        try world.apply([ChatChange(op: .removeSets, workoutId: "w1", setIds: ["s2"])])
        XCTAssertFalse(world.session.restTimer.isRunning)
    }

    func testOnlyTheMentionedValuesAreWritten() throws {
        // The user changed the reps by hand while the proposal was waiting.
        try world.set("s2").reps = 6
        try world.apply([ChatChange(op: .updateSets, workoutId: "w1", setIds: ["s2"],
                                    values: PlannedSet(weight: 145), fields: ["weight"])])
        XCTAssertEqual(try world.set("s2").weight, 145)
        XCTAssertEqual(try world.set("s2").reps, 6)
    }

    func testStaleProposalIsRefusedAsAWhole() throws {
        world.session.deleteSet(try world.set("s3"), context: world.context)
        let changes = [
            ChatChange(op: .updateSets, workoutId: "w1", setIds: ["s2"], values: PlannedSet(weight: 200), fields: ["weight"]),
            ChatChange(op: .removeSets, workoutId: "w1", setIds: ["s3"])
        ]
        XCTAssertThrowsError(try world.apply(changes))
        XCTAssertEqual(try world.set("s2").weight, 135)
    }

    func testSessionChangesNeedTheRightSession() throws {
        XCTAssertThrowsError(try world.applier().validate([ChatChange(op: .startTemplate, workoutId: "n1", templateId: "t1")]))
        XCTAssertNoThrow(try world.applier().validate([
            ChatChange(op: .finishWorkout), ChatChange(op: .startTemplate, workoutId: "n1", templateId: "t1")
        ]))
        world.session.discardWorkout(context: world.context)
        XCTAssertThrowsError(try world.applier().validate([ChatChange(op: .finishWorkout)]))
        XCTAssertThrowsError(try world.applier().validate([ChatChange(op: .discardWorkout)]))
    }

    func testFinishingAndUpdatingADeletedTemplateIsRefused() throws {
        let template = try XCTUnwrap(world.context.fetch(FetchDescriptor<WorkoutTemplate>()).first)
        world.context.delete(template)
        try world.context.save()
        XCTAssertThrowsError(try world.applier().validate([ChatChange(op: .finishAndUpdateTemplate)]))
    }

    func testANewWorkoutCanBeEditedRightAfterStartingIt() throws {
        try world.apply([
            ChatChange(op: .discardWorkout),
            ChatChange(op: .startTemplate, workoutId: "n1", templateId: "t1"),
            ChatChange(op: .addExercise, workoutId: "n1", entryId: "n2", exerciseId: "e2",
                       sets: [ChatSet(id: "n3", weight: 185, reps: 5, done: false)])
        ])
        let names = world.session.activeWorkout?.sortedExercises.compactMap { $0.exercise?.name }
        XCTAssertEqual(names, ["Bench Press", "Squat"])
    }

    func testRefOfADeletedObjectCanBeReused() throws {
        world.refs.register("n1", as: UUID())
        try world.apply([ChatChange(op: .saveChart, exerciseId: "e1", chartId: "n1",
                                    metric: "totalVolume", range: "allTime")])
        XCTAssertEqual(world.snapshot().charts.count, 1)
    }

    func testLargeHistorySnapshotIsQuick() throws {
        let bench = try XCTUnwrap(world.context.fetch(FetchDescriptor<Exercise>()).first)
        for day in 0..<600 {
            let start = Date.now.addingTimeInterval(-86_400 * Double(day + 1))
            let workout = Workout(name: "Old", startedAt: start, completedAt: start, durationSeconds: 3600, isInProgress: false)
            world.context.insert(workout)
            for order in 0..<5 {
                let entry = WorkoutExercise(order: order, exercise: bench, workout: workout)
                world.context.insert(entry)
                for n in 0..<4 {
                    world.context.insert(WorkoutSet(order: n, weight: 100, reps: 8, isCompleted: true, workoutExercise: entry))
                }
            }
        }
        try world.context.save()
        let start = Date.now
        let data = try JSONEncoder().encode(world.snapshot())
        print("LARGE SNAPSHOT \(Date.now.timeIntervalSince(start)) s, \(data.count) bytes")
        XCTAssertLessThan(Date.now.timeIntervalSince(start), 5)
    }

    func testRefsStayTheSameBetweenSnapshots() throws {
        let first = world.snapshot()
        try world.apply([ChatChange(op: .addSets, workoutId: "w1", entryId: "x1", position: 1,
                                    sets: [ChatSet(id: "n1", weight: 45, reps: 12, done: false)])])
        let second = world.snapshot()
        XCTAssertEqual(second.active?.exercises[0].sets.map(\.id), ["n1", "s1", "s2", "s3"])
        XCTAssertEqual(first.exercises, second.exercises)
    }
}
