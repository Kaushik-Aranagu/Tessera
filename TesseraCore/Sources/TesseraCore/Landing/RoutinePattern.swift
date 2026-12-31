import Foundation

/// When a routine really happens, read from the days it was done: its moments over the last four weeks, the part of
/// the day it usually lands in, what it comes right after, and whether that has moved lately. It only looks at days it
/// was done. Nothing here counts or names a day it was not.
///
/// Why "right after" matters most: an event he already does ("after Journal") starts a habit better than an hour on a
/// clock, so the Watch looks for that event in his own days instead of asking him for one.
public struct RoutinePattern: Equatable, Sendable {
    /// One day it was done.
    public struct Moment: Equatable, Sendable, Identifiable {
        /// The Tessera day it belongs to.
        public let day: Date
        public let at: Date
        /// Minutes after the day turns over (04:00), so half past midnight sits after 11 pm.
        public let minute: Int
        /// The routine it came right after that day, if any.
        public let after: UUID?

        public var id: Date {
            day
        }
    }

    /// The routine this one usually comes right after.
    public struct Follows: Equatable, Sendable {
        public let routine: UUID
        /// It came right after it on `times` of its last `of` days.
        public let times: Int
        public let of: Int
    }

    /// The last 28 days' moments, oldest first, one a day.
    public let moments: [Moment]
    /// Where it usually lands, in minutes after the day turns over, to five minutes. Nil before seven runs.
    public let window: ClosedRange<Int>?
    public let follows: Follows?
    /// Minutes later (or earlier, below 0) its last seven days ran than the days before; nil when it has not moved.
    public let shift: Int?

    public static let none = RoutinePattern(moments: [], window: nil, follows: nil, shift: nil)

    /// How many days back it looks.
    public static let span = 28
    /// "Right after": it starts within this long of the other one's end.
    public static let gapMinutes = 60
    /// Days needed before it says what a routine follows.
    public static let followsNeeded = 5
    /// A smaller move than this is not worth saying.
    public static let shiftMinutes = 20

    /// The clock minute (0 to 1439) of a minute counted from the day's turn.
    public static func clockMinute(_ minute: Int) -> Int {
        (TesseraDay.startHour * 60 + minute) % 1440
    }

    /// Every routine's pattern. A walled routine is left out before anything is compared, so it has no pattern and is
    /// never what another one follows.
    public static func all(_ runs: [UUID: [RoutineRun]], walled: Set<UUID> = [], now: Date,
                           calendar: Calendar = .current) -> [UUID: RoutinePattern]
    {
        let tessera = TesseraDay(calendar: calendar)
        let first = calendar.date(byAdding: .day, value: -(span - 1), to: tessera.day(of: now)) ?? now
        // The first run of each day, by day.
        var days: [Date: [(routine: UUID, run: RoutineRun)]] = [:]
        for (routine, own) in runs where !walled.contains(routine) {
            var seen: Set<Date> = []
            for run in own.sorted(by: { $0.start < $1.start }) where run.start <= now {
                let day = tessera.day(of: run.start)
                guard day >= first, seen.insert(day).inserted else { continue }
                days[day, default: []].append((routine, run))
            }
        }
        var moments: [UUID: [Moment]] = [:]
        for (day, entries) in days.sorted(by: { $0.key < $1.key }) {
            for entry in entries {
                moments[entry.routine, default: []].append(Moment(
                    day: day, at: entry.run.start,
                    minute: minute(of: entry.run.start, tessera),
                    after: before(entry, in: entries)
                ))
            }
        }
        var patterns: [UUID: RoutinePattern] = [:]
        for routine in runs.keys {
            let own = moments[routine] ?? []
            patterns[routine] = RoutinePattern(moments: own, window: window(of: own.map(\.minute)),
                                               follows: follows(own), shift: shift(of: own.map(\.minute)))
        }
        return patterns
    }

    // MARK: Parts

    static func minute(of date: Date, _ tessera: TesseraDay) -> Int {
        let parts = tessera.calendar.dateComponents([.hour, .minute], from: date)
        return ((parts.hour ?? 0) * 60 + (parts.minute ?? 0) - tessera.startHour * 60 + 1440) % 1440
    }

    /// The one that ended last before this one started, if that was within the hour. Two checked off in the same
    /// minute say nothing about their order (he was catching up), so they never count as one after the other.
    private static func before(_ entry: (routine: UUID, run: RoutineRun),
                               in entries: [(routine: UUID, run: RoutineRun)]) -> UUID?
    {
        entries.filter { other in
            let gap = entry.run.start.timeIntervalSince(other.run.end)
            return other.routine != entry.routine && gap >= 60 && gap <= Double(gapMinutes) * 60
        }
        .max { lhs, rhs in
            lhs.run.end != rhs.run.end ? lhs.run.end < rhs.run.end
                : lhs.routine.uuidString < rhs.routine.uuidString
        }?.routine
    }

    /// The earliest and latest of its last fourteen, less the odd ones out at each end (about one in seven).
    static func window(of minutes: [Int]) -> ClosedRange<Int>? {
        let last = minutes.suffix(14).sorted()
        guard last.count >= RoutineUsual.runsNeeded else { return nil }
        let odd = last.count / 7
        let low = last[odd], high = last[last.count - 1 - odd]
        return (low / 5) * 5 ... ((high + 4) / 5) * 5
    }

    /// What it came right after on at least two of every three of its last fourteen days.
    static func follows(_ moments: [Moment]) -> Follows? {
        let last = moments.suffix(14)
        guard last.count >= followsNeeded else { return nil }
        let counts = Dictionary(grouping: last.compactMap(\.after)) { $0 }.mapValues(\.count)
        guard let most = counts.max(by: { ($0.value, $1.key.uuidString) < ($1.value, $0.key.uuidString) }),
              most.value * 3 >= last.count * 2 else { return nil }
        return Follows(routine: most.key, times: most.value, of: last.count)
    }

    static func shift(of minutes: [Int]) -> Int? {
        let late = minutes.suffix(7), early = minutes.dropLast(7)
        guard late.count == 7, early.count >= 7 else { return nil }
        let moved = RoutineUsual.median(Array(late)) - RoutineUsual.median(Array(early))
        return abs(moved) >= shiftMinutes ? Int((Double(moved) / 5).rounded()) * 5 : nil
    }
}
