import Foundation
import Observation
import SwiftUI

/// The Lookout's centerpiece (sheet 407): the night pulled across the glass. His finger moves the hour, and the sky
/// behind the whole page, the degrees and the rain follow it; let go, and it comes back to now. Rain gathers on the
/// glass as beads that his finger wipes away.
///
/// It belongs to the room's driver, so a new forecast never restarts it. Nothing here is ever saved.
@MainActor
@Observable
final class LookoutGlass: KeystonePiece {
    private(set) var night = LookoutNight()
    private(set) var line: String?
    private(set) var cue = HapticCue()
    /// The hour he is looking at; 0 is now.
    private(set) var index = 0
    /// Between which two hours the sky behind the page is.
    private(set) var sky = Sky()

    /// Opens the hours. Set by the room.
    @ObservationIgnored var open: (@MainActor () -> Void)?
    @ObservationIgnored var wake: (@MainActor () -> Void)?

    // The motion, read by the drawing.
    @ObservationIgnored private(set) var hour = KeystoneSpring(0, stiffness: 90, damping: 18)
    @ObservationIgnored private(set) var arrival = 0.0
    @ObservationIgnored private(set) var beads = LookoutBead.all
    /// Seconds of falling rain; nil when nothing may move by itself.
    @ObservationIgnored private(set) var falling: Double? = 0

    @ObservationIgnored private var finger: CGPoint?
    @ObservationIgnored private var pull: (x: CGFloat, from: Double)?
    @ObservationIgnored private var focus: Int?
    @ObservationIgnored private var going: Task<Void, Never>?
    @ObservationIgnored private var saver = false
    @ObservationIgnored let calendar: Calendar

    /// The sky behind the page: `under` is whole, `over` lies on it by `amount`. Places among the night's points.
    struct Sky: Equatable {
        var under = 0
        var over = 0
        var amount = 0.0
    }

    /// Hours for one point of finger.
    static let hoursPerPoint = 0.05
    /// How long the hour he pulled to stays once he lets go.
    static let stay = 3.0
    /// VoiceOver reads slower than an eye.
    static let spokenStay = 12.0
    /// The finger wipes this far around it.
    static let wipe = 34.0
    static let arrivalSeconds = 0.9

    init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    // MARK: Facts

    /// A new forecast, and the hour whose page is open.
    func show(_ next: LookoutNight, focus open: Int?) {
        let open = open.flatMap { next.points.indices.contains($0) ? $0 : nil }
        if next != night {
            let was = night.points.indices.contains(index) ? night.points[index].date : nil
            night = next
            if index > 0 || pull != nil {
                // The same hour, wherever it now stands.
                let at = open == nil ? next.points.firstIndex { $0.date == was } : open
                pull = pull.map { ($0.x, min($0.from, next.span)) }
                hour.target = pull == nil ? offset(at ?? 0) : min(hour.target, next.span)
            }
            look()
            wake?()
        }
        guard open != focus else { return }
        focus = open
        going?.cancel()
        settle(on: open ?? 0)
        wake?()
    }

    private func offset(_ index: Int) -> Double {
        night.points.indices.contains(index) ? night.points[index].offset : 0
    }

    private func settle(on index: Int) {
        hour.target = offset(index)
        look()
    }

    /// Reads the hour the glass is going to: its word, its line, and one tick when a finger brought it there.
    private func look() {
        let next = night.nearest(to: hour.target)
        if next != index {
            index = next
            if pull != nil {
                cue.play(.selection)
            }
        }
        let words = night.outlook(next, calendar: calendar)
        if words != line {
            line = words
        }
    }

    /// An hour's row: the glass goes to that hour, and back to now after a while.
    func point(_ id: String?) {
        guard let place = LookoutRouting.hour(id), night.points.indices.contains(place), pull == nil else { return }
        settle(on: place)
        goBack(after: Self.stay)
        wake?()
    }

    /// Back to now, or to the hour whose page is open.
    func goBack() {
        going?.cancel()
        guard pull == nil else { return }
        settle(on: focus ?? 0)
        wake?()
    }

