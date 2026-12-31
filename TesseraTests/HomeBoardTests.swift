import Foundation
import SwiftUI
@testable import Tessera
@testable import TesseraCore
import Testing

@MainActor
struct HomeBoardTests {
    private func line(_ text: String) -> BoardLine {
        BoardLine(segments: [DepartureSegment(text: text, kind: .plain)], target: .today)
    }

    @Test func aLineFitsItsRowAtTwentyFourLetters() {
        #expect(HomeBoard.fits(line("Push day at 6:30 pm")))
        #expect(!HomeBoard.fits(line("Free 2 hr 19 min, then Stretch & mobility")))
    }

    private func shown(_ text: String, key: String, width: CGFloat) -> String {
        let clause = HomeSentence.Clause(app: .training, sentence: LandingSentence(text: text, key: key),
                                         opens: .app(.training))
        let line = HomeBoard.notices(from: [HomeNotice(clause: clause, time: nil, target: .room(.training))],
                                     width: width)[0]
        #expect(HomeBoard.fits(line, width: width))
        return line.segments.map(\.text).joined(separator: " ")
    }

    @Test func aNameIsShownWholeOrNotAtAll() {
        // Wider than "Workout at 6:30 pm" in the real faces and in the estimate a host without them uses.
        let key = "Shoulders & upper back", text = "\(key) at 6:30 pm"
        #expect(shown(text, key: key, width: 600).hasPrefix("\(key) at 6:30"))
        func measure(_ word: String) -> CGFloat {
            CellMetrics.lineWidth([DepartureSegment(text: word, kind: .app(.training))])
        }
        #expect(shown(text, key: key, width: measure(key) + 1) == key)
        #expect(shown(text, key: key, width: measure(key) - 1).hasPrefix("Workout at"))
        #expect(shown(text, key: key, width: measure("Workout") + 1) == "Workout")
    }

    @Test func theFirstDrawFitsTheNarrowestBoardSoNothingClips() {
        _ = shown(
            "Chest and arms at 6:25 pm, bench press first",
            key: "Chest and arms",
            width: HomeBoard.firstDrawWidth
        )
    }

    @Test func aCutNeverEndsOnAStopWord() {
        #expect(HomeBoard.endsOnStopWord("Stretch &") && HomeBoard.endsOnStopWord("Chest and,"))
        #expect(TodayRoomView.forms(of: "Stretch & mobility") == ["Stretch & mobility", "Stretch"])
        #expect(TodayRoomView.forms(of: "Lunch with Sam")
            .allSatisfy { $0 == "Lunch with Sam" || !HomeBoard.endsOnStopWord($0) })
    }

    @Test func theBoardAlwaysHasThreeRowsAndTheRotationWraps() {
        let notices = [line("One"), line("Two"), line("Three")]
        let date = HomeBoard.date(now: Date())
        for rotation in 0 ..< 5 {
            let board = HomeBoard.lines(date: date, notices: notices, rotation: rotation, moment: nil)
            #expect(board.count == 3)
            #expect(board[1] == notices[rotation % 3] && board[2] == notices[(rotation + 1) % 3])
        }
        #expect(HomeBoard.lines(date: date, notices: [], rotation: 0, moment: nil).count == 3)
    }

    /// The page caps type at AX1, so the one-thing cut at AX1 and AX3 is the same, and a larger size never cuts less.
    @Test func oneThingCutStopsGrowingAtAX1() {
        let line = "Bench best 205 lb, 3 weeks ago with a long tail"
        let ax1 = HomeOneThing.cut(line, width: 262, typeSize: .accessibility1)
        #expect(HomeOneThing.cut(line, width: 262, typeSize: .accessibility3) == ax1)
        #expect(HomeOneThing.cut(line, width: 262, typeSize: .accessibility5) == ax1)
        let large = HomeOneThing.cut(line, width: 262, typeSize: .large)
        #expect(large.count >= ax1.count)
    }

    /// No overlap: the Big word's line always fits its 64 pt slot, at every text size.
    @Test func bigWordFitsItsSlotAtEverySize() {
        let sizes: [DynamicTypeSize] = [.xSmall, .large, .xxxLarge, .accessibility1, .accessibility3, .accessibility5]
        for typeSize in sizes {
            let size = HomeOneThing.bigSize(typeSize)
            #expect(HomeOneThing.bigLineHeight(size) <= HomeOneThing.bigSlot)
            #expect(size >= 30)
        }
    }

    /// Kaushik, Oct 26: no full stop on a shown line, and the board must not get one to flip.
    @Test func boardSegmentsCarryNoFullStop() {
        let segments = [DepartureSegment(text: "Pasta", kind: .plain), DepartureSegment(text: "tonight.", kind: .plain),
                        DepartureSegment(text: "Dr. Lin at 2.5 km.", kind: .plain)]
        let shown = HomeBoard.unstopped(segments).map(\.text)
        #expect(shown == ["Pasta", "tonight", "Dr. Lin at 2.5 km"])
    }
}
