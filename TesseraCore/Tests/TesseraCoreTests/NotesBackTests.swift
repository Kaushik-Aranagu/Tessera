import Foundation
@testable import TesseraCore
import Testing

/// Notes come back on the day their thing is on, never set by hand, and a private one never does.
@MainActor
struct NotesBackTests {
    let store = ObjectStore.open(inMemory: true)
    let engine: ActionEngine
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    init() throws {
        engine = try ActionEngine(store: store, classes: store.prepareCatalog())
    }

    private func at(_ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private var now: Date {
        at(30, 16)
    }

    @discardableResult
    private func thing(_ name: String) throws -> ObjectRecord {
        try store.create(#require(engine.classes[.thing]), title: name)
    }

    @discardableResult
    private func note(_ body: String, day: Int, isPrivate: Bool? = nil) throws -> ObjectRecord {
        try engine.perform(CreateNote(body: body, on: at(day), isPrivate: isPrivate), by: .user).output
    }

    private func task(_ title: String, about: [ObjectRecord], day: Int = 30) throws -> ObjectRecord {
        try engine.perform(CreateTask(title: title, startsAt: at(day, 18), about: about.map(\.id)), by: .user).output
    }

    private func back(training: ObjectRecord? = nil) -> [NotesBack.Back] {
        NotesBack(store: store, classes: engine.classes).today(training: training, now: now, calendar: calendar)
    }

    @Test func aNoteComesBackWhenATaskIsAboutItsThing() throws {
        let landlord = try thing("Landlord")
        try note("@Landlord wants photos of the leak\nSend them before he visits", day: 12)
        #expect(back().isEmpty, "nothing is on today")
        _ = try task("Call him", about: [landlord])
        let found = try #require(back().first)
        #expect(found.thingName == "Landlord" && found.words == "Wants photos of the leak")
        #expect(found.more == "Send them before he visits" && found.written == at(12))
    }

    @Test func aNoteTickedOffStaysAway() throws {
        let landlord = try thing("Landlord")
        let note = try note("Call @Landlord about the leak", day: 12)
        _ = try task("Send photos", about: [landlord])
        #expect(back().map(\.id) == [note.id])
        try engine.perform(FinishNote(note: note.id, time: now), by: .user)
        #expect(back().isEmpty)
    }

    @Test func onlyTodaysOpenTasksCount() throws {
        let landlord = try thing("Landlord")
        try note("@Landlord wants photos", day: 12)
        _ = try task("Call him", about: [landlord], day: 31)
        #expect(back().isEmpty, "tomorrow's task waits for tomorrow")
        let today = try task("Write to him", about: [landlord])
        #expect(back().count == 1)
        _ = try engine.perform(SetTaskDone(task: today.id, done: true), by: .user)
        #expect(back().isEmpty, "done, so the note rests again")
    }

    @Test func theNewestNoteStandsForItsThingAndTodaysOwnIsLeftOut() throws {
        let landlord = try thing("Landlord")
        try note("@Landlord older", day: 3)
        let newer = try note("@Landlord newer", day: 20)
        try note("@Landlord just now", day: 30)
        _ = try task("Call him", about: [landlord])
        #expect(back().map(\.id) == [newer.id])
    }

    @Test func aPrivateNoteOrThingNeverComesBack() throws {
        let landlord = try thing("Landlord")
        try note("@Landlord my own words", day: 12, isPrivate: true)
        _ = try task("Call him", about: [landlord])
        #expect(back().isEmpty)
        let medicine = try thing("Lexapro")
        try note("@Lexapro ask about mornings", day: 12)
        _ = try task("Pick it up", about: [medicine])
        #expect(back().isEmpty)
    }

    @Test func aLiftOfTodaysTrainingBringsItsNoteWithoutALink() throws {
        let bench = try #require(store.allClasses().first { $0.name == "Bench Press" })
        let routine = try store.create(#require(engine.classes[.routine]), title: "Push day")
        let slot = try store.create(#require(engine.classes[.slot]), title: "Bench Press", parent: routine)
        try store.setClassLink("exercise", on: slot, to: bench)
        let plain = try note("bench press felt heavy on the third set", day: 22)
        #expect(back().isEmpty)
        let found = back(training: routine)
        #expect(found.map(\.id) == [plain.id])
        #expect(found.first?.words == "Felt heavy on the third set")
        let linked = try note("@[Bench Press] narrower grip next time", day: 25)
        #expect(back(training: routine).map(\.id) == [linked.id])
    }

    @Test func oneNoteComesBackOnceAndAtMostFour() throws {
        let things = try ["Landlord", "Plumber", "Dentist visit", "Garage door", "Passport", "Library card"].map(thing)
        try note("Landlord and Plumber agreed on Friday", day: 12)
        for name in ["Dentist visit", "Garage door", "Passport", "Library card"] {
            try note("\(name) needs a look", day: 12)
        }
        _ = try task("Everything", about: things)
        let found = back()
        #expect(found.count == NotesBack.limit)
        #expect(Set(found.map(\.id)).count == found.count)
    }

    private func homeLine() -> NotesBack.HomeLine? {
        NotesBack(store: store, classes: engine.classes).homeLine(training: nil, now: now, calendar: calendar)
    }

    @Test func homeSaysOnlyTheThingsName() throws {
        #expect(homeLine() == nil)
        let landlord = try thing("Landlord")
        let made = try note("@Landlord wants photos of the leak", day: 12)
        _ = try task("Call him", about: [landlord])
        #expect(homeLine() == .init(text: "Your note on Landlord", note: made.id))
    }

    @Test func homeSaysNothingOfAPrivateMoneyOrBodyNote() throws {
        let landlord = try thing("Landlord")
        _ = try task("Call him", about: [landlord])
        for body in ["@Landlord about the rent", "@Landlord\nask about the salary letter",
                     "@Landlord my weight is 82 kg"] {
            let made = try note(body, day: 12)
            #expect(homeLine() == nil, "\(body)")
            _ = try engine.perform(DeleteObject(object: made.id), by: .user)
        }
        try note("@Landlord my own words", day: 12, isPrivate: true)
        #expect(homeLine() == nil)
    }

    @Test func aPrivateNoteFirstDoesNotHideAPlainOneForAnotherThing() throws {
        let landlord = try thing("Landlord"), plumber = try thing("Plumber")
        try note("@Landlord about the rent", day: 12)
        let plain = try note("@Plumber comes by the back door", day: 13)
        _ = try task("Calls", about: [landlord, plumber])
        #expect(homeLine()?.note == plain.id)
    }

    @Test func aShortWordNeedsTheLink() {
        #expect(!NotesBack.names("We sat in the last row", "Row"))
        #expect(NotesBack.names("The barbell row felt good", "Barbell Row"))
        #expect(!NotesBack.names("Landlords are all alike", "Landlord"))
    }

    @Test func theWordsLeaveOutTheName() {
        #expect(NotesBack.said("@Squat: go deeper", about: "Squat") == ("Go deeper", ""))
        #expect(NotesBack.said("Squats hurt", about: "Squat") == ("Squats hurt", ""))
        #expect(NotesBack.said("@[Push Day A]\nToo long\nCut the flyes", about: "Push Day A")
            == ("Too long", "Cut the flyes"))
        #expect(NotesBack.said("Ideas\nRubber floor\nPlumber said Tuesday", about: "Plumber") == ("Said Tuesday", ""))
        #expect(NotesBack.said("@Squat", about: "Squat") == ("Squat", ""))
        #expect(NotesBack.said("Mail me@home.com about Squat", about: "Squat").words == "Mail me@home.com about Squat")
    }
}