    private func goBack(after seconds: Double) {
        going?.cancel()
        going = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.goBack()
        }
    }

    /// One hour on or back, for VoiceOver.
    func turn(by hours: Int) {
        let next = min(max(index + hours, 0), max(night.points.count - 1, 0))
        guard next != index else { return }
        settle(on: next)
        wake?()
        goBack(after: Self.spokenStay)
    }

    // MARK: Finger

    func arrive() {
        arrival = 0
        saver = PowerState.isLowPower
        for at in beads.indices {
            beads[at].size = 0
        }
    }

    func down(_ point: CGPoint) {
        going?.cancel()
        saver = PowerState.isLowPower
        finger = point
        hour.hold(at: min(max(hour.value, 0), night.span))
        pull = (point.x, hour.value)
        look()
    }

    func move(_ point: CGPoint, at _: TimeInterval) {
        guard let pull else { return }
        finger = point
        // The first few points are still a tap.
        let across = Double(point.x - pull.x)
        hour.target = min(max(pull.from + across * Self.hoursPerPoint, 0), night.span)
        look()
    }

    func up(tapped: Bool) {
        pull = nil
        finger = nil
        // It rests on a whole hour, so the degrees are that hour's own.
        settle(on: night.nearest(to: hour.target))
        if tapped {
            open?()
        }
        if index != focus ?? 0 {
            goBack(after: Self.stay)
        }
    }

    /// He is leaving: it waits at now.
    func taught(_ travel: CGSize, seconds _: Double) -> HintGesture? {
        HintGesture.way(travel, across: .lookoutNight, along: nil)
    }

    func flush() {
        going?.cancel()
        guard pull == nil, index != focus ?? 0 else { return }
        settle(on: focus ?? 0)
    }

    // MARK: Motion

    func step(_ seconds: Double, calm: Bool) -> KeystoneMotion {
        if calm {
            hour.settle()
            arrival = 1
        } else {
            hour.step(seconds)
            arrival = min(arrival + seconds / Self.arrivalSeconds, 1)
            if hour.isResting(within: 0.004) {
                hour.settle()
            }
        }
        blendSky()
        let rain = night.rain(at: hour.value)
        let settling = gather(rain, seconds: seconds, calm: calm)
        let raining = rain > 0.02 && !calm && !saver
        falling = calm || saver ? nil : (falling ?? 0) + seconds
        if settling || arrival < 1 || !hour.isResting(within: 0) {
            return .moving
        }
        return raining ? .ambient : .still
    }

    /// Pinned to 40 steps, so the page's sky is laid out again only when the eye could see it.
    private func blendSky() {
        let place = night.place(at: hour.value)
        let under = Int(place)
        let amount = (LookoutNight.smooth((place - Double(under) - 0.15) / 0.7) * 40).rounded() / 40
        let next = Sky(under: under, over: min(under + 1, max(night.points.count - 1, 0)), amount: amount)
        if next != sky {
            sky = next
        }
    }

    /// Beads come and go with the rain, and slip away under the finger. True while any still changes.
    private func gather(_ rain: Double, seconds: Double, calm: Bool) -> Bool {
        var changing = false
        for at in beads.indices {
            var bead = beads[at]
            let wiped = finger.map { hypot(bead.x - $0.x, bead.y - $0.y) < Self.wipe } ?? false
            let want = !wiped && bead.turn < rain * 1.05 ? 1.0 : 0
            guard bead.size != want else { continue }
            let rate = wiped ? 24.0 : want > 0 ? 2.2 : 3.4
            bead.size += (want - bead.size) * (calm ? 1 : 1 - exp(-rate * seconds))
            if abs(want - bead.size) < 0.02 {
                bead.size = want
            }
            changing = changing || bead.size != want
            beads[at] = bead
        }
        return changing
    }
}

/// One bead of rain on the glass, in the slot's points.
struct LookoutBead: Equatable {
    var x: Double
    var y: Double
    /// Which of the ready-made images it is.
    var image: Int
    /// The rain (0 to 1) it needs before it shows.
    var turn: Double
    /// 0 to 1, as it gathers.
    var size = 0.0

    static let radii: [Double] = [2.2, 3, 4, 5.4, 7.2, 9.4]
    static let count = 150

    /// Spread by hand once and the same for ever: thinner toward the glass's top and foot, so it has no edge, and only
    /// the smallest beside the words.
    static let all: [LookoutBead] = {
        var made: [LookoutBead] = []
        var seed = 0
        while made.count < count {
            seed += 1
            let x = -18 + noise(seed * 3) * 390, y = -4 + noise(seed * 7 + 1) * 190
            let edge = min(y + 4, 186 - y) / 34
            guard noise(seed * 11 + 2) < edge else { continue }
            let byWords = (x < 134 && y > 6 && y < 92) || (x > 196 && y > 14 && y < 76) || y > 158
            let large = pow(noise(seed * 5 + 3), 2.4)
            let image = byWords ? (large > 0.5 ? 1 : 0) : min(Int(large * Double(radii.count)), radii.count - 1)
            made.append(LookoutBead(x: x, y: y, image: image, turn: noise(seed * 13 + 4)))
        }
        return made
    }()

    static func noise(_ seed: Int) -> Double {
        let wave = sin(Double(seed) * 127.1 + 311.7) * 43758.5453
        return wave - wave.rounded(.down)
    }
}
