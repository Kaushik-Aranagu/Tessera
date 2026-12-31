import Foundation
import TesseraCore

/// What a hand does on a screen, said instead: the time he has (sheet 429) and two notes joined (sheet 431). Read on
/// the phone, before Tess; nothing is sent.
@MainActor
public enum SpokenHands {
    // MARK: The time he has

    /// The minutes in "I have 20 minutes", "I've got half an hour", "what fits in an hour". Nil for anything else, so
    /// "I have 20 minutes of reading to do" and "timer 20 minutes" stay what they are.
    public nonisolated static func minutesFree(in phrase: String) -> Int? {
        let text = plain(phrase)
        let lead = #/
            ^(?:(?:so\s)?(?:i(?:\sonly)?\shave(?:\sgot)?|i've(?:\sgot)?|i\sgot|got|we\shave)(?:\s(?:only|just|about|maybe|like))?
            |what\s(?:fits|can\si\sdo|could\si\sdo|should\si\sdo)\s(?:in|with))\s+
        /#
        guard let start = text.firstMatch(of: lead) else { return nil }
        let rest = text[start.range.upperBound...].replacing(
            /\s+(?:free|spare|left|now|right now|to spare|before i go|before i leave|what (?:fits|can i do|should i do))$/,
            with: ""
        )
        if let match = rest.wholeMatch(of: /(\d{1,3}|[a-z]+(?:[ -][a-z]+)?)\s*(?:min|mins|minute|minutes)/) {
            return Int(match.1) ?? words[String(match.1).replacing("-", with: " ")]
        }
        return switch rest {
        case "half an hour", "a half hour", "half hour": 30
        case "an hour", "one hour", "1 hour", "1 hr": 60
        case "an hour and a half", "2 hours", "two hours", "a couple of hours": 90
        default: nil
        }
    }

    private nonisolated static let words = [
        "five": 5, "ten": 10, "fifteen": 15, "twenty": 20, "twenty five": 25, "thirty": 30, "forty": 40,
        "forty five": 45, "fifty": 50, "sixty": 60,
    ]

    private nonisolated static func plain(_ phrase: String) -> String {
        TessGrammar.withoutWakeWord(phrase).lowercased().replacing("’", with: "'")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: .punctuationCharacters).trimmingCharacters(in: .whitespaces)
    }

    // MARK: Kilograms or pounds

    /// The unit in "show pounds", "show weights in kilograms", "switch to lb" (sheet 426). Only how weights are shown.
    /// Nil with a number in it: "show 80 pounds" isn't about the unit.
    public nonisolated static func weightUnit(in phrase: String) -> MassUnit? {
        let shape = #/
            (?:please\s)?(?:show|use|(?:switch|change)(?:\s(?:it|them|weights))?\sto|weights?\sin)(?:\sme)?
            (?:\s(?:the|my|all))*(?:\sweights?)?(?:\sin)?\s(kilograms?|kilos?|kgs?|pounds?|lbs?)(?:\s(?:please|instead))?
        /#
        guard let match = plain(phrase).wholeMatch(of: shape) else { return nil }
        return match.1.hasPrefix("k") ? .kilograms : .pounds
    }

    // MARK: Two notes

    public enum Link: Equatable, Sendable {
        case notes(UUID, UUID)
        /// They are linked already.
        case already
        /// The note on screen is private: said without its name.
        case refused
    }

    /// "Link lamp repair and weekend", "link this note to weekend". Nil when it isn't about two notes that can each be
    /// told apart, and then Tess hears it as usual.
    public static func link(in phrase: String, onScreen: UUID?, engine: ActionEngine) -> Link? {
        guard !TessGrammar.asks(phrase),
              let said = plain(phrase)
                  .firstMatch(
                      of: /^(?:link|connect|join)\s+(?:up\s+|together\s+)?(?:the\s+)?(?:notes\s+)?(.+?)(?:\s+together)?$/
                  )
        else { return nil }
        let list = NoteList(store: engine.store, classes: engine.classes)
        let open = list.recent(limit: .max).filter {
            !$0.isDeleted && ObjectPrivacy.shownLabel(of: $0, in: engine.store, classes: engine.classes) == nil
        }
        // "Salt and pepper and weekend" can be cut in two places: the one where both sides are notes counts.
        let both = String(said.1)
        for cut in both.matches(of: /\s+(?:and|to|with)\s+/) {
            let first = String(both[..<cut.range.lowerBound]), second = String(both[cut.range.upperBound...])
            let sides = [first, second]
            let points = sides.map { ["this", "this note", "this one", "it"].contains($0) }
            guard points != [true, true] else { continue }
            let found = zip(sides, points).map { side, isThis in
                isThis ? onScreen.flatMap { engine.store.object(id: $0) } : note(named: side, in: open, engine.store)
            }
            guard let one = found[0], let two = found[1], one.id != two.id, list.isNoteObject(one) else { continue }
            guard [one, two].allSatisfy({ side in open.contains { $0.id == side.id } }) else { return .refused }
            return list.joined(to: one).contains { $0.id == two.id } ? .already : .notes(one.id, two.id)
        }
        return nil
    }

    /// The one note he means: its whole name, else the only one with every word he said in its first line.
    private static func note(named name: String, in notes: [ObjectRecord], _ store: ObjectStore) -> ObjectRecord? {
        func parts(_ text: String) -> [String] {
            text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        let wanted = parts(name.replacing(/^(?:the|my)\s+|\s+note$/, with: ""))
        guard !wanted.isEmpty else { return nil }
        let lines = notes.map { note in
            (note, parts(note.title.isEmpty ? RoomFacts.short(store.value("body", of: note)?.stringValue ?? "")
                    : note.title))
        }
        let whole = lines.filter { $0.1 == wanted }
        if !whole.isEmpty {
            return whole.count == 1 ? whole[0].0 : nil
        }
        let near = lines.filter { Set(wanted).isSubset(of: $0.1) }
        return near.count == 1 ? near[0].0 : nil
    }
}

private extension NoteList {
    func isNoteObject(_ object: ObjectRecord) -> Bool {
        guard let noteClass = classes[.note], let own = object.classDef else { return false }
        return store.isSubclass(own, ofClassID: noteClass.id)
    }
}
