import SwiftUI
import TesseraCore

/// The app icon (sheet 433): Home's town in tiles, in another picture on a day that matters. iOS shows its own alert
/// each time an icon changes, so it stays rare: never twice in a day, never more than twice in a week, and only while
/// he
/// rests on Home.
enum DayIcon: String, CaseIterable {
    case evening = "Evening", day = "Day", night = "Night", snow = "Snow", year = "New Year"
    /// The icon from before the town.
    case tess = "Tess"

    /// Its name in the asset catalog; nil is the app's own.
    var asset: String? {
        switch self {
        case .evening: nil
        case .day: "IconDay"
        case .night: "IconNight"
        case .snow: "IconSnow"
        case .year: "IconYear"
        case .tess: "IconTess"
        }
    }

    init(asset: String?) {
        self = Self.allCases.first { $0.asset == asset } ?? .evening
    }

    // MARK: What a day calls for

    /// December 31 and January 1, then snow where he is, then the first day of a season. Nil on an ordinary day, and on
    /// the first day of autumn, whose picture is the evening he has anyway.
    static func special(on now: Date, snows: Bool, calendar: Calendar = .current) -> DayIcon? {
        if isNewYear(now, calendar: calendar) {
            return .year
        }
        if snows {
            return .snow
        }
        return switch Season.first(on: now, calendar: calendar) {
        case .spring, .summer: .day
        case .winter: .night
        case .autumn, nil: nil
        }
    }

    static func isNewYear(_ date: Date, calendar: Calendar) -> Bool {
        let day = calendar.dateComponents([.month, .day], from: date)
        return (day.month == 12 && day.day == 31) || (day.month == 1 && day.day == 1)
    }

    /// The picture to change to now, or nil to leave it. `changes` are the days it changed on before.
    static func next(showing: DayIcon, special: DayIcon?, changes: [Date], now: Date,
                     calendar: Calendar = .current) -> DayIcon?
    {
        let today = calendar.startOfDay(for: now)
        func daysAgo(_ date: Date) -> Int {
            calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: today).day ?? 0
        }
        let recent = changes.map(daysAgo).filter { $0 >= 0 && $0 < 7 }
        // Two in a week is the most there is, so going back always has room.
        guard !recent.contains(0), recent.count < 2 else { return nil }
        var wanted = DayIcon.evening
        if let special {
            // The new year keeps its place: nothing else starts in the week before it.
            let isBeforeNewYear = (1 ... 7).contains { days in
                calendar.date(byAdding: .day, value: days, to: today).map { isNewYear($0, calendar: calendar) } ?? false
            }
            if special == showing || (recent.isEmpty && (special == .year || !isBeforeNewYear)) {
                wanted = special
            }
        }
        return wanted == showing ? nil : wanted
    }
}

/// The first day of a season, by the sun, in the north. Meeus' mean equinoxes and solstices: right to a quarter of an
/// hour, in the years this app will see.
enum Season: Int, CaseIterable {
    case spring, summer, autumn, winter

    /// When it begins in a year.
    func start(year: Int) -> Date {
        let terms: [Double] = switch self {
        case .spring: [2_451_623.80984, 365_242.37404, 0.05169, -0.00411, -0.00057]
        case .summer: [2_451_716.56767, 365_241.62603, 0.00325, 0.00888, -0.00030]
        case .autumn: [2_451_810.21715, 365_242.01767, -0.11575, 0.00337, 0.00078]
        case .winter: [2_451_900.05952, 365_242.74049, -0.06223, -0.00823, 0.00032]
        }
        let thousands = Double(year - 2000) / 1000
        let day = terms.reversed().reduce(0) { $0 * thousands + $1 }
        // Julian day 2440587.5 is the start of 1970.
        return Date(timeIntervalSince1970: (day - 2_440_587.5) * 86400)
    }

    /// The season that begins on this day.
    static func first(on date: Date, calendar: Calendar = .current) -> Season? {
        let year = calendar.component(.year, from: date)
        return allCases.first { calendar.isDate($0.start(year: year), inSameDayAs: date) }
    }
}

