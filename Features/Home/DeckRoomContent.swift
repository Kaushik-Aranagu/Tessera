import SwiftUI
import TesseraCore

/// Deck (Training) as content for the standing shell (sheet 283 v5): level 0 is the landing, the same content as
/// `TrainingWallLanding` (both read `TrainingWallFacts` and `TrainingDeckFacts`, and the words and foot below);
/// level 1 is a door page: the Door title and a Page of that door's ranked rows (sheet 284); level 2 is an item page:
/// the Item title, Facts and a Body drawn by the item's kind (sets for a lift, siblings for the rest). The keystone is
/// tonight's loaded bar (sheet 407), drawn by the host through `shellScene`; its id is the same at every level, so
/// opening a door never touches it. Private routines read "Private workout" and never reach the bar, the switcher or a
/// page. Pure: no views, no store reads.
struct DeckRoomContent: RoomContent {
    static let room = "deck"
    static let title = "Deck"
    static let boardKey = "deck.board"
    static let boardLabel = "Tonight's bar"
    static let caption = ["Up and down for weight, across for the next lift"]
    static let firstDoor = "today"

    struct Facts: Equatable {
        var wall: TrainingWallFacts
        var deck: TrainingDeckFacts
        /// The rows of each door's page, by door id (the pre-284 rows; the shell draws `pages`).
        var rows: [String: [ShellRow]] = [:]
        /// Sheet 284: each door's ranked page and each lift's item page.
        var pages = DeckPages()
        /// The ready workout "Try today" put in today's place, while it can still be taken back.
        var tried: String?
        /// What Tess says about today when he touches her here.
        var tessLine: String?
        /// Where he trains, the third word at Today's foot.
        var place = TrainingPlace.gym
        /// What is on the bar.
        var bar = DeckBarFacts()
        /// Ten minutes of today's workout, for the day he comes back; nil with a workout running or none ever done.
        var short: ShortWorkout?

        /// The room opens with this after days away (sheet 417): "Just the bench", three sets, Start.
        var back: RoomBack? {
            short.map { short in
                let sets = SpokenTime.number(short.sets)
                return RoomBack(
                    id: TrainingWallTarget.exercise(short.exercise).id, header: "Where you left it", big: short.name,
                    middle: "\(sets.prefix(1).uppercased())\(sets.dropFirst()) \(short.sets == 1 ? "set" : "sets"), "
                        + "about \(HouseTime.minutes(short.minutes))",
                    small: "It counts as today's workout",
                    step: ShellStep(id: "startShort", verb: "Start", object: "just this", hold: true)
                )
            }
        }

        /// What takes the bar's hint's place once he knows it: the first lift that opens heavier than last time.
        var raised: String? {
            guard let lift = bar.lifts.first(where: { lift in
                lift.last.map { (lift.planned ?? 0) > $0 + 0.001 } ?? false
            }), let planned = lift.planned, let last = lift.last else { return nil }
            let unit = lift.read(in: bar.shown)
            let more = DeckBarWords.value(planned, unit: lift.unit, shown: unit)
                - DeckBarWords.value(last, unit: lift.unit, shown: unit)
            return "\(lift.name) goes up \(PlateLoad.number(more)) \(unit.symbol) today"
        }
    }

    let facts: Facts
    var accent: Color = Theme.Colors.Accent.training

    func screen(for route: ShellRoute, state: RoomState) -> Screen {
        switch route.level {
        case 0: landing(state)
        case 1: door(route.door ?? Self.firstDoor)
        default: item(door: route.door ?? Self.firstDoor, id: route.item ?? "")
        }
    }

    // MARK: Level 0

