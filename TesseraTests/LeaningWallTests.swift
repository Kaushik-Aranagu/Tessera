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
}
