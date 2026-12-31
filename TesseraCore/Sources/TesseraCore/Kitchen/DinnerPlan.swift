import Foundation

/// When a dish he plans from its own page goes: tonight if tonight is free and it isn't late, else tomorrow if that
/// is free, else nowhere (he says a day instead). Pure, so the choice has tests.
public enum DinnerPlan {
    public struct Slot: Equatable, Sendable {
        public let isTonight: Bool
        public let start: Date
    }

    /// Dinner starts at half past six unless he says a time.
    public static let hour = 18
    public static let minute = 30
    /// From here on, planning means tomorrow.
    public static let lateHour = 21

    public static func slot(now: Date, tonightTaken: Bool, tomorrowTaken: Bool,
                            calendar: Calendar = .current) -> Slot?
    {
        let today = TesseraDay(calendar: calendar).today(now)
        func at(_ hour: Int, _ minute: Int, _ day: Date) -> Date? {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)
        }
        // The house day, so half past midnight is still last night and late.
        if !tonightTaken, let late = at(lateHour, 0, today), now < late, let usual = at(hour, minute, today) {
            return Slot(isTonight: true, start: now <= usual ? usual : nextQuarter(after: now))
        }
        guard !tomorrowTaken, let tomorrow = calendar.date(byAdding: .day, value: 1, to: today),
              let start = at(hour, minute, tomorrow) else { return nil }
        return Slot(isTonight: false, start: start)
    }

    private static func nextQuarter(after now: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 900).rounded(.up) * 900)
    }
}
