import SwiftUI
import TesseraCore

/// The Watch (Routines) as content for the standing shell (sheet 283 v5): level 0 is the landing, the same content as
/// `RoutinesWoodlandLandingPage` (both read `Facts`, the one source); level 1 is a grove's door page, the Door title
/// and a Page of its routines. The woodland is a scene keystone ("watch.woods") the host draws, so it is untouched
/// when a door opens. Private routines read "Private routine" everywhere. Pure: no views, no store reads.
struct WatchRoomContent: RoomContent {
    static let room = "watch"
    static let accent = RoomLight.first(.routines)
    /// Wine, for a thirsty tree (241 "needs care"); in the room, its second color.
    static var wine: Color {
        Color.inRoom(.second, light: 0x9A2541, dark: 0xEE8E9C)
    }

    /// Everything the Watch says, read once from the store; the scaffold landing and the shell both use it.
    struct Begin: Equatable {
        let id: UUID
        let name: String
        /// How long it usually takes; nil when nothing says.
        var minutes: Int?
    }

    struct Facts: Equatable {
        var woodland = RoutinesWoodlandFacts(trees: [])
        var entries: [WatchWords.Entry] = []
        var doors: [DialDoor] = []
        var widget: [WidgetItem] = []
        /// What the pages say about each routine.
        var items: [WatchPages.Item] = []
        /// Each door's ranked page.
        var pages: [String: WatchPages.Door] = [:]
        var paused = false
        var now = Date.now
        /// The meadow's five, chosen once a day when the room loads.
        var meadow = MeadowFacts()
        /// The tree named in the caption (the host's first tap); nil at rest.
        var selected: UUID?
        /// The routine Begin starts (sheet 329): the named tree's if it has steps, else the one to start with, else
        /// the first that has. Nil when none has steps or Routine mode is off.
        var begin: Begin?
        /// The one to start with now.
        var lead: UUID?
        /// The one small thing after days away, and whether it has steps to begin.
        var small: Begin?
        var smallHasSteps = false
        /// What takes the hint's place once he knows the meadow.
        var fact: String?

        var trees: [WoodlandTree] {
            woodland.trees
        }

        /// The order each door's rows stand in now.
        var rowOrder: [String: [UUID]] {
            pages.mapValues { $0.rows.compactMap { UUID(uuidString: $0.id) } }
        }

        /// The first of these that has steps, in this order: the named one, the one to start with, the rest.
        @MainActor
        static func beginTarget(model: AppModel, items: [WatchPages.Item], first: [UUID?]) -> Begin? {
            let book = RoutineSteps(store: model.store, classes: model.classes)
            let ordered = first.compactMap { id in items.first { $0.id == id } } + items
            for item in ordered {
                guard !item.isPrivate, let routine = model.store.object(id: item.id),
                      !book.steps(of: routine).isEmpty else { continue }
                return Begin(id: item.id, name: item.name, minutes: item.length)
            }
            return nil
        }

        /// The two needs lines for one part of the day; on the first day, how to start.
        func needs(_ time: WatchTime) -> [String] {
            if trees.isEmpty {
                return ["Plant your first one", "Say read after dinner"]
            }
            return WatchWords.needs(time, entries)
        }

        /// Whether the page already names it for this part of the day, so the foot can say how long instead.
        private func isNamed(_ id: UUID, _ time: WatchTime) -> Bool {
            selected == nil && WatchWords.next(time, entries)?.id == id
        }

        /// The caption: the tapped tree's name and state, else how to touch the woodland.
        var caption: [String] {
            trees.first { $0.id == selected }.map { RoutinesWoodlandFacts.caption(for: $0, selected: true) }
                ?? WatchWords.restCaption(hasTrees: !trees.isEmpty)
        }

        /// The one small thing the room opens with after days away; nil when nothing short fits now.
        var back: RoomBack? {
            guard let small, let minutes = small.minutes else { return nil }
            let step = smallHasSteps ? ShellStep(id: "begin.small", verb: "Begin", object: "just this", hold: true)
                : ShellStep(id: "water.small", verb: "Water", object: "just this")
            let item = items.first { $0.id == small.id }
            return RoomBack(id: small.id.uuidString, header: "It fits now", big: small.name,
                            middle: "About \(minutes) \(minutes == 1 ? "minute" : "minutes")",
                            small: item.map { WatchPages.about($0) ?? WatchPages.rhythm($0) } ?? "", step: step)
        }

