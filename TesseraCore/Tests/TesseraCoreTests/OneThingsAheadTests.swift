import Foundation
@testable import TesseraCore
import Testing

/// Sheet 407: what still has a time tonight and tomorrow morning, for the Bridge's hours.
@MainActor
struct OneThingsAheadTests {
    let base: OneThingsTests

    init() throws {
        base = try OneThingsTests()
    }

    private func task(_ title: String, at start: Date) throws -> ObjectRecord {
        let task = try base.engine.perform(CreateTask(title: title), by: .user).output
        try base.store.set("startsAt", to: .date(start), on: task)
        return task
    }

    private func ahead(_ now: Date, ranked: [OneThing]? = nil) -> [OneThing] {
        OneThings.ahead(engine: base.engine, ranked: ranked ?? base.things(now), now: now,
                        until: base.at(9, day: 23), calendar: base.calendar)
    }

    @Test func everyTimedTaskIsThereOnceSoonestFirst() throws {
        _ = try task("Call the bank", at: base.at(16))
        let late = try task("Stretch", at: base.at(21))
        let soon = try task("Pack the charger", at: base.at(18, 30))
        let morning = try task("Walk", at: base.at(7, day: 23))
        _ = try task("Dentist", at: base.at(10, day: 23))
        let all = ahead(base.at(17))
        #expect(all.map(\.id) == [soon, late, morning].map { "task-\($0.id)" }, "nothing past, nothing after 9 am")
        #expect(all.map(\.mid) == ["Today at 6:30 pm", "Today at 9 pm", "Tomorrow at 7 am"])
        #expect(all.allSatisfy { $0.startsAt != nil })
        try base.engine.perform(SetTaskDone(task: soon.id, done: true), by: .user)
        #expect(ahead(base.at(17)).map(\.id) == [late, morning].map { "task-\($0.id)" }, "done is not ahead")
    }

    @Test func aPlannedCookCountsAndAPrivateThingStaysPrivate() throws {
        let recipe = try base.store.create(#require(base.engine.classes[.recipe]), title: "Tacos")
        let cook = try task("Cook tacos", at: base.at(19, 45))
        try base.store.setLinks("about", on: cook, to: [recipe])
        _ = try task("Therapy at the clinic", at: base.at(20))
        let all = ahead(base.at(17))
        #expect(all.count == 2 && all[0].big == "Tacos" && all[0].kind == .meal,
                "tonight's dinner, by its own name, once")
        #expect(all[1].isPrivate && all[1].big == "Private")
    }

    @Test func moneyAndBodyWordsAndPrivateLinksHideATask() throws {
        _ = try task("Pay rent", at: base.at(18))
        _ = try task("Pick up meds", at: base.at(18, 30))
        let bill = try base.store.create(#require(base.engine.classes[.bill]), title: "Chase")
        try base.store.setLinks("about", on: task("Call Chase", at: base.at(19)), to: [bill])
        let dish = try base.store.create(#require(base.engine.classes[.recipe]), title: "Lexapro cake")
        try base.store.setLinks("about", on: task("Bake the cake", at: base.at(20)), to: [dish])
        _ = try task("Call the dentist", at: base.at(21))
        let all = ahead(base.at(17))
        #expect(all.map(\.big) == ["Private", "Private", "Private", "Private", "Call the dentist"])
        #expect(all.prefix(4).allSatisfy { $0.isPrivate && $0.undoLine == "Private, done" })
        // The one-thing space reads the same task the same way.
        let now = base.things(base.at(17)).first { $0.kind == .task }
        #expect(now?.big == "Private" && now?.isPrivate == true)
    }

    @Test func trainingAndARoutineCarryTheirOwnStart() throws {
        let plan = try base.trainingPlan()
        let ranked = base.things(base.at(9), plan: plan)
        let training = try #require(ranked.first { $0.kind == .training })
        #expect(ranked.filter { $0.startsAt != nil }.map(\.id) == (training.startsAt == nil ? [] : ["training"]))
        #expect(ahead(base.at(9), ranked: ranked).map(\.id) == (training.startsAt == nil ? [] : ["training"]))
    }
}
