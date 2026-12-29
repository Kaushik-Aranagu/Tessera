import CoreText
import SwiftUI
import TesseraCore

// Sheet 397's keystone: the number that matters fills the whole 354 x 182 slot, and its unit and pick are each set to
// the full width that is left. What has no value yet is a dashed outline (sheet 396), so a room never claims a zero.

/// Real letter shapes, so a word can be drawn as an outline and set by its ink rather than its line box.
enum GlyphOutline {
    static func font(_ family: String, weight: Int, size: CGFloat) -> UIFont {
        let axis = 0x7767_6874 // 'wght'
        let descriptor = UIFontDescriptor(fontAttributes: [
            .family: family,
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [axis: weight],
        ])
        return UIFont(descriptor: descriptor, size: size)
    }

    /// The text's outline with its baseline at y 0 and its advance width.
    static func path(_ text: String, font: UIFont) -> (path: Path, width: CGFloat) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let whole = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            // A letter the face lacks comes from the font the system picked for it.
            let runFont = (attributes[kCTFontAttributeName] as? UIFont) ?? font
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var points = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &points)
            for index in 0 ..< count {
                // Core Text draws up; the screen draws down.
                var move = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: points[index].x, ty: -points[index].y)
                if let glyph = CTFontCreatePathForGlyph(runFont as CTFont, glyphs[index], &move) {
                    whole.addPath(glyph)
                }
            }
        }
        return (Path(whole), CTLineGetTypographicBounds(line, nil, nil, nil))
    }
}

/// The three texts placed by their ink in the slot. Pure geometry, so the tests hold it to the slot.
struct BlockLayout {
    struct Piece: Equatable {
        let path: Path
        let isKnown: Bool
    }

    static let slot = CGSize(width: 354, height: 182)
    static let figures: CGFloat = 178
    static let gap: CGFloat = 10
    static let most: CGFloat = 96
    static let least: CGFloat = 20

    let number: Piece
    let unit: Piece
    let pick: Piece?

    init(value: String?, unit unitText: String, pick pickText: String?, pickName: String?) {
        let text = value ?? "0"
        let word = pickText ?? pickName
        let one: CGFloat = 100
        let numberFont = GlyphOutline.font("Outfit", weight: 300, size: one)
        let numberPath = GlyphOutline.path(text, font: numberFont).path
        let unitPath = GlyphOutline.path(unitText, font: numberFont)
        let wordPath = word.map { GlyphOutline.path($0, font: GlyphOutline.font("Figtree", weight: 700, size: one)) }
        let ink = numberPath.boundingRect
        // The figures are 178 pt tall; a number so wide that the words fall under 20 pt gives way until they are 20.
        let figure = GlyphOutline.path("0", font: numberFont).path.boundingRect.height
        let tall = Self.figures / max(1, figure)
        let widest = max(unitPath.width, wordPath?.width ?? 0) * Self.least / one
        let room = max(40, Self.slot.width - Self.gap - widest)
        let scale = min(tall, room / max(1, ink.width))
        let foot = Self.slot.height - 2
        // A comma hangs below the figures, so the foot is the lowest ink.
        number = Piece(path: numberPath.applying(.init(translationX: -ink.minX, y: -ink.maxY))
            .applying(.init(scaleX: scale, y: scale)).applying(.init(translationX: 0, y: foot)), isKnown: value != nil)
        let x = ink.width * scale + Self.gap
        let left = Self.slot.width - x
        func set(_ item: (path: Path, width: CGFloat), max most: CGFloat = Self.most) -> Path {
            let box = item.path.boundingRect
            let scale = min(most, left / max(1, box.width) * one) / one
            return item.path.applying(.init(translationX: -box.minX, y: 0)).applying(.init(scaleX: scale, y: scale))
        }
        // The unit's top meets the number's top, and the pick's lowest ink meets its foot.
        let top = foot - ink.height * scale
        let unitSet = set(unitPath)
        let unitBox = unitSet.boundingRect
        unit = Piece(path: unitSet.applying(.init(translationX: x, y: top - unitBox.minY)), isKnown: true)
        pick = wordPath.map { wordPath in
            var placed = set(wordPath)
            // Never into the unit above it: a tall pair shares the height that is there.
            let free = foot - (top + unitBox.height) - 6
            if placed.boundingRect.height > free, free > 0 {
                let shrink = free / placed.boundingRect.height
                placed = placed.applying(.init(scaleX: shrink, y: shrink))
            }
            return Piece(path: placed.applying(.init(translationX: x, y: foot - placed.boundingRect.maxY)),
                         isKnown: pickText != nil)
        }
    }

