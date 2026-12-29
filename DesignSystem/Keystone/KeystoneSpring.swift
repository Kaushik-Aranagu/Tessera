import Foundation

/// A number with weight: a spring at mass 1, stepped by the keystone's clock (sheet 407). Pure, so its feel is
/// pinned by tests and it costs nothing at rest.
struct KeystoneSpring: Equatable {
    var value: Double
    var target: Double
    var speed = 0.0
    let stiffness: Double
    let damping: Double

    init(_ value: Double, stiffness: Double = 170, damping: Double = 20) {
        self.value = value
        target = value
        self.stiffness = stiffness
        self.damping = damping
    }

    /// The longest slice of a frame that is worked out at once: a late frame never makes the spring jump or blow up.
    static let slice = 1.0 / 120

    mutating func step(_ seconds: Double) {
        guard seconds > 0, !isResting(within: 0) else { return }
        let count = max(1, Int((seconds / Self.slice).rounded(.up)))
        let part = seconds / Double(count)
        for _ in 0 ..< count {
            speed += ((target - value) * stiffness - speed * damping) * part
            value += speed * part
        }
    }

    /// Close enough to its end, and slow enough, that nobody could see the rest.
    func isResting(within grain: Double = 0.05) -> Bool {
        abs(target - value) <= grain && abs(speed) <= grain * 10
    }

    /// Straight to the end (Reduce Motion, and the last frame of a move).
    mutating func settle() {
        value = target
        speed = 0
    }

    /// Follows a finger: there at once, with nothing left to spring.
    mutating func hold(at value: Double) {
        self.value = value
        target = value
        speed = 0
    }
}
