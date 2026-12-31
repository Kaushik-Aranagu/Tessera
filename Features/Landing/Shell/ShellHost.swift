import SwiftUI
import TesseraCore
import struct TesseraTess.Handed
import enum TesseraTess.SpokenHands

/// A room the root shell holds alongside Bridge (sheet 283 v5): its content for each route, its own drawings (a
/// scene keystone), its intents and what it presents. One driver per room lives as long as the shell.
@MainActor
protocol ShellRoomDriver: AnyObject {
    /// The room's id, a `ShellRoute.room`.
    var room: String { get }
    var accent: Color { get }
    /// Tess wears this room's colour on its landing.
    var tessRoom: AppID? { get }
    func content(model: AppModel, scheme: ColorScheme) -> any RoomContent
    /// Draws one of the room's own places (a `SlotPayload.scene` key); nil when the key is not this room's.
    func scene(_ key: String) -> AnyView?
    /// The page behind the places while this room shows; nil keeps the theme's page.
    var backdrop: AnyView? { get }
    /// The line the room's centerpiece says while he touches it (sheet 407); nil keeps the caption's own words.
    var keystoneLine: String? { get }
    /// The room's centerpiece, turned to the thing of a row he slides to on a door page (sheet 419).
    var keystonePiece: (any KeystonePiece)? { get }
    /// The room's word wall when it leans into the thumb (the Log); nil keeps the plain wall.
    var leaningWall: LeaningWall? { get }
    /// Answers a touch on one of its places; false leaves it to the shell (back pops).
    func handle(_ intent: ShellIntent, navigator: ShellNavigator) -> Bool
    /// The room's sheets and alerts, laid behind the shell.
    func presenter() -> AnyView
    /// How the room's keystone comes in from Bridge's mosaic (sheet 283 v4 flip orders).
    var flip: KeystoneFlip { get }
    /// The room's door-summary move (sheet 283 v6) and glyph library.
    var summaryStyle: DoorSummaryStyle { get }
    var glyphRoom: GlyphKind.Room? { get }
    /// A colour scheme the room's page forces (Lookout's plate); nil keeps the phone's.
    var scheme: ColorScheme? { get }
    /// The room's hand-over drawn over the shell while its landing shows (a ticket falling, chalk dust, drops).
    func overlay(navigator: ShellNavigator) -> AnyView
    /// Called when the room's landing comes in from Bridge.
    func entered(navigator: ShellNavigator)
    /// What she says when he touches her on `route`; nil keeps her usual question.
    func tessLine(on route: ShellRoute) -> String?
    /// What Tess can't read off the room's rows by themselves: a row with a plain id, or a keystone the room draws
    /// itself (docs/ai/harness/tess-screen.md). A row whose id holds its object's id needs nothing here.
    var tessHook: TessRoomHook { get }
    /// The one small thing the room opens with after days away (sheet 417); nil for a room he wasn't using, and for
    /// one with nothing to catch up on (the Lookout).
    func comingBack(model: AppModel) -> RoomBack?
    /// What he said to Tess on this room's landing. True when the room takes it (the Chart room builds itself from
    /// it); false sends it the usual way.
    func hear(_ sentence: String) -> Bool
    /// The object he lifts with the line or widget item of this id (sheet 428); nil when it is no single thing.
    func held(_ id: String) -> UUID?
}

extension ShellRoomDriver {
    var keystoneLine: String? {
        nil
    }

    var keystonePiece: (any KeystonePiece)? {
        nil
    }

    var leaningWall: LeaningWall? {
        nil
    }

    func comingBack(model _: AppModel) -> RoomBack? {
        nil
    }

    func hear(_: String) -> Bool {
        false
    }

    func held(_ id: String) -> UUID? {
        TessScreenMap.objectID(in: id)
    }

    func scene(_: String) -> AnyView? {
        nil
    }

    var backdrop: AnyView? {
        nil
    }

