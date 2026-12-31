import Foundation

/// Her receipt is her own words, so it is held to what the patch really did.
enum RoomReceipt {
    /// Words that own up to being words.
    private static let named: Set<String> = ["line", "lines", "word", "words", "title", "caption", "text", "sentence"]

    /// The line for a patch that wrote fixed words and nothing else, when hers says more than that; nil when hers stands.
    /// "Thirsty and due this week, set" once came with only those words put under the title, and none of his plants
    /// beside them. A line with a {token} does show his things, so hers stands.
    static func wordsOnly(_ say: String, from before: RoomDocument, to after: RoomDocument) -> String? {
        guard before.look == after.look, before.color == after.color, before.reach == after.reach,
              after.parts.count >= before.parts.count else { return nil }
        let changed = after.parts.filter { before.part($0.id) != $0 }
        guard !changed.isEmpty, before.parts.allSatisfy({ after.part($0.id) != nil }), changed.allSatisfy({ part in
            let old = before.part(part.id)
            return ["line", "lines"].contains(part.kind) && !shown(part).contains("{")
                && (old == nil || old?.kind == part.kind && old?.place == part.place
                    && old?.props.filter { $0.key != "color" } != part.props.filter { $0.key != "color" })
        }) else { return nil }
        let said = Set(say.lowercased().split { !$0.isLetter }.map(String.init))
        guard named.isDisjoint(with: said) else { return nil }
        let places = Set(changed.map(\.place))
        let spot = places.isSubset(of: ["switcher", "needs"]) ? " under the title" : places == ["caption"] ? " in the caption" : ""
        let isNew = changed.allSatisfy { before.part($0.id) == nil }
        return "Words\(spot), \(isNew ? "added" : "changed")"
    }

    /// What the room draws of a line: its words or windows when it has them, and its text only when it doesn't.
    private static func shown(_ part: RoomPart) -> String {
        for key in ["words", "windows"] {
            if case let .array(items)? = part.props[key], !items.isEmpty { return RoomDocument.text(items) }
        }
        return RoomDocument.text(part.props)
    }
}
