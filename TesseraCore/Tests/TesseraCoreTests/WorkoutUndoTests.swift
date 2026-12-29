import Foundation
@testable import TesseraCore
import Testing

/// Undo inside a workout: it takes back what that one change logged, never what was logged after it.
@MainActor
struct WorkoutUndoTests {
    let store = ObjectStore.open(inMemory: true)
    let engine: ActionEngine
    let bench: ClassDef
    let row: ClassDef

    init() throws {
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        let pushA = try #require(store.object(id: SystemCatalog.stableID("starter.routine.pushA")))
        bench = try #require(store.linkedClass("exercise", of: pushA.orderedChildren[0]))
        row = try #require(store.linkedClass("exercise", of: pushA.orderedChildren[1]))
    }

    /// Said, or from Siri: starts the workout when none is going.
    private func say(_ exercise: ClassDef, _ weight: Double) throws -> OpRecord {
        try engine.perform(LogExercise(exercise: exercise.id, weight: weight, reps: 8), by: .tess).record
    }

    private func tap(_ weight: Double, in entry: ObjectRecord) throws -> OpRecord {
        try engine.perform(LogSet(entry: entry.id, weight: weight, reps: 8), by: .user).record
    }

    private var workouts: [ObjectRecord] {
        store.objects(of: engine.classes[.workout]!).filter { !$0.isDeleted }
    }

    private var weights: [Double] {
        store.objects(of: engine.classes[.set]!).filter { !$0.isDeleted && !($0.parent?.isDeleted ?? true) }
            .compactMap { store.number("weight", of: $0) }.sorted()
    }

    private var process: ProcessSnapshot? {
        ProcessTable(engine: engine).running()
    }

    /// As `WorkoutSession.persistRest` does, straight on the store.
    private func rest(after record: OpRecord) throws {
        let process = try #require(process)
        let workout = try #require(workouts.first)
        let set = try #require(record.objectIDs
            .first { store.object(id: $0)?.classDef?.id == engine.classes[.set]?.id })
        var point = WorkoutProgress(of: workout, ledger: TrainingLedger(store: store, classes: engine.classes))
            .resumePoint
        point.extras = ["restEndsAt": "800000000.0", "restTotal": "120.0", "restAfterSet": set.uuidString]
        try store.set("resumePoint", to: point.encoded.map(FieldValue.text), on: process.object)
    }

    @Test func undoingTheSetThatStartedAWorkoutKeepsWhatCameAfter() throws {
        let first = try say(bench, 80)
        _ = try say(row, 60)
        #expect(engine.undo(first) == .applied)
        #expect(workouts.count == 1 && weights == [60] && process != nil)
        #expect(try #require(workouts.first).orderedChildren.count == 1, "the bench goes, nothing else")
        #expect(try store.value("startedAt", of: #require(workouts.first)) != nil)
    }

    @Test func aSetTappedAfterASaidOneStays() throws {
        let first = try say(bench, 80)
        _ = try tap(82.5, in: workouts[0].orderedChildren[0])
        #expect(engine.undo(first) == .applied)
        #expect(weights == [82.5] && workouts.count == 1)
        #expect(engine.redo(first) != .nothingToDo && weights == [80, 82.5])
    }

    @Test func undoingTheStartIsRefusedOnceSetsAreIn() throws {
        let start = try engine.perform(
            StartRoutine(routine: SystemCatalog.stableID("starter.routine.pushA")),
            by: .user
        )
        _ = try tap(80, in: start.output.orderedChildren[0])
        #expect(UndoLog.undo(start.record.id, engine: engine) == .blocked(line: "Can't put that back"))
        #expect(weights == [80] && start.record.state == .committed)
        #expect(start.output.orderedChildren.count { !$0.isDeleted } > 1)
        _ = engine.undoLatest(action: LogSet.descriptor.name)
        #expect(UndoLog.undo(start.record.id, engine: engine) == .putBack(line: "Put back"))
        #expect(workouts.isEmpty && process == nil)
    }

    @Test(arguments: [true, false]) func undoneOneByOneInAnyOrderNothingIsLeft(sameLift: Bool) throws {
        let first = try say(bench, 80)
        let second = try say(sameLift ? bench : row, 60)
        engine.undo(first)
        #expect(engine.undo(second) == .applied)
        #expect(workouts.isEmpty && weights.isEmpty && process == nil)
        // Brought back, the set has its workout.
        engine.redo(second)
        #expect(weights == [60] && workouts.count == 1 && process != nil)
    }

    @Test(arguments: [true, false]) func theRestTimerNeverBlocksUndo(started: Bool) throws {
        if !started {
            _ = try say(bench, 70)
        }
        let before = weights
        let place = process?.resumePoint
        let said = try say(bench, 80)
        try rest(after: said)
        #expect(UndoLog.undo(said.id, engine: engine) == .putBack(line: "Put back"))
        #expect(weights == before && process?.resumePoint == place)
        #expect(workouts.count == (started ? 0 : 1))
    }

    @Test func aRestAfterASetThatStaysGoesOn() throws {
        _ = try say(bench, 70)
        let first = try say(bench, 80)
        try rest(after: say(bench, 85))
        #expect(UndoLog.undo(first.id, engine: engine) == .putBack(line: "Put back"))
        #expect(weights == [70, 85] && process?.resumePoint?.extras["restTotal"] == "120.0")
    }

    /// A lift said into a workout already going, then tapped into: only the said set goes.
    @Test func aSaidLiftTappedIntoKeepsTheTappedSets() throws {
        _ = try say(bench, 80)
        let said = try say(row, 60)
        let entry = try #require(workouts.first?.orderedChildren.last)
        try rest(after: tap(62.5, in: entry))
        #expect(UndoLog.undo(said.id, engine: engine) == .putBack(line: "Put back"))
        #expect(weights == [62.5, 80] && !entry.isDeleted && process?.resumePoint?.extras["restTotal"] == "120.0")
    }

    @Test func aFinishedWorkoutKeepsTheRestToo() throws {
        let first = try say(bench, 80)
        _ = try say(row, 60)
        let workout = try #require(workouts.first)
        try engine.perform(FinishWorkout(workout: workout.id), by: .user)
        #expect(engine.undo(first) == .applied)
        #expect(weights == [60] && !workout.isDeleted && store.value("endedAt", of: workout) != nil && process == nil)
    }

    /// Where he left off is his when that is what he changes: undoing it puts it back, or says it can't.
    @Test func aPlaceHeMovedIsStillHis() throws {
        _ = try say(bench, 80)
        let process = try #require(process)
        let save = try engine.perform(SaveContext(process: process.object.id, resumePoint: ResumePoint(index: 7)),
                                      by: .user)
        engine.undo(save.record)
        #expect(self.process?.resumePoint == process.resumePoint)
        engine.redo(save.record)
        try engine.perform(SaveContext(process: process.object.id, resumePoint: ResumePoint(index: 9)), by: .user)
        #expect(UndoLog.undo(save.record.id, engine: engine) == .blocked(line: "Can't put that back"))
        #expect(self.process?.resumePoint?.index == 9)
    }

    /// "Undo" said twice takes the start back only when nothing is left in it.
    @Test func theLatestUndoNeverTakesAStartWithSets() throws {
        let start = try engine.perform(
            StartRoutine(routine: SystemCatalog.stableID("starter.routine.pushA")),
            by: .tess
        )
        _ = try tap(80, in: start.output.orderedChildren[0])
        #expect(engine.undoLatest(by: .tess) == nil && weights == [80] && start.record.state == .committed)
    }
}
