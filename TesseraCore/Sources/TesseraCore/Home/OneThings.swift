import Foundation

/// A birthday Home may say. Local only: it comes from the phone (Contacts later, never a service), is never stored by
/// Core, and appears in no backup, log, widget or Claude line (a test scans for the type). The host must never fill
/// these from the Calendar app's birthday calendar: calendar text stays out of everything but the Today screen.
public struct OneThingBirthday: Sendable {
    public let name: String
    public let month: Int
    public let day: Int
    /// The year born, when known, for "turns 60".
    public let year: Int?
    /// His own short line about it, shown as the small tier when it is plain.
    public let note: String?

    public init(name: String, month: Int, day: Int, year: Int? = nil, note: String? = nil) {
        self.name = name
        self.month = month
        self.day = day
        self.year = year
        self.note = note
    }
}

/// The weather for the one-thing space, as the host reads it (a sample until Apple weather is entitled).
public struct OneThingWeather: Sendable {
    public let degrees: Int
    public let summary: String
    public let isSample: Bool

    public init(degrees: Int, summary: String, isSample: Bool = true) {
        self.degrees = degrees
        self.summary = summary
        self.isSample = isSample
    }
}

/// What finishing a thing does, where one applies: only a task can be struck through.
public enum OneThingDone: Equatable, Sendable {
    case task(UUID)
}

/// One thing for Home's one-thing space (sheet 213): three tiers of words, a kind, an accent and, for a task, a done
/// action. Ranked on the phone, at most seven. No card: these are only strings and an accent. Private things read their
/// shown label; no money, health, body or calories; calendar text is not a source.
public struct OneThing: Equatable, Sendable, Identifiable {
    public enum Kind: String, CaseIterable, Sendable {
        case training, groceries, birthday, task, list, weather, routine
        /// Something of a kind he made himself, on or past its day.
        case made
        /// Tonight's dinner, a cook under way, or food that goes out today.
        case meal
        /// The day is over: what tomorrow starts with.
        case tomorrow
    }

    /// The room of a kind he made: its name for the header, and where a tap goes.
    public struct MadeRoom: Equatable, Sendable {
        /// `MadeRooms.Room.id`.
        public let id: UUID
        public let title: String
        /// A color role from `RoomKit.colorRoles`.
        public let color: String
    }

    public enum Target: Hashable, Sendable {
        case room(AppID)
        case object(UUID)
        case today
        case weather
        /// The room of a kind he made, by `MadeRooms.Room.id`.
        case madeRoom(UUID)
    }

    public enum Accent: Equatable, Sendable {
        case app(AppID)
        /// Ink: a task.
        case ink
        /// The rose family, never cobalt.
        case birthday
        /// The sky gradient: the weather.
        case sky
        /// The color role of the room of a kind he made.
        case made(String)
    }

    public let id: String
    public let kind: Kind
    /// Outfit 66 pt for a number or time, Figtree 36 pt for a word.
    public let big: String
    public let mid: String
    /// The app word inside `mid`, highlighted; nil for a plain or private one.
    public let midKeyword: String?
    public let small: String
    public let accent: Accent
    public let done: OneThingDone?
    public let isPrivate: Bool
    /// Where a tap goes: an app's room, one object, Today or the weather page.
    public let target: Target
    /// For `.made` only.
    public var madeRoom: MadeRoom?
    /// When it starts, for a thing with a time of its own; nil for the rest.
    public internal(set) var startsAt: Date?
    /// Lower is more important: minutes until it matters.
    let urgency: Int

    /// "Pack the charger, done." or "Private, done." for the one Undo line.
    public var undoLine: String? {
        done == nil ? nil : "\(isPrivate ? "Private" : big), done"
    }
}

@MainActor
public enum OneThings {
    public static let limit = 7

