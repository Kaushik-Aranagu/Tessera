import Foundation
@testable import Tessera
import TesseraCore
import Testing

/// The Deck's loaded bar (sheet 407): what a finger does to it, what gets saved and when, and that it comes to rest.
@MainActor
struct DeckBarTests {
    static let poundBar = stride(from: 45.0, through: 405, by: 5).map { weight in
        DeckBarLift.Load(weight: weight,
                         side: GreedyPlateMath().load(target: weight, bar: 45, inventory: .pounds).perSide)
    }

    static func bench(_ planned: Double = 185, last: Double? = 185, canChange: Bool = true) -> DeckBarLift {
        DeckBarLift(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                    exercise: UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!, name: "Bench", kind: .bar,
                    planned: planned, last: last, sets: 3, reps: 5, loads: poundBar,
                    unit: .pounds, canChange: canChange)
    }

    static let press = DeckBarLift(id: UUID(), exercise: UUID(), name: "Overhead press", kind: .bar, planned: 95,
                                   last: 90, sets: 3, reps: 6, loads: poundBar, unit: .pounds)
    static let pullUps = DeckBarLift(id: UUID(), exercise: UUID(), name: "Pull-ups", kind: .body, planned: nil,
                                     last: 0, sets: 3, reps: 8, unit: .pounds)

    static func bar(_ lifts: [DeckBarLift]) -> DeckBar {
        let bar = DeckBar()
        bar.show(DeckBarFacts(lifts: lifts), focus: nil)
        bar.arrive()
        settle(bar)
        return bar
    }

    /// Runs it to rest; how many frames that took.
    @discardableResult
    static func settle(_ bar: DeckBar) -> Int {
        for frame in 1 ... 1200 where bar.step(1.0 / 60, calm: false) == .still {
            return frame
        }
        return 1200
    }

    /// A finger from the middle of the slot, 4 pt at a time, slowly enough to stay exact.
    static func drag(_ bar: DeckBar, x: CGFloat = 0, y: CGFloat = 0, lift: Bool = true) {
        let from = CGPoint(x: 177, y: 90)
        bar.down(from)
        let steps = max(Int(max(abs(x), abs(y)) / 4), 1)
        for step in 1 ... steps {
            let part = CGFloat(step) / CGFloat(steps)
            bar.move(CGPoint(x: from.x + x * part, y: from.y + y * part), at: Double(step) * 0.05)
        }
        if lift {
            bar.up(tapped: false)
        }
    }

    @Test func platesASide() {
        let loads = Self.poundBar
        #expect(loads.first == DeckBarLift.Load(weight: 45, side: []))
        #expect(loads.first { $0.weight == 185 }?.side == [45, 25])
        #expect(loads.first { $0.weight == 190 }?.side == [45, 25, 2.5])
        #expect(loads.last == DeckBarLift.Load(weight: 405, side: [45, 45, 45, 45]))
        #expect(DeckBarWords.side([45, 25]) == "45, 25 a side")
        #expect(DeckBarWords.side([45, 45, 2.5]) == "2 x 45, 2.5 a side")
        #expect(DeckBarWords.side([]) == "just the bar")
    }

    @Test func upMakesItHeavierOneWeightAtATime() {
        let bar = Self.bar([Self.bench()])
        #expect(bar.line == nil)
        // The first 12 pt decide the way; two weights are 32 pt more.
        Self.drag(bar, y: -44, lift: false)
        #expect(bar.weight(of: Self.bench()) == 195)
        #expect(bar.line == "10 lb more than last time")
        bar.up(tapped: false)
        #expect(bar.plates.filter { !$0.isGone }.map(\.size) == [45, 25, 5])
    }

    @Test func aSmallTouchChangesNothing() throws {
        let bar = Self.bar([Self.bench(176.5)])
        #expect(try bar.weight(of: #require(bar.lift)) == 176.5)
        #expect(try DeckBarWords
            .under(#require(bar.lift), weight: 176.5, load: bar.load(of: #require(bar.lift))) ==
            "175 on the bar")
        Self.drag(bar, y: -20)
        #expect(try bar.weight(of: #require(bar.lift)) == 176.5)
        #expect(bar.line == nil)
    }

