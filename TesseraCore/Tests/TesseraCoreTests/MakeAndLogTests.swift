import Foundation
@testable import TesseraCore
import Testing

/// Makes a class with typed fields and logs its first thing, in one action.
private struct MakeAndLog: EngineAction {
    static let descriptor = ActionDescriptor(name: "testMakeAndLog", summary: "Test", parameters: [],
                                             isOfferedToModel: false)
    struct Stop: Error {}
    struct Made {
        let kind: ClassDef
        let first: ObjectRecord
    }

    var parent: UUID?
    var fails = false

    func apply(_ transaction: inout Transaction) throws -> Made {
        let parent = try parent.flatMap { transaction.store.classDef(id: $0) } ?? transaction.classDef(.thing)
        let kind = transaction.createClass(name: "Guitar practice", parent: parent)
        try transaction.createField("Minutes", kind: .number, on: kind, unit: "min")
        try transaction.createField("Mood", kind: .choice, on: kind, options: ["Good", "Flat"])
        try transaction.createField("Played on", kind: .date, on: kind, isRequired: true)
        try transaction.createField("Minutes", kind: .number, on: kind, defaultValue: .number(5))
        let first = transaction.create(kind, title: "Scales")
        try transaction.set("minutes", to: .number(20), on: first)
        try transaction.set("mood", to: .choice("Good"), on: first)
        if fails {
            throw Stop()
        }
        return Made(kind: kind, first: first)
    }

    func summary(in _: ObjectStore) -> String {
        "Made"
    }
}

private struct AddField: EngineAction {
    static let descriptor = ActionDescriptor(name: "testAddField", summary: "Test", parameters: [],
                                             isOfferedToModel: false)
    var kind: UUID
    var name: String

    func apply(_ transaction: inout Transaction) throws -> FieldDef {
        guard let classDef = transaction.store.classDef(id: kind) else { throw ActionError.objectNotFound(kind) }
        return try transaction.createField(name, kind: .number, on: classDef)
    }

    func summary(in _: ObjectStore) -> String {
        "Added"
    }
}

/// A class he makes by talking comes and goes whole: its fields and what was logged with it.
@MainActor
struct MakeAndLogTests {
    let store = ObjectStore.open(inMemory: true)
    let engine: ActionEngine

    init() throws {
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
    }

    private func fields(_ id: UUID) -> [FieldShape] {
        (store.classDef(id: id)?.ownFields ?? []).sorted { $0.sortIndex < $1.sortIndex }.map(FieldShape.init)
    }

