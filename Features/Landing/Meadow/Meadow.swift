import Foundation
import Observation
import SwiftUI

/// The Watch's centerpiece (sheet 407): a meadow with one flower for each routine. Grass bends away from his finger,
/// holding a flower marks its routine done and rain opens it, and a moth rests on whatever is next.
///
/// Drawn in slot points (354 x 182). The board drew on a 402 wide page, 24 left of and 20 above the slot.
@MainActor
@Observable
final class Meadow: KeystonePiece {
    struct Blade {
        let x: Double
        let root: Double
        let height: Double
        let green: Int
        let half: Double
        let phase: Double
        var bend = 0.0
        var speed = 0.0
    }

    struct Plant {
        var open: KeystoneSpring
        var droop: KeystoneSpring
        var sway = KeystoneSpring(0, stiffness: 42, damping: 4.6)
    }

    struct Drop {
        var x: Double
        var y: Double
        var speed: Double
    }

    private(set) var facts = MeadowFacts()
    private(set) var selected: UUID?
    private(set) var cue = HapticCue()

    /// Marks a routine done once the rain has landed; false when it was not saved. Set by the room.
    @ObservationIgnored var done: (@MainActor (MeadowFlower) -> Bool)?
    /// Opens a routine's page. Set by the room.
    @ObservationIgnored var open: (@MainActor (MeadowFlower) -> Void)?
    /// The flower he has named, for the room's foot. Set by the room.
    @ObservationIgnored var name: (@MainActor (UUID) -> Void)?
    @ObservationIgnored var wake: (@MainActor () -> Void)?

    @ObservationIgnored private(set) var blades = Meadow.sow()
    @ObservationIgnored private(set) var plants: [UUID: Plant] = [:]
    @ObservationIgnored private(set) var drops: [Drop] = []
    @ObservationIgnored private(set) var mothX = KeystoneSpring(104, stiffness: 26, damping: 8)
    @ObservationIgnored private(set) var mothY = KeystoneSpring(50, stiffness: 26, damping: 8)
    /// Seconds since the room came in, which grows the meadow, and the wind's own clock.
    @ObservationIgnored private(set) var age = 0.0
    @ObservationIgnored private(set) var time = 0.0
    @ObservationIgnored private(set) var still = false
    @ObservationIgnored private(set) var finger: CGPoint?
    @ObservationIgnored private(set) var push = 0.0
    @ObservationIgnored private var start = CGPoint.zero
    @ObservationIgnored private var wandered = false
    @ObservationIgnored private var held = false
    @ObservationIgnored private var holding: Task<Void, Never>?
    /// Held or marked, rained on, and not yet saved.
    @ObservationIgnored private var unsaved: [MeadowFlower] = []
    @ObservationIgnored private var rained: Set<UUID> = []
    @ObservationIgnored private var saving: Task<Void, Never>?
    /// The routine whose page is open.
    @ObservationIgnored private var pointed: UUID?
    @ObservationIgnored private var lowPower = false

    /// How long on a flower before its routine is done.
    static let hold = Duration.seconds(0.6)
    static let ground = 156.0
    static let grown = 1.6
    private static let reach = 30.0

    /// Where each flower stands: spread evenly, five of them 72 points apart.
    static func x(_ index: Int, of count: Int) -> Double {
        -4 + 362 / Double(max(count, 1)) * (Double(index) + 0.5)
    }

    var line: String? {
        facts.flowers.first { $0.id == selected }?.caption
    }

    func show(_ next: MeadowFacts) {
        guard next != facts else { return }
        let before = Dictionary(uniqueKeysWithValues: facts.flowers.map { ($0.id, $0) })
        readPower()
        for (index, flower) in next.flowers.enumerated() {
            let waiting = unsaved.contains { $0.id == flower.id }
            let open = flower.bloom == .open || waiting ? 1.0 : 0
            let droop = flower.bloom == .thirsty && !waiting ? 1.0 : 0
            if plants[flower.id] == nil {
                plants[flower.id] = Plant(open: KeystoneSpring(open, stiffness: 26, damping: 6),
                                          droop: KeystoneSpring(droop, stiffness: 18, damping: 8))
            } else {
                plants[flower.id]?.open.target = open
                plants[flower.id]?.droop.target = droop
                if flower.bloom == .open, before[flower.id]?.bloom != .open, before[flower.id] != nil,
                   rained.remove(flower.id) == nil
                {
                    rain(on: Self.x(index, of: next.flowers.count))
                }
            }
        }
        facts = next
        rest()
        wake?()
    }

