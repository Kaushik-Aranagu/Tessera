import SwiftUI
import TesseraCore

/// The Galley as content for the standing shell (sheet 283 v5), and the one source of the Galley landing's words:
/// `KitchenLandingPage` (the scaffold) reads the same `Facts`. Level 0 is the landing; level 1 a door page (Tonight,
/// Pantry, Recipes, Groceries, Leftovers): the Door title and a Page of that door's rows. The pass keeps the same id at
/// both levels, so its tickets stay on the rail when a door opens. Walled recipes and items never reach a ticket or a
/// row as words. Pure: no views, no store reads.
struct GalleyRoomContent: RoomContent {
    static let room = "galley"
    static let switcher = ["Tonight", "Tomorrow", "This week"]
    static let sceneKey = "galley.rail"

    struct Facts: Equatable {
        var pass = GalleyPass()
        var doors: [DialDoor] = []
        /// The needs for each switcher word, in `switcher` order.
        var needs: [[String]] = [[], [], []]
        /// What each line of `needs` came from (427), in the same order.
        var needsLeads: [[String?]] = [[], [], []]
        /// The object behind an id that doesn't hold it itself: "dinner", "runsout" (428).
        var holds: [String: UUID] = [:]

        /// What he holds when he lifts the line, row or widget item with this id, for `HandedThings.about`. Nil for
        /// one that is no single thing ("sink", a door, a place).
        func held(_ id: String) -> UUID? {
            holds[id] ?? ["recipe", "usefirst", "leftover", "toget", "usual"].lazy
                .compactMap { GalleyPages.uuid(id, kind: $0) }.first
        }
        var caption: String?
        /// What takes the rail's hint's place once he knows both gestures: the last dish he cooked.
        var captionFact: String?
        /// The one small thing after days away (sheet 417); nil leaves the whole room.
        var back: RoomBack?
        /// The tickets on the rail (sheet 407).
        var rail = RailFacts()
        var widget: [WidgetItem] = []
        /// Cook's object: tonight's dish (short), or "Pick tonight's dish".
        var cookObject = "Pick tonight's dish"
        var cookHint = "Opens Recipes"
        /// Shopping mode is on: the foot says Shop (the list), not Get (To get).
        var shopMode = false
        /// Sheet 284: each door's ranked page and each recipe's item page.
        var pages = GalleyPages()
    }

    let facts: Facts
    var accent: Color = LandingAccent.kitchen

    func screen(for route: ShellRoute, state: RoomState) -> Screen {
        switch route.level {
        case 0: landing(state)
        case 1: door(route.door ?? "tonight")
        default: item(door: route.door ?? "tonight", id: route.item ?? "")
        }
    }

    // MARK: Level 0

    private func landing(_ state: RoomState) -> Screen {
        let widget = facts.widget
        let item = widget.indices.contains(state.widgetIndex) ? widget[state.widgetIndex] : widget.first
        let doors = facts.doors
        let focused = doors.isEmpty ? nil : doors[((state.dialFocus % doors.count) + doors.count) % doors.count]
        let window = facts.needs.indices.contains(state.switcherIndex) ? state.switcherIndex : 0
        return Screen(layout: .landing, slots: [
            .title: title,
            .navWord: SlotContent(id: "galley.nav.bridge", kind: .text, payload: .navWord("Bridge")),
            .switcher: SlotContent(id: "galley.switcher", kind: .switcher,
                                   payload: .switcher(across: Self.switcher, vertical: [])),
            .needs: SlotContent(id: ContentID("galley.needs.\(window)"), kind: .text,
                                payload: .lines(facts.needs[window]),
                                leads: facts.needsLeads.indices.contains(window) ? facts.needsLeads[window] : []),
            .keystone: keystone,
            .caption: caption,
            .widget: widget.isEmpty ? nil : SlotContent(id: "galley.widget", kind: .widget, payload: .widget(widget)),
            .glyph: item.map { SlotContent(id: ContentID("galley.glyph.\($0.id)"), kind: .glyph,
                                           payload: .glyph($0, color: $0.bigColor ?? accent)) },
            .dial: doors.isEmpty ? nil : SlotContent(id: "galley.dial", kind: .dial, payload: .dial(doors)),
            .doorSummary: focused.flatMap { door in
                door.label == nil && door.lines.isEmpty ? nil
                    : SlotContent(id: ContentID("galley.summary.\(door.id)"), kind: .summary, payload: .summary(door))
            },
            .actionWord: action,
            .tess: nil,
        ])
    }

