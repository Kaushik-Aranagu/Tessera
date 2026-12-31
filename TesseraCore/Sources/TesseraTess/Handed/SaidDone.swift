import Foundation
import TesseraCore

/// "It's paid", "it's done", "I watered it": something is over, and only the page he has open says what. Read on the
/// phone, before Tess; nothing is sent.
@MainActor
public struct SaidDone {
    /// "paid", "done", "watered".
    let word: String

    /// Words that say a thing is over. Any other ("it's moved", "it's cancelled") isn't one.
    static let known: Set = ["done", "finished", "completed", "complete", "paid", "settled", "watered", "fed", "cooked",
                             "eaten", "made", "bought", "got", "ordered", "sent", "mailed", "called", "booked",
                             "cleaned",
                             "washed", "vacuumed", "packed", "fixed", "returned", "read", "written", "tidied", "gone",
                             "ate", "wrote", "did", "handled", "sorted"]

    /// Nil when the sentence says more than that, asks, or says it isn't so.
    public init?(_ phrase: String) {
        guard !TessGrammar.asks(phrase) else { return nil }
        let text = Self.plain(phrase)
        let thing = "(?:it|that|this|they|this one|that one)"
        let shapes = [
            "\(thing)(?:'s|'re| is| are| was| has been| have been|'s been| got)(?: now| just| already| all)* ([a-z]+)",
            "(?:i |i've |i have |we )?(?:just |already )*([a-z]+) \(thing)",
            "mark \(thing) (?:as )?([a-z]+)",
            "(?:all )?([a-z]+)",
        ]
        let found = shapes.lazy.compactMap { shape -> Substring? in
            let end = "(?: up| off)?(?: now| already| today| just now)*"
            return (try? Regex(shape + end, as: (Substring, Substring).self)).flatMap { text.wholeMatch(of: $0)?.1 }
        }.first
        guard let found else { return nil }
        word = String(found)
        // One bare word is often a step in something running ("done", "finished"), so only the others count alone.
        guard text.contains(" ") || !["done", "finished", "complete", "completed", "got", "did", "read"].contains(word)
        else { return nil }
    }

    /// Her line when nothing is open that he could mean, so a sentence with no thing in it is never kept as a note. Nil
    /// for any other sentence.
    public static func whichOne(_ phrase: String) -> String? {
        if halves.contains(plain(phrase)) {
            return "I only heard “\(plain(phrase))”. Say it again"
        }
        guard let said = Self(phrase), known.contains(said.word) else { return nil }
        let word = ["did": "done", "ate": "eaten", "wrote": "written"][said.word] ?? said.word
        return "Which one is \(word)? Say it with its name"
    }

    private static let halves: Set = ["it", "it's", "its", "it is", "that's", "that is", "this is", "i've", "it was"]

    var isPaid: Bool {
        word == "paid"
    }

    /// He means the thing whose name starts with that verb ("it's watered" for "Water the fern").
    func fits(_ title: String) -> Bool {
        let verb = Self.plain(title).split(separator: " ").first.map(String.init) ?? ""
        guard verb.count > 2 else { return false }
        var forms = [verb + "ed", verb + (verb.last ?? " ").description + "ed"]
        if verb.hasSuffix("e") {
            forms.append(verb + "d")
        }
        if verb.hasSuffix("y") {
            forms.append(verb.dropLast() + "ied")
        }
        return forms.contains(word)
    }

    private static func plain(_ phrase: String) -> String {
        TessGrammar.withoutWakeWord(phrase).lowercased().replacing("’", with: "'")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ".,!;: "))
    }
}

public extension HandedThings {
    enum Heard: Sendable {
        case does(any EngineAction)
        /// Nothing changes: what she says instead.
        case says(String)
    }

    /// What his words do to the thing whose page is open. "It" is that thing; a sentence that doesn't point at it is
    /// for
    /// Tess as usual (nil).
    func hears(_ phrase: String, onPageOf id: UUID) -> Heard? {
        let said = SaidDone(phrase)
        guard said != nil || Self.points(phrase), let object = store.object(id: id),
              !object.isDeleted else { return nil }
        let handed = about(id)
        if let handed {
            if let line = alreadyDone(phrase, about: handed) {
                return .says(line)
            }
            if let action = hears(phrase, about: handed) {
                return .does(action)
            }
        }
        guard let said, SaidDone.known.contains(said.word) || said.fits(object.title) else { return nil }
        return over(object, said) ?? .says(cannot(object, handed, said))
    }

    private static func points(_ phrase: String) -> Bool {
        !TessFrame.pointing.subtracting(["here"]).isDisjoint(with: TessFrame.words(phrase.replacing("’", with: "'")))
    }

    private func over(_ object: ObjectRecord, _ said: SaidDone) -> Heard? {
        guard let classDef = object.classDef else { return nil }
        func isA(_ key: SystemCatalog.Key) -> Bool {
            classes[key].map { ClassResolver.isSubclass(classDef, of: $0) } ?? false
        }
        let isGone = ["gone", "eaten", "ate", "finished", "done"].contains(said.word)
        if isA(.bill) || isA(.debt) {
            guard ["paid", "done", "settled", "handled", "sorted", "sent", "finished"].contains(said.word)
            else { return nil }
            // A private one too: its page is open, and only its label is said back.
            return payment(of: object.id) ?? .says("Nothing is owed there now")
        }
        if isA(.task) {
            guard !said.isGone else { return nil }
            return store.value("isDone", of: object) == .bool(true) ? .says("That one is done already")
                : .does(SetTaskDone(task: object.id, done: true, time: now))
        }
        if isA(.listItem) {
            return store.value("isDone", of: object) == .bool(true) ? .says("That one is checked already")
                : .does(CheckListItem(item: object.id, time: now))
        }
        if isA(.routine) {
            // One with lifts in it is done by training, not by saying so.
            guard !said.isGone, !isTraining(object) else { return nil }
            let history = RoutineHistories(store: store, classes: classes).all(now: now, calendar: calendar)[object.id]
            return history?.doneToday != nil ? .says("That one is done for today already")
                : .does(TendRoutine(routine: object.id, at: now))
        }
        if isA(.ingredient), isGone {
            return .does(SetIngredientStock(item: object.id, level: .out, time: now))
        }
        return classDef.name == "Leftover" && isGone
            ? .does(FinishLeftover(leftover: object.id, at: now)) : nil
    }

    private func cannot(_: ObjectRecord, _ handed: Handed?, _ said: SaidDone) -> String {
        "I can’t mark \(handed?.title ?? "this one") as \(["did": "done", "ate": "eaten", "wrote": "written"][said.word] ?? said.word)"
    }
}

private extension SaidDone {
    var isGone: Bool {
        word == "gone"
    }
}
