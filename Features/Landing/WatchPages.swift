import Foundation
import TesseraCore

/// The Watch's level 1 pages (sheet 284, watch checklist): each door's routines as ranked rows, and the line under
/// its title. Pure: the store is read once into `Item`s by the caller.
enum WatchPages {
    struct Door: Equatable {
        var line: String
        var rows: [LevelRow]
    }

    /// What a row says about one routine.
    struct Item: Equatable {
        let id: UUID
        /// "Private routine" when walled.
        var name: String
        var isPrivate = false
        /// "body", "mind" or "home"; empty reads as body.
        var grove = "body"
        var daily = true
        var weekdays: Set<Int> = []
        /// The usual start, minutes of the day; nil before there is one.
        var minute: Int?
        /// How long it usually takes; nil when nothing says.
        var length: Int?
        var lastRun: Date?
        /// When it was done today, if it was.
        var doneAt: Date?
        var dueToday = true
        var thirsty = false
        /// The last day of a pause holding today.
        var pausedUntil: Date?

        var done: Bool {
            doneAt != nil
        }

        var weekly: Bool {
            !daily
        }
    }

    static let doorIDs = ["today", "body", "mind", "home", "lake"]

    /// What the foot's Plant makes from this door.
    static func planted(_ door: String) -> String {
        switch door {
        case "body": "a routine in Body"
        case "mind": "a routine in Mind"
        case "home": "a routine in Home"
        case "lake": "a routine across the lake"
        default: "a routine for today"
        }
    }

    static func caption(_ door: String) -> String {
        switch door {
        case "body": "Each tree is one routine"
        case "mind": "Thirsty trees lean, they never wither"
        default: "Hold a tree to water it"
        }
    }

    static func members(of door: String, in items: [Item]) -> [Item] {
        switch door {
        case "today": items.filter { $0.dueToday || $0.done }
        case "lake": items.filter(\.weekly)
        case "body": items.filter { $0.grove.isEmpty || $0.grove == "body" }
        default: items.filter { $0.grove == door }
        }
    }

    /// The next one by its usual time, then anything thirsty, then the rest by time, then done.
    static func ordered(_ items: [Item]) -> [Item] {
        let byTime = items.sorted { lhs, rhs in
            let left = lhs.minute ?? Int.max, right = rhs.minute ?? Int.max
            return left != right ? left < right : lhs.name < rhs.name
        }
        let next = byTime.first { !$0.done && !$0.thirsty && $0.dueToday && $0.pausedUntil == nil }?.id
        func rank(_ item: Item) -> Int {
            item.done ? 3 : item.id == next ? 0 : item.thirsty && item.pausedUntil == nil ? 1 : 2
        }
        return byTime.enumerated().sorted { lhs, rhs in
            let left = rank(lhs.element), right = rank(rhs.element)
            return left != right ? left < right : lhs.offset < rhs.offset
        }.map(\.element)
    }

    static func page(_ door: String, items: [Item], now: Date, calendar: Calendar = .current) -> Door {
        let members = ordered(members(of: door, in: items))
        return Door(line: line(door, members), rows: members.map { row($0, now: now, calendar: calendar) })
    }

    static func line(_ door: String, _ members: [Item]) -> String {
        guard !members.isEmpty else { return "Nothing planted here yet" }
        let open = members.filter { !$0.done && $0.dueToday && $0.pausedUntil == nil }
        if door == "today" {
            let done = members.count(where: \.done)
            if !open.isEmpty {
                return "\(done) tended, \(open.count) to go"
            }
            return done > 0 ? "All tended today" : "Quiet day"
        }
        let next = open.first { !$0.thirsty }
        if door == "lake" {
            let weekly = "\(members.count) weekly"
            return next.map { "\(weekly), \($0.name) is next" } ?? weekly
        }
        if let thirsty = members.first(where: { $0.thirsty && !$0.done && $0.pausedUntil == nil }) {
            return "\(thirsty.name) is thirsty"
        }
        return next.map { "\($0.name) is next" } ?? (members.contains(where: \.done) ? "All tended today" : "Quiet day")
    }

    static func row(_ item: Item, now: Date, calendar: Calendar = .current) -> LevelRow {
        var row = LevelRow(id: item.id.uuidString, title: item.name, isPrivate: item.isPrivate)
        // A private routine says nothing else about itself.
        guard !item.isPrivate else { return row }
        if let until = item.pausedUntil {
            row.value = "rests"
            row.state = .planned
            row.sub = "Resting until \(weekday(until, calendar: calendar))"
        } else if let doneAt = item.doneAt {
            row.value = "done"
            row.state = .done
            row.sub = "Tended at \(clock(doneAt, calendar: calendar))"
        } else if item.thirsty {
            row.value = "thirsty"
            row.state = .late
            row.sub = item.lastRun.map { "Last time on \(weekday($0, calendar: calendar))" } ?? rhythm(item)
        } else if !item.dueToday {
            row.sub = rhythm(item)
            row.value = nextDay(item, after: now, calendar: calendar).map { String($0.prefix(3)) } ?? ""
        } else if let minute = item.minute {
            let time = RoutinesLandingWords.clock(minute)
            row.value = String(time.prefix { $0 != " " })
            row.sub = "Around \(time)" + (item.length.map { ", \($0) min" } ?? "")
        } else {
            row.sub = rhythm(item)
        }
        return row
    }

    /// "Every day", "Thursdays", "Every week".
    static func rhythm(_ item: Item, calendar: Calendar = .current) -> String {
        if item.daily {
            return "Every day"
        }
        let names = item.weekdays.sorted().compactMap { day in
            calendar.weekdaySymbols.indices.contains(day - 1) ? "\(calendar.weekdaySymbols[day - 1])s" : nil
        }
        return names.isEmpty ? "Every week" : names.joined(separator: ", ")
    }

    private static func nextDay(_ item: Item, after now: Date, calendar: Calendar) -> String? {
        for ahead in 1 ... 7 {
            guard let day = calendar.date(byAdding: .day, value: ahead, to: now) else { return nil }
            if item.weekdays.contains(calendar.component(.weekday, from: day)) {
                return weekday(day, calendar: calendar)
            }
        }
        return nil
    }

    private static func weekday(_ date: Date, calendar: Calendar) -> String {
        calendar.weekdaySymbols[calendar.component(.weekday, from: date) - 1]
    }

    private static func clock(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return RoutinesLandingWords.clock((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
    }
}
