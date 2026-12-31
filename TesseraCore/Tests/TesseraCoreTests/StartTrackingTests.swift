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
        let room = try #require(book.room(named: "Coffee"))
        #expect(room.id == made.output.room && book.room(named: "Chart room") == nil, "the Chart room stays empty")
        let document = book.document(of: room)
        #expect(document.reach.isEmpty && !RoomReach.holds(made.record, in: store))
        #expect(document.part("title")?.text("text") == "Coffee" && document.color == "brown")
        let read = try #require(TrackedReading.read(document, bind: bind))
        #expect(read.value == 2 && read.unit == "cups" && read.pick == "Flat white" && !read.isEmpty)
        #expect(read.line == "2 cups today, both flat white" && read.caption == "Cups today")
        #expect(read.fact == "2 cups today")
        #expect(read.details.map(\.name) == ["Cups", "Kind", "When"])
        #expect(read.details.map(\.value) == ["2", "Flat white", time(now)])
        let line = try #require(document.part("line"))
        #expect(bind.fill(line.text("text") ?? "", for: line, in: document) == read.line)
        #expect(document.part("glyph")?.text("symbol") == "cup.and.saucer")
        #expect(RoomHistory.entries(of: "Coffee", engine: engine).map(\.note)
            == ["Track my coffee, how many cups and what kind"])
    }

    func reading(_ name: String) throws -> TrackedReading {
        let room = try #require(book.room(named: name))
        return try #require(TrackedReading.read(book.document(of: room), bind: bind))
    }

    func time(_ date: Date) -> String {
        let hour = calendar.component(.hour, from: date), minute = calendar.component(.minute, from: date)
        return "\((hour + 11) % 12 + 1):\(minute < 10 ? "0" : "")\(minute) \(hour < 12 ? "am" : "pm")"
    }

    @Test func anEmptyRoomNeverClaimsAZero() throws {
        var first = coffee
        first.first = []
        let made = try engine.perform(first, by: .tess)
        let read = try reading("Coffee")
        #expect(read.value == nil && read.pick == nil && read.isEmpty && read.pickName == "kind" && read.unit == "cups")
        #expect(read.line == "Cups, and kind" && read.caption == "Cups today, once you say one")
        #expect(read.details.map(\.hint) == ["a number", "in your words", "on its own"])
        #expect(read.details.allSatisfy { $0.value == nil })
        #expect(read.ask == "How many cups so far today, and what kind?" && read.fact == "Say your first one")
        #expect(made.output.left.isEmpty)
    }

    @Test func todayStartsOverAndSaysSo() throws {
        try engine.perform(coffee, by: .tess)
        let document = try book.document(of: #require(book.room(named: "Coffee")))
        var tomorrow = bind
        let later = now.addingTimeInterval(86400)
        tomorrow.now = { later }
        let read = try #require(TrackedReading.read(document, bind: tomorrow))
        #expect(read.value == nil && read.pick == nil && !read.isEmpty && read.line == "Nothing yet today")
        #expect(read.fact == "Nothing yet today")
        try engine.perform(LogThing(kind: "Coffee", values: ["Cups": "1", "Kind": "espresso"]), by: .tess)
        let two = try #require(TrackedReading.read(document, bind: bind))
        #expect(two.value == 3 && two.line == "3 cups today, last one espresso" && two.pick == "Espresso")
    }

    @Test func oneCupIsACup() throws {
        var one = coffee
        one.first = [TrackedEntry(values: ["Cups": "1", "Kind": "Filter"])]
        try engine.perform(one, by: .tess)
        let read = try reading("Coffee")
        #expect(read.line == "1 cup today, filter")
    }

    @Test func hisWordsKnowWhereTheyGo() throws {
        var said = coffee
        said.fields[0].word = "cups"
        said.fields[1].word = "kind"
        let made = try engine.perform(said, by: .tess)
        #expect(made.output.found == [.init(word: "coffee", place: "title"), .init(word: "cups", place: "keystone"),
                                      .init(word: "kind", place: "widget")])
        var made2 = plants
        made2.sentence = "keep an eye on my garden"
        made2.fields[0].word = "watered"
        #expect(try engine.perform(made2, by: .tess).output.found.isEmpty, "a word he never said never flies")
    }

    @Test func theFirstSixAreKeptAndTheRestAreNamed() throws {
        let many = (1 ... 8).map { TrackedField(name: "Part \($0)", kind: .text) }
        let made = try engine.perform(StartTracking(kind: "Tool", title: "Tools", shape: .things, fields: many), by: .tess)
        #expect(made.output.left == ["Part 7", "Part 8"])
    }

    @Test func everyThingHeMakesHasItsOwnColorAndItsOwnRow() throws {
        try engine.perform(coffee, by: .tess)
        engine.now = { now.addingTimeInterval(60) }
        try engine.perform(plants, by: .tess)
        let rooms = MadeRooms(bind: bind)
        #expect(Set(rooms.all.map(\.color)).count == 2 && rooms.all.map(\.color).allSatisfy(RoomKit.madeColors.contains))
        #expect(rooms.home.map(\.title) == ["Coffee", "Plants"])
        #expect(rooms.all.map(\.fact) == ["2 cups today", "Fern, 6 days"])
        #expect(rooms.named("the plant")?.title == "Plants" && rooms.named("my Coffee room")?.title == "Coffee")
        #expect(rooms.named("boats") == nil)
        let opened = MadeRooms(bind: bind, opened: [rooms.all[0].id: .now.addingTimeInterval(900)])
        #expect(opened.recent.map(\.title) == ["Coffee", "Plants"] && opened.home == opened.all)
    }

    @Test func homeKeepsTheFiveHeOpenedLastInTheOrderMade() throws {
        var opened: [UUID: Date] = [:]
        for index in 0 ..< 7 {
            engine.now = { now.addingTimeInterval(Double(index)) }
            let made = try engine.perform(StartTracking(kind: "Game \(index) x", title: "Game \(index) x", shape: .things,
                                                        fields: []), by: .tess)
            if index != 5 {
                opened[made.output.room] = Date.now.addingTimeInterval(1000 - Double(index))
            }
        }
        let rooms = MadeRooms(bind: bind, opened: opened)
        #expect(rooms.home.map(\.title) == [0, 1, 2, 3, 4].map { "Game \($0) x" })
        #expect(rooms.recent.count == 7 && rooms.recent.last?.title == "Game 5 x")
        #expect(Set(rooms.all.map(\.color)).count == 6 && rooms.all[6].color == rooms.all[0].color, "then round again")
    }

    @Test func oneUndoTakesAllOfItBack() throws {
        let before = store.allClasses().count
        let objects = store.context.all(ObjectRecord.self).filter { !$0.isDeleted }.count
        let made = try engine.perform(coffee, by: .tess)
        engine.undo(made.record)
        #expect(store.context.all(ObjectRecord.self).filter { !$0.isDeleted }.count == objects)
        #expect(book.rooms().isEmpty)
        #expect(store.allClasses().count == before && store.classDef(named: "Coffee") == nil)
        #expect(refusal(coffee) == nil, "he can say it again")
    }

    @Test func thingsRankByWhatWaitedLongest() throws {
        try engine.perform(plants, by: .tess)
        let document = try book.document(of: #require(book.room(named: "Plants")))
        let read = try #require(TrackedReading.read(document, bind: bind))
        #expect(read.value == 6 && read.unit == "days" && read.line == "Fern, then Orchid")
        #expect(read.caption == "Days since watered" && read.fact == "Fern, 6 days")
        #expect(read.details.map(\.value) == ["Fern", "Dec 20", "5"])
        let number = try #require(document.part("number"))
        #expect(bind.number(for: number) == 6)
        #expect(document.part("doors")?.text("summary") == "waterEvery")
        let kind = try #require(store.classDef(named: "Plant"))
        let fern = try #require(store.objects(of: kind).first { $0.title == "Fern" })
        let day = try #require(store.value("lastWatered", of: fern)?.dateValue)
        #expect(calendar.component(.day, from: day) == 20, "a day he names is that day where he is")
    }

    @Test func aRoomInUseIsLeftAloneAndTheNextKindGetsItsOwn() throws {
        try engine.perform(plants, by: .tess)
        let garden = try #require(book.room(named: "Plants"))
        let first = book.document(of: garden)
        let made = try engine.perform(coffee, by: .tess)
        #expect(made.output.roomName == "Coffee" && book.room(named: "Coffee") != nil)
        #expect(book.document(of: garden) == first)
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
            let read = try #require(TrackedReading.read(book.document(of: room), bind: bind))
            #expect(read.value == nil && read.isEmpty && !read.line.isEmpty && !read.line.contains("{"))
        }
    }

    @Test func aKindOfTwoWordsBindsItsRoom() throws {
        try engine.perform(StartTracking(kind: "Board game", title: "Board games", shape: .things,
                                         fields: [TrackedField(name: "Players", kind: .number)],
                                         first: [TrackedEntry(title: "Azul", values: ["Players": "4"])]), by: .tess)
        let document = try book.document(of: #require(book.room(named: "Board games")))
        let read = try #require(TrackedReading.read(document, bind: bind))
        #expect(read.value == 4 && read.line == "Azul" && read.details.first?.name == "Board game")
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
        for secret in ["Password", "Door code", "PIN", "Wifi passcode", "SSN"] {
            #expect(refusal(StartTracking(kind: secret, title: secret, shape: .things, fields: []))
                == StartTracking.secretLine, "\(secret)")
            #expect(refusal(StartTracking(kind: "Site", title: "Sites", shape: .things,
                                          fields: [TrackedField(name: secret, kind: .text)])) == StartTracking.secretLine)
        }
        #expect(refusal(StartTracking(kind: "Site", title: "Sites", shape: .things,
                                      fields: [TrackedField(name: "Note", kind: .text)],
                                      first: [TrackedEntry(title: "Bank", values: ["Note": "password is hunter2"])]))
            == StartTracking.secretLine)
        #expect(!TrackedKind.isWalled("Balance board", in: store) && !TrackedKind.isWalled("Mood", in: store))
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
        let room = try #require(book.room(named: "Coffee"))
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
        #expect(!ActionRegistry.offered.contains { ["startTracking", "logThing", "changeKeeps"].contains($0.name) })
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

    /// The live answer of Dec 31: only the words under the title were written, and she said the plants were set too.
    @Test func whatSheSaysIsHeldToWhatTheRoomChanged() async throws {
        try RoomSample.seedPlants(store: store, classes: engine.classes)
        let start = RoomFixture.chart.parts.filter { ["title", "line"].contains($0.id) }.map {
            RoomPatch.Step(op: "add", id: $0.id, kind: $0.kind, place: $0.place, props: $0.props, bind: $0.bind)
        }
        try engine.perform(PatchRoom(patch: RoomPatch(room: "Chart room", say: "Start", ops: start)), by: .user)
        func say(_ line: String, _ steps: [RoomPatch.Step], cant: String? = nil) async -> String {
            var calls = [BrainEvent.toolUse(id: "1", name: "patchRoom", input: RoomLiveEvalTests.toolInput(steps, say: line))]
            cant.map { calls.append(use("2", "cantDo", #"{"part":"\#($0)"}"#)) }
            let (result, _) = await run("Under the title, show what's thirsty, this week, and light", [calls])
            switch result {
            case let .applied(_, output): return output.say
            case let .together(_, said, _): return said
            case let .refused(refusal, _): return refusal.line
            default: return "\(result)"
            }
        }
        func words(_ words: String...) -> RoomPatch.Step {
            .init(op: "set", id: "line", props: ["words": .array(words.map { .string($0) })])
        }
        let windows = RoomPatch.Step(op: "add", id: "need", kind: "lines", place: "needs", props: [
            "windows": .array([.string("{top} first|Last watered {lastWatered}"), .string("{count} plants to look at")]),
        ], bind: "Plant")
        #expect(await say("Thirsty and due this week, set", [words("Thirsty", "This week")], cant: "show the light")
            == "Words under the title changed, but not the rest: I can't show the light")
        #expect(await say("Thirsty and due this week, set", [words("Thirsty", "This week")]) == "It already looks like that")
        #expect(await say("Thirsty and today, set", [words("Thirsty", "Today")]) == "Words under the title, changed")
        #expect(await say("Title line, set", [words("Dry", "Today")]) == "Title line, set", "hers says it is a line")
        // With his plants beside them, or a line that fills in from them, her own words are true.
        #expect(await say("Thirsty and due, set", [words("Thirsty", "Due"), windows]) == "Thirsty and due, set")
        let count = RoomPatch.Step(op: "add", id: "count", kind: "line", place: "caption",
                                   props: ["text": .string("{count} plants")], bind: "Plant")
        #expect(await say("Count, added", [count]) == "Count, added")
    }

    @Test func aChoiceItDoesNotHaveIsAddedWithTheEntryInOneUndo() async throws {
        try engine.perform(StartTracking(kind: "Coffee", title: "Coffee", shape: .entries, fields: [
            TrackedField(name: "Cups", kind: .number, reads: .total),
            TrackedField(name: "Kind", kind: .choice, options: ["Flat white", "Espresso"]),
        ]), by: .tess)
        let kind = try #require(store.classDef(named: "Coffee"))
        func options() -> [String] {
            TrackedKind.field("Kind", of: kind)?.enumOptions ?? []
        }
        let had = options(), count = store.objects(of: kind).count
        let latte = #"{"kind":"Coffee","thing":"","values":[{"field":"Cups","value":"1"},{"field":"Kind","value":"latte"}]}"#
        let (result, _) = await run("Had a latte", [[use("1", "logThing", latte)]])
        guard case let .logged(records, outputs) = result, let output = outputs.first else {
            Issue.record("\(result)")
            return
        }
        #expect(records.count == 1 && options() == had + ["Latte"] && output.say == "Coffee, added, and Latte is new")
        #expect(store.object(id: output.object).flatMap { store.value("kind", of: $0) } == .choice("Latte"))
        // Said again it is the same one; only what made it new takes the word out, and not while another says it.
        let (again, _) = await run("Two more lattes", [[use("2", "logThing", latte.replacingOccurrences(of: "latte", with: "Lattes"))]])
        guard case let .logged(second, _) = again else {
            Issue.record("\(again)")
            return
        }
        #expect(options() == had + ["Latte"])
        #expect(engine.undo(second[0]) == .applied && options() == had + ["Latte"])
        #expect(engine.undo(records[0]) == .applied && options() == had && store.objects(of: kind).count == count)
        #expect(engine.redo(records[0]) == .applied && options() == had + ["Latte"])
        // A word he never said is sent back, never kept as his.
        let (hers, brain) = await run("Had one", [[use("3", "logThing", latte.replacingOccurrences(of: "latte", with: "Mocha"))],
                                                  [use("4", "logThing", #"{"kind":"Coffee","thing":"","values":[{"field":"Cups","value":"1"}]}"#)]])
        guard case .logged = hers else {
            Issue.record("\(hers)")
            return
        }
        #expect(brain.requestsSeen.count == 2 && options() == had + ["Latte"])
        #expect(throws: ActionError.invalidArguments(action: "logThing", reason: StartTracking.secretLine)) {
            try engine.perform(LogThing(kind: "Coffee", values: ["Kind": "password"]), by: .tess)
        }
    }

    @Test func sheNeverSaysSomethingIsKeptThatIsNot() async {
        #expect(RoomJob.claimsWhatIsNotKept("The app already keeps books you lend", in: store))
        #expect(RoomJob.claimsWhatIsNotKept("You already have that", in: store))
        #expect(!RoomJob.claimsWhatIsNotKept("Recipes are already kept in the Galley", in: store))
        #expect(!RoomJob.claimsWhatIsNotKept("I can keep anything you name", in: store))
        let raw = BrainEvent.assistant([Data(#"{"type":"text","text":"no"}"#.utf8)])
        let claim = BrainEvent.text("The app already keeps your coffee")
        // Told it isn't so, she makes it.
        let (made, brain) = await run("Track my coffee", [[claim, raw], [use("1", "startTracking", Self.coffee)]])
        guard case .tracking = made else {
            Issue.record("\(made)")
            return
        }
        #expect(brain.requestsSeen.count == 2)
        // Now it is so, and the same words are true.
        let (now, _) = await run("Track my coffee", [[claim, raw]])
        guard case .said = now else {
            Issue.record("\(now)")
            return
        }
        // Said twice when it isn't so, it is still never shown.
        let tea = BrainEvent.text("The app already keeps your tea")
        let (twice, _) = await run("Track my tea", [[tea, raw], [tea, raw]])
        guard case .noAnswer = twice else {
            Issue.record("\(twice)")
            return
        }
    }

    @Test func aChangeInTwoCallsIsOneChange() async throws {
        try engine.perform(StartTracking(kind: "Coffee", title: "Coffee", shape: .entries, fields: [
            TrackedField(name: "Cups", kind: .number, reads: .total), TrackedField(name: "Kind", kind: .text),
        ]), by: .tess)
        let add = #"""
        {"kind":"Coffee","add":[{"name":"Where","kind":"text","unit":"","options":[],"reads":"none","word":""}],
         "out":[],"back":[],"rename":[]}
        """#
        let out = #"{"kind":"Coffee","add":[],"out":["Kind"],"back":[],"rename":[]}"#
        let (result, _) = await run("Keep where, and drop the kind",
                                    [[use("1", "changeKeeps", add), use("2", "changeKeeps", out)]])
        guard case let .keeping(record, _) = result else {
            Issue.record("\(result)")
            return
        }
        let book = RoomBook(store: store, classes: engine.classes)
        let bind = RoomBind(store: store, classes: engine.classes)
        func names() throws -> Set<String> {
            let room = try #require(book.room(named: "Coffee"))
            let pages = try #require(TrackedPages(book.document(of: room), bind: bind))
            return Set(pages.keeps.filter { !$0.isOut }.map(\.name))
        }
        #expect(try names() == ["Cups", "When", "Where"])
        engine.undo(record)
        #expect(try names() == ["Cups", "Kind", "When"])
    }

    @Test func onlyClearlyTheSameWordIsTheChoiceHeHas() {
        let has = ["Flat white", "Latte", "Cappuccino", "Café crème", "Espresso", "Matcha", "Angel", "Dessert"]
        for (said, choice) in [("flat-white", "Flat white"), ("flatwhite", "Flat white"), ("LATTES", "Latte"),
                               ("capuccino", "Cappuccino"), ("cafe creme", "Café crème"), ("flat whites", "Flat white")]
        {
            #expect(TrackedKind.sameChoice(as: said, among: has) == choice, "\(said)")
        }
        for said in ["late", "latter", "mocha", "angle", "desert", "iced latte", "white", "expresso", "macchiato", ""] {
            #expect(TrackedKind.sameChoice(as: said, among: has) == nil, "\(said)")
        }
        #expect(TrackedKind.sameChoice(as: "Room 2", among: ["Room 1", "Room 3"]) == nil)
    }

    @Test func theSchemasAreStrictWithNoUnions() throws {
        for name in ["startTracking", "logThing", "changeKeeps"] {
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
        #expect(RoomHistory.entries(of: "Coffee", engine: engine).first?.note == "Track my coffee, how many cups")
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

    @Test func aSecretIsRefusedOutrightAndIsNeverSentBackToBeWorkedAround() async {
        let coded = Self.coffee.replacingOccurrences(of: #""name":"Cups""#, with: #""name":"Password""#)
            .replacingOccurrences(of: #""field":"Cups""#, with: #""field":"Password""#)
        let (result, brain) = await run("Track my logins", [[use("1", "startTracking", coded)]])
        guard case let .refused(refusal, _) = result else {
            Issue.record("\(result)")
            return
        }
        #expect(refusal.line == StartTracking.secretLine && brain.requestsSeen.count == 1)
    }

    @Test func aSentenceChangesWhatItKeepsAndIsInTheRoomsHistory() async throws {
        _ = await run("Track my coffee", [[use("1", "startTracking", Self.coffee)]])
        func keeps() throws -> [String] {
            let book = RoomBook(store: store, classes: engine.classes)
            let room = try #require(book.room(named: "Coffee"))
            let pages = try #require(TrackedPages(book.document(of: room), bind: RoomBind(store: store, classes: engine.classes)))
            return pages.keeps.filter { !$0.isOut }.map(\.name)
        }
        let size = #"{"kind":"Coffee","add":[{"name":"Size","kind":"choice","unit":"","options":["Small","Large"],"#
            + #""reads":"none","word":"size"}],"out":["Cups"],"back":[]}"#
        let (result, _) = await run("Note the size, not the cups", [[use("1", "changeKeeps", size)]])
        guard case let .keeping(record, output) = result else {
            Issue.record("\(result)")
            return
        }
        #expect(record.state == .pending && output.say == "Coffee, changed")
        #expect(try keeps() == ["When", "Size"])
        #expect(RoomHistory.entries(of: "Coffee", engine: engine).first?.note == "Note the size, not the cups")
        engine.undo(record)
        #expect(try keeps() == ["Cups", "When"])
    }

    @Test func aQuestionIsAnsweredInWordsAndABrokenStreamRunsNothing() async {
        let (said, _) = await run("What can you keep?", [[.text("Anything you want to keep an eye on")]])
        guard case .said("Anything you want to keep an eye on") = said else {
            Issue.record("\(said)")
            return
        }
        // The room shows one short line with no full stop, so one that is too long is asked for once more.
        let long = String(repeating: "Anything at all that you would like to keep ", count: 3)
        let (short, asked) = await run("What can you keep?", [
            [.text(long), .assistant([Data(#"{"type":"text","text":"long"}"#.utf8)])], [.text("Anything you name.")],
        ])
        guard case .said("Anything you name") = short else {
            Issue.record("\(short)")
            return
        }
        #expect(asked.requestsSeen.count == 2)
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
        #expect(request.tools.map(\.name) == RoomJob.toolNames + [RoomJob.cantDo])
    }
}
