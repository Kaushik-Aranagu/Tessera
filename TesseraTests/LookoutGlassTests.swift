import CoreGraphics
import Foundation
@testable import Tessera
import Testing

/// The Lookout's centerpiece (sheet 407): the night on the glass, the finger that pulls through it, the way back to
/// now, and the rain's beads.
@MainActor
struct LookoutGlassTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    /// 5:10 pm, cooling from 54 to 44, rain from 8 pm to midnight.
    static func snapshot(hour: Int = 17, wet: Range<Int> = 3 ..< 7, count: Int = 19,
                         kind: WeatherKind = .rain) -> WeatherSnapshot
    {
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: hour)) ?? .distantPast
        let now = start.addingTimeInterval(600)
        let ahead = (1 ... count).map { step in
            let date = start.addingTimeInterval(Double(step) * 3600)
            let isWet = wet.contains(step)
            return WeatherHour(date: date, temperature: max(54 - step, 44), kind: isWet ? kind : .overcast,
                               isNight: WeatherKind.isNight(at: date, calendar: calendar), rainChance: isWet ? 90 : 10)
        }
        return WeatherSnapshot(now: now, temperature: 54, feelsLike: 52, high: 58, low: 44, fahrenheit: true,
                               kind: .partlyCloudy, hours: Array(ahead.prefix(12)), week: [], air: "good", uvIndex: 0,
                               wind: 6, isSample: true, fetchedAt: now, isDay: true, ahead: ahead)
    }

    static func night(_ snapshot: WeatherSnapshot = snapshot()) -> LookoutNight {
        LookoutNight(snapshot, calendar: calendar)
    }

    static func glass(_ night: LookoutNight = night()) -> LookoutGlass {
        let glass = LookoutGlass(calendar: calendar)
        glass.show(night, focus: nil)
        glass.arrive()
        run(glass)
        return glass
    }

    @discardableResult
    static func run(_ glass: LookoutGlass, seconds: Double = 6) -> KeystoneMotion {
        var motion = KeystoneMotion.still
        for _ in 0 ..< Int(seconds * 60) {
            motion = glass.step(1.0 / 60, calm: false)
            if motion == .still {
                break
            }
        }
        return motion
    }

    // MARK: The night

    @Test func itRunsFromNowToNineInTheMorning() throws {
        let night = Self.night()
        #expect(night.points.first?.offset == 0)
        let last = try #require(night.points.last)
        #expect(Self.calendar.component(.hour, from: last.date) == 9)
        #expect(night.points.count == 17)
        // A morning that is nearly here is not a night: the glass runs on through the day, never past its longest.
        let early = Self.night(Self.snapshot(hour: 7, wet: 0 ..< 0))
        #expect(early.span <= LookoutNight.longest && early.span > 16)
        // Before dawn there is still enough of the night.
        #expect(Self.night(Self.snapshot(hour: 2, wet: 0 ..< 0)).span > 5)
    }

    @Test func itReadsSmoothlyBetweenTheHours() {
        let night = Self.night()
        for (place, point) in night.points.enumerated() {
            #expect(abs(night.temperature(at: point.offset) - Double(point.temperature)) < 0.01)
            #expect(night.nearest(to: point.offset) == place)
        }
        #expect(night.temperature(at: -4) == 54)
        #expect(night.temperature(at: 400) == 44)
        #expect(night.rain(at: 0) == 0)
        #expect(night.rain(at: night.points[4].offset) == 1)
    }

    @Test func snowHangsButNeverBeads() {
        let night = Self.night(Self.snapshot(kind: .snow))
        #expect(night.rain(at: night.points[4].offset) == 0)
        #expect(night.fall(at: night.points[4].offset) > 0.9)
        #expect(night.outlook(4, calendar: Self.calendar) == "Snow until about midnight")
    }

    @Test func theLineSaysWhatTheHourMeans() {
        let night = Self.night()
        #expect(night.outlook(0, calendar: Self.calendar) == nil)
        #expect(night.outlook(1, calendar: Self.calendar) == "Dry until about 8 pm")
        #expect(night.outlook(4, calendar: Self.calendar) == "Umbrella weather until about midnight")
        #expect(night.outlook(8, calendar: Self.calendar) == "Dry until 9 am at least")
        #expect(night.when(0, calendar: Self.calendar) == "now")
        #expect(night.when(3, calendar: Self.calendar) == "8 pm")
        #expect(night.when(7, calendar: Self.calendar) == "tomorrow, midnight")
        #expect(night.marks(calendar: Self.calendar).map(\.word) == ["6 pm", "midnight", "6 am"])
        for index in night.points.indices {
            #expect(night.outlook(index, calendar: Self.calendar)?.hasSuffix(".") != true)
        }
    }

    @Test func noForecastDrawsNothingAndTakesTouches() {
        let glass = Self.glass(LookoutNight())
        glass.down(CGPoint(x: 40, y: 90))
        glass.move(CGPoint(x: 240, y: 90), at: 0)
        glass.up(tapped: false)
        glass.turn(by: 1)
        #expect(glass.index == 0 && glass.line == nil)
        #expect(Self.run(glass) == .still)
    }

    // MARK: The finger

    @Test func pullingAcrossGoesThroughTheHours() {
        let glass = Self.glass()
        let ticks = glass.cue.count
        glass.down(CGPoint(x: 40, y: 90))
        for x in stride(from: 40.0, through: 140, by: 4) {
            glass.move(CGPoint(x: x, y: 90), at: 0)
            _ = glass.step(1.0 / 60, calm: false)
        }
        // 100 points are five hours: 10 pm, in the rain.
        #expect(glass.index == 5)
        #expect(glass.cue.count - ticks == 5)
        #expect(glass.line == "Umbrella weather until about midnight")
        glass.up(tapped: false)
        Self.run(glass)
        #expect(glass.hour.value == glass.night.points[5].offset)
        #expect(glass.sky.amount == 0 && glass.sky.under == 5)
        glass.goBack()
        Self.run(glass)
        #expect(glass.index == 0 && glass.hour.value == 0 && glass.line == nil)
    }

    @Test func itNeverLeavesTheNight() {
        let glass = Self.glass()
        glass.down(CGPoint(x: 10, y: 90))
        glass.move(CGPoint(x: 9000, y: 90), at: 0)
        #expect(glass.index == glass.night.points.count - 1)
        glass.move(CGPoint(x: -9000, y: 90), at: 0)
        #expect(glass.index == 0)
    }

    @Test func aTapOpensTheHoursAndStaysAtNow() {
        let glass = Self.glass()
        var opened = 0
        glass.open = { opened += 1 }
        glass.down(CGPoint(x: 200, y: 90))
        glass.move(CGPoint(x: 203, y: 90), at: 0)
        glass.up(tapped: true)
        #expect(opened == 1 && glass.index == 0)
    }

    @Test func anOpenHourHoldsTheGlassThere() {
        let glass = Self.glass()
        glass.show(glass.night, focus: 4)
        Self.run(glass)
        #expect(glass.index == 4)
        // Pulled away and let go, it comes back to the page's hour, not to now.
        glass.turn(by: 2)
        glass.goBack()
        #expect(glass.index == 4)
        glass.show(glass.night, focus: nil)
        #expect(glass.index == 0)
        // A row the glass doesn't reach leaves it at now.
        glass.show(glass.night, focus: 90)
        #expect(glass.index == 0)
    }

    @Test func aNewForecastKeepsTheHourHeLooksAt() {
        let glass = Self.glass()
        glass.turn(by: 4)
        let hour = glass.night.points[glass.index].date
        var later = Self.snapshot()
        later.now = later.now.addingTimeInterval(3600)
        glass.show(Self.night(later), focus: nil)
        #expect(glass.night.points[glass.index].date == hour)
        #expect(glass.index == 3)
    }

    // MARK: The clock and the rain

    @Test func aDryGlassStandsStillEvenUnderAFinger() {
        let glass = Self.glass()
        #expect(Self.run(glass) == .still)
        glass.down(CGPoint(x: 100, y: 90))
        #expect(Self.run(glass) == .still)
    }

    @Test func rainFallsQuietlyAndTheFingerWipesIt() {
        let glass = Self.glass()
        glass.turn(by: 4)
        Self.run(glass)
        #expect(glass.step(1.0 / 60, calm: false) == .ambient)
        #expect(glass.beads.filter { $0.size == 1 }.count == LookoutBead.count)
        glass.down(CGPoint(x: 160, y: 110))
        Self.run(glass, seconds: 1)
        let near = glass.beads.filter { hypot($0.x - 160, $0.y - 110) < LookoutGlass.wipe }
        #expect(!near.isEmpty)
        #expect(near.allSatisfy { $0.size == 0 })
        glass.up(tapped: false)
        Self.run(glass, seconds: 4)
        #expect(glass.beads.allSatisfy { $0.size == 1 })
    }

    @Test func reduceMotionJumpsAndNothingFalls() {
        let glass = LookoutGlass(calendar: Self.calendar)
        glass.show(Self.night(), focus: nil)
        glass.arrive()
        glass.turn(by: 4)
        #expect(glass.step(0, calm: true) == .still)
        #expect(glass.hour.value == glass.night.points[4].offset)
        #expect(glass.falling == nil && glass.arrival == 1)
        #expect(glass.beads.allSatisfy { $0.size == 1 })
    }

    @Test func beadsKeepClearOfTheWords() {
        #expect(LookoutBead.all.count == LookoutBead.count)
        for bead in LookoutBead.all where bead.x < 134 && bead.y > 6 && bead.y < 92 {
            #expect(bead.image <= 1)
        }
    }
}
