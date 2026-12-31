import SwiftUI
import TesseraCore

/// The Purse as content for the standing shell (sheet 283 v5), and the one source of the Purse landing's words:
/// `MoneyLandingView` (the scaffold) reads the same `Facts`. Level 0 is the landing; level 1 a category's page (the
/// first door, This month). Amounts show on the pages as "about"; a walled kind reads "Private spend" with none.
/// Money stays here: nothing reaches Home, a widget or a log.
/// No views, and no store reads but the pages', each made when it is first opened (`PurseShelf`).
struct PurseRoomContent: RoomContent {
    static let room = "purse"
    static let sceneKey = "purse.chart"

    struct Facts: Equatable {
        var wall = MoneyWall()
        var categories: [PurseCategory] = []
        var switcher: [String] = []
        var firstMonth = ""
        /// The earlier bill the title asks about; the foot's first word settles it.
        var asked: ShellStep?
        /// The one small thing after days away.
        var back: RoomBack?
        /// The needs for each switcher word, in `switcher` order.
        var needs: [[String]] = []
        var caption = "Nothing yet"
        /// The month's line, for the keystone.
        var line = PurseLineFacts()
        var widget: [WidgetItem] = []
        var doors: [DialDoor] = []
        /// Each door's ranked page, and each row's own, made when first opened.
        var shelf = PurseShelf()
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
        let page = facts.shelf.door(id)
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
                               payload: .ranked(RankedPageData(rows: page?.rows ?? [], accent: accent,
                                                               swipes: id == "bills", swipeName: "Paid",
                                                               opensOn: page?.opensOn))),
            .actionWord: doorAction(id, name),
            .tess: nil,
        ])
    }

    // MARK: Level 2

    private func item(_ itemID: String, in id: String) -> Screen {
        let rows = (facts.shelf.door(id)?.rows ?? []).filter { facts.shelf.kind($0.id) != nil }
        let index = rows.firstIndex { $0.id == itemID }
        let kind = facts.shelf.kind(itemID)
        func neighbour(_ step: Int) -> ShellRoute? {
            guard let index, rows.count > 1 else { return nil }
            return .item(Self.room, id, rows[(index + step + rows.count) % rows.count].id)
        }
        let title = PageTitle(name: kind?.name ?? "Nothing here", line: kind?.line ?? "", previous: neighbour(-1),
                              next: neighbour(1), isItem: true)
        let doorName = facts.doors.first { $0.id == id }?.name ?? "This month"
        let steps = kind.flatMap { $0.steps.isEmpty ? nil : $0.steps } ?? [
            ShellStep(id: "log", verb: "Log", object: "a \(kind?.name.lowercased() ?? "new") spend"),
            ShellStep(id: "ask", verb: "Ask", object: "Tess about \(kind?.name ?? "this")"),
        ]
        return Screen(layout: .door, slots: [
            .title: self.title,
            .navWord: SlotContent(id: "purse.nav.door", kind: .text, payload: .navWord(doorName)),
            .doorTitle: SlotContent(id: ContentID("purse.item.\(itemID).title"), kind: .text,
                                    payload: .pageTitle(title)),
            .keystone: keystone,
            .caption: SlotContent(id: ContentID("purse.caption.item.\(itemID)"), kind: .text,
                                  payload: .lines([PursePages.caption(item: itemID)])),
            .page: kind.map {
                SlotContent(id: ContentID("purse.item.\(itemID).page"), kind: .rows, payload: .item($0.page))
            },
            .actionWord: SlotContent(id: "purse.action", kind: .action, payload: .action(steps, accent: accent)),
            .tess: nil,
        ])
    }

    /// Each door's first word fills it; Ask is everywhere.
    private func doorAction(_ id: String, _ name: String) -> SlotContent {
        var steps: [ShellStep] = []
        switch id {
        case "this month", "kinds": steps.append(ShellStep(id: "log", verb: "Log", object: "a spend"))
        case "bills": steps.append(ShellStep(id: "bill", verb: "Add", object: "a bill"))
        case "saving": steps.append(ShellStep(id: "saving", verb: "Save", object: "for something"))
        case "debts": steps.append(ShellStep(id: "debt", verb: "Add", object: "what you owe"))
        case "mine": steps.append(ShellStep(id: "index", verb: "Follow", object: "something"))
        default: break
        }
        steps.append(ShellStep(id: "ask", verb: "Ask", object: "Tess about \(name)"))
        return SlotContent(id: "purse.action", kind: .action, payload: .action(steps, accent: accent))
    }

    private func doorCaption(_ id: String) -> String {
        PursePages.caption(id)
    }

    // MARK: Shared by both levels (same ids: the chart, title, caption and action are not touched)

    private var title: SlotContent {
        SlotContent(id: "purse.title", kind: .text, payload: .title("Purse", accent: accent))
    }

    private var keystone: SlotContent {
        SlotContent(
            id: ContentID(Self.sceneKey),
            kind: .scene,
            payload: .scene(Self.sceneKey, label: "Money this month")
        )
    }

    private var caption: SlotContent {
        SlotContent(id: "purse.caption", kind: .text, payload: facts.line.hasLine
            ? .hint(RoomHint(facts.caption, .purseSpend, .purseRead, fact: facts.wall.trend))
            : .lines([facts.caption]))
    }

    private var action: SlotContent {
        SlotContent(id: "purse.action", kind: .action, payload: .action((facts.asked.map { [$0] } ?? []) + [
            ShellStep(id: "log", verb: "Log", object: facts.line.hasLine ? "A spend" : "Your pay"),
            ShellStep(id: "bill", verb: "Add", object: "A bill"),
            ShellStep(id: "look", verb: "Look", object: "The month"),
        ], accent: accent))
    }
}