    @Test func itSavesOnceAndOnlyAtRest() async {
        let bar = Self.bar([Self.bench()])
        var saved: [Double] = []
        bar.save = { _, weight in
            saved.append(weight)
            return true
        }
        Self.drag(bar, y: -28)
        #expect(saved.isEmpty)
        for _ in 0 ..< 10 {
            _ = bar.step(1.0 / 60, calm: false)
        }
        #expect(saved.isEmpty, "never while it moves")
        #expect(Self.settle(bar) < 400)
        // It saves just after; a busy Mac can take a while to get there.
        let end = ContinuousClock.now + .seconds(10)
        while saved.isEmpty, ContinuousClock.now < end {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(saved == [190])
        bar.flush()
        #expect(saved == [190])
    }

    @Test func startSavesWhatHeJustPicked() {
        let bar = Self.bar([Self.bench()])
        var saved: [Double] = []
        bar.save = { _, weight in
            saved.append(weight)
            return true
        }
        Self.drag(bar, y: 28)
        bar.flush()
        #expect(saved == [180])
        #expect(bar.line == "5 lb less than last time")
    }

    @Test func backWhereItWasSavesNothing() {
        let bar = Self.bar([Self.bench()])
        var saved = 0
        bar.save = { _, _ in
            saved += 1
            return true
        }
        Self.drag(bar, y: -28)
        Self.drag(bar, y: 28)
        bar.flush()
        #expect(bar.weight(of: Self.bench()) == 185)
        #expect(saved == 0)
    }

    @Test func aFailedSaveGoesBack() {
        let bar = Self.bar([Self.bench()])
        bar.save = { _, _ in false }
        Self.drag(bar, y: -28)
        bar.flush()
        #expect(bar.weight(of: Self.bench()) == 185)
        Self.settle(bar)
        #expect(bar.plates.map(\.size) == [45, 25])
    }

    @Test func savedFactsKeepTheBarStillAndUndoTakesItBack() throws {
        let bar = Self.bar([Self.bench()])
        bar.save = { _, _ in true }
        Self.drag(bar, y: -28)
        Self.settle(bar)
        bar.flush()
        bar.show(DeckBarFacts(lifts: [Self.bench(190)]), focus: nil)
        #expect(Self.settle(bar) == 1, "nothing moves when the room loads again")
        #expect(try bar.weight(of: #require(bar.lift)) == 190)
        #expect(bar.line == "5 lb more than last time")
        bar.show(DeckBarFacts(lifts: [Self.bench()]), focus: nil)
        #expect(bar.line == "Same as last time", "the caption goes back with the weight")
        #expect(Self.settle(bar) > 1)
        #expect(try bar.weight(of: #require(bar.lift)) == 185)
        #expect(bar.plates.map(\.size) == [45, 25])
    }

    @Test func acrossTurnsToTheNextLiftAndAround() {
        let bar = Self.bar([Self.bench(), Self.press, Self.pullUps])
        Self.drag(bar, x: -40)
        #expect(bar.lift?.name == "Bench", "short of 46 pt it springs back")
        Self.drag(bar, x: -60)
        #expect(bar.lift?.name == "Overhead press")
        #expect(bar.line == "5 lb more than last time")
        #expect(bar.slide.value > 0, "the next one comes from the right")
        Self.settle(bar)
        Self.drag(bar, x: 60)
        Self.drag(bar, x: 60)
        #expect(bar.lift?.name == "Pull-ups")
        #expect(bar.slide.value < 0, "around the end it still follows his finger")
        #expect(bar.weight(of: Self.pullUps) == 8)
        #expect(bar.line == nil)
    }

    @Test func aLiftsPageBringsItToTheBar() {
        let bar = Self.bar([Self.bench(), Self.press])
        let facts = DeckBarFacts(lifts: [Self.bench(), Self.press])
        bar.show(facts, focus: Self.press.exercise)
        #expect(bar.lift?.name == "Overhead press")
        // Turned away by hand, it stays: the same page never pulls it back.
        bar.turn(by: 1)
        bar.show(facts, focus: Self.press.exercise)
        #expect(bar.lift?.name == "Bench")
    }

    @Test func aWorkoutUnderWayOnlyBends() throws {
        let bar = Self.bar([Self.bench(canChange: false)])
        var saved = 0
        bar.save = { _, _ in
            saved += 1
            return true
        }
        Self.drag(bar, y: -80)
        #expect(try bar.weight(of: #require(bar.lift)) == 185)
        Self.settle(bar)
        bar.flush()
        #expect(saved == 0)
    }

    @Test func theEndsStop() throws {
        let bar = Self.bar([Self.bench(45)])
        Self.drag(bar, y: 120)
        #expect(try bar.weight(of: #require(bar.lift)) == 45)
        #expect(bar.cue.haptic == .bound)
        Self.drag(bar, y: -2000)
        #expect(try bar.weight(of: #require(bar.lift)) == 405)
    }

    @Test func reduceMotionIsStillAfterOneStep() {
        let bar = Self.bar([Self.bench()])
        Self.drag(bar, y: -28)
        #expect(bar.step(0, calm: true) == .still)
        #expect(bar.number.value == 190)
        #expect(bar.bend.value == 0 && bar.slide.value == 0 && bar.arrival == 1)
        #expect(bar.plates.map(\.size) == [45, 25, 2.5])
        #expect(bar.plates.allSatisfy { $0.slide.value == 0 })
    }

    @Test func aLateFrameNeverThrowsASpring() {
        var spring = KeystoneSpring(0, stiffness: 320, damping: 6)
        spring.target = 100
        var most = 0.0
        for _ in 0 ..< 400 {
            spring.step(1.0 / 20)
            most = max(most, spring.value)
        }
        #expect(most < 190)
        #expect(spring.isResting())
    }

    // MARK: In the workout (sheet 413)

    static func onSlate(_ lift: DeckBarLift) -> DeckBar {
        let bar = DeckBar(rollsIn: false)
        bar.show(DeckBarFacts(lifts: [lift]), focus: nil)
        bar.arrive()
        return bar
    }

    @Test func theWorkoutsBarIsThereAtOnce() {
        let bar = Self.onSlate(Self.bench(canChange: false))
        #expect(bar.arrival == 1 && bar.number.value == 185 && bar.slide.value == 0)
        #expect(bar.plates.allSatisfy { $0.slide.value == 0 })
        #expect(bar.step(1.0 / 60, calm: false) == .still, "nothing moves until he speaks")
    }

    @Test func aWeightPutOnSlidesAndIsNeverSaved() {
        let bar = Self.onSlate(Self.bench(canChange: false))
        var saved = 0
        bar.save = { _, _ in
            saved += 1
            return true
        }
        let felt = bar.cue
        bar.put(225)
        #expect(bar.step(1.0 / 60, calm: false) == .moving)
        Self.settle(bar)
        #expect(bar.plates.map(\.size) == [45, 45])
        #expect(bar.number.value == 225)
        bar.put(186.5, side: [45, 25])
        Self.settle(bar)
        #expect(bar.number.value == 186.5, "the weight he said, with the plates the screen worked out")
        #expect(bar.plates.map(\.size) == [45, 25])
        bar.put(186.5, side: [45, 25])
        #expect(Self.settle(bar) == 1, "the same again moves nothing")
        bar.flush()
        #expect(saved == 0 && bar.cue == felt)
    }

    @Test func theNextLiftComesInFromTheRight() {
        let bar = Self.onSlate(Self.bench())
        bar.put(225)
        Self.settle(bar)
        bar.show(DeckBarFacts(lifts: [Self.press]), focus: nil)
        #expect(bar.slide.value > 0 && bar.weight(of: Self.press) == 95)
        Self.settle(bar)
        #expect(bar.plates.map(\.size) == [25])
    }

    @Test func hisVoiceBendsItAndLetsGo() {
        let bar = Self.onSlate(Self.bench())
        bar.lean(1)
        Self.settle(bar)
        #expect(abs(bar.bend.value - 5) < 0.1)
        #expect(bar.step(1.0 / 60, calm: false) == .still, "a steady voice costs nothing")
        bar.lean(0)
        Self.settle(bar)
        #expect(abs(bar.bend.value) < 0.1)
        _ = bar.step(0, calm: true)
        bar.lean(1)
        #expect(bar.step(0, calm: true) == .still && bar.bend.value == 0)
    }

    @Test func aBendUnderReduceMotionLetsGo() {
        let bar = Self.bar([Self.pullUps])
        Self.drag(bar, y: 60, lift: false)
        _ = bar.step(0, calm: true)
        #expect(bar.bend.value != 0)
        bar.up(tapped: false)
        _ = bar.step(0, calm: true)
        #expect(bar.bend.value == 0)
    }

    /// At rest the clock is off: no frame is drawn, so the bar costs nothing.
    @Test func theClockStopsAtRest() async throws {
        let bar = DeckBar()
        bar.show(DeckBarFacts(lifts: [Self.bench()]), focus: nil)
        let clock = KeystoneClock()
        clock.run(bar)
        bar.arrive()
        clock.follow(live: true, calm: false)
        #expect(clock.isRunning)
        for _ in 0 ..< 60 where clock.isRunning {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(!clock.isRunning)
        let drawn = clock.frame
        try await Task.sleep(for: .milliseconds(500))
        #expect(clock.frame == drawn && drawn > 1)
    }

    /// The real path: Core's lifts in, his pick saved, the workout opens at it, Undo puts the plan back.
    @Test func aPickReachesThePlanAndUndoTakesItBack() throws {
        let container = TesseraSchema.makeContainer(inMemory: true)
        let model = AppModel(context: container.mainContext, launchDefaults: .testSuite())
        let routine = try #require(model.todaysRoutine() ?? model.objects(of: .routine).first { !$0.isDeleted })
        func lifts() -> [DeckBarLift] {
            model.ledger.tonightLifts(of: routine, unit: .pounds)
                .map { DeckBarLift($0, unit: .pounds, canChange: true) }
        }
        let lift = try #require(lifts().first { $0.kind == .bar })
        let light = try #require(lift.loads.first)
        #expect(light.side.isEmpty)
        let heavier = lift.loads[lift.index(nearest: lift.planned ?? 0) + 2].weight
        #expect(DeckActions(model: model) { _ in }.pick(lift, weight: heavier))
        let picked = try #require(lifts().first { $0.id == lift.id }?.planned)
        #expect(abs(picked - heavier) < 0.6)
        // Every other place on the Deck reads the same weight.
        let wall = TrainingWallFacts.load(model)
        let opening = wall.opening(lift.exercise)
        #expect(opening == nil || abs((opening ?? 0) - MassUnit.pounds.toKilograms(heavier)) < 0.3)
        let undo = try #require(TessVoice.shared.note?.undo)
        #expect(TessVoice.shared.note?.text == DeckBarWords.changed(lift.name, to: heavier, unit: .pounds))
        _ = model.engine.undo(undo)
        #expect(lifts().first { $0.id == lift.id }?.planned == lift.planned)
    }

    @Test func noShownLineEndsInAStop() {
        let lines = DeckRoomContent.doorCaptions.values + DeckRoomContent.caption + [
            DeckBarWords.against(190, last: 185, unit: .pounds), DeckBarWords.against(190, last: nil, unit: .pounds),
            DeckBarWords.changed("Bench", to: 82.5, unit: .kilograms),
        ]
        #expect(lines.allSatisfy { !$0.hasSuffix(".") })
        #expect(DeckBarWords.changed("Bench", to: 82.5, unit: .kilograms) == "Bench, 82.5 kg")
    }
}