    func presenter() -> AnyView {
        AnyView(EmptyView())
    }

    var summaryStyle: DoorSummaryStyle {
        .plain
    }

    var glyphRoom: GlyphKind.Room? {
        nil
    }

    var scheme: ColorScheme? {
        nil
    }

    func overlay(navigator _: ShellNavigator) -> AnyView {
        AnyView(EmptyView())
    }

    func entered(navigator _: ShellNavigator) {}

    var tessHook: TessRoomHook {
        TessRoomHook()
    }

    func tessLine(on _: ShellRoute) -> String? {
        nil
    }
}

/// The rooms of the root shell, by id, routing each route to its room's content.
struct RootShellContent: RoomContent {
    let rooms: [String: any RoomContent]
    var flips: [String: KeystoneFlip] = [:]
    /// The foot's action while a room's expert thinks or can't answer ("Stop", "Again"), for that room only.
    var foot: (room: String, action: SlotContent)?
    /// The room he comes back to after days away, with its one thing.
    var back: (room: String, thing: RoomBack, accent: Color)?
    /// The thing Tess holds, on the landing it was lifted from (sheet 428).
    var handed: (room: String, page: HandedPage, accent: Color)?

    func screen(for route: ShellRoute, state: RoomState) -> Screen {
        guard var screen = rooms[route.room]?.screen(for: route, state: state) else {
            return Screen(layout: .landing, slots: [:])
        }
        if screen.flip == nil {
            screen.flip = flips[route.room]
        }
        if let back, back.room == route.room {
            screen = back.thing.show(on: screen, room: back.room, accent: back.accent)
        }
        if let handed, handed.room == route.room {
            screen = handed.page.show(on: screen, room: handed.room, state: state, accent: handed.accent)
        }
        if let foot, foot.room == route.room {
            screen.slots[.actionWord] = foot.action
        }
        return screen
    }
}

/// Which shell room a Home link or door opens. Rooms the shell does not hold yet keep their own pages.
enum ShellRoomIDs {
    static func room(for link: HomeLink) -> String? {
        switch link {
        case .notes: NotesRoomContent.room
        case .training: "deck"
        case .recipes: "galley"
        case .money: "purse"
        case .review: "watch"
        case .settings: "settings"
        case .groceries, .lists, .pantry, .pasteRecipe, .today: nil
        }
    }

    static func room(for door: HomeV2Door) -> String? {
        switch door {
        case .review: "watch"
        case .lookout: "lookout"
        case .settings: "settings"
        case .chart: "chart"
        case let .app(app):
            switch app {
            case .notes: NotesRoomContent.room
            case .training: "deck"
            case .kitchen: "galley"
            case .money: "purse"
            case .routines: "watch"
            default: nil
            }
        }
    }
}

extension EnvironmentValues {
    /// Opens a Home door (the apps dial's rows) in the standing shell when it holds that room; false keeps the
    /// door's own page.
    @Entry var openShellDoor: @MainActor (HomeV2Door) -> Bool = { _ in false }
}

