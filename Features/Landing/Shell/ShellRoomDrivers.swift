import SwiftUI
import TesseraCore

// The rooms as the root shell holds them beside Bridge (sheet 283 v5). Each driver does what the room's own shell host
// does (lane B's `DeckShellHost`, `GalleyShellHost`, ...): loads its facts, draws its keystone, answers its intents and
// presents its pages, but inside the one standing shell, so Bridge to the room and back changes every place in place.
// Back at a room's landing goes to Bridge (the shell pops); a door page goes back up.

// MARK: - Deck

@MainActor
@Observable
final class DeckRoomDriver: ShellRoomDriver {
    let room = DeckRoomContent.room
    let tessRoom: AppID? = .training
    let flip = KeystoneFlip.sweep
    let summaryStyle = DoorSummaryStyle.chalk
    let glyphRoom: GlyphKind.Room? = .deck
    var accent: Color {
        Theme.Colors.Accent.training
    }

    var stop: TrainingStop?
    var libraryOpen = false
    var statsOpen = false
    var logOpen = false
    /// Tonight's bar (sheet 407). It lives here, so loading the room again never restarts it.
    @ObservationIgnored let bar = DeckBar()
    @ObservationIgnored private var facts: DeckRoomContent.Facts?
    @ObservationIgnored private var ready: Ready?
    private var turns = 0
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private weak var navigator: ShellNavigator?

    func content(model: AppModel, scheme: ColorScheme) -> any RoomContent {
        self.model = model
        bar.willTurn = { [weak self] in self?.readyOtherUnit(scheme) }
        // Read so that `turns` moving loads the room again.
        _ = turns
        let ready = ready
        self.ready = nil
        let facts = if let ready, ready.unit == Format.unit, ready.revision == model.revision, ready.scheme == scheme {
            ready.facts
        } else {
            DeckRoomContent.Facts.load(model: model, scheme: scheme)
        }
        self.facts = facts
        return DeckRoomContent(facts: facts)
    }

    /// The page in the other unit, made while his finger is still on the unit: loading takes long enough to be seen
    /// once the number rolls.
    private struct Ready {
        var facts: DeckRoomContent.Facts
        var unit: MassUnit
        var revision: Int
        var scheme: ColorScheme
    }

    private func readyOtherUnit(_ scheme: ColorScheme) {
        guard let model else { return }
        let now = Format.unit
        let other: MassUnit = now == .kilograms ? .pounds : .kilograms
        Format.unit = other
        defer { Format.unit = now }
        ready = Ready(facts: DeckRoomContent.Facts.load(model: model, scheme: scheme), unit: other,
                      revision: model.revision, scheme: scheme)
    }

    /// The unit has turned and nothing else has changed, so what is ready is still true. Once all is at rest the room
    /// loads in the usual way, which also watches for later changes.
    private func unitTurned() {
        guard let model, ready != nil else { return }
        ready?.revision = model.revision
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.turns += 1
        }
    }

    private var actions: DeckActions? {
        guard let model else { return nil }
        return DeckActions(model: model, reduceMotion: false) { [weak self] place in
            switch place {
            case .page: self?.stop = .page
            case let .route(route): self?.stop = .route(route)
            case .library: self?.libraryOpen = true
            case .stats: self?.statsOpen = true
            case .log: self?.logOpen = true
            }
        }
    }

    /// The rows of the Deck that don't name a thing by an object's id: today's workout, a day of the week, a lift (a
    /// class, not an object), and the lifts on the bar.
    var tessHook: TessRoomHook {
        guard let model, let facts else { return TessRoomHook() }
        return DeckTess.hook(model: model, bar: facts.bar)
    }

    var keystoneLine: String? {
        bar.line
    }

    /// After days away: one lift of today's workout, ten minutes at most.
    func comingBack(model _: AppModel) -> RoomBack? {
        facts?.back
    }

    var keystonePiece: (any KeystonePiece)? {
        bar
    }

    /// Her line about today, on the landing and on Today; every other page keeps her question.
    func tessLine(on route: ShellRoute) -> String? {
        route.level == 0 || (route.level == 1 && route.door == DeckRoomContent.firstDoor) ? facts?.tessLine : nil
    }

    func scene(_ key: String) -> AnyView? {
        guard key == DeckRoomContent.boardKey, let facts, let actions else { return nil }
        return AnyView(DeckRouting.bar(facts, bar: bar, navigator: { [weak self] in self?.navigator },
                                       actions: actions, turned: { [weak self] in self?.unitTurned() }))
    }

    func handle(_ intent: ShellIntent, navigator: ShellNavigator) -> Bool {
        // A weight he has just picked is saved first: Start opens at it, and a page shows it.
        bar.flush()
        bar.quiet()
        switch intent {
        case .done, .notNow:
            break
        case .back: return false
        case let .openDoor(id): navigator.push(.door(room, id))
        case let .openItem(id):
            DeckRouting.open(id, navigator: navigator, actions: actions, pages: facts?.pages ?? DeckPages())
        case let .action(id):
            DeckRouting.step(id, navigator: navigator, actions: actions, pages: facts?.pages ?? DeckPages())
        }
        return true
    }

    func entered(navigator: ShellNavigator) {
        self.navigator = navigator
        // A workout he only tried on another day goes, as the old Training page did on opening.
        model?.purgeStaleTried()
    }

    func overlay(navigator: ShellNavigator) -> AnyView {
        self.navigator = navigator
        return AnyView(EmptyView())
    }

    func presenter() -> AnyView {
        AnyView(DeckPresenter(driver: self))
    }
}

