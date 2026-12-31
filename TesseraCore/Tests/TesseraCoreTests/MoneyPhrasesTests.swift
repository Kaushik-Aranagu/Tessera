import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// Money slice 4: the phrases, the groceries total, the month answer, and the Now rule. Thu 15 Oct 2026, 18:10 in
/// Los Angeles.
@MainActor
struct MoneyPhrasesTests {
    let store = ObjectStore.open(inMemory: true)
    let engine: ActionEngine
    let grammar: TessGrammar
    let context = TessContext(now: TesseraDayTests.at(10, 15, 18, 10), calendar: TesseraDayTests.calendar)

    init() throws {
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        grammar = TessGrammar(store: store, classes: engine.classes)
    }

    func read(_ phrase: String) -> String {
        switch grammar.parse(phrase, context: context) {
        case nil: "nil"
        case let .spend(amount, note, on)?:
            "spend \(amount.typed)\(amount.currency.map { " " + $0 } ?? "") [\(note)]"
                +
                (on
                    .map {
                        " " + TesseraDayTests.calendar.dateComponents([.month, .day], from: $0).day.map(String.init)!
                    } ??
                    "")
        case let .shopTotal(amount)?: "total \(amount.typed)"
        case .skipShopTotal?: "skip"
        case let .ask(line)?: "ask \(line)"
        case let .task(title, _)?: "task \(title)"
        case .lift?: "lift"
        case .groceries?: "groceries"
        case let parse?: "\(parse)".prefix(12).description
        }
    }

    func finishedShop(at finish: Date) throws {
        try engine.perform(AddGroceries(lines: ["milk"]), by: .user)
        try engine.perform(StartShop(time: finish.addingTimeInterval(-1800)), by: .user)
        try engine.perform(FinishShop(time: finish), by: .user)
    }

    @Test(arguments: [
        ("spent 12.40 lunch", "spend 12.40 [lunch]"), ("spent 4.50 on coffee", "spend 4.50 [coffee]"),
        ("spent 12.40 for lunch", "spend 12.40 [lunch]"), ("12.40 lunch", "spend 12.40 [lunch]"),
        ("spent 20 eur taxi", "spend 20 eur EUR [taxi]"), ("€8 parking yesterday", "spend €8 EUR [parking] 14"),
        ("spent 30 dinner sat", "spend 30 [dinner] 10"), ("spent 8.50 bar", "spend 8.50 [bar]"),
        ("6.50 cab", "spend 6.50 [cab]"), ("paid rent 1200", "spend 1200 [rent]"),
        ("paid rent 1,200", "spend 1,200 [rent]"), ("paid 40 for gas", "spend 40 [gas]"),
        ("spent $23.47 at trader joe's sat", "spend $23.47 USD [trader joe's] 10"),
        ("spent 12.40", "spend 12.40 []"),
    ])
    func theLogPhrases(_ phrase: String, _ expected: String) {
        #expect(read(phrase) == expected)
    }

    @Test(arguments: [
        ("bench 82.50 x 8", "lift"), ("pay rent 650 fri", "task Pay rent 650"), ("milk, eggs, 2 lemons", "groceries"),
        ("spent the day at the beach sat", "task"), ("spent 2 hours on taxes", "nil"), ("38.20", "privateNote"),
        ("450 groceries", "nil"), ("12.40 lunch tomorrow", "task"), ("82.50 kg", "privateNote"),
        ("5.00 km", "nil"), ("1.50 hours", "nil"), ("spent 1.50 hours on taxes", "nil"), ("squat 100.00 kg", "nil"),
    ])
    func notMoney(_ phrase: String, _ expected: String) {
        let got = read(phrase)
        #expect(got.hasPrefix(expected) || got == expected, "\(phrase): \(got)")
        #expect(!got.hasPrefix("spend") && !got.hasPrefix("total"), "\(phrase): \(got)")
    }