    private func landing(_ state: RoomState) -> Screen {
        let widget = facts.deck.widget
        let item = widget.indices.contains(state.widgetIndex) ? widget[state.widgetIndex] : widget.first
        let doors = facts.wall.doors
        let focused = doors.isEmpty ? nil : doors[((state.dialFocus % doors.count) + doors.count) % doors.count]
        let needs = facts.deck.needs.indices.contains(state.switcherIndex) ? facts.deck.needs[state.switcherIndex] : []
        return Screen(layout: .landing, slots: [
            .title: title,
            .navWord: SlotContent(id: "deck.nav.bridge", kind: .text, payload: .navWord("Bridge")),
            .switcher: SlotContent(id: "deck.switcher", kind: .switcher,
                                   payload: .switcher(across: TrainingDeckFacts.across,
                                                      vertical: facts.deck.routineWords)),
            .needs: needs.isEmpty ? nil
                : SlotContent(id: ContentID("deck.needs.\(state.switcherIndex)"), kind: .text, payload: .lines(needs)),
            .keystone: keystone,
            .caption: caption,
            .widget: widget.isEmpty ? nil : SlotContent(id: "deck.widget", kind: .widget, payload: .widget(widget)),
            .glyph: item.map { SlotContent(id: ContentID("deck.glyph.\($0.id)"), kind: .glyph,
                                           payload: .glyph(Self.glyphWords($0), color: accent)) },
            .dial: doors.isEmpty ? nil : SlotContent(id: "deck.dial", kind: .dial, payload: .dial(doors)),
            .doorSummary: focused.flatMap { door in
                door.label == nil && door.lines.isEmpty ? nil
                    : SlotContent(id: ContentID("deck.summary.\(door.id)"), kind: .summary, payload: .summary(door))
            },
            .actionWord: action,
            .tess: nil,
        ])
    }

    // MARK: Level 1

    private func door(_ id: String) -> Screen {
        let doors = facts.wall.doors
        let door = doors.first { $0.id == id }
        let page = facts.pages.doors[id]
        let rows = page?.rows ?? []
        let line = page?.line ?? door?.label ?? door?.lines.first ?? (rows.isEmpty ? "Nothing here yet" : "")
        let place = doors.firstIndex { $0.id == id }
        let previous = place.flatMap { doors.count > 1 ? ($0 + doors.count - 1) % doors.count : nil }
        let next = place.flatMap { doors.count > 1 ? ($0 + 1) % doors.count : nil }
        let title = PageTitle(
            name: door?.name ?? "Today", line: line,
            previous: previous.map { .door(Self.room, doors[$0].id) },
            next: next.map { .door(Self.room, doors[$0].id) },
            previousFocus: previous, nextFocus: next
        )
        return Screen(layout: .door, slots: [
            .title: self.title,
            .navWord: SlotContent(id: "deck.nav.doors", kind: .text, payload: .navWord("Doors")),
            .doorTitle: SlotContent(id: ContentID("deck.door.\(id).title"), kind: .text, payload: .pageTitle(title)),
            .keystone: keystone,
            .caption: doorCaption(id),
            .page: SlotContent(id: ContentID("deck.door.\(id).page"), kind: .rows,
                               payload: .ranked(RankedPageData(rows: rows, accent: accent,
                                                               moreID: DeckPages.moreID(id)))),
            .actionWord: doorFoot(id, name: door?.name ?? "Today"),
            .tess: nil,
        ])
    }

    // MARK: Level 2

    private func item(door id: String, id itemID: String) -> Screen {
        let doors = facts.wall.doors
        let door = doors.first { $0.id == id }
        let rows = facts.pages.doors[id]?.rows ?? []
        let place = rows.firstIndex { $0.id == itemID }
        let row = place.map { rows[$0] }
        let previous = place.flatMap { rows.count > 1 ? ($0 + rows.count - 1) % rows.count : nil }
        let next = place.flatMap { rows.count > 1 ? ($0 + 1) % rows.count : nil }
        var name = row?.title ?? "Nothing here"
        var line = row?.sub ?? ""
        var shownFacts: [ItemFact] = []
        var start: String?
        var body = ItemBody.siblings(SiblingsBody.make(rows: rows, current: itemID))
        if row?.isPrivate != true, let lift = facts.pages.items[DeckPages.itemKey(itemID)] {
            // A lift opened by name (Tess, the board) has a page even when this door doesn't list it.
            name = lift.title
            line = lift.line
            shownFacts = lift.facts
            body = .sets(lift.sets)
            start = lift.start.isEmpty ? nil : lift.start
        } else if let row, !row.isPrivate, let place {
            shownFacts = Self.plainFacts(row, index: place, count: rows.count, door: door?.name ?? "", doorID: id)
        }
        let title = PageTitle(
            name: name, line: line,
            previous: previous.map { .item(Self.room, id, rows[$0].id) },
            next: next.map { .item(Self.room, id, rows[$0].id) }, isItem: true
        )
        return Screen(layout: .door, slots: [
            .title: self.title,
            .navWord: SlotContent(id: ContentID("deck.nav.door.\(id)"), kind: .text,
                                  payload: .navWord(door?.name ?? "Today")),
            .doorTitle: SlotContent(id: ContentID("deck.item.\(id).\(itemID).title"), kind: .text,
                                    payload: .pageTitle(title)),
            .keystone: keystone,
            .caption: doorCaption(id),
            .page: SlotContent(id: ContentID("deck.item.\(id).\(itemID).page"), kind: .rows,
                               payload: .item(ItemPageData(facts: shownFacts, body: body, accent: accent))),
            .actionWord: itemFoot(name: name, start: start, isPrivate: row?.isPrivate ?? false,
                                  opens: !itemID.hasPrefix("muscle#")),
            .tess: nil,
        ])
    }

