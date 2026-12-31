import SwiftUI
import TesseraCore

// MARK: - Galley

@MainActor
@Observable
final class GalleyRoomDriver: ShellRoomDriver {
    let room = GalleyRoomContent.room
    let tessRoom: AppID? = .kitchen
    let flip = KeystoneFlip.columns
    let summaryStyle = DoorSummaryStyle.ticket
    let glyphRoom: GlyphKind.Room? = .galley
    var accent: Color {
        LandingAccent.kitchen
    }

    var link: HomeLink?
    var recipe: KitchenCookCover?
    var cookCover: KitchenCookCover?
    var shopping = false
    /// The tickets on the rail (sheet 407). It lives here, so loading the room again never restarts it.
    @ObservationIgnored let rail = TicketRail()
    @ObservationIgnored private var facts: GalleyRoomContent.Facts?
    @ObservationIgnored private var front: KitchenFront?
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private weak var navigator: ShellNavigator?

    func content(model: AppModel, scheme: ColorScheme) -> any RoomContent {
        galleyContent(model: model, scheme: scheme)
    }

    func galleyContent(model: AppModel, scheme: ColorScheme) -> GalleyRoomContent {
        self.model = model
        let front = KitchenFront(model: model, now: AppClock.now)
        let facts = GalleyRoomContent.Facts.load(model: model, scheme: scheme, front: front)
        self.front = front
        self.facts = facts
        return GalleyRoomContent(facts: facts)
    }

    var keystoneLine: String? {
        rail.line
    }

    var keystonePiece: (any KeystonePiece)? {
        rail
    }

    func scene(_ key: String) -> AnyView? {
        guard key == GalleyRoomContent.sceneKey, let facts else { return nil }
        rail.tear = { [weak self] in self?.tear($0) ?? false }
        rail.open = { [weak self] in self?.open($0) }
        return AnyView(TicketRailKeystone(rail: rail, facts: facts.rail)
            .frame(width: LandingKeystone<EmptyView>.size.width, height: LandingKeystone<EmptyView>.size.height))
    }

    func held(_ id: String) -> UUID? {
        facts?.held(id)
    }

    func comingBack(model _: AppModel) -> RoomBack? {
        facts?.back
    }

    func overlay(navigator: ShellNavigator) -> AnyView {
        self.navigator = navigator
        return AnyView(EmptyView())
    }

    /// What a ticket stands for.
    private func open(_ ticket: RailFacts.Ticket) {
        switch ticket.kind {
        case let .meal(id): go(id.map { .recipe($0) } ?? .recipes)
        case .toGet: go(.groceries)
        case .leftover: go(.pantry)
        case .dishes: navigator?.push(.item(room, "tonight", "sink"))
        }
    }

    /// Torn off: cooked, bought, eaten or washed, with one Undo for all of it. False leaves the ticket to open.
    private func tear(_ ticket: RailFacts.Ticket) -> Bool {
        guard let model else { return false }
        var records: [OpRecord] = []
        func run(_ action: some EngineAction) -> Bool {
            guard let result = try? model.engine.perform(action, by: .user) else { return false }
            records.append(result.record)
            return true
        }
        let done: Bool
        let said: String
        switch ticket.kind {
        case let .meal(recipe):
            guard let recipe,
                  let cook = try? model.engine.perform(StartCooking(recipe: recipe, time: AppClock.now), by: .user)
            else { return false }
            records.append(cook.record)
            done = run(FinishCooking(cook: cook.output.id, time: AppClock.now))
            said = "\(ticket.name), cooked"
        case let .toGet(items):
            do {
                let got = try model.engine.perform(CheckListItems(items: items, time: AppClock.now), by: .user)
                records.append(got.record)
                said = "\(got.output.count) \(got.output.count == 1 ? "thing" : "things"), got"
                done = true
            } catch ActionError.invalidArguments {
                // Nothing left to get: it was done elsewhere, so there is nothing to save or undo.
                model.touch()
                return true
            } catch {
                said = ""
                done = false
            }
        case let .leftover(id):
            done = run(FinishLeftover(leftover: id, at: AppClock.now))
            said = "\(ticket.name), eaten"
        case .dishes:
            done = run(WashDishes(at: AppClock.now))
            said = "Washed"
        }
        guard done else {
            // Half done is undone, newest first, so nothing is left changed.
            for record in records.reversed() {
                _ = model.engine.undo(record)
            }
            model.touch()
            TessVoice.shared.say("Didn't save that. Try again")
            return false
        }
        model.touch()
        TessVoice.shared.say(said, taking: records, in: model, holds: .seconds(10))
        return true
    }

