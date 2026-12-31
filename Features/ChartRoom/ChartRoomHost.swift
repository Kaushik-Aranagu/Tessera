import SwiftUI
import TesseraCore

// The Chart room in the standing shell (R1 spec section 6), behind the `chartRoom` feature flag (Everywhere, ships
// On). The room is experimental: everything stays behind the flag, and Builder B's pages are untouched.

enum ChartRoomFlag {
    static let id = "chartRoom"

    /// On unless he turned it Off in Developer mode; a unit-test host and a demo keep it On (the room is the same).
    static var isOn: Bool {
        guard FeatureFlagStore.usesFlags else { return true }
        return FeatureFlagStore.isOn(id) ?? true
    }
}

extension ChartRoomModel {
    /// Sample plants go only into the sample's own store, or the simulator's (`-demo`, `-resetChart`: flags the phone
    /// ignores). His own store never gets them.
    static func seeds(in app: AppModel) -> Bool {
        !Rehearsal.isOn && (app.isSample || AppModel.isDemo || LaunchFlags.has("-resetChart"))
    }

    /// Free sentences go to Tess wherever she is live. The simulator's scripted room (`-resetChart`) and a demo keep
    /// the canned ones, so nothing is sent from there.
    static func listens(in app: AppModel) -> Bool {
        Rehearsal.isOn || (app.tessLive != nil && !LaunchFlags.has("-resetChart"))
    }

    /// Joins the room to her: the Say word opens the place he speaks and writes everywhere, and what he says there
    /// comes back through `tell`.
    func listen(in app: AppModel) {
        guard listener == nil, Self.listens(in: app) else { return }
        listener = { [weak app] sentence, room, picked in
            guard let app else { return .init(result: .noAnswer) }
            guard !Rehearsal.isOn else {
                return await Rehearsal.answer(sentence, room: room, picked: picked, engine: app.engine)
            }
            return await app.tellRoom(sentence, room: room, picked: picked)
        }
        openEars = { [weak app, weak self] in
            guard let app else { return }
            // A sentence that was stopped, or that never reached her, is there to send again.
            if app.commandDraft.isEmpty, let again = self?.retry {
                app.commandDraft = again
            }
            withTesseraAnimation(reduceMotion: self?.reduceMotion ?? false) { app.isCommandExpanded = true }
        }
    }

    /// The one live model: kept on this iPhone (`chartRoom.document`), and `-resetChart` on the simulator starts blank.
    static func live() -> ChartRoomModel {
        let defaults = UserDefaults.standard
        if LaunchFlags.has("-resetChart") {
            defaults.removeObject(forKey: defaultsKey)
            defaults.removeObject(forKey: cursorKey)
        }
        let model = ChartRoomModel(defaults: defaults)
        // Simulator stills: `-chartSentences N` sets the first N canned sentences, `-chartFixture` loads Core's room.
        if LaunchFlags.has("-chartPlantDoors") {
            // Simulator stills and UI tests: a plant room with one door per plant (sheet 375).
            var doc = ChartDoc(name: "Chart room", color: "olive")
            doc.parts = [
                ChartPart(id: "title", kind: .title, place: "title", props: ["text": .text("Plants")]),
                ChartPart(id: "row", kind: .row, place: "keystone",
                          props: ["big": .text("lastWatered"), "sort": .text("-daysSince(lastWatered)")],
                          bind: "Plant"),
                ChartPart(id: "glow", kind: .top, place: "keystone",
                          props: ["on": .text("row"), "field": .text("lastWatered")]),
                ChartPart(id: "doors", kind: .doors, place: "dial",
                          props: ["summary": .text("waterEvery"), "sort": .text("-daysSince(lastWatered)")],
                          bind: "Plant"),
            ]
            model.load(doc)
        } else if LaunchFlags.has("-chartFixture") {
            var doc = ChartDoc(RoomFixture.chart)
            doc.color = "olive"
            model.load(doc)
        } else if let count = LaunchFlags.value(after: "-chartSentences").flatMap(Int.init) {
            model.setSentences(count)
        }
        return model
    }
}

