import SwiftUI

// The pure view builder for the kit (R1 spec section 6): one `PartNode` in, one view out, recursive over stacks and
// grids, `ForEach` keyed by part id so an edit animates in place instead of remounting. No `AnyView`. Type and colour
// come from Theme and the shell's type scale; the top item takes the wine and breathes slowly (still under Reduce
// Motion).

extension Theme.Colors.Accent {
    // Made once: a color made anew never equals the last one, so a screen that reads one each time it is asked for
    // always looks changed, and the shell redraws it without end (the freeze of Dec 26).

    /// The Chart room's slate (the 241 slate token): 34506F light, A7BCD6 dark.
    static let chart = Color(light: 0x34506F, dark: 0xA7BCD6)

    /// The wine the top item and a reach line wear: 9A2541 light, EE8E9C dark.
    static let wine = Color(light: 0x9A2541, dark: 0xEE8E9C)
}

/// The places' parts: a place's top-level nodes, one after another.
struct PartsView: View {
    let tree: PartTree

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(tree.nodes) { node in
                PartView(node: node.bare, accent: tree.accent)
                    .environment(\.partLook, node.look)
                    .endsAboveTess()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct PartView: View {
    let node: PartNode
    let accent: Color

    var body: some View {
        switch node {
        case let .looked(node, look):
            PartView(node: node, accent: accent)
                .environment(\.partLook, look)
        case let .title(_, text):
            FitLine(forms: FitLine.cuts(text), size: 40, color: accent, weight: .bold)
                .accessibilityAddTraits(.isHeader)
        case let .line(_, text):
            FitLine(forms: FitLine.cuts(text), size: 26, color: Theme.Colors.ink, weight: .light)
                .padding(.top, 6)
        case let .lines(_, texts):
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(texts.enumerated()), id: \.offset) { index, text in
                    FitLine(forms: FitLine.cuts(text), size: 15,
                            color: index == 0 ? Theme.Colors.ink : Theme.Colors.inkSecondary,
                            weight: index == 0 ? .semibold : .regular)
                        .frame(height: 24, alignment: .leading)
                }
            }
        case let .block(_, block):
            BlockKeystone(block: block, accent: accent)
        case let .details(_, details, pick):
            DetailLines(details: details, pick: pick)
        case let .number(_, value, unit, label):
            NumberPart(value: value, unit: unit, label: label)
        case let .row(_, items):
            RankedRow(items: items)
        case let .list(_, items):
            RankedList(items: items)
        case let .stack(_, axis, gap, children):
            if axis == .vertical {
                VStack(alignment: .leading, spacing: gap) {
                    ForEach(children) { PartView(node: $0, accent: accent) }
                }
            } else {
                HStack(alignment: .top, spacing: gap) {
                    ForEach(children) { PartView(node: $0, accent: accent) }
                }
            }
        case let .grid(_, columns, children):
            Grid(alignment: .topLeading, horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(rows(children, columns), id: \.first?.id) { row in
                    GridRow {
                        ForEach(row) { PartView(node: $0, accent: accent) }
                    }
                }
            }
        case let .glyph(_, symbol):
            Image(systemName: symbol)
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(accent)
                .accessibilityHidden(true)
        case let .doors(_, names):
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                    FitLine(forms: FitLine.cuts(name), size: 20,
                            color: index == 0 ? accent : Theme.Colors.inkSecondary, weight: .bold)
                        .frame(height: 40, alignment: .leading)
                }
            }
        case let .actionWord(_, verb, object, _):
            VStack(alignment: .leading, spacing: 0) {
                FitLine(forms: FitLine.cuts(verb), size: 24, color: accent, weight: .semibold)
                if !object.isEmpty {
                    FitLine(forms: FitLine.cuts(object), size: 13, color: Theme.Colors.inkSecondary, weight: .medium)
                }
            }
        }
    }

    private func rows(_ children: [PartNode], _ columns: Int) -> [[PartNode]] {
        stride(from: 0, to: children.count, by: max(1, columns)).map {
            Array(children[$0 ..< min($0 + max(1, columns), children.count)])
        }
    }
}

/// Outfit numeral, its unit at half size (never under 10 pt), and its label.
private struct NumberPart: View {
    let value: String
    let unit: String
    let label: String
    @Environment(\.partLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: look.nameGap) {
            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text(value)
                    .font(.custom("Outfit", size: look.numeral, relativeTo: .largeTitle).weight(.light))
                    .monospacedDigit()
                    .foregroundStyle(Theme.Colors.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.custom("Outfit", size: max(10, look.numeral / 2), relativeTo: .title2))
                        .foregroundStyle(Theme.Colors.inkSecondary)
                        .lineLimit(1)
                }
            }
            if !label.isEmpty {
                FitLine(
                    forms: FitLine.cuts(label),
                    size: PartLayout.nameSize,
                    color: Theme.Colors.ink,
                    weight: .semibold
                )
            }
        }
        .accessibilityElement(children: .combine)
        // He asks for more room or bigger numbers: they grow in place.
        .tesseraAnimation(value: look)
    }
}