    var pieces: [Piece] {
        [number, unit] + (pick.map { [$0] } ?? [])
    }
}

struct BlockKeystone: View {
    let block: PartBlock
    let accent: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The ink's level in the number: 1 is full. The first entry pours in from the foot (sheet 385's climb).
    @State private var level = 1.0

    var body: some View {
        let layout = BlockLayout(value: block.value, unit: block.unit, pick: block.pick, pickName: block.pickName)
        GeometryReader { proxy in
            let scale = min(proxy.size.width / BlockLayout.slot.width, proxy.size.height / BlockLayout.slot.height)
            ZStack(alignment: .topLeading) {
                ink(layout.number, accent).opacity(level < 1 ? 0.38 : 1)
                if level < 1 {
                    ink(layout.number, accent)
                        .mask(alignment: .bottom) {
                            Rectangle().frame(height: BlockLayout.slot.height * level)
                        }
                }
                ink(layout.unit, Theme.Colors.ink)
                if let pick = layout.pick {
                    ink(pick, Theme.Colors.Accent.chart)
                }
            }
            .frame(width: BlockLayout.slot.width, height: BlockLayout.slot.height, alignment: .topLeading)
            .scaleEffect(scale, anchor: .topLeading)
        }
        .onChange(of: block.value) { old, now in
            guard old == nil, now != nil, !reduceMotion else { return }
            level = 0
            withTesseraAnimation(.timingCurve(0.25, 0.6, 0.3, 1, duration: DrinkRun.seconds), reduceMotion: false) {
                level = 1
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(block.words)
        .accessibilityIdentifier("chart.block")
    }

    @ViewBuilder
    private func ink(_ piece: BlockLayout.Piece, _ color: Color) -> some View {
        if piece.isKnown {
            piece.path.fill(color)
        } else {
            piece.path.stroke(color, style: StrokeStyle(lineWidth: 1.5, dash: [4, 5]))
        }
    }
}

/// What it keeps, line by line: the last one's values, or in plain words what goes there (sheets 396 and 397).
struct DetailLines: View {
    let details: [TrackedReading.Detail]
    let pick: String?

    static let rowHeight: CGFloat = 32

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(details.enumerated()), id: \.offset) { _, detail in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    FitLine(forms: FitLine.cuts(detail.name), size: 17,
                            color: detail.value == nil ? Theme.Colors.ink : Theme.Colors.inkSecondary,
                            weight: detail.value == nil ? .semibold : .regular)
                        .frame(width: 96, alignment: .leading)
                    FitLine(forms: FitLine.cuts(detail.value ?? detail.hint), size: 17, color: color(detail),
                            weight: detail.value == nil ? .regular : .semibold)
                }
                .frame(height: Self.rowHeight, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(detail.value.map { "\(detail.name), \($0)" } ?? "\(detail.name), nothing yet")
            }
        }
        .padding(.top, 8)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func color(_ detail: TrackedReading.Detail) -> Color {
        guard let value = detail.value else { return Theme.Colors.inkSecondary }
        // The pick keeps one color wherever it shows.
        return value == pick ? Theme.Colors.Accent.chart : Theme.Colors.ink
    }
}
