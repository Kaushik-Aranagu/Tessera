import Foundation
@testable import Tessera
import TesseraCore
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
        #expect(WatchPages.ordered(items, now: now).map(\.name) == ["Walk", "Journal", "Read", "Tidy"])
    }

    @Test func theTodayLineCountsItsOwnRows() {
        let items = [item("Walk", minute: 1080), item("Tidy", done: true)]
        let page = WatchPages.page("today", items: items, now: now, calendar: calendar)
        #expect(page.line == "1 tended, 1 to go" && page.rows.count == 2)
        #expect(WatchPages.page("mind", items: items, now: now, calendar: calendar).line == "Nothing planted here yet")
    }

    @Test func notNowTakesItOffTodayAndBackAgain() {
        var walk = item("Walk", minute: 1080)
        let read = item("Read", minute: 1100), tidy = item("Tidy", done: true)
        let before = WatchPages.page("today", items: [walk, read, tidy], now: now, calendar: calendar)
        let held = before.rows.compactMap { UUID(uuidString: $0.id) }
        walk.isLater = true
        let items = [walk, read, tidy]
        let page = WatchPages.page("today", items: items, now: now, held: held, calendar: calendar)
        #expect(page.rows.map(\.title) == ["Read", "Tidy"] && page.line == "1 tended, 1 to go")
        #expect(WatchPages.lead(items, now: now)?.name == "Read")
        #expect(WatchWords.next(.evening, WatchPages.entries(items, now: now))?.name == "Read")
        // Its own grove still has it, only not as the next one.
        #expect(WatchPages.page("body", items: items, now: now, calendar: calendar).rows.count == 3)
        #expect(WatchPages.page("body", items: items, now: now, calendar: calendar).line == "Read is next")
        // Put off is not done.
        let rest = [walk, tidy]
        #expect(WatchPages.page("today", items: rest, now: now, calendar: calendar).line == "Nothing more today")
        #expect(WatchPages.doorLines("today", rest, now: now) == ["Nothing more today"])
        #expect(WatchWords.needs(.evening, WatchPages.entries(rest, now: now)).first == "Nothing this evening")
        // Undo puts it back where it was.
        walk.isLater = false
        #expect(WatchPages.page("today", items: [walk, read, tidy], now: now, held: held, calendar: calendar)
            == before)
    }

    /// Sheet 419: the open row's line adds something to its name and its value.
    @Test func theLineUnderARowNeverSaysItsValueAgain() {
        var weekly = item("Tidy", minute: 1110)
        weekly.daily = false
        weekly.dueToday = false
        weekly.weekdays = [1]
        let sunday = WatchPages.row(weekly, now: now, calendar: calendar)
        #expect(sunday.value == "Sun" && sunday.sub == "Usually around 6:30 pm")
        weekly.minute = nil
        #expect(WatchPages.row(weekly, now: now, calendar: calendar).sub == "Once a week")
        #expect(WatchPages.row(item("Tidy", done: true), now: now, calendar: calendar).sub.hasPrefix("At "))
        var resting = item("Walk")
        resting.pausedUntil = now
        #expect(WatchPages.row(resting, now: now, calendar: calendar).sub.hasPrefix("Until "))
        var read = item("Read after Journal", minute: 1310)
        read.after = WatchPages.Before(name: "Journal")
        let row = WatchPages.row(read, now: now, calendar: calendar)
        #expect(row.short == "Read" && row.sub == "Every day")
    }

    @Test func aPageOpensOnTheNextOne() {
        // Journal needs care and is held on top; Walk is the one to do next.
        let journal = item("Journal", thirsty: true), walk = item("Walk", minute: 1080)
        let page = WatchPages.page("today", items: [walk, journal], now: now, held: [journal.id, walk.id],
                                   calendar: calendar)
        #expect(page.rows.first?.title == "Journal" && page.next == walk.id.uuidString)
        #expect(WatchPages.page("today", items: [item("Tidy", done: true)], now: now, calendar: calendar).next == nil)
    }

    @Test func whatIsSaidAboutOneAfterDaysAway() {
        #expect(WatchPages.about(item("Stretch", minute: 430)) == "Usually around 7:10 am")
        var old = item("Stretch")
        #expect(WatchPages.about(old) == nil)
        old.days = [now]
        #expect(WatchPages.about(old) == "1 day in all")
        old.isPrivate = true
        #expect(WatchPages.about(old) == nil)
    }

    @Test func aRowSwipesBothWaysOnlyWhereThePageSaysSo() {
        #expect(RankedPageData(rows: [], accent: .black).sides.isEmpty)
        #expect(RankedPageData(rows: [], accent: .black, swipes: true).sides == .leading)
        #expect(RankedPageData(rows: [], accent: .black, swipes: true, swipesLeft: true).sides == .both)
    }

    @Test func rowsSayTheirState() {
        let thirsty = WatchPages.row(item("Journal", thirsty: true), now: now, calendar: calendar)
        #expect(thirsty.value == "thirsty" && thirsty.state == .late && thirsty.sub == "Not done yet")
        let next = WatchPages.row(item("Walk", minute: 1080), now: now, calendar: calendar)
        #expect(next.value == "6" && next.unit == "pm" && next.sub == "Every day")
        var long = item("Walk", minute: 1080)
        long.length = 20
        #expect(WatchPages.row(long, now: now, calendar: calendar).sub == "About 20 minutes")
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

    // MARK: What it comes right after, and the hours it happens

    /// Journal at 9:30 pm and Read twenty minutes later, December 10 to 25; Read's pattern read by the engine.
    private func evening(journalDone: Date? = nil) -> WatchPages.Item {
        let journal = UUID(), read = UUID()
        func runs(_ hour: Int, _ minute: Int) -> [RoutineRun] {
            (10 ... 25).map { day in
                .tended(at: calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour,
                                                               minute: minute))!)
            }
        }
        let patterns = RoutinePattern.all([journal: runs(21, 30), read: runs(21, 50)], now: now, calendar: calendar)
        var item = WatchPages.Item(id: read, name: "Read", grove: "mind", minute: 21 * 60 + 50, length: 20)
        item.pattern = patterns[read] ?? .none
        item.after = .init(id: journal, name: "Journal", doneAt: journalDone, moments: patterns[journal]?.moments ?? [])
        return item
    }

    @Test func aRowSaysWhatItComesAfter() {
        #expect(WatchPages.row(evening(), now: now, calendar: calendar).sub == "After Journal")
        let cued = WatchPages.row(evening(journalDone: now.addingTimeInterval(-600)), now: now, calendar: calendar)
        #expect(cued.sub == "Journal is done, now this")
    }

    @Test func theOneBeforeItBeingDoneMakesItNext() {
        let walk = item("Walk", minute: 1080)
        let late = evening(journalDone: now.addingTimeInterval(-600))
        #expect(WatchPages.ordered([walk, late], now: now).map(\.name) == ["Read", "Walk"])
        #expect(WatchPages.ordered([walk, evening()], now: now).map(\.name) == ["Walk", "Read"])
        // Two hours on, the moment has passed.
        let passed = evening(journalDone: now.addingTimeInterval(-7200))
        #expect(WatchPages.ordered([walk, passed], now: now).map(\.name) == ["Walk", "Read"])
        let entry = WatchPages.entries([walk, late], now: now).first
        #expect(entry?.name == "Read" && entry?.isCued == true && entry?.after == "Journal")
        #expect(WatchPages.lead([walk, late], now: now)?.id == late.id)
    }

    @Test func itsPageGrowsTheHoursItHappens() {
        let page = WatchPages.itemPage(evening(), accent: .black, now: now, calendar: calendar)
        guard case let .grown(grown) = page.body else { Issue.record("expected the grass"); return }
        #expect(grown.blades.count == 16 && grown.before.count == 16)
        #expect(grown.blades.last?.words.hasSuffix(", 9:50 pm, right after Journal") == true)
        #expect(grown.facts.map(\.words) == ["Around 9:50 pm", "Journal, nearly always"])
        #expect(grown.hours.count <= 5 && grown.hours.map(\.word).contains("9:30 pm"))
    }

    @Test func theWidgetTellsNewsAboutAnotherRoutine() {
        let read = evening()
        var walk = item("Walk", minute: 1080), hidden = read
        walk.days = [now, now.addingTimeInterval(-86400)]
        hidden.isPrivate = true
        let news = WatchPages.widget([walk, read, item("Tidy")], lead: walk, accent: .black, now: now,
                                     calendar: calendar)
        #expect(news.map(\.big) == ["Read", "Walk"])
        #expect(news.map(\.middle) == ["Nearly always after Journal", "2 days in all"])
        #expect(news.allSatisfy { !$0.strikeable && $0.small != $0.middle })
        let first = WatchPages.dayWord(now.addingTimeInterval(-86400), now: now, calendar: calendar)
        #expect(news.map(\.small) == ["Usually around 9:50 pm", "The first on \(first)"])
        #expect(news.first?.middleShort == "After Journal" && news.first?.smallShort == "Around 9:50 pm")
        var old = item("Read after Journal")
        old.days = [now]
        let long = WatchPages.widget([old], lead: nil, accent: .black, now: now).first
        #expect(long?.big == "Read after Journal" && long?.bigShort == "Read" && long?.small.isEmpty == true)
        #expect(WatchPages.widget([hidden, item("Tidy")], lead: nil, accent: .black, now: now).isEmpty)
    }

    @Test func howOftenIsSaidInWords() {
        let journal = UUID(), read = UUID()
        func runs(_ days: Range<Int>, _ minute: Int) -> [RoutineRun] {
            days.map { .tended(at: calendar.date(from: DateComponents(year: 2026, month: 12, day: $0, hour: 21,
                                                                      minute: minute))!) }
        }
        func pattern(_ after: Int) -> RoutinePattern {
            RoutinePattern.all([journal: runs(10 ..< 10 + after, 30), read: runs(10 ..< 20, 50)], now: now,
                               calendar: calendar)[read] ?? .none
        }
        #expect([10, 8, 5, 2, 0].map { WatchPages.often(pattern($0), after: journal) }
            == ["Nearly always", "Nearly always", "Most times", "Sometimes", nil])
    }

    /// One short thing that fits now, for the first look after days away.
    @Test func theSmallThingFitsThisPartOfTheDay() {
        func short(_ name: String, _ length: Int, _ minute: Int?) -> WatchPages.Item {
            var made = item(name, minute: minute)
            made.length = length
            return made
        }
        let items = [short("Stretch", 8, 1140), short("Sort", 3, 480), short("Read", 40, 1140), short("Water", 10, nil)]
        #expect(WatchPages.small(items, now: now, calendar: calendar)?.name == "Stretch")
        #expect(WatchPages.small([items[1], items[2]], now: now, calendar: calendar) == nil)
    }

    @Test func theFactCountsEveryTimeAndLeavesPrivateOnesOut() {
        var read = item("Read"), hidden = item("Private routine")
        read.days = Set((0 ..< 12).map { now.addingTimeInterval(Double($0) * -86400) })
        hidden.isPrivate = true
        hidden.days = [now.addingTimeInterval(-90 * 86400)]
        let fact = WatchPages.fact([read, hidden], now: now, calendar: calendar)
        #expect(fact?.hasPrefix("12 times in all, the first on ") == true && fact?.hasSuffix(" 15") == true)
        #expect(WatchPages.fact([hidden, item("Walk")], now: now, calendar: calendar) == nil)
    }

    @Test func aGroveNamesItsOwnAndTodayWhatIsOpen() {
        let items = [item("Walk", minute: 1080), item("Tidy", grove: "home", done: true)]
        #expect(WatchPages.doorLines("today", items, now: now) == ["Walk"])
        #expect(WatchPages.doorLines("home", items, now: now) == ["Tidy"])
        #expect(WatchPages.doorLines("today", [items[1]], now: now) == ["All done today"])
        #expect(WatchPages.doorLines("today", [], now: now).isEmpty)
    }

    @Test func whatHeChoseShowsBeforeItHasHappened() {
        var walk = evening()
        walk.after = .init(name: "dinner")
        #expect(WatchPages.row(walk, now: now, calendar: calendar).sub == "After dinner")
        let grown = WatchPages.grown(walk, now: now, calendar: calendar)
        #expect(grown?.facts.map(\.words).contains("Dinner") == true && grown?.before.isEmpty == true)
        #expect(!WatchPages.isCued(walk, now: now))
    }

    @Test func aPrivateRoutineGrowsNothing() {
        var hidden = evening()
        hidden.isPrivate = true
        #expect(WatchPages.grown(hidden, now: now, calendar: calendar) == nil)
    }

    @Test func aFingerReachesBladesFromTheSameMinute() {
        let grown = GrownBody(blades: (0 ..< 4).map { .init(minute: 1000, words: "\($0)") })
        let reached = Set(stride(from: CGFloat(0), through: 354, by: 1).compactMap { grown.blade(at: $0, width: 354) })
        #expect(reached.count == 4)
        #expect(GrownBody(blades: []).blade(at: 10, width: 354) == nil)
    }

    @Test func hourWordsNeverTouch() {
        for (low, high) in [(600, 610), (655, 900), (590, 1130), (1000, 1125), (5, 1430)] {
            let grown = GrownBody(blades: [.init(minute: low, words: ""), .init(minute: high, words: "")])
            for width in [CGFloat(270), 327, 354] {
                let places = grown.placedHours(width: width).map(\.x)
                #expect(!places.isEmpty && places.allSatisfy { $0 >= 29 && $0 <= width - 29 })
                #expect(zip(places, places.dropFirst()).allSatisfy { $1 - $0 >= 58 })
            }
        }
    }

    @Test func aWindowReadsLikeATime() {
        #expect(WatchPages.span(1050 ... 1070) == "9:30 to 9:50 pm")
        #expect(WatchPages.span(1180 ... 1220) == "11:40 pm to 12:20 am")
        #expect(WatchPages.span(190 ... 210) == "7:10 to 7:30 am")
        #expect(WatchPages.span(1055 ... 1060) == "Around 9:35 pm")
    }

    @Test func aMorningRoutineNeverSaysBed() {
        #expect(RoutineFinish.cue(streak: nil, evening: false, name: "Stretch") == "Stretch, tended")
        #expect(!RoutineFinish.isEvening(now.addingTimeInterval(-9 * 3600), calendar: calendar))
        #expect(RoutineFinish.isEvening(now, calendar: calendar))
    }
}
