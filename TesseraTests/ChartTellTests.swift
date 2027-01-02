import Foundation
@testable import Tessera
import TesseraCore
import TesseraTess
import Testing

/// The Chart room on what he really says: a free sentence, her answer as a ghost that dries, and every way it can end.
/// The listener here plays her part through the same engine actions, so nothing is sent anywhere.
@MainActor
struct ChartTellTests {
    @MainActor
    private final class Rig {
        let app = AppModel(context: TesseraSchema.makeContainer(inMemory: true).mainContext,
                           launchDefaults: .testSuite())
        var lines: [String] = []
        var undo: (() -> Void)?
        var sent: [(sentence: String, room: String)] = []
        lazy var room = ChartRoomModel(defaults: nil, drying: .seconds(30)) { [unowned self] text, undo in
            lines.append(text)
            self.undo = undo
        }

        init(_ answer: @escaping @MainActor (ActionEngine) throws -> TessLive.RoomAnswer) {
            room.attach(app.engine)
            room.listener = { [unowned self] sentence, name, _ in
                sent.append((sentence, name))
                guard !Task.isCancelled else { return .init(result: .noAnswer) }
                return (try? answer(app.engine)) ?? .init(result: .noAnswer)
            }
        }
    }

    private static func coffee(_ engine: ActionEngine) throws -> TessLive.RoomAnswer {
        let done = try engine.perform(StartTracking(
            kind: "Coffee", title: "Coffee", shape: .entries,
            fields: [TrackedField(name: "Cups", kind: .number, reads: .total)],
            first: [TrackedEntry(title: "Flat white", values: ["Cups": "2"])],
            sentence: "I want to keep track of my coffee"
        ), by: .tess, pending: true)
        return .init(result: .tracking(done.record, done.output))
    }

    private func kinds(_ rig: Rig) -> [String] {
        rig.app.engine.store.allClasses().filter { $0.systemKey == nil }.map(\.name)
    }

    @Test func somethingNewTakesShapeAsAGhostThenSets() async {
        let rig = Rig(Self.coffee)
        let room = rig.room
        #expect(room.sayObject == "what to keep track of")
        #expect(room.tell("I want to keep track of my coffee"))
        #expect(room.isThinking && room.heard == "I want to keep track of my coffee")
        await room.told()
        #expect(rig.sent.map(\.room) == ["Chart room"])
        #expect(!room.isThinking && room.pending != nil && !room.ghostPlaces.isEmpty)
        room.tapGhost()
        #expect(room.pending == nil && room.phase == .live)
        #expect(room.nodes[.title] == [.title(id: "title", text: "Coffee")])
        guard case let .block(_, block)? = room.nodes[.keystone]?.first else {
            Issue.record("the room leads with his cups")
            return
        }
        #expect(block.value == "2" && block.unit == "cups")
        #expect(room.note?.line == "Say the next one whenever, I'll add it up")
        #expect(room.sayObject == "the next one, or a change")
        #expect(rig.lines == ["Coffee, made"])
        #expect(kinds(rig).contains("Coffee"))
    }

    @Test func theReceiptKeepsItsUndoForTenSeconds() async {
        let room = ChartRoomModel(defaults: nil)
        let start = ContinuousClock.now
        room.showReceipt("Watered, set") {}
        while room.receipt != nil, ContinuousClock.now - start < .seconds(60) {
            try? await Task.sleep(for: .milliseconds(50))
        }
        #expect(room.receipt == nil && ContinuousClock.now - start >= .seconds(10))
    }

    /// The recording's script (`-rehearse coffee`): both of its sentences go through the real room job and add up.
    @Test func theRehearsalMakesCoffeeAndAddsTwoCups() async {
        let rig = Rig { _ in .init(result: .noAnswer) }
        let room = rig.room
        room.listener = { sentence, name, picked in
            await Rehearsal.answer(sentence, room: name, picked: picked, engine: rig.app.engine, wait: .zero)
        }
        for line in Rehearsal.coffee {
            #expect(room.tell(line.sentence))
            await room.told()
            #expect(room.pending != nil, "\(line.sentence): \(room.note?.line ?? "")")
            room.tapGhost()
        }
        guard case let .block(_, block)? = room.nodes[.keystone]?.first else {
            Issue.record("the room leads with his cups")
            return
        }
        #expect(block.value == "2" && block.unit == "cups")
    }

