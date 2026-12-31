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

    private static func words(_ text: String) -> [BrainEvent] {
        [.text(text), .assistant([Data(#"{"type":"text","text":"x"}"#.utf8)])]
    }

    /// Her "I can't remind you at four" went back so the rest gets done, and then she said no more about it.
    @Test func aPartSheRefusedIsStillSaidWhenSheOnlyDoesTheRest() async throws {
        let coffee = try keepCoffee()
        let refusal: [BrainEvent] = Self.words("I can't remind you at four")
        let sentence = "Note the size and remind me at four"
        let (result, brain) = await run(sentence, [refusal, [use("1", "changeKeeps", Self.size)]])
        guard case let .together(records, say, _) = result else {
            Issue.record("\(result)")
            return
        }
        #expect(brain.requestsSeen.count == 2 && records.count == 1)
        #expect(say == "Size added, but not the rest: \(RoomJob.leftOut)")
        undo(records)
        let cant = use("2", "cantDo", #"{"part":"remind you at four"}"#)
        let (named, _) = await run(sentence, [refusal, [use("1", "changeKeeps", Self.size), cant]])
        guard case let .together(some, told, _) = named else {
            Issue.record("\(named)")
            return
        }
        #expect(told == "Size added, but not the rest: I can't remind you at four", "said once, in her words")
        undo(some)
        #expect(TrackedKind.field("Size", of: coffee) == nil)
    }

    @Test func aQuestionAboutTwoThingsIsAnsweredAndNeverLogged() async throws {
        let coffee = try keepCoffee()
        for sentence in ["Did I have a latte and a mocha today?", "did I have a latte and a mocha today"] {
            let (result, brain) = await run(sentence, [Self.words("I can't see that from here, open Coffee to check"),
                                                       [use("1", "logThing", Self.one)]])
            guard case .said("I can't see that from here, open Coffee to check") = result else {
                Issue.record("\(result)")
                return
            }
            #expect(brain.requestsSeen.count == 1 && store.objects(of: coffee).isEmpty)
        }
    }

    @Test func aSpokenRequestIsNoQuestionAndAQuestionWithoutItsMarkIsOne() async throws {
        for request in ["Can you make it calmer and remind me at four", "Could you please note the size and remind me at four?",
                        "Hey Tess, can you make it calmer and remind me at four", "Have Tess add a door and remind me at four",
                        "Have it sorted by name and remind me at four", "Had a latte and a mocha",
                        "Make it calmer and remind me at four"]
        {
            #expect(RoomJob.refusesPart("I can't do that", sentence: request), "\(request)")
        }
        for question in ["Can you see the fern and the orchid", "Could you tell me about the fern and the orchid",
                         "Have the fern and the orchid been watered", "Has the fern and the orchid had water",
                         "Was the fern and the orchid watered", "Were the fern and the orchid watered today",
                         "Have I watered the fern and the orchid", "Had the fern and the orchid been watered"]
        {
            #expect(!RoomJob.refusesPart("I can't see that", sentence: question), "\(question)")
        }
        // The whole way: the request's other half is done, and the question changes nothing.
        let coffee = try keepCoffee()
        let (done, _) = await run("Can you note the size and remind me at four",
                                  [Self.words("I can't remind you at four"), [use("1", "changeKeeps", Self.size)]])
        guard case let .together(records, _, _) = done else {
            Issue.record("\(done)")
            return
        }
        #expect(TrackedKind.field("Size", of: coffee) != nil)
        undo(records)
        let (answer, brain) = await run("Have the latte and the mocha been added",
                                        [Self.words("I can't see that, open Coffee to check"), [use("1", "logThing", Self.one)]])
        guard case .said = answer else {
            Issue.record("\(answer)")
            return
        }
        #expect(brain.requestsSeen.count == 1 && store.objects(of: coffee).isEmpty)
    }

    /// Core's wordings: each once ended in a watering that never happened.
    static let questions = [
        "Do the fern and the orchid need water", "Does the fern need water and light",
        "Should the fern and the orchid be watered", "Will the fern and the orchid need water",
        "Can you check whether the fern and the orchid need water", "Can you say when the fern and the orchid need water",
        "Can you look up when I watered the fern and the orchid", "Can you find out if the fern and the orchid need water",
        "Could you remember when the fern and the orchid were watered", "Tell me if the fern and the orchid need water",
        "Had the fern and the orchid been watered", "Had the fern been watered", "Did I water the fern and the orchid today?",
        "Have the fern and the orchid been watered", "Tell me if I watered the fern and had a latte",
        "Did I water the fern and add food",
    ]

    @Test func noQuestionEverWritesAnythingWhateverHerSecondAnswerIs() async throws {
        let coffee = try keepCoffee()
        let answer = "I can't see that, open Coffee to check"
        let writes = [use("1", "logThing", Self.one), use("2", "changeKeeps", Self.size),
                      use("3", "startTracking", start("Watering", "Plant"))]
        for sentence in Self.questions {
            #expect(!RoomJob.saysItHappened(sentence) && !RoomJob.saysToKeep(sentence, entry: false), "\(sentence)")
            for second in writes.map({ [$0] }) + [writes] {
                let (result, _) = await run(sentence, [Self.words(answer), second])
                guard case .said(answer) = result else {
                    Issue.record("\(sentence): \(result)")
                    continue
                }
                #expect(store.objects(of: coffee).isEmpty && TrackedKind.field("Size", of: coffee) == nil, "\(sentence)")
                #expect(TrackedKind.all(in: store).count == 1, "\(sentence)")
            }
        }
    }

    @Test func whatHeSaidHappenedOrToldHerToKeepIsStillWritten() async throws {
        let coffee = try keepCoffee()
        for sentence in ["I had a latte and remind me at four", "Can you log a latte and remind me at four",
                         "Remind me at four and add a latte", "Please mark a latte and remind me at four",
                         "Hey Tess, note a latte and remind me at four"]
        {
            let (result, _) = await run(sentence, [Self.words("I can't remind you at four"), [use("1", "logThing", Self.one)]])
            guard case let .together(records, say, _) = result else {
                Issue.record("\(sentence): \(result)")
                continue
            }
            #expect(say == "Coffee added, but not the rest: \(RoomJob.leftOut)" && store.objects(of: coffee).count == 1)
            undo(records)
        }
        // How the room looks may change; the plant he only asks about is not watered.
        let title = #"{"room":"Chart room","say":"Title, set","ops":[{"op":"add","id":"t","kind":"title","place":"title","#
            + #""props":{"text":"Coffee"}}]}"#
        let (result, _) = await run("Make the title Coffee and tell me if I need a latte",
                                    [Self.words("I can't tell that"), [use("1", "patchRoom", title), use("2", "logThing", Self.one)]])
        guard case let .together(_, say, _) = result else {
            Issue.record("\(result)")
            return
        }
        #expect(say == "Title set, but not the rest: \(RoomJob.leftOut)" && store.objects(of: coffee).isEmpty)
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
        // An id has no spaces, so this can't turn up in one by chance, as bare digits did. Written as money it would be
        // masked wherever it stood, and the check below couldn't fail.
        let amount = "2400 a month"
        func exported() throws -> String {
            try String(decoding: TesseraExport(context: store.context).encoded(), as: UTF8.self)
        }
        let (result, _) = await run("Track my coffee, and my rent of \(amount)", [[
            use("1", "startTracking", start("Coffee", "Cups")), use("2", "startTracking", start("Rent", "Amount")),
        ]])
        guard case let .together(records, _, room) = result, records.count == 2, room == "Coffee" else {
            Issue.record("\(result)")
            return
        }
        let coffee = try #require(store.classDef(named: "Coffee")), rent = try #require(store.classDef(named: "Rent"))
        #expect(!PrivateKinds.holds(coffee) && PrivateKinds.holds(rent))
        #expect(!records.contains { ($0.summary + ($0.receipt ?? "")).localizedCaseInsensitiveContains("rent") })
        let export = try exported()
        #expect(export.contains("Coffee") && !export.contains("Rent") && !export.contains(amount))
        // The same words said of something plain are in the file, so this would see them if they leaked.
        try engine.perform(StartTracking(kind: "Tea", title: "Tea", shape: .entries, fields: [],
                                         sentence: "Track my tea, \(amount)"), by: .tess)
        let withAmount = try exported()
        #expect(withAmount.contains(amount), "a leak would show")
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

    @Test func whatHappenedIsNeverLeftOutSilently() async throws {
        let coffee = try keepCoffee()
        let sentence = "Note the size of each coffee too, and I just had a large"
        let keep = use("1", "changeKeeps", Self.size)
        // Asked once, she sends only the log: both are done.
        let (both, brain) = await run(sentence, [[keep], [use("2", "logThing", Self.large)]])
        guard case let .together(records, say, _) = both else {
            Issue.record("\(both)")
            return
        }
        #expect(say == "Size added and Coffee added" && brain.requestsSeen.count == 2)
        #expect(store.objects(of: coffee).count == 1)
        undo(records)
        // Still not logged, or no whole answer the second time: the size is added and he is told.
        for second in [[keep], [BrainEvent.failed(.timeout)], [.text("I added the size")]] {
            let (told, _) = await run(sentence, [[keep], second])
            guard case let .together(records, say, _) = told else {
                Issue.record("\(told)")
                return
            }
            #expect(say == "Size added, but not the rest: nothing was logged", "\(say)")
            #expect(records.count == 1 && store.objects(of: coffee).isEmpty)
            undo(records)
        }
        // Beside something she can't do, that is said too.
        let cant = use("3", "cantDo", #"{"part":"remind you at six"}"#)
        let (said, _) = await run("I just had a large, and remind me at six", [[cant], [cant]])
        guard case .said("I can't remind you at six, and nothing was logged") = said else {
            Issue.record("\(said)")
            return
        }
    }

    @Test func onlyWhatHappenedCountsAsHappened() {
        for sentence in ["Just had an espresso", "Note the size too, and I just had a large", "Watered the fern, and remind me",
                         "I had an espresso, and start keeping my umbrellas", "Went for a run", "Ate a cookie after lunch",
                         "I\u{2019}ve just finished the blue one"] {
            #expect(RoomJob.saysItHappened(sentence), "\(sentence)")
        }
        for sentence in ["Borrowed tools, and who has them", "Films I've seen and what I'd score them", "I just want to track swims",
                         "Keep where I had each coffee, and drop the kind", "Shows I've started, and whether I finished them",
                         "Note every time I practice", "I need a list of plants", "Stop asking what kind of coffee",
                         "I started swimming, keep my swims", "Used books I buy"] {
            #expect(!RoomJob.saysItHappened(sentence), "\(sentence)")
        }
    }

    @Test func aQuestionNeverCountsAsHappened() {
        for sentence in ["Did the fern get water today?", "did the fern get water today", "Did my orchid get water this week",
                         "did I water the fern", "Did I just water the fern", "Did we have coffee yesterday",
                         "did the fern and the orchid get water", "did the fern, the orchid and the basil get water",
                         "Have I had a coffee today", "When did I last water the fern", "How many coffees have I had",
                         "how many did I have and did the fern get water", "Watered the fern today?", "I had one already?",
                         "I watered the fern, didn't I", "I had two coffees, right", "Had the fern been watered",
                         "did it rain", "Did anyone water the plants", "What was the coffee I just had", "Tess, did the fern get water",
                         "Note how many I just had", "watered the fern yet", "Did my fern die"] {
            #expect(!RoomJob.saysItHappened(sentence), "\(sentence)")
        }
        for sentence in ["Did 5 km", "Did my stretches", "Did my stretches this morning", "I did the dishes", "I just did my stretches",
                         "I just had a latte, how many is that today?", "Did the fern get water? I just had a latte",
                         "How many is that, I just had one", "Had a latte and did I water the fern"] {
            #expect(RoomJob.saysItHappened(sentence), "\(sentence)")
        }
    }

    @Test func whatHeOnlyAskedAboutIsNotSentBackToBeLogged() async {
        let (result, brain) = await run("Did the fern get water today", [[.text("I can't see that, open Plants to check"),
                                                                          .assistant([Data(#"{"type":"text","text":"x"}"#.utf8)])]])
        guard case .said = result else {
            Issue.record("\(result)")
            return
        }
        #expect(brain.requestsSeen.count == 1)
    }

    @Test func aNewKindIsNotLostWhenSheSendsOnlyTheOther() async throws {
        let coffee = try keepCoffee()
        let sentence = "Track my swims and my runs, and I just had a large"
        let swims = use("1", "startTracking", start("Swim", "Laps")), runs = use("2", "startTracking", start("Run", "Miles"))
        let log = use("3", "logThing", Self.one)
        for second in [[use("4", "startTracking", start("Run", "Miles")), log], [use("4", "startTracking", start("Swims", "Laps")), log],
                       [log]] {
            let (result, _) = await run(sentence, [[swims, runs], second])
            guard case let .together(records, _, _) = result else {
                Issue.record("\(result)")
                return
            }
            #expect(records.count == 3 && store.objects(of: coffee).count == 1)
            #expect(TrackedKind.all(in: store).count == 3)
            undo(records)
        }
        // Under another name it can't be told which of the two she left out: he is told that one is.
        let (result, _) = await run(sentence, [[swims, runs], [use("4", "startTracking", start("Lap", "Miles")), log]])
        guard case let .together(records, say, _) = result else {
            Issue.record("\(result)")
            return
        }
        #expect(records.count == 2 && say.hasSuffix(", but \(RoomJob.leftOut)"), "\(say)")
    }

    @Test func anAnswerIsNeverCutInsideAWord() async {
        let raw = BrainEvent.assistant([Data(#"{"type":"text","text":"no"}"#.utf8)])
        let long = "Say what to leave out and I will stop asking for it from then on whenever you add coffee"
        let (short, brain) = await run("How do I take something out?", [[.text(long), raw], [.text("Say stop asking the kind")]])
        guard case .said("Say stop asking the kind") = short else {
            Issue.record("\(short)")
            return
        }
        let told = String(describing: brain.requestsSeen.last?.messages.last)
        #expect(told.contains("at most 60"))
        let (twice, _) = await run("How do I take something out?", [[.text(long), raw], [.text(long)]])
        guard case let .said(line) = twice else {
            Issue.record("\(twice)")
            return
        }
        #expect(line == "Say what to leave out and I will stop asking for it from then on whenever you\u{2026}")
        #expect(line.count <= RoomJob.maxSaid)
        let exact = String(repeating: "a", count: 74) + " bbbbb"
        #expect(RoomJob.whole(exact) == exact)
    }

    @Test func whatSheCantDoIsReadSafely() {
        func part(_ json: String) -> String {
            RoomJob.part(from: Data(json.utf8))
        }
        #expect(part(#"{"part":"remind you at four."}"#) == "remind you at four")
        #expect(part(#"{"part":"I can't remind\nyou at four"}"#) == "remind you at four")
        let long = String(repeating: "so ", count: 60)
        for odd in ["{}", "", "[1]", #"{"part":7}"#, #"{"part":null}"#, #"{"part":" . "}"#, #"{"what":"x"}"#, #"{"part":"\#(long)"}"#] {
            #expect(part(odd) == "do all of that", "\(odd)")
        }
    }

    @Test func nothingGivenIsNeverSaidToBeKept() async throws {
        let coffee = try keepCoffee()
        let blank = use("1", "logThing", #"{"kind":"Coffee","thing":"","values":[{"field":"Cups","value":""}]}"#)
        let none = use("1", "logThing", #"{"kind":"Coffee","thing":"Coffee","values":[]}"#)
        for empty in [blank, none] {
            let (result, brain) = await run("Just had an espresso", [[empty], [use("2", "logThing", Self.one)]])
            guard case let .logged(records, _) = result else {
                Issue.record("\(result)")
                return
            }
            let told = String(describing: brain.requestsSeen.last?.messages.last)
            #expect(records.count == 1 && told.contains("Cups") && told.contains("one he had is 1"), "\(told)")
            #expect(store.objects(of: coffee).count == 1)
            undo(records)
            let (twice, _) = await run("Just had an espresso", [[empty], [empty]])
            guard case let .refused(refusal, _) = twice else {
                Issue.record("\(twice)")
                return
            }
            #expect(refusal.line == "Nothing added yet, say cups or kind" && store.objects(of: coffee).isEmpty)
        }
        // Left blank with a new kind, it isn't a first entry either.
        let made = try engine.perform(StartTracking(kind: "Tea", title: "Tea", shape: .entries, fields: [
            TrackedField(name: "Cups", kind: .number, reads: .total),
        ], first: [TrackedEntry(values: ["Cups": ""])]), by: .tess)
        #expect(made.output.entries.isEmpty)
    }

    @Test func aBlankNeverWipesWhatAThingHolds() async throws {
        try engine.perform(StartTracking(kind: "Plant", title: "Plants", shape: .things, fields: [
            TrackedField(name: "Last watered", kind: .date),
        ], first: [TrackedEntry(title: "Fern", values: ["Last watered": "yesterday"])]), by: .tess)
        let plant = try #require(store.classDef(named: "Plant"))
        let fern = try #require(store.objects(of: plant).first)
        let had = store.value("lastWatered", of: fern)
        let blank = use("1", "logThing", #"{"kind":"Plant","thing":"Fern","values":[{"field":"Last watered","value":""}]}"#)
        let (result, _) = await run("I watered the fern", [[blank], [blank]])
        guard case let .refused(refusal, _) = result else {
            Issue.record("\(result)")
            return
        }
        #expect(refusal.line == "Nothing changed yet, say last watered")
        #expect(had != nil && store.value("lastWatered", of: fern) == had)
    }

    @Test func aHeadacheNeedsNoMoreThanThatItHappened() async throws {
        try engine.perform(StartTracking(kind: "Headache", title: "Headaches", shape: .entries, fields: []), by: .tess)
        try engine.perform(StartTracking(kind: "Dream", title: "Dreams", shape: .entries,
                                         fields: [TrackedField(name: "About", kind: .text)]), by: .tess)
        let (ache, brain) = await run("I've got a headache",
                                      [[use("1", "logThing", #"{"kind":"Headache","thing":"","values":[]}"#)]])
        guard case .logged = ache else {
            Issue.record("\(ache)")
            return
        }
        #expect(brain.requestsSeen.count == 1)
        // One that keeps more is asked about once, then kept as it is.
        let dream = [use("2", "logThing", #"{"kind":"Dream","thing":"","values":[]}"#)]
        let (kept, twice) = await run("I had a dream", [dream, dream])
        guard case .logged = kept else {
            Issue.record("\(kept)")
            return
        }
        #expect(twice.requestsSeen.count == 2)
    }

    @Test func sheDoesNotAskWhetherToAndKeepsTheAppsWordsToHerself() async {
        let raw = BrainEvent.assistant([Data(#"{"type":"text","text":"no"}"#.utf8)])
        let (made, _) = await run("Shows I've started", [[.text("Shall I track shows for you"), raw],
                                                         [use("1", "startTracking", start("Show", "Seasons"))]])
        guard case .tracking = made else {
            Issue.record("\(made)")
            return
        }
        let (said, _) = await run("How do I take something out", [[.text("Say which field to remove"), raw],
                                                                  [.text("Say stop asking for the size")]])
        guard case .said("Say stop asking for the size") = said else {
            Issue.record("\(said)")
            return
        }
        #expect(RoomJob.whatIsWrong(with: "Open Fields to see that", sentence: "what's in my fields") == nil)
    }

    // MARK: Odd shapes: what is clear is taken, and the rest is sent back, never read as blank or empty

    private func input(_ json: String) throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: Data(json.utf8))
        return try #require(object as? [String: Any])
    }

    @Test func aClearEntryIsReadWhateverItsShape() throws {
        for values in [#"[{"field":"Cups","value":"2"}]"#, #"[{"field":"Cups","value":2}]"#, #"[{"field":"Cups","value":2.0}]"#,
                       #"{"field":"Cups","value":2}"#, #"{"Cups":2}"#, #""[{\"field\":\"Cups\",\"value\":2}]""#] {
            let action = try TessTools.logThingAction(input(#"{"kind":"Coffee","thing":null,"values":\#(values)}"#))
            #expect(action.values == ["Cups": "2"] && action.thing.isEmpty, "\(values)")
        }
        let more = try TessTools.logThingAction(input(#"{"kind":"Run","thing":7,"values":{"Miles":3.25,"Hard":true,"Hot":false,"One":1}}"#))
        #expect(more.values == ["Miles": "3.25", "Hard": "yes", "Hot": "no", "One": "1"] && more.thing == "7")
        #expect(try TessTools.logThingAction(input(#"{"kind":"Headache"}"#)).values.isEmpty, "a bare one is the engine's to judge")
        for odd in [#""values":"two cups""#, #""values":[2]"#, #""values":[["Cups",2]]"#, #""values":[{"value":2}]"#, #""values":7"#,
                    #""values":[{"field":"Cups"}]"#, #""values":[{"field":"Cups","value":[2]}]"#, #""values":{"Cups":{"is":2}}"#,
                    #""values":{"Cups":1e21}"#, #""values":{"Cups":0.00000001}"#, #""thing":["Fern"]"#, #""Cups":2"#] {
            #expect(throws: TessToolError.self, "\(odd)") {
                try TessTools.logThingAction(input(#"{"kind":"Coffee",\#(odd)}"#))
            }
        }
    }

    @Test func aNewKindIsNeverMadeWithoutTheDetailsHeNamed() throws {
        func start(_ rest: String) throws -> StartTracking {
            try TessTools.startTrackingAction(input(#"{"kind":"Tea","title":"Tea","shape":"Entries",\#(rest)}"#), sentence: nil)
        }
        for fields in [#"[{"name":"Cups","kind":"Number","reads":"Total"}]"#, #"{"name":"Cups","kind":"number","reads":"total"}"#,
                       #""[{\"name\":\"Cups\",\"kind\":\"number\",\"reads\":\"total\"}]""#] {
            let action = try start(#""fields":\#(fields),"first":{"title":"","values":{"Cups":1}}"#)
            #expect(action.fields.map(\.name) == ["Cups"] && action.fields[0].reads == .total, "\(fields)")
            #expect(action.first.map(\.values) == [["Cups": "1"]])
        }
        #expect(try start(#""fields":[]"#).fields.isEmpty, "none is an answer")
        for odd in [#""first":[]"#, #""fields":null"#, #""fields":"cups and kind""#, #""fields":["Cups"]"#, #""fields":{"Cups":"number"}"#,
                    #""fields":[{"name":"Cups"}]"#, #""fields":[{"kind":"number"}]"#, #""fields":[{"name":"Cups","kind":"amount"}]"#,
                    #""fields":[{"name":"Cups","kind":"number","reads":"sum"}]"#, #""fields":[{"name":"Kind","kind":"choice","options":{"a":1}}]"#,
                    #""fields":[],"details":["Cups"]"#, #""fields":[],"first":"one""#, #""fields":[],"first":[{"Cups":1}]"#] {
            #expect(throws: TessToolError.self, "\(odd)") { try start(odd) }
        }
    }

    @Test func whatToTakeOutIsNeverIgnored() throws {
        func keep(_ rest: String) throws -> ChangeKeeps {
            try TessTools.changeKeepsAction(input(#"{"kind":"Coffee",\#(rest)}"#), sentence: nil)
        }
        for out in [#"["Kind"]"#, #""Kind""#, #""[\"Kind\"]""#, #"["Kind",""]"#] {
            #expect(try keep(#""out":\#(out),"back":"","add":null"#).out == ["Kind"], "\(out)")
        }
        let one = try keep(#""rename":{"field":"Cups","name":"Mugs"},"back":"Size""#)
        #expect(one.rename.count == 1 && one.back == ["Size"])
        for odd in [#""out":{"Kind":true}"#, #""out":[{"name":"Kind"}]"#, #""out":[["Kind"]]"#, #""out":7"#, #""back":{"a":1}"#,
                    #""rename":{"Cups":"Mugs"}"#, #""rename":["Cups","Mugs"]"#, #""rename":[{"field":"Cups"}]"#, #""add":["Size"]"#,
                    #""add":[{"name":"Size","kind":"text"}],"remove":["Kind"]"#] {
            #expect(throws: TessToolError.self, "\(odd)") { try keep(odd) }
        }
    }

    @Test func anOddCallGoesBackWithWhatIsWrongAndHeNeverReadsThat() async throws {
        let coffee = try keepCoffee()
        let odd = use("1", "changeKeeps", #"{"kind":"Coffee","out":{"Kind":true}}"#)
        let (fixed, brain) = await run("Stop asking the kind", [[odd], [use("2", "changeKeeps", #"{"kind":"Coffee","out":["Kind"]}"#)]])
        guard case let .keeping(record, _) = fixed else {
            Issue.record("\(fixed)")
            return
        }
        let told = String(describing: brain.requestsSeen.last?.messages.last)
        #expect(told.contains("out is a list of names"), "\(told)")
        undo([record])
        let (twice, _) = await run("Stop asking the kind", [[odd], [odd]])
        guard case let .refused(refusal, _) = twice else {
            Issue.record("\(twice)")
            return
        }
        #expect(refusal.line == RoomJob.unreadOne && TrackedKind.field("Kind", of: coffee) != nil)
        // Beside one that is fine, that one is done the second time and he is told of the other.
        let log = use("3", "logThing", #"{"kind":"Coffee","values":{"Cups":1}}"#)
        let (both, _) = await run("Stop asking the kind, and I just had one", [[odd, log], [odd, log]])
        guard case let .together(records, say, _) = both else {
            Issue.record("\(both)")
            return
        }
        #expect(records.count == 1 && say == "Coffee added, but not the rest: \(RoomJob.unreadOne)", "\(say)")
        #expect(store.objects(of: coffee).count == 1)
    }

    @Test func theFixedInstructionsAreKeptForTheNextSentence() throws {
        let ask = RoomJob.request(sentence: "Had a latte", room: "Chart room", engine: engine)
        #expect(ask.cacheAfter == [CacheMark(0, .oneHour)] && ask.system.count == 1)
        let other = RoomJob.request(sentence: "Track my swims", room: "Coffee", engine: engine, now: .distantPast)
        #expect(ask.system.map(\.text) == other.system.map(\.text), "nothing of his is in the part that is kept")
        let body = try String(decoding: ClaudeBrain.body(for: ask, model: .haiku, stream: true), as: UTF8.self)
        #expect(body.components(separatedBy: "cache_control").count == 2)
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
