import Foundation

/// How many days fresh food usually keeps in a fridge, for ordering what to eat first. Never shown as a use-by date:
/// a row says when he bought a thing, and this only decides which one comes first.
///
/// Days are the low to middle end of published charts. Meat and fish: University of Delaware Extension, "Keep
/// Food Safe" (ground meat and poultry 1 to 2 days, steaks and chops 3 to 5, bacon a week, fatty fish 1 to 3, shrimp
/// 3 to 5).
/// Fruit and vegetables: Texas A&M AgriLife E-200 and University of Maryland Extension. Anything the charts did not
/// cover (milk, cheese, avocado) is left out rather than guessed.
public enum FoodKeeping {
    public enum Kind: Sendable, Equatable {
        /// Past its days it is never suggested: the charts are about safety.
        case meat
        /// Past its days it is only less good, so it stays a while.
        case produce
    }

    public struct Rule: Sendable, Equatable {
        public let days: Int
        public let kind: Kind
    }

    /// Cooked food: use within 3 to 4 days (USDA), so the last good day is three after the cook.
    public static let leftoverDays = 3

    /// The rule for a name ("Baby spinach", "2 chicken thighs"), or nil when it keeps or nothing is known.
    public static func rule(for name: String) -> Rule? {
        let key = IngredientLine.key(for: name)
        let words = key.split(separator: " ").map(String.init)
        // Kept another way: these last, whatever they are made of.
        guard !words.contains(where: { kept.contains($0) }) else { return nil }
        if let rule = table[key] {
            return rule
        }
        if words.first == "ground", words.count > 1 {
            // Ground beef spoils faster than beef; ground sage is a spice.
            return table[words[words.count - 1]]?.kind == .meat ? Rule(days: 2, kind: .meat) : nil
        }
        guard words.count > 1 else { return nil }
        return table[words.suffix(2).joined(separator: " ")] ?? table[words[words.count - 1]]
    }

    private static let kept: Set<String> = [
        "frozen", "dried", "canned", "tinned", "tin", "can", "jar", "smoked", "cured", "pickled", "powder", "powdered",
    ]

    private static let table: [String: Rule] = {
        var map: [String: Rule] = [:]
        func add(_ days: Int, _ kind: Kind, _ names: String) {
            for name in names.split(separator: ",") {
                map[IngredientLine.key(for: name.trimmingCharacters(in: .whitespacesAndNewlines))] =
                    Rule(days: days, kind: kind)
            }
        }
        add(2, .meat, "chicken, chicken breast, chicken thigh, turkey, mince, beef mince, sausage, salmon, mackerel")
        add(3, .meat, "shrimp, prawn")
        add(4, .meat, "beef, steak, pork, pork chop, lamb")
        add(7, .meat, "bacon")
        add(3, .produce, "strawberry, raspberry, blackberry, blueberry, spinach, kale, rocket, arugula, chard, salad")
        add(3, .produce, "basil, parsley, coriander, cilantro, mint, dill, thyme, rosemary, sage, chive")
        add(4, .produce, "mushroom, grape, spring onion, green onion, scallion")
        add(5, .produce, "lettuce, broccoli, cauliflower, bell pepper, red pepper, peach, nectarine, pear")
        return map
    }()
}
