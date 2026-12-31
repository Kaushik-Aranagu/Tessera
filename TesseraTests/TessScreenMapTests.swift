import Foundation
import SwiftUI
@testable import Tessera
import TesseraCore
import TesseraTess
import Testing

/// The frame mapper (docs/ai/harness/tess-screen.md): what the shell draws becomes what Tess reads, and her view
/// changes come back as the same intents a tap sends.
@MainActor
struct TessScreenMapTests {
    let container = TesseraSchema.makeContainer(inMemory: true)

    private func model() -> AppModel {
        AppModel(context: container.mainContext, launchDefaults: .testSuite())
    }

    private func landing(_ words: [WallWord], widget: [WidgetItem] = []) -> Screen {
        Screen(layout: .landing, slots: [
            .navWord: SlotContent(id: "log.nav", kind: .text, payload: .navWord("Bridge")),
            .switcher: SlotContent(id: "log.switcher", kind: .switcher,
                                   payload: .switcher(across: ["Newest", "Due"], vertical: ["Today", "This week"])),
            .keystone: SlotContent(id: "log.wall", kind: .wall, payload: .wall(words, label: "Your notes")),
            .widget: widget.isEmpty ? nil : SlotContent(id: "log.widget", kind: .widget, payload: .widget(widget)),
            .dial: SlotContent(id: "log.dial", kind: .dial, payload: .dial([
                DialDoor(id: "all", name: "All notes", color: .blue), DialDoor(id: "due", name: "Due", color: .blue),
            ])),
        ])
    }

    private func map(_ model: AppModel, _ screen: Screen, route: ShellRoute = .landing("log"),
                     state: RoomState = RoomState(), hook: TessRoomHook = TessRoomHook(),
                     touch: TessScreenTouch? = nil) -> TessScreenMap
    {
        TessScreenMap(screen: screen, route: route, state: state, store: model.store, classes: model.classes,
                      hook: hook, touch: touch)
    }

    @Test func theLandingSaysWhereHeIsAndCarriesObjectsByID() throws {
        let model = model()
        let note = try #require(try model.engine.perform(CreateNote(body: "milk run"), by: .user).output)
        var state = RoomState()
        state.switcherVerticalIndex = 1
        state.dialFocus = -1
        let frame = map(model, landing([WallWord(id: note.id.uuidString, text: "MILK", weight: 1)]), state: state).frame
        #expect(frame.room == "log" && frame.level == 0 && frame.window == "Newest, This week")
        let word = try #require(frame.element(.keystone)?.items.first)
        #expect(word.id == note.id && word.kind == "note" && word.name == "MILK")
        #expect(frame.element(.dial)?.focused?.name == "Due", "the dial loops")
        #expect(!frame.calls.contains { ["setLook", "showLooks"].contains($0.call.name) })
    }

