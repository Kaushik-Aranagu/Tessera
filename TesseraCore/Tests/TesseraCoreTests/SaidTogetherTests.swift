import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// Two things in one sentence: both done under one Undo, and what isn't done is said.
extension TrackingJobTests {
    private static let size = #"{"kind":"Coffee","add":[{"name":"Size","kind":"text","unit":"","options":[],"reads":"none","word":""}],"out":[],"back":[],"rename":[]}"#
    private static let large = #"{"kind":"Coffee","thing":"","values":[{"field":"Size","value":"Large"},{"field":"Cups","value":"1"}]}"#
    private static let one = #"{"kind":"Coffee","thing":"","values":[{"field":"Cups","value":"1"}]}"#

    private func start(_ kind: String, _ field: String, first: String = "") -> String {
        """
        {"kind":"\(kind)","title":"\(kind)","shape":"entries","glyph":"","color":"","first":[\(first)],
         "fields":[{"name":"\(field)","kind":"number","unit":"","options":[],"reads":"total","word":""}]}
        """
    }

    private func keepCoffee() throws -> ClassDef {
        try engine.perform(StartTracking(kind: "Coffee", title: "Coffee", shape: .entries, fields: [
            TrackedField(name: "Cups", kind: .number, reads: .total), TrackedField(name: "Kind", kind: .text),
        ]), by: .tess)
        return try #require(store.classDef(named: "Coffee"))
    }

    private func undo(_ records: [OpRecord]) {
        for record in records.reversed() {
            engine.undo(record)
        }
    }

    @Test func aChangeAndAnEntryAreBothDoneWhateverOrderSheSentThemIn() async throws {
        let coffee = try keepCoffee()
        let (result, brain) = await run("Note the size too, and I just had a large",
                                        [[use("1", "logThing", Self.large), use("2", "changeKeeps", Self.size)]])
        guard case let .together(records, say, room) = result else {
            Issue.record("\(result)")
            return
        }
        #expect(say == "Size added and Coffee added" && room == nil && brain.requestsSeen.count == 1)
        #expect(records.count == 2 && records.allSatisfy { $0.state == .pending })
        let size = try #require(TrackedKind.field("Size", of: coffee))
        let made = try #require(store.objects(of: coffee).first)
        #expect(store.value(size.key, of: made) == .text("Large"))
        undo(records)
        #expect(store.objects(of: coffee).isEmpty && TrackedKind.field("Size", of: coffee) == nil)
    }

