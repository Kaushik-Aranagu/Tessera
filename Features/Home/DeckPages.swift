import SwiftUI
import TesseraCore

// Sheet 284 for the Deck: what each door's Page (level 1) and each lift's item page (level 2) say. Read once per
// revision from the same sources as the landing (TrainingLedger, the plan, the wall); nothing here draws. Private
// workouts read only "Private workout"; a private word never reaches a row.

/// One door's page: the second line of its Door title and its rows in rank order.
struct DeckDoorPage: Equatable {
    var line: String
    var rows: [LevelRow]
}

/// A lift's item page: its title and one line, its three facts and its sets.
struct DeckItem: Equatable {
    var title: String
    var line: String
    var facts: [ItemFact]
    var sets: SetsBody
    /// The foot's object for Start: "set 1, 185 lb".
    var start = ""
}

/// Every door page and lift page of the Deck.
struct DeckPages: Equatable {
    var doors: [String: DeckDoorPage] = [:]
    /// Keyed by the lift's target id ("x:<uuid>"): a row id with its "#..." suffix cut.
    var items: [String: DeckItem] = [:]

    /// The key a row id looks its lift up by. A best is the lift it belongs to, so a lift has one page whichever door
    /// opened it.
    static func itemKey(_ rowID: String) -> String {
        let key = String(rowID.prefix { $0 != "#" })
        return key.hasPrefix("best:") ? "x:\(key.dropFirst("best:".count))" : key
    }

    /// The row ids that open the rest of a list ("more:library", "more:bests"): the old page, not an item.
    static func moreID(_ door: String) -> String {
        "more:\(door)"
    }

    static func isMore(_ id: String) -> Bool {
        id.hasPrefix("more:")
    }
}

// MARK: - The sets of a lift (pure)

enum DeckSets {
    /// A set as stored: kilograms and reps.
    struct Entry: Equatable {
        var weight: Double
        var reps: Double
    }

    /// The warm-up: no warm-up sets are logged (they are not history), so the page shows the usual one from the
    /// opening weight, half of it for 10, rounded to 2.5 kg. A seam: Core has no warm-up prescription yet.
    static let ramp: [(share: Double, reps: Int)] = [(0.5, 10)]
    static let rampFrom = 40.0

    static func rounded(_ kilograms: Double) -> Double {
        (kilograms / 2.5).rounded() * 2.5
    }

    /// "80" and "kg", or "Body" for a bodyweight set.
    static func weightText(_ kilograms: Double) -> (number: String, unit: String) {
        kilograms <= 0 ? ("Body", "") : (Format.shown(kilograms), Format.unit.symbol)
    }

    static func repsText(_ reps: Double) -> String {
        String(Int(reps.rounded()))
    }

    /// Warm-up and working sets: the sets logged today are done, the first one still to do is next. A working set
    /// shows what last time did at that place (else the opening weight); `planned` working sets at most six. When
    /// tonight opens at another weight than last time (`tonight`), every set still to do is at that weight, as the
    /// workout itself does it, and set 1 has its reps.
    static func lines(last: [Entry], today: [Entry], planned: Int, tonight: Entry? = nil) -> [SetLine] {
        let working = min(max(planned, today.count, 1), 6)
        let last = opened(last, at: today.isEmpty ? tonight : nil)
        guard let open = last.first ?? today.first else { return [] }
        var out: [SetLine] = []
        if open.weight >= rampFrom {
            for (index, part) in ramp.enumerated() {
                let text = weightText(rounded(open.weight * part.share))
                out.append(SetLine(id: "warm\(index)", label: "Warm-up", weight: text.number, unit: text.unit,
                                   reps: "\(part.reps)", state: today.isEmpty ? .todo : .done))
            }
        }
        for index in 0 ..< working {
            let logged = today.indices.contains(index) ? today[index] : nil
            let prescribed = last.indices.contains(index) ? last[index] : open
            let set = logged ?? prescribed
            let text = weightText(set.weight)
            out.append(SetLine(id: "set\(index)", label: "Set \(index + 1)", weight: text.number, unit: text.unit,
                               reps: repsText(set.reps), state: logged == nil ? .todo : .done))
        }
        if let next = out.firstIndex(where: { $0.state == .todo }) {
            out[next].state = .next
        }
        return out
    }

