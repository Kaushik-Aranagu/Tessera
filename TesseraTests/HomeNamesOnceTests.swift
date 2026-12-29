import Foundation
@testable import Tessera
import TesseraCore
import Testing

@MainActor
struct HomeNamesOnceTests {
    let container = TesseraSchema.makeContainer(inMemory: true)

    @Test func onARestDayWatchOffersNoPlannedWorkout() throws {
        let model = AppModel(context: container.mainContext, launchDefaults: .testSuite())
        let plan = try #require(model.plan)
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 12, hour: 8)))
        let due = RoutinesFront(model: model, now: now, calendar: calendar).todayIDs
        #expect(!due.isEmpty)
        try model.engine.perform(TakeRest(scope: .training, from: now), by: .user)
        let planned = Set(model.store.linkedObjects("routines", of: plan).map(\.id))
        let resting = RoutinesFront(model: model, now: now, calendar: calendar).todayIDs
        #expect(TrainingLedger(store: model.store, classes: model.classes).restDay(plan: plan, now: now, calendar: calendar) != nil)
        #expect(!resting.contains { planned.contains($0) })
    }

    @Test func theRoutinesLineMovesOnFromTheWorkoutTheTrainingLineNames() {
        let lines = ["Push A, 4 days, usually 6:25 pm", "Stretch, 3 steps"]
        #expect(RoutinesOnce.other(than: "Push A", lines: lines) == "Stretch, 3 steps")
        #expect(RoutinesOnce.other(than: "Push A", lines: [lines[0]]).isEmpty)
        #expect(RoutinesOnce.names("Push A at 6:25 pm", "Push A"))
        #expect(!RoutinesOnce.names("Push A2, 3 steps", "Push A"))
    }
}
