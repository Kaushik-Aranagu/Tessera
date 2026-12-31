import Foundation
@testable import Tessera
import TesseraCore
import Testing

/// The Log's switcher: every word it offers has something behind it, and turning it changes the widget.
@MainActor
struct LogWindowTests {
    private let now = Date(timeIntervalSince1970: 1_798_675_200)

    private func back(_ thing: String, _ words: String, more: String = "") -> NotesBack.Back {
        NotesBack.Back(id: UUID(), thing: UUID(), thingName: thing, words: words, more: more,
                       written: now.addingTimeInterval(-3 * 86400))
    }

    private func pages(_ lists: [(id: String, title: String, open: Int, done: Int)]) -> LogPages {
        var pages = LogPages()
        pages.doors["all"] = .init(line: "", rows: lists.map { LevelRow(id: $0.id, title: $0.title) })
        for list in lists {
            let lines = (0 ..< list.open + list.done).map {
                ChecksBody.Line(id: UUID(), text: "Thing \($0)", done: $0 >= list.open)
            }
            pages.items[list.id] = .init(kind: .list(UUID(), lines: lines), title: list.title, line: "", facts: [])
        }
        return pages
    }

    @Test func aNoteForTodayNamesItsThingAndKeepsItsWordsWhole() throws {
        let window = try #require(LogWindow.forToday(
            [back("Bench Press", "Felt heavy on the third set, maybe the grip", more: "Narrower next time")], now: now
        ))
        #expect(window.line == "A note for today", "the widget already names the thing")
        let item = try #require(window.items.first)
        #expect(item.big == "Bench Press" && item.header.hasPrefix("Written "))
        #expect(!item.header.contains("today"), "the switching word says it")
        #expect(item.middle == "Felt heavy on the third set, maybe the grip" && item.small == "Narrower next time")
        let alone = LogWindow.forToday([back("Bench Press", "Felt heavy.")], now: now)?.items.first
        #expect(alone?.middle == "Felt heavy" && alone?.small == "Tap to open it")
        #expect(LogWindow.forToday([], now: now) == nil)
        #expect(LogWindow.forToday([back("A thing", "x"), back("B thing", "y")], now: now)?.line == "2 notes for today")
    }

    @Test func timesAreTheHousesOwn() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let earlier = now.addingTimeInterval(-3600)
        #expect(LogPages.when(earlier, now: now, calendar: calendar) == HouseTime.clock(earlier, calendar: calendar))
        #expect(NotesCopy.when(now.addingTimeInterval(-90), now: now, spoken: true) == "1 minute ago")
        #expect(NotesCopy.when(now.addingTimeInterval(-150), now: now, spoken: true) == "2 minutes ago")
    }

    @Test func aPinnedRowSaysWhenItLastChanged() throws {
        let row = LevelRow(id: "note:a", title: "Garage", value: "Mon", sub: "A note, 9 words")
        let window = try #require(LogWindow.rows("Pinned", [row], many: { "\($0)" },
                                                 small: { "Last changed \($0.value)" }))
        #expect(window.items.first?.middle == "A note, 9 words" && window.items.first?.small == "Last changed Mon")
    }

    @Test func toDoHoldsOnlyListsWithSomethingWaiting() throws {
        var all = pages([("list:trip", "Trip", 2, 1), ("list:done", "Done", 0, 3), ("list:bag", "Gym bag", 9, 0)])
        all.resting = ["list:bag"]
        let window = try #require(LogWindow.left(in: all))
        #expect(window.items.map(\.id) == ["list:trip"] && window.line == "Trip, 2 left")
        #expect(window.items.first?.middle == "2 left" && window.items.first?.small == "Next, Thing 0")
        #expect(window.items.first?.big == "Trip", "a name is handed over whole")
        #expect(LogWindow.left(in: pages([("list:done", "Done", 0, 3)])) == nil)
    }

    @Test func withSeveralListsTheLastOneTouchedIsNamed() {
        let all = pages([("list:trip", "Trip", 2, 1), ("list:garden", "Garden", 4, 0)])
        #expect(LogWindow.left(in: all)?.line == "Trip, 2 left")
    }

    @Test func aDayWithNothingWrittenOffersALineToSay() {
        let window = LogWindow.trySaying()
        #expect(window.items.map(\.id) == [LogWindow.sayItem] && window.items.first?.strikeable == false)
    }

    @Test func afterDaysAwayTheListHeWasInComesFirst() throws {
        var all = pages([("list:new", "New", 3, 0), ("list:trip", "Trip", 2, 1)])
        let list = try #require(LogWindow.leftOff(in: all))
        #expect(list.id == "list:trip" && list.big == "Trip" && list.middle == "Next, Thing 0")

        all = pages([("list:new", "New", 3, 0), ("list:x", RecipeStock.privateItem, 2, 1)])
        #expect(LogWindow.leftOff(in: all) == nil, "nothing started, nothing written")
        all.doors["all"]?.rows.append(LevelRow(id: "note:a", title: "Sleep is training too"))
        all.items["note:a"] = .init(kind: .note(UUID(), text: ""), title: "Sleep is training too", line: "", facts: [])
        #expect(LogWindow.leftOff(in: all)?.id == "note:a", "with no list started, the last note")
    }

    @Test func theWelcomeBacksThirdLineIsTrueAndNew() {
        func list(_ open: Int, _ done: Int) -> String? {
            LogWindow.leftOff(in: pages([("list:a", "Trip", open, done)]))?.small
        }
        #expect(list(2, 2) == "Half of it is done" && list(2, 3) == "More than half is done")
        #expect(list(3, 1) == "Already started" && list(1, 1) == "The last thing on it")

        func note(_ title: String, _ text: String, sub: String = "") -> String? {
            var all = LogPages()
            all.doors["all"] = .init(line: "", rows: [LevelRow(id: "note:a", title: title, sub: sub)])
            all.items["note:a"] = .init(kind: .note(UUID(), text: text), title: title, line: "", facts: [])
            return LogWindow.leftOff(in: all)?.small
        }
        #expect(note("Garage", "Measure the door first.") == "Measure the door first")
        #expect(note("Garage", "Sweep the garage") == "Sweep the garage", "mentioning the title isn't repeating it")
        #expect(note("Narrower was better", "Narrower was better", sub: "About Bench Press") == "About Bench Press")
        #expect(note("Narrower was better", "Narrower was better", sub: "A note, 3 words") == "3 words long")
        #expect(note("Garage", "Measure the door before ordering any of the shelves") == "9 words long")
    }

    @Test func aPrivateListIsLeftOut() {
        #expect(LogWindow.left(in: pages([("list:x", RecipeStock.privateItem, 2, 0)])) == nil)
        let lines = ["Private item", "Socks", "T-shirts"].map { ChecksBody.Line(id: UUID(), text: $0, done: false) }
        #expect(LogWindow.leftLine(lines) == "3 left, Socks and T-shirts")
    }

    @Test func aLongTitleHasAShorterTrueNameAndAShortOneHasNone() {
        let title = "Bench Press felt heavy on the third set"
        #expect(LogWindow.shortName(title) == "Bench Press felt heavy")
        #expect(LogWindow.shortName("Garage gym") == nil)
    }

    @Test func turningTheSwitcherChangesTheWidgetAndNeverLeavesItEmpty() {
        var facts = NotesRoomContent.Facts()
        facts.windows = [
            LogWindow(name: LogWindow.newest, line: "One", items: (0 ..< 4).map {
                WidgetItem(id: "n\($0)", header: "", big: "")
            }),
            LogWindow(name: LogWindow.toDo, line: "Two", items: [WidgetItem(id: "list:a", header: "", big: "")]),
        ]
        let content = NotesRoomContent(facts: facts)
        func screen(_ across: Int, widget: Int = 0) -> Screen {
            content.screen(for: .landing("log"), state: RoomState(switcherIndex: across, widgetIndex: widget))
        }
        func ids(_ screen: Screen) -> [String] {
            guard case let .widget(items)? = screen[.widget]?.payload else { return [] }
            return items.map(\.id)
        }
        #expect(ids(screen(0)) == ["n0", "n1", "n2", "n3"])
        #expect(ids(screen(1)) == ["list:a"])
        #expect(ids(screen(7)).count == 4, "a word that is gone falls back to the first")
        guard case let .glyph(item, _)? = screen(1, widget: 3)[.glyph]?.payload else {
            Issue.record("the glyph goes with the widget")
            return
        }
        #expect(item.id == "list:a")
    }

    @Test func anEmptyListOffersAddingFirst() {
        var facts = NotesRoomContent.Facts()
        facts.pages = pages([("list:new", "New", 0, 0)])
        let screen = NotesRoomContent(facts: facts).screen(for: .item("log", "all", "list:new"), state: RoomState())
        guard case let .action(steps, _)? = screen[.actionWord]?.payload else {
            Issue.record("a list has a foot action")
            return
        }
        #expect(steps.map(\.id) == ["addLine"])
    }
}
