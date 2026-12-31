import Foundation
@testable import Tessera
import TesseraCore
import Testing

/// Swiping the unit on the Deck's bar (sheet 426): only the unit turns, the bar and what is saved never change.
@MainActor
struct UnitTurnTests {
    static let loads = stride(from: 20.0, through: 180, by: 2.5).map { weight in
        DeckBarLift.Load(weight: weight, side: PlateLoad(bar: 20).plates(for: weight) ?? [])
    }

    static func bench(_ planned: Double = 82.5) -> DeckBarLift {
        DeckBarLift(id: UUID(), exercise: UUID(), name: "Bench", kind: .bar, planned: planned, last: 80, sets: 3,
                    reps: 5, loads: loads, unit: .kilograms)
    }

    /// A bar at rest, with the unit where the drawing would have put it.
    static func bar(_ lift: DeckBarLift = bench()) -> DeckBar {
        let bar = DeckBar()
        bar.show(DeckBarFacts(lifts: [lift]), focus: nil)
        bar.arrive()
        DeckBarTests.settle(bar)
        bar.unit.spot = CGPoint(x: 220, y: 70)
        return bar
    }

    static func swipe(_ bar: DeckBar, by across: CGFloat, down: CGFloat = 0, from: CGPoint = CGPoint(x: 230, y: 60),
                      tapped: Bool = false)
    {
        bar.down(from)
        for step in 1 ... 5 {
            let part = CGFloat(step) / 5
            bar.move(CGPoint(x: from.x + across * part, y: from.y + down * part), at: Double(step) * 0.03)
        }
        bar.up(tapped: tapped)
    }

    @Test func aSwipeTurnsTheUnitAndLeavesTheBarAlone() {
        let lift = Self.bench()
        let bar = Self.bar(lift)
        var turned: [MassUnit] = []
        var saved = 0
        bar.turned = { turned.append($0) }
        bar.save = { _, _ in
            saved += 1
            return true
        }
        let plates = bar.plates
        Self.swipe(bar, by: -30)
        #expect(bar.shown == .pounds && turned == [.pounds])
        #expect(bar.line == "Pounds everywhere, the same plates")
        #expect(DeckBarTests.settle(bar) < 400, "it comes to rest")
        #expect(bar.plates == plates && bar.weight(of: lift) == 82.5)
        bar.flush()
        #expect(saved == 0)
        // Either way, and back again.
        Self.swipe(bar, by: 30)
        #expect(bar.shown == .kilograms && turned == [.pounds, .kilograms] && bar.line == nil)
    }

    @Test func aTapOnTheUnitTurnsItAndDoesNotOpenTheLift() {
        let bar = Self.bar()
        var opened = 0
        bar.open = { _ in opened += 1 }
        Self.swipe(bar, by: 0, tapped: true)
        #expect(bar.shown == .pounds && opened == 0)
        // Anywhere else on the bar still opens it.
        Self.swipe(bar, by: 0, from: CGPoint(x: 60, y: 90), tapped: true)
        #expect(bar.shown == .pounds && opened == 1)
    }

    @Test func aShortPullGoesBack() {
        let bar = Self.bar()
        Self.swipe(bar, by: 14)
        #expect(bar.shown == .kilograms)
        DeckBarTests.settle(bar)
        #expect(bar.unit.slide.value == 0 && bar.unit.seen == 1)
    }

    @Test func upAndDownOnTheUnitChangesNoWeight() {
        let lift = Self.bench()
        let bar = Self.bar(lift)
        Self.swipe(bar, by: 0, down: -50)
        #expect(bar.weight(of: lift) == 82.5 && bar.shown == .kilograms)
        #expect(bar.taught(CGSize(width: 0, height: -50), seconds: 0.2) == nil, "it taught nothing about the weight")
        Self.swipe(bar, by: 0, down: -50, from: CGPoint(x: 120, y: 60))
        #expect(bar.weight(of: lift) > 82.5)
        #expect(bar.taught(CGSize(width: 0, height: -50), seconds: 0.2) == .deckWeight)
    }

    @Test func aWeightPickedInPoundsIsSavedInKilograms() {
        let lift = Self.bench()
        let bar = Self.bar(lift)
        var saved: [Double] = []
        bar.save = { _, weight in
            saved.append(weight)
            return true
        }
        Self.swipe(bar, by: 30)
        bar.change(lift.id, by: 1)
        #expect(bar.line == "11 lb more than last time", "85 against 80 kg reads as 187 against 176")
        bar.flush()
        #expect(saved == [85])
    }

    @Test func reduceMotionTurnsAtOnce() {
        let bar = Self.bar()
        Self.swipe(bar, by: 30)
        #expect(bar.step(0, calm: true) == .still)
        #expect(bar.shown == .pounds && !bar.unit.isRolling && bar.unit.seen == 1)
    }

    /// Settings, or the page loading again after the turn: the bar follows and says nothing about it.
    @Test func theUnitChangedElsewhereReachesTheBar() {
        let lift = Self.bench()
        let bar = Self.bar(lift)
        bar.show(DeckBarFacts(lifts: [lift], shown: .pounds), focus: nil)
        #expect(bar.shown == .pounds && bar.line == nil)
        // After his own swipe the page loads again in pounds, and the caption stays.
        let other = Self.bar(lift)
        Self.swipe(other, by: 30)
        other.show(DeckBarFacts(lifts: [lift], shown: .pounds), focus: nil)
        #expect(other.shown == .pounds && other.line == DeckBarWords.turned)
    }

    @Test func aLiftWithNothingToLoadHasNoUnitToTurn() {
        let bar = Self.bar(DeckBarTests.pullUps)
        Self.swipe(bar, by: 30)
        #expect(bar.shown == .kilograms)
    }

    @Test func poundsAreWholeUnlessHeUsedAHalf() {
        #expect(Format.shown(82.5, unit: .pounds) == "182")
        #expect(Format.shown(80, unit: .pounds) == "176")
        #expect(Format.shown(110, unit: .pounds) == "243")
        #expect(Format.shown(MassUnit.pounds.toKilograms(102.5), unit: .pounds) == "102.5")
        #expect(Format.shown(82.5, unit: .kilograms) == "82.5")
    }

    @Test func theWordsFollowTheUnit() {
        let lift = Self.bench()
        let load = DeckBarLift.Load(weight: 82.5, side: [25, 5, 1.25])
        #expect(DeckBarWords.under(lift, weight: 82.5, load: load, shown: .pounds) == "25, 5, 1.25 a side")
        #expect(DeckBarWords.under(lift, weight: 83, load: load, shown: .pounds) == "182 on the bar")
        #expect(DeckBarWords.against(82.5, last: 80, unit: .kilograms, shown: .pounds) == "6 lb more than last time")
        #expect(DeckBarWords.spoken(lift, weight: 82.5, load: load, shown: .pounds)
            == "182 pounds, 25, 5, 1.25 a side in kilogram plates, 6 lb more than last time")
        #expect(DeckBarWords.spoken(lift, weight: 82.5, load: load, shown: .kilograms)
            == "82.5 kilograms, 25, 5, 1.25 a side, 2.5 kg more than last time")
    }
}
