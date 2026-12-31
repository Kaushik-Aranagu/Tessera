import SwiftUI
import TesseraCore

// Sheet 419, level 1: the Page of a door. A row says its name and one value. One row is open, larger, with a line under
// it that says something more; the rest step down in size. Sliding down the list opens the row under his finger, and
// the room's centerpiece follows. A tap goes to the thing's own page. Shared by every room: a room hands the shell
// `RankedPageData` and never draws a row itself. The layout is pure (`RankedLayout`), so the element suite, the stage
// and the view all place the same words.

extension Theme.Colors {
    /// The state colours of sheet 241, the same in every room: done green, late and thirsty wine, best and new gold,
    /// planned and automatic slate. Light then dark.
    enum RankInk {
        static var done: Color {
            Color.inRoom(.first, light: 0x25803D, dark: 0x8FC9A0)
        }

        static var late: Color {
            Color.inRoom(.second, light: 0x9A2541, dark: 0xEE8E9C)
        }

        static var best: Color {
            Color.inRoom(.second, light: 0x7E6A1E, dark: 0xD9C27A)
        }

        static var planned: Color {
            Color.inRoom(.second, light: 0x34506F, dark: 0xA7BCD6)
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

/// One row of a door page: a title, a value with its unit at half size, a sub line (read when the row is open) and a
/// state. The sub line says something the title and the value don't: an amount is the value, never a sub line. A
/// private row carries only "Private workout"-style words: the room fills `title` and leaves the rest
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
    /// A shorter true name, for a title that doesn't fit its one line.
    var short: String?
    /// What a swipe right does to this row, where that isn't the page's own (`RankedPageData.swipeName`).
    var swipeName: String?

    /// What the open row says under its name: the sub line, unless it only says the title or the value again.
    var more: String {
        let said = [title, value, "\(value) \(unit)"].map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        return said.contains(sub.trimmingCharacters(in: .whitespaces).lowercased()) ? "" : sub
    }

    /// The row with the shorter name its room has for it. A private one keeps its words.
    func shortened(by name: (String) -> String?) -> LevelRow {
        guard !isPrivate, short == nil else { return self }
        var row = self
        row.short = name(title)
        return row
    }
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
    /// The row that is open when the page opens: the one that matters now. Nil is the first one not done yet.
    var opensOn: String?

    /// The open row among the ones drawn. `chosen` is the row he slid to, while it is still there. The "more" row never
    /// opens.
    func openIndex(in shown: [LevelRow], chosen: String?) -> Int {
        let rows = shown.filter { $0.id != moreID }
        let place = [chosen, opensOn].compactMap(\.self).lazy
            .compactMap { id in rows.firstIndex { $0.id == id } }.first
        return place ?? rows.firstIndex { $0.state != .done } ?? 0
    }
}

/// One row placed: its rect in the Page's space and the sizes of its words.
struct LevelRowLayout: Equatable, Sendable {
    var rect: CGRect
    var titleSize: CGFloat
    var valueSize: CGFloat
    var unitSize: CGFloat
    var subSize: CGFloat
    var showsSub: Bool

    /// The largest text sizes: a name may take a second line.
    var wraps = false

    /// A name is one line (his rule of October 23), except at the largest text sizes.
    var titleLines: Int {
        wraps && rect.height - (showsSub ? subSize * 1.4 : 0) >= min(titleSize * 2.3, 44) ? 2 : 1
    }
}

enum RankedLayout {
    static let maxRows = 7
    /// At the largest text sizes, on a page whose last row can stand for the rest: four rows and "more".
    static let maxRowsLarge = 5

    /// The open row: its height and its name. It grows a little with large text, for its second line.
    static let openHeight: CGFloat = 84
    static let openHeightLarge: CGFloat = 94
    static let openSize: CGFloat = 32
    static let subSize: CGFloat = 17
    static let subSizeLarge: CGFloat = 21
    /// The others: names and values step down with rank, and so do the rows.
    static let sizes: (first: CGFloat, last: CGFloat) = (28, 20)
    static let shares: (first: CGFloat, last: CGFloat) = (1.16, 0.84)
    static let rowMin: CGFloat = 45
    static let rowMost: CGFloat = 64
    /// Names grow this much with large text.
    static let grows: CGFloat = 1.1
    static let unitFloor: CGFloat = 10
    /// Gap between a title and its value.
    static let gap: CGFloat = 12
    /// A name goes down to this before its shorter one stands in.
    static let nameFloor: CGFloat = 17
    /// From here on (the accessibility sizes) a name may wrap.
    static let wrapsFrom: CGFloat = 1.3

