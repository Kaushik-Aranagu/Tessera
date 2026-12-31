import Foundation
import TesseraCore

/// Sheet 284 on the Log: each door's ranked page (level 1) and a note or list's own page (level 2). Lists live here
/// as checkable notes. A private note is only ever a count: it has no row of its own and no page.
struct LogPages: Equatable {
    struct Door: Equatable {
        var line: String
        var rows: [LevelRow]
    }

    enum Kind: Equatable {
        case list(UUID, lines: [ChecksBody.Line])
        case note(UUID, text: String)
    }

    struct Linked: Equatable {
        var id: String
        var name: String
    }

    struct Item: Equatable {
        var kind: Kind
        var title: String
        var line: String
        var facts: [ItemFact]
        /// The notes it is linked with, by row id.
        var linked: [Linked] = []

        /// A list's own lines as one text, without the private ones.
        var listWords: String {
            guard case let .list(_, lines) = kind else { return "" }
            return lines.map(\.text).filter { $0 != RecipeStock.privateItem }.joined(separator: "\n")
        }
    }

    var doors: [String: Door] = [:]
    var items: [String: Item] = [:]
    /// Lists used again and again that he has not started on: nothing in them is waiting for him.
    var resting: Set<String> = []

    static let privateRow = "private"

    static func moreID(_ door: String) -> String {
        "more:\(door)"
    }

    static func uuid(_ id: String, kind: String) -> UUID? {
        id.hasPrefix("\(kind):") ? UUID(uuidString: String(id.dropFirst(kind.count + 1))) : nil
    }

    /// "9:12 am" today, "Mon" within the week, then "Oct 19".
    static func when(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return HouseTime.clock(date, calendar: calendar)
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = days < 7 ? "EEE" : "MMM d"
        return formatter.string(from: date)
    }

    /// "Oct 19", with its year when it isn't this one; "today" on the day itself.
    static func day(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        guard !calendar.isDate(date, inSameDayAs: now) else { return "today" }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = calendar.isDate(date, equalTo: now, toGranularity: .year) ? "MMM d" : "MMM d, yyyy"
        return formatter.string(from: date)
    }

    static func count(_ number: Int, _ noun: String) -> String {
        "\(number) \(noun)\(number == 1 ? "" : "s")"
    }

    /// A linked note's name, without the @ of a mention.
    @MainActor
    static func linkName(_ note: ObjectRecord) -> String {
        let name = note.title.filter { !"@[]".contains($0) }
        return name.isEmpty ? "Note" : name
    }

    /// The words under a note's title: a first line that only repeats the title is not printed again.
    static func shown(_ text: String, under title: String) -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.count > 1, lines[0].trimmingCharacters(in: .whitespaces) == title else { return text }
        return String(lines.dropFirst().drop { $0.allSatisfy(\.isWhitespace) }.joined(separator: "\n"))
    }

    /// A note's words after its title line, without the @ of a mention.
    static func rest(of body: String) -> String {
        body.split(separator: "\n", omittingEmptySubsequences: true).dropFirst().first
            .map { $0.replacingOccurrences(of: "@", with: "") } ?? ""
    }
}

// MARK: - From the store

extension LogPages {
    private struct Entry {
        var row: LevelRow
        var item: Item
        var changed: Date
        var pinned: Bool
        var mentions = false
        var fromTess = false
        var resting = false
    }

    @MainActor
    static func load(model: AppModel, now: Date) -> Self {
        let store = model.store
        let classes = model.classes
        let landing = NotesLanding(store: store, classes: classes)
        let notes = NoteList(store: store, classes: classes).recent(limit: 200)
        let hidden = notes.count { landing.isPrivate($0) }
        let open = notes.filter { !landing.isPrivate($0) }
        let entries = (open.map { note($0, model: model, now: now) }
            + lists(model: model, now: now))
            .sorted { $0.changed > $1.changed }
        let pinned = entries.filter(\.pinned)

        var pages = Self()
        let mentioning = entries.filter(\.mentions)
        let fromTess = entries.filter(\.fromTess)
        pages.doors["mentions"] = Door(
            line: mentioning.isEmpty ? "Nothing here yet" : "\(count(mentioning.count, "note")) with a link",
            rows: mentioning.map(\.row)
        )
        pages.doors["tess"] = Door(
            line: fromTess.isEmpty ? "Nothing here yet" : "\(fromTess.count) Tess kept for you to sort",
            rows: fromTess.map(\.row)
        )
        pages.doors["all"] = Door(
            line: entries.isEmpty ? "Nothing here yet" : "\(count(entries.count, "note")), newest first",
            rows: entries.map(\.row)
        )
        pages.doors["pinned"] = Door(
            line: pinned.isEmpty ? "Nothing here yet" : "\(pinned.count) pinned, they stay on top",
            rows: pinned.map(\.row)
        )
        let privateCount = max(hidden, 0)
        pages.doors["private"] = Door(
            line: "Kept apart",
            rows: privateCount == 0 ? [] : [LevelRow(id: privateRow,
                                                     title: count(privateCount, "private note"),
                                                     sub: "Tap to see them", isPrivate: true)]
        )
        for entry in entries {
            pages.items[entry.row.id] = entry.item
            if entry.resting {
                pages.resting.insert(entry.row.id)
            }
        }
        return pages
    }

    static let foundDoor = "found"

