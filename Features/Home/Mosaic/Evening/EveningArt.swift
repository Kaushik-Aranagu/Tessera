import Foundation

/// The evening in the mosaic's own tiles (sheet 407): the sky by the sun, hills, the sea, the rain, and a small town
/// with one lit window for each thing still ahead. It runs on past the window on every side, so its edge is more of the
/// same picture, warming toward the horizon.
///
/// The whole picture is worked out once a frame and then read tile by tile. Only the main thread touches it.
final class EveningArt: @unchecked Sendable {
    let facts: EveningFacts
    /// Hours from now the picture stands at.
    var offset = 0.0
    /// What he finished today, over the town (sheet 430).
    var sky: DoneSky?
    /// The fireworks and the fish (sheet 437).
    var life: LakeLife?

    /// The tiles it has, in the window's own places: the window is 0 ..< 88 by 0 ..< 28.
    static let columns = -16 ..< 104
    static let rows = -16 ..< 44
    /// The row the water starts on.
    static let horizon = 23

    typealias Tone = SIMD3<Double>

    private var tiles: [Tone]
    private var painted: (offset: Double, time: Double, stars: Int, life: Int)?
    private var still: [Tone] = []

    init(facts: EveningFacts) {
        self.facts = facts
        tiles = Array(repeating: .zero, count: Self.columns.count * Self.rows.count)
    }

    // MARK: Reading

    /// The tile now: at `offset`, `time` seconds into its own slow life (0 holds it still).
    func colour(column: Int, row: Int, time: Double) -> MosaicTriple {
        // An hour of its life is as good as a year, and keeps the waves exact.
        let time = time.truncatingRemainder(dividingBy: 3600)
        let stars = sky?.version ?? 0
        let lives = life?.version ?? 0
        if painted?.offset != offset || painted?.time != time || painted?.stars != stars || painted?.life != lives {
            paint(at: offset, time: time, into: &tiles)
            star(at: offset, time: time, into: &tiles)
            // It happens now, so an hour he pulls to doesn't have it.
            if let life, offset < 0.5 {
                lay(life.tiles(), into: &tiles)
            }
            painted = (offset, time, stars, lives)
        }
        return Self.triple(tiles[Self.place(column, row)])
    }

    /// The tile at now, holding still: what the mosaic changes into and out of. Without what he finished, which comes
    /// and goes on its own.
    func bake(column: Int, row: Int) -> MosaicTriple {
        if still.isEmpty {
            still = tiles
            paint(at: 0, time: 0, into: &still)
        }
        return Self.triple(still[Self.place(column, row)])
    }

    private static func place(_ column: Int, _ row: Int) -> Int {
        let column = min(max(column, columns.lowerBound), columns.upperBound - 1) - columns.lowerBound
        let row = min(max(row, rows.lowerBound), rows.upperBound - 1) - rows.lowerBound
        return column + row * columns.count
    }

    private static func triple(_ tone: Tone) -> MosaicTriple {
        (tone.x, tone.y, tone.z)
    }

    /// What the edge warms toward: the horizon.
    func edge(ground: MosaicTriple) -> MosaicTriple {
        MosaicColour.lightUngrade(Self.triple(light(at: offset).low), ground: ground)
    }

    // MARK: The hour

    /// Everything the hour decides, worked out once for the whole picture.
    struct Light {
        var top: Tone
        var middle: Tone
        var low: Tone
        /// 0 by day, 1 by night.
        var night: Double
        var rain: Double
        /// How far rain or snow covers the sky.
        var cloud: Double
        /// In the picture's own tiles; nil when it is down.
        var sun: SIMD2<Double>?
        var moon: SIMD2<Double>?
        var lit: Int
    }

