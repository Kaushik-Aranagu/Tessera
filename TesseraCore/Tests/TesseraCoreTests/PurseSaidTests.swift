import Foundation
@testable import TesseraCore
import Testing

/// Plain sentences about his money, in the Purse and anywhere else.
@MainActor
struct PurseSaidTests {
    let store = ObjectStore.open(inMemory: true)
    let engine: ActionEngine
    let rent: ObjectRecord
    let car: ObjectRecord
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    init() throws {
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        engine.zone = { TimeZone(identifier: "America/Los_Angeles")! }
        engine.now = { Date(timeIntervalSince1970: 1_792_911_600) } // Oct 25, 2026, 12 noon Pacific
        rent = try engine.perform(AddBill(name: "Rent", amount: "1450", day: 28,
                                          from: Date(timeIntervalSince1970: 1_790_000_000)), by: .user).output
        car = try engine.perform(AddDebt(name: "Car loan", balance: "7480", monthly: "320", day: 28), by: .user).output
    }

    var plan: MoneyPlan {
        MoneyPlan(store: store, classes: engine.classes, now: engine.now(), calendar: calendar)
    }

    func read(_ text: String, inPurse: Bool = true) -> String {
        func day(_ date: Date?) -> String {
            guard let date else { return "-" }
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return "\(parts.year!)-\(parts.month!)-\(parts.day!)"
        }
        func sum(_ amount: MoneyAmount?) -> String {
            amount.map { "\($0.amount)\($0.currency.map { " \($0)" } ?? "")" } ?? "-"
        }
        func on(_ day: Int?) -> String {
            day.map(String.init) ?? "-"
        }
        func who(_ id: UUID) -> String {
            store.object(id: id)?.title ?? "?"
        }
        return switch PurseReader(plan: plan, inPurse: inPurse).read(text) {
        case let .pay(amount, source, at): "pay \(sum(amount)) \(source) \(day(at))"
        case let .bill(name, amount, day): "bill \(name) \(sum(amount)) \(day)"
        case let .billChange(id, amount, day): "change \(who(id)) \(sum(amount)) \(on(day))"
        case let .billPaid(id, amount, due, at):
            "paid \(who(id)) \(sum(amount)) \(day(due))\(at.map { " on \(day($0))" } ?? "")"
        case let .billStops(id): "stop \(who(id))"
        case let .debt(name, amount, monthly, due, ends):
            "debt \(name) \(sum(amount)) \(sum(monthly)) \(on(due)) \(day(ends))"
        case let .debtChange(id, amount, monthly, due, ends):
            "owe \(who(id)) \(sum(amount)) \(sum(monthly)) \(on(due)) \(day(ends))"
        case let .debtPaid(id, amount, at): "toward \(who(id)) \(sum(amount))\(at.map { " on \(day($0))" } ?? "")"
        case let .saving(name, amount, until, monthly, due):
            "save \(name) \(sum(amount)) \(day(until)) \(sum(monthly)) \(on(due))"
        case let .savingChange(id, amount, until, monthly, due):
            "goal \(who(id)) \(sum(amount)) \(day(until)) \(sum(monthly)) \(on(due))"
        case let .follow(name, words): "follow \(name) \(words)"
        case let .ask(line): "ask \(line)"
        case nil: "-"
        }
    }

    @Test(arguments: [
        ("got paid 2150", "pay 2150 paycheck -"), ("I got paid $2,150 yesterday", "pay 2150 USD paycheck 2026-10-24"),
        ("got paid 2150 on the 15th", "pay 2150 paycheck 2026-10-15"), ("paycheck 2150", "pay 2150 paycheck -"),
        ("got a refund", "-"), ("got 60 refund", "pay 60 refund -"), ("salary came in, 2150.50", "pay 2150.5 paycheck -"),
        ("rent is 1500 now", "change Rent 1500 -"), ("rent 1500 on the 1st", "change Rent 1500 1"),
        ("netflix is 15.99 on the 12th", "bill Netflix 15.99 12"), ("Phone 45 on the 3rd every month", "bill Phone 45 3"),
        ("add a bill: water 60 due the 9th", "bill Water 60 9"), ("gym 30 a month on the 5th", "bill Gym 30 5"),
        ("car insurance, 120 monthly, 14th", "bill Car insurance 120 14"),
        ("spotify 11.99 a month", "ask Which day is Spotify due? Say it like spotify 11.99 on the 12th"),
        ("lunch 12.40", "-"), ("12.40 lunch", "-"), ("spent 40 on gas on the 3rd", "-"),
        ("paid rent", "paid Rent - -"), ("rent is paid", "paid Rent - -"), ("paid the rent bill", "-"),
        ("paid rent 1475", "paid Rent 1475 -"), ("paid 1475 for rent", "paid Rent 1475 -"),
        ("paid the car", "toward Car loan -"), ("paid 500 toward the car loan", "toward Car loan 500"),
        ("paid 30 for lunch", "-"), ("stop rent", "stop Rent"), ("cancelled rent", "stop Rent"), ("stop netflix", "-"),
        ("I owe 3680 on the India loan, 280 a month on the 10th until May 2028", "debt India loan 3680 280 10 2028-5-31"),
        ("I owe Sam 40", "debt Sam 40 - - -"), ("I still owe 7000 on the car loan", "owe Car loan 7000 - - -"),
        ("save 4200 for Japan by May, 300 a month on the 2nd", "save Japan 4200 2027-5-31 300 2"),
        ("saving for a bike, 900", "save Bike 900 - - -"), ("track badminton", "follow Badminton [\"badminton\"]"),
        ("pay rent on the 1st", "-"), ("remind me rent is 1450 on the 1st", "-"), ("can I cover rent?", "-"),
    ])
    func theyReadInThePurse(_ row: (String, String)) {
        #expect(read(row.0) == row.1)
    }

