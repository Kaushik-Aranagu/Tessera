import Foundation
import TesseraCore

/// The Purse's line as the keystone draws it (sheet 407, rulings P1 to P3): the calendar month from the first day
/// with money in, ending on the same figure as "Closes at". For the Purse only.
struct PurseLineFacts: Equatable {
    struct Bill: Equatable {
        var id: UUID?
        /// The day of the month it comes off.
        let day: Int
        /// Empty for a private bill, which is a drop with no name and no figure.
        let name: String
        let amount: Double
        let isPaid: Bool
    }

    /// What was or will be his at the end of each day, from `first`.
    var values: [Double] = []
    var first = 1
    var today = 1
    var bills: [Bill] = []
    var end = 0.0
    var month = 1
    var year = 2026

    static let hint = "Pull the line down to try a spend, across to read a day"
    static let none = "Log your pay to see the line"

    var last: Int {
        first + max(values.count - 1, 0)
    }

    var hasLine: Bool {
        !values.isEmpty
    }

    init() {}

    init(values: [Double], first: Int, today: Int, bills: [Bill] = [], end: Double, month: Int = 1, year: Int = 2026) {
        self.values = values
        self.first = first
        self.today = today
        self.bills = bills
        self.end = end
        self.month = month
        self.year = year
    }

    init(line: PurseLine?, now: Date, calendar: Calendar = .current) {
        let shown = TesseraDay(calendar: calendar).today(now)
        month = calendar.component(.month, from: shown)
        year = calendar.component(.year, from: shown)
        guard let line, let start = line.days.first else { return }
        values = line.days.map { ($0.value as NSDecimalNumber).doubleValue }
        first = start.day
        today = line.today
        end = (line.end as NSDecimalNumber).doubleValue
        bills = line.drops.map { drop in
            Bill(id: drop.id, day: drop.day, name: drop.isPrivate ? "" : drop.name,
                 amount: drop.isPrivate ? 0 : (drop.amount as NSDecimalNumber).doubleValue, isPaid: drop.isPaid)
        }
    }

    /// The day a row of a door page is about: a bill's own, today for what is still his, the last for how it ends.
    func day(forRow id: String) -> Int? {
        guard hasLine else { return nil }
        switch id {
        case "yours": return today
        case "closes": return last
        default: return bills.first { $0.id?.uuidString == id }.map { min(max($0.day, first), last) }
        }
    }

    /// The value at a day, between days too.
    func value(at day: Double) -> Double {
        guard hasLine else { return 0 }
        let place = min(max(day - Double(first), 0), Double(values.count - 1))
        let index = Int(place)
        let part = place - Double(index)
        return values[index] + (values[min(index + 1, values.count - 1)] - values[index]) * part
    }

    /// The least and the most money the drawing's height holds. The big figure stands over the later days, so a line
    /// that stays high there, or climbs on a pay day still to come, is drawn low enough to pass under it.
    func scale(rise: Double, underFigure room: Double, from share: Double) -> (low: Double, high: Double) {
        let low = min(values.min() ?? 0, 0)
        let most = max(values.max() ?? 0, 1) * 1.03
        let later = values.enumerated().filter { Double($0.offset + 1) > share * Double(values.count - 1) }
        let under = low + ((later.map(\.element).max() ?? 0) - low) * rise / room
        return (low, max(most, under))
    }

    /// The one bill that gets a word on the line: the next unpaid one, never a private one.
    var next: Bill? {
        bills.first { !$0.isPaid && !$0.name.isEmpty && $0.day >= today }
    }

    func date(_ day: Int) -> String {
        let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "\(names[min(max(month, 1), 12) - 1]) \(day)"
    }

    /// "Thursday" within a week, else "the 9th".
    func when(_ day: Int) -> String {
        if day == today {
            return "today"
        }
        guard day - today < 7, day > today else {
            let suffix = switch day {
            case 1, 21, 31: "st"
            case 2, 22: "nd"
            case 3, 23: "rd"
            default: "th"
            }
            return "the \(day)\(suffix)"
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
        return calendar.weekdaySymbols[calendar.component(.weekday, from: date) - 1]
    }
}