    /// The rows the Page draws: all of them up to `most`; past that, the first ones and a last row that stands for the
    /// rest, so nothing is lost.
    static func shown(_ rows: [LevelRow], moreID: String?, most: Int = maxRows) -> [LevelRow] {
        guard let moreID else { return Array(rows.prefix(maxRows)) }
        guard rows.count > most else { return rows }
        let rest = rows.count - (most - 1)
        return Array(rows.prefix(most - 1)) + [LevelRow(id: moreID, title: "\(rest) more", state: .planned)]
    }

    /// How far down the ranks a row is, 0 to 1.
    private static func rank(_ index: Int, of count: Int) -> CGFloat {
        count > 1 ? CGFloat(index) / CGFloat(count - 1) : 0
    }

    /// Row heights. The open row has its own; the others share what is left by rank, never under 45 pt while that fits,
    /// and never so tall that two rows float apart. They never add up to more than `total`.
    static func heights(count: Int, open: Int, total: CGFloat, openHeight: CGFloat = openHeight) -> [CGFloat] {
        guard count > 0 else { return [] }
        guard count > 1 else { return [min(openHeight, total)] }
        let left = total - openHeight
        let floor = min(rowMin, left / CGFloat(count - 1))
        let shares = (0 ..< count).map { index in
            index == open ? 0 : self.shares.first - rank(index, of: count) * (self.shares.first - self.shares.last)
        }
        let sum = shares.reduce(0, +)
        let spare = left - floor * CGFloat(count - 1)
        return shares.enumerated().map { index, share in
            index == open ? openHeight : min(floor + spare * share / sum, rowMost * share)
        }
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

    /// The rows placed in `frame`, `open` the open one. `scale` is Dynamic Type's; `step` makes every name smaller (a
    /// fix steps it down); `dropSubs` removes the open row's second line (a fix).
    static func rows(count: Int, open: Int = 0, in frame: CGRect, scale: CGFloat = 1, step: CGFloat = 1,
                     dropSubs: Bool = false) -> [LevelRowLayout]
    {
        let large = min(max((scale - 1) / 0.2, 0), 1)
        let tall = openHeight + (openHeightLarge - openHeight) * large
        let sub = min(subSize * scale, subSizeLarge)
        var y = frame.minY
        return heights(count: count, open: open, total: frame.height, openHeight: tall).enumerated()
            .map { index, height in
                let isOpen = index == open
                let base = isOpen ? openSize : sizes.first - rank(index, of: count) * (sizes.first - sizes.last)
                // Never taller than the row can hold, so rows never overlap whatever the size.
                let title = min(base * min(scale, isOpen ? 1 : grows) * step, height * 0.62)
                let layout = LevelRowLayout(rect: CGRect(x: frame.minX, y: y, width: frame.width, height: height),
                                            titleSize: title, valueSize: title, unitSize: max(unitFloor, title / 2),
                                            subSize: sub, showsSub: isOpen && !dropSubs, wraps: scale >= wrapsFrom)
                y += height
                return layout
            }
    }

    /// The row a finger at `y` is on. Above and below the list it is the nearest one.
    static func index(at y: CGFloat, in layouts: [LevelRowLayout]) -> Int {
        layouts.lastIndex { y >= $0.rect.minY } ?? 0
    }

    /// A row's name: the room's color when open, quiet once done, else ink. A state with no value to wear it colors
    /// the name.
    static func color(for row: LevelRow, isOpen: Bool, accent: Color) -> Color {
        if row.value.isEmpty, row.state != .done, let state = row.state.color {
            return state
        }
        return isOpen ? accent : row.state == .done ? Theme.Colors.inkSecondary : Theme.Colors.ink
    }

    /// How the Page's rows arrive: 0.38 s each, 45 ms apart; while a layout merges the stagger tightens to 20 ms so the
    /// last row lands with the change's clock.
    static let rowSeconds = 0.38
    static let rowStagger = 0.045
    static let mergeStagger = 0.02

    static func stagger(merging: Bool) -> Double {
        merging ? mergeStagger : rowStagger
    }
}

// MARK: - The view

/// The Page of a door (level 1). Slide up or down the list to open the row under the finger; it stays open where he
/// lets go. Tap a row for its page. Rows settle in from the top down, 0.38 s each and 45 ms apart; a page that changes
/// in place (state) does not move. Where the page says so, a row swipes right (Done, or the room's word for it) and
/// left (Not now).
struct RankedPage: View {
    let data: RankedPageData
    /// The row he slid to, kept with the page so coming back finds it open.
    @Binding var chosen: String?
    let settle: Bool
    let reduceMotion: Bool
    let start: Double
    let merging: Bool
    let open: (String) -> Void
    let notNow: (String) -> Void

