import SwiftUI
import TesseraCore

/// What the Routines landing and its Browse rail know, read once from the store (Design 131 §2 Routines, 2c; build
/// sheet LR-n). A run is a finished workout made from a routine or a day it was tended (`RoutineHistories`); a routine
/// with no exercises shows too and is tended, not started. Names are masked at the source: a private
/// routine reads "Private routine" and its counts are left off.
struct RoutinesFront {
    /// The rose: dusk rose #D79AA6 in the dark, #A4505F in the light (131 table E). Cobalt and violet are Tess's.
    static let accent = Color(light: 0xA4505F, dark: 0xD79AA6)

    struct Usual: Equatable {
        let days: Int
        let startMinuteOfDay: Int
        /// Nil when nothing says how long it takes.
        let lengthMinutes: Int?
    }

    struct Item: Identifiable {
        let id: UUID
        let record: ObjectRecord
        /// "Private routine" when walled.
        let name: String
        let isPrivate: Bool
        let exercises: Int
        /// Nil before seven finished runs, and always for a private routine (no counts).
        let usual: Usual?
        let runsIn30: Int
        let lastRun: Date?
        /// When it finished today, if it did.
        let doneAt: Date?
        /// Days of the week it is pinned to in a fixed-days plan (1 Sunday to 7 Saturday).
        let weekdays: Set<Int>
        /// The Tessera days it ran on, all time (the woodland's growth and health, sheet 248). Kept on the phone.
        var runDays: Set<Date> = []
        /// Cadence "day": every day is due. Otherwise its fixed weekdays, or weekly on a rolling plan.
        var daily = false
        /// When it really happens and what it comes right after; nothing for a private routine.
        var pattern = RoutinePattern.none

        var place: RoutinePlace {
            RoutinePlace.of(startMinuteOfDay: usual?.startMinuteOfDay)
        }

        var line: String {
            if let doneAt {
                return RoutinesLandingWords.doneLine(name: name, at: doneAt)
            }
            if let usual {
                return RoutinesLandingWords.usualLine(name: name, days: usual.days,
                                                      startMinuteOfDay: usual.startMinuteOfDay,
                                                      lengthMinutes: usual.lengthMinutes)
            }
            // A private routine says nothing about what is in it.
            if isPrivate {
                return name
            }
            return RoutinesLandingWords.stepsLine(name: name, count: exercises, workout: true)
        }

        var railValue: String {
            guard !isPrivate else { return "" }
            return RoutinesLandingWords.railValue(days: usual?.days, startMinuteOfDay: usual?.startMinuteOfDay,
                                                  lengthMinutes: usual?.lengthMinutes, count: exercises, workout: true)
        }

        var spokenLine: String {
            if doneAt == nil, let usual {
                return RoutinesLandingWords.spokenLine(name: name, days: usual.days,
                                                       startMinuteOfDay: usual.startMinuteOfDay,
                                                       lengthMinutes: usual.lengthMinutes)
            }
            return line
        }
    }

    struct Running {
        /// The routine the live workout was made from, when it still exists.
        let routineID: UUID?
        let name: String
        let step: String
        let seconds: TimeInterval
    }

    let now: Date
    let items: [Item]
    let running: Running?
    /// The routine ids he usually runs today and has not run yet, in usual-start order.
    let todayIDs: [UUID]

