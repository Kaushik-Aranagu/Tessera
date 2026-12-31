import Foundation

/// Swiping a unit turns it (sheet 426): kg to lb, first on the Deck's bar. The unit follows the finger, lets go and
/// comes back as the other one, and the number rolls with it. A way of looking: nothing stored changes.
///
/// Pure motion with no idea of what it turns, so another room's unit can use it as it is. The drawing says where the
/// unit stands (`spot`), and the one that draws steps it.
struct UnitTurn: Equatable {
    /// How far the unit has gone sideways.
    private(set) var slide = KeystoneSpring(0, stiffness: 240, damping: 20)
    /// 0 is the unit things are kept in, 1 the other one.
    private(set) var part = KeystoneSpring(0, stiffness: 150, damping: 19)
    /// The unit's left end on its baseline, as last drawn; nil when there is none to turn.
    var spot: CGPoint?

    /// The farthest it follows a finger.
    static let reach = 40.0
    /// Past this, letting go turns it.
    static let commit = 20.0
    /// Less than this is a tap, which turns it too.
    static let still = 6.0
    /// Out here the unit can no longer be seen.
    static let gone = 34.0

    /// Whether a touch that starts at `point` is the unit's.
    func holds(_ point: CGPoint) -> Bool {
        guard let spot else { return false }
        return point.x > spot.x - 10 && point.x < spot.x + 64 && point.y > spot.y - 46 && point.y < spot.y + 16
    }

    mutating func follow(_ across: Double) {
        slide.hold(at: min(max(across, -Self.reach), Self.reach))
    }

    /// The finger left. Which side the other unit comes in from, or nil when it stays as it was.
    mutating func release(_ travel: CGSize, tapped: Bool) -> Double? {
        if tapped || hypot(travel.width, travel.height) < Self.still || abs(travel.width) > Self.commit {
            return travel.width < 0 ? 1 : -1
        }
        slide.target = 0
        return nil
    }

    /// Turns to the kept unit or the other one, coming in from `side`.
    mutating func turn(toOther: Bool, from side: Double) {
        part.target = toOther ? 1 : 0
        slide.value = side * Self.gone
        slide.target = 0
        slide.speed = 0
    }

    mutating func step(_ seconds: Double) {
        slide.step(seconds)
        part.step(seconds)
    }

    mutating func letGo() {
        slide.target = 0
    }

    mutating func settle() {
        slide.settle()
        part.settle()
    }

    var isResting: Bool {
        slide.isResting(within: 0.1) && part.isResting(within: 0.002)
    }

    /// Whether the number is still on its way from one unit to the other.
    var isRolling: Bool {
        !part.isResting(within: 0.002)
    }

    /// How much of the unit is seen, 0 to 1.
    var seen: Double {
        min(max(1 - abs(slide.value) / Self.gone, 0), 1)
    }
}

/// The page around a unit that was just turned: for a moment, the words that change roll over one after another from
/// the top, 30 ms apart, where any other change of facts simply takes its place.
@MainActor
enum UnitTurnPage {
    static let step = 0.03
    static let seconds = 0.32
    private static var until = Date.distantPast

    static func begin(now: Date = .now) {
        until = now.addingTimeInterval(0.6)
    }

    static func isOn(now: Date = .now) -> Bool {
        now < until
    }
}