    /// Anywhere else, only what can't be a set, a spend, a task or a list.
    @Test(arguments: [
        ("got paid 2150", "pay 2150 paycheck -"), ("got 8", "-"), ("got milk", "-"), ("got 6 eggs", "-"),
        ("rent is 1500 now", "change Rent 1500 -"), ("netflix is 15.99 on the 12th", "bill Netflix 15.99 12"),
        ("gym 30 a month on the 5th", "bill Gym 30 5"), ("bench 80 on the 5th", "-"), ("dentist 3 on the 12th", "-"),
        ("rent 1450", "-"), ("pay rent 650 fri", "-"), ("paid rent", "paid Rent - -"), ("paid rent 1475", "paid Rent 1475 -"),
        ("paid 12.40 lunch", "-"), ("cancel rent", "-"), ("track badminton", "-"), ("squat is 100", "-"),
        ("80 x5", "-"), ("80 for 8", "-"), ("save the date for Japan", "-"), ("milk, eggs, 2 lemons", "-"),
        ("bw 82.4", "-"), ("bed is 200 on the 12th", "bill Bed 200 12"),
    ])
    func theyLeaveOtherSentencesAlone(_ row: (String, String)) {
        #expect(read(row.0, inPurse: false) == row.1)
    }

    @Test func eachIsOneRecordAndUndoTakesItBack() throws {
        for text in ["got paid 2150", "netflix 15.99 on the 12th", "rent is 1500 now", "paid rent", "stop rent",
                     "I owe Sam 40", "I owe 7000 on the car loan", "paid the car", "save 4200 for Japan by May",
                     "track badminton"]
        {
            let said = try #require(PurseReader(plan: plan, inPurse: true).read(text))
            let before = snapshot()
            let record = try #require(try said.perform(by: .user, engine: engine))
            #expect(snapshot() != before, "\(text)")
            #expect(record.receipt?.isEmpty == false, "\(text)")
            engine.undo(record)
            let undone = snapshot() == before
            #expect(undone, "\(text)")
        }
    }

    private func snapshot() -> String {
        let plan = plan
        return "\(plan.dues(monthOf: engine.now())) \(plan.nextDrops()) \(plan.savings()) \(plan.debts()) "
            + "\(plan.indices().map(\.name)) \(plan.closing().debugDescription)"
    }

    /// A bill left from last month is the one "paid rent" pays.
    @Test func paidPaysTheLateOneFirst() throws {
        engine.now = { Date(timeIntervalSince1970: 1_793_700_000) } // Nov 3
        let said = try #require(PurseReader(plan: plan, inPurse: false).read("paid rent"))
        try said.perform(by: .user, engine: engine)
        #expect(plan.late().filter { $0.kind == .bill }.isEmpty)
        #expect(plan.nextDrops().contains { $0.id == rent.id })
    }

    private func say(_ text: String) throws {
        try PurseReader(plan: plan, inPurse: true).read(text)?.perform(by: .user, engine: engine)
    }

    private func payments(_ owner: ObjectRecord) -> Int {
        plan.payments(toward: owner.id).count
    }

    private static let again = "ask Already paid today, the next one is Nov 28. To pay that too, say pay Nov 28 early"

    @Test(arguments: ["rent is paid", "paid rent", "paid rent 1450", "paid rent on the 24th", "paid rent yesterday"])
    func aBillSaidTwiceIsPaidOnce(_ words: String) throws {
        try say(words)
        #expect(payments(rent) == 1)
        #expect(read(words).contains("the next one is Nov 28"))
        try say(words)
        #expect(payments(rent) == 1)
    }

