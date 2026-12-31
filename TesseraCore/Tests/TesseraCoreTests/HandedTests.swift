import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// A thing he carries to Tess (sheet 428): every question has a true answer, and what he can say does what it says.
@MainActor
struct HandedTests {
    /// The kitchen's own helpers: shops, dishes and cooks on Wednesday, Oct 28, 2026, 6 PM UTC.
    let kitchen: EatFirstTests

    init() throws {
        kitchen = try EatFirstTests()
    }

    var engine: ActionEngine {
        kitchen.engine
    }

    var store: ObjectStore {
        kitchen.store
    }

    var now: Date {
        kitchen.now
    }

    var things: HandedThings {
        HandedThings(engine: engine, now: now, calendar: kitchen.calendar)
    }

    func about(_ id: UUID) throws -> Handed {
        let handed = try #require(things.about(id))
        // True of every one: two questions at most, none empty, something to say, and no full stop.
        #expect(handed.questions.count <= 2 && (1 ... 2).contains(handed.sayings.count), "\(handed.title)")
        #expect(Set(handed.questions.map(\.ask)).count == handed.questions.count)
        for question in handed.questions {
            #expect((1 ... 2).contains(question.lines.count) && question.lines.allSatisfy { !$0.isEmpty })
            #expect((question.lines + [question.small, question.ask]).allSatisfy { !$0.hasSuffix(".") }, "\(question)")
        }
        return handed
    }