    @Test func undoLeavesNothingAndRedoBringsAllOfItBack() throws {
        let classes = store.allClasses().count, fieldCount = store.context.all(FieldDef.self).count
        let made = try engine.perform(MakeAndLog(), by: .user)
        let id = made.output.kind.id, first = made.output.first
        let before = fields(id)
        #expect(before.map(\.key) == ["minutes", "mood", "playedOn", "minutes2"])
        #expect(before.map(\.kind) == [.number, .choice, .date, .number] && before[1].options == ["Good", "Flat"])
        for _ in 0 ..< 2 {
            #expect(engine.undo(made.record) == .applied)
            #expect(store.classDef(id: id) == nil && first.isDeleted)
            #expect(store.allClasses().count == classes)
            #expect(store.context.all(FieldDef.self).count == fieldCount)

            #expect(engine.redo(made.record) == .applied)
            let back = try #require(store.classDef(id: id))
            #expect(fields(id) == before)
            #expect(store.objects(of: back).map(\.id) == [first.id] && first.title == "Scales")
            #expect(store.value("minutes", of: first) == .number(20) && store
                .value("mood", of: first) == .choice("Good"))
            #expect(store.value("minutes2", of: first) == .number(5))
        }
    }

    @Test func undoAndRedoSurviveClosingTheApp() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "make-\(UUID().uuidString).sqlite")
        defer {
            for tail in ["", "-wal", "-shm"] {
                try? FileManager.default.removeItem(at: URL(fileURLWithPath: url.path + tail))
            }
        }
        func open() throws -> ActionEngine {
            let store = try ObjectStore(context: TesseraContext(url: url))
            return try ActionEngine(store: store, classes: store.prepareCatalog())
        }
        let one = try open()
        let made = try one.perform(MakeAndLog(), by: .user)
        let id = made.output.kind.id, first = made.output.first.id, record = made.record.id
        one.undo(made.record)
        try one.store.context.save()

        let two = try open()
        #expect(two.store.classDef(id: id) == nil && two.store.object(id: first)?.isDeleted == true)
        #expect(try two.redo(#require(two.store.context.operations[record])) == .applied)
        try two.store.context.save()

        let three = try open()
        let back = try #require(three.store.object(id: first))
        #expect(!back.isDeleted && back.classDef?.id == id)
        #expect(three.store.value("minutes", of: back) == .number(20))
        #expect(three.store.classDef(id: id)?.ownFields?.count == 4)
    }

    @Test func aFailedActionLeavesNoClass() throws {
        let classes = store.allClasses().count, fieldCount = store.context.all(FieldDef.self).count
        #expect(throws: MakeAndLog.Stop.self) { try engine.perform(MakeAndLog(fails: true), by: .user) }
        #expect(store.allClasses().count == classes && store.classDef(named: "Guitar practice") == nil)
        #expect(store.context.all(FieldDef.self).count == fieldCount)
    }

    @Test func aLaterThingKeepsTheClassAndEveryField() throws {
        let made = try engine.perform(MakeAndLog(), by: .user)
        let kind = made.output.kind, before = fields(kind.id)
        let later = try engine.perform(LogThing(kind: kind.id, title: "Chords"), by: .user)
        // Settings' undo is all or nothing, so everything is as it was.
        guard case .blocked = UndoLog.undo(made.record.id, engine: engine) else {
            Issue.record("undo should be blocked")
            return
        }
        #expect(fields(kind.id) == before && !made.output.first.isDeleted)
        #expect(store.value("minutes", of: made.output.first) == .number(20))
        guard case .partial = engine.undo(made.record) else {
            Issue.record("undo should be partial")
            return
        }
        #expect(fields(kind.id) == before && store.objects(of: kind).map(\.title) == ["Chords"])
        #expect(engine.redo(made.record) != .nothingToDo)
        #expect(store.objects(of: kind).count == 2 && later.record.state == .committed)
    }

    @Test func aLaterThingThatWasDeletedComesBackOnlyAfterItsClass() throws {
        let made = try engine.perform(MakeAndLog(), by: .user)
        let id = made.output.kind.id
        try engine.perform(LogThing(kind: id, title: "Chords"), by: .user)
        let chords = try #require(store.objects(of: made.output.kind).first { $0.title == "Chords" })
        let deleted = try engine.perform(DeleteObject(object: chords.id), by: .user)
        #expect(engine.undo(made.record) == .applied)
        #expect(store.classDef(id: id) == nil)
        guard case .blocked = UndoLog.undo(deleted.record.id, engine: engine) else {
            Issue.record("its class is gone")
            return
        }
        #expect(chords.isDeleted)
        #expect(engine.redo(made.record) == .applied)
        #expect(engine.undo(deleted.record) == .applied)
        #expect(!chords.isDeleted && chords.classDef?.id == id)
    }

    @Test func aDeletedThingStaysBehindItsParentsWall() throws {
        let made = try engine.perform(MakeAndLog(parent: engine.classes[.spend]?.id), by: .user)
        engine.undo(made.record)
        #expect(made.output.first.classDef?.id == engine.classes[.spend]?.id)
        #expect(ObjectPrivacy.shownLabel(of: made.output.first, in: store, classes: engine.classes) != nil)
    }

    @Test func aRenameKeepsTheKeyAndWhatIsInIt() throws {
        let made = try engine.perform(MakeAndLog(), by: .user)
        let kind = made.output.kind, first = made.output.first
        let field = try #require(kind.ownFields?.first { $0.key == "minutes" })
        let renamed = try engine.perform(RenameField(kind: kind.id, key: "minutes", name: " Time played "), by: .user)
        #expect(renamed.record.ops == [.renameField(classID: kind.id, field: field.id, old: "Minutes",
                                                    new: "Time played")])
        #expect(field.name == "Time played" && field.key == "minutes")
        #expect(store.value("minutes", of: first) == .number(20))
        #expect(ClassResolver.effectiveFields(of: kind).contains { $0.key == "minutes" && $0.name == "Time played" })
        #expect(engine.undo(renamed.record) == .applied && field.name == "Minutes")
        #expect(engine.redo(renamed.record) == .applied && field.name == "Time played")
        // Renamed again since: the older rename no longer fits, and nothing moves.
        try engine.perform(RenameField(kind: kind.id, key: "minutes", name: "Practice time"), by: .user)
        #expect(engine.undo(renamed.record) != .applied && field.name == "Practice time")
        #expect(store.value("minutes", of: first) == .number(20))
        // The same name again is no change and no op.
        #expect(try engine.perform(RenameField(kind: kind.id, key: "minutes", name: "Practice time"), by: .user)
            .record.ops.isEmpty)
    }

    @Test func aRenameOutlivesUndoAndRedoOfItsClass() throws {
        let made = try engine.perform(MakeAndLog(), by: .user)
        let id = made.output.kind.id
        try engine.perform(RenameField(kind: id, key: "minutes", name: "Time played"), by: .user)
        #expect(engine.undo(made.record) == .applied && store.classDef(id: id) == nil)
        #expect(engine.redo(made.record) == .applied)
        #expect(fields(id).map(\.name) == ["Time played", "Mood", "Played on", "Minutes"])
    }

    @Test func aRenameIsRefusedWhereItWouldConfuse() throws {
        let kind = try engine.perform(MakeAndLog(), by: .user).output.kind
        #expect(throws: ActionError.fieldNameTaken("mood")) {
            try engine.perform(RenameField(kind: kind.id, key: "minutes", name: "mood"), by: .user)
        }
        #expect(throws: ObjectStore.StoreError.self) {
            try engine.perform(RenameField(kind: kind.id, key: "minutes", name: "  "), by: .user)
        }
        let task = try #require(engine.classes[.task])
        #expect(throws: ActionError.builtInClass(task.name)) {
            try engine.perform(RenameField(kind: task.id, key: "due", name: "When"), by: .user)
        }
        #expect(fields(kind.id).map(\.name).first == "Minutes")
        // Only the letters' case changing is a rename like any other.
        try engine.perform(RenameField(kind: kind.id, key: "mood", name: "MOOD"), by: .user)
        #expect(fields(kind.id)[1].name == "MOOD")
    }

    @Test func aChoiceAddedLaterIsOneStepAndUndoTakesOnlyThatWord() throws {
        let made = try engine.perform(MakeAndLog(), by: .user)
        let id = made.output.kind.id
        let mood = try #require(made.output.kind.ownFields?.first { $0.key == "mood" })
        let start = mood.enumOptions
        let calm = try engine.perform(AddChoice(kind: id, key: "mood", choice: " Calm "), by: .user)
        #expect(calm.record.ops == [.addChoice(classID: id, field: mood.id, choice: "Calm")])
        #expect(JSONDecoderRoundTrip.ops(calm.record.ops) == calm.record.ops)
        try engine.perform(AddChoice(kind: id, key: "mood", choice: "Wild"), by: .user)
        #expect(mood.enumOptions == start + ["Calm", "Wild"])
        // Another case is the word it has, and no op.
        let same = try engine.perform(AddChoice(kind: id, key: "mood", choice: "calm"), by: .user)
        #expect(same.output == "Calm" && same.record.ops.isEmpty)
        #expect(engine.undo(calm.record) == .applied && mood.enumOptions == start + ["Wild"])
        #expect(engine.redo(calm.record) == .applied && Set(mood.enumOptions) == Set(start + ["Calm", "Wild"]))
        // Something he has says it: undoing the step leaves the word.
        try store.set("mood", to: .choice("Calm"), on: made.output.first)
        #expect(engine.undo(calm.record) == .applied && mood.enumOptions.contains("Calm"))
        let task = try #require(engine.classes[.task])
        #expect(throws: ActionError.builtInClass(task.name)) {
            try engine.perform(AddChoice(kind: task.id, key: "due", choice: "Soon"), by: .user)
        }
        #expect(throws: ObjectStore.StoreError.self) {
            try engine.perform(AddChoice(kind: id, key: "minutes", choice: "Soon"), by: .user)
        }
    }

    @Test func anAddedChoiceOutlivesUndoAndRedoOfItsClass() throws {
        let made = try engine.perform(MakeAndLog(), by: .user)
        let id = made.output.kind.id
        try engine.perform(AddChoice(kind: id, key: "mood", choice: "Calm"), by: .user)
        let gone = try engine.perform(AddChoice(kind: id, key: "mood", choice: "Wild"), by: .user)
        engine.undo(gone.record)
        #expect(engine.undo(made.record) == .applied && store.classDef(id: id) == nil)
        #expect(engine.redo(made.record) == .applied)
        let options = try #require(store.classDef(id: id)?.ownFields?.first { $0.key == "mood" }).enumOptions
        #expect(options.contains("Calm") && !options.contains("Wild"))
    }

    /// A build reads a history with a step it doesn't know: the store opens with everything he has, every other change
    /// can still be undone, and Undo of the change that holds the step says no and leaves its mark as it was.
    @Test func anOlderBuildLosesOnlyTheUndoOfThatOneChange() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        let ids: (kind: UUID, added: UUID, later: UUID, thing: UUID)
        do {
            let store = try ObjectStore(context: TesseraContext(url: url))
            let engine = try ActionEngine(store: store, classes: store.prepareCatalog())
            let made = try engine.perform(MakeAndLog(), by: .user)
            let added = try engine.perform(AddChoice(kind: made.output.kind.id, key: "mood", choice: "Calm"), by: .user)
            let later = try engine.perform(LogThing(kind: made.output.kind.id, title: "Scales"), by: .user)
            let json = try String(decoding: #require(added.record.opsData), as: UTF8.self)
            #expect(json.contains("addChoice"))
            added.record.opsData = Data(json.replacingOccurrences(of: "addChoice", with: "aStepItDoesNotKnow").utf8)
            ids = (made.output.kind.id, added.record.id, later.record.id, later.output.id)
            try store.context.save()
        }
        let store = try ObjectStore(context: TesseraContext(url: url))
        let engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        let added = try #require(store.context.operations[ids.added])
        let later = try #require(store.context.operations[ids.later])
        let thing = try #require(store.object(id: ids.thing))
        let mood = try #require(store.classDef(id: ids.kind)?.ownFields?.first { $0.key == "mood" })
        #expect(mood.enumOptions.contains("Calm") && thing.title == "Scales")
        #expect(added.ops.isEmpty && !later.ops.isEmpty)
        #expect(engine.undo(later) == .applied && thing.isDeleted)
        #expect(!added.isReadable && later.isReadable)
        #expect(engine.undo(added) == .unreadable && added.state == .committed)
        #expect(UndoLog.undo(added.id, engine: engine) == .blocked(line: "Can't put that back"))
        #expect(mood.enumOptions.contains("Calm"))
        // "Undo" with nothing named stops at it, and takes nothing older back in its place.
        #expect(engine.undoLatest() == nil && !engine.history().contains { $0.id == ids.added && $0.state == .undone })
        added.state = .undone
        #expect(engine.redo(added) == .unreadable && added.state == .undone)
    }

    @Test func aWordComesBackWithTheDeletedThingThatHoldsIt() throws {
        let made = try engine.perform(MakeAndLog(), by: .user)
        let mood = try #require(made.output.kind.ownFields?.first { $0.key == "mood" })
        let calm = try engine.perform(AddChoice(kind: made.output.kind.id, key: "mood", choice: "Calm"), by: .user)
        let thing = made.output.first
        try store.set("mood", to: .choice("Calm"), on: thing)
        let gone = try engine.perform(DeleteObject(object: thing.id), by: .user)
        #expect(engine.undo(calm.record) == .applied && !mood.enumOptions.contains("Calm"))
        #expect(engine.undo(gone.record) == .applied && !thing.isDeleted)
        #expect(mood.enumOptions.count(where: { $0 == "Calm" }) == 1)
    }

    @Test func aFieldAddedLaterGoesUnlessItHoldsSomething() throws {
        let made = try engine.perform(MakeAndLog(), by: .user)
        let id = made.output.kind.id
        let added = try engine.perform(AddField(kind: id, name: "Tempo"), by: .user)
        #expect(engine.undo(added.record) == .applied && fields(id).count == 4)
        #expect(engine.redo(added.record) == .applied && fields(id).last?.key == "tempo")
        try store.set("tempo", to: .number(90), on: made.output.first)
        #expect(engine.undo(added.record) != .applied && fields(id).count == 5)
        #expect(store.value("tempo", of: made.output.first) == .number(90))
        #expect(throws: ActionError.self) {
            try engine.perform(AddField(kind: #require(engine.classes[.note]).id, name: "Tempo"), by: .user)
        }
    }
}

