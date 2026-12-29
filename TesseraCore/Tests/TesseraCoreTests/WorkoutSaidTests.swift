import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// What he says to the full-screen workout about the workout itself (sheet 413). Reading it changes nothing.
@MainActor
@Suite(.serialized)
struct WorkoutSaidTests {
    let base: HeardSetAskTests

    init() throws {
        base = try HeardSetAskTests()
    }

    private func said(_ words: String, _ entry: ObjectRecord) -> TessWorkoutSaid? {
        base.tess.workoutSaid(words, context: base.context(entry))
    }

    @Test(arguments: [
        ("next one 85", .next(TessHeardSoFar(weight: 85))), (
            "Next one eighty five.",
            .next(TessHeardSoFar(weight: 85))
        ),
        ("next set 85 for 6", .next(TessHeardSoFar(weight: 85, reps: 6))),
        ("next one 6 reps", .next(TessHeardSoFar(reps: 6))),
        ("30 more seconds", .rest(seconds: 30)), ("Thirty more seconds.", .rest(seconds: 30)),
        ("add 30 seconds", .rest(seconds: 30)), ("another minute", .rest(seconds: 60)),
        ("one more minute", .rest(seconds: 60)), ("30 seconds less", .rest(seconds: -30)),
        ("that was hard", .felt(.hard)), ("That felt really easy.", .felt(.easy)), ("just right", .felt(.right)),
        ("skip", .skipSet), ("skip the rest", .start), ("start", .start), ("Start now.", .start),
        ("finish", .finish), ("finish the workout", .finish), ("I’m done for today", .finish),
    ] as [(String, TessWorkoutSaid.Command)])
    func eachIsUnderstood(words: String, command: TessWorkoutSaid.Command) throws {
        let entry = try base.entry("Bench Press", last: 80)
        #expect(said(words, entry) == TessWorkoutSaid(command))
        #expect(base.sets(entry) == ["80 x 8"])
    }

    /// Sets, answers and everything else are left for the capture.
    @Test(arguments: [
        "80 for 8", "just six", "same again", "one more", "yes", "no", "undo", "848", "30 more", "30 seconds", "good",
        "that wasn't hard", "next one", "next one 500", "skip lunch", "start a timer", "call mom at 7",
        "finish the report",
        "",
    ])
    func theRestIsNotACommand(words: String) throws {
        let entry = try base.entry("Bench Press", last: 80)
        #expect(said(words, entry) == nil)
    }

    @Test func aSetAndHowItFelt() throws {
        let entry = try base.entry("Bench Press", last: 80)
        #expect(said("80 for 8, that was hard", entry) == TessWorkoutSaid(.felt(.hard), set: "80 for 8"))
        #expect(said("same again and it felt easy", entry) == TessWorkoutSaid(.felt(.easy), set: "same again"))
    }

    /// Only lifts of this workout with sets left; two that fit are both given, so the screen can ask.
    @Test func skippingALift() throws {
        let entry = try base.entry("Bench Press", last: 80)
        let workout = try #require(entry.parent)
        func add(_ name: String) throws -> ObjectRecord {
            let exercise = try #require(base.tess.grammar.resolveExercise(name))
            return try base.engine.perform(AddExercise(workout: workout.id, exercise: exercise.id), by: .user).output
        }
        let overhead = try add("Overhead Press")
        let row = try add("Barbell Row")
        #expect(said("skip rows", entry)?.command == .skipLift(entries: [row.id]))
        #expect(said("skip the overhead press", entry)?.command == .skipLift(entries: [overhead.id]))
        #expect(said("skip press", entry)?.command == .skipLift(entries: [entry.id, overhead.id]))
        #expect(said("skip deadlift", entry) == nil)
        for _ in 0 ..< 3 {
            try base.engine.perform(LogSet(entry: overhead.id, weight: 40, reps: 8), by: .user)
        }
        #expect(said("skip press", entry)?.command == .skipLift(entries: [entry.id]))
        #expect(!workout.orderedChildren.contains(where: \.isDeleted))
    }

    @Test func finishingNeedsAYes() {
        #expect(TessWorkoutSaid.isYes("Yes.") == true && TessWorkoutSaid.isYes("Not yet.") == false)
        #expect(TessWorkoutSaid.isYes("80 for 8") == nil && TessWorkoutSaid.isYes("") == nil)
    }
}
