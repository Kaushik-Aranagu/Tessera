import Foundation
@testable import Tessera
import TesseraCore
import Testing

/// What the Purse's landing and Bills door say from what is ahead (December 30 round).
@MainActor
struct PurseAheadTests {
    let store: ObjectStore
    let engine: ActionEngine
    let checking: ObjectRecord
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    init() throws {
        store = ObjectStore.open(inMemory: true)
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        engine.zone = { TimeZone(identifier: "America/Los_Angeles")! }
        checking = try engine.perform(CreatePool(name: "Checking"), by: .user).output
    }

    func at(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
    }

    func ahead(_ now: Date) -> PurseAhead {
        PurseAhead(plan: MoneyPlan(store: store, classes: engine.classes, now: now, calendar: calendar))
    }

    func pay(_ amount: String, _ date: Date) throws {
        try engine.perform(LogInflow(amount: amount, pool: checking.id, source: "paycheck", at: date), by: .user)
    }

    func spend(_ amount: String, _ note: String, _ date: Date) throws {
        try engine.perform(LogSpend(amount: Double(amount)!, typed: amount, currency: nil, note: note, spentAt: date),
                           by: .user)
    }

    @discardableResult
    func bill(_ name: String, _ amount: String, day: Int) throws -> UUID {
        try engine.perform(AddBill(name: name, amount: amount, day: day, from: at(10, 1)), by: .user).output.id
    }

    @Test func anEmptyPurseSaysHowToStart() throws {
        let ahead = ahead(at(10, 5))
        #expect(ahead.needs(window: 0, wall: MoneyWall()) == ["Log your pay to start"])
        #expect(ahead.needs(window: 1, wall: MoneyWall()) == ["Nothing out yet", "Log a spend to start"])
        #expect(ahead.widget().map(\.big) == ["Got paid 2150"])
        for door in PurseBook.names.dropFirst() {
            #expect(ahead.summary(door.lowercased(), kinds: []).label == "Try saying", "\(door)")
        }
    }

    /// A bill due today and not paid keeps the door from saying all is paid; before 4 AM it is still that day.
    @Test func theBillsDoorCountsWhatGoesOutToday() throws {
        try pay("3000", at(10, 1))
        let water = try bill("Water", "40", day: 5)
        func line(_ now: Date) -> String? {
            PursePages.bills(ahead(now).plan).line
        }
        #expect(line(at(10, 4)) == "All paid up to today")
        #expect(line(at(10, 5)) == "1 goes out today")
        #expect(line(at(10, 5).addingTimeInterval(14 * 3600)) == "1 goes out today")
        let phone = try bill("Phone", "55", day: 5)
        #expect(line(at(10, 5)) == "2 go out today")
        #expect(line(at(10, 6)) == "Did 2 of these go out?")
        for id in [water, phone] {
            try engine.perform(PayBill(bill: id, at: at(10, 5)), by: .user)
        }
        #expect(line(at(10, 5)) == "All paid up to today")
    }

    /// Every sentence the page tells him to try is one the Purse reads.
    @Test func everySentenceItSuggestsWorks() {
        let ahead = ahead(at(10, 5))
        let reader = PurseReader(plan: ahead.plan, inPurse: true)
        var said = [PurseAhead.trySaying(hasLine: true).big, PurseAhead.trySaying(hasLine: false).big, "got paid 2150"]
        said += ["bills", "saving", "debts", "mine"].flatMap { ahead.summary($0, kinds: []).lines }
        said += [PurseSay.Asking.bill, .saving, .debt, .index].map(\.example)
        said += ["rent 1450 on the 1st", "save 900 for a bike by May", "I owe 3000 on the car, 200 a month",
                 "track coffee"]
        for sentence in said {
            let read = reader.read(sentence)
            #expect(read != nil, "\(sentence)")
            if case .ask? = read {
                Issue.record("it only asks back: \(sentence)")
            }
        }
    }