        /// What the foot's Water waters (the named tree, the one to start with, the thirstiest, the first due).
        var waterTarget: WoodlandTree? {
            WatchWords.waterTarget(woodland, selected: selected ?? lead,
                                   later: Set(items.filter(\.isLater).map(\.id)))
        }

        /// The foot as data: Begin what the page names, or Water it when it has no steps; across, Plant and Pause (or
        /// Resume) today. Before the first routine there is only Plant.
        func steps(_ time: WatchTime) -> [ShellStep] {
            let plant = ShellStep(id: "plant", verb: "Plant", object: "a routine")
            guard !trees.isEmpty else { return [plant] }
            var steps: [ShellStep] = []
            if let begin {
                let length = begin.minutes.map { "\($0) \($0 == 1 ? "minute" : "minutes")" }
                steps.append(ShellStep(id: "begin", verb: "Begin",
                                       object: isNamed(begin.id, time) ? length ?? begin.name : begin.name,
                                       hold: true))
            }
            if let target = waterTarget {
                let water = ShellStep(id: "water", verb: "Water", object: target.name)
                // Begin leads only when it starts the same one.
                steps.insert(water, at: begin?.id == target.id ? steps.count : 0)
            }
            let pause = ShellStep(id: "pause", verb: paused ? "Resume" : "Pause", object: "today")
            // With today's all done there is nothing to start: a new one leads.
            return selected == nil && lead == nil ? [plant] + steps + [pause] : steps + [plant, pause]
        }

        /// What the pages say about each routine, read once.
        @MainActor
        static func items(_ woodland: RoutinesWoodlandFacts, front: RoutinesFront, model: AppModel,
                          now: Date, later: Set<UUID>) -> [WatchPages.Item]
        {
            let book = RestBook(store: model.store, classes: model.classes)
            return front.items.map { item in
                let tree = woodland.trees.first { $0.id == item.id }
                let pause = book.pause(of: item.id, on: now)
                return WatchPages.Item(
                    id: item.id, name: item.name, isPrivate: item.isPrivate,
                    grove: model.store.value("grove", of: item.record)?.stringValue ?? "body",
                    daily: item.daily, weekdays: item.weekdays, minute: item.usual?.startMinuteOfDay,
                    length: item.usual?.lengthMinutes,
                    lastRun: item.lastRun, doneAt: item.doneAt,
                    dueToday: tree?.dueToday ?? false,
                    thirsty: tree.map { $0.health.isWithering || $0.health.isBare } ?? false,
                    pausedUntil: pause.map { model.store.value("until", of: $0)?.dateValue ?? now },
                    days: item.runDays, pattern: item.pattern,
                    after: before(item, front: front, store: model.store),
                    isLater: later.contains(item.id) && item.doneAt == nil && tree?.dueToday == true
                )
            }
        }

        /// What it comes right after: what he chose, else what his own days show. A private one is never named.
        @MainActor
        private static func before(_ item: RoutinesFront.Item, front: RoutinesFront,
                                   store: ObjectStore) -> WatchPages.Before?
        {
            guard !item.isPrivate else { return nil }
            let chosen = store.linkedObjects("after", of: item.record).first.flatMap { front.item($0.id) }
            if chosen == nil, let cue = store.value("cue", of: item.record)?.stringValue, !cue.isEmpty {
                return WatchPages.Before(name: cue)
            }
            guard let other = chosen ?? item.pattern.follows.flatMap({ front.item($0.routine) }),
                  !other.isPrivate, other.id != item.id else { return nil }
            return WatchPages.Before(id: other.id, name: other.name, doneAt: other.doneAt,
                                     moments: other.pattern.moments)
        }

        /// The dial's doors in their meaning colours: Across the lake slate, the groves plum. Names only, no counts.
        static func doors(_ woodland: RoutinesWoodlandFacts, items: [WatchPages.Item], now: Date,
                          scheme: ColorScheme) -> [DialDoor]
        {
            let slate = scheme == .dark ? Color(hex: 0xA7BCD6) : Color(hex: 0x34506F)
            return woodland.doors.filter { WatchPages.doorIDs.contains($0.id) }.map { door in
                let color: Color = switch door.id {
                case "lake": slate
                default: WatchRoomContent.accent
                }
                return DialDoor(id: door.id, name: door.name, color: color,
                                lines: WatchPages.doorLines(door.id, items, now: now))
            }
        }

