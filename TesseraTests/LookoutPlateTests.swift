import Foundation
@testable import Tessera
import Testing
import UIKit

/// The Lookout's sky plates (283, 254-256): the plate by condition and hour band, the grade that keeps the ink
/// readable on each, and the files in the bundle.
@MainActor
struct LookoutPlateTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    private static func at(_ hour: Int, minute: Int = 0) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 25, hour: hour, minute: minute)))
    }

    @Test func bandsFollowTheHour() throws {
        #expect(try LookoutPlate.band(at: Self.at(13), calendar: Self.calendar) == .day)
        #expect(try LookoutPlate.band(at: Self.at(18, minute: 10), calendar: Self.calendar) == .dusk)
        #expect(try LookoutPlate.band(at: Self.at(6, minute: 30), calendar: Self.calendar) == .dusk)
        #expect(try LookoutPlate.band(at: Self.at(22), calendar: Self.calendar) == .night)
        #expect(try LookoutPlate.band(at: Self.at(3), calendar: Self.calendar) == .night)
    }

    @Test func plateFollowsConditionAndBand() {
        #expect(LookoutPlate.set(for: .clear, band: .day) == "clear-day")
        #expect(LookoutPlate.set(for: .mainlyClear, band: .night) == "clear-night")
        #expect(LookoutPlate.set(for: .partlyCloudy, band: .dusk) == "broken-dusk")
        #expect(LookoutPlate.set(for: .overcast, band: .day) == "overcast-day")
        #expect(LookoutPlate.set(for: .rain, band: .dusk) == "overcast-dusk")
        #expect(LookoutPlate.set(for: .thunderstorm, band: .night) == "cloudy-night")
        #expect(LookoutPlate.set(for: .fog, band: .dusk) == "fog-day")
        #expect(LookoutPlate.set(for: .snow, band: .day) == "broken-day")
        // Every condition and band has a set with files.
        for kind in WeatherKind.allCases {
            for band in LookoutPlate.Band.allCases {
                #expect(LookoutPlate.sets[LookoutPlate.set(for: kind, band: band)]?.isEmpty == false)
            }
        }
    }

    @Test func weatherAndNightLeaveLessLight() {
        #expect(LookoutPlate.light(for: .clear, set: "clear-day") == 1)
        #expect(LookoutPlate.light(for: .rain, set: "overcast-day") > LookoutPlate.light(for: .thunderstorm,
                                                                                         set: "overcast-day"))
        #expect(LookoutPlate.light(for: .rain, set: "cloudy-night") < 0.6)
    }

    /// The page keeps one ink from afternoon to night, so every photograph is graded until that ink reads over its
    /// brightest clouds, not only its average.
    @Test func theInkReadsOverTheBrightestClouds() throws {
        for kind in WeatherKind.allCases {
            for hour in [3, 6, 13, 18, 22] {
                for dark in [false, true] {
                    let plate = try LookoutPlate.pick(kind: kind, at: Self.at(hour), dark: dark,
                                                      calendar: Self.calendar)
                    let lights = try #require(LookoutPlate.brightest[plate.file])
                    #expect(plate.grade.count == 3)
                    for (place, light) in lights.enumerated() {
                        let seen = LookoutPlate.multiply(light, plate.grade[place])
                        let ratio = LookoutPlate.contrast(LookoutPlate.ink, seen)
                        #expect(ratio >= LookoutPlate.targets[place], "\(plate.file) at \(place): \(ratio)")
                    }
                }
            }
        }
    }

    @Test func theGradeEasesDownThePage() throws {
        let plate = try LookoutPlate.pick(kind: .clear, at: Self.at(13), calendar: Self.calendar)
        let stops = LookoutPlate.stops(plate.grade)
        #expect(stops.first?.place == 0 && stops.last?.place == 1)
        #expect(zip(stops, stops.dropFirst()).allSatisfy { $0.place <= $1.place })
    }

    @Test func aNightKeepsOneVariantPastMidnight() throws {
        var night = LookoutNight()
        night.points = try [(0.0, 22), (3.0, 1)].map { offset, hour in
            try LookoutNight.Point(offset: offset, date: Self.at(22).addingTimeInterval(offset * 3600),
                                   temperature: 50, rain: 0, fall: 0, kind: .clear, isNight: hour < 24)
        }
        let plates = LookoutPlate.night(night, dark: false, calendar: Self.calendar)
        #expect(plates.count == 2 && plates[0] == plates[1])
    }

    @Test func variantHoldsForTheDay() throws {
        let morning = try LookoutPlate.pick(kind: .partlyCloudy, at: Self.at(10), calendar: Self.calendar)
        let afternoon = try LookoutPlate.pick(kind: .partlyCloudy, at: Self.at(15), calendar: Self.calendar)
        #expect(morning.file == afternoon.file)
    }

    @Test func everyPlateIsInTheBundleWithItsMeasure() {
        let files = LookoutPlate.sets.values.flatMap(\.self)
        #expect(files.count == 11)
        for file in files {
            #expect(Bundle.main.path(forResource: file, ofType: "jpg") != nil, "\(file).jpg missing")
            #expect(LookoutPlate(file: file, grade: [0xFFFFFF, 0xFFFFFF, 0xFFFFFF]).graded() != nil,
                    "\(file) does not load")
            #expect(LookoutPlate.brightest[file]?.count == 3, "\(file) has no measure")
        }
    }
}