    @Test func undoTakesTheKindTheEntryAndTheRoomBack() async throws {
        let rig = Rig(Self.coffee)
        rig.room.reduceMotionForTests = true
        rig.room.tell("I want to keep track of my coffee")
        await rig.room.told()
        rig.room.tapGhost()
        let undo = try #require(rig.undo)
        undo()
        #expect(rig.room.document.parts.isEmpty)
        #expect(!kinds(rig).contains("Coffee"))
    }

    @Test func touchingHisWordsWhileItDriesLeavesNothing() async {
        let rig = Rig(Self.coffee)
        rig.room.tell("I want to keep track of my coffee")
        await rig.room.told()
        rig.room.touchWords()
        #expect(rig.room.pending == nil && rig.room.document.parts.isEmpty)
        #expect(!kinds(rig).contains("Coffee"))
        #expect(rig.room.retry == "I want to keep track of my coffee")
    }

    @Test func stopWhileSheThinksDropsHerAnswer() async {
        let rig = Rig { _ in .init(result: .said("Too late")) }
        rig.room.tell("Something long")
        #expect(rig.room.tell("stop"))
        await rig.room.told()
        #expect(!rig.room.isThinking && rig.room.note?.line == "Stopped, nothing kept" && rig.room.pending == nil)
        #expect(rig.room.voiceFoot?.first?.verb == "Say" && rig.room.kept == .stopped)
        #expect(rig.room.retry == "Something long")
        #expect(rig.lines.isEmpty)
    }

    /// "Undo" is never sent: it stops her, or the change still drying; with neither it is the app's to do.
    @Test func undoStopsWhatIsOnItsWay() async {
        let rig = Rig(Self.coffee)
        #expect(!rig.room.tell("undo"))
        rig.room.tell("I want to keep track of my coffee")
        #expect(rig.room.tell("undo that") && !rig.room.isThinking)
        rig.room.tell("I want to keep track of my coffee")
        await rig.room.told()
        #expect(rig.room.pending != nil)
        #expect(rig.room.tell("undo") && rig.room.pending == nil)
        #expect(rig.sent.allSatisfy { !$0.sentence.contains("undo") })
    }

    @Test func whenClaudeIsOutOfReachHerLineSaysWhyAndHisWordsStay() async {
        let rig = Rig { _ in .init(result: .noAnswer, failure: .noKey) }
        rig.room.tell("Track my coffee")
        await rig.room.told()
        #expect(rig.room.note?.line.hasPrefix("No Claude key yet") == true)
        #expect(rig.room.retry == "Track my coffee" && rig.room.document.parts.isEmpty)
    }

    @Test func theSayWordOpensHerEarsAndNeverPlaysPlants() {
        let rig = Rig { _ in .init(result: .noAnswer) }
        var opened = 0
        rig.room.openEars = { opened += 1 }
        rig.room.saySomething()
        #expect(opened == 1 && rig.room.pending == nil && rig.sent.isEmpty)
    }

    @Test func withNobodyListeningTheSentenceGoesTheUsualWay() {
        let room = ChartRoomModel(data: DemoRoomData(), defaults: nil)
        #expect(!room.tell("Buy milk"))
    }

    @Test func whatHeMadeGetsARowAndTheChartRoomIsEmptyAgain() async throws {
        let rig = Rig(Self.coffee)
        rig.room.tell("I want to keep track of my coffee")
        await rig.room.told()
        rig.room.tapGhost()
        #expect(rig.room.madeRooms.isEmpty, "he is in it")
        rig.room.arrive()
        #expect(rig.room.isBlank && rig.room.phase == .blank && rig.room.note == nil)
        let made = try #require(rig.room.madeRooms.first)
        #expect(made.title == "Coffee" && made.fact == "2 cups today")
        let own = ChartRoomModel(named: made.name)
        own.attach(rig.app.engine)
        #expect(own.nodes[.title] == [.title(id: "title", text: "Coffee")] && own.madeRooms.isEmpty)
        let empty = DocumentRoom(nodes: [:], made: rig.room.madeRooms)
        let screen = empty.screen(for: .landing("chart"), state: RoomState())
        guard case let .dial(doors)? = screen[.dial]?.payload else {
            Issue.record("a dial of what he made")
            return
        }
        #expect(doors.map(\.name) == ["Coffee"] && MadeRooms.Room.id(of: doors[0].id) == made.id)
    }

