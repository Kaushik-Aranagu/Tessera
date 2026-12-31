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
    /// The unit he reads the weights in. The bar and its plates are the same in both.
    private(set) var shown = MassUnit.kilograms

    /// Saves tonight's weight for a lift; false when it did not save. Set by the room.
    @ObservationIgnored var save: (@MainActor (DeckBarLift, Double) -> Bool)?
    /// Opens a lift's page. Set by the room.
    @ObservationIgnored var open: (@MainActor (DeckBarLift) -> Void)?
    /// A finger is on the unit, so it is likely to turn. Set by the room.
    @ObservationIgnored var willTurn: (@MainActor () -> Void)?
    /// He turned the unit: the rest of the app follows. Set by the room.
    @ObservationIgnored var turned: (@MainActor (MassUnit) -> Void)?
    @ObservationIgnored var wake: (@MainActor () -> Void)?

    // The motion, read by the drawing.
    @ObservationIgnored private(set) var number = KeystoneSpring(0, stiffness: 140, damping: 22)
    @ObservationIgnored private(set) var bend = KeystoneSpring(0, stiffness: 210, damping: 7.5)
    @ObservationIgnored private(set) var slide = KeystoneSpring(0, stiffness: 130, damping: 17)
    @ObservationIgnored private(set) var plates: [DeckPlate] = []
    /// The unit beside the number (sheet 426). The drawing says where it stands.
    @ObservationIgnored var unit = UnitTurn()
    /// 0 to 1 as the bar rolls in.
    @ObservationIgnored private(set) var arrival = 0.0

    @ObservationIgnored private var drag: Drag?
    /// The last touch was the unit's, which teaches none of the bar's own gestures.
    @ObservationIgnored private var wasUnit = false
    @ObservationIgnored private var shownLift: UUID?
    @ObservationIgnored private var focus: UUID?
    /// What he picked and hasn't been saved yet.
    @ObservationIgnored private var unsaved: (lift: DeckBarLift, weight: Double)?
    @ObservationIgnored private var restSeconds = 0.0
    @ObservationIgnored private var saving: Task<Void, Never>?

    /// A weight another screen has put on the bar, and what is on one side for it (`put`). Never saved.
    private var held: Held?
    /// How far his voice bends the bar now.
    @ObservationIgnored private var leaning = 0.0
    /// The last step was under Reduce Motion.
    @ObservationIgnored private var isCalm = false
    @ObservationIgnored private let rollsIn: Bool

    private struct Held: Equatable {
        var lift: UUID
        var weight: Double
        var side: [Double]
    }

    private struct Drag {
        var start: CGPoint
        var last: CGPoint
        var time: TimeInterval?
        var axis: ScrubFeel.Axis?
        var scrub = ScrubFeel.Drag(pitch: DeckBar.pitch)
        var from = 0
        var atEnd = false
        /// It started on the unit, so it turns the unit and nothing else.
        var isUnit = false
    }

    /// Points of finger for one weight.
    nonisolated static let pitch = 16.0
    /// Past this far across, the next lift comes.
    static let turn = 46.0
    static let arrivalSeconds = 0.7
    /// At rest this long, a new weight is saved.
    static let saveAfter = 0.35

    /// `rollsIn: false` is there at once: the bar that carries on from the Deck's into the workout.
    init(rollsIn: Bool = true) {
        self.rollsIn = rollsIn
        arrival = rollsIn ? 0 : 1
    }

    var lift: DeckBarLift? {
        facts.lifts.indices.contains(index) ? facts.lifts[index] : nil
    }

    func load(of lift: DeckBarLift) -> DeckBarLift.Load? {
        if let held, held.lift == lift.id {
            return DeckBarLift.Load(weight: held.weight, side: held.side)
        }
        let place = picked[lift.id] ?? lift.planned.map(lift.index(nearest:)) ?? 0
        return lift.loads.indices.contains(place) ? lift.loads[place] : nil
    }

    /// The weight on the bar: the plan's own number until he moves it, even one the plates can't make exactly.
    func weight(of lift: DeckBarLift) -> Double {
        if lift.kind == .body {
            return Double(lift.reps)
        }
        if let held, held.lift == lift.id {
            return held.weight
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
}

// MARK: - Facts

extension DeckBar {
    /// New facts from the room, and the lift whose page is open. What he sees now stays unless it is what changed.
    func show(_ next: DeckBarFacts, focus lifted: UUID?) {
        if next.shown != shown {
            // Changed somewhere else (Settings).
            shown = next.shown
            unit.turn(toOther: shown == .pounds, from: 1)
            if shownLift == nil {
                unit.settle()
            }
            wake?()
        }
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
            let isNext = !rollsIn && shownLift != nil && shownLift != lift?.id
            settleOn(animated: shownLift != nil && shownLift == lift?.id)
            if isNext {
                // In the workout the next lift comes in from the right.
                comeIn(from: 300)
            }
            if line != nil, line != DeckBarWords.turned, let lift, lift.id == current, lift.kind != .body {
                // Taken back or changed elsewhere: the caption says the weight that is on the bar now.
                line = against(weight(of: lift), lift)
            }
        }
        if lifted != focus {
            focus = lifted
            if let lifted, let place = facts.lifts.firstIndex(where: { $0.exercise == lifted }), place != index {
                turn(to: place)
            }
        }
    }

    private func against(_ weight: Double, _ lift: DeckBarLift) -> String {
        DeckBarWords.against(weight, last: lift.last, unit: lift.unit, shown: lift.read(in: shown))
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
}

// MARK: - Changing it

extension DeckBar {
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
        line = against(load.weight, lift)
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
        plates = []
        settleOn(animated: false)
        comeIn(from: forward ? 300 : -300)
        bend.speed -= 14 + 24 * heft
        if let lift, lift.kind != .body {
            line = against(weight(of: lift), lift)
        } else {
            line = nil
        }
        cue.play(.selection)
    }

    /// The bar starts out to one side, its plates still out on the sleeves.
    private func comeIn(from side: Double) {
        slide.value = side
        slide.target = 0
        slide.speed = 0
        for place in plates.indices {
            plates[place].slide.value = 70 + Double(place) * 34
        }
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

    /// The other unit, coming in from `side` (1 is the right). The plates stay where they are.
    func turnUnit(from side: Double = 1) {
        guard let lift, lift.canTurn else { return }
        let next: MassUnit = shown == .kilograms ? .pounds : .kilograms
        shown = next
        unit.turn(toOther: next == .pounds, from: side)
        line = next == .pounds ? DeckBarWords.turned : nil
        cue.play(.selection)
        wake?()
        turned?(next)
    }

    /// Another screen says what is on the bar (sheet 413, the workout): the plates slide and the bar gives. Nothing
    /// is saved, nothing is felt, and it works once the workout has started. `side` is one side's plates; without it,
    /// those of the nearest weight he can load.
    func put(_ weight: Double, side: [Double]? = nil) {
        guard let lift, lift.kind != .body else { return }
        let before = self.weight(of: lift)
        let nearest = lift.loads.isEmpty ? [] : lift.loads[lift.index(nearest: weight)].side
        let next = Held(lift: lift.id, weight: weight, side: side ?? nearest)
        guard next != held else { return }
        held = next
        number.target = weight
        rack(next.side)
        if abs(weight - before) > 0.01 {
            bend.speed -= 8 + 20 * heft
        }
        wake?()
    }

    /// His voice, 0 to 1: the bar bends a little with it. 0 lets it go. Nothing under Reduce Motion.
    func lean(_ amount: Double) {
        let next = isCalm ? 0 : min(max(amount, 0), 1) * Self.voiceBend
        // Too small a change to see isn't worth a drawing.
        guard next != leaning, next == 0 || abs(next - leaning) > 0.2 else { return }
        leaning = next
        wake?()
    }

    /// The most his voice bends the bar, in points.
    private static let voiceBend = 5.0
}

// MARK: - Touch

extension DeckBar {
    func down(_ point: CGPoint) {
        drag = Drag(start: point, last: point)
        restSeconds = 0
        wasUnit = lift?.canTurn == true && unit.holds(point)
        if wasUnit {
            drag?.isUnit = true
            willTurn?()
        }
    }

    func move(_ point: CGPoint, at time: TimeInterval) {
        guard var drag else { return }
        defer { self.drag = drag }
        let across = point.x - drag.start.x, down = point.y - drag.start.y
        if drag.isUnit {
            unit.follow(across)
            drag.last = point
            return
        }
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
        if let drag, drag.isUnit {
            let travel = CGSize(width: drag.last.x - drag.start.x, height: drag.last.y - drag.start.y)
            if let side = unit.release(travel, tapped: tapped) {
                turnUnit(from: side)
            }
            return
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

    func taught(_ travel: CGSize, seconds _: Double) -> HintGesture? {
        guard !wasUnit else { return nil }
        return HintGesture.way(travel, across: facts.lifts.count > 1 ? .deckLift : nil,
                               along: lift?.canChange == true ? .deckWeight : nil)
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
}

// MARK: - Motion

extension DeckBar {
    func arrive() {
        guard rollsIn else {
            arrival = 1
            rest()
            plates.removeAll { $0.isGone }
            return
        }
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
            isCalm = true
            leaning = 0
            arrival = 1
            number.settle()
            if drag == nil {
                bend.target = 0
                slide.target = 0
                unit.letGo()
            }
            unit.settle()
            bend.settle()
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
        isCalm = false
        arrival = min(arrival + seconds / Self.arrivalSeconds, 1)
        number.step(seconds)
        if drag == nil {
            bend.target = leaning
        }
        bend.step(seconds)
        slide.step(seconds)
        unit.step(seconds)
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
            && unit.isResting && plates.allSatisfy { !$0.isGone && $0.slide.isResting(within: 0.1) }
    }

    private func rest() {
        number.settle()
        bend.settle()
        slide.settle()
        unit.settle()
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
