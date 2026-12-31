import SwiftUI
import UIKit

/// The Lookout's page sky (283, 254-256; regraded for sheet 407): a real photograph by condition and hour band. The
/// photographs are the CC0 first working set in `Resources/WeatherPlates` (README in
/// docs/handoff/design-sheets/weather-plates). The page always reads in light ink, so his finger can go from a bright
/// afternoon into the night without the words changing color: each photograph is multiplied by its hour's own tone,
/// just deep enough that the ink reads over its brightest clouds, and deeper at the foot, where the small rows are.
struct LookoutPlate: Hashable {
    enum Band: String, Equatable, CaseIterable { case day, dusk, night }

    /// The file shown (without ".jpg"), one variant of its set.
    let file: String
    /// What the photograph is multiplied by, at the title, the glass and the rows.
    let grade: [UInt32]

    /// The files of each set (README: `<set>-<n>.jpg`).
    static let sets: [String: [String]] = [
        "clear-day": ["clear-day-1"], "clear-dusk": ["clear-dusk-1"], "clear-night": ["clear-night-1", "clear-night-2"],
        "broken-day": ["broken-day-1", "broken-day-2"], "broken-dusk": ["broken-dusk-1"],
        "overcast-day": ["overcast-day-1"], "overcast-dusk": ["overcast-dusk-1"],
        "cloudy-night": ["cloudy-night-1"], "fog-day": ["fog-day-1"],
    ]

    /// The brightest light in each photograph (its 97th part in 100) behind the title, the glass and the rows, in the
    /// page's own crop, measured from the files. The grade is worked out from it.
    static let brightest: [String: [UInt32]] = [
        "broken-day-1": [0xE5E6EC, 0xFFFFFB, 0xE1E8F7], "broken-day-2": [0xC1C4D1, 0xF7F2EF, 0xE8E8EC],
        "broken-dusk-1": [0xAAAEC9, 0xB4B4CD, 0xFFF9E1], "clear-day-1": [0xA7BDD4, 0xE6F1FE, 0xEFF7FD],
        "clear-dusk-1": [0x9E9EC0, 0xC4BCD4, 0xFFE4E3], "clear-night-1": [0x050812, 0x070915, 0x1C1D28],
        "clear-night-2": [0x06060D, 0x060811, 0x181B25], "cloudy-night-1": [0xACB9CA, 0xD0DCE7, 0xDCE5EC],
        "fog-day-1": [0xEEF5FF, 0xFBFFFF, 0xF9FEFF], "overcast-day-1": [0xCACBD3, 0xDCDBE0, 0xFFFDF6],
        "overcast-dusk-1": [0x898F9F, 0x9695A2, 0x8A8896],
    ]

    /// Where each part of the grade holds, down a page 874 pt tall; it eases from one to the next.
    static let places = [128.0 / 874, 205.0 / 874, 392.0 / 874]
    /// The page's ink on every photograph.
    static let ink: UInt32 = 0xEFE8DC
    /// The ink over the brightest light at the title, the glass and the rows (4.5 is the least for small text). From
    /// the caption down the second lines are fainter than the ink, and 9.5 for the ink is 4.4 for them.
    static let targets = [5.0, 4.5, 9.5]

    /// Night first (before 6, from 8 pm), then dawn and dusk (5 to 8, 5 pm to 8 pm), else day.
    static func band(at date: Date, calendar: Calendar = .current) -> Band {
        if WeatherKind.isNight(at: date, calendar: calendar) {
            return .night
        }
        let hour = calendar.component(.hour, from: date)
        return (5 ..< 8).contains(hour) || (17 ..< 20).contains(hour) ? .dusk : .day
    }

    private enum Sky { case clear, cloudy, overcast, rain, storm, fog, snow }

    private static func sky(_ kind: WeatherKind) -> Sky {
        switch kind {
        case .clear, .mainlyClear: .clear
        case .partlyCloudy: .cloudy
        case .overcast: .overcast
        case .fog: .fog
        case .drizzle, .rain, .heavyRain, .freezingDrizzle, .freezingRain: .rain
        case .thunderstorm, .thunderstormHail: .storm
        case .snow, .heavySnow, .snowGrains: .snow
        }
    }