    /// Each door's own keystone hint (sheet 284): the caption eases to the new door's words when the Door title turns.
    static let doorCaptions = [
        "today": "Slide across the bar for the next lift",
        "week": "Up and down on the bar changes tonight's weight",
        "muscles": "A helping muscle counts half a set",
        "library": "Tap the bar to open its lift",
        "bests": "Weight and reps together make a best",
        "plan": "A weight picked on the bar is for next time only",
    ]

    private func doorCaption(_ door: String) -> SlotContent {
        let text = Self.doorCaptions[door] ?? Self.caption[0]
        return SlotContent(id: ContentID("deck.caption.\(door)"), kind: .text, payload: .lines([text]))
    }

    /// The foot at level 1: Add to the door, Ask Tess about it. The id is the same for every door, so the verb stays
    /// put and only the object eases over as the door turns.
    /// Today also takes back a workout he only tried, and says where he trains (a tap turns it to the other place).
    private func doorFoot(_ id: String, name: String) -> SlotContent {
        // A best is made by logging a set, so Bests logs a workout until it has a page to add to (sheet 405).
        let first = id == "bests" || id == "muscles" ? ShellStep(id: "log", verb: "Log", object: "a workout")
            : ShellStep(id: "add", verb: "Add", object: "to \(name)")
        var steps = [first,
                     ShellStep(id: "ask", verb: "Ask", object: "Tess about \(name)")]
        if id == Self.firstDoor {
            steps.append(ShellStep(
                id: "place",
                verb: "Train",
                object: "at \(facts.place == .gym ? "the gym" : "home")"
            ))
            if let tried = facts.tried {
                steps.insert(ShellStep(id: "undoTry", verb: "Undo", object: tried), at: 1)
            }
        }
        return SlotContent(id: "deck.action.door", kind: .action, payload: .action(steps, accent: accent))
    }

    /// The foot at level 2: a lift starts its first set (hold) or swaps; any other row opens or asks. A private item
    /// only asks. Two lifts share one id, so only the object eases; lift to row changes the verbs.
    private func itemFoot(name: String, start: String?, isPrivate: Bool, opens: Bool) -> SlotContent {
        if let start {
            return SlotContent(id: "deck.action.lift", kind: .action, payload: .action([
                ShellStep(id: "start", verb: "Start", object: start, hold: true),
                ShellStep(id: "swap", verb: "Swap", object: "for dumbbells"),
            ], accent: accent))
        }
        var steps = isPrivate || !opens ? [] : [ShellStep(id: "open", verb: "Open", object: name)]
        steps.append(ShellStep(id: "ask", verb: "Ask", object: "Tess about \(isPrivate ? "this" : name)"))
        return SlotContent(id: "deck.action.row", kind: .action, payload: .action(steps, accent: accent))
    }

    /// The facts of a row with no page of its own yet: its value, where it ranks in the door.
    static func plainFacts(_ row: LevelRow, index: Int, count: Int, door: String, doorID: String) -> [ItemFact] {
        var facts: [ItemFact] = []
        if !row.value.isEmpty {
            let label = ["today": "Opens at", "library": "Best", "bests": "Best", "plan": "Takes",
                         "muscles": "Done"][doorID] ?? "Value"
            facts.append(ItemFact(number: row.value, unit: row.unit, label: label, about: doorID == "plan"))
        }
        facts.append(ItemFact(number: "\(index + 1)", unit: "of \(count)", label: door))
        return facts
    }