/// The Chart room as the root shell holds it beside Bridge.
@MainActor
@Observable
final class ChartRoomDriver: ShellRoomDriver {
    /// "chart" for the empty room, "chart:" and the room's id for a thing he made.
    let room: String
    private let home: String
    let tessRoom: AppID? = nil
    let flip = KeystoneFlip.rows
    /// Its glyphs come from the Watch's own drawings (a watering can, a grove): the vetted set for a plant room.
    let glyphRoom: GlyphKind.Room? = .watch
    var accent: Color {
        // A new thing wears its own color from the moment it has a name.
        ChartRoomSummary.color(chart.shown.color)
    }

    init(route: String = DocumentRoom.room, named home: String = ChartRoomModel.blank.name) {
        room = route
        self.home = home
    }

    /// Made on first use, so the drivers the shell builds and drops never reset a built room.
    @ObservationIgnored private(set) lazy var chart = room == DocumentRoom.room ? ChartRoomModel.live()
        : ChartRoomModel(named: home)

    func content(model: AppModel, scheme _: ColorScheme) -> any RoomContent {
        chart.attach(model.engine, seedsPlants: ChartRoomModel.seeds(in: model))
        chart.listen(in: model)
        chart.onSmile = { [weak soul = model.soul] in soul?.smileOnce() }
        chart.onSmileEnd = { [weak soul = model.soul] in soul?.smileEnds() }
        // The detail lines give up their place to the line he is typing.
        let nodes = chart.typed == nil ? chart.nodes : chart.nodes.filter { ![.widget, .glyph].contains($0.key) }
        let below = navigator.flatMap { $0.stack.dropLast().last { $0.room != room }?.room }
        return DocumentRoom(nodes: nodes, ghost: chart.ghostPlaces, accent: accent, sayObject: chart.sayObject,
                            footSteps: chart.historyFoot ?? chart.replayFoot ?? chart.voiceFoot,
                            made: chart.madeRooms, pages: chart.pages(for: navigator?.route),
                            back: below == DocumentRoom.room ? ChartRoomModel.blank.name : "Bridge",
                            look: chart.shown.look)
    }

    /// Where the shell is, so only the open door's page is read.
    @ObservationIgnored weak var navigator: ShellNavigator?

    /// The object whose page a door opened (a sheet over the shell).
    var opened: ObjectStop?

    func handle(_ intent: ShellIntent, navigator: ShellNavigator) -> Bool {
        switch intent {
        case .back: return false
        case let .openDoor(id) where MadeRooms.Room.id(of: id) != nil: navigator.push(.landing(id))
        case let .openDoor(id): open(id, navigator)
        case let .openItem(id) where id.hasPrefix(MadeRoomPages.keepPrefix):
            navigator.push(.item(room, navigator.route.door ?? TrackedPages.keepsID, id))
        case let .openItem(id): opened = chart.touched(item: id)
        case let .action(id) where id.hasPrefix("out:"): chart.setKeep(String(id.dropFirst(4)), out: true)
        case let .action(id) where id.hasPrefix("back:"): chart.setKeep(String(id.dropFirst(5)), out: false)
        case let .action(id):
            // What he says next lands in the room itself, so he goes back up to see it.
            while navigator.route.level > 0, navigator.canPop {
                navigator.pop()
            }
            // The name is typed on the landing, where the detail is seen taking it.
            if id.hasPrefix("name:") {
                chart.typeName(of: String(id.dropFirst(5)))
            } else {
                run(id, chart)
            }
        default: break
        }
        return true
    }

    private func open(_ door: String, _ navigator: ShellNavigator) {
        guard let pages = chart.pages(for: nil), let found = pages.doors.first(where: { $0.id == door }) else {
            opened = ChartDoors.stop(door, chart)
            return
        }
        if case let .thing(id) = found.kind {
            opened = ObjectStop(id: id)
        } else if chart.pending == nil {
            navigator.push(.door(room, door))
        }
    }

    func hear(_ sentence: String) -> Bool {
        chart.tell(sentence)
    }

