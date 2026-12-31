import Foundation

/// What hardly ever happens in Home's town (sheet 437): fireworks at midnight on New Year's Eve, a fish where he taps
/// the water, and now and then something larger. Nothing announces it and nothing counts it. Pure: the mosaic's clock
/// steps it, and only the main thread touches it.
final class LakeLife: @unchecked Sendable {
    typealias Tone = SIMD3<Double>

    struct Burst: Equatable {
        var column: Double
        var row: Double
        /// How far it opens, in tiles.
        var reach: Double
        var turn: Double
        var tone: Int
        var age = 0.0
    }

    struct Visit: Equatable {
        var column: Double
        var isLarge: Bool
        var age = 0.0
    }

    private(set) var bursts: [Burst] = []
    private(set) var visits: [Visit] = []
    /// Goes up with every change of what is drawn.
    private(set) var version = 0
    /// Seconds of fireworks left.
    private(set) var show = 0.0
    private var next = 0.0
    private var count = 0

    /// How long the fireworks go on by themselves.
    static let showing = 45.0
    static let apart = 0.62
    /// A rocket climbs, then it opens and falls.
    static let climb = 0.6
    static let open = 2.1
    static let stay = 4.2
    /// The row the rings lie on, a little in front of the shore.
    static let surface = 29

    var isMoving: Bool {
        show > 0 || !bursts.isEmpty || !visits.isEmpty
    }

    var isCelebrating: Bool {
        show > 0
    }

    // MARK: What sets it off

    /// `calm`: two of them, open and still, for as long as the show would last.
    func celebrate(calm: Bool) {
        show = Self.showing
        next = 0
        version += 1
        if calm {
            bursts = [Burst(column: 24, row: 5, reach: 9, turn: 1, tone: 0, age: 1.1),
                      Burst(column: 60, row: 4, reach: 11, turn: 4, tone: 2, age: 1.1)]
        }
    }

    /// One of his own, where he tapped the sky.
    func launch(at column: Double) {
        add(at: column)
        version += 1
    }

    func splash(at column: Double, isLarge: Bool) {
        // Three at once are enough for a small lake.
        guard visits.count < 3 else { return }
        visits.append(Visit(column: column, isLarge: isLarge))
        version += 1
    }

    private func add(at column: Double) {
        count += 1
        func chance(_ salt: Int) -> Double {
            MosaicSceneArt.hash(count, 7, salt)
        }
        bursts.append(Burst(column: column, row: 1 + chance(11) * 7, reach: 7 + chance(23) * 5,
                            turn: chance(37) * 9, tone: count % Self.tones.count))
    }

    // MARK: Time

    func step(_ seconds: Double, calm: Bool) {
        guard isMoving else { return }
        version += 1
        show = max(show - seconds, 0)
        guard !calm else {
            visits = []
            if show == 0 {
                bursts = []
            }
            return
        }
        for index in bursts.indices {
            bursts[index].age += seconds
        }
        for index in visits.indices {
            visits[index].age += seconds
        }
        bursts.removeAll { $0.age > Self.climb + Self.open }
        visits.removeAll { $0.age > Self.stay }
        // The last ones have time to fall before it is over.
        guard show > Self.climb + Self.open else { return }
        next -= seconds
        if next <= 0 {
            next = Self.apart
            add(at: 12 + MosaicSceneArt.hash(count, 3, 53) * 64)
        }
    }

    // MARK: Light

    /// Every tile of it, over the picture.
    func tiles() -> [DoneSky.Tile] {
        var tiles: [DoneSky.Tile] = []
        func dot(_ column: Double, _ row: Double, _ tone: Tone, _ share: Double) {
            tiles.append(DoneSky.Tile(column: Int(column.rounded()), row: Int(row.rounded()), tone: tone, share: share))
        }
        for burst in bursts {
            draw(burst, dot)
        }
        for visit in visits {
            if visit.isLarge {
                large(visit, dot)
            } else {
                fish(visit, dot)
            }
        }
        return tiles
    }

    private typealias Dot = (Double, Double, Tone, Double) -> Void

    private func draw(_ burst: Burst, _ dot: Dot) {
        let shore = Double(EveningArt.horizon), tone = Self.tones[burst.tone]
        guard burst.age >= Self.climb else {
            let left = 1 - burst.age / Self.climb
            let row = shore - (shore - burst.row) * (1 - left * left)
            for step in 0 ..< 4 {
                dot(burst.column, row + Double(step) * 1.2, Tone(1, 0.93, 0.78), 0.8 - Double(step) * 0.2)
            }
            return
        }
        let part = min((burst.age - Self.climb) / Self.open, 1)
        let radius = burst.reach * (1 - pow(1 - part, 3)), fade = 1 - part * part
        let core = pointwiseMin(tone + Tone(repeating: 0.2), Tone(repeating: 1))
        for ray in 0 ..< 16 {
            let angle = burst.turn + Double(ray) * .pi / 8
            let across = cos(angle) * radius, down = sin(angle) * radius * 0.92 + part * part * 5
            // It falls behind the shore, and stands in the water as light.
            if burst.row + down < shore {
                dot(burst.column + across, burst.row + down, tone, fade)
                dot(burst.column + across * 0.62, burst.row + down * 0.62, core, fade * 0.7)
            }
            let mirrored = shore + (shore - burst.row - down) * 0.55
            if mirrored > shore + 1 {
                dot(burst.column + across, mirrored, tone, fade * 0.28)
            }
        }
        if part < 0.14 {
            for across in -1 ... 1 {
                dot(burst.column + Double(across), burst.row, Tone(1, 1, 1), 1)
            }
        }
    }

