import Foundation
import TesseraCore

/// "Undo", "undo that", "take that back": said or typed, it does what a tap on Undo does. Read on the phone; nothing is
/// sent, and it is never kept as a note.
@MainActor
public enum SaidUndo {
    public static let nothing = "Nothing to undo"

    /// Only when he says nothing more than that: "undo the bench set" names a thing, so it isn't one.
    public nonisolated static func isSaid(_ phrase: String) -> Bool {
        var words = TessGrammar.withoutWakeWord(phrase).lowercased().replacing("’", with: "'")
            .replacing(/[,.!?;:…]+/, with: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        words.trimPrefix(/(?:(?:no|oh|oops|whoops|wait|sorry|actually|ok|okay|please|tess|can you|could you) )+/)
        let thing = "(?:it|that|this|that one|this one|the last one|the last thing|the last change)"
        let shapes = [
            "undo(?: \(thing))?(?: again)?",
            "take \(thing) back",
            "take back \(thing)",
            "put (?:it|that|this) back(?: how it was| the way it was)?",
            "(?:reverse|revert) \(thing)",
        ]
        let end = "(?: please| now| tess)*"
        return shapes.contains { shape in
            (try? Regex(shape + end)).flatMap { words.wholeMatch(of: $0) } != nil
        }
    }

    /// Takes back the newest change of the last ten minutes. Nil when there is none.
    public static func takeBack(engine: ActionEngine) -> (line: String, isBack: Bool)? {
        // A change is stamped with the real time, also when a demo shifts the app's clock.
        guard let entry = UndoLog.latest(engine: engine, now: .now) else { return nil }
        switch UndoLog.undo(entry.id, engine: engine) {
        case .putBack: return (line(for: entry), true)
        case let .blocked(line): return (line, false)
        case .gone: return nil
        }
    }

    /// The thing first, since its own line has gone: "Tacos, 7 added" reads "Tacos, taken back".
    public static func line(for entry: UndoEntry) -> String {
        let thing = entry.sentence.firstRange(of: ", ").map { String(entry.sentence[..<$0.lowerBound]) }
            ?? entry.sentence
        return "\(thing), \(entry.isMoney ? "reversed" : "taken back")"
    }
}