    // MARK: Shared by both levels (same ids: the keystone, title, caption and action are not touched)

    private var title: SlotContent {
        SlotContent(id: "deck.title", kind: .text, payload: .title(Self.title, accent: accent))
    }

    private var keystone: SlotContent {
        SlotContent(id: "deck.keystone", kind: .scene, payload: .scene(Self.boardKey, label: Self.boardLabel))
    }

    private var caption: SlotContent {
        SlotContent(id: "deck.caption", kind: .text,
                    payload: .hint(RoomHint(Self.caption[0], .deckWeight, .deckLift, fact: facts.raised)))
    }

    private var action: SlotContent? {
        let steps = facts.wall.footSteps
        return steps.isEmpty ? nil
            : SlotContent(id: "deck.action", kind: .action, payload: .action(steps, accent: accent))
    }

    /// Deck's glyph is the board's ticks (283): the library picks by words, and "Tonight" or a routine like
    /// "Lower body" would draw a moon, so today's item is picked as the week's sessions. Yesterday keeps its words.
    static func glyphWords(_ item: WidgetItem) -> WidgetItem {
        guard item.id == "today" || item.id == "week" else { return item }
        return WidgetItem(id: item.id, header: "This week", big: "", middle: "")
    }
}

// MARK: - The foot, as data (one source for the scaffold and the shell)

extension TrainingWallFacts {
    /// The foot's steps: the first runs on tap (a start needs the 500 ms hold), the rest are reached by swiping
    /// across. Ready: Start, Log, Rest. Running: Pick up, Log. Rest day: Log a walk, Start the next routine, Log.
    /// Nothing planned: Pick a routine. Done: none.
    var footSteps: [ShellStep] {
        guard let foot = action else { return [] }
        let log = ShellStep(id: "log", verb: "Log", object: "This week")
        switch day {
        case .ready:
            return [ShellStep(id: "start", verb: foot.verb, object: foot.object, hold: true), log,
                    ShellStep(id: "rest", verb: "Rest", object: "Today")]
        case .running:
            return [ShellStep(id: "pickUp", verb: foot.verb, object: foot.object), log]
        case .rest:
            var steps = [ShellStep(id: "walk", verb: foot.verb, object: foot.object)]
            if let next = restOption {
                steps.append(ShellStep(id: "startNext", verb: "Start", object: next, hold: true))
            }
            steps.append(log)
            return steps
        case .nothing:
            return [ShellStep(id: "library", verb: foot.verb, object: foot.object)]
        case .done:
            return []
        }
    }

    /// VoiceOver's hint for the foot's first step.
    static func footHint(_ id: String) -> String {
        switch id {
        case "start": "Hold to start the workout"
        case "pickUp": "Opens the workout"
        case "walk": "Logs a walk"
        case "library": "Opens the library"
        default: ""
        }
    }
}

/// What Deck's taps do, for the scaffold and the shell alike: doors, wall and page rows, widget items and the foot's
/// steps. `goTo` is how the caller shows a page (a push, a cover).
@MainActor
struct DeckActions {
    let model: AppModel
    var reduceMotion = false
    /// Called once a step has started or picked up the workout (the model has set `isWorkoutPresented`). The shell
    /// host passes the environment's `shellOpenWorkout`, so whoever owns the root cover can raise the live workout
    /// over the shell; nil (the scaffold) leaves it to the app root, as before.
    var openWorkout: (@MainActor () -> Void)?
    let goTo: (TrainingGo) -> Void

    private var logOrPage: TrainingGo {
        LogSwitch.isOn ? .log : .page
    }

    /// A door's own page outside the shell (the scaffold opens these straight from the dial).
    func door(_ id: String) {
        switch id {
        case "today": goTo(.page)
        case "week": goTo(logOrPage)
        case "library": goTo(.library)
        case "plan":
            if let plan = model.plan {
                goTo(.route(.routines(plan.id)))
            } else if let planClass = model.classDef(.plan) {
                goTo(.route(.classDef(planClass.id)))
            }
        default: goTo(.stats)
        }
    }

