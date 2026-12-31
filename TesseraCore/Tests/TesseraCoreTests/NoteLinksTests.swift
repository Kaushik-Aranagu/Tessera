import Foundation
@testable import TesseraCore
import Testing

/// Two notes joined by hand (sheet 431): the ordinary link, seen from both, that no edit of their words drops.
@MainActor
struct NoteLinksTests {
    private let store: ObjectStore
    private let engine: ActionEngine
    private let notes: NoteList

    init() throws {
        store = ObjectStore.open(inMemory: true)
        let classes = try store.prepareCatalog()
        engine = ActionEngine(store: store, classes: classes)
        notes = NoteList(store: store, classes: classes)
    }

    private func write(_ body: String) throws -> ObjectRecord {
        try engine.perform(CreateNote(body: body), by: .user).output
    }

    @Test func bothOpenTheOtherAndUndoSplitsThem() throws {
        let lamp = try write("Lamp repair"), weekend = try write("Weekend")
        let changed = lamp.updatedAt
        let link = try engine.perform(LinkNotes(note: lamp.id, to: weekend.id), by: .user)
        #expect(notes.joined(to: lamp).map(\.id) == [weekend.id] && notes.joined(to: weekend).map(\.id) == [lamp.id])
        #expect(notes.linked(from: lamp).map(\.id) == [weekend.id] && notes.linked(from: weekend).isEmpty)
        #expect(lamp.updatedAt == changed, "a link moves no word on the wall")
        #expect(store.value("body", of: lamp) == .text("Lamp repair"), "his words stay his")
        // The other way round is the same link.
        try engine.perform(LinkNotes(note: weekend.id, to: lamp.id), by: .user)
        #expect(notes.linked(from: weekend).isEmpty)
        engine.undo(link.record)
        #expect(notes.joined(to: lamp).isEmpty && notes.joined(to: weekend).isEmpty)
    }

    @Test func newWordsKeepAHandMadeLinkAndDropANamedOne() throws {
        let weekend = try write("Weekend"), garage = try write("Garage")
        let lamp = try write("Lamp repair, see @[Garage]")
        try engine.perform(LinkNotes(note: lamp.id, to: weekend.id), by: .user)
        #expect(notes.joined(to: lamp).map(\.id) == [garage.id, weekend.id])
        try engine.perform(EditNote(note: lamp.id, body: "Lamp repair, new bulb"), by: .user)
        #expect(notes.joined(to: lamp).map(\.id) == [weekend.id])
    }

    @Test func aPrivateNoteIsNeverLinkedNorShownAsOne() throws {
        let lamp = try write("Lamp repair"), plain = try write("Router in the hall")
        let hidden = try engine.perform(CreateNote(body: "Something", isPrivate: true), by: .user).output
        #expect(throws: ActionError.self) { try engine.perform(LinkNotes(note: lamp.id, to: hidden.id), by: .user) }
        #expect(throws: ActionError.self) { try engine.perform(LinkNotes(note: lamp.id, to: lamp.id), by: .user) }
        try engine.perform(LinkNotes(note: lamp.id, to: plain.id), by: .user)
        try engine.perform(EditNote(note: plain.id, body: "Router in the hall, door code 4417"), by: .user)
        #expect(notes.joined(to: lamp).isEmpty)
        try engine.perform(DeleteObject(object: plain.id), by: .user)
        #expect(notes.joined(to: lamp).isEmpty)
    }
}
