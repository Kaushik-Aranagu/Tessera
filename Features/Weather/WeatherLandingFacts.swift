import Foundation
import TesseraCore

// The Weather landing's facts (sheet 243 on the landing contract), the pure part: what the sky is now, the next
// hours, the week and the air, and every line the page says, longest form first. No city is ever named here.
//
// The live forecast is `LiveWeather` (Open-Meteo). Without one the landing reads the same deterministic sample the Home
// mosaic reads (`SampleWeatherSource`) and says so, with the reason, in its brief. Both become the same
// `WeatherReport`.

/// The rules the live source must keep: free Open-Meteo only, the coordinate rounded to 0.1 degree before it leaves
/// the phone, one fetch per 30 minutes. Nothing keeps the coordinate; no city is looked up or shown.
enum WeatherFetchRules {
    static let host = "api.open-meteo.com"
    static let cacheLife: TimeInterval = 30 * 60

    /// 0.1 degree, about 11 km: the only precision that ever leaves the phone.
    static func rounded(_ degrees: Double) -> Double {
        (degrees * 10).rounded() / 10
    }

    static func isFresh(fetchedAt: Date?, now: Date) -> Bool {
        guard let fetchedAt else { return false }
        let age = now.timeIntervalSince(fetchedAt)
        return age >= 0 && age < cacheLife
    }
}

/// One hour of the forecast.
struct WeatherHour: Equatable {
    let date: Date
    let temperature: Int
    let kind: WeatherKind
    var isNight = false
    /// 0 to 100; nil when the source gave none.
    var rainChance: Int?
    var wind: Int?
}

/// One day of the week.
struct WeatherDay: Equatable {
    let date: Date
    let high: Int
    let low: Int
    let kind: WeatherKind
    /// 0 to 100; nil when the source gave none.
    var rainChance: Int?
}

/// What the landing is drawn from.
struct WeatherSnapshot: Equatable {
    var now: Date
    var temperature: Int
    var feelsLike: Int
    var high: Int
    var low: Int
    var fahrenheit: Bool
    var kind: WeatherKind
    var hours: [WeatherHour]
    var week: [WeatherDay]
    /// "good", "fair", "poor".
    var air: String
    var uvIndex: Int
    var wind: Int
    var isSample: Bool
    var fetchedAt: Date
    /// Whether the sun is up, from the forecast; nil goes by the clock.
    var isDay: Bool?
    /// Tonight, the air and the sun and moon; nil leaves the Tonight and Sky doors out.
    var extras: WeatherExtras?
    /// The hours past the ones the pages list, through tomorrow morning, for the glass. Empty goes by `hours`.
    var ahead: [WeatherHour] = []
    /// What it means for his day; nil leaves the Outside door out.
    var plan: WeatherPlan?
    /// Why there is no forecast at all. The page then shows the sky for the hour and says nothing about the weather:
    /// every number here is empty, not zero.
    var missing: Missing?

    enum Missing: Equatable {
        /// He hasn't said the phone may know where he is.
        case place
        case forecast
        /// Being fetched: nothing is said for the first half second, so the page never flashes a message.
        case waiting
        case loading
    }

    var night: Bool {
        isDay.map { !$0 } ?? WeatherKind.isNight(at: now)
    }

    /// No forecast: a plain sky by the clock alone.
    static func empty(_ missing: Missing, now: Date, fahrenheit: Bool) -> WeatherSnapshot {
        WeatherSnapshot(now: now, temperature: 0, feelsLike: 0, high: 0, low: 0, fahrenheit: fahrenheit, kind: .clear,
                        hours: [], week: [], air: "", uvIndex: 0, wind: 0, isSample: false, fetchedAt: now,
                        missing: missing)
    }
}

extension WeatherWords {
    /// The one line under the room's name when there is no forecast; nil says nothing yet.
    static func missingLine(_ missing: WeatherSnapshot.Missing) -> String? {
        switch missing {
        case .place: "Your sky needs a place"
        case .forecast: "No forecast yet"
        case .waiting: nil
        case .loading: "Getting your sky"
        }
    }
}

/// The sample snapshot, built on the mosaic's `SampleWeatherSource` so Home and the room never disagree.
@MainActor
enum WeatherSample {
    private static var cached: WeatherSnapshot?

