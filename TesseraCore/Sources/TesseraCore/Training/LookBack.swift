import Foundation

/// The last four weeks as one number, and how it compares when that is worth hearing. It only ever says "more": fewer
/// workouts than before is left unsaid.
public struct LookBack: Equatable, Sendable {
    public let workouts: Int
    public let sets: Int
    /// How many more than in the four weeks before; nil when it isn't more, or his history doesn't reach that far back.
    public let more: Int?

    static let days = 28

    public init(workouts: Int, sets: Int, more: Int?) {
        self.workouts = workouts
        self.sets = sets
        self.more = more
    }
}

@MainActor
public extension TrainingLedger {
    /// Finished workouts of the last 28 of his days, today included. Private ones are left out, as in every stat.
    func lookBack(now: Date = .now, calendar: Calendar = .current) -> LookBack {
        let stats = TrainingStats(store: store, classes: classes)
        let isPrivate = stats.privateWorkouts().isPrivate
        let today = TesseraDay(calendar: calendar).today(now)
        func count(from start: Int) -> (workouts: Int, sets: Int) {
            var found = (workouts: 0, sets: 0)
            for offset in start ..< start + LookBack.days {
                guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
                for summary in finishedWorkouts(onDay: day, calendar: calendar)
                    where summary.sets > 0 && !isPrivate(summary.workout)
                {
                    found.workouts += 1
                    found.sets += summary.sets
                }
            }
            return found
        }
        let latest = count(from: 0), before = count(from: LookBack.days)
        // With no workout before that window, "more than before" would only mean he was new.
        let edge = calendar.date(byAdding: .day, value: 1 - 2 * LookBack.days, to: today) ?? now
        let reachesBack = classes[.workout].map { store.objects(of: $0) }?.contains { workout in
            !workout.isDeleted && !isPrivate(workout)
                && (store.value("endedAt", of: workout)?.dateValue).map { $0 < edge } ?? false
        } ?? false
        let more = latest.workouts - before.workouts
        return LookBack(workouts: latest.workouts, sets: latest.sets, more: reachesBack && more > 0 ? more : nil)
    }
}