private struct DeckPresenter: View {
    @Bindable var driver: DeckRoomDriver

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .sheet(item: $driver.stop) { stop in
                NavigationStack {
                    switch stop {
                    case .page:
                        ScrollView { TrainingPage().padding(.horizontal, Theme.Spacing.gutter) }
                            .scrollIndicators(.hidden)
                            .roomPage(.training)
                    case let .route(route):
                        ObjectPage(route: route)
                    }
                }
            }
            .fullScreenCover(isPresented: $driver.libraryOpen) { LibraryPage(close: { driver.libraryOpen = false }) }
            .fullScreenCover(isPresented: $driver.statsOpen) {
                TrainingStatsPage(close: { driver.statsOpen = false })
            }
            .fullScreenCover(isPresented: $driver.logOpen) { TrainingLogPage(close: { driver.logOpen = false }) }
    }
}

// MARK: - Watch

@MainActor
@Observable
final class WatchRoomDriver: ShellRoomDriver {
    let room = WatchRoomContent.room
    let tessRoom: AppID? = .routines
    let flip = KeystoneFlip.groundUp
    let summaryStyle = DoorSummaryStyle.grow
    let glyphRoom: GlyphKind.Room? = .watch
    var accent: Color {
        WatchRoomContent.accent
    }

    struct Opened: Identifiable {
        let id: UUID
    }

    var selected: UUID?
    var waterRequest: WoodlandWaterRequest?
    var opened: Opened?
    /// The routine Begin started, in its own whole screen.
    var begun: Opened?
    /// The meadow (sheet 407). It lives here, so loading the room again never restarts it.
    @ObservationIgnored let meadow = Meadow()
    @ObservationIgnored private weak var navigator: ShellNavigator?
    var planting = false
    var draft = ""
    @ObservationIgnored private var plantingFrom: String?
    @ObservationIgnored var handOver = WatchHandOver.Moment(kind: .bird, at: Date())
    /// The open door's rows stay put until he opens a door again.
    @ObservationIgnored private var held: [String: [UUID]] = [:]
    @ObservationIgnored private var facts: WatchRoomContent.Facts?
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var lastWidget = 0

    func content(model: AppModel, scheme: ColorScheme) -> any RoomContent {
        self.model = model
        let facts = WatchRoomContent.Facts.load(model: model, scheme: scheme, selected: selected, held: held)
        self.facts = facts
        return WatchRoomContent(facts: facts)
    }

    var keystoneLine: String? {
        meadow.line
    }

    func comingBack(model _: AppModel) -> RoomBack? {
        facts?.back
    }

    var keystonePiece: (any KeystonePiece)? {
        meadow
    }

    func scene(_ key: String) -> AnyView? {
        guard key.hasPrefix("watch."), let facts else { return nil }
        meadow.done = { [weak self] in self?.water($0.id) ?? false }
        meadow.name = { [weak self] in self?.selected = $0 }
        meadow.open = { [weak self] flower in
            guard let self, let navigator else { return }
            openRoutine(flower.id, navigator: navigator)
        }
        return AnyView(MeadowKeystone(meadow: meadow, facts: facts.meadow,
                                      focus: navigator?.route.item.flatMap(UUID.init(uuidString:)))
                .frame(width: LandingKeystone<EmptyView>.size.width, height: LandingKeystone<EmptyView>.size.height))
    }

