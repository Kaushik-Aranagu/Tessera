import Foundation
@testable import TesseraCore
import Testing

/// Tess names the starter training days by herself after launch. He did none of it, so it is not his to undo: not on
/// Home's foot, not in Recent changes, and not by "undo that", which reads the same log.
@MainActor
struct UndoLogOwnNamesTests {
    let store = ObjectStore.open(inMemory: true)
    let engine: ActionEngine
    let routine: ObjectRecord
    let workout: ObjectRecord

    init() throws {
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        try ExerciseLibraryInstaller.install(shape: ExerciseLibraryInstaller.chosenShape, store: store,
                                             classes: engine.classes)
        try StarterContent.installIfNeeded(store: store, classes: engine.classes)
        let routines = try store.objects(of: #require(engine.classes[.routine]))
        let open = routines.filter { [store] in DayNames.mayAutoName($0, store: store) }
        routine = try #require(open.first)
        workout = try store.create(#require(engine.classes[.workout]), title: routine.title)
        try store.setLinks("routine", on: workout, to: [routine])
    }

    var listed: [UUID] {
        UndoLog.recent(engine: engine, now: .now).map(\.id)
    }

    @Test func herOwnNamesAreNotHisToUndo() throws {
        let task = try engine.perform(CreateTask(title: "Call the dentist"), by: .user).record.id
        try engine.perform(ApplyDayName(routine: routine.id, name: "Heavy legs"), by: .tess)
        // The waiting session takes the new name in a change of its own.
        try engine.perform(RenameObject(object: workout.id, title: routine.title), by: .tess)
        #expect(routine.title == "Heavy legs" && workout.title == "Heavy legs")
        #expect(listed == [task] && UndoLog.latest(engine: engine, now: .now)?.id == task)
    }

    @Test func whatHeNamedStays() throws {
        let picked = try engine.perform(ApplyDayName(routine: routine.id, name: "Heavy legs", force: true), by: .user)
        let session = try engine.perform(RenameObject(object: workout.id, title: "Heavy legs"), by: .user)
        // Tess doing what he asked, on anything else, stays too.
        let note = try engine.perform(CreateTask(title: "Bins"), by: .tess)
        let asked = try engine.perform(RenameObject(object: note.output.id, title: "Bins out"), by: .tess)
        #expect(Set(listed) == [picked.record.id, session.record.id, note.record.id, asked.record.id])
    }
}