    func entered(navigator: ShellNavigator) {
        chart.arrive()
        if let id = MadeRooms.Room.id(of: room) {
            MadeRoomsOpened.mark(id)
        }
        // The first open of a restored room replays how it was made (sheet 372).
        chart.openIfOwed()
        Rehearsal.play(in: chart)
        // A taken-down room goes: the empty room dissolves over Bridge, and the dial has one row less.
        chart.onArchived = { [weak navigator] in
            while navigator?.canPop == true {
                navigator?.pop()
            }
        }
    }

    func overlay(navigator _: ShellNavigator) -> AnyView {
        AnyView(ChartRoomLayer(model: chart))
    }

    func presenter() -> AnyView {
        AnyView(ChartRoomPresenter(driver: self))
    }
}

/// An object's page opened from a door.
struct ObjectStop: Identifiable, Hashable {
    let id: UUID
}

enum ChartDoors {
    /// The door the dial names ("chart.door.2") to the object it opens.
    @MainActor
    static func stop(_ door: String, _ chart: ChartRoomModel) -> ObjectStop? {
        guard let index = door.split(separator: ".").last.flatMap({ Int($0) }),
              let object = chart.doorObject(at: index)
        else { return nil }
        return ObjectStop(id: object)
    }
}

private struct ChartRoomPresenter: View {
    @Bindable var driver: ChartRoomDriver

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .sheet(item: $driver.opened) { stop in
                NavigationStack { ObjectPage(route: .object(stop.id)) }
            }
    }
}

/// What the action word's steps do.
@MainActor
func run(_ step: String, _ chart: ChartRoomModel) {
    if step == "say" {
        chart.saySomething()
    } else if step == "stop" {
        chart.touchWords()
    } else if step == "again" {
        chart.again()
    } else if step == "skip" {
        chart.skipReplay()
    } else if step == "close" {
        chart.closeHistory()
    } else if step == "goback" {
        chart.goBack()
    } else if step.hasPrefix("does:") {
        chart.does(String(step.dropFirst(5)))
    }
}

/// The Chart room opened on its own (`-shellRoom chart` on the simulator): the same shell and layer as the root's.
struct ChartShellHost: View {
    @Environment(AppModel.self) private var app
    @State private var navigator = ShellNavigator(root: .landing(DocumentRoom.room))
    @State private var chart = ChartRoomModel.live()
    @State private var opened: ObjectStop?

    var body: some View {
        let _ = app.revision
        let _ = chart.attach(app.engine, seedsPlants: ChartRoomModel.seeds(in: app))
        ShellView(
            room: DocumentRoom(
                nodes: chart.nodes,
                ghost: chart.ghostPlaces,
                sayObject: chart.sayObject,
                footSteps: chart.historyFoot ?? chart.replayFoot,
                look: chart.shown.look
            ),
            navigator: navigator,
            accent: ChartRoomSummary.color(chart.document.color)
        ) { intent in
            switch intent {
            case .back: navigator.pop()
            case let .openDoor(id): opened = ChartDoors.stop(id, chart)
            case let .openItem(id): opened = chart.touched(item: id)
            case let .action(id): run(id, chart)
            default: break
            }
        }
        .overlay { ChartRoomLayer(model: chart) }
        .sheet(item: $opened) { stop in
            NavigationStack { ObjectPage(route: .object(stop.id)) }
        }
        .task {
            // Simulator stills: `-chartSay` plays the next sentence 3 s after launch, so a ghost can be photographed.
            if LaunchFlags.has("-chartOpenDoor") {
                try? await Task.sleep(for: .seconds(3))
                opened = ChartDoors.stop("chart.door.0", chart)
                return
            }
            guard LaunchFlags.has("-chartSay") else { return }
            try? await Task.sleep(for: .seconds(3))
            chart.saySomething()
        }
    }
}

extension ChartRoomModel {
    /// The foot while the history is open: Close, and Go back to how it was at 1:18 pm while a version is previewed.
    var historyFoot: [ShellStep]? {
        guard historyOpen else { return nil }
        if let object = goBackObject {
            return [ShellStep(id: "goback", verb: "Go back", object: object), ShellStep(id: "close", verb: "Close")]
        }
        return [ShellStep(id: "close", verb: "Close")]
    }
}
