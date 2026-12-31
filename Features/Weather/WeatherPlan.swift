import Foundation
import TesseraCore

/// What the forecast means for his day, in his units: when to go out, what to take, how today compares with yesterday
/// and what moved since yesterday's forecast. Worked out once from a `WeatherReport`; holds no place, never stored.
struct WeatherPlan: Equatable {
    struct Window: Equatable {
        var start: Date
        var end: Date
        /// What the air feels like then.
        var feels: Int
        var flaws: [OutsideWindow.Flaw]
        var isToday: Bool
    }

    enum Moved: Equatable {
        case rainAdded, rainGone, rain(hoursSooner: Int)
        /// Degrees in his unit; positive is warmer.
        case degrees(Int)
    }

    var rain: RainSoon?
    /// The worst official warning still out.
    var alert: OfficialAlert?
    /// Degrees against the same hour yesterday, and today's high against yesterday's; positive is warmer.
    var sinceYesterday: Int?
    var highSinceYesterday: Int?
    var mugginess: Mugginess?
    /// When the sun burns, from now on today.
    var sun: DateInterval?
    var walk: Window?
    var run: Window?
    /// Why no hour is left today, when the weather is the reason.
    var inside: OutsideWindow.Flaw?
    var moved: Moved?
    /// Air he shouldn't be out in: how bad, and when it clears today.
    struct BadAir: Equatable {
        var index: Int
        var clears: Date?
    }

    var badAir: BadAir?
    /// When something next falls today, to the quarter hour when it is near, and whether it is snow.
    var wetToday: Date?
    var wetIsSnow = false
    /// The coldest it feels until 10 pm.
    var coldest: Int

    init(_ report: WeatherReport, now: Date, fahrenheit: Bool, calendar: Calendar) {
        func degrees(_ celsius: Double) -> Int {
            Int((fahrenheit ? WeatherUnits.fahrenheit(celsius) : celsius).rounded())
        }
        func difference(_ celsius: Double) -> Int {
            Int((fahrenheit ? celsius * 9 / 5 : celsius).rounded())
        }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let soon = report.rainSoon(at: now)
        let out = report.alerts?.first { $0.holds(at: now) }
        // A severe warning keeps him in until it ends.
        let from = out.flatMap { $0.severity >= .severe ? $0.ends ?? tomorrow : nil } ?? now
        func today(_ outing: Outing) -> OutsideWindow? {
            guard let window = report.outside(outing, from: from, calendar: calendar),
                  calendar.isDate(from, inSameDayAs: now) else { return nil }
            // The quarter hours can bring the rain into the hour the window ends with.
            guard case let .starts(rain) = soon, rain < window.end else { return window }
            guard rain > max(window.start, now) else { return nil }
            return OutsideWindow(start: window.start, end: rain, feelsC: window.feelsC, flaws: window.flaws)
        }
        func window(_ outing: Outing) -> Window? {
            let today = today(outing)
            return (today ?? report.outside(outing, from: tomorrow, calendar: calendar)).map {
                Window(start: $0.start, end: $0.end, feels: degrees($0.feelsC), flaws: $0.flaws, isToday: today != nil)
            }
        }
        rain = soon
        alert = out
        if let change = report.againstYesterday(at: now, calendar: calendar) {
            sinceYesterday = change.nowC.map(difference)
            highSinceYesterday = difference(change.highC)
        }
        mugginess = report.mugginess(at: now)
        sun = report.burningSun(on: now, calendar: calendar)
        walk = window(.walk)
        run = window(.run)
        inside = report.whyInside(from: now, calendar: calendar)
        moved = report.change(at: now).map {
            switch $0 {
            case .rainAdded: .rainAdded
            case .rainGone: .rainGone
            case let .rainMoved(_, hours): .rain(hoursSooner: hours)
            case let .temperature(celsius): .degrees(difference(celsius))
            }
        }
        let left = report.hourly.filter { $0.time > now && calendar.isDate($0.time, inSameDayAs: now) }
        let wet = left.first { $0.condition.isPrecipitation }
        wetToday = wet?.time
        wetIsSnow = wet?.condition.scene == .snow
        if case let .starts(date) = soon {
            wetToday = min(date, wet?.time ?? date)
        }
        if let index = report.airIndex(at: now), index > 100 {
            badAir = BadAir(index: index, clears: left.first { (report.airIndex(at: $0.time) ?? 0) <= 100 }?.time)
        }
        coldest = degrees(left.filter { calendar.component(.hour, from: $0.time) <= 22 }.map(\.apparentC).min()
            ?? report.now.apparentC)
    }
}