    func make(_ key: SystemCatalog.Key, _ title: String, _ values: [String: FieldValue] = [:]) throws -> ObjectRecord {
        let object = try store.create(#require(kitchen.classes[key]), title: title)
        for (field, value) in values {
            try store.set(field, to: value, on: object)
        }
        return object
    }

    func at(_ hour: Int, day: Int = 28) throws -> Date {
        try #require(kitchen.calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour)))
    }

    func say(_ phrase: String, _ handed: Handed) throws {
        let action = try #require(things.hears(phrase, about: handed), "\(phrase)")
        try run(action)
    }

    private func run(_ action: some EngineAction) throws {
        try engine.perform(action, by: .user)
    }

    // MARK: Food

    @Test func spinachSaysWhyItGoesFirstAndWhatToCook() throws {
        try kitchen.buy(["Spinach", "Eggs"], days: 3)
        _ = try kitchen.recipe("Omelet", ["3 eggs", "1 cup spinach"])
        let spinach = try kitchen.ingredient("spinach")
        let handed = try about(spinach.id)
        #expect(handed.questions == [
            .init("Why first", ["It stays at its best", "for about 3 days"], small: "Bought Sunday"),
            .init("Cook it", ["Omelet"], small: "Everything is here"),
        ], "\(handed.questions)")
        for words in ["It’s all gone", "spinach all gone", "all gone", "Hey Tess, it's all gone"] {
            #expect(things.hears(words, about: handed) is SetIngredientStock, "\(words)")
        }
        #expect(things.hears("it's not all gone", about: handed) == nil)
        #expect(things.hears("is it all gone?", about: handed) == nil)
        try say("it's all gone", handed)
        let out = try about(spinach.id)
        #expect(out.questions.first == .init("Is there any", ["No, it’s out"]))
        try say("got spinach", out)
        #expect(PantryFacts(store: store, classes: kitchen.classes).fact(of: spinach)?.level == .in)
    }

    @Test func meatSaysNoDaysAndRiceIsAGuess() throws {
        try kitchen.buy(["Chicken breast"], days: 1)
        try kitchen.buy(["Rice"], days: 40)
        let chicken = try about(kitchen.ingredient("chicken breast").id)
        #expect(chicken.questions.first?.lines == ["Fresh meat and fish", "go before the rest"])
        let rice = try about(kitchen.ingredient("rice").id)
        #expect(rice.questions == [
            .init("Is there any", ["Probably some", "Nobody has said it’s gone"], small: "Bought Sep 18"),
        ], "\(rice.questions)")
    }

    @Test func aThingNothingIsKnownAboutHasOnlyTellMe() throws {
        let salt = try make(.ingredient, "Cardamom")
        #expect(try about(salt.id).questions.isEmpty)
    }

    @Test func aDishSaysWhatItNeedsAndCanBePlanned() throws {
        try kitchen.buy(["Tortillas"], days: 2)
        let tacos = try kitchen.recipe("Black bean tacos", ["8 tortillas", "2 avocados"])
        _ = try kitchen.cook(tacos, days: 20)
        let handed = try about(tacos.id)
        #expect(handed.questions.first?.ask == "Is it all here")
        #expect(handed.questions.last == .init("Last time", ["Oct 8"], small: "Made once"), "\(handed.questions)")
        #expect(handed.sayings.map(\.words) == ["Cook black bean tacos tonight", "Cook black bean tacos tomorrow"])
        #expect(handed.sayings.allSatisfy { $0.action == nil })
        #expect(things.hears("cook black bean tacos tonight", about: handed) == nil)
    }

    @Test func groceriesSayWhichDishTheyAreFor() throws {
        let tacos = try kitchen.recipe("Tacos", ["2 avocados", "1 lime"])
        try engine.perform(AddRecipeToGroceries(recipe: tacos.id), by: .user)
        let items = Groceries(store: store, classes: kitchen.classes).aisles().flatMap(\.items)
        #expect(items.count == 2)
        let both = try #require(things.about(items: items.map(\.id)))
        #expect(both.questions.first?.ask == "Why these" && both.questions.first?.lines == ["For tacos"])
        #expect(both.title.contains(" and "))
        try say("got both", both)
        #expect(items.allSatisfy { store.value("isDone", of: $0.object) == .bool(true) })
    }

    @Test func aLeftoverCanBeFinished() throws {
        let made = try engine.perform(AddLeftover(what: "Dal", cookedOn: kitchen.ago(2)), by: .user).output
        let dal = try about(made)
        #expect(dal.questions.first == .init("Why first", ["Cooked Monday"], small: "Kept until tomorrow"),
                "\(dal.questions)")
        try say("it's finished", dal)
        #expect(things.about(made) == nil)
    }

    // MARK: Tasks

    @Test func dinnerSaysWhenHeEatsAndMovesToAnyTime() throws {
        let tacos = try kitchen.recipe("Tacos", ["8 tortillas"])
        try store.set("totalMinutes", to: .number(35), on: tacos)
        let dinner = try make(.task, "Cook tacos", ["startsAt": .date(at(19))])
        try store.setLinks("about", on: dinner, to: [tacos])
        let handed = try about(dinner.id)
        #expect(handed.questions.first == .init("When do I eat", ["About 7:35 pm"],
                                                small: "Start at 7 pm, 35 min to cook"), "\(handed.questions)")
        #expect(handed.sayings.map(\.words) == ["Make it 8 pm", "Move it to tomorrow"])
        func start() -> Date? {
            store.value("startsAt", of: dinner)?.dateValue
        }
        try say("make it 8:30 pm", handed)
        #expect(try start() == at(20).addingTimeInterval(1800))
        try say("move it to 9 p.m.", handed)
        #expect(try start() == at(21))
        try say("make it 8:30", handed)
        #expect(try start() == at(20).addingTimeInterval(1800))
        // A day keeps the time.
        try say("move tacos to Friday", handed)
        #expect(try start() == at(20, day: 30).addingTimeInterval(1800))
        for other in ["call Sam at 8 pm", "remind me about cook tacos tomorrow", "what's on Friday",
                      "tacos were good"]
        {
            #expect(things.hears(other, about: handed) == nil, "\(other)")
        }
    }

    @Test func aTaskSaysWhatComesAfterIt() throws {
        let call = try make(.task, "Call the bank", ["startsAt": .date(at(19))])
        _ = try make(.task, "Laundry", ["startsAt": .date(at(21))])
        #expect(try about(call.id).questions.first == .init("What’s after it", ["Laundry", "At 9 pm"]))
        // Nothing with a time: only what is known.
        let bare = try make(.task, "Fix the lamp")
        let handed = try about(bare.id)
        #expect(handed.questions.map(\.ask) == ["Since when"])
        #expect(handed.sayings.first?.words == "Move it to tomorrow")
    }

    // MARK: Other rooms

    @Test func aNoteARoutineAndALiftAnswerFromTheirOwnRooms() throws {
        let linked = try engine.perform(CreateNote(body: "@Row felt heavy"), by: .user).output
        let felt = try about(linked.id)
        #expect(felt.title == "Row felt heavy" && !felt.sayings.contains { $0.words.contains("@") })
        let note = try engine.perform(CreateNote(body: "Lamp repair on Oak Street"), by: .user).output
        #expect(try about(note.id).questions.map(\.ask) == ["When was it"])
        let read = try make(.routine, "Read")
        #expect(try about(read.id).questions.isEmpty)
        try say("done for today", about(read.id))
        #expect(try about(read.id).questions == [.init("Last time", ["Today"])])
        let bench = try #require(store.classDef(named: "Bench Press"))
        #expect(try about(bench.id).questions.isEmpty)
    }

    @Test func aBillSaysWhenAndCanBePaid() throws {
        let rent = try engine.perform(AddBill(name: "Rent", amount: "1200", day: 30, from: kitchen.ago(3)), by: .user)
            .output
        let handed = try about(rent.id)
        #expect(handed.questions == [.init("When is it", ["Due Friday"])], "\(handed.questions)")
        try say("rent is paid", handed)
        #expect(!MoneyPlan(store: store, classes: kitchen.classes, now: now, calendar: kitchen.calendar)
            .payments(toward: rent.id).isEmpty)
    }

    /// Said twice, or handed over again and tapped: one payment. The next month needs its own words.
    @Test func paidSaidTwicePaysOnce() throws {
        let from = kitchen.ago(3)
        let owed = try [
            engine.perform(AddBill(name: "Rent", amount: "1200", day: 30, from: from), by: .user).output,
            engine.perform(AddDebt(name: "Car loan", balance: "900", monthly: "300", day: 30, from: from), by: .user)
                .output,
        ]
        var plan: MoneyPlan {
            MoneyPlan(store: store, classes: kitchen.classes, now: now, calendar: kitchen.calendar)
        }
        for thing in owed {
            try say("It's paid", about(thing.id))
            let again = try about(thing.id)
            #expect(again.sayings.first?.words == "Pay Nov 30 early")
            for words in ["It’s paid", "paid", "\(again.title) is paid"] {
                #expect(things.hears(words, about: again) == nil, "\(words)")
                #expect(things.alreadyDone(words, about: again)
                    == "Already paid today, the next one is Nov 30. To pay that too, say pay Nov 30 early")
            }
            #expect(things.alreadyDone("is it paid?", about: again) == nil)
            #expect(plan.payments(toward: thing.id).count == 1)
            for words in ["Pay Nov 30 early", "pay it early", "pay November 30th early"] {
                #expect(things.hears(words, about: again) != nil, "\(words)")
            }
            try say("pay november 30 early", again)
            #expect(plan.payments(toward: thing.id).count == 2)
            #expect(try about(thing.id).sayings.first?.words == "Pay Dec 30 early")
        }
        // Two days later it is a new payment again, so the usual words are back.
        let later = HandedThings(engine: engine, now: now.addingTimeInterval(2 * 86400), calendar: kitchen.calendar)
        #expect(later.about(owed[0].id)?.sayings.first?.words == "It’s paid")
    }

    @Test func aPrivateThingIsNeverSaidBack() throws {
        #expect(try things.about(make(.task, "Refill lexapro").id) == nil)
        #expect(try things.about(make(.note, "", ["body": .text("My password is swordfish")]).id) == nil)
        let milk = try make(.listItem, "Milk"), pills = try make(.listItem, "Lexapro")
        #expect(things.about(items: [milk.id, pills.id]) == nil)
        #expect(things.about(UUID()) == nil)
    }
}
