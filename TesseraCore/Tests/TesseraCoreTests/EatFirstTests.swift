import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// What to eat first, dinner ideas from it, and what the pantry knows.
@MainActor
struct EatFirstTests {
    let store = ObjectStore.open(inMemory: true)
    let classes: [SystemCatalog.Key: ClassDef]
    let engine: ActionEngine
    let calendar: Calendar

    /// Wednesday, Oct 28, 2026, 18:00 UTC.
    static let clock = Date(timeIntervalSince1970: 1_793_210_400)
    let now = Self.clock

    init() throws {
        classes = try store.prepareCatalog()
        engine = ActionEngine(store: store, classes: classes)
        engine.now = { Self.clock }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try #require(TimeZone(identifier: "UTC"))
        calendar = utc
        engine.zone = { utc.timeZone }
    }

    func ago(_ days: Int) -> Date {
        calendar.date(byAdding: .day, value: -days, to: now)!
    }

    /// Puts things on Groceries, checks them and finishes the shop, `days` ago.
    func buy(_ names: [String], days: Int) throws {
        try engine.perform(AddGroceries(lines: names), by: .user)
        for item in Groceries(store: store, classes: classes).aisles().flatMap(\.items)
            where names.contains(where: { IngredientLine.key(for: $0) == IngredientLine.key(for: item.text) })
        {
            try engine.perform(CheckListItem(item: item.id, time: ago(days)), by: .user)
        }
        try engine.perform(FinishShop(time: ago(days)), by: .user)
    }

    func recipe(_ title: String, _ lines: [String]) throws -> ObjectRecord {
        let text = "\(title)\nIngredients\n\(lines.joined(separator: "\n"))\nMethod\n1. Cook it."
        return try engine.perform(CreateRecipe(text: text), by: .user).output
    }

    func cook(_ recipe: ObjectRecord, days: Int) throws -> ObjectRecord {
        let cook = try engine.perform(StartCooking(recipe: recipe.id, time: ago(days)), by: .user).output
        try engine.perform(FinishCooking(cook: cook.id, time: ago(days)), by: .user)
        return cook
    }

    func ingredient(_ name: String) throws -> ObjectRecord {
        try #require(IngredientBook(store: store, classes: classes).find(name))
    }

    var rows: [EatFirst.Row] {
        rows(at: now)
    }

    func rows(at time: Date) -> [EatFirst.Row] {
        EatFirst.rows(store: store, classes: classes, now: time, calendar: calendar)
    }

    var ideas: [DinnerIdeas.Row] {
        DinnerIdeas.rows(store: store, classes: classes, now: now, calendar: calendar)
    }

    // MARK: How long things keep

    @Test func onlyFreshFoodHasDays() {
        #expect(FoodKeeping.rule(for: "Baby spinach")?.days == 3)
        #expect(FoodKeeping.rule(for: "Boneless chicken thighs")?.kind == .meat)
        #expect(FoodKeeping.rule(for: "Ground beef")?.days == 2 && FoodKeeping.rule(for: "Beef")?.days == 4)
        for name in ["Frozen spinach", "Dried basil", "Chicken broth", "Ground sage", "Smoked salmon", "Rice", "Milk",
                     "Black pepper", "Canned salmon", "Curry powder", ""]
        {
            #expect(FoodKeeping.rule(for: name) == nil, "\(name)")
        }
    }

    // MARK: Eat first

