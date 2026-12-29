import Foundation
import Observation
import SwiftUI
import TesseraCore

/// The Deck's centerpiece (sheet 407): tonight's bar, already loaded. Up and down changes the weight to the next one
/// he can load, plates slide on and off and the bar bends under them; across turns to the next lift.
///
/// It belongs to the room's driver. The weight he leaves it at is saved once it has come to rest, never while it
/// moves: saving loads the whole room again, on the same thread that draws.
@MainActor
@Observable
final class DeckBar: KeystonePiece {
    private(set) var facts = DeckBarFacts()
    private(set) var index = 0
    private(set) var line: String?
    private(set) var cue = HapticCue()
    /// The place in the lift's loads he sees now, by lift.
    private(set) var picked: [UUID: Int] = [:]

    /// Saves tonight's weight for a lift; false when it did not save. Set by the room.
    @ObservationIgnored var save: (@MainActor (DeckBarLift, Double) -> Bool)?
    /// Opens a lift's page. Set by the room.
    @ObservationIgnored var open: (@MainActor (DeckBarLift) -> Void)?
    @ObservationIgnored var wake: (@MainActor () -> Void)?

    // The motion, read by the drawing.
    @ObservationIgnored private(set) var number = KeystoneSpring(0, stiffness: 140, damping: 22)
    @ObservationIgnored private(set) var bend = KeystoneSpring(0, stiffness: 210, damping: 7.5)
    @ObservationIgnored private(set) var slide = KeystoneSpring(0, stiffness: 130, damping: 17)
    @ObservationIgnored private(set) var plates: [DeckPlate] = []
    /// 0 to 1 as the bar rolls in.
    @ObservationIgnored private(set) var arrival = 0.0

    @ObservationIgnored private var drag: Drag?
    @ObservationIgnored private var shownLift: UUID?
    @ObservationIgnored private var focus: UUID?
    /// What he picked and hasn't been saved yet.
    @ObservationIgnored private var unsaved: (lift: DeckBarLift, weight: Double)?
    @ObservationIgnored private var restSeconds = 0.0
    @ObservationIgnored private var saving: Task<Void, Never>?

    private struct Drag {
        var start: CGPoint
        var last: CGPoint
        var time: TimeInterval?
        var axis: ScrubFeel.Axis?
        var scrub = ScrubFeel.Drag(pitch: DeckBar.pitch)
        var from = 0
        var atEnd = false
    }

    /// Points of finger for one weight.
    nonisolated static let pitch = 16.0
    /// Past this far across, the next lift comes.
    static let turn = 46.0
    static let arrivalSeconds = 0.7
    /// At rest this long, a new weight is saved.
    static let saveAfter = 0.35

    var lift: DeckBarLift? {
        facts.lifts.indices.contains(index) ? facts.lifts[index] : nil
    }

    func load(of lift: DeckBarLift) -> DeckBarLift.Load? {
        let place = picked[lift.id] ?? lift.planned.map(lift.index(nearest:)) ?? 0
        return lift.loads.indices.contains(place) ? lift.loads[place] : nil
    }

    /// The weight on the bar: the plan's own number until he moves it, even one the plates can't make exactly.
    func weight(of lift: DeckBarLift) -> Double {
        if lift.kind == .body {
            return Double(lift.reps)
        }
        if picked[lift.id] == nil, let planned = lift.planned {
            return planned
        }
        return load(of: lift)?.weight ?? 0
    }

    /// 0 for an empty bar (or nothing), about 1 at the most he could load.
    var heft: Double {
        guard let lift, lift.kind != .body, let light = lift.loads.first?.weight, let most = lift.loads.last?.weight,
              most > light else { return 0 }
        return min(max((number.value - light) / (most - light), 0), 1.1)
    }

    // MARK: Facts

    /// New facts from the room, and the lift whose page is open. What he sees now stays unless it is what changed.
    func show(_ next: DeckBarFacts, focus lifted: UUID?) {
        if next != facts {
            let current = lift?.id
            let before = Dictionary(facts.lifts.map { ($0.id, $0) }) { first, _ in first }
            facts = next
            for lift in next.lifts where unsaved?.lift.id != lift.id {
                // Saved, taken back or planned anew: the plan's own number is what the bar shows.
                if before[lift.id]?.planned != lift.planned || before[lift.id]?.loads != lift.loads {
                    picked[lift.id] = nil
                }
            }
            picked = picked.filter { id, _ in next.lifts.contains { $0.id == id } }
            index = next.lifts.firstIndex { $0.id == current } ?? 0
            settleOn(animated: shownLift != nil && shownLift == lift?.id)
        }
        if lifted != focus {
            focus = lifted
            if let lifted, let place = facts.lifts.firstIndex(where: { $0.exercise == lifted }), place != index {
                turn(to: place)
            }
        }
    }

    /// The caption goes back to the room's hint (a door opened or closed).
    func quiet() {
        if line != nil {
            line = nil
        }
    }

