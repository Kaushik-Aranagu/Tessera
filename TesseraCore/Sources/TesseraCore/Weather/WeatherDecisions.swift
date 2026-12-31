import Foundation

// What a forecast means for his day, worked out from the numbers: when the rain starts or stops, how today compares
// with yesterday, when to be outside, when the sun burns, and what moved since yesterday's forecast. Plain values; the
// app writes the words. Nothing here names a place or is ever stored.

/// The next two hours or so of rain or snow, read by the quarter hour.
public enum RainSoon: Equatable, Sendable {
    /// Nothing falls before this moment.
    case dry(until: Date)
    case starts(Date)
    case stops(Date)
    /// It falls now and doesn't stop before this moment.
    case stays(until: Date)
}

/// Today against yesterday, in what the air feels like; positive is warmer.
public struct DayChange: Equatable, Sendable {
    /// Now against the same hour yesterday; nil without that hour.
    public let nowC: Double?
    /// Today's high against yesterday's.
    public let highC: Double

    /// The size he would notice when he steps outside.
    public static let noticeableC = 2.5
}

/// How the moisture feels, from the dew point: the US National Weather Service's bands (55 and 65 F).
public enum Mugginess: Equatable, Sendable {
    case dry, sticky, muggy

    public init(dewPointC: Double) {
        self = switch dewPointC {
        case ...12.8: .dry
        case ..<18.3: .sticky
        default: .muggy
        }
    }
}

/// Something to do outside, with the feels-like range it is best in.
public enum Outing: CaseIterable, Sendable {
    case walk, run

    /// A walk wants mild air. A run is fastest at 10 to 17.5 C (Mantzios and others, 2022, over 1,258 races).
    var comfortC: ClosedRange<Double> {
        switch self {
        case .walk: 14 ... 24
        case .run: 10 ... 17.5
        }
    }
}

/// The best stretch of a day for an outing.
public struct OutsideWindow: Equatable, Sendable {
    public let start: Date
    public let end: Date
    /// What the air feels like in its best hour.
    public let feelsC: Double
    /// What is still wrong with it, worst first; empty is a good hour.
    public let flaws: [Flaw]

    public enum Flaw: Equatable, Sendable {
        case rain, hot, cold, wind, sun, air, dark
    }

    public init(start: Date, end: Date, feelsC: Double, flaws: [Flaw]) {
        self.start = start
        self.end = end
        self.feelsC = feelsC
        self.flaws = flaws
    }
}

/// How the next hours differ from what was forecast for them a day earlier.
public enum ForecastChange: Equatable, Sendable {
    case rainAdded(Date)
    case rainGone
    /// Rain comes at the date, this many hours earlier than was forecast (negative: later).
    case rainMoved(to: Date, hoursSooner: Int)
    /// The warmest hour ahead moved by this much; positive is warmer.
    case temperature(byC: Double)
}

public extension WeatherReport {
    // MARK: Rain

    /// Under this much in a quarter hour he wouldn't notice.
    static let noticeableQuarterMm = 0.1

    /// Nil when the source has no quarter hours ahead of `date`.
    func rainSoon(at date: Date) -> RainSoon? {
        let ahead = quarters.filter { $0.end > date }
        guard let first = ahead.first, let last = ahead.last, first.start <= date.addingTimeInterval(900) else {
            return nil
        }
        func falls(_ index: Int) -> Bool {
            ahead[index].mm >= Self.noticeableQuarterMm
        }
        if falls(0) {
            // One dry quarter in a shower isn't the end of it.
            let stop = ahead.indices.first { !falls($0) && (!ahead.indices.contains($0 + 1) || !falls($0 + 1)) }
            return stop.map { .stops(ahead[$0].start) } ?? .stays(until: last.end)
        }
        return ahead.indices.first(where: falls).map { .starts(ahead[$0].start) } ?? .dry(until: last.end)
    }

    /// The millimetres from `date` to `end`.
    func rainMm(from date: Date, to end: Date) -> Double {
        hourly.filter { $0.time > date && $0.time <= end }.reduce(0) { $0 + ($1.precipitationMm ?? 0) }
    }

