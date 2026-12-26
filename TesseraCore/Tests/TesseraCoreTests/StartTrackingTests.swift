import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// Say what you want to track, and Tess makes it real: the kind, its typed fields, its room and its first entry in one
/// go, the next entries, and the job that hears a free sentence.
@MainActor
struct StartTrackingTests {
    let store = ObjectStore.open(inMemory: true)
    let classes: [SystemCatalog.Key: ClassDef]
    let engine: ActionEngine
    let now = Date(timeIntervalSince1970: 1_798_300_000)
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    init() throws {
        classes = try store.prepareCatalog()
        engine = ActionEngine(store: store, classes: classes)
        let (now, calendar) = (now, calendar)
        engine.now = { now }
        engine.zone = { calendar.timeZone }
    }

    var book: RoomBook {
        RoomBook(store: store, classes: classes)
    }

    var bind: RoomBind {
        var bind = RoomBind(store: store, classes: classes)
        let (now, calendar) = (now, calendar)
        bind.now = { now }
        bind.calendar = calendar
        return bind
    }

    var coffee: StartTracking {
        StartTracking(kind: "coffee", title: "Coffee", shape: .entries, fields: [
            TrackedField(name: "cups", kind: .number, unit: "cups", reads: .total),
            TrackedField(name: "Kind", kind: .choice, options: ["Flat white", "Espresso", "Filter"]),
        ], first: [TrackedEntry(title: "Flat white", values: ["cups": "2", "kind": "flat white"])],
        glyph: "cup.and.saucer", sentence: "Track my coffee, how many cups and what kind")
    }

    var plants: StartTracking {
        StartTracking(kind: "Plant", title: "Plants", shape: .things, fields: [
            TrackedField(name: "Last watered", kind: .date),
            TrackedField(name: "Water every", kind: .number, unit: "days"),
        ], first: [
            TrackedEntry(title: "Fern", values: ["Last watered": "2026-12-20", "Water every": "5"]),
            TrackedEntry(title: "Orchid", values: ["last watered": "yesterday"]),
        ], glyph: "leaf")
    }

    func refusal(_ action: some EngineAction) -> String? {
        do {
            _ = try engine.perform(action, by: .tess)
            return nil
        } catch let ActionError.invalidArguments(_, reason) {
            return reason
        } catch {
            return "\(error)"
        }
    }

    // MARK: Making it

    @Test func oneSentenceMakesTheKindItsRoomAndItsFirstEntryInOneGroup() throws {
        let made = try engine.perform(coffee, by: .tess, pending: true)
        #expect(engine.history().count == 1 && made.record.state == .pending)
        #expect(made.record.receipt == "Coffee, made")
        let kind = try #require(store.classDef(named: "Coffee"))
        let fields = (kind.ownFields ?? []).sorted { $0.sortIndex < $1.sortIndex }
        #expect(fields.map(\.key) == ["cups", "kind", "when"] && fields.map(\.kind) == [.number, .choice, .date])
        #expect(fields.first?.unit == "cups" && fields[1].enumOptions == ["Flat white", "Espresso", "Filter"])
        let entry = try #require(store.objects(of: kind).first)
        #expect(entry.title == "Flat white" && store.value("cups", of: entry) == .number(2))
        #expect(store.value("kind", of: entry) == .choice("Flat white"), "a choice is kept as he spelled it first")
        #expect(store.value("when", of: entry) == .date(engine.now()))
    }

