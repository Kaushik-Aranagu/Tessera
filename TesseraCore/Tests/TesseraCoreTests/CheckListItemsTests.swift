import Foundation
@testable import TesseraCore
import Testing

/// A whole "To get" ticked at once: one record, one Undo.
@MainActor
struct CheckListItemsTests {
    let store = ObjectStore.open(inMemory: true)
    let engine: ActionEngine
    let groceries: ObjectRecord
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    init() throws {
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        try engine.perform(AddGroceries(lines: ["milk", "eggs", "lexapro", "rice"]), by: .user)
        groceries = try #require(store.object(id: Groceries.listID))
    }

    private var rows: [ObjectRecord] {
        groceries.orderedChildren.filter { !$0.isDeleted }
    }

    private var done: [Bool] {
        rows.map { store.value("isDone", of: $0) == .bool(true) }
    }

    private func records(_ action: String) -> [OpRecord] {
        store.context.all(OpRecord.self).filter { $0.action == action && $0.state == .committed }
    }

    @Test func oneUndoTakesBackOnlyWhatItChecked() throws {
        let (milk, eggs) = (rows[0], rows[1])
        try engine.perform(CheckListItem(item: milk.id, time: start), by: .user)
        try engine.perform(DeleteObject(object: eggs.id), by: .user)
        let ids = [milk.id, eggs.id, rows[1].id, rows[2].id, rows[2].id, UUID()]
        let left = [rows[1].id, rows[2].id]
        let torn = try engine.perform(CheckListItems(items: ids, time: start + 60), by: .user)
        #expect(torn.output == left && done == [true, true, true])
        #expect(records("checkListItems").count == 1 && torn.record.receipt == "2 items, got")
        // Milk keeps the time it was really got.
        #expect(store.value("checkedAt", of: milk)?.dateValue == start)
        #expect(!torn.record.objectIDs.contains(milk.id) && !torn.record.objectIDs.contains(eggs.id))
        engine.undo(torn.record)
        #expect(torn.record.state == .undone && done == [true, false, false] && eggs.isDeleted)
        #expect(store.value("checkedAt", of: rows[1]) == nil)
    }

    @Test func nothingToChangeLogsNothing() throws {
        let ids = rows.map(\.id)
        #expect(throws: ActionError.self) {
            try engine.perform(CheckListItems(items: ids, done: false), by: .user)
        }
        #expect(throws: ActionError.self) { try engine.perform(CheckListItems(items: []), by: .user) }
        #expect(records("checkListItems").isEmpty)
        try engine.perform(CheckListItems(items: ids, time: start), by: .user)
        let back = try engine.perform(CheckListItems(items: ids, done: false, time: start + 5), by: .user)
        #expect(done == [false, false, false, false] && back.record.receipt == "4 items, back on the list")
    }

    /// In a running shop the line counts down once, and Undo brings it back.
    @Test func aRunningShopFollows() throws {
        let table = ProcessTable(engine: engine)
        try engine.perform(StartShop(time: start), by: .user)
        let before = table.running()?.nextStep
        let torn = try engine.perform(CheckListItems(items: rows.map(\.id), time: start + 60), by: .user)
        #expect(table.running()?.nextStep == "Shopping, all in the basket")
        engine.undo(torn.record)
        #expect(table.running()?.nextStep == before && !done.contains(true))
    }

    /// No name is written, so a medicine on the list stays out of the record.
    @Test func itNamesNothing() throws {
        let torn = try engine.perform(CheckListItems(items: rows.map(\.id), time: start), by: .user).record
        #expect(!(torn.summary + (torn.receipt ?? "")).lowercased().contains("lexapro"))
    }

    /// Buying rice this way counts as a buy, as ticking it on its own does.
    @Test func eachItemCountsAsBought() throws {
        let rice = try #require(rows.first { $0.title.lowercased().contains("rice") })
        let ingredient = try #require(Groceries(store: store, classes: engine.classes).ingredient(of: rice))
        #expect(BuyCadence(of: ingredient, engine: engine).days.isEmpty)
        try engine.perform(CheckListItems(items: rows.map(\.id)), by: .user)
        #expect(BuyCadence(of: ingredient, engine: engine).days.count == 1)
    }
}
