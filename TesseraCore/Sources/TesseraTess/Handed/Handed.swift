import Foundation
import TesseraCore

/// What Tess says about one thing he carried to her (sheet 428): up to two questions the phone can answer by itself,
/// then "Tell me", with things he could say about it.
///
/// A question is only here when its answer is known, so the wheel never holds an empty one. Nothing is sent anywhere.
/// No line ends in a full stop.
public struct Handed: Sendable {
    /// One door of the wheel.
    public struct Question: Equatable, Sendable {
        /// "Why first", "Cook it".
        public let ask: String
        /// Her answer, one or two short lines.
        public let lines: [String]
        /// What it is known from. Empty when the answer says it all.
        public let small: String

        public init(_ ask: String, _ lines: [String], small: String = "") {
            self.ask = ask
            self.lines = lines
            self.small = small
        }
    }

    /// Something he could say about it, or tap.
    public struct Saying: Sendable {
        public let words: String
        /// What it does, with the usual Undo. Nil: the words go to Tess as if he had said them, and the phone's own
        /// grammar reads them (checked before they are offered).
        public let action: (any EngineAction)?

        public init(words: String, action: (any EngineAction)? = nil) {
            self.words = words
            self.action = action
        }
    }

    /// The thing's whole name.
    public let title: String
    /// At most two.
    public let questions: [Question]
    /// Under "Tell me", at most two.
    public let sayings: [Saying]
    /// The open task a time or a day said now would move.
    let moves: UUID?

    public init(title: String, questions: [Question], sayings: [Saying], moves: UUID? = nil) {
        self.title = title
        self.questions = questions
        self.sayings = sayings
        self.moves = moves
    }

    static let most = 2
}

/// Works out what a held thing can be asked. A private thing gives nil, so its name is never said back.
@MainActor
public struct HandedThings {
    /// What the rooms already tell Tess: the same clock and day words.
    let facts: RoomFacts
    let unit: MassUnit

    public init(engine: ActionEngine, now: Date = .now, calendar: Calendar = .current, unit: MassUnit = .kilograms) {
        facts = RoomFacts(engine: engine, now: now, calendar: calendar)
        self.unit = unit
    }

    var engine: ActionEngine {
        facts.engine
    }

    var store: ObjectStore {
        facts.store
    }

    var classes: [SystemCatalog.Key: ClassDef] {
        facts.classes
    }

    var now: Date {
        facts.now
    }

    var calendar: Calendar {
        facts.calendar
    }

    /// Any object he can hold, or a lift by its class id. Nil when it is gone, private, or not something to ask about.
    public func about(_ id: UUID) -> Handed? {
        guard let object = store.object(id: id) else { return store.classDef(id: id).flatMap(lift) }
        guard !object.isDeleted, let classDef = object.classDef else { return nil }
        func isA(_ key: SystemCatalog.Key) -> Bool {
            classes[key].map { ClassResolver.isSubclass(classDef, of: $0) } ?? false
        }
        // A bill always reads private outside the Purse. The Purse shows its name, so there it can be asked about.
        if isA(.bill) {
            return bill(object)
        }
        guard !isPrivate(object) else { return nil }
        if isA(.ingredient) {
            return ingredient(object)
        }
        if isA(.recipe) {
            return recipe(object)
        }
        if isA(.listItem) {
            return items([object])
        }
        if isA(.task) {
            return task(object)
        }
        if isA(.note) {
            return note(object)
        }
        if isA(.routine) {
            return routine(object)
        }
        return classDef.name == "Leftover" ? leftover(object) : nil
    }

    /// Several list items held as one ("Avocado and lime").
    public func about(items ids: [UUID]) -> Handed? {
        let found = ids.compactMap { store.object(id: $0) }.filter {
            !$0.isDeleted && !isPrivate($0)
        }
        // One of them is private or gone: say nothing rather than name only the rest.
        return found.count == ids.count && !found.isEmpty ? items(found) : nil
    }

    /// What his words do to the thing in her hand, or nil when they are for Tess as usual. "It's gone", "Spinach is
    /// gone" and "gone" are one saying; "make it 8 pm" and "move it to Friday" move a held task to any time he says.
    public func hears(_ phrase: String, about handed: Handed) -> (any EngineAction)? {
        let said = Self.key(phrase, name: handed.title)
        guard !said.isEmpty, !TessGrammar.asks(phrase) else { return nil }
        if let match = handed.sayings.first(where: { Self.key($0.words, name: handed.title) == said }) {
            return match.action
        }
        return handed.moves.flatMap { move($0, said: phrase) }
    }

    func isPrivate(_ object: ObjectRecord) -> Bool {
        ObjectPrivacy.shownLabel(of: object, in: store, classes: classes) != nil
    }

    // MARK: Putting one together

    func handed(_ title: String, _ questions: [Handed.Question?], say: [Handed.Saying?],
                moves: UUID? = nil) -> Handed
    {
        // A note's name can hold the marks of a link; he never sees them.
        let title = NotesBack.plain(title)
        // True of anything, so "Tell me" is never empty.
        let reminder = phrase("Remind me about \(Self.small(title)) tomorrow")
        return Handed(title: title, questions: Array(questions.compactMap(\.self).prefix(Handed.most)),
                      sayings: Array((say + [reminder]).compactMap(\.self).prefix(Handed.most)), moves: moves)
    }

    /// Words for Tess, only when the phone's own grammar does something with them.
    func phrase(_ words: String) -> Handed.Saying? {
        let context = TessContext(now: now, calendar: calendar)
        return TessGrammar(store: store, classes: classes).parse(words, context: context)
            .map { _ in Handed.Saying(words: words, action: nil) }
    }

    /// The words that tell sayings apart: no case, no marks, no thing's name and no "it's".
    static func key(_ phrase: String, name: String) -> String {
        func words(_ text: String) -> [String] {
            TessGrammar.withoutWakeWord(text).lowercased().replacing("’", with: "'")
                .split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
        }
        let skipped = Set(words(name) + ["it", "it's", "its", "is", "the", "are", "i", "of", "they", "they're"])
        return words(phrase).filter { !skipped.contains($0) }.joined(separator: " ")
    }

    /// "Black bean tacos" inside a sentence.
    static func small(_ name: String) -> String {
        name.prefix(1).lowercased() + name.dropFirst()
    }

    static func capital(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }

    func days(from start: Date, to end: Date) -> Int {
        let day = TesseraDay(calendar: calendar)
        return calendar.dateComponents([.day], from: day.day(of: start), to: day.day(of: end)).day ?? 0
    }

    /// "today", "yesterday", "Sunday" within a week, "Dec 12" before that.
    func since(_ date: Date) -> String {
        let word = facts.day(date)
        return word.hasPrefix("last ") ? String(word.dropFirst(5)) : word
    }

    /// The newest note he wrote about it, in his words.
    func noted(_ notes: [ObjectRecord]) -> Handed.Question? {
        let open = notes.first {
            !$0.isDeleted && !isPrivate($0)
        }
        guard let open else { return nil }
        let words = RoomFacts.short(store.value("body", of: open)?.stringValue ?? open.title)
        return words.isEmpty ? nil : .init("Your note", ["“\(words)”"], small: "Written \(since(open.createdAt))")
    }
}
