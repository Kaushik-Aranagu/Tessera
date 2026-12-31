import Foundation

/// "How long do you have" (sheet 429): what fits in the time he has, from things whose length he has shown. One answer
/// for each step of the slide. The words name what fits; nothing here says what doesn't.
public struct FreeTime: Equatable, Sendable, Identifiable {
    /// The steps of the slide, in minutes.
    public static let steps = [5, 10, 15, 30, 45, 60]
    /// At most this many things in one stretch.
    public static let most = 3

    /// The time he has.
    public let minutes: Int
    /// The first of what fits, with its words for this stretch; nil when nothing does.
    public let first: OneThing?
    /// "Rest", or the first thing's name.
    public let big: String
    /// "Then Stretch", or the first thing's own line.
    public let mid: String
    /// "You take about 30 min", "About 40 min for both".
    public let small: String
    /// While his finger is down the time is the big word, so this says the names: "Push A, then Stretch".
    public let names: String

    public init(minutes: Int, first: OneThing?, big: String, mid: String, small: String, names: String) {
        self.minutes = minutes
        self.first = first
        self.big = big
        self.mid = mid
        self.small = small
        self.names = names
    }

    public var id: Int {
        minutes
    }

    /// The header once he lets go.
    public var header: String {
        minutes == 60 ? "In an hour" : "In \(minutes) min"
    }

    /// The step for `minutes`, for a time he says instead of sliding: the longest that fits in it.
    public static func step(for minutes: Int) -> Int {
        steps.lastIndex { $0 <= minutes } ?? 0
    }
}

@MainActor
public extension OneThings {
    /// What fits each step of the slide. Empty never: a step with nothing says "Rest".
    static func freeTime(engine: ActionEngine, facts: MosaicFacts, plan: ObjectRecord?,
                         calendar: Calendar = .current) -> [FreeTime]
    {
        let known = candidates(engine, plan, facts.now, calendar)
        return FreeTime.steps.map { minutes in
            answer(minutes, fitting(known, in: minutes), knowsAny: !known.isEmpty)
        }
    }
}

@MainActor
extension OneThings {
    /// A thing he could do now, and how long it takes him.
    struct Fit {
        let thing: OneThing
        let name: String
        let length: KnownLengths.Length
    }

    /// The longest thing that fits, then the longest that fits after it: the time is used, and the big thing leads.
    static func fitting(_ known: [Fit], in minutes: Int) -> [Fit] {
        var left = minutes, chosen: [Fit] = []
        for fit in known.sorted(by: before) where fit.length.minutes <= left && chosen.count < FreeTime.most {
            chosen.append(fit)
            left -= fit.length.minutes
        }
        return chosen
    }

    private static func before(_ lhs: Fit, _ rhs: Fit) -> Bool {
        if lhs.length.minutes != rhs.length.minutes {
            return lhs.length.minutes > rhs.length.minutes
        }
        return (lhs.thing.urgency, lhs.thing.id) < (rhs.thing.urgency, rhs.thing.id)
    }

    /// The most letters the middle line holds beside the sign.
    static let midLetters = 26

    static func answer(_ minutes: Int, _ fits: [Fit], knowsAny: Bool) -> FreeTime {
        guard let first = fits.first else {
            // With nothing timed yet, "nothing that short" would not be true.
            let mid = knowsAny ? "Nothing that short is waiting" : "Nothing timed yet"
            return FreeTime(minutes: minutes, first: nil, big: "Rest", mid: mid,
                            small: knowsAny ? "" : "Lengths come from what you finish", names: "Rest")
        }
        let rest = fits.dropFirst().map(\.name)
        let after = "Then " + rest.joined(separator: ", then ")
        let more = "Then \(word(rest.count)) more"
        let all = "\(first.name), then " + rest.joined(separator: ", then ")
        let total = fits.reduce(0) { $0 + $1.length.minutes }
        let about = HouseTime.minutes(fits.count == 1 || total < 10 ? total : Int((Double(total) / 5).rounded()) * 5)
        let small = switch fits.count {
        case 1: first.length.isSetByHim ? "About \(about), as you set it" : "You take about \(about)"
        case 2: "About \(about) for both"
        default: "About \(about) for all \(word(fits.count))"
        }
        return FreeTime(
            minutes: minutes, first: first.thing, big: first.name,
            mid: rest.isEmpty ? first.thing.mid : after.count <= midLetters ? after : more, small: small,
            names: rest.isEmpty ? first.name : all.count <= midLetters ? all
                : "\(first.name) and \(word(rest.count)) more"
        )
    }

    // MARK: What he could do now

    private static func candidates(_ engine: ActionEngine, _ plan: ObjectRecord?, _ now: Date,
                                   _ calendar: Calendar) -> [Fit]
    {
        let lengths = KnownLengths(engine: engine)
        // What he is in the middle of is not something to start.
        let busy = ProcessTable(engine: engine).running()?.subject?.id
        let all = [workoutFit(engine, plan, now, calendar, lengths), shopFit(engine, lengths),
                   dinnerFit(engine, now, calendar, lengths)].compactMap(\.self)
            + taskFits(engine, now, calendar, lengths) + routineFits(engine, plan, now, calendar)
        let running = busy.flatMap { engine.store.object(id: $0) }
        let isTraining = running.flatMap(\.classDef).map { $0.id == engine.classes[.workout]?.id } ?? false
        return all.filter { fit in
            !(fit.thing.kind == .training && isTraining) && !(fit.thing.kind == .groceries && busy == Groceries.listID)
                && (busy == nil || fit.thing.done != busy.map(OneThingDone.task)) && !fit.thing.isPrivate
        }
    }