    /// The set for a sky and band (board 255's table).
    static func set(for kind: WeatherKind, band: Band) -> String {
        switch (sky(kind), band) {
        case (.clear, .day): "clear-day"
        case (.clear, .dusk): "clear-dusk"
        case (.clear, .night): "clear-night"
        case (.cloudy, .day), (.snow, .day): "broken-day"
        case (.cloudy, .dusk): "broken-dusk"
        case (.overcast, .day), (.rain, .day), (.storm, .day): "overcast-day"
        case (.overcast, .dusk), (.rain, .dusk), (.storm, .dusk), (.snow, .dusk): "overcast-dusk"
        case (.fog, .day), (.fog, .dusk): "fog-day"
        case (_, .night): "cloudy-night"
        }
    }

    /// The tone a photograph is multiplied by, before it is made deep enough: the sky's own colors at the title, the
    /// glass and the rows (sheet 443). Full in clear weather, half as strong under clouds and rain, so a gray day stays
    /// gray. A clear night is already dark and keeps its own black.
    static func tones(_ set: String) -> [[Double]] {
        let day: [UInt32] = [0x2F74D0, 0x5E8FDC, 0x7F86CE]
        let dusk: [UInt32] = [0x5A3F98, 0x7A62B8, 0xA84F88]
        return switch set {
        case "clear-day", "broken-day": day.map { full($0, 0.85) }
        case "clear-dusk", "broken-dusk": dusk.map { full($0, 0.85) }
        case "overcast-dusk": dusk.map { full($0, 0.5) }
        case "cloudy-night": [0x18246C, 0x2C357F, 0x494A8E].map { full($0, 0.85) }
        case "clear-night": [[1, 1, 1], [1, 1, 1], [1, 1, 1]]
        default: day.map { full($0, 0.45) }
        }
    }

    /// A color of the sky as a tone: as bright as it goes, and `strength` of the way from white to it.
    private static func full(_ hex: UInt32, _ strength: Double) -> [Double] {
        let channels = [16, 8, 0].map { Double((hex >> $0) & 0xFF) }
        let top = max(channels.max() ?? 1, 1)
        return channels.map { 1 - strength * (1 - $0 / top) }
    }

    /// How much light the weather and the hour leave.
    static func light(for kind: WeatherKind, set: String) -> Double {
        let byWeather: Double = switch sky(kind) {
        case .clear, .cloudy, .snow, .fog: 1
        case .overcast: 0.94
        case .rain: 0.82
        case .storm: 0.64
        }
        return byWeather * (set == "cloudy-night" ? 0.6 : 1)
    }

    /// The plate for this moment. The variant is the day's (it holds all day, then the next one), so the page never
    /// jumps between variants on a redraw. `dark` (the Black look) deepens the plate a little more.
    static func pick(kind: WeatherKind, at date: Date, dark: Bool = false, calendar: Calendar = .current)
        -> LookoutPlate
    {
        let set = set(for: kind, band: band(at: date, calendar: calendar))
        let files = sets[set] ?? ["clear-day-1"]
        // Noon, so a clock change never repeats a day or skips one.
        let noon = calendar.startOfDay(for: date).addingTimeInterval(12 * 3600)
        let day = Int((noon.timeIntervalSinceReferenceDate / 86400).rounded(.down))
        let file = files[abs(day) % files.count]
        let light = light(for: kind, set: set) * (dark ? 0.85 : 1)
        let tones = tones(set)
        let measured = brightest[file] ?? [0xFFFFFF, 0xFFFFFF, 0xFFFFFF]
        return LookoutPlate(file: file, grade: zip(zip(measured, targets), tones).map { place, tone in
            let (white, target) = place
            var depth = 1.0
            while depth > 0.05, contrast(ink, multiply(white, hex(tone, depth))) < target {
                depth -= 0.01
            }
            return hex(tone, depth * light)
        })
    }

