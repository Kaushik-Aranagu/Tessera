import Foundation
import TesseraCore

/// What he may say, built from the names on screen and the ones he uses. It primes the recogniser, and then puts right
/// a
/// name it clearly misheard ("romanian dead lift", "goblet squad"). Pure text, no audio. Anything short of clear stays
/// as he said it: a wrong fix is worse than a misspelled name.
public struct VoiceLexicon: Sendable, Equatable {
    /// What may be put right when it is misheard.
    public enum Kind: Int, Sendable, Comparable {
        /// A hint for the recogniser only.
        case hint
        /// Written apart or together ("corn flakes"); a food one letter off is often another food.
        case food
        /// Also one letter off, since the whole list of exercises says what else he could mean.
        case exercise

        public static func < (one: Kind, other: Kind) -> Bool {
            one.rawValue < other.rawValue
        }
    }

    public struct Entry: Sendable, Equatable {
        public var name: String
        /// Where it came from, so the focused thing outranks the rest.
        public var boost: Double
        public var kind: Kind
        let words: [String]
        let squashed: String

        init(name: String, boost: Double, kind: Kind) {
            self.name = name
            self.boost = boost
            self.kind = kind
            words = VoiceLexicon.words(name)
            squashed = words.joined()
        }
    }

    /// Apple's limit for the hints ("no more than 100"), and its advice to keep each one short.
    public static let hintLimit = 100
    static let hintWords = 4

    public private(set) var entries: [Entry] = []
    /// Every exercise he could mean, his or not: said right, it is left alone.
    private var known: Set<[String]> = []
    private var exerciseWords: Set<String> = []

    public init(names: [(name: String, boost: Double)] = []) {
        for name in names {
            add(name.name, boost: name.boost)
        }
    }

    mutating func add(_ name: String, boost: Double, kind: Kind = .hint) {
        let entry = Entry(name: name.trimmingCharacters(in: .whitespacesAndNewlines), boost: boost, kind: kind)
        guard !entry.words.isEmpty else { return }
        if let at = entries.firstIndex(where: { $0.words == entry.words }) {
            entries[at].boost = max(entries[at].boost, boost)
            if kind > entries[at].kind {
                entries[at].kind = kind
                entries[at].name = entry.name
            }
        } else {
            entries.append(entry)
        }
    }

    mutating func knows(exercise name: String) {
        let words = Self.words(name)
        guard !words.isEmpty else { return }
        known.insert(words)
        exerciseWords.formUnion(words)
    }

    /// Strings to hand the recogniser as context, most useful first.
    public func contextualStrings(limit: Int = VoiceLexicon.hintLimit) -> [String] {
        let short = entries.enumerated().filter { $0.element.words.count <= Self.hintWords }
        return short.sorted { ($1.element.boost, $0.offset) < ($0.element.boost, $1.offset) }
            .prefix(min(limit, Self.hintLimit)).map(\.element.name)
    }

    /// Lowercase, letters and digits only.
    static func words(_ text: String) -> [String] {
        text.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    // MARK: Putting a name right

    /// `transcript` with the names it clearly misheard put right. A name fits when only its spaces differ ("dead
    /// lift"),
    /// or, for an exercise, when one letter of one word does and the rest of the name is there ("goblet squad"). What
    /// is
    /// already a name, a number, a plural, another exercise's word or could be two names stays as it was heard.
    public func resolve(_ transcript: String) -> String {
        let said = transcript.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard entries.contains(where: { $0.kind != .hint }) else { return transcript }
        var out: [String] = []
        var index = 0
        while index < said.count {
            guard let (length, name) = match(said[index...]) else {
                out.append(said[index])
                index += 1
                continue
            }
            let run = said[index ..< index + length]
            if let name {
                let last = run.last ?? ""
                out.append(name + last.suffix(last.reversed().prefix { !($0.isLetter || $0.isNumber) }.count))
            } else {
                out += run
            }
            index += length
        }
        return out.joined(separator: " ")
    }

    /// The longest run at the start that is a name: how many words, and what to write for them (nil leaves them).
    private func match(_ said: ArraySlice<String>) -> (length: Int, name: String?)? {
        let longest = (entries.map(\.words.count).max() ?? 0) + 1
        for length in stride(from: min(longest, said.count), through: 1, by: -1) {
            let run = said.prefix(length)
            // A comma or a full stop inside it ends the name.
            guard run.dropLast().allSatisfy({ $0.last?.isLetter == true }), let first = run.first?.first,
                  first.isLetter, run.allSatisfy({ !$0.isEmpty }) else { continue }
            let heard = run.flatMap(Self.words)
            if known.contains(heard) || entries.contains(where: { $0.words == heard }) {
                return (length, nil)
            }
            guard !heard.contains(where: Self.isNumber) else { continue }
            let fits = entries.filter { $0.kind != .hint && fits(heard, $0) }
            if fits.count == 1 {
                return (length, fits[0].name)
            }
        }
        return nil
    }

    private func fits(_ heard: [String], _ entry: Entry) -> Bool {
        if entry.squashed.count >= 7, heard.joined() == entry.squashed {
            return true
        }
        guard entry.kind == .exercise, entry.words.count > 1 else { return false }
        if heard.count == entry.words.count {
            return isOneLetterOff(heard, entry.words)
        }
        guard heard.count == entry.words.count + 1 else { return false }
        // "romanian dead left": one word heard as two.
        return entry.words.indices.contains { at in
            isOneLetterOff(heard[..<at] + [heard[at] + heard[at + 1]] + heard[(at + 2)...], entry.words)
        }
    }

    private func isOneLetterOff(_ heard: [String], _ name: [String]) -> Bool {
        let off = zip(heard, name).filter { $0 != $1 }
        guard off.count == 1, let (word, right) = off.first, word.count >= 3, right.count >= 3,
              // "squats", "raised": the same word another way.
              !word.hasPrefix(right), !right.hasPrefix(word),
              !exerciseWords.contains(word), !Self.plain.contains(word) else { return false }
        return Self.editDistance(word, right) == 1 && zip(heard, name).contains { $0 == $1 && $0.count >= 3 }
    }

    /// Everyday words that are one letter from a word in an exercise's name.
    static let plain: Set<String> = ["now", "how", "low", "not", "our", "and", "this", "that", "then", "than", "for",
                                     "her", "his", "was", "has", "had", "let", "get", "got", "lot", "last", "late"]
    static let numbers: Set<String> = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
        "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty", "thirty", "forty",
        "fifty", "sixty", "seventy", "eighty", "ninety", "hundred", "thousand", "half", "point",
    ]

