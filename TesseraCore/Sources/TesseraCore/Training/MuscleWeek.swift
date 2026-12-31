import Foundation

/// One week by muscle: the sets done, and the sets the days still ahead bring. It answers "is anything being left
/// out?" while there is still time to change it, which a count of what is done can't.
public struct MuscleWeek: Equatable, Sendable {
    public struct Row: Identifiable, Equatable, Sendable {
        /// The plain word ("back", "shoulders"): `MuscleSummary.word`.
        public let id: String
        /// Sets done: 1 for a main muscle, half for a helping one.
        public let done: Double
        /// Sets the plan still brings this week, counted the same way.
        public let coming: Double
        public let low: Double
        public let high: Double
        /// He trains it on purpose: some exercise, done or planned, works it as a main muscle.
        public let isMain: Bool
        /// The next day that works it, when one is ahead.
        public let next: Date?

        public var total: Double {
            done + coming
        }

        /// Even with the days ahead, it ends the week under the low end of its range. Never said of a muscle that
        /// only helps (inner thighs in a squat): he didn't set out to train it.
        public var isShort: Bool {
            isMain && total < low
        }
    }

    /// The ones that end the week short first, by how much; then the rest by sets.
    public let rows: [Row]

    public init(rows: [Row] = []) {
        self.rows = rows
    }

    public var short: [Row] {
        rows.filter(\.isShort)
    }
}

@MainActor
public extension TrainingLedger {
    /// This week's sets by muscle, done and still coming. Private workouts and routines are left out. Only muscles he
    /// has trained this week or that his plan trains are listed: nothing is said about one he never chose.
    func muscleWeek(plan: ObjectRecord?, now: Date = .now, sessionsPerWeek: Int? = nil,
                    calendar: Calendar = .current) -> MuscleWeek
    {
        let day = TesseraDay(calendar: calendar)
        let interval = day.week(containing: now)
        let today = day.today(now)
        let isPrivate = TrainingStats(store: store, classes: classes).privateWorkouts().isPrivate
        var done: [String: Double] = [:], coming: [String: Double] = [:], next: [String: Date] = [:]
        var bands: [String: (low: Double, high: Double)] = [:]
        var mains: Set<String> = []
        var credits: [UUID: [String: Double]] = [:]

        /// What one set of an exercise gives each word. Lats and upper back are both "back", and one set is still one
        /// set of it, so a word takes the most any of its muscles gets, never the sum.
        func credit(_ exercise: ClassDef) -> [String: Double] {
            if let known = credits[exercise.id] {
                return known
            }
            var result: [String: Double] = [:]
            for (field, share) in [("primaryMuscles", 1.0), ("secondaryMuscles", 0.5)] {
                for muscle in store.linkedObjects(field, ofClass: exercise) {
                    let word = MuscleSummary.word(for: muscle.title)
                    result[word] = max(result[word] ?? 0, share)
                    if share == 1 {
                        mains.insert(word)
                    }
                    let low = store.number("weeklySetsMin", of: muscle) ?? TrainingStats.Volume.minTarget
                    let high = store.number("weeklySetsMax", of: muscle) ?? TrainingStats.Volume.maxTarget
                    let band = bands[word] ?? (low, high)
                    bands[word] = (min(band.low, low), max(band.high, high))
                }
            }
            credits[exercise.id] = result
            return result
        }

        // Sets of each exercise already done today, so a workout under way is not counted again as still coming.
        var loggedToday: [UUID: Int] = [:]
        for (classID, session) in index.allSessions where interval.contains(session.date) {
            guard !isPrivate(session.workout), let exercise = store.classDef(id: classID) else { continue }
            for (word, share) in credit(exercise) {
                done[word, default: 0] += Double(session.sets.count) * share
            }
            if day.day(of: session.date) == today {
                loggedToday[classID, default: 0] += session.sets.count
            }
        }

        func plans(_ routine: ObjectRecord, on date: Date?) {
            guard !routine.isDeleted,
                  ObjectPrivacy.routineTitle(routine.title, in: store) != ObjectPrivacy.routineLabel else { return }
            for slot in routine.orderedChildren where !slot.isDeleted {
                guard let exercise = store.linkedClass("exercise", of: slot) else { continue }
                var sets = max(Int(store.number("sets", of: slot) ?? 3), 0)
                if let date, date == today {
                    let logged = min(loggedToday[exercise.id] ?? 0, sets)
                    loggedToday[exercise.id, default: 0] -= logged
                    sets -= logged
                }
                for (word, share) in credit(exercise) {
                    guard let date else {
                        // In the plan, with no day left for it this week: listed at what it has.
                        coming[word, default: 0] += 0
                        continue
                    }
                    guard sets > 0 else { continue }
                    coming[word, default: 0] += Double(sets) * share
                    // Only a day that works it as a main muscle is worth naming.
                    if share == 1, next[word] == nil {
                        next[word] = date
                    }
                }
            }
        }
        let days = week(containing: now, plan: plan, now: now, sessionsPerWeek: sessionsPerWeek, calendar: calendar)
        for ahead in days where !ahead.isRest {
            if let routine = ahead.planned {
                plans(routine, on: ahead.day)
            }
        }
        for routine in plan.map({ store.linkedObjects("routines", of: $0) }) ?? [] {
            plans(routine, on: nil)
        }

        let rows = Set(done.keys).union(coming.keys).map { word in
            let band = bands[word] ?? (TrainingStats.Volume.minTarget, TrainingStats.Volume.maxTarget)
            return MuscleWeek.Row(id: word, done: done[word] ?? 0, coming: coming[word] ?? 0, low: band.low,
                                  high: band.high, isMain: mains.contains(word), next: next[word])
        }
        return MuscleWeek(rows: rows.sorted { lhs, rhs in
            if lhs.isShort != rhs.isShort {
                return lhs.isShort
            }
            let left = lhs.isShort ? lhs.low - lhs.total : lhs.total
            let right = rhs.isShort ? rhs.low - rhs.total : rhs.total
            return left != right ? left > right : MuscleSummary.rank(lhs.id) < MuscleSummary.rank(rhs.id)
        })
    }
}
