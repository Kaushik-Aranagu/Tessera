import Foundation
import TesseraCore

/// Sheet 284 on the Galley: each door's ranked page (level 1) and the recipe pages (level 2). Built from the store once
/// per read; `GalleyRoomContent` only lays it out. A row appears only when its fact exists, never a made-up one: a
/// walled recipe, thing or leftover is only "Private recipe" / "Private item".
struct GalleyPages: Equatable {
    struct Door: Equatable {
        var line: String
        var rows: [LevelRow]
        /// The row that matters now, open when the page opens. Nil is the first one not done.
        var opensOn: String?
    }

    /// A recipe's level 2 page: facts over its steps.
    struct Item: Equatable {
        var recipe: UUID
        var title: String
        var line: String
        var facts: [ItemFact]
        var steps: [String]
        /// The foot's object after "Cook": "start the 25 min".
        var start: String
        /// When Plan puts it, tonight or tomorrow; nil when it is planned already or both are taken.
        var plan: DinnerPlan.Slot?
        /// "Swap for dal": the next recipe he can make, if there is one.
        var swap: Swap?
    }

    struct Swap: Equatable {
        var recipe: UUID
        var name: String
    }

    var doors: [String: Door] = [:]
    var items: [String: Item] = [:]

    static let doorIDs = ["tonight", "pantry", "recipes", "groceries", "leftovers"]

    static func recipeID(_ id: UUID) -> String {
        "recipe:\(id.uuidString)"
    }

    static func moreID(_ door: String) -> String {
        "more:\(door)"
    }

    static func isMore(_ id: String) -> Bool {
        id.hasPrefix("more:")
    }

    /// The uuid behind a row id ("toget:…", "place:…"), if the id is of that kind.
    static func uuid(_ id: String, kind: String) -> UUID? {
        id.hasPrefix("\(kind):") ? UUID(uuidString: String(id.dropFirst(kind.count + 1))) : nil
    }

    /// "milk", "milk and eggs", "milk, eggs and 2 more".
    static func joined(_ names: [String]) -> String {
        switch names.count {
        case 0: ""
        case 1: names[0]
        case 2: "\(names[0]) and \(names[1])"
        case 3: "\(names[0]), \(names[1]) and \(names[2])"
        default: "\(names[0]), \(names[1]) and \(names.count - 2) more"
        }
    }

    static func capitalized(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }

    /// "1 gallon" reads as a value "1" with the unit "gallon"; words with no leading number stay a value.
    static func split(quantity: String) -> (value: String, unit: String) {
        let number = quantity.prefix { $0.isNumber || "./½¼¾⅓⅔".contains($0) }
        guard !number.isEmpty else { return (quantity, "") }
        return (String(number), quantity.dropFirst(number.count).trimmingCharacters(in: .whitespaces))
    }
}

// MARK: - From the store

extension GalleyPages {
    private struct Recipe {
        var item: RecipesRoomBoard.Item
        var name: String
        /// Needed things he has a place for, of the needed things.
        var here: Int
        var needed: Int
        var canMake: Bool
        var usesLeftover: String?
        /// What the Pantry hasn't got, and what it is running low on.
        var missing: [String] = []
        var low: [String] = []
    }

