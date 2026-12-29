import Foundation
import TesseraCore

/// "Note the size too, and I just had a large": she once added the size, logged nothing and didn't say so. So a sentence
/// that says something happened is checked here, after her answer and never by her.
@MainActor
extension RoomJob {
    /// What he is told, after "but not the rest:" or by itself.
    static let nothingLogged = "nothing was logged"

    static let askToLog = "Nothing was done yet. He also says something happened, and no call logs it. Send every call again, "
        + "and logThing beside them for what happened. If none of his kinds keeps that, send only the calls again"
    static let askToLogOrSay = "He says something happened, and nothing was logged. If one of his kinds keeps it, call "
        + "logThing. If none does, answer him again in words"

    static func andNothingLogged(_ line: String) -> String {
        let both = "\(line), and \(nothingLogged)"
        return both.count <= maxSaid ? both : "I can't do all of that, and \(nothingLogged)"
    }

    /// Whether a part of the sentence says he did or had something: "I just had a large", "watered the fern". What he
    /// tells about ("films I've seen", "borrowed tools") isn't that, nor is what he wants or how things started.
    static func saysItHappened(_ sentence: String) -> Bool {
        let plain = sentence.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        let clauses = plain.split { ",;.!?\n".contains($0) }.flatMap { String($0).components(separatedBy: " and ") }
        return clauses.contains { clause in
            var words = clause.split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
            // "Note that I just had one" says so in the middle.
            if let just = words.indices.first(where: { words[$0] == "just" && $0 > 0 && ["i", "i've"].contains(words[$0 - 1]) }) {
                words = Array(words[(just - 1)...])
            }
            while let first = words.first, ["and", "then", "also", "oh", "so", "well"].contains(first) {
                words.removeFirst()
            }
            var isHis = false
            while let first = words.first, ["i", "i've", "just"].contains(first) {
                isHis = true
                words.removeFirst()
            }
            guard let verb = words.first, isPast(verb), !words.contains("idea"), !words.contains("thought") else { return false }
            let points: Set<String> = ["a", "an", "the", "my", "another", "some", "one", "two", "three", "it", "for", "to"]
            return isHis || words.dropFirst().first.map(points.contains) ?? false
        }
    }

    private static func isPast(_ word: String) -> Bool {
        let odd: Set<String> = ["had", "ate", "drank", "did", "went", "ran", "swam", "took", "made", "slept", "woke", "wrote",
                                "gave", "saw", "met", "paid", "rode"]
        let other: Set<String> = ["need", "feed", "speed", "wanted", "needed", "liked", "loved", "used", "started", "stopped",
                                  "moved", "decided", "noticed", "realized", "wondered", "hoped", "tried", "joined",
                                  "learned", "changed"]
        return odd.contains(word) || word.count > 4 && word.hasSuffix("ed") && !other.contains(word)
    }

    /// Her second answer with whatever she left out of it: she was told that nothing was done, and may send only the log.
    static func merged(_ calls: [Call], after first: [Call]) -> [Call] {
        let isLogged = calls.contains { $0.name == "logThing" }
        return first.filter { old in
            guard !calls.contains(where: { $0.name == old.name }) else { return false }
            guard old.name == cantDo, isLogged else { return true }
            // "I can't log that", when now she did.
            let words = Set(part(from: old.input).lowercased().split { !$0.isLetter }.map(String.init))
            return words.isDisjoint(with: ["log", "add", "record", "note", "count", "keep"])
        } + calls
    }

    /// An answer that is whole in `maxSaid`: one still too long the second time ends after a word, never inside one.
    static func whole(_ text: String) -> String {
        guard text.count > maxSaid else { return text }
        var words = text.prefix(maxSaid).split(separator: " ").map(String.init)
        // The last one may be cut, and the mark needs its room.
        repeat { words.removeLast() } while words.count > 1 && words.joined(separator: " ").count > maxSaid - 1
        return words.joined(separator: " ").trimmingCharacters(in: .punctuationCharacters) + "\u{2026}"
    }
}
