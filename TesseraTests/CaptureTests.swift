import Foundation
@testable import Tessera
import TesseraCore
import TesseraTess
import Testing

@MainActor
struct CaptureTests {
    let container = TesseraSchema.makeContainer(inMemory: true)
    let model: AppModel

    init() {
        model = AppModel(context: container.mainContext, launchDefaults: .testSuite())
        DemoData.prepare(model)
    }

    private func taskTitles() -> [String] {
        model.objects(of: .task).map(\.title)
    }

    @Test func aCaptureIsAGhostUntilItDries() throws {
        let id = try #require(model.capture(title: "Call mum", startsAt: AppClock.now.addingTimeInterval(3600)))
        #expect(model.isGhost(id))
        #expect(taskTitles().contains("Call mum"))
        model.commitCapture()
        #expect(!model.isGhost(id))
        #expect(model.lastCapture != nil)
        #expect(taskTitles().contains("Call mum"))
    }

    @Test func droppingAGhostWritesNothing() throws {
        _ = try #require(model.capture(title: "Call mum", startsAt: AppClock.now.addingTimeInterval(3600)))
        model.discardCapture()
        #expect(!taskTitles().contains("Call mum"))
    }

    @Test func undoReversesACommittedCapture() throws {
        _ = try #require(model.capture(title: "Call mum", startsAt: AppClock.now.addingTimeInterval(3600)))
        model.commitCapture()
        model.undoLastCapture()
        #expect(!taskTitles().contains("Call mum"))
    }

    @Test func aSetTypedInTheBarSeatsInTheLiveWorkout() async throws {
        let workout = try #require(model.tonightWorkout())
        model.startWorkout(workout)
        let session = try #require(model.session)
        let entry = try #require(session.currentEntry)
        let line = await model.ask("log bench 80x8")
        #expect(!line.isEmpty)
        let record = try #require(model.pendingCapture)
        // In live mode the grammar logs into the current exercise (LogSet); on Home it's LogExercise.
        #expect(["logSet", "logExercise"].contains(record.action))
        // A ghost until it dries: the set is there, drawn wet.
        let ghost = try #require(session.setRows(of: entry).last)
        #expect(ghost.weight == 80 && ghost.reps == 8)
        #expect(model.isGhost(ghost.id))
        model.commitCapture()
        #expect(!model.isGhost(ghost.id))
        #expect(session.lastSeated?.setID == ghost.id) // it seats like a held set: stroke, rest, undo
        #expect(session.restEndsAt != nil)
    }

    @Test func aSetTypedOnHomeStartsAWorkoutThatShowsAsRunning() async throws {
        let other = TesseraSchema.makeContainer(inMemory: true)
        let fresh = AppModel(context: other.mainContext, launchDefaults: .testSuite())
        _ = await fresh.ask("log bench 80x8")
        fresh.commitCapture()
        let session = try #require(fresh.session)
        #expect(session.entries.count == 1)
        #expect(!fresh.isWorkoutPresented)
    }

    @Test func undoAfterAMultiSetCaptureTakesBackEverySet() async throws {
        let workout = try #require(model.tonightWorkout())
        model.startWorkout(workout)
        let session = try #require(model.session)
        let entry = try #require(session.currentEntry)
        let before = session.setRows(of: entry).count
        _ = await model.ask("bench 80x8, 82.5x6")
        model.commitCapture()
        #expect(session.setRows(of: entry).count == before + 2)
        model.undoLastCapture()
        #expect(session.setRows(of: entry).count == before)
    }

    /// He says a set with no workout going, taps the next one, then takes the first back in Recent changes.
    @Test func undoingTheSaidSetKeepsTheWorkoutAndTheTappedSet() async throws {
        let fresh = AppModel(context: TesseraSchema.makeContainer(inMemory: true).mainContext,
                             launchDefaults: .testSuite())
        _ = await fresh.ask("log bench 80x8")
        let said = try #require(fresh.pendingCapture)
        fresh.commitCapture()
        let session = try #require(fresh.session)
        let entry = try #require(session.currentEntry)
        session.weight = 85
        session.logSet(source: .dial)
        try #require(session.setRows(of: entry).count == 2 && session.restEndsAt != nil)
        #expect(UndoLog.undo(said.id, engine: fresh.engine) == .putBack(line: "Put back"))
        session.refreshAfterExternalWrite()
        #expect(!session.workout.isDeleted && fresh.session === session)
        #expect(session.setRows(of: entry).map(\.weight) == [85])
    }

    enum WayBack: CaseIterable {
        case line, talk, recentChanges
    }