    private func readPower() {
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    /// Holding it, or VoiceOver's Done: rain falls and it opens, and it is saved when the rain has landed.
    func markDone(_ flower: MeadowFlower) {
        guard flower.bloom != .open, !unsaved.contains(where: { $0.id == flower.id }),
              let index = facts.flowers.firstIndex(where: { $0.id == flower.id }) else { return }
        unsaved.append(flower)
        rained.insert(flower.id)
        plants[flower.id]?.open.target = 1
        plants[flower.id]?.droop.target = 0
        rain(on: Self.x(index, of: facts.flowers.count))
        cue.play(.done)
        wake?()
    }

    /// Never inside a frame. A pause stands in for the rain where nothing moves.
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
        let waiting = unsaved
        unsaved = []
        for flower in waiting where done?(flower) != true {
            rained.remove(flower.id)
            plants[flower.id]?.open.target = 0
            plants[flower.id]?.droop.target = flower.bloom == .thirsty ? 1 : 0
            wake?()
        }
    }

    /// The moth's place: over its flower's head.
    private func rest() {
        guard let index = facts.flowers.firstIndex(where: { $0.id == (selected ?? facts.moth) }) else { return }
        mothX.target = Self.x(index, of: facts.flowers.count) + 9
        mothY.target = Self.ground - facts.flowers[index].height - 12
    }

    private func rain(on x: Double) {
        drops = (0 ..< 26).map { index in
            let spread = Self.noise(Double(index) + 3)
            return Drop(x: x + (spread - 0.5) * 44, y: -30 - Self.noise(Double(index) * 3) * 70,
                        speed: 170 + Self.noise(Double(index)) * 60)
        }
    }

    // MARK: Touch

    private func nearest(_ x: Double) -> Int? {
        let count = facts.flowers.count
        return facts.flowers.indices.min { abs(Self.x($0, of: count) - x) < abs(Self.x($1, of: count) - x) }
    }

    func down(_ point: CGPoint) {
        start = point
        finger = point
        wandered = false
        held = false
        readPower()
        arm(at: point)
    }

    func move(_ point: CGPoint, at _: TimeInterval) {
        guard let last = finger else { return }
        push = min(max((point.x - last.x) / 6, -1.4), 1.4)
        finger = point
        guard hypot(point.x - start.x, point.y - start.y) > 8 else { return }
        wandered = true
        holding?.cancel()
        if let index = nearest(point.x), facts.flowers[index].id != selected {
            selected = facts.flowers[index].id
            rest()
            cue.play(.selection)
        }
    }

    func up(tapped: Bool) {
        holding?.cancel()
        finger = nil
        if tapped, !held, let index = nearest(start.x) {
            let flower = facts.flowers[index]
            if flower.id == selected {
                open?(flower)
            } else {
                selected = flower.id
                plants[flower.id]?.sway.speed += 5
                rest()
                name?(flower.id)
                cue.play(.selection)
            }
        } else if wandered, let selected {
            name?(selected)
        }
    }

    /// The hint is about holding: a touch that stayed long enough.
    func taught(_: CGSize, seconds _: Double) -> HintGesture? {
        held ? .meadowHold : nil
    }

    private func arm(at point: CGPoint) {
        holding?.cancel()
        guard let index = nearest(point.x),
              abs(Self.x(index, of: facts.flowers.count) - point.x) < Self.reach,
              facts.flowers[index].bloom != .open else { return }
        let flower = facts.flowers[index]
        holding = Task { [weak self] in
            try? await Task.sleep(for: Self.hold)
            guard !Task.isCancelled, let self, finger != nil, !wandered else { return }
            held = true
            selected = flower.id
            markDone(flower)
        }
    }

    /// A routine's page opened or closed. The same one again changes nothing.
    func point(_ id: String?) {
        let next = id.flatMap(UUID.init(uuidString:))
        guard next != pointed else { return }
        pointed = next
        selected = next
        if let next {
            plants[next]?.sway.speed += 5
        }
        rest()
        wake?()
    }

    /// Leaving: the named flower lets go, and anything still in the rain is saved.
    func flush() {
        holding?.cancel()
        finger = nil
        selected = pointed
        saving?.cancel()
        save()
    }

    // MARK: Motion

