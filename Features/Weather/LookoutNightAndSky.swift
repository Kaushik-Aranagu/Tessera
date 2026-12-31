import Foundation
import TesseraCore

/// What the Tonight, Air and Sky doors read beyond the plain snapshot: worked out once from a `WeatherReport`, in his
/// units. Holds no place and is never stored.
struct WeatherExtras: Equatable {
    /// Tonight: from sunset (or now, once it is dark) to sunrise.
    struct Night: Equatable {
        var rainChance: Int
        /// The first wet hour and the first dry one after it; `rainEnds` is nil when it rains until morning.
        var rainStarts: Date?
        var rainEnds: Date?
        /// Whether it is already raining when the night's first hour starts.
        var wetFromTheStart: Bool
        var wetWord: String
        var low: Int
        var lowAt: Date
        /// The first clear hour after a cloudy or wet start; nil when it starts clear or never clears.
        var clearFrom: Date?
        var clearAllNight: Bool
        var wind: Int
        var gustsEaseAt: Date?
        var gusty: Bool
    }

    struct Sky: Equatable {
        var sunset: Date?
        var sunsetKind: WeatherKind?
        var sunsetIsToday: Bool
        var sunrise: Date?
        var sunriseIsToday: Bool
        var daylightMinutes: Int?
        /// "Two minutes less": tomorrow against today.
        var daylightChange: String?
        var moonValue: String
        var moonLine: String
    }

    var night: Night?
    var sky: Sky
    var windWords: String
    var windKph: Double
    var humidity: Int?
    var humidityWords: String
    /// Inches of mercury or hectopascals, as text.
    var pressure: String?
    var pressureWords: String
    var aqi: Int?
}

extension WeatherSnapshot {
    /// The snapshot a report gives as of `now`: the hours still ahead, the days from today. Nil when the report has
    /// run out of hours.
    init?(report: WeatherReport, now: Date, fahrenheit: Bool, isSample: Bool, calendar: Calendar = .current) {
        func degrees(_ celsius: Double) -> Int {
            Int((fahrenheit ? WeatherUnits.fahrenheit(celsius) : celsius).rounded())
        }
        func speed(_ kph: Double) -> Int {
            Int((fahrenheit ? WeatherUnits.mph(kph) : kph).rounded())
        }
        func kind(_ condition: WeatherCondition) -> WeatherKind {
            WeatherKind(rawValue: condition.rawValue) ?? .overcast
        }
        let hourStart = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        let today = calendar.startOfDay(for: now)
        let ahead = report.hourly.filter { $0.time > now }
        let days = report.daily.filter { $0.date >= today }
        guard !ahead.isEmpty, let first = days.first else { return nil }
        // Once the reading is an hour old, the forecast for this hour is nearer the truth.
        let current = report.hourly.last { $0.time <= now && $0.time >= hourStart }
        let old = now.timeIntervalSince(report.fetchedAt) >= 3600 ? current : nil
        let temperature = degrees(old?.temperatureC ?? report.now.temperatureC)
        let later = ahead.prefix(19).map {
            WeatherHour(date: $0.time, temperature: degrees($0.temperatureC), kind: kind($0.condition),
                        isNight: !$0.isDay, rainChance: $0.precipitationChance, wind: speed($0.windKph))
        }
        let hours = Array(later.prefix(12))
        let todays = hours.filter { calendar.isDate($0.date, inSameDayAs: now) }.map(\.temperature) + [temperature]
        let facts = report.lookoutFacts(at: now, calendar: calendar)
        self.init(
            now: now, temperature: temperature, feelsLike: degrees(old?.apparentC ?? report.now.apparentC),
            high: max(degrees(first.highC), todays.max() ?? temperature),
            low: min(degrees(first.lowC), todays.min() ?? temperature), fahrenheit: fahrenheit,
            kind: kind(old?.condition ?? report.now.condition), hours: hours,
            week: days.map {
                WeatherDay(date: $0.date, high: degrees($0.highC), low: degrees($0.lowC), kind: kind($0.condition),
                           rainChance: $0.precipitationChance)
            },
            air: WeatherWords.airWord(report.air?.usAQI), uvIndex: Int((current?.uvIndex ?? 0).rounded()),
            wind: speed(old?.windKph ?? report.now.windKph), isSample: isSample, fetchedAt: report.fetchedAt,
            isDay: old?.isDay ?? report.now.isDay,
            extras: WeatherExtras(
                night: Self.night(report, now: now, calendar: calendar, degrees: degrees, speed: speed, kind: kind),
                sky: Self.sky(report, facts: facts, now: now, calendar: calendar, kind: kind),
                windWords: facts.windWords, windKph: facts.windKph, humidity: facts.humidity,
                humidityWords: facts.humidityWords,
                pressure: facts.pressureHpa.map {
                    fahrenheit ? String(format: "%.1f", WeatherUnits.inchesOfMercury($0)) : "\(Int($0.rounded()))"
                },
                pressureWords: facts.pressureWords, aqi: facts.aqi
            ),
            ahead: Array(later), plan: WeatherPlan(report, now: now, fahrenheit: fahrenheit, calendar: calendar)
        )
    }

