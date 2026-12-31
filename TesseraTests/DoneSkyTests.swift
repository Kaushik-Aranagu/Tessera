import Foundation
@testable import Tessera
import Testing

/// What he finished today, as stars over the town (sheet 430).
@MainActor
struct DoneSkyTests {
    private let window = DoneSky.Place(column: 28, row: 20)

    private func thing(_ number: Int) -> DoneSky.Thing {
        .init(id: UUID(uuidString: "00000000-0000-0000-0000-\(String(format: "%012d", number * 7919))")!,
              line: "Thing \(number), 6 pm", tone: SIMD3(0.6, 0.8, 1))
    }

    private func run(_ sky: DoneSky, _ seconds: Double, calm: Bool = false) {
        for _ in 0 ..< Int(seconds * 60) {
            sky.step(1.0 / 60, calm: calm)
        }
    }

    @Test func whatWasDoneBeforeHeLookedStandsThereAlready() {
        let sky = DoneSky()
        sky.show([thing(1), thing(2)], window: window)
        #expect(sky.stars.count == 2 && !sky.isMoving)
    }

    @Test func aThingJustDoneClimbsFromItsWindow() throws {
        let sky = DoneSky()
        sky.show([], window: window)
        sky.show([thing(1)], window: window)
        run(sky, 0.4)
        #expect(sky.isMoving && sky.tiles(time: 1) { _ in 1 }.isEmpty, "its light is still in the window")
        run(sky, 0.3)
        let star = try #require(sky.stars.first)
        #expect(DoneSky.position(star, at: 0) == window && DoneSky.position(star, at: 1) == star.place)
        #expect(star.way > 0 && star.way < 1 && sky.star(at: 28, 20) == nil)
        run(sky, 1.8)
        #expect(!sky.isMoving && sky.stars.first?.way == 1)
    }

    @Test func aThingTakenBackComesDown() {
        let sky = DoneSky()
        sky.show([thing(1), thing(2)], window: window)
        sky.show([thing(2)], window: window)
        #expect(sky.isMoving)
        run(sky, 0.7)
        #expect(sky.stars.map(\.thing.id) == [thing(2).id] && !sky.isMoving)
        // Done again on its way down, it turns back up.
        sky.show([], window: window)
        run(sky, 0.2)
        sky.show([thing(2)], window: window)
        run(sky, 2)
        #expect(sky.stars.count == 1 && sky.stars.first?.way == 1)
    }

    @Test func nothingFliesWhenNothingMayMove() {
        let sky = DoneSky()
        sky.show([], window: window)
        sky.show([thing(1)], window: window)
        sky.step(1.0 / 60, calm: true)
        #expect(!sky.isMoving && sky.stars.first?.way == 1)
        sky.show([], window: window)
        sky.step(1.0 / 60, calm: true)
        #expect(sky.stars.isEmpty)
    }

    @Test func everyStarKeepsItsPlaceAndItsRoom() {
        let first = DoneSky(), second = DoneSky()
        let things = (1 ... 12).map(thing)
        first.show(things, window: window)
        for count in 1 ... 12 {
            second.show(Array(things.prefix(count)), window: window)
        }
        #expect(first.stars.map(\.place) == second.stars.map(\.place), "one more never moves the others")
        let places = first.stars.map(\.place)
        for (index, place) in places.enumerated() {
            #expect(DoneSky.columns.contains(place.column) && DoneSky.rows.contains(place.row))
            #expect(places.prefix(index).allSatisfy { $0.away(from: place) >= DoneSky.space })
        }
    }

    @Test func aTapNamesTheStarAndAnywhereElseIsTheRooms() throws {
        let evening = BridgeEvening()
        evening.show(BridgeEveningTests.facts())
        evening.finished([thing(1)])
        let place = try #require(evening.sky.stars.first).place
        #expect(!evening.tapped(column: Double(place.column) + 0.5, row: Double(place.row) + 12))
        #expect(evening.line == evening.facts?.hint && evening.spoken == nil)
        #expect(evening.tapped(column: Double(place.column) + 4, row: Double(place.row) + 3))
        #expect(evening.line == "Thing 1, 6 pm" && evening.spoken == evening.line)
        // Taken back, its name goes with it.
        evening.finished([])
        #expect(evening.spoken == nil)
    }

    @Test func starsAreFaintByDayGiveWayToTheMoonAndGoAtFour() throws {
        let facts = BridgeEveningTests.facts()
        let art = EveningArt(facts: facts)
        func bright(_ hours: Double, _ place: DoneSky.Place) -> Double {
            art.starlight(at: place, art.light(at: hours), offset: hours)
        }
        let night = facts.offset(of: BridgeEveningTests.at(22))
        let moon = try #require(art.light(at: night).moon)
        let onMoon = DoneSky.Place(column: Int(moon.x), row: Int(moon.y))
        let clear = DoneSky.Place(column: moon.x > 44 ? 10 : 78, row: 4)
        #expect(bright(night, onMoon) == 0 && bright(night, clear) > 0.95)
        #expect(bright(0, DoneSky.Place(column: 10, row: 2)) < 0.6)
        #expect(bright(facts.tonightEnds, clear) == 0)
    }

    @Test func thePictureShowsThem() {
        let art = EveningArt(facts: BridgeEveningTests.facts()), sky = DoneSky()
        art.sky = sky
        sky.show([], window: window)
        let place = DoneSky.place(for: thing(1).id, among: [])
        let before = art.colour(column: place.column, row: place.row, time: 5)
        sky.show([thing(1)], window: window)
        run(sky, 3)
        let after = art.colour(column: place.column, row: place.row, time: 5)
        #expect(after.red + after.green + after.blue > before.red + before.green + before.blue)
    }
}
