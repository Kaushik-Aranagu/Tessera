import CoreGraphics
@testable import Tessera
import Testing

/// The Log's wall (sheet 407): it leans into the thumb and keeps every edge exact.
@MainActor
struct LeaningWallTests {
    private let size = CGSize(width: 354, height: 182)

    private func words(_ count: Int = 9) -> [WallWord] {
        (0 ..< count).map {
            WallWord(id: "w\($0)", text: "Note \($0)", weight: 1 - Double($0) / 20, once: true,
                     firstLine: $0 == 0 ? "Call the plumber" : "")
        }
    }

    private func settle(_ wall: LeaningWall) {
        for _ in 0 ..< 600 {
            _ = wall.step(1.0 / 120, calm: false)
        }
    }

    private func edges(_ wall: LeaningWall) -> CGRect {
        wall.placed().reduce(CGRect.null) { $0.union($1.frame) }
    }

    @Test func theWordUnderTheThumbGrowsAndTheEdgesStay() throws {
        let wall = LeaningWall()
        wall.show(words(), size: size)
        let rest = edges(wall)
        let first = try #require(wall.bricks.first { $0.wordID == "w0" })
        wall.down(CGPoint(x: first.frame.midX, y: first.frame.midY))
        settle(wall)
        let leaned = try #require(wall.placed().first { $0.brick.id == first.id })
        #expect(leaned.frame.height > first.frame.height * 1.2)
        #expect(leaned.opacity > 0.99)
        #expect(wall.placed().contains { $0.opacity < 0.75 })
        #expect(abs(edges(wall).minY - rest.minY) < 0.5)
        #expect(abs(edges(wall).maxY - rest.maxY) < 0.5)
        #expect(abs(edges(wall).maxX - rest.maxX) < 0.5)
        #expect(wall.line == "Call the plumber")
        wall.flush()
    }

    @Test func aTapOpensTheNote() throws {
        let wall = LeaningWall()
        var opened: [String] = []
        wall.open = { opened.append($0) }
        wall.show(words(), size: size)
        let brick = try #require(wall.bricks.last)
        wall.down(CGPoint(x: brick.frame.midX, y: brick.frame.midY))
        wall.up(tapped: true)
        #expect(opened == [brick.wordID])
    }

    @Test func aNewNoteMovesTheWallThenItRests() {
        let wall = LeaningWall()
        wall.show(words(), size: size)
        wall.show(words(10), size: size)
        #expect(wall.step(1.0 / 120, calm: false) == .moving)
        settle(wall)
        #expect(wall.step(1.0 / 120, calm: false) == .still)
    }

    // MARK: Joining two notes (sheet 431)

    private func notes() -> [WallWord] {
        words(9).map {
            var word = $0
            word.joins = true
            return word
        }
    }

    private func middle(_ wall: LeaningWall, _ id: String) throws -> CGPoint {
        let frame = try #require(wall.bricks.first { $0.wordID == id }).frame
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    @Test func aNotePutOnAnotherIsLinkedOnceItHasLanded() throws {
        let wall = LeaningWall()
        var joined: [[String]] = []
        wall.join = { joined.append([$0, $1]) }
        wall.show(notes(), size: size)
        try wall.down(middle(wall, "w1"))
        wall.lift()
        #expect(wall.hand?.id == "w1" && wall.line == "Carry it to another note")
        try wall.move(middle(wall, "w3"), at: 1)
        #expect(wall.line == "Put it on Note 3")
        wall.up(tapped: false)
        #expect(joined.isEmpty, "nothing is saved while the word still moves")
        #expect(wall.taught(CGSize(width: 90, height: 0), seconds: 1) == .wallJoin)
        settle(wall)
        #expect(joined == [["w1", "w3"]] && wall.hand == nil)
    }

    @Test func lettingGoAnywhereElseDoesNothing() throws {
        let wall = LeaningWall()
        var joined = 0
        wall.join = { _, _ in joined += 1 }
        wall.show(notes(), size: size)
        try wall.down(middle(wall, "w1"))
        wall.lift()
        wall.move(CGPoint(x: 100, y: 400), at: 1)
        wall.up(tapped: false)
        settle(wall)
        #expect(joined == 0 && wall.hand == nil)
        // Leaving with a word in the hand puts it back.
        try wall.down(middle(wall, "w1"))
        wall.lift()
        try wall.move(middle(wall, "w3"), at: 1)
        wall.flush()
        #expect(joined == 0 && wall.hand == nil)
    }

    @Test func movingBeforeTheHoldIsReading() async throws {
        let wall = LeaningWall()
        wall.show(notes(), size: size)
        try wall.down(middle(wall, "w1"))
        try wall.move(middle(wall, "w3"), at: 0.1)
        try await Task.sleep(for: .seconds(0.7))
        #expect(wall.hand == nil)
        wall.up(tapped: false)
        #expect(wall.taught(CGSize(width: 90, height: 0), seconds: 1) == .wallLean)
    }

    @Test func onlyANoteLifts() throws {
        let wall = LeaningWall()
        wall.show(words(), size: size)
        try wall.down(middle(wall, "w1"))
        wall.lift()
        #expect(wall.hand == nil)
    }

    @Test func linkedNotesShareAColorAndNothingMoves() throws {
        let wall = LeaningWall()
        var all = notes()
        wall.show(all, size: size)
        settle(wall)
        let before = wall.placed().map(\.frame)
        let lead = try #require(wall.bricks.first { $0.wordID == "w3" })
        let taker = try #require(wall.bricks.first { $0.wordID == "w1" })
        all[1].sharing = "w3"
        all[1].linked = ["Note 3"]
        wall.show(all, size: size)
        #expect(wall.colorIndex(of: taker) == wall.colorIndex(of: lead))
        #expect(wall.placed().map(\.frame) == before)
        #expect(WallCarry.spoken(taker, words: all) == "Note 1, note, linked to Note 3")
    }

    @Test func aGroupTakesTheColorOfTheNoteTheOthersWerePutOn() {
        #expect(WallLinks.sharing(["a": ["b"]]) == ["a": "b"])
        #expect(WallLinks.sharing(["a": ["b"], "c": ["a"]]) == ["a": "b", "c": "b"])
        #expect(WallLinks.sharing(["a": [], "b": []]).isEmpty)
        #expect(WallLinks.sharing(["a": ["b"], "b": ["a"]]).count == 1)
    }

    @Test func theLineBesideUndoStaysWhole() {
        #expect(WallLinks.line("Lamp repair", "Weekend") == "Lamp repair and Weekend, linked")
        #expect(WallLinks.line("Bench Press felt heavy", "Narrower was better") == "Linked to Narrower was better")
    }
}
