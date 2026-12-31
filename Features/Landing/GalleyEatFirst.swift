import Foundation
import TesseraCore

/// The Galley's words for what to eat first and what to cook with it, over Core's `EatFirst` and `DinnerIdeas`. Pure
/// once loaded, so every line has a test. Core already leaves private things out.
struct GalleyEatFirst: Equatable {
    var first: [EatFirst.Row] = []
    var ideas: [DinnerIdeas.Row] = []
    /// What the planned dinner still needs; nil with none planned or a private one.
    var dinnerNeeds: String?
    var toCheck: [EatFirst.Row] = []
    /// What he buys regularly and is about due to buy again.
    var usual: [UsualBuys.Row] = []

    /// How many ideas the Tonight door lists: few enough to choose from.
    static let mostIdeas = 4

    @MainActor
    static func load(model: AppModel, dinner: UUID?, now: Date) -> Self {
        Self(first: EatFirst.rows(store: model.store, classes: model.classes, now: now),
             ideas: DinnerIdeas.rows(store: model.store, classes: model.classes, now: now),
             dinnerNeeds: dinner.flatMap { DinnerIdeas.needs($0, store: model.store, classes: model.classes) },
             toCheck: EatFirst.toCheck(store: model.store, classes: model.classes, now: now),
             usual: UsualBuys.rows(store: model.store, classes: model.classes, now: now))
    }

    /// What tonight's dinner still needs: "avocado and lime". Nil when it needs nothing, or nothing is known.
    var toGet: String? {
        guard let dinnerNeeds, dinnerNeeds.hasPrefix("Needs ") else { return nil }
        return String(dinnerNeeds.dropFirst("Needs ".count))
    }

    /// The longest dish that still counts as one small thing.
    static let quickMinutes = 10

    /// For the shell's coming back after days away: a dish of ten minutes or less with everything here.
    var quickDish: DinnerIdeas.Row? {
        ideas.first { $0.missing.isEmpty && ($0.minutes ?? .max) <= Self.quickMinutes }
    }

    /// Fresh food only: leftovers have their own ticket, door and lines.
    var fresh: [EatFirst.Row] {
        first.filter { $0.kind == .ingredient }
    }

    /// "Use the spinach first": the Tonight and Pantry doors' line, over fresh food. Nil with nothing to say.
    var useFirst: String? {
        fresh.first.map { "Use the \($0.name.lowercased()) first" }
    }

    /// The first day, before he has a recipe or anything in the Pantry: how to fill it, in words he can say.
    static let firstDay = ["What's for dinner?", "Say cook tacos Thursday"]

    /// "25 minutes" under Cook: the title already names the dish. The dish's own name when no time is known.
    static func cookObject(title: String, minutes: Int?) -> String {
        minutes.map { $0 == 1 ? "1 minute" : $0 < 60 ? "\($0) minutes" : HouseTime.minutes($0) } ?? title
    }

    /// A shorter true name for a dish or a food of three words or more: what it is, without what it is made with, so
    /// "Black bean tacos" is "Bean tacos" and never "Black bean". Nil when no shorter name would be true.
    static func shortName(_ title: String) -> String? {
        let words = title.split(separator: " ").map(String.init)
        guard words.count > 2 else { return nil }
        // What follows one of these is what it is made or served with.
        let ends: Set<String> = ["with", "for", "in", "on"]
        let head = words.prefix { !ends.contains($0.lowercased()) && !$0.hasPrefix("(") }
        guard !head.isEmpty else { return nil }
        let cut = head.count < words.count ? head.joined(separator: " ") : nil
        // A joining word means the rest is one name ("Mac and cheese", "Pasta al limone").
        let joins: Set<String> = ["and", "&", "of", "a", "al", "alla", "au", "aux", "con", "de", "di", "e", "la", "le"]
        let last = head.suffix(2)
        guard head.count > 2, !head.contains(where: { joins.contains($0.lowercased()) }),
              last.allSatisfy({ $0.last?.isLetter == true }) else { return cut }
        return GalleyPages.capitalized(last.joined(separator: " "))
    }

    /// The widget's smaller line for a food: the dish it goes in, or where a tap leads.
    func goesIn(_ food: String) -> String {
        guard let title = ideas.first(where: { $0.uses.contains(food) })?.title else { return "Tap for Recipes" }
        // A long dish goes by its short name, so the line is never cut to a food it isn't about.
        let name = title.count > 22 ? Self.shortName(title) ?? title : title
        return "Goes in \(name.lowercased())"
    }

    /// The same line where a long one has no room: whole, or where a tap leads. Never "Goes in spinach".
    static func goesInShort(_ line: String) -> String {
        line.count <= 26 ? line : "Tap for Recipes"
    }