    @Test func leavingWhileSheReadsForgetsTheWords() async {
        let rig = Rig(Self.coffee)
        rig.room.tell("I want to keep track of my coffee")
        rig.room.leave()
        await rig.room.told()
        #expect(!rig.room.isThinking && rig.room.heard.isEmpty && rig.room.retry == nil)
        #expect(rig.room.isBlank)
    }

    @Test func anEntryDriesInThePlacesThatReadIt() async {
        let rig = Rig(Self.coffee)
        rig.room.tell("I want to keep track of my coffee")
        await rig.room.told()
        rig.room.tapGhost()
        rig.room.listener = { _, _, _ in
            let done = try? rig.app.engine.perform(LogThing(kind: "Coffee", values: ["Cups": "1"]), by: .tess,
                                                   pending: true)
            guard let done else { return TessLive.RoomAnswer(result: .noAnswer) }
            return TessLive.RoomAnswer(result: .logged([done.record], [done.output]))
        }
        rig.room.tell("one more")
        await rig.room.told()
        #expect(rig.room.ghostPlaces == [.switcher, .keystone, .widget])
        #expect(rig.room.voiceFoot?.first?.verb == "Stop")
    }

    @Test func twoThingsInOneSentenceAreOneGhostAndOneUndo() async throws {
        let rig = Rig(Self.coffee)
        rig.room.tell("I want to keep track of my coffee")
        await rig.room.told()
        rig.room.tapGhost()
        let kind = try #require(rig.app.engine.store.classDef(named: "Coffee"))
        let had = rig.app.engine.store.objects(of: kind).count
        let line = "Size added and Coffee added"
        rig.room.listener = { _, _, _ in
            let size = ChangeKeeps(kind: "Coffee", add: [TrackedField(name: "Size", kind: .text)])
            let large = LogThing(kind: "Coffee", values: ["Cups": "1", "Size": "Large"])
            guard let first = try? rig.app.engine.perform(size, by: .tess, pending: true),
                  let second = try? rig.app.engine.perform(large, by: .tess, pending: true)
            else { return TessLive.RoomAnswer(result: .noAnswer) }
            return TessLive.RoomAnswer(result: .together([first.record, second.record], say: line, room: nil))
        }
        rig.room.tell("note the size too, and I just had a large")
        await rig.room.told()
        #expect(rig.room.pending != nil)
        rig.room.tapGhost()
        #expect(rig.lines.last == line && rig.room.nodes[.title] == [.title(id: "title", text: "Coffee")])
        #expect(rig.app.engine.store.objects(of: kind).count == had + 1)
        #expect(TrackedKind.details(of: kind).contains { $0.name == "Size" })
        // The Undo's line may still be running back.
        rig.undo?()
        for _ in 0 ..< 100 where rig.app.engine.store.objects(of: kind).count != had {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(rig.app.engine.store.objects(of: kind).count == had)
        #expect(!TrackedKind.details(of: kind).contains { $0.name == "Size" })
    }

    // MARK: Typing it

    @Test func typingGoesOnlyWithGoAndAPutAwayKeyboardKeepsTheWords() async {
        let rig = Rig(Self.coffee)
        rig.room.type()
        #expect(rig.room.typed?.isEmpty == true)
        rig.room.typed = "I want to keep track of my coffee"
        rig.room.putDown()
        #expect(rig.room.typed == nil && rig.room.kept == .stopped && rig.sent.isEmpty)
        #expect(rig.room.note?.line == "Stopped, nothing kept")
        rig.room.type()
        #expect(rig.room.typed == "I want to keep track of my coffee" && rig.room.note == nil)
        rig.room.go()
        #expect(rig.room.typed == nil && rig.room.isThinking)
        await rig.room.told()
        #expect(rig.sent.map(\.sentence) == ["I want to keep track of my coffee"] && rig.room.pending != nil)
    }

    @Test func aKeyIsNeverShownOrSent() async {
        let rig = Rig(Self.coffee)
        let key = "sk-ant-" + String(repeating: "x", count: 24)
        rig.room.type()
        rig.room.typed = key
        #expect(rig.room.typed == nil && rig.room.note?.line == claudeKeyLine && rig.room.retry == nil)
        #expect(rig.room.tell(key))
        await rig.room.told()
        #expect(rig.sent.isEmpty && rig.room.heard.isEmpty)
    }

    // MARK: Behind its doors

    @Test func itsDoorsOpenPagesAndADetailCanBeTakenOutAndPutBack() async throws {
        let rig = Rig(Self.coffee)
        rig.room.tell("I want to keep track of my coffee")
        await rig.room.told()
        rig.room.tapGhost()
        func screen(_ route: ShellRoute) -> Screen {
            DocumentRoom(nodes: rig.room.nodes, pages: rig.room.pages(for: route), back: "Chart room")
                .screen(for: route, state: RoomState())
        }
        guard case let .dial(doors)? = screen(.landing("chart"))[.dial]?.payload else {
            Issue.record("the room has doors")
            return
        }
        #expect(doors.map(\.name) == ["Every coffee", "What it keeps"])
        guard case let .ranked(every)? = screen(.door("chart", "every"))[.page]?.payload,
              case let .ranked(keeps)? = screen(.door("chart", "keeps"))[.page]?.payload
        else {
            Issue.record("each door opens a page")
            return
        }
        #expect(every.rows.map(\.title) == ["Flat white"] && every.rows.first?.value == "2")
        #expect(keeps.rows.map(\.title) == ["Cups", "When"])
        #expect(screen(.landing("chart"))[.keystone]?.id == screen(.door("chart", "every"))[.keystone]?.id)
        let cups = ShellRoute.item("chart", "keeps", keeps.rows[0].id)
        func verbs() -> [String] {
            guard case let .action(steps, _)? = screen(cups)[.actionWord]?.payload else { return [] }
            return steps.map(\.verb)
        }
        #expect(verbs() == ["Take out", "Rename", "Say"])
        rig.room.setKeep("cups", out: true)
        #expect(verbs() == ["Put back", "Say"])
        guard case let .block(_, block)? = rig.room.nodes[.keystone]?.first else { return }
        #expect(block.value == "1", "with no number of its own it counts them")
        rig.room.setKeep("cups", out: false)
        #expect(verbs() == ["Take out", "Rename", "Say"])
    }

    @Test func aDetailTakesTheNameHeTypesAndNothingIsSent() async throws {
        let rig = Rig(Self.coffee)
        let room = rig.room
        room.tell("I want to keep track of my coffee")
        await room.told()
        room.tapGhost()
        func unit() -> String? {
            guard case let .block(_, block)? = room.nodes[.keystone]?.first else { return nil }
            return block.unit
        }
        room.typeName(of: "cups")
        #expect(room.typed == "Cups" && room.renaming?.key == "cups")
        room.typed = "Mug"
        room.putDown()
        #expect(room.typed == nil && room.renaming == nil && room.kept == nil && unit() == "cups")
        room.typeName(of: "cups")
        room.typed = "password"
        room.go()
        #expect(room.note?.line == StartTracking.secretLine && unit() == "cups")
        room.typeName(of: "cups")
        room.typed = "mugs"
        room.go()
        #expect(unit() == "mugs" && rig.sent.count == 1 && !room.isThinking)
        #expect(room.receipt?.text == "Cups is now mugs")
        room.undoReceipt()
        #expect(unit() == "cups" && room.receipt == nil)
    }

    /// The shell redraws whenever a screen differs from the last one, so a screen that never equals itself hangs it.
    @Test func aFilledRoomGivesTheSameScreenTwice() async {
        let rig = Rig(Self.coffee)
        rig.room.tell("I want to keep track of my coffee")
        await rig.room.told()
        rig.room.tapGhost()
        for route in [ShellRoute.landing("chart"), .door("chart", "every"), .door("chart", "keeps"),
                      .item("chart", "keeps", MadeRoomPages.keepPrefix + "cups")]
        {
            func room() -> DocumentRoom {
                DocumentRoom(nodes: rig.room.nodes, accent: ChartRoomSummary.color(rig.room.shown.color),
                             pages: rig.room.pages(for: route))
            }
            let one = room()
            #expect(one.screen(for: route, state: RoomState()) == one.screen(for: route, state: RoomState()))
            #expect(one.screen(for: route, state: RoomState()) == room().screen(for: route, state: RoomState()))
        }
        // The wine of a widget's big line and of a door comes from the parts' own words.
        let wine = DocumentRoom(nodes: [.widget: [.lines(id: "w", texts: ["Next|Orchid|6 days|Dry|wine"])],
                                        .dial: [.doors(id: "d", names: ["Orchid|6 days|wine", "Fern|2 days|"])]])
        #expect(wine.screen(for: .landing("chart"), state: RoomState())
            == wine.screen(for: .landing("chart"), state: RoomState()))
    }

