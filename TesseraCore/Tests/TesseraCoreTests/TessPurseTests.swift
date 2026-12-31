import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// Pay, bills and debts said to Tess anywhere: one reading, one record, one Undo, and no figure said back.
@MainActor
struct TessPurseTests {
    let store = ObjectStore.open(inMemory: true)
    let engine: ActionEngine
    let context: TessContext

    init() throws {
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        let now = Date(timeIntervalSince1970: 1_792_911_600)
        engine.now = { now }
        context = TessContext(now: now)
        try engine.perform(AddBill(name: "Rent", amount: "1450", day: 28), by: .user)
    }

    @Test func sheHearsMoneyAndSaysNoFigure() throws {
        let capture = TessCaptureEngine(engine: engine)
        for (said, line) in [("got paid 2150", "Pay, logged"), ("paid rent", "Rent, paid"),
                             ("netflix is 15.99 on the 12th", "Netflix, added"), ("rent is 1500 now", "Rent, changed"),
                             ("I owe 7480 on the car loan, 320 a month on the 28th", "Car loan, added"),
                             ("save 4200 for Japan by May", "Japan, goal set")]
        {
            let result = try #require(capture.grammarCapture(said, context: context), "\(said)")
            #expect(result.line == line && result.records.count == 1, "\(said): \(result.line)")
            #expect(!result.line.contains { $0.isNumber }, "\(said)")
        }
    }

    @Test func aMissingDayIsAskedAndNothingIsWritten() throws {
        let result = try #require(TessCaptureEngine(engine: engine).grammarCapture("spotify 11.99 a month",
                                                                                   context: context))
        #expect(result.records.isEmpty && result.asking == .line)
        #expect(result.line.hasPrefix("Which day is Spotify due?"))
    }

    @Test func saidTwiceSheSaysItIsPaidAndOnlyItsOwnWordsGoOn() throws {
        let capture = TessCaptureEngine(engine: engine)
        #expect(try #require(capture.grammarCapture("rent is paid", context: context)).records.count == 1)
        let again = try #require(capture.grammarCapture("rent is paid", context: context))
        #expect(again.records.isEmpty && again.line.hasPrefix("Already paid today, the next one is Nov 28"))
        let early = try #require(capture.grammarCapture("pay Nov 28 early", context: context))
        #expect(early.records.count == 1 && early.line == "Rent, paid")
    }

    @Test func aDayHeNamesIsKeptAnywhere() throws {
        let capture = TessCaptureEngine(engine: engine)
        let result = try #require(capture.grammarCapture("paid rent yesterday", context: context))
        #expect(result.records.count == 1 && result.line == "Rent, paid")
        let plan = MoneyPlan(store: store, classes: engine.classes, now: context.now)
        let paid = try #require(plan.bills().first.flatMap { plan.payments(toward: $0.id).first })
        #expect(Calendar.current.isDate(paid.at, inSameDayAs: context.now.addingTimeInterval(-86400)))
    }

    /// "Is paid" with a day can say when it is due, and most sentences with "paid" in them are a task or a note.
    @Test(arguments: [
        "rent is paid on the 1st", "rent is paid on Monday", "rent is paid Friday", "Rent’s paid on the 28th",
        "rent is always paid on the 1st", "get rent paid Friday", "make sure rent is paid on Friday",
        "note rent was paid on Friday", "Sam paid rent Friday", "rent isn't paid Friday", "has rent been paid Friday",
        "paid parking Friday", "paid leave Friday", "paid rent by Friday", "pay rent on Friday", "rent will be paid Friday",
    ])
    func anOrdinarySentenceIsNoPayment(_ said: String) throws {
        _ = TessCaptureEngine(engine: engine).grammarCapture(said, context: context)
        let plan = MoneyPlan(store: store, classes: engine.classes, now: context.now)
        #expect(!plan.spends().contains { $0.bill != nil }, "\(said)")
    }

    @Test func theRouterSendsItToMoney() {
        let router = WriteRouter(engine: engine)
        for said in ["got paid 2150", "paid rent", "paid rent 1475", "netflix is 15.99 on the 12th"] {
            guard case let .one(candidate) = router.route(said, context: context) else {
                Issue.record("\(said) had no single reading")
                continue
            }
            #expect(candidate.app == .money && !candidate.receipt.contains { $0.isNumber }, "\(said)")
        }
    }

    /// The name stays inside the Purse, and a private one stays private there too.
    @Test func onlyThePurseHearsTheName() throws {
        let router = WriteRouter(engine: engine), capture = TessCaptureEngine(engine: engine)
        for (inPurse, line) in [(false, "Bill, paid"), (true, "Rent, paid")] {
            guard case let .one(candidate) = router.route("paid rent", context: context) else {
                Issue.record("no single reading")
                return
            }
            let result = router.perform(candidate, with: capture, context: context, inPurse: inPurse)
            #expect(result.line == line && result.records.count == 1)
            result.records.forEach { engine.undo($0) }
        }
    }

    @Test func aTaskASpendAndASetKeepTheirReading() {
        let grammar = TessGrammar(store: store, classes: engine.classes)
        for said in ["pay rent 650 fri", "spent 12.40 lunch", "12.40 lunch", "bench 82.50 x 8", "got milk",
                     "paid 12.40 lunch", "milk, eggs, 2 lemons"]
        {
            if case .purse? = grammar.parse(said, context: context) {
                Issue.record("\(said) was read as the Purse's")
            }
        }
    }
}