    @MainActor
    init(model: AppModel, now: Date, calendar: Calendar = .current) {
        self.now = now
        let store = model.store
        // Core's one answer for what was done: workouts made from the routine and the days it was tended.
        let histories = RoutineHistories(store: store, classes: model.classes).all(now: now, calendar: calendar)
        let cutoff = now.addingTimeInterval(-30 * 86400)
        // Every routine shows: one with no exercises can't start as a workout, and is tended instead.
        let read = model.objects(of: .routine).map { routine in
            let label = LandingNames.shown(routine, in: store, classes: model.classes)
            let isPrivate = label != routine.title
            let history = histories[routine.id] ?? .none
            let usual = history.usual(now: now, calendar: calendar).map {
                Usual(days: $0.days, startMinuteOfDay: $0.minuteOfDay, lengthMinutes: $0.lengthMinutes)
            }
            return Item(
                id: routine.id,
                record: routine,
                name: isPrivate ? RoutinesLandingWords.privateName : routine.title,
                isPrivate: isPrivate,
                exercises: routine.orderedChildren.filter { !$0.isDeleted }.count,
                usual: isPrivate ? nil : usual,
                runsIn30: history.runs.count { $0.start >= cutoff },
                lastRun: history.runs.map(\.start).max(),
                doneAt: history.doneToday,
                weekdays: PlanSchedule.weekdays(of: routine, store: store),
                runDays: history.days,
                daily: store.value("cadence", of: routine)?.stringValue == "day"
            )
        }
        let patterns = RoutinePattern.all(histories.mapValues(\.runs),
                                          walled: Set(read.filter(\.isPrivate).map(\.id)), now: now, calendar: calendar)
        items = read.map { item in
            var item = item
            item.pattern = patterns[item.id] ?? .none
            return item
        }

        if let session = model.session, session.finishedAt == nil {
            let routine = store.linkedObjects("routine", of: session.workout).first
            let isPrivate = session.isPrivate
            running = Running(
                routineID: routine?.id,
                name: isPrivate ? RoutinesLandingWords.privateName : session.shownTitle,
                step: isPrivate ? RoutinesLandingWords.privateStep : (session.currentExercise?.name ?? "First set"),
                seconds: max(0, now.timeIntervalSince(session.lastTouchedAt))
            )
        } else {
            running = nil
        }

        todayIDs = Self.todayIDs(model: model, items: items, now: now, calendar: calendar)
    }

    // MARK: Today

    /// Core's one answer for what is due today (a routine in his plan only when the plan gives it to today), less
    /// what he has already run.
    @MainActor
    private static func todayIDs(model: AppModel, items: [Item], now: Date, calendar: Calendar) -> [UUID] {
        let ledger = TrainingLedger(store: model.store, classes: model.classes), plan = model.plan
        let left = items.filter {
            $0.doneAt == nil && ledger.isDueToday($0.record, plan: plan, now: now, calendar: calendar)
        }
        return left.sorted { ($0.usual?.startMinuteOfDay ?? 1440) < ($1.usual?.startMinuteOfDay ?? 1440) }.map(\.id)
    }

    // MARK: Order

    /// Next usual start after now first, then the most used (ties by the latest run). Routines that ran today follow
    /// the ones still to come.
    var ordered: [Item] {
        let minute = RoutinesLandingWords.minuteOfDay(now)
        func ahead(_ item: Item) -> Int? {
            guard item.doneAt == nil, let usual = item.usual else { return nil }
            return (usual.startMinuteOfDay - minute + 1440) % 1440
        }
        let withStart = items.filter { ahead($0) != nil }.sorted { (ahead($0) ?? 0) < (ahead($1) ?? 0) }
        let rest = items.filter { ahead($0) == nil }.sorted(by: Self.moreUsed)
        return withStart + rest
    }

    /// Up to three Start words for a quiet day: the most used in the last 30 days, ties by the latest run.
    var startWords: [Item] {
        Array(items.sorted(by: Self.moreUsed).prefix(3))
    }

    private static func moreUsed(_ lhs: Item, _ rhs: Item) -> Bool {
        if lhs.runsIn30 != rhs.runsIn30 {
            return lhs.runsIn30 > rhs.runsIn30
        }
        return (lhs.lastRun ?? .distantPast) > (rhs.lastRun ?? .distantPast)
    }

    /// The up to three lines under the top: the ordered routines, less the one that is running.
    var lines: [Item] {
        Array(ordered.filter { $0.id != running?.routineID }.prefix(3))
    }

    // MARK: Sentences

    var doneToday: Int {
        items.filter { $0.doneAt != nil }.count
    }

    var allDone: Bool {
        !items.isEmpty && running == nil && doneToday == items.count
    }

    var subtitle: String {
        RoutinesLandingWords.subtitle(total: items.count, doneToday: doneToday)
    }

    /// The word that carries the page's one accent underline (build sheet Q3 default).
    enum Underlined { case pickUp, firstStart, browse }

    var underlined: Underlined {
        if running != nil {
            return .pickUp
        }
        if !items.isEmpty, !allDone {
            return .firstStart
        }
        return .browse
    }

    func item(_ id: UUID) -> Item? {
        items.first { $0.id == id }
    }
}
