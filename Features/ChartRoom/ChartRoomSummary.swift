import SwiftUI
import TesseraCore

/// What Bridge's apps dial reads from the Chart room (sheet 365): nothing about the room is hard-coded there. Before he
/// names it the row says "Chart room" in slate with "Say what it's for"; once named it carries the room's own name and
/// colour, with its live top fact on the right ("Orchid, 6 days"). Pure over a document.
enum ChartRoomSummary {
    static let unnamed = "Chart room"
    static let unnamedLine = "Say what it's for"

    /// The six colors of things he makes, each made once so it equals itself.
    private static let made = RoomColor.roles.filter { RoomKit.madeColors.contains($0.key) }
        .mapValues { Color(light: $0.light, dark: $0.dark ?? $0.light) }

    /// The Theme colour of a colour role (never a hex in a room's document).
    static func color(_ role: String) -> Color {
        switch role {
        case "olive": Theme.Colors.Accent.lists
        case "wine": Theme.Colors.Accent.wine
        case "ink": Theme.Colors.ink
        case "inkSoft": Theme.Colors.inkSecondary
        case "notes", "violet": Theme.Colors.Accent.notes
        case "sage": Theme.Colors.Accent.money
        case "ochre": Theme.Colors.Accent.kitchen
        case "cobalt": Theme.Colors.Accent.training
        case "dusk": Theme.Colors.Accent.routines
        case "rain": Theme.Colors.Accent.rain
        // The six for things he makes (sheet 397), from Core's table.
        case let role where RoomKit.madeColors.contains(role):
            made[role] ?? Theme.Colors.Accent.chart
        default: Theme.Colors.Accent.chart
        }
    }

    /// The room's own name: its title part's words, once it has one.
    static func name(_ doc: ChartDoc) -> String {
        for part in doc.parts where part.kind == .title {
            if let text = part.props.text("text"), !text.isEmpty {
                return PartText.shown(text)
            }
        }
        return unnamed
    }

    /// The live top fact, from the `top` part's bound query: "Orchid, 6 days". Nil when the room has none.
    @MainActor
    static func fact(_ doc: ChartDoc, data: RoomData = DemoRoomData()) -> String? {
        guard let modifier = doc.parts.first(where: { $0.kind == .top }),
              let target = modifier.props.text("on").flatMap({ doc.part($0) }), let bind = target.bind,
              let top = PartResolver.topItem(in: doc, bind: bind, data: { data.items($0) })
        else { return nil }
        let field = modifier.props.text("field") ?? ""
        let value = Int(PartResolver.value(top, field))
        // A number says itself; only a date is a count of days.
        guard top.fields[field] == nil else { return "\(top.name), \(value)" }
        return "\(top.name), \(value) \(value == 1 ? "day" : "days")"
    }

    /// The dial's row from a store: the room that is really in it, with a fact from its own things. Never the document in
    /// defaults, which his store and the sample's would share.
    @MainActor
    static func row(engine: ActionEngine) -> (name: String, color: Color, line: String) {
        let book = RoomBook(store: engine.store, classes: engine.classes)
        guard let room = book.room(named: unnamed) else { return (unnamed, color("slate"), unnamedLine) }
        let doc = ChartDoc(book.document(of: room))
        guard name(doc) != unnamed else { return (unnamed, color("slate"), unnamedLine) }
        return (name(doc), color(doc.color), fact(doc, data: EngineRoomData(engine: engine)) ?? "")
    }

    /// The same for a room with no store (tests, and the canned demo).
    @MainActor
    static func row(defaults: UserDefaults = .standard) -> (name: String, color: Color, line: String) {
        guard let json = defaults.string(forKey: ChartRoomModel.defaultsKey), let doc = try? ChartDoc.decode(json),
              name(doc) != unnamed
        else { return (unnamed, color("slate"), unnamedLine) }
        return (name(doc), color(doc.color), fact(doc) ?? "")
    }
}

extension ChartRoomSummary {
    /// A store's room is down only when it was taken down and none is up: with no room at all the row invites him.
    @MainActor
    static func isUp(engine: ActionEngine) -> Bool {
        let book = RoomBook(store: engine.store, classes: engine.classes)
        return book.room(named: unnamed) != nil || book.takenDownRoom(named: unnamed) == nil
    }

    /// A taken-down room has no row in the dial (the dial's rows are the rooms that are up).
    static func isUp(defaults: UserDefaults = .standard) -> Bool {
        !defaults.bool(forKey: ChartRoomModel.archivedKey)
    }
}
