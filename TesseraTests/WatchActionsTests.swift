import Foundation
@testable import Tessera
import TesseraCore
import Testing

@MainActor
struct WatchActionsTests {
    let container = TesseraSchema.makeContainer(inMemory: true)

    private func model() -> AppModel {
        AppModel(context: container.mainContext, launchDefaults: .testSuite())
    }

    private func tended(_ id: UUID, _ model: AppModel) -> Bool {
        RestBook(store: model.store, classes: model.classes).tendedDays(of: id, calendar: .current)
            .contains(TesseraDay().day(of: AppClock.now))
    }

    @Test func waterTendsTheRoutineForToday() throws {
        let model = model()
        let id = try #require(WatchActions.plant("Journal", model: model))
        #expect(!tended(id, model))
        WatchActions.water(id, name: "Journal", model: model)
        #expect(tended(id, model))
    }

    @Test func plantingKeepsTheRoutineOutOfTheTrainingPlan() throws {
        let model = model()
        let id = try #require(WatchActions.plant("Journal", model: model))
        let routine = try #require(model.store.object(id: id))
        #expect(model.store.value("cadence", of: routine)?.stringValue == "day")
        #expect(model.store.value("grove", of: routine)?.stringValue == "mind")
        #expect(PlanSchedule.weekdays(of: routine, store: model.store).isEmpty)
    }
}