    func light(at offset: Double) -> Light {
        let hour = facts.clock + offset
        let rise = facts.sunrise, set = max(facts.sunset, facts.sunrise + 1)
        let rain = facts.rain(at: offset), cloud = max(rain, facts.snow(at: offset))
        var sky = Self.sky(hour, rise: rise, set: set)
        // Rain or snow takes the color out of the sky, so the hour still reads as wet when nothing may move.
        let grey = Tone(0.36, 0.40, 0.48) * (0.45 + 0.55 * max(sky.0.max(), 0.3))
        sky = (
            Self.mix(sky.0, grey, cloud * 0.45),
            Self.mix(sky.1, grey, cloud * 0.5),
            Self.mix(sky.2, grey, cloud * 0.4)
        )
        var light = Light(top: sky.0, middle: sky.1, low: sky.2, night: 0, rain: rain, cloud: cloud,
                          lit: min(facts.ahead(at: offset), 4))
        for day in [-24.0, 0, 24] {
            // The sun's own arc for the day, flat across the top.
            let part = (hour - rise - day) / (set - rise)
            if part > -0.12, part < 1.12 {
                let height = min(29 * sin(part * .pi), 17)
                light.sun = SIMD2(20 + 44 * part, Double(Self.horizon) - height)
            }
            // The night that follows it.
            let dusk = set + day, dawn = rise + day + 24
            light.night = max(light.night, Self.smooth((hour - dusk - 0.9) / 1.6)
                * (1 - Self.smooth((hour - dawn + 1.6) / 1.4)))
            let across = (hour - dusk - 1.4) / max(dawn - dusk - 2.4, 1)
            if across > 0, across < 1 {
                light.moon = SIMD2(6 + 74 * across, 14 - 10 * sin(across * .pi))
            }
        }
        return light
    }

    /// Three colors down the sky, by where the sun is. The dawn and dusk of any season keep their own length.
    private static func sky(_ hour: Double, rise: Double, set: Double) -> (Tone, Tone, Tone) {
        var stops: [(Double, Int)] = []
        for day in [-24.0, 0, 24] {
            let dusk = set + day, dawn = rise + day + 24
            stops += [(dusk - 1.1, 0), (dusk, 1), (dusk + 1.3, 2), (dusk + 2.9, 3), ((dusk + dawn) / 2 + 0.35, 4),
                      (dawn - 2.2, 5), (dawn, 6), (dawn + 1.8, 7)]
        }
        for index in 1 ..< stops.count where stops[index].0 <= stops[index - 1].0 {
            stops[index].0 = stops[index - 1].0 + 0.01
        }
        let next = stops.firstIndex { $0.0 > hour } ?? stops.count - 1
        let low = stops[max(next - 1, 0)], high = stops[next]
        let part = min(max((hour - low.0) / max(high.0 - low.0, 0.01), 0), 1)
        let from = skies[low.1], to = skies[high.1]
        return (mix(from[0], to[0], part), mix(from[1], to[1], part), mix(from[2], to[2], part))
    }

    /// Top, middle and horizon: before sunset, sunset, dusk, night, the middle of the night, before dawn, sunrise, day.
    private static let skies: [[Tone]] = [
        [0x4E8FC9, 0x9CC6E0, 0xF3DDB0], [0x34347F, 0xC2567E, 0xFFAE78], [0x1F2263, 0x53387F, 0xC0607A],
        [0x10143C, 0x222859, 0x4A3E78], [0x080B22, 0x10163A, 0x20264F], [0x141A48, 0x3A3570, 0x8A5A86],
        [0x5B86C4, 0xE8A9A0, 0xFFD9A8], [0x5C9BD6, 0xA9D2EA, 0xF6E9C8],
    ].map { $0.map(tone) }

    // MARK: Painting

