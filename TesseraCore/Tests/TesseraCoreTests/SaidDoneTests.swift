import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// "It's paid" with a thing's page open is about that thing; with nothing open she asks which one.
@MainActor
struct SaidDoneTests {
    let base: HandedTests

    init() throws {
        base = try HandedTests()
    }

    /// What she says instead of doing something; does what the words do otherwise.
    private func say(_ phrase: String, on object: ObjectRecord) throws -> String? {
        switch base.things.hears(phrase, onPageOf: object.id) {
        case let .does(action)?:
            try run(action)
            return "did"
        case let .says(line)?: return line
        case nil: return nil
        }
    }

    private func run(_ action: some EngineAction) throws {
        try base.engine.perform(action, by: .user)
    }

    private func isDone(_ object: ObjectRecord) -> Bool {
        base.store.value("isDone", of: object) == .bool(true)
    }

    @Test(arguments: [
        "It’s paid",
        "It's paid today",
        "it's done",
        "I paid it",
        "Mark it as paid",
        "paid",
        "Hey Tess, it's paid"
    ])
    func theOpenBillOrLoanIsPaidOnce(_ words: String) throws {
        let from = base.kitchen.ago(3)
        let owed = try [
            base.engine.perform(AddBill(name: "Water", amount: "40", day: 30, from: from), by: .user).output,
            base.engine.perform(
                AddDebt(name: "Car loan", balance: "900", monthly: "300", day: 30, from: from),
                by: .user
            )
            .output,
        ]
        for thing in owed {
            #expect(try say(words, on: thing) == "did")
            #expect(try say(words, on: thing)
                == "Already paid today, the next one is Nov 30. To pay that too, say pay Nov 30 early")
            let plan = MoneyPlan(store: base.store, classes: base.kitchen.classes, now: base.now,
                                 calendar: base.kitchen.calendar)
            #expect(plan.payments(toward: thing.id).count == 1)
        }
    }

    @Test func aPrivateBillIsPaidOnItsPageWithoutItsName() throws {
        let bill = try base.engine.perform(AddBill(name: "Lexapro", amount: "40", day: 30, from: base.kitchen.ago(3)),
                                           by: .user).output
        #expect(base.things.about(bill.id) == nil)
        guard case let .does(action)? = base.things.hears("it's paid", onPageOf: bill.id) else {
            Issue.record("a private bill isn't paid")
            return
        }
        #expect(action.receipt(in: base.store)?.contains("Lexapro") == false)
        try run(action)
        #expect(try say("it's paid", on: bill)?.hasPrefix("Already paid today") == true)
    }

    /// He gave it no day, or no monthly payment either.
    @Test func aDebtWithNoDayIsPaidOnceADay() throws {
        let laptop = try base.engine.perform(AddDebt(name: "Laptop", balance: "840", monthly: "280",
                                                     from: base.kitchen.ago(3)), by: .user).output
        #expect(try say("it's paid", on: laptop) == "did")
        #expect(try say("it's paid", on: laptop) == "Already paid today. To pay more, say how much too")
        let plan = MoneyPlan(store: base.store, classes: base.kitchen.classes, now: base.now,
                             calendar: base.kitchen.calendar)
        #expect(plan.payments(toward: laptop.id).map(\.amount) == [280])
        let sofa = try base.engine.perform(AddDebt(name: "Sofa", balance: "300", from: base.kitchen.ago(3)), by: .user)
            .output
        #expect(try say("it's paid", on: sofa) == "How much was it? Say paid and the amount, with its name")
    }

    @Test func aBillThatIsNotPaidStaysOwed() throws {
        let water = try base.engine.perform(AddBill(name: "Water", amount: "40", day: 30, from: base.kitchen.ago(3)),
                                            by: .user).output
        for words in [
            "it's not paid",
            "is it paid?",
            "is it paid",
            "it's paid by Sam",
            "it isn't paid",
            "phone is paid",
            "buy milk",
            "I need to pay it",
            "it'll be paid",
        ] {
            #expect(try say(words, on: water) == nil, "\(words)")
        }
        #expect(try say("it's watered", on: water) == "I can’t mark Water as watered")
    }

    @Test func aTaskOrRoutineIsDoneByItsOwnVerb() throws {
        for words in ["it's done", "It’s watered", "I watered it", "it's finished", "that's done"] {
            let task = try base.make(.task, "Water the fern")
            #expect(try say(words, on: task) == "did", "\(words)")
            #expect(isDone(task), "\(words)")
            #expect(try say(words, on: task) == "That one is done already")
        }
        let odd = try base.make(.task, "Repot the orchid")
        #expect(try say("it's canceled", on: odd) == nil && say("it's gone", on: odd) != "did" && !isDone(odd))
        #expect(try say("it's repotted", on: odd) == "did")
        let routine = try base.make(.routine, "Water the plants")
        #expect(try say("it's watered", on: routine) == "did")
        #expect(try say("it's watered", on: routine) == "That one is done for today already")
    }

    @Test func foodIsGoneAndANoteCannotBeDone() throws {
        try base.kitchen.buy(["Spinach"], days: 1)
        let spinach = try base.kitchen.ingredient("spinach")
        #expect(try say("it's gone", on: spinach) == "did")
        #expect(PantryFacts(store: base.store, classes: base.kitchen.classes).fact(of: spinach)?.level == .out)
        let note = try base.make(.note, "Lamp repair", ["body": .text("Lamp repair")])
        #expect(try say("it's done", on: note) == "I can’t mark Lamp repair as done")
        // A private thing's name is never said back.
        let secret = try base.make(.note, "", ["body": .text("My password is swordfish")])
        #expect(try say("it's done", on: secret) == "I can’t mark this one as done")
    }

    @Test func withNothingOpenSheAsksAndKeepsNothing() async {
        let capture = TessCaptureEngine(engine: base.engine)
        let context = TessContext(now: base.now, calendar: base.kitchen.calendar)
        for (words, line) in [
            ("It's paid", "Which one is paid? Say it with its name"),
            ("it's paid today", "Which one is paid? Say it with its name"),
            ("It’s done", "Which one is done? Say it with its name"),
            ("I watered it", "Which one is watered? Say it with its name"),
            ("I ate it", "Which one is eaten? Say it with its name"),
            ("It’s", "I only heard “it's”. Say it again"),
        ] {
            let said = await capture.capture(words, context: context)
            #expect(said.line == line && said.records.isEmpty && !said.keptToSort, "\(words): \(said.line)")
            let after = capture.unanswered(words, line: "No signal", context: context)
            #expect(after.line == line && after.records.isEmpty, "\(words)")
        }
        // A whole thought is still kept.
        for words in ["it's raining and I miss the sea", "it's complicated", "that was a good film"] {
            #expect(await capture.capture(words, context: context).records.count == 1, "\(words)")
        }
        #expect(SaidDone.whichOne("done") == nil && SaidDone.whichOne("call mom") == nil)
    }
}
