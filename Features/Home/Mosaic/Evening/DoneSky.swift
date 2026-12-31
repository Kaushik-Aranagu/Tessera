import Foundation

/// What he finished today, as stars over the town (sheet 430). A thing just done leaves its window as a light, climbs
/// with a tail and stays as a star in its room's color until his day turns over at 4 am. One taken back comes down.
/// Never counted and never saved. Pure: the mosaic's clock steps it, and only the main thread touches it.
final class DoneSky: @unchecked Sendable {
    struct Thing: Equatable {
        let id: UUID
        /// "Push A, 6:32 pm": what a tap on its star says.
        let line: String
        let tone: SIMD3<Double>
    }

    struct Place: Equatable {
        var column: Int
        var row: Int

        func away(from other: Place) -> Double {
            hypot(Double(column - other.column), Double(row - other.row))
        }
    }

    struct Star: Equatable {
        var thing: Thing
        let place: Place
        /// The window its light comes from.
        let window: Place
        /// Where it is between its window (0) and its place (1), in time and not in distance.
        var way: Double
        /// Seconds before it leaves the window.
        var wait: Double
        var isLeaving = false
    }

    /// The light is in the window for a moment after the strike, then climbs. Taken back, it comes down quicker.
    static let wait = 0.5
    static let climb = 1.7
    static let fall = 0.6
    /// Two done at once leave one after the other.
    static let apart = 0.3
    static let space = 6.0
    static let touch = 8.0
    /// The open sky over the hills and the roofs, clear of the picture's faded edge.
    static let columns = 5 ..< 83
    static let rows = 1 ..< 9

    private(set) var stars: [Star] = []
    /// Goes up with every change of what is drawn.
    private(set) var version = 0
    private(set) var hasStarted = false

    /// What is done now, in the order he did it. The first list stands in the sky already; after that a new one climbs
    /// and a missing one comes down.
    func show(_ things: [Thing], window: Place) {
        let isFirst = !hasStarted
        hasStarted = true
        version += 1
        for index in stars.indices {
            if let same = things.first(where: { $0.id == stars[index].thing.id }) {
                stars[index].thing = same
                stars[index].isLeaving = false
            } else {
                stars[index].isLeaving = true
            }
        }
        var wait = Self.wait
        for thing in things where !stars.contains(where: { $0.thing.id == thing.id }) {
            let place = Self.place(for: thing.id, among: stars.map(\.place))
            stars.append(Star(thing: thing, place: place, window: window, way: isFirst ? 1 : 0,
                              wait: isFirst ? 0 : wait))
            wait += Self.apart
        }
    }

    /// `calm`: a star is simply there, or gone.
    func step(_ seconds: Double, calm: Bool) {
        guard isMoving else { return }
        version += 1
        for index in stars.indices {
            if stars[index].isLeaving {
                stars[index].way = calm ? 0 : max(stars[index].way - seconds / Self.fall, 0)
            } else if calm {
                stars[index].way = 1
                stars[index].wait = 0
            } else {
                let late = seconds - stars[index].wait
                stars[index].wait = max(-late, 0)
                stars[index].way = min(stars[index].way + max(late, 0) / Self.climb, 1)
            }
        }
        stars.removeAll { $0.isLeaving && $0.way <= 0 }
    }

    var isMoving: Bool {
        stars.contains { $0.isLeaving || $0.way < 1 }
    }

    /// The star under a finger, the nearest when two are close.
    func star(at column: Double, _ row: Double) -> Star? {
        func away(_ star: Star) -> Double {
            hypot(Double(star.place.column) + 0.5 - column, Double(star.place.row) + 0.5 - row)
        }
        return stars.filter { !$0.isLeaving && $0.way >= 1 && away($0) < Self.touch }.min { away($0) < away($1) }
    }

    // MARK: Places

    /// A thing's own place, the same all day: worked out from its id, six tiles or more from every other star. A full
    /// sky takes the freest place it finds.
    static func place(for id: UUID, among taken: [Place]) -> Place {
        let bytes = withUnsafeBytes(of: id.uuid) { Array($0) }
        let seed = bytes.reduce(17) { ($0 &* 31 &+ Int($1)) & 0xFFFFFF }
        var best = Place(column: columns.lowerBound, row: rows.lowerBound), room = -1.0
        for turn in 0 ..< 64 {
            let across = MosaicSceneArt.hash(seed, turn, 41), down = MosaicSceneArt.hash(seed, turn, 67)
            let place = Place(column: columns.lowerBound + Int(across * Double(columns.count)),
                              row: rows.lowerBound + Int(down * Double(rows.count)))
            let nearest = taken.map { $0.away(from: place) }.min() ?? .infinity
            if nearest >= space {
                return place
            }
            if nearest > room {
                (best, room) = (place, nearest)
            }
        }
        return best
    }

    // MARK: Light

    /// One lit tile: `share` of the picture gives way to `tone`.
    struct Tile: Equatable {
        var column: Int
        var row: Int
        var tone: SIMD3<Double>
        var share: Double
    }

    /// Every tile of every star, over the picture. `rest` is how bright a standing star at a place is.
    func tiles(time: Double, rest: (Place) -> Double) -> [Tile] {
        var tiles: [Tile] = []
        for (index, star) in stars.enumerated() where star.wait <= 0 {
            let place = Self.position(star, at: star.way)
            // Slow, each in its own time; still when nothing may move.
            let glow = time > 0 ? 0.89 + 0.11 * sin(time * 1.9 + Double(index) * 2) : 1
            let standing = rest(star.place) * glow
            let bright = star.way < 1 ? 1 + (standing - 1) * max((star.way - 0.85) / 0.15, 0) : standing
            if star.way < 1 {
                for step in 1 ... 6 {
                    let past = Self.position(star, eased: max(Self.ease(star.way) - Double(step) * 0.035, 0))
                    tiles.append(Tile(column: past.column, row: past.row, tone: star.thing.tone,
                                      share: 0.5 - Double(step) * 0.07))
                }
            }
            for (across, down, share) in Self.shape {
                tiles.append(Tile(column: place.column + across, row: place.row + down,
                                  tone: across == 0 && down == 0 ? Self.white : star.thing.tone,
                                  share: share * bright))
            }
        }
        return tiles
    }

    static func position(_ star: Star, at way: Double) -> Place {
        position(star, eased: ease(way))
    }

    /// A small curve to the right on the way up.
    private static func position(_ star: Star, eased part: Double) -> Place {
        let column = Double(star.window.column) + Double(star.place.column - star.window.column) * part
            + sin(part * .pi) * 7
        let row = Double(star.window.row) + Double(star.place.row - star.window.row) * part
        return Place(column: Int(column.rounded()), row: Int(row.rounded()))
    }

    private static func ease(_ way: Double) -> Double {
        way < 0.5 ? 4 * way * way * way : 1 - pow(2 - 2 * way, 3) / 2
    }

    private static let white = SIMD3(1, 0.98, 0.93)

    /// White in the middle, its color around it, and four short rays.
    private static let shape: [(Int, Int, Double)] = [
        (0, 0, 1), (1, 0, 1), (-1, 0, 1), (0, 1, 1), (0, -1, 1), (1, 1, 0.55), (-1, 1, 0.55), (1, -1, 0.55),
        (-1, -1, 0.55), (2, 0, 0.7), (-2, 0, 0.7), (0, 2, 0.7), (0, -2, 0.7), (3, 0, 0.3), (-3, 0, 0.3), (0, 3, 0.3),
        (0, -3, 0.3),
    ]
}
