import Foundation
import TesseraCore

/// "Note the size too, and I just had a large": she once added the size, logged nothing and didn't say so. So a sentence
/// that says something happened is checked here, after her answer and never by her.
@MainActor
extension RoomJob {
    /// What he is told, after "but not the rest:" or by itself.
    static let nothingLogged = "nothing was logged"

    static let leftOut = "something you asked for was left out"

    static let askToLog = "Nothing was done yet. He also says something happened, and no call logs it. Send every call again, "
        + "and logThing beside them for what happened. If none of his kinds keeps that, send only the calls again"
    static let askToLogOrSay = "He says something happened, and nothing was logged. If one of his kinds keeps it, call "
        + "logThing. If none does, answer him again in words"

    static func andNothingLogged(_ line: String) -> String {
        let both = "\(line), and \(nothingLogged)"
        return both.count <= maxSaid ? both : "I can't do all of that, and \(nothingLogged)"
    }

    /// Whether a part of the sentence says he did or had something: "I just had a large", "watered the fern". What he
    /// tells about ("films I've seen", "borrowed tools") isn't that, nor is what he wants or how things started. A
    /// question never is ("did the fern get water"), with its mark or without, as dictation leaves it out: she could log
    /// what he only asked about. Where it can't be told apart, it didn't happen.
    static func saysItHappened(_ sentence: String) -> Bool {
        let plain = sentence.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        var sentences: [(words: String, isAsked: Bool)] = []
        var rest = Substring(plain)
        while !rest.isEmpty {
            let end = rest.firstIndex { ".!?\n".contains($0) } ?? rest.endIndex
            sentences.append((String(rest[..<end]), end < rest.endIndex && rest[end] == "?"))
            rest = end < rest.endIndex ? rest[rest.index(after: end)...] : ""
        }
        return sentences.contains { holdsWhatHappened($0.words, isAsked: $0.isAsked) }
    }

    private static func holdsWhatHappened(_ sentence: String, isAsked: Bool) -> Bool {
        let fillers: Set<String> = ["and", "then", "also", "oh", "so", "well", "ok", "okay", "hey", "tess", "wait", "um"]
        func words(_ clause: String) -> [String] {
            let all = clause.split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
            return Array(all.drop { fillers.contains($0) })
        }
        let pieces: [String] = sentence.split { ",;:".contains($0) }.flatMap { String($0).components(separatedBy: " and ") }
        let clauses: [[String]] = pieces.map(words).filter { !$0.isEmpty }
        // "I watered the fern, didn't I": he is asking.
        guard !clauses.contains(where: { $0 == ["right"] || $0[0].hasSuffix("n't") && $0.dropFirst().first == "i" }) else {
            return false
        }
        var wasAsked = false
        for (index, clause) in clauses.enumerated() {
            if isAsked && index == clauses.count - 1 || isQuestion(clause) {
                wasAsked = true
            } else if clause[0] == "had", clauses[index...].contains(where: { $0.contains("been") && !$0[0].hasPrefix("i") }) {
                // "Had the fern and the orchid been watered": the end of the question is in the next part.
                wasAsked = true
            } else if saysHeDid(clause, isWhole: clauses.count == 1, canLeaveOutI: !wasAsked) {
                return true
            } else if !askers.isDisjoint(with: clause) {
                // "Tell me if I watered the fern and had a latte"
                wasAsked = true
            }
        }
        return false
    }

    /// Whether he told her to write something down or change what is kept: a part of the sentence that starts with doing
    /// so, after nothing but a polite opening. In a question that word comes later, or not at all.
    static func saysToKeep(_ sentence: String, entry: Bool) -> Bool {
        let entries: Set<String> = ["log", "add", "mark", "note", "record", "track", "save", "count", "put", "write"]
        // "Make it calmer and tell me if the fern needs water" changes what is there, and is no entry.
        let verbs = entry ? entries : entries.union(["keep", "start", "make", "create", "stop", "rename", "call", "change",
                                                     "remove", "drop", "take", "ask"])
        let polite: Set<String> = ["can", "could", "would", "will", "you", "please", "also", "just", "now", "then", "and", "so",
                                   "ok", "okay", "hey", "tess", "have", "let's", "i", "want", "need", "like", "i'd", "to"]
        let plain = sentence.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        return plain.split { ",;:.!?\n".contains($0) }.contains { piece in
            for (index, clause) in String(piece).components(separatedBy: " and ").enumerated() {
                let words = clause.split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
                let left = words.drop { polite.contains($0) }
                if let verb = left.first, verbs.contains(verb) { return true }
                // What follows a question is still asked: "did I water the fern and add food".
                if index == 0, isQuestion(words.isEmpty ? [""] : words), !words.starts(with: ["can", "you"]),
                   !words.starts(with: ["could", "you"])
                {
                    return false
                }
            }
            return false
        }
    }

