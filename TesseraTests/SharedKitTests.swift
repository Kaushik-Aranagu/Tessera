import Foundation
import SwiftUI
@testable import Tessera
import Testing

/// What every room's landing shares (the widget, sheets 415 and 417): one-line names, hints that leave once he knows,
/// and one thing after days away.
@MainActor
struct SharedKitTests {
    private func defaults() -> UserDefaults {
        let name = "kit.\(UUID().uuidString)"
        let store = UserDefaults(suiteName: name) ?? .standard
        store.removePersistentDomain(forName: name)
        return store
    }

    // MARK: The widget's name

    private func forms(_ name: String, short: String? = nil) -> [String] {
        WidgetItem(id: "a", header: "", big: name, bigShort: short).bigForms
    }

    @Test func aLongNameGivesWayToAShorterTrueOne() {
        #expect(forms("Black bean tacos", short: "Tacos") == ["Black bean tacos", "Tacos"])
        #expect(forms("Tacos", short: "Tacos") == ["Tacos"])
        #expect(forms("Slow roasted tomatoes with white beans and garlic bread")
            == ["Slow roasted tomatoes with white beans and garlic bread", "Slow roasted tomatoes"])
        #expect(forms("Eggs, milk and bread") == ["Eggs, milk and bread", "Eggs"])
    }

    @Test func aNameIsNeverCutWhereItWouldSaySomethingElse() {
        #expect(forms("Mac and cheese") == ["Mac and cheese"])
        #expect(forms("Overhead cable triceps extension") == ["Overhead cable triceps extension"])
    }

    @Test func aNameOpensWithACapitalUnlessItHasItsOwn() {
        #expect(forms("family in India") == ["Family in India"])
        #expect(forms("iPhone case") == ["iPhone case"])
        #expect(forms("coffee beans", short: "coffee") == ["Coffee beans", "Coffee"])
    }

    @Test func voiceOverSaysTheWholeName() {
        #expect(WidgetItem(id: "a", header: "", big: "Black bean tacos", bigShort: "Tacos")
            .spokenBig == "Black bean tacos")
        #expect(WidgetItem(id: "b", header: "", big: "$315", bigIsNumber: true, isAbout: true)
            .spokenBig == "about $315")
    }

    /// The small picture changes with the widget, so what a room says now has one of its own drawings.
    @Test func everyKindOfItemHasADrawing() {
        let items: [(header: String, big: String, middle: String, room: GlyphKind.Room, kind: GlyphKind)] = [
            ("Best outside", "2 to 5 pm", "It may rain later", .lookout, .sun),
            ("Friday", "20", "Cloudy", .lookout, .sun),
            ("Use first", "Spinach", "Bought Monday", .galley, .bowl),
            ("About due", "Coffee", "Every 2 weeks", .galley, .basket),
            ("Last four weeks", "12", "Two more than the four before", .deck, .ticks),
            ("To do", "Book club", "2 left", .log, .checklist),
            ("Going up", "Bench press", "Up 5 kg", .deck, .barbell),
            ("Goes together", "Read", "Most times after Tea", .watch, .grove),
            ("Before your next pay", "Covered", "Every bill until Friday", .purse, .calendar),
            ("This week", "315", "Food took the most", .purse, .coins),
        ]
        for item in items {
            #expect(
                GlyphKind.pick(header: item.header, big: item.big, middle: item.middle, room: item.room) == item.kind,
                "\(item.header)"
            )
        }
        for room in [GlyphKind.Room.log, .deck, .galley, .watch, .purse] {
            #expect(GlyphKind.pick(header: "Try saying", big: "", middle: "Tess writes it down", room: room) != nil)
        }
    }

    /// A note can be called anything, and it still gets a drawing of the Log's own.
    @Test func whatNoRuleKnowsGetsTheRoomsPlainDrawing() {
        #expect(GlyphKind.drawn(header: "Newest", big: "Apartment", middle: "3 hours ago", room: .log) == .book)
        #expect(GlyphKind.drawn(header: "Newest", big: "Packing", middle: "3 hours ago", room: .log) == .checklist)
        for room in [GlyphKind.Room.log, .lookout, .deck, .galley, .watch, .purse] {
            #expect(GlyphKind.plain(room).room == room)
        }
    }

    /// A room that doesn't name its drawings gets the spark, or a picture from another room.
    @Test func everyRoomNamesItsOwnDrawings() {
        for (id, driver) in ShellRooms.drivers() {
            #expect(driver.glyphRoom != nil, "\(id)")
        }
        #expect(NotesRoomDriver().glyphRoom == .log)
    }

    // MARK: Hints

    @Test func aHintLeavesAfterThreeUsesOfEveryGestureItNames() {
        let hint = RoomHint("Up and down for weight, across for the next lift", .deckWeight, .deckLift,
                            fact: "Bench goes up 2.5 kg tonight")
        let now = Date(timeIntervalSince1970: 1_798_570_800)
        var book = HintBook()
        for _ in 0 ..< 5 {
            book.add(.deckWeight, at: now)
        }
        #expect(hint.line(learned: book.learned(at: now)) == hint.text)
        for _ in 0 ..< 3 {
            book.add(.deckLift, at: now)
        }
        #expect(hint.line(learned: book.learned(at: now)) == hint.fact)
        #expect(RoomHint("Hold it", .meadowHold).line(learned: Set(HintGesture.allCases)) == nil)
        var first = RoomHint("Slide", .wallLean, fact: "A fact")
        first.then = [RoomHint("Hold", .wallJoin)]
        #expect(first.line(learned: []) == "Slide" && first.line(learned: [.wallLean]) == "Hold")
        #expect(first.line(learned: [.wallLean, .wallJoin]) == "A fact")
        #expect(RoomHint("Hold it").line(learned: Set(HintGesture.allCases)) == "Hold it")
    }

    @Test func aHintComesBackAfterThirtyDaysUntilOneUse() {
        let start = Date(timeIntervalSince1970: 1_798_570_800)
        var book = HintBook()
        for _ in 0 ..< 3 {
            book.add(.railPull, at: start)
        }
        let later = start.addingTimeInterval(31 * 86400)
        #expect(book.learned(at: start.addingTimeInterval(29 * 86400)) == [.railPull])
        #expect(book.learned(at: later).isEmpty)
        book.add(.railPull, at: later)
        #expect(book.learned(at: later) == [.railPull])
    }

    @Test func theWordsWaitForTheFingerAndTheUsesAreKept() async throws {
        let store = defaults()
        let hints = HintStore(defaults: store)
        for _ in 0 ..< 3 {
            hints.lifted(.meadowHold)
        }
        #expect(hints.learned.isEmpty, "never at the moment he lets go")
        hints.hold()
        try await Task.sleep(for: HintStore.settles + .milliseconds(300))
        #expect(hints.learned.isEmpty, "never under his finger")
        hints.lifted(nil)
        for _ in 0 ..< 400 where hints.learned.isEmpty {
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(hints.learned == [.meadowHold])
        #expect(HintStore(defaults: store).learned == [.meadowHold])
    }

    @Test func aTouchCountsForTheWayItWent() {
        func way(_ width: Double, _ height: Double) -> HintGesture? {
            HintGesture.way(CGSize(width: width, height: height), across: .railSlide, along: .railPull)
        }
        #expect(way(40, 10) == .railSlide && way(-8, 60) == .railPull && way(6, 12) == nil)
    }

    // MARK: Coming back

    @Test func readingTheAppEveryDayIsNotBeingAway() throws {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_798_570_800))
        func day(_ count: Int) throws -> Date {
            try #require(calendar.date(byAdding: .day, value: count, to: start))
        }
        let store = defaults()
        let away = DaysAway(defaults: store)
        // Nothing known yet: only what he did counts.
        #expect(try away.days(sinceDone: 4, today: day(0)) == 4)
        // He opens it daily and only reads.
        #expect(try away.days(sinceDone: 5, today: day(1)) == 1)
        #expect(try away.days(sinceDone: 6, today: day(2)) == 1)
        // Five days without it, and it holds all day, also when the app starts again.
        #expect(try away.days(sinceDone: 11, today: day(7)) == 5)
        #expect(try DaysAway(defaults: store).days(sinceDone: 11, today: day(7)) == 5)
        // He does something from a widget or by voice while away.
        #expect(try away.days(sinceDone: 1, today: day(12)) == 1)
    }

    @Test func eachRoomOpensWithOneThingOncePerAbsence() throws {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_798_570_800))
        let store = defaults()
        let back = ComingBack(defaults: store)
        back.opened(daysAway: 2, today: today)
        #expect(!back.meets("deck"))
        back.opened(daysAway: 5, today: today)
        #expect(back.meets("deck") && back.meets("purse"))
        back.met("deck")
        back.opened(daysAway: 5, today: today)
        #expect(!back.meets("deck") && back.meets("purse"))
        // The app starts again the same day.
        let again = ComingBack(defaults: store)
        again.opened(daysAway: 5, today: today)
        #expect(!again.meets("deck") && again.meets("purse"))
        // The next day, still with nothing done: the same absence, and it is over.
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: today))
        again.opened(daysAway: 6, today: tomorrow)
        #expect(!again.meets("purse"))
        // A new one starts again.
        let later = try #require(calendar.date(byAdding: .day, value: 20, to: today))
        again.opened(daysAway: 4, today: later)
        #expect(again.meets("deck"))
    }

    @Test func theOneThingTakesTheRoomsWordsAndLeavesTheRest() {
        let thing = RoomBack(id: "today", header: "Where you left it", big: "Just the bench",
                             middle: "Three sets, about 10 minutes",
                             step: ShellStep(id: "start", verb: "Start", object: "just this"))
        let wall = SlotContent(id: "deck.bar", kind: .scene, payload: .scene("deck.bar", label: "Tonight's bar"))
        let tonight = WidgetItem(id: "today", header: "Tonight", big: "Push A", face: .deck)
        let landing = Screen(layout: .landing, slots: [
            .keystone: wall,
            .widget: SlotContent(id: "deck.widget", kind: .widget, payload: .widget([tonight])),
        ])
        let shown = thing.show(on: landing, room: "deck", accent: .blue)
        #expect(shown[.keystone] == wall)
        guard case let .widget(items)? = shown[.widget]?.payload,
              case let .glyph(drawn, _)? = shown[.glyph]?.payload
        else {
            Issue.record("no widget or no picture")
            return
        }
        #expect(items.map(\.big) == ["Just the bench"] && items.first?.face == .deck, "in the room's own lettering")
        #expect(drawn == items.first, "the picture goes with it")
        #expect(shown[.caption]?.payload == .lines([RoomBack.caption]))
        #expect(shown[.needs]?.payload == .lines(RoomBack.needs))
        #expect(shown[.actionWord]?.payload == .action([thing.step], accent: .blue))
        let page = Screen(layout: .door, slots: [.keystone: wall])
        #expect(thing.show(on: page, room: "deck", accent: .blue) == page)
    }
}
