import Foundation

/// What hardly ever happens in Home's town (sheet 437): fireworks at midnight on New Year's Eve. Nothing
/// announces it and nothing counts it. Pure: the mosaic's clock steps it, and only the main thread touches it.
final class LakeLife: @unchecked Sendable {
    typealias Tone = SIMD3<Double>

    /// One lit tile: `share` of the picture gives way to `tone`.
    struct Tile: Equatable {
        var column: Int
        var row: Int
        var tone: Tone
        var share: Double
    }

    struct Burst: Equatable {
        var column: Double
        var row: Double
        /// How far it opens, in tiles.
        var reach: Double
        var turn: Double
        var tone: Int
        var age = 0.0
    }

    private(set) var bursts: [Burst] = []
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

    var isMoving: Bool {
        show > 0 || !bursts.isEmpty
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
            if show == 0 {
                bursts = []
            }
            return
        }
        for index in bursts.indices {
            bursts[index].age += seconds
        }
        bursts.removeAll { $0.age > Self.climb + Self.open }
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
    func tiles() -> [Tile] {
        var tiles: [Tile] = []
        func dot(_ column: Double, _ row: Double, _ tone: Tone, _ share: Double) {
            tiles.append(Tile(column: Int(column.rounded()), row: Int(row.rounded()), tone: tone, share: share))
        }
        for burst in bursts {
            draw(burst, dot)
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

    private static let tones: [Tone] = [
        Tone(1, 0.47, 0.38), Tone(1, 0.81, 0.38), Tone(0.49, 0.73, 1), Tone(0.84, 0.55, 0.93), Tone(0.51, 0.89, 0.75),
    ]
}

/// When a surprise may come: the year it last did is all that is kept.
enum LakeDays {
    private static let yearKey = "home.lake.year"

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
}