    /// Tonight's window: until this morning's sunrise when it is still dark, else from sunset to tomorrow's sunrise.
    private static func night(_ report: WeatherReport, now: Date, calendar: Calendar, degrees: (Double) -> Int,
                              speed: (Double) -> Int, kind: (WeatherCondition) -> WeatherKind) -> WeatherExtras.Night?
    {
        let today = calendar.startOfDay(for: now)
        guard let day = report.daily.first(where: { calendar.isDate($0.date, inSameDayAs: now) }) else { return nil }
        let sunrise = day.sunrise ?? calendar.date(byAdding: .hour, value: 6, to: today) ?? now
        let sunset = day.sunset ?? calendar.date(byAdding: .hour, value: 18, to: today) ?? now
        let next = report.daily.first { $0.date > day.date }?.sunrise ?? sunrise.addingTimeInterval(86400)
        let start = now < sunrise ? now : max(now, sunset)
        let end = now < sunrise ? sunrise : next
        let opens = calendar.dateInterval(of: .hour, for: start)?.start ?? start
        let hours = report.hourly.filter { $0.time >= opens && $0.time <= end }
        guard let first = hours.first, let coldest = hours.min(by: { $0.temperatureC < $1.temperatureC })
        else { return nil }
        let wetAt = hours.firstIndex { $0.condition.isPrecipitation }
        let dry = wetAt.flatMap { at in hours[at...].first { !$0.condition.isPrecipitation } }
        func isClear(_ hour: WeatherReport.Hour) -> Bool {
            hour.condition == .clear || hour.condition == .mainlyClear
        }
        func isGusty(_ hour: WeatherReport.Hour) -> Bool {
            hour.gustKph - hour.windKph >= 8
        }
        let lastGust = hours.lastIndex(where: isGusty)
        return WeatherExtras.Night(
            rainChance: hours.map(\.precipitationChance).max() ?? 0, rainStarts: wetAt.map { hours[$0].time },
            rainEnds: dry?.time, wetFromTheStart: wetAt == 0,
            wetWord: wetAt.map { WeatherWords.name(kind(hours[$0].condition), night: true) } ?? "Rain",
            low: degrees(coldest.temperatureC), lowAt: coldest.time,
            clearFrom: isClear(first) ? nil : hours.first(where: isClear)?.time,
            clearAllNight: hours.allSatisfy(isClear), wind: speed(first.windKph),
            gustsEaseAt: lastGust.flatMap { hours.indices.contains($0 + 1) ? hours[$0 + 1].time : nil },
            gusty: lastGust != nil
        )
    }

    private static func sky(_ report: WeatherReport, facts: LookoutFacts, now: Date, calendar: Calendar,
                            kind: (WeatherCondition) -> WeatherKind) -> WeatherExtras.Sky
    {
        let sunset = report.daily.compactMap(\.sunset).first { $0 > now }
        let sunrise = report.daily.compactMap(\.sunrise).first { $0 > now }
        let at = sunset.flatMap { set in report.hourly.last { $0.time <= set } }
        return WeatherExtras.Sky(
            sunset: sunset, sunsetKind: at.map { kind($0.condition) },
            sunsetIsToday: sunset.map { calendar.isDate($0, inSameDayAs: now) } ?? false, sunrise: sunrise,
            sunriseIsToday: sunrise.map { calendar.isDate($0, inSameDayAs: now) } ?? false,
            daylightMinutes: facts.daylightMinutes, daylightChange: facts.daylightWords,
            moonValue: facts.moon.value, moonLine: facts.moon.line
        )
    }
}

