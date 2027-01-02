import Foundation
@testable import Tessera
import TesseraCore
import TesseraTess
import Testing

/// UndoSlot ruling: UNDO is a flat 10 s under VoiceOver; otherwise a line keeps its own time.
@MainActor
struct UndoHoldTests {
    @Test func voiceOverStretchesAnyUndoToTen() {
        #expect(TessVoice.hold(undo: true, holds: .seconds(4), voiceOver: true) == .seconds(10))
        #expect(TessVoice.hold(undo: true, voiceOver: true) == .seconds(10))
    }

    @Test func withoutVoiceOverALineKeepsItsTime() {
        #expect(TessVoice.hold(undo: true, holds: .seconds(4), voiceOver: false) == .seconds(4))
        #expect(TessVoice.hold(undo: true, voiceOver: false) == .seconds(10))
        #expect(TessVoice.hold(undo: false, voiceOver: false) == .seconds(4))
    }

    @Test func aPlainLineIsNeverStretched() {
        #expect(TessVoice.hold(undo: false, voiceOver: true) == .seconds(4))
        #expect(TessVoice.hold(undo: false, holds: .seconds(6), voiceOver: true) == .seconds(6))
    }
}

/// The line with Undo is one thing said once: Home and the rooms draw the same note, and either one takes it back.
@Suite(.serialized) @MainActor
struct TessLineUndoTests {
    @Test func undoTakesTheChangeBackAndSaysSo() throws {
        let model = made()
        let voice = TessVoice()
        let record = try model.engine.perform(CreateTask(title: "Stretch"), by: .user).record
        voice.say("Stretch, added", undo: record)
        let note = try #require(voice.note)
        #expect(note.canUndo)
        voice.undo(note, in: model, reduceMotion: true)
        #expect(record.state == .undone)
        #expect(voice.note?.text == "Stretch, taken back")
        #expect(voice.note?.canUndo == false)
    }

