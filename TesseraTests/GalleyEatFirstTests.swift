import Foundation
@testable import Tessera
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// The Galley's words for what to eat first, tonight's ideas and keeping some.
struct GalleyEatFirstTests {
    private static func food(_ name: String, _ kind: EatFirst.Row.Kind = .ingredient, days: Int = 0) -> EatFirst.Row {
        .init(id: UUID(), name: name, kind: kind, daysLeft: days, line: "Bought Sunday")
    }

    private static func idea(_ title: String, minutes: Int? = 20, reason: String = "Uses the spinach")
        -> DinnerIdeas.Row
    {
        .init(id: UUID(), title: title, minutes: minutes, uses: [], missing: [], reason: reason)
    }

    @Test func theLandingAsksTheBestIdeaAndSaysWhy() {
        let words = GalleyEatFirst(first: [Self.food("Spinach")], ideas: [Self.idea("Spinach omelette")])
        #expect(words.landingLines == ["Spinach omelette tonight?", "Uses the spinach"])
        #expect(words.tonightLine == "Use the spinach first")
        #expect(words.pantryLine("14 things") == "14 things, use the spinach first")
    }

    @Test func withNoDishItStillSaysWhatToUseAndWithNothingItSaysTheFact() {
        let mushrooms = GalleyEatFirst(first: [Self.food("Mushrooms")])
        #expect(mushrooms.landingLines == nil && mushrooms.tonightLine == "Use the mushrooms first")
        let empty = GalleyEatFirst()
        #expect(empty.landingLines == nil && empty.pantryLine("3 things") == nil)
        #expect(empty.tonightLine == "Nothing planned yet" && empty.ideaRows.isEmpty)
        #expect(GalleyEatFirst(ideas: [Self.idea("Dal")]).tonightLine == "Nothing planned, 1 you could make")
    }

    @Test func aLeftoverIsNotCalledFreshFood() {
        let words = GalleyEatFirst(first: [Self.food("Dal", .leftover), Self.food("Spinach")])
        #expect(words.useFirst == "Use the spinach first")
    }

    @Test func atMostFourIdeasAndNoTimeIsMadeUp() {
        let words = GalleyEatFirst(ideas: (1 ... 6).map { Self.idea("Dish \($0)", minutes: $0 == 1 ? nil : 25) })
        #expect(words.ideaRows.count == 4)
        #expect(words.ideaRows[0].value.isEmpty && words.ideaRows[0].unit.isEmpty)
        #expect(words.ideaRows[1].value == "25" && words.ideaRows[1].unit == "min")
    }

