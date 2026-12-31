import Foundation
@testable import Tessera
import TesseraCore
import Testing

/// What the forecast means for his day, in the Lookout's words: the Outside door, the line under the glass and the two
/// lines beside the switcher.
@MainActor
struct WeatherPlanTests {
    private let calendar = Calendar.current

    /// 10:10 am on a fixed day.
    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 10, minute: 10)) ?? .now
    }

    /// Mild and dry from 9 am, sun that burns from 11 to 2, 21 C.
    private func report(_ change: (inout WeatherReport.Hour, Int) -> Void = { _, _ in }) -> WeatherReport {
        var report = WeatherSample.report(now: now)
        let midnight = calendar.startOfDay(for: now)
        for index in report.hourly.indices {
            let hour = Int(report.hourly[index].time.timeIntervalSince(midnight) / 3600)
            report.hourly[index].condition = .mainlyClear
            report.hourly[index].precipitationChance = 5
            report.hourly[index].precipitationMm = 0
            report.hourly[index].temperatureC = 21
            report.hourly[index].apparentC = 21
            report.hourly[index].windKph = 8
            report.hourly[index].gustKph = 12
            report.hourly[index].uvIndex = (11 ..< 14).contains(hour) ? 5 : 1
            change(&report.hourly[index], hour)
        }
        report.now.condition = .mainlyClear
        report.now.temperatureC = 21
        report.now.apparentC = 21
        report.quarters = []
        report.dayBefore = []
        report.earlier = []
        report.yesterday = nil
        return report
    }

    private func snapshot(_ report: WeatherReport) throws -> WeatherSnapshot {
        try #require(WeatherSnapshot(report: report, now: now, fahrenheit: true, isSample: false))
    }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) ?? now
    }

    @Test func theOutsideDoorSaysWhenAndWhatToTake() throws {
        let facts = try LookoutRoomContent.Facts(snapshot: snapshot(report { hour, at in
            hour.condition = (15 ..< 18).contains(at) ? .rain : .mainlyClear
        }))
        #expect(facts.available.prefix(2) == [.hours, .outside])
        let rows = facts.rows(.outside)
        #expect(rows.map(\.title) == ["Walk", "Run", "Umbrella", "Sunscreen"])
        #expect(rows[0].value == "Now" && rows[0].sub == "Until 11 am, feels 70°")
        #expect(rows[2].value == "3" && rows[2].unit == "pm" && rows[2].sub == "Dry before that")
        #expect(rows[3].value == "11" && rows[3].unit == "am" && rows[3].sub == "Until 2 pm")
        #expect(facts.line(.outside) == "Good now, until 11 am")
        #expect(facts.widget.map(\.id) == ["outside", "tonight", "day"])
        let best = facts.widget[0]
        #expect(best.header == "Best outside now" && best.big == "Until 11 am" && best.middle == "Feels 70°, dry")
        #expect(best.small == "Strong sun after that", "why it ends then")
        #expect(facts.door(forItem: "outside") == .outside)
    }

    @Test func aDayTooWetSendsHimToTomorrowOrSaysStayIn() throws {
        let tomorrow = try snapshot(report { hour, at in hour.condition = at < 24 ? .rain : .mainlyClear })
        #expect(LookoutRoomContent.Facts(snapshot: tomorrow).line(.outside).hasPrefix("Best tomorrow, "))
        #expect(LookoutRoomContent.Facts(snapshot: tomorrow).rows(.outside)[0].sub.hasPrefix("Tomorrow, until "))
        let never = try snapshot(report { hour, _ in hour.condition = .rain })
        let facts = LookoutRoomContent.Facts(snapshot: never)
        #expect(facts.rows(.outside)[0].value == "Stay in" && facts.line(.outside) == "Wet until evening")
        #expect(!facts.widget.contains { $0.id == "outside" })
        #expect(LookoutRoomContent.Facts(snapshot: tomorrow).doors.first { $0.id == "outside" }?.label == "Tomorrow")
    }

    @Test func aSnowyDaysChanceIsNotCalledRain() throws {
        var report = report()
        report.daily[1].condition = .snow
        report.daily[1].precipitationChance = 80
        let row = try LookoutRoomContent.Facts(snapshot: snapshot(report)).rows(.week)[0]
        #expect(row.sub.hasPrefix("Snow, 80%, low "))
    }

    @Test func theLineUnderTheGlassPutsWarningsThenRainThenYesterdayFirst() throws {
        var report = report()
        #expect(try WeatherWords.brief(snapshot(report)).lead == "Steady", "nothing to compare with")
        var was = report.hourly[0]
        was.time = at(10).addingTimeInterval(-86400)
        was.apparentC = 15
        report.earlier = [was]
        report.yesterday = report.daily.first.map { day in
            var day = day
            day.date = calendar.date(byAdding: .day, value: -1, to: day.date) ?? day.date
            return day
        }
        #expect(try WeatherWords.brief(snapshot(report)).lead == "11° warmer than this time yesterday")
        report.quarters = [0, 0, 0, 0.5, 0.5].enumerated().map {
            .init(start: at(10, 0).addingTimeInterval(Double($0) * 900), mm: $1)
        }
        #expect(try WeatherWords.brief(snapshot(report)).lead == "Rain starts in 35 min")
        report.alerts = [OfficialAlert(id: "a", name: "Wind advisory", severity: .moderate, starts: nil, ends: at(18))]
        #expect(try WeatherWords.brief(snapshot(report)).lead == "Wind advisory until 6 pm")
        report.alerts = [OfficialAlert(id: "a", name: "Wind advisory", severity: .moderate, starts: nil, ends: at(9))]
        #expect(try WeatherWords.brief(snapshot(report)).lead == "Rain starts in 35 min", "it is over")
    }

    @Test func everyLineAgreesWhenTheRainStarts() throws {
        // By the hour it rains from 1 pm; by the quarter hour, from 12:30.
        var report = report { hour, at in hour.condition = at >= 13 ? .rain : .clear }
        report.quarters = (0 ..< 13).map {
            .init(start: at(10).addingTimeInterval(Double($0) * 900), mm: $0 >= 10 ? 1 : 0)
        }
        let facts = try LookoutRoomContent.Facts(snapshot: snapshot(report))
        #expect(facts.caption.first == "Rain starts in 2 hr 20 min")
        #expect(facts.needs(0)[0] == "Umbrella by 12:30 pm")
        #expect(
            facts.widget[0].header.hasPrefix("Best outside") && facts.widget
                .allSatisfy { !$0.middle.contains("12:30") },
            "the rain is said once, under the title"
        )
        let rows = facts.rows(.outside)
        #expect(rows[2].value == "12:30" && rows[2].unit == "pm")
        #expect(try #require(facts.snapshot.plan?.walk).end <= at(12, 30))
    }

    @Test func aSevereWarningKeepsHimInAndAMilderOneIsNamed() throws {
        var report = report()
        report.alerts = [OfficialAlert(id: "a", name: "Tornado warning", severity: .extreme, starts: nil, ends: at(15))]
        #expect(try #require(snapshot(report).plan?.walk).start >= at(15))
        report.alerts = [OfficialAlert(id: "a", name: "Blizzard warning", severity: .severe, starts: nil,
                                       ends: at(23).addingTimeInterval(86400))]
        #expect(try snapshot(report).plan?.walk?.isToday != true)
        report.alerts = [OfficialAlert(id: "a", name: "Wind advisory", severity: .moderate, starts: nil, ends: at(18))]
        #expect(try LookoutRoomContent.Facts(snapshot: snapshot(report)).rows(.outside)[0].sub.hasSuffix("warning out"))
    }

    @Test func badAirIsSaidAndNeverCalledGoodForAWalk() throws {
        var report = report { hour, _ in hour.uvIndex = 1 }
        report.air?.usAQI = 165
        #expect(try WeatherWords.careNudges(snapshot(report))[1] == "Bad air, stay in")
        #expect(try WeatherWords.brief(snapshot(report)).lead == "Bad air for the rest of today")
    }

    @Test func whatToTakeFollowsTheDay() throws {
        func take(_ report: WeatherReport) throws -> [String] {
            try WeatherWords.careNudges(snapshot(report))
        }
        #expect(try take(report()) == ["No umbrella today", "Sunscreen by 11 am"])
        #expect(try take(report { hour, at in hour.condition = at == 16 ? .rain : .clear })[0] == "Umbrella by 4 pm")
        #expect(try take(report { hour, at in hour.condition = at == 27 ? .rain : .clear })[0] == "No umbrella today",
                "rain at 3 am is tomorrow's")
        #expect(try take(report { hour, _ in hour.uvIndex = 1 })[1] == "Good for a walk")
        #expect(try take(report { hour, at in
            hour.uvIndex = 1
            hour.apparentC = at == 20 ? 9 : 21
        })[1] == "Bring a layer")
        var snowing = report()
        snowing.now.condition = .snow
        #expect(try take(snowing)[0] == "Wear boots", "it said no umbrella needed in snow")
    }

    @Test func rainThatMovedSinceYesterdaysForecastIsSaid() throws {
        var report = report { hour, at in hour.precipitationMm = at >= 15 && at < 18 ? 2 : 0 }
        report.dayBefore = report.hourly.prefix(24).map {
            .init(time: $0.time, temperatureC: 21, precipitationMm: $0.time >= at(18) ? 1 : 0)
        }
        let facts = try LookoutRoomContent.Facts(snapshot: snapshot(report))
        #expect(facts.rows(.outside).last?.sub == "Rain 3 hours sooner than forecast yesterday")
    }

    @Test func theRainNoticeUsesTheQuarterHour() throws {
        var report = report()
        report.quarters = (0 ..< 12).map {
            .init(start: at(10).addingTimeInterval(Double($0) * 900), mm: $0 >= 7 ? 1 : 0)
        }
        let notice = try #require(RainAlert.notice(for: report, now: now))
        #expect(notice.title == "Rain expected around 11:45 am" && notice.at == at(11, 15))
    }

    @Test func aWarningAndRainNeverWaitBehindTheHint() throws {
        var report = report { hour, _ in hour.condition = .clear }
        #expect(try !WeatherWords.captionIsUrgent(snapshot(report)))
        #expect(WeatherWords.captionIsUrgent(WeatherSample.make(now: now, fahrenheit: true)), "a sample says it is one")
        report.alerts = [OfficialAlert(id: "a", name: "Wind advisory", severity: .moderate, starts: nil, ends: at(18))]
        #expect(try WeatherWords.captionIsUrgent(snapshot(report)))
        report.alerts = nil
        report.quarters = [0, 0, 0, 0.5, 0.5].enumerated().map {
            .init(start: at(10, 0).addingTimeInterval(Double($0) * 900), mm: $1)
        }
        #expect(try WeatherWords.captionIsUrgent(snapshot(report)))
    }

    @Test func theNextRainIsOneWordAndOneTime() throws {
        var report = report { hour, at in hour.condition = at >= 13 ? .rain : .clear }
        #expect(try #require(snapshot(report).nextFall).from == at(13))
        report.quarters = (0 ..< 13).map {
            .init(start: at(10).addingTimeInterval(Double($0) * 900), mm: $0 >= 10 ? 1 : 0)
        }
        let next = try #require(snapshot(report).nextFall)
        #expect(next.word == "Rain" && next.from == at(12, 30), "the quarter hours know better")
        #expect(try snapshot(self.report { hour, _ in hour.condition = .clear }).nextFall == nil)
        #expect(try #require(snapshot(self.report { hour, at in hour.condition = at >= 14 ? .snow : .clear }).nextFall)
            .word == "Snow")
    }

    @Test func withoutAForecastNothingIsSaid() {
        for missing in [WeatherSnapshot.Missing.place, .forecast, .waiting, .loading] {
            let facts = LookoutRoomContent.Facts(snapshot: .empty(missing, now: now, fahrenheit: true))
            #expect(facts.isEmpty && facts.night.points.isEmpty)
            #expect(facts.widget.isEmpty && facts.doors.isEmpty && facts.caption.isEmpty && facts.needs(0).isEmpty)
            #expect(facts.snapshot.nextFall == nil)
            #expect(LookoutNight(facts.snapshot) == LookoutNight())
        }
        let place = LookoutRoomContent.Facts(snapshot: .empty(.place, now: now, fahrenheit: true))
        #expect(place.steps.map(\.verb) == ["Allow"] && place.steps[0].object == "location")
        let none = LookoutRoomContent.Facts(snapshot: .empty(.forecast, now: now, fahrenheit: true))
        #expect(none.steps.map(\.verb) == ["Try again"])
        #expect(WeatherWords.missingLine(.place) == "Your sky needs a place")
        #expect(WeatherWords.missingLine(.forecast) == "No forecast yet")
        #expect(WeatherWords.missingLine(.waiting) == nil)
    }

    @Test func everyHourOfTheSampleReadsWhole() {
        for step in 0 ..< 72 {
            let at = now.addingTimeInterval(Double(step) * 3600)
            let facts = LookoutRoomContent.Facts(snapshot: WeatherSample.make(now: at, fahrenheit: step % 2 == 0))
            let rows = facts.rows(.outside)
            #expect((4 ... RankedLayout.maxRows).contains(rows.count))
            #expect(rows.allSatisfy { !$0.value.isEmpty && !$0.sub.isEmpty && !$0.sub.hasSuffix(".") })
            #expect(facts.snapshot.plan.flatMap { WeatherWords.outsideLine(facts.snapshot, $0) }?.isEmpty == false)
        }
    }
}
