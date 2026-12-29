import Foundation

/// Something he made, on Home: the thing of one of his own kinds whose day has come or passed ("Fern", last watered
/// six days ago with water every 5 days; "Dune", due back three days ago). It says the day and nothing more: no
/// count of misses, no streak, no number he didn't give.
///
/// Left out rather than masked when anything about it is money, a body fact or a secret, or when it can't be told.
@MainActor
enum OneThingMade {
    /// A thing and the day it was for.
    struct Due {
        let object: ObjectRecord
        /// The date field it reads from ("Last watered", "Due back") and its value.
        let field: ResolvedField
        let date: Date
        /// For a day that comes round: how often, in his words ("Water every 5 days").
        let every: String?
        /// Whole days since it was for; 0 is today.
        let late: Int
    }

    /// Whole words that make a date one to meet, not one that only happened.
    private static let deadlines: Set<String> = [
        "due", "by", "deadline", "expires", "expire", "expiry", "expiration", "renew", "renews", "renewal", "until",
        "return", "returns", "next", "before",
    ]
    /// Whole words that say it is over, as a yes, a choice or a date of its own.
    private static let endings: Set<String> = [
        "done", "returned", "finished", "completed", "complete", "renewed", "cancelled", "canceled", "closed", "sent",
        "over", "gone", "retired", "ended", "back",
    ]