    /// Puts the current lift on the bar: plates slide when it is the same lift with a new weight, else they are there.
    private func settleOn(animated: Bool) {
        guard let lift else {
            shownLift = nil
            plates = []
            number.hold(at: 0)
            wake?()
            return
        }
        number.target = weight(of: lift)
        rack(load(of: lift)?.side ?? [])
        if !animated {
            number.settle()
            for place in plates.indices {
                plates[place].slide.settle()
            }
            plates.removeAll { $0.isGone }
            if arrival == 0 {
                spread()
            }
        }
        shownLift = lift.id
        wake?()
    }

    /// Changes what is on each side: the plates that stay are left alone, the rest slide off and the new ones on.
    private func rack(_ side: [Double]) {
        let live = plates.indices.filter { !plates[$0].isGone }
        let old = live.map { plates[$0].size }
        let kept = PlateDiff.between(old, side).kept.count
        for place in live.dropFirst(kept) {
            plates[place].leave()
        }
        for (order, size) in side.dropFirst(kept).enumerated() {
            plates.append(DeckPlate(size: size, order: order))
        }
    }

    // MARK: Changing it

    /// Puts the lift's `place`th weight on. Returns false at the end of what he can load.
    @discardableResult
    private func pick(_ place: Int) -> Bool {
        guard let lift, !lift.loads.isEmpty else { return false }
        let next = min(max(place, 0), lift.loads.count - 1)
        guard next != (picked[lift.id] ?? -1), lift.loads[next].weight != weight(of: lift) else {
            return next == place
        }
        let old = load(of: lift)?.side ?? []
        picked[lift.id] = next
        let load = lift.loads[next]
        number.target = load.weight
        rack(load.side)
        bend.speed -= 8 + 20 * heft
        cue.play(changesBigPlate(old, load.side) ? .plateOnOff : .selection)
        line = DeckBarWords.against(load.weight, last: lift.last, unit: lift.unit)
        unsaved = (lift, load.weight)
        restSeconds = 0
        return next == place
    }

    private func changesBigPlate(_ old: [Double], _ new: [Double]) -> Bool {
        let diff = PlateDiff.between(old, new)
        let big = lift?.unit == .pounds ? 10.0 : 5.0
        return (diff.added + diff.removed).contains { $0.plate >= big }
    }

    /// Turns to another lift: the bar goes out one side and the next comes in from the other.
    private func turn(to place: Int) {
        guard facts.lifts.indices.contains(place), place != index else { return }
        // Around the ends, "next" still comes from the right.
        let forward = place > index
        index = place
        slide.value = forward ? 300 : -300
        slide.target = 0
        slide.speed = 0
        plates = []
        settleOn(animated: false)
        for place in plates.indices {
            plates[place].slide.value = 70 + Double(place) * 34
        }
        bend.speed -= 14 + 24 * heft
        if let lift, lift.kind != .body {
            line = DeckBarWords.against(weight(of: lift), last: lift.last, unit: lift.unit)
        } else {
            line = nil
        }
        cue.play(.selection)
    }

    /// Across: 1 is the next lift, -1 the one before. The last one leads back to the first.
    func turn(by step: Int) {
        let count = facts.lifts.count
        guard count > 1 else { return }
        let from = index
        turn(to: (index + step + count) % count)
        // Wrapping keeps the way his finger went.
        if index != from {
            slide.value = step > 0 ? 300 : -300
        }
        wake?()
    }

    /// One weight up or down on a lift, for VoiceOver.
    func change(_ id: UUID, by step: Int) {
        guard let place = facts.lifts.firstIndex(where: { $0.id == id }) else { return }
        if place != index {
            turn(to: place)
        }
        guard let lift, lift.canChange, let now = load(of: lift),
              let from = lift.loads.firstIndex(of: now) else { return }
        if !pick(from + step) {
            cue.play(.bound)
        }
        wake?()
    }

    // MARK: Touch

    func down(_ point: CGPoint) {
        drag = Drag(start: point, last: point)
        restSeconds = 0
    }

    func move(_ point: CGPoint, at time: TimeInterval) {
        guard var drag else { return }
        defer { self.drag = drag }
        let across = point.x - drag.start.x, down = point.y - drag.start.y
        if drag.axis == nil {
            drag.axis = ScrubFeel.axis(dx: across, dy: down)
            drag.last = point
            drag.time = time
            if let lift {
                drag.from = load(of: lift).flatMap(lift.loads.firstIndex(of:)) ?? 0
            }
            return
        }
        if drag.axis == .horizontal {
            // One lift has nowhere to go, so it only gives a little.
            slide.hold(at: across * (facts.lifts.count > 1 ? 0.8 : 0.2))
        } else {
            pull(&drag, to: point, down: down, at: time)
        }
        drag.last = point
        drag.time = time
    }

