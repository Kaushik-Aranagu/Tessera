import Foundation

/// Finds notes and lists by the words in them. Forgiving, because he remembers the subject and not the sentence: case,
/// accents, word order and endings don't matter, and when nothing has every word, what has most of them is shown.
/// The one place the Log searches, so a search by meaning can take over here.
public enum NoteSearch {
    public struct Text: Equatable, Sendable {
        public let id: UUID
        public let title: String
        public let body: String
        public let changed: Date

        public init(id: UUID, title: String, body: String, changed: Date) {
            self.id = id
            self.title = title
            self.body = body
            self.changed = changed
        }
    }

    public struct Match: Equatable, Sendable {
        public let id: UUID
        /// The line that says it, when that isn't the title.
        public let line: String?
        /// Every word asked for was found, not only most of them.
        public let isWhole: Bool
    }

    /// Words that say how he is asking, not what for.
    private static let filler: Set = [
        "a", "about", "an", "and", "for", "from", "i", "in", "is", "it", "list", "me", "my", "note", "notes", "of",
        "on", "or", "that", "the", "to", "was", "what", "where", "with", "wrote",
    ]

    /// Best first: every word before most of them, then words in the title, then the newest.
    public static func find(_ query: String, in texts: [Text]) -> [Match] {
        let all = words(query)
        let asked = all.filter { !filler.contains($0) }
        let wanted = Set((asked.isEmpty ? all : asked).map(stem))
        guard !wanted.isEmpty else { return [] }
        let scored = texts.compactMap { text -> (text: Text, hits: Int, titled: Int)? in
            let titled = hits(wanted, in: text.title)
            let found = titled.union(hits(wanted, in: text.body))
            return found.isEmpty ? nil : (text, found.count, titled.count)
        }
        let most = scored.map(\.hits).max() ?? 0
        // One word of three is not what he asked for.
        guard most * 2 >= wanted.count else { return [] }
        return scored.filter { $0.hits == most }
            .sorted {
                ($0.titled, $0.text.changed, $0.text.id.uuidString)
                    > ($1.titled, $1.text.changed, $1.text.id.uuidString)
            }
            .map {
                Match(id: $0.text.id, line: $0.titled == most ? nil : line(of: wanted, in: $0.text),
                      isWhole: most == wanted.count)
            }
    }

    private static func line(of wanted: Set<String>, in text: Text) -> String? {
        let lines = text.body.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0 != text.title }
        let best = lines.enumerated().max { one, other in
            (hits(wanted, in: one.element).count, -one.offset) < (hits(wanted, in: other.element).count, -other.offset)
        }
        return best.flatMap { hits(wanted, in: $0.element).isEmpty ? nil : $0.element }
    }

    /// The wanted words a text has: a word counts when it starts with one ("land" finds "landlord"). Two letters or
    /// fewer must be the whole word.
    private static func hits(_ wanted: Set<String>, in text: String) -> Set<String> {
        let words = words(text)
        return wanted.filter { want in
            words.contains { want.count > 2 ? $0.hasPrefix(want) : $0 == want }
        }
    }

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
            .replacing("'", with: "").replacing("\u{2019}", with: "")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Without its ending, so "photos" finds "photo" and "calling" finds "call".
    private static func stem(_ word: String) -> String {
        for ending in ["ing", "es", "ed", "s"]
            where word.hasSuffix(ending) && word.count - ending.count >= 4 && !word.hasSuffix("ss") {
            return String(word.dropLast(ending.count))
        }
        return word.count == 4 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : word
    }
}
