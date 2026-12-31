import Foundation
@testable import TesseraCore
import Testing

/// Sheet 416: far away it is a clock, close by it is how long.
struct NearTimeTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    /// Wednesday, December 30, 2026, 6:30 pm.
    var date: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 18, minute: 30))!
    }

    func near(_ minutes: Double) -> NearTime {
        HouseTime.near(date, now: date.addingTimeInterval(-minutes * 60), calendar: calendar)
    }

    @Test(arguments: [(400.0, "at 6:30 pm"), (181, "at 6:30 pm"), (180, "in 3 hr"), (78, "in 1 hr 20 min"),
                      (62, "in 1 hr"), (17, "in 15 min"), (9, "in 9 min"), (1, "in 1 min"), (0.5, "now"), (0, "now"),
                      (-9, "now"), (-10, "when you are ready"), (-500, "when you are ready")])
    func theWords(_ minutes: Double, _ words: String) {
        #expect(near(minutes).words == words)
    }

    @Test func anotherDayIsNamedAndTheWeekAfterIsADate() {
        #expect(near(24 * 60).words == "on Wednesday" && near(24 * 60).spoken == "on Wednesday, 6:30 pm")
        #expect(near(8 * 24 * 60).words == "on December 30")
        // 1 am tonight still belongs to today, which ends at 4.
        let one = date.addingTimeInterval(6.5 * 3600)
        #expect(HouseTime.near(one, now: date, calendar: calendar).words == "at 1 am")
    }

    @Test func voiceOverHearsBothForms() {
        #expect(near(80).spoken == "in 1 hour 20 minutes, 6:30 pm" && near(1).spoken == "in 1 minute, 6:30 pm")
        #expect(near(400).spoken == "at 6:30 pm" && near(0).spoken == "now, 6:30 pm" && near(25).opening == "In 25 min")
    }

    @Test func closenessOnlyGrowsUntilTheMoment() {
        let all = stride(from: 200.0, through: 0, by: -1).map { near($0).closeness }
        #expect(zip(all, all.dropFirst()).allSatisfy { $0 <= $1 } && all.first == 0 && all.last == 1)
        #expect(abs(near(15).closeness - 0.55) < 0.001 && near(-30).closeness == 0.18)
    }
}