/// A ranked row: numerals over names in equal columns, bottom-aligned above the foot; the top one in wine.
private struct RankedRow: View {
    let items: [RankedItem]
    @Environment(\.partLook) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let shown = Array(items.prefix(max(1, Int(proxy.size.width / PartLayout.minCell))))
            HStack(alignment: .bottom, spacing: 0) {
                // Keyed by the bound object, so a re-rank moves each plant to its place (sheet 364).
                ForEach(shown) { item in
                    cell(item)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(item.small), \(item.big)")
                }
            }
            .padding(.bottom, PartLayout.foot)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottomLeading)
            // Reduce Motion: the room changes in place, at once.
            .animation(reduceMotion ? nil : Theme.Motion.house, value: shown.map(\.id))
            .tesseraAnimation(value: look)
        }
    }

    @ViewBuilder
    private func cell(_ item: RankedItem) -> some View {
        let plain = Theme.Colors.ink
        let wine = Theme.Colors.Accent.wine
        let word = VStack(alignment: .leading, spacing: look.nameGap) {
            Text(item.big)
                .font(.custom("Outfit", size: look.numeral, relativeTo: .largeTitle).weight(.light))
                .monospacedDigit()
                .lineLimit(1)
                // A bigger look never cuts two digits short in a cell of four.
                .minimumScaleFactor(0.6)
                // The number rolls (sheet 364): down when it is watered, up when that is undone.
                .contentTransition(.numericText(countsDown: item.drinks != false))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: item.big)
            Text(item.small)
                .font(.custom("Figtree", size: PartLayout.nameSize, relativeTo: .callout).weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        if let up = item.drinks {
            // The watered plant drinks (sheet 385): the new colour climbs through its number and name from the foot
            // (the thirst sinks back in from the top on Undo), a masked gradient and not a crossfade.
            DrinkingText(from: up ? wine : plain, to: up ? plain : wine, up: up) { word }
        } else {
            word
                .foregroundStyle(item.isTop ? wine : plain)
                .breathes(item.isTop)
        }
    }
}

/// Two copies of the same words, the old colour whole and the new one under a rising waterline: a soft band a quarter
/// of the height, climbing 0.76 s (fast, then slow). Drinking climbs from the foot; Undo sinks in from the top. Reduce
/// Motion: the colour is the new one at once.
private struct DrinkingText<Content: View>: View {
    let from: Color
    let to: Color
    /// True: the new colour climbs from the foot. False: it comes in from the top.
    let up: Bool
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var level = 0.0

    var body: some View {
        ZStack(alignment: .leading) {
            content().foregroundStyle(reduceMotion ? to : from)
            if !reduceMotion {
                content()
                    .foregroundStyle(to)
                    .mask { waterline }
            }
        }
        .task {
            guard !reduceMotion else { return }
            let curve = up ? Animation.timingCurve(0.25, 0.6, 0.3, 1, duration: DrinkRun.seconds)
                : Animation.timingCurve(0.45, 0, 0.55, 1, duration: DrinkRun.seconds)
            withTesseraAnimation(curve, reduceMotion: false) { level = 1 }
        }
    }

    /// Black where the new colour has reached, with a soft edge `DrinkRun.band` high.
    private var waterline: some View {
        let top = level * (1 + DrinkRun.band)
        let edge = max(0, top - DrinkRun.band)
        return LinearGradient(stops: [
            .init(color: .black, location: 0),
            .init(color: .black, location: min(1, edge)),
            .init(color: .clear, location: min(1, max(top, edge + 0.001))),
            .init(color: .clear, location: 1),
        ], startPoint: up ? .bottom : .top, endPoint: up ? .top : .bottom)
    }
}

/// A ranked list: the name left at 20 pt, the big value right at 26 pt; the top row in wine.
private struct RankedList: View {
    let items: [RankedItem]
    @Environment(\.partLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items) { item in
                HStack(alignment: .firstTextBaseline) {
                    Text(item.small)
                        .font(.custom("Figtree", size: 20, relativeTo: .body).weight(.bold))
                        .lineLimit(1)
                    Spacer(minLength: 12)
                    Text(item.big)
                        .font(.custom("Outfit", size: 26, relativeTo: .title2).weight(.light))
                        .monospacedDigit()
                }
                .foregroundStyle(item.isTop ? Theme.Colors.Accent.wine : Theme.Colors.ink)
                .breathes(item.isTop)
                .frame(height: look.listRow, alignment: .center)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(item.small), \(item.big)")
            }
        }
        .tesseraAnimation(value: look)
    }
}

/// The top item breathes slowly: opacity down to 60% and back over 3.6 s, 7 s in a calmer room, not at
/// all in a still one. Reduce Motion: it stays still.
private struct Breathing: ViewModifier {
    let active: Bool
    @Environment(\.partLook) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    func body(content: Content) -> some View {
        content
            .opacity(active && dim ? 0.6 : 1)
            .task(id: Pace(breath: active && !reduceMotion ? look.breath : nil)) { await breathe() }
    }

    /// How it breathes now; a change ends the breath under way and starts the next at its own pace.
    private struct Pace: Equatable {
        let breath: Double?
    }

    private func breathe() async {
        var ended = Transaction()
        ended.disablesAnimations = true
        withTransaction(ended) { dim = false }
        guard active, !reduceMotion, let breath = look.breath else { return }
        // The end has to be drawn first, or the old breath would only go on.
        try? await Task.sleep(for: .milliseconds(40))
        guard !Task.isCancelled else { return }
        let half = Animation.easeInOut(duration: breath / 2).repeatForever(autoreverses: true)
        withTesseraAnimation(half, reduceMotion: reduceMotion) { dim = true }
    }
}

extension View {
    func breathes(_ active: Bool) -> some View {
        modifier(Breathing(active: active))
    }
}

/// The ghost (sheet 357): a proposed part at 38% ink, setting to full over 450 ms on the house ease.
enum PartGhost {
    static let opacity = 0.38
    static let sets = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.45)
    /// The drying line along the foot of each filled place: 2 s, linear, then the group commits.
    static let drying: TimeInterval = 2
}
