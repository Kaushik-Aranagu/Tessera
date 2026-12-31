import SwiftUI
@testable import Tessera
import TesseraTess
import Testing

/// Hand it to Tess (sheet 428): the hand, and the landing while she holds a thing.
@MainActor
struct WordCarryTests {
    private let word = WordCarry.Word(id: "usefirst:1", text: "Spinach", item: nil)
    private let tess = CGPoint(x: 350, y: 822)
    private let spinach = Handed(
        title: "Spinach",
        questions: [.init("Why first", ["Leafy greens keep", "about 3 days"], small: "You bought it on Sunday"),
                    .init("Cook it", ["An omelet would"])],
        sayings: [.init(words: "Spinach is gone", action: nil), .init(words: "Used half of it", action: nil)],
        moves: nil
    )

    private func hand() -> WordCarry {
        let carry = WordCarry()
        carry.holds = { $0 == "usefirst:1" }
        carry.ask = { [spinach] _ in spinach }
        carry.tess = { [tess] in tess }
        return carry
    }

    @Test func aWordLiftsOnlyAfterItMoves() {
        let carry = hand()
        carry.press(word, at: CGPoint(x: 80, y: 460))
        #expect(carry.stage == .held && !carry.isAway("usefirst:1") && carry.ownsTouch)
        carry.move(to: CGPoint(x: 84, y: 464))
        #expect(carry.stage == .held)
        carry.move(to: CGPoint(x: 100, y: 480))
        #expect(carry.stage == .carried && carry.isAway("usefirst:1") && !carry.isNear)
        carry.move(to: CGPoint(x: 340, y: 760))
        #expect(carry.isNear)
    }

    @Test func holdingStillFinishesItAndMovingDoesNot() async throws {
        let carry = hand()
        var done = 0
        carry.press(word, at: .zero) { done += 1 }
        carry.move(to: CGPoint(x: 40, y: 0))
        try await Task.sleep(for: .seconds(0.7))
        #expect(done == 0)
        carry.cancel()
        carry.press(word, at: .zero) { done += 1 }
        for _ in 0 ..< 100 where done == 0 {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(done == 1 && carry.stage == .rest && carry.page == nil)
    }

    @Test func sheTakesItCloseToHerAndNowhereElse() async throws {
        let carry = hand()
        var took = 0
        carry.took = { took += 1 }
        carry.press(word, at: .zero)
        carry.move(to: CGPoint(x: 200, y: 600))
        carry.letGo(reduceMotion: false)
        #expect(carry.stage == .home)
        for _ in 0 ..< 250 where carry.stage != .rest {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(carry.stage == .rest && carry.page == nil && took == 0)
        carry.press(word, at: .zero)
        carry.move(to: CGPoint(x: 330, y: 800))
        carry.letGo(reduceMotion: false)
        for _ in 0 ..< 100 where carry.page == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(carry.page?.handed.title == "Spinach" && took == 1)
        // One thing at a time.
        #expect(!carry.canHold("usefirst:1"))
    }

    @Test func aPrivateThingStaysPut() {
        let carry = hand()
        carry.ask = { _ in nil }
        carry.press(word, at: .zero)
        carry.move(to: CGPoint(x: 60, y: 60))
        #expect(carry.stage == .rest && carry.page == nil)
        carry.press(WordCarry.Word(id: "sink", text: "Dishes"), at: .zero)
        #expect(carry.stage == .rest)
    }

    @Test func theLineUnderOpenIsNeverCut() {
        let name = "Bench Press felt heavy on the third set"
        #expect(HandedPage.small(name) == name)
        let long = "Bench Press felt heavy on the third set and the grip was a touch too wide again"
        #expect(HandedPage.small(long).count < 40 && long.hasPrefix(HandedPage.small(long)))
    }

    @Test func aWordThatCannotBeFinishedStaysInHisHand() async {
        let carry = WordCarry()
        carry.holds = { _ in true }
        carry.press(word, at: .zero)
        try? await Task.sleep(for: .seconds(WordCarry.finishes))
        #expect(carry.stage == .held && carry.ownsTouch)
    }

    @Test func theLandingShowsWhatHeCanAsk() {
        let page = HandedPage(handed: spinach, word: word)
        let landing = Screen(layout: .landing, slots: [
            .navWord: SlotContent(id: "nav", kind: .text, payload: .navWord("Bridge")),
            .caption: SlotContent(id: "caption", kind: .text, payload: .lines(["Slide along the rail"])),
        ])
        var state = RoomState()
        let first = page.show(on: landing, room: "galley", state: state, accent: .green)
        #expect(first[.navWord]?.payload == .navWord("Back") && first[.caption] == landing[.caption])
        guard case let .dial(doors)? = first[.dial]?.payload, case let .summary(why)? = first[.doorSummary]?.payload
        else {
            Issue.record("No wheel")
            return
        }
        #expect(doors.map(\.name) == ["Why first", "Cook it", "Tell me"])
        #expect(why.lines == ["Leafy greens keep", "about 3 days", "You bought it on Sunday"] && why.isHers)
        #expect(page.steps(tells: false).map(\.object) == ["Spinach"])
        state.dialFocus = -1
        let last = page.show(on: landing, room: "galley", state: state, accent: .green)
        guard case let .action(steps, _)? = last[.actionWord]?.payload else {
            Issue.record("No action word")
            return
        }
        #expect(steps.map(\.object) == ["“Spinach is gone”", "“Used half of it”"])
        #expect(page.saying(steps[1].id)?.words == "Used half of it" && page.saying(HandedPage.openID) == nil)
        // A page that is no landing stays as it is.
        let door = Screen(layout: .door, slots: [:])
        #expect(page.show(on: door, room: "galley", state: state, accent: .green) == door)
    }
}
