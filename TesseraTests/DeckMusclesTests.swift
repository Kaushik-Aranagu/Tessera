import Foundation
@testable import Tessera
@testable import TesseraCore
import Testing

/// The Deck's Muscles door and page, and how a lift's page says it is going.
@MainActor
struct DeckMusclesTests {
    private func row(_ id: String, _ done: Double, _ coming: Double) -> MuscleWeek.Row {
        MuscleWeek.Row(id: id, done: done, coming: coming, low: 10, high: 20, isMain: true, next: nil)
    }

    @Test func theDoorNamesTheLightOnesAndSaysNothingWithoutAny() {
        #expect(TrainingWallFacts.musclesDoor(MuscleWeek()) == nil)
        let light = TrainingWallFacts.musclesDoor(MuscleWeek(rows: [row("calves", 4, 0), row("back", 12, 6)]))
        #expect(light?.label == "Room for more" && light?.lines == ["Calves"])
        let covered = TrainingWallFacts.musclesDoor(MuscleWeek(rows: [row("back", 12, 6)]))
        #expect(covered?.label == "All covered this week" && covered?.lines.isEmpty == true)
    }

    @Test func aRowSaysWhatIsDoneAndWhatIsToCome() {
        let page = DeckPages.muscles(MuscleWeek(rows: [row("calves", 4.5, 2), row("back", 1, 12)]), now: Date(),
                                     calendar: .current)
        #expect(page.line == "Room for more this week")
        #expect(page.rows.map(\.title) == ["Calves", "Back"])
        #expect(page.rows.map(\.value) == ["4.5", "1"] && page.rows.map(\.unit) == ["sets", "set"])
        #expect(page.rows.map(\.sub) == ["2 more to come, room for 3.5", "12 more to come"])
        #expect(Set(page.rows.map(\.id)).count == 2)
    }
}