    @Test func aLoanAndACardSaidTwiceArePaidOnce() throws {
        let card = try engine.perform(AddDebt(name: "Card", balance: "900", monthly: "100", day: 28), by: .user).output
        for (words, debt) in [("the car is paid", car), ("paid the card", card)] {
            try say(words)
            try say(words)
            #expect(payments(debt) == 1 && read(words) == Self.again, "\(words)")
        }
        // More toward it, with the amount said, is his to say.
        try say("paid 50 toward the card")
        #expect(payments(card) == 2)
    }

    @Test func onlyItsOwnWordsPayTheNextMonth() throws {
        #expect(read("pay Oct 28 early") == "-" && read("pay rent Oct 28 early") == "-", "a task until it was paid")
        try say("paid rent")
        #expect(read("pay Oct 28 early") == "-" && read("pay Nov 28 early", inPurse: false) == "paid Rent - 2026-11-28")
        try say("paid the car")
        #expect(read("pay Nov 28 early") == "ask More than one is due then. Say its name too")
        try say("Pay rent November 28th early")
        try say("pay the car Nov 28 early")
        #expect(payments(rent) == 2 && payments(car) == 2)
        #expect(read("rent is paid").contains("the next one is Dec 28"))
        // Two days on it is no slip.
        let later = engine.now().addingTimeInterval(2 * 86400)
        engine.now = { later }
        #expect(read("paid rent") == "paid Rent - -")
    }

    /// This month and next are paid, so the day he means is further off than both.
    @Test func paidWithTwoMonthsAlreadyPaidGoesToTheThird() throws {
        try say("paid rent")
        try say("pay rent Nov 28 early")
        let later = engine.now().addingTimeInterval(2 * 86400)
        engine.now = { later }
        try say("rent is paid")
        #expect(payments(rent) == 3)
        #expect(read("rent is paid").contains("the next one is Jan 28"))
    }

    /// Everything through December is paid. A day he names then pays nothing further on, for the bill and the loan.
    @Test func aDayAlreadyPaidForNeverPaysAMonthFarAhead() throws {
        for (said, owner) in [("rent", rent), ("the car", car)] {
            try say("paid \(said)")
            try say("pay \(said) Nov 28 early")
            try say("pay \(said) Dec 28 early")
            #expect(payments(owner) == 3)
            for day in ["yesterday", "on October 2nd", "Oct 20"] {
                try? say("paid \(said) \(day)")
                #expect(payments(owner) == 3, "\(said) \(day)")
            }
        }
    }