    func entered(navigator: ShellNavigator) {
        self.navigator = navigator
        navigator.state.switcherIndex = WatchTime.current(AppClock.now).rawValue
        handOver = .init(kind: .bird, at: Date())
    }

    func overlay(navigator: ShellNavigator) -> AnyView {
        self.navigator = navigator
        let widget = navigator.state.widgetIndex
        if widget != lastWidget {
            lastWidget = widget
            handOver = .init(kind: widget == 0 ? .bird : .petals, at: Date())
        }
        return AnyView(WatchHandOver(moment: handOver))
    }

    func handle(_ intent: ShellIntent, navigator: ShellNavigator) -> Bool {
        if case .openDoor = intent {
            held = [:]
        } else if held.isEmpty, navigator.route.level > 0 {
            held = facts?.rowOrder ?? [:]
        }
        switch intent {
        case let .done(id):
            // Swipe right means Done: the tree is watered.
            if let uuid = UUID(uuidString: id) {
                water(uuid)
            }
        case let .notNow(id):
            if let uuid = UUID(uuidString: id), let model {
                WatchActions.notNow(uuid, name: facts?.trees.first { $0.id == uuid }?.name ?? "It", model: model)
            }
        case .back:
            return false
        case let .openDoor(id):
            navigator.push(.door(room, id))
        case let .openItem(id):
            if id.hasPrefix("swiped:"), let uuid = UUID(uuidString: String(id.dropFirst("swiped:".count))) {
                water(uuid)
            } else if let uuid = UUID(uuidString: id) {
                openRoutine(uuid, navigator: navigator)
            } else {
                navigator.push(.door(room, "today"))
            }
        case .action("water"):
            if let uuid = navigator.route.item.flatMap(UUID.init(uuidString:)) {
                waterRequest = WoodlandWaterRequest(id: uuid, at: Date())
                water(uuid)
            } else if let target = facts?.waterTarget {
                waterRequest = WoodlandWaterRequest(id: target.id, at: Date())
                water(target.id)
            }
        case .action("begin"):
            if let begin = facts?.begin {
                begun = Opened(id: begin.id)
            }
        case .action("begin.small"):
            begun = facts?.small.map { Opened(id: $0.id) }
        case .action("water.small"):
            if let small = facts?.small {
                waterRequest = WoodlandWaterRequest(id: small.id, at: Date())
                water(small.id)
            }
        case .action("pause"):
            if let model {
                WatchActions.togglePause(model: model)
            }
        case .action("rest"):
            rest(navigator.route.item)
        case .action("resume"):
            resume(navigator.route.item)
        case .action("ask"):
            TessVoice.shared.say("Hold me and ask. I will answer about what is on this page")
        case .action:
            draft = ""
            plantingFrom = navigator.route.door
            planting = true
        }
        return true
    }

    /// A row or a tree opens the routine's page; a private routine keeps the page it had.
    private func openRoutine(_ uuid: UUID, navigator: ShellNavigator) {
        let route = navigator.route
        guard route.level > 0, facts?.items.first(where: { $0.id == uuid })?.isPrivate == false else {
            opened = Opened(id: uuid)
            return
        }
        let door = route.door ?? "today"
        if route.level == 1 {
            navigator.push(.item(room, door, uuid.uuidString))
        } else {
            navigator.replace(.item(room, door, uuid.uuidString))
        }
    }

    /// Rest this one routine for today, with a 10 s Undo.
    private func rest(_ item: String?) {
        guard let model, let id = item.flatMap(UUID.init(uuidString:)) else { return }
        let now = AppClock.now
        let action = TakeRest(scope: .routine, routine: id, from: now, until: now)
        guard let result = try? model.engine.perform(action, by: .user) else {
            TessVoice.shared.say("Didn't save that. Try again")
            return
        }
        model.touch()
        let line = action.receipt(in: model.store, output: result.output) ?? "Resting today"
        TessVoice.shared.say(line, undo: result.record, holds: .seconds(10))
    }

    private func resume(_ item: String?) {
        guard let model, let id = item.flatMap(UUID.init(uuidString:)),
              let result = try? model.engine.perform(ResumeRoutine(routine: id, at: AppClock.now), by: .user)
        else {
            TessVoice.shared.say("Didn't save that. Try again")
            return
        }
        model.touch()
        TessVoice.shared.say("Back on", undo: result.record, holds: .seconds(10))
    }

    @discardableResult
    private func water(_ id: UUID) -> Bool {
        guard let model else { return false }
        return WatchActions.water(id, name: facts?.trees.first { $0.id == id }?.name ?? "It", model: model)
    }

