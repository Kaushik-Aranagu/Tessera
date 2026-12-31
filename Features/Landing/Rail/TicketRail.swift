import Foundation
import Observation
import SwiftUI
import TesseraCore

/// The Galley's centerpiece (sheet 407): tickets with weight on a rail. The touched one takes the room, sliding swings
/// them, and pulling one down tears it off, which marks it done.
@MainActor
@Observable
final class TicketRail: KeystonePiece {
    struct Hung: Identifiable {
        let ticket: RailFacts.Ticket
        var share: KeystoneSpring
        var swing = KeystoneSpring(0, stiffness: 62, damping: 3.4)
        var pull = KeystoneSpring(0, stiffness: 260, damping: 22)
        /// 0 to 1 as it unrolls; below 0 while it waits its turn.
        var born: Double

        var id: String {
            ticket.id
        }
    }

    struct Fallen {
        let ticket: RailFacts.Ticket
        var x: Double
        var width: Double
        var y: Double
        var speed = 120.0
        var turn = 0.0
        let spin: Double
    }

    private(set) var focus = 0
    private(set) var line: String?
    private(set) var cue = HapticCue()

    /// Marks a ticket done once it has fallen; false when it was not saved, and it goes back up. Set by the room.
    @ObservationIgnored var tear: (@MainActor (RailFacts.Ticket) -> Bool)?
    /// Opens what a ticket stands for. Set by the room.
    @ObservationIgnored var open: (@MainActor (RailFacts.Ticket) -> Void)?
    @ObservationIgnored var wake: (@MainActor () -> Void)?

    @ObservationIgnored private(set) var hung: [Hung] = []
    @ObservationIgnored private(set) var fallen: [Fallen] = []
    /// Torn off and not yet saved, with where each hung.
    @ObservationIgnored private var unsaved: [(ticket: RailFacts.Ticket, place: Int)] = []
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var facts = RailFacts()
    @ObservationIgnored private var start: CGPoint?
    @ObservationIgnored private var lastX = 0.0
    @ObservationIgnored private var axis: ScrubFeel.Axis?
    @ObservationIgnored private var wasFocused = false
    /// The finger's ticket has torn or refused; the rest of the drag does nothing.
    @ObservationIgnored private var spent = false

    /// Each name's lines, worked out once and not on every frame.
    @ObservationIgnored var folds: [String: [String]] = [:]

    static let width = 354.0
    static let gap = 8.0
    static let touched = 2.35
    static let tearAt = 80.0
    static let unroll = 0.5

    /// Where each ticket hangs now: its middle and width.
    func places() -> [(middle: Double, width: Double)] {
        let total = max(hung.reduce(0) { $0 + $1.share.value }, 0.01)
        let room = Self.width - Self.gap * Double(max(hung.count - 1, 0))
        var x = 0.0
        return hung.map { ticket in
            let width = max(ticket.share.value / total * room, 1)
            defer { x += width + Self.gap }
            return (x + width / 2, width)
        }
    }

    /// How wide a narrow and an opened ticket stand at rest, with this many on the rail.
    static func resting(_ count: Int) -> (narrow: Double, wide: Double) {
        let room = width - gap * Double(max(count - 1, 0))
        let share = room / (Double(max(count, 1) - 1) + touched)
        return (share, share * touched)
    }

    func index(at x: Double) -> Int {
        var edge = 0.0
        for (index, place) in places().enumerated() {
            edge += place.width + Self.gap
            if x < edge {
                return index
            }
        }
        return max(hung.count - 1, 0)
    }

    func show(_ next: RailFacts) {
        guard next != facts else { return }
        let kept = Dictionary(uniqueKeysWithValues: hung.map { ($0.id, $0) })
        let first = hung.isEmpty
        facts = next
        hung = next.tickets.filter { ticket in !unsaved.contains { $0.ticket.id == ticket.id } }.enumerated()
            .map { index, ticket in
                var one = kept[ticket.id] ?? Hung(ticket: ticket, share: KeystoneSpring(1, stiffness: 130, damping: 18),
                                                  born: first ? -0.18 * Double(index) : 0)
                if kept[ticket.id] == nil {
                    one.swing.speed = (index % 2 == 0 ? 1 : -1) * (2.4 + Double(index) * 0.4)
                }
                return Hung(ticket: ticket, share: one.share, swing: one.swing, pull: one.pull, born: one.born)
            }
        fallen.removeAll { drop in next.tickets.contains { $0.id == drop.ticket.id } }
        focus = min(focus, max(hung.count - 1, 0))
        aim()
        if line != nil {
            say()
        }
        wake?()
    }

    private func aim() {
        for index in hung.indices {
            hung[index].share.target = index == focus ? Self.touched : 1
        }
    }

    private func say() {
        line = hung.indices.contains(focus) ? hung[focus].ticket.caption : nil
    }

    private func pick(_ index: Int) {
        guard index != focus, hung.indices.contains(index) else { return }
        focus = index
        aim()
        say()
        cue.play(.selection)
    }

    // MARK: Touch

    func down(_ point: CGPoint) {
        start = point
        lastX = point.x
        axis = nil
        spent = false
        guard !hung.isEmpty else { return }
        let index = index(at: point.x)
        wasFocused = index == focus
        if !wasFocused {
            for other in hung.indices {
                hung[other].swing.speed += (other < index ? 1 : -1) * 1.3
            }
        }
        pick(index)
        say()
    }