    /// Last time's sets as tonight does them.
    private static func opened(_ last: [Entry], at tonight: Entry?) -> [Entry] {
        guard let tonight, abs(tonight.weight - (last.first?.weight ?? -1)) > 0.01 else { return last }
        return [tonight] + last.dropFirst().map { Entry(weight: tonight.weight, reps: $0.reps) }
    }

    /// "180 lb, 4 sets of 5": the last session. Reps that differ are listed: "180 lb, 5, 5, 5 and 4". Different
    /// weights are listed set by set.
    static func lastTime(_ sets: [Entry]) -> String {
        guard let first = sets.first else { return "" }
        func load(_ kilograms: Double) -> String {
            let text = weightText(kilograms)
            return text.unit.isEmpty ? text.number : "\(text.number) \(text.unit)"
        }
        func said(_ group: [Entry]) -> String {
            guard let head = group.first else { return "" }
            if group.allSatisfy({ $0.reps == head.reps }) {
                return "\(load(head.weight)), \(group.count) \(group.count == 1 ? "set" : "sets") of \(repsText(head.reps))"
            }
            let reps = group.map { repsText($0.reps) }
            return "\(load(head.weight)), " + reps.dropLast().joined(separator: ", ") + " and " + (reps.last ?? "")
        }
        // Runs of one weight are said together; a change of weight starts a new part after a semicolon.
        var groups: [[Entry]] = []
        for set in sets {
            if let last = groups.last?.last, last.weight == set.weight {
                groups[groups.count - 1].append(set)
            } else {
                groups.append([set])
            }
        }
        return groups.map(said).joined(separator: "; ")
    }

    /// The foot's object for a lift: "set 1, 185 lb" (the first working set).
    static func startObject(_ lines: [SetLine]) -> String {
        guard let set = lines.first(where: { $0.label == "Set 1" }) ?? lines.first else { return "" }
        return "set 1, " + (set.unit.isEmpty ? set.weight : "\(set.weight) \(set.unit)")
    }

    /// "first lift", "second lift", ... "lift 7".
    static func ordinal(_ index: Int) -> String {
        let words = ["first", "second", "third", "fourth", "fifth", "sixth"]
        return words.indices.contains(index) ? "\(words[index]) lift" : "lift \(index + 1)"
    }

    /// "three days ago", "a week ago", "three weeks ago"; nil from a month on (the date reads instead).
    static func ago(_ date: Date, now: Date, calendar: Calendar) -> String? {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        let words = ["zero", "one", "two", "three", "four", "five", "six"]
        switch days {
        case ...0: return "today"
        case 1: return "yesterday"
        case 2 ..< 7: return "\(words[days]) days ago"
        case 7 ..< 14: return "a week ago"
        case 14 ..< 30: return "\(words[min(days / 7, 4)]) weeks ago"
        default: return nil
        }
    }
}

// MARK: - Loading

@MainActor
extension DeckPages {
    private struct Lift {
        let exercise: ClassDef
        let sessions: [TrainingLedger.Session]
        let best: TrainingLedger.LoggedSet?

        var last: Date {
            sessions.first?.date ?? .distantPast
        }
    }

    /// Today: the source workout, its rows, the sets each lift plans, and where each lift sits ("Push A, first lift").
    private struct TodayPage {
        var rows: [LevelRow] = []
        var planned: [UUID: Int] = [:]
        var position: [UUID: String] = [:]
        /// What each lift opens at tonight, where it has a weight.
        var opens: [UUID: DeckSets.Entry] = [:]
    }

    /// The workout or routine the Today page is about.
    static func todaySource(model: AppModel, now: Date) -> ObjectRecord? {
        model.session?.workout ?? model.tonightWorkout(around: now)
            ?? model.triedRoutine() ?? model.todaysRoutine(now: now) ?? model.finishedToday(now: now).first?.workout
    }

    /// The days of the This week page, Monday first; a row's id is "week#" and its place here.
    static func weekDays(model: AppModel, now: Date, calendar: Calendar) -> [WeekDay] {
        let plan = model.plan
        let perWeek = NowPage.sessionsPerWeek(model: model, plan: plan) ?? 0
        return model.ledger.week(containing: now, plan: plan, now: now,
                                 sessionsPerWeek: perWeek > 0 ? perWeek : nil, calendar: calendar)
    }

