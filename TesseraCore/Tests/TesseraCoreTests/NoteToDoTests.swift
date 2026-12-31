import Foundation
@testable import TesseraCore
import Testing

/// A note that is something to do can be ticked off; every other note is left alone.
@MainActor
struct NoteToDoTests {
    let store = ObjectStore.open(inMemory: true)
    let engine: ActionEngine
    private let now = Date(timeIntervalSince1970: 1_798_675_200)

    init() throws {
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
    }

    private func note(_ body: String, isPrivate: Bool? = nil) throws -> ObjectRecord {
        try engine.perform(CreateNote(body: body, isPrivate: isPrivate), by: .user).output
    }

    @Test(arguments: ["Call the landlord", "fix the bike light", "Return the drill\nIt is in the hall", "Email Sam."])
    func anErrandReadsAsToDo(_ body: String) {
        #expect(NoteToDo.reads(body))
    }

    @Test(arguments: ["Sleep is training too", "Book about sleep", "Order was wrong", "Clean", "", "Call or text?",
                      "The bar felt heavy", "@Bench Press felt heavy",
                      "Make it a habit to look at how the week went before deciding what the next one is for"])
    func aThoughtDoesNot(_ body: String) {
        #expect(!NoteToDo.reads(body))
    }

    @Test func tickingItOffKeepsItsWordsAndUndoBringsItBack() throws {
        let note = try note("Call the landlord\nAsk about the leak")
        #expect(NoteToDo.isWaiting(note, in: store))
        let done = try engine.perform(FinishNote(note: note.id, time: now), by: .user)
        #expect(NoteToDo.isDone(note, in: store) && !NoteToDo.isWaiting(note, in: store))
        #expect(store.value("doneAt", of: note) == .date(now))
        #expect(store.value("body", of: note)?.stringValue == "Call the landlord\nAsk about the leak")
        #expect(engine.undo(done.record) == .applied)
        #expect(NoteToDo.isWaiting(note, in: store) && store.value("doneAt", of: note) == nil)
    }

    @Test func itCanBePutBack() throws {
        let note = try note("Call the landlord")
        try engine.perform(FinishNote(note: note.id, time: now), by: .user)
        try engine.perform(FinishNote(note: note.id, done: false, time: now), by: .user)
        #expect(NoteToDo.isWaiting(note, in: store) && store.value("doneAt", of: note) == nil)
    }

    @Test func aPrivateNoteIsNeverToDoAndTheReceiptSaysNoWords() throws {
        #expect(try !NoteToDo.isWaiting(note("Call the bank", isPrivate: true), in: store))
        #expect(FinishNote(note: UUID()).summary(in: store) == "Note done")
        #expect(!FinishNote.descriptor.isOfferedToModel)
    }
}