    /// One snapshot per 30 minutes, like the live source will keep.
    static func snapshot(now: Date, fahrenheit: Bool = Locale.current.measurementSystem == .us,
                         calendar: Calendar = .current) -> WeatherSnapshot
    {
        if let cached, cached.fahrenheit == fahrenheit, WeatherFetchRules.isFresh(
            fetchedAt: cached.fetchedAt,
            now: now
        ) {
            var kept = cached
            kept.now = now
            return kept
        }
        let made = make(now: now, fahrenheit: fahrenheit, calendar: calendar)
        cached = made
        return made
    }

    static func make(now: Date, fahrenheit: Bool, calendar: Calendar = .current) -> WeatherSnapshot {
        let report = report(now: now, calendar: calendar)
        guard var made = WeatherSnapshot(report: report, now: now, fahrenheit: fahrenheit, isSample: true,
                                         calendar: calendar)
        else { preconditionFailure("the sample always holds the hours ahead") }
        // The mosaic's own rounding, so Home and the room never disagree.
        let reading = SampleWeatherSource(fahrenheit: fahrenheit).reading(now: now)
        made.temperature = reading?.temperature ?? made.temperature
        return made
    }

    /// The sample as a report: the mosaic's hours and highs, with rain, wind, air, sun and moon to match.
    static func report(now: Date, calendar: Calendar = .current) -> WeatherReport {
        let source = SampleWeatherSource(fahrenheit: false)
        let day = calendar.ordinality(of: .day, in: .era, for: now) ?? 0
        let today = calendar.startOfDay(for: now)
        let hourStart = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        let wind = Double(8 + (day * 3) % 14)
        func condition(_ date: Date) -> WeatherCondition {
            WeatherCondition(rawValue: kind(for: date, now: now, calendar: calendar).rawValue) ?? .partlyCloudy
        }
        // Core's own sample, with every hour and day set to the mosaic's.
        var made = SampleWeather.forecast(now: now, calendar: calendar)
        for step in made.hourly.indices {
            let date = calendar.date(byAdding: .hour, value: step, to: hourStart) ?? now
            let hour = calendar.component(.hour, from: date)
            let celsius = Double(source.reading(now: date)?.temperature ?? 0)
            let sky = condition(date)
            made.hourly[step].time = date
            made.hourly[step].condition = sky
            made.hourly[step].isDay = !WeatherKind.isNight(at: date, calendar: calendar)
            made.hourly[step].temperatureC = celsius
            made.hourly[step].apparentC = celsius - 1
            made.hourly[step].precipitationChance = sky.isPrecipitation ? 90 : (sky == .overcast ? 20 : 5)
            made.hourly[step].windKph = wind
            made.hourly[step].gustKph = wind + (step < 5 ? 12 : 4)
            made.hourly[step].uvIndex = (8 ..< 18).contains(hour) ? Double(max(1, 6 - abs(13 - hour))) : 0
            made.hourly[step].humidity = min(58 + step, 88)
            made.hourly[step].pressureHpa = 1013 - Double(step) * 0.3
            made.hourly[step].dewPointC = celsius - 8
            made.hourly[step].precipitationMm = sky.isPrecipitation ? 1.2 : 0
        }
        let highs = source.reading(now: now)?.week ?? Array(repeating: 0, count: 7)
        for (offset, high) in highs.enumerated() where made.daily.indices.contains(offset) {
            let date = calendar.date(byAdding: .day, value: offset, to: today) ?? today
            let noon = calendar.date(byAdding: .hour, value: 13, to: date) ?? date
            let sky = WeatherCondition(rawValue: dayKind(noon, calendar: calendar).rawValue) ?? .partlyCloudy
            made.daily[offset].date = date
            made.daily[offset].condition = sky
            made.daily[offset].highC = Double(high)
            made.daily[offset].lowC = Double(high - 7)
            made.daily[offset].apparentHighC = Double(high - 1)
            made.daily[offset].precipitationChance = sky.isPrecipitation ? 90 : 10
            made.daily[offset].gustKph = wind + 12
            made.daily[offset].sunrise = calendar.date(byAdding: .minute, value: 7 * 60 + 24 + offset, to: date)
            made.daily[offset].sunset = calendar.date(byAdding: .minute, value: 18 * 60 + 8 - offset, to: date)
        }
        made.now = WeatherReport.Now(
            condition: condition(now), isDay: !WeatherKind.isNight(at: now, calendar: calendar),
            temperatureC: made.hourly[0].temperatureC, apparentC: made.hourly[0].apparentC, windKph: wind,
            gustKph: wind + 12,
            windFromDegrees: 270, humidity: 58, pressureHpa: 1013
        )
        made.air?.usAQI = day % 5 == 4 ? 62 : 21
        compare(&made, now: now, hourStart: hourStart, calendar: calendar)
        return made
    }

