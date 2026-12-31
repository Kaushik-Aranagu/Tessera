import Foundation

/// The things Home could not say before: what is under way or was set aside, tonight's dinner, food that goes out
/// today, and the end of the day. Every name here goes through the same privacy check as a task's.
@MainActor
extension OneThings {
    /// How soon each thing matters, in minutes, where it has no time of its own.
    enum Matters {
        /// What he is doing now leads everything.
        static let going = -1
        /// Set aside today: behind anything that starts within a quarter of an hour.
        static let aside = 15
        /// The day is over and nothing is ahead: before anything that can wait.
        static let evening = 30
        /// Left from an earlier day: it waits for whatever starts within three hours.
        static let leftOver = 180
        /// His usual time went by: for two hours it is still tonight's, then it waits.
        static let usualPassed = 45, usualLongPassed = 300
        static let untimed = 600
        /// Food that goes out today, from dinner time on.
        static let goesOut = 120
    }

    /// How many open tasks take a turn. One hid the second thing of the day behind the first.
    static let tasksShown = 3

    /// How long he has, in the shared near-time words, and how long it takes when that is known: "In 25 min, about
    /// 45 min". Further off than those words count, the clock beside it says it, so there is none.
    static func gapLine(from now: Date, to later: Date, minutes: Int?) -> String {
        guard later.timeIntervalSince(now) < Double(NearTime.nearMinutes + 1) * 60 else { return "" }
        let gap = HouseTime.near(later, now: now).opening
        return minutes.map { "\(gap), about \(HouseTime.minutes($0))" } ?? gap
    }

    // MARK: Under way

    /// `isSet`: a set's own weight ("80 kg × 8") is the bar's, not his.
    private static func safe(_ line: String?, _ engine: ActionEngine, isSet: Bool = false) -> String? {
        guard let line, !line.isEmpty, isSet || !TrackedKind.saysMoneyOrBody(line),
              !AppSummaryLines.shown(line, in: engine.store, classes: engine.classes).isPrivate else { return nil }
        return line
    }

    /// The room a process belongs to: its kind of thing, its color and where a tap goes. Nil for one Home has no
    /// words for (a book).
    private static func room(of subject: ObjectRecord, _ engine: ActionEngine)
        -> (kind: OneThing.Kind, accent: OneThing.Accent, target: OneThing.Target)?
    {
        let classes = engine.classes
        guard let classID = subject.classDef?.id else { return nil }
        if subject.id == Groceries.listID {
            return (.groceries, .app(.kitchen), .room(.kitchen))
        }
        switch classID {
        case classes[.workout]?.id: return (.training, .app(.training), .room(.training))
        case classes[.cook]?.id, classes[.cookSession]?.id: return (.meal, .app(.kitchen), .room(.kitchen))
        case classes[.list]?.id: return (.list, .app(.lists), .object(subject.id))
        case classes[.task]?.id: return (.task, .ink, .object(subject.id))
        default: return nil
        }
    }

    private static func thing(_ id: String, subject: ObjectRecord, title: String, step: String?, line: String,
                              urgency: Int, engine: ActionEngine) -> OneThing?
    {
        guard let room = room(of: subject, engine) else { return nil }
        // The subject's own mask first, then the words it is shown by ("Shop", a workout's name).
        let store = engine.store, classes = engine.classes
        let isPrivate = AppSummaryLines.shown(subject.title, in: store, classes: classes, of: subject).isPrivate
            || safe(title, engine) == nil || (room.kind == .task && taskName(subject, engine: engine).isPrivate)
        let words = room.kind == .groceries ? "Shopping" : title
        let mid = isPrivate ? nil : safe(step, engine, isSet: room.kind == .training)
        return OneThing(
            id: id, kind: room.kind, big: isPrivate ? "Private" : words, mid: mid ?? line, midKeyword: nil,
            small: mid == nil ? "" : line, accent: room.accent, done: nil, isPrivate: isPrivate, target: room.target,
            urgency: urgency
        )
    }

