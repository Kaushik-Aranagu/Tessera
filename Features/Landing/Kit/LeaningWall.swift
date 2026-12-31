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
    @ObservationIgnored var wake: (@MainActor () -> Void)?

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
        let sorted = next.sorted { $0.weight != $1.weight ? $0.weight > $1.weight : $0.id < $1.id }
        let fresh = WordWallMemo.pack(sorted, size: size)
        let before = Dictionary(uniqueKeysWithValues: placed().map { ($0.brick.id, $0.frame) })
        let changed = !bricks.isEmpty && size == self.size
        words = next
        self.size = size
        bricks = fresh
        lines = Dictionary(grouping: fresh) { $0.frame.minY }.sorted { $0.key < $1.key }.map { row in
            (row.key, row.value.sorted { $0.frame.minX < $1.frame.minX }, row.value.map(\.frame.height).max() ?? 0)
        }
        drawn = [:]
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
        lean(toward: brick(at: point))
    }

    func move(_ point: CGPoint, at _: TimeInterval) {
        let next = brick(at: point)
        guard next?.id != selected else { return }
        lean(toward: next)
        cue.play(.selection)
    }

    func up(tapped: Bool) {
        if tapped, let word = bricks.first(where: { $0.id == selected })?.wordID {
            open?(word)
        }
        letGo(after: tapped ? .zero : .seconds(1.5))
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
        hypot(travel.width, travel.height) < 8 && seconds < 0.4 ? HintGesture.wallOpen
            : HintGesture.way(travel, across: .wallLean, along: .wallLean)
    }

    func flush() {
        letting?.cancel()
        lean(toward: nil)
    }

    // MARK: Motion

    func arrive() {
        rows = [:]
        grown = [:]
        selected = nil
        line = nil
        wake?()
    }

    func step(_ seconds: Double, calm: Bool) -> KeystoneMotion {
        var moving = false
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
                    .foregroundStyle(WordWallView.color(brick.colorIndex, scheme: scheme)))
                return (text, text.measure(in: CGSize(width: 2000, height: 200)))
            }()
            drawn[brick.id] = word
            var page = context
            page.opacity = placed.opacity
            page.translateBy(x: placed.frame.midX, y: placed.frame.midY)
            page.scaleBy(x: placed.frame.width / max(word.size.width, 1),
                         y: placed.frame.height / max(brick.frame.height, 1))
            page.draw(word.text, at: .zero, anchor: .center)
        }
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
        KeystoneStage(piece: wall, feature: LiveFeatures.leaningWall, accent: NotesRoomContent.violet)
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

    private var spoken: some View {
        ZStack(alignment: .topLeading) {
            ForEach(WordWallMemo.pack(words.sorted { $0.weight != $1.weight ? $0.weight > $1.weight : $0.id < $1.id },
                                      size: size).filter { !$0.isHidden })
            { brick in
                Color.clear
                    .frame(width: brick.frame.width, height: brick.frame.height)
                    .position(x: brick.frame.midX, y: brick.frame.midY)
                    .accessibilityElement()
                    .accessibilityLabel("\(brick.text.capitalized), note")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { open(brick.wordID) }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}