    /// The things for the space, most important first. After `daysAway` of three or more, one small thing leads.
    public static func ranked(engine: ActionEngine, facts: MosaicFacts, plan: ObjectRecord?,
                              routines: HomeSentence.RoutinesPart? = nil, birthdays: [OneThingBirthday] = [],
                              weather: OneThingWeather? = nil, unit: MassUnit = .kilograms,
                              daysAway: Int = 0, calendar: Calendar = .current,
                              limit: Int = OneThings.limit) -> [OneThing]
    {
        let now = facts.now
        var things: [OneThing] = []
        // What he is in the middle of says it for its room: the plan it came from doesn't say it again.
        let going = [going(engine, now, calendar), aside(engine, now, calendar)].compactMap(\.self)
        let said = Set(going.map(\.kind)), targets = Set(going.map(\.target))
        things += [training(engine, plan, now, unit, calendar), groceries(engine, now, calendar),
                   dinner(engine, now, calendar)].compactMap(\.self).filter { !said.contains($0.kind) }
        things += tasks(engine, now, calendar).filter { !targets.contains($0.target) }
        things += [list(engine, now, calendar)].compactMap(\.self).filter { !targets.contains($0.target) }
        // The workout from his plan is a routine too: it is one thing, not two.
        let planned = (going + things).first { $0.kind == .training }
        let next = routine(engine, routines, now, calendar).flatMap { next in
            planned.map { next.mid == $0.midKeyword || next.mid == $0.big } ?? false ? nil : next
        }
        things += [next, goesOut(engine, now, calendar),
                   OneThingMade.thing(engine: engine, now: now, calendar: calendar)].compactMap(\.self)
        things += going
        // The index counts entries sharing the same month and day, in the host's entry order, so adding or removing
        // someone with another date never shifts an id.
        var perDate: [String: Int] = [:]
        things += birthdays.compactMap { entry in
            let date = "\(entry.month)-\(entry.day)"
            let index = perDate[date, default: 0]
            perDate[date] = index + 1
            return birthday(entry, index: index, engine: engine, now: now, calendar: calendar)
        }
        if let weather {
            things.append(Self.weather(weather, facts: facts, calendar: calendar))
        }
        if let evening = evening(engine, after: things, facts: facts, calendar) {
            things.append(evening)
        }
        let kinds = OneThing.Kind.allCases
        var sorted = things.sorted { lhs, rhs in
            lhs.urgency != rhs.urgency ? lhs.urgency < rhs.urgency
                : (kinds.firstIndex(of: lhs.kind) ?? 0) < (kinds.firstIndex(of: rhs.kind) ?? 0)
        }
        let isPressing = sorted.first.map { thing in
            thing.urgency <= Matters.aside
                || thing.startsAt.map { $0.timeIntervalSince(now) <= Double(backWaits) * 60 } ?? false
        } ?? false
        if daysAway >= backAfter, !isPressing, let small = back(engine, plan: plan, now, calendar) {
            sorted.removeAll { $0.id == small.id }
            sorted.insert(small, at: 0)
        }
        return Array(sorted.prefix(max(0, min(limit, Self.limit))))
    }

    // MARK: Words