    func plant() {
        guard let model else { return }
        if let id = WatchActions.plant(draft, door: plantingFrom, model: model) {
            opened = Opened(id: id)
        }
        draft = ""
    }

    func presenter() -> AnyView {
        AnyView(WatchPresenter(driver: self))
    }
}

private struct WatchPresenter: View {
    @Bindable var driver: WatchRoomDriver

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .sheet(item: $driver.opened) { item in
                NavigationStack { ObjectPage(route: .object(item.id)) }
            }
            .fullScreenCover(item: $driver.begun) { RoutineModePage(routineID: $0.id) }
            .alert("Plant a routine", isPresented: $driver.planting) {
                TextField("Read after Journal", text: $driver.draft)
                Button("Plant") { driver.plant() }
                Button("Cancel", role: .cancel) {}
            }
    }
}

// MARK: - Purse

@MainActor
@Observable
final class PurseRoomDriver: ShellRoomDriver {
    let room = PurseRoomContent.room
    let tessRoom: AppID? = .money
    let flip = KeystoneFlip.leftToRight
    let summaryStyle = DoorSummaryStyle.meter
    let glyphRoom: GlyphKind.Room? = .purse
    var accent: Color {
        LandingAccent.money
    }

    struct Opened: Identifiable {
        let id: UUID
    }

    var adding = false
    var asking = PurseSay.Asking.spend
    var draft = ""
    var opened: Opened?
    /// A bill or a payment he paid a moment ago and tapped again: paid for its next month only after a yes.
    var early: MoneyPlan.Due?
    var asksEarly = false
    /// The month's line (sheet 407). It lives here, so loading the room again never restarts it.
    @ObservationIgnored let string = PurseString()
    @ObservationIgnored private var facts: PurseRoomContent.Facts?
    /// What `facts` were loaded from: loaded again only when it moves.
    @ObservationIgnored private var moment: PurseRoomContent.Moment?
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private weak var navigator: ShellNavigator?

    func content(model: AppModel, scheme: ColorScheme) -> any RoomContent {
        self.model = model
        let moment = PurseRoomContent.Moment(model: model, scheme: scheme)
        if let facts, moment == self.moment {
            return PurseRoomContent(facts: facts)
        }
        let facts = PurseRoomContent.Facts.load(model: model, scheme: scheme)
        (self.facts, self.moment) = (facts, moment)
        return PurseRoomContent(facts: facts)
    }

    var keystoneLine: String? {
        string.line
    }

    var keystonePiece: (any KeystonePiece)? {
        string
    }

    func scene(_ key: String) -> AnyView? {
        guard key == PurseRoomContent.sceneKey, let facts else { return nil }
        return AnyView(PurseStringKeystone(string: string, facts: facts.line)
            .frame(width: LandingKeystone<EmptyView>.size.width, height: LandingKeystone<EmptyView>.size.height))
    }

    func entered(navigator: ShellNavigator) {
        self.navigator = navigator
    }

    func overlay(navigator: ShellNavigator) -> AnyView {
        self.navigator = navigator
        return AnyView(EmptyView())
    }

    func handle(_ intent: ShellIntent, navigator: ShellNavigator) -> Bool {
        switch intent {
        case .done, .notNow:
            break
        case .back:
            return false
        case let .openDoor(id):
            navigator.push(.door(room, id))
        case let .openItem(id):
            open(id, navigator: navigator)
        case let .action(id):
            switch id {
            case "look":
                withTesseraAnimation(Theme.Motion.firm, reduceMotion: false) {
                    navigator.state.dialFocus = 0
                    navigator.state.keystonePage = 0
                    navigator.state.switcherIndex = 0
                }
            case "ask":
                TessVoice.shared.say("Hold me and ask. I will answer about what is on this page")
            case "paid", "stop", "keep":
                settle(id, navigator.route.item)
                // A stopped or kept one has no page here any more, nor has a debt just paid off.
                if id != "paid" || !PurseSay.isOwed(navigator.route.item, model: model) {
                    navigator.pop()
                }
            case _ where id.hasPrefix("paid:"):
                settle("paid", String(id.dropFirst(5)))
            default:
                ask(for: PurseSay.Asking(rawValue: id) ?? .spend)
            }
        }
        return true
    }

    func comingBack(model _: AppModel) -> RoomBack? {
        facts?.back
    }

    /// The field, asking for one thing and showing how to say it.
    private func ask(for asking: PurseSay.Asking) {
        self.asking = asking
        draft = ""
        adding = true
    }