    // MARK: Level 1

    /// Each door's own keystone hint (sheet 284); the pass's own line only when a ticket has a next page.
    static let doorCaptions = [
        "pantry": "Open a place to see what is in it",
        "recipes": "Open one to see what it needs",
        "groceries": "Swipe right on a thing when it is in the bag",
    ]

    private func door(_ id: String) -> Screen {
        let doors = facts.doors
        let door = doors.first { $0.id == id }
        let page = facts.pages.doors[id]
        let place = doors.firstIndex { $0.id == id }
        let previous = place.flatMap { doors.count > 1 ? ($0 + doors.count - 1) % doors.count : nil }
        let next = place.flatMap { doors.count > 1 ? ($0 + 1) % doors.count : nil }
        let title = PageTitle(
            name: door?.name ?? "Tonight", line: page?.line ?? "Nothing here yet",
            previous: previous.map { .door(Self.room, doors[$0].id) },
            next: next.map { .door(Self.room, doors[$0].id) },
            previousFocus: previous, nextFocus: next
        )
        return Screen(layout: .door, slots: [
            .title: self.title,
            .navWord: SlotContent(id: "galley.nav.doors", kind: .text, payload: .navWord("Doors")),
            .doorTitle: SlotContent(id: ContentID("galley.door.\(id).title"), kind: .text, payload: .pageTitle(title)),
            .keystone: keystone,
            .caption: doorCaption(id),
            .page: SlotContent(id: ContentID("galley.door.\(id).page"), kind: .rows,
                               payload: .ranked(RankedPageData(
                                   rows: (page?.rows ?? []).map { $0.shortened(by: GalleyEatFirst.shortName) },
                                   accent: accent,
                                   moreID: GalleyPages.moreID(id),
                                   swipes: id == "groceries",
                                   swipeName: "In the bag",
                                   opensOn: page?.opensOn
                               ))),
            .actionWord: doorFoot(id, name: door?.name ?? "Tonight"),
            .tess: nil,
        ])
    }

    private func doorCaption(_ id: String) -> SlotContent? {
        let text = Self.doorCaptions[id] ?? (id == "tonight" ? facts.caption : nil)
        return text.map { SlotContent(id: ContentID("galley.caption.\(id)"), kind: .text, payload: .lines([$0])) }
    }

    /// Add to the door, Ask Tess about it. Nothing is added to Leftovers by hand yet, so it only asks.
    private func doorFoot(_ id: String, name: String) -> SlotContent {
        var steps = [ShellStep(id: "ask", verb: "Ask", object: "Tess about \(name)")]
        if id != "leftovers" {
            steps.insert(ShellStep(id: "add", verb: "Add", object: "to \(name)"), at: 0)
        }
        return SlotContent(id: "galley.action.door", kind: .action, payload: .action(steps, accent: accent))
    }

    // MARK: Level 2