/// The root of Home in the standing shell (sheet 283 v5): one persistent `ShellView` holds Bridge and every room the
/// registry has a driver for. Opening a room from Bridge pushes its route, and Bridge's
/// words leave, the mosaic flips into the room's keystone in the room's order, then the room's words arrive. Back (the
/// Nav word, the edge pull, Tess's double tap) runs it the other way, every place
/// restored. Rooms without a driver yet open on their own pages, as before.
struct RootShellHost: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.realModel) private var realModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var navigator = ShellNavigator(root: .landing(BridgeRoomContent.room))
    @State private var stage = BridgeStage()
    @State private var drivers: [String: any ShellRoomDriver] = ShellRooms.drivers()
    /// The rooms of things he made, by route, each made when it is first opened.
    @State private var made = MadeRoomDrivers()
    /// The mosaic's own pixels behind Bridge: kept while it flips away, gone in a room.
    @State private var field = FieldState()
    @State private var minute = 0
    /// He came back to Bridge a moment ago (`letLastTapGo`).
    @State private var justLeft = false
    @State private var cache = RoomContentCache()
    @State private var comingBack = ComingBack()
    /// The word in his hand, and what Tess holds after it (sheet 428).
    @State private var carry = WordCarry()
    /// The wheel and the widget as they stood before she took it.
    @State private var landingBefore: (route: ShellRoute, state: RoomState)?

    /// The room he opened Settings from; nil from Bridge.
    @State private var settingsLight: AppID?

    /// The room whose light the page stands in. Settings has none of its own and keeps the one he came from, so a look
    /// he picks there shows on a real page at once.
    private var pageLight: AppID? {
        onBridge ? nil : inSettings ? settingsLight : driver(navigator.route.room)?.tessRoom
    }

    private var inSettings: Bool {
        navigator.route.room == SettingsRoomContent.room
    }

    private var onBridge: Bool {
        navigator.route.room == BridgeRoomContent.room
    }

    /// In three parts: the page, what it follows, and its long-running work. One chain was too long to type-check.
    var body: some View {
        following
            .task(id: scheme) {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                await SlateStore.shared.warm(dark: scheme == .dark)
            }
            // Rooms that read the clock (Lookout's sky) refresh each minute.
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60 - Double(Calendar.current.component(.second, from: .now))))
                    minute += 1
                }
            }
        #if DEBUG
            .task {
                NotesDemo.seedIfRequested(model)
                await ShellStills.walkRoot(navigator)
            }
            .task { await ShellTess.walkIfRequested(model, enter: enter) }
            .task { await RoomTalkWalk.playIfRequested(model, stage: stage, enter: enter) }
        #endif
    }

    @ViewBuilder
    private var page: some View {
        let _ = model.revision
        let _ = cache.tick
        let route = navigator.route
        let driver = driver(route.room)
        ShellView(room: content(), navigator: navigator, accent: driver?.accent ?? Theme.Colors.ink, act: tapped)
            .allowsHitTesting(!justLeft)
            .environment(\.shellScene) { key in scene(key) }
            .environment(\.keystoneLine) { driver?.keystoneLine }
            .environment(\.pointKeystone) { row in driver?.keystonePiece?.point(row) }
            .environment(\.leaningWall, driver?.leaningWall)
            .environment(\.shellBackdrop, AnyView(backdrop(driver)))
            .environment(\.openShellDoor) { door in openDoor(door) }
            .environment(\.openMadeRoom) { id in openMade(id) }
            .environment(\.doorSummaryStyle, driver?.summaryStyle ?? .plain)
            .environment(\.shellGlyphRoom, driver?.glyphRoom)
            .environment(\.roomTalk, model.roomTalk)
            .environment(\.wordCarry, onBridge || route.level > 0 ? nil : carry)
            .modifier(SchemeOverride(scheme: onBridge ? nil : driver?.scheme))
            .overlay {
                if let driver, !onBridge, navigator.route.level == 0 {
                    driver.overlay(navigator: navigator)
                }
            }
            .modifier(BridgeLife(stage: stage, showing: onBridge, tessElsewhere: true))
            .overlay { RoomMasthead(talk: model.roomTalk) { model.closeRoomTalk() } }
            .overlay { tess(driver) }
            .overlay { flight }
            .overlay { WordCarryView(carry: carry) }
            .modifier(AskFlying(move: model.askMove, isInLayer: stage.tessOpen || model.roomTalk.isInLayer))
            .modifier(BridgeDoors(stage: stage))
            .background {
                ForEach(Array(drivers.keys.sorted()), id: \.self) { id in
                    drivers[id]?.presenter()
                }
                if MadeRooms.Room.id(of: route.room) != nil, let driver {
                    driver.presenter()
                }
            }
            // The page, its words, Tess's corner and the room's sheets stand in the room's light (sheet 443).
            .environment(\.roomLight, pageLight)
            .environment(\.roomColorsWords, !inSettings)
    }

    private var following: some View {
        page
            .onAppear {
                wire()
                wireRest()
                wireTess()
                wireCarry()
                noteReturn()
            }
            // Going anywhere puts the thing she holds away.
            .onChange(of: navigator.route) { putAway() }
            // Her reader loads the room's facts, which follow the scheme and the model.
            .onChange(of: scheme) {
                wireTess()
                wireRest()
            }
            .onDisappear {
                model.tessScreen.read = nil
                model.tessScreen.play = nil
                model.tessScreen.dismiss = nil
                model.tessScreen.hear = nil
                model.tessScreen.openMade = nil
                model.tessScreen.holding = nil
            }
            // A room only speaks from its own page: leaving puts its words away.
            .onChange(of: navigator.route.room, initial: true) { before, room in
                model.closeRoomTalk()
                if before != room {
                    // Her answer stays in the room he heard it in; an Undo goes with him.
                    TessVoice.shared.moveOn(onlyHers: true)
                    comingBack.met(before)
                    model.leaveOffer()
                }
                model.roomTalk.room = room
                model.roomTalk.openSettings = {
                    model.closeRoomTalk()
                    model.isCommandExpanded = false
                    stage.closeTess()
                    settingsLight = pageLight
                    enter("settings")
                }
            }
            .onChange(of: onBridge) { _, now in
                moveField(toBridge: now)
                if now {
                    letLastTapGo()
                    settingsLight = nil
                    // A room reads settings and files when it opens, so nothing old waits for the next visit.
                    cache.clear()
                }
            }
            // From Bridge, or from the Chart room into a thing he made and back.
            .onChange(of: navigator.route.room) { left, room in
                (driver(left) as? ChartRoomDriver)?.chart.leave()
                if room != BridgeRoomContent.room {
                    driver(room)?.entered(navigator: navigator)
                }
            }
            // Back from another app: settings, files and the calendar may have moved without the model knowing.
            .onChange(of: scenePhase) { _, phase in
                cache.dropReady()
                if phase == .active {
                    noteReturn()
                    cache.invalidate(navigator.route.room)
                    model.dropOldAsks()
                }
            }
    }

    private func driver(_ room: String) -> (any ShellRoomDriver)? {
        drivers[room] ?? made.driver(room, in: model)
    }

    // MARK: Content

    private func content() -> RootShellContent {
        (drivers[SettingsRoomContent.room] as? SettingsRoomDriver)?.realModel = realModel
        let _ = minute
        var rooms: [String: any RoomContent] = [BridgeRoomContent.room: BridgeRoomContent()]
        var flips: [String: KeystoneFlip] = [:]
        for (id, driver) in drivers {
            flips[id] = driver.flip
        }
        // Only the room on screen loads its facts: every room's facts on every frame is far too slow (the Settings
        // privacy scan alone), and the shell only ever asks for the current route.
        let current = navigator.route.room
        if let driver = driver(current) {
            flips[current] = driver.flip
            if let chart = driver as? ChartRoomDriver {
                // A room he made reads only the page that is open, so what it shows follows the route: never kept.
                chart.navigator = navigator
                rooms[current] = chart.content(model: model, scheme: scheme)
            } else {
                rooms[current] = cache.content(current, stamp: stamp, touches: stage.touches) {
                    driver.content(model: model, scheme: scheme)
                }
            }
        }
        return RootShellContent(
            rooms: rooms,
            flips: flips,
            foot: model.askFoot(in: current).map { (current, $0) }
                ?? model.roomTalk.foot.map { (model.roomTalk.title.lowercased(), $0) },
            back: returning(to: current),
            handed: carry.page.map { (
                landingBefore?.route.room ?? current,
                $0,
                driver(current)?.accent ?? Theme.Colors.ink
            ) }
        )
    }

    private var stamp: RoomContentCache.Stamp {
        .init(revision: model.revision, dark: scheme == .dark, minute: minute)
    }

    /// How long Home rests before the room in front is made ready (the wheel has settled by then), and when it stops
    /// keeping it so: a phone left lying there does nothing more.
    private static let readyAfter = 0.6
    private static let readyUntil = 150.0

    /// The room in front on the wheel loads while nothing moves, so its opening has only the motion to do.
    private func wireRest() {
        stage.rests = { rested in
            // The wheel has no rows until the private words are judged, so nothing loads before that either.
            guard onBridge, rested >= Self.readyAfter, rested < Self.readyUntil,
                  !ProcessInfo.processInfo.isLowPowerModeEnabled,
                  let room = stage.front.flatMap({ ShellRoomIDs.room(for: $0) }), room != DocumentRoom.room,
                  let driver = drivers[room] else { return }
            cache.prepare(room, stamp: stamp, touches: stage.touches) {
                ShellProbe.say("made ready: \(room)")
                return driver.content(model: model, scheme: scheme)
            }
        }
    }

    private func returning(to room: String) -> (room: String, thing: RoomBack, accent: Color)? {
        guard comingBack.meets(room), let driver = driver(room), let thing = driver.comingBack(model: model)
        else { return nil }
        return (room, thing, driver.accent)
    }

    /// The room being entered or left: its flip order for the mosaic's tiles.
    private var flipOrder: KeystoneFlip {
        let room = navigator.stack.first { $0.room != BridgeRoomContent.room }?.room
            ?? navigator.change?.from.room ?? NotesRoomContent.room
        return driver(room)?.flip ?? .rows
    }

    private func scene(_ key: String) -> AnyView {
        if key.hasPrefix("bridge.") {
            return AnyView(BridgeRoomContent.draw(key, stage: stage))
        }
        let room = String(key.split(separator: ".").first ?? "")
        return drivers[room]?.scene(key) ?? AnyView(EmptyView())
    }

    private func backdrop(_ driver: (any ShellRoomDriver)?) -> some View {
        ZStack {
            if let page = driver?.backdrop {
                page
            } else {
                ThemedBackground()
            }
            if field.mounted {
                BridgeField(stage: stage)
                    .environment(\.mosaicHolds, field.isLeaving)
                    .modifier(FieldFlip(
                        time: field.time,
                        entering: field.entering,
                        plain: field.plain,
                        flip: field.flip
                    ))
            }
        }
    }

    /// Tess: on Bridge her own layer (the mosaic's); in a room her soul in the room's colour, whose double tap goes
    /// back to Bridge.
    @ViewBuilder
    private func tess(_ driver: (any ShellRoomDriver)?) -> some View {
        if onBridge, stage.layerOn, HomeMosaic.appsListIsOn {
            BridgeTess(stage: stage)
        } else {
            BottomChrome(onSoulDoubleTap: { toBridge() }, room: onBridge ? nil : driver?.tessRoom,
                         pageScheme: onBridge ? nil : driver?.scheme,
                         opening: driver?.tessLine(on: navigator.route), saysClaude: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                // She waits behind the keyboard while he types in the room itself (sheet 399).
                .ignoresSafeArea((driver as? ChartRoomDriver)?.chart.typed == nil ? [] : .keyboard, edges: .bottom)
        }
    }

    /// His question on its way from the room to Tess: to her corner, or to where she stands in her open layer.
    @ViewBuilder
    private var flight: some View {
        if let flight = model.roomTalk.flight {
            GeometryReader { proxy in
                let size = proxy.size
                RoomPassFlight(flight: flight, to: stage.tessOpen
                    ? CGPoint(x: size.width / 2, y: size.height - TessLayerShape.openRise)
                    : CGPoint(x: size.width - 48, y: size.height - 50))
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .id(flight.id)
        }
    }

    // MARK: Intents and opening rooms

    /// His own tap: Tess hears which thing it was ("this" means it for a while), then it plays.
    private func tapped(_ intent: ShellIntent) {
        if let touch = ShellTess.touched(intent, on: content().screen(for: navigator.route, state: navigator.state)) {
            model.tessScreen.touched(touch.place, touch.id)
        }
        handle(intent)
    }

    /// Tess reads the screen the shell draws, and her view changes play as his taps do.
    private func wireTess() {
        model.tessScreen.read = {
            guard !ShellTess.isCovered(model) else { return nil }
            let route = navigator.route, state = navigator.state
            // The room's facts load with its content, and its hook reads them, so the content comes first.
            let screen = content().screen(for: route, state: state)
            let hook = onBridge ? stage.tessHook : driver(route.room)?.tessHook ?? TessRoomHook()
            return TessScreenMap(screen: screen, route: route, state: state, store: model.store,
                                 classes: model.classes, hook: hook, touch: model.tessScreen.touch)
        }
        model.tessScreen.play = { ShellTess.play($0, navigator: navigator, handle: handle) }
        model.tessScreen.hear = { sentence in
            guard !ShellTess.isCovered(model) else { return false }
            if onBridge {
                // "I have 20 minutes" is Home's slide, said (sheet 429).
                guard let minutes = SpokenHands.minutesFree(in: sentence) else { return false }
                stage.hasFree(minutes: minutes)
                return true
            }
            return driver(navigator.route.room)?.hear(sentence) ?? false
        }
        model.tessScreen.openMade = { id in !ShellTess.isCovered(model) && openMade(id) }
        model.tessScreen.dismiss = { drivers[navigator.route.room]?.handle(.back, navigator: navigator) ?? false }
    }

    private func handle(_ intent: ShellIntent) {
        if let page = carry.page, handle(intent, holding: page) {
            return
        }
        if case let .action(id) = intent, let act = RoomTalk.FootAction(rawValue: id) {
            switch act {
            case .stop: model.stopAsk()
            case .goOn:
                if onBridge, stage.layerOn {
                    stage.goesOn()
                } else {
                    model.goOn()
                }
            case .again: model.askRoomAgain()
            case .key: model.roomTalk.openSettings()
            }
            return
        }
        let room = navigator.route.room
        if let driver = driver(room), driver.handle(intent, navigator: navigator) {
            // The one thing, or a door: either brings the whole room back.
            switch intent {
            case .action, .openItem, .openDoor: comingBack.met(room)
            case .back, .done, .notNow: break
            }
            // What a tap changes inside a room's driver (a pick, a filter) is not always the model's.
            cache.invalidate(driver.room)
            return
        }
        if case let .openItem(id) = intent, onBridge {
            stage.openShown(id)
        } else if intent == .back {
            navigator.pop()
        }
    }

    // MARK: A thing handed to Tess (sheet 428)

    private func wireCarry() {
        carry.holds = { id in driver(navigator.route.room)?.held(id) != nil }
        carry.ask = { id in driver(navigator.route.room)?.held(id).flatMap { model.handed($0) } }
        carry.tess = { model.soul.dockCentre }
        carry.looks = { model.soul.follow($0) }
        carry.took = {
            model.soul.takeWord()
            var state = navigator.state
            landingBefore = (navigator.route, state)
            state.dialFocus = 0
            state.widgetIndex = 0
            navigator.state = state
        }
        model.tessScreen.holding = { phrase in
            guard let page = carry.page, let line = model.said(phrase, about: page.handed) else { return nil }
            putAway()
            return line
        }
    }

    /// What the page of a held thing does itself: back, its questions, its foot. Its name opens the thing as usual.
    private func handle(_ intent: ShellIntent, holding page: HandedPage) -> Bool {
        switch intent {
        case .back:
            putAway()
        case let .openDoor(id) where id.hasPrefix(HandedPage.askPrefix):
            break
        case .action(HandedPage.openID):
            putAway()
            handle(.openItem(page.word.id))
        case let .action(id):
            guard let saying = page.saying(id) else { return false }
            putAway()
            say(saying)
        case .openDoor, .openItem, .done, .notNow:
            return false
        }
        return true
    }

    /// Does what he could have said, with her line and its Undo.
    private func say(_ saying: Handed.Saying) {
        Task { @MainActor in
            let before = model.pendingCapture?.id
            let line = await model.say(saying)
            guard !line.isEmpty else { return }
            // Words for Tess may only have asked something: then there is nothing to take back.
            if let now = model.pendingCapture?.id, now != before {
                TessVoice.shared.say(line, taking: model.newestCapture, in: model, holds: .seconds(10))
            } else {
                TessVoice.shared.say(line)
            }
        }
    }

    /// The landing as it was before she took the thing.
    private func putAway() {
        guard carry.page != nil else { return }
        carry.putAway()
        if let landingBefore, navigator.stack.contains(landingBefore.route) {
            navigator.setState(landingBefore.state, for: landingBefore.route)
        }
        landingBefore = nil
    }

    /// The second tap of a double tap on the word for back belongs to leaving, so Home takes touches a moment later.
    private func letLastTapGo() {
        justLeft = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.doubleTap))
            justLeft = false
        }
    }

    /// A little over the longest double tap.
    private static let doubleTap = 0.45

    private func toBridge() {
        while navigator.canPop {
            navigator.pop()
        }
    }

    /// How long he was away, by the one rule Home and the rooms share.
    private func noteReturn() {
        let now = AppClock.now
        comingBack.opened(daysAway: DaysAway.shared.days(engine: model.engine, at: now),
                          today: TesseraDay().today(now))
    }

    private func wire() {
        stage.model = model
        stage.openInShell = { link in
            guard let room = ShellRoomIDs.room(for: link), drivers[room] != nil else { return false }
            enter(room)
            return true
        }
        stage.openDoorInShell = { door in openDoor(door) }
    }

    private func openDoor(_ door: HomeV2Door) -> Bool {
        guard let room = ShellRoomIDs.room(for: door), drivers[room] != nil else { return false }
        enter(room)
        return true
    }

    private func openMade(_ id: UUID) -> Bool {
        let room = MadeRooms.Room.route(id)
        guard driver(room) != nil else { return false }
        enter(room)
        return true
    }

    /// Bridge to a room: its landing, from Bridge's level (a room opened from a room's page goes back to Bridge
    /// first, so back always lands on Bridge).
    private func enter(_ room: String) {
        guard navigator.route.room != room else { return }
        if navigator.route.room != BridgeRoomContent.room {
            toBridge()
        }
        navigator.push(.landing(room))
    }
}

