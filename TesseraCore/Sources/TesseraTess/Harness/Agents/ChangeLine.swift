import Foundation
import TesseraCore

// What a talk changed, said in one line with one Undo for all of it (docs/ai/harness/direct-talk.md): everything done
// is named or counted, and so is a change that was asked for and couldn't be made. The app says it from what really
// ran, never from the model's words.

/// The changes a run asked for that didn't happen, each in a few words ("zercher squat"). A call made again later in
/// the run takes the place of the one before it, so what worked the second time isn't said to have failed.
struct RefusedCalls {
    private struct Call {
        var tool: String
        var round: Int
        var main: String
        var rest: NSDictionary
    }

    private var calls: [Call] = []

    var names: [String] {
        calls.map { Self.shortened($0.main) }
    }

    /// Notes one call's result. True when the list changed. Only the changes he can ask for count: what an expert
    /// keeps for itself (its notebook, `remember`) is its own business.
    mutating func note(tool: String, input: Data, round: Int, failed: Bool) -> Bool {
        guard TessTools.writeNames.contains(tool) else { return false }
        var rest = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any] ?? [:]
        let key = Self.mainKeys.first { rest[$0] is String }
        let said = key.flatMap { rest.removeValue(forKey: $0) as? String }?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let main = tool == "createNote" ? "the note" : said.isEmpty ? "one change" : tool == "logSet"
            ? said.lowercased() : said
        let call = Call(tool: tool, round: round, main: main, rest: rest as NSDictionary)
        let before = names
        calls.removeAll { old in
            old.tool == tool && old.round < round && (old.main == main || old.rest.isEqual(call.rest))
        }
        if failed, !calls.contains(where: { $0.tool == tool && $0.main == main && $0.rest.isEqual(call.rest) }) {
            calls.append(call)
        }
        return names != before
    }

    /// The argument that says what a call is about, in the order looked for.
    private static let mainKeys = ["exercise", "title", "task", "list", "name", "recipe", "routine", "thing", "kind",
                                   "text", "item"]

    private static func shortened(_ words: String) -> String {
        words.count <= 40 ? words : words.prefix(39).trimmingCharacters(in: .whitespaces) + "…"
    }
}

/// The line under a talk that changed something: "Deck, logged bench press 1×8 at 80 kg and squat 1×5 at 100 kg, but
/// zercher squat not done".
@MainActor
public enum ChangeLine {
    /// About three lines at the foot. The list gives way first; what wasn't done always gets its words.
    public static let limit = 120

    /// `who` is nil for Tess, who needs no name. Nil when there is nothing to say.
    public static func line(who: String?, records: [OpRecord], refused: [String] = [], limit: Int = limit) -> String? {
        let done = pieces(records)
        let not = refused.isEmpty ? nil : list(refused, showing: min(2, refused.count)) + " not done"
        guard let not else {
            return done.isEmpty ? nil : longest(done, limit: limit) { said(by: who, $0) }
        }
        return done.isEmpty ? said(by: who, not) : longest(done, limit: limit) { said(by: who, "\($0), but \(not)") }
    }

    /// The line after Undo, from what Undo could really do: `left` is what it couldn't take back, or not whole.
    public static func takenBack(who: String?, records: [OpRecord], left: [OpRecord]) -> String {
        guard !left.isEmpty else { return said(by: who, "taken back") }
        let what = longest(pieces(left), limit: limit) { $0 }
        return said(
            by: who,
            left.count < records.count ? "all but \(what) taken back" : "\(what), not fully taken back"
        )
    }

    /// As many of `done` as fit, first ones first, and how many more there are. One is always named.
    private static func longest(_ done: [String], limit: Int, _ whole: (String) -> String) -> String {
        for count in stride(from: done.count, to: 1, by: -1) {
            let line = whole(list(done, showing: count))
            if line.count <= limit {
                return line
            }
        }
        return whole(list(done, showing: 1))
    }

    private static func list(_ all: [String], showing count: Int) -> String {
        let more = all.count - count
        let shown = Array(all.prefix(count)) + (more > 0 ? ["\(more) more"] : [])
        guard let last = shown.last, shown.count > 1 else { return shown.first ?? "" }
        return shown.dropLast().joined(separator: ", ") + " and " + last
    }

    private static func said(by who: String?, _ words: String) -> String {
        guard let who else { return words.prefix(1).uppercased() + words.dropFirst() }
        return "\(who), \(words)"
    }

    /// What each record did, in its own words. "Logged bench press, logged squat" says its verb once.
    static func pieces(_ records: [OpRecord]) -> [String] {
        var verb = ""
        return records.map { record in
            let words = piece(record)
            let first = words.prefix { $0 != " " }
            defer { verb = String(first) }
            return first == verb && first.count < words.count && ["logged", "added"].contains(verb)
                ? String(words.dropFirst(first.count + 1)) : words
        }
    }

    private static func piece(_ record: OpRecord) -> String {
        if let receipt = record.receipt, !receipt.isEmpty {
            // "Size, added" beside another would read as two things.
            return ShownLine.unstopped(receipt, between: " ").replacingOccurrences(of: ", ", with: " ")
        }
        if record.summary == SecretWords.title {
            return "a private note"
        }
        let words = ShownLine.unstopped(record.summary, between: ": ")
        return words.isEmpty ? "one change" : words.prefix(1).lowercased() + words.dropFirst()
    }
}

public extension ActionEngine {
    /// Takes back every one of `records`, newest first, whether it is still drying or already kept. What it returns
    /// could not be taken back, or not whole, because something else changed it since.
    func takeBack(all records: [OpRecord]) -> [OpRecord] {
        var unread: Set<UUID> = []
        var skipped: [UUID: [Op]] = [:]
        for record in records.reversed() {
            switch undo(record) {
            case .applied, .nothingToDo: break
            case let .partial(ops): skipped[record.id] = ops
            case .unreadable: unread.insert(record.id)
            }
        }
        // Judged once all of them are back: what one couldn't put back may be gone with another.
        return records.filter { record in
            unread.contains(record.id) || (skipped[record.id] ?? []).contains(where: isLeft)
        }
    }

    /// Whether a step that couldn't be taken back still shows somewhere.
    private func isLeft(_ step: Op) -> Bool {
        if case .setValue = step {
            return store.object(id: step.objectID).map { !$0.isDeleted } ?? false
        }
        return true
    }
}