    private func item(door id: String, id itemID: String) -> Screen {
        let door = facts.doors.first { $0.id == id }
        let rows = facts.pages.doors[id]?.rows ?? []
        let place = rows.firstIndex { $0.id == itemID }
        let row = place.map { rows[$0] }
        let previous = place.flatMap { rows.count > 1 ? ($0 + rows.count - 1) % rows.count : nil }
        let next = place.flatMap { rows.count > 1 ? ($0 + 1) % rows.count : nil }
        let recipe = row?.isPrivate == true ? nil : facts.pages.items[itemID]
        var shownFacts: [ItemFact] = []
        var body = ItemBody.siblings(SiblingsBody.make(rows: rows, current: itemID))
        if let recipe {
            shownFacts = recipe.facts
            body = .steps(StepsBody(steps: recipe.steps))
        } else if let row, !row.isPrivate, let place {
            if !row.value.isEmpty {
                shownFacts.append(ItemFact(number: row.value, unit: row.unit, label: door?.name ?? ""))
            }
            shownFacts.append(ItemFact(number: "\(place + 1)", unit: "of \(rows.count)", label: "In line"))
        }
        let title = PageTitle(
            name: recipe?.title ?? row?.title ?? "Nothing here", line: recipe?.line ?? row?.sub ?? "",
            previous: previous.map { .item(Self.room, id, rows[$0].id) },
            next: next.map { .item(Self.room, id, rows[$0].id) }, isItem: true
        )
        return Screen(layout: .door, slots: [
            .title: self.title,
            .navWord: SlotContent(id: ContentID("galley.nav.door.\(id)"), kind: .text,
                                  payload: .navWord(door?.name ?? "Tonight")),
            .doorTitle: SlotContent(id: ContentID("galley.item.\(id).\(itemID).title"), kind: .text,
                                    payload: .pageTitle(title)),
            .keystone: keystone,
            .caption: doorCaption(id),
            .page: SlotContent(id: ContentID("galley.item.\(id).\(itemID).page"), kind: .rows,
                               payload: .item(ItemPageData(facts: shownFacts, body: body, accent: accent))),
            .actionWord: itemFoot(recipe: recipe, row: row),
            .tess: nil,
        ])
    }

    /// A recipe cooks, is planned or swaps; a thing due again is added;
    /// any other row opens or asks. A private one only asks.
    private func itemFoot(recipe: GalleyPages.Item?, row: LevelRow?) -> SlotContent {
        if let recipe {
            var steps = [ShellStep(id: "cook", verb: "Cook", object: recipe.start)]
            if let plan = recipe.plan {
                steps.append(ShellStep(id: "plan", verb: "Plan", object: plan.isTonight ? "it for tonight"
                        : "it for tomorrow"))
            }
            if let swap = recipe.swap {
                steps.append(ShellStep(id: "swap", verb: "Swap", object: "for \(swap.name)"))
            }
            // The ingredients and changing them are on the full recipe.
            steps.append(ShellStep(id: "open", verb: "Open", object: "the whole recipe"))
            return SlotContent(id: "galley.action.recipe", kind: .action, payload: .action(steps, accent: accent))
        }
        if row?.id == "sink" {
            return SlotContent(id: "galley.action.sink", kind: .action, payload: .action([
                ShellStep(id: "wash", verb: "Wash", object: "the dishes"),
                ShellStep(id: "ask", verb: "Ask", object: "Tess about them"),
            ], accent: accent))
        }
        if let row, GalleyPages.uuid(row.id, kind: "usual") != nil {
            return SlotContent(id: "galley.action.usual", kind: .action, payload: .action([
                ShellStep(id: "addUsual", verb: "Add", object: "to Groceries"),
                ShellStep(id: "ask", verb: "Ask", object: "Tess about \(row.title)"),
            ], accent: accent))
        }
        let isPrivate = row?.isPrivate ?? false
        var steps = isPrivate ? [] : [ShellStep(id: "open", verb: "Open", object: row?.title ?? "")]
        steps.append(ShellStep(id: "ask", verb: "Ask", object: "Tess about \(isPrivate ? "this" : row?.title ?? "it")"))
        return SlotContent(id: "galley.action.row", kind: .action, payload: .action(steps, accent: accent))
    }

    // MARK: Shared by both levels (same ids: the pass, title, caption and action are not touched)

    private var title: SlotContent {
        SlotContent(id: "galley.title", kind: .text, payload: .title("Galley", accent: accent))
    }

    private var keystone: SlotContent {
        SlotContent(id: ContentID(Self.sceneKey), kind: .scene, payload: .scene(Self.sceneKey, label: "The pass"))
    }

    private var caption: SlotContent? {
        facts.caption.map { text in
            SlotContent(id: "galley.caption", kind: .text, payload: text == RailFacts.hint
                ? .hint(RoomHint(text, .railSlide, .railPull, fact: facts.captionFact)) : .lines([text]))
        }
    }

    private var action: SlotContent {
        SlotContent(id: "galley.action", kind: .action, payload: .action([
            ShellStep(id: "cook", verb: "Cook", object: facts.cookObject),
            facts.shopMode ? ShellStep(id: "get", verb: "Shop", object: "The list")
                : ShellStep(id: "get", verb: "Get", object: "To get"),
        ], accent: accent))
    }
}