    /// The sample's yesterday, a few degrees cooler, its quarter hours, and yesterday's forecast with the rain later.
    private static func compare(_ made: inout WeatherReport, now _: Date, hourStart: Date, calendar: Calendar) {
        made.earlier = made.hourly.prefix(24).map { hour in
            var hour = hour
            hour.time = calendar.date(byAdding: .day, value: -1, to: hour.time) ?? hour.time
            hour.apparentC -= 5
            return hour
        }
        made.yesterday = made.daily.first.map { day in
            var day = day
            day.date = calendar.date(byAdding: .day, value: -1, to: day.date) ?? day.date
            day.apparentHighC -= 5
            return day
        }
        let hours = made.hourly
        made.quarters = (0 ..< 12).map { step in
            let start = hourStart.addingTimeInterval(Double(step) * 900)
            let falls = hours.last { $0.time <= start }?.condition.isPrecipitation == true
            return .init(start: start, mm: falls ? 0.4 : 0)
        }
        made.dayBefore = hours.prefix(24).enumerated().map { index, hour in
            .init(time: hour.time, temperatureC: hour.temperatureC,
                  precipitationMm: index >= 2 ? hours[index - 2].precipitationMm ?? 0 : 0)
        }
    }

    /// The day's sky from the mosaic's rule, then the change it says is coming a few hours on.
    private static func kind(for date: Date, now: Date, calendar: Calendar) -> WeatherKind {
        let base = dayKind(now, calendar: calendar)
        let ahead = calendar.dateComponents([.hour], from: now, to: date).hour ?? 0
        let day = calendar.ordinality(of: .day, in: .era, for: now) ?? 0
        switch base {
        case .rain: return ahead >= 3 ? .partlyCloudy : .rain
        case .snow: return ahead >= 5 ? .mainlyClear : .snow
        default:
            // The mosaic's clear days bring rain about four hours on, every other day.
            if day % 2 == 0, ahead >= 4, ahead < 7 {
                return .rain
            }
            return base
        }
    }

    private static func dayKind(_ date: Date, calendar: Calendar) -> WeatherKind {
        let day = calendar.ordinality(of: .day, in: .era, for: date) ?? 0
        if day % 7 == 3 {
            return .rain
        }
        if day % 11 == 5 {
            return .snow
        }
        return [WeatherKind.clear, .partlyCloudy, .mainlyClear, .overcast][day % 4]
    }
}

/// Every word and line the landing says.
enum WeatherWords {
    /// The keystone word, longest first ("Partly cloudy", then "Cloudy").
    static func condition(_ kind: WeatherKind, night: Bool) -> [String] {
        switch kind {
        case .clear: [night ? "Clear" : "Sunny"]
        case .mainlyClear: ["Mostly clear", "Clear"]
        case .partlyCloudy: ["Partly cloudy", "Cloudy"]
        case .overcast: ["Overcast", "Grey"]
        case .fog: ["Fog"]
        case .drizzle: ["Drizzle"]
        case .rain: ["Rain"]
        case .heavyRain: ["Heavy rain", "Rain"]
        case .freezingDrizzle: ["Freezing drizzle", "Ice"]
        case .freezingRain: ["Freezing rain", "Ice"]
        case .snow: ["Snow"]
        case .heavySnow: ["Heavy snow", "Snow"]
        case .snowGrains: ["Snow grains", "Snow"]
        case .thunderstorm: ["Thunderstorm", "Storm"]
        case .thunderstormHail: ["Hail"]
        }
    }

    static func name(_ kind: WeatherKind, night: Bool) -> String {
        condition(kind, night: night)[0]
    }

    /// The shortest word, for the dial's 150 pt fact lines ("cloudy", "ice").
    static func short(_ kind: WeatherKind, night: Bool) -> String {
        condition(kind, night: night).last ?? name(kind, night: night)
    }

