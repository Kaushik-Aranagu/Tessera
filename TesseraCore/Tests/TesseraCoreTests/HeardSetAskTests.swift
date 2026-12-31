import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// "Eighty for eight" heard as "848" (the voice comparison of Dec 29): she asks, and nothing is written by a guess.
@MainActor
@Suite(.serialized)
struct HeardSetAskTests {
    let engine: ActionEngine
    let tess: TessCaptureEngine
    let now = TesseraDayTests.at(10, 15, 18, 10)

    init() throws {
        let store = try ObjectStore(context: TesseraContext(url: nil))
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        tess = TessCaptureEngine(engine: engine)
    }

    /// A workout with one exercise in focus, and its last set.
    func entry(_ name: String, last: Double?, unit: MassUnit = .kilograms) throws -> ObjectRecord {
        let exercise = try #require(tess.grammar.resolveExercise(name))
        let workout = try engine.store.create(#require(engine.classes[.workout]), title: "Today")
        let entry = try engine.perform(AddExercise(workout: workout.id, exercise: exercise.id), by: .user).output
        if let last {
            try engine.perform(LogSet(entry: entry.id, weight: unit.toKilograms(last), reps: 8), by: .user)
        }
        return entry
    }

    func context(_ entry: ObjectRecord, after seconds: TimeInterval = 0) -> TessContext {
        TessContext(now: now.addingTimeInterval(seconds), calendar: TesseraDayTests.calendar, entry: entry.id,
                    process: entry.parent?.id)
    }

    func sets(_ entry: ObjectRecord) -> [String] {
        entry.orderedChildren.compactMap { set in
            guard let weight = engine.store.number("weight", of: set), let reps = engine.store.number("reps", of: set)
            else { return nil }
            return "\(TessVoice.number(weight)) x \(TessVoice.number(reps))"
        }
    }

    @Test(arguments: [
        ("847.", 80.0, "80 for 7?"), ("848", 80, "80 for 8?"), ("84 seven", 80, "80 for 7?"), ("84 8", 75, "80 for 8?"),
        ("3410", 30, "30 for 10?"), ("6412.", 60, "60 for 12?"), ("1048", 100, "100 for 8?"), ("946", 85, "90 for 6?"),
        ("82.546", 80, "82.5 for 6?"), ("82.5 4 6", 80, "82.5 for 6?"), ("80 48", 80, "80 for 8?"),
        ("80 kg 48", 80, "80 for 8?"), ("1448", 140, "140 for 8?"), ("8414", 80, "80 for 14?"), (
            "8448",
            84,
            "84 for 8?"
        ),
        ("Drop to 7410.", 100, "70 for 10?"), ("bench press 848", 80, "Bench 80 for 8?"),
        ("Log Romanian deadlift 848.", 80, "Romanian Deadlift 80 for 8?"), ("848", nil, "80 for 8?"),
    ] as [(String, Double?, String)])
    func aSetRunTogetherIsAskedAbout(said: String, last: Double?, line: String) async throws {
        let entry = try entry("Bench Press", last: last)
        let before = sets(entry)
        let asked = await tess.capture(said, context: context(entry))
        #expect(asked.line == line && asked.records.isEmpty)
        #expect(sets(entry) == before)
        #expect(TessVoice.violations(in: asked.line).isEmpty)
    }

    @Test(arguments: ["yes", "Yeah.", "80", "eighty", "80 for 8", "eighty for eight", "Yes, 80 for 8.", "yes 848"])
    func aSaidAnswerLogsIt(answer: String) async throws {
        let entry = try entry("Bench Press", last: 80)
        _ = await tess.capture("848", context: context(entry))
        let logged = await tess.capture(answer, context: context(entry, after: 5))
        #expect(logged.records.count == 1 && logged.line == "Set 2 logged. 80 × 8")
        #expect(sets(entry) == ["80 x 8", "80 x 8"] && tess.pendingHeardSet == nil)
    }

    @Test func theRightNumbersWinOverTheGuess() async throws {
        for answer in ["85 for 6", "No, 85 for 6."] {
            let fresh = try HeardSetAskTests()
            let entry = try fresh.entry("Bench Press", last: 80)
            _ = await fresh.tess.capture("848", context: fresh.context(entry))
            _ = await fresh.tess.capture(answer, context: fresh.context(entry))
            #expect(fresh.sets(entry) == ["80 x 8", "85 x 6"])
        }
    }

    @Test func noSavesNothingAndNeitherDoesSilence() async throws {
        let entry = try entry("Bench Press", last: 80)
        _ = await tess.capture("848", context: context(entry))
        #expect(await tess.capture("no", context: context(entry)).records.isEmpty && tess.pendingHeardSet == nil)
        _ = await tess.capture("848", context: context(entry))
        // A "yes" minutes later, or in another exercise, is about something else.
        #expect(await tess.capture("yes", context: context(entry, after: 90)).records.isEmpty)
        _ = await tess.capture("848", context: context(entry))
        let other = try engine.perform(AddExercise(workout: #require(entry.parent).id, exercise: #require(
            tess.grammar.resolveExercise("Barbell Row")
        ).id), by: .user).output
        #expect(await tess.capture("yes", context: context(other)).records.isEmpty)
        #expect(sets(entry) == ["80 x 8"] && sets(other).isEmpty)
    }

