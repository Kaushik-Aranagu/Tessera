import SwiftUI
import TesseraCore

// Sheet 284, level 1: the Page of a door. Rows split the block by rank weights so it is always full, the first row is
// always the biggest and no two rows are equal. Shared by every room (the Deck first); a room hands the shell
// `RankedPageData` and never draws a row itself. The layout is pure (`RankedLayout`), so the element suite, the stage
// and the view all place the same words.

extension Theme.Colors {
    /// The state colours of sheet 241, the same in every room: done green, late and thirsty wine, best and new gold,
    /// planned and automatic slate. Light then dark.
    enum RankInk {
        static var done: Color {
            Color(light: 0x25803D, dark: 0x8FC9A0)
        }

        static var late: Color {
            Color(light: 0x9A2541, dark: 0xEE8E9C)
        }

        static var best: Color {
            Color(light: 0x7E6A1E, dark: 0xD9C27A)
        }

        static var planned: Color {
            Color(light: 0x34506F, dark: 0xA7BCD6)
        }
    }
}

/// What a row's state colours it (sheet 284): none is ink.
enum RankState: String, Equatable, Sendable {
    case none, done, late, best, planned

    var color: Color? {
        switch self {
        case .none: nil
        case .done: Theme.Colors.RankInk.done
        case .late: Theme.Colors.RankInk.late
        case .best: Theme.Colors.RankInk.best
        case .planned: Theme.Colors.RankInk.planned
        }
    }
}

/// One row of a door page: a title, a value with its unit at half size, a sub line (only when the row is tall enough)
/// and a state. A private row carries only "Private workout"-style words: the room fills `title` and leaves the rest
/// empty, and `isPrivate` keeps it from ever being given a value.
struct LevelRow: Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    var value = ""
    var unit = ""
    var sub = ""
    var state: RankState = .none
    var isPrivate = false
    /// Money reads "about" small before the value.
    var about = false
}

/// The Page's payload: the rows in rank order, the room's colour, and the id of the "and N more" row when more rows
/// exist than the seven weights.
struct RankedPageData: Equatable {
    var rows: [LevelRow]
    var accent: Color
    /// A line to draw when the door holds nothing. Empty by default: the line under the title already says it.
    var empty = ""
    /// The id the last row carries when it stands for the rows past the sixth; nil shows the first seven.
    var moreID: String?
    /// A swipe right on a row opens `"swiped:<id>"` (the Galley's Groceries: it is in the bag).
    var swipes = false
    /// What that swipe does, as VoiceOver names it.
    var swipeName = "Done"
    /// A swipe left on a row is Not now. Off until the room does something with it, so no row swipes to nothing.
    var swipesLeft = false
}

/// One row placed: its rect in the Page's space and the sizes of its words.
struct LevelRowLayout: Equatable, Sendable {
    var rect: CGRect
    var titleSize: CGFloat
    var valueSize: CGFloat
    var unitSize: CGFloat
    var subSize: CGFloat
    var showsSub: Bool

    var titleLines: Int {
        // Two lines wherever two 17 pt lines fit, so a long name wraps before it goes tiny.
        rect.height >= min(titleSize * 2.3, 44) + (showsSub ? subSize * 1.3 : 0) ? 2 : 1
    }
}

enum RankedLayout {
    /// The rank weights, normalised over however many rows there are (at most seven).
    static let weights: [Double] = [1.7, 1.3, 1.08, 1, 0.94, 0.88, 0.84]
    static var maxRows: Int {
        weights.count
    }

    static let subSize: CGFloat = 13
    /// A sub line needs a row taller than this.
    static let subMinHeight: CGFloat = 40
    static let titleRatio: CGFloat = 0.36
    static let titleRange: ClosedRange<CGFloat> = 17 ... 34
    static let valueRatio: CGFloat = 0.82
    static let unitFloor: CGFloat = 10
    /// The mix of the room colour with ink for the first row (42% ink).
    static let firstRowInk = 0.42
    /// Gap between a title and its value.
    static let gap: CGFloat = 12

    /// The rows the Page draws: all of them up to seven; past seven, the first six and a last row that stands for the
    /// rest, so nothing is lost.
    static func shown(_ rows: [LevelRow], moreID: String?) -> [LevelRow] {
        guard rows.count > maxRows else { return rows }
        guard let moreID else { return Array(rows.prefix(maxRows)) }
        let rest = rows.count - (maxRows - 1)
        return Array(rows.prefix(maxRows - 1)) + [LevelRow(id: moreID, title: "\(rest) more", state: .planned)]
    }

    /// Row heights: the first `count` weights, normalised, so they add up to `total` exactly.
    static func heights(count: Int, total: CGFloat) -> [CGFloat] {
        let used = Array(weights.prefix(max(0, min(count, maxRows))))
        let sum = used.reduce(0, +)
        guard sum > 0 else { return [] }
        return used.map { total * CGFloat($0 / sum) }
    }

    /// Title size: 0.36 of the row height, between 17 and 34 pt.
    static func titleSize(rowHeight: CGFloat, ratio: CGFloat = titleRatio) -> CGFloat {
        min(max(rowHeight * ratio, titleRange.lowerBound), titleRange.upperBound)
    }

