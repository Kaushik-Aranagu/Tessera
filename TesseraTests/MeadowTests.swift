import Foundation
@testable import Tessera
import Testing

/// The Watch's meadow (sheet 407): which flowers stand, what each looks like and says, and how it takes a touch.
@MainActor
struct MeadowTests {
    private let now = Date(timeIntervalSince1970: 1_798_570_800)

    private func defaults() -> UserDefaults {
        let name = "meadow.\(UUID().uuidString)"
        let store = UserDefaults(suiteName: name) ?? .standard
        store.removePersistentDomain(forName: name)
        return store
    }

    private func item(_ name: String, minute: Int?) -> WatchPages.Item {
        WatchPages.Item(id: UUID(), name: name, minute: minute)
    }

    @Test func fiveNearestInTimeStandInTheirUsualOrderAndKeepTheirPlacesAllDay() {
        let items = (0 ..< 8).map { item("R\($0)", minute: $0 * 120) }
        let store = defaults()
        let first = MeadowFacts.choose(items, minute: 600, day: "1", defaults: store)
        #expect(first.map(\.name) == ["R3", "R4", "R5", "R6", "R7"])
        #expect(MeadowFacts.choose(items, minute: 0, day: "1", defaults: store).map(\.name) == first.map(\.name))
        #expect(MeadowFacts.choose(items, minute: 0, day: "2", defaults: store).map(\.name)
            == ["R0", "R1", "R2", "R3", "R4"])
    }

    @Test func aPrivateRoutineSaysOnlyPrivate() {
        var secret = item("Private routine", minute: 60)
        secret.isPrivate = true
        secret.days = [now]
        let flower = MeadowFacts(items: [secret], now: now, defaults: defaults()).flowers.first
        #expect(flower?.name == "Private")
        #expect(flower?.caption == "Private")
    }

    @Test func pausedAndNotDueStandUprightAndTheMothSkipsThem() {
        var paused = item("Stretch", minute: 60)
        paused.pausedUntil = now
        paused.thirsty = true
        var due = item("Read", minute: 120)
        due.thirsty = true
        let facts = MeadowFacts(items: [paused, due], now: now, defaults: defaults())
        #expect(facts.flowers.map(\.bloom) == [.resting, .thirsty])
        #expect(facts.moth == due.id)
    }

    /// The moth, the captions and the Today list agree on what is next.
    @Test func onlyTheNextOneSaysNextAndItIsTheListsFirst() {
        var plants = item("Water plants", minute: 60)
        plants.thirsty = true
        let items = [plants, item("Read", minute: 120), item("Journal", minute: 180)]
        let facts = MeadowFacts(items: items, now: now, defaults: defaults())
        #expect(facts.moth == items[1].id && WatchPages.ordered(items, now: now).first?.id == facts.moth)
        #expect(facts.flowers.map { $0.caption.hasPrefix("Next") } == [false, true, false])
        #expect(facts.flowers[2].caption == "Around \(RoutinesLandingWords.clock(180))")
    }

    /// What it comes after was just done: the moth goes there, whatever the clock says.
    @Test func theMothGoesToTheOneWhoseMomentItIs() {
        var read = item("Read", minute: 180)
        read.after = .init(name: "Journal", doneAt: now.addingTimeInterval(-600))
        let items = [item("Walk", minute: 60), read]
        let facts = MeadowFacts(items: items, now: now, defaults: defaults())
        #expect(facts.moth == read.id)
        #expect(facts.flowers.map(\.caption) == ["Around 1 am", "Next, Journal is done"])
        read.after = .init(name: "Journal")
        let later = MeadowFacts(items: [items[0], read], now: now, defaults: defaults())
        #expect(later.moth == items[0].id && later.flowers[1].caption == "After Journal, around 3 am")
        // A name the line can't hold goes; the time stays.
        read.after = .init(name: "Tidying the whole kitchen and the hall")
        let long = MeadowFacts(items: [items[0], read], now: now, defaults: defaults())
        #expect(long.flowers[1].caption == "Around 3 am")
    }

    @Test func theFirstTapNamesAFlowerAndTheSecondOpensIt() {
        let facts = MeadowFacts(items: [item("Walk", minute: 60), item("Read", minute: 120)], now: now,
                                defaults: defaults())
        let meadow = Meadow()
        var opened: [String] = []
        meadow.open = { opened.append($0.name) }
        meadow.show(facts)
        #expect(meadow.line == nil)
        let second = CGPoint(x: Meadow.x(1, of: 2), y: 100)
        meadow.down(second)
        meadow.up(tapped: true)
        #expect(meadow.line == "Around \(RoutinesLandingWords.clock(120))")
        #expect(opened.isEmpty)
        meadow.down(second)
        meadow.up(tapped: true)
        #expect(opened == ["Read"])
    }

    @Test func itStopsWhenNothingMovesUnderReduceMotion() {
        let meadow = Meadow()
        meadow.show(MeadowFacts(items: [item("Walk", minute: 60)], now: now, defaults: defaults()))
        #expect(meadow.step(0, calm: true) == .still)
    }
}
