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
    @ObservationIgnored private var facts: GalleyRoomContent.Facts?
    @ObservationIgnored private var front: KitchenFront?
    @ObservationIgnored private weak var model: AppModel?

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

    func scene(_ key: String) -> AnyView? {
        guard key == GalleyRoomContent.sceneKey, let facts else { return nil }
        return AnyView(GalleyRail(tickets: facts.pass.tickets) { [weak self] in self?.go($0) })
    }

    func overlay(navigator _: ShellNavigator) -> AnyView {
        guard let facts else { return AnyView(EmptyView()) }
        return AnyView(KeystoneHandover(kind: .galleyTicket,
                                        from: KitchenLandingPage.firstTicketCentre(facts.pass.tickets)))
    }

    private func go(_ opens: GalleyTicket.Opens) {
        switch opens {
        case let .recipe(id): recipe = .init(id: id)
        case .recipes: link = .recipes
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
            facts?.pass.tickets.first { id == "ticket:\($0.id)" }.map { go($0.opens) }
        } else if let swiped = id.hasPrefix("swiped:") ? String(id.dropFirst("swiped:".count)) : nil {
            if let item = GalleyPages.uuid(swiped, kind: "toget") {
                gotIt(item)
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
        case "wash": wash()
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
        case "runsout": link = .pantry
        default: link = .recipes
        }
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
        let tickets = facts?.pass.tickets ?? []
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
                if case let .recipe(id) = ticket.opens {
                    recipe = id
                }
                return TessShown(id: "ticket:\(ticket.id)", object: recipe, name: ticket.title, kind: "ticket")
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
            link = .recipes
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