    private func paint(at offset: Double, time: Double, into tiles: inout [Tone]) {
        let light = light(at: offset)
        let down = Double(Self.horizon)
        let hill = Self.mix(light.top, Tone(0.08, 0.08, 0.20), 0.55)
        let width = Self.columns.count
        // Where the light lies on the water: the moon's by night, the sun's while it is low.
        let low = light.sun.flatMap { $0.y > 5 && $0.y < down + 6 ? $0 : nil }
        let path = light.night > 0.5 ? light.moon : low
        let pathTone = light.night > 0.5 ? Tone(0.84, 0.84, 0.90) : Tone(1, 0.83, 0.60)
        let flicker = Int(time * 3)
        for row in Self.rows {
            let y = Double(row)
            let base = row < Self.horizon ? Self.above(y + 14, light) : Self.below(y - down, light)
            let swell = sin(y * 2.7 - time * 1.1)
            for column in Self.columns {
                let x = Double(column)
                let at = column - Self.columns.lowerBound + (row - Self.rows.lowerBound) * width
                var tone = base
                if row < Self.horizon {
                    if light.night > 0.02, row < 10, Self.stars[at] > 0.988 {
                        let blink = 0.55 + 0.45 * sin(time * 1.7 + Self.stars[at] * 900)
                        tone = Self.mix(tone, Tone(1, 0.98, 0.92), light.night * blink * (1 - light.cloud * 0.8))
                    }
                    tone = Self.lights(tone, x: x, y: y, light)
                    let ridge = Self.ridges[column - Self.columns.lowerBound]
                    if y > ridge {
                        tone = Self.mix(tone, hill, 0.72)
                        if y > ridge + 6 + 2 * sin(x * 0.2) {
                            tone = Self.mix(tone, Tone(0.055, 0.063, 0.157), 0.5)
                        }
                    }
                } else {
                    let wave = sin(x * 0.5 + y * 1.9 + time * 1.6) + swell
                    if let path, abs(x - path.x - wave * 1.2) < 2 + (y - down) * 0.42,
                       MosaicSceneArt.hash(flicker + column * 7, row, 31) > 0.42
                    {
                        tone = Self.mix(tone, pathTone, 0.62 * max(1 - (y - down) / 42, 0))
                    }
                    if wave > 1.5 {
                        tone = Self.mix(tone, Tone(1, 1, 1), 0.07)
                    }
                }
                if light.rain > 0.02, time > 0, row < Self.horizon + 2 {
                    let turn = Self.drops[column - Self.columns.lowerBound]
                    let fallen = y + 40 + time * (38 + turn * 20) + turn * 200
                    if turn > 0, fallen.truncatingRemainder(dividingBy: 26) < 3.2 {
                        tone = Self.mix(tone, Tone(0.75, 0.80, 0.94), 0.42 * light.rain)
                    }
                }
                tiles[at] = tone
            }
        }
        town(light, time: time, into: &tiles)
        snow(at: offset, time: time, night: light.night, into: &tiles)
    }

    // MARK: Snow

    /// It lies on the roofs and the hill's edge as it does outside (sheet 437), and falls while it falls there.
    private func snow(at offset: Double, time: Double, night: Double, into tiles: inout [Tone]) {
        let cover = facts.snowCover(at: offset), falling = facts.snow(at: offset)
        let glow = 1 - 0.25 * night
        if cover > 0 {
            for column in Self.columns {
                let index = column - Self.columns.lowerBound
                let row = Self.edges[index]
                guard row < Self.horizon, Double((index * 7) % 11) / 11 < cover * 1.3 else { continue }
                let at = Self.place(column, row)
                tiles[at] = Self.mix(tiles[at], Tone(0.93, 0.94, 0.99) * glow, 0.95)
                if cover > 0.72, (index * 5) % 7 < 4 {
                    let under = Self.place(column, row + 1)
                    tiles[under] = Self.mix(tiles[under], Tone(0.84, 0.87, 0.96) * glow, 0.8)
                }
            }
        }
        guard falling > 0.02 else { return }
        let high = Double(Self.horizon - Self.rows.lowerBound), wide = Double(Self.columns.count)
        for (index, flake) in Self.flakes.enumerated()
            where Double(index) < Double(Self.flakes.count) * (0.4 + falling)
        {
            let row = (flake.y * high + time * (2.4 + flake.z * 3)).truncatingRemainder(dividingBy: high)
            let column = (flake.x * wide + sin(time * 0.7 + Double(index)) * 1.6 + wide)
                .truncatingRemainder(dividingBy: wide)
            let at = Self.place(Self.columns.lowerBound + Int(column), Self.rows.lowerBound + Int(row))
            tiles[at] = Self.mix(tiles[at], Tone(0.96, 0.96, 1), 0.35 + 0.6 * flake.z)
        }
    }