    /// A widget item, a wall word or a page row.
    func item(_ id: String) {
        switch TrainingWallTarget(id: id) {
        case let .exercise(uuid): goTo(.route(.classDef(uuid)))
        case let .routine(uuid): goTo(.route(.object(uuid)))
        case nil:
            if id == "today" || id.hasPrefix("page") {
                goTo(.page)
            } else if id.hasPrefix("best:"), let uuid = UUID(uuidString: String(id.dropFirst(5))) {
                goTo(.route(.classDef(uuid)))
            } else {
                goTo(logOrPage)
            }
        }
    }

    /// The foot's steps that bring up the live workout.
    static func opensWorkout(_ id: String) -> Bool {
        ["start", "pickUp", "startNext", "startShort"].contains(id)
    }

    /// One of the foot's steps, by id.
    func step(_ id: String) {
        defer {
            if Self.opensWorkout(id), model.isWorkoutPresented {
                openWorkout?()
            }
        }
        switch id {
        case "start": start()
        case "pickUp": model.isWorkoutPresented = true
        case "log": goTo(logOrPage)
        case "rest":
            // Nothing is written: the plan keeps its day; Tess only says so.
            TessVoice.shared.say("Rest it is. Nothing logged, the plan keeps its day")
        case "walk": TessVoice.shared.say("I can't keep walks yet")
        case "startNext": startNext()
        case "startShort": startShort()
        case "library": goTo(.library)
        case "undoTry": model.undoTryToday()
        case "place": TrainingPlace.set(TrainingPlace.current() == .gym ? .home : .gym)
        default: break
        }
    }

    /// Tonight's weight for a lift, picked on the bar: for the next workout only, with a 10 s Undo. False when it
    /// didn't save.
    func pick(_ lift: DeckBarLift, weight: Double) -> Bool {
        let action = PickTonightWeight(item: lift.id, weight: lift.unit.toKilograms(weight))
        guard let result = try? model.engine.perform(action, by: .user) else {
            TessVoice.shared.say("Didn't save that. Try again")
            return false
        }
        // The lifts are the same, so the day keeps its name.
        model.touch(naming: false)
        let unit = lift.read(in: Format.unit)
        let shown = DeckBarWords.value(weight, unit: lift.unit, shown: unit)
        TessVoice.shared.say(DeckBarWords.changed(lift.name, to: shown, unit: unit), undo: result.record,
                             holds: .seconds(10))
        return true
    }

    /// He turned the unit on the bar (sheet 426): "Weights are in" follows, and the page's own weights roll over.
    /// Nothing about a lift is written.
    func showWeights(in unit: MassUnit) {
        UnitTurnPage.begin()
        AppModel.showWeights(in: unit)
        let before = model.revision
        model.chooseUnit(unit.symbol, for: .weight)
        if model.revision == before {
            // A throwaway store keeps no settings, but the page still has to turn.
            model.touch(naming: false)
        }
    }

    /// The same start the Training page does: running picks up, tonight's workout starts, else the routine.
    private func start() {
        model.workoutRisesFromLane = false
        if model.session != nil {
            model.isWorkoutPresented = true
        } else if let workout = model.tonightWorkout() {
            model.startWorkout(workout)
        } else if let routine = model.triedRoutine() ?? model.todaysRoutine() {
            model.startRoutine(routine)
        }
    }

    /// A rest day's other step: the next routine anyway.
    private func startNext() {
        guard let plan = model.plan, let next = model.ledger.nextRoutine(in: plan, now: AppClock.now) else { return }
        model.workoutRisesFromLane = false
        withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) { model.startRoutine(next) }
    }

    /// One lift of today's workout, on the day he comes back.
    private func startShort() {
        let now = AppClock.now
        guard model.session == nil, let short = model.ledger.shortWorkout(plan: model.plan, now: now),
              let workout = try? model.engine.perform(StartShortWorkout(short, time: now), by: .user).output
        else { return }
        model.workoutRisesFromLane = false
        model.session = WorkoutSession(workout: workout, model: model)
        model.isWorkoutPresented = true
        model.touch()
    }

    /// The scaffold's foot from the same steps.
    func footAction(_ facts: TrainingWallFacts) -> LandingFootAction? {
        let steps = facts.footSteps
        guard let first = steps.first else { return nil }
        let alternates = steps.dropFirst().map { next in
            LandingFootAction.Step(verb: next.verb, object: next.object, hold: next.hold) { step(next.id) }
        }
        return LandingFootAction(word: first.verb, object: first.object, hold: first.hold,
                                 hint: TrainingWallFacts.footHint(first.id), alternates: Array(alternates))
        {
            step(first.id)
        }
    }
}

