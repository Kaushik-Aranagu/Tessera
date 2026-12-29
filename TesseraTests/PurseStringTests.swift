import Foundation
@testable import Tessera
import Testing

/// The Purse's line (sheet 407): what it shows, what a pull and a slide say, and that it springs back.
@MainActor
struct PurseStringTests {
    private func facts() -> PurseLineFacts {
        PurseLineFacts(values: [3000, 2900, 2800, 2700, 1200, 1100], first: 1, today: 3,
                       bills: [.init(day: 5, name: "Rent", amount: 1450, isPaid: false)], end: 1100, month: 1,
                       year: 2026)
    }

    private func pulled(_ down: CGFloat) -> PurseString {
        let string = PurseString()
        string.show(facts())
        string.down(CGPoint(x: 100, y: 40))
        string.move(CGPoint(x: 100, y: 40 + down), at: 0)
        return string
    }

    @Test func pullingDownTriesASpendAndSpringsBack() {
        let string = pulled(23)
        #expect(string.line == "If you spend about 100 today")
        #expect(string.said.value == 1000)
        string.up(tapped: false)
        for _ in 0 ..< 600 {
            _ = string.step(1.0 / 120, calm: false)
        }
        #expect(string.said.value == 1100)
        #expect(string.step(0.01, calm: false) == .still)
        string.flush()
    }

    @Test func theTryStopsAtSixHundredDownAndFourHundredUp() {
        #expect(pulled(600).tried == 600)
        #expect(pulled(-600).line == "If about 400 comes in today")
    }

    @Test func slidingAcrossReadsADayAndItsBill() {
        let string = PurseString()
        string.show(facts())
        string.down(CGPoint(x: 0, y: 40))
        string.move(CGPoint(x: PurseString.x(5, in: facts()), y: 40), at: 0)
        #expect(string.reading == 5)
        #expect(string.said.words == "by Jan 5")
        #expect(string.line == "Includes rent on Monday, about 1,450")
        string.flush()
    }

    @Test func aPrivateBillIsNeverNamedAndNoPayMeansNoLine() {
        var hidden = facts()
        hidden.bills = [.init(day: 5, name: "", amount: 0, isPaid: false)]
        #expect(hidden.next == nil)
        #expect(!PurseLineFacts().hasLine)
        let string = PurseString()
        string.show(PurseLineFacts())
        string.down(.zero)
        string.move(CGPoint(x: 0, y: 80), at: 0)
        #expect(string.tried == 0)
    }
}