    // MARK: Yesterday

    /// Nil when the report holds no yesterday.
    func againstYesterday(at date: Date, calendar: Calendar = .current) -> DayChange? {
        guard let today = daily.first(where: { calendar.isDate($0.date, inSameDayAs: date) }), let yesterday,
              calendar.date(byAdding: .day, value: 1, to: yesterday.date)
                  .map({ calendar.isDate($0, inSameDayAs: today.date) }) == true else { return nil }
        let was = date.addingTimeInterval(-86400)
        let then = earlier.min { abs($0.time.timeIntervalSince(was)) < abs($1.time.timeIntervalSince(was)) }
        let hour = hourly.last { $0.time <= date && date.timeIntervalSince($0.time) < 3600 }
        let near = then.flatMap { abs($0.time.timeIntervalSince(was)) <= 1800 ? $0 : nil }
        let feels = date.timeIntervalSince(fetchedAt) < 3600 ? now.apparentC : hour?.apparentC
        return DayChange(nowC: near.flatMap { near in feels.map { $0 - near.apparentC } },
                         highC: today.apparentHighC - yesterday.apparentHighC)
    }

    // MARK: Moisture and sun

    /// How the air feels now; nil without a dew point, and when it is too cool to feel moisture at all.
    func mugginess(at date: Date) -> Mugginess? {
        guard let hour = hourly.last(where: { $0.time <= date }) ?? hourly.first, hour.temperatureC >= 20,
              let dew = hour.dewPointC else { return nil }
        return Mugginess(dewPointC: dew)
    }

    /// The UV index from which skin needs cover (US EPA).
    static let burningUV = 3.0

    /// The hours still ahead on `date`'s day when the sun burns, start to end; nil when it doesn't. While it
    /// burns now, the start is the hour he is in.
    func burningSun(on date: Date, calendar: Calendar = .current) -> DateInterval? {
        let hours = hourly.filter {
            $0.time.addingTimeInterval(3600) > date && calendar.isDate($0.time, inSameDayAs: date)
                && $0.uvIndex >= Self.burningUV
        }
        guard let first = hours.first, let last = hours.last else { return nil }
        return DateInterval(start: first.time, end: last.time.addingTimeInterval(3600))
    }

    // MARK: Outside

    /// The best stretch for an outing from `date` until 9 pm, up to three hours; nil when no hour will do.
    func outside(_ outing: Outing, from date: Date, calendar: Calendar = .current) -> OutsideWindow? {
        let hours = hourly.filter {
            $0.time.addingTimeInterval(3600) > date && calendar.isDate($0.time, inSameDayAs: date)
                && (6 ..< 21).contains(calendar.component(.hour, from: $0.time))
        }
        let scores = hours.map { score($0, for: outing) }
        // The first of the equally good ones.
        guard let best = scores.indices.filter({ scores[$0] != nil }).min(by: { scores[$0]! < scores[$1]! }),
              let least = scores[best] else { return nil }
        func joins(_ index: Int) -> Bool {
            scores.indices.contains(index) && (scores[index] ?? .infinity) <= least + 3
        }
        var (low, high) = (best, best)
        while high - low < 2 {
            let (before, after) = (joins(low - 1) ? scores[low - 1]! : nil, joins(high + 1) ? scores[high + 1]! : nil)
            guard before != nil || after != nil else { break }
            if (after ?? .infinity) <= (before ?? .infinity) {
                high += 1
            } else {
                low -= 1
            }
        }
        return OutsideWindow(start: hours[low].time, end: hours[high].time.addingTimeInterval(3600),
                             feelsC: hours[best].apparentC, flaws: flaws(hours[best], for: outing))
    }

    /// What keeps every hour left today from doing, when none will: the commonest reason.
    func whyInside(from date: Date, calendar: Calendar = .current) -> OutsideWindow.Flaw? {
        let hours = hourly.filter {
            $0.time.addingTimeInterval(3600) > date && calendar.isDate($0.time, inSameDayAs: date)
                && (6 ..< 21).contains(calendar.component(.hour, from: $0.time))
        }
        let reasons = hours.compactMap(blocks)
        guard !hours.isEmpty, reasons.count == hours.count else { return nil }
        return reasons.max { one, two in
            reasons.count { $0 == one } < reasons.count { $0 == two }
        }
    }