    static func isNumber(_ word: String) -> Bool {
        numbers.contains(word) || word.contains(where: \.isNumber)
    }

    static func editDistance(_ first: String, _ second: String) -> Int {
        let other = Array(second)
        var previous = Array(0 ... other.count)
        for (row, letter) in first.enumerated() {
            var current = [row + 1]
            for (column, against) in other.enumerated() {
                current.append(min(previous[column + 1] + 1, current[column] + 1,
                                   previous[column] + (letter == against ? 0 : 1)))
            }
            previous = current
        }
        return previous[other.count]
    }
}

public extension TessFrame {
    /// The names he can say here. Private things arrive under their label; anything that isn't Claude-safe (Purse
    /// names) is left out, so money and body names never reach the recogniser's context.
    var vocabulary: VoiceLexicon {
        var out = VoiceLexicon()
        let focus = referent()?.item.name
        for element in elements where element.isShown {
            for item in element.items where item.taint == .claudeSafe {
                out.add(item.name, boost: item.name == focus ? VoiceLexicon.Boost.focus : VoiceLexicon.Boost.screen)
            }
        }
        for name in [room.capitalized, door, window].compactMap(\.self) {
            out.add(name, boost: VoiceLexicon.Boost.place)
        }
        return out
    }
}

public extension VoiceLexicon {
    /// What comes first when there are more names than the recogniser takes.
    enum Boost {
        static let focus = 10.0, screen = 9.0, exercise = 8.0, alias = 7.0, food = 6.0, made = 5.0, expert = 4.0
        static let place = 1.0
    }

    /// How many of each he uses go in, so no one of them crowds out the rest.
    private enum Most {
        static let exercises = 45, foods = 30, made = 12
    }

    /// The names on screen, then his own wherever he is: the exercises in his routines and last workouts, the foods he
    /// buys and cooks with, what he made by talking, and the experts. Nothing private, and nothing leaves the phone.
    @MainActor
    init(engine: ActionEngine, frame: TessFrame? = nil, experts: [String] = []) {
        self = frame?.vocabulary ?? VoiceLexicon()
        let store = engine.store, classes = engine.classes
        func newest(_ key: SystemCatalog.Key) -> [ObjectRecord] {
            classes[key].map { store.objects(of: $0) }?.sorted { $0.updatedAt > $1.updatedAt } ?? []
        }

        func aliases(_ exercise: ClassDef) -> [String] {
            (store.classValue("aliases", of: exercise)?.stringValue ?? "").split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
        }
        if let exercise = classes[.exercise] {
            for one in ClassResolver.descendants(of: exercise) {
                for name in [one.name] + aliases(one) {
                    knows(exercise: name)
                }
            }
        }
        var used: Set<UUID> = []
        for slot in newest(.slot) + newest(.exerciseEntry).prefix(200) where used.count < Most.exercises {
            guard let exercise = store.linkedClass("exercise", of: slot),
                  used.insert(exercise.id).inserted else { continue }
            add(exercise.name, boost: Boost.exercise, kind: .exercise)
            for alias in aliases(exercise).prefix(2) {
                add(alias, boost: Boost.alias)
            }
        }
        let groceries = Groceries(store: store, classes: classes)
        // A row on the list can hold its amount too ("1 can chickpeas"); its food is the name.
        let listed = groceries.aisles().flatMap(\.items)
            .map { groceries.ingredient(of: $0.object)?.title ?? $0.object.title }
        var foods: Set<String> = []
        for food in listed + newest(.ingredient).map(\.title) where foods.count < Most.foods {
            guard !food.contains(where: \.isNumber), !ObjectPrivacy.containsPrivateWord(food, in: store),
                  foods.insert(food.lowercased()).inserted else { continue }
            add(food, boost: Boost.food, kind: .food)
        }
        for room in MadeRooms(bind: RoomBind(store: store, classes: classes)).recent.filter({ !$0.isPrivate })
            .prefix(Most.made)
            where !ObjectPrivacy.containsPrivateWord(room.title, in: store)
        {
            add(room.title, boost: Boost.made)
        }
        for expert in experts {
            add(expert, boost: Boost.expert)
        }
    }
}