    @Test func aPrivateThingKeepsItsLabelAndDropsItsFacts() throws {
        let model = model()
        let note = try #require(try model.engine.perform(CreateNote(body: "82 kg this morning", isPrivate: true),
                                                         by: .user).output)
        let page = Screen(layout: .door, slots: [
            .page: SlotContent(id: "log.page", kind: .list, payload: .list([
                ShellRow(id: note.id.uuidString, title: "82 kg this morning", detail: "82 kg"),
            ])),
        ])
        let item = try #require(map(model, page, route: .door("log", "all")).frame.element(.page)?.items.first)
        #expect(item.isPrivate && item.id == note.id && item.facts.isEmpty)
        #expect(!item.name.contains("82"))
    }

    /// "It" is the thing whose page is open (`AppModel.saidOnPage`).
    @Test func itsPaidIsAboutTheOpenPage() throws {
        let model = model()
        let day = Calendar.current.component(.day, from: AppClock.now)
        let water = try model.engine.perform(AddBill(name: "Water", amount: "40", day: day), by: .user).output
        let page = Screen(layout: .door, slots: [:])
        let open = map(model, page, route: .item("purse", "bills", water.id.uuidString))
        #expect(open.open == water.id && map(model, page, route: .door("purse", "bills")).open == nil)
        #expect(map(model, page, route: .item("purse", "kinds", "kind:lunch")).open == nil)
        #expect(model.saidOnPage("It’s paid", map: open) == "Water, paid")
        #expect(model.saidOnPage("It’s paid", map: open)?.hasPrefix("Already paid today") == true)
        #expect(model.saidOnPage("It’s paid", map: map(model, page, route: .door("purse", "bills")))
            == "Which one is paid? Say it with its name")
        #expect(model.saidOnPage("buy milk", map: open) == nil)
        #expect(MoneyPlan(store: model.store, classes: model.classes, now: AppClock.now).payments(toward: water.id)
            .count
            == 1)
    }

    @Test func herCallsPlayAsTheTapsTheyStandFor() throws {
        let model = model()
        let note = try #require(try model.engine.perform(CreateNote(body: "milk run"), by: .user).output)
        let map = map(model, landing([WallWord(id: "word:\(note.id.uuidString)#1", text: "MILK", weight: 1)]))
        func call(_ name: String, object: UUID? = nil, _ arguments: [String: String] = [:]) -> TessScreenMap.Play? {
            map.play(TesseraTess.ShellIntent(call: name, object: object, arguments: arguments))
        }
        let row = TessScreenMap.Play.intent(.openItem("word:\(note.id.uuidString)#1"))
        #expect(call("openItem", object: note.id) == row)
        #expect(call("openItem", ["item": "milk"]) == row)
        #expect(call("openItem", ["item": "All notes"]) == .intent(.openDoor("all")))
        #expect(call("openDoor", ["door": "due"]) == .intent(.openDoor("due")))
        #expect(call("goBack") == .intent(.back))
        #expect(call("showWindow", ["window": "Due"]) == .window(across: 1, vertical: nil))
        #expect(call("showWindow", ["window": "this week"]) == .window(across: nil, vertical: 1))
        #expect(call("openItem", object: UUID()) == nil && call("openDoor", ["door": "Cellar"]) == nil)
        #expect(call("setLook", ["place": "dial"]) == nil)
    }

    @Test func aRoomsHookNamesTheThingBehindAPlainRow() throws {
        let model = model()
        let routine = try #require(model.todaysRoutine())
        let widget = [WidgetItem(id: "today", header: "Tonight", big: "PUSH A")]
        let hook = TessRoomHook(shown: { id, _ in
            id == "today" ? TessShown(id: id, object: routine.id, name: routine.title) : nil
        })
        let frame = map(model, landing([], widget: widget), route: .landing("deck"), hook: hook).frame
        let item = try #require(frame.element(.widget)?.focused)
        #expect(item.id == routine.id && item.kind == "routine" && item.name == "Push A")
        #expect(ToolPicker.pick("start this", frame: frame).bound?.object == routine.id)
    }

    @Test func bridgesSixScenePlacesEachSayOnlyTheirOwn() throws {
        let model = model()
        let task = try model.engine.perform(CreateTask(title: "Pack the charger"), by: .user).output
        let screen = BridgeRoomContent().screen(for: .landing("bridge"), state: RoomState())
        let thing = TessShown(id: "thing", object: task.id, name: "Pack the charger")
        let places: [Place] = [.title, .switcher, .keystone, .widget, .dial, .actionWord]
        func count(_ hook: TessRoomHook) -> [Place: Int] {
            let frame = map(model, screen, route: .landing("bridge"), hook: hook).frame
            return Dictionary(uniqueKeysWithValues: places.map { place in
                (place, ElementPlace(rawValue: place.rawValue).flatMap { frame.element($0)?.items.count } ?? 0)
            })
        }
        let shown = count(TessRoomHook(scenes: [.widget: [thing]]))
        #expect(shown[.widget] == 1)
        #expect(shown.filter { $0.key != .widget }.values.allSatisfy { $0 == 0 })
        let keystone = count(TessRoomHook(keystone: [thing]))
        #expect(keystone[.keystone] == 1, "keystone fills the keystone place")
        #expect(keystone.filter { $0.key != .keystone }.values.allSatisfy { $0 == 0 }, "and no other scene")
        let both = count(TessRoomHook(keystone: [thing], scenes: [.widget: [thing]]))
        #expect(both[.keystone] == 1 && both[.widget] == 1 && both.values.reduce(0, +) == 2)
    }

    @Test func aFreshTouchIsWhatThisMeans() throws {
        let model = model()
        let note = try #require(try model.engine.perform(CreateNote(body: "milk run"), by: .user).output)
        let screen = landing([WallWord(id: note.id.uuidString, text: "MILK", weight: 1)])
        let touch = TessScreenTouch(place: .keystone, id: note.id.uuidString, at: AppClock.now)
        let frame = map(model, screen, touch: touch).frame
        #expect(frame.referent()?.item.id == note.id)
        #expect(ToolPicker.pick("open this", frame: frame).bound?.object == note.id)
    }

    @Test func theLinkPlaysOnlyWhatTheScreenAnswers() {
        let model = model()
        let map = map(model, landing([]))
        let link = TessScreen()
        var played: [TessScreenMap.Play] = []
        link.play = { played.append($0) }
        link.answer([TesseraTess.ShellIntent(call: "openDoor", arguments: ["door": "Cellar"]),
                     TesseraTess.ShellIntent(call: "goBack")], on: map)
        #expect(played == [.intent(.back)])
        link.answer([TesseraTess.ShellIntent(call: "goBack")], on: nil)
        #expect(played.count == 1)
        let moved = self.map(model, landing([]), route: .door("log", "all"))
        link.read = { moved }
        link.answer([TesseraTess.ShellIntent(call: "goBack")], on: map)
        #expect(played.count == 1, "he moved on while she was thinking")
    }
}