    /// Lower is better; nil when he shouldn't be out in it.
    private func score(_ hour: Hour, for outing: Outing) -> Double? {
        blocks(hour) == nil ? weights(hour, for: outing).reduce(0) { $0 + $1.weight } : nil
    }

    private func blocks(_ hour: Hour) -> OutsideWindow.Flaw? {
        if hour.condition.isPrecipitation || hour.precipitationChance >= 50 {
            return .rain
        }
        if hour.apparentC >= WeatherWarning.heatWarningC {
            return .hot
        }
        if hour.apparentC <= WeatherWarning.coldWarningC {
            return .cold
        }
        if hour.gustKph >= WeatherWarning.gustWarningKph {
            return .wind
        }
        return (airIndex(at: hour.time) ?? 0) > 150 ? .air : nil
    }

    /// What is wrong with an hour, worst first, leaving out what he wouldn't notice.
    private func flaws(_ hour: Hour, for outing: Outing) -> [OutsideWindow.Flaw] {
        weights(hour, for: outing).filter { $0.weight >= 2 }.sorted { $0.weight > $1.weight }.map(\.flaw)
    }

    private func weights(_ hour: Hour, for outing: Outing) -> [(flaw: OutsideWindow.Flaw, weight: Double)] {
        let comfort = outing.comfortC
        var all: [(flaw: OutsideWindow.Flaw, weight: Double)] = [
            (.rain, Double(max(hour.precipitationChance - 15, 0)) / 4),
            (.hot, max(hour.apparentC - comfort.upperBound, 0) * 1.2),
            (.cold, max(comfort.lowerBound - hour.apparentC, 0) * 0.7),
            (.wind, max(hour.windKph - 20, 0) * 0.5),
            (.sun, max(hour.uvIndex - Self.burningUV, 0) * 2),
            (.air, Double(max((airIndex(at: hour.time) ?? 0) - 50, 0)) / 6),
        ]
        if !hour.isDay {
            all.append((.dark, 5))
        }
        return all
    }

    /// The air index at an hour, else the one now.
    func airIndex(at date: Date) -> Int? {
        air?.hours.last { $0.time <= date && date.timeIntervalSince($0.time) < 3600 }?.usAQI ?? air?.usAQI
    }

    // MARK: What moved

    /// The most useful difference between this forecast and the one made a day before, over the next day. Rain first.
    /// Nil when nothing he would act on moved, or there is no older forecast.
    func change(at date: Date) -> ForecastChange? {
        let then = dayBefore.filter { $0.time > date }
        guard then.count >= 6, let end = then.last?.time else { return nil }
        let coming = hourly.filter { $0.time > date && $0.time <= end }
        guard !coming.isEmpty else { return nil }
        let isWet = now.condition.isPrecipitation
        let wetNow = coming.first { ($0.precipitationMm ?? 0) >= Self.noticeableHourMm }
        let wetThen = then.first { $0.precipitationMm >= Self.noticeableHourMm }
        // While it already falls, the start is behind him and says nothing.
        if !isWet {
            switch (wetNow, wetThen) {
            case let (hour?, nil): return .rainAdded(hour.time)
            case (nil, _?): return .rainGone
            case let (hour?, was?):
                let sooner = Int((was.time.timeIntervalSince(hour.time) / 3600).rounded())
                if abs(sooner) >= 2 {
                    return .rainMoved(to: hour.time, hoursSooner: sooner)
                }
            case (nil, nil): break
            }
        }
        guard let warmest = coming.map(\.temperatureC).max(), let was = then.map(\.temperatureC).max(),
              abs(warmest - was) >= DayChange.noticeableC else { return nil }
        return .temperature(byC: warmest - was)
    }

    /// Under this much in an hour is a trace.
    static let noticeableHourMm = 0.3
}
