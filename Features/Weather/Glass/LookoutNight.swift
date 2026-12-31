import Foundation

/// What the Lookout's glass shows (sheet 407): now and the hours ahead, up to the next morning. Pure: a place on it is
/// a number of hours from now, and everything between two hours is read off a line through them.
struct LookoutNight: Equatable {
    struct Point: Equatable {
        /// Hours from now.
        var offset: Double
        var date: Date
        var temperature: Int
        /// 0 to 1: how much of the glass the rain takes. Snow never beads.
        var rain: Double
        /// 0 to 1: how long the lines hanging under the hour are, rain or snow.
        var fall: Double
        var kind: WeatherKind
        var isNight: Bool
    }

    /// The first is now.
    var points: [Point] = []

    /// The night runs to this hour of the morning, and never further than a finger can pull at `hoursPerPoint`.
    static let morning = 9
    static let longest = 18.0
    /// A morning nearer than this is already here, so the glass runs on to later today.
    private static let shortest = 5.0

    init() {}

    init(_ snapshot: WeatherSnapshot, calendar: Calendar = .current) {
        // No forecast: nothing on the glass, and no rain on Home's evening.
        guard snapshot.missing == nil else { return }
        let now = snapshot.now
        let falling = Self.falls(snapshot.kind)
        points = [Point(offset: 0, date: now, temperature: snapshot.temperature,
                        rain: Self.beads(snapshot.kind) ? 0.9 : 0, fall: falling ? 0.9 : 0,
                        kind: snapshot.kind, isNight: snapshot.night)]
        let end = Self.end(after: now, calendar: calendar)
        for hour in snapshot.ahead.isEmpty ? snapshot.hours : snapshot.ahead {
            guard hour.date > now, hour.date <= end else { continue }
            let amount = Self.amount(hour)
            points.append(Point(offset: hour.date.timeIntervalSince(now) / 3600, date: hour.date,
                                temperature: hour.temperature, rain: Self.isSnow(hour.kind) ? 0 : amount,
                                fall: amount, kind: hour.kind, isNight: hour.isNight))
        }
    }

    /// The last moment a finger can pull to: the next morning, or as far as it reaches. The Bridge ends there too.
    static func end(after now: Date, calendar: Calendar = .current) -> Date {
        let morning = calendar.nextDate(after: now.addingTimeInterval(shortest * 3600),
                                        matching: DateComponents(hour: morning), matchingPolicy: .nextTime)
        return min(morning ?? .distantFuture, now.addingTimeInterval(longest * 3600))
    }

    var span: Double {
        points.last?.offset ?? 0
    }

    /// The coldest and the warmest hour on it.
    var range: ClosedRange<Int> {
        let all = points.map(\.temperature)
        return (all.min() ?? 0) ... (all.max() ?? 0)
    }

    var hasFall: Bool {
        points.contains { $0.fall > 0 }
    }

    // MARK: Between the hours

    /// Where an offset sits among the points: 2.5 is halfway from the third to the fourth.
    func place(at offset: Double) -> Double {
        guard let last = points.indices.last, offset > 0 else { return 0 }
        guard offset < span else { return Double(last) }
        let next = points.firstIndex { $0.offset > offset } ?? last
        let from = points[next - 1].offset
        return Double(next - 1) + (offset - from) / max(points[next].offset - from, 0.001)
    }

    func nearest(to offset: Double) -> Int {
        points.indices.min { abs(points[$0].offset - offset) < abs(points[$1].offset - offset) } ?? 0
    }

    func temperature(at offset: Double) -> Double {
        // Straight from hour to hour: eased, a steady fall would look like stairs.
        between(offset, eased: false) { Double($0.temperature) }
    }

    func rain(at offset: Double) -> Double {
        between(offset, \.rain)
    }

    func fall(at offset: Double) -> Double {
        between(offset, \.fall)
    }

    private func between(_ offset: Double, eased: Bool = true, _ value: (Point) -> Double) -> Double {
        guard !points.isEmpty else { return 0 }
        let place = place(at: offset)
        let low = Int(place)
        guard points.indices.contains(low + 1) else { return value(points[low]) }
        let part = eased ? Self.smooth(place - Double(low)) : place - Double(low)
        return value(points[low]) * (1 - part) + value(points[low + 1]) * part
    }

    static func smooth(_ part: Double) -> Double {
        let part = min(max(part, 0), 1)
        return part * part * (3 - 2 * part)
    }

    // MARK: Rain

    static func isSnow(_ kind: WeatherKind) -> Bool {
        kind == .snow || kind == .heavySnow || kind == .snowGrains
    }

    static func falls(_ kind: WeatherKind) -> Bool {
        WeatherWords.isWet(kind) || isSnow(kind)
    }

    private static func beads(_ kind: WeatherKind) -> Bool {
        WeatherWords.isWet(kind)
    }

    /// A small chance leaves the glass dry: rain he would plan around starts at about one in three.
    private static func amount(_ hour: WeatherHour) -> Double {
        let chance = Double(hour.rainChance ?? (falls(hour.kind) ? 80 : 0)) / 100
        let amount = min(max((chance - 0.3) / 0.6, 0), 1)
        return falls(hour.kind) ? max(amount, 0.35) : amount * 0.6
    }

    // MARK: Words

    /// The sky's word at a point, longest first.
    func words(_ index: Int) -> [String] {
        guard points.indices.contains(index) else { return [] }
        return WeatherWords.condition(points[index].kind, night: points[index].isNight)
    }

    /// "now", "8 pm", "tomorrow, 7 am".
    func when(_ index: Int, calendar: Calendar = .current) -> String {
        guard index > 0, points.indices.contains(index) else { return "now" }
        let hour = Self.hour(points[index].date, calendar: calendar)
        return calendar.isDate(points[index].date, inSameDayAs: points[0].date) ? hour : "tomorrow, \(hour)"
    }

    static func hour(_ date: Date, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: date) {
        case 0: "midnight"
        case 12: "noon"
        default: WeatherWords.hour(date, calendar: calendar)
        }
    }

    /// What that hour means for him, which the glass itself doesn't say: how long it lasts.
    func outlook(_ index: Int, calendar: Calendar = .current) -> String? {
        guard index > 0, points.indices.contains(index), let last = points.last else { return nil }
        let point = points[index]
        let later = points[index...]
        func hour(_ point: Point) -> String {
            Self.hour(point.date, calendar: calendar)
        }
        if Self.falls(point.kind) {
            let what = Self.isSnow(point.kind) ? "Snow" : "Umbrella weather"
            let end = later.first { !Self.falls($0.kind) }
            return end.map { "\(what) until about \(hour($0))" } ?? "\(what) until \(hour(last)) at least"
        }
        if let next = later.first(where: { Self.falls($0.kind) }) {
            return "Dry until about \(hour(next))"
        }
        return point == last ? "Dry then" : "Dry until \(hour(last)) at least"
    }

    /// The point in VoiceOver's words.
    func spoken(_ index: Int, calendar: Calendar = .current) -> String {
        guard points.indices.contains(index) else { return "" }
        return [when(index, calendar: calendar), "\(points[index].temperature) degrees", words(index).first,
                outlook(index, calendar: calendar)].compactMap(\.self).joined(separator: ", ")
    }

    /// The hours named under the line, six apart, by the place they stand on.
    func marks(calendar: Calendar = .current) -> [(offset: Double, word: String)] {
        points.dropFirst().filter { calendar.component(.hour, from: $0.date) % 6 == 0 }
            .map { ($0.offset, Self.hour($0.date, calendar: calendar)) }
    }
}
