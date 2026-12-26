import SwiftUI
import TesseraCore

/// The Purse as content for the standing shell (sheet 283 v5), and the one source of the Purse landing's words:
/// `MoneyLandingView` (the scaffold) reads the same `Facts`. Level 0 is the landing; level 1 a category's page (the
/// first door, This month). Amounts show on the pages as "about"; a walled kind reads "Private spend" with none.
/// Money stays here: nothing reaches Home, a widget or a log.
/// Pure: no views, no store reads.
struct PurseRoomContent: RoomContent {
    static let room = "purse"
    static let sceneKey = "purse.chart"

    struct Facts: Equatable {
        var wall = MoneyWall()
        var categories: [PurseCategory] = []
        var switcher: [String] = []
        var firstMonth = ""
        /// The needs for each switcher word, in `switcher` order.
        var needs: [[String]] = []
        var caption = "Nothing yet"
        var widget: [WidgetItem] = []
        var doors: [DialDoor] = []
        /// Each door's ranked page, and each kind's own.
        var pages: [String: PursePages.Door] = [:]
        var kinds: [String: PursePages.Kind] = [:]
    }

    let facts: Facts
    var accent: Color = LandingAccent.money

    func screen(for route: ShellRoute, state: RoomState) -> Screen {
        let first = facts.doors.first?.id ?? "this month"
        return switch route.level {
        case 0: landing(state)
        case 1: door(route.door ?? first)
        default: item(route.item ?? "", in: route.door ?? first)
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
            .navWord: SlotContent(id: "purse.nav.bridge", kind: .text, payload: .navWord("Bridge")),
            .switcher: SlotContent(id: "purse.switcher", kind: .switcher,
                                   payload: .switcher(across: facts.switcher, vertical: [])),
            .needs: facts.needs.isEmpty ? nil
                : SlotContent(
                    id: ContentID("purse.needs.\(window)"),
                    kind: .text,
                    payload: .lines(facts.needs[window])
                ),
            .keystone: keystone,
            .caption: caption,
            .widget: widget.isEmpty ? nil : SlotContent(id: "purse.widget", kind: .widget, payload: .widget(widget)),
            .glyph: item.map { SlotContent(id: ContentID("purse.glyph.\($0.id)"), kind: .glyph,
                                           payload: .glyph($0, color: accent)) },
            .dial: doors.isEmpty ? nil : SlotContent(id: "purse.dial", kind: .dial, payload: .dial(doors)),
            .doorSummary: focused.flatMap { door in
                door.label == nil && door.lines.isEmpty ? nil
                    : SlotContent(id: ContentID("purse.summary.\(door.id)"), kind: .summary, payload: .summary(door))
            },
            .actionWord: action,
            .tess: nil,
        ])
    }

    // MARK: Level 1

    private func door(_ id: String) -> Screen {
        let doors = facts.doors
        let index = doors.firstIndex { $0.id == id }
        let door = index.map { doors[$0] }
        let page = facts.pages[id]
        let name = door?.name ?? "This month"
        func neighbour(_ step: Int) -> ShellRoute? {
            guard let index, doors.count > 1 else { return nil }
            return .door(Self.room, doors[(index + step + doors.count) % doors.count].id)
        }
        let line = page?.line ?? "Nothing here yet"
        let title = PageTitle(name: name, line: line, previous: neighbour(-1), next: neighbour(1))
        return Screen(layout: .door, slots: [
            .title: self.title,
            .navWord: SlotContent(id: "purse.nav.doors", kind: .text, payload: .navWord("Doors")),
            .doorTitle: SlotContent(id: ContentID("purse.door.\(id).title"), kind: .text, payload: .pageTitle(title)),
            .keystone: keystone,
            .caption: SlotContent(id: ContentID("purse.caption.door.\(id)"), kind: .text,
                                  payload: .lines([doorCaption(id)])),
            .page: SlotContent(id: ContentID("purse.door.\(id).page"), kind: .rows,
                               payload: .ranked(RankedPageData(rows: page?.rows ?? [], accent: accent))),
            .actionWord: doorAction(id, name),
            .tess: nil,
        ])
    }

    // MARK: Level 2

    private func item(_ itemID: String, in id: String) -> Screen {
        let rows = (facts.pages[id]?.rows ?? []).filter { facts.kinds[$0.id] != nil }
        let index = rows.firstIndex { $0.id == itemID }
        let kind = facts.kinds[itemID]
        func neighbour(_ step: Int) -> ShellRoute? {
            guard let index, rows.count > 1 else { return nil }
            return .item(Self.room, id, rows[(index + step + rows.count) % rows.count].id)
        }
        let title = PageTitle(name: kind?.name ?? "Nothing here", line: kind?.line ?? "", previous: neighbour(-1),
                              next: neighbour(1), isItem: true)
        let doorName = facts.doors.first { $0.id == id }?.name ?? "This month"
        let food = kind?.name.lowercased() ?? "spend"
        return Screen(layout: .door, slots: [
            .title: self.title,
            .navWord: SlotContent(id: "purse.nav.door", kind: .text, payload: .navWord(doorName)),
            .doorTitle: SlotContent(id: ContentID("purse.item.\(itemID).title"), kind: .text,
                                    payload: .pageTitle(title)),
            .keystone: keystone,
            .caption: SlotContent(id: ContentID("purse.caption.door.\(id)"), kind: .text,
                                  payload: .lines([doorCaption(id)])),
            .page: kind.map {
                SlotContent(id: ContentID("purse.item.\(itemID).page"), kind: .rows, payload: .item($0.page))
            },
            .actionWord: SlotContent(id: "purse.action", kind: .action, payload: .action([
                ShellStep(id: "log", verb: "Log", object: "a \(food) spend"),
                ShellStep(id: "ask", verb: "Ask", object: "Tess about \(kind?.name ?? "this")"),
            ], accent: accent)),
            .tess: nil,
        ])
    }

    /// Log where a door can log its thing, and Ask everywhere; Mine makes an index with Tess.
    private func doorAction(_ id: String, _ name: String) -> SlotContent {
        var steps: [ShellStep] = []
        switch id {
        case "this month", "kinds": steps.append(ShellStep(id: "log", verb: "Log", object: "a spend"))
        case "mine": steps.append(ShellStep(id: "make", verb: "Make", object: "an index with Tess"))
        default: break
        }
        steps.append(ShellStep(id: "ask", verb: "Ask", object: "Tess about \(name)"))
        return SlotContent(id: "purse.action", kind: .action, payload: .action(steps, accent: accent))
    }

    /// A door with no line on the chart says so, rather than naming one that isn't there.
    private func doorCaption(_ id: String) -> String {
        facts.categories.first { $0.id == id }?.indices.isEmpty == true ? "Nothing on the chart yet"
            : PursePages.caption(id)
    }

    // MARK: Shared by both levels (same ids: the chart, title, caption and action are not touched)

    private var title: SlotContent {
        SlotContent(id: "purse.title", kind: .text, payload: .title("Purse", accent: accent))
    }

    private var keystone: SlotContent {
        SlotContent(
            id: ContentID(Self.sceneKey),
            kind: .scene,
            payload: .scene(Self.sceneKey, label: "You are the stock")
        )
    }

    private var caption: SlotContent {
        SlotContent(id: "purse.caption", kind: .text, payload: .lines([facts.caption]))
    }

    private var action: SlotContent {
        SlotContent(id: "purse.action", kind: .action, payload: .action([
            ShellStep(id: "log", verb: "Log", object: "A spend"),
            ShellStep(id: "look", verb: "Look", object: "The month"),
            ShellStep(id: "plan", verb: "Plan", object: "This month"),
        ], accent: accent))
    }
}

