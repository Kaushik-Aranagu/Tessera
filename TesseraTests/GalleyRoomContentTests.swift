import SwiftUI
@testable import Tessera
@testable import TesseraCore
import Testing

/// The Galley on the standing shell (283 v5): the pass keeps its id when a door opens, the door page fills the Door
/// title and Page and leaves the landing's own places, and a walled dish never reaches a page as words.
@MainActor
struct GalleyRoomContentTests {
    @Test func thePassStaysOnTheRailWhenADoorOpens() {
        let content = GalleyRoomContent(facts: Self.facts)
        let landing = content.screen(for: .landing("galley"), state: RoomState())
        let door = content.screen(for: .door("galley", "tonight"), state: RoomState())
        let plan = PlaceMove.plan(from: landing, to: door)
        #expect(plan[.keystone] == .untouched)
        #expect(plan[.title] == .untouched)
        #expect(plan[.caption] == .move, "each door has its own hint")
        #expect(plan[.actionWord] == .move, "the foot turns to Add and Ask")
        #expect(plan[.navWord] == .move)
        #expect(plan[.doorTitle] == .enter)
        #expect(plan[.page] == .enter)
        for place in [Place.switcher, .needs, .widget, .glyph, .dial, .doorSummary] {
            #expect(plan[place] == .leave, "\(place) leaves into the merge")
        }
    }

    @Test func theLandingFillsItsPlacesAndLeavesTheDoorsOnes() {
        let screen = GalleyRoomContent(facts: Self.facts).screen(for: .landing("galley"), state: RoomState())
        #expect(screen.layout == .landing)
        for place in [Place.title, .navWord, .switcher, .needs, .keystone, .caption, .widget, .glyph, .dial,
                      .doorSummary, .actionWord]
        {
            #expect(screen[place] != nil, "\(place) is filled")
        }
        for place in [Place.doorTitle, .page, .tess] {
            #expect(screen[place] == nil, "\(place) is empty")
        }
        guard case let .scene(key, _)? = screen[.keystone]?.payload else {
            Issue.record("the keystone is the pass scene")
            return
        }
        #expect(key == GalleyRoomContent.sceneKey)
    }

    @Test func theDoorPageFillsTitleAndPage() {
        let screen = GalleyRoomContent(facts: Self.facts).screen(for: .door("galley", "tonight"), state: RoomState())
        #expect(screen.layout == .door)
        #expect(screen[.doorTitle] != nil)
        #expect(screen[.page] != nil)
        for place in [Place.switcher, .needs, .widget, .glyph, .dial, .doorSummary, .tess] {
            #expect(screen[place] == nil, "\(place) is empty on a door page")
        }
        guard case let .pageTitle(title)? = screen[.doorTitle]?.payload else {
            Issue.record("door title")
            return
        }
        #expect(title.name == "Tonight")
        #expect(title.line == "Tacos, 25 min")
    }

    @Test func aWalledDishReadsPrivateRecipeOnThePage() {
        let screen = GalleyRoomContent(facts: Self.facts).screen(for: .door("galley", "tonight"), state: RoomState())
        guard case let .ranked(page)? = screen[.page]?.payload else {
            Issue.record("the Tonight door has a page")
            return
        }
        #expect(page.rows.contains { $0.isPrivate && $0.title == "Private recipe" })
        #expect(!page.rows.contains { $0.title.contains("Secret") })
    }

