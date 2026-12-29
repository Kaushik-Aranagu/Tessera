import Foundation
@testable import TesseraCore
import Testing

/// The app is closed inside the 2 s a change of Tess's takes to set: the change stays, and the next launch settles it.
@MainActor
struct LeftDryingTests {
    @Test func aChangeCutOffWhileDryingIsKeptAndSettlesAtTheNextLaunch() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("drying-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("tessera.sqlite")
        let made: UUID, record: UUID
        do {
            let store = try ObjectStore(context: TesseraContext(url: url))
            let engine = try ActionEngine(store: store, classes: store.prepareCatalog())
            let result = try engine.perform(CreateTask(title: "Call the dentist"), by: .tess, pending: true)
            (made, record) = (result.output.id, result.record.id)
            store.save()
        }
        let store = try ObjectStore(context: TesseraContext(url: url))
        let engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        // Nothing is lost: it is there, and in the backup and the export.
        #expect(store.object(id: made)?.title == "Call the dentist" && store.object(id: made)?.isDeleted == false)
        #expect(TaskList(store: store, classes: engine.classes).all().contains { $0.id == made })
        let export = try String(bytes: TesseraExport(context: store.context).encoded(), encoding: .utf8) ?? ""
        #expect(export.contains("Call the dentist"))
        let copy = folder.appendingPathComponent("copy.sqlite")
        try TesseraBackup.write(from: store.context, to: copy)
        #expect(try ObjectStore(context: TesseraContext(url: copy)).object(id: made)?.title == "Call the dentist")
        // But until it settles, he can't undo it and the day doesn't tell it.
        #expect(!UndoLog.recent(engine: engine, now: .now).contains { $0.id == record })
        #expect(UndoLog.undo(record, engine: engine) == .gone)
        #expect(DayStory.lines(engine: engine, on: .now).allSatisfy { !$0.objectIDs.contains(made) })

        var told: [UUID] = []
        engine.observe { told.append($0.id) }
        engine.commitExpired(now: .distantFuture)
        #expect(told == [record])
        #expect(UndoLog.recent(engine: engine, now: .now).contains { $0.id == record })
        #expect(!DayStory.lines(engine: engine, on: .now).allSatisfy { !$0.objectIDs.contains(made) })
        #expect(UndoLog.undo(record, engine: engine) != .gone && store.object(id: made)?.isDeleted != false)
    }
}
