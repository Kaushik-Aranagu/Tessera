import Foundation
import Observation
import SwiftUI

extension EnvironmentValues {
    /// The word wall that leans, when the room has one.
    @Entry var leaningWall: LeaningWall?
}

/// The Log's centerpiece (sheet 407): the word wall as it was, leaning into the thumb. The row under it grows tall and
/// the word wide, the rest squeeze so every edge stays exact, and the caption reads the note's first line. Words are
/// stretched drawings, never laid out again.
///
/// Standing still on a note for 0.42 s lifts it (sheet 431, `WallCarry`): let go on another and the two are linked.
@MainActor
@Observable
final class LeaningWall: KeystonePiece {
    struct Placed {
        let brick: WallBrick
        let frame: CGRect
        let opacity: Double
    }

    private(set) var line: String?
    private(set) var cue = HapticCue()

    @ObservationIgnored var open: (@MainActor (String) -> Void)?
    /// The first note was put on the second, and has landed.
    @ObservationIgnored var join: (@MainActor (String, String) -> Void)?
    @ObservationIgnored var wake: (@MainActor () -> Void)?
    /// The note VoiceOver picked up, waiting for the one to link it with.
    private(set) var picked: String?

    /// The note in his hand, or on its way out of it.
    @ObservationIgnored private(set) var hand: WallCarry?
    @ObservationIgnored private var holding: Task<Void, Never>?
    @ObservationIgnored private var touched = CGPoint.zero
    /// The last touch carried a note, so it taught no reading.
    @ObservationIgnored private var carried = false
    /// The color each linked word takes from the one it shares with.
    @ObservationIgnored private var shared: [String: Int] = [:]

    @ObservationIgnored private(set) var bricks: [WallBrick] = []
    @ObservationIgnored private var words: [WallWord] = []
    /// The packed rows, top first, sorted once.
    @ObservationIgnored private var lines: [(top: CGFloat, members: [WallBrick], height: CGFloat)] = []
    /// Each brick's word as resolved for the scheme it was last drawn in.
    @ObservationIgnored private var drawn: [String: (text: GraphicsContext.ResolvedText, size: CGSize)] = [:]
    @ObservationIgnored private var drawnDark = false
    @ObservationIgnored private var size = CGSize.zero
    /// How far each row (by its top) and each brick has grown, 0 to 1.
    @ObservationIgnored private var rows: [CGFloat: KeystoneSpring] = [:]
    @ObservationIgnored private var grown: [String: KeystoneSpring] = [:]
    /// Where bricks stood before the wall last re-packed, and how far they are from there to here.
    @ObservationIgnored private var old: [String: CGRect] = [:]
    @ObservationIgnored private var room = KeystoneSpring(1, stiffness: 90, damping: 11)
    @ObservationIgnored private var selected: String?
    @ObservationIgnored private var letting: Task<Void, Never>?

    static let rowGrowth = 0.95
    static let wordGrowth = 0.5
    static let fade = 0.28

    func show(_ next: [WallWord], size: CGSize) {
        guard next != words || size != self.size else { return }
        let plain = next.map(\.unlinked)
        if size == self.size, plain == words.map(\.unlinked) {
            // Only the links changed: every word stays where it is.
            words = next
            share()
            wake?()
            return
        }
        let sorted = plain.sorted { $0.weight != $1.weight ? $0.weight > $1.weight : $0.id < $1.id }
        let fresh = WordWallMemo.pack(sorted, size: size)
        let before = Dictionary(uniqueKeysWithValues: placed().map { ($0.brick.id, $0.frame) })
        let changed = !bricks.isEmpty && size == self.size
        if hand?.isLanding != true {
            hand = nil
        }
        words = next
        self.size = size
        bricks = fresh
        share()
        lines = Dictionary(grouping: fresh) { $0.frame.minY }.sorted { $0.key < $1.key }.map { row in
            (row.key, row.value.sorted { $0.frame.minX < $1.frame.minX }, row.value.map(\.frame.height).max() ?? 0)
        }
        rows = [:]
        grown = [:]
        selected = nil
        line = nil
        old = changed ? before : [:]
        if changed {
            room = KeystoneSpring(0, stiffness: 90, damping: 11)
            room.target = 1
        }
        wake?()
    }

