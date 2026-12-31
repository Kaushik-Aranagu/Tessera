import SwiftUI

/// A note lifted off the wall by hand (sheet 431): it hangs above his finger, and when he lets go it shrinks into the
/// note under it, or goes back to its place. Plain numbers, moved by the wall's own clock.
struct WallCarry {
    /// The note under his finger.
    struct Place: Equatable {
        let id: String
        let name: String
        let middle: CGPoint
    }

    let id: String
    let name: String
    private let from: CGPoint
    var at: CGPoint
    var over: Place?
    private(set) var isLanding = false
    private var lift = KeystoneSpring(0, stiffness: 300, damping: 24)
    private var landing = KeystoneSpring(0, stiffness: 210, damping: 27)

    /// How long he stands still before a word lifts, and how far a finger may drift and still be standing.
    static let hold = Duration.seconds(0.42)
    static let still: CGFloat = 8
    /// How far above the finger the word hangs, so he can read it.
    private static let above: CGFloat = 46
    private static let fontSize: CGFloat = 28
    private static let widest: CGFloat = 260
    /// Room to draw the word past the wall's own edges.
    static let bleed = EdgeInsets(top: 64, leading: 24, bottom: 24, trailing: 24)

    init(id: String, name: String, from: CGPoint, at: CGPoint) {
        self.id = id
        self.name = name
        self.from = from
        self.at = at
        lift.target = 1
    }

    @MainActor
    static func name(_ text: String) -> String {
        LogWindow.shortName(text) ?? text
    }

    var line: String {
        over.map { "Put it on \($0.name)" } ?? "Carry it to another note"
    }

    /// How much of the word stays in its place on the wall.
    var left: Double {
        1 - 0.8 * min(max(lift.value, 0), 1) * (1 - min(max(landing.value, 0), 1))
    }

    var hasLanded: Bool {
        isLanding && landing.isResting(within: 0.01)
    }

    mutating func letGo() {
        isLanding = true
        landing.target = 1
    }

    /// Whether it still moves.
    mutating func step(_ seconds: Double, calm: Bool) -> Bool {
        if calm {
            lift.settle()
            landing.settle()
            return false
        }
        lift.step(seconds)
        landing.step(seconds)
        return !lift.isResting(within: 0.004) || !landing.isResting(within: 0.01)
    }

    /// Where the word's middle is now.
    var middle: CGPoint {
        let up = min(max(lift.value, 0), 1), down = min(max(landing.value, 0), 1)
        let held = CGPoint(x: at.x, y: at.y - Self.above * up)
        let end = over?.middle ?? from
        return CGPoint(x: held.x + (end.x - held.x) * down, y: held.y + (end.y - held.y) * down)
    }

    @MainActor
    func draw(_ context: inout GraphicsContext, look: KeystoneLook) {
        let word = context.resolve(Text(name.uppercased())
            .font(.custom("Figtree", fixedSize: Self.fontSize).weight(.black))
            .tracking(-0.01 * Self.fontSize)
            .foregroundStyle(look.ink))
        let size = word.measure(in: CGSize(width: 2000, height: 200))
        let down = min(max(landing.value, 0), 1)
        let scale = min(1, Self.widest / max(size.width, 1)) * (0.8 + 0.2 * lift.value) * (1 - 0.6 * down)
        // The whole word stays on the page, however near the edge his finger is.
        let half = size.width * scale / 2
        let slot = LandingKeystone<EmptyView>.size
        var page = context
        page.opacity = min(max(lift.value, 0), 1) * (1 - down)
        page.translateBy(x: min(max(middle.x, half - look.reach), slot.width + look.reach - half), y: middle.y)
        page.rotate(by: .degrees(-3 * (1 - down)))
        page.scaleBy(x: scale, y: scale)
        page.draw(word, at: .zero, anchor: .center)
    }

    /// "Garage, note, linked to Lamp repair".
    static func spoken(_ brick: WallBrick, words: [WallWord]) -> String {
        let linked = words.first { $0.id == brick.wordID }?.linked ?? []
        let note = "\(brick.text.capitalized), note"
        return linked.isEmpty ? note : "\(note), linked to \(linked.formatted(.list(type: .and)))"
    }
}

/// What two linked notes share: a color on the wall, and a line when they are joined.
enum WallLinks {
    /// Whose color each note takes, by id, from the notes each one links to. A whole group takes one color: that of
    /// the note the others were put on. A note that shares with nobody isn't in it.
    static func sharing(_ links: [String: [String]]) -> [String: String] {
        var near: [String: Set<String>] = [:]
        var landedOn: [String: Int] = [:]
        for (id, others) in links {
            for other in others where other != id {
                near[id, default: []].insert(other)
                near[other, default: []].insert(id)
                landedOn[other, default: 0] += 1
            }
        }
        var takes: [String: String] = [:]
        var seen: Set<String> = []
        for start in near.keys.sorted() where !seen.contains(start) {
            var group: [String] = []
            var open = [start]
            while let id = open.popLast() {
                guard seen.insert(id).inserted else { continue }
                group.append(id)
                open.append(contentsOf: near[id] ?? [])
            }
            // The one that was never put on another, then the one most were put on.
            let lead = group.min { one, other in
                let first = (links[one]?.isEmpty == false ? 1 : 0, -(landedOn[one] ?? 0), one)
                let second = (links[other]?.isEmpty == false ? 1 : 0, -(landedOn[other] ?? 0), other)
                return first < second
            }
            for id in group where id != lead {
                takes[id] = lead
            }
        }
        return takes
    }

    /// The most that stands whole beside Undo.
    private static let longest = 36

    static func line(_ first: String, _ second: String) -> String {
        ["\(first) and \(second), linked", "Linked to \(second)"].first { $0.count <= longest } ?? "Notes linked"
    }
}
