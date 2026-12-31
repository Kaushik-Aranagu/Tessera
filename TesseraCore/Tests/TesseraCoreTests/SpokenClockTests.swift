import Foundation
@testable import TesseraCore
@testable import TesseraTess
import Testing

/// Dictation writes "3 PM" with a space: the hour he said is the hour he gets, and no title ends in "pm".
@MainActor
struct SpokenClockTests {
    let store = ObjectStore.open(inMemory: true)
    let grammar: TessGrammar
    let task: ObjectRecord
    let calendar: Calendar
    /// Wednesday, Oct 28, 2026, 18:00 UTC.
    let now = Date(timeIntervalSince1970: 1_793_210_400)

    init() throws {
        let classes = try store.prepareCatalog()
        grammar = TessGrammar(store: store, classes: classes)
        task = try store.create(#require(classes[.task]), title: "Dentist")
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try #require(TimeZone(identifier: "UTC"))
        calendar = utc
    }

    func read(_ phrase: String) -> (title: String, at: Date?)? {
        switch grammar.parse(phrase, context: TessContext(now: now, calendar: calendar)) {
        case let .task(title, startsAt)?: (title, startsAt)
        case let .reschedule(task, date)?: (task.title, date)
        default: nil
        }
    }

    @Test(arguments: [
        ("call Sam tomorrow 3 PM", "Call Sam", 29, 15, 0), ("call Sam tomorrow at 3 p.m.", "Call Sam", 29, 15, 0),
        ("call Sam tomorrow at 9 PM", "Call Sam", 29, 21, 0), ("call Sam tomorrow at 8:30 a.m.", "Call Sam", 29, 8, 30),
        ("move dentist to 8 pm", "Dentist", 28, 20, 0), ("move dentist to Friday 7 PM", "Dentist", 30, 19, 0),
        ("call Sam tomorrow 3pm", "Call Sam", 29, 15, 0),
    ])
    func theHourHeSaid(_ said: String, _ title: String, _ day: Int, _ hour: Int, _ minute: Int) throws {
        let found = try #require(read(said))
        #expect(found.title == title)
        let time = try calendar.dateComponents([.day, .hour, .minute], from: #require(found.at))
        #expect([time.day, time.hour, time.minute] == [day, hour, minute], "\(said): \(time)")
    }

    @Test func aNumberBeforeAnotherWordStaysAsItWas() {
        #expect(TessDates.joinedClocks(["room", "14", "pm"]) == ["room", "14", "pm"])
        #expect(TessDates.joinedClocks(["8", "eggs"]) == ["8", "eggs"])
    }

    /// A title cut at "before" or "3 to" would lose what he said: Claude reads these, as before.
    @Test(arguments: [
        "meeting 3 to 4 PM", "meeting tomorrow 3 to 4 PM", "gym between 5 and 6 PM", "call mom before 5 PM",
        "call mom tomorrow after 5 p.m.", "call Sam 3 PM and Dana 4 PM", "take vitamins at 8 AM and 8 PM",
        "bench 80x8 at 7 p.m.", "meeting 3-4 PM tomorrow", "meeting tomorrow 3–4 p.m.", "gym 9 AM - 10 AM Friday",
        "meeting tomorrow 3:00-4:00", "meeting 3pm-4pm tomorrow", "remind me meeting 3-4 PM tomorrow",
        "cook tacos tomorrow 6-7 PM", "cook tacos before 7 PM", "cook tacos tomorrow 6 to 7 PM",
        "remind me to call mom before 5 PM", "remind me to call mom tomorrow 3 to 4 PM",
    ])
    func aTimeThatSaysMoreThanWhenIsLeftToClaude(_ said: String) {
        #expect(grammar.parse(said, context: TessContext(now: now, calendar: calendar)) == nil, "\(said)")
    }

    @Test(arguments: ["I'm at the dentist Friday 3 PM", "I'm at the dentist Friday at 3 p.m."])
    func whereHeWillBeAtATimeIsAnAppointment(_ said: String) throws {
        let found = try #require(read(said))
        #expect(found.title == "I'm at the dentist")
        #expect(try calendar.component(.hour, from: #require(found.at)) == 15)
    }

    @Test(arguments: ["book room 3-4 tomorrow 2 PM", "call 555-0123 tomorrow 2 PM", "read pages 10-12 tomorrow 2 PM"])
    func aDashBetweenOtherNumbersIsNoRange(_ said: String) throws {
        #expect(try calendar.component(.hour, from: #require(read(said)?.at)) == 14)
    }

    @Test func aReminderKeepsMorningAndTheWholeTitle() throws {
        let found = try #require(read("remind me at 7 AM to take out the bins"))
        #expect(found.title == "Take out the bins")
        #expect(try calendar.component(.hour, from: #require(found.at)) == 7)
    }
}
