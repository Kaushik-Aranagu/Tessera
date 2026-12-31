import Foundation
@testable import TesseraCore
import Testing

/// Bills, saving goals, debts and his own indices (Purse checklist; sheets 279 and 284).
@MainActor
struct MoneyPlanTests {
    let store = ObjectStore.open(inMemory: true)
    let engine: ActionEngine
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    init() throws {
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        engine.zone = { TimeZone(identifier: "America/Los_Angeles")! }
        engine.now = { [now = at(10, 25)] in now }
    }

    func at(_ month: Int, _ day: Int, _ hour: Int = 12, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func plan(_ now: Date? = nil) -> MoneyPlan {
        MoneyPlan(store: store, classes: engine.classes, now: now ?? at(10, 25), calendar: calendar)
    }

    @discardableResult
    func spend(_ amount: String, _ note: String, _ date: Date, currency: String? = nil) throws -> ObjectRecord {
        try engine.perform(LogSpend(amount: Double(amount)!, typed: amount, currency: currency, note: note,
                                    spentAt: date), by: .user).output
    }

    func day(_ date: Date) -> DateComponents {
        calendar.dateComponents([.month, .day], from: date)
    }

    // MARK: Rows

    /// The spends are read once per change and kept: a new, changed, removed or undone spend must show at once.
    @Test func theKeptSpendsFollowEveryChange() throws {
        let first = try spend("10", "lunch", at(10, 3))
        #expect(plan().spends().map(\.amount) == [10])
        try spend("20", "dinner", at(10, 2))
        #expect(plan().spends().map(\.amount) == [20, 10])
        #expect(store.cache.derived.moneySpends?.revision == plan().revision)
        engine.undoLatest()
        #expect(plan().spends().map(\.amount) == [10])
        store.softDelete(first)
        #expect(plan().spends().isEmpty)
    }

    // MARK: Bills

    @Test func aBillIsDueEachMonthAndAShortMonthUsesItsLastDay() throws {
        try engine.perform(AddBill(name: "Gym", amount: "45", day: 31, from: at(1, 1)), by: .user)
        #expect(plan().dues(monthOf: at(2, 10)).map { day($0.due) } == [DateComponents(month: 2, day: 28)])
        #expect(plan().dues(monthOf: at(10, 10)).map { day($0.due) } == [DateComponents(month: 10, day: 31)])
        // Added on the 25th with an earlier day: nothing is owed until next month.
        try engine.perform(AddBill(name: "Phone", amount: "45", day: 3), by: .user)
        #expect(plan().dues(monthOf: at(10, 25)).map(\.name) == ["Gym"])
        #expect(plan().nextDrops().map(\.name) == ["Gym", "Phone", "Gym"])
    }

    @Test func payingLogsTheSpendOnceAndUndoOwesItAgain() throws {
        let rent = try engine.perform(AddBill(name: "Rent", amount: "1,450.00", day: 30, from: at(9, 1)), by: .user)
        #expect(rent.record.receipt == "Rent, added")
        // September is still owed: it is paid first when he says when.
        try engine.perform(PayBill(bill: rent.output.id, at: at(9, 30)), by: .user)
        #expect(!plan().dues(monthOf: at(9, 30)).contains { !$0.isPaid })
        let paid = try engine.perform(PayBill(bill: rent.output.id), by: .user)
        #expect(paid.record.receipt == "Rent, paid" && paid.record.summary == "Bill paid")
        #expect(store.value("typed", of: paid.output)?.stringValue == "1450")
        #expect(!plan().dues(monthOf: at(10, 25)).contains { !$0.isPaid })
        #expect(throws: ActionError.self) {
            try engine.perform(PayBill(bill: rent.output.id, due: at(10, 30)), by: .user)
        }
        engine.undo(paid.record)
        #expect(plan().dues(monthOf: at(10, 25)).map(\.isPaid) == [false])
        #expect(plan().spends().count == 1)
    }

    @Test func aBillPaidEarlyPaysItsOwnMonth() throws {
        let rent = try engine.perform(AddBill(name: "Rent", amount: "1450", day: 1), by: .user).output
        try engine.perform(PayBill(bill: rent.id, at: at(10, 30)), by: .user)
        #expect(plan(at(11, 2)).dues(monthOf: at(11, 2)).map(\.isPaid) == [true])
    }