    @Test func whatSheCanNotDoIsSaid() async throws {
        let coffee = try keepCoffee()
        let cant = use("2", "cantDo", #"{"part":"remind you at four."}"#)
        let (result, _) = await run("Had one, remind me at four", [[use("1", "logThing", Self.one), cant]])
        guard case let .together(records, say, _) = result else {
            Issue.record("\(result)")
            return
        }
        #expect(records.count == 1 && say == "Coffee added, but not the rest: I can't remind you at four")
        #expect(store.objects(of: coffee).count == 1)
        let (only, _) = await run("Remind me at four", [[cant]])
        guard case .said("I can't remind you at four") = only else {
            Issue.record("\(only)")
            return
        }
    }

    @Test func oneThatDoesNotFitGoesBackOnceThenTheRestIsDoneAndHeIsTold() async throws {
        let coffee = try keepCoffee()
        let bad = #"{"kind":"Coffee","thing":"","values":[{"field":"Cups","value":"lots"}]}"#
        let calls = [use("1", "changeKeeps", Self.size), use("2", "logThing", bad)]
        let (result, brain) = await run("Note the size, and I had lots", [calls, calls])
        guard case let .together(records, say, _) = result else {
            Issue.record("\(result)")
            return
        }
        #expect(brain.requestsSeen.count == 2 && records.count == 1)
        #expect(say == "Size added, but not the rest: Cups needs a number")
        #expect(TrackedKind.field("Size", of: coffee) != nil && store.objects(of: coffee).isEmpty)
        undo(records)
        // Sent back, she leaves out the one that didn't fit and says nothing of it: he is told all the same.
        let (quiet, _) = await run("Note the size, and I had lots", [calls, [calls[0]]])
        guard case let .together(kept, line, _) = quiet else {
            Issue.record("\(quiet)")
            return
        }
        #expect(kept.count == 1 && line == "Size added, but not the rest: Cups needs a number")
        undo(kept)
        // Two of one sort, one left out: the same.
        let (logs, _) = await run("Had one, then lots", [[use("1", "logThing", Self.one), use("2", "logThing", bad)],
                                                         [use("3", "logThing", Self.one)]])
        guard case let .together(some, told, _) = logs else {
            Issue.record("\(logs)")
            return
        }
        #expect(some.count == 1 && told == "Coffee added, but not the rest: Cups needs a number")
    }

    @Test func aSecretBesideSomethingElseIsRefusedAndSaid() async throws {
        _ = try keepCoffee()
        let secret = start("Password", "Site")
        let (result, brain) = await run("Had one, and keep my passwords",
                                        [[use("1", "logThing", Self.one), use("2", "startTracking", secret)]])
        guard case let .together(records, say, _) = result else {
            Issue.record("\(result)")
            return
        }
        #expect(records.count == 1 && brain.requestsSeen.count == 1 && say.hasSuffix(StartTracking.secretLine))
    }

    @Test func hisRentNeverStaysInHisCoffeesHistoryNorTakesItOffHome() async throws {
        let (result, _) = await run("Track my coffee, and my rent of 2400", [[
            use("1", "startTracking", start("Coffee", "Cups")), use("2", "startTracking", start("Rent", "Amount")),
        ]])
        guard case let .together(records, _, room) = result, records.count == 2, room == "Coffee" else {
            Issue.record("\(result)")
            return
        }
        let coffee = try #require(store.classDef(named: "Coffee")), rent = try #require(store.classDef(named: "Rent"))
        #expect(!PrivateKinds.holds(coffee) && PrivateKinds.holds(rent))
        #expect(!records.contains { ($0.summary + ($0.receipt ?? "")).localizedCaseInsensitiveContains("rent") })
        let export = try String(decoding: TesseraExport(context: store.context).encoded(), as: UTF8.self)
        #expect(export.contains("Coffee") && !export.contains("Rent") && !export.contains("2400"))
        undo(records)
        #expect(store.classDef(named: "Coffee") == nil && store.classDef(named: "Rent") == nil)
    }

    @Test func anEntryGivenTwiceIsAddedOnce() async throws {
        let first = #"{"title":"","values":[{"field":"Cups","value":"1"}]}"#
        let (result, _) = await run("Track my coffee, I just had one",
                                    [[use("1", "startTracking", start("Coffee", "Cups", first: first)),
                                      use("2", "logThing", Self.one)]])
        guard case .tracking = result else {
            Issue.record("\(result)")
            return
        }
        #expect(try store.objects(of: #require(store.classDef(named: "Coffee"))).count == 1)
    }

    @Test func theLineAlwaysFitsAndAlwaysSaysNotAllWasDone() {
        var out = SaidTogether.Outcome()
        out.says = [String(repeating: "Long ", count: 20) + ", made", "Size, added"]
        #expect(out.line(limit: 80).count <= 80)
        out.refused = [String(repeating: "words ", count: 30)]
        let line = out.line(limit: 80)
        #expect(line.count <= 80 && line.contains("not the rest"))
    }

    @Test func aNameTheAppUsesInsideIsNeverCalledKept() async throws {
        for (name, better) in [("Book", "Lent book"), ("Index", "Index card"), ("Place", "Picnic place"),
                               ("List", "Guest list"), ("Move", "Dance move"), ("Agent", "Travel agent")]
        {
            #expect(store.classDef(named: name) != nil, "\(name) is one of the app's own")
            let (result, brain) = await run("Keep track of these", [[use("1", "startTracking", start(name, "Count"))],
                                                                    [use("2", "startTracking", start(better, "Count"))]])
            guard case .tracking = result else {
                Issue.record("\(name): \(result)")
                continue
            }
            #expect(store.classDef(named: better) != nil)
            let told = String(describing: brain.requestsSeen.last?.messages.last)
            #expect(told.contains("more exact") && told.contains("Index card"), "\(told)")
            // Said twice, he hears about the name, never that the app keeps it.
            let same = [use("3", "startTracking", start(name, "Count"))]
            let (refused, _) = await run("Keep track of these", [same, same])
            guard case let .refused(refusal, _) = refused else {
                Issue.record("\(name): \(refused)")
                continue
            }
            #expect(StartTracking.isNameTaken(refusal.line) && refusal.line.count <= RoomJob.maxSaid)
            #expect(!refusal.line.contains("keep"))
        }
    }

    @Test func anEmptyChangeIsToldWhereTheNameGoes() async throws {
        _ = try keepCoffee()
        let empty = #"{"kind":"Coffee","add":[],"out":[],"back":[],"rename":[]}"#
        let out = #"{"kind":"Coffee","add":[],"out":["Kind"],"back":[],"rename":[]}"#
        let (result, brain) = await run("Stop asking what kind", [[use("1", "changeKeeps", empty)],
                                                                  [use("2", "changeKeeps", out)]])
        guard case .keeping = result else {
            Issue.record("\(result)")
            return
        }
        let told = String(describing: brain.requestsSeen.last?.messages.last)
        #expect(told.contains("Kind") && told.contains("in out"), "\(told)")
    }

    @Test func aClaimNeedsNoAlready() {
        for text in ["The app keeps books you lend", "Your books are kept here", "I keep your books", "Tessera tracks loans"] {
            #expect(RoomJob.claimsWhatIsNotKept(text, in: store), "\(text)")
        }
        for text in ["I can keep track of the books you lend", "I keep track of anything you name", "Books aren't kept yet",
                     "The Deck keeps your workouts", "Money things are kept private", "You have a fern and an orchid",
                     "Say keep my books and I'll start"]
        {
            #expect(!RoomJob.claimsWhatIsNotKept(text, in: store), "\(text)")
        }
    }
}
