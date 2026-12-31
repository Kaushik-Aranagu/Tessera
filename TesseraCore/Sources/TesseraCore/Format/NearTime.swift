import Foundation

/// A time as it feels (sheet 416): far away it is a clock, close by it is how long he has. Never "late" or "overdue".
public struct NearTime: Equatable, Sendable {
    /// "at 6:30 pm", "on Thursday", "in 1 hr 20 min", "in 9 min", "now", "when you are ready".
    public let words: String
    /// Both forms for VoiceOver: "in 1 hour 20 minutes, 6:30 pm".
    public let spoken: String
    /// 0 far away, 1 at the moment: how heavy and large the words are drawn.
    public let closeness: Double

    /// The words where they open a line: "In 25 min".
    public var opening: String {
        words.prefix(1).uppercased() + words.dropFirst()
    }

    /// From here in it is a length of time instead of a clock.
    public static let nearMinutes = 180
    /// The last stretch: every minute is said, and the words grow most.
    static let lastMinutes = 15
    /// How long "now" lasts.
    static let nowMinutes = 10
}

public extension HouseTime {
    /// How `date` reads at `now`. Up to three hours away it rounds to five minutes, then counts each of the last 15.
    static func near(_ date: Date, now: Date, calendar: Calendar = .current) -> NearTime {
        let gap = Int((date.timeIntervalSince(now) / 60).rounded(.down))
        let clock = clock(date, calendar: calendar)
        switch gap {
        case (NearTime.nearMinutes + 1)...:
            let day = TesseraDay(calendar: calendar)
            let days = calendar.dateComponents([.day], from: day.day(of: now), to: day.day(of: date)).day ?? 0
            let words = days == 0 ? "at \(clock)"
                : days < 7 ? "on \(TesseraDay.weekdayName(of: day.day(of: date), calendar: calendar))"
                : "on \(monthAndDay(day.day(of: date), calendar))"
            return NearTime(words: words, spoken: days == 0 ? words : "\(words), \(clock)", closeness: 0)
        case (NearTime.lastMinutes + 1)...:
            let rounded = Int((Double(gap) / 5).rounded()) * 5
            let far = log(Double(gap) / Double(NearTime.lastMinutes))
                / log(Double(NearTime.nearMinutes) / Double(NearTime.lastMinutes))
            return NearTime(words: "in \(minutes(rounded))", spoken: "in \(spokenMinutes(rounded)), \(clock)",
                            closeness: 0.55 * (1 - far))
        case 1...:
            return NearTime(words: "in \(minutes(gap))", spoken: "in \(spokenMinutes(gap)), \(clock)",
                            closeness: 0.55 + 0.45 * (1 - Double(gap) / Double(NearTime.lastMinutes)))
        case (1 - NearTime.nowMinutes)...:
            return NearTime(words: "now", spoken: "now, \(clock)", closeness: 1)
        default:
            return NearTime(words: "when you are ready", spoken: "when you are ready", closeness: 0.18)
        }
    }

    /// "1 hour 20 minutes": a length for VoiceOver, which reads "hr" and "min" unevenly.
    private static func spokenMinutes(_ total: Int) -> String {
        func unit(_ count: Int, _ word: String) -> String? {
            count == 0 ? nil : "\(count) \(word)\(count == 1 ? "" : "s")"
        }
        return [unit(total / 60, "hour"), unit(total % 60, "minute")].compactMap(\.self).joined(separator: " ")
    }

    private static func monthAndDay(_ date: Date, _ calendar: Calendar) -> String {
        date.formatted(Date.FormatStyle(locale: Locale(identifier: "en_US"), calendar: calendar,
                                        timeZone: calendar.timeZone).month(.wide).day())
    }
}
