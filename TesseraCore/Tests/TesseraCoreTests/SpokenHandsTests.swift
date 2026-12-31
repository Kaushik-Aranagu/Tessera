import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// What a hand does, said (sheets 429 and 431): read on the phone, and never when he meant something else.
@MainActor
struct SpokenHandsTests {
    let store: ObjectStore
    let engine: ActionEngine

    init() throws {
        store = ObjectStore.open(inMemory: true)
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
    }

    func write(_ body: String, isPrivate: Bool = false) throws -> UUID {
        try engine.perform(CreateNote(body: body, isPrivate: isPrivate), by: .user).output.id
    }

    func link(_ phrase: String, onScreen: UUID? = nil) -> SpokenHands.Link? {
        SpokenHands.link(in: phrase, onScreen: onScreen, engine: engine)
    }

    @Test(arguments: [
        ("I have 20 minutes", 20), ("I’ve got half an hour", 30), ("Hey Tess, I have about 10 min.", 10),
        ("I only have fifteen minutes", 15), ("what can I do in 45 minutes?", 45), ("what fits in an hour", 60),
        ("I have twenty-five minutes before I leave", 25), ("I got an hour free", 60),
    ])
    func theTimeHeHas(_ said: String, _ minutes: Int) {
        #expect(SpokenHands.minutesFree(in: said) == minutes, "\(said)")
    }

    @Test(arguments: [
        "timer 20 minutes", "I have 20 minutes of reading to do", "I have a meeting in 20 minutes", "20 minutes",
        "I have eggs", "how long do I have", "run for 20 minutes", "I have 3 sets left", "remind me in 20 minutes",
    ])
    func otherWordsAreNotTime(_ said: String) {
        #expect(SpokenHands.minutesFree(in: said) == nil, "\(said)")
    }

    @Test func theUnitWeightsAreShownIn() {
        for said in ["show pounds", "Show weights in pounds.", "switch to lb", "use pounds instead", "weights in lbs"] {
            #expect(SpokenHands.weightUnit(in: said) == .pounds, "\(said)")
        }
        for said in ["show kilograms", "Tess, show me the weights in kilos", "switch weights to kg"] {
            #expect(SpokenHands.weightUnit(in: said) == .kilograms, "\(said)")
        }
        for said in [
            "show 80 pounds",
            "80 pounds",
            "add 5 pounds",
            "how many pounds is 80 kilograms",
            "buy 2 pounds beef",
        ] {
            #expect(SpokenHands.weightUnit(in: said) == nil, "\(said)")
        }
    }

    @Test func twoNotesAreJoinedByTheirNames() throws {
        let lamp = try write("Lamp repair"), weekend = try write("Weekend"), salt = try write("Salt and pepper")
        #expect(link("link lamp repair and weekend") == .notes(lamp, weekend))
        #expect(link("Tess, connect the lamp note to weekend") == .notes(lamp, weekend))
        #expect(link("link salt and pepper and weekend") == .notes(salt, weekend))
        #expect(link("link this note to weekend", onScreen: lamp) == .notes(lamp, weekend))
        #expect(link("link this to weekend") == nil && link("link this to weekend", onScreen: weekend) == nil)
        try engine.perform(LinkNotes(note: lamp, to: weekend), by: .user)
        #expect(link("link weekend and lamp repair") == .already)
        // The first thing she says about a joined note is what goes with it.
        let handed = try #require(HandedThings(engine: engine).about(weekend))
        #expect(handed.questions.first?.ask == "What goes with it")
    }

    @Test func whatIsNotTwoNotesIsLeftForTess() throws {
        _ = try write("Lamp repair")
        _ = try write("Trip to Lisbon")
        _ = try write("Trip to Porto")
        for said in ["link lamp repair and groceries", "link trip and lamp repair", "join the gym and pay for it",
                     "should I link lamp repair and trip to Porto?", "link", "lamp repair and trip to Porto"]
        {
            #expect(link(said) == nil, "\(said)")
        }
    }

    @Test func aPrivateNoteIsRefusedWithoutBeingFound() throws {
        let lamp = try write("Lamp repair"), hidden = try write("Diary", isPrivate: true)
        #expect(link("link lamp repair and diary") == nil)
        #expect(link("link this to lamp repair", onScreen: hidden) == .refused)
        #expect(link("link lamp repair to this", onScreen: hidden) == .refused)
        _ = lamp
    }
}
