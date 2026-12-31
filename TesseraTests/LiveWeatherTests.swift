import CoreLocation
import Foundation
@testable import Tessera
import TesseraCore
import Testing

/// The live forecast behind the Lookout: what a report becomes, the reason the sample shows, and the rain notice.
@MainActor
struct LiveWeatherTests {
    private let calendar = Calendar.current

    /// 5 pm on a fixed day.
    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 17, minute: 10)) ?? .now
    }

    private struct Source: WeatherSource {
        let report: WeatherReport?
        func forecast(latitude _: Double, longitude _: Double, now _: Date) async throws -> WeatherReport {
            guard let report else { throw WeatherError("offline") }
            return report
        }
    }

    /// Dry until 7 pm, rain to midnight, clear from 1 am; the wind gusts until 10 pm.
    private func report() -> WeatherReport {
        var report = WeatherSample.report(now: now)
        for index in report.hourly.indices {
            let hour = calendar.dateComponents(
                [.hour],
                from: calendar.startOfDay(for: now),
                to: report.hourly[index].time
            )
            .hour ?? 0
            let wet = (19 ..< 24).contains(hour)
            report.hourly[index].condition = wet ? .rain : hour < 25 ? .overcast : .clear
            report.hourly[index].precipitationChance = wet ? 90 : 10
            report.hourly[index].windKph = 14
            report.hourly[index].gustKph = hour < 22 ? 30 : 16
            report.hourly[index].temperatureC = hour == 27 ? 9 : 13
        }
        return report
    }

    private func live(_ report: WeatherReport?, refused: Bool = false) -> LiveWeather {
        LiveWeather(source: Source(report: report), locate: { _ in
            if refused {
                throw RoughLocation.Refused()
            }
            return CLLocationCoordinate2D(latitude: 10, longitude: 20)
        }, allowed: { true })
    }

    @Test func tonightReadsTheRainTheLowTheClearingAndTheWind() throws {
        let snapshot = try #require(WeatherSnapshot(report: report(), now: now, fahrenheit: true, isSample: false))
        let facts = LookoutRoomContent.Facts(snapshot: snapshot)
        #expect(facts.available == [.hours, .outside, .tonight, .week, .air, .sky])
        let rows = facts.rows(.tonight)
        #expect(rows.map(\.title) == ["Rain", "Low", "Clear", "Wind"])
        #expect(rows.map(\.value) == ["90", "48", "1", "9"])
        #expect(rows.map(\.unit) == ["%", "\u{00B0}", "am", "mph"])
        #expect(rows.map(\.sub) == ["From 7 pm until 12 am", "Around 3 am", "Stars after that", "Gusts ease by 10 pm"])
        #expect(facts.line(.tonight) == "Rain from 7 pm")
    }

    @Test func skyReadsTheSunTheMoonAndTheDaylight() throws {
        let snapshot = try #require(WeatherSnapshot(report: report(), now: now, fahrenheit: true, isSample: false))
        let facts = LookoutRoomContent.Facts(snapshot: snapshot)
        let rows = facts.rows(.sky)
        #expect(rows.map(\.title) == ["Sunset", "Moon", "Sunrise", "Daylight"])
        #expect(rows[0].value == "6:08" && rows[0].unit == "pm" && rows[0].sub == "Behind the clouds")
        #expect(rows[2].value == "7:25" && rows[2].sub == "Tomorrow")
        #expect(rows[3].value == "10:44" && rows[3].sub == "Two minutes less tomorrow")
        #expect(facts.line(.sky) == "Sunset at 6:08")
    }

    @Test func anHourShowsItsChanceOfRain() throws {
        let snapshot = try #require(WeatherSnapshot(report: report(), now: now, fahrenheit: true, isSample: false))
        let facts = LookoutRoomContent.Facts(snapshot: snapshot)
        let index = try #require(snapshot.hours.firstIndex { WeatherWords.isWet($0.kind) })
        #expect(facts.rows(.hours)[index].sub == "Rain, 90%")
        let item = facts.item(door: .hours, rowID: "hours.\(index)")
        #expect(item.facts.map(\.label) == ["Temp", "Rain", "Wind"])
        #expect(item.facts[1].number == "90")
    }

    @Test func afterDarkTheNightRunsToThisMorningsSunrise() throws {
        let late = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 2)))
        let snapshot = try #require(WeatherSnapshot(report: WeatherSample.report(now: late), now: late,
                                                    fahrenheit: false, isSample: false))
        let sky = try #require(snapshot.extras?.sky)
        #expect(sky.sunriseIsToday)
        #expect(WeatherWords.skyLine(sky).hasPrefix("Sunrise at"))
        #expect(try #require(snapshot.extras?.night).lowAt < #require(sky.sunrise))
    }

    @Test func aFetchFillsTheEmptySky() async {
        let weather = live(report())
        #expect(weather.snapshot(now: now).missing == .waiting)
        #expect(weather.mosaic(now: now) == nil, "Home never shows a made-up temperature as his")
        await weather.refresh(mayAsk: true, now: now)
        #expect(weather.state == .live)
        #expect(weather.snapshot(now: now).missing == nil && !weather.snapshot(now: now).isSample)
        #expect(weather.mosaic(now: now)?.isSample == false)
        #expect(weather.snapshot(now: now.addingTimeInterval(LiveWeather.longest + 60)).missing == .forecast,
                "too old to show")
    }

    @Test func theSampleShowsOnlyWhereNothingIsLive() {
        let demo = LiveWeather(source: Source(report: nil), locate: { _ in throw RoughLocation.Refused() },
                               allowed: { false })
        #expect(demo.snapshot(now: now).isSample && demo.snapshot(now: now).missing == nil)
        #expect(demo.mosaic(now: now)?.isSample == true)
    }

    @Test func aSlowForecastSaysSoOnlyAfterAMoment() async throws {
        let gate = AsyncStream<Void>.makeStream()
        let weather = LiveWeather(source: Source(report: report()), locate: { _ in
            for await _ in gate.stream {
                break
            }
            return CLLocationCoordinate2D(latitude: 10, longitude: 20)
        }, allowed: { true })
        let fetch = Task { await weather.refresh(mayAsk: false, now: now) }
        try await Task.sleep(for: .seconds(0.1))
        #expect(weather.snapshot(now: now).missing == .waiting, "nothing flashes")
        for _ in 0 ..< 100 where weather.state != .loading {
            try await Task.sleep(for: .seconds(0.05))
        }
        #expect(weather.snapshot(now: now).missing == .loading)
        gate.continuation.yield()
        await fetch.value
        #expect(weather.snapshot(now: now).missing == nil)
    }

    @Test func theEmptySkySaysWhatItNeeds() async {
        let refused = live(report(), refused: true)
        await refused.refresh(mayAsk: true, now: now)
        #expect(refused.state == .noLocation)
        #expect(refused.snapshot(now: now).missing == .place)
        let offline = live(nil)
        await offline.refresh(mayAsk: true, now: now)
        #expect(offline.state == .failed)
        #expect(offline.snapshot(now: now).missing == .forecast)
    }

    @Test func anOldForecastSaysWhenItIsFrom() async {
        let weather = live(report())
        await weather.refresh(mayAsk: true, now: now)
        let later = weather.snapshot(now: now.addingTimeInterval(2 * 3600))
        #expect(!later.isSample)
        #expect(WeatherWords.brief(later).lead == "Forecast from 5 pm")
        #expect(later.hours.allSatisfy { $0.date > later.now }, "hours gone by are dropped")
        let nextDay = weather.snapshot(now: now.addingTimeInterval(20 * 3600))
        #expect(WeatherWords.brief(nextDay).lead == "Forecast from 5 pm yesterday")
    }

    @Test func theRainNoticeComesHalfAnHourBefore() throws {
        let notice = try #require(RainAlert.notice(for: report(), now: now))
        #expect(notice.title == "Rain expected at 7 pm")
        #expect(notice.body == "Forecast from 5:10 pm", "it comes while the app is closed, so it says how old it is")
        #expect(calendar.dateComponents([.hour, .minute], from: notice.at) == DateComponents(hour: 18, minute: 30))
        var dry = report()
        for index in dry.hourly.indices {
            dry.hourly[index].condition = .clear
        }
        #expect(RainAlert.notice(for: dry, now: now) == nil)
    }

    @Test func anOldForecastPlansNoRainNotice() {
        var late = report()
        for index in late.hourly.indices {
            late.hourly[index].condition = late.hourly[index].time.timeIntervalSince(now) >= 14 * 3600 ? .rain : .clear
        }
        #expect(late.hourly.contains { $0.condition == .rain })
        #expect(RainAlert.notice(for: late, now: now) == nil, "the forecast would be 13 hours old by then")
        // The same rain, seen in a forecast that is new enough when the notice comes.
        late.fetchedAt = now.addingTimeInterval(3 * 3600)
        #expect(RainAlert.notice(for: late, now: late.fetchedAt) != nil)
    }

    @Test func noNewLineEndsInAFullStopOrNamesAPlace() {
        for step in 0 ..< 24 {
            let at = now.addingTimeInterval(Double(step) * 3600)
            let facts = LookoutRoomContent.Facts(snapshot: WeatherSample.make(now: at, fahrenheit: step % 2 == 0))
            for door in facts.available {
                let words = [facts.line(door)] + facts.lines(door) + facts.rows(door).flatMap { [$0.title, $0.sub] }
                #expect(words.allSatisfy { !$0.hasSuffix(".") && !$0.contains(" in the city") })
                #expect(facts.rows(door).allSatisfy { !$0.value.isEmpty })
                #expect(Set(facts.rows(door).map(\.id)).count == facts.rows(door).count)
            }
        }
    }
}
