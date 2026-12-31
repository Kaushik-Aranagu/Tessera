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

    @Test func atTheLargestTextItStandsOverTheActionWord() throws {
        let verb = CGRect(x: 24, y: 770, width: 170, height: 62)
        let wide = CGRect(x: 60, y: 780, width: 249, height: 52)
        let lift = try #require(HeardSetWords.lift(wide, verb: verb, foot: 838, isLargest: true))
        #expect(838 - lift <= verb.minY, "its foot is over the word's head")
        // Once it has moved it still belongs there, so it never jumps back and forth.
        #expect(HeardSetWords.lift(wide.offsetBy(dx: 0, dy: -lift), verb: verb, foot: 838, isLargest: true) == lift)
        #expect(HeardSetWords.lift(wide, verb: verb, foot: 838, isLargest: false) == nil)
        #expect(HeardSetWords.lift(CGRect(x: 220, y: 780, width: 89, height: 52), verb: verb, foot: 838,
                                   isLargest: true) == nil, "there is room beside it")
    }
}

/// The masthead a room answers in: a line is there whole or not at all.
struct MastheadRollTests {
    @Test(arguments: [(20, 26), (27, 34), (24, 31)] as [(CGFloat, CGFloat)], 1 ... 6)
    func noLineIsCut(sizes: (CGFloat, CGFloat), lines: Int) {
        let head = sizes.0 + 2, line = sizes.1
        let roll = MastheadRoll(tall: head + CGFloat(lines) * line, head: head, line: line, room: 78)
        for stop in roll.stops {
            let foot = stop + roll.shown(at: stop)
            // The top and the foot of what shows are both between two lines, or clear of the last one.
            let isTopWhole = stop == 0 || ((stop - head) / line).rounded() * line == stop - head
            let isFootWhole = foot >= roll
                .tall - 0.5 || abs(((foot - head) / line).rounded() * line - (foot - head)) < 0.5
            #expect(isTopWhole && isFootWhole, "\(stop) to \(foot) of \(roll.tall)")
        }
        #expect(roll.tall - roll.rest <= 78.5, "the newest line is in sight")
        #expect(roll.nearest(roll.rest) == roll.rest)
    }

    @Test func aShortAnswerKeepsHisLine() {
        let roll = MastheadRoll(tall: 74, head: 22, line: 26, room: 78)
        #expect(roll.rest == 0 && roll.shown(at: 0) == 78)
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
