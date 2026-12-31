import Foundation

/// Notes that come back on the day the thing they are about is on: the note about bench press on a bench day, the one
/// about the landlord on the day he has to call them. Nothing is set by hand and nothing rings: the thing coming up is
/// the reminder. A note counts as about a thing when it links to it with @ or says its name.
@MainActor
public struct NotesBack {
    public struct Back: Equatable, Sendable, Identifiable {
        /// The note.
        public let id: UUID
        /// The thing that is on today: an exercise, a recipe, whatever a task is about.
        public let thing: UUID
        public let thingName: String
        /// What the note says about it, without the thing's own name in front.
        public let words: String
        /// The next line of the note, when it has one.
        public let more: String
        public let written: Date

        public init(id: UUID, thing: UUID, thingName: String, words: String, more: String, written: Date) {
            self.id = id
            self.thing = thing
            self.thingName = thingName
            self.words = words
            self.more = more
            self.written = written
        }
    }

    public static let limit = 4

    public let store: ObjectStore
    public let classes: [SystemCatalog.Key: ClassDef]

    public init(store: ObjectStore, classes: [SystemCatalog.Key: ClassDef]) {
        self.store = store
        self.classes = classes
    }

    /// One note for each thing on today, the newest one, in the order the things come up. `training` is today's workout
    /// or the routine planned for today. A note written today is left out (he still knows it),
    /// and so is one he ticked off.
    public func today(training: ObjectRecord?, now: Date = .now, calendar: Calendar = .current) -> [Back] {
        let landing = NotesLanding(store: store, classes: classes)
        let start = TesseraDay(calendar: calendar).start(of: now)
        let notes = landing.notes()
            .filter { $0.createdAt < start && !landing.isPrivate($0) && !NoteToDo.isDone($0, in: store) }
            .sorted { $0.createdAt != $1.createdAt ? $0.createdAt > $1.createdAt : $0.id.uuidString < $1.id.uuidString }
        guard !notes.isEmpty else { return [] }
        let bodies = notes.map { (note: $0, body: landing.body($0), links: Set(landing.linked($0).map(\.id))) }
        var used = Set<UUID>()
        var found: [Back] = []
        for thing in things(training: training, now: now, calendar: calendar) {
            guard let match = bodies.first(where: { entry in
                !used.contains(entry.note.id)
                    && (entry.links.contains(thing.id) || Self.names(entry.body, thing.name))
            }) else { continue }
            used.insert(match.note.id)
            let said = Self.said(match.body, about: thing.name)
            found.append(Back(id: match.note.id, thing: thing.id, thingName: thing.name, words: said.words,
                              more: said.more, written: match.note.createdAt))
            if found.count == Self.limit {
                break
            }
        }
        return found
    }

    // MARK: What is on today

    struct Thing: Equatable {
        let id: UUID
        let name: String
    }

    /// The lifts of today's training, then what today's open tasks are about. Never a private one.
    func things(training: ObjectRecord?, now: Date, calendar: Calendar) -> [Thing] {
        var things: [Thing] = []
        var seen = Set<UUID>()
        func add(_ object: ObjectRecord?) {
            guard let object, !object.isDeleted, !object.title.isEmpty,
                  ObjectPrivacy.shownLabel(of: object, in: store, classes: classes) == nil,
                  !ObjectPrivacy.isPrivateWord(object.title, in: store),
                  seen.insert(object.id).inserted else { return }
            things.append(Thing(id: object.id, name: object.title))
        }
        if let training, ObjectPrivacy.shownLabel(of: training, in: store, classes: classes) == nil {
            add(training)
            for item in training.orderedChildren where !item.isDeleted {
                guard let exercise = store.linkedClass("exercise", of: item),
                      !ObjectPrivacy.isPrivateWord(exercise.name, in: store) else { continue }
                if let object = store.classObject(of: exercise) {
                    add(object)
                } else if seen.insert(exercise.id).inserted {
                    // No note links it yet; one may still say its name.
                    things.append(Thing(id: exercise.id, name: exercise.name))
                }
            }
        }
        for task in TaskList(store: store, classes: classes).today(now, calendar: calendar) where !task.isDone {
            guard let object = store.object(id: task.id),
                  ObjectPrivacy.shownLabel(of: object, in: store, classes: classes) == nil else { continue }
            store.linkedObjects("about", of: object).forEach(add)
        }
        return things
    }

    // MARK: Words

    /// Whether a note says a thing's name without linking it. A short single word ("Row", "Dip") is too often just a
    /// word, so it needs the @.
    static func names(_ body: String, _ name: String) -> Bool {
        guard name.contains(" ") || name.count >= 6 else { return false }
        return NotesLanding.contains(body.lowercased(), word: name.lowercased())
    }

    /// The line that names the thing, without the name in front ("@Bench Press felt heavy" is "Felt heavy"), and the
    /// line after it. A line that is only the name gives its place to the next one. No line names it: the first line.
    static func said(_ body: String, about name: String) -> (words: String, more: String) {
        var lines = body.split(whereSeparator: \.isNewline).map(plain).filter { !$0.isEmpty }
        if let index = lines.firstIndex(where: { NotesLanding.contains($0.lowercased(), word: name.lowercased()) }) {
            lines.removeFirst(index)
        }
        guard let first = lines.first else { return (name, "") }
        if first.lowercased().hasPrefix(name.lowercased()) {
            let after = first.dropFirst(name.count)
            // "Squats" does not start with the thing "Squat".
            if after.first?.isLetter != true, after.first?.isNumber != true {
                let rest = after.drop { !$0.isLetter && !$0.isNumber }
                lines[0] = rest.prefix(1).uppercased() + rest.dropFirst()
            }
        }
        lines.removeAll(where: \.isEmpty)
        return (lines.first ?? name, lines.dropFirst().first ?? "")
    }

    /// A line without the marks of a link: "@[Push Day A] was long" is "Push Day A was long".
    private static func plain(_ line: some StringProtocol) -> String {
        String(line).replacing(/@\[([^\]]+)\]/) { String($0.1) }
            .replacing(/(^|\s)@(?=\S)/) { String($0.1) }
            .trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - For Home

public extension NotesBack {
    struct HomeLine: Equatable, Sendable {
        /// "Your note on Bench Press": the thing's name only, never the note's own words.
        public let text: String
        public let note: UUID
    }

    /// The note that matters today, as Home may say it, or nil. Home's rules are stricter than the Log's: a note or a
    /// thing with a private, money or body word anywhere in it, or that links to one, returns nothing at all.
    func homeLine(training: ObjectRecord?, now: Date = .now, calendar: Calendar = .current) -> HomeLine? {
        today(training: training, now: now, calendar: calendar).lazy.compactMap { back -> HomeLine? in
            guard let note = store.object(id: back.id),
                  isPlain(store.value("body", of: note)?.stringValue ?? note.title, of: note),
                  isPlain(back.thingName, of: store.object(id: back.thing)),
                  store.linkedObjects("about", of: note).allSatisfy({ isPlain($0.title, of: $0) })
            else { return nil }
            return HomeLine(text: "Your note on \(back.thingName)", note: back.id)
        }.first
    }

    private func isPlain(_ text: String, of object: ObjectRecord?) -> Bool {
        !TrackedKind.saysMoneyOrBody(text) && !(object.map(PrivateKinds.holds) ?? false)
            && !AppSummaryLines.shown(text, in: store, classes: classes, of: object).isPrivate
    }
}