// MARK: - The facts (one source for the scaffold landing and the shell)

extension GalleyRoomContent {
    /// Each door's meaning colour (241), worn by the dial focus. Tonight is the room's own ochre (QA: it was slate,
    /// the planned colour, which read as another room); Pantry is wine only while something runs low.
    enum DoorTone: Equatable {
        case ochre, wine, olive, ink
    }

    static func tone(door id: String, lowEmpty: Bool) -> DoorTone {
        switch id {
        case "tonight", "recipes": .ochre
        case "pantry": lowEmpty ? .ink : .wine
        case "groceries": .olive
        default: .ink
        }
    }

    static func color(_ tone: DoorTone, scheme: ColorScheme) -> Color {
        let dark = scheme == .dark
        return switch tone {
        case .ochre: LandingAccent.kitchen
        case .wine: dark ? Color(hex: 0xEE8E9C) : Color(hex: 0x9A2541)
        case .olive: dark ? Color(hex: 0xB5BE7A) : Color(hex: 0x5E6B1F)
        case .ink: Theme.Colors.ink
        }
    }
}

extension GalleyRoomContent.Facts {
    /// The Galley's facts from the store (the pass, the doors, the needs, the widget and the rows).
    @MainActor
    static func load(model: AppModel, scheme: ColorScheme, front: KitchenFront? = nil) -> Self {
        let front = front ?? KitchenFront(model: model, now: AppClock.now)
        let pass = pass(model: model, front: front)
        var facts = Self()
        facts.pass = pass
        let leftovers = Leftovers.rows(store: model.store, now: AppClock.now)
            .map { ObjectPrivacy.isPrivateWord($0.what, in: model.store) ? RecipeStock.privateItem : $0.what }
        facts.doors = doors(front, pass, leftovers: leftovers, scheme: scheme)
        let eatFirst = GalleyEatFirst.load(model: model, dinner: front.tonight?.recipe, now: AppClock.now)
        facts.needs = (0 ..< GalleyRoomContent.switcher.count).map { needs(front, pass, eatFirst, window: $0) }
        facts.needsLeads = facts.needs.indices.map { needsLeads(front, pass, eatFirst, window: $0) }
        let low = pass.low.first.flatMap { name in
            PantryLedger(store: model.store, classes: model.classes).entries()
                .first { !$0.isPrivate && $0.label == name }?.ingredient.id
        }
        facts.holds = holds(front, eatFirst, low: low)
        facts.rail = RailFacts.load(model: model, dinner: dinner(model: model, front: front), now: AppClock.now)
        facts.caption = facts.rail.tickets.isEmpty ? RailFacts.empty : RailFacts.hint
        facts.widget = widget(front, pass, eatFirst)
        facts.captionFact = LastCook.line(store: model.store, classes: model.classes, now: AppClock.now)
        if !front.isEmpty, front.cooking == nil, front.tonight == nil {
            let quick = eatFirst.quickDish
            let steps = quick.flatMap { model.store.object(id: $0.id) }
                .map { RecipeBook(store: model.store, classes: model.classes).steps(of: $0).count } ?? 0
            facts.back = back(dish: quick, steps: steps,
                              dishes: Sink.facts(store: model.store, now: AppClock.now).waiting)
        }
        if front.isEmpty {
            // The first day: the lines under the title and the widget say how to begin, so nothing here repeats it.
            facts.caption = facts.rail.tickets.isEmpty ? nil : facts.caption
            facts.doors = facts.doors.map { DialDoor(id: $0.id, name: $0.name, color: $0.color) }
        }
        if let meal = front.tonight {
            facts.cookObject = GalleyEatFirst.cookObject(title: GalleyEatFirst.shortName(meal.title) ?? meal.title,
                                                         minutes: meal.minutes.map { Int($0) })
            facts.cookHint = "Starts \(meal.title)"
        }
        facts.pages = GalleyPages.load(model: model, front: front, eatFirst: eatFirst, now: AppClock.now)
        facts.shopMode = Tier1b.shopModeIsOn
        return facts
    }