// MARK: - The facts (one source for the scaffold landing and the shell)

extension PurseRoomContent {
    /// What the Purse's facts rest on: the same moment gives the same facts. A tap inside the room makes the shell ask
    /// for them again, and most taps change nothing.
    struct Moment: Equatable {
        /// Whose data it is: his own and the sample data are two contexts. Held, not only named by its address, which a
        /// later one could be given once this one is gone.
        private struct Owner: Equatable {
            let context: TesseraContext

            static func == (lhs: Self, rhs: Self) -> Bool {
                lhs.context === rhs.context
            }
        }

        private let owner: Owner
        private let written: [Int]
        /// The shell's own step: the minute, and the hour his day turns over.
        private let minute: Int
        private let dayStarts: Int
        private let calendar: Calendar
        private let accent: Color
        private let isDark: Bool

        /// It reads the model and the look as a load does, so the shell still hears of a change to either.
        @MainActor
        init(model: AppModel, scheme: ColorScheme) {
            owner = Owner(context: model.store.context)
            written = [model.revision, model.store.revision, model.store.context.revision, model.classes.count]
            minute = Int((AppClock.now.timeIntervalSinceReferenceDate / 60).rounded(.down))
            dayStarts = TesseraDay.startHour
            calendar = .current
            accent = LandingAccent.money
            isDark = scheme == .dark
        }
    }
}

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
        let plan = MoneyPlan(store: model.store, classes: model.classes, now: now, calendar: .current)
        let ahead = PurseAhead(plan: plan)
        facts.needs = (0 ..< facts.switcher.count).map { ahead.needs(window: $0, wall: facts.wall) }
        if case let .late(due)? = ahead.next() {
            facts.asked = ShellStep(id: "paid:\(due.id.uuidString)", verb: "Paid", object: due.name)
        }
        facts.line = PurseLineFacts(line: plan.line(), now: now)
        facts.caption = facts.line.hasLine ? PurseLineFacts.hint : "Your line shows how the month closes"
        facts.back = ahead.back()
        facts.widget = ahead.widget()
        facts.doors = doors(facts.categories, ahead: ahead, kinds: facts.wall.top)
        facts.shelf = PurseShelf(plan: plan, accent: LandingAccent.money)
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
    @MainActor
    static func doors(_ categories: [PurseCategory], ahead: PurseAhead, kinds: [String]) -> [DialDoor] {
        categories.map { item in
            let (label, lines) = ahead.summary(item.id, kinds: kinds)
            return DialDoor(
                id: item.id,
                name: item.name,
                color: LandingAccent.money,
                label: label,
                needsLabel: label != nil,
                lines: lines
            )
        }
    }

    /// With no bill and no regular pay ahead: how many spends, and the last one. Never a figure.
    static func needs(_ wall: MoneyWall) -> [String] {
        guard wall.monthCount > 0 else { return ["Log your pay to start"] }
        let last = wall.lastCategory.map { "Last on \($0)" } ?? (wall.lastIsPrivate ? "Last spend private" : "")
        return [wall.monthCount == 1 ? "1 spend so far" : "\(wall.monthCount) spends so far", last]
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
            default:
                draft = ""
                adding = true
            }
        }
    }
}
