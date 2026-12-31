import Foundation
@testable import Tessera
import Testing

/// The Galley's rail (sheet 407): what each ticket says, and what widening, opening and tearing off do.
@MainActor
struct TicketRailTests {
    private func facts() -> RailFacts {
        var facts = RailFacts()
        facts.tickets = [
            RailFacts.meal(recipe: UUID(), title: "Tacos", isPrivate: false, start: "6:05 pm", ingredients: ["Limes"]),
            RailFacts.toGet([(UUID(), "Limes"), (UUID(), "Feta")]),
            RailFacts.dishes(waiting: 7, since: "lunch", minutes: 10),
        ].compactMap(\.self)
        return facts
    }

    private func rail() -> TicketRail {
        let rail = TicketRail()
        rail.show(facts())
        for _ in 0 ..< 600 {
            _ = rail.step(1.0 / 120, calm: false)
        }
        return rail
    }

    private func tap(_ rail: TicketRail, _ index: Int) {
        rail.down(CGPoint(x: rail.places()[index].middle, y: 80))
        rail.up(tapped: true)
    }

    private func pullDown(_ rail: TicketRail, _ index: Int) {
        let x = rail.places()[index].middle
        rail.down(CGPoint(x: x, y: 40))
        rail.move(CGPoint(x: x, y: 130), at: 0)
        rail.up(tapped: false)
    }

    @Test func aLongNameTakesMoreLinesInsteadOfTinyLetters() {
        func fold(_ name: String, _ most: Int) -> [String] {
            TicketRailArt.fold(name, room: 50, most: most) { Double($0.count) * 7 }
        }
        #expect(fold("BLACK BEAN TACOS", 4) == ["BLACK", "BEAN", "TACOS"])
        #expect(fold("TO GET", 4) == ["TO GET"])
        #expect(fold("A B C D E F G H", 2) == ["A B C D", "E F G H"])
        #expect(fold("BLACK BEAN TACOS", 2) == ["BLACK", "BEAN TACOS"], "no word is lost")
        let four = TicketRail.resting(4)
        #expect(abs(four.narrow * 3 + four.wide + TicketRail.gap * 3 - TicketRail.width) < 0.01)
    }

    @Test func aRowOfADoorPageWidensItsTicketAndSaysNothing() {
        let dish = UUID(), limes = UUID(), rice = UUID()
        var facts = RailFacts()
        facts.tickets = [
            RailFacts.meal(recipe: dish, title: "Tacos", isPrivate: false, start: "6:05 pm", ingredients: ["Limes"]),
            RailFacts.toGet([(limes, "Limes")]), RailFacts.leftover(id: rice, what: "Rice", days: 1, note: ""),
            RailFacts.dishes(waiting: 7, since: "lunch", minutes: 10),
        ].compactMap(\.self)
        #expect(facts.ticket(forRow: "need:\(dish.uuidString)#2") == "dinner")
        #expect(facts.ticket(forRow: GalleyPages.recipeID(dish)) == "dinner")
        #expect(facts.ticket(forRow: GalleyPages.recipeID(UUID())) == nil, "another dish")
        #expect(facts.ticket(forRow: "toget:\(limes.uuidString)") == "toget")
        let rail = TicketRail()
        rail.show(facts)
        rail.point("leftover:\(rice.uuidString)")
        #expect(rail.focus == 2 && rail.line == nil && rail.cue.count == 0)
        rail.point("place:\(UUID().uuidString)")
        #expect(rail.focus == 2, "a row with no ticket changes nothing")
    }

    @Test func emptyTicketsAreLeftOutAndAPrivateMealKeepsItsWords() {
        #expect(RailFacts.toGet([]) == nil)
        #expect(RailFacts.dishes(waiting: 0, since: nil, minutes: 5) == nil)
        let hidden = RailFacts.meal(recipe: UUID(), title: "Private recipe", isPrivate: true, start: "6:05 pm",
                                    ingredients: ["Secret"])
        #expect(hidden.lines.isEmpty)
        #expect(!hidden.tears)
        #expect(RailFacts.lines(["1", "2", "3", "4", "5", "6"]) == ["1", "2", "3", "4", "2 more"])
    }

    @Test func foodPastItsDayIsNeverSaidToBeEaten() {
        func ticket(_ days: Int?) -> String {
            let ticket = RailFacts.leftover(id: UUID(), what: "Soup", days: days, note: "Went out Monday")
            return "\(ticket.big) \(ticket.unit)"
        }
        #expect([-2, 0, 1, 3].map { ticket($0) } == ["past its day", "now eat it", "1 day left", "3 days left"])
        #expect(RailFacts.leftover(id: UUID(), what: "Soup", days: -2, note: "Went out Monday").caption
            == "Soup, went out Monday")
        // Soonest first, as the kitchen lists them.
        #expect(RailFacts.nearest([-3, -1, 0, 2]) { $0 < 0 } == 0)
        #expect(RailFacts.nearest([-3, -1]) { $0 < 0 } == -1)
        #expect(RailFacts.nearest([Int]()) { $0 < 0 } == nil)
    }

    @Test func aTapWidensANarrowTicketAndOpensAWideOne() {
        let rail = rail()
        var opened: [String] = []
        rail.open = { opened.append($0.id) }
        tap(rail, 1)
        #expect(rail.focus == 1)
        #expect(opened.isEmpty)
        #expect(rail.line == "To get on the way home")
        tap(rail, 1)
        #expect(opened == ["toget"])
    }

    @Test func pullingDownTearsATicketOffButNeverTheLast() {
        let rail = rail()
        var torn: [String] = []
        rail.tear = { torn.append($0.id)
            return true
        }
        pullDown(rail, 0)
        pullDown(rail, 0)
        pullDown(rail, 0)
        #expect(torn.isEmpty, "nothing is saved while they fall")
        #expect(rail.hung.map(\.id) == ["sink"])
        rail.flush()
        #expect(torn == ["dinner", "toget"])
        rail.show(facts())
        #expect(rail.hung.map(\.id) == ["dinner", "toget", "sink"])
    }

    @Test func aRefusedSavePutsTheTicketBack() {
        let rail = rail()
        rail.tear = { _ in false }
        rail.done("toget")
        #expect(rail.hung.map(\.id) == ["dinner", "sink"])
        rail.flush()
        #expect(rail.hung.map(\.id) == ["dinner", "toget", "sink"])
    }

    /// The unit under the number and the list stand in the same place, so they never show together, moving or still.
    @Test func theUnitIsGoneBeforeTheListComes() {
        for step in 0 ... 100 {
            let shown = TicketRailArt.words(Double(step) / 100)
            #expect(shown.under == 0 || shown.beside == 0)
        }
        for count in 2 ... 4 {
            var facts = facts()
            facts.tickets.append(RailFacts.leftover(id: UUID(), what: "Rice", days: 1, note: ""))
            facts.tickets = Array(facts.tickets.prefix(count))
            let rail = TicketRail()
            rail.show(facts)
            for _ in 0 ..< 600 {
                _ = rail.step(1.0 / 120, calm: false)
            }
            for (index, place) in rail.places().enumerated() {
                let shown = TicketRailArt.words(TicketRailArt.opened(place.width))
                #expect(index == rail.focus ? shown.beside == 1 : shown.under == 1, "\(count) tickets, number \(index)")
            }
        }
    }

    @Test func itStopsWhenNothingMoves() {
        #expect(rail().step(1.0 / 120, calm: false) == .still)
    }
}