    /// Her answer after a no in words went back with a push to do what she can. What it would write into his things is
    /// taken only when he said that something happened or told her to: a question must never water a plant. How the room
    /// looks may change, as he sees that and it is no fact about him.
    static func guarded(_ changes: [SaidTogether.Change], sentence: String) -> [SaidTogether.Change] {
        guard !saysItHappened(sentence) else { return changes }
        return changes.filter { change in
            switch change {
            case .room: true
            case .log: saysToKeep(sentence, entry: true)
            case .start, .keep: saysToKeep(sentence, entry: false)
            }
        }
    }

    private static let askers: Set<String> = ["who", "what", "when", "where", "why", "how", "which", "whose", "whether", "if"]

    /// A question by its first words. "Did" and "had" start one too, but also "did my stretches": see `saysHeDid`.
    private static func isQuestion(_ words: [String]) -> Bool {
        let verbs: Set<String> = ["do", "does", "have", "has", "is", "are", "was", "were", "am", "can", "could", "will", "would",
                                  "should", "shall", "may", "might", "must"]
        let first = words[0]
        let who: Set<String> = ["i", "we", "you", "he", "she", "it", "they", "that", "this", "these", "there", "anyone", "anything"]
        return askers.contains(first) || first == "what's" || first == "how's" || verbs.contains(first) || first.hasSuffix("n't")
            || ["did", "had"].contains(first) && (words.count == 1 || who.contains(words[1]))
            || words.contains("yet") || words.contains("ever")
    }

    private static func saysHeDid(_ clause: [String], isWhole: Bool, canLeaveOutI: Bool) -> Bool {
        var words = clause
        // "Note that I just had one" says so in the middle; "note how many I just had" doesn't.
        if let just = words.indices.first(where: { words[$0] == "just" && $0 > 0 && ["i", "i've"].contains(words[$0 - 1]) }) {
            guard askers.isDisjoint(with: words[..<just]) else { return false }
            words = Array(words[(just - 1)...])
        }
        let isHis = ["i", "i've", "just"].contains(words[0])
        words = Array(words.drop { ["i", "i've", "just"].contains($0) })
        guard let verb = words.first, isPast(verb), !words.contains("idea"), !words.contains("thought") else { return false }
        if isHis { return true }
        guard canLeaveOutI, words.count > 1 else { return false }
        let points: Set<String> = ["a", "an", "the", "my", "another", "some", "one", "two", "three", "it", "for", "to"]
        let next = words[1]
        if verb == "did" {
            // "Did my stretches" and "did 5 km" are all there is; "did my fern die" and "did the fern and the orchid
            // get water" ask, and only what follows tells.
            let times: Set<String> = ["today", "yesterday", "tonight", "again", "already", "earlier"]
            while let last = words.last, times.contains(last) {
                words.removeLast()
            }
            if words.count > 2, words[words.count - 2] == "this", ["morning", "afternoon", "evening"].contains(words[words.count - 1]) {
                words.removeLast(2)
            }
            return isWhole && words.count == 3 && (["my", "the", "a", "an", "two", "three"].contains(next) || Double(next) != nil)
        }
        // "Had the fern been watered" asks.
        return points.contains(next) && !(verb == "had" && words.contains("been"))
    }

    private static func isPast(_ word: String) -> Bool {
        let odd: Set<String> = ["had", "ate", "drank", "did", "went", "ran", "swam", "took", "made", "slept", "woke", "wrote",
                                "gave", "saw", "met", "paid", "rode"]
        let other: Set<String> = ["need", "feed", "speed", "wanted", "needed", "liked", "loved", "used", "started", "stopped",
                                  "moved", "decided", "noticed", "realized", "wondered", "hoped", "tried", "joined",
                                  "learned", "changed"]
        return odd.contains(word) || word.count > 4 && word.hasSuffix("ed") && !other.contains(word)
    }