    /// The foot of a bill's, a debt's or a repeating spend's page.
    private func settle(_ word: String, _ item: String?) {
        guard let model, let item else { return }
        let id = UUID(uuidString: item)
        switch (word, id) {
        case let ("paid", id?):
            if let due = PurseSay.paid(id, model: model, reduceMotion: false) {
                (early, asksEarly) = (due, true)
            }
        case let ("stop", id?): PurseSay.stop(id, model: model, reduceMotion: false)
        case ("keep", _): PurseSay.keep(item, model: model, reduceMotion: false)
        default: break
        }
    }

    /// A kind, a bill or a repeating spend opens its own page; a row that stands for a spend, pool or debt opens its
    /// object. On the landing the widget opens them inside their door.
    private func open(_ id: String, navigator: ShellNavigator) {
        let route = navigator.route
        if id.hasPrefix("swiped:") {
            let row = String(id.dropFirst("swiped:".count))
            // A monthly spend that isn't a bill yet has nothing to pay: its page opens.
            if UUID(uuidString: row) != nil {
                settle("paid", row)
            } else {
                open(row, navigator: navigator)
            }
            return
        }
        if route.level == 0 {
            switch id {
            case "try": ask(for: .spend)
            case "week": navigator.push(.door(room, "kinds"))
            case "untilpay": navigator.push(.door(room, "this month"))
            default: navigator.push(.door(room, "bills"))
            }
            return
        }
        if route.level > 0, facts?.shelf.kind(id) != nil {
            let door = route.door ?? "kinds"
            if route.level == 1 {
                navigator.push(.item(room, door, id))
            } else {
                navigator.replace(.item(room, door, id))
            }
        } else if let uuid = UUID(uuidString: id) {
            opened = Opened(id: uuid)
        }
    }

    /// "Pay Water for Jan 31 too?"
    var earlyTitle: String {
        early.map { "Pay \($0.name) for \(PursePages.shortDate($0.due, calendar: .current)) too?" } ?? ""
    }

    func payEarly(reduceMotion: Bool) {
        guard let model, let due = early else { return }
        PurseSay.paid(due.id, model: model, reduceMotion: reduceMotion, isSure: true)
        // The last payment of a debt: its page has nothing left to say.
        if navigator?.route.item == due.id.uuidString, !PurseSay.isOwed(due.id.uuidString, model: model) {
            navigator?.pop()
        }
    }

    func log(reduceMotion: Bool) {
        guard let model else { return }
        MoneyLandingView.logSpend(draft, model: model, reduceMotion: reduceMotion)
    }

    func presenter() -> AnyView {
        AnyView(PursePresenter(driver: self))
    }
}

private struct PursePresenter: View {
    @Bindable var driver: PurseRoomDriver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .sheet(item: $driver.opened) { item in
                NavigationStack { ObjectPage(route: .object(item.id)) }
            }
            .alert(driver.asking.title, isPresented: $driver.adding) {
                TextField(driver.asking.example, text: $driver.draft)
                Button("Log") { driver.log(reduceMotion: reduceMotion) }
                Button("Cancel", role: .cancel) {}
            }
            .alert(driver.earlyTitle, isPresented: $driver.asksEarly) {
                Button("Pay early") { driver.payEarly(reduceMotion: reduceMotion) }
                Button("Not now", role: .cancel) {}
            }
    }
}

// MARK: - Settings

@MainActor
@Observable
final class SettingsRoomDriver: ShellRoomDriver {
    let room = SettingsRoomContent.room
    let tessRoom: AppID? = nil
    let flip = KeystoneFlip.rows
    let glyphRoom: GlyphKind.Room? = .log
    var accent: Color {
        Theme.Colors.ink
    }

    var area: SettingsArea?
    var backupLine: String?
    /// The phone's own model under Sample data (the host passes its `realModel`).
    @ObservationIgnored weak var realModel: AppModel?
    var opened = 0
    @ObservationIgnored private var askedBackups = false

    func content(model: AppModel, scheme: ColorScheme) -> any RoomContent {
        if !askedBackups {
            askedBackups = true
            Task { @MainActor in
                // Read once, from the copies' own files; nothing is written.
                self.backupLine = await BackupKeeper.readLastLine(now: AppClock.now)
            }
        }
        _ = opened
        return SettingsRoomContent(facts: .load(model: model, scheme: scheme, realModel: realModel,
                                                backupLine: backupLine))
    }