    private func share() {
        let own = Dictionary(bricks.map { ($0.wordID, $0.colorIndex) }, uniquingKeysWith: { first, _ in first })
        shared = Dictionary(uniqueKeysWithValues: words.compactMap { word in
            word.sharing.flatMap { own[$0] }.map { (word.id, $0) }
        })
        drawn = [:]
    }

    /// The color a word is drawn in: its own, or the one it shares.
    func colorIndex(of brick: WallBrick) -> Int {
        shared[brick.wordID] ?? brick.colorIndex
    }

    /// Every brick where it is now. Row tops, row ends and the wall's edges stay where the packing put them.
    func placed() -> [Placed] {
        guard let top = lines.first?.top else { return [] }
        let heights = lines.map(\.height)
        let leaned = lines.map { $0.height * (1 + Self.rowGrowth * (rows[$0.top]?.value ?? 0)) }
        let squeeze = heights.reduce(0, +) / max(leaned.reduce(0, +), 1)
        let most = min(max(grown.values.map(\.value).max() ?? 0, 0), 1)
        var y = top
        var all: [Placed] = []
        for (index, entry) in lines.enumerated() {
            let members = entry.members
            let height = leaned[index] * squeeze
            let widths = members.map { $0.frame.width * (1 + Self.wordGrowth * (grown[$0.id]?.value ?? 0)) }
            let fit = members.map(\.frame.width).reduce(0, +) / max(widths.reduce(0, +), 1)
            var x = members.first?.frame.minX ?? 0
            for (brick, width) in zip(members, widths) {
                var frame = CGRect(x: x, y: y, width: width * fit, height: height)
                x += width * fit + WordWallLayout.gap
                frame = moved(frame, of: brick.id)
                let own = min(max(grown[brick.id]?.value ?? 0, 0), 1)
                all.append(Placed(brick: brick, frame: frame, opacity: 1 - Self.fade * most * (1 - own)))
            }
            let gap = index + 1 < lines.count ? lines[index + 1].top - entry.top - heights[index] : 0
            y += height + gap
        }
        return all
    }

    /// On its way from the old packing: a word that was there slides, a new one drops in.
    private func moved(_ frame: CGRect, of id: String) -> CGRect {
        guard !old.isEmpty else { return frame }
        let along = room.value
        guard let from = old[id] else {
            return frame.offsetBy(dx: 0, dy: -(frame.maxY + 24) * (1 - along))
        }
        return CGRect(x: from.minX + (frame.minX - from.minX) * along, y: from.minY + (frame.minY - from.minY) * along,
                      width: from.width + (frame.width - from.width) * along,
                      height: from.height + (frame.height - from.height) * along)
    }

    // MARK: Touch

    /// The brick under a point of the wall as it was packed, so leaning never moves the finger's word away.
    func brick(at point: CGPoint) -> WallBrick? {
        let row = bricks.min { abs($0.frame.midY - point.y) < abs($1.frame.midY - point.y) }
        return bricks.filter { $0.frame.minY == row?.frame.minY }
            .min { abs($0.frame.midX - point.x) < abs($1.frame.midX - point.x) }
    }

    private func lean(toward brick: WallBrick?) {
        selected = brick?.id
        for other in bricks {
            var row = rows[other.frame.minY] ?? KeystoneSpring(0, stiffness: 190, damping: 22)
            row.target = other.frame.minY == brick?.frame.minY ? 1 : 0
            rows[other.frame.minY] = row
        }
        for other in bricks {
            var word = grown[other.id] ?? KeystoneSpring(0, stiffness: 190, damping: 22)
            word.target = other.id == brick?.id ? 1 : 0
            grown[other.id] = word
        }
        let word = words.first { $0.id == brick?.wordID }
        line = word.map { $0.firstLine.isEmpty ? $0.text : $0.firstLine }
    }

    func down(_ point: CGPoint) {
        letting?.cancel()
        land()
        carried = false
        touched = point
        lean(toward: brick(at: point))
        // Its own timer: the clock may be at rest under a still finger.
        holding?.cancel()
        holding = Task { [weak self] in
            try? await Task.sleep(for: WallCarry.hold)
            guard !Task.isCancelled else { return }
            self?.lift()
        }
    }