    static func isWet(_ kind: WeatherKind) -> Bool {
        switch kind {
        case .drizzle, .rain, .heavyRain, .freezingDrizzle, .freezingRain, .thunderstorm, .thunderstormHail: true
        default: false
        }
    }

    /// "4 pm", "12 am": the house hour.
    static func hour(_ date: Date, calendar: Calendar = .current) -> String {
        HouseTime.clock(minuteOfDay: calendar.component(.hour, from: date) * 60)
    }

    static func degrees(_ value: Int) -> String {
        "\(value)°"
    }

    /// The first change of sky in the next hours: "Rain from 4 pm" / "Dry by 7 pm" / nil.
    static func change(_ snapshot: WeatherSnapshot, calendar: Calendar = .current) -> String? {
        let nowWet = isWet(snapshot.kind)
        if nowWet {
            guard let dry = snapshot.hours.first(where: { !isWet($0.kind) }) else { return nil }
            return "dry by \(hour(dry.date, calendar: calendar))"
        }
        guard let wet = snapshot.hours.first(where: { isWet($0.kind) }) else { return nil }
        return "\(name(wet.kind, night: false).lowercased()) from \(hour(wet.date, calendar: calendar))"
    }

    /// The header line, longest first: never wraps, never ellipsizes (FitLine picks).
    static func stateLine(_ snapshot: WeatherSnapshot, calendar: Calendar = .current) -> [String] {
        let now = degrees(snapshot.temperature)
        let feels = "feels like \(degrees(snapshot.feelsLike))"
        let range = "high \(degrees(snapshot.high)), low \(degrees(snapshot.low))"
        var forms: [String] = []
        if let change = change(snapshot, calendar: calendar) {
            forms.append("\(now), \(feels), \(range), \(change)".capitalizedFirst)
            forms.append("\(now), \(range), \(change)")
            forms.append("\(now), \(change)")
        }
        forms.append("\(now), \(feels), \(range)")
        forms.append("\(now), \(range)")
        forms.append("\(now) now")
        return forms.sorted { $0.count > $1.count }
    }

    /// The brief at 612: when it changes, plainly; a sample says it is one.
    static func brief(_ snapshot: WeatherSnapshot, calendar: Calendar = .current) -> (lead: String, rest: String) {
        briefForms(snapshot, calendar: calendar)[0]
    }

    /// The brief's forms, longest first; the last always fits at AX5.
    static func briefForms(_ snapshot: WeatherSnapshot, calendar: Calendar = .current) -> [(
        lead: String,
        rest: String
    )] {
        if snapshot.isSample {
            return [("Sample sky", " until the live forecast is on"), ("Sample sky", "")]
        }
        if snapshot.now.timeIntervalSince(snapshot.fetchedAt) > 90 * 60 {
            let day = calendar.isDate(snapshot.fetchedAt, inSameDayAs: snapshot.now) ? "" : " yesterday"
            let from = hour(snapshot.fetchedAt, calendar: calendar) + day
            return [("Forecast from \(from)", ", no newer one yet"), ("Forecast from \(from)", "")]
        }
        if let lines = planLine(snapshot, calendar: calendar) {
            return lines.map { ($0, "") }
        }
        if let change = change(snapshot, calendar: calendar) {
            return [(change.capitalizedFirst, "")]
        }
        return [("Steady", " for the next 12 hours"), ("Steady", "")]
    }

    static func windUnit(_ fahrenheit: Bool) -> String {
        fahrenheit ? "mph" : "km/h"
    }

    /// The Air door's lines.
    static func airLines(_ snapshot: WeatherSnapshot) -> [String] {
        (snapshot.air.isEmpty ? [] : ["Air is \(snapshot.air)"]) + [
            "UV \(snapshot.uvIndex)",
            "Wind \(snapshot.wind) \(windUnit(snapshot.fahrenheit))",
        ]
    }

    /// The Hours door: the next three hours, one line each ("4 pm 58° rain").
    static func hourLines(_ snapshot: WeatherSnapshot, calendar: Calendar = .current) -> [String] {
        snapshot.hours.prefix(3).map {
            "\(hour($0.date, calendar: calendar)) \(degrees($0.temperature)) \(short($0.kind, night: $0.isNight).lowercased())"
        }
    }

