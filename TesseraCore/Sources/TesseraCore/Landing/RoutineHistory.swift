import Foundation

/// Every day a routine was done: the workouts made from it and the days it was tended without one (a Watch tree held,
/// its steps opened). Home, the Watch and the woodland read this one answer, so a tended Journal grows like a trained
/// Push day. It counts what was done and never what was not: there is no "missed" and no streak here.
public struct RoutineHistory: Equatable, Sendable {
    /// Oldest first, one per workout and one per tended day (a day with a workout keeps the workout only). A tended
    /// run starts and ends at the moment it was tended.
    public let runs: [RoutineRun]
    /// The Tessera days it was done on, all time.
    public let days: Set<Date>
    /// When it was last done today, if it was.
    public let doneToday: Date?
    /// Its steps' minutes added up; nil without any.
    public let stepMinutes: Int?

    public static let none = RoutineHistory(runs: [], days: [], doneToday: nil, stepMinutes: nil)

    /// When it was last done.
    public var lastDone: Date? {
        runs.last?.end
    }

    /// What it usually is: days in the last 30, the usual minute of the day, and the usual length when something says
    /// it (past workouts, else its steps' minutes). Nil before seven runs.
    public struct Usual: Equatable, Sendable {
        public let days: Int
        public let minuteOfDay: Int
        public let lengthMinutes: Int?
    }

    public func usual(now: Date, calendar: Calendar = .current) -> Usual? {
        guard let counts = RoutineUsual.counts(of: runs, calendar: calendar) else { return nil }
        let tessera = TesseraDay(calendar: calendar)
        let cutoff = calendar.date(byAdding: .day, value: -30, to: tessera.day(of: now)) ?? now
        return Usual(days: days.count { $0 > cutoff },
                     minuteOfDay: (TesseraDay.startHour * 60 + counts.startMinutes) % 1440,
                     lengthMinutes: counts.lengthMinutes > 0 ? counts.lengthMinutes : stepMinutes)
    }
}

/// Reads every routine's history in one pass over the workouts and the tended runs.
@MainActor
public struct RoutineHistories {
    public let store: ObjectStore
    public let classes: [SystemCatalog.Key: ClassDef]

    public init(store: ObjectStore, classes: [SystemCatalog.Key: ClassDef]) {
        self.store = store
        self.classes = classes
    }

    /// Every live routine by id, those never done and those with no exercises included.
    public func all(now: Date, calendar: Calendar = .current) -> [UUID: RoutineHistory] {
        let tessera = TesseraDay(calendar: calendar)
        var runs: [UUID: [RoutineRun]] = [:]
        var days: [UUID: Set<Date>] = [:]
        if let workoutClass = classes[.workout] {
            for workout in store.objects(of: workoutClass) where !workout.isDeleted {
                guard let routine = store.linkedObjects("routine", of: workout).first,
                      let start = store.value("startedAt", of: workout)?.dateValue,
                      let end = store.value("endedAt", of: workout)?.dateValue, end > start else { continue }
                runs[routine.id, default: []].append(RoutineRun(start: start, end: end))
                days[routine.id, default: []].insert(tessera.day(of: start))
            }
        }
        if let runClass = classes[.routineRun] {
            for run in store.objects(of: runClass) where !run.isDeleted {
                guard let routine = store.linkedObjects("routine", of: run).first,
                      let at = store.value("doneAt", of: run)?.dateValue
                      ?? store.value("day", of: run)?.dateValue else { continue }
                if days[routine.id, default: []].insert(tessera.day(of: at)).inserted {
                    runs[routine.id, default: []].append(.tended(at: at))
                }
            }
        }
        let today = tessera.day(of: now)
        let steps = RoutineSteps(store: store, classes: classes)
        var histories: [UUID: RoutineHistory] = [:]
        for routine in classes[.routine].map({ store.objects(of: $0) }) ?? [] where !routine.isDeleted {
            let own = (runs[routine.id] ?? []).sorted { $0.start < $1.start }
            let minutes = steps.totalMinutes(of: routine)
            histories[routine.id] = RoutineHistory(
                runs: own, days: days[routine.id] ?? [],
                // Only a run near now can be today's, so the calendar is not asked about the rest.
                doneToday: own.last {
                    abs($0.end.timeIntervalSince(now)) < 3 * 86400 && tessera.day(of: $0.end) == today
                }?.end,
                stepMinutes: minutes > 0 ? minutes : nil
            )
        }
        return histories
    }
}