// MARK: - Words

extension WeatherWords {
    /// "good", "fair", "poor", "bad" for a US air index; empty when there is none.
    static func airWord(_ aqi: Int?) -> String {
        switch aqi {
        case nil: ""
        case .some(..<51): "good"
        case .some(51 ..< 101): "fair"
        case .some(101 ..< 151): "poor"
        default: "bad"
        }
    }

    /// "6:08" and "pm".
    static func clock(_ date: Date, calendar: Calendar = .current) -> (time: String, half: String) {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = parts.hour ?? 0
        return ("\(hour % 12 == 0 ? 12 : hour % 12):" + String(format: "%02d", parts.minute ?? 0),
                hour < 12 ? "am" : "pm")
    }

    /// The Tonight door's line: "Rain until 12 am", "Rain from 7 pm", "Dry and clear", "Dry tonight".
    static func nightLine(_ night: WeatherExtras.Night, calendar: Calendar = .current) -> String {
        guard let starts = night.rainStarts else {
            return night.clearAllNight ? "Dry and clear" : "Dry tonight"
        }
        guard night.wetFromTheStart else { return "\(night.wetWord) from \(hour(starts, calendar: calendar))" }
        return night.rainEnds.map { "\(night.wetWord) until \(hour($0, calendar: calendar))" }
            ?? "\(night.wetWord) all night"
    }

    static func nightRows(_ night: WeatherExtras.Night, snapshot: WeatherSnapshot,
                          calendar: Calendar = .current) -> [LevelRow]
    {
        let rain = if let starts = night.rainStarts {
            switch (night.wetFromTheStart, night.rainEnds) {
            case (true, nil): "All night"
            case let (true, ends?): "Until \(hour(ends, calendar: calendar))"
            case (false, nil): "From \(hour(starts, calendar: calendar)) to morning"
            case let (false, ends?):
                "From \(hour(starts, calendar: calendar)) until \(hour(ends, calendar: calendar))"
            }
        } else {
            "None expected"
        }
        var rows = [
            LevelRow(id: "tonight.0", title: night.wetWord, value: "\(night.rainChance)", unit: "%", sub: rain),
            LevelRow(id: "tonight.1", title: "Low", value: "\(night.low)", unit: "\u{00B0}",
                     sub: "Around \(hour(night.lowAt, calendar: calendar))"),
        ]
        if let clear = night.clearFrom {
            let parts = hour(clear, calendar: calendar).split(separator: " ")
            rows.append(LevelRow(id: "tonight.\(rows.count)", title: "Clear", value: String(parts[0]),
                                 unit: String(parts[1]), sub: "Stars after that"))
        }
        let gusts = night.gustsEaseAt.map { "Gusts ease by \(hour($0, calendar: calendar))" }
            ?? (night.gusty ? "Gusting to morning" : "No strong gusts")
        rows.append(LevelRow(id: "tonight.\(rows.count)", title: "Wind", value: "\(night.wind)",
                             unit: windUnit(snapshot.fahrenheit), sub: gusts))
        return rows
    }

    /// The Sky door's line: whichever comes first, "Sunset at 6:08" or "Sunrise at 7:24".
    static func skyLine(_ sky: WeatherExtras.Sky, calendar: Calendar = .current) -> String {
        let next = [sky.sunset.map { ("Sunset", $0) }, sky.sunrise.map { ("Sunrise", $0) }].compactMap(\.self)
            .min { $0.1 < $1.1 }
        return next.map { "\($0.0) at \(clock($0.1, calendar: calendar).time)" } ?? "The sun and the moon"
    }

