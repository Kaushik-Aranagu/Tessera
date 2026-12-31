import SwiftUI
import TesseraCore

/// The Watch's level 1 pages (sheet 284, watch checklist): each door's routines as ranked rows, and the line under
/// its title. Pure: the store is read once into `Item`s by the caller.
enum WatchPages {
    struct Door: Equatable {
        var line: String
        var rows: [LevelRow]
    }

    /// What a routine comes right after: another routine, or something that is not one ("dinner", with no id).
    struct Before: Equatable {
        var id: UUID?
        let name: String
        var doneAt: Date?
        var moments: [RoutinePattern.Moment] = []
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
        /// The days it was done, all time, as the 4 am start of each.
        var days: Set<Date> = []
        /// The tree's stage in words ("tree", "shrub").
        var stage = ""
        /// When it really happens (empty when walled).
        var pattern = RoutinePattern.none
        /// What it usually comes right after.
        var after: Before?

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
        case "body": "Each flower is one routine"
        case "mind": "Thirsty flowers droop, they never die"
        default: MeadowFacts.hint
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

    /// What it comes right after was done within the last hour and a half, and it is still to do.
    static func isCued(_ item: Item, now: Date) -> Bool {
        guard !item.done, item.dueToday, item.pausedUntil == nil, let done = item.after?.doneAt else { return false }
        return (0 ... 5400).contains(now.timeIntervalSince(done))
    }