    /// Today's source (the workout running, tonight's, the routine, or the one finished today). A private workout is
    /// one row and nothing else.
    private static func today(model: AppModel, wall: TrainingWallFacts, now: Date, calendar: Calendar) -> TodayPage {
        let store = model.store
        let source = todaySource(model: model, now: now)
        var page = TodayPage()
        let name = source.map { ObjectPrivacy.routineTitle($0.title, in: store) } ?? ""
        if name == ObjectPrivacy.routineLabel {
            page.rows = [LevelRow(id: "page#private", title: name, isPrivate: true)]
            return page
        }
        for (index, slot) in (source?.orderedChildren.filter { !$0.isDeleted } ?? []).enumerated() {
            guard let exercise = store.linkedClass("exercise", of: slot),
                  !ObjectPrivacy.isPrivateWord(exercise.name, in: store) else { continue }
            let count = max(Int(store.number("targetSets", of: slot) ?? 3), 1)
            page.planned[exercise.id] = count
            page.position[exercise.id] = "\(name), \(DeckSets.ordinal(index))"
            if let weight = wall.opening(exercise.id),
               let lift = wall.tonight.first(where: { $0.exercise == exercise.id })
            {
                page.opens[exercise.id] = DeckSets.Entry(weight: weight, reps: Double(lift.reps))
            }
            let sessions = model.ledger.sessions(of: exercise)
            let logged = sessions.first.flatMap { calendar.isDate($0.date, inSameDayAs: now) ? $0 : nil }
            let before = sessions.first { !calendar.isDate($0.date, inSameDayAs: now) }?.sets.first
                ?? logged?.sets.first
            // Tonight's own weight, with last time's reps where he has done it before.
            let open = page.opens[exercise.id].map { DeckSets.Entry(weight: $0.weight, reps: before?.reps ?? $0.reps) }
                ?? before.map { DeckSets.Entry(weight: $0.weight, reps: $0.reps) }
            let text = DeckSets.weightText(open?.weight ?? 0)
            let doneCount = logged?.sets.count ?? 0
            var sub = open.map { "\(count) sets of \(DeckSets.repsText($0.reps))" } ?? "\(count) sets"
            if doneCount > 0, doneCount < count {
                sub = "\(doneCount) of \(count) sets"
            }
            page.rows.append(LevelRow(
                id: "\(TrainingWallTarget.exercise(exercise.id).id)#t\(index)", title: exercise.name,
                value: open == nil ? "" : text.number, unit: open == nil ? "" : text.unit, sub: sub,
                state: doneCount >= count ? .done : .none
            ))
        }
        return page
    }

