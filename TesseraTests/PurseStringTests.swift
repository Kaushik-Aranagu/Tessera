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

    @Test func aBillsRowReadsTheLineOnItsDay() {
        let rent = UUID()
        var facts = facts()
        facts.bills = [.init(id: rent, day: 5, name: "Rent", amount: 1450, isPaid: false)]
        let string = PurseString()
        string.show(facts)
        string.point(rent.uuidString)
        #expect(string.said.words == "by \(facts.date(5))" && string.cue.count == 0)
        string.point("closes")
        #expect(string.said.words == "left on \(facts.date(6))")
        string.point("kind:Food")
        #expect(string.said.words == "left on \(facts.date(6))")
    }

    @Test func aBillsWordNeverCrossesTodaysMark() {
        for wide in [20.0, 60, 140] {
            for today in stride(from: 0.0, through: PurseString.width, by: 11.8) {
                for ahead in [0, 11.8, 23.6, 200] {
                    let day = min(today + ahead, PurseString.width)
                    let left = PurseString.wordStart(at: day, wide: wide, today: today)
                    #expect(left >= 0 && left + wide <= PurseString.width + 0.001)
                    #expect(left >= today + 5 || left + wide <= today - 5, "\(wide) \(today) \(day)")
                }
            }
        }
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

    /// Money: pay still to come lifts the line after today, where the big figure stands.
    @Test func aLineThatClimbsOnALaterPayDayPassesUnderTheFigure() {
        let rise = 112.0, room = 56.0
        let lines: [[Double]] = [[3000, 2600, 2200, 1800, 4800, 4700], [3000, 2950, 2900, 2850, 2800, 2750],
                                 [900, -200, 2400]]
        for values in lines {
            let line = PurseLineFacts(values: values, first: 1, today: 2, end: values[values.count - 1])
            let (low, high) = line.scale(rise: rise, underFigure: room, from: 0.48)
            let height = { (value: Double) in (value - low) / (high - low) * rise }
            #expect(height(values[values.count - 1]) <= room + 0.001 && height(values[values.count - 2]) <= room +
                0.001)
            #expect(values.allSatisfy { height($0) >= 0 && height($0) <= rise })
        }
        // A line that has already fallen by then keeps the full height.
        let fallen = PurseLineFacts(values: [3000, 2000, 1500, 800, 700, 600], first: 1, today: 2, end: 600)
        #expect(fallen.scale(rise: rise, underFigure: room, from: 0.48).high == 3000 * 1.03)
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
