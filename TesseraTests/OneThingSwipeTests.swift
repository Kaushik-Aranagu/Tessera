import CoreGraphics
@testable import Tessera
import TesseraCore
import Testing

struct OneThingSwipeTests {
    @Test func theOldCardIsTheOneThatLeaves() throws {
        // Next (left): card 1 leaves, card 2 comes in; the widget is never left holding nothing.
        let next = try #require(OneThingSwipe.step(index: 1, count: 4, dx: -80))
        #expect(next.leaving == 1)
        #expect(next.entering == 2)
        let previous = try #require(OneThingSwipe.step(index: 1, count: 4, dx: 80))
        #expect(previous.leaving == 1)
        #expect(previous.entering == 0)
    }

    @Test func theWidgetIsNeverEmptyAcrossManySwipes() {
        var index = 0
        let count = 3
        for swipe in 0 ..< 20 {
            let dx: CGFloat = swipe.isMultiple(of: 3) ? 90 : -90
            guard let step = OneThingSwipe.step(index: index, count: count, dx: dx) else { continue }
            #expect(step.leaving == index)
            #expect(step.entering != step.leaving)
            #expect((0 ..< count).contains(step.entering))
            index = step.entering
        }
    }

    @Test func wrapsAndIgnoresTwitches() throws {
        let wrapNext = try #require(OneThingSwipe.step(index: 2, count: 3, dx: -60))
        #expect(wrapNext.entering == 0)
        let wrapBack = try #require(OneThingSwipe.step(index: 0, count: 3, dx: 60))
        #expect(wrapBack.entering == 2)
        #expect(OneThingSwipe.step(index: 0, count: 3, dx: -30) == nil)
        #expect(OneThingSwipe.step(index: 0, count: 1, dx: -90) == nil)
    }

    @Test func upIsMoreTimeAndTheEndsHold() {
        let start = TimeSlide.start
        #expect(FreeTime.steps[TimeSlide.index(from: start, travel: 0)] == 10)
        #expect(FreeTime.steps[TimeSlide.index(from: start, travel: -26)] == 15)
        #expect(FreeTime.steps[TimeSlide.index(from: start, travel: -52)] == 30)
        #expect(FreeTime.steps[TimeSlide.index(from: start, travel: 26)] == 5)
        #expect(FreeTime.steps[TimeSlide.index(from: start, travel: 900)] == 5)
        #expect(FreeTime.steps[TimeSlide.index(from: start, travel: -900)] == 60)
    }

    @MainActor @Test func aMiddleLineTooLongForItsPlaceNeverEndsOnThen() {
        #expect(HomeOneThing.midForms("Push A, then Stretch") == ["Push A, then Stretch", "Push A and one more"])
        #expect(HomeOneThing.midForms("Then Stretch, then Tidy") == ["Then Stretch, then Tidy", "Then two more"])
    }

    @Test func theTimeIsTheBigWordUntilHisFingerHasLifted() {
        let rest = FreeTime(minutes: 5, first: nil, big: "Rest", mid: "Nothing that short is waiting", small: "",
                            names: "Rest")
        let sliding = HomeThing(rest, sliding: .less), still = HomeThing(rest, sliding: nil)
        #expect(sliding.big == "5" && sliding.unit == "min" && sliding.header == "If you have" && sliding.mid == "Rest")
        #expect(still.big == "Rest" && still.unit == nil && still.header == "In 5 min")
        #expect(sliding.taskID == nil && still.taskID == nil && sliding.look != still.look)
    }
}