    private static func fit(_ id: String, _ kind: OneThing.Kind, _ name: String, mid: String, _ accent: OneThing.Accent,
                            _ target: OneThing.Target, done: OneThingDone? = nil, urgency: Int,
                            _ length: KnownLengths.Length) -> Fit
    {
        Fit(thing: OneThing(id: id, kind: kind, big: name, mid: mid, midKeyword: nil, small: "", accent: accent,
                            done: done, isPrivate: false, target: target, urgency: urgency),
            name: name, length: length)
    }

    /// Whether Home may say this name.
    private static func plain(_ name: String, _ engine: ActionEngine) -> Bool {
        !name.isEmpty && !TrackedKind.saysMoneyOrBody(name)
            && !AppSummaryLines.shown(name, in: engine.store, classes: engine.classes).isPrivate
    }

    private static func workoutFit(_ engine: ActionEngine, _ plan: ObjectRecord?, _ now: Date, _ calendar: Calendar,
                                   _ lengths: KnownLengths) -> Fit?
    {
        let ledger = TrainingLedger(store: engine.store, classes: engine.classes)
        guard let plan, ledger.finishedWorkouts(on: now, calendar: calendar).isEmpty,
              let routine = ledger.dueToday(in: plan, now: now, calendar: calendar),
              ledger.restDay(plan: plan, now: now, calendar: calendar) == nil,
              ObjectPrivacy.shownLabel(of: routine, in: engine.store, classes: engine.classes) == nil,
              plain(routine.title, engine), let length = lengths.length(ofWorkout: routine) else { return nil }
        let opener = routine.orderedChildren.first { !$0.isDeleted }
            .flatMap { engine.store.linkedClass("exercise", of: $0)?.name }
        return fit("training", .training, routine.title, mid: opener.flatMap { plain($0, engine) ? "\($0) first" : nil }
            ?? "", .app(.training), .object(routine.id), urgency: 1, length)
    }

    private static func shopFit(_ engine: ActionEngine, _ lengths: KnownLengths) -> Fit? {
        let open = Groceries(store: engine.store, classes: engine.classes).shoppingOrder().count
        guard open > 0, let length = lengths.shop() else { return nil }
        return fit("groceries", .groceries, "Groceries", mid: "\(open) to get", .app(.kitchen), .room(.kitchen),
                   urgency: 3, length)
    }

    /// Today's dinner from an hour and a half before its time, with nothing left to get.
    private static func dinnerFit(_ engine: ActionEngine, _ now: Date, _ calendar: Calendar,
                                  _ lengths: KnownLengths) -> Fit?
    {
        guard let dinner = dinner(engine, now, calendar), !dinner.isPrivate, plain(dinner.big, engine),
              dinner.startsAt.map({ $0.timeIntervalSince(now) <= 90 * 60 }) ?? true,
              case let .object(id) = dinner.target, let recipe = engine.store.object(id: id),
              Groceries(store: engine.store, classes: engine.classes).toBuy(for: id) == 0,
              let length = lengths.length(ofRecipe: recipe) else { return nil }
        return fit(dinner.id, .meal, dinner.big, mid: "Everything is here", .app(.kitchen), .object(id),
                   done: dinner.done, urgency: 0, length)
    }

    private static func taskFits(_ engine: ActionEngine, _ now: Date, _ calendar: Calendar,
                                 _ lengths: KnownLengths) -> [Fit]
    {
        let store = engine.store, classes = engine.classes
        guard let taskClass = classes[.task] else { return [] }
        let end = TesseraDay(calendar: calendar).end(of: now)
        var said: Set<String> = []
        return store.objects(of: taskClass).sorted { $0.createdAt < $1.createdAt }.compactMap { task in
            guard !task.isDeleted, store.value("isDone", of: task) != .bool(true),
                  !store.linkedObjects("about", of: task).contains(where: { $0.classDef?.id == classes[.recipe]?.id }),
                  // One with a time or a day still ahead waits for it.
                  store.value("startsAt", of: task)?.dateValue.map({ $0 <= now }) ?? true,
                  store.value("due", of: task)?.dateValue.map({ $0 < end }) ?? true else { return nil }
            let name = taskName(task, engine: engine)
            guard !name.isPrivate, let length = lengths.length(ofTask: task),
                  said.insert(name.text.lowercased()).inserted else { return nil }
            return fit("task-\(task.id)", .task, name.text, mid: "", .ink, .object(task.id), done: .task(task.id),
                       urgency: 2, length)
        }
    }

    private static func routineFits(_ engine: ActionEngine, _ plan: ObjectRecord?, _ now: Date,
                                    _ calendar: Calendar) -> [Fit]
    {
        let store = engine.store, classes = engine.classes
        let ledger = TrainingLedger(store: store, classes: classes)
        let rests = RestBook(store: store, classes: classes), steps = RoutineSteps(store: store, classes: classes)
        let planned = Set((classes[.plan].map { store.objects(of: $0) } ?? [])
            .flatMap { store.linkedObjects("routines", of: $0).map(\.id) })
        return RoutineHistories(store: store, classes: classes).all(now: now, calendar: calendar)
            .compactMap { id, history -> Fit? in
                // A plan's routine is a workout, which has its own place above.
                guard history.doneToday == nil, !planned.contains(id), let routine = store.object(id: id),
                      ObjectPrivacy.shownLabel(of: routine, in: store, classes: classes) == nil,
                      plain(routine.title, engine), let length = KnownLengths.length(of: history),
                      ledger.isDueToday(routine, plan: plan, now: now, calendar: calendar),
                      rests.pause(of: id, on: now, calendar: calendar) == nil else { return nil }
                let count = steps.steps(of: routine).count
                return fit("routine-\(id)", .routine, routine.title,
                           mid: count > 1 ? "\(word(count).capitalized) steps" : "", .app(.routines), .room(.routines),
                           urgency: 4, length)
            }
    }
}