    @Test func whatComesNextIsUnderTheTitle() throws {
        try bill("Rent", "1450", day: 9)
        #expect(ahead(at(10, 5)).needs(window: 0, wall: MoneyWall()) == ["Rent goes out", "On Friday"])
        #expect(ahead(at(10, 8)).needs(window: 0, wall: MoneyWall()) == ["Rent goes out", "Tomorrow"])
        #expect(ahead(at(10, 11)).needs(window: 0, wall: MoneyWall()) == ["Did Rent go out?", "It was for Friday"])
    }

    @Test func theYearSaysWhatWentOutAndWhatAMonthIs() throws {
        try spend("300", "food", at(8, 10))
        try spend("500", "food", at(9, 10))
        try spend("100", "food", at(10, 2))
        #expect(ahead(at(10, 5)).needs(window: 1, wall: MoneyWall()) == ["About 900 out", "About 400 a month"])
        #expect(ahead(at(10, 5)).needs(window: 2, wall: MoneyWall()) == ["3 months", "Most went out in September"])
    }

    /// A figure only when it falls short; when it reaches, the word is enough.
    @Test func beforePaySaysCoveredOrHowShort() throws {
        for month in 7 ... 10 {
            try pay("2000", at(month, 1))
        }
        try bill("Rent", "1450", day: 20)
        let covered = try #require(ahead(at(10, 15)).widget().first { $0.id == "untilpay" })
        #expect(covered.big == "Covered" && !covered.bigIsNumber)
        try bill("Car", "900", day: 22)
        let short = try #require(ahead(at(10, 15)).widget().first { $0.id == "untilpay" })
        #expect([covered, short].allSatisfy { !$0.small.isEmpty })
        #expect(short.big == "About 350 short" && !short.bigIsNumber)
    }

    @Test func eachBillIsOneRowWithItsPage() throws {
        let rent = try bill("Rent", "1450", day: 9)
        try bill("Phone", "60", day: 20)
        let plan = ahead(at(10, 11)).plan
        let door = PursePages.bills(plan)
        #expect(door.line == "Did 1 of these go out?")
        #expect(door.rows.map(\.title) == ["Rent", "Phone"])
        #expect(door.rows.map(\.sub) == ["Did it go out? It was for Friday", "On Oct 20"])
        // Rent is already asked about under the title.
        #expect(ahead(at(10, 11)).summary("bills", kinds: []).lines == ["Phone"])
        let page = try #require(PursePages.owedPages(plan: plan, accent: .green)[rent.uuidString])
        #expect(page.steps.map(\.id) == ["paid", "stop", "ask"])
    }

    @Test func aBillPaidEarlyKeepsItsPageOnItsNextDate() throws {
        let phone = try bill("Phone", "60", day: 2)
        try engine.perform(PayBill(bill: phone, at: at(10, 2)), by: .user)
        let page = { [self] in PursePages.owedPages(plan: ahead(at(10, 31)).plan, accent: .green)[phone.uuidString] }
        #expect(page()?.line == "On Monday")
        let early = try engine.perform(PayBill(bill: phone, at: at(10, 31), due: at(11, 2)), by: .user).record
        #expect(page()?.name == "Phone" && page()?.line == "On Dec 2")
        #expect(page()?.steps.map(\.id) == ["paid", "stop", "ask"])
        guard case let .ledger(paid)? = page()?.page.body else {
            Issue.record("its payments")
            return
        }
        #expect(paid.rows.map(\.date) == ["Oct 31", "Oct 2"])
        engine.undo(early)
        #expect(page()?.line == "On Monday")
    }

    @Test func theWordOnAPaidBillSaysTheMonthItPaysNextAndAsksFirst() throws {
        let water = try bill("Water", "60", day: 9)
        let step = { [self] in
            PursePages.owedPages(plan: ahead(at(10, 9)).plan, accent: .green)[water.uuidString]?.steps.first
        }
        #expect(step()?.verb == "Paid" && step()?.object == "Water")
        #expect(!ahead(at(10, 9)).plan.wasJustPaid(try #require(ahead(at(10, 9)).plan.bills().first)))
        let paid = try engine.perform(PayBill(bill: water, at: at(10, 9)), by: .user).record
        #expect(step()?.verb == "Pay" && step()?.object == "Nov 9 early")
        #expect(ahead(at(10, 9)).plan.wasJustPaid(try #require(ahead(at(10, 9)).plan.bills().first)))
        // Two days on, one tap pays early: it is no slip any more. On its day it is simply paid.
        #expect(!ahead(at(10, 11)).plan.wasJustPaid(try #require(ahead(at(10, 11)).plan.bills().first)))
        #expect(!ahead(at(11, 9)).plan.wasJustPaid(try #require(ahead(at(11, 9)).plan.bills().first)))
        engine.undo(paid)
        #expect(step()?.verb == "Paid")
    }