    @MainActor
    static func load(model: AppModel, front: KitchenFront, eatFirst: GalleyEatFirst, now: Date) -> Self {
        let store = model.store
        let classes = model.classes
        let leftovers = Leftovers.rows(store: store, now: now).map { row in
            (row: row, shown: ObjectPrivacy.isPrivateWord(row.what, in: store) ? RecipeStock.privateItem : row.what)
        }
        let book = RecipeBook(store: store, classes: classes)
        let covered = Set(TesseraCore.KitchenLanding(store: store, classes: classes).coveredRecipes().map(\.id))
        // What the Pantry shows, placed by him or by its shop section: the same list its door counts.
        let shelves = PantryBoard(store: store, classes: classes) { GroceriesCopy.name($0) }
        var held: [UUID: PantryLedger.State] = [:]
        for row in shelves.places.flatMap(\.groups).flatMap(\.rows) {
            if case let .stock(entry) = row {
                held[entry.id] = entry.state
            }
        }
        let recipes: [Recipe] = RecipesRoomBoard(store: store, classes: classes, now: now).items.map { item in
            let lines = store.object(id: item.id).map { book.lines(of: $0) } ?? []
            let needed = lines.filter(TesseraCore.KitchenLanding.isNeeded)
            var missing = needed, low = needed
            missing.removeAll()
            low.removeAll()
            for line in needed {
                switch line.ingredient.flatMap({ held[$0.id] }) {
                case nil, .out: missing.append(line)
                case .low: low.append(line)
                default: break
                }
            }
            let here = needed.count - missing.count
            let used = leftovers.first { kept in
                kept.shown != RecipeStock.privateItem && lines.contains {
                    IngredientLine.key(for: $0.line.name) == IngredientLine.key(for: kept.row.what)
                }
            }
            return Recipe(item: item, name: item.isPrivate ? item.shown : item.name,
                          here: here, needed: needed.count,
                          canMake: covered.contains(item.id) && !item.isPrivate, usesLeftover: used?.shown,
                          missing: missing.map { line in
                              ObjectPrivacy.isPrivateWord(line.line.name, in: store) ? RecipeStock.privateItem
                                  : line.line.name.lowercased()
                          },
                          low: low.map { line in
                              ObjectPrivacy.isPrivateWord(line.line.name, in: store) ? RecipeStock.privateItem
                                  : line.line.name.lowercased()
                          })
        }
        // The ones he can make now first, then the board's own order (pinned, quickest).
        let ordered = recipes.filter(\.canMake) + recipes.filter { !$0.canMake }

        var pages = Self()
        pages.doors["tonight"] = tonight(model: model, front: front, recipes: recipes, eatFirst: eatFirst, now: now)
        pages.doors["pantry"] = pantry(model: model, eatFirst: eatFirst)
        pages.doors["recipes"] = recipesDoor(ordered)
        pages.doors["groceries"] = groceries(model: model, eatFirst: eatFirst)
        pages.doors["leftovers"] = Door(
            line: GalleyEatFirst.leftoverLine(leftovers.map { ($0.row, $0.shown) }),
            rows: leftovers.map { kept in
                LevelRow(id: "leftover:\(kept.row.id.uuidString)", title: kept.shown, value: kept.row.value,
                         sub: GalleyEatFirst.leftoverSub(kept.row),
                         state: kept.row.state == .today || kept.row.state == .overdue ? .late : .none,
                         isPrivate: kept.shown == RecipeStock.privateItem)
            },
            opensOn: GalleyEatFirst.leftoverOpens(leftovers.map(\.row)).map { "leftover:\($0.uuidString)" }
        )
        pages.items = items(model: model, book: book, front: front, recipes: ordered, now: now)
        return pages
    }

    private static func sub(_ recipe: Recipe) -> String {
        var words: [String] = []
        if recipe.needed == 0 {
            words.append("nothing to buy")
        } else if recipe.here == 0 {
            words.append("need all \(recipe.needed)")
        } else if !recipe.missing.isEmpty {
            words.append("need \(joined(recipe.missing))")
        } else if recipe.low.isEmpty {
            words.append("all \(recipe.needed) things here")
        }
        if !recipe.low.isEmpty {
            words.append("\(joined(recipe.low)) low")
        }
        if let leftover = recipe.usesLeftover {
            words.append("use the \(leftover.lowercased())")
        }
        return capitalized(words.joined(separator: ", "))
    }