    func move(_ point: CGPoint, at _: TimeInterval) {
        guard let start, !hung.isEmpty, !spent else { return }
        let across = point.x - start.x, down = point.y - start.y
        if axis == nil, hypot(across, down) > 8 {
            axis = abs(across) > abs(down) ? .horizontal : .vertical
        }
        switch axis {
        case .horizontal:
            let step = point.x - lastX
            lastX = point.x
            for index in hung.indices {
                hung[index].swing.speed -= step * 0.045
            }
            pick(index(at: point.x))
        case .vertical:
            guard hung.indices.contains(focus) else { return }
            hung[focus].pull.hold(at: down > 0 ? down * 0.55 : down * 0.1)
            hung[focus].swing.target = min(max(across * 0.002, -0.12), 0.12)
            if down > Self.tearAt {
                spent = true
                pullOff(focus)
            }
        case nil:
            break
        }
    }

    /// The last ticket stays on the rail; one that can't be marked done opens. It is saved once it has fallen.
    private func pullOff(_ index: Int) {
        let ticket = hung[index].ticket
        guard hung.count > 1 else { return }
        guard ticket.tears else {
            release()
            open?(ticket)
            return
        }
        let place = places()[index]
        fallen.append(Fallen(ticket: ticket, x: place.middle, width: place.width, y: hung[index].pull.value,
                             spin: index % 2 == 0 ? 1.1 : -0.9))
        unsaved.append((ticket, index))
        hung.remove(at: index)
        focus = min(index, hung.count - 1)
        for other in hung.indices {
            hung[other].swing.speed += other % 2 == 0 ? 1.2 : -1.4
        }
        aim()
        say()
        cue.play(.done)
    }

    /// VoiceOver's Done: the same as pulling the ticket down.
    func done(_ id: String) {
        guard let index = hung.firstIndex(where: { $0.id == id }) else { return }
        pick(index)
        pullOff(index)
        wake?()
    }

    /// Never inside a frame. A pause stands in for the fall where nothing moves.
    private func saveSoon(after pause: Duration = .zero) {
        guard !unsaved.isEmpty else { return }
        saving?.cancel()
        saving = Task { [weak self] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    private func save() {
        let torn = unsaved
        unsaved = []
        for (ticket, place) in torn {
            if tear?(ticket) == true {
                // Forgotten, so the room's next facts, or an Undo, are taken as news.
                facts.tickets.removeAll { $0.id == ticket.id }
            } else {
                putBack(ticket, at: place)
            }
        }
    }

    private func putBack(_ ticket: RailFacts.Ticket, at place: Int) {
        guard !hung.contains(where: { $0.id == ticket.id }) else { return }
        fallen.removeAll { $0.ticket.id == ticket.id }
        var back = Hung(ticket: ticket, share: KeystoneSpring(1, stiffness: 130, damping: 18), born: 0)
        back.swing.speed = 2.4
        hung.insert(back, at: min(place, hung.count))
        aim()
        say()
        wake?()
    }

    private func release() {
        for index in hung.indices {
            hung[index].pull.target = 0
            hung[index].swing.target = 0
        }
    }

    func up(tapped: Bool) {
        release()
        if tapped, wasFocused, hung.indices.contains(focus) {
            open?(hung[focus].ticket)
        }
        start = nil
        axis = nil
    }

    func taught(_ travel: CGSize, seconds _: Double) -> HintGesture? {
        HintGesture.way(travel, across: .railSlide, along: travel.height > Self.tearAt ? .railPull : nil)
    }

    func flush() {
        start = nil
        release()
        saving?.cancel()
        save()
    }

    /// A row of a door page: its ticket widens. The page says the words, so the caption stays quiet.
    func point(_ id: String?) {
        guard let id, let ticket = facts.ticket(forRow: id),
              let index = hung.firstIndex(where: { $0.id == ticket }), index != focus else { return }
        focus = index
        aim()
        wake?()
    }

    // MARK: Motion

    func arrive() {
        focus = 0
        line = nil
        fallen = []
        for index in hung.indices {
            hung[index].born = -0.18 * Double(index)
            hung[index].pull.hold(at: 0)
            hung[index].swing.hold(at: 0)
            hung[index].swing.speed = (index % 2 == 0 ? 1 : -1) * (2.4 + Double(index) * 0.4)
        }
        aim()
        wake?()
    }

    func step(_ seconds: Double, calm: Bool) -> KeystoneMotion {
        if calm {
            fallen = []
            for index in hung.indices {
                hung[index].born = 1
                hung[index].share.settle()
                hung[index].swing.hold(at: 0)
                if start == nil {
                    hung[index].pull.settle()
                }
            }
            saveSoon(after: .milliseconds(700))
            return .still
        }
        var moving = false
        for index in hung.indices {
            hung[index].born = min(hung[index].born + seconds / Self.unroll, 1)
            hung[index].share.step(seconds)
            hung[index].swing.step(seconds)
            hung[index].pull.step(seconds)
            moving = moving || hung[index].born < 1 || !hung[index].share.isResting(within: 0.005)
                || !hung[index].swing.isResting(within: 0.004) || !hung[index].pull.isResting(within: 0.3)
        }
        fallen = fallen.compactMap { drop in
            var drop = drop
            drop.speed += 1500 * seconds
            drop.y += drop.speed * seconds
            drop.turn += drop.spin * seconds
            return drop.y < 250 ? drop : nil
        }
        if fallen.isEmpty {
            saveSoon()
        }
        return moving || !fallen.isEmpty ? .moving : .still
    }
}