    /// "Push A, chest and triceps, 45 min": the workout, the two muscles with the most sets and the time it takes. Nil
    /// on
    /// a day with nothing to start, and for a private workout, which never names a muscle.
    static func todayLine(_ day: TrainingDay, muscles: [String]) -> String? {
        guard case let .ready(name, minutes, _) = day, name != ObjectPrivacy.routineLabel else { return nil }
        return [name, MuscleSummary.sentence(muscles), "\(minutes) min"].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// The muscles a workout or a routine works most, by sets; none for a private one. (Core's
    /// `MuscleSummary.topWords` counts a routine's slots; this also counts the sets a scheduled workout plans.)
    static func muscles(_ source: ObjectRecord?, store: ObjectStore, limit: Int = 3) -> [String] {
        guard let source, ObjectPrivacy.routineTitle(source.title, in: store) != ObjectPrivacy.routineLabel
        else { return [] }
        let routine = MuscleSummary.topWords(of: source, store: store, limit: limit)
        guard routine.isEmpty else { return routine }
        var sets: [String: Double] = [:]
        for entry in source.orderedChildren where !entry.isDeleted {
            guard let exercise = store.linkedClass("exercise", of: entry),
                  !ObjectPrivacy.isPrivateWord(exercise.name, in: store) else { continue }
            for muscle in store.linkedObjects("primaryMuscles", ofClass: exercise) {
                sets[MuscleSummary.word(for: muscle.title), default: 0] += store.number("targetSets", of: entry) ?? 3
            }
        }
        // The order they were first met decides a tie the same way every time.
        return sets.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(limit).map(\.key)
    }

    /// What Tess says about today when he touches her on the landing or on Today: a lift he has never done, a weight
    /// the plan raised, how a finished workout went, else the day in a line. Nothing for a private workout.
    static func tessLine(model: AppModel, wall: TrainingWallFacts, now: Date) -> String? {
        let store = model.store
        guard let source = todaySource(model: model, now: now) else { return wall.brief?.text }
        guard ObjectPrivacy.routineTitle(source.title, in: store) != ObjectPrivacy.routineLabel else { return nil }
        guard case .ready = wall.day, let first = source.orderedChildren.first(where: { !$0.isDeleted }),
              let exercise = store.linkedClass("exercise", of: first),
              !ObjectPrivacy.isPrivateWord(exercise.name, in: store) else { return wall.brief?.text }
        if model.ledger.sessions(of: exercise).first?.sets.first == nil {
            return TrainingPage.firstTimeLine(exercise, store: store)
        }
        if model.tonightWorkout(around: now) != nil {
            let prefill = model.ledger.prefill(for: first)
            if prefill.source == .target, let weight = prefill.weight, weight > 0 {
                return "\(exercise.name) is ready for \(Format.mass(weight)) today"
            }
        }
        return wall.brief?.text
    }

    /// This week, Monday first: only the days with something on them, a workout done or one planned. Today's row is
    /// titled "Today"; a done day says its minutes, a planned day "Plan". Never "missed".
    private static func week(model: AppModel, now: Date, calendar: Calendar) -> DeckDoorPage {
        let store = model.store
        let days = weekDays(model: model, now: now, calendar: calendar)
        var rows: [LevelRow] = []
        var done = 0
        var planned = 0
        for (index, day) in days.enumerated() {
            let isToday = calendar.isDate(day.day, inSameDayAs: now)
            let weekday = calendar.weekdaySymbols[calendar.component(.weekday, from: day.day) - 1]
            let title = isToday ? "Today" : weekday
            let id = "week#\(index)"
            if let first = day.done.first {
                done += 1
                let name = ObjectPrivacy.routineTitle(first.title, in: store)
                let minutes = first.duration.map { Int(($0 / 60).rounded()) } ?? 0
                rows.append(LevelRow(id: id, title: title, value: minutes > 0 ? "\(minutes)" : "",
                                     unit: minutes > 0 ? "min" : "", sub: "\(name), done", state: .done,
                                     isPrivate: name == ObjectPrivacy.routineLabel))
            } else if let routine = day.planned, !day.isRest {
                planned += 1
                let name = ObjectPrivacy.routineTitle(routine.title, in: store)
                rows.append(LevelRow(id: id, title: title, value: isToday ? "" : "Plan", sub: name,
                                     isPrivate: name == ObjectPrivacy.routineLabel))
            }
        }
        return DeckDoorPage(line: "\(done) of \(done + planned) done", rows: rows)
    }

    /// Muscles: this week's sets, the ones the week leaves short first, then the most worked. The value is what is
    /// done; the line under it says what the plan still brings and when.
    static func muscles(_ week: MuscleWeek, now: Date, calendar: Calendar) -> DeckDoorPage {
        let short = week.short.count
        return DeckDoorPage(
            line: short == 0 ? "The week covers them all" : "\(short) \(short == 1 ? "is" : "are") light this week",
            rows: week.rows.map { row in
                LevelRow(id: "muscle#\(row.id)", title: row.id.prefix(1).uppercased() + row.id.dropFirst(),
                         value: TrainingSentences.sets(row.done), unit: row.done == 1 ? "set" : "sets",
                         sub: TrainingSentences.ahead(row, now: now, calendar: calendar))
            }
        )
    }

    /// Library: the workouts of every plan, their lifts as the sub and their usual minutes as the value; a private
    /// one is "Private workout". Nil when no routine exists (the caller keeps the lift list).
    private static func workouts(model: AppModel, wall _: TrainingWallFacts) -> DeckDoorPage? {
        let store = model.store
        var seen: Swift.Set<UUID> = []
        let routines = model.objects(of: .plan).flatMap { store.linkedObjects("routines", of: $0) }
            .filter { !$0.isDeleted && seen.insert($0.id).inserted }
        guard !routines.isEmpty else { return nil }
        let rows: [LevelRow] = routines.map { routine in
            let id = TrainingWallTarget.routine(routine.id).id
            let title = ObjectPrivacy.routineTitle(routine.title, in: store)
            guard title != ObjectPrivacy.routineLabel else {
                return LevelRow(id: id, title: title, sub: "Kept on the phone", isPrivate: true)
            }
            let slots = routine.orderedChildren.filter { !$0.isDeleted }
            let lifts = slots.compactMap { store.linkedClass("exercise", of: $0) }
                .filter { !ObjectPrivacy.isPrivateWord($0.name, in: store) }
                .prefix(4).map { TrainingWallFacts.lift($0.name) }
            let minutes = TrainingPage.estimatedMinutes(sets: NowPage.plannedSets(slots, store: store))
            return LevelRow(id: id, title: title, value: "\(minutes)", unit: "min", sub: lifts.joined(separator: ", "))
        }
        return DeckDoorPage(line: "\(rows.count) \(rows.count == 1 ? "workout" : "workouts")", rows: rows)
    }

    /// How a lift is going and, when it is stuck, the one thing to try: "Same best for 5 workouts, try 72.5 kg for 8".
    static func going(_ progress: LiftProgress) -> String {
        let said = TrainingSentences.progress(progress)
        return progress.idea.map { "\(said), \(TrainingSentences.idea($0, unit: Format.unit))" } ?? said
    }

    /// A lift's item page: facts and sets.
    private static func item(_ lift: Lift, today: TodayPage, progress: LiftProgress?, now: Date,
                             calendar: Calendar) -> DeckItem
    {
        let logged = lift.sessions.first.flatMap { calendar.isDate($0.date, inSameDayAs: now) ? $0 : nil }
        let before = lift.sessions.first { !calendar.isDate($0.date, inSameDayAs: now) }
        func sets(_ session: TrainingLedger.Session?) -> [DeckSets.Entry] {
            session?.sets.map { DeckSets.Entry(weight: $0.weight, reps: $0.reps) } ?? []
        }
        let count = today.planned[lift.exercise.id] ?? before?.sets.count ?? logged?.sets.count ?? 3
        let tonight = logged == nil ? today.opens[lift.exercise.id] : nil
        let lines = DeckSets.lines(last: sets(before), today: sets(logged), planned: count, tonight: tonight)
        func fact(_ kilograms: Double?, _ label: String) -> ItemFact {
            guard let kilograms else { return ItemFact(number: "\u{2014}", label: label) }
            let text = DeckSets.weightText(kilograms)
            return ItemFact(number: text.number, unit: text.unit, label: label)
        }
        let open = tonight?.weight ?? (before ?? logged)?.sets.first?.weight
        var best = fact(lift.best?.weight, "Best")
        best.isBest = lift.best != nil
        let estimate = lift.best.flatMap { $0.e1RM > 0 ? $0.e1RM.rounded() : nil }
        var third = fact(estimate, "Est. 1 rep")
        // With no added weight the reps are the lift: its best is a number of reps and there is nothing to estimate.
        if let progress, progress.measure == .reps {
            best = ItemFact(number: DeckSets.repsText(progress.best.value), unit: "reps", label: "Best", isBest: true)
            third = ItemFact(number: "\(progress.sessions)", label: progress.sessions == 1 ? "Workout" : "Workouts")
        }
        return DeckItem(
            title: lift.exercise.name,
            line: progress.map(going) ?? today.position[lift.exercise.id] ?? "",
            facts: [fact(open, today.planned[lift.exercise.id] == nil ? "Last" : "Today"),
                    best, third],
            sets: SetsBody(lines: lines, lastTime: DeckSets.lastTime(sets(before))),
            start: DeckSets.startObject(lines)
        )
    }

    static func load(model: AppModel, wall: TrainingWallFacts, now: Date = AppClock.now,
                     calendar: Calendar = .current) -> DeckPages
    {
        let store = model.store
        func day(_ date: Date) -> String {
            date.formatted(.dateTime.month(.abbreviated).day())
        }

        // Lifts with history, newest first; private words never reach a row.
        let lifts: [Lift] = ExerciseLibraryList.groups(model).flatMap(\.exercises).compactMap { exercise in
            guard !ObjectPrivacy.isPrivateWord(exercise.name, in: store) else { return nil }
            let sessions = model.ledger.sessions(of: exercise)
            guard !sessions.isEmpty else { return nil }
            return Lift(exercise: exercise, sessions: sessions, best: model.ledger.bestSet(of: exercise))
        }.sorted { $0.last > $1.last }

        let today = today(model: model, wall: wall, now: now, calendar: calendar)

        let progress = model.ledger.progress(of: lifts.map(\.exercise), now: now)

        // Bests: the newest bests first, every one in gold. A best from the last month says how long ago in words.
        let bests = lifts.compactMap { lift -> (Lift, TrainingLedger.LoggedSet, Date)? in
            guard let best = lift.best, best.weight > 0,
                  let when = lift.sessions.first(where: { $0.sets.contains { $0.id == best.id } })?.date
            else { return nil }
            return (lift, best, when)
        }.sorted { $0.2 > $1.2 }
        let bestRows = bests.map { lift, best, when in
            let text = DeckSets.weightText(best.weight)
            let reps = Int(best.reps.rounded())
            let whenText = DeckSets.ago(when, now: now, calendar: calendar) ?? day(when)
            return LevelRow(id: "best:\(lift.exercise.id.uuidString)#b", title: lift.exercise.name, value: text.number,
                            unit: text.unit, sub: "\(reps) \(reps == 1 ? "rep" : "reps"), \(whenText)", state: .best)
        }
        // A lift done without added weight has its best in reps, after the weights.
        let repBests = lifts.compactMap { lift -> (row: LevelRow, date: Date)? in
            guard let reading = progress[lift.exercise.id], reading.measure == .reps, reading.best.value > 0
            else { return nil }
            let when = DeckSets.ago(reading.best.date, now: now, calendar: calendar) ?? day(reading.best.date)
            let row = LevelRow(id: "best:\(lift.exercise.id.uuidString)#b", title: lift.exercise.name,
                               value: DeckSets.repsText(reading.best.value), unit: "reps", sub: "In one set, \(when)",
                               state: .best)
            return (row, reading.best.date)
        }.sorted { $0.date > $1.date }
        let allBests = bestRows + repBests.map(\.row)
        let monthStart = calendar.dateInterval(of: .month, for: now)?.start ?? now
        let fresh = (bests.map(\.2) + repBests.map(\.date)).filter { $0 >= monthStart }.count

        // Library: the workouts; the lift list when no routine exists yet.
        let library = workouts(model: model, wall: wall) ?? DeckDoorPage(
            line: wall.doors.first { $0.id == "library" }?.label ?? "Nothing logged yet",
            rows: lifts.map { lift in
                let best = lift.best.map { DeckSets.weightText($0.weight) }
                return LevelRow(id: "\(TrainingWallTarget.exercise(lift.exercise.id).id)#l",
                                title: lift.exercise.name, value: best?.number ?? "", unit: best?.unit ?? "",
                                sub: "Last \(day(lift.last))")
            }
        )

        // Plan: the routines, today's first (Core has no block, deload or goal facts yet).
        let routines = model.plan.map { store.linkedObjects("routines", of: $0) }?.filter { !$0.isDeleted } ?? []
        let planRows: [LevelRow] = routines.map { routine in
            let title = ObjectPrivacy.routineTitle(routine.title, in: store)
            guard title != ObjectPrivacy.routineLabel else {
                return LevelRow(id: TrainingWallTarget.routine(routine.id).id, title: title, isPrivate: true)
            }
            let slots = routine.orderedChildren.filter { !$0.isDeleted }
            let minutes = TrainingPage.estimatedMinutes(sets: NowPage.plannedSets(slots, store: store))
            return LevelRow(id: TrainingWallTarget.routine(routine.id).id, title: title, value: "\(minutes)",
                            unit: "min", sub: "\(slots.count) \(slots.count == 1 ? "lift" : "lifts")")
        }

        func line(_ id: String, _ fallback: String) -> String {
            let door = wall.doors.first { $0.id == id }
            return door?.label ?? door?.lines.first ?? fallback
        }
        var pages = DeckPages()
        pages.doors["today"] = DeckDoorPage(
            line: todayLine(wall.day, muscles: muscles(todaySource(model: model, now: now), store: store, limit: 2))
                ?? line("today", "Nothing planned today"),
            rows: today.rows
        )
        pages.doors["week"] = week(model: model, now: now, calendar: calendar)
        pages.doors["muscles"] = muscles(wall.muscles, now: now, calendar: calendar)
        pages.doors["library"] = library
        pages.doors["bests"] = DeckDoorPage(
            line: allBests.isEmpty ? "None yet" : (fresh == 0 ? "None new" : "\(fresh) new since \(day(monthStart))"),
            rows: allBests
        )
        pages.doors["plan"] = DeckDoorPage(line: line("plan", "No plan yet"), rows: planRows)
        for lift in lifts {
            pages.items[TrainingWallTarget.exercise(lift.exercise.id).id] = item(
                lift, today: today, progress: progress[lift.exercise.id], now: now, calendar: calendar
            )
        }
        return pages
    }
}