// MARK: - The field's half of the flip

private extension RootShellHost {
    /// Starts the field's half of the flip: away in the room's order when a room opens, back in when Bridge returns.
    /// Reduce Motion: a 150 ms cross-fade.
    func moveField(toBridge: Bool) {
        if toBridge, field.isLeaving, let began = field.began {
            turnFieldBack(after: began)
            return
        }
        field.flip = flipOrder
        field.token += 1
        let mine = field.token
        field.mounted = true
        field.entering = toBridge
        field.plain = reduceMotion
        field.time = 0
        field.began = toBridge ? nil : ContinuousClock.now
        let duration = reduceMotion ? ShellTiming.reducedFade : TileFlipTransition.whole
        Task { @MainActor in
            await Task.yield()
            guard field.token == mine else { return }
            withAnimation(MotionPolicy.resolve(.linear(duration: duration), reduceMotion: false)) { field.time = 1 }
            guard !toBridge else { return }
            try? await Task.sleep(for: .seconds(duration))
            if field.token == mine {
                field.mounted = false
                field.began = nil
            }
        }
    }

    /// Back before the tiles were all away: they turn back from where they are, in the time they took to get there.
    func turnFieldBack(after began: ContinuousClock.Instant) {
        field.token += 1
        field.began = nil
        let mine = field.token
        let whole = field.plain ? ShellTiming.reducedFade : TileFlipTransition.whole
        let gone = (ContinuousClock.now - began) / .seconds(1)
        let duration = min(max(gone, 0.05), whole)
        withAnimation(MotionPolicy.resolve(.linear(duration: duration), reduceMotion: false)) { field.time = 0 }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(duration))
            guard field.token == mine else { return }
            // The same picture, said the way Home at rest says it.
            field.entering = true
            field.time = 1
        }
    }
}