/// Changes the icon, and remembers the days it did. Nothing about him is kept or shown by it: only the date, the season
/// and snow from the forecast already on the phone.
@MainActor
final class DayIconKeeper {
    static let shared = DayIconKeeper()

    nonisolated static let choiceID = "appIcon"
    nonisolated static let byTheDay = "By the day"
    nonisolated static let choice = ReviewChoices.Choice(
        id: choiceID, name: "App icon", values: [byTheDay] + DayIcon.allCases.map(\.rawValue), defaultValue: byTheDay,
        says: [
            byTheDay: "The town at sunset, and another picture on a day that matters",
            DayIcon.evening.rawValue: "The town at sunset, every day", DayIcon.day.rawValue: "The town by day",
            DayIcon.night.rawValue: "The town under the moon", DayIcon.snow.rawValue: "The town in snow",
            DayIcon.year.rawValue: "The town with fireworks", DayIcon.tess.rawValue: "Tess alone, as it was before",
        ],
        readiness: .live
    )

    private static let changesKey = "dayIcon.changes"
    /// He has stopped going through the pictures in Settings before iOS lays its alert over them.
    private static let settles = 1.5

    private var waiting: Task<Void, Never>?
    /// He has opened the app and this visit's look at the day is still to come.
    private(set) var isDue = false

    /// He opened the app: on a day that matters the picture may change, on the next ordinary one it goes back. That
    /// waits until he rests on Home; if he never does, for another visit.
    func opened() {
        isDue = true
    }

    /// Home is on screen and nothing has happened there for a moment. Once a visit.
    func homeRests() {
        guard isDue else { return }
        isDue = false
        guard FeatureFlagStore.isRealLaunch, kept == nil, UIApplication.shared.applicationState == .active else {
            return
        }
        let now = AppClock.now
        guard let next = DayIcon.next(showing: showing, special: DayIcon.special(on: now, snows: Self.snows(now)),
                                      changes: changes, now: now) else { return }
        Task { await show(next, now: now) }
    }

    /// He picked in Settings. It waits until he has stopped going through them, so there is one alert and not six.
    func picked() {
        guard FeatureFlagStore.isRealLaunch else { return }
        after(Self.settles) { [weak self] in
            guard let self else { return }
            let now = AppClock.now
            let wanted = kept ?? DayIcon.special(on: now, snows: Self.snows(now)) ?? .evening
            if wanted != showing {
                await show(wanted, now: now)
            }
        }
    }

    /// The one he keeps; nil by the day.
    private var kept: DayIcon? {
        ReviewChoices.shared.value(of: Self.choiceID).flatMap(DayIcon.init(rawValue:))
    }

    private var showing: DayIcon {
        DayIcon(asset: UIApplication.shared.alternateIconName)
    }

    private var changes: [Date] {
        UserDefaults.standard.array(forKey: Self.changesKey) as? [Date] ?? []
    }

    private func after(_ seconds: Double, _ change: @escaping @MainActor () async -> Void) {
        waiting?.cancel()
        waiting = Task {
            try? await Task.sleep(for: .seconds(seconds))
            // iOS changes an icon only while the app is in front.
            guard !Task.isCancelled, UIApplication.shared.applicationState == .active else { return }
            await change()
        }
    }

    private func show(_ icon: DayIcon, now: Date) async {
        guard UIApplication.shared.supportsAlternateIcons else { return }
        do {
            try await UIApplication.shared.setAlternateIconName(icon.asset)
            UserDefaults.standard.set(Array((changes + [now]).suffix(4)), forKey: Self.changesKey)
        } catch {
            // It keeps the picture it has. The next time he opens the app it tries again.
        }
    }

    /// Whether it snows where he is today, now or later, by the live forecast; a sample's snow is nobody's.
    private static func snows(_ now: Date) -> Bool {
        guard LiveWeather.shared.current(now: now) != nil else { return false }
        let snapshot = LiveWeather.shared.snapshot(now: now)
        guard snapshot.missing == nil else { return false }
        return LookoutNight.isSnow(snapshot.kind) || (snapshot.hours + snapshot.ahead).contains {
            LookoutNight.isSnow($0.kind) && $0.date >= now && Calendar.current.isDate($0.date, inSameDayAs: now)
        }
    }
}