extension DeckRoomContent.Facts {
    /// Deck's facts from the store: the same reads as the scaffold landing, plus each door's rows.
    @MainActor
    static func load(model: AppModel, scheme: ColorScheme) -> Self {
        let wall = TrainingWallFacts.load(model, dark: scheme == .dark)
        let deck = TrainingDeckFacts.load(model, wall: wall)
        // Where he left it means he was using it: a routine he never started is not something to come back to.
        let hasLifted = wall.words.contains { word in
            if case .exercise? = TrainingWallTarget(id: word.id) {
                return true
            }
            return false
        }
        return Self(wall: wall, deck: deck, rows: rows(wall: wall, deck: deck),
                    pages: DeckPages.load(model: model, wall: wall),
                    tried: model.triedRoutine().map { ObjectPrivacy.routineTitle($0.title, in: model.store) },
                    tessLine: DeckPages.tessLine(model: model, wall: wall, now: AppClock.now),
                    place: TrainingPlace.current(),
                    bar: DeckBarFacts.load(model: model, wall: wall, now: AppClock.now),
                    short: hasLifted && model.session == nil
                        ? model.ledger.shortWorkout(plan: model.plan, now: AppClock.now) : nil)
    }

    /// Each door's page: Today's lifts, the week's days, the library's lifts, the bests and the plan's routines.
    /// The wall already holds no private routine, so no row can carry one's name.
    static func rows(wall: TrainingWallFacts, deck: TrainingDeckFacts) -> [String: [ShellRow]] {
        var rows: [String: [ShellRow]] = [:]
        let today = wall.doors.first { $0.id == "today" }
        // A Today row opens its own lift where the line names one; else the Training page.
        rows["today"] = (today?.lines ?? []).enumerated().map { index, line in
            let lift = wall.todayLiftIDs.indices.contains(index) ? wall.todayLiftIDs[index] : nil
            return ShellRow(id: lift.map { "\(TrainingWallTarget.exercise($0).id)#t\(index)" } ?? "page#\(index)",
                            title: line)
        }
        // A trained day opens the first lift it did; other days open the week (the log).
        rows["week"] = deck.board.week.map { day in
            let detail = day.isToday ? "Today" : (day.done ? (day.liftName.map { "Trained, \($0)" } ?? "Trained") : "")
            return ShellRow(
                id: day.liftID.map { "\(TrainingWallTarget.exercise($0).id)#w\(day.id)" } ?? "week#\(day.id)",
                title: day.letter,
                detail: detail
            )
        }
        rows["library"] = wall.words.filter {
            if case .exercise = TrainingWallTarget(id: $0.id) {
                return true
            }
            return false
        }.map { ShellRow(id: $0.id, title: $0.text) }
        rows["bests"] = deck.board.bests.map { best in
            ShellRow(id: "best:\(best.id.uuidString)", title: best.lift, detail: best.number)
        }
        rows["plan"] = wall.words.filter {
            if case .routine = TrainingWallTarget(id: $0.id) {
                return true
            }
            return false
        }.map { ShellRow(id: $0.id, title: $0.text) }
        return rows
    }
}

