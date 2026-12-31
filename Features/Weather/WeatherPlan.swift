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
        case rainAdded(Date), rainGone, rain(to: Date, hoursSooner: Int)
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
    /// The first hour today that something falls, and the coldest it feels until 10 pm.
    var wetToday: Date?
    var coldest: Int

    init(_ report: WeatherReport, now: Date, fahrenheit: Bool, calendar: Calendar) {
        func degrees(_ celsius: Double) -> Int {
            Int((fahrenheit ? WeatherUnits.fahrenheit(celsius) : celsius).rounded())
        }
        func difference(_ celsius: Double) -> Int {
            Int((fahrenheit ? celsius * 9 / 5 : celsius).rounded())
        }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        func window(_ outing: Outing) -> Window? {
            let today = report.outside(outing, from: now, calendar: calendar)
            return (today ?? report.outside(outing, from: tomorrow, calendar: calendar)).map {
                Window(start: $0.start, end: $0.end, feels: degrees($0.feelsC), flaws: $0.flaws, isToday: today != nil)
            }
        }
        rain = report.rainSoon(at: now)
        alert = report.alerts?.first { $0.holds(at: now) }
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
            case let .rainAdded(date): .rainAdded(date)
            case .rainGone: .rainGone
            case let .rainMoved(date, hours): .rain(to: date, hoursSooner: hours)
            case let .temperature(celsius): .degrees(difference(celsius))
            }
        }
        let left = report.hourly.filter { $0.time > now && calendar.isDate($0.time, inSameDayAs: now) }
        wetToday = left.first { $0.condition.isPrecipitation }?.time
        coldest = degrees(left.filter { calendar.component(.hour, from: $0.time) <= 22 }.map(\.apparentC).min()
            ?? report.now.apparentC)
    }
}

// MARK: - Words

extension WeatherWords {
    /// To the nearest five minutes, "3:45 pm": a quarter-hour forecast is no better than that.
    static func about(_ date: Date, calendar: Calendar = .current) -> String {
        let at = clock(Date(timeIntervalSinceReferenceDate:
            (date.timeIntervalSinceReferenceDate / 300).rounded() * 300), calendar: calendar)
        return "\(at.time) \(at.half)"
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
            let next = snapshot.hours.first { LookoutNight.falls($0.kind) }
            let what = next.map { LookoutNight.isSnow($0.kind) } == true ? "Snow" : "Rain"
            return ["\(what) starts around \(about(date, calendar: calendar))"]
        case let .stops(date) where LookoutNight.falls(snapshot.kind):
            return ["\(falls) stops around \(about(date, calendar: calendar))"]
        default: break
        }
        return movedLine(plan, calendar: calendar).map { [$0] } ?? yesterdayLine(plan).map { [$0] }
    }

    /// "11° warmer than this time yesterday", "About the same as yesterday"; nil without a yesterday.
    static func yesterdayLine(_ plan: WeatherPlan) -> String? {
        guard let change = plan.sinceYesterday ?? plan.highSinceYesterday else { return nil }
        guard abs(change) >= 4 else { return "About the same as yesterday" }
        let than = plan.sinceYesterday == nil ? "yesterday" : "this time yesterday"
        return "\(degrees(abs(change))) \(change > 0 ? "warmer" : "colder") than \(than)"
    }

    /// What moved since yesterday's forecast; nil when nothing did.
    static func movedLine(_ plan: WeatherPlan, calendar: Calendar = .current) -> String? {
        switch plan.moved {
        case let .rainAdded(date): "Rain at \(hour(date, calendar: calendar)), not forecast yesterday"
        case .rainGone: "Yesterday’s forecast had rain, now it stays dry"
        case let .rain(date, hours):
            "Rain at \(hour(date, calendar: calendar)), \(abs(hours)) hours \(hours > 0 ? "sooner" : "later") than forecast"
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
            "Umbrella by \(hour(wet, calendar: calendar))"
        } else {
            snapshot.night ? "No umbrella tonight" : "No umbrella today"
        }
        func warm(_ fahrenheit: Int, _ celsius: Int) -> Int {
            snapshot.fahrenheit ? fahrenheit : celsius
        }
        let second = if snapshot.feelsLike >= warm(95, 35) {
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
            snapshot.night ? "Mild night out" : "Good for a walk"
        }
        return [first, second]
    }

    // MARK: The Outside door

    /// "4 pm", or "now" in the hour he is in.
    private static func from(_ window: WeatherPlan.Window, now: Date, calendar: Calendar) -> String {
        window.start <= now ? "Now" : hour(window.start, calendar: calendar)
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

    /// The door's line, which the dial shows too.
    static func outsideLine(_ snapshot: WeatherSnapshot, _ plan: WeatherPlan, calendar: Calendar = .current) -> String {
        guard let walk = plan.walk else { return insideWord(plan.inside) }
        let end = hour(walk.end, calendar: calendar)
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
            let parts = hour(date, calendar: calendar).split(separator: " ")
            date <= snapshot.now ? add(title, "Now", "", sub) : add(title, String(parts[0]), String(parts[1]), sub)
        }
        for (title, window) in [("Walk", plan.walk), ("Run", plan.run)] {
            guard let window else {
                add(title, "Stay in", "", insideWord(plan.inside))
                continue
            }
            let day = window.isToday ? "Until" : "Tomorrow, until"
            let notes = window.flaws.prefix(1).map { ", \(flaw($0))" }.joined()
            time(title, window.start,
                 "\(day) \(hour(window.end, calendar: calendar)), feels \(degrees(window.feels))\(notes)")
        }
        if let wet = plan.wetToday, !LookoutNight.falls(snapshot.kind) {
            time("Umbrella", wet, "Dry before that")
        } else {
            let falls = LookoutNight.falls(snapshot.kind)
            add("Umbrella", falls ? "Now" : "No", "", falls ? "It is coming down" : "Dry for the rest of the day")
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
        if let moved = movedLine(plan, calendar: calendar) {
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
        let note = walk.flaws.first.map { ", \(flaw($0))" } ?? ", dry"
        return LookoutCard(
            id: "outside",
            header: "Best outside",
            big: from(walk, now: snapshot.now, calendar: calendar),
            bigIsNumber: false,
            unit: nil,
            middle: "until \(hour(walk.end, calendar: calendar))",
            small: "Feels \(degrees(walk.feels))\(note)",
            opens: .outside,
            wet: false
        )
    }
}