    @MainActor
    private static func tonight(model: AppModel, front: KitchenFront, recipes: [Recipe], eatFirst: GalleyEatFirst,
                                now: Date) -> Door
    {
        var rows: [LevelRow] = []
        var line = eatFirst.tonightLine
        if let meal = front.tonight {
            let recipe = recipes.first { $0.item.id == meal.recipe }
            let name = recipe?.name ?? meal.title
            var words = [name]
            if let minutes = recipe?.item.minutes {
                words.append("\(minutes) min")
            }
            if recipe?.canMake == true {
                words.append("you have all \(recipe?.needed ?? 0)")
            }
            line = words.joined(separator: ", ")
            rows.append(LevelRow(id: meal.recipe.map(recipeID) ?? "meal", title: name,
                                 value: HouseTime.clock(meal.start), sub: recipe.map(sub) ?? "",
                                 isPrivate: recipe?.item.isPrivate ?? false))
        } else {
            rows += eatFirst.ideaRows
        }
        if let kept = Leftovers.rows(store: model.store, now: now)
            .first(where: { $0.state == .today })
        {
            let shown = ObjectPrivacy.isPrivateWord(kept.what, in: model.store) ? RecipeStock.privateItem : kept.what
            rows.append(LevelRow(id: "leftover:\(kept.id.uuidString)", title: shown, value: "side",
                                 sub: "Leftover, \(kept.sub.lowercased())", state: .late,
                                 isPrivate: shown == RecipeStock.privateItem))
        }
        let sink = Sink.facts(store: model.store, now: now)
        if sink.waiting > 0 {
            let since = sink.since.map { ", since \(Sink.when($0, now: now))" } ?? ""
            rows.append(LevelRow(id: "sink", title: "Dishes", value: "\(sink.waiting)",
                                 sub: "About \(sink.minutes) minutes\(since)"))
        }
        // One dish alone says what it needs, so the page is not one line in the middle of nothing.
        if rows.count == 1, let id = front.tonight?.recipe,
           let recipe = recipes.first(where: { $0.item.id == id }), !recipe.item.isPrivate,
           let object = model.store.object(id: id)
        {
            let lines = RecipeBook(store: model.store, classes: model.classes).lines(of: object)
            rows += lines.prefix(RankedLayout.maxRows - 1).enumerated().map { index, line in
                let private_ = ObjectPrivacy.isPrivateWord(line.line.name, in: model.store)
                let amount = private_ ? "" : line.line.amountText ?? ""
                let quantity = private_ ? "" : line.line.quantityText ?? ""
                return LevelRow(id: "\(needPrefix)\(id.uuidString)#\(index)",
                                title: private_ ? RecipeStock.privateItem : capitalized(line.line.name),
                                value: amount,
                                unit: quantity.dropFirst(amount.count).trimmingCharacters(in: .whitespaces),
                                sub: private_ ? "" : needSub(line.line, recipe: recipe), isPrivate: private_)
            }
        }
        return Door(line: line, rows: rows)
    }

    /// What the row of a needed thing says under its name: whether he has it, else how it goes in.
    private static func needSub(_ line: IngredientLine, recipe: Recipe) -> String {
        let name = line.name.lowercased()
        if recipe.missing.contains(name) {
            return "Not in the Pantry"
        }
        if recipe.low.contains(name) {
            return "Running low"
        }
        return line.prep.map(capitalized) ?? (line.toTaste ? "To taste" : "")
    }

    /// A row of what tonight's dish needs; opening it opens the dish.
    static let needPrefix = "need:"

    /// The row to open for `id`: a need row stands for its recipe.
    static func target(_ id: String) -> String {
        guard id.hasPrefix(needPrefix),
              let recipe = id.dropFirst(needPrefix.count).split(separator: "#").first
              .flatMap({ UUID(uuidString: String($0)) })
        else { return id }
        return recipeID(recipe)
    }

    @MainActor
    private static func pantry(model: AppModel, eatFirst: GalleyEatFirst) -> Door {
        let board = PantryBoard(store: model.store, classes: model.classes) { GroceriesCopy.name($0) }
        var total = 0
        var lowNames: [String] = []
        // What to use first opens its place, and leads the names there.
        let useFirst = eatFirst.fresh.first?.id
        var opensOn: String?
        let rows: [LevelRow] = board.places.map { place in
            let entries = place.groups.flatMap(\.rows).compactMap { row -> PantryLedger.Entry? in
                if case let .stock(entry) = row {
                    return entry
                }
                return nil
            }
            // Private things are counted, never named.
            let open = entries.filter { !$0.isPrivate }
            let low = open.filter { $0.state == .low || $0.state == .out }.map { $0.label.lowercased() }
            total += entries.count
            lowNames += low
            let holdsFirst = open.contains { $0.id == useFirst }
            if holdsFirst {
                opensOn = "place:\(place.id.uuidString)"
            }
            let named = open.filter { $0.id == useFirst } + open.filter { $0.id != useFirst }
            let sub = low.isEmpty
                ? named.prefix(3).map { $0.label.lowercased() }.joined(separator: ", ")
                : "\(joined(low)) low"
            return LevelRow(id: "place:\(place.id.uuidString)", title: place.name, value: "\(entries.count)",
                            sub: capitalized(sub), state: low.isEmpty ? .none : .late)
        }
        // His last place waits one row back rather than dropping off the end of the page.
        let checked = rows + [eatFirst.checkRow].compactMap(\.self)
        var line = total == 1 ? "1 thing" : "\(total) things"
        if let first = eatFirst.pantryLine(line) {
            // What is low is on the rows below; what goes first is nowhere else on this page.
            line = first
        } else if !lowNames.isEmpty {
            line += ", \(joined(lowNames)) low"
        }
        return Door(line: total == 0 ? "Nothing here yet" : line, rows: total == 0 ? [] : checked,
                    opensOn: opensOn ?? rows.first { $0.state == .late }?.id)
    }

