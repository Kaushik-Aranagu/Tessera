import Foundation
@testable import TesseraCore
import Testing

/// The doors behind a room he made, and changing what it keeps.
extension StartTrackingTests {
    private func pages(_ name: String) throws -> TrackedPages {
        let room = try #require(book.room(named: name))
        return try #require(TrackedPages(book.document(of: room), bind: bind))
    }

    @Test func aDoorForEachPickNewestFirstThenEveryOneThenWhatItKeeps() throws {
        try engine.perform(coffee, by: .tess)
        try engine.perform(LogThing(kind: "Coffee", values: ["cups": "1", "kind": "Espresso", "when": "yesterday"]), by: .tess)
        try engine.perform(LogThing(kind: "Coffee", values: ["cups": "1", "kind": "Flat white", "when": "yesterday"]), by: .tess)
        let pages = try pages("Coffee")
        #expect(pages.doors.map(\.name) == ["Flat white", "Espresso", "Every coffee", "What it keeps"])
        #expect(pages.doors[0].lines == ["3 cups", "Last one \(time(now))"])
        #expect(pages.doors[1].lines.first == "1 cup")
        #expect(pages.doors[3].lines == ["Cups", "Kind", "When"])
        let flat = pages.rows(of: pages.doors[0])
        #expect(flat.map(\.value) == ["2", "1"] && flat.map(\.unit) == ["cups", "cup"])
        #expect(flat[0].title == time(now) && flat[0].sub.isEmpty)
        let every = pages.rows(of: pages.doors[2])
        #expect(every.count == 3 && every[0].title == "Flat white" && every[0].sub == time(now))
        #expect(pages.keeps.map(\.hint) == ["a number, in cups", "flat white, espresso or filter", "on its own"])
        #expect(pages.keeps.map(\.canGo) == [true, true, false] && pages.keeps[1].recent.first == "Flat white")
    }

    @Test func aKindWithNoPickHasADoorForEachThing() throws {
        try engine.perform(plants, by: .tess)
        let pages = try pages("Plants")
        #expect(pages.doors.map(\.name) == ["Fern", "Orchid", "Every plant", "What it keeps"])
        #expect(pages.doors[0].lines == ["6 days"] && pages.doors[1].lines == ["1 day"])
        #expect(pages.doors[2].lines == ["Fern", "Orchid"])
    }

    @Test func anEmptyRoomHasOnlyWhatItKeeps() throws {
        var first = coffee
        first.first = []
        try engine.perform(first, by: .tess)
        let pages = try pages("Coffee")
        #expect(pages.doors.map(\.kind) == [.keeps] && pages.keeps.allSatisfy { $0.said == 0 && $0.count == 0 })
    }

    @Test func addingADetailIsOneUndoAndItsRoomShowsIt() throws {
        try engine.perform(coffee, by: .tess)
        let done = try engine.perform(ChangeKeeps(kind: "coffees", add: [TrackedField(name: "size", kind: .text)]),
                                      by: .tess, pending: true)
        #expect(done.output.say == "Size, added")
        #expect(try pages("Coffee").keeps.map(\.name).contains("Size"))
        try engine.discard(done.record)
        #expect(try !pages("Coffee").keeps.map(\.name).contains("Size"))
    }

    @Test func takingADetailOutKeepsWhatHeSaidAndPuttingItBackShowsItAgain() throws {
        try engine.perform(coffee, by: .tess)
        try engine.perform(ChangeKeeps(kind: "Coffee", out: ["Kind"]), by: .user)
        let read = try reading("Coffee")
        #expect(read.pick == nil && read.pickName == nil && read.line == "2 cups today")
        #expect(read.details.map(\.name) == ["Cups", "When"])
        let gone = try pages("Coffee")
        #expect(gone.doors.map(\.name) == ["Every coffee", "What it keeps"])
        #expect(gone.keeps.first { $0.key == "kind" }?.isOut == true && gone.keeps[1].recent == ["Flat white"])
        // Asked for again by name, it comes back with what it held.
        let back = try engine.perform(ChangeKeeps(kind: "Coffee", add: [TrackedField(name: "Kind", kind: .text)]), by: .tess)
        #expect(back.output.say == "Kind, back")
        #expect(try reading("Coffee").pick == "Flat white")
    }

    @Test func withItsNumberTakenOutTheRoomCountsThem() throws {
        try engine.perform(coffee, by: .tess)
        try engine.perform(ChangeKeeps(kind: "Coffee", out: ["cups"]), by: .user)
        let read = try reading("Coffee")
        #expect(read.value == 1 && read.caption == "Coffee so far")
    }

    @Test func aRoomWithADetailOutStillTakesOtherChanges() throws {
        try engine.perform(coffee, by: .tess)
        try engine.perform(ChangeKeeps(kind: "Coffee", out: ["Kind"]), by: .user)
        let patch = RoomPatch(room: "Coffee", say: "Coffee, green", ops: [.init(op: "look", trait: "color", value: "pine")])
        guard case .applied = try RoomPatcher.apply(patch, sentence: "Make it green", engine: engine) else {
            Issue.record("the change goes through")
            return
        }
        #expect(try reading("Coffee").pick == nil)
    }

    @Test func whatItCannotKeepIsSaidPlainly() throws {
        try engine.perform(coffee, by: .tess)
        #expect(refusal(ChangeKeeps(kind: "Coffee", out: ["when"])) == "When is kept for every one")
        #expect(refusal(ChangeKeeps(kind: "Coffee", add: [TrackedField(name: "Price", kind: .number)]))
            == StartTracking.wallLine)
        #expect(refusal(ChangeKeeps(kind: "Coffee", add: [TrackedField(name: "Cups", kind: .number)]))
            == "Coffee already keeps cups")
        #expect(refusal(ChangeKeeps(kind: "Coffee", out: ["Size"])) == "Coffee doesn't keep size")
        #expect(refusal(ChangeKeeps(kind: "Coffee")) == "Say what to add or take out")
        #expect(refusal(ChangeKeeps(kind: "Tea", out: ["Kind"])) == "You don't keep track of tea yet")
        let many = (1 ... 5).map { TrackedField(name: "Note \($0)", kind: .text) }
        #expect(refusal(ChangeKeeps(kind: "Coffee", add: many)) == "Coffee keeps 6 things at most, take one out first")
        #expect(try pages("Coffee").keeps.count == 3, "a refusal leaves nothing behind")
    }
}
