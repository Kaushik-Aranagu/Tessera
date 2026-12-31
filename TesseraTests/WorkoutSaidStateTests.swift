import Foundation
@testable import Tessera
import TesseraCore
import Testing

/// What the full-screen workout does with what he says (sheet 413), with no views and no store.
@Suite("Workout mode: what he says")
struct WorkoutSaidStateTests {
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func planned(_ weight: Double, _ reps: Int, _ count: Int) -> [WorkoutModeState.PlannedSet] {
        (0 ..< count).map { _ in .init(weight: weight, reps: reps) }
    }

    private func state() -> WorkoutModeState {
        WorkoutModeState(title: "Push A", unit: .kilograms, startedAt: start, lifts: [
            .init(id: "bench", name: "Bench press", restSeconds: 150, sets: planned(80, 8, 3)),
            .init(id: "press", name: "Overhead press", restSeconds: 120, sets: planned(40, 8, 2)),
        ])
    }

    private func question(_ options: [(Double, Int)] = [(80, 8)], at: Date) -> WorkoutModeState.Question {
        .init(options: options.map { .init(weight: $0.0, reps: $0.1) }, heard: "848", at: at)
    }

    @Test func theRestStartsWhenHeStoppedTalking() {
        var state = state()
        let said = start.addingTimeInterval(100)
        let result1 = state.logSaid(weight: 85, reps: nil, restFrom: said, at: said.addingTimeInterval(0.7))
        #expect(result1)
        #expect(state.phase == .rest(endsAt: said.addingTimeInterval(150), total: 150, lift: 0))
        #expect(state.lifts[0].sets[0].done?.weight == 85 && state.lifts[0].sets[0].done?.reps == 8)
        // The next sets follow the weight, as they do when he drags it and as the engine opens them.
        #expect(state.lifts[0].sets.map(\.weight) == [85, 85, 85])
    }

    @Test func undoPutsHimBackWithHisNumbers() {
        var state = state()
        state.logSaid(weight: 85, reps: 6, restFrom: start, at: start)
        let result2 = state.undo(at: start.addingTimeInterval(5))
        #expect(result2)
        #expect(state.phase == .set && state.currentSet == .init(weight: 85, reps: 6))
    }

    @Test func undoTakesHowItFeltToo() {
        var state = state()
        state.logSaid(weight: nil, reps: nil, restFrom: start, at: start)
        state.apply(felt: .hard)
        #expect(state.lifts[0].sets[1].weight == 77.5)
        state.undo(at: start.addingTimeInterval(5))
        #expect(state.lifts[0].sets.map(\.weight) == [80, 80, 80])
    }

    @Test func aQuestionRestsAtOnceAndSavesNothing() {
        var state = state()
        state.ask(question(at: start))
        #expect(state.phase == .rest(endsAt: start.addingTimeInterval(150), total: 150, lift: 0))
        #expect(state.setsDone == 0 && state.question?.lead == "I heard 848, was it")
        #expect(!state.canUndo(at: start))
        // How a set felt is about a saved one.
        let result3 = state.apply(felt: .easy)
        #expect(result3 == nil)
    }

    @Test func yesSavesItAndTheTimeDoesNotMove() throws {
        var state = state()
        state.ask(question([(80, 6)], at: start))
        let before = state.phase
        let option = try #require(state.question?.options.first)
        let result4 = state.answer(option, at: start.addingTimeInterval(40))
        #expect(result4)
        #expect(state.phase == before && state.question == nil && state.unsaved == nil)
        #expect(state.lifts[0].sets[0].done?.reps == 6 && state.setsDone == 1)
        #expect(state.saidTarget.map { [$0.lift, $0.set] } == [0, 1])
        let result5 = state.undo(at: start.addingTimeInterval(45))
        #expect(result5)
        #expect(state.phase == .set && state.setsDone == 0)
    }

    @Test func noKeepsTheRestAndTheNextSetHeSaysTakesItsPlace() {
        var state = state()
        state.ask(question(at: start))
        state.dropQuestion()
        #expect(state.unsaved == .init(lift: 0, set: 0) && state.isResting)
        state.logSaid(weight: 85, reps: 8, restFrom: start.addingTimeInterval(8), at: start.addingTimeInterval(9))
        #expect(state.phase == .rest(endsAt: start.addingTimeInterval(150), total: 150, lift: 0))
        #expect(state.lifts[0].sets[0].done?.weight == 85)
    }

    @Test func anUnansweredQuestionWaitsOnItsSet() {
        var state = state()
        state.ask(question([(82.5, 6)], at: start))
        state.tick(at: start.addingTimeInterval(151))
        #expect(state.phase == .set && state.focus == 0 && state.setsDone == 0)
        #expect(state.currentSet == .init(weight: 82.5, reps: 6))
        #expect(state.unsavedNote == "Heard 82.5 for 6, not saved yet")
        state.logSet(at: start.addingTimeInterval(160))
        #expect(state.unsavedNote == nil && state.lifts[0].sets[0].done?.weight == 82.5)
    }