    /// What he is in the middle of: the workout, the cook, the shop, a list or a task he started.
    static func going(_ engine: ActionEngine, _ now: Date, _ calendar: Calendar) -> OneThing? {
        guard let item = NowPicker(engine: engine).runningItem(at: now) else { return nil }
        let began = ProcessTable(engine: engine).running()?.startedAt ?? item.startsAt
        let line = began.map { "Since \(HouseTime.clock($0, calendar: calendar))" } ?? "Under way"
        return thing("going-\(item.id)", subject: item.object, title: item.title,
                     step: item.object.id == Groceries.listID ? shopStep(engine) : item.nextStep, line: line,
                     urgency: Matters.going, engine: engine)
    }

    /// What he set aside today and has not gone back to, the latest first: where it stood, and since when.
    static func aside(_ engine: ActionEngine, _ now: Date, _ calendar: Calendar) -> OneThing? {
        let day = TesseraDay(calendar: calendar)
        for process in ProcessTable(engine: engine).ledger(now: now) where process.state == .suspended {
            guard let subject = process.subject, !subject.isDeleted, let at = process.lastTouchedAt,
                  day.isSameDay(at, now),
                  let thing = thing(
                      "aside-\(process.id)", subject: subject, title: engine.store.displayTitle(of: subject),
                      step: subject.id == Groceries.listID ? shopStep(engine) : process.nextStep,
                      line: "Set aside at \(HouseTime.clock(at, calendar: calendar))", urgency: Matters.aside,
                      engine: engine
                  ) else { continue }
            return thing
        }
        return nil
    }

    private static func shopStep(_ engine: ActionEngine) -> String {
        let left = Groceries(store: engine.store, classes: engine.classes).shoppingOrder().count
        return left == 0 ? "All in the basket" : "\(left) left to get"
    }

    // MARK: Food

