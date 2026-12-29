import Foundation
import TesseraCore

/// What Tess can't read off the Deck's rows by themselves (docs/ai/harness/tess-screen.md).
@MainActor
enum DeckTess {
    static func hook(model: AppModel, bar: DeckBarFacts, now: Date = AppClock.now,
                     calendar: Calendar = .current) -> TessRoomHook
    {
        TessRoomHook(
            shown: { id, _ in shown(id, model: model, now: now, calendar: calendar) },
            keystone: bar.lifts.map { lift in
                TessShown(id: TrainingWallTarget.exercise(lift.exercise).id, name: lift.name, kind: "lift")
            }
        )
    }

    private static func shown(_ id: String, model: AppModel, now: Date, calendar: Calendar) -> TessShown? {
        if case .exercise? = TrainingWallTarget(id: id) ?? TrainingWallTarget(id: id.replacingOccurrences(
            of: "best:",
            with: "x:"
        )) {
            return TessShown(id: id, kind: "lift")
        }
        if id == "today" {
            return DeckPages.todaySource(model: model, now: now).map { TessShown(id: id, object: $0.id) }
        }
        // "week#2": the day's finished workout, else the one planned. Its row keeps the day's name.
        guard id.hasPrefix("week#"), let index = Int(id.dropFirst("week#".count)) else { return nil }
        let days = DeckPages.weekDays(model: model, now: now, calendar: calendar)
        guard days.indices.contains(index) else { return nil }
        return (days[index].done.first?.workout ?? days[index].planned).map { TessShown(id: id, object: $0.id) }
    }
}
