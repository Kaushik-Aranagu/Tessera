import Foundation

/// What the phone knows of each ingredient, worked out from what already happened: a finished shop makes it in, a
/// finished cook makes it low (fresh produce out), and what he set by hand counts at the time he set it. The latest
/// wins. Nothing is stored and nothing is counted. The rules are the app's `PantryLedger` rules, here so the engine's
/// own answers ("you can make 3 now", what to eat first) agree with the Pantry page.
@MainActor
public struct PantryFacts {
    public struct Fact: Equatable, Sendable {
        public let level: PantryStock.Level
        /// Since when he has had it: the shop, or the hand-set "in" that started this supply. Nil when it is out.
        public let since: Date?
        /// `since` is a shop, so a line may say "Bought".
        public let isBought: Bool
        /// A finished cook has used it since then.
        public let isUsed: Bool
    }

    private enum Event {
        case bought
        case cooked(PantryStock.Level)
        case hand(PantryStock.Level)

        /// At one instant the surer word is read last, so it wins: out, then low, then in.
        var rank: Int {
            switch self {
            case .bought: 0
            case let .cooked(level), let .hand(level): level == .in ? 0 : level == .low ? 1 : 2
            }
        }
    }

    public let store: ObjectStore
    public let classes: [SystemCatalog.Key: ClassDef]
    /// By ingredient id. One nothing has touched is absent: unknown is never read as out.
    public let facts: [UUID: Fact]

    public init(store: ObjectStore, classes: [SystemCatalog.Key: ClassDef]) {
        self.store = store
        self.classes = classes
        var events: [UUID: [(at: Date, event: Event)]] = [:]
        let groceries = Groceries(store: store, classes: classes)
        for (ingredient, at) in groceries.shopClears() + groceries.putAwayBasket() {
            events[ingredient.id, default: []].append((at, .bought))
        }
        for (id, level, at) in Self.cookUses(store: store, classes: classes) {
            events[id, default: []].append((at, .cooked(level)))
        }
        let stock = PantryStock(store: store, classes: classes)
        for ingredient in classes[.ingredient].map({ store.objects(of: $0) }) ?? [] {
            if let set = stock.level(of: ingredient) {
                events[ingredient.id, default: []].append((set.at, .hand(set.level)))
            }
        }
        facts = events.compactMapValues { Self.fold($0) }
    }

    public func fact(of ingredient: ObjectRecord) -> Fact? {
        facts[ingredient.id]
    }

    /// Known to be out. False for a thing nothing is known about.
    public func isOut(_ ingredient: ObjectRecord) -> Bool {
        facts[ingredient.id]?.level == .out
    }

    private static func fold(_ events: [(at: Date, event: Event)]) -> Fact? {
        var level: PantryStock.Level?
        var since: Date?
        var isBought = false, isUsed = false
        for (at, event) in events.sorted(by: { $0.at != $1.at ? $0.at < $1.at : $0.event.rank < $1.event.rank }) {
            switch event {
            case .bought:
                (level, since, isBought, isUsed) = (.in, at, true, false)
            case let .cooked(now):
                level = now
                isUsed = true
            case let .hand(now):
                // "In" after it was used up or used from is a new supply; "in" on a fresh one says nothing new.
                if now == .in, since == nil || isUsed {
                    (since, isBought, isUsed) = (at, false, false)
                }
                level = now
            }
            if level == .out {
                (since, isBought) = (nil, false)
            }
        }
        return level.map { Fact(level: $0, since: since, isBought: isBought, isUsed: isUsed) }
    }

    private static func cookUses(store: ObjectStore, classes: [SystemCatalog.Key: ClassDef])
        -> [(id: UUID, level: PantryStock.Level, at: Date)]
    {
        guard let cookClass = classes[.cook] else { return [] }
        let book = RecipeBook(store: store, classes: classes)
        return store.objects(of: cookClass).flatMap { cook -> [(id: UUID, level: PantryStock.Level, at: Date)] in
            guard let at = store.value("cookedAt", of: cook)?.dateValue,
                  let recipe = store.linkedObjects("recipe", of: cook).first, !recipe.isDeleted else { return [] }
            return book.lines(of: recipe).compactMap { line in
                guard let ingredient = line.ingredient, !line.isStaple, !line.line.optional, !line.line.toTaste,
                      !AisleGuide.isStaple(IngredientLine.key(for: ingredient.title)) else { return nil }
                return (ingredient.id, aisle(of: ingredient, store: store) == .produce ? .out : .low, at)
            }
        }
    }

    static func aisle(of ingredient: ObjectRecord, store: ObjectStore) -> Aisle? {
        store.value("aisle", of: ingredient)?.stringValue.flatMap { Aisle(rawValue: Aisle.shown($0)) }
            ?? AisleGuide.aisle(for: ingredient.title)
    }
}