extension WeatherSnapshot {
    /// The next rain or snow in the hours ahead: its word and when it starts, to five minutes. Nil when nothing comes,
    /// when it already falls, and without a forecast. Home's one line reads it too.
    var nextFall: (word: String, from: Date)? {
        guard missing == nil, !LookoutNight.falls(kind) else { return nil }
        let hour = (ahead.isEmpty ? hours : ahead).first { LookoutNight.falls($0.kind) }
        var from = hour?.date
        var snow = hour.map { LookoutNight.isSnow($0.kind) } ?? false
        // Near by, the quarter hours know better than the hour.
        if let plan, case let .starts(date) = plan.rain, date > now {
            from = min(date, from ?? date)
            snow = plan.wetToday == nil ? snow : plan.wetIsSnow
        }
        return from.map { (snow ? "Snow" : "Rain", WeatherWords.toFiveMinutes($0)) }
    }
}

// MARK: - Words

extension WeatherWords {
    static func toFiveMinutes(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 300).rounded() * 300)
    }

    /// To the nearest five minutes, "3:45 pm": a quarter-hour forecast is no better than that.
    static func about(_ date: Date, calendar: Calendar = .current) -> String {
        HouseTime.clock(toFiveMinutes(date), calendar: calendar)
    }

    /// How long until then, "in 45 min" (sheet 416). A forecast keeps to five minutes even in the last fifteen.
    private static func soon(_ date: Date, now: Date, calendar: Calendar) -> String {
        let steps = max((date.timeIntervalSince(now) / 300).rounded(), 1)
        // The second keeps a whole number of minutes from being counted one short.
        return HouseTime.near(now.addingTimeInterval(steps * 300 + 1), now: now, calendar: calendar).words
    }

    /// Whether the line under the glass can't wait behind the hint on how to touch it: a warning, rain on its way, bad
    /// air, an old forecast, or a sample that has to say it is one.
    static func captionIsUrgent(_ snapshot: WeatherSnapshot) -> Bool {
        if snapshot.isSample || snapshot.now.timeIntervalSince(snapshot.fetchedAt) > 90 * 60 {
            return true
        }
        guard let plan = snapshot.plan else { return false }
        if plan.alert != nil || plan.badAir != nil {
            return true
        }
        return switch plan.rain {
        case .starts: true
        case .stops: LookoutNight.falls(snapshot.kind)
        default: false
        }
    }

    /// The Lookout's one line under the glass: what the glass doesn't show. Nil says nothing is worth it.
    static func planLine(_ snapshot: WeatherSnapshot, calendar: Calendar = .current) -> [String]? {
        guard let plan = snapshot.plan else { return nil }
        if let alert = plan.alert {
            return alert.ends.map { ends in
                let day = calendar.isDate(ends, inSameDayAs: snapshot.now) ? "" : "\(weekday(ends, calendar: calendar)) "
                return ["\(alert.name) until \(day)\(hour(ends, calendar: calendar))", alert.name]
            } ?? [alert.name]
        }
        let falls = LookoutNight.isSnow(snapshot.kind) ? "Snow" : "Rain"
        switch plan.rain {
        case let .starts(date):
            return ["\(plan.wetIsSnow ? "Snow" : "Rain") starts \(soon(date, now: snapshot.now, calendar: calendar))"]
        case let .stops(date) where LookoutNight.falls(snapshot.kind):
            return ["\(falls) stops \(soon(date, now: snapshot.now, calendar: calendar))"]
        default: break
        }
        if let air = plan.badAir {
            let word = air.index > 150 ? "Bad air" : "Hazy air"
            return [
                air.clears
                    .map { "\(word), better from \(hour($0, calendar: calendar))" } ?? "\(word) for the rest of today",
                word,
            ]
        }
        return movedLine(plan).map { [$0] } ?? yesterdayLine(plan).map { [$0] }
    }

    /// "11° warmer than this time yesterday", "About the same as yesterday"; nil without a yesterday.
    static func yesterdayLine(_ plan: WeatherPlan) -> String? {
        guard let change = plan.sinceYesterday ?? plan.highSinceYesterday else { return nil }
        guard abs(change) >= 4 else { return "About the same as yesterday" }
        let than = plan.sinceYesterday == nil ? "yesterday" : "this time yesterday"
        return "\(degrees(abs(change))) \(change > 0 ? "warmer" : "colder") than \(than)"
    }

    /// What moved since yesterday's forecast; nil when nothing did.
    static func movedLine(_ plan: WeatherPlan) -> String? {
        switch plan.moved {
        case .rainAdded: "Rain that wasn’t in yesterday’s forecast"
        case .rainGone: "Yesterday’s forecast had rain, now it stays dry"
        case let .rain(hours):
            "Rain \(abs(hours)) hours \(hours > 0 ? "sooner" : "later") than forecast yesterday"
        case let .degrees(change):
            "\(degrees(abs(change))) \(change > 0 ? "warmer" : "colder") than forecast yesterday"
        case nil: nil
        }
    }

    /// Now's two lines beside the switcher: what to take, then the one thing about the air or the sun that changes
    /// what he wears. At most 150 pt each.
    static func takeLines(_ snapshot: WeatherSnapshot, _ plan: WeatherPlan, calendar: Calendar) -> [String] {
        let first = if LookoutNight.isSnow(snapshot.kind) {
            "Wear boots"
        } else if isWet(snapshot.kind) {
            if case let .stops(date) = plan.rain {
                "Umbrella to \(about(date, calendar: calendar))"
            } else {
                "Take the umbrella"
            }
        } else if let wet = plan.wetToday {
            "\(plan.wetIsSnow ? "Boots" : "Umbrella") by \(about(wet, calendar: calendar))"
        } else {
            snapshot.night ? "No umbrella tonight" : "No umbrella today"
        }
        func warm(_ fahrenheit: Int, _ celsius: Int) -> Int {
            snapshot.fahrenheit ? fahrenheit : celsius
        }
        let second = if let air = plan.badAir {
            air.index > 150 ? "Bad air, stay in" : "Hazy air"
        } else if snapshot.feelsLike >= warm(95, 35) {
            "Keep to the shade"
        } else if plan.coldest <= warm(32, 0) {
            "Wrap up warm"
        } else if let sun = plan.sun {
            sun.start <= snapshot.now ? "Sunscreen to \(hour(sun.end, calendar: calendar))"
                : "Sunscreen by \(hour(sun.start, calendar: calendar))"
        } else if plan.coldest <= warm(55, 13) {
            "Bring a layer"
        } else if snapshot.wind >= warm(18, 29) {
            "Gusty out there"
        } else if plan.mugginess == .muggy {
            "Muggy out"
        } else {
            snapshot.night ? "Mild night out" : plan.walk.map { $0.isToday && $0.start <= snapshot.now } == true
                ? "Good for a walk" : "Mild out"
        }
        return [first, second]
    }

    // MARK: The Outside door

    /// "4 pm", or "now" in the hour he is in.
    private static func from(_ window: WeatherPlan.Window, now: Date, calendar: Calendar) -> String {
        window.start <= now ? "Now" : hour(window.start, calendar: calendar)
    }

    /// What changes when the best hours are over, so he knows why they end; nil when nothing much does.
    private static func afterwards(_ walk: WeatherPlan.Window, _ snapshot: WeatherSnapshot) -> String? {
        let hours = snapshot.ahead.isEmpty ? snapshot.hours : snapshot.ahead
        if let wet = snapshot.plan?.wetToday, wet >= walk.start, wet <= walk.end.addingTimeInterval(3600) {
            return snapshot.plan?.wetIsSnow == true ? "Snow after that" : "Rain after that"
        }
        guard let next = hours.first(where: { $0.date >= walk.end }) else { return nil }
        if next.isNight, !snapshot.night {
            return "Dark after that"
        }
        if let sun = snapshot.plan?.sun, sun.start > walk.start, sun.contains(walk.end) {
            return "Strong sun after that"
        }
        guard let last = hours.last(where: { $0.date < walk.end }) else { return nil }
        let change = next.temperature - last.temperature
        guard abs(change) >= (snapshot.fahrenheit ? 3 : 2) else { return nil }
        return change > 0 ? "Warmer after that" : "Colder after that"
    }

    /// "Until 1 pm" once they have begun, "4 to 6:30 pm", "11 am to 1 pm", "10 am to 12:30". Each fits its line whole.
    private static func span(_ window: WeatherPlan.Window, now: Date, calendar: Calendar) -> String {
        let end = about(window.end, calendar: calendar)
        guard window.start > now else { return "Until \(end)" }
        let start = hour(window.start, calendar: calendar)
        let sameHalf = start.suffix(2) == end.suffix(2) && calendar.isDate(window.start, inSameDayAs: window.end)
        // With minutes in it the last "pm" is left out: the "am" before it already tells.
        return sameHalf ? "\(start.dropLast(3)) to \(end)" : "\(start) to \(end.contains(":") ? "\(end.dropLast(3))" : end)"
    }

    private static func flaw(_ flaw: OutsideWindow.Flaw) -> String {
        switch flaw {
        case .rain: "it may rain"
        case .hot: "warm"
        case .cold: "cold"
        case .wind: "windy"
        case .sun: "strong sun"
        case .air: "hazy air"
        case .dark: "dark"
        }
    }

    static func insideWord(_ flaw: OutsideWindow.Flaw?) -> String {
        switch flaw {
        case .rain: "Wet until evening"
        case .hot: "Too hot until evening"
        case .cold: "Too cold until evening"
        case .wind: "Too windy until evening"
        case .air: "Bad air until evening"
        default: "No good hour in the forecast"
        }
    }

    /// Why there is no good hour: a severe warning first, then the weather.
    private static func stayIn(_ plan: WeatherPlan, calendar _: Calendar) -> String {
        guard let alert = plan.alert, alert.severity >= .severe else { return insideWord(plan.inside) }
        return alert.name
    }

    /// The door's line, which the dial shows too.
    static func outsideLine(_ snapshot: WeatherSnapshot, _ plan: WeatherPlan, calendar: Calendar = .current) -> String {
        guard let walk = plan.walk else { return stayIn(plan, calendar: calendar) }
        let end = about(walk.end, calendar: calendar)
        guard walk.isToday else { return "Best tomorrow, \(hour(walk.start, calendar: calendar)) to \(end)" }
        return walk.start <= snapshot.now ? "Good now, until \(end)"
            : "Best \(hour(walk.start, calendar: calendar)) to \(end)"
    }

    static func outsideRows(_ snapshot: WeatherSnapshot, _ plan: WeatherPlan,
                            calendar: Calendar = .current) -> [LevelRow]
    {
        var rows: [LevelRow] = []
        func add(_ title: String, _ value: String, _ unit: String = "", _ sub: String) {
            rows.append(LevelRow(id: "outside.\(rows.count)", title: title, value: value, unit: unit, sub: sub))
        }
        func time(_ title: String, _ date: Date, _ sub: String) {
            let parts = about(date, calendar: calendar).split(separator: " ")
            date <= snapshot.now ? add(title, "Now", "", sub) : add(title, String(parts[0]), String(parts[1]), sub)
        }
        for (title, window) in [("Walk", plan.walk), ("Run", plan.run)] {
            guard let window else {
                add(title, "Stay in", "", stayIn(plan, calendar: calendar))
                continue
            }
            let day = window.isToday ? "Until" : "Tomorrow, until"
            let warned = plan.alert?.holds(at: window.start) == true
            let notes = warned ? ", warning out" : window.flaws.first.map { ", \(flaw($0))" } ?? ""
            time(title, window.start,
                 "\(day) \(about(window.end, calendar: calendar)), feels \(degrees(window.feels))\(notes)")
        }
        if let wet = plan.wetToday, !LookoutNight.falls(snapshot.kind) {
            time(plan.wetIsSnow ? "Boots" : "Umbrella", wet, "Dry before that")
        } else {
            let (falls, snow) = (LookoutNight.falls(snapshot.kind), LookoutNight.isSnow(snapshot.kind))
            add(snow ? "Boots" : "Umbrella", falls ? "Now" : "No", "",
                falls ? (snow ? "Snow is falling" : "It is raining") : "Dry for the rest of the day")
        }
        if let sun = plan.sun {
            time("Sunscreen", sun.start, "Until \(hour(sun.end, calendar: calendar))")
        } else {
            add("Sunscreen", "No", "", snapshot.night ? "The sun is down" : "The sun is weak from here on")
        }
        if let change = plan.sinceYesterday ?? plan.highSinceYesterday {
            let same = abs(change) < 4
            add("Yesterday", same ? "Same" : "\(abs(change))", same ? "" : "\u{00B0}",
                same ? "About what it was" : "\(change > 0 ? "Warmer" : "Colder") now than it was")
        }
        if let moved = movedLine(plan) {
            add("Forecast", "Changed", "", moved)
        }
        return rows
    }

    /// The dial's short lines: "Walk 4 pm", "Run now", "Sunscreen 11 am". Its label says when they are tomorrow's.
    static func outsideLines(_ snapshot: WeatherSnapshot, calendar: Calendar = .current) -> [String] {
        guard let plan = snapshot.plan else { return [] }
        func line(_ title: String, _ window: WeatherPlan.Window?) -> String {
            guard let window else { return "\(title), stay in" }
            return "\(title) \(from(window, now: snapshot.now, calendar: calendar).lowercased())"
        }
        let burning = plan.sun.map {
            "Sunscreen \($0.start <= snapshot.now ? "now" : hour($0.start, calendar: calendar))"
        }
        return [line("Walk", plan.walk), line("Run", plan.run), burning ?? "No sunscreen"]
    }

    /// The widget's card for the best hours; nil when there is none today.
    static func outsideCard(_ snapshot: WeatherSnapshot, calendar: Calendar) -> LookoutCard? {
        guard let walk = snapshot.plan?.walk, walk.isToday else { return nil }
        let warned = snapshot.plan?.alert?.holds(at: walk.start) == true
        let note = warned ? ", warning out" : walk.flaws.first.map { ", \(flaw($0))" } ?? ", dry"
        return LookoutCard(
            id: "outside",
            header: walk.start > snapshot.now ? "Best outside" : "Best outside now",
            big: span(walk, now: snapshot.now, calendar: calendar),
            bigIsNumber: false,
            unit: nil,
            middle: "Feels \(degrees(walk.feels))\(note)",
            small: afterwards(walk, snapshot) ?? "",
            opens: .outside,
            wet: false
        )
    }
}