    /// The next one by its usual time, then anything thirsty, then the rest by time, then done.
    ///
    /// When the routine one comes right after was just done, that one is next whatever the clock says.
    static func ordered(_ items: [Item], now: Date) -> [Item] {
        let byTime = items.sorted { lhs, rhs in
            let left = lhs.minute ?? Int.max, right = rhs.minute ?? Int.max
            return left != right ? left < right : lhs.name < rhs.name
        }
        let next = (byTime.first { isCued($0, now: now) }
            ?? byTime.first { !$0.done && !$0.thirsty && $0.dueToday && $0.pausedUntil == nil })?.id
        func rank(_ item: Item) -> Int {
            item.done ? 3 : item.id == next ? 0 : item.thirsty && item.pausedUntil == nil ? 1 : 2
        }
        return byTime.enumerated().sorted { lhs, rhs in
            let left = rank(lhs.element), right = rank(rhs.element)
            return left != right ? left < right : lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// Rows stay where they were while the page is open (`held`); the new order shows when he opens it again.
    static func holding(_ members: [Item], held: [UUID]) -> [Item] {
        guard !held.isEmpty else { return members }
        let place = Dictionary(held.enumerated().map { ($1, $0) }) { first, _ in first }
        return members.enumerated().sorted { lhs, rhs in
            (place[lhs.element.id] ?? held.count + lhs.offset) < (place[rhs.element.id] ?? held.count + rhs.offset)
        }.map(\.element)
    }

    static func page(_ door: String, items: [Item], now: Date, held: [UUID] = [],
                     calendar: Calendar = .current) -> Door
    {
        let members = holding(ordered(members(of: door, in: items), now: now), held: held)
        return Door(line: line(door, members), rows: members.map { row($0, now: now, calendar: calendar) })
    }

    /// The routine's page: three facts, then this week, what it usually is, and one line.
    static func itemPage(_ item: Item, accent: Color, now: Date, calendar: Calendar = .current) -> ItemPageData {
        let tessera = TesseraDay(calendar: calendar)
        let today = tessera.day(of: now)
        let monday = calendar.date(byAdding: .day, value: -((calendar.component(.weekday, from: today) + 5) % 7),
                                   to: today) ?? today
        var week: [WeekBody.Day] = []
        var tended = 0
        for index in 0 ..< 7 {
            let day = calendar.date(byAdding: .day, value: index, to: monday) ?? monday
            let kept = item.days.contains { calendar.isDate($0, inSameDayAs: day) }
            let isToday = calendar.isDate(day, inSameDayAs: today)
            let past = day < today
            let due = item.daily || item.weekdays.contains(calendar.component(.weekday, from: day))
            tended += kept ? 1 : 0
            week.append(WeekBody.Day(
                name: String(weekday(day, calendar: calendar).prefix(3)),
                word: kept ? "tended" : isToday ? "today" : past && !due ? "rested" : "",
                isToday: isToday
            ))
        }
        let usually = item.minute.map { minute in
            "Around \(RoutinesLandingWords.clock(minute))" + (item.length.map { ", \($0) min" } ?? "")
        }
        var facts: [WeekBody.Fact] = []
        if let last = item.lastRun {
            let day = tessera.day(of: last)
            let said = calendar.isDate(day, inSameDayAs: today) ? "Today"
                : calendar.date(byAdding: .day, value: -1, to: today).map { calendar.isDate(day, inSameDayAs: $0) }
                == true ? "Yesterday" : dayWord(day, now: now, calendar: calendar)
            facts.append(WeekBody.Fact(label: "Last time", words: "\(said), \(clock(last, calendar: calendar))"))
        }
        if let usually {
            facts.append(WeekBody.Fact(label: "Usually", words: usually))
        }
        if !item.days.isEmpty {
            let days = item.days.count
            facts.append(WeekBody.Fact(label: "In all", words: "\(days) \(days == 1 ? "day" : "days")"
                    + (item.stage.isEmpty ? "" : ", a \(item.stage)")))
        }
        let numbers = [
            // Once it is tended, today says so; before that, how long it usually takes.
            item.done ? ItemFact(number: "done", label: "today")
                : ItemFact(number: item.length.map(String.init) ?? "—", unit: item.length == nil ? "" : "min",
                           label: "today"),
            ItemFact(number: "\(tended)", label: "this week"),
            ItemFact(number: item.minute.map { String(RoutinesLandingWords.clock($0).prefix { $0 != " " }) } ?? "—",
                     unit: item.minute.map { $0 >= 720 ? "pm" : "am" } ?? "", label: "usually"),
        ]
        if let grown = grown(item, now: now, calendar: calendar) {
            return ItemPageData(facts: numbers, body: .grown(grown), accent: accent)
        }
        let line = item.thirsty && !item.done ? "Thirsty, not lost, one line waters it" : ""
        return ItemPageData(facts: numbers, body: .week(WeekBody(days: week, facts: facts, line: line)),
                            accent: accent)
    }

    /// Days needed before its hours are worth drawing; the week's table shows until then.
    static let grownNeeded = 5

    /// The hours it really happens, one blade a day, and up to three facts under it.
    static func grown(_ item: Item, now: Date, calendar: Calendar = .current) -> GrownBody? {
        let pattern = item.pattern
        guard !item.isPrivate, pattern.moments.count >= grownNeeded else { return nil }
        let today = TesseraDay(calendar: calendar).day(of: now)
        let named = item.after
        // The days it came right after that one; none for a cue that is not a routine.
        let followed = Set(pattern.moments.filter { $0.after != nil && $0.after == named?.id }.map(\.day))
        let blades = pattern.moments.map { moment in
            let isAfter = followed.contains(moment.day)
            let day = calendar.isDate(moment.day, inSameDayAs: today) ? "Today"
                : dayWord(moment.at, now: now, calendar: calendar)
            return GrownBody.Blade(
                minute: moment.minute,
                words: "\(day), \(clock(moment.at, calendar: calendar))"
                    + (isAfter ? ", right after \(named?.name ?? "")" : ""),
                isToday: calendar.isDate(moment.day, inSameDayAs: today)
            )
        }
        // The other one's blades, only on the days this one followed it.
        let before = named?.moments.filter { followed.contains($0.day) }.map(\.minute) ?? []
        var facts: [GrownBody.Fact] = []
        if let window = pattern.window {
            facts.append(.init(label: "Usually", words: span(window)))
        }
        if let named {
            // His own choice may not have happened yet: then its name is enough, and nothing counts against it.
            let last = pattern.moments.suffix(14)
            let times = last.count { followed.contains($0.day) }
            let name = named.name.prefix(1).uppercased() + named.name.dropFirst()
            let count = times > 0 ? ", \(times) of its last \(last.count) times" : ""
            facts.append(.init(label: "After", words: name + count, isBefore: true))
        }
        if let shift = pattern.shift {
            let way = shift > 0 ? "later" : "earlier"
            facts.append(.init(label: "Lately", words: "About \(length(abs(shift))) \(way)"))
        }
        if facts.count < 3 {
            let days = item.days.count
            facts.append(.init(label: "In all", words: "\(days) \(days == 1 ? "day" : "days")"
                    + (item.stage.isEmpty ? "" : ", a \(item.stage)")))
        }
        return GrownBody(blades: blades, before: before, facts: facts, dayStart: TesseraDay.startHour * 60)
    }

    /// "9:30 to 9:50 pm", "11:40 to 12:20 am"; "Around 9:40 pm" when it hardly moves.
    static func span(_ window: ClosedRange<Int>) -> String {
        let low = RoutinePattern.clockMinute(window.lowerBound), high = RoutinePattern.clockMinute(window.upperBound)
        guard window.upperBound - window.lowerBound >= 15 else {
            let middle = (window.lowerBound + window.upperBound) / 10 * 5
            return "Around \(RoutinesLandingWords.clock(RoutinePattern.clockMinute(middle)))"
        }
        let first = RoutinesLandingWords.clock(low), last = RoutinesLandingWords.clock(high)
        // One "pm" is enough when both are.
        return (low >= 720) == (high >= 720) ? "\(first.prefix { $0 != " " }) to \(last)" : "\(first) to \(last)"
    }

    /// "35 min", "1 hour", "1 h 20 min".
    private static func length(_ minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes) min" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? "\(hours) \(hours == 1 ? "hour" : "hours")" : "\(hours) h \(rest) min"
    }

    /// When it comes: "Journal is done, now this", "After Journal, around 9:40 pm", "Around 9:40 pm".
    static func when(_ item: Item, now: Date) -> String? {
        if let after = item.after, isCued(item, now: now) {
            return "\(after.name) is done, now this"
        }
        let around = item.minute.map { "around \(RoutinesLandingWords.clock($0))" }
        guard let after = item.after else { return around.map { "A" + $0.dropFirst() } }
        return "After \(after.name)" + (around.map { ", \($0)" } ?? "")
    }

    /// "Body, every day".
    static func place(_ item: Item) -> String {
        let grove = item.grove.isEmpty ? "body" : item.grove
        return "\(grove.prefix(1).uppercased())\(grove.dropFirst()), \(rhythm(item).lowercased())"
    }

    static func steps(_ item: Item) -> [ShellStep] {
        if item.pausedUntil != nil {
            return [ShellStep(id: "resume", verb: "Resume", object: item.name)]
        }
        if item.done {
            return [ShellStep(id: "ask", verb: "Ask", object: "Tess about \(item.name)"),
                    ShellStep(id: "rest", verb: "Pause", object: "today")]
        }
        return [ShellStep(id: "water", verb: "Water", object: item.name),
                ShellStep(id: "rest", verb: "Pause", object: "today, nothing is lost")]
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
            row.sub = item.lastRun.map { "Last time on \(dayWord($0, now: now, calendar: calendar))" } ?? "Not done yet"
        } else if !item.dueToday {
            row.sub = rhythm(item)
            // Every row has a value: the next day it is due, else when it was last done.
            row.value = nextDay(item, after: now, calendar: calendar).map { String($0.prefix(3)) }
                ?? item.lastRun.map { short(dayWord($0, now: now, calendar: calendar)) } ?? "new"
        } else if let minute = item.minute {
            let time = RoutinesLandingWords.clock(minute)
            row.value = String(time.prefix { $0 != " " })
            // What it comes after says more than its length, so that goes when there is one.
            row.sub = (when(item, now: now) ?? "Around \(time)")
                + (item.after == nil ? item.length.map { ", \($0) min" } ?? "" : "")
        } else {
            row.sub = rhythm(item)
        }
        return row
    }

