import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// Undo of sets that were kept. The live workout writes its rest on the process after a set, over what the set wrote:
/// that is never something Undo "couldn't take back".
@MainActor
@Suite(.serialized)
struct TakeBackKeptTests {
    let engine: ActionEngine
    let store: ObjectStore

    init() throws {
        store = try ObjectStore(context: TesseraContext(url: nil))
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
    }

    private func log(_ name: String, _ weight: Double) throws -> OpRecord {
        let exercise = try #require(TessGrammar(store: store, classes: engine.classes).resolveExercise(name))
        return try engine.perform(LogExercise(exercise: exercise.id, weight: weight, reps: 8), by: .tess).record
    }

    private var process: ObjectRecord? {
        ProcessTable(engine: engine).running()?.object
    }

    /// As `WorkoutSession.persistRest` does, straight on the store.
    private func rest(after record: OpRecord) throws {
        let process = try #require(process)
        let workout = try #require(store.linkedObjects("subject", of: process).first)
        let setClass = try #require(engine.classes[.set])
        let set = try #require(record.objectIDs.first { store.object(id: $0)?.classDef?.id == setClass.id })
        var point = WorkoutProgress(of: workout, ledger: TrainingLedger(store: store, classes: engine.classes))
            .resumePoint
        point.extras = ["restEndsAt": "800000000.0", "restTotal": "120.0", "restAfterSet": set.uuidString]
        try store.set("resumePoint", to: point.encoded.map(FieldValue.text), on: process)
    }

    private func things() -> [String] {
        store.context.all(ObjectRecord.self).filter { !$0.isDeleted }
            .map { "\($0.classDef?.name ?? "?"): \($0.title)" }.sorted()
    }

    private func place() -> ResumePoint? {
        process.flatMap { ProcessSnapshot($0, store: store).resumePoint }
    }

    @Test func setsThatStartedTheWorkoutGoWhole() throws {
        let before = things()
        let done = try [log("Bench Press", 80), log("Back Squat", 100)]
        try rest(after: done[1])
        #expect(engine.takeBack(all: done).isEmpty)
        #expect(things() == before && process == nil)
    }

    @Test func aWorkoutAlreadyGoingIsBackWhereItWas() throws {
        _ = try log("Bench Press", 70)
        let before = things()
        let (place, step) = try (self.place(), store.value("nextStep", of: #require(process)))
        let done = try [log("Bench Press", 80), log("Back Squat", 100)]
        try rest(after: done[1])
        #expect(engine.takeBack(all: done).isEmpty)
        #expect(things() == before)
        #expect(self.place() == place, "the next set, and no rest after a set that has gone")
        #expect(try store.value("nextStep", of: #require(process)) == step)
    }

    @Test func aRestAfterASetThatStaysGoesOn() throws {
        _ = try log("Bench Press", 70)
        let first = try log("Bench Press", 80)
        let second = try log("Bench Press", 85)
        try rest(after: second)
        #expect(engine.takeBack(all: [first]).isEmpty)
        #expect(place()?.extras["restTotal"] == "120.0")
    }

    @Test func aSetChangedSinceIsStillSaid() throws {
        let made = try engine.perform(CreateTask(title: "Stretch"), by: .tess).record
        let task = try #require(made.objectIDs.first.flatMap { store.object(id: $0) })
        let renamed = try engine.perform(RenameObject(object: task.id, title: "Stretch well"), by: .tess).record
        try engine.perform(RenameObject(object: task.id, title: "Swim"), by: .user)
        #expect(engine.takeBack(all: [renamed]).map(\.id) == [renamed.id], "his own later words stay, and he is told")
        #expect(task.title == "Swim")
    }

    /// The first set also started the workout: it goes, and what was logged since stays with its workout.
    @Test func aSetThatStartedTheWorkoutGoesAlone() throws {
        let first = try log("Bench Press", 80)
        let second = try log("Back Squat", 100)
        #expect(engine.takeBack(all: [first]).isEmpty)
        let setClass = try #require(engine.classes[.set])
        func sets(_ record: OpRecord) -> [ObjectRecord] {
            record.objectIDs.compactMap { store.object(id: $0) }.filter { $0.classDef?.id == setClass.id }
        }
        let kept = sets(second)
        let gone = sets(first)
        #expect(kept.count == 1 && kept.first?.isDeleted == false && kept.first?.parent?.parent?.isDeleted == false)
        #expect(gone.count == 1 && gone.first?.isDeleted == true)
        #expect(process != nil && place()?.focus != nil)
    }
}
