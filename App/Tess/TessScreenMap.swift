import Foundation
import TesseraCore
import TesseraTess

// What Tess knows about the screen he is on, and how her view changes come back to it
// (docs/ai/harness/tess-screen.md). The mapper reads the same `Screen` the shell draws, so the two never disagree.
// Pure: no views and no navigator; the shell hands it values and plays what it returns.

/// One thing on screen as Tess reads it, when the row's own id doesn't say enough. A room returns it from its hook.
struct TessShown: Equatable {
    /// The id the shell hands back on a tap (`ShellIntent.openItem`).
    var id: String
    /// The object behind it, when there is one: "done" and "open this" carry it.
    var object: UUID?
    /// The words he reads; nil keeps the payload's own.
    var name: String?
    /// What it is, when it isn't an object ("lift", "total"); an object's class says it otherwise.
    var kind: String?

    init(id: String, object: UUID? = nil, name: String? = nil, kind: String? = nil) {
        self.id = id
        self.object = object
        self.name = name
        self.kind = kind
    }
}

/// What a room may add to the mapper. Both are optional: a row whose id holds an object's id needs neither.
struct TessRoomHook {
    /// The thing behind a row id that isn't an object's id ("today" on the Deck is the day's routine).
    var shown: (_ id: String, _ place: Place) -> TessShown? = { _, _ in nil }
    /// What a keystone the room draws itself (`SlotPayload.scene`) shows.
    var keystone: [TessShown] = []
    /// For a screen with several scenes (Bridge): what each place shows. `keystone` fills only the keystone place,
    /// and a scene place listed in neither has nothing to read.
    var scenes: [Place: [TessShown]] = [:]
}

/// What he touched last on the shell, so "this" means it for 30 s.
struct TessScreenTouch: Equatable {
    var place: Place
    var id: String
    var at: Date
}

@MainActor
struct TessScreenMap {
    /// What the shell does for one of her calls.
    enum Play: Equatable {
        /// The same intent a tap sends: the room's own handling, so her open is his open.
        case intent(ShellIntent)
        /// Turn the switcher; nil leaves that axis where it is.
        case window(across: Int?, vertical: Int?)
    }

    private struct Row {
        var id: String
        var item: ElementItem
    }

    let frame: TessFrame
    /// The object whose own page is open: what "it" is. Nil on a landing, a door's page and a page about no object.
    let open: UUID?
    private var rows: [Place: [Row]] = [:]
    private var doors: [DialDoor] = []
    private var across: [String] = []
    private var vertical: [String] = []