    @Test func aBareAmountIsATotalOnlyWhileOneIsAwaited() throws {
        #expect(read("38.20").hasPrefix("privateNote") && read("shop total 84.10") == "spend 84.10 [groceries]")
        try finishedShop(at: context.now.addingTimeInterval(-3600))
        #expect(read("38.20") == "total 38.20" && read("£38.20") == "total £38.20")
        #expect(read("shop total 84.10") == "total 84.10" && read("total 38.20") == "total 38.20")
        #expect(read("skip") == "skip" && read("no total") == "skip")
        // A spend with a word is still a spend.
        #expect(read("spent 12.40 lunch") == "spend 12.40 [lunch]")
    }

    @Test func receiptsNameTheThingFirstAndTheSignSitsAgainstTheAmount() async {
        let tess = TessCaptureEngine(engine: engine)
        let coffee = await tess.capture("spent 12.40 on coffee", context: context)
        #expect(coffee.line == "Coffee, 12.40" && coffee.records.map(\.action) == ["logSpend"])
        let euro = await tess.capture("€8 parking", context: context)
        #expect(euro.line == "Parking, €8.00")
        let bare = await tess.capture("spent 12.40", context: context)
        #expect(bare.line == "Spent 12.40")
        let walled = await tess.capture("spent 90 on lexapro", context: context)
        #expect(walled.line == "Private spend, 90.00" && !walled.line.lowercased().contains("lexapro"))
        // No copy claims that money never goes anywhere.
        #expect(![coffee, euro, bare, walled].contains { $0.line.lowercased().contains("never") })
    }

    @Test func theTotalIsLoggedLinkedAndSkippableOnce() async throws {
        let tess = TessCaptureEngine(engine: engine)
        try finishedShop(at: context.now.addingTimeInterval(-3600))
        let logged = await tess.capture("shop total 84.10", context: context)
        #expect(logged.line == "Groceries, 84.10" && logged.records.map(\.action) == ["logShopTotal"])
        // Asked once: it is not awaited any more.
        #expect(ShopReceipt(store: store, classes: engine.classes).awaiting(at: context.now) == nil)
        try finishedShop(at: context.now.addingTimeInterval(-600))
        let skipped = await tess.capture("skip", context: context)
        #expect(skipped.line == "Groceries total, skipped" && skipped.records.map(\.action) == ["skipShopTotal"])
        #expect(ShopReceipt(store: store, classes: engine.classes).awaiting(at: context.now) == nil)
    }