    @Test func itsRoomIsFilledWithRealNumbersAndWaitsForNoAllow() throws {
        let made = try engine.perform(coffee, by: .tess, pending: true)
        let room = try #require(book.room(named: "Chart room"))
        #expect(room.id == made.output.room)
        let document = book.document(of: room)
        #expect(document.reach.isEmpty && !RoomReach.holds(made.record, in: store))
        let title = try #require(document.part("title"))
        #expect(title.text("text") == "Coffee")
        let number = try #require(document.part("number"))
        #expect(bind.number(for: number) == 2 && number.text("label") == "Cups so far" && number.text("unit") == nil)
        let line = try #require(document.part("line"))
        #expect(bind.fill(line.text("text") ?? "", for: line, in: document) == "Last one, Flat white")
        #expect(document.part("glyph")?.text("symbol") == "cup.and.saucer")
        #expect(RoomHistory.entries(of: "Chart room", engine: engine).map(\.note)
            == ["Track my coffee, how many cups and what kind"])
    }

    @Test func oneUndoTakesAllOfItBack() throws {
        let before = store.allClasses().count
        let objects = store.context.all(ObjectRecord.self).filter { !$0.isDeleted }.count
        let made = try engine.perform(coffee, by: .tess)
        engine.undo(made.record)
        #expect(store.context.all(ObjectRecord.self).filter { !$0.isDeleted }.count == objects)
        #expect(book.room(named: "Chart room") == nil)
        #expect(store.allClasses().count == before && store.classDef(named: "Coffee") == nil)
        #expect(refusal(coffee) == nil, "he can say it again")
    }

    @Test func thingsRankByWhatWaitedLongest() throws {
        try engine.perform(plants, by: .tess)
        let room = try #require(book.room(named: "Chart room"))
        let document = book.document(of: room)
        let row = try #require(document.part("row"))
        #expect(bind.rows(for: row).map(\.title) == ["Fern", "Orchid"])
        let line = try #require(document.part("line"))
        #expect(bind.fill(line.text("text") ?? "", for: line, in: document) == "Fern has waited longest")
        #expect(document.part("caption")?.text("text") == "Days since watered")
        #expect(document.part("doors")?.text("summary") == "waterEvery")
        let kind = try #require(store.classDef(named: "Plant"))
        let fern = try #require(store.objects(of: kind).first { $0.title == "Fern" })
        let day = try #require(store.value("lastWatered", of: fern)?.dateValue)
        #expect(calendar.component(.day, from: day) == 20, "a day he names is that day where he is")
    }

    @Test func aRoomInUseIsLeftAloneAndTheNextKindGetsItsOwn() throws {
        try engine.perform(plants, by: .tess)
        let chart = try #require(book.room(named: "Chart room"))
        let first = book.document(of: chart)
        let made = try engine.perform(coffee, by: .tess)
        #expect(made.output.roomName == "Coffee" && book.room(named: "Coffee") != nil)
        #expect(book.document(of: chart) == first)
    }

    @Test func everyStarterRoomPassesTheRoomsOwnRules() throws {
        let kinds: [FieldKind] = TrackedKind.fieldKinds
        var index = 0
        for shape in TrackedShape.allCases {
            for lead in kinds {
                for reads in TrackedField.Reads.allCases {
                    index += 1
                    let field = TrackedField(name: lead == .date ? "Last seen" : "Amount", kind: lead, unit: "mi",
                                             options: ["One", "Two"], reads: reads)
                    let action = StartTracking(kind: "Kind\(index) x", title: "Kind\(index) x", shape: shape,
                                               fields: [field])
                    #expect(refusal(action) == nil, "\(shape) \(lead) \(reads)")
                }
            }
        }
        for room in book.rooms() {
            for text in book.document(of: room).parts.compactMap({ $0.text("text") ?? $0.text("label") }) {
                #expect(!text.hasSuffix("."), "\(text)")
            }
        }
    }

    @Test func aKindOfTwoWordsBindsItsRoom() throws {
        try engine.perform(StartTracking(kind: "Board game", title: "Board games", shape: .things,
                                         fields: [TrackedField(name: "Players", kind: .number)],
                                         first: [TrackedEntry(title: "Azul", values: ["Players": "4"])]), by: .tess)
        let document = try book.document(of: #require(book.room(named: "Chart room")))
        let row = try #require(document.part("row"))
        #expect(bind.rows(for: row).map(\.title) == ["Azul"])
        #expect(RoomDocument.className(of: "Board game where players > 2") == "Board game")
    }

    // MARK: Saying no

    @Test func whatItWillNotMake() throws {
        try engine.perform(coffee, by: .tess)
        var again = coffee
        again.kind = "Coffees"
        #expect(refusal(again) == "Coffee is already here, so add to it instead")
        #expect(refusal(StartTracking(kind: "Recipe", title: "Recipes", shape: .things, fields: []))
            == "Tessera already keeps recipes")
        for walled in ["Salary", "Bills", "Headaches", "Body weight"] {
            #expect(refusal(StartTracking(kind: walled, title: walled, shape: .entries, fields: []))
                == StartTracking.wallLine, "\(walled)")
        }
        #expect(refusal(StartTracking(kind: "Password", title: "Passwords", shape: .things, fields: []))
            == StartTracking.secretLine)
        #expect(refusal(StartTracking(kind: "Film", title: "Films", shape: .things,
                                      fields: [TrackedField(name: "Price", kind: .number)])) == StartTracking.wallLine)
        #expect(!TrackedKind.isWalled("Balance board", in: store) && !TrackedKind.isWalled("Mood", in: store))
        let many = (0 ..< 9).map { TrackedField(name: "Field \($0)", kind: .text) }
        #expect(refusal(StartTracking(kind: "Tool", title: "Tools", shape: .things, fields: many)) != nil)
        #expect(refusal(StartTracking(kind: "Mood", title: "Moods", shape: .entries,
                                      fields: [TrackedField(name: "Feeling", kind: .choice, options: ["Good"])])) != nil)
        #expect(store.classDef(named: "Mood") == nil, "a refusal leaves nothing behind")
        #expect(book.rooms().count == 1)
    }

    @Test func aBadFirstValueLeavesNothingBehind() {
        var bad = coffee
        bad.first = [TrackedEntry(title: "Flat white", values: ["cups": "a few"])]
        #expect(refusal(bad) == "Cups needs a number")
        #expect(store.classDef(named: "Coffee") == nil && book.rooms().isEmpty)
    }

    @Test func aFieldNeverShadowsAWordTheRoomUses() throws {
        try engine.perform(StartTracking(kind: "Puzzle", title: "Puzzles", shape: .things, fields: [
            TrackedField(name: "Name", kind: .text), TrackedField(name: "Count", kind: .number),
            TrackedField(name: "Top", kind: .text),
        ]), by: .tess)
        let kind = try #require(store.classDef(named: "Puzzle"))
        #expect((kind.ownFields ?? []).map(\.key).sorted() == ["countValue", "topValue"])
    }

    @Test func aPluralAndItsSingularAreTheSameName() {
        for (one, many) in [("Coffee", "coffees"), ("Watch", "Watches"), ("Headache", "headaches"), ("Berry", "berries"),
                            ("Box", "boxes"), ("Glass", "glasses"), ("Film", "Films"), ("Axe", "axes")]
        {
            #expect(TrackedKind.singular(one) == TrackedKind.singular(many), "\(one)")
        }
        #expect(TrackedKind.singular("Bus") == "bus" && TrackedKind.singular("Plant") != TrackedKind.singular("Plan"))
    }

    // MARK: Values

    @Test func numbersAndDatesAreReadAsHeSaysThem() {
        for (text, value) in [("2", 2.0), ("2 cups", 2), ("1,250.5 mi", 1250.5), ("-3", -3), (".5", 0.5), ("70%", 70)] {
            #expect(TrackedKind.number(in: text) == value, "\(text)")
        }
        for text in ["", "a few", "10:30", "3/4", "1.2.3", "-"] {
            #expect(TrackedKind.number(in: text) == nil, "\(text)")
        }
        #expect(TrackedKind.date(in: "2026-02-30", now: now, calendar: calendar) == nil)
        #expect(TrackedKind.date(in: "soon", now: now, calendar: calendar) == nil)
        let eight = TrackedKind.date(in: "2026-12-26T08:00:00", now: now, calendar: calendar)
        #expect(eight.map { calendar.component(.hour, from: $0) } == 8)
    }

    // MARK: The next ones

    @Test func theNextEntryAddsAndAThingIsUpdatedByName() throws {
        try engine.perform(coffee, by: .tess)
        let added = try engine.perform(LogThing(kind: "coffees", values: ["Cups": "1 cup"]), by: .tess)
        #expect(added.output.isNew && added.record.receipt == "Coffee, added")
        let room = try #require(book.room(named: "Chart room"))
        let number = try #require(book.document(of: room).part("number"))
        #expect(bind.number(for: number) == 3)
        engine.undo(added.record)
        #expect(bind.number(for: number) == 2)

        try engine.perform(plants, by: .tess)
        let watered = try engine.perform(LogThing(kind: "Plant", thing: "the fern", values: ["Last watered": "today"]),
                                         by: .tess)
        #expect(!watered.output.isNew && watered.record.receipt == "Fern, updated")
        let kind = try #require(store.classDef(named: "Plant"))
        #expect(store.objects(of: kind).count == 2)
        let new = try engine.perform(LogThing(kind: "Plant", thing: "cactus"), by: .tess)
        #expect(new.output.isNew && new.record.receipt == "Cactus, added")
        #expect(refusal(LogThing(kind: "Plant", thing: "Fern", values: ["Height": "3"]))?.hasPrefix("Plant has no field") == true)
        #expect(refusal(LogThing(kind: "Boat")) == "You don't keep track of boat yet")
        #expect(refusal(LogThing(kind: "Recipe", thing: "Toast")) != nil, "only kinds he made")
    }

    @Test func twoThingsAlikeAskWhich() throws {
        try engine.perform(plants, by: .tess)
        try engine.perform(LogThing(kind: "Plant", thing: "Fern by the door"), by: .tess)
        try engine.perform(LogThing(kind: "Plant", thing: "Basil by the door"), by: .tess)
        #expect(refusal(LogThing(kind: "Plant", thing: "by the door", values: ["Last watered": "now"]))
            == "More than one plant like that")
        #expect(refusal(LogThing(kind: "Plant", thing: "fern", values: ["Last watered": "now"])) == nil, "the whole name wins")
    }

    @Test func everyActionReplaysFromItsArguments() throws {
        let data = try JSONEncoder().encode(coffee)
        #expect(try ActionRegistry.decode(name: "startTracking", arguments: data) is StartTracking)
        #expect(!ActionRegistry.offered.contains { ["startTracking", "logThing"].contains($0.name) })
    }
}

