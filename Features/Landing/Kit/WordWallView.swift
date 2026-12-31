import SwiftUI
import TesseraCore
import UIKit

/// The keystone word wall (246): the room's own words, packed into bricks in capitals, tappable, alive in small
/// ways. Fills the keystone slot it is given. Reduce Motion: no moments, no re-pack, one still wall.
struct WordWallView: View {
    let words: [WallWord]
    var open: (String) -> Void
    /// The spoken name of a brick, e.g. "Plumber, note".
    var label: (WallWord) -> String = { $0.text.capitalized }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var generation = 0
    @State private var flipping: String?

    private static let light: [UInt32] = [
        0xB5452B, 0x1E6E77, 0x7A5A12, 0x5A3F8E, 0x2F6A8F, 0x8A4570,
        0x3F6B2A, 0x9A2541, 0x0F766E, 0x92400E, 0x1F4E8C, 0x1D1B19,
    ]
    private static let dark: [UInt32] = [
        0xF09A7E, 0x84C3C9, 0xE2C26A, 0xB4A3E6, 0x8DBAD6, 0xE3A3CB,
        0xA9D48A, 0xF08E9C, 0x5FD0C0, 0xF0B07A, 0x9DB8F0, 0xF1EEE9,
    ]

    private static let night: UInt32 = 0x9DA8FF
    private static let lake = [0, 1, 2, 3, 0, 1, 2, 3, 1, 0, 2, 1]

    @Environment(\.dynamicTypeSize) private var typeSize

    /// At large text the caption under the wall sits higher, so the wall ends 8 pt above it.
    var body: some View {
        wall.padding(.bottom, typeSize.isAccessibilitySize ? 8 : 0)
    }

    private var wall: some View {
        GeometryReader { proxy in
            let bricks = WordWallMemo.pack(arranged, size: proxy.size)
            ZStack(alignment: .topLeading) {
                ForEach(bricks) { brick in
                    Button { open(brick.wordID) } label: {
                        Text(brick.text.uppercased())
                            .font(.custom("Figtree", fixedSize: brick.fontSize).weight(.black))
                            .tracking(-0.01 * brick.fontSize)
                            .lineLimit(1)
                            .minimumScaleFactor(0.9)
                            .foregroundStyle(color(brick.colorIndex))
                            .frame(width: brick.frame.width, height: brick.frame.height)
                            .rotation3DEffect(.degrees(flipping == brick.id ? 360 : 0), axis: (x: 1, y: 0, z: 0))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .position(x: brick.frame.midX, y: brick.frame.midY)
                    .accessibilityLabel(label(words.first { $0.id == brick.wordID } ?? WallWord(
                        id: "",
                        text: brick.text,
                        weight: 0
                    )))
                    .accessibilityHint("Opens it")
                    .accessibilityHidden(brick.isHidden)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .tesseraAnimation(Theme.Motion.house, value: generation)
            .task(id: bricks.map(\.id)) { await moments(bricks) }
        }
    }

    /// The top words stay; the rest rotate one place every 40 s so the wall swaps a word and re-packs.
    private var arranged: [WallWord] {
        let sorted = words.sorted { $0.weight != $1.weight ? $0.weight > $1.weight : $0.id < $1.id }
        let anchors = Array(sorted.prefix(6))
        var rest = Array(sorted.dropFirst(6))
        if !rest.isEmpty {
            let shift = generation % rest.count
            rest = Array(rest[shift...] + rest[..<shift])
        }
        return anchors + rest
    }

    private func color(_ index: Int) -> Color {
        Self.color(index, scheme: scheme)
    }

    /// The color of a brick's slot, for a room that names one of its words elsewhere.
    static func color(_ index: Int, scheme: ColorScheme) -> Color {
        // In the Log's light the wall is its two colors and the two strongest of its picture (sheet 443).
        // By night the last of those is too deep for a small word, so a lighter blue stands in for it.
        if let half = Theme.Colors.half(of: .notes, isDark: scheme == .dark) {
            let four = [half.first, half.second, half.picture[0], scheme == .dark ? night : half.picture[3]]
            return Color(hex: four[lake[index % lake.count]])
        }
        return Color(hex: (scheme == .dark ? dark : light)[index % WordWallLayout.colorCount])
    }

    /// One flip every 5 s (0.8 s long); a swap and re-pack every 40 s. Nothing runs under Reduce Motion.
    private func moments(_ bricks: [WallBrick]) async {
        guard !reduceMotion, !bricks.isEmpty else { return }
        var tick = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(5))
            if Task.isCancelled {
                return
            }
            tick += 1
            if tick % 8 == 0 {
                withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) { generation += 1 }
                return
            }
            guard let pick = bricks.randomElement() else { continue }
            withAnimation(.easeInOut(duration: 0.8)) { flipping = pick.id }
            try? await Task.sleep(for: .seconds(0.8))
            flipping = nil
        }
    }
}

/// The last few walls packed, so a flip or a redraw never packs again.
@MainActor
enum WordWallMemo {
    private struct Key: Hashable {
        let words: [WallWord]
        let width: CGFloat
        let height: CGFloat
    }

    private static var kept: [Key: [WallBrick]] = [:]

    static func pack(_ words: [WallWord], size: CGSize) -> [WallBrick] {
        let key = Key(words: words, width: size.width, height: size.height)
        if let hit = kept[key] {
            return hit
        }
        let bricks = WordWallLayout.pack(words: words, size: size, advance: WordWallMeasure.advance)
        if kept.count > 12 {
            kept.removeAll()
        }
        kept[key] = bricks
        return bricks
    }
}

/// Width per point of font size, in Figtree Black capitals with the wall's tracking, cached.
enum WordWallMeasure {
    private nonisolated(unsafe) static var cache: [String: CGFloat] = [:]
    private static let lock = NSLock()

    static func advance(_ text: String) -> CGFloat {
        let key = text.uppercased()
        lock.lock()
        defer { lock.unlock() }
        if let hit = cache[key] {
            return hit
        }
        let descriptor = UIFontDescriptor(fontAttributes: [
            .family: "Figtree",
            .traits: [UIFontDescriptor.TraitKey.weight: UIFont.Weight.black],
        ])
        let font = UIFont(descriptor: descriptor, size: 100)
        let width = (key as NSString).size(withAttributes: [.font: font, .kern: -1.0]).width / 100
        cache[key] = width
        return width
    }
}