    /// The Week door: only the notable days, by name ("Saturday rain").
    static func weekLines(_ snapshot: WeatherSnapshot, calendar: Calendar = .current) -> [String] {
        let days = snapshot.week.dropFirst()
        let notable = days.filter { $0.kind != snapshot.kind && $0.kind != .clear }
        let picked = (notable.isEmpty ? Array(days.prefix(2)) : Array(notable.prefix(3)))
        return picked.map { day in
            let weekday = calendar.weekdaySymbols[calendar.component(.weekday, from: day.date) - 1]
            return "\(weekday) \(short(day.kind, night: false).lowercased())"
        }
    }

    /// Every line the page can show, for the no-city test.
    static func allLines(_ snapshot: WeatherSnapshot) -> [String] {
        let brief = brief(snapshot)
        return stateLine(snapshot) + [brief.lead + brief.rest] + airLines(snapshot) + hourLines(snapshot)
            + weekLines(snapshot) + condition(snapshot.kind, night: snapshot.night)
    }
}

/// The on-phone Rain alert switch (243): kept in UserDefaults on this phone only, never in a backup. The live source
/// schedules the "30 minutes before rain" notice when it lands; until then the switch only remembers his choice.
extension WeatherWords {
    /// The foot's object under "Alert": what it alerts about, and whether it is on.
    static func alertObject(on: Bool) -> String {
        on ? "Rain, on" : "Rain"
    }

    /// Tess's walk line: the dry daylight hour nearest a comfortable temperature in the next hours. Says nothing
    /// about a place; writes nothing.
    static func walkLine(_ snapshot: WeatherSnapshot, calendar: Calendar = .current) -> String {
        if let plan = snapshot.plan {
            guard let walk = plan.walk else { return insideWord(plan.inside) }
            let start = walk.start <= snapshot.now ? "now" : hour(walk.start, calendar: calendar)
            return "Best walk \(walk.isToday ? "" : "tomorrow ")\(start) to \(about(walk.end, calendar: calendar)), "
                + "feels \(degrees(walk.feels))"
        }
        let comfortable = snapshot.fahrenheit ? 65 : 18
        let daylight = snapshot.hours.filter {
            let hour = calendar.component(.hour, from: $0.date)
            return hour >= 6 && hour <= 20 && !isWet($0.kind)
        }
        guard let best = daylight.min(by: {
            abs($0.temperature - comfortable) != abs($1.temperature - comfortable)
                ? abs($0.temperature - comfortable) < abs($1.temperature - comfortable) : $0.date < $1.date
        }) else {
            return "No dry daylight hour for a walk soon"
        }
        return "Best walk around \(hour(best.date, calendar: calendar)), \(degrees(best.temperature)) and dry"
    }
}

enum WeatherRainAlert {
    static let key = "weather.rainAlert"

    static func isOn(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: key)
    }

    static func set(_ on: Bool, _ defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: key)
    }

    static func receipt(on: Bool) -> String {
        on ? "Rain alert on. You'll hear 30 minutes before rain" : "Rain alert off"
    }
}

private extension String {
    var capitalizedFirst: String {
        prefix(1).uppercased() + dropFirst()
    }
}

// MARK: - Lookout (sheet 283): the sky behind the page, the switcher's needs and the widget's items

/// The page sky, drawn by hour and condition until the photo plates land (256). Two stops (top, then the colour it
/// settles to by 520 pt), each in a light and a dark half, so ink stays readable on it in both looks.
enum LookoutSky {
    enum Hour: Equatable { case dawn, day, dusk, night }

    struct Stops: Equatable {
        let top: UInt32
        let bottom: UInt32
    }

    /// The point down the page where the sky reaches its lower colour; below it the colour holds.
    static let settle: CGFloat = 520

    static func hour(_ date: Date, calendar: Calendar = .current) -> Hour {
        switch calendar.component(.hour, from: date) {
        case 5 ..< 8: .dawn
        case 8 ..< 17: .day
        case 17 ..< 21: .dusk
        default: .night
        }
    }