    @Test func theSoonestComesFirstAndEachLineIsAFact() throws {
        try buy(["Spinach", "Rice", "Milk"], days: 3)
        try buy(["Broccoli"], days: 4)
        try buy(["Lettuce"], days: 1)
        try engine.perform(AddLeftover(what: "Dal", cookedOn: ago(2), goesOutOn: now), by: .user)
        #expect(rows.map(\.name) == ["Dal", "Spinach", "Broccoli"],
                "lettuce has days yet; rice and milk are not judged")
        #expect(rows.map(\.daysLeft) == [0, 0, 1])
        #expect(rows.map(\.line) == ["Goes out today", "Bought Sunday", "Bought Saturday"])
    }

    @Test func meatPastItsDaysIsNeverSuggestedAndProduceIsForgottenInTime() throws {
        try buy(["Salmon", "Spinach"], days: 2)
        #expect(rows.map(\.name) == ["Salmon", "Spinach"])
        let later = try #require(calendar.date(byAdding: .day, value: 1, to: now))
        #expect(rows(at: later).map(\.name) == ["Spinach"])
        let past = try #require(calendar.date(byAdding: .day, value: 4, to: now))
        #expect(rows(at: past).map(\.daysLeft) == [-3])
        let gone = try #require(calendar.date(byAdding: .day, value: 5, to: now))
        #expect(rows(at: gone).isEmpty)
    }

    // MARK: The last cook

    @Test func theLastCookIsOneLineAndThenForgotten() throws {
        func line(in days: Int = 0) -> String? {
            LastCook.line(store: store, classes: classes, now: now.addingTimeInterval(Double(days) * 86400),
                          calendar: calendar)
        }
        #expect(line() == nil)
        _ = try cook(recipe("Dal", ["200 g lentils"]), days: 5)
        _ = try cook(recipe("Tacos", ["2 tortillas"]), days: 2)
        #expect(line() == "Last cooked tacos on Monday")
        #expect(line(in: -1) == "Cooked tacos yesterday" && line(in: 6) == "Last cooked tacos 8 days ago")
        #expect(line(in: 13) == nil)
    }

    // MARK: Planning a dish

    @Test func aDishGoesToTheFirstFreeEvening() throws {
        func slot(_ hour: Int, _ minute: Int = 0, _ tonight: Bool = false, _ tomorrow: Bool = false)
            -> DinnerPlan.Slot?
        {
            let at = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now)!
            return DinnerPlan.slot(now: at, tonightTaken: tonight, tomorrowTaken: tomorrow, calendar: calendar)
        }
        let dinner = try #require(calendar.date(bySettingHour: 18, minute: 30, second: 0, of: now))
        let next = try #require(calendar.date(byAdding: .day, value: 1, to: dinner))
        #expect(slot(10) == .init(isTonight: true, start: dinner))
        // Past half six it is the next quarter of an hour, never a time gone by.
        #expect(slot(19, 5) == .init(isTonight: true, start: dinner.addingTimeInterval(45 * 60)))
        #expect(slot(22) == .init(isTonight: false, start: next))
        #expect(slot(10, 0, true) == .init(isTonight: false, start: next))
        #expect(slot(10, 0, true, true) == nil)
        // Half past midnight is still last night, so "tomorrow" is the day he wakes up to.
        #expect(slot(0, 30) == .init(isTonight: false, start: dinner))
    }

    // MARK: What he buys again and again

    func usual(in days: Int = 0) -> [UsualBuys.Row] {
        UsualBuys.rows(store: store, classes: classes, now: now.addingTimeInterval(Double(days) * 86400),
                       calendar: calendar)
    }

    @Test func aRegularBuyIsDueOnceItsGapHasPassedAndThenForgotten() throws {
        try buy(["oat milk", "rice"], days: 27)
        try buy(["oat milk"], days: 18)
        #expect(usual().isEmpty)
        try buy(["oat milk", "rice"], days: 9)
        let milk = try ingredient("oat milk").id
        #expect(usual().map(\.id) == [milk])
        #expect(usual().first?.every == 9 && usual().first?.line == "You buy it about every 9 days")
        // A day early it is not due; long after, he has stopped buying it.
        #expect(usual(in: -1).isEmpty && usual(in: 9).count == 1 && usual(in: 10).isEmpty)
    }

    @Test func whatIsOnTheListOrInThePantryIsNotDue() throws {
        for days in [27, 18, 9] {
            try buy(["eggs", "oat milk", "password"], days: days)
        }
        let eggs = try ingredient("eggs").id, milk = try ingredient("oat milk").id
        #expect(Set(usual().map(\.id)) == [eggs, milk])
        try engine.perform(AddGroceries(lines: ["eggs"]), by: .user)
        #expect(usual().map(\.id) == [milk])
        try engine.perform(SetIngredientStock(item: milk, level: .in), by: .user)
        #expect(usual().isEmpty)
    }

    @Test func meatPastItsDaysIsOneLineToCheckThenGone() throws {
        try buy(["Salmon", "Spinach"], days: 3)
        let check = EatFirst.toCheck(store: store, classes: classes, now: now, calendar: calendar)
        #expect(check.map(\.name) == ["Salmon"] && check.first?.line == "From Sunday, check it first")
        func later(_ days: Int) -> [EatFirst.Row] {
            EatFirst.toCheck(store: store, classes: classes, now: now.addingTimeInterval(Double(days) * 86400),
                             calendar: calendar)
        }
        #expect(later(7).first?.line == "From Oct 25, check it first")
        #expect(later(13).count == 1 && later(14).isEmpty)
        try engine.perform(SetIngredientStock(item: ingredient("salmon").id, level: .out), by: .user)
        #expect(EatFirst.toCheck(store: store, classes: classes, now: now, calendar: calendar).isEmpty)
    }

    @Test func aLeftoverPastItsDayIsNotSomethingToEat() throws {
        try engine.perform(AddLeftover(what: "Soup", cookedOn: ago(5), goesOutOn: ago(1)), by: .user)
        #expect(rows.isEmpty)
        #expect(Leftovers.tonight(store: store, now: now, calendar: calendar) == nil)
        #expect(Leftovers.line(store: store, now: now, calendar: calendar) == "The soup went out Tuesday")
    }

    @Test func aLeftoverWithNoDayTakesTheUsualOneForItsOrderOnly() throws {
        try engine.perform(AddLeftover(what: "Dal", cookedOn: ago(1)), by: .user)
        let row = try #require(rows.first)
        #expect(row.daysLeft == 2 && row.line == "Cooked Tuesday")
        #expect(Leftovers.rows(store: store, now: now, calendar: calendar).first?.goesOutOn == nil,
                "nothing was written")
    }

    @Test func whatACookUsedOrHeFrozeOrSaidIsOutIsLeftOut() throws {
        let curry = try recipe("Curry", ["300 g spinach", "2 chicken breasts"])
        try buy(["Spinach", "Chicken breasts", "Mushrooms", "Strawberries", "Pork"], days: 3)
        _ = try cook(curry, days: 1)
        PantryPlaces(store: store, classes: classes).ensureDefaults()
        try engine.perform(SetItemPlace(item: ingredient("pork").id, place: PantryPlaces.defaultID("freezer")),
                           by: .user)
        try engine.perform(SetIngredientStock(item: ingredient("strawberries").id, level: .out), by: .user)
        #expect(rows.map(\.name) == ["Mushrooms"])
    }

    @Test func handSetInAfterItRanOutStartsAgain() throws {
        try buy(["Spinach"], days: 3)
        let spinach = try ingredient("spinach")
        try engine.perform(SetIngredientStock(item: spinach.id, level: .in), by: .user)
        #expect(rows.first?.line == "Bought Sunday", "in, on something he had, says nothing new")
        try engine.perform(SetIngredientStock(item: spinach.id, level: .out), by: .user)
        #expect(rows.isEmpty)
    }

    @Test func undoOfTheShopTakesItBack() throws {
        try engine.perform(AddGroceries(lines: ["Spinach"]), by: .user)
        let item = try #require(Groceries(store: store, classes: classes).aisles().flatMap(\.items).first)
        try engine.perform(CheckListItem(item: item.id, time: ago(3)), by: .user)
        let done = try engine.perform(FinishShop(time: ago(3)), by: .user)
        #expect(rows.count == 1)
        engine.undo(done.record)
        #expect(rows.isEmpty)
    }

    // MARK: Dinner ideas

    @Test func aDishThatUsesWhatGoesFirstLeadsAndSaysWhy() throws {
        _ = try recipe("Pasta", ["200 g pasta", "1 jar pesto"])
        _ = try recipe("Spinach omelette", ["3 eggs", "100 g spinach"])
        _ = try recipe("Saag", ["400 g spinach", "1 onion", "200 g paneer"])
        _ = try recipe("Tacos", ["200 g beef mince", "4 tortillas"])
        try buy(["Pasta", "Pesto", "Eggs", "Spinach", "Onions"], days: 3)
        #expect(ideas.map(\.title) == ["Spinach omelette", "Pasta", "Saag"], "tacos need a shop and use nothing")
        #expect(ideas.map(\.reason) == ["Uses the spinach", "Everything is here", "Uses the spinach, needs paneer"])
    }

    @Test func thePlannedDinnerSaysWhatItStillNeeds() throws {
        let tacos = try recipe("Tacos", ["200 g beef mince", "4 tortillas", "1 lime", "Salt"])
        try buy(["Beef mince", "Tortillas"], days: 1)
        #expect(DinnerIdeas.needs(tacos.id, store: store, classes: classes) == "Needs lime")
        try buy(["Lime"], days: 0)
        #expect(DinnerIdeas.needs(tacos.id, store: store, classes: classes) == "Everything is here")
        let hidden = try recipe("Password soup", ["1 lime"])
        #expect(DinnerIdeas.needs(hidden.id, store: store, classes: classes) == nil)
        #expect(!ideas.contains { $0.title.contains("Password") })
    }

    @Test func amongEqualsTheOneNotMadeForLongestLeads() throws {
        let first = try recipe("A pasta", ["200 g pasta"])
        _ = try recipe("B pasta", ["200 g pasta"])
        _ = try cook(first, days: 4)
        try buy(["Pasta"], days: 1)
        #expect(ideas.map(\.title) == ["B pasta", "A pasta"])
    }

    // MARK: What he can make now

    @Test func aDishWhoseIngredientIsOutIsNotCovered() throws {
        let omelette = try recipe("Omelette", ["3 eggs", "20 g butter"])
        PantryPlaces(store: store, classes: classes).ensureDefaults()
        for name in ["eggs", "butter"] {
            try engine.perform(SetItemPlace(item: ingredient(name).id, place: PantryPlaces.defaultID("fridge")),
                               by: .user)
        }
        let landing = KitchenLanding(store: store, classes: classes)
        #expect(landing.coveredRecipes().map(\.id) == [omelette.id])
        try engine.perform(SetIngredientStock(item: ingredient("eggs").id, level: .low), by: .user)
        #expect(landing.dinnersCovered() == 1, "low is still some")
        try engine.perform(SetIngredientStock(item: ingredient("eggs").id, level: .out), by: .user)
        #expect(landing.dinnersCovered() == 0 && ideas.isEmpty)
    }

    // MARK: Keeping some

    @Test func whatHeKeptFromACookIsFoundByThatCook() throws {
        let dal = try recipe("Dal", ["250 g red lentils"])
        let cook = try cook(dal, days: 0)
        #expect(Leftovers.kept(from: cook.id, store: store, now: now, calendar: calendar) == nil)
        let last = Leftovers.usualDay(cookedOn: now, calendar: calendar)
        let kept = try engine.perform(AddLeftover(what: "Dal", cookedOn: now, goesOutOn: last, cook: cook.id),
                                      by: .user)
        let row = try #require(Leftovers.kept(from: cook.id, store: store, now: now, calendar: calendar))
        #expect(row.value == "Sat")
        #expect(Leftovers.line(store: store, now: now, calendar: calendar) == "Eat the dal by Saturday")
        engine.undo(kept.record)
        #expect(Leftovers.kept(from: cook.id, store: store, now: now, calendar: calendar) == nil)
    }
}

/// The words the Galley suggests on the first day have to work when he says them.
@MainActor
struct FirstDayWordsTests {
    @Test func bothSuggestedLinesAreUnderstoodWithNothingSaved() throws {
        let store = ObjectStore.open(inMemory: true)
        let grammar = try TessGrammar(store: store, classes: store.prepareCatalog())
        let context = TessContext(now: TesseraDayTests.at(10, 13, 18, 10), calendar: TesseraDayTests.calendar)
        guard case let .groceries(lines)? = grammar.parse("Buy spinach and eggs", context: context) else {
            Issue.record("not groceries")
            return
        }
        #expect(lines == ["spinach", "eggs"])
        guard case let .task(title, startsAt)? = grammar.parse("cook tacos Thursday", context: context) else {
            Issue.record("not a task")
            return
        }
        #expect(title == "Cook tacos" && startsAt != nil)
    }
}