    private static func above(_ y: Double, _ light: Light) -> Tone {
        let part = min(max(y / 37, 0), 1)
        return part < 0.55 ? mix(light.top, light.middle, part / 0.55)
            : mix(light.middle, light.low, (part - 0.55) / 0.45)
    }

    private static func below(_ depth: Double, _ light: Light) -> Tone {
        mix(light.low, light.top, min(max(depth / 21 * 1.25 + 0.12, 0), 1))
    }

    /// The sun with its glow, and the moon.
    private static func lights(_ tone: Tone, x: Double, y: Double, _ light: Light) -> Tone {
        var tone = tone
        if let sun = light.sun {
            let away = ((x - sun.x) * (x - sun.x) + (y - sun.y) * (y - sun.y)).squareRoot()
            let clear = 1 - light.cloud * 0.7
            if away < 5.6 {
                tone = mix(tone, Tone(1, 0.92, 0.68), 0.95 * clear)
            } else if away < 15 {
                tone = mix(tone, Tone(1, 0.84, 0.62), 0.4 * (1 - away / 15) * clear)
            }
        }
        if let moon = light.moon, light.night > 0.02 {
            let dx = x - moon.x, dy = y - moon.y
            if (dx * dx + dy * dy).squareRoot() < 4.4,
               ((dx - 2.1) * (dx - 2.1) + (dy + 1) * (dy + 1)).squareRoot() > 3.7
            {
                tone = mix(tone, Tone(0.98, 0.94, 0.84), light.night * (1 - light.cloud * 0.55))
            }
        }
        return tone
    }

    // MARK: What is done

    private func star(at offset: Double, time: Double, into tiles: inout [Tone]) {
        guard let sky, !sky.stars.isEmpty else { return }
        let light = light(at: offset)
        lay(sky.tiles(time: time, rest: { starlight(at: $0, light, offset: offset) }), into: &tiles)
    }

    private func lay(_ lights: [DoneSky.Tile], into tiles: inout [Tone]) {
        for tile in lights where Self.columns.contains(tile.column) && Self.rows.contains(tile.row) {
            let at = Self.place(tile.column, tile.row)
            tiles[at] = Self.mix(tiles[at], tile.tone, min(max(tile.share, 0), 1))
        }
    }

    /// How bright a star stands there: faint by day and in rain, bright by night. It gives way to the sun and the moon
    /// as they pass, and is gone when his day turns over at 4 am.
    func starlight(at place: DoneSky.Place, _ light: Light, offset: Double) -> Double {
        var bright = (0.42 + 0.58 * light.night) * (1 - 0.6 * light.rain)
        for lamp in [light.sun, light.night > 0.02 ? light.moon : nil].compactMap(\.self) {
            let away = hypot(Double(place.column) - lamp.x, Double(place.row) - lamp.y)
            bright *= Self.smooth((away - 7) / 5)
        }
        return bright * Self.smooth((facts.tonightEnds - offset) / 0.5)
    }

    // MARK: The town

    /// Left edge, width, height and whether it has a pitched roof.
    static let houses: [(left: Int, width: Int, height: Int, pitched: Bool)] = [
        (7, 8, 7, true), (17, 6, 12, false), (25, 9, 6, true), (36, 6, 9, true),
    ]

    /// Each house's window: two tiles by two.
    static func window(_ house: Int) -> (column: Int, row: Int) {
        let (left, width, height, _) = houses[house]
        return (left + width / 2 - 1, horizon + 1 - height + 2)
    }

