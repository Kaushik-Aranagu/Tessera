import Foundation

/// A note that is really something to do ("Call the landlord"). It is written like any other note, never asked about
/// and never moved to another room: it can be ticked off, and that is all.
@MainActor
public enum NoteToDo {
    /// Verbs a short note opens with when it is an errand, beyond the ones the engine's wall already knows
    /// (`EngineWall.isSomethingToDo`).
    private nonisolated static let verbs: Set = [
        "answer", "apply", "bring", "cancel", "change", "charge", "check", "clean", "collect", "confirm", "download",
        "drop", "email", "empty", "fill", "find", "finish", "fix", "install", "mail", "make", "measure", "message",
        "move", "pack", "phone", "pick", "plan", "post", "print", "renew", "repair", "replace", "reply", "reschedule",
        "return", "send", "set", "sign", "submit", "take", "talk", "tell", "tidy", "update", "wash", "water", "write",
    ]

    /// Words that, coming second, make the first one a thing and not something to do: "Book about sleep", "Order was
    /// wrong", "Check for the rent came".
    private nonisolated static let notAfter: Set = [
        "about", "and", "are", "by", "came", "for", "from", "has", "is", "of", "or", "was", "were", "with",
    ]

    /// Whether a note's first line reads as something to do. Short lines only: a long one is a thought that happens to
    /// start with a verb.
    public nonisolated static func reads(_ body: String) -> Bool {
        let line = body.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let words = line.lowercased().split(separator: " ").map { $0.trimmingCharacters(in: .punctuationCharacters) }
        guard (2 ... 12).contains(words.count), !line.contains("?"), !notAfter.contains(words[1]) else { return false }
        return verbs.contains(words[0]) || EngineWall.isSomethingToDo(line)
    }

    public static func isDone(_ note: ObjectRecord, in store: ObjectStore) -> Bool {
        store.value(FinishNote.doneField, of: note) == .bool(true)
    }

    /// Something to do that is still waiting. A note that reads private anywhere never is: a tick needs its words.
    public static func isWaiting(_ note: ObjectRecord, in store: ObjectStore,
                                 classes: [SystemCatalog.Key: ClassDef]) -> Bool
    {
        !note.isDeleted && !isDone(note, in: store) && store.value("isPrivate", of: note) != .bool(true)
            && reads(store.value("body", of: note)?.stringValue ?? note.title)
            && ObjectPrivacy.shownLabel(of: note, in: store, classes: classes) == nil
    }
}

/// Ticks a note off, or puts it back. Its words stay as he wrote them.
public struct FinishNote: EngineAction {
    public static let descriptor = ActionDescriptor(name: "finishNote", summary: "Tick a note off, or put it back",
                                                    parameters: [
                                                        .init("note", .object, "The note"),
                                                        .init("done", .boolean, "False to put it back",
                                                              required: false),
                                                        .init("time", .date, "Defaults to now", required: false),
                                                    ], isOfferedToModel: false)

    public static let doneField = "isDone"

    public var note: UUID
    public var done: Bool?
    /// When it was done; the app passes its clock (so `-demoTime` and fixtures hold).
    public var time: Date?

    public init(note: UUID, done: Bool? = true, time: Date? = nil) {
        self.note = note
        self.done = done
        self.time = time
    }

    public func apply(_ transaction: inout Transaction) throws {
        let note = try transaction.object(note, is: .note)
        let isDone = done ?? true
        // Done already: the time he did it stands.
        guard !isDone || !NoteToDo.isDone(note, in: transaction.store) else { return }
        try transaction.set(Self.doneField, to: .bool(isDone), on: note)
        try transaction.set("doneAt", to: isDone ? .date(time ?? transaction.now) : nil, on: note)
    }

    /// Never the note's words: a receipt can be read outside the Log.
    public func summary(in _: ObjectStore) -> String {
        done ?? true ? "Note done" : "Note put back"
    }
}