    @Test func aSpendHeLoggedHimselfPaysTheBill() throws {
        let phone = try engine.perform(AddBill(name: "Phone", amount: "45", day: 28), by: .user).output
        // In the bill's own words, unasked.
        let typed = try spend("45", "phone", at(10, 24))
        #expect(plan().dues(monthOf: at(10, 25)).map(\.isPaid) == [true])
        try engine.perform(DeleteObject(object: typed.id), by: .user)
        #expect(plan().dues(monthOf: at(10, 25)).map(\.isPaid) == [false])
        // In other words, marked by him; the same spend never pays twice.
        let other = try spend("47", "verizon", at(10, 24))
        try engine.perform(PayBill(bill: phone.id, spend: other.id), by: .user)
        #expect(plan().dues(monthOf: at(10, 25)).map(\.isPaid) == [true])
        #expect(plan().spends().count == 1)
        #expect(throws: ActionError.self) {
            try engine.perform(PayBill(bill: phone.id, spend: other.id, due: at(11, 28)), by: .user)
        }
    }

    @Test func stoppingABillEndsItAndKeepsWhatItPaid() throws {
        let gym = try engine.perform(AddBill(name: "Gym", amount: "30", day: 5, from: at(8, 1)), by: .user).output
        try engine.perform(PayBill(bill: gym.id, at: at(10, 5), due: at(10, 5)), by: .user)
        let stop = try engine.perform(StopBill(bill: gym.id), by: .user)
        #expect(plan().nextDrops().isEmpty && plan().spends().count == 1)
        engine.undo(stop.record)
        #expect(plan().nextDrops().map(\.name) == ["Gym"])
    }

    // MARK: The month

    @Test func theMonthClosesAtWhatIsLeftAfterBillsAndEverydaySpending() throws {
        #expect(plan().closing() == nil)
        let checking = try engine.perform(CreatePool(name: "Checking"), by: .user).output
        try engine.perform(LogInflow(amount: "4000", pool: checking.id, at: at(10, 1)), by: .user)
        let gym = try engine.perform(AddBill(name: "Gym", amount: "100", day: 5, from: at(10, 1)), by: .user).output
        try engine.perform(PayBill(bill: gym.id, at: at(10, 5)), by: .user)
        try engine.perform(AddBill(name: "Rent", amount: "1450", day: 30, from: at(10, 1)), by: .user)
        // 250 in 25 days: ten a day. The paid bill isn't paced.
        try spend("250", "groceries", at(10, 10))
        try spend("900", "sari", at(10, 11), currency: "INR")
        let closing = try #require(plan().closing())
        #expect(closing.stillYours == 3650 && closing.spent == 350 && closing.billsLeft == 1450)
        #expect(closing.dailyPace == 10 && closing.closesAt == 2140 && closing.leftOut == 1)
        // Today and the six days left, dropping on the 30th.
        #expect(closing.forecast == [3650, 3640, 3630, 3620, 3610, 2150, 2140])
    }

    /// Every day of the month: the line joins up, and its end is "Closes at" to the last digit.
    @Test func theLineAlwaysEndsWhereTheMonthCloses() throws {
        #expect(plan().line() == nil)
        let checking = try engine.perform(CreatePool(name: "Checking"), by: .user).output
        try spend("20", "lunch", at(10, 1))
        try engine.perform(LogInflow(amount: "4000", pool: checking.id, at: at(10, 2)), by: .user)
        try engine.perform(AddBill(name: "Rent", amount: "1450", day: 30, from: at(10, 1)), by: .user)
        try engine.perform(AddBill(name: "Phone", amount: "47.10", day: 31, from: at(10, 1)), by: .user)
        try engine.perform(AddBill(name: "Gym", amount: "33.33", day: 5, from: at(10, 1)), by: .user)
        for day in [3, 7, 13, 19, 28] {
            try spend("71.37", "groceries", at(10, day))
        }
        // Half past midnight still belongs to the 13th.
        try spend("10", "taxi", at(10, 14, 0))
        for day in 2 ... 31 {
            let plan = plan(at(10, day, 13))
            let closing = try #require(plan.closing())
            let line = try #require(plan.line())
            #expect(line.end == closing.closesAt && line.days.last?.value == line.end, "day \(day)")
            #expect(line.days.map(\.day) == Array(2 ... 31) && line.today == day, "day \(day)")
            #expect(line.days.filter { !$0.isForecast }.count == (day == 31 ? 29 : day - 1), "day \(day)")
            let now = try #require(line.days.first { $0.day == day })
            #expect(now.value == closing.stillYours - (day == 31 ? closing.billsLeft : 0), "day \(day)")
            #expect(line.drops.allSatisfy { $0.day == ($0.name == "Gym" ? max(5, min(day + 1, 31)) : $0.day) })
        }
        let late = try #require(plan(at(10, 31, 13)).line())
        #expect(late.days.first?.value == 3980 && late.days.last?.value == 4000 - 20 - 10 - 71.37 * 5 - 1530.43)
        #expect(late.days.first { $0.day == 13 }?.value == Decimal(string: "3755.89"))
        #expect(late.drops.map(\.day) == [31, 31, 31])
        let early = try #require(plan(at(10, 2, 13)).line())
        #expect(early.drops.map(\.name) == ["Gym", "Rent", "Phone"] && early.drops.map(\.day) == [5, 30, 31])
    }

    // MARK: Saving

    @Test func aGoalKnowsItsShareAndWhetherItIsOnPlan() throws {
        let japan = try engine.perform(CreatePool(name: "Japan", kind: "saving", opening: "1000"), by: .user).output
        let checking = try engine.perform(CreatePool(name: "Checking", opening: "9000"), by: .user).output
        #expect(throws: ActionError.self) {
            try engine.perform(SetSavingGoal(pool: checking.id, target: "5000"), by: .user)
        }
        #expect(plan().savings().map(\.isOnPlan) == [nil])
        try engine.perform(SetSavingGoal(pool: japan.id, target: "5000", by: at(4, 25, year: 2027), monthly: "500",
                                         day: 31), by: .user)
        // Half way through the plan it asks for about 3,000.
        let half = plan(at(1, 24, year: 2027))
        #expect(half.savings().first?.isOnPlan == false)
        try engine.perform(LogMove(from: checking.id, to: japan.id, sent: "2000", arrived: "2000", at: at(12, 1)),
                           by: .user)
        let saving = try #require(half.savings().first)
        #expect(saving.isOnPlan == true && saving.balance == 3000 && saving.share == 0.6 && saving.monthly == 500)
        #expect(saving.nextMove.map(day) == DateComponents(month: 1, day: 31))
        // Something moved in this month already: the next add is next month's.
        #expect(plan(at(12, 5)).savings().first?.nextMove.map(day) == DateComponents(month: 1, day: 31))
        let clear = try engine.perform(SetSavingGoal(pool: japan.id), by: .user)
        #expect(half.savings().first?.goal == nil && clear.record.receipt == "Japan, goal cleared")
        engine.undo(clear.record)
        #expect(half.savings().first?.goal == 5000)
    }

    // MARK: Debts

    @Test func aDebtFallsByWhatHePaysAndSaysItsPace() throws {
        let car = try engine.perform(AddDebt(name: "Car loan", balance: "6200", monthly: "320", day: 28,
                                             endsOn: at(5, 25, year: 2028)), by: .user).output
        #expect(plan().debts().first?.pace == .onSchedule)
        #expect(plan().nextDrops().first.map { $0.kind == .debt && $0.amount == 320 } == true)
        let paid = try engine.perform(PayDebt(debt: car.id, at: at(10, 26)), by: .user)
        #expect(plan(at(10, 27)).debts().first?.balance == 5880)
        #expect(plan(at(10, 27)).debts().first?.nextDue.map(day) == DateComponents(month: 11, day: 28))
        engine.undo(paid.record)
        #expect(plan(at(10, 27)).debts().first?.balance == 6200)
        try engine.perform(PayDebt(debt: car.id, amount: "2000", at: at(10, 26)), by: .user)
        #expect(plan(at(10, 27)).debts().first?.pace == .ahead)
        // His statement says otherwise: that is the balance from here on.
        engine.now = { [now = at(10, 28)] in now }
        try engine.perform(EditDebt(debt: car.id, balance: "4300"), by: .user)
        #expect(plan(at(10, 29)).debts().first?.balance == 4300)
        let card = try engine.perform(AddDebt(name: "Card", balance: "0", paidInFull: true), by: .user)
        #expect(plan(at(10, 29)).debts().last.map { $0.name == "Card" && $0.balance == 0 && $0.paidInFull } == true)
        #expect(card.record.receipt == "Card, added")
    }

    // MARK: Indices

    @Test func anIndexTakesItsRowsAndSaysItsUsualMonth() throws {
        let loan = try engine.perform(AddDebt(name: "India loan", balance: "5000", monthly: "280", day: 10,
                                              from: at(6, 1)), by: .user).output
        for month in 7 ... 10 {
            try spend("400", "Family in India", at(month, 6))
            try engine.perform(PayDebt(debt: loan.id, at: at(month, 10)), by: .user)
            try spend("42", "badminton courts", at(month, 12))
        }
        try spend("9", "familyhood book", at(10, 13))
        let rule = MoneyRule(words: ["family"], debts: [loan.id])
        try engine.perform(MakeIndex(name: "India", rule: rule), by: .user)
        let india = try #require(plan().indices().first)
        #expect(india.name == "India" && india.month == 680 && india.usual == 680 && india.rows.count == 2)
        #expect(india.months.count == 12 && india.months.suffix(5) == [0, 680, 680, 680, 680])
        #expect(plan().preview(MoneyRule(words: ["badminton"])).usual == 42)
        #expect(plan().usual(kind: "Badminton") == 42)
        // "Not this one".
        var fewer = rule
        fewer.leftOut = [india.rows[0]]
        let edit = try engine.perform(EditIndex(index: india.id, rule: fewer), by: .user)
        #expect(plan().indices().first?.month == 400)
        engine.undo(edit.record)
        #expect(plan().indices().first?.month == 680)
        #expect(throws: ActionError.self) { try engine.perform(MakeIndex(name: "All", rule: MoneyRule()), by: .user) }
    }

    @Test func aMoveCountsOnlyInAnIndexThatNamesItsPool() throws {
        let checking = try engine.perform(CreatePool(name: "Checking", opening: "900"), by: .user).output
        let japan = try engine.perform(CreatePool(name: "Japan", kind: "saving"), by: .user).output
        try engine.perform(LogMove(from: checking.id, to: japan.id, sent: "200", arrived: "200", at: at(10, 2)),
                           by: .user)
        #expect(plan().preview(MoneyRule(movedInto: [japan.id])).month == 200)
        #expect(plan().preview(MoneyRule(pools: [checking.id])).month == 0)
        #expect(plan().preview(MoneyRule(currency: "USD")).month == 0)
    }

    // MARK: Walls

    @Test func nothingIsOfferedNamedOrWrittenInPlainText() throws {
        let rent = try engine.perform(AddBill(name: "Rent", amount: "1459", day: 30), by: .user)
        let care = try engine.perform(AddBill(name: "Therapy", amount: "163", day: 30), by: .user)
        let loan = try engine.perform(AddDebt(name: "Car loan", balance: "6217"), by: .user)
        let index = try engine.perform(MakeIndex(name: "Zanzibar", rule: MoneyRule(words: ["quokka"])), by: .user)
        #expect(care.record.receipt == "Private bill, added")
        let shown = plan().dues(monthOf: at(10, 25))
        #expect(Set(shown.map(\.name)) == ["Rent", "Private bill"])
        #expect(shown.first { $0.isPrivate }?.amount == 163)
        for object in [rent.output, care.output, loan.output, index.output] {
            #expect(ObjectPrivacy.shownLabel(of: object, in: store, classes: engine.classes)?
                .hasPrefix("Private") == true)
            #expect(TessAskRouter.isUnnameable(object, classes: engine.classes))
        }
        let names = ["addBill", "editBill", "stopBill", "payBill", "setSavingGoal", "addDebt", "editDebt", "payDebt",
                     "makeIndex", "editIndex"]
        for name in names {
            #expect(ActionRegistry.descriptors.contains { $0.name == name }, "\(name)")
            #expect(!ActionRegistry.offered.contains { $0.name == name }, "\(name)")
        }
        let copy = try JSONEncoder().encode(TesseraExport(context: store.context))
        let text = String(decoding: copy, as: UTF8.self)
        let plain = try JSONEncoder().encode(TesseraExport(context: store.context, maskingPrivate: false))
        #expect(String(decoding: plain, as: UTF8.self).contains("\"1459\""))
        // Quoted, as an amount is stored: bare digits also turn up inside ids and times.
        for word in ["\"1459\"", "\"163\"", "\"6217\"", "Therapy", "quokka", "Zanzibar"] {
            #expect(!text.contains(word), "\(word)")
        }
    }
}
