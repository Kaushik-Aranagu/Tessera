import Foundation
@testable import TesseraCore
import Testing

/// One of his own kinds as Home's one thing: a day that came or passed, in plain words, and nothing private.
@MainActor
struct OneThingMadeTests {
    let store = ObjectStore.open(inMemory: true)
    let engine: ActionEngine
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    init() throws {
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
        let (now, zone) = (now, calendar.timeZone)
        engine.now = { now }
        engine.zone = { zone }
    }

    /// Saturday, December 26, 2026, noon.
    var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 12))!
    }

    func thing(_ moment: Date? = nil) -> OneThing? {
        OneThingMade.thing(engine: engine, now: moment ?? now, calendar: calendar)
    }

    @discardableResult
    func plants(_ first: [TrackedEntry], every unit: String? = "days") throws -> StartTracking.Output {
        try engine.perform(StartTracking(kind: "Plant", title: "Plants", shape: .things, fields: [
            TrackedField(name: "Last watered", kind: .date),
            TrackedField(name: "Water every", kind: .number, unit: unit),
        ], first: first), by: .user).output
    }

    func books(_ first: [TrackedEntry], extra: [TrackedField] = [], kind: String = "Lent book") throws {
        try engine.perform(StartTracking(kind: kind, title: "\(kind)s", shape: .things, fields: [
            TrackedField(name: "Due back", kind: .date),
        ] + extra, first: first), by: .user)
    }

    @Test func aPlantPastItsWateringDayLeadsHome() throws {
        let made = try plants([
            TrackedEntry(title: "Fern", values: ["Last watered": "2026-12-20", "Water every": "5"]),
            TrackedEntry(title: "Orchid", values: ["Last watered": "2026-12-25", "Water every": "7"]),
        ])
        let thing = try #require(thing())
        #expect(thing.kind == .made && thing.big == "Fern" && thing.mid == "Last watered, six days ago")
        #expect(thing.midKeyword == "Last watered" && thing.small == "Water every 5 days")
        #expect(thing.target == .madeRoom(made.room) && thing.madeRoom?.title == "Plants" && thing.done == nil)
        #expect(thing.madeRoom.map { OneThing.Accent.made($0.color) } == thing.accent && !thing.isPrivate)
        let facts = MosaicFacts.make(engine: engine, now: now, calendar: calendar, place: (37.8, -122.4))
        #expect(OneThings.ranked(engine: engine, facts: facts, plan: nil, calendar: calendar).first?.id == thing.id)
        // Watered: nothing waits, and Home says nothing about it.
        try engine.perform(LogThing(kind: "Plant", thing: "Fern", values: ["Last watered": "today"]), by: .user)
        #expect(self.thing() == nil)
    }

    @Test func aDueDateReadsItsDayAndTheLongestWaitWins() throws {
        try books([
            TrackedEntry(title: "Dune", values: ["Due back": "2026-12-23"]),
            TrackedEntry(title: "Emma", values: ["Due back": "2026-12-24"]),
            TrackedEntry(title: "Ulysses", values: ["Due back": "2027-01-04"]),
        ])
        let dune = try #require(thing())
        #expect(dune.big == "Dune" && dune.mid == "Due back, three days ago" && dune.small.isEmpty)
        #expect(!dune.mid.hasSuffix("."))
    }

    @Test func onTheDayItWaitsItsTurnAndAheadItSaysNothing() throws {
        try books([TrackedEntry(title: "Dune", values: ["Due back": "2026-12-26"])])
        let today = try #require(thing())
        #expect(today.mid == "Due back, today" && today.urgency > 0)
        // His day turns at 4 am.
        #expect(thing(now.addingTimeInterval(-10 * 3600)) == nil)
        #expect(thing(now.addingTimeInterval(15 * 3600))?.mid == "Due back, today")
        #expect(thing(now.addingTimeInterval(17 * 3600))?.mid == "Due back, yesterday")
    }

    @Test func whatHeDidNotSayIsNeverGuessed() throws {
        // No date, no "every", and a unit that isn't a length of time.
        try plants([
            TrackedEntry(title: "Fern", values: ["Water every": "5"]),
            TrackedEntry(title: "Orchid", values: ["Last watered": "2026-10-01"]),
        ])
        #expect(thing() == nil)
        // A date that only happened, and moments, are never late.
        try engine.perform(StartTracking(kind: "Film", title: "Films", shape: .things, fields: [
            TrackedField(name: "Watched", kind: .date),
        ], first: [TrackedEntry(title: "Alien", values: ["Watched": "2026-11-01"])]), by: .user)
        try engine.perform(StartTracking(kind: "Coffee", title: "Coffee", shape: .entries, fields: [
            TrackedField(name: "Next", kind: .date),
        ], first: [TrackedEntry(title: "Filter", values: ["Next": "2026-11-01"])]), by: .user)
        #expect(thing() == nil)
    }

    @Test func anOddUnitIsNotATime() throws {
        try plants(
            [TrackedEntry(title: "Fern", values: ["Last watered": "2026-10-01", "Water every": "5"])],
            every: "cups"
        )
        #expect(thing() == nil)
    }

    @Test func weeksCountAsWeeks() throws {
        try plants([TrackedEntry(title: "Cactus", values: ["Last watered": "2026-12-01", "Water every": "3"])],
                   every: "weeks")
        #expect(try #require(thing()).small == "Water every 3 weeks")
        try engine.perform(LogThing(kind: "Plant", thing: "Cactus", values: ["Last watered": "2026-12-12"]), by: .user)
        #expect(thing() == nil)
    }

    @Test func aDetailHeTookOutSaysNothingUntilItIsBack() throws {
        try books([TrackedEntry(title: "Dune", values: ["Due back": "2026-12-23", "Returned": "yes"])],
                  extra: [TrackedField(name: "Returned", kind: .bool)])
        #expect(thing() == nil)
        // With "Returned" out, only the day is left to go by.
        try engine.perform(ChangeKeeps(kind: "Lent book", out: ["Returned"]), by: .user)
        #expect(thing()?.mid == "Due back, three days ago")
        let out = try engine.perform(ChangeKeeps(kind: "Lent book", out: ["Due back"]), by: .user)
        #expect(thing() == nil, "still stored, but he put it away")
        try engine.perform(ChangeKeeps(kind: "Lent book", back: ["Due back"]), by: .user)
        #expect(thing()?.mid == "Due back, three days ago")
        try engine.perform(ChangeKeeps(kind: "Lent book", back: ["Returned"]), by: .user)
        #expect(thing() == nil && out.record.state == .applied)
    }

    @Test func aPlantWithItsEveryTakenOutIsNeverLate() throws {
        try plants([TrackedEntry(title: "Fern", values: ["Last watered": "2026-12-20", "Water every": "5"])])
        let out = try engine.perform(ChangeKeeps(kind: "Plant", out: ["Water every"]), by: .user)
        #expect(thing() == nil)
        #expect(engine.undo(out.record) == .applied && thing()?.big == "Fern")
    }

    @Test func aRenamedDateFollowsItsNewName() throws {
        try books([TrackedEntry(title: "Dune", values: ["Due back": "2026-12-23"])])
        let kind = try #require(store.classDef(named: "Lent book"))
        #expect(thing()?.mid == "Due back, three days ago")
        let plain = try engine.perform(RenameMadeField(kind: kind.id, key: "dueBack", name: "Lent on"), by: .user)
        #expect(thing() == nil, "a day it was lent is not one to meet")
        engine.undo(plain.record)
        #expect(thing()?.mid == "Due back, three days ago")
        try engine.perform(RenameMadeField(kind: kind.id, key: "dueBack", name: "Return by"), by: .user)
        #expect(thing()?.mid == "Return by, three days ago" && thing()?.midKeyword == "Return by")
        // A new name that is private takes the whole kind off Home.
        try engine.perform(RenameMadeField(kind: kind.id, key: "dueBack", name: "Rent due"), by: .user)
        #expect(thing() == nil)
    }

    @Test func oneThatIsOverIsLeftAlone() throws {
        try books([
            TrackedEntry(title: "Dune", values: ["Due back": "2026-12-01", "Returned": "yes"]),
            TrackedEntry(title: "Emma", values: ["Due back": "2026-12-24", "Returned": "no"]),
        ], extra: [TrackedField(name: "Returned", kind: .bool)])
        #expect(try #require(thing()).big == "Emma")
        let emma = try #require(store.allClasses().first { $0.name == "Lent book" }.map { store.objects(of: $0) }?
            .first { $0.title == "Emma" })
        try engine.perform(DeleteObject(object: emma.id), by: .user)
        #expect(thing() == nil)
    }

    @Test func aPrivateThingOrKindIsLeftOutWhole() throws {
        try books([
            TrackedEntry(title: "Lexapro guide", values: ["Due back": "2026-12-01"]),
            TrackedEntry(title: "Dune", values: ["Due back": "2026-12-02", "Note": "for my therapist"]),
            TrackedEntry(title: "Emma", values: ["Due back": "2026-12-24", "Note": "from Sam"]),
        ], extra: [TrackedField(name: "Note", kind: .text)])
        #expect(try #require(thing()).big == "Emma", "the private ones are passed over")
    }

    @Test(arguments: ["Invoice amount", "Dose", "Rent"])
    func aKindWithAMoneyOrBodyFieldNeverReachesHome(_ name: String) throws {
        try books([TrackedEntry(title: "Dune", values: ["Due back": "2026-12-01"])])
        #expect(thing() != nil)
        let kind = try #require(store.classDef(named: "Lent book"))
        try engine.perform(
            AddMadeField(kind: kind.id, name: name, unit: name == "Invoice amount" ? "USD" : nil),
            by: .user
        )
        #expect(thing() == nil)
    }

    @Test func aBuiltInKindInARoomIsNotHis() throws {
        let spend = try #require(engine.classes[.spend])
        #expect(OneThingMade.due(of: spend, in: store, now: now, calendar: calendar).isEmpty)
    }
}

private struct AddMadeField: EngineAction {
    static let descriptor = ActionDescriptor(name: "testAddMadeField", summary: "Test", parameters: [],
                                             isOfferedToModel: false)
    var kind: UUID
    var name: String
    var unit: String?

    func apply(_ transaction: inout Transaction) throws {
        guard let classDef = transaction.store.classDef(id: kind) else { throw ActionError.objectNotFound(kind) }
        try transaction.createField(name, kind: .number, on: classDef, unit: unit)
    }

    func summary(in _: ObjectStore) -> String {
        "Added"
    }
}

private struct RenameMadeField: EngineAction {
    static let descriptor = ActionDescriptor(name: "testRenameMadeField", summary: "Test", parameters: [],
                                             isOfferedToModel: false)
    var kind: UUID
    var key: String
    var name: String

    func apply(_ transaction: inout Transaction) throws {
        guard let classDef = transaction.store.classDef(id: kind),
              let field = classDef.ownFields?.first(where: { $0.key == key })
        else { throw ActionError.objectNotFound(kind) }
        try transaction.renameField(field, on: classDef, to: name)
    }

    func summary(in _: ObjectStore) -> String {
        "Renamed"
    }
}