    private static func recipesDoor(_ recipes: [Recipe]) -> Door {
        let ready = recipes.count(where: \.canMake)
        let line = ready > 0 ? "\(ready) you can make now"
            : recipes.isEmpty ? "Nothing here yet" : "\(recipes.count) saved"
        return Door(line: line, rows: recipes.map { recipe in
            LevelRow(id: recipeID(recipe.item.id), title: recipe.name,
                     value: recipe.item.isPrivate ? "" : recipe.item.minutes.map(String.init) ?? "",
                     unit: recipe.item.isPrivate || recipe.item.minutes == nil ? "" : "min",
                     sub: recipe.item.isPrivate ? "" : sub(recipe), isPrivate: recipe.item.isPrivate)
        })
    }

    @MainActor
    private static func groceries(model: AppModel, eatFirst: GalleyEatFirst) -> Door {
        let groceries = Groceries(store: model.store, classes: model.classes)
        let rows: [LevelRow] = groceries.aisles().flatMap(\.items).map { item in
            let name = GroceriesCopy.name(item)
            let isPrivate = ObjectPrivacy.isPrivateWord(item.text, in: model.store)
            let wanted = groceries.recipes(for: item.object).filter { !$0.isDeleted }.map { recipe in
                RecipeCopy.isPrivate(recipe.title, model: model)
                    ? "a private recipe" : recipe.title.lowercased()
            }
            let quantity = isPrivate ? (value: "", unit: "") : split(quantity: item.quantity ?? "")
            return LevelRow(id: "toget:\(item.id.uuidString)",
                            title: isPrivate ? RecipeStock.privateItem : capitalized(name),
                            value: quantity.value, unit: quantity.unit,
                            sub: isPrivate || wanted.isEmpty ? "" : "For \(joined(wanted))", isPrivate: isPrivate)
        }
        return Door(line: eatFirst.groceriesLine(toGet: rows.count), rows: rows + eatFirst.usualRows)
    }

    @MainActor
    private static func items(model: AppModel, book: RecipeBook, front: KitchenFront,
                              recipes: [Recipe], now: Date) -> [String: Item]
    {
        let slot = DinnerPlan.slot(now: now, tonightTaken: front.tonight != nil,
                                   tomorrowTaken: front.week.dropFirst().first?.meal != nil)
        let planned = Set(front.week.compactMap { $0.meal?.recipe })
        var items: [String: Item] = [:]
        for recipe in recipes where !recipe.item.isPrivate {
            guard let object = model.store.object(id: recipe.item.id) else { continue }
            let serves = book.serves(object)
            var line: [String] = front.tonight?.recipe == recipe.item.id ? ["Tonight"] : []
            var facts: [ItemFact] = []
            if let minutes = recipe.item.minutes {
                line.append("\(minutes) min")
                facts.append(ItemFact(number: "\(minutes)", unit: "min", label: "Time"))
            }
            if recipe.needed > 0 {
                facts.append(ItemFact(number: "\(recipe.here)", unit: "of \(recipe.needed)", label: "Here"))
            }
            if let serves {
                line.append("serves \(serves)")
                facts.append(ItemFact(number: "\(serves)", label: "Serves"))
            }
            let other = recipes.first { $0.canMake && $0.item.id != recipe.item.id }
            items[recipeID(recipe.item.id)] = Item(
                recipe: recipe.item.id, title: recipe.name, line: capitalized(line.joined(separator: ", ")),
                facts: facts, steps: book.steps(of: object).map(\.text),
                start: recipe.item.minutes.map { "start the \($0) min" } ?? "start it",
                plan: planned.contains(recipe.item.id) ? nil : slot,
                swap: other.map { Swap(recipe: $0.item.id, name: $0.name.lowercased()) }
            )
        }
        return items
    }
}
