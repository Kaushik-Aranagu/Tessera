import Foundation

/// The Kitchen landing's counts (design 131): "covers 4 dinners" and "7 to get", computed on the phone.
@MainActor
public struct KitchenLanding {
    public let store: ObjectStore
    public let classes: [SystemCatalog.Key: ClassDef]

    public init(store: ObjectStore, classes: [SystemCatalog.Key: ClassDef]) {
        self.store = store
        self.classes = classes
    }

    /// Open items on the Groceries list (the To get place).
    public func toGetCount() -> Int {
        Groceries(store: store, classes: classes).aisles().reduce(0) { $0 + $1.items.count }
    }

    /// Recipes whose every needed ingredient is already in a place of the pantry, none of them out, and none of whose
    /// ingredients is open on To get: covered without a shop (Design). A needed line is one that is not
    /// optional, not "to taste" and not a staple; a line with no ingredient behind it cannot be confirmed, so that
    /// recipe is not counted. A recipe with nothing needed is not counted either.
    public func dinnersCovered() -> Int {
        coveredRecipes().count
    }

    /// The recipes behind `dinnersCovered`, in recipe order.
    public func coveredRecipes() -> [ObjectRecord] {
        let book = RecipeBook(store: store, classes: classes)
        let facts = PantryFacts(store: store, classes: classes)
        let groceries = Groceries(store: store, classes: classes)
        return book.recipes().filter { recipe in
            let all = book.lines(of: recipe)
            guard !all.contains(where: { line in line.ingredient.map { groceries.isOn($0.title) } ?? false }) else {
                return false
            }
            let needed = all.filter(Self.isNeeded)
            return !needed.isEmpty && needed.allSatisfy { isPlaced($0, facts: facts) }
        }
    }

    /// Not optional, not "to taste" and not a staple, by his own flag or the shop guide's (plain "Salt", "1 tbsp olive
    /// oil"), as the Pantry reads it.
    public static func isNeeded(_ line: RecipeBook.Line) -> Bool {
        !line.line.optional && !line.line.toTaste && !line.isStaple
            && !AisleGuide.isStaple(IngredientLine.key(for: line.line.name))
    }

    /// In a place he put it, and not known to be out.
    private func isPlaced(_ line: RecipeBook.Line, facts: PantryFacts) -> Bool {
        line.ingredient.map {
            PantryPlaces(store: store, classes: classes).place(of: $0) != nil && !facts.isOut($0)
        } ?? false
    }

    /// He has it: known to be in or low, or in a place with nothing said against it, and not waiting on To get.
    func isHere(_ line: RecipeBook.Line, facts: PantryFacts) -> Bool {
        guard let ingredient = line.ingredient, !facts.isOut(ingredient),
              !Groceries(store: store, classes: classes).isOn(ingredient.title) else { return false }
        return facts.fact(of: ingredient) != nil || isPlaced(line, facts: facts)
    }
}