    /// Out of the water, over, and in again, with a ring at each end.
    private func fish(_ visit: Visit, _ dot: Dot) {
        let water = Double(Self.surface)
        ring(visit.column - 5, visit.age / 1.6, 0.8, dot)
        ring(visit.column + 5, (visit.age - 0.85) / 1.6, 0.9, dot)
        let part = visit.age / 0.95
        guard part < 1 else { return }
        let column = visit.column - 5 + part * 10, row = water - sin(part * .pi) * 12
        let lean = atan2(-cos(part * .pi) * 12 * .pi, 10)
        let back = Tone(0.77, 0.84, 0.94), belly = Tone(0.47, 0.55, 0.75)
        for step in -2 ... 2 {
            let x = column - Double(step) * cos(lean), y = row - Double(step) * sin(lean)
            dot(x, y, back, 1)
            if abs(step) < 2 {
                dot(x, y + 1, belly, 0.9)
            }
        }
        for side in [-1.0, 1] {
            dot(column - 3 * cos(lean), row - 3 * sin(lean) + side, back, 0.9)
        }
    }

    /// A long back, slowly, and then a tail.
    private func large(_ visit: Visit, _ dot: Dot) {
        let water = Double(Self.surface), dark = Tone(0.094, 0.11, 0.227), wet = Tone(0.59, 0.67, 0.86)
        if visit.age < 2.1 {
            let part = visit.age / 2.1, height = sin(part * .pi) * 5
            for step in -9 ... 9 {
                let top = water - height * (1 - pow(Double(step) / 9.5, 2))
                for row in stride(from: top.rounded(.up), through: water, by: 1) {
                    dot(visit.column + Double(step) + part * 4, row, row < top + 1 ? wet : dark, 1)
                }
            }
        } else {
            let height = sin(min((visit.age - 2.1) / 2, 1) * .pi) * 8
            for up in stride(from: 0, to: height, by: 1) {
                let width = up > height - 3 ? 3 + (up - height + 3) * 1.4 : 1
                for step in stride(from: -width, through: width, by: 1) where !(up > height - 2 && abs(step) < 1.2) {
                    dot(visit.column + 13 + step, water - up, abs(step) > width - 1 ? wet : dark, 1)
                }
            }
        }
        ring(visit.column + 6, (visit.age - 0.2) / 3.4, 0.7, dot)
        ring(visit.column + 10, (visit.age - 2) / 2, 0.7, dot)
    }

    private func ring(_ column: Double, _ part: Double, _ share: Double, _ dot: Dot) {
        guard part >= 0, part <= 1 else { return }
        let radius = 1 + part * 9
        for step in 0 ..< 22 {
            let angle = Double(step) / 22 * 2 * .pi
            dot(column + cos(angle) * radius, Double(Self.surface) + sin(angle) * radius * 0.32, Tone(0.84, 0.87, 1),
                share * (1 - part))
        }
    }

    private static let tones: [Tone] = [
        Tone(1, 0.47, 0.38), Tone(1, 0.81, 0.38), Tone(0.49, 0.73, 1), Tone(0.84, 0.55, 0.93), Tone(0.51, 0.89, 0.75),
    ]
}

/// When a surprise may come: the two dates are all that is kept.
enum LakeDays {
    private static let largeKey = "home.lake.large", yearKey = "home.lake.year"

    /// The turn of the year, for ten minutes after it, once.
    static func isNewYear(_ now: Date, calendar: Calendar = .current, defaults: UserDefaults = .standard) -> Bool {
        let at = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        guard at.month == 1, at.day == 1, at.hour == 0, let minute = at.minute, minute < 10, let year = at.year else {
            return false
        }
        return defaults.integer(forKey: yearKey) != year
    }

    static func celebrated(_ now: Date, calendar: Calendar = .current, defaults: UserDefaults = .standard) {
        defaults.set(calendar.component(.year, from: now), forKey: yearKey)
    }

    /// Now and then, and never twice in a day: `roll` is 0 to 1, and about one tap in five brings it.
    static func isLarge(_ now: Date, roll: Double, calendar: Calendar = .current,
                        defaults: UserDefaults = .standard) -> Bool
    {
        let last = defaults.object(forKey: largeKey) as? Date
        guard roll < 0.2, last.map({ !calendar.isDate($0, inSameDayAs: now) }) ?? true else { return false }
        defaults.set(now, forKey: largeKey)
        return true
    }
}
