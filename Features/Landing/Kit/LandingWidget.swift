import SwiftUI
import UIKit

/// One item of the landing widget (sheet 414): something he would be glad to know and wouldn't have looked for. Never
/// what the title, the centerpiece or a door already says.
///
/// How a room fills it: `header` says why it is here ("Eat first"), `big` is the whole name or one number, and `middle`
/// is one line about it ("Open since Sunday").
struct WidgetItem: Identifiable, Equatable {
    let id: String
    /// Sentence case, 15 pt 600 gray. Written as the room wants it read: never in capitals.
    var header: String
    /// A whole name (Figtree 700, 36 pt, up to two lines) or, with `bigIsNumber`, a number (Outfit 300, 58 pt).
    var big: String
    var bigIsNumber = false
    var unit: String?
    /// The one line under it, 18 pt ink.
    var middle = ""
    /// Not drawn since sheet 414, nor is `smallShort`. They go once every room has stopped filling them.
    var small = ""
    /// The Big line's color (a role color); nil is ink.
    var bigColor: Color?
    /// Hold the Big line to strike it (Done, Undo 10 s). Lookout and Purse have no strike.
    var strikeable = true
    /// Not used since sheet 414: every room's name is Figtree. It goes with `small`.
    var face = BigFace.figtree
    /// The room's own short Middle line, shown at accessibility sizes (contract §8); nil keeps the cuts.
    var middleShort: String?
    var smallShort: String?
    /// A shorter true name, for one too long at every size ("Tacos" for black bean tacos, never "Black bean").
    var bigShort: String?
    /// "about" before the number.
    var isAbout = false

    enum BigFace { case figtree, deck, galley }
}

/// The widget section. Swipes across or up and down (past 50 / 44 pt) to the next item; hold the Big line to strike it;
/// tap opens. Reduce Motion: a plain swap.
struct LandingWidget: View {
    let items: [WidgetItem]
    @Binding var index: Int
    var open: (WidgetItem) -> Void
    var strike: (WidgetItem) -> Void = { _ in }

    static var size: CGSize {
        LandingPlace.widget.frame.size
    }

    static var top: CGFloat {
        LandingPlace.widget.frame.minY
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var drag = CGSize.zero
    @State private var struck: Set<String> = []
    @State private var cue = HapticCue()

    /// The item shown. A list that got shorter shows its last one, never an empty place.
    private var shown: Int {
        min(max(index, 0), items.count - 1)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if items.indices.contains(shown) {
                let item = items[shown]
                page(item)
                    .id(item.id)
                    .offset(x: lockedHorizontal ? drag.width * 0.9 : 0, y: lockedHorizontal ? 0 : drag.height * 0.9)
                    // Sheet 298: held back until it arrives (clear, then rising), never drawn and then hidden.
                    .transition(.asymmetric(insertion: .offset(y: reduceMotion ? 0 : 18).combined(with: .opacity),
                                            removal: .opacity))
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        // Sheet 298: the lines clip sideways only; a line rising in is never sliced by its own box or the place's.
        .sidewaysClip()
        .contentShape(Rectangle())
        .gesture(swipe)
        .tesseraFeedback(cue)
        .accessibilityElement(children: .contain)
        .accessibilityAdjustableAction { direction in turn(direction == .increment ? 1 : -1) }
    }

    private var lockedHorizontal: Bool {
        abs(drag.width) > abs(drag.height)
    }

    /// Header at y 434, the Big line under it and one line under that, wherever the name ends.
    private func page(_ item: WidgetItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(item.header)
                .font(.custom("Figtree", size: 15, relativeTo: .body).weight(.semibold))
                .foregroundStyle(Theme.Colors.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            bigLine(item, done: struck.contains(item.id))
                .padding(.top, 4)
            line(item)
                .padding(.top, 6)
        }
        .padding(.top, 22)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture { open(item) }
    }

    /// Large text wraps to two lines, as the caption does.
    @ViewBuilder
    private func line(_ item: WidgetItem) -> some View {
        if typeSize >= ShellLayout.captionWrapsFrom {
            Text(typeSize.isAccessibilitySize ? item.middleShort ?? item.middle : item.middle)
                .font(.custom("Figtree", size: 18, relativeTo: .body))
                .foregroundStyle(Theme.Colors.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .accessibilityLabel(item.middle)
        } else if !item.middle.isEmpty {
            FitLine(forms: FitLine.cuts(item.middle), size: 18, color: Theme.Colors.ink, short: item.middleShort)
        }
    }

    private func bigLine(_ item: WidgetItem, done: Bool) -> some View {
        let color = item.bigColor ?? Theme.Colors.ink
        return Group {
            if item.bigIsNumber {
                number(item)
            } else {
                name(item)
            }
        }
        .foregroundStyle(done ? Theme.Colors.inkSecondary : color)
        .strikethrough(done, color: color)
        .frame(width: Self.size.width, alignment: .leading)
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.78) { finish(item) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(item))
        .accessibilityActions {
            if item.strikeable, !done {
                Button("Done") { finish(item) }
            }
        }
    }

    static func spoken(_ item: WidgetItem) -> String {
        [item.isAbout ? "about" : nil, item.big, item.unit].compactMap(\.self).joined(separator: " ")
    }

    /// Already larger than any text size makes the words around it, so it keeps its size and the name stays whole.
    private func name(_ item: WidgetItem) -> some View {
        let set = WidgetName.set(item.big, short: item.bigShort, width: Self.size.width, measure: Self.width)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(set.lines.enumerated()), id: \.offset) { _, words in
                Text(words)
                    .font(.custom("Figtree", fixedSize: set.size).weight(.bold))
                    .tracking(set.size * Self.tracking)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(height: set.size + 4, alignment: .leading)
            }
        }
    }

    private func number(_ item: WidgetItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if item.isAbout {
                Text("about").font(.custom("Figtree", fixedSize: 16)).foregroundStyle(Theme.Colors.inkSecondary)
            }
            Text(item.big).font(.custom("Outfit", fixedSize: 58).weight(.light))
            if let unit = item.unit {
                Text(unit).font(.custom("Figtree", fixedSize: 28)).foregroundStyle(Theme.Colors.inkSecondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(height: 62, alignment: .leading)
    }

    private nonisolated static let tracking: CGFloat = -0.01

    /// A name's drawn width at a size.
    nonisolated static func width(_ words: String, _ size: CGFloat) -> CGFloat {
        let font = GlyphOutline.font("Figtree", weight: 700, size: size)
        return NSAttributedString(string: words, attributes: [.font: font, .kern: size * tracking]).size().width
            .rounded(.up)
    }

    private func finish(_ item: WidgetItem) {
        guard item.strikeable, !struck.contains(item.id) else { return }
        withTesseraAnimation(Theme.Motion.firm, reduceMotion: reduceMotion) { _ = struck.insert(item.id) }
        cue.play(.done)
        strike(item)
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { drag = $0.translation }
            .onEnded { value in
                let across = abs(value.translation.width) > abs(value.translation.height)
                let distance = across ? value.translation.width : value.translation.height
                let threshold: CGFloat = across ? 50 : 44
                if abs(distance) > threshold {
                    turn(distance < 0 ? 1 : -1)
                }
                withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) { drag = .zero }
            }
    }

    private func turn(_ delta: Int) {
        let next = shown + delta
        guard items.indices.contains(next) else { return }
        withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) { index = next }
        cue.play(.pageTurn)
    }
}
