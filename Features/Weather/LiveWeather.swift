import CoreLocation
import Observation
import SwiftUI
import TesseraCore
import UserNotifications

/// The live forecast (Open-Meteo, free, no key). The Lookout asks for it when it opens; the phone gives a rough
/// position once, the source rounds it to a tenth of a degree, and only that leaves the phone. The position is a local
/// value here: never kept, logged or stored. The report stays in memory. Without one (no permission, no network,
/// the simulator) the Lookout shows its sample and says why.
@MainActor
@Observable
final class LiveWeather {
    typealias Locate = @MainActor (_ mayAsk: Bool) async throws -> CLLocationCoordinate2D

    static let shared = LiveWeather()

    enum State: Equatable {
        /// Not asked for: the simulator, or not opened yet.
        case idle
        case loading, live, noLocation, failed
    }

    private(set) var state = State.idle
    private(set) var report: WeatherReport?

    /// A held report is worth showing for this long when a new one can't be had.
    static let longest: TimeInterval = 6 * 3600

    @ObservationIgnored private let source: any WeatherSource
    @ObservationIgnored private let locate: Locate
    @ObservationIgnored private let allowed: @MainActor () -> Bool
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var cached: (key: Date, report: Date, fahrenheit: Bool, snapshot: WeatherSnapshot)?

    init(
        source: any WeatherSource = OpenMeteoSource(),
        locate: @escaping Locate = { try await RoughLocation().once(mayAsk: $0) },
        allowed: @escaping @MainActor () -> Bool = { LiveWeather.isAllowed }
    ) {
        self.source = source
        self.locate = locate
        self.allowed = allowed
    }

    /// Real on his phone, sample data or not: the sky is no data of his, nothing of it is kept, and a made-up forecast
    /// is
    /// no use to anyone. On the simulator only with `-liveWeather`, so a recording stays the same.
    static var isAllowed: Bool {
        !LaunchFlags.allowed || LaunchFlags.has("-liveWeather")
    }

    /// Fetches when the held report is over 30 minutes old. `mayAsk` lets iOS ask him for his location (only the
    /// Lookout does, when he opens it).
    func refresh(mayAsk: Bool, now: Date = .now) async {
        guard allowed(), !busy, !WeatherFetchRules.isFresh(fetchedAt: report?.fetchedAt, now: now) else { return }
        busy = true
        defer { busy = false }
        if report == nil {
            state = .loading
        }
        do {
            let place = try await locate(mayAsk)
            report = try await source.forecast(latitude: place.latitude, longitude: place.longitude, now: now)
            state = .live
            // Only a new forecast plans again: a failed fetch leaves the notice that is already planned.
            await RainAlert.shared.plan(from: report)
        } catch is RoughLocation.Refused {
            state = .noLocation
        } catch {
            state = .failed
        }
    }

    /// The report while it is worth showing.
    func current(now: Date) -> WeatherReport? {
        guard allowed(), let report, now.timeIntervalSince(report.fetchedAt) < Self.longest else { return nil }
        return report
    }

    /// What the Lookout draws: the live forecast, else the sample with its reason.
    func snapshot(now: Date, fahrenheit: Bool = Locale.current.measurementSystem == .us) -> WeatherSnapshot {
        if let report = current(now: now) {
            if let cached, cached.key == now, cached.report == report.fetchedAt, cached.fahrenheit == fahrenheit {
                return cached.snapshot
            }
            if let made = WeatherSnapshot(report: report, now: now, fahrenheit: fahrenheit, isSample: false) {
                cached = (now, report.fetchedAt, fahrenheit, made)
                return made
            }
        }
        var sample = WeatherSample.snapshot(now: now, fahrenheit: fahrenheit)
        sample.sampleReason = switch allowed() ? state : .idle {
        case .loading: ", getting the forecast"
        case .noLocation: ", location is off for Tessera"
        case .failed, .live: ", the forecast didn’t load"
        case .idle: nil
        }
        return sample
    }

    /// Home's weather face, from the same forecast, so Home and the Lookout never disagree.
    func mosaic(now: Date) -> MosaicWeatherReading? {
        guard let report = current(now: now) else { return SampleWeatherSource().reading(now: now) }
        let snapshot = snapshot(now: now)
        guard !snapshot.isSample else { return SampleWeatherSource().reading(now: now) }
        let wet = WeatherWords.isWet(snapshot.kind)
        let turn = snapshot.hours.first { WeatherWords.isWet($0.kind) != wet }
        return MosaicWeatherReading(
            temperature: snapshot.temperature, fahrenheit: snapshot.fahrenheit, condition: report.now.condition.scene,
            next: turn.map {
                let hour = Calendar.current.component(.hour, from: $0.date) % 12
                return .init(word: wet ? "Dry" : WeatherWords.short($0.kind, night: false), hour: hour == 0 ? 12 : hour)
            },
            week: snapshot.week.map(\.high), isSample: false
        )
    }
}

