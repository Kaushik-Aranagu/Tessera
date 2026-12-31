import Foundation

/// The Purse's line for the calendar month: what was still his at the end of each day so far, then where
/// `MoneyPlan.closing()` says it goes. For the Purse only, as everything in `MoneyPlan`: nothing here is offered to
/// Home, a widget, a log or a backup.
public struct PurseLine: Equatable, Sendable {
    public struct Day: Equatable, Sendable, Identifiable {
        public var id: Int {
            day
        }

        /// The day of the month, from 1.
        public let day: Int
        /// What is still his at the end of the day; today's is what is his now, or on the last day the line's end.
        public let value: Decimal
        /// Not lived yet, or the month's last day with something still owed.
        public let isForecast: Bool
    }

    /// A bill or a debt's payment, on the day it comes off the line. A paid one is already in the days lived.
    public struct Drop: Equatable, Sendable, Identifiable {
        public let id: UUID
        public let day: Int
        /// Its private label when `isPrivate`; the page leaves that one's figure off.
        public let name: String
        public let amount: Decimal
        public let isPrivate: Bool
        public let isPaid: Bool
    }

    /// Pay he can count on, not logged yet.
    public struct Rise: Equatable, Sendable {
        public let day: Int
        public let amount: Decimal
    }

    public let currency: String
    /// Day by day to the month's last, from the first day with money in (before it, what was his isn't known).
    public let days: [Day]
    /// Today's day of the month.
    public let today: Int
    public let drops: [Drop]
    /// Regular pay still to come, on the day the line rises.
    public let rises: [Rise]
    /// The last day's value, the same number as "Closes at".
    public let end: Decimal
    /// This month's spends in another currency, counted and left out.
    public let leftOut: Int
}

public extension MoneyPlan {
    /// Nil until money in is logged this month, as `closing()`.
    func line(currency picked: String? = nil) -> PurseLine? {
        let currency = picked ?? mainCurrency()
        return kept(\.line, for: currency) { workOutLine(currency) }
    }

    private func workOutLine(_ currency: String) -> PurseLine? {
        guard let closing = closing(currency: currency) else { return nil }
        let month = tessera.month(containing: now)
        let dayOf = { (date: Date) in calendar.component(.day, from: tessera.day(of: date)) }
        let today = dayOf(now)
        let last = today + closing.forecast.count - 1
        var net: [Int: Decimal] = [:]
        var first = today
        for (at, amount) in inflows(from: month.start, to: now, currency: currency) {
            net[dayOf(at), default: 0] += amount
            first = min(first, dayOf(at))
        }
        for row in spends() where row.at >= month.start && row.at <= now && row.currency == currency {
            net[dayOf(row.at), default: 0] -= row.amount
        }
        var running = Decimal(0)
        var days: [PurseLine.Day] = []
        for day in 1 ..< max(today, 1) {
            running += net[day] ?? 0
            if day >= first {
                days.append(PurseLine.Day(day: day, value: running, isForecast: false))
            }
        }
        for (offset, value) in closing.forecast.enumerated() {
            days.append(PurseLine.Day(day: today + offset, value: value,
                                      isForecast: offset > 0 || value != closing.stillYours))
        }
        let drops = owing().filter { $0.currency == currency }.map { due in
            PurseLine.Drop(id: due.id,
                           day: due.isPaid ? calendar.component(.day, from: due.due)
                               : dropDay(of: due, today: today, days: last),
                           name: due.name, amount: due.amount, isPrivate: due.isPrivate, isPaid: due.isPaid)
        }
        let rises = pays(until: month.end, currency: currency).map {
            PurseLine.Rise(day: payDay(of: $0, today: today, days: last), amount: $0.amount)
        }
        return PurseLine(currency: currency, days: days, today: today, drops: drops.sorted { $0.day < $1.day },
                         rises: rises, end: closing.closesAt, leftOut: closing.leftOut)
    }
}
