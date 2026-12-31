// swiftlint:disable identifier_name
import CoreGraphics
import Foundation
import SwiftUI
@testable import Tessera
import Testing

/// The Watch landing (268 woodland, 283 scaffold): the light keyed to the hour, the three rows, the switcher's parts
/// of the day, the needs lines, the widget items, and private routines.
struct WatchLandingTests {
    private static func tree(_ name: String = "Walk", days: Int = 10, marks: [WoodlandMark] = [],
                             done: Bool = false, due: Bool = false, steps: Int = 0) -> WoodlandTree
    {
        WoodlandTree(id: UUID(), name: name, isPrivate: name == "Private routine", days: days, marks: marks,
                     doneToday: done, dueToday: due, cap: 104, species: .oak, steps: steps)
    }

    @Test func noonSunStandsHighAndMidnightIsNight() {
        let noon = WoodlandLight.at(hour: 13)
        #expect(noon.sun != nil)
        #expect((noon.sun?.y ?? 99) < 25)
        #expect(noon.dim < 0.05)
        let midnight = WoodlandLight.at(hour: 0.5)
        #expect(midnight.sun == nil)
        #expect(midnight.moon != nil)
        #expect(midnight.isNight)
        #expect(WoodlandLight.at(hour: 18.5).warmth > 0.3)
    }

    @Test func morningLightComesFromTheLeft() {
        #expect(WoodlandLight.at(hour: 8).side == -1)
        #expect(WoodlandLight.at(hour: 17).side == 1)
    }

    @Test func threeRowsAndNothingInTheOuterFade() {
        let places = WoodlandLayout.places(count: 12)
        let scales = Set(places.map(\.scale))
        #expect(scales.contains(0.5) && scales.contains(0.72) && scales.contains(1))
        // 11% of the width fades at each side: no tree stands there.
        #expect(places.allSatisfy { $0.x > 354 * 0.11 && $0.x < 354 * 0.89 })
    }

    @Test func partsOfTheDay() {
        #expect(WatchTime.of(minute: 7 * 60) == .morning)
        #expect(WatchTime.of(minute: 18 * 60) == .evening)
        #expect(WatchTime.of(minute: 22 * 60) == .night)
        #expect(WatchTime.of(minute: 2 * 60) == .night)
        #expect(WatchTime.allCases.map(\.word) == ["Evening", "Night", "Morning"])
    }

    @Test func needsNameTheNextAndTheOneAfterWithNoCounts() {
        let entries = [WatchWords.Entry(name: "Walk", minute: 18 * 60 + 30, done: false),
                       WatchWords.Entry(name: "Journal", minute: 20 * 60, done: false),
                       WatchWords.Entry(name: "Stretch", minute: 13 * 60, done: true),
                       WatchWords.Entry(name: "Read", minute: 22 * 60, done: false),
                       WatchWords.Entry(name: "Swim", minute: 19 * 60, done: false, due: false)]
        #expect(WatchWords.needs(.evening, entries) == ["Walk, 6:30 pm", "Then Journal, 8 pm"])
        #expect(WatchWords.needs(.night, entries) == ["Read, 10 pm", "Then a quiet night"])
        #expect(WatchWords.needs(.morning, entries) == ["Nothing this morning", "A quiet morning"])
        let kept = [WatchWords.Entry(name: "Stretch", minute: 13 * 60, done: true)]
        #expect(WatchWords.needs(.evening, kept) == ["All done this evening", "A quiet evening"])
    }

    @Test func needsSayWhatBringsIt() {
        var read = WatchWords.Entry(name: "Read", minute: 21 * 60 + 50, done: false, after: "Journal")
        #expect(WatchWords.needs(.night, [read]) == ["Read, after Journal", "Around 9:50 pm"])
        read.isCued = true
        #expect(WatchWords.needs(.night, [read]) == ["Read is next", "Journal is done"])
        // Too long for one line: each half keeps its own.
        let long = WatchWords.Entry(name: "Evening stretch", minute: 21 * 60 + 50, done: false, after: "Journal")
        #expect(WatchWords.needs(.night, [long]) == ["Evening stretch", "After Journal"])
    }

    @Test func thereIsNothingPlantedYet() {
        #expect(WatchWords.restCaption(hasTrees: false).last == "Nothing planted yet")
    }

    @Test func tapTargetsWorkAcrossTheThreeRows() {
        let trees = (0 ..< 12).map { Self.tree("R\($0)", days: 5 + $0 * 4) }
        let places = WoodlandLayout.places(count: trees.count)
        for (tree, place) in zip(trees, places) {
            let point = CGPoint(x: place.x, y: place.base - tree.height * place.scale / 2)
            #expect(RoutinesWoodlandScene.hit(point, trees: trees, places: places) == tree.id)
        }
        // View points map back to scene points.
        let back = RoutinesWoodlandScene.scene(CGPoint(x: 402, y: 182))
        #expect(abs(back.x - 354) < 0.5 && abs(back.y - 160.3) < 0.5)
    }

    // MARK: 283 v3: glyphs, foot, hand-over

    @Test func waterGoesToTheNamedTreeThenTheThirstiest() {
        let walk = Self.tree("Walk", due: true)
        let journal = Self.tree("Journal", marks: [.kept, .slipped, .slipped, .slipped])
        let facts = RoutinesWoodlandFacts(trees: [walk, journal])
        #expect(WatchWords.waterTarget(facts, selected: nil)?.name == "Journal")
        #expect(WatchWords.waterTarget(facts, selected: walk.id)?.name == "Walk")
        #expect(WatchWords.waterTarget(RoutinesWoodlandFacts(trees: []), selected: nil) == nil)
    }

    @Test func pauseIsKeptOnThePhoneForOneDay() throws {
        let defaults = try #require(UserDefaults(suiteName: "watch.pause.test"))
        defaults.removePersistentDomain(forName: "watch.pause.test")
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(!WatchPause.isPaused(on: day, defaults: defaults))
        WatchPause.set(true, on: day, defaults: defaults)
        #expect(WatchPause.isPaused(on: day, defaults: defaults))
        #expect(!WatchPause.isPaused(on: day.addingTimeInterval(86400), defaults: defaults))
        WatchPause.set(false, on: day, defaults: defaults)
        #expect(!WatchPause.isPaused(on: day, defaults: defaults))
    }

    @Test func handOverIsShortAndLandsOnTheGlyph() {
        #expect(WatchHandOver.duration(.bird) <= 5 && WatchHandOver.duration(.petals) <= 5)
        let from = CGPoint(x: 150, y: 250), to = CGPoint(x: 338, y: 484)
        #expect(WatchHandOver.birdPoint(0, from: from, to: to) == from)
        let end = WatchHandOver.birdPoint(1, from: from, to: to)
        #expect(abs(end.x - to.x) < 0.5 && abs(end.y - to.y) < 0.5)
    }
}