// MARK: - The facts (one source for the scaffold landing and the shell)

extension PurseRoomContent.Facts {
    @MainActor
    static func load(model: AppModel, scheme _: ColorScheme) -> Self {
        let now = AppClock.now
        var facts = Self()
        facts.wall = wall(model: model, now: now)
        facts.categories = PurseBook(model: model, now: now).categories()
        facts.firstMonth = firstMonth(model: model, now: now)
        let month = now.formatted(Date.FormatStyle().locale(Locale(identifier: "en_US")).month(.wide))
        facts.switcher = [month, "This year", "Since \(facts.firstMonth)"]
        facts.needs = (0 ..< facts.switcher.count).map { needs(facts.wall, firstMonth: facts.firstMonth, window: $0) }
        facts.caption = caption(facts.wall)
        facts.widget = widget(facts.categories)
        facts.doors = doors(facts.categories)
        facts.pages = PursePages.load(model: model, now: now)
        facts.kinds = PursePages.kindPages(model: model, now: now, accent: LandingAccent.money)
        return facts
    }

    @MainActor
    static func wall(model: AppModel, now: Date) -> MoneyWall {
        let calendar = Calendar.current
        let ledger = SpendLedger(store: model.store, classes: model.classes)
        var spends: [SpendLedger.Entry] = []
        for back in 0 ..< 3 {
            guard let month = calendar.date(byAdding: .month, value: -back, to: now) else { continue }
            spends += ledger.entries(inMonthOf: month, calendar: calendar)
        }
        let monthCount = ledger.entries(inMonthOf: now, calendar: calendar).count
        let shown = spends.sorted { $0.spentAt > $1.spentAt }.map { entry in
            MoneyWall.Spend(category: entry.category, at: entry.spentAt,
                            isPrivate: ObjectPrivacy.isPrivateWord(entry.category, in: model.store))
        }
        let monthName = now.formatted(Date.FormatStyle().locale(Locale(identifier: "en_US")).month(.wide))
        let trend = MoneyTrend(store: model.store, classes: model.classes).compare(now: now, calendar: calendar)
        let sentence = trend.map { LandingSentences.money(nothingLate: false, due: nil, trend: $0.clause).text }
        return MoneyWall.build(spends: shown, monthCount: monthCount, monthName: monthName, trend: sentence)
    }