/// Deck opened through the standing shell (`-shellRoom deck` on the simulator, and Home through `ShellRooms`). Taps
/// come back as intents: a door pushes its page, a word, row or item opens its thing, the foot runs Deck's steps, and
/// back pops (restoring every place). The keystone is tonight's bar.
struct DeckShellHost: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @Environment(\.shellOpenWorkout) private var openWorkout
    @State private var navigator = ShellNavigator(root: .landing(DeckRoomContent.room))
    @State private var stop: TrainingStop?
    @State private var libraryOpen = false
    @State private var statsOpen = false
    @State private var logOpen = false
    @State private var bar = DeckBar()

    var body: some View {
        let _ = model.revision
        let facts = DeckRoomContent.Facts.load(model: model, scheme: scheme)
        let actions = actions
        ShellView(room: DeckRoomContent(facts: facts), navigator: navigator,
                  accent: Theme.Colors.Accent.training, act: { handle($0, pages: facts.pages) })
            .environment(\.shellScene) { key in
                guard key == DeckRoomContent.boardKey else { return AnyView(EmptyView()) }
                return AnyView(DeckRouting.bar(facts, bar: bar, navigator: { navigator }, actions: actions))
            }
            .environment(\.keystoneLine) { bar.line }
            .environment(\.doorSummaryStyle, .chalk)
            .environment(\.shellGlyphRoom, .deck)
            .sheet(item: $stop) { stop in
                NavigationStack {
                    switch stop {
                    case .page:
                        ScrollView { TrainingPage().padding(.horizontal, Theme.Spacing.gutter) }
                            .scrollIndicators(.hidden)
                            .background { ThemedBackground() }
                    case let .route(route):
                        ObjectPage(route: route)
                    }
                }
            }
            .fullScreenCover(isPresented: $libraryOpen) { LibraryPage(close: { libraryOpen = false }) }
            .fullScreenCover(isPresented: $statsOpen) { TrainingStatsPage(close: { statsOpen = false }) }
            .fullScreenCover(isPresented: $logOpen) { TrainingLogPage(close: { logOpen = false }) }
        #if DEBUG
            .task { await navigator.walkForStills(room: DeckRoomContent.room) }
        #endif
    }

    private var actions: DeckActions {
        DeckActions(model: model, reduceMotion: reduceMotion, openWorkout: openWorkout) { place in
            switch place {
            case .page: stop = .page
            case let .route(route): stop = .route(route)
            case .library: libraryOpen = true
            case .stats: statsOpen = true
            case .log: logOpen = true
            }
        }
    }

    private func handle(_ intent: ShellIntent, pages: DeckPages) {
        bar.flush()
        bar.quiet()
        switch intent {
        case .done, .notNow:
            break
        case .back:
            if navigator.route.level == 0 {
                dismiss()
            } else {
                navigator.pop()
            }
        case let .openDoor(id): navigator.push(.door(DeckRoomContent.room, id))
        case let .openItem(id): DeckRouting.open(id, navigator: navigator, actions: actions, pages: pages)
        case let .action(id): DeckRouting.step(id, navigator: navigator, actions: actions, pages: pages)
        }
    }
}

/// What a tap does in the Deck (sheet 284): on the landing and on the bar, the Deck's own page where it has one
/// (`path`), else the old page; on a door page the row's item page; on an item page a sibling replaces it. "More" rows
/// open the old library, stats or today page, which have no level yet.
@MainActor
enum DeckRouting {
    /// Tonight's bar as the shell's keystone, at every level. A tap opens the lift on it; on a lift's own page the bar
    /// turns to that lift.
    static func bar(_ facts: DeckRoomContent.Facts, bar: DeckBar, navigator: @escaping @MainActor () -> ShellNavigator?,
                    actions: DeckActions, turned: (@MainActor () -> Void)? = nil) -> DeckBarKeystone
    {
        bar.open = { lift in
            let id = TrainingWallTarget.exercise(lift.exercise).id
            guard let navigator = navigator(), go(to: id, navigator: navigator, pages: facts.pages) else {
                return actions.item(id)
            }
        }
        bar.save = { lift, weight in actions.pick(lift, weight: weight) }
        bar.turned = { unit in
            actions.showWeights(in: unit)
            turned?()
        }
        return DeckBarKeystone(bar: bar, facts: facts.bar, focus: focus(navigator()?.route))
    }

    /// The lift whose page is open.
    static func focus(_ route: ShellRoute?) -> UUID? {
        guard let item = route?.item, case let .exercise(id)? = TrainingWallTarget(id: DeckPages.itemKey(item))
        else { return nil }
        return id
    }