    func handle(_ intent: ShellIntent, navigator: ShellNavigator) -> Bool {
        switch intent {
        case .done, .notNow:
            break
        case .back:
            return false
        case let .openDoor(id):
            navigator.push(.door(room, id))
        case let .openItem(id):
            guard let next = SettingsRoomContent.area(for: id) else { return true }
            SettingsAreaSeen.mark(next, at: AppClock.now)
            opened += 1
            area = next
        case .action:
            break
        }
        return true
    }

    func presenter() -> AnyView {
        AnyView(SettingsPresenter(driver: self))
    }
}

private struct SettingsPresenter: View {
    @Bindable var driver: SettingsRoomDriver

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .sheet(item: $driver.area) { area in
                NavigationStack { area.destination }
            }
    }
}

// MARK: - Lookout

@MainActor
@Observable
final class LookoutRoomDriver: ShellRoomDriver {
    let room = LookoutRoomContent.room
    let tessRoom: AppID? = nil
    let flip = KeystoneFlip.cloud
    let summaryStyle = DoorSummaryStyle.fog
    let glyphRoom: GlyphKind.Room? = .lookout
    var accent: Color {
        WeatherAccent.room
    }

    var alertOn = WeatherRainAlert.isOn()
    @ObservationIgnored private var facts: LookoutRoomContent.Facts?
    /// The night across the glass (sheet 407). It lives here, so a new forecast never restarts it.
    @ObservationIgnored let glass = LookoutGlass()
    @ObservationIgnored private var night = LookoutNight()
    @ObservationIgnored private var plates: [LookoutPlate] = []
    @ObservationIgnored private weak var navigator: ShellNavigator?

    func content(model _: AppModel, scheme: ColorScheme) -> any RoomContent {
        let facts = LookoutRoomContent.Facts(
            snapshot: LiveWeather.shared.snapshot(now: LookoutShellHost.minute(AppClock.now)),
            alertOn: alertOn
        )
        self.facts = facts
        night = facts.night
        plates = facts.plates(dark: scheme == .dark)
        return LookoutRoomContent(facts: facts)
    }

    var tessHook: TessRoomHook {
        guard let facts else { return TessRoomHook() }
        return LookoutTess.hook(facts)
    }

    func scene(_ key: String) -> AnyView? {
        guard key.hasPrefix("lookout."), facts != nil else { return nil }
        glass.open = { [weak self] in
            guard let navigator = self?.navigator, self?.facts?.isEmpty == false else { return }
            LookoutRouting.hours(navigator)
        }
        return AnyView(LookoutGlassKeystone(glass: glass, night: night, focus: LookoutRouting.focus(navigator?.route)))
    }

    var keystoneLine: String? {
        glass.line
    }

    var keystonePiece: (any KeystonePiece)? {
        glass
    }

    var backdrop: AnyView? {
        guard let facts else { return nil }
        return AnyView(LookoutNightSky(glass: glass, plates: plates, fallback: AnyView(
            LookoutSkyView(kind: facts.snapshot.kind, now: facts.snapshot.now)
        )))
    }

    /// Every sky is graded for light ink, so the page wears the dark scheme over it (sheet 407).
    var scheme: ColorScheme? {
        .dark
    }

    func entered(navigator: ShellNavigator) {
        self.navigator = navigator
    }

    func overlay(navigator: ShellNavigator) -> AnyView {
        self.navigator = navigator
        return AnyView(Group {
            // Drops fall onto the first update only while it rains.
            if let kind = facts?.snapshot.kind, WeatherWords.isWet(kind) {
                LookoutDropHandover()
            } else {
                Color.clear.allowsHitTesting(false).accessibilityHidden(true)
            }
        }.modifier(LiveWeatherLife()))
    }

    func handle(_ intent: ShellIntent, navigator: ShellNavigator) -> Bool {
        guard let facts else { return false }
        switch intent {
        case .done, .notNow:
            break
        case .back:
            return false
        case let .openDoor(id):
            navigator.push(.door(room, id))
        case let .openItem(id):
            LookoutRouting.open(id, navigator: navigator, facts: facts)
        case .action("hours"):
            navigator.push(.door(room, "hours"))
        case .action(LookoutActions.allowID):
            LookoutActions.allow()
        case .action("walk"):
            LookoutActions.walk(facts.snapshot)
        case .action("ask"):
            LookoutActions.ask(navigator.route.door)
        case .action:
            LookoutActions.toggleAlert { [weak self] in self?.alertOn = $0 }
        }
        return true
    }
}