    /// How much Dynamic Type scales a row's words (close to UIFontMetrics' curve).
    static func typeScale(_ size: DynamicTypeSize) -> CGFloat {
        switch size {
        case .xSmall: 0.86
        case .small: 0.93
        case .medium: 0.96
        case .large: 1
        case .xLarge: 1.07
        case .xxLarge: 1.14
        case .xxxLarge: 1.21
        case .accessibility1: 1.32
        default: 1.32
        }
    }

    /// The rows placed in `frame`. `scale` is Dynamic Type's; `ratio` is the title-to-height ratio (a fix steps it
    /// down); `dropSubs` removes every sub line (accessibility sizes, or a fix).
    static func rows(count: Int, in frame: CGRect, scale: CGFloat = 1, ratio: CGFloat = titleRatio,
                     dropSubs: Bool = false) -> [LevelRowLayout]
    {
        var y = frame.minY
        return heights(count: count, total: frame.height).map { height in
            let base = titleSize(rowHeight: height, ratio: ratio)
            // Never taller than the row can hold, so rows never overlap whatever the size.
            let title = min(base * scale, height * 0.62)
            let value = title * valueRatio
            let unit = max(unitFloor, title * 0.41)
            let sub = subSize * min(scale, 1.2)
            let fitsSub = title * 1.25 + sub * 1.3 + 4 <= height
            let layout = LevelRowLayout(rect: CGRect(x: frame.minX, y: y, width: frame.width, height: height),
                                        titleSize: title, valueSize: value, unitSize: unit, subSize: sub,
                                        showsSub: !dropSubs && height > subMinHeight && fitsSub)
            y += height
            return layout
        }
    }

    /// The ink a row's title and value wear: its state colour, else (the first row) the room colour mixed 58% with
    /// ink, else ink.
    static func color(for row: LevelRow, index: Int, accent: Color) -> Color {
        if let state = row.state.color {
            return state
        }
        return index == 0 ? accent.mix(with: Theme.Colors.ink, by: firstRowInk) : Theme.Colors.ink
    }

    /// How the Page's rows move: 0.38 s each, 45 ms apart; while a layout merges the stagger tightens to 20 ms so the
    /// last row lands with the change's clock.
    static let rowSeconds = 0.38
    static let rowStagger = 0.045
    static let mergeStagger = 0.02

    static func stagger(merging: Bool) -> Double {
        merging ? mergeStagger : rowStagger
    }
}

// MARK: - The view

/// The Page of a door (level 1): rows fill the block exactly. Tap a row to open its item. Rows settle in from the top
/// down, 0.38 s each and 45 ms apart; a page that changes in place (state) does not move. Where the page says so, a
/// row swipes right (Done, or the room's word for it) and left (Not now).
struct RankedPage: View {
    let data: RankedPageData
    let settle: Bool
    let reduceMotion: Bool
    let start: Double
    let merging: Bool
    let open: (String) -> Void
    let notNow: (String) -> Void

    @State private var settled = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { proxy in
            let rows = RankedLayout.shown(data.rows, moreID: data.moreID)
            if rows.isEmpty {
                Text(data.empty)
                    .font(.custom("Figtree", size: 17).weight(.medium))
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .frame(width: proxy.size.width, height: min(proxy.size.height, 56), alignment: .topLeading)
            } else {
                let layouts = RankedLayout.rows(
                    count: rows.count,
                    in: CGRect(origin: .zero, size: proxy.size),
                    scale: RankedLayout.typeScale(typeSize),
                    dropSubs: typeSize.isAccessibilitySize
                )
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        SwipedRow(sides: row.id == data.moreID ? [] : data.sides, name: data.swipeName,
                                  open: { open(row.id) }, done: { open("swiped:\(row.id)") },
                                  notNow: { notNow(row.id) }) { tap in
                            LevelRowView(row: row, index: index, layout: layouts[index], accent: data.accent, open: tap)
                        }
                        .frame(height: layouts[index].rect.height)
                        .endsAboveTess()
                        .offset(y: settled || !settle ? 0 : -8)
                        .blur(radius: settled || !settle ? 0 : 2)
                        .opacity(settled || !settle ? 1 : 0)
                        .animation(rowAnimation(index), value: settled)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                // A row put off leaves, and the others take its room.
                .animation(data.swipesLeft && !reduceMotion
                    ? MotionPolicy.resolve(Theme.Motion.house, reduceMotion: false) : nil, value: rows.map(\.id))
            }
        }
        .onAppear { settled = true }
    }

    private func rowAnimation(_ index: Int) -> Animation? {
        guard settle else { return nil }
        let delay = start + Double(index) * RankedLayout.stagger(merging: merging)
        return MotionPolicy.resolve(.timingCurve(0.2, 0.8, 0.2, 1, duration: RankedLayout.rowSeconds).delay(delay),
                                    reduceMotion: reduceMotion)
    }
}