    /// After days away: a dish of ten minutes or less with everything here, else a small sink. Never how long he was
    /// gone. With a cook going on or a dinner planned the room opens whole, since that comes first.
    static func back(dish: DinnerIdeas.Row?, steps: Int = 0, dishes: Int) -> RoomBack? {
        if let dish, let minutes = dish.minutes {
            return RoomBack(id: GalleyPages.recipeID(dish.id), header: "Something quick", big: dish.title,
                            middle: "\(GalleyEatFirst.cookObject(title: dish.title, minutes: minutes)), all here",
                            small: GalleyEatFirst.quickSmall(dish, steps: steps),
                            step: ShellStep(id: "cookQuick", verb: "Cook", object: "just this"))
        }
        guard (1 ... mostDishes).contains(dishes) else { return nil }
        return RoomBack(id: "sink", header: "Something small", big: "Just the dishes",
                        middle: dishes == 1 ? "One thing in the sink" : "A few things in the sink",
                        small: "About \(Sink.minutes(forDishes: dishes)) minutes",
                        step: ShellStep(id: "wash", verb: "Wash", object: "just these"))
    }

    /// More than this in the sink isn't a small thing.
    static let mostDishes = 6

    @MainActor
    static func dinner(model: AppModel, front: KitchenFront) -> GalleyPass.Dinner? {
        front.tonight.map { meal in
            let isPrivate = meal.title == "Private recipe"
            let book = RecipeBook(store: model.store, classes: model.classes)
            let lines = meal.recipe.flatMap { model.store.object(id: $0) }
                .map { book.lines(of: $0).map(\.line.original) } ?? []
            return GalleyPass.Dinner(recipe: meal.recipe, title: meal.title, isPrivate: isPrivate,
                                     start: HouseTime.clock(meal.start), ingredients: lines)
        }
    }

    @MainActor
    static func pass(model: AppModel, front: KitchenFront) -> GalleyPass {
        let ledger = PantryLedger(store: model.store, classes: model.classes)
        let stock = ledger.entries().map { GalleyPass.Stock(name: $0.label, state: $0.state, isPrivate: $0.isPrivate) }
        let covered = TesseraCore.KitchenLanding(store: model.store, classes: model.classes).coveredRecipes()
            .filter { !$0.isDeleted && !RecipeCopy.isPrivate($0.title, model: model) }
            .map(\.title)
        let board = PantryBoard(store: model.store, classes: model.classes) { GroceriesCopy.name($0) }
        let toGet = board.toGet.flatMap(\.rows).compactMap { row -> String? in
            if case let .toGet(_, label) = row {
                return label
            }
            return nil
        }
        let dinner = dinner(model: model, front: front)
        return GalleyPass.build(dinner: dinner, toGet: toGet, stock: stock, cookable: covered,
                                cooking: front.cooking?.line)
    }

    /// Tonight, Pantry, Recipes, Groceries, Leftovers (contract v2 §12). Leftovers lists what was kept from a cook.
    static func doors(_ front: KitchenFront, _ pass: GalleyPass, leftovers: [String],
                      scheme: ColorScheme) -> [DialDoor]
    {
        let low = pass.low.isEmpty
        func color(_ id: String) -> Color {
            GalleyRoomContent.color(GalleyRoomContent.tone(door: id, lowEmpty: low), scheme: scheme)
        }
        let planned = front.week
            .compactMap { day in
                day.meal.map { "\(day.weekday) \(GalleyEatFirst.shortName($0.title) ?? $0.title)" }
            }
        return [
            DialDoor(id: "tonight", name: "Tonight", color: color("tonight"),
                     label: front.tonight == nil ? "Nothing planned yet" : "Next \(front.week.count) days",
                     lines: Array(planned.prefix(3))),
            DialDoor(id: "pantry", name: "Pantry", count: pass.low.isEmpty ? nil : "\(pass.low.count)",
                     color: color("pantry"),
                     label: pass.low.isEmpty ? "Nothing running low" : "Running low", lines: Array(pass.low.prefix(3))),
            DialDoor(id: "recipes", name: "Recipes", count: front.saved > 0 ? "\(front.saved)" : nil,
                     color: color("recipes"),
                     label: pass.cookable.isEmpty ? nil : "You can make \(pass.cookable.count) now",
                     lines: Array(pass.cookable.prefix(3))),
            DialDoor(id: "groceries", name: "Groceries", count: pass.toGet.isEmpty ? nil : "\(pass.toGet.count)",
                     color: color("groceries"),
                     label: pass.toGet.isEmpty ? "Nothing to get" : "To get",
                     lines: Array(pass.toGet.prefix(3))),
            DialDoor(id: "leftovers", name: "Leftovers", color: color("leftovers"),
                     label: leftovers.isEmpty ? "Nothing kept" : "Kept", lines: Array(leftovers.prefix(3))),
        ]
    }

