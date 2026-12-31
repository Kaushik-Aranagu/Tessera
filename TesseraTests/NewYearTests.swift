import Foundation
@testable import Tessera
import Testing

/// Sheet 437: the fireworks over Home's town, at the turn of the year and at no other time.
struct NewYearTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func fresh() throws -> UserDefaults {
        let name = "new-year-\(UUID().uuidString)"
        return try #require(UserDefaults(suiteName: name))
    }

    @Test func onlyTheFirstTenMinutesOfTheYear() throws {
        let defaults = try fresh()
        let start = at(2026, 12, 31, 12)
        let minutes = (0 ..< 48 * 60).filter { minute in
            LakeDays.isNewYear(start.addingTimeInterval(Double(minute) * 60), calendar: Self.calendar,
                               defaults: defaults)
        }
        #expect(minutes == Array(720 ..< 730), "midnight to 12:10, and nothing on either side")
        #expect((1 ... 364).allSatisfy { day in
            !LakeDays.isNewYear(at(2027, 1, 1 + day, 0, 5), calendar: Self.calendar, defaults: defaults)
        })
    }

    @Test func onceAYear() throws {
        let defaults = try fresh()
        LakeDays.celebrated(at(2027, 1, 1, 0, 1), calendar: Self.calendar, defaults: defaults)
        #expect(!LakeDays.isNewYear(at(2027, 1, 1, 0, 2), calendar: Self.calendar, defaults: defaults))
        #expect(LakeDays.isNewYear(at(2028, 1, 1, 0, 2), calendar: Self.calendar, defaults: defaults))
    }

    @Test func theyEndByThemselves() {
        let life = LakeLife()
        life.step(1, calm: false)
        #expect(!life.isMoving && life.version == 0 && life.tiles().isEmpty)
        life.celebrate(calm: false)
        var seconds = 0.0, most = 0
        while life.isMoving, seconds < 60 {
            life.step(1.0 / 30, calm: false)
            seconds += 1.0 / 30
            most = max(most, life.bursts.count)
        }
        #expect(seconds < 46 && most > 2 && most < 7 && life.tiles().isEmpty)
    }

    @Test func withReduceMotionTheyStandStill() {
        let life = LakeLife()
        life.celebrate(calm: true)
        let first = life.tiles()
        life.step(1, calm: true)
        #expect(!first.isEmpty && life.tiles() == first)
        life.step(60, calm: true)
        #expect(!life.isMoving && life.tiles().isEmpty)
    }

    /// Every tile of the town is the same with and without them, before they start and after they end.
    @Test func theTownIsUntouchedOtherwise() {
        let facts = EveningFacts(now: at(2027, 1, 1), sunrise: at(2027, 1, 1, 7, 24), sunset: at(2027, 1, 1, 17),
                                 calendar: Self.calendar)
        let plain = EveningArt(facts: facts), art = EveningArt(facts: facts), life = LakeLife()
        art.life = life
        func isSame() -> Bool {
            EveningArt.rows.allSatisfy { row in
                EveningArt.columns.allSatisfy { column in
                    plain.colour(column: column, row: row, time: 5) == art.colour(column: column, row: row, time: 5)
                }
            }
        }
        #expect(isSame())
        life.celebrate(calm: true)
        #expect(!isSame())
        life.step(60, calm: true)
        #expect(isSame())
    }
}
