import Foundation

/// How one lift is going: the shape of its last sessions, and one thing to try when it has stopped moving.
///
/// A lift done without added weight is read by its reps, every other by its estimated max. Estimates wobble by a few
/// percent from day to day (test-retest error of a real one-rep max is about 4%), so one low day never says anything:
/// a lift is stuck only after several sessions without a new best. Facts only; the words are `TrainingSentences`'.
public struct LiftProgress: Equatable, Sendable {
    public enum Measure: Equatable, Sendable {
        /// Kilograms, estimated for one rep.
        case estimate
        /// Reps in one set, with no added weight.
        case reps
    }

    public enum Direction: Equatable, Sendable {
        /// Fewer than three sessions: too early to say.
        case new
        /// A new best in the last three sessions.
        case climbing
        /// No new best lately, and too soon to call it stuck.
        case steady
        /// Four sessions or more, over at least two weeks, without a new best.
        case stuck
        /// Not done for four weeks or more.
        case away(days: Int)
    }

    public struct Point: Equatable, Sendable {
        public let date: Date
        public let value: Double
    }

    /// One thing to try when a lift is stuck.
    public enum Idea: Equatable, Sendable {
        /// Take a tenth off and build back: a weight he can load, in kilograms, for this many reps.
        case lighter(weight: Double, reps: Int)
        /// No weight to take off: one more set.
        case anotherSet(sets: Int)
    }

    public let measure: Measure
    /// One point per session that can be read, oldest first, at most `limit`.
    public let points: [Point]
    /// Every session that can be read, not only the points.
    public let sessions: Int
    public let best: Point
    /// Sessions since the one that set the best.
    public let sinceBest: Int
    public let direction: Direction
    public let idea: Idea?

    static let stuckAfter = 4
    static let stuckDays = 14.0
    static let awayDays = 28
    /// A best has to be this much higher to count, so an estimate's rounding never reads as progress.
    static let margin = 0.005

    /// The direction of a run of values, oldest first, and where its best is. Pure.
    static func read(_ points: [Point], now: Date) -> (best: Int, direction: Direction)? {
        guard let first = points.first, let last = points.last else { return nil }
        var best = 0
        for index in points.indices.dropFirst() where points[index].value > points[best].value * (1 + margin) {
            best = index
        }
        let since = points.count - 1 - best
        let days = Int(now.timeIntervalSince(last.date) / 86400)
        let direction: Direction = if days >= awayDays {
            .away(days: days)
        } else if points.count < 3 {
            .new
        } else if since >= stuckAfter, last.date.timeIntervalSince(points[best].date) >= stuckDays * 86400 {
            .stuck
        } else if since < 3, points[best].value > first.value {
            .climbing
        } else {
            .steady
        }
        return (best, direction)
    }
}

@MainActor
public extension TrainingLedger {
    /// How a lift is going, or nil with nothing that can be read. Private workouts are left out, as in every stat.
    func progress(of exercise: ClassDef, now: Date = .now, limit: Int = 12) -> LiftProgress? {
        let isPrivate = TrainingStats(store: store, classes: classes).privateWorkouts().isPrivate
        return progress(of: exercise, isPrivate: isPrivate, now: now, limit: limit)
    }

    /// The same for every lift on a page, by exercise id: which workouts are private is worked out once for all.
    func progress(of exercises: [ClassDef], now: Date = .now, limit: Int = 12) -> [UUID: LiftProgress] {
        let isPrivate = TrainingStats(store: store, classes: classes).privateWorkouts().isPrivate
        var result: [UUID: LiftProgress] = [:]
        for exercise in exercises {
            result[exercise.id] = progress(of: exercise, isPrivate: isPrivate, now: now, limit: limit)
        }
        return result
    }

    private func progress(of exercise: ClassDef, isPrivate: (ObjectRecord) -> Bool, now: Date,
                          limit: Int) -> LiftProgress?
    {
        let sessions = sessions(of: exercise).filter { $0.date <= now && !isPrivate($0.workout) }
        // Any added weight in his history makes it a weighted lift: a pull-up with 10 kg is not read by its reps.
        let isWeighted = sessions.contains { $0.sets.contains { $0.weight > 0 } }
        func value(_ session: Session) -> Double? {
            isWeighted ? session.sets.filter { $0.isE1RMEligible && $0.weight > 0 }.map(\.e1RM).max()
                : session.sets.map(\.reps).max()
        }
        let points = sessions.reversed().compactMap { session in
            value(session).map { LiftProgress.Point(date: session.date, value: $0) }
        }
        guard let read = LiftProgress.read(points, now: now) else { return nil }
        return LiftProgress(
            measure: isWeighted ? .estimate : .reps, points: Array(points.suffix(max(limit, 1))),
            sessions: points.count, best: points[read.best], sinceBest: points.count - 1 - read.best,
            direction: read.direction,
            idea: read.direction == .stuck ? idea(for: exercise, isWeighted: isWeighted, last: sessions.first) : nil
        )
    }

    private func idea(for exercise: ClassDef, isWeighted: Bool, last: Session?) -> LiftProgress.Idea? {
        guard let last else { return nil }
        let more = LiftProgress.Idea.anotherSet(sets: last.sets.count + 1)
        guard isWeighted, let top = last.sets.map(\.weight).max() else { return more }
        let lighter = store.loadProfile(for: exercise).nearest(to: top * 0.9)
        guard lighter > 0, lighter < top - 0.001 else { return more }
        let slot = store.planSlot(for: exercise)
        let reps = slot.flatMap { store.number("repMax", of: $0) }
            ?? store.classValue("repMax", of: exercise)?.numericValue ?? 8
        return .lighter(weight: lighter, reps: Int(reps))
    }
}