    private func go(_ opens: GalleyTicket.Opens) {
        switch opens {
        case let .recipe(id): recipe = .init(id: id)
        // His recipes are the room's own door, not a page over it.
        case .recipes: navigator?.push(.door(room, "recipes"))
        case .groceries: link = .groceries
        case .pantry: link = .pantry
        }
    }

    var isCovered: Bool {
        link != nil || recipe != nil || cookCover != nil || shopping
    }

    func handle(_ intent: ShellIntent, navigator: ShellNavigator) -> Bool {
        switch intent {
        case .done, .notNow:
            break
        case .back:
            // A page over the room goes first, so "go back" leaves it rather than moving the room underneath.
            guard isCovered else { return false }
            link = nil
            recipe = nil
            cookCover = nil
            shopping = false
        case let .openDoor(id):
            navigator.push(.door(room, id))
        case let .openItem(id):
            open(id, navigator: navigator)
        case let .action(id):
            step(id, navigator: navigator)
        }
        return true
    }

    /// The landing opens the old pages; a door row opens its item page; "more" opens the door's full page.
    private func open(_ tapped: String, navigator: ShellNavigator) {
        let id = GalleyPages.target(tapped)
        let route = navigator.route
        let door = route.door ?? "tonight"
        if id.hasPrefix("ticket:") {
            facts?.rail.tickets.first { id == "ticket:\($0.id)" }.map { open($0) }
        } else if let swiped = id.hasPrefix("swiped:") ? String(id.dropFirst("swiped:".count)) : nil {
            if let item = GalleyPages.uuid(swiped, kind: "toget") {
                gotIt(item)
            } else if let usual = GalleyPages.uuid(swiped, kind: "usual") {
                addUsual(usual)
            }
        } else if route.level == 0 {
            item(id)
        } else if GalleyPages.isMore(id) {
            openFullPage(String(id.dropFirst("more:".count)))
        } else if route.level == 1 {
            navigator.push(.item(route.room, door, id))
        } else {
            navigator.replace(.item(route.room, door, id))
        }
    }

    private func openFullPage(_ door: String) {
        switch door {
        case "groceries": link = .groceries
        case "recipes", "tonight": link = .recipes
        default: link = .pantry
        }
    }

    private func step(_ id: String, navigator: ShellNavigator) {
        let route = navigator.route
        let shown = route.item.flatMap { facts?.pages.items[$0] }
        switch id {
        case "add": openFullPage(route.door ?? "tonight")
        case "ask": TessVoice.shared.say("Hold me and ask. I will answer about what is on this page")
        case "cook":
            if let shown {
                cook(shown.recipe)
            } else {
                cookTonight()
            }
        case "cookQuick": (facts?.back?.id).flatMap { GalleyPages.uuid($0, kind: "recipe") }.map { cook($0) }
        case "wash": wash()
        case "plan":
            if let shown, let slot = shown.plan {
                plan(shown.recipe, at: slot)
            }
        case "addUsual":
            if let usual = route.item.flatMap({ GalleyPages.uuid($0, kind: "usual") }), addUsual(usual) {
                // Its row is a thing to get now, so this page has nothing left to show.
                navigator.pop()
            }
        case "swap":
            if let swap = shown?.swap {
                navigator.replace(.item(route.room, route.door ?? "tonight", GalleyPages.recipeID(swap.recipe)))
            }
        case "open":
            let item = route.item ?? ""
            if let uuid = GalleyPages.uuid(item, kind: "recipe") {
                recipe = .init(id: uuid)
            } else {
                openFullPage(route.door ?? "tonight")
            }
        case "get":
            if Tier1b.shopModeIsOn {
                shopping = true
            } else {
                link = .groceries
            }
        default: break
        }
    }

    private func item(_ id: String) {
        switch id {
        case "cooking": cookCover = front?.cooking.map { KitchenCookCover(id: $0.id) }
        case "dinner": go(front?.tonight?.recipe.map { GalleyTicket.Opens.recipe($0) } ?? .recipes)
        case "toget": link = .groceries
        case "sink": navigator?.push(.item(room, "tonight", "sink"))
        case "due": navigator?.push(.door(room, "groceries"))
        case "runsout": link = .pantry
        // The week's dinners are the Tonight door's.
        case "tonight": navigator?.push(.door(room, "tonight"))
        default:
            // A dish opens its page in the room, so a line's words can fly there and home (427). One with no page
            // here opens the full recipe.
            if facts?.pages.items[id] != nil {
                navigator?.push(.item(room, "recipes", id))
            } else if let dish = GalleyPages.uuid(id, kind: "recipe") {
                recipe = .init(id: dish)
            } else {
                go(.recipes)
            }
        }
    }