    private func town(_ light: Light, time: Double, into tiles: inout [Tone]) {
        let night = Tone(0.13, 0.10, 0.20)
        let day = Self.mix(light.top, Tone(0.12, 0.10, 0.20), 0.55)
        let wall = Self.mix(night, day, 1 - light.night * 0.8)
        let shade = Tone(0.094, 0.078, 0.18)
        func set(_ column: Int, _ row: Int, _ change: (Tone) -> Tone) {
            let at = Self.place(column, row)
            tiles[at] = change(tiles[at])
        }
        for (index, house) in Self.houses.enumerated() {
            let isLit = index < light.lit
            let top = Self.horizon + 1 - house.height, middle = Double(house.left) + Double(house.width - 1) / 2
            for column in house.left ..< house.left + house.width {
                let away = abs(Double(column) - middle)
                let roof = house.pitched ? Double(top) - (Double(house.width) / 2 - away) : Double(top)
                for row in Int(roof.rounded(.up)) ... Self.horizon {
                    set(column, row) { _ in row < top ? wall * 0.75 : wall }
                }
                // It stands in the water too, and its light with it.
                for step in 1 ... max(Int(Double(house.height) * 0.6), 1) {
                    let row = Self.horizon + step
                    set(column, row) { Self.mix($0, shade, 0.32) }
                    if isLit, away < 1.2, (row + Int(time * 2)) % 2 != 0 {
                        set(column, row) { Self.mix($0, Tone(1, 0.86, 0.60), 0.45) }
                    }
                }
            }
            let window = Self.window(index)
            // It breathes like a fire behind a curtain.
            let warm = 0.5 + 0.5 * sin(time * 2 + Double(index) * 2)
            for column in window.column ... window.column + 1 {
                for row in window.row ... window.row + 1 {
                    set(column, row) { wall in
                        isLit ? Tone(1, 0.86 + 0.06 * warm, 0.56 + 0.14 * warm)
                            : Self.mix(wall, Tone(0.38, 0.35, 0.49), 0.3)
                    }
                }
            }
        }
    }

    // MARK: Fixed things

    private static let ridges: [Double] = columns.map { column in
        let x = Double(column) + 6
        return 20 - 5 * sin(x * 0.055 + 0.6) - 4 * sin(x * 0.11 + 2) - 1.5 * sin(x * 0.3)
    }

    private static let stars: [Double] = rows.flatMap { row in
        columns.map { MosaicSceneArt.hash($0, row, 77) }
    }

    /// The top of what stands in each column, where snow lies: a roof, or the near edge of the hill.
    private static let edges: [Int] = columns.map { column in
        var top = ridges[column - columns.lowerBound] + 6
        for house in houses where column >= house.left && column < house.left + house.width {
            let away = abs(Double(column - house.left) - Double(house.width - 1) / 2)
            let wall = Double(horizon + 1 - house.height)
            top = min(top, (house.pitched ? wall - (Double(house.width) / 2 - away) : wall).rounded(.up))
        }
        return Int(top.rounded())
    }

    /// Where each flake starts, across and down, and how near it is, all 0 to 1.
    private static let flakes: [SIMD3<Double>] = (0 ..< 120).map { index in
        SIMD3(MosaicSceneArt.hash(index, 1, 19), MosaicSceneArt.hash(index, 2, 29),
              0.25 + 0.75 * MosaicSceneArt.hash(index, 3, 43))
    }

    /// Which columns rain falls down, and how it is spaced; 0 is a dry one.
    private static let drops: [Double] = columns.map { column in
        MosaicSceneArt.hash(column, 3, 91) > 0.62 ? 0.02 + 0.98 * MosaicSceneArt.hash(column, 5, 53) : 0
    }

    static func mix(_ from: Tone, _ to: Tone, _ amount: Double) -> Tone {
        from + (to - from) * amount
    }

    private static func smooth(_ part: Double) -> Double {
        LookoutNight.smooth(part)
    }

    private static func tone(_ hex: UInt32) -> Tone {
        let color = MosaicSceneArt.safe(MosaicColour.hex(hex))
        return Tone(color.red, color.green, color.blue)
    }
}
