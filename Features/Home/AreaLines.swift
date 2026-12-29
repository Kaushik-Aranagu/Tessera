import SwiftUI
import TesseraCore

/// Each area's live line, from the sources Home already reads: at most 6 words and 32 characters, no stop.
@MainActor
enum AreaLines {
    static func lines(_ model: AppModel, now: Date, calendar: Calendar = .current) -> [HomeArea: String] {
        [.review: review(model, now: now, calendar: calendar), .today: today(model, now: now),
         .training: training(model, now: now), .kitchen: kitchen(model, now: now)]
    }

    /// "This week, 3 of 6 sessions".
    static func review(_ model: AppModel, now: Date, calendar: Calendar) -> String {
        let plan = model.plan
        let perWeek = NowPage.sessionsPerWeek(model: model, plan: plan)
        let week = model.ledger.week(containing: now, plan: plan, now: now, sessionsPerWeek: perWeek,
                                     calendar: calendar)
        let done = week.reduce(0) { $0 + $1.done.count }
        guard let perWeek else { return capped("This week, \(done) \(done == 1 ? "session" : "sessions")") }
        return capped("This week, \(done) of \(perWeek) sessions")
    }

    /// Whatever the hero is holding: a running workout, else the current task, else the quiet line.
    static func today(_ model: AppModel, now: Date) -> String {
        let facts = HomeFacts(engine: model.engine)
        if model.session != nil, let process = model.processes.running(), let fact = facts.fact(process: process) {
            return capped(HomeLines.line(for: fact, now: now).hero)
        }
        if let task = model.currentTask(around: now) {
            return capped(taskTitle(task.title, id: task.id, model: model))
        }
        return "Nothing on"
    }

    /// "Push Day A is on": the routine on, or the one next; the quiet line when nothing is.
    static func training(_ model: AppModel, now: Date) -> String {
        if let session = model.session {
            return capped("\(session.shownTitle) is on")
        }
        if let workout = model.tonightWorkout(around: now) ?? model.todaysRoutine(now: now) {
            // Through the masking accessor: a private routine reads "Private workout".
            return capped("\(ObjectPrivacy.routineTitle(model.store.displayTitle(of: workout), in: model.store)) is on")
        }
        return "Nothing on"
    }

    /// "Tacos, 7 pm": tonight's cook; the quiet line when nothing is planned.
    static func kitchen(_ model: AppModel, now: Date) -> String {
        guard let recipeClass = model.classDef(.recipe) else { return "Nothing cooking tonight" }
        for item in model.schedule(around: now) {
            guard let task = model.object(item.id),
                  let recipe = model.store.linkedObjects("about", of: task).first(where: { object in
                      !object.isDeleted && object.classDef.map { ClassResolver.isSubclass($0, of: recipeClass) } == true
                  }) else { continue }
            let title = RecipeCopy.shownTitle(recipe.title, isPrivate: RecipeCopy.isPrivate(recipe.title, model: model))
            return capped("\(title), \(HouseTime.clock(item.start))")
        }
        return "Nothing cooking tonight"
    }

    /// A task's title as the room may see it: "Private task" for a private one.
    static func taskTitle(_ title: String, id: UUID, model: AppModel) -> String {
        guard let record = model.object(id) else { return title }
        return ObjectPrivacy.label(of: record, in: model.store, classes: model.classes) ?? title
    }

    /// The context cap: 6 words and 32 characters, whole words only.
    static func capped(_ text: String) -> String {
        var words = text.split(separator: " ").prefix(6).map(String.init)
        while words.count > 1, words.joined(separator: " ").count > 32 {
            words.removeLast()
        }
        let line = words.joined(separator: " ")
        return line.count > 32 ? String(line.prefix(32)) : line
    }
}

extension EnvironmentValues {
    /// Low Power, fed once at the root (RootView) from `PowerState.isLowPower` (App/PowerState.swift) so no second
    /// read of the system flag exists.
    @Entry var lowPowerMotion = false
}
