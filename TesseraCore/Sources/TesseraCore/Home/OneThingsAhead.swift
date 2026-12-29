import Foundation

/// What still has a time today and tomorrow morning, for the hours the Bridge's mosaic can be pulled through (sheet
/// 407). The same words and the same private labels as the one-thing space.
@MainActor
public extension OneThings {
    /// Every thing that starts after `now` and by `end`, soonest first: the timed ones already in the space, and each
    /// open task with a time, a planned cook among them.
    static func ahead(engine: ActionEngine, ranked: [OneThing], now: Date, until end: Date,
                      calendar: Calendar = .current) -> [OneThing]
    {
        func isAhead(_ thing: OneThing) -> Bool {
            thing.startsAt.map { $0 > now && $0 <= end } ?? false
        }
        let shown = ranked.filter(isAhead)
        let known = Set(shown.map(\.id))
        let more = tasks(engine, now: now, calendar: calendar).filter { isAhead($0) && !known.contains($0.id) }
        return (shown + more).sorted { ($0.startsAt ?? end, $0.id) < ($1.startsAt ?? end, $1.id) }
    }

    private static func tasks(_ engine: ActionEngine, now: Date, calendar: Calendar) -> [OneThing] {
        let store = engine.store, classes = engine.classes
        guard let taskClass = classes[.task] else { return [] }
        return store.objects(of: taskClass).compactMap { task in
            guard !task.isDeleted, store.value("isDone", of: task) != .bool(true),
                  let start = store.value("startsAt", of: task)?.dateValue, start > now else { return nil }
            var name = AppSummaryLines.shown(task.title, in: store, classes: classes, of: task)
            // A cook says its dish in its title, so a private dish hides the cook too.
            for recipe in store.linkedObjects("about", of: task) where recipe.classDef?.id == classes[.recipe]?.id {
                let dish = AppSummaryLines.shown(recipe.title, in: store, classes: classes, of: recipe)
                if dish.isPrivate {
                    name = dish
                }
            }
            let day = TesseraDay(calendar: calendar).isSameDay(start, now) ? "Today" : "Tomorrow"
            var thing = OneThing(id: "task-\(task.id)", kind: .task, big: name.text,
                                 mid: "\(day) at \(HouseTime.clock(start, calendar: calendar))", midKeyword: nil,
                                 small: "", accent: .ink, done: .task(task.id), isPrivate: name.isPrivate,
                                 target: .object(task.id),
                                 urgency: max(0, Int(start.timeIntervalSince(now) / 60)))
            thing.startsAt = start
            return thing
        }
    }
}
