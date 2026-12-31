import Foundation

/// What he does a routine right after, read from the way he names it: "Read after Journal", "Walk after dinner". It is
/// his own choice, so it wins over what the Watch finds in his days (`RoutinePattern.Follows`).
public enum RoutineCue {
    /// "Walk after dinner" is "Walk" and "dinner". Nil when nothing comes after the word, or nothing before it, or when
    /// "after" belongs to the word before it ("Look after plants").
    public static func split(_ name: String) -> (name: String, after: String)? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var end = trimmed.endIndex
        while let found = trimmed.range(of: " after ", options: [.caseInsensitive, .backwards],
                                        range: trimmed.startIndex ..< end)
        {
            let head = trimmed[..<found.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
            let tail = trimmed[found.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " ,."))
            guard !head.isEmpty, !tail.isEmpty, tail.count <= 40 else { return nil }
            if !isOnePhrase(head, tail) {
                return (head, tail)
            }
            end = found.lowerBound
        }
        return nil
    }

    /// "Look after plants", "Take after photo" and "Clean up after the dog" say what to do, not when.
    private static func isOnePhrase(_ head: String, _ tail: String) -> Bool {
        func last(_ words: String) -> String {
            words.split(whereSeparator: \.isWhitespace).last?.lowercased() ?? ""
        }
        return phrasal.contains(last(head)) || (last(head) == "up" && cleanedUpAfter.contains(last(tail)))
    }

    private static let phrasal: Set = ["look", "looking", "take", "taking", "ask", "asking"]
    private static let cleanedUpAfter: Set = ["dog", "dogs", "cat", "cats", "pet", "pets", "puppy", "kitten", "kids",
                                              "children", "baby", "everyone", "myself"]

    /// The one title the words name, whatever its capitals; nil for none, or when two share it.
    public static func match<ID>(_ words: String, in titles: [(id: ID, title: String)]) -> ID? {
        let found = titles.filter {
            $0.title.trimmingCharacters(in: .whitespaces).compare(words, options: .caseInsensitive) == .orderedSame
        }
        return found.count == 1 ? found[0].id : nil
    }
}