    @Test func foodPastItsDayIsAFactNeverAMeal() {
        func row(_ what: String, _ state: Leftovers.Row.State, _ sub: String, _ value: String)
            -> (row: Leftovers.Row, shown: String)
        {
            (.init(id: UUID(), what: what, cookedOn: nil, goesOutOn: nil, source: nil, state: state, sub: sub,
                   value: value), what)
        }
        let soup = row("Soup", .overdue, "Went out Monday", "Mon")
        #expect(GalleyEatFirst.leftoverLine([soup]) == "The soup went out Monday")
        #expect(GalleyEatFirst.leftoverLine([soup, row("Dal", .later, "Cooked Tuesday", "Fri")])
            == "Eat the dal by Fri")
        #expect(GalleyEatFirst.leftoverLine([soup, row("Rice", .today, "Goes out today", "Today")])
            == "Eat the rice today")
        #expect(GalleyEatFirst.leftoverLine([]) == "Nothing here yet")
    }

    @Test func anOpenRowSaysSomethingItsValueDoesNot() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 19)))
        func row(_ state: Leftovers.Row.State, cooked: Date?) -> Leftovers.Row {
            .init(id: UUID(), what: "Rice", cookedOn: cooked, goesOutOn: nil, source: nil, state: state,
                  sub: "Goes out today", value: "Today")
        }
        func sub(_ state: Leftovers.Row.State, _ cooked: Date?) -> String {
            GalleyEatFirst.leftoverSub(row(state, cooked: cooked), calendar: calendar)
        }
        #expect(sub(.today, monday) == "Cooked Monday")
        #expect(sub(.today, nil) == "Its last good day")
        #expect(sub(.overdue, monday) == "Past its day, cooked Monday")
        #expect(sub(.noDate, nil).isEmpty)
        let past = row(.overdue, cooked: nil), later = row(.later, cooked: nil), today = row(.today, cooked: nil)
        #expect(GalleyEatFirst.leftoverOpens([past, today, later]) == today.id)
        #expect(GalleyEatFirst.leftoverOpens([past, later]) == later.id)
        #expect(GalleyEatFirst.leftoverOpens([past]) == nil)
    }

    @Test func aQuickDishSaysWhatItUsesElseItsSteps() {
        func dish(_ uses: [String]) -> DinnerIdeas.Row {
            .init(id: UUID(), title: "Omelette", minutes: 10, uses: uses, missing: [], reason: "")
        }
        #expect(GalleyEatFirst.quickSmall(dish(["Spinach", "Eggs"]), steps: 4) == "Uses the spinach")
        #expect(GalleyEatFirst.quickSmall(dish([]), steps: 4) == "4 steps")
        #expect(GalleyEatFirst.quickSmall(dish([]), steps: 0).isEmpty)
    }

    @Test func tessAnswersOnlyWhatTheKitchenKnows() {
        let spinach = Self.food("Spinach"), chicken = Self.food("Chicken thighs"), jam = Self.food("Jam")
        let omelette = DinnerIdeas.Row(id: UUID(), title: "Omelette", minutes: 10, uses: ["Spinach"],
                                       missing: ["Eggs"], reason: "")
        let words = GalleyEatFirst(first: [spinach, chicken], ideas: [omelette])
        let about = words.asks(food: spinach)
        #expect(about.map(\.word) == ["Why first", "Cook it", "Tell me"])
        #expect(about[0].lines == ["It keeps about 3 days"] && about[0].more == "Bought Sunday")
        #expect(about[1].lines == ["Omelette, 10 min"] && about[1].more == "Needs eggs")
        #expect(about[2].lines == ["“Cook omelette tomorrow”", "“Buy spinach”"])
        // Days are never said for meat, and nothing is said about how long an unknown food keeps.
        #expect(!words.asks(food: chicken)[0].lines[0].contains("day"))
        #expect(words.asks(food: jam).map(\.word) == ["Tell me"])
        #expect(words.asks(food: jam)[0].lines == ["“Buy jam”"])
    }

    @Test func aboutDinnerSheSaysWhenToStartAndNothingOfAPrivateOne() {
        let words = GalleyEatFirst(dinnerNeeds: "Needs avocado and lime")
        let about = words.asks(dinner: "Tacos", start: "6:05 pm", minutes: 25, isPrivate: false)
        #expect(about.map(\.word) == ["How long", "To get", "Tell me"] && about.count <= GalleyEatFirst.mostAsks)
        #expect(about[0].lines == ["25 minutes"] && about[0].more == "Start at 6:05 pm")
        #expect(words.asks(dinner: "Private recipe", start: "6 pm", minutes: 25, isPrivate: true).isEmpty)
        #expect(about[1].lines == ["Avocado and lime"])
        #expect(about[2].lines == ["“Buy avocado and lime”", "“Cook tacos tomorrow”"])
        #expect(GalleyEatFirst().asks(dinner: "Tacos", start: "6 pm", minutes: nil, isPrivate: false).count == 1)
        let long = GalleyEatFirst(dinnerNeeds: "Needs avocado, lime and 2 more")
        #expect(long.asks(dinner: "Tacos", start: "6 pm", minutes: nil, isPrivate: false).last?.lines
            == ["“Cook tacos tomorrow”"])
        let ready = GalleyEatFirst(dinnerNeeds: "Everything is here")
        #expect(ready.asks(dinner: "Tacos", start: "6 pm", minutes: 25, isPrivate: false).map(\.word)
            == ["How long", "Tell me"])
    }

    /// "Tell me" only offers words that do what they say.
    @MainActor
    @Test func everythingSheOffersToHearIsUnderstood() throws {
        let store = ObjectStore.open(inMemory: true)
        let classes = try store.prepareCatalog()
        let grammar = TessGrammar(store: store, classes: classes)
        let words = GalleyEatFirst(ideas: [.init(id: UUID(), title: "Spinach omelette", minutes: 10,
                                                 uses: ["Spinach"], missing: [], reason: "")],
                                   dinnerNeeds: "Needs avocado and lime")
        let asks = words.asks(food: Self.food("Spinach")) + words.asks(food: Self.food("Dal", .leftover))
            + words.asks(dinner: "Black bean tacos", start: "6:05 pm", minutes: 25, isPrivate: false)
        for said in asks.filter({ $0.word == "Tell me" }).flatMap(\.lines) {
            let phrase = said.trimmingCharacters(in: CharacterSet(charactersIn: "“”"))
            switch grammar.parse(phrase, context: TessContext(now: .now, calendar: .current)) {
            case .groceries?: #expect(phrase.hasPrefix("Buy "))
            case let .task(_, startsAt)?: #expect(phrase.hasPrefix("Cook ") && startsAt != nil)
            default: Issue.record("\(phrase) isn't understood")
            }
        }
    }

    @Test func cookSaysHowLongAndNamesTheDishOnlyWithoutATime() {
        #expect(GalleyEatFirst.cookObject(title: "Tacos", minutes: 25) == "25 minutes")
        #expect(GalleyEatFirst.cookObject(title: "Tacos", minutes: 90) == "1 hr 30 min")
        #expect(GalleyEatFirst.cookObject(title: "Tacos", minutes: nil) == "Tacos")
    }

    @Test func theQuickDishTakesTenMinutesAndNeedsNoShop() {
        func idea(_ title: String, _ minutes: Int?, missing: [String] = []) -> DinnerIdeas.Row {
            .init(id: UUID(), title: title, minutes: minutes, uses: [], missing: missing, reason: "")
        }
        let ideas = [idea("Stew", 90), idea("Toast", 5, missing: ["bread"]), idea("Soup", nil), idea("Omelette", 10)]
        #expect(GalleyEatFirst(ideas: ideas).quickDish?.title == "Omelette")
        #expect(GalleyEatFirst(ideas: [ideas[0]]).quickDish == nil)
    }

    @Test func aShortNameStaysTrue() {
        let names = ["Black bean tacos": "Bean tacos", "Boneless chicken thighs": "Chicken thighs",
                     "Tacos with lime and cilantro": "Tacos", "Red lentil soup with rice": "Lentil soup",
                     "Eggs in tomato sauce": "Eggs"]
        for (name, short) in names {
            #expect(GalleyEatFirst.shortName(name) == short)
        }
        for name in ["Tacos", "Oat milk", "Mac and cheese", "Pasta al limone", "Leg of lamb"] {
            #expect(GalleyEatFirst.shortName(name) == nil)
        }
    }

    @Test func theSmallestLineAddsSomething() {
        let omelette = DinnerIdeas.Row(id: UUID(), title: "Spinach omelette", minutes: 10, uses: ["Spinach"],
                                       missing: [], reason: "")
        #expect(GalleyEatFirst(ideas: [omelette]).goesIn("Spinach") == "Goes in spinach omelette")
        #expect(GalleyEatFirst(ideas: [omelette]).goesIn("Mushrooms") == "Tap for Recipes")
        let long = DinnerIdeas.Row(id: UUID(), title: "Creamy mushroom pasta with garlic", minutes: 25,
                                   uses: ["Mushrooms"], missing: [], reason: "")
        #expect(GalleyEatFirst(ideas: [long]).goesIn("Mushrooms") == "Goes in mushroom pasta")
        #expect(GalleyEatFirst.lastBought(9) == "Last bought 9 days ago")
    }

    @Test func groceriesNamesWhatIsDueAgain() {
        func words(_ name: String) -> GalleyEatFirst {
            .init(usual: [.init(id: UUID(), name: name, every: 9, daysSince: 9, line: "")])
        }
        #expect(words("Milk").groceriesLine(toGet: 0) == "Nothing to get, milk is about due")
        #expect(words("Eggs").groceriesLine(toGet: 9) == "9 to get, eggs are about due")
        #expect(GalleyEatFirst().groceriesLine(toGet: 0) == "Nothing to get")
        #expect(GalleyEatFirst().groceriesLine(toGet: 2) == "2 to get on the way")
    }

    @Test func meatToCheckIsOneRow() {
        let words = GalleyEatFirst(toCheck: [Self.food("Chicken", days: -2), Self.food("Salmon", days: -3)])
        #expect(words.checkRow?.title == "Chicken" && GalleyEatFirst().checkRow == nil)
        #expect(words.useFirst == nil && words.landingLines == nil)
    }

    @Test func keepNamesTheLastGoodDay() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try #require(TimeZone(identifier: "UTC"))
        // Wednesday, Oct 28, 2026, 18:00 UTC.
        let cooked = Date(timeIntervalSince1970: 1_793_210_400)
        #expect(GalleyEatFirst.keepUntil(cookedOn: cooked, calendar: utc) == "until Saturday")
    }
}

/// A dinner he only said ("cook tacos thursday") is a dinner too.
@MainActor
struct SaidDinnerTests {
    @Test func onlyATaskThatCooksIsADish() {
        #expect(KitchenFront.dish(ofTask: "Cook tacos") == "Tacos")
        #expect(KitchenFront.dish(ofTask: "cook ") == nil)
        #expect(KitchenFront.dish(ofTask: "Cookbook back to the library") == nil)
        #expect(KitchenFront.dish(ofTask: "Call the bank") == nil)
    }
}