        /// The Watch's facts from the store (the same reads the scaffold landing made).
        @MainActor
        static func load(model: AppModel, scheme: ColorScheme, selected: UUID? = nil,
                         held: [String: [UUID]] = [:]) -> Self
        {
            let now = AppClock.now
            let front = RoutinesFront(model: model, now: now)
            let today = TesseraDay().today(now)
            let later = RoutinesNotNow.ids(on: today)
            let woodland = RoutinesWoodlandFacts(front: front, notNow: later)
            var facts = Self()
            facts.woodland = woodland
            let items = items(woodland, front: front, model: model, now: now, later: later)
            facts.items = items
            let lead = WatchPages.lead(items, now: now)
            facts.lead = lead?.id
            facts.entries = WatchPages.entries(items, now: now)
            facts.widget = WatchPages.widget(items, lead: lead, accent: WatchRoomContent.accent, now: now)
            facts.doors = doors(woodland, items: items, now: now, scheme: scheme)
            facts.pages = Dictionary(uniqueKeysWithValues: WatchPages.doorIDs.map {
                ($0, WatchPages.page($0, items: items, now: now, held: held[$0] ?? []))
            })
            facts.paused = WatchPause.isPaused(on: today)
            facts.now = now
            facts.selected = selected
            facts.begin = Tier1b
                .routineModeIsOn ? beginTarget(model: model, items: items.filter { !$0.isLater },
                                               first: [selected, lead?.id]) : nil
            facts.small = WatchPages.small(items, now: now).map {
                Begin(id: $0.id, name: $0.name, minutes: $0.length)
            }
            facts.smallHasSteps = Tier1b.routineModeIsOn && beginTarget(
                model: model, items: items.filter { $0.id == facts.small?.id }, first: []
            ) != nil
            facts.fact = WatchPages.fact(items, now: now)
            facts.meadow = MeadowFacts(items: facts.items, now: facts.now)
            return facts
        }
    }

    let facts: Facts

    func screen(for route: ShellRoute, state: RoomState) -> Screen {
        switch route.level {
        case 0: landing(state)
        case 1: door(route.door ?? "today")
        default: item(route.item ?? "", in: route.door ?? "today")
        }
    }

    // MARK: Level 0

    private func landing(_ state: RoomState) -> Screen {
        let time = WatchTime(rawValue: state.switcherIndex) ?? .evening
        let widget = facts.widget
        let item = widget.indices.contains(state.widgetIndex) ? widget[state.widgetIndex] : widget.first
        let doors = facts.doors
        let focused = doors.isEmpty ? nil : doors[((state.dialFocus % doors.count) + doors.count) % doors.count]
        return Screen(layout: .landing, slots: [
            .title: title,
            .navWord: SlotContent(id: "watch.nav.bridge", kind: .text, payload: .navWord("Bridge")),
            .switcher: SlotContent(id: "watch.switcher", kind: .switcher,
                                   payload: .switcher(across: WatchTime.allCases.map(\.word), vertical: [])),
            .needs: SlotContent(id: ContentID("watch.needs.\(time.rawValue)"), kind: .text,
                                payload: .lines(facts.needs(time))),
            .keystone: keystone,
            .caption: caption,
            .widget: widget.isEmpty ? nil : SlotContent(id: "watch.widget", kind: .widget, payload: .widget(widget)),
            .glyph: item.map { SlotContent(id: ContentID("watch.glyph.\($0.id)"), kind: .glyph,
                                           payload: .glyph($0, color: $0.bigColor ?? Self.accent)) },
            .dial: doors.isEmpty ? nil : SlotContent(id: "watch.dial", kind: .dial, payload: .dial(doors)),
            .doorSummary: focused.flatMap { door in
                door.label == nil && door.lines.isEmpty ? nil
                    : SlotContent(id: ContentID("watch.summary.\(door.id)"), kind: .summary, payload: .summary(door))
            },
            .actionWord: SlotContent(id: "watch.action", kind: .action,
                                     payload: .action(facts.steps(time), accent: Self.accent)),
            .tess: nil,
        ])
    }

    // MARK: Level 1