    /// The dinner planned for today: when to start it, how long until then, and what is still missing. One planned for
    /// the day with no time has no clock.
    static func dinner(_ engine: ActionEngine, _ now: Date, _ calendar: Calendar) -> OneThing? {
        let store = engine.store, classes = engine.classes
        guard let taskClass = classes[.task], let recipeClass = classes[.recipe] else { return nil }
        let day = TesseraDay(calendar: calendar)
        let planned = store.objects(of: taskClass).compactMap { task -> (ObjectRecord, ObjectRecord, Date?)? in
            guard !task.isDeleted, store.value("isDone", of: task) != .bool(true) else { return nil }
            let start = store.value("startsAt", of: task)?.dateValue
            let isToday = if let start {
                // Three hours on, he has eaten.
                day.isSameDay(start, now) && now.timeIntervalSince(start) < 3 * 3600
            } else {
                store.value("due", of: task)?.dateValue.map { isToday($0, now, calendar) } ?? false
            }
            guard isToday, let recipe = store.linkedObjects("about", of: task)
                .first(where: { $0.classDef?.id == recipeClass.id }) else { return nil }
            return (task, recipe, start)
        }
        guard let (task, recipe, start) = planned.min(by: { ($0.2 ?? .distantFuture) < ($1.2 ?? .distantFuture) })
        else { return nil }
        let isPrivate = taskName(task, engine: engine).isPrivate
        let toGet = Groceries(store: store, classes: classes).toBuy(for: recipe.id)
        let missing = toGet > 0 ? "\(toGet) still to get" : ""
        let ahead = start.flatMap { $0 > now ? $0 : nil }
        let gap = ahead.map { gapLine(from: now, to: $0, minutes: nil) } ?? ""
        let six = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: now) ?? now
        var thing = OneThing(
            // The task's id, so the evening's hours show it once.
            id: "task-\(task.id)", kind: .meal, big: isPrivate ? "Private" : recipe.title,
            mid: start.map { "\(ahead == nil ? "From" : "Start at") \(HouseTime.clock($0, calendar: calendar))" }
                ?? "Planned for today",
            midKeyword: nil,
            small: isPrivate ? gap : [gap, missing].filter { !$0.isEmpty }.joined(separator: ", "),
            accent: .app(.kitchen), done: .task(task.id), isPrivate: isPrivate,
            target: isPrivate ? .room(.kitchen) : .object(recipe.id),
            urgency: ahead.map { Int($0.timeIntervalSince(now) / 60) }
                ?? (start == nil ? max(Matters.usualPassed, Int(six.timeIntervalSince(now) / 60)) : Matters.usualPassed)
        )
        thing.startsAt = ahead
        return thing
    }

    /// Whether a due time is today's. A day with no time is stored as its midnight, which his 4 am day would count as
    /// the day before.
    private static func isToday(_ due: Date, _ now: Date, _ calendar: Calendar) -> Bool {
        let day = TesseraDay(calendar: calendar)
        let isWholeDay = calendar.dateComponents([.hour, .minute], from: due) == DateComponents(hour: 0, minute: 0)
        return isWholeDay ? due == calendar.startOfDay(for: day.day(of: now)) : day.isSameDay(due, now)
    }

    /// Food kept from a cook whose day is today: one at most, and never one whose day has passed.
    static func goesOut(_ engine: ActionEngine, _ now: Date, _ calendar: Calendar) -> OneThing? {
        guard let row = Leftovers.rows(store: engine.store, now: now, calendar: calendar)
            .first(where: { $0.state == .today && safe($0.what, engine) != nil }) else { return nil }
        // It matters by dinner, not at breakfast.
        let six = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: now) ?? now
        return OneThing(
            id: "leftover-\(row.id)", kind: .meal, big: row.what, mid: "Goes out today", midKeyword: nil,
            small: row.cookedOn.map { "Cooked \(TesseraDay.weekdayName(of: $0, calendar: calendar))" } ?? "",
            accent: .app(.kitchen), done: nil, isPrivate: false, target: .room(.kitchen),
            urgency: max(Matters.goesOut, Int(six.timeIntervalSince(now) / 60))
        )
    }

    // MARK: The end of the day

    /// From 8 pm, with nothing left tonight: what tomorrow starts with, and what today came to. Never what was missed.
    static func evening(_ engine: ActionEngine, after things: [OneThing], facts: MosaicFacts, _ calendar: Calendar)
        -> OneThing?
    {
        let now = facts.now, day = TesseraDay(calendar: calendar)
        let hour = calendar.component(.hour, from: now)
        guard hour >= 20 || hour < day.startHour else { return nil }
        let tonight = day.end(of: now)
        // Anything he is in, or that still has a time tonight, keeps the evening open. Work left from before doesn't.
        guard !things.contains(where: { thing in
            thing.urgency <= Matters.aside || thing.startsAt.map { $0 > now && $0 < tonight } ?? false
        }) else { return nil }
        let first = timedTasks(engine).filter { $0.start >= tonight && $0.start < day.end(of: tonight) }
            .min { $0.start < $1.start }
        let done = facts.finishedToday.count
        guard first != nil || done > 0 else { return nil }
        let today = done == 0 ? "" : "\(word(done).capitalized) done today"
        let name = first.map { taskName($0.task, engine: engine).text }
        return OneThing(
            id: "tomorrow", kind: .tomorrow, big: first == nil ? "Done for today" : "Tomorrow",
            mid: first.flatMap { first in
                name.map { "\($0) at \(HouseTime.clock(first.start, calendar: calendar))" }
            } ?? today,
            midKeyword: nil, small: first == nil ? "Nothing timed tomorrow yet" : today, accent: .ink, done: nil,
            isPrivate: name == "Private", target: .today, urgency: Matters.evening
        )
    }

    /// Every open task with a start of its own.
    static func timedTasks(_ engine: ActionEngine) -> [(task: ObjectRecord, start: Date)] {
        let store = engine.store
        guard let taskClass = engine.classes[.task] else { return [] }
        return store.objects(of: taskClass).compactMap { task in
            guard !task.isDeleted, store.value("isDone", of: task) != .bool(true),
                  let start = store.value("startsAt", of: task)?.dateValue else { return nil }
            return (task, start)
        }
    }
}