    /// The row under his finger now; the page keeps it once he lets go.
    @State private var under: String?
    @State private var settled = false
    @State private var cue = HapticCue()
    @State private var axis: GestureTuning.Axis?
    /// This touch slid down the list, so letting go is not a tap.
    @State private var slid = false
    @GestureState private var touching = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.pointKeystone) private var point

    var body: some View {
        GeometryReader { proxy in
            let rows = RankedLayout.shown(data.rows, moreID: data.moreID,
                                          most: typeSize.isAccessibilitySize ? RankedLayout.maxRowsLarge
                                              : RankedLayout.maxRows)
            if rows.isEmpty {
                Text(data.empty)
                    .font(.custom("Figtree", size: 17).weight(.medium))
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .frame(width: proxy.size.width, height: min(proxy.size.height, 56), alignment: .topLeading)
            } else {
                let openIndex = data.openIndex(in: rows, chosen: under ?? chosen)
                let layouts = RankedLayout.rows(count: rows.count, open: openIndex,
                                                in: CGRect(origin: .zero, size: proxy.size),
                                                scale: RankedLayout.typeScale(typeSize))
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        SwipedRow(sides: row.id == data.moreID ? [] : data.sides, name: row.swipeName ?? data.swipeName,
                                  open: { tap(row.id) }, done: { open("swiped:\(row.id)") },
                                  notNow: { notNow(row.id) })
                        { tap in
                            LevelRowView(row: row, isOpen: index == openIndex, layout: layouts[index],
                                         accent: data.accent, open: tap)
                        }
                        .frame(height: layouts[index].rect.height)
                        .endsAboveTess()
                        .offset(y: settled || !settle ? 0 : -8)
                        .blur(radius: settled || !settle ? 0 : 2)
                        .opacity(settled || !settle ? 1 : 0)
                        .animation(rowAnimation(index), value: settled)
                    }
                }
                .frame(width: proxy.size.width, alignment: .top)
                .contentShape(Rectangle())
                .simultaneousGesture(sliding(rows: rows, layouts: layouts, openIndex: openIndex))
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                // A row put off leaves, and the others take its room.
                .animation(data.swipesLeft && !reduceMotion
                    ? MotionPolicy.resolve(Theme.Motion.house, reduceMotion: false) : nil, value: rows.map(\.id))
            }
        }
        .tesseraFeedback(cue)
        .onAppear { settled = true }
        .onChange(of: touching) { _, now in
            // The system can take a touch away without ending it.
            if !now {
                letGo()
            }
        }
    }

    /// A tap opens the row's page, unless the same touch slid down the list.
    private func tap(_ id: String) {
        guard !slid else { return }
        open(id)
    }

    /// Up or down the list opens the row under the finger. It runs beside the rows' own swipes, and the axis is decided
    /// once by the same rule as theirs, so one touch is never both.
    private func sliding(rows: [LevelRow], layouts: [LevelRowLayout], openIndex: Int) -> some Gesture {
        DragGesture(minimumDistance: CGFloat(GestureTuning.dragStart))
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                if axis == nil {
                    axis = GestureTuning.axis(dx: Double(value.translation.width), dy: Double(value.translation.height))
                }
                guard axis == .vertical else { return }
                slid = true
                let index = RankedLayout.index(at: value.location.y, in: layouts)
                guard index != openIndex, rows[index].id != data.moreID else { return }
                cue.play(.selection)
                withTesseraAnimation(Theme.Motion.firm, reduceMotion: reduceMotion) { under = rows[index].id }
                point(rows[index].id)
            }
    }

    /// The finger is up, or the system took the touch: the row he reached stays open.
    private func letGo() {
        axis = nil
        if let under {
            chosen = under
            self.under = nil
        }
        guard slid else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            // Unless he is already sliding again.
            if axis == nil {
                slid = false
            }
        }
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

