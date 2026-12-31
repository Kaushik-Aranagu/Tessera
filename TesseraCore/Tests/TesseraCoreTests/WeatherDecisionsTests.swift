import Foundation
@testable import TesseraCore
import Testing

/// What a forecast means for his day: rain by the quarter hour, yesterday, the sun, when to be outside, what moved,
/// and the official warnings.
struct WeatherDecisionsTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// 9 am, Oct 24 2026 UTC.
    private let nine = Date(timeIntervalSince1970: 1_792_832_400)

    /// A mild, dry day by the hour from 9 am.
    private func report(_ change: (inout WeatherReport.Hour, Int) -> Void = { _, _ in }) -> WeatherReport {
        var report = SampleWeather.forecast(now: nine, calendar: calendar)
        for index in report.hourly.indices {
            report.hourly[index].time = nine.addingTimeInterval(Double(index) * 3600)
            let hour = calendar.component(.hour, from: report.hourly[index].time)
            report.hourly[index].condition = .mainlyClear
            report.hourly[index].isDay = (7 ..< 18).contains(hour)
            report.hourly[index].precipitationChance = 0
            report.hourly[index].precipitationMm = 0
            report.hourly[index].temperatureC = 18
            report.hourly[index].apparentC = 18
            report.hourly[index].windKph = 8
            report.hourly[index].gustKph = 12
            report.hourly[index].uvIndex = 0
            change(&report.hourly[index], hour + (index > 14 ? 24 : 0))
        }
        report.now.condition = .mainlyClear
        report.air = nil
        return report
    }

    private func quarters(_ mm: [Double]) -> [WeatherReport.Quarter] {
        mm.enumerated().map { .init(start: nine.addingTimeInterval(Double($0) * 900), mm: $1) }
    }

    @Test func theFixedDayIsNineInTheMorning() {
        #expect(calendar.component(.hour, from: nine) == 9 && calendar.component(.minute, from: nine) == 0)
    }

    // MARK: Rain

    @Test func rainIsReadByTheQuarterHour() {
        var report = report()
        #expect(report.rainSoon(at: nine) == nil, "no quarter hours, no claim")
        report.quarters = quarters([0, 0, 0.4, 0.6, 0, 0, 0, 0])
        #expect(report.rainSoon(at: nine) == .starts(nine.addingTimeInterval(1800)))
        #expect(report.rainSoon(at: nine.addingTimeInterval(2000)) == .stops(nine.addingTimeInterval(3600)))
        report.quarters = quarters([0, 0.05, 0, 0])
        #expect(report.rainSoon(at: nine) == .dry(until: nine.addingTimeInterval(3600)), "a trace isn't rain")
        report.quarters = quarters([1, 1, 1, 1])
        #expect(report.rainSoon(at: nine) == .stays(until: nine.addingTimeInterval(3600)))
    }

    @Test func aDryQuarterInsideAShowerIsNotItsEnd() {
        var report = report()
        report.quarters = quarters([1, 0, 1, 1, 0, 0, 0])
        #expect(report.rainSoon(at: nine) == .stops(nine.addingTimeInterval(3600)))
    }

    @Test func quartersFromAnOldForecastSayNothing() {
        var report = report()
        report.quarters = quarters([0, 0, 1])
        #expect(report.rainSoon(at: nine.addingTimeInterval(4 * 3600)) == nil)
    }

    // MARK: Yesterday

    @Test func todayIsComparedWithTheSameHourYesterday() throws {
        var report = report()
        #expect(report.againstYesterday(at: nine, calendar: calendar) == nil)
        var hour = report.hourly[0]
        hour.time = nine.addingTimeInterval(-86400)
        hour.apparentC = 10
        report.earlier = [hour]
        report.now.apparentC = 16
        var day = report.daily[0]
        day.date = day.date.addingTimeInterval(-86400)
        day.apparentHighC = 14
        report.yesterday = day
        let change = try #require(report.againstYesterday(at: nine, calendar: calendar))
        #expect(change.nowC == 6 && change.highC == 5)
        // After midnight an old report's "yesterday" is two days back.
        #expect(report.againstYesterday(at: nine.addingTimeInterval(86400), calendar: calendar) == nil)
    }

    // MARK: Moisture and sun

    @Test func theAirIsStickyByItsDewPointAndOnlyWhenWarm() {
        #expect(Mugginess(dewPointC: 12) == .dry && Mugginess(dewPointC: 15) == .sticky)
        #expect(Mugginess(dewPointC: 18.4) == .muggy)
        let warm = report { hour, _ in
            hour.temperatureC = 26
            hour.dewPointC = 19
        }
        #expect(warm.mugginess(at: nine) == .muggy)
        #expect(report { hour, _ in hour.dewPointC = 19 }.mugginess(at: nine) == nil, "too cool to feel it")
    }

    @Test func theSunBurnsFromUVThree() {
        let sunny = report { hour, at in hour.uvIndex = (11 ..< 15).contains(at) ? 5 : 1 }
        let burning = sunny.burningSun(on: nine, calendar: calendar)
        #expect(burning?.start == nine.addingTimeInterval(2 * 3600))
        #expect(burning?.end == nine.addingTimeInterval(6 * 3600))
        #expect(sunny.burningSun(on: nine.addingTimeInterval(7 * 3600), calendar: calendar) == nil, "it is over")
        #expect(report().burningSun(on: nine, calendar: calendar) == nil)
    }

    // MARK: Outside

    @Test func aRunGoesToTheCoolHoursAndAWalkToTheMildOnes() throws {
        // 12 C in the morning, climbing to 30 C at 3 pm, back to 15 C by 8 pm.
        let day = report { hour, at in
            hour.apparentC = at <= 15 ? 12 + Double(at - 9) * 3 : 30 - Double(at - 15) * 3
        }
        let run = try #require(day.outside(.run, from: nine, calendar: calendar))
        #expect(calendar.component(.hour, from: run.start) == 9 && run.flaws.isEmpty)
        let walk = try #require(day.outside(.walk, from: nine, calendar: calendar))
        #expect((14 ... 24).contains(walk.feelsC) && walk.flaws.isEmpty)
        #expect(walk.end.timeIntervalSince(walk.start) <= 3 * 3600)
    }

    @Test func rainHeatStormWindAndSmokeKeepHimInAndSayWhy() {
        let wet = report { hour, _ in hour.condition = .rain }
        #expect(wet.outside(.walk, from: nine, calendar: calendar) == nil)
        #expect(wet.whyInside(from: nine, calendar: calendar) == .rain)
        #expect(report { hour, _ in hour.apparentC = 38 }.whyInside(from: nine, calendar: calendar) == .hot)
        #expect(report { hour, _ in hour.gustKph = 80 }.whyInside(from: nine, calendar: calendar) == .wind)
        var smoky = report()
        smoky.air = .init(usAQI: 180)
        #expect(smoky.whyInside(from: nine, calendar: calendar) == .air)
        #expect(report().whyInside(from: nine, calendar: calendar) == nil)
        // The air clears in the afternoon.
        smoky.air?.hours = (0 ..< 12).map { .init(time: nine.addingTimeInterval(Double($0) * 3600),
                                                  usAQI: $0 < 5 ? 180 : 40) }
        let walk = smoky.outside(.walk, from: nine, calendar: calendar)
        #expect(walk?.start == nine.addingTimeInterval(5 * 3600))
    }

    @Test func aWindowNeverRunsIntoTheRain() throws {
        let day = report { hour, at in hour.condition = (11 ..< 19).contains(at) ? .rain : .clear }
        let walk = try #require(day.outside(.walk, from: nine, calendar: calendar))
        #expect(walk.end <= nine.addingTimeInterval(2 * 3600) && walk.start == nine)
    }

    @Test func lateAtNightThereIsNoWindowLeftToday() {
        let late = nine.addingTimeInterval(13 * 3600)
        #expect(report().outside(.walk, from: late, calendar: calendar) == nil)
        #expect(report().whyInside(from: late, calendar: calendar) == nil, "nothing is wrong, the day is over")
    }

    // MARK: What moved

    private func before(_ mm: (Int) -> Double, degrees: Double = 18) -> [WeatherReport.HourBefore] {
        (0 ..< 24).map { .init(time: nine.addingTimeInterval(Double($0) * 3600), temperatureC: degrees,
                               precipitationMm: mm($0)) }
    }

    @Test func rainThatMovedAppearedOrLeftIsSaid() {
        var report = report { hour, at in hour.precipitationMm = (15 ..< 18).contains(at) ? 1 : 0 }
        let three = nine.addingTimeInterval(6 * 3600)
        #expect(report.change(at: nine) == nil, "no older forecast")
        report.dayBefore = before { $0 >= 9 ? 1 : 0 }
        #expect(report.change(at: nine) == .rainMoved(to: three, hoursSooner: 3))
        report.dayBefore = before { $0 >= 7 ? 1 : 0 }
        #expect(report.change(at: nine) == nil, "an hour either way is no news")
        report.dayBefore = before { _ in 0 }
        #expect(report.change(at: nine) == .rainAdded(three))
        var dry = self.report()
        dry.dayBefore = before { $0 == 5 ? 2 : 0 }
        #expect(dry.change(at: nine) == .rainGone)
        dry.dayBefore = before({ _ in 0 }, degrees: 24)
        #expect(dry.change(at: nine) == .temperature(byC: -6))
        // It already rains: when it was meant to start is behind him.
        report.now.condition = .rain
        #expect(report.change(at: nine) == nil)
    }

    // MARK: The live answers

    static let fullJSON = """
    {"utc_offset_seconds":19800,
     "current":{"time":"2026-10-24T01:30","temperature_2m":14.2,"apparent_temperature":13.0,"weather_code":3,"is_day":0,
                "wind_speed_10m":10.0,"wind_gusts_10m":20.0},
     "minutely_15":{"time":["2026-10-24T01:30","2026-10-24T01:45","2026-10-24T02:00"],"precipitation":[0.0,0.0,0.5]},
     "hourly":{"time":["2026-10-23T01:00","2026-10-24T00:00","2026-10-24T01:00","2026-10-24T02:00"],
               "temperature_2m":[9.0,14.2,14.0,13.8],"apparent_temperature":[8.0,13.0,12.5,12.0],
               "precipitation_probability":[0,0,10,60],"weather_code":[0,3,3,61],"is_day":[0,0,0,0],
               "wind_speed_10m":[1,1,1,1],"wind_gusts_10m":[2,2,2,2],"uv_index":[0,0,0,0],
               "dew_point_2m":[1.0,2.0,3.0,4.0],"precipitation":[0,0,0,0.7]},
     "daily":{"time":["2026-10-23","2026-10-24"],"weather_code":[0,61],"temperature_2m_max":[12.0,20.5],
              "temperature_2m_min":[5.0,10.0],"apparent_temperature_max":[11.0,19.0],
              "precipitation_probability_max":[0,60],"wind_gusts_10m_max":[4,4],"uv_index_max":[3,3],
              "sunrise":["2026-10-23T07:12","2026-10-24T07:13"],"sunset":["2026-10-23T18:10","2026-10-24T18:09"],
              "precipitation_sum":[0.0,3.2]}}
    """

    @Test func yesterdayIsKeptApartFromTheHoursAhead() throws {
        // Half an hour off UTC, where an hour cut from the epoch would be wrong.
        let report = try OpenMeteoSource.parse(forecast: Data(Self.fullJSON.utf8), fetchedAt: nine)
        #expect(report.hourly.map(\.temperatureC) == [14.0, 13.8], "the first hour is the one he is in")
        #expect(report.earlier.map(\.temperatureC) == [9.0, 14.2])
        #expect(report.daily.count == 1 && report.daily[0].precipitationMm == 3.2)
        #expect(report.yesterday?.highC == 12)
        #expect(report.hourly[1].dewPointC == 4 && report.hourly[1].precipitationMm == 0.7)
        #expect(report.quarters.count == 3 && report.quarters[2].mm == 0.5)
        // Fell before 2:00, so it starts at 1:45.
        let atHalf = report.quarters[0].end
        #expect(report.rainSoon(at: atHalf) == .starts(atHalf.addingTimeInterval(900)))
    }

    static let alertsJSON = """
    {"features":[
      {"properties":{"id":"a","event":"Winter Weather Advisory","status":"Actual","messageType":"Update",
       "severity":"Moderate","onset":"2026-10-24T09:00:00-08:00","ends":null,"expires":"2026-10-24T18:00:00-08:00",
       "areaDesc":"Somewhere County","headline":"by NWS Somewhere"}},
      {"properties":{"id":"b","event":"Tornado Warning","status":"Actual","severity":"Extreme",
       "ends":"2026-10-24T10:30:00-08:00"}},
      {"properties":{"id":"c","event":"Tornado Warning","status":"Actual","severity":"Extreme"}},
      {"properties":{"id":"d","event":"Flood Watch","status":"Test","severity":"Severe"}}]}
    """

    @Test func officialWarningsComeWorstFirstAndNameNoPlace() throws {
        let alerts = try #require(NationalWeather.parse(Data(Self.alertsJSON.utf8)))
        #expect(alerts.map(\.name) == ["Tornado warning", "Winter weather advisory"])
        #expect(alerts[1].ends == Date(timeIntervalSince1970: 1_792_893_600))
        #expect(alerts[1].holds(at: nine) && !alerts[1].holds(at: nine.addingTimeInterval(2 * 86400)))
        #expect(!String(describing: alerts).contains("Somewhere"))
        #expect(NationalWeather.parse(Data("{}".utf8)) == nil)
    }

    @Test func aSlowOrBrokenExtraNeverHoldsTheForecastUp() async throws {
        let source = OpenMeteoSource(extraSeconds: 0.2) { url in
            switch url.host {
            case "api.open-meteo.com": return Data(Self.fullJSON.utf8)
            case "previous-runs-api.open-meteo.com":
                try await Task.sleep(for: .seconds(1200))
                return Data()
            case "api.weather.gov": throw WeatherError("not in the US")
            default: return Data(WeatherTests.airJSON.utf8)
            }
        }
        let clock = ContinuousClock()
        let started = clock.now
        let report = try await source.forecast(latitude: 1, longitude: 1, now: nine)
        // Well under the 20 min the slow one takes, with room for a busy Mac: among 3,000 tests this once took 22 s.
        #expect(clock.now - started < .seconds(600))
        #expect(report.air?.usAQI == 57 && report.dayBefore.isEmpty && report.alerts == nil)
    }
}