/// The two tools and the job: a free sentence, a scripted model, and what is on the phone after.
@MainActor
struct TrackingJobTests {
    let store = ObjectStore.open(inMemory: true)
    let engine: ActionEngine

    init() throws {
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
    }

    static let coffee = #"""
    {"kind":"Coffee","title":"Coffee","shape":"entries","glyph":"cup.and.saucer",
     "fields":[{"name":"Cups","kind":"number","unit":"","options":[],"reads":"total"}],
     "first":[{"title":"Flat white","values":[{"field":"Cups","value":"2"}]}]}
    """#

    func use(_ id: String, _ name: String, _ json: String) -> BrainEvent {
        .toolUse(id: id, name: name, input: Data(json.utf8))
    }

    func run(_ sentence: String, _ rounds: [[BrainEvent]]) async -> (RoomJob.Result, ScriptedBrain) {
        let brain = ScriptedBrain(.haiku, rounds: rounds.map { $0 + [.done(BrainUsage(), stop: "tool_use")] })
        return await (RoomJob.run(sentence: sentence, room: "Chart room", brain: brain, engine: engine), brain)
    }

    @Test func theSchemasAreStrictWithNoUnions() throws {
        for name in ["startTracking", "logThing"] {
            let tool = try #require(TessTools.tool(named: name))
            #expect(ClaudeBrain.unionCount(in: tool.input.json) == 0 && !tool.deviceOnly)
            #expect(tool.input.json["additionalProperties"] as? Bool == false)
        }
        #expect(CallConformance.unregistered.isEmpty)
    }

    @Test func aSentenceAboutSomethingNewMakesIt() async throws {
        let (result, _) = await run("Track my coffee, how many cups", [[use("1", "startTracking", Self.coffee)]])
        guard case let .tracking(record, output) = result else {
            Issue.record("\(result)")
            return
        }
        #expect(record.state == .pending && output.title == "Coffee" && output.entries.count == 1)
        #expect(record.actor == .tess)
        #expect(RoomHistory.entries(of: "Chart room", engine: engine).first?.note == "Track my coffee, how many cups")
        engine.undo(record)
        #expect(store.classDef(named: "Coffee") == nil)
    }

    @Test func aSentenceWithTwoEntriesAddsBothOrNeither() async throws {
        _ = await run("Track my coffee", [[use("1", "startTracking", Self.coffee)]])
        let one = #"{"kind":"Coffee","thing":"Espresso","values":[{"field":"Cups","value":"1"}]}"#
        let bad = #"{"kind":"Coffee","thing":"Filter","values":[{"field":"Cups","value":"lots"}]}"#
        let (result, _) = await run("Two more", [[use("1", "logThing", one), use("2", "logThing", one)]])
        guard case let .logged(records, _) = result else {
            Issue.record("\(result)")
            return
        }
        let kind = try #require(store.classDef(named: "Coffee"))
        #expect(records.count == 2 && store.objects(of: kind).count == 3)
        let (refused, brain) = await run("And two", [[use("3", "logThing", one), use("4", "logThing", bad)],
                                                     [use("5", "logThing", bad)]])
        guard case let .refused(refusal, _) = refused else {
            Issue.record("\(refused)")
            return
        }
        #expect(refusal.line == "Cups needs a number" && store.objects(of: kind).count == 3)
        let answers = brain.requestsSeen.last?.messages.last?.content.count
        #expect(answers == 2, "every call it made is answered")
    }

    @Test func aRejectionGoesBackOnceAndTheSecondTryStands() async {
        let bad = Self.coffee.replacingOccurrences(of: #""value":"2""#, with: #""value":"a couple""#)
        let (result, brain) = await run("Track my coffee", [[use("1", "startTracking", bad)],
                                                            [use("2", "startTracking", Self.coffee)]])
        #expect(brain.requestsSeen.count == 2)
        guard case .tracking = result else {
            Issue.record("\(result)")
            return
        }
    }

    @Test func aWallIsHisAnswerAndIsNeverSentBackToBeWorkedAround() async {
        let priced = Self.coffee.replacingOccurrences(of: #""name":"Cups""#, with: #""name":"Price""#)
            .replacingOccurrences(of: #""field":"Cups""#, with: #""field":"Price""#)
        let (result, brain) = await run("Track my coffee and what it costs", [[use("1", "startTracking", priced)]])
        guard case let .refused(refusal, _) = result else {
            Issue.record("\(result)")
            return
        }
        #expect(refusal.line == StartTracking.wallLine && brain.requestsSeen.count == 1)
    }

    @Test func aQuestionIsAnsweredInWordsAndABrokenStreamRunsNothing() async {
        let (said, _) = await run("What can you keep?", [[.text("Anything you want to keep an eye on")]])
        guard case .said("Anything you want to keep an eye on") = said else {
            Issue.record("\(said)")
            return
        }
        let brain = ScriptedBrain(.haiku, rounds: [[use("1", "startTracking", Self.coffee),
                                                    .failed(.offline)]])
        let result = await RoomJob.run(sentence: "Track my coffee", room: "Chart room", brain: brain, engine: engine)
        guard case .noAnswer = result else {
            Issue.record("\(result)")
            return
        }
        #expect(store.classDef(named: "Coffee") == nil)
    }

    @Test func theRequestNamesHisKindsWhatIsInThemAndTheDay() async {
        _ = await run("Track plants", [[use("1", "startTracking", #"""
        {"kind":"Plant","title":"Plants","shape":"things","glyph":"leaf",
         "fields":[{"name":"Last watered","kind":"date","unit":"","options":[],"reads":"none"}],
         "first":[{"title":"Fern","values":[]}]}
        """#)]])
        let request = RoomJob.request(sentence: "Watered the fern", room: "Chart room", engine: engine)
        guard case let .text(text)? = request.messages.first?.content.first else {
            Issue.record("no text")
            return
        }
        #expect(text.contains("- Plant:") && text.contains("lastWatered (date)") && text.contains("He has Fern"))
        #expect(text.contains("It is 20"))
        #expect(request.tools.map(\.name) == RoomJob.toolNames)
    }
}
