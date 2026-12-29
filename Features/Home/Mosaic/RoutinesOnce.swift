import Foundation
import TesseraCore

/// Home names a workout once: the training line has it, so the routines line moves on to the next routine.
@MainActor
enum RoutinesOnce {
    /// Today's workout as the training line names it; nil on a rest day or with nothing planned.
    static func trainingName(engine: ActionEngine, plan: ObjectRecord?, now: Date) -> String? {
        let facts = TrainingStats(store: engine.store, classes: engine.classes).landingFacts(plan: plan, now: now)
        return facts.isRestDay ? nil : facts.routine
    }

    /// The first of the routines' lines that is about something else; "" when there is none.
    static func other(than name: String, lines: [String]) -> String {
        lines.first { !names($0, name) } ?? ""
    }

    static func names(_ line: String, _ name: String) -> Bool {
        line == name || line.hasPrefix("\(name),") || line.hasPrefix("\(name) at ")
    }

    /// The day sentence leaves its routines clause out when it is about that same workout.
    static func apply(_ inputs: inout HomeSentence.Inputs, name: String?, part: HomeSentence.RoutinesPart) {
        guard let name, inputs.training != nil, part.facts.top.step == nil,
              let first = part.facts.lines.first, names(first, name) else { return }
        inputs.routines = nil
    }

    /// The board's notices without the routines one that is about that same workout.
    static func once(_ notices: [HomeNotice], name: String?) -> [HomeNotice] {
        guard let name, notices.contains(where: { $0.clause.app == .training && $0.text.hasPrefix(name) })
        else { return notices }
        return notices.filter { $0.clause.app != .routines || !names($0.text, name) }
    }
}