/// The mosaic's pixels leaving Bridge (and coming back): outside the keystone they fade; inside it the tiles turn
/// away in the room's order (sheet 283 v4, the flip), or turn back in on the way back.
struct FieldState {
    var mounted = true
    var time = 1.0
    var entering = true
    var plain = false
    var flip = KeystoneFlip.rows
    var token = 0
    /// When the tiles began to leave, while they still do.
    var began: ContinuousClock.Instant?

    /// The tiles are turning away under a room that opens.
    var isLeaving: Bool {
        mounted && !entering
    }
}

/// The field's mask during the flip.
struct FieldFlip: ViewModifier, Animatable {
    var time: Double
    let entering: Bool
    var plain = false
    let flip: KeystoneFlip

    nonisolated var animatableData: Double {
        get { time }
        set { time = newValue }
    }

    func body(content: Content) -> some View {
        if plain {
            content.opacity(entering ? time : 1 - time)
        } else {
            tiles(content)
        }
    }

    private func tiles(_ content: Content) -> some View {
        content.mask {
            GeometryReader { proxy in
                let scale = max(0.86, min(1.1, proxy.size.height / 874))
                let dx = (proxy.size.width - 402) / 2
                let slot = LandingPlace.keystone.frame
                let rect = CGRect(x: slot.minX + dx, y: slot.minY * scale, width: slot.width, height: slot.height)
                Canvas { context, size in
                    // Outside the slot the field fades with the change.
                    // It is gone before the room's words arrive, and comes back once they have left.
                    let gone = ShellTiming.contentOut / TileFlipTransition.whole
                    let back = ShellTiming.roomArrive / TileFlipTransition.whole
                    let outside = entering ? min(1, max(0, (time - back) / (1 - back))) : max(0, 1 - time / gone)
                    var around = Path(CGRect(origin: .zero, size: size))
                    around.addRect(rect)
                    context.fill(around, with: .color(.black.opacity(outside)), style: FillStyle(eoFill: true))
                    let width = rect.width / CGFloat(TileFlipTransition.columns)
                    let height = rect.height / CGFloat(TileFlipTransition.rows)
                    for row in 0 ..< TileFlipTransition.rows {
                        for column in 0 ..< TileFlipTransition.columns {
                            let turned = TileFlipTransition.progress(column: column, row: row,
                                                                     flip: flip, time: time, entering: entering)
                            // Leaving, the tile turns away; coming back, the page's tile over it turns away.
                            let open = entering ? sin(.pi / 2 * turned) : cos(.pi / 2 * turned)
                            let tile = height * open
                            context.fill(Path(CGRect(x: rect.minX + CGFloat(column) * width,
                                                     y: rect.minY + CGFloat(row) * height + (height - tile) / 2,
                                                     width: width + 0.5, height: tile)), with: .color(.black))
                        }
                    }
                }
            }
        }
    }
}

/// A room that forces its page's colour scheme (Lookout's plate) wears it inside the shell too.
private struct SchemeOverride: ViewModifier {
    let scheme: ColorScheme?

    func body(content: Content) -> some View {
        if let scheme {
            content.environment(\.colorScheme, scheme)
        } else {
            content
        }
    }
}
