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
}
