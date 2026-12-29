import CoreGraphics
@testable import Tessera
import TesseraCore
import TesseraTess
import Testing

/// "848" heard for "80 for 8" in a workout: she asks, and his tap is what saves the set.
@Suite(.serialized) @MainActor
struct HeardSetTapTests {
    @Test func aTapSavesTheSetAndUndoTakesItBack() async throws {
        let container = TesseraSchema.makeContainer(inMemory: true)
        let model = AppModel(context: container.mainContext, launchDefaults: .testSuite())
        HeardSetWalk.lift(model)
        let entry = try #require(model.session?.currentEntry)
        #expect(entry.orderedChildren.count == 1)
        #expect(await model.ask("848") == "80 for 8?")
        let ask = try #require(model.pendingHeardSet)
        #expect(entry.orderedChildren.count == 1, "nothing is saved by a guess")

        #expect(try !model.answer(#require(ask.options.first)).isEmpty)
        #expect(model.pendingHeardSet == nil)
        let made = model.newestCapture
        #expect(made.count == 1)
        model.commitCapture()
        #expect(entry.orderedChildren.count == 2)
        #expect(model.newestCapture.map(\.id) == made.map(\.id), "the same change once it is kept")

        let voice = Tessera.TessVoice()
        voice.say("Set 2 logged", taking: made, in: model)
        try voice.undo(#require(voice.note), in: model, reduceMotion: true)
        #expect(entry.orderedChildren.count { !$0.isDeleted } == 1)
        #expect(voice.note?.text.lowercased().hasSuffix("taken back") == true)
    }

    @Test func aNoSavesNothingAndEndsTheQuestion() async throws {
        let container = TesseraSchema.makeContainer(inMemory: true)
        let model = AppModel(context: container.mainContext, launchDefaults: .testSuite())
        HeardSetWalk.lift(model)
        let entry = try #require(model.session?.currentEntry)
        #expect(await model.ask("848") == "80 for 8?")
        let ask = try #require(model.pendingHeardSet)
        #expect(!model.decline(ask).isEmpty)
        #expect(model.pendingHeardSet == nil)
        #expect(entry.orderedChildren.count == 1)
        #expect(model.pendingCapture == nil)
        #expect(model.decline(ask).isEmpty, "a second tap says nothing")
    }

    @Test(arguments: [
        ("80 for 8?", ["80 for 8"], "", ["80 for 8"]),
        ("Romanian Deadlift 80 for 8?", ["80 for 8"], "Romanian Deadlift", ["80 for 8"]),
        ("20 for 12, or 24 for 12?", ["20 for 12", "24 for 12"], "", ["20 for 12", "24 for 12"]),
        ("Bench 175 lb for 8?", ["175 for 8"], "Bench", ["175 lb for 8"]),
    ])
    func theQuestionIsCutIntoItsSets(line: String, options: [String], lead: String, sets: [String]) {
        let parts = HeardSetWords.parts(of: line, options: options)
        #expect(parts.lead == lead)
        #expect(parts.sets == sets)
    }

    @Test func aShortQuestionLeavesTheActionWord() {
        let verb = CGRect(x: 24, y: 786, width: 60, height: 32)
        let touch = HeardSetWords.touch.height
        #expect(touch >= 44 && touch <= FootWordsSpot.ceiling)
        #expect(!HeardSetWords.movesActionWord(CGRect(x: 180, y: 780, width: 125, height: touch), verb: verb))
        #expect(HeardSetWords.movesActionWord(CGRect(x: 90, y: 780, width: 215, height: touch), verb: verb))
        #expect(HeardSetWords.movesActionWord(CGRect(x: 180, y: 720, width: 125, height: 2 * touch), verb: verb))
        #expect(!HeardSetWords.movesActionWord(CGRect(x: 90, y: 780, width: 215, height: touch), verb: nil))
    }
}

/// Tess's layer on Home: her words never sink onto her, whatever the keyboard does.
@MainActor
struct TessSheetFootTests {
    @Test(arguments: [0, 34, 120, 205, 260, 336] as [CGFloat])
    func theWordsStayClearOfHer(keyboard: CGFloat) {
        let foot = keyboard + TessConversationLayer.foot(keyboard: keyboard)
        #expect(foot >= 206)
        #expect(foot >= keyboard + 16)
    }
}