    /// The landing's needs, widget and Today count, all from the Today door's own list so they never disagree.
    static func landing(_ items: [Item], accent: Color, wine: Color, now: Date)
        -> (entries: [WatchWords.Entry], widget: [WidgetItem], lines: [String], count: Int)
    {
        let today = ordered(members(of: "today", in: items), now: now)
        let entries = today.map {
            WatchWords.Entry(name: $0.name, minute: $0.minute, done: $0.done, isCued: isCued($0, now: now))
        }
        let open = today.filter { !$0.done && $0.pausedUntil == nil }
        let done = today.count(where: \.done)
        var widget: [WidgetItem] = []
        if let next = open.first(where: { isCued($0, now: now) })
            ?? open.first(where: { !$0.thirsty && $0.minute != nil }) ?? open.first(where: { !$0.thirsty }) {
            widget.append(WidgetItem(
                id: next.id.uuidString, header: "Next", big: WatchWords.bigFit(next.name),
                middle: next.after != nil ? when(next, now: now) ?? ""
                    : next.minute.map { "Starts around \(RoutinesLandingWords.clock($0))" } ?? "Any time today",
                small: "Tap to open it", bigColor: accent, strikeable: false
            ))
        }
        if let thirsty = open.first(where: { $0.thirsty && $0.id.uuidString != widget.first?.id }) {
            widget.append(WidgetItem(id: thirsty.id.uuidString, header: "Thirsty", big: WatchWords.bigFit(thirsty.name),
                                     middle: "Needs a little care", small: "Hold its tree to water it",
                                     bigColor: wine, strikeable: false))
        }
        if !today.isEmpty {
            widget.append(WidgetItem(id: "tally", header: "Today", big: "\(done)", bigIsNumber: true,
                                     middle: "tended today",
                                     small: open.isEmpty ? "All kept" : "\(open.count) still to tend",
                                     bigColor: accent, strikeable: false))
        }
        let lines = today.isEmpty ? [] : ["\(open.count) to tend", "\(done) tended"]
        return (entries, widget, lines, today.count)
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

    /// A weekday at three letters, a date whole: a value never shows half a word.
    private static func short(_ word: String) -> String {
        word.contains(" ") ? word : String(word.prefix(3))
    }

    /// "Tuesday" within the past six days; older than that, "Nov 26".
    static func dayWord(_ date: Date, now: Date, calendar: Calendar) -> String {
        let tessera = TesseraDay(calendar: calendar)
        let then = tessera.day(of: date)
        let days = calendar.dateComponents([.day], from: then, to: tessera.day(of: now)).day ?? 0
        guard days > 6 else { return weekday(then, calendar: calendar) }
        let month = calendar.shortMonthSymbols[calendar.component(.month, from: then) - 1]
        return "\(month) \(calendar.component(.day, from: then))"
    }

    private static func weekday(_ date: Date, calendar: Calendar) -> String {
        calendar.weekdaySymbols[calendar.component(.weekday, from: date) - 1]
    }

    private static func clock(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return RoutinesLandingWords.clock((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
    }
}
