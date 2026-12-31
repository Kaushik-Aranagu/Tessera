import SwiftUI
@testable import Tessera
import Testing

/// Every line leads somewhere (sheet 427).
@MainActor
struct WordFlightTests {
    private let home = ShellRoute.landing("galley")
    private let page = ShellRoute.item("galley", "recipes", "recipe:1")
    private let word = LeadWord(lead: "recipe:1", text: "Dal tonight", frame: CGRect(x: 228, y: 124, width: 150,
                                                                                     height: 24))

    private func landing(_ line: String = "Dal tonight", lead: String? = "recipe:1") -> Screen {
        Screen(layout: .landing, slots: [
            .needs: SlotContent(id: "needs", kind: .text, payload: .lines([line]), leads: [lead]),
        ])
    }

    private func opened(_ name: String = "Dal") -> Screen {
        Screen(layout: .door, slots: [
            .title: SlotContent(id: "title", kind: .text, payload: .title("Galley", accent: .green)),
            .doorTitle: SlotContent(id: "name", kind: .text, payload: .pageTitle(PageTitle(name: name, line: ""))),
        ])
    }

    @Test func aTappedLineFliesToItsPageAndHomeAgain() {
        let flight = WordFlight()
        flight.tap(word)
        #expect(flight.follow(from: home, to: page, screen: opened(), reduceMotion: false))
        #expect(flight.isFlying && flight.trip?.name == "Dal" && flight.progress == 0)
        #expect(flight.hides("recipe:1", text: "Dal tonight") && !flight.hides("recipe:1", text: "Start at 6 pm"))
        #expect(flight.follow(from: page, to: home, screen: landing(), reduceMotion: false))
    }

    @Test func aPageOpenedAnotherWayHasNoFlight() {
        let flight = WordFlight()
        #expect(!flight.follow(from: home, to: page, screen: opened(), reduceMotion: false))
        #expect(!flight.isFlying)
        // A tap that opened a full page is forgotten before the next door opens.
        let then = ContinuousClock.now
        flight.tap(word, at: then)
        #expect(!flight.follow(from: home, to: page, screen: opened(), reduceMotion: false, at: then + .seconds(2)))
    }

    @Test func wordsDoNotGoHomeToALineThatChanged() {
        let flight = WordFlight()
        flight.tap(word)
        flight.follow(from: home, to: page, screen: opened(), reduceMotion: false)
        #expect(!flight.follow(from: page, to: home, screen: landing("Nothing planned yet", lead: nil),
                               reduceMotion: false))
        #expect(!flight.isFlying && flight.trip == nil)
    }

    @Test func turningToTheNextThingLeavesTheWordsThere() {
        let flight = WordFlight()
        flight.tap(word)
        flight.follow(from: home, to: page, screen: opened(), reduceMotion: false)
        let next = ShellRoute.item("galley", "recipes", "recipe:2")
        #expect(!flight.follow(from: page, to: next, screen: opened("Tacos"), reduceMotion: false))
        #expect(!flight.isFlying)
        #expect(!flight.follow(from: next, to: home, screen: landing(), reduceMotion: false))
    }

    @Test func reduceMotionHasNothingInTheAir() {
        let flight = WordFlight()
        flight.tap(word)
        #expect(!flight.follow(from: home, to: page, screen: opened(), reduceMotion: true))
        #expect(!flight.isFlying)
    }

    @Test func theWordsTurnIntoTheNameHalfway() {
        let path = WordFlightPath(line: CGPoint(x: 228, y: 136), name: CGPoint(x: 24, y: 129), lineSize: 15,
                                  nameSize: 34)
        #expect(path.point(at: 0) == path.line && path.point(at: 1) == path.name)
        #expect(path.size(at: 0) == 15 && path.size(at: 1) == 34)
        #expect(WordFlightPath.turned(at: 0.3) == 0 && abs(WordFlightPath.turned(at: 0.7) - 1) < 0.001)
        #expect(abs(WordFlightPath.turned(at: 0.5) - 0.5) < 0.001)
    }

    @Test func aThingOpenedFromTheLandingSaysTheRoomAtTheTop() {
        #expect(ShellBack.home([home, page], on: opened())?.payload == .navWord("Galley"))
        #expect(ShellBack.home([home, .door("galley", "recipes"), page], on: opened()) == nil)
        #expect(ShellBack.home([home, .door("galley", "recipes")], on: opened()) == nil)
    }

    @Test func aLineWithoutALeadHasNone() {
        let slot = SlotContent(id: "needs", kind: .text, payload: .lines(["A", "B"]), leads: ["x", nil])
        #expect(slot.lead(at: 0) == "x" && slot.lead(at: 1) == nil && slot.lead(at: 2) == nil)
        #expect(SlotContent(id: "needs", kind: .text, payload: .lines(["A"])).lead(at: 0) == nil)
    }
}