    /// - screen, route, state: what the shell draws now (`RoomContent.screen(for:state:)` and the navigator's).
    /// - hook: the room's additions.
    init(screen: Screen, route: ShellRoute, state: RoomState, store: ObjectStore,
         classes: [SystemCatalog.Key: ClassDef], hook: TessRoomHook = TessRoomHook(), touch: TessScreenTouch? = nil,
         now: Date = AppClock.now)
    {
        var rows: [Place: [Row]] = [:]
        var focus: [Place: Int] = [:]
        var door = route.door
        let reader = Reader(store: store, classes: classes, hook: hook)

        for (place, slot) in screen.slots {
            switch slot.payload {
            case let .switcher(across, vertical):
                self.across = across
                self.vertical = vertical
                rows[place] = across.map { Row(id: $0, item: ElementItem(kind: "window", name: $0)) }
                focus[place] = across.indices.contains(state.switcherIndex) ? state.switcherIndex : 0
            case let .widget(items):
                rows[place] = items.map { item in
                    let big = [item.big, item.unit ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
                    return reader.row(item.id, place, name: big, facts: [item.header, item.middle, item.small])
                }
                focus[place] = items.indices.contains(state.widgetIndex) ? state.widgetIndex : 0
            case let .dial(doors) where !doors.isEmpty:
                self.doors = doors
                rows[place] = doors.map { door in
                    Row(id: door.id, item: ElementItem(kind: "door", name: door.name,
                                                       facts: Reader.facts([door.count ?? "", door.label ?? ""])))
                }
                focus[place] = ((state.dialFocus % doors.count) + doors.count) % doors.count
            case let .wall(words, _):
                rows[place] = words.map { reader.row($0.id, place, name: $0.text) }
            case .scene:
                let shownHere = hook.scenes[place] ?? (place == .keystone ? hook.keystone : [])
                rows[place] = shownHere.map { reader.row($0.id, place, name: $0.name ?? "", shown: $0) }
            case let .list(list):
                rows[place] = list.map { reader.row($0.id, place, name: $0.title, facts: [$0.detail],
                                                    isPrivate: $0.isPrivate) }
            case let .ranked(page):
                rows[place] = page.rows.filter { $0.id != page.moreID }.map { row in
                    let value = [row.value, row.unit].filter { !$0.isEmpty }.joined(separator: " ")
                    return reader.row(row.id, place, name: row.title, facts: [value, row.sub],
                                      isPrivate: row.isPrivate)
                }
            case let .item(page):
                // An item page is about one thing: the page's only item, and what "this" means.
                guard let id = route.item else { break }
                var name = ""
                if case let .pageTitle(title)? = screen[.doorTitle]?.payload {
                    name = title.name
                }
                let facts = page.facts.map { fact in
                    [fact.number, fact.unit, fact.label].filter { !$0.isEmpty }.joined(separator: " ")
                }
                rows[place] = [reader.row(id, place, name: name, facts: facts)]
                focus[place] = 0
            case let .pageTitle(title) where !title.isItem:
                door = title.name
            case let .doorTitle(name, _, _):
                door = name
            default:
                break
            }
        }

        let elements = Place.allCases.compactMap { place -> ElementMeaning? in
            guard screen[place] != nil || place == .tess, let named = ElementPlace(rawValue: place.rawValue)
            else { return nil }
            // The shell can't draw a new look yet, so she isn't offered one.
            let calls = ElementCatalog.calls(room: route.room, place: named)
                .filter { !LookWords.calls.contains($0.name) }
            let items = rows[place]?.map(\.item) ?? []
            return items.isEmpty && calls.isEmpty ? nil
                : ElementMeaning(place: named, items: items, focus: items.isEmpty ? nil : focus[place], calls: calls)
        }
        let words = [Self.word(across, state.switcherIndex), Self.word(vertical, state.switcherVerticalIndex)]
            .compactMap(\.self)
        var touched: TessFrame.Touch?
        if let touch, let place = ElementPlace(rawValue: touch.place.rawValue),
           let row = rows[touch.place]?.first(where: { $0.id == touch.id })
        {
            touched = TessFrame.Touch(place: place, item: row.item, at: touch.at)
        }
        self.rows = rows
        open = route.item.flatMap(Self.objectID)
        frame = TessFrame(room: route.room, level: route.level, door: door,
                          window: words.isEmpty ? nil : words.joined(separator: ", "), elements: elements,
                          touch: touched, now: now)
    }

    /// What the shell should do for one of her calls; nil when nothing on this screen answers it, so nothing moves.
    func play(_ call: TesseraTess.ShellIntent) -> Play? {
        switch call.call {
        case "goBack":
            return .intent(.back)
        case "openItem":
            let name = call.arguments["item"] ?? ""
            let all = Place.allCases.flatMap { rows[$0] ?? [] }.filter { $0.item.kind != "window" }
            let row = all.first { call.object != nil && $0.item.id == call.object }
                ?? all.first { Self.same($0.item.name, name) }
            guard let row else { return nil }
            return .intent(row.item.kind == "door" ? .openDoor(row.id) : .openItem(row.id))
        case "openDoor":
            let name = call.arguments["door"] ?? ""
            return doors.first { Self.same($0.name, name) || Self.same($0.id, name) }.map { .intent(.openDoor($0.id)) }
        case "showWindow":
            let name = call.arguments["window"] ?? ""
            if let index = across.firstIndex(where: { Self.same($0, name) }) {
                return .window(across: index, vertical: nil)
            }
            return vertical.firstIndex { Self.same($0, name) }.map { .window(across: nil, vertical: $0) }
        default:
            return nil
        }
    }

    private static func word(_ words: [String], _ index: Int) -> String? {
        words.indices.contains(index) ? words[index] : words.first
    }

    private static func same(_ one: String, _ other: String) -> Bool {
        !other.isEmpty && one.compare(other, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    /// Turns a row into the item Tess reads: the object behind it, its class word, its shown name and its facts.
    @MainActor
    private struct Reader {
        let store: ObjectStore
        let classes: [SystemCatalog.Key: ClassDef]
        let hook: TessRoomHook

        func row(_ id: String, _ place: Place, name: String, facts: [String] = [], isPrivate: Bool = false,
                 shown given: TessShown? = nil) -> Row
        {
            let shown = given ?? hook.shown(id, place)
            let object = (shown?.object ?? TessScreenMap.objectID(in: id)).flatMap { store.object(id: $0) }
                .flatMap { $0.isDeleted ? nil : $0 }
            let label = object.flatMap { ObjectPrivacy.shownLabel(of: $0, in: store, classes: classes) }
            let kind = shown?.kind ?? object?.classDef?.name.lowercased() ?? "item"
            // Strict lets out only a named thing it knows; anything else (a total, a day's words) stays on the phone.
            let open = object.map { !TessAskRouter.isUnnameable($0, classes: classes) } ?? false
            let taint: Taint = open ? .claudeSafe : .deviceOnly
            let hidden = isPrivate || label != nil
            return Row(id: id, item: ElementItem(id: object?.id, kind: kind, name: label ?? shown?.name ?? name,
                                                 isPrivate: hidden, taint: taint,
                                                 facts: hidden ? [] : Self.facts(facts, taint: taint)))
        }

        static func facts(_ lines: [String], taint: Taint = .claudeSafe) -> [ElementFact] {
            lines.filter { !$0.isEmpty }.map { ElementFact($0, taint: taint) }
        }
    }

    /// The object's id inside a row id ("best:<id>#b", "routine:<id>", or the id alone).
    static func objectID(in id: String) -> UUID? {
        if let whole = UUID(uuidString: id) {
            return whole
        }
        guard let match = id.firstMatch(of: /[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}/)
        else { return nil }
        return UUID(uuidString: String(match.0))
    }
}

/// The one link between the standing shell and Tess, held by `AppModel`. The shell sets `read` and `play` while it is
/// on screen and calls `touched` on every tap that lands on an item; with nothing set, Tess answers as before.
@MainActor
final class TessScreen {
    /// The screen as it is now; nil when something covers the shell.
    var read: (() -> TessScreenMap?)?
    /// Plays one of her view changes.
    var play: ((TessScreenMap.Play) -> Void)?
    /// The room on screen, when it builds itself from what he says: true when it took the sentence.
    var hear: ((String) -> Bool)?
    /// Opens the room of a thing he made, from any screen.
    var openMade: ((UUID) -> Bool)?
    /// Tess holds a thing he handed her (sheet 428): her line when his words were about it, else nil.
    var holding: ((String) -> String?)?
    /// Takes down a page the room itself put over the shell; false when there is none.
    var dismiss: (() -> Bool)?
    private(set) var touch: TessScreenTouch?

    func touched(_ place: Place, _ id: String) {
        touch = TessScreenTouch(place: place, id: id, at: AppClock.now)
    }

    /// Plays what her answer called for on the screen she was asked from. If he has moved on while she was thinking,
    /// nothing moves under him.
    func answer(_ calls: [TesseraTess.ShellIntent], on map: TessScreenMap?) {
        // Over a room's own page there is no map, and "go back" still means leave that page.
        if calls.contains(where: { $0.call == "goBack" }), dismiss?() == true {
            return
        }
        guard let map else { return }
        if let now = read?()?.frame, now.room != map.frame.room || now.level != map.frame.level
            || now.door != map.frame.door
        {
            return
        }
        for call in calls {
            if let step = map.play(call) {
                play?(step)
            }
        }
    }
}