    func move(_ point: CGPoint, at _: TimeInterval) {
        if hand?.isLanding == false {
            carry(to: point)
            return
        }
        if hypot(point.x - touched.x, point.y - touched.y) > WallCarry.still {
            // Any movement before the hold is reading, for the rest of this touch.
            holding?.cancel()
        }
        let next = brick(at: point)
        guard next?.id != selected else { return }
        lean(toward: next)
        cue.play(.selection)
    }

    func up(tapped: Bool) {
        holding?.cancel()
        if hand?.isLanding == false {
            hand?.letGo()
            line = nil
            if hand?.over != nil {
                cue.play(.made)
            }
            letGo(after: .seconds(0.7))
            return
        }
        if tapped, let word = bricks.first(where: { $0.id == selected })?.wordID {
            open?(word)
        }
        letGo(after: tapped ? .zero : .seconds(1.5))
    }

    // MARK: Joining two notes

    /// The word he stands on comes off the wall, when there is another it could be put on.
    func lift() {
        guard hand == nil, words.count(where: \.joins) > 1,
              let brick = bricks.first(where: { $0.id == selected }), let word = joinable(brick) else { return }
        hand = WallCarry(id: word.id, name: WallCarry.name(word.text), from: brick.frame.middle, at: touched)
        carried = true
        line = hand?.line
        cue.play(.pickedUp)
        wake?()
    }

    private func carry(to point: CGPoint) {
        let isOverWall = CGRect(origin: .zero, size: size).insetBy(dx: -14, dy: -14).contains(point)
        let brick = isOverWall ? brick(at: point) : nil
        let place = brick.flatMap { brick in
            joinable(brick).flatMap { word in
                word.id == hand?.id ? nil
                    : WallCarry.Place(id: word.id, name: WallCarry.name(word.text), middle: brick.frame.middle)
            }
        }
        if place != hand?.over {
            lean(toward: place == nil ? nil : brick)
            if place != nil {
                cue.play(.selection)
            }
        }
        hand?.at = point
        hand?.over = place
        line = hand?.line
    }

    private func joinable(_ brick: WallBrick) -> WallWord? {
        words.first { $0.id == brick.wordID && $0.joins }
    }

    /// The hand is empty again. The link is made only now, once the word has settled on the other.
    private func land() {
        guard let done = hand else { return }
        hand = nil
        if done.isLanding, let over = done.over {
            join?(done.id, over.id)
        }
    }

    /// VoiceOver's way: pick a note, then the one to link it with.
    func pick(_ id: String?) {
        guard let id, let first = picked, first != id else {
            picked = picked == nil ? id : nil
            return
        }
        picked = nil
        join?(first, id)
    }

