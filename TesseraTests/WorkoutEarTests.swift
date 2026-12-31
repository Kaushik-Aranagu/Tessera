import Foundation
@testable import Tessera
import TesseraCore
import TesseraTess
import Testing

/// His words on the full-screen workout (sheet 413), read by the phone alone. Reading never writes.
@MainActor
@Suite("Workout mode: her ear", .serialized)
struct WorkoutEarTests {
    let engine: ActionEngine
    let ear: WorkoutEar
    let bench: ObjectRecord
    let press: ObjectRecord

    init() throws {
        let store = ObjectStore(context: TesseraSchema.makeContainer(inMemory: true).mainContext)
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        let tess = TessCaptureEngine(engine: engine)
        ear = .phone(tess, unit: .kilograms)
        let workout = try store.create(#require(engine.classes[.workout]), title: "Today")
        bench = try engine.perform(
            AddExercise(workout: workout.id, exercise: #require(tess.grammar.resolveExercise("Bench Press")).id),
            by: .user
        ).output
        press = try engine.perform(
            AddExercise(workout: workout.id, exercise: #require(tess.grammar.resolveExercise("Overhead Press")).id),
            by: .user
        ).output
        try engine.perform(LogSet(entry: bench.id, weight: 80, reps: 8), by: .user)
    }

    private func moment(asked: Bool = false, finish: Bool = false) -> WorkoutEar.Moment {
        let question = WorkoutModeState.Question(options: [.init(weight: 80, reps: 8)], heard: "848", at: .now)
        return .init(liftID: bench.id.uuidString, weight: 80, reps: 8, question: asked ? question : nil,
                     isAskedYesOrNo: finish)
    }

    @Test(arguments: [
        ("80 for 8", .set(weight: 80, reps: 8, felt: nil)), ("eighty for eight", .set(weight: 80, reps: 8, felt: nil)),
        ("82.5 for 6", .set(weight: 82.5, reps: 6, felt: nil)), ("just six", .set(weight: 80, reps: 6, felt: nil)),
        ("same again", .set(weight: 80, reps: 8, felt: nil)), ("bench 80 for 8", .set(weight: 80, reps: 8, felt: nil)),
        ("80 for 8, that was hard", .set(weight: 80, reps: 8, felt: .hard)),
        ("848", .ask(options: [.init(weight: 80, reps: 8)], heard: "848")),
        ("next one 85", .next(weight: 85, reps: nil)), ("30 more seconds", .rest(seconds: 30)),
        ("that was hard", .felt(.hard)), ("skip", .skipSet), ("start", .start), ("finish the workout", .finish),
        ("undo", .undo), ("What did I do last time?", .lastTime), ("turn that up please", .nothing),
        ("call mom at 7", .nothing), ("yes", .nothing), ("um", .nothing),
    ] as [(String, WorkoutHeard)])
    func whatHeSaysIsReadAndNothingIsWritten(words: String, heard: WorkoutHeard) {
        let before = engine.history(limit: 50).count
        #expect(ear.read(words, moment()) == heard)
        #expect(engine.history(limit: 50).count == before)
    }

    @Test func aLiftIsLeftOutByItsName() {
        #expect(ear.read("skip press", moment()) == .skipLift(ids: [bench.id.uuidString, press.id.uuidString]))
        #expect(ear.read("skip overhead press", moment()) == .skipLift(ids: [press.id.uuidString]))
    }

    @Test(arguments: [
        ("yes", .yes), ("Yeah.", .yes), ("no", .no), ("Neither.", .no),
        ("80", .set(weight: 80, reps: 8, felt: nil)), ("Yes, 80 for 8.", .set(weight: 80, reps: 8, felt: nil)),
        ("yes 848", .yes), ("no, 85 for 8", .set(weight: 85, reps: 8, felt: nil)),
        ("No, 82.5 for 6.", .set(weight: 82.5, reps: 6, felt: nil)), ("85 for 6", .set(weight: 85, reps: 6, felt: nil)),
    ] as [(String, WorkoutHeard)])
    func herQuestionIsAnswered(words: String, heard: WorkoutHeard) {
        #expect(ear.read(words, moment(asked: true)) == heard)
    }

    @Test func finishingNeedsAYes() {
        #expect(ear.read("yes", moment(finish: true)) == .yes && ear.read("not yet", moment(finish: true)) == .no)
        #expect(ear.read("80 for 8", moment(finish: true)) == .nothing)
    }

    @Test func theBoardFollowsHisWords() {
        #expect(ear.soFar("85", moment()) == .init(weight: 85))
        #expect(ear.soFar("85 for", moment()) == .init(weight: 85))
        #expect(ear.soFar("85 for 6", moment()) == .init(weight: 85, reps: 6))
        #expect(ear.soFar("turn that", moment()) == .init())
    }
}
