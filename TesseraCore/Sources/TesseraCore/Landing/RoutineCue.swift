import Foundation

/// What he does a routine right after, read from the way he names it: "Read after Journal", "Walk after dinner". It is
/// his own choice, so it wins over what the Watch finds in his days (`RoutinePattern.Follows`).
public enum RoutineCue {
    /// "Walk after dinner" is "Walk" and "dinner". Nil when nothing comes after the word, or nothing before it.
    public static func split(_ name: String) -> (name: String, after: String)? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let found = trimmed.range(of: " after ", options: [.caseInsensitive, .backwards]) else { return nil }
        let head = trimmed[..<found.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
        let tail = trimmed[found.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " ,."))
        guard !head.isEmpty, !tail.isEmpty, tail.count <= 40 else { return nil }
        return (head, tail)
    }

    /// The one title the words name, whatever its capitals; nil for none, or when two share it.
    public static func match<ID>(_ words: String, in titles: [(id: ID, title: String)]) -> ID? {
        let found = titles.filter {
            $0.title.trimmingCharacters(in: .whitespaces).compare(words, options: .caseInsensitive) == .orderedSame
        }
        return found.count == 1 ? found[0].id : nil
    }
}