    static func skyRows(_ sky: WeatherExtras.Sky, calendar: Calendar = .current) -> [LevelRow] {
        var rows: [LevelRow] = []
        func add(_ title: String, _ value: String, _ unit: String = "", _ sub: String) {
            rows.append(LevelRow(id: "sky.\(rows.count)", title: title, value: value, unit: unit, sub: sub))
        }
        if let sunset = sky.sunset {
            let at = clock(sunset, calendar: calendar)
            add("Sunset", at.time, at.half, sky.sunsetIsToday ? sunsetWords(sky.sunsetKind) : "Tomorrow")
        }
        add("Moon", sky.moonValue, "", sky.moonLine == sky.moonValue ? "" : sky.moonLine)
        if let sunrise = sky.sunrise {
            let at = clock(sunrise, calendar: calendar)
            add("Sunrise", at.time, at.half, sky.sunriseIsToday ? "This morning" : "Tomorrow")
        }
        if let minutes = sky.daylightMinutes {
            let change = sky.daylightChange.map { $0 == "Same as today" ? "The same tomorrow" : "\($0) tomorrow" }
            add("Daylight", "\(minutes / 60):" + String(format: "%02d", minutes % 60), "h", change ?? "")
        }
        return rows
    }

    private static func sunsetWords(_ kind: WeatherKind?) -> String {
        guard let kind else { return "Today" }
        return switch kind {
        case .clear, .mainlyClear: "In a clear sky"
        case .partlyCloudy: "Through some cloud"
        case .overcast: "Behind the clouds"
        case .fog: "Behind the fog"
        case .snow, .heavySnow, .snowGrains: "Behind the snow"
        default: "Behind the rain"
        }
    }

    /// "Clean air, a light wind"; only the wind when there is no air reading.
    static func airLine(_ snapshot: WeatherSnapshot, _ extras: WeatherExtras) -> String {
        let wind = switch extras.windKph {
        case ..<3: "no wind"
        case ..<20: "a light wind"
        case ..<32: "a breeze"
        default: "a strong wind"
        }
        let air = snapshot.air == "good" ? "Clean air" : "\(snapshot.air.prefix(1).uppercased() + snapshot.air.dropFirst()) air"
        return snapshot.air.isEmpty ? wind.prefix(1).uppercased() + wind.dropFirst() : "\(air), \(wind)"
    }

    static func airRows(_ snapshot: WeatherSnapshot, _ extras: WeatherExtras) -> [LevelRow] {
        var rows: [LevelRow] = []
        func add(_ title: String, _ value: String, _ unit: String, _ sub: String) {
            rows.append(LevelRow(id: "air.\(rows.count)", title: title, value: value, unit: unit, sub: sub))
        }
        add("Wind", "\(snapshot.wind)", windUnit(snapshot.fahrenheit), extras.windWords)
        if let humidity = extras.humidity {
            add("Humidity", "\(humidity)", "%", mugginessWord(snapshot.plan?.mugginess) ?? extras.humidityWords)
        }
        if let aqi = extras.aqi {
            let word = snapshot.air == "good" ? "Clean" : snapshot.air.prefix(1).uppercased() + snapshot.air.dropFirst()
            add("Air", "\(aqi)", "AQI", word)
        }
        if let pressure = extras.pressure {
            add("Pressure", pressure, snapshot.fahrenheit ? "in" : "hPa", extras.pressureWords)
        }
        let sun = switch snapshot.uvIndex {
        case ..<1: "No sun to burn"
        case ..<3: "Low"
        case ..<6: "Moderate"
        default: "Wear sunscreen"
        }
        add("UV", "\(snapshot.uvIndex)", "", sun)
        return rows
    }

    /// How the moisture feels when it is warm enough to feel it; nil keeps the trend.
    private static func mugginessWord(_ mugginess: Mugginess?) -> String? {
        switch mugginess {
        case .dry: "Feels dry"
        case .sticky: "Feels sticky"
        case .muggy: "Feels muggy"
        case nil: nil
        }
    }

    /// The dial's short lines for the two doors.
    static func nightLines(_ snapshot: WeatherSnapshot, calendar: Calendar = .current) -> [String] {
        guard let night = snapshot.extras?.night else { return [] }
        return [nightLine(night, calendar: calendar), "Low \(degrees(night.low))",
                "Wind \(night.wind) \(windUnit(snapshot.fahrenheit))"]
    }

    static func skyLines(_ snapshot: WeatherSnapshot, calendar: Calendar = .current) -> [String] {
        guard let sky = snapshot.extras?.sky else { return [] }
        func line(_ name: String, _ date: Date?) -> String? {
            date.map { clock($0, calendar: calendar) }.map { "\(name) \($0.time) \($0.half)" }
        }
        return [line("Sunset", sky.sunset), "Moon \(sky.moonValue.lowercased())", line("Sunrise", sky.sunrise)]
            .compactMap(\.self)
    }
}