    func arrive() {
        age = 0
        selected = pointed
        drops = []
        readPower()
        rest()
        mothX.hold(at: 406)
        mothY.hold(at: 10)
        rest()
        wake?()
    }

    func step(_ seconds: Double, calm: Bool) -> KeystoneMotion {
        still = calm || lowPower
        if calm {
            age = Self.grown
            drops = []
            push = 0
            mothX.settle()
            mothY.settle()
            for id in plants.keys {
                plants[id]?.open.settle()
                plants[id]?.droop.settle()
                plants[id]?.sway.hold(at: 0)
            }
            bendGrass(seconds, calm: true)
            saveSoon(after: .milliseconds(700))
            return .still
        }
        age = min(age + seconds, Self.grown)
        time += still ? 0 : seconds
        push *= pow(0.9, seconds * 60)
        mothX.step(seconds)
        mothY.step(seconds)
        var settling = age < Self.grown || !mothX.isResting(within: 0.5) || !drops.isEmpty
        for id in plants.keys {
            guard var plant = plants[id] else { continue }
            plant.open.step(seconds)
            plant.droop.step(seconds)
            plant.sway.target = sway(of: id)
            plant.sway.step(seconds)
            settling = settling || !plant.open.isResting(within: 0.01) || !plant.droop.isResting(within: 0.01)
                || !plant.sway.isResting(within: 0.02)
            plants[id] = plant
        }
        settling = bendGrass(seconds, calm: false) || settling
        drops = drops.compactMap { drop in
            var drop = drop
            drop.speed += 500 * seconds
            drop.y += drop.speed * seconds
            return drop.y < 154 ? drop : nil
        }
        if drops.isEmpty {
            saveSoon()
        }
        if settling {
            return .moving
        }
        return still ? .still : .ambient
    }

    private func sway(of id: UUID) -> Double {
        guard let finger, let index = facts.flowers.firstIndex(where: { $0.id == id }) else { return 0 }
        let x = Self.x(index, of: facts.flowers.count)
        return exp(-pow((x - finger.x) / 34, 2)) * ((x < finger.x ? -1 : 1) * 0.4 + push * 0.5)
    }

    /// True while any blade is still on its way.
    @discardableResult
    private func bendGrass(_ seconds: Double, calm: Bool) -> Bool {
        var moving = false
        // A late frame is worked out in slices, so a blade never flies off.
        let slices = max(1, Int((seconds / KeystoneSpring.slice * 0.5).rounded(.up)))
        let part = seconds / Double(slices)
        for index in blades.indices {
            var blade = blades[index]
            var to = 0.0
            if let finger {
                let near = exp(-pow((blade.x - finger.x) / Self.reach, 2))
                to = near * ((blade.x < finger.x ? -0.75 : 0.75) + push * 0.7)
            }
            if calm {
                blade.bend = to
                blade.speed = 0
            } else {
                for _ in 0 ..< slices {
                    blade.speed += ((to - blade.bend) * 70 - blade.speed * 6.5) * part
                    blade.bend += blade.speed * part
                }
                moving = moving || abs(blade.speed) > 0.05 || abs(to - blade.bend) > 0.01
            }
            blades[index] = blade
        }
        return moving
    }
}

// MARK: - Sowing

extension Meadow {
    static func noise(_ value: Double) -> Double {
        let raw = sin(value * 127.1 + 311.7) * 43758.5453
        return raw - raw.rounded(.down)
    }

    private static func smooth(_ value: Double) -> Double {
        let held = min(max(value, 0), 1)
        return held * held * (3 - 2 * held)
    }

    /// 520 blades, the same every time, thinning toward the edges.
    private static func sow() -> [Blade] {
        (0 ..< 520).map { index in
            let number = Double(index)
            let x = 6 + 390 * (number * 0.618034).truncatingRemainder(dividingBy: 1)
            let random = noise(number * 3.7)
            let edge = smooth((x - 4) / 60) * smooth((398 - x) / 60)
            let row = number / 520
            let tall = 30 + random * 44 + 18 * sin(x * 0.045 + 1) + (1 - row) * 24
            return Blade(x: x - 24, root: 152 + row * 13, height: tall * (0.35 + 0.65 * edge),
                         green: min(3, Int(row * 2.4 + noise(number * 8.1) * 1.7)),
                         half: 1.3 + noise(number * 5.5) * 1.7, phase: noise(number * 1.9) * 6)
        }
    }
}
