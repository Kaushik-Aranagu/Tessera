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
    /// The notes whose thing is on today: the thing is large and the note's own words fill the two lines under it.
    static func forToday(_ back: [NotesBack.Back], now: Date) -> LogWindow? {
        guard !back.isEmpty else { return nil }
        let items = back.prefix(limit).map { note in
            let said = twoLines(note.words, then: note.more)
            return WidgetItem(id: "note:\(note.id.uuidString)",
                              header: "For today, from \(NotesCopy.when(note.written, now: now))",
                              big: note.thingName, middle: said.middle, small: said.small,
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
                            step: ShellStep(id: openBack, verb: "Open", object: "the list"))
        }
        let note = rows.first { row in
            guard case .note? = pages.items[row.id]?.kind else { return false }
            return true
        }
        return note.map { RoomBack(id: $0.id, header: "Where you left it", big: $0.title, middle: "Your last note",
                                   step: ShellStep(id: openBack, verb: "Open", object: "the note")) }
    }

    static let openBack = "openBack"

    /// A note's line kept whole over the widget's two lines; when it fits in one, its next line follows.
    static func twoLines(_ words: String, then more: String, max: Int = 26) -> (middle: String, small: String) {
        let words = NotesRoomContent.unstopped(words), more = NotesRoomContent.unstopped(more)
        guard words.count > max else { return (words, more) }
        var first: [Substring] = []
        var rest = words.split(separator: " ")
        while let next = rest.first, (first + [next]).joined(separator: " ").count <= max || first.isEmpty {
            first.append(next)
            rest.removeFirst()
        }
        return (first.joined(separator: " "), rest.joined(separator: " "))
    }

    /// A long title up to where a phrase in it ends, on a whole word, as the Log always named it; nil when it is short.
    static func shortName(_ title: String) -> String? {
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