    /// The dish as a dinner, the same task "cook tacos tonight" makes, so Home and the rail show it too.
    private func plan(_ id: UUID, at slot: DinnerPlan.Slot) {
        guard let model, let recipe = model.store.object(id: id) else { return }
        let hidden = ObjectPrivacy.label(of: recipe, in: model.store, classes: model.classes)
        let title = hidden ?? "Cook \(recipe.title.lowercased())"
        guard let result = try? model.engine.perform(CreateTask(title: title, startsAt: slot.start, about: [id]),
                                                     by: .user)
        else {
            TessVoice.shared.say("Didn't save that. Try again")
            return
        }
        model.touch()
        let day = slot.isTonight ? "tonight" : "tomorrow"
        TessVoice.shared.say("\(hidden ?? recipe.title), \(day) at \(HouseTime.clock(slot.start))",
                             undo: result.record)
    }

    @discardableResult
    private func addUsual(_ id: UUID) -> Bool {
        guard let model, let name = model.store.object(id: id)?.title,
              let result = try? model.engine.perform(AddGroceries(lines: [name]), by: .user)
        else {
            TessVoice.shared.say("Didn't save that. Try again")
            return false
        }
        model.touch()
        TessVoice.shared.say("\(GalleyPages.capitalized(name)), on Groceries", undo: result.record)
        return true
    }

    private func wash() {
        guard let model, let result = try? model.engine.perform(WashDishes(), by: .user), result.output > 0 else {
            TessVoice.shared.say("Nothing in the sink")
            return
        }
        model.touch()
        TessVoice.shared.say("Washed", undo: result.record)
    }

    /// Rows with their own object id need nothing; the widget's plain ids and the rail's tickets do.
    var tessHook: TessRoomHook {
        let meal = front?.tonight
        let cooking = front?.cooking
        let tickets = facts?.rail.tickets ?? []
        return TessRoomHook(
            shown: { id, _ in
                switch id {
                case "dinner": meal.map { TessShown(id: id, object: $0.recipe, name: $0.title) }
                case "cooking": cooking.map { TessShown(id: id, object: $0.id, name: $0.line) }
                default: nil
                }
            },
            keystone: tickets.map { ticket in
                var recipe: UUID?
                if case let .meal(id) = ticket.kind {
                    recipe = id
                }
                return TessShown(id: "ticket:\(ticket.id)", object: recipe, name: ticket.name, kind: "ticket")
            }
        )
    }

    private func gotIt(_ id: UUID) {
        guard let model else { return }
        let name = Groceries(store: model.store, classes: model.classes).aisles().flatMap(\.items)
            .first { $0.id == id }
            .map {
                ObjectPrivacy.isPrivateWord($0.text, in: model.store) ? RecipeStock.privateItem : GroceriesCopy
                    .name($0)
            }
        guard let name, let result = try? model.engine.perform(CheckListItem(item: id, time: AppClock.now), by: .user)
        else {
            TessVoice.shared.say("Didn't save that. Try again")
            return
        }
        model.touch()
        TessVoice.shared.say("\(GalleyPages.capitalized(name)), got it", undo: result.record)
    }

    private func cookTonight() {
        if let id = front?.tonight?.recipe {
            cook(id)
        } else {
            go(.recipes)
        }
    }

    /// The recipe starts at its size and its clock opens (the same as Cook on the landing).
    private func cook(_ id: UUID) {
        guard let model else { return }
        guard let cook = try? model.engine.perform(StartCooking(recipe: id, time: AppClock.now), by: .user).output
        else {
            TessVoice.shared.say("Didn't start that. Try again")
            return
        }
        model.touch()
        cookCover = .init(id: cook.id)
    }

    func presenter() -> AnyView {
        AnyView(GalleyPresenter(driver: self))
    }
}

private struct GalleyPresenter: View {
    @Bindable var driver: GalleyRoomDriver

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .fullScreenCover(isPresented: $driver.shopping) { GalleyShopModePage() }
            .fullScreenCover(item: $driver.link) { $0.destination }
            .fullScreenCover(item: $driver.recipe) { RecipeView(recipeID: $0.id) }
            .fullScreenCover(item: $driver.cookCover) { CookEntry(cookID: $0.id) }
    }
}