    /// Several things said at once, with a first set that started a workout. Undo after they dried takes the workout
    /// back whole, by any of its ways, and the next set he says starts a new one.
    @Test(arguments: WayBack.allCases) func undoOnceItDriedLeavesNoEmptyWorkout(by way: WayBack) async throws {
        let fresh = AppModel(context: TesseraSchema.makeContainer(inMemory: true).mainContext,
                             launchDefaults: .testSuite())
        _ = await fresh.ask("bench 80x8, 82.5x6")
        let said = fresh.pendingCaptures
        fresh.commitCapture()
        let started = try #require(fresh.session).workout
        fresh.isWorkoutPresented = true
        switch way {
        case .line: #expect(fresh.undoLastCapture())
        case .talk: #expect(fresh.takeBack(all: said).isEmpty)
        case .recentChanges:
            for record in said.reversed() where record.state != .undone {
                _ = UndoLog.undo(record.id, engine: fresh.engine)
            }
            fresh.touch()
        }
        #expect(started.isDeleted && fresh.session == nil && !fresh.isWorkoutPresented)
        #expect(ProcessTable(engine: fresh.engine).running() == nil)
        fresh.tidyProcesses()
        #expect(fresh.session == nil)

        _ = await fresh.ask("log bench 80x8")
        fresh.commitCapture()
        let next = try #require(fresh.session)
        #expect(try next.workout.id != started.id && next.setRows(of: #require(next.currentEntry)).count == 1)
    }

    /// The rest timer writes the workout's place after every set; that never blocks its Undo.
    @Test func aSetIsTakenBackInRecentChangesWhileItsRestRuns() throws {
        let workout = try #require(model.tonightWorkout())
        model.startWorkout(workout)
        let session = try #require(model.session)
        let entry = try #require(session.currentEntry)
        let before = session.setRows(of: entry).count
        session.logSet(source: .dial)
        try #require(session.restEndsAt != nil)
        let record = try #require(session.undoable?.record)
        #expect(UndoLog.undo(record.id, engine: model.engine) == .putBack(line: "Put back"))
        session.refreshAfterExternalWrite()
        #expect(session.setRows(of: entry).count == before && !workout.isDeleted)
    }

    /// Tess starts a workout; once a set is in, Undo of the start keeps both and doesn't say it was taken back.
    @Test(arguments: [true, false]) func aStartWithASetInItStays(dried: Bool) throws {
        let fresh = AppModel(context: TesseraSchema.makeContainer(inMemory: true).mainContext,
                             launchDefaults: .testSuite())
        let routine = try #require(fresh.object(SystemCatalog.stableID("starter.routine.pushA")))
        let started = try fresh.engine.perform(StartRoutine(routine: routine.id), by: .tess, pending: true)
        _ = fresh.land(TessCapture(records: [started.record], line: "", source: .claude))
        if dried {
            fresh.commitCapture()
        }
        let entry = try #require(started.output.orderedChildren.first)
        try fresh.engine.perform(LogSet(entry: entry.id, weight: 80, reps: 8), by: .user)
        #expect(!(dried ? fresh.undoLastCapture() : fresh.discardCapture()))
        #expect(started.record.state == .committed && !started.output.isDeleted)
        #expect(entry.orderedChildren.contains { !$0.isDeleted })
    }

    /// The same start through a talk's one Undo, and beside something that does go.
    @Test func aTalksUndoSaysWhyTheStartStays() throws {
        let fresh = AppModel(context: TesseraSchema.makeContainer(inMemory: true).mainContext,
                             launchDefaults: .testSuite())
        let routine = try #require(fresh.object(SystemCatalog.stableID("starter.routine.pushA")))
        let started = try fresh.engine.perform(StartRoutine(routine: routine.id), by: .tess, pending: true)
        let entry = try #require(started.output.orderedChildren.first)
        try fresh.engine.perform(LogSet(entry: entry.id, weight: 80, reps: 8), by: .user)
        let only = [started.record]
        let left = fresh.takeBack(all: only)
        #expect(left.map(\.id) == [started.record.id])
        #expect(UndoCopy.takenBack(who: nil, records: only, left: left) == UndoCopy.stays)
        #expect(started.record.state == .committed && !started.output.isDeleted)

        let next = try fresh.engine.perform(LogSet(entry: entry.id, weight: 85, reps: 8), by: .tess)
        let both = only + [next.record]
        let kept = fresh.takeBack(all: both)
        #expect(next.record.state == .undone && kept.map(\.id) == [started.record.id])
        #expect(UndoCopy.takenBack(who: nil, records: both, left: kept) != UndoCopy.stays)
    }
}
