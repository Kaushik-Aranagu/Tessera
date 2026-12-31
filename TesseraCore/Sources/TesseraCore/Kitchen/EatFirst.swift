import Foundation

/// What to eat first: leftovers he kept and fresh food he bought, the soonest to go first. The one shared fact for the
/// Galley, Home and Tess. Worked out from shops and cooks on each read; nothing is stored and he never types a date.
///
/// A line only says what happened ("Bought Monday", "Goes out today"), never that food is safe. Private things are left
/// out, so any surface may show a row as it is.
@MainActor
public enum EatFirst {
    public struct Row: Identifiable, Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case leftover, ingredient
        }

        /// The leftover's or the ingredient's id.
        public let id: UUID
        public let name: String
        public let kind: Kind
        /// 0 on the last good day, negative after it. For a leftover whose day he gave, that day.
        public let daysLeft: Int
        /// "Goes out today", "Bought Monday".
        public let line: String
    }

    /// Fresh food shows from this many days before its last good one.
    public static let window = 1

    /// The soonest first. Meat, fish and leftovers past their day are left out: nothing here ever says to eat them.
    /// Produce past its day stays for as long again, then is taken as gone.
    public static func rows(store: ObjectStore, classes: [SystemCatalog.Key: ClassDef], now: Date,
                            calendar: Calendar = .current) -> [Row]
    {
        rows(facts: PantryFacts(store: store, classes: classes), now: now, calendar: calendar)
    }

    static func rows(facts: PantryFacts, now: Date, calendar: Calendar) -> [Row] {
        (leftovers(facts.store, now, calendar) + fresh(facts, now, calendar)).sorted { left, right in
            if left.daysLeft != right.daysLeft {
                return left.daysLeft < right.daysLeft
            }
            if left.kind != right.kind {
                return left.kind == .leftover
            }
            return left.name < right.name
        }
    }

    /// Meat and fish past their days that he may still have: one plain line in the Pantry, never an idea for dinner.
    /// The newest first, and gone after `forgotten` days, since by then it is not there.
    public static func toCheck(store: ObjectStore, classes: [SystemCatalog.Key: ClassDef], now: Date,
                               calendar: Calendar = .current) -> [Row]
    {
        fresh(PantryFacts(store: store, classes: classes), now, calendar, past: true).sorted { left, right in
            left.daysLeft != right.daysLeft ? left.daysLeft > right.daysLeft : left.name < right.name
        }
    }

    /// How many days past its last good one meat still shows in `toCheck`.
    public static let forgotten = 14

    private static func leftovers(_ store: ObjectStore, _ now: Date, _ calendar: Calendar) -> [Row] {
        Leftovers.rows(store: store, now: now, calendar: calendar).compactMap { kept in
            guard !ObjectPrivacy.isPrivateWord(kept.what, in: store),
                  let last = kept.goesOutOn
                  ?? kept.cookedOn.map({ Leftovers.usualDay(cookedOn: $0, calendar: calendar) })
            else { return nil }
            let left = days(from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: last), calendar)
            guard left >= 0 else { return nil }
            return Row(id: kept.id, name: kept.what, kind: .leftover, daysLeft: left, line: kept.sub)
        }
    }

    private static func fresh(_ facts: PantryFacts, _ now: Date, _ calendar: Calendar, past: Bool = false) -> [Row] {
        let store = facts.store
        let day = TesseraDay(calendar: calendar)
        let places = PantryPlaces(store: store, classes: facts.classes)
        return facts.facts.compactMap { id, fact in
            guard fact.level != .out, !fact.isUsed, let since = fact.since, let ingredient = store.object(id: id),
                  !ingredient.isDeleted, let rule = FoodKeeping.rule(for: ingredient.title),
                  // Where he or the shop says it is kept some other way.
                  places.place(of: ingredient)?.id != PantryPlaces.defaultID("freezer"),
                  [.produce, .meatSeafood, nil].contains(PantryFacts.aisle(of: ingredient, store: store)),
                  !ObjectPrivacy.isPrivateWord(ingredient.title, in: store) else { return nil }
            let had = days(from: day.day(of: since), to: day.day(of: now), calendar)
            let left = rule.days - had
            let shows = past ? rule.kind == .meat && left < 0 && left >= -forgotten
                : left <= window && left >= (rule.kind == .meat ? 0 : -rule.days)
            guard had >= 0, shows else { return nil }
            return Row(id: id, name: ingredient.title, kind: .ingredient, daysLeft: left,
                       line: past ? "\(from(days: had, since: day.day(of: since), calendar)), check it first"
                           : line(isBought: fact.isBought, days: had, since: day.day(of: since), calendar))
        }
    }

    private static func line(isBought: Bool, days: Int, since: Date, _ calendar: Calendar) -> String {
        let verb = isBought ? "Bought" : "Here since"
        return switch days {
        case 0: "\(verb) today"
        case 1: "\(verb) yesterday"
        case 2 ... 6: "\(verb) \(Leftovers.weekday(since, calendar))"
        default: isBought ? "Bought \(days) days ago" : "Here for \(days) days"
        }
    }

    /// "From Monday", "From Dec 18".
    private static func from(days: Int, since: Date, _ calendar: Calendar) -> String {
        guard days > 6 else { return "From \(Leftovers.weekday(since, calendar))" }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMM d"
        return "From \(formatter.string(from: since))"
    }

    private static func days(from: Date, to: Date, _ calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: from, to: to).day ?? 0
    }
}