    /// Wet, grey or snowy skies take over from the hour; clear and broken skies wear the hour's colour.
    static func stops(kind: WeatherKind, hour: Hour, dark: Bool) -> Stops {
        switch kind {
        case .overcast, .fog:
            dark ? Stops(top: 0x2A2D33, bottom: 0x17181B) : Stops(top: 0xD9DCE0, bottom: 0xF1F2F3)
        case .drizzle, .rain, .heavyRain, .freezingDrizzle, .freezingRain, .thunderstorm, .thunderstormHail:
            dark ? Stops(top: 0x1F2933, bottom: 0x121519) : Stops(top: 0xC9D3DC, bottom: 0xECEFF2)
        case .snow, .heavySnow, .snowGrains:
            dark ? Stops(top: 0x262C36, bottom: 0x15181D) : Stops(top: 0xE3E8EE, bottom: 0xF7F8FA)
        case .clear, .mainlyClear, .partlyCloudy:
            switch hour {
            case .dawn: dark ? Stops(top: 0x3A2A35, bottom: 0x1E1A22) : Stops(top: 0xF6DCCB, bottom: 0xF9EFE6)
            case .day: dark ? Stops(top: 0x1E3550, bottom: 0x141C26) : Stops(top: 0xCFE3F5, bottom: 0xF3F7FA)
            case .dusk: dark ? Stops(top: 0x3A2443, bottom: 0x1A1520) : Stops(top: 0xE8D3E6, bottom: 0xF8E9DC)
            case .night: dark ? Stops(top: 0x0E1424, bottom: 0x0A0C12) : Stops(top: 0xD5DAE6, bottom: 0xEEF0F5)
            }
        }
    }

