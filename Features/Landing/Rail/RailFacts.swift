import Foundation
import TesseraCore

/// The tickets on the Galley's rail (sheet 407, ruling G1): tonight's meal, what is to get, the leftover nearest its
/// day and the dishes, each left out when empty.
struct RailFacts: Equatable {
    struct Ticket: Identifiable, Equatable {
        enum Kind: Equatable {
            case meal(UUID?)
            case toGet([UUID])
            case leftover(UUID)
            case dishes
        }

        let id: String
        let kind: Kind
        /// The word at the top of the paper.
        let name: String
        let big: String
        let unit: String
        /// What a wide ticket adds, up to five.
        let lines: [String]
        /// Its one line under the piece.
        let caption: String
        /// Tearing it off marks it done. One that can't be opens instead.
        var tears = true
    }

    var tickets: [Ticket] = []

    static let hint = "Slide along the rail, pull a ticket down when it is done"
    static let empty = "Nothing on the rail"
    static let mostLines = 5

    /// Five lines at most, the last one saying how many more.
    static func lines(_ all: [String]) -> [String] {
        all.count <= mostLines ? all : all.prefix(mostLines - 1) + ["\(all.count - mostLines + 1) more"]
    }

    static func meal(recipe: UUID?, title: String, isPrivate: Bool, start: String?,
                     ingredients: [String]) -> Ticket
    {
        let parts = (start ?? "").split(separator: " ", maxSplits: 1).map(String.init)
        return Ticket(id: "dinner", kind: .meal(recipe), name: isPrivate ? "Tonight" : title,
                      big: parts.first ?? "\(ingredients.count)",
                      unit: parts.isEmpty ? "things" : parts.count > 1 ? "\(parts[1]) start" : "start",
                      lines: isPrivate ? [] : lines(ingredients),
                      caption: isPrivate ? "Private recipe tonight" : "\(title) tonight",
                      tears: recipe != nil && !isPrivate)
    }

    /// The ticket a row of a door page is about: a leftover, the dishes, something to get, or tonight's dish and what
    /// it needs.
    func ticket(forRow id: String) -> String? {
        let of = id.split(separator: ":").first.map(String.init) ?? id
        let ticket = tickets.first { ticket in
            if ticket.id == id {
                return true
            }
            return switch ticket.kind {
            case let .meal(recipe): id == "meal" || of == "need" || recipe.map { id.hasSuffix($0.uuidString) } ?? false
            case let .toGet(items): of == "toget" && items.contains { id.hasSuffix($0.uuidString) }
            case .leftover, .dishes: false
            }
        }
        return ticket?.id
    }

    static func toGet(_ items: [(id: UUID, name: String)]) -> Ticket? {
        guard !items.isEmpty else { return nil }
        return Ticket(id: "toget", kind: .toGet(items.map(\.id)), name: "To get", big: "\(items.count)",
                      unit: items.count == 1 ? "thing" : "things", lines: lines(items.map(\.name)),
                      caption: "To get on the way home")
    }

    static func leftover(id: UUID, what: String, days: Int?, note: String) -> Ticket {
        let isPast = days.map { $0 < 0 } ?? false
        let big = days.map { $0 > 0 ? "\($0)" : isPast ? "past" : "now" } ?? "1"
        let unit = days.map { $0 > 1 ? "days left" : $0 == 1 ? "day left" : isPast ? "its day" : "eat it" } ?? "kept"
        return Ticket(id: "leftover:\(id.uuidString)", kind: .leftover(id), name: what, big: big, unit: unit,
                      lines: note.isEmpty ? [] : [note],
                      caption: note.isEmpty ? what : "\(what), \(note.prefix(1).lowercased() + note.dropFirst())")
    }

    /// The first one still good to eat. Only when none is left, the one that went past its day last.
    static func nearest<Row>(_ rows: [Row], isPast: (Row) -> Bool) -> Row? {
        rows.first { !isPast($0) } ?? rows.last
    }

    static func dishes(waiting: Int, since: String?, minutes: Int) -> Ticket? {
        guard waiting > 0 else { return nil }
        return Ticket(id: "sink", kind: .dishes, name: "Dishes", big: "\(waiting)", unit: "waiting",
                      lines: ["About \(minutes) minutes"],
                      caption: since.map { "In the sink since \($0)" } ?? "In the sink")
    }
}

extension RailFacts {
    @MainActor
    static func load(model: AppModel, dinner: GalleyPass.Dinner?, now: Date, calendar: Calendar = .current) -> Self {
        var facts = Self()
        if let dinner, !cookedToday(dinner.recipe, model: model, now: now) {
            facts.tickets.append(meal(recipe: dinner.recipe, title: dinner.title, isPrivate: dinner.isPrivate,
                                      start: dinner.start, ingredients: dinner.ingredients))
        }
        let wanted = Groceries(store: model.store, classes: model.classes).aisles().flatMap(\.items)
            .filter { !$0.isDone && !ObjectPrivacy.isPrivateWord($0.text, in: model.store) }
            .map { (id: $0.id, name: GalleyPages.capitalized(GroceriesCopy.name($0))) }
        facts.tickets += [toGet(wanted)].compactMap(\.self)
        let kept = Leftovers.rows(store: model.store, now: now, calendar: calendar)
            .filter { !ObjectPrivacy.isPrivateWord($0.what, in: model.store) }
        if let kept = nearest(kept, isPast: { $0.state == .overdue }) {
            let days = kept.goesOutOn.map {
                calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                        to: calendar.startOfDay(for: $0)).day ?? 0
            }
            facts.tickets.append(leftover(id: kept.id, what: kept.what, days: days, note: kept.sub))
        }
        let sink = Sink.facts(store: model.store, now: now)
        facts.tickets += [dishes(waiting: sink.waiting,
                                 since: sink.since.map { Sink.when($0, now: now, calendar: calendar) },
                                 minutes: sink.minutes)].compactMap(\.self)
        return facts
    }

    /// Cooked since the 4 am turnover: its ticket is done with.
    @MainActor
    private static func cookedToday(_ recipe: UUID?, model: AppModel, now: Date) -> Bool {
        guard let recipe else { return false }
        let day = TesseraDay()
        return model.objects(of: .cook).contains { cook in
            guard let at = model.store.value("cookedAt", of: cook)?.dateValue else { return false }
            return day.isSameDay(at, now) && model.store.linkedObjects("recipe", of: cook).first?.id == recipe
        }
    }
}