    @Test func aSetSaidInARestIsTheNextOne() {
        var state = state()
        state.logSet(at: start)
        let said = start.addingTimeInterval(60)
        state.logSaid(weight: nil, reps: 7, restFrom: said, at: said)
        #expect(state.setsDone == 2 && state.lifts[0].sets[1].done?.reps == 7)
        #expect(state.phase == .rest(endsAt: said.addingTimeInterval(150), total: 150, lift: 0))
    }

    @Test func aQuestionAboutTheNextSetLeavesTheRestAlone() {
        var state = state()
        state.logSet(at: start)
        let before = state.phase
        state.ask(question(at: start.addingTimeInterval(60)))
        #expect(state.phase == before && state.unsaved == nil)
        state.endRest(at: start.addingTimeInterval(70))
        #expect(state.unsavedNote != nil && state.setsDone == 1 && state.current.nextIndex == 1)
    }

    @Test func theLastSetAskedAboutIsNotLost() {
        var state = state()
        state.skipLift(id: "press")
        state.logSet(at: start)
        state.endRest(at: start)
        state.logSet(at: start)
        state.endRest(at: start)
        state.ask(question(at: start))
        #expect(!state.isDone)
        state.logSaid(weight: 80, reps: 8, restFrom: start, at: start)
        #expect(state.isDone)
    }

    @Test func theNextSetIsStruckAndPutBack() {
        var state = state()
        state.logSet(at: start)
        let before = state
        let result6 = state.setNext(weight: 85, reps: nil)
        #expect(result6)
        #expect(state.restNextChange.map { [$0.old, $0.new] } == [80, 85])
        let result7 = state.setNext(weight: 85, reps: nil)
        #expect(!result7)
        // How it felt is measured from what he asked for.
        state.apply(felt: .easy)
        #expect(state.lifts[0].sets[1].weight == 87.5)
        state.putBack(before)
        #expect(state == before)
    }

    @Test func theRestGrowsAndShrinksButNeverBelowNothing() {
        var state = state()
        state.logSet(at: start)
        let before = state
        state.rest(at: start.addingTimeInterval(10), extendBy: 30)
        #expect(state.restRemaining(at: start) == 180)
        state.putBack(before)
        #expect(state.restRemaining(at: start) == 150)
        state.rest(at: start.addingTimeInterval(130), extendBy: -30)
        #expect(state.phase == .set)
    }

    @Test func aSkippedSetAndLiftComeBack() {
        var state = state()
        let before = state
        let result8 = state.skipSet()
        #expect(result8 == "bench")
        #expect(state.current.setsLeft == 2 && state.current.skippedSets == 1)
        state.putBack(before)
        #expect(state == before)
        let result9 = state.skipLift(id: "bench")
        #expect(result9 == 3)
        #expect(state.lifts[0].isSkipped && state.focus == 1)
        // Leaving out the rest as well would end the workout: she asks about that first.
        let result10 = state.skipLift(id: "press")
        #expect(result10 == 0)
        state.putBack(before)
        #expect(state == before)
    }

    @Test func aHeardSetKeepsItsNoteWhenASkipIsUndone() {
        var state = state()
        state.ask(question(at: start))
        state.endRest(at: start.addingTimeInterval(20))
        let before = state
        #expect(before.unsavedNote != nil)
        state.skipSet()
        #expect(state.unsavedNote == nil)
        state.putBack(before)
        #expect(state == before)
    }

    @Test func lastTimeFitsOneLine() {
        typealias Past = WorkoutModeState.LiftHistory.Set
        #expect(WorkoutModeState.lastTimeWords([]) == "First time with this lift")
        #expect(WorkoutModeState.lastTimeWords([Past(weight: 80, reps: 8), Past(weight: 80, reps: 8),
                                                Past(weight: 80, reps: 7)])
                == "Last time 80 \u{00D7} 8, 2 sets, 80 \u{00D7} 7")
        let many = (1 ... 9).map { Past(weight: 100 + Double($0) * 2.5, reps: 8) }
        #expect(WorkoutModeState.lastTimeWords(many).count < 40)
    }

    @Test func nothingOnABoardOverlaps() {
        for (board, spots) in WorkoutSpots.boards {
            for first in spots.indices {
                #expect(CGRect(origin: .zero, size: WorkoutSpots.screen).contains(spots[first]), "\(board) \(first)")
                for second in spots.indices where second > first {
                    let shared = spots[first].intersection(spots[second])
                    #expect(shared.isNull || shared.width < 0.5 || shared.height < 0.5,
                            "\(board): \(spots[first]) and \(spots[second])")
                }
            }
        }
    }
}