    @MainActor
    static func firstMonth(model: AppModel, now: Date) -> String {
        let first = model.classes[.spend].map { model.store.objects(of: $0) }?
            .compactMap { model.store.value("spentAt", of: $0)?.dateValue }.min() ?? now
        return first.formatted(Date.FormatStyle().locale(Locale(identifier: "en_US")).month(.wide))
    }

    /// The categories are the doors too (contract v2 §12): turning the dial turns the chart, and the other way round.
    static func doors(_ categories: [PurseCategory]) -> [DialDoor] {
        categories.map { item in
            DialDoor(id: item.id, name: item.name, color: item.indices.isEmpty ? Theme.Colors.ink : LandingAccent.money,
                     label: item.indices.isEmpty ? "Not set up yet" : "Indices",
                     lines: item.indices.isEmpty ? []
                         : ["\(item.indices.count) \(item.indices.count == 1 ? "index" : "indices")"]
                         + item.indices.prefix(2).map(\.name.capitalized))
        }
    }

    /// The chart in words, never a figure: "Heading down at this pace." / "Nothing yet".
    static func caption(_ wall: MoneyWall) -> String {
        wall.monthCount == 0 ? "Nothing yet" : "The dashed line is where this pace ends the month"
    }

    /// Two lines beside the switcher: the month in words, or that the longer views come next. Never a figure.
    static func needs(_ wall: MoneyWall, firstMonth: String, window: Int) -> [String] {
        switch window {
        case 1: return ["The year view comes next", "Twelve months, payday to payday"]
        case 2: return ["Since \(firstMonth) comes next", "Every month side by side"]
        default:
            guard wall.monthCount > 0 else { return ["Nothing yet", "Log a spend to start the line"] }
            let last = wall.lastCategory.map { "Last on \($0)" } ?? (wall.lastIsPrivate ? "Last spend private" : "")
            return [wall.monthCount == 1 ? "1 spend so far" : "\(wall.monthCount) spends so far", last]
        }
    }