    /// The widget's smaller line for a thing due again.
    static func lastBought(_ days: Int) -> String {
        days == 1 ? "Last bought yesterday" : "Last bought \(days) days ago"
    }

    /// Meat past its days, as the Pantry door's one plain row.
    var checkRow: LevelRow? {
        toCheck.first.map {
            LevelRow(id: "check:\($0.id.uuidString)", title: GalleyPages.capitalized($0.name), sub: $0.line)
        }
    }

    /// The Tonight door with nothing planned: a few dishes, each with its reason and time.
    var ideaRows: [LevelRow] {
        ideas.prefix(Self.mostIdeas).map { idea in
            LevelRow(id: GalleyPages.recipeID(idea.id), title: idea.title, value: idea.minutes.map(String.init) ?? "",
                     unit: idea.minutes == nil ? "" : "min", sub: idea.reason)
        }
    }

    /// The Tonight door's line with nothing planned.
    var tonightLine: String {
        useFirst ?? (ideas.isEmpty ? "Nothing planned yet" : "Nothing planned, \(ideas.count) you could make")
    }

    /// The landing's two lines with nothing planned: the best idea and why. What to use first is the widget's.
    var landingLines: [String]? {
        ideas.first.map { ["\($0.title) tonight?", $0.reason] }
    }

    /// The Pantry door's line: "14 things, use the spinach first".
    func pantryLine(_ count: String) -> String? {
        useFirst.map { "\(count), \($0.prefix(1).lowercased() + $0.dropFirst())" }
    }

    /// How many things due again Groceries lists after what is on it.
    static let mostUsual = 3

    /// What is due again, under what is on the list; opening one offers Add.
    var usualRows: [LevelRow] {
        usual.prefix(Self.mostUsual).map {
            LevelRow(id: "usual:\($0.id.uuidString)", title: GalleyPages.capitalized($0.name), sub: $0.line,
                     swipeName: "Add to the list")
        }
    }

    /// The Groceries door's line: "Nothing to get, milk is about due", "9 to get, milk is about due".
    func groceriesLine(toGet: Int) -> String {
        guard let due = usual.first else {
            return toGet == 0 ? "Nothing to get" : "\(toGet) to get on the way"
        }
        let verb = IngredientLine.key(for: due.name) == due.name.lowercased() ? "is" : "are"
        return "\(toGet == 0 ? "Nothing" : "\(toGet)") to get, \(due.name.lowercased()) \(verb) about due"
    }

    /// "until Saturday": the last good day offered with Keep.
    static func keepUntil(cookedOn: Date, calendar: Calendar = .current) -> String {
        let last = Leftovers.usualDay(cookedOn: cookedOn, calendar: calendar)
        return "until \(TesseraDay.weekdayName(of: last, calendar: calendar))"
    }

    /// The Leftovers door's line, over names already masked: today's, then the next, then one past its day, which is
    /// said as a fact and never as something to eat.
    static func leftoverLine(_ rows: [(row: Leftovers.Row, shown: String)]) -> String {
        if let first = rows.first(where: { $0.row.state == .today }) {
            return "Eat the \(first.shown.lowercased()) today"
        }
        if let next = rows.first(where: { $0.row.state == .later }) {
            return "Eat the \(next.shown.lowercased()) by \(next.row.value)"
        }
        if let past = rows.first(where: { $0.row.state == .overdue }) {
            return "The \(past.shown.lowercased()) \(past.row.sub.prefix(1).lowercased() + past.row.sub.dropFirst())"
        }
        return rows.isEmpty ? "Nothing here yet" : "\(rows.count) kept"
    }

    /// A leftover's line in its open row: the day it was cooked. Its value already says the day it goes out.
    static func leftoverSub(_ row: Leftovers.Row, calendar: Calendar = .current) -> String {
        let cooked = row.cookedOn.map { "cooked \(TesseraDay.weekdayName(of: $0, calendar: calendar))" }
        switch row.state {
        case .overdue: return cooked.map { "Past its day, \($0)" } ?? "Past its day"
        case .today, .later: return cooked.map(GalleyPages.capitalized) ?? "Its last good day"
        case .noDate: return cooked.map(GalleyPages.capitalized) ?? ""
        }
    }

    /// The leftover to open first: today's, then the next one. Food past its day is never the one to look at first.
    static func leftoverOpens(_ rows: [Leftovers.Row]) -> UUID? {
        (rows.first { $0.state == .today } ?? rows.first { $0.state == .later })?.id
    }

    /// The even smaller line for a quick dish after days away: the food it uses, else how many steps it has.
    static func quickSmall(_ dish: DinnerIdeas.Row, steps: Int) -> String {
        if let food = dish.uses.first {
            return "Uses the \(food.lowercased())"
        }
        return steps == 0 ? "" : steps == 1 ? "One step" : "\(steps) steps"
    }
}
