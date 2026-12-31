import Foundation

/// What he could cook tonight, best first: a dish that uses what goes first and needs no shop, then one that needs no
/// shop, then one that is a thing or two short but still uses what goes first. Within each, the food that goes soonest,
/// then the dish he has not made for longest. A dish that is further away than that is left out: a short list with a
/// reason, never the whole shelf again. Private recipes are left out.
@MainActor
public enum DinnerIdeas {
    public struct Row: Identifiable, Equatable, Sendable {
        /// The recipe.
        public let id: UUID
        public let title: String
        public let minutes: Int?
        /// Names from `EatFirst` this dish uses, the soonest first.
        public let uses: [String]
        /// What he would have to get. A walled name reads "Private item".
        public let missing: [String]
        /// "Uses the spinach and mushrooms, needs eggs", "Everything is here".
        public let reason: String
    }

    /// The most things a dish may be short of and still be an idea for tonight.
    public static let mostMissing = 2

    public static func rows(store: ObjectStore, classes: [SystemCatalog.Key: ClassDef], now: Date,
                            calendar: Calendar = .current) -> [Row]
    {
        let facts = PantryFacts(store: store, classes: classes)
        let first = EatFirst.rows(facts: facts, now: now, calendar: calendar)
        let book = RecipeBook(store: store, classes: classes)
        let log = CookLog(store: store, classes: classes)
        let landing = KitchenLanding(store: store, classes: classes)
        let ideas = book.recipes().compactMap { recipe -> (row: Row, soonest: Int, made: Date)? in
            guard !ObjectPrivacy.isPrivateRecipe(recipe, in: store) else { return nil }
            let lines = book.lines(of: recipe)
            let needed = lines.filter(KitchenLanding.isNeeded)
            guard !needed.isEmpty else { return nil }
            let missing = needed.filter { !landing.isHere($0, facts: facts) }
            let used = first.filter { row in lines.contains { matches(row, $0) } }
            guard missing.count <= (used.isEmpty ? 0 : mostMissing) else { return nil }
            let names = missing.map {
                ObjectPrivacy.isPrivateWord($0.line.name, in: store) ? RecipeStock.privateItem : $0.line.name.lowercased()
            }
            let row = Row(id: recipe.id, title: recipe.title, minutes: book.totalMinutes(recipe).map { Int($0) },
                          uses: used.map(\.name), missing: names, reason: reason(uses: used.map(\.name), missing: names))
            return (row, used.first?.daysLeft ?? .max, log.lastCooked(recipe) ?? .distantPast)
        }
        return ideas.sorted { left, right in
            let ranks = (rank(left.row), rank(right.row))
            if ranks.0 != ranks.1 {
                return ranks.0 < ranks.1
            }
            if left.soonest != right.soonest {
                return left.soonest < right.soonest
            }
            if left.row.uses.count != right.row.uses.count {
                return left.row.uses.count > right.row.uses.count
            }
            return left.made != right.made ? left.made < right.made : left.row.title < right.row.title
        }.map(\.row)
    }

    static func rank(_ row: Row) -> Int {
        switch (row.missing.isEmpty, row.uses.isEmpty) {
        case (true, false): 0
        case (true, true): 1
        default: 2
        }
    }

    static func reason(uses: [String], missing: [String]) -> String {
        let uses = uses.isEmpty ? nil : "Uses the \(RecipeStock.join(uses.map { $0.lowercased() }))"
        let needs = missing.isEmpty ? nil : "needs \(RecipeStock.join(missing))"
        let parts = [uses, needs].compactMap(\.self)
        return parts.isEmpty ? "Everything is here" : parts.joined(separator: ", ")
    }

    private static func matches(_ row: EatFirst.Row, _ line: RecipeBook.Line) -> Bool {
        switch row.kind {
        case .ingredient: line.ingredient?.id == row.id
        case .leftover: IngredientLine.key(for: line.line.name) == IngredientLine.key(for: row.name)
        }
    }
}