    /// The one that has waited longest, or nil.
    static func thing(engine: ActionEngine, now: Date, calendar: Calendar) -> OneThing? {
        let store = engine.store, classes = engine.classes
        let book = RoomBook(store: store, classes: classes)
        let bind = RoomBind(store: store, classes: classes)
        var seen = Set<UUID>()
        var found: [(due: Due, room: OneThing.MadeRoom)] = []
        for room in book.rooms().sorted(by: { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) })
            where room.title.caseInsensitiveCompare(StartTracking.chartRoom) != .orderedSame
        {
            let document = book.document(of: room)
            guard let lead = TrackedReading.lead(in: document), let name = lead.bind,
                  let kind = bind.classDef(for: name),
                  seen.insert(kind.id).inserted else { continue }
            let title = document.part("title")?.text("text") ?? room.title
            guard isPlain(kind, title: title, in: store, classes: classes) else { continue }
            let made = OneThing.MadeRoom(id: room.id, title: title, color: document.color)
            found += due(of: kind, without: TrackedKind.takenOut(lead), in: store, now: now, calendar: calendar).map { (
                $0,
                made
            ) }
        }
        // The longest wait first; the sort is stable by the order things were made.
        let ranked = found.enumerated().sorted { ($1.element.due.late, $0.offset) < ($0.element.due.late, $1.offset) }
        guard let top = ranked.lazy.map(\.element).first(where: { isPlain($0.due, in: store, classes: classes) })
        else { return nil }
        let (due, room) = top
        return OneThing(
            id: "made-\(due.object.id)", kind: .made, big: due.object.title,
            mid: "\(due.field.name), \(OneThings.ago(days: days(from: due.date, to: now, calendar)))",
            midKeyword: due.field.name, small: due.every ?? "", accent: .made(room.color), done: nil, isPrivate: false,
            target: .madeRoom(room.id), madeRoom: room,
            // Past its day it leads, like a task that is; on the day it waits behind what has a time.
            urgency: due.late > 0 ? 0 : 600
        )
    }

    // MARK: Days

    /// Every live thing of a kind whose day is today or past. Moments that only happened have no day to meet. A detail
    /// he took out of the room (`hidden`, by key) is still stored, and says nothing here until he puts it back.
    static func due(
        of kind: ClassDef,
        without hidden: Set<String> = [],
        in store: ObjectStore,
        now: Date,
        calendar: Calendar
    ) -> [Due] {
        guard TrackedKind.isHis(kind), TrackedKind.shape(of: kind) == .things else { return [] }
        let fields = ClassResolver.effectiveFields(of: kind).filter { !hidden.contains($0.key) }
        let dates = fields.filter { $0.kind == .date }
        let toMeet = dates.filter { has(deadlines, $0.name) }
        // A date that comes round needs one plain date and one "every" number, or it would be a guess which goes with
        // which.
        let past = dates.filter { !has(deadlines, $0.name) && !has(endings, $0.name) }
        let everies = fields.filter { $0.kind == .number && words($0.name).contains("every") }
        return store.objects(of: kind).compactMap { object in
            guard !isOver(object, fields: fields, in: store) else { return nil }
            var all: [Due] = toMeet.compactMap { field in
                guard let date = store.value(field.key, of: object)?.dateValue else { return nil }
                return Due(object: object, field: field, date: date, every: nil,
                           late: days(from: date, to: now, calendar))
            }
            if past.count == 1, everies.count == 1, let last = store.value(past[0].key, of: object)?.dateValue,
               case let .number(count)? = store.value(everies[0].key, of: object),
               let next = step(from: last, count, unit: everies[0].unit, calendar: calendar)
            {
                all.append(Due(object: object, field: past[0], date: last, every: everyWords(everies[0], count),
                               late: days(from: next, to: now, calendar)))
            }
            return all.filter { $0.late >= 0 }.max { $0.late < $1.late }
        }
    }

    /// Whole Tessera days between two moments (his day turns at 4 am); negative when `date` is ahead.
    private static func days(from date: Date, to now: Date, _ calendar: Calendar) -> Int {
        let day = TesseraDay(calendar: calendar)
        return day.calendar.dateComponents([.day], from: day.day(of: date), to: day.day(of: now)).day ?? -1
    }

    /// `count` days, weeks, months or years on; nil for a unit that isn't one of them.
    private static func step(from date: Date, _ count: Double, unit: String?, calendar: Calendar) -> Date? {
        guard count >= 1, count <= 3650, count == count.rounded() else { return nil }
        let component: Calendar.Component? = switch unit?.lowercased() {
        case nil, "day", "days": .day
        case "week", "weeks": .weekOfYear
        case "month", "months": .month
        case "year", "years": .year
        default: nil
        }
        return component.flatMap { calendar.date(byAdding: $0, value: Int(count), to: date) }
    }

    /// "Water every 5 days", "Water every day".
    private static func everyWords(_ field: ResolvedField, _ count: Double) -> String {
        let unit = field.unit?.lowercased() ?? "days"
        return count == 1 ? "\(field.name) \(TrackedKind.singular(unit))"
            : "\(field.name) \(TrackedReading.figure(count)) \(unit)"
    }

    /// He said it is over: a yes or a date in a field named for it, or a choice or word that says so.
    private static func isOver(_ object: ObjectRecord, fields: [ResolvedField], in store: ObjectStore) -> Bool {
        fields.contains { field in
            switch store.value(field.key, of: object) {
            case .bool(true): has(endings, field.name)
            case .date: has(endings, field.name) && !has(deadlines, field.name)
            case let .choice(text): has(endings, text)
            default: false
            }
        }
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func has(_ set: Set<String>, _ text: String) -> Bool {
        words(text).contains(where: set.contains)
    }

    // MARK: Walls

    /// Whether Home may name this kind: his own, and none of its words, fields, choices or units is money, a body fact
    /// or a secret.
    private static func isPlain(_ kind: ClassDef, title: String, in store: ObjectStore,
                                classes: [SystemCatalog.Key: ClassDef]) -> Bool
    {
        guard TrackedKind.isHis(kind) else { return false }
        let fields = ClassResolver.effectiveFields(of: kind)
        let said = [kind.name, title] + fields.flatMap { [$0.name] + $0.enumOptions + [$0.unit].compactMap(\.self) }
        return said.allSatisfy { isPlain($0, in: store, classes: classes) }
            && !fields.contains { field in field.unit.map(isCurrency) ?? false }
    }

    /// Whether Home may name this thing: its title, and every word kept in it.
    private static func isPlain(_ due: Due, in store: ObjectStore, classes: [SystemCatalog.Key: ClassDef]) -> Bool {
        let object = due.object
        guard !AppSummaryLines.shown(object.title, in: store, classes: classes, of: object).isPrivate,
              isPlain(object.title, in: store, classes: classes) else { return false }
        return object.values.storage.values.allSatisfy { value in
            switch value {
            case let .text(text), let .choice(text), let .richText(text): isPlain(text, in: store, classes: classes)
            default: true
            }
        }
    }

    private static func isPlain(_ text: String, in store: ObjectStore, classes: [SystemCatalog.Key: ClassDef]) -> Bool {
        !TrackedKind.isSecret(text) && !TrackedKind.isWalled(text, in: store)
            && !AppSummaryLines.shown(text, in: store, classes: classes).isPrivate
    }

    private static func isCurrency(_ unit: String) -> Bool {
        unit.unicodeScalars.contains { $0.properties.generalCategory == .currencySymbol }
            || Locale.commonISOCurrencyCodes.contains(unit.uppercased())
            || ["dollar", "euro", "rupee", "cent", "peso", "yen"].contains(TrackedKind.singular(unit))
    }
}