    @Test func payingNeverMakesTheCountGoUp() throws {
        for (name, day) in [("Rent", 3), ("Water", 9), ("Phone", 11), ("Gym", 20), ("Net", 28)] {
            try bill(name, "60", day: day)
        }
        try pay("2100", at(9, 25))
        // From before, on and after a due day, each paid in turn, late ones too.
        for start in [2, 9, 12, 30] {
            let now = at(10, start)
            var records: [OpRecord] = []
            var last = Int.max
            for _ in 0 ..< 8 {
                let label = ahead(now).summary("bills", kinds: []).label
                let count = label.flatMap { Int($0.split(separator: " ")[0]) } ?? 1
                #expect(count <= last, "\(start): \(count) after \(last)")
                last = count
                let due = try #require(ahead(now).plan.bills().first)
                try records.append(engine.perform(PayBill(bill: due.id, at: now, due: due.due), by: .user).record)
            }
            records.reversed().forEach { engine.undo($0) }
        }
    }

    @Test func aPrivateBillHasNoPageNoNameAndNoFigure() throws {
        try bill("Therapy", "120", day: 20)
        let ahead = ahead(at(10, 5))
        let row = try #require(PursePages.bills(ahead.plan).rows.first)
        #expect(row.isPrivate && row.value.isEmpty && !row.about)
        #expect(PursePages.owedPages(plan: ahead.plan, accent: .green).isEmpty)
        #expect(self.ahead(at(10, 19)).back()?.small == "Comes every month")
        let words = ahead.needs(window: 0, wall: MoneyWall()) + ahead.summary("bills", kinds: []).lines + [row.title]
        #expect(!words.contains { $0.localizedCaseInsensitiveContains("therapy") })
    }

    @Test func comingBackOffersOneSmallThing() throws {
        #expect(ahead(at(10, 5)).back() == nil)
        try spend("12", "lunch", at(10, 1))
        #expect(ahead(at(10, 5)).back()?.step.id == "log")
        let rent = try bill("Rent", "1450", day: 9)
        #expect(ahead(at(10, 5)).back()?.step.id == "log")
        #expect(ahead(at(10, 7)).back()?.step.id == "paid:\(rent.uuidString)")
        #expect(ahead(at(10, 7)).back()?.middle == "On Friday")
        #expect(ahead(at(10, 7)).back()?.small == "About 1,450 a month")
        #expect(ahead(at(10, 5)).back()?.small == "A price and a word is enough")
        #expect(ahead(at(10, 12)).back()?.middle == "It was for Friday")
    }

    @Test func thisMonthOpensOnWhatGoesOutNext() throws {
        let rent = try bill("Rent", "1450", day: 9)
        for day in [5, 11] {
            let plan = ahead(at(10, day)).plan
            let door = PursePages.thisMonth(plan: plan, month: [], before: [], currency: "USD", now: at(10, day),
                                            calendar: calendar)
            #expect(door.opensOn == rent.uuidString)
            #expect(door.rows.contains { $0.id == door.opensOn })
        }
    }

    @Test func aMonthlySpendIsOfferedAsABill() throws {
        for month in 7 ... 10 {
            try spend("15", "music", at(month, 3))
        }
        let ahead = ahead(at(10, 5))
        let found = try #require(ahead.widget().first { $0.header == "Comes every month" })
        #expect(found.big == "Music" && found.middle == "About 15 each time" && !found.small.isEmpty)
        #expect(PursePages.owedPages(plan: ahead.plan, accent: .green)[found.id]?.steps.first?.id == "keep")
        #expect(PursePages.bills(ahead.plan).rows.map(\.id) == [found.id])
    }
}