    @Test func aTakeBackThatSaysNothingLeavesNoLine() throws {
        let model = made()
        let voice = TessVoice()
        var ran = 0
        voice.say("Milk, later", takeBack: { ran += 1 })
        try voice.undo(#require(voice.note), in: model, reduceMotion: true)
        #expect(ran == 1)
        #expect(voice.note == nil)
    }

    /// "It's paid" said twice: the second line has nothing to take back and must not end the first one's Undo.
    @Test func aLineWithNothingToTakeBackNeverEndsAnUndo() throws {
        let voice = TessVoice()
        var ran = 0
        voice.say("Rent, paid", takeBack: { ran += 1 })
        voice.say("January is already paid")
        voice.say("Nothing is owed there now")
        #expect(voice.note?.text == "Nothing is owed there now")
        #expect(voice.waiting?.note.text == "Rent, paid")
        voice.letGo()
        #expect(voice.note?.text == "Rent, paid" && voice.note?.canUndo == true && voice.waiting == nil)
        try voice.undo(#require(voice.note), in: made(), reduceMotion: true)
        #expect(ran == 1 && voice.note == nil && voice.waiting == nil)
    }

    /// The same as it goes in a room: said to her open surface, answered as she closes, and the Undo comes back after.
    @Test func aSecondAnswerStandsWholeAndThenTheUndoIsBack() async throws {
        let model = made()
        let voice = TessVoice()
        let record = try model.engine.perform(CreateTask(title: "Rent"), by: .tess, pending: true).record
        voice.say("Rent, paid", taking: [record], in: model, isHers: true)
        voice.isCovered(true)
        voice.moveOn()
        #expect(voice.note?.text == "Rent, paid")
        voice.say("Already paid today", holds: .milliseconds(150), isHers: true)
        voice.isCovered(false)
        #expect(voice.note?.text == "Already paid today" && voice.note?.canUndo == false)
        while voice.note?.text == "Already paid today" {
            try await Task.sleep(for: .milliseconds(20))
        }
        let back = try #require(voice.note)
        #expect(back.text == "Rent, paid" && back.canUndo)
        voice.undo(back, in: model, reduceMotion: true)
        #expect(record.state == .undone && voice.note?.text == "Rent, taken back" && voice.waiting == nil)
    }

    /// A capture dropped some other way (its ghost swiped off) leaves no Undo under its line.
    @Test func anUndoGoesWithTheChangeItTakesBack() throws {
        let model = made()
        let voice = TessVoice()
        let record = try model.engine.perform(CreateTask(title: "Milk"), by: .tess, pending: true).record
        voice.say("Milk, added", taking: [record], in: model)
        _ = try model.engine.discard(record)
        #expect(voice.note?.canUndo == false)
        voice.say("I'm here", isHers: true)
        #expect(voice.waiting == nil)
        voice.moveOn(onlyHers: true)
        #expect(voice.note == nil)
    }

    /// The Undo doesn't run out while Tess is open over it.
    @Test func anUndoHeCannotSeeKeepsItsTime() async throws {
        let voice = TessVoice()
        voice.say("Milk, later", holds: .milliseconds(200), takeBack: {})
        voice.isCovered(true)
        try await Task.sleep(for: .milliseconds(500))
        #expect(voice.note?.text == "Milk, later")
        voice.isCovered(false)
        while voice.note != nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(voice.waiting == nil)
    }

    /// Typed or said, "undo" is the tap on the Undo that stands, or on the one that waits under her answer.
    @Test func undoSaidTakesBackTheLineThatStandsOrWaits() throws {
        let model = made()
        let voice = TessVoice()
        for waits in [false, true] {
            let record = try model.engine.perform(CreateTask(title: "Rent"), by: .tess).record
            voice.say("Rent, paid", taking: [record], in: model)
            if waits {
                voice.say("Already paid today", isHers: true)
            }
            let done = model.takeBackSaid(voice: voice)
            #expect(done.line == "Rent, taken back" && done.isBack && record.state == .undone)
            #expect(voice.note?.text == done.line && voice.waiting == nil)
        }
    }

    /// Its line has gone: the last change goes back, then the one before it, then there is nothing.
    @Test func undoSaidLaterTakesBackTheLastChangeAndThenSaysThereIsNone() throws {
        let model = made()
        let voice = TessVoice()
        let first = try model.engine.perform(CreateTask(title: "Mail forms"), by: .user).record
        let second = try model.engine.perform(CreateTask(title: "Call the bank"), by: .user).record
        #expect(model.takeBackSaid(voice: voice).isBack && second.state == .undone && first.state == .committed)
        #expect(model.takeBackSaid(voice: voice).isBack && first.state == .undone)
        let last = model.takeBackSaid(voice: voice)
        #expect(last.line == "Nothing to undo" && !last.isBack)
    }

    /// One sentence that added two things: "undo" takes both, not half of it.
    @Test func undoSaidTakesBackAllOneSentenceDid() throws {
        let model = made()
        let records = try ["Eggs", "Milk"].map {
            try model.engine.perform(CreateTask(title: $0), by: .tess, pending: true).record
        }
        _ = model.land(TessCapture(records: records, line: "Eggs and milk, added", source: .grammar))
        let done = model.takeBackSaid(voice: TessVoice())
        #expect(done.line == "2 changes, taken back" && done.isBack)
        #expect(records.allSatisfy { $0.state == .undone })
    }

    /// The whole way his words take: nothing is kept of them.
    @Test func undoAskedOfTessKeepsNoNote() async {
        let model = made()
        TessVoice.shared.clear()
        let before = model.engine.history(limit: 50).count
        let answer = await model.asked("undo that")
        #expect(answer.line == "Nothing to undo" && !model.lastKeepsWords)
        #expect(model.engine.history(limit: 50).count == before && model.pendingCapture == nil)
    }

    @Test func overnightLinesAreSaidOnceWithTheirUndo() throws {
        let model = made()
        let voice = TessVoice()
        let record = try model.engine.perform(CreateTask(title: "Stretch"), by: .user).record
        model.processNotes = ["Push A, no sets, not saved"]
        model.processUndo = record
        voice.sayOvernight(in: model)
        #expect(voice.note?.text == "Push A, no sets, not saved")
        #expect(voice.note?.undo?.id == record.id)
        #expect(model.processNotes.isEmpty && model.processUndo == nil)
        voice.clear()
        voice.sayOvernight(in: model)
        #expect(voice.note == nil)
    }

    private func made() -> AppModel {
        let container = TesseraSchema.makeContainer(inMemory: true)
        // The first-launch rest day is already decided, so nothing stands to be undone.
        let defaults = UserDefaults.testSuite()
        defaults.set(true, forKey: "restWeekday.firstLaunchDecided")
        return AppModel(context: container.mainContext, launchDefaults: defaults)
    }
}