    private func pull(_ drag: inout Drag, to point: CGPoint, down: CGFloat, at time: TimeInterval) {
        guard let lift, lift.canChange, !lift.loads.isEmpty else {
            // Nothing to change here: the bar gives under the finger and comes back.
            bend.hold(at: min(max(down * 0.08, -7), 7))
            return
        }
        let up = drag.last.y - point.y
        let seconds = max(time - (drag.time ?? time), 1.0 / 240)
        drag.scrub.add(up: up, speed: up / seconds)
        // Touching it changes nothing by itself: a plan the plates can't make exactly stays as it reads.
        guard drag.scrub.steps != 0 || picked[lift.id] != nil else { return }
        let fits = pick(drag.from + drag.scrub.steps)
        if !fits, !drag.atEnd {
            cue.play(.bound)
        }
        drag.atEnd = !fits
    }

    func up(tapped: Bool) {
        defer {
            drag = nil
            restSeconds = 0
        }
        if tapped {
            if let lift {
                open?(lift)
            }
            return
        }
        guard let drag, drag.axis == .horizontal else { return }
        let across = drag.last.x - drag.start.x
        if abs(across) > Self.turn, facts.lifts.count > 1 {
            turn(by: across < 0 ? 1 : -1)
        } else {
            slide.target = 0
        }
    }

    /// A row of today's page: its lift comes to the bar.
    func point(_ id: String?) {
        guard let id, case let .exercise(exercise)? = TrainingWallTarget(id: id),
              let place = facts.lifts.firstIndex(where: { $0.exercise == exercise }), place != index else { return }
        turn(to: place)
        wake?()
    }

    /// Start: the bar jumps in the rack.
    func act() {
        bend.speed -= 46
        wake?()
    }

    func flush() {
        saving?.cancel()
        guard let change = unsaved else { return }
        unsaved = nil
        guard change.lift.planned.map({ abs($0 - change.weight) > 0.01 }) ?? true else { return }
        if save?(change.lift, change.weight) != true {
            // It didn't save, so the bar goes back to what the plan says.
            picked[change.lift.id] = nil
            settleOn(animated: true)
        }
    }

    // MARK: Motion

    func arrive() {
        arrival = 0
        quiet()
        spread()
        bend.speed -= 10
    }

    /// The plates wait out on the sleeves and slide home as the bar rolls in.
    private func spread() {
        for place in plates.indices {
            plates[place].slide.value = 90 + Double(place) * 40
        }
    }

    func step(_ seconds: Double, calm: Bool) -> KeystoneMotion {
        if calm {
            arrival = 1
            number.settle()
            bend.value = drag == nil ? 0 : bend.value
            bend.settle()
            if drag == nil {
                slide.target = 0
            }
            slide.settle()
            for place in plates.indices {
                plates[place].slide.settle()
            }
            plates.removeAll { $0.isGone }
            if drag == nil {
                // Nothing will tick again, so a pause stands in for coming to rest.
                saveSoon(after: .milliseconds(700))
            }
            return .still
        }
        arrival = min(arrival + seconds / Self.arrivalSeconds, 1)
        number.step(seconds)
        if drag == nil {
            bend.target = 0
        }
        bend.step(seconds)
        slide.step(seconds)
        for place in plates.indices {
            plates[place].slide.step(seconds)
        }
        plates.removeAll { $0.isGone && $0.slide.value > DeckPlate.off }
        guard isResting else { return .moving }
        if drag != nil {
            // His finger is down but still: nothing is drawn until it moves.
            return .still
        }
        rest()
        guard unsaved != nil else { return .still }
        restSeconds += seconds
        guard restSeconds >= Self.saveAfter else { return .moving }
        saveSoon()
        return .still
    }

    private var isResting: Bool {
        arrival >= 1 && number.isResting(within: 0.05) && bend.isResting(within: 0.04) && slide.isResting(within: 0.1)
            && plates.allSatisfy { !$0.isGone && $0.slide.isResting(within: 0.1) }
    }

    private func rest() {
        number.settle()
        bend.settle()
        slide.settle()
        for place in plates.indices {
            plates[place].slide.settle()
        }
    }

    /// After this frame is drawn, never in it.
    private func saveSoon(after pause: Duration = .zero) {
        guard unsaved != nil else { return }
        saving?.cancel()
        saving = Task { @MainActor [weak self] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled, let self, drag == nil else { return }
            flush()
        }
    }
}

/// One plate on each side, sliding on its sleeve.
struct DeckPlate: Equatable {
    let size: Double
    /// Points out from its place.
    var slide: KeystoneSpring
    private(set) var isGone = false

    /// Past here it has left the sleeve.
    static let off = 128.0

    init(size: Double, order: Int) {
        self.size = size
        slide = KeystoneSpring(130 + Double(order) * 46, stiffness: 150, damping: 17)
        slide.target = 0
    }

    mutating func leave() {
        isGone = true
        slide.target = 150
        slide.speed += 220
    }
}
