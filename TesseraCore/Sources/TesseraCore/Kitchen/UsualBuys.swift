import Foundation

/// What he buys again and again and is about due to buy now, worked out from finished shops: nothing to set up. A
/// thing is due once its usual gap has passed since the last time, and forgotten once he has plainly stopped buying
/// it, so it never nags. What is already on Groceries, set in the Pantry since, or private is left out.
@MainActor
public enum UsualBuys {
    public struct Row: Identifiable, Equatable, Sendable {
        /// The ingredient.
        public let id: UUID
        public let name: String
        /// His usual gap in days, the mean over his last `most` buys.
        public let every: Int
        public let daysSince: Int
        /// "You buy it about every 9 days".
        public let line: String
    }

    /// The buys the gap is taken over, so an old habit fades.
    public static let most = 6

    /// The most due first: how far past the usual gap, against that gap.
    public static func rows(store: ObjectStore, classes: [SystemCatalog.Key: ClassDef], now: Date,
                            calendar: Calendar = .current) -> [Row]
    {
        let groceries = Groceries(store: store, classes: classes)
        let day = TesseraDay(calendar: calendar)
        var bought: [UUID: Set<Date>] = [:]
        for (ingredient, at) in groceries.shopClears() + groceries.putAwayBasket() where at <= now {
            bought[ingredient.id, default: []].insert(day.day(of: at))
        }
        let listed = Set(groceries.aisles().flatMap(\.items).compactMap { groceries.ingredient(of: $0.object)?.id })
        let stock = PantryStock(store: store, classes: classes)
        func days(from start: Date, to end: Date) -> Int {
            calendar.dateComponents([.day], from: start, to: end).day ?? 0
        }
        return bought.compactMap { id, all -> Row? in
            let buys = all.sorted().suffix(most)
            guard buys.count >= BuyCadence.minimumBuys, let first = buys.first, let last = buys.last,
                  !listed.contains(id), let ingredient = store.object(id: id), !ingredient.isDeleted,
                  !ObjectPrivacy.isPrivateWord(ingredient.title, in: store) else { return nil }
            // He said it is there after that shop, so there is some.
            if let set = stock.level(of: ingredient), set.level == .in, day.day(of: set.at) > last {
                return nil
            }
            let every = max(1, Int((Double(days(from: first, to: last)) / Double(buys.count - 1)).rounded()))
            let since = days(from: last, to: day.today(now))
            guard since >= every, since <= max(every * 2, every + 7) else { return nil }
            return Row(id: id, name: ingredient.title, every: every, daysSince: since,
                       line: every == 1 ? "You buy it about every day" : "You buy it about every \(every) days")
        }.sorted { left, right in
            let ranks = (Double(left.daysSince) / Double(left.every), Double(right.daysSince) / Double(right.every))
            return ranks.0 != ranks.1 ? ranks.0 > ranks.1 : left.name < right.name
        }
    }
}