    @Test func openingByNameOnlyMeansWhatHeMade() {
        #expect(OpenByName.asked("Open coffee.") == "coffee" && OpenByName.asked("show me my plants") == "my plants")
        #expect(OpenByName.asked("Buy coffee") == nil && OpenByName.asked("open") == nil)
    }

    @Test func theBlockStaysInItsSlotWhateverTheWords() {
        let slot = CGRect(origin: .zero, size: BlockLayout.slot).insetBy(dx: -1, dy: -1)
        for (value, unit, pick) in [("2", "cups", "Flat white"), (nil, "cups", nil), ("12,450", "yards", "Tired"),
                                    ("7.5", "score", "The Long Good Friday"), ("5", "days", "Maya"), ("1", "mi", "Gg")]
        {
            let layout = BlockLayout(value: value, unit: unit, pick: pick, pickName: "kind")
            let boxes = layout.pieces.map(\.path.boundingRect)
            for (index, box) in boxes.enumerated() {
                #expect(slot.contains(box), "\(value ?? "none") \(unit) piece \(index) \(box)")
                for other in boxes[(index + 1)...] {
                    #expect(!box.intersects(other), "\(value ?? "none") \(unit) \(pick ?? "")")
                }
            }
            #expect(layout.number.isKnown == (value != nil))
        }
    }