    /// Her second answer with whatever she left out of it: she was told that nothing was done, and may send only the log,
    /// or one new kind of two. `isShort` when something of the first is missing and it can't be told which.
    static func merged(_ calls: [Call], after first: [Call]) -> (calls: [Call], isShort: Bool) {
        let isLogged = calls.contains { $0.name == "logThing" }
        let logWords: Set<String> = ["log", "add", "record", "note", "count", "keep"]
        // "I can't log that", when now she did, is no longer so.
        let old = first.filter { call in
            call.name != cantDo || !isLogged || logWords.isDisjoint(with: part(from: call.input).lowercased()
                .split { !$0.isLetter }.map(String.init))
        }
        var back: [Call] = [], isShort = false
        for name in Set(old.map(\.name)).sorted() {
            let had = old.filter { $0.name == name }, has = calls.filter { $0.name == name }
            let missing = had.count - has.count
            guard missing > 0 else { continue }
            let subjects = Set(has.map(subject))
            let left = had.filter { !subjects.contains(subject($0)) }
            if left.count == missing {
                back += left
            } else {
                isShort = true
            }
        }
        // In the order she first sent them.
        return (old.filter { call in back.contains { $0.id == call.id } } + calls, isShort)
    }

    /// What a call is about: the kind it names, or all it holds.
    private static func subject(_ call: Call) -> String {
        let object = (try? JSONSerialization.jsonObject(with: call.input)) as? [String: Any]
        if let kind = object?["kind"] as? String { return TrackedKind.singular(kind) }
        return call.name == cantDo ? part(from: call.input).lowercased() : String(decoding: call.input, as: UTF8.self)
    }

    /// Whether he only wants to know something. Spoken requests start like questions ("can you make it calmer"), and
    /// dictation leaves out the mark of a real one ("have the fern and the orchid been watered").
    static func onlyAsks(_ sentence: String) -> Bool {
        let fillers: Set<String> = ["and", "so", "well", "ok", "okay", "hey", "um", "please", "also", "just", "now", "then"]
        let said = TessGrammar.withoutWakeWord(sentence).lowercased()
            .split { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "\u{2019}" }.map(String.init)
        let words = Array(said.drop { fillers.contains($0) })
        guard let first = words.first else { return false }
        if ["can", "could"].contains(first), words.dropFirst().first == "you" {
            guard let verb = words.dropFirst(2).first(where: { !fillers.contains($0) }) else { return true }
            return ["see", "tell", "know", "hear", "explain", "guess"].contains(verb)
        }
        if ["have", "has", "had", "was", "were"].contains(first) {
            // "Have Tess add it", "have it sorted": he wants it done.
            let rest = words.dropFirst()
            let isToDo = first == "have" && !rest.contains("been")
                && (["tess", "it", "them"].contains(rest.first) || ["the app", "the room"].contains(rest.prefix(2).joined(separator: " ")))
            // "Had a latte and a mocha" tells; "had the fern been watered" asks.
            return !isToDo && (first != "had" || rest.contains("been") || TessGrammar.asks(sentence))
        }
        return TessGrammar.asks(sentence)
    }

    /// The words before "because": what can't be done, without the why.
    static func withoutReason(_ text: String) -> String {
        let starts = [", because ", " because ", ", since ", ", as "].compactMap { text.range(of: $0)?.lowerBound }
        guard let end = starts.min(), end > text.startIndex else { return text }
        return String(text[..<end])
    }

    /// An answer that is whole in `maxSaid`: one still too long the second time ends after a word, never inside one.
    static func whole(_ text: String) -> String {
        guard text.count > maxSaid else { return text }
        // The answer comes before its reason, and is whole without it.
        let answer = withoutReason(text)
        // What he can do about it comes last and is kept: "open Plants to check".
        if answer.count < text.count, let comma = text.range(of: ", ", options: .backwards),
           text.distance(from: text.startIndex, to: comma.lowerBound) > answer.count,
           ["open", "but", "so", "say", "try", "ask"].contains(text[comma.upperBound...].prefix { $0.isLetter }.lowercased()),
           answer.count + text[comma.lowerBound...].count <= maxSaid
        {
            return answer + text[comma.lowerBound...]
        }
        if answer.count <= maxSaid { return answer }
        var words = text.prefix(maxSaid).split(separator: " ").map(String.init)
        // The last one may be cut, and the mark needs its room.
        repeat { words.removeLast() } while words.count > 1 && words.joined(separator: " ").count > maxSaid - 1
        return words.joined(separator: " ").trimmingCharacters(in: .punctuationCharacters) + "\u{2026}"
    }
}
