import Foundation
import TesseraCore

/// What Tess can say about one thing handed to her in the Galley (sheet 428). Every answer is already in his kitchen,
/// so it comes at once and nothing is sent. A question with no true answer isn't here. The last one is always
/// "Tell me", with words the app understands today.
struct GalleyAsk: Equatable {
    /// The word on the wheel: "Why first".
    let word: String
    /// Two short lines at most.
    let lines: [String]
    /// The even smaller line under them; empty when there is nothing more to say.
    var more = ""
}

extension GalleyEatFirst {
    /// Three questions at most, the last one "Tell me".
    static let mostAsks = 3

    /// About a food to use first: why it leads, what it goes in, what he can say.
    func asks(food: EatFirst.Row) -> [GalleyAsk] {
        let name = food.name.lowercased()
        var asks: [GalleyAsk] = []
        if food.kind == .leftover {
            asks.append(GalleyAsk(word: "Why first", lines: [food.line]))
        } else if let rule = FoodKeeping.rule(for: food.name) {
            // Days are said only for fruit and vegetables: for meat they could read as "still safe".
            let why = rule.kind == .produce ? "It keeps about \(rule.days) \(rule.days == 1 ? "day" : "days")"
                : "Fresh meat and fish go first"
            asks.append(GalleyAsk(word: "Why first", lines: [why], more: food.line))
        }
        let dishes = ideas.filter { $0.uses.contains(food.name) }
        if let dish = dishes.first {
            asks.append(GalleyAsk(word: "Cook it", lines: dishes.prefix(2).map(Self.dishLine),
                                  more: Self.missingLine(dish)))
        }
        let cook = dishes.first.map { "Cook \($0.title.lowercased()) tomorrow" }
        // Leftovers aren't bought; he can still say when he wants the dish again.
        let more = food.kind == .leftover ? "Cook \(name) tomorrow" : "Buy \(name)"
        return asks + [Self.tellMe([cook, more])]
    }

    /// About tonight's dinner: when to start, what it still needs, what he can say. A private dish has no questions.
    func asks(dinner title: String, start: String, minutes: Int?, isPrivate: Bool) -> [GalleyAsk] {
        guard !isPrivate else { return [] }
        var asks: [GalleyAsk] = []
        if let minutes {
            asks.append(GalleyAsk(word: "How long", lines: [Self.cookObject(title: title, minutes: minutes)],
                                  more: "Start at \(start)"))
        }
        if let toGet {
            asks.append(GalleyAsk(word: "To get", lines: [Self.sentence(toGet)]))
        }
        // A private thing has no name to say, and "2 more" isn't something to buy.
        let buy = toGet.flatMap { $0.contains(RecipeStock.privateItem) || $0.hasSuffix(" more") ? nil : "Buy \($0)" }
        return asks + [Self.tellMe([buy, "Cook \(title.lowercased()) tomorrow"])]
    }

    /// What tonight's dinner still needs: "avocado and lime". Nil when it needs nothing, or nothing is known.
    var toGet: String? {
        guard let dinnerNeeds, dinnerNeeds.hasPrefix("Needs ") else { return nil }
        return String(dinnerNeeds.dropFirst("Needs ".count))
    }

    /// Two things he could say, each one the app understands today.
    private static func tellMe(_ says: [String?]) -> GalleyAsk {
        GalleyAsk(word: "Tell me", lines: says.compactMap(\.self).map { "“\($0)”" }, more: "I’ll write it down")
    }

    private static func sentence(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }

    private static func dishLine(_ dish: DinnerIdeas.Row) -> String {
        let name = shortName(dish.title) ?? dish.title
        return dish.minutes.map { "\(name), \($0) min" } ?? name
    }

    private static func missingLine(_ dish: DinnerIdeas.Row) -> String {
        let names = dish.missing.map { $0.lowercased() }
        return names.isEmpty ? "Everything is here" : "Needs \(names.joined(separator: " and "))"
    }
}