    @Test func aTappedNoIsASpokenNo() async throws {
        let entry = try entry("Bench Press", last: 80)
        _ = await tess.capture("848", context: context(entry))
        let first = try #require(tess.pendingHeardSet)
        let spoken = await tess.capture("no", context: context(entry))
        _ = await tess.capture("848", context: context(entry, after: 5))
        let second = try #require(tess.pendingHeardSet)
        // A tap on the one already gone leaves the new one up.
        #expect(tess.decline(first).line.isEmpty && tess.pendingHeardSet == second)
        #expect(tess.decline(second).line == spoken.line && tess.pendingHeardSet == nil)
        #expect(await tess.capture("yes", context: context(entry, after: 6)).records.isEmpty)
        #expect(sets(entry) == ["80 x 8"])
    }

    /// The screen may hold the copy its capture gave it.
    @Test func noWorksOnTheCopyInTheCapture() async throws {
        let entry = try entry("Bench Press", last: 80)
        guard case let .heardSet(ask)? = await tess.capture("848", context: context(entry)).asking else {
            Issue.record("nothing asked")
            return
        }
        #expect(!tess.decline(ask).line.isEmpty && tess.pendingHeardSet == nil)
    }

    /// The full-screen workout: the question lasts as long as the rest does, whatever else he says about it.
    @Test func inTheWorkoutTheQuestionWaits() async throws {
        let entry = try entry("Bench Press", last: 80)
        func screen(_ seconds: TimeInterval, _ entry: ObjectRecord) -> TessContext {
            var context = context(entry, after: seconds)
            context.keepsHeardSet = true
            return context
        }
        _ = await tess.capture("848", context: screen(0, entry))
        let ask = try #require(tess.pendingHeardSet)
        _ = await tess.capture("30 more seconds", context: screen(100, entry))
        #expect(tess.pendingHeardSet == ask && sets(entry) == ["80 x 8"])
        let yes = await tess.capture("yes", context: screen(240, entry))
        #expect(yes.records.count == 1 && sets(entry) == ["80 x 8", "80 x 8"] && tess.pendingHeardSet == nil)
        // Another set said takes its place.
        _ = await tess.capture("848", context: screen(300, entry))
        _ = await tess.capture("85 for 6", context: screen(310, entry))
        #expect(sets(entry).last == "85 x 6" && tess.pendingHeardSet == nil)
        // Another lift: the question isn't about that one.
        _ = await tess.capture("848", context: screen(400, entry))
        let workout = try #require(entry.parent)
        let row = try #require(tess.grammar.resolveExercise("Barbell Row"))
        let other = try engine.perform(AddExercise(workout: workout.id, exercise: row.id), by: .user).output
        let elsewhere = await tess.capture("yes", context: screen(410, other))
        #expect(elsewhere.records.isEmpty && tess.pendingHeardSet == nil)
    }