    // MARK: Reading his things

    private func doc(_ parts: [ChartPart]) -> ChartDoc {
        var doc = ChartDoc(name: "Chart room", color: "olive")
        doc.parts = parts
        return doc
    }

    @Test func theLastOneIsTheNewestAndTwoWithOneNameStayTwo() {
        let items = [(1.0, 1.5), (3.0, 2.0), (2.0, 1.0)].map { when, cups in
            BoundItem(name: "Coffee", fields: ["cups": cups, "daysSince(when)": 0], object: UUID(),
                      moments: ["when": when])
        }
        let list = ChartPart(id: "recent", kind: .list, place: "widget",
                             props: ["big": .text("cups"), "sort": .text("-when")], bind: "Coffee")
        guard case let .list(_, rows)? = PartResolver.node(list, in: doc([list]), data: { _ in items }) else {
            Issue.record("a list")
            return
        }
        #expect(rows.map(\.big) == ["2", "1", "1.5"])
        #expect(Set(rows.map(\.id)).count == 3)
        let line = ChartPart(id: "line", kind: .line, place: "switcher",
                             props: ["text": .text("Last one, {cups}")], bind: "Coffee")
        #expect(PartResolver.node(line, in: doc([line, list]), data: { _ in items })
            == .line(id: "line", text: "Last one, 2"))
    }

    @Test func anEntryWithNoNumberNeverDragsTheAverageDown() {
        let part = ChartPart(id: "n", kind: .number, place: "keystone",
                             props: ["agg": .text("avg"), "field": .text("score")], bind: "Film")
        let items = [BoundItem(name: "A", fields: ["score": 7]), BoundItem(name: "B", fields: ["score": 8]),
                     BoundItem(name: "C")]
        #expect(PartResolver.aggregate(part, bound: items) == "7.5")
    }

    @Test func aKindOfTwoWordsKeepsBoth() {
        #expect(RoomWalls.className(of: "Dog walk where days > 3") == "Dog walk")
        #expect(PartResolver.bind(of: "write Dog walk.lastDone") == "Dog walk")
        #expect(RoomWalls.refusesWrite("write Spend.amount"))
        #expect(RoomWriteField.done("lastWatered") == "watered")
        #expect(RoomWriteField.done("lastWashedDown") == "washed down")
    }

    @Test func aCountReadsEveryOneOfThem() async throws {
        let rig = Rig(Self.coffee)
        rig.room.tell("I want to keep track of my coffee")
        await rig.room.told()
        rig.room.tapGhost()
        for _ in 0 ..< 30 {
            _ = try rig.app.engine.perform(LogThing(kind: "Coffee", values: ["Cups": "1"]), by: .user)
        }
        #expect(rig.room.data.items("Coffee").count == 31)
    }
}