    /// The plates for the glass's hours, first to last.
    static func night(_ night: LookoutNight, dark: Bool, calendar: Calendar = .current) -> [LookoutPlate] {
        // One night keeps one variant: the photograph never changes at midnight.
        guard let first = night.points.first?.date else { return [] }
        let day = calendar.startOfDay(for: first)
        return night.points.map { point in
            let hour = calendar.dateComponents([.hour, .minute], from: point.date)
            let sameDay = calendar.date(bySettingHour: hour.hour ?? 0, minute: hour.minute ?? 0, second: 0, of: day)
            return pick(kind: point.kind, at: sameDay ?? point.date, dark: dark, calendar: calendar)
        }
    }

    private static func hex(_ tone: [Double], _ depth: Double) -> UInt32 {
        tone.reduce(0) { $0 << 8 | UInt32(min(max($1 * depth, 0), 1) * 255) }
    }

    static func multiply(_ base: UInt32, _ over: UInt32) -> UInt32 {
        func channel(_ shift: UInt32) -> UInt32 {
            ((base >> shift & 0xFF) * (over >> shift & 0xFF) / 255) << shift
        }
        return channel(16) | channel(8) | channel(0)
    }

    static func contrast(_ first: UInt32, _ second: UInt32) -> Double {
        LookoutSky.contrast(first, second)
    }

    /// The photograph cropped to the page and graded, as one flat image. Safe off the main thread.
    nonisolated func graded() -> UIImage? {
        guard let path = Bundle.main.path(forResource: file, ofType: "jpg"),
              let photo = UIImage(contentsOfFile: path) else { return nil }
        let size = Self.page
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let scale = max(size.width / photo.size.width, size.height / photo.size.height)
            let drawn = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
            photo.draw(in: CGRect(x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2,
                                  width: drawn.width, height: drawn.height))
            let stops = Self.stops(grade)
            let colors = stops.map { stop in
                UIColor(red: stop.color[0], green: stop.color[1], blue: stop.color[2], alpha: 1).cgColor
            } as CFArray
            guard let tone = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors,
                                        locations: stops.map { CGFloat($0.place) }) else { return }
            renderer.cgContext.setBlendMode(.multiply)
            renderer.cgContext.drawLinearGradient(tone, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }
    }

    /// The page's shape at the photographs' own height, so grading loses nothing.
    private static let page = CGSize(width: 736, height: 1600)

    /// The grade down the page, eased between its three places so no band shows.
    static func stops(_ grade: [UInt32]) -> [(place: Double, color: [Double])] {
        let parts = grade.map { hex in [16, 8, 0].map { Double(hex >> UInt32($0) & 0xFF) / 255 } }
        var stops: [(place: Double, color: [Double])] = [(0, parts[0])]
        for (from, to) in [(0, 1), (1, 2)] {
            for step in 0 ... 8 {
                let part = Double(step) / 8
                let eased = LookoutNight.smooth(part)
                stops.append((places[from] + (places[to] - places[from]) * part,
                              zip(parts[from], parts[to]).map { $0 + ($1 - $0) * eased }))
            }
        }
        return stops + [(1, parts[2])]
    }
}

/// The night's graded photographs, made off the main thread as the room opens (what is on screen first), so neither
/// opening nor the first pull waits for a file.
@MainActor
@Observable
final class LookoutPlateStore {
    static let shared = LookoutPlateStore()

    private var made: [LookoutPlate: UIImage] = [:]
    @ObservationIgnored private var wanted: Set<LookoutPlate> = []
    @ObservationIgnored private var making: Set<LookoutPlate> = []

    func image(_ plate: LookoutPlate) -> UIImage? {
        made[plate]
    }

    /// Keeps these plates and the ones before them, which may still be fading out, and lets the rest go.
    func prepare(_ plates: [LookoutPlate]) {
        let before = wanted
        wanted = Set(plates)
        if made.keys.contains(where: { !wanted.contains($0) && !before.contains($0) }) {
            made = made.filter { wanted.contains($0.key) || before.contains($0.key) }
        }
        for plate in plates where made[plate] == nil && !making.contains(plate) {
            making.insert(plate)
            Task {
                let image = await Task.detached(priority: .userInitiated) { plate.graded() }.value
                making.remove(plate)
                if wanted.contains(plate) {
                    made[plate] = image
                }
            }
        }
    }
}
