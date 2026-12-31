import CoreGraphics
import SwiftUI
@testable import Tessera
import Testing

/// Nothing in a room stays under Tess's words, and the action word works through a one-line Undo (Design, Dec 29).
@MainActor
struct TessLineRoomTests {
    private static let sizes: [DynamicTypeSize] = [.xSmall, .large, .xxxLarge, .accessibility2, .accessibility5]
    /// "Start" on the design frame, and the foot of Tess's touch box.
    private let verb = CGRect(x: 24, y: 786, width: 60, height: 32)
    private let foot: CGFloat = 838

    @Test(arguments: [64, 88, 120, 200, 420] as [CGFloat]) func nothingStaysUnderALongAnswer(height: CGFloat) {
        let line = CGRect(x: 24, y: foot - height, width: 282, height: height)
        for layout in [LayoutKind.landing, .door] {
            for size in Self.sizes {
                for place in Place.allCases where place != .tess && place != .page {
                    let rect = ShellLayout.screenRect(place, in: layout, scale: 1, typeSize: size)
                    let aside = TessLineRoom.stepsAside(place, rect: rect, line: line, movesActionWord: true)
                    #expect(aside || !rect.intersects(line), "\(place) stays under her words at \(size)")
                }
            }
        }
    }

    @Test func aOneLineUndoLeavesTheRoomAlone() {
        let spot = FootWordsSpot.choose(widths: [160], undo: true, beside: 210, row: 284, height: 32)
        #expect(spot == .beside(form: 0))
        let bottom = foot + spot.drop(verb: verb, foot: foot, height: 32, undo: true)
        let height = 32 + FootWordsSpot.undoHeight - FootWordsSpot.tuck
        let line = CGRect(x: 146, y: bottom - height, width: 160, height: height)
        #expect(line.minY == verb.minY, "level with the action word")
        #expect(line.minY >= 780)
        #expect(line.minX - verb.maxX >= FootWordsSpot.clear)
        for place in Place.allCases where ShellLayout.exists(place, in: .door) {
            let rect = ShellLayout.screenRect(place, in: .door, scale: 1, typeSize: .large)
            #expect(!TessLineRoom.stepsAside(place, rect: rect, line: line, movesActionWord: false), "\(place) stays")
        }
        let page = ShellLayout.screenRect(.page, in: .door, scale: 1, typeSize: .large)
        #expect(page.maxY <= line.minY - TessLineRoom.gap + 0.5, "every row stays")
    }

    @Test func theSmallLineLeavesOnlyWhenTheTwoComeClose() {
        let line = CGRect(x: 146, y: 786, width: 160, height: 70)
        #expect(!LandingActionWord.givesWay(CGRect(x: 24, y: 818, width: 109, height: 18), to: line))
        #expect(LandingActionWord.givesWay(CGRect(x: 24, y: 818, width: 118, height: 18), to: line))
        #expect(!LandingActionWord.givesWay(CGRect(x: 24, y: 818, width: 118, height: 18), to: nil))
    }