    /// Relative luminance of a colour, for the contrast test (WCAG).
    static func luminance(_ hex: UInt32) -> Double {
        func channel(_ value: UInt32) -> Double {
            let scaled = Double(value) / 255
            return scaled <= 0.03928 ? scaled / 12.92 : pow((scaled + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(hex >> 16 & 0xFF) + 0.7152 * channel(hex >> 8 & 0xFF) + 0.0722 * channel(hex & 0xFF)
    }

    static func contrast(_ first: UInt32, _ second: UInt32) -> Double {
        let (lighter, darker) = (max(luminance(first), luminance(second)), min(luminance(first), luminance(second)))
        return (lighter + 0.05) / (darker + 0.05)
    }
}

/// One widget item's words (the view adds colours).
struct LookoutCard: Equatable {
    enum Opens: Equatable { case hours, outside, week }

    let id: String
    let header: String
    let big: String
    let bigIsNumber: Bool
    let unit: String?
    let middle: String
    /// A second fact, never the one above it. Empty when there is none worth saying.
    var small = ""
    /// The same in fewer words, for the largest text.
    var smallShort: String?
    let opens: Opens
    let wet: Bool
}

extension WeatherWords {
    static let switcher = ["Now", "Tonight", "Tomorrow", "This week"]

    /// Tonight's temperature: the 9 pm hour when the forecast reaches it, else the day's low.
    static func tonight(_ snapshot: WeatherSnapshot, calendar: Calendar = .current) -> Int {
        snapshot.hours.first { calendar.component(.hour, from: $0.date) == 21 }?.temperature ?? snapshot.low
    }

    static func weekday(_ date: Date, calendar: Calendar = .current) -> String {
        calendar.weekdaySymbols[calendar.component(.weekday, from: date) - 1]
    }

    /// The day the week card names: the first notable day after tomorrow, else three days on.
    static func notableDay(_ snapshot: WeatherSnapshot) -> WeatherDay? {
        let later = snapshot.week.dropFirst(2)
        return later.first { $0.kind != snapshot.kind && $0.kind != .clear } ?? later.dropFirst().first ?? later.first
    }

    /// The two needs lines beside the switcher, for each of its words. Never a city.
    static func needs(_ snapshot: WeatherSnapshot, switcher index: Int, calendar: Calendar = .current) -> [String] {
        switch index {
        case 1:
            let night = name(snapshot.hours.first { calendar.component(.hour, from: $0.date) == 21 }?.kind
                ?? snapshot.kind, night: true).lowercased()
            return ["Tonight \(degrees(tonight(snapshot, calendar: calendar)))", "\(night) after dark".capitalizedFirst]
        case 2:
            guard snapshot.week.count > 1 else { return ["Tomorrow", "No forecast yet"] }
            let day = snapshot.week[1]
            return ["Tomorrow \(degrees(day.high))",
                    "Low \(degrees(day.low)), \(short(day.kind, night: false).lowercased())"]
        case 3:
            let lines = weekLines(snapshot, calendar: calendar)
            let warmest = snapshot.week.dropFirst().max { $0.high < $1.high }
            return [lines.first?.capitalizedFirst ?? "A steady week",
                    warmest.map { "High \(degrees($0.high)) \(weekday($0.date, calendar: calendar))" } ?? ""]
        default:
            return careNudges(snapshot, calendar: calendar)
        }
    }

    /// Now's two needs lines (sheets 243 and 255): care nudges, never what the keystone already says (it shows the
    /// temperature, the condition, feels and high, wind, when rain starts and the UV index). First what to carry,
    /// then how to dress or where to be. Short enough for the 150 pt needs slot, so never cut.
    static func careNudges(_ snapshot: WeatherSnapshot, calendar: Calendar = .current) -> [String] {
        if let plan = snapshot.plan {
            return takeLines(snapshot, plan, calendar: calendar)
        }
        let first = if isWet(snapshot.kind) {
            "Take the umbrella"
        } else if let wet = snapshot.hours.prefix(12).first(where: { isWet($0.kind) }) {
            "Umbrella by \(hour(wet.date, calendar: calendar))"
        } else {
            "No umbrella today"
        }
        let second = if !snapshot.night, snapshot.uvIndex >= 6 {
            "Wear sunscreen"
        } else if snapshot.wind >= (snapshot.fahrenheit ? 18 : 29) {
            "Gusty out there"
        } else if snapshot.low <= (snapshot.fahrenheit ? 50 : 10) {
            "Bring a layer"
        } else if snapshot.night {
            "Mild night out"
        } else {
            "Good for a walk"
        }
        return [first, second]
    }

    /// The widget's items (283): what is coming, tonight, and a day to note. Lookout has no strike.
    static func cards(_ snapshot: WeatherSnapshot, alertOn: Bool, calendar: Calendar = .current) -> [LookoutCard] {
        var cards: [LookoutCard] = []
        let wetHour = isWet(snapshot.kind) ? nil : snapshot.hours.first { isWet($0.kind) }
        // With a plan the lines under the title already say when the rain is, so the first item is something else.
        if snapshot.plan != nil {
            if let outside = outsideCard(snapshot, calendar: calendar) {
                cards.append(outside)
            }
        } else if let wetHour {
            cards.append(LookoutCard(id: "coming",
                                     header: "Coming",
                                     big: name(wetHour.kind, night: false),
                                     bigIsNumber: false,
                                     unit: nil,
                                     middle: "from \(hour(wetHour.date, calendar: calendar))",
                                     small: alertOn ? "Rain alert is on" : "Rain alert is off",
                                     smallShort: alertOn ? "Alert is on" : "Alert is off",
                                     opens: .hours, wet: true))
        } else if let change = change(snapshot, calendar: calendar) {
            cards.append(LookoutCard(id: "coming", header: "Coming", big: "Dry", bigIsNumber: false, unit: nil,
                                     middle: change.replacingOccurrences(of: "dry ", with: ""),
                                     small: "Rain until then",
                                     opens: .hours, wet: false))
        } else {
            cards.append(LookoutCard(id: "coming", header: "Coming", big: "Steady", bigIsNumber: false, unit: nil,
                                     middle: "for the next 12 hours",
                                     small: "No rain in the hours ahead", smallShort: "No rain ahead",
                                     opens: .hours, wet: false))
        }
        let nightKind = snapshot.hours.first { calendar.component(.hour, from: $0.date) == 21 }?.kind ?? snapshot.kind
        cards.append(LookoutCard(id: "tonight", header: "Tonight", big: "\(tonight(snapshot, calendar: calendar))",
                                 bigIsNumber: true, unit: "°",
                                 middle: name(nightKind, night: true),
                                 small: "Low \(degrees(snapshot.low)) before morning",
                                 smallShort: "Low \(degrees(snapshot.low))",
                                 opens: .hours,
                                 wet: isWet(nightKind)))
        if let day = notableDay(snapshot) {
            cards.append(LookoutCard(id: "day", header: weekday(day.date, calendar: calendar), big: "\(day.high)",
                                     bigIsNumber: true, unit: "°",
                                     middle: name(day.kind, night: false),
                                     small: "Low \(degrees(day.low))",
                                     opens: .week, wet: isWet(day.kind)))
        }
        return cards
    }
}