/// Words whose size moves with the row: they are set again on every step, so they stay sharp and never jump.
private struct RowWords: ViewModifier, Animatable {
    var size: CGFloat
    let font: (CGFloat) -> Font
    var tracking: CGFloat = 0

    nonisolated var animatableData: CGFloat {
        get { size }
        set { size = newValue }
    }

    func body(content: Content) -> some View {
        content.font(font(size)).tracking(tracking * size)
    }
}

/// One row: the name on the left, the value and its unit on the right, and, when it is the open one, a line under the
/// name. A value never wraps; the name yields to it.
private struct LevelRowView: View {
    let row: LevelRow
    let isOpen: Bool
    let layout: LevelRowLayout
    let accent: Color
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            // The value sits on the name's line, not between the name and its second line.
            HStack(alignment: .firstTextBaseline, spacing: RankedLayout.gap) {
                VStack(alignment: .leading, spacing: 1) {
                    let set = name
                    Text(set.text)
                        .modifier(RowWords(size: set.size,
                                           font: { .custom("Figtree", fixedSize: $0).weight(.semibold) },
                                           tracking: -0.01))
                        .foregroundStyle(RankedLayout.color(for: row, isOpen: isOpen, accent: accent))
                        .lineLimit(set.lines)
                        // Down to 17 pt before a name is ever cut.
                        .minimumScaleFactor(min(1, (set.wraps ? 0.8 : 1) * RankedLayout.nameFloor / set.size))
                    if layout.showsSub, !row.more.isEmpty {
                        WholeWordLine(text: row.more, size: layout.subSize)
                            .transition(.opacity)
                    }
                }
                Spacer(minLength: 0)
                if !row.value.isEmpty {
                    value
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
        .accessibilityIdentifier("shell.row.\(row.id)")
    }

    /// How the name is set.
    private struct Name {
        let text: String
        var size: CGFloat
        var lines = 1
        /// Too long for one line and nothing shorter is true.
        var wraps = false
    }

    /// The whole name, unless it can't stand on its one line and the room has a shorter true one. With no shorter one
    /// it takes a second line, small enough for the row.
    private var name: Name {
        guard layout.titleLines == 1 else {
            return Name(text: row.title, size: layout.titleSize, lines: layout.titleLines)
        }
        var room = layout.rect.width
        if !row.value.isEmpty {
            let value = row.about ? "about \(row.value)" : row.value
            room -= RankedLayout.gap + DoorText.width(value, size: layout.valueSize, bold: false)
            room -= row.unit.isEmpty ? 0 : 3 + DoorText.width(row.unit, size: layout.unitSize, bold: false)
        }
        for text in [row.title, row.short].compactMap(\.self)
            where DoorText.width(text, size: RankedLayout.nameFloor, bold: true) <= room
        {
            return Name(text: text, size: layout.titleSize)
        }
        return Name(text: row.title, size: RankedLayout.nameFloor, lines: 2, wraps: true)
    }

    private var value: some View {
        HStack(alignment: .lastTextBaseline, spacing: 3) {
            if row.about {
                Text("about")
                    .modifier(RowWords(size: layout.unitSize, font: { .custom("Figtree", fixedSize: $0) }))
                    .foregroundStyle(Theme.Colors.inkSecondary)
            }
            Text(row.value)
                .modifier(RowWords(size: layout.valueSize,
                                   font: { .custom("Outfit", fixedSize: $0).weight(.light) }))
                .foregroundStyle(row.state.color ?? Theme.Colors.ink)
            if !row.unit.isEmpty {
                Text(row.unit)
                    .modifier(RowWords(size: layout.unitSize,
                                       font: { .custom("Outfit", fixedSize: $0).weight(.light) }))
                    .foregroundStyle(row.state.color ?? Theme.Colors.ink)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .layoutPriority(1)
    }

    private var label: String {
        var parts = [row.title]
        if !row.value.isEmpty {
            let value = row.unit.isEmpty ? row.value : "\(row.value) \(row.unit)"
            parts.append(row.about ? "about \(value)" : value)
        }
        if !row.more.isEmpty {
            parts.append(row.more)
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