    private func door(_ id: String) -> Screen {
        let doors = facts.doors
        let index = doors.firstIndex { $0.id == id }
        let door = index.map { doors[$0] }
        let page = facts.pages[id]
        let name = door?.name ?? "Today"
        let color = door?.color ?? Self.accent
        func neighbour(_ step: Int) -> ShellRoute? {
            guard let index, doors.count > 1 else { return nil }
            return .door(Self.room, doors[(index + step + doors.count) % doors.count].id)
        }
        let title = PageTitle(name: name, line: page?.line ?? "Nothing planted here yet",
                              previous: neighbour(-1), next: neighbour(1))
        return Screen(layout: .door, slots: [
            .title: self.title,
            .navWord: SlotContent(id: "watch.nav.doors", kind: .text, payload: .navWord("Doors")),
            .doorTitle: SlotContent(id: ContentID("watch.door.\(id).title"), kind: .text, payload: .pageTitle(title)),
            .keystone: keystone,
            .caption: doorCaption(id),
            .page: SlotContent(id: ContentID("watch.door.\(id).page"), kind: .rows,
                               payload: .ranked(RankedPageData(rows: page?.rows ?? [], accent: color,
                                                               empty: page?.line ?? "Nothing planted here yet",
                                                               swipes: true, swipesLeft: true,
                                                               opensOn: page?.next))),
            .actionWord: doorAction(id, name),
            .tess: nil,
        ])
    }

    // MARK: Level 2

    private func item(_ itemID: String, in id: String) -> Screen {
        let rows = facts.pages[id]?.rows ?? []
        let item = facts.items.first { $0.id.uuidString == itemID }
        let index = rows.firstIndex { $0.id == itemID }
        func neighbour(_ step: Int) -> ShellRoute? {
            guard let index else { return nil }
            var next = index
            for _ in rows {
                next = (next + step + rows.count) % rows.count
                // A private routine has no page of its own here.
                if !rows[next].isPrivate {
                    break
                }
            }
            return next == index ? nil : .item(Self.room, id, rows[next].id)
        }
        let title = PageTitle(name: item?.name ?? "Nothing here", line: item.map(WatchPages.place) ?? "",
                              previous: neighbour(-1), next: neighbour(1), isItem: true)
        let doorName = facts.doors.first { $0.id == id }?.name ?? "Today"
        let data = item.map {
            WatchPages.itemPage($0, accent: Self.accent, now: facts.now)
        }
        return Screen(layout: .door, slots: [
            .title: self.title,
            .navWord: SlotContent(id: "watch.nav.door", kind: .text, payload: .navWord(doorName)),
            .doorTitle: SlotContent(id: ContentID("watch.item.\(itemID).title"), kind: .text,
                                    payload: .pageTitle(title)),
            .keystone: keystone,
            .caption: doorCaption(id),
            .page: data.map {
                SlotContent(id: ContentID("watch.item.\(itemID).page"), kind: .rows, payload: .item($0))
            },
            .actionWord: item.map {
                SlotContent(id: "watch.action", kind: .action,
                            payload: .action(WatchPages.steps($0), accent: Self.accent))
            },
            .tess: nil,
        ])
    }

    /// A tapped tree still names itself in the caption, then the door's own words come back.
    private func doorCaption(_ id: String) -> SlotContent {
        guard facts.selected == nil else { return caption }
        return SlotContent(id: ContentID("watch.caption.door.\(id)"), kind: .text,
                           payload: .lines([WatchPages.caption(id)]))
    }

    private func doorAction(_ id: String, _ name: String) -> SlotContent {
        let steps = [ShellStep(id: "plant", verb: "Plant", object: WatchPages.planted(id)),
                     ShellStep(id: "ask", verb: "Ask", object: "Tess about \(name)")]
        return SlotContent(id: "watch.action", kind: .action, payload: .action(steps, accent: Self.accent))
    }

    // MARK: Shared by both levels (same ids: the woodland, title, caption and foot are not touched)

    private var title: SlotContent {
        SlotContent(id: "watch.title", kind: .text, payload: .title("Watch", accent: Self.accent))
    }

    private var keystone: SlotContent {
        SlotContent(id: "watch.woods", kind: .scene, payload: .scene("watch.woods", label: "Your meadow"))
    }

    /// The caption's id follows the tapped tree, so naming a tree plays the caption's own move.
    private var caption: SlotContent {
        SlotContent(id: ContentID("watch.caption.\(facts.selected?.uuidString ?? "rest")"), kind: .text,
                    payload: facts.selected == nil && !facts.trees.isEmpty
                        ? .hint(RoomHint(MeadowFacts.hint, .meadowHold, fact: facts.fact)) : .lines(facts.caption))
    }
}