    private static let numbers = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
                                  "eleven", "twelve"]
    private static let ordinals = ["", "First", "Second", "Third", "Fourth", "Fifth", "Sixth", "Seventh"]

    static func word(_ number: Int) -> String {
        numbers.indices.contains(number) ? numbers[number] : "\(number)"
    }

    /// "today", "yesterday", "three days ago", "three weeks ago", "two months ago".
    static func ago(days: Int) -> String {
        switch days {
        case ..<1: "today"
        case 1: "yesterday"
        case 2 ... 13: "\(word(days)) days ago"
        case 14 ..< 60: "\(word(days / 7)) weeks ago"
        default: "\(word(min(days / 30, 12))) months ago"
        }
    }

    // MARK: Things

    private static func training(_ engine: ActionEngine, _ plan: ObjectRecord?, _ now: Date, _ unit: MassUnit,
                                 _ calendar: Calendar) -> OneThing?
    {
        let store = engine.store, classes = engine.classes
        let stats = TrainingStats(store: store, classes: classes)
        let facts = stats.landingFacts(plan: plan, now: now, calendar: calendar)
        guard let routine = facts.routine, !facts.isRestDay else { return nil }
        let planned = plan.flatMap { stats.ledger.week(containing: now, plan: $0, now: now, calendar: calendar) }?
            .first { $0.state == .today }?.planned
        let start = planned.flatMap { stats.usualStart(of: $0, on: now, calendar: calendar) }
        let name = facts.isPrivate ? ("Private", true) : AppSummaryLines.shown(routine, in: store, classes: classes)
        // The lift it opens with, and his best at it, for a plain routine only.
        var mid = name.0
        var small = ""
        if !name.1, let opener = facts.opener {
            let lift = AppSummaryLines.shown(opener.exercise, in: store, classes: classes)
            if !lift.isPrivate {
                mid += ", \(lift.text.lowercased()) first"
                if let exercise = store.allClasses().first(where: { $0.name == opener.exercise }),
                   let best = bestLine(
                       exercise,
                       name: lift.text,
                       stats: stats,
                       now: now,
                       unit: unit,
                       calendar: calendar
                   )
                {
                    small = best
                }
            }
        }
        var urgency = Matters.untimed
        if let start, start > now {
            urgency = Int(start.timeIntervalSince(now) / 60)
            // Close to it, how long he has says more than his best.
            let gap = gapLine(from: now, to: start, minutes: facts.minutes)
            small = name.1 || gap.isEmpty ? small : gap
        } else if let start {
            urgency = now.timeIntervalSince(start) < 2 * 3600 ? Matters.usualPassed : Matters.usualLongPassed
            // Half an hour past his time: the ten-minute version is still open.
            if !name.1, now.timeIntervalSince(start) >= 1800, let short = stats.ledger.shortWorkout(plan: plan, now: now, calendar: calendar),
               !TrackedKind.saysMoneyOrBody(short.name)
            {
                small = "Or \(short.name.prefix(1).lowercased() + short.name.dropFirst()), "
                    + "about \(HouseTime.minutes(short.minutes))"
            }
        }
        let ahead = start.flatMap { $0 > now ? $0 : nil }
        var thing = OneThing(
            id: "training",
            kind: .training,
            big: name.1 ? "Today" : (ahead.map { HouseTime.clock($0, calendar: calendar) } ?? "Today"),
            mid: mid,
            midKeyword: name.1 ? nil : name.0,
            small: small,
            accent: .app(.training),
            done: nil,
            isPrivate: name.1,
            target: planned.map { .object($0.id) } ?? .room(.training),
            urgency: urgency
        )
        thing.startsAt = ahead
        return thing
    }

    /// "Bench best 205 lb, three weeks ago": his heaviest estimated set and when it was.
    private static func bestLine(_ exercise: ClassDef, name: String, stats: TrainingStats, now: Date, unit: MassUnit,
                                 calendar: Calendar) -> String?
    {
        var best: (weight: Double, e1RM: Double, date: Date)?
        for session in stats.ledger.sessions(of: exercise) {
            for set in session.sets where set.isE1RMEligible && set.e1RM > (best?.e1RM ?? 0) {
                best = (set.weight, set.e1RM, session.date)
            }
        }
        guard let best else { return nil }
        let days = TesseraDay(calendar: calendar).calendar.dateComponents(
            [.day], from: TesseraDay(calendar: calendar).day(of: best.date),
            to: TesseraDay(calendar: calendar).day(of: now)
        ).day ?? 0
        let first = name.split(separator: " ").first.map(String.init) ?? name
        return "\(first) best \(unit.text(kilograms: best.weight)) \(unit.symbol), \(ago(days: days))"
    }

    private static func groceries(_ engine: ActionEngine, _ now: Date, _ calendar: Calendar) -> OneThing? {
        let store = engine.store, classes = engine.classes
        let groceries = Groceries(store: store, classes: classes)
        let open = groceries.shoppingOrder()
        guard !open.isEmpty else { return nil }
        let names = open.prefix(4).map { AppSummaryLines.shown($0.text, in: store, classes: classes).text == "Private"
            ? "Private item" : $0.text
        }
        // "For tacos tonight": a dish planned for today that these are for.
        var small = "From the groceries list"
        var gap = 600
        if let taskClass = classes[.task], let recipeClass = classes[.recipe] {
            let day = TesseraDay(calendar: calendar)
            let dated = store.objects(of: taskClass).compactMap { task -> (ObjectRecord, Date)? in
                guard !task.isDeleted, store.value("isDone", of: task) != .bool(true),
                      let when = store.value("startsAt", of: task)?.dateValue, day.isSameDay(when, now),
                      let recipe = store.linkedObjects("about", of: task).first(where: {
                          $0.classDef?.id == recipeClass.id
                      }) else { return nil }
                return (recipe, when)
            }
            if let next = dated.min(by: { $0.1 < $1.1 }) {
                let dish = AppSummaryLines.shown(next.0.title, in: store, classes: classes, of: next.0)
                let when = calendar.component(.hour, from: next.1) >= 16 ? "tonight" : "today"
                small = dish.1 ? "For a dish \(when)" : "For \(dish.text.lowercased()) \(when)"
                // Before the dish is started, not when: an hour is a shop.
                gap = max(0, Int(next.1.timeIntervalSince(now) / 60) - 60)
            }
        }
        return OneThing(
            id: "groceries",
            kind: .groceries,
            big: "\(open.count)",
            mid: "to get: " + names.joined(separator: ", "),
            midKeyword: "to get",
            small: small,
            accent: .app(.kitchen),
            done: nil,
            isPrivate: false,
            target: .room(.kitchen),
            urgency: gap
        )
    }

    /// A task's name as Home may say it. Money and body words count on their own here, with no amount beside them ("Pay
    /// rent"), and so does what it is about: its title often says the name of a bill, a private dish or a private
    /// thing.
    static func taskName(_ task: ObjectRecord, engine: ActionEngine) -> (text: String, isPrivate: Bool) {
        let store = engine.store, classes = engine.classes
        let isWalled = TrackedKind.saysMoneyOrBody(task.title)
            || store.linkedObjects("about", of: task).contains { about in
                PrivateKinds.holds(about)
                    || AppSummaryLines.shown(about.title, in: store, classes: classes, of: about).isPrivate
            }
        return isWalled ? ("Private", true) : AppSummaryLines.shown(task.title, in: store, classes: classes, of: task)
    }

    /// What is open for today or left from before, the soonest first. A thing with a time says how long until then and
    /// how long it takes; one that has waited three days offers two minutes of itself.
    private static func tasks(_ engine: ActionEngine, _ now: Date, _ calendar: Calendar) -> [OneThing] {
        let store = engine.store, classes = engine.classes
        guard let taskClass = classes[.task] else { return [] }
        let day = TesseraDay(calendar: calendar), today = day.day(of: now)
        let candidates = store.objects(of: taskClass).compactMap { task -> OneThing? in
            guard !task.isDeleted, store.value("isDone", of: task) != .bool(true) else { return nil }
            // A task about a recipe is a cook, which is not this thing.
            if store.linkedObjects("about", of: task).contains(where: { $0.classDef?.id == classes[.recipe]?.id }) {
                return nil
            }
            let start = store.value("startsAt", of: task)?.dateValue
            guard let when = start ?? store.value("due", of: task)?.dateValue else { return nil }
            // A day with no time is stored as its midnight, which his 4 am day would count as the day before.
            let clock = calendar.dateComponents([.hour, .minute], from: when)
            let isWholeDay = start == nil && clock == DateComponents(hour: 0, minute: 0)
            let on = isWholeDay ? when : day.day(of: when)
            let late = calendar.dateComponents([.day], from: on, to: today).day ?? 0
            guard late >= 0 else { return nil }
            let name = taskName(task, engine: engine)
            var mid = "Since \(TesseraDay.weekdayName(of: on, calendar: calendar))", small = ""
            var urgency = Matters.leftOver
            if late == 0 {
                let isAhead = when > now && !isWholeDay
                mid = isWholeDay ? "Due today" : "Today at \(HouseTime.clock(when, calendar: calendar))"
                small = isAhead ? gapLine(from: now, to: when,
                                          minutes: store.number("length", of: task).map { Int($0 / 60) }) : ""
                urgency = isWholeDay ? 300 : isAhead ? Int(when.timeIntervalSince(now) / 60)
                    : now.timeIntervalSince(when) < 3600 ? 0 : Matters.leftOver
            } else if late >= FirstStep.untouchedDays, !name.isPrivate {
                // The plain step would only say the name again.
                let step = FirstStep.step(for: task.title)
                small = step.hasPrefix("Spend 2 minutes") ? "Two minutes is a start" : step
            }
            var thing = OneThing(id: "task-\(task.id)", kind: .task, big: name.text, mid: mid, midKeyword: nil,
                                 small: small, accent: .ink, done: .task(task.id), isPrivate: name.isPrivate,
                                 target: .object(task.id), urgency: urgency)
            thing.startsAt = start.flatMap { $0 > now ? $0 : nil }
            return thing
        }
        return Array(candidates.sorted { ($0.urgency, $0.id) < ($1.urgency, $1.id) }.prefix(tasksShown))
    }

    private static func list(_ engine: ActionEngine, _ now: Date, _ calendar: Calendar) -> OneThing? {
        let facts = ListsLanding(engine: engine).facts(.init(now: now, calendar: calendar))
        // A list with nothing left asks nothing of him.
        guard let lead = facts.lead, lead.left > 0 else { return nil }
        let name = AppSummaryLines.shown(lead.name, in: engine.store, classes: engine.classes)
        let items = lead.nextItems.map { AppSummaryLines.shown($0, in: engine.store, classes: engine.classes).isPrivate
            ? "a private item" : $0
        }
        return OneThing(id: "list-\(lead.list)", kind: .list, big: "\(lead.left) left",
                        mid: name.text, midKeyword: name.1 ? nil : name.text,
                        small: name.1 || items.isEmpty ? "" : "Next up: " + items.prefix(3).joined(separator: ", "),
                        accent: .app(.lists), done: nil, isPrivate: name.1, target: .object(lead.list), urgency: 700)
    }

    private static func routine(_ engine: ActionEngine, _ part: HomeSentence.RoutinesPart?, _ now: Date,
                                _ calendar: Calendar) -> OneThing?
    {
        // The name and the time come from the same routine; with only a time handed in, the first line's name.
        guard let part, let next = part.nextUsualStart,
              let first = part.nextRoutine ?? part.facts.lines.first else { return nil }
        let name = AppSummaryLines.shown(
            part.nextRoutine ?? first.split(separator: ",").first.map(String.init) ?? first,
            in: engine.store,
            classes: engine.classes
        )
        let gap = Int(max(0, next.timeIntervalSince(now)) / 60)
        var thing = OneThing(id: "routine", kind: .routine, big: HouseTime.clock(next, calendar: calendar),
                             mid: name.text, midKeyword: name.1 ? nil : name.text, small: "",
                             accent: .app(.routines), done: nil, isPrivate: name.1, target: .room(.routines),
                             urgency: gap)
        thing.startsAt = next
        return thing
    }

    private static func birthday(_ birthday: OneThingBirthday, index: Int, engine: ActionEngine, now: Date,
                                 calendar: Calendar) -> OneThing?
    {
        let today = TesseraDay(calendar: calendar).day(of: now)
        let year = calendar.component(.year, from: today)
        guard let this = calendar.date(from: DateComponents(year: year, month: birthday.month, day: birthday.day)),
              let date = this >= today ? this : calendar.date(from: DateComponents(
                  year: year + 1,
                  month: birthday.month,
                  day: birthday.day
              )),
              let days = calendar.dateComponents([.day], from: today, to: date).day, days <= 14 else { return nil }
        let name = AppSummaryLines.shown(birthday.name, in: engine.store, classes: engine.classes)
        if name.1 {
            return nil
        }
        let big = days == 0 ? "Today" : days == 1 ? "Tomorrow" : TesseraDay.weekdayName(of: date, calendar: calendar)
        let age = birthday.year.map { calendar.component(.year, from: date) - $0 }
        let mid = age.map { "\(name.text) turns \($0)" } ?? "\(name.text)'s birthday"
        let note = birthday.note
            .flatMap { AppSummaryLines.shown($0, in: engine.store, classes: engine.classes).isPrivate
                ? nil : $0
            }
        let small = note ?? (days == 0 ? "Today" : days == 1 ? "One day" : "\(word(days).capitalized) days")
        return OneThing(
            // Month, day and the place in the list: nothing of the name, not even a hash.
            id: "birthday-\(birthday.month)-\(birthday.day)-\(index)",
            kind: .birthday,
            big: big,
            mid: mid,
            midKeyword: name.text,
            small: small,
            accent: .birthday,
            done: nil,
            isPrivate: false,
            target: .today,
            urgency: days * 1440
        )
    }

    private static func weather(_ weather: OneThingWeather, facts: MosaicFacts, calendar: Calendar) -> OneThing {
        let sun = if facts.now < facts.sunrise {
            "Sunrise at \(HouseTime.clock(facts.sunrise, calendar: calendar))"
        } else if facts.now < facts.sunset {
            "Sunset at \(HouseTime.clock(facts.sunset, calendar: calendar))"
        } else {
            "Sunset was at \(HouseTime.clock(facts.sunset, calendar: calendar))"
        }
        return OneThing(id: "weather", kind: .weather, big: "\(weather.degrees)°", mid: weather.summary,
                        midKeyword: nil, small: weather.isSample ? "\(sun). A sample until Apple weather" : sun,
                        accent: .sky, done: nil, isPrivate: false, target: .weather, urgency: 5000)
    }
}