    /// The widget (283): still yours, spent today, spent this month. Numbers count up; no red or green; no strike.
    static func widget(_ categories: [PurseCategory]) -> [WidgetItem] {
        guard let month = categories.first?.indices.first, let spend = categories.first?.indices.dropFirst().first,
              !month.isEmpty
        else {
            return [WidgetItem(id: "nothing", header: "This month", big: "Nothing yet", middle: "Log a spend",
                               small: "It starts the line", strikeable: false)]
        }
        let today = (spend.solid.last ?? 0) - (spend.solid.dropLast().last ?? 0)
        // "Still yours" needs money in to mean anything; with no inflow logged it steps aside.
        let hasIncome = (month.solid.max() ?? 0) > 0
        return [
            WidgetItem(id: "yours", header: "Still yours", big: figure(month.solid.last ?? 0), bigIsNumber: true,
                       middle: "in minus out this month", small: "The solid line", bigColor: LandingAccent.money,
                       strikeable: false),
            WidgetItem(id: "today", header: "Today", big: figure(today), bigIsNumber: true, middle: "spent today",
                       small: "Every spend a tick down", bigColor: LandingAccent.money, strikeable: false),
            WidgetItem(id: "month", header: "This month", big: figure(spend.solid.last ?? 0), bigIsNumber: true,
                       middle: "spent so far", small: "The dashed line is this pace", bigColor: LandingAccent.money,
                       strikeable: false),
        ].filter { hasIncome || $0.id != "yours" }
    }

    /// A whole figure with grouping, no symbol and no cents: "2,125".
    static func figure(_ value: Double) -> String {
        value.rounded().formatted(.number.precision(.fractionLength(0)).locale(Locale(identifier: "en_US")))
    }
}

/// The Purse opened through the standing shell (`-shellRoom purse` on the simulator). The dial and the chart share
/// the category (the navigator's dial focus); the chart's index is its keystone page.
struct PurseShellHost: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var navigator = ShellNavigator(root: .landing(PurseRoomContent.room))
    @State private var adding = false
    @State private var draft = ""

    var body: some View {
        let _ = model.revision
        let facts = PurseRoomContent.Facts.load(model: model, scheme: scheme)
        ShellView(room: PurseRoomContent(facts: facts), navigator: navigator, accent: LandingAccent.money,
                  act: handle)
            .environment(\.doorSummaryStyle, .meter)
            .environment(\.shellGlyphRoom, .purse)
            .environment(\.shellScene) { _ in
                AnyView(PurseIndexView(categories: facts.categories, category: navigator.binding(\.dialFocus),
                                       index: navigator.binding(\.keystonePage)))
            }
            .overlay {
                if navigator.route.level == 0 {
                    KeystoneHandover(kind: .purseDot, from: MoneyLandingView.lineEnd())
                }
            }
            .alert("Log a spend", isPresented: $adding) {
                TextField("12.40 lunch", text: $draft)
                    .keyboardType(.numbersAndPunctuation)
                Button("Log") { MoneyLandingView.logSpend(draft, model: model, reduceMotion: reduceMotion) }
                Button("Cancel", role: .cancel) {}
            }
        #if DEBUG
            .task { await navigator.walkForStills(room: PurseRoomContent.room) }
        #endif
    }

    private func handle(_ intent: ShellIntent) {
        switch intent {
        case .done, .notNow:
            break
        case .back:
            navigator.pop()
        case let .openDoor(id):
            navigator.push(.door(PurseRoomContent.room, id))
        case let .openItem(id):
            // An index row turns the chart to that index (the chart is the keystone, above the page).
            let parts = id.split(separator: ".")
            if id.hasPrefix("purse.index."), let index = parts.last.flatMap({ Int($0) }) {
                withTesseraAnimation(Theme.Motion.firm, reduceMotion: reduceMotion) {
                    navigator.binding(\.keystonePage).wrappedValue = index
                }
            }
        case let .action(id):
            switch id {
            case "look":
                withTesseraAnimation(Theme.Motion.firm, reduceMotion: reduceMotion) {
                    navigator.binding(\.dialFocus).wrappedValue = 0
                    navigator.binding(\.keystonePage).wrappedValue = 0
                    navigator.binding(\.switcherIndex).wrappedValue = 0
                }
            case "plan":
                TessVoice.shared.say("Plans for the month come with Bills")
            default:
                draft = ""
                adding = true
            }
        }
    }
}