    /// The foot's steps at levels 1 and 2 (the landing's keep `DeckActions.step`). Ask has no page of its own yet:
    /// Tess says how to reach her.
    static func step(_ id: String, navigator: ShellNavigator, actions: DeckActions?, pages: DeckPages = DeckPages()) {
        let route = navigator.route
        switch id {
        // The landing's Log and Pick a routine read a door's page; an empty library still opens the old one, where
        // he can make the first routine.
        case "log" where route.level == 0,
             "library" where route.level == 0 && pages.doors["library"]?.rows.isEmpty == false:
            navigator.go([.door(DeckRoomContent.room, id == "library" ? "library" : "week")])
        case "add":
            switch route.door ?? DeckRoomContent.firstDoor {
            case "today", "week": actions?.step("log")
            case let door: actions?.door(door)
            }
        case "ask": TessVoice.shared.say("Hold me and ask. I will answer about what is on this page")
        case "swap": TessVoice.shared.say("Swapping a lift happens in the workout")
        case "open": actions?.item(route.item ?? "")
        default: actions?.step(id)
        }
    }

    /// The Deck's own page for a landing item, a best on the board or a foot step, as the levels to it; nil when the
    /// Deck has none yet, so the caller opens the old page. A lift goes to today's row when it is in today's workout
    /// (across then turns through the workout), else to its own page under Bests or the Library.
    static func path(to id: String, pages: DeckPages) -> [ShellRoute]? {
        let room = DeckRoomContent.room
        func item(_ door: String, _ row: String) -> [ShellRoute] {
            [.door(room, door), .item(room, door, row)]
        }
        func row(_ door: String, _ target: String) -> LevelRow? {
            pages.doors[door]?.rows.first { DeckPages.itemKey($0.id) == target }
        }
        let best = id.hasPrefix("best:") ? "x:\(id.dropFirst("best:".count))" : id
        switch TrainingWallTarget(id: best) {
        case let .exercise(uuid):
            let lift = TrainingWallTarget.exercise(uuid).id
            guard pages.items[lift] != nil else { return nil }
            if let today = row("today", lift) {
                return item("today", today.id)
            }
            if let best = row("bests", lift) {
                return item("bests", best.id)
            }
            return item("library", lift)
        case let .routine(uuid):
            let routine = TrainingWallTarget.routine(uuid).id
            return ["library", "plan"].first { row($0, routine) != nil }.map { item($0, routine) }
        case nil:
            if id == "today" || id.hasPrefix("page") {
                return [.door(room, "today")]
            }
            // "week", "yesterday" and the foot's Log all read the days: the week's page.
            return [.door(room, id == "library" ? "library" : "week")]
        }
    }

    /// Goes to `id`'s page in the Deck; false when it has none.
    static func go(to id: String, navigator: ShellNavigator, pages: DeckPages) -> Bool {
        guard let path = path(to: id, pages: pages) else { return false }
        navigator.go(path)
        return true
    }

    static func open(_ id: String, navigator: ShellNavigator, actions: DeckActions?, pages: DeckPages = DeckPages()) {
        let route = navigator.route
        if route.level == 0 {
            if !go(to: id, navigator: navigator, pages: pages) {
                actions?.item(id)
            }
        } else if DeckPages.isMore(id) {
            actions?.door(String(id.dropFirst("more:".count)))
        } else if route.level == 1 {
            navigator.push(.item(route.room, route.door ?? DeckRoomContent.firstDoor, id))
        } else {
            navigator.replace(.item(route.room, route.door ?? DeckRoomContent.firstDoor, id))
        }
    }
}

extension TrainingStop: Identifiable {
    var id: String {
        switch self {
        case .page: "page"
        case let .route(route): "\(route)"
        }
    }
}

extension EnvironmentValues {
    /// For lane S's root (Home's shell): raise the live workout over the shell. Deck's shell host calls it after Start,
    /// Pick up or Start next has begun or resumed a workout (`AppModel.isWorkoutPresented` is already true). Nil by
    /// default: the app root's own cover on `isWorkoutPresented` shows it, as on the scaffold.
    @Entry var shellOpenWorkout: (@MainActor () -> Void)?
}
