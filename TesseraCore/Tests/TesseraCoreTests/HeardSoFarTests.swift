import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// The bar follows his words (sheet 413): the weight as soon as it is said, then the reps, and never a guess.
@MainActor
@Suite(.serialized)
struct HeardSoFarTests {
    let base: HeardSetAskTests

    init() throws {
        base = try HeardSetAskTests()
    }

    private func soFar(_ words: String, _ entry: ObjectRecord) -> TessHeardSoFar {
        base.tess.heardSoFar(words, context: base.context(entry))
    }

    @Test func theWeightComesBeforeTheReps() throws {
        let entry = try base.entry("Bench Press", last: 80)
        let digits = ["", "80", "80 for", "80 for 8"].map { soFar($0, entry) }
        #expect(digits == [TessHeardSoFar(), TessHeardSoFar(weight: 80), TessHeardSoFar(weight: 80),
                           TessHeardSoFar(weight: 80, reps: 8)])
        let words = ["eighty", "eighty five", "eighty five for", "eighty five for six"].map { soFar($0, entry) }
        #expect(words == [TessHeardSoFar(weight: 80), TessHeardSoFar(weight: 85), TessHeardSoFar(weight: 85),
                          TessHeardSoFar(weight: 85, reps: 6)])
    }

    @Test(arguments: ["8", "848", "84 8", "yes", "30 more seconds", "skip press", "call mom at 7", "300 for", "um"])
    func whatIsNotKnownIsLeftAlone(words: String) throws {
        let entry = try base.entry("Bench Press", last: 80)
        #expect(soFar(words, entry) == TessHeardSoFar())
    }

    @Test(arguments: ["just six", "Just 6.", "6 reps", "six reps"])
    func repsAloneAreReps(words: String) throws {
        let entry = try base.entry("Bench Press", last: 80)
        #expect(soFar(words, entry) == TessHeardSoFar(reps: 6))
    }

    /// The first set of a lift has only the plan to go by.
    @Test func theFirstSetGoesByThePlan() throws {
        let entry = try base.entry("Bench Press", last: nil)
        #expect(soFar("80", entry) == TessHeardSoFar())
        #expect(soFar("80 for", entry) == TessHeardSoFar(weight: 80))
        try base.engine.store.set("targetWeight", to: .mass(80), on: entry)
        #expect(soFar("80", entry) == TessHeardSoFar(weight: 80))
    }

    /// Whatever it shows for a whole set is what is logged when he stops, and looking writes nothing.
    @Test(arguments: ["80 for 8", "eighty two and a half for six", "81 for 5", "same again", "80 kg for 8", "82.5 x 6"])
    func whatIsShownIsWhatIsLogged(words: String) async throws {
        let entry = try base.entry("Bench Press", last: 80)
        let shown = soFar(words, entry)
        #expect(base.sets(entry) == ["80 x 8"])
        let capture = await base.tess.capture(words, context: base.context(entry))
        #expect(capture.records.count == 1)
        let set = try #require(entry.orderedChildren.last)
        #expect(shown.weight == base.engine.store.number("weight", of: set))
        #expect(shown.reps == base.engine.store.number("reps", of: set))
    }

    /// What he leaves out is what the board shows, the first set included; a number that could be either is asked
    /// about.
    @Test(arguments: [
        ("just six", "80 x 6"), ("six", "80 x 6"), ("6 reps", "80 x 6"), ("85 kg", "85 x 8"), ("80", nil),
        ("80 for 7", "80 x 7"),
    ] as [(String, String?)])
    func theBoardFillsInTheRest(words: String, logged: String?) async throws {
        let entry = try base.entry("Bench Press", last: nil)
        var context = base.context(entry)
        context.planned = TessHeardSoFar(weight: 80, reps: 8)
        let capture = await base.tess.capture(words, context: context)
        #expect(base.sets(entry) == (logged.map { [$0] } ?? []))
        #expect(!capture.line.isEmpty)
    }
}
