import CoreGraphics
@testable import Tessera
import Testing

struct WordWallLayoutTests {
    private func advance(_ text: String) -> CGFloat {
        CGFloat(text.count) * 0.68
    }

    private func words(_ names: [String]) -> [WallWord] {
        names.enumerated().map { WallWord(id: "w\($0.offset)", text: $0.element, weight: 1 - Double($0.offset) * 0.03) }
    }

    @Test func bricksStayInsideAndReachBothEdges() {
        let size = CGSize(width: 354, height: 220)
        let names = ["Plumber", "Ideas", "Trip", "Bar felt heavy", "Rent", "Pasta", "Gift", "Call mom", "Sleep",
                     "Books", "Tax", "Garden", "Dentist", "Paint"]
        let bricks = WordWallLayout.pack(words: words(names), size: size, advance: advance)
        #expect(!bricks.isEmpty)
        for brick in bricks {
            #expect(brick.frame.minX >= -0.01 && brick.frame.maxX <= size.width + 0.5)
            #expect(brick.frame.minY >= -0.01 && brick.frame.maxY <= size.height + 0.5)
            #expect(brick.fontSize >= WordWallLayout.minimumSize)
        }
        let rows = Dictionary(grouping: bricks) { $0.frame.minY }
        for row in rows.values {
            #expect(abs((row.map(\.frame.maxX).max() ?? 0) - size.width) < 0.5)
            #expect(abs(row.map(\.frame.minX).min() ?? 1) < 0.5)
        }
    }

    @Test func noTwoBricksOverlap() {
        let bricks = WordWallLayout.pack(words: words(["One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight"]),
                                         size: CGSize(width: 354, height: 220), advance: advance)
        for (index, one) in bricks.enumerated() {
            for other in bricks[(index + 1)...] {
                #expect(!one.frame.insetBy(dx: 0.1, dy: 0.1).intersects(other.frame.insetBy(dx: 0.1, dy: 0.1)))
            }
        }
    }

    @Test func neighbouringColoursDiffer() {
        let bricks = WordWallLayout.pack(words: words(["A1", "B22", "C333", "D4444", "E55555", "F6", "G77"]),
                                         size: CGSize(width: 354, height: 220), advance: advance)
        for pair in zip(bricks, bricks.dropFirst()) {
            #expect(pair.0.colorIndex != pair.1.colorIndex)
        }
    }

    @Test func fewWordsStillFillTheWall() {
        let bricks = WordWallLayout.pack(
            words: words(["Rent"]),
            size: CGSize(width: 354, height: 220),
            advance: advance
        )
        #expect(bricks.count == 1)
        #expect(bricks[0].fontSize == WordWallLayout.maximumSize)
    }

    @Test func emptyWallIsEmpty() {
        #expect(WordWallLayout.pack(words: [], size: CGSize(width: 354, height: 220), advance: advance).isEmpty)
    }
}

struct WordWallFewTests {
    private func advance(_ text: String) -> CGFloat {
        CGFloat(text.count) * 0.62
    }

    private let size = CGSize(width: 354, height: 182)

    private func pack(_ titles: [String]) -> [WallBrick] {
        let words = titles.enumerated().map {
            WallWord(id: "w\($0.offset)", text: $0.element, weight: 1 - Double($0.offset) * 0.1, once: true,
                     areas: ["Training", "Home"], firstLine: "Heavy third set today and slept badly")
        }
        return WordWallLayout.pack(words: words, size: size, advance: advance)
    }

    @Test(arguments: [["Weekend"], ["Weekend", "Apartment"],
                      ["Weekend", "Apartment", "Bench Press felt heavy on the third set", "Sleep is training too"]])
    func eachTitleOnceWholeInsideTheBandAndNeverOverlapping(_ titles: [String]) {
        let bricks = pack(titles)
        for (index, title) in titles.enumerated() {
            let lines = bricks.filter { $0.wordID == "w\(index)" && $0.id.contains("#") && !isFiller($0, titles) }
            #expect(lines.map(\.text).joined(separator: " ").contains(title))
        }
        for brick in bricks {
            #expect(brick.fontSize >= WordWallLayout.minimumSize - 0.01)
            #expect(brick.frame.maxX <= size.width + 0.5 && brick.frame.maxY <= size.height + 0.5)
        }
        for (index, one) in bricks.enumerated() {
            for other in bricks[(index + 1)...] {
                #expect(!one.frame.insetBy(dx: 0.1, dy: 0.1).intersects(other.frame.insetBy(dx: 0.1, dy: 0.1)))
            }
        }
    }

    private func isFiller(_ brick: WallBrick, _ titles: [String]) -> Bool {
        brick.isHidden && !titles.contains { $0.contains(brick.text) }
    }
}
