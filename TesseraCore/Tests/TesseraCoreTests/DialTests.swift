import Foundation
@testable import TesseraCore
import Testing

@MainActor
struct DialTests {
    @Test func barbellDialSnapsToLoadableWeightsAndShowsPlates() throws {
        let store = ObjectStore.open(inMemory: true)
        let classes = try store.prepareCatalog()
        let dial = try store.weightDial(for: #require(classes[.benchPress]))
        #expect(dial.equipment == .barbell && dial.bar == 20)
        #expect(dial.detents.first == 20)
        #expect(dial.snap(81.4) == 82.5)
        #expect(dial.step(from: 80, by: 1) == 82.5 && dial.step(from: 80, by: -2) == 75)
        #expect(dial.platesPerSide(82.5) == [25, 5, 1.25])
        #expect(dial.plateLine(82.5) == "25 + 5 + 1.25")
        #expect(dial.plateLine(20) == "bar")
        #expect(dial.platesPerSide(83) == nil)

        let dumbbells = try store
            .weightDial(for: #require(store.classDef(id: SystemCatalog.stableID("library.dbCurl"))))
        #expect(dumbbells.equipment == .dumbbell && dumbbells.bar == nil)
        #expect(dumbbells.step(from: 12, by: 1) == 14)
        #expect(dumbbells.plateLine(12) == nil)
    }

    /// Every weight a kit can make shows its plates, one of each size and with doubles, in both units.
    @Test(arguments: [
        PlateLoad(), PlateLoad(plates: [25, 20, 15, 10, 5, 2.5, 1.25]),
        PlateLoad(bar: 45, plates: [45, 35, 25, 10, 5, 2.5]), PlateLoad(bar: 45, plates: PlateLoad.poundPlates),
    ]) func everyLoadableWeightHasItsPlates(kit: PlateLoad) throws {
        for weight in kit.loadable(upTo: 1000) {
            let plates = try #require(kit.plates(for: weight), "\(weight)")
            #expect(abs(kit.bar + 2 * plates.reduce(0, +) - weight) < 0.001 && plates == plates.sorted(by: >))
            var left = kit.plates
            for plate in plates {
                try left.remove(at: #require(left.firstIndex(of: plate)))
            }
        }
        #expect(kit.plates(for: kit.bar + 1) == nil && kit.plates(for: kit.bar - 5) == nil)
    }

    @Test func poundPlatesMakeEveryFivePounds() {
        let kit = PlateLoad(bar: 45, plates: PlateLoad.poundPlates)
        #expect(kit.loadable(upTo: 1000) == Array(stride(from: 45.0, through: 580, by: 5)))
        #expect(PlateLoad(bar: 45, plates: [45, 35, 25, 10, 5, 2.5]).plates(for: 175) == [35, 25, 5])
    }
}