extension RankedPageData {
    /// The ways a row swipes.
    var sides: SwipeSides {
        var sides: SwipeSides = []
        if swipes {
            sides.insert(.leading)
        }
        if swipesLeft {
            sides.insert(.trailing)
        }
        return sides
    }
}

/// A row that follows the finger, through GestureKit's one policy: right does the page's verb, left is Not now. The
/// touch that swiped never opens the row as well.
private struct SwipedRow<Row: View>: View {
    let sides: SwipeSides
    let name: String
    let open: () -> Void
    let done: () -> Void
    let notNow: () -> Void
    @ViewBuilder let row: (_ tap: @escaping () -> Void) -> Row

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pull: CGFloat = 0
    @State private var swiped = false
    @State private var cue = HapticCue()

    var body: some View {
        let tapped = row {
            guard !swiped else { return }
            open()
        }
        if sides.isEmpty {
            tapped
        } else {
            tapped
                .offset(x: pull)
                .rowSwipe(sides, limit: 150, onEvent: swipe)
                .tesseraFeedback(cue)
                .accessibilityActions {
                    if sides.contains(.leading) {
                        Button(name, action: done)
                    }
                    if sides.contains(.trailing) {
                        Button("Not now", action: notNow)
                    }
                }
        }
    }

    /// Back to its place; with Reduce Motion it is simply there.
    private func comeHome() {
        guard !reduceMotion else { pull = 0; return }
        withTesseraAnimation(Theme.Motion.house, reduceMotion: false) { pull = 0 }
    }

    private func swipe(_ event: RowSwipeEvent) {
        switch event {
        case let .pulled(value):
            swiped = true
            pull = value
        case let .committed(side):
            cue.play(side == .leading ? .done : .selection)
            if side == .leading {
                done()
            } else {
                notNow()
            }
            comeHome()
        case .cancelled:
            comeHome()
        case .ended:
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                swiped = false
            }
        case .armed, .disarmed:
            break
        }
    }
}

/// One row: title (and a sub line under it when the row is tall enough) on the left, the value and its unit on the
/// right. A value never wraps; the title yields to it.
private struct LevelRowView: View {
    let row: LevelRow
    let index: Int
    let layout: LevelRowLayout
    let accent: Color
    let open: () -> Void

    var body: some View {
        let ink = RankedLayout.color(for: row, index: index, accent: accent)
        Button(action: open) {
            // The value sits on the title's line, not between the title and its sub line.
            HStack(alignment: .firstTextBaseline, spacing: RankedLayout.gap) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.title)
                        .font(.custom("Figtree", fixedSize: layout.titleSize).weight(index == 0 ? .bold : .semibold))
                        .tracking(-0.015 * layout.titleSize)
                        .foregroundStyle(ink)
                        // A long name takes a second line where the row is tall enough for it.
                        .lineLimit(layout.titleLines)
                        // Down to 17 pt before a name is ever cut.
                        .minimumScaleFactor(min(0.6, 17 / layout.titleSize))
                    if layout.showsSub, !row.sub.isEmpty {
                        // One size for every sub line; a long one is cut on whole words.
                        WholeWordLine(text: row.sub, size: layout.subSize)
                    }
                }
                Spacer(minLength: 0)
                if !row.value.isEmpty {
                    HStack(alignment: .lastTextBaseline, spacing: 3) {
                        if row.about {
                            Text("about")
                                .font(.custom("Figtree", fixedSize: 12))
                                .foregroundStyle(Theme.Colors.inkSecondary)
                        }
                        Text(row.value)
                            .font(.custom("Outfit", fixedSize: layout.valueSize).weight(.light))
                            .foregroundStyle(Theme.Colors.ink)
                        if !row.unit.isEmpty {
                            Text(row.unit)
                                .font(.custom("Outfit", fixedSize: layout.unitSize).weight(.light))
                                .foregroundStyle(Theme.Colors.ink)
                        }
                    }
                    .lineLimit(1)
                    .fixedSize()
                    .layoutPriority(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityIdentifier("shell.row.\(row.id)")
    }

    private var label: String {
        var parts = [row.title]
        if !row.value.isEmpty {
            let value = row.unit.isEmpty ? row.value : "\(row.value) \(row.unit)"
            parts.append(row.about ? "about \(value)" : value)
        }
        if !row.sub.isEmpty {
            parts.append(row.sub)
        }
        return parts.joined(separator: ", ")
    }
}

/// A sub line at its one size (already scaled): the longest whole-word cut that fits.
private struct WholeWordLine: View {
    let text: String
    let size: CGFloat

    var body: some View {
        let forms = FitLine.cuts(text)
        ViewThatFits(in: .horizontal) {
            ForEach(forms.dropLast(), id: \.self) { form in
                line(form).fixedSize(horizontal: true, vertical: false)
            }
            line(forms.last ?? "").lineLimit(1)
        }
        .accessibilityLabel(text)
    }

    private func line(_ form: String) -> some View {
        Text(form)
            .font(.custom("Figtree", fixedSize: size))
            .foregroundStyle(Theme.Colors.inkSecondary)
    }
}
