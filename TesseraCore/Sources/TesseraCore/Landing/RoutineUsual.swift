import Foundation

/// A routine's plain counts for its landing line: "Morning, 14 days, usually 6:40, 22 min" (design 131). They show
/// after seven runs; nothing counts a streak and nothing can fall.
public struct RoutineRun: Sendable, Hashable {
    public let start: Date
    public let end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    /// A day tended without a workout: a moment, with no length of its own.
    public static func tended(at moment: Date) -> RoutineRun {
        RoutineRun(start: moment, end: moment)
    }
}

public enum RoutineUsual {
    public static let runsNeeded = 7

    public struct Counts: Sendable, Equatable {
        public let days: Int
        /// Minutes after 04:00 of the logical day, rounded to five.
        public let startMinutes: Int
        /// 0 when no run has a length (all of them tended).
        public let lengthMinutes: Int
    }

    public static func counts(of runs: [RoutineRun], calendar: Calendar = .current) -> Counts? {
        let tesseraDay = TesseraDay(calendar: calendar)
        let finished = runs.filter { $0.end >= $0.start }
        guard finished.count >= runsNeeded else { return nil }
        let days = Set(finished.map { tesseraDay.day(of: $0.start) }).count
        // The usual start and length are the median of the last 14 runs.
        let lastFourteen = finished.sorted { $0.start > $1.start }.prefix(14)
        guard let usual = startMinutes(of: finished.map(\.start), calendar: calendar) else { return nil }
        let lengths = lastFourteen.filter { $0.end > $0.start }.map { Int($0.end.timeIntervalSince($0.start) / 60) }
        return Counts(days: days, startMinutes: usual, lengthMinutes: lengths.isEmpty ? 0 : max(1, median(lengths)))
    }

    /// The one usual start: the median of the last 14, in wall-clock minutes after 04:00, rounded to five (a run after
    /// midnight sits beside one before it, and a daylight-saving day moves nothing). Home, the Deck and the Watch all
    /// read it, so one routine never has two times. Nil with none.
    static func startMinutes(of starts: [Date], calendar: Calendar) -> Int? {
        let tesseraDay = TesseraDay(calendar: calendar)
        let minutes = starts.sorted(by: >).prefix(14).map { start -> Int in
            let parts = tesseraDay.calendar.dateComponents([.hour, .minute], from: start)
            return ((parts.hour ?? 0) * 60 + (parts.minute ?? 0) - TesseraDay.startHour * 60 + 1440) % 1440
        }
        guard !minutes.isEmpty else { return nil }
        return (median(minutes) / 5) * 5 + (median(minutes) % 5 >= 3 ? 5 : 0)
    }

    /// "Morning, 14 days, usually 6:40, 22 min", or nil before seven runs. A routine only ever tended has no length.
    public static func line(name: String, runs: [RoutineRun], calendar: Calendar = .current) -> String? {
        guard let counts = counts(of: runs, calendar: calendar) else { return nil }
        let start = TesseraDay.startHour * 60 + counts.startMinutes
        let clock = HouseTime.clock(minuteOfDay: start % (24 * 60))
        let length = counts.lengthMinutes > 0 ? ", \(HouseTime.minutes(counts.lengthMinutes))" : ""
        return "\(name), \(counts.days) \(counts.days == 1 ? "day" : "days"), usually \(clock)\(length)"
    }

    static func median(_ values: [Int]) -> Int {
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle] + 1) / 2 : sorted[middle]
    }
}