/// The Watch's foot actions, shared by the scaffold landing and the shell host. Water tends the routine for today;
/// Pause is a day marker on this phone only.
@MainActor
enum WatchActions {
    /// "Plant" plants a routine with its rhythm and grove, outside the training plan; returns the new routine's id.
    static func plant(_ draft: String, door: String? = nil, model: AppModel) -> UUID? {
        let title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        if looksLikeClaudeKey(title) {
            TessVoice.shared.say(claudeKeyLine)
            return nil
        }
        // A grove door plants into that grove, Across the lake plants weekly; elsewhere the name picks the grove.
        let grove = door.flatMap { ["body", "mind", "home"].contains($0) ? $0 : nil }
        let plant = PlantRoutine(name: title, cadence: door == "lake" ? "week" : nil, grove: grove)
        guard let made = try? model.engine.perform(plant, by: .user) else {
            TessVoice.shared.say("Didn't save that. Try again")
            return nil
        }
        model.touch()
        TessVoice.shared.say(plant.receipt(in: model.store, output: made.output) ?? "Planted",
                             undo: made.record, holds: .seconds(10))
        return made.output.id
    }

    /// Water: the routine is done for today, once, with a 10 s Undo. A second time changes nothing and says so.
    /// False when nothing was saved.
    @discardableResult
    static func water(_ id: UUID, name: String, model: AppModel) -> Bool {
        guard let result = try? model.engine.perform(TendRoutine(routine: id, at: AppClock.now), by: .user) else {
            TessVoice.shared.say("Didn't save that. Try again")
            return false
        }
        guard result.output else {
            TessVoice.shared.say("\(name) is done for today")
            return false
        }
        model.touch()
        TessVoice.shared.say("\(name), watered", undo: result.record, holds: .seconds(10))
        return true
    }

    /// Not now: it leaves today's list and stops being next, until tomorrow. Nothing is marked missed, and the 10 s
    /// Undo puts it back where it was (sheet 355).
    static func notNow(_ id: UUID, name: String, model: AppModel) {
        let now = AppClock.now
        let front = RoutinesFront(model: model, now: now)
        guard front.item(id)?.doneAt == nil else {
            TessVoice.shared.say("\(name) is done for today")
            return
        }
        let today = TesseraDay().today(now)
        RoutinesNotNow.set(id, on: today, hidden: true)
        model.touch()
        TessVoice.shared.say("\(name) can wait", holds: .seconds(10), takeBack: { [model] in
            RoutinesNotNow.set(id, on: today, hidden: false)
            model.touch()
        })
    }

    /// Pause (or resume) today, on this phone only, with a take-back.
    static func togglePause(model: AppModel) {
        let day = TesseraDay().today(AppClock.now)
        let was = WatchPause.isPaused(on: day)
        WatchPause.set(!was, on: day)
        model.touch()
        TessVoice.shared.say(was ? "Watch back on for today" : "Watch paused for today. Nothing is marked missed",
                             takeBack: { [model] in
                                 WatchPause.set(was, on: day)
                                 model.touch()
                             })
    }

    /// The woodland's hour, for its light.
    static func hour(_ now: Date) -> Double {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: now)
        return Double(parts.hour ?? 12) + Double(parts.minute ?? 0) / 60
    }
}