    /// Two lines beside the switcher, changing with it (283): tonight, tomorrow, or the week.
    @MainActor
    static func needs(_ front: KitchenFront, _ pass: GalleyPass, _ eatFirst: GalleyEatFirst = .init(),
                      window: Int) -> [String]
    {
        switch window {
        case 1:
            let tomorrow = front.week.dropFirst().first
            return [tomorrow?.meal.map { "\($0.title) tomorrow" } ?? "Nothing planned tomorrow",
                    tomorrow?.when ?? "Plan it from Recipes"]
        case 2:
            let planned = front.week.count { $0.meal != nil }
            return [planned == 0 ? "Nothing planned this week" : "\(planned) dinners planned",
                    pass.toGet.isEmpty ? "Nothing to get" : "\(pass.toGet.count) to get"]
        default:
            if let cook = front.cooking {
                return [cook.line, "Tap the dish to go on"]
            }
            if front.tonight == nil {
                if let lines = eatFirst.landingLines {
                    return lines
                }
                if front.isEmpty {
                    return GalleyEatFirst.firstDay
                }
            }
            let first = front.tonight.map { "\($0.title) tonight" } ?? "Tonight?"
            let second = front.tonight.map { "start \(HouseTime.clock($0.start))" } ?? "Nothing planned yet"
            // The rail's ticket has the start time, so this says what the dish still needs.
            return [first, eatFirst.dinnerNeeds ?? second]
        }
    }

    /// What each line of `needs` came from, as the id a tap opens (sheet 427), in the same order. Nil leads nowhere:
    /// "Nothing planned yet" is about no thing.
    @MainActor
    static func needsLeads(_ front: KitchenFront, _ pass: GalleyPass, _ eatFirst: GalleyEatFirst = .init(),
                           window: Int) -> [String?]
    {
        func dish(_ meal: KitchenFront.Meal?) -> String? {
            meal.map { $0.recipe.map(GalleyPages.recipeID) ?? "recipes" }
        }
        switch window {
        case 1:
            let tomorrow = dish(front.week.dropFirst().first?.meal)
            return [tomorrow, tomorrow ?? "recipes"]
        case 2:
            return [front.week.contains { $0.meal != nil } ? "tonight" : nil, pass.toGet.isEmpty ? nil : "due"]
        default:
            if front.cooking != nil {
                return ["cooking", "cooking"]
            }
            guard let tonight = dish(front.tonight) else {
                let idea = eatFirst.landingLines == nil ? nil : eatFirst.ideas.first.map { GalleyPages.recipeID($0.id) }
                return [idea, idea]
            }
            // What the dish still needs is on Groceries.
            return [tonight, eatFirst.toGet == nil ? tonight : "due"]
        }
    }

    /// The object each line and widget item stands for, by the id it carries (428). Tonight's dinner is held as its
    /// task, so it can be moved. Row ids that end in an object's own id need no entry: `Facts.held(_:)` reads them.
    static func holds(_ front: KitchenFront, _ eatFirst: GalleyEatFirst, low: UUID?) -> [String: UUID] {
        var holds: [String: UUID] = [:]
        holds["runsout"] = low
        holds["due"] = eatFirst.usual.first?.id
        if let meal = front.tonight {
            holds["dinner"] = meal.task
            if let recipe = meal.recipe {
                holds[GalleyPages.recipeID(recipe)] = meal.task
            }
        }
        return holds
    }