    /// 24 kg is a real dumbbell: both are offered, a bare yes asks again, the weight or a tap settles it.
    @Test func aRealWeightIsOfferedToo() async throws {
        let entry = try entry("Dumbbell Bench Press", last: 22)
        let asked = await tess.capture("2412", context: context(entry))
        let ask = try #require(tess.pendingHeardSet)
        #expect(Set(ask.options.map(\.words)) == ["20 for 12", "24 for 12"] && asked.line.contains(", or "))
        #expect(await tess.capture("yes", context: context(entry)).line == asked.line)
        #expect(sets(entry).count == 1)
        #expect(await tess.capture("twenty four", context: context(entry)).records.count == 1)
        #expect(sets(entry).last == "24 x 12")
        _ = await tess.capture("2412", context: context(entry))
        let twenty = try #require(tess.pendingHeardSet?.options.first { $0.weight == 20 })
        #expect(tess.answer(twenty, context: context(entry)).records.count == 1)
        #expect(sets(entry).last == "20 x 12")
        #expect(tess.answer(twenty, context: context(entry)).records.isEmpty, "the ask has gone")
    }

    @Test func aNamedLiftGoesToItsOwnExercise() async throws {
        let entry = try entry("Bench Press", last: 80)
        _ = await tess.capture("Romanian deadlift 946", context: context(entry))
        let logged = await tess.capture("yes", context: context(entry))
        #expect(logged.records.count == 1 && logged.line.hasPrefix("Romanian Deadlift"))
        #expect(sets(entry) == ["80 x 8"])
    }

    @Test func poundsAreHeardTheSameWay() async throws {
        TessUnits.weight = .pounds
        defer { TessUnits.weight = .kilograms }
        for (said, last, line) in [
            ("13548", 135.0, "135 for 8?"),
            ("225410", 225, "225 for 10?"),
            ("1848", 185, "180 for 8?"),
            ("14548", 135, "145 for 8?"),
        ] {
            let fresh = try HeardSetAskTests()
            let entry = try fresh.entry("Bench Press", last: last, unit: .pounds)
            #expect(await fresh.tess.capture(said, context: fresh.context(entry)).line == line)
            _ = await fresh.tess.capture("yes", context: fresh.context(entry))
            let weight = try #require(entry.orderedChildren.last
                .flatMap { fresh.engine.store.number("weight", of: $0) })
            #expect(try abs(weight - MassUnit.pounds.toKilograms(#require(Double(line.prefix { $0 != " " })))) < 0.01)
        }
    }

    /// What already reads well, or is no set at all, never meets this ask.
    @Test(arguments: [
        "80 for 8",
        "82.5 x 6",
        "8",
        "81",
        "145",
        "140",
        "same",
        "drop to 70 for 10",
        "100 5",
        "3x10",
        "4x8",
        "timer 844",
        "note bar 848",
        "call mom 848",
        "84 for 8",
        "bench 80x8",
        "squat 100 5",
        "104",
    ])
    func everythingElseIsReadAsBefore(said: String) throws {
        let entry = try entry("Bench Press", last: 80)
        if case .askHeardSet? = tess.grammar.parse(said, context: context(entry)) {
            Issue.record("asked about \(said)")
        }
    }

    @Test func outsideAWorkoutNothingIsAsked() async {
        let said = await tess.capture("848", context: TessContext(now: now, calendar: TesseraDayTests.calendar))
        #expect(tess.pendingHeardSet == nil && said.asking == nil)
    }
}