/// The Watch opened through the standing shell (`-shellRoom watch` on the simulator). The woodland is drawn through
/// `shellScene`; a first tap on a tree names it in the caption, a second opens it; holding waters it. Doors push their
/// grove's page, back pops (restoring every place).
struct WatchShellHost: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var navigator = ShellNavigator(root: .landing(WatchRoomContent.room))
    @State private var selected: UUID?
    @State private var waterRequest: WoodlandWaterRequest?
    @State private var opened: Opened?
    @State private var planting = false
    @State private var draft = ""
    @State private var handOver = WatchHandOver.Moment(kind: .bird, at: Date())
    @State private var routineCover: Opened?
    /// The open door's rows stay put until he opens a door again.
    @State private var held: [String: [UUID]] = [:]

    private struct Opened: Identifiable {
        let id: UUID
    }

    var body: some View {
        let _ = model.revision
        let facts = WatchRoomContent.Facts.load(model: model, scheme: scheme, selected: selected, held: held)
        ShellView(room: WatchRoomContent(facts: facts), navigator: navigator, accent: WatchRoomContent.accent,
                  act: { handle($0, facts) })
            .environment(\.shellScene) { _ in AnyView(woods(facts)) }
            // The woods span the phone (402 pt) in the shell too, as on the scaffold page.
            .environment(\.keystoneBleeds, true)
            .environment(\.doorSummaryStyle, .grow)
            .environment(\.shellGlyphRoom, .watch)
            .overlay { WatchHandOver(moment: handOver) }
            .onAppear {
                navigator.state.switcherIndex = WatchTime.current(AppClock.now).rawValue
                handOver = .init(kind: .bird, at: Date())
            }
            .onChange(of: navigator.state.widgetIndex) { _, index in
                handOver = .init(kind: index == 0 ? .bird : .petals, at: Date())
            }
            // The object page covers the room: the woods wait while it is up.
            .liveScope(opened == nil && routineCover == nil)
            .fullScreenCover(item: $routineCover) { RoutineModePage(routineID: $0.id) }
            .sheet(item: $opened) { item in
                NavigationStack { ObjectPage(route: .object(item.id)) }
            }
            .alert("Plant a routine", isPresented: $planting) {
                TextField("Read after Journal", text: $draft)
                Button("Plant") {
                    if let id = WatchActions.plant(draft, model: model) {
                        opened = Opened(id: id)
                    }
                    draft = ""
                }
                Button("Cancel", role: .cancel) {}
            }
        #if DEBUG
            .task { await walkForStills() }
        #endif
    }

    private func woods(_ facts: WatchRoomContent.Facts) -> some View {
        RoutinesWoodlandScene(trees: facts.trees, selected: selected, hour: WatchActions.hour(facts.now), tap: { id in
            if selected == id {
                opened = Opened(id: id)
            } else {
                withTesseraAnimation(Theme.Motion.snappy, reduceMotion: reduceMotion) { selected = id }
            }
        }, water: { id in
            WatchActions.water(id, name: facts.trees.first { $0.id == id }?.name ?? "It", model: model)
        }, waterRequest: waterRequest)
            .frame(width: LandingKeystone<EmptyView>.size.width, height: LandingKeystone<EmptyView>.size.height)
    }

    #if DEBUG
        /// `-shellDoor today` (simulator only, LaunchFlags): opens that grove 2 s after launch; `-shellBack` comes
        /// back.
        private func walkForStills() async {
            guard let door = LaunchFlags.value(after: "-shellDoor") else { return }
            try? await Task.sleep(for: .seconds(2))
            navigator.push(.door(WatchRoomContent.room, door))
            guard LaunchFlags.has("-shellBack") else { return }
            try? await Task.sleep(for: .seconds(3))
            navigator.pop()
        }
    #endif

    private func handle(_ intent: ShellIntent, _ facts: WatchRoomContent.Facts) {
        if case .openDoor = intent {
            held = [:]
        } else if held.isEmpty, navigator.route.level > 0 {
            held = facts.rowOrder
        }
        switch intent {
        case .done:
            break
        case let .notNow(id):
            if let uuid = UUID(uuidString: id) {
                WatchActions.notNow(uuid, name: facts.trees.first { $0.id == uuid }?.name ?? "It", model: model)
            }
        case .back:
            navigator.pop()
        case let .openDoor(id):
            navigator.push(.door(WatchRoomContent.room, id))
        case let .openItem(id):
            if id.hasPrefix("swiped:"), let uuid = UUID(uuidString: String(id.dropFirst("swiped:".count))) {
                WatchActions.water(uuid, name: facts.trees.first { $0.id == uuid }?.name ?? "It", model: model)
            } else if let uuid = UUID(uuidString: id) {
                opened = Opened(id: uuid)
            } else {
                navigator.push(.door(WatchRoomContent.room, "today"))
            }
        case .action("water"):
            if let target = facts.waterTarget {
                waterRequest = WoodlandWaterRequest(id: target.id, at: Date())
                WatchActions.water(target.id, name: target.name, model: model)
            }
        case .action("begin"):
            if let begin = facts.begin {
                routineCover = Opened(id: begin.id)
            }
        case .action("pause"):
            WatchActions.togglePause(model: model)
        case .action:
            draft = ""
            planting = true
        }
    }
}