    /// The widget (283): what he would not have looked for, so never what the rail or the line under the title says
    /// (shared guide, rule of five places): the cook going on, what to use first, what runs out. Tonight's dish or the
    /// plain question stands in when there is none of those.
    @MainActor
    static func widget(_ front: KitchenFront, _ pass: GalleyPass,
                       _ eatFirst: GalleyEatFirst = .init()) -> [WidgetItem]
    {
        var items: [WidgetItem] = []
        if let cook = front.cooking {
            items.append(item(id: "cooking", "Cooking", "Go on", cook.line, "Tap for the clock",
                              color: LandingAccent.kitchen))
        }
        // What goes first, each with its fact; a tap opens Recipes, where the dishes that use it lead.
        for food in eatFirst.fresh.prefix(3) {
            let dish = eatFirst.goesIn(food.name)
            var first = item(id: "usefirst:\(food.id.uuidString)", "Use first", GalleyPages.capitalized(food.name),
                             food.line, dish)
            first.smallShort = GalleyEatFirst.goesInShort(dish)
            items.append(first)
        }
        if let low = pass.low.first {
            items.append(item(id: "runsout", "Runs out", GalleyPages.capitalized(low),
                              pass.low.count > 1 ? "Get it and \(pass.low.count - 1) more" : "Get more",
                              "Tap for Pantry"))
        }
        // Due again by his own shops; a tap opens the Groceries door, where he adds it.
        if let due = eatFirst.usual.first {
            items.append(item(id: "due", "About due", GalleyPages.capitalized(due.name),
                              due.every == 1 ? "Every day or so" : "Every \(due.every) days or so",
                              GalleyEatFirst.lastBought(due.daysSince)))
        }
        guard items.isEmpty else { return items }
        if front.isEmpty {
            return [item(id: "trysaying", "Try saying", "Buy spinach and eggs", "They go on Groceries",
                         "Tap for Recipes", short: "Buy eggs")]
        }
        if let meal = front.tonight {
            items.append(item(id: "dinner", "Dinner", meal.title, "Cook at \(HouseTime.clock(meal.start))",
                              "Tap for the recipe", color: LandingAccent.kitchen))
        } else {
            items.append(item(id: "plan", "Dinner", "Tonight?", "Nothing planned yet",
                              pass.cookable.isEmpty ? "Tap for Recipes" : "You could make \(pass.cookable.count)",
                              color: LandingAccent.kitchen))
        }
        return items
    }

    /// One item in the kitchen hand: a big line, a smaller one and an even smaller one, each on one line.
    private static func item(id: String, _ header: String, _ big: String, _ middle: String, _ small: String,
                             short: String? = nil, color: Color? = nil) -> WidgetItem
    {
        WidgetItem(id: id, header: header, big: big, middle: middle, small: small, bigColor: color, strikeable: false,
                   face: .galley, bigShort: short ?? GalleyEatFirst.shortName(big))
    }
}

/// The Galley opened through the standing shell (`-shellRoom galley` on the simulator). It answers taps with the same
/// driver the root shell uses; back at the landing closes it.
struct GalleyShellHost: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var navigator = ShellNavigator(root: .landing(GalleyRoomContent.room))
    @State private var driver = GalleyRoomDriver()

    var body: some View {
        let _ = model.revision
        let content = driver.galleyContent(model: model, scheme: scheme)
        ShellView(room: content, navigator: navigator, accent: LandingAccent.kitchen) { intent in
            if !driver.handle(intent, navigator: navigator), case .back = intent {
                navigator.pop()
            }
        }
        .environment(\.doorSummaryStyle, .ticket)
        .environment(\.shellGlyphRoom, .galley)
        .environment(\.shellScene) { driver.scene($0) ?? AnyView(EmptyView()) }
        .overlay {
            if navigator.route.level == 0 {
                driver.overlay(navigator: navigator)
            }
        }
        // A cover hides the room: its live drawing (the rail, the hand-over) waits.
        .liveScope(!driver.isCovered)
        .overlay { driver.presenter() }
        #if DEBUG
            .task { await navigator.walkForStills(room: GalleyRoomContent.room) }
        #endif
    }
}
