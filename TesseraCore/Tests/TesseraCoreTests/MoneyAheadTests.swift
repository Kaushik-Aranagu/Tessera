import Foundation
@testable import TesseraCore
import Testing

/// What is ahead that he hasn't said: late bills, regular pay, what repeats, prices that moved.
@MainActor
struct MoneyAheadTests {
    let store = ObjectStore.open(inMemory: true)
    let engine: ActionEngine
    let checking: ObjectRecord
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    init() throws {
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        engine.zone = { TimeZone(identifier: "America/Los_Angeles")! }
        checking = try engine.perform(CreatePool(name: "Checking"), by: .user).output
    }

    func at(_ month: Int, _ day: Int, _ hour: Int = 12, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func plan(_ now: Date) -> MoneyPlan {
        MoneyPlan(store: store, classes: engine.classes, now: now, calendar: calendar)
    }

    func pay(_ amount: String, _ date: Date, source: String = "paycheck") throws {
        try engine.perform(LogInflow(amount: amount, pool: checking.id, source: source, at: date), by: .user)
    }

    @discardableResult
    func spend(_ amount: String, _ note: String, _ date: Date) throws -> ObjectRecord {
        try engine.perform(LogSpend(amount: Double(amount)!, typed: amount, currency: nil, note: note, spentAt: date),
                           by: .user).output
    }

    func bill(_ name: String, _ amount: String, day: Int, from: Date) throws -> ObjectRecord {
        try engine.perform(AddBill(name: name, amount: amount, day: day, from: from), by: .user).output
    }

    func day(_ date: Date) -> [Int] {
        [calendar.component(.month, from: date), calendar.component(.day, from: date)]
    }

    // MARK: Late

    @Test func aLateBillStaysUntilItIsPaid() throws {
        let rent = try bill("Rent", "1450", day: 20, from: at(10, 1))
        #expect(plan(at(10, 20)).late().isEmpty)
        #expect(plan(at(10, 21)).late().map(\.name) == ["Rent"])
        // The turn of the month doesn't lose it, and November's own is still ahead.
        #expect(plan(at(11, 3)).late().map { day($0.due) } == [[10, 20]])
        #expect(plan(at(11, 3)).nextDrops().first.map { day($0.due) } == [11, 20])
        // Once November's falls due that one is late, not both.
        #expect(plan(at(11, 21)).late().map { day($0.due) } == [[11, 20]])
        try engine.perform(PayBill(bill: rent.id, at: at(11, 3), due: at(10, 20)), by: .user)
        #expect(plan(at(11, 3)).late().isEmpty)
        #expect(plan(at(11, 3)).dues(monthOf: at(11, 3)).map(\.isPaid) == [false])
    }

    @Test func aBillLeftFromLastMonthIsStillOwedOnTheLine() throws {
        _ = try bill("Rent", "1450", day: 30, from: at(10, 1))
        try pay("4000", at(11, 1))
        let plan = plan(at(11, 2))
        let closing = try #require(plan.closing())
        let line = try #require(plan.line())
        #expect(closing.billsLeft == 2900 && closing.closesAt == 1100)
        #expect(line.end == 1100 && line.drops.map(\.day) == [3, 30])
        #expect(line.days.map(\.value).prefix(3) == [4000, 4000, 2550])
    }

    @Test func aBillPaidBeforeItsDayMovesToItsNextDate() throws {
        let phone = try bill("Phone", "45", day: 2, from: at(9, 1))
        for month in [9, 10] {
            try engine.perform(PayBill(bill: phone.id, at: at(month, 2)), by: .user)
        }
        let now = at(10, 31)
        #expect(plan(now).bills().map { day($0.due) } == [[11, 2]])
        let early = try engine.perform(PayBill(bill: phone.id, at: now, due: at(11, 2)), by: .user).record
        #expect(plan(now).bills().map { day($0.due) } == [[12, 2]])
        #expect(plan(now).payments(toward: phone.id).first?.at == now)
        // It isn't something to go out this month or next, and November's own day is not asked about again.
        #expect(plan(now).nextDrops().isEmpty && plan(at(11, 3)).late().isEmpty)
        engine.undo(early)
        #expect(plan(now).bills().map { day($0.due) } == [[11, 2]])
        engine.redo(early)
        // And again before December: January.
        try engine.perform(PayBill(bill: phone.id, at: now, due: at(12, 2)), by: .user)
        #expect(plan(now).bills().map { day($0.due) } == [[1, 2]])
        engine.now = { now }
        try engine.perform(StopBill(bill: phone.id), by: .user)
        #expect(plan(now).bills().isEmpty)
    }

    @Test func aDebtPaidBeforeItsDayMovesToItsNextDate() throws {
        let car = try engine.perform(AddDebt(name: "Car loan", balance: "900", monthly: "300", day: 2,
                                             from: at(9, 1)), by: .user).output
        for month in [9, 10] {
            try engine.perform(PayDebt(debt: car.id, amount: "100", at: at(month, 2)), by: .user)
        }
        let now = at(10, 31)
        #expect(plan(now).bills().map { day($0.due) } == [[11, 2]])
        let early = try engine.perform(PayDebt(debt: car.id, at: now, due: at(11, 2)), by: .user).record
        #expect(plan(now).bills().map { day($0.due) } == [[12, 2]])
        #expect(plan(now).debts().first?.nextDue.map(day) == [12, 2])
        #expect(plan(now).debts().first?.balance == 400)
        #expect(plan(at(11, 3)).late().isEmpty)
        engine.undo(early)
        #expect(plan(now).bills().map { day($0.due) } == [[11, 2]] && plan(now).debts().first?.balance == 700)
        // The last payment: nothing is owed on any day.
        try engine.perform(PayDebt(debt: car.id, amount: "700", at: now, due: at(11, 2)), by: .user)
        #expect(plan(now).bills().isEmpty)
    }

    @Test func eachBillIsListedOnceWithItsPayments() throws {
        let rent = try bill("Rent", "1450", day: 28, from: at(9, 1))
        _ = try bill("Phone", "45", day: 3, from: at(10, 1))
        try engine.perform(PayBill(bill: rent.id, at: at(9, 28)), by: .user)
        try spend("45", "phone", at(9, 3))
        let plan = plan(at(10, 10))
        #expect(plan.bills().map(\.name) == ["Phone", "Rent"])
        #expect(plan.payments(toward: rent.id).map(\.amount) == [1450])
        #expect(plan.payments(toward: plan.bills()[0].id).map(\.amount) == [45])
    }

    @Test func theWeekStartsOnMonday() throws {
        try spend("50", "groceries", at(10, 11))
        try spend("20", "groceries", at(10, 12))
        try spend("30", "gas", at(10, 14))
        let week = plan(at(10, 14, 13)).week()
        #expect(week.spent == 50 && week.count == 2 && week.top == "gas")
        #expect(plan(at(10, 11, 13)).week().spent == 50)
    }

    // MARK: Pay

    @Test func payOnTheSameDaysIsCountedOn() throws {
        for month in 7 ... 9 {
            try pay("2150", at(month, 1))
            try pay(month == 8 ? "2100" : "2150", at(month, month == 8 ? 14 : 15))
        }
        try pay("2150", at(10, 1))
        try pay("300", at(10, 3), source: "gift")
        let plan = plan(at(10, 5))
        #expect(plan.nextPay().map { day($0.day) } == [10, 15])
        // The least it has been: never promises more.
        #expect(plan.nextPay()?.amount == 2100)
        let closing = try #require(plan.closing())
        let line = try #require(plan.line())
        #expect(closing.payAhead == 2100 && closing.closesAt == 4550 && line.end == 4550)
        #expect(line.rises == [PurseLine.Rise(day: 15, amount: 2100)])
        #expect(line.days.first { $0.day == 14 }?.value == 2450 && line.days.first { $0.day == 15 }?.value == 4550)
        // It came: nothing more to count on this month, and the next is November 1.
        try pay("2150", at(10, 15))
        #expect(self.plan(at(10, 16)).closing()?.payAhead == 0)
        #expect(self.plan(at(10, 16)).nextPay().map { day($0.day) } == [11, 1])
    }

    @Test func lateOrIrregularPayIsNotCountedOn() throws {
        for month in 7 ... 9 {
            try pay("2150", at(month, 15))
        }
        try pay("100", at(10, 1), source: "gift")
        // Expected today or up to three days ago: it lands tomorrow. After that he can't count on it.
        #expect(plan(at(10, 17)).line()?.rises.map(\.day) == [18])
        #expect(plan(at(10, 20)).closing()?.payAhead == 0)
        let other = try MoneyAheadTests()
        for (month, day) in [(7, 3), (8, 19), (9, 9)] {
            try other.pay("900", at(month, day))
        }
        #expect(other.plan(at(10, 5)).nextPay() == nil)
    }

    @Test func payEveryTwoWeeksFollowsItsOwnRhythm() throws {
        for (month, day) in [(8, 7), (8, 21), (9, 4), (9, 18), (10, 2)] {
            try pay("1800", at(month, day))
        }
        #expect(plan(at(10, 5)).pays(until: at(11, 1)).map { day($0.day) } == [[10, 16], [10, 30]])
        #expect(plan(at(10, 5)).closing()?.payAhead == 3600)
    }

    @Test func whatHeHasIsSetAgainstTheBillsBeforePay() throws {
        for month in 7 ... 10 {
            try pay("2000", at(month, 1))
        }
        _ = try bill("Rent", "1450", day: 28, from: at(10, 1))
        _ = try bill("Phone", "45", day: 3, from: at(10, 1))
        _ = try bill("Card", "600", day: 5, from: at(11, 1))
        try spend("100", "groceries", at(10, 4))
        let until = try #require(plan(at(10, 10)).untilPay())
        #expect(day(until.pay.day) == [11, 1])
        // The phone is late and still counts; the card comes after pay.
        #expect(until.bills.map(\.name) == ["Phone", "Rent"] && until.billsTotal == 1495)
        #expect(until.everyday == 210 && until.left == 195)
        #expect(plan(at(10, 10)).late().map(\.name) == ["Phone"])
    }

    // MARK: Repeating

    @Test func aSpendThatComesEveryMonthIsNoticed() throws {
        for month in 6 ... 9 {
            try spend(month == 9 ? "17.99" : "15.99", "Netflix", at(month, 12 + month % 3))
            try spend("30", "gym", at(month, 5))
            try spend("60", "groceries", at(month, 4))
            try spend("60", "groceries", at(month, 18))
            try spend(month % 2 == 0 ? "20" : "90", "shoes", at(month, 9))
        }
        _ = try bill("Gym", "30", day: 5, from: at(10, 1))
        let found = plan(at(10, 10)).repeating()
        #expect(found.map(\.name) == ["Netflix"])
        #expect(found.first?.amount == Decimal(string: "17.99") && found.first?.months == 4 && found.first?.day == 13)
        // Stopped: gone by itself.
        #expect(plan(at(11, 10)).repeating().isEmpty)
    }

    @Test func aBillThatCostsMoreIsNoticed() throws {
        let phone = try bill("Phone", "45", day: 3, from: at(8, 1))
        try engine.perform(PayBill(bill: phone.id, at: at(8, 3)), by: .user)
        try engine.perform(PayBill(bill: phone.id, at: at(9, 3)), by: .user)
        #expect(plan(at(9, 10)).priceChanges().isEmpty)
        try engine.perform(PayBill(bill: phone.id, amount: "49", at: at(10, 3)), by: .user)
        let change = try #require(plan(at(10, 10)).priceChanges().first)
        #expect(change.before == 45 && change.latest == 49)
        #expect(plan(at(11, 20)).priceChanges().isEmpty)
    }

    // MARK: Months

    @Test func theMonthsStartWhenHeDid() throws {
        try spend("50", "lunch", at(8, 2))
        try pay("900", at(10, 1))
        try spend("20", "lunch", at(10, 2))
        let months = plan(at(10, 10)).months()
        #expect(months.map(\.spent) == [50, 0, 20] && months.map(\.moneyIn) == [0, 0, 900])
        #expect(months.map(\.isNow) == [false, false, true])
    }
}
