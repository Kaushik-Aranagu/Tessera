import Foundation

public extension NoteList {
    /// The notes this one is linked with, whichever of the two holds the link: joined by hand on the Log's wall
    /// (sheet 431) or named with an @. Its own links first. A private or deleted note is never among them.
    func joined(to note: ObjectRecord) -> [ObjectRecord] {
        var seen: Set<UUID> = [note.id]
        return (linked(from: note) + store.backlinks(to: note).filter { isOpenNote($0) })
            .filter { seen.insert($0.id).inserted }
    }

    /// The notes this one itself links to.
    func linked(from note: ObjectRecord) -> [ObjectRecord] {
        store.linkedObjects("about", of: note).filter { $0.id != note.id && isOpenNote($0) }
    }

    private func isOpenNote(_ object: ObjectRecord) -> Bool {
        isNote(object) && !object.isDeleted && !object.isClassObject
            && store.value("isPrivate", of: object) != .bool(true)
            && !ObjectPrivacy.isPrivateWord(object.title, in: store)
    }

    internal func isNote(_ object: ObjectRecord) -> Bool {
        guard let noteClass = classes[.note], let own = object.classDef else { return false }
        return store.isSubclass(own, ofClassID: noteClass.id)
    }
}

/// Links two notes by hand: the ordinary link an @ makes, without a word added to either note.
public struct LinkNotes: EngineAction {
    public static let descriptor = ActionDescriptor(name: "linkNotes", summary: "Link two notes", parameters: [
        .init("note", .object, "The note he carried"),
        .init("to", .object, "The note he put it on"),
    ], isOfferedToModel: false)

    public var note: UUID
    public var to: UUID

    public init(note: UUID, to: UUID) {
        self.note = note
        self.to = to
    }

    public func apply(_ transaction: inout Transaction) throws {
        let first = try transaction.object(note, is: .note)
        let second = try transaction.object(to, is: .note)
        let isOpen = [first, second].allSatisfy {
            !$0.isDeleted && transaction.store.value("isPrivate", of: $0) != .bool(true)
        }
        guard first.id != second.id, isOpen else {
            throw ActionError.invalidArguments(action: Self.descriptor.name, reason: "these two can't be linked")
        }
        let notes = NoteList(store: transaction.store, classes: transaction.classes)
        guard !notes.joined(to: first).contains(where: { $0.id == second.id }) else { return }
        try transaction.setLinks("about", on: first,
                                 to: transaction.store.linkedObjects("about", of: first) + [second])
    }

    public func summary(in _: ObjectStore) -> String {
        "Notes linked"
    }
}
