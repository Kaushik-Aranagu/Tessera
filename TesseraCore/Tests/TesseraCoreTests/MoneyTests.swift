import Foundation
@testable import TesseraCore
import Testing

/// Money slices 1 to 3 (docs/product/ship-list-m5-money.md, with its Oct 17 amendments).
@MainActor
struct MoneyTests {
    let store = ObjectStore.open(inMemory: true)
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))!
    }

    func engine() throws -> ActionEngine {
        try ActionEngine(store: store, classes: store.prepareCatalog())
    }

    @Test(arguments: [
        ("12.40 lunch", "12.40", nil as String?), ("12,40", "12,40", nil), ("€8", "€8", "EUR"), (
            "£4.50 cab",
            "£4.50",
            "GBP"
        ),
        ("$3", "$3", "USD"), ("20 eur taxi", "20 eur", "EUR"), ("20 euros", "20 euros", "EUR"),
        ("23 quid", "23 quid", "GBP"), ("500 rs", "500 rs", "INR"), ("₹500", "₹500", "INR"),
        ("450 groceries", "450", nil),
    ])
    func theAmountIsKeptAsTypedAndTheCodeOnlyWhenSaid(_ text: String, _ typed: String, _ code: String?) throws {
        let parsed = try #require(MoneyAmount.parse(text))
        #expect(parsed.typed == typed && parsed.currency == code, "\(parsed)")
    }

    @Test func theNoteIsWhatFollowsTheAmount() {
        #expect(MoneyAmount.note(after: "12.40 lunch with sam") == "lunch with sam")
        #expect(MoneyAmount.note(after: "20 eur taxi") == "taxi")
        #expect(MoneyAmount.parse("lunch") == nil)
    }

    @Test func logSpendWritesTheFieldsThingFirstAndUndoRemovesIt() throws {
        let engine = try engine()
        let made = try engine.perform(
            LogSpend(amount: 12.40, typed: "12.40", note: "lunch with sam", spentAt: at(15, 13, 10)), by: .user
        )
        let spend = made.output
        #expect(spend.title == "12.40 lunch with sam" && made.record.summary == "12.40 lunch with sam")
        #expect(made.record.receipt == "Lunch with sam, 12.40")
        #expect(store.value("category", of: spend)?.stringValue == "lunch")
        #expect(store.value("currency", of: spend)?.stringValue == "")
        engine.undo(made.record)
        #expect(spend.isDeleted)
    }

    @Test func aBadAmountIsRefused() throws {
        let engine = try engine()
        #expect(throws: ActionError.self) { try engine.perform(LogSpend(amount: 0), by: .user) }
        #expect(throws: ActionError.self) { try engine.perform(LogSpend(amount: .infinity), by: .user) }
    }

    @Test func editSpendChangesTheTitleToo() throws {
        let engine = try engine()
        let spend = try engine.perform(LogSpend(amount: 12.40, typed: "12.40", note: "lunch"), by: .user).output
        let edited = try engine.perform(EditSpend(spend: spend.id, amount: 13, typed: "13.00", note: "lunch with sam"),
                                        by: .user)
        #expect(spend.title == "13.00 lunch with sam" && edited.record.receipt == "13.00 lunch with sam, changed")
    }

    @Test func aSpendIsPrivateEverywhereButItsOwnPageAndTheExportMasksIt() throws {
        let engine = try engine()
        let spend = try engine.perform(LogSpend(amount: 12.40, typed: "12.40", note: "lunch"), by: .user).output
        #expect(ObjectPrivacy.label(of: spend, in: store, classes: engine.classes) == "Private spend")
        let data = try TesseraExport(context: store.context).encoded()
        #expect(try ExportLeaks.found(["12.40", "lunch"], numbers: [12.4], in: data).isEmpty)
    }

    @Test func aTimestampThatReadsLikeTheAmountIsNotALeak() throws {
        // The export's dates carry fractional seconds, so "...:12.404Z" contains the characters "12.40". That made the
        // masking test above fail about once in a hundred runs although nothing leaked (Oct 22). Pin it.
        let engine = try engine()
        let spend = try engine.perform(LogSpend(amount: 12.40, typed: "12.40", note: "lunch"), by: .user).output
        spend.createdAt = Date(timeIntervalSince1970: 1_792_685_412.405) // 16:10:12.405 UTC
        let data = try TesseraExport(context: store.context).encoded()
        #expect(String(decoding: data, as: UTF8.self).contains("12.40")) // the characters are there, in a date
        #expect(try ExportLeaks.found(["12.40", "lunch"], numbers: [12.4], in: data).isEmpty)
        // And the helper does catch a real leak.
        let leaked = try TesseraExport(context: store.context, maskingPrivate: false).encoded()
        #expect(try !ExportLeaks.found(["12.40"], in: leaked).isEmpty)
    }

    // MARK: Ledger

    @Test func exactCentsNotDoubles() throws {
        let engine = try engine()
        for amount in ["0.10", "0.20"] {
            try engine.perform(
                LogSpend(amount: #require(Double(amount)), typed: amount, note: "coffee", spentAt: at(15, 9)),
                by: .user
            )
        }
        let ledger = SpendLedger(store: store, classes: engine.classes)
        #expect(ledger.monthLine(for: at(20, 12), calendar: calendar) == "About 0.30 spent on coffee so far in October")
    }

    @Test func aMixedMonthHasOneLinePerCurrencyAndNeverSumsAcross() throws {
        let engine = try engine()
        try engine.perform(LogSpend(amount: 312.40, typed: "312.40", note: "groceries", spentAt: at(2, 10)), by: .user)
        try engine.perform(LogSpend(amount: 86.10, typed: "86.10", note: "lunch", spentAt: at(3, 10)), by: .user)
        try engine.perform(LogSpend(amount: 5, typed: "5", note: "tea", spentAt: at(4, 10)), by: .user)
        for _ in 0 ..< 3 {
            try engine.perform(LogSpend(amount: 20, typed: "20 eur", currency: "EUR", note: "taxi", spentAt: at(5, 10)),
                               by: .user)
        }
        let line = SpendLedger(store: store, classes: engine.classes).monthLine(for: at(20, 12), calendar: calendar)
        let answer = "About 404 and €60 spent so far in October. That includes about 312 on groceries and about 86 on lunch"
        #expect(line == answer)
    }

    /// Unmarked and dollars are one sum, and a private kind is counted without its name.
    @Test func theMonthNeverNamesAPrivateKind() throws {
        let engine = try engine()
        let spends: [(Double, String?, String)] = [
            (1450, nil, "rent"), (120, "USD", "lexapro"), (20, "USD", "lunch"),
        ]
        for (amount, currency, note) in spends {
            try engine.perform(LogSpend(amount: amount, typed: "\(Int(amount))", currency: currency, note: note,
                                        spentAt: at(3, 10)), by: .user)
        }
        #expect(SpendLedger(store: store, classes: engine.classes).monthLine(for: at(20, 12), calendar: calendar)
            == "About 1,590 spent so far in October. That includes about 1,450 on rent and about 20 on lunch")
    }

    @Test func anEmptyMonthAndTheMonthsEdges() throws {
        let engine = try engine()
        let ledger = SpendLedger(store: store, classes: engine.classes)
        #expect(ledger.monthLine(for: at(20, 12), calendar: calendar) == "Nothing logged yet in October")
        // 00:30 on 1 November is still October (the day turns at 4 am).
        let late = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 0, minute: 30)))
        try engine.perform(LogSpend(amount: 9, typed: "9.00", note: "cab", spentAt: late), by: .user)
        #expect(ledger.entries(inMonthOf: at(20, 12), calendar: calendar).count == 1)
        #expect(ledger.entries(inMonthOf: late.addingTimeInterval(6 * 3600), calendar: calendar).isEmpty)
    }

    /// The quick way and the full one read the same amount, the same words and the same currency.
    @Test func plainDigitsReadTheSameTheQuickWay() {
        let numbers = ["0", "5", "007", "12.40", "12,40", "12.4", "12,4", "1200", "1450.05", "999999999999999", "0.10",
                       "1,000", "1,234.50", "12.345", "12.", ".5", "1.2.3", "9999999999999999", "", " 8 ", "٣"]
        var quick = 0
        for sign in ["", "$", "€", "£", "₹", "¥", "$$", "€ "] {
            for text in numbers.flatMap({ [sign + $0, sign + $0 + " eur", sign + $0 + "\u{301}"] }) {
                guard let plain = MoneyAmount.plain(text) else { continue }
                quick += 1
                #expect(plain == MoneyAmount.read(text), "\(text)")
                #expect(MoneyAmount.read(text).map { "\($0.amount)" } == "\(plain.amount)", "\(text)")
            }
        }
        #expect(quick == 55)
    }

    /// The month's amounts are kept between reads, and never past a change: a new spend, a new figure, an Undo, a
    /// delete, or a write that didn't go through the store.
    @Test func aChangedSpendIsReadAgain() throws {
        let engine = try engine()
        let ledger = SpendLedger(store: store, classes: engine.classes)
        func amounts() -> [Decimal] {
            ledger.entries(inMonthOf: at(20, 12), calendar: calendar).map(\.amount)
        }
        #expect(amounts().isEmpty)
        let lunch = try engine.perform(LogSpend(amount: 12, typed: "12", note: "lunch", spentAt: at(15, 13)), by: .user)
        let tea = try engine.perform(LogSpend(amount: 3, typed: "3", note: "tea", spentAt: at(16, 13)), by: .user)
        #expect(amounts() == [3, 12] && amounts() == [3, 12])
        try store.set("typed", to: .text("14.50"), on: lunch.output)
        #expect(amounts() == [3, Decimal(string: "14.5")])
        engine.undo(tea.record)
        #expect(amounts() == [Decimal(string: "14.5")])
        lunch.output.deletedAt = at(17, 9)
        #expect(amounts().isEmpty)
    }

    // MARK: The groceries total

    func finishedShop(_ engine: ActionEngine, at finish: Date) throws {
        try engine.perform(AddGroceries(lines: ["milk"]), by: .user)
        try engine.perform(StartShop(time: finish.addingTimeInterval(-1800)), by: .user)
        try engine.perform(FinishShop(time: finish), by: .user)
    }

    @Test func theTotalIsAskedOnlyInsideTwoHours() throws {
        let engine = try engine()
        let finish = at(15, 17)
        try finishedShop(engine, at: finish)
        let receipt = ShopReceipt(store: store, classes: engine.classes)
        #expect(receipt.awaiting(at: finish.addingTimeInterval(1 * 3600 + 59 * 60)) != nil)
        #expect(receipt.awaiting(at: finish.addingTimeInterval(2 * 3600 + 60)) == nil)
        #expect(receipt.nowPrompt(at: finish.addingTimeInterval(600), calendar: calendar, somethingRuns: false)
            == "Groceries total?")
        #expect(receipt.nowPrompt(at: finish.addingTimeInterval(600), calendar: calendar, somethingRuns: true) == nil)
    }

    @Test func loggingTheTotalLinksTheShopAndEndsTheQuestion() throws {
        let engine = try engine()
        let finish = at(15, 17)
        try finishedShop(engine, at: finish)
        let logged = try engine.perform(
            LogShopTotal(amount: 38.20, typed: "38.20", time: finish.addingTimeInterval(300)),
            by: .user
        )
        #expect(logged.output.title == "38.20 Groceries" && logged.record.receipt == "Groceries, 38.20")
        #expect(store.value("category", of: logged.output)?.stringValue == "groceries")
        let receipt = ShopReceipt(store: store, classes: engine.classes)
        #expect(receipt.awaiting(at: finish.addingTimeInterval(400)) == nil)
        #expect(throws: ActionError.self) { try engine.perform(
            LogShopTotal(amount: 1, time: finish.addingTimeInterval(500)),
            by: .user
        ) }
    }

    @Test func skippingIsAskedOnceAndUndoBringsItBack() throws {
        let engine = try engine()
        let finish = at(15, 17)
        try finishedShop(engine, at: finish)
        let skipped = try engine.perform(SkipShopTotal(time: finish.addingTimeInterval(300)), by: .user)
        #expect(skipped.record.receipt == "Groceries total, skipped")
        let receipt = ShopReceipt(store: store, classes: engine.classes)
        #expect(receipt.awaiting(at: finish.addingTimeInterval(400)) == nil)
        engine.undo(skipped.record)
        #expect(receipt.awaiting(at: finish.addingTimeInterval(400)) != nil)
    }

    @Test func noQuestionWithoutAFinishedShop() throws {
        let engine = try engine()
        #expect(ShopReceipt(store: store, classes: engine.classes).awaiting(at: at(15, 17)) == nil)
    }
}
