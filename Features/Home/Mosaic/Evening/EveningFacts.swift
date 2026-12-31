import Foundation

/// What the Bridge's evening is drawn from (sheet 407): now and the hours to the next morning, the sun, the rain and
/// when each thing still ahead starts. No title is ever in it. Pure: a place in it is a number of hours from now.
struct EveningFacts: Equatable {
    struct Thing: Equatable {
        /// The thing's id in the one-thing space.
        var id: String
        /// Hours from now.
        var offset: Double
    }

    var now: Date
    /// The hour of the day now is, 0 to 24.
    var clock: Double
    /// Today's, in hours of the day.
    var sunrise: Double
    var sunset: Double
    /// Now, then every whole hour he can pull to.
    var hours: [Date]
    /// Soonest first.
    var things: [Thing]
    /// The Lookout's forecast, so the two never disagree; nil draws no rain.
    var night: LookoutNight?

    private var calendar: Calendar

    init(now: Date, sunrise: Date, sunset: Date, things: [(id: String, at: Date)] = [], night: LookoutNight? = nil,
         calendar: Calendar = .current)
    {
        self.now = now
        self.night = night
        self.calendar = calendar
        let day = calendar.startOfDay(for: now)
        clock = now.timeIntervalSince(day) / 3600
        self.sunrise = sunrise.timeIntervalSince(day) / 3600
        self.sunset = sunset.timeIntervalSince(day) / 3600
        let end = LookoutNight.end(after: now, calendar: calendar)
        var hours = [now]
        var next = calendar.dateInterval(of: .hour, for: now)?.end ?? end
        while next <= end, hours.count < 20 {
            hours.append(next)
            next = next.addingTimeInterval(3600)
        }
        self.hours = hours
        self.things = things.filter { $0.at > now && $0.at <= end }.sorted { $0.at < $1.at }
            .map { Thing(id: $0.id, offset: $0.at.timeIntervalSince(now) / 3600) }
    }

    var span: Double {
        offset(hours.count - 1)
    }

    func offset(_ index: Int) -> Double {
        guard let last = hours.indices.last else { return 0 }
        return hours[min(max(index, 0), last)].timeIntervalSince(now) / 3600
    }

    func offset(of date: Date) -> Double {
        min(max(date.timeIntervalSince(now) / 3600, 0), span)
    }

    func nearest(to offset: Double) -> Int {
        hours.indices.min { abs(self.offset($0) - offset) < abs(self.offset($1) - offset) } ?? 0
    }

    func rain(at offset: Double) -> Double {
        night?.rain(at: offset) ?? 0
    }

    /// How hard it snows at an hour, 0 to 1: what falls there and isn't rain.
    func snow(at offset: Double) -> Double {
        guard let night else { return 0 }
        return max(night.fall(at: offset) - night.rain(at: offset), 0)
    }

    /// How much of it lies on the roofs, 0 to 1. Snow falling now has been falling a while; after it stops it goes
    /// slowly.
    func snowCover(at offset: Double) -> Double {
        guard night != nil else { return 0 }
        var cover = snow(at: 0) > 0.02 ? 0.75 : 0
        var hour = 0.0
        while hour < offset {
            let step = min(offset - hour, 0.5)
            let falling = snow(at: hour + step / 2)
            cover = falling > 0.02 ? min(cover + step * (0.3 + falling * 0.4), 1) : max(cover - step * 0.12, 0)
            hour += step
        }
        return cover
    }

    // MARK: What is ahead

    /// Where tonight ends: his day turns over at 4 am.
    var tonightEnds: Double {
        (clock < 4 ? 4 : 28) - clock
    }

    /// A thing is ahead until it starts.
    private static let grace = 0.05

    /// How many things still start tonight, seen from an hour: the lit windows.
    func ahead(at offset: Double) -> Int {
        things.count { $0.offset > offset - Self.grace && $0.offset < tonightEnds }
    }

    /// The thing an hour is about: the next to start, counted the way the line above counts. Nil after the last one.
    func thing(at offset: Double) -> String? {
        things.first { $0.offset > offset - Self.grace }?.id
    }

    /// An hour after the last thing with a time: which part of the days it is in, and when that last one starts.
    struct Free: Equatable {
        var part: String
        /// The last thing's day, in the words its own line uses: "today" or "tomorrow".
        var day: String
        var last: Date
    }

    func free(at offset: Double) -> Free? {
        guard let last = things.last, thing(at: offset) == nil else { return nil }
        let hour = clock + offset
        let part = offset >= tonightEnds ? (clock < 4 ? "This morning" : "Tomorrow")
            : hour >= 17 || hour < 4 ? "Tonight" : "Today"
        let day = last.offset < tonightEnds ? "today" : clock < 4 ? "this morning" : "tomorrow"
        return Free(part: part, day: day, last: now.addingTimeInterval(last.offset * 3600))
    }

    // MARK: Words

    /// "Drag across for the rest of the evening": what the mosaic says at rest.
    var hint: String {
        let part = clock < 4 || clock >= 21 ? "night" : clock < 17 ? "day" : "evening"
        return "Drag across for the rest of the \(part)"
    }

    /// "Two things still ahead": what stands there once he knows how to drag (sheet 415).
    var fact: String {
        let words = outlook(0)
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// "9 pm, two things still ahead".
    func caption(_ index: Int) -> String {
        guard hours.indices.contains(index) else { return hint }
        let offset = offset(index)
        return "\(when(index)), \(outlook(offset))"
    }

    private func outlook(_ offset: Double) -> String {
        if offset < tonightEnds {
            let count = ahead(at: offset)
            guard count == 0 else { return "\(Self.things(count)) still ahead" }
            let hour = clock + offset
            return hour >= 17 && hour < 28 || hour < 4 ? "nothing left tonight" : "nothing left today"
        }
        let count = things.count { $0.offset > offset - Self.grace }
        return count == 0 ? "nothing timed yet" : "\(Self.things(count)) ahead"
    }

    private func when(_ index: Int) -> String {
        guard index > 0 else { return "Now" }
        let hour = LookoutNight.hour(hours[index], calendar: calendar)
        let said = offset(index) < tonightEnds ? hour : clock < 4 ? "this morning, \(hour)" : "tomorrow, \(hour)"
        return said.prefix(1).uppercased() + said.dropFirst()
    }

    static func things(_ count: Int) -> String {
        let words = ["no", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
        return "\(words.indices.contains(count) ? words[count] : String(count)) \(count == 1 ? "thing" : "things")"
    }
}
