import Foundation
@testable import Tessera
import Testing

struct WatchPagesTests {
    private let calendar = Calendar(identifier: .gregorian)
    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 18))!
    }

    private func item(_ name: String, grove: String = "body", minute: Int? = nil, done: Bool = false,
                      thirsty: Bool = false) -> WatchPages.Item
    {
        WatchPages.Item(id: UUID(), name: name, grove: grove, minute: minute, doneAt: done ? now : nil,
                        thirsty: thirsty)
    }

    @Test func theNextOneLeadsThenThirstyThenTheRestThenDone() {
        let items = [item("Read", minute: 1260), item("Journal", thirsty: true), item("Walk", minute: 1080),
                     item("Tidy", done: true)]
        #expect(WatchPages.ordered(items).map(\.name) == ["Walk", "Journal", "Read", "Tidy"])
    }

    @Test func theTodayLineCountsItsOwnRows() {
        let items = [item("Walk", minute: 1080), item("Tidy", done: true)]
        let page = WatchPages.page("today", items: items, now: now, calendar: calendar)
        #expect(page.line == "1 tended, 1 to go" && page.rows.count == 2)
        #expect(WatchPages.page("mind", items: items, now: now, calendar: calendar).line == "Nothing planted here yet")
    }

    @Test func rowsSayTheirState() {
        let thirsty = WatchPages.row(item("Journal", thirsty: true), now: now, calendar: calendar)
        #expect(thirsty.value == "thirsty" && thirsty.state == .late && thirsty.sub == "Not done yet")
        let next = WatchPages.row(item("Walk", minute: 1080), now: now, calendar: calendar)
        #expect(next.value == "6:00" && next.sub == "Around 6:00 pm")
        var hidden = item("Private routine", minute: 1080)
        hidden.isPrivate = true
        let row = WatchPages.row(hidden, now: now, calendar: calendar)
        #expect(row.value.isEmpty && row.sub.isEmpty && row.isPrivate)
    }

    @Test func thePageCountsTheWeekItDraws() throws {
        var walk = item("Walk", minute: 1080)
        let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 4)))
        walk.days = [monday]
        let page = WatchPages.itemPage(walk, accent: .black, now: now, calendar: calendar)
        guard case let .week(week) = page.body else { Issue.record("expected the week"); return }
        #expect(week.days.first?.word == "tended" && week.days.count == 7)
        #expect(page.facts[1].number == "1" && page.facts[1].label == "this week")
        #expect(week.days.filter(\.isToday).map(\.word) == ["today"])
    }
}
