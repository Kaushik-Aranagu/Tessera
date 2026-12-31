import SwiftUI
import TesseraCore

/// One word of the Log's switcher and what the widget shows under it. A word with nothing behind it is never offered.
struct LogWindow: Equatable {
    var name: String
    /// The line beside the switcher: the thing itself when there is one, a count from two up.
    var line: String
    var items: [WidgetItem]

    static let today = "For today"
    static let newest = "Newest"
    static let toDo = "To do"
    static let pinned = "Pinned"
    static let tess = "From Tess"

    /// The most a window turns through.
    static let limit = 4
}

@MainActor
extension LogWindow {
    /// The notes whose thing is on today: the thing is large, the note's own line is under it, then its next line.
    static func forToday(_ back: [NotesBack.Back], now: Date) -> LogWindow? {
        guard !back.isEmpty else { return nil }
        let items = back.prefix(limit).map { note in
            let more = NotesRoomContent.unstopped(note.more)
            return WidgetItem(id: "note:\(note.id.uuidString)",
                              // The switching word already says today, so the header says something new.
                              header: "Written \(NotesCopy.when(note.written, now: now, spoken: true))",
                              big: note.thingName, middle: NotesRoomContent.unstopped(note.words),
                              small: more.isEmpty ? "Tap to open it" : more,
                              bigColor: NotesRoomContent.violet, strikeable: false)
        }
        // The widget names the thing, so the line beside it does not say it again.
        return LogWindow(name: today, line: back.count == 1 ? "A note for today" : "\(back.count) notes for today",
                         items: Array(items))
    }

    /// Lists with something left. One that is used again and again counts only once he has started on it.
    static func left(in pages: LogPages) -> LogWindow? {
        let lists = (pages.doors["all"]?.rows ?? []).compactMap { row -> (row: LevelRow, lines: [ChecksBody.Line])? in
            guard case let .list(_, lines)? = pages.items[row.id]?.kind, !pages.resting.contains(row.id),
                  row.title != RecipeStock.privateItem, lines.contains(where: { !$0.done }) else { return nil }
            return (row, lines)
        }
        guard let first = lists.first else { return nil }
        let items = lists.prefix(limit).map { row, lines in
            let left = "\(lines.count { !$0.done }) left"
            let next = lines.first { !$0.done }?.text ?? ""
            return WidgetItem(id: row.id, header: toDo, big: row.title, middle: left, small: "Next, \(next)",
                              strikeable: false, bigShort: shortName(row.title))
        }
        return LogWindow(name: toDo,
                         // The one he touched last, never a count of them: that reads as a backlog.
                         line: "\(first.row.title), \(first.lines.count { !$0.done }) left",
                         items: Array(items))
    }

    /// A door's own rows as a window.
    static func rows(_ name: String, _ rows: [LevelRow], many: (Int) -> String,
                     small: (LevelRow) -> String) -> LogWindow?
    {
        let rows = rows.filter { !$0.isPrivate && $0.title != RecipeStock.privateItem }
        guard let first = rows.first else { return nil }
        return LogWindow(name: name, line: rows.count == 1 ? first.title : many(rows.count),
                         items: rows.prefix(limit).map { row in
                             WidgetItem(id: row.id, header: name, big: row.title, middle: row.sub, small: small(row),
                                        strikeable: false, bigShort: shortName(row.title))
                         })
    }

    /// The widget on a day with nothing written: a line he can say aloud. A tap opens Write.
    static let sayItem = "log.say"
    static func trySaying(line: String = "Write the first thing down") -> LogWindow {
        LogWindow(name: newest, line: line, items: [
            WidgetItem(id: sayItem, header: "Try saying", big: "The bar felt heavy", middle: "Tess writes it down",
                       small: "Tap to type it", strikeable: false),
        ])
    }

    /// The one small thing after days away (sheet 417): the list he was in the middle of and what is next on it, else
    /// the last thing he wrote. It never says when that was.
    static func leftOff(in pages: LogPages) -> RoomBack? {
        let rows = (pages.doors["all"]?.rows ?? []).filter { !$0.isPrivate && $0.title != RecipeStock.privateItem }
        for row in rows {
            guard case let .list(_, lines)? = pages.items[row.id]?.kind, lines.contains(where: \.done),
                  let next = lines.first(where: { !$0.done && $0.text != RecipeStock.privateItem }) else { continue }
            return RoomBack(id: row.id, header: "Where you left it", big: row.title, middle: "Next, \(next.text)",
                            small: progress(lines), step: ShellStep(id: openBack, verb: "Open", object: "the list"))
        }
        let note = rows.first { row in
            guard case .note? = pages.items[row.id]?.kind else { return false }
            return true
        }
        return note.map { RoomBack(id: $0.id, header: "Where you left it", big: $0.title, middle: "Your last note",
                                   small: more(on: $0, in: pages),
                                   step: ShellStep(id: openBack, verb: "Open", object: "the note")) }
    }

    /// The longest third line of that widget.
    static let smallLimit = 30

    /// How far a list he has started is, in words and only when it is true. The next thing is already on the widget.
    static func progress(_ lines: [ChecksBody.Line]) -> String {
        let done = lines.count(where: \.done)
        let left = lines.count - done
        if left == 1 {
            return "The last thing on it"
        }
        return done == left ? "Half of it is done" : done > left ? "More than half is done" : "Already started"
    }

    /// A note's next line when it is short enough to show whole, else what it is about, else how long it is.
    private static func more(on row: LevelRow, in pages: LogPages) -> String {
        guard case let .note(_, text)? = pages.items[row.id]?.kind else { return "" }
        let first = text.split(whereSeparator: \.isNewline).lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
        let next = NotesRoomContent.unstopped(first)
        if !next.isEmpty, next.count <= smallLimit, !repeats(next, row.title) {
            return next
        }
        if row.sub.hasPrefix("About "), row.sub.count <= smallLimit {
            return row.sub
        }
        let words = text.split(whereSeparator: \.isWhitespace).count
        return words == 1 ? "One word" : "\(words) words long"
    }

    /// Whether a line starts with the title or is a part of it. One that only mentions it still says something new.
    static func repeats(_ line: String, _ title: String) -> Bool {
        line.lowercased().hasPrefix(title.lowercased()) || title.localizedCaseInsensitiveContains(line)
    }

    static let openBack = "openBack"

    /// A long title up to where a phrase in it ends, on a whole word, as the Log always named it; nil when it is short.
    nonisolated static func shortName(_ title: String) -> String? {
        let short = NotesLandingPage.phrase(title)
        return short == title ? nil : short
    }

    /// What a list says on the wall while his thumb is on it: "8 left, socks and t-shirts".
    static func leftLine(_ lines: [ChecksBody.Line]) -> String {
        let open = lines.filter { !$0.done }
        let named = open.map(\.text).filter { $0 != RecipeStock.privateItem }.prefix(2)
        return (["\(open.count) left"] + (named.isEmpty ? [] : [named.joined(separator: " and ")]))
            .joined(separator: ", ")
    }
}