    /// A refusal says which month is paid and which day is next, and never the name.
    @Test func aRefusedPaymentSaysWhichMonthIsPaid() throws {
        func refusal(_ words: String) -> String? {
            do {
                try say(words)
                return nil
            } catch let ActionError.invalidArguments(_, reason) {
                return reason
            } catch {
                return "\(error)"
            }
        }
        for said in ["rent", "the car"] {
            try say("paid \(said)")
            try say("pay \(said) Nov 28 early")
        }
        // Two days on: said sooner, it is answered as the same payment said twice.
        let later = engine.now().addingTimeInterval(2 * 86400)
        engine.now = { later }
        for said in ["rent", "the car"] {
            #expect(refusal("paid \(said) Oct 2") == "October is already paid, the next one is Dec 28")
            #expect(refusal("paid \(said) Dec 28") == "Nothing was due on Dec 28, 2025, the next one is Dec 28")
        }
        // The same year needs no year: a bill he has had only since this month.
        try engine.perform(AddBill(name: "Gym", amount: "30", day: 30), by: .user)
        #expect(refusal("paid the gym Aug 5") == "Nothing was due on Aug 5, the next one is Oct 30")
        #expect(throws: ActionError.invalidArguments(action: PayBill.descriptor.name,
                                                     reason: "November is already paid, the next one is Dec 28"))
        {
            try engine.perform(PayBill(bill: rent.id, due: month(11).start), by: .user)
        }
    }

    /// The loan was added this month: a day last year is no payment on it, and may be one still to come.
    @Test func aDayBeforeHeHadTheLoanPaysNothing() throws {
        #expect(throws: (any Error).self) { try say("the car is paid off Dec 28") }
        #expect(payments(car) == 0)
    }

    /// "I owe 900 on the laptop, 280 a month": no day, so it is paid when he says, once.
    @Test func aDebtWithNoDayIsPaidOnceWhenHeSays() throws {
        try say("I owe 900 on the laptop, 280 a month")
        let laptop = try #require(plan.debts().first { $0.name.lowercased() == "laptop" })
        let later = engine.now().addingTimeInterval(2.4 * 86400)
        engine.now = { later }
        func paid() -> Int {
            plan.payments(toward: laptop.id).count
        }
        #expect(plan.undated(laptop.id) != nil && !plan.bills().contains { $0.id == laptop.id })
        #expect(throws: (any Error).self) { try say("paid the laptop Dec 28") }
        try say("paid the laptop yesterday")
        #expect(paid() == 1 && plan.undated(laptop.id)?.balance == 620)
        #expect(read("paid the laptop") == "ask Already paid yesterday. To pay more, say how much too")
        try say("paid 620 on the laptop")
        #expect(paid() == 2 && plan.undated(laptop.id) == nil)
        #expect(read("paid the laptop") == "ask Already paid today, nothing is left to pay")
    }

    @Test func aDebtPaidOffIsNotPaidAgain() throws {
        let bike = try engine.perform(AddDebt(name: "Bike", balance: "100", monthly: "100", day: 28), by: .user).output
        let later = engine.now().addingTimeInterval(3600)
        engine.now = { later }
        try say("paid the bike")
        #expect(read("paid the bike") == "ask Already paid today, nothing is left to pay")
        try say("paid the bike")
        #expect(payments(bike) == 1)
    }

    /// Today is Sunday, October 25.
    @Test(arguments: [
        ("paid rent yesterday", "10-24"), ("paid rent on Friday", "10-23"), ("rent is paid, fri", "10-23"),
        ("paid rent last Sunday", "10-18"), ("paid rent on the 20th", "10-20"), ("paid rent Oct 19", "10-19"),
        ("paid rent on October 19th", "10-19"), ("paid rent on Sunday", nil), ("paid rent today", nil),
        ("paid rent Oct 25", nil),
    ] as [(String, String?)])
    func aPaymentGetsTheDayHeSays(_ row: (String, String?)) throws {
        // "Is paid" with a day it names is a payment only in the Purse.
        for inPurse in row.0.contains("is paid") ? [true] : [true, false] {
            #expect(read(row.0, inPurse: inPurse) == "paid Rent - -" + (row.1.map { " on 2026-\($0)" } ?? ""))
        }
        try say(row.0)
        let paid = try #require(plan.payments(toward: rent.id).first)
        #expect(calendar.component(.day, from: paid.at) == row.1.flatMap { Int($0.suffix(2)) } ?? 25)
        // Each was for October 28.
        #expect(plan.bills().first { $0.id == rent.id }?.due == plan.dayOf(28, in: month(11)))
    }

    private func month(_ month: Int) -> DateInterval {
        plan.tessera.month(containing: calendar.date(from: DateComponents(year: 2026, month: month, day: 15))!)
    }

    @Test func theDayDecidesWhichDueDateItWasFor() throws {
        engine.now = { [calendar] in calendar.date(from: DateComponents(year: 2026, month: 11, day: 24, hour: 15))! }
        // Nothing was marked for October: paid November 2 it is October's, paid November 23 it is November's.
        #expect(read("paid rent on the 2nd") == "paid Rent - 2026-10-28 on 2026-11-2")
        let first = try #require(try PurseReader(plan: plan, inPurse: true).read("paid rent on the 2nd")?
            .perform(by: .user, engine: engine))
        #expect(plan.bills().first { $0.id == rent.id }?.due == plan.dayOf(28, in: month(11)))
        try say("paid rent yesterday")
        #expect(plan.bills().first { $0.id == rent.id }?.due == plan.dayOf(28, in: month(12)))
        #expect(read("paid rent on the 2nd").hasPrefix("ask Already paid on Nov 2"))
        #expect(payments(rent) == 2)
        engine.undo(first)
        #expect(payments(rent) == 1)
        // The loan the same way.
        try say("paid the car yesterday")
        #expect(plan.payments(toward: car.id).first.map { calendar.component(.day, from: $0.at) } == 23)
        #expect(plan.bills().first { $0.id == car.id }?.due == plan.dayOf(28, in: month(12)))
        try say("paid the car yesterday")
        #expect(payments(car) == 1)
    }

    /// Dated days ago but written down just now: "rent is paid" after it is the same payment.
    @Test func aPaymentWrittenDownJustNowIsNotPaidAgain() throws {
        try say("paid rent on the 20th")
        let paid = try #require(plan.payments(toward: rent.id).first)
        store.object(id: paid.id)?.createdAt = engine.now().addingTimeInterval(-60)
        #expect(read("rent is paid").hasPrefix("ask Already paid on Oct 20, the next one is Nov 28"))
        store.object(id: paid.id)?.createdAt = engine.now().addingTimeInterval(-2 * 86400)
        #expect(read("rent is paid") == "paid Rent - -")
    }

    @Test func payTakesAWeekdayAndADateToo() {
        #expect(read("got paid 2150 on Friday") == "pay 2150 paycheck 2026-10-23")
        #expect(read("got paid 2150 Oct 15") == "pay 2150 paycheck 2026-10-15")
        #expect(read("got paid 2150 Dec 31") == "pay 2150 paycheck 2025-12-31")
    }
}
