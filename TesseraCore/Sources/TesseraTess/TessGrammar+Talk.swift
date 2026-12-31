import Foundation

extension TessGrammar {
    /// How he is, not something to do: "I'm tired today", "I'm away until Sunday". It goes to Tess as talk, never to
    /// his
    /// tasks. A plan said the same way stays with the task rules: "I'm meeting Dana Friday", "I'm due at the dentist
    /// Monday", "I'm at the dentist Friday 3pm".
    static func isTalk(_ phrase: String) -> Bool {
        let text = phrase.lowercased().replacing("\u{2019}", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let said = text.firstMatch(of: /^(?:i'm|im|i am|i feel|i've been|i have been|we're|we are)\s+(.+)$/)
        else {
            return false
        }
        // "3 PM" and "3 p.m." are one word each here, as dictation splits them.
        let words = TessDates.joinedClocks(said.1.split(separator: " ").map(String.init))
            .flatMap { $0.split { !$0.isLetter && !$0.isNumber && $0 != ":" }.map(String.init) }
        guard let first = words.first(where: { !talkFillers.contains($0) }) else { return true }
        if planLeads.contains(first) || first.count > 4 && first.hasSuffix("ing") && !talkVerbs.contains(first) {
            return false
        }
        // Somewhere at a time is an appointment; somewhere until a time is not.
        if ["at", "with", "in", "on"].contains(first), words.isDisjoint(with: ["until", "till", "til"]) {
            return !words.contains { TessDates.clock($0) != nil && $0.contains(where: \.isLetter) || $0.contains(":") }
        }
        return true
    }

    private static let talkFillers: Set = ["so", "very", "really", "too", "just", "a", "bit", "still", "pretty", "all"]
    private static let planLeads: Set = ["due", "booked", "meant", "supposed", "scheduled", "gonna"]
    private static let talkVerbs: Set = [
        "feeling",
        "staying",
        "struggling",
        "travelling",
        "traveling",
        "aching",
        "hurting",
        "sleeping",
        "dying",
        "resting",
        "working",
        "being",
    ]
}

private extension [String] {
    func isDisjoint(with other: Set<String>) -> Bool {
        !contains(where: other.contains)
    }
}
