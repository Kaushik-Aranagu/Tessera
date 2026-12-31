import SwiftUI
import TesseraCore

/// The Watch's level 1 pages (sheet 284, watch checklist): each door's routines as ranked rows, and the line under
/// its title. Pure: the store is read once into `Item`s by the caller.
enum WatchPages {
    struct Door: Equatable {
        var line: String
        var rows: [LevelRow]
        /// The one to do next: the row that is open when the page opens. Nil when nothing is left to do.
        var next: String?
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
        /// When it really happens (empty when walled).
        var pattern = RoutinePattern.none
        /// What it usually comes right after.
        var after: Before?
        /// He said Not now to it today: it leaves Today and is not next anywhere, until tomorrow.
        var isLater = false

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
        case "today": items.filter { ($0.dueToday || $0.done) && !$0.isLater }
        case "lake": items.filter(\.weekly)
        case "body": items.filter { $0.grove.isEmpty || $0.grove == "body" }
        default: items.filter { $0.grove == door }
        }
    }

    /// What it comes right after was done within the last hour and a half, and it is still to do.
    static func isCued(_ item: Item, now: Date) -> Bool {
        guard isOpen(item), let done = item.after?.doneAt else { return false }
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
            ?? byTime.first { isOpen($0) && !$0.thirsty })?.id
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
        let fresh = ordered(members(of: door, in: items), now: now)
        let members = holding(fresh, held: held)
        // Something put off is not something tended, so the line never says all of today is.
        let isQuiet = door == "today" && items.contains(where: \.isLater) && !members.contains(where: isOpen)
        return Door(line: isQuiet ? nothingMore : line(door, members),
                    rows: members.map { row($0, now: now, calendar: calendar) },
                    next: fresh.first(where: isOpen)?.id.uuidString)
    }

    static let nothingMore = "Nothing more today"

    private static func isOpen(_ item: Item) -> Bool {
        !item.done && !item.isLater && item.dueToday && item.pausedUntil == nil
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
            facts.append(WeekBody.Fact(label: "So far", words: inAll(item)))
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
            let name = named.name.prefix(1).uppercased() + named.name.dropFirst()
            let often = often(pattern, after: named.id).map { ", \($0.lowercased())" } ?? ""
            facts.append(.init(label: "After", words: name + often, isBefore: true))
        }
        if let shift = pattern.shift {
            let way = shift > 0 ? "later" : "earlier"
            facts.append(.init(label: "Lately", words: "About \(HouseTime.minutes(abs(shift))) \(way)"))
        }
        if facts.count < 3, !item.days.isEmpty {
            facts.append(.init(label: "So far", words: inAll(item)))
        }
        return GrownBody(blades: blades, before: before, facts: facts, dayStart: TesseraDay.startHour * 60)
    }

    /// "9:30 to 9:50 pm", "11:40 pm to 12:20 am"; "Around 9:40 pm" when it hardly moves.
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

    /// What brings it: "Journal is done, now this", "After Journal". Nil when nothing does or its name says it.
    private static func cue(_ item: Item, now: Date) -> String? {
        guard let after = item.after else { return nil }
        if isCued(item, now: now) {
            return "\(after.name) is done, now this"
        }
        // "Read after Journal" says it in its name already.
        let line = "After \(after.name)"
        return item.name.lowercased().hasSuffix(line.lowercased()) ? nil : line
    }

    /// One true line about it that is neither its name nor its length: when it usually happens, else how many days in
    /// all. Nil when there is nothing yet, and always for a private one.
    static func about(_ item: Item) -> String? {
        guard !item.isPrivate else { return nil }
        if let window = item.pattern.window {
            return "Usually \(lowered(span(window)))"
        }
        if let minute = item.minute {
            return "Usually around \(RoutinesLandingWords.clock(minute))"
        }
        return item.days.isEmpty ? nil : inAll(item)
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
        let open = members.filter(isOpen)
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
        row.short = RoutineCue.split(item.name)?.name
        // The line under the name never says the value again.
        if let until = item.pausedUntil {
            row.value = "rests"
            row.state = .planned
            row.sub = "Until \(weekday(until, calendar: calendar))"
        } else if let doneAt = item.doneAt {
            row.value = "done"
            row.state = .done
            row.sub = "At \(clock(doneAt, calendar: calendar))"
        } else if item.thirsty {
            row.value = "thirsty"
            row.state = .late
            row.sub = item.lastRun.map { "Last time on \(dayWord($0, now: now, calendar: calendar))" } ?? "Not done yet"
        } else if !item.dueToday {
            // Every row has a value: the next day it is due, else when it was last done.
            let next = nextDay(item, after: now, calendar: calendar).map { String($0.prefix(3)) }
            // "Thu" is the value, so "Thursdays" would only say it again.
            row.sub = next != nil && item.weekdays.count == 1 ? about(item) ?? "Once a week" : rhythm(item)
            row.value = next ?? item.lastRun.map { short(dayWord($0, now: now, calendar: calendar)) } ?? "new"
        } else if let minute = item.minute {
            let time = RoutinesLandingWords.clock(minute)
            row.value = String(time.prefix { $0 != " " })
            row.unit = minute % 1440 >= 720 ? "pm" : "am"
            // What it comes after says more than its length.
            row.sub = cue(item, now: now) ?? item.length.map { "About \($0) \($0 == 1 ? "minute" : "minutes")" }
                ?? rhythm(item)
        } else {
            row.sub = cue(item, now: now) ?? rhythm(item)
        }
        return row
    }

    /// The one to start with now.
    static func lead(_ items: [Item], now: Date) -> Item? {
        ordered(members(of: "today", in: items), now: now).first { !$0.done && $0.pausedUntil == nil }
    }

    /// Ten minutes or less, for the one thing after days away.
    static let shortMinutes = 10

    /// The one small thing after days away: the shortest one still open that isn't usually at another part of the day.
    static func small(_ items: [Item], now: Date, calendar: Calendar = .current) -> Item? {
        let part = WatchTime.current(now, calendar: calendar)
        return members(of: "today", in: items).filter { item in
            !item.done && !item.isPrivate && item.pausedUntil == nil && (item.length ?? .max) <= shortMinutes
                && (item.minute.map { WatchTime.of(minute: $0) == part } ?? true)
        }.min { ($0.length ?? 0) < ($1.length ?? 0) }
    }

    /// What the landing says about today's routines, from the Today door's own list so they never disagree.
    static func entries(_ items: [Item], now: Date) -> [WatchWords.Entry] {
        let later = items.filter { $0.isLater && $0.dueToday }
        return (ordered(members(of: "today", in: items), now: now) + later).filter { $0.pausedUntil == nil }.map {
            WatchWords.Entry(name: $0.name, minute: $0.minute, done: $0.done, due: !$0.isLater,
                             isCued: isCued($0, now: now), id: $0.id, after: $0.after?.name)
        }
    }

    /// The names beside the dial: what is still open, for a grove all of its own. Three at most, no counts.
    static func doorLines(_ door: String, _ items: [Item], now: Date) -> [String] {
        let members = ordered(members(of: door, in: items), now: now)
        guard door == "today" else { return members.prefix(3).map(\.name) }
        let open = members.filter { !$0.done && $0.pausedUntil == nil }
        if open.isEmpty, items.contains(where: \.isLater) {
            return [nothingMore]
        }
        return open.isEmpty && !members.isEmpty ? ["All done today"] : open.prefix(3).map(\.name)
    }

    /// The landing's widget: something about a routine the title does not name, that only his own days could tell
    /// him. A move first, then what it follows, then its hours, then how many days in all. Empty when there is nothing
    /// to say.
    static func widget(_ items: [Item], lead: Item?, accent: Color, now: Date,
                       calendar: Calendar = .current) -> [WidgetItem]
    {
        let known = items.filter { !$0.isPrivate && $0.pausedUntil == nil }
        // The one the title names comes last: another routine's news is worth more here.
        let told = known.filter { $0.id != lead?.id } + known.filter { $0.id == lead?.id }
        let found = told.compactMap { item in news(item, now: now, calendar: calendar).map { (item: item, news: $0) } }
        return found.enumerated().sorted { lhs, rhs in
            (lhs.element.news.rank, lhs.offset) < (rhs.element.news.rank, rhs.offset)
        }.prefix(3).map { _, found in
            WidgetItem(id: found.item.id.uuidString, header: found.news.header, big: found.item.name,
                       middle: found.news.middle, small: found.news.small, bigColor: accent, strikeable: false,
                       middleShort: found.news.middleShort, smallShort: found.news.smallShort,
                       // "Read after Journal", planted before a cue was kept apart, is still "Read".
                       bigShort: RoutineCue.split(found.item.name)?.name)
        }
    }

    private struct News {
        var rank: Int
        var header: String
        var middle: String
        /// One more fact about it, never the middle line said again.
        var small = ""
        var middleShort: String?
        var smallShort: String?
    }

    private static func news(_ item: Item, now: Date, calendar: Calendar) -> News? {
        let pattern = item.pattern
        let days = item.days.isEmpty ? "" : inAll(item)
        if let shift = pattern.shift, let minute = item.minute {
            return News(rank: 0, header: "Lately", middle: "Usually at \(RoutinesLandingWords.clock(minute)) now",
                        small: "About \(HouseTime.minutes(abs(shift))) \(shift > 0 ? "later" : "earlier") than before",
                        middleShort: "\(RoutinesLandingWords.clock(minute)) now",
                        smallShort: "\(HouseTime.minutes(abs(shift))) \(shift > 0 ? "later" : "earlier")")
        }
        if let after = item.after, let often = often(pattern, after: after.id) {
            return News(rank: 1, header: "Goes together", middle: "\(often) after \(after.name)",
                        small: pattern.window.map { "Usually \(lowered(span($0)))" } ?? days,
                        middleShort: "After \(after.name)",
                        smallShort: pattern.window.map { span($0) })
        }
        if let window = pattern.window {
            return News(rank: 2, header: "Usually", middle: span(window), small: days)
        }
        guard let first = item.days.min() else { return nil }
        // One day in all is the first one: there is nothing more to add.
        return News(rank: 3, header: "So far", middle: days, small: item.days.count > 1
            ? "The first on \(dayWord(first, now: now, calendar: calendar))" : "")
    }

    private static func lowered(_ words: String) -> String {
        words.prefix(1).lowercased() + words.dropFirst()
    }

    /// "Nearly always", "Most times", "Sometimes" right after that one, over its last fourteen; nil for never yet.
    static func often(_ pattern: RoutinePattern, after id: UUID?) -> String? {
        let last = pattern.moments.suffix(14)
        let times = id.map { id in last.count { $0.after == id } } ?? 0
        guard times > 0 else { return nil }
        let share = Double(times) / Double(last.count)
        return share >= 0.8 ? "Nearly always" : share >= 0.5 ? "Most times" : "Sometimes"
    }

    /// What takes the hint's place once he knows the meadow: every time in all, and the first. Private ones are left
    /// out; nil until there is enough to be glad of.
    static func fact(_ items: [Item], now: Date, calendar: Calendar = .current) -> String? {
        let known = items.filter { !$0.isPrivate }
        let times = known.reduce(0) { $0 + $1.days.count }
        guard times >= 10, let first = known.compactMap({ $0.days.min() }).min() else { return nil }
        return "\(times) times in all, the first on \(dayWord(first, now: now, calendar: calendar))"
    }

    /// "24 days in all".
    static func inAll(_ item: Item) -> String {
        "\(item.days.count) \(item.days.count == 1 ? "day" : "days") in all"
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