    @Test func aRecipeRowOpensItsStepsAndTheFootCooksOrSwaps() {
        let content = GalleyRoomContent(facts: Self.facts)
        let screen = content.screen(for: .item("galley", "tonight", "recipe:a"), state: RoomState())
        guard case let .item(data)? = screen[.page]?.payload, case let .steps(steps) = data.body,
              case let .action(foot, _)? = screen[.actionWord]?.payload
        else {
            Issue.record("a recipe page has steps and a foot")
            return
        }
        #expect(steps.steps == ["Warm the tortillas."])
        #expect(foot.map { "\($0.verb) \($0.object)" }
            == ["Cook start the 25 min", "Swap for dal", "Open the whole recipe"])
    }

    @Test func aDishThatIsNotPlannedOffersTheFreeEvening() {
        for (isTonight, words) in [(true, "Plan it for tonight"), (false, "Plan it for tomorrow")] {
            var facts = Self.facts
            facts.pages.items["recipe:a"]?.plan = .init(isTonight: isTonight, start: .now)
            let screen = GalleyRoomContent(facts: facts)
                .screen(for: .item("galley", "tonight", "recipe:a"), state: RoomState())
            guard case let .action(foot, _)? = screen[.actionWord]?.payload else {
                Issue.record("action")
                return
            }
            #expect(foot.map { "\($0.verb) \($0.object)" }
                == ["Cook start the 25 min", words, "Swap for dal", "Open the whole recipe"])
        }
    }

    @Test func theRailHintGivesWayToTheLastCook() {
        var facts = Self.facts
        facts.caption = RailFacts.hint
        facts.captionFact = "Last cooked dal on Monday"
        let screen = GalleyRoomContent(facts: facts).screen(for: .landing("galley"), state: RoomState())
        guard case let .hint(hint)? = screen[.caption]?.payload else {
            Issue.record("hint")
            return
        }
        #expect(hint.line(learned: [.railSlide]) == RailFacts.hint)
        #expect(hint.line(learned: [.railSlide, .railPull]) == "Last cooked dal on Monday")
    }

    @Test func comingBackIsAQuickDishElseASmallSink() {
        let dish = DinnerIdeas.Row(id: UUID(), title: "Omelette", minutes: 10, uses: [], missing: [], reason: "")
        let cook = GalleyRoomContent.Facts.back(dish: dish, dishes: 3)
        #expect(cook?.big == "Omelette" && cook?.middle == "10 minutes, all here" && cook?.step.id == "cookQuick")
        #expect(cook?.id == GalleyPages.recipeID(dish.id))
        #expect(GalleyRoomContent.Facts.back(dish: dish, steps: 4, dishes: 0)?.small == "4 steps")
        #expect(GalleyRoomContent.Facts.back(dish: nil, dishes: 6)?.small == "About 10 minutes")
        #expect(GalleyRoomContent.Facts.back(dish: nil, dishes: 3)?.step.id == "wash")
        #expect(GalleyRoomContent.Facts.back(dish: nil, dishes: 0) == nil)
        #expect(GalleyRoomContent.Facts.back(dish: nil, dishes: 20) == nil)
    }

    @Test func aDoorOpensOnTheRowThatMatters() {
        var facts = Self.facts
        facts.pages.doors["pantry"] = .init(line: "9 things, use the spinach first", rows: [
            LevelRow(id: "place:a", title: "Shelf", value: "6"), LevelRow(id: "place:b", title: "Fridge", value: "3"),
        ], opensOn: "place:b")
        let screen = GalleyRoomContent(facts: facts).screen(for: .door("galley", "pantry"), state: RoomState())
        guard case let .ranked(data)? = screen[.page]?.payload else {
            Issue.record("rows")
            return
        }
        #expect(data.openIndex(in: data.rows, chosen: nil) == 1)
    }

    @Test func aThingDueAgainIsAdded() {
        var facts = Self.facts
        let row = LevelRow(id: "usual:\(UUID().uuidString)", title: "Oat milk", sub: "You buy it about every 9 days")
        facts.pages.doors["groceries"] = .init(line: "Nothing to get, oat milk is about due", rows: [row])
        let screen = GalleyRoomContent(facts: facts)
            .screen(for: .item("galley", "groceries", row.id), state: RoomState())
        guard case let .action(foot, _)? = screen[.actionWord]?.payload else {
            Issue.record("action")
            return
        }
        #expect(foot.map(\.id) == ["addUsual", "ask"])
    }

    @Test func aPrivateRowOnlyAsks() {
        let content = GalleyRoomContent(facts: Self.facts)
        let screen = content.screen(for: .item("galley", "tonight", "recipe:b"), state: RoomState())
        guard case let .action(foot, _)? = screen[.actionWord]?.payload else {
            Issue.record("action")
            return
        }
        #expect(foot.map(\.verb) == ["Ask"])
    }

    @Test func theSwitcherChangesOnlyTheNeeds() {
        let content = GalleyRoomContent(facts: Self.facts)
        var tomorrow = RoomState()
        tomorrow.switcherIndex = 1
        let plan = PlaceMove.plan(from: content.screen(for: .landing("galley"), state: RoomState()),
                                  to: content.screen(for: .landing("galley"), state: tomorrow))
        #expect(plan[.needs] == .move)
        #expect(plan[.keystone] == .untouched)
        #expect(plan[.dial] == .untouched)
    }

    @Test func cookIsAVerbOverTonightsDish() {
        let screen = GalleyRoomContent(facts: Self.facts).screen(for: .landing("galley"), state: RoomState())
        guard case let .action(steps, _)? = screen[.actionWord]?.payload else {
            Issue.record("action")
            return
        }
        #expect(steps.map(\.verb) == ["Cook", "Get"])
        #expect(steps.first?.object == "Tacos")
    }

    @Test func theDialFocusOnTonightIsOchre() {
        #expect(GalleyRoomContent.tone(door: "tonight", lowEmpty: true) == .ochre)
        #expect(GalleyRoomContent.tone(door: "pantry", lowEmpty: false) == .wine)
    }

    @Test func everyLineOfTonightLeadsToWhatItCameFrom() throws {
        let model = AppModel(context: TesseraSchema.makeContainer(inMemory: true).mainContext,
                             launchDefaults: .testSuite())
        // Nothing yet: only "Plan it from Recipes" leads somewhere.
        let empty = GalleyRoomContent.Facts.load(model: model, scheme: .light)
        #expect(empty.needsLeads == [[nil, nil], [nil, "recipes"], [nil, nil]])
        #expect(empty.holds.isEmpty && empty.held("sink") == nil)

        let recipe = try model.engine.perform(CreateRecipe(text: "Dal\n1 cup lentils\nSimmer 20 minutes"), by: .user)
            .output
        let task = try model.engine.perform(CreateTask(title: "Cook dal", startsAt: AppClock.now, about: [recipe.id]),
                                            by: .user).output
        let facts = GalleyRoomContent.Facts.load(model: model, scheme: .light)
        let id = GalleyPages.recipeID(recipe.id)
        #expect(facts.needs[0].first == "Dal tonight" && facts.needsLeads[0].first == id)
        #expect(facts.needsLeads[2].first == "tonight")
        #expect(zip(facts.needs, facts.needsLeads).allSatisfy { $0.count == $1.count })
        // The dish opens in the room, and its page can still open the full recipe.
        let driver = GalleyRoomDriver()
        let navigator = ShellNavigator(root: .landing("galley"))
        _ = driver.overlay(navigator: navigator)
        _ = driver.galleyContent(model: model, scheme: .light)
        #expect(driver.handle(.openItem(id), navigator: navigator))
        #expect(navigator.route == .item("galley", "recipes", id) && driver.recipe == nil)
        _ = driver.handle(.action("open"), navigator: navigator)
        #expect(driver.recipe?.id == recipe.id)
        // "Tap for Recipes" on the widget opens the room's own door, never the old page over the room.
        navigator.push(.landing("galley"))
        #expect(driver.handle(.openItem("fresh"), navigator: navigator))
        #expect(navigator.route == .door("galley", "recipes") && driver.link == nil)
        // Tonight's dinner is held as its task; another thing is held as itself.
        #expect(facts.held(id) == task.id && facts.held("dinner") == task.id)
        let other = UUID()
        #expect(facts.held("toget:\(other.uuidString)") == other && facts.held("place:\(other.uuidString)") == nil)
    }

    @Test func theRoomIsRegistered() {
        #expect(ShellRooms.ids.contains(GalleyRoomContent.room))
    }

    static var facts: GalleyRoomContent.Facts {
        var facts = GalleyRoomContent.Facts()
        facts.pass = GalleyPass.build(
            dinner: .init(recipe: nil, title: "Tacos", isPrivate: false, start: "6:05 pm", ingredients: ["Tortillas"]),
            toGet: ["Milk"], stock: [.init(name: "Eggs", state: .low, isPrivate: false)], cookable: [], cooking: nil
        )
        facts.doors = [
            DialDoor(id: "tonight", name: "Tonight", color: .orange, label: "Next 7 days", lines: ["Mon Tacos"]),
            DialDoor(id: "pantry", name: "Pantry", count: "1", color: .red, label: "Running low", lines: ["Eggs"]),
        ]
        facts.needs = [["Tacos tonight", "start 6:05 pm"], ["Nothing planned tomorrow", "Plan it from Recipes"],
                       ["2 dinners planned", "1 to get"]]
        facts.caption = "Swipe a ticket up for its next page"
        facts.widget = [WidgetItem(id: "dinner", header: "Dinner", big: "Tacos", strikeable: false)]
        facts.cookObject = "Tacos"
        facts.pages.doors["tonight"] = .init(line: "Tacos, 25 min", rows: [
            LevelRow(id: "recipe:a", title: "Tacos", value: "7:00", sub: "25 min"),
            LevelRow(id: "recipe:b", title: "Private recipe", isPrivate: true),
        ])
        facts.pages.items["recipe:a"] = .init(recipe: UUID(), title: "Tacos", line: "Tonight, 25 min",
                                              facts: [ItemFact(number: "25", unit: "min", label: "Time")],
                                              steps: ["Warm the tortillas."], start: "start the 25 min",
                                              swap: .init(recipe: UUID(), name: "dal"))
        return facts
    }
}