/// Keeps the forecast fresh while the Lookout shows: now, then each half hour.
struct LiveWeatherLife: ViewModifier {
    func body(content: Content) -> some View {
        content.task {
            while !Task.isCancelled {
                await LiveWeather.shared.refresh(mayAsk: true)
                try? await Task.sleep(for: .seconds(WeatherFetchRules.cacheLife))
            }
        }
    }
}

/// One rough position from the phone (reduced accuracy, a few kilometres), then nothing: no tracking, nothing kept.
@MainActor
final class RoughLocation: NSObject, @preconcurrency CLLocationManagerDelegate {
    struct Refused: Error {}
    struct Unknown: Error {}

    private let manager = CLLocationManager()
    private var waiting: CheckedContinuation<CLLocationCoordinate2D, any Error>?

    func once(mayAsk: Bool) async throws -> CLLocationCoordinate2D {
        if manager.authorizationStatus == .notDetermined, !mayAsk {
            throw Refused()
        }
        manager.desiredAccuracy = kCLLocationAccuracyReduced
        return try await withCheckedThrowingContinuation { continuation in
            waiting = continuation
            // Setting the delegate reports the current permission, which starts the request.
            manager.delegate = self
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard waiting != nil else { return }
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        default: finish(.failure(Refused()))
        }
    }

    func locationManager(_: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        finish(locations.last.map { .success($0.coordinate) } ?? .failure(Unknown()))
    }

    func locationManager(_: CLLocationManager, didFailWithError _: any Error) {
        finish(.failure(Unknown()))
    }

    private func finish(_ result: Result<CLLocationCoordinate2D, any Error>) {
        waiting?.resume(with: result)
        waiting = nil
    }
}

/// The rain alert: one notice half an hour before the next rain or snow the last forecast holds. Planned again at each
/// new forecast and when he turns the switch; the sample never plans one.
@MainActor
final class RainAlert {
    static let shared = RainAlert()
    static let identifier = "tessera.rain"
    nonisolated static let lead: TimeInterval = 30 * 60

    struct Notice: Equatable {
        let at: Date
        let title: String
        let body: String
    }

    /// The notice a report calls for: the first hour something starts to fall, with half an hour still to go.
    nonisolated static func notice(for report: WeatherReport, now: Date, calendar: Calendar = .current) -> Notice? {
        var wasWet = report.now.condition.isPrecipitation
        // Within three hours the quarter hours know better than the hour.
        if !wasWet, case let .starts(date) = report.rainSoon(at: now), date.addingTimeInterval(-lead) > now {
            let kind = report.hourly.first { $0.time > now && $0.condition.isPrecipitation }
                .flatMap { WeatherKind(rawValue: $0.condition.rawValue) } ?? .rain
            return Notice(
                at: date.addingTimeInterval(-lead),
                title: "\(WeatherWords.name(kind, night: false)) around \(WeatherWords.about(date, calendar: calendar))",
                body: "It starts in about 30 minutes"
            )
        }
        for hour in report.hourly where hour.time > now {
            let wet = hour.condition.isPrecipitation
            defer { wasWet = wet }
            let at = hour.time.addingTimeInterval(-lead)
            guard wet, !wasWet, at > now else { continue }
            let kind = WeatherKind(rawValue: hour.condition.rawValue) ?? .rain
            return Notice(
                at: at,
                title: "\(WeatherWords.name(kind, night: false)) at \(WeatherWords.hour(hour.time, calendar: calendar))",
                body: "It starts in about 30 minutes"
            )
        }
        return nil
    }

    /// Clears the planned notice and, when the switch is on and the forecast is live, plans the next.
    func plan(from report: WeatherReport?, askFirst: Bool = false, now: Date = .now) async {
        guard LiveWeather.isAllowed else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
        guard WeatherRainAlert.isOn() else { return }
        if askFirst {
            await NotificationPermission.requestOnce(center)
        }
        guard let report, let notice = Self.notice(for: report, now: now) else { return }
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, notice.at.timeIntervalSince(now)),
                                                        repeats: false)
        try? await center.add(UNNotificationRequest(identifier: Self.identifier, content: content, trigger: trigger))
    }
}