    /// What a search shows: a door of its own, and the pages behind its rows. It reads every note, not only the ones
    /// the other doors hold, since the old ones are what he has to look for. A private one is never in it.
    @MainActor
    static func found(_ query: String, model: AppModel, now: Date) -> Self {
        let landing = NotesLanding(store: model.store, classes: model.classes)
        let notes = NoteList(store: model.store, classes: model.classes).recent(limit: .max)
            .filter { !landing.isPrivate($0) }
        let checkable = lists(model: model, now: now).filter { $0.row.title != RecipeStock.privateItem }
        let byList = Dictionary(checkable.compactMap { entry in
            uuid(entry.row.id, kind: "list").map { ($0, entry) }
        }, uniquingKeysWith: { first, _ in first })
        let byNote = Dictionary(notes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let texts = notes.map { note in
            NoteSearch.Text(id: note.id, title: note.title.replacingOccurrences(of: "@", with: ""),
                            body: (model.store.value("body", of: note)?.stringValue ?? note.title)
                                .replacingOccurrences(of: "@", with: ""),
                            changed: note.updatedAt)
        } + byList.map { id, entry in
            NoteSearch.Text(id: id, title: entry.row.title, body: entry.item.listWords, changed: entry.changed)
        }
        var pages = Self()
        let matches = NoteSearch.find(query, in: texts)
        let rows = matches.prefix(RankedLayout.maxRows).compactMap { match -> LevelRow? in
            guard var entry = byList[match.id] ?? byNote[match.id].map({ note($0, model: model, now: now) })
            else { return nil }
            // A line that starts with the title would say the name twice.
            if let line = match.line, !LogWindow.repeats(line, entry.row.title) {
                entry.row.sub = line
            }
            pages.items[entry.row.id] = entry.item
            return entry.row
        }
        // As many as the page holds; past that, a longer ask finds it sooner than a longer page.
        let line = rows.isEmpty ? "Nothing says \(query)"
            : matches.count > rows.count ? "The \(rows.count) closest to \(query)" : "\(rows.count) for \(query)"
        pages.doors[foundDoor] = Door(line: line, rows: rows.map { $0.shortened(by: LogWindow.shortName) })
        return pages
    }

    @MainActor
    private static func note(_ note: ObjectRecord, model: AppModel, now: Date) -> Entry {
        let store = model.store
        let id = "note:\(note.id.uuidString)"
        let body = store.value("body", of: note)?.stringValue ?? note.title
        let title = note.title.replacingOccurrences(of: "@", with: "")
        let when = when(note.updatedAt, now: now)
        let text = body.replacingOccurrences(of: "@", with: "")
        let words = text.split(whereSeparator: \.isWhitespace).count
        // What the note is about when it links to something its title doesn't name, never its first line cut off.
        let about = store.linkedObjects("about", of: note)
            .first {
                !$0.isDeleted && !ObjectPrivacy.isPrivateWord($0.title, in: store)
                    && !title.localizedCaseInsensitiveContains($0.title)
            }?.title
        let sub = store.isKeptToSort(note) ? "To sort" : about.map { "About \($0)" }
            ?? "A note, \(count(words, "word"))"
        let lines = text.split(separator: "\n").count
        let linked = NoteList(store: store, classes: model.classes).joined(to: note)
        return Entry(
            row: LevelRow(id: id, title: title, value: when, sub: sub),
            item: Item(kind: .note(note.id, text: shown(text, under: title)), title: title, line: "A note, \(when)",
                       facts: [ItemFact(number: "\(words)", label: words == 1 ? "Word" : "Words"),
                               ItemFact(number: "\(lines)", label: lines == 1 ? "Line" : "Lines")],
                       linked: linked.map { Linked(id: "note:\($0.id.uuidString)", name: linkName($0)) }),
            changed: note.updatedAt, pinned: store.value("pinned", of: note) == .bool(true),
            mentions: body.contains("@") || !linked.isEmpty, fromTess: store.isKeptToSort(note)
        )
    }

    /// Every list but Groceries, which is the Galley's.
    @MainActor
    private static func lists(model: AppModel, now: Date) -> [Entry] {
        let store = model.store
        let contents = ListContents(store: store, classes: model.classes)
        return contents.lists().filter { !$0.isDeleted && $0.id != Groceries.listID }.map { list in
            let isPrivate = ObjectPrivacy.isPrivateWord(list.title, in: store)
            let title = isPrivate ? RecipeStock.privateItem : list.title
            let items = contents.items(of: list).filter { !$0.object.isDeleted }
            let lines = items.map { item in
                ChecksBody.Line(id: item.id,
                                text: ObjectPrivacy.isPrivateWord(item.text, in: store)
                                    ? RecipeStock.privateItem : item.text,
                                done: item.isDone)
            }
            let left = lines.count { !$0.done }
            let done = lines.count - left
            let changed = max(list.updatedAt, items.compactMap(\.checkedAt).max() ?? .distantPast)
            let line = "A list, \(left) left"
            let id = "list:\(list.id.uuidString)"
            return Entry(
                row: LevelRow(id: id, title: title, value: when(changed, now: now), sub: line),
                item: Item(kind: .list(list.id, lines: lines), title: title, line: line,
                           facts: [ItemFact(number: "\(left)", label: "Left"),
                                   ItemFact(number: "\(done)", label: "Done")]),
                changed: changed, pinned: store.value("pinned", of: list) == .bool(true),
                resting: done == 0 && contents.isReusable(list)
            )
        }
    }
}