    @Test func aLongNameIsShortenedNeverWhatHappened() {
        let forms = FootWordsSpot.forms("Protein bar and oat milk, done")
        #expect(forms.count > 1)
        #expect(forms.allSatisfy { $0.hasSuffix(", done") })
        #expect(FootWordsSpot.forms("Apartment renters insurance, added") == ["Apartment renters insurance, added"],
                "half a name is no name")
        #expect(forms == ["Protein bar and oat milk, done", "Protein bar, done"])
        #expect(FootWordsSpot.forms("Deck, bench 82.5 kg") == ["Deck, bench 82.5 kg"])
        #expect(FootWordsSpot.choose(widths: [260, 150], undo: true, beside: 200, row: 284, height: 32)
            == .beside(form: 1))
        #expect(FootWordsSpot.choose(widths: [260, 150], undo: false, beside: 200, row: 284, height: 32) == .long,
                "an answer is never shortened")
    }

    @Test func anUndoThatCannotStandBesideStandsAboveTheActionWord() {
        let spot = FootWordsSpot.choose(widths: [240], undo: true, beside: 120, row: 284, height: 48)
        #expect(spot == .above(form: 0))
        #expect(foot + spot.drop(verb: verb, foot: foot, height: 48, undo: true) < verb.minY)
        #expect(FootWordsSpot.choose(widths: [500], undo: true, beside: 120, row: 284, height: 32) == .long)
        #expect(FootWordsSpot.choose(widths: [100], undo: false, beside: 120, row: 284, height: 60)
            == .beside(form: 0))
    }

    @Test func theOldFootLeavesBeforeTheNewOneArrives() throws {
        for context in [MoveContext.state, .route] {
            let wait = try #require(ShellTiming.footArrival(PlaceStyle(move: .move, context: context)))
            #expect(wait >= 0.22, "the old word takes 0.22 s to leave")
        }
        #expect(ShellTiming.footArrival(PlaceStyle(move: .untouched, context: .route)) == nil)
        #expect(ShellTiming.footArrival(PlaceStyle(move: .enter, context: .state)) == nil, "nothing to wait for")
    }

    /// Every way from one page of a room to another, there and back: the foot goes through the same wait.
    @Test(arguments: DeckPageOverlapTests.doors) func theFootWaitsOnEveryPageThereAndBack(door: String) {
        let content = DeckRoomContent(facts: DeckRoomContentTests.facts())
        let landing = content.screen(for: .landing("deck"), state: RoomState())
        let page = content.screen(for: .door("deck", door), state: RoomState())
        let other = content.screen(for: .door("deck", door == "bests" ? "plan" : "bests"), state: RoomState())
        for (old, new) in [(landing, page), (page, landing), (page, other), (other, page)] {
            let style = ShellPlan(from: old, to: new).style(.actionWord)
            // The same foot on both pages swaps its words inside the action word, one after the other.
            #expect(style.move == .untouched || ShellTiming.footArrival(style) == ShellTiming.footArrive)
        }
    }

    @Test func anOldViewLeavingKeepsWhatTheNewOneSaid() {
        let places = FootPlaces()
        let old = UUID(), new = UUID()
        places.say(CGRect(x: 0, y: 700, width: 10, height: 10), movesActionWord: true, by: old)
        places.say(CGRect(x: 0, y: 790, width: 10, height: 10), movesActionWord: false, by: new)
        places.say(nil, movesActionWord: false, by: old)
        #expect(places.line?.minY == 790 && !places.movesActionWord)
        places.say(nil, movesActionWord: false, by: new)
        #expect(places.line == nil)
    }

    @Test func aLongLineStaysLongEnoughToRead() {
        #expect(TessVoice.reading("Logged") == nil)
        #expect(TessVoice.reading(Array(repeating: "word", count: 20).joined(separator: " ")) == .seconds(7))
        #expect(TessVoice.reading(Array(repeating: "word", count: 200).joined(separator: " ")) == .seconds(60))
        // A line with an Undo keeps its 10 s, however short it is to read.
        #expect(TessVoice.reading(Array(repeating: "word", count: 20).joined(separator: " "), undo: true) == nil)
    }

    @Test func aLongAnswerTakesWholeLinesAndStaysUnderTheCaption() {
        for (line, step) in [(26, 26), (28, 26), (36, 34)] as [(CGFloat, CGFloat)] {
            for undo in [false, true] {
                for above in [false, true] {
                    let tall = FootWordsSpot.tallest(line: line, step: step, undo: undo, above: above)
                    let lines = (tall - line) / step
                    #expect(lines >= 8 && abs(lines.rounded() - lines) < 0.01, "whole lines, and enough of them")
                    let bottom = above ? foot - BottomChrome.soulHeight : foot - (undo ? 38 : 0)
                    #expect(bottom - tall - TessLineRoom.gap >= 412, "the picture and its caption stay")
                }
            }
        }
    }

    @Test func onlyAReceiptIsInTheAppsOwnType() {
        #expect(FootWordsSpot.isReceipt("Deck, bench 82.5 kg", undo: true))
        #expect(FootWordsSpot.isReceipt("Deck, taken back", undo: false))
        #expect(FootWordsSpot.isReceipt("Deck, all but squat 1×5 at 100 kg taken back", undo: false))
        #expect(FootWordsSpot.isReceipt("Deck, zercher squat not done", undo: false))
        #expect(!FootWordsSpot.isReceipt("You have salmon and rice, so salmon bowls, about 25 minutes", undo: false))
    }

    @Test func aLongReceiptLooksLikeAShortOneAndHerAnswerDoesNot() {
        let line = "Deck, bench 82.5 kg next time, squat stays at 100 kg and rows go up to 70 kg"
        #expect(FootWordsSpot.isLongReceipt(line, undo: true, isHers: false))
        #expect(!FootWordsSpot.isLongReceipt(line, undo: true, isHers: true), "her own answer, with an Undo")
        #expect(!FootWordsSpot.isLongReceipt(line, undo: false, isHers: false))
    }

    @Test func herLongLinesStand23ApartAndNeverMoreThan34() {
        #expect(FootWordsSpot.space(natural: 20, wanted: 23) == 3)
        #expect(FootWordsSpot.space(natural: 31, wanted: 38) == 3)
        #expect(FootWordsSpot.space(natural: 36, wanted: 38) == 0, "never closer than the type asks for")
    }

    @Test func aWordStaysOnTheLineItCameOn() {
        let flow = TessFlow(spacing: 5, lineSpacing: 0)
        let words = [52.1, 61.7, 9.3, 88.9, 73.3, 40.7, 95.1, 30.3].map { CGSize(width: $0, height: 26) }
        var last: [CGPoint] = []
        for count in 1 ... words.count {
            let now = flow.arrange(width: 354, sizes: Array(words.prefix(count))).origins
            #expect(Array(now.dropLast()) == last, "a new word moves none of the ones before it")
            last = now
        }
    }

    @Test func aRolledLineStaysWhileHeRollsIt() async throws {
        let voice = TessVoice()
        voice.say("A long line", holds: .milliseconds(40))
        voice.rolls(true)
        try await Task.sleep(for: .milliseconds(150))
        #expect(voice.note != nil)
        voice.rolls(false)
        try await Task.sleep(for: .milliseconds(150))
        #expect(voice.note != nil, "it has its nine seconds after he stops")
        voice.clear()
        #expect(voice.note == nil)
    }

    @Test func theSpeakingTitleKeepsTheSizeItHadAtRest() {
        let natural = RoomVoice.width("Deck", points: 74)
        let points = RoomVoice.points("Deck", size: 74, fits: natural * 0.55)
        #expect(abs(RoomVoice.width("Deck", points: points) - natural * 0.55) < 1)
        #expect(RoomVoice.points("Deck", size: 40, fits: nil) == 40)
        #expect(RoomVoice.points("Deck", size: 40, fits: 500) == 40, "never larger than its size")
    }

    @Test func undoAloneStillFitsBesideTheActionWord() {
        let spot = FootWordsSpot.choose(widths: [FootWordsSpot.undoWidth], undo: true, beside: 120, row: 284,
                                        height: FootWordsSpot.foldedHeight)
        #expect(spot == .beside(form: 0))
    }
}
