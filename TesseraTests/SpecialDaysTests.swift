import Foundation
@testable import Tessera
import TesseraCore
import Testing

/// Sheets 433 and 437: the icon on a day that matters, and what hardly ever happens in Home's town.
struct SpecialDaysTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 10, _ minute: Int = 0) -> Date {
        Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func special(_ date: Date, snows: Bool = false) -> DayIcon? {
        DayIcon.special(on: date, snows: snows, calendar: Self.calendar)
    }

    // MARK: The icon

    @Test func onlyADayThatMattersHasItsOwnPicture() {
        #expect(special(at(2026, 12, 31)) == .year && special(at(2027, 1, 1), snows: true) == .year)
        #expect(special(at(2027, 1, 2)) == nil && special(at(2027, 1, 12), snows: true) == .snow)
        #expect(special(at(2026, 12, 21)) == .night && special(at(2027, 3, 20)) == .day)
        #expect(special(at(2027, 6, 21)) == .day && special(at(2027, 9, 22)) == nil)
    }

    /// The published times, in UTC, within half an hour.
    @Test func theSeasonsBeginWithTheSun() throws {
        let utc = ISO8601DateFormatter()
        for (season, year, time) in [(Season.winter, 2026, "2026-12-21T20:50:00Z"),
                                     (.spring, 2027, "2027-03-20T20:25:00Z"),
                                     (.summer, 2027, "2027-06-21T14:11:00Z"),
                                     (.autumn, 2027, "2027-09-23T06:02:00Z")]
        {
            let known = try #require(utc.date(from: time))
            #expect(abs(season.start(year: year).timeIntervalSince(known)) < 1800)
        }
    }

    /// Every day of two years, opened each morning, in the snowiest winter there is.
    @Test(arguments: [0, 1, 2, 3]) func itNeverChangesMoreThanTwiceAWeek(_ pattern: Int) throws {
        var showing = DayIcon.evening, changes: [Date] = [], years = 0
        for day in 0 ..< 730 {
            let now = try #require(Self.calendar.date(byAdding: .day, value: day, to: at(2026, 7, 1)))
            let month = Self.calendar.component(.month, from: now)
            let snows = [false, true, day % 2 == 0, day % 5 < 3][pattern] && (month > 10 || month < 4)
            let special = special(now, snows: snows)
            if let next = DayIcon.next(showing: showing, special: special, changes: changes, now: now,
                                       calendar: Self.calendar)
            {
                #expect(next == .evening || next == special, "never a picture of another day")
                showing = next
                changes.append(now)
            }
            if special == .year, showing == .year {
                years += 1
            }
            let week = changes.count { Self.calendar.dateComponents([.day], from: $0, to: now).day! < 7 }
            #expect(week <= 2)
        }
        #expect(pattern != 0 || years == 4, "both days of both new years")
    }

    @Test func aDayNeverHasTwoChanges() {
        let now = at(2026, 12, 31)
        #expect(DayIcon
            .next(showing: .evening, special: .year, changes: [], now: now, calendar: Self.calendar) == .year)
        #expect(DayIcon.next(showing: .year, special: nil, changes: [now], now: at(2026, 12, 31, 20),
                             calendar: Self.calendar) == nil)
        #expect(DayIcon.next(showing: .year, special: nil, changes: [now], now: at(2027, 1, 2),
                             calendar: Self.calendar) == .evening)
    }

    /// Opening the app only asks; the look at the day comes when Home rests, once a visit.
    @MainActor @Test func theIconWaitsForHomeToRest() {
        let keeper = DayIconKeeper()
        keeper.homeRests()
        #expect(!keeper.isDue)
        keeper.opened()
        #expect(keeper.isDue)
        keeper.homeRests()
        #expect(!keeper.isDue)
    }

    @MainActor @Test func todayStandsInTheHoursLight() {
        let rise = at(2026, 12, 31, 7, 24), set = at(2026, 12, 31, 17)
        func light(_ hour: Int) -> AppID {
            TodayRoomView.light(at: at(2026, 12, 31, hour), sunrise: rise, sunset: set)
        }
        #expect(light(3) == .notes && light(7) == .routines && light(12) == .training)
        #expect(light(16) == .kitchen && light(18) == .notes && light(23) == .notes)
    }

    // MARK: The town

    @Test func theYearTurnsOnce() throws {
        let defaults = try #require(UserDefaults(suiteName: "special-days"))
        defaults.removePersistentDomain(forName: "special-days")
        func turns(_ date: Date) -> Bool {
            LakeDays.isNewYear(date, calendar: Self.calendar, defaults: defaults)
        }
        #expect(!turns(at(2026, 12, 31, 23, 59)) && turns(at(2027, 1, 1, 0, 0)) && !turns(at(2027, 1, 1, 0, 10)))
        LakeDays.celebrated(at(2027, 1, 1, 0, 1), calendar: Self.calendar, defaults: defaults)
        #expect(!turns(at(2027, 1, 1, 0, 2)) && turns(at(2028, 1, 1, 0, 2)))
    }

    @Test func theLargeOneComesOnceADay() throws {
        let defaults = try #require(UserDefaults(suiteName: "special-lake"))
        defaults.removePersistentDomain(forName: "special-lake")
        func large(_ date: Date, _ roll: Double) -> Bool {
            LakeDays.isLarge(date, roll: roll, calendar: Self.calendar, defaults: defaults)
        }
        #expect(!large(at(2027, 1, 5), 0.5) && large(at(2027, 1, 5), 0.1) && !large(at(2027, 1, 5, 20), 0.1))
        #expect(large(at(2027, 1, 6), 0.1))
    }

    @Test func theFireworksEndByThemselves() {
        let life = LakeLife()
        #expect(!life.isMoving && life.tiles().isEmpty)
        life.celebrate(calm: false)
        var seconds = 0.0, most = 0
        while life.isMoving, seconds < 60 {
            life.step(1.0 / 30, calm: false)
            seconds += 1.0 / 30
            most = max(most, life.bursts.count)
        }
        #expect(seconds < 46 && most > 2 && most < 7 && life.tiles().isEmpty)
    }

    @Test func aFishComesAndIsGone() {
        let life = LakeLife()
        for _ in 0 ..< 5 {
            life.splash(at: 40, isLarge: false)
        }
        #expect(life.visits.count == 3)
        life.step(0.4, calm: false)
        #expect(life.tiles().contains { $0.row < EveningArt.horizon }, "over the shore at its highest")
        for _ in 0 ..< 5 {
            life.step(1, calm: false)
        }
        #expect(!life.isMoving && life.tiles().isEmpty)
    }
}
