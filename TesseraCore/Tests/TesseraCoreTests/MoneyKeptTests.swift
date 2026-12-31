import Foundation
@testable import TesseraCore
import Testing

private let pacific: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    return calendar
}()

private func at(_ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
    pacific.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
}

/// The Purse's sums are kept until something changes: the same answers as working them out, and never an old one.
@MainActor
struct MoneyKeptTests {
    let store = ObjectStore.open(inMemory: true)
    let engine: ActionEngine
    let checking: ObjectRecord
    let rent: ObjectRecord
    let calendar = pacific

    /// Paid every other Friday, rent on the 20th, a loan on the 5th, lunch most days.
    init() throws {
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        engine.zone = { TimeZone(identifier: "America/Los_Angeles")! }
        checking = try engine.perform(CreatePool(name: "Checking"), by: .user).output
        rent = try engine.perform(AddBill(name: "Rent", amount: "1450", day: 20, from: at(8, 1)), by: .user).output
        for (month, day) in [(8, 7), (8, 21), (9, 4), (9, 18), (10, 2), (10, 16)] {
            try engine.perform(LogInflow(amount: "2100", pool: checking.id, source: "paycheck", at: at(month, day)),
                               by: .user)
        }
        for day in stride(from: 1, to: 20, by: 3) {
            try spend("14.50", "lunch", at(10, day))
        }
        try engine.perform(PayBill(bill: rent.id, at: at(9, 20)), by: .user)
    }

    func plan(_ now: Date) -> MoneyPlan {
        MoneyPlan(store: store, classes: engine.classes, now: now, calendar: calendar)
    }

    @discardableResult
    func spend(_ amount: String, _ note: String, _ date: Date) throws -> OpRecord {
        try engine.perform(LogSpend(amount: Double(amount)!, typed: amount, currency: nil, note: note, spentAt: date),
                           by: .user).record
    }

    struct Answers: Equatable {
        let late: [MoneyPlan.Due]
        let bills: [MoneyPlan.Due]
        let closing: MoneyPlan.Closing?
        let line: PurseLine?
        let nextPay: MoneyPlan.Pay?
        let untilPay: MoneyPlan.UntilPay?
        let months: [MoneyPlan.MonthTotal]
    }

    func answers(_ now: Date) -> Answers {
        let plan = plan(now)
        return Answers(late: plan.late(), bills: plan.bills(), closing: plan.closing(), line: plan.line(),
                       nextPay: plan.nextPay(), untilPay: plan.untilPay(), months: plan.months(12))
    }

    /// The answers as they stand against the answers with nothing kept.
    func expectFresh(_ now: Date, _ location: SourceLocation = #_sourceLocation) {
        let shown = answers(now)
        store.cache.derived.moneySums = nil
        store.cache.derived.moneySpends = nil
        #expect(shown == answers(now), sourceLocation: location)
    }

    @Test func theyAreKeptWithinADay() throws {
        _ = answers(at(10, 21, 9))
        let kept = try #require(store.cache.derived.moneySums)
        _ = answers(at(10, 21, 18))
        #expect(store.cache.derived.moneySums?.from == kept.from)
        #expect(kept.line["USD"] != nil && kept.untilPay["USD"] != nil && kept.carriedOver != nil)
        expectFresh(at(10, 21, 18))
    }

    @Test func aWriteAndItsUndoClearThem() throws {
        let now = at(10, 21)
        let before = answers(now)
        #expect(before.late.map(\.name) == ["Rent"])
        let paid = try engine.perform(PayBill(bill: rent.id, at: at(10, 21, 11)), by: .user).record
        #expect(answers(now).late.isEmpty && answers(now).line != before.line)
        expectFresh(now)
        engine.undo(paid)
        #expect(answers(now) == before)
        engine.redo(paid)
        #expect(answers(now).late.isEmpty)
        expectFresh(now)
        let bought = try spend("200", "shoes", at(10, 21, 11))
        #expect(answers(now).untilPay != before.untilPay)
        engine.undo(bought)
        expectFresh(now)
    }

    @Test func aChangeOfPayABillOrAPoolClearsThem() throws {
        let now = at(10, 21)
        _ = answers(now)
        let came = try engine.perform(LogInflow(amount: "500", pool: checking.id, source: "gift", at: at(10, 21, 10)),
                                      by: .user).record
        #expect(plan(now).closing()?.stillYours == 4598.5)
        engine.undo(came)
        #expect(plan(now).closing()?.stillYours == 4098.5)
        // Straight on the record, not through an action.
        try store.set("amountTyped", to: .text("1500"), on: rent)
        #expect(plan(now).late().map(\.amount) == [1500])
        expectFresh(now)
    }

    @Test func aWriteThroughAnotherStoreClearsThem() throws {
        let now = at(10, 21)
        let before = answers(now)
        let other = ActionEngine(store: ObjectStore(context: store.context), classes: engine.classes)
        try other.perform(LogSpend(amount: 200, typed: "200", currency: nil, note: "shoes", spentAt: at(10, 21, 11)),
                          by: .user)
        #expect(answers(now).closing != before.closing)
        expectFresh(now)
    }

    @Test func aNewDayClearsThem() {
        // The 20th runs until 4 in the morning: rent isn't asked about before.
        #expect(answers(at(10, 21, 3, 59)).late.isEmpty)
        #expect(answers(at(10, 21, 4)).late.map(\.name) == ["Rent"])
        #expect(answers(at(11, 1, 4)).line?.today != 31)
        expectFresh(at(11, 1, 4))
        // And back again, as the demo's clock can go.
        #expect(answers(at(10, 20)).late.isEmpty)
    }

    @Test func whatIsDatedLaterTodayComesInAtItsTime() throws {
        try spend("60", "dinner", at(10, 21, 19))
        try engine.perform(LogInflow(amount: "40", pool: checking.id, source: "gift", at: at(10, 21, 20)), by: .user)
        #expect(plan(at(10, 21, 18, 59)).closing()?.stillYours == 4098.5)
        #expect(plan(at(10, 21, 19)).closing()?.stillYours == 4038.5)
        #expect(plan(at(10, 21, 20)).closing()?.stillYours == 4078.5)
        #expect(plan(at(10, 21, 18)).closing()?.stillYours == 4098.5)
    }

    @Test func anotherZoneOrCurrencyHasItsOwn() throws {
        let now = at(10, 21, 2)
        #expect(plan(now).late().isEmpty)
        var berlin = calendar
        berlin.timeZone = TimeZone(identifier: "Europe/Berlin")!
        #expect(MoneyPlan(store: store, classes: engine.classes, now: now, calendar: berlin).late().count == 1)
        #expect(plan(now).late().isEmpty)
        // No money in in euros: nil is kept as nil, and dollars keep theirs.
        #expect(plan(now).closing(currency: "EUR") == nil && plan(now).line(currency: "EUR") == nil)
        #expect(plan(now).closing(currency: "EUR") == nil && plan(now).line() != nil)
    }

    @Test func keptAndFreshAgreeOverTwoWeeks() {
        // Everything at once at every hour of two weeks, over the end of a month: kept and fresh agree.
        for hour in stride(from: 0, to: 24 * 14, by: 7) {
            expectFresh(at(10, 25).addingTimeInterval(Double(hour) * 3600))
            _ = answers(at(10, 25).addingTimeInterval(Double(hour) * 3600))
        }
    }
}