private struct LogThing: EngineAction {
    static let descriptor = ActionDescriptor(name: "testLogThing", summary: "Test", parameters: [],
                                             isOfferedToModel: false)
    var kind: UUID
    var title: String

    func apply(_ transaction: inout Transaction) throws -> ObjectRecord {
        guard let classDef = transaction.store.classDef(id: kind) else { throw ActionError.objectNotFound(kind) }
        return transaction.create(classDef, title: title)
    }

    func summary(in _: ObjectStore) -> String {
        "Logged"
    }
}

private struct RenameField: EngineAction {
    static let descriptor = ActionDescriptor(name: "testRenameField", summary: "Test", parameters: [],
                                             isOfferedToModel: false)
    var kind: UUID
    var key: String
    var name: String

    func apply(_ transaction: inout Transaction) throws {
        guard let classDef = transaction.store.classDef(id: kind),
              let field = classDef.ownFields?.first(where: { $0.key == key })
        else { throw ActionError.objectNotFound(kind) }
        try transaction.renameField(field, on: classDef, to: name)
    }

    func summary(in _: ObjectStore) -> String {
        "Renamed"
    }
}

private enum JSONDecoderRoundTrip {
    static func ops(_ ops: [Op]) -> [Op]? {
        (try? JSONEncoder().encode(ops)).flatMap { try? JSONDecoder().decode([Op].self, from: $0) }
    }
}

private struct AddChoice: EngineAction {
    static let descriptor = ActionDescriptor(name: "testAddChoice", summary: "Test", parameters: [],
                                             isOfferedToModel: false)
    var kind: UUID
    var key: String
    var choice: String

    func apply(_ transaction: inout Transaction) throws -> String {
        guard let classDef = transaction.store.classDef(id: kind),
              let field = classDef.ownFields?.first(where: { $0.key == key })
        else { throw ActionError.objectNotFound(kind) }
        return try transaction.addChoice(choice, to: field, on: classDef)
    }

    func summary(in _: ObjectStore) -> String {
        "Choice added"
    }
}