    private func letGo(after wait: Duration) {
        letting?.cancel()
        letting = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, let self else { return }
            lean(toward: nil)
            wake?()
        }
    }

    func point(_ id: String?) {
        let word = id?.replacingOccurrences(of: "note:", with: "")
        guard let brick = bricks.first(where: { $0.wordID == word && !$0.isHidden }) else { return }
        lean(toward: brick)
        letGo(after: .seconds(1.8))
        wake?()
    }

    func taught(_ travel: CGSize, seconds: Double) -> HintGesture? {
        if carried {
            return hand?.over == nil ? nil : .wallJoin
        }
        return hypot(travel.width, travel.height) < 8 && seconds < 0.4 ? HintGesture.wallOpen
            : HintGesture.way(travel, across: .wallLean, along: .wallLean)
    }

    func flush() {
        letting?.cancel()
        holding?.cancel()
        land()
        picked = nil
        lean(toward: nil)
    }

    // MARK: Motion

    func arrive() {
        rows = [:]
        grown = [:]
        selected = nil
        line = nil
        hand = nil
        wake?()
    }

    func step(_ seconds: Double, calm: Bool) -> KeystoneMotion {
        var moving = hand?.step(seconds, calm: calm) ?? false
        if hand?.hasLanded == true {
            land()
        }
        for key in rows.keys {
            if calm {
                rows[key]?.settle()
            } else {
                rows[key]?.step(seconds)
                moving = moving || rows[key]?.isResting(within: 0.004) == false
            }
        }
        for key in grown.keys {
            if calm {
                grown[key]?.settle()
            } else {
                grown[key]?.step(seconds)
                moving = moving || grown[key]?.isResting(within: 0.004) == false
            }
        }
        if calm {
            room.settle()
        } else if !old.isEmpty {
            room.step(seconds)
            moving = moving || !room.isResting(within: 0.004)
        }
        if calm || room.isResting(within: 0.004) {
            old = [:]
        }
        return moving ? .moving : .still
    }

    func draw(_ context: inout GraphicsContext, look: KeystoneLook) {
        let scheme: ColorScheme = look.dark ? .dark : .light
        if look.dark != drawnDark {
            drawnDark = look.dark
            drawn = [:]
        }
        for placed in placed() {
            let brick = placed.brick
            let word = drawn[brick.id] ?? {
                let text = context.resolve(Text(brick.text.uppercased())
                    .font(.custom("Figtree", fixedSize: brick.fontSize).weight(.black))
                    .tracking(-0.01 * brick.fontSize)
                    .foregroundStyle(WordWallView.color(colorIndex(of: brick), scheme: scheme)))
                return (text, text.measure(in: CGSize(width: 2000, height: 200)))
            }()
            drawn[brick.id] = word
            var page = context
            page.opacity = placed.opacity * (hand?.id == brick.wordID ? hand?.left ?? 1 : 1)
            page.translateBy(x: placed.frame.midX, y: placed.frame.midY)
            page.scaleBy(x: placed.frame.width / max(word.size.width, 1),
                         y: placed.frame.height / max(brick.frame.height, 1))
            page.draw(word.text, at: .zero, anchor: .center)
        }
        hand?.draw(&context, look: look)
    }
}

/// The leaning wall in the keystone slot, with one button per word for VoiceOver.
struct LeaningWallKeystone: View {
    let wall: LeaningWall
    let words: [WallWord]
    var open: @MainActor (String) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    /// At large text the caption under the wall sits higher, so the wall ends 8 pt above it.
    private var size: CGSize {
        let slot = LandingKeystone<EmptyView>.size
        return CGSize(width: slot.width, height: slot.height - (typeSize.isAccessibilitySize ? 8 : 0))
    }

    var body: some View {
        KeystoneStage(piece: wall, feature: LiveFeatures.leaningWall, accent: NotesRoomContent.violet,
                      bleed: WallCarry.bleed)
            .overlay(alignment: .topLeading) { spoken }
            .onChange(of: Shown(words: words, size: size), initial: true) { _, now in
                wall.open = open
                wall.show(now.words, size: now.size)
            }
    }

    private struct Shown: Equatable {
        var words: [WallWord]
        var size: CGSize
    }

    /// Carrying a note by hand, as two actions: pick it, then the one to link it with.
    @ViewBuilder
    private func linking(_ id: String) -> some View {
        let notes = words.filter(\.joins)
        if notes.count > 1, notes.contains(where: { $0.id == id }) {
            if let first = notes.first(where: { $0.id == wall.picked }) {
                Button(first.id == id ? "Don't link it" : "Link \(first.text) to this") { wall.pick(id) }
            } else {
                Button("Link to another note") {
                    wall.pick(id)
                    AccessibilityNotification.Announcement("Choose the other note").post()
                }
            }
        }
    }

    private var shown: [WallBrick] {
        let sorted = words.map(\.unlinked).sorted { $0.weight != $1.weight ? $0.weight > $1.weight : $0.id < $1.id }
        return WordWallMemo.pack(sorted, size: size).filter { !$0.isHidden }
    }

    private var spoken: some View {
        ZStack(alignment: .topLeading) {
            ForEach(shown) { brick in
                Color.clear
                    .frame(width: brick.frame.width, height: brick.frame.height)
                    .position(x: brick.frame.midX, y: brick.frame.midY)
                    .accessibilityElement()
                    .accessibilityLabel(WallCarry.spoken(brick, words: words))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { open(brick.wordID) }
                    .accessibilityActions { linking(brick.wordID) }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

private extension CGRect {
    var middle: CGPoint {
        CGPoint(x: midX, y: midY)
    }
}