    @Test func theMonthQuestionIsAnsweredFromTheLogOnThePhone() async throws {
        let tess = TessCaptureEngine(engine: engine)
        for phrase in ["how much this month", "how much did I spend this month", "what have I spent this month"] {
            let empty = await tess.capture(phrase, context: context)
            #expect(empty.line == "Nothing logged yet in October", "\(phrase): \(empty.line)")
        }
        try engine.perform(LogSpend(amount: 12.4, typed: "12.40", note: "lunch", spentAt: context.now), by: .user)
        try engine.perform(LogSpend(amount: 3.1, typed: "3.10", note: "coffee", spentAt: context.now), by: .user)
        let line = await tess.capture("how much this month", context: context).line
        #expect(line == "About 16 spent so far in October. That includes about 12 on lunch and about 3 on coffee",
                "\(line)")
        // A question about money that is not the month is not answered by this rule.
        #expect(read("how much is a stone in kg") == "nil" || !read("how much is a stone in kg")
            .contains("in October"))
    }

    // Typed and out of the attribute: the compiler gives up on a long list of joined strings there.
    nonisolated static let inSeptember: String =
        "About 1,610 spent in September. That includes about 1,450 on rent and about 60 on taxi"
    nonisolated static let unclear: String = TessGrammar.unclearSpending
    nonisolated static let asked: [(String, String)] = [
        ("what did I spend last month", inSeptember),
        ("How much did I spend in September?", inSeptember),
        ("How much did I spend in the last month", inSeptember),
        ("how much did I spend in December", "About 9 spent on coffee in December 2025"),
        ("how much did I spend in September 2025", "Nothing logged in September 2025"),
        ("how much did I spend on coffee this month", "About 12 spent on coffee so far in October"),
        ("how much on coffee this month", "About 12 spent on coffee so far in October"),
        ("what did I spend on coffee last month?", "About 30 spent on coffee in September"),
        ("how much did coffee cost last month", "About 30 spent on coffee in September"),
        ("how much did I spend on taxis in September", "About 60 spent on taxis in September"),
        ("how much did I spend on taxis this month", "Nothing logged on taxis yet in October"),
        ("how much did I pay for bills last month", "About 1,495 spent on bills in September"),
        ("how much did I spend on eating out this month", "I don't see anything logged as eating out"),
        ("how much money went out last month", inSeptember),
        ("what did I spend the most on this month", "About 12 spent on coffee so far in October"),
        ("how much more did I spend this month than last month", unclear),
        ("how much did I spend two months ago", unclear),
        ("how much do I spend a month", unclear),
        ("how much did I spend on the phone bill last month", "About 45 spent on phone bill in September"),
        ("how much did I pay Sam last month", "About 25 spent on Sam in September"),
        ("how much did i spend on sam last month", "About 25 spent on Sam in September"),
        ("how much have we paid for coffee this month", "About 12 spent on coffee so far in October"),
        ("what's my spending on coffee this month", "About 12 spent on coffee so far in October"),
        ("how much did I spend on lexapro last month", "I don't see that in what you logged"),
    ]

    /// The month and the kind he asked about, never another sum. Today is October 15.
    @Test(arguments: asked)
    func theMonthAndTheKindHeAsksAbout(_ phrase: String, _ answer: String) throws {
        let calendar = context.calendar
        for (typed, note, year, month) in [("12.40", "coffee", 2026, 10), ("30", "coffee with Sam", 2026, 9),
                                           ("60", "taxi", 2026, 9), ("9", "coffee", 2025, 12),
                                           ("25", "Sam", 2026, 9)]
        {
            let at = calendar.date(from: DateComponents(year: year, month: month, day: 5, hour: 12))
            try engine.perform(LogSpend(amount: #require(Double(typed)), typed: typed, note: note, spentAt: at),
                               by: .user)
        }
        let september = try #require(calendar.date(from: DateComponents(year: 2026, month: 9, day: 5, hour: 12)))
        let rent = try engine.perform(AddBill(name: "Rent", amount: "1450", day: 5, from: september), by: .user).output
        try engine.perform(PayBill(bill: rent.id, at: september), by: .user)
        let phone = try engine.perform(AddBill(name: "Phone", amount: "45", day: 6, from: september), by: .user).output
        try engine.perform(PayBill(bill: phone.id, at: september), by: .user)
        #expect(read(phrase) == "ask \(answer)")
    }

    /// Tess keeps what doesn't plainly ask what he spent (Core's sentences), and what was always hers.
    @Test(arguments: [
        "How much was I paid last month", "how much have I been paid this month", "How much did Sam pay me last month",
        "how much did Sam spend last month", "how much did I get paid last month", "How much money do I have this month",
        "how much money did I get this month", "How much coffee did I have last month",
        "what workouts have I logged this month", "how much water have I logged this month",
        "how much protein have I logged this month", "how much sleep have I logged this month",
        "How much went in last month",
        "what have I logged this month", "How much time did I spend at the gym this month",
        "how much time did I spend on coffee this month", "what do I pay in November", "what do I pay this month",
        "what's rent in December", "how much is rent this month", "how much will I spend in November",
        "how much did I spend on eating out in September", "how much on the bench this month",
        "how much coffee this month", "how much more did I spend in September than in August",
        "how much did I spend on coffee", "how much did I lift last month",
    ])
    func whatIsNotPlainStaysWithTess(_ phrase: String) throws {
        for (typed, note, on) in [("30", "coffee with Sam", 5), ("12", "coffee", 8)] {
            let at = context.calendar.date(from: DateComponents(year: 2026, month: 9, day: on, hour: 12))
            try engine.perform(LogSpend(amount: #require(Double(typed)), typed: typed, note: note, spentAt: at), by: .user)
            try engine.perform(LogSpend(amount: #require(Double(typed)), typed: typed, note: note,
                                        spentAt: context.now), by: .user)
        }
        #expect(read(phrase) == "nil")
    }

    @Test func nowAsksForTheTotalAfterAShopAndTheAskCanBeSkipped() throws {
        let finish = context.now.addingTimeInterval(-1800)
        try finishedShop(at: finish)
        let picker = NowPicker(engine: engine)
        let calendar = TesseraDayTests.calendar
        let now = picker.pick(at: context.now, calendar: calendar).now
        #expect(now?.title == "Groceries total?" && now?.kind == .offer)
        // Skipped: it goes and does not return.
        try engine.perform(SkipShopTotal(time: context.now), by: .user)
        #expect(picker.pick(at: context.now, calendar: calendar).now?.title != "Groceries total?")
        // Outside quiet hours only: at 23:30 it stays quiet.
        let late = TesseraDayTests.at(10, 15, 23, 30)
        try finishedShop(at: late.addingTimeInterval(-600))
        #expect(picker.pick(at: late, calendar: calendar).now?.title != "Groceries total?")
    }

    @Test func thousandsReadAsThousands() {
        #expect(MoneyAmount.parse("1,000")?.amount == 1000 && MoneyAmount.parse("1,234.50")?
            .amount == Decimal(string: "1234.5"))
        #expect(MoneyAmount.parse("12,40")?.amount == Decimal(string: "12.4"))
    }

    @Test func onlyAMoneyQuestionIsAnsweredWithTheMonthLine() {
        #expect(read("how much did I lift this month") != "ask Nothing logged yet in October")
        #expect(!read("how much did I lift this month").contains("in October"))
        #expect(!read("how much did I run so far this month").contains("in October"))
        #expect(read("how much this month").contains("in October"))
        #expect(read("how much did I pay this month").contains("in October"))
        #expect(read("how much did I spend this month").contains("in October"))
    }

    @Test func theTotalIsAskedOnlyInsideTheTwoHourWindow() throws {
        let finish = context.now.addingTimeInterval(-3 * 3600)
        try finishedShop(at: finish)
        #expect(read("38.20").hasPrefix("privateNote"))
        #expect(read("skip") != "skip")
        try finishedShop(at: context.now.addingTimeInterval(-3600))
        #expect(read("38.20") == "total 38.20")
    }

    @Test func aDayPassIsASpendButHoursAreNot() {
        #expect(read("spent 12.00 day pass") == "spend 12.00 [day pass]")
        #expect(read("spent 12.00 week pass") == "spend 12.00 [week pass]")
        #expect(read("spent 1.50 hours on taxes") == "nil")
        for phrase in ["spent 1 hour on taxes", "spent 1 day at the beach", "spent 1 week in Rome",
                       "spent 1 mile on foot"]
        {
            #expect(read(phrase) == "nil", "\(phrase)")
        }
    }

    @Test func receiptsGroupThousandsAndTheMonthLineShowsTheTopTwo() async throws {
        let tess = TessCaptureEngine(engine: engine)
        let rent = await tess.capture("paid rent 2100", context: context)
        #expect(rent.line == "Rent, 2,100.00")
        try engine.perform(LogSpend(amount: 80, typed: "80", note: "groceries", spentAt: context.now), by: .user)
        try engine.perform(LogSpend(amount: 20, typed: "20", note: "lunch", spentAt: context.now), by: .user)
        try engine.perform(LogSpend(amount: 5, typed: "5", note: "coffee", spentAt: context.now), by: .user)
        let line = await tess.capture("how much this month", context: context).line
        let answer = "About 2,205 spent so far in October. That includes about 2,100 on rent and about 80 on groceries"
        #expect(line == answer)
    }
}
